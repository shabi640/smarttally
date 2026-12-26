//
//  W18FollowUpTests.swift
//  financeTests · v7 AI 接口批 · 第五批 W18 跟进（总控 11-15 定的三件）
//
//  ① 别的轮次的重提怎么顶（防「旧卡新卡都摆着、用户两张都按、记重了」）：
//     a 线上只有一张还摆着的草稿 ⇒ 照改前顶掉它（R1-13 原样，单张改口的所有情形都回到改前）；
//     b 线上摆着几张 ⇒ 同一个商户的顶掉（日子、币种、金额、哪种账都可以变）；有一边没写商户的认不出 ⇒ 也顶掉；
//       只有两边都写了商户、商户不一样的才留着；
//     c 同一句话里后面一步的重提照旧用整张「同一笔」的表；掌柜引擎那条路、确认小票那一支不变。
//  ② 联网关掉那一句英文照张数说（两张以上用复数）。
//  ③ `propose_bill` 的 add 带进账来源（只设固定进账，聊天里摆确认小票）归到「和卡一起摆」那一类。
//  ⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W18FollowUpTests {

    private static func receipt(_ id: String, amount: Double, merchant: String? = nil, shop: String? = "吃饭",
                                extra: [String: AssistantJSON] = [:]) -> (id: String, name: String, input: AssistantJSON) {
        var input: [String: AssistantJSON] = ["amount": .number(amount)]
        if let shop { input["shop"] = .string(shop) }
        if let merchant { input["merchant"] = .string(merchant) }
        for (k, v) in extra { input[k] = v }
        return (id: id, name: "propose_receipt", input: .object(input))
    }

    private func world(_ steps: [ScriptedAssistantTransport.Step]) throws -> F5World {
        let w = try F5World(consent: .granted, steps: steps, cloud: F5SpyModel(route: .outOfScope))
        w.conversation.entitledReader = { true }
        return w
    }

    private func drafts(_ turn: KeeperChatTurn) -> [KeeperDraftCardModel] {
        turn.blocks.compactMap { if case .draft(let card) = $0 { return card } else { return nil } }
    }

    /// 第一句摆一张（或几张）草稿、模型说一句；第二句模型重提一张。回 (第一句的卡, 第二句的卡)。
    private func twoSentences(first: [(id: String, name: String, input: AssistantJSON)],
                              second: (id: String, name: String, input: AssistantJSON)) async throws -> ([KeeperDraftCardModel], KeeperDraftCardModel?, F5World) {
        let w = try world([
            ScriptedAssistantTransport.toolUse(first),
            ScriptedAssistantTransport.text("摆好了。"),
            ScriptedAssistantTransport.toolUse([second]),
            ScriptedAssistantTransport.text("改好了。"),
        ])
        let one = await w.submitOnly("第一句")
        let old = drafts(one)
        let two = await w.submitOnly("第二句")
        return (old, drafts(two).first, w)
    }

    private func cleanup(_ w: F5World) async {
        w.services.previews.yieldWaiting()
        await w18Settle(w)
    }

    // MARK: - a 线上只有一张：照改前顶掉

    @Test func singleCardChangedDateIsRetired() async throws {
        let (old, new, w) = try await twoSentences(first: [Self.receipt("d1", amount: 15, merchant: "面馆")],
                                                   second: Self.receipt("d2", amount: 15, merchant: "面馆", extra: ["date": "2026-11-23"]))
        #expect(new != nil)
        #expect(old.first?.state == .declined, "「那张是昨天的」：只有一张时照改前顶掉")
        await cleanup(w)
    }

    @Test func singleCardChangedCurrencyIsRetired() async throws {
        let (old, _, w) = try await twoSentences(first: [Self.receipt("d1", amount: 15, merchant: "面馆")],
                                                 second: Self.receipt("d2", amount: 15, merchant: "面馆", extra: ["currency": "EUR"]))
        #expect(old.first?.state == .declined, "「是欧元」：只有一张时照改前顶掉")
        await cleanup(w)
    }

    @Test func singleCardSpendToIncomeIsRetired() async throws {
        let (old, _, w) = try await twoSentences(first: [Self.receipt("d1", amount: 3200, merchant: "公司")],
                                                 second: Self.receipt("d2", amount: 3200, merchant: "公司", shop: nil,
                                                                      extra: ["entry": "income", "income_source": "salary"]))
        #expect(old.first?.state == .declined, "开销改成进账：只有一张时照改前顶掉")
        await cleanup(w)
    }

    @Test func singleCardWithoutMerchantIsRetired() async throws {
        let (old, _, w) = try await twoSentences(first: [Self.receipt("d1", amount: 15)],
                                                 second: Self.receipt("d2", amount: 15, merchant: "面馆"))
        #expect(old.first?.state == .declined, "旧卡没写商户：只有一张时照改前顶掉")
        await cleanup(w)
    }

    @Test func singleCardDifferentMerchantIsRetiredAsBefore() async throws {
        let (old, _, w) = try await twoSentences(first: [Self.receipt("d1", amount: 15, merchant: "面馆")],
                                                 second: Self.receipt("d2", amount: 3.5, merchant: "咖啡馆", shop: "咖啡"))
        #expect(old.first?.state == .declined, "只有一张时：哪怕商户不同也照改前顶掉")
        await cleanup(w)
    }

    // MARK: - b 线上摆着几张：只收同商户 / 认不出的

    @Test func severalCardsOnlyTheSameMerchantIsRetiredEvenWithANewDate() async throws {
        let (old, _, w) = try await twoSentences(first: [Self.receipt("d1", amount: 15, merchant: "面馆"),
                                                         Self.receipt("d2", amount: 3.5, merchant: "咖啡馆", shop: "咖啡")],
                                                 second: Self.receipt("d3", amount: 4, merchant: "咖啡馆", shop: "咖啡",
                                                                      extra: ["date": "2026-11-23", "currency": "EUR"]))
        try #require(old.count == 2)
        #expect(old[1].state == .declined, "同一个商户：日子、币种变了也顶掉")
        #expect(old[0].state == .pending, "另一个商户（两边都写了）留着")
        await cleanup(w)
    }

    @Test func severalCardsTheOneWithoutMerchantIsRetired() async throws {
        let (old, _, w) = try await twoSentences(first: [Self.receipt("d1", amount: 15, merchant: "面馆"),
                                                         Self.receipt("d2", amount: 3.5, shop: "咖啡")],
                                                 second: Self.receipt("d3", amount: 4, merchant: "咖啡馆", shop: "咖啡"))
        try #require(old.count == 2)
        #expect(old[1].state == .declined, "旧卡没写商户：认不出 ⇒ 顶掉")
        #expect(old[0].state == .pending, "两边都写了、商户不同：留着")
        await cleanup(w)
    }

    @Test func severalCardsANewCardWithoutMerchantRetiresAll() async throws {
        let (old, _, w) = try await twoSentences(first: [Self.receipt("d1", amount: 15, merchant: "面馆"),
                                                         Self.receipt("d2", amount: 3.5, merchant: "咖啡馆", shop: "咖啡")],
                                                 second: Self.receipt("d3", amount: 4, shop: "咖啡"))
        try #require(old.count == 2)
        #expect(old.allSatisfy { $0.state == .declined }, "新卡没写商户：认不出 ⇒ 线上那几张都顶掉")
        await cleanup(w)
    }

    // MARK: - ② 联网关掉那一句：英文照张数

    @Test func withdrawnLineCountsTheCards() {
        #expect(KeeperConversationCopy.withdrawn(hasPendingCard: true, "en")
                == "Online access is off, so I stopped here and sent nothing more. The card below still works.")
        #expect(KeeperConversationCopy.withdrawn(pendingCards: 1, "en")
                == "Online access is off, so I stopped here and sent nothing more. The card below still works.")
        #expect(KeeperConversationCopy.withdrawn(pendingCards: 2, "en")
                == "Online access is off, so I stopped here and sent nothing more. The cards below still work.")
        #expect(KeeperConversationCopy.withdrawn(pendingCards: 2, "zh-Hans")
                == KeeperConversationCopy.withdrawn(hasPendingCard: true, "zh-Hans"), "中文不用改")
        #expect(KeeperConversationCopy.withdrawn(pendingCards: 0, "en") == KeeperConversationCopy.withdrawn(hasPendingCard: false, "en"))
    }

    @Test func withdrawingWithTwoCardsSaysCardsInEnglish() async throws {
        let w = try F5World(lang: "en", consent: .granted, steps: [
            ScriptedAssistantTransport.toolUse([Self.receipt("a", amount: 4.6, merchant: "Latte", shop: "Coffee"),
                                                Self.receipt("b", amount: 15, merchant: "Lunch", shop: "Food")]),
            ScriptedAssistantTransport.text("should not be sent"),
        ], cloud: F5SpyModel(route: .outOfScope))
        w.conversation.entitledReader = { true }
        let turn = await w.submitOnly("Latte 4.6, lunch 15")
        try #require(drafts(turn).count == 2)
        w.consent.value = .declined
        w.conversation.consentChanged()
        await w18Settle(w)
        #expect(turn.say?.text == KeeperConversationCopy.withdrawn(pendingCards: 2, "en"))
    }

    // MARK: - ③ 只设固定进账的确认小票和草稿卡一起摆

    @Test func fixedIncomeSlipIsPresentedAlongsideCards() {
        let add: AssistantJSON = ["action": "add", "income_source": "salary", "name": "公司", "amount": 3200, "day": 20]
        #expect(AssistantToolLoop.presentsAlongsideCards(.proposeBill, input: add))
        #expect(!AssistantToolLoop.presentsAlongsideCards(.proposeBill, input: ["action": "add", "name": "健身房", "amount": 35, "day": 5]),
                "加支出账单（带去页面）照旧排在卡后面")
        #expect(!AssistantToolLoop.presentsAlongsideCards(.proposeBill, input: ["action": "pay", "bill": "健身房"]))
        #expect(AssistantToolLoop.presentsAlongsideCards(.proposeReceipt, input: .object([:])))
        #expect(!AssistantToolLoop.presentsAlongsideCards(.showPage, input: .object([:])))
    }

    @Test func aDraftAndAFixedIncomeSlipShowTogether() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([
                Self.receipt("a", amount: 4.6, merchant: "拿铁", shop: "咖啡"),
                (id: "b", name: "propose_bill", input: ["action": "add", "income_source": "salary", "name": "W18 公司",
                                                        "amount": 3200, "day": 28]),
            ]),
            ScriptedAssistantTransport.text("拿铁记了，固定进账也设好了。"),
        ])
        let turn = await w.submitOnly("拿铁 4.6，我每月 28 号发工资 3200")
        let draft = try #require(turn.draftCard, "草稿卡摆出来了")
        let slip = try #require(turn.confirmCard, "只设固定进账的确认小票要和草稿卡一起摆出来")
        w.actions.approve(slip.previewID)
        #expect(w.transport.requests.count == 1, "还有一张没按：结果不回")
        w.actions.approve(draft.previewID)
        await w18Settle(w)
        #expect(draft.state == .applied)
        #expect(slip.state == .applied)
        #expect(turn.say?.text == "拿铁记了，固定进账也设好了。")
        let ids = w7ToolResults(w.transport.requests.last?.messages.last).compactMap { $0["tool_use_id"]?.stringValue }
        #expect(ids == ["a", "b"])
    }
}
