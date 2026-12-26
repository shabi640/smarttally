//
//  SubscriptionFixtures.swift
//  finance · v7 第三轮 · 订阅的契约（单元 S0）· 稿图那几种状态的现成快照
//
//  日子与数照稿图（`design/v7-street/UI-SPEC.md` §3.19 与 §7 的 99–112、122–125）：
//  · 新来的人：11.01 开始首月免费、11.28 提醒、12.01 第一次扣 £2.99（99 / 101 / 103 / 108）；
//  · 订了一阵的人：08.01 开始（首月免费），09.01 / 10.01 / 11.01 各扣 £2.99，一共 £8.97，下次 12.01（104 / 106 / 107 / 125）；
//  · 没扣成：12.01 那笔没扣成，宽限到 12.17（107）；到期：12.01 到期（110 / 111）；
//  · 优惠码 STREET50 = 3 个月每月 £1.49：新来的人 11.01 用码，12.01 · 01.01 各扣 £1.49，02.01 回到 £2.99，提醒 01.29（123）；
//    已经在订的人兑码，12.01 · 01.01 · 02.01 各扣 £1.49，03.01 回到 £2.99，提醒 02.26（125）。
//  稿图没有数的两档（`retry` 过了宽限期、`revoked` 退款）沿用上面那位「订了一阵的人」，多出来的日子是夹具自己定的，写在各自那一段。
//
//  年份：稿图的「现在」是 2026-11-24（`MockupFixture.now`），所以 08–12 月是 2026 年，01–03 月是 2027 年。
//  钟点：每一期都从 09:41 起（稿图状态栏的钟点），日历用 `StreetClock.calendar`（本地时区）。
//  ⛔ 这些是夹具：生产里的快照只来自 StoreKit。
//

import Foundation

/// 现成的几档。名字就是 `-v7Sub` 认的名字。
enum SubscriptionFixture: String, CaseIterable, Hashable, Sendable {
    /// 没订过，价钱取到了，能用首月免费（99）。
    case never
    /// 没订过，连不上 App Store，价钱没取到（99 的 OFFLINE 纸条）。
    case offline
    /// 首月免费中（101 / 103 / 108）。
    case trial
    /// 订阅中（104）。**夹具 / 单测的默认。**
    case active
    /// 已取消，还没到期（106）。
    case cancelled
    /// 没扣成 · 宽限期（107）。
    case grace
    /// 没扣成 · 过了宽限期。
    case retry
    /// 到期了（取消后到期；111 回来的人）。
    case expired
    /// 退款 / 被撤销。
    case revoked
    /// 订阅中 + 优惠码排在下一次续订上（125）。
    case promo
    /// 新来的人用了优惠码刚订上（123）。
    case promoNew = "promo-new"

    /// 启动参数里的名字（不分大小写）。
    init?(launchName: String) {
        let name = launchName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let hit = Self.allCases.first(where: { $0.rawValue.lowercased() == name }) else { return nil }
        self = hit
    }

    /// 这一档的状态。
    var state: SubscriptionState {
        switch self {
        case .never, .offline: return .never
        case .trial: return .trial
        case .active, .promo, .promoNew: return .active
        case .cancelled: return .cancelled
        case .grace: return .gracePeriod
        case .retry: return .billingRetry
        case .expired: return .expired
        case .revoked: return .revoked
        }
    }

    /// 这一档的快照（日子照稿图）。
    var snapshot: SubscriptionSnapshot { SubscriptionFixtures.snapshot(self) }
}

enum SubscriptionFixtures {

    // MARK: 稿图的数

    static let currencyCode = "GBP"
    /// 标准价 £2.99（F8-33）。
    static var price: SubscriptionPrice { money("2.99") }
    /// 首月 £0.00。
    static var free: SubscriptionPrice { money("0") }
    /// STREET50 的优惠价 £1.49。
    static var offerPrice: SubscriptionPrice { money("1.49") }
    static let offerCode = "STREET50"
    static let offerPeriods = 3
    /// 首月免费：免费试用，1 个月 × 1 期。
    static var intro: SubscriptionIntro { SubscriptionIntro(mode: .freeTrial, price: free, unit: .month, value: 1, count: 1) }

    /// 夹具里的钱（英镑；写法同 App 里别处的金额：`STMoney.exact`）。
    static func money(_ text: String) -> SubscriptionPrice {
        let amount = Decimal(string: text) ?? 0
        return money(amount)
    }

    static func money(_ amount: Decimal) -> SubscriptionPrice {
        SubscriptionPrice(amount: amount, currencyCode: currencyCode,
                          display: STMoney.exact(NSDecimalNumber(decimal: amount).doubleValue, currencyCode))
    }

    /// 稿图上的一天，09:41（本地）。
    static func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var comps = DateComponents()
        comps.year = year; comps.month = month; comps.day = day; comps.hour = 9; comps.minute = 41
        return StreetClock.calendar.date(from: comps) ?? Date(timeIntervalSince1970: 0)
    }

    // MARK: 现成快照

    static func snapshot(_ fixture: SubscriptionFixture) -> SubscriptionSnapshot {
        switch fixture {
        case .never:
            return fresh()
        case .offline:
            var s = SubscriptionSnapshot(state: .never)
            s.catalog = .unreachable
            return s
        case .trial:
            let start = day(2026, 11, 1), end = day(2026, 12, 1)
            var s = loaded(.trial)
            s.period = SubscriptionPeriod(start: start, end: end, kind: .freeTrial, paid: free)
            s.autoRenews = true
            s.nextCharge = SubscriptionUpcomingCharge(date: end, price: price)
            s.since = start
            s.charges = [charge(1, start, .freeTrial, free)]
            s.totalPaid = free
            return s
        case .active:
            return regular(.active)
        case .cancelled:
            var s = regular(.cancelled)
            s.autoRenews = false
            s.nextCharge = nil
            return s
        case .grace:
            var s = regular(.gracePeriod)
            s.graceUntil = day(2026, 12, 17)                 // 稿图 107「还能用到 12.17」
            return s
        case .retry:
            var s = regular(.billingRetry)
            // 稿图没有这一档的数：沿用 107，宽限期 12.17 过完、联网停在那天。
            s.lapse = SubscriptionLapse(periodEnd: day(2026, 12, 1), date: day(2026, 12, 17), reason: .billing)
            return s
        case .expired:
            var s = regular(.expired)
            s.autoRenews = false
            s.nextCharge = nil
            s.lapse = SubscriptionLapse(periodEnd: day(2026, 12, 1), date: day(2026, 12, 1), reason: .cancelled)   // 稿图 110「订阅 12.01 到期了」
            return s
        case .revoked:
            var s = regular(.revoked)
            s.autoRenews = false
            s.nextCharge = nil
            // 新稿 133 / 130：11.01 那一笔在 11.05 退了（S4 照新稿改；原来稿图没有这一档的数，夹具定的是 11.20），一共付的只剩前两笔。
            s.charges[0].refunded = true
            s.totalPaid = money(price.amount * 2)
            s.lapse = SubscriptionLapse(periodEnd: day(2026, 12, 1), date: day(2026, 11, 5), reason: .refunded)
            return s
        case .promo:
            var s = regular(.active)
            s.nextCharge = SubscriptionUpcomingCharge(date: day(2026, 12, 1), price: offerPrice)
            s.offer = SubscriptionOffer(source: .code, id: offerCode, label: offerCode, mode: .payAsYouGo, timing: .nextRenewal,
                                        price: offerPrice, periodsTotal: offerPeriods, periodsLeft: offerPeriods,
                                        endsAt: day(2027, 3, 1))
            return s
        case .promoNew:
            let start = day(2026, 11, 1), end = day(2026, 12, 1)
            var s = loaded(.active)
            s.period = SubscriptionPeriod(start: start, end: end, kind: .offer, paid: offerPrice)
            s.autoRenews = true
            s.nextCharge = SubscriptionUpcomingCharge(date: end, price: offerPrice)
            s.since = start
            s.charges = [charge(1, start, .offer, offerPrice, offerID: offerCode)]
            s.totalPaid = offerPrice
            s.offer = SubscriptionOffer(source: .code, id: offerCode, label: offerCode, mode: .payAsYouGo, timing: .current,
                                        price: offerPrice, periodsTotal: offerPeriods, periodsLeft: offerPeriods - 1,
                                        endsAt: day(2027, 2, 1))
            return s
        }
    }

    /// 没订过、价钱取到了、能用首月免费。
    private static func fresh() -> SubscriptionSnapshot {
        var s = SubscriptionSnapshot(state: .never)
        s.catalog = .ready
        s.price = price
        s.intro = intro
        s.introEligible = true
        return s
    }

    /// 订过的人共有的底子：价钱取到了、首月免费用过了。
    private static func loaded(_ state: SubscriptionState) -> SubscriptionSnapshot {
        var s = fresh()
        s.state = state
        s.introEligible = false
        return s
    }

    /// 「订了一阵的人」（104）：08.01 开始，三笔 £2.99，当前这一期 11.01–12.01，下次 12.01 扣 £2.99。
    private static func regular(_ state: SubscriptionState) -> SubscriptionSnapshot {
        var s = loaded(state)
        s.period = SubscriptionPeriod(start: day(2026, 11, 1), end: day(2026, 12, 1), kind: .standard, paid: price)
        s.autoRenews = true
        s.nextCharge = SubscriptionUpcomingCharge(date: day(2026, 12, 1), price: price)
        s.since = day(2026, 8, 1)
        s.charges = [charge(4, day(2026, 11, 1), .standard, price),
                     charge(3, day(2026, 10, 1), .standard, price),
                     charge(2, day(2026, 9, 1), .standard, price),
                     charge(1, day(2026, 8, 1), .freeTrial, free)]
        s.totalPaid = money(price.amount * 3)                // 稿图 104「一共付了 £8.97」
        return s
    }

    private static func charge(_ n: Int, _ date: Date, _ kind: SubscriptionChargeKind, _ amount: SubscriptionPrice,
                               offerID: String? = nil) -> SubscriptionCharge {
        SubscriptionCharge(id: String(2_000_000_000_000_000 + n), date: date, kind: kind, amount: amount, offerID: offerID)
    }

    // MARK: 假实现的三种变化（时间走调用方给的 now）

    /// 现在订上之后的样子：还能用首月免费 ⇒ 首月免费中（免费到下个月的今天）；用不上 ⇒ 订阅中（今天扣第一笔）。已经订着 ⇒ 原样。
    static func subscribed(from old: SubscriptionSnapshot, now: Date, calendar: Calendar = StreetClock.calendar) -> SubscriptionSnapshot {
        guard !old.cloudEntitled else { return old }
        let price = old.price ?? self.price
        let intro = old.intro ?? self.intro
        let usesIntro = old.introEligible == true && intro.mode == .freeTrial
        let end = usesIntro ? intro.end(from: now, calendar: calendar) : month(after: now, calendar)
        let paid = usesIntro ? intro.price : price
        var s = base(from: old, price: price, intro: intro)
        s.state = usesIntro ? .trial : .active
        s.period = SubscriptionPeriod(start: now, end: end, kind: usesIntro ? .freeTrial : .standard, paid: paid)
        s.nextCharge = SubscriptionUpcomingCharge(date: end, price: price)
        s.since = now
        add(charge(old.charges.count + 1, now, usesIntro ? .freeTrial : .standard, paid), to: &s)
        return s
    }

    /// 兑了优惠码之后的样子（稿图的 STREET50）：没订的人 ⇒ 订上了，今天扣第一笔优惠价（123）；
    /// 已经在订的人 ⇒ 优惠排在下一次续订上（125），已取消的顺带续上。
    static func redeemed(from old: SubscriptionSnapshot, now: Date, calendar: Calendar = StreetClock.calendar) -> SubscriptionSnapshot {
        let price = old.price ?? self.price
        var s = old
        if old.cloudEntitled, let period = old.period {
            let first = old.nextCharge?.date ?? period.end
            if s.state == .cancelled { s.state = period.kind == .freeTrial ? .trial : .active }
            s.autoRenews = true
            s.nextCharge = SubscriptionUpcomingCharge(date: first, price: offerPrice)
            s.offer = SubscriptionOffer(source: .code, id: offerCode, label: offerCode, mode: .payAsYouGo, timing: .nextRenewal,
                                        price: offerPrice, periodsTotal: offerPeriods, periodsLeft: offerPeriods,
                                        endsAt: months(offerPeriods, after: first, calendar))
            return s
        }
        let end = month(after: now, calendar)
        s = base(from: old, price: price, intro: old.intro ?? intro)
        s.state = .active
        s.period = SubscriptionPeriod(start: now, end: end, kind: .offer, paid: offerPrice)
        s.nextCharge = SubscriptionUpcomingCharge(date: end, price: offerPrice)
        s.since = now
        s.offer = SubscriptionOffer(source: .code, id: offerCode, label: offerCode, mode: .payAsYouGo, timing: .current,
                                    price: offerPrice, periodsTotal: offerPeriods, periodsLeft: offerPeriods - 1,
                                    endsAt: months(offerPeriods, after: now, calendar))
        add(charge(old.charges.count + 1, now, .offer, offerPrice, offerID: offerCode), to: &s)
        return s
    }

    /// 在苹果的管理弹层里取消了：不再自动续，用到当期结束。不在订 ⇒ 原样。
    static func cancelled(from old: SubscriptionSnapshot) -> SubscriptionSnapshot {
        guard old.cloudEntitled, old.state != .cancelled else { return old }
        var s = old
        s.state = .cancelled
        s.autoRenews = false
        s.nextCharge = nil
        s.graceUntil = nil
        return s
    }

    /// 在苹果的管理弹层里「继续订」了：已取消的恢复自动续。别的状态 ⇒ 原样。
    static func resumed(from old: SubscriptionSnapshot) -> SubscriptionSnapshot {
        guard old.state == .cancelled, let period = old.period else { return old }
        var s = old
        s.state = period.kind == .freeTrial ? .trial : .active
        s.autoRenews = true
        s.nextCharge = SubscriptionUpcomingCharge(date: period.end, price: old.offer?.timing == .nextRenewal ? old.offer?.price : old.price)
        return s
    }

    // MARK: 小工具

    /// 订上那一刻的底子：价钱在、首月免费用掉了、上一次到期的事翻篇，扣款记录留着。
    private static func base(from old: SubscriptionSnapshot, price: SubscriptionPrice, intro: SubscriptionIntro) -> SubscriptionSnapshot {
        var s = old
        s.catalog = .ready
        s.price = price
        s.intro = intro
        s.introEligible = false
        s.autoRenews = true
        s.graceUntil = nil
        s.offer = nil
        s.lapse = nil
        return s
    }

    /// 记上一笔（放最前），一共付的跟着加。
    private static func add(_ charge: SubscriptionCharge, to s: inout SubscriptionSnapshot) {
        s.charges.insert(charge, at: 0)
        let counted = s.charges.filter { !$0.refunded }.compactMap(\.amount)
        s.totalPaid = money(counted.reduce(Decimal(0)) { $0 + $1.amount })
    }

    private static func month(after date: Date, _ calendar: Calendar) -> Date { months(1, after: date, calendar) }

    private static func months(_ n: Int, after date: Date, _ calendar: Calendar) -> Date {
        calendar.date(byAdding: .month, value: n, to: date) ?? date
    }
}
