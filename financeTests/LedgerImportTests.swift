//
//  LedgerImportTests.swift
//  financeTests
//
//  钉住 §0.8 ④「数据存活」导入端的合并语义：
//
//  · round-trip：导出 → 清库（新容器）→ 导入，数据必须一致 —— 含 id、createdAt、
//    位置、卡名。恢复出来的账本必须和备份那一刻一模一样。
//  · 幂等：同一份文件导两次，第二次零新增。
//  · 坏行（零金额/非法周期/空规则）跳过并计数，绝不中断整次导入。
//  · **空商户不是坏行** —— save() 只校验金额，导入侧不该比记账路径更严，
//    否则导出/导入往返会静默删账（丢账比丢名字严重）。
//  · 规则永不覆盖本机 —— 本机的规则是「现在的你」，比备份里那份旧判断新。
//    「冲突」按读取时的三级归一化口径判，且只看导入开始前的本机规则。
//    被冲突丢掉的 keyword 要**点名**（否则用户不知道丢了什么），但**分类与本机那条相同的
//    只计数不点名** —— 「恢复自己的备份」时每条规则都会撞上一模一样的自己，
//    点名等于叫他去补一条本机已经有的规则。
//  · v1 旧文件（无 createdAt/templates）能读，createdAt 回填为交易日期
//    （与数据库 V1→V2 迁移同一口径，别让恢复出来的账误撞幂等守卫）。
//  · 导入绕过 60 秒幂等守卫（导入不是「重复记账动作」），但不绕过校验。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 内存容器 + **当前** schema（V4），与生产容器同一份定义。每次调用都是一个全新的「空库」。
@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

/// 走真实的编码/解码把快照转一圈 —— 和真从磁盘文件导入完全同一条路
/// （.iso8601 会把日期截断到秒，测试必须吃到这个截断）。
private func throughJSON(_ snapshot: LedgerSnapshot) throws -> LedgerSnapshot {
    let data = try LedgerExport.makeEncoder().encode(snapshot)
    return try LedgerImport.decode(data)
}

// MARK: - Round-trip 全量恢复

@MainActor
struct LedgerRoundTripTests {

    @Test("导出 → 清库 → 导入：交易（含 id/createdAt/位置/卡名）、规则、模板、分类全数还原")
    func fullRoundTripRestoresEverything() throws {
        let source = try makeManager()

        // 一笔带位置和卡名的消费、一笔退款 —— 覆盖可选字段和负数金额。
        let coffee = try source.save(
            amount: 2.50, currency: "GBP", merchant: "Costa",
            date: Date().addingTimeInterval(-86400), category: "餐饮",
            location: (lat: 51.5072, lon: -0.1276, name: "London"),
            cardName: "Visa 1234").transaction
        let refund = try source.save(
            amount: -12.99, currency: "GBP", merchant: "Amazon", category: "购物").transaction
        try source.upsertRule(merchant: "Costa", category: "餐饮")
        let template = try source.addTemplate(
            merchant: "Netflix", amount: 9.99, currency: "GBP", categoryName: "订阅",
            period: RecurringTemplate.periodMonthly,
            nextDueDate: Date().addingTimeInterval(10 * 86400))

        // 真实编码/解码转一圈（= 从文件导入），再进一个全新的空库。
        let snapshot = try throughJSON(try LedgerExport.snapshot(context: source.context))
        let target = try makeManager()
        let result = try target.importSnapshot(snapshot)

        #expect(result.transactionsAdded == 2)
        #expect(result.transactionsSkipped == 0)
        #expect(result.transactionsBad == 0)
        #expect(result.rulesAdded == 1)
        #expect(result.templatesAdded == 1)

        // 交易逐字段核对 —— id 必须保留（这就是幂等合并的键）。
        let restored = try target.context.fetch(FetchDescriptor<Transaction>())
        #expect(restored.count == 2)
        let restoredCoffee = try #require(restored.first { $0.id == coffee.id })
        #expect(restoredCoffee.amount == 2.50)
        #expect(restoredCoffee.currencyCode == "GBP")
        #expect(restoredCoffee.merchant == "Costa")
        #expect(restoredCoffee.category == "餐饮")
        #expect(restoredCoffee.latitude == 51.5072)
        #expect(restoredCoffee.longitude == -0.1276)
        #expect(restoredCoffee.locationName == "London")
        #expect(restoredCoffee.cardName == "Visa 1234")
        // .iso8601 编码把日期截断到秒 —— 容忍 1 秒以内的误差，但绝不能是「导入时刻」。
        #expect(abs(restoredCoffee.createdAt.timeIntervalSince(coffee.createdAt)) < 1)
        #expect(abs(restoredCoffee.date.timeIntervalSince(coffee.date)) < 1)

        let restoredRefund = try #require(restored.first { $0.id == refund.id })
        #expect(restoredRefund.amount == -12.99)

        // 规则、模板、分类。
        let rules = target.allRules()
        #expect(rules.count == 1)
        #expect(rules.first?.merchantKeyword == "Costa")
        #expect(rules.first?.category == "餐饮")
        let restoredTemplate = try #require(target.allTemplates().first)
        #expect(restoredTemplate.id == template.id)
        #expect(restoredTemplate.merchant == "Netflix")
        #expect(restoredTemplate.period == RecurringTemplate.periodMonthly)
        #expect(restoredTemplate.isActive)
        // 注意没有「订阅」：addTemplate 刻意不给模板分类建分类行（那要等第一次
        // logDueTemplate 经 save → ensureCategoryExists 才发生），导出的 categories
        // 里因此本来就没有它 —— 导入忠实还原，不多造一行。
        #expect(Set(target.getAllCategoryNames()) == ["餐饮", "购物"])
        #expect(restoredTemplate.categoryName == "订阅")   // 模板自己的分类字符串原样保留
    }

    @Test("重复导入零新增 —— 交易/规则/模板全部按已存在跳过")
    func reimportingTheSameFileAddsNothing() throws {
        let source = try makeManager()
        _ = try source.save(amount: 5.00, currency: "GBP", merchant: "Tesco", category: "日用")
        try source.upsertRule(merchant: "Tesco", category: "日用")
        _ = try source.addTemplate(merchant: "房租", amount: 800, currency: "GBP",
                                   period: RecurringTemplate.periodMonthly, nextDueDate: Date())
        let snapshot = try throughJSON(try LedgerExport.snapshot(context: source.context))

        let target = try makeManager()
        _ = try target.importSnapshot(snapshot)
        let second = try target.importSnapshot(snapshot)

        // 第二次导入时那条规则已经在本机了 → 按冲突跳过（计数照记），但**不点名**：
        // 本机那条与备份这条逐字相同（`Tesco → 日用`），叫用户「去分类规则里手动补」
        // 一条他本机已经有的规则，照做只会看到它本来就在那儿。
        // 这条路正是最常见的一次导入 —— 恢复自己的备份。
        #expect(second == LedgerImportResult(
            transactionsAdded: 0, transactionsSkipped: 1, transactionsBad: 0,
            rulesAdded: 0, rulesSkipped: 1, rulesSkippedKeywords: [], rulesBad: 0,
            templatesAdded: 0, templatesSkipped: 1, templatesBad: 0))
        #expect(try target.context.fetchCount(FetchDescriptor<Transaction>()) == 1)
        #expect(target.allRules().count == 1)
        #expect(target.allTemplates().count == 1)
    }

    @Test("同一份文件里的重复行也只进一次")
    func duplicateRowsInsideOneFileImportOnce() throws {
        let entry = LedgerSnapshot.Entry(
            id: UUID(), amount: 3.20, currencyCode: "GBP", merchant: "Pret",
            date: Date(), category: "餐饮", createdAt: Date(),
            latitude: nil, longitude: nil, locationName: nil, cardName: nil)
        let snapshot = LedgerSnapshot(
            exportedAt: Date(), transactions: [entry, entry],
            categories: ["餐饮"], rules: [], templates: [])

        let target = try makeManager()
        let result = try target.importSnapshot(snapshot)
        #expect(result.transactionsAdded == 1)
        #expect(result.transactionsSkipped == 1)
        #expect(try target.context.fetchCount(FetchDescriptor<Transaction>()) == 1)
    }
}

// MARK: - 坏行与守卫

@MainActor
struct LedgerImportValidationTests {

    @Test("坏行（零金额）跳过并计数，好行照常导入 —— 一行坏数据毁不掉整次导入；空商户**不是**坏行")
    func badTransactionRowsAreSkippedNotFatal() throws {
        func entry(amount: Double, merchant: String) -> LedgerSnapshot.Entry {
            .init(id: UUID(), amount: amount, currencyCode: "GBP", merchant: merchant,
                  date: Date(), category: "日用", createdAt: Date(),
                  latitude: nil, longitude: nil, locationName: nil, cardName: nil)
        }
        let snapshot = LedgerSnapshot(
            exportedAt: Date(),
            transactions: [
                entry(amount: 4.00, merchant: "Tesco"),     // 好行
                entry(amount: 0, merchant: "Boots"),        // 坏：零金额
                entry(amount: 7.00, merchant: "   "),       // 好行：空商户是 save() 允许的合法状态
            ],
            categories: ["日用"], rules: [], templates: [])

        let target = try makeManager()
        let result = try target.importSnapshot(snapshot)

        // ⚠️ 空商户那笔必须**进来**。它是 `save()` 收得下的账（save 只校验金额），
        // 导入侧一度更严 —— 于是导出/导入往返把它静默删掉，用户只看到「坏行跳过 N」。
        // 商户名为空原样存空串，不折哨兵值（"Unknown" 会被学成规则键，见 §0 坑⑨ 那一族）。
        #expect(result.transactionsAdded == 2)
        #expect(result.transactionsBad == 1)
        let restored = try target.context.fetch(FetchDescriptor<Transaction>())
        // fetch 不带排序，比较前先排一下（"" < "Tesco"）。
        #expect(restored.map(\.merchant).sorted() == ["", "Tesco"])
        #expect(restored.first { $0.merchant.isEmpty }?.amount == 7.00)
    }

    @Test("往返无损 —— 空商户的账导出再导入后还在（口径不一致时它会被静默删掉）")
    func emptyMerchantSurvivesRoundTrip() throws {
        // save() 收下一笔没有商户名的账（AI 整条失败退到 heuristicDraft、
        // OCR 前几行捞不到店名时就是这个形状），走真实导出/导入回来必须还在。
        let source = try makeManager()
        _ = try source.save(amount: 7.00, currency: "GBP", merchant: "", category: "日用")
        #expect(try source.context.fetchCount(FetchDescriptor<Transaction>()) == 1)

        let snapshot = try throughJSON(try LedgerExport.snapshot(context: source.context))
        let target = try makeManager()
        let result = try target.importSnapshot(snapshot)

        #expect(result.transactionsAdded == 1)
        #expect(result.transactionsBad == 0)
        let restored = try #require(
            try target.context.fetch(FetchDescriptor<Transaction>()).first)
        #expect(restored.merchant.isEmpty)
        #expect(restored.amount == 7.00)
    }

    @Test("坏规则（空 keyword / Uncategorized）与坏模板（非法周期/零金额）同样只计数不中断")
    func badRuleAndTemplateRowsAreCounted() throws {
        let snapshot = LedgerSnapshot(
            exportedAt: Date(), transactions: [],
            categories: [],
            rules: [
                .init(merchantKeyword: "Tesco", category: "日用"),          // 好
                .init(merchantKeyword: "   ", category: "日用"),            // 坏：空 keyword
                .init(merchantKeyword: "Boots", category: "Uncategorized"), // 坏：哨兵分类
            ],
            templates: [
                .init(id: UUID(), merchant: "Netflix", amount: 9.99, currency: "GBP",
                      categoryName: nil, period: RecurringTemplate.periodMonthly,
                      nextDueDate: Date(), isActive: true),                 // 好
                .init(id: UUID(), merchant: "健身房", amount: 25, currency: "GBP",
                      categoryName: nil, period: "daily",                   // 坏：非法周期
                      nextDueDate: Date(), isActive: true),
                .init(id: UUID(), merchant: "空模板", amount: 0, currency: "GBP",
                      categoryName: nil, period: RecurringTemplate.periodMonthly,
                      nextDueDate: Date(), isActive: true),                 // 坏：零金额
            ])

        let target = try makeManager()
        let result = try target.importSnapshot(snapshot)

        #expect(result.rulesAdded == 1)
        #expect(result.rulesBad == 2)
        #expect(result.templatesAdded == 1)
        #expect(result.templatesBad == 2)
        #expect(target.allRules().map(\.merchantKeyword) == ["Tesco"])
        #expect(target.allTemplates().map(\.merchant) == ["Netflix"])
    }

    @Test("规则永不覆盖本机 —— 本机 Tesco 规则在导入后原封不动")
    func importNeverOverwritesLocalRules() throws {
        let target = try makeManager()
        try target.upsertRule(merchant: "Tesco", category: "本机分类")

        let snapshot = LedgerSnapshot(
            exportedAt: Date(), transactions: [], categories: ["备份分类"],
            rules: [.init(merchantKeyword: "Tesco", category: "备份分类")], templates: [])
        let result = try target.importSnapshot(snapshot)

        #expect(result.rulesSkipped == 1)
        #expect(result.rulesAdded == 0)
        let rules = target.allRules()
        #expect(rules.count == 1)
        #expect(rules.first?.category == "本机分类")
    }

    @Test("「本机赢」按读取口径判 —— 备份的 Tesco Stores 挡在门外，TESCO STORES 3421 仍归本机分类")
    func importJudgesRuleConflictsWithTheSameNormalizationAsReads() throws {
        // 去重原来按 merchantKeyword **精确**比对，而读取走 matchingRule 的三级归一化 ——
        // 于是备份里换个写法的同一家店照常插进来，再靠第二/三级把本机规则挤掉。
        // 「永不覆盖本机」这句承诺当时是假的。
        let target = try makeManager()
        try target.upsertRule(merchant: "Tesco", category: "本机分类")

        let snapshot = LedgerSnapshot(
            exportedAt: Date(), transactions: [], categories: [],
            rules: [.init(merchantKeyword: "Tesco Stores", category: "备份分类")], templates: [])
        let result = try target.importSnapshot(snapshot)

        #expect(result.rulesAdded == 0)
        #expect(result.rulesSkipped == 1)
        #expect(target.allRules().map(\.merchantKeyword) == ["Tesco"])
        // 核心断言：真正决定分类的那次查询，答案必须还是本机那条。
        #expect(target.matchingRule(for: "TESCO STORES 3421")?.category == "本机分类")
        #expect(target.suggestCategory(for: "TESCO STORES 3421") == "本机分类")
    }

    @Test("大小写/标点变体全部算冲突 —— TESCO / tesco / Tesco. 一条都进不来")
    func importSkipsCaseAndPunctuationVariantsOfLocalRules() throws {
        // 这是比「Tesco Stores」更常见的触发形态：精确比对是大小写敏感的，
        // 三条变体原来会一起插进来，之后靠第三级「取最长键」压过本机的短键。
        let target = try makeManager()
        try target.upsertRule(merchant: "Tesco", category: "本机分类")

        let snapshot = LedgerSnapshot(
            exportedAt: Date(), transactions: [], categories: [],
            rules: [
                .init(merchantKeyword: "TESCO", category: "备份分类"),
                .init(merchantKeyword: "tesco", category: "备份分类"),
                .init(merchantKeyword: "Tesco.", category: "备份分类"),
            ], templates: [])
        let result = try target.importSnapshot(snapshot)

        #expect(result.rulesAdded == 0)
        #expect(result.rulesSkipped == 3)
        #expect(target.allRules().map(\.merchantKeyword) == ["Tesco"])
        #expect(target.matchingRule(for: "Tesco Superstore")?.category == "本机分类")
    }

    @Test("空账本首次恢复 —— 同一份备份里的 Tesco 与 Tesco Express 都进来，且各自命中各自")
    func restoringIntoAnEmptyLedgerKeepsAllOfTheUsersOwnRules() throws {
        // ⚠️ 这一条钉住的是「冲突判据只看**导入开始前**的本机规则」。
        // 若拿实时规则表判，Tesco Express 会被**刚刚由同一份备份插进去的** Tesco
        // 判成冲突丢掉 —— 那两条都是用户自己的规则，「本机赢」在这里根本不适用，
        // 而重装后首次恢复正是这个功能最主要的使用场景。
        let target = try makeManager()
        let snapshot = LedgerSnapshot(
            exportedAt: Date(), transactions: [], categories: [],
            rules: [
                .init(merchantKeyword: "Tesco", category: "日用"),
                .init(merchantKeyword: "Tesco Express", category: "餐饮"),
                .init(merchantKeyword: "Sainsburys", category: "日用"),
            ], templates: [])
        let result = try target.importSnapshot(snapshot)

        #expect(result.rulesAdded == 3)
        #expect(result.rulesSkipped == 0)
        // 第三级取最长键：长的那条只在真的更贴切时才赢。
        #expect(target.matchingRule(for: "Tesco Express Camden")?.merchantKeyword == "Tesco Express")
        #expect(target.matchingRule(for: "Tesco Metro")?.merchantKeyword == "Tesco")
        #expect(target.suggestCategory(for: "SAINSBURY'S 4021") == "日用")

        // 幂等不受影响：同一份文件再导一次零新增。
        let second = try target.importSnapshot(snapshot)
        #expect(second.rulesAdded == 0)
        #expect(second.rulesSkipped == 3)
    }

    /// 判据**不动**（放宽它就重开「删掉的错规则从旧备份复活并夺权」那个洞，
    /// 删除没有墓碑），但「静默」这一半必须修掉。
    @Test("被冲突判据丢掉的规则名要如实列出来 —— 用户至少得知道 Tesco Express 没进来")
    func skippedRuleKeywordsAreReported() throws {
        // 本机有 `Tesco`，备份里是用户自己写的、**更具体**的 `Tesco Express`：
        // 三级归一化判它冲突 → 丢弃。回执原来只说「跳过 1 条」，
        // 而 SettingsView 的措辞还写着「本机已有 N」—— 本机根本没有 Tesco Express 这条。
        let target = try makeManager()
        try target.upsertRule(merchant: "Tesco", category: "日用")

        let snapshot = LedgerSnapshot(
            exportedAt: Date(), transactions: [], categories: [],
            rules: [
                .init(merchantKeyword: "Tesco Express", category: "餐饮"),
                .init(merchantKeyword: "TESCO", category: "餐饮"),
                .init(merchantKeyword: "Sainsburys", category: "日用"),   // 不冲突，进得来
            ], templates: [])
        let result = try target.importSnapshot(snapshot)

        #expect(result.rulesAdded == 1)
        #expect(result.rulesSkipped == 2)
        #expect(result.rulesSkippedKeywords == ["Tesco Express", "TESCO"])
        // 这一条里两个被跳过的规则**分类都和本机那条不同**（餐饮 vs 日用），
        // 所以名单与计数刚好相等。⚠️ 这**不是**恒等式：分类完全相同的跳过只计数不点名
        //（见 `skippedRulesWithTheSameCategoryAreNotNamed`）。
        #expect(result.rulesSkippedKeywords.count == result.rulesSkipped)
        #expect(target.allRules().map(\.merchantKeyword) == ["Sainsburys", "Tesco"])
    }

    /// 原 finding：「导入备份把『本机已有一条一模一样的规则』报成冲突，
    /// 还点名叫用户去手动补一条已经存在的规则」——回执上逐字出现过
    /// 「没进来的规则：Starbucks。可以去『分类规则』里手动补。」
    @Test("同键同类只计数不点名 —— 恢复自己的备份时，回执不该叫人去补一条本机已经有的规则")
    func skippedRulesWithTheSameCategoryAreNotNamed() throws {
        let target = try makeManager()
        try target.upsertRule(merchant: "Starbucks", category: "餐饮")

        let snapshot = LedgerSnapshot(
            exportedAt: Date(), transactions: [], categories: [],
            rules: [
                // 与本机那条**一模一样** → 跳过，但点名它没有任何可行动的含义。
                .init(merchantKeyword: "Starbucks", category: "餐饮"),
                // 同一个商户、**不同分类** → 这才是用户真的丢了东西，必须点名。
                .init(merchantKeyword: "starbucks", category: "咖啡"),
            ], templates: [])
        let result = try target.importSnapshot(snapshot)

        // 判据一个字没放宽：两条都没进来，计数照记。
        #expect(result.rulesAdded == 0)
        #expect(result.rulesSkipped == 2)
        // 点名的只有分类不同的那一条。
        #expect(result.rulesSkippedKeywords == ["starbucks"])
        // 「本机永远赢」不受影响：本机那条一个字没被动过。
        #expect(target.allRules().map(\.merchantKeyword) == ["Starbucks"])
        #expect(target.matchingRule(for: "STARBUCKS 4021")?.category == "餐饮")
    }

    @Test("模糊命中但分类相同也不点名 —— 丢掉的那条给出的答案与本机那条逐字相同")
    func fuzzilySkippedRulesWithTheSameCategoryAreNotNamed() throws {
        // 本机 `Tesco → 日用` 吃掉备份里更具体的 `Tesco Express → 日用`：
        // 「Tesco Express Camden」在两种情况下都被归到「日用」，说它「丢了」
        // 没有可行动的含义。而 `Tesco Express → 餐饮` 就完全是另一回事（见上一条）。
        let target = try makeManager()
        try target.upsertRule(merchant: "Tesco", category: "日用")

        let snapshot = LedgerSnapshot(
            exportedAt: Date(), transactions: [], categories: [],
            rules: [.init(merchantKeyword: "Tesco Express", category: "日用")],
            templates: [])
        let result = try target.importSnapshot(snapshot)

        #expect(result.rulesSkipped == 1)
        #expect(result.rulesSkippedKeywords.isEmpty)
        #expect(target.suggestCategory(for: "Tesco Express Camden") == "日用")
    }

    @Test("同一份文件里的重复行不进 rulesSkippedKeywords —— 那条规则已经插进去了")
    func duplicateRowsInsideOneFileAreNotReportedAsLost() throws {
        // 说它「丢了」是撒谎：`Tesco` 第一行已经插进本机了，第二行只是同一条。
        let target = try makeManager()
        let snapshot = LedgerSnapshot(
            exportedAt: Date(), transactions: [], categories: [],
            rules: [
                .init(merchantKeyword: "Tesco", category: "日用"),
                .init(merchantKeyword: "Tesco", category: "餐饮"),
            ], templates: [])
        let result = try target.importSnapshot(snapshot)

        #expect(result.rulesAdded == 1)
        #expect(result.rulesSkipped == 1)
        #expect(result.rulesSkippedKeywords.isEmpty)
    }

    @Test("空账本首次恢复：一条都没丢，名单也是空的")
    func restoringIntoAnEmptyLedgerReportsNothingLost() throws {
        let target = try makeManager()
        let snapshot = LedgerSnapshot(
            exportedAt: Date(), transactions: [], categories: [],
            rules: [
                .init(merchantKeyword: "Tesco", category: "日用"),
                .init(merchantKeyword: "Tesco Express", category: "餐饮"),
            ], templates: [])
        let result = try target.importSnapshot(snapshot)
        #expect(result.rulesAdded == 2)
        #expect(result.rulesSkippedKeywords.isEmpty)
    }

    @Test("导入的币种也归一 —— 备份里的 gbp / 空串不会在概览卡上多堆一行")
    func importedCurrenciesAreNormalised() throws {
        // 导入是这条口径唯一的可达路径：磁盘 JSON 可手改、也可能来自别的版本。
        // 不归一时 `monthTotals` 会把 GBP / gbp / "GBP " 分成三组，
        // 而它们渲染出来逐字节相同；空币种更糟 —— 渲染成裸的数字。
        let day = try #require(
            Calendar.current.date(from: DateComponents(year: 2026, month: 8, day: 10)))
        func entry(_ code: String, _ amount: Double, _ merchant: String) -> LedgerSnapshot.Entry {
            .init(id: UUID(), amount: amount, currencyCode: code, merchant: merchant,
                  date: day, category: "日用", createdAt: day,
                  latitude: nil, longitude: nil, locationName: nil, cardName: nil)
        }
        let snapshot = LedgerSnapshot(
            exportedAt: Date(),
            transactions: [entry("gbp", 10, "A"), entry("GBP ", 20, "B"), entry("GBP", 30, "C")],
            categories: [], rules: [],
            templates: [.init(id: UUID(), merchant: "房租", amount: 800, currency: " eur ",
                              categoryName: nil, period: RecurringTemplate.periodMonthly,
                              nextDueDate: day, isActive: true)])

        let target = try makeManager()
        let result = try target.importSnapshot(snapshot)
        #expect(result.transactionsAdded == 3)   // ⛔ 一笔都不许当坏行丢掉
        #expect(result.templatesAdded == 1)

        let totals = target.monthTotals(inMonthOf: day)
        #expect(totals.map(\.currency) == ["GBP"])
        #expect(totals.first?.total == 60)
        #expect(try #require(target.allTemplates().first).currency == "EUR")
    }

    @Test("空币种的行不丢账 —— 回落本币而不是判成坏行")
    func emptyCurrencyRowsFallBackInsteadOfBeingDropped() throws {
        let day = try #require(
            Calendar.current.date(from: DateComponents(year: 2026, month: 8, day: 10)))
        let snapshot = LedgerSnapshot(
            exportedAt: Date(),
            transactions: [.init(id: UUID(), amount: 12, currencyCode: "  ", merchant: "A",
                                 date: day, category: "日用", createdAt: day,
                                 latitude: nil, longitude: nil, locationName: nil, cardName: nil)],
            categories: [], rules: [],
            templates: [.init(id: UUID(), merchant: "房租", amount: 800, currency: "",
                              categoryName: nil, period: RecurringTemplate.periodMonthly,
                              nextDueDate: day, isActive: true)])

        let target = try makeManager()
        let result = try target.importSnapshot(snapshot)
        #expect(result.transactionsAdded == 1)
        #expect(result.transactionsBad == 0)
        #expect(result.templatesAdded == 1)
        #expect(try #require(
            try target.context.fetch(FetchDescriptor<Transaction>()).first).currencyCode
                == HomeCurrency.current)
        #expect(try #require(target.allTemplates().first).currency == HomeCurrency.current)
    }

    @Test("导入绕过 60 秒幂等守卫 —— 备份里和本机撞金额商户的合法交易照样进来")
    func importBypassesTheIdempotencyGuard() throws {
        // 先在本机记一笔，60 秒守卫窗口正开着。
        let target = try makeManager()
        let local = try target.save(amount: 2.50, currency: "GBP", merchant: "Costa").transaction

        // 备份里有一笔**不同 id** 的同商户同金额同币种同日交易 ——
        // 走 save() 必被守卫吞掉；导入不是重复记账动作，必须进来。
        let entry = LedgerSnapshot.Entry(
            id: UUID(), amount: 2.50, currencyCode: "GBP", merchant: "Costa",
            date: local.date, category: "Uncategorized", createdAt: Date(),
            latitude: nil, longitude: nil, locationName: nil, cardName: nil)
        let snapshot = LedgerSnapshot(
            exportedAt: Date(), transactions: [entry],
            categories: [], rules: [], templates: [])

        let result = try target.importSnapshot(snapshot)
        #expect(result.transactionsAdded == 1)
        #expect(try target.context.fetchCount(FetchDescriptor<Transaction>()) == 2)
    }

    @Test("导入的分类走大小写折叠 —— \"food\" 命中本机 \"Food\"，不制造并存行")
    func importedCategoriesFoldCase() throws {
        let target = try makeManager()
        _ = try target.save(amount: 1.00, currency: "GBP", merchant: "A", category: "Food")

        let entry = LedgerSnapshot.Entry(
            id: UUID(), amount: 6.00, currencyCode: "GBP", merchant: "Leon",
            date: Date(), category: "food", createdAt: Date(),
            latitude: nil, longitude: nil, locationName: nil, cardName: nil)
        let snapshot = LedgerSnapshot(
            exportedAt: Date(), transactions: [entry],
            categories: ["food"], rules: [], templates: [])
        _ = try target.importSnapshot(snapshot)

        let imported = try #require(
            try target.context.fetch(FetchDescriptor<Transaction>())
                .first { $0.merchant == "Leon" })
        #expect(imported.category == "Food")
        #expect(target.getAllCategoryNames().filter { $0.lowercased() == "food" } == ["Food"])
    }
}

// MARK: - v1 旧文件

@MainActor
struct LedgerImportV1Tests {

    @Test("v1 快照（无 createdAt/templates/formatVersion=1）能导入，createdAt 回填为交易日期")
    func v1SnapshotImportsWithCreatedAtBackfilledFromDate() throws {
        // 手工构造一份 v1 时代的导出文件：Entry 没有 createdAt，快照没有 templates。
        let id = UUID()
        let json = """
        {
          "formatVersion": 1,
          "exportedAt": "2026-01-05T10:00:00Z",
          "transactions": [
            {
              "id": "\(id.uuidString)",
              "amount": 42.28,
              "currencyCode": "GBP",
              "merchant": "amazon.co.uk",
              "date": "2026-01-03T09:30:00Z",
              "category": "日用",
              "cardName": "Visa 1234"
            }
          ],
          "categories": ["日用"],
          "rules": [{ "merchantKeyword": "amazon", "category": "日用" }]
        }
        """
        let snapshot = try LedgerImport.decode(Data(json.utf8))
        #expect(snapshot.formatVersion == 1)
        #expect(snapshot.templates.isEmpty)

        let target = try makeManager()
        let result = try target.importSnapshot(snapshot)
        #expect(result.transactionsAdded == 1)
        #expect(result.rulesAdded == 1)

        let tx = try #require(try target.context.fetch(FetchDescriptor<Transaction>()).first)
        #expect(tx.id == id)
        #expect(tx.amount == 42.28)
        #expect(tx.cardName == "Visa 1234")
        // ⚠️ 核心断言：createdAt 回填成**交易日期**（与 V1→V2 数据库迁移同一口径），
        // 绝不是导入时刻 —— 否则恢复出来的账会带着「刚刚」的 createdAt 误撞幂等守卫。
        #expect(tx.createdAt == tx.date)
        #expect(abs(tx.createdAt.timeIntervalSinceNow) > 86400)
        // v1 文件里当然没有 note —— **不回填任何东西**（那时候的账确实没有备注）。
        #expect(tx.note == nil)
    }
}

// MARK: - 备注（formatVersion 4，2026-08-17）

/// ⭐ 这一族钉的是本仓的血泪纪律：**旧备份必须照旧读得进来**。
/// 加一列数据最容易的错法不是解码崩，是把 `decodeIfPresent` 写成 `decode` ——
/// 那样每一份 v1/v2/v3 的备份都会在用户换机那天整份读不进来，
/// 而开发机上（导出的永远是最新版）一切正常。
@MainActor
struct LedgerImportNoteTests {

    @Test("v3 旧文件（Entry 没有 note）整份照旧读得进来，note 解成 nil")
    func v3FileWithoutNoteStillImports() throws {
        let id = UUID()
        let json = """
        {
          "formatVersion": 3,
          "exportedAt": "2026-08-01T10:00:00Z",
          "transactions": [
            {
              "id": "\(id.uuidString)",
              "amount": 12.50,
              "currencyCode": "GBP",
              "merchant": "Pret",
              "date": "2026-07-30T09:30:00Z",
              "createdAt": "2026-07-30T09:31:00Z",
              "category": "餐饮"
            }
          ],
          "categories": ["餐饮"], "rules": [], "templates": []
        }
        """
        let snapshot = try LedgerImport.decode(Data(json.utf8))
        #expect(snapshot.formatVersion == 3)
        #expect(snapshot.transactions.first?.note == nil)

        let target = try makeManager()
        #expect(try target.importSnapshot(snapshot).transactionsAdded == 1)
        let tx = try #require(try target.context.fetch(FetchDescriptor<Transaction>()).first)
        #expect(tx.id == id)
        #expect(tx.note == nil)
    }

    @Test("备注往返：导出 → 编码 → 解码 → 导入之后逐字相同（含换行、逗号、引号）")
    func noteSurvivesExportImportRoundTrip() throws {
        let source = try makeManager()
        let notes = ["出差报销", "买了牛奶, 面包", "他说\"下次我请\"", "第一行\n第二行", "Anna ☕️"]
        for (i, note) in notes.enumerated() {
            try source.saveTransaction(amount: Double(i) + 1, currency: "GBP",
                                       merchant: "M\(i)", note: note)
        }
        let snapshot = try throughJSON(try LedgerExport.snapshot(context: source.context))
        #expect(snapshot.formatVersion == 10)   // v10 adds portable preferences; the ledger fields remain intact.

        let target = try makeManager()
        #expect(try target.importSnapshot(snapshot).transactionsAdded == notes.count)
        let imported = try target.context.fetch(
            FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.amount)]))
        #expect(imported.compactMap(\.note) == notes)
    }

    @Test("备份里的空串备注在导入时折成 nil —— 库里「没有备注」只有一种表示")
    func blankNoteFromABackupBecomesNil() throws {
        // 可达性：手改过的备份，或别的版本导出的文件。空串留在库里会让详情页
        // 渲染出一行空白、也会把这一行永久钉在搜索谓词的 `note != nil` 那张网里。
        let json = """
        {
          "formatVersion": 4,
          "exportedAt": "2026-08-01T10:00:00Z",
          "transactions": [
            { "id": "\(UUID().uuidString)", "amount": 1, "currencyCode": "GBP",
              "merchant": "A", "date": "2026-07-30T09:30:00Z",
              "createdAt": "2026-07-30T09:30:00Z", "category": "餐饮", "note": "" },
            { "id": "\(UUID().uuidString)", "amount": 2, "currencyCode": "GBP",
              "merchant": "B", "date": "2026-07-30T09:30:00Z",
              "createdAt": "2026-07-30T09:30:00Z", "category": "餐饮", "note": "   " },
            { "id": "\(UUID().uuidString)", "amount": 3, "currencyCode": "GBP",
              "merchant": "C", "date": "2026-07-30T09:30:00Z",
              "createdAt": "2026-07-30T09:30:00Z", "category": "餐饮", "note": "  真的有备注  " }
          ],
          "categories": ["餐饮"], "rules": [], "templates": []
        }
        """
        let target = try makeManager()
        _ = try target.importSnapshot(try LedgerImport.decode(Data(json.utf8)))
        let rows = try target.context.fetch(
            FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.amount)]))
        #expect(rows.count == 3)
        #expect(rows[0].note == nil)
        #expect(rows[1].note == nil)
        #expect(rows[2].note == "真的有备注")   // 前后空白吃掉，内容一字不动
    }
}

// MARK: - 模板的档位（formatVersion 6，2026-08-19 轮 R-R）

/// 与上一族**逐字同构**（血泪纪律：旧备份必须照旧读得进来），
/// 只不过这一次长列的不是 `Entry` 而是 **`Template`** —— 全篇第一次。
@MainActor
struct LedgerImportTemplateKindTests {

    @Test("v5 旧文件（Template 没有 entryKind）整份照旧读得进来，档位解成 nil")
    func v5FileWithoutTemplateKindStillImports() throws {
        let id = UUID()
        let json = """
        {
          "formatVersion": 5,
          "exportedAt": "2026-08-18T10:00:00Z",
          "transactions": [], "categories": [], "rules": [],
          "templates": [
            {
              "id": "\(id.uuidString)",
              "merchant": "房租", "amount": 900, "currency": "GBP",
              "period": "monthly", "nextDueDate": "2026-09-30T09:00:00Z",
              "isActive": true, "anchorDay": 30
            }
          ]
        }
        """
        let snapshot = try LedgerImport.decode(Data(json.utf8))
        #expect(snapshot.formatVersion == 5)
        #expect(snapshot.templates.first?.entryKind == nil)

        let target = try makeManager()
        #expect(try target.importSnapshot(snapshot).templatesAdded == 1)
        let t = try #require(target.allTemplates().first)
        #expect(t.id == id)
        #expect(t.entryKind == nil)
        // ⭐ nil 在这一格的语义 = 到期入账落一笔普通消费 = v5 那份文件被导出时的行为。
        #expect(LedgerEntryKind.counts(t.entryKind))
        #expect(t.anchorDay == 30)   // 老契约一格没漂
    }

    @Test("备份里的空白档位折成 nil；**不认识的档位串原样落库**（⛔ 不校验值域）")
    func blankKindBecomesNilAndUnknownKindSurvives() throws {
        // 可达性：手改过的备份，或**来自更新版本**的文件（那才是真正要紧的一种）。
        let json = """
        {
          "formatVersion": 6,
          "exportedAt": "2026-08-19T10:00:00Z",
          "transactions": [], "categories": [], "rules": [],
          "templates": [
            { "id": "\(UUID().uuidString)", "merchant": "A", "amount": 1, "currency": "GBP",
              "period": "monthly", "nextDueDate": "2026-09-01T09:00:00Z",
              "isActive": true, "anchorDay": 1, "entryKind": "" },
            { "id": "\(UUID().uuidString)", "merchant": "B", "amount": 2, "currency": "GBP",
              "period": "monthly", "nextDueDate": "2026-09-02T09:00:00Z",
              "isActive": true, "anchorDay": 2, "entryKind": "   " },
            { "id": "\(UUID().uuidString)", "merchant": "C", "amount": 3, "currency": "GBP",
              "period": "monthly", "nextDueDate": "2026-09-03T09:00:00Z",
              "isActive": true, "anchorDay": 3, "entryKind": "  savingsDeposit  " },
            { "id": "\(UUID().uuidString)", "merchant": "D", "amount": 4, "currency": "GBP",
              "period": "monthly", "nextDueDate": "2026-09-04T09:00:00Z",
              "isActive": true, "anchorDay": 4, "entryKind": "reimbursable" }
          ]
        }
        """
        let target = try makeManager()
        let result = try target.importSnapshot(try LedgerImport.decode(Data(json.utf8)))
        #expect(result.templatesAdded == 4)
        // ⛔ 一条都不许被判成坏行：档位不合法**从来不是**丢掉整条模板的理由。
        #expect(result.templatesBad == 0)

        let byMerchant = Dictionary(uniqueKeysWithValues:
            target.allTemplates().map { ($0.merchant, $0.entryKind) })
        #expect(byMerchant["A"] == .some(nil))
        #expect(byMerchant["B"] == .some(nil))
        #expect(byMerchant["C"] == LedgerEntryKind.savingsDeposit.rawValue)  // trim，内容不动
        // ⭐⭐ `reimbursable` **不在** `RecurringTemplate.selectableKinds` 里（本轮软否决），
        //    但它照样原样落库 —— 值域校验放在**界面**，⛔ 不在数据层：哪天翻案时
        //    这些模板要能原样回来，而 `LedgerEntryKind.counts` 已经认得它。
        #expect(byMerchant["D"] == LedgerEntryKind.reimbursable.rawValue)
        #expect(!RecurringTemplate.selectableKinds.contains(.reimbursable))
    }
}

// MARK: - 模板的卡名（formatVersion 8，2026-09-01 方案三 P2 W2）

/// 与上一族**逐字同构**（血泪纪律：旧备份必须照旧读得进来），只不过这一次
/// `Template` 长的是 `accountName` 那一列。
///
/// ⭐⭐ **这一族存在的真正理由是那条「导出有、导回来没了」的陷阱**：
/// `Template` 与 `Entry` 一样是**编码走合成、解码走手写** —— R-AA 在 `Entry` 身上
/// 就漏过一行。而这一列漏掉的后果格外贵：一份备份恢复回来之后，用户那条
/// 「每月给交通卡充 £30」的模板重新变成**孤儿充值**（钱既不进「已花」也不进卡余额），
/// 而这一批做的全部事情就是根治那个黑洞。
@MainActor
struct LedgerImportTemplateAccountTests {

    @Test("v7 旧文件（Template 没有 accountName）整份照旧读得进来，卡名解成 nil")
    func v7FileWithoutTemplateAccountStillImports() throws {
        let id = UUID()
        let json = """
        {
          "formatVersion": 7,
          "exportedAt": "2026-08-31T10:00:00Z",
          "transactions": [], "categories": [], "rules": [],
          "templates": [
            {
              "id": "\(id.uuidString)",
              "merchant": "TfL", "amount": 30, "currency": "GBP",
              "period": "monthly", "nextDueDate": "2026-09-02T09:00:00Z",
              "isActive": true, "anchorDay": 2, "entryKind": "topUp"
            }
          ]
        }
        """
        let snapshot = try LedgerImport.decode(Data(json.utf8))
        #expect(snapshot.formatVersion == 7)
        #expect(snapshot.templates.first?.accountName == nil)

        let target = try makeManager()
        #expect(try target.importSnapshot(snapshot).templatesAdded == 1)
        let t = try #require(target.allTemplates().first)
        #expect(t.id == id)
        #expect(t.entryKind == LedgerEntryKind.topUp.rawValue)   // 老契约一格没漂
        // ⭐ nil 在这一格的语义 = 到期入账那一笔不属于任何卡 = v7 那份文件被导出时的行为。
        //   ⛔ 尤其不许拿商户名（"TfL"）去回填它（碑在 `migrateV7toV8`）。
        #expect(t.accountName == nil)
    }

    @Test("往返：带卡名的充值模板导出再导回来，那一格逐字回来（⛔ 不许「导出有、导回来没了」）")
    func templateAccountSurvivesExportImport() throws {
        let source = try makeManager()
        let due = Date(timeIntervalSince1970: 1_788_000_000)
        _ = try source.addTemplate(merchant: "TfL", amount: 30, currency: "GBP",
                                   categoryName: "交通",
                                   period: RecurringTemplate.periodMonthly,
                                   nextDueDate: due,
                                   entryKind: LedgerEntryKind.topUp.rawValue,
                                   accountName: "交通卡")
        // 一条**没有**卡名的普通模板作对照：nil 也必须原样回来（⛔ 不许被填成空串）。
        _ = try source.addTemplate(merchant: "房租", amount: 900, currency: "GBP",
                                   period: RecurringTemplate.periodMonthly,
                                   nextDueDate: due)

        // 真实编码/解码转一圈（= 从文件导入），走本文件那份 `throughJSON`。
        let decoded = try throughJSON(try LedgerExport.snapshot(context: source.context))
        #expect(decoded.formatVersion == 10)

        let target = try makeManager()
        #expect(try target.importSnapshot(decoded).templatesAdded == 2)
        let byMerchant = Dictionary(uniqueKeysWithValues:
            target.allTemplates().map { ($0.merchant, $0) })
        let card = try #require(byMerchant["TfL"])
        #expect(card.accountName == "交通卡")
        #expect(card.entryKind == LedgerEntryKind.topUp.rawValue)
        #expect(try #require(byMerchant["房租"]).accountName == nil)

        // ⭐ 会师：恢复出来的那条模板到期确认后，那一笔账仍然带着卡名 ——
        //   也就是说它**不再是孤儿**（这一批的全部意义）。
        let logged = try target.logDueTemplate(card).transaction
        #expect(logged.accountName == "交通卡")
        #expect(logged.countsTowardSpending == false)
    }

    @Test("空白卡名折成 nil；**认不出的组合原样落库**（⛔ 不校验）")
    func blankAccountBecomesNilAndOddCombinationsSurvive() throws {
        let json = """
        {
          "formatVersion": 8,
          "exportedAt": "2026-09-01T10:00:00Z",
          "transactions": [], "categories": [], "rules": [],
          "templates": [
            { "id": "\(UUID().uuidString)", "merchant": "A", "amount": 1, "currency": "GBP",
              "period": "monthly", "nextDueDate": "2026-09-01T09:00:00Z",
              "isActive": true, "anchorDay": 1, "entryKind": "topUp", "accountName": "  " },
            { "id": "\(UUID().uuidString)", "merchant": "B", "amount": 2, "currency": "GBP",
              "period": "monthly", "nextDueDate": "2026-09-02T09:00:00Z",
              "isActive": true, "anchorDay": 2, "entryKind": "topUp",
              "accountName": "  健身卡  " },
            { "id": "\(UUID().uuidString)", "merchant": "C", "amount": 3, "currency": "GBP",
              "period": "monthly", "nextDueDate": "2026-09-03T09:00:00Z",
              "isActive": true, "anchorDay": 3, "accountName": "健身卡" }
          ]
        }
        """
        let target = try makeManager()
        let result = try target.importSnapshot(try LedgerImport.decode(Data(json.utf8)))
        #expect(result.templatesAdded == 3)
        #expect(result.templatesBad == 0)

        let byMerchant = Dictionary(uniqueKeysWithValues:
            target.allTemplates().map { ($0.merchant, $0) })
        #expect(try #require(byMerchant["A"]).accountName == nil)          // 空白折 nil
        #expect(try #require(byMerchant["B"]).accountName == "健身卡")      // trim，内容不动
        // ⭐⭐ C 是**菜单里造不出来的组合**（有卡名、档位却是普通消费）——
        //    它照样原样落库：值域校验放在**界面**（那种模板落进兜底格，原样显示、
        //    保存不改写），⛔ 不在数据层替用户做主。
        let odd = try #require(byMerchant["C"])
        #expect(odd.accountName == "健身卡")
        #expect(odd.entryKind == nil)
    }
}

// MARK: - 次数 / 单位那两格的往返（课时卡，2026-08-19 轮 R-T）

/// ⭐ 列契约本身**一个字节没改**（`quantity` / `unit` 从 V5 起就在导出 JSON 与 CSV 里）——
/// 变的只是「第一次真的有值」。这一族钉的正是那件事：一张课时卡备份出去再恢复回来，
/// 屏幕上那三个数必须还是同样的三个数。
///
/// ⚠️ **负 `quantity` 必须原样回来**：卡内退一节课落的是 −1（符号跟金额走），
/// 而 `Transaction.quantity` 原本的语义（抄表读数）里负数没有意义 —— 任何一处
/// 「顺手取个绝对值」的好意都会让「退了一节课」在恢复之后变成「又上了一节课」。
@MainActor
struct LedgerSessionCountRoundTripTests {

    /// 备份里的非有限读数（手改的文件 / 别的版本）折成 nil，⛔ 不让 NaN 进库。
    /// 判据与 `save()` 那一处逐字相同（`importTransaction:491`）。
    @Test("备份里的非有限 quantity 折成 nil，⛔ 不是坏行")
    func nonFiniteQuantityFromABackupBecomesNil() throws {
        // ⚠️ 这一条**刻意不走 JSON**：`inf` / `NaN` 在 JSON 里根本表达不出来
        //（`JSONEncoder` 默认就会抛），而这道折叠挡的是**解码之后**那一步 ——
        // 直接喂一个坏 `Entry` 给 `importSnapshot` 才走得到它。
        let entry = LedgerSnapshot.Entry(
            id: UUID(), amount: 1, currencyCode: "GBP", merchant: "A",
            date: Date(timeIntervalSince1970: 0), category: "其他",
            createdAt: Date(timeIntervalSince1970: 0),
            accountName: "私教卡", quantity: .infinity, unit: Transaction.sessionUnit)
        let snapshot = LedgerSnapshot(exportedAt: Date(), transactions: [entry],
                                      categories: ["其他"], rules: [], templates: [])
        let target = try makeManager()
        let result = try target.importSnapshot(snapshot)
        #expect(result.transactionsAdded == 1, "非有限读数不是丢掉整笔账的理由")
        let tx = try #require(try target.context.fetch(FetchDescriptor<Transaction>()).first)
        #expect(tx.quantity == nil)
    }
}
