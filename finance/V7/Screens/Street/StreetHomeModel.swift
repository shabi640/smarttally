//
//  StreetHomeModel.swift
//  finance · v7 屏幕组 U1（街区）—— 01 看看派 / 02 规划派 / 03 22:10 / 05 第一天 / 49 到日子了 / 25 另一条街：要画的全部东西
//
//  同一个 `StreetHome`，状态全由数据决定（UI-SPEC §3.8）：有没有 PowerPlan（02）、22:00–24:00 今天收没收（03）、库里有没有小票（05）、
//  先问我的账单到没到日子（49）、看的是不是主币种那条街（25）。这里把引擎读出来、拼成字，视图只管摆。
//  纯数据（Equatable），单测直接比字。数字全部来自引擎：StreetEngine / PowerEngine / DayCloseEngine / StampEngine / ItemsEngine /
//  BillsEngine / StickerEngine / PeriodEngine（+ 本目录 `StreetEngine+Street.swift` 补的几个读口）。
//
//  摆放顺序照 screens.html `home()`：页眉 → [胶囊] → 今天块 → [电力条] → [到日子纸条] → 街（天上 · 店 · 牌子）
//  → [第一天：掌柜一句 + 怎么玩] → [昨天没收摊 / 保修 / 东西到了 纸条] → 今天的小票 → 昨天。
//

import Foundation
import SwiftData

struct StreetHomeModel: Equatable {

    /// 掌柜贴的纸条。
    struct Note: Identifiable, Equatable {
        enum Action: Equatable {
            case closeDay(String)       // 「收摊 11.23」
            case dueBill(UUID)          // 「打这张」→ .dueBill
            case warranty(UUID)         // 「看看」→ .warranty
            case hang(String)           // 「挂上」→ ItemsEngine.hang
        }
        var id: String
        var small: String
        var text: STStripPart
        var button: String
        var icon: String?
        var action: Action
    }

    /// 今天块。
    struct Today: Equatable {
        var big: String
        var placeholder: Bool
        var n: String
        var stampsLine: String
        var stamps: Int
        var tag: StreetCopy.TodayTag
        var capL: STStripPart
        var capR: STStripPart?
        /// 晚上的大钮（nil = 不出）。
        var button: String?
    }

    /// 电力条（有 PowerPlan 才有）。
    struct Power: Equatable {
        var on: Int
        var pace: String
        var state: STPowerBar.State
        var capL: STStripPart
        var capR: STStripPart
    }

    /// 「今天的小票」/「昨天」那一节。
    struct Section: Equatable {
        var title: String
        var right: String
        /// 右边那句点了去哪天的路线（只有主街的今天给）。
        var routeDayKey: String?
        var head: String
        var headR: String
        var rows: [STReceiptRowModel]
        var totalLabel: String
        var totalValue: String
        var stamp: String?
    }

    var currency: String
    var isHome: Bool
    /// 今天（日历日，F1：过了 0 点就是新的一天）。
    var todayKey: String
    var yesterdayKey: String
    var isFirstDay: Bool
    /// 页眉副标题从全到简（页面取第一种放得下的）；`headerSub` = 最全那句。
    var headerSubs: [String]
    var headerSub: String { headerSubs[0] }
    var stampCount: Int
    var stampBars: Int
    var streets: [STStreetItem]
    var today: Today
    var power: Power?
    var notesBeforeStreet: [Note]
    var notesAfterStreet: [Note]
    var shops: [STShopFrontModel]
    var decorations: STStreetDecorations
    /// 进页面时街要滚到哪家（49：到日子的那家）。
    var focusShopID: String?
    var todaySection: Section?
    var yesterdaySection: Section?
    /// 掌柜条的占位字（三天没开门 / 日元街的例句）；nil = 平常那句。
    var keeperHint: String?

    static let bankShopID = "bank"
}

// MARK: - 读

extension StreetHomeModel {

    /// - Parameters:
    ///   - currency: 看哪条街；nil = 主币种（街区根页）。
    ///   - rate: 「1 这个币种 = 多少主币种」（只有别的街用，「≈」）；nil = 没有汇率，不写 ≈。
    static func load(currency requested: String?, context: ModelContext,
                     lang: String = AppLanguage.current, rate: Double? = nil) -> StreetHomeModel {
        let home = StreetMoney.normalized(StreetSettings.homeCurrency)
        let cur = StreetMoney.normalized(requested ?? home)
        let isHome = cur == home
        let now = StreetClock.now()
        let cal = StreetClock.calendar
        let todayKey = DayCloseEngine.currentDayKey(at: now)
        let todayDate = StreetClock.date(fromDayKey: todayKey) ?? StreetClock.startOfDay(now)
        let yesterdayDate = cal.date(byAdding: .day, value: -1, to: todayDate) ?? todayDate
        let yesterdayKey = StreetClock.dayKey(yesterdayDate)
        let isFirstDay = isHome && StreetEngine.allReceiptCount(context: context) == 0
        let todayClosed = DayCloseEngine.dayClose(dayKey: todayKey, context: context) != nil
        let closeTime = DayCloseEngine.isCloseTime(now)
        let showsButton = StreetCopy.showsCloseButton(todayClosed: todayClosed, isCloseTime: closeTime)
        let mdw = StreetDates.mdWeekday(todayDate)
        let totals = isHome ? nil : StreetEngine.streetTotals(currency: cur, context: context)
        let symbol = StreetMoney.symbol(cur).trimmingCharacters(in: .whitespaces)

        // 页眉
        let headerSubs: [String]
        if showsButton {
            headerSubs = StreetCopy.headerNightVariants(mdw, time: StreetDates.hm(now), lang: lang)
        } else if isHome {
            headerSubs = [StreetCopy.headerDay(mdw, dayIndex: PeriodEngine.dayIndex(todayDate), lang: lang)]
        } else {
            headerSubs = [StreetCopy.headerDay(mdw, dayIndex: max(totals?.days ?? 0, 1), lang: lang)]
        }

        // 胶囊（≥ 2 条街才有）。别的币种的街只在「这一期里有小票」时摆上来（出门那几周）：25 屏（10.07 在东京）有胶囊、
        // 01 屏（11.24，日元街的小票都在 10 月）没有 —— 两张稿图同一份数据，只有这样都对得上；过了期的老街从设置「主币种」
        // → 主币种弹层 E5 里的「去日元街」→ A29 进（16b → E5 → 25，U7；1.1 起，所有者 2026-12-05 题 302 B，`HomeCurrencyStreets`）。
        // 在别的街上至少有主街 + 这条。
        let period = PeriodEngine.range(containing: now)
        var codes = StreetEngine.currencies(context: context).filter { code in
            code == home || code == cur
                || !E2Ledger.shopReceipts(from: period.lowerBound, to: period.upperBound, currency: code, context: context).isEmpty
        }
        if !codes.contains(cur) { codes.append(cur) }
        let streets: [STStreetItem] = codes.count < 2 ? [] : codes.map { code in
            let since = code == home ? nil
                : StreetEngine.streetTotals(currency: code, context: context).since.map { StreetDates.md($0) }
            let forms = StreetCopy.streetChipForms(code: code, isHome: code == home, since: since, lang: lang)
            return STStreetItem(forms[0], id: code, alt: Array(forms.dropFirst()))
        }

        // 今天块
        let todayRows = StreetEngine.receipts(onDay: todayKey, currency: cur, context: context)
        let todayTotal = MoneyRounding.displaySum(todayRows.map(\.amount), times: 1, to: cur)
        let todayStamps = StreetEngine.stamps(onDay: todayKey, currency: cur, context: context)
        let capL: STStripPart
        var capR: STStripPart?
        if isFirstDay {
            capL = STStripPart(StreetCopy.firstDayCap(lang: lang))
            capR = nil
        } else if isHome {
            let month = StreetEngine.month(currency: cur, context: context)
            capL = STStripPart(StreetCopy.monthLine(total: StreetMoney.whole(month.total, cur),
                                                    delta: month.deltaVsLastSamePeriod.map { StreetMoney.signedWhole($0, cur) },
                                                    naturalMonth: PeriodEngine.isNaturalMonth(StreetSettings.billingDay),
                                                    lang: lang))
            let days = DayCloseEngine.closedDaysThisPeriod(context: context)
            capR = STStripPart(StreetCopy.closedDaysLine(closed: days.closed, elapsed: days.elapsed, lang: lang))
        } else {
            let t = totals ?? (since: nil, days: 0, total: 0, count: 0)
            capL = STStripPart(StreetCopy.streetLine(days: t.days, total: StreetMoney.whole(t.total, cur), count: t.count, lang: lang))
            capR = rate.map { STStripPart(StreetCopy.approxLine(StreetMoney.approx(t.total * $0, home), lang: lang)) }
        }
        let today = Today(big: todayRows.isEmpty ? StreetMoney.whole(0, cur) : StreetMoney.exact(todayTotal, cur),
                          placeholder: todayRows.isEmpty,
                          n: StreetCopy.receiptsLine(todayRows.count, lang: lang),
                          stampsLine: StreetCopy.stampsLine(todayStamps, lang: lang),
                          stamps: todayStamps,
                          tag: StreetCopy.todayTag(isFirstDay: isFirstDay, todayClosed: todayClosed, isCloseTime: closeTime),
                          capL: capL, capR: capR,
                          button: showsButton ? StreetCopy.closeButton(lang: lang) : nil)

        // 电力条（只在电力那个币种的街上）
        var power: Power?
        if let s = PowerEngine.status(context: context), StreetMoney.normalized(s.currencyCode.isEmpty ? home : s.currencyCode) == cur {
            let left = StreetMoney.whole(max(0, s.left), cur)
            let perDay = StreetMoney.whole(s.perDayLeft, cur)
            power = Power(on: s.segmentsOn, pace: s.paceLabel(lang: lang), state: powerState(s.state),
                          capL: STStripPart(StreetCopy.powerLeft(left: left, of: StreetMoney.bare(s.amount, cur, decimals: 0), lang: lang),
                                            bold: [left]),
                          capR: STStripPart(StreetCopy.powerDays(days: s.daysLeft, perDay: perDay, lang: lang), bold: [perDay]))
        }

        // 到日子的纸条（先问我的账单，这个币种）
        let dues = BillsEngine.dueNotes(context: context).filter { StreetMoney.normalized($0.bill.currency) == cur }
        var before: [Note] = []
        // 纸条文案统一走 U9 的 BillCopy（49 屏与 50 屏同一份口径；总控 11-09 按 U9-NOTES ② 换）
        if let c = BillCopy.dueNotesText(dues, lang: lang), let first = dues.first {
            before.append(Note(id: dues.count == 1 ? "due-\(first.bill.id.uuidString)" : "due-many", small: c.small, text: c.text,
                               button: c.button, icon: "bolt", action: .dueBill(first.bill.id)))
        }

        // 街
        let tiles = StreetEngine.shops(currency: cur, context: context)
        let bills = BillsEngine.all(context: context).filter {
            !BillsEngine.isIncome($0) && $0.isActive && StreetMoney.normalized($0.currency) == cur
        }
        let states = ItemsEngine.states(context: context)
        let neonOwned = states["neonOpen"]?.ownedAt != nil
        let firstLitID = tiles.first { $0.state == .lit }?.id
        var shops: [STShopFrontModel] = tiles.map { tile in
            shopModel(tile, bills: bills, dues: dues, neon: neonOwned && tile.id == firstLitID, lang: lang)
        }
        shops.append(bankModel(StreetEngine.bank(currency: cur, context: context), currency: cur, lang: lang))
        let focus = tiles.first { $0.dueBillCount > 0 }.map { $0.id.uuidString }

        // 街上的东西
        let hanging = ItemsEngine.hanging(context: context, now: now)
        // 天上那串只挂在主街（第一天也不挂 —— 05 稿图）：它是主街这个月的进度；25 日元街稿图没有天上那串，
        // 而且回看别的月份时那件的段数是「现在」的，挂上去反而对不上那个月。
        var sky: STStreetDecorations.Sky?
        if isHome, !isFirstDay, let item = hanging[.sky] {
            let month = cal.component(.month, from: now)
            if item.id == ItemsEngine.currentSeasonal(now: now).id {
                let lit = ItemsEngine.seasonal(monthKey: ItemsEngine.monthKey(now), context: context).lit
                sky = .init(lit: lit, of: 4, label: StreetCopy.skyLabel(month: month, name: item.name(lang: lang), lit: lit, lang: lang))
            } else {
                sky = .init(lit: 4, of: 4, label: StreetCopy.skyLabel(month: item.seasonalMonth ?? month, name: item.name(lang: lang),
                                                                     lit: nil, lang: lang))
            }
        }
        let plaque: [String]
        if isHome {
            let since = StreetEngine.since(context: context)
            let collected = ItemsEngine.collected(context: context, now: now)
            let owned = states.values.filter { $0.ownedAt != nil }.count
            plaque = StreetCopy.plaque(since: StreetDates.md(since.date), days: since.days, firstDay: isFirstDay,
                                       receipts: StreetEngine.allReceiptCount(context: context),
                                       seals: StampEngine.sealCount(context: context),
                                       have: isFirstDay ? owned : collected.have, total: collected.total, lang: lang)
        } else {
            let t = totals ?? (since: nil, days: 0, total: 0, count: 0)
            plaque = StreetCopy.plaqueForeign(symbol: symbol, name: StreetCopy.currencyName(cur),
                                              since: StreetDates.md(t.since ?? todayDate), days: t.days, receipts: t.count,
                                              seals: StreetEngine.seals(onDays: StreetEngine.receiptDays(currency: cur, context: context),
                                                                        context: context),
                                              homeSymbol: StreetMoney.symbol(home).trimmingCharacters(in: .whitespaces),
                                              homeName: StreetCopy.currencyName(home), lang: lang)
        }
        let lamp = hanging[.lamp].map { lampStyle($0.id) }
        let decorations = STStreetDecorations(lamps: lamp == nil ? [] : [1, 4], lampStyle: lamp ?? .classic, lampsLit: true,
                                              bench: hanging[.groundLeft]?.id == "bench", benchAt: 2,
                                              post: hanging[.groundRight]?.id == "postbox", postAt: 3,
                                              sky: sky, plaque: plaque, window: hanging[.window]?.iconName)

        // 街后面的纸条：昨天没收摊（所有街：收摊是一天一收）→ 保修快到期（主街）
        var after: [Note] = []
        if let y = DayCloseEngine.unclosedYesterday(context: context), let yDate = StreetClock.date(fromDayKey: y.dayKey) {
            let summary = DayCloseEngine.daySummary(dayKey: y.dayKey, context: context)
            let money = summary.totals.isEmpty ? StreetMoney.whole(0, home)
                : summary.totals.map { StreetMoney.exact($0.total, $0.currency) }.joined(separator: " · ")
            let c = StreetCopy.yesterdayNote(day: StreetDates.md(yDate), count: y.count, totals: money, lang: lang)
            after.append(Note(id: "yesterday-\(y.dayKey)", small: c.small, text: c.text, button: c.button, icon: "seal",
                              action: .closeDay(y.dayKey)))
        }
        if isHome {
            for w in StickerEngine.dueReminders(context: context, now: now) {
                let c = StreetCopy.warrantyNote(name: w.name, daysLeft: StickerEngine.daysLeft(w, now: now), lang: lang)
                after.append(Note(id: "warranty-\(w.id.uuidString)", small: c.small, text: c.text, button: c.button,
                                  icon: nil, action: .warranty(w.id)))
            }
        }

        // 今天的小票 / 昨天
        let periodAmounts = isHome
            ? E2Ledger.shopReceipts(from: period.lowerBound, to: period.upperBound, currency: cur, context: context).map(\.amount)
            : []
        func rows(_ txs: [Transaction]) -> [STReceiptRowModel] {
            txs.map { tx in
                let shop = ShopNaming.displayName(canonical: tx.category, lang: lang)
                let refund = tx.amount < 0
                let big = StreetCopy.isBig(amount: tx.amount, isHomeCurrency: isHome,
                                           isBill: (tx.source ?? "").hasPrefix("bill"), periodAmounts: periodAmounts)
                let approx = isHome ? nil : rate.map { StreetMoney.approx(abs(tx.amount) * $0, home) }
                return STReceiptRowModel(id: tx.id.uuidString, tm: StreetDates.hm(tx.date),
                                         n: tx.merchant.isEmpty ? shop : tx.merchant,
                                         s: StreetCopy.rowSubtitle(shop: shop, note: tx.note, big: big, refund: refund,
                                                                   approx: approx, lang: lang),
                                         amount: StreetMoney.bare(tx.amount, cur),
                                         kind: refund ? .income : (big ? .big : .normal),
                                         tag: tx.isLateEntry ? StreetCopy.lateTag(lang: lang) : nil)
            }
        }
        var todaySection: Section?
        if let last = todayRows.last {
            todaySection = Section(title: StreetCopy.todaySectionTitle(lang: lang),
                                   right: StreetCopy.todaySectionRight(count: todayRows.count, symbol: isHome ? nil : symbol, lang: lang),
                                   routeDayKey: isHome ? todayKey : nil,
                                   head: StreetCopy.receiptHead(day: StreetDates.md(todayDate), currency: isHome ? nil : cur),
                                   headR: StreetCopy.receiptNumber(StreetEngine.receiptOrdinal(upTo: last.date, context: context)),
                                   rows: rows(todayRows), totalLabel: "TOTAL",
                                   totalValue: StreetMoney.exact(todayTotal, cur),
                                   stamp: todayClosed ? StreetCopy.sealedStamp(lang: lang) : nil)
        }
        var yesterdaySection: Section?
        let yRows = StreetEngine.receipts(onDay: yesterdayKey, currency: cur, context: context)
        if let last = yRows.last {
            let closed = DayCloseEngine.dayClose(dayKey: yesterdayKey, context: context) != nil
            yesterdaySection = Section(title: StreetCopy.yesterdaySectionTitle(lang: lang),
                                       right: StreetCopy.yesterdaySectionRight(count: yRows.count, closed: closed, lang: lang),
                                       routeDayKey: nil,
                                       head: StreetCopy.receiptHead(day: StreetDates.md(yesterdayDate), currency: isHome ? nil : cur),
                                       headR: StreetCopy.receiptNumber(StreetEngine.receiptOrdinal(upTo: last.date, context: context)),
                                       rows: rows(yRows), totalLabel: "TOTAL",
                                       totalValue: StreetMoney.exact(MoneyRounding.displaySum(yRows.map(\.amount), times: 1, to: cur), cur),
                                       stamp: closed ? StreetCopy.sealedStamp(lang: lang) : nil)
        }

        // 掌柜条
        var keeperHint: String?
        if isHome, !isFirstDay, todayRows.isEmpty, let last = StreetEngine.lastReceiptDay(before: todayKey, context: context),
           let lastDate = StreetClock.date(fromDayKey: last) {
            keeperHint = StreetCopy.idleHint(days: PeriodEngine.days(from: lastDate, to: todayDate), lang: lang)
        } else if !isHome {
            keeperHint = foreignPlaceholder(cur, lang: lang)
        }

        return StreetHomeModel(currency: cur, isHome: isHome, todayKey: todayKey, yesterdayKey: yesterdayKey,
                               isFirstDay: isFirstDay, headerSubs: headerSubs,
                               stampCount: StampEngine.stampCount(context: context),
                               stampBars: ItemsEngine.stampBars(context: context),
                               streets: streets, today: today, power: power,
                               notesBeforeStreet: before, notesAfterStreet: after,
                               shops: shops, decorations: decorations, focusShopID: focus,
                               todaySection: todaySection, yesterdaySection: yesterdaySection, keeperHint: keeperHint)
    }

    // MARK: - 小件

    /// 一家店 → 店面（STShopFront 的模型）。
    static func shopModel(_ tile: StreetEngine.ShopTile, bills: [RecurringTemplate], dues: [DueNote],
                          neon: Bool, lang: String) -> STShopFrontModel {
        let shop = tile.category
        let key = E2Ledger.foldKey(shop.name)
        let cur = tile.currencyCode.isEmpty ? StreetMoney.normalized(StreetSettings.homeCurrency) : tile.currencyCode
        let mine = bills.filter { E2Ledger.foldKey($0.categoryName ?? "") == key }
        let due = dues.first { E2Ledger.foldKey($0.bill.categoryName ?? "") == key }

        var state: STShopState
        switch tile.state {
        case .lit: state = .lit
        case .normal: state = .normal
        case .dim, .closed: state = .dim
        case .out: state = .out
        }
        if state != .out, tile.limitState == .low { state = .low }
        if tile.isFixed, state == .normal || state == .dim { state = .fixed }

        let times: StreetCopy.ShopTimes
        if let due {
            times = .dueToday(bill: due.bill.note?.isEmpty == false ? (due.bill.note ?? "") : due.bill.merchant)
        } else if tile.isFixed, let main = mine.sorted(by: { a, b in
            a.askFirst != b.askFirst ? !a.askFirst : abs(a.amount) > abs(b.amount)
        }).first {
            times = main.askFirst ? .fixedAskMe(day: anchorDay(main)) : .fixedAuto(day: anchorDay(main))
        } else if tile.visits > 0 {
            times = .visits(tile.visits, userShop: shop.isUserCreated)
        } else if tile.monthTotal == 0, ["home", "sub"].contains(shop.systemKey ?? "") {
            times = .setIfYouLike
        } else if tile.monthTotal == 0 {
            times = .notYet
        } else {
            times = .visits(tile.visits, userShop: shop.isUserCreated)
        }

        // 固定账单的店金额上千时稿图不带符号（01 / 49「房子 1,200」，对比「订阅 £16」「钱庄 £2,150」）
        let amount = tile.isFixed && abs(tile.monthTotal) >= 1000
            ? StreetMoney.bare(tile.monthTotal, cur, decimals: 0) : StreetMoney.whole(tile.monthTotal, cur)

        let flag: String?
        let flagStyle: STTag.Style
        if tile.dueBillCount > 0 || due != nil {
            flag = StreetCopy.flagDue(lang: lang); flagStyle = .orange
        } else if tile.isFixed {
            flag = StreetCopy.flagFixed(lang: lang); flagStyle = .paper
        } else {
            flag = nil; flagStyle = .paper
        }

        return STShopFrontModel(id: tile.id.uuidString, icon: shop.iconName,
                                name: ShopNaming.displayName(shop, lang: lang),
                                amount: amount, times: times.text(lang: lang), timesShort: times.shortText(lang: lang), state: state,
                                flag: flag, flagStyle: flagStyle, neon: neon,
                                left: tile.left.map { StreetCopy.shopLeft(StreetMoney.whole(max(0, $0), cur), lang: lang) })
    }

    /// 街尾的钱庄（不是店：E2 不画它，这里补一块固定招牌）。
    static func bankModel(_ bank: StreetEngine.BankSummary, currency cur: String, lang: String) -> STShopFrontModel {
        let has = bank.vault != 0 || bank.income != 0 || bank.owedToMe != 0 || bank.iOwe != 0
        guard has else {
            return STShopFrontModel(id: bankShopID, icon: "swap", name: StreetCopy.bankName(lang: lang),
                                    amount: StreetMoney.whole(0, cur), times: StreetCopy.bankEmpty(lang: lang), state: .dim)
        }
        return STShopFrontModel(id: bankShopID, icon: "swap", name: StreetCopy.bankName(lang: lang),
                                amount: StreetMoney.whole(bank.vault, cur),
                                times: StreetCopy.bankTimes(income: StreetMoney.whole(bank.income, cur), lang: lang),
                                state: .normal, flag: StreetCopy.bankFlag(lang: lang), flagStyle: .paper,
                                left: StreetCopy.bankLeft(owed: bank.owedToMe, iOwe: bank.iOwe, currency: cur, lang: lang))
    }

    static func powerState(_ s: PowerEngine.PowerStatus.State) -> STPowerBar.State {
        switch s {
        case .normal: return .normal
        case .low: return .low
        case .out: return .out
        }
    }

    /// 路灯位挂的那件 → 路灯样式（目录图标 lampC / lampG / lampB / lampN / lampH）。
    static func lampStyle(_ itemID: String) -> STLamp.Style {
        switch itemID {
        case "lampG": return .gas
        case "lampB": return .globe
        case "lampN": return .neon
        case "lampH": return .hanging
        default: return .classic
        }
    }

    /// 账单每月几号（1.0 建的模板 anchorDay 可能是 0：退回下一张的日号）。
    static func anchorDay(_ bill: RecurringTemplate) -> Int {
        bill.anchorDay > 0 ? bill.anchorDay : StreetClock.calendar.component(.day, from: bill.nextDueDate)
    }

    /// 另一条街掌柜条的例句（N-NOTES ②「25 的占位字」：日元街「跟掌柜说一句：一兰 1180」）；别的币种不换。
    static func foreignPlaceholder(_ code: String, lang: String) -> String? {
        switch code {
        case "JPY": return L("跟掌柜说一句：一兰 1180", "Tell the Keeper: Ichiran 1180", lang)
        default: return nil
        }
    }
}
