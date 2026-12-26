//
//  AIW4UndoExamplesTests.swift
//  financeTests · v7 AI 接口批第四轮 · W4：撤销之前先看之后有没有人动过（Windows 评测会话审查清单 A5）
//
//  清单 A5 的两个例子（对方标【未核】）各一条：先按改前的代码跑红、照实记下实际行为（W4-NOTES「清单逐条」），再改到绿。
//  ① 10 月改过一次固定账单的金额，11 月 6 号它自动打了一张（下一张挪到 12 月 6 号），再撤销那次改价；
//  ② 撤销旧的「设额度」（夹具 11.22 那条「改额度 咖啡铺 £100 → £120」），而这家店之后在 34 关掉了。
//  世界用 E5 的 `E5World`（全新内存库 + 钉住的钟 + 真 StampEngine）；回执的「之后」按写入先后（钟钉着，时刻全相同）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW4UndoExamplesTests {

    /// 例子 ①：改价的那条回执之后，账单自己自动打过一张 —— 撤改价要被拒（不把下一张带回 11.06、不再多打一张 11.06）。
    @Test func undoingAnOldBillEditAfterItAutoPostedIsRefused() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let savedRun = StreetSettings.lastBillsRunAt
        defer { StreetSettings.lastBillsRunAt = savedRun }
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        _ = try BillsEngine.add(name: "视频会员", amount: 9.99, currency: "GBP", day: 6, shop: "Subs",
                                context: w.ctx, now: e5Date(2026, 10, 1, 9, 0))
        let bill = try #require(w.templates.first { $0.merchant == "视频会员" })
        #expect(try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 10, 7, 9, 0)).count == 1)     // 10.06 那张（原价）
        let edit = try BillsEngine.update(bill, amount: 12.99, context: w.ctx, now: e5Date(2026, 10, 20, 9, 0))
        let posted = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 7, 9, 0))           // 11.06 那张（新价）
        try #require(posted.count == 1)
        let auto = try #require(posted.first)
        #expect(auto.actor == ChangeActor.auto.rawValue)
        let dec6 = bill.nextDueDate
        #expect(StreetClock.calendar.dateComponents([.month, .day], from: dec6) == DateComponents(month: 12, day: 6))

        let refusal = HistoryEngine.undoRefusal(edit, context: w.ctx)
        #expect(refusal?.reason == .changedLater, "改价之后账单自动打过一张：撤改价应当被拒")
        #expect(refusal?.laterRecordID == auto.id)
        #expect(HistoryEngine.canUndo(edit, context: w.ctx) == false)
        let undone = (try? HistoryEngine.undo(edit, context: w.ctx)) != nil
        #expect(undone == false, "撤成了")
        #expect(edit.undoneAt == nil)
        #expect(bill.nextDueDate == dec6, "下一张被带回去了")
        #expect(e5Cents(bill.amount) == 1299)

        // 下一趟维护（11.24）：11.06 那期已经打过，不该再打一张。
        _ = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 24, 9, 41))
        let nov6 = w.transactions.filter {
            $0.billID == bill.id && StreetClock.calendar.dateComponents([.month, .day], from: $0.date) == DateComponents(month: 11, day: 6)
        }
        #expect(nov6.count == 1, "11.06 打了 \(nov6.count) 张")
    }

    /// 例子 ②：撤销旧的「设额度」，而咖啡铺之后在 34 关掉了（额度作废、规则改指吃饭铺）—— 要被拒（不把关掉的店重新开张）。
    @Test func undoingAnOldLimitAfterTheShopClosedIsRefused() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let limit = try w.fixtureRecord("改额度 咖啡铺 £100 → £120")
        let coffee = try w.shop("Coffee")
        let food = try w.shop("Food")
        #expect(coffee.monthlyLimit == 120)
        let close = try ShopsEngine.closeShop(coffee, redirectRulesTo: food, context: w.ctx)
        #expect(coffee.isClosed)
        #expect(coffee.monthlyLimit == nil)

        let refusal = HistoryEngine.undoRefusal(limit, context: w.ctx)
        #expect(refusal?.reason == .changedLater, "设额度之后店关了：撤设额度应当被拒")
        #expect(refusal?.laterRecordID == close.id)
        #expect(HistoryEngine.canUndo(limit, context: w.ctx) == false)
        let undone = (try? HistoryEngine.undo(limit, context: w.ctx)) != nil
        #expect(undone == false, "撤成了")
        #expect(limit.undoneAt == nil)
        #expect(coffee.isClosed, "关掉的店被重新开张了")
        #expect(coffee.closedAt != nil)
        #expect(coffee.monthlyLimit == nil, "额度被带回 \(String(describing: coffee.monthlyLimit))")
    }
}
