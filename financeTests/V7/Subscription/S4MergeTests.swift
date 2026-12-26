//
//  S4MergeTests.swift
//  financeTests · v7 第三轮 · 单元 S4 —— 订阅三路合线（S1 × S2a × S2b）：只留一份的、接上的线、用户 11-12 答的几条
//
//  · 112：真的对掌柜说三句与稿图屏 112 的 prepare 摆出来的是同一句话（同一段代码；八档 × 中英只有 `KeeperSubscriptionCopy` 一个出处）；
//    90 英文例句「My subscription」认成问状态。
//  · 快到日子那一次提醒：通知与街上的纸条同一份字（`SubscriptionReminderCopy` 只剩一个）。
//  · 接线：「看订阅」→ 设置 › 订阅；订阅页一族去订阅页都推 `.paywall(.link)`。
//  · RULINGS F9-54：第一次打开走完 / 跳过引导才出订阅页，再看一遍不出；56 的钮跟着变。
//  碰全局的（`StreetSettings` / `StreetClock`）用完复原；整套 `.v7Serial`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct S4MergeTests {

    // MARK: - 112：真说的与稿图屏同一句

    /// 一轮里摆出来的东西，拿来逐样比（一句话 + 加粗 + 每条去处条的两行字与去处）。
    private struct Shown: Equatable {
        var said: String
        var say: KeeperSay?
        var strips: [String]

        @MainActor init(_ turn: KeeperChatTurn) {
            said = turn.said
            say = turn.say
            strips = turn.blocks.compactMap { block in
                guard case .gostrip(let s) = block else { return nil }
                return "\(s.title) | \(s.sub ?? "-") | \(s.target)"
            }
        }
    }

    @Test(arguments: ["zh-Hans", "en"])
    func conversationAndMockup112ShowTheSameThing(_ lang: String) async throws {
        for fixture in [SubscriptionFixture.active, .trial, .cancelled, .grace, .expired, .never] {
            let snapshot = fixture.snapshot
            // 稿图屏 112 的三轮（prepare 走的是 `SubscriptionChat.post`）。
            let w = try F5World(lang: lang, consent: .declined, deviceReady: false)
            let mock = KeeperChat()
            MockupSUBB.prepareChat(context: w.context, lang: lang, chat: mock, snapshot: snapshot)
            #expect(mock.turns.count == 3)
            // 真的对掌柜说同样三句。没联网：三句都由规则答，与稿图屏逐样相同、不经过 Claude。
            // 联网（第四轮 W14 第四件 · RULINGS H4-105）：订阅同钱庄、只有 App 印出来的那一句（`KeeperHandoff.isSubscriptionAsk`）由规则答、与稿图屏相同；
            // 别的两句交工具循环（改前三句都由规则答）。
            for consent in [AssistantConsent.declined, .granted] {
                let steps = (0..<3).map { _ in ScriptedAssistantTransport.text("工具循环答的一句。") }
                let live = try F5World(lang: lang, consent: consent, deviceReady: false, steps: steps)
                live.conversation.cloudEngine.subscriptionReader = { snapshot }
                live.conversation.deviceEngine.subscriptionReader = { snapshot }
                var handedOff = 0
                for (index, turn) in mock.turns.enumerated() {
                    let said = await live.say(turn.said)
                    if consent == .granted, !KeeperHandoff.isSubscriptionAsk(turn.said) {
                        handedOff += 1
                        #expect(said.say?.text == "工具循环答的一句。", "\(fixture.rawValue) \(lang) 第 \(index + 1) 句")
                        continue
                    }
                    if Shown(said) != Shown(turn) {
                        Issue.record("\(fixture.rawValue) \(lang) \(consent) 第 \(index + 1) 句不一样：真说 \(Shown(said)) / 稿图屏 \(Shown(turn))")
                    }
                }
                #expect(live.transport.requests.count == handedOff)       // 印出来的那一句（和没联网时的三句）不经过 Claude
                if consent == .granted { #expect(handedOff == (lang == "en" ? 3 : 2)) }   // 英文稿 112 第一句是 "When does my subscription renew"，不是印出来的 "My subscription"
            }
        }
    }

    @Test func englishSubscriptionPillAsksForTheStatus() async throws {
        // 90「看」那一排的英文例句（i18n-en-6 `egp::订阅到哪天` = "My subscription"）：点下去 = 问订阅到哪天（S2B-NOTES ⑧-2）。
        #expect(KeeperFormat.exampleRows(lang: "en")[2].items.last == "My subscription")
        #expect(KeeperSubscriptionRules.ask("My subscription") == .status)
        let w = try F5World(lang: "en", consent: .declined, deviceReady: false)
        w.conversation.deviceEngine.subscriptionReader = { SubscriptionFixture.active.snapshot }
        let turn = await w.say("My subscription")
        #expect(turn.say == KeeperSay("Active. Next charge 1 Dec: £2.99; you've paid £8.97 so far.", bold: ["Next charge 1 Dec: £2.99"]))
        #expect(turn.blockNames == ["gostrip"])
    }

    // MARK: - 快到日子那一次提醒：一份字

    @Test func notificationAndStreetNoteShareOneCopy() throws {
        for fixture in [SubscriptionFixture.trial, .promo] {
            let snapshot = fixture.snapshot
            let reminder = try #require(snapshot.reminder)
            for lang in ["zh-Hans", "en"] {
                let request = try #require(NotificationEngine.subscriptionReminderRequest(snapshot, now: MockupFixture.date(2026, 11, 1, 9, 0),
                                                                                          lang: lang))
                let copy = SubscriptionReminderCopy.make(reminder, now: reminder.fireDate, lang: lang)
                #expect(request.content.title == copy.title)
                #expect(request.content.body == copy.body)
            }
        }
        let category = NotificationEngine.subscriptionCategoryDefinition(lang: "zh-Hans")
        #expect(category.actions.map(\.title) == [SubscriptionReminderCopy.manageAction(lang: "zh-Hans"),
                                                   SubscriptionReminderCopy.okAction(lang: "zh-Hans")])
    }

    // MARK: - 接线

    @Test func viewSubscriptionGoesToSettingsSubscription() {
        // 101 / 123 的「看订阅」：从街区订上的 → 掌柜频道的 设置 → 订阅；从设置订上的 → 只推一页。
        let street = AppRouter(channel: .street)
        PaywallRouting.showSubscription(street)
        #expect(street.channel == .keeper)
        #expect(street.path == [.settings, .subscription(.manage)])
        let settings = AppRouter(channel: .keeper)
        settings.push(.settings)
        PaywallRouting.showSubscription(settings)
        #expect(settings.path == [.settings, .subscription(.manage)])
    }

    @Test func goStripsFromTheChatLandOnTheRealPages() {
        // 去处条点了：掌柜频道的栈上多一页（返回钮写「掌柜」）。
        let router = AppRouter(channel: .keeper)
        let services = AssistantServices(help: AssistantHelpIndex.bundled)
        services.presenter.router = router
        #expect(services.presenter.follow(KeeperSubscriptionLinks.target(.paywall)))
        #expect(router.path == [.paywall(.link)])
        #expect(KeeperFormat.backLabel(path: router.path, channel: router.channel, lang: "zh-Hans") == "掌柜")
        router.popToRoot()
        #expect(services.presenter.follow(KeeperSubscriptionLinks.target(.cancel)))
        #expect(router.path == [.subscription(.cancel)])
    }

    // MARK: - RULINGS F9-54：第一次打开才出订阅页

    @Test func onlyTheFirstGuideEndsAtThePaywall() throws {
        let never = SubscriptionCenter(service: ScriptedSubscriptionService(.never))
        let active = SubscriptionCenter(service: ScriptedSubscriptionService(.active))
        let done = MockupFixture.date(2026, 8, 1, 10, 5)
        #expect(OnboardingProgress.endsAtPaywall(center: never, completedAt: nil))
        #expect(OnboardingProgress.endsAtPaywall(center: never, completedAt: done) == false)      // 设置里「再看一遍」
        #expect(OnboardingProgress.endsAtPaywall(center: active, completedAt: nil) == false)      // 订着的本来就不出
        #expect(OnboardingProgress.endsAtPaywall(center: active, completedAt: done) == false)

        let savedCompleted = StreetSettings.onboardingCompletedAt, savedFirst = StreetSettings.firstOpenAt, savedNow = StreetClock.now
        defer { StreetSettings.onboardingCompletedAt = savedCompleted; StreetSettings.firstOpenAt = savedFirst; StreetClock.now = savedNow }
        let container = try SharedModelContainer.makeInMemoryContainer()
        let ctx = ModelContext(container)
        StreetClock.now = { MockupFixture.date(2026, 11, 24, 21, 0) }
        // 再看一遍（走完过一次）、没订阅：走完 / 跳过都直接进街区，不出订阅页；「走完过」的日子不刷新。
        for step in OnboardingStep.allCases {
            StreetSettings.onboardingCompletedAt = done
            let router = AppRouter(onboarding: step)
            OnboardingProgress.leaveGuide(router: router, context: ctx, center: never)
            #expect(router.onboarding == nil)
            #expect(router.path.isEmpty, "再看一遍的不出订阅页（\(step)）")
            #expect(StreetSettings.onboardingCompletedAt == done)
        }
        // 第一次（还没走完过）：出订阅页。
        StreetSettings.onboardingCompletedAt = nil
        let first = AppRouter(onboarding: .power)
        OnboardingProgress.leaveGuide(router: first, context: ctx, center: never)
        #expect(first.path == [.paywall(.onboarding)])
        #expect(first.onboarding == .power)
        // 53 那一行价钱是用户自己点的：再看一遍的人点了也去订阅页（F9-54 只管走完 / 跳过之后自动出的那一下）。
        StreetSettings.onboardingCompletedAt = done
        let price = AppRouter(onboarding: .start)
        OnboardingProgress.priceLineTapped(router: price, context: ctx, center: never)
        #expect(price.path == [.paywall(.onboarding)])
        #expect(price.onboarding == .start)
    }
}
