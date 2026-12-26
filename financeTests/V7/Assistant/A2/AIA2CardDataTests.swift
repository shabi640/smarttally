//
//  AIA2CardDataTests.swift
//  financeTests · v7 AI 接口批 · 单元 A2：月结单卡 / 趋势卡 / 某一天的卡的数（`KeeperCardDataBuilder`）
//
//  对夹具库（`MockupFixture`，结账日 1 号、GBP）逐个对：卡上的数 = 那一页上的数（11 月结单页 `StatementPageModel`、
//  51 趋势页 `TrendPageModel`、10 账本那一格 `LedgerHomeModel.day`）；调用前后库没变。
//  时间显式传 `MockupFixture.now`；结账日 / 主币种 / 开街日是全局设置，每条自己设、自己还原（同 LedgerScreensTests）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 一份种好稿图数据的内存库 + 结账日 1 号、主币种 GBP（用完 `tearDown` 还原）。
@MainActor
final class AIA2World {
    let container: ModelContainer
    let ctx: ModelContext
    let now = MockupFixture.now
    private let savedNow: () -> Date
    private let savedBillingDay: Int
    private let savedHome: String
    private let savedFirstOpen: Date?
    private let savedLastKey: String?

    /// `pinClock`：只有读 `StreetClock.now()` 的东西（电力条、街区首页）才要钉；其余一律显式传 `now`。
    init(lang: String = "zh-Hans", pinClock: Bool = false) throws {
        container = try SharedModelContainer.makeInMemoryContainer()
        ctx = ModelContext(container)
        savedNow = StreetClock.now
        savedBillingDay = StreetSettings.billingDay
        savedHome = StreetSettings.homeCurrency
        savedFirstOpen = StreetSettings.firstOpenAt
        savedLastKey = StreetSettings.lastStatementPeriodKey
        if pinClock {
            let pinned = MockupFixture.now
            StreetClock.now = { pinned }
        }
        StreetSettings.billingDay = 1
        StreetSettings.homeCurrency = "GBP"
        StreetSettings.firstOpenAt = MockupFixture.firstOpenAt
        try MockupFixture.seed(into: ctx, lang: lang)
    }

    func tearDown() {
        StreetClock.now = savedNow
        StreetSettings.billingDay = savedBillingDay
        StreetSettings.homeCurrency = savedHome
        StreetSettings.firstOpenAt = savedFirstOpen
        StreetSettings.lastStatementPeriodKey = savedLastKey
    }

    /// 库里每一类东西的行数（「调用前后库没变」用）。
    func census() throws -> [String: Int] {
        [
            "Transaction": try ctx.fetchCount(FetchDescriptor<Transaction>()),
            "MonthStatement": try ctx.fetchCount(FetchDescriptor<MonthStatement>()),
            "Award": try ctx.fetchCount(FetchDescriptor<Award>()),
            "ChangeRecord": try ctx.fetchCount(FetchDescriptor<ChangeRecord>()),
            "DayClose": try ctx.fetchCount(FetchDescriptor<DayClose>()),
            "PowerPlan": try ctx.fetchCount(FetchDescriptor<PowerPlan>()),
        ]
    }
}

@Suite(.v7Serial) @MainActor
struct AIA2CardDataTests {

    // MARK: - 月结单

    @Test func lastPeriodStatementIsTheOctoberStatementPage() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        let d = try #require(KeeperCardDataBuilder.statement(period: "last_period", currency: nil, context: w.ctx, now: w.now, lang: "zh-Hans"))
        let page = StatementPageModel.load(periodKey: "2026-10", currency: "GBP", context: w.ctx, now: w.now, billingDay: 1, lang: "zh-Hans")
        #expect(d.periodKey == "2026-10")
        #expect(d.from == "2026-10-01" && d.to == "2026-10-31")
        #expect(d.isFinal && !page.live)
        #expect(d.currency == "GBP")
        #expect(STMoney.whole(d.total, d.currency) == page.total)                 // £2,140
        #expect(V7Test.cents(d.total) == 214_000)
        #expect(d.count == 86)
        #expect(d.closedDays == 31 && d.days == 31)
        #expect(d.flags == [.full, .held])
        let left = try #require(d.powerLeft)
        #expect(V7Test.cents(left) == 28_800)                                     // 页面「电力 £1,200 · 剩 £288 · 守住了」
        #expect(page.capL == "电力 £1,200 · 剩 £288 · 守住了")
        let vs = try #require(d.vsPrevious)
        #expect(V7Test.cents(vs) == -35_000)
        #expect(page.capR == "比 9 月 −£350")
        #expect(KeeperCardDataBuilder.previousLabel(of: d, context: w.ctx, lang: "zh-Hans") == "9 月")
        // 3 行：钱最多的三行，与页面同名那一行同一个数
        #expect(d.lines.map(\.name) == ["房子 · 订阅", "吃饭", "日用"])
        #expect(d.lines.map(\.count) == [2, 28, 12])
        #expect(d.lines.map { V7Test.cents($0.total) } == [122_800, 38_800, 22_600])
        for line in d.lines {
            let row = try #require(page.rows.first { $0.n == line.name })
            #expect(row.amount == STMoney.bare(line.total, "GBP"))
            #expect(row.tm == StatementLogic.countText(line.count, lang: "zh-Hans"))
        }
        #expect(d.shopCount == page.rows.count)                                    // 7（房子 · 订阅并一行）
        #expect(d.lines[0].sub == "固定 · 不算电力")
        let food = try #require(d.lines[1].sub)
        #expect(food.hasPrefix("最常去 "))
        let pageFood = try #require(page.rows.first?.s)
        #expect(pageFood.hasPrefix(food))                                           // 页面那一句的前半
        #expect(d.lines[2].sub == nil)
    }

    @Test func thisPeriodIsTheLivePreviewWithoutAComparison() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        let live = try #require(KeeperCardDataBuilder.statement(period: nil, currency: nil, context: w.ctx, now: w.now, lang: "zh-Hans"))
        let same = try #require(KeeperCardDataBuilder.statement(period: "this_period", currency: "gbp", context: w.ctx, now: w.now, lang: "zh-Hans"))
        let page = StatementPageModel.load(periodKey: "2026-11", currency: "GBP", context: w.ctx, now: w.now, billingDay: 1, lang: "zh-Hans")
        #expect(live == same)
        #expect(live.periodKey == "2026-11")
        #expect(!live.isFinal && page.live)
        #expect(STMoney.whole(live.total, "GBP") == page.big)                       // £2,098
        #expect(live.vsPrevious == nil)                                             // 整期对整期：进行中的一期不比
        #expect(live.lines.count == 3)
    }

    @Test func periodKeysOtherCurrenciesAndMisses() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        let sep = try #require(KeeperCardDataBuilder.statement(period: "2026-09", currency: nil, context: w.ctx, now: w.now, lang: "en"))
        #expect(V7Test.cents(sep.total) == 249_000)
        #expect(sep.isFinal)
        #expect(sep.lines.first?.name == "Home · Subs")
        // 日元：10 月东京那周（夹具没打日元月结单 ⇒ 现算），不盖主币种的章
        let yen = try #require(KeeperCardDataBuilder.statement(period: "2026-10", currency: "JPY", context: w.ctx, now: w.now, lang: "zh-Hans"))
        #expect(!yen.isFinal)
        #expect(yen.count == 23)
        #expect(Int(yen.total.rounded()) == 58_900)
        #expect(yen.flags.isEmpty && yen.powerLeft == nil)
        // 没有小票 / 认不出的期
        #expect(KeeperCardDataBuilder.statement(period: "2026-11", currency: "JPY", context: w.ctx, now: w.now, lang: "zh-Hans") == nil)
        #expect(KeeperCardDataBuilder.statement(period: "last_week", currency: nil, context: w.ctx, now: w.now, lang: "zh-Hans") == nil)
        #expect(KeeperCardDataBuilder.statement(period: "2026-13", currency: nil, context: w.ctx, now: w.now, lang: "zh-Hans") == nil)
        #expect(KeeperCardDataBuilder.statementKey("last_period", now: w.now, billingDay: 20) == "2026-10-20")
    }

    // MARK: - 趋势

    @Test func trendBarsAreTheTrendPageBars() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        let d = try #require(KeeperCardDataBuilder.trend(currency: nil, share: .current, excludeFixed: false, context: w.ctx, now: w.now, lang: "zh-Hans"))
        let page = TrendPageModel.load(context: w.ctx, mode: .current, excludeFixed: false, now: w.now, billingDay: 1, home: "GBP", lang: "zh-Hans")
        #expect(d.currency == "GBP")
        #expect(d.points.count == 12)
        #expect(d.points.first?.key == "2025-12" && d.points.last?.key == "2026-11")
        #expect(d.points.map { V7Test.cents(max(0, $0.total)) } == page.bars.map { V7Test.cents($0.value) })
        #expect(d.points.map(\.isCurrent) == Array(repeating: false, count: 11) + [true])
        // 本期到今天：前 3 家 = 51 屏「11 月 · 到今天」的前 3 份（钱数，不给百分比）
        #expect(d.top.map(\.name) == page.shares.prefix(3).map(\.name))
        #expect(d.top.map { V7Test.cents($0.total) } == page.shares.prefix(3).map { V7Test.cents($0.total) })
        #expect(d.share == .current && !d.excludeFixed)
    }

    @Test func trendFullShareSumsTheTwelvePeriods() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        let d = try #require(KeeperCardDataBuilder.trend(currency: nil, share: .full, excludeFixed: false, context: w.ctx, now: w.now, lang: "zh-Hans"))
        #expect(d.top.count == 3)
        #expect(d.top.first?.name == "房子 · 订阅")
        // 独立再数一遍：12 期里房子 + 订阅两家算进花掉的小票
        let first = try #require(StreetClock.date(fromDayKey: "2025-12-01"))
        let end = try #require(StreetClock.date(fromDayKey: "2026-12-01"))
        let fixed = PeriodEngine.spendingReceipts(from: first, to: end, currency: "GBP", context: w.ctx)
            .filter { $0.category == "Home" || $0.category == "Subs" }
        #expect(V7Test.cents(d.top[0].total) == V7Test.cents(fixed.map(\.amount)))
        let rest = try #require(KeeperCardDataBuilder.trend(currency: nil, share: .full, excludeFixed: true, context: w.ctx, now: w.now, lang: "zh-Hans"))
        #expect(!rest.top.contains { $0.name == "房子 · 订阅" })
        #expect(rest.excludeFixed)
        // 别的币种：有日元的那一期就有卡；一张都没有的币种 ⇒ nil
        #expect(KeeperCardDataBuilder.trend(currency: "JPY", share: .full, excludeFixed: false, context: w.ctx, now: w.now, lang: "zh-Hans") != nil)
        #expect(KeeperCardDataBuilder.trend(currency: "EUR", share: .full, excludeFixed: false, context: w.ctx, now: w.now, lang: "zh-Hans") == nil)
    }

    // MARK: - 某一天

    @Test func dayIsTheLedgerCell() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        for key in ["2026-11-23", "2026-11-08", "2026-11-06", "2026-11-24"] {
            let d = try #require(KeeperCardDataBuilder.day(dayKey: key, context: w.ctx, now: w.now, lang: "zh-Hans"))
            let cell = try #require(LedgerHomeModel.day(key, context: w.ctx, now: w.now, billingDay: 1, home: "GBP"))
            #expect(d.count == cell.receipts.count, "\(key)")
            #expect(d.receiptIDs == cell.receipts.map(\.id), "\(key)")             // 同一组、同一个顺序（时间升序）
            #expect(V7Test.cents(d.totals.first?.total ?? 0) == V7Test.cents(cell.total), "\(key)")
            #expect(d.stamps == StampEngine.stampCount(dayKey: key, context: w.ctx), "\(key)")
        }
        let open = try #require(KeeperCardDataBuilder.day(dayKey: "2026-11-23", context: w.ctx, now: w.now, lang: "zh-Hans"))
        #expect(open.status == .unclosed)
        #expect(V7Test.cents(open.totals[0].total) == 4_850)
        let closed = try #require(KeeperCardDataBuilder.day(dayKey: "2026-11-08", context: w.ctx, now: w.now, lang: "zh-Hans"))
        #expect(closed.status == .closed && !closed.lateClose)
        #expect(closed.count == 2 && V7Test.cents(closed.totals[0].total) == 4_500)
        #expect(closed.shops == ["吃饭", "出行"])
        #expect(closed.routeStops == nil && closed.routeKm == nil && closed.routeOnline == nil)   // 没有位置就是 nil，不编
        let today = try #require(KeeperCardDataBuilder.day(dayKey: "2026-11-24", context: w.ctx, now: w.now, lang: "zh-Hans"))
        let route = RouteEngine.summary(dayKey: "2026-11-24", context: w.ctx)
        #expect(today.routeStops == route.stops.count && route.stops.count > 0)
        #expect(today.routeOnline == route.onlineCount)
        #expect(today.routeKm.map { ($0 * 10).rounded() } == (route.distanceKm * 10).rounded())
    }

    @Test func dayStatusesEmptyDaysAndBadKeys() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        let missed = try #require(KeeperCardDataBuilder.day(dayKey: "2026-11-09", context: w.ctx, now: w.now, lang: "zh-Hans"))
        #expect(missed.status == .unlogged)
        #expect(missed.count == 0 && missed.totals.isEmpty && missed.receiptIDs.isEmpty && missed.shops.isEmpty)
        let future = try #require(KeeperCardDataBuilder.day(dayKey: "2026-11-30", context: w.ctx, now: w.now, lang: "zh-Hans"))
        #expect(future.status == .future && future.count == 0)
        #expect(KeeperCardDataBuilder.day(dayKey: "2026-02-30", context: w.ctx, now: w.now, lang: "zh-Hans") == nil)
        #expect(KeeperCardDataBuilder.day(dayKey: "today", context: w.ctx, now: w.now, lang: "zh-Hans") == nil)
    }

    @Test func dayListCapsAtTwentyAndKeepsEveryCurrency() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        let day = MockupFixture.date(2026, 11, 9, 8, 0)
        for i in 0..<22 {
            w.ctx.insert(Transaction(amount: 1, currencyCode: "GBP", merchant: "Pret", date: day.addingTimeInterval(Double(i) * 60),
                                     category: "Coffee", createdAt: day))
        }
        w.ctx.insert(Transaction(amount: 1180, currencyCode: "JPY", merchant: "Ichiran", date: day.addingTimeInterval(3_600),
                                 category: "Food", createdAt: day))
        try w.ctx.save()
        let d = try #require(KeeperCardDataBuilder.day(dayKey: "2026-11-09", context: w.ctx, now: w.now, lang: "zh-Hans"))
        #expect(d.count == 23)
        #expect(d.receiptIDs.count == AssistantLimits.readMaxRows)
        #expect(d.totals.map(\.cur) == ["GBP", "JPY"])                              // 主币种在前，⛔ 不相加
        #expect(V7Test.cents(d.totals[0].total) == 2_200)
        #expect(Int(d.totals[1].total) == 1_180)
    }

    @Test func openDayStaysInTheLedgerOnlyInsideThisPeriod() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        #expect(KeeperCardDataBuilder.openDayTarget(dayKey: "2026-11-08", now: w.now) == .ledgerDay(dayKey: "2026-11-08"))
        var filter = SearchFilterState()
        filter.dateFrom = "2026-10-08"
        filter.dateTo = "2026-10-08"
        // FX-D（R2-M5）：搜索页只看算进花掉的三档，张数才等于卡上的张数（原来只带日期）
        filter.kinds = [.spend, .refund, .bill]
        #expect(KeeperCardDataBuilder.openDayTarget(dayKey: "2026-10-08", now: w.now) == .route(.search(filter), channel: .ledger))
    }

    // MARK: - 只读

    @Test func buildersNeverWriteTheStore() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        try w.ctx.save()
        let before = try w.census()
        let lastKey = StreetSettings.lastStatementPeriodKey
        for period in [nil, "last_period", "2026-09", "2026-08", "2026-01"] as [String?] {
            _ = KeeperCardDataBuilder.statement(period: period, currency: nil, context: w.ctx, now: w.now, lang: "zh-Hans")
        }
        _ = KeeperCardDataBuilder.statement(period: "2026-10", currency: "JPY", context: w.ctx, now: w.now, lang: "zh-Hans")
        for share in [TrendShareMode.full, .current] {
            _ = KeeperCardDataBuilder.trend(currency: nil, share: share, excludeFixed: true, context: w.ctx, now: w.now, lang: "en")
        }
        for key in ["2026-11-24", "2026-11-23", "2026-11-09", "2026-11-30", "2026-10-31"] {
            _ = KeeperCardDataBuilder.day(dayKey: key, context: w.ctx, now: w.now, lang: "zh-Hans")
        }
        let hasChanges = w.ctx.hasChanges
        #expect(hasChanges == false)
        #expect(try w.census() == before)
        #expect(StreetSettings.lastStatementPeriodKey == lastKey)                  // 没有顺手把月结单打出来
    }
}
