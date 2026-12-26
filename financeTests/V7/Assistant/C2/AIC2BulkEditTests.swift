//
//  AIC2BulkEditTests.swift
//  financeTests · v7 AI 接口批 · 单元 C2：propose_bulk_edit（规格 §5.4、§6.4；契约 §2.4 / §2.12；稿图 77）
//
//  例子（「把这个月所有 X 都改成日用」）→ 确认小票（张数、3 行样例、会变成、店本月、规则、橙线）→ 好 → 一条回执、一次撤销全回来；
//  没有筛选又没有 all: true 一律拒绝；没按 / 算了 / 每种拒绝之后整本账逐字节不变；预览之后命中的那批变了 → failed、不硬写；
//  删 AA 小票连带没还过钱的欠条（X1 的判据）；结清只盖标记、卡上印；贴 / 撕「税」；dry_run 不摆不写；返回字符上限。
//  商户名都是测试里新记的（「C2 …」开头），免得撞夹具里的行。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIC2BulkEditTests {

    private let tool = ProposeBulkEditTool()

    private func four(_ w: AIC1World, merchant: String = "C2 Bulk Mart") throws -> [Transaction] {
        try (0..<4).map { (i: Int) -> Transaction in try w.receipt(merchant, shop: "Coffee", amount: 5 + Double(i), daysAgo: i) }
    }

    // MARK: 例子

    @Test func moveShopShowsCountSamplesAndWritesOneRecordOnOK() async throws {
        let w = try AIC1World()
        let rows = try four(w)
        let before = w.fullDigest()
        let records = w.recordCount
        let input: AssistantJSON = ["merchant": "C2 Bulk Mart", "period": "this_period", "action": "move_shop", "to_shop": "日用"]
        let (task, turn) = await w.start(tool, input, said: "把这个月所有 C2 Bulk Mart 都改成日用")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.title == "批量换店 · 4 张 C2 Bulk Mart → 日用")
        #expect(card.said == "你说：「把这个月所有 C2 Bulk Mart 都改成日用」")
        #expect(card.rows.count == 3)
        #expect(card.rows.first?.s == "咖啡 → 日用")
        #expect(card.lines.first?.label == "命中")
        #expect(card.lines.first?.value.hasPrefix("4 张 · ") == true)
        #expect(card.lines.contains { $0.label == "会变成" && $0.value == "咖啡 4 张 → 日用" })
        #expect(card.lines.contains { $0.label == "规则" && $0.value == "不记，要记说「以后 C2 Bulk Mart 都记日用」" })
        #expect(card.warn == "只印 3 行样例，其余 1 张同样处理。一次撤销能全部搬回去。")
        #expect(card.okTitle == "好 · 搬 4 张")
        #expect(card.tone == .normal)
        #expect(w.fullDigest() == before)                                   // 没按之前一个字节都没写

        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .applied)
        let json = try #require(await task.value.value)
        #expect(json["status"]?.stringValue == "applied")
        #expect(json["count"]?.intValue == 4)
        #expect(json["record_id"]?.stringValue?.hasPrefix("r_") == true)
        #expect(json.renderedCount <= AssistantToolName.proposeBulkEdit.maxResultChars)
        for tx in rows { #expect(w.transaction(tx.id)?.category == "Grocery") }
        #expect(w.recordCount == records + 1)                               // 整批一条回执
        let record = try #require(outcome.recordID.flatMap { HistoryEngine.record(id: $0, context: w.context) })
        #expect(record.changeKind == .editShop)
        #expect(record.changeActor == .keeper)
        #expect(Set(record.entityIDs) == Set(rows.map(\.id)))
        #expect(record.detailZh == "掌柜 ·「把这个月所有 C2 Bulk Mart 都改成日用」")
        #expect(card.state == .applied)
        // 一次撤销全部搬回去。
        try HistoryEngine.undo(record, context: w.context)
        for tx in rows { #expect(w.transaction(tx.id)?.category == "Coffee") }
    }

    @Test func declineLeavesTheWholeLedgerByteForByte() async throws {
        let w = try AIC1World()
        _ = try four(w)
        let before = w.fullDigest()
        let (task, turn) = await w.start(tool, ["merchant": "C2 Bulk Mart", "action": "delete"])
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.tone == .destructive)
        #expect(card.okTitle == "好 · 删掉 4 张")
        #expect(card.okIcon == "x")
        w.previews.decline(card.previewID)
        let json = try #require(await task.value.value)
        #expect(json["status"]?.stringValue == "declined")
        #expect(w.fullDigest() == before)
        #expect(card.state == .declined)
    }

    // MARK: 没有筛选

    @Test func noFilterWithoutAllIsAlwaysRefused() async throws {
        let w = try AIC1World()
        let before = w.fullDigest()
        for action in AssistantBulkAction.allCases {
            var input: AssistantJSON = ["action": .string(action.rawValue)]
            if action == .moveShop { input = ["action": "move_shop", "to_shop": "Grocery"] }
            if action == .addTag || action == .removeTag { input = ["action": .string(action.rawValue), "tag": "tax"] }
            let result = await w.call(tool, input)
            #expect(result.error?.code == .invalid, "\(action.rawValue)")
            #expect(w.previews.pendingIDs.isEmpty)
        }
        // `all: false` 也一样；空串条件不算条件。
        #expect(await w.call(tool, ["action": "delete", "all": false]).error?.code == .invalid)
        #expect(await w.call(tool, ["action": "delete", "merchant": "  "]).error?.code == .invalid)
        #expect(w.fullDigest() == before)
    }

    @Test func allTrueStillGoesThroughTheSlipAndDryRunWritesNothing() async throws {
        let w = try AIC1World()
        let before = w.fullDigest()
        let result = await w.call(tool, ["action": "delete", "all": true, "dry_run": true])
        let json = try #require(result.value)
        #expect(json["dry_run"]?.boolValue == true)
        let shopRows = ((try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []).filter { ReceiptRules.isShopReceipt($0) }.count
        #expect(json["count"]?.intValue == shopRows)                       // 只删店里的小票
        let samples = json["samples"]?.arrayValue ?? []
        #expect((1...3).contains(samples.count))
        #expect(json["preview_id"] == nil)
        #expect(json.renderedCount <= AssistantToolName.proposeBulkEdit.maxResultChars)
        #expect(w.previews.pendingIDs.isEmpty)
        #expect(w.fullDigest() == before)
    }

    // MARK: 预览之后变了

    @Test func editedAfterPreviewFailsAndWritesNothing() async throws {
        let w = try AIC1World()
        let rows = try four(w)
        let (task, turn) = await w.start(tool, ["merchant": "C2 Bulk Mart", "action": "add_tag", "tag": "tax"])
        let card = try #require(AIC1World.confirmCard(turn))
        rows[2].amount = 99                                                  // 别处改了其中一张
        try w.context.save()
        let after = w.fullDigest()
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .failed)
        _ = await task.value
        #expect(w.fullDigest() == after)
        #expect(card.state == .failed)
        #expect(card.outcome?.sub == KeeperChatCopy.changedAfterPreview("zh-Hans"))
    }

    @Test func aNewMatchingReceiptAfterPreviewFails() async throws {
        let w = try AIC1World()
        _ = try four(w)
        let (task, turn) = await w.start(tool, ["merchant": "C2 Bulk Mart", "action": "move_shop", "to_shop": "Grocery"])
        let card = try #require(AIC1World.confirmCard(turn))
        _ = try w.receipt("C2 Bulk Mart", amount: 3)
        let after = w.fullDigest()
        #expect(w.previews.approve(card.previewID).status == .failed)
        _ = await task.value
        #expect(w.fullDigest() == after)
    }

    // MARK: 删除连带欠条（X1 的判据）

    @Test func deletingAnAAReceiptTakesItsUnpaidIOUsInTheSameRecord() async throws {
        let w = try AIC1World()
        let (mine, debts) = try IOUEngine.createAA(from: AASplitInput(total: 90, currencyCode: "GBP", people: 3, names: ["C2 阿甲", "C2 阿乙"],
                                                                      shopName: "Food", merchant: "C2 AA Place", date: w.clock.now),
                                                   context: w.context, now: w.clock.now)
        let plain = try w.receipt("C2 AA Place", shop: "Food", amount: 4)
        let records = w.recordCount
        let (task, turn) = await w.start(tool, ["merchant": "C2 AA Place", "action": "delete"])
        let card = try #require(AIC1World.confirmCard(turn))
        let expected = IOUEngine.deleteCascade(of: mine.id, context: w.context)
        #expect(expected.removed.count == 2)
        for line in expected.lines(lang: "zh-Hans") { #expect(card.lines.contains { $0.label == line.k && $0.value == line.v }) }
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .applied)
        let json = try #require(await task.value.value)
        #expect(json["count"]?.intValue == 2)
        #expect(json["debts_deleted"]?.intValue == 2)
        for id in [mine.id, plain.id] + debts.map(\.id) { #expect(w.transaction(id) == nil) }
        #expect(w.recordCount == records + 1)
        let record = try #require(outcome.recordID.flatMap { HistoryEngine.record(id: $0, context: w.context) })
        #expect(record.changeKind == .deleteReceipt)
        #expect(record.detailZh?.hasSuffix(" · 连同 2 张欠条") == true)
        try HistoryEngine.undo(record, context: w.context)
        for id in [mine.id, plain.id] + debts.map(\.id) { #expect(w.transaction(id) != nil) }
    }

    @Test func bankRowsAreNotDeletedInBulk() async throws {
        let w = try AIC1World()
        _ = try IOUEngine.addIOU(.owedToMe, who: "C2 Lender", amount: 20, context: w.context, now: w.clock.now)
        let before = w.fullDigest()
        let result = await w.call(tool, ["merchant": "C2 Lender", "action": "delete"])
        #expect(result.error?.code == .invalid)                              // 对上 1 张欠条，但批量不删钱庄的行
        #expect(w.fullDigest() == before)
    }

    // MARK: 结清 · 贴纸

    @Test func settleOnlyStampsTheMarkAndSaysSo() async throws {
        let w = try AIC1World()
        _ = try IOUEngine.addIOU(.owedToMe, who: "C2 Settle Pal", amount: 30, context: w.context, now: w.clock.now)
        _ = try IOUEngine.addIOU(.iOwe, who: "C2 Settle Pal", amount: 12, context: w.context, now: w.clock.now)
        let rowsBefore = w.transactionCount
        let (task, turn) = await w.start(tool, ["merchant": "C2 Settle Pal", "action": "settle"])
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.title == "批量结清 · 2 张欠条")
        #expect(card.warn == AssistantWriteToolsChatCopy.bulkSettleWarn("zh-Hans"))
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .applied)
        let json = try #require(await task.value.value)
        #expect(json["warn"]?.stringValue == AssistantWriteToolsChatCopy.bulkSettleWarn("zh-Hans"))
        #expect(w.transactionCount == rowsBefore)                            // 不记还款
        let ious = ((try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []).filter { $0.merchant == "C2 Settle Pal" }
        #expect(ious.count == 2 && ious.allSatisfy { $0.settledAt != nil })
        let record = try #require(outcome.recordID.flatMap { HistoryEngine.record(id: $0, context: w.context) })
        #expect(record.changeKind == .settleIOU)
        try HistoryEngine.undo(record, context: w.context)
        #expect(ious.allSatisfy { $0.settledAt == nil })
    }

    @Test func addAndRemoveTaxStickerInOneRecordEach() async throws {
        let w = try AIC1World()
        let rows = try four(w, merchant: "C2 Tax Desk")
        let (task, turn) = await w.start(tool, ["merchant": "C2 Tax Desk", "action": "add_tag", "tag": "tax"])
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.title == "批量贴「税」 · 4 张 C2 Tax Desk")
        #expect(card.okTitle == "好 · 贴 4 张")
        #expect(w.previews.approve(card.previewID).status == .applied)
        _ = await task.value
        #expect(rows.allSatisfy { $0.isTax })
        let (task2, turn2) = await w.start(tool, ["merchant": "C2 Tax Desk", "action": "remove_tag", "tag": "tax"])
        let card2 = try #require(AIC1World.confirmCard(turn2))
        let outcome2 = w.previews.approve(card2.previewID)
        #expect(outcome2.status == .applied)
        _ = await task2.value
        #expect(rows.allSatisfy { !$0.isTax })
        #expect(outcome2.recordID.flatMap { HistoryEngine.record(id: $0, context: w.context) }?.changeKind == .removeSticker)
    }

    // MARK: 出错时回

    @Test func everyRefusalWritesNothing() async throws {
        let w = try AIC1World()
        _ = try four(w)
        let before = w.fullDigest()
        let cases: [(AssistantJSON, AssistantToolErrorCode)] = [
            (["merchant": "C2 Bulk Mart"], .invalid),                                            // 没给 action
            (["merchant": "C2 Bulk Mart", "action": "set_kind"], .invalid),                      // 1.0 的「改档位」不开放
            (["merchant": "C2 Bulk Mart", "action": "move_shop"], .invalid),                     // 没给 to_shop
            (["merchant": "C2 Bulk Mart", "action": "move_shop", "to_shop": "No Such Shop"], .notFound),
            (["merchant": "C2 Bulk Mart", "action": "move_shop", "to_shop": "Coffee"], .invalid), // 都已经在咖啡铺
            (["merchant": "C2 Bulk Mart", "action": "add_tag", "tag": "warranty"], .invalid),    // 只开 tax / aa / claim / online（RULINGS H3-90）；保修、退款不开
            (["merchant": "C2 Bulk Mart", "action": "remove_tag", "tag": "tax"], .invalid),      // 一张都没贴
            (["merchant": "C2 Nobody", "action": "delete"], .notFound),                          // 命中 0 张
            (["merchant": "C2 Bulk Mart", "action": "delete", "period": "today", "from": "2026-11-01"], .invalid),
            (["handle": "h_zz", "action": "delete"], .expired),
            ("not an object", .invalid),
        ]
        for (input, code) in cases {
            let result = await w.call(tool, input)
            #expect(result.error?.code == code, "\(input.rendered())")
        }
        #expect(w.previews.pendingIDs.isEmpty)
        #expect(w.fullDigest() == before)
    }

    @Test func theFiveAreRegistered() {
        let implemented = AssistantToolRegistry.standard().implemented
        #expect(implemented.isSuperset(of: [.proposeBulkEdit, .proposeBudget, .proposeRule, .proposeSetting, .proposeDayClose]))
    }

    @Test func englishSlipUsesTheEnglishWords() async throws {
        let w = try AIC1World(lang: "en")
        _ = try four(w)
        let (task, turn) = await w.start(tool, ["merchant": "C2 Bulk Mart", "action": "move_shop", "to_shop": "Grocery"])
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.title == "Move 4 C2 Bulk Mart receipts → Grocery")
        #expect(card.lines.first?.label == "Matches")
        #expect(card.okTitle == "OK · move 4")
        #expect(card.warn == "Only 3 samples shown; the other 1 get the same. One undo moves them all back.")
        w.previews.decline(card.previewID)
        _ = await task.value
    }
}
