//
//  StreetEngineTests.swift
//  financeTests · v7 引擎 E2 —— 街的组成
//
//  数字来源：FIXTURE.md §1（01 屏：今天 3 张 £49.50 · 3 章；本月 £2,097.79 / 比上月同期 +£86；SINCE 08.01 · 116 天；
//  咖啡 £41.80 · 9 次、日用 £226 · 8 次、出行 £88 · 15 次、吃饭 £388 · 12 次、买买 £138 · 3 次、玩乐 £0；
//  钱庄 £2,150 · 进账 £3,404.20 · 欠我 £286）、§1「记了星巴克 32 之后」（4 张 £81.50 · 5 章、£2,129.79 / +£118）、
//  §3（街上的顺序 咖啡 · 日用 · 出行 · 吃饭 · 买买 · 玩乐 · 健身 · 房子 · 订阅 · 其他；宠物 9 月关了）、
//  §5（别人欠我 4 张、我欠别人 1 张 £300）、§6（日元街 10.03 起 5 天 · ¥58,900 · 23 张）。
//  跑法：`bash scripts/v7/test.sh financeTests/StreetEngineTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.serialized, .v7Serial)
@MainActor
struct StreetEngineTests {

    // MARK: - 币种

    @Test func currenciesHomeFirstThenByFirstReceipt() throws {
        let w = try E2World()
        defer { w.tearDown() }
        #expect(StreetEngine.currencies(context: w.ctx) == ["GBP", "JPY"])
        try w.receipt(12, shop: "Food", at: e2Date(2026, 11, 20), currency: "EUR")
        #expect(StreetEngine.currencies(context: w.ctx) == ["GBP", "JPY", "EUR"])
        // 只有钱庄的行（这里是一张美元欠条）不开一条街。
        try w.receipt(40, shop: DefaultShops.bankCategoryName, at: e2Date(2026, 11, 21), currency: "USD",
                      kind: .loanOut)
        #expect(StreetEngine.currencies(context: w.ctx) == ["GBP", "JPY", "EUR"])
    }

    @Test func singleStreetWhenOnlyHomeCurrency() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        #expect(StreetEngine.currencies(context: w.ctx) == ["GBP"])
        try w.receipt(4.6, shop: "Coffee", at: e2Date(2026, 11, 24, 8, 0))
        #expect(StreetEngine.currencies(context: w.ctx) == ["GBP"])
    }

    // MARK: - 01 屏的街

    @Test func fixtureStreetMatchesScreen01() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let tiles = StreetEngine.shops(currency: "GBP", context: w.ctx)
        #expect(tiles.map(\.category.name) ==
                ["Coffee", "Grocery", "Travel", "Food", "Shopping", "Fun", "健身", "Home", "Subs", "Other"])
        #expect(!tiles.contains { $0.category.name == "宠物" })      // 关掉的店不出现

        func check(_ name: String, cents: Int, visits: Int, state: StreetEngine.ShopTile.State) throws {
            let t = try #require(tiles.first { $0.category.name == name })
            #expect(e2Cents(t.monthTotal) == cents)
            #expect(t.visits == visits)
            #expect(t.state == state)
        }
        try check("Coffee", cents: 4180, visits: 9, state: .lit)
        try check("Grocery", cents: 22600, visits: 8, state: .lit)
        try check("Travel", cents: 8800, visits: 15, state: .lit)
        try check("Food", cents: 38800, visits: 12, state: .normal)
        try check("Shopping", cents: 13800, visits: 3, state: .normal)
        try check("Fun", cents: 0, visits: 0, state: .dim)
        try check("健身", cents: 0, visits: 0, state: .dim)
        try check("Home", cents: 120000, visits: 1, state: .normal)
        try check("Subs", cents: 1599, visits: 1, state: .normal)

        // 额度（看看派也在：额度和电力是两层）
        let coffee = try #require(tiles.first { $0.category.name == "Coffee" })
        #expect(coffee.limit == 120)
        #expect(coffee.left.map(e2Cents) == 7820)
        #expect(coffee.limitState == .normal)
        let buy = try #require(tiles.first { $0.category.name == "Shopping" })
        #expect(buy.left.map(e2Cents) == 1200)
        #expect(buy.limitState == .low)
        let food = try #require(tiles.first { $0.category.name == "Food" })
        #expect(food.left == nil)
        #expect(food.limitState == nil)

        // 固定
        let home = try #require(tiles.first { $0.category.name == "Home" })
        #expect(home.isFixed)
        #expect(home.dueBillCount == 0)
        #expect(home.flag == L("固定", "FIXED"))
        #expect(try #require(tiles.first { $0.category.name == "Subs" }).isFixed)
        #expect(!coffee.isFixed)
        #expect(coffee.flag == nil)
        #expect(coffee.todayCount == 1)
        #expect(coffee.id == coffee.category.shopID)
    }

    @Test func todayBlock() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let t = StreetEngine.today(currency: "GBP", context: w.ctx)
        #expect(e2Cents(t.total) == 4950)
        #expect(t.count == 3)
        #expect(t.stamps == 3)
        #expect(StreetEngine.todayReceipts(currency: "GBP", context: w.ctx).map(\.merchant) == ["星巴克", "Tesco", "TfL"])

        try MockupFixture.seedAfterKeeperEntry(context: w.ctx, lang: "zh-Hans")
        let after = StreetEngine.today(currency: "GBP", context: w.ctx)
        #expect(e2Cents(after.total) == 8150)
        #expect(after.count == 4)
        #expect(after.stamps == 5)
        #expect(StreetEngine.today(currency: "JPY", context: w.ctx).count == 0)
        #expect(StreetEngine.today(currency: "JPY", context: w.ctx).stamps == 0)
    }

    @Test func bankRowsStayOutOfTheTodayBlock() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try w.receipt(-200, shop: IncomeSource.transfer.rawValue, at: e2Date(2026, 11, 24, 9, 0), kind: .income)
        try w.receipt(50, shop: DefaultShops.bankCategoryName, at: e2Date(2026, 11, 24, 9, 5), kind: .savingsDeposit)
        let t = StreetEngine.today(currency: "GBP", context: w.ctx)
        #expect(t.count == 3)
        #expect(e2Cents(t.total) == 4950)
    }

    @Test func monthAndSamePeriodDelta() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let m = StreetEngine.month(currency: "GBP", context: w.ctx)
        #expect(e2Cents(m.total) == 209779)                         // £2,097.79 → 屏上 £2,098
        #expect(m.deltaVsLastSamePeriod.map(e2Cents) == 8600)       // +£86
        try MockupFixture.seedAfterKeeperEntry(context: w.ctx, lang: "zh-Hans")
        let after = StreetEngine.month(currency: "GBP", context: w.ctx)
        #expect(e2Cents(after.total) == 212979)
        #expect(after.deltaVsLastSamePeriod.map(e2Cents) == 11800)  // +£118
    }

    @Test func noDeltaWithoutLastPeriod() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        try w.receipt(10, shop: "Food", at: e2Date(2026, 11, 3))
        let m = StreetEngine.month(currency: "GBP", context: w.ctx)
        #expect(e2Cents(m.total) == 1000)
        #expect(m.deltaVsLastSamePeriod == nil)
    }

    @Test func sincePlaque() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let s = StreetEngine.since(context: w.ctx)
        #expect(s.date == MockupFixture.firstOpenAt)
        #expect(s.days == 116)                                       // SINCE 08.01 · 116 天
    }

    @Test func bankSummaryMatchesScreen20() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let s = StreetEngine.bankSummary(currency: "GBP", context: w.ctx)
        #expect(e2Cents(s.income) == 340420)                        // 进账 £3,404.20
        #expect(e2Cents(s.vault) == 215000)                         // 金库 £2,150
        #expect(e2Cents(s.owedToMe) == 28600)                       // 欠我 £286
        #expect(s.iouCount == 5)                                    // 16b「5 张欠条」
        let b = StreetEngine.bank(currency: "GBP", context: w.ctx)
        #expect(b.owedToMeCount == 4)                               // 阿明 · 小周 · 小李 · 公司
        #expect(e2Cents(b.iOwe) == 30000)                           // 小王
        #expect(b.iOweCount == 1)
        #expect(b.incomeCount == 3)
        let yen = StreetEngine.bankSummary(currency: "JPY", context: w.ctx)
        #expect(yen.owedToMe == 0)
        #expect(yen.iouCount == 0)
    }

    // MARK: - 熄灯

    @Test func powerOutDarkensTheWholeHomeStreet() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try PowerEngine.set(amount: 800, by: PowerPlan.setByMe, context: w.ctx)
        #expect(PowerEngine.status(context: w.ctx)?.state == .out)
        let tiles = StreetEngine.shops(currency: "GBP", context: w.ctx)
        #expect(!tiles.isEmpty)
        #expect(tiles.allSatisfy { $0.state == .out })
        // 电力是英镑的：日元街不熄灯（这一期日元街没有小票 → 全是 dim）。
        #expect(StreetEngine.shops(currency: "JPY", context: w.ctx).allSatisfy { $0.state == .dim })
        // 撤掉电力：回到看看派的样子。
        try PowerEngine.remove(context: w.ctx)
        #expect(try w.tile("Coffee").state == .lit)
    }

    @Test func limitOutDarkensOnlyThatShop() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try w.receipt(20, shop: "Shopping", at: e2Date(2026, 11, 22, 15, 0), merchant: "Muji")
        let tiles = StreetEngine.shops(currency: "GBP", context: w.ctx)
        #expect(try #require(tiles.first { $0.category.name == "Shopping" }).state == .out)
        #expect(try #require(tiles.first { $0.category.name == "Shopping" }).limitState == .out)
        #expect(try #require(tiles.first { $0.category.name == "Coffee" }).state == .lit)
        #expect(try #require(tiles.first { $0.category.name == "Food" }).state == .normal)
    }

    @Test func fourStatesOnAFreshStreet() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        try w.receipt(4.6, shop: "Coffee", at: e2Date(2026, 11, 24, 8, 0))
        try w.receipt(12, shop: "Food", at: e2Date(2026, 11, 20, 13, 0))
        try ShopsEngine.setLimit(try w.shop("Shopping"), amount: 10, context: w.ctx)
        try w.receipt(25, shop: "Shopping", at: e2Date(2026, 11, 21, 13, 0))
        #expect(try w.tile("Coffee").state == .lit)
        #expect(try w.tile("Food").state == .normal)
        #expect(try w.tile("Fun").state == .dim)
        #expect(try w.tile("Shopping").state == .out)
        #expect(try w.tile("Home").isFixed == false)                   // 没有固定账单
    }

    @Test func closedShopLeavesTheStreetAndComesBack() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let coffee = try w.shop("Coffee")
        try ShopsEngine.close(coffee, context: w.ctx)
        #expect(!StreetEngine.shops(currency: "GBP", context: w.ctx).contains { $0.category.name == "Coffee" })
        try ShopsEngine.reopen(coffee, context: w.ctx)
        #expect(StreetEngine.shops(currency: "GBP", context: w.ctx).first?.category.name == "Coffee")
    }

    @Test func dueBillHangsTheFlag() throws {
        let w = try E2World()
        defer { w.tearDown() }
        #expect(try w.tile("Home").dueBillCount == 0)
        try MockupFixture.makeBillDue(context: w.ctx)                  // 电费「先问我」今天到日子
        let home = try w.tile("Home")
        #expect(home.dueBillCount == 1)
        #expect(home.flag == L("到日子了", "DUE"))
    }

    @Test func yenStreet() throws {
        let w = try E2World()
        defer { w.tearDown() }
        // 日元街的小票都在 10 月：这一期（11 月）店面全是 dim；房租是英镑的，日元街的房子铺不是「固定」。
        let tiles = StreetEngine.shops(currency: "JPY", context: w.ctx)
        #expect(tiles.allSatisfy { $0.monthTotal == 0 && $0.state == .dim })
        #expect(try #require(tiles.first { $0.category.name == "Home" }).isFixed == false)
        #expect(tiles.allSatisfy { $0.left == nil })                    // 额度是主币种的
        let totals = StreetEngine.streetTotals(currency: "JPY", context: w.ctx)
        #expect(totals.since.map { StreetClock.dayKey($0) } == "2026-10-03")
        #expect(totals.days == 5)
        #expect(Int(totals.total) == 58900)
        #expect(totals.count == 23)
    }

    @Test func bankAndIncomeRowsNeverBecomeShops() throws {
        let w = try E2World()
        defer { w.tearDown() }
        // 1.0 的 `TransactionManager.save` 会给任何 category 补一行店表：钱庄 / 进账行走 save 时会留下这种行。
        w.ctx.insert(TransactionCategory(name: DefaultShops.bankCategoryName, sortOrder: 50))
        w.ctx.insert(TransactionCategory(name: IncomeSource.salary.rawValue, sortOrder: 51))
        try w.ctx.save()
        let names = StreetEngine.shops(currency: "GBP", context: w.ctx).map(\.category.name)
        #expect(!names.contains(DefaultShops.bankCategoryName))
        #expect(!names.contains(IncomeSource.salary.rawValue))
    }
}
