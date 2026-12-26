//
//  Tight320SayBubblesTests.swift
//  题 619 A · 岔路 2：放大显示的 320 上，引导第 2 步的两只气泡一只一只出。
//  跑法：bash scripts/v7/test.sh financeTests/Tight320SayBubblesTests
//  ⚠️ 挂 `.v7Serial`：`finishOnboarding` 写 `StreetSettings.onboardingCompletedAt`（全局），用完复原。
//

import Testing
import SwiftUI
@testable import finance

@MainActor
@Suite("放大显示的 320 · 引导第 2 步气泡（题 619 A 岔路 2）", .v7Serial)
struct Tight320SayBubblesTests {

    @Test func firstBubbleStaysDismissedOnlyWithinTheStep() {
        let saved = StreetSettings.onboardingCompletedAt
        defer { StreetSettings.onboardingCompletedAt = saved }
        let router = AppRouter()
        router.startOnboarding(at: .say)
        #expect(!router.onboardingSayFirstDone)
        router.dismissFirstSayBubble()
        #expect(router.onboardingSayFirstDone)
        // 换步清掉；再走一遍引导从头出第一只
        router.advanceOnboarding()
        #expect(!router.onboardingSayFirstDone)
        router.dismissFirstSayBubble()
        router.finishOnboarding()
        #expect(!router.onboardingSayFirstDone)
        router.startOnboarding(at: .say)
        #expect(!router.onboardingSayFirstDone)
    }

    @Test func secondBubbleSitsAboveTheKeeperBar() {
        // 框底 = 掌柜条顶上面 14（箭头那一截）；320 上框宽 280
        #expect(SayCoachPlan.tightKeeperInset(barBottom: 27) == 27 + ST.M.keeperBarHeight + 14)
        #expect(SayCoachPlan.keeperWidth(screenWidth: 320) == 280)
    }
}
