//
//  PowerEngineTests.swift
//  financeTests · v7 引擎 E2 —— 本月电力 + 按店额度 + E2 的账期
//
//  数字来源：UI-SPEC §4「规划派的那一份」（£1,200、已用 £882 → 剩 £318、还有 6 天 → 每天 £53；
//  记了星巴克 £32 之后剩 £286、每天 £48；咖啡 £120 剩 £78 → £46.20；买买 £150 剩 £12），
//  02 屏 `power({ … on: 5 })`、13 屏 `segs(8)`，FIXTURE.md §1 / §2 / §8-12（结账日 20 号本期 £205.00、剩 £995）。
//  跑法：`bash scripts/v7/test.sh financeTests/PowerEngineTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.serialized, .v7Serial)
@MainActor
struct PowerEngineTests {

    // MARK: - 看看派

    @Test func watchingHasNoPower() throws {
        let w = try E2World()
        defer { w.tearDown() }
        #expect(PowerEngine.status(context: w.ctx) == nil)
        #expect(PowerEngine.currentPlan(context: w.ctx) == nil)
        #expect(PowerEngine.plan(periodKey: "2026-11", context: w.ctx) == nil)
    }

    // MARK: - 02 屏的数

    @Test func plannerNumbersMatchMockup() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try MockupFixture.seedPowerPlan(context: w.ctx)
        let s = try #require(PowerEngine.status(context: w.ctx))
        #expect(s.amount == 1200)
        #expect(e2Cents(s.spent) == 88180)            // 本月 £2,097.79 − 房租 £1,200 − Netflix £15.99 = £881.80（屏上 £882）
        #expect(e2Cents(s.left) == 31820)             // 剩 £318
        #expect(s.daysLeft == 6)                      // 11.25 … 11.30
        #expect(Int(s.perDayLeft.rounded()) == 53)    // 每天还能 £53
        #expect(s.segmentsOn == 5)                    // 02 屏 on: 5
        #expect(s.state == .normal)
        #expect(s.daysInPeriod == 30)
        #expect(s.periodKey == "2026-11")
        #expect(s.currencyCode == "GBP")
        #expect(s.over == 0)
        #expect(s.paceLabel(lang: "zh-Hans") == "节奏稳")
        #expect(s.paceLabel(lang: "en") == "Steady")
    }

    @Test func afterKeeperEntryNumbers() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try MockupFixture.seedPowerPlan(context: w.ctx)
        try MockupFixture.seedAfterKeeperEntry(context: w.ctx, lang: "zh-Hans")
        let s = try #require(PowerEngine.status(context: w.ctx))
        #expect(e2Cents(s.left) == 28620)             // 剩 £286
        #expect(Int(s.perDayLeft.rounded()) == 48)    // 286.20 / 6 = 47.70 → £48
        #expect(s.segmentsOn == 5)                    // 03 屏照样 on: 5
        #expect(s.state == .normal)
    }

    // MARK: - 口径

    @Test func fixedBillReceiptsDoNotCount() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try MockupFixture.seedPowerPlan(context: w.ctx)
        let before = try #require(PowerEngine.status(context: w.ctx)).spent
        // 50 屏「打这张」：小票记在今天、source = "bill" → 不算电力。
        try w.receipt(68, shop: "Home", at: e2Date(2026, 11, 24, 9, 0), merchant: "Octopus Energy",
                      source: ReceiptSource.bill)
        #expect(e2Cents(try #require(PowerEngine.status(context: w.ctx)).spent) == e2Cents(before))
        try w.receipt(10, shop: "Food", at: e2Date(2026, 11, 24, 9, 30))
        #expect(e2Cents(try #require(PowerEngine.status(context: w.ctx)).spent) == e2Cents(before) + 1000)
    }

    @Test func refundsOffsetSpending() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try MockupFixture.seedPowerPlan(context: w.ctx)
        try w.receipt(-50, shop: "Shopping", at: e2Date(2026, 11, 24, 9, 0), merchant: "Zara")
        let s = try #require(PowerEngine.status(context: w.ctx))
        #expect(e2Cents(s.left) == 31820 + 5000)
    }

    @Test func bankRowsAndOtherCurrenciesDoNotCount() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try MockupFixture.seedPowerPlan(context: w.ctx)
        let at = e2Date(2026, 11, 24, 9, 0)
        try w.receipt(-500, shop: IncomeSource.salary.rawValue, at: at, kind: .income)
        try w.receipt(80, shop: DefaultShops.bankCategoryName, at: at, kind: .loanOut)
        try w.receipt(-30, shop: DefaultShops.bankCategoryName, at: at, kind: .loanRepay)
        try w.receipt(100, shop: DefaultShops.bankCategoryName, at: at, kind: .savingsDeposit)
        try w.receipt(45, shop: "Travel", at: at, kind: .reimbursable)
        try w.receipt(3000, shop: "Food", at: at, currency: "JPY")
        let s = try #require(PowerEngine.status(context: w.ctx))
        #expect(e2Cents(s.spent) == 88180)
    }

    // MARK: - 三态

    @Test func lowWhenLeftIsLessThanTheDays() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try PowerEngine.set(amount: 1000, by: PowerPlan.setByMe, context: w.ctx)
        let s = try #require(PowerEngine.status(context: w.ctx))
        // 剩 £118.20 < 6 天 × (1,000 / 30) = £200 → 有点快
        #expect(e2Cents(s.left) == 11820)
        #expect(s.state == .low)
        #expect(s.paceLabel(lang: "zh-Hans") == "有点快")
        #expect(s.paceLabel(lang: "en") == "A bit fast")
    }

    @Test func outWhenUsedUp() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try PowerEngine.set(amount: 800, by: PowerPlan.setByMe, context: w.ctx)
        let s = try #require(PowerEngine.status(context: w.ctx))
        #expect(e2Cents(s.left) == -8180)
        #expect(e2Cents(s.over) == 8180)
        #expect(s.state == .out)
        #expect(s.segmentsOn == 0)
        #expect(s.perDayLeft == 0)
        let zh = s.paceLabel(lang: "zh-Hans")
        #expect(zh.hasPrefix("用完了 · 多出 "))
        #expect(zh.contains("82"))
        #expect(s.paceLabel(lang: "en").hasPrefix("Used up · "))
    }

    // MARK: - 设 / 撤

    @Test func setAndRemoveAreUndoableAndTouchNothingElse() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let txCount = w.transactions.count
        let awardCount = (try? w.ctx.fetchCount(FetchDescriptor<Award>())) ?? -1

        let setRecord = try PowerEngine.set(amount: 1200, by: PowerPlan.setByMe, context: w.ctx)
        #expect(setRecord.changeKind == .setPower)
        #expect(setRecord.changeActor == .me)
        #expect(setRecord.undoable)
        let plan = try #require(PowerEngine.currentPlan(context: w.ctx))
        #expect(plan.periodKey == "2026-11")
        #expect(plan.currencyCode == "GBP")
        #expect(setRecord.entityIDs == [plan.id])
        guard case .restorePowerPlan(let before)? = setRecord.undoPlan?.ops.first else {
            Issue.record("设电力的载荷应是 restorePowerPlan")
            return
        }
        #expect(before?.id == plan.id)
        #expect(before?.removedAt != nil)              // 「当时没有」

        let removeRecord = try PowerEngine.remove(context: w.ctx)
        #expect(removeRecord.changeKind == .removePower)
        #expect(PowerEngine.status(context: w.ctx) == nil)
        let november = w.plans.filter { $0.periodKey == "2026-11" }   // 夹具另有 8–10 月三期往期电力
        #expect(november.count == 1)                   // 打标，不物理删
        #expect(november.first?.removedAt != nil)
        #expect(w.transactions.count == txCount)       // 记录一点不动
        #expect(((try? w.ctx.fetchCount(FetchDescriptor<Award>())) ?? -2) == awardCount)

        try E2UndoReplay.undo(removeRecord, context: w.ctx)
        #expect(PowerEngine.status(context: w.ctx)?.amount == 1200)
        try E2UndoReplay.undo(setRecord, context: w.ctx)
        #expect(PowerEngine.status(context: w.ctx) == nil)
    }

    @Test func resettingUpdatesTheSamePeriodRow() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try PowerEngine.set(amount: 1200, by: PowerPlan.setByMe, context: w.ctx)
        let change = try PowerEngine.set(amount: 1500, by: PowerPlan.setByKeeper, context: w.ctx)
        #expect(w.plans.filter { $0.periodKey == "2026-11" }.count == 1)   // 一期一条
        #expect(PowerEngine.currentPlan(context: w.ctx)?.amount == 1500)
        #expect(PowerEngine.currentPlan(context: w.ctx)?.setBy == PowerPlan.setByKeeper)
        #expect(change.changeActor == .keeper)
        #expect(change.titleZh.hasPrefix("改电力"))
        try E2UndoReplay.undo(change, context: w.ctx)
        #expect(PowerEngine.currentPlan(context: w.ctx)?.amount == 1200)
    }

    @Test func invalidInputThrows() throws {
        let w = try E2World()
        defer { w.tearDown() }
        #expect(throws: PowerEngine.PowerError.invalidAmount) {
            try PowerEngine.set(amount: 0, by: PowerPlan.setByMe, context: w.ctx)
        }
        #expect(throws: PowerEngine.PowerError.invalidAmount) {
            try PowerEngine.set(amount: -5, by: PowerPlan.setByMe, context: w.ctx)
        }
        #expect(throws: PowerEngine.PowerError.invalidAmount) {
            try PowerEngine.set(amount: .nan, by: PowerPlan.setByMe, context: w.ctx)
        }
        #expect(throws: PowerEngine.PowerError.noPlan) {
            try PowerEngine.remove(context: w.ctx)
        }
        #expect(w.records.filter { $0.changeKind == .setPower || $0.changeKind == .removePower }.isEmpty)
    }

    @Test func setPostsPowerChanged() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let log = E2EventLog()
        log.listen()
        try PowerEngine.set(amount: 1200, by: PowerPlan.setByMe, context: w.ctx)
        try PowerEngine.remove(context: w.ctx)
        #expect(log.names == ["power", "power"])
    }

    // MARK: - 掌柜算的参考数

    @Test func suggestionFromLastPeriodIncome() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let s = try #require(PowerEngine.suggestionBreakdown(context: w.ctx))
        #expect(e2Cents(s.income) == 320400)           // 10 月：工资 £3,200 + 利息 £4.00
        #expect(e2Cents(s.pay) == 320000)              // 算式按工资（稿图 61「工资 3,200 − …」），利息不进
        #expect(e2Cents(s.fixedBills) == 127799)       // 房租 1,200 + Netflix 15.99 + 电费 62（Spotify 停了、工资是进账）
        #expect(e2Cents(s.autoSave) == 30000)          // 日本机票 发工资后自动存 £300
        // (3,200 − 1,277.99 − 300) × 0.95 = 1,540.91 → 向下取整到 10 = 1,540
        #expect(s.amount == 1540)
        #expect(PowerEngine.suggestion(context: w.ctx) == 1540)
    }

    @Test func suggestionNeedsIncome() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        #expect(PowerEngine.suggestion(context: w.ctx) == nil)
    }

    // MARK: - 按店额度

    @Test func shopLimitNumbers() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let coffee = try w.shop("Coffee")
        let c = try #require(PowerEngine.shopStatus(shopID: coffee.shopID, context: w.ctx))
        #expect(c.limit == 120)
        #expect(e2Cents(c.spent) == 4180)              // £41.80
        #expect(e2Cents(c.left) == 7820)               // 剩 £78
        #expect(c.segmentsOn == 13)                    // round(20 × 78.20 / 120) = round(13.03)
        #expect(c.state == .normal)
        #expect(c.daysLeft == 6)

        let buy = try w.shop("Shopping")
        let b = try #require(PowerEngine.shopStatus(buy, context: w.ctx))
        #expect(e2Cents(b.spent) == 13800)             // 59 + 55 + 59 − 35（Zara 退款抵回）
        #expect(e2Cents(b.left) == 1200)               // 剩 £12
        #expect(b.state == .low)                       // 12 < 6 × 150 / 30 = 30 → 快见底变橙

        try MockupFixture.seedAfterKeeperEntry(context: w.ctx, lang: "zh-Hans")
        let c2 = try #require(PowerEngine.shopStatus(shopID: coffee.shopID, context: w.ctx))
        #expect(e2Cents(c2.left) == 4620)              // 剩 £46.20（08 / 13 屏）
        #expect(c2.segmentsOn == 8)                    // 13 屏 segs(8)
    }

    @Test func shopLimitRunsOut() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try w.receipt(20, shop: "Shopping", at: e2Date(2026, 11, 23, 15, 0), merchant: "Muji")
        let b = try #require(PowerEngine.shopStatus(try w.shop("Shopping"), context: w.ctx))
        #expect(e2Cents(b.left) == -800)
        #expect(b.state == .out)
        #expect(PowerEngine.shopStatus(try w.shop("Food"), context: w.ctx) == nil)   // 没定额度
    }

    // MARK: - 结账日 20 号（63 屏）

    @Test func billingDay20Period() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try MockupFixture.applyBillingDay20(context: w.ctx)
        let s = try #require(PowerEngine.status(context: w.ctx))
        #expect(s.periodKey == "2026-11-20")
        #expect(s.daysInPeriod == 30)                  // 11.20 → 12.19
        #expect(s.daysLeft == 25)                      // 11.25 … 12.19
        #expect(e2Cents(s.spent) == 20500)             // 46 + 30 + 31 + 48.50 + 49.50（FIXTURE §8-12）
        #expect(e2Cents(s.left) == 99500)
    }

    // MARK: - 跨期自动续（renewIfNeeded）

    /// 插一条 £1,200 的电力（可选撤掉），并把「上一次检查」记在 `checkedAt`。
    private func planner(_ w: E2World, key: String = "2026-11", setAt: Date = e2Date(2026, 11, 1, 8, 30),
                         removed: Bool = false, checkedAt: Date? = e2Date(2026, 11, 28, 21, 0)) throws {
        w.ctx.insert(PowerPlan(periodKey: key, currencyCode: "GBP", amount: 1200, setAt: setAt,
                               setBy: PowerPlan.setByMe, removedAt: removed ? setAt.addingTimeInterval(86_400) : nil))
        try w.ctx.save()
        PowerEngine.lastRenewCheckAt = checkedAt
    }

    @Test func renewCarriesPowerIntoTheNextPeriod() throws {
        let dec2 = e2Date(2026, 12, 2, 9, 0)
        do {
            let w = try E2World(fixture: false, now: dec2)
            defer { w.tearDown() }
            try planner(w)                                                 // 11 月设了、11.28 打开过
            let log = E2EventLog()
            log.listen()
            let row = try #require(try PowerEngine.renewIfNeeded(context: w.ctx, now: dec2))
            #expect(row.periodKey == "2026-12")
            #expect(row.amount == 1200)
            #expect(row.currencyCode == "GBP")
            #expect(row.setBy == PowerEngine.setByAuto)
            #expect(row.isActive)
            #expect(PowerEngine.status(context: w.ctx)?.amount == 1200)
            #expect(PowerEngine.lastRenewCheckAt == dec2)
            #expect(log.names == ["power"])
            let record = try #require(w.records.first { $0.changeKind == .setPower })
            #expect(record.changeActor == .auto)
            #expect(record.undoable)
            #expect(record.entityIDs == [row.id])
            try E2UndoReplay.undo(record, context: w.ctx)                // 撤销 = 回到看看派
            #expect(PowerEngine.status(context: w.ctx) == nil)
        }
        // 结账日 20 号：发薪日那天新的一期开始，电力重新满（UI-SPEC §3.15）。
        do {
            let payday = e2Date(2026, 12, 20, 8, 0)
            let w = try E2World(fixture: false, now: payday, billingDay: 20)
            defer { w.tearDown() }
            try planner(w, key: "2026-11-20", setAt: e2Date(2026, 11, 20, 8, 5), checkedAt: e2Date(2026, 12, 10, 9, 0))
            let row = try #require(try PowerEngine.renewIfNeeded(context: w.ctx, now: payday))
            #expect(row.periodKey == "2026-12-20")
            #expect(PowerEngine.status(context: w.ctx)?.daysInPeriod == 31)   // 12.20 → 01.19
        }
    }

    @Test func renewStillWorksAfterChangingTheBillingDay() throws {
        // 11.01 按自然月设了电力（键 "2026-11"）；11.24 打开 App 把结账日改成 20 号；12.20 发薪日第一次打开。
        let payday = e2Date(2026, 12, 20, 8, 0)
        let w = try E2World(fixture: false, now: payday, billingDay: 20)
        defer { w.tearDown() }
        try planner(w, key: "2026-11", checkedAt: e2Date(2026, 11, 24, 10, 0))
        #expect(PowerEngine.plan(periodKey: "2026-11-20", context: w.ctx) == nil)   // 按新期键找「上一期」找不到
        let row = try #require(try PowerEngine.renewIfNeeded(context: w.ctx, now: payday))
        #expect(row.periodKey == "2026-12-20")
        #expect(row.amount == 1200)
        #expect(PowerEngine.status(context: w.ctx)?.periodKey == "2026-12-20")
    }

    @Test func renewSkipsRemovedOrNeverSet() throws {
        let dec2 = e2Date(2026, 12, 2, 9, 0)
        // ① 最近一条撤了（更早的 10 月那条还在用也不管）= 回到看看派 → 不续
        do {
            let w = try E2World(fixture: false, now: dec2)
            defer { w.tearDown() }
            try planner(w, key: "2026-10", setAt: e2Date(2026, 10, 1, 8, 30))
            try planner(w, removed: true)
            #expect(try PowerEngine.renewIfNeeded(context: w.ctx, now: dec2) == nil)
            #expect(PowerEngine.plans(periodKey: "2026-12", context: w.ctx).isEmpty)
            #expect(PowerEngine.lastRenewCheckAt == dec2)
        }
        // ② 从没设过 → 不续
        do {
            let w = try E2World(fixture: false, now: dec2)
            defer { w.tearDown() }
            PowerEngine.lastRenewCheckAt = e2Date(2026, 11, 28, 21, 0)
            #expect(try PowerEngine.renewIfNeeded(context: w.ctx, now: dec2) == nil)
            #expect(w.plans.isEmpty)
        }
    }

    @Test func renewCarriesAcrossGapsAndWithoutAnEarlierCheck() throws {
        let dec2 = e2Date(2026, 12, 2, 9, 0)
        // ③ 隔了整整一期没打开（10.15 打开过、11 月一次没开）→ 照续：最近一条（10 月）没撤
        do {
            let w = try E2World(fixture: false, now: dec2)
            defer { w.tearDown() }
            try planner(w, key: "2026-10", setAt: e2Date(2026, 10, 1, 8, 30), checkedAt: e2Date(2026, 10, 15, 9, 0))
            let row = try #require(try PowerEngine.renewIfNeeded(context: w.ctx, now: dec2))
            #expect(row.periodKey == "2026-12")
            #expect(row.amount == 1200)
            #expect(PowerEngine.plans(periodKey: "2026-11", context: w.ctx).isEmpty)   // 只续到本期，不补中间那期
        }
        // ④ 没有「上一次检查」的记录 → 照续
        do {
            let w = try E2World(fixture: false, now: dec2)
            defer { w.tearDown() }
            try planner(w, checkedAt: nil)
            #expect(try PowerEngine.renewIfNeeded(context: w.ctx, now: dec2)?.periodKey == "2026-12")
            #expect(PowerEngine.lastRenewCheckAt == dec2)
        }
    }

    @Test func renewIsIdempotent() throws {
        let dec2 = e2Date(2026, 12, 2, 9, 0)
        let w = try E2World(fixture: false, now: dec2)
        defer { w.tearDown() }
        try planner(w)
        #expect(try PowerEngine.renewIfNeeded(context: w.ctx, now: dec2) != nil)
        #expect(try PowerEngine.renewIfNeeded(context: w.ctx, now: dec2) == nil)
        #expect(try PowerEngine.renewIfNeeded(context: w.ctx, now: e2Date(2026, 12, 20, 9, 0)) == nil)
        // 「上一次检查」被别处抹回上一期，本期已有行照样不动。
        PowerEngine.lastRenewCheckAt = e2Date(2026, 11, 28, 21, 0)
        #expect(try PowerEngine.renewIfNeeded(context: w.ctx, now: dec2) == nil)
        #expect(PowerEngine.plans(periodKey: "2026-12", context: w.ctx).count == 1)
        #expect(w.records.filter { $0.changeKind == .setPower }.count == 1)
    }

    @Test func fixtureScreen01StaysWatching() throws {
        let w = try E2World()                                              // 11.24；夹具 8–10 月有电力，11 月没有
        defer { w.tearDown() }
        #expect(try #require(PowerEngine.plans(periodKey: "2026-10", context: w.ctx).first).isActive)   // 10 月那条没撤
        // 夹具模式（-v7Fixture mockup）不续：01 屏仍是看看派，「上一次检查」也不记。
        #expect(try PowerEngine.renewIfNeeded(context: w.ctx, now: MockupFixture.now, fixtureMode: true) == nil)
        #expect(try PowerEngine.renewIfNeeded(context: w.ctx, now: MockupFixture.now, fixtureMode: true) == nil)
        #expect(PowerEngine.status(context: w.ctx) == nil)
        #expect(PowerEngine.lastRenewCheckAt == nil)
        #expect(PowerEngine.plans(periodKey: "2026-11", context: w.ctx).isEmpty)
        // 同一份数据不在夹具模式下就会续（10 月那条没撤）—— 01 屏只靠第 1 条护着。
        #expect(try PowerEngine.renewIfNeeded(context: w.ctx, now: MockupFixture.now, fixtureMode: false)?.periodKey == "2026-11")
    }

    // MARK: - E2 的账期

    @Test func periodKeysAndDays() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        let nov24 = e2Date(2026, 11, 24, 9, 41)
        let natural = E2BillingPeriod.period(containing: nov24, billingDay: 1)
        #expect(natural.key == "2026-11")
        #expect(natural.start == e2Date(2026, 11, 1, 0, 0))
        #expect(natural.end == e2Date(2026, 12, 1, 0, 0))
        #expect(E2BillingPeriod.dayIndex(of: nov24, in: natural) == 24)
        #expect(E2BillingPeriod.daysLeft(after: nov24, in: natural) == 6)
        #expect(E2BillingPeriod.daysLeft(after: e2Date(2026, 11, 30, 23, 0), in: natural) == 0)
        #expect(E2BillingPeriod.dayCount(natural) == 30)
        #expect(E2BillingPeriod.previous(of: natural, billingDay: 1).key == "2026-10")

        let twenty = E2BillingPeriod.period(containing: nov24, billingDay: 20)
        #expect(twenty.key == "2026-11-20")
        #expect(E2BillingPeriod.period(containing: e2Date(2026, 11, 10), billingDay: 20).key == "2026-10-20")
        // 2…28 与 MonthPeriod 同一份算法
        for day in [2, 15, 28] {
            let mine = E2BillingPeriod.period(containing: nov24, billingDay: day)
            let theirs = MonthPeriod.range(of: nov24, calendar: StreetClock.calendar, startDay: day)
            #expect(mine.start == theirs.start)
            #expect(mine.end == theirs.end)
        }
        // 29…31：短月按月底
        let end31 = E2BillingPeriod.period(containing: nov24, billingDay: 31)
        #expect(end31.key == "2026-10-31")
        #expect(end31.end == e2Date(2026, 11, 30, 0, 0))
        #expect(E2BillingPeriod.period(containing: e2Date(2026, 11, 30, 8, 0), billingDay: 31).key == "2026-11-30")
        let feb = E2BillingPeriod.period(containing: e2Date(2027, 3, 15), billingDay: 29)
        #expect(feb.key == "2027-02-28")
        #expect(feb.end == e2Date(2027, 3, 29, 0, 0))
    }
}
