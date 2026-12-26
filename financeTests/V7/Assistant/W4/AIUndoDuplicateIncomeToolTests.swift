//
//  AIUndoDuplicateIncomeToolTests.swift
//  financeTests · v7 AI 接口批 · 撤销也不许造出「同来源、同一天、都在跑」的两条固定进账：掌柜那条路
//
//  引擎层的同一条规矩见 `HistoryUndoDuplicateIncomeTests`。这里核掌柜这一头：
//  a. `propose_undo(target: 停掉那条)`（工资停掉之后又加了一条同来源同一天的）⇒ 回 `failed`、码 `conflict`、message = 「这条固定进账之后又被改过（「加了固定进账 …」），先撤那一条。」（中英各一），
//     `candidates` 里有「加了固定进账」那条回执的引用（它自己撤得了）；没摆卡、库一字没动 —— 撤销卡摆出来之前先判，不会摆出一张按了才失败的卡。
//     ⚠️ 工具摆了卡就会一直等用户按（测试里定时器不真睡）：起工具时不直接 await，摆了卡就先按「算了」收掉再判（见 `proposeWithoutApproving`），
//     所以「改前不拦」时是红（说「摆了卡」），不是挂住。
//  b. 照 candidates 的提示走：`propose_undo(target: 加了固定进账那条)` 摆卡按「好」⇒ `applied`；再 `propose_undo(target: 停掉那条)` 摆卡按「好」⇒ `applied`，只剩一条在跑。
//
//  搭法：同 `AIUndoAutoSaveWithdrawnToolTests`，在空库（`E5World(fixture: false)`）上自己搭一份服务。
//  夹具里不用真公司名。⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIUndoDuplicateIncomeToolTests {

    private struct Story {
        let firstID: UUID
        let stop: ChangeRecord
        let added: ChangeRecord
    }

    private func pin(_ date: Date) { StreetClock.now = { date } }

    private func services() -> AssistantServices {
        AssistantServices(handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
    }

    /// 工资（每月 20 号，UT3 公司）10.25 加；11.10 停掉（stop）；11.12 又加一条同来源同一天的（UT3 新公司，added）。
    private func makeStory(_ w: E5World) throws -> Story {
        pin(e5Date(2026, 10, 25, 9, 0))
        let first = try BillsEngine.add(name: "UT3 公司", amount: 3200, currency: "GBP", day: 20, shop: nil,
                                        income: .salary, context: w.ctx, now: e5Date(2026, 10, 25, 9, 0))
        let firstID = try #require(first.entityIDs.first)
        let bill = try #require(BillsEngine.bill(id: firstID, context: w.ctx))
        pin(e5Date(2026, 11, 10, 9, 0))
        let stop = try BillsEngine.stop(bill, context: w.ctx, now: e5Date(2026, 11, 10, 9, 0))
        pin(e5Date(2026, 11, 12, 9, 0))
        let added = try BillsEngine.add(name: "UT3 新公司", amount: 3200, currency: "GBP", day: 20, shop: nil,
                                        income: .salary, context: w.ctx, now: e5Date(2026, 11, 12, 9, 0))
        return Story(firstID: firstID, stop: stop, added: added)
    }

    private func runningIncome(_ w: E5World) -> [RecurringTemplate] {
        w.templates.filter { BillsEngine.isIncome($0) && $0.isActive }
    }

    // MARK: a. 撤停掉：被拒

    /// 工具那一头的结果盒子（起工具的任务写、测试读；都在主线程上）。
    private final class CallBox { var result: AssistantToolResult? }

    /// 起一次 `propose_undo(target:)` **但不按「好」**。工具要是摆了卡，会一直等用户按（测试里定时器不真睡，永远等不到）——
    /// 所以摆了卡就先按「算了」把它收掉（不写库），再收任务；任何一条路都不会让这一步挂住。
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

    @Test("a propose_undo(停掉那条) ⇒ failed / conflict、message 是「这条固定进账之后又被改过（「加了固定进账 …」），先撤那一条。」、candidates 里有「加了固定进账」那条；没摆卡、库一字没动",
          arguments: [("zh-Hans", "这条固定进账之后又被改过（「加了固定进账 UT3 新公司 +£3,200.…」），先撤那一条。"),
                      ("en", "That fixed income was changed since (\"Added fixed income UT3 …\"). Undo that one first.")])
    func proposeUndoOfTheStopIsAConflict(_ lang: String, _ message: String) async throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let story = try makeStory(w)
        let sv = services()
        let at = e5Date(2026, 11, 12, 9, 30)
        sv.previews.clock = { at }
        sv.previews.timer = { _, _ in }
        let ledgerBefore = W4UndoKit.ledger(w.ctx)

        let (result, shownCard) = await proposeWithoutApproving(story.stop, w, sv, chat: KeeperChat(), now: at, lang: lang)
        #expect(shownCard == false, "不该摆撤销确认小票，实际摆了（已按「算了」收掉）；工具回 \(String(describing: result))")
        guard case .failed(let error)? = result else {
            Issue.record("应当回 conflict，实际：\(String(describing: result))")
            return
        }
        #expect(error.code == .conflict, "码是 \(error.code.rawValue)，预期 conflict")
        #expect(error.message == message, "message 是「\(error.message)」")
        let refs = error.candidates.compactMap { $0["record_id"]?.stringValue }
        #expect(refs == [AssistantRecordRef.short(story.added.id)], "candidates 是 \(refs)，预期只有「加了固定进账」那条 \(AssistantRecordRef.short(story.added.id))")
        #expect(W4UndoKit.ledger(w.ctx) == ledgerBefore, "被拒之后整本账该一字不变")
        #expect(story.stop.undoneAt == nil, "被拒之后停掉那条竟被标成已撤销")
    }

    // MARK: b. 先撤新加的、再撤停掉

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
        guard let card = shown else {
            task.cancel()
            _ = await task.value
            Issue.record("前提：摆出了撤销确认小票（没摆出来，工具回的是别的）")
            return "no card"
        }
        services.previews.approve(card.previewID)
        switch await task.value {
        case .ok(let json): return json["status"]?.stringValue ?? ""
        case .failed(let error): return "failed: \(error.message)"
        }
    }

    @Test("b 照候选走：propose_undo(加了固定进账那条) 摆卡按「好」⇒ applied；再 propose_undo(停掉那条) 摆卡按「好」⇒ applied，只剩一条在跑（停掉的那条恢复了）")
    func undoTheAddedOneThenTheStopViaKeeper() async throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let story = try makeStory(w)
        let sv = services()
        let at = e5Date(2026, 11, 12, 9, 30)
        pin(at)
        sv.previews.clock = { at }
        sv.previews.timer = { _, _ in }
        let chat = KeeperChat()

        let added = try await undoViaKeeper(story.added, w, sv, chat: chat, now: at)
        #expect(added == "applied", "撤「加了固定进账」那次状态是 \(added)，预期 applied")
        #expect(runningIncome(w).isEmpty, "撤掉后加的那条之后不该有在跑的固定进账，实际 \(runningIncome(w).count) 条")
        let stop = try await undoViaKeeper(story.stop, w, sv, chat: chat, now: at)
        #expect(stop == "applied", "撤「停掉」那次状态是 \(stop)，预期 applied")
        let running = runningIncome(w)
        #expect(running.count == 1, "撤完两条之后在跑的固定进账有 \(running.count) 条，预期 1")
        #expect(running.first?.id == story.firstID, "在跑的那条不是恢复的那条")
        let stopNow = try #require(HistoryEngine.record(id: story.stop.id, context: w.ctx))
        let addedNow = try #require(HistoryEngine.record(id: story.added.id, context: w.ctx))
        #expect(stopNow.undoneAt != nil, "停掉那条回执没标撤销")
        #expect(addedNow.undoneAt != nil, "加了固定进账那条回执没标撤销")
    }
}
