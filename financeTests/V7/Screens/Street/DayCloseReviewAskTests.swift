//
//  DayCloseReviewAskTests.swift
//  financeTests · v7 街区：第 7 次收摊之后请一次系统评分（`DayCloseReviewAsk`）
//
//  钉的口径：
//  ① `shouldAsk` 的组合：6 天不请、7 天请、8 天请、请过不再请、夹具 / 实拍绝不请；
//  ② 「收过摊的天数」真的数 `DayClose` 的行：收 6 天 = 6、收第 7 天 = 7、重开一天少 1、同一天重开再收不重复算；
//  ③ `slipDismissed`（日结单关掉之后）：满 7 天且平静 → 请一次并记下时刻、再来不请；醒来时再判一次（期间撤销了收摊 / 别处已请过）；
//     醒来时不平静 → 不请不记；`request` 返回 false（没找到前台窗口）→ 不记、下次再试；
//  ④ 「请过」的记号不在 `StreetSettings.Key.all` 里（`resetAll()` 清不到它）。
//  数据：空的内存库 + `E1Test.env(now:)`（现在 = 2026-11-24 12:00，11 月 1…7 号都是补收，不碰任何进程级设置）；
//  defaults 只用这个文件自己的 suite（不碰 `.standard` 与 App Group 那一份）；系统评分用计数的假闭包，真的 `AppStore.requestReview` 一次都不调。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 计数的假「请系统评分」：`answer` 决定它说请成了没有（false = 没找到前台窗口）。
@MainActor
private final class AskCounter {
    var calls = 0
    var answer = true
    func request() -> Bool {
        calls += 1
        return answer
    }
}

@MainActor
private final class AskWorld {
    let container: ModelContainer
    let ctx: ModelContext
    let defaults: UserDefaults
    let router: AppRouter
    let counter = AskCounter()
    /// 「现在」：记 `askedAt` 用它。
    let stamp = E1Test.date(2026, 11, 24, 12)

    init(onboarding: OnboardingStep? = nil) throws {
        let suite = "DayCloseReviewAskTests"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        defaults = d
        let (c, x) = try E1Test.store()
        container = c
        ctx = x
        router = AppRouter(onboarding: onboarding)
    }

    func dayKey(_ day: Int) -> String { String(format: "2026-11-%02d", day) }

    /// 把 11 月的这几天收了（现在是 11.24，所以都是补收；0 张也收）。
    func close(_ days: ClosedRange<Int>) throws {
        let env = E1Test.env(now: stamp)
        for day in days { try DayCloseEngine.close(dayKey: dayKey(day), env: env, context: ctx) }
    }

    func reopen(_ day: Int) throws {
        try DayCloseEngine.reopen(dayKey: dayKey(day), env: E1Test.env(now: stamp), context: ctx)
    }

    var closedDays: Int { DayCloseReviewAsk.closedDays(context: ctx) }
    var askedAt: Date? { DayCloseReviewAsk.askedAt(defaults: defaults) }

    /// 日结单关掉了：`delay: .zero`（任务到下一次 `await` 才会跑，测试可以在中间改世界）。
    @discardableResult
    func dismissSlip(isFixture: Bool = false) -> Task<Void, Never>? {
        let at = stamp
        let fake = counter
        return DayCloseReviewAsk.slipDismissed(context: ctx, router: router, defaults: defaults, isFixture: isFixture,
                                               delay: .zero, now: { at }, request: { fake.request() })
    }
}

@Suite(.v7Serial)
@MainActor
struct DayCloseReviewAskTests {

    // MARK: - ① shouldAsk

    @Test func shouldAskTruthTable() {
        let long = Date(timeIntervalSince1970: 1_000)
        #expect(DayCloseReviewAsk.closedDaysNeeded == 7)
        #expect(!DayCloseReviewAsk.shouldAsk(closedDays: 0, askedAt: nil, isFixture: false))
        #expect(!DayCloseReviewAsk.shouldAsk(closedDays: 6, askedAt: nil, isFixture: false))
        #expect(DayCloseReviewAsk.shouldAsk(closedDays: 7, askedAt: nil, isFixture: false))
        #expect(DayCloseReviewAsk.shouldAsk(closedDays: 8, askedAt: nil, isFixture: false))
        #expect(DayCloseReviewAsk.shouldAsk(closedDays: 365, askedAt: nil, isFixture: false))
        // 请过就不再请（满了几天都一样）
        #expect(!DayCloseReviewAsk.shouldAsk(closedDays: 7, askedAt: long, isFixture: false))
        #expect(!DayCloseReviewAsk.shouldAsk(closedDays: 8, askedAt: long, isFixture: false))
        // 夹具 / 实拍绝不请
        #expect(!DayCloseReviewAsk.shouldAsk(closedDays: 7, askedAt: nil, isFixture: true))
        #expect(!DayCloseReviewAsk.shouldAsk(closedDays: 100, askedAt: nil, isFixture: true))
    }

    @Test func calmMeansNoOverlayNoSheetNoOnboarding() throws {
        let w = try AskWorld()
        #expect(DayCloseReviewAsk.isCalm(router: w.router))
        w.router.show(.dayClosed(dayKey: "2026-11-24"))
        #expect(!DayCloseReviewAsk.isCalm(router: w.router))
        w.router.hideOverlay()
        #expect(DayCloseReviewAsk.isCalm(router: w.router))
        w.router.present(.power)
        #expect(!DayCloseReviewAsk.isCalm(router: w.router))
        // 先关再开：旧弹层已经收了、新的还在排队，也不算平静
        w.router.present(.incomeAdd)
        #expect(w.router.sheet == nil)
        #expect(w.router.pendingSheet != nil)
        #expect(!DayCloseReviewAsk.isCalm(router: w.router))
        w.router.dismissSheet()
        #expect(DayCloseReviewAsk.isCalm(router: w.router))
        // 新手引导里
        let onboarding = try AskWorld(onboarding: .start)
        #expect(!DayCloseReviewAsk.isCalm(router: onboarding.router))
    }

    // MARK: - ② 数 DayClose

    @Test func closedDaysCountsDayCloseRows() throws {
        let w = try AskWorld()
        #expect(w.closedDays == 0)
        try w.close(1...6)
        #expect(w.closedDays == 6)
        #expect(!DayCloseReviewAsk.shouldAsk(closedDays: w.closedDays, askedAt: nil, isFixture: false))
        try w.close(7...7)
        #expect(w.closedDays == 7)
        #expect(DayCloseReviewAsk.shouldAsk(closedDays: w.closedDays, askedAt: nil, isFixture: false))
        // 重开一天：少 1
        try w.reopen(3)
        #expect(w.closedDays == 6)
        // 同一天重开再收：不重复算
        try w.close(3...3)
        #expect(w.closedDays == 7)
        // 重复收同一天是错（引擎拒绝），行数不动
        #expect(throws: DayCloseError.alreadyClosed("2026-11-03")) { try w.close(3...3) }
        #expect(w.closedDays == 7)
    }

    // MARK: - ③ slipDismissed

    @Test func asksOnceAfterTheSeventhClose() async throws {
        let w = try AskWorld()
        try w.close(1...7)
        let task = w.dismissSlip()
        #expect(task != nil)
        // 起了任务、还没醒：什么都没请
        #expect(w.counter.calls == 0)
        #expect(w.askedAt == nil)
        // 醒来：请一次、记下时刻
        await task?.value
        #expect(w.counter.calls == 1)
        #expect(w.askedAt == w.stamp)
        // 再来一次日结单关掉：不再起任务、不再请
        let again = w.dismissSlip()
        #expect(again == nil)
        await again?.value
        #expect(w.counter.calls == 1)
        #expect(w.askedAt == w.stamp)
    }

    @Test func doesNotAskBeforeSevenCloses() async throws {
        let w = try AskWorld()
        try w.close(1...6)
        let task = w.dismissSlip()
        #expect(task == nil)
        await task?.value
        #expect(w.counter.calls == 0)
        #expect(w.askedAt == nil)
        // 第 7 天收了，下一次关掉日结单才请
        try w.close(7...7)
        let seventh = w.dismissSlip()
        #expect(seventh != nil)
        await seventh?.value
        #expect(w.counter.calls == 1)
        #expect(w.askedAt != nil)
    }

    @Test func fixtureNeverAsks() async throws {
        let w = try AskWorld()
        try w.close(1...9)
        let task = w.dismissSlip(isFixture: true)
        #expect(task == nil)
        await task?.value
        #expect(w.counter.calls == 0)
        #expect(w.askedAt == nil)
    }

    @Test func doesNotAskWhenTheStreetIsNotCalmOnWakeUp() async throws {
        let w = try AskWorld()
        try w.close(1...7)
        let task = w.dismissSlip()
        #expect(task != nil)
        // 睡着的这 1 秒里又打出了一张日结单（比如接着收了别的一天）
        w.router.show(.dayClosed(dayKey: w.dayKey(7)))
        await task?.value
        #expect(w.counter.calls == 0)
        #expect(w.askedAt == nil)
        // 下一次日结单关掉、界面平静了：再试，这回请
        w.router.hideOverlay()
        let retry = w.dismissSlip()
        #expect(retry != nil)
        await retry?.value
        #expect(w.counter.calls == 1)
        #expect(w.askedAt == w.stamp)
    }

    @Test func doesNotRecordWhenThereIsNoForegroundWindow() async throws {
        let w = try AskWorld()
        w.counter.answer = false
        try w.close(1...7)
        let first = w.dismissSlip()
        #expect(first != nil)
        await first?.value
        // 调了、但没找到前台窗口（false）：什么都不记
        #expect(w.counter.calls == 1)
        #expect(w.askedAt == nil)
        // 下次日结单关掉时还会再试；这回找到了
        w.counter.answer = true
        let second = w.dismissSlip()
        #expect(second != nil)
        await second?.value
        #expect(w.counter.calls == 2)
        #expect(w.askedAt == w.stamp)
    }

    @Test func rechecksOnWakeUp() async throws {
        // 别处已经请过了：两张日结单连着关掉，两个任务都在睡，只请一次
        let w = try AskWorld()
        try w.close(1...7)
        let a = w.dismissSlip()
        let b = w.dismissSlip()
        #expect(a != nil)
        #expect(b != nil)
        await a?.value
        await b?.value
        #expect(w.counter.calls == 1)

        // 睡着的时候撤销了收摊：回到 6 天，不请
        let v = try AskWorld()
        try v.close(1...7)
        let c = v.dismissSlip()
        #expect(c != nil)
        try v.reopen(7)
        #expect(v.closedDays == 6)
        await c?.value
        #expect(v.counter.calls == 0)
        #expect(v.askedAt == nil)
    }

    // MARK: - ④ 记号不进 resetAll

    @Test func askedMarkIsNotResetByResetAll() {
        #expect(DayCloseReviewAsk.askedAtKey == "v7.reviewAskedAt")
        #expect(!StreetSettings.Key.all.contains(DayCloseReviewAsk.askedAtKey))
    }
}
