//
//  AIS5TwoBoxTests.swift
//  financeTests · v7 第三轮 · 单元 S5：「我的那份自己填」两个数框（新稿 126–128 / 140，UI-SPEC §3.20；RULINGS F9-66「稿来了再照着改」）
//
//  · 126：进店页上补（115 → 一共多少那一层）切到「我的那份自己填」：单子第一行「**£24.00** · 你填的 · 平分的话是 £25」、小票上多印「· 不是平分」，
//    钮「补上 · 我的那份 £24」；一共可以空着（和没补一样，只记我的那份）。
//  · 127：我的那份比一共还多 ⇒ 橙边纸条 + 一行「现在记的 · 都没动」+ 灰钮「先把数对上」；记上之后 / 已经写了一共的，一共删空按不下去，纸条不说那半句。
//  · 128：记上之后改成我的 £30 ⇒「£24 → **£30.00** · 你填的 · 平分是 £24」+ 121 那三行、钮「改成我的 £30」；140 是同一个样子里填了 £8。
//  · 光标落在哪儿：一共空着先填一共，两个都有数先填我的那份；点另一个框换过去；118 挑「£24 · 我说的」= 切到这一档。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIS5TwoBoxTests {

    private func kv(_ lines: [(String, String)]) -> [String] { lines.map { "\($0.0)|\(STReceiptKV.plain($0.1))" } }
    private let when = MockupFixture.date(2026, 11, 22, 19, 40)

    /// 115 上补一共和人数的那一层（只知道我的那份 £24 · 小李付的）。
    private func adding(total: Double?, people: Int = 4, mine: Double?, split: OwedSplitSheetModel.Split = .custom) -> OwedSplitSheetModel {
        OwedSplitSheetModel(stage: .draft, hadFacts: false, payer: "小李", currency: "GBP", said: 24, oldTotal: nil, oldPeople: nil,
                            shop: "Food", powerOn: true, day: "11.24", repaid: 0, total: total, people: people,
                            split: split, customMine: mine)
    }

    private func withTotal(_ w: U2World) throws -> ReceiptWriter.Payment {
        let shop = try w.shop("eat")
        let d = ReceiptDraft(shopID: shop.id, merchant: "Nando's", amount: 96, currencyCode: "GBP", date: when, note: "和同事",
                             stickers: [.aa], source: ReceiptSource.manual,
                             aa: .even(total: 96, people: 4, currency: "GBP", payer: "小李"), shopName: shop.name)
        return try ReceiptWriter.pay(d, shop: shop, learn: false, context: w.ctx, now: when)
    }

    // MARK: - 126 补的时候

    @Test func typingMyOwnShareWhileAddingTheTotal() {
        let m = adding(total: 100, mine: 24)
        #expect(m.result == OwedSplitResult(total: 100, people: 4, mine: 24, even: false))
        #expect(kv(m.slip("zh-Hans")) == ["我的那份|£24.00 · 你填的 · 平分的话是 £25", "店里记|£24 · 不变", "欠条|我欠小李 £24 · 不变",
                                          "小票上多印|一共 £100 · 4 人 · 不是平分"])
        #expect(m.slip("zh-Hans").first?.1 == "**£24.00** · 你填的 · 平分的话是 £25")
        #expect(kv(m.slip("en")) == ["My share|£24.00 · typed · even split: £25", "In the shop|£24 · unchanged", "IOU|I owe 小李 £24 · unchanged",
                                     "Extra receipt line|£100 in all · 4 people · not even"])
        #expect(m.confirm("zh-Hans") == ("补上 · 我的那份 £24", true))
        #expect(m.cancelTitle("zh-Hans") == "不写了")
        #expect(m.warnNote("zh-Hans") == nil)
        #expect(m.boxLabel(editingMine: false, lang: "zh-Hans") == "一共 · £ GBP")
        #expect(m.mineBoxLabel("zh-Hans") == "我的那份 · £")
        #expect(m.mineBoxLabel("en") == "MY SHARE · £")
        #expect(m.twoBoxHint("zh-Hans") == "键盘填的是亮着的那个框 · 点另一个框换过去")
        #expect(m.twoBoxHint("en") == "Keypad fills the lit box · tap the other to switch")
        // 自己填的正好是平分的那一份：不说「不是平分」。
        let even = adding(total: 96, mine: 24)
        #expect(kv(even.slip("zh-Hans")).last == "小票上多印|一共 £96 · 4 人")
        #expect(even.result?.even == true)
    }

    @Test func theTotalMayStayEmptyOnlyWhileAddingOnTheEntryPage() throws {
        // 126：一共空着 = 和没补一样，只记我的那份。
        let same = adding(total: nil, mine: 24)
        #expect(same.totalMayBeEmpty)
        #expect(same.result == OwedSplitResult(total: nil, people: 4, mine: 24, even: false))
        #expect(kv(same.slip("zh-Hans")) == ["我的那份|£24.00 · 你填的", "店里记|£24 · 不变", "欠条|我欠小李 £24 · 不变"])
        #expect(same.confirm("zh-Hans") == ("补上 · 我的那份 £24", true))
        let changed = adding(total: nil, mine: 30)
        #expect(kv(changed.slip("zh-Hans")) == ["我的那份|£24 → £30.00 · 你填的", "店里记|£24 → £30", "欠条|我欠小李 £24 → £30"])
        #expect(changed.confirm("en") == ("Add · my share £30", true))
        // 平分那一档照旧要一共。
        let evenEmpty = adding(total: nil, mine: nil, split: .even)
        #expect(evenEmpty.result == nil)
        #expect(evenEmpty.confirm("zh-Hans") == ("先填一共多少", false))

        // 记上之后、写了一共的（128 那一层）：一共删空按不下去（删掉一共这件事稿图没画）。
        let w = try U2World()
        defer { w.tearDown() }
        let p = try withTotal(w)
        let share = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        var logged = OwedReceiptSheets.splitModel(share, sheet: .splitCustom(people: 4, mine: 30), powerOn: true, day: "11.22")
        #expect(logged.totalMayBeEmpty == false)
        logged.total = nil
        #expect(logged.result == nil)
        #expect(logged.confirm("zh-Hans") == ("先填一共多少", false))
        #expect(kv(logged.slip("zh-Hans")) == ["我的那份|先填一共多少"])
    }

    // MARK: - 127 两个数对不上

    @Test func myShareAboveTheTotalIsStoppedWithTheOrangeNote() throws {
        let m = adding(total: 20, mine: 24)
        #expect(m.overTotal)
        #expect(m.result == nil)
        let note = try #require(m.warnNote("zh-Hans"))
        #expect(note.small == "CHECK · 两个数对不上")
        #expect(note.text == "我的那份 £24 比一共 £20 还多。改一个数，或者把一共删空不写。")
        #expect(note.bold == ["£24", "£20"])
        let en = try #require(m.warnNote("en"))
        #expect(en.small == "CHECK · THE NUMBERS DON'T FIT")
        #expect(en.text == "My share £24 is more than the total £20. Change one number, or clear the total.")
        #expect(kv(m.slip("zh-Hans")) == ["现在记的|店里 £24 · 欠条 我欠小李 £24 · 都没动"])
        #expect(kv(m.slip("en")) == ["Logged now|Shop £24 · IOU £24 · untouched"])
        #expect(m.confirm("zh-Hans") == ("先把数对上", false))
        #expect(m.confirm("en") == ("Fix the numbers first", false))
        // 自己填的那份删空了：同样一行「现在记的」、灰钮，不出纸条。
        let empty = adding(total: 100, mine: nil)
        #expect(empty.warnNote("zh-Hans") == nil)
        #expect(kv(empty.slip("zh-Hans")) == ["现在记的|店里 £24 · 欠条 我欠小李 £24 · 都没动"])
        #expect(empty.confirm("zh-Hans") == ("先把数对上", false))
        // 正好等于一共照样能写（同 `aaShares` 别人付的那一支的口径）。
        #expect(adding(total: 24, mine: 24).result == OwedSplitResult(total: 24, people: 4, mine: 24, even: false))

        // 记上之后、写了一共的：一共删不了，纸条不说「或者把一共删空不写」。
        let w = try U2World()
        defer { w.tearDown() }
        let p = try withTotal(w)
        let share = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        var logged = OwedReceiptSheets.splitModel(share, sheet: .splitCustom(people: 4, mine: 30), powerOn: true, day: "11.22")
        logged.total = 20
        #expect(logged.warnNote("zh-Hans")?.text == "我的那份 £30 比一共 £20 还多。改一个数就行。")
        #expect(logged.warnNote("en")?.text == "My share £30 is more than the total £20. Change one of them.")
        #expect(kv(logged.slip("zh-Hans")) == ["现在记的|店里 £24 · 欠条 我欠小李 £24 · 都没动"])
    }

    // MARK: - 128 记上之后 / 140

    @Test func typingMyShareAfterLoggingChangesBothAndUndoes() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let p = try withTotal(w)
        let debtID = try #require(p.debtIDs.first)
        let share = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        let m = OwedReceiptSheets.splitModel(share, sheet: .splitCustom(people: 4, mine: 30), powerOn: true, day: "11.22")
        #expect(m.sub("zh-Hans") == "已经记上了：一共 £96 · 4 人平分 · 我的那份 £24")
        #expect(kv(m.slip("zh-Hans")) == ["我的那份|£24 → £30.00 · 你填的 · 平分是 £24", "吃饭铺这张|£24 → £30 · 账本 11.22 那格、电力跟着变",
                                          "欠条|我欠小李 £24 → £30", "章和回执|章不动 · 回执里能撤销"])
        #expect(m.slip("zh-Hans").first?.1 == "£24 → **£30.00** · 你填的 · 平分是 £24")
        #expect(kv(m.slip("en")).first == "My share|£24 → £30.00 · typed · even split: £24")
        #expect(m.confirm("zh-Hans") == ("改成我的 £30", true))
        #expect(m.confirm("en") == ("Set my share to £30", true))
        #expect(m.cancelTitle("zh-Hans") == "取消")
        // 按下去：小票页那一层走的就是这一个（`IOUEngine.changeSplit`，自己填的那份带 mine）。
        let r = try #require(m.result)
        let before = w.transactions.map { String(describing: TransactionSnapshot($0)) }.sorted()
        let record = try IOUEngine.changeSplit(of: p.receiptID, total: try #require(r.total), people: r.people, mine: r.even ? nil : r.mine,
                                               context: w.ctx)
        #expect(Int(((w.tx(p.receiptID)?.amount ?? 0) * 100).rounded()) == 3000)
        #expect(Int(((w.tx(debtID)?.amount ?? 0) * 100).rounded()) == -3000)
        #expect(w.tx(p.receiptID)?.splitTotal == 96)
        #expect(w.tx(p.receiptID)?.splitPeople == 4)
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(w.transactions.map { String(describing: TransactionSnapshot($0)) }.sorted() == before)

        // 140：还过 £10，自己填 £8 ⇒ 140 的纸条 + 一行「现在记的」+ 灰钮。
        try IOUEngine.settle(debtID, amount: 10, context: w.ctx)
        let part = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        let blocked = OwedReceiptSheets.splitModel(part, sheet: .splitCustom(people: 4, mine: 8), powerOn: true, day: "11.22")
        #expect(blocked.sub("zh-Hans") == "已经记上了：一共 £96 · 我的那份 £24 · 欠条还了 £10")
        #expect(blocked.warnNote("zh-Hans")?.small == "CHECK · 比已经还的还小")
        #expect(kv(blocked.slip("zh-Hans")) == ["现在记的|店里 £24 · 欠条 £24 · 还了 £10 · 都没动"])
        #expect(blocked.confirm("zh-Hans") == ("先把数对上", false))
    }

    // MARK: - 光标落在哪儿、点框换过去、118 挑「我说的」

    @Test func whereTheKeypadLandsAndHowItMoves() {
        // 一共空着：切过来先填一共。
        let fresh = OwedSplitSheetState(model: adding(total: nil, mine: nil, split: .even))
        fresh.setSplit("custom")
        #expect(fresh.model.split == .custom)
        #expect(fresh.editingMine == false)
        #expect(fresh.model.customMine == 24)                                   // 我的那份填着说的那个数
        fresh.press(.digit(5))
        fresh.press(.digit(0))
        #expect(fresh.model.total == 50)
        fresh.focus(mine: true)
        #expect(fresh.editingMine)
        // 两个都有数：落在我的那份。
        let both = OwedSplitSheetState(model: adding(total: 100, mine: nil, split: .even))
        both.setSplit("custom")
        #expect(both.editingMine)
        // 稿图屏 127 那一刻：键盘在「一共」。
        var start = adding(total: 20, mine: 24)
        start.startOnTotal = true
        #expect(OwedSplitSheetState(model: start).editingMine == false)
        #expect(OwedSplitSheetState(model: adding(total: 100, mine: 24)).editingMine)
        // 平分那一档点框不换（只有一个框）。
        let evenState = OwedSplitSheetState(model: adding(total: 100, mine: nil, split: .even))
        evenState.focus(mine: true)
        #expect(evenState.editingMine == false)
        // 切回平分：两个框并回一个。
        both.setSplit("even")
        #expect(both.model.split == .even)
        #expect(both.editingMine == false)
        // 118 挑「£24 · 我说的」= 切到这一档（→ 126），我的那份就是说的那个数。
        let diff = OwedSplitSheetState(model: adding(total: 100, mine: nil, split: .even))
        #expect(diff.model.mismatch)
        diff.chooseSaid()
        #expect(diff.model.split == .custom)
        #expect(diff.model.customMine == 24)
        #expect(diff.editingMine)
        #expect(kv(diff.model.slip("zh-Hans")).first == "我的那份|£24.00 · 你填的 · 平分的话是 £25")
    }
}
