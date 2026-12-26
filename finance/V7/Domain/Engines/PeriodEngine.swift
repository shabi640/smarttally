//
//  PeriodEngine.swift
//  finance · v7 引擎 E1（契约 §5.1）
//
//  账期：一个月从几号开始（结账日 `StreetSettings.billingDay`，UI-SPEC §3.15 / 62 / 63 屏）。
//
//  · 区间算法**不另写**：一律包 `MonthPeriod.range`（1.0 唯一的月周期口径；v7 起认 29–31，短月钳到月底），
//    日历用 `StreetClock.calendar`。`StreetSettings.billingDay` 与 `MonthPeriod.current` 是同一格存储
//    ⇒ 街上（这里）与掌柜问账（`LedgerQueryEngine` 走 `MonthPeriod`）是同一个区间。
//    ⚠️ 剩下的唯一差别是日历：这里是公历（dayKey / periodKey 都是公历串），`LedgerQueryEngine` 的默认实参是
//    `Calendar.current` —— 系统日历设成公历的用户两边逐秒相同；设成希伯来历 / 伊斯兰历的用户月界会不同（E1-NOTES ⑤）。
//  · 键：结账日 1 号（自然月）= "2026-10"；其他 = 期首日 "2026-10-20"（`MonthStatement` / `PowerPlan` 的 periodKey 都是它）。
//  · 标签：「10 月」/「10.20 期」/ "Oct" / "10.20 period"。⚠️ 英文期标签照 png-en/63（「10.20 period」「11.20 period」），
//    不是契约注释里的 "20 Oct period" —— 用户决策 #6「英文版以 png-en + 词典为准」（词典 `"# 期": "# period"`）。
//  · 天上的应季装饰、告示的周题、街口牌子的天数**不跟结账日走**（按日历），那些不在这里算。
//
//  全局状态（现在、结账日、主币种…）一律经 `PeriodEngine.Env` 读：默认 `.current` = 读 `StreetClock` / `StreetSettings`，
//  单测传钉死的一份 —— Swift Testing 默认并行，改进程级共享状态会和别的套件互相踩。
//

import Foundation
import SwiftData

enum PeriodEngine {

    /// 改结账日时发的 `StreetEvent.settingsChanged(key:)` 里的键。
    static let settingsKey = "billingDay"

    /// 契约 §1.5 的统一入口。账期是纯计算，不监听任何事件。
    static func install() {}

    /// E1 四个引擎读的外部环境。生产一律 `.current`；单测传一份钉死的（见文件头）。
    struct Env {
        /// 现在。
        var now: Date
        /// 结账日 1…31（31 = 月底）。
        var billingDay: Int
        /// 主币种（月结单的「满 / 守 / 存到了」只盖在这一张上）。
        var homeCurrency: String
        /// SINCE：第一次开街。月结单从它所在的那一期起补。
        var firstOpenAt: Date?
        /// 补记也盖章。
        var lateEntryStamps: Bool
        /// 写回结账日（生产 = `StreetSettings.billingDay = x`）。
        var writeBillingDay: (Int) -> Void
        /// 写回「上次生成月结单的账期键」（生产 = `StreetSettings.lastStatementPeriodKey`）。
        var writeLastStatementPeriodKey: (String) -> Void

        static var current: Env {
            Env(now: StreetClock.now(),
                billingDay: StreetSettings.billingDay,
                homeCurrency: StreetSettings.homeCurrency,
                firstOpenAt: StreetSettings.firstOpenAt,
                lateEntryStamps: StreetSettings.lateEntryStamps,
                writeBillingDay: { StreetSettings.billingDay = $0 },
                writeLastStatementPeriodKey: { StreetSettings.lastStatementPeriodKey = $0 })
        }
    }

    enum PeriodError: Error, Equatable {
        /// 结账日只收 1…31。
        case invalidBillingDay(Int)
    }

    // MARK: - 区间

    /// `d` 所在账期的 `[期首 00:00, 下期期首 00:00)`。结账日来自 `StreetSettings.billingDay`。
    static func range(containing d: Date) -> Range<Date> {
        range(containing: d, billingDay: StreetSettings.billingDay)
    }

    /// 同上，结账日显式给（62 屏「改成 20 号会怎样」、单测）。越界的结账日按自然月算。
    static func range(containing d: Date, billingDay: Int,
                      calendar: Calendar = StreetClock.calendar) -> Range<Date> {
        let r = MonthPeriod.range(of: d, calendar: calendar, startDay: normalizedBillingDay(billingDay))
        return r.start..<r.end
    }

    /// 1…31 原样；越界（0、32…）读成 1（自然月）—— 与 `StreetSettings.billingDay` 的读口同一条约定。
    static func normalizedBillingDay(_ day: Int) -> Int {
        StreetSettings.validBillingDays.contains(day) ? day : MonthPeriod.natural
    }

    /// 结账日 1 号 = 自然月。
    static func isNaturalMonth(_ billingDay: Int) -> Bool {
        normalizedBillingDay(billingDay) == MonthPeriod.natural
    }

    // MARK: - 键

    /// 账期键：自然月 "2026-10"，其他 "2026-10-20"（期首日）。
    static func key(for d: Date) -> String {
        key(for: d, billingDay: StreetSettings.billingDay)
    }

    static func key(for d: Date, billingDay: Int, calendar: Calendar = StreetClock.calendar) -> String {
        let start = range(containing: d, billingDay: billingDay, calendar: calendar).lowerBound
        return key(periodStart: start, naturalMonth: isNaturalMonth(billingDay), calendar: calendar)
    }

    /// 由期首日直接拼键。`naturalMonth == false` 时一律 "yyyy-MM-dd"（改过结账日后那一段被截短的过渡期也走这一档）。
    static func key(periodStart: Date, naturalMonth: Bool, calendar: Calendar = StreetClock.calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: periodStart)
        if naturalMonth {
            return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
        }
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 键的三段数字；认不出返回 nil。自然月键的 day 是 1。
    static func parse(_ key: String) -> (year: Int, month: Int, day: Int, naturalMonth: Bool)? {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
              parts[0].count == 4, let y = Int(parts[0]),
              parts[1].count == 2, let m = Int(parts[1]), (1...12).contains(m) else { return nil }
        if parts.count == 2 { return (y, m, 1, true) }
        guard parts[2].count == 2, let d = Int(parts[2]), (1...31).contains(d) else { return nil }
        return (y, m, d, false)
    }

    /// 键 → 期首那一天的第一时刻。"2026-10" → 10.01；"2026-10-20" → 10.20。认不出 / 日期不存在返回 nil。
    static func startDate(ofKey key: String, calendar: Calendar = StreetClock.calendar) -> Date? {
        guard let p = parse(key) else { return nil }
        var comps = DateComponents()
        comps.year = p.year; comps.month = p.month; comps.day = p.day
        guard let date = calendar.date(from: comps) else { return nil }
        let back = calendar.dateComponents([.year, .month, .day], from: date)
        guard back.year == p.year, back.month == p.month, back.day == p.day else { return nil }
        return calendar.startOfDay(for: date)
    }

    /// 键 → 区间。自然月键 = 那个自然月；日期键先按 `billingDay` 切，期首对得上就用它，
    /// 对不上（改过结账日以前的键）退回「把键里的日子当结账日」。
    /// ⚠️ 只给「按现在的结账日切出来的键」用（本期预览）；**已打的月结单一律读它自己存的 periodStart / periodEnd**
    /// —— 改过结账日之后的过渡期键（例 "2026-11-01" 覆盖 11.01–11.19）从键本身推不回区间。
    static func range(forKey key: String, billingDay: Int = StreetSettings.billingDay,
                      calendar: Calendar = StreetClock.calendar) -> Range<Date>? {
        guard let p = parse(key), let start = startDate(ofKey: key, calendar: calendar) else { return nil }
        if p.naturalMonth {
            return range(containing: start, billingDay: MonthPeriod.natural, calendar: calendar)
        }
        let byCurrent = range(containing: start, billingDay: billingDay, calendar: calendar)
        if byCurrent.lowerBound == start { return byCurrent }
        return range(containing: start, billingDay: p.day, calendar: calendar)
    }

    // MARK: - 标签

    /// 英文月份缩写：照稿图词典的 `MON` 表写死（拼法以稿为准，不让系统格式化随地区 / 系统版本漂）。
    /// 本机 macOS 27.2 实测 en_GB / en_US / en_AU 等 11 个英文地区的 `.month(.abbreviated)` 都与这张表一致（九月印 "Sep"）。
    static let englishMonths = ["", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// 「10 月」/「10.20 期」/ "Oct" / "10.20 period"。认不出的键原样返回。
    static func label(_ key: String, lang: String = AppLanguage.current) -> String {
        guard let p = parse(key) else { return key }
        if p.naturalMonth {
            return L("\(p.month) 月", englishMonths[p.month], lang)
        }
        return L("\(p.month).\(p.day) 期", "\(p.month).\(p.day) period", lang)
    }

    // MARK: - 第几天 / 还剩几天

    /// 今天是这一期的第几天（期首 = 1）。
    static func dayIndex(_ d: Date) -> Int {
        dayIndex(d, billingDay: StreetSettings.billingDay)
    }

    static func dayIndex(_ d: Date, billingDay: Int, calendar: Calendar = StreetClock.calendar) -> Int {
        let start = range(containing: d, billingDay: billingDay, calendar: calendar).lowerBound
        return days(from: start, to: calendar.startOfDay(for: d), calendar: calendar) + 1
    }

    /// 这一期在 `d` 那天之后还有几天（不含 `d` 当天）：11.24、自然月 → 6（UI-SPEC §4「还有 6 天」）。
    static func daysRemaining(after d: Date) -> Int {
        daysRemaining(after: d, billingDay: StreetSettings.billingDay)
    }

    static func daysRemaining(after d: Date, billingDay: Int, calendar: Calendar = StreetClock.calendar) -> Int {
        let r = range(containing: d, billingDay: billingDay, calendar: calendar)
        let lastDay = calendar.startOfDay(for: r.upperBound.addingTimeInterval(-1))
        return max(0, days(from: calendar.startOfDay(for: d), to: lastDay, calendar: calendar))
    }

    /// 这一期一共几天。
    static func daysInPeriod(containing d: Date, billingDay: Int = StreetSettings.billingDay,
                             calendar: Calendar = StreetClock.calendar) -> Int {
        dayCount(range(containing: d, billingDay: billingDay, calendar: calendar), calendar: calendar)
    }

    /// `[start, end)` 里有几个日历日（两端都是某天 00:00 时就是天数差；夏令时那天照样算一天）。
    static func dayCount(_ r: Range<Date>, calendar: Calendar = StreetClock.calendar) -> Int {
        days(from: calendar.startOfDay(for: r.lowerBound), to: calendar.startOfDay(for: r.upperBound), calendar: calendar)
    }

    /// 两个日子之间差几天（按日历，不按 86400 秒）。
    static func days(from a: Date, to b: Date, calendar: Calendar = StreetClock.calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: a), to: calendar.startOfDay(for: b)).day ?? 0
    }

    // MARK: - 比较口径（「比上月同期 / 比上期同期」「近 12 个月 / 近 12 期」）

    /// 「比上月同期」/「比上期同期」（UI-SPEC §3.15：结账日不是 1 号时改叫「上期」）。
    static func comparisonLabel(billingDay: Int = StreetSettings.billingDay,
                                lang: String = AppLanguage.current) -> String {
        isNaturalMonth(billingDay)
            ? L("比上月同期", "vs last month", lang)
            : L("比上期同期", "vs last period", lang)
    }

    /// 「近 12 个月」/「近 12 期」（账本抽屉 · 51 屏标题；词典 "Last 12 months" / "Last # periods"）。
    static func trendLabel(count: Int = 12, billingDay: Int = StreetSettings.billingDay,
                           lang: String = AppLanguage.current) -> String {
        isNaturalMonth(billingDay)
            ? L("近 \(count) 个月", "Last \(count) months", lang)
            : L("近 \(count) 期", "Last \(count) periods", lang)
    }

    // MARK: - 改结账日（62 屏）

    /// 62 屏单子上的一行。
    struct AffectedRow: Hashable {
        enum Kind: Hashable { case thisPeriod, statement, power, ledger, unchanged, switching }
        var kind: Kind
        /// 左边那个词：这期 / 月结单 / 电力 / 账本 / 不跟着变的 / 改了。
        var key: String
        /// 右边那句。
        var value: String
    }

    /// 契约形状：每行「词 · 那句话」。要分两栏画请用 `affectedRows`。
    static func affected(byChangingBillingDayTo day: Int, lang: String = AppLanguage.current) -> [String] {
        affectedRows(byChangingBillingDayTo: day, lang: lang).map { "\($0.key) · \($0.value)" }
    }

    /// 62 屏那张单子（六行，顺序与文案照稿：这期 / 月结单 / 电力 / 账本 / 不跟着变的 / 改了）。
    ///
    /// · 「这期」「月结单」「账本」按**新结账日**下 `env.now` 所在的那一期现算（20 号 · 11.24 → 「11.20 → 12.19 · 今天第 5 天」）。
    /// · 「电力」：选的日子 = 固定进账（工资模板）的日号 → 「发薪日那天重新满」，否则「每月 N 号重新满」（31 =「每月最后一天」）；
    ///   给了 `context` 且现在有电力计划时补「· 本期剩 £X」= 现在那条计划的额 − 新的这一期**整期**已记下的花销
    ///   （电力口径：不含固定账单，退款抵回；夹具 20 号档 = 1,200 − 205 = 995）。
    /// · 「比上月同期 → 比上期同期」「近 12 个月 → 近 12 期」那层变化稿图 62 没单列一行，由 `comparisonLabel` / `trendLabel` 给
    ///   （单列会多出第七行、破稿 —— E1-NOTES ③）。
    static func affectedRows(byChangingBillingDayTo day: Int,
                             lang: String = AppLanguage.current,
                             env: Env = .current,
                             context: ModelContext? = nil) -> [AffectedRow] {
        let target = normalizedBillingDay(day)
        let natural = isNaturalMonth(target)
        let cal = StreetClock.calendar
        let r = range(containing: env.now, billingDay: target, calendar: cal)
        let lastDay = cal.startOfDay(for: r.upperBound.addingTimeInterval(-1))
        let index = dayIndex(env.now, billingDay: target, calendar: cal)
        let newKey = key(periodStart: r.lowerBound, naturalMonth: natural, calendar: cal)
        let newLabel = label(newKey, lang: lang)
        let from = monthDot(r.lowerBound), to = monthDot(lastDay)

        var rows: [AffectedRow] = []
        rows.append(AffectedRow(kind: .thisPeriod, key: L("这期", "This period", lang),
                                value: L("\(from) → \(to) · 今天第 \(index) 天", "\(from) → \(to) · today is day \(index)", lang)))
        let statementEN = natural
            ? "prints after closing on \(to) · called \"\(newLabel)\""
            : "prints after closing on \(to) · called the \"\(newLabel)\""
        rows.append(AffectedRow(kind: .statement, key: L("月结单", "Statement", lang),
                                value: L("\(to) 收摊后打 · 叫「\(newLabel)」", statementEN, lang)))
        rows.append(AffectedRow(kind: .power, key: L("电力", "Power", lang),
                                value: powerRowText(target: target, range: r, lang: lang, env: env, context: context)))
        rows.append(AffectedRow(kind: .ledger, key: L("账本", "Ledger", lang),
                                value: ledgerRowText(target: target, range: r, lastDay: lastDay, lang: lang)))
        rows.append(AffectedRow(kind: .unchanged, key: L("不跟着变的", "Unchanged", lang),
                                value: L("天上的应季装饰、告示的周题还按日历走", "sky items and weekly tasks follow the calendar", lang)))
        rows.append(AffectedRow(kind: .switching, key: L("改了", "Switching", lang),
                                value: L("这期就按新日子算 · 打过的月结单不动", "this period uses the new day · past statements untouched", lang)))
        return rows
    }

    private static func powerRowText(target: Int, range r: Range<Date>, lang: String,
                                     env: Env, context: ModelContext?) -> String {
        let payday = context.flatMap { paydayAnchorDay(context: $0) }
        var text: String
        if let payday, payday == target {
            text = L("发薪日那天重新满", "refills on payday", lang)
        } else if target == MonthPeriod.monthEnd {
            text = L("每月最后一天重新满", "refills on the last day", lang)
        } else {
            text = L("每月 \(target) 号重新满", "refills on the \(ordinal(target))", lang)
        }
        guard let context else { return text }
        // 现在有电力的话（按现在的结账日找当期计划），换到新的这一期还剩多少。
        let currentRange = range(containing: env.now, billingDay: env.billingDay)
        let currentKey = key(for: env.now, billingDay: env.billingDay)
        guard let plan = activePowerPlan(start: currentRange.lowerBound, end: currentRange.upperBound,
                                         key: currentKey, currency: env.homeCurrency, context: context) else { return text }
        // 新的这一期里已经记下的小票（整期，和 E2 电力条的「已用」同一口径：不按「现在」截 —— 稿图夹具 09:41 时
        // 今天 12:40 / 13:30 的小票已在库里，02 屏「已用 £882」就含它们）。
        let rows = spendingReceipts(from: r.lowerBound, to: r.upperBound, currency: plan.currencyCode, context: context)
        let left = MoneyRounding.round(plan.amount - powerSpent(rows, currency: plan.currencyCode), to: plan.currencyCode)
        let money = wholeMoney(left, plan.currencyCode)
        text += L(" · 本期剩 \(money)", " · \(money) left this period", lang)
        return text
    }

    private static func ledgerRowText(target: Int, range r: Range<Date>, lastDay: Date, lang: String) -> String {
        let cal = StreetClock.calendar
        if isNaturalMonth(target) {
            return L("格子从 1 号排到月底", "cells run from the 1st to month end", lang)
        }
        let a = cal.component(.day, from: r.lowerBound)
        let b = cal.component(.day, from: lastDay)
        var text = L("格子从 \(a) 号排到下月 \(b) 号", "cells run from the \(ordinal(a)) to the \(ordinal(b)) next month", lang)
        // 期内跨进下一个自然月的那一格（「12·1」）。
        let nextMonthStart = MonthPeriod.naturalRange(of: r.lowerBound, calendar: cal).end
        if nextMonthStart > r.lowerBound, nextMonthStart < r.upperBound {
            let mark = "\(cal.component(.month, from: nextMonthStart))·1"
            text += L(" · \(mark) 标出来", " · \(mark) marked", lang)
        }
        return text
    }

    /// 固定进账（工资）的日号：活动的 `entryKind == income` 月度模板里第一条的 `anchorDay`（0 = 没有锚日 → nil）。
    static func paydayAnchorDay(context: ModelContext) -> Int? {
        let income = LedgerEntryKind.income.rawValue
        let descriptor = FetchDescriptor<RecurringTemplate>(predicate: #Predicate { $0.entryKind == income && $0.isActive })
        let rows = (try? context.fetch(descriptor)) ?? []
        return rows.map(\.anchorDay).first { (1...31).contains($0) }
    }

    /// 改结账日：写设置 + 回执（可撤销：`.setBillingDay(旧值)`）+ `settingsChanged`。已打的月结单一张不动（UI-SPEC §3.15）。
    /// 选的就是现在这个日子 → 什么都不做、返回 nil。
    @discardableResult
    static func setBillingDay(_ day: Int, actor: ChangeActor = .me, env: Env = .current,
                              context: ModelContext) throws -> ChangeRecord? {
        guard StreetSettings.validBillingDays.contains(day) else { throw PeriodError.invalidBillingDay(day) }
        let old = normalizedBillingDay(env.billingDay)
        guard day != old else { return nil }
        env.writeBillingDay(day)
        do {
            let r = range(containing: env.now, billingDay: day)
            let last = StreetClock.startOfDay(r.upperBound.addingTimeInterval(-1))
            let from = monthDot(r.lowerBound), to = monthDot(last)
            let title: (zh: String, en: String)
            switch day {
            case MonthPeriod.natural:
                title = ("结账日改成 1 号 · 自然月", "Month starts on the 1st · calendar month")
            case MonthPeriod.monthEnd:
                title = ("结账日改成月底", "Month starts at month end")
            default:
                title = ("结账日改成 \(day) 号", "Month starts on the \(ordinal(day))")
            }
            let record = try HistoryEngine.record(kind: .setBillingDay, actor: actor, title: title,
                                                  detail: (zh: "这期 \(from) → \(to)", en: "This period \(from) → \(to)"),
                                                  undo: UndoPlan(.setBillingDay(old)), context: context)
            StreetEvents.post(.settingsChanged(key: settingsKey), context: context)
            return record
        } catch {
            env.writeBillingDay(old)
            throw error
        }
    }
}
