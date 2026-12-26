//
//  VaultEngineTests.swift
//  financeTests · v7 引擎 E3 —— 金库（43 / 44 / 46）
//
//  跑法：bash scripts/v7/test.sh financeTests/VaultEngineTests
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
@Suite(.serialized, .v7Serial)
struct VaultEngineTests {

    // MARK: - 夹具：43 屏的数（UI-SPEC §4）

    @Test func fixtureVaultNumbers() throws {
        let (container, ctx) = try E3Test.fixture()
        _ = container
        defer { StreetEvents.reset() }
        let now = MockupFixture.now
        #expect(E3Test.cents(VaultEngine.total(currency: "GBP", context: ctx)) == 215_000)
        let goals = VaultEngine.goals(context: ctx)
        #expect(goals.map(\.id) == [MockupFixture.IDs.goalJapan, MockupFixture.IDs.goalEmergency])

        // 日本机票 £800 / £1,200 · 还差 £400 · 按每月 £300 两个月到 · 13 格。
        let japan = VaultEngine.progress(goals[0], context: ctx, now: now)
        #expect(E3Test.cents(japan.have) == 80_000)
        #expect(E3Test.cents(japan.left) == 40_000)
        #expect(japan.monthsToGo == 2)
        #expect(japan.segmentsOn == 13)
        // 应急 £1,350 / £3,000 · 还差 £1,650 · 9 格。
        let emergency = VaultEngine.progress(goals[1], context: ctx, now: now)
        #expect(E3Test.cents(emergency.have) == 135_000)
        #expect(E3Test.cents(emergency.left) == 165_000)
        #expect(emergency.segmentsOn == 9)
        // ⚠️ 43 屏印「按每月 £300 · 6 个月到」；照简报的算法（最近三个月净存 £350 ÷ 3）是 15 个月 —— 偏差记在 E3-NOTES。
        #expect(emergency.monthsToGo == 15)
        #expect(E3Test.cents(VaultEngine.monthlyPace(goals[1], context: ctx, now: now)) == 11_667)

        // 本月存了 £600 · 取 £150；上月存 £300 · 取 £150；发工资后自动存 £300；想赶上再存 £400（12.15 前没有发工资日）。
        let flow = VaultEngine.monthFlow(currency: "GBP", context: ctx, now: now, billingDay: 1)
        #expect(E3Test.cents(flow.saved) == 60_000)
        #expect(E3Test.cents(flow.withdrawn) == 15_000)
        let last = VaultEngine.previousMonthFlow(currency: "GBP", context: ctx, now: now, billingDay: 1)
        #expect(E3Test.cents(last.saved) == 30_000)
        #expect(E3Test.cents(last.withdrawn) == 15_000)
        #expect(E3Test.cents(VaultEngine.autoSaveTotal(currency: "GBP", context: ctx)) == 30_000)
        #expect(E3Test.cents(VaultEngine.catchUp(goals[0], context: ctx, now: now) ?? 0) == 40_000)
        #expect(VaultEngine.catchUp(goals[1], context: ctx, now: now) == nil)      // 不急：没有截止日
        #expect(VaultEngine.rows(currency: "GBP", context: ctx, now: now, billingDay: 1).count == 3)
    }

    // MARK: - 存 / 取

    @Test func saveAndWithdrawPrintVaultReceipts() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        let stamps = FakeStamps()
        defer { StreetEvents.reset() }
        let now = E3Test.date(2026, 11, 24, 9, 41)
        let add = try VaultEngine.addGoal(name: "换电脑", target: 1500, currency: "GBP", deadline: nil,
                                          autoSaveAmount: 200, context: ctx, now: now)
        #expect(add.changeKind == .addGoal)
        let goal = try #require(VaultEngine.goals(context: ctx).first)
        #expect(add.entityIDs == [goal.id])
        #expect(goal.autoSaveAmount == 200)
        // 46 屏「按每月 £200，8 个月到」。
        #expect(VaultEngine.monthsToGo(left: goal.target, perMonth: 200, code: "GBP") == 8)

        let saved = try VaultEngine.save(goalID: goal.id, amount: 200, note: "省下的外卖钱", context: ctx, now: now)
        #expect(saved.changeKind == .vaultSave)
        let row = try #require(E3Test.transactions(ctx).first)
        #expect(E3Test.cents(row.amount) == 20_000)
        #expect(row.kind == .savingsDeposit)
        #expect(row.vaultGoalID == goal.id)
        #expect(row.category == DefaultShops.bankCategoryName)
        #expect(row.merchant == "换电脑")
        #expect(row.note == "省下的外卖钱")
        #expect(!row.countsTowardSpending)
        #expect(saved.awardIDs.count == 2)                       // 一枚章 + 写了一句那一枚
        #expect(stamps.written == [row.id])
        #expect(E3Test.shopCount(ctx) == 9)

        let took = try VaultEngine.withdraw(goalID: goal.id, amount: 50, context: ctx, now: now)
        #expect(took.changeKind == .vaultWithdraw)
        #expect(E3Test.cents(VaultEngine.have(goal, context: ctx)) == 15_000)
        #expect(E3Test.transactions(ctx).contains { E3Test.cents($0.amount) == -5_000 && $0.vaultGoalID == goal.id })
        #expect(throws: VaultEngine.Refusal.insufficientFunds) {
            try VaultEngine.withdraw(goalID: goal.id, amount: 500, context: ctx, now: now)
        }
        #expect(throws: VaultEngine.Refusal.noSuchGoal) {
            try VaultEngine.save(goalID: UUID(), amount: 1, context: ctx, now: now)
        }
        // 撤销取钱：那张没了。
        try FakeUndo.apply(took, context: ctx)
        #expect(E3Test.cents(VaultEngine.have(goal, context: ctx)) == 20_000)
    }

    @Test func reachingTheTargetMarksCompletedAndUndoClearsIt() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        _ = FakeStamps()
        defer { StreetEvents.reset() }
        let now = E3Test.date(2026, 11, 24, 9, 41)
        try VaultEngine.addGoal(name: "耳机", target: 300, currency: "GBP", context: ctx, now: now)
        let goal = try #require(VaultEngine.goals(context: ctx).first)
        try VaultEngine.save(goalID: goal.id, amount: 100, context: ctx, now: now)
        #expect(goal.completedAt == nil)
        let full = try VaultEngine.save(goalID: goal.id, amount: 200, context: ctx, now: now)
        #expect(goal.completedAt == now)
        #expect(VaultEngine.progress(goal, context: ctx, now: now).segmentsOn == 20)
        #expect(VaultEngine.progress(goal, context: ctx, now: now).monthsToGo == 0)
        #expect(E3Test.opNames(full) == ["deleteTransaction", "patchVaultGoal", "revokeAwards"])
        try FakeUndo.apply(full, context: ctx)
        #expect(goal.completedAt == nil)
        #expect(E3Test.cents(VaultEngine.have(goal, context: ctx)) == 10_000)
        // 取出来不撤「存到了」（已经达成的事）。
        try VaultEngine.save(goalID: goal.id, amount: 200, context: ctx, now: now)
        try VaultEngine.withdraw(goalID: goal.id, amount: 300, context: ctx, now: now)
        #expect(goal.completedAt == now)
    }

    // MARK: - 改 / 删目标

    @Test func editAndDeleteGoalsAreUndoable() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        let now = E3Test.date(2026, 11, 24, 9, 41)
        try VaultEngine.addGoal(name: "旅行", target: 500, currency: "GBP", context: ctx, now: now)
        try VaultEngine.addGoal(name: "应急", target: 3000, currency: "GBP", context: ctx, now: now)
        let goals = VaultEngine.goals(context: ctx)
        #expect(goals.map(\.name) == ["旅行", "应急"])
        #expect(goals.map(\.sortOrder) == [0, 1])
        let trip = goals[0]
        try VaultEngine.save(goalID: trip.id, amount: 400, context: ctx, now: now)

        // 金额调到 400 ⇒ 存够了 ⇒ 标上；再调回 600 ⇒ 摘掉。
        let edit = try VaultEngine.editGoal(trip, name: "旅行 · 里斯本", target: 400, deadline: E3Test.date(2027, 3, 1),
                                            autoSaveAmount: 0, context: ctx, now: now)
        #expect(edit.changeKind == .editGoal)
        #expect(trip.completedAt == now)
        #expect(trip.autoSaveAmount == nil)
        try VaultEngine.editGoal(trip, name: "旅行 · 里斯本", target: 600, deadline: nil, autoSaveAmount: 100,
                                 context: ctx, now: now)
        #expect(trip.completedAt == nil)
        try FakeUndo.apply(edit, context: ctx)
        #expect(trip.name == "旅行")
        #expect(trip.target == 500)

        // 删目标：钱（存取小票）一张不动，金库总数不变；撤销整条回来。
        let deleted = try VaultEngine.deleteGoal(trip, context: ctx)
        #expect(deleted.changeKind == .deleteGoal)
        #expect(VaultEngine.goals(context: ctx).map(\.name) == ["应急"])
        #expect(E3Test.cents(VaultEngine.total(currency: "GBP", context: ctx)) == 40_000)
        try FakeUndo.apply(deleted, context: ctx)
        #expect(VaultEngine.goals(context: ctx).map(\.name) == ["旅行", "应急"])
        let back = try #require(VaultEngine.goals(context: ctx).first)
        #expect(E3Test.cents(VaultEngine.have(back, context: ctx)) == 40_000)
        #expect(throws: VaultEngine.Refusal.invalidTarget) {
            try VaultEngine.addGoal(name: "零", target: 0, currency: "GBP", context: ctx, now: now)
        }
    }
}
