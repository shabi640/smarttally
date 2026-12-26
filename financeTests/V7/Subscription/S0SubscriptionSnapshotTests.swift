//
//  S0SubscriptionSnapshotTests.swift
//  financeTests · v7 第三轮 · 单元 S0 —— 订阅快照的派生与现成快照
//
//  · `cloudEntitled`：八档里哪四档能联网（RULINGS F8-32 / 任务书 S0）。
//  · 提醒日：那一天往前 3 天的上午 10 点（稿图 108 / 109；F8 没改），各档现成快照的提醒日照稿图（11.28 / 01.29 / 02.26）。
//  · 现成快照自洽（`inconsistencies` 为空）、数照稿图（£2.99 · £8.97 · £1.49 · 12.01 · 12.17 · 03.01 …）。
//  · 「哪一次到期」的标识：重试期 → 到期是同一次；重新订过再到期是新的一次（F8-45）。
//  · 还没订的人的预告（99 / 111）。
//  纯值类型，不碰全局；日历显式给（伦敦）或用 `StreetClock.calendar`（跑测试时钉在 Europe/London）。
//

import Testing
import Foundation
@testable import finance

@Suite
struct S0SubscriptionSnapshotTests {

    private func day(_ y: Int, _ m: Int, _ d: Int, _ hour: Int = 9, _ minute: Int = 41) -> Date {
        var comps = DateComponents()
        comps.year = y; comps.month = m; comps.day = d; comps.hour = hour; comps.minute = minute
        return StreetClock.calendar.date(from: comps)!
    }

    private func calendar(_ zone: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: zone)!
        return c
    }

    // MARK: - 商品编号

    @Test func productIDIsTheRuledOne() {
        #expect(SubscriptionProduct.monthlyID == "mingzhouli.paylog.personal.finance.monthly")
    }

    // MARK: - 能不能联网

    @Test func cloudEntitledFollowsTheFourStates() {
        let entitled: Set<SubscriptionState> = [.trial, .active, .cancelled, .gracePeriod]
        #expect(SubscriptionState.allCases.count == 8)
        for state in SubscriptionState.allCases {
            #expect(state.cloudEntitled == entitled.contains(state), "\(state.rawValue)")
            #expect(SubscriptionSnapshot(state: state).cloudEntitled == entitled.contains(state), "\(state.rawValue)")
        }
    }

    @Test func fixturesMapToStatesAndEntitlement() {
        let expected: [SubscriptionFixture: (SubscriptionState, Bool)] = [
            .never: (.never, false), .offline: (.never, false), .trial: (.trial, true), .active: (.active, true),
            .cancelled: (.cancelled, true), .grace: (.gracePeriod, true), .retry: (.billingRetry, false),
            .expired: (.expired, false), .revoked: (.revoked, false), .promo: (.active, true), .promoNew: (.active, true),
        ]
        #expect(expected.count == SubscriptionFixture.allCases.count)
        for fixture in SubscriptionFixture.allCases {
            let want = expected[fixture]
            let snapshot = fixture.snapshot
            #expect(snapshot.state == want?.0, "\(fixture.rawValue)")
            #expect(fixture.state == want?.0, "\(fixture.rawValue)")
            #expect(snapshot.cloudEntitled == want?.1, "\(fixture.rawValue)")
        }
    }

    // MARK: - 现成快照自洽

    @Test func everyFixtureIsSelfConsistent() {
        for fixture in SubscriptionFixture.allCases {
            let problems = fixture.snapshot.inconsistencies
            #expect(problems.isEmpty, "\(fixture.rawValue): \(problems)")
        }
        #expect(SubscriptionSnapshot.notLoaded.inconsistencies.isEmpty)
    }

    @Test func inconsistenciesCatchBrokenSnapshots() {
        var noPeriod = SubscriptionFixture.active.snapshot
        noPeriod.period = nil
        #expect(noPeriod.inconsistencies.isEmpty == false)

        var cancelledButRenews = SubscriptionFixture.cancelled.snapshot
        cancelledButRenews.autoRenews = true
        #expect(cancelledButRenews.inconsistencies.isEmpty == false)

        var expiredNoLapse = SubscriptionFixture.expired.snapshot
        expiredNoLapse.lapse = nil
        #expect(expiredNoLapse.inconsistencies.isEmpty == false)

        var activeWithLapse = SubscriptionFixture.active.snapshot
        activeWithLapse.lapse = SubscriptionFixture.expired.snapshot.lapse
        #expect(activeWithLapse.inconsistencies.isEmpty == false)

        var wrongTotal = SubscriptionFixture.active.snapshot
        wrongTotal.totalPaid = SubscriptionFixtures.money("9.99")
        #expect(wrongTotal.inconsistencies.isEmpty == false)

        var priceWithoutCatalog = SubscriptionFixture.never.snapshot
        priceWithoutCatalog.catalog = .unreachable
        #expect(priceWithoutCatalog.inconsistencies.isEmpty == false)

        var oldestFirst = SubscriptionFixture.active.snapshot
        oldestFirst.charges.reverse()
        #expect(oldestFirst.inconsistencies.isEmpty == false)

        var graceNoDate = SubscriptionFixture.grace.snapshot
        graceNoDate.graceUntil = nil
        #expect(graceNoDate.inconsistencies.isEmpty == false)
    }

    // MARK: - 稿图的数

    @Test func neverAndOfflineCarryWhatThePaywallNeeds() {
        let never = SubscriptionFixture.never.snapshot
        #expect(never.catalog == .ready)
        #expect(never.price?.display == "£2.99")
        #expect(never.price?.amount == Decimal(string: "2.99"))
        #expect(never.price?.currencyCode == "GBP")
        #expect(never.introEligible == true)
        #expect(never.intro?.mode == .freeTrial)
        #expect(never.intro?.price.isFree == true)
        #expect(never.intro?.price.display == "£0.00")
        #expect(never.period == nil)
        #expect(never.charges.isEmpty)
        #expect(never.lapse == nil)
        #expect(never.reminder == nil)

        let offline = SubscriptionFixture.offline.snapshot
        #expect(offline.catalog == .unreachable)
        #expect(offline.price == nil)
        #expect(offline.intro == nil)
        #expect(offline.introEligible == nil)
    }

    @Test func trialMatchesScreens101And103() {
        let s = SubscriptionFixture.trial.snapshot
        #expect(s.period?.start == day(2026, 11, 1))
        #expect(s.period?.end == day(2026, 12, 1))
        #expect(s.period?.kind == .freeTrial)
        #expect(s.period?.paid?.display == "£0.00")
        #expect(s.autoRenews)
        #expect(s.nextCharge?.date == day(2026, 12, 1))
        #expect(s.nextCharge?.price?.display == "£2.99")
        #expect(s.since == day(2026, 11, 1))
        #expect(s.charges.count == 1)
        #expect(s.totalPaid?.display == "£0.00")
        #expect(s.introEligible == false)
        #expect(s.isOnOffer == false)
    }

    @Test func activeMatchesScreen104() {
        let s = SubscriptionFixture.active.snapshot
        #expect(s.since == day(2026, 8, 1))
        #expect(s.charges.map(\.date) == [day(2026, 11, 1), day(2026, 10, 1), day(2026, 9, 1), day(2026, 8, 1)])
        #expect(s.charges.map(\.kind) == [.standard, .standard, .standard, .freeTrial])
        #expect(s.charges.map { $0.amount?.display } == ["£2.99", "£2.99", "£2.99", "£0.00"])
        #expect(Set(s.charges.map(\.id)).count == 4)
        #expect(s.totalPaid?.display == "£8.97")
        #expect(s.totalPaid?.amount == Decimal(string: "8.97"))
        #expect(s.nextCharge?.date == day(2026, 12, 1))
        #expect(s.nextCharge?.price?.display == "£2.99")
        #expect(s.period?.kind == .standard)
        #expect(s.offer == nil)
        #expect(s.lapse == nil)
        #expect(s.isFamilyShared == false)
    }

    @Test func cancelledGraceRetryExpiredRevoked() {
        let cancelled = SubscriptionFixture.cancelled.snapshot
        #expect(cancelled.autoRenews == false)
        #expect(cancelled.nextCharge == nil)
        #expect(cancelled.period?.end == day(2026, 12, 1))
        #expect(cancelled.totalPaid?.display == "£8.97")

        let grace = SubscriptionFixture.grace.snapshot
        #expect(grace.graceUntil == day(2026, 12, 17))
        #expect(grace.nextCharge?.date == day(2026, 12, 1))          // 没扣成的那一笔：本来该扣的那天
        #expect(grace.nextCharge?.price?.display == "£2.99")
        #expect(grace.lapse == nil)

        let retry = SubscriptionFixture.retry.snapshot
        #expect(retry.lapse?.reason == .billing)
        #expect(retry.lapse?.periodEnd == day(2026, 12, 1))
        #expect(retry.lapse?.date == day(2026, 12, 17))

        let expired = SubscriptionFixture.expired.snapshot
        #expect(expired.lapse?.reason == .cancelled)
        #expect(expired.lapse?.date == day(2026, 12, 1))
        #expect(expired.introEligible == false)
        #expect(expired.nextCharge == nil)

        let revoked = SubscriptionFixture.revoked.snapshot
        #expect(revoked.lapse?.reason == .refunded)
        #expect(revoked.charges.first?.refunded == true)
        #expect(revoked.totalPaid?.display == "£5.98")
    }

    @Test func promoMatchesScreens123And125() {
        let promo = SubscriptionFixture.promo.snapshot
        #expect(promo.isOnOffer)
        #expect(promo.offer?.source == .code)
        #expect(promo.offer?.label == "STREET50")
        #expect(promo.offer?.timing == .nextRenewal)
        #expect(promo.offer?.price?.display == "£1.49")
        #expect(promo.offer?.periodsTotal == 3)
        #expect(promo.offer?.periodsLeft == 3)
        #expect(promo.offer?.endsAt == day(2027, 3, 1))
        #expect(promo.nextCharge?.date == day(2026, 12, 1))
        #expect(promo.nextCharge?.price?.display == "£1.49")
        #expect(promo.totalPaid?.display == "£8.97")

        let fresh = SubscriptionFixture.promoNew.snapshot
        #expect(fresh.offer?.timing == .current)
        #expect(fresh.offer?.periodsLeft == 2)
        #expect(fresh.offer?.endsAt == day(2027, 2, 1))
        #expect(fresh.period?.kind == .offer)
        #expect(fresh.period?.paid?.display == "£1.49")
        #expect(fresh.charges.map(\.offerID) == ["STREET50"])
        #expect(fresh.totalPaid?.display == "£1.49")
        #expect(fresh.nextCharge?.price?.display == "£1.49")
    }

    // MARK: - 提醒日

    @Test func reminderFiresThreeDaysBeforeAtTen() {
        let london = calendar("Europe/London")
        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int, _ cal: Calendar) -> Date {
            var comps = DateComponents()
            comps.year = y; comps.month = m; comps.day = d; comps.hour = h; comps.minute = min
            return cal.date(from: comps)!
        }
        #expect(SubscriptionReminder.leadDays == 3)
        #expect(SubscriptionReminder.fireHour == 10)
        // 12.01 → 11.28 10:00（稿图 99 / 101 / 108）；那天几点扣都一样。
        for hour in [0, 9, 23] {
            let fire = SubscriptionReminder.fireDate(before: at(2026, 12, 1, hour, 41, london), calendar: london)
            #expect(fire == at(2026, 11, 28, 10, 0, london), "\(hour)")
        }
        // 跨月、跨年、跨夏令时切换（伦敦 2027-03-28 拨快）：仍是当地 10:00。
        #expect(SubscriptionReminder.fireDate(before: at(2027, 2, 1, 9, 41, london), calendar: london) == at(2027, 1, 29, 10, 0, london))
        #expect(SubscriptionReminder.fireDate(before: at(2027, 3, 1, 9, 41, london), calendar: london) == at(2027, 2, 26, 10, 0, london))
        #expect(SubscriptionReminder.fireDate(before: at(2027, 1, 2, 9, 41, london), calendar: london) == at(2026, 12, 30, 10, 0, london))
        #expect(SubscriptionReminder.fireDate(before: at(2027, 3, 30, 9, 41, london), calendar: london) == at(2027, 3, 27, 10, 0, london))
        // 换个时区：按那个时区的日子与钟点算。
        let tokyo = calendar("Asia/Tokyo")
        #expect(SubscriptionReminder.fireDate(before: at(2026, 12, 1, 0, 30, tokyo), calendar: tokyo) == at(2026, 11, 28, 10, 0, tokyo))
        // 最晚哪天取消：前一天。
        #expect(SubscriptionReminder.dayBefore(at(2026, 12, 1, 9, 41, london), calendar: london) == at(2026, 11, 30, 0, 0, london))
    }

    @Test func fixtureRemindersMatchTheMockups() throws {
        // 首月免费：11.28 提醒，12.01 第一次扣 £2.99。
        let trial = try #require(SubscriptionFixture.trial.snapshot.reminder)
        #expect(trial.kind == .trialEnding)
        #expect(trial.eventDate == day(2026, 12, 1))
        #expect(trial.fireDate == day(2026, 11, 28, 10, 0))
        #expect(trial.price?.display == "£2.99")
        #expect(trial.lastCancelDay() == day(2026, 11, 30, 0, 0))
        // 已取消：最后 3 天一张「12.01 到期」，不扣钱。
        let cancelled = try #require(SubscriptionFixture.cancelled.snapshot.reminder)
        #expect(cancelled.kind == .accessEnding)
        #expect(cancelled.fireDate == day(2026, 11, 28, 10, 0))
        #expect(cancelled.price == nil)
        // 优惠码（已经在订的人）：03.01 回到原价，02.26 提醒（稿图 125）。
        let promo = try #require(SubscriptionFixture.promo.snapshot.reminder)
        #expect(promo.kind == .offerEnding)
        #expect(promo.eventDate == day(2027, 3, 1))
        #expect(promo.fireDate == day(2027, 2, 26, 10, 0))
        #expect(promo.price?.display == "£2.99")
        // 优惠码（新来的人）：02.01 回到原价，01.29 提醒（稿图 123）。
        let fresh = try #require(SubscriptionFixture.promoNew.snapshot.reminder)
        #expect(fresh.kind == .offerEnding)
        #expect(fresh.fireDate == day(2027, 1, 29, 10, 0))
        // 没有该提醒的事。
        for fixture in [SubscriptionFixture.never, .offline, .active, .grace, .retry, .expired, .revoked] {
            #expect(fixture.snapshot.reminder == nil, "\(fixture.rawValue)")
        }
        // 标识：同一件事同一个，不同的事不同。
        #expect(trial.id == SubscriptionFixture.trial.snapshot.reminder?.id)
        #expect(Set([trial.id, cancelled.id, promo.id, fresh.id]).count == 4)
    }

    @Test func reminderShowsFromFireTimeUntilTheDay() throws {
        let r = try #require(SubscriptionFixture.trial.snapshot.reminder)
        #expect(r.isShowing(now: day(2026, 11, 28, 9, 59)) == false)
        #expect(r.isShowing(now: day(2026, 11, 28, 10, 0)))
        #expect(r.isShowing(now: day(2026, 11, 30, 23, 59)))
        #expect(r.isShowing(now: day(2026, 12, 1, 9, 40)))
        #expect(r.isShowing(now: day(2026, 12, 1, 9, 41)) == false)
    }

    @Test func reminderNeedsAutoRenewAndAnOfferEnd() {
        // 优惠的结束日给不出（小表里没有）⇒ 没法提醒，不编。
        var promo = SubscriptionFixture.promo.snapshot
        promo.offer?.endsAt = nil
        #expect(promo.reminder == nil)
        // 首月免费里没给下一笔的日子 ⇒ 退到这一期的结束日。
        var trial = SubscriptionFixture.trial.snapshot
        trial.nextCharge = nil
        #expect(trial.reminder?.eventDate == day(2026, 12, 1))
    }

    // MARK: - 哪一次到期

    @Test func lapseIdentityIsPerExpiry() throws {
        let retry = try #require(SubscriptionFixture.retry.snapshot.lapse)
        let expired = try #require(SubscriptionFixture.expired.snapshot.lapse)
        let revoked = try #require(SubscriptionFixture.revoked.snapshot.lapse)
        // 同一期（到 12.01 的那一期）：重试期、到期、退款，是同一次。
        #expect(retry.id == expired.id)
        #expect(revoked.id == expired.id)
        // 重新订过、下一期（到 01.03）再到期：新的一次。
        let later = SubscriptionLapse(periodEnd: day(2027, 1, 3), date: day(2027, 1, 3), reason: .cancelled)
        #expect(later.id != expired.id)
    }

    // MARK: - 还没订的人的预告

    @Test func projectionForNewAndReturningPeople() throws {
        // 新来的人 11.01 订：今天 £0.00、11.28 提醒、12.01 第一次扣（稿图 99）。
        let fresh = try #require(SubscriptionFixture.never.snapshot.projection(now: day(2026, 11, 1)))
        #expect(fresh.usesIntro)
        #expect(fresh.dueToday.display == "£0.00")
        #expect(fresh.firstStandardCharge == day(2026, 12, 1))
        #expect(fresh.reminderDate == day(2026, 11, 28, 10, 0))
        // 回来的人 12.03 续上：今天扣 £2.99，没有免费期也没有提醒（稿图 111）。
        let back = try #require(SubscriptionFixture.expired.snapshot.projection(now: day(2026, 12, 3)))
        #expect(back.usesIntro == false)
        #expect(back.dueToday.display == "£2.99")
        #expect(back.firstStandardCharge == day(2026, 12, 3))
        #expect(back.reminderDate == nil)
        // 价钱没取到：不预告（不写数）。已经订着：不预告。
        #expect(SubscriptionFixture.offline.snapshot.projection(now: day(2026, 11, 1)) == nil)
        #expect(SubscriptionFixture.active.snapshot.projection(now: day(2026, 11, 24)) == nil)
        // 能不能用首月免费还不知道：按用不上算（不许诺免费）。
        var unknown = SubscriptionFixture.never.snapshot
        unknown.introEligible = nil
        #expect(unknown.projection(now: day(2026, 11, 1))?.usesIntro == false)
    }

    @Test func introEndUsesCalendarMonths() {
        let intro = SubscriptionFixtures.intro
        #expect(intro.end(from: day(2026, 11, 1)) == day(2026, 12, 1))
        #expect(intro.end(from: day(2027, 1, 31)) == day(2027, 2, 28))        // 月底：落在下个月的最后一天
        let week = SubscriptionIntro(mode: .freeTrial, price: SubscriptionFixtures.free, unit: .week, value: 1, count: 2)
        #expect(week.end(from: day(2026, 11, 1)) == day(2026, 11, 15))
    }
}
