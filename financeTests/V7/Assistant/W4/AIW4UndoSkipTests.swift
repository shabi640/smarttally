//
//  AIW4UndoSkipTests.swift
//  financeTests · v7 AI 接口批第四轮 · W4 追加：撤一张自动打出来的固定账单小票 = 那一期记成跳过（RULINGS H3-88）
//
//  用户 2026-11-13 晚对 W4-NOTES ⑦-2 选了「按推荐」：撤自动打的那张时，把那一期记成跳过，下一趟维护不再打。
//  「跳过」照 50 屏「这月没有 · 跳过」那一套记（`BillsEngine.skipThisPeriod`）：`skippedPeriodKey` = 那一期的账期键、下一张前进到下一期。
//  ① 撤了之后跑一趟 `runDue` 不再打出同一期（W4 当时临时量具量到的那个情形：改前会再打一张）；
//  ② 例子 ① 的整条路（先撤 11.06 自动打的、再撤改价）之后维护的行为；
//  ③ 「先问我」那种账单（50「打这张」打的，不是自动打的）撤了照旧：下一张回到那天、纸条重新挂出来，不记跳过；
//  ④ 「撤销了 …」那条本身撤不了（没有撤销「撤销」这条路），那一期一直是跳过；下一期照常自动打。
//  另：`propose_undo` 的确认小票对这一种照稿图 171 第二张卡排（UI-SPEC §3.23）：标题「撤销 · 自动打的 <账单> <金额>」，
//  四行「那张小票 · 收回 · <店>本月 X → Y」「这一期 · 记成跳过 · 不再自动打」「下一期 · <日子> 照常自动打」「这次撤销」，不再印「下一张 12.06 → 11.06」。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW4UndoSkipTests {

    /// 空库 + 九家店，10.01 加一条每月 6 号自动打的账单（第一张 10.06）。
    private func autoBill(_ w: E5World) throws -> RecurringTemplate {
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        _ = try BillsEngine.add(name: "视频会员", amount: 9.99, currency: "GBP", day: 6, shop: "Subs",
                                context: w.ctx, now: e5Date(2026, 10, 1, 9, 0))
        return try #require(w.templates.first { $0.merchant == "视频会员" })
    }

    private func receipts(_ w: E5World, _ bill: RecurringTemplate) -> [Transaction] {
        w.transactions.filter { $0.billID == bill.id }.sorted { $0.date < $1.date }
    }

    private func md(_ d: Date) -> DateComponents { StreetClock.calendar.dateComponents([.month, .day], from: d) }

    /// ① 撤了 10.06 自动打的那张：那张删掉、10 月那一期记成跳过、下一张直接是 11.06；10.08 维护不再打 10.06，11.07 照常打 11.06。
    @Test func undoingAnAutoPostSkipsThatPeriod() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let savedRun = StreetSettings.lastBillsRunAt
        defer { StreetSettings.lastBillsRunAt = savedRun }
        let bill = try autoBill(w)
        let oct6 = bill.nextDueDate
        let auto = try #require(try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 10, 7, 9, 0)).first)
        #expect(auto.actor == ChangeActor.auto.rawValue)
        try HistoryEngine.undo(auto, context: w.ctx)

        #expect(receipts(w, bill).isEmpty)
        #expect(bill.skippedPeriodKey == BankKit.periodKey(for: oct6), "那一期没记成跳过")
        #expect(md(bill.nextDueDate) == DateComponents(month: 11, day: 6), "下一张该前进到 11.06（同 50「跳过」）")
        #expect(try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 10, 8, 9, 0)).isEmpty, "10.08 维护又打了一张")
        #expect(receipts(w, bill).isEmpty)
        let nov = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 7, 9, 0))
        #expect(nov.count == 1)
        #expect(receipts(w, bill).map { md($0.date) } == [DateComponents(month: 11, day: 6)])
    }

    /// ② 例子 ① 的整条路：10 月改价 12.99，11.06 自动打了一张；撤改价被拒（先撤那一条）→ 撤 11.06 那张（11 月记成跳过）→ 再撤改价。
    /// 撤改价把价写回 9.99，但**下一张和「11 月跳过」那一格照撤 11.06 之后的样子**（`HistoryEngine.templateAfterUndo`；所有者 2026-11-17 定：撤销对账单的任何一次改动，
    /// 都不许让已经撤掉的那一期重新被记上）：下一张仍是 12.06、11 月仍是跳过 ⇒ 11.24 维护不再打 11.06，12.06 起按旧价 9.99 打。只撤 11.06 那张、不撤改价，11 月也一直是跳过。
    /// （W4 当时钉的是旧规矩：撤改价 ⇒ 下一张回到 11.06、跳过清掉、11.24 按旧价把 11.06 重打。）
    @Test func undoingTheAutoPostThenThePriceEditKeepsThePeriodSkipped() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let savedRun = StreetSettings.lastBillsRunAt
        defer { StreetSettings.lastBillsRunAt = savedRun }
        let bill = try autoBill(w)
        _ = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 10, 7, 9, 0))                     // 10.06（9.99）
        let edit = try BillsEngine.update(bill, amount: 12.99, context: w.ctx, now: e5Date(2026, 10, 20, 9, 0))
        let auto = try #require(try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 7, 9, 0)).first)   // 11.06（12.99）
        let nov6 = try #require(auto.undoPlan?.ops.compactMap { op -> Date? in
            if case .patchTemplate(let s) = op { return s.nextDueDate } else { return nil } }.first)
        #expect(HistoryEngine.canUndo(edit, context: w.ctx) == false)

        try HistoryEngine.undo(auto, context: w.ctx)
        #expect(bill.skippedPeriodKey == BankKit.periodKey(for: nov6))
        #expect(md(bill.nextDueDate) == DateComponents(month: 12, day: 6))
        #expect(e5Cents(bill.amount) == 1299)                                   // 改价还在
        #expect(try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 10, 9, 0)).isEmpty)   // 11 月不再打

        #expect(HistoryEngine.canUndo(edit, context: w.ctx))
        try HistoryEngine.undo(edit, context: w.ctx)
        #expect(e5Cents(bill.amount) == 999)                                    // 价回到 9.99
        #expect(md(bill.nextDueDate) == DateComponents(month: 12, day: 6))      // 下一张不往回拨到 11.06
        #expect(bill.skippedPeriodKey == BankKit.periodKey(for: nov6))          // 11 月仍是跳过
        let again = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 24, 9, 41))
        #expect(again.isEmpty, "11.24 维护又把 11.06 打了一张")
        #expect(receipts(w, bill).map { "\(md($0.date).month ?? 0).\(md($0.date).day ?? 0) \(e5Cents($0.amount))" } == ["10.6 999"])
        let dec = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 12, 7, 9, 0))                // 12.06 起照常，按旧价 9.99
        #expect(dec.count == 1)
        #expect(receipts(w, bill).map { "\(md($0.date).month ?? 0).\(md($0.date).day ?? 0) \(e5Cents($0.amount))" } == ["10.6 999", "12.6 999"])
    }

    /// ③ 「先问我」那种（50「打这张」，actor 我）撤了照旧：下一张回到那天、不记跳过，到日子纸条照样挂出来。
    @Test func askFirstPostsAreNotSkippedWhenUndone() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let power = try #require(BillsEngine.bill(id: MockupFixture.IDs.billElectricity, context: w.ctx))
        let before = TemplateSnapshot(power)
        let due = power.nextDueDate                                                // 12.24（夹具：11 月那期已跳过）
        let post = try BillsEngine.post(power, amount: 60, context: w.ctx, now: e5Date(2026, 12, 24, 10, 0))
        #expect(post.actor == ChangeActor.me.rawValue)
        try HistoryEngine.undo(post, context: w.ctx)
        #expect(TemplateSnapshot(power) == before)                                 // 原样退回去，没多记跳过
        #expect(power.nextDueDate == due)
        #expect(BillsEngine.dueNotes(context: w.ctx, now: e5Date(2026, 12, 24, 10, 5)).contains { $0.bill.id == power.id })
    }

    /// ④ 「撤销了 …」那条撤不了：没有撤销「撤销」这条路。那一期一直是跳过；下一期（11.06）照常自动打。
    @Test func theUndoItselfCannotBeUndoneAndThePeriodStaysSkipped() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let savedRun = StreetSettings.lastBillsRunAt
        defer { StreetSettings.lastBillsRunAt = savedRun }
        let bill = try autoBill(w)
        let oct6 = bill.nextDueDate
        let auto = try #require(try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 10, 7, 9, 0)).first)
        let undo = try HistoryEngine.undo(auto, context: w.ctx)
        #expect(undo.changeKind == .undo)
        #expect(HistoryEngine.canUndo(undo) == false)
        #expect(HistoryEngine.canUndo(undo, context: w.ctx) == false)
        #expect(throws: HistoryEngine.UndoError.notUndoable) { try HistoryEngine.undo(undo, context: w.ctx) }
        #expect(throws: HistoryEngine.UndoError.alreadyUndone) { try HistoryEngine.undo(auto, context: w.ctx) }
        #expect(bill.skippedPeriodKey == BankKit.periodKey(for: oct6))
        #expect(try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 10, 20, 9, 0)).isEmpty)
        #expect(try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 7, 9, 0)).count == 1)
        #expect(receipts(w, bill).map { md($0.date) } == [DateComponents(month: 11, day: 6)])
    }

    /// 自动打的那张的撤销确认小票（稿图 171 第二张卡）：标题「自动打的 视频会员 £9.99」，标题下面「<时刻> 那条回执 · 自动的」，
    /// 四行 —— 那张小票 · 收回 · 订阅铺本月 £9.99 → £0 ／ 这一期 · 记成跳过 · 不再自动打（荧光黄）／ 下一期 · 11.06 照常自动打 ／ 这次撤销。
    /// 不再印「下一张 11.06 → 10.06」（撤了之后下一张是 11.06，不是回到 10.06）。
    @Test func autoPostUndoCardSaysThePeriodIsSkipped() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let savedRun = StreetSettings.lastBillsRunAt
        defer { StreetSettings.lastBillsRunAt = savedRun }
        _ = try autoBill(w)
        let auto = try #require(try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 10, 7, 9, 0)).first)
        let services = AssistantServices(handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        func card(_ lang: String) -> AssistantUndoPlan {
            AssistantUndoPlan.make(auto, ctx: AssistantToolContext(modelContext: w.ctx, now: e5Date(2026, 10, 7, 9, 0), lang: lang, services: services))
        }
        func lines(_ plan: AssistantUndoPlan) -> [String] { plan.lines.map { "\($0.label) | \($0.value)" } }
        let zh = card("zh-Hans")
        #expect(zh.recordTitle == "自动打的 视频会员 £9.99")
        #expect(zh.said == "\(STDates.hm(auto.at)) 那条回执 · 自动的")           // 回执今天记的 ⇒ 印时刻（同 91）
        #expect(lines(zh) == ["那张小票 | 收回 · 订阅铺本月 £9.99 → £0",
                              "这一期 | 记成跳过 · 不再自动打",
                              "下一期 | 11.06 照常自动打",
                              "这次撤销 | 也记一条回执 · 它自己不能再撤"])
        #expect(zh.lines.map(\.emphasis) == [nil, "不再自动打", nil, nil])
        let en = card("en")
        #expect(en.recordTitle == "auto-printed 视频会员 £9.99")
        #expect(en.said == "the \(STDates.hm(auto.at)) history item · automatic")
        #expect(lines(en) == ["The receipt | removed · Subs £9.99 → £0",
                              "This period | marked skipped · no auto-print",
                              "Next period | 11.06 · auto-prints as usual",
                              "This undo | logged too · can't be undone"])
        // 卡上说的「下一期」就是撤了之后真的那一天（同一个函数 `HistoryEngine.undoingAutoPost`）。
        let bill = try #require(w.templates.first { $0.merchant == "视频会员" })
        try HistoryEngine.undo(auto, context: w.ctx)
        #expect(STDates.md(bill.nextDueDate) == "11.06")
    }
}
