//
//  S0SubscriptionCenterTests.swift
//  financeTests · v7 第三轮 · 单元 S0 —— 启动参数选状态、默认值、假实现、中心（闸 / 信号 / 到期纸条 / 月费开关）
//
//  · 启动：正式构建永远用生产的实现；DEBUG 里夹具与单测默认「订阅中」，`-v7Sub` 能指定任意一档（任务书 S0 第 3 条、COMMON-R3 第 7 条）。
//  · 这个进程（单测宿主）里 `SubscriptionCenter.shared` 就是假实现 —— 现有套件因此照旧。
//  · 占位实现：永远没订过、价钱没取到。
//  · 假实现：五种购买结果、恢复、兑码、管理弹层各自把快照变成什么；排演的顺序；调用记录；凭据。
//  · 中心：闸跟着快照当场变（任何线程读得到）；「该出订阅页了」的信号；到期纸条每次到期一次；月费开关默认开、能关、记得住。
//  碰全局的那几条（`SubscriptionCenter.shared` / `SubscriptionGate`）用完都换回去；整套 `.v7Serial`。
//

import Testing
import Foundation
import Observation
@testable import finance

@Suite(.v7Serial) @MainActor
struct S0SubscriptionCenterTests {

    private func day(_ y: Int, _ m: Int, _ d: Int, _ hour: Int = 9, _ minute: Int = 41) -> Date {
        var comps = DateComponents()
        comps.year = y; comps.month = m; comps.day = d; comps.hour = hour; comps.minute = minute
        return StreetClock.calendar.date(from: comps)!
    }

    /// `withObservationTracking` 的 onChange 是 @Sendable 的，数数用它（都在主线程上调）。
    private final class Counter: @unchecked Sendable {
        private(set) var count = 0
        func bump() { count += 1 }
    }

    private func fake(_ fixture: SubscriptionFixture, now: Date) -> ScriptedSubscriptionService {
        let service = ScriptedSubscriptionService(fixture)
        service.clock = { now }
        return service
    }

    // MARK: - 启动参数与默认值

    @Test func launchModeTable() {
        typealias L = SubscriptionLaunch
        // 正式构建：什么参数都不认。
        #expect(L.mode(sub: nil, mockupFixture: false, underTest: false, debugBuild: false) == .production)
        #expect(L.mode(sub: "active", mockupFixture: true, underTest: true, debugBuild: false) == .production)
        // DEBUG：夹具 / 单测默认「订阅中」；从 Xcode 直接运行 = 生产的实现。
        #expect(L.mode(sub: nil, mockupFixture: true, underTest: false, debugBuild: true) == .scripted(.active))
        #expect(L.mode(sub: nil, mockupFixture: false, underTest: true, debugBuild: true) == .scripted(.active))
        #expect(L.mode(sub: nil, mockupFixture: false, underTest: false, debugBuild: true) == .production)
        // DEBUG：`-v7Sub` 指定任意一档（夹具内外都认），名字不分大小写。
        for fixture in SubscriptionFixture.allCases {
            #expect(L.mode(sub: fixture.rawValue, mockupFixture: true, underTest: false, debugBuild: true) == .scripted(fixture))
            #expect(L.mode(sub: fixture.rawValue.uppercased(), mockupFixture: false, underTest: false, debugBuild: true) == .scripted(fixture))
        }
        // `live` = 生产的实现；不认识的名字 = 照没给处理。
        #expect(L.mode(sub: "live", mockupFixture: true, underTest: true, debugBuild: true) == .production)
        #expect(L.mode(sub: "nonsense", mockupFixture: true, underTest: false, debugBuild: true) == .scripted(.active))
        #expect(L.mode(sub: "nonsense", mockupFixture: false, underTest: false, debugBuild: true) == .production)
    }

    @Test func fixtureLaunchNames() {
        let names = SubscriptionFixture.allCases.map(\.rawValue)
        #expect(names == ["never", "offline", "trial", "active", "cancelled", "grace", "retry", "expired", "revoked", "promo", "promo-new"])
        for fixture in SubscriptionFixture.allCases {
            #expect(SubscriptionFixture(launchName: fixture.rawValue) == fixture)
        }
        #expect(SubscriptionFixture(launchName: " Promo-New ") == .promoNew)
        #expect(SubscriptionFixture(launchName: "歇业") == nil)
        #expect(SubscriptionFixture(launchName: "") == nil)
    }

    @Test func launchOptionsParseTheTwoNewArguments() {
        let p = V7LaunchOptions.parse(["smart tally", "-v7Fixture", "mockup", "-v7Sub", "trial",
                                       "-v7SubScript", "purchase=failed,restore=found"])
        #expect(p.sub == "trial")
        #expect(p.subScript == "purchase=failed,restore=found")
        #expect(p.isMockupFixture)
        let none = V7LaunchOptions.parse(["smart tally", "-v7Fixture", "mockup"])
        #expect(none.sub == nil)
        #expect(none.subScript == nil)
        // 后面紧跟另一个 -v7 参数 = 没给值。
        #expect(V7LaunchOptions.parse(["x", "-v7Sub", "-v7Lang", "zh"]).sub == nil)
    }

    @Test func launchScriptParses() {
        let all = SubscriptionLaunchScript.parse("purchase=pending, restore=found ,redeem=redeemed,manage=cancel")
        #expect(all.purchase == .pending)
        #expect(all.restore == .restored)
        #expect(all.redeem == .redeemed)
        #expect(all.manage == .cancel)
        #expect(SubscriptionLaunchScript.parse("purchase=failed").purchase == .failed(SubscriptionPurchaseFailure(.unknown)))
        #expect(SubscriptionLaunchScript.parse("purchase=offline").purchase == .storeUnavailable)
        #expect(SubscriptionLaunchScript.parse("purchase=cancelled").purchase == .userCancelled)
        #expect(SubscriptionLaunchScript.parse("restore=notfound").restore == .notFound)
        #expect(SubscriptionLaunchScript.parse("restore=offline").restore == .storeUnavailable)
        #expect(SubscriptionLaunchScript.parse("redeem=offline").redeem == .unavailable)
        #expect(SubscriptionLaunchScript.parse("manage=fail").manage == .fail)
        // 没给、写坏了：什么都不排。
        #expect(SubscriptionLaunchScript.parse(nil) == SubscriptionLaunchScript())
        #expect(SubscriptionLaunchScript.parse("purchase=whatever,foo=bar,manage") == SubscriptionLaunchScript())
    }

    /// 单测宿主这个进程：判定是「假实现 · 订阅中」，App 里那一份装的就是假实现。
    @Test func thisProcessDefaultsToScriptedActive() {
        #expect(SubscriptionLaunch.isUnderTest)
        #expect(SubscriptionLaunch.isDebugBuild)
        #expect(SubscriptionLaunch.resolved == .scripted(.active))
        #expect(SubscriptionCenter.shared.scripted != nil)
        #expect(SubscriptionCenter.shared.service is PlaceholderSubscriptionService == false)
    }

    @Test func makeServiceFollowsTheMode() async {
        let production = SubscriptionLaunch.makeService(mode: .production, script: nil)
        #expect(production is StoreKitSubscriptionService)      // S1：生产的实现换成真的了（原来断言的是占位实现）
        let scripted = SubscriptionLaunch.makeService(mode: .scripted(.cancelled), script: "purchase=pending,manage=resubscribe")
        let service = scripted as? ScriptedSubscriptionService
        #expect(service != nil)
        #expect(scripted.snapshot == SubscriptionFixture.cancelled.snapshot)
        #expect(service?.purchaseFallback == .pending)
        #expect(service?.manageAction == .resubscribe)
        #expect(service?.restoreFallback == .notFound)
        // 夹具 / 单测的偏好只在内存里：改了不落到 App Group。
        let key = SubscriptionPrefs.ledgerFeeKey
        let before = StreetSettings.defaults.object(forKey: key) as? Bool
        let prefs = SubscriptionLaunch.makePrefs(mode: .scripted(.active))
        prefs.setLedgerFee(false)
        #expect(prefs.ledgerFeeOn == false)
        #expect((StreetSettings.defaults.object(forKey: key) as? Bool) == before)
    }

    // MARK: - 占位实现

    @Test func placeholderIsNeverSubscribedWithNoPrice() async {
        let service = PlaceholderSubscriptionService()
        #expect(service.snapshot == .notLoaded)
        #expect(service.snapshot.state == .never)
        #expect(service.snapshot.price == nil)
        #expect(service.snapshot.cloudEntitled == false)
        #expect(service.snapshot.catalog == .pending)
        await service.refresh()
        #expect(service.snapshot.catalog == .unreachable)
        #expect(service.snapshot.price == nil)
        #expect(service.snapshot.inconsistencies.isEmpty)
        #expect(await service.purchase() == .storeUnavailable)
        #expect(await service.restore() == .storeUnavailable)
        #expect(await service.redeemOfferCode() == .unavailable)
        #expect(await service.showManageSubscriptions() == false)
        #expect(await service.credentials() == nil)
        #expect(service.snapshot.state == .never)
    }

    // MARK: - 假实现

    @Test func purchaseWithFreeMonthBecomesTrial() async throws {
        let now = day(2026, 11, 1)
        let service = fake(.never, now: now)
        #expect(await service.purchase() == .subscribed)
        let s = service.snapshot
        #expect(s.state == .trial)
        #expect(s.cloudEntitled)
        #expect(s.period?.start == now)
        #expect(s.period?.end == day(2026, 12, 1))
        #expect(s.period?.paid?.display == "£0.00")
        #expect(s.nextCharge?.date == day(2026, 12, 1))
        #expect(s.nextCharge?.price?.display == "£2.99")
        #expect(s.reminder?.fireDate == day(2026, 11, 28, 10, 0))
        #expect(s.introEligible == false)
        #expect(s.inconsistencies.isEmpty)
        // 订上之后的样子和稿图那张现成的「首月免费中」只差交易号以外都一样。
        var expected = SubscriptionFixture.trial.snapshot
        expected.charges = s.charges
        #expect(s == expected)
        #expect(service.calls == [.purchase])
    }

    @Test func purchaseWithoutFreeMonthChargesToday() async {
        let now = day(2026, 12, 3)
        let service = fake(.expired, now: now)
        #expect(await service.purchase() == .subscribed)
        let s = service.snapshot
        #expect(s.state == .active)
        #expect(s.period?.start == now)
        #expect(s.period?.end == day(2027, 1, 3))                     // 稿图 111「之后每月 3 号」
        #expect(s.period?.paid?.display == "£2.99")
        #expect(s.charges.count == 5)
        #expect(s.charges.first?.date == now)
        #expect(s.totalPaid?.display == "£11.96")                     // 8.97 + 2.99
        #expect(s.lapse == nil)
        #expect(s.inconsistencies.isEmpty)
    }

    @Test func otherPurchaseResultsLeaveTheSnapshotAlone() async {
        let service = fake(.never, now: day(2026, 11, 1))
        let failure = SubscriptionPurchaseFailure(.notAllowed, appleText: "Purchases are not allowed.")
        service.purchaseResults = [.userCancelled, .pending, .failed(failure), .storeUnavailable]
        service.purchaseFallback = .subscribed
        let before = service.snapshot
        #expect(await service.purchase() == .userCancelled)
        #expect(await service.purchase() == .pending)
        #expect(await service.purchase() == .failed(failure))
        #expect(await service.purchase() == .storeUnavailable)
        #expect(service.snapshot == before)
        // 排演的用完了 ⇒ 用默认的那个。
        #expect(await service.purchase() == .subscribed)
        #expect(service.snapshot.state == .trial)
        #expect(service.calls == [.purchase, .purchase, .purchase, .purchase, .purchase])
        service.forgetCalls()
        #expect(service.calls.isEmpty)
    }

    @Test func restoreFoundAndNotFound() async {
        let service = fake(.never, now: day(2026, 11, 24))
        #expect(await service.restore() == .notFound)                 // 默认：没找到
        #expect(service.snapshot.state == .never)
        service.restoreResults = [.userCancelled, .storeUnavailable, .restored]
        #expect(await service.restore() == .userCancelled)
        #expect(await service.restore() == .storeUnavailable)
        #expect(service.snapshot.state == .never)
        #expect(await service.restore() == .restored)
        #expect(service.snapshot == SubscriptionFixture.active.snapshot)
        // 指定找到的是哪一张。
        let other = fake(.never, now: day(2026, 11, 24))
        other.restoreFallback = .restored
        other.restoreSnapshot = SubscriptionFixture.cancelled.snapshot
        #expect(await other.restore() == .restored)
        #expect(other.snapshot.state == .cancelled)
    }

    @Test func redeemForNewAndExistingSubscribers() async {
        // 新来的人 11.01 用码：今天扣 £1.49，12.01 · 01.01 各扣 £1.49，02.01 回到原价，01.29 提醒（稿图 123）。
        let fresh = fake(.never, now: day(2026, 11, 1))
        #expect(await fresh.redeemOfferCode() == .dismissed)          // 默认：关了，什么都不变
        #expect(fresh.snapshot.state == .never)
        fresh.redeemFallback = .redeemed
        #expect(await fresh.redeemOfferCode() == .redeemed)
        var expected = SubscriptionFixture.promoNew.snapshot
        expected.charges = fresh.snapshot.charges
        #expect(fresh.snapshot == expected)
        #expect(fresh.snapshot.charges.first?.amount?.display == "£1.49")
        #expect(fresh.snapshot.reminder?.fireDate == day(2027, 1, 29, 10, 0))
        #expect(fresh.snapshot.inconsistencies.isEmpty)
        // 已经在订的人兑码：从下次续订 12.01 起三次 £1.49，03.01 回到原价（稿图 124 / 125）。
        let existing = fake(.active, now: day(2026, 11, 24))
        existing.redeemResults = [.unavailable, .redeemed]
        #expect(await existing.redeemOfferCode() == .unavailable)
        #expect(existing.snapshot == SubscriptionFixture.active.snapshot)
        #expect(await existing.redeemOfferCode() == .redeemed)
        #expect(existing.snapshot == SubscriptionFixture.promo.snapshot)
    }

    @Test func manageSheetCancelAndResubscribe() async {
        let service = fake(.active, now: day(2026, 11, 24))
        #expect(await service.showManageSubscriptions())             // 默认：看了看就关了
        #expect(service.snapshot == SubscriptionFixture.active.snapshot)
        service.manageAction = .cancel
        #expect(await service.showManageSubscriptions())
        #expect(service.snapshot == SubscriptionFixture.cancelled.snapshot)
        service.manageAction = .resubscribe
        #expect(await service.showManageSubscriptions())
        #expect(service.snapshot == SubscriptionFixture.active.snapshot)
        service.manageAction = .fail
        #expect(await service.showManageSubscriptions() == false)
        // 免费期里取消 ⇒ 已取消（那一期仍是免费试用）；再继续订 ⇒ 回到首月免费中。
        let trial = fake(.trial, now: day(2026, 11, 10))
        trial.manageAction = .cancel
        await trial.showManageSubscriptions()
        #expect(trial.snapshot.state == .cancelled)
        #expect(trial.snapshot.period?.kind == .freeTrial)
        #expect(trial.snapshot.inconsistencies.isEmpty)
        trial.manageAction = .resubscribe
        await trial.showManageSubscriptions()
        #expect(trial.snapshot == SubscriptionFixture.trial.snapshot)
    }

    @Test func credentialsOnlyWhileEntitled() async {
        for fixture in SubscriptionFixture.allCases {
            let service = ScriptedSubscriptionService(fixture)
            let credentials = await service.credentials()
            #expect((credentials != nil) == fixture.snapshot.cloudEntitled, "\(fixture.rawValue)")
        }
        let service = ScriptedSubscriptionService(.active)
        #expect(await service.credentials() == ScriptedSubscriptionService.fakeCredentials)
        #expect(ScriptedSubscriptionService.fakeCredentials.environment == .xcode)
        let custom = SubscriptionCredentials(transactionJWS: "a.b.c", renewalInfoJWS: nil, originalTransactionID: "42", environment: .sandbox)
        service.credentialsWhenEntitled = custom
        #expect(await service.credentials() == custom)
        #expect(service.calls == [.credentials, .credentials])
    }

    @Test func refreshAndShow() async {
        let service = ScriptedSubscriptionService()                   // 默认开在「订阅中」
        #expect(service.snapshot == SubscriptionFixture.active.snapshot)
        await service.refresh()
        #expect(service.snapshot == SubscriptionFixture.active.snapshot)
        service.refreshSnapshot = SubscriptionFixture.expired.snapshot
        await service.refresh()
        #expect(service.snapshot.state == .expired)
        await service.refresh()                                       // 只用一次
        #expect(service.snapshot.state == .expired)
        service.show(.grace)
        #expect(service.snapshot.state == .gracePeriod)
        var custom = SubscriptionFixture.active.snapshot
        custom.isFamilyShared = true
        service.set(custom)
        #expect(service.snapshot.isFamilyShared)
        #expect(service.calls == [.refresh, .refresh, .refresh])
        // 从任意一张快照开。
        #expect(ScriptedSubscriptionService(snapshot: custom).snapshot == custom)
    }

    // MARK: - 快照的存放处

    @Test func storePublishesOnlyRealChanges() {
        let store = SubscriptionSnapshotStore(SubscriptionFixture.never.snapshot)
        var seen: [SubscriptionState] = []
        store.onPublish = { seen.append($0.state) }
        store.publish(SubscriptionFixture.never.snapshot)             // 一样：不通知
        #expect(seen.isEmpty)
        store.publish(SubscriptionFixture.trial.snapshot)
        store.publish(SubscriptionFixture.trial.snapshot)
        store.publish(SubscriptionFixture.expired.snapshot)
        #expect(seen == [.trial, .expired])
        #expect(store.snapshot.state == .expired)
    }

    @Test func snapshotIsObservableThroughTheCenter() {
        let service = ScriptedSubscriptionService(.never)
        let center = SubscriptionCenter(service: service)
        let fired = Counter()
        withObservationTracking { _ = center.snapshot.state } onChange: { fired.bump() }
        service.show(.trial)                                           // 快照换了
        #expect(fired.count == 1)
        withObservationTracking { _ = center.snapshot.state } onChange: { fired.bump() }
        center.install(ScriptedSubscriptionService(.expired))          // 实现换了
        #expect(fired.count == 2)
        #expect(center.snapshot.state == .expired)
        #expect(center.scripted != nil)
        center.install(PlaceholderSubscriptionService())
        #expect(center.scripted == nil)
        #expect(center.snapshot == .notLoaded)
    }

    // MARK: - 闸

    @Test func gateFollowsTheSharedCenterImmediately() async {
        let shared = SubscriptionCenter.shared
        let original = shared.service
        defer { shared.install(original) }

        let service = ScriptedSubscriptionService(.never)
        shared.install(service)
        #expect(SubscriptionGate.cloudEntitled == false)
        for fixture in SubscriptionFixture.allCases {
            service.show(fixture)
            #expect(SubscriptionGate.cloudEntitled == fixture.snapshot.cloudEntitled, "\(fixture.rawValue)")
        }
        // 不在主线程也读得到刚换的值（转发那一层的闸就是这么读的）。
        service.show(.active)
        let offMain = await Task.detached { SubscriptionGate.cloudEntitled }.value
        #expect(offMain)
        service.show(.expired)
        let offMainAfter = await Task.detached { SubscriptionGate.cloudEntitled }.value
        #expect(offMainAfter == false)
        // 换实现：当场跟新实现走；换下去的那个再变，不再影响闸。
        shared.install(ScriptedSubscriptionService(.trial))
        #expect(SubscriptionGate.cloudEntitled)
        service.show(.never)
        #expect(SubscriptionGate.cloudEntitled)
        shared.install(PlaceholderSubscriptionService())
        #expect(SubscriptionGate.cloudEntitled == false)
    }

    @Test func privateCentersDoNotTouchTheGate() {
        let shared = SubscriptionCenter.shared
        let original = shared.service
        defer { shared.install(original) }
        shared.install(ScriptedSubscriptionService(.active))
        #expect(SubscriptionGate.cloudEntitled)
        let service = ScriptedSubscriptionService(.never)
        let center = SubscriptionCenter(service: service)
        service.show(.expired)
        #expect(center.snapshot.cloudEntitled == false)
        #expect(SubscriptionGate.cloudEntitled)                       // 全局的闸没被单测自己建的中心改掉
    }

    // MARK: - 「该出订阅页了」

    @Test func paywallRequestWhenNotSubscribed() async {
        let service = fake(.never, now: day(2026, 11, 1))
        let center = SubscriptionCenter(service: service)
        var presented: [SubscriptionPaywallOrigin] = []
        center.onPaywallRequested = { presented.append($0.origin) }
        var answers: [Bool] = []

        // 没订：出订阅页，回调先押着。
        center.requestPaywall(.consentCard) { answers.append($0) }
        #expect(presented == [.consentCard])
        #expect(center.paywallRequest?.origin == .consentCard)
        #expect(answers.isEmpty)
        // 按了「先不订」：了结，回 false。
        center.finishPaywall()
        #expect(answers == [false])
        #expect(center.paywallRequest == nil)
        center.finishPaywall()                                         // 没有开着的：什么都不做
        #expect(answers == [false])

        // 再来一次，这回订上了再收起：回 true。
        center.requestPaywall(.settingsToggle) { answers.append($0) }
        #expect(presented == [.consentCard, .settingsToggle])
        #expect(await service.purchase() == .subscribed)
        center.finishPaywall()
        #expect(answers == [false, true])
    }

    @Test func paywallRequestWhenAlreadySubscribedAnswersAtOnce() {
        let center = SubscriptionCenter(service: ScriptedSubscriptionService(.active))
        var presented = 0
        center.onPaywallRequested = { _ in presented += 1 }
        var answers: [Bool] = []
        center.requestPaywall(.consentCard) { answers.append($0) }
        #expect(answers == [true])
        #expect(presented == 0)
        #expect(center.paywallRequest == nil)
    }

    @Test func secondPaywallRequestSettlesTheFirst() {
        let center = SubscriptionCenter(service: ScriptedSubscriptionService(.expired))
        var answers: [String] = []
        center.requestPaywall(.consentCard) { answers.append("first:\($0)") }
        let firstID = center.paywallRequest?.id
        center.requestPaywall(.settingsToggle) { answers.append("second:\($0)") }
        #expect(answers == ["first:false"])
        #expect(center.paywallRequest?.origin == .settingsToggle)
        #expect(center.paywallRequest?.id != firstID)
        // 没人接（没设 `onPaywallRequested`）也不丢：记在 `paywallRequest` 里。
        center.finishPaywall()
        #expect(answers == ["first:false", "second:false"])
    }

    // MARK: - 到期纸条：每次到期一次（F8-36、45）

    @Test func lapseNoteShowsOncePerExpiry() async {
        let service = fake(.active, now: day(2026, 12, 3))
        let center = SubscriptionCenter(service: service)
        #expect(center.lapseNote == nil)                               // 订着：没有纸条
        center.dismissLapseNote()                                      // 没有到期的事：叉也白叉
        #expect(center.prefs.dismissedLapseID == nil)

        service.show(.retry)                                           // 过了宽限期：该出
        #expect(center.lapseNote?.reason == .billing)
        service.show(.expired)                                         // 同一期到期：还是这一次
        #expect(center.lapseNote?.date == day(2026, 12, 1))
        center.dismissLapseNote()                                      // 叉掉
        #expect(center.lapseNote == nil)
        service.show(.retry)                                           // 同一次到期换个说法：不再出
        #expect(center.lapseNote == nil)
        service.show(.revoked)
        #expect(center.lapseNote == nil)

        service.show(.expired)
        #expect(await service.purchase() == .subscribed)               // 12.03 重新订
        #expect(center.lapseNote == nil)
        var again = service.snapshot                                   // 01.03 又到期：新的一次
        let end = day(2027, 1, 3)
        again.state = .expired
        again.autoRenews = false
        again.nextCharge = nil
        again.lapse = SubscriptionLapse(periodEnd: end, date: end, reason: .cancelled)
        service.set(again)
        #expect(again.inconsistencies.isEmpty)
        #expect(center.lapseNote?.date == end)
        center.dismissLapseNote()
        #expect(center.lapseNote == nil)
    }

    // MARK: - 月费开关与本地记着的事

    @Test func prefsDefaultsAndPersistence() throws {
        let suite = "s0.subscription.prefs.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = SubscriptionPrefs(defaults: defaults)
        #expect(prefs.ledgerFeeOn)                                     // F8-37：默认开
        #expect(prefs.dismissedLapseID == nil)
        prefs.setLedgerFee(false)
        let lapse = try #require(SubscriptionFixture.expired.snapshot.lapse)
        #expect(prefs.showsNote(for: lapse))
        #expect(prefs.showsNote(for: nil) == false)
        prefs.dismiss(lapse)
        #expect(prefs.showsNote(for: lapse) == false)

        // 记得住：另开一个读同一处。
        let reopened = SubscriptionPrefs(defaults: defaults)
        #expect(reopened.ledgerFeeOn == false)
        #expect(reopened.dismissedLapseID == lapse.id)
        #expect((defaults.object(forKey: SubscriptionPrefs.ledgerFeeKey) as? Bool) == false)
        #expect(SubscriptionPrefs.ledgerFeeKey == "v7.sub.ledgerFee")
        #expect(SubscriptionPrefs.dismissedLapseKey == "v7.sub.lapseDismissed")

        reopened.reset()
        #expect(reopened.ledgerFeeOn)
        #expect(reopened.dismissedLapseID == nil)
        #expect(defaults.object(forKey: SubscriptionPrefs.ledgerFeeKey) == nil)
        #expect(SubscriptionPrefs(defaults: defaults).ledgerFeeOn)

        // 只在内存里的那种：能改，但另开一个就是初值。
        let volatile = SubscriptionPrefs(defaults: nil)
        volatile.setLedgerFee(false)
        #expect(volatile.ledgerFeeOn == false)
        #expect(SubscriptionPrefs(defaults: nil).ledgerFeeOn)
    }

    @Test func prefsAreObservable() {
        let prefs = SubscriptionPrefs(defaults: nil)
        let fired = Counter()
        withObservationTracking { _ = prefs.ledgerFeeOn } onChange: { fired.bump() }
        prefs.setLedgerFee(true)                                       // 没变：不惊动
        #expect(fired.count == 0)
        prefs.setLedgerFee(false)
        #expect(fired.count == 1)
    }
}
