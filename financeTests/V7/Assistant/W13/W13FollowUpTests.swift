//
//  W13FollowUpTests.swift
//  financeTests · v7 AI 接口批第四轮 · W13 跟进：联网那条路出草稿的四处（docs/v7/ai/W13-NOTES.md 第 2–5 节）
//
//  依据是回放数据（docs/v7/ai/win/data/mac-extract-replay-{44,102}-20261114.jsonl）：每句的原话、喂进去的抽取回话照抄，
//  shape 用评测会话量到的那一臂（win-shape-measure-20261114.jsonl 的 w2c）。全部 `ScriptedAssistantTransport`、⛔ 不跑真 Claude。
//  引擎那几条从 `reply(scope: .cloud)` 直接喂（绕开放手的闸 —— 闸归别的单元）；没联网那一套（`.full`）同一份回话照旧，钉住「一个字不变」。
//  ⚠️ 第四轮 W14（RULINGS H4-104「只砍抽取快路」）起联网那一档引擎不再问模型，`.cloud` 出草稿的那几条删了（W14-NOTES 列了名字）；纯函数与 `.full` 的留着。
//  数据：稿图数据集（MockupFixture），时间钉 2026-11-24 09:41。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
private struct FUWorld {
    let context: ModelContext
    let container: ModelContainer
    let engine: KeeperEngine

    init(lang: String, verb: String = "log", shape: String?, log: [String: String]) throws {
        MockupFixture.apply(settings: ())
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: lang)
        var json = f5Extraction(verb: verb, topics: ["purchase"], log: log)
        if let shape, case .object(var o) = json { o["shape"] = .string(shape); json = .object(o) }
        let claude = ClaudeKeeperModel(transport: ScriptedAssistantTransport([f5ExtractReply(json)]), clock: { MockupFixture.now })
        engine = KeeperEngine(model: claude, actions: SpyKeeperActions(), readiness: { true },
                              clock: { MockupFixture.now }, lang: { lang })
    }

    func cloud(_ text: String) async -> KeeperReply { await engine.reply(text, context: context, scope: .cloud) }
    func full(_ text: String) async -> KeeperReply { await engine.reply(text, context: context, scope: .full) }
    var shops: [KeeperRules.ShopName] { KeeperFacts.shopNames(context: context) }
}

private func lang(_ text: String) -> String { text.unicodeScalars.contains { $0.value >= 0x4E00 } ? "zh-Hans" : "en" }

@Suite(.v7Serial)
@MainActor
struct W13FollowUpTests {

    // MARK: - ① 商户：「短而且像个名字」的正反例表

    @Test(arguments: ["午饭", "电费", "晚饭", "打车", "water bill", "Lunch", "dinner", "Pizza", "Taxi", "Wagamama"])
    func nameLike(_ s: String) {
        #expect(KeeperCloudDraftRules.looksLikeName(s))
    }

    /// 回放里那 7 张草稿卡上的商户（兜底切出来的）—— 都不当商户。
    @Test(arguments: ["in London", "taxi home at Midnight", "protein shake at Gym", "打车 18 公里一共", "lunch at 12:30 for",
                      "Lunch the day after", "coffee at 3pm"])
    func notNameLike(_ s: String) {
        #expect(!KeeperCloudDraftRules.looksLikeName(s))
    }

    /// 引擎（联网）：原话 + 回放里喂的抽取 + w2c 的 shape ⇒ 草稿上的商户。改前（回放）各是什么写在 W13-NOTES 第 2 节。
    // W14（RULINGS H4-104）：联网出草稿的商户那张表（`cloudDraftMerchant`，15 句）测的是「抽取 → 引擎出草稿」这一跳，联网时走不到了，删掉。

    /// 没联网那一套（`.full`）同一份回话：商户照改前（兜底读整句那一截），一个字不变。
    @Test func onDeviceMerchantUnchanged() async throws {
        let w = try FUWorld(lang: "en", shape: "purchase", log: ["category": "Other", "merchant": ""])
        let r = await w.full("spent 40 in London")
        #expect(r.outcome.draft?.merchant == KeeperRules.merchantFallback("spent 40 in London"))
    }

    // MARK: - ② 店

    // W14：联网出草稿的店那两条（`shopFollowsTheExtractedCategoryWhenTheShopNameOnlyAppears`、`chineseShopNameStillLandsInCoffee`）同上，删掉。

    /// 没联网那一套照旧：句里出现的店名说了算（改前的落点）。
    @Test func onDeviceShopUnchanged() async throws {
        let w = try FUWorld(lang: "en", shape: "purchase", log: ["category": "Travel", "merchant": ""])
        let d = try #require(await w.full("taxi home at Midnight £25").outcome.draft)
        #expect(d.shopName == "Home")
    }

    // 「明说」的正反例表与工具 / 引擎两处共用的那张行为表在 W13ShopNamingTests（第二条补充把判法收紧之后挪过去的）。

    // MARK: - ③ 币种

    // W14：联网出草稿的币种那一条（`decimalAmountDoesNotFollowAZeroDecimalHistory`）与下一条的联网那一半同上，删掉；没联网那一半留着。

    /// 没联网那一套带小数也照旧跟历史（日元街上记过的店）。
    @Test func onDeviceHistoryStillFollowed() async throws {
        let device = try FUWorld(lang: "en", shape: "purchase", log: ["category": "Other", "merchant": "7-Eleven"])
        #expect(try #require(await device.full("7-Eleven 4.50").outcome.draft).currencyCode == "JPY")
    }

    @Test func dropsHistoryCurrencyTable() {
        #expect(KeeperCloudDraftRules.dropsHistoryCurrency(followed: "JPY", said: "GBP", amount: 4.5))
        #expect(KeeperCloudDraftRules.dropsHistoryCurrency(followed: "KRW", said: "GBP", amount: 12.3))
        #expect(!KeeperCloudDraftRules.dropsHistoryCurrency(followed: "JPY", said: "GBP", amount: 450))
        #expect(!KeeperCloudDraftRules.dropsHistoryCurrency(followed: "EUR", said: "GBP", amount: 4.5))
        #expect(!KeeperCloudDraftRules.dropsHistoryCurrency(followed: "JPY", said: "JPY", amount: 4.5))
        #expect(!KeeperCloudDraftRules.dropsHistoryCurrency(followed: "JPY", said: "GBP", amount: nil))
    }

    // MARK: - ④ 金额读不出来白白升级（shape 是钥匙）

    // W14：shape 是钥匙、联网出草稿补金额那一条（`purchaseShapeFillsTheAmount`，6 句）同上，删掉；纯函数那一条留着。

    @Test func amountKeyNeedsExactlyOneNumber() {
        let purchase = KeeperShapeVote(shape: .purchase, verb: .log)
        #expect(KeeperCloudDraftRules.shapeOpensAmountFill(purchase, parseText: "跟客户吃饭付了 300"))
        #expect(!KeeperCloudDraftRules.shapeOpensAmountFill(purchase, parseText: "跟客户吃饭"))
        #expect(!KeeperCloudDraftRules.shapeOpensAmountFill(purchase, parseText: "paid 30 and 45"))
        #expect(!KeeperCloudDraftRules.shapeOpensAmountFill(nil, parseText: "跟客户吃饭付了 300"))
        #expect(!KeeperCloudDraftRules.shapeOpensAmountFill(KeeperShapeVote(shape: .people, verb: .log), parseText: "跟客户吃饭付了 300"))
        #expect(KeeperCloudDraftRules.shapeOpensAmountFill(KeeperShapeVote(shape: .splitEven, verb: .log), parseText: "AA 300"))
    }
}
