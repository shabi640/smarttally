//
//  RuleHitCountTests.swift
//  financeTests · v7 · 1.1：规则页「用过 N 次」真的数起来（所有者选 A：让它数）
//
//  规则：记账时**规则替你定了店**，那条规则就 +1。数只在三个真落库的写入口里：
//    ① `TransactionManager.save`（刷卡 / 一句话 / 截图记账：新小票 insert 之后、`saveOrRollback` 之前）；
//    ② `ReceiptWriter.pay`（掌柜 / 快捷指令交接 / 进店页：写成功之后 `countRuleUse`；`source == .manual` 的手填不数）；
//    ③ `BillsEngine.postPeriod`（没给店名的固定账单打小票成功之后）。
//  判据 `TransactionManager.ruleThatPlaced`：商家非空、命中指向开着的店的规则、小票最后存下的店 = 规则指向的店。
//  预填 / 预览（`guess`、`applyingCategoryRule`、`makeDraft`、`ruleDefaultCategory`）不数；用户换成别家店不数；撞 60 秒幂等守卫没有新行不数；
//  撤销不减；规则的撤销不把数倒回快照里的数（`RuleSnapshot.apply(to:keepingHitCount:)`）；已有规则从 0 数起、不回填。
//  三条 intent 的 `perform`（要系统 AppIntents 宿主 + 模型）单测跑不了：用它们落库那一步的固定调用形状（同 `ClosedShopRuleTests`）。
//  ⚠️ 商家名一律「品类名 + 编号」的假名，不用真连锁店名。
//  跑法：bash scripts/v7/test.sh financeTests/RuleHitCountTests
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct RuleHitCountTests {

    private static let merchant = "RHC Bakery 0101"

    // MARK: 世界

    /// 内存库 + 九家默认店 + 钉死的钟 / 事件总线（`E5World`，不种稿图）。
    private func world() throws -> E5World {
        let w = try E5World(fixture: false)
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: w.ctx)
        try w.ctx.save()
        return w
    }

    /// 一条规则：`merchant` → `shop`（默认「日用」Grocery），`hitCount` 0。
    @discardableResult
    private func addRule(_ ctx: ModelContext, _ merchant: String = RuleHitCountTests.merchant, to shop: String = "Grocery",
                         userDefined: Bool = true) throws -> CategoryRule {
        let rule = CategoryRule(merchantKeyword: merchant, category: shop, isUserDefined: userDefined)
        ctx.insert(rule)
        try ctx.save()
        return rule
    }

    private func shop(_ name: String, _ ctx: ModelContext) throws -> TransactionCategory {
        try #require(ShopNaming.resolve(name, context: ctx))
    }

    /// 刷卡自动化保存那一步的固定调用形状（规则恒 `.none`、isAutoRecord、非显式分类，同 `ClosedShopRuleTests.saveWallet`）。
    private func saveWallet(_ ctx: ModelContext, merchant: String = RuleHitCountTests.merchant,
                            amount: String = "£4.10") throws -> TransactionManager.SaveOutcome {
        let draft = try LogWalletTransactionIntent.makeDraft(amount: amount, merchant: merchant, card: nil, date: nil,
                                                             currency: nil, homeCurrency: "GBP")
        return try TransactionSharedLogic.saveAndFinish(draft: draft, rule: .none, context: ctx,
                                                        isAutoRecord: true, categoryIsExplicit: false)
    }

    /// 掌柜 / 进店页付一张（`ReceiptWriter.pay`）。默认 `source` 是掌柜带来的。
    @discardableResult
    private func pay(_ ctx: ModelContext, merchant: String? = RuleHitCountTests.merchant, shop shopName: String = "Grocery",
                     amount: Double = 4.5, source: String = ReceiptSource.keeper, aa: AASplitDraft? = nil,
                     learn: Bool = false) throws -> ReceiptWriter.Payment {
        let target = try shop(shopName, ctx)
        let draft = ReceiptDraft(shopID: target.id, merchant: merchant, amount: amount, currencyCode: "GBP",
                                 date: StreetClock.now(), source: source, aa: aa, shopName: target.name)
        return try ReceiptWriter.pay(draft, shop: target, learn: learn, context: ctx, now: StreetClock.now())
    }

    private func closeShopNamed(_ name: String, _ ctx: ModelContext) throws {
        try ShopsEngine.closeShop(try shop(name, ctx), voidLimit: true, redirectRulesTo: nil, context: ctx)
    }

    private func record(_ id: UUID, _ w: E5World) throws -> ChangeRecord {
        try #require(w.records.first { $0.id == id })
    }

    // MARK: ① 刷卡（TransactionManager.save，没传店、由规则定）

    @Test func aWalletReceiptCountsOncePerNewReceipt() throws {
        let w = try world()
        defer { w.tearDown() }
        let rule = try addRule(w.ctx)
        #expect(rule.hitCount == 0)

        let first = try saveWallet(w.ctx)
        #expect(first.transaction.category == "Grocery")
        #expect(rule.hitCount == 1)

        // 60 秒幂等守卫：同商家同金额同一天 ⇒ 没有新行 ⇒ 不数（⚠️ 这是「一笔只数一次」的守卫）。
        let again = try saveWallet(w.ctx)
        #expect(again.wasDuplicate)
        #expect(rule.hitCount == 1)

        // 换个金额是新的一笔 ⇒ 2。
        _ = try saveWallet(w.ctx, amount: "£7.35")
        #expect(rule.hitCount == 2)
    }

    @Test func aMerchantWithoutARuleCountsNothing() throws {
        let w = try world()
        defer { w.tearDown() }
        let rule = try addRule(w.ctx)
        _ = try saveWallet(w.ctx, merchant: "RHC Other 0909")
        #expect(rule.hitCount == 0)
    }

    @Test func aRuleAtAClosedShopDoesNotCount() throws {
        let w = try world()
        defer { w.tearDown() }
        let rule = try addRule(w.ctx)
        try closeShopNamed("Grocery", w.ctx)
        let saved = try saveWallet(w.ctx)
        #expect(saved.transaction.category == "Uncategorized")
        #expect(rule.hitCount == 0)
    }

    /// 档位不是店里的小票 / 商家格不是商家的，不数：充值档、借还人名（`consultsMerchantRules: false`）。
    @Test func nonShopRowsAreNotCounted() throws {
        let w = try world()
        defer { w.tearDown() }
        let rule = try addRule(w.ctx)
        let manager = TransactionManager(context: w.ctx)
        _ = try manager.save(amount: 20, currency: "GBP", merchant: Self.merchant, entryKind: LedgerEntryKind.topUp.rawValue)
        #expect(rule.hitCount == 0)
        _ = try manager.save(amount: 21, currency: "GBP", merchant: Self.merchant, category: "Grocery",
                             consultsMerchantRules: false)
        #expect(rule.hitCount == 0)
        // 报销档还是店里的小票。
        _ = try manager.save(amount: 22, currency: "GBP", merchant: Self.merchant, entryKind: LedgerEntryKind.reimbursable.rawValue)
        #expect(rule.hitCount == 1)
    }

    // MARK: ② 一句话记账（预填不数，落库才数）

    @Test func theSentenceRouteCountsOnSavingNotOnPrefilling() throws {
        let w = try world()
        defer { w.tearDown() }
        let rule = try addRule(w.ctx)
        let manager = TransactionManager(context: w.ctx)

        let draft = LedgerSentenceDraft(merchant: Self.merchant, amount: 4.5, amountCandidateCount: 1, currency: "GBP")
        var ruled = draft
        for _ in 0..<5 { ruled = LedgerSentenceExtractor.applyingCategoryRule(to: draft, manager: manager) }
        #expect(ruled.category == "Grocery")
        #expect(ruled.categoryEvidence == .merchantRule)
        #expect(rule.hitCount == 0)                                       // 预填调几次都不数

        // `LogSentenceIntent.perform` ⑤ 的调用形状：草稿折成 `TransactionDraft`、分类是显式传进去的、`rule: .none`。
        let outcome = try TransactionSharedLogic.saveAndFinish(draft: ruled.transactionDraft(today: Date()), rule: .none,
                                                               context: w.ctx, isAutoRecord: false, categoryIsExplicit: false)
        #expect(outcome.transaction.category == "Grocery")
        #expect(rule.hitCount == 1)

        // 用户亲口点名了别家店 ⇒ 存进别家店 ⇒ 规则没替他定店 ⇒ 不数。
        let named = LedgerSentenceDraft(merchant: Self.merchant, amount: 6.2, amountCandidateCount: 1, currency: "GBP",
                                        category: "Fun", categoryWasUserSelected: true, categoryEvidence: .userText)
        let other = try TransactionSharedLogic.saveAndFinish(draft: named.transactionDraft(today: Date()), rule: .none,
                                                             context: w.ctx, isAutoRecord: false, categoryIsExplicit: true)
        #expect(other.transaction.category == "Fun")
        #expect(rule.hitCount == 1)
    }

    // MARK: ③ 截图记账（预填 → 确认里能改店 → 落库）

    @Test func theScreenshotRouteJudgesTheFinalShop() throws {
        let w = try world()
        defer { w.tearDown() }
        let rule = try addRule(w.ctx)
        let manager = TransactionManager(context: w.ctx)

        // 预填：不数。
        #expect(SmartLedgerImageIntent.ruleDefaultCategory(for: Self.merchant, manager: manager) == "Grocery")
        #expect(rule.hitCount == 0)

        // 用户没改店 ⇒ 数。
        var draft = try LogWalletTransactionIntent.makeDraft(amount: "£9.10", merchant: Self.merchant, card: nil, date: nil,
                                                             currency: nil, homeCurrency: "GBP")
        draft.categoryName = "Grocery"
        _ = try TransactionSharedLogic.saveAndFinish(draft: draft, rule: .none, context: w.ctx,
                                                     isAutoRecord: false, categoryIsExplicit: false)
        #expect(rule.hitCount == 1)

        // 用户在确认里把店改成别家 ⇒ 不数；事后学规则（`.upsert`）发生在 `save` 之后，也不数。
        var edited = try LogWalletTransactionIntent.makeDraft(amount: "£11.40", merchant: Self.merchant, card: nil, date: nil,
                                                              currency: nil, homeCurrency: "GBP")
        edited.categoryName = "Fun"
        let outcome = try TransactionSharedLogic.saveAndFinish(draft: edited, rule: .upsert, context: w.ctx,
                                                               isAutoRecord: false, categoryIsExplicit: true)
        #expect(outcome.transaction.category == "Fun")
        #expect(rule.hitCount == 1)
    }

    // MARK: 掌柜（没联网）：草稿不数，付了才数

    @Test func theKeeperDraftCountsWhenPaidNotWhenDrafted() async throws {
        let w = try KeeperWorld()
        let rule = CategoryRule(merchantKeyword: Self.merchant, category: "Grocery", isUserDefined: true)
        w.context.insert(rule)
        try w.context.save()
        let engine = KeeperEngine(model: RuleHitNamingModel(merchant: Self.merchant), actions: w.spy,
                                  readiness: { true }, clock: { MockupFixture.now }, lang: { "zh-Hans" })

        // 出草稿（多出几次）：不数，规则预填了 Grocery。
        var drafted: ReceiptDraft?
        for _ in 0..<3 { drafted = (await engine.handle("星巴克 32", context: w.context)).draft }
        let draft = try #require(drafted)
        #expect(draft.shopName == "Grocery")
        #expect(draft.source == ReceiptSource.keeper)
        #expect(rule.hitCount == 0)

        // 草稿不付 ⇒ 0；付了 ⇒ 1。
        let grocery = try #require(ShopNaming.resolve("Grocery", context: w.context))
        _ = try ReceiptWriter.pay(draft, shop: grocery, learn: false, context: w.context, now: draft.date)
        #expect(rule.hitCount == 1)

        // 同一份草稿换到别家店再付 ⇒ 不数。
        let fun = try #require(ShopNaming.resolve("Fun", context: w.context))
        var changed = draft
        changed.shopID = fun.id
        changed.shopName = fun.name
        _ = try ReceiptWriter.pay(changed, shop: fun, learn: false, context: w.context, now: draft.date)
        #expect(rule.hitCount == 1)
    }

    // MARK: 联网掌柜（工具 → 草稿卡 → 付款）

    @Test func theCloudCardCountsOnPayOnly() async throws {
        let w = try AIC1World()
        let rule = CategoryRule(merchantKeyword: Self.merchant, category: "Grocery", isUserDefined: true)
        w.context.insert(rule)
        try w.context.save()
        let tool = ProposeReceiptTool()

        // dry_run：不摆卡、不写 ⇒ 0。
        let dry = await tool.call(["amount": 4.5, "merchant": .string(Self.merchant), "dry_run": true], w.ctx("面包店 4.5"))
        #expect(dry.value != nil)
        #expect(rule.hitCount == 0)

        // 摆卡：规则定店、还没付 ⇒ 0；付款 ⇒ 1。
        let (task, turn) = await w.start(tool, ["amount": 4.5, "merchant": .string(Self.merchant)], said: "面包店 4.5")
        let card = try #require(AIC1World.draftCard(turn))
        #expect(card.draft.shopName == "Grocery")
        #expect(rule.hitCount == 0)
        #expect(w.previews.approve(card.previewID).status == .applied)
        _ = await task.value
        #expect(rule.hitCount == 1)

        // 另一张：卡上换了别家店再付 ⇒ 不数。
        let (task2, turn2) = await w.start(tool, ["amount": 6.8, "merchant": .string(Self.merchant)], said: "面包店 6.8 又一张")
        let card2 = try #require(AIC1World.draftCard(turn2))
        let fun = try #require(ShopNaming.resolve("Fun", context: w.context))
        card2.draft.shopID = fun.id
        #expect(w.previews.approve(card2.previewID).status == .applied)
        _ = await task2.value
        #expect(rule.hitCount == 1)
    }

    // MARK: ReceiptWriter.pay 的几种形状

    @Test func payCountsAcrossShapesButOnlyOncePerPayment() throws {
        let w = try world()
        defer { w.tearDown() }
        let rule = try addRule(w.ctx)

        try pay(w.ctx)
        #expect(rule.hitCount == 1)

        // AA 4 人：我的那份 + 3 张欠条，一次付款只数 1 次（不是 4）。
        try pay(w.ctx, amount: 96, aa: .even(total: 96, people: 4, currency: "GBP", names: ["Ann Test", "Bob Test", "Cat Test"]))
        #expect(rule.hitCount == 2)

        // 别人付的、只知道我的那份：店里我那一张 + 一张我欠的欠条 ⇒ 数 1 次。
        try pay(w.ctx, amount: 24, aa: .shareOnly(mine: 24, payer: "Dee Test"))
        #expect(rule.hitCount == 3)
    }

    @Test func payDoesNotCountWhatTheRuleDidNotDecide() throws {
        let w = try world()
        defer { w.tearDown() }
        let rule = try addRule(w.ctx)

        // 手填进店：店是用户自己点的，规则没参与 ⇒ 不数（即使店恰好一致）。
        try pay(w.ctx, source: ReceiptSource.manual)
        #expect(rule.hitCount == 0)
        // 别家店 ⇒ 不数。
        try pay(w.ctx, shop: "Fun")
        #expect(rule.hitCount == 0)
        // 商家没填（小票上印的是店名顶上去的）⇒ 不拿顶上去的名字去查规则。
        try pay(w.ctx, merchant: nil)
        #expect(rule.hitCount == 0)
        // 快捷指令 / 截图交接来的草稿（`.shortcut` / `.ocr`）同店 ⇒ 数。
        try pay(w.ctx, source: ReceiptSource.shortcut)
        #expect(rule.hitCount == 1)
    }

    @Test func payThatThrowsCountsNothing() throws {
        let w = try world()
        defer { w.tearDown() }
        let rule = try addRule(w.ctx)
        let target = try shop("Grocery", w.ctx)
        let noAmount = ReceiptDraft(shopID: target.id, merchant: Self.merchant, amount: nil, currencyCode: "GBP",
                                    date: StreetClock.now(), source: ReceiptSource.keeper, shopName: target.name)
        #expect(throws: ReceiptWriter.WriteError.noAmount) {
            try ReceiptWriter.pay(noAmount, shop: target, learn: false, context: w.ctx, now: StreetClock.now())
        }
        let noShop = ReceiptDraft(merchant: Self.merchant, amount: 4.5, currencyCode: "GBP", date: StreetClock.now(),
                                  source: ReceiptSource.keeper)
        #expect(throws: ReceiptWriter.WriteError.noShop) {
            try ReceiptWriter.pay(noShop, shop: nil, learn: false, context: w.ctx, now: StreetClock.now())
        }
        #expect(rule.hitCount == 0)
    }

    /// 带路学规则（LEARN）：这一笔教会的新规则从 0 起（它没参与定店）；已有的老规则只按写之前的状态数这一次。
    @Test func learningARuleDoesNotCountTheReceiptThatTaughtIt() throws {
        let w = try world()
        defer { w.tearDown() }
        let existing = try addRule(w.ctx)
        let payment = try pay(w.ctx, merchant: "RHC Deli 0202", learn: true)
        #expect(payment.learnedMerchant == "RHC Deli 0202")
        let learned = try w.rule("RHC Deli 0202")
        #expect(learned.hitCount == 0)
        #expect(existing.hitCount == 0)

        // 老规则同店再学一遍（什么都没变，LEARN 吞掉 `.unchanged`）：数一次，不因为学规则多数。
        try pay(w.ctx, learn: true)
        #expect(existing.hitCount == 1)
    }

    // MARK: ③ 固定账单

    private func bill(_ ctx: ModelContext, _ name: String, shop: String?, askFirst: Bool = false) throws -> RecurringTemplate {
        let tpl = RecurringTemplate(merchant: name, amount: 30, currency: "GBP", categoryName: shop,
                                    period: RecurringTemplate.periodMonthly, nextDueDate: E3Test.date(2026, 11, 10, 6, 0),
                                    isActive: true, anchorDay: 10, entryKind: nil, askFirst: askFirst)
        ctx.insert(tpl)
        try ctx.save()
        return tpl
    }

    @Test func aFixedBillWithoutAShopCountsEachPostedReceipt() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        _ = FakeStamps()
        defer { StreetEvents.reset() }
        let rule = try addRule(ctx, "RHC Subscription 0303", to: "Grocery")
        _ = try bill(ctx, "RHC Subscription 0303", shop: nil)

        // 11.10 到期，12.20 打开 App 补打 11.10 和 12.10 两期 ⇒ 两张小票 ⇒ 数 2。
        let records = try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 12, 20, 9, 0))
        #expect(records.count == 2)
        #expect(rule.hitCount == 2)
        #expect(E3Test.transactions(ctx).filter { $0.category == "Grocery" }.count == 2)
        // 再打开一次：没有新到期的 ⇒ 不数。
        #expect(try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 12, 21, 9, 0)).isEmpty)
        #expect(rule.hitCount == 2)
    }

    @Test func aFixedBillWithAShopNameOrAClosedShopRuleDoesNotCount() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        _ = FakeStamps()
        defer { StreetEvents.reset() }
        let rule = try addRule(ctx, "RHC Subscription 0303", to: "Grocery")
        // 给了店名的账单：店不是规则定的。
        _ = try bill(ctx, "RHC Subscription 0303", shop: "Fun")
        _ = try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 11, 20, 9, 0))
        #expect(rule.hitCount == 0)

        // 新建一条账单本身（`BillsEngine.add`，调了 `bankShopName`）也不数。
        _ = try BillsEngine.add(name: "RHC Subscription 0303", amount: 12, currency: "GBP", day: 15, shop: nil, context: ctx)
        #expect(rule.hitCount == 0)
    }

    @Test func anAskFirstBillCountsWhenPrinted() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        _ = FakeStamps()
        defer { StreetEvents.reset() }
        let rule = try addRule(ctx, "RHC Subscription 0303", to: "Grocery")
        let tpl = try bill(ctx, "RHC Subscription 0303", shop: nil, askFirst: true)
        #expect(try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 11, 20, 9, 0)).isEmpty)   // 先问我的不自动打
        #expect(rule.hitCount == 0)
        _ = try BillsEngine.post(tpl, amount: 31.5, context: ctx, now: E3Test.date(2026, 11, 20, 9, 5))
        #expect(rule.hitCount == 1)
    }

    // MARK: 不数的路

    @Test func previewsAndHistoryMovesDoNotCount() throws {
        let w = try world()
        defer { w.tearDown() }
        let manager = TransactionManager(context: w.ctx)
        // 先有三张小票在「吃饭」（还没有规则）。
        for amount in [3.0, 4.0, 5.0] {
            _ = try manager.save(amount: amount, currency: "GBP", merchant: Self.merchant, category: "Food")
        }
        // 再建规则：从 0 起，不回填。
        let record = try RulesEngine.set(merchant: Self.merchant, shopName: "Grocery", userDefined: true,
                                         moveHistory: true, context: w.ctx)
        #expect(record.changeKind == .moveHistory)                           // 搬走了过去那三张
        let rule = try w.rule(Self.merchant)
        #expect(rule.hitCount == 0)
        #expect(manager.ruleHistoryCandidates(for: rule, target: "Grocery").isEmpty)

        // 猜店 / 预览调多少次都不数。
        for _ in 0..<3 {
            #expect(RulesEngine.guess(merchant: Self.merchant, context: w.ctx)?.name == "Grocery")
            _ = RulesEngine.historyPreview(merchant: Self.merchant, to: try shop("Food", w.ctx), context: w.ctx)
            _ = manager.suggestCategory(for: Self.merchant)
            _ = manager.openShopRule(for: Self.merchant)
        }
        #expect(rule.hitCount == 0)
    }

    @Test func ruleThatPlacedJudgesTheFinalShop() throws {
        let w = try world()
        defer { w.tearDown() }
        let manager = TransactionManager(context: w.ctx)
        let rule = try addRule(w.ctx)
        #expect(manager.ruleThatPlaced(merchant: Self.merchant, in: "Grocery")?.id == rule.id)
        #expect(manager.ruleThatPlaced(merchant: Self.merchant, in: " grocery ")?.id == rule.id)   // 折叠键相等
        #expect(manager.ruleThatPlaced(merchant: Self.merchant, in: "日用")?.id == rule.id)          // 两边解析到同一家店
        #expect(manager.ruleThatPlaced(merchant: Self.merchant, in: "Fun") == nil)
        #expect(manager.ruleThatPlaced(merchant: Self.merchant, in: "Uncategorized") == nil)
        #expect(manager.ruleThatPlaced(merchant: "  ", in: "Grocery") == nil)
        #expect(manager.ruleThatPlaced(merchant: "RHC Other 0909", in: "Grocery") == nil)
        // 规则存的是哨兵（历史数据）= 没有规则。
        rule.category = "Uncategorized"
        try w.ctx.save()
        #expect(manager.ruleThatPlaced(merchant: Self.merchant, in: "Uncategorized") == nil)
    }

    // MARK: 撤销

    /// 撤销付款不减（现有口径：不写回执、撤销不比）。
    @Test func undoingAReceiptDoesNotTakeTheCountBack() throws {
        let w = try world()
        defer { w.tearDown() }
        let rule = try addRule(w.ctx)
        let payment = try pay(w.ctx)
        #expect(rule.hitCount == 1)
        _ = try HistoryEngine.undo(try record(payment.recordIDs[0], w), context: w.ctx)
        #expect(w.transactions.isEmpty)
        #expect(rule.hitCount == 1)
    }

    /// 改规则（改指向）→ 之后又用了几次 → 撤销这次改动：店回到改前，用过几次保留现在的数，不倒回改动时的数。
    @Test func undoingARuleEditKeepsTheCurrentCount() throws {
        let w = try world()
        defer { w.tearDown() }
        try addRule(w.ctx)
        try pay(w.ctx)
        try pay(w.ctx)
        let rule = try w.rule(Self.merchant)
        #expect(rule.hitCount == 2)

        let edit = try RulesEngine.set(merchant: Self.merchant, shopName: "Food", userDefined: true, moveHistory: false, context: w.ctx)
        #expect(edit.changeKind == .editRule)
        #expect(rule.category == "Food")
        try pay(w.ctx, shop: "Food")                                           // 改指向之后规则又用了一次
        #expect(rule.hitCount == 3)

        _ = try HistoryEngine.undo(edit, context: w.ctx)
        #expect(rule.category == "Grocery")
        #expect(rule.hitCount == 3)                                            // 不倒回快照里的 2
    }

    /// 删规则 → 撤销：重建的规则带回删之前的数（规则被删期间不存在，没有新用过）。
    @Test func undoingADeletedRuleRestoresItsCount() throws {
        let w = try world()
        defer { w.tearDown() }
        try addRule(w.ctx)
        for _ in 0..<3 { try pay(w.ctx) }
        let rule = try w.rule(Self.merchant)
        #expect(rule.hitCount == 3)
        let id = rule.id
        let deleted = try RulesEngine.delete(rule, context: w.ctx)
        #expect(w.rules.isEmpty)
        _ = try HistoryEngine.undo(deleted, context: w.ctx)
        let back = try #require(w.rules.first)
        #expect(back.id == id)
        #expect(back.hitCount == 3)
    }

    /// 关店改指向（`.patchRule(before:)`）后撤销：规则回到原来的店，数不倒。
    @Test func undoingAShopCloseKeepsTheRuleCount() throws {
        let w = try world()
        defer { w.tearDown() }
        try addRule(w.ctx)
        try pay(w.ctx)
        try pay(w.ctx)
        let rule = try w.rule(Self.merchant)
        let close = try ShopsEngine.closeShop(try shop("Grocery", w.ctx), voidLimit: true,
                                              redirectRulesTo: try shop("Food", w.ctx), context: w.ctx)
        #expect(rule.category == "Food")
        try pay(w.ctx, shop: "Food")
        #expect(rule.hitCount == 3)
        _ = try HistoryEngine.undo(close, context: w.ctx)
        #expect(rule.category == "Grocery")
        #expect(rule.hitCount == 3)
    }

    /// 快照写回的两种口径（单测直接钉）。
    @Test func ruleSnapshotAppliesWithOrWithoutTheHitCount() throws {
        let w = try world()
        defer { w.tearDown() }
        let rule = try addRule(w.ctx)
        rule.hitCount = 2
        let snapshot = RuleSnapshot(rule)
        rule.category = "Food"
        rule.hitCount = 7
        snapshot.apply(to: rule, keepingHitCount: true)
        #expect(rule.category == "Grocery")
        #expect(rule.hitCount == 7)
        snapshot.apply(to: rule)
        #expect(rule.hitCount == 2)
        // 重建（`insert(into:)`）用快照里的数。
        let ghost = RuleSnapshot(CategoryRule(merchantKeyword: "RHC Ghost 0404", category: "Food", hitCount: 5))
        #expect(ghost.insert(into: w.ctx).hitCount == 5)
    }

    // MARK: 恢复 / 导入

    /// 规则的次数 → `[商家关键词: 次数]`。
    private func counts(_ ctx: ModelContext) throws -> [String: Int] {
        try ctx.fetch(FetchDescriptor<CategoryRule>()).reduce(into: [:]) { $0[$1.merchantKeyword] = $1.hitCount }
    }

    /// 恢复 / 导入不给规则加数：恢复出来每条规则的次数 = 备份里的数 —— 包括备份里有一张商家恰好命中规则、店也是规则指的店的小票
    /// （这张小票是被导进来的，不是新记的：「用过」不加）。三条路：换整本账（`ImportEngine.importBackup`）、`ExportEngine.restore`、
    /// 重建那条路用的 `restoreVerified(postsEvents: false)`。
    @Test func restoringABackupBringsBackItsCountsAndNeverCountsAnything() throws {
        let w = try world()
        defer { w.tearDown() }
        let bakery = try addRule(w.ctx)                                   // RHC Bakery 0101 → Grocery
        let cafe = try addRule(w.ctx, "RHC Cafe 0102")
        bakery.hitCount = 5
        cafe.hitCount = 0                                                 // 从 0 数起、没用过的那条
        try E6Test.receipt(w.ctx, amount: 4.5, merchant: Self.merchant, shop: "Grocery")   // 商家命中规则、店也是规则指的店
        #expect(TransactionManager(context: w.ctx).ruleThatPlaced(merchant: Self.merchant, in: "Grocery")?.id == bakery.id)
        try w.ctx.save()
        let data = try ExportEngine.backupJSON(context: w.ctx)
        #expect(String(decoding: data, as: UTF8.self).contains("\"hitCount\":5"))
        let inBackup = ["RHC Bakery 0101": 5, "RHC Cafe 0102": 0]
        #expect(try counts(w.ctx) == inBackup)

        func driftAgain() throws {
            for rule in try w.ctx.fetch(FetchDescriptor<CategoryRule>()) { rule.hitCount = 9 }   // 手机上之后用了很多次
            let extra = try addRule(w.ctx, "RHC Extra 0103")                                    // 备份里没有的规则
            extra.hitCount = 3
            try w.ctx.save()
        }

        // ① 换整本账
        try driftAgain()
        _ = try ImportEngine.importBackup(data, context: w.ctx)
        #expect(try counts(w.ctx) == inBackup)
        #expect(E6Test.transactions(w.ctx).filter { $0.merchant == Self.merchant }.count == 1)   // 命中规则的那张小票带进来了，次数还是 5

        // ② ExportEngine.restore（`ImportEngine` 底下那一层）
        try driftAgain()
        _ = try ExportEngine.restore(from: data, context: w.ctx)
        #expect(try counts(w.ctx) == inBackup)

        // ③ 重建用的口子（不发事件）
        try driftAgain()
        _ = try ExportEngine.restoreVerified(try ExportEngine.decodeBackup(data), context: w.ctx, postsEvents: false)
        #expect(try counts(w.ctx) == inBackup)
    }
}

// MARK: - 掌柜「记一笔」的草稿（没联网那条路；`ClosedShopRuleTests` 里那份是 private，这里另抄一份）

/// 没联网那条路的纯规则模型，只多一件事：`sentence` 把商户填上、再过 `applyingCategoryRule`
/// —— 像真模型那样走到「规则预填 `lsd.category`」那一支。
@MainActor
private struct RuleHitNamingModel: KeeperModelPort {
    let merchant: String
    private let base = RulesOnlyKeeperModel()

    init(merchant: String) { self.merchant = merchant }

    func route(_ text: String, names: [String], runtime: AssistantRouterRules.RuntimeNames) async -> AssistantRoute {
        await base.route(text, names: names, runtime: runtime)
    }

    func sentence(_ text: String, manager: TransactionManager, homeCurrency: String) async throws -> LedgerSentenceDraft {
        var draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: manager.getAllCategoryNames(),
                                                currencies: manager.recentCurrencies(limit: 6), accounts: [], homeCurrency: homeCurrency)
        draft.merchant = merchant
        return LedgerSentenceExtractor.applyingCategoryRule(to: draft, manager: manager)
    }

    func query(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerQuery {
        try await base.query(text, manager: manager, today: today)
    }

    func edit(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerEditRequest {
        try await base.edit(text, manager: manager, today: today)
    }

    func capability(_ text: String, allKeys: [String], runtime: AssistantRouterRules.RuntimeNames) async -> String? {
        await base.capability(text, allKeys: allKeys, runtime: runtime)
    }
}
