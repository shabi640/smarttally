//
//  LedgerHomeModel.swift
//  finance · v7 屏幕组 U4（10 账本 / 63 结账日 20 号的账本：取数）
//
//  页面每次重画时从库里取一遍（一期的小票、一整期的收摊状态、架上的月结单、抽屉上的三个数），拼成纯值交给视图。
//  读库全部走引擎：`PeriodEngine`（期 / 第几天 / 标签）、`DayCloseEngine.statuses / closedDaysThisPeriod`、`StampEngine.sealCount(in:)`、
//  `PowerEngine.status`、`StatementEngine.statements`、`StickerEngine.shoeboxSummary / warranties / timeLeft`、`ItemsEngine.seasonal`；
//  小票只读（`PeriodEngine.allReceipts` + 一次按 `source == "bill"` 的取数），⛔ 视图里不写库。
//

import Foundation
import SwiftData

// MARK: - 共用的取数

enum LedgerData {

    /// `[from, to)` 里的全部小票（任何档位），按时间升序 → 值类型。
    static func receipts(from: Date, to: Date, context: ModelContext) -> [LedgerReceipt] {
        PeriodEngine.allReceipts(from: from, to: to, context: context).map(LedgerReceipt.init)
    }

    /// 库里全部店（含关掉的）→ 占比 / 长小票要的几格。
    static func shopInfos(context: ModelContext, lang: String) -> [TrendData.ShopInfo] {
        let rows = (try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []
        return rows.map { TrendData.ShopInfo(name: $0.name, systemKey: $0.systemKey,
                                             displayName: ShopNaming.displayName($0, lang: lang)) }
    }

    /// 店名折叠键 → 按店额度（主币种）。
    static func limits(context: ModelContext) -> [String: Double] {
        let rows = (try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []
        var out: [String: Double] = [:]
        for r in rows { if let l = r.monthlyLimit, l > 0 { out[TransactionManager.categoryFoldKey(r.name)] = l } }
        return out
    }

    /// 店名 → 店的 id（11 屏按店一行 → 12 / 13）。找不到 nil。
    static func shopID(named name: String, context: ModelContext) -> UUID? {
        let key = TransactionManager.categoryFoldKey(name)
        let rows = (try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []
        return rows.first { TransactionManager.categoryFoldKey($0.name) == key }?.id
    }

    /// 全部固定账单自动打的小票（`source == "bill"`，算进花掉的）—— 反推月结单的电力口径用（见 StatementLogic 文件头）。
    static func billReceipts(context: ModelContext) -> [LedgerReceipt] {
        let bill: String? = ReceiptSource.bill
        let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.source == bill })
        return ((try? context.fetch(descriptor)) ?? []).map(LedgerReceipt.init).filter(\.counts)
    }

    /// 一张月结单那一期里固定账单打的小票合计（那张的币种）。
    static func billTotal(_ bills: [LedgerReceipt], start: Date, end: Date, currency: String) -> Double {
        let code = LedgerReceipt.code(currency)
        let rows = bills.filter { $0.currency == code && $0.date >= start && $0.date < end }
        return MoneyRounding.displaySum(rows.map(\.amount), times: 1, to: code)
    }

    /// 「房子 · 订阅」/ "Home · Subs"（51 屏占比里并成一份时的名字）。
    static func fixedName(lang: String) -> String {
        let names = TrendData.fixedKeys.sorted { $0 == "home" && $1 != "home" }
            .compactMap { DefaultShops.shop(systemKey: $0) }
            .map { lang.hasPrefix("zh") ? $0.zh : $0.canonicalName }
        return names.joined(separator: " · ")
    }

    /// 架上一张月结单 → 卡片要的字（10 / 63 屏）。
    /// 架上全部月结单：主币种的走 `StatementEngine.statements`，再并上别的币种的；新的期在前，同一期主币种在前、其余按币种码。
    static func shelf(context: ModelContext, home: String) -> [MonthStatement] {
        let homeRows = StatementEngine.statements(currency: home, context: context)
        let all = (try? context.fetch(FetchDescriptor<MonthStatement>())) ?? []
        let others = all.filter { LedgerReceipt.code($0.currencyCode) != home }
        return (homeRows + others).sorted { a, b in
            if a.periodStart != b.periodStart { return a.periodStart > b.periodStart }
            let ah = LedgerReceipt.code(a.currencyCode) == home, bh = LedgerReceipt.code(b.currencyCode) == home
            if ah != bh { return ah }
            return a.currencyCode < b.currencyCode
        }
    }

    static func card(_ s: MonthStatement, bills: [LedgerReceipt], isHome: Bool = true,
                     context: ModelContext, lang: String) -> LedgerHomeModel.Card {
        let natural = PeriodEngine.parse(s.periodKey)?.naturalMonth ?? true
        let lastDay = PeriodEngine.monthDot(s.periodEnd.addingTimeInterval(-1))
        let left = StatementLogic.powerLeft(total: s.total,
                                            billTotal: billTotal(bills, start: s.periodStart, end: s.periodEnd, currency: s.currencyCode),
                                            powerAmount: s.powerAmount, currency: s.currencyCode)
        var item: (zh: String, en: String, lit: Int)?
        if natural && isHome {
            let seasonal = ItemsEngine.seasonal(monthKey: s.periodKey, context: context)
            item = (seasonal.item.nameZh, seasonal.item.nameEn, seasonal.lit)
        }
        return LedgerHomeModel.Card(
            id: s.id, periodKey: s.periodKey, currency: s.currencyCode,
            month: isHome ? PeriodEngine.label(s.periodKey, lang: lang)
                          : "\(PeriodEngine.label(s.periodKey, lang: lang)) · \(LedgerFormat.symbol(s.currencyCode).trimmingCharacters(in: .whitespaces))",
            sub: StatementLogic.cardSub(natural: natural, days: s.daysInPeriod, count: s.receiptCount,
                                        closed: s.closedDays, isFull: s.isFull, lastDay: lastDay, lang: lang),
            total: LedgerFormat.whole(s.total, s.currencyCode),
            note: StatementLogic.cardNote(natural: natural, remark: s.remark, powerLeft: left, isHeld: s.isHeld,
                                          item: item, currency: s.currencyCode, lang: lang),
            full: s.isFull, held: s.isHeld)
    }
}

// MARK: - 10 / 63 屏

struct LedgerHomeModel {

    struct Card: Identifiable, Hashable {
        var id: UUID
        var periodKey: String
        var currency: String
        var month: String
        var sub: String
        var total: String
        var note: String
        var full: Bool
        var held: Bool
    }

    /// 点一格就地展开的那一天。
    struct Day: Hashable {
        var dayKey: String
        var date: Date
        var state: LedgerDayState
        var isToday: Bool
        /// 那天算进花掉的小票（时间升序）
        var receipts: [LedgerReceipt]
        var total: Double
        var currency: String
        var threshold: Double?
    }

    var periodKey: String
    var natural: Bool
    var home: String
    /// 副标题从全到简（页面取第一种放得下的；`headerSub` = 最全那句）
    var headerSubs: [String]
    var headerSub: String { headerSubs.first ?? "" }
    var wall: [STWallDay]
    var days: [Day]
    var strip: [STStripPart]
    var trendTitle: String
    var trendSmall: String
    var shoeboxSmall: String
    var warrantySmall: String
    var shelfTitle: String
    var shelfCount: String
    var cards: [Card]

    func day(_ key: String) -> Day? { days.first { $0.dayKey == key } }

    @MainActor
    static func load(context: ModelContext, now: Date = StreetClock.now(),
                     billingDay: Int = StreetSettings.billingDay,
                     home: String = StreetSettings.homeCurrency,
                     lang: String = AppLanguage.current) -> LedgerHomeModel {
        let homeCode = LedgerReceipt.code(home)
        let period = PeriodEngine.range(containing: now, billingDay: billingDay)
        let key = PeriodEngine.key(for: now, billingDay: billingDay)
        let natural = PeriodEngine.isNaturalMonth(billingDay)
        let todayKey = StreetClock.dayKey(now)
        var env = PeriodEngine.Env.current
        env.now = now
        env.billingDay = billingDay
        env.homeCurrency = homeCode

        // 墙
        let periodReceipts = LedgerData.receipts(from: period.lowerBound, to: period.upperBound, context: context)
        let byDay = Dictionary(grouping: periodReceipts, by: \.dayKey)
        let thresholds = LedgerWall.bigThresholds(periodReceipts)
        let statuses = DayCloseEngine.statuses(in: period, env: env, context: context)
        var wall: [STWallDay] = []
        var days: [Day] = []
        var biggest: Double = 0
        let firstOpenDay = StreetSettings.firstOpenAt.map { StreetClock.startOfDay($0) }
        for (dayKey, status) in statuses {
            guard let date = StreetClock.date(fromDayKey: dayKey) else { continue }
            let rows = byDay[dayKey] ?? []
            let amount = LedgerWall.dayAmount(rows, home: homeCode)
            if amount.currency == homeCode { biggest = max(biggest, amount.total) }
            let dayOfMonth = StreetClock.calendar.component(.day, from: date)
            let input = LedgerWall.DayInput(
                date: date, dayKey: dayKey,
                state: LedgerWall.adjusted(LedgerDayState(status), date: date, firstOpenDay: firstOpenDay),
                isToday: dayKey == todayKey,
                total: amount.total, currency: amount.currency,
                isBig: LedgerWall.hasBig(rows, currency: amount.currency, thresholds: thresholds),
                isPayday: rows.contains(where: \.isSalary),
                isMonthStart: !natural && dayOfMonth == 1 && date > period.lowerBound)
            wall.append(LedgerWall.cell(input))
            days.append(Day(dayKey: dayKey, date: date, state: input.state, isToday: input.isToday,
                            receipts: rows.filter(\.counts).sorted { $0.date < $1.date },
                            total: amount.total, currency: amount.currency, threshold: thresholds[amount.currency]))
        }

        // 页眉 · 条
        let dayIndex = PeriodEngine.dayIndex(now, billingDay: billingDay)
        let closedInfo = DayCloseEngine.closedDaysThisPeriod(env: env, context: context)
        let seals = StampEngine.sealCount(in: period, context: context)
        let homeSpending = periodReceipts.filter { $0.counts && $0.currency == homeCode }
        let total = MoneyRounding.displaySum(homeSpending.map(\.amount), times: 1, to: homeCode)
        var powerLeft: Double?
        if let p = PowerEngine.status(context: context), LedgerReceipt.code(p.currencyCode) == homeCode {
            powerLeft = p.left
        }
        let strip = LedgerWall.stripParts(natural: natural, dayIndex: dayIndex, total: total, currency: homeCode,
                                          closed: closedInfo.closed,
                                          missed: LedgerWall.missedCount(days.map { ($0.dayKey, $0.state) }, todayKey: todayKey),
                                          powerLeft: powerLeft, biggestDay: biggest, lang: lang)
        let headerSubs = LedgerWall.headerSubVariants(periodKey: key, natural: natural, billingDay: billingDay,
                                                      dayIndex: dayIndex, closed: closedInfo.closed, seals: seals, lang: lang)

        // 抽屉
        let trend = TrendPageModel.average(context: context, now: now, billingDay: billingDay, home: homeCode)
        let trendSmall = trend.map { avg -> String in
            let x = LedgerFormat.whole(avg, homeCode)
            return L("平均 \(x) · 占比", "avg \(x) · shares", lang)
        } ?? L("占比", "shares", lang)
        let shoebox = StickerEngine.shoeboxSummary(taxYear: StickerEngine.currentTaxYear(now: now), context: context, now: now)
        let shoeboxSmall: String
        if shoebox.count == 0 {
            shoeboxSmall = L("还没有贴税的小票", "nothing tagged yet", lang)
        } else {
            let money = shoebox.totals.map { LedgerFormat.whole($0.total, $0.currency) }.joined(separator: " · ")
            shoeboxSmall = L("\(shoebox.count) 张 · \(money)", "\(shoebox.count) · \(money)", lang)
        }
        let warrantySmall = Self.warrantySmall(StickerEngine.warranties(context: context), now: now, lang: lang)

        // 架上的月结单：主币种的（`StatementEngine.statements`）+ 别的币种的（出国那期各币种各一张），新的期在前、同一期主币种在前
        let shelf = LedgerData.shelf(context: context, home: homeCode)
        let bills = shelf.isEmpty ? [] : LedgerData.billReceipts(context: context)
        let cards = shelf.map { LedgerData.card($0, bills: bills, isHome: LedgerReceipt.code($0.currencyCode) == homeCode,
                                                context: context, lang: lang) }

        return LedgerHomeModel(
            periodKey: key, natural: natural, home: homeCode, headerSubs: headerSubs, wall: wall, days: days, strip: strip,
            trendTitle: PeriodEngine.trendLabel(billingDay: billingDay, lang: lang), trendSmall: trendSmall,
            shoeboxSmall: shoeboxSmall, warrantySmall: warrantySmall,
            shelfTitle: natural ? L("往月的月结单", "Past statements", lang) : L("往期的月结单", "Past statements", lang),
            shelfCount: L("架上 \(cards.count) 张", "\(cards.count) on the shelf", lang),
            cards: cards)
    }

    /// 只取一天（底部弹层版 `LedgerDaySheet` 用；不取整页）。坏键 / 还没到的日子 = nil。
    @MainActor
    static func day(_ dayKey: String, context: ModelContext, now: Date = StreetClock.now(),
                    billingDay: Int = StreetSettings.billingDay, home: String = StreetSettings.homeCurrency) -> Day? {
        guard let date = StreetClock.date(fromDayKey: dayKey) else { return nil }
        let homeCode = LedgerReceipt.code(home)
        var env = PeriodEngine.Env.current
        env.now = now
        env.billingDay = billingDay
        env.homeCurrency = homeCode
        let state = LedgerWall.adjusted(LedgerDayState(DayCloseEngine.status(dayKey: dayKey, env: env, context: context)),
                                        date: date, firstOpenDay: StreetSettings.firstOpenAt.map { StreetClock.startOfDay($0) })
        guard state != .future && state != .beforeOpen else { return nil }
        let period = PeriodEngine.range(containing: date, billingDay: billingDay)
        let periodReceipts = LedgerData.receipts(from: period.lowerBound, to: period.upperBound, context: context)
        let rows = periodReceipts.filter { $0.dayKey == dayKey }
        let amount = LedgerWall.dayAmount(rows, home: homeCode)
        return Day(dayKey: dayKey, date: date, state: state, isToday: dayKey == StreetClock.dayKey(now),
                   receipts: rows.filter(\.counts).sorted { $0.date < $1.date },
                   total: amount.total, currency: amount.currency,
                   threshold: LedgerWall.bigThresholds(periodReceipts)[amount.currency])
    }

    /// 保修柜那格的小字「6 件 · 最近 2 个月」/ "6 items · next in 2 mo"。
    static func warrantySmall(_ items: [WarrantyItem], now: Date, lang: String) -> String {
        guard let first = items.first else { return L("还没有登记的", "nothing yet", lang) }
        let n = items.count
        let itemsEN = n == 1 ? "1 item" : "\(n) items"
        let left = StickerEngine.timeLeft(until: first.until, now: now)
        let months = left.years * 12 + left.months
        if months > 0 { return L("\(n) 件 · 最近 \(months) 个月", "\(itemsEN) · next in \(months) mo", lang) }
        if left.days > 0 { return L("\(n) 件 · 最近 \(left.days) 天", "\(itemsEN) · next in \(left.days) days", lang) }
        return L("\(n) 件 · 有一件到期了", "\(itemsEN) · one has expired", lang)
    }
}
