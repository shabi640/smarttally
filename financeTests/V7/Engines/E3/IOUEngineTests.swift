//
//  IOUEngineTests.swift
//  financeTests · v7 引擎 E3 —— 欠条：借出 / 借入 / AA / 报销（18 / 19 / 20 / 37 / 48）
//
//  跑法：bash scripts/v7/test.sh financeTests/IOUEngineTests
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
@Suite(.serialized, .v7Serial)
struct IOUEngineTests {

    private let now = E3Test.date(2026, 11, 24, 10, 0)

    /// 一张店里的小票，标成报销（垫付）。
    private func claim(_ ctx: ModelContext, amount: Double = 38, on day: Date = E3Test.date(2026, 11, 19, 9, 10)) throws -> Transaction {
        let tx = try TransactionManager(context: ctx).insertBankRow(
            .init(amount: amount, currency: "GBP", merchant: "Uber", date: day, category: "Travel", note: "出差",
                  entryKind: .reimbursable, taxTag: Transaction.taxRelevantTag), now: day)
        try ctx.save()
        return tx
    }

    // MARK: - 夹具：20 屏的三张单子与黑块

    @Test func fixtureMatchesTheBankScreen() throws {
        let (container, ctx) = try E3Test.fixture()
        _ = container
        defer { StreetEvents.reset() }
        let I = MockupFixture.IDs.self
        // 别人欠我 4 张 £286：阿明 24（AA）· 小周 24（AA）· 小李 200（借出）· 公司 38（报销）。
        let owed = IOUEngine.owedToMe(context: ctx)
        #expect(owed.map(\.id) == [I.iouMing, I.iouZhou, I.iouLi, I.claimUber])
        #expect(owed.map(\.kind) == [.split, .split, .lent, .claim])
        #expect(owed.map { E3Test.cents($0.amount) } == [2400, 2400, 20000, 3800])
        #expect(owed[0].who == "阿明")
        #expect(owed[0].splitSourceID == I.aaMine)
        #expect(owed[3].who == L("公司", "Work"))
        #expect(owed[3].merchant == "Uber")
        #expect(owed[3].shopName == "Travel")
        // 我欠别人 1 张：小王 · 借的 £500 · 还了 £200 · 剩 £300。
        let owe = IOUEngine.iOwe(context: ctx)
        #expect(owe.map(\.id) == [I.iouWangBorrowed])
        let wang = try #require(owe.first)
        #expect(wang.kind == .borrowed)
        #expect(E3Test.cents(wang.amount) == 30000)
        #expect(E3Test.cents(wang.original) == 50000)
        #expect(E3Test.cents(wang.repaid) == 20000)
        #expect(wang.repayments.map(\.id) == [I.iouWangRepaid])
        // 收回来的 · 本月 1 张：Sam +24（AA）。
        let received = IOUEngine.receivedThisMonth(context: ctx, now: MockupFixture.now, billingDay: 1)
        #expect(received.map(\.id) == [I.iouSamRepaid])
        #expect(received.first?.iouID == I.iouSam)
        #expect(received.first?.kind == .split)
        #expect(received.first?.who == "Sam")
        #expect(IOUEngine.repaidThisMonth(context: ctx, now: MockupFixture.now, billingDay: 1).map(\.id) == [I.iouWangRepaid])
        // 黑块：£286 · 4 张 / 我欠 £300 · 1 张 / 本月收回 £24 · 还了 £200。
        let sum = IOUEngine.summary(currency: "GBP", context: ctx, now: MockupFixture.now, billingDay: 1)
        #expect(E3Test.cents(sum.owedToMe) == 28600)
        #expect(sum.owedCount == 4)
        #expect(E3Test.cents(sum.iOwe) == 30000)
        #expect(sum.iOweCount == 1)
        #expect(E3Test.cents(sum.received) == 2400)
        #expect(E3Test.cents(sum.repaid) == 20000)
        // 37 屏那一张；结清了的 Sam 也查得到（金额 0）。
        #expect(E3Test.cents(IOUEngine.row(I.iouMing, context: ctx)?.amount ?? -1) == 2400)
        #expect(IOUEngine.row(I.iouSam, context: ctx)?.amount == 0)
        #expect(IOUEngine.splitDebts(of: I.aaMine, context: ctx).count == 3)
    }

    // MARK: - 借出 → 欠我；部分还；还清

    @Test func lendThenGetPaidBackInParts() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        let stamps = FakeStamps()
        defer { StreetEvents.reset() }
        let add = try IOUEngine.addIOU(.owedToMe, who: "小李", amount: 500, currency: "GBP",
                                       note: "借给他的 · 说月底还", context: ctx, now: now)
        #expect(add.changeKind == .addIOU)
        let iou = try #require(E3Test.transactions(ctx).first)
        #expect(iou.kind == .loanOut)
        #expect(E3Test.cents(iou.amount) == 50000)
        #expect(iou.category == DefaultShops.bankCategoryName)
        #expect(E3Test.shopCount(ctx) == 9)
        #expect(IOUEngine.owedToMe(context: ctx).map { E3Test.cents($0.amount) } == [50000])

        // 收到 200 ⇒ 剩 300。
        let part = try IOUEngine.settle(iou.id, amount: 200, note: "转账收到了", context: ctx, now: now)
        #expect(part.changeKind == .settleIOU)
        let repay = try #require(E3Test.transactions(ctx).first { $0.kind == .loanRepay })
        #expect(E3Test.cents(repay.amount) == -20000)             // 钱回来了 = 负数
        #expect(repay.splitSourceID == iou.id)
        #expect(repay.settledAt == nil)
        #expect(repay.source == ReceiptSource.settlement)
        #expect(repay.merchant == "小李")
        #expect(part.awardIDs.count == 2)                         // 收到了也盖章（它是一条记录）+ 写了一句那一枚
        let row = try #require(IOUEngine.owedToMe(context: ctx).first)
        #expect(E3Test.cents(row.amount) == 30000)
        #expect(E3Test.cents(row.repaid) == 20000)
        #expect(throws: IOUEngine.Refusal.overpaid) {
            try IOUEngine.settle(iou.id, amount: 400, context: ctx, now: self.now)
        }

        // 收到剩下的 300 ⇒ 结清：欠条和两张还款都盖结清，单子上没了，「收回来的」两张。
        let later = E3Test.date(2026, 11, 25, 9, 0)
        try IOUEngine.settle(iou.id, amount: 300, context: ctx, now: later)
        #expect(IOUEngine.owedToMe(context: ctx).isEmpty)
        #expect(iou.settledAt == later)
        #expect(E3Test.transactions(ctx).filter { $0.kind == .loanRepay }.allSatisfy { $0.settledAt == later })
        let back = IOUEngine.receivedThisMonth(context: ctx, now: later, billingDay: 1)
        #expect(back.map { E3Test.cents($0.amount) } == [30000, 20000])
        #expect(back.allSatisfy { $0.iouID == iou.id && $0.kind == .lent })
        #expect(throws: IOUEngine.Refusal.alreadySettled) {
            try IOUEngine.settle(iou.id, amount: 1, context: ctx, now: later)
        }
        #expect(stamps.written.count == 3)
    }

    // MARK: - 借入 → 我欠；还 200 剩 300

    @Test func borrowThenRepayTwoHundred() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        try IOUEngine.addIOU(.iOwe, who: "小王", amount: 500, currency: "GBP", date: E3Test.date(2026, 11, 2, 13, 0),
                             context: ctx, now: E3Test.date(2026, 11, 2, 13, 0))
        let iou = try #require(E3Test.transactions(ctx).first)
        #expect(E3Test.cents(iou.amount) == -50000)               // 借入 = loanOut 负数（1.0 的表达）
        #expect(IOUEngine.owedToMe(context: ctx).isEmpty)
        let paid = try IOUEngine.settle(iou.id, amount: 200, context: ctx, now: E3Test.date(2026, 11, 15, 12, 0))
        #expect(paid.titleZh.hasPrefix("还了"))
        let repay = try #require(E3Test.transactions(ctx).first { $0.kind == .loanRepay })
        #expect(E3Test.cents(repay.amount) == 20000)              // 我还出去 = 正数
        let row = try #require(IOUEngine.iOwe(context: ctx).first)
        #expect(E3Test.cents(row.amount) == 30000)
        #expect(row.direction == .iOwe)
        #expect(IOUEngine.repaidThisMonth(context: ctx, now: now, billingDay: 1).map { E3Test.cents($0.amount) } == [20000])
        #expect(IOUEngine.receivedThisMonth(context: ctx, now: now, billingDay: 1).isEmpty)
        // 改金额（37「改金额」）：原额 450 ⇒ 剩 250；改到比已还还少拒。
        try IOUEngine.editIOU(iou.id, amount: 450, context: ctx, now: now)
        #expect(E3Test.cents(iou.amount) == -45000)
        #expect(E3Test.cents(IOUEngine.iOwe(context: ctx).first?.amount ?? 0) == 25000)
        #expect(throws: IOUEngine.Refusal.overpaid) { try IOUEngine.editIOU(iou.id, amount: 100, context: ctx, now: self.now) }
    }

    @Test func unlinkedRepaymentsGoOldestFirst() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        let tm = TransactionManager(context: ctx)
        let first = try tm.insertBankRow(.init(amount: 200, currency: "GBP", merchant: "阿明", date: E3Test.date(2026, 11, 1),
                                               category: "Bank", entryKind: .loanOut), now: now)
        let second = try tm.insertBankRow(.init(amount: 100, currency: "GBP", merchant: "阿明", date: E3Test.date(2026, 11, 5),
                                                category: "Bank", entryKind: .loanOut), now: now)
        // 掌柜旧路写的还款没挂欠条：250 ⇒ 先抵 11.01 那张 200，剩 50 抵 11.05 那张。
        _ = try tm.insertBankRow(.init(amount: -250, currency: "GBP", merchant: "阿明 ", date: E3Test.date(2026, 11, 10),
                                       category: "Bank", entryKind: .loanRepay), now: now)
        try ctx.save()
        let owed = IOUEngine.owedToMe(context: ctx)
        #expect(owed.map(\.id) == [second.id])
        #expect(E3Test.cents(owed.first?.amount ?? 0) == 5000)
        #expect(IOUEngine.row(first.id, context: ctx)?.remaining == 0)
    }

    // MARK: - AA：96 四人 ⇒ 我的 24 + 三张 24

    @Test func splittingNinetySixFourWays() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        let stamps = FakeStamps()
        defer { StreetEvents.reset() }
        let at = E3Test.date(2026, 11, 22, 19, 40)
        let input = AASplitInput(total: 96, currencyCode: "GBP", people: 4, names: ["阿明", "小周", "Sam"],
                                 shopName: "吃饭", merchant: "Nando's", date: at, note: "和同事 · 阿明 小周 Sam",
                                 source: ReceiptSource.keeper, actor: .keeper)
        let (mine, debts) = try IOUEngine.createAA(from: input, context: ctx, now: at)
        #expect(E3Test.cents(mine.amount) == 2400)
        #expect(mine.isAA)
        #expect(mine.entryKind == nil)                             // 我的那份是普通小票：进店、扣电力
        #expect(mine.category == "Food")
        #expect(mine.merchant == "Nando's")
        #expect(debts.count == 3)
        #expect(debts.map { E3Test.cents($0.amount) } == [2400, 2400, 2400])
        #expect(debts.map(\.merchant) == ["阿明", "小周", "Sam"])
        #expect(debts.allSatisfy { $0.kind == .loanOut && $0.splitSourceID == mine.id
                                   && $0.category == DefaultShops.bankCategoryName && $0.date == at })
        #expect(E3Test.cents(mine.amount + debts.reduce(0) { $0 + $1.amount }) == 9600)
        // 一条回执；只有我那张盖章（E1 不给 AA 伴行发章）。
        let record = try #require(HistoryEngine.recent(limit: 1, context: ctx).first)
        #expect(record.changeKind == .addReceipt)
        #expect(record.changeActor == .keeper)
        #expect(record.awardIDs.count == 2)                       // 我那张：一枚章 + 写了一句那一枚
        #expect(E3Test.opNames(record) == ["deleteTransaction", "deleteTransaction", "deleteTransaction",
                                           "deleteTransaction", "revokeAwards"])
        #expect(stamps.written.count == 4)
        #expect(IOUEngine.owedToMe(context: ctx).map(\.kind) == [.split, .split, .split])
        #expect(IOUEngine.splitDebts(of: mine.id, context: ctx).count == 3)
        // 撤销：四张都没了。
        try FakeUndo.apply(record, context: ctx)
        #expect(E3Test.transactions(ctx).isEmpty)
    }

    @Test func aaShareArithmetic() throws {
        func shares(_ total: Double, _ people: Int, mine: Double? = nil) throws -> [Int] {
            let s = try IOUEngine.aaShares(AASplitInput(total: total, currencyCode: "GBP", people: people, mine: mine,
                                                        shopName: "Food", merchant: "X", date: now))
            return [E3Test.cents(s.mine)] + s.others.map(E3Test.cents)
        }
        #expect(try shares(96, 4) == [2400, 2400, 2400, 2400])
        #expect(try shares(100, 3) == [3334, 3333, 3333])          // 零头归垫钱的我（1.0 AASplit.share）
        #expect(try shares(100, 3, mine: 40) == [4000, 3000, 3000])
        #expect(try shares(10, 4, mine: 3) == [300, 234, 233, 233])  // 自定我的那份：剩下的零头给排在前面的人
        #expect(throws: IOUEngine.Refusal.invalidPeople) { _ = try shares(10, 1) }
        #expect(throws: IOUEngine.Refusal.invalidShare) { _ = try shares(10, 3, mine: 10) }
        #expect(throws: IOUEngine.Refusal.invalidShare) { _ = try shares(0.02, 3) }
    }

    @Test func unnamedPeopleAndSomeoneElsePaying() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        let at = E3Test.date(2026, 11, 22, 19, 40)
        let (_, debts) = try IOUEngine.createAA(from: AASplitInput(total: 60, currencyCode: "GBP", people: 3, names: ["阿明"],
                                                                    shopName: "Food", merchant: "Pizza", date: at),
                                                 context: ctx, now: at)
        #expect(debts.map(\.merchant) == ["阿明", IOUEngine.aaPlaceholderName(3)])
        #expect(IOUEngine.aaPlaceholderName(2, lang: "zh-Hans") == "第 2 位")
        #expect(IOUEngine.aaPlaceholderName(2, lang: "en") == "Person 2")
        // 别人付的：我的那份进店，欠付钱的那人一张（借入，负数）。
        let (mine, owe) = try IOUEngine.createAA(from: AASplitInput(total: 96, currencyCode: "GBP", people: 4,
                                                                     payerIsMe: false, payerName: "小周",
                                                                     shopName: "Food", merchant: "Nando's", date: at),
                                                  context: ctx, now: at)
        #expect(E3Test.cents(mine.amount) == 2400)
        #expect(owe.map { E3Test.cents($0.amount) } == [-2400])
        #expect(IOUEngine.iOwe(context: ctx).map(\.who) == ["小周"])
        #expect(throws: IOUEngine.Refusal.missingPayer) {
            try IOUEngine.createAA(from: AASplitInput(total: 30, currencyCode: "GBP", people: 2, payerIsMe: false,
                                                      shopName: "Food", merchant: "Y", date: at), context: ctx, now: at)
        }
    }

    // MARK: - 报销：实收 30 对 38 ⇒ 差 8 回出行铺、算垫付那天

    @Test func claimPaidShortGoesBackToTheShopOnTheClaimDay() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        let stamps = FakeStamps()
        defer { StreetEvents.reset() }
        let uber = try claim(ctx)
        #expect(IOUEngine.owedToMe(context: ctx).map(\.id) == [uber.id])

        let record = try IOUEngine.claimPaid(uber.id, received: 30, context: ctx, now: now)
        #expect(record.changeKind == .claimPaid)
        // 回款行 = 1.0 C 案：reimbursable 负数、商户「公司」、店 = 原店、结清时刻与报销那张同一刻、不挂 splitSourceID。
        let green = try #require(E3Test.transactions(ctx).first { $0.kind == .reimbursable && $0.amount < 0 })
        #expect(E3Test.cents(green.amount) == -3000)              // 到账 +£30（绿色）
        #expect(green.merchant == L("公司", "Work"))
        #expect(green.date == now)
        #expect(green.settledAt == now)
        #expect(green.settledAt == uber.settledAt)
        #expect(green.splitSourceID == nil)
        #expect(green.category == "Travel")
        #expect(green.note == nil)                                // 不写备注：E1 不多发「写了一句」那一枚
        #expect(green.source == ReceiptSource.settlement)
        #expect(ExpenseClaimLedger.isRepayment(green))            // 1.0 认得它是回款行
        #expect(IOULedger.buckets(E3Test.transactions(ctx)).isEmpty)   // 1.0 的借贷桶里没有「公司」
        #expect(ExpenseClaimLedger.outstanding(E3Test.transactions(ctx)).isEmpty)
        let adjust = try #require(E3Test.transactions(ctx).first { $0.source == BankKit.settlementAdjust })
        #expect(E3Test.cents(adjust.amount) == 800)               // 差的 £8
        #expect(adjust.entryKind == nil)                          // 普通小票：进电力
        #expect(adjust.category == "Travel")                      // 回出行铺
        #expect(adjust.merchant == "Uber")
        #expect(adjust.date == E3Test.date(2026, 11, 19, 9, 10))  // 算垫付那天
        #expect(uber.settledAt == now)
        #expect(uber.kind == .reimbursable)
        // 绿色那张盖章、差额那张不盖；报销那张（备注「出差」，直接插进库时没发过章）被 receiptPatched 补了「写了一句」那一枚，
        // 也收进这条回执（撤销时一起收回）。
        #expect(record.awardIDs.count == 2)
        #expect(Set(stamps.written) == Set([green.id, adjust.id]))
        #expect(stamps.patched == [uber.id])
        #expect(IOUEngine.owedToMe(context: ctx).isEmpty)
        let received = IOUEngine.receivedThisMonth(context: ctx, now: now, billingDay: 1)
        #expect(received.map(\.kind) == [.claim])
        #expect(received.first?.iouID == uber.id)
        #expect(E3Test.cents(received.first?.amount ?? 0) == 3000)
        // 撤销：两张没了，报销回到等打款。
        try FakeUndo.apply(record, context: ctx)
        #expect(E3Test.transactions(ctx).map(\.id) == [uber.id])
        #expect(uber.settledAt == nil)
        #expect(IOUEngine.owedToMe(context: ctx).map(\.id) == [uber.id])
    }

    @Test func claimPaidInFullOverpaidAndZero() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        let full = try claim(ctx)
        try IOUEngine.claimPaid(full.id, received: nil, context: ctx, now: now)
        #expect(E3Test.transactions(ctx).filter { $0.source == BankKit.settlementAdjust }.isEmpty)
        #expect(E3Test.transactions(ctx).contains { $0.kind == .reimbursable && E3Test.cents($0.amount) == -3800 })
        #expect(throws: ExpenseClaimLedger.Refusal.alreadySettled) {
            try IOUEngine.claimPaid(full.id, received: nil, context: ctx, now: self.now)
        }

        let over = try claim(ctx)
        #expect(throws: ExpenseClaimLedger.Refusal.overpaid) {
            try IOUEngine.claimPaid(over.id, received: 40, context: ctx, now: self.now)
        }
        #expect(over.settledAt == nil)

        // 实收 0：没有绿色那张，整笔 £38 回出行铺。
        try IOUEngine.settle(over.id, amount: 0.001, context: ctx, now: now)   // 不足一个最小单位 = 实收 0
        let adjust = try #require(E3Test.transactions(ctx).first { $0.source == BankKit.settlementAdjust })
        #expect(E3Test.cents(adjust.amount) == 3800)
        #expect(E3Test.transactions(ctx).filter { $0.kind == .reimbursable && $0.amount < 0 }.count == 1)
        #expect(over.settledAt == now)
        #expect(E3Test.transactions(ctx).allSatisfy { $0.kind != .loanRepay })
    }

    @Test func legacyClaimRepaymentRowsFindTheirClaim() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        // 1.0 C 案原样写下的回款行（商户照抄垫付行、结清时刻同一刻、没有 splitSourceID）：按结清时刻认回那张报销。
        let uber = try claim(ctx)
        uber.settledAt = now
        _ = try TransactionManager(context: ctx).insertBankRow(
            .init(amount: -38, currency: "GBP", merchant: "Uber", date: now, category: "Travel",
                  note: "报销回款", entryKind: .reimbursable, settledAt: now), now: now)
        try ctx.save()
        let received = IOUEngine.receivedThisMonth(context: ctx, now: now, billingDay: 1)
        #expect(received.map(\.kind) == [.claim])
        #expect(received.first?.iouID == uber.id)
        #expect(received.first?.who == L("公司", "Work"))
        #expect(IOUEngine.row(uber.id, context: ctx)?.repayments.count == 1)
        #expect(IOUEngine.owedToMe(context: ctx).isEmpty)
    }

    @Test func markAndDropAClaim() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        let stamps = FakeStamps()
        defer { StreetEvents.reset() }
        let tx = try TransactionManager(context: ctx).insertBankRow(
            .init(amount: 38, currency: "GBP", merchant: "Uber", date: E3Test.date(2026, 11, 19, 9, 10), category: "Travel"),
            now: now)
        try ctx.save()
        let mark = try IOUEngine.markClaim(tx.id, context: ctx)
        #expect(mark.changeKind == .addSticker)
        #expect(tx.isClaim)
        #expect(tx.category == "Travel")                          // 店名不动，档位挪进钱庄
        #expect(!tx.countsTowardSpending)
        #expect(IOUEngine.owedToMe(context: ctx).map(\.kind) == [.claim])

        let drop = try IOUEngine.claimDropped(tx.id, context: ctx)
        #expect(drop.changeKind == .claimDropped)
        #expect(tx.entryKind == nil)                               // 不报了 · 全记回出行铺
        #expect(tx.countsTowardSpending)
        #expect(IOUEngine.owedToMe(context: ctx).isEmpty)
        #expect(stamps.patched == [tx.id, tx.id])
        try FakeUndo.apply(drop, context: ctx)
        #expect(tx.isClaim)
        #expect(throws: IOUEngine.Refusal.notAnIOU) { try IOUEngine.deleteIOU(tx.id, context: ctx) }
    }

    // MARK: - 撤销：还清 / 删欠条

    @Test func undoingSettleAndDeleteRestoresTheIOU() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        _ = FakeStamps()
        defer { StreetEvents.reset() }
        try IOUEngine.addIOU(.owedToMe, who: "小李", amount: 200, currency: "GBP", context: ctx, now: now)
        let iou = try #require(E3Test.transactions(ctx).first)
        let settle = try IOUEngine.settle(iou.id, amount: 200, context: ctx, now: now)
        #expect(iou.settledAt == now)
        #expect(E3Test.opNames(settle) == ["deleteTransaction", "patchTransaction", "revokeAwards"])
        try FakeUndo.apply(settle, context: ctx)
        #expect(iou.settledAt == nil)
        #expect(E3Test.transactions(ctx).count == 1)
        #expect(IOUEngine.owedToMe(context: ctx).map { E3Test.cents($0.amount) } == [20000])

        // 删欠条（连同挂在它上面的还款）；撤销整行回来（同 id），收掉的章也回来。
        try IOUEngine.settle(iou.id, amount: 50, context: ctx, now: now)
        let activeBefore = E3Test.awards(ctx).filter { $0.revokedAt == nil }.count
        let deleted = try IOUEngine.deleteIOU(iou.id, context: ctx)
        #expect(deleted.changeKind == .deleteIOU)
        #expect(E3Test.transactions(ctx).isEmpty)
        #expect(E3Test.opNames(deleted).contains("restoreAwards"))
        try FakeUndo.apply(deleted, context: ctx)
        #expect(E3Test.transactions(ctx).count == 2)
        #expect(E3Test.cents(IOUEngine.owedToMe(context: ctx).first?.amount ?? 0) == 15000)
        #expect(E3Test.awards(ctx).filter { $0.revokedAt == nil }.count == activeBefore)
    }

    @Test func nudgeImageIsACard() throws {
        let (container, ctx) = try E3Test.fixture()
        _ = container
        defer { StreetEvents.reset() }
        let image = IOUEngine.nudgeImage(MockupFixture.IDs.iouMing, context: ctx)
        #expect(image.size == CGSize(width: 360, height: 460))
        #expect(IOUEngine.nudgeImage(UUID(), context: ctx).size == CGSize(width: 360, height: 460))
    }
}
