//
//  SubscriptionSnapshot.swift
//  finance · v7 第三轮 · 订阅的契约（单元 S0；全文说明见 docs/v7/ai/SUB-CONTRACT.md）
//
//  界面读的那一张值类型快照。**界面只读它，不碰 StoreKit**（COMMON-R3 第 6 条）；谁算它：`SubscriptionService` 的实现
//  （S1 的 `StoreKitSubscriptionService` 照 StoreKit 2 填；`ScriptedSubscriptionService` 照稿图填）。
//
//  订阅只管「掌柜联网」（RULINGS F8-32）：这里唯一带行为含义的派生量是 `cloudEntitled`。记账、收摊、账本、钱庄、导出、小组件、
//  端侧掌柜都⛔ 不读这份快照来决定能不能用。
//
//  「给不出的不编」（F8-40、稿图 §3.19）：凡是 StoreKit 不一定给得出的量都是可选型，nil = 给不出，界面那一处就不印。
//  哪个字段对着 SDK 里的什么，见 SUB-CONTRACT.md §4 的对照表。
//

import Foundation

/// 商品编号（RULINGS F8-33，要和 App Store Connect 里建的一字不差；⛔ 不可变）。
enum SubscriptionProduct {
    static let monthlyID = "mingzhouli.paylog.personal.finance.monthly"
}

// MARK: - 状态

/// 订阅的八档（稿图 §3.19 状态表；括号里是 StoreKit 2 的 `Product.SubscriptionInfo.RenewalState`）。
enum SubscriptionState: String, CaseIterable, Hashable, Sendable {
    /// 没订过：这个 Apple 账户下没有这件商品的任何交易。
    case never
    /// 首月免费中（`subscribed`，当前这一期是推介优惠的免费试用，会自动续）。
    case trial
    /// 订阅中（`subscribed`，会自动续；含优惠码的优惠价期间 —— 看 `offer`）。
    case active
    /// 已取消、还没到期（`subscribed`，`willAutoRenew == false`；免费期里取消的也算这一档，看 `period.kind`）。
    case cancelled
    /// 没扣成 · 宽限期（`inGracePeriod`）：照常能用到 `graceUntil`。
    case gracePeriod
    /// 没扣成 · 过了宽限期（`inBillingRetryPeriod`）：苹果还在重试，联网已经停了。
    case billingRetry
    /// 到期（`expired`）。
    case expired
    /// 退款 / 被撤销（`revoked`）。
    case revoked

    /// 掌柜能不能联网（订阅这一半；另一半是联网同意）。首月免费中 / 订阅中 / 已取消还没到期 / 宽限期 = 能，其余 = 不能。
    var cloudEntitled: Bool {
        switch self {
        case .trial, .active, .cancelled, .gracePeriod: return true
        case .never, .billingRetry, .expired, .revoked: return false
        }
    }
}

/// 商品信息（价钱）取到没有。
enum SubscriptionCatalog: String, Hashable, Sendable {
    /// 还没取（刚启动 / 正在取）：价钱处先空着，别急着出「连不上」的纸条。
    case pending
    /// 取到了：`price` 有值。
    case ready
    /// 没取到（连不上 App Store、这个地区不卖）：黑块大数画「—」，出 OFFLINE 那张纸条（稿图 §3.19 纸条表第四行）。
    case unreachable
}

// MARK: - 钱

/// 一个价钱。屏上印 `display`（StoreKit 给的本地化写法；交易上的钱用商品的 `priceFormatStyle` 排出来），⛔ 别自己拿 `amount` 拼符号。
/// `amount` + `currencyCode` 只给「求和、比大小、记进账本」用；不同币种不相加。
struct SubscriptionPrice: Hashable, Sendable {
    var amount: Decimal
    /// ISO 4217，如 "GBP"。
    var currencyCode: String
    var display: String

    var isFree: Bool { amount == 0 }
}

/// 一期的钱是按什么算的。
enum SubscriptionChargeKind: String, Hashable, Sendable {
    /// 推介优惠的免费试用（首月 £0）。
    case freeTrial
    /// 标准价。
    case standard
    /// 优惠价（优惠码 / 促销优惠 / 挽回优惠）。
    case offer
}

// MARK: - 推介优惠（首月免费）

/// 商品上配的推介优惠（`Product.SubscriptionInfo.introductoryOffer`）。这个人还能不能用，看快照的 `introEligible`。
struct SubscriptionIntro: Hashable, Sendable {
    enum Mode: String, Hashable, Sendable { case freeTrial, payAsYouGo, payUpFront }
    enum Unit: String, Hashable, Sendable { case day, week, month, year }

    var mode: Mode
    /// 免费试用时 `amount == 0`；`display` 是 StoreKit 的 `displayPrice`。
    var price: SubscriptionPrice
    /// 一期多长：`value` 个 `unit`（首月免费 = 1 个 month）。
    var unit: Unit
    var value: Int
    /// 一共几期（`periodCount`）。
    var count: Int

    /// 从 `start` 起，推介优惠到哪天结束（日历用 `StreetClock.calendar`）。
    func end(from start: Date, calendar: Calendar = StreetClock.calendar) -> Date {
        let component: Calendar.Component
        switch unit {
        case .day: component = .day
        case .week: component = .weekOfYear
        case .month: component = .month
        case .year: component = .year
        }
        return calendar.date(byAdding: component, value: value * count, to: start) ?? start
    }
}

// MARK: - 一期、一笔、下一笔

/// 最近的那一期（订着 = 当前这一期；到期 / 撤销之后 = 最后那一期）。对着最新一笔交易。
struct SubscriptionPeriod: Hashable, Sendable {
    var start: Date
    /// 这一期到哪天（交易的 `expirationDate`）。
    var end: Date
    var kind: SubscriptionChargeKind
    /// 这一期实际扣了多少（免费试用 = 0）。nil = 交易上没给价钱。
    var paid: SubscriptionPrice?
}

/// 扣款记录的一行 = 一笔交易（含 £0 的免费试用那一笔）。
struct SubscriptionCharge: Identifiable, Hashable, Sendable {
    /// 交易号（十进制串）。
    var id: String
    var date: Date
    var kind: SubscriptionChargeKind
    /// 这一笔扣了多少；nil = 交易上没给。
    var amount: SubscriptionPrice?
    /// 这一笔用的优惠的编号（`Transaction.Offer.id`）；没用优惠 / 没给 = nil。
    var offerID: String?
    /// 这一笔后来退了（交易上有 `revocationDate`）。退了的不计进 `totalPaid`。
    var refunded: Bool = false
}

/// 下一次要扣的那一笔。
struct SubscriptionUpcomingCharge: Hashable, Sendable {
    /// 哪天扣。首月免费中 / 订阅中 = 续订日；宽限期 / 重试期 = **本来该扣的那天**（没扣成的那一笔）。
    var date: Date
    /// 扣多少（续订信息里的 `renewalPrice`，带上排着的优惠）；nil = 没给。
    var price: SubscriptionPrice?
}

// MARK: - 优惠码的优惠

/// 正在生效、或排在下一次续订上的优惠（优惠码为主；促销 / 挽回优惠同形）。首月免费不走这里（那是 `trial` 状态 + `intro`）。
struct SubscriptionOffer: Hashable, Sendable {
    enum Source: String, Hashable, Sendable { case code, promotional, winBack }
    enum Mode: String, Hashable, Sendable { case freeTrial, payAsYouGo, payUpFront, oneTime }
    enum Timing: String, Hashable, Sendable {
        /// 当前这一期就是按它扣的。
        case current
        /// 排在下一次续订上（已经在订的人兑码，稿图 124 / 125）。
        case nextRenewal
    }

    var source: Source
    /// 优惠的编号（StoreKit 给的 `Transaction.Offer.id`）；没给 = nil。
    var id: String?
    /// 印在小票上的码名（稿图的「STREET50」）。StoreKit 不保证给得出用户输的那串码：App 里那张「优惠的编号 → 说明」小表查到才有，
    /// 查不到 = nil，界面不印码名（稿图 §3.19「后端要注意」）。
    var label: String?
    var mode: Mode?
    var timing: Timing
    /// 优惠期里每一期扣多少。
    var price: SubscriptionPrice?
    /// 这个优惠一共几期 / 还剩几次没扣 / 哪天回到原价：StoreKit 不直接给，小表查到（或由续订信息推得出）才有；nil = 不印期数、不印那一天。
    var periodsTotal: Int?
    var periodsLeft: Int?
    var endsAt: Date?
}

// MARK: - 到期

/// 联网因为订阅停掉的那一次（没扣成过了宽限 / 到期 / 退款撤销时有；别的状态 = nil）。「到期纸条每次到期一次」（F8-36、45）认 `id`。
struct SubscriptionLapse: Hashable, Sendable {
    enum Reason: String, Hashable, Sendable {
        /// 用户取消后到期（`expirationReason == .autoRenewDisabled`）。
        case cancelled
        /// 扣款没成（`inBillingRetryPeriod`，或 `expirationReason == .billingError`）。
        case billing
        /// 退款 / 被撤销（`revoked`）。
        case refunded
        /// 别的（没同意涨价、商品下架、苹果没说）。
        case other
    }

    /// 最后那一期本来到哪天（最后一笔交易的 `expirationDate`）。**同一次到期它不变**（重试期 → 到期、到期之后才退款，都是同一个值），
    /// 重新订过再到期才换 —— 所以拿它当「哪一次到期」。
    var periodEnd: Date
    /// 联网实际停在哪天（纸条上印的「12.01 到期了」）：到期 = `periodEnd`；有宽限期 = 宽限期截止；退款 = 撤销那天。
    var date: Date
    var reason: Reason

    /// 这一次到期的标识（叉掉纸条时记它，见 `SubscriptionPrefs`）。
    var id: String { "lapse-\(Int(periodEnd.timeIntervalSince1970.rounded()))" }
}

// MARK: - 提醒

/// 快到日子的那一次提醒（稿图 108 / 109；F8 没改）：**那一天往前 3 天的上午 10 点**，一条本地通知 + 街上一张纸条，只提醒这一次。
/// 是快照的派生量（`SubscriptionSnapshot.reminder`），不单存。
struct SubscriptionReminder: Hashable, Sendable {
    enum Kind: String, Hashable, Sendable {
        /// 首月免费快结束：`eventDate` 起第一次扣款。
        case trialEnding
        /// 优惠价快结束：`eventDate` 起回到原价。
        case offerEnding
        /// 已取消的快到期：`eventDate` 起联网停掉（稿图状态表「已取消 · 最后 3 天一张纸条」；不扣钱，`price == nil`）。
        case accessEnding
    }

    var kind: Kind
    /// 那一天（第一次扣款 / 回到原价 / 到期的那一刻）。
    var eventDate: Date
    /// 几时提醒：`eventDate` 那天往前 3 天的 10:00（本地）。
    var fireDate: Date
    /// 到那天起每期扣多少（`accessEnding` = nil）。
    var price: SubscriptionPrice?

    /// 通知与去重用的标识：同一件事（同一种、同一天）永远同一个。
    var id: String { "v7.sub.reminder.\(kind.rawValue).\(Int(eventDate.timeIntervalSince1970.rounded()))" }

    /// 街上的纸条现在该不该挂：到了提醒的钟点、那一天还没到（稿图 108：「取消了或者 12.01 过了就收起来」—— 取消了快照会变，这里只管钟点）。
    func isShowing(now: Date) -> Bool { fireDate <= now && now < eventDate }

    /// 「最晚哪天取消」：那一天的前一天（稿图「最晚 11.30 取消」）。
    func lastCancelDay(calendar: Calendar = StreetClock.calendar) -> Date {
        SubscriptionReminder.dayBefore(eventDate, calendar: calendar)
    }

    static let leadDays = 3
    static let fireHour = 10

    /// `eventDate` 那天往前 3 天的 10:00（本地；日历默认 `StreetClock.calendar`）。
    static func fireDate(before eventDate: Date, calendar: Calendar = StreetClock.calendar) -> Date {
        let day = calendar.startOfDay(for: eventDate)
        let back = calendar.date(byAdding: .day, value: -leadDays, to: day) ?? day
        return calendar.date(bySettingHour: fireHour, minute: 0, second: 0, of: back) ?? back
    }

    /// 那一天的前一天（本地的第一时刻）。
    static func dayBefore(_ date: Date, calendar: Calendar = StreetClock.calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: -1, to: day) ?? day
    }
}

/// 还没订的人现在订会怎样（订阅页 99 / 111 上「首月怎么算」那张小票要的三个数）。是按日历推的**预告**，订上之后以快照里苹果给的日子为准。
struct SubscriptionProjection: Hashable, Sendable {
    /// 这次用不用得上首月免费。
    var usesIntro: Bool
    /// 今天要付多少（首月免费 = 推介优惠的 £0；用不上 = 标准价）。
    var dueToday: SubscriptionPrice
    /// 第一次按标准价扣是哪天：用得上首月免费 = 免费期结束那天；用不上 = 今天。
    var firstStandardCharge: Date
    /// 哪天提醒（只有免费期才有）。
    var reminderDate: Date?
}

// MARK: - 快照

struct SubscriptionSnapshot: Hashable, Sendable {

    var state: SubscriptionState
    var catalog: SubscriptionCatalog = .pending

    /// 标准价（每月；`Product.displayPrice`）。nil = 还没取到 —— 界面⛔ 不写数（F8-33）。
    var price: SubscriptionPrice?
    /// 商品上配的推介优惠（首月免费）。nil = 没取到 / 没配。
    var intro: SubscriptionIntro?
    /// 这个人还能不能用首月免费（`isEligibleForIntroOffer`）。nil = 还不知道（商品没取到）。订阅页：`true` → 99，`false` → 111 的写法。
    var introEligible: Bool?

    /// 最近的那一期。没订过 = nil。
    var period: SubscriptionPeriod?
    /// 会不会自动续（`RenewalInfo.willAutoRenew`）。
    var autoRenews = false
    /// 下一次要扣的那一笔。不会再扣（已取消 / 到期 / 撤销 / 没订过）= nil。
    var nextCharge: SubscriptionUpcomingCharge?
    /// 宽限期到哪天（`RenewalInfo.gracePeriodExpirationDate`）；不在宽限期 / 没给 = nil。
    var graceUntil: Date?
    /// 这一段订阅从哪天起（`RenewalInfo.recentSubscriptionStartDate`；稿图「08.01 开始」）。
    var since: Date?

    /// 扣款记录，**新的在前**（含 £0 的免费试用那一笔）。
    var charges: [SubscriptionCharge] = []
    /// 一共付了多少（退了的不算）。nil = 有哪一笔没给价钱、或币种不止一种 —— 那就不印这个数。
    var totalPaid: SubscriptionPrice?

    /// 正在生效或排在下一次续订上的优惠（优惠码）。
    var offer: SubscriptionOffer?
    /// 联网因为订阅停掉的那一次（`billingRetry` / `expired` / `revoked` 才有）。
    var lapse: SubscriptionLapse?
    /// 这份订阅是家人共享来的（`Transaction.ownershipType == .familyShared`）：钱不是这个人付的。
    var isFamilyShared = false

    // MARK: 派生

    /// **掌柜能不能联网**（订阅这一半）。只看状态，不拿日子和钟比 —— 到没到期由苹果说了算。
    var cloudEntitled: Bool { state.cloudEntitled }

    /// 优惠价期间（稿图 125 的标「优惠中」）：订着、当前这一期或下一次续订带着优惠。
    var isOnOffer: Bool { cloudEntitled && offer != nil }

    /// 快到日子的那一次提醒；没有该提醒的事 = nil。
    var reminder: SubscriptionReminder? { reminder(calendar: StreetClock.calendar) }

    func reminder(calendar: Calendar) -> SubscriptionReminder? {
        func make(_ kind: SubscriptionReminder.Kind, _ event: Date, _ price: SubscriptionPrice?) -> SubscriptionReminder {
            SubscriptionReminder(kind: kind, eventDate: event,
                                 fireDate: SubscriptionReminder.fireDate(before: event, calendar: calendar), price: price)
        }
        switch state {
        case .trial:
            guard autoRenews, let event = nextCharge?.date ?? period?.end else { return nil }
            return make(.trialEnding, event, nextCharge?.price)
        case .active:
            guard autoRenews, let end = offer?.endsAt else { return nil }
            return make(.offerEnding, end, price)
        case .cancelled:
            guard let end = period?.end else { return nil }
            return make(.accessEnding, end, nil)
        case .never, .gracePeriod, .billingRetry, .expired, .revoked:
            return nil
        }
    }

    /// 还没订的人现在订会怎样（99 / 111）。价钱没取到、或者已经订着 = nil。
    func projection(now: Date, calendar: Calendar = StreetClock.calendar) -> SubscriptionProjection? {
        guard !cloudEntitled, let price else { return nil }
        if introEligible == true, let intro, intro.mode == .freeTrial {
            let end = intro.end(from: now, calendar: calendar)
            return SubscriptionProjection(usesIntro: true, dueToday: intro.price, firstStandardCharge: end,
                                          reminderDate: SubscriptionReminder.fireDate(before: end, calendar: calendar))
        }
        return SubscriptionProjection(usesIntro: false, dueToday: price, firstStandardCharge: now, reminderDate: nil)
    }

    /// 还没取到任何东西时的样子（占位实现的初值）：没订过、价钱没取到。
    static let notLoaded = SubscriptionSnapshot(state: .never)

    // MARK: 自洽检查

    /// 这张快照哪里对不上（空 = 自洽）。单测用它查现成快照；S1 也可以拿它查自己从 StoreKit 算出来的那张。
    var inconsistencies: [String] {
        var out: [String] = []
        if (price != nil) != (catalog == .ready) { out.append("price 有没有值要和 catalog == .ready 一致") }
        if cloudEntitled, period == nil { out.append("能联网的状态必须有 period") }
        switch state {
        case .never:
            if period != nil || !charges.isEmpty || since != nil { out.append("never 不该有 period / charges / since") }
            if autoRenews || nextCharge != nil { out.append("never 不该 autoRenews / 有 nextCharge") }
        case .trial:
            if period?.kind != .freeTrial { out.append("trial 的 period.kind 必须是 freeTrial") }
            if !autoRenews || nextCharge == nil { out.append("trial 必须 autoRenews 且有 nextCharge（不续的是 cancelled）") }
        case .active:
            if !autoRenews || nextCharge == nil { out.append("active 必须 autoRenews 且有 nextCharge") }
            if period?.kind == .freeTrial { out.append("active 的 period 不该是 freeTrial（那是 trial）") }
        case .cancelled:
            if autoRenews || nextCharge != nil { out.append("cancelled 不该 autoRenews / 有 nextCharge") }
        case .gracePeriod:
            if graceUntil == nil { out.append("gracePeriod 必须有 graceUntil") }
        case .billingRetry:
            break
        case .expired, .revoked:
            if nextCharge != nil { out.append("\(state.rawValue) 不该有 nextCharge") }
        }
        if (lapse != nil) != (!cloudEntitled && state != .never) {
            out.append("lapse 只在 billingRetry / expired / revoked 时有，而且必须有")
        }
        if graceUntil != nil, state != .gracePeriod, state != .billingRetry { out.append("graceUntil 只在宽限期（或刚过宽限期的重试期）有") }
        if charges != charges.sorted(by: { $0.date > $1.date }) { out.append("charges 要新的在前") }
        if let total = totalPaid {
            let counted = charges.filter { !$0.refunded }
            let amounts = counted.compactMap(\.amount)
            if amounts.count != counted.count || Set(amounts.map(\.currencyCode)).count > 1 {
                out.append("有哪一笔没价钱、或币种不止一种时 totalPaid 应为 nil")
            } else if amounts.reduce(Decimal(0), { $0 + $1.amount }) != total.amount {
                out.append("totalPaid 要等于没退的各笔之和")
            }
        }
        if let offer, let total = offer.periodsTotal, let left = offer.periodsLeft, left > total || left < 0 {
            out.append("offer.periodsLeft 要在 0…periodsTotal 之间")
        }
        if introEligible == true, cloudEntitled { out.append("订着的人不该还 introEligible") }
        return out
    }
}
