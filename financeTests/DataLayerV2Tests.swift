//
//  DataLayerV2Tests.swift
//  financeTests
//
//  钉住 2026-08-08 数据层改动（OPTIMIZATION.md §0.8 第一/二波）的行为：
//
//  · 退款支持：负数金额可存，零金额被拒（0 元的账没有信息量，多半是解析失败）。
//  · 幂等守卫改锚 createdAt（记账时刻）：守卫挡的是「同一次记账动作触发两次」——
//    同印刷日期、相隔超过 60 秒的两笔必须能共存（同日两杯同价咖啡，旧锚会吞第二杯）；
//    不同交易日期的两笔哪怕连着记也不算重复（相册补账、周期账逐期确认都靠这条）。
//  · 大小写折叠："food" 命中已有 "Food" 时沿用已有拼写，分类表不出现并存行。
//  · 分类播种：空表播一次，非空表（哪怕只剩一个分类）绝不重播。
//  · 周期账模板：到期查询 / 确认记账并推进一期 / 跳过只推进 / 错过两期要确认两次。
//  · V1→V2 迁移：旧行的 createdAt 必须回填成该行的交易日期，不能是迁移时刻 ——
//    否则迁移后 60 秒内的新记账会误撞幂等守卫。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 内存容器 + **当前** schema（V4），与生产容器同一份定义。
///
/// ⚠️ 必须跟着生产容器走：`LedgerSchemaV2` 从 2026-08-11 起、`LedgerSchemaV3` 从
/// 2026-08-17 起都是**冻结副本**（嵌套的 `LedgerSchemaV3.Transaction` 等），
/// 拿它们建容器再喂给 `TransactionManager` 就是拿一个不含顶层活模型的 schema
/// 去 insert 顶层活模型。⭐ 做 V5 时这一行要跟着换成 `LedgerSchemaV5`。
@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

// MARK: - 退款（负数金额）

@MainActor
struct RefundAmountTests {

    @Test("负数金额可以保存 —— 退款/收入终于记得了")
    func negativeAmountIsSavable() throws {
        let m = try makeManager()
        let outcome = try m.save(amount: -5.00, currency: "GBP", merchant: "Amazon 退款")
        #expect(outcome.transaction.amount == -5.00)
        #expect(outcome.wasDuplicate == false)
    }

    @Test("零金额必须被拒 —— 0 元的账没有信息量")
    func zeroAmountIsRejected() throws {
        let m = try makeManager()
        #expect(throws: LedgerIntentError.self) {
            try m.save(amount: 0, currency: "GBP", merchant: "Tesco")
        }
    }

    @Test("编辑路径同一口径：负数放行、零和 NaN 被拒")
    func updateTransactionUsesTheSameRule() throws {
        let m = try makeManager()
        let tx = try m.save(amount: 12.00, currency: "GBP", merchant: "Tesco").transaction

        // 改成退款：合法。
        _ = try m.updateTransaction(tx, amount: -12.00, currency: "GBP",
                                    merchant: "Tesco", date: tx.date,
                                    category: nil, cardName: nil, note: nil,
                                    entryKind: .keep, accountName: .keep,
                                    quantity: .keep, unit: .keep,
                                    rememberRule: false)
        #expect(tx.amount == -12.00)

        // 改成 0 / NaN：非法。
        #expect(throws: LedgerIntentError.self) {
            try m.updateTransaction(tx, amount: 0, currency: "GBP",
                                    merchant: "Tesco", date: tx.date,
                                    category: nil, cardName: nil, note: nil,
                                    entryKind: .keep, accountName: .keep,
                                    quantity: .keep, unit: .keep,
                                    rememberRule: false)
        }
        #expect(throws: LedgerIntentError.self) {
            try m.updateTransaction(tx, amount: .nan, currency: "GBP",
                                    merchant: "Tesco", date: tx.date,
                                    category: nil, cardName: nil, note: nil,
                                    entryKind: .keep, accountName: .keep,
                                    quantity: .keep, unit: .keep,
                                    rememberRule: false)
        }
    }

    @Test("负数退款和正数消费不是同一笔 —— 金额连符号一起比")
    func refundDoesNotCollideWithPurchase() throws {
        let m = try makeManager()
        _ = try m.save(amount: 5.00, currency: "GBP", merchant: "Amazon")
        let refund = try m.save(amount: -5.00, currency: "GBP", merchant: "Amazon")
        #expect(refund.wasDuplicate == false)
    }
}

// MARK: - 备注（V4 note，2026-08-17）

/// 写入侧的全部语义。判据集中在**一条纪律**上：库里「没有备注」只有 nil 一种表示
/// （`TransactionManager.normalizedNote` 是唯一一份归一）。两种表示并存的后果不是
/// 崩，而是详情页多一行空白 + 搜索谓词的 `note != nil` 那张网里永久多一批行。
@MainActor
struct TransactionNoteTests {

    @Test("保存时带备注：前后空白吃掉，内容一字不动")
    func savedNoteIsTrimmed() throws {
        let m = try makeManager()
        let tx = try m.save(amount: 12.50, currency: "GBP", merchant: "Pret",
                            note: "  给 Anna 带的  ").transaction
        #expect(tx.note == "给 Anna 带的")
    }

    @Test("空白备注折成 nil（nil / 空串 / 纯空格 / 换行四种输入同一个结果）")
    func blankNotesBecomeNil() throws {
        let m = try makeManager()
        for (i, raw) in [nil, "", "   ", "\n\t "].enumerated() {
            let tx = try m.save(amount: Double(i) + 1, currency: "GBP",
                                merchant: "M\(i)", note: raw).transaction
            #expect(tx.note == nil, "「\(raw ?? "nil")」应折成 nil")
        }
    }

    @Test("不传备注的调用点（AI / 快捷指令 / 周期账）落库就是 nil")
    func callersThatDontPassANoteGetNil() throws {
        let m = try makeManager()
        #expect(try m.saveTransaction(amount: 3.20, currency: "GBP", merchant: "Greggs").note == nil)
    }

    @Test("编辑路径能改也能清空 —— nil 的语义是「用户把备注删空了」")
    func editingCanSetAndClearTheNote() throws {
        let m = try makeManager()
        let tx = try m.save(amount: 12.50, currency: "GBP", merchant: "Pret",
                            note: "原来的备注").transaction

        _ = try m.updateTransaction(tx, amount: 12.50, currency: "GBP", merchant: "Pret",
                                    date: tx.date, category: nil, cardName: nil,
                                    note: "改过的备注",
                                    entryKind: .keep, accountName: .keep,
                                    quantity: .keep, unit: .keep,
                                    rememberRule: false)
        #expect(tx.note == "改过的备注")

        _ = try m.updateTransaction(tx, amount: 12.50, currency: "GBP", merchant: "Pret",
                                    date: tx.date, category: nil, cardName: nil,
                                    note: "   ",
                                    entryKind: .keep, accountName: .keep,
                                    quantity: .keep, unit: .keep,
                                    rememberRule: false)
        #expect(tx.note == nil, "清空必须落成 nil，不是空串")
    }

    /// ⭐ 这一条钉的是一个**刻意的不作为**：备注**不进**幂等守卫的谓词。
    ///
    /// 守卫的本意是「同一次记账动作触发两次」，而同一次动作两次带的备注必然相同 ——
    /// 加这一维挡不住任何东西，却会让「点了两下、第二下之前顺手改了一个字」
    /// 变成两笔账。所以「同商户同额同币同日、只有备注不同」仍然算重复。
    @Test("⛔ 备注不进幂等守卫：只有备注不同仍判重复（返回既有那一笔，不新建）")
    func noteIsNotPartOfTheDuplicateGuard() throws {
        let m = try makeManager()
        let first = try m.save(amount: 2.50, currency: "GBP", merchant: "Costa",
                               note: "第一杯").transaction
        let second = try m.save(amount: 2.50, currency: "GBP", merchant: "Costa", note: "第二杯")
        #expect(second.wasDuplicate)
        #expect(second.transaction.persistentModelID == first.persistentModelID)
        // ⚠️ 而且**不许**用第二次的备注去改写已经存在的那一笔：那一笔是用户上一次
        // 亲手写下的字，一次被守卫吞掉的保存不该反过来改它。
        #expect(second.transaction.note == "第一杯")
        #expect(try m.context.fetch(FetchDescriptor<Transaction>()).count == 1)
    }

    @Test("备注不影响分类推断与规则表 —— 它是给人看的字，不是判据")
    func noteNeverFeedsRulesOrCategories() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Pret", category: "餐饮")
        // 备注里写着另一个分类名，分类仍然由规则表说了算。
        let tx = try m.save(amount: 12.50, currency: "GBP", merchant: "Pret",
                            note: "购物 交通 日用").transaction
        #expect(tx.category == "餐饮")
        // 也没有因为备注多学出规则来。
        #expect(m.allRules().map(\.merchantKeyword) == ["Pret"])
    }
}

// MARK: - 幂等守卫（createdAt 锚）

@MainActor
struct CreatedAtIdempotencyTests {

    @Test("新记的账 createdAt 是当前时刻，不是交易日期")
    func newTransactionsCarryTheRecordingInstant() throws {
        let m = try makeManager()
        let printed = Date().addingTimeInterval(-3 * 86400)   // 三天前的小票
        let tx = try m.save(amount: 9.99, currency: "GBP", merchant: "Boots",
                            date: printed).transaction
        #expect(abs(tx.createdAt.timeIntervalSinceNow) < 5)
        #expect(tx.date == printed)
    }

    @Test("同商户+金额+币种、60 秒内连记两次 → 第二次如实报重复")
    func doubleTriggerWithinSixtySecondsIsCaught() throws {
        let m = try makeManager()
        let first = try m.save(amount: 2.50, currency: "GBP", merchant: "Costa")
        let second = try m.save(amount: 2.50, currency: "GBP", merchant: "Costa")
        #expect(second.wasDuplicate == true)
        #expect(second.transaction.persistentModelID == first.transaction.persistentModelID)
    }

    @Test("同印刷日期、记账时刻相隔超过 60 秒 → 不算重复（同日两杯同价咖啡）")
    func sameDayCoffeesHoursApartAreTwoTransactions() throws {
        // 旧守卫锚在交易日期上：两张小票印着同一个日期，第二杯必被吞。
        // 新守卫问的是「刚才是不是记过」—— 把第一笔的记账时刻拨回 2 分钟前模拟。
        let m = try makeManager()
        let printedDate = Calendar.current.startOfDay(for: Date())   // OCR 常见的日粒度日期
        let first = try m.save(amount: 2.50, currency: "GBP", merchant: "Costa",
                               date: printedDate)
        first.transaction.createdAt = Date().addingTimeInterval(-120)
        try m.context.save()

        let second = try m.save(amount: 2.50, currency: "GBP", merchant: "Costa",
                                date: printedDate)
        #expect(second.wasDuplicate == false)
        #expect(second.transaction.persistentModelID != first.transaction.persistentModelID)
    }

    @Test("不同交易日期的两笔连着记 → 不算重复（相册连续补账）")
    func differentPrintedDatesNeverCollide() throws {
        // 场景：从相册连着补记周一、周二两张同商户同价的小票，间隔几秒。
        // 同一次动作携带的日期必然相同 —— 日期不同就是两次不同的记账意图。
        let m = try makeManager()
        let monday = Date().addingTimeInterval(-2 * 86400)
        let tuesday = Date().addingTimeInterval(-1 * 86400)
        _ = try m.save(amount: 3.20, currency: "GBP", merchant: "Pret", date: monday)
        let second = try m.save(amount: 3.20, currency: "GBP", merchant: "Pret", date: tuesday)
        #expect(second.wasDuplicate == false)
    }

    @Test("allowDuplicate 依旧能强行再记一笔（用户说了算）")
    func allowDuplicateStillOverrides() throws {
        let m = try makeManager()
        _ = try m.save(amount: 2.50, currency: "GBP", merchant: "Costa")
        let forced = try m.save(amount: 2.50, currency: "GBP", merchant: "Costa",
                                allowDuplicate: true)
        #expect(forced.wasDuplicate == false)
    }
}

// MARK: - 分类大小写折叠

@MainActor
struct CategoryFoldingTests {

    @Test("\"food\" 命中已有 \"Food\"：沿用已有拼写，不新建分类")
    func lowercaseHitsExistingSpelling() throws {
        let m = try makeManager()
        _ = try m.save(amount: 1.00, currency: "GBP", merchant: "A", category: "Food")
        let tx = try m.save(amount: 2.00, currency: "GBP", merchant: "B", category: "food").transaction

        #expect(tx.category == "Food")   // 沿用已有拼写
        let foodRows = m.getAllCategoryNames().filter { $0.lowercased() == "food" }
        #expect(foodRows == ["Food"])    // 只有一行，且是原拼写
    }

    @Test("带空白和大小写差异的输入都折叠到同一行")
    func trimAndCaseFoldTogether() throws {
        let m = try makeManager()
        _ = try m.save(amount: 1.00, currency: "GBP", merchant: "A", category: "Food")
        let tx = try m.save(amount: 2.00, currency: "GBP", merchant: "B",
                            category: "  FOOD  ").transaction
        #expect(tx.category == "Food")
        #expect(m.getAllCategoryNames().filter { $0.lowercased() == "food" }.count == 1)
    }

    @Test("updateCategory 也折叠 —— 手动改分类不制造并存行")
    func updateCategoryFoldsToo() throws {
        let m = try makeManager()
        let tx = try m.save(amount: 1.00, currency: "GBP", merchant: "A", category: "Food").transaction
        try m.updateCategory(for: tx, to: "food", rememberRule: false)
        #expect(tx.category == "Food")
        #expect(m.getAllCategoryNames().filter { $0.lowercased() == "food" }.count == 1)
    }

    @Test("规则表写入的分类沿用已有拼写")
    func rulesReuseExistingSpelling() throws {
        let m = try makeManager()
        _ = try m.save(amount: 1.00, currency: "GBP", merchant: "A", category: "Food")
        try m.upsertRule(merchant: "Tesco", category: "food")
        #expect(m.allRules().first?.category == "Food")
    }

    @Test("没命中任何已有分类时按原拼写新建 —— 折叠不改用户的大小写偏好")
    func unmatchedNamesKeepTheirSpelling() throws {
        let m = try makeManager()
        let tx = try m.save(amount: 1.00, currency: "GBP", merchant: "A",
                            category: "咖啡").transaction
        #expect(tx.category == "咖啡")
        #expect(m.getAllCategoryNames().contains("咖啡"))
    }
}

// MARK: - 分类播种

@MainActor
struct CategorySeedingTests {

    // ⭐ v7（T，2026-11-09）：播种从「按语言给七个分类名」换成**九家默认店、库里一律存规范英文名**
    // （P0-C1，`DefaultShops` / `ShopNaming` 文件头：Coffee Food Grocery Travel Shopping Fun Home Subs Other，
    // 与 systemKey 一一对应、与语言无关；屏上印什么由 `ShopNaming.displayName` 按语言翻）。
    // 这一组的数字与名字照 v7 改；「空库才播、播一次、throwing、与共享名单同源」这些形状断言照留。

    @Test("空库播种：一次播出九家默认店（规范英文名，中文环境也一样）")
    func emptyDatabaseGetsSeeded() throws {
        let m = try makeManager()
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: m.context, language: "zh-Hans")
        let names = m.getAllCategoryNames()
        #expect(names.count == 9)
        #expect(names.contains("Food"))
        #expect(names.contains("Subs"))
        #expect(!names.contains("餐饮"))
    }

    @Test("英文档同一份规范名（语言不再影响播种）")
    func englishSeedsEnglishNames() throws {
        let m = try makeManager()
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: m.context, language: "en")
        let names = m.getAllCategoryNames()
        #expect(names.count == 9)
        #expect(Set(names) == Set(DefaultShops.canonicalNames))
    }

    /// ⭐ **播种是 throwing 的**（2026-08-18 R-I，§7-工程-14 的最后一处假回执）。
    /// 这条测试钉的是**签名本身**：它一旦被改回非 throwing，这里当场编不过。
    @Test("播种成功时不抛（签名是 throwing —— 改回去这里编不过）")
    func seedingIsThrowing() throws {
        let m = try makeManager()
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: m.context, language: "en")
        #expect(m.getAllCategoryNames().count == 9)
    }

    @Test("再播一次不重复 —— 播种是幂等的")
    func seedingTwiceIsIdempotent() throws {
        let m = try makeManager()
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: m.context, language: "zh-Hans")
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: m.context, language: "zh-Hans")
        #expect(m.getAllCategoryNames().count == 9)
    }

    @Test("非空库绝不播种 —— 用户自己的分类体系（含删过默认分类）必须被尊重")
    func nonEmptyDatabaseIsLeftAlone() throws {
        let m = try makeManager()
        _ = try m.save(amount: 1.00, currency: "GBP", merchant: "A", category: "咖啡")
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: m.context, language: "zh-Hans")
        #expect(m.getAllCategoryNames() == ["咖啡"])
    }

    /// ⚠️ 这条才是真正钉住漂移的那一条，别删。
    @Test("播种结果 == defaultCategoryNames 的返回值；v7 名单与语言无关")
    func seedingMatchesTheSharedNameList() throws {
        for language in AppLanguage.all + ["fr", "de", "it", "", "pt-BR", "zh-Hant"] {
            let m = try makeManager()
            try TransactionManager.seedDefaultCategoriesIfEmpty(context: m.context, language: language)
            #expect(Set(m.getAllCategoryNames())
                    == Set(TransactionManager.defaultCategoryNames(language: language)),
                    "语言 \(language) 的播种结果与共享名单不一致")
            // v7：任何语言都是同一份规范名（顺序 = 05 屏「第一天」的街）。
            #expect(TransactionManager.defaultCategoryNames(language: language)
                    == ["Coffee", "Food", "Grocery", "Travel", "Shopping", "Fun", "Home", "Subs", "Other"])
        }
        // 播下去的九行带着 systemKey（店的稳定身份）—— 改名之后靠它认出「这还是那家默认店」。
        let m = try makeManager()
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: m.context, language: "zh-Hans")
        let rows = try m.context.fetch(FetchDescriptor<TransactionCategory>())
        #expect(Set(rows.compactMap(\.systemKey)) == Set(DefaultShops.all.map(\.systemKey)))
    }
}

// MARK: - 周期账模板

@MainActor
struct RecurringTemplateTests {

    @Test("增删查：加进去能列出来，删掉就没了")
    func addListDelete() throws {
        let m = try makeManager()
        let t = try m.addTemplate(merchant: "Netflix", amount: 9.99, currency: "GBP",
                                  categoryName: "订阅", period: RecurringTemplate.periodMonthly,
                                  nextDueDate: Date())
        #expect(m.allTemplates().count == 1)
        // ⚠️ 2026-08-18 R-G：`deleteTemplate` 改 throwing（存不下去时行照样消失 = 假回执）。
        try m.deleteTemplate(t)
        #expect(m.allTemplates().isEmpty)
    }

    @Test("模板校验与交易同一口径：零金额、空商户、乱写的周期都进不来")
    func templateValidation() throws {
        let m = try makeManager()
        #expect(throws: LedgerIntentError.self) {
            try m.addTemplate(merchant: "Netflix", amount: 0, currency: "GBP",
                              period: RecurringTemplate.periodMonthly, nextDueDate: Date())
        }
        #expect(throws: LedgerIntentError.self) {
            try m.addTemplate(merchant: "   ", amount: 9.99, currency: "GBP",
                              period: RecurringTemplate.periodMonthly, nextDueDate: Date())
        }
        #expect(throws: LedgerIntentError.self) {
            try m.addTemplate(merchant: "Netflix", amount: 9.99, currency: "GBP",
                              period: "daily", nextDueDate: Date())
        }
        #expect(m.allTemplates().isEmpty)
    }

    @Test("dueTemplates：只给「到期且启用」的；未到期、停用的都不出现")
    func dueTemplatesFiltersCorrectly() throws {
        let m = try makeManager()
        let now = Date()
        _ = try m.addTemplate(merchant: "房租", amount: 800, currency: "GBP",
                              period: RecurringTemplate.periodMonthly,
                              nextDueDate: now.addingTimeInterval(-86400))     // 昨天到期
        _ = try m.addTemplate(merchant: "Netflix", amount: 9.99, currency: "GBP",
                              period: RecurringTemplate.periodMonthly,
                              nextDueDate: now.addingTimeInterval(30 * 86400)) // 未到期
        let paused = try m.addTemplate(merchant: "健身房", amount: 25, currency: "GBP",
                                       period: RecurringTemplate.periodMonthly,
                                       nextDueDate: now.addingTimeInterval(-86400))
        _ = try m.updateTemplate(paused, merchant: paused.merchant, amount: paused.amount,
                                 currency: paused.currency, categoryName: paused.categoryName,
                                 period: paused.period, nextDueDate: paused.nextDueDate,
                                 isActive: false)                              // 停用

        let due = m.dueTemplates(asOf: now)
        #expect(due.map(\.merchant) == ["房租"])
    }

    @Test("确认一期：按到期日记一笔账，然后推进一个周期")
    func loggingCreatesTransactionAndAdvances() throws {
        let m = try makeManager()
        let cal = Calendar.current
        let dueDate = cal.date(byAdding: .day, value: -3, to: Date())!
        let t = try m.addTemplate(merchant: "Netflix", amount: 9.99, currency: "GBP",
                                  categoryName: "订阅", period: RecurringTemplate.periodMonthly,
                                  nextDueDate: dueDate)

        let outcome = try m.logDueTemplate(t)
        #expect(outcome.wasDuplicate == false)
        #expect(outcome.transaction.date == dueDate)         // 账记在到期日，不是今天
        #expect(outcome.transaction.category == "订阅")
        #expect(t.nextDueDate == cal.date(byAdding: .month, value: 1, to: dueDate))
    }

    @Test("跳过一期：只推进，不记账")
    func skippingAdvancesWithoutLogging() throws {
        // ⚠️ 走的是 `updateTemplate`，不是已删除的 `skipDueTemplate` ——
        // 视图层（`RecurringTemplatesView.setNextDue`）用的就是这条路，理由写在那里：
        // `skipDueTemplate` 是 `try?` 吞错的，保存失败时一声不响而计数照加。
        // 断言的意图一个字没变：到期日前进一个周期，账本里一笔账都没多出来。
        let m = try makeManager()
        let cal = Calendar.current
        let dueDate = cal.date(byAdding: .day, value: -3, to: Date())!
        let t = try m.addTemplate(merchant: "Netflix", amount: 9.99, currency: "GBP",
                                  period: RecurringTemplate.periodMonthly, nextDueDate: dueDate)

        let advanced = TransactionManager.advanceDueDate(
            t.nextDueDate, period: t.period, anchorDay: t.anchorDay)
        _ = try m.updateTemplate(t, merchant: t.merchant, amount: t.amount,
                                 currency: t.currency, categoryName: t.categoryName,
                                 period: t.period, nextDueDate: advanced, isActive: t.isActive)

        #expect(t.nextDueDate == cal.date(byAdding: .month, value: 1, to: dueDate))
        let txCount = (try? m.context.fetchCount(FetchDescriptor<Transaction>())) ?? -1
        #expect(txCount == 0)
    }

    @Test("错过两期要确认两次 —— 每确认一次只补一期，逐期过目")
    func twoMissedPeriodsNeedTwoConfirmations() throws {
        let m = try makeManager()
        let cal = Calendar.current
        let now = Date()
        // 第一期在「两个月前再往后 5 天」→ 恰好第一、二期已到期，第三期还在未来。
        // （不能再往前挪 5 天：那样第三期也会落进过去，变成欠三期。）
        let firstDue = cal.date(byAdding: .day, value: 5,
                                to: cal.date(byAdding: .month, value: -2, to: now)!)!
        let t = try m.addTemplate(merchant: "房租", amount: 800, currency: "GBP",
                                  period: RecurringTemplate.periodMonthly, nextDueDate: firstDue)

        // 第一次确认：补第一期，模板仍然到期（第二期还欠着）。
        #expect(m.dueTemplates(asOf: now).count == 1)
        let first = try m.logDueTemplate(t)
        #expect(first.wasDuplicate == false)
        #expect(m.dueTemplates(asOf: now).count == 1)

        // 第二次确认：补第二期 —— 两期日期差一个月，幂等守卫不许误杀。
        let second = try m.logDueTemplate(t)
        #expect(second.wasDuplicate == false)
        #expect(m.dueTemplates(asOf: now).isEmpty)   // 补完了，下一期在未来

        // 账本里是日期各异的两笔。
        let txs = (try? m.context.fetch(FetchDescriptor<Transaction>())) ?? []
        #expect(txs.count == 2)
        #expect(Set(txs.map(\.date)).count == 2)
    }

    @Test("同一期连点两次「确认」→ 第二次如实报重复，但周期照常推进")
    func doubleConfirmingOnePeriodReportsDuplicate() throws {
        // 推进照常发生是刻意的：用户点两次「确认」表达的意图是「这期记上了」，
        // 守卫只负责别把同一期存成两笔。
        let m = try makeManager()
        let cal = Calendar.current
        let dueDate = cal.date(byAdding: .day, value: -3, to: Date())!
        let t = try m.addTemplate(merchant: "Netflix", amount: 9.99, currency: "GBP",
                                  period: RecurringTemplate.periodMonthly, nextDueDate: dueDate)

        _ = try m.logDueTemplate(t)
        // 模拟连点：把到期日拨回去再确认一次（同一期、同日期）。
        t.nextDueDate = dueDate
        let second = try m.logDueTemplate(t)
        #expect(second.wasDuplicate == true)
        let txCount = (try? m.context.fetchCount(FetchDescriptor<Transaction>())) ?? -1
        #expect(txCount == 1)
    }

    @Test("周与年也用 Calendar 推进 —— 不是 7×86400")
    func weeklyAndYearlyAdvanceViaCalendar() throws {
        let cal = Calendar.current
        let base = Date()
        #expect(TransactionManager.advanceDueDate(base, period: RecurringTemplate.periodWeekly)
                == cal.date(byAdding: .weekOfYear, value: 1, to: base))
        #expect(TransactionManager.advanceDueDate(base, period: RecurringTemplate.periodYearly)
                == cal.date(byAdding: .year, value: 1, to: base))
    }
}

// MARK: - 周期账的「日号」（V3 anchorDay）

@MainActor
struct RecurringAnchorDayTests {

    private let cal = Calendar.current

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9) throws -> Date {
        try #require(cal.date(from: DateComponents(year: y, month: m, day: d, hour: h)))
    }

    @Test("31 号的月度账逐期不掉：1/31 → 2/28 → 3/31 → 4/30 → 5/31")
    func monthlyAnchorSurvivesShortMonths() throws {
        // 这是整条 V3 存在的理由。旧行为（anchorDay = 0）在第二步就锁死 28：
        // 1/31 → 2/28 → 3/28 → 4/28 …，31 号的房租从此变成 28 号，且**再也回不去**。
        var due = try date(2026, 1, 31)
        let expected = [try date(2026, 2, 28), try date(2026, 3, 31),
                        try date(2026, 4, 30), try date(2026, 5, 31)]
        var got: [Date] = []
        for _ in expected.indices {
            due = TransactionManager.advanceDueDate(
                due, period: RecurringTemplate.periodMonthly, anchorDay: 31)
            got.append(due)
        }
        #expect(got == expected)
    }

    @Test("不必等二月 —— 31 号撞上任意一个 30 天的月份，旧行为就掉了")
    func degradationDoesNotNeedFebruary() throws {
        // 3/31 → 4/30 → 5/30 是旧行为；约 4/31 ≈ 13% 的月度模板一个月内就会遇到。
        var due = try date(2026, 3, 31)
        for expected in [try date(2026, 4, 30), try date(2026, 5, 31), try date(2026, 6, 30)] {
            due = TransactionManager.advanceDueDate(
                due, period: RecurringTemplate.periodMonthly, anchorDay: 31)
            #expect(due == expected)
        }
    }

    @Test("anchorDay 默认 0 = 一字不差的旧行为（老调用点不受影响）")
    func zeroAnchorKeepsLegacyBehaviour() throws {
        let jan31 = try date(2026, 1, 31)
        #expect(TransactionManager.advanceDueDate(jan31, period: RecurringTemplate.periodMonthly)
                == cal.date(byAdding: .month, value: 1, to: jan31))
        // 掉级的老行为原样保留：第二步给 3/28。
        let feb = TransactionManager.advanceDueDate(jan31, period: RecurringTemplate.periodMonthly)
        #expect(TransactionManager.advanceDueDate(feb, period: RecurringTemplate.periodMonthly)
                == (try date(2026, 3, 28)))
    }

    @Test("weekly 不看锚日；yearly 的闰日锚还能在下个闰年回到 2/29")
    func weeklyIgnoresAnchorAndYearlyRecovers() throws {
        let jan31 = try date(2026, 1, 31)
        #expect(TransactionManager.advanceDueDate(
            jan31, period: RecurringTemplate.periodWeekly, anchorDay: 31)
                == cal.date(byAdding: .weekOfYear, value: 1, to: jan31))

        var due = try date(2024, 2, 29)
        for expected in [try date(2025, 2, 28), try date(2026, 2, 28),
                         try date(2027, 2, 28), try date(2028, 2, 29)] {
            due = TransactionManager.advanceDueDate(
                due, period: RecurringTemplate.periodYearly, anchorDay: 29)
            #expect(due == expected)
        }
    }

    @Test("时分秒逐期保留 —— 21:40 建的房租每一期都还是 21:40")
    func timeOfDaySurvivesTheAnchorClamp() throws {
        let due = try date(2026, 1, 31, 21)
        let next = TransactionManager.advanceDueDate(
            due, period: RecurringTemplate.periodMonthly, anchorDay: 31)
        #expect(cal.component(.hour, from: next) == 21)
    }

    @Test("新建模板自动带上锚日 —— 视图层零改动")
    func addTemplateDerivesTheAnchor() throws {
        let m = try makeManager()
        let t = try m.addTemplate(merchant: "房租", amount: 1800, currency: "EUR",
                                  period: RecurringTemplate.periodMonthly,
                                  nextDueDate: try date(2026, 1, 31))
        #expect(t.anchorDay == 31)
    }

    @Test("在模板页把日期挪到别的日号 → 锚日跟着改（存量退化模板唯一的修复入口）")
    func editingTheDateResetsTheAnchor() throws {
        let m = try makeManager()
        let t = try m.addTemplate(merchant: "房租", amount: 1800, currency: "EUR",
                                  period: RecurringTemplate.periodMonthly,
                                  nextDueDate: try date(2026, 2, 28))
        #expect(t.anchorDay == 28)
        _ = try m.updateTemplate(t, merchant: t.merchant, amount: t.amount,
                                 currency: t.currency, categoryName: t.categoryName,
                                 period: t.period, nextDueDate: try date(2026, 3, 31),
                                 isActive: true)
        #expect(t.anchorDay == 31)
    }

    /// ⚠️ 这条是修法的成败所在，别删。
    @Test("「跳过这期」不许抹掉锚日 —— 跳过写回的是一个被钳过的日期")
    func skippingAPeriodKeepsTheAnchor() throws {
        // 跳过走 `updateTemplate`（视图层 `RecurringTemplatesView.setNextDue`）。
        // 锚日 31 的模板从 1/31 跳到 2/28，若写入口按当前日号无条件覆盖，
        // 锚日当场变成 28 —— 一整个 schema 版本的修法会被跳过按钮一键抹掉。
        // 这就是 `anchorDay(of:keeping:)` 里那个 `keeping:` 存在的全部理由。
        let m = try makeManager()
        let t = try m.addTemplate(merchant: "房租", amount: 1800, currency: "EUR",
                                  period: RecurringTemplate.periodMonthly,
                                  nextDueDate: try date(2026, 1, 31))

        // 视图层**当前**就是这么调的（不传 anchorDay）—— 先钉住这条真实路径。
        let advanced = TransactionManager.advanceDueDate(t.nextDueDate, period: t.period)
        #expect(advanced == (try date(2026, 2, 28)))
        _ = try m.updateTemplate(t, merchant: t.merchant, amount: t.amount,
                                 currency: t.currency, categoryName: t.categoryName,
                                 period: t.period, nextDueDate: advanced, isActive: true)
        #expect(t.anchorDay == 31, "跳过一期之后锚日必须还是 31")

        // 跳完之后确认下一期：仍然回到 31 号。
        _ = try m.logDueTemplate(t)
        #expect(t.nextDueDate == (try date(2026, 3, 31)))
    }

    /// ⚠️ 这条钉的是一个**还没闭合**的缺口，别把它读成「已经修好了」。
    @Test("从一个被钳过的日期再跳一次：调用方必须把 anchorDay 传进 advanceDueDate")
    func skippingFromAClampedDateNeedsTheAnchorPassedIn() throws {
        // 上一条覆盖的是「在锚日那天跳过」——两种调法结果相同，所以视图不传也没事。
        // 但**从 2/28（已被钳过）再跳一次**时两种调法就分家了：
        //   · 不传 anchorDay → 3/28，写回后 `keeping:` 判定 min(31,31)=31 ≠ 28 → 锚日退化成 28；
        //   · 传 anchorDay   → 3/31，锚日保住。
        // 所以 `RecurringTemplatesView.setNextDue` 那条推进**必须**带上 `template.anchorDay`。
        // 数据层这一半（默认值 0 = 旧行为、`keeping:` 不误伤）已经就位，缺的是那一个入参。
        let clampedDue = try date(2026, 2, 28)

        #expect(TransactionManager.advanceDueDate(
            clampedDue, period: RecurringTemplate.periodMonthly) == (try date(2026, 3, 28)))
        #expect(TransactionManager.advanceDueDate(
            clampedDue, period: RecurringTemplate.periodMonthly,
            anchorDay: 31) == (try date(2026, 3, 31)))

        // 带上锚日之后，写回也保住 31。
        let m = try makeManager()
        let t = try m.addTemplate(merchant: "房租", amount: 1800, currency: "EUR",
                                  period: RecurringTemplate.periodMonthly,
                                  nextDueDate: try date(2026, 1, 31))
        _ = try m.logDueTemplate(t)                       // → 2/28，锚日仍是 31
        #expect(t.nextDueDate == clampedDue)
        let advanced = TransactionManager.advanceDueDate(
            t.nextDueDate, period: t.period, anchorDay: t.anchorDay)
        _ = try m.updateTemplate(t, merchant: t.merchant, amount: t.amount,
                                 currency: t.currency, categoryName: t.categoryName,
                                 period: t.period, nextDueDate: advanced, isActive: true)
        #expect(t.nextDueDate == (try date(2026, 3, 31)))
        #expect(t.anchorDay == 31)
    }

    @Test("确认一期时用的是模板自己的锚日（不是当期日期的日号）")
    func loggingUsesTheStoredAnchor() throws {
        let m = try makeManager()
        let t = try m.addTemplate(merchant: "房租", amount: 1800, currency: "EUR",
                                  period: RecurringTemplate.periodMonthly,
                                  nextDueDate: try date(2026, 1, 31))
        _ = try m.logDueTemplate(t)
        #expect(t.nextDueDate == (try date(2026, 2, 28)))
        _ = try m.logDueTemplate(t)
        #expect(t.nextDueDate == (try date(2026, 3, 31)))
    }

    @Test("导出/导入往返带上锚日；v2 旧文件按到期日的日号回填")
    func anchorDaySurvivesExportImport() throws {
        let source = try makeManager()
        _ = try source.addTemplate(merchant: "房租", amount: 1800, currency: "EUR",
                                   period: RecurringTemplate.periodMonthly,
                                   nextDueDate: try date(2026, 1, 31))
        let data = try LedgerExport.makeEncoder()
            .encode(try LedgerExport.snapshot(context: source.context))
        let snapshot = try LedgerImport.decode(data)
        // ⚠️ 这个数每次动导出契约都要跟着改（V4 加 note；V5 一次加六列，R-L；
        //    **V6 模板加 entryKind**，R-R；**V7 加 splitTag/taxTag/warrantyUntil**，R-AA）
        //    —— 它是「导出契约变了却没人注意到」的读者，
        //    ⛔ 别把它改成 `>= 4` 那种永远不红的写法。
        #expect(snapshot.formatVersion == 10)
        #expect(snapshot.templates.first?.anchorDay == 31)

        let target = try makeManager()
        _ = try target.importSnapshot(snapshot)
        #expect(try #require(target.allTemplates().first).anchorDay == 31)

        // v2 旧文件：模板那一段没有 anchorDay —— 按 nextDueDate 的日号回填，
        // 与数据库 V2→V3 迁移同一口径，别让恢复出来的模板重新掉日号。
        let legacy = """
        {
          "formatVersion": 2,
          "exportedAt": "2026-01-05T10:00:00Z",
          "transactions": [], "categories": [], "rules": [],
          "templates": [{
            "id": "\(UUID().uuidString)", "merchant": "房租", "amount": 1800,
            "currency": "EUR", "period": "monthly",
            "nextDueDate": "2026-01-31T09:00:00Z", "isActive": true
          }]
        }
        """
        let old = try LedgerImport.decode(Data(legacy.utf8))
        let expectedDay = cal.component(
            .day, from: try #require(old.templates.first).nextDueDate)
        #expect(try #require(old.templates.first).anchorDay == expectedDay)
    }
}

// MARK: - 到期未确认的金额（首页三个数字里原来一分钱都没有）

@MainActor
struct DueTemplatesTotalTests {

    private let cal = Calendar.current

    /// 全部用**固定日期**，不用 `Date()` —— 这几条钉的是三个口径的边界，
    /// 跟着「今天是几号」漂会时灵时不灵（例如今天是 2 号时「三天前」就跨月了）。
    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9) throws -> Date {
        try #require(cal.date(from: DateComponents(year: y, month: m, day: d, hour: h)))
    }

    /// ⚠️⚠️ **凡是调 `upcomingRecurringTotal` / `upcomingRecurringAmounts` 的断言，
    /// 一律显式传 `startDay:`，⛔ 别走默认实参**（2026-08-21 R-AG，被一次假红逼出来的）。
    ///
    /// 默认实参会一路通到 `MonthPeriod.current` → `UserDefaults.standard`，而单测跑在
    /// **测试宿主 App 的模拟器沙箱**里 —— 上一次有人在这台机上截图/手点留下的
    /// `monthPeriodStartDay` 就成了这几条断言的月窗口。A/B 实证（同一份二进制、
    /// 同一个 derivedDataPath，只换目的机）：留着 `monthPeriodStartDay = 25` 的那台
    /// → 全量 **1976 passed / 1 failed**（红的就是下面 `overdueFromAPreviousMonthStillHasAnAmount`），
    /// 干净机 → **1977 / 0**。算术对得上：周期设成 25 日起时窗口是 `7/25–8/24`，
    /// 8/28 那期落在窗外 ⇒ 空；自然月下 8/28 落在 `8/11–9/1` 内 ⇒ 1800。
    ///
    /// ⭐ 这几条钉的是**「到期」与「待付」互不重复计**，跟月周期设置一点关系都没有 ——
    /// 所以钉死自然月不是在削弱断言，而是在**去掉一个本来就不该在场的自由度**。
    /// （`dueTemplates` / `dueTemplatesTotal` 那半边天生密封：它们一个 `MonthPeriod` 都不读，
    ///  碑在 `TransactionManager.dueTemplates` 上，所以下面不给它们传任何东西。）
    private let naturalMonth = MonthPeriod.natural

    @Test("逾期未确认的房租有金额了，且与「待付」天然互斥")
    func dueTotalAndUpcomingAreMutuallyExclusive() throws {
        // 场景：房租 €1800 在 8/7 到期、一直没确认，今天 8/10。
        // 旧状态下这笔钱在全 App 的三个数字里都是 0 —— 它只以「1 笔」的形式存在。
        let m = try makeManager()
        let today = try date(2026, 8, 10)
        _ = try m.addTemplate(merchant: "房租", amount: 1800, currency: "EUR",
                              period: RecurringTemplate.periodMonthly,
                              nextDueDate: try date(2026, 8, 7))

        let due = m.dueTemplatesTotal(asOf: today)
        #expect(due.map(\.currency) == ["EUR"])
        #expect(due.first?.total == 1800)
        // 与横幅的笔数结构性同源：同一个 fetch，不可能对不上。
        #expect(m.dueTemplates(asOf: today).count == 1)

        // 互斥：这一期已经在到期口径里了，「待付」不许再算它一次
        // （下一期 9/7 在下个月，本月的待付因此是空的）。
        #expect(m.upcomingRecurringTotal(inMonthOf: today, asOf: today,
                                         startDay: naturalMonth).isEmpty)
    }

    @Test("今天到期：到期口径算、待付不算 —— 不重复计")
    func dueTodayCountsOnceOnly() throws {
        let m = try makeManager()
        let today = try date(2026, 8, 10)
        _ = try m.addTemplate(merchant: "健身房", amount: 25, currency: "EUR",
                              period: RecurringTemplate.periodMonthly,
                              nextDueDate: try date(2026, 8, 10, 0))

        #expect(m.dueTemplatesTotal(asOf: today).first?.total == 25)
        // 下一期 9/10 在下个月 —— 本月「待付」里没有它。
        #expect(m.upcomingRecurringTotal(inMonthOf: today, asOf: today,
                                         startDay: naturalMonth).isEmpty)
    }

    @Test("跨月逾期照样有数 —— 这正是被否决的那个口径会给 0 的格子")
    func overdueFromAPreviousMonthStillHasAnAmount() throws {
        // 7/28 到期一直没确认、今天 8/10。提案原来的口径是「**本月内**且早于 cutoff 的期次」，
        // 这一格给空；而「待付」那边此时已经把 8/28 那期算成 €1,800 ——
        // 照原样实装，最常见的跨月逾期会渲染出「1 笔 · €0 待确认」。
        let m = try makeManager()
        let today = try date(2026, 8, 10)
        _ = try m.addTemplate(merchant: "房租", amount: 1800, currency: "EUR",
                              period: RecurringTemplate.periodMonthly,
                              nextDueDate: try date(2026, 7, 28))

        #expect(m.dueTemplatesTotal(asOf: today).first?.total == 1800)
        // 而且两个数字说的是**不同的期次**：逾期的是 7/28 那期，待付的是 8/28 那期。
        #expect(m.upcomingRecurringTotal(inMonthOf: today, asOf: today,
                                         startDay: naturalMonth)
                    .first(where: { $0.currency == "EUR" })?.total == 1800)
    }

    @Test("停用的模板不算；多币种分开列不合并")
    func pausedTemplatesAreExcludedAndCurrenciesStaySeparate() throws {
        let m = try makeManager()
        let today = try date(2026, 8, 10)
        let overdue = try date(2026, 8, 8)
        _ = try m.addTemplate(merchant: "房租", amount: 1800, currency: "EUR",
                              period: RecurringTemplate.periodMonthly, nextDueDate: overdue)
        _ = try m.addTemplate(merchant: "Netflix", amount: 9.99, currency: "GBP",
                              period: RecurringTemplate.periodMonthly, nextDueDate: overdue)
        let paused = try m.addTemplate(merchant: "健身房", amount: 25, currency: "EUR",
                                       period: RecurringTemplate.periodMonthly,
                                       nextDueDate: overdue)
        _ = try m.updateTemplate(paused, merchant: paused.merchant, amount: paused.amount,
                                 currency: paused.currency, categoryName: paused.categoryName,
                                 period: paused.period, nextDueDate: paused.nextDueDate,
                                 isActive: false)

        let totals = m.dueTemplatesTotal(asOf: today)
        #expect(totals.count == 2)                      // 两个币种两行，绝不合并
        #expect(totals.first(where: { $0.currency == "EUR" })?.total == 1800)  // 25 没混进来
        #expect(totals.first(where: { $0.currency == "GBP" })?.total == 9.99)
    }

    @Test("一笔都没到期时是空数组，不是一行 0")
    func nothingDueGivesAnEmptyList() throws {
        let m = try makeManager()
        let today = try date(2026, 8, 10)
        _ = try m.addTemplate(merchant: "Netflix", amount: 9.99, currency: "GBP",
                              period: RecurringTemplate.periodMonthly,
                              nextDueDate: try date(2026, 8, 25))
        #expect(m.dueTemplatesTotal(asOf: today).isEmpty)
    }
}

// MARK: - Schema 迁移
//
// v7（T，2026-11-09）：1.0 的 V1→V8 迁移链整族删了 —— v7 是全新库、不带 1.0 数据（用户决策 #4），
// 冻结副本 `LedgerSchemaV1…V8` 与 `LedgerMigrationPlan` 已随 C1 删除。

// MARK: - 概览统计的地基（monthRange / monthOverMonthDelta / 币种归一）

@MainActor
struct OverviewDerivationTests {

    @Test("monthRange 在「月初 00:00 不存在」的时区里也必须与下个月严丝合缝相接")
    func monthRangeNeverOverlapsTheNextMonth() throws {
        // America/Asuncion 2017-10-01 当地零点被夏令时跳过（00:00 → 01:00）。
        // 手算版（月初 + 加一个月）在这里给出的上界比十一月的下界晚一小时，
        // 两个月**重叠 3600 秒** —— 一笔 2017-11-01 当地零点的账（`parseAIDate` 产出的
        // 就是当地零点）会同时落进十月和十一月，`monthTotals` 各算一次。
        // 全球扫描（443 时区 × 2015–2035 × 12 月 = 111,636 组合）里手算版只有 3 处这种洞：
        // Asuncion 2017-10、Asuncion 2023-10、Asia/Amman 2016-04。
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: "America/Asuncion"))

        func anchor(_ y: Int, _ m: Int) throws -> Date {
            try #require(cal.date(from: DateComponents(year: y, month: m, day: 15, hour: 12)))
        }

        let october = TransactionManager.monthRange(of: try anchor(2017, 10), calendar: cal)
        let november = TransactionManager.monthRange(of: try anchor(2017, 11), calendar: cal)
        #expect(october.end == november.start, "十月的上界必须就是十一月的下界")

        // 那笔账只能落进十一月。
        let txDate = try #require(cal.date(from: DateComponents(year: 2017, month: 11, day: 1)))
        #expect(!(txDate >= october.start && txDate < october.end))
        #expect(txDate >= november.start && txDate < november.end)

        // Asia/Amman 2016-04 是同一族（调研那版漏掉的第三处）。
        var amman = Calendar(identifier: .gregorian)
        amman.timeZone = try #require(TimeZone(identifier: "Asia/Amman"))
        let april = TransactionManager.monthRange(
            of: try #require(amman.date(from: DateComponents(year: 2016, month: 4, day: 15))),
            calendar: amman)
        let may = TransactionManager.monthRange(
            of: try #require(amman.date(from: DateComponents(year: 2016, month: 5, day: 15))),
            calendar: amman)
        #expect(april.end == may.start)
    }

    @Test("目标市场的区间一秒都没变 —— 换 API 不是换语义")
    func monthRangeIsUnchangedForNormalTimeZones() throws {
        for id in ["Europe/London", "Europe/Berlin", "Europe/Zurich", "Europe/Lisbon"] {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = try #require(TimeZone(identifier: id))
            for month in 1...12 {
                let anchor = try #require(
                    cal.date(from: DateComponents(year: 2026, month: month, day: 15, hour: 12)))
                let range = TransactionManager.monthRange(of: anchor, calendar: cal)
                let start = try #require(
                    cal.date(from: cal.dateComponents([.year, .month], from: anchor)))
                #expect(range.start == start)
                #expect(range.end == cal.date(byAdding: .month, value: 1, to: start))
            }
        }
    }

    @Test("monthOverMonthDelta：传与不传 precomputedThisMonth 结果逐元素相同")
    func precomputedThisMonthDoesNotChangeTheAnswer() throws {
        let m = try makeManager()
        let cal = Calendar.current
        let thisMonth = try #require(cal.date(from: DateComponents(year: 2026, month: 8, day: 10)))
        let lastMonth = try #require(cal.date(from: DateComponents(year: 2026, month: 7, day: 10)))

        // 两个月、三个币种，覆盖「只在本月出现」「只在上月出现」「两个月都有」。
        _ = try m.save(amount: 100, currency: "EUR", merchant: "A", date: thisMonth)
        _ = try m.save(amount: 40, currency: "GBP", merchant: "B", date: thisMonth)
        _ = try m.save(amount: 70, currency: "EUR", merchant: "C", date: lastMonth)
        _ = try m.save(amount: 15, currency: "CHF", merchant: "D", date: lastMonth)

        let plain = m.monthOverMonthDelta(inMonthOf: thisMonth)
        let precomputed = m.monthOverMonthDelta(
            inMonthOf: thisMonth, precomputedThisMonth: m.monthTotals(inMonthOf: thisMonth))

        #expect(plain.map(\.currency) == precomputed.map(\.currency))
        #expect(plain.map(\.delta) == precomputed.map(\.delta))
        // 顺带钉住答案本身，免得两边一起错还判成通过。
        #expect(plain.first(where: { $0.currency == "EUR" })?.delta == 30)
        #expect(plain.first(where: { $0.currency == "GBP" })?.delta == 40)
        #expect(plain.first(where: { $0.currency == "CHF" })?.delta == -15)
    }

    /// `monthlyNetTotals` 是分析页 hero 卡里那排 12 个月迷你柱的数据源。
    /// 三件事一起钉：**只吃指定币种**（永不跨币种求和的结构性版本）、
    /// **逐月铺满**（没有账的月份必须是 0 而不是缺一根柱子 —— 缺月的柱图会把
    /// 「那个月没花钱」画成「那个月不存在」）、**净额口径**（退款是负数直接抵消，
    /// 与 hero 那个合计同口径，否则柱子和它头上的数对不上）。
    @Test("monthlyNetTotals：只吃指定币种、逐月铺满、退款按净额抵消")
    func monthlyNetTotalsIsSingleCurrencyAndGapless() throws {
        let m = try makeManager()
        let cal = Calendar.current
        func day(_ month: Int) throws -> Date {
            try #require(cal.date(from: DateComponents(year: 2026, month: month, day: 10, hour: 12)))
        }

        _ = try m.save(amount: 100, currency: "GBP", merchant: "A", date: try day(6))
        _ = try m.save(amount: -30, currency: "GBP", merchant: "A", date: try day(6))
        // 七月只有欧元 —— 那一根 GBP 柱子必须是 0，不是 999，也不是消失。
        _ = try m.save(amount: 999, currency: "EUR", merchant: "B", date: try day(7))
        _ = try m.save(amount: 50, currency: "GBP", merchant: "C", date: try day(8))

        let bars = m.monthlyNetTotals(endingIn: try day(8), currency: "GBP", months: 3)
        #expect(bars.count == 3)
        #expect(bars.map(\.total) == [70, 0, 50])
        // 旧 → 新，锚点就是各月月初（横轴是时间轴，顺序不许由字典遍历决定）。
        #expect(bars.map(\.monthStart) == [
            TransactionManager.monthRange(of: try day(6)).start,
            TransactionManager.monthRange(of: try day(7)).start,
            TransactionManager.monthRange(of: try day(8)).start
        ])
    }

    @Test("save() 的币种归一：\" gbp \" 落库成 GBP，monthTotals 只有一行")
    func savedCurrencyIsTrimmedAndUppercased() throws {
        // 不归一时 `Dictionary(grouping:by:\.currencyCode)` 会把 GBP / gbp / "GBP "
        // 分成三组，而它们 `.formatted(.currency(code:))` 渲染**逐字节相同** ——
        // 概览卡上堆出两三行一模一样的「£…」，用户完全无从判断发生了什么。
        let m = try makeManager()
        let day = try #require(
            Calendar.current.date(from: DateComponents(year: 2026, month: 8, day: 10)))
        _ = try m.save(amount: 10, currency: " gbp ", merchant: "A", date: day)
        _ = try m.save(amount: 20, currency: "GBP", merchant: "B", date: day)
        _ = try m.save(amount: 30, currency: "GBP ", merchant: "C", date: day)

        let totals = m.monthTotals(inMonthOf: day)
        #expect(totals.map(\.currency) == ["GBP"])
        #expect(totals.first?.total == 60)
    }

    @Test("空币种回落本币；非 ISO 码原样保留（改写它是静默篡改一笔账的币种）")
    func emptyCurrencyFallsBackButUnknownCodesAreKept() throws {
        let m = try makeManager()
        let empty = try m.save(amount: 10, currency: "   ", merchant: "A").transaction
        #expect(empty.currencyCode == HomeCurrency.current)
        // 非 ISO 码可能是用户真的在用的记账单位（点数、代币…）—— 只归一大小写。
        let odd = try m.save(amount: 10, currency: " pts ", merchant: "B").transaction
        #expect(odd.currencyCode == "PTS")
    }

    @Test("幂等守卫的币种一维用归一后的值 —— 大小写不同不算「另一笔」")
    func idempotencyGuardComparesNormalisedCurrency() throws {
        let m = try makeManager()
        _ = try m.save(amount: 2.50, currency: "GBP", merchant: "Costa")
        let second = try m.save(amount: 2.50, currency: "gbp", merchant: "Costa")
        #expect(second.wasDuplicate == true)
    }

    @Test("模板的币种必填 —— 空币种抛错，不替用户静默选一个")
    func templateRejectsAnEmptyCurrency() throws {
        let m = try makeManager()
        #expect(throws: LedgerIntentError.self) {
            try m.addTemplate(merchant: "房租", amount: 1800, currency: "  ",
                              period: RecurringTemplate.periodMonthly, nextDueDate: Date())
        }
        let t = try m.addTemplate(merchant: "房租", amount: 1800, currency: " eur ",
                                  period: RecurringTemplate.periodMonthly, nextDueDate: Date())
        #expect(t.currency == "EUR")
        #expect(throws: LedgerIntentError.self) {
            try m.updateTemplate(t, merchant: t.merchant, amount: t.amount, currency: "",
                                 categoryName: nil, period: t.period,
                                 nextDueDate: t.nextDueDate, isActive: true)
        }
    }
}

// MARK: - 商户币种记忆（§0.10 二期：证据议会的 history 家族）

@MainActor
struct MerchantCurrencyHistoryTests {

    private func day(_ offset: Int) -> Date {
        Date().addingTimeInterval(TimeInterval(offset) * 86400)
    }

    @Test("多数决：同商户 2×GBP + 1×EUR → (GBP, 2)")
    func majorityWins() throws {
        let m = try makeManager()
        _ = try m.save(amount: 10, currency: "GBP", merchant: "Tesco", date: day(-3))
        _ = try m.save(amount: 11, currency: "GBP", merchant: "Tesco", date: day(-2))
        _ = try m.save(amount: 12, currency: "EUR", merchant: "Tesco", date: day(-1))
        let history = m.merchantCurrencyHistory(for: "Tesco")
        #expect(history?.code == "GBP")
        #expect(history?.count == 2)
    }

    @Test("并列取最近：1×GBP（旧）+ 1×EUR（新）→ EUR")
    func tieGoesToTheMostRecent() throws {
        // 平票时账本没有多数意见，最近一笔最能代表「当前的消费习惯」——
        // 旅行回国后第一笔就把默认掰回来，不用等票数过半。
        let m = try makeManager()
        _ = try m.save(amount: 10, currency: "GBP", merchant: "FamilyMart", date: day(-5))
        _ = try m.save(amount: 11, currency: "EUR", merchant: "FamilyMart", date: day(-1))
        let history = m.merchantCurrencyHistory(for: "FamilyMart")
        #expect(history?.code == "EUR")
        #expect(history?.count == 1)
    }

    @Test("三级归一化与 matchingRule 同款：门店号/大小写不挡路，别家商户不掺和")
    func normalisedMatchingMirrorsTheRuleTable() throws {
        // 银行流水里的商户名带噪音（TESCO STORES 3421），归一化匹配是「分类闭环」
        // 能工作的前提 —— 币种记忆必须走同一口径，否则同一家店两套答案。
        let m = try makeManager()
        _ = try m.save(amount: 10, currency: "GBP", merchant: "TESCO STORES 3421", date: day(-2))
        #expect(m.merchantCurrencyHistory(for: "Tesco")?.code == "GBP")
        #expect(m.merchantCurrencyHistory(for: "tesco")?.code == "GBP")
        // 别家商户绝不掺和 —— 记忆是按店派生的，不是全账本的常用币种。
        #expect(m.merchantCurrencyHistory(for: "Starbucks") == nil)
    }

    @Test("空账本 / 空商户名 → nil（首次商户诚实止损，议会里 history 家族缺席）")
    func emptyLedgerOrBlankMerchantYieldsNothing() throws {
        let m = try makeManager()
        #expect(m.merchantCurrencyHistory(for: "Tesco") == nil)
        #expect(m.merchantCurrencyHistory(for: "   ") == nil)
    }

    /// 陈账 C / U19「币种历史不被查」的读者：入口闸是 `DraftAudit.isUnusableMerchant`，⛔ 不只是空串。
    ///
    /// ⚠️ 账本里**真的攒着**这些状态词 / 哨兵行（旧版本存进来的、或用户手打的），而且都是同一种币 ——
    ///   闸只挡空串时，「支付成功」会查出 HKD、`none` / `Done` 会查出 JPY：所有没认出店名的截图
    ///   共用一个币种桶，给议会喂一张权重 1.0 的 off-image 票。
    /// ⭐ Tesco 是正对照：同一本账里真商户照查不误（⛔ 别把闸收成「一律不查」）。
    @Test("付款状态词 / 哨兵不是一家店：账本里攒着同名行也不查币种历史")
    func paymentStatusWordsNeverQueryHistory() throws {
        let m = try makeManager()
        // ⚠️ 金额各不相同：save 的 60 秒幂等守卫锚在「同商户同金额同币种同一天」上。
        for (i, name) in ["支付成功", "支付成功", "支付成功",
                          "Payment Complete", "Payment Complete", "Payment Complete"].enumerated() {
            _ = try m.save(amount: Double(20 + i), currency: "HKD", merchant: name, date: day(-1 - i))
        }
        for (i, name) in ["none", "none", "Done", "Done"].enumerated() {
            _ = try m.save(amount: Double(500 + i), currency: "JPY", merchant: name, date: day(-1 - i))
        }
        _ = try m.save(amount: 10, currency: "GBP", merchant: "Tesco", date: day(-2))
        _ = try m.save(amount: 11, currency: "GBP", merchant: "Tesco", date: day(-3))

        for status in ["支付成功", "Payment Complete", "  PAYMENT   COMPLETE  ",
                       "none", "Done", "ＰＡＩＤ"] {
            #expect(DraftAudit.isUnusableMerchant(status), "\(status) 应是状态词 / 哨兵")
            #expect(m.merchantCurrencyHistory(for: status) == nil,
                    "\(status) 不是一家店，却查出了币种历史")
        }
        let tesco = m.merchantCurrencyHistory(for: "Tesco")
        #expect(tesco?.code == "GBP")
        #expect(tesco?.count == 2)
    }
}

// v7（T）：1.0 的「跳过的撤销凭据」那一组（`RecurringDueSheet.undoCredentialIsValid`）随 1.0 周期账到期页删了 ——
// v7 的跳过 / 撤销由 E3 `BillsEngine` + E5 撤销执行器管，单测在 `financeTests/V7/Engines/E3`、`E5`。
