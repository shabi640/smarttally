//
//  NotificationCloseHandoffTests.swift
//  financeTests · v7 22:00 收摊通知上的「☾ 收摊 · 打日结单」钮（所有者 2026-12-05 题 300 A：按了打开 App、收摊、摆出日结单）
//
//  钮带 `.foreground`（见 `NotificationEngineTests.twoActionsInTheCloseCategory`）。通知回调只把「要收哪一天」交给壳记下
//  （`NotificationActions.requestClose` → `NotificationCloseSignal`），启动那一趟跑完之后壳取走它：
//  `ShellHandoff.drainNotificationClose` → `AppRouter.closeDayFromNotification`（收弹层 / 覆盖层 → 回街区 A1 → 收那一天 → 摆那一天的日结单）。
//  钉：取走即清 / 启动没跑完不取 / 收的是通知那一天（过了 0 点 = 补收，隔几天也一样）/ 收过了只再摆一次、不多写一行、不多给封 /
//  收不了的日子停在 A1 / 开着弹层和覆盖层先收掉 / 默认实现「未接线」。
//  通知回调本身（`NotificationEngine.handle`）要一个系统造的 `UNNotificationResponse`，单测造不出来；那一段靠模拟器里真按一次。
//  震动（`Haptics.seal()`）没有计数口子，「新收的那一下震、早收过的不震」靠 `StreetActions.closeDay` 两支的结构（单测钉写库行数）。
//
//  跑法：`bash scripts/v7/test.sh financeTests/NotificationCloseHandoffTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct NotificationCloseHandoffTests {

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 11) -> Date {
        MockupFixture.date(2026, month, day, hour, minute)
    }

    /// 壳的 `.live` 那一份，只把震动关掉（单测里不震）。
    private func router(_ ctx: ModelContext) -> AppRouter {
        let r = AppRouter()
        r.sheetSwapDelay = .seconds(3600)
        r.effects = AppRouterEffects(closeToday: { nil }, runMockScreen: { _, _ in false },
                                     closeDay: { StreetActions.closeDayForNotification(dayKey: $0, context: ctx, feedback: false) })
        return r
    }

    private struct Counts: Equatable {
        let closes: Int
        let records: Int
        let awards: Int
    }

    private func counts(_ ctx: ModelContext) throws -> Counts {
        Counts(closes: try ctx.fetchCount(FetchDescriptor<DayClose>()),
               records: try ctx.fetchCount(FetchDescriptor<ChangeRecord>()),
               awards: try ctx.fetchCount(FetchDescriptor<Award>()))
    }

    // MARK: - 信号

    @Test func theRequestedDayIsTakenOnceAndThenGone() {
        let s = NotificationCloseSignal()
        #expect(s.take() == nil)
        #expect(s.requestCount == 0)
        s.request(dayKey: "2026-11-24")
        #expect(s.pendingDayKey == "2026-11-24")
        #expect(s.requestCount == 1)
        #expect(s.take() == "2026-11-24")
        #expect(s.take() == nil)                    // 取过一次就清空，不会收第二回
        #expect(s.pendingDayKey == nil)
        // 后按的覆盖先按的；同一天连按两次计数也在涨（financeApp 的 .onChange 看它）
        s.request(dayKey: "2026-11-23")
        s.request(dayKey: "2026-11-24")
        #expect(s.requestCount == 3)
        #expect(s.take() == "2026-11-24")
        s.request(dayKey: "2026-11-24")
        #expect(s.requestCount == 4)
    }

    @Test func theShellAndTheDefaultHandOverDifferently() throws {
        // 默认实现是「未接线」：抛，不悄悄吞。
        #expect(throws: KeeperUnwiredError.self) { try UnwiredNotificationActions().requestClose(dayKey: "2026-11-24") }
        // 壳那一份只记下那一天，不碰库、不碰路由。
        let shared = NotificationCloseSignal.shared
        _ = shared.take()
        defer { _ = shared.take() }
        let before = shared.requestCount
        try ShellNotificationActions().requestClose(dayKey: "2026-11-24")
        #expect(shared.pendingDayKey == "2026-11-24")
        #expect(shared.requestCount == before + 1)
    }

    // MARK: - 启动那一趟的闸

    @Test func nothingIsTakenBeforeStartupFinished() throws {
        let w = try StreetWorld(now: at(24, 22, 10))
        defer { w.tearDown() }
        let r = router(w.ctx)
        let s = NotificationCloseSignal()
        s.request(dayKey: "2026-11-24")
        let before = try counts(w.ctx)
        #expect(!ShellHandoff.drainNotificationClose(router: r, startupDone: false, signal: s))
        #expect(s.pendingDayKey == "2026-11-24")    // 信号留着，等启动那一趟末尾的 drain
        #expect(r.overlay == nil)
        #expect(try counts(w.ctx) == before)
        // 启动跑完了：取走、收、摆
        #expect(ShellHandoff.drainNotificationClose(router: r, startupDone: true, signal: s))
        #expect(s.pendingDayKey == nil)
        #expect(r.overlay == .dayClosed(dayKey: "2026-11-24"))
        #expect(DayCloseEngine.dayClose(dayKey: "2026-11-24", context: w.ctx) != nil)
    }

    @Test func aSecondDrainNeverClosesAgain() throws {
        let w = try StreetWorld(now: at(24, 22, 10))
        defer { w.tearDown() }
        let r = router(w.ctx)
        let s = NotificationCloseSignal()
        #expect(!ShellHandoff.drainNotificationClose(router: r, startupDone: true, signal: s))   // 没人按过：什么都不做
        #expect(r.overlay == nil)
        s.request(dayKey: "2026-11-24")
        #expect(ShellHandoff.drainNotificationClose(router: r, startupDone: true, signal: s))
        let after = try counts(w.ctx)
        r.hideOverlay()
        #expect(!ShellHandoff.drainNotificationClose(router: r, startupDone: true, signal: s))   // 取过一次就清空
        #expect(r.overlay == nil)
        #expect(try counts(w.ctx) == after)
    }

    // MARK: - 收哪一天 / 几种情况

    @Test func closesTheDayAndShowsItsSlipFromAnywhere() throws {
        let w = try StreetWorld(now: at(24, 22, 10))
        defer { w.tearDown() }
        let r = router(w.ctx)
        // 用户正在账本频道的一页上、开着一张弹层
        r.go(.ledger)
        r.push(.trend)
        r.present(.period)
        r.go(.street)
        r.push(.shops)
        let before = try counts(w.ctx)

        r.closeDayFromNotification(dayKey: "2026-11-24")

        #expect(r.channel == .street)
        #expect(r.path.isEmpty)                                      // A1：街区那一栏的栈清空
        #expect(r.path(for: .ledger) == [.trend])                    // 别的频道的栈不动
        #expect(r.sheet == nil)
        #expect(r.pendingSheet == nil)
        #expect(r.overlay == .dayClosed(dayKey: "2026-11-24"))
        let after = try counts(w.ctx)
        #expect(after.closes == before.closes + 1)
        #expect(after.records == before.records + 1)
        #expect(after.awards == before.awards + 1)                   // 新收的给一个封
        let slip = try #require(DayCloseEngine.dayClose(dayKey: "2026-11-24", context: w.ctx))
        #expect(slip.isLate == false)
    }

    @Test func pressedAfterMidnightClosesTheNotificationsDayAsLate() throws {
        // 22:00 那条是 11.24 的；00:30 才按 ⇒ 收 11.24（补收），摆那一天的日结单，今天（11.25）不碰。
        let w = try StreetWorld(now: at(25, 0, 30))
        defer { w.tearDown() }
        let shared = NotificationCloseSignal.shared
        _ = shared.take()
        defer { _ = shared.take() }
        let r = router(w.ctx)
        let key = NotificationEngine.closeDayKey(identifier: NotificationEngine.closePrefix + "2026-11-24", deliveredAt: at(24, 22))
        try ShellNotificationActions().requestClose(dayKey: key)
        #expect(ShellHandoff.drainNotificationClose(router: r, startupDone: true))
        let slip = try #require(DayCloseEngine.dayClose(dayKey: "2026-11-24", context: w.ctx))
        #expect(slip.isLate)
        #expect(DayCloseEngine.dayClose(dayKey: "2026-11-25", context: w.ctx) == nil)
        #expect(r.overlay == .dayClosed(dayKey: "2026-11-24"))
    }

    @Test func pressedSeveralDaysLaterStillClosesThatDay() throws {
        let w = try StreetWorld(now: at(28, 10, 0))
        defer { w.tearDown() }
        let r = router(w.ctx)
        let s = NotificationCloseSignal()
        s.request(dayKey: "2026-11-24")
        #expect(ShellHandoff.drainNotificationClose(router: r, startupDone: true, signal: s))
        let slip = try #require(DayCloseEngine.dayClose(dayKey: "2026-11-24", context: w.ctx))
        #expect(slip.isLate)
        #expect(DayCloseEngine.dayClose(dayKey: "2026-11-28", context: w.ctx) == nil)
        #expect(r.overlay == .dayClosed(dayKey: "2026-11-24"))
    }

    @Test func anAlreadyClosedDayOnlyShowsItsSlipAgain() throws {
        let w = try StreetWorld(now: at(24, 22, 10))
        defer { w.tearDown() }
        let r = router(w.ctx)
        r.closeDayFromNotification(dayKey: "2026-11-24")
        #expect(r.overlay == .dayClosed(dayKey: "2026-11-24"))
        r.hideOverlay()
        let before = try counts(w.ctx)

        r.go(.board)
        r.closeDayFromNotification(dayKey: "2026-11-24")             // 同一天再来一次

        #expect(try counts(w.ctx) == before)                         // 不再收、不多写回执、不多给封
        #expect(r.channel == .street)
        #expect(r.path.isEmpty)
        #expect(r.overlay == .dayClosed(dayKey: "2026-11-24"))       // 只把那张日结单再摆一次
    }

    @Test func aDayThatCannotBeClosedStaysOnTheStreetWithoutASlip() throws {
        let w = try StreetWorld(now: at(24, 22, 10))
        defer { w.tearDown() }
        let r = router(w.ctx)
        r.go(.keeper)
        r.push(.settings)
        r.go(.street)
        r.push(.shops)
        r.show(.printed(receiptID: UUID()))                           // 开着别的覆盖层
        let before = try counts(w.ctx)

        r.closeDayFromNotification(dayKey: "2026-11-30")             // 还没到的日子：E1 不许收
        #expect(r.channel == .street)
        #expect(r.path.isEmpty)
        #expect(r.overlay == nil)                                    // 先收掉的覆盖层不回来，也没有日结单
        #expect(try counts(w.ctx) == before)
        #expect(DayCloseEngine.dayClose(dayKey: "2026-11-30", context: w.ctx) == nil)

        r.closeDayFromNotification(dayKey: "bad-key")                // 坏键同理
        #expect(r.overlay == nil)
        #expect(try counts(w.ctx) == before)
    }

    @Test func anOpenOverlayIsReplacedByTheSlip() throws {
        let w = try StreetWorld(now: at(24, 22, 10))
        defer { w.tearDown() }
        let r = router(w.ctx)
        r.show(.printed(receiptID: UUID()))
        r.closeDayFromNotification(dayKey: "2026-11-24")
        #expect(r.overlay == .dayClosed(dayKey: "2026-11-24"))
        #expect(r.sheet == nil)
    }

    @Test func theLiveEffectsCloseTheNotificationsDay() throws {
        // 生产里那一份（`.live(context:)`，震动照开：单测宿主里震动是空操作）。
        let w = try StreetWorld(now: at(25, 0, 30))
        defer { w.tearDown() }
        let r = AppRouter()
        r.effects = .live(context: w.ctx)
        let s = NotificationCloseSignal()
        s.request(dayKey: "2026-11-24")
        #expect(ShellHandoff.drainNotificationClose(router: r, startupDone: true, signal: s))
        #expect(r.overlay == .dayClosed(dayKey: "2026-11-24"))
        #expect(try #require(DayCloseEngine.dayClose(dayKey: "2026-11-24", context: w.ctx)).isLate)
    }
}
