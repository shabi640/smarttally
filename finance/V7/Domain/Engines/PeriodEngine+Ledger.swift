//
//  PeriodEngine+Ledger.swift
//  finance · v7 引擎 E1
//
//  E1 四个引擎共用的小工具：按日期取小票、按币种求和、电力口径的花销、找当期电力计划、写日期与金额。
//  口径只在这里写一次（收摊、月结单、62 屏的「本期剩」都读这里）。
//
//  · 「花掉」= `Transaction.countsTowardSpending`（v7：只有普通小票 / 退款，钱庄的行一律不算 —— 契约 §1.2）。
//  · 电力口径（与 E2 `PowerEngine` 同一条规范，UI-SPEC §3.4「电力 = 月预算减掉固定账单」）：
//    主币种 + 算进花掉 + **不含固定账单打出来的小票**（`source == "bill"`）；退款（负数）抵回。
//  · 求和一律 `MoneyRounding.displaySum`（全 App 唯一的金额聚合口径，先逐笔取整再相加）；⛔ 不跨币种相加。
//

import Foundation
import SwiftData

extension PeriodEngine {

    // MARK: - 小票

    /// `date ∈ [from, to)` 的全部小票（任何档位），按时间升序。
    static func allReceipts(from: Date, to: Date, context: ModelContext) -> [Transaction] {
        guard from < to else { return [] }
        let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.date >= from && $0.date < to },
                                                      sortBy: [SortDescriptor(\.date)])
        return (try? context.fetch(descriptor)) ?? []
    }

    /// 同上，只要算进「花掉」的（`countsTowardSpending`）；`currency` 给了就只要这个币种。
    static func spendingReceipts(from: Date, to: Date, currency: String? = nil,
                                 context: ModelContext) -> [Transaction] {
        allReceipts(from: from, to: to, context: context).filter {
            $0.countsTowardSpending && (currency == nil || $0.currencyCode == currency)
        }
    }

    /// 按币种分别求和（`displaySum`）。顺序：`first` 那个币种在前，其余按币种码。
    static func totalsByCurrency(_ rows: [Transaction], first: String? = nil) -> [CurrencyTotal] {
        let grouped = Dictionary(grouping: rows, by: \.currencyCode)
        let codes = grouped.keys.sorted { a, b in
            if a == first { return b != first }
            if b == first { return false }
            return a < b
        }
        return codes.map { code in
            CurrencyTotal(currency: code,
                          total: MoneyRounding.displaySum(grouped[code]?.map(\.amount) ?? [], times: 1, to: code))
        }
    }

    // MARK: - 电力

    /// 电力口径的花销：`currency` 那一种、算进花掉的、不是固定账单打的（`source != "bill"`）；退款抵回。
    /// 传进来的 `rows` 应已是同一期里的小票。
    static func powerSpent(_ rows: [Transaction], currency: String) -> Double {
        let amounts = rows.filter {
            $0.currencyCode == currency && $0.countsTowardSpending && $0.source != ReceiptSource.bill
        }.map(\.amount)
        return MoneyRounding.displaySum(amounts, times: 1, to: currency)
    }

    /// 这一期的电力计划（未打 `removedAt`）：`periodKey == key`，或计划的期首日落在 `[start, end)` 里
    /// （改过结账日之后，键的写法会变 —— 例如 "2026-11" 的计划落在截短的过渡期 11.01–11.19 里）。
    /// 多条时取最后设的那条。`currency` 给了就只认这个币种。
    static func activePowerPlan(start: Date, end: Date, key: String, currency: String?,
                                context: ModelContext) -> PowerPlan? {
        activePowerPlans(start: start, end: end, key: key, context: context)
            .filter { currency == nil || $0.currencyCode == currency }
            .max { $0.setAt < $1.setAt }
    }

    /// 同上的全部候选（每个币种可能各一条；契约上电力只设主币种）。
    static func activePowerPlans(start: Date, end: Date, key: String, context: ModelContext) -> [PowerPlan] {
        let descriptor = FetchDescriptor<PowerPlan>(predicate: #Predicate { $0.removedAt == nil })
        let plans = (try? context.fetch(descriptor)) ?? []
        return plans.filter { plan in
            if plan.periodKey == key { return true }
            guard let planStart = startDate(ofKey: plan.periodKey) else { return false }
            return planStart >= start && planStart < end
        }
    }

    // MARK: - 写日期

    /// "11.20"：月.日、不补零（稿图 10 / 62 / 63 的写法，中英同一种）。
    static func monthDot(_ d: Date, calendar: Calendar = StreetClock.calendar) -> String {
        let c = calendar.dateComponents([.month, .day], from: d)
        return "\(c.month ?? 0).\(c.day ?? 0)"
    }

    /// 英文日期 "22 Nov"（UI-SPEC §12.2「日期写成 23 Nov」）。
    static func dayMonthEN(_ d: Date, calendar: Calendar = StreetClock.calendar) -> String {
        let c = calendar.dateComponents([.month, .day], from: d)
        return "\(c.day ?? 0) \(englishMonths[min(max(c.month ?? 0, 0), 12)])"
    }

    /// 英文序数：1st 2nd 3rd 4th … 11th 12th 13th … 21st 22nd 23rd … 31st（词典 `O()`）。
    static func ordinal(_ n: Int) -> String {
        let v = n % 100
        if (11...13).contains(v) { return "\(n)th" }
        switch n % 10 {
        case 1: return "\(n)st"
        case 2: return "\(n)nd"
        case 3: return "\(n)rd"
        default: return "\(n)th"
        }
    }

    /// 英文复数：1 receipt / 3 receipts（词典 `P()`）。
    static func plural(_ n: Int, _ word: String) -> String {
        "\(n) \(word)\(n == 1 ? "" : "s")"
    }

    // MARK: - 写金额

    /// 精确金额 "£31.00"（`STMoney.exact`：真减号、不跟设备地区 —— FX-F · SD1 换掉了跟设备地区走的 `MoneyFormatter`）。
    static func exactMoney(_ value: Double, _ code: String) -> String {
        STMoney.exact(value, code)
    }

    /// 整数金额 "£2,140"（月总额、电力用整数 —— 契约 §6）：`STMoney.whole`（就近取整，同 `MoneyRounding` 的 away-from-zero）。
    static func wholeMoney(_ value: Double, _ code: String) -> String {
        STMoney.whole(value, code)
    }

    /// 一串按币种的合计 → "£4.60 · ¥12,480"（精确金额）；空 → 主币种的 0。
    static func totalsText(_ totals: [CurrencyTotal], fallbackCurrency: String) -> String {
        guard !totals.isEmpty else { return exactMoney(0, fallbackCurrency) }
        return totals.map { exactMoney($0.total, $0.currency) }.joined(separator: " · ")
    }
}
