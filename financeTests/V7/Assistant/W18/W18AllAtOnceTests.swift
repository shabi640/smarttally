//
//  W18AllAtOnceTests.swift
//  financeTests · v7 AI 接口批 · 第五批 W18：一句话提了几张草稿，一次全摆出来（RULINGS H5-112）+ 下一句改口只顶掉同一笔（H5-109 第三样）
//
//  改前（W7-NOTES 第 14 节）：模型一步里提的几张 `propose_*` 一张一张出 —— 前一张按了 / 到点 / 让路了，后一张才摆出来。
//  改后：同一步里要用户按的卡（草稿卡、确认小票）一次全摆出来，照模型提的先后从上到下；用户各按各的、先后随意；
//  几张都有了结果（或到点）再把结果按原顺序一起回给模型，掌柜那句话在这之后。
//  下一句改口模型重提一张：只收起线上「同一笔」（`KeeperConversation.sameEntry`）那一张，别的照样摆着。
//  带去页面办的（去处条 / 页面预填）照现状：排在摆着的卡后面的，等卡了结了再跳。
//  夹具：F5 的 `F5World`（脚本化假传输 + 规则模型替身）；⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W18AllAtOnceTests {

    private static func receipt(_ id: String, amount: Double, merchant: String? = nil, shop: String) -> (id: String, name: String, input: AssistantJSON) {
        var input: [String: AssistantJSON] = ["amount": .number(amount), "shop": .string(shop)]
        if let merchant { input["merchant"] = .string(merchant) }
        return (id: id, name: "propose_receipt", input: .object(input))
    }

    private static func budget(_ id: String, amount: Double) -> (id: String, name: String, input: AssistantJSON) {
        (id: id, name: "propose_budget", input: ["scope": "shop_limit", "shop": "咖啡", "amount": .number(amount)])
    }

    private func world(_ steps: [ScriptedAssistantTransport.Step]) throws -> F5World {
        let w = try F5World(consent: .granted, steps: steps, cloud: F5SpyModel(route: .outOfScope))
        w.conversation.entitledReader = { true }
        return w
    }

    private func drafts(_ turn: KeeperChatTurn) -> [KeeperDraftCardModel] {
        turn.blocks.compactMap { if case .draft(let card) = $0 { return card } else { return nil } }
    }

    private func rows(_ w: F5World) -> [Transaction] { (try? w.context.fetch(FetchDescriptor<Transaction>())) ?? [] }

    /// 最后一次请求里回给模型的那几条 `tool_result`：(tool_use_id, 解析后的内容)。
    private func sentResults(_ w: F5World) -> [(id: String, body: AssistantJSON)] {
        w7ToolResults(w.transport.requests.last?.messages.last).compactMap { block in
            guard let id = block["tool_use_id"]?.stringValue else { return nil }
            let body = (try? AssistantJSON.parse(block["content"]?.stringValue ?? "")) ?? .null
            return (id, body)
        }
    }

    // MARK: - 一次全摆出来

    /// ① 一步两张：说完就两张都在线上（不用先按第一张、不用到点），一次请求都没多发；结果还没回给模型。
    @Test func twoDraftsFromOneStepShowAtOnce() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 15, shop: "吃饭"), Self.receipt("d2", amount: 3.5, shop: "咖啡")]),
            ScriptedAssistantTransport.text("两张都摆好了。"),
        ])
        let turn = await w.submitOnly("午饭 15，咖啡 3.5")
        let cards = drafts(turn)
        #expect(cards.count == 2, "同一步的第二张要和第一张一起摆出来（改前要等第一张了结）")
        #expect(cards.map(\.draft.amount) == [15, 3.5], "照模型提的先后从上到下")
        #expect(cards.allSatisfy { $0.state == .pending })
        #expect(w.transport.requests.count == 1, "卡都还没按：不该把结果先回给模型")
        #expect(turn.say == nil, "掌柜那句话在几张都有了结果之后")
        w.services.previews.yieldWaiting()
        await w18Settle(w)
    }

    /// ② 先按第二张、再按第一张：按了第二张时第一张照样摆着、结果不回；两张都按了才一起回（原顺序 d1、d2），掌柜那句话在这之后。
    @Test func pressingTheSecondThenTheFirstSendsBothResultsTogether() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 15, shop: "吃饭"), Self.receipt("d2", amount: 3.5, shop: "咖啡")]),
            ScriptedAssistantTransport.text("两张都记好了。"),
        ])
        let before = Set(rows(w).map(\.id))
        let turn = await w.submitOnly("午饭 15，咖啡 3.5")
        let cards = drafts(turn)
        try #require(cards.count == 2, "前提：两张一起摆出来了")
        w.actions.approve(cards[1].previewID)
        await w7Wait { w.transport.requests.count > 1 }
        #expect(cards[1].state == .applied)
        #expect(cards[0].state == .pending, "按了第二张，第一张照样摆着能按")
        #expect(w.transport.requests.count == 1, "还有一张没了结：结果不该先回")
        w.actions.approve(cards[0].previewID)
        await w18Settle(w)
        #expect(cards[0].state == .applied)
        #expect(w.transport.requests.count == 2)
        let results = sentResults(w)
        #expect(results.map(\.id) == ["d1", "d2"], "结果照模型提的原顺序一起回")
        #expect(results.map { $0.body["status"]?.stringValue } == ["applied", "applied"])
        #expect(results.allSatisfy { $0.body["receipt"] != nil }, "真结果（写下的那张）换掉了占位")
        #expect(turn.say?.text == "两张都记好了。")
        #expect(rows(w).filter { !before.contains($0.id) }.count == 2)
    }

    /// ③ 按了一张、另一张到点（4 分钟）：到点那一张回 `awaiting_user`、卡留着；结果一起回，掌柜接着说。之后再按那张照常记上（进下一次的事件）。
    @Test func oneTappedTheOtherTimesOut() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 15, shop: "吃饭"), Self.receipt("d2", amount: 3.5, shop: "咖啡")]),
            ScriptedAssistantTransport.text("午饭记了，咖啡那张摆着。"),
        ])
        let turn = await w.submitOnly("午饭 15，咖啡 3.5")
        let cards = drafts(turn)
        try #require(cards.count == 2)
        w.actions.approve(cards[0].previewID)
        #expect(w.transport.requests.count == 1)
        w.clock.advance(AssistantLimits.previewNudgeAfter)
        w.services.previews.expireDue(now: w.clock.now)
        await w18Settle(w)
        let results = sentResults(w)
        #expect(results.map(\.id) == ["d1", "d2"])
        #expect(results.map { $0.body["status"]?.stringValue } == ["applied", "awaiting_user"])
        #expect(cards[1].state == .pending, "到点的那张留着，照样能按")
        #expect(turn.say?.text == "午饭记了，咖啡那张摆着。")
        w.actions.approve(cards[1].previewID)
        #expect(cards[1].state == .applied)
    }

    /// ④ 一步三张：三张一起摆出来，先后随意按，三张都按了才回。
    @Test func threeDraftsInOneStep() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 15, shop: "吃饭"), Self.receipt("d2", amount: 3.5, shop: "咖啡"),
                                                Self.receipt("d3", amount: 2.4, merchant: "公交", shop: "出行")]),
            ScriptedAssistantTransport.text("三张都记好了。"),
        ])
        let turn = await w.submitOnly("午饭 15，咖啡 3.5，公交 2.4")
        let cards = drafts(turn)
        #expect(cards.count == 3, "三张要一起摆出来")
        try #require(cards.count == 3)
        w.actions.approve(cards[2].previewID)
        w.actions.approve(cards[0].previewID)
        #expect(w.transport.requests.count == 1)
        w.actions.approve(cards[1].previewID)
        await w18Settle(w)
        #expect(sentResults(w).map(\.id) == ["d1", "d2", "d3"])
        #expect(sentResults(w).map { $0.body["status"]?.stringValue } == ["applied", "applied", "applied"])
        #expect(turn.say?.text == "三张都记好了。")
    }

    /// ⑤ 草稿卡与确认小票混着（一句话「拿铁 4.6，咖啡额度改成 150」）：两张一起摆；先按小票「好」、再按草稿「算了」。
    @Test func aDraftAndAConfirmSlipTogether() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("a", amount: 4.6, merchant: "Pret", shop: "咖啡"), Self.budget("b", amount: 150)]),
            ScriptedAssistantTransport.text("额度改好了，拿铁没记。"),
        ])
        let turn = await w.submitOnly("拿铁 4.6，咖啡额度改成 150")
        let draft = try #require(turn.draftCard, "草稿卡摆出来了")
        let slip = try #require(turn.confirmCard, "确认小票要和草稿卡一起摆出来")
        #expect(turn.blocks.firstIndex { if case .draft = $0 { return true }; return false }
                ?? 9 < turn.blocks.firstIndex { if case .confirm = $0 { return true }; return false } ?? 0,
                "照模型提的先后：草稿在上、小票在下")
        w.actions.approve(slip.previewID)
        #expect(w.transport.requests.count == 1)
        w.actions.decline(draft.previewID)
        await w18Settle(w)
        #expect(sentResults(w).map(\.id) == ["a", "b"])
        #expect(sentResults(w).map { $0.body["status"]?.stringValue } == ["declined", "applied"])
        #expect(turn.say?.text == "额度改好了，拿铁没记。")
    }

    /// ⑥ 一步两张、其中一张当场被工具拒了（金额 0）：能摆的摆、拒的照旧回拒（`is_error`），顺序不乱。
    @Test func oneRejectedOneShown() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("bad", amount: 0, shop: "吃饭"), Self.receipt("ok", amount: 3.5, shop: "咖啡")]),
            ScriptedAssistantTransport.text("咖啡那张摆好了。"),
        ])
        let turn = await w.submitOnly("午饭 0，咖啡 3.5")
        #expect(drafts(turn).count == 1, "拒了的那张不摆，另一张照样摆出来")
        let card = try #require(drafts(turn).first)
        w.actions.approve(card.previewID)
        await w18Settle(w)
        let blocks = w7ToolResults(w.transport.requests.last?.messages.last)
        #expect(blocks.map { $0["tool_use_id"]?.stringValue } == ["bad", "ok"])
        #expect(blocks.map { $0["is_error"]?.boolValue ?? false } == [true, false])
        #expect(sentResults(w).last?.body["status"]?.stringValue == "applied")
    }

    /// ⑦ 卡后面跟着一个带去页面办的（加固定账单）：照现状 —— 卡摆着时不跳页、不留去处条；卡了结了才跳。
    @Test func aPageHandoffAfterACardStillWaitsForTheCard() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("a", amount: 4.6, merchant: "Pret", shop: "咖啡"),
                                                (id: "b", name: "propose_bill", input: ["action": "add", "name": "健身房", "amount": 35, "day": 5])]),
            ScriptedAssistantTransport.text("拿铁记了，账单那页带你去了。"),
        ])
        let turn = await w.submitOnly("拿铁 4.6，再加个每月 5 号健身房 35")
        let card = try #require(turn.draftCard)
        let hasStrip = { turn.blocks.contains { if case .gostrip = $0 { return true }; return false } }
        #expect(!hasStrip(), "卡还摆着：去处条（跳页）照现状排在卡了结之后")
        w.actions.approve(card.previewID)
        await w18Settle(w)
        #expect(hasStrip(), "卡了结了，接着跳页、留去处条")
    }

    // MARK: - 下一句改口：只顶掉同一笔

    /// ⑧ 「午饭 15（面馆），咖啡 3.5（Pret）」两张都摆着；下一句「Pret 改成 4」模型重提 Pret ⇒ 只收起 Pret 那张，面馆那张照样摆着能按。
    @Test func aCorrectionInTheNextSentenceOnlyRetiresTheSameEntry() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 15, merchant: "面馆", shop: "吃饭"),
                                                Self.receipt("d2", amount: 3.5, merchant: "Pret", shop: "咖啡")]),
            ScriptedAssistantTransport.text("两张都摆好了。"),
            ScriptedAssistantTransport.toolUse([Self.receipt("d3", amount: 4, merchant: "Pret", shop: "咖啡")]),
            ScriptedAssistantTransport.text("Pret 改成 £4 了。"),
        ])
        let one = await w.submitOnly("面馆 15，Pret 3.5")
        let first = drafts(one)
        try #require(first.count == 2)
        let two = await w.submitOnly("Pret 改成 4")
        let new = try #require(drafts(two).first)
        #expect(first[1].state == .declined, "同一笔（Pret）的旧卡收起")
        #expect(first[1].outcome?.sub == KeeperConversationCopy.retiredReplaced("zh-Hans"))
        #expect(first[0].state == .pending, "另一笔（面馆）不该被顶掉")
        #expect(new.state == .pending)
        w.actions.approve(first[0].previewID)
        #expect(first[0].state == .applied, "面馆那张照样能按")
        w.services.previews.yieldWaiting()
        await w18Settle(w)
    }

    /// ⑨ 下一句提的是另一笔（不同商户）、线上只有上一句那一张：W18 跟进（总控 11-15）起照改前顶掉（单张改口的所有情形回到 R1-13）。
    /// W18 第一版这一条钉的是「留着」，跟进时照新规矩改了期望。
    @Test func aDifferentEntryInTheNextSentenceRetiresTheSingleOldCard() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 15, merchant: "面馆", shop: "吃饭")]),
            ScriptedAssistantTransport.text("摆好了。"),
            ScriptedAssistantTransport.toolUse([Self.receipt("d2", amount: 3.5, merchant: "Pret", shop: "咖啡")]),
            ScriptedAssistantTransport.text("这张也摆好了。"),
        ])
        let one = await w.submitOnly("面馆 15")
        let old = try #require(drafts(one).first)
        _ = await w.submitOnly("Pret 3.5")
        #expect(old.state == .declined, "线上只有一张：照改前顶掉")
        w.services.previews.yieldWaiting()
        await w18Settle(w)
    }
}

/// 等会话办完，但不会无限等（红的那一趟：改之前第二张卡要等第一张了结才摆，`waitUntilIdle` 会一直停在没人按的卡上、整趟测试挂住 ——
/// 第一趟红就挂在这里，被我手动停了）。先等 2 秒；还没办完 ⇒ 每 10 毫秒让一次路（`yieldWaiting`，同 4 分钟到点），最多再等 5 秒。
@MainActor
func w18Settle(_ w: F5World) async {
    final class Flag { var done = false }
    let flag = Flag()
    Task { @MainActor in
        await w.settle()
        flag.done = true
    }
    await w7Wait(seconds: 2) { flag.done }
    let deadline = Date().addingTimeInterval(5)
    while !flag.done && Date() < deadline {
        w.services.previews.yieldWaiting()
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
}

