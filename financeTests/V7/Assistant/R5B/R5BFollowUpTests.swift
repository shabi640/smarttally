//
//  R5BFollowUpTests.swift
//  financeTests · v7 AI 接口批 · 第五轮新稿 R5B 跟进（总控 11-16：R5B-NOTES ⑥ 第 1、2 条照建议 B；RULINGS H2「第五轮新稿实现时总控定的三处」①②）
//
//  ① 先办成了一张卡再撞上的其余几种 —— 今天联网次数用完（quota）、订阅三档（F9-69）、连不上 + 再试一次（R1-12）、卡纸 —— 那一句也排在卡后面
//     （`KeeperChatBlock.line`，同 169 / 170 / 186）；「再试一次」照旧跟着那一句、在它底下；没有先办成一张卡的摆法不变。
//  ② 回执卡那一行的标题照稿图：中文「Pret £4.60 → 咖啡铺」、英文「Pret £4.60 → Coffee」（稿图 74「星巴克 £32.00 → 咖啡铺」，
//     英文 `i18n-en-4.js` 第 20 行 "Starbucks # → Coffee"）；92 那种确认小票的标题英文「Coffee limit · £120 → £150」（`i18n-en-4.js`「咖啡铺额度 · # → #」）。
//  夹具：F5 的 `F5World`、C1 的 `AIC1World`；⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct R5BFollowUpTests {

    /// 一张会办成的草稿卡（同 RS2 / FX-F 的写法）：Pret £4.60 记进咖啡铺。
    private static func latte(_ lang: String) -> ScriptedAssistantTransport.Step {
        ScriptedAssistantTransport.toolUse([(id: "p1", name: "propose_receipt",
                                             input: ["amount": .number(4.6), "merchant": "Pret", "shop": .string(lang.hasPrefix("zh") ? "咖啡" : "Coffee")])])
    }

    /// 回来半截（`max_tokens`）：落「卡纸」。
    private static let cut = ScriptedAssistantTransport.Step.reply(
        AssistantCloudResponse(content: [["type": "text", "text": "这个月"]], stopReason: .maxTokens))

    /// 说一句、按下草稿卡的「付款」、等这一句落定；回这一轮和那张卡收成的那一行的标题。
    private func payThenFail(_ steps: [ScriptedAssistantTransport.Step], lang: String = "zh-Hans",
                             said: String = "早上那杯拿铁 4.6 帮我记上") async throws -> (F5World, KeeperChatTurn, String) {
        let w = try F5World(lang: lang, consent: .granted, steps: steps, cloud: F5SpyModel(route: .outOfScope))
        w.conversation.entitledReader = { true }
        let turn = await w.submitOnly(said)
        let card = try #require(turn.draftCard)
        w.actions.approve(card.previewID)
        await w.settle()
        #expect(card.state == .applied)
        return (w, turn, try #require(card.outcome?.title))
    }

    // MARK: - ① 其余几种「先办成了一张卡再撞上」：那一句排在卡后面

    /// 今天联网的次数用完了（`quotaExceeded`）：「「X」已经办好了；今天掌柜联网的次数用完了，剩下的明天再来；手记照常。」排在卡后面，不给「再试一次」。
    @Test func aDoneCardThenQuotaPutsTheLineAfterTheCard() async throws {
        let (_, turn, title) = try await payThenFail([Self.latte("zh-Hans"), .fail(.quotaExceeded(retryAfter: 3_600))])
        #expect(turn.say == nil, "那一句不该印在卡的上面：\(turn.say?.text ?? "")")
        #expect(turn.lineTexts == [KeeperConversationCopy.doneThen([title], .quota, "zh-Hans")])
        #expect(turn.blockNames == ["draft", "line"])
        #expect(turn.hasRetry == false)
    }

    /// 订阅三档（F9-69）：同上，各自那一句排在卡后面，不给「再试一次」。
    @Test(arguments: [AssistantTransportError.subscriptionRejected, .subscriptionDeviceLimit(limit: 3), .subscriptionPeriodQuotaExceeded(resetsAt: nil)])
    func aDoneCardThenASubscriptionStopPutsTheLineAfterTheCard(_ error: AssistantTransportError) async throws {
        let (_, turn, title) = try await payThenFail([Self.latte("zh-Hans"), .fail(error)])
        #expect(turn.say == nil, "那一句不该印在卡的上面：\(turn.say?.text ?? "")")
        let want = KeeperConversationCopy.subscriptionLine(for: error, done: [title], "zh-Hans")
        #expect(turn.lineTexts == [want ?? "?"])
        #expect(turn.blockNames == ["draft", "line"])
        #expect(turn.hasRetry == false)
    }

    /// 连不上（R1-12）：「「X」已经办好了；之后没连上，这句剩下的我答不了。」排在卡后面，「再试一次」跟在它底下；
    /// 点「再试一次」续上之后，那一句和那颗钮一起收掉，掌柜照常说新的一句（`KeeperConversation.retry`）。
    @Test func aDoneCardThenOfflinePutsTheLineAfterTheCardWithTheRetryUnderIt() async throws {
        let said = "早上那杯拿铁 4.6 帮我记上"
        let (w, turn, title) = try await payThenFail([Self.latte("zh-Hans"), .fail(.offline), ScriptedAssistantTransport.text("记好了，在咖啡铺。")],
                                                     said: said)
        #expect(turn.say == nil, "那一句不该印在卡的上面：\(turn.say?.text ?? "")")
        #expect(turn.lineTexts == [KeeperConversationCopy.doneThen([title], .offline, "zh-Hans")])
        #expect(turn.blockNames == ["draft", "line", "picks"], "「再试一次」应排在那一句底下")
        #expect(turn.hasRetry)
        await w.conversation.retry(said, router: w.router, context: w.context)
        await w.settle()
        #expect(turn.lineTexts.isEmpty, "续上之后那一句应收掉")
        #expect(turn.say?.text == "记好了，在咖啡铺。")
        #expect(turn.hasRetry == false)
        #expect(turn.blockNames == ["draft"])
    }

    /// 卡纸（回来半截）：「「X」已经办好了；之后出票口卡纸了，剩下的没答完。」排在卡后面，不给「再试一次」。
    @Test func aDoneCardThenAPaperJamPutsTheLineAfterTheCard() async throws {
        let (_, turn, title) = try await payThenFail([Self.latte("zh-Hans"), Self.cut])
        #expect(turn.say == nil, "那一句不该印在卡的上面：\(turn.say?.text ?? "")")
        #expect(turn.lineTexts == [KeeperConversationCopy.doneThen([title], .paperJam, "zh-Hans")])
        #expect(turn.blockNames == ["draft", "line"])
        #expect(turn.hasRetry == false)
    }

    /// 没有先办成一张卡：这几种照旧是这一轮的那句话（`turn.say`），卡后面没有那一行；连不上照旧带「再试一次」（核现状，改前改后都绿）。
    @Test func withNothingDoneTheseStayTheTurnsLine() async throws {
        let cases: [(ScriptedAssistantTransport.Step, String, Bool)] = [
            (.fail(.quotaExceeded(retryAfter: 3_600)), KeeperConversationCopy.quotaUsedUp("zh-Hans"), false),
            (.fail(.subscriptionRejected), KeeperConversationCopy.subscriptionRejected("zh-Hans"), false),
            (.fail(.offline), AssistantConsentCopy.offline("zh-Hans"), true),
            (Self.cut, KeeperCopy.paperJam("zh-Hans"), false),
        ]
        for (step, want, retry) in cases {
            let w = try F5World(consent: .granted, steps: [step], cloud: F5SpyModel(route: .outOfScope))
            w.conversation.entitledReader = { true }
            let turn = await w.say("帮我看看这个")
            if turn.say?.text != want { Issue.record("没办成的那一句 → \(turn.say?.text ?? "nil")，应为 \(want)") }
            if !turn.lineTexts.isEmpty { Issue.record("没办成：卡后面不该有那一行 \(turn.lineTexts)") }
            if turn.hasRetry != retry { Issue.record("\(want)：「再试一次」应为 \(retry)") }
        }
    }

    // MARK: - ② 回执卡那一行的标题照稿图

    /// 草稿卡付款之后收成的那一行（稿图 74）：中文「Pret £4.60 → 咖啡铺」，英文「Pret £4.60 → Coffee」（英文本来就是；中文原来印「→ 咖啡」）。
    @Test(arguments: ["zh-Hans", "en"])
    func thePaidStubTitleFollowsMockup74(_ lang: String) async throws {
        let (_, _, title) = try await payThenFail([Self.latte(lang), ScriptedAssistantTransport.text(lang == "en" ? "Logged." : "记好了。")],
                                                  lang: lang, said: lang == "en" ? "log the Pret latte 4.6 this morning" : "早上那杯拿铁 4.6 帮我记上")
        #expect(title == (lang == "en" ? "Pret £4.60 → Coffee" : "Pret £4.60 → 咖啡铺"))
    }

    /// 草稿卡没付（按了「算了」）收成的那一行用同一个写法：中文「→ 咖啡铺」、英文「→ Coffee」。
    @Test(arguments: ["zh-Hans", "en"])
    func aDeclinedDraftStubTitleFollowsTheSameRule(_ lang: String) async throws {
        let w = try F5World(lang: lang, consent: .granted,
                            steps: [Self.latte(lang), ScriptedAssistantTransport.text(lang == "en" ? "OK, not logged." : "好，不记了。")],
                            cloud: F5SpyModel(route: .outOfScope))
        w.conversation.entitledReader = { true }
        let turn = await w.submitOnly(lang == "en" ? "log the Pret latte 4.6 this morning" : "早上那杯拿铁 4.6 帮我记上")
        let card = try #require(turn.draftCard)
        w.actions.decline(card.previewID)
        await w.settle()
        #expect(card.outcome?.title == (lang == "en" ? "Pret £4.60 → Coffee" : "Pret £4.60 → 咖啡铺"))
    }

    /// 92 那种确认小票（改店的额度）：标题英文「Coffee limit · £120 → £150」（原来「Coffee shop limit · …」）；中文照旧「咖啡铺额度 · £120 → £150」。
    @Test(arguments: ["zh-Hans", "en"])
    func theLimitCardTitleFollowsMockup92(_ lang: String) async throws {
        let w = try AIC1World(lang: lang)
        let shop = try #require(ShopNaming.resolve("Coffee", context: w.context))
        let home = StreetSettings.homeCurrency
        let old = try #require(shop.monthlyLimit, "前提：夹具里咖啡铺有额度")
        let m = { (v: Double) in STMoney.compact(v, home) }
        let (task, turn) = await w.start(ProposeBudgetTool(), ["scope": "shop_limit", "shop": .string(lang == "en" ? "Coffee" : "咖啡"),
                                                              "amount": .number(old + 30)], said: "")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.title == (lang == "en" ? "Coffee limit · \(m(old)) → \(m(old + 30))" : "咖啡铺额度 · \(m(old)) → \(m(old + 30))"))
        _ = w.previews.decline(card.previewID)
        _ = await task.value
    }
}
