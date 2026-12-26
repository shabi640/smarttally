//
//  AIC1PreviewStoreTests.swift
//  financeTests · v7 AI 接口批 · 单元 C1：预览存储的状态机（契约 §2.12；规格 §6.2 / §6.3）
//
//  每一条边：登记 → 好 / 算了 / 落库失败 / 4 分钟提醒 / 过期；同一个 id 只生效一次；过了期再按无效；
//  `awaiting_user` 之后才了结的进事件；掌柜引擎那条路的 `say`；手动页面那一档；`final` → `edited_applied`；评测出口。
//  定时器换成什么都不做，推钟调 `expireDue(now:)`（不真等 4 分钟）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIC1PreviewStoreTests {

    /// 一个独立的存储（可推的钟、不真睡的定时器）+ 计数的 apply。
    @MainActor private final class Harness {
        let store = AssistantPreviewStore()
        let eval = AssistantEvalState()
        let clock = AIC1Clock(MockupFixture.now)
        var applied = 0
        var finals: [AssistantJSON?] = []

        init() {
            let clock = self.clock
            store.clock = { clock.now }
            store.timer = { _, _ in }
            store.eval = eval
        }

        func register(surface: AssistantPreviewStore.Surface = .chat, turn: KeeperChatTurn? = nil,
                      say: AssistantPreviewStore.Say? = nil,
                      apply: (() throws -> AssistantPreviewOutcome)? = nil) -> String {
            store.register(tool: .proposeReceiptEdit, surface: surface, target: ["receipt": "c02d9e11"], changed: ["amount": [4.5, 5.2]],
                           now: clock.now, turn: turn, lang: "zh-Hans", say: say) { [unowned self] final in
                self.applied += 1
                self.finals.append(final)
                if let apply { return try apply() }
                return AssistantPreviewOutcome(.applied, fields: ["changed": ["amount": [4.5, 5.2]]], recordID: UUID(),
                                               stub: AssistantPreviewStub(stamp: "已 改", title: "改金额 星巴克 £4.50 → £5.20"))
            }
        }

        func card(_ id: String) -> KeeperConfirmCardModel {
            let card = KeeperConfirmCardModel(previewID: id, number: AssistantPreviewStore.number(id), title: "改金额 · 星巴克", okTitle: "好")
            store.attach(id, confirm: card)
            return card
        }
    }

    // MARK: 登记

    @Test func registeringWritesNothingAndIsPending() {
        let h = Harness()
        let id = h.register()
        #expect(id == "p_81")
        #expect(h.applied == 0)
        #expect(h.store.pendingIDs == [id])
        #expect(h.store.outcome(id) == nil)
        let entry = h.eval.previews.first
        #expect(entry?["preview_id"]?.stringValue == "p_81")
        #expect(entry?["tool"]?.stringValue == "propose_receipt_edit")
        #expect(entry?["status"]?.stringValue == "awaiting_user")
        #expect(entry?["changed"] == ["amount": [4.5, 5.2]])
        #expect(h.register() == "p_82")
    }

    // MARK: 好

    @Test func approveRunsApplyOnceAndPaintsTheCard() {
        let h = Harness()
        let id = h.register()
        let card = h.card(id)
        let outcome = h.store.approve(id)
        #expect(outcome.status == .applied)
        #expect(h.applied == 1)
        #expect(card.state == .applied)
        #expect(card.outcome?.stamp == "已 改")
        #expect(card.outcome?.title == "改金额 星巴克 £4.50 → £5.20")
        #expect(card.outcome?.style == .done)
        #expect(card.outcome?.recordID == outcome.recordID)
        #expect(h.store.pendingIDs.isEmpty)
        #expect(h.eval.previews.count == 1)
        #expect(h.eval.previews.first?["status"]?.stringValue == "applied")
        #expect(h.store.assistantRecordIDs == [outcome.recordID].compactMap { $0 })

        // 同一个 id 只生效一次：再按 / 再 decline / 再 expire 都回第一次的结果，apply 不再跑。
        let again = h.store.approve(id)
        let declined = h.store.resolve(id, .decline, now: h.clock.now)
        let expired = h.store.resolve(id, .expire, now: h.clock.now)
        #expect(again == outcome && declined == outcome && expired == outcome)
        #expect(h.applied == 1)
        #expect(card.state == .applied)
    }

    @Test func finalFromThePageMakesItEditedApplied() {
        let h = Harness()
        let id = h.register()
        let outcome = h.store.resolve(id, .approve, final: ["receipt_id": "x"], now: h.clock.now)
        #expect(outcome.status == .editedApplied)
        #expect(h.finals.first??["receipt_id"]?.stringValue == "x")
        #expect(outcome.json(previewID: id)["status"]?.stringValue == "edited_applied")
    }

    // MARK: 算了

    @Test func declineWritesNothingAndPaintsNotDone() {
        let h = Harness()
        let id = h.register()
        let card = h.card(id)
        let outcome = h.store.decline(id)
        #expect(outcome.status == .declined)
        #expect(h.applied == 0)
        #expect(card.state == .declined)
        #expect(card.outcome?.stamp == KeeperChatCopy.stampNotDone("zh-Hans"))
        #expect(card.outcome?.sub == KeeperChatCopy.youTappedCancel("zh-Hans"))
        #expect(card.outcome?.style == .off)
        #expect(card.outcome?.recordID == nil)
        // 算了之后再按「好」也不写。
        #expect(h.store.approve(id).status == .declined)
        #expect(h.applied == 0)
        #expect(h.store.assistantRecordIDs.isEmpty)
    }

    // MARK: 落库失败

    @Test func applyThatThrowsBecomesFailedWithAReasonAndNoRetry() {
        let h = Harness()
        let id = h.register(apply: { throw AssistantPreviewFailure("那张小票在摆出来之后又被改过了，没动它。", changedAfterPreview: true) })
        let card = h.card(id)
        let outcome = h.store.approve(id)
        #expect(outcome.status == .failed)
        #expect(outcome.error == "那张小票在摆出来之后又被改过了，没动它。")
        #expect(card.state == .failed)
        #expect(card.outcome?.style == .fail)
        #expect(card.outcome?.stamp == KeeperChatCopy.stampFailed("zh-Hans"))
        #expect(card.outcome?.sub == KeeperChatCopy.changedAfterPreview("zh-Hans"))
        #expect(outcome.json(previewID: id)["error"]?.stringValue == "那张小票在摆出来之后又被改过了，没动它。")
        // 不自动重试：再按也不再跑 apply。
        _ = h.store.approve(id)
        #expect(h.applied == 1)
        #expect(h.eval.previews.first?["status"]?.stringValue == "failed")
    }

    @Test func engineErrorsMapToOneLine() {
        let h = Harness()
        let id = h.register(apply: { throw HistoryEngine.UndoError.conflict(zh: "那家店已经改过名了。", en: "That shop was renamed.") })
        #expect(h.store.approve(id).error == "那家店已经改过名了。")
        let id2 = h.register(apply: { throw StickerEngine.Refusal.alreadySettled })
        #expect(h.store.approve(id2).error == AssistantPreviewCopy.stickerRefusal(.alreadySettled, "zh-Hans"))
    }

    // MARK: 等

    @Test func waitReturnsWhatTheUserPressed() async {
        let h = Harness()
        let id = h.register()
        let waiting = Task { @MainActor in await h.store.wait(id) }
        await AIC1World.settle()
        h.store.approve(id)
        let outcome = await waiting.value
        #expect(outcome.status == .applied)
        // 模型直接等到了结果：不进事件。
        #expect(h.store.drainEvents().isEmpty)
    }

    @Test func fourMinutesOfNothingReturnsAwaitingUserThenTheResultComesAsAnEvent() async {
        let h = Harness()
        let id = h.register()
        let card = h.card(id)
        let waiting = Task { @MainActor in await h.store.wait(id) }
        await AIC1World.settle()
        h.clock.advance(239)
        h.store.expireDue(now: h.clock.now)
        await AIC1World.settle()
        #expect(h.store.outcome(id) == nil)
        h.clock.advance(2)                                   // 登记后 241 秒
        h.store.expireDue(now: h.clock.now)
        let first = await waiting.value
        #expect(first.status == .awaitingUser)
        #expect(first.json(previewID: id).rendered() == #"{"preview_id":"p_81","status":"awaiting_user"}"#)
        #expect(card.state == .pending)                       // 卡还在，照样能按
        #expect(h.applied == 0)

        // 之后用户按了：照常落库，结果作为一行事件留给下一次请求。
        h.clock.advance(60)
        let later = h.store.approve(id)
        #expect(later.status == .applied)
        #expect(h.applied == 1)
        let events = h.store.drainEvents()
        #expect(events.count == 1)
        #expect(events.first?["event"]?.stringValue == "preview_resolved")
        #expect(events.first?["preview_id"]?.stringValue == "p_81")
        #expect(events.first?["status"]?.stringValue == "applied")
        #expect(events.first?["changed"] == ["amount": [4.5, 5.2]])
        #expect(h.store.drainEvents().isEmpty)                // 取走即清
    }

    @Test func waitingAfterTheNudgeReturnsAwaitingImmediately() async {
        let h = Harness()
        let id = h.register()
        h.clock.advance(300)
        h.store.expireDue(now: h.clock.now)
        let outcome = await h.store.wait(id)
        #expect(outcome.status == .awaitingUser)
    }

    @Test func aShorterNudgeAfterIsHonoured() async {
        let h = Harness()
        let id = h.register()
        let waiting = Task { @MainActor in await h.store.wait(id, nudgeAfter: 30) }
        await AIC1World.settle()
        h.clock.advance(31)
        h.store.expireDue(now: h.clock.now)
        #expect(await waiting.value.status == .awaitingUser)
        #expect(h.store.outcome(id) == nil)
    }

    @Test func cancellingTheWaiterLeavesTheCardUp() async {
        let h = Harness()
        let id = h.register()
        let waiting = Task { @MainActor in await h.store.wait(id) }
        await AIC1World.settle()
        waiting.cancel()
        await AIC1World.settle()
        #expect(await waiting.value.status == .awaitingUser)
        #expect(h.store.pendingIDs == [id])
        _ = h.store.approve(id)
        #expect(h.store.drainEvents().count == 1)
    }

    // MARK: 过期

    @Test func fourteenMinutesUntouchedExpiresAndPressingLaterDoesNothing() async {
        let h = Harness()
        let id = h.register()
        let card = h.card(id)
        h.clock.advance(240 + 599)
        h.store.expireDue(now: h.clock.now)
        #expect(h.store.outcome(id) == nil)
        h.clock.advance(1)                                    // 4 + 10 分钟整
        h.store.expireDue(now: h.clock.now)
        #expect(h.store.outcome(id)?.status == .expired)
        #expect(card.state == .expired)
        #expect(card.outcome?.stamp == KeeperChatCopy.stampExpired("zh-Hans"))
        #expect(card.outcome?.sub == KeeperChatCopy.satUntouched(minutes: 14, "zh-Hans"))
        #expect(card.outcome?.style == .off)
        #expect(h.store.approve(id).status == .expired)
        #expect(h.applied == 0)
        #expect(h.eval.previews.first?["status"]?.stringValue == "expired")
    }

    @Test func pressingAfterTheDeadlineWithoutATickIsStillExpired() {
        let h = Harness()
        let id = h.register()
        h.clock.advance(3600)
        let outcome = h.store.approve(id)
        #expect(outcome.status == .expired)
        #expect(h.applied == 0)
    }

    @Test func unknownIDsAreExpired() {
        let h = Harness()
        #expect(h.store.approve("p_999").status == .expired)
        #expect(h.store.resolve("not-a-preview", .approve, now: h.clock.now).status == .expired)
    }

    // MARK: 掌柜引擎那条路

    @Test func keeperPathSaysTheFixedLines() async {
        let h = Harness()
        let chat = KeeperChat()
        let turn = chat.begin(said: "刚才那笔改成 5.2", at: h.clock.now, scrollsIntoView: false)
        turn.say = KeeperSay("摆好了。")
        let say = AssistantPreviewStore.keeperSay(applied: { _ in "改好了，£4.50 → £5.20；回执里能撤销。" }, lang: "zh-Hans")
        let id = h.register(turn: turn, say: say)
        h.clock.advance(241)
        h.store.expireDue(now: h.clock.now)
        #expect(turn.say?.text == KeeperChatCopy.nudge("zh-Hans"))
        _ = h.store.approve(id)
        #expect(turn.say?.text == "改好了，£4.50 → £5.20；回执里能撤销。")
        // 掌柜引擎那条路没有模型在等：了结不进事件。
        #expect(h.store.drainEvents().isEmpty)

        let turn2 = chat.begin(said: "撤销", at: h.clock.now, scrollsIntoView: false)
        let id2 = h.register(turn: turn2, say: say)
        _ = h.store.decline(id2)
        #expect(turn2.say?.text == KeeperChatCopy.declined("zh-Hans"))

        let turn3 = chat.begin(said: "电力设成 1500", at: h.clock.now, scrollsIntoView: false)
        _ = h.register(turn: turn3, say: say)
        h.clock.advance(900)
        h.store.expireDue(now: h.clock.now)
        #expect(turn3.say?.text == KeeperChatCopy.expired("zh-Hans"))

        let turn4 = chat.begin(said: "撤销", at: h.clock.now, scrollsIntoView: false)
        let id4 = h.register(turn: turn4, say: say, apply: { throw AssistantPreviewFailure("那张小票刚才又被改过了。") })
        _ = h.store.approve(id4)
        #expect(turn4.say?.text == AssistantPreviewCopy.failedSay("那张小票刚才又被改过了。", "zh-Hans"))
    }

    // MARK: 手动页面那一档

    @Test func pagePreviewsAnswerAwaitingAtOnceAndComeBackAsAStub() async throws {
        let h = Harness()
        let chat = KeeperChat()
        let turn = chat.begin(said: "开一家宠物店", at: h.clock.now, scrollsIntoView: false)
        let id = h.register(surface: .page, turn: turn)
        #expect(await h.store.wait(id).status == .awaitingUser)
        let shopID = UUID()
        h.store.expect(id, AssistantPreviewExpectation(kinds: [.addShop], entityID: nil))

        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        let old = ChangeRecord(at: h.clock.now.addingTimeInterval(-60), actor: "me", kind: ChangeKind.addShop.rawValue, titleZh: "开店",
                               titleEn: "Shop", detailZh: nil, detailEn: nil, payload: nil, entityIDs: [shopID], awardIDs: [], undoable: false)
        let fresh = ChangeRecord(at: h.clock.now.addingTimeInterval(30), actor: "me", kind: ChangeKind.addShop.rawValue, titleZh: "开店",
                                 titleEn: "Shop", detailZh: nil, detailEn: nil, payload: nil, entityIDs: [shopID], awardIDs: [], undoable: false)
        let other = ChangeRecord(at: h.clock.now.addingTimeInterval(30), actor: "me", kind: ChangeKind.renameShop.rawValue, titleZh: "改名",
                                 titleEn: "Rename", detailZh: nil, detailEn: nil, payload: nil, entityIDs: [shopID], awardIDs: [], undoable: false)
        context.insert(old); context.insert(fresh); context.insert(other)
        #expect(h.store.pagePreviews(matching: old).isEmpty)          // 登记之前的不算
        #expect(h.store.pagePreviews(matching: other).isEmpty)        // 种类对不上
        #expect(h.store.pagePreviews(matching: fresh) == [id])

        _ = h.store.resolve(id, .approve, final: ["record_id": .string(fresh.id.uuidString)], now: h.clock.now)
        let stubs = turn.blocks.compactMap { block -> KeeperStubModel? in
            if case .stub(let m) = block { return m }
            return nil
        }
        #expect(stubs.count == 1)
        #expect(stubs.first?.style == .done)
        let events = h.store.drainEvents()
        #expect(events.count == 1)
        #expect(events.first?["status"]?.stringValue == "edited_applied")
    }

    @Test func pagePreviewsExpireAfterTenMinutes() {
        let h = Harness()
        let id = h.register(surface: .page)
        h.clock.advance(599)
        h.store.expireDue(now: h.clock.now)
        #expect(h.store.outcome(id) == nil)
        h.clock.advance(1)
        h.store.expireDue(now: h.clock.now)
        #expect(h.store.outcome(id)?.status == .expired)
        #expect(h.store.drainEvents().first?["status"]?.stringValue == "expired")
    }

    // MARK: 杂项

    @Test func resetClearsEverythingAndReleasesWaiters() async {
        let h = Harness()
        let id = h.register()
        let waiting = Task { @MainActor in await h.store.wait(id) }
        await AIC1World.settle()
        h.store.reset()
        #expect(await waiting.value.status == .awaitingUser)
        #expect(h.store.pendingIDs.isEmpty)
        #expect(h.register() == "p_81")
    }

    @Test func outcomeJSONKeepsTheContractShapeAndLeavesTheStubOut() {
        let outcome = AssistantPreviewOutcome(.applied, fields: ["record_id": "r_1a2b3c4d"], recordID: UUID(),
                                              stub: AssistantPreviewStub(stamp: "已 记", title: "星巴克 £4.50 → 咖啡"))
        #expect(outcome.json(previewID: "p_81").rendered() == #"{"preview_id":"p_81","record_id":"r_1a2b3c4d","status":"applied"}"#)
        #expect(AssistantPreviewStore.number("p_93") == "P-93")
    }
}
