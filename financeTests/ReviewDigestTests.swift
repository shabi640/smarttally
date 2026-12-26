//
//  ReviewDigestTests.swift
//  financeTests
//
//  钉住回顾引擎（Services/ReviewDigest.swift）的口径。
//
//  最重要的一组是 **Top3 parity**（契约 §2-12）：`ReviewDigest.topCategories`
//  的语义必须与概览卡原实现（`TransactionListView.swift:1178-1204` 的
//  `categoryBuckets` + `topCategories`）逐字一致 —— LIST-UI 把概览卡换成调这份
//  纯函数之后，这组测试曾是「回顾页 Top3 == 概览卡 Top3」的结构性担保。
//  2026-10-22 注：概览卡分类胶囊带 2026-09-03 已删；如今对拍保留的原实现，
//  钉住回顾页与查动词分类榜仍在消费的分桶契约，不证明账单页还在画 Top3。
//  测试里保留一份**原实现的逐字复刻**做随机对拍：将来任何人改动排序/过滤，
//  两边只要漂移一丝就会在这里炸开。
//  ⚠️ 那份复刻钉的是**无表档**（2026-08-24 起：`topCategories` 的默认实参就是无表档）。
//  折算档的排序契约在 §7-77 那一轮换过一次（按折算值排序与截断）、2026-08-25 又补了
//  撞平那一级（折算值 → 同币种原币金额 → "币种|桶键"），由本文件「折算档的排序契约」
//  那一段单独钉 —— ⛔ 别拿无表档的复刻去当折算档的验收标准。
//
//  钱学（折算/差额）不在这里重复验证数学 —— 那是 CurrencyConversionTests 的地盘；
//  这里只钉「digest 与 OverviewConversion.resolve 给出同一个数」（同口径担保）。
//

import Testing
import Foundation
@testable import finance

struct ReviewDigestTests {

    // MARK: - 工具

    /// 固定伦敦时区的日历：这些测试不许跟着跑测试的机器的时区漂。
    private static var londonCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        Self.londonCalendar.date(from: DateComponents(year: year, month: month,
                                                      day: day, hour: hour))!
    }

    private func row(_ amount: Double, _ currency: String,
                     category: String = "Dining", merchant: String = "Tesco",
                     date: Date? = nil, createdAt: Date? = nil,
                     entryKind: String? = nil, splitTag: String? = nil) -> ReviewRow {
        let d = date ?? self.date(2026, 7, 10)
        return ReviewRow(amount: amount, currencyCode: currency, merchant: merchant,
                         category: category, date: d, createdAt: createdAt ?? d,
                         entryKind: entryKind, splitTag: splitTag)
    }

    /// 全币种都查得到的表（base EUR；1 GBP = 2 EUR，方便手算）。
    private var table: ExchangeRateTable {
        ExchangeRateTable.sanitized(base: "EUR", day: "2026-08-10", quoteDate: nil,
                                    rawRates: ["EUR": 1.0, "GBP": 0.5, "CHF": 1.0])
    }

    /// 含 JPY 的表（base EUR；1 EUR = 0.5 GBP = 150 JPY ⇒ 1 GBP = 300 JPY）。
    /// ⚠️ 刻意选 JPY：0 位小数 + 面额比欧系大两个数量级，正是 §7-77 / V1 的病灶形状
    ///（「原币面额最大的桶折算后最小」）。手算：5000 JPY → £16,67；300 GBP → £300,00。
    private var yenTable: ExchangeRateTable {
        ExchangeRateTable.sanitized(base: "EUR", day: "2026-08-24", quoteDate: nil,
                                    rawRates: ["EUR": 1.0, "GBP": 0.5, "JPY": 150])
    }

    // MARK: - Top3：口径逐条

    @Test("桶内净额：同分类同币种的退款先抵消，净额>0 才进 Top3")
    func bucketsNetRefundsBeforeRanking() {
        let rows: [(category: String, currency: String, amount: Double, entryKind: String?)] = [
            ("Dining", "EUR", 30, nil), ("Dining", "EUR", 12, nil),        // 净 42
            ("Transport", "EUR", 40, nil),
            ("Shopping", "EUR", 20, nil), ("Shopping", "EUR", -25, nil)    // 净 -5 → 不进
        ]
        let top = ReviewDigest.topCategories(rows: rows, limit: 3)
        #expect(top.map(\.category) == ["Dining", "Transport"])
        #expect(top[0].total == 42)
        #expect(top[1].total == 40)
    }

    @Test("键里带币种：EUR 餐饮与 CHF 餐饮是两个桶，绝不合并")
    func currencyIsPartOfTheBucketKey() {
        let rows: [(category: String, currency: String, amount: Double, entryKind: String?)] = [
            ("Dining", "EUR", 30, nil), ("Dining", "CHF", 30, nil)
        ]
        let top = ReviewDigest.topCategories(rows: rows, limit: 3)
        #expect(top.count == 2)
        #expect(Set(top.map(\.currency)) == ["EUR", "CHF"])
    }

    @Test("并列序与现状一致：金额相同按 \"币种|分类\" 升序 —— 不定序会让胶囊每次刷新换位置")
    func tieBreakMatchesLegacyBucketID() {
        let rows: [(category: String, currency: String, amount: Double, entryKind: String?)] = [
            ("Transport", "EUR", 40, nil), ("Coffee", "EUR", 40, nil), ("Coffee", "CHF", 40, nil)
        ]
        let top = ReviewDigest.topCategories(rows: rows, limit: 3)
        // id 升序："CHF|Coffee" < "EUR|Coffee" < "EUR|Transport"
        #expect(top.map { "\($0.currency)|\($0.category)" }
                == ["CHF|Coffee", "EUR|Coffee", "EUR|Transport"])
    }

    @Test("limit 生效，且输入顺序打乱不改变输出（确定性）")
    func deterministicAndLimited() {
        let rows: [(category: String, currency: String, amount: Double, entryKind: String?)] = [
            ("A", "EUR", 10, nil), ("B", "EUR", 20, nil), ("C", "EUR", 30, nil), ("D", "EUR", 40, nil)
        ]
        let top = ReviewDigest.topCategories(rows: rows, limit: 3)
        let topShuffled = ReviewDigest.topCategories(rows: rows.reversed(), limit: 3)
        #expect(top.map(\.category) == ["D", "C", "B"])
        #expect(topShuffled.map(\.category) == top.map(\.category))
    }

    // MARK: - Top3：与概览卡原实现的随机对拍（parity）

    /// **概览卡原实现的逐字复刻**（`TransactionListView.swift:1178-1204` 现状）。
    /// ⛔ 这份复刻是对拍基准，改它 = 改验收标准，不许「顺手优化」。
    /// ⚠️ 它是**无表档**的基准（原实现只有这一档）；折算档另有一组用例，见文件头。
    private func legacyTopCategories(
        _ rows: [(category: String, currency: String, amount: Double, entryKind: String?)]
    ) -> [(category: String, currency: String, total: Double)] {
        struct BucketKey: Hashable { let category: String; let currency: String }
        struct CategoryBucket { let category: String; let currency: String; let total: Double
                                var id: String { "\(currency)|\(category)" } }
        var buckets: [BucketKey: Double] = [:]
        for row in rows {
            buckets[BucketKey(category: row.category, currency: row.currency),
                    default: 0] += row.amount
        }
        var ranked: [CategoryBucket] = []
        for (key, total) in buckets where total > 0 {
            ranked.append(CategoryBucket(category: key.category,
                                         currency: key.currency,
                                         total: total))
        }
        ranked.sort { (a: CategoryBucket, b: CategoryBucket) -> Bool in
            a.total != b.total ? a.total > b.total : a.id < b.id
        }
        return Array(ranked.prefix(3)).map { (category: $0.category,
                                              currency: $0.currency,
                                              total: $0.total) }
    }

    @Test("随机对拍 2000 组：无表档的 ReviewDigest.topCategories ≡ 概览卡原实现")
    func parityWithOverviewCardAlgorithm() {
        // ⚠️ 走的是**默认实参**（= 无表档）。这条钉的是「§7-77 那次改排序对没有汇率表的
        // 账本零行为变化」—— 折算档的验收标准在下面那一段，⛔ 两者不许互相顶替。
        // 确定性 LCG —— 测试失败要能复现。
        var seed: UInt64 = 0x5EED_2026
        func next() -> UInt64 { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return seed }
        let categories = ["Dining", "Transport", "Groceries", "Shopping", "Coffee", "Uncategorized"]
        let currencies = ["EUR", "GBP", "CHF"]

        for _ in 0..<2000 {
            var rows: [(category: String, currency: String, amount: Double, entryKind: String?)] = []
            for _ in 0..<(next() % 12) {
                // 金额取整分制（±5000 分）——刻意含负数（退款）与会撞出并列的档位。
                let cents = Int64(next() % 10001) - 5000
                rows.append((category: categories[Int(next() % 6)],
                             currency: currencies[Int(next() % 3)],
                             amount: Double(cents) / 100.0,
                             entryKind: nil))
            }
            let mine = ReviewDigest.topCategories(rows: rows, limit: 3)
            let legacy = legacyTopCategories(rows)
            #expect(mine.count == legacy.count)
            for (a, b) in zip(mine, legacy) {
                // ⚠️ 2026-08-15 轮 18（§7-42）：金额比较从 `==` 换成**逐最小货币单位**相等。
                // 桶合计现在走显示基准（`Σ round(aᵢ)`，末尾对和再取一次整），
                // 而对照组是裸 `reduce` —— 两者在**用户看得见的每一分上完全一样**，
                // 但二进制位模式不同（三个已取整的分量加起来是 `1177.3999999999999`，
                // 而 `1177.40` 最近的那个 double 是另一个位模式，`==` 当场为假）。
                // ⛔ 这不是把验收标准放松：`CurrencyBreakdown.total` 的不变量从轮 17 起
                //    就是同一句话（见那份注释里「刻意不是二进制逐位相等」那一段）。
                let scale = pow(10.0, Double(MoneyRounding.minorUnits(a.currency)))
                #expect(a.category == b.category && a.currency == b.currency
                        && Int((a.total * scale).rounded()) == Int((b.total * scale).rounded()))
            }
        }
    }

    // MARK: - 折算档与概览卡同口径

    @Test("digest 的 converted/delta 与 OverviewConversion.resolve 给出同一个数")
    func convertedTierMatchesResolve() {
        // ⚠️ 2026-08-14 轮 17：`resolve` 的入参从「按币种的合计」换成了
        // 「按币种的**每一笔**」（`CurrencyAmounts`，显示基准，§7-22）。
        // 这条 parity 契约要求两边**喂同一份东西** —— 所以对照组这里也逐笔构造，
        // ⛔ 别退回 `digest.totals`：那是丢掉逐笔信息之后的产物，
        // 拿它当对照等于把被否决的口径当成基准。
        let rows = [row(100, "GBP"), row(50, "EUR", category: "Transport")]
        let previous = [row(30, "GBP", date: date(2026, 6, 10)), row(10, "EUR", date: date(2026, 6, 11))]
        let digest = ReviewDigest.make(rows: rows, previousRows: previous,
                                       target: "EUR", table: table,
                                       calendar: Self.londonCalendar)
        let resolved = OverviewConversion.resolve(
            spent: [CurrencyAmounts(currency: "GBP", amounts: [100]),
                    CurrencyAmounts(currency: "EUR", amounts: [50])],
            upcoming: [],
            previous: [CurrencyAmounts(currency: "GBP", amounts: [30]),
                       CurrencyAmounts(currency: "EUR", amounts: [10])],
            target: "EUR", table: table)
        #expect(digest.converted != nil)
        #expect(digest.converted?.total == resolved?.spent.total)
        #expect(digest.delta != nil)
        #expect(digest.delta == resolved?.delta)
        // 手算复核：本期 100×2+50 = 250，上期 30×2+10 = 70，恒定汇率差额 = 180。
        #expect(digest.converted?.total == 250)
        #expect(digest.delta == 180)
    }

    @Test("⭐ digest 的 hero 走显示基准：逐笔折算取整再求和（回顾页 = 概览卡 = 段头）")
    func heroUsesPerRowDisplayBasis() throws {
        // 三杯 €2,45、主币种 GBP、1 EUR = 0.855 GBP —— §7-22 的最小复现。
        // 回顾页 hero 与概览卡 hero 是「逐字同口径」的契约，所以这一条同时钉住两页。
        let fx = ExchangeRateTable.sanitized(base: "EUR", day: "2026-08-14", quoteDate: nil,
                                             rawRates: ["EUR": 1.0, "GBP": 0.855])
        let rows = [row(2.45, "EUR"), row(2.45, "EUR"), row(2.45, "EUR"),
                    row(10.00, "GBP", category: "Transport")]   // 第二种币：撑开折算档
        let digest = ReviewDigest.make(rows: rows, previousRows: [],
                                       target: "GBP", table: fx,
                                       calendar: Self.londonCalendar)
        let converted = try #require(digest.converted)
        // 逐笔：2.09 × 3 + 10.00 = 16.27。旧口径会给 16.28。
        #expect(converted.total == 16.27)
        // 合计 = 分量之和（sheet 上那几行加起来）。
        #expect(MoneyRounding.round(converted.components.reduce(0) { $0 + $1.converted }, to: "GBP")
                == converted.total)
    }

    @Test("假基线护栏：上期没有账 → delta nil、hasPreviousData false")
    func emptyPreviousMeansNoDelta() {
        let digest = ReviewDigest.make(rows: [row(100, "GBP"), row(50, "EUR")],
                                       previousRows: [],
                                       target: "EUR", table: table,
                                       calendar: Self.londonCalendar)
        #expect(digest.converted != nil)     // 本期照样折算
        #expect(digest.delta == nil)
        #expect(digest.hasPreviousData == false)
        #expect(digest.stackedDeltas.isEmpty)
    }

    @Test("全有或全无：一个币种查不到表 → converted nil，整页回退堆叠")
    func allOrNothingConversion() {
        // JPY 不在表里（是合法 ISO 码，能通过 sanitized 的筛，只是查不到汇率）。
        let digest = ReviewDigest.make(rows: [row(100, "EUR"), row(5000, "JPY")],
                                       previousRows: [],
                                       target: "EUR", table: table,
                                       calendar: Self.londonCalendar)
        #expect(digest.converted == nil)
        #expect(digest.totals.count == 2)    // 堆叠档的数还在
        #expect(digest.largest == nil)       // 多币种且折算不了 → 最大一笔整行省略
    }

    @Test("单币种区间：不需要表也不折算（needsRates 闸），converted 恒 nil")
    func singleCurrencyNeverConverts() {
        let digest = ReviewDigest.make(rows: [row(40, "EUR"), row(10, "EUR")],
                                       previousRows: [],
                                       target: "EUR", table: table,
                                       calendar: Self.londonCalendar)
        #expect(digest.converted == nil)
        #expect(digest.totals.count == 1)
        #expect(digest.totals[0].currency == "EUR")
        #expect(digest.totals[0].total == 50)
    }

    // MARK: - 最大一笔（三档）

    @Test("折算档按折算值比大小 —— 原币面额大的那笔不一定赢")
    func largestComparesConvertedValues() {
        // 110 EUR vs 100 GBP（=200 EUR）：面额 110 > 100，折算后 GBP 那笔才是最大。
        let gbp = row(100, "GBP", merchant: "John Lewis")
        let eur = row(110, "EUR", merchant: "Rewe")
        let digest = ReviewDigest.make(rows: [eur, gbp], previousRows: [],
                                       target: "EUR", table: table,
                                       calendar: Self.londonCalendar)
        #expect(digest.largest?.row == gbp)
        #expect(digest.largest?.converted == 200)
    }

    @Test("单币种档按原值比，converted = nil")
    func largestSingleCurrencyUsesOriginalValue() {
        let big = row(80, "EUR", merchant: "IKEA")
        let digest = ReviewDigest.make(rows: [row(30, "EUR"), big], previousRows: [],
                                       target: "EUR", table: table,
                                       calendar: Self.londonCalendar)
        #expect(digest.largest?.row == big)
        #expect(digest.largest?.converted == nil)
    }

    @Test("退款不参与最大一笔 —— 绝对值再大也不是「最大一笔消费」")
    func refundsNeverWinLargest() {
        let expense = row(20, "EUR")
        let digest = ReviewDigest.make(rows: [row(-500, "EUR", category: "Shopping"), expense],
                                       previousRows: [],
                                       target: "EUR", table: table,
                                       calendar: Self.londonCalendar)
        #expect(digest.largest?.row == expense)

        let onlyRefunds = ReviewDigest.make(rows: [row(-500, "EUR")], previousRows: [],
                                            target: "EUR", table: table,
                                            calendar: Self.londonCalendar)
        #expect(onlyRefunds.largest == nil)
    }

    @Test("并列时取日期早的那笔（顺序必须确定）")
    func largestTieBreaksByEarlierDate() {
        let early = row(50, "EUR", merchant: "A", date: date(2026, 7, 2))
        let late = row(50, "EUR", merchant: "B", date: date(2026, 7, 20))
        let digest = ReviewDigest.make(rows: [late, early], previousRows: [],
                                       target: "EUR", table: table,
                                       calendar: Self.londonCalendar)
        #expect(digest.largest?.row == early)
    }

    // MARK: - 堆叠档差额（假基线护栏）

    @Test("堆叠差额只报上期真有过的币种，且 0 差额不进")
    func stackedDeltasRespectFakeBaselineGuard() {
        let rows = [row(100, "EUR"), row(40, "GBP"), row(25, "CHF")]
        let previous = [row(80, "EUR", date: date(2026, 6, 5)),
                        row(25, "CHF", date: date(2026, 6, 6))]
        let digest = ReviewDigest.make(rows: rows, previousRows: previous,
                                       target: "EUR", table: nil,
                                       calendar: Self.londonCalendar)
        // GBP 上期没有 → 不报；CHF 差额 0 → 不报；只剩 EUR +20。
        #expect(digest.stackedDeltas.count == 1)
        #expect(digest.stackedDeltas[0].currency == "EUR")
        #expect(digest.stackedDeltas[0].delta == 20)
        #expect(digest.hasPreviousData)
    }

    // MARK: - 计数口径

    /// ⚠️ 2026-09-28 UI 简化第三轮：`sameDayCount` 删了（墓碑在 `ReviewDigest` 字段表里）。
    /// 原来补记那一行是「8/7 记 8/2 的账」—— 按记账日（8/5、8/7）与按交易日（8/5、8/2）数都是 2 天，
    /// 分辨两种口径的是已删的那条 `sameDayCount` 断言。现在把它的交易日改成 8/5：
    /// 按交易日数只有 1 天，`daysLogged == 2` 自己就能钉住「数的是 createdAt」。
    @Test("daysLogged 数的是 createdAt 的自然日，不是交易日期")
    func loggingDayCountsUseCreatedAt() {
        let day1 = date(2026, 8, 5, 9)
        let day1Later = date(2026, 8, 5, 21)
        let day3 = date(2026, 8, 7, 8)
        let rows = [
            // 当天记：date 与 createdAt 同日
            row(10, "EUR", date: date(2026, 8, 5), createdAt: day1),
            row(12, "EUR", date: date(2026, 8, 5), createdAt: day1Later),
            // 补记：8/7 记 8/5 的账 —— 记账日算天数（8/7 算一天），交易日不算
            row(8, "EUR", date: date(2026, 8, 5), createdAt: day3)
        ]
        let digest = ReviewDigest.make(rows: rows, previousRows: [],
                                       target: "EUR", table: nil,
                                       calendar: Self.londonCalendar)
        #expect(digest.count == 3)
        #expect(digest.daysLogged == 2)      // 8/5、8/7（按交易日数只会得 1）
    }

    @Test("refundTotals 的分子是净额为负的**桶**，不是所有负数行")
    func refundTotalsUseNegativeBuckets() {
        let rows = [
            row(20, "EUR", category: "Dining"), row(-5, "EUR", category: "Dining"),   // 净 15 → 不进
            row(-7, "EUR", category: "Shopping"),
            row(-3, "GBP", category: "Fees")
        ]
        let digest = ReviewDigest.make(rows: rows, previousRows: [],
                                       target: "EUR", table: nil,
                                       calendar: Self.londonCalendar)
        #expect(digest.refundTotals.count == 2)
        // 定序：负得多的在前（total 升序），并列按币种码升序。
        #expect(digest.refundTotals[0].currency == "EUR")
        #expect(digest.refundTotals[0].total == -7)
        #expect(digest.refundTotals[1].currency == "GBP")
        #expect(digest.refundTotals[1].total == -3)
    }

    @Test("totals 是净额且排序确定：金额降序、并列按币种码升序")
    func totalsAreNetAndDeterministic() {
        let rows = [row(30, "GBP"), row(-10, "GBP"), row(25, "EUR"), row(20, "CHF")]
        let digest = ReviewDigest.make(rows: rows, previousRows: [],
                                       target: "EUR", table: nil,
                                       calendar: Self.londonCalendar)
        // EUR 25 最大；GBP 净 20 与 CHF 20 并列 → 币种码升序 CHF 在前。
        #expect(digest.totals.map(\.currency) == ["EUR", "CHF", "GBP"])
        #expect(digest.totals.map(\.total) == [25, 20, 20])
    }

    // MARK: - 年度（makeYear / topMerchants，轮 7）

    @Test("月/周 make：topMerchants 恒为空数组（年度专属字段，月/周路径零行为变化）")
    func makeLeavesTopMerchantsEmpty() {
        let digest = ReviewDigest.make(rows: [row(30, "EUR"), row(20, "EUR", merchant: "Aldi")],
                                       previousRows: [],
                                       target: "EUR", table: nil,
                                       calendar: Self.londonCalendar)
        #expect(digest.topMerchants.isEmpty)
    }

    @Test("makeYear 与 make 同输入逐字段同答案 —— 唯一差异是 topMerchants 有值")
    func makeYearSharesTheAlgorithm() {
        let rows = [row(100, "GBP", merchant: "John Lewis"),
                    row(50, "EUR", category: "Transport", merchant: "SBB"),
                    row(-10, "EUR", category: "Shopping", merchant: "Zara")]
        let previous = [row(30, "GBP", date: date(2025, 6, 10)),
                        row(10, "EUR", date: date(2025, 7, 2))]
        let year = ReviewDigest.makeYear(rows: rows, previousYearRows: previous,
                                         target: "EUR", table: table,
                                         calendar: Self.londonCalendar)
        let month = ReviewDigest.make(rows: rows, previousRows: previous,
                                      target: "EUR", table: table,
                                      calendar: Self.londonCalendar)
        #expect(year.totals.count == month.totals.count)
        for (a, b) in zip(year.totals, month.totals) {
            #expect(a.currency == b.currency && a.total == b.total)
        }
        #expect(year.converted?.total == month.converted?.total)
        #expect(year.delta == month.delta)
        // 手算复核：本年净额折算 (100×2 + 50 − 10) = 240，上年 (30×2 + 10) = 70 → 170。
        // ⚠️ Zara 那行 −10 是**净额口径**的一部分（delta 与概览卡/回顾 hero 同口径，
        // 退款抵回的钱如实进合计）—— 初版钉 180 正是把它漏在手算外（集成相修正）。
        #expect(year.delta == 170)
        #expect(year.topCategories.count == month.topCategories.count)
        #expect(year.largest?.row == month.largest?.row)
        #expect(year.count == month.count && year.daysLogged == month.daysLogged)
        #expect(year.hasPreviousData && month.hasPreviousData)
        #expect(month.topMerchants.isEmpty)
        #expect(!year.topMerchants.isEmpty)
    }

    @Test("makeYear 假基线：上一年没账 → delta nil（年轻账本的常态，页面兜底「记了 N 天账」）")
    func makeYearEmptyPreviousYearHasNoDelta() {
        let digest = ReviewDigest.makeYear(rows: [row(100, "GBP"), row(50, "EUR")],
                                           previousYearRows: [],
                                           target: "EUR", table: table,
                                           calendar: Self.londonCalendar)
        #expect(digest.converted != nil)         // 本年照样折算
        #expect(digest.delta == nil)
        #expect(digest.hasPreviousData == false)
    }

    @Test("topMerchants：amazon.co.uk 与 Amazon 并成一家（merchantBuckets 语义），显示名回显最常拼写")
    func topMerchantsMergeBucketsAndEchoSpelling() {
        let rows = [row(30, "EUR", merchant: "amazon.co.uk"),
                    row(20, "EUR", merchant: "Amazon"),
                    row(25, "EUR", merchant: "amazon.co.uk"),
                    row(40, "EUR", merchant: "Tesco")]
        let top = ReviewDigest.topMerchants(rows: rows, limit: 3)
        #expect(top.count == 2)
        #expect(top[0].merchant == "amazon.co.uk")   // 出现 2 次 > 1 次：回显用户最常写的拼法
        #expect(top[0].currency == "EUR")
        #expect(top[0].total == 75)                  // 30 + 20 + 25 —— 桶真的并了
        #expect(top[1].merchant == "Tesco")
        #expect(top[1].total == 40)
    }

    @Test("topMerchants 只吃正支出：退款不抵减、纯退款商户不出现（「钱花给了谁」不是净额对账）")
    func topMerchantsUsePositiveExpensesOnly() {
        let rows = [row(50, "EUR", merchant: "Tesco"), row(-20, "EUR", merchant: "Tesco"),
                    row(-90, "EUR", merchant: "RefundCo"),
                    row(30, "EUR", merchant: "Aldi")]
        let top = ReviewDigest.topMerchants(rows: rows, limit: 3)
        #expect(top.map(\.merchant) == ["Tesco", "Aldi"])
        #expect(top[0].total == 50)                  // 不是 30 —— 退款行根本不进这份口径
    }

    @Test("topMerchants 无表档：币种是键的一维，同店两币种分开列；并列按 \"币种|桶键\" 升序")
    func topMerchantsKeepCurrenciesApart() {
        // ⚠️ **无表档**（默认实参）：30 EUR 与 30 CHF 是两个原币数字打平。
        // 折算档下这两个数不再天然相等，那一档的并列由 `topMerchantsConvertedTierKeepsTieBreak`
        //（跨币种）与 `convertedTierBreaksSameCurrencyTieByOriginalAmount`（同币种）两条
        // 单独钉（2026-08-24 §7-77 改排序时拆开的，⛔ 别把两档合并成一条）。
        let rows = [row(30, "EUR", merchant: "Coop"), row(30, "CHF", merchant: "Coop")]
        let top = ReviewDigest.topMerchants(rows: rows, limit: 3)
        #expect(top.count == 2)
        // 并列 30："CHF|coop" < "EUR|coop"。
        #expect(top[0].currency == "CHF" && top[1].currency == "EUR")
        #expect(top[0].merchant == "Coop" && top[1].merchant == "Coop")
    }

    @Test("topMerchants：limit 截断；归一化后为空的商户（纯符号）不进桶；空/纯退款输入给空数组")
    func topMerchantsLimitAndEdgeCases() {
        let rows = [row(40, "EUR", merchant: "Alpha"), row(30, "EUR", merchant: "Bravo"),
                    row(20, "EUR", merchant: "Charlie"), row(10, "EUR", merchant: "Delta"),
                    row(99, "EUR", merchant: "###")]
        let top = ReviewDigest.topMerchants(rows: rows, limit: 3)
        #expect(top.map(\.merchant) == ["Alpha", "Bravo", "Charlie"])
        #expect(ReviewDigest.topMerchants(rows: [], limit: 3).isEmpty)
        #expect(ReviewDigest.topMerchants(rows: [row(-5, "EUR")], limit: 3).isEmpty)
    }

    // MARK: - 折算档的排序契约（§7-77 与它的商户同族 V1，2026-08-24）
    //
    // 要挡的那件事：排序键取原币、展示值取折算后 —— 屏幕上「≈£16,67」压在「£300,00」
    // 上面，而被 `prefix` 截掉的那个才是真正花得最多的（G4 屏读：8.4 倍）。
    // 宪章⑨「同一数据两处显示必须同口径」+「数据不说谎」同时相撞，且这份序还会被
    // `ImageRenderer` 渲进用户主动发出去的年度分享卡。

    @Test("⭐ 折算档：Top3 分类按**屏幕上那个数**排名 —— 原币面额最大的桶不一定居首（§7-77）")
    func topCategoriesRankByConvertedValue() {
        let rows: [(category: String, currency: String, amount: Double, entryKind: String?)] = [
            ("Groceries", "JPY", 5000, nil),      // 折算后 £16,67
            ("Transport", "GBP", 300, nil),       // 折算后 £300,00
            ("Dining", "GBP", 250, nil)           // 折算后 £250,00
        ]
        // 无表档：原币裸比 5000 > 300 > 250 —— 与 2026-08-24 之前逐字相同。
        #expect(ReviewDigest.topCategories(rows: rows, limit: 3).map(\.category)
                == ["Groceries", "Transport", "Dining"])
        // 折算档：按屏幕上那三个数排。
        let top = ReviewDigest.topCategories(rows: rows, limit: 3, resolvedTier: true,
                                             target: "GBP", table: yenTable)
        #expect(top.map(\.category) == ["Transport", "Dining", "Groceries"])
    }

    @Test("⭐ 折算档：截断发生在重排**之后** —— 真第一名不会被三个大面额桶挤出榜（§7-77）")
    func topCategoriesTruncateAfterReranking() {
        let rows: [(category: String, currency: String, amount: Double, entryKind: String?)] = [
            ("A", "JPY", 9000, nil),              // £30,00
            ("B", "JPY", 8000, nil),              // £26,67
            ("C", "JPY", 7000, nil),              // £23,33
            ("Groceries", "GBP", 300, nil)        // £300,00 —— 折算后的真第一名
        ]
        // 无表档：原币裸比 9000 > 8000 > 7000 > 300，真第一名确实一格都没占。
        #expect(ReviewDigest.topCategories(rows: rows, limit: 3).map(\.category) == ["A", "B", "C"])
        let top = ReviewDigest.topCategories(rows: rows, limit: 3, resolvedTier: true,
                                             target: "GBP", table: yenTable)
        // ⛔ 只测名次不够：「先按原币截前三、再对这三个折算排序」的实现名次也对，
        //    却把 Groceries 整个丢了 —— 所以这里必须断言它**在榜**。
        #expect(top.map(\.category) == ["Groceries", "A", "B"])
    }

    @Test("⭐ 折算档：topMerchants 是同一份契约（V1）—— 排序与截断都按折算值")
    func topMerchantsRankAndTruncateByConvertedValue() {
        let rows = [row(9000, "JPY", merchant: "Lawson"),
                    row(8000, "JPY", merchant: "FamilyMart"),
                    row(7000, "JPY", merchant: "Seven"),
                    row(300, "GBP", merchant: "Tesco")]
        #expect(ReviewDigest.topMerchants(rows: rows, limit: 3).map(\.merchant)
                == ["Lawson", "FamilyMart", "Seven"])           // 无表档：真第一名被挤掉
        let top = ReviewDigest.topMerchants(rows: rows, limit: 3, resolvedTier: true,
                                            target: "GBP", table: yenTable)
        #expect(top.map(\.merchant) == ["Tesco", "Lawson", "FamilyMart"])
    }

    /// ⚠️ **这一条测的是「跨」币种撞平**（2026-08-25 补第二级之后，它是**第三级**那一档）：
    /// 30 EUR 与 30 CHF 是两个**不同币种**的桶 —— 同币种那一半由下一条钉，
    /// 两条的分工就是新那级键上的 `currency` 判据本身，⛔ 别把两条合并。
    @Test("折算档跨币种撞平：取整到目标币最小单位后撞平 → 仍按 \"币种|桶键\" 升序（末级键不许丢）")
    func topMerchantsConvertedTierKeepsTieBreak() {
        // `table` 里 1 EUR = 1 CHF ⇒ 30 EUR 与 30 CHF 折到 EUR 都是 30，折算后照样并列。
        // 折算取整到目标币最小单位，撞平的概率比原币还高 —— 这一级是「三行商户
        // 每次打开不互换位置」的全部依据（R-W 修过一次的那个相）。
        let rows = [row(30, "EUR", merchant: "Coop"), row(30, "CHF", merchant: "Coop")]
        let top = ReviewDigest.topMerchants(rows: rows, limit: 3, resolvedTier: true,
                                            target: "EUR", table: table)
        #expect(top.count == 2)
        #expect(top[0].currency == "CHF" && top[1].currency == "EUR")
        // 分类那一半同规（并列按 `CategoryBucket.id` = "币种|分类" 升序）。
        let buckets: [(category: String, currency: String, amount: Double, entryKind: String?)] = [
            ("Dining", "EUR", 30, nil), ("Dining", "CHF", 30, nil)
        ]
        #expect(ReviewDigest.topCategories(rows: buckets, limit: 3, resolvedTier: true,
                                           target: "EUR", table: table).map(\.currency)
                == ["CHF", "EUR"])
    }

    /// ⭐⭐ **同币种撞平退回原币金额**（2026-08-25 补的那一级，上一条的另一半）。
    ///
    /// 要挡的那件事：折算值要取整到**目标币**的最小单位，于是同一支非主币种里两个只差
    /// 几个最小单位的桶会撞平（1 GBP = 300 JPY 时 ¥8,999 与 ¥9,000 折到 GBP 都是
    /// £30.00 —— 本条第一句断言当场把它算出来）。撞平后若只剩 `"币种|桶键"` 字典序，
    /// 而**查动词结果卡逐行印的是原币**（`SmartSettingsView.amountRow(amount: bucket.total,
    /// code: bucket.currency)`，不带「≈」、无汇率脚注）—— 屏幕上就是同一种币里
    /// 「JP¥8,999」印在「JP¥9,000」上面（宪章⑨「同一数据两处显示必须同口径」）。
    /// 修前这条会红成 `["aeon", "lawson", "boots"]`（`"JPY|aeon" < "JPY|lawson"`）。
    ///
    /// ⚠️ 这一格倒挂的经济量级极小（差 ¥1 ≈ £0.003，连一便士都不到），所以它不是错账，
    /// 是「名次与印出来的数字自相矛盾」—— 与仓库给单币种档加那道闸时称之为
    /// 「数据说谎」的是同一个相（碑在 `LedgerQueryEngine.merchantRanking`）。
    /// ⛔ 别顺手把展示侧改成印折算值：那是另一条裁定（结果卡恒印原币），
    /// 碑在 `ReviewDigest.topMerchants` 与 `LedgerQueryEngine.ConversionContext` 上。
    @Test("⭐ 折算档同币种撞平：退回原币金额降序 —— ¥8,999 不许印在 ¥9,000 上面")
    func convertedTierBreaksSameCurrencyTieByOriginalAmount() throws {
        // 前提：这两个桶折算后真的撞平（不撞平这条读者就没在测它要测的东西）。
        let rate = try #require(yenTable.rate(from: "JPY", to: "GBP"))
        #expect(MoneyRounding.displaySum([8999], times: rate, to: "GBP") == 30)
        #expect(MoneyRounding.displaySum([9000], times: rate, to: "GBP") == 30)

        let rows = [row(8999, "JPY", merchant: "aeon"),
                    row(9000, "JPY", merchant: "lawson"),
                    row(10, "GBP", merchant: "boots")]
        let top = ReviewDigest.topMerchants(rows: rows, limit: 3, resolvedTier: true,
                                            target: "GBP", table: yenTable)
        // 两枚 JPY 桶折算后都是 £30.00、boots 是 £10.00 ⇒ 撞平的那一对在最前面。
        #expect(top.map(\.merchant) == ["lawson", "aeon", "boots"])
        // ⭐ 屏幕上那一列（原币）在**同一种币内部**自上而下不增 —— 这就是那个 bug 的反面。
        #expect(top.map(\.total) == [9000, 8999, 10])
        // 无表档一个字没变（跨币种裸比面额）—— 这一组语料下两档答案恰好逐字相同，
        // 修前它们是**两个**顺序（折算档给的是 `["aeon", "lawson", "boots"]`）。
        #expect(ReviewDigest.topMerchants(rows: rows, limit: 3).map(\.merchant)
                == ["lawson", "aeon", "boots"])

        // 分类那一半**同构**（同一次改动）：它的两个消费点在折算档印的是折算值，
        // 撞平时屏幕上两个数本来就相等 ⇒ 改的只有同一支币内部的次序，
        // 一个上屏的数都没动（概览卡胶囊 / 回顾页榜单的行为面零变化）。
        let buckets: [(category: String, currency: String, amount: Double, entryKind: String?)] = [
            ("Aeon", "JPY", 8999, nil), ("Lawson", "JPY", 9000, nil), ("Boots", "GBP", 10, nil)
        ]
        let cats = ReviewDigest.topCategories(rows: buckets, limit: 3, resolvedTier: true,
                                              target: "GBP", table: yenTable)
        #expect(cats.map(\.category) == ["Lawson", "Aeon", "Boots"])
        #expect(cats.map(\.total) == [9000, 8999, 10])
        // 两枚 JPY 胶囊屏幕上印的是**同一个** £30.00（撞平的定义），名次之外零差别。
        let aeon = try #require(cats.first { $0.category == "Aeon" })
        let lawson = try #require(cats.first { $0.category == "Lawson" })
        let aeonValue = try #require(CurrencyConversion.breakdown(
            of: [aeon.currencyAmounts], to: "GBP", using: yenTable)?.total)
        let lawsonValue = try #require(CurrencyConversion.breakdown(
            of: [lawson.currencyAmounts], to: "GBP", using: yenTable)?.total)
        #expect(aeonValue == lawsonValue)
        #expect(aeonValue == 30)
    }

    /// ⭐ **新那级键只在同币种内比**的否定式读者：把上一条的 GBP 那家店抬到**折算后与
    /// 日元桶撞平**的额度（£30 与 ¥9,000 折到 GBP 都是 £30.00，而两者的原币面额差 300 倍），
    /// 名次必须仍由末级 `"币种|桶键"` 定（`"GBP|zenith" < "JPY|lawson"`）——
    /// 一旦有人把 `currency` 判据从中间那级去掉，这里会当场按 9,000 > 30 翻过来。
    @Test("⛔ 跨币种撞平不许比面额：¥9,000 与 £30 折算都是 £30.00 → 仍按币种码定序")
    func convertedTierNeverComparesFaceValueAcrossCurrencies() {
        let rows = [row(9000, "JPY", merchant: "lawson"), row(30, "GBP", merchant: "zenith")]
        let top = ReviewDigest.topMerchants(rows: rows, limit: 3, resolvedTier: true,
                                            target: "GBP", table: yenTable)
        #expect(top.map(\.merchant) == ["zenith", "lawson"])
        #expect(top.map(\.total) == [30, 9000])
    }

    @Test("折算档三档姿势：任一桶折不出来 → 整组退回原币序（⛔ 不猜、不跨币种比）")
    func rankingFallsBackWhenAnyBucketCannotConvert() {
        // JPY 是合法 ISO 码（过得了 sanitized 的筛），但 `table` 里查不到汇率。
        let rows = [row(5000, "JPY", merchant: "Lawson"), row(300, "GBP", merchant: "Tesco")]
        let top = ReviewDigest.topMerchants(rows: rows, limit: 3, resolvedTier: true,
                                            target: "GBP", table: table)
        #expect(top.map(\.merchant) == ["Lawson", "Tesco"])     // = 无表档，零行为变化
        // 单币种档（原值与折算值同序）同样不受影响。
        let single = ReviewDigest.topMerchants(rows: [row(30, "GBP", merchant: "A"),
                                                      row(50, "GBP", merchant: "B")],
                                               limit: 3, resolvedTier: true,
                                               target: "GBP", table: table)
        #expect(single.map(\.merchant) == ["B", "A"])
    }

    @Test("⭐ 一次裁定：makeYear 的两组榜单跟着整页那一档走（排序档不许与金额档分家）")
    func makeYearRanksWithTheSameConversionTier() {
        let rows = [row(5000, "JPY", category: "Groceries", merchant: "Lawson"),
                    row(300, "GBP", category: "Transport", merchant: "Tesco")]
        let converted = ReviewDigest.makeYear(rows: rows, previousYearRows: [],
                                              target: "GBP", table: yenTable,
                                              calendar: Self.londonCalendar)
        #expect(converted.converted != nil)                     // 整页确实在折算档
        #expect(converted.topMerchants.map(\.merchant) == ["Tesco", "Lawson"])
        #expect(converted.topCategories.map(\.category) == ["Transport", "Groceries"])

        // 没有表 → 整页堆叠档，两组榜单一起退回原币序（零行为变化）。
        let stacked = ReviewDigest.makeYear(rows: rows, previousYearRows: [],
                                            target: "GBP", table: nil,
                                            calendar: Self.londonCalendar)
        #expect(stacked.converted == nil)
        #expect(stacked.topMerchants.map(\.merchant) == ["Lawson", "Tesco"])
        #expect(stacked.topCategories.map(\.category) == ["Groceries", "Transport"])
    }

    @Test("⭐ 随机对拍 2000 组：折算档 Top3 == 「折算值降序 + id 升序」的前三")
    func convertedTopCategoriesMatchDisplayValueOrder() throws {
        // 确定性 LCG —— 测试失败要能复现（同 parity 那条）。
        var seed: UInt64 = 0x7077_2026
        func next() -> UInt64 { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return seed }
        let categories = ["Dining", "Transport", "Groceries", "Shopping", "Coffee"]
        let currencies = ["EUR", "GBP", "JPY"]
        let fx = yenTable

        for _ in 0..<2000 {
            var rows: [(category: String, currency: String, amount: Double, entryKind: String?)] = []
            for _ in 0..<(next() % 12) {
                // 25 的整数倍（含负数）：刻意撞出**跨币种并列**（EUR 600 与 GBP 300
                // 折到 GBP 都是 300），末级键那一半才有东西可测。
                rows.append((category: categories[Int(next() % 5)],
                             currency: currencies[Int(next() % 3)],
                             amount: Double(Int64(next() % 41) * 25) - 300,
                             entryKind: nil))
            }
            let top = ReviewDigest.topCategories(rows: rows, limit: 3, resolvedTier: true,
                                                 target: "GBP", table: fx)
            // 独立 oracle：全部正桶各自折算（= 胶囊/榜单行屏幕上那个数，`breakdown(of:)`
            // 逐笔取整再求和），排完序**再**取前三。
            // ⚠️ 三级键（2026-08-25 起）：折算值 → 同币种原币金额 → id。
            //    ⛔ 别把中间那级删掉再说「反正对得上」—— 本条语料**够不着**它：
            //    本机纯函数探针在这 2000 组上逐对数过，**「同币种撞平且原币金额不等」的
            //    桶对是 0 对**（同币种撞平而原币也相等的有 78 对；同币种没撞平时最小的
            //    折算差是 £0.08）—— 金额全是 25 的整数倍，逐笔取整的累计误差够不到那个间距。
            //    ⇒ 中间那级在这里恒不发火，新旧两版 oracle 的前三名 0 组分歧。
            //    同币种撞平那一档由 `convertedTierBreaksSameCurrencyTieByOriginalAmount`
            //    单独钉；这里写全三级只为让 oracle 与契约同形，别再养一份旧口径。
            var scored: [(id: String, currency: String, total: Double, value: Double)] = []
            for bucket in ReviewDigest.categoryNetTotals(rows: rows) where bucket.total > 0 {
                let value = try #require(CurrencyConversion.breakdown(
                    of: [bucket.currencyAmounts], to: "GBP", using: fx)?.total)
                scored.append((id: bucket.id, currency: bucket.currency,
                               total: bucket.total, value: value))
            }
            scored.sort { a, b in
                if a.value != b.value { return a.value > b.value }
                if a.currency == b.currency, a.total != b.total { return a.total > b.total }
                return a.id < b.id
            }
            #expect(top.map(\.id) == scored.prefix(3).map(\.id))
        }
    }

    @Test("⭐ 随机 2000 组：topMerchants 的截断与排序**可交换**（截断绝不早于折算）")
    func convertedTopMerchantsTruncationCommutesWithRanking() throws {
        var seed: UInt64 = 0x5EED_7788
        func next() -> UInt64 { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return seed }
        let names = ["Tesco", "Aldi", "Amazon", "amazon.co.uk", "SBB", "Coop", "###"]
        let currencies = ["EUR", "GBP", "JPY"]
        let fx = yenTable

        for _ in 0..<2000 {
            var rows: [ReviewRow] = []
            for _ in 0..<(next() % 10) {
                rows.append(row(Double(Int64(next() % 41) * 25) - 300,
                                currencies[Int(next() % 3)],
                                merchant: names[Int(next() % 7)]))
            }
            // 不变量：把 limit 放大到装得下全部桶，前三名必须与 limit:3 的答案逐字相同。
            // ⛔ 「先截断后折算」的实现在这里当场红：limit 大时排得对、limit 小时取错人。
            let full = ReviewDigest.topMerchants(rows: rows, limit: 999, resolvedTier: true,
                                                 target: "GBP", table: fx)
            let top3 = ReviewDigest.topMerchants(rows: rows, limit: 3, resolvedTier: true,
                                                 target: "GBP", table: fx)
            #expect(top3 == Array(full.prefix(3)))
            // 无表档同样可交换（那一档排序键是原币合计，2026-08-24 前后逐字相同）。
            #expect(ReviewDigest.topMerchants(rows: rows, limit: 3)
                    == Array(ReviewDigest.topMerchants(rows: rows, limit: 999).prefix(3)))
            // 屏幕上那个数逐行不增 —— 榜首那一行的比例条不许比第二行短。
            var previous = Double.infinity
            for bucket in top3 {
                let value = try #require(CurrencyConversion.breakdown(
                    of: [bucket.currencyAmounts], to: "GBP", using: fx)?.total)
                #expect(value <= previous)
                previous = value
            }
        }
    }

    // MARK: - 文案纯函数（英文单复数）

    // ⚠️ 这里原来还有一条 `milestoneNumberFollowsDeviceRegion`（回顾页里程碑句「第 N 笔账记在这段时间里」
    //    的数字跟设备地区、句子跟 App 语言）：那一行 2026-09-24 从屏幕上撤了，2026-09-28 UI 简化第三轮
    //    连 `ReviewView.milestoneLine` 一起删了 —— 出口不存在，测试随之删。
    //    裁定 221（字跟语言，数跟地区）照旧生效：判据函数 `TransactionListView.countNumberText`
    //    仍由 `OverviewChipTruncationTests.countOutletsFollowDeviceRegionTogether` 钉着。
}
