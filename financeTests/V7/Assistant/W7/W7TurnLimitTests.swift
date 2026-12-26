//
//  W7TurnLimitTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W7：一句话的总时限、从外面叫停、办着的时候再发一句（审查清单 B7 的客户端那一半）
//  W7b（稿图 167–170）：落的话换成设计的那几句（「停了，这句没办。」「这句一分钟还没办完，我先停了。」…），一轮已经摆了卡时那一句排在卡后面
//  （`KeeperChatBlock.line`），「再试一次」只在续得上尾巴时给；办着的时候条里的字留着、发不出去（168）。
//
//  夹具：`W7World`（`W7Transport` 能「挂住」一发、`W7TurnClock` 手拨总时限的钟）；⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W7TurnLimitTests {

    /// 放手的闸直接交给工具循环的一句（第一跳就是工具循环，不发抽取）。
    private static let toolSentence = "我上周在哪花了钱？"

    // MARK: - 现状：一句话在办的时候，掌柜条上再发一句

    /// 掌柜条上一句还在办（在想），再按发送 / 回车 ⇒ 发不出去：什么都不办，打的字留在条里（`router.keeperText` 没清）；
    /// 条这时是忙的样子（右边「停」、占位字「掌柜在想 · 点右边的方块停下」），这一句完了才变回箭头（W7b · 稿图 168；W7 时这条叫
    /// `aSentenceTypedWhileOneIsInFlightIsDroppedToday`，管的是「悄悄丢、没有提示」那个现状）。贴纸 / 例句不走这一道（直接交给会话编排，排在后面）。
    @Test func aSentenceTypedWhileThinkingStaysInTheBar() async throws {
        let w = try W7World(steps: [.hang])
        let bridge = KeeperBridge(chat: w.chat)
        bridge.conversation = w.conversation
        let first = Task { @MainActor in await bridge.submit(Self.toolSentence, router: w.router, context: w.context) }
        await w7Wait { w.transport.isHanging }
        #expect(w.transport.isHanging, "前提：第一句的那一发挂着")
        #expect(bridge.isBusy)
        #expect(bridge.isThinking, "在想：掌柜条右边应是「停」")
        #expect(bridge.placeholder == KeeperBridge.thinkingPlaceholder)
        w.router.keeperText = "星巴克 32"                                  // 又打了一句，按发送
        await bridge.submit("星巴克 32", router: w.router, context: w.context)
        #expect(w.chat.turns.count == 1, "第二句没进会话流（被丢掉了）")
        #expect(w.chat.turns.first?.said == Self.toolSentence)
        #expect(w.router.keeperText == "星巴克 32", "打的字留在条里")
        #expect(w.transport.requests.count == 1)
        w.transport.release(.offline)                                      // 收尾：放行第一句
        await first.value
        await w.settle()
        #expect(bridge.isBusy == false)
        #expect(bridge.isThinking == false, "这一句完了：右边变回箭头")
        #expect(w.router.keeperText == "星巴克 32", "字还在，自己点发送")
    }

    /// 总时限之前（到点之前），挂住的那一发就一直等着：没有别的东西去停它，「在想」一直亮着。
    /// （改之前根本没有总时限 —— 客户端每一发自己的超时是 190 秒（`RelayHTTP.keeperTimeout`），一句话最多 6 发。）
    @Test func beforeTheDeadlineAHangingRequestJustWaits() async throws {
        let w = try W7World(steps: [.hang])
        let task = w.start(Self.toolSentence)
        await w7Wait { w.transport.isHanging }
        try? await Task.sleep(nanoseconds: 200_000_000)
        let turn = try #require(w.chat.turns.last)
        #expect(turn.isThinking, "还在想")
        #expect(turn.say == nil)
        #expect(w.transport.cancellations == 0, "没有东西去停那一发")
        w.transport.release(.offline)
        await task.value
        await w.settle()
        #expect(turn.say?.text == AssistantConsentCopy.offline("zh-Hans"))
    }

    // MARK: - 总时限（`KeeperTurnGuard.deadline`）

    private static func proposeLatte(_ id: String = "p1") -> ScriptedAssistantTransport.Step {
        ScriptedAssistantTransport.toolUse([(id: id, name: "propose_receipt", input: ["amount": .number(4.6), "merchant": "Pret", "shop": "咖啡"])])
    }

    /// 掌柜引擎办不了、升级到工具循环的一句（云端那只模型钉死成「域外」，抽取那一跳不发）。
    private static let latteSentence = "早上那杯拿铁 4.6 帮我记上"

    /// 第一发挂住、到点：那一发就地停掉，落「这句一分钟还没办完，我先停了。」+「再试一次」（W7b · 稿图 169；W7 时借的是「现在连不上…」）；
    /// 什么都没写。「再试一次」整句重发（模型没看到过这句话）。
    @Test func theDeadlineStopsAHangingRequestAndSaysSo() async throws {
        #expect(KeeperTurnGuard.deadline == 60)
        let w = try W7World(steps: [.hang, .step(ScriptedAssistantTransport.text("上周吃饭花得最多。"))])
        let before = w.digest
        let task = w.start(Self.toolSentence)
        await w7Wait { w.transport.isHanging && w.turnClock.isWaiting }
        #expect(w.turnClock.requested == [60], "第一发等满总时限")
        w.turnClock.fire()                                                 // 到点
        await task.value
        await w.settle()
        let turn = try #require(w.chat.turns.last)
        #expect(turn.say?.text == KeeperConversationCopy.stopped(.deadline, "zh-Hans"))
        #expect(turn.say?.text == "这句一分钟还没办完，我先停了。")
        #expect(turn.hasRetry)
        #expect(turn.isThinking == false)
        #expect(turn.blockNames == ["picks"])
        await w7Wait { w.transport.cancellations == 1 }
        #expect(w.transport.cancellations == 1, "在路上的那一发应被停掉")
        #expect(w.digest == before)
        await w.conversation.retry(Self.toolSentence, router: w.router, context: w.context)
        await w.settle()
        #expect(turn.say?.text == "上周吃饭花得最多。")
        #expect(turn.hasRetry == false)
        #expect(w.transport.requests.count == 2)
        #expect(w.chat.turns.count == 1)
    }

    /// 改前：抽取那一跳挂住、到点。第四轮 W14（RULINGS H4-104）起「星巴克 32」联网时第一发就是工具循环 —— 挂住、到点，同一个落点
    /// （不退回端侧、不摆这一句的任何结果）。
    @Test func theDeadlineDuringAPlainLogSentenceSaysSo() async throws {
        let w = try W7World(steps: [.hang])                                // 真的 `ClaudeKeeperModel`（W14 起不再被调）
        let task = w.start("星巴克 32")
        await w7Wait { w.transport.isHanging && w.turnClock.isWaiting }
        #expect(w.transport.requests.map(\.route) == [.tools])
        w.turnClock.fire()
        await task.value
        await w.settle()
        let turn = try #require(w.chat.turns.last)
        #expect(turn.say?.text == KeeperConversationCopy.stopped(.deadline, "zh-Hans"))
        #expect(turn.hasRetry)
        #expect(turn.draftCard == nil)
        #expect(w.device.calls.isEmpty)                                    // ⛔ 不退回端侧
    }

    /// 卡付掉之后、下一发挂住到点：先说办成了什么（「「X」已经办好了；后面的一分钟还没办完，我先停了。」，W7b），那一句排在卡后面；
    /// 给「再试一次」（工具循环续得上尾巴：只办没办的那一截）。
    @Test func theDeadlineAfterADoneCardSaysWhatWasDone() async throws {
        let w = try W7World(steps: [.step(Self.proposeLatte()), .hang], cloud: F5SpyModel(route: .outOfScope))
        let turn = await w.submitOnly(Self.latteSentence)
        let card = try #require(turn.draftCard)
        w.actions.approve(card.previewID)                                  // 付款：写库；工具循环接着发下一发 → 挂住
        await w7Wait { w.transport.isHanging && w.turnClock.isWaiting }
        w.turnClock.fire()
        await w.settle()
        #expect(card.state == .applied)
        let title = try #require(card.outcome?.title)
        #expect(turn.lineTexts == [KeeperConversationCopy.stopped(.deadline, done: [title], "zh-Hans")])
        #expect(turn.say == nil, "那一句排在卡后面，不是卡上面那一句")
        #expect(turn.blockNames == ["draft", "line", "picks"])
        #expect(turn.hasRetry)
    }

    /// 到点时还有卡摆着（工具那一步已经回了 `awaiting_user`、下一发在路上）：⛔ 卡不作废，到点之后照样能按、照样写。
    @Test func theDeadlineLeavesAPendingCardAsItIs() async throws {
        let w = try W7World(steps: [.step(Self.proposeLatte()), .hang], cloud: F5SpyModel(route: .outOfScope))
        let pretBefore = ((try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []).filter { $0.merchant == "Pret" }.count
        let turn = await w.submitOnly(Self.latteSentence)
        let card = try #require(turn.draftCard)
        w.services.previews.yieldWaiting()                                 // 那一步先回 `awaiting_user`（卡留着），下一发出门 → 挂住
        await w7Wait { w.transport.isHanging && w.turnClock.isWaiting }
        w.turnClock.fire()
        await w.settle()
        #expect(card.state == .pending, "到点不许作废摆着的卡")
        #expect(turn.lineTexts == [KeeperConversationCopy.stopped(.deadline, pending: .draft(logs: false), "zh-Hans")])
        #expect(turn.hasRetry)
        w.actions.approve(card.previewID)
        #expect(card.state == .applied)
        let pret = ((try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []).filter { $0.merchant == "Pret" }.count
        #expect(pret == pretBefore + 1)
    }

    /// 总时限只算等回话的时间：第一发在路上 40 秒，卡摆着用户看了 10 分钟（不算），第二发只剩 20 秒。
    @Test func theDeadlineCountsOnlyTimeSpentWaitingForReplies() async throws {
        let w = try W7World(steps: [.advance(40, then: Self.proposeLatte()), .hang], cloud: F5SpyModel(route: .outOfScope))
        let turn = await w.submitOnly(Self.latteSentence)
        let card = try #require(turn.draftCard)
        #expect(w.conversation.turnGuard.elapsed == 40)
        w.turnClock.advance(600)                                           // 卡摆着，用户看了 10 分钟
        w.actions.approve(card.previewID)
        await w7Wait { w.transport.isHanging && w.turnClock.isWaiting }
        #expect(w.turnClock.requested == [60, 20], "第二发应只剩 20 秒")
        w.turnClock.fire()
        await w.settle()
        #expect(turn.hasRetry)
    }

    /// 不在一句话里（`begin` 之前）：原样转发，不计时。
    @Test func outsideASentenceTheGuardJustForwards() async throws {
        let clock = W7TurnClock()
        let guarded = KeeperTurnGuard(base: ScriptedAssistantTransport([ScriptedAssistantTransport.text("好。")]), clock: clock.clock)
        let request = AssistantCloudRequest(route: .tools, system: [], messages: [])
        let response = try await guarded.send(request)
        #expect(response.text == "好。")
        #expect(clock.requested.isEmpty)
        #expect(guarded.halt() == false, "没有一句在办：叫停什么都不做")
    }

    // MARK: - 从外面叫停（`stopCurrentTurn`）

    @Test func stoppingFromOutsideHaltsTheRequestInFlight() async throws {
        let w = try W7World(steps: [.hang, .step(ScriptedAssistantTransport.text("上周吃饭花得最多。"))])
        #expect(w.conversation.stopCurrentTurn() == false, "没有一句在办：什么都不做")
        let task = w.start(Self.toolSentence)
        await w7Wait { w.transport.isHanging }
        #expect(w.conversation.stopCurrentTurn())
        await task.value
        await w.settle()
        let turn = try #require(w.chat.turns.last)
        #expect(turn.say?.text == KeeperConversationCopy.stopped(.tapped, "zh-Hans"))
        #expect(turn.say?.text == "停了，这句没办。")
        #expect(turn.say?.text != AssistantConsentCopy.offline("zh-Hans"), "叫停不是「连不上」")
        #expect(turn.hasRetry)
        await w7Wait { w.transport.cancellations == 1 }
        #expect(w.transport.cancellations == 1, "在路上的那一发应被停掉")
        #expect(w.transport.requests.count == 1)
        #expect(w.conversation.stopCurrentTurn() == false)
        // 「再试一次」照常：叫停的记号、计时都清了
        await w.conversation.retry(Self.toolSentence, router: w.router, context: w.context)
        await w.settle()
        #expect(turn.say?.text == "上周吃饭花得最多。")
        #expect(turn.hasRetry == false)
    }

    /// 停在卡上时叫停：那一步回 `awaiting_user`、卡留着照样能按；之后一个请求都不发；卡后面落「后面的停了。上面这张草稿还在，要记就按「付款」。」
    /// +「再试一次」（W7b · 稿图 170）。
    @Test func stoppingWhileACardWaitsKeepsTheCardAndSendsNothingMore() async throws {
        let w = try W7World(steps: [.step(Self.proposeLatte()), .step(ScriptedAssistantTransport.text("不该发出去。"))],
                            cloud: F5SpyModel(route: .outOfScope))
        let turn = await w.submitOnly(Self.latteSentence)
        let card = try #require(turn.draftCard)
        #expect(w.conversation.stopCurrentTurn())
        await w.settle()
        #expect(w.transport.requests.count == 1, "叫停之后又发了请求")
        #expect(card.state == .pending)
        #expect(turn.lineTexts == ["后面的停了。上面这张草稿还在，要记就按「付款」。"])
        #expect(turn.blockNames == ["draft", "line", "picks"])
        #expect(turn.hasRetry)
        w.actions.approve(card.previewID)
        #expect(card.state == .applied)
        #expect(w.transport.requests.count == 1)
    }

    /// 同一步里两张卡（草稿卡 + 确认小票）摆着时叫停：W18（RULINGS H5-112）起两张是一起摆出来的（改前第二张不再摆、回一行「叫停了」）——
    /// 两张都留着、都能按；卡后面那一句说「上面这几张卡还在，照样能按。」（S18）；「再试一次」续上时两条结果（都是 awaiting_user）一起带回去。
    @Test func stoppingWhileTwoCardsWaitKeepsBoth() async throws {
        let w = try W7World(steps: [
            .step(ScriptedAssistantTransport.toolUse([
                (id: "a", name: "propose_receipt", input: ["amount": .number(4.6), "merchant": "Pret", "shop": "咖啡"]),
                (id: "b", name: "propose_budget", input: ["scope": "shop_limit", "shop": "咖啡", "amount": 150]),
            ])),
            .step(ScriptedAssistantTransport.text("拿铁和额度两张都摆着，按了就办。")),
        ], cloud: F5SpyModel(route: .outOfScope))
        let turn = await w.submitOnly("帮我看看这个")
        #expect(turn.draftCard != nil)
        #expect(turn.confirmCard != nil, "W18：两张一起摆出来")
        #expect(w.conversation.stopCurrentTurn())
        await w.settle()
        #expect(w.transport.requests.count == 1)
        #expect(turn.draftCard?.state == .pending)
        #expect(turn.confirmCard?.state == .pending)
        #expect(turn.lineTexts == [KeeperConversationCopy.stopped(.tapped, pending: .mixed(count: 2), "zh-Hans")])
        #expect(turn.hasRetry)
        await w.conversation.retry("帮我看看这个", router: w.router, context: w.context)
        await w.settle()
        #expect(turn.lineTexts.isEmpty, "续上之后卡后面那一句收掉")
        let last = w.transport.requests.last?.messages.last
        let results = w7ToolResults(last)
        #expect(results.map { $0["tool_use_id"]?.stringValue } == ["a", "b"], "续上的那一条应只带两条结果")
        #expect(results.allSatisfy { $0["is_error"]?.boolValue != true }, "两张都摆了：没有「叫停了」那一行")
        #expect(turn.say?.text == "拿铁和额度两张都摆着，按了就办。")
    }
}
