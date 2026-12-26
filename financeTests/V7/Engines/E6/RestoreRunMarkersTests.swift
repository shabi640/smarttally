//
//  RestoreRunMarkersTests.swift
//  financeTests · v7 引擎 E6：换了整本账 / 重建之后，忘掉三个「这一周 / 这一期已经跑过」的设备记号（`ExportEngine.forgetRunMarkers`）
//
//  毛病：三个记号存在 UserDefaults 里、不在备份里，记的是上一本账的事 —— 换进一本更旧的账之后，维护照记号以为「这一周的告示出过了」「这一期的电力查过了」就不补。
//    · `StreetSettings.lastBoardWeekKey`（`BulletinEngine.refreshIfNeeded`：记号 == 这一周就 return，不看库里有没有）
//    · `PowerEngine.lastRenewCheckAt`（`renewIfNeeded`：记号 ≥ 本期期首就 nil）
//    · `BulletinEngine.aiWeekDefaultsKey`（`aiTask`：库里没有这一周的 AI 题、记号 == 这一周也不出）
//  修法：`restoreVerified` 在 save 成功之后清掉它们。这里钉的是**先决条件**：清了之后维护再跑，不会多出东西 ——
//    · 告示：① 换进来的账已经有这一周的一批 ⇒ 不重复出（张数、id 都不变）；② 换进来的账只有上一周的 ⇒ 出这一周的；
//    · 电力：① 换进来的账已经是本期续好的计划 ⇒ 不重复续；② 只有上一期的 ⇒ 续出本期（再调一次不重复）；③ 最近一条是撤掉的 ⇒ 仍不续；
//    · AI 题：① 这一周的 AI 题已经在库里 ⇒ 原样返回（不问模型、不重复出）；② 不在库里、上周有只有金额的小票 ⇒ 出一条（再调同一条）；
//    · 重建那条路（`postsEvents: false`）也清；换不进去（坏备份）时一个记号都不动。
//  记号一律用真的那一份（`StreetSettings` / `PowerEngine` / App Group defaults），测前存下、测完放回；时间钉在 2026-12-09 周三（W50，上一周 11.30 – 12.06）。
//  跑法：`bash scripts/v7/test.sh financeTests/RestoreRunMarkersTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.serialized, .v7Serial)
@MainActor
struct RestoreRunMarkersTests {

    /// 测前存下真的记号和结账日，测完放回。
    private struct Saved {
        let board = StreetSettings.lastBoardWeekKey
        let power = PowerEngine.lastRenewCheckAt
        let ai = StreetSettings.defaults.string(forKey: BulletinEngine.aiWeekDefaultsKey)
        let billingDay = StreetSettings.billingDay

        func putBack() {
            StreetSettings.lastBoardWeekKey = board
            PowerEngine.lastRenewCheckAt = power
            if let ai {
                StreetSettings.defaults.set(ai, forKey: BulletinEngine.aiWeekDefaultsKey)
            } else {
                StreetSettings.defaults.removeObject(forKey: BulletinEngine.aiWeekDefaultsKey)
            }
            StreetSettings.billingDay = billingDay
        }
    }

    private let wed = E4Test.date(2026, 12, 9, 10)          // W50
    private let lastWeekWed = E4Test.date(2026, 12, 2, 10)  // W49
    private var wk: String { StreetClock.weekKey(wed) }

    /// 备份那本账 + 手机上的账，各一份全新的内存库；事件总线清空（不让别的引擎的处理器掺进来）。
    private func worlds() throws -> (ModelContainer, ModelContext, ModelContainer, ModelContext) {
        let (c1, backupCtx) = try E4Test.store()
        let (c2, phoneCtx) = try E4Test.store()
        StreetEvents.reset()
        StreetSettings.billingDay = 1
        return (c1, backupCtx, c2, phoneCtx)
    }

    private func aiTasks(_ ctx: ModelContext) -> [BulletinTask] { E4Test.tasks(ctx).filter(\.isAI) }

    private func plans(_ ctx: ModelContext) -> [PowerPlan] { (try? ctx.fetch(FetchDescriptor<PowerPlan>())) ?? [] }

    // MARK: - 告示

    @Test func aBackupThatAlreadyHasThisWeeksBoardIsNotDoubled() throws {
        let saved = Saved(); defer { saved.putBack(); StreetEvents.reset() }
        let (c1, backupCtx, c2, phoneCtx) = try worlds()
        _ = (c1, c2)
        // 备份那本账：这一周的一批已经出过（记号放在内存里，不碰真的）。
        #expect(try BulletinEngine.refreshIfNeeded(context: backupCtx, env: E4Test.env(now: wed, keys: E4Test.Keys())))
        let data = try ExportEngine.backupJSON(context: backupCtx)
        let backupIDs = Set(E4Test.tasks(backupCtx).map(\.id))
        #expect(backupIDs.count == 2)

        // 手机上：这一周也出过，真的记号记着。
        StreetSettings.lastBoardWeekKey = wk
        _ = try ImportEngine.importBackup(data, context: phoneCtx)
        #expect(StreetSettings.lastBoardWeekKey == nil)                  // 换了账本就忘掉

        let made = try BulletinEngine.refreshIfNeeded(context: phoneCtx, env: BulletinEngine.Env.current.at(wed))
        #expect(!made)                                                   // 库里已经有这一周的，不重复出
        #expect(Set(E4Test.tasks(phoneCtx).map(\.id)) == backupIDs)
        #expect(E4Test.tasks(phoneCtx).filter { $0.weekKey == wk }.count == 2)
        #expect(StreetSettings.lastBoardWeekKey == wk)                   // 引擎自己又记上了
    }

    @Test func anOlderBackupGetsThisWeeksBoard() throws {
        let saved = Saved(); defer { saved.putBack(); StreetEvents.reset() }
        let (c1, backupCtx, c2, phoneCtx) = try worlds()
        _ = (c1, c2)
        // 备份那本账：只有上一周的一批。
        #expect(try BulletinEngine.refreshIfNeeded(context: backupCtx, env: E4Test.env(now: lastWeekWed, keys: E4Test.Keys())))
        let data = try ExportEngine.backupJSON(context: backupCtx)

        // 手机上：这一周出过一批（换账本会把它清掉），真的记号记着 —— 不清的话维护不会补。
        #expect(try BulletinEngine.refreshIfNeeded(context: phoneCtx, env: E4Test.env(now: wed, keys: E4Test.Keys())))
        #expect(E4Test.tasks(phoneCtx).filter { $0.weekKey == wk }.count == 2)
        StreetSettings.lastBoardWeekKey = wk
        _ = try ImportEngine.importBackup(data, context: phoneCtx)
        #expect(E4Test.tasks(phoneCtx).filter { $0.weekKey == wk }.isEmpty)
        #expect(StreetSettings.lastBoardWeekKey == nil)

        let made = try BulletinEngine.refreshIfNeeded(context: phoneCtx, env: BulletinEngine.Env.current.at(wed))
        #expect(made)
        #expect(E4Test.tasks(phoneCtx).filter { $0.weekKey == wk }.count == 2)
        #expect(E4Test.tasks(phoneCtx).count == 4)                       // 上一周 2 + 这一周 2
        // 再调一次：不重复。
        #expect(try BulletinEngine.refreshIfNeeded(context: phoneCtx, env: BulletinEngine.Env.current.at(wed)) == false)
        #expect(E4Test.tasks(phoneCtx).count == 4)
    }

    // MARK: - 电力

    private func powerWorld(backupPlans: (ModelContext, E2BillingPeriod.Period, E2BillingPeriod.Period) -> Void) throws
        -> (ModelContext, ModelContainer, ModelContainer, E2BillingPeriod.Period) {
        let (c1, backupCtx, c2, phoneCtx) = try worlds()
        let current = E2BillingPeriod.period(containing: wed, billingDay: 1)
        let previous = E2BillingPeriod.period(containing: E4Test.date(2026, 11, 9, 9), billingDay: 1)
        backupPlans(backupCtx, previous, current)
        try backupCtx.save()
        let data = try ExportEngine.backupJSON(context: backupCtx)
        PowerEngine.lastRenewCheckAt = wed                                // 手机上这一期已经查过
        _ = try ImportEngine.importBackup(data, context: phoneCtx)
        #expect(PowerEngine.lastRenewCheckAt == nil)                     // 换了账本就忘掉
        return (phoneCtx, c1, c2, current)
    }

    @Test func aBackupThatAlreadyRenewedThisPeriodIsNotRenewedAgain() throws {
        let saved = Saved(); defer { saved.putBack(); StreetEvents.reset() }
        let (phoneCtx, c1, c2, _) = try powerWorld { ctx, previous, current in
            ctx.insert(PowerPlan(periodKey: previous.key, currencyCode: "GBP", amount: 1200,
                                 setAt: E4Test.date(2026, 11, 9, 9), setBy: PowerPlan.setByMe))
            ctx.insert(PowerPlan(periodKey: current.key, currencyCode: "GBP", amount: 1200,
                                 setAt: E4Test.date(2026, 12, 1, 9), setBy: PowerEngine.setByAuto))
        }
        _ = (c1, c2)
        let before = Set(plans(phoneCtx).map(\.id))
        #expect(before.count == 2)
        #expect(try PowerEngine.renewIfNeeded(context: phoneCtx, now: wed, fixtureMode: false) == nil)
        #expect(Set(plans(phoneCtx).map(\.id)) == before)                // 一条都没多
        #expect(PowerEngine.lastRenewCheckAt == wed)                     // 引擎自己又记上了
    }

    @Test func aBackupWithOnlyThePreviousPeriodRenewsOnce() throws {
        let saved = Saved(); defer { saved.putBack(); StreetEvents.reset() }
        let (phoneCtx, c1, c2, current) = try powerWorld { ctx, previous, _ in
            ctx.insert(PowerPlan(periodKey: previous.key, currencyCode: "GBP", amount: 1200,
                                 setAt: E4Test.date(2026, 11, 9, 9), setBy: PowerPlan.setByMe))
        }
        _ = (c1, c2)
        let row = try #require(try PowerEngine.renewIfNeeded(context: phoneCtx, now: wed, fixtureMode: false))
        #expect(row.periodKey == current.key)
        #expect(row.amount == 1200)
        #expect(row.setBy == PowerEngine.setByAuto)
        #expect(plans(phoneCtx).count == 2)
        // 再调一次：不重复续。
        #expect(try PowerEngine.renewIfNeeded(context: phoneCtx, now: wed, fixtureMode: false) == nil)
        #expect(plans(phoneCtx).count == 2)
    }

    @Test func aRemovedLatestPlanStaysRemoved() throws {
        let saved = Saved(); defer { saved.putBack(); StreetEvents.reset() }
        let (phoneCtx, c1, c2, current) = try powerWorld { ctx, previous, _ in
            let plan = PowerPlan(periodKey: previous.key, currencyCode: "GBP", amount: 1200,
                                 setAt: E4Test.date(2026, 11, 9, 9), setBy: PowerPlan.setByMe)
            plan.removedAt = E4Test.date(2026, 11, 20, 9)                // 用户撤了电力 = 回到看看派
            ctx.insert(plan)
        }
        _ = (c1, c2)
        #expect(try PowerEngine.renewIfNeeded(context: phoneCtx, now: wed, fixtureMode: false) == nil)
        #expect(PowerEngine.plans(periodKey: current.key, context: phoneCtx).isEmpty)
        #expect(plans(phoneCtx).count == 1)
    }

    // MARK: - 告示的 AI 题

    /// 备份那本账里：上一周有两张只有金额的小票（AI 题的数据）。
    private func putPlacelessReceipts(_ ctx: ModelContext) throws {
        E4Test.receipt(ctx, E4Test.date(2026, 12, 2, 12), merchant: "")
        E4Test.receipt(ctx, E4Test.date(2026, 12, 3, 12), merchant: "  ")
        try ctx.save()
    }

    /// 真的记号 + 模型「可用」、理由落模板（记模型被问了几次）。
    private func aiEnv(calls: Box<Int>) -> BulletinEngine.Env {
        var env = BulletinEngine.Env.current.at(wed)
        env.modelAvailable = { true }
        env.phrase = { _, _ in calls.value += 1; return nil }
        return env
    }

    private final class Box<T> { var value: T; init(_ v: T) { value = v } }

    @Test func thisWeeksAITaskAlreadyInTheBackupIsReturnedAsIs() async throws {
        let saved = Saved(); defer { saved.putBack(); StreetEvents.reset() }
        let (c1, backupCtx, c2, phoneCtx) = try worlds()
        _ = (c1, c2)
        try putPlacelessReceipts(backupCtx)
        let keys = E4Test.Keys()
        let made = try #require(await BulletinEngine.aiTask(context: backupCtx, env: E4Test.env(now: wed, keys: keys, model: true)))
        let data = try ExportEngine.backupJSON(context: backupCtx)

        StreetSettings.defaults.set(wk, forKey: BulletinEngine.aiWeekDefaultsKey)     // 手机上这一周也出过
        _ = try ImportEngine.importBackup(data, context: phoneCtx)
        #expect(StreetSettings.defaults.string(forKey: BulletinEngine.aiWeekDefaultsKey) == nil)

        let calls = Box(0)
        let again = try #require(await BulletinEngine.aiTask(context: phoneCtx, env: aiEnv(calls: calls)))
        #expect(again.id == made.id)                                     // 库里已经有 ⇒ 原样返回
        #expect(calls.value == 0)                                        // 不问模型
        #expect(aiTasks(phoneCtx).count == 1)                            // 不重复出
    }

    @Test func aBackupWithoutThisWeeksAITaskGetsOneOnce() async throws {
        let saved = Saved(); defer { saved.putBack(); StreetEvents.reset() }
        let (c1, backupCtx, c2, phoneCtx) = try worlds()
        _ = (c1, c2)
        try putPlacelessReceipts(backupCtx)
        let data = try ExportEngine.backupJSON(context: backupCtx)
        #expect(aiTasks(backupCtx).isEmpty)

        StreetSettings.defaults.set(wk, forKey: BulletinEngine.aiWeekDefaultsKey)     // 手机上这一周出过（又撕了）
        _ = try ImportEngine.importBackup(data, context: phoneCtx)
        #expect(aiTasks(phoneCtx).isEmpty)

        let calls = Box(0)
        let task = try #require(await BulletinEngine.aiTask(context: phoneCtx, env: aiEnv(calls: calls)))
        #expect(task.isAI)
        #expect(task.weekKey == wk)
        #expect(task.goal == 2)
        #expect(calls.value == 1)
        #expect(StreetSettings.defaults.string(forKey: BulletinEngine.aiWeekDefaultsKey) == wk)   // 引擎自己又记上了
        // 再调：同一条，不再问模型。
        let again = try #require(await BulletinEngine.aiTask(context: phoneCtx, env: aiEnv(calls: calls)))
        #expect(again.id == task.id)
        #expect(calls.value == 1)
        #expect(aiTasks(phoneCtx).count == 1)
    }

    // MARK: - 两条路都清 / 失败不清

    @Test func theRebuildPathClearsThemToo() throws {
        let saved = Saved(); defer { saved.putBack(); StreetEvents.reset() }
        let (c1, backupCtx, c2, phoneCtx) = try worlds()
        _ = (c1, c2)
        let data = try ExportEngine.backupJSON(context: backupCtx)
        StreetSettings.lastBoardWeekKey = wk
        PowerEngine.lastRenewCheckAt = wed
        StreetSettings.defaults.set(wk, forKey: BulletinEngine.aiWeekDefaultsKey)
        // `LedgerRestore.rebuild` 用的就是这一个口子（`postsEvents: false`）。
        _ = try ExportEngine.restoreVerified(try ExportEngine.decodeBackup(data), context: phoneCtx, postsEvents: false)
        #expect(StreetSettings.lastBoardWeekKey == nil)
        #expect(PowerEngine.lastRenewCheckAt == nil)
        #expect(StreetSettings.defaults.string(forKey: BulletinEngine.aiWeekDefaultsKey) == nil)
    }

    @Test func aBackupThatCannotBeRestoredLeavesTheMarkersAlone() throws {
        let saved = Saved(); defer { saved.putBack(); StreetEvents.reset() }
        let (c1, _, c2, phoneCtx) = try worlds()
        _ = (c1, c2)
        StreetSettings.lastBoardWeekKey = wk
        PowerEngine.lastRenewCheckAt = wed
        StreetSettings.defaults.set(wk, forKey: BulletinEngine.aiWeekDefaultsKey)
        #expect(throws: ImportEngine.Failure.self) {
            _ = try ImportEngine.importBackup(Data("not a backup".utf8), context: phoneCtx)
        }
        #expect(StreetSettings.lastBoardWeekKey == wk)
        #expect(PowerEngine.lastRenewCheckAt == wed)
        #expect(StreetSettings.defaults.string(forKey: BulletinEngine.aiWeekDefaultsKey) == wk)
    }
}
