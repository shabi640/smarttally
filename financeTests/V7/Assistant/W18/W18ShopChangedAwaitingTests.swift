//
//  W18ShopChangedAwaitingTests.swift
//  financeTests · v7 AI 接口批 · 第五批 W18 跟进二（总控 11-15 晚）：模型给的店被 App 换掉、卡还摆着没按时，结果里也带上店
//
//  现象（评测那边真模型上测的）：卡按了之后结果里有最后落的店（`receipt.shop`）和 `shop_changed: true`，模型照结果说；
//  卡还摆着、到点回 `awaiting_user` 时结果里只有 `preview_id` / `status`，模型照它自己给的店说（4 遍 4 遍错），卡上印的却是换过的那家。
//  改法：`awaiting_user` 时卡上的店与模型给的 `shop` 不一样 ⇒ 多 `shop`（卡上现在那家，显示名，同 `receipt.shop` 的写法）+ `shop_changed: true`；
//  一样 / 没给 `shop` ⇒ 不带、与原来逐字相同。几张卡一起等（工具循环 `waitAll`）时同样。
//  另核出的一处（同一个根）：工具循环里一起等的卡，按了之后的结果也没有 `shop_changed`（占位那一次还没有 `receipt`、合并真结果时没再判）—— 一并钉住。
//  「星巴克」的规则 → 咖啡铺（夹具）。⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W18ShopChangedAwaitingTests {

    /// 不经工具循环：摆草稿卡，不按、让路（同 4 分钟到点），回工具结果。
    private func awaitDraft(_ w: AIC1World, _ input: AssistantJSON, said: String) async throws -> AssistantJSON {
        let turn = w.chat.begin(said: said, at: w.clock.now, scrollsIntoView: false)
        let ctx = w.ctx(said, turn: turn)
        let task = Task { @MainActor in await AIW3.registry().call(name: "propose_receipt", input: input, ctx: ctx) }
        for _ in 0..<500 where turn.blocks.isEmpty { await Task.yield() }
        _ = try #require(AIC1World.draftCard(turn), "没摆草稿卡：\(said)")
        for _ in 0..<50 { await Task.yield() }
        w.previews.yieldWaiting()
        let result = await task.value
        guard case .ok(let value) = result else { Issue.record("工具失败"); return [:] }
        return value
    }

    @Test func awaitingResultCarriesTheCardsShopWhenItDiffers() async throws {
        let w = try AIC1World()
        let coffee = try #require(ShopNaming.resolve("Coffee", context: w.context))
        let value = try await awaitDraft(w, ["amount": 32, "merchant": "星巴克", "shop": "Food"], said: "星巴克 32")
        #expect(value["status"]?.stringValue == "awaiting_user")
        #expect(value["shop"]?.stringValue == ShopNaming.displayName(coffee, lang: "zh-Hans"), "卡上现在是咖啡铺：结果里要带上")
        #expect(value["shop_changed"]?.boolValue == true)
    }

    @Test func awaitingResultIsUnchangedWhenTheShopStays() async throws {
        let w = try AIC1World()
        let value = try await awaitDraft(w, ["amount": 32, "merchant": "星巴克", "shop": "Coffee"], said: "星巴克 32")
        #expect(value.objectValue.map { Set($0.keys) } == ["preview_id", "status"], "店没换：结果与原来逐字相同")
    }

    @Test func awaitingResultIsUnchangedWithoutAGivenShop() async throws {
        let w = try AIC1World()
        let value = try await awaitDraft(w, ["amount": 32, "merchant": "星巴克"], said: "星巴克 32")
        #expect(value.objectValue.map { Set($0.keys) } == ["preview_id", "status"], "模型没给 shop：不带")
    }

    // MARK: - 工具循环里几张一起等

    private func world(_ steps: [ScriptedAssistantTransport.Step]) throws -> F5World {
        let w = try F5World(consent: .granted, steps: steps, cloud: F5SpyModel(route: .outOfScope))
        w.conversation.entitledReader = { true }
        return w
    }

    private func sent(_ w: F5World) -> [String: AssistantJSON] {
        var out: [String: AssistantJSON] = [:]
        for block in w7ToolResults(w.transport.requests.last?.messages.last) {
            guard let id = block["tool_use_id"]?.stringValue,
                  let body = try? AssistantJSON.parse(block["content"]?.stringValue ?? "") else { continue }
            out[id] = body
        }
        return out
    }

    @Test func inTheLoopTwoCardsTimingOutEachSayTheirShop() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([(id: "a", name: "propose_receipt", input: ["amount": 32, "merchant": "星巴克", "shop": "Food"]),
                                                (id: "b", name: "propose_receipt", input: ["amount": 15, "merchant": "面馆", "shop": "吃饭"])]),
            ScriptedAssistantTransport.text("两张都摆着。"),
        ])
        let turn = await w.submitOnly("星巴克 32，面馆 15")
        try #require(turn.blocks.filter { if case .draft = $0 { return true }; return false }.count == 2)
        w.services.previews.yieldWaiting()                       // 同 4 分钟到点：两张一起回 awaiting_user
        await w18Settle(w)
        let results = sent(w)
        let coffee = try #require(ShopNaming.resolve("Coffee", context: w.context))
        #expect(results["a"]?["status"]?.stringValue == "awaiting_user")
        #expect(results["a"]?["shop"]?.stringValue == ShopNaming.displayName(coffee, lang: "zh-Hans"))
        #expect(results["a"]?["shop_changed"]?.boolValue == true)
        #expect(results["b"]?.objectValue.map { Set($0.keys) } == ["preview_id", "status"], "店没换的那张：逐字照旧")
    }

    @Test func inTheLoopAnAppliedCardStillSaysShopChanged() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([(id: "a", name: "propose_receipt", input: ["amount": 32, "merchant": "星巴克", "shop": "Food"])]),
            ScriptedAssistantTransport.text("记好了。"),
        ])
        let turn = await w.submitOnly("星巴克 32")
        let card = try #require(turn.draftCard)
        w.actions.approve(card.previewID)
        await w18Settle(w)
        #expect(sent(w)["a"]?["status"]?.stringValue == "applied")
        #expect(sent(w)["a"]?["shop_changed"]?.boolValue == true, "工具循环里按了之后的结果也要有 shop_changed")
    }
}
