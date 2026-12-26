//
//  AIX1DeleteCascadeTests.swift
//  financeTests · v7 AI 接口批 · 补漏单元 X1：删 AA 小票连带欠条（`ReceiptWriter.delete` + 47 屏后果单子）
//
//  用户 2026-10-01 裁定：AA 支出没了，它的欠账不能留着 —— 一起删、确认面点名；还过钱的（结清 / 收了一部分）不删。
//  这里测写入那一侧（一条回执、撤销全部回来、钱庄合计回到删之前、非 AA 一字不变）和 47 屏单子上的点名文字。
//  世界用 U2 的 `U2World`（内存库 + 稿图数据集 + 真 StampEngine 处理器 + 钉住的钟）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIX1DeleteCascadeTests {

    /// 记一张 96 的四人 AA（我付的，另外三位 阿杰 / 小美 / Kai），返回我那份和三张欠条。
    private func aa(_ w: U2World, names: [String] = ["阿杰", "小美", "Kai"]) throws -> (mine: Transaction, debts: [Transaction]) {
        let shop = try w.shop("eat")
        let p = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: "火锅", amount: 96, currencyCode: "GBP",
                                                   date: MockupFixture.now, stickers: [.aa], source: ReceiptSource.manual,
                                                   aa: AASplitDraft.even(total: 96, people: 4, currency: "GBP", names: names)),
                                      shop: shop, learn: false, context: w.ctx, now: MockupFixture.now)
        let mine = try #require(w.tx(p.receiptID))
        let debts = p.debtIDs.compactMap { w.tx($0) }
        try #require(debts.count == names.count)
        return (mine, debts)
    }

    /// 整本小票的样子（排好序的整行快照）。
    private func rows(_ w: U2World) -> [String] {
        w.transactions.map { String(describing: TransactionSnapshot($0)) }.sorted()
    }

    private func recordCount(_ w: U2World) -> Int { (try? w.ctx.fetchCount(FetchDescriptor<ChangeRecord>())) ?? -1 }

    // MARK: 写入

    @Test func threeDebtsOneRepaidPartlyDeletesTwoAndKeepsOne() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let (mine, debts) = try aa(w)
        // 小美还了一部分（£10 / £24）。
        try IOUEngine.settle(debts[1].id, amount: 10, context: w.ctx, now: MockupFixture.now)
        let repayment = try #require(w.transactions.first { $0.kind == .loanRepay && $0.splitSourceID == debts[1].id })

        let cascade = IOUEngine.deleteCascade(of: mine.id, context: w.ctx)
        // 不比顺序：这三张欠条是测试里现建的，`createdAt` 相同时引擎按 UUID 排（`TransactionManager.splitDebts`），而 UUID 每次随机。
        // 整套一起跑时撞到过 ["Kai", "阿杰"]（总控 11-11）。夹具里固定 UUID 的那几条顺序断言不受影响。
        #expect(Set(cascade.removed.map(\.who)) == ["阿杰", "Kai"])
        #expect(cascade.removed.count == 2)
        #expect(cascade.kept.map(\.who) == ["小美"])
        #expect(cascade.kept.first?.repaid == 10)
        #expect(cascade.kept.first?.settled == false)

        let stamps = w.activeAwards(mine.id).map(\.id)
        #expect(!stamps.isEmpty)
        let summaryBefore = IOUEngine.summary(currency: "GBP", context: w.ctx)
        let rowsBefore = rows(w)
        let recordsBefore = recordCount(w)
        let mineID = mine.id
        let gone = [debts[0].id, debts[2].id]
        let stay = debts[1].id

        let record = try ReceiptWriter.delete(mine, context: w.ctx)
        // 一条回执：小票 + 两张欠条，章收回。
        #expect(recordCount(w) == recordsBefore + 1)
        #expect(record.changeKind == .deleteReceipt)
        #expect(Set(record.entityIDs) == Set([mineID] + gone))
        #expect(record.titleZh == "删了 火锅 £24.00")
        #expect(record.detailZh?.hasSuffix(" · 连同 2 张欠条") == true)
        #expect(record.detailEn?.hasSuffix(" · with 2 IOUs") == true)
        #expect(Set(record.awardIDs) == Set(stamps))
        #expect(w.tx(mineID) == nil)
        #expect(gone.allSatisfy { w.tx($0) == nil })
        #expect(w.tx(stay) != nil)                       // 还过一部分的留着
        #expect(w.tx(repayment.id) != nil)               // 它的还款行也在，不落单
        #expect(w.activeAwards(mineID).isEmpty)
        // 钱庄：别人欠我只剩小美那张的 £14。
        let after = IOUEngine.summary(currency: "GBP", context: w.ctx)
        #expect(after.owedToMe == summaryBefore.owedToMe - 48)
        #expect(after.owedCount == summaryBefore.owedCount - 2)

        // 撤销一次：小票、两张欠条、章、钱庄合计都回到删之前。
        try ReceiptWriter.undo(record, context: w.ctx)
        #expect(rows(w) == rowsBefore)
        #expect(Set(w.activeAwards(mineID).map(\.id)) == Set(stamps))
        #expect(IOUEngine.summary(currency: "GBP", context: w.ctx) == summaryBefore)
        #expect(IOUEngine.deleteCascade(of: mineID, context: w.ctx) == cascade)
    }

    @Test func aSettledDebtStaysAndAnUnpaidOneGoes() throws {
        // 夹具 11.22 那张 AA：阿明、小周没还过，Sam 还清了（还款行没挂 splitSourceID，按人先借先还分过去）。
        let w = try U2World()
        defer { w.tearDown() }
        let mine = try #require(w.tx(MockupFixture.IDs.aaMine))
        let cascade = IOUEngine.deleteCascade(of: mine.id, context: w.ctx)
        #expect(cascade.removedIDs == [MockupFixture.IDs.iouMing, MockupFixture.IDs.iouZhou])
        #expect(cascade.kept.map(\.id) == [MockupFixture.IDs.iouSam])
        #expect(cascade.kept.first?.settled == true)
        let record = try ReceiptWriter.delete(mine, context: w.ctx)
        #expect(w.tx(MockupFixture.IDs.iouMing) == nil)
        #expect(w.tx(MockupFixture.IDs.iouZhou) == nil)
        #expect(w.tx(MockupFixture.IDs.iouSam) != nil)
        #expect(w.tx(MockupFixture.IDs.iouSamRepaid) != nil)
        try ReceiptWriter.undo(record, context: w.ctx)
        #expect(w.tx(MockupFixture.IDs.iouMing)?.splitSourceID == mine.id)
        #expect(w.tx(MockupFixture.IDs.iouZhou)?.amount == 24)
    }

    @Test func someoneElsePaidDeletesTheDebtIOwe() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let shop = try w.shop("eat")
        let p = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: "火锅", amount: 90, currencyCode: "GBP",
                                                   date: MockupFixture.now, stickers: [.aa], source: ReceiptSource.manual,
                                                   aa: AASplitDraft.even(total: 90, people: 3, currency: "GBP")),
                                      shop: shop, learn: false, payerIsMe: false, payerName: "阿杰",
                                      context: w.ctx, now: MockupFixture.now)
        let mine = try #require(w.tx(p.receiptID))
        let cascade = IOUEngine.deleteCascade(of: mine.id, context: w.ctx)
        #expect(cascade.removed.count == 1)
        #expect(cascade.removed.first?.direction == .iOwe)
        #expect(cascade.lines(lang: "zh-Hans").first?.v == "一起删 1 张 · 欠阿杰 £30.00")
        #expect(cascade.lines(lang: "en").first?.v == "1 deleted too · owe 阿杰 £30.00")
        let record = try ReceiptWriter.delete(mine, context: w.ctx)
        #expect(p.debtIDs.allSatisfy { w.tx($0) == nil })
        #expect(record.detailEn?.hasSuffix(" · with 1 IOU") == true)
    }

    @Test func aPlainReceiptDeletesExactlyAsBefore() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let id = MockupFixture.IDs.yesterdayNandos
        let nandos = try #require(w.tx(id))
        #expect(IOUEngine.deleteCascade(of: id, context: w.ctx).isEmpty)
        let snapshot = TransactionSnapshot(nandos)
        let awards = w.activeAwards(id).map(\.id)
        let record = try ReceiptWriter.delete(nandos, context: w.ctx)
        // 回执逐格与 X1 之前同：只有这一张、载荷 = [放回小票, 放回章]、小字 = 店 · 日子（不带欠条那一截）。
        #expect(record.entityIDs == [id])
        #expect(record.titleZh == "删了 Nando's £24.50")
        #expect(record.detailZh == "\(ReceiptCopy.shopLabel(canonical: snapshot.category, lang: "zh-Hans")) · \(ReceiptFormat.dot(snapshot.date))")
        #expect(record.detailEn == "\(ReceiptCopy.shopName(canonical: snapshot.category, lang: "en")) · \(ReceiptFormat.monthDay(snapshot.date, lang: "en"))")
        let ops = try #require(record.undoPlan?.ops)
        #expect(ops.count == 2)
        if case .restoreTransaction(let s) = ops[0] { #expect(s == snapshot) } else { Issue.record("第一个 op 不是放回小票") }
        if case .restoreAwards(let ids) = ops[1] { #expect(Set(ids) == Set(awards)) } else { Issue.record("第二个 op 不是放回章") }
    }

    // MARK: 47 屏后果单子

    @Test func deleteSheetNamesTheDebtsBeforeTheUndoLine() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let mine = try #require(w.tx(MockupFixture.IDs.aaMine))
        let before = rows(w)
        let c = ReceiptConsequences.forDelete(mine, context: w.ctx, now: MockupFixture.now, lang: "zh-Hans")
        #expect(rows(w) == before)                           // 算单子不写库
        let keys = c.lines.map(\.k)
        let i = try #require(keys.firstIndex(of: "欠条"))
        #expect(c.lines[i].v == "一起删 2 张 · 阿明 £24.00、小周 £24.00")
        #expect(c.lines[i + 1].k == "还过的")
        #expect(c.lines[i + 1].v == "Sam 已经还过，留着")
        #expect(c.lines[i + 2].k == "后悔了")
        #expect(c.lines.last?.k == "后悔了")
        #expect(c.debts.removed.count == 2 && c.debts.kept.count == 1)
    }

    @Test func deleteSheetNamesTheDebtsInEnglish() throws {
        let w = try U2World(lang: "en")
        defer { w.tearDown() }
        let mine = try #require(w.tx(MockupFixture.IDs.aaMine))
        let c = ReceiptConsequences.forDelete(mine, context: w.ctx, now: MockupFixture.now, lang: "en")
        let i = try #require(c.lines.firstIndex { $0.k == "IOUs" })
        #expect(c.lines[i].v == "2 deleted too · Ming £24.00, Zhou £24.00")
        #expect(c.lines[i + 1].k == "Paid back")
        #expect(c.lines[i + 1].v == "Sam already paid back, so it stays")
    }

    @Test func deleteSheetOfAPlainReceiptHasNoDebtLines() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let nandos = try #require(w.tx(MockupFixture.IDs.yesterdayNandos))
        let c = ReceiptConsequences.forDelete(nandos, context: w.ctx, now: MockupFixture.now, lang: "zh-Hans")
        #expect(c.debts.isEmpty)
        #expect(c.lines.map(\.k) == ["吃饭铺", "账本", "章", "电力", "后悔了"])
    }

    @Test func longListsAreCapped() {
        let six = ["a", "b", "c", "d", "e", "f"]
        #expect(SplitDebtCascade.capped(six, lang: "zh-Hans") == "a、b、c、另 3 张")
        #expect(SplitDebtCascade.capped(six, lang: "en") == "a, b, c, 3 more")
        #expect(SplitDebtCascade.capped(Array(six.prefix(4)), lang: "zh-Hans") == "a、b、c、d")
        let kept = SplitDebtCascade(removed: [], kept: [
            .init(id: UUID(), who: "Sam", direction: .owedToMe, amount: 24, currency: "GBP", repaid: 24, settled: true),
            .init(id: UUID(), who: "小周", direction: .owedToMe, amount: 24, currency: "GBP", repaid: 10, settled: false),
        ])
        #expect(kept.lines(lang: "zh-Hans").map(\.v) == ["Sam、小周 已经还过，留着"])
        #expect(kept.lines(lang: "en").map(\.v) == ["Sam, 小周 already paid back, so they stay"])
        #expect(kept.recordSuffix == nil)
    }
}
