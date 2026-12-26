//
//  DayCloseEngineTests.swift
//  financeTests · v7 引擎 E1 —— 收摊：0 张有封、按币种合计、补收 isLate、过了 0 点就是补收（F1）、重复收摊报错、四态、22:00、本期几天、电力剩多少、重开
//
//  跑法：`bash scripts/v7/test.sh financeTests/DayCloseEngineTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite("DayCloseEngine 收摊", .v7Serial)
struct DayCloseEngineTests {

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        E1Test.date(y, m, day, h, min)
    }

    @Test func zeroReceiptDayStillGetsOneSeal() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        let env = E1Test.env(now: d(2026, 11, 9, 22, 30))
        #expect(DayCloseEngine.canClose(dayKey: "2026-11-09", env: env, context: ctx))
        let (slip, seal) = try DayCloseEngine.close(dayKey: "2026-11-09", env: env, context: ctx)
        #expect(slip.receiptCount == 0)
        #expect(slip.totals.isEmpty)
        #expect(!slip.isLate)
        #expect(slip.closedAt == env.now)
        #expect(slip.powerLeft == nil)                                   // 没设电力
        #expect(slip.sealAwardID == seal.id)
        #expect(seal.awardKind == .seal)
        #expect(seal.dayKey == "2026-11-09")
        #expect(seal.sourceID == slip.id)
        #expect(StampEngine.sealCount(context: ctx) == 1)                // 封一样一个，不多给
        #expect(StampEngine.stampCount(context: ctx) == 0)
        #expect(!DayCloseEngine.canClose(dayKey: "2026-11-09", env: env, context: ctx))
        let record = try #require(E1Test.records(ctx).last)
        #expect(record.changeKind == .closeDay)
        #expect(record.changeActor == .me)
        #expect(record.undoable)
        #expect(record.titleZh.hasPrefix("收摊 11.9 · 0 张 · "))
        #expect(record.titleEn.hasPrefix("Closed up 9 Nov · 0 receipts · "))
        #expect(record.entityIDs == [slip.id])
        #expect(record.awardIDs == [seal.id])
        let ops = try #require(record.undoPlan?.ops)
        #expect(ops.count == 2)
        if case .deleteDayClose(let key) = ops[0] { #expect(key == "2026-11-09") } else { Issue.record("第一步不是 deleteDayClose") }
        if case .revokeAwards(let ids) = ops[1] { #expect(ids == [seal.id]) } else { Issue.record("第二步不是 revokeAwards") }
    }

    @Test func totalsPerCurrencyOnlySpendingReceipts() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        let day = (2026, 10, 7)
        E1Test.receipt(ctx, d(day.0, day.1, day.2, 8, 12), 4.60, shop: "Coffee")
        E1Test.receipt(ctx, d(day.0, day.1, day.2, 12, 40), 38.20, shop: "Grocery")
        E1Test.receipt(ctx, d(day.0, day.1, day.2, 12, 30), 1180, currency: "JPY", merchant: "一兰")
        E1Test.receipt(ctx, d(day.0, day.1, day.2, 18, 0), 200, shop: "Bank", merchant: "小李", kind: .loanOut)
        E1Test.receipt(ctx, d(day.0, day.1, day.2, 8, 0), -3200, shop: "salary", merchant: "公司", kind: .income)
        E1Test.receipt(ctx, d(day.0, day.1, day.2 + 1, 0, 0), 99)                       // 第二天 00:00：不算这一天
        try ctx.save()
        let env = E1Test.env(now: d(day.0, day.1, day.2, 22, 5))
        let (slip, _) = try DayCloseEngine.close(dayKey: "2026-10-07", env: env, context: ctx)
        #expect(slip.receiptCount == 3)                                                 // 借出 / 进账不是「花掉」的小票
        #expect(slip.totals.map(\.currency) == ["GBP", "JPY"])                          // 主币种在前，⛔ 不跨币种相加
        #expect(E1Test.cents(slip.totals[0].total) == 4280)
        #expect(slip.totals[1].total == 1180)
        let summary = DayCloseEngine.daySummary(dayKey: "2026-10-07", env: env, context: ctx)
        #expect(summary.count == 3)
        #expect(summary.totals == slip.totals)
    }

    @Test func lateCloseAndTheNightWindow() throws {
        let (container, ctx) = try E1Test.seededStore()
        _ = container
        // 早上 09:41 补收昨天（01 屏「收摊 11.23」）→ 补收。
        let morning = E1Test.mockupEnv()
        let (late, _) = try DayCloseEngine.close(dayKey: "2026-11-23", env: morning, context: ctx)
        #expect(late.isLate)
        #expect(late.receiptCount == 3)
        #expect(E1Test.cents(late.totals.first?.total ?? 0) == 4850)                    // £48.50
        // 回执的 `at` 走真钟（HistoryEngine 读 StreetClock.now），夹具里那 20 条在 11.18–11.24 —— 按标题找，不按先后。
        #expect(E1Test.records(ctx).contains { $0.changeKind == .closeDay && $0.titleZh.hasPrefix("补收摊 11.23 · 3 张 · ") })
        // 23:59 收今天：不算补收。
        let (container2, ctx2) = try E1Test.seededStore()
        _ = container2
        let lastMinute = E1Test.mockupEnv(now: d(2026, 11, 24, 23, 59))
        let (onTime, _) = try DayCloseEngine.close(dayKey: "2026-11-24", env: lastMinute, context: ctx2)
        #expect(!onTime.isLate)
        // 过了 0 点（00:30）就是新的一天，再收 11.24 = 补收（F1：没有营业日）。
        let (container3, ctx3) = try E1Test.seededStore()
        _ = container3
        let night = E1Test.mockupEnv(now: d(2026, 11, 25, 0, 30))
        #expect(DayCloseEngine.currentDayKey(at: night.now) == "2026-11-25")
        #expect(try DayCloseEngine.close(dayKey: "2026-11-24", env: night, context: ctx3).0.isLate)
    }

    @Test func duplicateFutureAndInvalidThrow() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        let env = E1Test.env(now: d(2026, 11, 24, 22, 10))
        try DayCloseEngine.close(dayKey: "2026-11-24", env: env, context: ctx)
        #expect(throws: DayCloseError.alreadyClosed("2026-11-24")) {
            try DayCloseEngine.close(dayKey: "2026-11-24", env: env, context: ctx)
        }
        #expect(throws: DayCloseError.future("2026-11-25")) {
            try DayCloseEngine.close(dayKey: "2026-11-25", env: env, context: ctx)
        }
        #expect(throws: DayCloseError.invalidDayKey("2026-02-30")) {
            try DayCloseEngine.close(dayKey: "2026-02-30", env: env, context: ctx)
        }
        #expect(!DayCloseEngine.canClose(dayKey: "2026-11-25", env: env, context: ctx))
        #expect(StampEngine.sealCount(context: ctx) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<DayClose>()) == 1)
    }

    @Test func statusFourStates() throws {
        let (container, ctx) = try E1Test.seededStore()
        _ = container
        let env = E1Test.mockupEnv()
        if case .closed(let slip) = DayCloseEngine.status(dayKey: "2026-11-05", env: env, context: ctx) {
            #expect(slip.dayKey == "2026-11-05")
        } else {
            Issue.record("11.05 应该是收了摊")
        }
        #expect(DayCloseEngine.status(dayKey: "2026-11-09", env: env, context: ctx) == .missed)          // 10 屏「没登记」
        #expect(DayCloseEngine.status(dayKey: "2026-11-23", env: env, context: ctx) == .open(receipts: 3)) // 「未收摊」（Sam 还的 £24 不算一张）
        #expect(DayCloseEngine.status(dayKey: "2026-11-24", env: env, context: ctx) == .open(receipts: 3)) // 今天
        #expect(DayCloseEngine.status(dayKey: "2026-11-25", env: env, context: ctx) == .future)
        // 一次取一整期，与逐格取同一个答案。
        let november = PeriodEngine.range(containing: env.now, billingDay: 1)
        let all = DayCloseEngine.statuses(in: november, env: env, context: ctx)
        #expect(all.count == 30)
        #expect(all.filter { if case .closed = $0.status { return true } else { return false } }.count == 21)
        #expect(all.filter { $0.status == .missed }.map(\.dayKey) == ["2026-11-09"])
        #expect(all.filter { $0.status == .future }.count == 6)
        for row in all {
            #expect(row.status == DayCloseEngine.status(dayKey: row.dayKey, env: env, context: ctx))
        }
        // 只记了一笔借出的过去那天：有小票（钱庄的行），算「未收摊」不算「没登记」。
        E1Test.receipt(ctx, d(2026, 11, 9, 18, 0), 50, shop: "Bank", merchant: "小李", kind: .loanOut)
        try ctx.save()
        #expect(DayCloseEngine.status(dayKey: "2026-11-09", env: env, context: ctx) == .open(receipts: 0))
    }

    @Test func afterMidnightYesterdayIsUnclosed() throws {
        let (container, ctx) = try E1Test.seededStore()
        _ = container
        let night = E1Test.mockupEnv(now: d(2026, 11, 25, 0, 30))
        #expect(DayCloseEngine.status(dayKey: "2026-11-24", env: night, context: ctx) == .open(receipts: 3))  // 过去的日子、有小票没收
        #expect(DayCloseEngine.status(dayKey: "2026-11-25", env: night, context: ctx) == .open(receipts: 0))  // 新的一天
        #expect(DayCloseEngine.unclosedYesterday(env: night, context: ctx)?.dayKey == "2026-11-24")
    }

    @Test func unclosedYesterday() throws {
        let (container, ctx) = try E1Test.seededStore()
        _ = container
        let env = E1Test.mockupEnv()
        let note = try #require(DayCloseEngine.unclosedYesterday(env: env, context: ctx))
        #expect(note.dayKey == "2026-11-23")                                 // 01 屏「11.23 · 昨天没收摊 · 3 张小票 £48.50」
        #expect(note.count == 3)
        #expect(E1Test.cents(note.total) == 4850)
        try DayCloseEngine.close(dayKey: "2026-11-23", env: env, context: ctx)
        #expect(DayCloseEngine.unclosedYesterday(env: env, context: ctx) == nil)
        // 0 张也返回。
        let (container2, ctx2) = try E1Test.store()
        _ = container2
        let empty = E1Test.env(now: d(2026, 11, 24, 9, 41), firstOpenAt: d(2026, 11, 1, 10, 0))
        let zero = try #require(DayCloseEngine.unclosedYesterday(env: empty, context: ctx2))
        #expect(zero.count == 0)
        #expect(zero.total == 0)
        // 第一天打开：昨天在开街之前，没有「昨天没收摊」。
        let firstDay = E1Test.env(now: d(2026, 11, 24, 9, 41), firstOpenAt: d(2026, 11, 24, 9, 0))
        #expect(DayCloseEngine.unclosedYesterday(env: firstDay, context: ctx2) == nil)
    }

    @Test func closeTime() {
        #expect(!DayCloseEngine.isCloseTime(d(2026, 11, 24, 21, 59)))
        #expect(DayCloseEngine.isCloseTime(d(2026, 11, 24, 22, 0)))
        #expect(DayCloseEngine.isCloseTime(d(2026, 11, 24, 22, 10)))           // 03 屏 22:10「收摊时间」
        #expect(DayCloseEngine.isCloseTime(d(2026, 11, 24, 23, 59)))
        #expect(!DayCloseEngine.isCloseTime(d(2026, 11, 25, 0, 0)))            // F1：过了 0 点不再是收摊时间
        #expect(!DayCloseEngine.isCloseTime(d(2026, 11, 25, 0, 30)))
        #expect(!DayCloseEngine.isCloseTime(d(2026, 11, 25, 3, 59)))
        #expect(!DayCloseEngine.isCloseTime(d(2026, 11, 24, 9, 41)))           // 01 屏 09:41 营业中
    }

    @Test func closedDaysThisPeriod() throws {
        let (container, ctx) = try E1Test.seededStore()
        _ = container
        let env = E1Test.mockupEnv()
        #expect(DayCloseEngine.closedDaysThisPeriod(env: env, context: ctx) == (21, 23))   // 01 屏「收摊 21 / 23 天」
        try DayCloseEngine.close(dayKey: "2026-11-23", env: env, context: ctx)
        #expect(DayCloseEngine.closedDaysThisPeriod(env: env, context: ctx) == (22, 23))   // 03 屏「收摊 22 / 23 天」
        try DayCloseEngine.close(dayKey: "2026-11-24", env: E1Test.mockupEnv(now: d(2026, 11, 24, 22, 10)), context: ctx)
        #expect(DayCloseEngine.closedDaysThisPeriod(env: env, context: ctx) == (23, 24))
        // 结账日 20 号：11.20 期，收了 20 / 21 / 22 / 23 / 24。
        #expect(DayCloseEngine.closedDaysThisPeriod(env: E1Test.mockupEnv(billingDay: 20), context: ctx) == (5, 5))
    }

    @Test func closeStreakCountsBackToTheFirstGap() throws {
        let (container, ctx) = try E1Test.seededStore()
        _ = container
        #expect(DayCloseEngine.closeStreak(endingAt: "2026-11-22", context: ctx) == 13)   // 10 … 22（9 号没登记）
        #expect(DayCloseEngine.closeStreak(endingAt: "2026-11-08", context: ctx) == 8)    // 1 … 8（夹具 10 月没有逐日日结单行）
        #expect(DayCloseEngine.closeStreak(endingAt: "2026-11-09", context: ctx) == 0)
        #expect(DayCloseEngine.closeStreak(endingAt: "2026-11-23", context: ctx) == 0)    // 23 号忘了收
        let env = E1Test.mockupEnv(now: d(2026, 11, 24, 22, 10))
        try DayCloseEngine.close(dayKey: "2026-11-23", env: env, context: ctx)            // 补收的也算
        try DayCloseEngine.close(dayKey: "2026-11-24", env: env, context: ctx)
        #expect(DayCloseEngine.closeStreak(endingAt: "2026-11-24", context: ctx) == 15)
        #expect(DayCloseEngine.closeStreak(endingAt: "oops", context: ctx) == 0)
    }

    @Test func powerLeftIsWrittenWhenPowerIsOn() throws {
        let (container, ctx) = try E1Test.seededStore()
        _ = container
        try MockupFixture.seedPowerPlan(context: ctx)
        try MockupFixture.seedAfterKeeperEntry(context: ctx, lang: "zh-Hans")
        let env = E1Test.mockupEnv(now: d(2026, 11, 24, 22, 10))
        let (slip, _) = try DayCloseEngine.close(dayKey: "2026-11-24", env: env, context: ctx)
        #expect(slip.receiptCount == 4)                                                    // 04 屏「小票 4 张 · £81.50」
        #expect(E1Test.cents(slip.totals.first?.total ?? 0) == 8150)
        // 1,200 −（本月 £2,129.79 − 房租 £1,200 − Netflix £15.99）= £286.20（04 屏「电力 剩 £286」）。
        #expect(E1Test.cents(slip.powerLeft ?? 0) == 28620)
    }

    @Test func reopenIsTheReverseOfClose() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        let env = E1Test.env(now: d(2026, 11, 24, 22, 10))
        E1Test.receipt(ctx, d(2026, 11, 24, 12, 0), 9.50)
        try ctx.save()
        let (slip, seal) = try DayCloseEngine.close(dayKey: "2026-11-24", env: env, context: ctx)
        let closedID = slip.id
        try DayCloseEngine.reopen(dayKey: "2026-11-24", env: env, context: ctx)
        #expect(DayCloseEngine.dayClose(dayKey: "2026-11-24", context: ctx) == nil)
        #expect(StampEngine.sealCount(context: ctx) == 0)
        #expect(E1Test.awards(ctx).first { $0.id == seal.id }?.revokedAt == env.now)
        let record = try #require(E1Test.records(ctx).last)
        #expect(record.changeKind == .reopenDay)
        let ops = try #require(record.undoPlan?.ops)
        if case .restoreDayClose(let snapshot) = ops[0] { #expect(snapshot.id == closedID) } else { Issue.record("第一步不是 restoreDayClose") }
        if case .restoreAwards(let ids) = ops[1] { #expect(ids == [seal.id]) } else { Issue.record("第二步不是 restoreAwards") }
        #expect(throws: DayCloseError.notClosed("2026-11-24")) {
            try DayCloseEngine.reopen(dayKey: "2026-11-24", env: env, context: ctx)
        }
        // 重开之后能再收一次。
        #expect(DayCloseEngine.canClose(dayKey: "2026-11-24", env: env, context: ctx))
    }
}
