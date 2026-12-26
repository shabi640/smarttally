//
//  HistoryUndoAutoSaveWithdrawnTests.swift
//  financeTests · v7 引擎 E5 · 存进目标里的钱（自动存的、手动「存一笔」的），之后那个目标被取过钱的，撤不了：要先撤那次取钱
//
//  规矩（所有者选了乙，原话「取过钱的就不让撤，要先撤那次取钱」）：工资自动进时顺带自动存了一笔进目标（`ReceiptSource.autoSave`），用户之后从那个目标里取过钱，再去撤那笔工资
//  ⇒ 撤销会把自动存的那笔一起删掉，目标里的钱变成负数。所以撤不了、一行不写，原因沿用 `HistoryUndoAudit.changedRefusal` 的句式
//  （「这个目标之后又被改过（「<取钱那条回执的标题>」），先撤那一条。」），点名那次取钱（`laterRecordID`）。
//  手动「存一笔」是同一件事（总控 2026-11-17 定）：撤一条会把存进目标的钱退掉的回执（要删的行里有库里还在、金额为正、挂着目标的存取行 —— 自动存的、手动存的、掌柜替你存的都算），
//  之后（没撤的）有别的回执取过同一个目标的钱 ⇒ 撤不了（见 f）。
//
//  世界：空库（`E5World(fixture: false)`）；目标「旅行」£3,000、每次发工资自动存 £300；每月 20 号的工资（第一张 11.20）；11.21 维护自动进 11.20（A）。
//
//  a  取出 £300（W）之后：canUndo(A) 假、拒绝原因 changedLater、点名 W、中英两句逐字；undo(A) 抛 conflict；库一行没动。
//  b  那次取钱撤得了：撤 W ⇒ 目标 £300；再撤 A ⇒ 撤成、目标 £0、不为负。（这一条改代码之前就是绿的。）
//  c  只取了一部分（£50）⇒ 同样撤不了。
//  d  取钱在这笔进账之前、之后又手动存了一笔 ⇒ 都不拦，撤得了。
//  e  目标之后改名（不取钱）⇒ 撤得了，卡上「自动存的」写新名字；目标之后删了 ⇒ 撤得了，卡上带「目标已经删了」。
//  f  手动「存一笔」→ 取出 → 撤「存一笔」⇒ 撤不了（点名取钱那条、中英逐字、库没动）；先撤取钱、再撤「存一笔」⇒ 撤成、目标 £0。
//  f2 手动存之后只是又存了一笔（没取）⇒ 撤得了。
//  f3 取钱在这笔手动存之前 ⇒ 撤得了。
//
//  夹具里不用真公司名。⛔ 不连网、不出现任何 key、不跑真模型。
//  跑维护会写 `StreetSettings.lastBillsRunAt` / `lastPaydayAt`：每条测试前后照原样放回去。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 跑维护会写这两样设置：每条测试前后照原样放回去。
private func keepingMaintenanceSettings(_ body: () throws -> Void) rethrows {
    let run = StreetSettings.lastBillsRunAt, payday = StreetSettings.lastPaydayAt
    defer { StreetSettings.lastBillsRunAt = run; StreetSettings.lastPaydayAt = payday }
    try body()
}

@MainActor
private enum AutoSaveStory {

    static func pin(_ date: Date) { StreetClock.now = { date } }

    /// 建目标「旅行」（£3,000、每次发工资自动存 £300），回目标 id。
    static func addGoal(_ w: E5World, autoSave: Double? = 300) throws -> UUID {
        pin(e5Date(2026, 10, 25, 9, 0))
        let made = try VaultEngine.addGoal(name: "旅行", target: 3000, currency: "GBP", autoSaveAmount: autoSave,
                                           context: w.ctx, now: e5Date(2026, 10, 25, 9, 0))
        return try #require(made.entityIDs.first)
    }

    /// 每月 20 号发工资（第一张 11.20）；11.21 维护自动进 11.20，回那一条回执（A）。
    static func addSalaryAndRun(_ w: E5World) throws -> ChangeRecord {
        pin(e5Date(2026, 10, 25, 9, 0))
        let added = try BillsEngine.add(name: "UT3 公司", amount: 3200, currency: "GBP", day: 20, shop: nil,
                                        income: .salary, context: w.ctx, now: e5Date(2026, 10, 25, 9, 0))
        let id = try #require(added.entityIDs.first)
        pin(e5Date(2026, 11, 21, 9, 0))
        let made = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 21, 9, 0))
        let mine = made.filter { $0.entityIDs.contains(id) }
        try #require(mine.count == 1, "前提：11.21 维护该进 11.20 那一笔，实际 \(mine.count) 条")
        return mine[0]
    }

    static func have(_ w: E5World, _ goalID: UUID) -> Int {
        guard let goal = VaultEngine.goal(id: goalID, context: w.ctx) else { return -999_999 }
        return e5Cents(VaultEngine.have(goal, context: w.ctx))
    }

    static func autoSavedCount(_ w: E5World) -> Int {
        let rows: [Transaction] = w.transactions.filter { $0.source == ReceiptSource.autoSave }
        return rows.count
    }

    static func services() -> AssistantServices {
        AssistantServices(handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
    }

    static func card(_ w: E5World, _ record: ChangeRecord, now: Date, lang: String) -> AssistantUndoPlan {
        let ctx = AssistantToolContext(modelContext: w.ctx, now: now, lang: lang, services: services())
        return AssistantUndoPlan.make(record, ctx: ctx)
    }

    static func line(_ plan: AssistantUndoPlan, label: String) -> String? {
        plan.lines.first { $0.label == label }?.value
    }
}

@Suite(.v7Serial) @MainActor
struct HistoryUndoAutoSaveWithdrawnTests {

    // MARK: a

    @Test("a 目标 £3,000、工资自动存 £300；11.20 工资自动进（A）、11.22 取出 £300（W）⇒ 撤 A 被拒（点名 W、中英两句逐字），undo 抛 conflict，库一行没动")
    func a_withdrawnAfterAutoSave_refusesTheSalary() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let goalID = try AutoSaveStory.addGoal(w)
            let a = try AutoSaveStory.addSalaryAndRun(w)
            #expect(AutoSaveStory.have(w, goalID) == 30000, "前提：A 之后目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期 30000")
            AutoSaveStory.pin(e5Date(2026, 11, 22, 9, 0))
            let wd = try VaultEngine.withdraw(goalID: goalID, amount: 300, context: w.ctx, now: e5Date(2026, 11, 22, 9, 0))
            #expect(AutoSaveStory.have(w, goalID) == 0, "前提：取出 300 之后目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期 0")
            let recordsBefore = w.records.count

            #expect(HistoryEngine.canUndo(a, context: w.ctx) == false, "取过钱之后 canUndo(A) 该为 false")
            let refusal = try W4UndoKit.expectRefused(w.ctx, a, reason: .changedLater)
            #expect(refusal.laterRecordID == wd.id, "拒绝时点名的回执不是那次取钱（W）")
            #expect(refusal.objectID == goalID, "拒绝时点名的对象不是那个目标")
            #expect(refusal.zh == "这个目标之后又被改过（「从金库取 £300.00 · 旅行」），先撤那一条。", "中文那句是「\(refusal.zh)」")
            #expect(refusal.en == "That goal was changed since (\"Took out £300.00 · 旅行\"). Undo that one first.", "英文那句是「\(refusal.en)」")

            // 库一行没动：目标仍是 £0、A 没标撤销、回执条数没变、自动存的那一笔还在。
            #expect(AutoSaveStory.have(w, goalID) == 0, "拒绝之后目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期仍是 0")
            #expect(a.undoneAt == nil, "拒绝之后 A 竟被标成已撤销")
            #expect(w.records.count == recordsBefore, "拒绝之后回执从 \(recordsBefore) 条变成 \(w.records.count) 条")
            #expect(AutoSaveStory.autoSavedCount(w) == 1, "拒绝之后自动存的小票还剩 \(AutoSaveStory.autoSavedCount(w)) 张，预期 1")
        }
    }

    // MARK: b

    @Test("b 那次取钱撤得了：撤 W ⇒ 目标 £300；再撤 A ⇒ 撤成、目标 £0、不为负、自动存的小票 0 张（这一条改代码之前就是绿的）")
    func b_undoTheWithdrawalThenTheSalary() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let goalID = try AutoSaveStory.addGoal(w)
            let a = try AutoSaveStory.addSalaryAndRun(w)
            AutoSaveStory.pin(e5Date(2026, 11, 22, 9, 0))
            let wd = try VaultEngine.withdraw(goalID: goalID, amount: 300, context: w.ctx, now: e5Date(2026, 11, 22, 9, 0))

            let canW = HistoryEngine.canUndo(wd, context: w.ctx)
            #expect(canW, "那次取钱（W）该撤得了；拒绝的话 \(HistoryEngine.undoRefusal(wd, context: w.ctx)?.zh ?? "-")")
            guard canW else { return }
            AutoSaveStory.pin(e5Date(2026, 11, 23, 9, 0))
            try HistoryEngine.undo(wd, context: w.ctx)
            #expect(AutoSaveStory.have(w, goalID) == 30000, "撤 W 之后目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期 30000")

            let canA = HistoryEngine.canUndo(a, context: w.ctx)
            #expect(canA, "撤了取钱之后 canUndo(A) 该为 true；拒绝的话 \(HistoryEngine.undoRefusal(a, context: w.ctx)?.zh ?? "-")")
            guard canA else { return }
            try HistoryEngine.undo(a, context: w.ctx)
            let haveAfter = AutoSaveStory.have(w, goalID)
            #expect(haveAfter == 0, "撤 A 之后目标存着 \(haveAfter) 便士，预期 0（不为负）")
            #expect(AutoSaveStory.autoSavedCount(w) == 0, "撤 A 之后自动存的小票还剩 \(AutoSaveStory.autoSavedCount(w)) 张")
            let completed = VaultEngine.goal(id: goalID, context: w.ctx)?.completedAt != nil
            #expect(completed == false, "目标不该有「存到了」标记")
            #expect(a.undoneAt != nil, "A 没标撤销")
        }
    }

    // MARK: c

    @Test("c 只取了一部分（£50）⇒ 同样撤不了")
    func c_partialWithdrawalAlsoRefuses() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let goalID = try AutoSaveStory.addGoal(w)
            let a = try AutoSaveStory.addSalaryAndRun(w)
            AutoSaveStory.pin(e5Date(2026, 11, 22, 9, 0))
            let wd = try VaultEngine.withdraw(goalID: goalID, amount: 50, context: w.ctx, now: e5Date(2026, 11, 22, 9, 0))
            #expect(AutoSaveStory.have(w, goalID) == 25000, "前提：取出 50 之后目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期 25000")

            let refusal = try W4UndoKit.expectRefused(w.ctx, a, reason: .changedLater)
            #expect(refusal.laterRecordID == wd.id, "拒绝时点名的回执不是那次取钱")
            #expect(AutoSaveStory.have(w, goalID) == 25000, "拒绝之后目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期仍是 25000")
            #expect(AutoSaveStory.autoSavedCount(w) == 1, "拒绝之后自动存的小票还剩 \(AutoSaveStory.autoSavedCount(w)) 张，预期 1")
        }
    }

    // MARK: d

    @Test("d 取钱在这笔进账之前、之后又手动存了一笔 ⇒ 都不拦：撤得了，目标只退掉自动存的那 £300")
    func d_withdrawalBeforeAndDepositAfterDoNotBlock() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let goalID = try AutoSaveStory.addGoal(w)
            AutoSaveStory.pin(e5Date(2026, 11, 5, 9, 0))
            _ = try VaultEngine.save(goalID: goalID, amount: 100, context: w.ctx, now: e5Date(2026, 11, 5, 9, 0))
            AutoSaveStory.pin(e5Date(2026, 11, 10, 9, 0))
            _ = try VaultEngine.withdraw(goalID: goalID, amount: 50, context: w.ctx, now: e5Date(2026, 11, 10, 9, 0))
            let a = try AutoSaveStory.addSalaryAndRun(w)
            #expect(AutoSaveStory.have(w, goalID) == 35000, "前提：A 之后目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期 35000（100 − 50 + 300）")
            AutoSaveStory.pin(e5Date(2026, 11, 25, 9, 0))
            _ = try VaultEngine.save(goalID: goalID, amount: 200, context: w.ctx, now: e5Date(2026, 11, 25, 9, 0))
            #expect(AutoSaveStory.have(w, goalID) == 55000, "前提：之后手动存 200，目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期 55000")

            let canA = HistoryEngine.canUndo(a, context: w.ctx)
            #expect(canA, "取钱在进账之前、之后只有存钱：canUndo(A) 该为 true；拒绝的话 \(HistoryEngine.undoRefusal(a, context: w.ctx)?.zh ?? "-")")
            guard canA else { return }
            AutoSaveStory.pin(e5Date(2026, 11, 26, 9, 0))
            try HistoryEngine.undo(a, context: w.ctx)
            #expect(AutoSaveStory.have(w, goalID) == 25000, "撤 A 之后目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期 25000（100 − 50 + 200）")
            #expect(AutoSaveStory.autoSavedCount(w) == 0, "撤 A 之后自动存的小票还剩 \(AutoSaveStory.autoSavedCount(w)) 张")
        }
    }

    // MARK: e

    @Test("e1 目标之后改名（不取钱）⇒ 撤得了：卡上「自动存的」写新名字，撤完目标 £0、名字仍是新名字")
    func e1_goalRenamedAfterwardsStillUndoes() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let goalID = try AutoSaveStory.addGoal(w)
            let a = try AutoSaveStory.addSalaryAndRun(w)
            let goal = try #require(VaultEngine.goal(id: goalID, context: w.ctx))
            AutoSaveStory.pin(e5Date(2026, 11, 22, 9, 0))
            try VaultEngine.editGoal(goal, name: "新旅行", target: 3000, deadline: nil, autoSaveAmount: 300,
                                     context: w.ctx, now: e5Date(2026, 11, 22, 9, 0))
            let canA = HistoryEngine.canUndo(a, context: w.ctx)
            #expect(canA, "改名之后 canUndo(A) 该为 true；拒绝的话 \(HistoryEngine.undoRefusal(a, context: w.ctx)?.zh ?? "-")")
            guard canA else { return }
            let plan = AutoSaveStory.card(w, a, now: e5Date(2026, 11, 22, 9, 30), lang: "zh-Hans")
            let saved = AutoSaveStory.line(plan, label: AssistantUndoFieldCopy.autoSavedLabel("zh-Hans")) ?? "（没有「自动存的」那一行）"
            #expect(saved.contains("新旅行"), "卡上「自动存的」写「\(saved)」，该含新名字；整张卡 \(plan.lines.map { "\($0.label) | \($0.value)" })")
            try HistoryEngine.undo(a, context: w.ctx)
            #expect(AutoSaveStory.have(w, goalID) == 0, "撤完目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期 0")
            let nameAfter = VaultEngine.goal(id: goalID, context: w.ctx)?.name ?? "（目标不在）"
            #expect(nameAfter == "新旅行", "撤完目标名字是「\(nameAfter)」，预期仍是「新旅行」")
        }
    }

    @Test("e2 目标之后删了 ⇒ 撤得了：卡上「自动存的」带「目标已经删了」，撤完金库总数 £0、自动存的小票 0 张")
    func e2_goalDeletedAfterwardsStillUndoes() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let goalID = try AutoSaveStory.addGoal(w)
            let a = try AutoSaveStory.addSalaryAndRun(w)
            let goal = try #require(VaultEngine.goal(id: goalID, context: w.ctx))
            AutoSaveStory.pin(e5Date(2026, 11, 22, 9, 0))
            try VaultEngine.deleteGoal(goal, context: w.ctx)
            let totalBefore = e5Cents(VaultEngine.total(currency: "GBP", context: w.ctx))
            #expect(totalBefore == 30000, "前提：删目标之后金库总数 \(totalBefore) 便士，预期 30000（钱还在金库）")
            let canA = HistoryEngine.canUndo(a, context: w.ctx)
            #expect(canA, "删目标之后 canUndo(A) 该为 true；拒绝的话 \(HistoryEngine.undoRefusal(a, context: w.ctx)?.zh ?? "-")")
            guard canA else { return }
            let plan = AutoSaveStory.card(w, a, now: e5Date(2026, 11, 22, 9, 30), lang: "zh-Hans")
            let saved = AutoSaveStory.line(plan, label: AssistantUndoFieldCopy.autoSavedLabel("zh-Hans")) ?? "（没有「自动存的」那一行）"
            #expect(saved.contains("目标已经删了"), "卡上「自动存的」写「\(saved)」，该含「目标已经删了」；整张卡 \(plan.lines.map { "\($0.label) | \($0.value)" })")
            try HistoryEngine.undo(a, context: w.ctx)
            let totalAfter = e5Cents(VaultEngine.total(currency: "GBP", context: w.ctx))
            #expect(totalAfter == 0, "撤完金库总数 \(totalAfter) 便士，预期 0")
            #expect(AutoSaveStory.autoSavedCount(w) == 0, "撤完自动存的小票还剩 \(AutoSaveStory.autoSavedCount(w)) 张")
        }
    }

    // MARK: f

    /// 手动「存一笔」同样拦（总控 2026-11-17 定：所有者对规矩二的原话是「取过钱的就不让撤，要先撤那次取钱」，手动存和自动存是同一件事）。
    /// 存了 £300、取出 £300，再撤那笔「存一笔」⇒ 撤了会把目标退成 −£300，所以撤不了；先撤取钱、再撤「存一笔」⇒ 撤成、目标 £0。
    @Test("f 手动「存一笔」£300 → 取出 £300 → 撤那笔「存一笔」⇒ 撤不了（点名取钱那条、中英逐字、库没动）；先撤取钱再撤「存一笔」⇒ 撤成、目标 £0")
    func f_manualSaveThenWithdraw_refusesTheSave() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let goalID = try AutoSaveStory.addGoal(w, autoSave: nil)
            AutoSaveStory.pin(e5Date(2026, 11, 20, 9, 0))
            let save = try VaultEngine.save(goalID: goalID, amount: 300, context: w.ctx, now: e5Date(2026, 11, 20, 9, 0))
            AutoSaveStory.pin(e5Date(2026, 11, 22, 9, 0))
            let wd = try VaultEngine.withdraw(goalID: goalID, amount: 300, context: w.ctx, now: e5Date(2026, 11, 22, 9, 0))
            #expect(AutoSaveStory.have(w, goalID) == 0, "前提：存 300 再取 300，目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期 0")

            #expect(HistoryEngine.canUndo(save, context: w.ctx) == false, "取过钱之后 canUndo(存一笔) 该为 false")
            let refusal = try W4UndoKit.expectRefused(w.ctx, save, reason: .changedLater)
            #expect(refusal.laterRecordID == wd.id, "拒绝时点名的回执不是那次取钱")
            #expect(refusal.objectID == goalID, "拒绝时点名的对象不是那个目标")
            #expect(refusal.zh == "这个目标之后又被改过（「从金库取 £300.00 · 旅行」），先撤那一条。", "中文那句是「\(refusal.zh)」")
            #expect(refusal.en == "That goal was changed since (\"Took out £300.00 · 旅行\"). Undo that one first.", "英文那句是「\(refusal.en)」")
            #expect(AutoSaveStory.have(w, goalID) == 0, "拒绝之后目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期仍是 0")

            // 先撤取钱、再撤「存一笔」。
            AutoSaveStory.pin(e5Date(2026, 11, 23, 9, 0))
            try HistoryEngine.undo(wd, context: w.ctx)
            #expect(AutoSaveStory.have(w, goalID) == 30000, "撤取钱之后目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期 30000")
            let canSave = HistoryEngine.canUndo(save, context: w.ctx)
            #expect(canSave, "撤了取钱之后 canUndo(存一笔) 该为 true；拒绝的话 \(HistoryEngine.undoRefusal(save, context: w.ctx)?.zh ?? "-")")
            guard canSave else { return }
            try HistoryEngine.undo(save, context: w.ctx)
            let haveAfter = AutoSaveStory.have(w, goalID)
            #expect(haveAfter == 0, "撤「存一笔」之后目标存着 \(haveAfter) 便士，预期 0（不为负）")
            #expect(save.undoneAt != nil, "「存一笔」那条没标撤销")
        }
    }

    @Test("f2 手动存之后只是又存了一笔（没取）⇒ 撤得了：目标只退掉这一笔")
    func f2_depositAfterTheManualSaveDoesNotBlock() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let goalID = try AutoSaveStory.addGoal(w, autoSave: nil)
            AutoSaveStory.pin(e5Date(2026, 11, 20, 9, 0))
            let first = try VaultEngine.save(goalID: goalID, amount: 300, context: w.ctx, now: e5Date(2026, 11, 20, 9, 0))
            AutoSaveStory.pin(e5Date(2026, 11, 22, 9, 0))
            _ = try VaultEngine.save(goalID: goalID, amount: 200, context: w.ctx, now: e5Date(2026, 11, 22, 9, 0))

            let can = HistoryEngine.canUndo(first, context: w.ctx)
            #expect(can, "之后只是又存了一笔：canUndo(第一笔存) 该为 true；拒绝的话 \(HistoryEngine.undoRefusal(first, context: w.ctx)?.zh ?? "-")")
            guard can else { return }
            AutoSaveStory.pin(e5Date(2026, 11, 23, 9, 0))
            try HistoryEngine.undo(first, context: w.ctx)
            #expect(AutoSaveStory.have(w, goalID) == 20000, "撤第一笔之后目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期 20000")
        }
    }

    @Test("f3 取钱在这笔手动存之前 ⇒ 撤得了：目标只退掉这一笔")
    func f3_withdrawalBeforeTheManualSaveDoesNotBlock() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingMaintenanceSettings {
            let goalID = try AutoSaveStory.addGoal(w, autoSave: nil)
            AutoSaveStory.pin(e5Date(2026, 11, 18, 9, 0))
            _ = try VaultEngine.save(goalID: goalID, amount: 100, context: w.ctx, now: e5Date(2026, 11, 18, 9, 0))
            AutoSaveStory.pin(e5Date(2026, 11, 19, 9, 0))
            _ = try VaultEngine.withdraw(goalID: goalID, amount: 50, context: w.ctx, now: e5Date(2026, 11, 19, 9, 0))
            AutoSaveStory.pin(e5Date(2026, 11, 20, 9, 0))
            let save = try VaultEngine.save(goalID: goalID, amount: 300, context: w.ctx, now: e5Date(2026, 11, 20, 9, 0))
            #expect(AutoSaveStory.have(w, goalID) == 35000, "前提：存 100、取 50、再存 300，目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期 35000")

            let can = HistoryEngine.canUndo(save, context: w.ctx)
            #expect(can, "取钱在这笔存之前：canUndo(存一笔) 该为 true；拒绝的话 \(HistoryEngine.undoRefusal(save, context: w.ctx)?.zh ?? "-")")
            guard can else { return }
            AutoSaveStory.pin(e5Date(2026, 11, 21, 9, 0))
            try HistoryEngine.undo(save, context: w.ctx)
            #expect(AutoSaveStory.have(w, goalID) == 5000, "撤这笔存之后目标存着 \(AutoSaveStory.have(w, goalID)) 便士，预期 5000（100 − 50）")
        }
    }
}
