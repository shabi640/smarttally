//
//  AIC2BudgetRuleTests.swift
//  financeTests · v7 AI 接口批 · 单元 C2：propose_budget 与 propose_rule（规格 §5.4；稿图 92 第一张）
//
//  额度：例子（「咖啡额度改成 150」）→ 确认小票（每月额度 old → new 荧光黄、本月还剩、招牌）→ 好 → `ShopsEngine.setLimit`、回执掌柜做的；
//  电力：设（每天还能花、下一期照这个数）/ 撤（橙线「不会自动续」）；出错：≤ 0、与现值相同、店找不到、没有可撤的；
//  规则：定（搬历史时印张数、「好 · 搬 N 张」）、原样再定一次 → invalid（FIX10 第 7 条）、删；没按 / 算了 / 拒绝之后整本账逐字节不变。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIC2BudgetRuleTests {

    private let budget = ProposeBudgetTool()
    private let rule = ProposeRuleTool()

    // MARK: 额度

    @Test func shopLimitExampleShowsOldNewAndWritesOnOK() async throws {
        let w = try AIC1World()
        let shop = try #require(ShopNaming.resolve("Coffee", context: w.context))
        let home = StreetSettings.homeCurrency
        let old = shop.monthlyLimit
        let new = (old ?? 100) + 30
        let m = { (v: Double) in STMoney.compact(v, home) }
        let before = w.fullDigest()
        let (task, turn) = await w.start(budget, ["scope": "shop_limit", "shop": "咖啡", "amount": .number(new)], said: "咖啡额度改成 \(Int(new))")
        let card = try #require(AIC1World.confirmCard(turn))
        if let old {
            #expect(card.title == "咖啡铺额度 · \(m(old)) → \(m(new))")
            #expect(card.lines.first?.value == "\(m(old)) → \(m(new))")
            #expect(card.lines.contains { $0.label == "招牌" && $0.value == "还是多一行「剩多少」" })
        } else {
            #expect(card.title == "咖啡铺额度 · 定成 \(m(new))")
        }
        #expect(card.lines.first?.label == "每月额度")
        #expect(card.lines.first?.emphasis == m(new))
        #expect(card.lines.contains { $0.label == "本月还剩" })
        #expect(card.okTitle == "好")
        #expect(w.fullDigest() == before)
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .applied)
        let json = try #require(await task.value.value)
        #expect(json["changed"]?["limit"] == [old.map(AssistantJSON.number) ?? .null, .number(new)])
        #expect(json["record_id"]?.stringValue?.hasPrefix("r_") == true)
        #expect(json.renderedCount <= AssistantToolName.proposeBudget.maxResultChars)
        #expect(shop.monthlyLimit == new)
        let record = try #require(outcome.recordID.flatMap { HistoryEngine.record(id: $0, context: w.context) })
        #expect(record.changeActor == .keeper)
        #expect(record.detailZh == "掌柜 ·「咖啡额度改成 \(Int(new))」")
    }

    @Test func budgetRefusalsWriteNothing() async throws {
        let w = try AIC1World()
        let shop = try #require(ShopNaming.resolve("Coffee", context: w.context))
        if shop.monthlyLimit == nil { shop.monthlyLimit = 120; try w.context.save() }
        let limit = try #require(shop.monthlyLimit)
        let noLimit = try #require(ShopsEngine.openShops(context: w.context).first { $0.monthlyLimit == nil })
        let before = w.fullDigest()
        let cases: [(AssistantJSON, AssistantToolErrorCode)] = [
            (["scope": "shop_limit", "shop": "Coffee", "amount": .number(limit)], .invalid),     // 与现值相同
            (["scope": "shop_limit", "shop": "Coffee", "amount": 0], .invalid),
            (["scope": "shop_limit", "shop": "Coffee", "amount": -5], .invalid),
            (["scope": "shop_limit", "shop": "Coffee"], .invalid),                               // 没给 amount
            (["scope": "shop_limit", "amount": 50], .invalid),                                   // 没给 shop
            (["scope": "shop_limit", "shop": "No Such Shop", "amount": 50], .notFound),
            (["scope": "shop_limit", "shop": .string(noLimit.name), "amount": .null], .notFound), // 没有额度可撤
            (["scope": "budget", "amount": 50], .invalid),
            (["amount": 50], .invalid),
        ]
        for (input, code) in cases {
            #expect(await w.call(budget, input).error?.code == code, "\(input.rendered())")
        }
        #expect(w.previews.pendingIDs.isEmpty)
        #expect(w.fullDigest() == before)
    }

    // MARK: 电力

    @Test func powerSetThenRemove() async throws {
        let w = try AIC1World()
        let home = StreetSettings.homeCurrency
        let current = KeeperFacts.power(now: w.clock.now, context: w.context, currency: home)?.amount
        let new = (current ?? 1000) + 200
        let (task, turn) = await w.start(budget, ["scope": "power", "amount": .number(new)], said: "电力设成 \(Int(new))")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.title.contains(STMoney.compact(new, home)))
        #expect(card.lines.first?.label == "本月电力")
        #expect(card.lines.contains { $0.label == "每天还能花" })
        #expect(card.lines.contains { $0.label == "下一期" && $0.value == "照这个数重新满" })
        #expect(w.previews.approve(card.previewID).status == .applied)
        let json = try #require(await task.value.value)
        #expect(json["changed"]?["power"] == [current.map(AssistantJSON.number) ?? .null, .number(new)])
        #expect(PowerEngine.currentPlan(context: w.context)?.amount == new)

        // 撤：橙线说清下一期不会自动续；按「好」才撤。
        guard KeeperFacts.power(now: w.clock.now, context: w.context, currency: home) != nil else { return }   // 夹具的账期与真时间不在同一期时跳过
        let before = w.fullDigest()
        let (task2, turn2) = await w.start(budget, ["scope": "power", "amount": .null], said: "不要电力了")
        let card2 = try #require(AIC1World.confirmCard(turn2))
        #expect(card2.warn == "撤掉之后下一期不会自动续，要的话再设一次。")
        #expect(card2.lines.contains { $0.label == "街上" })
        #expect(w.fullDigest() == before)
        #expect(w.previews.approve(card2.previewID).status == .applied)
        _ = await task2.value
        #expect(PowerEngine.currentPlan(context: w.context) == nil)
        // 再撤一次：没有电力可撤（规格的 `none` 归到 not_found）。
        #expect(await w.call(budget, ["scope": "power", "amount": .null]).error?.code == .notFound)
    }

    @Test func limitChangedAfterPreviewFails() async throws {
        let w = try AIC1World()
        let shop = try #require(ShopNaming.resolve("Coffee", context: w.context))
        let (task, turn) = await w.start(budget, ["scope": "shop_limit", "shop": "Coffee", "amount": 777])
        let card = try #require(AIC1World.confirmCard(turn))
        shop.monthlyLimit = 333                                               // 摆着的时候在 13 屏自己改了
        try w.context.save()
        let after = w.fullDigest()
        #expect(w.previews.approve(card.previewID).status == .failed)
        _ = await task.value
        #expect(w.fullDigest() == after)
    }

    // MARK: 规则

    @Test func ruleSetWithMoveHistoryPrintsTheCountAndMovesOnOK() async throws {
        let w = try AIC1World()
        let rows = [try w.receipt("C2 Rule Cafe", shop: "Coffee", amount: 3), try w.receipt("C2 Rule Cafe", shop: "Coffee", amount: 4, daysAgo: 40)]
        let dry = try #require(await w.call(rule, ["action": "set", "merchant": "C2 Rule Cafe", "shop": "日用", "move_history": true, "dry_run": true]).value)
        #expect(dry["would_move"]?.intValue == 2)
        let before = w.fullDigest()
        let (task, turn) = await w.start(rule, ["action": "set", "merchant": "C2 Rule Cafe", "shop": "日用", "move_history": true],
                                         said: "以后 C2 Rule Cafe 都记日用，以前的也搬")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.title == "以后「C2 Rule Cafe」都记到日用铺")
        #expect(card.lines.contains { $0.label == "以前的" && $0.value == "搬 2 张 · 全部时间、全部币种" })
        #expect(card.okTitle == "好 · 搬 2 张")
        #expect(w.fullDigest() == before)
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .applied)
        let json = try #require(await task.value.value)
        #expect(json["moved"]?.intValue == 2)
        #expect(json.renderedCount <= AssistantToolName.proposeRule.maxResultChars)
        for tx in rows { #expect(w.transaction(tx.id)?.category == "Grocery") }
        let saved = try #require(RulesEngine.rule(forMerchant: "C2 Rule Cafe", context: w.context))
        #expect(saved.category == "Grocery" && saved.isUserDefined)
        #expect(outcome.recordID.flatMap { HistoryEngine.record(id: $0, context: w.context) }?.changeActor == .keeper)

        // 原样再定一次：RulesEngine 会抛 .unchanged ⇒ 预览就拒（FIX10 第 7 条），什么都不摆。
        let again = await w.call(rule, ["action": "set", "merchant": "C2 Rule Cafe", "shop": "Grocery"])
        #expect(again.error?.code == .invalid)
        #expect(w.previews.pendingIDs.isEmpty)
    }

    @Test func ruleWithoutMoveSaysPastStayAndDeleteRemovesIt() async throws {
        let w = try AIC1World()
        _ = try w.receipt("C2 Stay Shop", shop: "Coffee", amount: 3)
        let (task, turn) = await w.start(rule, ["action": "set", "merchant": "C2 Stay Shop", "shop": "Grocery"])
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.lines.contains { $0.label == "以前的" && $0.value == "不搬 · 1 张留在原店" })
        #expect(card.okTitle == "好")
        #expect(w.previews.approve(card.previewID).status == .applied)
        let json = try #require(await task.value.value)
        #expect(json["moved"]?.intValue == 0)

        let (task2, turn2) = await w.start(rule, ["action": "delete", "merchant": "C2 Stay Shop"])
        let card2 = try #require(AIC1World.confirmCard(turn2))
        #expect(card2.tone == .destructive)
        #expect(card2.okTitle == KeeperChatCopy.okDelete("zh-Hans"))
        #expect(w.previews.approve(card2.previewID).status == .applied)
        _ = await task2.value
        #expect(RulesEngine.rule(forMerchant: "C2 Stay Shop", context: w.context) == nil)
    }

    @Test func ruleRefusalsWriteNothing() async throws {
        let w = try AIC1World()
        let before = w.fullDigest()
        let cases: [(AssistantJSON, AssistantToolErrorCode)] = [
            (["action": "set", "merchant": "!!!", "shop": "Coffee"], .invalid),                 // 归一化后为空
            (["action": "set", "merchant": "C2 X"], .invalid),                                  // set 没给 shop
            (["action": "set", "merchant": "C2 X", "shop": "No Such Shop"], .notFound),
            (["action": "delete", "merchant": "C2 No Rule Here"], .notFound),
            (["action": "move", "merchant": "C2 X"], .invalid),
            (["action": "set", "shop": "Coffee"], .invalid),                                    // 没给 merchant
            (["action": "set", "merchant": .string(String(repeating: "x", count: 41)), "shop": "Coffee"], .invalid),
        ]
        for (input, code) in cases {
            #expect(await w.call(rule, input).error?.code == code, "\(input.rendered())")
        }
        #expect(w.previews.pendingIDs.isEmpty)
        #expect(w.fullDigest() == before)
    }
}
