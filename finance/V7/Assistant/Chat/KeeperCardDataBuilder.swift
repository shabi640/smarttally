//
//  KeeperCardDataBuilder.swift
//  finance · v7 AI 接口批 · 月结单卡 / 趋势卡 / 某一天的卡的数从哪来（单元 A2；契约 docs/v7/ai/AI-CONTRACTS.md §2.6）
//
//  这三份数据只有一个出处：A2 的卡片视图画它，B1 的 `show_statement` / `show_trend` / `show_day` 和 B2 的 `get_day`
//  把它编成返回给模型的 JSON。⛔ 两边都不许另算一遍。
//  ⛔ 只许调只读的引擎函数（`StatementEngine.statement` / `preview` / `lines`、`TrendData.periods` / `bars` / `shares`、
//  `DayCloseEngine.daySummary` / `status`、`StampEngine.stampCount(dayKey:)`、`RouteEngine.summary`）；别调 `generateIfDue`、收摊、补打账单。
//
//  「卡上的数 = 那一页上的数」（UNITS A2 的验收）怎么保证：每一份都走对应页面的同一条取数路径 ——
//  · 月结单：取哪一张、上一张是谁、按店的行怎么并（房子 · 订阅并一行）、电力剩多少，照 `StatementPageModel.load`（11 屏）：
//    已打的读 `StatementEngine.statement`，没打的 `StatementEngine.preview`；行用 `StatementLogic.rows`（同一个纯函数），
//    电力剩用 `StatementLogic.powerLeft`。卡上只印钱最多的 3 行（按金额降序，所以「房子 · 订阅」通常在第一行，稿图 81）。
//    行下小字只留两种（稿图 81）：固定那一行「固定 · 不算电力」（页面上那一行有「固定 · 自动打的小票…」才印）、
//    其余里钱最多那一行「最常去 X」（`StatementLogic.topMerchant`，页面那一句的前半）。
//  · 趋势：12 期的柱照 `TrendPageModel.load`（51 屏）：`TrendData.periods` → `LedgerData.receipts` → `TrendData.bars`。
//    前 3 家用 `TrendData.shares`（只取钱数，⛔ 不给百分比）：`share == .full` 算 12 期合起来（稿图 82「近 12 期 · £」、
//    「房子 · 订阅 £14,590」是 12 期的数），`.current` 算本期到今天（= 51 屏「11 月 · 到今天」那一档）。⚠️ 这里与 51 屏的
//    `.full`（= 上一整期）不是同一个范围，见 docs/v7/ai/A2-NOTES.md ③。
//  · 某一天：张数与按币种合计 = `DayCloseEngine.daySummary`（账本那一格、日结单读的同一个函数），状态 = `DayCloseEngine.status`，
//    小票 = 同一组「算进花掉的」小票按时间升序（账本展开那天的顺序，稿图 83 也是 09:10 → 19:30），章 = `StampEngine.stampCount(dayKey:)`，
//    路线 = `RouteEngine.summary`（没有一站带位置 ⇒ 三格都是 nil）。
//

import Foundation
import SwiftData

/// 三张卡的数从哪来。nil = 没有数据（展示出口回 `not_found`）。
@MainActor
enum KeeperCardDataBuilder {

    /// 卡上最多印几行（月结单的店、趋势的店）。
    static let topCount = 3

    // MARK: - 月结单

    /// `period`：`this_period` / `last_period` / 账期键；nil = 本期。`currency`：nil = 主币种。
    /// 周 / 年回顾 v7 没有：调用方（B1）在进来之前就回 `unsupported`。那一期那个币种没有小票 ⇒ nil；认不出的 `period` ⇒ nil。
    static func statement(period: String?, currency: String?, context: ModelContext, now: Date, lang: String) -> KeeperStatementCardData? {
        let billingDay = StreetSettings.billingDay
        let code = LedgerReceipt.code(currency ?? StreetSettings.homeCurrency)
        guard !code.isEmpty,
              let key = statementPeriodKey(period, currency: code, context: context, now: now, billingDay: billingDay) else { return nil }
        var env = PeriodEngine.Env.current
        env.now = now
        env.billingDay = billingDay
        let stored = StatementEngine.statement(periodKey: key, currency: code, context: context)
        let s = stored ?? StatementEngine.preview(periodKey: key, currency: code, env: env, context: context)
        guard s.receiptCount > 0 else { return nil }

        // 上一张（同 `StatementPageModel.load`：同一币种、期末不晚于这一张期首的那张里最新的）
        let prev = previousStatement(of: s, context: context)
        let prevLabel = prev.map { PeriodEngine.label($0.periodKey, lang: lang) }

        // 这一期的小票（同一个取数：`LedgerData.receipts`）
        let all = LedgerData.receipts(from: s.periodStart, to: s.periodEnd, context: context)
        let spending = all.filter { $0.counts && $0.currency == code }
        let billTotal = MoneyRounding.displaySum(spending.filter(\.isBill).map(\.amount), times: 1, to: code)
        let left = StatementLogic.powerLeft(total: s.total, billTotal: billTotal, powerAmount: s.powerAmount, currency: code)

        let isHome = code == LedgerReceipt.code(StreetSettings.homeCurrency)
        let input = StatementLogic.RowsInput(lines: s.lines, receipts: spending, previousLines: prev?.lines,
                                             previousLabel: prevLabel,
                                             shops: LedgerData.shopInfos(context: context, lang: lang),
                                             limits: isHome ? LedgerData.limits(context: context) : [:],
                                             currency: code, lang: lang)
        let pageRows = StatementLogic.rows(input)
        let lines = cardLines(pageRows, receipts: spending, lang: lang)

        var flags: Set<KeeperStatementCardData.Flag> = []
        if s.isFull { flags.insert(.full) }
        if s.isHeld { flags.insert(.held) }
        if s.isSaved { flags.insert(.saved) }
        let isFinal = stored != nil
        return KeeperStatementCardData(
            periodKey: s.periodKey,
            from: StreetClock.dayKey(s.periodStart),
            to: StreetClock.dayKey(s.periodEnd.addingTimeInterval(-1)),
            isFinal: isFinal,
            currency: code,
            total: s.total,
            count: s.receiptCount,
            lines: lines,
            shopCount: pageRows.count,
            // 整期对整期：进行中的一期没有「整期」，不比（规格 §4 `show_statement`「vs_previous（整期对整期）」）
            vsPrevious: isFinal ? prev.map { MoneyRounding.round(s.total - $0.total, to: code) } : nil,
            powerLeft: left,
            closedDays: s.closedDays,
            days: s.daysInPeriod,
            flags: flags)
    }

    /// `this_period` / `last_period` / 账期键 → 键；nil = 本期。认不出、或不是一期 ⇒ nil。
    /// 账期键只认「按现在的结账日切出来的期首」（FX-D，R2-M4：以前只核写法，结账日 20 号时「2026-10」会现算一张 10.01–10.31、
    /// 结账日 1 号时「2026-10-20」会现算一张 10.20–11.19 —— 两段在月结单页 / 账本里都不存在）：
    /// · 结账日 1 号：只认自然月键「2026-10」；
    /// · 结账日不是 1 号：认期首键「2026-10-20」；自然月键「2026-10」= **10 月里开始的那一期**（键就是「2026-10-20」，
    ///   标签「10.20 期」—— 期的键与标签本来就按期首那个月叫）；
    /// · 别的（日子对不上期首、结账日 1 号却给了日期键）⇒ nil，调用方回 `invalid` 并说清该怎么写（`statementKeyHint`）。
    /// 改过结账日以前存下的月结单（键是旧的切法）由 `statementPeriodKey` 先按存下的键认。
    static func statementKey(_ period: String?, now: Date, billingDay: Int) -> String? {
        let current = PeriodEngine.range(containing: now, billingDay: billingDay)
        switch period?.trimmingCharacters(in: .whitespacesAndNewlines) {
        case nil, "", "this_period":
            return PeriodEngine.key(for: current.lowerBound, billingDay: billingDay)
        case "last_period":
            return PeriodEngine.key(for: current.lowerBound.addingTimeInterval(-1), billingDay: billingDay)
        case let raw?:
            return realPeriodKey(raw, billingDay: billingDay)
        }
    }

    /// 同上，外加「库里存着这个键的月结单」也认（改过结账日以前打出来的那几张，键是旧的切法，月结单页上照样有）。
    static func statementPeriodKey(_ period: String?, currency: String, context: ModelContext, now: Date, billingDay: Int) -> String? {
        if let raw = period?.trimmingCharacters(in: .whitespacesAndNewlines), PeriodEngine.parse(raw) != nil,
           StatementEngine.statement(periodKey: raw, currency: currency, context: context) != nil {
            return raw
        }
        return statementKey(period, now: now, billingDay: billingDay)
    }

    /// 账期键 → 按 `billingDay` 切出来的真实一期的键；不是一期 ⇒ nil（见 `statementKey`）。
    static func realPeriodKey(_ raw: String, billingDay: Int) -> String? {
        guard let p = PeriodEngine.parse(raw), let start = PeriodEngine.startDate(ofKey: raw) else { return nil }
        if PeriodEngine.isNaturalMonth(billingDay) { return p.naturalMonth ? raw : nil }
        if p.naturalMonth {
            // 这个月里开始的那一期：结账日钳到月底（31 号在 2 月 = 28 / 29 号，同 `MonthPeriod`）
            let cal = StreetClock.calendar
            let days = cal.range(of: .day, in: .month, for: start)?.count ?? 28
            guard let anchor = cal.date(byAdding: .day, value: min(PeriodEngine.normalizedBillingDay(billingDay), days) - 1, to: start) else { return nil }
            let range = PeriodEngine.range(containing: anchor, billingDay: billingDay)
            guard cal.isDate(range.lowerBound, equalTo: start, toGranularity: .month) else { return nil }
            return PeriodEngine.key(for: range.lowerBound, billingDay: billingDay)
        }
        let range = PeriodEngine.range(containing: start, billingDay: billingDay)
        return range.lowerBound == start ? raw : nil
    }

    /// 账期键给错时告诉模型该怎么写（`show_statement` 的 `invalid`）：结账日几号、本期的键长什么样。
    static func statementKeyHint(now: Date, billingDay: Int, lang: String) -> String {
        let key = PeriodEngine.key(for: now, billingDay: billingDay)
        let day = PeriodEngine.normalizedBillingDay(billingDay)
        if PeriodEngine.isNaturalMonth(billingDay) {
            return L("结账日是 1 号，一期就是一个自然月：账期键写 \(key) 这样，或者用 this_period / last_period。",
                     "The billing day is the 1st, so a period is a calendar month: write the key like \(key), or use this_period / last_period.", lang)
        }
        return L("结账日是 \(day) 号，一期从 \(day) 号开始：账期键写期首那天（本期是 \(key)），或者写 2026-10 这样的月份 = 那个月里开始的那一期；也可以用 this_period / last_period。",
                 "The billing day is the \(STDates.ordinal(day)), so each period starts on the \(STDates.ordinal(day)): write the key as the first day (this period is \(key)), or a month like 2026-10 for the period that starts in that month; this_period / last_period also work.", lang)
    }

    /// 页面的行 → 卡上的 3 行（见文件头）。
    private static func cardLines(_ rows: [StatementLogic.Row], receipts: [LedgerReceipt], lang: String) -> [KeeperStatementCardData.Line] {
        let topOther = rows.first { !$0.isFixed }
        let ordered = rows.enumerated().sorted { a, b in
            a.element.total != b.element.total ? a.element.total > b.element.total : a.offset < b.offset
        }.map(\.element)
        return ordered.prefix(topCount).map { r in
            var sub: String?
            if r.isFixed {
                if r.sub != nil { sub = L("固定 · 不算电力", "fixed · not in power", lang) }
            } else if r.shops == topOther?.shops {
                let keys = Set(r.shops.map(TransactionManager.categoryFoldKey))
                let mine = receipts.filter { keys.contains(TransactionManager.categoryFoldKey($0.shop)) }
                if let top = StatementLogic.topMerchant(mine) {
                    sub = L("最常去 \(top.name)", "mostly \(top.name)", lang)
                }
            }
            return KeeperStatementCardData.Line(name: r.name, sub: sub, total: r.total, count: r.count)
        }
    }

    private static func previousStatement(of s: MonthStatement, context: ModelContext) -> MonthStatement? {
        StatementEngine.statements(currency: LedgerReceipt.code(s.currencyCode), context: context)
            .first { $0.periodEnd <= s.periodStart && $0.id != s.id }
    }

    /// 卡底「比 9 月 −£350」里的「9 月」：`vsPrevious` 比的那一张的标签（同一条「上一张」的判据）。没有 ⇒ nil。
    static func previousLabel(of data: KeeperStatementCardData, context: ModelContext, lang: String) -> String? {
        guard let start = StreetClock.date(fromDayKey: data.from) else { return nil }
        let prev = StatementEngine.statements(currency: data.currency, context: context)
            .first { $0.periodEnd <= start && $0.periodKey != data.periodKey }
        return prev.map { PeriodEngine.label($0.periodKey, lang: lang) }
    }

    // MARK: - 趋势

    /// 该币种近 12 期没有任何小票 ⇒ nil。
    static func trend(currency: String?, share: TrendShareMode, excludeFixed: Bool, context: ModelContext, now: Date, lang: String) -> KeeperTrendCardData? {
        let code = LedgerReceipt.code(currency ?? StreetSettings.homeCurrency)
        let periods = TrendData.periods(now: now, billingDay: StreetSettings.billingDay)
        guard !code.isEmpty, let first = periods.first, let last = periods.last else { return nil }
        let receipts = LedgerData.receipts(from: first.range.lowerBound, to: last.range.upperBound, context: context)
        let bars = TrendData.bars(receipts, periods: periods, currency: code).bars
        guard bars.contains(where: { $0.count > 0 }) else { return nil }
        let range = share == .full ? first.range.lowerBound..<last.range.upperBound : last.range
        let shares = TrendData.shares(receipts, in: range, currency: code,
                                      shops: LedgerData.shopInfos(context: context, lang: lang),
                                      excludeFixed: excludeFixed, fixedName: LedgerData.fixedName(lang: lang))
        return KeeperTrendCardData(
            currency: code,
            points: bars.map { KeeperTrendCardData.Point(key: $0.period.key, total: $0.total, isCurrent: $0.period.isCurrent) },
            top: shares.prefix(topCount).map { KeeperTrendCardData.Top(name: $0.name, total: $0.total) },
            share: share,
            excludeFixed: excludeFixed)
    }

    // MARK: - 某一天

    /// `dayKey` 已经是解析好的日历日（`today` / `yesterday` 由 B1 / B2 先换算）。
    /// 那天没有任何记录也有值（`count == 0`，状态照实）；`dayKey` 不合法 ⇒ nil。
    static func day(dayKey: String, context: ModelContext, now: Date, lang: String) -> KeeperDayCardData? {
        guard let start = StreetClock.date(fromDayKey: dayKey) else { return nil }
        var env = PeriodEngine.Env.current
        env.now = now
        let summary = DayCloseEngine.daySummary(dayKey: dayKey, env: env, context: context)
        // 和 `daySummary` 同一组小票（算进花掉的），按时间升序 = 账本展开那天的顺序
        let rows = PeriodEngine.spendingReceipts(from: start, to: DayCloseEngine.nextDay(after: start), context: context)

        let status: KeeperDayCardData.Status
        var lateClose = false
        switch DayCloseEngine.status(dayKey: dayKey, env: env, context: context) {
        case .closed(let dc):
            status = .closed
            lateClose = dc.isLate
        case .open: status = .unclosed
        case .missed: status = .unlogged
        case .future: status = .future
        }

        var shops: [String] = []
        for t in rows {
            let name = ShopNaming.displayName(canonical: t.category, lang: lang)
            if !shops.contains(name) { shops.append(name) }
        }

        let route = RouteEngine.summary(dayKey: dayKey, context: context)
        let hasRoute = !route.stops.isEmpty
        return KeeperDayCardData(
            dayKey: dayKey,
            status: status,
            count: summary.count,
            totals: summary.totals.map { AssistantMoneyTotal(cur: LedgerReceipt.code($0.currency), total: $0.total) },
            receiptIDs: rows.prefix(AssistantLimits.readMaxRows).map(\.id),
            shops: shops,
            stamps: StampEngine.stampCount(dayKey: dayKey, context: context),
            lateClose: lateClose,
            routeStops: hasRoute ? route.stops.count : nil,
            routeKm: hasRoute ? (route.distanceKm * 10).rounded() / 10 : nil,
            routeOnline: hasRoute ? route.onlineCount : nil)
    }

    /// 「打开那天 ›」去哪（规格 `show_day`）：在本期里 → 账本展开那一格；不在本期 → 搜索页筛到那一天（日格墙只有本期）。
    static func openDayTarget(dayKey: String, now: Date) -> KeeperLinkTarget {
        let current = PeriodEngine.range(containing: now, billingDay: StreetSettings.billingDay)
        if let day = StreetClock.date(fromDayKey: dayKey), current.contains(day) {
            return .ledgerDay(dayKey: dayKey)
        }
        return .route(.search(daySearchFilter(dayKey: dayKey)), channel: .ledger)
    }

    /// 「打开那天」去搜索页时带的筛选：那一天 + 只看「算进花掉的」三档（花销 / 退款 / 固定账单打的小票，
    /// = `get_spending` 的 `spendKinds`，B3 证过这三档就是 `countsTowardSpending`）—— 与卡上的张数（`DayCloseEngine.daySummary`）
    /// 同一份判定，搜索页「找到 N 张」= 卡上 N 张（R2-M5：以前只带日期，进账 / 借还 / 金库 / 报销的行也进来）。
    /// `openDayTarget` 与 `AssistantPresenter.follow(.ledgerDay)` 共用这一份。
    static func daySearchFilter(dayKey: String) -> SearchFilterState {
        var filter = SearchFilterState()
        filter.dateFrom = dayKey
        filter.dateTo = dayKey
        filter.kinds = AssistantToolGetSpending.spendKinds
        return filter
    }
}
