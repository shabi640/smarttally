//
//  LedgerScreensTests.swift
//  financeTests · v7 屏幕组 U4（账本频道：10 / 63 / 11 / 51 / 31）
//
//  两类：
//  · 纯函数（不碰库）：格子状态映射、格子取整、大额阈值、strip / 页眉文案、TrendData 的 12 期聚合 / 平均 / 柱顶写数 / 占比排序 /
//    最大余数法 / 颜色下标、月结单卡片那一句、搜索的筛选与结果条（按币种分开）。
//  · 稿图数据集（内存库 + `MockupFixture`，时钟钉在 2026-11-24 09:41、结账日 1 号、GBP）：10 / 63 / 11 / 51 / 31 屏上的数逐个对。
//  全局状态（StreetClock / StreetSettings）每条测试自己设、自己还原；套件挂 `.v7Serial`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 一份种好稿图数据的内存库 + 钉死的时钟 / 设置（用完 `tearDown` 还原）。
@MainActor
private final class LedgerWorld {
    let container: ModelContainer
    let ctx: ModelContext
    private let savedNow: () -> Date
    private let savedBillingDay: Int
    private let savedHome: String
    private let savedFirstOpen: Date?

    init(lang: String = "zh-Hans", seed: Bool = true) throws {
        container = try SharedModelContainer.makeInMemoryContainer()
        ctx = ModelContext(container)
        savedNow = StreetClock.now
        savedBillingDay = StreetSettings.billingDay
        savedHome = StreetSettings.homeCurrency
        savedFirstOpen = StreetSettings.firstOpenAt
        let pinned = MockupFixture.now
        StreetClock.now = { pinned }
        StreetSettings.billingDay = 1
        StreetSettings.homeCurrency = "GBP"
        StreetSettings.firstOpenAt = MockupFixture.firstOpenAt
        if seed { try MockupFixture.seed(into: ctx, lang: lang) }
    }

    func tearDown() {
        StreetClock.now = savedNow
        StreetSettings.billingDay = savedBillingDay
        StreetSettings.homeCurrency = savedHome
        StreetSettings.firstOpenAt = savedFirstOpen
    }
}

@Suite(.v7Serial)
@MainActor
struct LedgerScreensTests {

    private static func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        MockupFixture.date(y, m, day, h, min)
    }

    private static func input(_ day: Int, _ state: LedgerDayState, today: Bool = false, total: Double? = 10,
                              big: Bool = false, pay: Bool = false, monthStart: Bool = false, month: Int = 11) -> LedgerWall.DayInput {
        let date = d(2026, month, day, 0, 0)
        return LedgerWall.DayInput(date: date, dayKey: StreetClock.dayKey(date), state: state, isToday: today,
                                   total: total, currency: "GBP", isBig: big, isPayday: pay, isMonthStart: monthStart)
    }

    // MARK: - 格子

    @Test func cellStateMapping() {
        let sealed = LedgerWall.cell(Self.input(6, .closed, total: 1245.79, big: true))
        #expect(sealed.d == "6")
        #expect(sealed.amount == "£1,246")
        #expect(sealed.state == [.sealed, .big])

        let pay = LedgerWall.cell(Self.input(20, .closed, total: 46, pay: true))
        #expect(pay.state == [.sealed, .pay])

        let open = LedgerWall.cell(Self.input(23, .open, total: 48.5))
        #expect(open.state == [.open])
        #expect(open.amount == "£48")

        let today = LedgerWall.cell(Self.input(24, .open, today: true, total: 49.5))
        #expect(today.state == [.today])
        #expect(today.amount == "£49")

        // 今天已经收了：只给 sealed（不叠 today，见 LedgerWall 文件头）
        let closedToday = LedgerWall.cell(Self.input(24, .closed, today: true, total: 49.5))
        #expect(closedToday.state == [.sealed])

        let miss = LedgerWall.cell(Self.input(9, .missed, total: nil, big: true))
        #expect(miss.state == [.miss])
        #expect(miss.amount == "—")

        let future = LedgerWall.cell(Self.input(25, .future, total: nil, pay: true))
        #expect(future.state == [.future])
        #expect(future.amount == nil)

        // 结账日制跨进 12 月那一格
        let m1 = LedgerWall.cell(Self.input(1, .future, total: nil, monthStart: true, month: 12))
        #expect(m1.d == "12·1")
        #expect(m1.state == [.future, .m1])
    }

    @Test func daysBeforeFirstOpenStayQuiet() {
        let first = StreetClock.startOfDay(Self.d(2026, 11, 15))
        #expect(LedgerWall.adjusted(.missed, date: Self.d(2026, 11, 3, 0, 0), firstOpenDay: first) == .beforeOpen)
        #expect(LedgerWall.adjusted(.missed, date: Self.d(2026, 11, 16, 0, 0), firstOpenDay: first) == .missed)
        #expect(LedgerWall.adjusted(.open, date: Self.d(2026, 11, 3, 0, 0), firstOpenDay: first) == .open)    // 有小票的照样
        #expect(LedgerWall.adjusted(.missed, date: Self.d(2026, 11, 3, 0, 0), firstOpenDay: nil) == .missed)
        let cell = LedgerWall.cell(Self.input(3, .beforeOpen, total: nil, pay: true))
        #expect(cell.state == [.future])
        #expect(cell.amount == nil)
        let states: [(dayKey: String, state: LedgerDayState)] = [
            ("2026-11-01", .beforeOpen), ("2026-11-02", .missed), ("2026-11-03", .open), ("2026-11-04", .closed), ("2026-11-05", .open),
        ]
        #expect(LedgerWall.missedCount(states, todayKey: "2026-11-05") == 2)
    }

    @Test func cellRoundingIsHalfDown() {
        // FIXTURE §8-4：23 号 £48.50 →「£48」、24 号 £49.50 →「£49」、6 号 £1,245.79 →「£1,246」
        #expect(LedgerFormat.cell(48.5, "GBP") == "£48")
        #expect(LedgerFormat.cell(49.5, "GBP") == "£49")
        #expect(LedgerFormat.cell(1245.79, "GBP") == "£1,246")
        #expect(LedgerFormat.cell(12480, "JPY") == "¥12,480")
        #expect(LedgerFormat.whole(2097.79, "GBP") == "£2,098")
        #expect(LedgerFormat.whole(-350, "GBP") == "−£350")
        #expect(LedgerFormat.signedWhole(-350, "GBP") == "−£350")
        #expect(LedgerFormat.signedWhole(86, "GBP") == "+£86")
        #expect(LedgerFormat.plain(1228, "GBP") == "1,228.00")
        #expect(LedgerFormat.exact(41.8, "GBP") == "£41.80")
    }

    @Test func dayAmountPrefersHomeCurrency() {
        let day = Self.d(2026, 10, 7)
        let mixed = [LedgerReceipt(date: day, amount: 4.6, currency: "GBP", shop: "Coffee"),
                     LedgerReceipt(date: day, amount: 480, currency: "JPY", shop: "Food")]
        #expect(LedgerWall.dayAmount(mixed, home: "GBP").currency == "GBP")
        #expect(LedgerWall.dayAmount(mixed, home: "GBP").total == 4.6)
        let yenOnly = [LedgerReceipt(date: day, amount: 1280, currency: "jpy", shop: "Travel"),
                       LedgerReceipt(date: day, amount: 480, currency: "JPY", shop: "Food")]
        #expect(LedgerWall.dayAmount(yenOnly, home: "GBP").currency == "JPY")
        #expect(LedgerWall.dayAmount(yenOnly, home: "GBP").total == 1760)
        // 钱庄的行不算花掉 → 那天印主币种的 0
        let bankOnly = [LedgerReceipt(date: day, amount: -3200, currency: "GBP", shop: "salary", entryKind: "income")]
        #expect(LedgerWall.dayAmount(bankOnly, home: "GBP").total == 0)
        #expect(bankOnly[0].isSalary)
    }

    @Test func bigThreshold() {
        // 中位数 × 3 低于下限 100 ⇒ 100
        #expect(LedgerWall.bigThreshold(amounts: [4.6, 38.2, 6.7, 24.5, 59], currency: "GBP") == 100)
        // 中位数 × 3 高于下限
        #expect(LedgerWall.bigThreshold(amounts: [40, 50, 60, 70], currency: "GBP") == 165)
        // 无小数币种的下限 10,000；退款（负数）不进中位数
        #expect(LedgerWall.bigThreshold(amounts: [480, 1280, -35], currency: "JPY") == 10_000)
        #expect(LedgerWall.bigThreshold(amounts: [], currency: "GBP") == nil)
        let day = Self.d(2026, 11, 6)
        let rows = [LedgerReceipt(date: day, amount: 1200, shop: "Home", source: "bill"),
                    LedgerReceipt(date: day, amount: 15.99, shop: "Subs", source: "bill")]
        #expect(LedgerWall.hasBig(rows, currency: "GBP", thresholds: ["GBP": 100]))
        #expect(!LedgerWall.hasBig([rows[1]], currency: "GBP", thresholds: ["GBP": 100]))
    }

    // MARK: - 条 / 页眉

    @Test func stripCopy() {
        let planned = LedgerWall.stripParts(natural: true, dayIndex: 24, total: 2097.79, currency: "GBP",
                                            closed: 21, missed: 2, powerLeft: 318.2, biggestDay: 1245.79, lang: "zh-Hans")
        #expect(planned.map(\.text) == ["24 天 · £2,098", "收摊 21 · 漏 2", "电力剩 £318"])
        #expect(planned[0].bold == ["£2,098"])
        #expect(planned[1].bold == ["21", "2"])

        let watching = LedgerWall.stripParts(natural: true, dayIndex: 24, total: 2097.79, currency: "GBP",
                                             closed: 21, missed: 2, powerLeft: nil, biggestDay: 1245.79, lang: "zh-Hans")
        #expect(watching[2].text == "最大 £1,246")

        let en = LedgerWall.stripParts(natural: true, dayIndex: 24, total: 2097.79, currency: "GBP",
                                       closed: 21, missed: 2, powerLeft: 318.2, biggestDay: nil, lang: "en")
        #expect(en.map(\.text) == ["24 days · £2,098", "Closed 21 · missed 2", "Power left £318"])

        let period = LedgerWall.stripParts(natural: false, dayIndex: 5, total: 205, currency: "GBP",
                                           closed: 3, missed: 1, powerLeft: -62, biggestDay: nil, lang: "zh-Hans")
        #expect(period.map(\.text) == ["本期 5 天 · £205", "收摊 3 · 漏 1", "电力多出 £62"])
        #expect(LedgerWall.missedCount(closed: 21, elapsed: 23) == 2)
        #expect(LedgerWall.missedCount(closed: 5, elapsed: 3) == 0)
    }

    @Test func headerSub() {
        #expect(LedgerWall.headerSub(periodKey: "2026-11", natural: true, billingDay: 1, dayIndex: 24, closed: 21, seals: 21,
                                     lang: "zh-Hans") == "11 月 · 记到第 24 天 · 收摊 21 天 · 21 封")
        #expect(LedgerWall.headerSub(periodKey: "2026-11", natural: true, billingDay: 1, dayIndex: 24, closed: 21, seals: 22,
                                     lang: "en") == "Nov · Day 24 · closed 21 days · 22 seals")
        #expect(LedgerWall.headerSub(periodKey: "2026-11-20", natural: false, billingDay: 20, dayIndex: 5, closed: 3, seals: 3,
                                     lang: "zh-Hans") == "11.20 期 · 第 5 天 · 20 号起算 · 收摊 3 天 · 3 封")
        #expect(LedgerWall.headerSub(periodKey: "2026-11-20", natural: false, billingDay: 20, dayIndex: 5, closed: 3, seals: 3,
                                     lang: "en") == "11.20 period · Day 5 · from the 20th · closed 3 days · 3 seals")
        #expect(LedgerWall.headerSub(periodKey: "2026-10-31", natural: false, billingDay: 31, dayIndex: 1, closed: 1, seals: 1,
                                     lang: "en") == "10.31 period · Day 1 · from month end · closed 1 day · 1 seal")
    }

    // MARK: - TrendData

    @Test func trendPeriodsAndSummary() {
        let now = MockupFixture.now
        let periods = TrendData.periods(now: now, billingDay: 1)
        #expect(periods.count == 12)
        #expect(periods.first?.key == "2025-12")
        #expect(periods.last?.key == "2026-11")
        #expect(periods.last?.isCurrent == true)
        #expect(periods.filter(\.isCurrent).count == 1)
        // 相邻首尾相接
        for i in 1..<periods.count { #expect(periods[i - 1].range.upperBound == periods[i].range.lowerBound) }

        // 一期一张：值 = 51 屏 12 根柱
        let values: [Double] = [2380, 2120, 1980, 2260, 2310, 2090, 2440, 2180, 1870, 2490, 2140, 2097.79]
        let receipts = zip(periods, values).map { p, v in
            LedgerReceipt(date: p.range.lowerBound.addingTimeInterval(3600 * 30), amount: v, shop: "Food")
        } + [LedgerReceipt(date: periods[3].range.lowerBound.addingTimeInterval(7200), amount: -500, shop: "Salary",
                           entryKind: "income")]
        let (bars, summary) = TrendData.bars(receipts, periods: periods, currency: "GBP")
        #expect(bars.map { V7Test.cents($0.total) } == values.map { V7Test.cents($0) })
        #expect(summary.average.map { V7Test.cents($0) } == V7Test.cents(24260.0 / 11))
        #expect(summary.maxIndex == 9)
        #expect(summary.minIndex == 8)
        #expect(summary.firstIndex == 0)
        #expect(summary.lastIndex == 10)
        #expect(Set(bars.indices.filter { bars[$0].labeled }) == [8, 9, 10, 11])

        // 空的整期不进平均
        let sparse = [LedgerReceipt(date: periods[10].range.lowerBound.addingTimeInterval(3600 * 30), amount: 900, shop: "Food"),
                      LedgerReceipt(date: periods[9].range.lowerBound.addingTimeInterval(3600 * 30), amount: 1100, shop: "Food")]
        let s2 = TrendData.bars(sparse, periods: periods, currency: "GBP").summary
        #expect(s2.average == 1000)
        #expect(s2.firstIndex == 9)
    }

    @Test func sharePercentagesUseLargestRemainder() {
        // 51 屏 10 月：57 / 18 / 11 / 4 / 4 / 4 / 2
        #expect(TrendData.percentages([1228, 388, 226, 96, 88, 79, 35]) == [57, 18, 11, 4, 4, 4, 2])
        let noFixed = TrendData.percentages([388, 226, 96, 88, 79, 35])
        #expect(noFixed.reduce(0, +) == 100)
        #expect(noFixed == [42, 25, 10, 10, 9, 4])
        #expect(TrendData.percentages([0, 0]) == [0, 0])
        #expect(TrendData.percentages([5]) == [100])
    }

    @Test func shareColorsStayWithTheShop() {
        let shops = [
            TrendData.ShopInfo(name: "Home", systemKey: "home", displayName: "房子"),
            TrendData.ShopInfo(name: "Subs", systemKey: "sub", displayName: "订阅"),
            TrendData.ShopInfo(name: "Food", systemKey: "eat", displayName: "吃饭"),
            TrendData.ShopInfo(name: "Grocery", systemKey: "daily", displayName: "日用"),
            TrendData.ShopInfo(name: "Coffee", systemKey: "coffee", displayName: "咖啡"),
            TrendData.ShopInfo(name: "健身", systemKey: nil, displayName: "健身"),
        ]
        let day = Self.d(2026, 10, 10)
        let receipts = [
            LedgerReceipt(date: day, amount: 1200, shop: "Home", source: "bill"),
            LedgerReceipt(date: day, amount: 28, shop: "Subs", source: "bill"),
            LedgerReceipt(date: day, amount: 388, shop: "Food"),
            LedgerReceipt(date: day, amount: 226, shop: "Grocery"),
            LedgerReceipt(date: day, amount: 96, shop: "Coffee"),
            LedgerReceipt(date: day, amount: 30, shop: "健身"),
            LedgerReceipt(date: day, amount: 999, currency: "JPY", shop: "Food"),          // 别的币种不进
            LedgerReceipt(date: day, amount: -3200, shop: "salary", entryKind: "income"),  // 进账不进
        ]
        let range = Self.d(2026, 10, 1, 0, 0)..<Self.d(2026, 11, 1, 0, 0)
        let all = TrendData.shares(receipts, in: range, currency: "GBP", shops: shops, excludeFixed: false, fixedName: "房子 · 订阅")
        #expect(all.map(\.name) == ["房子 · 订阅", "吃饭", "日用", "咖啡", "健身"])
        #expect(all.map(\.colorIndex).prefix(4) == [0, 1, 2, 3])
        #expect((3...6).contains(all[4].colorIndex))
        #expect(all.first?.isFixed == true)
        #expect(all.first.map { V7Test.cents($0.total) } == 122_800)
        #expect(all.map(\.pct).reduce(0, +) == 100)

        // 不算房子订阅：吃饭排第一，颜色照旧是荧光黄（1），不变成黑
        let rest = TrendData.shares(receipts, in: range, currency: "GBP", shops: shops, excludeFixed: true, fixedName: "房子 · 订阅")
        #expect(rest.map(\.name) == ["吃饭", "日用", "咖啡", "健身"])
        #expect(rest.map(\.colorIndex).prefix(3) == [1, 2, 3])
        #expect(rest.map(\.pct).reduce(0, +) == 100)
        // 同一家自己开的店每次落在同一格灰阶
        #expect(TrendData.colorIndex(systemKey: nil, name: "健身") == TrendData.colorIndex(systemKey: nil, name: "健身"))
    }

    // MARK: - 月结单卡片 / 黑块

    @Test func statementCardNote() {
        #expect(StatementLogic.shortRemark("搬家那个月。", lang: "zh-Hans") == "搬家那个月")
        #expect(StatementLogic.shortRemark("Moving month.", lang: "en") == "Moving month")
        #expect(StatementLogic.shortRemark("10 月是记得最全的一个月，31 天都收了摊。", lang: "zh-Hans") == nil)
        #expect(StatementLogic.shortRemark(nil, lang: "zh-Hans") == nil)

        let oct = StatementLogic.cardNote(natural: true, remark: "很长的一段，不上卡片。", powerLeft: 288, isHeld: true,
                                          item: ("煤气灯", "Gas lamp", 4), currency: "GBP", lang: "zh-Hans")
        #expect(oct == "电力剩 £288 · 守住了 · 煤气灯亮满")
        let octEN = StatementLogic.cardNote(natural: true, remark: nil, powerLeft: 288, isHeld: true,
                                            item: ("煤气灯", "Gas lamp", 4), currency: "GBP", lang: "en")
        #expect(octEN == "Power £288 left · held · gas lamp lit")
        let sep = StatementLogic.cardNote(natural: true, remark: "搬家那个月。", powerLeft: -62, isHeld: false,
                                          item: ("黑板牌", "A-board", 3), currency: "GBP", lang: "zh-Hans")
        #expect(sep == "搬家那个月 · 电力多出 £62 · 黑板牌 3 / 4")
        let sepEN = StatementLogic.cardNote(natural: true, remark: "Moving month.", powerLeft: -62, isHeld: false,
                                            item: ("黑板牌", "A-board", 3), currency: "GBP", lang: "en")
        #expect(sepEN == "Moving month · £62 over power · A-board 3 / 4")
        // 结账日制（63 屏）：不印装饰
        let period = StatementLogic.cardNote(natural: false, remark: nil, powerLeft: 240, isHeld: true,
                                             item: ("煤气灯", "Gas lamp", 4), currency: "GBP", lang: "zh-Hans")
        #expect(period == "守住了 · 剩 £240")
        #expect(StatementLogic.cardSub(natural: false, days: 31, count: 88, closed: 29, isFull: false, lastDay: "11.19",
                                       lang: "zh-Hans") == "→ 11.19 · 31 天 · 88 张 · 收摊 29")
        #expect(StatementLogic.cardSub(natural: true, days: 31, count: 86, closed: 31, isFull: true, lastDay: "10.31",
                                       lang: "en") == "31 days · 86 receipts · closed 31 / 31 · FULL")
        #expect(StatementLogic.powerLeft(total: 2140, billTotal: 1228, powerAmount: 1200, currency: "GBP") == 288)
        #expect(StatementLogic.powerLeft(total: 2140, billTotal: 1228, powerAmount: nil, currency: "GBP") == nil)
        #expect(StatementLogic.compactMoney(59, "GBP") == "£59")
        #expect(StatementLogic.compactMoney(59.5, "GBP") == "£59.50")
    }

    // MARK: - 搜索

    @Test func searchSummaryKeepsCurrenciesApart() throws {
        let w = try LedgerWorld(seed: false)
        defer { w.tearDown() }
        let day = Self.d(2026, 11, 20)
        for (amount, code) in [(4.6, "GBP"), (37.2, "GBP"), (480.0, "JPY")] {
            w.ctx.insert(Transaction(amount: amount, currencyCode: code, merchant: "星巴克", date: day, category: "Coffee"))
        }
        try w.ctx.save()
        let results = SearchEngine.run(SearchModel.query(SearchFilterState(text: "星巴克"), home: "GBP"), context: w.ctx)
        let summary = SearchEngine.summary(results)
        #expect(summary.count == 3)
        let parts = SearchModel.stripParts(count: summary.count, totals: summary.totals, scope: "全部小票", lang: "zh-Hans")
        #expect(parts[0].text == "找到 3 张")
        #expect(parts[1].text == "一共 £41.80 · ¥480")
        #expect(parts[1].bold == ["£41.80", "¥480"])
        let en = SearchModel.stripParts(count: 1, totals: [CurrencyTotal(currency: "GBP", total: 4.6)], scope: "Coffee shop · Nov",
                                        lang: "en")
        #expect(en.map(\.text) == ["Found 1 receipt", "Total £4.60", "Coffee shop · Nov"])
    }

    @Test func searchFilterChips() {
        let id = UUID()
        var f = SearchFilterState()
        f = SearchModel.apply(.chip("咖啡", id: SearchModel.shopChipID(id)), to: f)
        #expect(f.shopID == id)
        f = SearchModel.apply(.chip("咖啡", id: SearchModel.shopChipID(id)), to: f)      // 再点一下 = 全部
        #expect(f.shopID == nil)
        f = SearchModel.apply(.chip("11 月", id: SearchModel.monthChipID("2026-11")), to: f)
        #expect(f.monthKey == "2026-11")
        f = SearchModel.apply(.chip("全部", id: SearchModel.monthAllID), to: f)
        #expect(f.monthKey == nil)
        f = SearchModel.apply(.chip("补记", id: SearchModel.markID(.late)), to: f)
        f = SearchModel.apply(.chip("AA", id: SearchModel.markID(.aa)), to: f)
        #expect(f.marks == [.late, .aa])
        f = SearchModel.apply(.chip("> £20", id: SearchModel.overID), to: f)
        #expect(f.overAmount)
        let q = SearchModel.query(f, home: "GBP")
        #expect(q.stickers == [.late, .aa])
        #expect(q.amountRange?.lowerBound == 20)
        #expect(SearchModel.selection(f).contains(SearchModel.shopAllID))
        #expect(SearchModel.secondRow(home: "GBP", lang: "zh-Hans").map(\.title)
                == ["标记", "补记", "AA", "线上", "退款", "税", "保", "金额", "> £20"])
        #expect(SearchModel.scopeText(SearchFilterState(monthKey: "2026-11"), shopName: "咖啡", home: "GBP", lang: "zh-Hans")
                == "咖啡铺 · 11 月")
        #expect(SearchModel.groupRight(count: 15, totals: [CurrencyTotal(currency: "GBP", total: 69)], expanded: false,
                                       lang: "zh-Hans") == "15 张 · £69.00 · 收起")
        #expect(SearchModel.subtotalLabel(hidden: 3, lang: "zh-Hans") == "SUBTOTAL · 还有 3 张")
        #expect(SearchModel.subtotalLabel(hidden: 3, lang: "en") == "SUBTOTAL · 3 more")
    }

    // MARK: - 稿图数据集：10 / 63

    @Test func fixtureLedgerHome() throws {
        let w = try LedgerWorld()
        defer { w.tearDown() }
        let m = LedgerHomeModel.load(context: w.ctx, lang: "zh-Hans")
        #expect(m.wall.count == 30)
        #expect(m.wall.map(\.amount).prefix(8) == ["£52", "£31", "£18", "£64", "£27", "£1,246", "£38", "£45"])
        #expect(m.wall[5].state == [.sealed, .big])               // 6 号：房租那天，橙边
        #expect(m.wall[8].state == [.miss])                       // 9 号：没登记
        #expect(m.wall[19].state == [.sealed, .pay])              // 20 号：发薪「+」
        #expect(m.wall[22].state == [.open])                      // 23 号：未收摊 £48
        #expect(m.wall[22].amount == "£48")
        #expect(m.wall[23].state == [.today])                     // 24 号：今天 £49
        #expect(m.wall[23].amount == "£49")
        #expect(m.wall[24].state == [.future])
        #expect(m.wall.filter { $0.state.contains(.big) }.count == 1)
        #expect(m.headerSub == "11 月 · 记到第 24 天 · 收摊 21 天 · 21 封")
        #expect(m.strip.map(\.text) == ["24 天 · £2,098", "收摊 21 · 漏 2", "最大 £1,246"])
        #expect(m.trendTitle == "近 12 个月")
        #expect(m.trendSmall == "平均 £2,205 · 占比")
        #expect(m.shoeboxSmall == "23 张 · £1,842")
        #expect(m.warrantySmall == "6 件 · 最近 2 个月")
        #expect(m.shelfTitle == "往月的月结单")
        #expect(m.shelfCount == "架上 10 张")
        #expect(m.cards.count == 10)
        let oct = try #require(m.cards.first)
        #expect(oct.month == "10 月")
        #expect(oct.sub == "31 天 · 86 张 · 收摊 31 / 31 · 满")
        #expect(oct.total == "£2,140")
        #expect(oct.note == "电力剩 £288 · 守住了 · 煤气灯亮满")
        #expect(oct.full && oct.held)
        let sep = m.cards[1]
        #expect(sep.sub == "30 天 · 79 张 · 收摊 26 / 30")
        #expect(sep.note == "搬家那个月 · 电力多出 £62 · 黑板牌 3 / 4")
        #expect(!sep.full && !sep.held)
        #expect(m.cards[2].note == "最安静的一个月 · 电力剩 £558 · 守住了 · 彩旗亮满")
        // 点 23 号：那天三张（Nando's 补记、Amazon、Zara 退款），能补收
        let day = try #require(m.day("2026-11-23"))
        #expect(day.receipts.count == 3)
        #expect(V7Test.cents(day.total) == 4850)
        #expect(day.state == .open && !day.isToday)
        // 弹层版只取一天：同一份数
        let single = try #require(LedgerHomeModel.day("2026-11-23", context: w.ctx))
        #expect(single.receipts.map(\.id) == day.receipts.map(\.id))
        #expect(single.threshold == 100)
        #expect(LedgerHomeModel.day("2026-11-25", context: w.ctx) == nil)      // 还没到
        // 那天的行：Zara 退款绿「+」、Nando's 补记标签
        let rows = day.receipts.map { LedgerDayCard.row($0, threshold: day.threshold, lang: "zh-Hans") }
        #expect(rows.contains { $0.n == "Zara" && $0.kind == .income && $0.amount == "35.00" })
        #expect(rows.contains { $0.n == "Nando's" && $0.tag == "补记" })
    }

    @Test func fixtureShelfIncludesForeignStatements() throws {
        let w = try LedgerWorld()
        defer { w.tearDown() }
        // 东京那周的日元月结单（夹具里没有，E1 生产时会按币种各打一张）
        w.ctx.insert(MonthStatement(periodKey: "2026-10", currencyCode: "JPY", periodStart: Self.d(2026, 10, 1, 0, 0),
                                    periodEnd: Self.d(2026, 11, 1, 0, 0), total: 58_900, receiptCount: 23,
                                    closedDays: 31, daysInPeriod: 31, lines: [MonthStatement.Line(shop: "Food", count: 6, total: 20_700)]))
        try w.ctx.save()
        let m = LedgerHomeModel.load(context: w.ctx, lang: "zh-Hans")
        #expect(m.cards.count == 11)
        #expect(m.shelfCount == "架上 11 张")
        #expect(m.cards[0].currency == "GBP")                    // 同一期主币种在前
        #expect(m.cards[1].currency == "JPY")
        #expect(m.cards[1].month == "10 月 · ¥")
        #expect(m.cards[1].total == "¥58,900")
        #expect(m.cards[1].note == "")                           // 外币那张没有电力、不印装饰
    }

    @Test func fixtureLedgerHomeWithPowerAndEnglish() throws {
        let w = try LedgerWorld(lang: "en")
        defer { w.tearDown() }
        try MockupFixture.seedPowerPlan(context: w.ctx)
        let zh = LedgerHomeModel.load(context: w.ctx, lang: "zh-Hans")
        #expect(zh.strip[2].text == "电力剩 £318")
        let en = LedgerHomeModel.load(context: w.ctx, lang: "en")
        #expect(en.headerSub == "Nov · Day 24 · closed 21 days · 21 seals")
        #expect(en.strip.map(\.text) == ["24 days · £2,098", "Closed 21 · missed 2", "Power left £318"])
        #expect(en.trendSmall == "avg £2,205 · shares")
        #expect(en.shoeboxSmall == "23 · £1,842")
        #expect(en.warrantySmall == "6 items · next in 2 mo")
        #expect(en.shelfCount == "10 on the shelf")
        #expect(en.cards.first?.month == "Oct")
        #expect(en.cards.first?.note == "Power £288 left · held · gas lamp lit")
        #expect(en.cards.dropFirst().first?.note == "Moving month · £62 over power · A-board 3 / 4")
    }

    @Test func fixtureBillingDay20() throws {
        let w = try LedgerWorld()
        defer { w.tearDown() }
        try MockupFixture.applyBillingDay20(context: w.ctx)
        #expect(StreetSettings.billingDay == 20)
        let m = LedgerHomeModel.load(context: w.ctx, lang: "zh-Hans")
        #expect(m.natural == false)
        #expect(m.periodKey == "2026-11-20")
        #expect(m.headerSub == "11.20 期 · 第 5 天 · 20 号起算 · 收摊 3 天 · 3 封")
        #expect(m.wall.count == 30)
        #expect(m.wall.first?.d == "20")
        #expect(m.wall[0].state == [.sealed, .pay])
        #expect(m.wall[3].state == [.open])
        #expect(m.wall[4].state == [.today])
        let dec1 = try #require(m.wall.first { $0.d == "12·1" })
        #expect(dec1.state == [.future, .m1])
        #expect(m.wall.last?.d == "19")
        // 本期 5 天 £205.00（稿图 £204 是截断格子相加，FIXTURE §8-12）；漏 1 = 23 号没收（稿图「漏 0」与 10 屏口径矛盾）
        #expect(m.strip.map(\.text) == ["本期 5 天 · £205", "收摊 3 · 漏 1", "电力剩 £995"])
        #expect(m.trendTitle == "近 12 期")
        #expect(m.shelfTitle == "往期的月结单")
        let first = try #require(m.cards.first)
        #expect(first.month == "10.20 期")
        #expect(first.sub == "→ 11.19 · 31 天 · 88 张 · 收摊 29")
        #expect(first.held && !first.full)
        #expect(first.note.hasPrefix("守住了 · 剩 £"))
    }

    // MARK: - 稿图数据集：51

    @Test func fixtureTrend() throws {
        let w = try LedgerWorld()
        defer { w.tearDown() }
        let m = TrendPageModel.load(context: w.ctx, mode: .full, excludeFixed: false, lang: "zh-Hans")
        #expect(m.title == "近 12 个月")
        #expect(m.bars.count == 12)
        #expect(m.bars.map { V7Test.cents($0.value) }
                == [238_000, 212_000, 198_000, 226_000, 231_000, 209_000, 244_000, 218_000, 187_000, 249_000, 214_000, 209_779])
        #expect(m.bars.map(\.month).first == "12 月")
        #expect(m.bars.compactMap(\.label) == ["£1,870", "£2,490", "£2,140", "£2,098"])
        #expect(m.bars.last?.on == true && m.bars.last?.part == true)
        #expect(m.big == "£2,205")
        #expect(m.side == "平均一个月\n去年 12 月到 10 月")
        #expect(m.capL == "最多 9 月 £2,490 · 最少 8 月 £1,870")
        #expect(m.capR == "11 月到今天 £2,098")
        #expect(m.filters.map(\.title) == ["占比", "10 月 · 整月", "11 月 · 到今天", "不算房子订阅"])
        #expect(m.shareTitle == "按店 · 10 月 · £2,140")
        #expect(m.shareRight == "7 家 · 按大小排")
        #expect(m.shares.map(\.name) == ["房子 · 订阅", "吃饭", "日用", "咖啡", "出行", "买买", "玩乐"])
        #expect(m.shares.map(\.pct) == [57, 18, 11, 4, 4, 4, 2])
        #expect(m.shares.map(\.colorIndex) == [0, 1, 2, 3, 4, 5, 6])

        let rest = TrendPageModel.load(context: w.ctx, mode: .full, excludeFixed: true, lang: "zh-Hans")
        #expect(rest.shares.first?.name == "吃饭")
        #expect(rest.shares.first?.colorIndex == 1)
        #expect(rest.shares.map(\.pct).reduce(0, +) == 100)
        #expect(rest.shareTitle == "按店 · 10 月 · £912")

        let en = TrendPageModel.load(context: w.ctx, mode: .current, excludeFixed: false, lang: "en")
        #expect(en.title == "Last 12 months")
        #expect(en.side == "a month on average\nDec last year to Oct")
        #expect(en.capL == "Most Sep £2,490 · least Aug £1,870")
        #expect(en.capR == "Nov to date £2,098")
        #expect(en.shareTitle == "By shop · Nov · £2,098")
    }

    // MARK: - 稿图数据集：11

    @Test func fixtureStatementOctober() throws {
        let w = try LedgerWorld()
        defer { w.tearDown() }
        let m = StatementPageModel.load(periodKey: "2026-10", currency: "GBP", context: w.ctx, lang: "zh-Hans")
        #expect(m.live == false)
        #expect(m.blockKey == "CLOSE · 10 月")
        #expect(m.sealTag == "31 封 · 满")
        #expect(m.itemTag == "煤气灯 ✓")
        #expect(m.big == "£2,140")
        #expect(m.side == "31 天 · 86 张 · 收摊 31 / 31\n进账 £3,204 · 存进金库 £300")
        #expect(m.capL == "电力 £1,200 · 剩 £288 · 守住了")
        #expect(m.capR == "比 9 月 −£350")
        #expect(m.receiptHead == "按店 · 10 月")
        #expect(m.receiptHeadR == "8 家")
        #expect(m.rows.map(\.n) == ["吃饭", "日用", "咖啡", "出行", "买买", "玩乐", "房子 · 订阅"])
        #expect(m.rows.map(\.tm) == ["28 张", "12 张", "19 张", "16 张", "4 张", "3 张", "2 张"])
        #expect(m.rows.map(\.amount) == ["388.00", "226.00", "96.00", "88.00", "79.00", "35.00", "1,228.00"])
        let food = try #require(m.rows.first?.s)
        #expect(food.hasPrefix("最常去 "))
        #expect(food.hasSuffix("比 9 月 −£120"))
        #expect(m.rows[2].s == "星巴克 15 张 · 额度 £120 剩 £24")
        #expect(m.rows[4].s == "最大一张 Amazon £59 · 10.14")
        #expect(m.rows[6].s == "固定 · 自动打的小票 · 不算电力")
        #expect(m.rows[1].s == nil)
        #expect(m.total == "£2,140")
        #expect(m.stamp == "已 结")
        #expect(m.stamp2 == "守 住")
        #expect(m.keeper.hasPrefix("10 月是记得最全的一个月"))
        #expect(m.previous?.key == "2026-09")
        #expect(m.previous?.label == "9 月")
        #expect(m.rowShops[m.rows[6].id] == "Home")
    }

    @Test func fixtureStatementLiveAndEnglish() throws {
        let w = try LedgerWorld(lang: "en")
        defer { w.tearDown() }
        let oct = StatementPageModel.load(periodKey: "2026-10", currency: "GBP", context: w.ctx, lang: "en")
        #expect(oct.blockKey == "CLOSE · OCT")
        #expect(oct.sealTag == "31 seals · FULL")
        #expect(oct.capL == "Power £1,200 · £288 left · held")
        #expect(oct.capR == "−£350 vs Sep")
        #expect(oct.side == "31 days · 86 receipts · closed 31 / 31\nIncome £3,204 · to vault £300")
        #expect(oct.rows.first?.tm == "×28")
        #expect(oct.rows[2].s == "Starbucks ×15 · limit £120, £24 left")
        #expect(oct.rows[4].s == "Biggest: Amazon £59 · 10.14")
        #expect(oct.rows.last?.n == "Home · Subs")
        #expect(oct.stamp == "CLOSED")
        // 本期进行中：preview，不盖「已结」，模板一句
        let live = StatementPageModel.load(periodKey: "2026-11", currency: "GBP", context: w.ctx, lang: "zh-Hans")
        #expect(live.live)
        #expect(live.stamp == nil && live.stamp2 == nil)
        #expect(live.blockKey == "到今天 · 11 月")
        #expect(live.big == "£2,098")
        #expect(live.previous?.key == "2026-10")
        #expect(live.keeper.contains("到今天一共 £2,098"))
    }

    // MARK: - 稿图数据集：31

    @Test func fixtureSearchStarbucks() throws {
        let w = try LedgerWorld()
        defer { w.tearDown() }
        try MockupFixture.seedAfterKeeperEntry(context: w.ctx, lang: "zh-Hans")
        let shops = try w.ctx.fetch(FetchDescriptor<TransactionCategory>())
        let coffee = try #require(shops.first { $0.systemKey == "coffee" })
        var f = SearchFilterState(text: "星巴克")
        f.shopID = coffee.id
        f.monthKey = "2026-11"
        let results = SearchEngine.run(SearchModel.query(f, home: "GBP"), context: w.ctx)
        #expect(results.count == 7)                                          // 31 屏「找到 7 张」
        #expect(results.first?.id == MockupFixture.IDs.afterStarbucks)       // 第一行 11.24 £32
        #expect(SearchEngine.byMonth(results).count == 1)
        let first = SearchModel.row(results[0], lang: "zh-Hans")
        #expect(first.tm == "11.24")
        #expect(first.n == "星巴克")
        #expect(first.s == "咖啡 · 下午和同事")
        #expect(first.amount == "32.00")
        // 店那两家：咖啡（搜到的）+ 吃饭（本月花得最多的非固定店）
        var hitsQ = SearchEngine.Query()
        hitsQ.text = "星巴克"
        let hits = SearchEngine.run(hitsQ, context: w.ctx).map(LedgerReceipt.init)
        let month = LedgerData.receipts(from: Self.d(2026, 11, 1, 0, 0), to: Self.d(2026, 12, 1, 0, 0), context: w.ctx)
        let chips = SearchModel.shopChoices(hits: hits, monthReceipts: month, shops: shops, selected: coffee.id, home: "GBP")
        #expect(chips.map(\.systemKey) == ["coffee", "eat"])
        #expect(SearchModel.groupHead(monthKey: "2026-11", text: "星巴克", lang: "zh-Hans") == "11 月 · 星巴克")
    }

    // MARK: - AI 接口批 B2：带筛选打开 · 只读芯片

    /// 「看全部 N 张」带来的五维各一颗只读芯片（生效的都画成选中），点一下 = 去掉那个条件；结果条第三段不重复它们。
    @Test func searchReadOnlyChipsPrintAndRemoveTheExtraFilters() {
        let now = MockupFixture.now
        var f = SearchFilterState()
        #expect(SearchModel.extraRow(f, home: "GBP", lang: "zh-Hans", now: now).isEmpty)
        f.dateFrom = "2026-11-01"; f.dateTo = "2026-11-30"
        f.amountMin = 20
        f.currency = "GBP"
        f.kinds = [.refund, .spend]
        f.merchant = "Tesco"
        let zh = SearchModel.extraRow(f, home: "GBP", lang: "zh-Hans", now: now)
        #expect(zh.map(\.title) == ["条件", "11.1 – 11.30", "≥ £20", "GBP", "消费 · 退款", "商户「Tesco」"])
        let en = SearchModel.extraRow(f, home: "GBP", lang: "en", now: now)
        #expect(en.map(\.title) == ["Filter", "1 Nov – 30 Nov", "≥ £20", "GBP", "Spending · Refund", "Merchant \"Tesco\""])
        let selected = SearchModel.selection(f)
        for item in zh.dropFirst() { #expect(selected.contains(item.id), "\(item.title)") }
        #expect(SearchModel.scopeText(f, shopName: nil, home: "GBP", lang: "zh-Hans", now: now) == "按条件筛")
        #expect(SearchModel.scopeText(f, shopName: "咖啡", home: "GBP", lang: "zh-Hans", now: now) == "咖啡铺")
        #expect(SearchModel.scopeText(SearchFilterState(), shopName: nil, home: "GBP", lang: "en", now: now) == "All receipts")
        // 一颗一颗点掉
        var g = f
        for item in zh.dropFirst() { g = SearchModel.apply(item, to: g) }
        #expect(g == SearchFilterState())
        // 别的年份带年；只给一头
        #expect(SearchModel.dateText(from: "2025-12-30", to: nil, lang: "zh-Hans", now: now) == "2025.12.30 起")
        #expect(SearchModel.dateText(from: nil, to: "2026-11-20", lang: "en", now: now) == "To 20 Nov")
        #expect(SearchModel.amountText(min: nil, max: 9.5, currency: "GBP") == "≤ £9.50")
        #expect(SearchModel.amountText(min: 5, max: 20, currency: "GBP") == "£5 – £20")
    }

    /// 五维换成引擎查询：日期两头都含、金额与「> £20」取交、交是空的不崩。
    @Test func searchQueryCarriesTheExtraDimensions() throws {
        var f = SearchFilterState()
        f.dateFrom = "2026-11-08"; f.dateTo = "2026-11-08"
        f.currency = " usd "
        f.kinds = [.income]
        f.merchant = " Tesco "
        f.amountMin = 5
        let q = SearchModel.query(f, home: "GBP")
        let start = try #require(StreetClock.date(fromDayKey: "2026-11-08")), next = try #require(StreetClock.date(fromDayKey: "2026-11-09"))
        #expect(q.dateRange == start..<next)
        #expect(q.currency == "USD" && q.kinds == [.income] && q.merchant == "Tesco")
        #expect(q.amountRange == 5...Double.greatestFiniteMagnitude)
        f.overAmount = true                                        // > £20 与 ≥ 5 取交 = ≥ 20
        #expect(SearchModel.query(f, home: "GBP").amountRange?.lowerBound == 20)
        f.amountMax = 10                                           // ≥ 20 且 ≤ 10：空，不崩
        let empty = try #require(SearchModel.query(f, home: "GBP").amountRange)
        #expect(empty.contains(0) == false && empty.contains(15) == false)
        #expect(SearchModel.dateRange(from: nil, to: nil) == nil)
        #expect(SearchModel.dateRange(from: "2026-02-30", to: nil) == nil)
    }

    /// 稿图自检屏 31-search-filter：带筛选打开后结果条的张数 = 接口的 `count`（同一份判定）。
    @Test func searchOpenedWithAFilterCountsTheSameAsTheInterface() async throws {
        let w = try LedgerWorld()
        defer { w.tearDown() }
        let services = AssistantServices(handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        let ctx = AssistantToolContext(modelContext: w.ctx, now: MockupFixture.now, lang: "zh-Hans", services: services)
        guard case .success(let filter) = AssistantFilter.parse(MockupScreensAIB2.filterInput, ctx: ctx) else {
            Issue.record("自检屏的入参解析不了"); return
        }
        let state = filter.searchFilterState(now: ctx.now)
        let page = SearchEngine.summary(SearchEngine.run(SearchModel.query(state, home: StreetSettings.homeCurrency), context: w.ctx))
        let found = await AssistantToolFindReceipts().call(MockupScreensAIB2.filterInput, ctx)
        guard case .ok(let value) = found else { Issue.record("find_receipts 出错了"); return }
        #expect(value["count"]?.intValue == page.count)
        #expect(page.count > 0)
        #expect(SearchModel.extraRow(state, home: "GBP", lang: "zh-Hans", now: MockupFixture.now).count == 5)   // 前缀 + 四颗
    }
}
