//
//  NoAIFallbackCategoryTests.swift
//  financeTests
//
//  **AI 不可用那条路上，分类最后落到哪里** —— 把它钉成可证伪的断言。
//
//  为什么需要这个文件（R-AG / G2）：上架审核备注第 4 节要改成
//  「the category is filled from a built-in list of common UK merchants」，
//  而这句话的真假**全仓没有任何一条测试在管**。判据散在三处、谁都只管自己那一段：
//    · `DraftAuditTests` 管 `heuristicDraft` 抠得出金额；
//    · `MerchantPrefixMismatchTests` 管规则表的三级匹配不误伤；
//    · 没有任何一条把「AI 失败 → 草稿 → 落库」串起来看分类。
//  于是「内置商户表」这句文案可以在文档里活很久而代码里根本没有那张表。
//
//  ⚠️⚠️ **本文件断言的是「B6 兜底分类表**未**落地」这个现状**，不是在给它背书。
//     B6（`docs/uk-launch-parity.md` §1 裁定表 / §2 W2）真的落地那天，
//     `noBuiltInMerchantTableExists` 会**当场变红** —— 那正是它的职责：
//     强制「实现」与「审核备注那句话」同一次改动里一起动，⛔ 不许只改一边。
//     落地后请把该条改成「命中内置表、且返回值是库内真实分类」，别删掉它。
//
//  端到端口径（`SmartLedgerImageIntent.perform` 的 AI 失败分支逐段同构）：
//    ① `analyzer.analyze` 抛 `LedgerIntentError`（模型没就绪 / 护栏 / 超长，
//       四种不可用原因全部映射成它，见 `TransactionAIAnalyzer:40/43/46/53`）
//    ② `catch` → `DraftAudit.heuristicDraft(ocrText:fallbackCurrency:)`
//    ③ `manager.matchingRule(for:)` 没命中 ⇒ 草稿分类原样
//    ④ `DraftAudit.audit(aiFailed: true)` ⇒ Tier 2 + 分类格亮点
//    ⑤ 用户确认 → `TransactionManager.save`
//  ⛔ 这条路**不能靠模拟器实跑**：本机模拟器继承宿主的端侧模型，造不出一台没有
//     Apple Intelligence 的机器（scheme 里的 Simulated Availability 只能在 Xcode UI
//     里设，命令行 `xcodebuild test` 传不进去）。所以直测代码路径，见上面五步。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
private func makeManager(language: String) throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    let context = ModelContext(container)
    // 走真正的首启播种入口，别在测试里另铺一份分类 —— 「内置表返回值必须是库内真实分类」那条红线的成败
    // 正取决于这批名字。v7（P0-C1）起播种名是九家默认店的**规范英文名**（与语言无关，见 `seededCategoryNamesAreCanonical`）。
    try TransactionManager.seedDefaultCategoriesIfEmpty(context: context, language: language)
    return TransactionManager(context: context)
}

/// 一张普通的英国超市小票（版面 OCR 之后的形态）。
/// 日期刻意用**过去**的一天：`TransactionDraft.parseAIDate` 会拒掉未来日期，
/// 拿「今天」当样本会让这条测试在跨零点时变成掷骰子。
private let tescoReceipt = """
TESCO STORES 3421
Camden High St, London NW1
Meal Deal 3.90
Semi Skimmed Milk 1.15
TOTAL £12.40
VISA DEBIT
14/03/2026
"""

@MainActor
@Suite("AI 不可用：分类落到哪里")
struct NoAIFallbackCategoryTests {

    // MARK: ② 启发式草稿本身

    /// `heuristicDraft` 抠得出金额/币种/日期/商户，**唯独分类是写死的哨兵值**。
    /// 这四格的真假直接决定审核备注第 4 节那句话能写成什么样。
    @Test("启发式草稿：金额币种日期商户都有，分类写死 Uncategorized")
    func heuristicDraftFillsEverythingButCategory() {
        let draft = DraftAudit.heuristicDraft(ocrText: tescoReceipt, fallbackCurrency: "GBP")

        #expect(draft.amount == 12.40)
        #expect(draft.currency == "GBP")
        #expect(TransactionManager.normalizeMerchant(draft.merchant) == "tesco stores")

        let ymd = Calendar.current.dateComponents([.year, .month, .day], from: draft.date)
        #expect(ymd.year == 2026 && ymd.month == 3 && ymd.day == 14)

        // 这一格是哨兵，不是推断结果 —— 来源见 `DraftAudit.heuristicDraft` 的
        // `categoryName: "Uncategorized"`。
        #expect(draft.categoryName == "Uncategorized")
    }

    // MARK: ③ 规则查询这一级到底有没有内置表

    /// **审核备注那句话的证伪器。** 一本刚播完种、用户还没建过任何规则的账
    /// （＝审核员手里那台机器的状态），拿全英国最常见的一批店去问 `suggestCategory`：
    /// 今天**一条都命中不到**。
    ///
    /// ⚠️ B6 落地后这条必红。红了就照文件头的交代改它 + 同一次改审核备注，⛔ 别删。
    @Test("库里没有内置商户表：常见英国商户全部落回 Uncategorized")
    func noBuiltInMerchantTableExists() throws {
        let m = try makeManager(language: "en")

        let commonUKMerchants = [
            "TESCO STORES 3421", "SAINSBURY'S 4021", "Waitrose Marylebone",
            "GREGGS 1102", "Pret A Manger", "Boots", "COSTA COFFEE 88",
            "TFL TRAVEL CH", "Lidl GB London", "ALDI STORES",
        ]
        for name in commonUKMerchants {
            #expect(m.suggestCategory(for: name) == "Uncategorized",
                    "「\(name)」命中了什么？规则表是空的，只可能是内置表 —— 那 B6 已落地，请按文件头改测")
        }
    }

    /// 1.0（§3-13，`docs/uk-launch-parity.md`）：播种名是本地化显示名，中英两套七个名字零重合 ⇒
    /// 硬编码英文名的内置表在中文账本上一个值都对不上。
    /// ⭐ v7 把这块地基翻过来了（P0-C1，DATA-NOTES ⑥ / `ShopNaming` 文件头）：库里**一律存规范英文名**
    /// （九家默认店，与 `systemKey` 一一对应、与语言无关），屏上印什么由 `ShopNaming.displayName` 按语言翻。
    /// ⇒ 一张返回规范名的内置表在两种语言的账本上都是「库内真实分类」；中英分开的只剩显示那一层。
    /// 这条测的是**纯函数**，与 B6 做不做无关，是给实装者的地基约束。
    @Test("播种名是规范英文名、与语言无关；中英只在显示那一层分开")
    func seededCategoryNamesAreCanonical() {
        let en = TransactionManager.defaultCategoryNames(language: "en")
        let zh = TransactionManager.defaultCategoryNames(language: "zh-Hans")
        #expect(en == zh)
        #expect(en == DefaultShops.canonicalNames)
        #expect(en.count == 9)
        let shownEN = en.map { ShopNaming.displayName(canonical: $0, lang: "en") }
        let shownZH = en.map { ShopNaming.displayName(canonical: $0, lang: "zh-Hans") }
        #expect(shownEN == en)
        #expect(shownZH == ["咖啡", "吃饭", "日用", "出行", "买买", "玩乐", "房子", "订阅", "其他"])
        #expect(Set(shownEN).intersection(Set(shownZH)).isEmpty)
    }

    // MARK: ④ 确认卡片上用户看见什么

    /// AI 失败时卡片是 Tier 2、分类格亮点，候选是**这本账里已有的分类**
    /// （`categoryCandidates` 把哨兵 `Uncategorized` 过滤掉，再摊开 `known`）。
    /// 这就是「无 AI 机上分类到底怎么填」的真实答案：**用户点一下自己的分类**。
    /// ⚠️ v7：默认店是九家，而候选封顶 8 个（`DraftAudit.categoryCandidates` 末尾的 `prefix(8)`）⇒
    ///    按名字排的第九家（Travel / 出行）挤不进可点候选。这里钉的是现状（T-NOTES 记为发现，改不改归保留服务的主人）。
    @Test("AI 失败：Tier 2 + 分类亮点 + 候选是库里的店（封顶 8 个）")
    func failedAICardOffersTheUsersOwnCategories() throws {
        let m = try makeManager(language: "en")
        let draft = DraftAudit.heuristicDraft(ocrText: tescoReceipt, fallbackCurrency: "GBP")
        let known = m.getAllCategoryNames()

        let audit = DraftAudit.audit(draft: draft,
                                     ocrText: tescoReceipt,
                                     knownCategories: known,
                                     ruleSuggestion: m.matchingRule(for: draft.merchant)?.category,
                                     aiCategory: nil,      // intent 层在 aiFailure 时传 nil
                                     aiFailed: true)

        #expect(audit.tier == .two)
        #expect(audit.isFlagged(.category))
        #expect(known.count == 9)
        #expect(audit.candidates(.category).map(\.value) == Array(known.prefix(9)))   // v7 默认九家店，封顶 8 → 9（T-NOTES ⑤-4）
        // 哨兵不许出现在可点候选里 —— 点它等于什么都没选。
        #expect(!audit.candidates(.category).contains { $0.value == "Uncategorized" })
    }

    // MARK: ⑤ 落库

    /// **端到端**：AI 失败的草稿原样确认下去，库里那一笔的分类就是 `Uncategorized`，
    /// 而且**不会**因此多出一个叫 Uncategorized 的分类行
    /// （`ensureCategoryExists` 的 `isMeaningfulCategory` 闸门把哨兵挡在外面）。
    @Test("端到端：启发式草稿直接确认，落库分类就是 Uncategorized")
    func endToEndSaveKeepsUncategorized() throws {
        let m = try makeManager(language: "en")
        let before = m.getAllCategoryNames()
        #expect(before.count == 9)   // v7：九家默认店（1.0 是七个分类）

        let draft = DraftAudit.heuristicDraft(ocrText: tescoReceipt, fallbackCurrency: "GBP")
        let saved = try m.save(amount: draft.amount,
                               currency: draft.currency,
                               merchant: draft.merchant,
                               date: draft.date,
                               category: draft.categoryName,
                               isAutoRecord: true)

        #expect(saved.transaction.category == "Uncategorized")
        // 分类表一行没多：哨兵不是分类。
        #expect(m.getAllCategoryNames() == before)
    }

    /// 对照组：同一条路上**有**一条用户自建规则时命中它 —— 证明上面那些
    /// `Uncategorized` 是「表不存在」而不是「这条链路根本不查分类」。
    @Test("对照：用户自建规则在同一条路上照常命中")
    func userRuleStillWinsOnTheSamePath() throws {
        let m = try makeManager(language: "en")
        try m.upsertRule(merchant: "Tesco", category: "Groceries")

        let draft = DraftAudit.heuristicDraft(ocrText: tescoReceipt, fallbackCurrency: "GBP")
        #expect(m.suggestCategory(for: draft.merchant) == "Groceries")

        let saved = try m.save(amount: draft.amount,
                               currency: draft.currency,
                               merchant: draft.merchant,
                               date: draft.date,
                               category: draft.categoryName,   // 哨兵进去
                               isAutoRecord: true)
        // `save` 内 `finalCategory == "Uncategorized"` ⇒ 转查规则表。
        #expect(saved.transaction.category == "Groceries")
    }
}
