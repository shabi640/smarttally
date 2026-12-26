//
//  AIUndoAutoSaveWithdrawnToolTests.swift
//  financeTests · v7 AI 接口批 · 存进目标里的钱（自动存的、手动「存一笔」的），之后那个目标被取过钱的：掌柜那条路撤不了，要先撤那次取钱
//
//  引擎层的同一条规矩见 `HistoryUndoAutoSaveWithdrawnTests`（手动存也拦，是总控 2026-11-17 定的：所有者的原话是「取过钱的就不让撤，要先撤那次取钱」）。这里核掌柜这一头：
//  a. `propose_undo(target: A)`（A = 带自动存的那笔工资）⇒ 回 `failed`、码 `conflict`、message = 「这个目标之后又被改过（「从金库取 …」），先撤那一条。」（中英各一），
//     `candidates` 里有取钱（W）那条回执的引用（`AssistantRecordRef`，它自己撤得了）；没摆卡、库一字没动。
//     ⚠️ 工具摆了卡就会一直等用户按（测试里定时器不真睡）：这条测试起工具时不直接 await，摆了卡就先按「算了」收掉再判（见 `proposeWithoutApproving`），
//     所以「改前不拦」时是红（说「摆了卡」），不是挂住。
//  a2. 同 a，换成手动「存一笔」（`VaultEngine.save`）：存 £300、取出 £300，`propose_undo(target: 那笔存)` ⇒ 同样 `conflict`、候选里有取钱那条、没摆卡、库没动。
//  b. 照 candidates 的提示走：`propose_undo(target: W)` 摆卡按「好」⇒ `applied`；再 `propose_undo(target: A)` 摆卡按「好」⇒ `applied`，目标 £0。
//
//  搭法：同 `AIUndoTwoPeriodsToolTests`，不用 `AIC1World`，在空库（`E5World(fixture: false)`）上自己搭一份服务。
//  跑维护会写 `StreetSettings.lastBillsRunAt` / `lastPaydayAt`：每条测试前后照原样放回去。
//  夹具里不用真公司名。⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIUndoAutoSaveWithdrawnToolTests {

    private struct Story {
        let goalID: UUID
        let a: ChangeRecord
        let w: ChangeRecord
    }

    private func pin(_ date: Date) { StreetClock.now = { date } }

    private func services() -> AssistantServices {
        AssistantServices(handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
    }

    /// 目标「旅行」£3,000、每次发工资自动存 £300；每月 20 号发工资；11.21 维护自动进 11.20（A，目标 £300）；11.22 取出 £300（W，目标 £0）。
    private func makeStory(_ w: E5World) throws -> Story {
        pin(e5Date(2026, 10, 25, 9, 0))
        let made = try VaultEngine.addGoal(name: "旅行", target: 3000, currency: "GBP", autoSaveAmount: 300,
                                           context: w.ctx, now: e5Date(2026, 10, 25, 9, 0))
        let goalID = try #require(made.entityIDs.first)
        let added = try BillsEngine.add(name: "UT3 公司", amount: 3200, currency: "GBP", day: 20, shop: nil,
                                        income: .salary, context: w.ctx, now: e5Date(2026, 10, 25, 9, 0))
        let billID = try #require(added.entityIDs.first)
        pin(e5Date(2026, 11, 21, 9, 0))
        let run = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 21, 9, 0))
        let mine = run.filter { $0.entityIDs.contains(billID) }
        try #require(mine.count == 1, "前提：11.21 维护该进 11.20 那一笔，实际 \(mine.count) 条")
        pin(e5Date(2026, 11, 22, 9, 0))
        let wd = try VaultEngine.withdraw(goalID: goalID, amount: 300, context: w.ctx, now: e5Date(2026, 11, 22, 9, 0))
        return Story(goalID: goalID, a: mine[0], w: wd)
    }

    private func have(_ w: E5World, _ goalID: UUID) -> Int {
        guard let goal = VaultEngine.goal(id: goalID, context: w.ctx) else { return -999_999 }
        return e5Cents(VaultEngine.have(goal, context: w.ctx))
    }

    // MARK: a. 撤带自动存的工资：被拒

    /// 工具那一头的结果盒子（起工具的任务写、测试读；都在主线程上）。
    private final class CallBox { var result: AssistantToolResult? }

    /// 起一次 `propose_undo(target:)` **但不按「好」**。工具要是摆了卡，会一直等用户按（测试里定时器不真睡，永远等不到）——
    /// 所以摆了卡就先按「算了」把它收掉（不写库），再收任务；任何一条路都不会让这一步挂住。
    /// 回：工具的结果、有没有摆卡。
    private func proposeWithoutApproving(_ record: ChangeRecord, _ w: E5World, _ sv: AssistantServices, chat: KeeperChat,
                                         now: Date, lang: String) async -> (result: AssistantToolResult?, shownCard: Bool) {
        let turn = chat.begin(said: "撤销", at: now, scrollsIntoView: false)
        let ctx = AssistantToolContext(modelContext: w.ctx, now: now, lang: lang, utterance: "撤销", turn: turn, services: sv)
        let input: AssistantJSON = ["target": .string(AssistantRecordRef.short(record.id))]
        let box = CallBox()
        let task = Task { @MainActor in box.result = await ProposeUndoTool().call(input, ctx) }
        for _ in 0..<500 where box.result == nil && turn.blocks.isEmpty { await Task.yield() }
        var shown: KeeperConfirmCardModel?
        for block in turn.blocks { if case .confirm(let card) = block { shown = card; break } }
        if let shown { sv.previews.decline(shown.previewID) }
        for _ in 0..<500 where box.result == nil { await Task.yield() }
        if box.result == nil { task.cancel() }                       // 兜底：取消 = 回 awaiting_user，不会挂住
        await task.value
        return (box.result, shown != nil)
    }

    @Test("a propose_undo(那笔带自动存的工资) ⇒ failed / conflict、message 是「这个目标之后又被改过（「从金库取 …」），先撤那一条。」、candidates 里有取钱那条回执；没摆卡、库一字没动",
          arguments: [("zh-Hans", "这个目标之后又被改过（「从金库取 £300.00 · 旅行」），先撤那一条。"),
                      ("en", "That goal was changed since (\"Took out £300.00 · 旅行\"). Undo that one first.")])
    func proposeUndoOfTheSalaryIsAConflict(_ lang: String, _ message: String) async throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let savedRun = StreetSettings.lastBillsRunAt, savedPayday = StreetSettings.lastPaydayAt
        defer { StreetSettings.lastBillsRunAt = savedRun; StreetSettings.lastPaydayAt = savedPayday }

        let story = try makeStory(w)
        let sv = services()
        let at = e5Date(2026, 11, 22, 9, 30)
        sv.previews.clock = { at }
        sv.previews.timer = { _, _ in }
        let ledgerBefore = W4UndoKit.ledger(w.ctx)

        let (result, shownCard) = await proposeWithoutApproving(story.a, w, sv, chat: KeeperChat(), now: at, lang: lang)
        #expect(shownCard == false, "不该摆撤销确认小票，实际摆了（已按「算了」收掉）；工具回 \(String(describing: result))")
        guard case .failed(let error)? = result else {
            Issue.record("应当回 conflict，实际：\(String(describing: result))")
            return
        }
        #expect(error.code == .conflict, "码是 \(error.code.rawValue)，预期 conflict")
        #expect(error.message == message, "message 是「\(error.message)」")
        let refs = error.candidates.compactMap { $0["record_id"]?.stringValue }
        #expect(refs == [AssistantRecordRef.short(story.w.id)], "candidates 是 \(refs)，预期只有取钱那条 \(AssistantRecordRef.short(story.w.id))")
        #expect(W4UndoKit.ledger(w.ctx) == ledgerBefore, "被拒之后整本账该一字不变")
        #expect(have(w, story.goalID) == 0, "被拒之后目标存着 \(have(w, story.goalID)) 便士，预期 0")
        #expect(story.a.undoneAt == nil, "被拒之后 A 竟被标成已撤销")
    }

    @Test("a2 propose_undo(手动「存一笔」那条)，存了又取出之后 ⇒ failed / conflict、message 同一句、candidates 里有取钱那条；没摆卡、库一字没动",
          arguments: [("zh-Hans", "这个目标之后又被改过（「从金库取 £300.00 · 旅行」），先撤那一条。"),
                      ("en", "That goal was changed since (\"Took out £300.00 · 旅行\"). Undo that one first.")])
    func proposeUndoOfTheManualSaveIsAConflict(_ lang: String, _ message: String) async throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        pin(e5Date(2026, 10, 25, 9, 0))
        let made = try VaultEngine.addGoal(name: "旅行", target: 3000, currency: "GBP", context: w.ctx, now: e5Date(2026, 10, 25, 9, 0))
        let goalID = try #require(made.entityIDs.first)
        pin(e5Date(2026, 11, 20, 9, 0))
        let save = try VaultEngine.save(goalID: goalID, amount: 300, context: w.ctx, now: e5Date(2026, 11, 20, 9, 0))
        pin(e5Date(2026, 11, 22, 9, 0))
        let wd = try VaultEngine.withdraw(goalID: goalID, amount: 300, context: w.ctx, now: e5Date(2026, 11, 22, 9, 0))
        let sv = services()
        let at = e5Date(2026, 11, 22, 9, 30)
        sv.previews.clock = { at }
        sv.previews.timer = { _, _ in }
        let ledgerBefore = W4UndoKit.ledger(w.ctx)

        let (result, shownCard) = await proposeWithoutApproving(save, w, sv, chat: KeeperChat(), now: at, lang: lang)
        #expect(shownCard == false, "不该摆撤销确认小票，实际摆了（已按「算了」收掉）；工具回 \(String(describing: result))")
        guard case .failed(let error)? = result else {
            Issue.record("应当回 conflict，实际：\(String(describing: result))")
            return
        }
        #expect(error.code == .conflict, "码是 \(error.code.rawValue)，预期 conflict")
        #expect(error.message == message, "message 是「\(error.message)」")
        let refs = error.candidates.compactMap { $0["record_id"]?.stringValue }
        #expect(refs == [AssistantRecordRef.short(wd.id)], "candidates 是 \(refs)，预期只有取钱那条 \(AssistantRecordRef.short(wd.id))")
        #expect(W4UndoKit.ledger(w.ctx) == ledgerBefore, "被拒之后整本账该一字不变")
        #expect(have(w, goalID) == 0, "被拒之后目标存着 \(have(w, goalID)) 便士，预期 0")
        #expect(save.undoneAt == nil, "被拒之后那笔存竟被标成已撤销")
    }

    // MARK: b. 先撤取钱、再撤工资

    /// 掌柜这一头的一次撤销：`propose_undo(target:)` 摆卡 → 按「好」。回状态。
    private func undoViaKeeper(_ record: ChangeRecord, _ w: E5World, _ services: AssistantServices, chat: KeeperChat,
                               now: Date) async throws -> String {
        let turn = chat.begin(said: "撤销", at: now, scrollsIntoView: false)
        let ctx = AssistantToolContext(modelContext: w.ctx, now: now, lang: "zh-Hans", utterance: "撤销", turn: turn, services: services)
        let input: AssistantJSON = ["target": .string(AssistantRecordRef.short(record.id))]
        let task = Task { @MainActor in await ProposeUndoTool().call(input, ctx) }
        for _ in 0..<500 where turn.blocks.isEmpty { await Task.yield() }
        var shown: KeeperConfirmCardModel?
        for block in turn.blocks { if case .confirm(let card) = block { shown = card; break } }
        let card = try #require(shown, "前提：摆出了撤销确认小票")
        services.previews.approve(card.previewID)
        switch await task.value {
        case .ok(let json): return json["status"]?.stringValue ?? ""
        case .failed(let error): return "failed: \(error.message)"
        }
    }

    @Test("b 照候选走：propose_undo(取钱那条) 摆卡按「好」⇒ applied；再 propose_undo(工资) 摆卡按「好」⇒ applied，目标 £0、自动存的小票 0 张")
    func undoTheWithdrawalThenTheSalaryViaKeeper() async throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let savedRun = StreetSettings.lastBillsRunAt, savedPayday = StreetSettings.lastPaydayAt
        defer { StreetSettings.lastBillsRunAt = savedRun; StreetSettings.lastPaydayAt = savedPayday }

        let story = try makeStory(w)
        let sv = services()
        let at = e5Date(2026, 11, 22, 9, 30)
        pin(at)
        sv.previews.clock = { at }
        sv.previews.timer = { _, _ in }
        let chat = KeeperChat()

        let withdrawal = try await undoViaKeeper(story.w, w, sv, chat: chat, now: at)
        #expect(withdrawal == "applied", "撤取钱那次状态是 \(withdrawal)，预期 applied")
        #expect(have(w, story.goalID) == 30000, "撤取钱之后目标存着 \(have(w, story.goalID)) 便士，预期 30000")
        let salary = try await undoViaKeeper(story.a, w, sv, chat: chat, now: at)
        #expect(salary == "applied", "撤工资那次状态是 \(salary)，预期 applied")
        #expect(have(w, story.goalID) == 0, "撤工资之后目标存着 \(have(w, story.goalID)) 便士，预期 0（不为负）")
        let autoSaved: [Transaction] = w.transactions.filter { $0.source == ReceiptSource.autoSave }
        #expect(autoSaved.isEmpty, "撤工资之后自动存的小票还剩 \(autoSaved.count) 张")
        let salaryNow = try #require(HistoryEngine.record(id: story.a.id, context: w.ctx))
        let withdrawalNow = try #require(HistoryEngine.record(id: story.w.id, context: w.ctx))
        #expect(salaryNow.undoneAt != nil, "工资那条回执没标撤销")
        #expect(withdrawalNow.undoneAt != nil, "取钱那条回执没标撤销")
    }
}
