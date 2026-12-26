//
//  StickerEngine+Shoebox.swift
//  finance · v7 引擎（P1-E6：鞋盒 · 报税）
//
//  贴了「税」的小票丢进鞋盒（65 屏），按**英国税年**分：4 月 6 日起到次年 4 月 5 日（UI-SPEC §3.16），
//  `taxYear` 返回起始那一年（2026-04-06 … 2027-04-05 → 2026），标签「2026 / 27」（词典 "# / # 税年" → "# / # tax year"）。
//  ⚠️ 1.0 的 `LedgerExport.taxYear(of:)` 是**自然年**（它的碑写着「⛔ 不写死英国口径」）；v7 的鞋盒按稿图 / 简报走英国税年，
//     两条判据各管各的：1.0 那条只剩 `LedgerExport.writeTaxCSVFile` 一个读者（v7 不调它）。
//
//  口径：
//  · 鞋盒里的小票 = `isTax`（`taxTag == "tax"`）且小票日期落在那个税年里；报销过的（`isClaim`）也在（65 屏「报销过的也在，导出时单列一栏」）。
//  · 每张的「报税备注」是 `Transaction.taxNote`（64 屏 REASON、65 屏每行小字；R3 起是单独的一格，不再借小票备注 `note`）。
//  · 页头合计**按币种分开**（永不跨币种求和，契约 §6）；按店小计在每个币种里按金额降序（65 屏「吃饭 £612 · 出行 £488 · 买买 £420 · 订阅 £322」）。
//  · 「还有 N 个月」= 现在到这个税年结束还差几个整月（夹具 11.24 → 4 个月，65 屏）。
//

import Foundation
import SwiftData

extension StickerEngine {

    // MARK: - 税年（契约）

    /// 英国税年：4 月 6 日起算，返回起始那一年（本地日历）。
    static func taxYear(of d: Date) -> Int {
        let c = StreetClock.calendar.dateComponents([.year, .month, .day], from: d)
        let year = c.year ?? 0
        let month = c.month ?? 1, day = c.day ?? 1
        return (month > 4 || (month == 4 && day >= 6)) ? year : year - 1
    }

    /// 这个税年的区间：[year-04-06 00:00, (year+1)-04-06 00:00)。
    static func taxYearRange(_ year: Int) -> Range<Date> {
        let start = startOfTaxYear(year)
        let end = startOfTaxYear(year + 1)
        return start..<max(end, start)
    }

    /// 「2026 / 27」。
    static func taxYearLabel(_ year: Int) -> String {
        String(format: "%d / %02d", year, (year + 1) % 100)
    }

    /// 现在是哪个税年。
    static func currentTaxYear(now: Date = StreetClock.now()) -> Int {
        taxYear(of: now)
    }

    // MARK: - 鞋盒（契约）

    /// 这个税年鞋盒里的小票，**新的在上**（65 屏「23 张 · 新的在上」）。
    static func shoebox(taxYear year: Int, context: ModelContext) -> [Transaction] {
        let range = taxYearRange(year)
        return shoebox(from: range.lowerBound, to: range.upperBound, context: context)
    }

    /// 自己选日期（66 屏「范围 · 自己选日期」）：[from, to) 里贴了税的小票，新的在上。
    static func shoebox(from start: Date, to end: Date, context: ModelContext) -> [Transaction] {
        let tag: String? = Transaction.taxRelevantTag
        let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.taxTag == tag })
        let rows = (try? context.fetch(descriptor)) ?? []
        return rows.filter { $0.date >= start && $0.date < end }
            .sorted { RouteEngine.chronological($1, $0) }
    }

    /// 64 屏「TAX YEAR 2025 / 26 · 4.6 起 · 这是第 23 张」：这张小票在它那个税年的鞋盒里按时间排第几张
    /// （还没贴税的也按「贴上之后」算，弹层里贴之前就能印）。
    static func shoeboxPosition(of tx: Transaction, context: ModelContext) -> (taxYear: Int, position: Int) {
        let year = taxYear(of: tx.date)
        let ordered = (shoebox(taxYear: year, context: context).filter { $0.id != tx.id } + [tx])
            .sorted(by: RouteEngine.chronological)
        let index = ordered.firstIndex { $0.id == tx.id } ?? (ordered.count - 1)
        return (year, index + 1)
    }

    /// 有税小票的税年，降序（契约）。
    static func taxYears(context: ModelContext) -> [Int] {
        let tag: String? = Transaction.taxRelevantTag
        let rows = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.taxTag == tag }))) ?? []
        return Set(rows.map { taxYear(of: $0.date) }).sorted(by: >)
    }

    // MARK: - 65 屏黑块

    /// 一家店在鞋盒里的小计（一个币种里）。
    struct ShopSubtotal: Equatable, Sendable {
        /// `Transaction.category`（默认店是规范名；显示走 `ShopNaming.displayName(canonical:)`）。
        var shop: String
        var currency: String
        var total: Double
        var count: Int
    }

    /// 65 屏黑块要的数。
    struct ShoeboxSummary: Equatable, Sendable {
        var taxYear: Int
        var count: Int
        /// 按币种的合计，主币种在前、其余按币种码。⛔ 不相加。
        var totals: [CurrencyTotal]
        /// 按店小计：币种顺序同 `totals`，每个币种里按金额降序（同额按店名）。
        var shops: [ShopSubtotal]
        /// 报销过的几张（导出时单列）。
        var claimedCount: Int
        /// 线上的几张（65 屏「只看 · 线上」）。
        var onlineCount: Int
        /// 离这个税年结束还有几个整月（过了 = 0）。
        var monthsLeft: Int
        /// 上一个税年的合计（「上税年 £3,960」），没有 = 空。
        var previousTotals: [CurrencyTotal]
    }

    static func shoeboxSummary(taxYear year: Int, context: ModelContext,
                               now: Date = StreetClock.now()) -> ShoeboxSummary {
        let rows = shoebox(taxYear: year, context: context)
        let previous = shoebox(taxYear: year - 1, context: context)
        let end = taxYearRange(year).upperBound
        var monthsLeft = 0
        if now < end {
            monthsLeft = max(0, StreetClock.calendar.dateComponents([.month], from: now, to: end).month ?? 0)
        }
        return ShoeboxSummary(taxYear: year, count: rows.count, totals: totals(rows),
                              shops: shopSubtotals(rows),
                              claimedCount: rows.filter(\.isClaim).count,
                              onlineCount: rows.filter(\.isOnline).count,
                              monthsLeft: monthsLeft, previousTotals: totals(previous))
    }

    /// 按币种合计（最小单位上求和，主币种在前）。
    static func totals(_ rows: [Transaction]) -> [CurrencyTotal] {
        var grouped: [String: [Double]] = [:]
        for row in rows { grouped[code(row.currencyCode), default: []].append(row.amount) }
        return orderedCurrencies(Array(grouped.keys)).map { c in
            CurrencyTotal(currency: c, total: MoneyRounding.displaySum(grouped[c] ?? [], times: 1, to: c))
        }
    }

    /// 按店小计（每个币种里金额降序）。
    static func shopSubtotals(_ rows: [Transaction]) -> [ShopSubtotal] {
        var grouped: [String: [String: [Double]]] = [:]
        for row in rows { grouped[code(row.currencyCode), default: [:]][row.category, default: []].append(row.amount) }
        var out: [ShopSubtotal] = []
        for c in orderedCurrencies(Array(grouped.keys)) {
            let shops = (grouped[c] ?? [:]).map { shop, amounts in
                ShopSubtotal(shop: shop, currency: c,
                             total: MoneyRounding.displaySum(amounts, times: 1, to: c), count: amounts.count)
            }
            out += shops.sorted { $0.total != $1.total ? $0.total > $1.total : $0.shop < $1.shop }
        }
        return out
    }

    // MARK: - 内部

    /// 某年 4 月 6 日 00:00（本地）。
    private static func startOfTaxYear(_ year: Int) -> Date {
        var comps = DateComponents()
        comps.year = year; comps.month = 4; comps.day = 6
        return StreetClock.calendar.date(from: comps).map { StreetClock.startOfDay($0) } ?? .distantPast
    }

    static func code(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// 主币种在前，其余按币种码。
    static func orderedCurrencies(_ codes: [String]) -> [String] {
        let home = StreetSettings.homeCurrency
        return codes.sorted { a, b in
            if (a == home) != (b == home) { return a == home }
            return a < b
        }
    }
}
