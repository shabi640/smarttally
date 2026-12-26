//
//  StatementEngineTests.swift
//  financeTests · v7 引擎 E1 —— 月结单：夹具补出 8 / 9 / 10 月三张（UI-SPEC §4 的数）、什么时候打、主币种总有一张、
//  改结账日不重叠、存到了、本期预览、按店的行
//
//  跑法：`bash scripts/v7/test.sh financeTests/StatementEngineTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite("StatementEngine 月结单", .v7Serial)
struct StatementEngineTests {

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        E1Test.date(y, m, day, h, min)
    }

    /// 一天一张日结单（直接插，不发封、不记回执 —— 这里只要「那天收了摊」这件事）。
    private func closeDays(_ ctx: ModelContext, _ y: Int, _ m: Int, _ days: [Int]) {
        for day in days {
            ctx.insert(DayClose(dayKey: String(format: "%04d-%02d-%02d", y, m, day), closedAt: d(y, m, day, 22, 5)))
        }
    }

    /// 夹具里 8–10 月的月结单是「稿图数据」直接种的；这里把它们和它们的结 / 满 / 守拿掉，再让引擎自己打一遍。
    /// 夹具没种的历史在这里补：8 月收摊 30 天（漏 15 号）、9 月 26 天（漏 3 / 12 / 19 / 27，与夹具的封同一组）、10 月 31 天；
    /// 10 月「86 张」：11 屏按店那几行加起来是 84 张（夹具逐张对上的就是这 84 张），稿图页眉印 86 —— 稿图自相矛盾，
    /// 这里补一对净额为零的 Tesco（买 £12 + 同额退款），让总额仍是 £2,140、张数到 86（E1-NOTES ③）。
    private func fixtureWithoutAutumnStatements() throws -> (ModelContainer, ModelContext) {
        let (container, ctx) = try E1Test.seededStore()
        let autumn: Set<String> = ["2026-08", "2026-09", "2026-10"]
        for s in E1Test.statements(ctx) where autumn.contains(s.periodKey) { ctx.delete(s) }
        for a in E1Test.awards(ctx) where autumn.contains(a.periodKey ?? "") { ctx.delete(a) }
        closeDays(ctx, 2026, 8, Array(1...31).filter { $0 != 15 })
        closeDays(ctx, 2026, 9, Array(1...30).filter { ![3, 12, 19, 27].contains($0) })
        closeDays(ctx, 2026, 10, Array(1...31))
        E1Test.receipt(ctx, d(2026, 10, 12, 18, 0), 12, shop: "Grocery", merchant: "Tesco")
        E1Test.receipt(ctx, d(2026, 10, 13, 18, 0), -12, shop: "Grocery", merchant: "Tesco")
        try ctx.save()
        return (container, ctx)
    }

    @Test func fixtureAutumnMatchesUISpec() throws {
        let (container, ctx) = try fixtureWithoutAutumnStatements()
        _ = container
        let writes = E1Test.Writes()
        let env = E1Test.mockupEnv(writes: writes)
        let made = try StatementEngine.generateIfDue(env: env, context: ctx)
        #expect(made.map { "\($0.periodKey) \($0.currencyCode)" } == ["2026-08 GBP", "2026-09 GBP", "2026-10 GBP", "2026-10 JPY"])

        let aug = try #require(made.first { $0.periodKey == "2026-08" })
        #expect(E1Test.cents(aug.total) == 187000)                 // £1,870
        #expect(aug.receiptCount == 55)
        #expect(aug.closedDays == 30)                              // 收摊 30 / 31
        #expect(aug.daysInPeriod == 31)
        #expect(!aug.isFull)
        #expect(aug.isHeld)                                        // 1,870 − 固定 1,228 = 642 ≤ 1,200（剩 £558）
        #expect(aug.powerAmount == 1200)
        #expect(!aug.isSaved)

        let sep = try #require(made.first { $0.periodKey == "2026-09" })
        #expect(E1Test.cents(sep.total) == 249000)                 // £2,490
        #expect(sep.receiptCount == 79)
        #expect(sep.closedDays == 26)                              // 收摊 26 / 30
        #expect(sep.daysInPeriod == 30)
        #expect(!sep.isFull)
        #expect(!sep.isHeld)                                       // 2,490 − 1,228 = 1,262 > 1,200（多出 £62）

        let oct = try #require(made.first { $0.periodKey == "2026-10" && $0.currencyCode == "GBP" })
        #expect(E1Test.cents(oct.total) == 214000)                 // £2,140
        #expect(oct.receiptCount == 86)                            // 86 张
        #expect(oct.closedDays == 31)                              // 收摊 31 / 31
        #expect(oct.daysInPeriod == 31)
        #expect(oct.isFull)                                        // 满
        #expect(oct.isHeld)                                        // 2,140 − 1,228 = 912 ≤ 1,200（剩 £288，守住了）
        #expect(oct.periodStart == d(2026, 10, 1, 0, 0))
        #expect(oct.periodEnd == d(2026, 11, 1, 0, 0))
        #expect(oct.generatedAt == env.now)
        #expect(oct.remark == nil)
        let lines = oct.lines
        #expect(lines.first?.shop == "Home")
        #expect(lines.map(\.shop) == ["Home", "Food", "Grocery", "Coffee", "Travel", "Shopping", "Fun", "Subs"])
        #expect(lines.map(\.count) == [1, 28, 14, 19, 16, 4, 3, 1])
        #expect(lines.reduce(0) { $0 + E1Test.cents($1.total) } == 214000)

        let yen = try #require(made.first { $0.currencyCode == "JPY" })   // 25 屏：日元街 23 张 ¥58,900
        #expect(yen.total == 58900)
        #expect(yen.receiptCount == 23)
        #expect(!yen.isFull)                                       // 满 / 守 / 存到了只盖在主币种那张
        #expect(yen.powerAmount == nil)

        // 结 / 满 / 守：每期一枚「结」，全挂在主币种那张上。
        let monthly = E1Test.awards(ctx).filter { ["2026-08", "2026-09", "2026-10"].contains($0.periodKey ?? "") }
        #expect(monthly.filter { $0.awardKind == .monthClose }.count == 3)
        #expect(monthly.filter { $0.awardKind == .monthFull }.map(\.periodKey) == ["2026-10"])
        #expect(Set(monthly.filter { $0.awardKind == .monthHeld }.compactMap(\.periodKey)) == ["2026-08", "2026-10"])
        #expect(monthly.filter { $0.awardKind == .monthSaved }.isEmpty)
        #expect(monthly.allSatisfy { a in made.contains { $0.id == a.sourceID && $0.currencyCode == "GBP" } })

        // 回执：每期一条，自动、不可撤销。
        let records = E1Test.records(ctx).filter { $0.changeKind == .generateStatement }
        #expect(records.count == 3)
        #expect(records.allSatisfy { $0.changeActor == .auto && !$0.undoable })
        #expect(records.contains { $0.titleZh == "打了 10 月的月结单" && $0.titleEn == "Printed the Oct statement" })
        #expect(writes.statementKeys == ["2026-10"])

        // 再调一次什么都不打；读口找得到。
        #expect(try StatementEngine.generateIfDue(env: env, context: ctx).isEmpty)
        #expect(StatementEngine.statement(periodKey: "2026-10", currency: "GBP", context: ctx)?.id == oct.id)
        let shelf = StatementEngine.statements(currency: "GBP", context: ctx)
        #expect(shelf.count == 10)                                 // 10 屏「架上 10 张」
        #expect(shelf.first?.periodKey == "2026-10")
    }

    /// RULINGS F6-25（改写 F1-4 的月结单那半句）：期结束后，最后一天收了（含过 0 点补收）就打；一直没收，等到新一期第一天 22:00 再打。
    @Test func printsOnceTheLastDayIsClosedOrAtTenOnTheNewPeriodsFirstDay() throws {
        func world() throws -> (ModelContainer, ModelContext) {
            let (container, ctx) = try E1Test.store()
            E1Test.receipt(ctx, d(2026, 10, 5, 12, 0), 10)
            E1Test.receipt(ctx, d(2026, 10, 31, 12, 0), 5)
            closeDays(ctx, 2026, 10, Array(1...30))
            try ctx.save()
            return (container, ctx)
        }
        let open = d(2026, 10, 1, 10, 0)
        let end = d(2026, 11, 1, 0, 0)
        func env(_ day: Int, _ h: Int, _ m: Int, month: Int = 11) -> PeriodEngine.Env {
            E1Test.env(now: d(2026, month, day, h, m), firstOpenAt: open)
        }

        // ① 期内 10.31 22:30 就收了最后一天：期还没结束先不打；0:00 一到就打，满。
        let (c1, ctx1) = try world()
        _ = c1
        // 日结单直接插（不走 DayCloseEngine.close：别的套件装过的事件处理器会拿真钟去打月结单），收摊事件手动递给 handle。
        let slip = DayClose(dayKey: "2026-10-31", closedAt: d(2026, 10, 31, 22, 30))
        ctx1.insert(slip)
        try ctx1.save()
        StatementEngine.handle(.dayClosed(slip), env: env(31, 22, 30, month: 10), context: ctx1)
        #expect(StatementEngine.statement(periodKey: "2026-10", currency: "GBP", context: ctx1) == nil)
        #expect(!StatementEngine.isDue(periodEnd: end, env: env(31, 22, 30, month: 10), context: ctx1))
        #expect(StatementEngine.isDue(periodEnd: end, env: env(1, 0, 0), context: ctx1))
        let full = try #require(try StatementEngine.generateIfDue(env: env(1, 0, 0), context: ctx1).first)
        #expect(full.periodKey == "2026-10")
        #expect(full.closedDays == 31)
        #expect(full.isFull)
        #expect(E1Test.cents(full.total) == 1500)

        // ② 23:50 没收：0:00 不打；00:20 补收最后一天 → 收摊那一下（dayClosed）就打，每天都收了 = 满。
        let (c2, ctx2) = try world()
        _ = c2
        #expect(!StatementEngine.isDue(periodEnd: end, env: env(31, 23, 50, month: 10), context: ctx2))
        #expect(try StatementEngine.generateIfDue(env: env(1, 0, 0), context: ctx2).isEmpty)
        #expect(!StatementEngine.isDue(periodEnd: end, env: env(1, 0, 0), context: ctx2))
        let late = DayClose(dayKey: "2026-10-31", closedAt: d(2026, 11, 1, 0, 20), isLate: true)
        ctx2.insert(late)
        try ctx2.save()
        StatementEngine.handle(.dayClosed(late), env: env(1, 0, 20), context: ctx2)
        let caught = try #require(StatementEngine.statement(periodKey: "2026-10", currency: "GBP", context: ctx2))
        #expect(caught.closedDays == 31)
        #expect(caught.isFull)

        // ③ 一直没收：新一期第一天 21:59 不打、22:00 打，照实没收满。
        let (c3, ctx3) = try world()
        _ = c3
        #expect(!StatementEngine.isDue(periodEnd: end, env: env(1, 21, 59), context: ctx3))
        #expect(try StatementEngine.generateIfDue(env: env(1, 21, 59), context: ctx3).isEmpty)
        #expect(StatementEngine.isDue(periodEnd: end, env: env(1, 22, 0), context: ctx3))
        let made = try StatementEngine.generateIfDue(env: env(1, 22, 0), context: ctx3)
        #expect(made.count == 1)
        #expect(made.first?.closedDays == 30)
        #expect(made.first?.isFull == false)
        // 期还没结束的那一期不打。
        #expect(try StatementEngine.generateIfDue(env: env(30, 23, 0), context: ctx3).isEmpty)
    }

    @Test func homeCurrencyAlwaysGetsOneAndCarriesTheSeals() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        // 整个 10 月在东京：只记了日元，每天都收了摊。
        E1Test.receipt(ctx, d(2026, 10, 7, 12, 30), 1180, currency: "JPY", merchant: "一兰")
        E1Test.receipt(ctx, d(2026, 10, 8, 9, 10), 1280, currency: "JPY", shop: "Travel", merchant: "JR")
        closeDays(ctx, 2026, 10, Array(1...31))
        try ctx.save()
        let env = E1Test.env(now: d(2026, 11, 24, 9, 41), firstOpenAt: d(2026, 10, 1, 10, 0))
        let made = try StatementEngine.generateIfDue(env: env, context: ctx)
        #expect(made.map(\.currencyCode) == ["GBP", "JPY"])
        let gbp = try #require(made.first)
        #expect(gbp.total == 0)
        #expect(gbp.receiptCount == 0)
        #expect(gbp.isFull)
        #expect(made[1].total == 2460)
        let awards = E1Test.awards(ctx)
        #expect(Set(awards.compactMap(\.awardKind)) == [.monthClose, .monthFull])
        #expect(awards.allSatisfy { $0.sourceID == gbp.id && $0.periodKey == "2026-10" })
        // 一点动静都没有的一期：不打。
        let (container2, ctx2) = try E1Test.store()
        _ = container2
        #expect(try StatementEngine.generateIfDue(env: env, context: ctx2).isEmpty)
        // 没开过街（firstOpenAt nil）：什么都不补。
        #expect(try StatementEngine.generateIfDue(env: E1Test.env(now: d(2026, 11, 24)), context: ctx).isEmpty)
    }

    @Test func changingTheBillingDayNeverOverlapsPrintedStatements() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        ctx.insert(MonthStatement(periodKey: "2026-10", currencyCode: "GBP", periodStart: d(2026, 10, 1, 0, 0),
                                  periodEnd: d(2026, 11, 1, 0, 0), generatedAt: d(2026, 11, 1, 4, 0), total: 100,
                                  receiptCount: 1, closedDays: 0, daysInPeriod: 31))
        E1Test.receipt(ctx, d(2026, 10, 25, 12, 0), 100)
        E1Test.receipt(ctx, d(2026, 11, 5, 12, 0), 10)      // 过渡期 11.01–11.19
        E1Test.receipt(ctx, d(2026, 11, 25, 12, 0), 20)     // 11.20 期
        try ctx.save()
        // 11.24 改成 20 号之后，到 12.21 再看：
        let env = E1Test.env(now: d(2026, 12, 21, 9, 0), billingDay: 20, firstOpenAt: d(2026, 10, 1, 10, 0))
        let made = try StatementEngine.generateIfDue(env: env, context: ctx)
        #expect(made.map(\.periodKey) == ["2026-11-01", "2026-11-20"])
        let bridge = try #require(made.first)
        #expect(bridge.periodStart == d(2026, 11, 1, 0, 0))   // 从已打的 10 月期末截起，⛔ 不从 10.20 起（会和 10 月重叠）
        #expect(bridge.periodEnd == d(2026, 11, 20, 0, 0))
        #expect(bridge.daysInPeriod == 19)
        #expect(E1Test.cents(bridge.total) == 1000)
        #expect(PeriodEngine.label(bridge.periodKey, lang: "zh-Hans") == "11.1 期")
        let next = made[1]
        #expect(next.periodStart == d(2026, 11, 20, 0, 0))
        #expect(next.periodEnd == d(2026, 12, 20, 0, 0))
        #expect(E1Test.cents(next.total) == 2000)
        #expect(StatementEngine.statement(periodKey: "2026-10", currency: "GBP", context: ctx)?.total == 100)   // 已打的一张不动
        #expect(E1Test.awards(ctx).filter { $0.awardKind == .monthClose }.count == 2)
    }

    @Test func savedWhenAGoalIsCrossedThatPeriod() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        let goal = VaultGoal(name: "日本机票", target: 1000, currencyCode: "GBP", createdAt: d(2026, 9, 1, 9, 0))
        ctx.insert(goal)
        E1Test.receipt(ctx, d(2026, 9, 10, 9, 0), 600, shop: "Bank", merchant: "日本机票", kind: .savingsDeposit, vaultGoalID: goal.id)
        E1Test.receipt(ctx, d(2026, 10, 10, 9, 0), 400, shop: "Bank", merchant: "日本机票", kind: .savingsDeposit, vaultGoalID: goal.id)
        E1Test.receipt(ctx, d(2026, 11, 10, 9, 0), 50, shop: "Bank", merchant: "日本机票", kind: .savingsDeposit, vaultGoalID: goal.id)
        try ctx.save()
        let env = E1Test.env(now: d(2026, 12, 2, 9, 0), firstOpenAt: d(2026, 9, 1, 9, 0))
        let made = try StatementEngine.generateIfDue(env: env, context: ctx)
        // 只存了钱的月份也打主币种那张（钱庄的行也是小票）；总额 0（存钱不算花掉）。
        #expect(made.map(\.periodKey) == ["2026-09", "2026-10", "2026-11"])
        #expect(made.allSatisfy { $0.total == 0 && $0.receiptCount == 0 })
        #expect(made.map(\.isSaved) == [false, true, false])      // 只有跨过目标的那一期
        #expect(E1Test.awards(ctx).filter { $0.awardKind == .monthSaved }.map(\.periodKey) == ["2026-10"])
    }

    @Test func previewOfTheCurrentPeriod() throws {
        let (container, ctx) = try E1Test.seededStore()
        _ = container
        let env = E1Test.mockupEnv()
        let before = E1Test.statements(ctx).count
        let live = StatementEngine.preview(periodKey: "2026-11", currency: "GBP", env: env, context: ctx)
        #expect(E1Test.cents(live.total) == 209779)                // 本月 £2,098
        #expect(live.receiptCount == 50)
        #expect(live.closedDays == 21)
        #expect(live.daysInPeriod == 30)
        #expect(!live.isFull)
        #expect(!live.isHeld)                                      // 看看派：没有电力
        #expect(live.powerAmount == nil)
        #expect(E1Test.statements(ctx).count == before)           // 不落库
        #expect(E1Test.awards(ctx).filter { $0.periodKey == "2026-11" }.isEmpty)   // 不发章
        try MockupFixture.seedPowerPlan(context: ctx)
        let planned = StatementEngine.preview(periodKey: "2026-11", currency: "GBP", env: env, context: ctx)
        #expect(planned.powerAmount == 1200)
        #expect(planned.isHeld)                                    // 已用 £881.80 ≤ £1,200（02 屏「剩 £318」）
    }

    @Test func linesCarryDisplayNames() throws {
        let (container, ctx) = try E1Test.seededStore()
        _ = container
        let sep = try #require(StatementEngine.statement(periodKey: "2026-09", currency: "GBP", context: ctx))
        let zh = StatementEngine.lines(sep, lang: "zh-Hans")
        #expect(zh.map(\.displayName) == ["房子", "吃饭", "日用", "买买", "出行", "咖啡", "健身", "宠物", "订阅"])
        #expect(zh.first?.shop == "Home")
        #expect(zh.first?.count == 1)
        let en = StatementEngine.lines(sep, lang: "en")
        #expect(en.prefix(3).map(\.displayName) == ["Home", "Food", "Grocery"])
        #expect(en[6].displayName == "健身")                       // 自己开的店原样
    }
}
