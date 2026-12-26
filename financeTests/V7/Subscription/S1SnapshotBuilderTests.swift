//
//  S1SnapshotBuilderTests.swift
//  financeTests · v7 第三轮 · 单元 S1 —— 从 StoreKit 读到的事实怎么算成快照（纯函数，不碰 StoreKit）
//
//  · 把 S0 的 11 档现成快照各自「倒推」成 StoreKit 会给的事实，喂给 `SubscriptionSnapshotBuilder`，算出来必须与那一档逐字段相等
//    （= 真实现算出来的和稿图屏用的夹具是同一种形状，界面两边不用分叉）。
//  · 本地 `SKTestSession` 造不出来的几种：家人共享、状态取不到时的退路、优惠小表查不到、续订信息没给、宽限期两种交易形状。
//  · StoreKit 抛的错 → 购买的五种结果（契约 §4.3 的纸条表）。
//

import Testing
import Foundation
import StoreKit
@testable import finance

@Suite(.v7Serial) @MainActor
struct S1SnapshotBuilderTests {

    typealias Facts = SubscriptionStoreFacts
    typealias F = SubscriptionFixtures

    private let street50 = ["STREET50": SubscriptionOfferInfo(label: "STREET50", periods: 3)]
    private let money: (Decimal, String) -> String = { amount, code in
        STMoney.exact(NSDecimalNumber(decimal: amount).doubleValue, code)
    }
    private var catalog: Facts.Catalog {
        Facts.Catalog(price: Decimal(string: "2.99")!, displayPrice: "£2.99", currencyCode: "GBP", intro: F.intro)
    }
    private func id(_ n: Int) -> UInt64 { UInt64(2_000_000_000_000_000 + n) }
    private let trialOffer = Facts.Offer(id: nil, kind: .introductory, mode: .freeTrial)
    private let codeOffer = Facts.Offer(id: "STREET50", kind: .code, mode: .payAsYouGo)

    private func purchase(_ n: Int, _ start: Date, _ end: Date, _ price: String, offer: Facts.Offer? = nil,
                          revoked: Date? = nil) -> Facts.Purchase {
        Facts.Purchase(id: id(n), originalID: id(1), purchaseDate: start, expirationDate: end, price: Decimal(string: price),
                       currencyCode: "GBP", offer: offer, revocationDate: revoked)
    }

    /// 「订了一阵的人」的四笔（08.01 免费、09.01 / 10.01 / 11.01 各 £2.99）。
    private var regularHistory: [Facts.Purchase] {
        [purchase(1, F.day(2026, 8, 1), F.day(2026, 9, 1), "0", offer: trialOffer),
         purchase(2, F.day(2026, 9, 1), F.day(2026, 10, 1), "2.99"),
         purchase(3, F.day(2026, 10, 1), F.day(2026, 11, 1), "2.99"),
         purchase(4, F.day(2026, 11, 1), F.day(2026, 12, 1), "2.99")]
    }

    private func renewal(auto: Bool = true, reason: Facts.ExpirationReason? = nil, grace: Date? = nil, offer: Facts.Offer? = nil,
                         price: String = "2.99", start: Date? = nil) -> Facts.Renewal {
        Facts.Renewal(willAutoRenew: auto, expirationReason: reason, gracePeriodExpirationDate: grace, offer: offer,
                      renewalDate: F.day(2026, 12, 1), renewalPrice: Decimal(string: price), currencyCode: "GBP",
                      startDate: start ?? F.day(2026, 8, 1))
    }

    private func regular(_ state: Facts.RenewalState, _ renewal: Facts.Renewal, history: [Facts.Purchase]? = nil) -> Facts {
        let history = history ?? regularHistory
        return Facts(catalog: .ready, product: catalog, introEligible: false,
                     status: Facts.Status(state: state, latest: history.last!, renewal: renewal), history: history)
    }

    /// 每一档夹具倒推出来的事实。
    private func facts(for fixture: SubscriptionFixture) -> Facts {
        switch fixture {
        case .never:
            return Facts(catalog: .ready, product: catalog, introEligible: true)
        case .offline:
            return Facts(catalog: .unreachable)
        case .trial:
            let p = purchase(1, F.day(2026, 11, 1), F.day(2026, 12, 1), "0", offer: trialOffer)
            return Facts(catalog: .ready, product: catalog, introEligible: false,
                         status: Facts.Status(state: .subscribed, latest: p, renewal: renewal(start: F.day(2026, 11, 1))), history: [p])
        case .active:
            return regular(.subscribed, renewal())
        case .cancelled:
            return regular(.subscribed, renewal(auto: false))
        case .grace:
            return regular(.inGracePeriod, renewal(grace: F.day(2026, 12, 17)))
        case .retry:
            return regular(.inBillingRetryPeriod, renewal(grace: F.day(2026, 12, 17)))
        case .expired:
            return regular(.expired, renewal(auto: false, reason: .autoRenewDisabled))
        case .revoked:
            var history = regularHistory
            history[3].revocationDate = F.day(2026, 11, 5)            // 新稿 133：11.05 退了 11.01 那一笔（夹具 S4 跟着改）
            return regular(.revoked, renewal(auto: false), history: history)
        case .promo:
            return regular(.subscribed, renewal(offer: codeOffer, price: "1.49"))
        case .promoNew:
            let p = purchase(1, F.day(2026, 11, 1), F.day(2026, 12, 1), "1.49", offer: codeOffer)
            return Facts(catalog: .ready, product: catalog, introEligible: false,
                         status: Facts.Status(state: .subscribed, latest: p,
                                              renewal: renewal(offer: codeOffer, price: "1.49", start: F.day(2026, 11, 1))),
                         history: [p])
        }
    }

    private func build(_ facts: Facts, offers: [String: SubscriptionOfferInfo]? = nil, now: Date? = nil) -> SubscriptionSnapshot {
        SubscriptionSnapshotBuilder.snapshot(from: facts, offers: offers ?? street50, now: now ?? F.day(2026, 12, 20), money: money)
    }

    // MARK: - 11 档：算出来的 = 夹具

    @Test func everyFixtureComesOutOfTheBuilderIdentical() {
        for fixture in SubscriptionFixture.allCases {
            let built = build(facts(for: fixture))
            let wanted = fixture.snapshot
            if built != wanted {
                Issue.record("\(fixture.rawValue) 对不上：\n算出来 \(built)\n夹具　 \(wanted)")
            }
            let problems = built.inconsistencies
            #expect(problems.isEmpty, "\(fixture.rawValue) 不自洽")
        }
    }

    @Test func stateTableFollowsRenewalState() {
        // 契约 §4.1：八档各从哪来。
        #expect(build(facts(for: .never)).state == .never)
        #expect(build(facts(for: .trial)).state == .trial)
        #expect(build(facts(for: .active)).state == .active)
        #expect(build(facts(for: .cancelled)).state == .cancelled)
        #expect(build(facts(for: .grace)).state == .gracePeriod)
        #expect(build(facts(for: .retry)).state == .billingRetry)
        #expect(build(facts(for: .expired)).state == .expired)
        #expect(build(facts(for: .revoked)).state == .revoked)
        // 免费期里取消 = 已取消（`period.kind` 还是免费试用）。
        var trial = facts(for: .trial)
        trial.status?.renewal?.willAutoRenew = false
        let cancelledTrial = build(trial)
        #expect(cancelledTrial.state == .cancelled)
        #expect(cancelledTrial.period?.kind == .freeTrial)
        #expect(cancelledTrial.nextCharge == nil)
        #expect(cancelledTrial.reminder?.kind == .accessEnding)
        // SDK 以后多出来的状态：当成没在订。
        let unknown = build(regular(.unknown, renewal()))
        #expect(unknown.cloudEntitled == false)
        #expect(unknown.state == .expired)
    }

    // MARK: - 到期的那一次（F8-36、45）

    @Test func lapseIdentityIsThePeriodEnd() {
        // 同一期：重试期 → 到期（扣款没成）→ 事后退款，`periodEnd` 不变 ⇒ 同一次。
        let retry = build(facts(for: .retry)).lapse
        let expiredForBilling = build(regular(.expired, renewal(auto: true, reason: .billingError, grace: F.day(2026, 12, 17)))).lapse
        var refundedHistory = regularHistory
        refundedHistory[3].revocationDate = F.day(2026, 12, 20)
        let refunded = build(regular(.revoked, renewal(auto: false), history: refundedHistory)).lapse
        #expect(retry?.id == expiredForBilling?.id)
        #expect(retry?.id == refunded?.id)
        #expect(retry?.reason == .billing)
        #expect(expiredForBilling?.reason == .billing)
        #expect(expiredForBilling?.date == F.day(2026, 12, 17))          // 有宽限期：联网停在宽限期截止那天
        #expect(refunded?.reason == .refunded)
        #expect(refunded?.date == F.day(2026, 12, 20))
        // 取消后到期：停在这一期到的那天；别的原因归「别的」。
        #expect(build(facts(for: .expired)).lapse?.date == F.day(2026, 12, 1))
        #expect(build(regular(.expired, renewal(auto: false, reason: .productUnavailable))).lapse?.reason == .other)
        #expect(build(regular(.expired, renewal(auto: false, reason: .didNotConsentToPriceIncrease))).lapse?.reason == .other)
        // 重新订过再到期：最后一笔换了 ⇒ 新的一次。
        var again = regularHistory
        again.append(purchase(5, F.day(2027, 1, 10), F.day(2027, 2, 10), "2.99"))
        let second = build(regular(.expired, renewal(auto: false, reason: .autoRenewDisabled), history: again), now: F.day(2027, 3, 1)).lapse
        #expect(second?.id != retry?.id)
        #expect(second?.periodEnd == F.day(2027, 2, 10))
        // 订着的时候没有。
        #expect(build(facts(for: .active)).lapse == nil)
        #expect(build(facts(for: .grace)).lapse == nil)
    }

    // MARK: - 宽限期里「本来该哪天扣」

    @Test func graceDueDateHandlesBothTransactionShapes() {
        // 真的 App Store：最新那一笔是已经到期的上一期 ⇒ 本来该扣的那天 = 它到期那天。
        let real = build(facts(for: .grace), now: F.day(2026, 12, 3))
        #expect(real.nextCharge?.date == F.day(2026, 12, 1))
        #expect(real.graceUntil == F.day(2026, 12, 17))
        // 本机 SKTestSession：先造出「没扣成的那一笔」（12.01 买、01.01 到期）⇒ = 那一笔的购买日。
        var history = regularHistory
        history.append(purchase(5, F.day(2026, 12, 1), F.day(2027, 1, 1), "2.99"))
        let local = build(regular(.inGracePeriod, renewal(grace: F.day(2026, 12, 17)), history: history), now: F.day(2026, 12, 3))
        #expect(local.nextCharge?.date == F.day(2026, 12, 1))
        // 宽限期截止日苹果没给：状态照样是宽限期，那一格空着（界面不印「还能用到」）。
        let noDate = build(regular(.inGracePeriod, renewal()))
        #expect(noDate.state == .gracePeriod)
        #expect(noDate.graceUntil == nil)
        #expect(noDate.cloudEntitled)
    }

    @Test func billingRetryInTheLocalShapeStopsOnTheDueDay() {
        // 本机 SKTestSession 的重试期：最新那一笔是「没扣成的那一笔」（12.01 买、01.01 到期）。联网停在本来该扣的那天，
        // 「哪一次」也认那一天 —— 之后它到期时到期日被改回购买日（量到的），还是同一个值 ⇒ 同一次。
        var history = regularHistory
        history.append(purchase(5, F.day(2026, 12, 1), F.day(2027, 1, 1), "2.99"))
        let retry = build(regular(.inBillingRetryPeriod, renewal(), history: history), now: F.day(2026, 12, 3))
        #expect(retry.lapse?.periodEnd == F.day(2026, 12, 1))
        #expect(retry.lapse?.date == F.day(2026, 12, 1))
        #expect(retry.nextCharge?.date == F.day(2026, 12, 1))
        history[4].expirationDate = F.day(2026, 12, 1)
        let expired = build(regular(.expired, renewal(auto: false, reason: .billingError), history: history), now: F.day(2026, 12, 3))
        #expect(expired.lapse?.id == retry.lapse?.id)
    }

    @Test func aPurchaseStillWaitingForApprovalIsNotALapse() {
        // 等批准中：本机给的是一份「到期」的状态，可那笔交易的到期日在将来。不算订过、不出「到期了」的纸条。
        let waiting = purchase(1, F.day(2026, 11, 1), F.day(2026, 12, 1), "0", offer: trialOffer)
        let s = build(Facts(catalog: .ready, product: catalog, introEligible: true,
                            status: Facts.Status(state: .expired, latest: waiting, renewal: renewal(auto: false)), history: [waiting]),
                      now: F.day(2026, 11, 1).addingTimeInterval(60))
        #expect(s.state == .never)
        #expect(s.lapse == nil)
        #expect(s.charges.isEmpty)
        #expect(s.cloudEntitled == false)
        #expect(s.introEligible == true)
        #expect(s.inconsistencies.isEmpty)
        // 真到期的（到期日已经过了）照常是到期。
        #expect(build(facts(for: .expired)).state == .expired)
    }

    // MARK: - 优惠码

    @Test func offerWithoutTheTableOnlySaysWhatStoreKitSays() {
        // 小表查不到：不印码名、不印期数、不知道哪天回到原价；这一期扣了多少、下次扣多少照实。
        let promo = build(facts(for: .promo), offers: [:])
        #expect(promo.offer?.source == .code)
        #expect(promo.offer?.id == "STREET50")
        #expect(promo.offer?.label == nil)
        #expect(promo.offer?.periodsTotal == nil)
        #expect(promo.offer?.periodsLeft == nil)
        #expect(promo.offer?.endsAt == nil)
        #expect(promo.offer?.price?.display == "£1.49")
        #expect(promo.nextCharge?.price?.display == "£1.49")
        #expect(promo.isOnOffer)
        #expect(promo.reminder == nil)                                   // 不知道哪天回到原价 ⇒ 没有那一次提醒
        // 最后一个优惠期（本机量到的形状）：这一笔带优惠、续订信息不带优惠、下次扣标准价 ⇒ 下次续订那天回到原价，提前 3 天提醒。
        let third = purchase(3, F.day(2027, 1, 1), F.day(2027, 2, 1), "1.49", offer: codeOffer)
        var r = renewal(start: F.day(2026, 11, 1))
        r.renewalDate = F.day(2027, 2, 1)
        let last = build(Facts(catalog: .ready, product: catalog, introEligible: false,
                               status: Facts.Status(state: .subscribed, latest: third, renewal: r), history: [third]),
                         offers: [:], now: F.day(2027, 1, 20))
        #expect(last.offer?.timing == .current)
        #expect(last.offer?.periodsLeft == 0)
        #expect(last.offer?.endsAt == F.day(2027, 2, 1))
        #expect(last.reminder?.kind == .offerEnding)
        #expect(last.reminder?.price?.display == "£2.99")
        #expect(last.nextCharge?.price?.display == "£2.99")
    }

    @Test func offerPeriodsCountDownWithTheTable() {
        // 稿图 123：11.01 用码，12.01 · 01.01 各扣 £1.49，02.01 回到 £2.99。三期各自「还剩几次」。
        var history: [Facts.Purchase] = []
        let starts = [F.day(2026, 11, 1), F.day(2026, 12, 1), F.day(2027, 1, 1), F.day(2027, 2, 1)]
        for n in 0..<3 {
            history.append(purchase(n + 1, starts[n], starts[n + 1], "1.49", offer: codeOffer))
            var r = renewal(offer: n < 2 ? codeOffer : nil, price: n < 2 ? "1.49" : "2.99", start: starts[0])
            r.renewalDate = starts[n + 1]
            let s = build(Facts(catalog: .ready, product: catalog, introEligible: false,
                                status: Facts.Status(state: .subscribed, latest: history.last!, renewal: r), history: history),
                          now: starts[n].addingTimeInterval(86_400))
            #expect(s.offer?.periodsTotal == 3)
            #expect(s.offer?.periodsLeft == 2 - n)
            #expect(s.offer?.endsAt == F.day(2027, 2, 1))
            #expect(s.offer?.label == "STREET50")
            #expect(s.totalPaid?.amount == Decimal(string: "1.49")! * Decimal(n + 1))
            #expect(s.reminder?.fireDate == SubscriptionReminder.fireDate(before: F.day(2027, 2, 1)))
            #expect(s.inconsistencies.isEmpty)
        }
        // 已取消的人不带「下一次续订上的优惠」；没在订的人不带优惠。
        var cancelled = facts(for: .promo)
        cancelled.status?.renewal?.willAutoRenew = false
        #expect(build(cancelled).offer == nil)
        var expired = facts(for: .promoNew)
        expired.status?.state = .expired
        #expect(build(expired).offer == nil)
    }

    // MARK: - StoreKit 给不全的时候

    @Test func familySharedIsFlagged() {
        var shared = facts(for: .active)
        shared.status?.latest.familyShared = true
        let s = build(shared)
        #expect(s.isFamilyShared)
        #expect(s.cloudEntitled)                                         // 家人共享来的照样能联网
        #expect(build(facts(for: .active)).isFamilyShared == false)
    }

    @Test func missingRenewalInfoStillEntitlesButInventsNoPrice() {
        // 状态取不到时的退路：只知道「现在订着、这一期到哪天」。
        let p = regularHistory.last!
        let s = build(Facts(catalog: .unreachable, product: nil, introEligible: nil,
                            status: Facts.Status(state: .subscribed, latest: p, renewal: nil), history: regularHistory))
        #expect(s.cloudEntitled)
        #expect(s.state == .active)
        #expect(s.price == nil)                                          // 价钱没取到：不写数（F8-33）
        #expect(s.catalog == .unreachable)
        #expect(s.nextCharge?.date == F.day(2026, 12, 1))
        #expect(s.nextCharge?.price == nil)                              // 下次扣多少不知道：不编
        #expect(s.since == nil)
        #expect(s.period?.paid?.display == "£2.99")                      // 交易上自己带着币种和数
        #expect(s.totalPaid?.display == "£8.97")
    }

    @Test func pricesAreNeverGuessed() {
        // 有一笔没给价钱 ⇒ 不印「一共付了」；那一行自己也没有数。
        var partial = facts(for: .active)
        partial.history[2].price = nil
        let s = build(partial)
        #expect(s.totalPaid == nil)
        #expect(s.charges.first { $0.id == String(id(3)) }?.amount == nil)
        // 币种不止一种 ⇒ 不相加。
        var mixed = facts(for: .active)
        mixed.history[1].currencyCode = "EUR"
        #expect(build(mixed).totalPaid == nil)
        // 最新那一笔不在记录里也补上；新的在前。
        var missing = facts(for: .active)
        missing.history.removeLast()
        let patched = build(missing)
        #expect(patched.charges.map(\.id) == [4, 3, 2, 1].map { String(id($0)) })
        // 订着的人不再谈首月免费，哪怕苹果那边说还能用（本机 SKTestSession 就一直说能）。
        var eligible = facts(for: .active)
        eligible.introEligible = true
        #expect(build(eligible).introEligible == false)
        var lapsed = facts(for: .expired)
        lapsed.introEligible = true
        #expect(build(lapsed).introEligible == true)                     // 没在订的照苹果说的
    }

    // MARK: - 购买时 StoreKit 抛的错 → 五种结果（契约 §4.3）

    @Test func purchaseErrorsMapOntoTheNotesTable() {
        typealias S = StoreKitSubscriptionService
        #expect(S.purchaseResult(for: StoreKitError.userCancelled) == .userCancelled)
        #expect(S.purchaseResult(for: StoreKitError.networkError(URLError(.notConnectedToInternet))) == .storeUnavailable)
        func reason(_ error: Error) -> SubscriptionPurchaseFailure.Reason? {
            if case .failed(let failure) = S.purchaseResult(for: error) { return failure.reason }
            return nil
        }
        #expect(reason(StoreKitError.notAvailableInStorefront) == .notAvailableInStorefront)
        #expect(reason(StoreKitError.unknown) == .unknown)
        #expect(reason(StoreKitError.notEntitled) == .unknown)
        #expect(reason(Product.PurchaseError.purchaseNotAllowed) == .notAllowed)
        #expect(reason(Product.PurchaseError.productUnavailable) == .productUnavailable)
        #expect(reason(Product.PurchaseError.ineligibleForOffer) == .ineligibleForOffer)
        #expect(reason(Product.PurchaseError.invalidOfferSignature) == .unknown)
        #expect(reason(URLError(.timedOut)) == .unknown)
    }
}
