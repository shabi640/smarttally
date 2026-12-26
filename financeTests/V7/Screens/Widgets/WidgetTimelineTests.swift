//
//  WidgetTimelineTests.swift
//  financeTests · v7 W · 小组件时间线的翻转时刻、把快照推到某一刻、文案、最常去的两家店、金额与深链
//
//  数据：`StreetWidgetSample`（手工构造的稿图快照，FIXTURE §1 / §5 的数）。日历用 StreetWidgetClock.calendar
//  （系统时区；test.sh 钉 Europe/London —— 11.24 前后两地都不换夏令时，几点几分两边一样）。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
struct WidgetTimelineTests {

    let cal = StreetWidgetClock.calendar

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 11) -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = month; c.day = day; c.hour = hour; c.minute = minute
        return cal.date(from: c)!
    }

    private func cents(_ v: Double?) -> Int? { v.map { Int(($0 * 100).rounded()) } }

    // MARK: 时间线的时刻

    @Test func entriesFromTheMorning() {
        // 09:41 → 现在、22:00（收摊钮亮）、次日 00:00（新的一天：今天归零、收摊钮灭）。F1：只在 22:00 / 0:00 翻页，没有 04:00
        let dates = StreetWidgetTimeline.entryDates(now: at(24, 9, 41), calendar: cal)
        #expect(dates == [at(24, 9, 41), at(24, 22), at(25, 0)])
    }

    @Test func entriesAfterTen() {
        let dates = StreetWidgetTimeline.entryDates(now: at(24, 22, 30), calendar: cal)
        #expect(dates == [at(24, 22, 30), at(25, 0), at(25, 22)])
    }

    @Test func entriesInTheSmallHours() {
        let dates = StreetWidgetTimeline.entryDates(now: at(25, 1, 15), calendar: cal)
        #expect(dates == [at(25, 1, 15), at(25, 22), at(26, 0)])
    }

    @Test func entryExactlyAtTenIsNotDuplicated() {
        let dates = StreetWidgetTimeline.entryDates(now: at(24, 22), calendar: cal)
        #expect(dates == [at(24, 22), at(25, 0), at(25, 22)])
    }

    // MARK: 推到某一刻

    @Test func closeTimeFlipsAtTen() {
        let s = StreetWidgetSample.screen69()
        let before = StreetWidgetTimeline.project(s, to: at(24, 21, 59), calendar: cal)
        let after = StreetWidgetTimeline.project(s, to: at(24, 22), calendar: cal)
        #expect(before.isCloseTime == false)
        #expect(after.isCloseTime == true)
        // 同一天：今天的数不动
        #expect(cents(after.today.total) == 4950)
        #expect(after.today.count == 3)
        #expect(after.receipts.count == 3)
        #expect(StreetWidgetCopy.closeLine(before) == "还没收摊 · 22:00 能收")
        #expect(StreetWidgetCopy.closeLine(after) == "还没收摊")
        #expect(StreetWidgetCopy.isCloseDue(after))
        #expect(StreetWidgetCopy.closeButton(before) == "22:00–24:00 能收摊 · 打日结单")
        #expect(StreetWidgetCopy.closeButton(after) == "收摊 · 打日结单")
    }

    @Test func midnightStartsANewDay() {
        var s = StreetWidgetSample.screen69()
        s.today.closed = true
        let m = StreetWidgetTimeline.project(s, to: at(25, 0), calendar: cal)
        #expect(m.today.total == 0)
        #expect(m.today.count == 0)
        #expect(m.today.stamps == 0)
        #expect(m.today.dayKey == "2026-11-25")
        #expect(m.today.dayLabel == "11.25 WED")
        #expect(m.today.dayIndex == 25)
        #expect(m.receipts.isEmpty)
        #expect(m.shops.allSatisfy { !$0.lit })
        // F1：过了 0 点就是新的一天 —— 收摊钮灭、「收摊了」归 false（原来 00:00–04:00 还亮着、还算收过）
        #expect(m.isCloseTime == false)
        #expect(m.today.closed == false)
        // 同一期：本月不动，电力按 E7 公式重算（还有 5 天，每天 = 318.20 / 5）
        #expect(cents(m.month.total) == 209_779)
        #expect(m.power?.daysLeft == 5)
        #expect(cents(m.power?.perDay) == 6_364)
        #expect(m.power?.state == "normal")
        #expect(StreetWidgetCopy.lockInline(m) == "£0 · 还没开张")
    }

    @Test func sameDayKeepsClosedUntilMidnight() {
        var s = StreetWidgetSample.screen69()
        s.today.closed = true
        let m = StreetWidgetTimeline.project(s, to: at(24, 23, 59), calendar: cal)
        #expect(m.isCloseTime == true)
        #expect(m.today.closed == true)
        #expect(StreetWidgetCopy.isCloseDue(m) == false)
    }

    @Test func newPeriodResetsMonthPowerAndShops() {
        // 11.30 20:00 写的快照 → 12.01 00:00（结账日 1 号：换期）
        var s = StreetWidgetSample.screen69()
        s.today.dayKey = "2026-11-30"
        s.today.dayLabel = "11.30 MON"
        s.today.dayIndex = 30
        s.generatedAt = at(30, 20)
        let m = StreetWidgetTimeline.project(s, to: at(1, 0, month: 12), calendar: cal)
        #expect(m.today.dayKey == "2026-12-01")
        #expect(m.today.dayIndex == 1)
        #expect(m.month.total == 0)
        #expect(m.month.deltaVsLast == nil)
        #expect(m.power == nil)
        #expect(m.bank.income == 0)
        #expect(m.bank.incomeSources.isEmpty)
        let coffee = m.shops.first { $0.name == "Coffee" }
        #expect(coffee?.monthTotal == 0)
        #expect(coffee?.visits == 0)
        #expect(coffee?.dim == true)
        #expect(cents(coffee?.left) == 12_000)   // 额度 £120 整个回来（78.20 + 41.80）
        #expect(StreetWidgetCopy.streetDeltaLine(m) == nil)
    }

    @Test func billingDayTwentyKeepsThePeriodAcrossMonthEnd() {
        // 结账日 20 号：11.30 → 12.01 还在 11.20 期里，只是第几天 + 1、电力少一天
        var s = StreetWidgetSample.screen69()
        s.month.billingDay = 20
        s.today.dayKey = "2026-11-30"
        s.generatedAt = at(30, 20)
        let m = StreetWidgetTimeline.project(s, to: at(1, 0, month: 12), calendar: cal)
        #expect(m.today.dayIndex == 12)          // 11.20 起第 12 天
        #expect(cents(m.month.total) == 209_779)
        #expect(m.power?.daysLeft == 18)          // 11.20 期 30 天（到 12.20）− 12
        #expect(StreetWidgetCopy.streetMonthLine(m) == "还没开张 · 本期 £2,098")
    }

    @Test func earlierMomentLeavesTheSnapshotAlone() {
        let s = StreetWidgetSample.screen71()
        let m = StreetWidgetTimeline.project(s, to: at(24, 13), calendar: cal)
        #expect(m.today == s.today)
        #expect(m.receipts == s.receipts)
    }

    @Test func lowPowerStateRecomputedWhenADayPasses() {
        var s = StreetWidgetSample.screen69()
        s.power?.left = 100   // 100 / 1,200 < 5 / 30 ⇒ 有点快
        let m = StreetWidgetTimeline.project(s, to: at(25, 9), calendar: cal)
        #expect(m.power?.state == "low")
        #expect(StreetWidgetTimeline.powerState(left: -5, of: 1200, daysLeft: 3, days: 30) == "out")
        #expect(StreetWidgetTimeline.powerState(left: 600, of: 1200, daysLeft: 15, days: 30) == "normal")
    }

    // MARK: 文案

    @Test func zeroDayCopy() {
        var s = StreetWidgetSample.screen69()
        s.today.total = 0; s.today.count = 0; s.today.stamps = 0
        #expect(StreetWidgetCopy.todayAmount(s) == "£0")
        #expect(StreetWidgetCopy.todayCounts(s) == "还没开张")
        #expect(StreetWidgetCopy.lockInline(s) == "£0 · 还没开张")
        #expect(StreetWidgetCopy.largeSub(s) == "还没开张")
        s.lang = "en"
        #expect(StreetWidgetCopy.lockInline(s) == "£0 · not open yet")
        #expect(StreetWidgetCopy.todayCounts(s) == "not open yet")
    }

    @Test func screen69Copy() {
        let s = StreetWidgetSample.screen69()
        #expect(StreetWidgetCopy.todayHeader(s) == "TODAY · 11.24")
        #expect(StreetWidgetCopy.todayAmount(s) == "£49.50")
        #expect(StreetWidgetCopy.todayCounts(s) == "3 张 · 3 章")
        #expect(StreetWidgetCopy.streetMonthLine(s) == "3 张 · 本月 £2,098")
        #expect(StreetWidgetCopy.streetDeltaLine(s) == "比上月同期 +£86")
        #expect(StreetWidgetCopy.shopCount(s.shopCount, s.lang) == "10 家")
        let p = s.power!
        #expect(StreetWidgetCopy.powerLeft(p, currency: "GBP", lang: s.lang) == .init(text: "POWER · 剩 £318 / 1,200", bold: "£318"))
        #expect(StreetWidgetCopy.powerRight(p, currency: "GBP", lang: s.lang).text == "还有 6 天 · 每天 £53 · 节奏稳")
        #expect(StreetWidgetCopy.largeHeader(s) == "STREET · 11.24 TUE · 第 24 天")
        #expect(StreetWidgetCopy.totalStamps(s) == "1,318 章")
        #expect(StreetWidgetCopy.largeSub(s) == "3 张 · 3 章 · 营业中")
        #expect(StreetWidgetCopy.receiptSub(s.receipts[0], s.lang) == "咖啡 · 早上的拿铁")
        #expect(StreetWidgetCopy.payday(s, cal) == "下次工资 12.20")
        #expect(StreetWidgetCopy.incomeSourceLines(s) == [["工资 · 转账 · 利息"], ["工资 · 转账", "利息"], ["工资", "转账", "利息"]])
        #expect(StreetWidgetCopy.iouLines(s) == [["4 张欠条 · 我欠 £300"], ["4 张欠条", "我欠 £300"]])
        #expect(StreetWidgetCopy.vaultLines(s) == [["日本机票 £800 / 1,200"], ["日本机票", "£800 / 1,200"]])
        #expect(StreetWidgetCopy.litHeaderCandidates(s.lang) == ["今天来过的亮灯"])
    }

    @Test func screen69CopyInEnglish() {
        let s = StreetWidgetSample.screen69(lang: "en")
        #expect(StreetWidgetCopy.todayCounts(s) == "3 receipts · 3 stamps")
        #expect(StreetWidgetCopy.closeLine(s) == "Not closed · from 22:00")
        #expect(StreetWidgetCopy.streetMonthLine(s) == "3 receipts · month £2,098")
        #expect(StreetWidgetCopy.streetDeltaLine(s) == "+£86 vs last month")
        #expect(StreetWidgetCopy.powerLeft(s.power!, currency: "GBP", lang: "en").text == "POWER · left £318 / 1,200")
        #expect(StreetWidgetCopy.powerRight(s.power!, currency: "GBP", lang: "en").text == "6 days to go · per day £53 · steady")
        #expect(StreetWidgetCopy.largeHeader(s) == "STREET · 11.24 TUE · DAY 24")
        #expect(StreetWidgetCopy.largeSub(s) == "3 receipts · 3 stamps · open")
        #expect(StreetWidgetCopy.iouLines(s) == [["4 IOUs · I owe £300"], ["4 IOUs", "I owe £300"]])
        #expect(StreetWidgetCopy.incomeSourceLines(s).first == ["pay · transfer · interest"])   // 第五轮 R5A：稿图 70 英文 salary → pay
        #expect(StreetWidgetCopy.litHeaderCandidates(s.lang) == ["LIT = VISITED TODAY", "LIT = TODAY"])
        #expect(StreetWidgetCopy.closeButton(s) == "Close up 22:00–24:00 · day close")
    }

    @Test func lockScreen71Copy() {
        let s = StreetWidgetTimeline.project(StreetWidgetSample.screen71(), to: at(24, 22), calendar: cal)
        #expect(StreetWidgetCopy.lockInline(s) == "£81.50 · 4 张 · 还没收摊")
        // 长条 R1 起是本月已花（71 稿：MONTH · 本月已花 · £2,130 · 比上月同期 +£118 · 电力剩 £286）
        #expect(StreetWidgetCopy.monthHeader(s) == "MONTH · 本月已花")
        #expect(StreetWidgetCopy.monthAmount(s) == "£2,130")
        #expect(StreetWidgetCopy.lockRectLine(s) == "比上月同期 +£118 · 电力剩 £286")
        var en = s
        en.lang = "en"
        #expect(StreetWidgetCopy.lockInline(en) == "£81.50 · 4 receipts · not closed")
        #expect(StreetWidgetCopy.monthHeader(en) == "MONTH · SPENT")
        #expect(StreetWidgetCopy.lockRectLine(en) == "+£118 vs last month · power £286 left")
        var closed = s
        closed.today.closed = true
        #expect(StreetWidgetCopy.lockInline(closed) == "£81.50 · 4 张 · 收摊了")
        #expect(StreetWidgetCopy.closeLine(closed) == "收摊了")
        #expect(StreetWidgetCopy.closeButton(closed) == "收摊了 · 明天见")
        #expect(!StreetWidgetCopy.isCloseDue(closed))
    }

    @Test func bankLinesWhenThereIsNothing() {
        var s = StreetWidgetSample.screen69()
        s.bank.incomeSources = []
        s.bank.owedCount = 0
        s.bank.iOwe = 0
        s.bank.goalHave = nil
        #expect(StreetWidgetCopy.incomeSourceLines(s) == [["还没有进账"]])
        #expect(StreetWidgetCopy.iouLines(s) == [["没有欠条"]])
        #expect(StreetWidgetCopy.vaultLines(s) == [[""]])
        s.bank.incomeSources = ["salary", "transfer"]
        #expect(StreetWidgetCopy.incomeSourceLines(s) == [["工资 · 转账"], ["工资", "转账"]])
    }

    @Test func lockLampLightsWhenTodayHasReceipts() {
        // 71 稿：22:00 还没收摊、今天 4 张 —— 灯亮；一张都没有就灭
        var s = StreetWidgetSample.screen71()
        #expect(LockLampView.isLit(s))
        s.today.count = 0
        #expect(!LockLampView.isLit(s))
    }

    @Test func lockRectWithoutPowerSaysVersusLastMonth() {
        // 没设电力：长条第三行只剩「比上月同期」（UI-SPEC §3.17「设了电力的多一条，没设的那行写比上月同期」）
        let s = StreetWidgetSample.screen69(withPower: false)
        #expect(StreetWidgetCopy.lockRectLine(s) == "比上月同期 +£86")
    }

    @Test func powerUsedUpSaysOverNotOverspent() {
        var s = StreetWidgetSample.screen69()
        s.power = .init(left: -62, of: 1200, daysLeft: 6, perDay: 0, segmentsOn: 0, state: "out")
        #expect(StreetWidgetCopy.powerRight(s.power!, currency: "GBP", lang: "zh-Hans").text == "还有 6 天 · 用完了 · 多出 £62")
        #expect(StreetWidgetCopy.powerLeft(s.power!, currency: "GBP", lang: "zh-Hans").text == "POWER · 剩 £0 / 1,200")
        #expect(StreetWidgetCopy.lockRectLine(s) == "比上月同期 +£86 · 电力多出 £62")
        #expect(StreetWidgetCopy.monthPowerLeft(s.power!, currency: "GBP", lang: "zh-Hans") == .init(text: "电力多出 £62", bold: "£62"))
    }

    @Test func noPercentAndNoForbiddenWordsAnywhere() {
        var all: [String] = []
        for lang in ["zh-Hans", "en"] {
            for base in [StreetWidgetSample.screen69(lang: lang), StreetWidgetSample.screen71(lang: lang)] {
                for t in [at(24, 9, 41), at(24, 22), at(25, 0), at(25, 4)] {
                    let s = StreetWidgetTimeline.project(base, to: t, calendar: cal)
                    all += [StreetWidgetCopy.todayAmount(s), StreetWidgetCopy.todayCounts(s), StreetWidgetCopy.closeLine(s),
                            StreetWidgetCopy.streetMonthLine(s), StreetWidgetCopy.streetDeltaLine(s) ?? "",
                            StreetWidgetCopy.largeHeader(s), StreetWidgetCopy.largeSub(s), StreetWidgetCopy.closeButton(s),
                            StreetWidgetCopy.lockInline(s), StreetWidgetCopy.lockRectLine(s),
                            StreetWidgetCopy.monthHeader(s), StreetWidgetCopy.monthAmount(s), StreetWidgetCopy.monthSub(s),
                            StreetWidgetCopy.monthCircleCaption(s)]
                    all += StreetWidgetCopy.monthInlineCandidates(s)   // K3 补的锁屏一行 · 本月已花
                    all += (StreetWidgetCopy.incomeSourceLines(s) + StreetWidgetCopy.iouLines(s) + StreetWidgetCopy.vaultLines(s)).flatMap { $0 }
                    if let p = s.power {
                        all += [StreetWidgetCopy.powerLeft(p, currency: "GBP", lang: lang).text,
                                StreetWidgetCopy.powerRight(p, currency: "GBP", lang: lang).text,
                                StreetWidgetCopy.monthPowerLeft(p, currency: "GBP", lang: lang).text,
                                StreetWidgetCopy.monthPowerRight(p, lang: lang).text]
                    }
                }
            }
        }
        let bad = all.filter { t in ["%", "超支", "休业", "评级", "评分", "overspent", "over budget"].contains { t.contains($0) } }
        #expect(bad.isEmpty, "出现了百分比或禁词：\(bad)")
    }

    // MARK: 最常去的两家店

    @Test func frequentTwoUsesTheSnapshotPick() {
        let s = StreetWidgetSample.screen69()
        // E7：本月次数最多 —— 出行 15 次、吃饭 12 次（69 稿画的是咖啡 / 吃饭，E7-NOTES ③-10）
        #expect(StreetWidgetTimeline.frequentTwo(s).map(\.name) == ["Travel", "Food"])
    }

    @Test func frequentTwoFallsBackToVisitsThenStreetOrder() {
        var s = StreetWidgetSample.screen69()
        s.frequentShops = []
        #expect(StreetWidgetTimeline.frequentTwo(s).map(\.name) == ["Travel", "Food"])
        // 次数一样（第一天，全是 0）→ 街上的顺序：咖啡、日用
        s.shops = s.shops.map { var m = $0; m.visits = 0; return m }
        #expect(StreetWidgetTimeline.frequentTwo(s).map(\.name) == ["Coffee", "Grocery"])
        // 快照只给了一家 → 补上次数最多的另一家
        s = StreetWidgetSample.screen69()
        s.frequentShops = [s.shops[3]]
        #expect(StreetWidgetTimeline.frequentTwo(s).map(\.name) == ["Food", "Travel"])
        // 街上只有一家
        s.frequentShops = []
        s.shops = [s.shops[0]]
        #expect(StreetWidgetTimeline.frequentTwo(s).map(\.name) == ["Coffee"])
    }

    // MARK: 金额与深链

    @Test func moneyFormats() {
        #expect(StreetWidgetMoney.exact(49.5, "GBP") == "£49.50")
        #expect(StreetWidgetMoney.whole(2097.79, "GBP") == "£2,098")
        #expect(StreetWidgetMoney.plain(1200) == "1,200")
        #expect(StreetWidgetMoney.signed(86, "GBP") == "+£86")
        #expect(StreetWidgetMoney.signed(-6, "GBP") == "−£6")
        #expect(StreetWidgetMoney.bare(4.6, "GBP") == "4.60")
        #expect(StreetWidgetMoney.bare(-35, "GBP") == "+35.00")
        #expect(StreetWidgetMoney.exact(1180, "JPY") == "¥1,180")
    }

    @Test func deepLinks() {
        let id = UUID(uuidString: "57000000-0000-4000-8000-000000000001")!
        #expect(StreetWidgetLinks.street.absoluteString == "paylog://street")
        #expect(StreetWidgetLinks.ledger.absoluteString == "paylog://ledger")
        #expect(StreetWidgetLinks.close.absoluteString == "paylog://close")
        #expect(StreetWidgetLinks.keeperMic.absoluteString == "paylog://keeper?say=&mic=1")
        #expect(StreetWidgetLinks.shop(id).absoluteString == "paylog://shop/57000000-0000-4000-8000-000000000001")
        #expect(StreetWidgetLinks.pay(id).absoluteString == "paylog://pay/57000000-0000-4000-8000-000000000001")
        #expect(StreetWidgetLinks.receipt(id).absoluteString == "paylog://receipt/57000000-0000-4000-8000-000000000001")
        #expect(StreetWidgetLinks.bank(.ious).absoluteString == "paylog://bank/ious")
        #expect(StreetWidgetLinks.bank(.income).absoluteString == "paylog://bank/income")
        #expect(StreetWidgetLinks.bank(.vault).absoluteString == "paylog://bank/vault")
    }

    @Test func galleryPageNumbers() {
        #expect(WidgetsGalleryPage.normalized(0) == 0)
        #expect(WidgetsGalleryPage.normalized(2) == 2)
        #expect(WidgetsGalleryPage.normalized(69) == 0)
        #expect(WidgetsGalleryPage.normalized(71) == 2)
        #expect(WidgetsGalleryPage.normalized(9) == 2)
        #expect(MockupScreensW.page(for: "70-widgets-2") == 1)
        #expect(MockupScreensW.page(for: "nope") == nil)
    }
}
