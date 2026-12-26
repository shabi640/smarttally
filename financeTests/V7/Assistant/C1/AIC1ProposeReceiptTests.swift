//
//  AIC1ProposeReceiptTests.swift
//  financeTests · v7 AI 接口批 · 单元 C1：propose_receipt（规格 §5.4；契约 §2.12）
//
//  例子（「星巴克 4.5」）→ 草稿卡 → 付款 → `applied` + 存下去的那一行；没按之前 / 按了算了库逐字节没变；
//  「改一下」去进店页改了再付 → `edited_applied` + 最终值、只写一张；每一种出错 + 落点上一行都没写、什么都没摆；
//  `dry_run` 不摆不写；同一句不摆两张；缺店 → 候选店、按「付款」不算数；AA；字符上限。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIC1ProposeReceiptTests {

    private let tool = ProposeReceiptTool()

    // MARK: 例子

    @Test func starbucksExampleWritesNothingUntilPayThenReturnsTheSavedRow() async throws {
        let w = try AIC1World()
        let before = w.ledgerDigest()
        let txCount = w.transactionCount
        let (task, turn) = await w.start(tool, ["amount": 4.5, "merchant": "Starbucks", "shop": "Coffee"], said: "星巴克 4.5")
        let card = try #require(AIC1World.draftCard(turn))
        #expect(card.previewID == "p_81")
        #expect(card.draft.amount == 4.5)
        #expect(card.draft.merchant == "Starbucks")
        #expect(card.draft.source == ReceiptSource.keeper)
        #expect(card.learnRule == true)
        #expect(card.candidateShopIDs.isEmpty)
        #expect(card.state == .pending)
        // 没按之前：库逐字节没变。
        #expect(w.ledgerDigest() == before)

        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .applied)
        let result = await task.value
        let json = try #require(result.value)
        #expect(json["preview_id"]?.stringValue == "p_81")
        #expect(json["status"]?.stringValue == "applied")
        let receipt = try #require(json["receipt"])
        #expect(receipt["amount"]?.doubleValue == 4.5)
        #expect(receipt["merchant"]?.stringValue == "Starbucks")
        #expect(receipt["cur"]?.stringValue == "GBP")
        #expect(receipt["date"]?.stringValue == "2026-11-24")
        let recordID = json["record_id"]?.stringValue ?? ""
        #expect(recordID.hasPrefix("r_") && recordID.count == 10)
        #expect(json["learned_rule"]?["merchant"]?.stringValue == "Starbucks")
        #expect(json.renderedCount <= AssistantToolName.proposeReceipt.maxResultChars)
        #expect(w.transactionCount == txCount + 1)
        // 卡收成回执那一行。
        #expect(card.state == .applied)
        #expect(card.outcome?.stamp == KeeperChatCopy.stampLogged("zh-Hans"))
        #expect(card.outcome?.title.contains("Starbucks £4.50 → ") == true)
        #expect(card.outcome?.recordID != nil)
        // 写下去的那张是掌柜带来的。
        let paidRecord = try #require(outcome.recordID)
        let written = try #require(w.transaction(paidRecord.flatMapRecord(w)))
        #expect(written.source == ReceiptSource.keeper)
    }

    @Test func declineLeavesTheLedgerByteForByte() async throws {
        let w = try AIC1World()
        let before = w.ledgerDigest()
        let (task, turn) = await w.start(tool, ["amount": 32, "merchant": "Starbucks"], said: "星巴克 32")
        let card = try #require(AIC1World.draftCard(turn))
        w.previews.decline(card.previewID)
        let json = try #require(await task.value.value)
        #expect(json.rendered() == #"{"preview_id":"p_81","status":"declined"}"#)
        #expect(w.ledgerDigest() == before)
        #expect(card.state == .declined)
        // 算了之后再按「付款」也不写。
        #expect(w.previews.approve(card.previewID).status == .declined)
        #expect(w.ledgerDigest() == before)
    }

    @Test func noShopGivesCandidatesAndPayDoesNotCountUntilOneIsPicked() async throws {
        let w = try AIC1World()
        let before = w.ledgerDigest()
        let (task, turn) = await w.start(tool, ["amount": 18, "merchant": "Flower stall C1"], said: "给妈妈买花 18")
        let card = try #require(AIC1World.draftCard(turn))
        #expect(card.draft.shopID == nil)
        #expect(card.candidateShopIDs.count == 3)
        #expect(card.learnRule == nil)
        // 缺店时按「付款」不算数，卡还摆着。
        let early = w.previews.approve(card.previewID)
        #expect(early.status == .awaitingUser)
        #expect(card.state == .pending)
        #expect(w.ledgerDigest() == before)
        // 选了一家候选店再付。
        card.draft.shopID = card.candidateShopIDs[0]
        #expect(w.previews.approve(card.previewID).status == .applied)
        let json = try #require(await task.value.value)
        #expect(json["status"]?.stringValue == "applied")
        let shop = try #require(ShopsEngine.shop(id: card.candidateShopIDs[0], context: w.context))
        #expect(json["receipt"]?["shop"]?.stringValue == ShopNaming.displayName(shop, lang: "zh-Hans"))
    }

    @Test func editOnTheShopPageReturnsTheFinalValueAndWritesOnce() async throws {
        let w = try AIC1World()
        let txCount = w.transactionCount
        let (task, turn) = await w.start(tool, ["amount": 4.5, "merchant": "Starbucks", "shop": "Coffee"], said: "星巴克 4.5")
        let card = try #require(AIC1World.draftCard(turn))
        let route = try #require(w.previews.editRoute(card.previewID))
        guard case .shopPay(let shopID, let opened?) = route else { Issue.record("改一下应该去进店页"); return }
        #expect(shopID == card.draft.shopID)
        #expect(opened == card.draft)
        // 进店页上把金额改成 5.20 再付（页自己写库，同 `ShopPayModel.pay`）。
        var edited = opened
        edited.amount = 5.2
        let openedShopID = try #require(shopID)
        let shop = try #require(ShopsEngine.shop(id: openedShopID, context: w.context))
        let payment = try ReceiptWriter.pay(edited, shop: shop, learn: false, context: w.context, now: w.clock.now)
        let reported = w.previews.pagePaid(openedWith: opened, payment: payment, now: w.clock.now)
        #expect(reported?.status == .editedApplied)
        let json = try #require(await task.value.value)
        #expect(json["status"]?.stringValue == "edited_applied")
        #expect(json["receipt"]?["amount"]?.doubleValue == 5.2)          // 最终值，不是提议的 4.5
        #expect(w.transactionCount == txCount + 1)                        // 只写了一张
        #expect(card.state == .applied)
        // 不是从卡进来的付款：什么都不报。
        #expect(w.previews.pagePaid(openedWith: opened, payment: payment, now: w.clock.now) == nil)
        #expect(w.previews.pagePaid(openedWith: nil, payment: payment, now: w.clock.now) == nil)
    }

    @Test func aaSplitWritesMyShareAndTheIOUs() async throws {
        let w = try AIC1World()
        let (task, turn) = await w.start(tool, ["amount": 96, "merchant": "Nando's", "shop": "Food", "aa": ["people": 4]],
                                         said: "Nando's 96 四个人 AA")
        let card = try #require(AIC1World.draftCard(turn))
        #expect(card.draft.aa?.people == 4)
        #expect(card.draft.aa?.mine == 24)
        #expect(card.learnRule == nil)
        w.previews.approve(card.previewID)
        let json = try #require(await task.value.value)
        #expect(json["status"]?.stringValue == "applied")
        #expect(json["debts"]?.intValue == 3)
        #expect(json["receipt"]?["amount"]?.doubleValue == 24)
    }

    @Test func bankEntriesNeedNoShop() async throws {
        let w = try AIC1World()
        let (task, turn) = await w.start(tool, ["amount": 200, "merchant": "小李", "entry": "lent"], said: "借给小李 200")
        let card = try #require(AIC1World.draftCard(turn))
        #expect(card.draft.entry == .lent)
        #expect(card.candidateShopIDs.isEmpty)
        w.previews.approve(card.previewID)
        let json = try #require(await task.value.value)
        #expect(json["status"]?.stringValue == "applied")
    }

    // MARK: dry_run

    @Test func dryRunShowsNothingAndWritesNothing() async throws {
        let w = try AIC1World()
        let before = w.ledgerDigest()
        let turn = w.chat.begin(said: "要是记一笔星巴克 4.5 会怎样", at: w.clock.now, scrollsIntoView: false)
        let result = await tool.call(["amount": 4.5, "merchant": "Starbucks", "shop": "Coffee", "dry_run": true], w.ctx("", turn: turn))
        let json = try #require(result.value)
        #expect(json["dry_run"]?.boolValue == true)
        #expect(json["preview_id"] == nil)
        #expect((json["effects"]?.arrayValue?.count ?? 0) >= 1)
        #expect((json["effects"]?.arrayValue?.count ?? 9) <= 4)
        #expect(turn.blocks.isEmpty)
        #expect(w.previews.pendingIDs.isEmpty)
        #expect(w.services.eval.previews.isEmpty)
        #expect(w.ledgerDigest() == before)
        #expect(json.renderedCount <= AssistantToolName.proposeReceipt.maxResultChars)
    }

    // MARK: 不许做的 / 出错

    /// 每一种拒绝：回对的码，什么都没摆、没登记，库一行没动（「对抗验伪要盯落点」）。
    @Test(arguments: [
        (#"{"amount": 0, "merchant": "Starbucks"}"#, "invalid"),
        (#"{"amount": -4.5}"#, "invalid"),
        (#"{"merchant": "Starbucks"}"#, "invalid"),
        (#"{"amount": "4.5"}"#, "invalid"),
        (#"{"amount": 4.5, "date": "2026-11-25"}"#, "invalid"),
        (#"{"amount": 4.5, "date": "2026-02-30"}"#, "invalid"),
        (#"{"amount": 4.5, "date": "24/11/2026"}"#, "invalid"),
        (#"{"amount": 4.5, "time": "25:00"}"#, "invalid"),
        (#"{"amount": 4.5, "currency": "XYZ"}"#, "invalid"),
        (#"{"amount": 4.5, "entry": "gift"}"#, "invalid"),
        (#"{"amount": 4.5, "entry": "top_up"}"#, "unsupported"),
        (#"{"amount": 96, "aa": {"people": 1}}"#, "invalid"),
        (#"{"amount": 96, "aa": {"people": 51}}"#, "invalid"),
        (#"{"amount": 96, "aa": {"people": 4, "mine": 200}}"#, "invalid"),
        (#"{"amount": 24, "aa": {"amount_is": "mine"}}"#, "invalid"),     // N5：别人付的能办了（原来是 paid_by 阿明 → unsupported）
        (#"{"amount": 96, "entry": "lent", "aa": {"people": 4}}"#, "invalid"),
        (#"{"amount": 4.5, "entry": "lent", "tags": ["tax"]}"#, "invalid"),
        (#"{"amount": 4.5, "tags": ["claim"], "entry": "refund"}"#, "invalid"),
        (#"{"amount": 4.5, "tags": ["sparkly"]}"#, "invalid"),
        (#"{"amount": 4.5, "warranty_years": 11}"#, "invalid"),
        (#"{"amount": 4.5, "income_source": "salary"}"#, "invalid"),
        (#"{"amount": 4.5, "merchant": "0123456789012345678901234567890123456789X"}"#, "invalid"),
        (#"{"amount": 4.5, "shop": "No Such Shop C1"}"#, "not_found"),
        (#"{"amount": 4.5, "dry_run": "yes"}"#, "invalid"),
    ])
    func refusalsShowNothingAndWriteNothing(_ text: String, _ code: String) async throws {
        let w = try AIC1World()
        let before = w.ledgerDigest()
        let turn = w.chat.begin(said: "x", at: w.clock.now, scrollsIntoView: false)
        let input = try AssistantJSON.parse(text)
        let result = await tool.call(input, w.ctx("x", turn: turn))
        let error = try #require(result.error, "应该拒绝：\(text)")
        #expect(error.code.rawValue == code, "\(text)")
        #expect(error.message.isEmpty == false)
        #expect(turn.blocks.isEmpty, "\(text)")
        #expect(w.previews.pendingIDs.isEmpty, "\(text)")
        #expect(w.services.eval.previews.isEmpty, "\(text)")
        #expect(w.ledgerDigest() == before, "\(text)")
    }

    @Test func unknownShopComesWithCandidates() async throws {
        let w = try AIC1World()
        let result = await tool.call(["amount": 4.5, "shop": "No Such Shop C1"], w.ctx())
        let error = try #require(result.error)
        #expect(error.code == .notFound)
        #expect(error.candidates.count == 3)
        #expect(error.json.renderedCount <= AssistantToolName.proposeReceipt.maxResultChars)
    }

    @Test func theSameSentenceDoesNotGetTwoIdenticalDrafts() async throws {
        let w = try AIC1World()
        let (task, turn) = await w.start(tool, ["amount": 4.5, "merchant": "Starbucks", "shop": "Coffee"], said: "星巴克 4.5")
        let card = try #require(AIC1World.draftCard(turn))
        w.previews.approve(card.previewID)
        _ = await task.value
        let before = w.ledgerDigest()
        let again = await tool.call(["amount": 4.5, "merchant": "Starbucks", "shop": "Coffee"], w.ctx("星巴克 4.5", turn: turn))
        #expect(again.error?.code == .invalid)
        #expect(turn.blocks.count == 1)
        #expect(w.ledgerDigest() == before)
    }

    @Test func noConfirmedFlagCanSkipTheCard() async throws {
        // 规格 §6.4：`propose_*` 没有 `confirmed: true` 这类参数；多给了也只是被忽略，照样摆卡等人按。
        let w = try AIC1World()
        let before = w.ledgerDigest()
        let (task, turn) = await w.start(tool, ["amount": 4.5, "merchant": "Starbucks", "shop": "Coffee", "confirmed": true], said: "好的确认")
        let card = try #require(AIC1World.draftCard(turn))
        await AIC1World.settle()
        #expect(w.ledgerDigest() == before)
        w.previews.decline(card.previewID)
        _ = await task.value
        #expect(w.ledgerDigest() == before)
    }

    @Test func aShopClosedAfterThePreviewFailsWithoutWriting() async throws {
        let w = try AIC1World()
        let (task, turn) = await w.start(tool, ["amount": 4.5, "merchant": "Starbucks", "shop": "Coffee"], said: "星巴克 4.5")
        let card = try #require(AIC1World.draftCard(turn))
        let cardShopID = try #require(card.draft.shopID)
        let shop = try #require(ShopsEngine.shop(id: cardShopID, context: w.context))
        shop.isClosed = true
        try w.context.save()
        let before = w.ledgerDigest()
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .failed)
        #expect(card.state == .failed)
        #expect(card.outcome?.sub == KeeperChatCopy.changedAfterPreview("zh-Hans"))
        let json = try #require(await task.value.value)
        #expect(json["status"]?.stringValue == "failed")
        #expect(json["error"]?.stringValue?.isEmpty == false)
        #expect(w.ledgerDigest() == before)
    }

    @Test func englishCardsAndErrorsUseEnglish() async throws {
        let w = try AIC1World(lang: "en")
        let result = await tool.call(["amount": 0], w.ctx())
        #expect(result.error?.message == AssistantWriteToolsReceiptCopy.amountInvalid("en"))
        let (task, turn) = await w.start(tool, ["amount": 4.5, "merchant": "Starbucks", "shop": "Coffee"], said: "Starbucks 4.5")
        let card = try #require(AIC1World.draftCard(turn))
        w.previews.approve(card.previewID)
        _ = await task.value
        #expect(card.outcome?.stamp == "LOGGED")
        #expect(card.outcome?.title == "Starbucks £4.50 → Coffee")
    }
}

private extension UUID {
    /// 回执 id → 它记下的那张小票的 id（测试里取刚写下的那张）。
    @MainActor func flatMapRecord(_ w: AIC1World) -> UUID {
        HistoryEngine.record(id: self, context: w.context)?.entityIDs.first ?? self
    }
}
