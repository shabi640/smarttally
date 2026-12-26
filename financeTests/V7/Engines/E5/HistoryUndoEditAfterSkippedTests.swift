//
//  HistoryUndoEditAfterSkippedTests.swift
//  financeTests · v7 引擎 E5 · 撤销对固定账单 / 固定进账的任何一次改动，都不许让「已经撤掉（记成跳过）的那一期」重新被记上
//
//  规矩（所有者选了 B）：固定账单 / 固定进账先自动打了一期、用户撤掉那一期（那一期记成跳过），再去撤更早的一次改动（改价 / 改名 / 改日子 / 停 / 再开 /
//  「这月没有 · 跳过」），撤完下一张和跳过记号不许把那一期带回来。病根：撤一条不是自动打的改动，是把改动之前的整份模板写回去，里面的下一张 / 跳过记号是
//  那次改动之前的；之后自动打的那几期虽然撤了（各自往前走、记了跳过），一写回就全回去了 ⇒ 下一趟维护按改动之前的样子把那一期又打一张。
//  修法 `HistoryEngine.templateAfterUndo(of:before:context:)`（执行器与撤销卡共用）。
//
//  a  改价：视频会员 10.20 改价，11.07 按新价自动打了 11.06；先撤 11.06、再撤改价 ⇒ 价回到 9.99、下一张仍 12.06、11 月仍是跳过、11.06 不再打。
//  b  同 a，固定进账（每月 20 号工资，改金额）。
//  c  改名：同 a 的路。
//  d  改日子（同一期里挪）：6 号改 16 号，下一张 11.06 → 11.16，11.16 自动打、撤它、再撤改日子 ⇒ 回到 6 号、下一张 12.06、跳过 = 11 月。
//  e  改日子「把这一期挪到下个月」（11.20 → 12.05）。⚠️ 现有 `BillsEngine.update(day:)` 做不出这一步（`applyNewDay` 只在同一个月里换日子，不跨月），
//     所以这一条的起始状态是手工造的：先调 `update(day:)` 记下回执，再把下一张手工改成 12.05 —— 用来核「撤改日子本来就该把没打过的 11.20 带回来」那一支。
//  e2 改日子（现有 `update` 真做得出的版本）：11.10 把 20 号改成 5 号，本期（11.20）照旧、下一期起按 5 号；11.20、12.05 各自动进一次、撤两期、再撤改日子。
//  f  「这月没有 · 跳过」：跳过 11 月，12.06 自动打、撤它、再撤「跳过」⇒ 11 月补打、12 月不打。
//  g  停 / 再开：停掉、再开之后自动打一期、撤它、撤再开、撤停 ⇒ 撤掉的那一期不回来（改前会连这一期一起重新打）。
//  i  改价之后连着自动打两期：撤两期、再撤改价。
//  j  改价夹在两期中间：撤后一期、撤改价、再撤前一期（撤自动打的那一期也不把已经往前走的下一张拨回去）。
//  m  数据模型的限制（跳过记号只装得下一期）：撤「跳过」本该把 11 月带回来，但同时还要挡 12 月和 1 月，一个记号装不下 ⇒ 11 月也不补（钉住这个已知的代价）。
//
//  夹具里不用真公司名。⛔ 不连网、不出现任何 key、不跑真模型。
//  跑维护会写 `StreetSettings.lastBillsRunAt` / `lastPaydayAt`：每条测试前后照原样放回去（同 `HistoryUndoTwoPeriodsTests`）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 共用小帮手

/// 跑维护会写这两样设置（`BillsEngine.runDue` / `IncomeEngine.applyPayday`）：每条测试前后照原样放回去。
private func keepingMaintenanceSettings(_ body: () throws -> Void) rethrows {
    let run = StreetSettings.lastBillsRunAt, payday = StreetSettings.lastPaydayAt
    defer { StreetSettings.lastBillsRunAt = run; StreetSettings.lastPaydayAt = payday }
    try body()
}

@MainActor
private enum EditStory {

    /// 把钟钉到这一步的时刻（`E5World.tearDown` 会还原）。
    static func pin(_ date: Date) { StreetClock.now = { date } }

    /// 这条模板打出来的小票，旧 → 新："10.06 999"（日子 + 便士，进账取绝对值）。
    static func receipts(_ w: E5World, _ id: UUID) -> [String] {
        let rows: [Transaction] = w.transactions.filter { $0.billID == id }
        return rows.sorted { $0.date < $1.date }.map { "\(STDates.md($0.date)) \(abs(e5Cents($0.amount)))" }
    }

    /// 这条模板打出来的小票的商户名，旧 → 新。
    static func receiptNames(_ w: E5World, _ id: UUID) -> [String] {
        let rows: [Transaction] = w.transactions.filter { $0.billID == id }
        return rows.sorted { $0.date < $1.date }.map(\.merchant)
    }

    struct Facts: Equatable {
        var amount: Int
        var next: String
        var skip: String
        var anchor: Int
        var active: Bool
        var name: String
    }

    static func facts(_ w: E5World, _ id: UUID) throws -> Facts {
        let t = try #require(BillsEngine.bill(id: id, context: w.ctx), "模板不在库里")
        return Facts(amount: abs(e5Cents(t.amount)), next: STDates.md(t.nextDueDate), skip: t.skippedPeriodKey ?? "nil",
                     anchor: t.anchorDay, active: t.isActive, name: t.merchant)
    }

    /// 账期键："2026-11"（结账日 1 号）。
    static func key(_ y: Int, _ m: Int) -> String { BankKit.periodKey(for: e5Date(y, m, 6)) }

    /// 10.01 加一条每月 6 号自动打的账单（£9.99，订阅铺），10.07 自动打了 10.06（R1，回执返回）。
    static func addVideoBill(_ w: E5World) throws -> (id: UUID, bill: RecurringTemplate, first: ChangeRecord) {
        pin(e5Date(2026, 10, 1, 9, 0))
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        _ = try BillsEngine.add(name: "视频会员", amount: 9.99, currency: "GBP", day: 6, shop: "Subs",
                                context: w.ctx, now: e5Date(2026, 10, 1, 9, 0))
        let bill = try #require(w.templates.first { $0.merchant == "视频会员" })
        pin(e5Date(2026, 10, 7, 9, 0))
        let made = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 10, 7, 9, 0))
        let first = try #require(made.first, "前提：10.07 维护该打出 10.06 那一张")
        try #require(made.count == 1, "前提：10.07 维护恰好 1 条，实际 \(made.count)")
        return (bill.id, bill, first)
    }

    /// 10.25 加一条每月 20 号发工资的固定进账（£3,200，第一张 11.20），回模板。
    static func addSalary(_ w: E5World) throws -> RecurringTemplate {
        pin(e5Date(2026, 10, 25, 9, 0))
        _ = try BillsEngine.add(name: "UT3 公司", amount: 3200, currency: "GBP", day: 20, shop: nil,
                                income: .salary, context: w.ctx, now: e5Date(2026, 10, 25, 9, 0))
        return try #require(w.templates.first { $0.merchant == "UT3 公司" })
    }

    /// 在这个时刻跑一趟维护；回这一趟里含这条模板的回执。
    @discardableResult
    static func run(_ w: E5World, _ id: UUID, at date: Date) throws -> [ChangeRecord] {
        pin(date)
        let made = try BillsEngine.runDue(context: w.ctx, now: date)
        return made.filter { $0.entityIDs.contains(id) }
    }

    /// 撤一条回执，前提 `canUndo` 为真（不是 = 记 Issue 并抛，调用方别再往下走）。
    @discardableResult
    static func undo(_ w: E5World, _ record: ChangeRecord, at date: Date, label: String) throws -> ChangeRecord {
        pin(date)
        let can = HistoryEngine.canUndo(record, context: w.ctx)
        try #require(can, "\(label)：撤之前 canUndo 该为真，实际 false；拒绝的话 \(HistoryEngine.undoRefusal(record, context: w.ctx)?.zh ?? "-")")
        return try HistoryEngine.undo(record, context: w.ctx)
    }
}

// MARK: - 套件

@Suite(.v7Serial) @MainActor
struct HistoryUndoEditAfterSkippedTests {

    // MARK: a

    @Test("a 改价：先撤自动打的 11.06、再撤改价 ⇒ 价回 9.99、下一张仍 12.06、11 月仍是跳过，11.06 不再被打，12.06 起按 9.99")
    func a_priceEdit() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let (id, bill, _) = try EditStory.addVideoBill(w)
            EditStory.pin(e5Date(2026, 10, 20, 9, 0))
            let edit = try BillsEngine.update(bill, amount: 12.99, context: w.ctx, now: e5Date(2026, 10, 20, 9, 0))
            let a = try #require(try EditStory.run(w, id, at: e5Date(2026, 11, 7, 9, 0)).first, "前提：11.07 维护该打出 11.06 那一张")
            try #require(EditStory.receipts(w, id) == ["10.06 999", "11.06 1299"], "前提：小票是 \(EditStory.receipts(w, id))")

            // 试撤改价：A 还在、动过同一条账单 ⇒ 撤不了。
            EditStory.pin(e5Date(2026, 11, 10, 9, 0))
            let refusal = HistoryEngine.undoRefusal(edit, context: w.ctx)
            #expect(HistoryEngine.canUndo(edit, context: w.ctx) == false, "A 还在时 canUndo(改价) 该为 false")
            #expect(refusal?.reason == .changedLater, "拒绝的原因是 \(String(describing: refusal?.reason))，预期 changedLater")
            #expect(refusal?.laterRecordID == a.id, "拒绝时点名的回执不是 A")

            // 撤 A：下一张 12.06、跳过 = 11 月；维护不再打。
            try EditStory.undo(w, a, at: e5Date(2026, 11, 10, 9, 5), label: "撤 A")
            let afterA = try EditStory.facts(w, id)
            #expect(afterA.amount == 1299 && afterA.next == "12.06" && afterA.skip == EditStory.key(2026, 11),
                    "撤 A 之后模板是 \(afterA)，预期 金额 1299、下一张 12.06、跳过 \(EditStory.key(2026, 11))")
            let rerun = try EditStory.run(w, id, at: e5Date(2026, 11, 10, 9, 10))
            #expect(rerun.isEmpty, "撤 A 之后 11.10 跑维护打了 \(rerun.count) 条")

            // 撤改价：价回到 9.99，下一张仍 12.06，跳过记号仍是 11 月。
            try EditStory.undo(w, edit, at: e5Date(2026, 11, 10, 9, 15), label: "撤改价")
            let afterEdit = try EditStory.facts(w, id)
            #expect(afterEdit.amount == 999, "撤改价之后金额是 \(afterEdit.amount)，预期 999")
            #expect(afterEdit.next == "12.06", "撤改价之后下一张是 \(afterEdit.next)，预期 12.06（不往回拨到 11.06）")
            #expect(afterEdit.skip == EditStory.key(2026, 11), "撤改价之后 skippedPeriodKey = \(afterEdit.skip)，预期 \(EditStory.key(2026, 11))")

            // 11.24 维护空；12.07 维护恰好 1 条 12.06 £9.99。
            let nov24 = try EditStory.run(w, id, at: e5Date(2026, 11, 24, 9, 41))
            #expect(nov24.isEmpty, "11.24 跑维护返回 \(nov24.count) 条，预期 0")
            #expect(EditStory.receipts(w, id) == ["10.06 999"], "11.24 之后小票是 \(EditStory.receipts(w, id))，预期只剩 [10.06 999]")
            let dec7 = try EditStory.run(w, id, at: e5Date(2026, 12, 7, 9, 0))
            #expect(dec7.count == 1, "12.07 跑维护返回 \(dec7.count) 条，预期恰好 1")
            #expect(EditStory.receipts(w, id) == ["10.06 999", "12.06 999"],
                    "12.07 之后小票是 \(EditStory.receipts(w, id))，预期 [10.06 999, 12.06 999]")
        }
    }

    // MARK: b

    @Test("b 同 a，固定进账（每月 20 号工资）：改金额之后自动进一期、撤那一期、再撤改金额 ⇒ 金额回去、下一张 01.20、12 月仍是跳过，12.20 不再进")
    func b_fixedIncome() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let bill = try EditStory.addSalary(w)
            let id = bill.id
            let first = try EditStory.run(w, id, at: e5Date(2026, 11, 21, 9, 0))
            try #require(first.count == 1, "前提：11.21 维护该进 11.20 那一笔，实际 \(first.count) 条")
            EditStory.pin(e5Date(2026, 11, 25, 9, 0))
            let edit = try BillsEngine.update(bill, amount: 3500, context: w.ctx, now: e5Date(2026, 11, 25, 9, 0))
            let a = try #require(try EditStory.run(w, id, at: e5Date(2026, 12, 21, 9, 0)).first, "前提：12.21 维护该进 12.20 那一笔")
            try #require(EditStory.receipts(w, id) == ["11.20 320000", "12.20 350000"], "前提：小票是 \(EditStory.receipts(w, id))")

            #expect(HistoryEngine.canUndo(edit, context: w.ctx) == false, "A 还在时 canUndo(改金额) 该为 false")
            try EditStory.undo(w, a, at: e5Date(2026, 12, 22, 9, 0), label: "撤 A")
            let afterA = try EditStory.facts(w, id)
            #expect(afterA.amount == 350000 && afterA.next == "01.20" && afterA.skip == EditStory.key(2026, 12),
                    "撤 A 之后模板是 \(afterA)，预期 金额 350000、下一张 01.20、跳过 \(EditStory.key(2026, 12))")
            #expect(try EditStory.run(w, id, at: e5Date(2026, 12, 22, 9, 10)).isEmpty, "撤 A 之后 12.22 跑维护又进了")

            try EditStory.undo(w, edit, at: e5Date(2026, 12, 22, 9, 15), label: "撤改金额")
            let afterEdit = try EditStory.facts(w, id)
            #expect(afterEdit.amount == 320000, "撤改金额之后金额是 \(afterEdit.amount)，预期 320000")
            #expect(afterEdit.next == "01.20", "撤改金额之后下一张是 \(afterEdit.next)，预期 01.20（不往回拨到 12.20）")
            #expect(afterEdit.skip == EditStory.key(2026, 12), "撤改金额之后 skippedPeriodKey = \(afterEdit.skip)，预期 \(EditStory.key(2026, 12))")

            #expect(try EditStory.run(w, id, at: e5Date(2026, 12, 23, 9, 0)).isEmpty, "12.23 跑维护又进了")
            #expect(EditStory.receipts(w, id) == ["11.20 320000"], "12.23 之后小票是 \(EditStory.receipts(w, id))，预期只剩 [11.20 320000]")
            let jan21 = try EditStory.run(w, id, at: e5Date(2027, 1, 21, 9, 0))
            #expect(jan21.count == 1, "01.21 跑维护返回 \(jan21.count) 条，预期恰好 1")
            #expect(EditStory.receipts(w, id) == ["11.20 320000", "01.20 320000"],
                    "01.21 之后小票是 \(EditStory.receipts(w, id))，预期 [11.20 320000, 01.20 320000]")
        }
    }

    // MARK: c

    @Test("c 改名：改名之后自动打一期、撤那一期、再撤改名 ⇒ 名字回去、下一张不往回拨、那一期不再打")
    func c_rename() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let (id, bill, _) = try EditStory.addVideoBill(w)
            EditStory.pin(e5Date(2026, 10, 20, 9, 0))
            let rename = try BillsEngine.update(bill, name: "影音会员", context: w.ctx, now: e5Date(2026, 10, 20, 9, 0))
            let a = try #require(try EditStory.run(w, id, at: e5Date(2026, 11, 7, 9, 0)).first, "前提：11.07 维护该打出 11.06 那一张")
            try #require(EditStory.receiptNames(w, id).last == "影音会员", "前提：11.06 那张按新名字打，实际 \(EditStory.receiptNames(w, id))")

            #expect(HistoryEngine.canUndo(rename, context: w.ctx) == false, "A 还在时 canUndo(改名) 该为 false")
            try EditStory.undo(w, a, at: e5Date(2026, 11, 10, 9, 5), label: "撤 A")
            try EditStory.undo(w, rename, at: e5Date(2026, 11, 10, 9, 15), label: "撤改名")
            let after = try EditStory.facts(w, id)
            #expect(after.name == "视频会员", "撤改名之后名字是「\(after.name)」，预期「视频会员」")
            #expect(after.next == "12.06", "撤改名之后下一张是 \(after.next)，预期 12.06（不往回拨到 11.06）")
            #expect(after.skip == EditStory.key(2026, 11), "撤改名之后 skippedPeriodKey = \(after.skip)，预期 \(EditStory.key(2026, 11))")

            #expect(try EditStory.run(w, id, at: e5Date(2026, 11, 24, 9, 41)).isEmpty, "11.24 跑维护又打了")
            #expect(EditStory.receipts(w, id) == ["10.06 999"], "11.24 之后小票是 \(EditStory.receipts(w, id))，预期只剩 [10.06 999]")
            let dec7 = try EditStory.run(w, id, at: e5Date(2026, 12, 7, 9, 0))
            #expect(dec7.count == 1, "12.07 跑维护返回 \(dec7.count) 条，预期恰好 1")
            #expect(EditStory.receiptNames(w, id).last == "视频会员", "12.06 那张的商户名是 \(EditStory.receiptNames(w, id))，预期旧名字「视频会员」")
        }
    }

    // MARK: d

    @Test("d 改日子（同一期里挪，6 号改 16 号：下一张 11.06 → 11.16）：11.16 自动打、撤它、再撤改日子 ⇒ 回到 6 号、下一张 12.06、跳过 = 11 月，11 月不再打")
    func d_changeDaySamePeriod() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let (id, bill, _) = try EditStory.addVideoBill(w)
            EditStory.pin(e5Date(2026, 10, 20, 9, 0))
            let edit = try BillsEngine.update(bill, day: 16, context: w.ctx, now: e5Date(2026, 10, 20, 9, 0))
            let moved = try EditStory.facts(w, id)
            try #require(moved.anchor == 16 && moved.next == "11.16", "前提：改日子之后模板是 \(moved)，预期 每月 16 号、下一张 11.16")
            let a = try #require(try EditStory.run(w, id, at: e5Date(2026, 11, 17, 9, 0)).first, "前提：11.17 维护该打出 11.16 那一张")
            try #require(EditStory.receipts(w, id) == ["10.06 999", "11.16 999"], "前提：小票是 \(EditStory.receipts(w, id))")

            #expect(HistoryEngine.canUndo(edit, context: w.ctx) == false, "A 还在时 canUndo(改日子) 该为 false")
            try EditStory.undo(w, a, at: e5Date(2026, 11, 18, 9, 0), label: "撤 A")
            let afterA = try EditStory.facts(w, id)
            #expect(afterA.anchor == 16 && afterA.next == "12.16" && afterA.skip == EditStory.key(2026, 11),
                    "撤 A 之后模板是 \(afterA)，预期 每月 16 号、下一张 12.16、跳过 \(EditStory.key(2026, 11))")
            try EditStory.undo(w, edit, at: e5Date(2026, 11, 18, 9, 5), label: "撤改日子")
            let afterEdit = try EditStory.facts(w, id)
            #expect(afterEdit.anchor == 6, "撤改日子之后每月 \(afterEdit.anchor) 号，预期 6 号")
            #expect(afterEdit.next == "12.06", "撤改日子之后下一张是 \(afterEdit.next)，预期 12.06（不往回拨到 11.06）")
            #expect(afterEdit.skip == EditStory.key(2026, 11), "撤改日子之后 skippedPeriodKey = \(afterEdit.skip)，预期 \(EditStory.key(2026, 11))")

            #expect(try EditStory.run(w, id, at: e5Date(2026, 11, 24, 9, 41)).isEmpty, "11.24 跑维护又打了")
            #expect(EditStory.receipts(w, id) == ["10.06 999"], "11.24 之后小票是 \(EditStory.receipts(w, id))，预期只剩 [10.06 999]")
            let dec7 = try EditStory.run(w, id, at: e5Date(2026, 12, 7, 9, 0))
            #expect(dec7.count == 1, "12.07 跑维护返回 \(dec7.count) 条，预期恰好 1")
            #expect(EditStory.receipts(w, id) == ["10.06 999", "12.06 999"],
                    "12.07 之后小票是 \(EditStory.receipts(w, id))，预期 [10.06 999, 12.06 999]")
        }
    }

    // MARK: e

    /// ⚠️ 起始状态是手工造的：`BillsEngine.update(day:)` 不会把下一张跨月挪（见文件头 e）。核的是「撤改日子」把没打过的 11.20 带回来、同时挡住撤掉的 12 月。
    @Test("e 改日子把这一期挪到下个月（手工造：下一张 11.20 → 12.05）：12.05 自动进、撤它、再撤改日子 ⇒ 回到 20 号、下一张 11.20（没打过的 11 月带回来）、跳过 = 12 月；维护补 11.20、12 月不进、之后 01.20 照常")
    func e_changeDayMovesThePeriodToNextMonth_syntheticStart() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let bill = try EditStory.addSalary(w)
            let id = bill.id
            EditStory.pin(e5Date(2026, 11, 10, 9, 0))
            let edit = try BillsEngine.update(bill, day: 5, context: w.ctx, now: e5Date(2026, 11, 10, 9, 0))
            // 手工把下一张挪到 12.05（模拟「这一期挪到了下个月」）。
            bill.nextDueDate = BankKit.occurrence(inMonthOf: e5Date(2026, 12, 5), day: 5)
            try w.ctx.save()
            let moved = try EditStory.facts(w, id)
            try #require(moved.anchor == 5 && moved.next == "12.05", "前提：造出来的模板是 \(moved)，预期 每月 5 号、下一张 12.05")
            let a = try #require(try EditStory.run(w, id, at: e5Date(2026, 12, 6, 9, 0)).first, "前提：12.06 维护该进 12.05 那一笔")
            try #require(EditStory.receipts(w, id) == ["12.05 320000"], "前提：小票是 \(EditStory.receipts(w, id))")

            try EditStory.undo(w, a, at: e5Date(2026, 12, 6, 9, 5), label: "撤 A")
            try EditStory.undo(w, edit, at: e5Date(2026, 12, 6, 9, 10), label: "撤改日子")
            let after = try EditStory.facts(w, id)
            #expect(after.anchor == 20, "撤改日子之后每月 \(after.anchor) 号，预期 20 号")
            #expect(after.next == "11.20", "撤改日子之后下一张是 \(after.next)，预期 11.20（没打过的 11 月带回来）")
            #expect(after.skip == EditStory.key(2026, 12), "撤改日子之后 skippedPeriodKey = \(after.skip)，预期 \(EditStory.key(2026, 12))")

            // 维护：补 11.20；12 月（12.20）不进；之后 01.20 照常。
            let dec7 = try EditStory.run(w, id, at: e5Date(2026, 12, 7, 9, 0))
            #expect(dec7.count == 1, "12.07 跑维护返回 \(dec7.count) 条，预期恰好 1（补 11.20）")
            #expect(EditStory.receipts(w, id) == ["11.20 320000"], "12.07 之后小票是 \(EditStory.receipts(w, id))，预期 [11.20 320000]")
            let dec21 = try EditStory.run(w, id, at: e5Date(2026, 12, 21, 9, 0))
            #expect(dec21.isEmpty, "12.21 跑维护返回 \(dec21.count) 条，预期 0（12 月是跳过）")
            #expect(EditStory.receipts(w, id) == ["11.20 320000"], "12.21 之后小票是 \(EditStory.receipts(w, id))，预期仍是 [11.20 320000]")
            let jan21 = try EditStory.run(w, id, at: e5Date(2027, 1, 21, 9, 0))
            #expect(jan21.count == 1, "01.21 跑维护返回 \(jan21.count) 条，预期恰好 1")
            #expect(EditStory.receipts(w, id) == ["11.20 320000", "01.20 320000"],
                    "01.21 之后小票是 \(EditStory.receipts(w, id))，预期 [11.20 320000, 01.20 320000]")
        }
    }

    @Test("e2 改日子（现有 update 真做得出的版本）：11.10 把 20 号改成 5 号（本期 11.20 照旧、下一期起按 5 号），11.20、12.05 各进一次、撤两期、再撤改日子 ⇒ 回到 20 号、下一张 01.20、跳过 = 12 月，再也不补进撤掉的两期")
    func e2_changeDayFromNextPeriodOn() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let bill = try EditStory.addSalary(w)
            let id = bill.id
            EditStory.pin(e5Date(2026, 11, 10, 9, 0))
            let edit = try BillsEngine.update(bill, day: 5, context: w.ctx, now: e5Date(2026, 11, 10, 9, 0))
            let moved = try EditStory.facts(w, id)
            try #require(moved.anchor == 5 && moved.next == "11.20", "前提：改日子之后模板是 \(moved)，预期 每月 5 号、下一张 11.20（本期照旧）")
            let nov = try #require(try EditStory.run(w, id, at: e5Date(2026, 11, 21, 9, 0)).first, "前提：11.21 维护该进 11.20 那一笔")
            let dec = try #require(try EditStory.run(w, id, at: e5Date(2026, 12, 6, 9, 0)).first, "前提：12.06 维护该进 12.05 那一笔")
            try #require(EditStory.receipts(w, id) == ["11.20 320000", "12.05 320000"], "前提：小票是 \(EditStory.receipts(w, id))")

            #expect(HistoryEngine.canUndo(edit, context: w.ctx) == false, "两期还在时 canUndo(改日子) 该为 false")
            try EditStory.undo(w, dec, at: e5Date(2026, 12, 7, 9, 0), label: "撤 12.05 那笔")
            try EditStory.undo(w, nov, at: e5Date(2026, 12, 7, 9, 5), label: "撤 11.20 那笔")
            try EditStory.undo(w, edit, at: e5Date(2026, 12, 7, 9, 10), label: "撤改日子")
            let after = try EditStory.facts(w, id)
            #expect(after.anchor == 20, "撤改日子之后每月 \(after.anchor) 号，预期 20 号")
            #expect(after.next == "01.20", "撤改日子之后下一张是 \(after.next)，预期 01.20（不往回拨）")
            #expect(after.skip == EditStory.key(2026, 12), "撤改日子之后 skippedPeriodKey = \(after.skip)，预期 \(EditStory.key(2026, 12))")

            #expect(try EditStory.run(w, id, at: e5Date(2026, 12, 8, 9, 0)).isEmpty, "12.08 跑维护又进了")
            #expect(EditStory.receipts(w, id).isEmpty, "12.08 之后小票是 \(EditStory.receipts(w, id))，预期一张不剩")
            #expect(try EditStory.run(w, id, at: e5Date(2027, 1, 6, 9, 0)).isEmpty, "01.06 跑维护又进了（下一张该是 01.20）")
            let jan21 = try EditStory.run(w, id, at: e5Date(2027, 1, 21, 9, 0))
            #expect(jan21.count == 1, "01.21 跑维护返回 \(jan21.count) 条，预期恰好 1")
            #expect(EditStory.receipts(w, id) == ["01.20 320000"], "01.21 之后小票是 \(EditStory.receipts(w, id))，预期 [01.20 320000]")
        }
    }

    // MARK: f

    @Test("f 「这月没有 · 跳过」：跳过 11 月，12 月自动打、撤它、再撤「跳过」⇒ 11 月补打、12 月不打（下一张 11.06、跳过 = 12 月）")
    func f_skipThisPeriod() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let (id, bill, _) = try EditStory.addVideoBill(w)
            EditStory.pin(e5Date(2026, 11, 2, 9, 0))
            let skip = try BillsEngine.skipThisPeriod(bill, context: w.ctx, now: e5Date(2026, 11, 2, 9, 0))
            let skipped = try EditStory.facts(w, id)
            try #require(skipped.next == "12.06" && skipped.skip == EditStory.key(2026, 11), "前提：跳过之后模板是 \(skipped)，预期 下一张 12.06、跳过 \(EditStory.key(2026, 11))")
            let a = try #require(try EditStory.run(w, id, at: e5Date(2026, 12, 7, 9, 0)).first, "前提：12.07 维护该打出 12.06 那一张")
            try #require(EditStory.receipts(w, id) == ["10.06 999", "12.06 999"], "前提：小票是 \(EditStory.receipts(w, id))")

            #expect(HistoryEngine.canUndo(skip, context: w.ctx) == false, "A 还在时 canUndo(跳过) 该为 false")
            try EditStory.undo(w, a, at: e5Date(2026, 12, 8, 9, 0), label: "撤 A")
            try EditStory.undo(w, skip, at: e5Date(2026, 12, 8, 9, 5), label: "撤跳过")
            let after = try EditStory.facts(w, id)
            #expect(after.next == "11.06", "撤「跳过」之后下一张是 \(after.next)，预期 11.06（11 月补回来）")
            #expect(after.skip == EditStory.key(2026, 12), "撤「跳过」之后 skippedPeriodKey = \(after.skip)，预期 \(EditStory.key(2026, 12))")

            // 维护：11 月补打一张，12 月不打。
            let dec9 = try EditStory.run(w, id, at: e5Date(2026, 12, 9, 9, 0))
            #expect(dec9.count == 1, "12.09 跑维护返回 \(dec9.count) 条，预期恰好 1（补 11.06）")
            #expect(EditStory.receipts(w, id) == ["10.06 999", "11.06 999"], "12.09 之后小票是 \(EditStory.receipts(w, id))，预期 [10.06 999, 11.06 999]")
            let end = try EditStory.facts(w, id)
            #expect(end.next == "01.06", "12.09 维护之后下一张是 \(end.next)，预期 01.06（12.06 那一期照跳过的算）")
            let jan7 = try EditStory.run(w, id, at: e5Date(2027, 1, 7, 9, 0))
            #expect(jan7.count == 1, "01.07 跑维护返回 \(jan7.count) 条，预期恰好 1")
            #expect(EditStory.receipts(w, id) == ["10.06 999", "11.06 999", "01.06 999"],
                    "01.07 之后小票是 \(EditStory.receipts(w, id))，预期 [10.06 999, 11.06 999, 01.06 999]")
        }
    }

    // MARK: g

    /// 停 / 再开怎么动下一张：停（`BillsEngine.stop`）只把 `isActive` 关掉，下一张不动；再开（`resume`）从明天起的第一期（`nextFutureDueDate`），停着的几期不补。
    /// 路线：10.20 停（Sp：打之前 = 在跑、下一张 11.06）→ 11.20 再开（Rz：打之前 = 停着、下一张 11.06；再开之后 = 在跑、下一张 12.06）→ 12.07 自动打 12.06（A）→ 撤 A → 撤 Rz → 撤 Sp。
    /// 撤 Rz = 回到停着；撤 Sp = 回到没停过：下一张 11.06 从来没打过（停着那阵子没补），撤「停」本来就该把它带回来；改前整份写回 ⇒ 12.06 也一起被重新打。
    @Test("g 停 / 再开：再开之后自动打一期、撤它、撤再开、撤停 ⇒ 撤掉的 12.06 不回来（11.06 是停着时没打的，撤「停」时补上）")
    func g_stopAndResume() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let (id, bill, _) = try EditStory.addVideoBill(w)
            EditStory.pin(e5Date(2026, 10, 20, 9, 0))
            let stop = try BillsEngine.stop(bill, context: w.ctx, now: e5Date(2026, 10, 20, 9, 0))
            EditStory.pin(e5Date(2026, 11, 20, 9, 0))
            let resume = try BillsEngine.resume(bill, context: w.ctx, now: e5Date(2026, 11, 20, 9, 0))
            let resumed = try EditStory.facts(w, id)
            try #require(resumed.active && resumed.next == "12.06", "前提：再开之后模板是 \(resumed)，预期 在跑、下一张 12.06（停着的 11.06 不补）")
            let a = try #require(try EditStory.run(w, id, at: e5Date(2026, 12, 7, 9, 0)).first, "前提：12.07 维护该打出 12.06 那一张")
            try #require(EditStory.receipts(w, id) == ["10.06 999", "12.06 999"], "前提：小票是 \(EditStory.receipts(w, id))")

            #expect(HistoryEngine.canUndo(resume, context: w.ctx) == false, "A 还在时 canUndo(再开) 该为 false")
            try EditStory.undo(w, a, at: e5Date(2026, 12, 8, 9, 0), label: "撤 A")
            try EditStory.undo(w, resume, at: e5Date(2026, 12, 8, 9, 5), label: "撤再开")
            let stopped = try EditStory.facts(w, id)
            #expect(stopped.active == false, "撤再开之后该是停着，实际在跑")
            #expect(stopped.next == "11.06", "撤再开之后（停着）下一张是 \(stopped.next)，预期 11.06（停只关开关、不动下一张）")
            #expect(stopped.skip == EditStory.key(2026, 12), "撤再开之后 skippedPeriodKey = \(stopped.skip)，预期 \(EditStory.key(2026, 12))（挡住撤掉的 12 月）")
            #expect(try EditStory.run(w, id, at: e5Date(2026, 12, 8, 9, 10)).isEmpty, "停着时跑维护不该打")

            try EditStory.undo(w, stop, at: e5Date(2026, 12, 8, 9, 15), label: "撤停")
            let running = try EditStory.facts(w, id)
            #expect(running.active, "撤停之后该在跑，实际停着")
            #expect(running.next == "11.06", "撤停之后下一张是 \(running.next)，预期 11.06（停着时没打的那一期带回来）")
            #expect(running.skip == EditStory.key(2026, 12), "撤停之后 skippedPeriodKey = \(running.skip)，预期 \(EditStory.key(2026, 12))")

            // 维护：只补 11.06；撤掉的 12.06 不回来；之后 01.06 照常。
            let dec9 = try EditStory.run(w, id, at: e5Date(2026, 12, 9, 9, 0))
            #expect(dec9.count == 1, "12.09 跑维护返回 \(dec9.count) 条，预期恰好 1（补 11.06；改前是 2 条，连 12.06 一起又打）")
            #expect(EditStory.receipts(w, id) == ["10.06 999", "11.06 999"], "12.09 之后小票是 \(EditStory.receipts(w, id))，预期 [10.06 999, 11.06 999]")
            let jan7 = try EditStory.run(w, id, at: e5Date(2027, 1, 7, 9, 0))
            #expect(jan7.count == 1, "01.07 跑维护返回 \(jan7.count) 条，预期恰好 1")
            #expect(EditStory.receipts(w, id) == ["10.06 999", "11.06 999", "01.06 999"],
                    "01.07 之后小票是 \(EditStory.receipts(w, id))，预期 [10.06 999, 11.06 999, 01.06 999]")
        }
    }

    // MARK: i

    @Test("i 改价之后连着自动打两期（11.06 / 12.06）：撤 12.06、撤 11.06、再撤改价 ⇒ 价回去、下一张 01.06、跳过 = 12 月，两期都不回来")
    func i_priceEditThenTwoPeriods() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let (id, bill, _) = try EditStory.addVideoBill(w)
            EditStory.pin(e5Date(2026, 10, 20, 9, 0))
            let edit = try BillsEngine.update(bill, amount: 12.99, context: w.ctx, now: e5Date(2026, 10, 20, 9, 0))
            let nov = try #require(try EditStory.run(w, id, at: e5Date(2026, 11, 7, 9, 0)).first, "前提：11.07 维护该打出 11.06 那一张")
            let dec = try #require(try EditStory.run(w, id, at: e5Date(2026, 12, 7, 9, 0)).first, "前提：12.07 维护该打出 12.06 那一张")
            try #require(EditStory.receipts(w, id) == ["10.06 999", "11.06 1299", "12.06 1299"], "前提：小票是 \(EditStory.receipts(w, id))")

            try EditStory.undo(w, dec, at: e5Date(2026, 12, 8, 9, 0), label: "撤 12.06")
            try EditStory.undo(w, nov, at: e5Date(2026, 12, 8, 9, 5), label: "撤 11.06")
            try EditStory.undo(w, edit, at: e5Date(2026, 12, 8, 9, 10), label: "撤改价")
            let after = try EditStory.facts(w, id)
            #expect(after.amount == 999, "撤改价之后金额是 \(after.amount)，预期 999")
            #expect(after.next == "01.06", "撤改价之后下一张是 \(after.next)，预期 01.06（不往回拨）")
            #expect(after.skip == EditStory.key(2026, 12), "撤改价之后 skippedPeriodKey = \(after.skip)，预期 \(EditStory.key(2026, 12))")

            #expect(try EditStory.run(w, id, at: e5Date(2026, 12, 9, 9, 0)).isEmpty, "12.09 跑维护又打了")
            #expect(EditStory.receipts(w, id) == ["10.06 999"], "12.09 之后小票是 \(EditStory.receipts(w, id))，预期只剩 [10.06 999]")
            let jan7 = try EditStory.run(w, id, at: e5Date(2027, 1, 7, 9, 0))
            #expect(jan7.count == 1, "01.07 跑维护返回 \(jan7.count) 条，预期恰好 1")
            #expect(EditStory.receipts(w, id) == ["10.06 999", "01.06 999"], "01.07 之后小票是 \(EditStory.receipts(w, id))，预期 [10.06 999, 01.06 999]")
        }
    }

    // MARK: j

    @Test("j 改价夹在两期中间（11.06 → 改价 → 12.06）：撤 12.06、撤改价、再撤 11.06 ⇒ 价回去、下一张 01.06 不被拨回、跳过 = 12 月")
    func j_priceEditBetweenTwoPeriods() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let (id, bill, _) = try EditStory.addVideoBill(w)
            let nov = try #require(try EditStory.run(w, id, at: e5Date(2026, 11, 7, 9, 0)).first, "前提：11.07 维护该打出 11.06 那一张")
            EditStory.pin(e5Date(2026, 11, 10, 9, 0))
            let edit = try BillsEngine.update(bill, amount: 12.99, context: w.ctx, now: e5Date(2026, 11, 10, 9, 0))
            let dec = try #require(try EditStory.run(w, id, at: e5Date(2026, 12, 7, 9, 0)).first, "前提：12.07 维护该打出 12.06 那一张")
            try #require(EditStory.receipts(w, id) == ["10.06 999", "11.06 999", "12.06 1299"], "前提：小票是 \(EditStory.receipts(w, id))")

            try EditStory.undo(w, dec, at: e5Date(2026, 12, 8, 9, 0), label: "撤 12.06")
            try EditStory.undo(w, edit, at: e5Date(2026, 12, 8, 9, 5), label: "撤改价")
            let afterEdit = try EditStory.facts(w, id)
            #expect(afterEdit.amount == 999 && afterEdit.next == "01.06" && afterEdit.skip == EditStory.key(2026, 12),
                    "撤改价之后模板是 \(afterEdit)，预期 金额 999、下一张 01.06、跳过 \(EditStory.key(2026, 12))")
            try EditStory.undo(w, nov, at: e5Date(2026, 12, 8, 9, 10), label: "撤 11.06")
            let after = try EditStory.facts(w, id)
            #expect(after.next == "01.06", "撤 11.06 之后下一张是 \(after.next)，预期 01.06（不往回拨）")
            #expect(after.skip == EditStory.key(2026, 12), "撤 11.06 之后 skippedPeriodKey = \(after.skip)，预期 \(EditStory.key(2026, 12))")

            #expect(try EditStory.run(w, id, at: e5Date(2026, 12, 9, 9, 0)).isEmpty, "12.09 跑维护又打了")
            #expect(EditStory.receipts(w, id) == ["10.06 999"], "12.09 之后小票是 \(EditStory.receipts(w, id))，预期只剩 [10.06 999]")
        }
    }

    // MARK: k

    @Test("k（对照）撤一次改价而之后没有撤掉过的自动打：和改动之前的整份模板逐字相同（下一张、跳过记号都照改价之前）")
    func k_noUndoneAutoPostAfterTheEdit() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let (id, bill, _) = try EditStory.addVideoBill(w)
            let before = try EditStory.facts(w, id)
            EditStory.pin(e5Date(2026, 10, 20, 9, 0))
            let edit = try BillsEngine.update(bill, amount: 12.99, context: w.ctx, now: e5Date(2026, 10, 20, 9, 0))
            try EditStory.undo(w, edit, at: e5Date(2026, 10, 21, 9, 0), label: "撤改价")
            let after = try EditStory.facts(w, id)
            #expect(after == before, "撤改价之后模板是 \(after)，预期与改价之前一样 \(before)")
            #expect(after.next == "11.06" && after.skip == "nil", "下一张 \(after.next)、跳过 \(after.skip)，预期 11.06 / nil")
        }
    }

    // MARK: m

    /// 数据模型的限制：模板上只有一个 `skippedPeriodKey`，装得下一期。撤「跳过」本该把 11 月带回来，但同时还得挡住撤掉的 12 月和 1 月（两期），一个记号装不下 ⇒
    /// 退成「下一张越过最晚那一期」：撤掉的两期不回来，代价是 11 月也不补。钉住这个已知的代价（要补就得给模板加字段，所有者没要求）。
    @Test("m（已知限制）跳过 11 月，12 月、1 月各自动打一次，撤 1 月、撤 12 月、再撤「跳过」⇒ 下一张 02.06、跳过 = 1 月：撤掉的两期不回来，11 月也不补")
    func m_skipRecordHoldsOnlyOnePeriod() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let (id, bill, _) = try EditStory.addVideoBill(w)
            EditStory.pin(e5Date(2026, 11, 2, 9, 0))
            let skip = try BillsEngine.skipThisPeriod(bill, context: w.ctx, now: e5Date(2026, 11, 2, 9, 0))
            let dec = try #require(try EditStory.run(w, id, at: e5Date(2026, 12, 7, 9, 0)).first, "前提：12.07 维护该打出 12.06 那一张")
            let jan = try #require(try EditStory.run(w, id, at: e5Date(2027, 1, 7, 9, 0)).first, "前提：01.07 维护该打出 01.06 那一张")
            try #require(EditStory.receipts(w, id) == ["10.06 999", "12.06 999", "01.06 999"], "前提：小票是 \(EditStory.receipts(w, id))")

            try EditStory.undo(w, jan, at: e5Date(2027, 1, 8, 9, 0), label: "撤 01.06")
            try EditStory.undo(w, dec, at: e5Date(2027, 1, 8, 9, 5), label: "撤 12.06")
            try EditStory.undo(w, skip, at: e5Date(2027, 1, 8, 9, 10), label: "撤跳过")
            let after = try EditStory.facts(w, id)
            #expect(after.next == "02.06", "撤「跳过」之后下一张是 \(after.next)，预期 02.06（越过撤掉的最晚一期）")
            #expect(after.skip == EditStory.key(2027, 1), "撤「跳过」之后 skippedPeriodKey = \(after.skip)，预期 \(EditStory.key(2027, 1))")
            #expect(try EditStory.run(w, id, at: e5Date(2027, 1, 9, 9, 0)).isEmpty, "01.09 跑维护又打了")
            #expect(EditStory.receipts(w, id) == ["10.06 999"], "01.09 之后小票是 \(EditStory.receipts(w, id))，预期只剩 [10.06 999]（11 月也没补）")
        }
    }
}
