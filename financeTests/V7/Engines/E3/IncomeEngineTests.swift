//
//  IncomeEngineTests.swift
//  financeTests · v7 引擎 E3 —— 进账与发工资（42 / 45）
//
//  跑法：bash scripts/v7/test.sh financeTests/IncomeEngineTests
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
@Suite(.serialized, .v7Serial)
struct IncomeEngineTests {

    private func goal(_ ctx: ModelContext, _ name: String, target: Double, auto: Double?,
                      currency: String = "GBP", have: Double = 0) throws -> VaultGoal {
        let g = VaultGoal(name: name, target: target, currencyCode: currency, autoSaveAmount: auto,
                          createdAt: E3Test.date(2026, 9, 1, 9, 0))
        ctx.insert(g)
        if have != 0 {
            _ = try VaultEngine.insertDeposit(goal: g, amount: have, date: E3Test.date(2026, 10, 1, 9, 0),
                                              source: ReceiptSource.manual, note: nil, context: ctx,
                                              now: E3Test.date(2026, 10, 1, 9, 0))
        }
        try ctx.save()
        return g
    }

    @Test func addingIncomeWritesANegativeReceiptInTheBank() throws {
        try E3Test.withNaturalMonth {
            let (container, ctx) = try E3Test.storeWithShops()
            _ = container
            let stamps = FakeStamps()
            defer { StreetEvents.reset() }
            let at = E3Test.date(2026, 11, 10, 18, 20)
            let record = try IncomeEngine.add(source: .transfer, amount: 200, from: "妈妈", date: at,
                                              repeatMonthly: false, currency: "GBP", note: "生日快乐",
                                              context: ctx, now: at)
            #expect(record.changeKind == .addIncome)
            #expect(record.changeActor == .me)
            let tx = try #require(E3Test.transactions(ctx).first)
            #expect(E3Test.cents(tx.amount) == -20000)              // 钱进来 = 负数（屏上印绿色 +）
            #expect(tx.kind == .income)
            #expect(tx.category == IncomeSource.transfer.rawValue)  // 来源键，⛔ 不是店
            #expect(tx.merchant == "妈妈")
            #expect(tx.note == "生日快乐")
            #expect(tx.source == ReceiptSource.manual)
            #expect(!tx.countsTowardSpending)
            #expect(E3Test.shopCount(ctx) == 9)                     // 没多出一家叫 transfer 的店
            #expect(record.awardIDs.count == 2)                     // 一枚章 + 写了一句（「生日快乐」）那一枚
            #expect(stamps.written == [tx.id])
            #expect(E3Test.cents(IncomeEngine.monthIncome(currency: "GBP", context: ctx,
                                                          now: E3Test.date(2026, 11, 24), billingDay: 1)) == 20000)
            #expect(IncomeEngine.rows(currency: "GBP", context: ctx, now: E3Test.date(2026, 11, 24), billingDay: 1).count == 1)
            // 撤销 = 删掉那张 + 收章。
            try FakeUndo.apply(record, context: ctx)
            #expect(E3Test.transactions(ctx).isEmpty)
            #expect(E3Test.awards(ctx).allSatisfy { $0.revokedAt != nil })
        }
    }

    @Test func repeatMonthlyAddsAFixedIncomeTemplate() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        let at = E3Test.date(2026, 11, 20, 8, 0)
        let record = try IncomeEngine.add(source: .salary, amount: 3200, from: "公司", date: at, repeatMonthly: true,
                                          currency: "GBP", context: ctx, now: at)
        let tpl = try #require(E3Test.templates(ctx).first)
        #expect(BillsEngine.isIncome(tpl))
        #expect(E3Test.cents(tpl.amount) == -320000)
        #expect(tpl.categoryName == IncomeSource.salary.rawValue)
        #expect(tpl.anchorDay == 20)
        #expect(tpl.nextDueDate == E3Test.date(2026, 12, 20, 6, 0))    // 从明天起第一个 20 号 ⇒ 12.20
        #expect(!tpl.askFirst)
        #expect(record.entityIDs.contains(tpl.id))
        #expect(E3Test.opNames(record).contains("deleteTemplate"))
        #expect(IncomeEngine.nextPayday(context: ctx) == E3Test.date(2026, 12, 20, 6, 0))
        // 撤销：进账和模板一起没了。
        try FakeUndo.apply(record, context: ctx)
        #expect(E3Test.templates(ctx).isEmpty)
        #expect(E3Test.transactions(ctx).isEmpty)
    }

    @Test func paydayFromTheTemplateAutoSavesIntoGoals() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        let stamps = FakeStamps()
        defer { StreetEvents.reset() }
        let savedPayday = StreetSettings.lastPaydayAt
        StreetSettings.lastPaydayAt = nil                         // 这一格只往后挪、存在 App Group 里：先清掉上一趟留下的
        defer { StreetSettings.lastPaydayAt = savedPayday }
        let japan = try goal(ctx, "日本机票", target: 1200, auto: 300, have: 800)
        _ = try goal(ctx, "应急", target: 3000, auto: nil, have: 1350)
        _ = try goal(ctx, "Euro trip", target: 900, auto: 200, currency: "EUR")      // 别的币种：不动
        let salary = RecurringTemplate(merchant: "公司", amount: -3200, currency: "GBP",
                                       categoryName: IncomeSource.salary.rawValue,
                                       period: RecurringTemplate.periodMonthly,
                                       nextDueDate: E3Test.date(2026, 12, 20, 8, 0), anchorDay: 20,
                                       entryKind: LedgerEntryKind.income.rawValue)
        ctx.insert(salary)
        try ctx.save()

        let records = try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 12, 20, 9, 0))
        #expect(records.count == 1)
        let record = try #require(records.first)
        #expect(record.changeKind == .addIncome)
        #expect(record.changeActor == .auto)
        #expect(record.titleZh.contains("存"))
        let income = try #require(E3Test.transactions(ctx).first { $0.kind == .income })
        #expect(E3Test.cents(income.amount) == -320000)
        #expect(income.source == ReceiptSource.bill)
        #expect(income.date == E3Test.date(2026, 12, 20, 8, 0))
        #expect(income.category == IncomeSource.salary.rawValue)
        let save = try #require(E3Test.transactions(ctx).first { $0.source == ReceiptSource.autoSave })
        #expect(E3Test.cents(save.amount) == 30000)
        #expect(save.kind == .savingsDeposit)
        #expect(save.vaultGoalID == japan.id)
        #expect(save.category == DefaultShops.bankCategoryName)
        #expect(save.merchant == "日本机票")
        #expect(save.date == E3Test.date(2026, 12, 20, 8, 1))
        #expect(record.entityIDs.contains(income.id))
        #expect(record.entityIDs.contains(save.id))
        #expect(record.awardIDs.count == 2)                       // 工资一张、自动存一张，都盖章
        #expect(Set(stamps.written) == Set([income.id, save.id]))
        #expect(E3Test.cents(VaultEngine.have(japan, context: ctx)) == 110_000)
        #expect(StreetSettings.lastPaydayAt == E3Test.date(2026, 12, 20, 8, 0))
        #expect(salary.nextDueDate == E3Test.date(2027, 1, 20, 8, 0))
        #expect(japan.completedAt == nil)

        // 下一次发工资：只差 £100 ⇒ 存 £100（不超存），存满了 ⇒ completedAt。
        let next = try #require(try BillsEngine.runDue(context: ctx, now: E3Test.date(2027, 1, 20, 9, 0)).first)
        #expect(E3Test.cents(VaultEngine.have(japan, context: ctx)) == 120_000)
        #expect(japan.completedAt == E3Test.date(2027, 1, 20, 9, 0))
        #expect(E3Test.opNames(next).contains("patchVaultGoal"))
        // 撤销那一次：自动存的那张、工资那张都没了，存满标记摘掉。
        try FakeUndo.apply(next, context: ctx)
        #expect(E3Test.cents(VaultEngine.have(japan, context: ctx)) == 110_000)
        #expect(japan.completedAt == nil)
        #expect(salary.nextDueDate == E3Test.date(2027, 1, 20, 8, 0))
        // 再下一次：目标存满的不再自动存（先手动存满）。
        try VaultEngine.save(goalID: japan.id, amount: 100, context: ctx, now: E3Test.date(2027, 1, 21, 9, 0))
        let rows = try IncomeEngine.paydayArrived(income, context: ctx, now: E3Test.date(2027, 1, 22, 9, 0))
        #expect(rows.isEmpty)
    }

    @Test func onlySalaryTriggersTheAutoSave() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        let japan = try goal(ctx, "日本机票", target: 1200, auto: 300)
        let at = E3Test.date(2026, 11, 3, 6, 0)
        try IncomeEngine.add(source: .interest, amount: 4.20, from: "Monzo · 活期", date: at, repeatMonthly: false,
                             currency: "GBP", context: ctx, now: at)
        #expect(VaultEngine.have(japan, context: ctx) == 0)
        // 手记一笔工资 = 发工资：照样自动存。
        let payday = E3Test.date(2026, 11, 20, 8, 0)
        let record = try IncomeEngine.add(source: .salary, amount: 3200, from: "公司", date: payday,
                                          repeatMonthly: false, currency: "GBP", context: ctx, now: payday)
        #expect(E3Test.cents(VaultEngine.have(japan, context: ctx)) == 30000)
        #expect(record.titleEn.contains("saved"))
        // 单独调 paydayArrived（别的路记下的工资）：自己记一条 vaultSave 回执。
        let salary = try #require(E3Test.transactions(ctx).first { IncomeEngine.isSalary($0) })
        let extra = try IncomeEngine.paydayArrived(salary, context: ctx, now: payday)
        #expect(extra.count == 1)
        #expect(HistoryEngine.recent(limit: 1, context: ctx).first?.changeKind == .vaultSave)
    }

    @Test func fixtureIncomeNumbers() throws {
        let (container, ctx) = try E3Test.fixture()
        _ = container
        defer { StreetEvents.reset() }
        // 42 屏：本月 £3,404.20 · 3 张（工资 · 转账 · 利息），上月 £3,204，下一张 12.20。
        #expect(E3Test.cents(IncomeEngine.monthIncome(currency: "GBP", context: ctx, now: MockupFixture.now,
                                                      billingDay: 1)) == 340_420)
        #expect(E3Test.cents(IncomeEngine.previousMonthIncome(currency: "GBP", context: ctx, now: MockupFixture.now,
                                                              billingDay: 1)) == 320_400)
        let rows = IncomeEngine.rows(currency: "GBP", context: ctx, now: MockupFixture.now, billingDay: 1)
        #expect(rows.map(\.id) == [MockupFixture.IDs.incomeSalaryNov, MockupFixture.IDs.incomeTransferMum,
                                   MockupFixture.IDs.incomeInterestNov])
        #expect(IncomeEngine.nextPayday(context: ctx) == E3Test.date(2026, 12, 20, 8, 0))
        #expect(IncomeEngine.fixedIncome(context: ctx).map(\.id) == [MockupFixture.IDs.incomeSalaryTemplate])
        // 结账日 20 号：本期（11.20 起）只有工资那一张。
        #expect(E3Test.cents(IncomeEngine.monthIncome(currency: "GBP", context: ctx, now: MockupFixture.now,
                                                      billingDay: 20)) == 320_000)
    }
}
