//
//  SaveInsightTests.swift
//  financeTests
//
//  钉住保存洞察引擎(Services/SaveInsight.swift + TransactionManager.saveInsightFact)的行为:
//
//  · 1/3 闸门是**确定性**的:同种子永远同答案;具体种子的 true/false 与
//    30,000 个连续毫秒种子的命中率(0.3329)都直接钉死 —— 这是纯函数,没有「碰运气」。
//  · 种子 = createdAt 毫秒时间戳:亚毫秒抖动不换种子,+1ms 必换。
//  · pick 的优先级(largest > categoryWeek > nthVisit)与逐条撤退;
//    币种严格圈定(金额类事实绝不跨币种);商户分桶委托 merchantBuckets 既有语义
//    (amazon.co.uk 与 Amazon 是同一家,不重测其内部)。
//  · 诚实规则:上周 0 不出对比、月最大并列不出、Uncategorized/空分类不出周对比、
//    空商户不出第 N 次、交易日不在本周不出周对比、全月只此一笔什么都不说、退款恒 nil。
//  · 文案:zh/en 双档、「本月/月名」诚实分叉、英文序数格式化(11th 不是 11st)、
//    金额经 MoneyFormatter.string 跟设备地区；断言用同一格式化契约对拍、不硬编码符号位。
//  · 适配器:谓词压库侧的行为断言 —— 隔月大额不进月窗、周窗横跨两个月。
//
//  所有钉死的具体值都先在 macOS 命令行用同一份算法实证过(实装侧 scratch 脚本),
//  这里没有一个「我觉得应该是」的数字。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 测试专用的确定性日历

/// 固定公历 + 周一起始 + 伦敦时区:周界/月界与测试机的地区设置脱钩,全平台同答案。
/// 2026-08-12 是周三 —— 本周(周一起始)= 8/10–8/16,上周 = 8/3–8/9。
private let pinnedCalendar: Calendar = {
    var cal = Calendar(identifier: .gregorian)
    cal.locale = Locale(identifier: "en_GB")
    cal.firstWeekday = 2
    cal.timeZone = TimeZone(identifier: "Europe/London")!
    return cal
}()

private func pinnedDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
    pinnedCalendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
}

/// 适配器测试用**设备日历**构造日期 —— saveInsightFact 内部就是 Calendar.current,
/// 两边必须同一本日历,否则「同月/同周」的断言在换时区的机器上说的不是同一件事。
/// 日期都刻意选在月中/周三附近:周日起始与周一起始两种约定下分组结论相同。
private func deviceDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
    Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
}

/// 内存容器 + 当前 schema(V3),与 DataLayerV2Tests.makeManager 同款(那边是 private,拷不了)。
@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

// MARK: - 1/3 闸门(确定性)

struct SaveInsightRollsTests {

    @Test("钉死具体种子的答案 —— 搅拌常数或取模口径一动这里就红")
    func pinnedSeeds() {
        #expect(SaveInsight.rolls(seed: 0) == false)
        #expect(SaveInsight.rolls(seed: 1) == false)
        #expect(SaveInsight.rolls(seed: 2) == false)
        #expect(SaveInsight.rolls(seed: 3) == true)
        #expect(SaveInsight.rolls(seed: 42) == false)
        #expect(SaveInsight.rolls(seed: 1_723_456_789_123) == false)
        #expect(SaveInsight.rolls(seed: 1_786_000_000_000) == false)
        #expect(SaveInsight.rolls(seed: 1_786_000_000_001) == true)
    }

    @Test("同种子幂等 —— 重绘/重进列表不闪变、intent 与 App 两侧一致的根")
    func sameSeedSameAnswer() {
        for seed: UInt64 in [0, 7, 42, 1_786_000_000_001] {
            let first = SaveInsight.rolls(seed: seed)
            for _ in 0..<10 {
                #expect(SaveInsight.rolls(seed: seed) == first)
            }
        }
    }

    @Test("连续 30,000 个毫秒种子命中率在 [0.32, 0.35] —— 「约 1/3」是真话")
    func hitRateBand() {
        // 起点 = 2026-08 附近的真实毫秒时间戳;确定性算法,连具体命中数都钉得住。
        let base: UInt64 = 1_786_000_000_000
        var hits = 0
        for i in 0..<30_000 where SaveInsight.rolls(seed: base &+ UInt64(i)) { hits += 1 }
        let rate = Double(hits) / 30_000
        #expect(rate >= 0.32 && rate <= 0.35, "命中率 \(rate)")
        #expect(hits == 9_986)
    }

    @Test("chance 边界:0 永不出(不许 trap),1 恒出")
    func chanceEdges() {
        #expect(SaveInsight.rolls(seed: 5, chance: 0) == false)
        #expect(SaveInsight.rolls(seed: 5, chance: 1) == true)
    }
}

// MARK: - 种子(createdAt 毫秒)

struct SaveInsightSeedTests {

    @Test("毫秒精度:亚毫秒抖动同种子,+1ms 必换种子")
    func millisecondPrecision() {
        let a = Date(timeIntervalSince1970: 1_723_456_789.123)
        let b = Date(timeIntervalSince1970: 1_723_456_789.1234)   // 亚毫秒 → 四舍五入同一毫秒
        let c = Date(timeIntervalSince1970: 1_723_456_789.124)
        #expect(SaveInsight.seed(for: a) == 1_723_456_789_123)
        #expect(SaveInsight.seed(for: b) == SaveInsight.seed(for: a))
        #expect(SaveInsight.seed(for: c) == SaveInsight.seed(for: a) + 1)
    }

    @Test("同一个 Date 永远同一个种子")
    func sameDateSameSeed() {
        let d = Date()
        #expect(SaveInsight.seed(for: d) == SaveInsight.seed(for: d))
    }
}

// MARK: - pick:优先级与逐条撤退

struct SaveInsightPickPriorityTests {

    // 2026-08-12(周三)为「现在」;saved 是本周本月的一笔 Groceries EUR 100。
    private let now = pinnedDate(2026, 8, 12)
    private let saved = SaveInsight.Row(merchant: "Tesco", category: "Groceries",
                                        currency: "EUR", amount: 100, date: pinnedDate(2026, 8, 12))
    /// 上周同分类同币种的一笔 —— 让周对比成立(20 → 100)。
    private let tescoLastWeek = SaveInsight.Row(merchant: "Tesco", category: "Groceries",
                                                currency: "EUR", amount: 20, date: pinnedDate(2026, 8, 4))
    /// 月内更大的一笔(别的分类/商户)—— 用来压掉 largest。
    private let bigRent = SaveInsight.Row(merchant: "Rent Co", category: "Housing",
                                          currency: "EUR", amount: 500, date: pinnedDate(2026, 8, 2))

    @Test("三事实同时成立 → 取 largest(稀有度序)")
    func allEligiblePicksLargest() {
        let fact = SaveInsight.pick(saved: saved, monthRows: [saved, tescoLastWeek],
                                    weekWindowRows: [saved, tescoLastWeek],
                                    calendar: pinnedCalendar, now: now)
        #expect(fact == .largestThisMonth(amount: 100, currency: "EUR"))
    }

    @Test("撤掉 largest(月内出现更大一笔)→ 降级到 categoryWeek,金额如实带对照")
    func withoutLargestPicksCategoryWeek() {
        let fact = SaveInsight.pick(saved: saved, monthRows: [saved, tescoLastWeek, bigRent],
                                    weekWindowRows: [saved, tescoLastWeek],
                                    calendar: pinnedCalendar, now: now)
        #expect(fact == .categoryWeek(category: "Groceries", currency: "EUR",
                                      thisWeek: 100, lastWeek: 20))
    }

    /// §7-42：周对比那两个金额是**同一句话里同时印出来的两个数**
    /// （「Dining · 本周 £0,03（上周 £0,02）」），所以它们必须走显示基准
    /// （`Σ round(aᵢ)`）—— 裸 `reduce` 出来的和交给 `.formatted(.currency)` 渲染，
    /// 走的是格式化器的**半偶**，与全 App 的就近远离零分家。
    /// ⭐ 语料形状：同分类同币种**多笔**且带亚最小单位尾巴，否则两套口径压不出分家。
    @Test("§7-42:周对比的两个金额走显示基准(逐笔取整再求和)")
    func categoryWeekSumsUseDisplayBasis() {
        let saved = SaveInsight.Row(merchant: "Cafe", category: "Dining",
                                    currency: "GBP", amount: 0.005, date: pinnedDate(2026, 8, 12))
        let alsoThisWeek = SaveInsight.Row(merchant: "Cafe", category: "Dining",
                                           currency: "GBP", amount: 0.005, date: pinnedDate(2026, 8, 11))
        let lastWeekA = SaveInsight.Row(merchant: "Cafe", category: "Dining",
                                        currency: "GBP", amount: 0.005, date: pinnedDate(2026, 8, 5))
        let lastWeekB = SaveInsight.Row(merchant: "Cafe", category: "Dining",
                                        currency: "GBP", amount: 0.005, date: pinnedDate(2026, 8, 4))
        let another = SaveInsight.Row(merchant: "Rent Co", category: "Housing",
                                      currency: "GBP", amount: 300, date: pinnedDate(2026, 8, 2))
        // 本周两笔 £0.005 → 逐笔取整 0.01+0.01 = £0.02（裸求和是 £0.01）；上周同理 £0.02。
        // ⚠️ 两边相等时「本周 > 上周」不成立 → 整条事实**不出**，这正是修好之后的诚实行为：
        //    改动前裸求和给 0.01 vs 0.01 也不出 —— 所以再加一笔把本周推到 £0.03。
        let third = SaveInsight.Row(merchant: "Cafe", category: "Dining",
                                    currency: "GBP", amount: 0.005, date: pinnedDate(2026, 8, 10))
        let fact = SaveInsight.pick(saved: saved,
                                    monthRows: [saved, alsoThisWeek, third, lastWeekA, lastWeekB, another],
                                    weekWindowRows: [saved, alsoThisWeek, third, lastWeekA, lastWeekB],
                                    calendar: pinnedCalendar, now: now)
        #expect(fact == .categoryWeek(category: "Dining", currency: "GBP",
                                      thisWeek: 0.03, lastWeek: 0.02),
                "周对比没走显示基准：\(String(describing: fact))")
    }

    @Test("再撤掉周对比(周窗为空)→ 降级到 nthVisit,n 含刚存这笔且 n≥2")
    func withoutWeekPicksNthVisit() {
        let fact = SaveInsight.pick(saved: saved, monthRows: [saved, tescoLastWeek, bigRent],
                                    weekWindowRows: [],
                                    calendar: pinnedCalendar, now: now)
        #expect(fact == .nthVisitThisMonth(merchant: "Tesco", n: 2))
    }

    @Test("三条都不成立 → nil(什么都不显示)")
    func nothingEligibleIsNil() {
        let fact = SaveInsight.pick(saved: saved, monthRows: [saved, bigRent],
                                    weekWindowRows: [],
                                    calendar: pinnedCalendar, now: now)
        #expect(fact == nil)
    }
}

// MARK: - pick:币种圈定与商户分桶

struct SaveInsightScopingTests {

    private let now = pinnedDate(2026, 8, 12)

    @Test("EUR 500 不干扰 GBP 200 的月最大 —— 金额类事实严格圈定在 saved 的币种内")
    func largestIsCurrencyScoped() {
        let saved = SaveInsight.Row(merchant: "Ikea", category: "Home",
                                    currency: "GBP", amount: 200, date: pinnedDate(2026, 8, 12))
        let gbpSmall = SaveInsight.Row(merchant: "Boots", category: "Health",
                                       currency: "GBP", amount: 50, date: pinnedDate(2026, 8, 3))
        let eurBig = SaveInsight.Row(merchant: "Trip", category: "Travel",
                                     currency: "EUR", amount: 500, date: pinnedDate(2026, 8, 5))
        let fact = SaveInsight.pick(saved: saved, monthRows: [saved, gbpSmall, eurBig],
                                    weekWindowRows: [], calendar: pinnedCalendar, now: now)
        #expect(fact == .largestThisMonth(amount: 200, currency: "GBP"))
    }

    @Test("周对比只累加同币种 —— 上周的 EUR 999 不进 GBP 的和")
    func weekComparisonIsCurrencyScoped() {
        let saved = SaveInsight.Row(merchant: "Cafe", category: "Dining",
                                    currency: "GBP", amount: 200, date: pinnedDate(2026, 8, 12))
        let gbpLastWeek = SaveInsight.Row(merchant: "Cafe Two", category: "Dining",
                                          currency: "GBP", amount: 10, date: pinnedDate(2026, 8, 5))
        let eurLastWeek = SaveInsight.Row(merchant: "Cafe EU", category: "Dining",
                                          currency: "EUR", amount: 999, date: pinnedDate(2026, 8, 5))
        let rentGBP = SaveInsight.Row(merchant: "Rent Co", category: "Housing",
                                      currency: "GBP", amount: 300, date: pinnedDate(2026, 8, 2))
        // rentGBP 压掉 largest;若 EUR 999 漏进上周和,1009 > 200 会把周对比整个掐死 ——
        // 断言到具体金额就能同时证明「没漏进去」。
        let fact = SaveInsight.pick(saved: saved, monthRows: [saved, gbpLastWeek, rentGBP],
                                    weekWindowRows: [saved, gbpLastWeek, eurLastWeek],
                                    calendar: pinnedCalendar, now: now)
        #expect(fact == .categoryWeek(category: "Dining", currency: "GBP",
                                      thisWeek: 200, lastWeek: 10))
    }

    @Test("amazon.co.uk 与 Amazon 数成同一家(委托 merchantBuckets),事实回显原始拼写")
    func merchantBucketsAreDelegated() {
        let saved = SaveInsight.Row(merchant: "amazon.co.uk", category: "Shopping",
                                    currency: "EUR", amount: 50, date: pinnedDate(2026, 8, 12))
        let other = SaveInsight.Row(merchant: "Amazon", category: "Shopping",
                                    currency: "EUR", amount: 50, date: pinnedDate(2026, 8, 3))
        // 两笔同额 → largest 并列不成立;周窗空 → 只剩 nthVisit。
        let fact = SaveInsight.pick(saved: saved, monthRows: [saved, other],
                                    weekWindowRows: [], calendar: pinnedCalendar, now: now)
        #expect(fact == .nthVisitThisMonth(merchant: "amazon.co.uk", n: 2))
    }
}

// MARK: - pick:诚实规则

struct SaveInsightHonestyTests {

    private let now = pinnedDate(2026, 8, 12)
    /// 月内更大的一笔,专职压掉 largest,让目标判据单独受测。
    private let bigger = SaveInsight.Row(merchant: "Rent Co", category: "Housing",
                                         currency: "EUR", amount: 900, date: pinnedDate(2026, 8, 2))

    @Test("上周 0 → 不出周对比(拿 0 当参照是编故事)")
    func zeroLastWeekIsSilent() {
        let saved = SaveInsight.Row(merchant: "Tesco", category: "Groceries",
                                    currency: "EUR", amount: 100, date: pinnedDate(2026, 8, 12))
        let fact = SaveInsight.pick(saved: saved, monthRows: [saved, bigger],
                                    weekWindowRows: [saved], calendar: pinnedCalendar, now: now)
        #expect(fact == nil)
    }

    @Test("月最大并列 → 不出(「最大」变半真)")
    func tiedLargestIsSilent() {
        let saved = SaveInsight.Row(merchant: "Tesco", category: "Groceries",
                                    currency: "EUR", amount: 100, date: pinnedDate(2026, 8, 12))
        let peer = SaveInsight.Row(merchant: "Aldi", category: "Groceries",
                                   currency: "EUR", amount: 100, date: pinnedDate(2026, 8, 3))
        let fact = SaveInsight.pick(saved: saved, monthRows: [saved, peer],
                                    weekWindowRows: [], calendar: pinnedCalendar, now: now)
        #expect(fact == nil)
    }

    @Test("Uncategorized 不出周对比 —— 哨兵值不是用户的话")
    func uncategorizedHasNoWeekFact() {
        let saved = SaveInsight.Row(merchant: "Shop", category: "Uncategorized",
                                    currency: "EUR", amount: 40, date: pinnedDate(2026, 8, 12))
        let lastWeek = SaveInsight.Row(merchant: "Shop B", category: "Uncategorized",
                                       currency: "EUR", amount: 10, date: pinnedDate(2026, 8, 5))
        let fact = SaveInsight.pick(saved: saved, monthRows: [saved, bigger],
                                    weekWindowRows: [saved, lastWeek],
                                    calendar: pinnedCalendar, now: now)
        #expect(fact == nil)
    }

    @Test("空分类不出周对比")
    func emptyCategoryHasNoWeekFact() {
        let saved = SaveInsight.Row(merchant: "Shop", category: "",
                                    currency: "EUR", amount: 40, date: pinnedDate(2026, 8, 12))
        let lastWeek = SaveInsight.Row(merchant: "Shop B", category: "",
                                       currency: "EUR", amount: 10, date: pinnedDate(2026, 8, 5))
        let fact = SaveInsight.pick(saved: saved, monthRows: [saved, bigger],
                                    weekWindowRows: [saved, lastWeek],
                                    calendar: pinnedCalendar, now: now)
        #expect(fact == nil)
    }

    @Test("商户归一化后为空(纯符号)→ 不出第 N 次")
    func unbucketableMerchantHasNoVisitFact() {
        let saved = SaveInsight.Row(merchant: "###", category: "Misc",
                                    currency: "EUR", amount: 50, date: pinnedDate(2026, 8, 12))
        let other = SaveInsight.Row(merchant: "###", category: "Misc",
                                    currency: "EUR", amount: 50, date: pinnedDate(2026, 8, 3))
        let fact = SaveInsight.pick(saved: saved, monthRows: [saved, other],
                                    weekWindowRows: [], calendar: pinnedCalendar, now: now)
        #expect(fact == nil)
    }

    @Test("交易日不在当前自然周(补记上周的账)→ 不出周对比")
    func outOfCurrentWeekHasNoWeekFact() {
        let saved = SaveInsight.Row(merchant: "Cafe", category: "Dining",
                                    currency: "EUR", amount: 60, date: pinnedDate(2026, 8, 5))
        let priorWeek = SaveInsight.Row(merchant: "Cafe B", category: "Dining",
                                        currency: "EUR", amount: 10, date: pinnedDate(2026, 7, 29))
        let fact = SaveInsight.pick(saved: saved, monthRows: [saved, bigger],
                                    weekWindowRows: [saved, priorWeek],
                                    calendar: pinnedCalendar, now: now)
        #expect(fact == nil)
    }

    @Test("全月同币种只有这一笔 → 什么都不说(不吹空场第一名,n=1 也不报)")
    func lonelyTransactionIsSilent() {
        let saved = SaveInsight.Row(merchant: "Tesco", category: "Groceries",
                                    currency: "EUR", amount: 100, date: pinnedDate(2026, 8, 12))
        let fact = SaveInsight.pick(saved: saved, monthRows: [saved],
                                    weekWindowRows: [], calendar: pinnedCalendar, now: now)
        #expect(fact == nil)
    }

    @Test("退款(负数金额)恒 nil —— 哪怕别的判据全都成立")
    func refundIsAlwaysSilent() {
        let refund = SaveInsight.Row(merchant: "Tesco", category: "Groceries",
                                     currency: "EUR", amount: -5, date: pinnedDate(2026, 8, 12))
        let a = SaveInsight.Row(merchant: "Tesco", category: "Groceries",
                                currency: "EUR", amount: 100, date: pinnedDate(2026, 8, 12))
        let b = SaveInsight.Row(merchant: "Tesco", category: "Groceries",
                                currency: "EUR", amount: 20, date: pinnedDate(2026, 8, 4))
        let fact = SaveInsight.pick(saved: refund, monthRows: [refund, a, b],
                                    weekWindowRows: [refund, a, b],
                                    calendar: pinnedCalendar, now: now)
        #expect(fact == nil)
    }
}

// MARK: - 文案

struct SaveInsightTextTests {

    private let now = pinnedDate(2026, 8, 12)
    private let txSameMonth = pinnedDate(2026, 8, 12)
    private let txJuly = pinnedDate(2026, 7, 15)

    @Test("nthVisit:「本月/月名」诚实分叉,zh/en 双档")
    func nthVisitText() {
        let fact = SaveInsight.Fact.nthVisitThisMonth(merchant: "Tesco", n: 4)
        #expect(SaveInsight.text(fact, txDate: txSameMonth, lang: "zh-Hans",
                                 now: now, calendar: pinnedCalendar) == "Tesco · 本月第 4 次")
        #expect(SaveInsight.text(fact, txDate: txSameMonth, lang: "en",
                                 now: now, calendar: pinnedCalendar) == "Tesco · 4th time this month")
        // 跳月补记 7 月的账,说「本月第 4 次」是假话 —— 必须点名月份。
        #expect(SaveInsight.text(fact, txDate: txJuly, lang: "zh-Hans",
                                 now: now, calendar: pinnedCalendar) == "Tesco · 7月第 4 次")
        #expect(SaveInsight.text(fact, txDate: txJuly, lang: "en",
                                 now: now, calendar: pinnedCalendar) == "Tesco · 4th time in July")
    }

    @Test("英文序数走格式化 —— 2nd/3rd/11th/21st 全对,手写 st/nd/rd 会在 11–13 翻车")
    func englishOrdinals() {
        for (n, expected) in [(2, "2nd"), (3, "3rd"), (11, "11th"), (21, "21st")] {
            let text = SaveInsight.text(.nthVisitThisMonth(merchant: "M", n: n),
                                        txDate: txSameMonth, lang: "en",
                                        now: now, calendar: pinnedCalendar)
            #expect(text == "M · \(expected) time this month")
        }
    }

    @Test("categoryWeek:金额经 MoneyFormatter(跟设备地区;全 App 印钱的唯一出口)")
    func categoryWeekText() {
        let fact = SaveInsight.Fact.categoryWeek(category: "Dining", currency: "EUR",
                                                 thisWeek: 58, lastWeek: 42)
        let x = MoneyFormatter.string(58, code: "EUR")
        let y = MoneyFormatter.string(42, code: "EUR")
        #expect(SaveInsight.text(fact, txDate: txSameMonth, lang: "zh-Hans",
                                 now: now, calendar: pinnedCalendar)
                == "Dining · 本周 \(x)(上周 \(y))")
        #expect(SaveInsight.text(fact, txDate: txSameMonth, lang: "en",
                                 now: now, calendar: pinnedCalendar)
                == "Dining · \(x) this week (\(y) last week)")
    }

    /// U84(2026-10-18):这句原来走裸 `.formatted(.currency)`。判据同 `BudgetStoreTests`:负数看真减号、
    /// ≥1000 看与 `MoneyFormatter` 同串,⛔ 不断言绝对的 U+202F。
    /// (本周净额为负 = 这一类这周退得比花得多,生产里是真会出现的形态。)
    @Test("categoryWeek:负数是真减号、≥1000 与 MoneyFormatter 同串")
    func categoryWeekGoesThroughMoneyFormatter() {
        let fact = SaveInsight.Fact.categoryWeek(category: "Dining", currency: "EUR",
                                                 thisWeek: -12.5, lastWeek: 1234.5)
        for lang in ["zh-Hans", "en"] {
            let text = SaveInsight.text(fact, txDate: txSameMonth, lang: lang,
                                        now: now, calendar: pinnedCalendar)
            let scalars = Set(text.unicodeScalars.map(\.value))
            #expect(scalars.contains(0x2212))
            #expect(!scalars.contains(0x002D))
            #expect(text.contains(MoneyFormatter.string(1234.5, code: "EUR")))
        }
    }

    @Test("largest:「本月/月名」诚实分叉;刻意不带金额(刚存那笔用户正看着)")
    func largestText() {
        let fact = SaveInsight.Fact.largestThisMonth(amount: 120, currency: "EUR")
        #expect(SaveInsight.text(fact, txDate: txSameMonth, lang: "zh-Hans",
                                 now: now, calendar: pinnedCalendar) == "本月最大一笔")
        #expect(SaveInsight.text(fact, txDate: txSameMonth, lang: "en",
                                 now: now, calendar: pinnedCalendar) == "Largest this month")
        #expect(SaveInsight.text(fact, txDate: txJuly, lang: "zh-Hans",
                                 now: now, calendar: pinnedCalendar) == "7月最大一笔")
        #expect(SaveInsight.text(fact, txDate: txJuly, lang: "en",
                                 now: now, calendar: pinnedCalendar) == "Largest in July")
    }

    @Test("⭐ 跳月补记的月名在 fr/de/es/pt 下是各自的月份名,不是中文「7月」")
    func monthNameIsLocalizedNotChinese() {
        // 这一条钉的是 `L()` 的回填口径:译文模板里的 %@ 用的是**中文侧**捕获的实参。
        // 调用点一旦为中文侧算「7月」、为英文侧算「July」,fr/de/es/pt 拿到的就是
        // 「译文模板 + 中文实参」——`Plus élevé en 7月`。中英两档逐字正常,
        // 静态译文体检与全表扫描都看不见(它们从不回填 %@)。
        let expected = ["fr": "juillet", "de": "Juli", "es": "julio", "pt": "julho"]
        let facts: [SaveInsight.Fact] = [
            .nthVisitThisMonth(merchant: "Tesco", n: 4),
            .largestThisMonth(amount: 120, currency: "EUR"),
        ]
        for fact in facts {
            for (lang, month) in expected {
                let text = SaveInsight.text(fact, txDate: txJuly, lang: lang,
                                            now: now, calendar: pinnedCalendar)
                #expect(text.contains(month), "\(lang) 没有用本地月名:\(text)")
                #expect(!text.contains("月"), "\(lang) 漏出了中文月名:\(text)")
            }
        }
    }

    @Test("文案红线:任何模板任何语言都不含「该/超/太/建议」")
    func noJudgmentWords() {
        let facts: [SaveInsight.Fact] = [
            .nthVisitThisMonth(merchant: "Tesco", n: 4),
            .categoryWeek(category: "Dining", currency: "EUR", thisWeek: 58, lastWeek: 42),
            .largestThisMonth(amount: 120, currency: "EUR"),
        ]
        for fact in facts {
            for lang in ["zh-Hans", "en"] {
                for txDate in [txSameMonth, txJuly] {
                    let text = SaveInsight.text(fact, txDate: txDate, lang: lang,
                                                now: now, calendar: pinnedCalendar)
                    for banned in ["该", "超", "太", "建议"] {
                        #expect(!text.contains(banned), "「\(banned)」出现在:\(text)")
                    }
                }
            }
        }
    }
}

// MARK: - 里程碑(轮 7:绕过 1/3 闸门的计数事实)

struct SaveInsightMilestoneTests {

    private let now = pinnedDate(2026, 8, 12)

    @Test("档位表恰为 {100, 500, 1000, 5000, 10000} —— 契约 §1 逐字")
    func milestoneTableIsPinned() {
        #expect(SaveInsight.milestones == Set([100, 500, 1000, 5000, 10000]))
    }

    @Test("文案:事实句、无感叹号、无表扬;不随「本月/月名」分叉(计数与月份无关)")
    func milestoneText() {
        let fact = SaveInsight.Fact.milestone(n: 100)
        #expect(SaveInsight.text(fact, txDate: pinnedDate(2026, 8, 12), lang: "zh-Hans",
                                 now: now, calendar: pinnedCalendar) == "这是第 100 笔账")
        #expect(SaveInsight.text(fact, txDate: pinnedDate(2026, 8, 12), lang: "en",
                                 now: now, calendar: pinnedCalendar) == "Entry #100")
        // 跳月补记也不分叉 —— txDate 在 7 月,文案一字不变(「第 100 笔」与月份无关)。
        #expect(SaveInsight.text(fact, txDate: pinnedDate(2026, 7, 15), lang: "zh-Hans",
                                 now: now, calendar: pinnedCalendar) == "这是第 100 笔账")
        // 红线:无「该/超/太/建议」、无感叹号(事实句,不是庆祝弹窗)。
        for lang in ["zh-Hans", "en"] {
            let text = SaveInsight.text(.milestone(n: 10000), txDate: now, lang: lang,
                                        now: now, calendar: pinnedCalendar)
            for banned in ["该", "超", "太", "建议", "!", "!"] {
                #expect(!text.contains(banned), "「\(banned)」出现在:\(text)")
            }
        }
    }
}

// MARK: - 适配器(in-memory 容器):谓词压库侧的行为断言

@MainActor
struct SaveInsightAdapterTests {

    @Test("月最大:同币种圈定 + 隔月大额不进月窗")
    func largestScopedByCurrencyAndMonth() throws {
        let m = try makeManager()
        // 同月小额(同币种)、同月大额(别的币种)、隔月巨额(同币种)—— 只有第一者参与判定。
        _ = try m.save(amount: 20, currency: "EUR", merchant: "Bakery",
                       date: deviceDate(2026, 8, 10), category: "Groceries")
        _ = try m.save(amount: 999, currency: "GBP", merchant: "Rent Co",
                       date: deviceDate(2026, 8, 10), category: "Housing")
        _ = try m.save(amount: 5000, currency: "EUR", merchant: "Trip",
                       date: deviceDate(2026, 7, 10), category: "Travel")
        let saved = try m.save(amount: 300, currency: "EUR", merchant: "Ikea",
                               date: deviceDate(2026, 8, 15), category: "Home").transaction
        let fact = m.saveInsightFact(for: saved, now: deviceDate(2026, 8, 15))
        #expect(fact == .largestThisMonth(amount: 300, currency: "EUR"))
    }

    @Test("第 N 次:amazon.co.uk 与 Amazon 经真容器仍数成同一家,n 含刚存这笔")
    func nthVisitMergesBucketsThroughContainer() throws {
        let m = try makeManager()
        // Aldi 100 压掉 largest;Amazon 放在 8/1(两种周起始约定下都在上上周之外、
        // 也不在本周)→ 周对比不成立,只剩 nthVisit。
        _ = try m.save(amount: 100, currency: "EUR", merchant: "Aldi",
                       date: deviceDate(2026, 8, 3), category: "Groceries")
        _ = try m.save(amount: 20, currency: "EUR", merchant: "Amazon",
                       date: deviceDate(2026, 8, 1), category: "Shopping")
        let saved = try m.save(amount: 30, currency: "EUR", merchant: "amazon.co.uk",
                               date: deviceDate(2026, 8, 15), category: "Shopping").transaction
        let fact = m.saveInsightFact(for: saved, now: deviceDate(2026, 8, 15))
        #expect(fact == .nthVisitThisMonth(merchant: "amazon.co.uk", n: 2))
    }

    @Test("周对比跨月:窗口横跨 8/9 两个月,月行 fetch 只锚交易所在月")
    func weekWindowStraddlesMonths() throws {
        let m = try makeManager()
        // 2026-09-02 是周三:上周(周一起始 8/24–8/30;周日起始 8/23–8/29)都含 8/26。
        let now = deviceDate(2026, 9, 2)
        _ = try m.save(amount: 30, currency: "EUR", merchant: "Cafe A",
                       date: deviceDate(2026, 8, 26), category: "Dining")     // 上周,在 8 月
        _ = try m.save(amount: 900, currency: "EUR", merchant: "Rent Co",
                       date: deviceDate(2026, 9, 1), category: "Housing")     // 压掉 9 月的 largest
        let saved = try m.save(amount: 40, currency: "EUR", merchant: "Cafe B",
                               date: now, category: "Dining").transaction
        let fact = m.saveInsightFact(for: saved, now: now)
        // 8/26 的 30 能当上周参照 = 周窗谓词真的横跨了月界;40 > 30 → 事实成立。
        #expect(fact == .categoryWeek(category: "Dining", currency: "EUR",
                                      thisWeek: 40, lastWeek: 30))
    }

    @Test("退款直接 nil —— 适配器层零 fetch 的那道闸")
    func refundReturnsNilThroughAdapter() throws {
        let m = try makeManager()
        _ = try m.save(amount: 20, currency: "EUR", merchant: "Tesco",
                       date: deviceDate(2026, 8, 10), category: "Groceries")
        let refund = try m.save(amount: -30, currency: "EUR", merchant: "Tesco",
                                date: deviceDate(2026, 8, 15), category: "Groceries").transaction
        #expect(m.saveInsightFact(for: refund, now: deviceDate(2026, 8, 15)) == nil)
    }

    // MARK: 里程碑(fetchCount 全账本,恰好命中才开口)

    @Test("里程碑:第 99 笔沉默、第 100 笔恰好命中、第 101 笔又沉默")
    func milestoneExactHitAndMiss() throws {
        let m = try makeManager()
        // 前 98 笔直接 insert(绕开 save 的逐笔备份写盘,测试快;计数口径只看行数)。
        for i in 0..<98 {
            m.context.insert(Transaction(amount: Double(i + 1), currencyCode: "EUR",
                                         merchant: "Bulk \(i)", date: deviceDate(2026, 8, 1)))
        }
        try m.context.save()
        let t99 = try m.save(amount: 500, currency: "EUR", merchant: "NinetyNine",
                             date: deviceDate(2026, 8, 2)).transaction
        #expect(m.milestoneFact(afterSaving: t99) == nil)                    // 99:还没到
        let t100 = try m.save(amount: 600, currency: "EUR", merchant: "Hundred",
                              date: deviceDate(2026, 8, 3)).transaction
        #expect(m.milestoneFact(afterSaving: t100) == .milestone(n: 100))    // 恰好命中
        let t101 = try m.save(amount: 700, currency: "EUR", merchant: "HundredOne",
                              date: deviceDate(2026, 8, 4)).transaction
        #expect(m.milestoneFact(afterSaving: t101) == nil)                   // 错过即沉默
    }

    @Test("退款也是一笔账:第 100 笔是退款照样命中 —— 数的是记账动作,与 pick 的退款沉默刻意不同")
    func milestoneCountsRefunds() throws {
        let m = try makeManager()
        for i in 0..<99 {
            m.context.insert(Transaction(amount: Double(i + 1), currencyCode: "EUR",
                                         merchant: "Bulk \(i)", date: deviceDate(2026, 8, 1)))
        }
        try m.context.save()
        let refund = try m.save(amount: -30, currency: "EUR", merchant: "Tesco",
                                date: deviceDate(2026, 8, 15)).transaction
        #expect(m.milestoneFact(afterSaving: refund) == .milestone(n: 100))
        // 同一笔的常规洞察仍然沉默(退款恒 nil)——
        // `milestoneFact ?? (rolls ? saveInsightFact : nil)` 的顺序保证这句话说得出来。
        #expect(m.saveInsightFact(for: refund, now: deviceDate(2026, 8, 15)) == nil)
    }
}
