//
//  AIF5FlowTests.swift
//  financeTests · v7 AI 接口批 · F5 会话编排 —— 同意卡答完之后的续办、「再试一次」、每一种失败的落点、卡停着时的让路
//
//  「对抗验伪要盯落点」：连不上、被拒答、撞上限、轮数用完、预览过期、用户改了同意 —— 每一种都断言会话流里出现的是什么、库变没变。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct AIF5FlowTests {

    // MARK: - 同意卡答完：那句话在同一轮上接着办

    @Test func grantingConsentFinishesTheHeldSentenceInTheCloud() async throws {
        // 第四轮 W14：联网时这一句直接交工具循环（改前先发抽取、由引擎出草稿卡）；卡停着等按，所以不 `settle`。
        let w = try F5World(consent: .undecided, deviceReady: true, steps: [f5StarbucksPropose()])
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard)
        let segment = w.conversation.toolLoop.conversationID
        let before = w.digest
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        #expect(w.consent.value == .granted)                            // 记下答复（设置页那一行读的同一份）
        #expect(card.decision == .granted)
        #expect(w.conversation.toolLoop.conversationID != segment)      // 改了同意 ⇒ 工具循环新开一段（契约 §0.2 末条）
        #expect(w.chat.turns.count == 1)                                // 同一轮，不多一条「你」的话
        #expect(turn.blockNames == ["consent", "draft"])
        #expect(turn.draftCard?.draft.amount == 32)
        #expect(w.transport.requests.map(\.route) == [.tools])          // 走的是云端（W14 起不再先发抽取）
        #expect(w.device.calls.isEmpty)
        #expect(w.digest == before)                                     // 草稿卡还没按：库没变
    }

    @Test func decliningConsentFinishesTheHeldSentenceOnTheDevice() async throws {
        let w = try F5World(consent: .undecided, deviceReady: true, steps: [])
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard)
        await w.conversation.answerConsent(card, granted: false, router: w.router, context: w.context)
        await w.settle()
        #expect(w.consent.value == .declined)
        #expect(card.decision == .declined)
        #expect(w.chat.turns.count == 1)
        #expect(turn.draftCard?.draft.amount == 32)                     // 端侧（规则模型替身）办成了
        #expect(w.transport.requests.isEmpty)                           // 一个字都没出设备
        #expect(w.device.calls.contains { $0.hasPrefix("route:") })
        // 同一张卡只认第一次答复：再按「好」什么都不变。
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        #expect(w.consent.value == .declined)
        #expect(w.transport.requests.isEmpty)
    }

    @Test func letTheKeeperGoOnlineReoffersTheCardOnThatTurn() async throws {
        let w = try F5World(consent: .declined, deviceReady: false, steps: [f5StarbucksPropose()])
        let turn = await w.say("星巴克 32")
        #expect(turn.needsCloudBlock != nil)
        w.actions.perform(.consent)                                     // 「让掌柜联网」那颗钮
        let card = try #require(turn.consentCard)                       // 那颗钮换成了同意卡，摆在同一轮上
        #expect(turn.needsCloudBlock == nil)
        #expect(card.heldUtterance == "星巴克 32")
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)   // W14：卡由工具摆、停着等按
        #expect(turn.say?.text != AssistantConsentCopy.needsCloud("zh-Hans"))
        #expect(turn.draftCard?.draft.amount == 32)                     // 联网之后那一句接着办成了
        #expect(w.chat.turns.count == 1)
    }

    // MARK: - 连不上 → 再试一次 → 办成（原地重试，RULINGS E3）

    @Test func offlineThenRetryInPlaceThenDone() async throws {
        let w = try F5World(consent: .granted, steps: [.fail(.offline), f5StarbucksPropose()])   // W14：第一发就是工具循环
        let before = w.digest
        let turn = await w.say("星巴克 32")
        #expect(turn.say?.text == AssistantConsentCopy.offline("zh-Hans"))
        #expect(turn.hasRetry)
        #expect(turn.draftCard == nil)
        #expect(w.digest == before)
        await w.conversation.retry("星巴克 32", router: w.router, context: w.context)   // 卡停着等按：不 `settle`
        #expect(w.chat.turns.count == 1)                                // 还是那一轮
        #expect(turn.hasRetry == false)                                 // 「再试一次」收掉了
        #expect(turn.say?.text != AssistantConsentCopy.offline("zh-Hans"))
        #expect(turn.draftCard?.draft.amount == 32)
        #expect(w.transport.requests.count == 2)                        // 「再试一次」重新发了请求
        #expect(w.digest == before)
    }

    @Test func quotaUsedUpHasNoRetry() async throws {
        let w = try F5World(consent: .granted, steps: [.fail(.quotaExceeded(retryAfter: 3600))])
        let before = w.digest
        let turn = await w.say("星巴克 32")
        #expect(turn.say?.text == KeeperConversationCopy.quotaUsedUp("zh-Hans"))
        #expect(turn.hasRetry == false)
        #expect(turn.blocks.isEmpty)
        #expect(w.device.calls.isEmpty)
        #expect(w.digest == before)
    }

    // MARK: - 工具循环的每一种落点（云端升级之后）

    private func escalated(_ steps: [ScriptedAssistantTransport.Step], registry: AssistantToolRegistry? = nil)
        async throws -> (KeeperChatTurn, F5World, String) {
        let w = try F5World(consent: .granted, steps: steps, cloud: F5SpyModel(route: .outOfScope), registry: registry)
        let before = w.digest
        let turn = await w.say("帮我看看这个")
        return (turn, w, before)
    }

    @Test func refusalLandsAsOneOutOfScopeLine() async throws {
        let (turn, w, before) = try await escalated([f5Stop(.refusal)])
        #expect(turn.say?.text == KeeperCopy.outOfScope("zh-Hans"))
        #expect(turn.blocks.isEmpty)
        #expect(w.digest == before)
    }

    @Test func maxTokensLandsAsAPaperJam() async throws {
        let (turn, w, before) = try await escalated([f5Stop(.maxTokens)])
        #expect(turn.say?.text == KeeperCopy.paperJam("zh-Hans"))
        #expect(turn.blocks.isEmpty)
        #expect(w.digest == before)
    }

    @Test func runningOutOfRoundsLandsAsAPaperJam() async throws {
        let rounds = (1...AssistantLimits.maxRoundsPerTurn).map { i in
            ScriptedAssistantTransport.toolUse([(id: "t\(i)", name: "get_overview", input: [:])])
        }
        let (turn, w, before) = try await escalated(rounds, registry: AssistantToolRegistry(tools: [F5FakeReadTool()]))
        #expect(w.transport.requests.count == AssistantLimits.maxRoundsPerTurn)
        #expect(turn.say?.text == KeeperCopy.paperJam("zh-Hans"))
        #expect(turn.hasRetry == false)
        #expect(w.digest == before)
    }

    @Test func offlineInsideTheLoopRetriesInPlace() async throws {
        let (turn, w, before) = try await escalated([.fail(.offline), ScriptedAssistantTransport.text("这个我帮不上。")])
        #expect(turn.say?.text == AssistantConsentCopy.offline("zh-Hans"))
        #expect(turn.hasRetry)
        #expect(w.digest == before)
        await w.conversation.retry("帮我看看这个", router: w.router, context: w.context)
        await w.settle()
        #expect(w.chat.turns.count == 1)
        #expect(turn.say?.text == "这个我帮不上。")
        #expect(turn.hasRetry == false)
    }

    @Test func quotaInsideTheLoopHasNoRetry() async throws {
        let (turn, w, before) = try await escalated([.fail(.quotaExceeded(retryAfter: nil))])
        #expect(turn.say?.text == KeeperConversationCopy.quotaUsedUp("zh-Hans"))
        #expect(turn.hasRetry == false)
        #expect(w.digest == before)
    }

    // MARK: - 预览过期：卡变成「过期」、掌柜说那句，再按也不写

    @Test func anExpiredDraftWritesNothingEvenIfTappedLater() async throws {
        let w = try F5World(consent: .declined, deviceReady: true, steps: [])
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.draftCard)
        let before = w.digest
        w.clock.advance(AssistantLimits.previewNudgeAfter + 1)
        w.services.previews.expireDue(now: w.clock.now)
        #expect(turn.say?.text == KeeperChatCopy.nudge("zh-Hans"))     // 4 分钟：提醒一声
        w.clock.advance(AssistantLimits.previewExpiresAfterNudge)
        w.services.previews.expireDue(now: w.clock.now)
        #expect(card.state == .expired)
        #expect(turn.say?.text == KeeperChatCopy.expired("zh-Hans"))
        w.actions.approve(card.previewID)                               // 过期之后再按
        #expect(card.state == .expired)
        #expect(w.digest == before)
    }

    // MARK: - 用户在设置里改了同意：工具循环新开一段，下一句按新的走

    @Test func changingConsentInSettingsResetsTheSegmentAndSwitchesBrains() async throws {
        let w = try F5World(consent: .granted, deviceReady: true, steps: [])
        w.conversation.listenForConsentChanges()
        let segment = w.conversation.toolLoop.conversationID
        w.consent.value = .declined                                     // 设置页那一行关掉（F1：写存储 + 发事件）
        StreetEvents.post(.settingsChanged(key: AssistantConsentStore.consentKey), context: w.context)
        #expect(w.conversation.toolLoop.conversationID != segment)
        let turn = await w.say("星巴克 32")
        #expect(w.transport.requests.isEmpty)                           // 下一句就不联网
        #expect(turn.draftCard != nil)
    }

    // MARK: - 工具循环停在卡上：掌柜条能收下一句；按了才写；新的一句来了卡先让路

    private func proposeLatte() -> ScriptedAssistantTransport.Step {
        ScriptedAssistantTransport.toolUse([(id: "p1", name: "propose_receipt",
                                             input: ["amount": 4.6, "merchant": "Pret", "shop": "咖啡"])])
    }

    @Test func aToolCardParksTheTurnAndWritesOnlyOnTap() async throws {
        let w = try F5World(consent: .granted, steps: [proposeLatte(), ScriptedAssistantTransport.text("记好了，在咖啡铺。")],
                            cloud: F5SpyModel(route: .outOfScope))
        let before = w.digest
        let turn = await w.submitOnly("早上那杯拿铁 4.6 帮我记上")
        let card = try #require(turn.draftCard)                         // `submit` 回来了：卡摆着，等你按
        #expect(card.state == .pending)
        #expect(turn.isThinking == false)
        #expect(w.digest == before)                                     // 按钮之前库没变
        w.actions.approve(card.previewID)
        await w.settle()
        #expect(card.state == .applied)
        #expect(turn.say?.text == "记好了，在咖啡铺。")
        #expect(w.digest != before)
        let rows = (try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []
        #expect(rows.contains { $0.merchant == "Pret" && abs($0.amount - 4.6) < 0.001 })
    }

    @Test func aNewSentenceMakesTheParkedCardStepAside() async throws {
        let w = try F5World(consent: .granted, steps: [proposeLatte(), ScriptedAssistantTransport.text("摆好了，你看一眼再按。")],
                            cloud: F5SpyModel(route: .outOfScope))
        let before = w.digest
        let first = await w.submitOnly("早上那杯拿铁 4.6 帮我记上")
        let card = try #require(first.draftCard)
        let second = await w.say("电力还剩多少")                        // 规则就能答的一句
        await w.settle()
        #expect(first.say?.text == "摆好了，你看一眼再按。")             // 上一句的工具调用回了 awaiting_user，模型说完那一句
        #expect(card.state == .pending)                                 // 卡留着
        #expect(second.hasRetry == false)
        #expect(second.answerCard != nil || second.say?.text == KeeperCopy.noPower("zh-Hans"))
        #expect(w.digest == before)
        // 后来按了：照常写，结果进下一次请求的事件（规格 §6.2）。
        w.actions.approve(card.previewID)
        #expect(card.state == .applied)
        let events = w.services.previews.drainEvents()
        #expect(events.contains { $0["event"]?.stringValue == "preview_resolved" && $0["status"]?.stringValue == "applied" })
    }
}
