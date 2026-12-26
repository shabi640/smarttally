//
//  MonthWidgetTests.swift
//  financeTests · v7 R1 · 「本月已花」小组件（69 小号）与锁屏长条（71）：快照里的数、中英文案、没设电力 / 上期没数 / 结账日 / 月初
//
//  数据两路：① `StreetWidgetSample`（手工构造的稿图快照：69 = £2,097.79 · 第 24 天 · +£86 · 电力剩 £318.20 · 还有 6 天；
//  71 = 记了星巴克 32 之后 £2,129.79 · +£118 · 电力剩 £286.20）；② 夹具内存库现算（`MockupFixture.seed` +
//  `StreetWidgetSnapshotWriter.snapshot`，FIXTURE §1 / §5）—— 证明快照本来就带着本月已花要的每个数（R1 没加字段）。
//  英文照 design/v7-street/mockups/i18n-en-3.js「69 / 71 本月已花」与「电力剩」「还有 # 天」两条。
//  K3：本月已花接过 1.0「Spent this month」的 kind 和它的五种大小、街区换新 kind；兼容补的锁屏圆 / 一行的文案。
//

import Testing
import Foundation
import SwiftData
import WidgetKit
@testable import finance

@Suite(.v7Serial)
@MainActor
struct MonthWidgetTests {

    let cal = StreetWidgetClock.calendar

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 11) -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = month; c.day = day; c.hour = hour; c.minute = minute
        return cal.date(from: c)!
    }

    private func cents(_ v: Double?) -> Int? { v.map { Int(($0 * 100).rounded()) } }

    // MARK: 稿图那一刻（69 / 71）

    @Test func screen69MonthCopy() {
        let s = StreetWidgetSample.screen69()
        #expect(StreetWidgetCopy.monthHeader(s) == "MONTH · 本月已花")
        #expect(StreetWidgetCopy.monthAmount(s) == "£2,098")
        #expect(StreetWidgetCopy.monthSub(s) == "24 天 · 比上月同期 +£86")
        let p = s.power!
        #expect(StreetWidgetCopy.monthPowerLeft(p, currency: "GBP", lang: s.lang) == .init(text: "电力剩 £318", bold: "£318"))
        #expect(StreetWidgetCopy.monthPowerRight(p, lang: s.lang) == .init(text: "还有 6 天", bold: nil))
    }

    @Test func screen69MonthCopyInEnglish() {
        let s = StreetWidgetSample.screen69(lang: "en")
        #expect(StreetWidgetCopy.monthHeader(s) == "MONTH · SPENT")
        #expect(StreetWidgetCopy.monthAmount(s) == "£2,098")
        #expect(StreetWidgetCopy.monthSub(s) == "24 days · +£86 vs last month")
        let p = s.power!
        #expect(StreetWidgetCopy.monthPowerLeft(p, currency: "GBP", lang: "en") == .init(text: "Power left £318", bold: "£318"))
        #expect(StreetWidgetCopy.monthPowerRight(p, lang: "en").text == "6 days left")
    }

    @Test func lockRect71InBothLanguages() {
        let zh = StreetWidgetTimeline.project(StreetWidgetSample.screen71(), to: at(24, 22), calendar: cal)
        #expect(StreetWidgetCopy.monthHeader(zh) == "MONTH · 本月已花")
        #expect(StreetWidgetCopy.monthAmount(zh) == "£2,130")
        #expect(StreetWidgetCopy.lockRectLine(zh) == "比上月同期 +£118 · 电力剩 £286")
        let en = StreetWidgetTimeline.project(StreetWidgetSample.screen71(lang: "en"), to: at(24, 22), calendar: cal)
        #expect(StreetWidgetCopy.monthHeader(en) == "MONTH · SPENT")
        #expect(StreetWidgetCopy.monthAmount(en) == "£2,130")
        #expect(StreetWidgetCopy.lockRectLine(en) == "+£118 vs last month · power £286 left")
        // 今天的数留给时间上面那一行
        #expect(StreetWidgetCopy.lockInline(zh) == "£81.50 · 4 张 · 还没收摊")
    }

    // MARK: 边界

    @Test func withoutPowerThereIsNoPowerLine() {
        // 看看派（没设电力）：小号不画电力条（视图看 `snap.power`），长条只剩「比上月同期」
        let s = StreetWidgetSample.screen69(withPower: false)
        #expect(s.power == nil)
        #expect(StreetWidgetCopy.monthSub(s) == "24 天 · 比上月同期 +£86")
        #expect(StreetWidgetCopy.lockRectLine(s) == "比上月同期 +£86")
        var en = s
        en.lang = "en"
        #expect(StreetWidgetCopy.lockRectLine(en) == "+£86 vs last month")
    }

    @Test func noComparisonWhenLastPeriodHadNothing() {
        var s = StreetWidgetSample.screen69()
        s.month.deltaVsLast = nil
        #expect(StreetWidgetCopy.monthSub(s) == "24 天")
        #expect(StreetWidgetCopy.lockRectLine(s) == "电力剩 £318")
        s.power = nil
        // 两样都没有：长条第三行退成「第几天」
        #expect(StreetWidgetCopy.lockRectLine(s) == "24 天")
        s.lang = "en"
        #expect(StreetWidgetCopy.lockRectLine(s) == "24 days")
        s.today.dayIndex = 1
        #expect(StreetWidgetCopy.monthSub(s) == "1 day")
    }

    @Test func negativeDeltaAndSingularDays() {
        var s = StreetWidgetSample.screen69(lang: "en")
        s.month.deltaVsLast = -40
        s.power?.daysLeft = 1
        #expect(StreetWidgetCopy.monthSub(s) == "24 days · −£40 vs last month")
        #expect(StreetWidgetCopy.monthPowerRight(s.power!, lang: "en").text == "1 day left")
    }

    @Test func billingDayTwentySaysPeriod() {
        // 结账日 20 号（UI-SPEC §3.15）：11.24 是 11.20 期的第 5 天；「本月 → 本期」「比上月同期 → 比上期同期」
        var s = StreetWidgetSample.screen69()
        s.month.billingDay = 20
        s.today.dayIndex = 5
        #expect(StreetWidgetCopy.monthHeader(s) == "PERIOD · 本期已花")
        #expect(StreetWidgetCopy.monthSub(s) == "5 天 · 比上期同期 +£86")
        #expect(StreetWidgetCopy.lockRectLine(s) == "比上期同期 +£86 · 电力剩 £318")
        s.lang = "en"
        #expect(StreetWidgetCopy.monthHeader(s) == "PERIOD · SPENT")
        #expect(StreetWidgetCopy.monthSub(s) == "5 days · +£86 vs last period")
    }

    @Test func powerOverRoundsBeforeSayingOver() {
        var s = StreetWidgetSample.screen69()
        s.power = .init(left: -0.4, of: 1200, daysLeft: 6, perDay: 0, segmentsOn: 0, state: "out")
        // 四舍五入不到 £1 就不说「多出」
        #expect(StreetWidgetCopy.monthPowerLeft(s.power!, currency: "GBP", lang: "zh-Hans").text == "电力剩 £0")
        s.power?.left = -62
        #expect(StreetWidgetCopy.monthPowerLeft(s.power!, currency: "GBP", lang: "en") == .init(text: "Power £62 over", bold: "£62"))
        #expect(StreetWidgetCopy.lockRectLine(s) == "比上月同期 +£86 · 电力多出 £62")
    }

    @Test func monthStartAtMidnightWithoutTheApp() {
        // 月初：11.30 20:00 写的快照，App 没开 → 时间线 12.01 00:00 那条把它推进新的一期
        var s = StreetWidgetSample.screen69()
        s.today.dayKey = "2026-11-30"
        s.today.dayLabel = "11.30 MON"
        s.today.dayIndex = 30
        s.generatedAt = at(30, 20)
        let m = StreetWidgetTimeline.project(s, to: at(1, 0, month: 12), calendar: cal)
        #expect(StreetWidgetCopy.monthAmount(m) == "£0")
        #expect(StreetWidgetCopy.monthSub(m) == "1 天")
        #expect(m.power == nil)
        #expect(StreetWidgetCopy.lockRectLine(m) == "1 天")
        // 00:00 是时间线本来就有的一条（不用为月初另加）
        #expect(StreetWidgetTimeline.entryDates(now: at(30, 20), calendar: cal).contains(at(1, 0, month: 12)))
    }

    @Test func deepLinkGoesToTheLedger() {
        #expect(StreetWidgetLinks.ledger.absoluteString == "paylog://ledger")
        #expect(STDeepLink.parse(StreetWidgetLinks.ledger) == .channel(.ledger))
    }

    // MARK: K3 · kind 互换（1.0「Spent this month」的 kind 给本月已花，街区换新 kind）

    /// 1.0 那张（`4f076eb2:PayLogWidget/MonthSpendWidget.swift`）的 kind 与 `supportedFamilies`，逐字抄来。
    static let legacyKind = "personal.finance.monthSpend"
    static let legacyFamilies: [WidgetFamily] = [.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline]

    @Test func monthTakesThe10KindWithEveryFamily() {
        #expect(StreetWidgetKinds.month == Self.legacyKind)
        // 1.0 的写入端（LedgerImportFlow / LedgerExport 还在调）刷的也是这一个 kind
        #expect(WidgetSnapshotStore.widgetKind == StreetWidgetKinds.month)
        // 1.0 有的五种一个不少（少一种，老用户放着的那种就变「不可用」），也没多出 1.0 没有的
        #expect(Set(StreetWidgetFamilies.month) == Set(Self.legacyFamilies))
        #expect(StreetWidgetFamilies.month.count == Set(StreetWidgetFamilies.month).count)
        // 稿图那两种（69 小号、71 长条）在里面
        #expect(StreetWidgetFamilies.month.contains(.systemSmall))
        #expect(StreetWidgetFamilies.month.contains(.accessoryRectangular))
    }

    @Test func streetMovedToItsOwnKind() {
        #expect(StreetWidgetKinds.street == "paylog.v7.street")
        // 街区的三种大小没变（小 = 今天、中 = 街、大 = 街 + 小票）
        #expect(StreetWidgetFamilies.street == [.systemSmall, .systemMedium, .systemLarge])
        // 六个 kind 各不相同；1.0 的 kind 只有本月已花在用；R1 的 paylog.v7.month 没有了（没发过版）
        #expect(Set(StreetWidgetKinds.all).count == 6)
        #expect(StreetWidgetKinds.all.filter { $0 == Self.legacyKind } == [StreetWidgetKinds.month])
        #expect(!StreetWidgetKinds.all.contains("paylog.v7.month"))
        #expect(StreetWidgetKinds.all == ["paylog.v7.street", "paylog.v7.say", "paylog.v7.bank", "personal.finance.monthSpend",
                                          "paylog.v7.lock.today", "paylog.v7.lock.stamps"])
        // 别的四个没动
        #expect(StreetWidgetFamilies.say == [.systemSmall])
        #expect(StreetWidgetFamilies.bank == [.systemMedium])
        #expect(StreetWidgetFamilies.lockToday == [.accessoryInline, .accessoryCircular])
        #expect(StreetWidgetFamilies.lockStamps == [.accessoryCircular])
    }

    @Test func circleCaptionIsJustALabel() {
        // 锁屏圆 · 本月已花（K3 兼容补的）：大字 = monthAmount，小字只是标签
        let s = StreetWidgetSample.screen69()
        #expect(StreetWidgetCopy.monthCircleCaption(s) == "本月已花")
        var en = s
        en.lang = "en"
        #expect(StreetWidgetCopy.monthCircleCaption(en) == "this month")
        var period = s
        period.month.billingDay = 20
        #expect(StreetWidgetCopy.monthCircleCaption(period) == "本期已花")
        period.lang = "en"
        #expect(StreetWidgetCopy.monthCircleCaption(period) == "this period")
    }

    @Test func inlineIsTheLongBarOnOneLine() {
        // 锁屏一行 · 本月已花（K3 兼容补的）：长条后两行并成一行，放不下从后往前去一段
        let zh = StreetWidgetTimeline.project(StreetWidgetSample.screen71(), to: at(24, 22), calendar: cal)
        #expect(StreetWidgetCopy.monthInlineCandidates(zh) == ["£2,130 · 比上月同期 +£118 · 电力剩 £286", "£2,130 · 比上月同期 +£118", "£2,130"])
        let en = StreetWidgetTimeline.project(StreetWidgetSample.screen71(lang: "en"), to: at(24, 22), calendar: cal)
        #expect(StreetWidgetCopy.monthInlineCandidates(en) == ["£2,130 · +£118 vs last month · power £286 left",
                                                               "£2,130 · +£118 vs last month", "£2,130"])
        // 两样都没有：同长条第三行退成「第几天」
        var bare = StreetWidgetSample.screen69(withPower: false)
        bare.month.deltaVsLast = nil
        #expect(StreetWidgetCopy.monthInlineCandidates(bare) == ["£2,098 · 24 天", "£2,098"])
        // 用过头：「电力多出」
        var over = StreetWidgetSample.screen69(withPower: false)
        over.power = .init(left: -62, of: 1200, daysLeft: 6, perDay: 0, segmentsOn: 0, state: "out")
        #expect(StreetWidgetCopy.monthInlineCandidates(over).first == "£2,098 · 比上月同期 +£86 · 电力多出 £62")
        // 长条那一行没变（拆出 lockRectParts 之后）
        #expect(StreetWidgetCopy.lockRectLine(zh) == "比上月同期 +£118 · 电力剩 £286")
        #expect(StreetWidgetCopy.lockRectParts(bare).isEmpty)
        #expect(StreetWidgetCopy.lockRectLine(bare) == "24 天")
    }

    // MARK: 夹具内存库现算的快照（69：规划派；71：记了星巴克之后）

    private func world() throws -> (ModelContainer, ModelContext) {
        MockupFixture.apply(settings: ())
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: "zh-Hans")
        return (container, context)
    }

    private func snap(_ context: ModelContext, lang: String = "zh-Hans") -> StreetWidgetSnapshot {
        StreetWidgetSnapshotWriter.snapshot(context: context, now: MockupFixture.now, lang: lang, home: "GBP", billingDay: 1)
    }

    @Test func fixtureSnapshotCarriesEveryMonthNumber() throws {
        let (container, ctx) = try world()
        _ = container
        // 看看派：本月 £2,097.79 · 第 24 天 · 比上月同期 +£86 · 没有电力
        let plain = snap(ctx)
        #expect(cents(plain.month.total) == 209_779)
        #expect(cents(plain.month.deltaVsLast) == 8_600)
        #expect(plain.today.dayIndex == 24)
        #expect(plain.power == nil)
        #expect(StreetWidgetCopy.monthAmount(plain) == "£2,098")
        #expect(StreetWidgetCopy.monthSub(plain) == "24 天 · 比上月同期 +£86")
        #expect(StreetWidgetCopy.lockRectLine(plain) == "比上月同期 +£86")
        // 规划派（02 变体）：电力剩 £318.20 · 还有 6 天 · 5 格
        try MockupFixture.seedPowerPlan(context: ctx)
        let planned = snap(ctx)
        let p = try #require(planned.power)
        #expect(cents(p.left) == 31_820)
        #expect(p.daysLeft == 6)
        #expect(p.segmentsOn == 5)
        #expect(StreetWidgetCopy.monthPowerLeft(p, currency: planned.month.currency, lang: planned.lang).text == "电力剩 £318")
        #expect(StreetWidgetCopy.monthPowerRight(p, lang: planned.lang).text == "还有 6 天")
        // 71：记了星巴克 32 之后 —— 本月 £2,130 · +£118 · 电力剩 £286
        try MockupFixture.seedAfterKeeperEntry(context: ctx, lang: "zh-Hans")
        let after = snap(ctx)
        #expect(cents(after.month.total) == 212_979)
        #expect(cents(after.month.deltaVsLast) == 11_800)
        #expect(StreetWidgetCopy.monthAmount(after) == "£2,130")
        #expect(StreetWidgetCopy.lockRectLine(after) == "比上月同期 +£118 · 电力剩 £286")
    }
}
