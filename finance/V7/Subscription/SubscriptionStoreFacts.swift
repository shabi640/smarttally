//
//  SubscriptionStoreFacts.swift
//  finance · v7 第三轮 · 订阅（单元 S1）· 从 StoreKit 读到的事实 → 快照
//
//  `StoreKitSubscriptionService` 只做两件事：把 StoreKit 的值抄成这里的 `SubscriptionStoreFacts`（纯值，不带任何 StoreKit 类型），
//  再交给 `SubscriptionSnapshotBuilder.snapshot(from:)` 算成界面读的那张快照。分两步是为了让「怎么算」能不靠 StoreKit 单测：
//  本地 `SKTestSession` 造不出来的几种（家人共享、状态取不到时的退路、优惠小表查得到 / 查不到）在单测里直接喂事实。
//  这份文件⛔ 不 import StoreKit。对照表见 docs/v7/ai/SUB-CONTRACT.md §4.1 / §4.2；本机量到的行为见 docs/v7/ai/S1-NOTES.md。
//

import Foundation

// MARK: - 事实

struct SubscriptionStoreFacts: Hashable, Sendable {

    /// 商品（`Product`）。
    struct Catalog: Hashable, Sendable {
        var price: Decimal
        /// `Product.displayPrice`。
        var displayPrice: String
        /// `Product.priceFormatStyle.currencyCode`。
        var currencyCode: String
        /// `Product.subscription.introductoryOffer`。
        var intro: SubscriptionIntro?
        /// 一期多长（`subscriptionPeriod`；月付 = 1 个 month）。
        var periodUnit: SubscriptionIntro.Unit = .month
        var periodValue = 1
    }

    /// `Product.SubscriptionInfo.RenewalState`。
    enum RenewalState: String, Hashable, Sendable {
        case subscribed, expired, inBillingRetryPeriod, inGracePeriod, revoked
        /// SDK 以后多出来的值：当成没在订（宁可不联网）。
        case unknown
    }

    enum OfferKind: String, Hashable, Sendable { case introductory, promotional, code, winBack, other }

    /// `Transaction.Offer`（交易上的、续订信息上的同形）。
    struct Offer: Hashable, Sendable {
        var id: String?
        var kind: OfferKind
        var mode: SubscriptionOffer.Mode?
    }

    /// 一笔验签通过的交易。
    struct Purchase: Hashable, Sendable {
        var id: UInt64
        var originalID: UInt64
        var purchaseDate: Date
        var expirationDate: Date?
        var price: Decimal?
        var currencyCode: String?
        var offer: Offer?
        var revocationDate: Date?
        var familyShared = false
    }

    /// `RenewalInfo.ExpirationReason`。
    enum ExpirationReason: String, Hashable, Sendable {
        case autoRenewDisabled, billingError, didNotConsentToPriceIncrease, productUnavailable, unknown
    }

    /// 验签通过的续订信息。
    struct Renewal: Hashable, Sendable {
        var willAutoRenew: Bool
        var expirationReason: ExpirationReason?
        var gracePeriodExpirationDate: Date?
        var offer: Offer?
        var renewalDate: Date?
        var renewalPrice: Decimal?
        var currencyCode: String?
        /// `recentSubscriptionStartDate`。
        var startDate: Date?
    }

    /// 这件商品在订阅群组里的那一份状态。
    struct Status: Hashable, Sendable {
        var state: RenewalState
        var latest: Purchase
        /// nil = 续订信息没给 / 验签没过（状态取不到时的退路也是 nil，见 `StoreKitSubscriptionService`）。
        var renewal: Renewal?
    }

    var catalog: SubscriptionCatalog = .pending
    var product: Catalog?
    /// `isEligibleForIntroOffer`；nil = 还不知道。
    var introEligible: Bool?
    /// nil = 没有任何交易（没订过）。
    var status: Status?
    /// `Transaction.all(for:)` 里验签通过的全部（顺序不限）。
    var history: [Purchase] = []
}

// MARK: - 优惠的小表

/// 「优惠的编号 → 说明」（稿图 §3.19「后端要注意」、契约 §4.5）：StoreKit 给不出一个优惠码的优惠一共几期，靠这张表；查不到 = 不印期数。
struct SubscriptionOfferInfo: Hashable, Sendable {
    /// 印在小票上的码名。nil = 用优惠的编号本身。
    var label: String?
    /// 这个优惠一共几期。
    var periods: Int?
}

enum SubscriptionOfferTable {
    /// 键 = `Transaction.Offer.id`。本机量到：本地配置下它是那条优惠的 **referenceName**（不是 `offerID`，更不是用户输的那串码）
    /// —— 所以码名（`label`）一定要靠这张表；键与码名可以不一样。
    /// 正式包里是空的：码要等用户在 App Store Connect 里建好、把「编号、码名、几期」告诉我们才填得进来（S0-NOTES ⑦-3）。
    /// 调试构建里放着本地 StoreKit 配置文件（`financeTests/V7/Subscription/SmartTallySubscription.storekit`）的那一条，
    /// 好让从 Xcode 带着那份配置运行时看得到稿图 123 / 125 的写法；它⛔ 不代表真的码。
    static let entries: [String: SubscriptionOfferInfo] = {
        #if DEBUG
        return ["STREET50-3M": SubscriptionOfferInfo(label: "STREET50", periods: 3)]
        #else
        return [:]
        #endif
    }()
}

// MARK: - 事实 → 快照

enum SubscriptionSnapshotBuilder {

    /// - Parameters:
    ///   - money: 把（金额，币种）排成屏上的字。生产里 = 商品的 `priceFormatStyle`（`StoreKitSubscriptionService.money`）。
    ///   - offers: 优惠的小表。
    ///   - now: 只用来认「没扣成的那一笔本来该哪天扣」（见下面宽限期那一支）；能不能联网⛔ 不拿它和日子比。
    static func snapshot(from facts: SubscriptionStoreFacts,
                         offers: [String: SubscriptionOfferInfo] = SubscriptionOfferTable.entries,
                         calendar: Calendar = StreetClock.calendar,
                         now: Date = StreetClock.now(),
                         money: (Decimal, String) -> String) -> SubscriptionSnapshot {
        var s = SubscriptionSnapshot(state: .never)
        s.catalog = facts.catalog
        if let product = facts.product {
            s.price = SubscriptionPrice(amount: product.price, currencyCode: product.currencyCode, display: product.displayPrice)
            s.intro = product.intro
        }
        // 价钱没取到就别说「取到了」（自洽检查的第一条）。
        if s.price == nil, s.catalog == .ready { s.catalog = .unreachable }
        if s.price != nil { s.catalog = .ready }

        guard let status = facts.status else {
            s.introEligible = facts.introEligible
            return s
        }
        let latest = status.latest
        let renewal = status.renewal
        // 等批准中的购买（家长批准 / 银行验证）：本机 `SKTestSession` 在批下来之前就给出一份「到期」的状态，那笔交易的到期日却在将来
        //（量到的；真的 App Store 在批下来之前没有交易）。真到期的订阅到期日一定已经过了 ⇒ 这种形状当作还没订，不出「到期了」的纸条。
        if status.state == .expired, let end = latest.expirationDate, end > now, latest.revocationDate == nil {
            s.introEligible = facts.introEligible
            return s
        }
        func price(_ amount: Decimal?, _ code: String?) -> SubscriptionPrice? {
            guard let amount, let code = code ?? facts.product?.currencyCode else { return nil }
            return SubscriptionPrice(amount: amount, currencyCode: code, display: money(amount, code))
        }

        // 状态（契约 §4.1）。续订信息没给时当作会自动续（退路：只知道「现在订着、这一期到哪天」）。
        let willAutoRenew = renewal?.willAutoRenew ?? true
        let kind = chargeKind(latest.offer)
        switch status.state {
        case .subscribed:
            if !willAutoRenew { s.state = .cancelled } else { s.state = kind == .freeTrial ? .trial : .active }
        case .inGracePeriod: s.state = .gracePeriod
        case .inBillingRetryPeriod: s.state = .billingRetry
        case .expired, .unknown: s.state = .expired
        case .revoked: s.state = .revoked
        }

        let periodEnd = latest.expirationDate ?? latest.purchaseDate
        // 扣款没成的两档里「本来该扣的那天」（= 上一期到的那天）：真的 App Store 在这两档不出新交易，最新那一笔是已经到期的上一期
        // ⇒ = 它到期那天；本机 `SKTestSession` 会先造出「没扣成的那一笔」（到期日在将来，量到的）⇒ = 那一笔的购买日。
        let due = periodEnd <= now ? periodEnd : latest.purchaseDate
        s.period = SubscriptionPeriod(start: latest.purchaseDate, end: periodEnd, kind: kind,
                                      paid: price(latest.price, latest.currencyCode))
        s.since = renewal?.startDate
        s.isFamilyShared = latest.familyShared
        // 订着的人不再谈「还能不能用首月免费」；没在订的照苹果说的。
        s.introEligible = s.cloudEntitled ? false : facts.introEligible

        switch s.state {
        case .trial, .active:
            s.autoRenews = true
            s.nextCharge = SubscriptionUpcomingCharge(date: renewal?.renewalDate ?? periodEnd,
                                                      price: price(renewal?.renewalPrice, renewal?.currencyCode ?? latest.currencyCode))
        case .gracePeriod, .billingRetry:
            // 没扣成的那一笔：`date` = 本来该扣的那天。
            s.autoRenews = willAutoRenew
            s.nextCharge = SubscriptionUpcomingCharge(date: due,
                                                      price: price(renewal?.renewalPrice, renewal?.currencyCode ?? latest.currencyCode))
            if s.state == .gracePeriod { s.graceUntil = renewal?.gracePeriodExpirationDate }
        case .cancelled, .expired, .revoked, .never:
            s.autoRenews = false
            s.nextCharge = nil
        }

        // 扣款记录：每笔交易一行，新的在前；最新那一笔不在 `history` 里也补上。
        var purchases = facts.history
        if !purchases.contains(where: { $0.id == latest.id }) { purchases.append(latest) }
        purchases.sort { ($0.purchaseDate, $0.id) > ($1.purchaseDate, $1.id) }
        s.charges = purchases.map { p in
            SubscriptionCharge(id: String(p.id), date: p.purchaseDate, kind: chargeKind(p.offer),
                               amount: price(p.price, p.currencyCode), offerID: p.offer?.id, refunded: p.revocationDate != nil)
        }
        s.totalPaid = total(of: s.charges, money: money)

        s.offer = offer(status: status, purchases: purchases, state: s.state, product: facts.product,
                        offers: offers, calendar: calendar, price: price)
        s.lapse = lapse(status: status, state: s.state, periodEnd: s.state == .billingRetry ? due : periodEnd)
        return s
    }

    // MARK: 零件

    static func chargeKind(_ offer: SubscriptionStoreFacts.Offer?) -> SubscriptionChargeKind {
        guard let offer else { return .standard }
        if offer.kind == .introductory, offer.mode == .freeTrial { return .freeTrial }
        return .offer
    }

    /// 一共付了多少：没退的各笔之和。一笔都没有、有哪一笔没价钱、币种不止一种 = nil。
    static func total(of charges: [SubscriptionCharge], money: (Decimal, String) -> String) -> SubscriptionPrice? {
        let counted = charges.filter { !$0.refunded }
        guard !charges.isEmpty else { return nil }
        let amounts = counted.compactMap(\.amount)
        guard amounts.count == counted.count else { return nil }
        let codes = Set(amounts.map(\.currencyCode))
        guard codes.count <= 1, let code = codes.first ?? charges.compactMap(\.amount).first?.currencyCode else { return nil }
        let sum = amounts.reduce(Decimal(0)) { $0 + $1.amount }
        return SubscriptionPrice(amount: sum, currencyCode: code, display: money(sum, code))
    }

    private static func source(_ kind: SubscriptionStoreFacts.OfferKind) -> SubscriptionOffer.Source? {
        switch kind {
        case .code: return .code
        case .promotional: return .promotional
        case .winBack: return .winBack
        case .introductory, .other: return nil
        }
    }

    /// 优惠码 / 促销 / 挽回优惠（首月免费不走这里）。只在订着的时候给。
    private static func offer(status: SubscriptionStoreFacts.Status, purchases: [SubscriptionStoreFacts.Purchase],
                              state: SubscriptionState, product: SubscriptionStoreFacts.Catalog?,
                              offers: [String: SubscriptionOfferInfo], calendar: Calendar,
                              price: (Decimal?, String?) -> SubscriptionPrice?) -> SubscriptionOffer? {
        guard state.cloudEntitled else { return nil }
        let latest = status.latest
        let renewal = status.renewal
        let periodEnd = latest.expirationDate ?? latest.purchaseDate
        func adding(_ periods: Int, to date: Date) -> Date {
            let component: Calendar.Component
            switch product?.periodUnit ?? .month {
            case .day: component = .day
            case .week: component = .weekOfYear
            case .month: component = .month
            case .year: component = .year
            }
            return calendar.date(byAdding: component, value: periods * (product?.periodValue ?? 1), to: date) ?? date
        }

        if let current = latest.offer, let source = source(current.kind) {
            let info = current.id.flatMap { offers[$0] }
            // 已经按这个优惠扣了几期：从最新那一笔往回数连着的。
            var used = 0
            for p in purchases {
                guard p.offer?.kind == current.kind, p.offer?.id == current.id else { break }
                used += 1
            }
            var left = info?.periods.map { max(0, $0 - used) }
            var endsAt = left.map { adding($0, to: periodEnd) }
            if endsAt == nil, let renewal, renewal.willAutoRenew, renewal.offer == nil,
               let standard = product?.price, renewal.renewalPrice == standard {
                // 小表查不到，但续订信息说下一次不带优惠、扣的是标准价 ⇒ 这是最后一个优惠期，下一次续订那天回到原价。
                left = 0
                endsAt = renewal.renewalDate ?? periodEnd
            }
            return SubscriptionOffer(source: source, id: current.id, label: info.map { $0.label ?? current.id ?? "" }.flatMap { $0.isEmpty ? nil : $0 },
                                     mode: current.mode, timing: .current, price: price(latest.price, latest.currencyCode),
                                     periodsTotal: info?.periods, periodsLeft: left, endsAt: endsAt)
        }
        if let renewal, renewal.willAutoRenew, let next = renewal.offer, let source = source(next.kind) {
            let info = next.id.flatMap { offers[$0] }
            let start = renewal.renewalDate ?? periodEnd
            return SubscriptionOffer(source: source, id: next.id, label: info.map { $0.label ?? next.id ?? "" }.flatMap { $0.isEmpty ? nil : $0 },
                                     mode: next.mode, timing: .nextRenewal,
                                     price: price(renewal.renewalPrice, renewal.currencyCode ?? latest.currencyCode),
                                     periodsTotal: info?.periods, periodsLeft: info?.periods,
                                     endsAt: info?.periods.map { adding($0, to: start) })
        }
        return nil
    }

    /// 联网因为订阅停掉的那一次（契约 §2）：`periodEnd` 取最后那一期到的那天（最后一笔交易的到期日；重试期见上面的 `due`）
    /// —— 同一次到期它不变（本机量过：重试期 / 宽限期 → 到期，SKTestSession 把那一笔的到期日改回它的购买日，正好是同一个值）。
    private static func lapse(status: SubscriptionStoreFacts.Status, state: SubscriptionState, periodEnd: Date) -> SubscriptionLapse? {
        let renewal = status.renewal
        switch state {
        case .billingRetry:
            // 有宽限期：联网停在宽限期截止那天（给得出才用）；没有：停在这一期到的那天。
            let grace = renewal?.gracePeriodExpirationDate
            return SubscriptionLapse(periodEnd: periodEnd, date: grace.map { max($0, periodEnd) } ?? periodEnd, reason: .billing)
        case .expired:
            let reason: SubscriptionLapse.Reason
            switch renewal?.expirationReason {
            case .autoRenewDisabled?: reason = .cancelled
            case .billingError?: reason = .billing
            default: reason = .other
            }
            let grace = reason == .billing ? renewal?.gracePeriodExpirationDate : nil
            return SubscriptionLapse(periodEnd: periodEnd, date: grace.map { max($0, periodEnd) } ?? periodEnd, reason: reason)
        case .revoked:
            return SubscriptionLapse(periodEnd: periodEnd, date: status.latest.revocationDate ?? periodEnd, reason: .refunded)
        case .never, .trial, .active, .cancelled, .gracePeriod:
            return nil
        }
    }
}
