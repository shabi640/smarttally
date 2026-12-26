//
//  TrendPageModel.swift
//  finance · v7 屏幕组 U4（51 近 12 个月：取数 + 文案）
//
//  聚合全在 `TrendData`（纯函数）；这里只从库里取 12 期的小票、店表，拼成屏上的字。
//  文案照 screens.html 51 段 + i18n-en-3.js 的「51 近 12 个月」；结账日不是 1 号时「月」换成「期」（UI-SPEC §3.15「近 12 个月变近 12 期」）。
//

import Foundation
import SwiftData

/// 占比看哪一期：上一整期（默认，51 屏「10 月 · 整月」）/ 现在这一期到今天。
enum TrendShareMode: String, Hashable, Sendable {
    case full, current
}

struct TrendPageModel {
    var natural: Bool
    var currency: String
    var title: String
    var blockKey: String
    var blockTag: String
    var big: String
    var bigPlaceholder: Bool
    var side: String
    var capL: String?
    var capR: String?
    var barsTitle: String
    var barsRight: String
    var bars: [STBarItem]
    var barKeys: [String]
    var filters: [STFilterItem]
    var shareTitle: String
    var shareRight: String
    var shares: [TrendData.Share]
    var note: String

    static let fullID = "full", currentID = "current", noFixedID = "noFixed"

    /// 抽屉上的「平均 £2,205」：12 期里收完的整期（有小票的）的平均；一期都没有 nil。
    @MainActor
    static func average(context: ModelContext, now: Date, billingDay: Int, home: String) -> Double? {
        let periods = TrendData.periods(now: now, billingDay: billingDay)
        guard let first = periods.first, let last = periods.last else { return nil }
        let receipts = LedgerData.receipts(from: first.range.lowerBound, to: last.range.upperBound, context: context)
        return TrendData.bars(receipts, periods: periods, currency: home).summary.average
    }

    /// 柱子下面的字：自然月「12 月」/ "Dec"；结账日制「10.20」（两种语言一样，`PeriodEngine.label` 的「期」字放不下）。
    static func barLabel(_ key: String, natural: Bool, lang: String) -> String {
        guard !natural, let p = PeriodEngine.parse(key) else { return PeriodEngine.label(key, lang: lang) }
        return "\(p.month).\(p.day)"
    }

    /// 「去年 12 月到 10 月」/ "Dec last year to Oct"（自然月）；「12.20 期到 10.20 期」（结账日制）。
    static func rangeText(first: TrendData.Period, last: TrendData.Period, natural: Bool, now: Date, lang: String,
                          calendar: Calendar = StreetClock.calendar) -> String {
        let a = PeriodEngine.label(first.key, lang: lang), b = PeriodEngine.label(last.key, lang: lang)
        guard natural, let p1 = PeriodEngine.parse(first.key), let p2 = PeriodEngine.parse(last.key) else {
            return first.key == last.key ? a : L("\(a)到\(b)", "\(a) to \(b)", lang)
        }
        let year = calendar.component(.year, from: now)
        if first.key == last.key {
            return p1.year < year ? L("去年 \(p1.month) 月", "\(a) last year", lang) : a
        }
        if p1.year < year && p2.year < year {
            return L("去年 \(p1.month) 月到 \(p2.month) 月", "\(a) to \(b) last year", lang)
        }
        if p1.year < year {
            return L("去年 \(p1.month) 月到 \(p2.month) 月", "\(a) last year to \(b)", lang)
        }
        return L("\(p1.month) 月到 \(p2.month) 月", "\(a) to \(b)", lang)
    }

    @MainActor
    static func load(context: ModelContext, mode: TrendShareMode, excludeFixed: Bool,
                     now: Date = StreetClock.now(), billingDay: Int = StreetSettings.billingDay,
                     home: String = StreetSettings.homeCurrency, lang: String = AppLanguage.current) -> TrendPageModel {
        let code = LedgerReceipt.code(home)
        let natural = PeriodEngine.isNaturalMonth(billingDay)
        let periods = TrendData.periods(now: now, billingDay: billingDay)
        let receipts: [LedgerReceipt]
        if let first = periods.first, let last = periods.last {
            receipts = LedgerData.receipts(from: first.range.lowerBound, to: last.range.upperBound, context: context)
        } else {
            receipts = []
        }
        let (bars, summary) = TrendData.bars(receipts, periods: periods, currency: code)
        let items = bars.map { b in
            STBarItem(month: barLabel(b.period.key, natural: natural, lang: lang), value: max(0, b.total),
                      label: b.labeled ? LedgerFormat.whole(b.total, code) : nil,
                      on: b.period.isCurrent, part: b.period.isCurrent)
        }
        let current = periods.last
        let previous = periods.count >= 2 ? periods[periods.count - 2] : nil
        let curLabel = current.map { PeriodEngine.label($0.key, lang: lang) } ?? ""
        let prevLabel = previous.map { PeriodEngine.label($0.key, lang: lang) } ?? ""

        // 黑块
        var side = natural ? L("平均一个月", "a month on average", lang) : L("平均一期", "a period on average", lang)
        if let f = summary.firstIndex, let l = summary.lastIndex {
            side += "\n" + rangeText(first: periods[f], last: periods[l], natural: natural, now: now, lang: lang)
        }
        var capL: String?
        if let maxI = summary.maxIndex, let minI = summary.minIndex {
            let ml = PeriodEngine.label(periods[maxI].key, lang: lang), nl = PeriodEngine.label(periods[minI].key, lang: lang)
            let mv = LedgerFormat.whole(bars[maxI].total, code), nv = LedgerFormat.whole(bars[minI].total, code)
            capL = L("最多 \(ml) \(mv) · 最少 \(nl) \(nv)", "Most \(ml) \(mv) · least \(nl) \(nv)", lang)
        }
        var capR: String?
        if let cur = bars.last, cur.period.isCurrent {
            let v = LedgerFormat.whole(cur.total, code)
            capR = L("\(curLabel)到今天 \(v)", "\(curLabel) to date \(v)", lang)
        }

        // 占比
        // 「到今天」= 这一期里已经记下的全部（和柱子、黑块「11 月到今天 £2,098」、街上的「本月」同一个数；不在 now 截断 ——
        // 夹具今天 12:40 / 13:30 的小票晚于钉死的 09:41，截了就成 £2,053）。
        let range: Range<Date>? = mode == .full ? previous?.range : current?.range
        let shares = range.map {
            TrendData.shares(receipts, in: $0, currency: code, shops: LedgerData.shopInfos(context: context, lang: lang),
                             excludeFixed: excludeFixed, fixedName: LedgerData.fixedName(lang: lang))
        } ?? []
        let shareTotal = MoneyRounding.displaySum(shares.map(\.total), times: 1, to: code)
        let shareLabel = mode == .full ? prevLabel : curLabel
        let sharesN = shares.count
        let shopsEN = sharesN == 1 ? "1 shop" : "\(sharesN) shops"
        let symbol = LedgerFormat.symbol(code).trimmingCharacters(in: .whitespaces)

        let filters: [STFilterItem] = [
            .label(L("占比", "Shares", lang)),
            .chip(natural ? L("\(prevLabel) · 整月", "\(prevLabel) · full month", lang)
                          : L("\(prevLabel) · 整期", "\(prevLabel) · full period", lang), id: fullID),
            .chip(L("\(curLabel) · 到今天", "\(curLabel) · to date", lang), id: currentID),
            .chip(L("不算房子订阅", "Without home + subs", lang), id: noFixedID),
        ]
        let note = natural
            ? L("占比按收完摊的整月算，本月还没过完先看 \(prevLabel)。房子和订阅占一大半是正常的，想看剩下的怎么分点「不算房子订阅」。",
                "Shares use full months only; this month isn’t over, so this is \(prevLabel). Home and subs taking more than half is normal; tap “without home + subs” to see how the rest splits.", lang)
            : L("占比按收完摊的整期算，本期还没过完先看 \(prevLabel)。房子和订阅占一大半是正常的，想看剩下的怎么分点「不算房子订阅」。",
                "Shares use full periods only; this one isn’t over, so this is the \(prevLabel). Home and subs taking more than half is normal; tap “without home + subs” to see how the rest splits.", lang)

        return TrendPageModel(
            natural: natural, currency: code,
            title: PeriodEngine.trendLabel(billingDay: billingDay, lang: lang),
            blockKey: natural ? L("TREND · 12 个月", "TREND · 12 MONTHS", lang) : L("TREND · 12 期", "TREND · 12 PERIODS", lang),
            blockTag: L("不含进账 · 不含金库", "No income · no vault", lang),
            big: summary.average.map { LedgerFormat.whole($0, code) } ?? "—",
            bigPlaceholder: summary.average == nil,
            side: side, capL: capL, capR: capR,
            barsTitle: natural ? L("每月花了多少 · \(symbol)", "Spent per month · \(symbol)", lang)
                               : L("每期花了多少 · \(symbol)", "Spent per period · \(symbol)", lang),
            barsRight: natural ? L("黑 = 收完摊的整月 · 斜纹 = 这个月还没过完", "Black = full month · stripes = in progress", lang)
                               : L("黑 = 收完摊的整期 · 斜纹 = 这期还没过完", "Black = full period · stripes = in progress", lang),
            bars: items, barKeys: periods.map(\.key), filters: filters,
            shareTitle: L("按店 · \(shareLabel) · \(LedgerFormat.whole(shareTotal, code))",
                          "By shop · \(shareLabel) · \(LedgerFormat.whole(shareTotal, code))", lang),
            shareRight: L("\(sharesN) 家 · 按大小排", "\(shopsEN) · largest first", lang),
            shares: shares, note: note)
    }
}
