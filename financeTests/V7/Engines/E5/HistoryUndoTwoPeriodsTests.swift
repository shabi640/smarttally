//
//  HistoryUndoTwoPeriodsTests.swift
//  financeTests · v7 引擎 E5 · 撤自动打 / 自动进的固定账单：连撤两期（先撤新的、再撤旧的）
//
//  核什么：固定账单 / 固定进账连着两期都自动打（进）出来之后，用户先撤后来那一期、再撤先来那一期，下一趟维护**不许**把先撤的那一期又打一遍。
//  原因（RULINGS H3-88 的执行器 `HistoryEngine.undo`）：撤一张自动打出来的那一期，是把「打那一期之前」的整份模板写回去、再把那一期记成跳过（下一张前进一期）。
//  先撤新的时模板已经被写成「下一张往后走了一期、跳过记号 = 新的那一期」；再撤旧的时如果又拿「打旧那一期之前」的模板盖回去，
//  下一张就被拨回已经撤过的那一期、跳过记号也变回旧的那一期 ⇒ 下一趟维护把新的那一期又打了出来（工资还会连金库自动存再存一次）。
//  所以撤旧的这一次，下一张和跳过记号必须照撤完新的之后的样子，不往回拨、不盖掉。
//
//  U1  固定进账（工资）两个月各自动进一次（两趟维护），先撤新的、再撤旧的：撤完旧的之后下一张仍是 01.20、跳过记号仍是 12 月那一期，再跑维护不再进。
//  U2  同 U1，但一趟维护补进两期（出门一个多月没开 App）。
//  U3  同 U1，模板是支出（固定账单）。
//  U4  对照：只撤新的那一个，再跑维护不会又打、旧的那张还在。
//  U5  对照：新的还在时撤旧的 ⇒ 撤不了、一行不写（`HistoryEngine+UndoCheck.swift` 的判定，不归这次改动）。
//  U6  工资带金库自动存（`IncomeEngine.applyPayday`）：两期都自动进、先撤新再撤旧、再跑维护 ⇒ 不再进、自动存的存取行不多出来、目标存着的钱回到最早的样子。
//
//  夹具里不用真公司名。⛔ 不连网、不出现任何 key、不跑真模型。
//  跑维护会写 `StreetSettings.lastBillsRunAt` / `lastPaydayAt`：每条测试前后照原样放回去（同 `R5BUndoIncomeTests`）。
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
private enum TwoPeriods {

    /// 这条模板打出来的小票，旧 → 新。
    static func printed(_ w: E5World, _ id: UUID) -> [Transaction] {
        let rows: [Transaction] = w.transactions.filter { $0.billID == id }
        return rows.sorted { $0.date < $1.date }
    }

    /// 这条模板打出来的小票的日子（"11.20" 这种），旧 → 新。
    static func printedDays(_ w: E5World, _ id: UUID) -> [String] {
        printed(w, id).map { STDates.md($0.date) }
    }

    /// 回执里挑出「这条模板」那一期的（`entityIDs` 含模板 id）。
    static func records(of id: UUID, in all: [ChangeRecord]) -> [ChangeRecord] {
        all.filter { $0.entityIDs.contains(id) }
    }

    /// 加一条每月 20 号发工资的固定进账（单位名是编的），第一张 11.20。
    static func addSalary(_ w: E5World) throws -> UUID {
        let added = try BillsEngine.add(name: "UT2 公司", amount: 3200, currency: "GBP", day: 20, shop: nil,
                                        income: .salary, context: w.ctx, now: e5Date(2026, 10, 25))
        return try #require(added.entityIDs.first)
    }

    /// 撤新的（`newer`）→（可选）核撤完之后的样子 → 撤旧的（`older`）→（可选）核「不往回拨、不盖掉」→ 再跑一趟维护 → 核一张都不该再打。
    /// - Parameters:
    ///   - newerDate: 新的那张小票的日子（撤之前取的）。
    ///   - midwayNext: 撤完新的之后模板的下一张该是哪天（"01.20"）；nil = 不核这一步（U2 不核：补打两期那一趟的中间态不是这条测试要钉的）。
    ///   - keptNext: 撤完旧的之后、再跑维护之前，模板的下一张还该是哪天（"01.20"，不往回拨到被撤的那一期）。
    ///   - rerunAt: 最后再跑维护的时刻。
    static func undoNewerThenOlder(_ w: E5World, id: UUID, older: ChangeRecord, newer: ChangeRecord, newerDate: Date,
                                   midwayNext: String?, keptNext: String, rerunAt: Date) throws {
        let newerDay = STDates.md(newerDate)
        let newerKey = BankKit.periodKey(for: newerDate)

        // 撤新的。
        let canNewer = HistoryEngine.canUndo(newer, context: w.ctx)
        #expect(canNewer, "前提：新的那条刚打完，应当撤得了；canUndo(新) = false")
        do { try HistoryEngine.undo(newer, context: w.ctx) } catch {
            Issue.record("undo(新) 抛了：\(error)；canUndo(新) = \(canNewer)")
            return
        }
        if let midwayNext {
            let daysAfterNewer = printedDays(w, id)
            #expect(!daysAfterNewer.contains(newerDay), "撤完新的（\(newerDay)）那张还在；剩下的小票日子 \(daysAfterNewer)")
            let template = try #require(BillsEngine.bill(id: id, context: w.ctx))
            let next = STDates.md(template.nextDueDate)
            #expect(next == midwayNext, "撤完新的之后模板下一张是 \(next)，预期 \(midwayNext)")
            let key = template.skippedPeriodKey ?? "nil"
            #expect(key == newerKey, "撤完新的之后 skippedPeriodKey = \(key)，预期 \(newerKey)（\(newerDay) 那一期）")
        }

        // 撤旧的。
        let canOlder = HistoryEngine.canUndo(older, context: w.ctx)
        #expect(canOlder, "前提：撤完新的之后，旧的那条还撤得了；canUndo(旧) = false 说明是「撤不了」，不是「撤了出事」")
        do { try HistoryEngine.undo(older, context: w.ctx) } catch {
            Issue.record("undo(旧) 抛了：\(error)；canUndo(旧) = \(canOlder)（撤不了 = 守住了，不是撤了出事）")
            return
        }

        // 撤完旧的、再跑维护之前：下一张不往回拨、跳过记号不盖掉。
        let afterOlder = try #require(BillsEngine.bill(id: id, context: w.ctx))
        let nextAfterOlder = STDates.md(afterOlder.nextDueDate)
        let keyAfterOlder = afterOlder.skippedPeriodKey ?? "nil"
        #expect(nextAfterOlder == keptNext, "撤完旧的之后（再跑维护之前）模板下一张是 \(nextAfterOlder)，预期仍是 \(keptNext)（不往回拨）")
        #expect(keyAfterOlder == newerKey, "撤完旧的之后 skippedPeriodKey = \(keyAfterOlder)，预期仍是 \(newerKey)（\(newerDay) 那一期，不盖掉）")

        // 再跑一趟维护。
        let rerun = try BillsEngine.runDue(context: w.ctx, now: rerunAt)
        let left = printedDays(w, id)
        let diag = "rerun 条数 \(rerun.count)；剩下的小票日子 \(left)；撤完旧的之后（rerun 之前）模板下一张 \(nextAfterOlder)、skippedPeriodKey \(keyAfterOlder)"
        #expect(rerun.isEmpty, "撤完新旧两条之后再跑维护又打了：\(diag)")
        #expect(left.isEmpty, "撤完新旧两条之后这条模板的小票不该剩：\(diag)")
    }
}

// MARK: - 套件

@Suite(.v7Serial) @MainActor
struct HistoryUndoTwoPeriodsTests {

    // MARK: U1

    @Test("U1 固定进账两个月各自动进一次，先撤新的再撤旧的：下一张不往回拨、跳过记号不盖掉，再跑维护不把新的那个月又进一遍")
    func u1_undoNewerThenOlder_fixedIncome() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let id = try TwoPeriods.addSalary(w)
            let first = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 21, 9, 0))
            let second = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 12, 21, 9, 0))
            let olderList = TwoPeriods.records(of: id, in: first)
            let newerList = TwoPeriods.records(of: id, in: second)
            try #require(olderList.count == 1, "前提：第一趟维护恰好 1 条回执含这条模板")
            try #require(newerList.count == 1, "前提：第二趟维护恰好 1 条回执含这条模板")
            let days = TwoPeriods.printedDays(w, id)
            guard days == ["11.20", "12.20"] else {
                Issue.record("前提不成立：模板打出来的小票日子是 \(days)，预期 [11.20, 12.20]")
                return
            }
            let newerDate = try #require(TwoPeriods.printed(w, id).last).date
            try TwoPeriods.undoNewerThenOlder(w, id: id, older: olderList[0], newer: newerList[0], newerDate: newerDate,
                                              midwayNext: "01.20", keptNext: "01.20", rerunAt: e5Date(2026, 12, 22, 9, 0))
        }
    }

    // MARK: U2

    @Test("U2 一次维护补打两期，同样先撤新的再撤旧的")
    func u2_undoNewerThenOlder_caughtUpTwoPeriodsInOneRun() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let id = try TwoPeriods.addSalary(w)
            let recs = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 12, 21, 9, 0))
            try #require(recs.count == 2, "前提：一次维护补打两期，返回 2 条回执")
            let txs = TwoPeriods.printed(w, id)
            let days = txs.map { STDates.md($0.date) }
            guard days == ["11.20", "12.20"] else {
                Issue.record("前提不成立：模板打出来的小票日子是 \(days)，预期 [11.20, 12.20]")
                return
            }
            let olderTx = txs[0], newerTx = txs[1]
            let older = try #require(recs.first { $0.entityIDs.contains(olderTx.id) }, "前提：认得出 11.20 那张对应的回执")
            let newer = try #require(recs.first { $0.entityIDs.contains(newerTx.id) }, "前提：认得出 12.20 那张对应的回执")
            try #require(older.id != newer.id, "前提：两期是两条不同的回执")
            try TwoPeriods.undoNewerThenOlder(w, id: id, older: older, newer: newer, newerDate: newerTx.date,
                                              midwayNext: nil, keptNext: "01.20", rerunAt: e5Date(2026, 12, 22, 9, 0))
        }
    }

    // MARK: U3

    @Test("U3 同一个毛病在固定账单（支出）上")
    func u3_undoNewerThenOlder_fixedBill() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let added = try BillsEngine.add(name: "UT2 房租", amount: 1200, currency: "GBP", day: 6, shop: nil,
                                            context: w.ctx, now: e5Date(2026, 10, 25))
            let id = try #require(added.entityIDs.first)
            let first = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 7, 9, 0))
            let second = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 12, 7, 9, 0))
            let olderList = TwoPeriods.records(of: id, in: first)
            let newerList = TwoPeriods.records(of: id, in: second)
            try #require(olderList.count == 1, "前提：第一趟维护恰好 1 条回执含这条模板")
            try #require(newerList.count == 1, "前提：第二趟维护恰好 1 条回执含这条模板")
            let days = TwoPeriods.printedDays(w, id)
            guard days == ["11.06", "12.06"] else {
                Issue.record("前提不成立：模板打出来的小票日子是 \(days)，预期 [11.06, 12.06]")
                return
            }
            let newerDate = try #require(TwoPeriods.printed(w, id).last).date
            try TwoPeriods.undoNewerThenOlder(w, id: id, older: olderList[0], newer: newerList[0], newerDate: newerDate,
                                              midwayNext: "01.06", keptNext: "01.06", rerunAt: e5Date(2026, 12, 8, 9, 0))
        }
    }

    // MARK: U4

    @Test("U4（对照）只撤新的那一个，再跑维护不会又打、旧的那张还在")
    func u4_undoOnlyTheNewer() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let id = try TwoPeriods.addSalary(w)
            let first = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 21, 9, 0))
            let second = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 12, 21, 9, 0))
            let olderList = TwoPeriods.records(of: id, in: first)
            let newerList = TwoPeriods.records(of: id, in: second)
            try #require(olderList.count == 1, "前提：第一趟维护恰好 1 条回执含这条模板")
            try #require(newerList.count == 1, "前提：第二趟维护恰好 1 条回执含这条模板")
            let days = TwoPeriods.printedDays(w, id)
            guard days == ["11.20", "12.20"] else {
                Issue.record("前提不成立：模板打出来的小票日子是 \(days)，预期 [11.20, 12.20]")
                return
            }
            let newer = newerList[0]
            let canNewer = HistoryEngine.canUndo(newer, context: w.ctx)
            #expect(canNewer, "前提：新的那条刚打完，应当撤得了；canUndo(新) = false")
            do { try HistoryEngine.undo(newer, context: w.ctx) } catch {
                Issue.record("undo(新) 抛了：\(error)")
                return
            }
            let rerun = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 12, 22, 9, 0))
            let left = TwoPeriods.printedDays(w, id)
            #expect(rerun.isEmpty, "只撤新的之后再跑维护又打了 \(rerun.count) 条；剩下的小票日子 \(left)")
            #expect(left == ["11.20"], "只撤新的之后小票日子是 \(left)，预期只剩 [11.20]")
        }
    }

    // MARK: U5

    @Test("U5（对照）新的还在时撤旧的 ⇒ 撤不了、一行不写")
    func u5_undoingOlderWhileNewerIsStillThereIsRefused() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let id = try TwoPeriods.addSalary(w)
            let first = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 21, 9, 0))
            _ = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 12, 21, 9, 0))
            let olderList = TwoPeriods.records(of: id, in: first)
            try #require(olderList.count == 1, "前提：第一趟维护恰好 1 条回执含这条模板")
            let older = olderList[0]
            let templateBefore = try #require(BillsEngine.bill(id: id, context: w.ctx))
            let nextBefore = STDates.md(templateBefore.nextDueDate)
            let canOlder = HistoryEngine.canUndo(older, context: w.ctx)
            #expect(canOlder == false, "新的那期还在时，旧的那条 canUndo(旧) = \(canOlder)，预期 false")
            #expect(throws: (any Error).self) { try HistoryEngine.undo(older, context: w.ctx) }
            let left = TwoPeriods.printedDays(w, id)
            #expect(left == ["11.20", "12.20"], "撤不了之后小票日子是 \(left)，预期仍是 [11.20, 12.20]")
            let templateAfter = try #require(BillsEngine.bill(id: id, context: w.ctx))
            let nextAfter = STDates.md(templateAfter.nextDueDate)
            #expect(nextAfter == nextBefore, "撤不了之后模板下一张从 \(nextBefore) 变成了 \(nextAfter)")
            #expect(older.undoneAt == nil, "撤不了之后旧回执竟被标成已撤销")
        }
    }

    // MARK: U6

    /// 工资发出来顺带自动存进目标（目标 £3,000、每次发工资存 £300，照 `IncomeEngine.applyPayday` 的口径：没存满、同币种、设了自动存）。
    /// 两期都自动进 ⇒ 目标存着 £600、两张自动存的存取行；先撤 12 月、再撤 11 月（回执里自动存的那几张跟着一起退）；
    /// 再跑维护：工资不再进、自动存的存取行一张都不多出来、目标存着的钱回到最早的样子（£0）。
    @Test("U6 工资带金库自动存：两期都自动进、先撤新再撤旧、再跑维护 ⇒ 不再进、自动存的存取行不多出来、目标回到最早的样子")
    func u6_undoNewerThenOlder_salaryWithAutoSave() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let goalRecord = try VaultEngine.addGoal(name: "UT2 旅行", target: 3000, currency: "GBP", autoSaveAmount: 300,
                                                     context: w.ctx, now: e5Date(2026, 10, 25))
            let goalID = try #require(goalRecord.entityIDs.first)
            let goal = try #require(VaultEngine.goal(id: goalID, context: w.ctx), "前提：目标建出来了")
            let haveAtStart = e5Cents(VaultEngine.have(goal, context: w.ctx))
            #expect(haveAtStart == 0, "前提：新目标存着 £\(Double(haveAtStart) / 100)，预期 £0")

            let id = try TwoPeriods.addSalary(w)
            let first = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 21, 9, 0))
            let second = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 12, 21, 9, 0))
            let olderList = TwoPeriods.records(of: id, in: first)
            let newerList = TwoPeriods.records(of: id, in: second)
            try #require(olderList.count == 1, "前提：第一趟维护恰好 1 条回执含这条模板")
            try #require(newerList.count == 1, "前提：第二趟维护恰好 1 条回执含这条模板")
            let days = TwoPeriods.printedDays(w, id)
            guard days == ["11.20", "12.20"] else {
                Issue.record("前提不成立：模板打出来的小票日子是 \(days)，预期 [11.20, 12.20]")
                return
            }
            let autoSavedBefore = w.transactions.filter { $0.source == ReceiptSource.autoSave }
            let haveAfterBoth = e5Cents(VaultEngine.have(goal, context: w.ctx))
            #expect(autoSavedBefore.count == 2, "前提：两期各自动存一笔，共 \(autoSavedBefore.count) 笔，预期 2")
            #expect(haveAfterBoth == 60000, "前提：两期之后目标存着 \(haveAfterBoth) 便士，预期 60000")

            let newerDate = try #require(TwoPeriods.printed(w, id).last).date
            try TwoPeriods.undoNewerThenOlder(w, id: id, older: olderList[0], newer: newerList[0], newerDate: newerDate,
                                              midwayNext: "01.20", keptNext: "01.20", rerunAt: e5Date(2026, 12, 22, 9, 0))

            let autoSavedLeft = w.transactions.filter { $0.source == ReceiptSource.autoSave }
            #expect(autoSavedLeft.isEmpty, "撤完新旧两条、再跑维护之后还剩 \(autoSavedLeft.count) 笔自动存的存取行，预期 0")
            let haveLeft = e5Cents(VaultEngine.have(goal, context: w.ctx))
            #expect(haveLeft == haveAtStart, "目标存着 \(haveLeft) 便士，预期回到最早的 \(haveAtStart)")
        }
    }
}
