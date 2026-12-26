//
//  AIC1ProposeReceiptEditTests.swift
//  financeTests · v7 AI 接口批 · 单元 C1：propose_receipt_edit（规格 §5.4；契约 §2.12）
//
//  例子（「刚才那笔改成 5.2」）→ 确认小票（改金额 · X、后果行、荧光黄那一段）→ 好 → `applied` + changed；
//  没按 / 算了 库逐字节没变；预览之后小票被别处改了 → `failed`、不硬写；删除类的页眉 / 钮；三种指认办法；每一种出错的落点；
//  `dry_run`；保修默认 1 年；AA 改金额的提示；回执记成掌柜做的；写入走带校验的函数（⛔ 不走 keeperApply）。
//  `match` 的查询（B2）合流前是占位：这里用自己的最小替身（按商户名子串）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIC1ProposeReceiptEditTests {

    /// B2 的筛选与查询没合流之前的替身：只认 `merchant`（忽略大小写的子串），按日期新的在前。
    private static let merchantMatcher: AssistantReceiptMatcher = { match, ctx in
        guard let needle = match["merchant"]?.stringValue?.lowercased() else {
            return .failure(AssistantToolError(.invalid, "only merchant"))
        }
        let rows = ((try? ctx.modelContext.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? [])
            .filter { $0.merchant.lowercased().contains(needle) }
        return .success(rows)
    }

    private let tool = ProposeReceiptEditTool(matcher: AIC1ProposeReceiptEditTests.merchantMatcher)

    /// 指一张小票用完整 UUID：稿图夹具的 id 是按规律造的（`f1c70000-…`），前 8 位在夹具里会撞（实测一个前缀对上 20 张），
    /// 短 id 指夹具小票会回 `ambiguous`（这本身是对的）。测试里新记的小票是随机 id，短 id 照样用（撤销那几条）。
    private func short(_ tx: Transaction) -> AssistantJSON { .string(tx.id.uuidString) }

    // MARK: 例子

    @Test func amountEditShowsTheSlipAndWritesOnlyOnOK() async throws {
        let w = try AIC1World()
        let tx = try w.plainReceipt()
        let old = abs(tx.amount)
        let new = old + 1.25
        let before = w.ledgerDigest()
        let (task, turn) = await w.start(tool, ["id": short(tx), "set": ["amount": .number(new)]], said: "刚才那笔改成 \(new)")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.title == "改金额 · \(tx.merchant)")
        #expect(card.said == "你说：「刚才那笔改成 \(new)」")
        #expect(card.number == "P-81")
        #expect(card.tone == .normal)
        #expect(card.okTitle == KeeperChatCopy.ok("zh-Hans"))
        let first = try #require(card.lines.first)
        #expect(first.label == "金额")
        #expect(first.value == "\(STMoney.exact(old, tx.currencyCode)) → \(STMoney.exact(new, tx.currencyCode))")
        #expect(first.emphasis == STMoney.exact(new, tx.currencyCode))
        #expect(card.lines.contains { $0.label == AssistantWriteToolsReceiptCopy.shopMonthLabel(tx.category, "zh-Hans") })
        #expect(card.lines.last?.label == "章" && card.lines.last?.value == "不动")
        #expect(w.ledgerDigest() == before)                         // 没按之前一个字节都没写

        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .applied)
        let json = try #require(await task.value.value)
        #expect(json["status"]?.stringValue == "applied")
        #expect(json["changed"]?["amount"] == [.number(old), .number(new)])
        #expect(json["record_id"]?.stringValue?.hasPrefix("r_") == true)
        #expect(json.renderedCount <= AssistantToolName.proposeReceiptEdit.maxResultChars)
        #expect(abs(w.transaction(tx.id)?.amount ?? 0) == new)
        // 回执：ReceiptWriter.editAmount 记的那条，操作者改成掌柜、小字是你那句话。
        let recordID = try #require(outcome.recordID)
        let record = try #require(HistoryEngine.record(id: recordID, context: w.context))
        #expect(record.changeKind == .editAmount)
        #expect(record.changeActor == .keeper)
        #expect(record.detailZh == "掌柜 ·「刚才那笔改成 \(new)」")
        #expect(card.state == .applied)
        #expect(card.outcome?.stamp == KeeperChatCopy.stampEdited("zh-Hans"))
        #expect(card.outcome?.title == record.titleZh)
        #expect(card.outcome?.sub?.contains("掌柜做的") == true)
    }

    @Test func declineLeavesTheLedgerByteForByte() async throws {
        let w = try AIC1World()
        let tx = try w.plainReceipt()
        let before = w.ledgerDigest()
        let (task, turn) = await w.start(tool, ["id": short(tx), "set": ["note": "和同事"]], said: "备注写和同事")
        let card = try #require(AIC1World.confirmCard(turn))
        w.previews.decline(card.previewID)
        #expect((await task.value.value)?["status"]?.stringValue == "declined")
        #expect(w.ledgerDigest() == before)
    }

    @Test func changedAfterThePreviewFailsAndKeepsTheOtherChange() async throws {
        let w = try AIC1World()
        let tx = try w.plainReceipt()
        let (task, turn) = await w.start(tool, ["id": short(tx), "set": ["amount": 99.99]], said: "改成 99.99")
        let card = try #require(AIC1World.confirmCard(turn))
        // 摆着的时候，用户在手动的改金额弹层（60）上改成了 12.34。
        try ReceiptWriter.editAmount(tx, to: 12.34, context: w.context)
        let between = w.ledgerDigest()
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .failed)
        #expect(outcome.error == AssistantPreviewCopy.changedAfterPreview("zh-Hans"))
        #expect(card.state == .failed)
        #expect(card.outcome?.sub == KeeperChatCopy.changedAfterPreview("zh-Hans"))
        #expect(abs(w.transaction(tx.id)?.amount ?? 0) == 12.34)    // 不硬写
        #expect(w.ledgerDigest() == between)
        #expect((await task.value.value)?["status"]?.stringValue == "failed")
    }

    @Test func receiptDeletedAfterThePreviewFails() async throws {
        let w = try AIC1World()
        let tx = try w.plainReceipt()
        let (task, turn) = await w.start(tool, ["id": short(tx), "set": ["amount": 1.5]], said: "改成 1.5")
        let card = try #require(AIC1World.confirmCard(turn))
        try ReceiptWriter.delete(tx, context: w.context)
        let between = w.ledgerDigest()
        #expect(w.previews.approve(card.previewID).status == .failed)
        #expect(w.ledgerDigest() == between)
        _ = await task.value
    }

    // MARK: 删

    @Test func deleteIsOrangeAndPrintsTheReceipt() async throws {
        let w = try AIC1World()
        let tx = try w.plainReceipt()
        let id = tx.id
        let before = w.ledgerDigest()
        let (task, turn) = await w.start(tool, ["id": short(tx), "delete": true, "set": ["amount": 1]], said: "把它删了")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.title == "删掉这张小票")
        #expect(card.tone == .destructive)
        #expect(card.okTitle == KeeperChatCopy.okDelete("zh-Hans"))
        #expect(card.okIcon == "x")
        #expect(card.rows.count == 1)
        #expect(card.rows.first?.n == tx.merchant)
        #expect(card.lines.contains { $0.label == "账本" })
        #expect(card.lines.contains { $0.label == "章" })
        #expect(w.ledgerDigest() == before)
        w.previews.approve(card.previewID)
        let json = try #require(await task.value.value)
        #expect(json["deleted"]?.boolValue == true)
        #expect(json["changed"] == nil)
        #expect(w.transaction(id) == nil)
        #expect(card.outcome?.stamp == KeeperChatCopy.stampDeleted("zh-Hans"))
    }

    /// X1 改写：原来断言「删 AA 只删你这一份，3 张欠条留在钱庄」那句橙线（`aaDeleteWarn(3)`）；用户 2026-10-01 裁定
    /// 「支出没了欠账不能留」⇒ 三张都没还过 ⇒ 一起删：不再有那句橙线，返回里照实给带走 3 张、留下 0 张。改金额那句提示不变。
    @Test func deletingAnAAShareTakesItsUnpaidIOUsToo() async throws {
        let w = try AIC1World()
        let shop = try #require(ShopNaming.resolve("Food", context: w.context))
        let payment = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: "Nando's", amount: 96, currencyCode: "GBP", date: w.clock.now,
                                                         stickers: [.aa], source: ReceiptSource.manual,
                                                         aa: AASplitDraft.even(total: 96, people: 4, currency: "GBP")),
                                            shop: shop, learn: false, context: w.context, now: w.clock.now)
        let mine = try #require(w.transaction(payment.receiptID))
        let result = await tool.call(["id": short(mine), "delete": true, "dry_run": true], w.ctx())
        let json = try #require(result.value)
        #expect(json["warn"] == nil)
        #expect(json["debts_deleted"] == 3)
        #expect(json["debts_kept"] == 0)
        let edit = await tool.call(["id": short(mine), "set": ["amount": 100], "dry_run": true], w.ctx())
        #expect(edit.value?["warn"]?.stringValue == AssistantWriteToolsReceiptCopy.aaAmountWarn("zh-Hans"))
    }

    // MARK: 指认

    @Test func refLastPointsAtTheReceiptWrittenMostRecently() async throws {
        let w = try AIC1World()
        KeeperEngine.install()
        let shop = try #require(ShopNaming.resolve("Coffee", context: w.context))
        let payment = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: "Starbucks", amount: 4.5, currencyCode: "GBP",
                                                         date: w.clock.now, source: ReceiptSource.manual),
                                            shop: shop, learn: false, context: w.context, now: w.clock.now)
        let result = await tool.call(["ref": "last", "set": ["amount": 5.2], "dry_run": true], w.ctx())
        let json = try #require(result.value)
        #expect(json["changed"]?["amount"] == [4.5, 5.2])
        #expect(KeeperEngine.lastWrittenReceiptID == payment.receiptID)
    }

    @Test func matchMustHitExactlyOne() async throws {
        let w = try AIC1World()
        let none = await tool.call(["match": ["merchant": "zzz-no-such-merchant"], "set": ["amount": 1]], w.ctx())
        #expect(none.error?.code == .notFound)
        let shop = try #require(ShopNaming.resolve("Coffee", context: w.context))
        for amount in [3.1, 3.2, 3.3, 3.4] {
            try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: "C1 Twin Cafe", amount: amount, currencyCode: "GBP",
                                               date: w.clock.now, source: ReceiptSource.manual),
                                  shop: shop, learn: false, context: w.context, now: w.clock.now)
        }
        let before = w.ledgerDigest()
        let many = await tool.call(["match": ["merchant": "c1 twin"], "set": ["amount": 1]], w.ctx())
        let error = try #require(many.error)
        #expect(error.code == .ambiguous)
        #expect(error.candidates.count == 3)                       // 最多 3 个候选
        #expect(error.json.renderedCount <= 600)
        #expect(w.ledgerDigest() == before)
        try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: "C1 Only Cafe", amount: 7, currencyCode: "GBP",
                                           date: w.clock.now, source: ReceiptSource.manual),
                              shop: shop, learn: false, context: w.context, now: w.clock.now)
        let one = await tool.call(["match": ["merchant": "c1 only"], "set": ["amount": 8], "dry_run": true], w.ctx())
        #expect(one.value?["changed"]?["amount"] == [7, 8])
    }

    @Test func standardMatcherRefusesAnEmptyFilter() async throws {
        let w = try AIC1World()
        let real = ProposeReceiptEditTool()
        let result = await real.call(["match": [:], "set": ["amount": 1]], w.ctx())
        #expect(result.error?.code == .invalid)
    }

    // MARK: 出错的落点

    @Test func refusalsShowNothingAndWriteNothing() async throws {
        let w = try AIC1World()
        let tx = try w.plainReceipt()
        let id = short(tx)
        let cases: [(AssistantJSON, String)] = [
            (["set": ["amount": 5]], "invalid"),                                                  // 三样都没给
            (["id": id, "ref": "last", "set": ["amount": 5]], "invalid"),                         // 给了两样
            (["id": 12345, "set": ["amount": 5]], "invalid"),
            (["id": "ffffffff", "set": ["amount": 5]], "not_found"),
            (["id": "abc", "set": ["amount": 5]], "not_found"),
            (["ref": "yesterday", "set": ["amount": 5]], "invalid"),
            (["ref": "on_screen", "set": ["amount": 5]], "not_found"),                            // 没停在小票页上
            (["id": id], "invalid"),                                                              // 什么都没改
            (["id": id, "set": ["amount": .number(abs(tx.amount))]], "invalid"),                  // 值没变
            (["id": id, "set": ["amount": 0]], "invalid"),
            (["id": id, "set": ["amount": -3]], "invalid"),
            (["id": id, "set": ["date": "2026-11-25"]], "invalid"),                               // 未来
            (["id": id, "set": ["time": "7pm"]], "invalid"),
            (["id": id, "set": ["currency": "EUR"]], "unsupported"),
            (["id": id, "set": ["shop": "No Such Shop C1"]], "not_found"),
            (["id": id, "set": "amount 5"], "invalid"),
            (["id": id, "add_tags": ["tax"], "remove_tags": ["tax"]], "invalid"),
            (["id": id, "add_tags": ["glitter"]], "invalid"),
            (["id": id, "tax_note": "工作用"], "invalid"),                                         // 没贴税
            (["id": id, "warranty_until": "2020-01-01"], "invalid"),                               // 早于购买日
            (["id": id, "warranty_until": "2027-01-01", "warranty_years": 2], "invalid"),
            (["id": id, "warranty_years": 0], "invalid"),
            (["id": id, "delete": "yes"], "invalid"),
        ]
        let before = w.ledgerDigest()
        for (input, code) in cases {
            let turn = w.chat.begin(said: "x", at: w.clock.now, scrollsIntoView: false)
            let result = await tool.call(input, w.ctx("x", turn: turn))
            let error = result.error
            #expect(error?.code.rawValue == code, "\(input.rendered())")
            #expect(turn.blocks.isEmpty, "\(input.rendered())")
        }
        #expect(w.previews.pendingIDs.isEmpty)
        #expect(w.services.eval.previews.isEmpty)
        #expect(w.ledgerDigest() == before)
    }

    @Test func aSettledClaimKeepsItsSticker() async throws {
        let w = try AIC1World()
        let tx = try w.plainReceipt()
        try StickerEngine.set(.claim, on: tx, context: w.context)
        tx.settledAt = w.clock.now
        try w.context.save()
        let before = w.ledgerDigest()
        let result = await tool.call(["id": short(tx), "remove_tags": ["claim"]], w.ctx())
        // FX-B 改写（R1-2：钱庄的行一律不在这个接口里改删）：贴了报销的那张已经是钱庄里的报销单（entryKind = reimbursable），
        // 原来断言 `invalid` + `claimSettled`，现在断言 `unsupported` + 指去 `propose_iou` 的那一句；「撕不掉、账一个字节没动」不变。
        #expect(result.error?.code == .unsupported)
        #expect(result.error?.message == AssistantWriteToolsReceiptCopy.bankRowUnsupported(.claim, "zh-Hans"))
        #expect(w.ledgerDigest() == before)
    }

    // MARK: dry_run

    @Test func dryRunReturnsEffectsAndWritesNothing() async throws {
        let w = try AIC1World()
        let tx = try w.plainReceipt()
        let before = w.ledgerDigest()
        let turn = w.chat.begin(said: "删了会怎样", at: w.clock.now, scrollsIntoView: false)
        let result = await tool.call(["id": short(tx), "delete": true, "dry_run": true], w.ctx("删了会怎样", turn: turn))
        let json = try #require(result.value)
        #expect(json["dry_run"]?.boolValue == true)
        #expect(json["deleted"]?.boolValue == true)
        let effects = json["effects"]?.arrayValue ?? []
        #expect(effects.isEmpty == false)
        #expect(effects.count <= 4)
        #expect(json["preview_id"] == nil)
        #expect(turn.blocks.isEmpty)
        #expect(w.previews.pendingIDs.isEmpty)
        #expect(w.ledgerDigest() == before)
        #expect(json.renderedCount <= AssistantToolName.proposeReceiptEdit.maxResultChars)
    }

    // MARK: 贴纸 / 保修 / 换店 / 几样一起

    @Test func warrantyDefaultsToOneYear() async throws {
        let w = try AIC1World()
        let tx = try w.plainReceipt()
        let (task, turn) = await w.start(tool, ["id": short(tx), "add_tags": ["warranty"]], said: "这个贴保修")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.title == "保修 · \(tx.merchant)")
        w.previews.approve(card.previewID)
        let json = try #require(await task.value.value)
        let expected = StickerEngine.until(boughtOn: tx.date, years: 1)
        #expect(json["changed"]?["warranty_until"]?.arrayValue?.last?.stringValue == StreetClock.dayKey(expected))
        #expect(w.transaction(tx.id)?.warrantyUntil.map(StreetClock.dayKey) == StreetClock.dayKey(expected))
        #expect(StickerEngine.warranty(forReceipt: tx.id, context: w.context) != nil)
        let stubRecordID = try #require(card.outcome?.recordID)
        let record = try #require(HistoryEngine.record(id: stubRecordID, context: w.context))
        #expect(record.changeActor == .keeper)
    }

    @Test func onlineStickerClearsTheLocationLikeTheManualSheet() async throws {
        let w = try AIC1World()
        let tx = try w.plainReceipt()
        tx.isOnline = false
        tx.latitude = 51.5
        tx.longitude = -0.12
        try w.context.save()
        let (task, turn) = await w.start(tool, ["id": short(tx), "add_tags": ["online"]], said: "这是网上买的")
        let card = try #require(AIC1World.confirmCard(turn))
        w.previews.approve(card.previewID)
        _ = await task.value
        let after = try #require(w.transaction(tx.id))
        #expect(after.isOnline)
        #expect(after.latitude == nil)                               // StickerEngine.set 清坐标（keeperApply 修之前不清，规格 §10-3）
    }

    @Test func severalChangesAreSeveralRecords() async throws {
        let w = try AIC1World()
        let tx = try w.plainReceipt()
        tx.note = nil
        try w.context.save()
        let old = tx.amount
        let (task, turn) = await w.start(tool, ["id": short(tx), "set": ["amount": 2.5, "note": "C1 note"]], said: "改成 2.5 写个备注")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.title == "改小票 · \(tx.merchant)")
        w.previews.approve(card.previewID)
        let json = try #require(await task.value.value)
        #expect(json["status"]?.stringValue == "applied")
        #expect(json["record_ids"]?.arrayValue?.count == 2)
        #expect(json["changed"]?["note"] == [.null, "C1 note"])
        let after = try #require(w.transaction(tx.id))
        #expect(after.amount == 2.5 && after.note == "C1 note")
        #expect(old != 2.5)
    }

    @Test func aStepThatFailsMidwayUndoesTheStepsBeforeIt() async throws {
        let w = try AIC1World()
        let tx = try w.plainReceipt()
        let old = tx.amount
        try StickerEngine.set(.warranty, on: tx, warrantyUntil: StickerEngine.until(boughtOn: tx.date, years: 1), context: w.context)
        let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: w.context))
        let newUntil = StickerEngine.until(boughtOn: tx.date, years: 2)
        let (task, turn) = await w.start(tool, ["id": short(tx), "set": ["amount": .number(old + 3)],
                                                "warranty_until": .string(StreetClock.dayKey(newUntil))], said: "改金额顺便保两年")
        let card = try #require(AIC1World.confirmCard(turn))
        // 摆着的时候保修件被改成「买的日子」在新到期日之后（小票本身没动 → 比对过得去，第二步 updateWarranty 会拒）。
        item.boughtOn = StickerEngine.until(boughtOn: tx.date, years: 3)
        try w.context.save()
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .failed)
        #expect(w.transaction(tx.id)?.amount == old)                // 第一步（改金额）撤回去了
        let amountRecords = HistoryEngine.recent(limit: 200, context: w.context).filter {
            $0.changeKind == .editAmount && $0.entityIDs.contains(tx.id)
        }
        #expect(amountRecords.allSatisfy { $0.undoneAt != nil })
        #expect(json(await task.value)["status"]?.stringValue == "failed")
    }

    private func json(_ result: AssistantToolResult) -> AssistantJSON { result.value ?? .null }

    @Test func moveShopWithRememberSavesARule() async throws {
        let w = try AIC1World()
        let tx = try w.plainReceipt()
        let target = tx.category == "Grocery" ? "Fun" : "Grocery"
        let (task, turn) = await w.start(tool, ["id": short(tx), "set": ["shop": .string(target)], "remember_shop": true], said: "换到日用")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.title == "换店 · \(tx.merchant)")
        #expect(card.lines.contains { $0.label == "规则" && $0.value.contains("记一条") })
        w.previews.approve(card.previewID)
        let json = try #require(await task.value.value)
        #expect(json["status"]?.stringValue == "applied")
        #expect(w.transaction(tx.id)?.category == target)
        #expect(TransactionManager(context: w.context).matchingRule(for: tx.merchant)?.category == target)
    }
}
