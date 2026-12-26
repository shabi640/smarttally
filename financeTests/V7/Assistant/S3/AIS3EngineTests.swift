//
//  AIS3EngineTests.swift
//  financeTests · v7 第三轮 · 单元 S3：别人付的那一面 —— 记上之后换付钱的人 / 改怎么分（引擎）
//
//  「一共 / 几个人」那两格（`Transaction.splitTotal` / `splitPeople`）的校验与读写、`project` 不再借；`pay` 三种形状各记不记这两格；`IOUEngine.owedShare` 读出来的样子；
//  `changePayer`（换成别人 / 选「我」的两种结果 / 还过钱的拦住）与 `changeSplit`（改人数、留自己的数、只补一句交代、没变、还过钱的拦住）
//  各写了哪几行、章动没动、电力和账本那格跟没跟着变、各记一条回执、撤销全退（两格回到原样）；删除连带、撤销最早那条两样一起走；
//  两种 JSON 备份（v7 的 `ExportEngine`、1.0 格式的 `LedgerExport`）导出再导入两格不丢、坏值折 nil；CSV 不带这两格。
//  世界用 U2 的 `U2World`（内存库 + 稿图数据集 + 真 StampEngine 处理器 + 钉住的钟；夹具里小王 = 我欠 £300、阿明 / 小周 = 各欠我 £24）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIS3EngineTests {

    private func cents(_ v: Double) -> Int { Int((v * 100).rounded()) }
    private func rows(_ w: U2World) -> [String] { w.transactions.map { String(describing: TransactionSnapshot($0)) }.sorted() }
    private func recordCount(_ w: U2World) -> Int { (try? w.ctx.fetchCount(FetchDescriptor<ChangeRecord>())) ?? -1 }
    private let when = MockupFixture.date(2026, 11, 22, 19, 40)

    private func pay(_ w: U2World, amount: Double, aa: AASplitDraft) throws -> ReceiptWriter.Payment {
        let shop = try w.shop("eat")
        let d = ReceiptDraft(shopID: shop.id, merchant: "Nando's", amount: amount, currencyCode: "GBP", date: when,
                             note: "和同事", stickers: [.aa], source: ReceiptSource.manual, aa: aa, shopName: shop.name)
        return try ReceiptWriter.pay(d, shop: shop, learn: false, context: w.ctx, now: when)
    }

    private func other(_ w: U2World) throws -> ReceiptWriter.Payment {
        try pay(w, amount: 96, aa: .even(total: 96, people: 4, currency: "GBP", payer: "小李"))
    }

    private func dayTotal(_ w: U2World) -> Int {
        let cal = StreetClock.calendar
        let start = cal.startOfDay(for: when)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start
        let rows = ReceiptRules.receipts(from: start, to: end, context: w.ctx).filter { ReceiptRules.isShopReceipt($0) }
        return cents(ReceiptRules.sum(rows, currency: "GBP"))
    }

    // MARK: - 一共 / 几个人记在哪

    @Test func factsAreTwoColumnsWithOneValidation() throws {
        // 像样的一句交代：一共有限且 > 0、人数 2…50；两格同有同无。
        #expect(OwedShareFacts(total: 96 as Double?, people: 4 as Int?) == OwedShareFacts(total: 96, people: 4))
        let bad: [(Double?, Int?)] = [(nil, nil), (96, nil), (nil, 4), (0, 4), (-5, 4), (.nan, 4), (.infinity, 4), (1e12, 4),
                                      (96, 1), (96, 0), (96, AASplit.maxPeople + 1)]
        for (total, people) in bad {
            #expect(OwedShareFacts(total: total, people: people) == nil)
            let n = OwedShareFacts.normalized(total: total, people: people)
            #expect(n.total == nil && n.people == nil)                  // 缺一格 / 坏值：两格都折 nil
        }
        let ok = OwedShareFacts.normalized(total: 1180, people: AASplit.maxPeople)
        #expect(ok.total == 1180 && ok.people == AASplit.maxPeople)
        // 读写一张小票上的那两格；`project` 不沾。
        let tx = Transaction(amount: 24, merchant: "Nando's", date: when)
        #expect(OwedShareFacts(tx) == nil)
        OwedShareFacts.write(OwedShareFacts(total: 96, people: 4), to: tx)
        #expect(tx.splitTotal == 96 && tx.splitPeople == 4 && tx.project == nil)
        #expect(OwedShareFacts(tx) == OwedShareFacts(total: 96, people: 4))
        OwedShareFacts.write(OwedShareFacts(total: -1, people: 4), to: tx)   // 不像样的不写：两格清掉
        #expect(tx.splitTotal == nil && tx.splitPeople == nil)
        tx.splitTotal = 96                                                   // 只有一格 = 没有
        #expect(OwedShareFacts(tx) == nil)
    }

    @Test func threeShapesAndWhatTheyRemember() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let o = try other(w)
        let mine = try #require(w.tx(o.receiptID))
        #expect(mine.splitTotal == 96)
        #expect(mine.splitPeople == 4)
        #expect(mine.project == nil)                                    // 休眠的那一格不借了
        let share = try #require(IOUEngine.owedShare(of: o.receiptID, context: w.ctx))
        #expect(share.payer == "小李")
        #expect(cents(share.mine) == 2400)
        #expect(cents(share.owed) == 2400)
        #expect(share.facts == OwedShareFacts(total: 96, people: 4))
        #expect(share.isEven)
        #expect(share.untouched)
        #expect(share.debt.id == o.debtIDs.first)

        // 只知道我的那份：不记一共和人数。
        let s = try pay(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小李"))
        let shareRow = try #require(w.tx(s.receiptID))
        #expect(shareRow.splitTotal == nil && shareRow.splitPeople == nil && shareRow.project == nil)
        let only = try #require(IOUEngine.owedShare(of: s.receiptID, context: w.ctx))
        #expect(only.facts == nil)
        #expect(only.isEven == false)

        // 我付的：不是「别人付的」，那一格也不写（19 那条路与这一轮之前一样）。
        let m = try pay(w, amount: 96, aa: .even(total: 96, people: 4, currency: "GBP", names: ["阿明", "小周", "Sam"]))
        let myRow = try #require(w.tx(m.receiptID))
        #expect(myRow.splitTotal == nil && myRow.splitPeople == nil && myRow.project == nil)
        // 三种形状连同各自的欠条：`project` 一行都没写。
        #expect(w.transactions.allSatisfy { $0.project == nil })
        #expect(IOUEngine.owedShare(of: m.receiptID, context: w.ctx) == nil)
        // 夹具里那张我付的 AA、一张普通小票、一张欠条：都不是。
        #expect(IOUEngine.owedShare(of: MockupFixture.IDs.aaMine, context: w.ctx) == nil)
        #expect(IOUEngine.owedShare(of: MockupFixture.IDs.yesterdayNandos, context: w.ctx) == nil)
        #expect(IOUEngine.owedShare(of: MockupFixture.IDs.iouWangBorrowed, context: w.ctx) == nil)
    }

    // MARK: - 换付钱的人

    @Test func changingThePayerMovesTheIOUAndNothingElse() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let p = try other(w)
        let debtID = try #require(p.debtIDs.first)
        let mineBefore = TransactionSnapshot(try #require(w.tx(p.receiptID)))
        let stamps = w.activeAwards(p.receiptID).map(\.id).sorted { $0.uuidString < $1.uuidString }
        let power = try #require(PowerEngine.status(context: w.ctx))
        let day = dayTotal(w)
        let before = rows(w)
        let records = recordCount(w)

        let record = try IOUEngine.changePayer(of: p.receiptID, to: .other(" 小王 "), context: w.ctx)
        #expect(w.tx(debtID)?.merchant == "小王")
        #expect(cents(w.tx(debtID)?.amount ?? 0) == -2400)
        #expect(TransactionSnapshot(try #require(w.tx(p.receiptID))) == mineBefore)           // 店里那张一格没动
        #expect(w.activeAwards(p.receiptID).map(\.id).sorted { $0.uuidString < $1.uuidString } == stamps)   // 章不动
        #expect(PowerEngine.status(context: w.ctx) == power)                                  // 电力不变
        #expect(dayTotal(w) == day)                                                           // 账本那格不变
        #expect(recordCount(w) == records + 1)
        #expect(record.titleZh == "换了谁付的 Nando's 小李 → 小王")
        #expect(record.titleEn == "Payer changed: Nando's 小李 → 小王")
        #expect(record.detailZh == "欠条 £24.00 换到小王名下")
        #expect(Set(record.entityIDs) == [debtID, p.receiptID])
        #expect(HistoryEngine.canUndo(record, context: w.ctx))

        // 小王名下原来那张（借入 £500、还了 £200）各算各的：两张，不合并。
        let wang = IOUEngine.iOwe(context: w.ctx).filter { $0.who == "小王" }
        #expect(wang.map { cents($0.amount) }.sorted() == [2400, 30000])
        #expect(IOUEngine.owedShare(of: p.receiptID, context: w.ctx)?.payer == "小王")

        // 同一个人再换一次 = 没变；没名字 = 拒。
        #expect(throws: OwedShareRefusal.unchanged) { try IOUEngine.changePayer(of: p.receiptID, to: .other("小王"), context: w.ctx) }
        #expect(throws: OwedShareRefusal.missingPayer) { try IOUEngine.changePayer(of: p.receiptID, to: .other("  "), context: w.ctx) }
        #expect(throws: OwedShareRefusal.notOwedShare) {
            try IOUEngine.changePayer(of: MockupFixture.IDs.aaMine, to: .other("小王"), context: w.ctx)
        }

        try HistoryEngine.undo(record, context: w.ctx)
        #expect(rows(w) == before)
    }

    @Test func choosingMeWithATotalTurnsTheOtherSharesIntoIOUsOwedToMe() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let p = try other(w)
        let debtID = try #require(p.debtIDs.first)
        let before = rows(w)
        let stamps = w.activeAwards(p.receiptID).count

        let record = try IOUEngine.changePayer(of: p.receiptID, to: .me, context: w.ctx)
        #expect(w.tx(debtID) == nil)                                    // 我欠小李的那张删掉
        let mine = try #require(w.tx(p.receiptID))
        #expect(cents(mine.amount) == 2400)                             // 店里那张不变
        #expect(mine.isAA)
        #expect(mine.splitTotal == nil && mine.splitPeople == nil)      // 我付的：一共 / 人数从行上算，两格清掉
        let debts = IOUEngine.splitDebts(of: p.receiptID, context: w.ctx)
        #expect(debts.map { cents($0.amount) } == [2400, 2400, 2400])   // 另外三份：别人欠我
        #expect(Set(debts.map(\.merchant)) == [ "小李", IOUEngine.aaPlaceholderName(3), IOUEngine.aaPlaceholderName(4)])
        #expect(debts.allSatisfy { $0.kind == .loanOut && $0.splitSourceID == p.receiptID })
        #expect(IOUEngine.owedShare(of: p.receiptID, context: w.ctx) == nil)   // 变成 19 那种了
        #expect(w.activeAwards(p.receiptID).count == stamps)
        #expect(record.titleZh == "换了谁付的 Nando's 小李 → 我")
        #expect(record.detailZh == "欠小李 £24.00 的欠条删了 · 另外 3 份成了别人欠我 £72.00")

        try HistoryEngine.undo(record, context: w.ctx)
        #expect(rows(w) == before)
        #expect(w.tx(p.receiptID)?.splitTotal == 96)                    // 撤销换人：两格回到原样
        #expect(w.tx(p.receiptID)?.splitPeople == 4)
        #expect(IOUEngine.owedShare(of: p.receiptID, context: w.ctx)?.facts == OwedShareFacts(total: 96, people: 4))
    }

    @Test func choosingMeWithoutATotalLeavesAPlainReceipt() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let p = try pay(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小李"))
        let debtID = try #require(p.debtIDs.first)
        let before = rows(w)
        let record = try IOUEngine.changePayer(of: p.receiptID, to: .me, context: w.ctx)
        #expect(w.tx(debtID) == nil)
        let mine = try #require(w.tx(p.receiptID))
        #expect(mine.isAA == false)
        #expect(cents(mine.amount) == 2400)
        #expect(IOUEngine.splitDebts(of: p.receiptID, context: w.ctx).isEmpty)
        #expect(record.detailZh == "欠小李 £24.00 的欠条删了 · 成了一张普通的小票")
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(rows(w) == before)
    }

    @Test func aRepaidIOUMustHaveItsRepaymentUndoneFirst() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let p = try other(w)
        let debtID = try #require(p.debtIDs.first)
        let repay = try IOUEngine.settle(debtID, amount: 10, context: w.ctx)
        let share = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        #expect(share.untouched == false)
        #expect(cents(share.repaid) == 1000)
        let before = rows(w)
        #expect(throws: OwedShareRefusal.repaid(amount: 10, currency: "GBP")) {
            try IOUEngine.changePayer(of: p.receiptID, to: .other("小王"), context: w.ctx)
        }
        #expect(throws: OwedShareRefusal.repaid(amount: 10, currency: "GBP")) {
            try IOUEngine.changePayer(of: p.receiptID, to: .me, context: w.ctx)
        }
        // S5 · RULINGS F9-64：改怎么分不再一律拒 —— 新的欠条额不小于已还就照写（AIS5OwedAmountTests 钉着），比已还的小才拒。
        #expect(throws: OwedShareRefusal.belowRepaid(repaid: 10, currency: "GBP")) {
            try IOUEngine.changeSplit(of: p.receiptID, total: 96, people: 3, mine: 8, context: w.ctx)
        }
        #expect(rows(w) == before)                                      // 拒了就一行不写
        // 撤销那次还款之后就能换了。
        try HistoryEngine.undo(repay, context: w.ctx)
        try IOUEngine.changePayer(of: p.receiptID, to: .other("小王"), context: w.ctx)
        #expect(w.tx(debtID)?.merchant == "小王")
    }

    // MARK: - 改怎么分

    @Test func fourPeopleToThreeChangesTheReceiptTheIOUThePowerAndTheLedgerCell() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let p = try other(w)
        let debtID = try #require(p.debtIDs.first)
        let stamps = w.activeAwards(p.receiptID).map(\.id).sorted { $0.uuidString < $1.uuidString }
        let spent = cents(try #require(PowerEngine.status(context: w.ctx)).spent)
        let day = dayTotal(w)
        let before = rows(w)
        let records = recordCount(w)

        let record = try IOUEngine.changeSplit(of: p.receiptID, total: 96, people: 3, context: w.ctx)
        let mine = try #require(w.tx(p.receiptID))
        #expect(cents(mine.amount) == 3200)
        #expect(mine.splitTotal == 96)
        #expect(mine.splitPeople == 3)
        #expect(mine.project == nil)
        #expect(cents(w.tx(debtID)?.amount ?? 0) == -3200)
        #expect(w.tx(debtID)?.merchant == "小李")
        #expect(w.tx(debtID)?.note == L("Nando's · 3 人 AA", "Nando's · split 3 ways"))
        #expect(w.activeAwards(p.receiptID).map(\.id).sorted { $0.uuidString < $1.uuidString } == stamps)   // 章不动
        #expect(cents(try #require(PowerEngine.status(context: w.ctx)).spent) == spent + 800)               // 电力跟着变
        #expect(dayTotal(w) == day + 800)                                                                   // 账本那格跟着变
        #expect(recordCount(w) == records + 1)
        #expect(record.changeKind == .editAmount)
        #expect(record.titleZh == "改了怎么分 Nando's £24.00 → £32.00")
        #expect(record.detailZh == "一共 £96.00 · 3 人 · 欠小李 £24.00 → £32.00")
        #expect(Set(record.entityIDs) == [debtID, p.receiptID])
        let share = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        #expect(share.facts == OwedShareFacts(total: 96, people: 3))
        #expect(share.isEven)

        #expect(throws: OwedShareRefusal.unchanged) { try IOUEngine.changeSplit(of: p.receiptID, total: 96, people: 3, context: w.ctx) }
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(rows(w) == before)
        #expect(w.tx(p.receiptID)?.splitTotal == 96)                    // 撤销改怎么分：两格回到 96 · 4 人
        #expect(w.tx(p.receiptID)?.splitPeople == 4)
    }

    @Test func keepingMyOwnNumberOnlyAddsTheSentence() throws {
        let w = try U2World()
        defer { w.tearDown() }
        // 只知道我的那份 £24 → 补上「一共 100、4 个人」、留我说的 24（118）。
        let p = try pay(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小李"))
        let debtID = try #require(p.debtIDs.first)
        let before = rows(w)
        let record = try IOUEngine.changeSplit(of: p.receiptID, total: 100, people: 4, mine: 24, context: w.ctx)
        #expect(cents(w.tx(p.receiptID)?.amount ?? 0) == 2400)
        #expect(cents(w.tx(debtID)?.amount ?? 0) == -2400)
        #expect(w.tx(p.receiptID)?.splitTotal == 100)
        #expect(w.tx(p.receiptID)?.splitPeople == 4)
        #expect(w.tx(debtID)?.note == L("Nando's · 4 人 AA", "Nando's · split 4 ways"))
        #expect(record.changeKind == .editNote)
        #expect(record.titleZh == "补上了一共和人数 Nando's £24.00")
        #expect(record.detailZh == "一共 £100.00 · 4 人 · 记的不变")
        let share = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        #expect(share.facts == OwedShareFacts(total: 100, people: 4))
        #expect(share.isEven == false)                                  // 平分是 £25，留的是 £24
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(rows(w) == before)
        #expect(w.tx(p.receiptID)?.splitTotal == nil)                   // 撤销「补上」：两格回到没写
        #expect(w.tx(p.receiptID)?.splitPeople == nil)

        // 改成平分 £25：店里那张和欠条一起改。
        let even = try IOUEngine.changeSplit(of: p.receiptID, total: 100, people: 4, context: w.ctx)
        #expect(cents(w.tx(p.receiptID)?.amount ?? 0) == 2500)
        #expect(cents(w.tx(debtID)?.amount ?? 0) == -2500)
        #expect(even.changeKind == .editAmount)

        // 还过钱的欠条：只补一句交代（钱数不动）照样能写。
        let q = try pay(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小周"))
        try IOUEngine.settle(try #require(q.debtIDs.first), amount: 10, context: w.ctx)
        try IOUEngine.changeSplit(of: q.receiptID, total: 96, people: 4, context: w.ctx)
        #expect(IOUEngine.owedShare(of: q.receiptID, context: w.ctx)?.facts == OwedShareFacts(total: 96, people: 4))
        // 分不开的（一共比我的那份还少）拒。
        #expect(throws: IOUEngine.Refusal.invalidShare) { try IOUEngine.changeSplit(of: q.receiptID, total: 20, people: 4, mine: 24, context: w.ctx) }
    }

    @Test func debtNoteFollowsThePeopleCount() {
        #expect(IOUEngine.debtNote("Nando's · 4 人 AA", people: 3) == "Nando's · 3 人 AA")
        #expect(IOUEngine.debtNote("Nando's · split 4 ways", people: 3) == "Nando's · split 3 ways")
        #expect(IOUEngine.debtNote("Nando's · AA", people: 4) == "Nando's · 4 人 AA")
        #expect(IOUEngine.debtNote("Nando's · split", people: 4) == "Nando's · split 4 ways")
        #expect(IOUEngine.debtNote("Nando's 晚饭 · 4 人 AA", people: 5) == "Nando's 晚饭 · 5 人 AA")
        #expect(IOUEngine.debtNote("自己写的备注", people: 5) == "自己写的备注")
        #expect(IOUEngine.debtNote(nil, people: 5) == nil)
    }

    // MARK: - 备份：两格不丢、坏值折 nil

    /// 把备份 JSON 里某一张小票的几个键换掉 / 删掉（`NSNull` = 删掉这个键）。
    private func patching(_ data: Data, id: UUID, _ changes: [String: Any]) throws -> Data {
        var root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var rows = try #require(root["transactions"] as? [[String: Any]])
        let i = try #require(rows.firstIndex { ($0["id"] as? String) == id.uuidString })
        for (k, v) in changes { if v is NSNull { rows[i].removeValue(forKey: k) } else { rows[i][k] = v } }
        root["transactions"] = rows
        return try JSONSerialization.data(withJSONObject: root)
    }

    @Test func v7BackupCarriesTheTwoColumns() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let p = try other(w)
        let data = try ExportEngine.backupJSON(context: w.ctx)
        let before = try ExportEngine.makeBackup(context: w.ctx)
        #expect(before.transactions.first { $0.id == p.receiptID }?.splitTotal == 96)

        // 导出 → 清空 → 恢复：两格原样回来（逐行快照相等也覆盖到它们），那句交代读得出来。
        try MockupFixture.clearAll(w.ctx)
        try ExportEngine.restore(from: data, context: w.ctx)
        #expect(try ExportEngine.makeBackup(context: w.ctx).transactions == before.transactions)
        #expect(w.tx(p.receiptID)?.splitTotal == 96)
        #expect(w.tx(p.receiptID)?.splitPeople == 4)
        #expect(IOUEngine.owedShare(of: p.receiptID, context: w.ctx)?.facts == OwedShareFacts(total: 96, people: 4))

        // 坏值（一共是负数 / 人数是 1 / 只剩一格）：不拒整份备份，这张的两格都折 nil，别的格不动。
        for changes in [["splitTotal": -5.0], ["splitPeople": 1], ["splitPeople": NSNull()], ["splitTotal": NSNull()]] as [[String: Any]] {
            let counts = try ExportEngine.restore(from: try patching(data, id: p.receiptID, changes), context: w.ctx)
            #expect(counts == before.counts)
            let row = try #require(w.tx(p.receiptID))
            #expect(row.splitTotal == nil && row.splitPeople == nil)
            #expect(cents(row.amount) == 2400)
            #expect(IOUEngine.owedShare(of: p.receiptID, context: w.ctx)?.facts == nil)   // 当成只知道我的那份
        }
        // 这两格出现之前导出的备份（没有这两个键）照样恢复：全是 nil。
        let old = try v7StrippingJSONKeys(["splitTotal", "splitPeople"], from: data)
        #expect(String(decoding: old, as: UTF8.self).contains("splitTotal") == false)
        #expect(try ExportEngine.restore(from: old, context: w.ctx) == before.counts)
        #expect(w.transactions.allSatisfy { $0.splitTotal == nil && $0.splitPeople == nil })
        // CSV 不带这两格：表头还是原来那 26 列，那张小票的 project 一列是空的。
        try ExportEngine.restore(from: data, context: w.ctx)
        #expect(ExportEngine.csvHeader.count == 26)
        #expect(ExportEngine.csvHeader.contains("splitTotal") == false && ExportEngine.csvHeader.contains("splitPeople") == false)
        let fields = ExportEngine.csvFields(try #require(w.tx(p.receiptID)))
        let projectColumn = try #require(ExportEngine.csvHeader.firstIndex(of: "project"))
        #expect(fields[projectColumn] == "")
        #expect(fields.contains { $0.contains("aa-other") } == false)
    }

    /// 1.0 格式的那份自动备份（`LedgerExport` / `TransactionManager.importSnapshot`）：两格同样带着，导入时同一条归一。
    @Test func legacyFormatBackupCarriesTheTwoColumns() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let p = try other(w)
        let snapshot = try LedgerExport.snapshot(context: w.ctx)
        let entry = try #require(snapshot.transactions.first { $0.id == p.receiptID })
        #expect(entry.splitTotal == 96 && entry.splitPeople == 4 && entry.project == nil)
        let data = try LedgerExport.makeEncoder().encode(snapshot)

        func imported(_ data: Data) throws -> Transaction {
            let container = try SharedModelContainer.makeInMemoryContainer()
            let ctx = ModelContext(container)
            _ = try TransactionManager(context: ctx).importSnapshot(try LedgerImport.decode(data))
            let id = p.receiptID
            let row = try #require(try ctx.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.id == id })).first)
            // 行从它的库里拿出来之后库就放掉了：把要比的几格抄成一行离线的。
            return Transaction(amount: row.amount, merchant: row.merchant, date: row.date,
                               splitTotal: row.splitTotal, splitPeople: row.splitPeople)
        }
        let back = try imported(data)
        #expect(back.splitTotal == 96 && back.splitPeople == 4)
        #expect(cents(back.amount) == 2400)
        // 坏值 / 读不成数 / 只剩一格：两格都折 nil，这一行照样导进来。
        for changes in [["splitTotal": -5.0], ["splitPeople": 51], ["splitTotal": "九十六"], ["splitPeople": NSNull()]] as [[String: Any]] {
            let row = try imported(try patching(data, id: p.receiptID, changes))
            #expect(row.splitTotal == nil && row.splitPeople == nil)
            #expect(cents(row.amount) == 2400)
        }
        // 没有这两个键的旧文件：nil。
        let old = try imported(try v7StrippingJSONKeys(["splitTotal", "splitPeople"], from: data))
        #expect(old.splitTotal == nil && old.splitPeople == nil)
    }

    // MARK: - 撤销和删除：两样一起

    @Test func deletingOrUndoingTheReceiptTakesTheMovedIOUToo() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let untouched = rows(w)
        let p = try other(w)
        let debtID = try #require(p.debtIDs.first)
        try IOUEngine.changePayer(of: p.receiptID, to: .other("小王"), context: w.ctx)
        try IOUEngine.changeSplit(of: p.receiptID, total: 96, people: 3, context: w.ctx)
        let after = rows(w)

        // 删：小票和（换到小王名下、改成 £32 的）欠条一起删，点名；撤销一起回来。
        let cascade = IOUEngine.deleteCascade(of: p.receiptID, context: w.ctx)
        #expect(cascade.removed.map(\.who) == ["小王"])
        #expect(cascade.removed.map { cents($0.amount) } == [3200])
        let deleted = try ReceiptWriter.delete(try #require(w.tx(p.receiptID)), context: w.ctx)
        #expect(w.tx(p.receiptID) == nil)
        #expect(w.tx(debtID) == nil)
        try HistoryEngine.undo(deleted, context: w.ctx)
        #expect(rows(w) == after)

        // 撤销最早「记上」那一条：两样一起走（后来那两条只改了这两行的格子，随它一起记成撤销）。
        let first = try #require(p.recordIDs.first.flatMap { HistoryEngine.record(id: $0, context: w.ctx) })
        #expect(HistoryEngine.canUndo(first, context: w.ctx))
        try HistoryEngine.undo(first, context: w.ctx)
        #expect(w.tx(p.receiptID) == nil)
        #expect(w.tx(debtID) == nil)
        #expect(rows(w) == untouched)
    }
}
