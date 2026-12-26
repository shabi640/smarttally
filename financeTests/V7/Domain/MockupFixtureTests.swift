//
//  MockupFixtureTests.swift
//  financeTests · v7 夹具（P0-C1）—— 稿图数据集的每一组数字都由各表的行数 / 求和算出来
//
//  口径（与 DATA-NOTES / FIXTURE.md 同一份）：
//  · 「店里的小票」= entryKind == nil、GBP（钱庄里的进账 / 借还 / 金库 / 报销都不算花掉）；
//  · 「次数」= 正数小票张数（退款不算一次 —— 买买 3 次 + 1 张 Zara 退款）；
//  · 章 = stamp + noteStamp 未撤销；封 = seal。
//

import Testing
import Foundation
import SwiftData
@testable import finance

extension StreetDomainTests {

@Suite("MockupFixture 稿图数据集")
struct FixtureTests {

    /// 种一份（中文稿），把各表读出来。
    private struct World {
        let container: ModelContainer
        let ctx: ModelContext
        var txs: [Transaction] { (try? ctx.fetch(FetchDescriptor<Transaction>())) ?? [] }
        var awards: [Award] { (try? ctx.fetch(FetchDescriptor<Award>())) ?? [] }
        var closes: [DayClose] { (try? ctx.fetch(FetchDescriptor<DayClose>())) ?? [] }

        init(lang: String = "zh-Hans") throws {
            let (c, x) = try V7Test.store()
            container = c
            ctx = x
            try MockupFixture.seed(into: ctx, lang: lang)
        }

        func shopReceipts(from start: Date, to end: Date) -> [Transaction] {
            txs.filter { $0.entryKind == nil && $0.currencyCode == "GBP" && $0.date >= start && $0.date < end }
        }

        func day(_ d: Int, month: Int = 11) -> [Transaction] {
            shopReceipts(from: V7Test.date(2026, month, d, 0, 0), to: V7Test.date(2026, month, d + 1, 0, 0))
        }

        var november: [Transaction] { shopReceipts(from: V7Test.date(2026, 11, 1, 0, 0), to: V7Test.date(2026, 11, 25, 0, 0)) }
    }

    @Test func todayAndYesterday() throws {
        let w = try World()
        let today = w.day(24)
        #expect(today.count == 3)
        #expect(V7Test.cents(today.map(\.amount)) == 4950)
        #expect(Set(today.map(\.merchant)) == ["星巴克", "Tesco", "TfL"])
        #expect(Set(today.map(\.category)) == ["Coffee", "Grocery", "Travel"])
        let yesterday = w.day(23)
        #expect(yesterday.count == 3)
        #expect(V7Test.cents(yesterday.map(\.amount)) == 4850)
        #expect(yesterday.filter(\.isLateEntry).map(\.merchant) == ["Nando's"])
        #expect(yesterday.filter(\.isRefund).map(\.merchant) == ["Zara"])
        #expect(!w.closes.contains { $0.dayKey == "2026-11-23" })
        #expect(!w.closes.contains { $0.dayKey == "2026-11-24" })
    }

    @Test func monthTotalDeltaAndClosedDays() throws {
        let w = try World()
        let month = V7Test.cents(w.november.map(\.amount))
        #expect(month == 209779)                                   // £2,097.79 → 屏上 £2,098
        #expect(Int((Double(month) / 100).rounded()) == 2098)
        let lastSame = w.shopReceipts(from: V7Test.date(2026, 10, 1, 0, 0), to: V7Test.date(2026, 10, 24, 9, 41))
        #expect(month - V7Test.cents(lastSame.map(\.amount)) == 8600)  // 比上月同期 +£86
        let nov = w.closes.filter { $0.dayKey.hasPrefix("2026-11-") }
        #expect(nov.count == 21)                                   // 收摊 21 / 23
        #expect(!nov.contains { $0.dayKey == "2026-11-09" })
        let six = try #require(nov.first { $0.dayKey == "2026-11-06" })
        #expect(six.receiptCount == 4)
        #expect(six.totals.first.map { V7Test.cents($0.total) } == 124579)
        // 10 屏的格子（整镑）逐日对上。
        let wall: [Int: Int] = [1: 52, 2: 31, 3: 18, 4: 64, 5: 27, 7: 38, 8: 45, 10: 22, 11: 59, 12: 36, 13: 41,
                                14: 28, 15: 33, 16: 19, 17: 72, 18: 24, 19: 38, 20: 46, 21: 30, 22: 31]
        for (d, pounds) in wall { #expect(V7Test.cents(w.day(d).map(\.amount)) == pounds * 100) }
        #expect(w.day(9).isEmpty)
    }

    @Test func stampsAndSeals() throws {
        let w = try World()
        #expect(w.awards.filter(\.countsAsStamp).count == 1318)
        #expect(w.awards.filter(\.countsAsSeal).count == 86)
        #expect(w.awards.filter { $0.countsAsStamp && $0.dayKey == "2026-11-24" }.count == 3)
        #expect(w.awards.filter { $0.awardKind == .monthFull }.count == 1)
        #expect(w.awards.filter { $0.awardKind == .monthClose }.count == 3)
        #expect(w.awards.filter { $0.awardKind == .monthHeld }.count == 2)
        // 每张 11 月日结单都有自己的封。
        let sealIDs = Set(w.awards.filter(\.countsAsSeal).map(\.id))
        #expect(w.closes.allSatisfy { $0.sealAwardID.map(sealIDs.contains) == true })
    }

    @Test func shopsThisMonth() throws {
        let w = try World()
        /// [本月便士, 次数（正数小票）]
        func shop(_ name: String) -> [Int] {
            let rows = w.november.filter { $0.category == name }
            return [V7Test.cents(rows.map(\.amount)), rows.filter { $0.amount > 0 }.count]
        }
        #expect(shop("Coffee") == [4180, 9])
        #expect(shop("Grocery") == [22600, 8])
        #expect(shop("Travel") == [8800, 15])
        #expect(shop("Food") == [38800, 12])
        #expect(shop("Shopping") == [13800, 3])
        #expect(shop("Fun") == [0, 0])
        #expect(shop("Home") == [120000, 1])
        #expect(shop("Subs") == [1599, 1])
        #expect(shop("健身") == [0, 0])
        let rows = try w.ctx.fetch(FetchDescriptor<TransactionCategory>(sortBy: [SortDescriptor(\.sortOrder)]))
        #expect(rows.filter { !$0.isClosed }.map { ShopNaming.displayName($0, lang: "zh-Hans") }
                == ["咖啡", "日用", "出行", "吃饭", "买买", "玩乐", "健身", "房子", "订阅", "其他"])
        #expect(rows.first { $0.name == "健身" }?.isUserCreated == true)
        #expect(rows.first { $0.name == "宠物" }?.isClosed == true)
        #expect(rows.first { $0.systemKey == "coffee" }?.monthlyLimit == 120)
        #expect(rows.first { $0.systemKey == "buy" }?.monthlyLimit == 150)
        #expect(rows.filter { $0.monthlyLimit != nil }.count == 2)
        // 13 屏常去：星巴克 6 · Pret 2 · Costa 1（记了 14:03 那张之前）。
        let coffee = w.november.filter { $0.category == "Coffee" }
        #expect(coffee.filter { $0.merchant == "星巴克" }.count == 6)
        // 12 屏常去：Nando's 4 · Pret 3 · 楼下面馆 2 · Deliveroo 2 · Wagamama 1。
        let food = Dictionary(grouping: w.november.filter { $0.category == "Food" }, by: \.merchant).mapValues(\.count)
        #expect(food == ["Nando's": 4, "Pret": 3, "楼下面馆": 2, "Deliveroo": 2, "Wagamama": 1])
        // 上月同期：吃饭 £402、咖啡 £68。
        let oct = w.shopReceipts(from: V7Test.date(2026, 10, 1, 0, 0), to: V7Test.date(2026, 10, 24, 9, 41))
        #expect(V7Test.cents(oct.filter { $0.category == "Food" }.map(\.amount)) == 40200)
        #expect(V7Test.cents(oct.filter { $0.category == "Coffee" }.map(\.amount)) == 6800)
    }

    @Test func bank() throws {
        let w = try World()
        let ious = w.txs.filter { $0.kind == .loanOut || $0.kind == .loanRepay || $0.kind == .reimbursable }
        let open = ious.filter { $0.settledAt == nil }
        // 别人欠我 4 张 £286（阿明 · 小周 · 小李 · 公司报销）+ 我欠小王（借 500 还 200）。
        let owedToMe = open.filter { $0.amount > 0 && $0.kind != .loanRepay }
        #expect(owedToMe.count == 4)
        #expect(V7Test.cents(owedToMe.map(\.amount)) == 28600)
        let wang = open.filter { $0.merchant == "小王" }
        #expect(V7Test.cents(wang.map(\.amount)) == -30000)
        #expect(Set(open.map(\.merchant)).count == 5)              // 5 张欠条
        let sam = ious.filter { $0.merchant == "Sam" }
        #expect(sam.count == 2)
        #expect(sam.allSatisfy { $0.settledAt != nil })
        #expect(V7Test.cents(sam.map(\.amount)) == 0)
        #expect(ious.filter { $0.splitSourceID == MockupFixture.IDs.aaMine }.count == 3)
        #expect(w.txs.first { $0.id == MockupFixture.IDs.aaMine }?.isAA == true)
        // 进账：11 月 £3,404.20 · 3 张，10 月 £3,204（钱进来 = 负数）。
        func income(_ m: Int) -> [Transaction] {
            w.txs.filter { $0.kind == .income && StreetClock.calendar.component(.month, from: $0.date) == m }
        }
        #expect(income(11).count == 3)
        #expect(V7Test.cents(income(11).map(\.amount)) == -340420)
        #expect(V7Test.cents(income(10).map(\.amount)) == -320400)
        // 金库 £2,150：日本机票 £800 / 应急 £1,350；本月存 £600、取 £150。
        let vault = w.txs.filter { $0.kind == .savingsDeposit }
        #expect(V7Test.cents(vault.map(\.amount)) == 215000)
        #expect(V7Test.cents(vault.filter { $0.vaultGoalID == MockupFixture.IDs.goalJapan }.map(\.amount)) == 80000)
        #expect(V7Test.cents(vault.filter { $0.vaultGoalID == MockupFixture.IDs.goalEmergency }.map(\.amount)) == 135000)
        let novVault = vault.filter { StreetClock.calendar.component(.month, from: $0.date) == 11 }
        #expect(V7Test.cents(novVault.filter { $0.amount > 0 }.map(\.amount)) == 60000)
        #expect(V7Test.cents(novVault.filter { $0.amount < 0 }.map(\.amount)) == -15000)
        let goals = try w.ctx.fetch(FetchDescriptor<VaultGoal>())
        #expect(goals.count == 2)
        // 固定账单 4 条（停了 Spotify）+ 工资模板。
        let tpls = try w.ctx.fetch(FetchDescriptor<RecurringTemplate>())
        #expect(tpls.count == 5)
        #expect(tpls.filter { !$0.isActive }.map(\.merchant) == ["Spotify"])
        #expect(tpls.filter(\.askFirst).map(\.merchant) == ["电费"])   // 账单就叫「电费」（用户 11-09：真公司名不能当设计）
        let salary = try #require(tpls.first { $0.entryKind == LedgerEntryKind.income.rawValue })
        #expect(salary.amount == -3200)
        #expect(salary.anchorDay == 20)
        #expect(V7Test.cents(tpls.filter { $0.isActive && $0.entryKind == nil }.map(\.amount)) == 127799)
    }

    @Test func rulesHistoryCurrenciesAndTheRest() throws {
        let w = try World()
        let rules = try w.ctx.fetch(FetchDescriptor<CategoryRule>())
        #expect(rules.count == 23)
        #expect(rules.filter(\.isUserDefined).count == 6)
        let history = HistoryEngine.recent(limit: 20, context: w.ctx)
        #expect(history.count == 20)
        #expect(try w.ctx.fetchCount(FetchDescriptor<ChangeRecord>()) == 20)
        #expect(history.last.map { StreetClock.dayKey($0.at) } == "2026-11-18")
        #expect(history.filter { $0.changeActor == .keeper }.count == 8)
        #expect(history.filter { $0.changeActor == .me }.count == 9)
        #expect(history.filter { $0.changeActor == .auto }.count == 3)
        #expect(history.filter(\.isUndone).count == 1)
        #expect(history.filter { $0.undoable && $0.undoPlan == nil }.isEmpty)
        // 币种：英镑街 + 日元街（25 屏：23 张 ¥58,900；10.07 六张 ¥12,480）。
        let currencies = Set(w.txs.map(\.currencyCode))
        #expect(currencies == ["GBP", "JPY"])
        let yen = w.txs.filter { $0.currencyCode == "JPY" }
        #expect(yen.count == 23)
        #expect(Int(yen.map(\.amount).reduce(0, +)) == 58900)
        let oct7 = yen.filter { StreetClock.dayKey($0.date) == "2026-10-07" }
        #expect(oct7.count == 6)
        #expect(Int(oct7.map(\.amount).reduce(0, +)) == 12480)
        // 告示本周 3 张；街上的东西 11 / 32、挂 6 件、灯串 2 / 4。
        let tasks = try w.ctx.fetch(FetchDescriptor<BulletinTask>())
        #expect(tasks.count == 3)
        #expect(tasks.allSatisfy { $0.weekKey == "2026-W48" })
        #expect(tasks.filter(\.isAI).count == 1)
        let items = try w.ctx.fetch(FetchDescriptor<StreetItemState>())
        #expect(items.filter { $0.ownedAt != nil }.count == 10)   // 11 / 32 里的第 11 件是挂着等亮的灯串（ownedAt 为 nil）
        #expect(Set(items.compactMap(\.slot)) == Set(StreetSlot.allCases.map(\.rawValue)))
        #expect(items.first { $0.itemID == "lights" }?.litSegments == 2)
        // 保修柜：6 件在保 £1,689 + 2 件过保。
        let warranties = try w.ctx.fetch(FetchDescriptor<WarrantyItem>())
        let active = warranties.filter { $0.archivedAt == nil }
        #expect(active.count == 6)
        #expect(V7Test.cents(active.compactMap(\.price)) == 168900)
        #expect(warranties.count == 8)
        // 鞋盒：2026/27 税年（4.6 起）贴了「税」的 23 张 £1,842。
        let taxed = w.txs.filter { $0.isTax && $0.date >= V7Test.date(2026, 4, 6, 0, 0) && $0.date < V7Test.date(2027, 4, 6, 0, 0) }
        #expect(taxed.count == 23)
        #expect(V7Test.cents(taxed.map(\.amount)) == 184200)
    }

    @Test func statementsAndTrend() throws {
        let w = try World()
        let statements = try w.ctx.fetch(FetchDescriptor<MonthStatement>())
        #expect(statements.count == 10)                            // 10 屏「架上 10 张」
        let oct = try #require(statements.first { $0.periodKey == "2026-10" })
        #expect(V7Test.cents(oct.total) == 214000)
        #expect(oct.receiptCount == 86)
        #expect(oct.closedDays == 31)
        #expect(oct.isFull)
        #expect(oct.isHeld)
        #expect(oct.lines.first?.shop == "Home")
        #expect(V7Test.cents(oct.lines.map(\.total)) == 214000)
        #expect(oct.remark?.hasPrefix("10 月是记得最全的一个月") == true)
        // 10 月的小票逐店对上月结单那几行。
        let octRows = w.shopReceipts(from: V7Test.date(2026, 10, 1, 0, 0), to: V7Test.date(2026, 11, 1, 0, 0))
        for line in oct.lines {
            let rows = octRows.filter { $0.category == line.shop }
            #expect(V7Test.cents(rows.map(\.amount)) == V7Test.cents(line.total))
            #expect(rows.count == line.count)
        }
        // 51 屏：12 月到 10 月每月合计。
        let bars: [(Int, Int, Int)] = [(2025, 12, 2380), (2026, 1, 2120), (2026, 2, 1980), (2026, 3, 2260), (2026, 4, 2310),
                                       (2026, 5, 2090), (2026, 6, 2440), (2026, 7, 2180), (2026, 8, 1870), (2026, 9, 2490),
                                       (2026, 10, 2140)]
        for (y, m, pounds) in bars {
            let start = V7Test.date(y, m, 1, 0, 0)
            let end = StreetClock.calendar.date(byAdding: .month, value: 1, to: start)!
            #expect(V7Test.cents(w.shopReceipts(from: start, to: end).map(\.amount)) == pounds * 100)
        }
        let sep = try #require(statements.first { $0.periodKey == "2026-09" })
        #expect(sep.receiptCount == 79)
        #expect(!sep.isHeld)
        let septRows = w.shopReceipts(from: V7Test.date(2026, 9, 1, 0, 0), to: V7Test.date(2026, 10, 1, 0, 0))
        #expect(septRows.count == 79)
    }

    @Test func seedIsIdempotentAndEnglishWorks() throws {
        let w = try World()
        let firstCounts = [w.txs.count, w.awards.count, w.closes.count]
        try MockupFixture.seed(into: w.ctx, lang: "zh-Hans")
        #expect([w.txs.count, w.awards.count, w.closes.count] == firstCounts)
        #expect(try w.ctx.fetchCount(FetchDescriptor<TransactionCategory>()) == 11)

        let en = try World(lang: "en")
        let today = en.day(24)
        #expect(Set(today.map(\.merchant)) == ["Starbucks", "Tesco", "TfL"])
        #expect(today.first { $0.merchant == "Starbucks" }?.note == "morning latte")
        #expect(V7Test.cents(en.november.map(\.amount)) == 209779)
    }

    @Test func variants() throws {
        let w = try World()
        // 02：电力 £1,200（重复调用不多一行）。
        try MockupFixture.seedPowerPlan(context: w.ctx)
        try MockupFixture.powerOn(context: w.ctx)
        let plans = try w.ctx.fetch(FetchDescriptor<PowerPlan>()).filter { $0.periodKey == "2026-11" }
        #expect(plans.count == 1)
        #expect(plans.first?.amount == 1200)
        // 03 / 04：记了星巴克 32 之后 —— 4 张 £81.50、今天 5 个章、回执最近 20 条里 掌柜 9 · 我 8 · 自动 3。
        try MockupFixture.seedAfterKeeperEntry(context: w.ctx, lang: "zh-Hans")
        try MockupFixture.seedAfterKeeperEntry(context: w.ctx, lang: "zh-Hans")
        let today = w.day(24)
        #expect(today.count == 4)
        #expect(V7Test.cents(today.map(\.amount)) == 8150)
        #expect(w.awards.filter { $0.countsAsStamp && $0.dayKey == "2026-11-24" }.count == 5)
        #expect(V7Test.cents(w.november.map(\.amount)) == 212979)   // 本月 £2,130
        let recent = HistoryEngine.recent(limit: 20, context: w.ctx)
        #expect(recent.first?.titleZh == "记了 星巴克 £32.00")
        #expect(recent.filter { $0.changeActor == .keeper }.count == 9)
        #expect(recent.filter { $0.changeActor == .me }.count == 8)
        #expect(recent.filter { $0.changeActor == .auto }.count == 3)
        #expect(recent.last.map { StreetClock.dayKey($0.at) } == "2026-11-18")
        // 49 / 50：电费今天到日子。
        try MockupFixture.makeBillDue(context: w.ctx)
        let bill = try #require(try w.ctx.fetch(FetchDescriptor<RecurringTemplate>()).first { $0.id == MockupFixture.IDs.billElectricity })
        #expect(StreetClock.dayKey(bill.nextDueDate) == "2026-11-24")
        #expect(bill.skippedPeriodKey == nil)
    }
}
}
