//
//  AIFXFOfflineTests.swift
//  financeTests · v7 AI 接口批 FX-F —— Q2：已经摆出了查到的卡、之后才连不上，掌柜那句要照实
//
//  SMOKE2 C6：工具循环第一轮摆了答案卡，第二轮断了，掌柜却说「现在连不上，这句我答不了」—— 卡明明摆着。
//  复审 R1-12 的「先说办成了什么」只认写入办成的卡；这里把「这一轮已经摆出了展示类的卡」也算进去：说照实的一句，照给「再试一次」。
//  两种都有时写入办成的那一句优先。夹具用 F5 的 `F5World`（脚本化假传输 + 规则模型替身）；⛔ 不连网、不出现任何 key、不跑真模型。
//
//  跑法：bash scripts/v7/test.sh financeTests/AIFXFOfflineTests
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIFXFOfflineTests {

    private func spending() -> ScriptedAssistantTransport.Step {
        ScriptedAssistantTransport.toolUse([(id: "s1", name: "get_spending",
                                             input: ["period": "this_month", "group_by": "shop", "show": true])])
    }

    private func latte() -> ScriptedAssistantTransport.Step {
        ScriptedAssistantTransport.toolUse([(id: "p1", name: "propose_receipt", input: ["amount": .number(4.6), "merchant": "Pret", "shop": "咖啡"])])
    }

    /// C6 的形状：答案卡摆着、第二发连不上 ⇒「查到的已经摆出来了…」+「再试一次」，不说「这句我答不了」；续上之后那句换成模型的话。
    @Test func aShownCardThenOfflineSaysTheCardIsShown() async throws {
        let w = try F5World(consent: .granted, steps: [spending(), .fail(.offline), ScriptedAssistantTransport.text("这个月吃饭那家花得最多。")],
                            cloud: F5SpyModel(route: .outOfScope))
        let said = "帮我看看最近钱都花哪了"
        let turn = await w.say(said)
        #expect(turn.answerCard != nil, "get_spending(show: true) 应摆一张答案卡")
        #expect(turn.say?.text == KeeperConversationCopy.shownThenOffline("zh-Hans"))
        #expect(turn.say?.text != AssistantConsentCopy.offline("zh-Hans"))
        #expect(turn.hasRetry)

        await w.conversation.retry(said, router: w.router, context: w.context)
        await w.settle()
        #expect(turn.say?.text == "这个月吃饭那家花得最多。")
        #expect(turn.hasRetry == false)
        #expect(w.transport.requests.count == 3)
    }

    /// 英文那一句。
    @Test func theEnglishLine() async throws {
        let w = try F5World(lang: "en", consent: .granted, steps: [spending(), .fail(.offline)], cloud: F5SpyModel(route: .outOfScope))
        let turn = await w.say("where did my money go lately")
        #expect(turn.answerCard != nil)
        #expect(turn.say?.text == KeeperConversationCopy.shownThenOffline("en"))
        #expect(turn.say?.text == "What I found is shown here; then the connection dropped, so I didn't finish.")
        #expect(turn.hasRetry)
    }

    /// 一张卡都没摆就连不上：照旧稿图 88 那句「现在连不上，这句我答不了…」+「再试一次」。
    @Test func nothingShownThenOfflineKeepsTheMockupLine() async throws {
        let w = try F5World(consent: .granted, steps: [.fail(.offline)], cloud: F5SpyModel(route: .outOfScope))
        let turn = await w.say("帮我看看最近钱都花哪了")
        #expect(turn.blocks.contains { if case .answer = $0 { return true }; return false } == false)
        #expect(turn.say?.text == AssistantConsentCopy.offline("zh-Hans"))
        #expect(turn.hasRetry)
    }

    /// 答案卡摆着、草稿卡也付掉了，之后连不上：写入办成的那一句优先（R1-12 的 `doneThen`）。
    @Test func aDoneCardWinsOverAShownCard() async throws {
        let w = try F5World(consent: .granted, steps: [spending(), latte(), .fail(.offline)], cloud: F5SpyModel(route: .outOfScope))
        let turn = await w.submitOnly("看看这个月花了多少，再把早上那杯拿铁 4.6 记上")
        #expect(turn.answerCard != nil)
        let card = try #require(turn.draftCard)
        w.actions.approve(card.previewID)
        await w.settle()
        #expect(card.state == .applied)
        let title = try #require(card.outcome?.title)
        // R5B 跟进（RULINGS H2「第五轮新稿实现时总控定的三处」①）：那一句排在卡后面（`KeeperChatBlock.line`），「再试一次」在它底下；卡上面没有话。
        #expect(turn.lineTexts == [KeeperConversationCopy.doneThen([title], .offline, "zh-Hans")])
        #expect(turn.say == nil)
        #expect(turn.blockNames.suffix(2) == ["line", "picks"])
        #expect(turn.hasRetry)
    }
}
