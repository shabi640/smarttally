//
//  PowerEngine+Period.swift
//  finance · v7 引擎 E2（电力 · 街 · 店）
//
//  E2 内部的账期。口径同契约 §5.1 `PeriodEngine`（E1）：结账日来自 `StreetSettings.billingDay`。
//  · 1 号 = 自然月，键 "2026-10"；
//  · 2…28 号：区间**直接转调** `MonthPeriod.range(of:calendar:startDay:)`（与 1.0 同一份算法），
//    键 = 期首那天 "2026-10-20"（与夹具 `PowerPlan("2026-11-20")`、契约 §1.3 的写法一致）；
//  · 29…31 号：`MonthPeriod` 今天只认 2…28（DATA-NOTES ⑥-3，E1 会补月底），这里自己算 ——
//    每个月的期首 = min(结账日, 当月天数) 那天 00:00（短月按月底，与 `RecurringTemplate.anchorDay` 同口径），
//    键同样 = 期首那天（例：结账日 31、11 月那期从 11.30 起 → "2026-11-30"）。
//  ⛔ 不调用 E1 的类型（契约 §1.5：引擎之间只靠事件 / 回执 / 撤销载荷耦合）。合流后若 `PeriodEngine.key`
//  在 29…31 档的写法不同，只改这一个文件。
//  ⚠️ 这是 E2 自己用的；屏幕组算账期请用 E1 的 `PeriodEngine`。
//

import Foundation

enum E2BillingPeriod {

    /// 一期：`[start, end)`。
    struct Period: Equatable, Sendable {
        let start: Date
        /// 开区间右端（下一期的期首）。
        let end: Date
        /// 同 `PeriodEngine.key(for:)` 的格式。
        let key: String

        func contains(_ d: Date) -> Bool { d >= start && d < end }
    }

    /// 包含 `d` 的那一期。
    static func period(containing d: Date,
                       billingDay: Int = StreetSettings.billingDay,
                       calendar: Calendar = StreetClock.calendar) -> Period {
        let day = min(max(billingDay, 1), 31)
        if day == MonthPeriod.natural {
            let r = MonthPeriod.naturalRange(of: d, calendar: calendar)
            return Period(start: r.start, end: r.end, key: monthKey(r.start, calendar))
        }
        if MonthPeriod.customDays.contains(day) {
            let r = MonthPeriod.range(of: d, calendar: calendar, startDay: day)
            return Period(start: r.start, end: r.end, key: dayKey(r.start, calendar))
        }
        // 29…31：每个月的期首钳到当月最后一天。
        let thisMonth = MonthPeriod.naturalRange(of: d, calendar: calendar)
        let anchorThis = anchor(inMonthStartingAt: thisMonth.start, day: day, calendar: calendar)
        if d >= anchorThis {
            let nextMonth = MonthPeriod.naturalRange(of: thisMonth.end, calendar: calendar)
            let end = anchor(inMonthStartingAt: nextMonth.start, day: day, calendar: calendar)
            return Period(start: anchorThis, end: end, key: dayKey(anchorThis, calendar))
        }
        let previousMonth = MonthPeriod.naturalRange(of: thisMonth.start.addingTimeInterval(-1), calendar: calendar)
        let start = anchor(inMonthStartingAt: previousMonth.start, day: day, calendar: calendar)
        return Period(start: start, end: anchorThis, key: dayKey(start, calendar))
    }

    /// 现在这一期。
    static func current() -> Period { period(containing: StreetClock.now()) }

    /// 上一期（包含「这一期期首前一秒」的那一期）。
    static func previous(of p: Period,
                         billingDay: Int = StreetSettings.billingDay,
                         calendar: Calendar = StreetClock.calendar) -> Period {
        period(containing: p.start.addingTimeInterval(-1), billingDay: billingDay, calendar: calendar)
    }

    /// 这一期一共几天（11 月 = 30）。
    static func dayCount(_ p: Period, calendar: Calendar = StreetClock.calendar) -> Int {
        max(days(from: p.start, to: p.end, calendar: calendar), 1)
    }

    /// `d` 是这一期的第几天（1 起；11.24 在自然月 11 月 = 24）。
    static func dayIndex(of d: Date, in p: Period, calendar: Calendar = StreetClock.calendar) -> Int {
        days(from: p.start, to: d, calendar: calendar) + 1
    }

    /// 期内**今天之后**还有几天（不含今天）：11.24 在 11 月那期 = 6（25…30），期末那天 = 0。
    /// ⚠️ 简报原文写「含今天」，但 UI-SPEC §4 / 02 屏的「还有 6 天 · 每天还能 £53」（318.20 / 6）、
    /// 「£286 / £48」（286.20 / 6 = 47.70）只有「不含今天」才对得上（含今天是 7 天，318.20 / 7 = 45.46）。
    static func daysLeft(after d: Date, in p: Period, calendar: Calendar = StreetClock.calendar) -> Int {
        max(days(from: d, to: p.end, calendar: calendar) - 1, 0)
    }

    // MARK: - 内部

    /// 两个时刻各取当天 00:00 之后相差几天（夏令时安全）。
    static func days(from a: Date, to b: Date, calendar: Calendar) -> Int {
        let from = calendar.startOfDay(for: a)
        let to = calendar.startOfDay(for: b)
        return calendar.dateComponents([.day], from: from, to: to).day ?? 0
    }

    private static func anchor(inMonthStartingAt monthStart: Date, day: Int, calendar: Calendar) -> Date {
        let length = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 28
        let clamped = min(day, length)
        let shifted = calendar.date(byAdding: .day, value: clamped - 1, to: monthStart) ?? monthStart
        return calendar.startOfDay(for: shifted)
    }

    private static func monthKey(_ d: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month], from: d)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    private static func dayKey(_ d: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
