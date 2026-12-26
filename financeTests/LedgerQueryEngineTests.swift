//
//  LedgerQueryEngineTests.swift
//  financeTests
//
//  钉住「查」动词那条链路的**代码侧**：时段解析、聚合口径、过滤维度、拒绝边界、
//  以及 schema 枚举值与引擎实现之间的对拍。
//
//  ⛔ **零 `import FoundationModels`**（三处碑文明令，五门要求 0 skipped）——
//     模型那一跳（`LedgerQueryExtractor`）不在这里测，它在 `scripts/ailab` 的 P7。
//     这里测的全是「模型交完活之后」的东西，而那恰好是整条链路里**会算错数**的那一半。
//
//  ⭐ 四组读者，每组各挡一类静默失败：
//  ① **时段边界**：发薪日档下「本期」与「本自然月」必须**分家**（kickoff §9-Q1 拍板的
//     那格）。这一条错了，用户会拿到一个和账单页对不上的数，而屏幕上没有任何东西提示他。
//  ② **聚合委托**：引擎的每一个聚合都要与 `TransactionManager` / `ReviewDigest` 的
//     既有口径**逐位相同**。「回顾页 Top3 ≠ 智能设置 Top3」是用户可见的漂移。
//  ③ **拒绝边界穷举**：`aggregate × period` 全 63 格逐格跑一遍 —— 每一格要么给出
//     形状正确的答案、要么给出 `LedgerQueryRules.unsupported` 说得出的那个理由。
//     加一个枚举值不加实现时，引擎里的穷举 `switch` 编译期就红，这一组是第二道读者。
//  ④ **误拒**：一批完全正常的问句必须**一条都不被拒绝**。域内被误拒比答错伤得多
//     （R-C P5 那格「域内被误拒 0/58」是同一条纪律）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 脚手架

/// 固定伦敦时区的日历：时段边界那一组不许跟着跑测试的机器的时区漂。
private var londonCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/London")!
    return calendar
}

private func london(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
    londonCalendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
}

/// 对拍那一组用 `.current` —— 它要和 `TransactionManager` 的那些方法（默认 `.current`）
/// 在同一套历法上比，⛔ 不能一边伦敦一边本机。
private func local(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
    Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
}

@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

/// 一份跨 3 个自然月、双币种、含退款的样本账本。
///
/// ⚠️ 全部 `allowDuplicate: true` —— 幂等守卫会把「同商户同金额同日」的第二笔吞掉，
/// 而这里要的就是可预测的行数。
@MainActor
@discardableResult
private func seedLedger(_ m: TransactionManager) throws -> [Transaction] {
    var out: [Transaction] = []
    func add(_ amount: Double, _ currency: String, _ merchant: String,
             _ category: String, _ date: Date) throws {
        out.append(try m.save(amount: amount, currency: currency, merchant: merchant,
                              date: date, category: category, allowDuplicate: true).transaction)
    }
    // 2026-06
    try add(40, "GBP", "Tesco", "Groceries", local(2026, 6, 5))
    try add(12, "GBP", "Starbucks Kings Cross", "Dining", local(2026, 6, 20))
    // 2026-07
    try add(80, "GBP", "Tesco", "Groceries", local(2026, 7, 3))
    try add(25, "GBP", "Starbucks Kings Cross", "Dining", local(2026, 7, 15))
    try add(-10, "GBP", "Tesco", "Groceries", local(2026, 7, 18))     // 退款
    try add(60, "EUR", "Lidl Berlin", "Groceries", local(2026, 7, 22))
    // 2026-08
    try add(30, "GBP", "Starbucks Soho", "Dining", local(2026, 8, 2))
    try add(150, "GBP", "Tesco", "Groceries", local(2026, 8, 9))
    try add(45, "EUR", "Lidl Berlin", "Groceries", local(2026, 8, 12))
    return out
}

// MARK: - ① 时段边界

struct LedgerPeriodResolverTests {

    private let now = london(2026, 8, 17)

    @Test("自然月档：本期 == 本自然月（两档逐字节相同）")
    func naturalPeriodEqualsCalendarMonth() {
        let period = LedgerPeriodResolver.range(.thisPeriod, now: now,
                                                calendar: londonCalendar, startDay: 1)
        let month = LedgerPeriodResolver.range(.thisCalendarMonth, now: now,
                                               calendar: londonCalendar, startDay: 1)
        #expect(period == month)
        #expect(period == LedgerDateRange(start: london(2026, 8, 1, 0),
                                          end: london(2026, 9, 1, 0)))
    }

    /// ⭐⭐ **本轮最该钉住的一格**（kickoff §9-Q1）：用户把账单周期设成每月 28 日起时，
    /// 「这个月」（账单页/概览卡的数）和「8 月」（分析页/回顾的数）是**两个数**。
    /// 这一格塌了，查动词就会给出一个与用户天天看的数对不上的答案。
    @Test("发薪日档：本期与本自然月分家 —— 28 日档下是 [7/28, 8/28)，不是 8 月")
    func paydayPeriodSplitsFromCalendarMonth() {
        let period = LedgerPeriodResolver.range(.thisPeriod, now: now,
                                                calendar: londonCalendar, startDay: 28)
        let month = LedgerPeriodResolver.range(.thisCalendarMonth, now: now,
                                               calendar: londonCalendar, startDay: 28)
        #expect(period == LedgerDateRange(start: london(2026, 7, 28, 0),
                                          end: london(2026, 8, 28, 0)))
        // ⛔ 自然月那两格**不跟随** startDay —— 传 28 也照样是 8/1–9/1。
        #expect(month == LedgerDateRange(start: london(2026, 8, 1, 0),
                                         end: london(2026, 9, 1, 0)))
        #expect(period != month)
        #expect(LedgerPeriodResolver.basis(.thisPeriod) == .budgetingPeriod)
        #expect(LedgerPeriodResolver.basis(.thisCalendarMonth) == .calendarMonth)
    }

    @Test("上期：自然月档回到 7 月，28 日档回到 [6/28, 7/28)")
    func lastPeriodFollowsStartDay() {
        #expect(LedgerPeriodResolver.range(.lastPeriod, now: now,
                                           calendar: londonCalendar, startDay: 1)
                == LedgerDateRange(start: london(2026, 7, 1, 0), end: london(2026, 8, 1, 0)))
        #expect(LedgerPeriodResolver.range(.lastPeriod, now: now,
                                           calendar: londonCalendar, startDay: 28)
                == LedgerDateRange(start: london(2026, 6, 28, 0), end: london(2026, 7, 28, 0)))
    }

    @Test("上一个自然月：8/17 → [7/1, 8/1)，与 startDay 无关")
    func lastCalendarMonthIgnoresStartDay() {
        for day in [1, 15, 28] {
            #expect(LedgerPeriodResolver.range(.lastCalendarMonth, now: now,
                                               calendar: londonCalendar, startDay: day)
                    == LedgerDateRange(start: london(2026, 7, 1, 0), end: london(2026, 8, 1, 0)))
        }
    }

    @Test("近 3 月 / 近 12 月：含本月，按自然月刻度")
    func rollingWindowsCountCalendarMonths() {
        #expect(LedgerPeriodResolver.range(.last3Months, now: now,
                                           calendar: londonCalendar, startDay: 28)
                == LedgerDateRange(start: london(2026, 6, 1, 0), end: london(2026, 9, 1, 0)))
        #expect(LedgerPeriodResolver.range(.last12Months, now: now,
                                           calendar: londonCalendar, startDay: 1)
                == LedgerDateRange(start: london(2025, 9, 1, 0), end: london(2026, 9, 1, 0)))
        #expect(LedgerPeriodResolver.basis(.last3Months) == .rollingMonths)
    }

    @Test("今年 / 去年：自然年，且与 MonthPeriod.yearRange 同源")
    func yearsUseTheSharedYearRange() {
        #expect(LedgerPeriodResolver.range(.thisYear, now: now,
                                           calendar: londonCalendar, startDay: 28)
                == LedgerDateRange(start: london(2026, 1, 1, 0), end: london(2027, 1, 1, 0)))
        #expect(LedgerPeriodResolver.range(.lastYear, now: now,
                                           calendar: londonCalendar, startDay: 1)
                == LedgerDateRange(start: london(2025, 1, 1, 0), end: london(2026, 1, 1, 0)))
    }

    @Test("全部时间：无界（nil），且没有上一期")
    func allTimeIsUnbounded() {
        #expect(LedgerPeriodResolver.range(.allTime, now: now,
                                           calendar: londonCalendar, startDay: 1) == nil)
        #expect(LedgerPeriodResolver.previousRange(.allTime, now: now,
                                                   calendar: londonCalendar, startDay: 1) == nil)
        #expect(LedgerPeriodResolver.basis(.allTime) == .allTime)
    }

    /// 「相邻」是 delta 的硬约束 —— 上一期的**上界必须恰好等于**本期的下界，
    /// 中间不许有缝、不许重叠（重叠会让同一笔账在两期各算一次）。
    /// ⚠️⚠️ **W3 起这一组穷举 `allCases`，⛔ 不再是一张手写的名单**：手写名单的坏法是
    /// 「加了一档、忘了往名单里加」—— 那一档的上一期从此没有任何东西在验，
    /// 而 `.delta` 会在它身上给出一个错基线（或者一次说不通的拒绝）。
    /// ⭐ 这正是类型头纪律②（每加一档「本 X」就要有它的「上 X」）的会红读者。
    @Test("上一期与本期严丝合缝：previous.end == current.start（有界的每一档）")
    func previousRangeIsAdjacent() {
        let bounded = LedgerQueryPeriod.allCases.filter { $0 != .allTime }
        #expect(bounded.count == LedgerQueryPeriod.allCases.count - 1)
        for period in bounded {
            for day in [1, 28] {
                let current = LedgerPeriodResolver.range(period, now: now,
                                                         calendar: londonCalendar, startDay: day)
                let previous = LedgerPeriodResolver.previousRange(period, now: now,
                                                                  calendar: londonCalendar,
                                                                  startDay: day)
                #expect(current != nil, "\(period) 应当有界")
                #expect(previous != nil, "\(period) 应当有上一期")
                #expect(previous?.end == current?.start,
                        "\(period)（startDay=\(day)）：上一期的上界必须恰好是本期的下界")
                #expect((previous?.start ?? .distantFuture) < (previous?.end ?? .distantPast))
            }
        }
    }

    // MARK: W3 补的七档（审计缺口⑥）

    /// 周起始日**跟随系统地区**（碑在 `MonthPeriod.weekRange`）——
    /// 本机实测 en_GB/de 是周一、en_US/zh 是周日，两档在这里各钉一格。
    /// ⚠️ 2026-08-17 是**周一**：周日起的地区里它属于 [8/16, 8/23)，周一起的是 [8/17, 8/24)。
    @Test("本周 / 上周：自然周，起点跟随 firstWeekday（周日档与周一档各一格）")
    func weeksFollowTheLocaleFirstWeekday() {
        var sunday = londonCalendar; sunday.firstWeekday = 1
        var monday = londonCalendar; monday.firstWeekday = 2

        #expect(LedgerPeriodResolver.range(.thisWeek, now: now, calendar: sunday, startDay: 28)
                == LedgerDateRange(start: london(2026, 8, 16, 0), end: london(2026, 8, 23, 0)))
        #expect(LedgerPeriodResolver.range(.thisWeek, now: now, calendar: monday, startDay: 28)
                == LedgerDateRange(start: london(2026, 8, 17, 0), end: london(2026, 8, 24, 0)))
        #expect(LedgerPeriodResolver.range(.lastWeek, now: now, calendar: monday, startDay: 1)
                == LedgerDateRange(start: london(2026, 8, 10, 0), end: london(2026, 8, 17, 0)))
        // ⛔ 周档**不跟随** startDay（发薪日说的是月，不是周）。
        #expect(LedgerPeriodResolver.range(.thisWeek, now: now, calendar: monday, startDay: 1)
                == LedgerPeriodResolver.range(.thisWeek, now: now, calendar: monday, startDay: 28))
        #expect(LedgerPeriodResolver.basis(.thisWeek) == .calendarWeek)
    }

    @Test("今天 / 昨天：自然日，且与 startDay 无关")
    func daysAreCalendarDays() {
        for day in [1, 28] {
            #expect(LedgerPeriodResolver.range(.today, now: now,
                                               calendar: londonCalendar, startDay: day)
                    == LedgerDateRange(start: london(2026, 8, 17, 0), end: london(2026, 8, 18, 0)))
            #expect(LedgerPeriodResolver.range(.yesterday, now: now,
                                               calendar: londonCalendar, startDay: day)
                    == LedgerDateRange(start: london(2026, 8, 16, 0), end: london(2026, 8, 17, 0)))
        }
        #expect(LedgerPeriodResolver.basis(.today) == .calendarDay)
    }

    @Test("本季 / 上季：自然季度（7–9 月），⛔ 不是财年季度")
    func quartersAreCalendarQuarters() {
        #expect(LedgerPeriodResolver.range(.thisQuarter, now: now,
                                           calendar: londonCalendar, startDay: 28)
                == LedgerDateRange(start: london(2026, 7, 1, 0), end: london(2026, 10, 1, 0)))
        #expect(LedgerPeriodResolver.range(.lastQuarter, now: now,
                                           calendar: londonCalendar, startDay: 1)
                == LedgerDateRange(start: london(2026, 4, 1, 0), end: london(2026, 7, 1, 0)))
        #expect(LedgerPeriodResolver.basis(.thisQuarter) == .calendarQuarter)
    }

    /// ⭐ 上上个月是**账单周期口径**（与本期/上期同一族）—— 发薪日档下它跟着挪。
    @Test("上上个月：自然月档回到 6 月，28 日档回到 [5/28, 6/28)")
    func monthBeforeLastFollowsStartDay() {
        #expect(LedgerPeriodResolver.range(.monthBeforeLast, now: now,
                                           calendar: londonCalendar, startDay: 1)
                == LedgerDateRange(start: london(2026, 6, 1, 0), end: london(2026, 7, 1, 0)))
        #expect(LedgerPeriodResolver.range(.monthBeforeLast, now: now,
                                           calendar: londonCalendar, startDay: 28)
                == LedgerDateRange(start: london(2026, 5, 28, 0), end: london(2026, 6, 28, 0)))
        // 与「上期」严丝合缝地接在一起（上上期的上界 == 上期的下界）。
        let before = LedgerPeriodResolver.range(.monthBeforeLast, now: now,
                                                calendar: londonCalendar, startDay: 28)
        let last = LedgerPeriodResolver.range(.lastPeriod, now: now,
                                              calendar: londonCalendar, startDay: 28)
        #expect(before?.end == last?.start)
        #expect(LedgerPeriodResolver.basis(.monthBeforeLast) == .budgetingPeriod)
    }
}

// MARK: - ② 聚合委托对拍

@MainActor
struct LedgerQueryEngineAggregateTests {

    /// ⚠️ 对拍一律用 `MonthPeriod.current` 的**环境值**建引擎：`periodTotals` 一族
    /// 内部读的就是它。⛔ 别在这里注入一个自定义 startDay 再去和它们比 —— 那比的是两件事。
    /// （时区/历法同理：这一组全走 `.current`。）
    private func engine(_ m: TransactionManager) -> LedgerQueryEngine {
        LedgerQueryEngine(manager: m, calendar: .current, startDay: MonthPeriod.current)
    }

    private func totals(_ outcome: LedgerQueryOutcome) -> [CurrencyAmounts] {
        guard case .answer(let answer) = outcome,
              case .totals(let values) = answer.content else { return [] }
        return values
    }

    @Test("合计 · 本自然月 == TransactionManager.monthTotals（逐位）")
    func totalOfCalendarMonthMatchesManager() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        let got = totals(engine(m).run(LedgerQuery(aggregate: .total,
                                                   period: .thisCalendarMonth), now: now))
        let want = m.monthAmounts(inMonthOf: now)
        #expect(got == want)
        #expect(TransactionManager.asTotals(got).map(\.currency) == ["GBP", "EUR"])
    }

    @Test("合计 · 本期 == TransactionManager.periodAmounts（跟随月周期设置）")
    func totalOfThisPeriodMatchesManager() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        let got = totals(engine(m).run(LedgerQuery(aggregate: .total, period: .thisPeriod),
                                       now: now))
        #expect(got == m.periodAmounts(containing: now))
    }

    @Test("合计 · 上一个自然月 == 上个月直调（含退款净额抵消，⛔ 无 abs）")
    func totalOfLastCalendarMonthNetsRefunds() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        let got = totals(engine(m).run(LedgerQuery(aggregate: .total,
                                                   period: .lastCalendarMonth), now: now))
        #expect(got == m.monthAmounts(inMonthOf: local(2026, 7, 15)))
        // 7 月 GBP：80 + 25 − 10 = 95（退款是负数，天然抵消）
        #expect(got.first(where: { $0.currency == "GBP" })?.total == 95)
    }

    @Test("差额 · 本自然月 == TransactionManager.monthOverMonthDelta（币种取并集、0 照样在）")
    func deltaOfCalendarMonthMatchesManager() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        guard case .answer(let answer) = engine(m).run(LedgerQuery(aggregate: .delta,
                                                                   period: .thisCalendarMonth),
                                                       now: now),
              case .deltas(let got, let previous) = answer.content else {
            Issue.record("差额应当给出 .deltas"); return
        }
        let want = m.monthOverMonthDelta(inMonthOf: now)
        #expect(got.map(\.currency) == want.map(\.currency))
        #expect(got.map(\.delta) == want.map(\.delta))
        #expect(previous.end == TransactionManager.monthRange(of: now).start)
    }

    @Test("差额 · 本期 == TransactionManager.periodOverPeriodDelta")
    func deltaOfThisPeriodMatchesManager() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        guard case .answer(let answer) = engine(m).run(LedgerQuery(aggregate: .delta,
                                                                   period: .thisPeriod), now: now),
              case .deltas(let got, _) = answer.content else {
            Issue.record("差额应当给出 .deltas"); return
        }
        let want = m.periodOverPeriodDelta(containing: now)
        #expect(got.map(\.currency) == want.map(\.currency))
        #expect(got.map(\.delta) == want.map(\.delta))
    }

    /// ⭐⭐ **这条测试是引擎自己实现走势的全部理由**（碑写在 `monthlyPoints` 上）：
    /// 无过滤时它必须与 `monthlyNetTotals` 逐点相同；有分类/商户过滤时才走自己那条路。
    /// ⛔ 删掉这条测试 = 允许两个口径各长各的。
    @Test("走势 · 无过滤 == TransactionManager.monthlyNetTotals（逐点）")
    func trendMatchesManagerWhenUnfiltered() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        guard case .answer(let answer) = engine(m).run(LedgerQuery(aggregate: .trend,
                                                                   period: .thisCalendarMonth,
                                                                   currency: "GBP"), now: now),
              case .trend(let code, let points) = answer.content else {
            Issue.record("走势应当给出 .trend"); return
        }
        let want = m.monthlyNetTotals(endingIn: now, currency: "GBP", months: 12)
        #expect(code == "GBP")
        #expect(points.count == 12)
        #expect(points.map(\.monthStart) == want.map(\.monthStart))
        #expect(points.map(\.total) == want.map(\.total))
    }

    @Test("走势 · 带分类过滤走引擎自己那条路（数比无过滤那份小）")
    func trendHonoursCategoryFilter() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        guard case .answer(let answer) = engine(m).run(LedgerQuery(aggregate: .trend,
                                                                   period: .thisCalendarMonth,
                                                                   category: "Dining",
                                                                   currency: "GBP"), now: now),
              case .trend(_, let points) = answer.content else {
            Issue.record("走势应当给出 .trend"); return
        }
        // 8 月餐饮 GBP 只有 Starbucks Soho 的 30
        #expect(points.last?.total == 30)
        // 7 月餐饮 GBP 只有 25（80/−10 是 Groceries）
        #expect(points[10].total == 25)
    }

    @Test("按分类 == ReviewDigest.categoryNetTotals（同一份桶口径）")
    func byCategoryMatchesReviewDigest() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        guard case .answer(let answer) = engine(m).run(LedgerQuery(aggregate: .byCategory,
                                                                   period: .thisCalendarMonth),
                                                       now: now),
              case .categories(let got) = answer.content else {
            Issue.record("按分类应当给出 .categories"); return
        }
        let range = TransactionManager.monthRange(of: now)
        let rows = m.rangeTransactions(from: range.start, to: range.end)
            .map { (category: $0.category, currency: $0.currencyCode, amount: $0.amount,
                    entryKind: $0.entryKind) }
        #expect(got == ReviewDigest.categoryNetTotals(rows: rows))
        #expect(got.first?.category == "Groceries")
    }

    /// ⚠️ 这条钉的是**无表档**（`engine(_:)` 不传折算上下文 = 默认实参）。
    /// 折算档那一半在第 ⑨ 组（§7-80，2026-08-24），⛔ 别把两档并成一条。
    @Test("商户榜 == ReviewDigest.topMerchants（只吃正支出、按币种分桶）")
    func topMerchantsMatchesReviewDigest() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        guard case .answer(let answer) = engine(m).run(LedgerQuery(aggregate: .topMerchants,
                                                                   period: .allTime), now: now),
              case .merchants(let got, let hidden) = answer.content else {
            Issue.record("商户榜应当给出 .merchants"); return
        }
        // 这本样本账只有 4 个桶（Tesco / Lidl Berlin / Starbucks 两家没并桶），
        // 够不着 limit 5 ⇒ 一个都没截（§7-52 的信号在下一组里钉）。
        #expect(hidden == 0)
        let rows = m.rangeTransactions(from: .distantPast, to: .distantFuture)
            .map { ReviewRow(amount: $0.amount, currencyCode: $0.currencyCode,
                             merchant: $0.merchant, category: $0.category,
                             date: $0.date, createdAt: $0.createdAt,
                             entryKind: $0.entryKind, splitTag: nil) }
        #expect(got == ReviewDigest.topMerchants(rows: rows, limit: 5))
        // Tesco 全部为 GBP：40 + 80 + 150 = 270（退款不进这一榜，契约 §1）
        #expect(got.first?.merchant == "Tesco")
        #expect(got.first?.total == 270)
    }

    @Test("笔数 / 最近一笔：笔数含退款行，最近一笔取交易日最大的那条")
    func countAndLastOccurrence() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        let e = engine(m)
        guard case .answer(let counted) = e.run(LedgerQuery(aggregate: .count,
                                                            period: .lastCalendarMonth), now: now),
              case .count(let n) = counted.content else {
            Issue.record("笔数应当给出 .count"); return
        }
        #expect(n == 4)      // 7 月：80 / 25 / −10 / EUR 60

        guard case .answer(let latest) = e.run(LedgerQuery(aggregate: .lastOccurrence,
                                                           period: .allTime), now: now),
              case .lastOccurrence(let entry) = latest.content else {
            Issue.record("最近一笔应当给出 .lastOccurrence"); return
        }
        #expect(entry?.merchant == "Lidl Berlin")
        #expect(entry?.amount == 45)
        #expect(entry?.currency == "EUR")
    }

    @Test("空账本：答案照常给出，只是 isEmpty 为真（⛔ 不是错误、不是拒绝）")
    func emptyLedgerStillAnswers() throws {
        let m = try makeManager()
        let now = local(2026, 8, 17)
        guard case .answer(let answer) = engine(m).run(LedgerQuery(), now: now) else {
            Issue.record("空账本也应当给出答案"); return
        }
        #expect(answer.isEmpty)
        #expect(answer.matchedCount == 0)
    }
}

// MARK: - ③ 过滤维度

@MainActor
struct LedgerQueryEngineFilterTests {

    private func engine(_ m: TransactionManager) -> LedgerQueryEngine {
        LedgerQueryEngine(manager: m, calendar: .current, startDay: MonthPeriod.current)
    }

    private func total(_ outcome: LedgerQueryOutcome, _ code: String) -> Double? {
        guard case .answer(let answer) = outcome,
              case .totals(let values) = answer.content else { return nil }
        return values.first { $0.currency == code }?.total
    }

    @Test("按分类过滤：只算那一类")
    func categoryFilter() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        let outcome = engine(m).run(LedgerQuery(aggregate: .total, period: .allTime,
                                                category: "Dining"), now: now)
        #expect(total(outcome, "GBP") == 67)     // 12 + 25 + 30
        #expect(total(outcome, "EUR") == nil)
    }

    @Test("按币种过滤：只算那一支（大小写归一）")
    func currencyFilter() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        let outcome = engine(m).run(LedgerQuery(aggregate: .total, period: .allTime,
                                                currency: "eur"), now: now)
        #expect(total(outcome, "EUR") == 105)    // 60 + 45
        #expect(total(outcome, "GBP") == nil)
    }

    /// 商户是**子串匹配**：用户打「Starbucks」要能命中「Starbucks Kings Cross」与
    /// 「Starbucks Soho」两家门店。⛔ 刻意不走 `merchantBuckets` 的词边界前缀合并
    /// （那是「谁和谁是同一家店」的判据，不是「这几个字在不在店名里」）。
    @Test("按商户过滤：子串匹配，跨门店命中")
    func merchantFilterIsSubstring() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        let outcome = engine(m).run(LedgerQuery(aggregate: .total, period: .allTime,
                                                merchant: "starbucks"), now: now)
        #expect(total(outcome, "GBP") == 67)     // 12 + 25 + 30，两家门店都进来了
    }

    @Test("三维叠加：分类 × 币种 × 商户")
    func filtersCompose() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        let outcome = engine(m).run(LedgerQuery(aggregate: .total, period: .thisCalendarMonth,
                                                category: "Dining", currency: "GBP",
                                                merchant: "Soho"), now: now)
        #expect(total(outcome, "GBP") == 30)
    }

    /// ⭐ W3：金额区间在引擎里真的会筛（**内存过滤**，⛔ 没碰 `SearchQuery` 那棵谓词树）。
    /// ⚠️ 样本账本：40/12 GBP（6月）· 80/25/−10 GBP + 60 EUR（7月）· 30/150 GBP + 45 EUR（8月）。
    @Test("金额区间过滤：按 abs(金额) 筛，退款按绝对值参与")
    func amountRangeFiltersRows() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        let e = engine(m)

        // > 40：80 / 60EUR / 150 / 45EUR ⇒ 4 笔
        guard case .answer(let big) = e.run(
            LedgerQuery(aggregate: .count, period: .allTime,
                        amountAbove: LedgerAmountBound(40, inclusive: false)), now: now),
              case .count(let bigCount) = big.content else {
            Issue.record("应当给出 .count"); return
        }
        #expect(bigCount == 4)
        #expect(big.matchedCount == 4)

        // >= 40：再多一笔正好 40 的 ⇒ 5 笔（端点在不在里面是判据，不是细节）
        guard case .answer(let inclusive) = e.run(
            LedgerQuery(aggregate: .count, period: .allTime,
                        amountAbove: LedgerAmountBound(40, inclusive: true)), now: now),
              case .count(let inclusiveCount) = inclusive.content else {
            Issue.record("应当给出 .count"); return
        }
        #expect(inclusiveCount == 5)

        // < 20：12 与退款 −10（|−10| = 10）⇒ 2 笔。⛔ 净额语义会把它变成「每一笔退款」。
        guard case .answer(let small) = e.run(
            LedgerQuery(aggregate: .count, period: .allTime,
                        amountBelow: LedgerAmountBound(20, inclusive: false)), now: now),
              case .count(let smallCount) = small.content else {
            Issue.record("应当给出 .count"); return
        }
        #expect(smallCount == 2)

        // 区间 + 币种叠加：[20, 100] ∩ GBP ⇒ 40 / 80 / 25 / 30 = 175
        // （150 太大、12 太小、退款 −10 的绝对值 10 也太小 —— 三笔都不在区间里）
        let composed = e.run(LedgerQuery(aggregate: .total, period: .allTime, currency: "GBP",
                                         amountAbove: LedgerAmountBound(20, inclusive: true),
                                         amountBelow: LedgerAmountBound(100, inclusive: true)),
                             now: now)
        #expect(total(composed, "GBP") == 175)
    }
}

// MARK: - ④ 拒绝边界与能力 inventory

@MainActor
struct LedgerQueryBoundaryTests {

    /// ⭐⭐ **穷举 `aggregate × period` 全部组合**：每一格要么给出**形状正确**的答案、
    /// 要么给出 `LedgerQueryRules.unsupported` 说得出的那个理由。
    /// ⛔ 不许有第三种结局（尤其不许「给出一个形状对不上聚合的答案」）。
    @Test("聚合 × 时段 全格穷举：答案形状正确，或拒绝理由与 unsupported 一致")
    func everyCombinationIsEitherAnsweredOrExplained() throws {
        let m = try makeManager()
        try seedLedger(m)
        let now = local(2026, 8, 17)
        let engine = LedgerQueryEngine(manager: m, calendar: .current, startDay: MonthPeriod.current)

        var refusedCount = 0
        for aggregate in LedgerQueryAggregate.allCases {
            for period in LedgerQueryPeriod.allCases {
                let query = LedgerQuery(aggregate: aggregate, period: period)
                let expected = LedgerQueryRules.unsupported(query)
                switch engine.run(query, now: now) {
                case .refused(let refusal):
                    refusedCount += 1
                    #expect(expected == refusal,
                            "\(aggregate)/\(period) 被拒绝了，但 unsupported 说的是 \(String(describing: expected))")
                case .answer(let answer):
                    #expect(expected == nil,
                            "\(aggregate)/\(period) 给了答案，但 unsupported 说它做不到")
                    #expect(answer.query == query)
                    #expect(answer.basis == LedgerPeriodResolver.basis(period))
                    #expect(shapeMatches(answer.content, aggregate),
                            "\(aggregate)/\(period) 的答案形状对不上它的聚合")
                }
            }
        }
        // 今天只有一格做不到：全部时间没有上一期。
        #expect(refusedCount == 1)
        #expect(LedgerQueryRules.unsupported(LedgerQuery(aggregate: .delta, period: .allTime))
                == .deltaNeedsBoundedPeriod)
    }

    /// 聚合 → 答案形状的**唯一**映射表。⚠️ 加一个 `LedgerQueryAggregate` 取值时，
    /// 这里的穷举 `switch` 编译期就红 —— 它就是「加枚举值不加实现会红」的第二道读者
    ///（第一道是 `LedgerQueryEngine.run` 里那棵穷举 `switch`）。
    private func shapeMatches(_ content: LedgerQueryAnswer.Content,
                              _ aggregate: LedgerQueryAggregate) -> Bool {
        switch aggregate {
        case .total:          if case .totals = content { return true }
        case .byCategory:     if case .categories = content { return true }
        case .topMerchants:   if case .merchants = content { return true }
        case .delta:          if case .deltas = content { return true }
        case .trend:          if case .trend = content { return true }
        case .count:          if case .count = content { return true }
        case .lastOccurrence: if case .lastOccurrence = content { return true }
        }
        return false
    }

    @Test("词表拒绝各有词表；参数和复合动作拒绝使用结构判据")
    func everyRefusalIsReachable() {
        let tabled = Set(LedgerQueryRules.refusalMarkers.map(\.refusal))
            .union(LedgerQueryRules.unavailableDimensionMarkers.map(\.refusal))
        for refusal in LedgerQueryRefusal.allCases
            where refusal != .deltaNeedsBoundedPeriod && refusal != .mixedActions {
            #expect(tabled.contains(refusal), "\(refusal) 没有任何一个词能触发它")
        }
        #expect(!tabled.contains(.mixedActions))
        #expect(LedgerQueryRules.refusal(for: "how much this month; delete last week's entries") == .mixedActions)
        #expect(!tabled.contains(.deltaNeedsBoundedPeriod),
                "deltaNeedsBoundedPeriod 是参数档边界，⛔ 别给它加词表")
        for entry in LedgerQueryRules.refusalMarkers {
            #expect(!entry.markers.isEmpty)
        }
    }

    @Test("词表真的会命中：每一族各一句")
    func refusalMarkersFire() {
        let cases: [(String, LedgerQueryRefusal)] = [
            // ⭐⭐ W3（审计缺口⑧）：`.amountFilter` 只剩「**读不出一个数**」那一半。
            //    带数字的三句现在真的执行（下面 `amountRangesAreAnsweredNotRefused` 钉着）。
            ("一万以上的都有哪些", .amountFilter),
            ("超过预算了吗", .budgetRemaining),
            ("这个月比去年同期多花了多少", .nonAdjacentComparison),
            ("我平均每天花多少钱", .averageOrForecast),
            ("what's my average daily spend", .averageOrForecast),
            ("这个月预算还剩多少", .budgetRemaining),
            ("我这个月还能花多少", .budgetRemaining),
            ("这些钱是在哪儿花的", .otherDimension),
            ("which card did I use most", .otherDimension),
            ("哪家店退款最多", .merchantNetRanking),
            // ⭐⭐ W3（审计缺口⑥）：本周 / 上上个月已经是真档；留在这一族的是
            //    **滚动天窗**与**再往前一步**（每一条都与某个真档差着一步）。
            ("前天花了多少", .unsupportedPeriod),
            ("上上周花了多少", .unsupportedPeriod),
            ("上上个季度花了多少", .unsupportedPeriod),
            ("how much did I spend in the past week", .unsupportedPeriod),
            ("最近几天花了多少", .unsupportedPeriod),
        ]
        for (text, want) in cases {
            #expect(LedgerQueryRules.refusal(for: text) == want,
                    "「\(text)」应当被判成 \(want)，实际 \(String(describing: LedgerQueryRules.refusal(for: text)))")
        }
    }

    /// ⭐⭐ **W3 的会红读者：七档新时段与金额区间都不许再被顶回去。**
    /// 这一组每一条都是审计缺口⑥⑧结清的判据本身 —— 红了就是那两件事又退回去了。
    @Test("补档之后：七档时段与带数字的金额区间一律不再拒绝")
    func newPeriodsAndAmountRangesAreAnsweredNotRefused() {
        let nowAnswerable = [
            "今天花了多少", "昨天花了多少", "本周花了多少", "上周花了多少",
            "上上个月花了多少", "这个季度花了多少", "上个季度花了多少",
            "how much did I spend today", "how much yesterday", "this week",
            "last quarter", "cette semaine", "gestern", "hoy", "ontem",
            "超过 100 块的都有哪些", "show me entries more than 50",
            "500 元以上的都有哪些", "50 到 100 之间的有几笔", "between 20 and 50",
        ]
        for text in nowAnswerable {
            #expect(LedgerQueryRules.refusal(for: text) == nil,
                    "「\(text)」还在被 \(String(describing: LedgerQueryRules.refusal(for: text))) 顶回去")
        }
    }

    /// ⭐ **误拒 0**：一批完全正常的问句一条都不许被拒绝。
    /// 域内被误拒比答错伤得多 —— 用户明明问的是他自己的账本，却被顶了回来。
    ///
    /// ⚠️ 这条测试**第一次跑就真红过**：「how much **more than** last month」（查动词最
    /// 常见的问法之一）被 `more than` 判成金额开区间。修法是给比较词加一道
    /// 「后面必须紧跟一个数」的闸（碑写在 `LedgerQueryRules.amountComparators` 上），
    /// ⛔ 不是把这句话从语料里删掉。
    @Test("正常问句零误拒（中英各半）")
    func normalQuestionsAreNeverRefused() {
        let normal = [
            "这个月吃饭花了多少",
            "上个月一共花了多少钱",
            "钱都花在哪些分类了",
            "哪家店花得最多",
            "今年一共记了多少笔",
            "这个月比上个月多花了多少",
            "近 12 个月的走势",
            "上次在星巴克花了多少",
            "去年一共花了多少",
            "全部时间一共花了多少",
            "How much did I spend this month",
            "how much did I spend on dining last month",
            "which shop did I spend the most at",
            "what did I spend it on this year",
            "how many entries this month",
            "how much more than last month",
            "show me the trend over the last 12 months",
            "when did I last buy coffee",
        ]
        for text in normal {
            #expect(LedgerQueryRules.refusal(for: text) == nil,
                    "「\(text)」被误拒成 \(String(describing: LedgerQueryRules.refusal(for: text)))")
        }
    }
}

// MARK: - ⑤ 参数抽取的代码侧判据（`LedgerQueryRules` 纯函数）

struct LedgerQueryRulesTests {

    @Test("聚合先验的顺序就是判据：「上次…花了多少」是最近一笔，不是合计")
    func aggregatePriorOrderMatters() {
        #expect(LedgerQueryRules.aggregatePrior("上次在星巴克花了多少") == .lastOccurrence)
        #expect(LedgerQueryRules.aggregatePrior("这个月比上个月多花了多少") == .delta)
        #expect(LedgerQueryRules.aggregatePrior("这个月记了几笔") == .count)
        #expect(LedgerQueryRules.aggregatePrior("钱花在哪些分类") == .byCategory)
        #expect(LedgerQueryRules.aggregatePrior("哪家店花得最多") == .topMerchants)
        #expect(LedgerQueryRules.aggregatePrior("近一年的走势") == .trend)
        #expect(LedgerQueryRules.aggregatePrior("这个月花了多少") == .total)
        #expect(LedgerQueryRules.aggregatePrior("随便说点什么") == nil)
    }

    @Test("时段先验的顺序就是判据：「上个自然月」不是「上个月」，「近一年」不是「今年」")
    func periodPriorOrderMatters() {
        #expect(LedgerQueryRules.periodPrior("上个自然月花了多少") == .lastCalendarMonth)
        #expect(LedgerQueryRules.periodPrior("按自然月算这个月花了多少") == .thisCalendarMonth)
        #expect(LedgerQueryRules.periodPrior("上个月花了多少") == .lastPeriod)
        #expect(LedgerQueryRules.periodPrior("最近一年花了多少") == .last12Months)
        #expect(LedgerQueryRules.periodPrior("今年花了多少") == .thisYear)
        #expect(LedgerQueryRules.periodPrior("去年花了多少") == .lastYear)
        #expect(LedgerQueryRules.periodPrior("近三个月花了多少") == .last3Months)
        #expect(LedgerQueryRules.periodPrior("有史以来一共花了多少") == .allTime)
        #expect(LedgerQueryRules.periodPrior("这个月花了多少") == .thisPeriod)
        #expect(LedgerQueryRules.periodPrior("花了多少") == nil)
        // ⚠️「last year」必须排在 last12Months 之后才判得对（评测台红过一次）
        #expect(LedgerQueryRules.periodPrior("how much at Tesco last year") == .lastYear)
        #expect(LedgerQueryRules.periodPrior("the last 12 months") == .last12Months)
    }

    /// ⭐ 差额问句里的「上个月」是**基线**不是时段 —— 剪掉参照从句之后才判时段。
    /// ⛔ 不剪就会答成「上期 vs 上上期」（评测台 `q-delta` / `en-delta` 各红过一次）。
    @Test("差额问句：参照从句先剪掉，再判时段")
    func deltaBaselineClauseIsStrippedBeforePeriod() {
        #expect(LedgerQueryRules.periodPrior("这个月比上个月多花了多少", aggregate: .delta)
                == .thisPeriod)
        #expect(LedgerQueryRules.periodPrior("今年比去年多花了多少", aggregate: .delta)
                == .thisYear)
        // ⛔ 不传 aggregate 时不剪 —— 剪不剪由聚合决定，不是无条件行为
        #expect(LedgerQueryRules.periodPrior("这个月比上个月多花了多少") == .lastPeriod)
        // 模型那一格在差额问句上被**整格忽略**（它分不清时段与基线）
        let query = LedgerQueryRules.resolve(utterance: "How much more than last month did I spend",
                                              raw: ["aggregate": "delta", "period": "lastPeriod"])
        #expect(query.aggregate == .delta)
        #expect(query.period == .thisPeriod)
    }

    /// ⭐⭐ 自由字段的闸门（R-A/R-C 实测：自由 String 会被凭空填）。
    ///
    /// ⚠️ 这一组的每一条都对应 **P7 实测抓到的一种真实失败形态**：第一版闸门只有
    /// 「这个串出现在原话里」，而整句话平凡地出现在自己里面 —— 26 句里 20 句拿到了
    /// `merchant=这个月吃饭花了多少`。
    @Test("商户闸门：整句灌进来 / 问句标记 / 分类名 / 没有地点介词，四种一律丢弃")
    func merchantGateRejectsEveryObservedFailureShape() {
        // ✓ 真的说了店名，且前面有地点介词
        #expect(LedgerQueryRules.sanitizedMerchant("星巴克", in: "上次在星巴克花了多少") == "星巴克")
        #expect(LedgerQueryRules.sanitizedMerchant("Tesco", in: "how much at Tesco last year") == "Tesco")

        // ① 整句话灌进来（第一版的洞）
        #expect(LedgerQueryRules.sanitizedMerchant("这个月吃饭花了多少",
                                                    in: "这个月吃饭花了多少") == nil)
        // ② 候选里夹着问句标记
        #expect(LedgerQueryRules.sanitizedMerchant("这个月在星巴克",
                                                    in: "这个月在星巴克花了多少") == nil)
        // ③ 分类不是商户
        #expect(LedgerQueryRules.sanitizedMerchant("Dining",
                                                    in: "how much did I spend at Dining last month",
                                                    categories: ["Dining"]) == nil)
        // ④ 没有地点介词（「坐车」是分类线索，不是店名）
        #expect(LedgerQueryRules.sanitizedMerchant("坐车", in: "上个月坐车花了多少") == nil)

        // 凭空造的：原话里根本没有这两个字
        #expect(LedgerQueryRules.sanitizedMerchant("星巴克", in: "这个月花了多少") == nil)
        // 纯数字不是商户名（多半是被灌进来的金额）
        #expect(LedgerQueryRules.sanitizedMerchant("100", in: "在 100 花了多少") == nil)
        #expect(LedgerQueryRules.sanitizedMerchant("   ", in: "这个月花了多少") == nil)
        #expect(LedgerQueryRules.sanitizedMerchant(nil, in: "随便") == nil)
    }

    /// ⭐ 币种那一格是 anyOf，而 anyOf **没有「不填」的偏置** —— P7 实测 26 句里 11 句
    /// 被填上了词表的第一项。这道闸把它压回 0。
    @Test("币种闸门：用户没提这支币种就一律丢弃（码 / 符号 / 说法三条路）")
    func currencyMustBeMentioned() {
        #expect(LedgerQueryRules.mentionsCurrency("EUR", in: "这个月 EUR 花了多少"))
        #expect(LedgerQueryRules.mentionsCurrency("EUR", in: "这个月欧元花了多少"))
        #expect(LedgerQueryRules.mentionsCurrency("GBP", in: "spent £30 today"))
        #expect(LedgerQueryRules.mentionsCurrency("CHF", in: "瑞郎花了多少"))
        #expect(!LedgerQueryRules.mentionsCurrency("CNY", in: "上个月一共花了多少钱"))
        #expect(!LedgerQueryRules.mentionsCurrency("GBP", in: "How much did I spend this month"))
        // ⛔ ¥/￥ 刻意不收（CNY 与 JPY 共用它，猜错就是换了一支币种）
        #expect(!LedgerQueryRules.mentionsCurrency("CNY", in: "花了 ¥30"))
    }

    /// ⭐⭐ R-V：**字母型的币种说法要过词边界**（multi-entry 探针 round2 §7-② 打出来的）。
    /// 病例「Franco Manca」：`normalize` 删空白后 `francomanca` 里夹着 `franc`。
    /// 这条闸在两条链路上代价不同 —— 查询侧是**一个凭空的过滤维度把答案静默砍成 0**
    /// （§6 第 6 条那一族），记账侧是**账本里多了一笔别的钱**。
    @Test("币种闸门 · 词边界：店名里夹着的 franc / euro / pound 不算「说了这支币种」")
    func currencyWordsNeedAWordBoundary() {
        #expect(!LedgerQueryRules.mentionsCurrency("CHF", in: "这个月在 Franco Manca 花了多少"))
        #expect(!LedgerQueryRules.mentionsCurrency("EUR", in: "Eurospar 12"))
        #expect(!LedgerQueryRules.mentionsCurrency("GBP", in: "Poundland 5"))
        // R-Q 在 `AssistantRouterRules.currencyMarkerHit` 上点名过的两条同族，这张表当时没跟上
        #expect(!LedgerQueryRules.mentionsCurrency("EUR", in: "Europa Park 40"))
        #expect(!LedgerQueryRules.mentionsCurrency("GBP", in: "3 liquid ounces"))
    }

    /// ⭐ 上一条的另一半：**贴着数字或汉字仍然算数**。
    /// ⚠️ 这两种写法各自都有真实用户：`12.40GBP` 是键盘上不打空格的人，
    /// 「这个月EUR花了多少」是中文句子（汉字之间本来就没有空格）。
    /// 判掉任何一种 = 一支说出口的币种读不出来（`LedgerWordBoundary.latinLetters` 的碑）。
    @Test("币种闸门 · 边界的另一半：数字与汉字都算边界")
    func currencyStillReadsWhenGluedToDigitsOrHanzi() {
        #expect(LedgerQueryRules.mentionsCurrency("GBP", in: "Tesco 12.40GBP"))
        #expect(LedgerQueryRules.mentionsCurrency("EUR", in: "Ristorante 24EUR"))
        #expect(LedgerQueryRules.mentionsCurrency("EUR", in: "这个月EUR花了多少"))
        #expect(LedgerQueryRules.mentionsCurrency("GBP", in: "花了30pounds"))
        #expect(LedgerQueryRules.mentionsCurrency("CNY", in: "面馆 26 人民币"))
        // 多词说法（四语半边）走的是同一条路，⛔ 别让它掉队
        #expect(LedgerQueryRules.mentionsCurrency("CHF", in: "j'ai payé 30 francs suisses"))
        #expect(LedgerQueryRules.mentionsCurrency("CHF", in: "30 schweizer franken"))
        #expect(LedgerQueryRules.mentionsCurrency("USD", in: "gasté 40 dólares"))
    }

    /// ⭐⭐ 把上面那条闸放回 `resolve` 里跑一遍 —— 这才是用户真会遇到的形状：
    /// anyOf 没有「不填」的偏置，模型**一定**会给币种那一格填一个值（P7 实测 26 句里 11 句），
    /// 而修前「Franco Manca」这个店名会让那个凭空的 `CHF` **通过**「用户真的说了吗」的闸
    /// ⇒ 查询被静默加上一个币种过滤维度 ⇒ 答案是 0。
    @Test("resolve：模型凭空填的 CHF 被词边界闸挡下，商户照旧留着")
    func phantomCurrencyIsDroppedButMerchantSurvives() {
        let query = LedgerQueryRules.resolve(
            utterance: "这个月在 Franco Manca 花了多少",
            raw: ["currency": "CHF", "merchant": "Franco Manca"],
            categories: ["餐饮", "交通"],
            currencies: ["GBP", "EUR", "CHF", "CNY"])
        #expect(query.currency == nil)              // ⛔ 修前是 "CHF"
        #expect(query.merchant == "Franco Manca")
        #expect(query.aggregate == .total)
        #expect(query.period == .thisPeriod)
    }

    /// ⭐⭐ 分类那一格的闸门：**用户一个多余的词都没说时，不许有任何过滤维度。**
    @Test("内容闸门：剪掉标记与功能词之后还剩东西，才允许有分类过滤")
    func contentGateKeepsOnlyRealTopics() {
        // 剩下真内容 → 放行
        #expect(LedgerQueryRules.hasContentBeyondMarkers("这个月吃饭花了多少"))
        #expect(LedgerQueryRules.hasContentBeyondMarkers("上个月坐车花了多少"))
        #expect(LedgerQueryRules.hasContentBeyondMarkers("How much did I spend on Dining last month"))
        // 一个多余的词都没说 → 拦下（这几句 P7 全部被填过假分类）
        #expect(!LedgerQueryRules.hasContentBeyondMarkers("上个月一共花了多少钱"))
        #expect(!LedgerQueryRules.hasContentBeyondMarkers("去年一共花了多少"))
        #expect(!LedgerQueryRules.hasContentBeyondMarkers("钱都花在哪些分类了"))
        #expect(!LedgerQueryRules.hasContentBeyondMarkers("这个月记了几笔"))
        #expect(!LedgerQueryRules.hasContentBeyondMarkers("How much did I spend this month"))
        #expect(!LedgerQueryRules.hasContentBeyondMarkers("how many entries did I log this month"))
        // 认定过的商户要一起剪掉，否则店名会被当成「还剩内容」
        #expect(!LedgerQueryRules.hasContentBeyondMarkers("上次在星巴克花了多少",
                                                          merchant: "星巴克"))
        // 显式说出分类名 → 直接放行（那条路上没有猜）
        #expect(LedgerQueryRules.hasContentBeyondMarkers("这个月餐饮花了多少",
                                                         categories: ["餐饮"]))
    }

    /// 比较词的那道闸（本轮实测红出来的）。
    @Test("金额比较词必须后跟一个数：没有数就不是金额区间")
    func amountComparatorNeedsANumber() {
        let text = AssistantRouterRules.normalize("how much more than last month")
        #expect(!LedgerQueryRules.followedByAmount(text, "morethan"))
        let withNumber = AssistantRouterRules.normalize("more than 50 pounds")
        #expect(LedgerQueryRules.followedByAmount(withNumber, "morethan"))
        let withSymbol = AssistantRouterRules.normalize("more than £50")
        #expect(LedgerQueryRules.followedByAmount(withSymbol, "morethan"))
    }

    @Test("词表命中才算数：大小写/空白归一，表外一律丢弃")
    func pickedValidatesAgainstVocabulary() {
        #expect(LedgerQueryRules.picked("gbp", from: ["GBP", "EUR"]) == "GBP")
        #expect(LedgerQueryRules.picked(" 餐饮 ", from: ["餐饮", "交通"]) == "餐饮")
        #expect(LedgerQueryRules.picked("JPY", from: ["GBP", "EUR"]) == nil)
        #expect(LedgerQueryRules.picked(nil, from: ["GBP"]) == nil)
        #expect(LedgerQueryRules.picked("", from: ["GBP"]) == nil)
    }

    @Test("合成：代码先验压过模型；两者都落空才走默认档")
    func resolvePrefersPriorOverModel() {
        // 先验说 total/thisPeriod，模型说 trend/lastYear —— 先验赢
        let a = LedgerQueryRules.resolve(utterance: "这个月花了多少",
                                          raw: ["aggregate": "trend", "period": "lastYear"])
        #expect(a.aggregate == .total)
        #expect(a.period == .thisPeriod)

        // 先验落空 → 聚合用模型那一格；⭐ 时段那一格 2026-09-22 起要句里真有时段词才看
        //   （「吃的那些呢」一个时段词都没有 ⇒ 默认本期，碑在 `LedgerQueryRules.mentionsPeriodWord`；
        //   修前这里期望 `.lastYear`）。
        let b = LedgerQueryRules.resolve(utterance: "吃的那些呢",
                                          raw: ["aggregate": "byCategory", "period": "lastYear"])
        #expect(b.aggregate == .byCategory)
        #expect(b.period == .thisPeriod)

        // 两者都落空 → 默认档（最普通的那个问题）
        let c = LedgerQueryRules.resolve(utterance: "吃的那些呢", raw: [:])
        #expect(c.aggregate == .total)
        #expect(c.period == .thisPeriod)

        // ⭐ 唯一的例外：「上次…」的默认时段是**全部时间**，不是本期
        //    （压在本期里会在「这个月没去过」时给一句技术上正确、实际没用的答案）。
        let e = LedgerQueryRules.resolve(utterance: "上次在星巴克花了多少", raw: [:])
        #expect(e.aggregate == .lastOccurrence)
        #expect(e.period == .allTime)
        // 但用户点名了时段就听他的
        let f = LedgerQueryRules.resolve(utterance: "这个月上次在星巴克花了多少", raw: [:])
        #expect(f.period == .thisPeriod)

        // 模型给了个表外的串 → 当没给
        let d = LedgerQueryRules.resolve(utterance: "吃的那些呢",
                                          raw: ["aggregate": "median", "period": "someday"])
        #expect(d.aggregate == .total)
        #expect(d.period == .thisPeriod)
    }

    @Test("合成：三维过滤各自过闸")
    func resolveValidatesFilters() {
        let query = LedgerQueryRules.resolve(
            utterance: "这个月在 Tesco 的餐饮花了多少 GBP",
            raw: ["category": "餐饮", "currency": "gbp", "merchant": "Tesco"],
            categories: ["餐饮", "交通"],
            currencies: ["GBP", "EUR"])
        #expect(query.category == "餐饮")
        #expect(query.currency == "GBP")
        #expect(query.merchant == "Tesco")
        #expect(query.hasFilters)

        // 分类不在库里 / 商户不在原话里 → 全部丢弃
        let clean = LedgerQueryRules.resolve(
            utterance: "这个月花了多少",
            raw: ["category": "宠物", "currency": "JPY", "merchant": "Tesco"],
            categories: ["餐饮"], currencies: ["GBP"])
        #expect(clean.category == nil)
        #expect(clean.currency == nil)
        #expect(clean.merchant == nil)
        #expect(!clean.hasFilters)
    }
}

// MARK: - ⑥ schema 本身（字段清单与两张封闭词表）

struct LedgerQuerySchemaTests {

    @Test("七格，名字与形状逐位钉死（⚠️ 改这里 = 评测台 golden 全量重录）")
    func fieldPlansAreExactlyFive() {
        let plans = LedgerQuerySchema.fieldPlans
        // ⭐ R-M0 补了 kind / settleState 两维（⛔ 零新聚合值 —— 「还有多少没报」
        //   是 total × kind × settleState 的组合，不是第八个 `LedgerQueryAggregate`）。
        #expect(plans.map(\.name) == ["aggregate", "period", "category", "currency", "merchant",
                                      "kind", "settleState"])
        #expect(plans[0].shape == .fixed(LedgerQueryAggregate.allCases.map(\.rawValue)))
        // ⚠️ W3：这一格是 **`modelVocabulary`**（9 档）而不是 `allCases`（16 档）——
        //    七个新档只走代码先验，理由（含七趟实测）在那个属性的碑上。
        #expect(plans[1].shape == .fixed(LedgerQueryPeriod.modelVocabulary.map(\.rawValue)))
        #expect(plans[2].shape == .runtime(.category))
        #expect(plans[3].shape == .runtime(.currency))
        #expect(plans[4].shape == .free)
        #expect(plans[5].shape == .fixed(LedgerQueryKind.allCases.map(\.rawValue)))
        #expect(plans[6].shape == .fixed(LedgerQuerySettleState.allCases.map(\.rawValue)))
        for plan in plans {
            #expect(!plan.description.isEmpty, "\(plan.name) 的英文描述是 prompt 的一部分，不许空")
        }
    }

    /// ⭐ 枚举顺序即偏置（P2 实测）：最常见的那一档必须排第一 —— 答错时也是答成
    /// 最普通的那个问题。⛔ 别为了字母序或者「看着整齐」重排。
    @Test("两张封闭词表的第一位是默认档：total / thisPeriod")
    func mostCommonOptionComesFirst() {
        #expect(LedgerQuerySchema.aggregateOptions.first == LedgerQueryAggregate.total.rawValue)
        #expect(LedgerQuerySchema.periodOptions.first == LedgerQueryPeriod.thisPeriod.rawValue)
        #expect(LedgerQuerySchema.aggregateOptions.count == 7)
        // ⭐⭐⭐ **W3：时段枚举涨到 16 档，但 anyOf 仍然只放 9 档。**
        //    这不是漏了 —— 把候选表加到 16 个之后，端侧模型开始**间歇性抛
        //    `guardrailViolation`**，而且落在**与新档无关**的老问句上（本机七趟逐项排除：
        //    不是语料变长、不是 prompt 文字、就是候选表长度）。⛔ 别把七个新档补进这张表，
        //    补之前先把那七趟重做一遍 —— 完整判据在 `LedgerQueryPeriod.modelVocabulary` 的碑上。
        #expect(LedgerQuerySchema.periodOptions.count == 9)
        #expect(LedgerQueryPeriod.allCases.count == 17)
        #expect(LedgerQuerySchema.periodOptions
                == ["thisPeriod", "lastPeriod", "thisCalendarMonth", "lastCalendarMonth",
                    "last3Months", "last12Months", "thisYear", "lastYear", "allTime"],
                "既有九档的取值与顺序一格都不许动（顺序即偏置，P2）")
        // ⭐ 不进 anyOf 的那七档**必须每一档都有代码先验** —— 否则它就是一档
        //   谁都说不出来的死档（用户说了也落不到它身上）。
        let priorOnly = LedgerQueryPeriod.allCases.filter { !LedgerQueryPeriod.modelVocabulary.contains($0) }
        #expect(priorOnly.count == 8)
        let tabled = Set(LedgerQueryRules.periodMarkers.map(\.period))
        for period in priorOnly {
            #expect(tabled.contains(period), "\(period) 既不在 anyOf 里、也没有先验词表 —— 它是一档死档")
        }
        #expect(Set(LedgerQuerySchema.aggregateOptions).count == 7)
        #expect(Set(LedgerQuerySchema.periodOptions).count == 9)
        // ⛔ 金额两维**不在 schema 里**（碑在 `LedgerAmountBound`）——
        //    加回去 = 让模型凭空造一个阈值，而那个阈值会决定改掉/删掉哪几百笔账。
        #expect(!LedgerQuerySchema.fieldPlans.contains { $0.name.lowercased().contains("amount") })
    }

    @Test("prompt：不读 Date()，today 由调用方给（⛔ 否则 golden 天天假红）")
    func promptTakesTodayFromCaller() {
        let withDate = LedgerQuerySchema.prompt(utterance: "这个月花了多少", today: "2026-08-17")
        #expect(withDate.contains("Today is 2026-08-17."))
        #expect(withDate.contains("这个月花了多少"))
        let without = LedgerQuerySchema.prompt(utterance: "这个月花了多少")
        #expect(!without.contains("Today is"))
    }
}

// MARK: - ⑦ 金额区间（W3，审计缺口⑧）
//
// ⭐⭐ 这一组是「阈值全部在代码侧读」这条设计的会红读者。它挡三类静默失败：
// ① **方向读反**（「不超过 100」被读成「超过 100」）—— 同一句话圈出完全相反的两批账；
// ② **端点判错**（正好 100 的那一笔该不该在里面）—— 用户在卡上看得见那一笔；
// ③ **凭空读出一个阈值**（`over the last 3 months` → 「超过 3」）—— 在改动词上
//    那是一次范围完全错了的批量，而确认卡上的「N 笔」看起来完全正常。

struct LedgerAmountBoundTests {

    private func tag(_ text: String) -> String? {
        let bounds = LedgerQueryRules.amountBounds(text)
        return LedgerQueryRules.amountTag(above: bounds.above, below: bounds.below)
    }

    @Test("四族比较词各读各的方向与端点（中英四语）")
    func comparatorFamiliesReadTheRightSide() {
        // 下界 · 不含端点
        #expect(tag("超过 100 的都有哪些") == ">100")
        #expect(tag("show me entries more than 50") == ">50")
        #expect(tag("over £20") == ">20")
        #expect(tag("plus de 30 euros") == ">30")
        #expect(tag("más de 40") == ">40")
        // 下界 · 含端点
        #expect(tag("至少 100") == ">=100")
        #expect(tag("at least 100") == ">=100")
        #expect(tag("mindestens 60") == ">=60")
        #expect(tag("不少于 30 的") == ">=30")
        // 上界 · 不含端点
        #expect(tag("少于 20 的") == "<20")
        #expect(tag("under 10") == "<10")
        #expect(tag("weniger als 25") == "<25")
        // 上界 · 含端点
        #expect(tag("不超过 50 的") == "<=50")
        #expect(tag("at most 100") == "<=100")
        #expect(tag("no más de 40") == "<=40")
    }

    /// ⚠️⚠️ **长标记先扫是判据不是优化**：「不超过」里夹着「超过」、「不少于」里夹着
    /// 「少于」—— 判反一个就是把「≤50」执行成「>50」（完全相反的两批账）。
    @Test("否定式赢肯定式：「不超过」不是「超过」，「不少于」不是「少于」")
    func negatedComparatorsWinOverTheirSubstring() {
        #expect(tag("不超过 50 的") == "<=50")
        #expect(tag("不少于 30 的") == ">=30")
        #expect(tag("不多于 30 的") == "<=30")
        #expect(tag("不低于 30 的") == ">=30")
        #expect(tag("no more than 30") == "<=30")
        #expect(tag("no less than 30") == ">=30")
    }

    /// ⭐ 中文的「以上/以下」是**后置式**（数在前），且按中文惯例**含端点**。
    @Test("后置式：「100 以上」含 100，「50 块以下」含 50")
    func suffixFormsIncludeTheEndpoint() {
        #expect(tag("100 以上的") == ">=100")
        #expect(tag("500元以上的") == ">=500")
        #expect(tag("50 块以下的") == "<=50")
        #expect(tag("50以内的") == "<=50")
    }

    /// 区间式两端一律含 —— 一个人说出来的区间包含它自己的两个端点。
    @Test("区间式：中文「A 到 B 之间」与英文「between A and B」都读得出")
    func betweenFormsReadBothEnds() {
        #expect(tag("50 到 100 之间的") == ">=50,<=100")
        #expect(tag("50至100之间") == ">=50,<=100")
        #expect(tag("between 20 and 50") == ">=20,<=50")
        #expect(tag("entre 20 et 50") == ">=20,<=50")
        // 读出来是个空区间（「小于 100 大于 500」）⇒ 整条丢掉，⛔ 别自作主张换方向
        #expect(tag("小于 100 大于 500") == nil)
    }

    /// ⭐⭐ **本轮最要紧的一格**：`over` / `above` / `under` 收进解析表却**不进拒绝表**，
    /// 靠的就是「后面必须紧跟一个数」这道闸。这一组红了 = 那道闸破了。
    @Test("没有数就没有阈值：时间状语 / 比较句 / 词内子串一律读不出")
    func noNumberMeansNoBound() {
        #expect(tag("spending over the last 3 months") == nil)
        #expect(tag("show me the trend over the last 12 months") == nil)
        #expect(tag("how much more than last month") == nil)   // 查动词最常见的问法之一
        #expect(tag("超过一万的") == nil)                        // 没有阿拉伯数字
        #expect(tag("贵的那几笔") == nil)
        // ⚠️ 词边界：`recover 50` 里夹着 `over`（本仓「字母词夹在真词里」第六次复发）
        #expect(tag("recover 50 pounds") == nil)
        #expect(tag("gegenüber 50") == nil)
    }

    /// ⭐ 量词判据**整条转调 `LedgerSentenceRules`**（全 App 唯一一份「这个数是不是钱」）。
    /// ⛔ 别在查动词这边另写一张单位词表。
    @Test("数字后面是量词/时间单位就不是阈值（over 3 months / 超过 3 个月）")
    func quantifiersAreNotThresholds() {
        #expect(tag("over 3 months ago") == nil)
        #expect(tag("超过 3 个月了") == nil)
        #expect(tag("over 5 people") == nil)
        #expect(tag("more than 2 times") == nil)
        // 但币种全名压过量词单字（同 R-V 那条碑）：这几条仍然是钱
        #expect(tag("over 20 quid") == ">20")
        #expect(tag("more than 30 pounds") == ">30")
        #expect(tag("超过 100 块") == ">100")
        // 时间状语在前、真阈值在后：只读得出后面那一个
        #expect(tag("在过去 3 个月里超过 100 的") == ">100")
    }

    /// ⚠️ 分组逗号：`AmountFieldText.parse` 把 `,` 一律当小数点（de/fr 的正业），
    /// 于是「超过 1,000」会读成 **1.0** —— 在删除档上那是把整本账扫进一次批量。
    @Test("分组逗号 vs 小数逗号：1,000 是一千，12,50 是十二块五")
    func groupingCommaIsNotADecimalPoint() {
        #expect(tag("超过 1,000 的") == ">1000")
        #expect(tag("more than 12,345,678") == ">12345678")
        #expect(tag("12,50 以上") == ">=12.5")
        #expect(tag("超过 0,5 的") == ">0.5")
    }

    /// ⭐⭐ **端点那一笔的去留**（审计缺口⑧点名要的那一格）。
    @Test("正好落在边界上的那一笔：「超过 100」不含它，「至少 100」含它")
    func exactlyOnTheBoundary() {
        func hits(_ text: String, _ amount: Double) -> Bool {
            let bounds = LedgerQueryRules.amountBounds(text)
            return LedgerRowMatcher(category: nil, currency: nil, merchant: nil,
                                    amountAbove: bounds.above, amountBelow: bounds.below)
                .matches(merchant: "M", category: "C", currency: "GBP", amount: amount)
        }
        #expect(hits("超过 100 的", 100) == false)
        #expect(hits("超过 100 的", 100.01))
        #expect(hits("至少 100 的", 100))
        #expect(hits("100 以上的", 100))
        #expect(hits("少于 100 的", 100) == false)
        #expect(hits("不超过 100 的", 100))
        #expect(hits("50 到 100 之间的", 100))
        #expect(hits("50 到 100 之间的", 50))
        #expect(hits("50 到 100 之间的", 49.99) == false)
    }

    /// ⭐⭐ **符号语义**：阈值比的是 `abs(金额)`（碑在 `LedgerRowMatcher` 类型头）。
    /// ⚠️ 这一组红了说明有人把它改成了净额 —— 那会让「少于 20 的」命中每一笔退款。
    @Test("退款按绝对值参与：−150 是「超过 100」的一笔，不是「少于 20」的一笔")
    func thresholdsCompareTheAbsoluteValue() {
        let big = LedgerRowMatcher(category: nil, currency: nil, merchant: nil,
                                   amountAbove: LedgerAmountBound(100, inclusive: false))
        #expect(big.matches(merchant: "M", category: "C", currency: "GBP", amount: -150))
        #expect(big.matches(merchant: "M", category: "C", currency: "GBP", amount: 150))
        #expect(big.matches(merchant: "M", category: "C", currency: "GBP", amount: -50) == false)

        let small = LedgerRowMatcher(category: nil, currency: nil, merchant: nil,
                                     amountBelow: LedgerAmountBound(20, inclusive: false))
        #expect(small.matches(merchant: "M", category: "C", currency: "GBP", amount: -150) == false,
                "净额语义会让每一笔退款都落进「少于 20」")
        #expect(small.matches(merchant: "M", category: "C", currency: "GBP", amount: -5))
    }

    /// 金额维**算收窄**（改动词的范围咽喉读它）—— 碑在 `LedgerEditRequest.hasScope`。
    @Test("金额维进 isUnfiltered / hasScope：「把超过 500 的都标成报销」说清楚了范围")
    func amountCountsAsScope() {
        #expect(LedgerRowMatcher(category: nil, currency: nil, merchant: nil).isUnfiltered)
        #expect(LedgerRowMatcher(category: nil, currency: nil, merchant: nil,
                                 amountAbove: LedgerAmountBound(500, inclusive: false))
                .isUnfiltered == false)

        let request = LedgerEditRules.resolve(utterance: "把超过 500 的都标成报销", raw: [:],
                                              categories: ["餐饮"], accounts: [])
        #expect(request.action == .setKind)
        #expect(request.targetKind == .reimbursable)
        #expect(request.amountTag == ">500")
        #expect(request.hasScope)
        #expect(LedgerEditRules.unsupported(request) == nil, "范围咽喉把一句说清楚了的话顶回去了")
    }

    /// 查与改**共用同一份解析器**（⛔ 两条路不许各写一份 —— 「超过 100 的」必须是同一批账）。
    @Test("查与改读出来的阈值逐位相同")
    func queryAndEditReadTheSameThreshold() {
        for text in ["超过 100 的", "50 到 100 之间的", "under 30", "不超过 50 的"] {
            let query = LedgerQueryRules.resolve(utterance: text, raw: [:])
            let edit = LedgerEditRules.resolve(utterance: text, raw: [:])
            #expect(query.amountTag == edit.amountTag, "「\(text)」在查和改里读出了两个阈值")
        }
    }
}

// MARK: - ⑧ 时段诱饵（W3）

/// ⭐⭐ 「上上周」里夹着「上周」。**改动词那条路一次都不过拒绝表**，
/// 所以剪刀必须放在 `periodPrior` 这一层 —— 不然「删掉上上周的账」会删掉上周的账。
struct LedgerPeriodDecoyTests {

    @Test("诱饵不被读成它夹着的那一档（查与改共用同一把剪刀）")
    func decoysNeverResolveToTheArchiveTheyContain() {
        let decoys = ["上上周花了多少", "上上个季度花了多少", "上上上个月花了多少",
                      "the day before yesterday", "avant-hier", "week before last"]
        for text in decoys {
            #expect(LedgerQueryRules.periodPrior(text) == nil,
                    "「\(text)」被读成了 \(String(describing: LedgerQueryRules.periodPrior(text)))")
        }
        // 查动词那条路上它们落成一次**说得出理由**的拒绝
        for text in ["上上周花了多少", "the day before yesterday"] {
            #expect(LedgerQueryRules.refusal(for: text) == .unsupportedPeriod)
        }
        // 而它们夹着的那一档本身照常读得出
        #expect(LedgerQueryRules.periodPrior("上周花了多少") == .lastWeek)
        #expect(LedgerQueryRules.periodPrior("yesterday") == .yesterday)
        #expect(LedgerQueryRules.periodPrior("上个季度花了多少") == .lastQuarter)
        #expect(LedgerQueryRules.periodPrior("上上个月花了多少") == .monthBeforeLast)
    }

    /// ⚠️ 「本**周期**」里夹着「本周」——「周期」那一族必须排在周那一族**之前**。
    @Test("「周期」不是「周」：本周期 / 上周期落在账单周期档")
    func billingPeriodIsNotAWeek() {
        #expect(LedgerQueryRules.periodPrior("本周期花了多少") == .thisPeriod)
        #expect(LedgerQueryRules.periodPrior("这个周期花了多少") == .thisPeriod)
        #expect(LedgerQueryRules.periodPrior("上周期花了多少") == .lastPeriod)
        #expect(LedgerQueryRules.periodPrior("上个周期花了多少") == .lastPeriod)
        #expect(LedgerQueryRules.periodPrior("本周花了多少") == .thisWeek)
    }

    /// 七档新时段的先验（中英四语各抽一格）—— 六语必须同时读得出，⛔ 不许只补中文。
    @Test("七档新时段的先验：中英四语各读得出")
    func newPeriodPriorsFireInEveryLanguage() {
        let cases: [(String, LedgerQueryPeriod)] = [
            ("今天花了多少", .today), ("how much today", .today),
            ("hoy", .today), ("hoje", .today), ("heute", .today),
            ("昨天花了多少", .yesterday), ("yesterday", .yesterday),
            ("hier", .yesterday), ("gestern", .yesterday), ("ayer", .yesterday),
            ("本周花了多少", .thisWeek), ("this week", .thisWeek),
            ("cette semaine", .thisWeek), ("diese woche", .thisWeek), ("esta semana", .thisWeek),
            ("上周花了多少", .lastWeek), ("上个星期", .lastWeek), ("last week", .lastWeek),
            ("la semaine dernière", .lastWeek), ("a semana passada", .lastWeek),
            ("这个季度花了多少", .thisQuarter), ("this quarter", .thisQuarter),
            ("ce trimestre", .thisQuarter), ("este trimestre", .thisQuarter),
            ("上个季度花了多少", .lastQuarter), ("last quarter", .lastQuarter),
            ("letztes quartal", .lastQuarter), ("trimestre passado", .lastQuarter),
            ("上上个月花了多少", .monthBeforeLast), ("month before last", .monthBeforeLast),
            ("il y a deux mois", .monthBeforeLast), ("vorletzten monat", .monthBeforeLast),
        ]
        for (text, want) in cases {
            #expect(LedgerQueryRules.periodPrior(text) == want,
                    "「\(text)」→ \(String(describing: LedgerQueryRules.periodPrior(text)))，期望 \(want)")
        }
    }

    /// ⭐⭐ **改动词那一格的会红读者**（评测台 P8 `e-period-decoy` 打出来的）：
    /// 剪掉诱饵之后 `periodPrior` 落空，而 `.recategorize` 是**信模型的时段格**的 ——
    /// 不把模型那一格也丢掉，「把上上周所有 Tesco 改成日用」就会落在上个月的账上。
    @Test("诱饵句里模型的时段格整格不看：改动词落回默认档，⛔ 不落成它夹着的那一档")
    func decoysAlsoDisarmTheModelPeriodField() {
        #expect(LedgerQueryRules.mentionsPeriodDecoy("把上上周所有 Tesco 改成日用"))
        #expect(LedgerQueryRules.mentionsPeriodDecoy("把上周所有 Tesco 改成日用") == false)

        let decoyed = LedgerEditRules.resolve(utterance: "把上上周所有 Tesco 改成日用",
                                              raw: ["period": "lastWeek", "merchant": "Tesco",
                                                    "targetCategory": "日用"],
                                              categories: ["日用", "餐饮"])
        #expect(decoyed.period == .thisPeriod, "诱饵句吃下了模型猜的那一段")
        // 对照（2026-09-22 改判）：没有诱饵、也没有任何时段词时**同样**不看模型那一格 —— 落默认本期。
        //   修前这里期望 `.lastWeek`（理由是「别把诱饵这条例外推广成一律不信模型」）；AFM 3 实测
        //   正是在这种句子上凭空填时段，碑在 `LedgerQueryRules.mentionsPeriodWord`。
        let normal = LedgerEditRules.resolve(utterance: "把所有 Tesco 改成日用",
                                             raw: ["period": "lastWeek", "merchant": "Tesco",
                                                   "targetCategory": "日用"],
                                             categories: ["日用", "餐饮"])
        #expect(normal.period == .thisPeriod)
        // 有时段词的句子照旧走先验（模型那一格既压不过它、也用不着它）。
        let worded = LedgerEditRules.resolve(utterance: "把上周所有 Tesco 改成日用",
                                             raw: ["period": "lastPeriod", "merchant": "Tesco",
                                                   "targetCategory": "日用"],
                                             categories: ["日用", "餐饮"])
        #expect(worded.period == .lastWeek)
    }

    /// ⭐ 对手方切段先验在**改**动词上也要有（P8 `e-settle-iou`：模型整格漏抽商户，
    /// 一句明明点了名的话落成 needsNarrowerScope 误拒）。⛔ 两条路不许各切一份。
    @Test("「跟老王的账结清了」：模型漏抽商户时，代码先验兜得住")
    func counterpartyPriorAlsoBacksTheEditVerb() {
        let request = LedgerEditRules.resolve(utterance: "跟老王的账结清了", raw: [:])
        #expect(request.action == .settle)
        #expect(request.merchant == "老王")
        #expect(request.period == .allTime)
        #expect(LedgerEditRules.unsupported(request) == nil)
        // 查那边切出来的是同一个人（同一份 `counterpartyPrior`）。
        let query = LedgerQueryRules.resolve(utterance: "跟老王的账还欠我多少", raw: [:])
        #expect(query.merchant == "老王")
        // ⚠️ 只在结清档/借贷档下兜底：一句普通的改分类不许凭空多一个「对手方」。
        let plain = LedgerEditRules.resolve(utterance: "跟朋友的那顿饭改成餐饮", raw: [:],
                                            categories: ["餐饮"])
        #expect(plain.merchant == nil)
    }

    /// ⚠️ 既有九档**一格都不许被新档抢走**（顺序即偏置，也是回归的第一现场）。
    @Test("既有九档没有被新档抢走")
    func existingArchivesAreUntouched() {
        #expect(LedgerQueryRules.periodPrior("这个月花了多少") == .thisPeriod)
        #expect(LedgerQueryRules.periodPrior("上个月花了多少") == .lastPeriod)
        #expect(LedgerQueryRules.periodPrior("上个自然月花了多少") == .lastCalendarMonth)
        #expect(LedgerQueryRules.periodPrior("按自然月算这个月花了多少") == .thisCalendarMonth)
        #expect(LedgerQueryRules.periodPrior("近三个月花了多少") == .last3Months)
        #expect(LedgerQueryRules.periodPrior("最近一年花了多少") == .last12Months)
        #expect(LedgerQueryRules.periodPrior("今年花了多少") == .thisYear)
        #expect(LedgerQueryRules.periodPrior("去年花了多少") == .lastYear)
        #expect(LedgerQueryRules.periodPrior("有史以来一共花了多少") == .allTime)
        #expect(LedgerQueryRules.periodPrior("how much at Tesco last year") == .lastYear)
        #expect(LedgerQueryRules.periodPrior("the last 12 months") == .last12Months)
    }
}

// MARK: - ⑨ 商户榜的折算档（§7-80，2026-08-24）
//
// ⭐ 要挡的那件事：`limit` 那一刀砍在**原币面额**上。多币种账本里，日元那几家便利店
//（面额比欧系大两个数量级）会把真正花得最多的那家店整个挤出榜，而结果卡上
// 没有任何东西提示他被截掉了 —— 与 §7-52「被截掉的桶零信号」同族。
// ⛔ 展示侧不在这一组的射程内：商户行仍印**原币、不带「≈」**（口径不打架，
//    §7-80 本文论证过），所以这一组测的全是**名次与在不在榜**。
// ⚠️ 契约本体（三档 / 撞平的三级键 / 先重排后截断）由 `ReviewDigestTests` 那一组钉；
//    这里钉的是**引擎有没有把表递进去**，以及**无表档一个字没变**。

@MainActor
struct LedgerQueryEngineMerchantConversionTests {

    /// 含 JPY 的表（base EUR；1 EUR = 0.5 GBP = 150 JPY ⇒ **1 GBP = 300 JPY**）。
    /// ⚠️ 与 `ReviewDigestTests.yenTable` 逐字同款 —— 两组测的是同一份契约的两端。
    private var yenTable: ExchangeRateTable {
        ExchangeRateTable.sanitized(base: "EUR", day: "2026-08-24", quoteDate: nil,
                                    rawRates: ["EUR": 1.0, "GBP": 0.5, "JPY": 150])
    }

    private func engine(_ m: TransactionManager,
                        conversion: LedgerQueryEngine.ConversionContext? = nil) -> LedgerQueryEngine {
        LedgerQueryEngine(manager: m, calendar: .current, startDay: MonthPeriod.current,
                          conversion: conversion)
    }

    private func merchants(_ outcome: LedgerQueryOutcome) -> [ReviewDigest.MerchantBucket] {
        guard case .answer(let answer) = outcome,
              case .merchants(let buckets, _) = answer.content else { return [] }
        return buckets
    }

    /// 引擎手上那一份行（`matchingRows` 的产物形态），用来与 `ReviewDigest` 直接对拍。
    private func rows(_ m: TransactionManager) -> [ReviewRow] {
        m.rangeTransactions(from: .distantPast, to: .distantFuture)
            .map { ReviewRow(amount: $0.amount, currencyCode: $0.currencyCode,
                             merchant: $0.merchant, category: $0.category,
                             date: $0.date, createdAt: $0.createdAt,
                             entryKind: $0.entryKind, splitTag: nil) }
    }

    /// 病灶形状：**5 家日元店 + 1 家英镑店**（引擎那一支的 limit 正好是 5）。
    ///
    /// 原币面额上英镑那家最小（300 < 8 200），折算到 GBP 之后它是**真第一名**：
    /// 按 1 GBP = 300 JPY，¥9,000 / ¥8,800 / ¥8,600 / ¥8,400 / ¥8,200 依次是
    /// £30.00 / £29.33 / £28.67 / £28.00 / £27.33，而 Tesco 是 £300.00 —— 榜首的 **10 倍**。
    /// ⚠️ Lawson 刻意拆成三笔（¥4,000 + ¥3,000 + ¥2,000）：桶合计与排序键都必须走
    /// 显示基准（`displaySum`），拆开才测得到「先分桶再折算」这一步。
    private func seedYenLedger(_ m: TransactionManager) throws {
        func add(_ amount: Double, _ currency: String, _ merchant: String, _ day: Int) throws {
            _ = try m.save(amount: amount, currency: currency, merchant: merchant,
                           date: local(2026, 8, day), category: "Dining",
                           allowDuplicate: true)
        }
        try add(4000, "JPY", "Lawson", 3)
        try add(3000, "JPY", "Lawson", 4)
        try add(2000, "JPY", "Lawson", 5)
        try add(8800, "JPY", "FamilyMart", 6)
        try add(8600, "JPY", "Sukiya", 7)
        try add(8400, "JPY", "Matsuya", 8)
        try add(8200, "JPY", "Yoshinoya", 9)
        try add(300, "GBP", "Tesco", 10)
    }

    /// ⭐⭐ **本条就是 §7-80 本身**：有表时真第一名必须在榜。
    /// ⛔ 只测名次不够 —— 「先按原币截前 5、再对这 5 个折算排序」的实现名次也对，
    ///    却把 Tesco 整个丢了。所以两条断言缺一不可：**它在榜** + **它在榜首**。
    @Test("⭐ 折算档：跨币种截断不再挤掉真第一名（有表 → Tesco 在榜且居首）")
    func convertedTierKeepsTheRealTopMerchantOnTheBoard() throws {
        let m = try makeManager()
        try seedYenLedger(m)
        let now = local(2026, 8, 17)
        let context = LedgerQueryEngine.ConversionContext(target: "GBP", table: yenTable)
        let got = merchants(engine(m, conversion: context)
            .run(LedgerQuery(aggregate: .topMerchants, period: .allTime), now: now))

        #expect(got.map(\.merchant) == ["Tesco", "Lawson", "FamilyMart", "Sukiya", "Matsuya"])
        #expect(got.count == 5)
        // 展示口径**没变**：印的仍是原币那个数（£300.00 / ¥9,000），⛔ 不是折算值。
        #expect(got[0].currency == "GBP" && got[0].total == 300)
        #expect(got[1].currency == "JPY" && got[1].total == 9000)   // 4000+3000+2000，桶真的并了
        // 折算后最小的那家（¥8,200 ≈ £27.33）是被截掉的那一个。
        #expect(!got.contains { $0.merchant == "Yoshinoya" })
    }

    /// ⭐ **无表档回归**：不给折算上下文时，与 2026-08-24 之前逐字相同 ——
    /// 真第一名确实被挤出榜（这不是新 bug，是 §7-80 那条账的现场）。
    @Test("无表档：行为与改动前逐字相同（真第一名被原币面额挤出榜）")
    func stackedTierIsUnchanged() throws {
        let m = try makeManager()
        try seedYenLedger(m)
        let now = local(2026, 8, 17)
        let got = merchants(engine(m)
            .run(LedgerQuery(aggregate: .topMerchants, period: .allTime), now: now))

        #expect(got.map(\.merchant) == ["Lawson", "FamilyMart", "Sukiya", "Matsuya", "Yoshinoya"])
        #expect(!got.contains { $0.merchant == "Tesco" })
        // 与既有那条对拍同一句话：无表档 = `ReviewDigest.topMerchants` 的默认实参档。
        #expect(got == ReviewDigest.topMerchants(rows: rows(m), limit: 5))
    }

    /// ⭐ **两档都对拍**：引擎不许在委托之外自己动一根手指
    ///（文件头第二条纪律：这里一个新口径都不许发明）。
    @Test("两档逐位对拍 ReviewDigest.topMerchants（引擎只负责把哪一档形参递进去）")
    func bothTiersMatchReviewDigest() throws {
        let m = try makeManager()
        try seedYenLedger(m)
        let now = local(2026, 8, 17)
        let query = LedgerQuery(aggregate: .topMerchants, period: .allTime)
        let context = LedgerQueryEngine.ConversionContext(target: "GBP", table: yenTable)

        #expect(merchants(engine(m).run(query, now: now))
                == ReviewDigest.topMerchants(rows: rows(m), limit: 5))
        #expect(merchants(engine(m, conversion: context).run(query, now: now))
                == ReviewDigest.topMerchants(rows: rows(m), limit: 5, resolvedTier: true,
                                             target: "GBP", table: yenTable))
    }

    /// ⚠️⚠️ **单币种账本不许进折算档**（`merchantRanking` 那道币种数闸的**现状钉**）。
    ///
    /// 折算要取整到目标币的最小单位：¥9,000 与 ¥8,999 折到 GBP **都是 £30.00**。
    ///
    /// ⚠️ **2026-08-25 起这条不再是那道闸的「会红读者」**（如实记一笔，⛔ 别照旧句子读它）：
    /// 撞平之后的名次已经由 `ReviewDigest.topMerchants` 比较器的**同币种退回原币金额**
    /// 那一级兜住（碑在那儿），于是这本账在两档上给出**同一个**答案 ——
    /// 把那道闸删掉，这条**也不会红**。
    /// ⇒ 那道闸今天的红读者是下面那条 `singleCurrencyLedgerStaysOnTheOriginalTierUnderRoundingSplit`
    /// （换一种分家方式：**逐笔取整**）。⛔ 闸别删 —— 撞平那一级兜的是「折算值相等」，
    /// 兜不住「折算值被逐笔取整拉开、原币序却相反」那一族。
    @Test("单币种账本：有表也留在原币档（折算取整会把 ¥9,000 与 ¥8,999 撞平）")
    func singleCurrencyLedgerStaysOnTheOriginalTier() throws {
        let m = try makeManager()
        try seedYenPairLedger(m)
        let now = local(2026, 8, 17)
        let context = LedgerQueryEngine.ConversionContext(target: "GBP", table: yenTable)
        let got = merchants(engine(m, conversion: context)
            .run(LedgerQuery(aggregate: .topMerchants, period: .allTime), now: now))

        #expect(got.map(\.merchant) == ["Lawson", "FamilyMart"])
        #expect(got.map(\.total) == [9000, 8999])
        // 无表档给的是同一份答案（这一档下两者本来就该逐字相同）。
        #expect(got == merchants(engine(m)
            .run(LedgerQuery(aggregate: .topMerchants, period: .allTime), now: now)))
    }

    /// 「¥9,000 Lawson + ¥8,999 FamilyMart」—— **单币种**那本账（上一条的 fixture，
    /// 下面两条同源判据的读者共用它）。
    ///
    /// ⚠️ 折到 GBP 后两家都是 **£30.00**（本机探针实测，1 GBP = 300 JPY）。
    /// 2026-08-25 之前，闸门只要误开一次，末级键（`"JPY|familymart" < "JPY|lawson"`）
    /// 就把 ¥8,999 顶到 ¥9,000 上面 —— 而结果卡印的是原币。
    /// **今天那半已经修好**（比较器同币种撞平退回原币金额），所以这副夹具现在的职责有二：
    /// ① 上面那条的「两档同一个答案」现状钉；② 下面那条**反证**里 Boots 一开闸之后
    /// 「¥9,000 仍在 ¥8,999 上面」的撞平名次断言 —— 那一句才是这次修复的读者。
    private func seedYenPairLedger(_ m: TransactionManager) throws {
        _ = try m.save(amount: 9000, currency: "JPY", merchant: "Lawson",
                       date: local(2026, 8, 3), category: "Dining", allowDuplicate: true)
        _ = try m.save(amount: 8999, currency: "JPY", merchant: "FamilyMart",
                       date: local(2026, 8, 4), category: "Dining", allowDuplicate: true)
    }

    /// 「¥5,996 一笔 + ¥1,000 六笔」—— **单币种**那本账的第二副夹具（2026-08-25 起）。
    ///
    /// ⚠️ 为什么要第二副：`seedYenPairLedger` 那副靠**撞平**分辨两档，而撞平那一级
    /// 今天已被比较器兜住 ⇒ 它在两档上给出同一个答案，不再证明那道闸有用。
    /// 这一副换成**逐笔取整**：折算走显示基准（`Σ round(每一笔 × 汇率)`），
    /// 1 GBP = 300 JPY 时 ¥1,000 → £3.33（每笔往下丢一点），六笔合 **£19.98**；
    /// 而一笔 ¥5,996 是 **£19.99**（本机纯函数探针实测）。
    /// ⇒ 原币 ¥6,000 > ¥5,996，折算值却是 £19.98 < £19.99 —— 两档**真的分家**，
    /// 且撞平那一级插不进手（两个折算值不相等）。
    private func seedRoundingSplitLedger(_ m: TransactionManager) throws {
        _ = try m.save(amount: 5996, currency: "JPY", merchant: "FamilyMart",
                       date: local(2026, 8, 3), category: "Dining", allowDuplicate: true)
        for day in 4...9 {
            _ = try m.save(amount: 1000, currency: "JPY", merchant: "Lawson",
                           date: local(2026, 8, day), category: "Dining", allowDuplicate: true)
        }
    }

    /// ⭐⭐ **那道币种数闸今天的「会红读者」**（2026-08-25，接替上面那条的角色）。
    ///
    /// 单币种账本一旦被推进折算档，这本账的名次**当场翻**：屏幕上印的是原币
    /// （¥6,000 / ¥5,996），而排序键会变成 £19.98 / £19.99 —— 大的印在小的下面，
    /// 正是那道闸存在的理由（宪章⑨）。
    /// ⛔ 自带反证：同一批桶硬走折算档时名次确实是反的（末尾那句），
    /// 「会翻」与「没翻」成对，才叫判据。
    @Test("⭐ 单币种账本：有表也留在原币档（逐笔取整让 ¥6,000 折出 £19.98、¥5,996 折出 £19.99）")
    func singleCurrencyLedgerStaysOnTheOriginalTierUnderRoundingSplit() throws {
        let m = try makeManager()
        try seedRoundingSplitLedger(m)
        let now = local(2026, 8, 17)
        let query = LedgerQuery(aggregate: .topMerchants, period: .allTime)
        let context = LedgerQueryEngine.ConversionContext(target: "GBP", table: yenTable)
        let got = merchants(engine(m, conversion: context).run(query, now: now))

        #expect(got.map(\.merchant) == ["Lawson", "FamilyMart"])
        #expect(got.map(\.total) == [6000, 5996])
        // 无表档给的是同一份答案（闸门确实没开）。
        #expect(got == merchants(engine(m).run(query, now: now)))
        // 反证：同一批行硬走折算档，名次当场翻过来 —— 这就是那道闸拦下的东西。
        #expect(ReviewDigest.topMerchants(rows: rows(m), limit: 5, resolvedTier: true,
                                          target: "GBP", table: yenTable).map(\.merchant)
                == ["FamilyMart", "Lawson"])
    }

    /// ⭐⭐ **闸门与入桶必须同源**（2026-08-25 修，`singleCurrencyLedgerStaysOnTheOriginalTier`
    /// 的同胞）：那道闸 2026-08-24 落地时数的是 `groupedTotals` —— **全部**计入合计的行，
    /// 不筛正负、不筛商户；而真正被排序截断的只有正支出且商户归一化后非空的那一半。
    /// 两个行集是严格包含，于是闸只会**多开**：一笔既不进桶、也不改任何一行原币金额的
    /// **外币退款**，就足以把整张单币种榜推进折算档。
    ///
    /// ⛔ 只断言名次不够，所以这条自带**反证**：同一形状把那笔 −£5 换成 +£40 的真支出，
    /// 榜必须翻过来（Boots 居首）—— 「会触发」与「不会触发」成对，才叫判据。
    ///
    /// ⚠️ **2026-08-25 起前半段不再靠「名次翻不翻」分辨两档**（如实记一笔）：撞平那一级
    /// 已被 `ReviewDigest.topMerchants` 的比较器兜住（同币种退回原币金额），于是闸门就算
    /// 误开一次，前半段那两句断言也照样绿 —— 「闸门数错行集」那一半的红读者搬到了
    /// `singleCurrencyLedgerStaysOnTheOriginalTierUnderRoundingSplit`。
    /// 这里留下的是「退款一分钱都不进这张榜」的现状钉 + 下面那段反证（那段现在**同时**
    /// 是撞平那一级的读者：闸真开了之后，¥9,000 必须仍在 ¥8,999 上面）。
    @Test("⭐ 闸门同源：单币种支出 + 一笔外币退款仍留在原币档（退款一分钱都不进这张榜）")
    func foreignRefundKeepsSingleCurrencyBoardOnTheOriginalTier() throws {
        let m = try makeManager()
        try seedYenPairLedger(m)
        _ = try m.save(amount: -5, currency: "GBP", merchant: "Boots",
                       date: local(2026, 8, 5), category: "Dining", allowDuplicate: true)
        let now = local(2026, 8, 17)
        let query = LedgerQuery(aggregate: .topMerchants, period: .allTime)
        let context = LedgerQueryEngine.ConversionContext(target: "GBP", table: yenTable)
        let got = merchants(engine(m, conversion: context).run(query, now: now))

        #expect(got.map(\.merchant) == ["Lawson", "FamilyMart"])
        #expect(got.map(\.total) == [9000, 8999])
        // 退款行进的是 `groupedTotals` 那一侧，不是这张榜 —— 无表档答案逐字相同。
        #expect(got == merchants(engine(m).run(query, now: now)))

        // 反证：同一形状、只把那笔外币行改成**正支出**，闸门就该开。
        let m2 = try makeManager()
        try seedYenPairLedger(m2)
        _ = try m2.save(amount: 40, currency: "GBP", merchant: "Boots",
                        date: local(2026, 8, 5), category: "Dining", allowDuplicate: true)
        let opened = merchants(engine(m2, conversion: context).run(query, now: now))
        #expect(opened.first?.merchant == "Boots")
        #expect(opened.first?.currency == "GBP" && opened.first?.total == 40)
        // ⭐ **第 2、3 名今天钉死**（2026-08-25 修，此前这里写着「刻意不断言」）：
        //    真多币种榜里 ¥9,000 与 ¥8,999 折算后仍然撞平（都是 £30.00），
        //    而这张卡逐行印的是**原币** —— 撞平后的名次由比较器那一级退回原币金额定，
        //    所以大的必须在上面。修前第一句会红成 `["Boots", "FamilyMart", "Lawson"]`、
        //    第二句会红成 `[40, 8999, 9000]`；第三句（币种列）两种顺序下同形，不红 ——
        //    它在这里是「两行 JPY 真的是同一支币」的前提钉，不是回归读者。
        #expect(opened.map(\.merchant) == ["Boots", "Lawson", "FamilyMart"])
        #expect(opened.map(\.total) == [40, 9000, 8999])
        #expect(opened.map(\.currency) == ["GBP", "JPY", "JPY"])
    }

    /// ⭐ 同一条闸的第二种可达输入：**商户归一化后为空的行**（空串 / 纯符号）。
    /// `TransactionManager.merchantBuckets` 把它整行挡在桶外（`normalizeMerchant` 归空），
    /// 而它的币种码照样能进 `groupedTotals` —— 与上一条是同一个缺口的两张脸。
    /// ⚠️ 空商户是一等可达状态（`LogWalletTransactionIntent` 明写「trim 后允许空串」，
    /// 列表/详情/回执都有「未知商户」兜底），⛔ 别当成构造出来的输入。
    /// ⚠️ 与上一条同一笔账：2026-08-25 之后它测的是「那一行一个桶都没有」（`count == 2`），
    /// **不再**是闸门误开的红读者 —— 撞平那一级已被比较器兜住（理由写在上一条）。
    @Test("⭐ 闸门同源：单币种支出 + 一笔空商户的外币行仍留在原币档（那一行根本不进桶）")
    func emptyMerchantRowKeepsSingleCurrencyBoardOnTheOriginalTier() throws {
        let m = try makeManager()
        try seedYenPairLedger(m)
        _ = try m.save(amount: 50, currency: "GBP", merchant: "",
                       date: local(2026, 8, 5), category: "Dining", allowDuplicate: true)
        let now = local(2026, 8, 17)
        let query = LedgerQuery(aggregate: .topMerchants, period: .allTime)
        let context = LedgerQueryEngine.ConversionContext(target: "GBP", table: yenTable)
        let got = merchants(engine(m, conversion: context).run(query, now: now))

        #expect(got.map(\.merchant) == ["Lawson", "FamilyMart"])
        #expect(got.map(\.total) == [9000, 8999])
        // 那一行不在榜上（不是「排在后面」，是**一个桶都没有**）。
        #expect(got.count == 2)
        #expect(got == merchants(engine(m).run(query, now: now)))
    }

    /// ⭐ **折算上下文只喂商户榜那一支**：别的聚合拿到它必须逐位不变
    ///（`LedgerQueryAnswer` 里没有任何折算字段，⛔ 折算值不许漏进任何一个上屏的数）。
    @Test("折算上下文零泄漏：合计 / 分类桶两档带不带表都给出同一个答案")
    func conversionContextNeverLeaksIntoOtherAggregates() throws {
        let m = try makeManager()
        try seedYenLedger(m)
        let now = local(2026, 8, 17)
        let context = LedgerQueryEngine.ConversionContext(target: "GBP", table: yenTable)
        let plain = engine(m)
        let carrying = engine(m, conversion: context)

        for aggregate in [LedgerQueryAggregate.total, .byCategory, .count, .lastOccurrence] {
            let query = LedgerQuery(aggregate: aggregate, period: .allTime)
            #expect(plain.run(query, now: now) == carrying.run(query, now: now),
                    "\(aggregate) 的答案被折算上下文改动了")
        }
        // 合计仍是**原币分列**（⛔ 永不跨币种求和）：JPY 43 000（= 5 家店之和）与 GBP 300。
        guard case .answer(let answer) = carrying.run(LedgerQuery(aggregate: .total,
                                                                   period: .allTime), now: now),
              case .totals(let values) = answer.content else {
            Issue.record("合计应当给出 .totals"); return
        }
        #expect(TransactionManager.asTotals(values).map(\.currency) == ["JPY", "GBP"])
        #expect(values.first { $0.currency == "JPY" }?.total == 43000)
        #expect(values.first { $0.currency == "GBP" }?.total == 300)
    }

    /// ⭐ **`.byCategory` 两档逐位对拍 `ReviewDigest.categoryNetTotals`**（2026-08-25）。
    ///
    /// 与上一条不是同一句话：上一条钉「带不带表答案相同」，这条钉「答案**就是**
    /// `ReviewDigest` 那一份、一个字没动」—— 两条一起才说清「分类榜刻意留在原币档」。
    ///
    /// ⚠️⚠️ **为什么分类榜不跟商户榜走折算档**（2026-08-25 裁定，⛔ 别照商户榜顺手改）：
    /// · 商户榜只印 5 行，折算档要防的是「真第一名被原币面额整个挤出榜」（§7-80）；
    /// · 分类榜把上屏的每个桶的**原币金额整列印出来**（`SmartSettingsView.amountRow`），
    ///   按一个**不上屏**的折算值排序，就是让用户看着一列自己会读的数字却排不出那个顺序
    ///   —— §7-77 立案要修的正是「排序键与屏幕上那个数不同源」；
    /// · `categoryNetTotals` 含**净额 ≤ 0 的桶**（结果卡照印），折算档那套排序键是给
    ///   正桶设计的（`topCategories` 先 `filter { total > 0 }`），换过去等于连带改掉
    ///   退款桶的名次语义 —— 而那份桶是概览卡退款胶囊与 Top3 共用的那一份（退款胶囊 2026-09-03 已删；
    ///   今天共用它的是回顾页的 Top3 与 `refundTotals`）。
    /// ⇒ 代价如实记在屏幕上：榜尾那句从「只列了前 8 项。」换成了「还有 N 项没列出来。」
    ///   （计数式不做排名断言，撤回的是它今天做不到的那个「top」承诺，§7-52 同族）。
    ///   ⚠️ 量词那一版一度写成「还有 N 类」，同日收敛轮三遍订正回单位中性的「项」——
    ///   这个数数的是桶不是分类（碑在 `TransactionListView.hiddenCountEN`）。
    @Test("按分类：两档都逐位等于 ReviewDigest.categoryNetTotals（⛔ 这一支不进折算档）")
    func byCategoryMatchesReviewDigestOnBothTiers() throws {
        let m = try makeManager()
        try seedYenLedger(m)
        let now = local(2026, 8, 17)
        let query = LedgerQuery(aggregate: .byCategory, period: .allTime)
        let context = LedgerQueryEngine.ConversionContext(target: "GBP", table: yenTable)
        let bucketRows = m.rangeTransactions(from: .distantPast, to: .distantFuture)
            .map { (category: $0.category, currency: $0.currencyCode, amount: $0.amount,
                    entryKind: $0.entryKind) }
        let reference = ReviewDigest.categoryNetTotals(rows: bucketRows)

        for e in [engine(m), engine(m, conversion: context)] {
            guard case .answer(let answer) = e.run(query, now: now),
                  case .categories(let got) = answer.content else {
                Issue.record("按分类应当给出 .categories"); return
            }
            #expect(got == reference)
        }
        // seedYenLedger 全是 Dining ⇒ 只有两个桶（JPY 与 GBP），原币面额下 JPY 在前。
        // ⚠️ 这一行不是「折算后名次不变」的断言 —— 它钉的是**这一支根本不折算**：
        //    哪天有人给 `.byCategory` 注了表，`got == reference` 与这一行会一起红。
        #expect(reference.map(\.currency) == ["JPY", "GBP"])
    }
}

// MARK: - ⑩ 榜尾的截断信号（§7-52 的结果卡那一半，2026-08-25）
//
// ⭐ 要挡的那件事：榜被截断后屏幕上**零信号** —— 商户榜印 5 行、分类榜印 8 行，
//   而库里可能有二十个桶，用户读到的是「我这段时间就在这 5 家店花过钱」。
//   概览卡那一半已经落地（`TransactionListView.truncateBuckets` + 行尾 `+N`，
//   版式裁定写在 `moreBucketsChip` 上），结果卡这一半是它的同族。
//   （2026-10-19 注：概览卡那一半 —— 行尾 `+N` 连同 `moreBucketsChip` 上的版式裁定 —— 2026-09-03 随整条胶囊带删了；
//    `truncateBuckets` 留作工具函数，今天唯一的生产消费点就是结果卡分类榜。）
//
// ⚠️ 两条路的 `hidden` 由**不同的人**给，理由不同，所以两条守恒律都得钉：
// · **商户榜 —— 引擎给**：榜在 `merchantRanking` 里就截过了，视图手上的 `count` 恒 ≤ 5，
//   减不出被截掉的桶数（这正是它零信号至今的原因）。
// · **分类榜 —— 展示侧给**：引擎交的是**全量**（`LedgerQueryAnswer.Content.categories`
//   的碑），行数上限 8 是版式决定的；判据转调 `TransactionListView.truncateBuckets`，
//   全 App 只许有一份截断口径。
//
// ⚠️ 与概览卡那一组（`OverviewChipTruncationTests`）**有一处刻意不同**：那边的全量来自
//   `topCategories`（先 `filter { total > 0 }`，退款桶当年由尾部那枚退款胶囊单独说 —— 那枚胶囊 2026-09-03 已删），
//   这边的全量来自 `categoryNetTotals`（**含净额 ≤ 0 的桶**，结果卡照印）——
//   于是净退款分类在这里是**会被数进 `hidden`** 的。两边各自自洽，⛔ 别照抄断言。

@MainActor
struct LedgerQueryTruncationSignalTests {

    /// 与 ⑨ 组那张逐字同款（base EUR ⇒ **1 GBP = 300 JPY**）—— 折算档下的守恒律也要钉。
    private var yenTable: ExchangeRateTable {
        ExchangeRateTable.sanitized(base: "EUR", day: "2026-08-24", quoteDate: nil,
                                    rawRates: ["EUR": 1.0, "GBP": 0.5, "JPY": 150])
    }

    private func engine(_ m: TransactionManager,
                        conversion: LedgerQueryEngine.ConversionContext? = nil) -> LedgerQueryEngine {
        LedgerQueryEngine(manager: m, calendar: .current, startDay: MonthPeriod.current,
                          conversion: conversion)
    }

    private func ranking(_ outcome: LedgerQueryOutcome)
        -> (shown: [ReviewDigest.MerchantBucket], hidden: Int) {
        guard case .answer(let answer) = outcome,
              case .merchants(let buckets, let hidden) = answer.content else { return ([], 0) }
        return (buckets, hidden)
    }

    private func categoryBuckets(_ outcome: LedgerQueryOutcome) -> [ReviewDigest.CategoryBucket] {
        guard case .answer(let answer) = outcome,
              case .categories(let buckets) = answer.content else { return [] }
        return buckets
    }

    private func rows(_ m: TransactionManager) -> [ReviewRow] {
        m.rangeTransactions(from: .distantPast, to: .distantFuture)
            .map { ReviewRow(amount: $0.amount, currencyCode: $0.currencyCode,
                             merchant: $0.merchant, category: $0.category,
                             date: $0.date, createdAt: $0.createdAt,
                             entryKind: $0.entryKind, splitTag: nil) }
    }

    /// **7 家店**（引擎那一刀正好是 5 ⇒ 必截 2 家），且**跨两个币种** ——
    /// 折算档那道闸真的会开，于是同一条守恒律在两档上各跑一遍。
    /// ⚠️ 店名互不为词边界前缀（`merchantBuckets` 会把 `Amazon` 与 `amazon.co.uk` 并成一桶）。
    private func seedSevenMerchants(_ m: TransactionManager) throws {
        func add(_ amount: Double, _ currency: String, _ merchant: String, _ day: Int) throws {
            _ = try m.save(amount: amount, currency: currency, merchant: merchant,
                           date: local(2026, 8, day), category: "Dining", allowDuplicate: true)
        }
        try add(300, "GBP", "Tesco", 3)          // 折算档的真第一名（£300.00）
        try add(9000, "JPY", "Lawson", 4)        // ≈ £30.00
        try add(8800, "JPY", "FamilyMart", 5)
        try add(8600, "JPY", "Sukiya", 6)
        try add(8400, "JPY", "Matsuya", 7)
        try add(8200, "JPY", "Yoshinoya", 8)
        try add(8000, "JPY", "Aeon", 9)
    }

    // MARK: ① 商户榜：引擎给的那个数

    /// ⭐ **守恒律**：屏幕上印了几行 + 说还有几项 ≡ 库里真有几个桶。
    /// 两档都跑 —— 折算档换的是名次，不是桶数；哪天有人把闸门或截断改成
    /// 「先截前 5 再折算」，`hidden` 会立刻对不上全量桶数。
    @Test("⭐ 商户榜守恒律：上屏行数 + hidden ≡ 全量桶数（原币档 / 折算档都成立）")
    func merchantBoardConservesEveryBucket() throws {
        let m = try makeManager()
        try seedSevenMerchants(m)
        let now = local(2026, 8, 17)
        let query = LedgerQuery(aggregate: .topMerchants, period: .allTime)
        let context = LedgerQueryEngine.ConversionContext(target: "GBP", table: yenTable)
        let all = ReviewDigest.topMerchants(rows: rows(m), limit: .max)
        #expect(all.count == 7)

        let stacked = ranking(engine(m).run(query, now: now))
        let converted = ranking(engine(m, conversion: context).run(query, now: now))
        for cut in [stacked, converted] {
            #expect(cut.shown.count == 5)
            #expect(cut.shown.count + cut.hidden == all.count,
                    "「印了几行 + 还有几项」对不上库里的 \(all.count) 个桶")
            #expect(cut.hidden == 2)
        }
        // 两档确实是两个名次（= 折算档那道闸真的开了，这条守恒律不是在同一档上跑了两遍）。
        #expect(stacked.shown.first?.merchant == "Lawson")
        #expect(converted.shown.first?.merchant == "Tesco")
    }

    /// 没截断那一档：屏幕上一个像素都不该多出来（同概览卡那条的措辞）。
    @Test("桶数不到 5：hidden == 0（榜尾那句话整条不出现）")
    func noTruncationMeansNoSignal() throws {
        let m = try makeManager()
        _ = try m.save(amount: 40, currency: "GBP", merchant: "Tesco",
                       date: local(2026, 8, 3), category: "Dining", allowDuplicate: true)
        _ = try m.save(amount: 12, currency: "GBP", merchant: "Boots",
                       date: local(2026, 8, 4), category: "Dining", allowDuplicate: true)
        let cut = ranking(engine(m).run(LedgerQuery(aggregate: .topMerchants, period: .allTime),
                                        now: local(2026, 8, 17)))
        #expect(cut.shown.count == 2)
        #expect(cut.hidden == 0)
    }

    /// ⚠️ 整段只有退款时榜是空的 —— 那一档卡上只印空态那一句，⛔ 不该再多一句「还有 0 项」。
    ///
    /// ⚠️⚠️ **这里以前写着「那一档卡上说的是『这段时间只有退款，没有花出去的钱。』」——
    /// 那句注释本身就是一条错误推断的书面版**（2026-08-25 收敛轮四遍订正）：退款只是
    /// 清空这一榜的**四种**行形态之一（另见下面两条读者），而视图侧的判据只有「榜为空」，
    /// 推不出「只有退款」。结果卡那一句已改成不做因果断言的「这段时间没有可上榜的商户。」。
    @Test("整段只有退款：榜为空且 hidden == 0（空态那句话是另一句）")
    func refundOnlyStretchHasNoHiddenCount() throws {
        let m = try makeManager()
        _ = try m.save(amount: -40, currency: "GBP", merchant: "Tesco",
                       date: local(2026, 8, 3), category: "Dining", allowDuplicate: true)
        let cut = ranking(engine(m).run(LedgerQuery(aggregate: .topMerchants, period: .allTime),
                                        now: local(2026, 8, 17)))
        #expect(cut.shown.isEmpty)
        #expect(cut.hidden == 0)
    }

    /// ⭐ **空商户榜 ≠ 只有退款**（其一：不计入支出的档位）。
    ///
    /// 一笔储值卡充值：金额是**正**的、退款一笔都没有，可 `countsTowardSpending == false`
    /// 于是它进不了商户桶；而空态门在上一层用的是 `answer.isEmpty`（= `matchedCount == 0`，
    /// 而 `matchingRows` 那一趟**刻意不筛**档位）⇒ `isEmpty == false` + 榜为空**同时成立**，
    /// 结果卡照样走进空态那一支。旧文案在这里是**整句假话**。
    /// ⚠️ `savingsDeposit` 同理
    /// （`LedgerEntryKind.countsTowardSpending` 里 false 的一共 **2** 档），这里钉最容易撞上的那一档。
    /// ⚠️ 这句话被用户**分两批**砍短，⛔ 别照旧句子读：原来写的是
    /// 「`loanOut` / `loanRepay` / `savingsDeposit` / `reimbursable` **四档**同理（…false 的一共 **5** 档）」，
    /// 随后收成「`savingsDeposit` / `reimbursable` 两档（…一共 3 档）」——
    /// **2026-09-09** 借贷那两档、**2026-09-12** 报销那一档先后改判为计入
    /// （碑在 `LedgerEntryKind` 文件头），拿它们都造不出这一屏了。
    /// 测试本体喂的是 `topUp`，⛔ 不用动。
    @Test("零退款也能清空商户榜：一笔充值 —— isEmpty 为假、榜却是空的")
    func nonSpendingKindEmptiesTheBoardWithoutAnyRefund() throws {
        let m = try makeManager()
        _ = try m.save(amount: 100, currency: "GBP", merchant: "Starbucks",
                       date: local(2026, 8, 3), category: "Dining", allowDuplicate: true,
                       entryKind: LedgerEntryKind.topUp.rawValue)
        let outcome = engine(m).run(LedgerQuery(aggregate: .topMerchants, period: .allTime),
                                    now: local(2026, 8, 17))
        guard case .answer(let answer) = outcome else {
            Issue.record("引擎拒了这次查询，这条读者就没在测它要测的东西")
            return
        }
        #expect(answer.isEmpty == false, "空态门在上一层：这一笔被数进了 matchedCount")
        #expect(ranking(outcome).shown.isEmpty, "不计入支出的档位不该进商户桶")
    }

    /// ⭐ **空商户榜 ≠ 只有退款**（其二：商户名归一化后为空）。
    ///
    /// 一笔普通消费、金额为正、钱**真的花出去了**，只是商户名 `"???"` 被
    /// `TransactionManager.normalizeMerchant` 归成空串，`merchantBuckets` 整条丢掉 ⇒ 榜是空的。
    /// ⚠️ 这一档是旧文案最难看的一种：「只有退款」和「没有花出去的钱」**两个分句都是假的**。
    /// ⚠️ `save` 对商户只 trim、**不拒空**，手动表单的 `canSave` 也只要求 trim 后非空
    /// ⇒ `"???"` / `"123"` / `"#472"` 这类写法在出货路径上真能落库（本机纯函数探针实测归空）。
    @Test("钱真花了也能清空商户榜：商户名归一化后为空 —— isEmpty 为假、榜却是空的")
    func merchantThatNormalisesToNothingEmptiesTheBoard() throws {
        let m = try makeManager()
        _ = try m.save(amount: 20, currency: "GBP", merchant: "???",
                       date: local(2026, 8, 4), category: "Dining", allowDuplicate: true)
        let outcome = engine(m).run(LedgerQuery(aggregate: .topMerchants, period: .allTime),
                                    now: local(2026, 8, 17))
        guard case .answer(let answer) = outcome else {
            Issue.record("引擎拒了这次查询，这条读者就没在测它要测的东西")
            return
        }
        #expect(TransactionManager.normalizeMerchant("???").isEmpty, "归一化没把它清成空串，这条读者的前提就没了")
        #expect(answer.isEmpty == false, "这一笔是真支出，它必须被数进 matchedCount")
        #expect(ranking(outcome).shown.isEmpty, "归一化后为空的商户不该进桶")
    }

    // MARK: ② 分类榜：引擎交全量，展示侧切一刀

    /// ⭐ 分类榜这一半的守恒律。**前提是引擎交的必须是全量** ——
    /// 喂一份已经截过的进 `truncateBuckets`，`hidden` 恒为 0（那块碑自己写着），
    /// 于是「引擎没截」这件事就是这条信号能不能成立的地基，这里连它一起钉。
    ///
    /// 语料 = 8 个 JPY 分类各 ¥9,000 + 1 个 GBP 分类 £300（9 个桶，结果卡 `rowCap` 是 8）。
    /// ⚠️ 被切掉的恰好是 GBP 那个桶：按原币面额它最小，而按 1 GBP = 300 JPY 折算，
    ///    ¥9,000 是 **£30.00**、£300 是它的 **10 倍**（本机探针实测）——
    ///    这正是「换成计数式、别再说『前 8 项』」那句裁定要撤回的排名断言。
    @Test("⭐ 分类榜守恒律：引擎交全量（9 个桶），展示侧 8 行 + 还有 1 项")
    func categoryBoardHandsOverTheFullListSoTheViewCanCount() throws {
        let m = try makeManager()
        for i in 1...8 {
            _ = try m.save(amount: 9000, currency: "JPY", merchant: "店\(i)",
                           date: local(2026, 8, i), category: "类\(i)", allowDuplicate: true)
        }
        _ = try m.save(amount: 300, currency: "GBP", merchant: "Tesco",
                       date: local(2026, 8, 9), category: "房租", allowDuplicate: true)
        let context = LedgerQueryEngine.ConversionContext(target: "GBP", table: yenTable)
        let got = categoryBuckets(engine(m, conversion: context)
            .run(LedgerQuery(aggregate: .byCategory, period: .allTime), now: local(2026, 8, 17)))

        #expect(got.count == 9, "引擎把分类榜截过了 —— 展示侧就再也数不出还有几项")
        #expect(got.last?.currency == "GBP" && got.last?.category == "房租")
    }

    /// ⚠️ 与概览卡那一组刻意不同的那一格：结果卡的分类榜**含净额 ≤ 0 的桶**
    ///（`categoryNetTotals` 的契约），所以退款分类在这里是**会上屏、也会被数进 hidden** 的。
    /// ⛔ 别照 `OverviewChipTruncationTests.refundBucketsAreNotCountedAsHidden` 抄断言。
    @Test("净退款分类照样是一个桶：它进榜、也进「还有 N 项」这个数")
    func refundBucketsAreRealBucketsOnTheResultCard() throws {
        let m = try makeManager()
        for i in 1...8 {
            _ = try m.save(amount: 9000, currency: "JPY", merchant: "店\(i)",
                           date: local(2026, 8, i), category: "类\(i)", allowDuplicate: true)
        }
        _ = try m.save(amount: -50, currency: "JPY", merchant: "退款店",
                       date: local(2026, 8, 9), category: "净退款类", allowDuplicate: true)
        let got = categoryBuckets(engine(m)
            .run(LedgerQuery(aggregate: .byCategory, period: .allTime), now: local(2026, 8, 17)))

        #expect(got.count == 9)
        #expect(got.last?.category == "净退款类" && got.last?.total == -50)
    }

    // MARK: ③ 榜尾那句话的英文单复数

}


@Suite("近半年代码时段不扩展模型枚举")
struct LedgerHalfYearPeriodTests {
    @Test("六语近半年先验保持六个月", arguments: ["近半年花了多少", "spending in the last six months", "dépenses des six derniers mois", "Ausgaben der letzten sechs Monate", "gastos de los últimos seis meses", "despesas dos últimos seis meses"])
    func sixLanguagesShareSixMonthWindow(_ text: String) {
        #expect(LedgerQueryRules.periodPrior(text) == .last6Months)
        #expect(!LedgerQueryPeriod.modelVocabulary.contains(.last6Months))
    }
    @Test("六个月窗口及前段窗口按自然月连续，独立于账期起始日")
    func halfYearRangeAndComparisonAreContiguous() {
        let now = london(2026, 8, 17)
        let current = LedgerPeriodResolver.range(.last6Months, now: now, calendar: londonCalendar, startDay: 28)
        #expect(current == LedgerDateRange(start: london(2026, 3, 1, 0), end: london(2026, 9, 1, 0)))
        let previous = LedgerPeriodResolver.previousRange(.last6Months, now: now, calendar: londonCalendar, startDay: 28)
        #expect(previous == LedgerDateRange(start: london(2025, 9, 1, 0), end: london(2026, 3, 1, 0)))
    }
}
