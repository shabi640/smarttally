//
//  AIW3ShopPickTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W3 追加：T1（Windows 评测会话第一步审计）—— 模型点名的店盖过用户的商户规则
//
//  对方的原文（`docs/v7/ai/win/win-first-step-audit-20261113.zh-CN.md` T1）：`propose_receipt` 里模型给的 `shop` 优先于商户规则，
//  和规则不一样时草稿卡上还默认勾着「以后都记到这家店」；148 张草稿里 81 张带了 `shop`，45 张同时有商户。
//  总控定的改法：模型给的店和这家商户的默认店（规则 → 上次去的店，同不给 `shop` 时 App 自己选的那条线）不一样时，
//  看用户这句原话里有没有点这家店：点了照模型给的、「以后都记到这家店」照旧勾；没点按默认店走、不勾。
//  第四轮 W13 第二条补充：「点了」收紧成只认明说的（`KeeperCloudDraftRules.explicitShop`，与掌柜引擎同一个判法；改前是 `KeeperRules.mentionedShop`）。
//  先红后绿：这一份只用改之前就有的接口（在没改的代码上跑出红）。内存库 + 稿图数据集（中文：「星巴克」的规则 → 咖啡铺）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW3ShopPickTests {

    /// 走生产的工具数组拼成的注册表摆一张草稿卡，取卡上的店和「以后都记到这家店」，再按「算了」收掉。
    private func draft(_ w: AIC1World, _ input: AssistantJSON, said: String) async throws -> (shopID: UUID?, learn: Bool?) {
        let turn = w.chat.begin(said: said, at: w.clock.now, scrollsIntoView: false)
        let ctx = w.ctx(said, turn: turn)
        let task = Task { @MainActor in await AIW3.registry().call(name: "propose_receipt", input: input, ctx: ctx) }
        for _ in 0..<500 where turn.blocks.isEmpty { await Task.yield() }
        let card = try #require(AIC1World.draftCard(turn), "没摆草稿卡：\(said)")
        let picked = (card.draft.shopID, card.learnRule)
        w.previews.decline(card.previewID)
        _ = await task.value
        return picked
    }

    private func shop(_ w: AIC1World, _ name: String) throws -> TransactionCategory {
        try #require(ShopNaming.resolve(name, context: w.context))
    }

    // MARK: - 红：模型猜的店盖过规则

    /// 「星巴克」的规则 → 咖啡铺（夹具）。用户只说了「星巴克 32」，模型给了 `shop: 吃饭`：
    /// 改之前草稿落在吃饭铺、还勾着「以后星巴克都记到吃饭铺」；改之后照规则落咖啡铺，那一行不印（店本来就是规则认的）。
    @Test func theModelsGuessDoesNotOverrideTheMerchantsRule() async throws {
        let w = try AIC1World()
        let coffee = try shop(w, "Coffee")
        let picked = try await draft(w, ["amount": 32, "merchant": "星巴克", "shop": "Food"], said: "星巴克 32")
        #expect(picked.shopID == coffee.id, "草稿落到了 \(String(describing: picked.shopID))")
        #expect(picked.learn == nil)
    }

    /// 没有规则、只是上次去的是日用铺（`KeeperFacts.historyShop`）：模型给了 `shop: 吃饭`、用户没点店名 ⇒ 落日用铺，
    /// 「以后都记到这家店」印出来但不勾（改之前：吃饭铺、勾着）。
    @Test func theLastShopUsedWinsTooAndTheLearnRowIsNotTicked() async throws {
        let w = try AIC1World()
        let grocery = try shop(w, "Grocery")
        _ = try ReceiptWriter.pay(ReceiptDraft(shopID: grocery.id, merchant: "W3 Bakery", amount: 4, currencyCode: "GBP",
                                               date: w.clock.now.addingTimeInterval(-86_400 * 3), source: ReceiptSource.manual),
                                  shop: grocery, learn: false, context: w.context, now: w.clock.now)
        let picked = try await draft(w, ["amount": 5, "merchant": "W3 Bakery", "shop": "Food"], said: "W3 Bakery 5")
        #expect(picked.shopID == grocery.id)
        #expect(picked.learn == false)
    }

    /// 原话里的店名只出现在商户名里（「W3 Coffee Club」）不算点了店：规则 → 吃饭铺，模型给 `shop: Coffee` ⇒ 照规则。
    @Test func aShopNameInsideTheMerchantNameDoesNotCount() async throws {
        let w = try AIC1World()
        let food = try shop(w, "Food")
        _ = try RulesEngine.set(merchant: "W3 Coffee Club", shop: food, userDefined: true, moveHistory: false, context: w.context)
        let picked = try await draft(w, ["amount": 6, "merchant": "W3 Coffee Club", "shop": "Coffee"], said: "W3 Coffee Club 6")
        #expect(picked.shopID == food.id)
        #expect(picked.learn == nil)
    }

    // MARK: - 正常用法照过

    /// 用户自己明说了店（「记到吃饭」「吃饭铺」）：照模型给的，「以后都记到这家店」照旧勾着。
    /// 第四轮 W13 第二条补充：只认明说的（`KeeperCloudDraftRules.explicitShop`）——「星巴克 32 吃饭」只是出现了店名那个词，挪到下面那条。
    @Test(arguments: ["星巴克 32 记到吃饭", "星巴克 32，算吃饭铺的"])
    func whenTheUserNamesTheShopTheModelsShopWins(_ said: String) async throws {
        let w = try AIC1World()
        let food = try shop(w, "Food")
        let picked = try await draft(w, ["amount": 32, "merchant": "星巴克", "shop": "Food"], said: said)
        #expect(picked.shopID == food.id, "\(said)")
        #expect(picked.learn == true, "\(said)")
    }

    /// 第四轮 W13 第二条补充：只是出现了店名那个词（「星巴克 32 吃饭」）不算点了店 ⇒ 照规则落咖啡铺、不印那一行。
    @Test(arguments: ["星巴克 32 吃饭"])
    func aBareShopWordIsNotNamingIt(_ said: String) async throws {
        let w = try AIC1World()
        let coffee = try shop(w, "Coffee")
        let picked = try await draft(w, ["amount": 32, "merchant": "星巴克", "shop": "Food"], said: said)
        #expect(picked.shopID == coffee.id, "\(said)")
        #expect(picked.learn == nil, "\(said)")
    }

    @Test func englishNamingWorksTheSameWay() async throws {
        let w = try AIC1World(lang: "en")
        let coffee = try shop(w, "Coffee")
        let food = try shop(w, "Food")
        let named = try await draft(w, ["amount": 4.5, "merchant": "Starbucks", "shop": "Food"], said: "Starbucks 4.5, put it in Food")
        #expect(named.shopID == food.id)
        #expect(named.learn == true)
        let unnamed = try await draft(w, ["amount": 4.5, "merchant": "Starbucks", "shop": "Food"], said: "Starbucks 4.5")
        #expect(unnamed.shopID == coffee.id)
        #expect(unnamed.learn == nil)
        // W13 合流后补：句末的「in Food」算明说 ⇒ 照点名的店、勾着；「in Food court」后面还有词 ⇒ 不算，照规则。
        let tail = try await draft(w, ["amount": 4.5, "merchant": "Starbucks", "shop": "Food"], said: "Starbucks 4.5 in Food")
        #expect(tail.shopID == food.id)
        #expect(tail.learn == true)
        let inside = try await draft(w, ["amount": 4.5, "merchant": "Starbucks", "shop": "Food"], said: "Starbucks 4.5 in Food court")
        #expect(inside.shopID == coffee.id)
        #expect(inside.learn == nil)
    }

    /// 模型给的店就是规则那家：不变（不印那一行）。没有规则也没去过的商户：照模型给的（勾着，同改之前）。没给 `shop`：同改之前。
    @Test func casesWithoutAConflictAreUnchanged() async throws {
        let w = try AIC1World()
        let coffee = try shop(w, "Coffee")
        let food = try shop(w, "Food")
        let same = try await draft(w, ["amount": 32, "merchant": "星巴克", "shop": "Coffee"], said: "星巴克 32")
        #expect(same.shopID == coffee.id)
        #expect(same.learn == nil)
        let fresh = try await draft(w, ["amount": 9, "merchant": "W3 Newcomer", "shop": "Food"], said: "W3 Newcomer 9")
        #expect(fresh.shopID == food.id)
        #expect(fresh.learn == true)
        let omitted = try await draft(w, ["amount": 32, "merchant": "星巴克"], said: "星巴克 32")
        #expect(omitted.shopID == coffee.id)
        #expect(omitted.learn == nil)
    }
}
