//
//  MockupScreensSUBA.swift
//  finance · v7 第三轮的稿图屏：99 101 102 111 123（订阅页一族；单元 S2a）+ 新稿 383eaeea 补的 135 146（S4）
//
//  空壳由总控建（2026-11-12），聚合在 `Screens/Keeper/Chat/MockupScreensAI.swift`。
//  壳跑 prepare 时：引擎已装好、router 在街区根页、库里是稿图数据（`-v7Fixture mockup`，11.24 09:41）、订阅是假实现（默认「订阅中」）。
//  每屏先把订阅换到稿图那一档（`SubscriptionCenter.shared.scripted?.show(…)`；启动时给了 `-v7Sub` 就不换，留给人拿同一屏看别的档），
//  再把钟拨到稿图的「现在」（99 / 101 / 102 / 123 是 11.01，111 是 12.03；⛔ 只在夹具模式拨钟、改库）：
//  · 99 / 102 / 111：推 `.paywall`（99 / 102 是引导走完来的，出口写「先不订，进街区」；111 是从掌柜页上的到期纸条点进来的，
//    左上「‹ 掌柜」、左下「先不订」—— 新稿 111 的返回钮写的是「掌柜」，S4 把它从街区挪到掌柜频道）。
//  · 101 / 123：稿图底下是第一天的街区（`FIRST_PAGE`）—— U1 的第一天（清空 + 九家默认店 + SINCE 11.01），上面盖 `.subscribed`。
//  · 135：到期了的人（首月免费用过了）12.03 续上 —— 快照 = 假实现在「到期了」那一档上订上之后的样子（`SubscriptionFixtures.subscribed`），
//    人在掌柜频道（稿图右钮「回掌柜」：从 110 的纸条 → 111 → 续上；稿图底下垫的是规划派的街区，App 里垫的是掌柜页，见 S4-NOTES 实拍那一节）。
//  · 146：从掌柜进来的订阅页（88 同意卡的「好，可以」之后）：左上「‹ 掌柜」，左下「先不订」。
//

import Foundation
import SwiftData

enum MockupScreensSUBA {

    static var screens: [MockupScreen] {
        [
            // 99 订阅页（新来的人）：没订过、能用首月免费，今天 11.01。
            MockupScreen(id: "99-paywall") { router, _ in
                paywall(.never, now: MockupFixture.date(2026, 11, 1, 9, 41), source: .onboarding, router: router)
            },
            // 101 订上了：首月免费中，垫在第一天的街区上。
            MockupScreen(id: "101-pay-done") { router, context in
                done(.trial, router: router, context: context)
            },
            // 102 没订成：99 + 钮上面那张 NOT DONE 的纸条、钮变「再试一次」。
            MockupScreen(id: "102-pay-fail") { router, _ in
                #if DEBUG
                PaywallMockup.presetNotice = .failed(.unknown)
                #endif
                paywall(.never, now: MockupFixture.date(2026, 11, 1, 9, 41), source: .onboarding, router: router)
            },
            // 111 订阅页（回来的人）：12.01 到期了，今天 12.03；从掌柜页上的到期纸条（110）点「续上」进来。
            MockupScreen(id: "111-paywall-back") { router, _ in
                paywall(.expired, now: MockupFixture.date(2026, 12, 3, 9, 41), source: .link, router: router, channel: .keeper)
            },
            // 123 订上了（用了优惠码）：11.01 用 STREET50 订上。
            MockupScreen(id: "123-promo-done") { router, context in
                done(.promoNew, router: router, context: context)
            },
            // 135 续上了：12.01 到期的人 12.03 续上，今天扣第一笔 £2.99。
            MockupScreen(id: "135-pay-done-back") { router, _ in
                let now = MockupFixture.date(2026, 12, 3, 9, 41)
                if V7LaunchOptions.sub == nil {
                    let back = SubscriptionFixtures.subscribed(from: SubscriptionFixture.expired.snapshot, now: now)
                    SubscriptionCenter.shared.scripted?.set(back)
                }
                if fixtureMode { MockupScreensU1.pin(now) }
                router.go(.keeper)
                router.popToRoot()
                router.show(.subscribed)
            },
            // 146 订阅页（从掌柜进来的）：没订过、能用首月免费，今天 11.01；88 同意卡「好，可以」之后到这儿。
            MockupScreen(id: "146-paywall-from-keeper") { router, _ in
                show(.never)
                if fixtureMode { MockupScreensU1.pin(MockupFixture.date(2026, 11, 1, 9, 41)) }
                router.go(.keeper)
                router.popToRoot()
                router.push(.paywall(.consentCard))
            },
        ]
    }

    /// 只在 `-v7Fixture mockup`（内存库）里拨钟、改数据。
    @MainActor static var fixtureMode: Bool { SharedModelContainer.shared.isMockupFixture }

    /// 订阅换到稿图那一档；启动时点了名（`-v7Sub <档名>`）就听启动参数的。
    @MainActor static func show(_ fixture: SubscriptionFixture) {
        guard V7LaunchOptions.sub == nil else { return }
        SubscriptionCenter.shared.scripted?.show(fixture)
    }

    @MainActor private static func paywall(_ fixture: SubscriptionFixture, now: Date, source: PaywallSource, router: AppRouter,
                                           channel: STChannel = .street) {
        show(fixture)
        if fixtureMode { MockupScreensU1.pin(now) }
        router.go(channel)
        router.popToRoot()
        router.push(.paywall(source))
    }

    @MainActor private static func done(_ fixture: SubscriptionFixture, router: AppRouter, context: ModelContext) {
        show(fixture)
        if fixtureMode { MockupScreensU1.firstDay(context) }
        router.go(.street)
        router.popToRoot()
        router.show(.subscribed)
    }
}
