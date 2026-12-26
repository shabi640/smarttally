//
//  AIX1ChatAndKeeperDeleteTests.swift
//  financeTests · v7 AI 接口批 · 补漏单元 X1：聊天里的删除确认小票（`propose_receipt_edit` + `delete`）与掌柜老路的删除
//
//  两条路都要和手动 47 屏同一个结果：一笔还款都没有的欠条一起删、还过钱的留着、一条回执、撤销全回来；
//  确认面上点名（同 47 那两行）；预览 / 算了 / 没按之前库逐字节不变；摆着的时候欠条变了 ⇒ `failed`、不硬删。
//  世界：聊天用 C1 的 `AIC1World`（自己一套服务、可推的钟），掌柜老路用 E7 的 `KeeperWorld`（只跑规则层）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIX1ChatAndKeeperDeleteTests {

    private let tool = ProposeReceiptEditTool()

    /// 夹具 11.22 那张 AA（Nando's 我的那份 £24）：阿明、小周没还过，Sam 还清了。
    private var aaMine: UUID { MockupFixture.IDs.aaMine }

    private func ids(_ context: ModelContext) -> Set<UUID> {
        Set(((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).map(\.id))
    }

    // MARK: 聊天里的删除卡

    @Test func chatDeleteCardNamesTheDebtsAndDeletesThemOnOK() async throws {
        let w = try AIC1World()
        // 小周先还了一部分 ⇒ 只有阿明那张一起删，小周、Sam 留着。
        try IOUEngine.settle(MockupFixture.IDs.iouZhou, amount: 10, context: w.context, now: w.clock.now)
        let cascade = IOUEngine.deleteCascade(of: aaMine, context: w.context)
        #expect(cascade.removedIDs == [MockupFixture.IDs.iouMing])
        let before = w.ledgerDigest()

        // dry_run：照实回带走几张、留下几张，不写。
        let dry = try #require(await tool.call(["id": .string(aaMine.uuidString), "delete": true, "dry_run": true], w.ctx()).value)
        #expect(dry["debts_deleted"] == 1)
        #expect(dry["debts_kept"] == 2)
        #expect(dry["warn"] == nil)
        #expect(w.ledgerDigest() == before)

        let (task, turn) = await w.start(tool, ["id": .string(aaMine.uuidString), "delete": true], said: "把那顿 AA 删了")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.tone == .destructive)
        #expect(card.warn == nil)                                   // 原来那句「欠条留在钱庄」不在了
        let debtLines = card.lines.filter { $0.label == "欠条" || $0.label == "还过的" }
        #expect(debtLines.map(\.value) == ["一起删 1 张 · 阿明 £24.00", "小周、Sam 已经还过，留着"])
        #expect(debtLines.map(\.label) == cascade.lines(lang: "zh-Hans").map(\.k))
        #expect(w.ledgerDigest() == before)                         // 没按之前一个字节没写

        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .applied)
        let json = try #require(await task.value.value)
        #expect(json["deleted"]?.boolValue == true)
        #expect(json["debts_deleted"] == 1)
        #expect(json["debts_kept"] == 2)
        #expect(w.transaction(aaMine) == nil)
        #expect(w.transaction(MockupFixture.IDs.iouMing) == nil)
        #expect(w.transaction(MockupFixture.IDs.iouZhou) != nil)
        #expect(w.transaction(MockupFixture.IDs.iouSam) != nil)
        #expect(card.outcome?.sub?.contains("欠条删 1 张") == true)
        // 一条回执（掌柜做的），撤销全部回来。
        let recordID = try #require(outcome.recordID)
        let record = try #require(HistoryEngine.record(id: recordID, context: w.context))
        #expect(record.changeActor == .keeper)
        #expect(Set(record.entityIDs) == [aaMine, MockupFixture.IDs.iouMing])
        try HistoryEngine.undo(record, context: w.context)
        #expect(w.transaction(aaMine) != nil)
        #expect(w.transaction(MockupFixture.IDs.iouMing)?.splitSourceID == aaMine)
    }

    @Test func chatDeleteDeclinedWritesNothing() async throws {
        let w = try AIC1World()
        let before = w.ledgerDigest()
        let (task, turn) = await w.start(tool, ["id": .string(aaMine.uuidString), "delete": true], said: "删了吧")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.lines.contains { $0.label == "欠条" && $0.value == "一起删 2 张 · 阿明 £24.00、小周 £24.00" })
        #expect(card.lines.contains { $0.label == "还过的" && $0.value == "Sam 已经还过，留着" })
        w.previews.decline(card.previewID)
        #expect((await task.value.value)?["status"]?.stringValue == "declined")
        #expect(w.ledgerDigest() == before)
    }

    @Test func chatDeleteFailsIfADebtWasRepaidWhileTheCardWasUp() async throws {
        let w = try AIC1World()
        let (task, turn) = await w.start(tool, ["id": .string(aaMine.uuidString), "delete": true], said: "删了吧")
        let card = try #require(AIC1World.confirmCard(turn))
        // 卡摆着的时候，阿明还了 £5（卡上写的是「阿明那张一起删」）。
        try IOUEngine.settle(MockupFixture.IDs.iouMing, amount: 5, context: w.context, now: w.clock.now)
        let between = w.ledgerDigest()
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .failed)
        #expect(outcome.error == AssistantPreviewCopy.changedAfterPreview("zh-Hans"))
        #expect(w.ledgerDigest() == between)
        #expect(w.transaction(aaMine) != nil)
        _ = await task.value
    }

    @Test func chatDeleteOfAPlainReceiptHasNoDebtLinesOrFields() async throws {
        let w = try AIC1World()
        let tx = try w.plainReceipt()
        let dry = try #require(await tool.call(["id": .string(tx.id.uuidString), "delete": true, "dry_run": true], w.ctx()).value)
        #expect(dry["debts_deleted"] == nil)
        #expect(dry["debts_kept"] == nil)
        let (task, turn) = await w.start(tool, ["id": .string(tx.id.uuidString), "delete": true], said: "删了")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(!card.lines.contains { $0.label == "欠条" || $0.label == "还过的" })
        w.previews.approve(card.previewID)
        let json = try #require(await task.value.value)
        #expect(json["debts_deleted"] == nil)
        #expect(card.outcome?.sub?.contains("欠条") == false)
    }

    // MARK: 掌柜老路

    /// 「刚才那笔」= 账本里最后写进去的那一笔（1.0 `EntryRef` 回执与账本对不上就拒）：夹具 11.22 那张 AA 之后还记过别的，
    /// 测试里把它的记账时刻挪到最后（只动 `createdAt`，日期、金额、欠条都不动），好让老路指得到它。
    private func makeNewest(_ id: UUID, _ context: ModelContext) throws {
        let all = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        let row = try #require(all.first { $0.id == id })
        let latest = all.map(\.createdAt).max() ?? MockupFixture.now
        row.createdAt = latest.addingTimeInterval(60)
        try context.save()
    }

    @Test func keeperOldPathDeletesTheSameRowsAsTheManualSheet() async throws {
        // 掌柜老路：「删掉刚才那笔」→ 确认小票 → engine.apply。
        let k = try KeeperWorld()
        try IOUEngine.settle(MockupFixture.IDs.iouZhou, amount: 10, context: k.context, now: MockupFixture.now)
        try makeNewest(aaMine, k.context)
        k.engine.lastReceiptID = aaMine
        let out = await k.say("删掉刚才那笔")
        guard let p = out.proposal else { Issue.record("不是确认小票：\(out.shape)"); return }
        #expect(p.kind == .delete(receiptID: aaMine))
        #expect(p.consequences.contains("欠条 · 一起删 1 张 · 阿明 £24.00"))
        #expect(p.consequences.contains("还过的 · 小周、Sam 已经还过，留着"))
        #expect(p.consequences.last == "后悔了 · 20 条回执里能撤销 · 原样回来")
        let rowsBefore = ids(k.context)
        let record = try k.engine.apply(p, context: k.context)
        let keeperDeleted = rowsBefore.subtracting(ids(k.context))
        #expect(keeperDeleted == [aaMine, MockupFixture.IDs.iouMing])
        #expect(record.detailZh == "掌柜 ·「删掉刚才那笔」 · 连同 1 张欠条")
        #expect(Set(record.entityIDs) == [aaMine, MockupFixture.IDs.iouMing])
        #expect(k.transaction(MockupFixture.IDs.iouZhou) != nil)    // 收了一部分的留着（1.0 那份名单会把它删掉）

        // 手动 47（`ReceiptWriter.delete`）在同一个起点上删同一张：删掉的行一模一样（还款行 id 两边随机，所以比「删了哪几行」）。
        let m = try KeeperWorld()
        try IOUEngine.settle(MockupFixture.IDs.iouZhou, amount: 10, context: m.context, now: MockupFixture.now)
        try makeNewest(aaMine, m.context)
        let manualBefore = ids(m.context)
        let manualRecord = try ReceiptWriter.delete(try #require(m.transaction(aaMine)), context: m.context)
        #expect(manualBefore.subtracting(ids(m.context)) == keeperDeleted)
        #expect(Set(manualRecord.entityIDs) == Set(record.entityIDs))

        // 撤销：全部回来。
        try HistoryEngine.undo(record, context: k.context)
        #expect(ids(k.context) == rowsBefore)
    }

    @Test func keeperOldPathOnAPlainReceiptIsUnchanged() async throws {
        let k = try KeeperWorld()
        try MockupFixture.seedAfterKeeperEntry(context: k.context, lang: "zh-Hans")
        k.engine.lastReceiptID = MockupFixture.IDs.afterStarbucks
        let out = await k.say("删掉刚才那笔")
        guard let p = out.proposal else { Issue.record("不是确认小票：\(out.shape)"); return }
        #expect(!p.consequences.contains { $0.hasPrefix("欠条") || $0.hasPrefix("还过的") })
        let record = try k.engine.apply(p, context: k.context)
        #expect(record.detailZh == "掌柜 ·「删掉刚才那笔」")
        #expect(record.entityIDs == [MockupFixture.IDs.afterStarbucks])
    }
}
