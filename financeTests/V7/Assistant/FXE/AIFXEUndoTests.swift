//
//  AIFXEUndoTests.swift
//  financeTests · v7 AI 接口批 · 修复 FX-E：撤销的口径统一成一份（FX-C ⑥ 留下的接线）
//
//  每一处入口撤不了时：**库里一个字节没变**（整本账快照：小票整行、回执撤没撤、章收没收、规则）、话说出来了、说的是判定那一句。
//  · `AIFXEStubUndoTests`：聊天回执卡的「撤销」（`AssistantPreviewStore.undoStub`，整组预问 / 只有一条也说）、老路 `KeeperBridge` 的
//    `actions.undo`、回执卡画不画「撤销」（`KeeperStubCopy.undoState`，一组整组问）、`KeeperChatMapper` 记不记 `recordID`。
//  · `AIFXEUndoEntryTests`：`get_receipt.last_change.undoable`、掌柜引擎说「撤销」与 `propose_undo(last)`（最近那条撤不了 ⇒ 说原因，
//    ⛔ 不跳到更早的一条）、14 小票页的钮（`ReceiptWriter.latestRecord`）、08 / 19 撤付款（`ReceiptWriter.undoPayment` 整组预问）。
//  世界借现成的：`AIR1World`（会话流 + 预览存储）、`KeeperWorld`（稿图数据集 + 规则引擎）、`B2World`（读取接口）。⛔ 不连网、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 本文件的小工具。
@MainActor
enum FXEUndoKit {

    /// 整本账的样子：每一行小票的整行快照、每条回执撤没撤、每个章收没收、每条规则。「撤不了 ⇒ 一个字节没变」都比它。
    static func ledger(_ c: ModelContext) -> [String] {
        let txs = ((try? c.fetch(FetchDescriptor<Transaction>())) ?? []).map { "tx " + String(describing: TransactionSnapshot($0)) }
        let records = ((try? c.fetch(FetchDescriptor<ChangeRecord>())) ?? []).map { "rec \($0.id) undone=\(String(describing: $0.undoneAt))" }
        let awards = ((try? c.fetch(FetchDescriptor<Award>())) ?? []).map { "award \($0.id) revoked=\(String(describing: $0.revokedAt))" }
        let rules = ((try? c.fetch(FetchDescriptor<CategoryRule>())) ?? []).map { "rule \($0.merchantKeyword)|\($0.category)" }
        return (txs + records + awards + rules).sorted()
    }

    static func tx(_ id: UUID, _ c: ModelContext) -> Transaction? { ReceiptRules.transaction(id, context: c) }

    /// 新记一张吃饭铺的小票（07 屏付款那条路），再改金额、改备注 —— 「改金额」那条被「改备注」压住（撤不干净），「改备注」撤得干净。
    static func buriedEdit(_ c: ModelContext, merchant: String = "FXE Cafe") throws -> (tx: Transaction, amountEdit: ChangeRecord, noteEdit: ChangeRecord) {
        let shop = try #require(ShopNaming.resolve("吃饭", context: c))
        let p = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: merchant, amount: 6.5, currencyCode: "GBP",
                                                   date: MockupFixture.now, source: ReceiptSource.manual),
                                      shop: shop, learn: false, context: c, now: MockupFixture.now)
        let tx = try #require(Self.tx(p.receiptID, c))
        let amountEdit = try #require(try ReceiptWriter.editAmount(tx, to: 9, context: c))
        let noteEdit = try #require(try ReceiptWriter.editNote(tx, to: "FXE 午饭", context: c))
        return (tx, amountEdit, noteEdit)
    }

    /// 四人 AA（我付的 + 三张欠条，名字不和夹具里的人重），`learn` = 顺手学规则（付款 + 规则两条回执）。
    static func aa(_ c: ModelContext, merchant: String = "FXE 火锅", learn: Bool = false) throws -> ReceiptWriter.Payment {
        let shop = try #require(ShopNaming.resolve("吃饭", context: c))
        let p = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: merchant, amount: 96, currencyCode: "GBP",
                                                   date: MockupFixture.now, stickers: [.aa], source: ReceiptSource.manual,
                                                   aa: AASplitDraft.even(total: 96, people: 4, currency: "GBP",
                                                                         names: ["FXE 阿青", "FXE 阿蓝", "FXE 阿紫"])),
                                      shop: shop, learn: learn, context: c, now: MockupFixture.now)
        try #require(p.debtIDs.count == 3)
        return p
    }

    /// 这一轮里的回执行（`stub`）。
    static func stubs(_ turn: KeeperChatTurn) -> [KeeperStubModel] {
        turn.blocks.compactMap { if case .stub(let m) = $0 { return m } else { return nil } }
    }
}

/// `apply` 永远回同一条回执的假引擎（`KeeperChatMapper.proposal` 记不记 `recordID` 用）。
@MainActor
private final class FXEFixedRecordEngine: KeeperEngineProtocol {
    let record: ChangeRecord
    init(_ record: ChangeRecord) { self.record = record }
    func handle(_ text: String, context: ModelContext) async -> KeeperOutcome { .say("") }
    func apply(_ proposal: KeeperProposal, context: ModelContext) throws -> ChangeRecord { record }
    var isAvailable: Bool { true }
}

// MARK: - 回执卡的「撤销」

@Suite(.v7Serial) @MainActor
struct AIFXEStubUndoTests {

    /// 一次改两样（两条回执，一组）之后组外又改了时间：回执卡「撤销」整组预问被拒 —— 一条都不撤、库一个字节没变，
    /// 那张卡所在的一轮追加一行〔没办成〕「撤销 · 第一条」+ 判定那一句；卡上的「撤销」也不再画。组外没改时整组问是干净的（单问第一条反而被压住）。
    @Test func aGroupWithACollisionUndoesNothingAndSaysWhy() async throws {
        let w = try AIR1World()
        let tx = try w.freshReceipt(merchant: "FXE Two Edits", amount: 6.5)
        let (_, turn, approved) = await w.callAndApprove(ProposeReceiptEditTool(),
                                                         ["id": .string(tx.id.uuidString), "set": ["amount": .number(9), "note": "FXE 两样"]])
        let ids = try #require(approved?.recordIDs)
        try #require(ids.count == 2, "前提：记了两条回执")
        let group = ids.compactMap { HistoryEngine.record(id: $0, context: w.context) }
        // 组外没动：单问第一条被同组第二条压住，整组问干净 —— 卡上画「撤销」看的是整组。
        #expect(HistoryEngine.canUndo(group[0], context: w.context) == false)
        #expect(HistoryEngine.groupRefusal(group, context: w.context) == nil)
        #expect(KeeperStubCopy.undoState(recordID: ids[0], context: w.context, previews: w.previews) == .available)

        let row = try #require(w.transaction(tx.id))
        try #require(try ReceiptWriter.editTime(row, to: row.date.addingTimeInterval(-3600), context: w.context) != nil)
        let expected = try #require(HistoryEngine.groupRefusal(group, context: w.context))
        #expect(expected.zh.hasPrefix("这张小票之后又改过时间"))
        #expect(KeeperStubCopy.undoState(recordID: ids[0], context: w.context, previews: w.previews) == .none)

        w.chat.begin(said: "别的话", at: w.clock.now, scrollsIntoView: false)   // 最后一轮不是那张卡所在的一轮
        let before = FXEUndoKit.ledger(w.context)
        let stubsBefore = FXEUndoKit.stubs(turn).count
        let result = try #require(w.previews.undoStub(ids[0], context: w.context, chat: w.chat))
        #expect(result.undone.isEmpty)
        #expect(result.left == [ids[1], ids[0]])
        #expect(result.reason == expected.text("zh-Hans"))
        #expect(FXEUndoKit.ledger(w.context) == before, "撤不了之后整本账应一个字节不变")
        #expect(group.allSatisfy { $0.undoneAt == nil })
        let stubs = FXEUndoKit.stubs(turn)
        #expect(stubs.count == stubsBefore + 1)
        let said = try #require(stubs.last)
        #expect(said.style == .fail)
        #expect(said.stamp == KeeperChatCopy.stampFailed("zh-Hans"))
        #expect(said.sub == expected.text("zh-Hans"))
        #expect(said.title == AssistantWriteToolsReceiptCopy.undoTitle(group[0].titleZh, "zh-Hans"))
        #expect(said.recordID == nil)                                       // 这一行自己不再画「撤销」
        let last = try #require(w.chat.turns.last)
        #expect(FXEUndoKit.stubs(last).isEmpty)
    }

    /// 只记了一条回执的（没有组）：之后在小票页改了金额 ⇒ 按「撤销」一行不写，话落在那张回执卡所在的一轮（不是最后一轮），说的是判定那一句。
    /// 原来 `canUndo` 只看结构、`try?` 吞掉：用户按了没反应。按的那条本身已经撤过 ⇒ 什么都不做（视图本来就不画钮）。
    @Test func aSingleRecordThatCannotBeUndoneSaysSoInItsOwnTurn() async throws {
        let w = try AIR1World()
        let tx = try w.freshReceipt(merchant: "FXE One Edit", amount: 6.5)
        let (_, turn, approved) = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(tx.id.uuidString), "set": ["note": "FXE 一样"]])
        let recordID = try #require(approved?.recordID)
        try #require(w.previews.undoGroup(containing: recordID) == nil, "前提：只有一条，没有组")
        let record = try #require(HistoryEngine.record(id: recordID, context: w.context))
        let row = try #require(w.transaction(tx.id))
        try #require(try ReceiptWriter.editAmount(row, to: 12, context: w.context) != nil)
        let expected = try #require(HistoryEngine.undoRefusal(record, context: w.context))
        #expect(expected.fields == [.amount])
        #expect(KeeperStubCopy.undoState(recordID: recordID, context: w.context, previews: w.previews) == .none)

        let other = w.chat.begin(said: "别的话", at: w.clock.now, scrollsIntoView: false)
        let before = FXEUndoKit.ledger(w.context)
        let result = try #require(w.previews.undoStub(recordID, context: w.context, chat: w.chat))
        #expect(result.undone.isEmpty)
        #expect(result.left == [recordID])
        #expect(result.reason == expected.text("zh-Hans"))
        #expect(FXEUndoKit.ledger(w.context) == before, "撤不了之后整本账应一个字节不变")
        let said = try #require(FXEUndoKit.stubs(turn).last)
        #expect(said.style == .fail)
        #expect(said.sub == expected.text("zh-Hans"))
        #expect(said.title == AssistantWriteToolsReceiptCopy.undoTitle(record.titleZh, "zh-Hans"))
        #expect(FXEUndoKit.stubs(other).isEmpty)

        // 结构上撤不了的（这里：撤过了）：nil，一句不多说。
        let done = try w.freshReceipt(merchant: "FXE Undone", amount: 3)
        let paid = try #require(HistoryEngine.recent(limit: 200, context: w.context).first { $0.entityIDs.contains(done.id) })
        try HistoryEngine.undo(paid, context: w.context)
        let count = w.chat.turns.flatMap(\.blocks).count
        #expect(w.previews.undoStub(paid.id, context: w.context, chat: w.chat) == nil)
        #expect(w.chat.turns.flatMap(\.blocks).count == count)
    }

    /// 老路（没有会话编排）的回执行「撤销」：同样先问判定，撤不了一行不写、往那张回执卡所在的一轮追加一行判定那一句（原来 `try?` 吞掉）。
    @Test func legacyUndoThatCannotBeDoneSaysWhy() throws {
        let w = try KeeperWorld()
        let (tx, amountEdit, noteEdit) = try FXEUndoKit.buriedEdit(w.context)
        let chat = KeeperChat()
        let actions = KeeperChatActions()
        let bridge = KeeperBridge(engine: w.engine, chat: chat)
        bridge.installLegacyChatActions(router: AppRouter(), context: w.context, actions: actions)
        let turn = chat.begin(said: "改成 9 镑", at: MockupFixture.now, scrollsIntoView: false)
        turn.add(.stub(KeeperStubModel(stamp: KeeperChatCopy.stampEdited("zh-Hans"), title: amountEdit.titleZh, recordID: amountEdit.id)))
        let other = chat.begin(said: "别的话", at: MockupFixture.now, scrollsIntoView: false)
        let lang = AppLanguage.current
        let expected = try #require(HistoryEngine.undoRefusal(amountEdit, context: w.context))
        #expect(expected.laterRecordID == noteEdit.id)

        let before = FXEUndoKit.ledger(w.context)
        actions.undo(amountEdit.id)
        #expect(FXEUndoKit.ledger(w.context) == before, "撤不了之后整本账应一个字节不变")
        #expect(amountEdit.undoneAt == nil)
        let said = try #require(FXEUndoKit.stubs(turn).last)
        #expect(said.style == .fail)
        #expect(said.sub == expected.text(lang))
        #expect(said.title == AssistantWriteToolsReceiptCopy.undoTitle(L(zh: amountEdit.titleZh, en: amountEdit.titleEn, lang), lang))
        #expect(FXEUndoKit.stubs(other).isEmpty)

        // 撤得干净的那条照旧撤掉，不多说一句。
        actions.undo(noteEdit.id)
        #expect(noteEdit.undoneAt != nil)
        #expect(FXEUndoKit.stubs(turn).count == 2)
        #expect(FXEUndoKit.tx(tx.id, w.context) != nil)
        withExtendedLifetime(bridge) {}
    }

    /// 回执卡那一行画不画「撤销」= 判定（不再只看结构）：被压住的那条不画，压住它的那条画，撤过的「已撤销」。
    @Test func theUndoTagFollowsTheJudgment() throws {
        let w = try KeeperWorld()
        let (_, amountEdit, noteEdit) = try FXEUndoKit.buriedEdit(w.context)
        let previews = AssistantPreviewStore()
        #expect(HistoryEngine.canUndo(amountEdit))                          // 结构上能撤（原来据此画「撤销」）……
        #expect(KeeperStubCopy.undoState(recordID: amountEdit.id, context: w.context, previews: previews) == .none)   // ……判定不让
        #expect(KeeperStubCopy.undoState(recordID: noteEdit.id, context: w.context, previews: previews) == .available)
        try HistoryEngine.undo(noteEdit, context: w.context)
        #expect(KeeperStubCopy.undoState(recordID: noteEdit.id, context: w.context, previews: previews) == .undone)
        #expect(KeeperStubCopy.undoState(recordID: amountEdit.id, context: w.context, previews: previews) == .available)
    }

    /// 掌柜引擎那条路办成之后记不记 `recordID`（回执卡画不画「撤销」、进不进 `propose_undo(last)`）：同一个判定。
    @Test func theMapperOnlyKeepsARecordThatCanBeUndone() throws {
        let w = try KeeperWorld()
        let (_, amountEdit, noteEdit) = try FXEUndoKit.buriedEdit(w.context)
        for (record, kept) in [(amountEdit, false), (noteEdit, true)] {
            let services = AssistantServices(help: AssistantHelpIndex(sections: []))
            let turn = KeeperChat().begin(said: "咖啡额度改成 150", at: MockupFixture.now)
            let p = KeeperProposal(id: UUID(), summaryZh: "咖啡铺额度 · £120 → £150", summaryEn: "Coffee limit · £120 → £150",
                                   consequences: [], kind: .setLimit(shop: "Coffee", amount: 150), utterance: "咖啡额度改成 150")
            KeeperChatMapper.proposal(p, to: turn, services: services, context: w.context, engine: FXEFixedRecordEngine(record),
                                      lang: "zh-Hans", now: MockupFixture.now)
            guard case .confirm(let card)? = turn.blocks.first else {
                Issue.record("没有确认小票")
                continue
            }
            let outcome = services.previews.approve(card.previewID)
            #expect(outcome.status == .applied)
            #expect((outcome.recordID == record.id) == kept, "\(record.titleZh)")
            #expect(services.previews.assistantRecordIDs.contains(record.id) == kept)
        }
    }
}

// MARK: - 读取接口、掌柜引擎、14 / 08 / 19

@Suite(.v7Serial) @MainActor
struct AIFXEUndoEntryTests {

    /// `get_receipt` 的 `last_change.undoable` = 判定：夹具那张 AA（Sam 已结清）最近一条回执结构上能撤、判定不让 ⇒ false，
    /// 与 `get_history` / 52 屏同一个函数。
    @Test func lastChangeUndoableIsTheJudgment() async throws {
        let w = try B2World()
        let mine = try #require(w.tx(MockupFixture.IDs.aaMine))
        let record = try #require(HistoryEngine.recent(limit: 200, context: w.context).first { $0.entityIDs.contains(mine.id) })
        #expect(HistoryEngine.canUndo(record))                              // 结构上能撤（原来据此回 true）
        #expect(HistoryEngine.canUndo(record, context: w.context) == false)
        let value = try #require(await w.call(.getReceipt, ["id": .string(mine.id.uuidString)]).b2Value)
        let change = try #require(value["last_change"])
        #expect(change["record_id"]?.stringValue == AssistantRecordRef.short(record.id))
        #expect(change["undoable"]?.boolValue == false)
    }

    /// 最近那件事（AA 付款）撤不了（阿青的欠条收过钱，还款那条回执不在了 —— 不写回执的写入 / 被挤出 200 条）：
    /// 掌柜引擎说「撤销」⇒ 直接说判定那一句、不摆卡；`propose_undo(last)` ⇒ `conflict` 同一句、不登记预览；14 的钮不给按 ——
    /// 三处都 ⛔ 不跳到更早的一条（夹具里更早的回执多的是撤得干净的）。库一个字节没变。
    @Test func aRefusedLatestChangeIsNamedNotSkipped() async throws {
        let w = try KeeperWorld()
        let saved = StreetClock.now
        StreetClock.now = { MockupFixture.date(2026, 11, 25, 10, 0) }      // 新回执排在夹具那几天（最晚 11.24 14:03）之后
        defer { StreetClock.now = saved }
        let p = try FXEUndoKit.aa(w.context)
        let payment = try #require(p.recordIDs.first.flatMap { HistoryEngine.record(id: $0, context: w.context) })
        let qing = try #require(p.debtIDs.compactMap { FXEUndoKit.tx($0, w.context) }.first { $0.merchant == "FXE 阿青" })
        let repay = try IOUEngine.settle(qing.id, amount: 10, context: w.context, now: MockupFixture.date(2026, 11, 25, 10, 0))
        w.context.delete(repay)
        try w.context.save()
        let latest = try #require(HistoryEngine.recent(limit: 200, context: w.context).first(where: HistoryEngine.canUndo))
        try #require(latest.id == payment.id, "前提：最近一条结构上能撤的就是 AA 付款那条")
        let refusal = try #require(HistoryEngine.undoRefusal(payment, context: w.context))
        #expect(refusal.reason == .debtRepaid)
        #expect(refusal.zh == "FXE 阿青的欠条已经收过 £10.00，撤不了；去钱庄处理。")
        let older = HistoryEngine.recent(limit: 200, context: w.context).dropFirst().first { HistoryEngine.canUndo($0, context: w.context) }
        try #require(older != nil, "前提：更早还有撤得干净的回执（跳过去就会撤它）")
        let before = FXEUndoKit.ledger(w.context)

        // 掌柜引擎
        let outcome = await w.say("撤销")
        #expect(outcome.proposal == nil, "最近那条撤不了时不该摆卡（更不该摆更早那条）")
        #expect(outcome.sayText == refusal.text("zh-Hans"))
        // propose_undo(last)
        let services = AssistantServices(help: AssistantHelpIndex(sections: []))
        let ctx = AssistantToolContext(modelContext: w.context, now: MockupFixture.date(2026, 11, 25, 10, 5), lang: "zh-Hans", services: services)
        let result = await ProposeUndoTool().call([:], ctx)
        #expect(result.error?.code == .conflict)
        #expect(result.error?.message == refusal.text("zh-Hans"))
        #expect(services.previews.pendingIDs.isEmpty)
        // 14 小票页的钮：最近一条碰过这张的（AA 付款）撤不了 ⇒ 不给按，⛔ 不换成别的
        #expect(ReceiptWriter.latestRecord(touching: p.receiptID, context: w.context) == nil)
        #expect(FXEUndoKit.ledger(w.context) == before, "说「撤不了」之后整本账应一个字节不变")
    }

    /// 14 的钮：同一刻记的几条（钉着钟时 `at` 相同）取后写的那条（与判定的「之后」同一个次序）；它撤得干净就给按。
    @Test func theReceiptPageButtonTakesTheLastWrittenOfTheSameMoment() throws {
        let w = try KeeperWorld()
        let saved = StreetClock.now
        StreetClock.now = { MockupFixture.date(2026, 11, 25, 10, 0) }
        defer { StreetClock.now = saved }
        let (tx, amountEdit, noteEdit) = try FXEUndoKit.buriedEdit(w.context)
        #expect(amountEdit.at == noteEdit.at)
        #expect(ReceiptWriter.latestRecord(touching: tx.id, context: w.context)?.id == noteEdit.id)
    }

    /// 08 / 19「撤销」这次付款（付款 + 顺手学的规则一组）：付款那条撤不了（Sam 式：欠条收过钱）⇒ 整组一条都不撤（原来先把规则退了、付款留着），
    /// 抛的错给覆盖层说判定那一句；库一个字节没变。
    @Test func undoingAPaymentGroupIsAllOrNothing() throws {
        let w = try KeeperWorld()
        let p = try FXEUndoKit.aa(w.context, merchant: "FXE 学规则火锅", learn: true)
        try #require(p.recordIDs.count == 2, "前提：付款 + 学规则两条回执")
        try #require(ReceiptWriter.lastPayment?.receiptID == p.receiptID)
        let qing = try #require(p.debtIDs.compactMap { FXEUndoKit.tx($0, w.context) }.first { $0.merchant == "FXE 阿青" })
        _ = try IOUEngine.settle(qing.id, amount: 24, context: w.context, now: MockupFixture.now)
        let group = p.recordIDs.compactMap { HistoryEngine.record(id: $0, context: w.context) }
        let expected = try #require(HistoryEngine.groupRefusal(group, context: w.context))
        #expect(expected.reason == .debtRepaid)
        #expect(HistoryEngine.undoVerdict(group[1], context: w.context).isClean)   // 单看规则那条撤得掉 —— 原来就是先撤了它

        let before = FXEUndoKit.ledger(w.context)
        do {
            try ReceiptWriter.undoPayment(receiptID: p.receiptID, context: w.context)
            Issue.record("撤成了：应当整组拒绝")
        } catch {
            #expect(HistoryEngine.undoConflictLine(error, lang: "zh-Hans") == expected.text("zh-Hans"))
        }
        #expect(FXEUndoKit.ledger(w.context) == before, "撤不了之后整本账应一个字节不变")
        #expect(group.allSatisfy { $0.undoneAt == nil })
        ReceiptWriter.lastPayment = nil
    }
}
