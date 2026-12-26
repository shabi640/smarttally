//
//  RulesEngineTests.swift
//  financeTests · v7 引擎 E5 —— 掌柜的规则（57 / 58 / 59）
//
//  数字来源：FIXTURE.md §3（规则 23 条：掌柜学的 17 · 你定的 6；咖啡 3 条 星巴克 41 次 · Costa 6 次 · Pret 你定的 9 次；
//  吃饭 3 条 Nando's 18 · Wagamama 4 · 楼下面馆 你定的 11）、57 屏（先列咖啡铺、再列吃饭铺）、MockupBuilder 的规则表（Tesco 23 次）。
//  规则的三种 UndoOp（`.deleteRule` / `.patchRule` / `.restoreRule`）都在这里往返。
//  跑法：`bash scripts/v7/test.sh financeTests/RulesEngineTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.serialized, .v7Serial)
@MainActor
struct RulesEngineTests {

    // MARK: - 读

    @Test func fixtureRulesSplitAndGroupByShop() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let (learned, mine) = RulesEngine.rules(context: w.ctx)
        #expect(learned.count == 17)
        #expect(mine.count == 6)
        #expect(learned.allSatisfy { !$0.isUserDefined })
        #expect(mine.allSatisfy { $0.isUserDefined })
        let groups = RulesEngine.groups(context: w.ctx)
        #expect(groups.count == 7)                                       // 咖啡 吃饭 日用 出行 买买 房子 订阅
        #expect(Array(groups.map(\.shopName).prefix(2)) == ["Coffee", "Food"])
        #expect(groups[0].rules.map(\.merchantKeyword) == ["星巴克", "Costa", "Pret"])
        #expect(groups[1].rules.map(\.merchantKeyword) == ["Nando's", "Wagamama", "楼下面馆"])
        #expect(groups[0].learnedCount == 2)
        #expect(groups[0].mineCount == 1)
        #expect(groups[0].shop?.systemKey == "coffee")
        #expect(learned.first?.merchantKeyword == "星巴克")
        #expect(RulesEngine.search("pre", context: w.ctx).map(\.merchantKeyword) == ["Pret"])
        #expect(RulesEngine.search("", context: w.ctx).count == 23)
    }

    // MARK: - 定一条

    @Test func setAddsANewRuleAndUndoRemovesIt() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let record = try RulesEngine.set(merchant: " Gail's ", shop: try w.shop("Coffee"), userDefined: true,
                                         moveHistory: false, context: w.ctx)
        #expect(record.changeKind == .addRule)
        #expect(record.changeActor == .me)
        #expect(record.titleZh == "以后「Gail's」都记到咖啡铺")
        let rule = try w.rule("Gail's")
        #expect(rule.category == "Coffee")
        #expect(rule.isUserDefined)
        #expect(rule.hitCount == 0)
        #expect(rule.createdAt == MockupFixture.now)
        #expect(w.rules.count == 24)
        #expect(record.entityIDs == [rule.id])

        try HistoryEngine.undo(record, context: w.ctx)                    // .deleteRule
        #expect(w.rules.count == 23)
        #expect(!w.rules.contains { $0.merchantKeyword == "Gail's" })
    }

    @Test func setUpsertsTheSameMerchantAndUndoPatchesBack() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let costa = try w.rule("Costa")
        let id = costa.id
        // 一条历史遗留的重复行（同商家、不同写法）：upsert 收掉它，撤销时放回来。
        w.ctx.insert(CategoryRule(merchantKeyword: "COSTA", category: "Fun", createdAt: e5Date(2026, 10, 1)))
        try w.ctx.save()
        #expect(w.rules.count == 24)

        let record = try RulesEngine.set(merchant: "  costa ", shop: try w.shop("Food"), userDefined: true,
                                         moveHistory: false, context: w.ctx)
        #expect(record.changeKind == .editRule)
        #expect(w.rules.count == 23)                                     // 同商家只一条
        #expect(costa.id == id)
        #expect(costa.merchantKeyword == "Costa")                        // 写法保留原来那条的
        #expect(costa.category == "Food")
        #expect(costa.isUserDefined)                                     // 你改过的 = 你定的
        #expect(costa.hitCount == 6)

        try HistoryEngine.undo(record, context: w.ctx)                    // .patchRule + .restoreRule
        #expect(costa.category == "Coffee")
        #expect(!costa.isUserDefined)
        #expect(w.rules.count == 24)
        #expect(w.rules.contains { $0.merchantKeyword == "COSTA" && $0.category == "Fun" })
    }

    @Test func learnedNeverOverridesYoursAndNoOpsThrow() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let pret = try w.rule("Pret")                                    // 你定的 → 咖啡
        #expect(throws: RulesEngine.RuleError.userRuleExists(merchant: "Pret", shop: "Coffee")) {
            try RulesEngine.set(merchant: "pret", shop: try w.shop("Food"), userDefined: false,
                                moveHistory: false, context: w.ctx)
        }
        #expect(pret.category == "Coffee")
        #expect(throws: RulesEngine.RuleError.unchanged) {
            try RulesEngine.set(merchant: "Pret", shop: try w.shop("Coffee"), userDefined: true,
                                moveHistory: false, context: w.ctx)
        }
        // 掌柜学的改掌柜学的可以（店按名字给：中文名也认）。
        let learned = try RulesEngine.set(merchant: "Costa", shopName: "吃饭", userDefined: false,
                                          moveHistory: false, context: w.ctx)
        #expect(learned.changeActor == .keeper)
        let costa = try w.rule("Costa")
        #expect(costa.category == "Food")
        #expect(!costa.isUserDefined)
        #expect(throws: RulesEngine.RuleError.unknownShop("火星")) {
            try RulesEngine.set(merchant: "Mars Bar", shopName: "火星", userDefined: true,
                                moveHistory: false, context: w.ctx)
        }
        #expect(throws: RulesEngine.RuleError.emptyMerchant) {
            try RulesEngine.set(merchant: "  ", shop: try w.shop("Food"), userDefined: true,
                                moveHistory: false, context: w.ctx)
        }
    }

    @Test func moveHistoryMovesPastReceiptsAndUndoMovesThemBack() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let food = try w.shop("Food")
        let pretRows = w.transactions.filter { $0.merchant == "Pret" && $0.entryKind == nil }
        let toMove = pretRows.filter { $0.category != "Food" }
        let original = Dictionary(uniqueKeysWithValues: toMove.map { ($0.id, $0.category) })
        #expect(!toMove.isEmpty)
        #expect(pretRows.count > toMove.count)                           // 吃饭铺里本来就有 Pret（FIXTURE §1）
        let preview = RulesEngine.historyPreview(merchant: "Pret", to: food, context: w.ctx)
        #expect(preview.count == toMove.count)
        #expect(preview.merchants == ["Pret"])

        let record = try RulesEngine.set(merchant: "Pret", shop: food, userDefined: true, moveHistory: true,
                                         context: w.ctx)
        #expect(record.changeKind == .moveHistory)
        #expect(pretRows.allSatisfy { $0.category == "Food" })
        #expect(Set(record.entityIDs.dropFirst()) == Set(original.keys))
        #expect(try w.rule("Pret").category == "Food")
        #expect(w.log.names.contains("shops"))

        try HistoryEngine.undo(record, context: w.ctx)                    // .recategorize + .patchRule
        #expect(toMove.allSatisfy { $0.category == original[$0.id] })
        #expect(pretRows.filter { $0.category == "Food" }.count == pretRows.count - toMove.count)
        #expect(try w.rule("Pret").category == "Coffee")
    }

    @Test func deleteIsUndoableAndTheKeeperGuessesAgain() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let nandos = try w.rule("Nando's")
        let snapshot = RuleSnapshot(nandos)
        let record = try RulesEngine.delete(nandos, context: w.ctx)
        #expect(record.changeKind == .deleteRule)
        #expect(record.titleZh == "删了规则「Nando's」")
        #expect(w.rules.count == 22)
        // 以后掌柜重新猜：按名字 —— Nando's 以前的小票都在吃饭铺。
        #expect(RulesEngine.guess(merchant: "Nando's", context: w.ctx)?.name == "Food")

        try HistoryEngine.undo(record, context: w.ctx)                    // .restoreRule
        let back = try w.rule("Nando's")
        #expect(RuleSnapshot(back) == snapshot)                          // 同 id、同用过几次
    }

    // MARK: - 猜

    /// `guess` 只看不算：规则命中也不改 `hitCount`（「用过 N 次」只在记账落库的写入口里数，见 `RuleHitCountTests`）。
    @Test func guessUsesRulesFirstAndNeverCounts() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let starbucks = try w.rule("星巴克")
        #expect(RulesEngine.guess(merchant: "星巴克", context: w.ctx)?.name == "Coffee")
        #expect(starbucks.hitCount == 41)                                // 夹具里的 41 不动
        let tesco = try w.rule("Tesco")
        #expect(RulesEngine.guess(merchant: "TESCO STORES 3421", context: w.ctx)?.name == "Grocery")   // 1.0 的模糊匹配
        #expect(RulesEngine.guess(merchant: "Tesco", context: w.ctx)?.name == "Grocery")
        #expect(tesco.hitCount == 23)                                    // 只看不算
    }

    @Test func guessFallsBackToNameAndThenNil() throws {
        let w = try E5World()
        defer { w.tearDown() }
        #expect(RulesEngine.guess(merchant: "Deliveroo", context: w.ctx)?.name == "Food")   // 没规则：以前的小票在吃饭铺
        #expect(RulesEngine.guess(merchant: "PureGym", context: w.ctx)?.name == "健身")      // 自己开的店（9 月那两张）
        #expect(RulesEngine.guess(merchant: "咖啡", context: w.ctx)?.name == "Coffee")      // 商家名就是店名
        #expect(RulesEngine.guess(merchant: "Nowhere Ltd", context: w.ctx) == nil)          // UI 落「其他」
        #expect(RulesEngine.guess(merchant: "   ", context: w.ctx) == nil)
        // 关掉的店不猜：规则和以前的小票都指着关掉的宠物铺 → 猜不出。
        let pets = try #require(w.shops.first { $0.isClosed })
        w.ctx.insert(CategoryRule(merchantKeyword: "Pets at Home", category: pets.name))
        try w.ctx.save()
        #expect(RulesEngine.guess(merchant: "Pets at Home", context: w.ctx) == nil)
    }
}
