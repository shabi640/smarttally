//
//  AIC1ProposeUndoTests.swift
//  financeTests · v7 AI 接口批 · 单元 C1：propose_undo（规格 §5.5；稿图 91）
//
//  例子（改了金额 → 「撤销」）→ 确认小票（撤销 · 那条回执的标题、会回到、这次撤销）→ 好 → 金额回去、`undone` + 新回执 id；
//  没按 / 算了 库逐字节没变；`last` 的两条路（这段对话里助手做成的 / 整本最新一条可撤的）；`target` / `receipt` 两种指法；
//  `not_found` / `not_undoable` / `already_undone` 的落点；预览之后小票又被改过 → `failed`、不撤。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIC1ProposeUndoTests {

    private let undo = ProposeUndoTool()
    private let edit = ProposeReceiptEditTool(matcher: { _, _ in .success([]) })

    /// 经预览把一张小票的金额改掉（助手做成的那一条），回小票和原来的金额。
    private func editedByAssistant(_ w: AIC1World, fresh: Bool = false) async throws -> (tx: Transaction, old: Double, new: Double) {
        let tx = try (fresh ? w.freshReceipt() : w.plainReceipt())
        let old = abs(tx.amount)
        let new = old + 2
        let (task, turn) = await w.start(edit, ["id": .string(tx.id.uuidString), "set": ["amount": .number(new)]],
                                         said: "刚才那笔改成 \(new)")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(w.previews.approve(card.previewID).status == .applied)
        _ = await task.value
        return (tx, old, new)
    }

    @Test func undoTheAssistantsLastEdit() async throws {
        let w = try AIC1World()
        let (tx, old, new) = try await editedByAssistant(w)
        let editRecord = try #require(w.previews.assistantRecordIDs.last)
        let before = w.ledgerDigest()
        let (task, turn) = await w.start(undo, [:], said: "撤销")
        let card = try #require(AIC1World.confirmCard(turn))
        let record = try #require(HistoryEngine.record(id: editRecord, context: w.context))
        #expect(card.title == "撤销 · \(record.titleZh)")
        #expect(card.said == "\(STDates.hm(record.at)) 那条回执 · 掌柜做的")
        #expect(card.okTitle == KeeperChatCopy.okUndo("zh-Hans"))
        #expect(card.okIcon == "undo")
        let goesBack = try #require(card.lines.first)
        #expect(goesBack.label == "会回到")
        #expect(goesBack.value == STMoney.exact(old, tx.currencyCode))
        #expect(goesBack.emphasis == STMoney.exact(old, tx.currencyCode))
        #expect(card.lines.last?.label == "这次撤销")
        #expect(w.ledgerDigest() == before)                           // 撤销也是写入：没按之前一个字节没动

        w.previews.approve(card.previewID)
        let json = try #require(await task.value.value)
        #expect(json["status"]?.stringValue == "applied")
        #expect(json["undone"]?["record_id"]?.stringValue == AssistantRecordRef.short(editRecord))
        #expect(json["record_id"]?.stringValue?.hasPrefix("r_") == true)
        #expect(json.renderedCount <= AssistantToolName.proposeUndo.maxResultChars)
        #expect(abs(w.transaction(tx.id)?.amount ?? 0) == old)
        #expect(old != new)
        #expect(record.undoneAt != nil)
        // 回执的 `at` 走全局真时间、夹具回执是稿图时间，按先后取不到：按「撤销了 …」记的对象（第一个 = 被撤的那条）找。
        let undoRecord = try #require(HistoryEngine.recent(limit: 0, context: w.context).first {
            $0.changeKind == .undo && $0.entityIDs.first == editRecord
        })
        #expect(undoRecord.changeActor == .keeper)
        // 「撤销了 …」那条本身撤不了：回执卡不画「撤销」，也不进「助手做成的」。
        #expect(card.outcome?.recordID == nil)
        #expect(w.previews.assistantRecordIDs.contains(undoRecord.id) == false)
    }

    @Test func declineUndoesNothing() async throws {
        let w = try AIC1World()
        _ = try await editedByAssistant(w)
        let before = w.ledgerDigest()
        let (task, turn) = await w.start(undo, ["target": "last"], said: "撤销")
        let card = try #require(AIC1World.confirmCard(turn))
        w.previews.decline(card.previewID)
        #expect((await task.value.value)?["status"]?.stringValue == "declined")
        #expect(w.ledgerDigest() == before)
    }

    @Test func receiptChangedAfterThePreviewIsNotUndone() async throws {
        let w = try AIC1World()
        let (tx, _, _) = try await editedByAssistant(w)
        let editRecord = try #require(w.previews.assistantRecordIDs.last)
        let (task, turn) = await w.start(undo, [:], said: "撤销")
        let card = try #require(AIC1World.confirmCard(turn))
        try ReceiptWriter.editNote(tx, to: "C1 改过了", context: w.context)       // 摆着的时候小票又被改了
        let between = w.ledgerDigest()
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .failed)
        #expect(card.outcome?.sub == KeeperChatCopy.changedAfterPreview("zh-Hans"))
        #expect(HistoryEngine.record(id: editRecord, context: w.context)?.undoneAt == nil)
        #expect(w.ledgerDigest() == between)
        _ = await task.value
    }

    @Test func alreadyUndoneBetweenPreviewAndOKFails() async throws {
        let w = try AIC1World()
        _ = try await editedByAssistant(w)
        let editRecord = try #require(w.previews.assistantRecordIDs.last)
        let (task, turn) = await w.start(undo, [:], said: "撤销")
        let card = try #require(AIC1World.confirmCard(turn))
        let record = try #require(HistoryEngine.record(id: editRecord, context: w.context))
        try HistoryEngine.undo(record, context: w.context)                       // 52 屏上先手撤了
        let between = w.ledgerDigest()
        #expect(w.previews.approve(card.previewID).status == .failed)
        #expect(w.ledgerDigest() == between)
        _ = await task.value
    }

    @Test func lastFallsBackToTheNewestUndoableRecord() async throws {
        let w = try AIC1World()
        let newest = try #require(HistoryEngine.recent(limit: 200, context: w.context).first(where: HistoryEngine.canUndo))
        let (task, turn) = await w.start(undo, [:], said: "撤销")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.title == "撤销 · \(newest.titleZh)")
        w.previews.decline(card.previewID)
        _ = await task.value
    }

    @Test func targetByRecordIDAndByReceipt() async throws {
        let w = try AIC1World()
        let (tx, _, _) = try await editedByAssistant(w, fresh: true)
        let editRecord = try #require(w.previews.assistantRecordIDs.last)
        // target = r_xxxxxxxx
        let (t1, turn1) = await w.start(undo, ["target": .string(AssistantRecordRef.short(editRecord))], said: "撤销那条")
        let c1 = try #require(AIC1World.confirmCard(turn1))
        let editTitle = try #require(HistoryEngine.record(id: editRecord, context: w.context)).titleZh
        #expect(c1.title.hasSuffix(editTitle))
        w.previews.decline(c1.previewID)
        _ = await t1.value
        // receipt = 小票短 id：最近一条动过它、还能撤的
        let (t2, turn2) = await w.start(undo, ["receipt": .string(AssistantShortID.short(tx.id))], said: "把那张的改动撤了")
        let c2 = try #require(AIC1World.confirmCard(turn2))
        #expect(c2.title == c1.title)
        w.previews.decline(c2.previewID)
        _ = await t2.value
    }

    @Test func refusalsShowNothingAndWriteNothing() async throws {
        let w = try AIC1World()
        let (tx, _, _) = try await editedByAssistant(w)
        let editRecord = try #require(w.previews.assistantRecordIDs.last)
        let record = try #require(HistoryEngine.record(id: editRecord, context: w.context))
        let undoRecord = try HistoryEngine.undo(record, context: w.context)
        let before = w.ledgerDigest()
        let cases: [(AssistantJSON, String)] = [
            (["target": "r_00000000"], "not_found"),
            (["target": "nonsense"], "not_found"),
            (["target": .string(AssistantRecordRef.short(editRecord))], "already_undone"),
            (["target": .string(AssistantRecordRef.short(undoRecord.id))], "not_undoable"),
            (["target": .string(AssistantRecordRef.short(editRecord)), "receipt": .string(AssistantShortID.short(tx.id))], "invalid"),
            (["receipt": "ffffffff"], "not_found"),
            (["target": 3], "invalid"),
            ("undo", "invalid"),
        ]
        for (input, code) in cases {
            let turn = w.chat.begin(said: "x", at: w.clock.now, scrollsIntoView: false)
            let result = await undo.call(input, w.ctx("x", turn: turn))
            #expect(result.error?.code.rawValue == code, "\(input.rendered())")
            #expect(turn.blocks.isEmpty, "\(input.rendered())")
            #expect((result.error?.json.renderedCount ?? 0) <= 1_000)
        }
        #expect(w.previews.pendingIDs.isEmpty)
        #expect(w.ledgerDigest() == before)
    }

    @Test func undoingADeleteBringsTheReceiptBack() async throws {
        let w = try AIC1World()
        let tx = try w.freshReceipt()
        let id = tx.id
        let (task, turn) = await w.start(edit, ["id": .string(AssistantShortID.short(id)), "delete": true], said: "删了")
        w.previews.approve(try #require(AIC1World.confirmCard(turn)).previewID)
        _ = await task.value
        #expect(w.transaction(id) == nil)
        let (t2, turn2) = await w.start(undo, ["receipt": .string(AssistantShortID.short(id))], said: "把删掉的那笔找回来")
        let card = try #require(AIC1World.confirmCard(turn2))
        #expect(card.lines.first?.value.contains("放回来") == true)
        w.previews.approve(card.previewID)
        #expect((await t2.value.value)?["status"]?.stringValue == "applied")
        #expect(w.transaction(id) != nil)
    }
}
