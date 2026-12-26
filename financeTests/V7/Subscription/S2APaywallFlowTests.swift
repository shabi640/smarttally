//
//  S2APaywallFlowTests.swift
//  financeTests · v7 第三轮 · 单元 S2a —— 订阅页上的动作落到哪、订阅页怎么摆出来 / 收起、引导走完怎么到订阅页
//
//  用契约里的假实现（`ScriptedSubscriptionService`）排演每一种结果；⛔ 不碰 StoreKit、不碰全局那一份订阅
//  （每条用例自己建 `SubscriptionCenter`）。路由是真的 `AppRouter`，库是内存库。
//  动到全局的只有引导那几条（`StreetSettings` 的两个日子、`StreetClock`），用完复原；套件挂 `.v7Serial`。
//  下一版 · 订阅前先出同意卡（POST-1.0 1.8）：下面这些用例测的是订阅页上各种结果落到哪，用的是「已经点过联网同意」的人（`Rig.consented`，照旧直接买 / 兑码）；
//  没点过同意的人（出卡、不付款）、自己关掉的人（先记回同意）归 `SubscribeConsentGateTests`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct S2APaywallFlowTests {

    nonisolated static var nov1: Date { MockupFixture.date(2026, 11, 1, 9, 41) }

    /// 一套假的世界：假订阅 + 自己的中心 + 订阅页的动作 + 收起时记一笔。
    @MainActor
    final class Rig {
        /// 已经点过联网同意的人：闸放行，购买 / 兑码照旧直接办（不碰 App 里真的同意存储）。
        static let consented = SubscribeConsentGate.Hooks(consent: { .granted }, switchedOff: { false }, recordConsent: {})

        let fake: ScriptedSubscriptionService
        let center: SubscriptionCenter
        let controller: PaywallController
        var exits: [PaywallExit] = []

        init(_ fixture: SubscriptionFixture = .never, source: PaywallSource = .onboarding) {
            fake = ScriptedSubscriptionService(fixture)
            fake.clock = { S2APaywallFlowTests.nov1 }
            center = SubscriptionCenter(service: fake)
            controller = PaywallController(center: center, source: source)
            controller.consentGate = Self.consented
            controller.onClose = { [unowned self] in self.exits.append($0) }
        }
    }

    // MARK: 购买的五种结果

    @Test func subscribedClosesWithTheSlip() async {
        let rig = Rig()
        await rig.controller.purchase()
        #expect(rig.exits == [.subscribed])
        #expect(rig.center.snapshot.state == .trial, "能用首月免费的人订上 = 首月免费中")
        #expect(rig.controller.notice == nil)
        #expect(rig.controller.busy == false)
    }

    @Test func cancellingOnApplesSheetSaysNothing() async {
        let rig = Rig()
        rig.fake.purchaseResults = [.failed(SubscriptionPurchaseFailure(.unknown)), .userCancelled]
        await rig.controller.purchase()
        #expect(rig.controller.notice == .failed(.unknown))
        await rig.controller.purchase()
        #expect(rig.controller.notice == nil, "在苹果的弹层上按了 ✕：不出纸条，上一张也收掉")
        #expect(rig.exits.isEmpty)
        #expect(rig.center.snapshot.state == .never)
    }

    @Test func pendingShowsWaitingThenApprovalSubscribes() async {
        let rig = Rig()
        rig.fake.purchaseResults = [.pending]
        await rig.controller.purchase()
        #expect(rig.controller.notice == .waiting)
        #expect(rig.exits.isEmpty)
        // 还没批：快照没变，页面的「看见订着了」不该误收。
        rig.controller.entitledElsewhere()
        #expect(rig.exits.isEmpty)
        // 批下来了（苹果那边的状态变了）：照「订上了」收起。
        rig.fake.show(.trial)
        rig.controller.entitledElsewhere()
        #expect(rig.exits == [.subscribed])
    }

    @Test func failureKeepsThePageAndRetryWorks() async {
        let rig = Rig()
        rig.fake.purchaseResults = [.failed(SubscriptionPurchaseFailure(.notAllowed, appleText: "系统的话")), .subscribed]
        await rig.controller.purchase()
        #expect(rig.controller.notice == .failed(.notAllowed))
        #expect(rig.exits.isEmpty)
        #expect(rig.center.snapshot.cloudEntitled == false)
        await rig.controller.purchase()
        #expect(rig.exits == [.subscribed])
        #expect(rig.controller.notice == nil)
        #expect(rig.fake.calls == [.purchase, .purchase])
    }

    @Test func storeUnavailableShowsOffline() async {
        let rig = Rig()
        rig.fake.purchaseResults = [.storeUnavailable]
        await rig.controller.purchase()
        #expect(rig.controller.notice == .offline(.purchase))
        #expect(rig.exits.isEmpty)
    }

    @Test func returningPersonIsChargedTodayAndGetsTheSlip() async {
        let rig = Rig(.expired, source: .link)
        await rig.controller.purchase()
        #expect(rig.exits == [.subscribed])
        #expect(rig.center.snapshot.state == .active, "首月免费用过了：今天扣第一笔")
        #expect(rig.center.snapshot.period?.paid?.display == "£2.99")
    }

    // MARK: 恢复购买的四种

    @Test func restoreResults() async {
        let found = Rig()
        found.fake.restoreResults = [.restored]
        await found.controller.restore()
        #expect(found.exits == [.restored])
        #expect(found.center.snapshot.cloudEntitled)

        let missing = Rig()
        await missing.controller.restore()                       // 假实现默认 = 没找到
        #expect(missing.controller.notice == .notFound)
        #expect(missing.exits.isEmpty)

        let cancelled = Rig()
        cancelled.fake.restoreResults = [.userCancelled]
        await cancelled.controller.restore()
        #expect(cancelled.controller.notice == nil)
        #expect(cancelled.exits.isEmpty)

        let offline = Rig()
        offline.fake.restoreResults = [.storeUnavailable]
        await offline.controller.restore()
        #expect(offline.controller.notice == .offline(.restore))
        #expect(offline.exits.isEmpty)
    }

    // MARK: 兑码的三种

    @Test func redeemResults() async {
        let redeemed = Rig()
        redeemed.fake.redeemResults = [.redeemed]
        await redeemed.controller.redeem()
        #expect(redeemed.exits == [.subscribed], "没订的人兑成了 = 订上了 → 123")
        #expect(redeemed.center.snapshot.offer?.timing == .current)
        #expect(redeemed.center.snapshot.period?.paid?.display == "£1.49")

        let dismissed = Rig()
        await dismissed.controller.redeem()                      // 默认 = 弹层关了
        #expect(dismissed.controller.notice == nil)
        #expect(dismissed.exits.isEmpty)

        let unavailable = Rig()
        unavailable.fake.redeemResults = [.unavailable]
        await unavailable.controller.redeem()
        #expect(unavailable.controller.notice == .offline(.redeem))
        #expect(unavailable.exits.isEmpty)
    }

    // MARK: 再试一次（价钱没取到）、先不订、只收一次

    @Test func refreshFetchesAgainAndClearsTheOfflineNote() async {
        let rig = Rig(.offline)
        rig.fake.purchaseResults = [.storeUnavailable]
        await rig.controller.purchase()
        #expect(rig.controller.notice == .offline(.purchase))
        rig.fake.refreshSnapshot = SubscriptionFixture.never.snapshot
        await rig.controller.refresh()
        #expect(rig.center.snapshot.price?.display == "£2.99")
        #expect(rig.controller.notice == nil)
        #expect(rig.fake.calls == [.purchase, .refresh])
    }

    @Test func appearingFetchesOnlyWhenThePriceIsMissing() async {
        let loaded = Rig(.never)
        await loaded.controller.appeared()
        #expect(loaded.fake.calls.isEmpty)
        let missing = Rig(.offline)
        await missing.controller.appeared()
        #expect(missing.fake.calls == [.refresh])
    }

    @Test func declineClosesOnceAndNothingRunsAfterwards() async {
        let rig = Rig()
        rig.controller.decline()
        rig.controller.decline()
        #expect(rig.exits == [.declined])
        await rig.controller.purchase()
        await rig.controller.restore()
        await rig.controller.redeem()
        #expect(rig.fake.calls.isEmpty, "收起之后钮按了也不办事")
        #expect(rig.exits == [.declined])
    }

    // MARK: 摆出来 / 收起（路由 + 「该出订阅页了」的信号）

    @MainActor
    final class Shell {
        let container: ModelContainer
        let ctx: ModelContext
        let router = AppRouter(channel: .keeper)
        let fake: ScriptedSubscriptionService
        let center: SubscriptionCenter
        var said: [String] = []

        init(_ fixture: SubscriptionFixture = .never) throws {
            container = try SharedModelContainer.makeInMemoryContainer()
            ctx = ModelContext(container)
            fake = ScriptedSubscriptionService(fixture)
            center = SubscriptionCenter(service: fake)
            PaywallRouting.install(router: router, center: center)
        }

        func close(_ exit: PaywallExit, source: PaywallSource, lang: String = "zh-Hans") {
            PaywallRouting.close(exit, source: source, router: router, context: ctx, center: center,
                                 say: { [unowned self] in self.said.append($0) }, lang: lang)
        }
    }

    @Test func consentCardSignalPushesThePaywallAndNotNowComesBack() throws {
        let shell = try Shell()
        var answers: [Bool] = []
        shell.center.requestPaywall(.consentCard) { answers.append($0) }
        #expect(shell.router.channel == .keeper)
        #expect(shell.router.path == [.paywall(.consentCard)])
        #expect(shell.router.showsChannelChrome == false, "订阅页是整页：不摆竖栏和掌柜条")
        #expect(PaywallRouting.isOpen(shell.router))
        #expect(answers.isEmpty)

        shell.close(.declined, source: .consentCard)
        #expect(shell.router.path.isEmpty, "「先不订」回到掌柜")
        #expect(shell.router.overlay == nil)
        #expect(answers == [false])
        #expect(shell.center.paywallRequest == nil)
    }

    @Test func settingsToggleSignalStacksOnSettingsAndSubscribingShowsTheSlip() async throws {
        let shell = try Shell()
        shell.router.push(.settings)
        var answers: [Bool] = []
        shell.center.requestPaywall(.settingsToggle) { answers.append($0) }
        #expect(shell.router.path == [.settings, .paywall(.settingsToggle)])

        _ = await shell.fake.purchase()
        shell.close(.subscribed, source: .settingsToggle)
        #expect(shell.router.path == [.settings], "回到设置")
        #expect(shell.router.overlay == .subscribed)
        #expect(answers == [true], "订上了：发信号的人接着办押着的事")
        #expect(SubscribedPlace(router: shell.router) == .settings)
    }

    @Test func alreadySubscribedNeverShowsThePaywall() throws {
        let shell = try Shell(.active)
        var answers: [Bool] = []
        shell.center.requestPaywall(.consentCard) { answers.append($0) }
        #expect(shell.router.path.isEmpty)
        #expect(answers == [true])
    }

    @Test func aSecondSignalDoesNotStackASecondPage() throws {
        let shell = try Shell()
        var answers: [String] = []
        shell.center.requestPaywall(.consentCard) { answers.append("first:\($0)") }
        shell.center.requestPaywall(.settingsToggle) { answers.append("second:\($0)") }
        #expect(shell.router.path.filter(\.isPaywall).count == 1)
        #expect(answers == ["first:false"], "上一次先照现在的状态了结")
        shell.close(.declined, source: .consentCard)
        #expect(answers == ["first:false", "second:false"])
    }

    @Test func restoredGoesBackAndSaysOneLine() async throws {
        let shell = try Shell()
        shell.center.requestPaywall(.consentCard)
        shell.fake.restoreResults = [.restored]
        _ = await shell.fake.restore()
        shell.close(.restored, source: .consentCard)
        #expect(shell.router.path.isEmpty)
        #expect(shell.router.overlay == nil, "恢复找到了不打小票")
        #expect(shell.said == ["订阅恢复了 · 掌柜能联网到 12.01"])
        #expect(PaywallCopy.restored(until: MockupFixture.date(2026, 12, 1, 9, 41), lang: "en")
                == "Subscription restored · Keeper online until 1 Dec")
        #expect(PaywallCopy.restored(until: nil, lang: "zh-Hans") == "订阅恢复了。")
    }

    @Test func aboutOnTopKeepsThePaywallOpenAndADeepLinkSettlesIt() throws {
        let shell = try Shell()
        var answers: [Bool] = []
        shell.center.requestPaywall(.consentCard) { answers.append($0) }
        shell.router.push(.about)                                  // 别的页盖在订阅页上（S4 起「使用条款 / 隐私政策」直接开网页，不再推 72）
        PaywallRouting.pageDisappeared(router: shell.router, center: shell.center)
        #expect(answers.isEmpty, "订阅页只是被 72 盖住，还开着")
        shell.router.pop()
        #expect(shell.router.path == [.paywall(.consentCard)])

        shell.router.open(.channel(.street))                       // 深链把人带走：街区栈清了，掌柜栈上那张还在
        PaywallRouting.pageDisappeared(router: shell.router, center: shell.center)
        #expect(answers.isEmpty)
        shell.router.open(.keeper(say: nil, mic: false))           // 深链重置了掌柜频道：订阅页没了
        PaywallRouting.pageDisappeared(router: shell.router, center: shell.center)
        #expect(answers == [false])
    }

    @Test func slipButtonNamesWhereYouLand() throws {
        let shell = try Shell()
        #expect(SubscribedPlace(router: shell.router) == .keeper)
        shell.router.go(.street)
        #expect(SubscribedPlace(router: shell.router) == .street)
        shell.router.go(.ledger)
        #expect(SubscribedPlace(router: shell.router) == .elsewhere)
        shell.router.go(.street)
        shell.router.push(.history)
        #expect(SubscribedPlace(router: shell.router) == .elsewhere)
    }

    // MARK: 引导走完 → 订阅页 → 街区（F8-34）

    /// 引导用到的全局状态钉死，用完复原。
    @MainActor
    final class GuideWorld {
        let container: ModelContainer
        let ctx: ModelContext
        let router = AppRouter(onboarding: .power)
        private let savedNow = StreetClock.now
        private let savedFirstOpen = StreetSettings.firstOpenAt
        private let savedCompleted = StreetSettings.onboardingCompletedAt

        init() throws {
            container = try SharedModelContainer.makeInMemoryContainer()
            ctx = ModelContext(container)
            let pinned = S2APaywallFlowTests.nov1
            StreetClock.now = { pinned }
            StreetSettings.firstOpenAt = nil
            StreetSettings.onboardingCompletedAt = nil
        }

        func tearDown() {
            StreetClock.now = savedNow
            StreetSettings.firstOpenAt = savedFirstOpen
            StreetSettings.onboardingCompletedAt = savedCompleted
        }
    }

    @Test func guideEndsAtThePaywallAndNotNowEntersTheStreet() throws {
        let world = try GuideWorld()
        defer { world.tearDown() }
        let center = SubscriptionCenter(service: ScriptedSubscriptionService(.never))

        OnboardingProgress.leaveGuide(router: world.router, context: world.ctx, center: center)
        #expect(world.router.onboarding == .power, "还没走完：订阅页收起才算")
        #expect(world.router.path == [.paywall(.onboarding)])
        #expect(StreetSettings.onboardingCompletedAt == nil)

        PaywallRouting.close(.declined, source: .onboarding, router: world.router, context: world.ctx, center: center)
        #expect(world.router.onboarding == nil)
        #expect(world.router.path.isEmpty)
        #expect(world.router.channel == .street)
        #expect(world.router.overlay == nil)
        #expect(StreetSettings.onboardingCompletedAt == Self.nov1)
        #expect(StreetSettings.firstOpenAt == Self.nov1)
        #expect(SubscribedPlace(router: world.router) == .street)
    }

    @Test func subscribingFromTheGuideFinishesItAndPrintsTheSlip() async throws {
        let world = try GuideWorld()
        defer { world.tearDown() }
        let fake = ScriptedSubscriptionService(.never)
        fake.clock = { Self.nov1 }
        let center = SubscriptionCenter(service: fake)

        OnboardingProgress.leaveGuide(router: world.router, context: world.ctx, center: center)
        _ = await fake.purchase()
        PaywallRouting.close(.subscribed, source: .onboarding, router: world.router, context: world.ctx, center: center)
        #expect(world.router.onboarding == nil)
        #expect(world.router.path.isEmpty)
        #expect(world.router.overlay == .subscribed)
        #expect(StreetSettings.onboardingCompletedAt == Self.nov1)
    }

    @Test func skippingFromAnyStepAlsoLandsOnThePaywall() throws {
        for step in OnboardingStep.allCases {
            let world = try GuideWorld()
            defer { world.tearDown() }
            world.router.startOnboarding(at: step)
            let center = SubscriptionCenter(service: ScriptedSubscriptionService(.never))
            OnboardingProgress.leaveGuide(router: world.router, context: world.ctx, center: center)
            #expect(world.router.path == [.paywall(.onboarding)])
            #expect(world.router.onboarding == step)
            #expect(world.router.showsChannelChrome == false)
        }
    }

    @Test func subscribersLeaveTheGuideStraightToTheStreet() throws {
        for fixture in [SubscriptionFixture.active, .trial, .cancelled, .grace] {
            let world = try GuideWorld()
            defer { world.tearDown() }
            let center = SubscriptionCenter(service: ScriptedSubscriptionService(fixture))
            OnboardingProgress.leaveGuide(router: world.router, context: world.ctx, center: center)
            #expect(world.router.onboarding == nil)
            #expect(world.router.path.isEmpty, "订着的人不出订阅页")
            #expect(StreetSettings.onboardingCompletedAt == Self.nov1)
        }
    }

    @Test func lastStepNextGoesThroughTheSameDoor() throws {
        let world = try GuideWorld()
        defer { world.tearDown() }
        // `next` 走的是 App 里那一份订阅（单测宿主默认「订阅中」）：最后一步 = 直接完成，同原来。
        #expect(SubscriptionCenter.shared.snapshot.cloudEntitled)
        OnboardingProgress.next(router: world.router, context: world.ctx)
        #expect(world.router.onboarding == nil)
        #expect(world.router.path.isEmpty)
    }
}
