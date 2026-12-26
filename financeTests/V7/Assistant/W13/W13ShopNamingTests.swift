//
//  W13ShopNamingTests.swift
//  financeTests · v7 AI 接口批第四轮 · W13 第二条补充：「用户这句原话点没点这家店」只认明说的，工具与引擎同一个判法、同一张表
//  （docs/v7/ai/W13-NOTES.md 第 3 节）
//
//  一张表两处用：
//  · 工具这边：`propose_receipt` 带模型给的 `shop`（走生产的写入工具注册表摆一张草稿卡，取卡上的店）；
//  · ~~引擎这边：联网那只引擎（`reply(scope: .cloud)`），脚本化抽取回话给的分类就是模型猜的那家。~~ 第四轮 W14（RULINGS H4-104）起走不到了，删掉。
//  「coffee at Pret 3」这一行先把 Pret 的规则改成吃饭铺（夹具里 Pret → 咖啡铺，和 coffee 那个词指的是同一家，测不出谁盖了谁）。
//  全部 `ScriptedAssistantTransport` / 内存库、⛔ 不跑真 Claude。数据：稿图数据集（MockupFixture），时间钉 2026-11-24 09:41。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 表里一行：原话、工具入参里的商户（nil = 不给）、模型给的店 / 抽取的分类、该落的店（规范名）、要不要先把 Pret 的规则改成吃饭铺。
struct W13ShopRow: Sendable, CustomStringConvertible {
    let said: String
    let merchant: String?
    let guess: String
    let expected: String
    var pretToFood = false
    var description: String { said }
}

enum W13ShopTable {
    static let rows: [W13ShopRow] = [
        W13ShopRow(said: "coffee at Pret 3", merchant: "Pret", guess: "Coffee", expected: "Food", pretToFood: true),
        W13ShopRow(said: "taxi home at Midnight £25", merchant: nil, guess: "Travel", expected: "Travel"),
        W13ShopRow(said: "咖啡 3.5", merchant: "咖啡", guess: "Coffee", expected: "Coffee"),
        W13ShopRow(said: "午饭 15", merchant: "午饭", guess: "Food", expected: "Food"),
        W13ShopRow(said: "上周五午饭 30，记到买买", merchant: "午饭", guess: "Food", expected: "Shopping"),
        W13ShopRow(said: "cinema 11, put it in Other", merchant: "cinema", guess: "Fun", expected: "Other"),
        W13ShopRow(said: "咖啡铺 35", merchant: nil, guess: "Food", expected: "Coffee"),
        W13ShopRow(said: "Tesco 12.40", merchant: "Tesco", guess: "Food", expected: "Grocery"),
        // 合流后补（句末「in / to / into / under + 店名」算明说）：
        W13ShopRow(said: "Starbucks 4.5 in Food", merchant: "Starbucks", guess: "Coffee", expected: "Food"),
        W13ShopRow(said: "taxi to Home 25", merchant: "taxi", guess: "Travel", expected: "Travel"),
        W13ShopRow(said: "spent 40 in London", merchant: nil, guess: "Other", expected: "Other"),
    ]

    static func lang(_ text: String) -> String { text.unicodeScalars.contains { $0.value >= 0x4E00 } ? "zh-Hans" : "en" }
}

@Suite(.v7Serial)
@MainActor
struct W13ShopNamingTests {

    // MARK: - 判法本身（两处共用）

    /// 明说的 ⇒ 那家店；只是出现了店名那个词 ⇒ nil。
    @Test func explicitShopTable() throws {
        MockupFixture.apply(settings: ())
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: "zh-Hans")
        let shops = KeeperFacts.shopNames(context: context)
        let named: [(String, String)] = [
            ("上周五午饭 30，记到买买", "Shopping"), ("cinema 11, put it in Other", "Other"), ("咖啡铺 35", "Coffee"),
            ("星巴克 32 记到吃饭", "Food"), ("星巴克 32，算吃饭铺的", "Food"), ("the Coffee shop 3.5", "Coffee"),
            ("Starbucks 4.5, put it in Food", "Food"), ("taxi 9 file it under Travel", "Travel"), ("咖啡 35 放到吃饭店", "Food"),
            // 句末的「in / to / into / under + 店名」（后面只剩句末标点）：
            ("Starbucks 4.5 in Food", "Food"), ("taxi 9 to Travel.", "Travel"), ("coffee 3 into the Coffee shop", "Coffee"),
            ("lunch 8 under Food!", "Food"),
        ]
        for (text, shop) in named {
            #expect(KeeperCloudDraftRules.explicitShop(text, shops: shops) == shop, "\(text)")
        }
        let notNamed = ["coffee at Pret 3", "taxi home at Midnight £25", "咖啡 3.5", "午饭 15", "Tesco 12.40", "星巴克 32 吃饭",
                        "food 12", "travel adaptor 9", "taxi to Home 9", "楼下咖啡店 32", "fun night out 40",
                        // 介词后面不是店名 / 店名后面还有词或金额：
                        "spent 40 in London", "taxi to Home 25", "lunch in Food court 12", "4.5 in Food at Pret"]
        for text in notNamed {
            #expect(KeeperCloudDraftRules.explicitShop(text, shops: shops) == nil, "\(text)")
        }
        // 店名只在商户名里：抹掉商户再找。
        #expect(KeeperCloudDraftRules.explicitShop("W3 Coffee shop Club 6", shops: shops, merchant: "W3 Coffee shop Club") == nil)
    }

    // MARK: - 工具这边

    @Test(arguments: W13ShopTable.rows)
    func toolSide(_ row: W13ShopRow) async throws {
        let w = try AIC1World(lang: W13ShopTable.lang(row.said))
        if row.pretToFood {
            let food = try #require(ShopNaming.resolve("Food", context: w.context))
            _ = try RulesEngine.set(merchant: "Pret", shop: food, userDefined: true, moveHistory: false, context: w.context)
        }
        var input: AssistantJSON = ["amount": .number(KeeperRules.amounts(row.said).last ?? 1), "shop": .string(row.guess)]
        if let merchant = row.merchant, case .object(var o) = input { o["merchant"] = .string(merchant); input = .object(o) }
        let turn = w.chat.begin(said: row.said, at: w.clock.now, scrollsIntoView: false)
        let ctx = w.ctx(row.said, turn: turn)
        let task = Task { @MainActor in await AIW3.registry().call(name: "propose_receipt", input: input, ctx: ctx) }
        for _ in 0..<500 where turn.blocks.isEmpty { await Task.yield() }
        let card = try #require(AIC1World.draftCard(turn), "没摆草稿卡：\(row.said)")
        let expected = try #require(ShopNaming.resolve(row.expected, context: w.context))
        #expect(card.draft.shopID == expected.id, "\(row.said) → \(String(describing: card.draft.shopName))")
        w.previews.decline(card.previewID)
        _ = await task.value
    }

    // MARK: - 引擎这边（联网）

    // 第四轮 W14（RULINGS H4-104「只砍抽取快路」）：联网那一档引擎不再问模型、不再出草稿 —— 原来那条 `engineSide`（同一张表在
    // `reply(scope: .cloud)` 上出草稿、看店）走不到了，删掉。工具这边（`propose_receipt` 用的 `explicitShop`）照旧由上面两条钉着。
}
