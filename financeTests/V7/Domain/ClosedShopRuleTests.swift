//
//  ClosedShopRuleTests.swift
//  financeTests · v7 · 下一版五件小事之一（docs/v7/POST-1.0.md 7.9；RULINGS H5-150）：
//  商家规则指向一家**已经关掉的店**时，凡是「按规则自动定店」的地方都当这条规则没命中（规则本身一律不动：不删、不改指向）。
//
//  钉的是：
//   ① `suggestCategory` / `openShopRule`：指向关着的店 ⇒ 没命中、保存时落「没分类」（屏上「其他」）；指向开着的店照旧命中；关店后再开 ⇒ 规则又生效；
//      解析不到店的规则（1.0 留下的自由分类名）照旧命中；`matchingRule` 本身不变（规则管理页 / 导入冲突 / upsert 靠它看见全部规则）；
//   ② 银行 / 固定账单没给店名那条路（`bankShopName`）也跟着；
//   ③ 截图记账的预填（`SmartLedgerImageIntent.ruleDefaultCategory`）；
//   ④ 一句话记账的预填（`TransactionManager.clearingClosedShopRule`，补在 `LogSentenceIntent` 拿到草稿之后）；
//   ⑤ 刷卡记账：规则指向关着的店 ⇒ 存成「其他」⇒ `WalletShopPicker` 照 11-18 的流程去问 AI（不再是 `.ruleHit`）；
//      问到了写「掌柜学的」规则时撞上你定的规则照旧不覆盖（`RulesEngine.set` → `userRuleExists`），掌柜学的那条则被改指向新店。
//  内存库 + 默认九家店。⚠️ 商家名一律「品类名 + 编号」的假名，不用真连锁店名。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct ClosedShopRuleTests {

    private static let merchant = "BAKERY STALL 0712"

    // MARK: 世界

    /// 内存容器 + 当前 schema（与生产同一份定义），播默认九家（含「其他」）。
    private func makeContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let ctx = ModelContext(container)
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: ctx)
        try ctx.save()
        return ctx
    }

    /// 一条规则：Bakery Stall → `shop`（默认「日用」Grocery）。
    @discardableResult
    private func addRule(_ ctx: ModelContext, to shop: String = "Grocery", userDefined: Bool = true) throws -> CategoryRule {
        let rule = CategoryRule(merchantKeyword: "Bakery Stall", category: shop, isUserDefined: userDefined)
        ctx.insert(rule)
        try ctx.save()
        return rule
    }

    private func shop(_ name: String, _ ctx: ModelContext) throws -> TransactionCategory {
        try #require(ShopNaming.resolve(name, context: ctx))
    }

    /// 关店走真的那一条（34 屏 → `ShopsEngine.closeShop`），没给新去处（`redirectRulesTo: nil`）= 指向它的规则原样留着。
    private func closeShopNamed(_ name: String, _ ctx: ModelContext) throws {
        try ShopsEngine.closeShop(try shop(name, ctx), voidLimit: true, redirectRulesTo: nil, context: ctx)
    }

    private func allRules(_ ctx: ModelContext) throws -> [CategoryRule] {
        try ctx.fetch(FetchDescriptor<CategoryRule>())
    }

    // MARK: ① suggestCategory / openShopRule

    /// 规则指向关着的店 ⇒ 当没命中：`suggestCategory` 落「没分类」、`save` 不带分类时存成哨兵（屏上「其他」）；规则一条没动，`matchingRule` 照旧看得见它。
    @Test func aRuleAtAClosedShopIsNotAHit() throws {
        let ctx = try makeContext()
        let rule = try addRule(ctx)
        let manager = TransactionManager(context: ctx)
        try closeShopNamed("Grocery", ctx)

        #expect(manager.matchingRule(for: Self.merchant)?.id == rule.id, "matchingRule 不变：规则管理页、导入冲突、upsert 靠它看见全部规则")
        #expect(manager.openShopRule(for: Self.merchant) == nil)
        #expect(manager.suggestCategory(for: Self.merchant) == "Uncategorized")

        let tx = try manager.saveTransaction(amount: 4.5, currency: "GBP", merchant: Self.merchant)
        #expect(tx.category == "Uncategorized")
        #expect(ShopNaming.displayName(canonical: tx.category, lang: "zh-Hans") == "其他")

        let rules = try allRules(ctx)
        #expect(rules.count == 1, "规则不删")
        #expect(rules.first?.category == "Grocery", "规则不改指向")
        #expect(rules.first?.isUserDefined == true)
        #expect(ShopsEngine.closedShops(context: ctx).map(\.name) == ["Grocery"])
    }

    /// 指向开着的店照旧命中（改动前后一样）。
    @Test func aRuleAtAnOpenShopStillHits() throws {
        let ctx = try makeContext()
        let rule = try addRule(ctx)
        let manager = TransactionManager(context: ctx)

        #expect(manager.openShopRule(for: Self.merchant)?.id == rule.id)
        #expect(manager.suggestCategory(for: Self.merchant) == "Grocery")
        let tx = try manager.saveTransaction(amount: 4.5, currency: "GBP", merchant: Self.merchant)
        #expect(tx.category == "Grocery")
    }

    /// 关店后再开 ⇒ 规则又生效（规则一直在，没被动过）。
    @Test func reopeningTheShopBringsTheRuleBack() throws {
        let ctx = try makeContext()
        try addRule(ctx)
        let manager = TransactionManager(context: ctx)

        try closeShopNamed("Grocery", ctx)
        #expect(manager.suggestCategory(for: Self.merchant) == "Uncategorized")
        let whileClosed = try manager.saveTransaction(amount: 4.5, currency: "GBP", merchant: Self.merchant)
        #expect(whileClosed.category == "Uncategorized")

        try ShopsEngine.reopen(try shop("Grocery", ctx), context: ctx)
        #expect(manager.suggestCategory(for: Self.merchant) == "Grocery")
        let afterReopen = try manager.saveTransaction(amount: 7.2, currency: "GBP", merchant: Self.merchant)
        #expect(afterReopen.category == "Grocery")
    }

    /// 规则存的名字解析不到任何一家店（1.0 留下的自由分类名）⇒ 老行为不变，照旧命中。
    @Test func aRuleWhoseShopCannotBeResolvedKeepsHitting() throws {
        let ctx = try makeContext()
        try addRule(ctx, to: "Legacy Bucket")
        let manager = TransactionManager(context: ctx)

        #expect(manager.namesClosedShop("Legacy Bucket") == false)
        #expect(manager.openShopRule(for: Self.merchant) != nil)
        #expect(manager.suggestCategory(for: Self.merchant) == "Legacy Bucket")
    }

    /// 用户自己点名的分类不受影响：保存时传了分类 ⇒ 不查规则。
    @Test func anExplicitCategoryIsUntouched() throws {
        let ctx = try makeContext()
        try addRule(ctx)
        let manager = TransactionManager(context: ctx)
        try closeShopNamed("Grocery", ctx)

        let tx = try manager.saveTransaction(amount: 4.5, currency: "GBP", merchant: Self.merchant, category: "Fun")
        #expect(tx.category == "Fun")
    }

    // MARK: ② 银行 / 固定账单没给店名

    @Test func aBankReceiptWithoutAShopNameFollowsTheSameRule() throws {
        let ctx = try makeContext()
        try addRule(ctx)
        let manager = TransactionManager(context: ctx)
        #expect(manager.bankShopName(nil, merchant: Self.merchant) == "Grocery")

        try closeShopNamed("Grocery", ctx)
        #expect(manager.bankShopName(nil, merchant: Self.merchant) == "Other", "落「其他」，不进关着的店")
    }

    // MARK: ③ 截图记账的预填

    @Test func theScreenshotPrefillSkipsAClosedShop() throws {
        let ctx = try makeContext()
        let rule = try addRule(ctx)
        let manager = TransactionManager(context: ctx)
        #expect(SmartLedgerImageIntent.ruleDefaultCategory(for: Self.merchant, manager: manager) == "Grocery")

        try closeShopNamed("Grocery", ctx)
        #expect(SmartLedgerImageIntent.ruleDefaultCategory(for: Self.merchant, manager: manager) == nil, "确认框不预填那家关着的店")

        // 老行为：规则存的是哨兵 "Uncategorized"（历史数据）照旧按「没有规则」处理。
        rule.category = "Uncategorized"
        try ctx.save()
        #expect(SmartLedgerImageIntent.ruleDefaultCategory(for: Self.merchant, manager: manager) == nil)
    }

    // MARK: ④ 一句话记账的预填

    /// 抽取那一步（`LedgerSentenceExtractor.applyingCategoryRule`，`finance/Services/`，没改）照旧把规则指向的店预填上；
    /// `LogSentenceIntent` 拿到草稿之后补的那一道把它清掉（分类 nil、证据「没证据」），之后确认框不印那家店、保存落「其他」。
    @Test func theSentenceDraftDropsAClosedShopRule() throws {
        let ctx = try makeContext()
        try addRule(ctx)
        let manager = TransactionManager(context: ctx)
        try closeShopNamed("Grocery", ctx)

        let draft = LedgerSentenceDraft(merchant: Self.merchant, amount: 4.5, amountCandidateCount: 1, currency: "GBP")
        let ruled = LedgerSentenceExtractor.applyingCategoryRule(to: draft, manager: manager)
        #expect(ruled.category == "Grocery", "抽取那一步没改：照旧预填规则指向的店（这就是补丁要清的东西）")
        #expect(ruled.categoryEvidence == .merchantRule)

        let cleared = manager.clearingClosedShopRule(in: ruled)
        #expect(cleared.category == nil)
        #expect(cleared.categoryEvidence == .noEvidence)
        #expect(cleared.merchant == ruled.merchant && cleared.amount == ruled.amount && cleared.currency == ruled.currency, "别的格一个没动")

        // 确认框：补丁之前印着关着的店，之后不印。
        #expect(LogSentenceIntent.summaryText(ruled, lang: "en").contains("Grocery"))
        #expect(!LogSentenceIntent.summaryText(cleared, lang: "en").contains("Grocery"))

        // 保存：与 `LogSentenceIntent` 同一个调用形状（草稿折成 `TransactionDraft`、`rule: .none`）⇒ 落「其他」。
        let outcome = try TransactionSharedLogic.saveAndFinish(draft: cleared.transactionDraft(today: Date()), rule: .none,
                                                               context: ctx, isAutoRecord: false, categoryIsExplicit: false)
        #expect(outcome.transaction.category == "Uncategorized")
    }

    /// 补丁清「规则给的或模型挑的、而且那家店关着」的那两种：指向开着的店、用户自己点名的分类、没有分类的都原样。
    @Test func theSentencePatchLeavesEverythingElseAlone() throws {
        let ctx = try makeContext()
        try addRule(ctx)
        let manager = TransactionManager(context: ctx)

        let draft = LedgerSentenceDraft(merchant: Self.merchant, amount: 4.5, amountCandidateCount: 1, currency: "GBP")
        let openRuled = LedgerSentenceExtractor.applyingCategoryRule(to: draft, manager: manager)
        #expect(openRuled.category == "Grocery")
        #expect(manager.clearingClosedShopRule(in: openRuled) == openRuled, "指向开着的店：原样")

        try closeShopNamed("Grocery", ctx)
        let named = LedgerSentenceDraft(merchant: Self.merchant, amount: 4.5, amountCandidateCount: 1, currency: "GBP",
                                        category: "Grocery", categoryWasUserSelected: true, categoryEvidence: .userText)
        #expect(manager.clearingClosedShopRule(in: named) == named, "用户自己点名的分类：原样")
        // 2026-12-15：模型自己挑的（没有规则证据）、而且指向关着的店 ⇒ 现在也清（给模型的名单里关着的店也在，挑中了等于悄悄记进收起来的店）。
        let modelGuess = LedgerSentenceDraft(merchant: Self.merchant, amount: 4.5, amountCandidateCount: 1, currency: "GBP",
                                             category: "Grocery", categoryEvidence: .noEvidence)
        let clearedGuess = manager.clearingClosedShopRule(in: modelGuess)
        #expect(clearedGuess.category == nil && clearedGuess.categoryEvidence == .noEvidence, "模型挑的关着的店：清掉")
        #expect(clearedGuess.merchant == modelGuess.merchant && clearedGuess.amount == modelGuess.amount, "别的格一个没动")
        // 模型挑的是开着的店 / 自由分类名（解析不到店）/ 没分类：原样。
        let openGuess = LedgerSentenceDraft(merchant: Self.merchant, amount: 4.5, amountCandidateCount: 1, currency: "GBP",
                                            category: "Dining", categoryEvidence: .noEvidence)
        #expect(manager.clearingClosedShopRule(in: openGuess) == openGuess, "模型挑的开着的店：原样")
        let freeName = LedgerSentenceDraft(merchant: Self.merchant, amount: 4.5, amountCandidateCount: 1, currency: "GBP",
                                           category: "No Such Shop 0712", categoryEvidence: .noEvidence)
        #expect(manager.clearingClosedShopRule(in: freeName) == freeName, "解析不到店：原样")
        let none = LedgerSentenceDraft(merchant: Self.merchant, amount: 4.5, amountCandidateCount: 1, currency: "GBP")
        #expect(manager.clearingClosedShopRule(in: none) == none, "没分类：原样")
    }

    /// 截图记账手机模型那条路（`SmartLedgerImageIntent.land`）同一个毛病、同法修：模型挑的店关着 ⇒ 退回「没分类」哨兵；别的原样。
    @Test func theScreenshotModelPickOfAClosedShopFallsBackToNoCategory() throws {
        let ctx = try makeContext()
        let manager = TransactionManager(context: ctx)
        try closeShopNamed("Grocery", ctx)
        #expect(SmartLedgerImageIntent.categoryUnlessClosedShop("Grocery", manager: manager) == "Uncategorized")
        #expect(SmartLedgerImageIntent.categoryUnlessClosedShop("Dining", manager: manager) == "Dining", "开着的店：原样")
        #expect(SmartLedgerImageIntent.categoryUnlessClosedShop("Uncategorized", manager: manager) == "Uncategorized")
        #expect(SmartLedgerImageIntent.categoryUnlessClosedShop("No Such Shop 0712", manager: manager) == "No Such Shop 0712", "解析不到店：原样")
    }

    // MARK: ⑤ 刷卡记账

    /// 刷卡那条路保存这一步一个字没改：规则指向关着的店 ⇒ 存成「其他」⇒ `WalletShopPicker` 不再认「规则命中」、照 11-18 的流程去问 AI。
    /// 云端挑了开着的店：小票挪过去；撞上你定的那条规则（指向关着的店）照旧不覆盖（`userRuleExists`），规则原样。
    @Test func aWalletReceiptWithAUserRuleAtAClosedShopAsksTheModel() async throws {
        let ctx = try makeContext()
        try addRule(ctx, userDefined: true)
        try closeShopNamed("Grocery", ctx)
        let transport = ScriptedAssistantTransport([ScriptedAssistantTransport.text(#"{"shop": "Fun"}"#)])

        let saved = try saveWallet(ctx)
        #expect(saved.transaction.category == "Uncategorized", "保存那一步：规则没命中 ⇒ 其他")
        let result = await picker(ctx, transport: transport).assign(saved)

        #expect(result.outcome == .cloudPicked, "不是 .ruleHit：会去问 AI")
        #expect(transport.requests.count == 1)
        #expect(result.movedTo == "Fun")
        #expect(saved.transaction.category == "Fun")
        #expect(result.learnedRule == false, "你定的规则不被掌柜学的覆盖")
        let rules = try allRules(ctx)
        #expect(rules.count == 1)
        #expect(rules.first?.category == "Grocery", "你定的规则原样指着关着的店")
        #expect(rules.first?.isUserDefined == true)

        // `RulesEngine.set` 本身的结论：同商家已有一条你定的、指向别家店的规则 ⇒ 掌柜学的写不进去。
        let fun = try shop("Fun", ctx)
        #expect(throws: RulesEngine.RuleError.userRuleExists(merchant: "Bakery Stall", shop: "Grocery")) {
            try RulesEngine.set(merchant: Self.merchant, shop: fun, userDefined: false, moveHistory: false, actor: .keeper, context: ctx)
        }
    }

    /// 那条指向关着的店的规则是「掌柜学的」（不是你定的）：问到了之后它被改指向新店（`RulesEngine.set` 的老行为），下次就是规则命中、不再问。
    @Test func aKeeperLearnedRuleAtAClosedShopHealsAfterTheModelPicks() async throws {
        let ctx = try makeContext()
        try addRule(ctx, userDefined: false)
        try closeShopNamed("Grocery", ctx)
        let transport = ScriptedAssistantTransport([ScriptedAssistantTransport.text(#"{"shop": "Fun"}"#)])

        let result = await picker(ctx, transport: transport).assign(try saveWallet(ctx))
        #expect(result.outcome == .cloudPicked)
        #expect(result.learnedRule == true)
        let rules = try allRules(ctx)
        #expect(rules.count == 1)
        #expect(rules.first?.category == "Fun")

        // 下一张同商家的小票（金额不同、越过 60 秒幂等）：规则命中、不再问。
        let second = try saveWallet(ctx, amount: "£12.00")
        #expect(second.transaction.category == "Fun")
        let again = await picker(ctx, transport: transport).assign(second)
        #expect(again.outcome == .ruleHit)
        #expect(transport.requests.count == 1)
    }

    // MARK: 刷卡的件

    /// 刷卡自动化保存那一步的固定调用形状（与 `WSWalletShopPickerTests` 同一个：规则恒 `.none`、isAutoRecord、非显式分类）。
    private func saveWallet(_ ctx: ModelContext, amount: String = "£47.31") throws -> TransactionManager.SaveOutcome {
        let draft = try LogWalletTransactionIntent.makeDraft(amount: amount, merchant: Self.merchant, card: nil, date: nil,
                                                             currency: nil, homeCurrency: "GBP")
        return try TransactionSharedLogic.saveAndFinish(draft: draft, rule: .none, context: ctx,
                                                        isAutoRecord: true, categoryIsExplicit: false)
    }

    /// 手机模型这一跳挑「Food」（这几条测试里云端都答了，用不上它；给个不会误中「Fun」的答案）。
    private func picker(_ ctx: ModelContext, transport: any AssistantTransport) -> WalletShopPicker {
        WalletShopPicker(context: ctx,
                         transport: transport,
                         cloudPermitted: { true },
                         deviceReady: { true },
                         devicePick: { _, _ in "Food" },
                         isDegraded: { false },
                         cloudDeadline: 5,
                         deviceDeadline: 5)
    }
}

// MARK: - 掌柜「记一笔」的草稿（KeeperEngine.makeDraft 定店那一串）

/// 没联网那条路的纯规则模型，只多一件事：`sentence` 把商户（和可选的模型猜的分类）填上、再过 `applyingCategoryRule`
/// —— 像真模型那样走到「规则预填 `lsd.category`」那一支（`RulesOnlyKeeperModel` 的 `sentence` 不填商户，走不到）。
@MainActor
private struct NamingKeeperModel: KeeperModelPort {
    let merchant: String
    let category: String?
    private let base = RulesOnlyKeeperModel()

    init(merchant: String, category: String? = nil) {
        self.merchant = merchant
        self.category = category
    }

    func route(_ text: String, names: [String], runtime: AssistantRouterRules.RuntimeNames) async -> AssistantRoute {
        await base.route(text, names: names, runtime: runtime)
    }

    func sentence(_ text: String, manager: TransactionManager, homeCurrency: String) async throws -> LedgerSentenceDraft {
        var draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: manager.getAllCategoryNames(),
                                                currencies: manager.recentCurrencies(limit: 6), accounts: [], homeCurrency: homeCurrency)
        draft.merchant = merchant
        if let category { draft.category = category }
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

/// 下一版 · POST-1.0 7.9（题 105）：掌柜「记一笔」的草稿不再停在关着的店上。猜出来的几步（规则 / 模型猜的分类 / 历史）解析出的店关着 ⇒ 当没猜到、接着往下；
/// 全落空 = 没有店（卡上照旧让他挑）；用户点名的几步不动（那几行没改，这里不另写）。夹具 = 稿图数据集（有一家关着的「宠物」、星巴克 → 咖啡的规则和小票）。
@Suite(.v7Serial) @MainActor
struct ClosedShopKeeperDraftTests {

    private func engine(_ w: KeeperWorld, merchant: String, category: String? = nil) -> KeeperEngine {
        KeeperEngine(model: NamingKeeperModel(merchant: merchant, category: category), actions: w.spy,
                     readiness: { true }, clock: { MockupFixture.now }, lang: { "zh-Hans" })
    }

    private func closedShop(_ w: KeeperWorld) throws -> TransactionCategory {
        try #require(ShopsEngine.closedShops(context: w.context).first)
    }

    private func rule(_ keyword: String, _ w: KeeperWorld) throws -> CategoryRule {
        try #require(((try? w.context.fetch(FetchDescriptor<CategoryRule>())) ?? []).first { $0.merchantKeyword == keyword })
    }

    private func draft(_ out: KeeperOutcome) -> ReceiptDraft? {
        guard let d = out.draft else { Issue.record("不是草稿：\(out.shape)"); return nil }
        return d
    }

    /// 这家商家的小票，最近的在前（`historyShop` 的口径：同名折叠、不含进账 / 借还）。
    private func receipts(of merchant: String, _ w: KeeperWorld) throws -> [Transaction] {
        let rows = try w.context.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)]))
        return rows.filter { ShopNaming.foldKey($0.merchant) == ShopNaming.foldKey(merchant) && $0.entryKind == nil }
    }

    /// 规则指向关着的店、历史（最近一张）在开着的店 ⇒ 草稿落历史那家，不再是关着的那家。
    @Test func aClosedShopRuleFallsThroughToTheHistoryShop() async throws {
        let w = try KeeperWorld()
        let closed = try closedShop(w)
        try rule("星巴克", w).category = closed.name
        try w.context.save()
        let historyName = try #require(KeeperFacts.historyShop(merchant: "星巴克", context: w.context))
        let history = try #require(ShopNaming.resolve(historyName, context: w.context))
        try #require(!history.isClosed, "夹具前提：星巴克最近一张小票在开着的店里")

        let out = await engine(w, merchant: "星巴克").handle("星巴克 32", context: w.context)
        guard let d = draft(out) else { return }
        #expect(d.shopName == history.name)
        #expect(d.shopName != closed.name)
    }

    /// 规则指向开着的店照旧赢（压过历史）。
    @Test func anOpenShopRuleStillWinsInTheKeeperDraft() async throws {
        let w = try KeeperWorld()
        try rule("星巴克", w).category = "Food"
        try w.context.save()

        let out = await engine(w, merchant: "星巴克").handle("星巴克 32", context: w.context)
        guard let d = draft(out) else { return }
        #expect(d.shopName == "Food")
    }

    /// 规则指向关着的店、这家商家没有历史 ⇒ 草稿没有店（卡上让他挑；以前停在关着的店上）。
    @Test func aClosedShopRuleWithNoHistoryLeavesTheDraftWithoutAShop() async throws {
        let w = try KeeperWorld()
        let closed = try closedShop(w)
        w.context.insert(CategoryRule(merchantKeyword: "Bakery Stall", category: closed.name, isUserDefined: true))
        try w.context.save()
        #expect(KeeperFacts.historyShop(merchant: "Bakery Stall", context: w.context) == nil, "夹具前提：没有历史")

        let out = await engine(w, merchant: "Bakery Stall").handle("星巴克 32", context: w.context)
        guard let d = draft(out) else { return }
        #expect(d.merchant == "Bakery Stall")
        #expect(d.shopName == nil)
        #expect(d.shopID == nil)
    }

    /// 规则和历史（最近一张）都指向关着的店 ⇒ 草稿没有店。更早的、在开着的店里的小票不算（`historyShop` 只看最近一张，照它的老口径）。
    @Test func aClosedShopInTheHistoryIsSkippedToo() async throws {
        let w = try KeeperWorld()
        let closed = try closedShop(w)
        try rule("星巴克", w).category = closed.name
        let rows = try receipts(of: "星巴克", w)
        try #require(rows.count >= 2, "夹具前提：星巴克至少两张小票")
        let latest = try #require(rows.first)
        latest.category = closed.name
        try w.context.save()
        #expect(KeeperFacts.historyShop(merchant: "星巴克", context: w.context) == closed.name, "夹具前提：最近一张在关着的店里")

        let out = await engine(w, merchant: "星巴克").handle("星巴克 32", context: w.context)
        guard let d = draft(out) else { return }
        #expect(d.shopName == nil)
        #expect(d.shopID == nil)
    }

    /// 模型猜的分类（没有规则证据）指向关着的店 ⇒ 同样当没猜到。
    @Test func aClosedShopTheModelGuessedIsSkipped() async throws {
        let w = try KeeperWorld()
        let closed = try closedShop(w)

        let out = await engine(w, merchant: "Bakery Stall", category: closed.name).handle("星巴克 32", context: w.context)
        guard let d = draft(out) else { return }
        #expect(d.shopName == nil)
        #expect(d.shopID == nil)
    }
}
