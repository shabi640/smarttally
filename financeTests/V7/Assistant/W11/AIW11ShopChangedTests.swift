//
//  AIW11ShopChangedTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W11 追加（总控 11-15）：模型给的店被 App 换掉时，结果里明说
//
//  现象（评测那边真模型上看到的类型）：用户原话没点店名，`propose_receipt` 带了 `shop`，App 照商户规则 / 上次去的店落到了另一家
//  （选店规矩是 W3 · T1 定的，这里不动）；草稿卡上是 App 落的那家，模型回话却照它自己给的店说。
//  改法：结果里 `receipt.shop` 本来就是最后落的那家（这一条先核实）；和模型给的 `shop` 不一样时多一格 `shop_changed: true`（一样时不给）。
//  先红后绿：改之前没有 `shop_changed` ⇒ 第一条红；`receipt.shop` 那一句改前就该绿（核实）。只用改之前就有的接口。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW11ShopChangedTests {

    /// 走生产的工具数组拼成的注册表摆草稿卡、按「付款」，回工具结果。
    private func payDraft(_ w: AIC1World, _ input: AssistantJSON, said: String) async throws -> AssistantJSON {
        let turn = w.chat.begin(said: said, at: w.clock.now, scrollsIntoView: false)
        let ctx = w.ctx(said, turn: turn)
        let task = Task { @MainActor in await AIW3.registry().call(name: "propose_receipt", input: input, ctx: ctx) }
        for _ in 0..<500 where turn.blocks.isEmpty { await Task.yield() }
        let card = try #require(AIC1World.draftCard(turn), "没摆草稿卡：\(said)")
        _ = w.previews.approve(card.previewID)
        let result = await task.value
        guard case .ok(let value) = result else { Issue.record("工具失败：\(String(describing: result.error))"); return [:] }
        return value
    }

    /// 「星巴克」的规则 → 咖啡铺（夹具）。用户只说「星巴克 32」，模型给 `shop: Food` ⇒ 落咖啡铺；结果里 receipt.shop 是咖啡铺、shop_changed 为真。
    @Test func whenTheAppPicksAnotherShopTheResultSaysSo() async throws {
        let w = try AIC1World()
        let coffee = try #require(ShopNaming.resolve("Coffee", context: w.context))
        let value = try await payDraft(w, ["amount": 32, "merchant": "星巴克", "shop": "Food"], said: "星巴克 32")
        #expect(value["status"]?.stringValue == "applied")
        #expect(value["receipt"]?["shop"]?.stringValue == ShopNaming.displayName(coffee, lang: "zh-Hans"))
        #expect(value["shop_changed"]?.boolValue == true)
    }

    /// 模型给的就是规则那家：不给 shop_changed。
    @Test func whenTheShopStaysThereIsNoFlag() async throws {
        let w = try AIC1World()
        let value = try await payDraft(w, ["amount": 32, "merchant": "星巴克", "shop": "Coffee"], said: "星巴克 32")
        #expect(value["status"]?.stringValue == "applied")
        #expect(value["shop_changed"] == nil)
    }

    /// dry_run 同样：receipt.shop 是 App 会落的那家，不一样时 shop_changed 为真。
    @Test func dryRunSaysSoToo() async throws {
        let w = try AIC1World()
        let turn = w.chat.begin(said: "星巴克 32", at: w.clock.now, scrollsIntoView: false)
        let result = await AIW3.registry().call(name: "propose_receipt", input: ["amount": 32, "merchant": "星巴克", "shop": "Food", "dry_run": true],
                                               ctx: w.ctx("星巴克 32", turn: turn))
        guard case .ok(let value) = result else { Issue.record("dry_run 失败"); return }
        #expect(value["shop_changed"]?.boolValue == true)
    }
}
