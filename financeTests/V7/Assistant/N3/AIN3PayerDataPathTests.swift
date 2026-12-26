//
//  AIN3PayerDataPathTests.swift
//  financeTests · v7 AI 接口批 · 第二轮 · 单元 N3：「别人付的」的数据通路
//
//  `AASplitDraft.payer`（编解码、`isShareOnly`、`isWritable`）；`ReceiptWriter.pay` 三种形状（我付的 / 别人付的 / 只知道我的那份）
//  各写了哪几行、金额符号、回执、章、撤销全退；删我那份连带欠条；改金额不动欠条（与我付的 AA 同一条规矩）；
//  还钱不算花掉、不进电力；两个方向逐张算、不相抵（RULINGS F3-11 / F3-12 / F3-13）。
//  世界用 U2 的 `U2World`（内存库 + 稿图数据集 + 真 StampEngine 处理器 + 钉住的钟）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIN3PayerDataPathTests {

    private func cents(_ v: Double) -> Int { Int((v * 100).rounded()) }

    private func draft(_ w: U2World, amount: Double, aa: AASplitDraft?, note: String? = nil) throws -> ReceiptDraft {
        let shop = try w.shop("eat")
        return ReceiptDraft(shopID: shop.id, merchant: "Nando's", amount: amount, currencyCode: "GBP",
                            date: MockupFixture.now, note: note, stickers: [.aa], source: ReceiptSource.keeper, aa: aa,
                            shopName: shop.name)
    }

    private func recordCount(_ w: U2World) -> Int { (try? w.ctx.fetchCount(FetchDescriptor<ChangeRecord>())) ?? -1 }
    private func rows(_ w: U2World) -> [String] { w.transactions.map { String(describing: TransactionSnapshot($0)) }.sorted() }

    // MARK: - 类型

    @Test func payerDecodesFromOldDataAndRoundTrips() throws {
        let old = #"{"total":96,"mine":24,"people":4,"names":["阿明"]}"#
        let decoded = try JSONDecoder().decode(AASplitDraft.self, from: Data(old.utf8))
        #expect(decoded.payer == nil)
        #expect(decoded.payerName == nil)
        #expect(decoded.isShareOnly == false)
        #expect(decoded == AASplitDraft(total: 96, mine: 24, people: 4, names: ["阿明"]))

        let other = AASplitDraft.even(total: 96, people: 4, currency: "GBP", payer: "小李")
        let back = try JSONDecoder().decode(AASplitDraft.self, from: JSONEncoder().encode(other))
        #expect(back == other)
        #expect(back.payer == "小李")

        let share = AASplitDraft.shareOnly(mine: 24, payer: " 小李 ")
        let shareBack = try JSONDecoder().decode(AASplitDraft.self, from: JSONEncoder().encode(share))
        #expect(shareBack == share)
        #expect(shareBack.payerName == "小李")
        #expect(shareBack.isShareOnly)
    }

    @Test func shapesAndCounts() {
        let me = AASplitDraft.even(total: 100, people: 3, currency: "GBP")
        #expect(cents(me.mine) == 3334)                  // 零头归垫钱的我
        #expect(me.paidBySomeoneElse == false)
        #expect(me.iouCount == 2)
        #expect(cents(me.othersOwe) == 6666)

        let other = AASplitDraft.even(total: 100, people: 3, currency: "GBP", payer: "小李")
        #expect(cents(other.mine) == 3333)               // 别人付的：基数，零头归付钱的人（同 IOUEngine.aaShares）
        #expect(other.paidBySomeoneElse)
        #expect(other.isShareOnly == false)
        #expect(other.iouCount == 1)
        #expect(other.othersOwe == 0)

        let share = AASplitDraft.shareOnly(mine: 24, payer: "小李")
        #expect(share.isShareOnly)
        #expect(share.total == share.mine)
        #expect(share.people == 1)
        #expect(share.iouCount == 1)
        // 空名字 = 我付的（不是只知道我的那份）。
        #expect(AASplitDraft.shareOnly(mine: 24, payer: "  ").isShareOnly == false)
        #expect(AASplitDraft.shareOnly(mine: 24, payer: "  ").payerName == nil)

        #expect(share.isWritable(currency: "GBP"))
        #expect(other.isWritable(currency: "GBP"))
        #expect(me.isWritable(currency: "GBP"))
        #expect(AASplitDraft.shareOnly(mine: 0.001, payer: "小李").isWritable(currency: "GBP") == false)
        #expect(AASplitDraft(total: 96, mine: 96, people: 4).isWritable(currency: "GBP") == false)
    }

    // MARK: - 写：三种形状

    @Test func paidByMeIsUnchanged() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let before = recordCount(w)
        let p = try ReceiptWriter.pay(try draft(w, amount: 96, aa: .even(total: 96, people: 4, currency: "GBP", names: ["阿明", "小周", "Sam"])),
                                      shop: try w.shop("eat"), learn: false, context: w.ctx, now: MockupFixture.now)
        let mine = try #require(w.tx(p.receiptID))
        #expect(cents(mine.amount) == 2400)
        #expect(p.debtIDs.compactMap { w.tx($0) }.map { cents($0.amount) } == [2400, 2400, 2400])
        #expect(recordCount(w) == before + 1)
        let recordID = try #require(p.recordIDs.first)
        let record = try #require(HistoryEngine.record(id: recordID, context: w.ctx))
        #expect(record.titleZh == "AA · Nando's £96.00")
    }

    @Test func someoneElsePaidFromTheDraftAlone() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let before = recordCount(w)
        let rowsBefore = rows(w)
        let p = try ReceiptWriter.pay(try draft(w, amount: 96, aa: .even(total: 96, people: 4, currency: "GBP", payer: "小李")),
                                      shop: try w.shop("eat"), learn: false, context: w.ctx, now: MockupFixture.now)
        let mine = try #require(w.tx(p.receiptID))
        #expect(cents(mine.amount) == 2400)
        #expect(mine.isAA)
        #expect(mine.entryKind == nil)                   // 普通小票：进店、扣电力
        #expect(mine.category == "Food")
        #expect(p.debtIDs.count == 1)
        let firstDebt = try #require(p.debtIDs.first)
        let debt = try #require(w.tx(firstDebt))
        #expect(cents(debt.amount) == -2400)             // 我欠 = loanOut 负数
        #expect(debt.kind == .loanOut)
        #expect(debt.merchant == "小李")
        #expect(debt.splitSourceID == mine.id)
        #expect(recordCount(w) == before + 1)
        let recordID = try #require(p.recordIDs.first)
        let record = try #require(HistoryEngine.record(id: recordID, context: w.ctx))
        #expect(record.changeActor == .keeper)
        #expect(record.titleZh == "AA · Nando's £96.00")
        #expect(record.detailZh == "吃饭铺 £24.00 · 欠小李 £24.00")
        #expect(Set(record.entityIDs) == [mine.id, debt.id])
        // 章只盖我那份。
        #expect(w.activeAwards(mine.id).isEmpty == false)
        #expect(w.activeAwards(debt.id).isEmpty)
        #expect(IOUEngine.iOwe(context: w.ctx).contains { $0.iouID == debt.id && $0.kind == .split && cents($0.amount) == 2400 })

        // 撤销一次：两张都没了、章收回、整本回到写之前。
        try ReceiptWriter.undoPayment(receiptID: mine.id, context: w.ctx)
        #expect(rows(w) == rowsBefore)
        #expect(w.activeAwards(mine.id).isEmpty)
    }

    @Test func explicitParametersStillWorkAndMatchTheDraftField() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let viaParams = try ReceiptWriter.pay(try draft(w, amount: 96, aa: .even(total: 96, people: 4, currency: "GBP")),
                                              shop: try w.shop("eat"), learn: false, payerIsMe: false, payerName: "Sam",
                                              context: w.ctx, now: MockupFixture.now)
        let viaDraft = try ReceiptWriter.pay(try draft(w, amount: 96, aa: .even(total: 96, people: 4, currency: "GBP", payer: "Sam")),
                                             shop: try w.shop("eat"), learn: false, context: w.ctx, now: MockupFixture.now)
        func shape(_ p: ReceiptWriter.Payment) -> [String] {
            ([p.receiptID] + p.debtIDs).compactMap { w.tx($0) }
                .map { "\($0.merchant)|\(cents($0.amount))|\($0.entryKind ?? "-")|\($0.splitTag ?? "-")" }
        }
        #expect(shape(viaParams) == shape(viaDraft))
        #expect(shape(viaDraft) == ["Nando's|2400|-|shared", "Sam|-2400|loanOut|-"])
        // 显式 payerIsMe: false 但哪儿都没写名字：照旧拒（missingPayer）。
        #expect(throws: IOUEngine.Refusal.missingPayer) {
            try ReceiptWriter.pay(try draft(w, amount: 96, aa: .even(total: 96, people: 4, currency: "GBP")),
                                  shop: try w.shop("eat"), learn: false, payerIsMe: false, payerName: "  ",
                                  context: w.ctx, now: MockupFixture.now)
        }
    }

    @Test func shareOnlyWritesMyShareAndOneIOweIOUInOneRecord() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let before = recordCount(w)
        let rowsBefore = rows(w)
        let summaryBefore = IOUEngine.summary(currency: "GBP", context: w.ctx)
        let p = try ReceiptWriter.pay(try draft(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小李"), note: "和同事"),
                                      shop: try w.shop("eat"), learn: false, context: w.ctx, now: MockupFixture.now)
        let mine = try #require(w.tx(p.receiptID))
        #expect(cents(mine.amount) == 2400)
        #expect(mine.isAA)
        #expect(mine.entryKind == nil)
        #expect(mine.category == "Food")
        #expect(mine.note == "和同事")
        let firstDebt = try #require(p.debtIDs.first)
        let debt = try #require(w.tx(firstDebt))
        #expect(p.debtIDs.count == 1)
        #expect(cents(debt.amount) == -2400)
        #expect(debt.kind == .loanOut)
        #expect(debt.merchant == "小李")
        #expect(debt.splitSourceID == mine.id)
        #expect(debt.category == DefaultShops.bankCategoryName)
        // 不写人数；备注按写下那一刻的语言冻结（同 createAA 的「Nando's · 4 人 AA」，测试宿主是英文）。
        #expect(debt.note == L("Nando's · AA", "Nando's · split"))
        // 一条回执。标题 / 小字不写「一共」和人数。
        #expect(recordCount(w) == before + 1)
        #expect(p.recordIDs.count == 1)
        let recordID = try #require(p.recordIDs.first)
        let record = try #require(HistoryEngine.record(id: recordID, context: w.ctx))
        #expect(record.changeKind == .addReceipt)
        #expect(record.changeActor == .keeper)
        #expect(record.titleZh == "AA · Nando's")
        #expect(record.titleEn == "Split · Nando's")
        #expect(record.detailZh == "吃饭铺 £24.00 · 欠小李 £24.00")
        #expect(record.detailEn == "Food £24.00 · owe 小李 £24.00")
        #expect(Set(record.entityIDs) == [mine.id, debt.id])
        let stamps = w.activeAwards(mine.id).map(\.id)
        #expect(stamps.isEmpty == false)                // 照常盖章（写了一句那一枚也在）
        #expect(Set(record.awardIDs) == Set(stamps))
        #expect(w.activeAwards(debt.id).isEmpty)
        // 钱庄：我欠别人多一张 £24，别人欠我不动。
        let after = IOUEngine.summary(currency: "GBP", context: w.ctx)
        #expect(cents(after.iOwe - summaryBefore.iOwe) == 2400)
        #expect(after.iOweCount == summaryBefore.iOweCount + 1)
        #expect(after.owedToMe == summaryBefore.owedToMe)

        // 撤销一次全退：两张没了、章收回、钱庄合计回到写之前。
        try ReceiptWriter.undoPayment(receiptID: mine.id, context: w.ctx)
        #expect(rows(w) == rowsBefore)
        #expect(w.activeAwards(mine.id).isEmpty)
        #expect(IOUEngine.summary(currency: "GBP", context: w.ctx) == summaryBefore)
    }

    @Test func shareOnlyRefusesWithoutAPayer() throws {
        let w = try U2World()
        defer { w.tearDown() }
        #expect(throws: IOUEngine.Refusal.missingPayer) {
            try ReceiptWriter.pay(try draft(w, amount: 24, aa: AASplitDraft(total: 24, mine: 24, people: 1)),
                                  shop: try w.shop("eat"), learn: false, payerIsMe: false, payerName: nil,
                                  context: w.ctx, now: MockupFixture.now)
        }
        #expect(throws: IOUEngine.Refusal.missingPayer) {
            try IOUEngine.createOwedShare(from: AASplitInput(total: 24, currencyCode: "GBP", people: 1, payerIsMe: false,
                                                             shopName: "Food", merchant: "X", date: MockupFixture.now),
                                          context: w.ctx, now: MockupFixture.now)
        }
        #expect(throws: (any Error).self) {
            try IOUEngine.createOwedShare(from: AASplitInput(total: 0.001, currencyCode: "GBP", people: 1, payerIsMe: false,
                                                             payerName: "小李", shopName: "Food", merchant: "X",
                                                             date: MockupFixture.now),
                                          context: w.ctx, now: MockupFixture.now)
        }
    }

    // MARK: - 删 / 改

    @Test func deletingMyShareTakesTheIOweIOUAndUndoBringsBothBack() throws {
        for aa in [AASplitDraft.even(total: 96, people: 4, currency: "GBP", payer: "小李"), .shareOnly(mine: 24, payer: "小李")] {
            let w = try U2World()
            defer { w.tearDown() }
            let p = try ReceiptWriter.pay(try draft(w, amount: aa.total, aa: aa), shop: try w.shop("eat"), learn: false,
                                          context: w.ctx, now: MockupFixture.now)
            let mine = try #require(w.tx(p.receiptID))
            let debtID = try #require(p.debtIDs.first)
            let rowsBefore = rows(w)
            let cascade = IOUEngine.deleteCascade(of: mine.id, context: w.ctx)
            #expect(cascade.removedIDs == [debtID])
            #expect(cascade.removed.first?.direction == .iOwe)
            #expect(cascade.lines(lang: "zh-Hans").first?.v == "一起删 1 张 · 欠小李 £24.00")
            let record = try ReceiptWriter.delete(mine, context: w.ctx)
            #expect(w.tx(mine.id) == nil)
            #expect(w.tx(debtID) == nil)
            #expect(record.detailZh?.hasSuffix(" · 连同 1 张欠条") == true)
            try ReceiptWriter.undo(record, context: w.ctx)
            #expect(rows(w) == rowsBefore)
        }
    }

    @Test func aRepaidIOweIOUStaysWhenMyShareIsDeleted() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let p = try ReceiptWriter.pay(try draft(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小李")), shop: try w.shop("eat"),
                                      learn: false, context: w.ctx, now: MockupFixture.now)
        let debtID = try #require(p.debtIDs.first)
        try IOUEngine.settle(debtID, amount: 10, context: w.ctx, now: MockupFixture.now)
        let mine = try #require(w.tx(p.receiptID))
        let cascade = IOUEngine.deleteCascade(of: mine.id, context: w.ctx)
        #expect(cascade.removed.isEmpty)
        #expect(cascade.kept.map(\.id) == [debtID])
        _ = try ReceiptWriter.delete(mine, context: w.ctx)
        #expect(w.tx(debtID) != nil)
    }

    /// 改我那份的金额：我付的 AA 不重算欠条（C1：聊天改金额卡上印橙线「改金额不会重算欠条」）；
    /// 别人付的两种（写了一共 / 只知道我的那份）欠条跟着改成同一个数（第三轮 S5 · RULINGS F9-64，原来这里钉的是「欠条不动」）。
    @Test func editingMyShareAmountLeavesTheIOUAsForPaidByMe() throws {
        for aa in [AASplitDraft.even(total: 96, people: 4, currency: "GBP"),
                   .even(total: 96, people: 4, currency: "GBP", payer: "小李"), .shareOnly(mine: 24, payer: "小李")] {
            let w = try U2World()
            defer { w.tearDown() }
            let p = try ReceiptWriter.pay(try draft(w, amount: aa.total, aa: aa), shop: try w.shop("eat"), learn: false,
                                          context: w.ctx, now: MockupFixture.now)
            let mine = try #require(w.tx(p.receiptID))
            let debtsBefore = p.debtIDs.compactMap { w.tx($0) }.map { cents($0.amount) }
            try ReceiptWriter.editAmount(mine, to: 30, context: w.ctx)
            #expect(cents(mine.amount) == 3000)
            #expect(mine.isAA)
            let debtsAfter = p.debtIDs.compactMap { w.tx($0) }.map { cents($0.amount) }
            if aa.payer == nil {
                #expect(debtsAfter == debtsBefore)                      // 我付的：别人欠我的那几张不动
            } else {
                #expect(debtsAfter == [-3000])                          // 别人付的：我欠付钱那人的那一张跟着改成 £30
            }
        }
    }

    // MARK: - 还钱：不算花掉、不进电力；两个方向不相抵

    @Test func repayingDoesNotCountAsSpendingAndDirectionsNeverNet() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let powerBefore = try #require(PowerEngine.status(context: w.ctx))
        let p = try ReceiptWriter.pay(try draft(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小李")), shop: try w.shop("eat"),
                                      learn: false, context: w.ctx, now: MockupFixture.now)
        // 吃饭那天算花掉：电力扣我的那份。
        let powerAfterMeal = try #require(PowerEngine.status(context: w.ctx))
        #expect(cents(powerAfterMeal.spent - powerBefore.spent) == 2400)
        let eatMonth = { StreetEngine.shops(currency: "GBP", context: w.ctx).first { ReceiptRules.sameShop($0.category.name, "Food") }?.monthTotal ?? -1 }
        let eatAfterMeal = eatMonth()

        // 小李（夹具）还欠我 £200；我又欠他 £24 —— 逐张算，不相抵。
        let summary = IOUEngine.summary(currency: "GBP", context: w.ctx)
        let li = IOUEngine.owedToMe(context: w.ctx).filter { $0.who == "小李" }
        #expect(li.map { cents($0.amount) } == [20000])
        #expect(IOUEngine.iOwe(context: w.ctx).filter { $0.who == "小李" }.map { cents($0.amount) } == [2400])

        // 还小李 24（弹层上按「还了」= settle）：电力、店里本月都不动；只是钱庄那张摘下。
        let debtID = try #require(p.debtIDs.first)
        try IOUEngine.settle(debtID, amount: 24, context: w.ctx, now: MockupFixture.now)
        let powerAfterRepay = try #require(PowerEngine.status(context: w.ctx))
        #expect(powerAfterRepay.spent == powerAfterMeal.spent)
        #expect(powerAfterRepay.left == powerAfterMeal.left)
        #expect(eatMonth() == eatAfterMeal)
        let after = IOUEngine.summary(currency: "GBP", context: w.ctx)
        #expect(cents(summary.iOwe - after.iOwe) == 2400)
        #expect(after.owedToMe == summary.owedToMe)       // 他欠我的 £200 一分没少
        #expect(IOUEngine.owedToMe(context: w.ctx).filter { $0.who == "小李" }.map { cents($0.amount) } == [20000])
    }
}
