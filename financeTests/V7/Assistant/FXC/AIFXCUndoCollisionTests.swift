//
//  AIFXCUndoCollisionTests.swift
//  financeTests · v7 AI 接口批 · 修复单元 FX-C：撤销与后来的改动撞车（复审 R1-6；X1-NOTES ⑥-4）
//
//  · 被后面的改动压过（改备注 / 改金额 / 换店 / 贴纸 / 删除）：撤不了，原因点名那一行、那条回执、那几格；一行不写（整本账快照不变）。
//  · 逐条倒着撤（先撤后面那条）照样撤得回去，最后回到两次改动之前。
//  · 撤销 AA 付款：欠条没收过钱 → 小票和欠条一起撤；收过一部分 / 结清 → 拒绝，不留落单的还款行。
//  · 「显示能不能撤」（52 屏那一列、`get_history` 的 `undoable`）与按下去的结果一致。
//  · 撤「新记」时后来只改了这一行格子的回执：一起记成撤销（结果同逐条倒着撤）。
//  世界用 U2 的 `U2World`（内存库 + 稿图数据集 + 真 StampEngine + 钉住的钟 —— 回执时刻全相同，次序只能靠写入先后）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIFXCUndoCollisionTests {

    // MARK: 夹具

    /// 新记一张店里的小票（07 屏付款那条路），返回小票和付款那条回执。
    private func receipt(_ w: U2World, amount: Double = 6.5, merchant: String = "FXC Cafe",
                         note: String? = nil) throws -> (tx: Transaction, record: ChangeRecord) {
        let shop = try w.shop("eat")
        let p = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: merchant, amount: amount, currencyCode: "GBP",
                                                   date: MockupFixture.now, note: note, source: ReceiptSource.manual),
                                      shop: shop, learn: false, context: w.ctx, now: MockupFixture.now)
        let tx = try #require(w.tx(p.receiptID))
        let record = try #require(p.recordIDs.first.flatMap { HistoryEngine.record(id: $0, context: w.ctx) })
        return (tx, record)
    }

    /// 四人 AA（我付的，阿明 / 小周 / Sam），返回我那份、三张欠条、付款那条回执。
    private func aa(_ w: U2World) throws -> (mine: Transaction, debts: [Transaction], record: ChangeRecord) {
        let shop = try w.shop("eat")
        let p = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: "FXC 火锅", amount: 96, currencyCode: "GBP",
                                                   date: MockupFixture.now, stickers: [.aa], source: ReceiptSource.manual,
                                                   aa: AASplitDraft.even(total: 96, people: 4, currency: "GBP",
                                                                         names: ["阿明", "小周", "Sam"])),
                                      shop: shop, learn: false, context: w.ctx, now: MockupFixture.now)
        let mine = try #require(w.tx(p.receiptID))
        let debts = p.debtIDs.compactMap { w.tx($0) }
        try #require(debts.count == 3)
        let record = try #require(p.recordIDs.first.flatMap { HistoryEngine.record(id: $0, context: w.ctx) })
        return (mine, debts, record)
    }

    /// 整本账的样子：每一行小票的整行快照、每条回执撤没撤、回执条数、每个章收没收。
    private func ledger(_ w: U2World) -> [String] {
        let rows = w.transactions.map { "tx " + String(describing: TransactionSnapshot($0)) }
        let records = ((try? w.ctx.fetch(FetchDescriptor<ChangeRecord>())) ?? [])
            .map { "rec \($0.id) undone=\(String(describing: $0.undoneAt))" }
        let awards = ((try? w.ctx.fetch(FetchDescriptor<Award>())) ?? [])
            .map { "award \($0.id) revoked=\(String(describing: $0.revokedAt))" }
        return (rows + records + awards).sorted()
    }

    /// 撤不了：原因是撞车、引擎抛 `.conflict`（与判定同一句）、整本账一字不变。
    private func expectRefused(_ w: U2World, _ record: ChangeRecord, reason: HistoryEngine.UndoRefusal.Reason,
                               sourceLocation: SourceLocation = #_sourceLocation) throws -> HistoryEngine.UndoRefusal {
        let refusal = try #require(HistoryEngine.undoRefusal(record, context: w.ctx), sourceLocation: sourceLocation)
        #expect(refusal.reason == reason, sourceLocation: sourceLocation)
        #expect(HistoryEngine.canUndo(record, context: w.ctx) == false, sourceLocation: sourceLocation)
        let before = ledger(w)
        do {
            try HistoryEngine.undo(record, context: w.ctx)
            Issue.record("撤成了：应当拒绝", sourceLocation: sourceLocation)
        } catch let error as HistoryEngine.UndoError {
            #expect(error == .conflict(zh: refusal.zh, en: refusal.en), sourceLocation: sourceLocation)
        }
        #expect(ledger(w) == before, "拒绝之后整本账应一字不变", sourceLocation: sourceLocation)
        #expect(record.undoneAt == nil, sourceLocation: sourceLocation)
        return refusal
    }

    // MARK: 被后面的改动压过

    @Test func aLaterNoteEditBlocksUndoingTheAmountEdit() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let (tx, _) = try receipt(w)
        let amountEdit = try #require(try ReceiptWriter.editAmount(tx, to: 9, context: w.ctx))
        let noteEdit = try #require(try ReceiptWriter.editNote(tx, to: "午饭", context: w.ctx))
        #expect(amountEdit.at == noteEdit.at)                              // 钟钉着：次序只能靠写入先后

        let r = try expectRefused(w, amountEdit, reason: .changedLater)
        #expect(r.objectID == tx.id)
        #expect(r.laterRecordID == noteEdit.id)
        #expect(r.fields == [.note])
        #expect(r.zh.hasPrefix("这张小票之后又改过备注（「"))
        #expect(r.zh.hasSuffix("先撤那一条。"))
        #expect(r.en.hasPrefix("That receipt had its note changed since (\""))
        #expect(r.en.hasSuffix("Undo that one first."))
        #expect(e5Cents(tx.amount) == 900)
        #expect(tx.note == "午饭")

        // 后面那条照样能撤（它是最新的）。
        #expect(HistoryEngine.canUndo(noteEdit, context: w.ctx))
    }

    @Test func aLaterAmountEditBlocksUndoingTheNoteEdit() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let (tx, _) = try receipt(w)
        let noteEdit = try #require(try ReceiptWriter.editNote(tx, to: "午饭", context: w.ctx))
        let amountEdit = try #require(try ReceiptWriter.editAmount(tx, to: 12, context: w.ctx))
        let r = try expectRefused(w, noteEdit, reason: .changedLater)
        #expect(r.laterRecordID == amountEdit.id)
        #expect(r.fields == [.amount])
        #expect(r.zh.hasPrefix("这张小票之后又改过金额"))
    }

    @Test func aLaterShopChangeBlocksUndoingTheAmountEdit() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let (tx, _) = try receipt(w)
        let amountEdit = try #require(try ReceiptWriter.editAmount(tx, to: 9, context: w.ctx))
        let moved = try ReceiptWriter.editShop(tx, to: try w.shop("coffee"), remember: false, context: w.ctx)
        try #require(moved.count == 1)
        let r = try expectRefused(w, amountEdit, reason: .changedLater)
        #expect(r.laterRecordID == moved.first?.id)
        #expect(r.fields == [.shop])
        #expect(r.zh.hasPrefix("这张小票之后又改过店"))
    }

    @Test func aLaterStickerBlocksUndoingTheAmountEdit() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let (tx, _) = try receipt(w)
        let amountEdit = try #require(try ReceiptWriter.editAmount(tx, to: 9, context: w.ctx))
        let sticker = try StickerEngine.set(.tax, on: tx, context: w.ctx)
        let r = try expectRefused(w, amountEdit, reason: .changedLater)
        #expect(r.laterRecordID == sticker.id)
        #expect(r.fields == [.stickers])
        #expect(r.zh.hasPrefix("这张小票之后又改过贴纸"))
        #expect(r.en.hasPrefix("That receipt had its stickers changed since"))
    }

    @Test func aLaterDeleteBlocksUndoingTheAmountEdit() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let (tx, _) = try receipt(w)
        let id = tx.id
        let amountEdit = try #require(try ReceiptWriter.editAmount(tx, to: 9, context: w.ctx))
        let deleted = try ReceiptWriter.delete(tx, context: w.ctx)
        let r = try expectRefused(w, amountEdit, reason: .goneLater)
        #expect(r.objectID == id)
        #expect(r.laterRecordID == deleted.id)
        #expect(r.zh.hasPrefix("这张小票之后被删了（「"))
        #expect(r.en.hasPrefix("That receipt was deleted since"))
        #expect(w.tx(id) == nil)                                           // 没有被「写回字段」偷偷放回来
    }

    /// 先撤后面那条、再撤前面那条：两条都撤得回去，最后回到两次改动之前（逐条倒着撤）。
    @Test func undoingNewestFirstStillWorksAndEndsWhereItStarted() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let (tx, _) = try receipt(w, note: "原来的")
        let original = TransactionSnapshot(tx)
        let amountEdit = try #require(try ReceiptWriter.editAmount(tx, to: 9, context: w.ctx))
        let noteEdit = try #require(try ReceiptWriter.editNote(tx, to: "午饭", context: w.ctx))
        #expect(HistoryEngine.canUndo(amountEdit, context: w.ctx) == false)
        // 整组倒着撤之前先问一遍：把会先撤的那条当作已撤。
        #expect(HistoryEngine.undoVerdict(amountEdit, ignoring: [noteEdit.id], context: w.ctx) == .clean)

        try HistoryEngine.undo(noteEdit, context: w.ctx)
        #expect(HistoryEngine.canUndo(amountEdit, context: w.ctx))         // 后面那条撤了（连同它那条「撤销了 …」两相抵消）
        try HistoryEngine.undo(amountEdit, context: w.ctx)
        #expect(TransactionSnapshot(try #require(w.tx(tx.id))) == original)
    }

    /// 别的小票上的改动不相干：照旧能撤。
    @Test func aLaterEditOnAnotherReceiptDoesNotBlock() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let (a, _) = try receipt(w, merchant: "FXC A")
        let (b, _) = try receipt(w, merchant: "FXC B")
        let amountEdit = try #require(try ReceiptWriter.editAmount(a, to: 9, context: w.ctx))
        _ = try ReceiptWriter.editNote(b, to: "别的", context: w.ctx)
        #expect(HistoryEngine.undoVerdict(amountEdit, context: w.ctx) == .clean)
        try HistoryEngine.undo(amountEdit, context: w.ctx)
        #expect(e5Cents(a.amount) == 650)
        #expect(b.note == "别的")
    }

    // MARK: 撤「新记」：后来只改格子的随之一起算撤销

    @Test func undoingTheNewReceiptAfterANoteEditDeletesItAndRetiresTheNoteEdit() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let (tx, paid) = try receipt(w)
        let id = tx.id
        let noteEdit = try #require(try ReceiptWriter.editNote(tx, to: "午饭", context: w.ctx))
        #expect(HistoryEngine.undoVerdict(paid, context: w.ctx) == .clean)
        try HistoryEngine.undo(paid, context: w.ctx)
        #expect(w.tx(id) == nil)
        #expect(noteEdit.undoneAt != nil)                                  // 同逐条倒着撤：改备注那条也撤了
        #expect(w.activeAwards(id).isEmpty)                                // 写一句的章跟着收
        let row = HistoryModel.row(noteEdit, now: MockupFixture.now, lang: "zh-Hans",
                                   undoable: HistoryEngine.canUndo(noteEdit, context: w.ctx))
        #expect(row.trailing == .undone)
    }

    /// 后来那条除了这一行还动了别的（这里：换店时顺手学了规则 = 另一条回执，不算）—— 动过别的东西的不随之撤。
    @Test func undoingTheNewReceiptLeavesALaterMultiObjectChangeAlone() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let (tx, paid) = try receipt(w)
        let changes = try ReceiptWriter.editShop(tx, to: try w.shop("coffee"), remember: true, context: w.ctx)
        try #require(!changes.isEmpty)
        try HistoryEngine.undo(paid, context: w.ctx)
        #expect(w.tx(tx.id) == nil)
        let shopChange = try #require(changes.first)
        // 换店只写了这一行的格子 → 随之撤；学规则那条动的是规则表 → 留着。
        #expect(shopChange.undoneAt != nil)
        for other in changes.dropFirst() { #expect(other.undoneAt == nil) }
    }

    // MARK: 撤销 AA 付款

    @Test func undoingAnAAPaymentWithNoRepaymentTakesTheDebtsToo() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let (mine, debts, record) = try aa(w)
        #expect(HistoryEngine.undoVerdict(record, context: w.ctx) == .clean)
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(w.tx(mine.id) == nil)
        for d in debts { #expect(w.tx(d.id) == nil) }
    }

    @Test func undoingAnAAPaymentAfterAPartRepaymentIsRefused() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let (mine, debts, record) = try aa(w)
        let ming = try #require(debts.first { $0.merchant == "阿明" })
        try IOUEngine.settle(ming.id, amount: 10, context: w.ctx, now: MockupFixture.now)
        let r = try expectRefused(w, record, reason: .debtRepaid)
        #expect(r.objectID == ming.id)
        #expect(r.zh == "阿明的欠条已经收过 £10.00，撤不了；去钱庄处理。")
        #expect(r.en == "阿明 has already paid back £10.00 on that IOU, so this can't be undone. Sort it out in the Bank.")
        #expect(w.tx(mine.id) != nil)
        // 没有落单的还款行：每一笔还款都还分得到一张欠条。
        let book = IOUEngine.ledger(context: w.ctx)
        for repay in book.repayments { #expect(!(book.originsOf[repay.id] ?? []).isEmpty) }
    }

    @Test func undoingAnAAPaymentAfterAFullSettleIsRefused() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let (_, debts, record) = try aa(w)
        let sam = try #require(debts.first { $0.merchant == "Sam" })
        try IOUEngine.settle(sam.id, amount: 24, context: w.ctx, now: MockupFixture.now)
        #expect(w.tx(sam.id)?.settledAt != nil)
        let r = try expectRefused(w, record, reason: .debtRepaid)
        #expect(r.objectID == sam.id)
        #expect(r.zh == "Sam的欠条已经收过 £24.00，撤不了；去钱庄处理。")
    }

    /// 两张都收过：点名第一张，再说另有几张。
    @Test func twoRepaidDebtsAreCounted() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let (_, debts, record) = try aa(w)
        for d in debts.prefix(2) { try IOUEngine.settle(d.id, amount: 5, context: w.ctx, now: MockupFixture.now) }
        let r = try expectRefused(w, record, reason: .debtRepaid)
        #expect(r.zh.contains("（另有 1 张也收过 / 还过钱）"))
        #expect(r.en.contains("(1 more has payments too)"))
    }

    /// 改了欠条金额之后又收了钱：撤「改金额」会把原额写回到比已收的还少 —— 拒绝（还款行挂在欠条上，算动过它）。
    @Test func aRepaymentAfterAnIOUEditBlocksUndoingTheEdit() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let li = MockupFixture.IDs.iouLi
        let edit = try IOUEngine.editIOU(li, amount: 300, context: w.ctx, now: MockupFixture.now)
        let repay = try IOUEngine.settle(li, amount: 250, context: w.ctx, now: MockupFixture.now)
        let r = try expectRefused(w, edit, reason: .changedLater)
        #expect(r.objectID == li)
        #expect(r.laterRecordID == repay.id)
        #expect(r.zh.hasPrefix("这张欠条之后又有还款（「"))
    }

    // MARK: 显示与按下去一致

    /// 一连串改动之后，从新到旧逐条：先看 52 屏那一列 / `canUndo(_:context:)` 怎么说，再按 —— 每一条都对得上。
    @Test func whatTheListShowsIsWhatTheButtonDoes() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let (tx, _) = try receipt(w)
        _ = try ReceiptWriter.editAmount(tx, to: 9, context: w.ctx)
        _ = try ReceiptWriter.editNote(tx, to: "午饭", context: w.ctx)
        let (_, debts, _) = try aa(w)
        try IOUEngine.settle(debts[0].id, amount: 3, context: w.ctx, now: MockupFixture.now)
        let records = HistoryEngine.visible(limit: 0, context: w.ctx)
        var refusedSeen = 0
        for record in records where record.undoneAt == nil {               // 新的在前（`at` 相同的按写入先后倒着）
            let verdicts = HistoryEngine.undoVerdicts([record], context: w.ctx)
            let shown = HistoryModel.row(record, now: MockupFixture.now, lang: "zh-Hans",
                                         undoable: verdicts[record.id]?.isClean ?? false).trailing
            let says = HistoryEngine.canUndo(record, context: w.ctx)
            #expect((shown == .undo) == says)
            let did = (try? HistoryEngine.undo(record, context: w.ctx)) != nil
            if did != says { Issue.record("「\(record.titleZh)」显示 \(says)，按下去 \(did)") }
            if !says { refusedSeen += 1 }
        }
        #expect(refusedSeen >= 1)                                          // 这一串里确实有撤不了的
    }

    /// 夹具里那张 AA（Sam 已经结清）：52 屏那一行不再给「撤销」，按下去也是同一句拒绝。
    @Test func theFixtureAAWithSamSettledShowsNoUndo() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let record = try #require(HistoryEngine.visible(limit: 20, context: w.ctx)
            .first { $0.titleZh == "AA · Nando's £96" || $0.titleZh == "AA · Nando’s £96" })
        #expect(HistoryEngine.canUndo(record))                             // 结构上能撤……
        let r = try expectRefused(w, record, reason: .debtRepaid)          // ……但 Sam 那张已经收过
        #expect(r.objectID == MockupFixture.IDs.iouSam)
        let verdicts = HistoryEngine.undoVerdicts(HistoryEngine.visible(limit: 20, context: w.ctx), context: w.ctx)
        #expect(verdicts[record.id]?.isClean == false)
        let row = HistoryModel.row(record, now: MockupFixture.now, lang: "zh-Hans", undoable: verdicts[record.id]?.isClean)
        #expect(row.trailing == .none)
    }

    /// 撞车的错给手动入口的那一句（14 / 08 / 19 用它，别的错由入口照旧出「卡纸了」）。
    @Test func conflictLineIsOnlyForCollisions() {
        #expect(HistoryEngine.undoConflictLine(HistoryEngine.UndoError.conflict(zh: "中", en: "en"), lang: "zh-Hans") == "中")
        #expect(HistoryEngine.undoConflictLine(HistoryEngine.UndoError.conflict(zh: "中", en: "en"), lang: "en") == "en")
        #expect(HistoryEngine.undoConflictLine(HistoryEngine.UndoError.alreadyUndone) == nil)
        #expect(HistoryEngine.undoConflictLine(ReceiptWriter.WriteError.notFound) == nil)
    }
}

/// `get_history` 的 `undoable` 与 `propose_undo` 的 `conflict`（走注册表的口子）。
@Suite(.v7Serial) @MainActor
struct AIFXCUndoToolTests {

    private func editedTwice(_ w: B4World) throws -> (tx: Transaction, amountEdit: ChangeRecord, noteEdit: ChangeRecord) {
        let tx = try #require(((try? w.context.fetch(FetchDescriptor<Transaction>())) ?? [])
            .first { $0.id == MockupFixture.IDs.yesterdayAmazon })
        let amountEdit = try #require(try ReceiptWriter.editAmount(tx, to: 5.9, context: w.context))
        let noteEdit = try #require(try ReceiptWriter.editNote(tx, to: "午饭", context: w.context))
        return (tx, amountEdit, noteEdit)
    }

    @Test func getHistoryMarksTheBuriedEditNotUndoable() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let (tx, amountEdit, noteEdit) = try editedTwice(w)
        // 按小票看（B4World 的钟没钉，新回执的时刻早于夹具那几天，不在最近 20 条里）。
        let short = AssistantShortID.unique([tx.id], context: w.context)[tx.id] ?? AssistantShortID.short(tx.id)   // 夹具 id 前缀相同，取不撞的那段
        let value = try #require(await w.call(.getHistory, ["receipt": .string(short), "limit": 20]).b4Value)
        let rows = try #require(value["rows"]?.arrayValue)
        func undoable(_ r: ChangeRecord) -> Bool? {
            rows.first { $0["record_id"]?.stringValue == AssistantRecordRef.short(r.id) }?["undoable"]?.boolValue
        }
        #expect(undoable(amountEdit) == false)
        #expect(undoable(noteEdit) == true)
        for record in HistoryEngine.visible(limit: 200, context: w.context) where record.entityIDs.contains(tx.id) {
            #expect(undoable(record) == HistoryEngine.canUndo(record, context: w.context))
        }
    }

    @Test func proposeUndoOfTheBuriedEditIsAConflictAndRegistersNothing() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let (tx, amountEdit, noteEdit) = try editedTwice(w)
        let before = TransactionSnapshot(tx)
        let tool = ProposeUndoTool()
        let result = await tool.call(["target": .string(AssistantRecordRef.short(amountEdit.id))], w.ctx())
        guard case .failed(let error) = result else {
            Issue.record("应当回 conflict，实际摆了卡：\(result)")
            return
        }
        #expect(error.code == .conflict)
        #expect(error.message.hasPrefix("这张小票之后又改过备注"))
        #expect(error.candidates.first?["record_id"]?.stringValue == AssistantRecordRef.short(noteEdit.id))
        #expect(w.services.previews.pendingIDs.isEmpty)
        #expect(TransactionSnapshot(tx) == before)
    }

    // MARK: 整组（助手一次办成记了几条回执：总控 11-11 补）

    private func ledger(_ w: B4World) -> [String] {
        let rows = ((try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []).map { "tx " + String(describing: TransactionSnapshot($0)) }
        let records = ((try? w.context.fetch(FetchDescriptor<ChangeRecord>())) ?? []).map { "rec \($0.id) \(String(describing: $0.undoneAt))" }
        let rules = ((try? w.context.fetch(FetchDescriptor<CategoryRule>())) ?? []).map { "rule \($0.merchantKeyword)|\($0.category)" }
        return (rows + records + rules).sorted()
    }

    /// 一次改两样（两条回执）：整组一张卡（第一条照旧 + 「连同」一行），按「好」后记的先撤，最后整行回到改之前。
    @Test func aGroupOfTwoEditsUndoesNewestFirstAndEndsWhereItStarted() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let (tx, amountEdit, noteEdit) = try editedTwice(w)
        _ = tx
        let ctx = w.ctx()
        let original = try #require(amountEdit.undoPlan.flatMap { plan -> TransactionSnapshot? in
            if case .patchTransaction(let s)? = plan.ops.first { return s } else { return nil } })
        // 单问老的那条：压在下面，撤不了；整组问：撤得干净。
        #expect(throws: AssistantToolError.self) { try AssistantUndoPlan.requireClean(amountEdit, ctx: ctx) }
        try AssistantUndoPlan.requireClean([amountEdit, noteEdit], ctx: ctx)
        let plan = AssistantUndoPlan.make([amountEdit, noteEdit], ctx: ctx)
        #expect(plan.groupIDs == [amountEdit.id, noteEdit.id])
        #expect(plan.recordID == amountEdit.id)
        let also = plan.lines.filter { $0.label == "连同" }
        #expect(also.count == 1)
        #expect(also.first?.value == noteEdit.titleZh)
        #expect(plan.lines.last?.label == AssistantWriteToolsReceiptCopy.thisUndoLabel("zh-Hans"))

        let outcome = try plan.apply(context: w.context, now: w.now, lang: "zh-Hans", utterance: "撤销刚才那次")
        #expect(outcome.status == .applied)
        #expect(amountEdit.undoneAt != nil)
        #expect(noteEdit.undoneAt != nil)
        let back = try #require(((try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []).first { $0.id == original.id })
        #expect(TransactionSnapshot(back) == original)
        #expect(outcome.fields["undone_also"]?.arrayValue?.count == 1)
    }

    /// 草稿卡付款顺手学了规则（付款 + 规则两条）：整组撤，小票和规则都退。
    @Test func aPaidDraftGroupTakesTheLearnedRuleBackToo() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let shop = try #require(ShopsEngine.allShops(context: w.context).first { $0.systemKey == "eat" })
        let rulesBefore = ((try? w.context.fetch(FetchDescriptor<CategoryRule>())) ?? []).map(\.merchantKeyword).sorted()
        let p = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: "FXC Bakery", amount: 4.2, currencyCode: "GBP",
                                                   date: w.now, source: ReceiptSource.keeper),
                                      shop: shop, learn: true, context: w.context, now: w.now)
        try #require(p.recordIDs.count == 2)
        let group = p.recordIDs.compactMap { HistoryEngine.record(id: $0, context: w.context) }
        try AssistantUndoPlan.requireClean(group, ctx: w.ctx())
        let plan = AssistantUndoPlan.make(group, ctx: w.ctx())
        _ = try plan.apply(context: w.context, now: w.now, lang: "zh-Hans", utterance: "撤销")
        #expect(((try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []).contains { $0.id == p.receiptID } == false)
        #expect(((try? w.context.fetch(FetchDescriptor<CategoryRule>())) ?? []).map(\.merchantKeyword).sorted() == rulesBefore)
        #expect(group.allSatisfy { $0.undoneAt != nil })
    }

    /// 组外又有人改了同一张小票：整组都不撤（不撤一半）—— 摆卡前回 `conflict`；摆卡之后才改的，按「好」抛 `.conflict`、库一字不变。
    @Test func aGroupWithACollisionIsRefusedWhole() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let (tx, amountEdit, noteEdit) = try editedTwice(w)
        let ctx = w.ctx()
        let plan = AssistantUndoPlan.make([amountEdit, noteEdit], ctx: ctx)   // 先摆卡
        let moved = try ReceiptWriter.editTime(tx, to: tx.date.addingTimeInterval(-3600), context: w.context)
        try #require(moved != nil)

        do {
            try AssistantUndoPlan.requireClean([amountEdit, noteEdit], ctx: ctx)
            Issue.record("应当回 conflict")
        } catch let error as AssistantToolError {
            #expect(error.code == .conflict)
            #expect(error.message.hasPrefix("这张小票之后又改过时间"))
        }
        let before = ledger(w)
        #expect(throws: (any Error).self) {
            _ = try plan.apply(context: w.context, now: w.now, lang: "zh-Hans", utterance: "撤销")
        }
        #expect(ledger(w) == before)
        #expect(amountEdit.undoneAt == nil)
        #expect(noteEdit.undoneAt == nil)
    }
}
