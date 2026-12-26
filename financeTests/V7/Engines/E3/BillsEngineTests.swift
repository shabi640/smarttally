//
//  BillsEngineTests.swift
//  financeTests · v7 引擎 E3 —— 固定账单（27 / 28 / 35 / 38 / 49 / 50）
//
//  跑法：bash scripts/v7/test.sh financeTests/BillsEngineTests
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
@Suite(.serialized, .v7Serial)
struct BillsEngineTests {

    /// 一条直接插进库的月度模板（日子钉死，好验「到期日那天」）。
    private func bill(_ ctx: ModelContext, _ name: String, _ amount: Double, shop: String? = "Home",
                      due: Date, day: Int, askFirst: Bool = false, countsInPower: Bool = false,
                      income: IncomeSource? = nil) throws -> RecurringTemplate {
        let tpl = RecurringTemplate(merchant: name, amount: income == nil ? amount : -abs(amount), currency: "GBP",
                                    categoryName: income?.rawValue ?? shop, period: RecurringTemplate.periodMonthly,
                                    nextDueDate: due, isActive: true, anchorDay: day,
                                    entryKind: income == nil ? nil : LedgerEntryKind.income.rawValue, askFirst: askFirst)
        tpl.countsInPower = countsInPower
        ctx.insert(tpl)
        try ctx.save()
        return tpl
    }

    // MARK: - 自动：到期日那天、前进下期、短月月底

    @Test func autoBillPostsOnTheDueDayAndWalksMonthEnds() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        let stamps = FakeStamps()
        defer { StreetEvents.reset() }
        let rent = try bill(ctx, "房租", 1200, due: E3Test.date(2026, 1, 31, 6, 0), day: 31)

        let first = try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 2, 3, 9, 0))
        #expect(first.count == 1)
        let receipts = E3Test.transactions(ctx).filter { $0.source == ReceiptSource.bill }
        #expect(receipts.count == 1)
        let r = try #require(receipts.first)
        #expect(r.date == E3Test.date(2026, 1, 31, 6, 0))          // 到期日那天，不是今天
        #expect(r.createdAt == E3Test.date(2026, 2, 3, 9, 0))
        #expect(r.isLateEntry)                                     // 2.03 才补打 ⇒ 小票标「补记」
        #expect(r.merchant == "房租")
        #expect(r.category == "Home")
        #expect(r.entryKind == nil)
        #expect(E3Test.cents(r.amount) == 120000)
        #expect(rent.nextDueDate == E3Test.date(2026, 2, 28, 6, 0))    // 31 号在 2 月按月底
        #expect(rent.lastPostedAt == E3Test.date(2026, 2, 3, 9, 0))
        let record = try #require(first.first)
        #expect(record.changeKind == .postBill)
        #expect(record.changeActor == .auto)
        #expect(record.undoable)
        #expect(record.entityIDs.contains(r.id))
        #expect(record.entityIDs.contains(rent.id))
        #expect(record.awardIDs.count == 1)                        // 章是「E1」在 receiptWritten 里发的，回执收进来
        #expect(E3Test.opNames(record) == ["deleteTransaction", "patchTemplate", "revokeAwards"])
        #expect(stamps.written == [r.id])
        #expect(stamps.billsChanged == 1)

        // 错过两期：2.28 与 3.31 各补一张，下一张 4.30（3 月回到 31 号）。
        let more = try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 4, 1, 9, 0))
        #expect(more.count == 2)
        let dates = E3Test.transactions(ctx).filter { $0.source == ReceiptSource.bill }.map(\.date).sorted()
        #expect(dates == [E3Test.date(2026, 1, 31, 6, 0), E3Test.date(2026, 2, 28, 6, 0), E3Test.date(2026, 3, 31, 6, 0)])
        #expect(rent.nextDueDate == E3Test.date(2026, 4, 30, 6, 0))

        // 同一刻再跑一次：什么都不打（幂等）。
        #expect(try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 4, 1, 9, 0)).isEmpty)
        #expect(E3Test.transactions(ctx).count == 3)
        #expect(E3Test.shopCount(ctx) == 9)                        // 一家店都没多出来
    }

    @Test func notYetDueAndInactiveAndAskFirstAreNotAutoPosted() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        _ = try bill(ctx, "Netflix", 15.99, shop: "Subs", due: E3Test.date(2026, 11, 24, 10, 0), day: 24)
        let paused = try bill(ctx, "Spotify", 10.99, shop: "Subs", due: E3Test.date(2026, 11, 1, 7, 0), day: 1)
        paused.isActive = false
        _ = try bill(ctx, "Octopus Energy", 62, due: E3Test.date(2026, 11, 24, 9, 0), day: 24, askFirst: true)
        try ctx.save()
        // 09:41：Netflix 10:00 才到；Spotify 停着；电费是先问我 ⇒ 一张都不打。
        #expect(try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 11, 24, 9, 41)).isEmpty)
        #expect(E3Test.transactions(ctx).isEmpty)
        // 10:00 一到 Netflix 就打了。
        #expect(try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 11, 24, 10, 0)).count == 1)
    }

    @Test func oneBadBillDoesNotBlockTheOthers() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        let now = E3Test.date(2026, 11, 6, 9, 0)
        let broken = try bill(ctx, "坏数据", 0, due: E3Test.date(2026, 11, 1, 6, 0), day: 1)   // 金额 0：打不出小票
        let rent = try bill(ctx, "房租", 1200, due: E3Test.date(2026, 11, 6, 6, 0), day: 6)
        let records = try BillsEngine.runDue(context: ctx, now: now)
        #expect(records.count == 1)
        #expect(rent.nextDueDate == E3Test.date(2026, 12, 6, 6, 0))
        #expect(broken.nextDueDate == E3Test.date(2026, 11, 1, 6, 0))     // 原样留着，下次再试
        // 只剩坏的那条：一张都打不成 ⇒ 抛。
        #expect(throws: LedgerIntentError.self) { try BillsEngine.runDue(context: ctx, now: now) }
    }

    // MARK: - 先问我：纸条、打这张记今天、跳过

    @Test func askFirstMakesNotesPostIsTodaySkipAdvances() throws {
        try E3Test.withNaturalMonth {
            let (container, ctx) = try E3Test.storeWithShops()
            _ = container
            let stamps = FakeStamps()
            defer { StreetEvents.reset() }
            let power = try bill(ctx, "Octopus Energy", 62, due: E3Test.date(2026, 11, 24, 9, 0), day: 24, askFirst: true)
            let water = try bill(ctx, "Thames Water", 30, due: E3Test.date(2026, 11, 24, 9, 30), day: 24, askFirst: true)
            let now = E3Test.date(2026, 11, 24, 9, 41)

            #expect(try BillsEngine.runDue(context: ctx, now: now).isEmpty)
            #expect(E3Test.transactions(ctx).isEmpty)

            // 两条同一天到 ⇒ 两张纸条，按到期时刻排；没打过 ⇒ 上回 = 模板金额。
            let notes = BillsEngine.dueNotes(context: ctx, now: now)
            #expect(notes.map(\.bill.id) == [power.id, water.id])
            #expect(E3Test.cents(notes[0].lastAmount) == 6200)
            #expect(notes[0].previousAmounts.isEmpty)
            #expect(E3Test.cents(notes[0].average) == 6200)

            // 50 屏的历史：上回 62 · 再往前 58 / 71 ⇒ 平均 63.67。
            let tm = TransactionManager(context: ctx)
            for (d, amount) in [(E3Test.date(2026, 10, 24, 9, 5), 62.0), (E3Test.date(2026, 9, 24, 9, 5), 58.0),
                                (E3Test.date(2026, 8, 24, 9, 5), 71.0)] {
                try tm.insertBankRow(.init(amount: amount, currency: "GBP", merchant: "Octopus Energy", date: d,
                                           category: "Home", source: ReceiptSource.bill), now: d)
            }
            try ctx.save()
            let withHistory = BillsEngine.note(for: power, context: ctx)
            #expect(E3Test.cents(withHistory.lastAmount) == 6200)
            #expect(withHistory.lastDate == E3Test.date(2026, 10, 24, 9, 5))
            #expect(withHistory.previousAmounts.map(E3Test.cents) == [5800, 7100])
            #expect(E3Test.cents(withHistory.average) == 6367)

            // 打这张：记今天、金额是改过的、source bill、前进到 12.24。
            let posted = try BillsEngine.post(power, amount: 68.40, context: ctx, now: now)
            #expect(posted.changeKind == .postBill)
            #expect(posted.changeActor == .me)
            let receipt = try #require(E3Test.transactions(ctx).first { $0.date == now })
            #expect(E3Test.cents(receipt.amount) == 6840)
            #expect(receipt.source == ReceiptSource.bill)
            #expect(receipt.category == "Home")
            #expect(!receipt.isLateEntry)
            #expect(power.nextDueDate == E3Test.date(2026, 12, 24, 9, 0))
            #expect(power.lastPostedAt == now)
            #expect(stamps.written == [receipt.id])
            #expect(BillsEngine.dueNotes(context: ctx, now: now).map(\.bill.id) == [water.id])

            // 跳过：写这一期的账期键、前进、不打小票。
            let before = E3Test.transactions(ctx).count
            let skipped = try BillsEngine.skipThisPeriod(water, context: ctx, now: now)
            #expect(skipped.changeKind == .skipBill)
            #expect(water.skippedPeriodKey == "2026-11")
            #expect(water.nextDueDate == E3Test.date(2026, 12, 24, 9, 30))
            #expect(E3Test.transactions(ctx).count == before)
            #expect(BillsEngine.dueNotes(context: ctx, now: now).isEmpty)
        }
    }

    // MARK: - 停 / 再开 / 删

    @Test func stoppedBillsStayQuietAndDeletingKeepsReceipts() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        let rent = try bill(ctx, "房租", 1200, due: E3Test.date(2026, 11, 6, 6, 0), day: 6)
        #expect(try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 11, 6, 10, 0)).count == 1)

        let stop = try BillsEngine.stop(rent, context: ctx)
        #expect(stop.changeKind == .stopBill)
        #expect(!rent.isActive)
        #expect(throws: BillsEngine.Refusal.alreadyStopped) { try BillsEngine.stop(rent, context: ctx) }
        // 停着：12.06 过了也不打。
        #expect(try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 12, 10, 9, 0)).isEmpty)
        #expect(E3Test.transactions(ctx).count == 1)

        // 再开：停着的那期（12.06）不补，下一张 1.06。
        let resume = try BillsEngine.resume(rent, context: ctx, now: E3Test.date(2026, 12, 10, 9, 0))
        #expect(resume.changeKind == .resumeBill)
        #expect(rent.isActive)
        #expect(rent.nextDueDate == E3Test.date(2027, 1, 6, 6, 0))

        // 删：日程没了，已打的小票一张不动；撤销整条回来（同 id）。
        let id = rent.id
        let deleted = try BillsEngine.delete(rent, context: ctx)
        #expect(deleted.changeKind == .deleteBill)
        #expect(E3Test.templates(ctx).isEmpty)
        #expect(E3Test.transactions(ctx).count == 1)
        try FakeUndo.apply(deleted, context: ctx)
        let back = try #require(E3Test.templates(ctx).first)
        #expect(back.id == id)
        #expect(back.merchant == "房租")
        #expect(back.nextDueDate == E3Test.date(2027, 1, 6, 6, 0))
    }

    // MARK: - 加 / 改日期下月生效

    @Test func addingABillStartsFromTheNextOccurrence() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        let now = E3Test.date(2026, 11, 24, 9, 41)
        // 今天就是 24 号 ⇒ 不当场打，排到 12.24。
        let gym = try BillsEngine.add(name: "健身房", amount: 40, currency: "GBP", day: 24, shop: "玩乐",
                                      note: "每月扣款", context: ctx, now: now)
        #expect(gym.changeKind == .addBill)
        let g = try #require(E3Test.templates(ctx).first { $0.merchant == "健身房" })
        #expect(g.nextDueDate == E3Test.date(2026, 12, 24, 6, 0))
        #expect(g.anchorDay == 24)
        #expect(g.categoryName == "Fun")                  // 中文店名认得出来，存规范名
        #expect(g.note == "每月扣款")
        #expect(g.period == RecurringTemplate.periodMonthly)
        #expect(!g.askFirst)
        // 30 号还没到 ⇒ 这个月 30 号。
        try BillsEngine.add(name: "Council tax", amount: 120, currency: "GBP", day: 30, shop: "Home", context: ctx, now: now)
        #expect(E3Test.templates(ctx).first { $0.merchant == "Council tax" }?.nextDueDate == E3Test.date(2026, 11, 30, 6, 0))
        // 2 月加一条 31 号的 ⇒ 2.28。
        try BillsEngine.add(name: "Gym2", amount: 20, currency: "GBP", day: 31, shop: "Fun", context: ctx,
                            now: E3Test.date(2026, 2, 10, 9, 0))
        #expect(E3Test.templates(ctx).first { $0.merchant == "Gym2" }?.nextDueDate == E3Test.date(2026, 2, 28, 6, 0))
        #expect(throws: BillsEngine.Refusal.invalidDay) {
            try BillsEngine.add(name: "Bad", amount: 1, currency: "GBP", day: 32, shop: nil, context: ctx, now: now)
        }
        // 撤销加的那一条 = 删掉模板。
        try FakeUndo.apply(gym, context: ctx)
        #expect(!E3Test.templates(ctx).contains { $0.merchant == "健身房" })
    }

    @Test func changingTheDayTakesEffectFromNextMonth() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        // 35 屏：今天 11.24，房租 6 号、下一张 12.06 ⇒ 改成 10 号 ⇒ 下一张 12.10。
        let rent = try bill(ctx, "房租", 1200, due: E3Test.date(2026, 12, 6, 6, 0), day: 6)
        let edit = try BillsEngine.update(rent, day: 10, context: ctx, now: E3Test.date(2026, 11, 24, 9, 41))
        #expect(edit.changeKind == .editBill)
        #expect(rent.anchorDay == 10)
        #expect(rent.nextDueDate == E3Test.date(2026, 12, 10, 6, 0))
        try FakeUndo.apply(edit, context: ctx)
        #expect(rent.anchorDay == 6)
        #expect(rent.nextDueDate == E3Test.date(2026, 12, 6, 6, 0))

        // 这个月那张还没打（今天 11.03、下一张 11.06）⇒ 改成 2 号：11.06 照旧，打完下一张 12.02。
        let netflix = try bill(ctx, "Netflix", 15.99, shop: "Subs", due: E3Test.date(2026, 11, 6, 6, 5), day: 6)
        try BillsEngine.update(netflix, day: 2, context: ctx, now: E3Test.date(2026, 11, 3, 9, 0))
        #expect(netflix.nextDueDate == E3Test.date(2026, 11, 6, 6, 5))
        try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 11, 6, 9, 0))
        #expect(netflix.nextDueDate == E3Test.date(2026, 12, 2, 6, 5))

        // 改金额 / 先问我：下一期起用。
        try BillsEngine.update(rent, amount: 1250, askFirst: true, context: ctx)
        #expect(E3Test.cents(rent.amount) == 125000)
        #expect(rent.askFirst)
    }

    // MARK: - 撤销：自动打的那一张

    @Test func undoingAnAutoPostPutsEverythingBack() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        _ = FakeStamps()
        defer { StreetEvents.reset() }
        let rent = try bill(ctx, "房租", 1200, due: E3Test.date(2026, 11, 6, 6, 0), day: 6)
        let record = try #require(try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 11, 6, 9, 0)).first)
        #expect(E3Test.transactions(ctx).count == 1)
        #expect(E3Test.awards(ctx).filter { $0.revokedAt == nil }.count == 1)
        try FakeUndo.apply(record, context: ctx)
        #expect(E3Test.transactions(ctx).isEmpty)
        #expect(rent.nextDueDate == E3Test.date(2026, 11, 6, 6, 0))
        #expect(rent.lastPostedAt == nil)
        #expect(E3Test.awards(ctx).filter { $0.revokedAt == nil }.isEmpty)
    }

    // MARK: - 算进电力（28 屏开关）⇒ source "bill-power"

    @Test func billsCountingInPowerPrintBillPowerReceipts() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        let now = E3Test.date(2026, 11, 24, 9, 41)
        // 加一条开着「算进电力」的：模板记下这一格。
        try BillsEngine.add(name: "健身房", amount: 40, currency: "GBP", day: 24, shop: "Fun", countsInPower: true,
                            context: ctx, now: now)
        let gym = try #require(E3Test.templates(ctx).first { $0.merchant == "健身房" })
        #expect(gym.countsInPower)
        // 自动打：source = "bill-power"（E2 的电力只排除 "bill"，这张算进电力）。
        let water = try bill(ctx, "Thames Water", 30, due: E3Test.date(2026, 11, 20, 6, 0), day: 20, countsInPower: true)
        try BillsEngine.runDue(context: ctx, now: now)
        let auto = try #require(E3Test.transactions(ctx).first { $0.merchant == "Thames Water" })
        #expect(auto.source == BankKit.billPowerSource)
        // 先问我那条打这张：同样 "bill-power"；它也算进这条账单的历史（50 屏「上回」）。
        let power = try bill(ctx, "Octopus Energy", 62, due: E3Test.date(2026, 11, 24, 9, 0), day: 24,
                             askFirst: true, countsInPower: true)
        try BillsEngine.post(power, amount: 68.40, context: ctx, now: now)
        let posted = try #require(E3Test.transactions(ctx).first { $0.merchant == "Octopus Energy" })
        #expect(posted.source == BankKit.billPowerSource)
        #expect(BillsEngine.postedReceipts(for: power, context: ctx).count == 1)
        #expect(E3Test.cents(BillsEngine.note(for: power, context: ctx).lastAmount) == 6840)
        // 关掉 ⇒ 下一张回到 "bill"；27 屏「不算电力」那部分只数没开的。
        try BillsEngine.update(water, countsInPower: false, context: ctx, now: now)
        #expect(!water.countsInPower)
        try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 12, 20, 9, 0))
        let next = try #require(E3Test.transactions(ctx).first {
            $0.merchant == "Thames Water" && $0.date == E3Test.date(2026, 12, 20, 6, 0)
        })
        #expect(next.source == ReceiptSource.bill)
        #expect(E3Test.cents(BillsEngine.monthlyFixedTotal(currency: "GBP", context: ctx)) == 13_200)   // 40 + 30 + 62
        #expect(E3Test.cents(BillsEngine.monthlyFixedOutsidePower(currency: "GBP", context: ctx)) == 3_000)
    }

    // MARK: - R3：小票按 billID 认账单，旧行回落按商户名，改名不归零

    @Test func billIDLinksReceiptsAndOldRowsFallBackToTheMerchant() throws {
        try E3Test.withNaturalMonth {
            let (container, ctx) = try E3Test.storeWithShops()
            _ = container
            _ = FakeStamps()
            defer { StreetEvents.reset() }
            let now = E3Test.date(2026, 11, 24, 9, 41)
            let power = try bill(ctx, "Octopus Energy", 62, due: E3Test.date(2026, 11, 24, 9, 0), day: 24, askFirst: true)
            let tm = TransactionManager(context: ctx)
            // 旧行：billID 出现之前打的（夹具 / R3 之前的库都是这样）—— 9 月 £58、10 月 £71，只能按商户名认。
            for (d, amount) in [(E3Test.date(2026, 9, 24, 9, 5), 58.0), (E3Test.date(2026, 10, 24, 9, 5), 71.0)] {
                try tm.insertBankRow(.init(amount: amount, currency: "GBP", merchant: "Octopus Energy", date: d,
                                           category: "Home", source: ReceiptSource.bill), now: d)
            }
            // 同名、但带着别的账单 id 的一张：不是这条打的，回落也不认。
            let otherBill = UUID()
            let foreignDay = E3Test.date(2026, 8, 24, 9, 5)
            try tm.insertBankRow(.init(amount: 99, currency: "GBP", merchant: "Octopus Energy", date: foreignDay,
                                       category: "Home", source: ReceiptSource.bill, billID: otherBill), now: foreignDay)
            try ctx.save()
            #expect(BillsEngine.postedReceipts(for: power, context: ctx).map { E3Test.cents($0.amount) } == [7100, 5800])

            // 50 屏「打这张」：新小票写上这条账单的 id；「上一张」= 它，历史芯片 = 两张旧行（新 → 旧）。
            try BillsEngine.post(power, amount: 68.40, context: ctx, now: now)
            let printed = try #require(E3Test.transactions(ctx).first { $0.date == now })
            #expect(printed.billID == power.id)
            #expect(BillsEngine.postedReceipts(for: power, context: ctx).map { E3Test.cents($0.amount) } == [6840, 7100, 5800])
            let due = BillsEngine.note(for: power, context: ctx)
            #expect(E3Test.cents(due.lastAmount) == 6840)
            #expect(due.lastDate == now)
            #expect(due.previousAmounts.map(E3Test.cents) == [7100, 5800])

            // 改名（28 NAME）：「打过 N 张」不归零 —— 改名前按旧名字认得的两张旧行被认领（写上 billID）；
            // 已打的小票商户名不改（NAME 弹层「已打的小票不改」）；别的账单那张不动。
            let renamed = try BillsEngine.update(power, name: "电费", context: ctx, now: now)
            #expect(power.merchant == "电费")
            let linked = E3Test.transactions(ctx).filter { $0.billID == power.id }
            #expect(linked.count == 3)
            #expect(linked.allSatisfy { $0.merchant == "Octopus Energy" })
            #expect(BillsEngine.postedReceipts(for: power, context: ctx).count == 3)
            #expect(E3Test.cents(BillsEngine.note(for: power, context: ctx).lastAmount) == 6840)
            #expect(E3Test.transactions(ctx).filter { $0.billID == otherBill }.count == 1)
            // 撤销改名：名字回来，认领下来的 billID 不退（这几张本来就是它打的），数照旧。
            try FakeUndo.apply(renamed, context: ctx)
            #expect(power.merchant == "Octopus Energy")
            #expect(BillsEngine.postedReceipts(for: power, context: ctx).count == 3)

            // 自动补打也写 billID；删账单：小票留着、billID 照旧；撤销删除（同 id 回来）就认回去。
            let rent = try bill(ctx, "房租", 1200, due: E3Test.date(2026, 11, 6, 6, 0), day: 6)
            try BillsEngine.runDue(context: ctx, now: E3Test.date(2026, 11, 6, 9, 0))
            let auto = try #require(E3Test.transactions(ctx).first { $0.merchant == "房租" })
            #expect(auto.billID == rent.id)
            let rentID = rent.id
            let deleted = try BillsEngine.delete(rent, context: ctx)
            #expect(deleted.detailZh == "已打的小票 1 张留着")
            #expect(auto.billID == rentID)
            try FakeUndo.apply(deleted, context: ctx)
            let back = try #require(E3Test.templates(ctx).first { $0.id == rentID })
            #expect(BillsEngine.postedReceipts(for: back, context: ctx).map(\.id) == [auto.id])
        }
    }

    @Test func currencyChangeAdoptsOldRowsAndChipsStayInOneCurrency() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        let gym = try bill(ctx, "PureGym", 25, shop: "Fun", due: E3Test.date(2026, 12, 1, 6, 0), day: 1, askFirst: true)
        let tm = TransactionManager(context: ctx)
        let d = E3Test.date(2026, 11, 1, 6, 0)
        try tm.insertBankRow(.init(amount: 25, currency: "GBP", merchant: "PureGym", date: d, category: "Fun",
                                   source: ReceiptSource.bill), now: d)
        try ctx.save()
        #expect(BillsEngine.postedReceipts(for: gym, context: ctx).count == 1)
        // 改币种（回落按币种认）：改之前认领 ⇒ 还是 1 张；但英镑那张不进欧元账单的金额芯片（不跨币种求平均）。
        try BillsEngine.update(gym, currency: "EUR", context: ctx)
        #expect(BillsEngine.postedReceipts(for: gym, context: ctx).count == 1)
        let note = BillsEngine.note(for: gym, context: ctx)
        #expect(note.lastDate == nil)                              // 欧元里还没打过 ⇒ 上回 = 模板金额
        #expect(E3Test.cents(note.lastAmount) == 2500)
        #expect(note.previousAmounts.isEmpty)
    }

    // MARK: - 私有账期键 / 账单日子（BankKit）

    @Test func periodKeysFollowTheBillingDay() {
        // 自然月。
        #expect(BankKit.periodKey(for: E3Test.date(2026, 11, 24), billingDay: 1) == "2026-11")
        let natural = BankKit.periodRange(containing: E3Test.date(2026, 11, 24), billingDay: 1)
        #expect(natural.lowerBound == E3Test.date(2026, 11, 1, 0, 0))
        #expect(natural.upperBound == E3Test.date(2026, 12, 1, 0, 0))
        // 结账日 20 号：11.24 在 11.20 期，11.19 23:59 还在 10.20 期。
        #expect(BankKit.periodKey(for: E3Test.date(2026, 11, 24), billingDay: 20) == "2026-11-20")
        #expect(BankKit.periodKey(for: E3Test.date(2026, 11, 19, 23, 59), billingDay: 20) == "2026-10-20")
        #expect(BankKit.periodRange(containing: E3Test.date(2026, 11, 24), billingDay: 20).upperBound
                == E3Test.date(2026, 12, 20, 0, 0))
        // 月底（31）：2 月那期从 2.28 起，3.31 起新的一期。
        #expect(BankKit.periodKey(for: E3Test.date(2026, 3, 15), billingDay: 31) == "2026-02-28")
        #expect(BankKit.periodRange(containing: E3Test.date(2026, 3, 15), billingDay: 31).upperBound
                == E3Test.date(2026, 3, 31, 0, 0))
        #expect(BankKit.periodKey(for: E3Test.date(2026, 3, 31, 8, 0), billingDay: 31) == "2026-03-31")
        // 账单日子：31 号在 4 月按月底、5 月回到 31；1 月 31 的下一期 2.28。
        #expect(BankKit.firstDue(day: 31, after: E3Test.date(2026, 4, 30, 12, 0)) == E3Test.date(2026, 5, 31, 6, 0))
        #expect(BankKit.nextMonthly(after: E3Test.date(2026, 1, 31, 6, 0), anchorDay: 31) == E3Test.date(2026, 2, 28, 6, 0))
    }

    // MARK: - 夹具：27 屏的数、49 / 50 屏的变体

    @Test func fixtureNumbers() throws {
        let (container, ctx) = try E3Test.fixture()
        _ = container
        defer { StreetEvents.reset() }
        // 27 屏「每月 £1,277.99」= 房租 1,200 + Netflix 15.99 + 电费 62（Spotify 停了、工资是进账）。
        #expect(E3Test.cents(BillsEngine.monthlyFixedTotal(currency: "GBP", context: ctx)) == 127_799)
        let groups = BillsEngine.groups(context: ctx)
        #expect(groups.running.map(\.id) == [MockupFixture.IDs.billRent, MockupFixture.IDs.billNetflix,
                                             MockupFixture.IDs.billElectricity])
        #expect(groups.stopped.map(\.id) == [MockupFixture.IDs.billSpotify])
        #expect(groups.income.map(\.id) == [MockupFixture.IDs.incomeSalaryTemplate])
        #expect(BillsEngine.nextBill(context: ctx)?.id == MockupFixture.IDs.billRent)
        // 「之前打过 2 张」（27 屏 Spotify）。
        let spotify = try #require(groups.stopped.first)
        #expect(BillsEngine.postedReceipts(for: spotify, context: ctx).count == 2)
        // 09:41 什么都没到期（夹具是「已经跑过」的样子）。
        #expect(try BillsEngine.runDue(context: ctx, now: MockupFixture.now).isEmpty)
        #expect(BillsEngine.dueNotes(context: ctx, now: MockupFixture.now).isEmpty)
        // 49 / 50 变体：电费今天到日子 ⇒ 一张纸条，上回 £62（没种历史，取模板金额）。
        try MockupFixture.makeBillDue(context: ctx)
        let notes = BillsEngine.dueNotes(context: ctx, now: MockupFixture.now)
        #expect(notes.map(\.bill.id) == [MockupFixture.IDs.billElectricity])
        #expect(E3Test.cents(notes.first?.lastAmount ?? 0) == 6200)
    }
}
