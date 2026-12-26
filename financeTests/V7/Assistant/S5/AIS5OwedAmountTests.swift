//
//  AIS5OwedAmountTests.swift
//  financeTests · v7 第三轮 · 单元 S5：别人付的小票改「我的那份」= 欠条跟着改（RULINGS F9-64）
//
//  ① 「我的那份」改成多少，欠条就改成多少：`IOUEngine.changeMine`（60 改金额层、聊天里的 `propose_receipt_edit`、规则那条路的「把 Corner Diner 那笔改成 23」
//     都落到它）—— 两行一起改、章不动、电力跟着变、一条回执、撤销两样一起回去；写了一共的，一共和人数不动、比一共大 = 分不开；
//     欠条还过一部分：不小于已还照写（还剩跟着变、正好等于 = 就此还清、盖结清）、比已还的小拦住；结清了的照旧拦住；
//     `changeSplit`（121）同一个规矩，换付钱的人照旧；判据 `OwedDebtVerdict` 的表；60 / 121 两层单子上的字与钮；
//     聊天的确认小票多印欠条那一两行、不再印「欠条不重算」的橙线、改不了的回 invalid、摆着的时候还了一笔按「好」不写；规则那条路同样。
//  世界用 U2 的 `U2World`（稿图数据集 + 真 StampEngine 处理器 + 钉住的钟）、C1 的 `AIC1World`、掌柜的 `KeeperWorld`。
//  「谁付的」那一列（F9-65）在 `AIS5WhoPaidTests`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIS5OwedAmountTests {

    private func cents(_ v: Double?) -> Int { Int(((v ?? .nan) * 100).rounded()) }
    private func rows(_ w: U2World) -> [String] { w.transactions.map { String(describing: TransactionSnapshot($0)) }.sorted() }
    private func recordCount(_ w: U2World) -> Int { (try? w.ctx.fetchCount(FetchDescriptor<ChangeRecord>())) ?? -1 }
    private let when = MockupFixture.date(2026, 11, 22, 19, 40)

    private func pay(_ w: U2World, amount: Double, aa: AASplitDraft) throws -> ReceiptWriter.Payment {
        let shop = try w.shop("eat")
        let d = ReceiptDraft(shopID: shop.id, merchant: "Nando's", amount: amount, currencyCode: "GBP", date: when,
                             note: "和同事", stickers: [.aa], source: ReceiptSource.manual, aa: aa, shopName: shop.name)
        return try ReceiptWriter.pay(d, shop: shop, learn: false, context: w.ctx, now: when)
    }

    /// 只知道我的那份：店里 £24 + 一张我欠小李 £24 的欠条。
    private func shareOnly(_ w: U2World, payer: String = "小李") throws -> ReceiptWriter.Payment {
        try pay(w, amount: 24, aa: .shareOnly(mine: 24, payer: payer))
    }

    /// 写了一共的：一共 £96 · 4 人 · 小李付的，我的那份 £24。
    private func withTotal(_ w: U2World) throws -> ReceiptWriter.Payment {
        try pay(w, amount: 96, aa: .even(total: 96, people: 4, currency: "GBP", payer: "小李"))
    }

    /// 单子的行（值里夹粗体的 `**` 记号去掉再比）。
    private func kv(_ lines: [(String, String)]) -> [String] { lines.map { "\($0.0)|\(STReceiptKV.plain($0.1))" } }

    // MARK: - ① 引擎：两样一起改

    @Test func changingMyShareMovesTheIOUToTheSameNumber() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let p = try shareOnly(w)
        let debtID = try #require(p.debtIDs.first)
        let mine = try #require(w.tx(p.receiptID))
        let stamps = w.activeAwards(p.receiptID).map(\.id).sorted { $0.uuidString < $1.uuidString }
        let spent = cents(try #require(PowerEngine.status(context: w.ctx)).spent)
        let before = rows(w)
        let records = recordCount(w)

        // 60 改金额层按下去走的就是这一个（`ReceiptWriter.editAmount` → `IOUEngine.changeMine`）。
        let record = try #require(try ReceiptWriter.editAmount(mine, to: 23, context: w.ctx))
        #expect(cents(w.tx(p.receiptID)?.amount) == 2300)
        #expect(cents(w.tx(debtID)?.amount) == -2300)
        #expect(w.tx(debtID)?.merchant == "小李")
        #expect(w.tx(p.receiptID)?.splitTotal == nil)                          // 只知道我的那份：两格照旧空着
        #expect(w.tx(p.receiptID)?.splitPeople == nil)
        #expect(w.activeAwards(p.receiptID).map(\.id).sorted { $0.uuidString < $1.uuidString } == stamps)   // 章不动
        #expect(cents(try #require(PowerEngine.status(context: w.ctx)).spent) == spent - 100)               // 电力跟着变
        #expect(recordCount(w) == records + 1)                                  // 一条回执
        #expect(record.changeKind == .editAmount)
        #expect(record.titleZh == "改金额 Nando's £24.00 → £23.00")
        #expect(record.titleEn == "Amount: Nando's £24.00 → £23.00")
        #expect(record.detailZh == "欠小李 £24.00 → £23.00")
        #expect(record.detailEn == "owe 小李 £24.00 → £23.00")
        #expect(Set(record.entityIDs) == [p.receiptID, debtID])
        let share = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        #expect(OwedReceiptCopy.amountRow(share, lang: "zh-Hans") == "£23.00 · 我的那份")
        #expect(OwedReceiptCopy.iouRow(share, lang: "zh-Hans") == "我欠小李 £23 · 还没还")
        // 撤销：两样一起回去。
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(rows(w) == before)
        // 和原来一样的数：什么都不写（同普通小票的 60）。
        #expect(try ReceiptWriter.editAmount(try #require(w.tx(p.receiptID)), to: 24, context: w.ctx) == nil)
        #expect(throws: OwedShareRefusal.unchanged) { try IOUEngine.changeMine(of: p.receiptID, to: 24, context: w.ctx) }
    }

    @Test func withATotalMyShareBecomesTypedAndTheTotalStays() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let p = try withTotal(w)
        let debtID = try #require(p.debtIDs.first)
        let before = rows(w)
        let record = try IOUEngine.changeMine(of: p.receiptID, to: 30, context: w.ctx)
        let mine = try #require(w.tx(p.receiptID))
        #expect(cents(mine.amount) == 3000)
        #expect(cents(w.tx(debtID)?.amount) == -3000)
        #expect(mine.splitTotal == 96)                                         // 一共和人数不动
        #expect(mine.splitPeople == 4)
        #expect(w.tx(debtID)?.note == L("Nando's · 4 人 AA", "Nando's · split 4 ways"))
        let share = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        #expect(share.isEven == false)                                          // 我的那份成了自己填的数
        #expect(OwedReceiptCopy.aaRow(share, lang: "zh-Hans") == "4 人 · 自定 · 一共 £96")
        #expect(record.detailZh == "一共 £96.00 · 4 人 · 欠小李 £24.00 → £30.00")
        #expect(record.detailEn == "£96.00 in all · 4 people · owe 小李 £24.00 → £30.00")
        // 比一共还大：分不开（照现有的拒法），一行不写；正好一共照样能写（同 `aaShares` 别人付的那一支的口径）。
        let mid = rows(w)
        #expect(throws: IOUEngine.Refusal.invalidShare) { try IOUEngine.changeMine(of: p.receiptID, to: 100, context: w.ctx) }
        #expect(rows(w) == mid)
        #expect(IOUEngine.mineChangeRefusal(share, to: 96) == nil)
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(rows(w) == before)
    }

    @Test func aPartlyRepaidIOUFollowsAsLongAsItStaysAtOrAboveWhatWasRepaid() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let p = try shareOnly(w)
        let debtID = try #require(p.debtIDs.first)
        try IOUEngine.settle(debtID, amount: 10, context: w.ctx)
        let before = rows(w)
        // 比已还的小：拦住，一行不写。
        #expect(throws: OwedShareRefusal.belowRepaid(repaid: 10, currency: "GBP")) {
            try IOUEngine.changeMine(of: p.receiptID, to: 8, context: w.ctx)
        }
        #expect(rows(w) == before)
        // 不小于已还：照写，「还剩」跟着变。
        let r1 = try IOUEngine.changeMine(of: p.receiptID, to: 15, context: w.ctx)
        #expect(cents(w.tx(p.receiptID)?.amount) == 1500)
        #expect(cents(w.tx(debtID)?.amount) == -1500)
        #expect(cents(IOUEngine.row(debtID, context: w.ctx)?.amount) == 500)    // 还剩 £5
        #expect(IOUEngine.row(debtID, context: w.ctx)?.settledAt == nil)
        #expect(r1.detailZh == "欠小李 £24.00 → £15.00 · 还剩 £5.00")
        #expect(r1.detailEn == "owe 小李 £24.00 → £15.00 · £5.00 left")
        // 正好等于已还：就此还清 —— 欠条和那笔还款一起盖结清，不留一张还剩 £0 还挂着的。
        let r2 = try IOUEngine.changeMine(of: p.receiptID, to: 10, context: w.ctx)
        let row = try #require(IOUEngine.row(debtID, context: w.ctx))
        #expect(cents(row.amount) == 0)
        #expect(row.settledAt != nil)
        #expect(IOUEngine.iOwe(context: w.ctx).contains { $0.iouID == debtID } == false)
        #expect(row.repayments.count == 1)
        let repaymentID = try #require(row.repayments.first?.id)
        #expect(w.tx(repaymentID)?.settledAt != nil)
        #expect(r2.detailZh == "欠小李 £15.00 → £10.00 · 还清了")
        #expect(r2.detailEn == "owe 小李 £15.00 → £10.00 · settled")
        #expect(Set(r2.entityIDs) == [p.receiptID, debtID, repaymentID])
        let share = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        #expect(share.settled)
        #expect(OwedReceiptCopy.iouRow(share, lang: "zh-Hans") == "我欠小李 £10 · 还清了")
        // 撤销还清那一下：欠条和还款都摘掉结清，回到 £15、还剩 £5；再撤一次回到改之前。
        try HistoryEngine.undo(r2, context: w.ctx)
        #expect(cents(IOUEngine.row(debtID, context: w.ctx)?.amount) == 500)
        #expect(IOUEngine.row(debtID, context: w.ctx)?.settledAt == nil)
        #expect(w.tx(repaymentID)?.settledAt == nil)
        try HistoryEngine.undo(r1, context: w.ctx)
        #expect(rows(w) == before)
    }

    /// 新稿 139（UI-SPEC §3.20「欠条还过钱之后」）：还清了的，我的那份改大 = 多的算还欠着（欠条和那笔还款一起摘掉结清，还剩 = 差额）；
    /// 不能比已还的小。
    @Test func aSettledIOUReopensWhenRaisedAndNeverGoesBelowWhatWasRepaid() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let p = try shareOnly(w)
        let debtID = try #require(p.debtIDs.first)
        try IOUEngine.settle(debtID, amount: 24, context: w.ctx)
        let share = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        #expect(share.settled)
        #expect(share.verdict(newMine: 30) == .reopens(after: 6))
        #expect(share.verdict(newMine: 20) == .belowRepaid)
        let before = rows(w)
        #expect(throws: OwedShareRefusal.belowRepaid(repaid: 24, currency: "GBP")) { try IOUEngine.changeMine(of: p.receiptID, to: 20, context: w.ctx) }
        #expect(rows(w) == before)
        let record = try IOUEngine.changeMine(of: p.receiptID, to: 30, context: w.ctx)
        let row = try #require(IOUEngine.row(debtID, context: w.ctx))
        #expect(row.settledAt == nil)                                            // 重新挂起来
        #expect(cents(row.amount) == 600)                                        // 还剩 = 差额 £6
        #expect(IOUEngine.iOwe(context: w.ctx).contains { $0.iouID == debtID })
        let repaymentID = try #require(row.repayments.first?.id)
        #expect(w.tx(repaymentID)?.settledAt == nil)
        #expect(record.detailZh == "欠小李 £24.00 → £30.00 · 还剩 £6.00")
        #expect(Set(record.entityIDs) == [p.receiptID, debtID, repaymentID])
        // 撤销：欠条和那笔还款的结清一起回来。
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(rows(w) == before)
        #expect(IOUEngine.owedShare(of: p.receiptID, context: w.ctx)?.settled == true)
    }

    @Test func theDebtVerdictIsDecidedInMinorUnits() {
        typealias V = OwedDebtVerdict
        #expect(V.of(owed: 24, repaid: 0, settled: false, newMine: 24, currency: "GBP") == .unchanged)
        #expect(V.of(owed: 24, repaid: 0, settled: false, newMine: 23, currency: "GBP") == .free)
        #expect(V.of(owed: 24, repaid: 10, settled: false, newMine: 15, currency: "GBP") == .remaining(before: 14, after: 5))
        #expect(V.of(owed: 24, repaid: 10, settled: false, newMine: 30, currency: "GBP") == .remaining(before: 14, after: 20))
        #expect(V.of(owed: 24, repaid: 10, settled: false, newMine: 10, currency: "GBP") == .settles)
        #expect(V.of(owed: 24, repaid: 10, settled: false, newMine: 10.001, currency: "GBP") == .settles)   // 最小单位上相等
        #expect(V.of(owed: 24, repaid: 10, settled: false, newMine: 9.99, currency: "GBP") == .belowRepaid)
        #expect(V.of(owed: 24, repaid: 24, settled: true, newMine: 30, currency: "GBP") == .reopens(after: 6))   // 新稿 139
        #expect(V.of(owed: 24, repaid: 24, settled: true, newMine: 20, currency: "GBP") == .belowRepaid)
        #expect(V.of(owed: 24, repaid: 24, settled: true, newMine: 24, currency: "GBP") == .unchanged)       // 钱数不变的照旧能写（只补一共和人数）
        #expect(V.of(owed: 24, repaid: 0, settled: true, newMine: 30, currency: "GBP") == .settled)          // 只盖了结清、没有还款行：照旧拦
        #expect(V.of(owed: 2400, repaid: 1000, settled: false, newMine: 1500, currency: "JPY") == .remaining(before: 1400, after: 500))
        #expect(V.belowRepaid.allowed == false)
        #expect(V.settled.allowed == false)
        #expect(V.free.allowed && V.settles.allowed && V.unchanged.allowed && V.remaining(before: 1, after: 1).allowed && V.reopens(after: 1).allowed)
    }

    // MARK: - ① 改怎么分（121）同一个规矩；换付钱的人照旧

    @Test func changingTheSplitFollowsTheSameRule() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let p = try withTotal(w)
        let debtID = try #require(p.debtIDs.first)
        try IOUEngine.settle(debtID, amount: 10, context: w.ctx)
        // 4 人改 3 人：我的那份 £32 ≥ 已还 £10 ⇒ 照写，还剩 £22。
        let r = try IOUEngine.changeSplit(of: p.receiptID, total: 96, people: 3, context: w.ctx)
        #expect(cents(w.tx(p.receiptID)?.amount) == 3200)
        #expect(cents(w.tx(debtID)?.amount) == -3200)
        #expect(cents(IOUEngine.row(debtID, context: w.ctx)?.amount) == 2200)
        #expect(r.detailZh == "一共 £96.00 · 3 人 · 欠小李 £24.00 → £32.00 · 还剩 £22.00")
        // 自己填 £8（< 已还 £10）：拦住，一行不写。
        let mid = rows(w)
        #expect(throws: OwedShareRefusal.belowRepaid(repaid: 10, currency: "GBP")) {
            try IOUEngine.changeSplit(of: p.receiptID, total: 96, people: 3, mine: 8, context: w.ctx)
        }
        #expect(rows(w) == mid)
        // 一共 £40、4 人平分 = £10 = 已还：就此还清。
        let s = try IOUEngine.changeSplit(of: p.receiptID, total: 40, people: 4, context: w.ctx)
        #expect(IOUEngine.row(debtID, context: w.ctx)?.settledAt != nil)
        #expect(s.detailZh == "一共 £40.00 · 4 人 · 欠小李 £32.00 → £10.00 · 还清了")
        // 换付钱的人照旧：还过钱的先撤销那次还款（稿图 120）。
        #expect(throws: OwedShareRefusal.repaid(amount: 10, currency: "GBP")) {
            try IOUEngine.changePayer(of: p.receiptID, to: .other("小王"), context: w.ctx)
        }
    }

    // MARK: - ① 60 改金额层（没写一共的那种）上的单子与钮

    @Test func theAmountSheetPrintsBothChanges() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let p = try shareOnly(w)
        let share = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        #expect(kv(OwedAmountSlip.amountSheetLines(share, value: 23, powerOn: true, lang: "zh-Hans"))
                == ["吃饭铺这张|£24 → £23 · 账本 11.22 那格、电力跟着变", "欠条|我欠小李 £24 → £23", "章和回执|章不动 · 回执里能撤销"])
        #expect(kv(OwedAmountSlip.amountSheetLines(share, value: 23, powerOn: true, lang: "en"))
                == ["The Food receipt|£24 → £23 · ledger 11.22 & power too", "IOU|I owe 小李 £24 → £23",
                    "Stamps & history|stamps stay · undo in History"])
        #expect(OwedAmountSlip.amountSheetLines(share, value: 23, powerOn: true, lang: "zh-Hans").map(\.1).prefix(2)
                == ["£24 → **£23** · 账本 11.22 那格、电力跟着变", "我欠小李 £24 → **£23**"])          // 粗体同 121
        // 还没打 / 打的和原来一样：两行都「不变」。
        #expect(kv(OwedAmountSlip.amountSheetLines(share, value: 0, powerOn: false, lang: "zh-Hans"))
                == ["吃饭铺这张|£24 · 不变", "欠条|我欠小李 £24 · 不变", "章和回执|章不动 · 回执里能撤销"])
        #expect(OwedAmountSlip.amountSheetAllows(share, value: 23))
        #expect(OwedAmountSlip.amountSheetAllows(share, value: 24))                // 一样的数照旧能按（按了什么都不写）
        #expect(OwedAmountSlip.amountSheetAllows(share, value: 0) == false)

        // 还过 £10 之后：还剩怎么变 / 改完就还清 / 比已还的小拦住。
        try IOUEngine.settle(share.debt.id, amount: 10, context: w.ctx)
        let paid = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        #expect(kv(OwedAmountSlip.amountSheetLines(paid, value: 15, powerOn: true, lang: "zh-Hans")).last == "欠条还过|已经还过 £10 · 还剩 £14 → £5")
        #expect(kv(OwedAmountSlip.amountSheetLines(paid, value: 15, powerOn: true, lang: "en")).last == "Repaid|£10 already repaid · £14 left → £5 left")
        #expect(kv(OwedAmountSlip.amountSheetLines(paid, value: 10, powerOn: true, lang: "zh-Hans")).last == "欠条还过|已经还过 £10 · 改完就还清了")
        #expect(kv(OwedAmountSlip.amountSheetLines(paid, value: 10, powerOn: true, lang: "en")).last == "Repaid|£10 already repaid · this settles the IOU")
        // 比已还的小（新稿 140，直接改金额同一个规矩）：单子只印一行「现在记的」+ 橙边纸条，钮「先把数对上」。
        #expect(kv(OwedAmountSlip.amountSheetLines(paid, value: 8, powerOn: true, lang: "zh-Hans")) == ["现在记的|店里 £24 · 欠条 £24 · 还了 £10 · 都没动"])
        #expect(kv(OwedAmountSlip.amountSheetLines(paid, value: 8, powerOn: true, lang: "en")) == ["Logged now|Shop £24 · IOU £24 · repaid £10 · untouched"])
        let note = try #require(OwedAmountSlip.amountSheetNote(paid, value: 8, lang: "zh-Hans"))
        #expect(note.small == "CHECK · 比已经还的还小")
        #expect(note.text == "欠条已经还了 £10，我的那份不能改得比它小（现在填的是 £8）。填 £10 或更多就行，「还剩」跟着变。")
        #expect(note.bold == ["£10", "£8"])
        #expect(OwedAmountSlip.amountSheetNote(paid, value: 8, lang: "en")?.text
                == "Already repaid: £10. My share can't go below that (now £8). Enter £10 or more and the amount left follows.")
        #expect(OwedAmountSlip.amountSheetNote(paid, value: 15, lang: "zh-Hans") == nil)
        #expect(OwedAmountSlip.amountSheetAllows(paid, value: 15))
        #expect(OwedAmountSlip.amountSheetAllows(paid, value: 10))
        #expect(OwedAmountSlip.amountSheetAllows(paid, value: 8) == false)
        #expect(OwedReceiptCopy.failure(OwedShareRefusal.belowRepaid(repaid: 10, currency: "GBP"), lang: "zh-Hans") == "这张欠条已经还过 £10，新的数不能比它小")
        #expect(OwedReceiptCopy.failure(OwedShareRefusal.belowRepaid(repaid: 10, currency: "GBP"), lang: "en")
                == "£10 is already repaid on this IOU; the new amount can't be lower")

        // 写了一共的（60 开不到它，防万一）：比一共大 = 117 那句「分不开」，钮暗着。
        let q = try withTotal(w)
        let facts = try #require(IOUEngine.owedShare(of: q.receiptID, context: w.ctx))
        #expect(kv(OwedAmountSlip.amountSheetLines(facts, value: 100, powerOn: true, lang: "zh-Hans")) == ["我的那份|这样分不开 · 一共不能比你的那份 £100 少"])
        #expect(OwedAmountSlip.amountSheetAllows(facts, value: 100) == false)
    }

    // MARK: - ① 121 怎么分的：「已经还过」那一行换成新规矩的写法

    @Test func theSplitSheetUsesTheNewRuleForAPartlyRepaidIOU() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let p = try withTotal(w)
        try IOUEngine.settle(try #require(p.debtIDs.first), amount: 10, context: w.ctx)
        let share = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        var m = OwedReceiptSheets.splitModel(share, sheet: .splitPreset(people: 3), powerOn: true, day: "11.22")
        #expect(m.verdict == .remaining(before: 14, after: 22))
        #expect(m.blocked == false)
        #expect(kv(m.slip("zh-Hans")) == ["我的那份|£96 ÷ 3 = £32.00 · 原来 £24", "吃饭铺这张|£24 → £32 · 账本 11.22 那格、电力跟着变",
                                          "欠条|我欠小李 £24 → £32", "欠条还过|已经还过 £10 · 还剩 £14 → £22"])
        #expect(kv(m.slip("en")).last == "Repaid|£10 already repaid · £14 left → £22 left")
        #expect(m.slip("zh-Hans").last?.1 == "已经还过 £10 · 还剩 £14 → **£22**")
        #expect(m.confirm("zh-Hans") == ("改成 3 人 · 我的 £32", true))
        #expect(m.sub("zh-Hans") == "已经记上了：一共 £96 · 我的那份 £24 · 欠条还了 £10")                // 新稿 140 的副标题
        #expect(m.sub("en") == "Logged: £96 in all · mine £24 · repaid £10")
        #expect(m.warnNote("zh-Hans") == nil)
        // 自己填 £8（< 已还，新稿 140）：橙边纸条 + 单子只印一行「现在记的」，钮变灰「先把数对上」。
        m.split = .custom
        m.customMine = 8
        #expect(m.blocked)
        #expect(kv(m.slip("zh-Hans")) == ["现在记的|店里 £24 · 欠条 £24 · 还了 £10 · 都没动"])
        #expect(m.warnNote("zh-Hans")?.text == "欠条已经还了 £10，我的那份不能改得比它小（现在填的是 £8）。填 £10 或更多就行，「还剩」跟着变。")
        #expect(m.confirm("zh-Hans") == ("先把数对上", false))
        #expect(m.confirm("en") == ("Fix the numbers first", false))
        // 自己填 £10（= 已还）：改完就还清，钮能按。
        m.customMine = 10
        #expect(m.blocked == false)
        #expect(kv(m.slip("zh-Hans")).last == "欠条还过|已经还过 £10 · 改完就还清了")
        #expect(m.confirm("zh-Hans").enabled)
        // 没还过的照旧「章和回执」（稿图 121 那一张一个字不变）。
        let fresh = try withTotal(w)
        let untouched = try #require(IOUEngine.owedShare(of: fresh.receiptID, context: w.ctx))
        let n = OwedReceiptSheets.splitModel(untouched, sheet: .splitPreset(people: 3), powerOn: true, day: "11.22")
        #expect(kv(n.slip("zh-Hans")).last == "章和回执|章不动 · 回执里能撤销")

        // 还清了的（没写一共、还清了 £24；新稿 139）：改大照写，多的算还欠着；比已还的小拦住。
        let q = try shareOnly(w, payer: "小周")
        try IOUEngine.settle(try #require(q.debtIDs.first), amount: 24, context: w.ctx)
        let settled = try #require(IOUEngine.owedShare(of: q.receiptID, context: w.ctx))
        var s = OwedReceiptSheets.splitModel(settled, powerOn: true, day: "11.22")
        #expect(s.settled)
        s.total = 100
        s.people = 4
        s.keep = .even                                                          // 平分 £25 > 已还 £24：多的 £1 算还欠着
        #expect(s.blocked == false)
        #expect(kv(s.slip("zh-Hans")).last == "欠条还过|已经还清 £24 · 多的 £1 算还欠着")
        #expect(kv(s.slip("en")).last == "Repaid|£24 already repaid · the extra £1 is owed again")
        s.split = .custom
        s.customMine = 20                                                       // 比已还的 £24 小：拦住
        #expect(s.blocked)
        #expect(s.confirm("zh-Hans") == ("先把数对上", false))
    }

    // MARK: - 新稿 138 / 139 / 142 / 143 的字

    @Test func receiptPageWordsAfterRepaymentsAndDraftSheetsOn97() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let p = try withTotal(w)
        let debtID = try #require(p.debtIDs.first)
        try IOUEngine.settle(debtID, amount: 10, context: w.ctx)
        let part = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        #expect(OwedReceiptCopy.iouRow(part, lang: "zh-Hans") == "我欠小李 · 还了 £10 · 剩 £14")
        #expect(OwedReceiptCopy.iouRow(part, lang: "en") == "I owe 小李 · repaid £10 · £14 left")
        #expect(OwedReceiptCopy.keeperLine(part, lang: "zh-Hans").text == "欠条还了 £10，还剩 £14。我的那份不小于 £10 就能改；换人要先撤销那次还款。")
        #expect(OwedReceiptCopy.keeperLine(part, lang: "en").text == "Repaid: £10, £14 left. My share can be £10 or more; to change payer, undo the repayment.")
        #expect(OwedShareReceiptFace(share: part, context: w.ctx, lang: "zh-Hans").rows[1].s == "我欠小李 · 还了 £10")
        #expect(OwedShareReceiptFace(share: part, context: w.ctx, lang: "zh-Hans").total.0 == "LOGGED")
        try IOUEngine.settle(debtID, amount: 14, context: w.ctx)
        let paid = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        #expect(OwedReceiptCopy.iouRow(paid, lang: "zh-Hans") == "我欠小李 £24 · 还清了")
        #expect(OwedReceiptCopy.iouRow(paid, lang: "en") == "I owe 小李 £24 · settled")
        #expect(OwedReceiptCopy.keeperLine(paid, lang: "zh-Hans").text == "欠条还清了。我的那份改大了，多的算还欠着；不能比 £24 小。换人要先撤销还款。")
        #expect(OwedShareReceiptFace(share: paid, context: w.ctx, lang: "zh-Hans").rows[1].s == "我欠小李 · 还清了")
        #expect(OwedShareReceiptFace(share: paid, context: w.ctx, lang: "en").rows[1].s == "I owe 小李 · settled")
        // 还清了的换人（新稿 139 → 141）：同样拦、副标题说还清了。
        let who = WhoPaidSheetModel(stage: .logged, payer: paid.payer, mine: paid.owed, currency: "GBP", people: 4, total: 96,
                                    shop: paid.receipt.category, powerOn: true, day: "11.22", repaid: paid.repaidShown, known: [], settled: true)
        #expect(who.sub("zh-Hans") == "已经记上了：小李付的 · 这张欠条还清了")
        #expect(who.persons("zh-Hans").first?.sub == "现在这位 · 欠条挂在小李名下 · 还清了")
        #expect(who.confirm(selected: WhoPaidSheetModel.personID("小王"), newName: "", lang: "zh-Hans") == ("去那张欠条", true))

        // 143（97 上点 AA，还没记上）：单子用「会记」的口气。
        let draft = OwedSplitSheetModel(stage: .draft, hadFacts: true, payer: "小李", currency: "GBP", said: 24, oldTotal: 96, oldPeople: 4,
                                        shop: "Food", powerOn: true, day: "11.22", repaid: 0, total: 96, people: 3, split: .even, customMine: nil)
        #expect(kv(draft.slip("zh-Hans")) == ["我的那份|£96 ÷ 3 = £32.00 · 原来 £24", "吃饭铺会记|£24 → £32", "欠条会记|我欠小李 £24 → £32",
                                              "还没记上|按了页面上的「记上」才算"])
        #expect(kv(draft.slip("en")) == ["My share|£96 ÷ 3 = £32.00 · was £24", "Food will get|£24 → £32", "IOU will be|I owe 小李 £24 → £32",
                                         "Not logged yet|counts once you tap Log on the page"])
        #expect(draft.sub("zh-Hans") == "现在：一共 £96 · 4 人平分 · 我的那份 £24")
        #expect(draft.confirm("zh-Hans") == ("改成 3 人 · 我的 £32", true))
        // 142（97 上点 PAID）：行名「欠条会记」「吃饭铺会记」「还没记上」。
        let pick = WhoPaidSheetModel(stage: .draft, payer: "小李", mine: 24, currency: "GBP", people: 4, total: 96, shop: "Food",
                                     powerOn: true, day: "11.22", repaid: 0, known: [])
        #expect(kv(pick.slip(selected: WhoPaidSheetModel.personID("小李"), newName: "", lang: "zh-Hans"))
                == ["欠条会记|我欠小李 £24 · 不变", "吃饭铺会记|£24 · 不变", "还没记上|按了页面上的「记上」才算"])
    }

    // MARK: - ① 聊天里「把那张改成 23」（propose_receipt_edit）

    private func owedShare(in w: AIC1World, amount: Double = 24, aa: AASplitDraft = .shareOnly(mine: 24, payer: "小李")) throws -> ReceiptWriter.Payment {
        let shop = try #require(ShopNaming.resolve("Food", context: w.context))
        return try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: "Nando's", amount: amount, currencyCode: "GBP", date: w.clock.now,
                                                  stickers: [.aa], source: ReceiptSource.manual, aa: aa),
                                     shop: shop, learn: false, context: w.context, now: w.clock.now)
    }

    @Test func theChatSlipShowsTheIOUAndOKWritesBoth() async throws {
        let w = try AIC1World()
        let tool = ProposeReceiptEditTool()
        let p = try owedShare(in: w)
        let debtID = try #require(p.debtIDs.first)
        let id = AssistantJSON.string(p.receiptID.uuidString)
        // dry_run：后果里有欠条那一行；不再印「欠条不重算」的橙线。
        let dry = try #require(await tool.call(["id": id, "set": ["amount": 23], "dry_run": true], w.ctx()).value)
        #expect(dry["warn"] == nil)
        let effects = dry["effects"]?.arrayValue?.compactMap(\.stringValue) ?? []
        #expect(effects.contains("欠条 · 我欠小李 £24.00 → £23.00"))

        let before = w.ledgerDigest()
        let (task, turn) = await w.start(tool, ["id": id, "set": ["amount": 23]], said: "把那张改成 23")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.lines.map(\.label).prefix(2) == ["金额", "欠条"])
        #expect(card.lines[1].value == "我欠小李 £24.00 → £23.00")
        #expect(card.lines[1].emphasis == "£23.00")
        #expect(card.lines.contains { $0.label == "欠条还过" } == false)            // 没还过：不多印那一行
        #expect(card.warn == nil)
        #expect(w.ledgerDigest() == before)                                     // 没按之前一个字节都没写
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .applied)
        _ = await task.value
        #expect(cents(w.transaction(p.receiptID)?.amount) == 2300)
        #expect(cents(w.transaction(debtID)?.amount) == -2300)
        let recordID = try #require(outcome.recordID)
        let record = try #require(HistoryEngine.record(id: recordID, context: w.context))
        #expect(record.changeActor == .keeper)
        #expect(record.titleZh == "改金额 Nando's £24.00 → £23.00")
        #expect(Set(record.entityIDs) == [p.receiptID, debtID])
        // 回执卡上「撤销」撤的就是这一条：两样一起回去。
        try HistoryEngine.undo(record, context: w.context)
        #expect(cents(w.transaction(p.receiptID)?.amount) == 2400)
        #expect(cents(w.transaction(debtID)?.amount) == -2400)

        // 我付的 AA 照旧：只改我那份、欠条不重算、卡上那条橙线还在（C1 的规矩没变）。
        let mineAA = try owedShare(in: w, amount: 96, aa: .even(total: 96, people: 4, currency: "GBP"))
        let paidByMe = try #require(await tool.call(["id": .string(mineAA.receiptID.uuidString), "set": ["amount": 30], "dry_run": true], w.ctx()).value)
        #expect(paidByMe["warn"]?.stringValue == AssistantWriteToolsReceiptCopy.aaAmountWarn("zh-Hans"))
    }

    @Test func theChatRefusesWhatTheReceiptPageRefuses() async throws {
        let w = try AIC1World()
        let tool = ProposeReceiptEditTool()
        let p = try owedShare(in: w)
        let debtID = try #require(p.debtIDs.first)
        let id = AssistantJSON.string(p.receiptID.uuidString)
        try IOUEngine.settle(debtID, amount: 10, context: w.context, now: w.clock.now)
        // 比已还的小：invalid、不摆卡、一个字节不写（dry_run 同样拒）。
        let before = w.ledgerDigest()
        let low = await tool.call(["id": id, "set": ["amount": 8]], w.ctx())
        #expect(low.error?.code == .invalid)
        #expect(low.error?.message == "这张欠条已经还过 £10，新的数不能比它小。")
        #expect((await tool.call(["id": id, "set": ["amount": 8], "dry_run": true], w.ctx())).error?.code == .invalid)
        #expect(w.ledgerDigest() == before)
        // 写了一共的、改成比一共大：117 那句「分不开」。
        let q = try owedShare(in: w, amount: 96, aa: .even(total: 96, people: 4, currency: "GBP", payer: "小王"))
        let big = await tool.call(["id": .string(q.receiptID.uuidString), "set": ["amount": 100]], w.ctx())
        #expect(big.error?.code == .invalid)
        #expect(big.error?.message == "这样分不开 · 一共不能比你的那份 £100 少。")

        // 不小于已还：卡上多一行还剩怎么变。
        let (task, turn) = await w.start(tool, ["id": id, "set": ["amount": 15]], said: "改成 15")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.lines.contains { $0.label == "欠条还过" && $0.value == "已经还过 £10.00 · 还剩 £14.00 → £5.00" })
        // 摆着的时候又还了一笔：卡上印的欠条那几行不对了 ⇒ 按「好」不写。
        try IOUEngine.settle(debtID, amount: 1, context: w.context, now: w.clock.now)
        let mid = w.ledgerDigest()
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .failed)
        #expect(outcome.error == AssistantPreviewCopy.changedAfterPreview("zh-Hans"))
        _ = await task.value
        #expect(w.ledgerDigest() == mid)
        #expect(cents(w.transaction(debtID)?.amount) == -2400)
    }

    // MARK: - ① 规则那条路（点名「把 Corner Diner 那笔改成 23」，1.0 的单笔改）同样两样一起改

    @Test func theRulesPathChangesBothToo() async throws {
        let w = try KeeperWorld()
        let shop = try #require(ShopNaming.resolve("Food", context: w.context))
        // 商户名只这一张有、名字里不带数（带数的「S5 Diner」实测落到批量那一路：「这一批我没看懂…」）：规则按商户圈到正好一张
        // （「刚才那笔」那种说法对 AA 一类圈不到 —— 我那份和欠条同一刻记下，1.0 的「最后写进去的那一笔」并列就拒，见下一条测试）。
        let p = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: "Corner Diner", amount: 24, currencyCode: "GBP", date: KeeperWorld.now,
                                                   stickers: [.aa], source: ReceiptSource.keeper, aa: .shareOnly(mine: 24, payer: "小李")),
                                      shop: shop, learn: false, context: w.context, now: KeeperWorld.now)
        let debtID = try #require(p.debtIDs.first)
        let out = await w.say("把 Corner Diner 那笔改成 23")
        let proposal = try #require(out.proposal)
        #expect(proposal.kind == .edit(receiptID: p.receiptID, patch: ReceiptPatch(amount: 23)))
        #expect(proposal.lines.contains(KeeperLine(label: "欠条", value: "我欠小李 £24.00 → £23.00")))
        let record = try w.engine.apply(proposal, context: w.context)
        #expect(cents(w.transaction(p.receiptID)?.amount) == 2300)
        #expect(cents(w.transaction(debtID)?.amount) == -2300)
        #expect(record.changeActor == .keeper)
        #expect(record.changeKind == .editAmount)
        #expect(Set(record.entityIDs) == [p.receiptID, debtID])
        // 撤销这一条：两样一起回到 £24。
        try HistoryEngine.undo(record, context: w.context)
        #expect(cents(w.transaction(p.receiptID)?.amount) == 2400)
        #expect(cents(w.transaction(debtID)?.amount) == -2400)
        // 还过 £10 之后要改成 8：照实说一句，不摆卡。
        try IOUEngine.settle(debtID, amount: 10, context: w.context, now: KeeperWorld.now)
        let refused = await w.say("把 Corner Diner 那笔改成 8")
        #expect(refused.proposal == nil)
        #expect(refused.sayText == "这张欠条已经还过 £10，新的数不能比它小。")
        #expect(cents(w.transaction(debtID)?.amount) == -2400)
    }

    /// 现状（不是这一轮改的）：刚记下的 AA 一类说「刚才那笔改成 23」，1.0 的单笔改圈不到 —— 我那份和欠条是同一刻记下的两行，
    /// 「最后写进去的那一笔」并列就照实拒（「对上了 2 笔…」），什么都不写。记进 S5-NOTES「存疑」。
    @Test func justLoggedOnAnAAShareIsStillRefusedByTheTie() async throws {
        let w = try KeeperWorld()
        let shop = try #require(ShopNaming.resolve("Food", context: w.context))
        let p = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: "Corner Diner", amount: 24, currencyCode: "GBP", date: KeeperWorld.now,
                                                   stickers: [.aa], source: ReceiptSource.keeper, aa: .shareOnly(mine: 24, payer: "小李")),
                                      shop: shop, learn: false, context: w.context, now: MockupFixture.date(2026, 11, 24, 23, 30))
        let debtID = try #require(p.debtIDs.first)
        w.engine.lastReceiptID = p.receiptID
        let out = await w.say("刚才那笔改成 23")
        #expect(out.proposal == nil)
        #expect(cents(w.transaction(p.receiptID)?.amount) == 2400)
        #expect(cents(w.transaction(debtID)?.amount) == -2400)
    }
}
