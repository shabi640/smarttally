//
//  StampEngineTests.swift
//  financeTests · v7 引擎 E1 —— 章：记一张一章、写一句再一章、同一张不重复、补记开关、例外、删小票收章 / 撤销恢复、计数
//
//  跑法：`bash scripts/v7/test.sh financeTests/StampEngineTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite("StampEngine 章", .v7Serial)
struct StampEngineTests {

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        E1Test.date(y, m, day, h, min)
    }

    @Test func oneStampPerReceiptNoDuplicates() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        let env = E1Test.env(now: d(2026, 11, 24, 8, 12))
        let tx = E1Test.receipt(ctx, d(2026, 11, 24, 8, 12), 4.60, shop: "Coffee", merchant: "Starbucks")
        try ctx.save()
        StampEngine.handle(.receiptWritten(tx), env: env, context: ctx)
        StampEngine.handle(.receiptWritten(tx), env: env, context: ctx)
        #expect(try StampEngine.awardStamp(for: tx, env: env, context: ctx) == nil)   // 已经有一枚
        let mine = E1Test.activeAwards(ctx, of: tx.id)
        #expect(mine.count == 1)
        #expect(mine.first?.awardKind == .stamp)
        #expect(mine.first?.dayKey == "2026-11-24")
        #expect(mine.first?.earnedAt == env.now)
        #expect(StampEngine.stampCount(context: ctx) == 1)
        #expect(StampEngine.todayStamps(env: env, context: ctx) == 1)
    }

    @Test func noteStampOnceEvenIfClearedAndRewritten() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        let env = E1Test.env(now: d(2026, 11, 24, 12, 40))
        let tx = E1Test.receipt(ctx, d(2026, 11, 24, 12, 40), 38.20, shop: "Grocery", merchant: "Tesco", note: "牛奶和水果")
        try ctx.save()
        StampEngine.handle(.receiptWritten(tx), env: env, context: ctx)
        #expect(E1Test.activeAwards(ctx, of: tx.id).map(\.kind).sorted() == ["noteStamp", "stamp"])
        // 清空不收（改不扣）。
        tx.note = nil
        try ctx.save()
        StampEngine.handle(.receiptPatched(tx), env: env, context: ctx)
        #expect(E1Test.activeAwards(ctx, of: tx.id).count == 2)
        // 再写一句也不再发。
        tx.note = "又写了一句"
        try ctx.save()
        StampEngine.handle(.receiptPatched(tx), env: env, context: ctx)
        #expect(E1Test.awards(ctx).filter { $0.sourceID == tx.id && $0.awardKind == .noteStamp }.count == 1)
        #expect(StampEngine.stampCount(context: ctx) == 2)
    }

    @Test func noteWrittenLaterAndBlankNotes() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        let env = E1Test.env(now: d(2026, 11, 24, 13, 30))
        let tx = E1Test.receipt(ctx, d(2026, 11, 24, 13, 30), 6.70, shop: "Travel", merchant: "TfL")
        let blank = E1Test.receipt(ctx, d(2026, 11, 24, 13, 31), 1.80, shop: "Travel", merchant: "TfL", note: "   ")
        try ctx.save()
        StampEngine.handle(.receiptWritten(tx), env: env, context: ctx)
        StampEngine.handle(.receiptWritten(blank), env: env, context: ctx)
        #expect(E1Test.activeAwards(ctx, of: blank.id).map(\.kind) == ["stamp"])   // 全是空白不算写了一句
        #expect(E1Test.activeAwards(ctx, of: tx.id).map(\.kind) == ["stamp"])
        tx.note = "地铁"
        try ctx.save()
        StampEngine.handle(.receiptPatched(tx), env: env, context: ctx)
        #expect(E1Test.activeAwards(ctx, of: tx.id).map(\.kind).sorted() == ["noteStamp", "stamp"])
        #expect(try StampEngine.awardNoteStamp(for: tx, env: env, context: ctx) == nil)
    }

    @Test func lateEntrySwitch() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        // 今天 09:12 补记昨天 12:30 的 Nando's（14 屏）。
        let late = E1Test.receipt(ctx, d(2026, 11, 23, 12, 30), 24.50, merchant: "Nando's", note: "和同事",
                                  created: d(2026, 11, 24, 9, 12))
        try ctx.save()
        #expect(late.isLateEntry)
        let off = E1Test.env(now: d(2026, 11, 24, 9, 12), lateEntryStamps: false)
        StampEngine.handle(.receiptWritten(late), env: off, context: ctx)
        #expect(E1Test.awards(ctx).isEmpty)                                             // 关着：一枚都不发（含写了一句那枚）
        let on = E1Test.env(now: d(2026, 11, 24, 9, 12), lateEntryStamps: true)
        StampEngine.handle(.receiptWritten(late), env: on, context: ctx)
        let mine = E1Test.activeAwards(ctx, of: late.id)
        #expect(mine.count == 2)
        #expect(mine.allSatisfy { $0.dayKey == "2026-11-23" })                          // 章挂在小票那一天
        #expect(StampEngine.todayStamps(env: on, context: ctx) == 0)
        #expect(StampEngine.stampCount(dayKey: "2026-11-23", context: ctx) == 2)
    }

    @Test func exceptionsAndBankReceipts() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        let env = E1Test.env(now: d(2026, 11, 22, 19, 40))
        let at = d(2026, 11, 22, 19, 40)
        let mine = E1Test.receipt(ctx, at, 24, merchant: "Nando's", note: "和同事 · 阿明 小周 Sam")
        let companion = E1Test.receipt(ctx, at, 24, shop: "Bank", merchant: "阿明", note: "Nando's 晚饭 · 四人平分",
                                       kind: .loanOut, source: ReceiptSource.keeper, splitSourceID: mine.id)
        let adjust = E1Test.receipt(ctx, at, 4, shop: "Travel", merchant: "Uber", source: StampEngine.settlementAdjustSource)
        let lent = E1Test.receipt(ctx, at, 200, shop: "Bank", merchant: "小李", kind: .loanOut)
        let repaid = E1Test.receipt(ctx, at, -24, shop: "Bank", merchant: "Sam", kind: .loanRepay, source: ReceiptSource.settlement)
        let salary = E1Test.receipt(ctx, at, -3200, shop: "salary", merchant: "公司", kind: .income, source: ReceiptSource.bill)
        let save = E1Test.receipt(ctx, at, 300, shop: "Bank", merchant: "日本机票", kind: .savingsDeposit, source: ReceiptSource.autoSave)
        let refund = E1Test.receipt(ctx, at, -35, shop: "Shopping", merchant: "Zara")
        try ctx.save()
        for tx in [mine, companion, adjust, lent, repaid, salary, save, refund] {
            StampEngine.handle(.receiptWritten(tx), env: env, context: ctx)
        }
        #expect(E1Test.activeAwards(ctx, of: companion.id).isEmpty)   // AA 欠条伴行：不发（写了一句也不发）
        #expect(E1Test.activeAwards(ctx, of: adjust.id).isEmpty)      // 报销差额回店：不发
        #expect(E1Test.activeAwards(ctx, of: mine.id).count == 2)     // 我的那份：章 + 写了一句
        for tx in [lent, repaid, salary, save, refund] {
            #expect(E1Test.activeAwards(ctx, of: tx.id).map(\.kind) == ["stamp"])   // 钱庄的行、退款都是一张小票
        }
        #expect(StampEngine.stampCount(context: ctx) == 7)
    }

    @Test func deleteRevokesAndUndoRestoresWithoutDuplicates() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        let env = E1Test.env(now: d(2026, 11, 24, 14, 3))
        let tx = E1Test.receipt(ctx, d(2026, 11, 24, 14, 3), 32, shop: "Coffee", merchant: "Starbucks", note: "下午和同事")
        try ctx.save()
        StampEngine.handle(.receiptWritten(tx), env: env, context: ctx)
        let ids = StampEngine.activeAwardIDs(sourceID: tx.id, context: ctx)
        #expect(ids.count == 2)
        // 删小票（47 屏：写了一句的收 2 个）。
        StampEngine.handle(.receiptDeleted(id: tx.id), env: env, context: ctx)
        #expect(StampEngine.stampCount(context: ctx) == 0)
        #expect(E1Test.awards(ctx).count == 2)                                     // 不物理删
        #expect(E1Test.awards(ctx).allSatisfy { $0.revokedAt == env.now })
        // 回执撤销：`.restoreAwards` 翻回来，再补发的 `receiptWritten` 不多发。
        try StampEngine.restore(awardIDs: ids, context: ctx)
        StampEngine.handle(.receiptWritten(tx), env: env, context: ctx)
        #expect(StampEngine.stampCount(context: ctx) == 2)
        #expect(E1Test.awards(ctx).count == 2)
        // 只收回、没有 `.restoreAwards`：补发的 `receiptWritten` 把同一枚翻回来。
        let revoked = try StampEngine.revoke(sourceID: tx.id, kinds: [.stamp], env: env, context: ctx)
        #expect(revoked.count == 1)
        #expect(try StampEngine.revoke(sourceID: tx.id, kinds: [.stamp], env: env, context: ctx).isEmpty)
        StampEngine.handle(.receiptWritten(tx), env: env, context: ctx)
        #expect(Set(StampEngine.activeAwardIDs(sourceID: tx.id, context: ctx)) == Set(ids))
        #expect(E1Test.awards(ctx).count == 2)
    }

    @Test func editingTheDateMovesItsStamps() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        let env = E1Test.env(now: d(2026, 11, 24, 12, 0))
        let tx = E1Test.receipt(ctx, d(2026, 11, 24, 12, 0), 9.50, note: "午饭")
        try ctx.save()
        StampEngine.handle(.receiptWritten(tx), env: env, context: ctx)
        tx.date = d(2026, 11, 22, 12, 0)                                           // 40 屏改时间
        try ctx.save()
        StampEngine.handle(.receiptPatched(tx), env: env, context: ctx)
        #expect(E1Test.activeAwards(ctx, of: tx.id).allSatisfy { $0.dayKey == "2026-11-22" })
        #expect(StampEngine.todayStamps(env: env, context: ctx) == 0)
    }

    @Test func fixtureCounts() throws {
        let (container, ctx) = try E1Test.seededStore()
        _ = container
        let env = E1Test.mockupEnv()
        #expect(StampEngine.stampCount(context: ctx) == 1318)                      // 01 屏「1,318 章」
        #expect(StampEngine.sealCount(context: ctx) == 86)                         // 01 屏「86 封」
        #expect(StampEngine.todayStamps(env: env, context: ctx) == 3)              // 01 屏「3 个章」（补记的 Nando's 算 11.23）
        let november = PeriodEngine.range(containing: env.now, billingDay: 1)
        #expect(StampEngine.sealCount(in: november, context: ctx) == 21)          // 收摊 21 天
        try MockupFixture.seedAfterKeeperEntry(context: ctx, lang: "zh-Hans")
        #expect(StampEngine.todayStamps(env: env, context: ctx) == 5)              // 03 / 04 屏「今天 5 章」
        #expect(StampEngine.stampCount(context: ctx) == 1320)
    }

    @Test func backfillCatchesReceiptsWrittenWithoutTheEvent() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        let since = d(2026, 11, 24, 0, 0)
        let env = E1Test.env(now: d(2026, 11, 24, 21, 0))
        let old = E1Test.receipt(ctx, d(2026, 11, 23, 12, 0), 5)                      // 上次补完之前记的：不碰
        let viaShortcut = E1Test.receipt(ctx, d(2026, 11, 24, 8, 0), 4.60, merchant: "Starbucks", note: "早上",
                                         source: ReceiptSource.shortcut)
        let stamped = E1Test.receipt(ctx, d(2026, 11, 24, 9, 0), 6.70, merchant: "TfL")
        try ctx.save()
        StampEngine.handle(.receiptWritten(stamped), env: env, context: ctx)
        #expect(try StampEngine.backfill(since: since, env: env, context: ctx) == 2)  // 章 + 写了一句
        #expect(E1Test.activeAwards(ctx, of: viaShortcut.id).count == 2)
        #expect(E1Test.activeAwards(ctx, of: stamped.id).count == 1)
        #expect(E1Test.activeAwards(ctx, of: old.id).isEmpty)
        #expect(try StampEngine.backfill(since: since, env: env, context: ctx) == 0)  // 幂等
    }
}
