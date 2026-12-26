//
//  N1CalendarDayTests.swift
//  financeTests · v7 AI 接口批 · 第二轮 N1：全 App 一天 = 日历日 0:00–24:00（RULINGS F1）+ 背景信息带时区名（F2-10）
//
//  钉住：00:30 的「今天」是新的一天；00:30 昨天没收 → 街区出「昨天忘了收摊」、大钮不亮；`isLate`；
//  「帮我收摊」的三种时段（22:00–24:00 / 0:00–22:00 昨天没收 / 0:00–22:00 昨天收过）；22:00 通知的钮过零点；
//  月结单 0 点打；小组件时间线只有 22:00 / 0:00；接口不再认 `business_today`、背景信息带 `tz` 不带 `business_day`。
//
//  跑法：`bash scripts/v7/test.sh financeTests/N1CalendarDayTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
@Suite("N1 一天 = 日历日", .v7Serial)
struct N1CalendarDayTests {

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 11) -> Date {
        MockupFixture.date(2026, month, day, hour, minute)
    }

    // MARK: - 今天 / 收摊时间 / 补收

    @Test func halfPastMidnightIsANewDay() {
        #expect(DayCloseEngine.currentDayKey(at: at(25, 0, 30)) == "2026-11-25")
        #expect(DayCloseEngine.currentDayKey(at: at(25, 0, 30)) == StreetClock.dayKey(at(25, 0, 30)))
        #expect(DayCloseEngine.currentDayKey(at: at(24, 23, 59)) == "2026-11-24")
        #expect(DayCloseEngine.isCloseTime(at(24, 22, 0)))
        #expect(DayCloseEngine.isCloseTime(at(24, 23, 59)))
        #expect(DayCloseEngine.isCloseTime(at(25, 0, 0)) == false)
        #expect(DayCloseEngine.isCloseTime(at(25, 0, 30)) == false)
        #expect(DayCloseEngine.isCloseTime(at(25, 3, 59)) == false)
    }

    @Test func isLateMeansEarlierThanTodayByTheCalendar() throws {
        // 23:59 收今天：不是补收；00:01 再收昨天：补收（封照给）。
        let (c1, ctx1) = try E1Test.seededStore()
        _ = c1
        let (onTime, _) = try DayCloseEngine.close(dayKey: "2026-11-24", env: E1Test.mockupEnv(now: at(24, 23, 59)), context: ctx1)
        #expect(onTime.isLate == false)
        let (c2, ctx2) = try E1Test.seededStore()
        _ = c2
        let seals = StampEngine.sealCount(context: ctx2)
        let (late, seal) = try DayCloseEngine.close(dayKey: "2026-11-24", env: E1Test.mockupEnv(now: at(25, 0, 1)), context: ctx2)
        #expect(late.isLate)
        #expect(seal.awardKind == .seal)
        #expect(StampEngine.sealCount(context: ctx2) == seals + 1)
        // 连续天数不断：补收的 11.24 接上前面的。
        #expect(DayCloseEngine.closeStreak(endingAt: "2026-11-24", context: ctx2) >= 1)
    }

    @Test func afterMidnightTheStreetOffersTheLateNoteNotTheButton() throws {
        let w = try StreetWorld(now: at(25, 0, 30))
        defer { w.tearDown() }
        let m = w.home()
        #expect(m.todayKey == "2026-11-25")
        #expect(m.today.button == nil)
        #expect(m.today.tag != .notClosed)
        let note = try #require(m.notesAfterStreet.first { $0.id == "yesterday-2026-11-24" })
        #expect(note.action == .closeDay("2026-11-24"))
        #expect(DayCloseEngine.unclosedYesterday(env: E1Test.mockupEnv(now: at(25, 0, 30)), context: w.ctx)?.dayKey == "2026-11-24")
    }

    // MARK: - 「帮我收摊」：三种时段

    @Test func defaultCloseDayFollowsTheThreeWindows() throws {
        let (c, ctx) = try E1Test.seededStore()
        _ = c
        // 0:00–22:00、昨天（11.23）没收 → 补收昨天
        #expect(DayCloseEngine.defaultCloseDayKey(env: E1Test.mockupEnv(now: at(24, 9, 41)), context: ctx) == "2026-11-23")
        // 22:00–24:00 → 今天（昨天没收也是今天，同街区大钮）
        #expect(DayCloseEngine.defaultCloseDayKey(env: E1Test.mockupEnv(now: at(24, 22, 30)), context: ctx) == "2026-11-24")
        // 0:00–22:00、昨天收过了 → 今天
        try DayCloseEngine.close(dayKey: "2026-11-23", env: E1Test.mockupEnv(), context: ctx)
        #expect(DayCloseEngine.defaultCloseDayKey(env: E1Test.mockupEnv(now: at(24, 9, 41)), context: ctx) == "2026-11-24")
        // 第一天打开（昨天在开街之前）→ 今天
        let first = E1Test.env(now: at(24, 9, 41), firstOpenAt: at(24, 9, 0))
        let (c2, ctx2) = try E1Test.store()
        _ = c2
        #expect(DayCloseEngine.defaultCloseDayKey(env: first, context: ctx2) == "2026-11-24")
    }

    @Test(arguments: [(hour: 22, minute: 30, expected: "2026-11-24", late: false),
                      (hour: 9, minute: 41, expected: "2026-11-23", late: true),
                      (hour: 0, minute: 30, expected: "2026-11-23", late: true)])
    func keeperCloseUpPicksTheDay(hour: Int, minute: Int, expected: String, late: Bool) async throws {
        let (c, ctx) = try E1Test.seededStore()
        _ = c
        let saved = StreetSettings.firstOpenAt
        StreetSettings.firstOpenAt = MockupFixture.firstOpenAt
        defer { StreetSettings.firstOpenAt = saved }
        // 0:30 那一档挪到 11.24 00:30（昨天 = 11.23，夹具里没收）。
        let now = at(24, hour, minute)
        let engine = KeeperEngine(model: RulesOnlyKeeperModel(), readiness: { true }, clock: { now }, lang: { "zh-Hans" })
        guard case .proposal(let p) = await engine.handle("帮我收摊", context: ctx) else {
            Issue.record("「帮我收摊」没摆确认小票")
            return
        }
        #expect(p.kind == .closeDay(dayKey: expected))
        #expect(p.summaryZh.hasPrefix(late ? "补收摊 · " : "收摊 · "))
    }

    @Test func keeperCloseUpTakesTodayOnceYesterdayIsClosedOrTodayIsNamed() async throws {
        let (c, ctx) = try E1Test.seededStore()
        _ = c
        let saved = StreetSettings.firstOpenAt
        StreetSettings.firstOpenAt = MockupFixture.firstOpenAt
        defer { StreetSettings.firstOpenAt = saved }
        let now = at(24, 9, 41)
        let engine = KeeperEngine(model: RulesOnlyKeeperModel(), readiness: { true }, clock: { now }, lang: { "zh-Hans" })
        // 点名「今天」就收今天（不改成补收昨天）
        if case .proposal(let p) = await engine.handle("今天收摊吧", context: ctx) {
            #expect(p.kind == .closeDay(dayKey: "2026-11-24"))
        } else { Issue.record("「今天收摊吧」没摆确认小票") }
        // 「把昨天的补收了」照旧
        if case .proposal(let p) = await engine.handle("把昨天的补收了", context: ctx) {
            #expect(p.kind == .closeDay(dayKey: "2026-11-23"))
        } else { Issue.record("「把昨天的补收了」没摆确认小票") }
        // 昨天收过了，「帮我收摊」= 今天
        try DayCloseEngine.close(dayKey: "2026-11-23", env: E1Test.mockupEnv(), context: ctx)
        if case .proposal(let p) = await engine.handle("帮我收摊", context: ctx) {
            #expect(p.kind == .closeDay(dayKey: "2026-11-24"))
        } else { Issue.record("昨天收过之后「帮我收摊」没摆确认小票") }
        #expect(KeeperRules.closeDayNamesDay("帮我收摊") == false)
        #expect(KeeperRules.closeDayNamesDay("close up") == false)
        #expect(KeeperRules.closeDayNamesDay("close up for today"))
    }

    // MARK: - 22:00 通知的「收摊」钮

    @Test func notificationButtonClosesTheNotificationsDay() throws {
        #expect(NotificationEngine.closeDayKey(identifier: "paylog.close.2026-11-24", deliveredAt: at(24, 22)) == "2026-11-24")
        // 标识认不出：用送达那一刻的日历日
        #expect(NotificationEngine.closeDayKey(identifier: "something-else", deliveredAt: at(24, 22)) == "2026-11-24")
        #expect(NotificationEngine.closeDayKey(identifier: "paylog.close.bad", deliveredAt: at(24, 22)) == "2026-11-24")

        // 过了 0 点才按：收的是通知那一天（11.24），算补收。钮现在打开 App：壳记下那一天、等启动跑完再收并摆日结单
        // （整条路的详细断言在 `NotificationCloseHandoffTests`，这里只钉「收的是通知那一天」）。
        let w = try StreetWorld(now: at(25, 0, 30))
        defer { w.tearDown() }
        let key = NotificationEngine.closeDayKey(identifier: NotificationEngine.closePrefix + "2026-11-24", deliveredAt: at(24, 22))
        let signal = NotificationCloseSignal()
        let router = AppRouter()
        let ctx = w.ctx
        router.effects = AppRouterEffects(closeToday: { nil }, runMockScreen: { _, _ in false },
                                          closeDay: { StreetActions.closeDayForNotification(dayKey: $0, context: ctx, feedback: false) })
        signal.request(dayKey: key)
        #expect(ShellHandoff.drainNotificationClose(router: router, startupDone: true, signal: signal))
        let slip = try #require(DayCloseEngine.dayClose(dayKey: "2026-11-24", context: w.ctx))
        #expect(slip.isLate)
        #expect(DayCloseEngine.dayClose(dayKey: "2026-11-25", context: w.ctx) == nil)
        #expect(router.overlay == .dayClosed(dayKey: "2026-11-24"))
        // 已经收过：不再收（行数不变），只再摆一次那张日结单
        router.hideOverlay()
        let count = try w.ctx.fetchCount(FetchDescriptor<DayClose>())
        signal.request(dayKey: key)
        #expect(ShellHandoff.drainNotificationClose(router: router, startupDone: true, signal: signal))
        #expect(try w.ctx.fetchCount(FetchDescriptor<DayClose>()) == count)
        #expect(router.overlay == .dayClosed(dayKey: "2026-11-24"))
    }

    // MARK: - 小组件的收摊钮（总控 11-11 追加：同通知钮的规矩）

    @Test func widgetCloseButtonAfterMidnightClosesYesterdayOrNothing() throws {
        // 00:00:30 按：昨天（11.24）没收 → 收昨天、算补收；今天（11.25）不碰。
        let halfMinute = at(25, 0, 0).addingTimeInterval(30)
        let w = try StreetWorld(now: halfMinute)
        defer { w.tearDown() }
        #expect(StreetActions.widgetCloseDayKey(now: halfMinute, context: w.ctx) == "2026-11-24")
        #expect(StreetActions.closeTodayForDeepLink(context: w.ctx, now: halfMinute, feedback: false) == "2026-11-24")
        let slip = try #require(DayCloseEngine.dayClose(dayKey: "2026-11-24", context: w.ctx))
        #expect(slip.isLate)
        #expect(DayCloseEngine.dayClose(dayKey: "2026-11-25", context: w.ctx) == nil)
        // 再按一次（昨天已经收过）：什么都不写
        let closes = try w.ctx.fetchCount(FetchDescriptor<DayClose>())
        let records = try w.ctx.fetchCount(FetchDescriptor<ChangeRecord>())
        let awards = try w.ctx.fetchCount(FetchDescriptor<Award>())
        #expect(StreetActions.widgetCloseDayKey(now: halfMinute, context: w.ctx) == nil)
        #expect(StreetActions.closeTodayForDeepLink(context: w.ctx, now: halfMinute, feedback: false) == nil)
        #expect(try w.ctx.fetchCount(FetchDescriptor<DayClose>()) == closes)
        #expect(try w.ctx.fetchCount(FetchDescriptor<ChangeRecord>()) == records)
        #expect(try w.ctx.fetchCount(FetchDescriptor<Award>()) == awards)
        #expect(DayCloseEngine.dayClose(dayKey: "2026-11-25", context: w.ctx) == nil)
    }

    @Test func widgetCloseButtonAtHalfPastTenClosesToday() throws {
        let night = at(24, 22, 30)
        let w = try StreetWorld(now: night)
        defer { w.tearDown() }
        #expect(StreetActions.widgetCloseDayKey(now: night, context: w.ctx) == "2026-11-24")
        #expect(StreetActions.closeTodayForDeepLink(context: w.ctx, now: night, feedback: false) == "2026-11-24")
        let slip = try #require(DayCloseEngine.dayClose(dayKey: "2026-11-24", context: w.ctx))
        #expect(slip.isLate == false)
        #expect(DayCloseEngine.dayClose(dayKey: "2026-11-23", context: w.ctx) == nil)   // 昨天没收也不顺手收
    }

    // MARK: - 月结单 / 小组件

    /// F6-25：最后一天没收 → 0 点不打、新一期第一天 22:00 打；收了 → 0 点就打。
    @Test func statementWaitsForTheLastDayOrTenPM() throws {
        let (c, ctx) = try E1Test.store()
        _ = c
        E1Test.receipt(ctx, at(5, 12, month: 10), 10)
        try ctx.save()
        let open = at(1, 10, month: 10)
        let end = at(1, 0)                                                      // 11.01 00:00 = 10 月那一期的期末
        #expect(StatementEngine.isDue(periodEnd: end, env: E1Test.env(now: at(31, 23, 59, month: 10), firstOpenAt: open), context: ctx) == false)
        #expect(StatementEngine.isDue(periodEnd: end, env: E1Test.env(now: end, firstOpenAt: open), context: ctx) == false)
        #expect(StatementEngine.isDue(periodEnd: end, env: E1Test.env(now: at(1, 22), firstOpenAt: open), context: ctx))
        ctx.insert(DayClose(dayKey: "2026-10-31", closedAt: at(31, 22, 30, month: 10)))
        try ctx.save()
        #expect(StatementEngine.isDue(periodEnd: end, env: E1Test.env(now: end, firstOpenAt: open), context: ctx))
        let made = try StatementEngine.generateIfDue(env: E1Test.env(now: at(1, 0, 1), firstOpenAt: open), context: ctx)
        #expect(made.first?.periodKey == "2026-10")
    }

    @Test func widgetTimelineOnlyFlipsAtTenAndMidnight() {
        let cal = StreetWidgetClock.calendar
        for start in [at(24, 9, 41), at(24, 22, 30), at(25, 1, 15), at(25, 4, 0)] {
            let dates = StreetWidgetTimeline.entryDates(now: start, calendar: cal).dropFirst()
            let hours = Set(dates.map { cal.component(.hour, from: $0) })
            #expect(hours.isSubset(of: [22, 0]), "\(start): \(hours)")
            #expect(dates.allSatisfy { cal.component(.minute, from: $0) == 0 })
        }
        #expect(StreetWidgetClock.isCloseTime(at(24, 22), cal))
        #expect(StreetWidgetClock.isCloseTime(at(25, 0, 30), cal) == false)
    }

    @Test func widgetSnapshotAfterMidnightIsTheNewDay() throws {
        let (c, ctx) = try E1Test.seededStore()
        _ = c
        let snap = StreetWidgetSnapshotWriter.snapshot(context: ctx, now: at(25, 0, 30), lang: "zh-Hans", home: "GBP", billingDay: 1)
        #expect(snap.today.dayKey == "2026-11-25")
        #expect(snap.today.closed == false)
        #expect(snap.isCloseTime == false)
        let night = StreetWidgetSnapshotWriter.snapshot(context: ctx, now: at(24, 22, 30), lang: "zh-Hans", home: "GBP", billingDay: 1)
        #expect(night.isCloseTime)
    }

    // MARK: - 接口

    @Test func toolsNoLongerAcceptBusinessToday() throws {
        #expect(AssistantToolGetDay.resolve("business_today", now: at(24, 9, 41)) == nil)
        #expect(AssistantToolGetDay.resolve("today", now: at(25, 0, 30))?.key == "2026-11-25")
        #expect(AssistantPresenter.dayKey("business_today", now: at(24, 9, 41)) == nil)
        #expect(AssistantPresenter.dayKey("today", now: at(25, 0, 30)) == "2026-11-25")
        let (c, ctx) = try E1Test.seededStore()
        _ = c
        #expect(throws: AssistantToolError.self) {
            try ProposeDayCloseTool.dayKey(["date": "business_today"], now: at(24, 9, 41), lang: "zh-Hans", context: ctx)
        }
        // 生成的接口说明里不再出现 business_today / 营业日 / 04:00
        let text = try #require(AssistantToolCatalog.definitions).rendered()
        #expect(text.contains("business_today") == false)
        #expect(text.contains("business day") == false)
        #expect(text.contains("04:00") == false)
    }

    @Test func contextLineCarriesTzAndNoBusinessDay() throws {
        let (c, ctx) = try E1Test.seededStore()
        _ = c
        let services = AssistantServices(presenter: AssistantPresenter(), previews: AssistantPreviewStore(), handles: AssistantHandleStore(),
                                         help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        let toolCtx = AssistantToolContext(modelContext: ctx, now: at(25, 0, 30), lang: "zh-Hans", services: services)
        let header = AssistantContextHeader.make(ctx: toolCtx, lastReceiptID: nil)
        let tz = StreetClock.calendar.timeZone.identifier
        #expect(tz.isEmpty == false)
        #expect(header["tz"]?.stringValue == tz)
        #expect(header["business_day"] == nil)
        #expect(header["now"]?.stringValue == "2026-11-25T00:30")
        let overview = AssistantToolGetOverview.contextJSON(home: "GBP", range: PeriodEngine.range(containing: at(25, 0, 30)),
                                                             now: at(25, 0, 30), context: ctx)
        #expect(overview["tz"]?.stringValue == tz)
        #expect(overview["business_day"] == nil)
        #expect(overview["today"]?.stringValue == "2026-11-25")
        // 静态规则里也不再提 business_day / 04:00
        let rules = try #require(AssistantPrompt.rules)
        #expect(rules.contains("business_day") == false)
        #expect(rules.contains("04:00") == false)
        #expect(rules.contains("tz"))
    }
}
