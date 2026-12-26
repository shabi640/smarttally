//
//  StreetScreensTests.swift
//  financeTests · v7 屏幕组 U1（街区：01 02 03 05 25 49 · 04 · 26）
//
//  钉三样（U1 简报「单测」）：
//  ① 今天块 / 牌子 / 纸条的文案拼接（中英）；② 22:00 判定 → 标签与大钮；③ 日结单 / 路线页每一行的数字来自 DayClose 与小票。
//  数据用稿图夹具（`MockupFixture.seed`，内存库，现在 = 2026-11-24 09:41）；屏的变体照 `MockupScreensU1` 的 prepare 做。
//  不装引擎的事件处理器（`StreetEvents.reset()`）：只测街区读出来的字，不让告示 / 东西的处理器改库。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 世界

@MainActor
final class StreetWorld {
    let container: ModelContainer
    let ctx: ModelContext

    private let savedNow: () -> Date
    private let savedBillingDay: Int
    private let savedHome: String
    private let savedFirstOpen: Date?
    private let savedLate: Bool

    init(fixture: Bool = true, lang: String = "zh-Hans", now: Date? = nil) throws {
        container = try SharedModelContainer.makeInMemoryContainer()
        ctx = ModelContext(container)
        savedNow = StreetClock.now
        savedBillingDay = StreetSettings.billingDay
        savedHome = StreetSettings.homeCurrency
        savedFirstOpen = StreetSettings.firstOpenAt
        savedLate = StreetSettings.lateEntryStamps
        let pinned = now ?? MockupFixture.now
        StreetClock.now = { pinned }
        StreetSettings.billingDay = 1
        StreetSettings.homeCurrency = "GBP"
        StreetSettings.firstOpenAt = MockupFixture.firstOpenAt
        StreetSettings.lateEntryStamps = true
        StreetEvents.reset()
        if fixture { try MockupFixture.seed(into: ctx, lang: lang) }
    }

    func pin(_ date: Date) { StreetClock.now = { date } }

    func tearDown() {
        StreetClock.now = savedNow
        StreetSettings.billingDay = savedBillingDay
        StreetSettings.homeCurrency = savedHome
        StreetSettings.firstOpenAt = savedFirstOpen
        StreetSettings.lateEntryStamps = savedLate
        StreetEvents.reset()
    }

    func home(lang: String = "zh-Hans", currency: String? = nil, rate: Double? = nil) -> StreetHomeModel {
        StreetHomeModel.load(currency: currency, context: ctx, lang: lang, rate: rate)
    }

    func shop(_ model: StreetHomeModel, _ name: String) throws -> STShopFrontModel {
        try #require(model.shops.first { $0.name == name })
    }

    var allTransactions: Int { (try? ctx.fetchCount(FetchDescriptor<Transaction>())) ?? 0 }
}

@Suite(.v7Serial)
@MainActor
struct StreetScreensTests {

    // MARK: - ① 文案拼接（纯函数）

    @Test func moneyAndDatesFollowTheMockup() {
        #expect(StreetMoney.exact(49.5, "GBP") == "£49.50")
        #expect(StreetMoney.whole(2097.79, "GBP") == "£2,098")
        #expect(StreetMoney.signedWhole(86, "GBP") == "+£86")
        #expect(StreetMoney.signedWhole(-40.2, "GBP") == "−£40")
        #expect(StreetMoney.exact(12480, "JPY") == "¥12,480")
        #expect(StreetMoney.exact(-35, "GBP") == "−£35.00")
        #expect(StreetMoney.bare(4.6, "GBP") == "4.60")
        #expect(StreetMoney.bare(1280, "JPY") == "1,280")
        #expect(StreetMoney.bare(1200, "GBP", decimals: 0) == "1,200")
        #expect(StreetMoney.compact(62, "GBP") == "£62")
        #expect(StreetMoney.compact(61.37, "GBP") == "£61.37")
        #expect(StreetMoney.approx(58900.0 / 190, "GBP") == "≈ £310")
        #expect(StreetMoney.approx(480.0 / 190, "GBP") == "≈ £2.5")
        #expect(StreetMoney.approx(3800.0 / 190, "GBP") == "≈ £20")
        let d = MockupFixture.date(2026, 11, 24, 8, 12)
        #expect(StreetDates.mdWeekday(d) == "11.24 TUE")
        #expect(StreetDates.md(MockupFixture.date(2026, 8, 1)) == "08.01")
        #expect(StreetDates.hm(d) == "08:12")
        #expect(StreetDates.ordinal(24) == "24th")
        #expect(StreetDates.ordinal(22) == "22nd")
        #expect(StreetDates.plural(1, "receipt") == "1 receipt")
        #expect(StreetDates.plural(1318, "receipt") == "1,318 receipts")
    }

    @Test func todayBlockCopyInBothLanguages() {
        #expect(StreetCopy.headerDay("11.24 TUE", dayIndex: 24, lang: "zh-Hans") == "11.24 TUE · 第 24 天")
        #expect(StreetCopy.headerDay("11.24 TUE", dayIndex: 24, lang: "en") == "11.24 TUE · Day 24")
        #expect(StreetCopy.headerNight("11.24 TUE", time: "22:10", lang: "zh-Hans") == "11.24 TUE · 22:10 · 收摊时间")
        #expect(StreetCopy.headerNight("11.24 TUE", time: "22:10", lang: "en") == "11.24 TUE · 22:10 · CLOSING TIME")
        #expect(StreetCopy.headerNightVariants("11.24 TUE", time: "22:10", lang: "zh-Hans") == ["11.24 TUE · 22:10 · 收摊时间"])
        #expect(StreetCopy.headerNightVariants("11.24 TUE", time: "22:10", lang: "en")
                == ["11.24 TUE · 22:10 · CLOSING TIME", "11.24 TUE · 22:10 · CLOSING", "11.24 TUE · 22:10"])
        #expect(StreetCopy.receiptsLine(3, lang: "zh-Hans") == "3 张小票")
        #expect(StreetCopy.receiptsLine(1, lang: "en") == "1 receipt")
        #expect(StreetCopy.receiptsLine(0, lang: "zh-Hans") == "还没有小票")
        #expect(StreetCopy.receiptsLine(0, lang: "en") == "no receipts yet")
        #expect(StreetCopy.stampsLine(5, lang: "en") == "5 stamps")
        #expect(StreetCopy.monthLine(total: "£2,098", delta: "+£86", naturalMonth: true, lang: "zh-Hans") == "本月 £2,098 · 比上月同期 +£86")
        #expect(StreetCopy.monthLine(total: "£2,098", delta: "+£86", naturalMonth: true, lang: "en") == "This month £2,098 · +£86 vs last month")
        #expect(StreetCopy.monthLine(total: "£205", delta: nil, naturalMonth: false, lang: "zh-Hans") == "本期 £205")
        #expect(StreetCopy.monthLine(total: "£205", delta: "−£3", naturalMonth: false, lang: "zh-Hans") == "本期 £205 · 比上期同期 −£3")
        #expect(StreetCopy.closedDaysLine(closed: 21, elapsed: 23, lang: "zh-Hans") == "收摊 21 / 23 天")
        #expect(StreetCopy.closedDaysLine(closed: 21, elapsed: 23, lang: "en") == "Closed 21 / 23 days")
        #expect(StreetCopy.closeButton(lang: "zh-Hans") == "收摊 · 打日结单")
        #expect(StreetCopy.closeButton(lang: "en") == "Close up · print day close")
        #expect(StreetCopy.streetLine(days: 5, total: "¥58,900", count: 23, lang: "zh-Hans") == "这条街 5 天 · ¥58,900 · 23 张")
        #expect(StreetCopy.streetLine(days: 5, total: "¥58,900", count: 23, lang: "en") == "This street: 5 days · ¥58,900 · 23 receipts")
        #expect(StreetCopy.approxLine("≈ £310", lang: "en") == "≈ £310 for reference only")
        #expect(StreetCopy.powerLeft(left: "£318", of: "1,200", lang: "en") == "Left £318 / 1,200")
        #expect(StreetCopy.powerDays(days: 6, perDay: "£53", lang: "zh-Hans") == "还有 6 天 · 每天还能 £53")
        #expect(StreetCopy.powerDays(days: 6, perDay: "£53", lang: "en") == "6 days to go · per day £53")
    }

    @Test func plaqueAndNotesCopyInBothLanguages() {
        #expect(StreetCopy.plaque(since: "08.01", days: 116, firstDay: false, receipts: 1318, seals: 86, have: 11, total: 32,
                                  lang: "zh-Hans") == ["SINCE 08.01 · 116 天", "1,318 张 · 86 封", "东西 11 / 32"])
        #expect(StreetCopy.plaque(since: "08.01", days: 116, firstDay: false, receipts: 1318, seals: 86, have: 11, total: 32,
                                  lang: "en") == ["SINCE 08.01 · 116 days", "1,318 receipts · 86 seals", "Items 11 / 32"])
        #expect(StreetCopy.plaque(since: "11.01", days: 1, firstDay: true, receipts: 0, seals: 0, have: 0, total: 32,
                                  lang: "zh-Hans") == ["SINCE 11.01 · 第 1 天", "0 张 · 0 封", "东西 0 / 32"])
        let yen = StreetCopy.plaqueForeign(symbol: "¥", name: StreetCopy.currencyName("JPY"), since: "10.03", days: 5, receipts: 23,
                                           seals: 5, homeSymbol: "£", homeName: StreetCopy.currencyName("GBP"), lang: "zh-Hans")
        #expect(yen == ["¥ 日元街 · SINCE 10.03 · 5 天", "23 张 · 5 封", "英镑街照常"])
        let yenEN = StreetCopy.plaqueForeign(symbol: "¥", name: StreetCopy.currencyName("JPY"), since: "10.03", days: 5, receipts: 23,
                                             seals: 5, homeSymbol: "£", homeName: StreetCopy.currencyName("GBP"), lang: "en")
        #expect(yenEN == ["¥ YEN STREET · SINCE 10.03 · 5 days", "23 receipts · 5 seals", "£ street as usual"])
        #expect(StreetCopy.streetChip(code: "GBP", isHome: true, since: nil, lang: "zh-Hans") == "£ 英镑街")
        #expect(StreetCopy.streetChip(code: "JPY", isHome: false, since: "10.03", lang: "zh-Hans") == "¥ 日元街 · 10.03 起")
        #expect(StreetCopy.streetChip(code: "GBP", isHome: true, since: nil, lang: "en") == "£ Pound street")
        #expect(StreetCopy.streetChip(code: "JPY", isHome: false, since: "10.03", lang: "en") == "¥ Yen · from 10.03")

        let y = StreetCopy.yesterdayNote(day: "11.23", count: 3, totals: "£48.50", lang: "zh-Hans")
        #expect(y.small == "11.23 · 昨天没收摊")
        #expect(y.text.text == "3 张小票 £48.50 都在，补一下就行，补的也算一个封。")
        #expect(y.text.bold == ["£48.50", "补的也算一个封"])
        #expect(y.button == "收摊 11.23")
        let yEN = StreetCopy.yesterdayNote(day: "11.23", count: 3, totals: "£48.50", lang: "en")
        #expect(yEN.small == "11.23 · YESTERDAY NOT CLOSED")
        #expect(yEN.text.text == "3 receipts £48.50 are all here, just close it up; a late close still earns a seal.")
        #expect(yEN.button == "Close up 11.23")
        let y0 = StreetCopy.yesterdayNote(day: "11.09", count: 0, totals: "£0", lang: "zh-Hans")
        #expect(y0.text.text == "昨天一张小票都没有，收一下就行，没花钱也算一个封。")

        let due = StreetCopy.dueNote(merchant: "Octopus Energy", billName: "电费", day: 24, last: "£62", sayAmount: "62", lang: "zh-Hans")
        #expect(due.small == "FIXED · 到日子了 · 每月 24 号 · 先问我")
        #expect(due.text.text == "Octopus Energy 电费 上回 £62，这回多少？说一句「电费 62」也行；没有就跳过。")
        #expect(due.text.bold == ["Octopus Energy 电费"])
        #expect(due.button == "打这张")
        let dueEN = StreetCopy.dueNote(merchant: "Octopus Energy", billName: "electricity", day: 24, last: "£62", sayAmount: "62",
                                       lang: "en")
        #expect(dueEN.small == "FIXED · DUE TODAY · MONTHLY ON THE 24TH · ASK ME")
        #expect(dueEN.text.text == "Octopus Energy electricity Last time £62. How much this time? Just saying \"electricity 62\" works too; nothing this month? Skip it.")
        #expect(dueEN.button == "Print it")

        #expect(StreetCopy.idleHint(days: 2, lang: "zh-Hans") == nil)
        #expect(StreetCopy.idleHint(days: 3, lang: "zh-Hans") == "三天没开门了，今天记一张？")
        #expect(StreetCopy.idleHint(days: 5, lang: "zh-Hans") == "5 天没开门了，今天记一张？")
        #expect(StreetCopy.idleHint(days: 3, lang: "en") == "Shut for 3 days. Log one today?")
        #expect(StreetCopy.ShopTimes.fixedAuto(day: 6).text(lang: "zh-Hans") == "6 号 · 自动")
        #expect(StreetCopy.ShopTimes.fixedAuto(day: 6).text(lang: "en") == "6th · Auto")
        #expect(StreetCopy.ShopTimes.dueToday(bill: "电费").text(lang: "zh-Hans") == "电费 · 今天到日子")
        #expect(StreetCopy.ShopTimes.visits(9, userShop: false).text(lang: "en") == "9 visits")
        #expect(StreetCopy.ShopTimes.visits(2, userShop: true).text(lang: "zh-Hans") == "2 次 · 自己开的")
        #expect(StreetCopy.skyLabel(month: 11, name: "灯串", lit: 2, lang: "zh-Hans") == "11 月 · 灯串 2 / 4")
        #expect(StreetCopy.skyLabel(month: 11, name: "Lights", lit: 2, lang: "en") == "Nov · Lights 2 / 4")
        #expect(StreetCopy.rowSubtitle(shop: "买买", note: nil, big: true, refund: false, approx: nil, lang: "zh-Hans") == "买买 · 大额")
        #expect(StreetCopy.rowSubtitle(shop: "买买", note: nil, big: false, refund: true, approx: nil, lang: "zh-Hans") == "买买 · 退款回来")
        #expect(StreetCopy.rowSubtitle(shop: "日用", note: "早饭", big: false, refund: false, approx: "≈ £2.6", lang: "zh-Hans") == "日用 · 早饭 · ≈ £2.6")
    }

    @Test func bigReceiptRule() {
        let period: [Double] = [4.6, 38.2, 6.7, 24.5, 12, 8, 59, 15]
        #expect(StreetCopy.isBig(amount: 59, isHomeCurrency: true, isBill: false, periodAmounts: period))
        #expect(!StreetCopy.isBig(amount: 38.2, isHomeCurrency: true, isBill: false, periodAmounts: period))
        #expect(!StreetCopy.isBig(amount: 1200, isHomeCurrency: true, isBill: true, periodAmounts: period))
        #expect(!StreetCopy.isBig(amount: 5420, isHomeCurrency: false, isBill: false, periodAmounts: period))
        #expect(!StreetCopy.isBig(amount: 59, isHomeCurrency: true, isBill: false, periodAmounts: [59, 1]))
    }

    // MARK: - ② 22:00 判定 → 标签与大钮

    @Test func closeTimeMapsToTagAndButton() {
        // F1：只有 22:00–24:00 是收摊时间；过了 0 点不是（原来 00:00–04:00 也算）。
        let cases: [(h: Int, m: Int, closeTime: Bool)] = [(21, 59, false), (22, 0, true), (23, 30, true), (23, 59, true),
                                                         (0, 0, false), (0, 30, false), (3, 59, false), (4, 0, false), (9, 41, false)]
        for c in cases {
            let now = MockupFixture.date(2026, 11, 24, c.h, c.m)
            let isClose = DayCloseEngine.isCloseTime(now)
            if isClose != c.closeTime { Issue.record("isCloseTime(\(c.h):\(c.m)) = \(isClose)") }
            let tag = StreetCopy.todayTag(isFirstDay: false, todayClosed: false, isCloseTime: isClose)
            #expect(tag == (c.closeTime ? .notClosed : .open))
            #expect(StreetCopy.showsCloseButton(todayClosed: false, isCloseTime: isClose) == c.closeTime)
            // 收过了：标签「已收摊」、没有大钮
            #expect(StreetCopy.todayTag(isFirstDay: false, todayClosed: true, isCloseTime: isClose) == .closed)
            #expect(!StreetCopy.showsCloseButton(todayClosed: true, isCloseTime: isClose))
        }
        #expect(StreetCopy.todayTag(isFirstDay: true, todayClosed: false, isCloseTime: false) == .notOpenYet)
        #expect(StreetCopy.todayTag(isFirstDay: true, todayClosed: false, isCloseTime: true) == .notOpenYet)
        #expect(StreetCopy.showsCloseButton(todayClosed: false, isCloseTime: true))
        #expect(StreetCopy.TodayTag.notClosed.text(lang: "zh-Hans") == "还没收摊")
        #expect(StreetCopy.TodayTag.notClosed.text(lang: "en") == "NOT CLOSED")
        #expect(StreetCopy.TodayTag.open.text(lang: "en") == "OPEN")
        #expect(StreetCopy.TodayTag.notOpenYet.text(lang: "zh-Hans") == "还没开张")
    }

    // MARK: - 01 看看派（夹具原样）

    @Test func streetWatchingFromFixture() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        // 夹具底子里咖啡 £120 / 买买 £150 定了额度：底子原样时招牌上就有「剩 £78」「剩 £12」（两层电力可以只设一层）
        let limited = w.home()
        #expect(try w.shop(limited, "咖啡").left == "剩 £78")
        #expect(try w.shop(limited, "买买").state == .low)
        MockupScreensU1.watching(w.ctx)        // 01 = 看看派：什么额度都没设
        let m = w.home()
        #expect(m.isHome)
        #expect(!m.isFirstDay)
        #expect(m.headerSub == "11.24 TUE · 第 24 天")
        #expect(m.stampCount == 1318)
        #expect(m.stampBars == 8)
        #expect(m.streets.isEmpty)        // 日元街的小票都在 10 月：这一期没有 ⇒ 不摆胶囊（01 稿图）
        #expect(m.today.big == "£49.50")
        #expect(m.today.n == "3 张小票")
        #expect(m.today.stampsLine == "3 个章")
        #expect(m.today.stamps == 3)
        #expect(m.today.tag == .open)
        #expect(m.today.capL.text == "本月 £2,098 · 比上月同期 +£86")
        #expect(m.today.capR?.text == "收摊 21 / 23 天")
        #expect(m.today.button == nil)
        #expect(m.power == nil)
        #expect(m.notesBeforeStreet.isEmpty)
        let note = try #require(m.notesAfterStreet.first)
        #expect(note.small == "11.23 · 昨天没收摊")
        #expect(note.text.text == "3 张小票 £48.50 都在，补一下就行，补的也算一个封。")
        #expect(note.button == "收摊 11.23")
        #expect(note.action == .closeDay("2026-11-23"))

        let coffee = try w.shop(m, "咖啡")
        #expect(coffee.amount == "£42")
        #expect(coffee.times == "9 次")
        #expect(coffee.state == .lit)
        #expect(coffee.neon)
        #expect(coffee.left == nil)
        let daily = try w.shop(m, "日用")
        #expect(daily.amount == "£226")
        #expect(daily.times == "8 次")
        let travel = try w.shop(m, "出行")
        #expect(travel.amount == "£88")
        #expect(travel.times == "15 次")
        let play = try w.shop(m, "玩乐")
        #expect(play.state == .dim)
        #expect(play.times == "还没来过")
        let home = try w.shop(m, "房子")
        #expect(home.amount == "1,200")
        #expect(home.times == "6 号 · 自动")
        #expect(home.state == .fixed)
        #expect(home.flag == "固定")
        let bank = try #require(m.shops.last)
        #expect(bank.id == StreetHomeModel.bankShopID)
        #expect(bank.amount == "£2,150")
        #expect(bank.times == "金库 · 进账 £3,404")
        #expect(bank.left == "欠我 £286")
        #expect(bank.flag == "进账 · 借还 · 金库")

        #expect(m.decorations.sky?.label == "11 月 · 灯串 2 / 4")
        #expect(m.decorations.sky?.lit == 2)
        #expect(m.decorations.lamps == [1, 4])
        #expect(m.decorations.lampStyle == .gas)
        #expect(m.decorations.bench)
        #expect(m.decorations.post)
        #expect(m.decorations.window == "plant")
        let receipts = StreetMoney.grouped(w.allTransactions)
        #expect(m.decorations.plaque == ["SINCE 08.01 · 116 天", "\(receipts) 张 · 86 封", "东西 11 / 32"])

        let today = try #require(m.todaySection)
        #expect(today.title == "今天的小票")
        #expect(today.right == "3 张 · 路线 ›")
        #expect(today.routeDayKey == "2026-11-24")
        #expect(today.head == "RECEIPT · 11.24")
        #expect(today.totalValue == "£49.50")
        #expect(today.stamp == nil)
        #expect(today.rows.map(\.tm) == ["08:12", "12:40", "13:30"])
        #expect(today.rows.map(\.n) == ["星巴克", "Tesco", "TfL"])
        #expect(today.rows.map(\.s) == ["咖啡 · 早上的拿铁", "日用 · 牛奶和水果", "出行 · 地铁"])
        #expect(today.rows.map(\.amount) == ["4.60", "38.20", "6.70"])
        #expect(today.rows.first?.id == MockupFixture.IDs.todayStarbucks.uuidString)
        let yesterday = try #require(m.yesterdaySection)
        #expect(yesterday.right == "3 张")
        #expect(yesterday.head == "RECEIPT · 11.23")
        #expect(yesterday.totalValue == "£48.50")
        #expect(yesterday.stamp == nil)
        #expect(yesterday.rows.map(\.n) == ["Nando's", "Amazon", "Zara"])
        #expect(yesterday.rows[0].tag == "补记")
        #expect(yesterday.rows[1].kind == .big)
        #expect(yesterday.rows[1].s == "买买 · 大额")
        #expect(yesterday.rows[2].kind == .income)
        #expect(yesterday.rows[2].amount == "35.00")
        #expect(yesterday.rows[2].s == "买买 · 退款回来")
        #expect(m.keeperHint == nil)
    }

    @Test func streetWatchingInEnglish() throws {
        let w = try StreetWorld(lang: "en")
        defer { w.tearDown() }
        let m = w.home(lang: "en")
        #expect(m.headerSub == "11.24 TUE · Day 24")
        #expect(m.today.n == "3 receipts")
        #expect(m.today.stampsLine == "3 stamps")
        #expect(m.today.capL.text == "This month £2,098 · +£86 vs last month")
        #expect(m.today.capR?.text == "Closed 21 / 23 days")
        #expect(m.decorations.sky?.label == "Nov · Lights 2 / 4")
        #expect(m.decorations.plaque?.last == "Items 11 / 32")
        #expect(m.decorations.plaque?.first == "SINCE 08.01 · 116 days")
        let note = try #require(m.notesAfterStreet.first)
        #expect(note.small == "11.23 · YESTERDAY NOT CLOSED")
        #expect(note.text.text == "3 receipts £48.50 are all here, just close it up; a late close still earns a seal.")
        let coffee = try w.shop(m, "Coffee")
        #expect(coffee.times == "9 visits")
        let home = try w.shop(m, "Home")
        #expect(home.times == "6th · Auto")
        #expect(home.flag == "FIXED")
        let bank = try #require(m.shops.last)
        #expect(bank.times == "Vault · Income £3,404")
        #expect(bank.left == "Owed £286")
        let today = try #require(m.todaySection)
        #expect(today.title == "Today's receipts")
        #expect(today.right == "3 receipts · Route ›")
        #expect(today.rows.first?.s == "Coffee · morning latte")
        #expect(m.yesterdaySection?.rows.first?.tag == "LATE")
    }

    // MARK: - 02 规划派

    @Test func streetPlanningShowsPowerAndLimits() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        MockupScreensU1.plan(w.ctx)
        let m = w.home()
        let p = try #require(m.power)
        #expect(p.on == 5)
        #expect(p.pace == "节奏稳")
        #expect(p.state == .normal)
        #expect(p.capL.text == "剩 £318 / 1,200")
        #expect(p.capL.bold == ["£318"])
        #expect(p.capR.text == "还有 6 天 · 每天还能 £53")
        let coffee = try w.shop(m, "咖啡")
        #expect(coffee.left == "剩 £78")
        let buy = try w.shop(m, "买买")
        #expect(buy.state == .low)
        #expect(buy.left == "剩 £12")
        // 昨天收过了：没有纸条，昨天那张盖「已封」
        #expect(m.notesAfterStreet.isEmpty)
        #expect(m.yesterdaySection?.right == "3 张 · 已收摊")
        #expect(m.yesterdaySection?.stamp == "已 封")
        #expect(m.today.capR?.text == "收摊 22 / 23 天")
        let en = w.home(lang: "en")
        #expect(en.power?.capL.text == "Left £318 / 1,200")
        #expect(en.power?.capR.text == "6 days to go · per day £53")
        #expect(en.power?.pace == "Steady")
        #expect(try w.shop(en, "Coffee").left == "£78 left")
    }

    // MARK: - 03 22:10

    @Test func streetAtNightShowsTheCloseButton() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        MockupScreensU1.night(w.ctx)
        let m = w.home()
        #expect(m.headerSub == "11.24 TUE · 22:10 · 收摊时间")
        #expect(m.today.tag == .notClosed)
        #expect(m.today.button == "收摊 · 打日结单")
        #expect(m.today.big == "£81.50")
        #expect(m.today.n == "4 张小票")
        #expect(m.today.stamps == 5)
        #expect(m.today.capL.text == "本月 £2,130 · 比上月同期 +£118")
        #expect(m.today.capR?.text == "收摊 22 / 23 天")
        #expect(m.power?.capL.text == "剩 £286 / 1,200")
        #expect(m.power?.capR.text == "还有 6 天 · 每天还能 £48")
        #expect(try w.shop(m, "咖啡").amount == "£74")
        #expect(try w.shop(m, "咖啡").times == "10 次")
        #expect(try w.shop(m, "咖啡").left == "剩 £46")
        // 「记了星巴克」那张的备注按种的那一刻的语言写（MockupFixture.defaultLang = 测试进程的系统语言），只核店名那半
        #expect(m.todaySection?.rows.last?.s?.hasPrefix("咖啡 · ") == true)
        #expect(m.todaySection?.rows.last?.amount == "32.00")
        #expect(m.todaySection?.right == "4 张 · 路线 ›")
        let en = w.home(lang: "en")
        #expect(en.headerSub == "11.24 TUE · 22:10 · CLOSING TIME")
        #expect(en.today.button == "Close up · print day close")
    }

    // MARK: - 04 收摊 · 日结单

    @Test func closingTodayPrintsTheDaySlip() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        MockupScreensU1.night(w.ctx)
        let router = AppRouter()
        let outcome = StreetActions.closeDay(dayKey: "2026-11-24", router: router, context: w.ctx, feedback: false)
        #expect(outcome == .closed(dayKey: "2026-11-24"))
        #expect(router.overlay == .dayClosed(dayKey: "2026-11-24"))
        // 再点一次：不再收，只把日结单再给你看
        #expect(StreetActions.closeDay(dayKey: "2026-11-24", router: router, context: w.ctx, feedback: false)
                == .alreadyClosed(dayKey: "2026-11-24"))

        let slip = try #require(DayCloseSlip.load(dayKey: "2026-11-24", context: w.ctx, lang: "zh-Hans"))
        #expect(slip.leadTop == "CLOSED · 收摊")
        #expect(slip.leadBold == "街上的灯亮了")
        #expect(slip.head == "DAILY CLOSE · 11.24 TUE")
        let lines = Dictionary(uniqueKeysWithValues: slip.lines.map { ($0.k, $0.v) })
        #expect(lines["小票"] == "4 张 · £81.50")
        #expect(lines["走了"] == "3.1 km · 线下 4 站 · 线上 0 张")
        #expect(lines["去了"] == "咖啡 · 日用 · 出行")
        // 夹具：今天四张都写了备注，「写了一句」的章只有记了星巴克那一枚（FIXTURE §8-7）
        #expect(lines["写了一句的"] == "4 张 · 多盖 1 个章")
        #expect(lines["补记的"] == "0 张")
        #expect(lines["最大一张"] == "Tesco £38.20")
        #expect(lines["电力"] == "剩 £286 · 还有 6 天 · 节奏稳")
        #expect(slip.lines.map(\.k) == ["小票", "走了", "去了", "写了一句的", "补记的", "最大一张", "电力"])
        #expect(slip.totalLabel == "SEALED")
        #expect(slip.totalValue == "£81.50")
        #expect(slip.stamp == "已 封")
        // 连续收摊：11.10 起到 11.24（9 号没登记）= 15 天；本月封 = 21 + 补收 11.23 + 今天 = 23
        #expect(slip.metaL == "连续收摊 15 天 · 本月 23 封")
        #expect(slip.metaR == "明天 22:00 再来")
        #expect(slip.gain == "+1 封")
        #expect(slip.gain2 == "今天 5 章")
        #expect(slip.stops.count == 4)
        #expect(!slip.isEmptyDay)
        // 日结单号 = 到这一天为止第几个封（86 + 补收 11.23 + 今天）
        #expect(slip.headR == "No.D-0088")

        let en = try #require(DayCloseSlip.load(dayKey: "2026-11-24", context: w.ctx, lang: "en"))
        let enLines = Dictionary(uniqueKeysWithValues: en.lines.map { ($0.k, $0.v) })
        #expect(enLines["Receipts"] == "4 · £81.50")
        #expect(enLines["Walked"] == "3.1 km · 4 stops · 0 online")
        #expect(enLines["Went to"] == "Coffee · Grocery · Travel")
        #expect(enLines["Power"] == "£286 left · 6 days to go · steady")
        #expect(en.metaL == "15 days closed in a row · 23 seals this month")
        #expect(en.metaR == "See you tomorrow at 22:00")
        #expect(en.gain == "+1 seal")
        #expect(en.gain2 == "5 stamps today")
        #expect(en.leadTop == "CLOSED · DAY DONE")
        #expect(en.buttonStreet == "See the street")

        // 收过之后的街：标签「已收摊」、没有大钮、页眉回到「第 24 天」、今天那张盖「已封」
        let after = w.home()
        #expect(after.today.tag == .closed)
        #expect(after.today.button == nil)
        #expect(after.headerSub == "11.24 TUE · 第 24 天")
        #expect(after.todaySection?.stamp == "已 封")
        #expect(after.today.capR?.text == "收摊 23 / 24 天")
    }

    @Test func noSpendDaySlipSaysZero() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        // 11.09 夹具里一张小票都没有、也没收摊（FIXTURE §1「9 号没登记」）
        #expect(StreetActions.closeDay(dayKey: "2026-11-09", context: w.ctx, feedback: false) == .closed(dayKey: "2026-11-09"))
        let slip = try #require(DayCloseSlip.load(dayKey: "2026-11-09", context: w.ctx, lang: "zh-Hans"))
        #expect(slip.isEmptyDay)
        #expect(slip.lines.first?.v == "0 张 · £0")
        #expect(slip.totalValue == "£0")
        #expect(!slip.lines.contains { $0.k == "最大一张" })
        #expect(!slip.lines.contains { $0.k == "去了" })
        #expect(slip.metaR == "今晚 22:00 再来")      // 09:41 补收：下一个 22:00 是今晚
        // 夹具的章是「稿图数据」，不按小票张数分（FIXTURE §0）：11.09 一张小票都没有，章照样有几枚 —— 照库里数
        #expect(slip.gain2 == "11.09 · \(StampEngine.stampCount(dayKey: "2026-11-09", context: w.ctx)) 章")
        // 没收过的那天没有日结单
        #expect(DayCloseSlip.load(dayKey: "2026-11-23", context: w.ctx) == nil)
        // 还没到的日子收不了
        if case .failed = StreetActions.closeDay(dayKey: "2026-11-30", context: w.ctx, feedback: false) {} else {
            Issue.record("11.30 不该收得了")
        }
    }

    // MARK: - 05 第一天

    @Test func firstDayIsAQuietStreet() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        MockupScreensU1.firstDay(w.ctx)
        let m = w.home()
        #expect(m.isFirstDay)
        #expect(m.headerSub == "11.01 SUN · 第 1 天")
        #expect(m.stampCount == 0)
        #expect(m.stampBars == 0)
        #expect(m.today.big == "£0")
        #expect(m.today.placeholder)
        #expect(m.today.n == "还没有小票")
        #expect(m.today.stampsLine == "0 个章")
        #expect(m.today.tag == .notOpenYet)
        #expect(m.today.capL.text == "不用设额度，不用设任何东西")
        #expect(m.today.capR?.text == "想设以后去掌柜那儿")
        #expect(m.decorations.sky == nil)
        #expect(m.decorations.lamps.isEmpty)
        #expect(m.decorations.plaque == ["SINCE 11.01 · 第 1 天", "0 张 · 0 封", "东西 0 / 32"])
        #expect(m.shops.dropLast().allSatisfy { $0.state == .dim && $0.amount == "£0" })
        #expect(Array(m.shops.map(\.name).prefix(4)) == ["咖啡", "吃饭", "日用", "出行"])
        #expect(try w.shop(m, "房子").times == "想设再设")
        #expect(try w.shop(m, "订阅").times == "想设再设")
        #expect(try w.shop(m, "咖啡").times == "还没来过")
        #expect(m.shops.last?.times == "没有欠条")
        #expect(m.shops.last?.amount == "£0")
        #expect(m.notesAfterStreet.isEmpty)
        #expect(m.todaySection == nil)
        #expect(m.yesterdaySection == nil)
        #expect(m.keeperHint == nil)
        #expect(StreetCopy.firstDayHow(lang: "zh-Hans").items.count == 4)
    }

    // MARK: - 49 到日子了

    @Test func dueBillPinsANoteAndFlagsTheShop() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        MockupScreensU1.plan(w.ctx)
        try MockupFixture.makeBillDue(context: w.ctx)
        let m = w.home()
        let note = try #require(m.notesBeforeStreet.first)
        #expect(note.small == "FIXED · 到日子了 · 每月 24 号 · 先问我")
        #expect(note.text.text == "电费 上回 £62，这回多少？说一句「电费 62」也行；没有就跳过。")   // 账单改叫「电费」（用户 11-09：真公司名不能当设计）
        #expect(note.button == "打这张")
        #expect(note.icon == "bolt")
        #expect(note.action == .dueBill(MockupFixture.IDs.billElectricity))
        let home = try w.shop(m, "房子")
        #expect(home.flag == "到日子了")
        #expect(home.flagStyle == .orange)
        #expect(home.times == "电费 · 今天到日子")
        #expect(m.focusShopID == home.id)
        #expect(m.notesAfterStreet.isEmpty)
        #expect(m.today.capR?.text == "收摊 22 / 23 天")
    }

    // MARK: - 25 日元街

    @Test func yenStreetIsItsOwnStreet() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        MockupScreensU1.yen(w.ctx)
        let m = w.home(currency: "JPY", rate: 1.0 / 190)
        #expect(!m.isHome)
        #expect(m.currency == "JPY")
        #expect(m.headerSub == "10.07 WED · 第 5 天")
        #expect(m.streets.map(\.title) == ["£ 英镑街", "¥ 日元街 · 10.03 起"])
        #expect(m.streets.map(\.id) == ["GBP", "JPY"])
        #expect(m.today.big == "¥12,480")
        #expect(m.today.n == "6 张小票")
        #expect(m.today.tag == .open)
        #expect(m.today.capL.text == "这条街 5 天 · ¥58,900 · 23 张")
        #expect(m.today.capR?.text == "≈ £310 只是参考")
        #expect(m.power == nil)
        #expect(m.decorations.sky == nil)         // 天上那串只挂主街（25 稿图）
        #expect(m.decorations.lampStyle == .gas)  // 路灯、长椅、橱窗是你的，带着走
        #expect(m.notesAfterStreet.isEmpty)       // 10.06 那摊在 prepare 里收了
        #expect(m.decorations.plaque?.first == "¥ 日元街 · SINCE 10.03 · 5 天")
        #expect(m.decorations.plaque?.last == "英镑街照常")
        #expect(m.decorations.plaque?[1].hasPrefix("23 张 · ") == true)
        let today = try #require(m.todaySection)
        #expect(today.head == "RECEIPT · 10.07 · JPY")
        #expect(today.right == "6 张 · ¥")
        #expect(today.routeDayKey == nil)
        #expect(today.totalValue == "¥12,480")
        #expect(today.rows.first?.n == "セブン-イレブン")
        #expect(today.rows.first?.amount == "480")
        #expect(today.rows.first?.s == "日用 · 早饭 · ≈ £2.5")
        #expect(m.shops.last?.times == "没有欠条")
        #expect(m.keeperHint == "跟掌柜说一句：一兰 1180")
        // 没有汇率：不写 ≈
        let noRate = w.home(currency: "JPY")
        #expect(noRate.today.capR == nil)
        #expect(noRate.todaySection?.rows.first?.s == "日用 · 早饭")
        let en = w.home(lang: "en", currency: "JPY", rate: 1.0 / 190)
        #expect(en.streets.map(\.title) == ["£ Pound street", "¥ Yen · from 10.03"])
        #expect(en.today.capL.text == "This street: 5 days · ¥58,900 · 23 receipts")
        #expect(en.today.capR?.text == "≈ £310 for reference only")
        #expect(en.keeperHint == "Tell the Keeper: Ichiran 1180")
        // 回到主街那天（10.07）：日元街这一期有小票 ⇒ 主街也摆胶囊
        #expect(w.home().streets.count == 2)
    }

    // MARK: - 26 今天的路线

    @Test func dayRouteListsStopsWithLegs() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        try MockupFixture.seedAfterKeeperEntry(context: w.ctx, lang: "zh-Hans")
        let r = DayRouteModel.load(dayKey: "2026-11-24", context: w.ctx, lang: "zh-Hans")
        #expect(r.title == "今天的路线")
        #expect(r.back == "街区")
        #expect(r.k == "ROUTE · 11.24 TUE")
        #expect(r.tag == "线下 4 站")
        #expect(r.big == "3.1 km")
        #expect(r.side == "4 站 · 4 张小票\n线上 0 张")
        #expect(r.capL == "08:12 出门 · 14:03 最后一站")
        #expect(r.capR == "坐标只存在手机里")                    // 新稿 26（F2-7 / 8：地点名会发给联网的掌柜，只有坐标不出手机）
        #expect(r.head == "按站 · 11.24")
        #expect(r.rows.map(\.n) == ["星巴克 · Soho", "Tesco", "Oxford Circus 站", "星巴克 · Holborn"])
        #expect(r.rows.map(\.s) == ["咖啡 · 早上的拿铁 · 0 km 出发", "日用 · 牛奶和水果 · 1.2 km", "出行 · 地铁 · 0.6 km",
                                    "咖啡 · 下午和同事 · 1.3 km"])
        #expect(r.rows.map(\.amount) == ["4.60", "38.20", "6.70", "32.00"])
        #expect(r.totalValue == "£81.50")
        #expect(r.mapStops.first?.label == "08:12 星巴克 · Soho")
        #expect(r.mapStops.count == 4)
        let en = DayRouteModel.load(dayKey: "2026-11-24", context: w.ctx, lang: "en")
        #expect(en.title == "Today's route")
        #expect(en.tag == "4 STOPS")
        #expect(en.side == "4 stops · 4 receipts\n0 online")
        #expect(en.capL == "Out at 08:12 · last stop 14:03")
        #expect(en.head == "BY STOP · 11.24")
        #expect(en.rows.first?.s == "Coffee · 早上的拿铁 · start")   // 夹具按中文种：备注是中文，店名跟语言
        // 昨天（14 屏小票地图点进来的）：标题带日子；Amazon 是线上的、不上图
        let y = DayRouteModel.load(dayKey: "2026-11-23", context: w.ctx, lang: "zh-Hans")
        #expect(y.title == "11.23 的路线")
        #expect(y.side == "1 站 · 3 张小票\n线上 1 张")
    }

    // MARK: - 半夜：过了 0 点就是新的一天（F1）

    @Test func afterMidnightItIsANewDay() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        w.pin(MockupFixture.date(2026, 11, 25, 0, 30))
        let m = w.home()
        #expect(m.todayKey == "2026-11-25")              // 日历日（原来 00:00–04:00 还算 11.24）
        #expect(m.today.placeholder)                     // 新的一天还没有小票
        #expect(m.today.n == "还没有小票")
        #expect(m.today.tag == .open)                    // 不是收摊时间：「营业中」，不挂「还没收摊」
        #expect(m.today.button == nil)                   // 大钮只在 22:00–24:00
        #expect(m.yesterdaySection?.head == "RECEIPT · 11.24")
        // 昨天那一摊走「昨天忘了收摊」纸条补收
        let note = try #require(m.notesAfterStreet.first { $0.id == "yesterday-2026-11-24" })
        #expect(note.small == "11.24 · 昨天没收摊")
        #expect(note.button == "收摊 11.24")
        #expect(note.action == .closeDay("2026-11-24"))
        #expect(StreetActions.closeDay(dayKey: "2026-11-24", context: w.ctx, feedback: false) == .closed(dayKey: "2026-11-24"))
        let slip = try #require(DayCloseEngine.dayClose(dayKey: "2026-11-24", context: w.ctx))
        #expect(slip.isLate)                             // 补收（照样 +1 封）
        let shown = try #require(DayCloseSlip.load(dayKey: "2026-11-24", context: w.ctx, lang: "zh-Hans"))
        #expect(shown.metaR == "今晚 22:00 再来")
        // 补收之后纸条没了
        #expect(w.home().notesAfterStreet.contains { $0.id == "yesterday-2026-11-24" } == false)
        // 当晚 22:00：大钮回来，收的是今天（11.25）
        w.pin(MockupFixture.date(2026, 11, 25, 22, 0))
        let night = w.home()
        #expect(night.todayKey == "2026-11-25")
        #expect(night.today.button == "收摊 · 打日结单")
        #expect(night.today.tag == .notClosed)
    }

    // MARK: - 掌柜条：三天没开门

    @Test func idleKeeperHintFromTheThirdDay() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        // 11.24 有小票：不提；拨到 11.27（最后一张在 11.24 14:03 之前的 13:30）→ 第三天
        #expect(w.home().keeperHint == nil)
        w.pin(MockupFixture.date(2026, 11, 26, 10, 0))
        #expect(w.home().keeperHint == nil)
        w.pin(MockupFixture.date(2026, 11, 27, 10, 0))
        #expect(w.home().keeperHint == "三天没开门了，今天记一张？")
        #expect(w.home(lang: "en").keeperHint == "Shut for 3 days. Log one today?")
    }
}
