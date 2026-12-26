//
//  AIFXBWriteFixesTests.swift
//  financeTests · v7 AI 接口批 · 修复 FX-B（复审 R1 写入与落点那一片）自己补的测试
//
//  复审的红测试（`Review/AIR1*.swift`）之外，这里守 FX-B 修的几条的其余落点（docs/v7/ai/FXB-NOTES.md 逐条对照）：
//   · R1-2  钱庄的每一档行都不在 `propose_receipt_edit` 里改删：回 `unsupported` + 指路，不摆卡，按「好」前后整本账逐字节不变；
//   · R1-3  回执卡「撤销」：已经在回执页撤过的跳过、其余照撤；没撤完照实追加一行，不假装撤了；
//   · R1-5  带去页面办的：掌柜记的回执不算页上办成的；新目标的交接条没人取 ⇒ 之后用户自己建的目标与它无关；
//   · R1-7  结账日那一格同样跟着预览清；被后来一次顶掉的槽不被旧预览的过期清掉；
//   · R1-8  草稿卡「改一下」去了进店页、卡在页上过期之后付了款：卡收成回执卡、事件带 `edited_applied`、库只写一张；
//   · R1-9  `aa.names` 的个数 / 长度 / 类型、`date` 的下限 → `invalid`，什么都不摆、不写；
//   · R1-10 换店 / 批量换店 / 规则搬旧小票：按「好」时目标店已关 ⇒ `failed`，一行不写。
//  夹具借复审的 `AIR1World`（内存库 + 稿图数据集 + 自己一套服务 + 可推的钟），整本账的样子用本文件自己的 `digest`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIFXBWriteFixesTests {

    // MARK: - 小工具

    /// 整本账的样子（小票整行、回执、规则、店、章、保修件）：「拒绝 / 没办成之后逐字节不变」都比它。
    private func digest(_ w: AIR1World) -> String {
        let c = w.context
        let txs = ((try? c.fetch(FetchDescriptor<Transaction>())) ?? []).map { String(describing: TransactionSnapshot($0)) }.sorted()
        let records = ((try? c.fetch(FetchDescriptor<ChangeRecord>())) ?? []).map {
            "\($0.id)|\($0.kind)|\($0.actor)|\(String(describing: $0.undoneAt))|\($0.titleZh)|\($0.entityIDs)"
        }.sorted()
        let rules = ((try? c.fetch(FetchDescriptor<CategoryRule>())) ?? []).map { "\($0.merchantKeyword)|\($0.category)" }.sorted()
        let shops = ((try? c.fetch(FetchDescriptor<TransactionCategory>())) ?? []).map {
            "\($0.name)|\($0.isClosed)|\(String(describing: $0.monthlyLimit))"
        }.sorted()
        let awards = ((try? c.fetch(FetchDescriptor<Award>())) ?? []).map { "\($0.id)|\(String(describing: $0.revokedAt))" }.sorted()
        let warranties = ((try? c.fetch(FetchDescriptor<WarrantyItem>())) ?? []).map { "\($0.id)|\($0.until)" }.sorted()
        return [txs, records, rules, shops, awards, warranties].map { $0.joined(separator: "\n") }.joined(separator: "\n====\n")
    }

    /// 起一个会等用户按的工具，等卡摆进这一轮。
    private func start(_ w: AIR1World, _ tool: any AssistantTool, _ input: AssistantJSON, said: String = "")
        async -> (task: Task<AssistantToolResult, Never>, turn: KeeperChatTurn) {
        let turn = w.chat.begin(said: said, at: w.clock.now, scrollsIntoView: false)
        let ctx = w.ctx(said, turn: turn)
        let task = Task { @MainActor in await tool.call(input, ctx) }
        for _ in 0..<500 where turn.blocks.isEmpty { await Task.yield() }
        return (task, turn)
    }

    private func previewID(_ turn: KeeperChatTurn) -> String? {
        AIR1World.confirmCard(turn)?.previewID ?? AIR1World.draftCard(turn)?.previewID
    }

    // MARK: - R1-2 钱庄的行

    /// 还过一部分的欠条、结清的欠条：删 / 改金额都回 `unsupported`、指去 `propose_iou`；工具调用前后、「像用户那样按好」前后整本账一样。
    @Test func iouRowsAreRefusedAndTheLedgerStaysByteForByte() async throws {
        let w = try AIR1World()
        try IOUEngine.addIOU(.owedToMe, who: "FXB 阿青", amount: 100, context: w.context, now: w.clock.now)
        let partial = try #require(w.transactions().first { $0.merchant == "FXB 阿青" && $0.entryKind == LedgerEntryKind.loanOut.rawValue })
        try IOUEngine.settle(partial.id, amount: 40, context: w.context, now: w.clock.now)
        try IOUEngine.addIOU(.owedToMe, who: "FXB 阿蓝", amount: 50, context: w.context, now: w.clock.now)
        let settled = try #require(w.transactions().first { $0.merchant == "FXB 阿蓝" && $0.entryKind == LedgerEntryKind.loanOut.rawValue })
        try IOUEngine.settle(settled.id, amount: 50, context: w.context, now: w.clock.now)

        let cases: [AssistantJSON] = [
            ["id": .string(partial.id.uuidString), "delete": true],
            ["id": .string(partial.id.uuidString), "set": ["amount": .number(30)]],
            ["id": .string(settled.id.uuidString), "delete": true],
            ["id": .string(settled.id.uuidString), "set": ["amount": .number(80)]],
            ["id": .string(settled.id.uuidString), "set": ["note": "FXB"], "dry_run": true],
        ]
        for input in cases {
            let before = digest(w)
            let (result, turn, approved) = await w.callAndApprove(ProposeReceiptEditTool(), input, said: "FXB")
            let error = result.error
            #expect(error?.code == .unsupported, "\(input.rendered())")
            let mentionsIOU = error?.message.contains("propose_iou") ?? false
            #expect(mentionsIOU, "\(input.rendered())")
            #expect(approved == nil, "\(input.rendered())")
            #expect(turn.blocks.isEmpty, "\(input.rendered())")
            #expect(digest(w) == before, "\(input.rendered())")
        }
        #expect(w.previews.pendingIDs.isEmpty)
    }

    /// 钱庄里报销照旧拒、指自己那条路；店里的小票照旧能摆卡。
    /// 第四轮 W11（RULINGS H3-92 / H5-108）改：还款、金库、进账三档放开了（摆卡、写入与规矩由 `W11/AIW11BankRowEditTests` 守），从这张表里拿掉；
    /// 原来这三档钉着 `unsupported` + 「show_page(iou)」「propose_vault」「show_page(bank_income)」。
    @Test func everyBankKindPointsAtItsOwnCounter() async throws {
        let w = try AIR1World()
        let all = w.transactions()
        let kinds: [(LedgerEntryKind, String)] = [(.reimbursable, "propose_iou")]
        for (kind, hint) in kinds {
            let row = try #require(all.first { $0.entryKind == kind.rawValue }, "夹具里要有一行 \(kind.rawValue)")
            let before = digest(w)
            let (result, turn, _) = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "set": ["note": "FXB"]])
            let error = result.error
            #expect(error?.code == .unsupported, "\(kind.rawValue)")
            let hinted = error?.message.contains(hint) ?? false
            #expect(hinted, "\(kind.rawValue)")
            #expect(turn.blocks.isEmpty, "\(kind.rawValue)")
            #expect(digest(w) == before, "\(kind.rawValue)")
        }
        // 店里的小票：照旧摆卡（这里只看摆出来了，写入的落点由 C1 的套件守）。
        let tx = try w.freshReceipt(merchant: "FXB Shop Row", amount: 6.5)
        let (task, turn) = await start(w, ProposeReceiptEditTool(), ["id": .string(tx.id.uuidString), "set": ["note": "FXB"]])
        let id = try #require(previewID(turn))
        _ = w.previews.decline(id)
        _ = await task.value
    }

    // MARK: - R1-3 回执卡上的「撤销」

    /// 一次改两样（两条回执）之后，用户先在回执页撤了「改备注」那条；再按回执卡的「撤销」：跳过撤过的那条、照撤「改金额」，不多出「没撤完」那一行。
    @Test func stubUndoSkipsARecordAlreadyUndoneInHistory() async throws {
        let w = try AIR1World()
        let tx = try w.freshReceipt(merchant: "FXB Two Edits", amount: 6.5)
        let (_, turn, approved) = await w.callAndApprove(ProposeReceiptEditTool(),
                                                         ["id": .string(tx.id.uuidString), "set": ["amount": .number(9), "note": "FXB 两样"]])
        #expect(approved?.status == .applied)
        let ids = try #require(approved?.recordIDs)
        try #require(ids.count == 2, "前提：记了两条回执")
        let noteRecord = try #require(HistoryEngine.record(id: ids[1], context: w.context))
        try HistoryEngine.undo(noteRecord, context: w.context)           // 用户先在回执页撤了「改备注」

        let result = try #require(w.previews.undoStub(ids[0], context: w.context))
        #expect(result.undone == [ids[0]])
        #expect(result.left.isEmpty)
        #expect(result.reason == nil)
        #expect(abs(w.transaction(tx.id)?.amount ?? 0) == 6.5)
        let fails = AIR1World.stubs(turn).filter { $0.style == .fail }
        #expect(fails.isEmpty)
    }

    /// 撤到一半卡住了（那一组里有一条回执已经不在了）：停下、不再往前撤，照实往那一轮追加一行「没撤完」；已经写的金额原样留着。
    @Test func stubUndoThatGetsStuckSaysSoInsteadOfPretending() async throws {
        let w = try AIR1World()
        let tx = try w.freshReceipt(merchant: "FXB Stuck Undo", amount: 6.5)
        let (_, turn, approved) = await w.callAndApprove(ProposeReceiptEditTool(),
                                                         ["id": .string(tx.id.uuidString), "set": ["amount": .number(9), "note": "FXB 卡住"]])
        let ids = try #require(approved?.recordIDs)
        try #require(ids.count == 2, "前提：记了两条回执")
        let noteRecord = try #require(HistoryEngine.record(id: ids[1], context: w.context))
        w.context.delete(noteRecord)                                     // 那一条回执不在了（同「只留最近 200 条」被挤掉）
        try w.context.save()

        let result = try #require(w.previews.undoStub(ids[0], context: w.context))
        #expect(result.undone.isEmpty)
        #expect(result.left == [ids[1], ids[0]])
        #expect(result.reason == AssistantPreviewCopy.recordGone("zh-Hans"))
        #expect(abs(w.transaction(tx.id)?.amount ?? 0) == 9)             // 没撤：照实留着
        #expect(HistoryEngine.record(id: ids[0], context: w.context)?.undoneAt == nil)
        let fail = try #require(AIR1World.stubs(turn).last)
        #expect(fail.style == .fail)
        #expect(fail.title == AssistantPreviewCopy.undoPartialTitle(done: 0, total: 2, "zh-Hans"))
    }

    // MARK: - R1-5 带去页面办的

    /// `propose_iou(settle)` 摆着、那一页也取走了交接条；这时掌柜那条路记了同一张欠条的还款（操作者是掌柜）—— 不是在那一页按的，不算。
    @Test func aKeeperWrittenRepaymentIsNotCreditedToThePageHandoff() async throws {
        let w = try AIR1World(realNow: true)
        let turn = w.chat.begin(said: "阿明还了", at: w.clock.now, scrollsIntoView: false)
        let result = await ProposeIOUTool().call(["action": "settle", "person": "阿明"], w.ctx("阿明还了", turn: turn))
        let id = try #require(result.air1Value?["preview_id"]?.stringValue)
        _ = AssistantPagePrefill.takeIOU(id: MockupFixture.IDs.iouMing)
        _ = try IOUEngine.settle(MockupFixture.IDs.iouMing, amount: 24, context: w.context, actor: .keeper)
        AssistantPageWatch.shared.check()
        let outcome = w.previews.outcome(id)
        let stubs = AIR1World.stubs(turn)
        AssistantPageWatch.shared.reset()
        AssistantPagePrefill.clear()
        #expect(outcome == nil)
        #expect(stubs.isEmpty)
    }

    /// 新目标：交接条没人取（46 没开），用户自己另建一个目标 —— 不算；之后 46 取走了条再建 —— 才算。
    @Test func aNewGoalCountsOnlyAfterTheSheetTookTheSlip() async throws {
        let w = try AIR1World(realNow: true)
        let turn = w.chat.begin(said: "新建一个目标", at: w.clock.now, scrollsIntoView: false)
        let result = await ProposeVaultTool().call(["action": "add_goal", "name": "FXB 换电脑", "target": .number(1500)],
                                                   w.ctx("新建一个目标", turn: turn))
        let id = try #require(result.air1Value?["preview_id"]?.stringValue)
        let slip = AssistantPagePrefill.slot
        _ = try VaultEngine.addGoal(name: "FXB 别的目标", target: 300, context: w.context)
        AssistantPageWatch.shared.check()
        let early = w.previews.outcome(id)

        _ = AssistantPagePrefill.takeGoal()                                // 46 出现时取走
        _ = try VaultEngine.addGoal(name: "FXB 换电脑", target: 1500, context: w.context)
        AssistantPageWatch.shared.check()
        let late = w.previews.outcome(id)
        AssistantPageWatch.shared.reset()
        AssistantPagePrefill.clear()
        #expect(slip == .newGoal)
        #expect(early == nil)
        #expect(late?.status == .applied)
    }

    // MARK: - R1-7 预填槽跟着预览走

    @Test func billingDaySlotLeavesWithItsPreview() async throws {
        let w = try AIR1World()
        let old = StreetSettings.billingDay
        defer { StreetSettings.billingDay = old; AssistantPrefill.reset(); AssistantSettingSheets.reset() }
        StreetSettings.billingDay = 1
        let turn = w.chat.begin(said: "结账日改成 20 号", at: w.clock.now, scrollsIntoView: false)
        let result = await ProposeSettingTool().call(["key": "billing_day", "value": .number(20)], w.ctx("结账日改成 20 号", turn: turn))
        let id = try #require(result.air1Value?["preview_id"]?.stringValue)
        try #require(AssistantPrefill.billingDay == 20, "前提：槽放上了")
        w.clock.advance(AssistantLimits.previewExpiresAfterNudge + 1)
        w.previews.expireDue(now: w.clock.now)
        #expect(w.previews.outcome(id)?.status == .expired)
        #expect(AssistantPrefill.billingDay == nil)
        #expect(AssistantSettingSheets.pending[.billingDay] == nil)
    }

    /// 同一格先后提了两次：第一次过期时，槽里已经是第二次的值 —— 不动；第二次过期才清。
    @Test func anOlderProposalDoesNotClearTheNewerSlot() async throws {
        let w = try AIR1World()
        defer { AssistantPrefill.reset(); AssistantSettingSheets.reset() }
        let first = await ProposeSettingTool().call(["key": "home_currency", "value": "EUR"], w.ctx("主币种换成欧元"))
        let firstID = try #require(first.air1Value?["preview_id"]?.stringValue)
        w.clock.advance(300)
        let second = await ProposeSettingTool().call(["key": "home_currency", "value": "USD"], w.ctx("还是换成美元"))
        let secondID = try #require(second.air1Value?["preview_id"]?.stringValue)
        try #require(AssistantPrefill.homeCurrency == "USD", "前提：槽里是第二次的值")

        w.clock.advance(AssistantLimits.previewExpiresAfterNudge - 300 + 1)
        w.previews.expireDue(now: w.clock.now)
        #expect(w.previews.outcome(firstID)?.status == .expired)
        #expect(w.previews.outcome(secondID) == nil)
        #expect(AssistantPrefill.homeCurrency == "USD")

        w.clock.advance(300)
        w.previews.expireDue(now: w.clock.now)
        #expect(w.previews.outcome(secondID)?.status == .expired)
        #expect(AssistantPrefill.homeCurrency == nil)
    }

    // MARK: - R1-8 卡在进店页上过期之后付了款

    @Test func payingOnTheShopPageAfterTheCardExpiredSettlesItAsDone() async throws {
        let w = try AIR1World()
        let countBefore = w.transactions().count
        let (task, turn) = await start(w, ProposeReceiptTool(), ["amount": .number(4.5), "merchant": "FXB Late Cafe", "shop": "Coffee"],
                                       said: "FXB Late Cafe 4.5")
        let card = try #require(AIR1World.draftCard(turn))
        let route = try #require(w.previews.editRoute(card.previewID))       // 「改一下」去了进店页
        guard case .shopPay(let shopID, let opened?) = route, let shopID else { Issue.record("改一下应该去进店页"); return }

        w.clock.advance(AssistantLimits.previewNudgeAfter + 1)              // 4 分钟：工具回 awaiting_user
        w.previews.expireDue(now: w.clock.now)
        let first = await task.value
        #expect(first.air1Value?["status"]?.stringValue == "awaiting_user")
        w.clock.advance(AssistantLimits.previewExpiresAfterNudge)           // 再 10 分钟：过期
        w.previews.expireDue(now: w.clock.now)
        #expect(card.state == .expired)
        _ = w.previews.drainEvents()                                         // 过期那一行已经带给过模型

        // 用户还在进店页上，把金额改成 5.20 付了款（页自己写库，同 `ShopPayModel.pay`）。
        var edited = opened
        edited.amount = 5.2
        let shop = try #require(ShopsEngine.shop(id: shopID, context: w.context))
        let payment = try ReceiptWriter.pay(edited, shop: shop, learn: false, context: w.context, now: w.clock.now)
        let reported = w.previews.pagePaid(openedWith: opened, payment: payment, now: w.clock.now)

        #expect(reported?.status == .editedApplied)
        #expect(w.previews.outcome(card.previewID)?.status == .editedApplied)
        #expect(card.state == .applied)
        #expect(card.outcome?.style == .done)
        let events = w.previews.drainEvents()
        #expect(events.count == 1)
        #expect(events.first?["preview_id"]?.stringValue == card.previewID)
        #expect(events.first?["status"]?.stringValue == "edited_applied")
        #expect(w.transactions().count == countBefore + 1)                   // 只有页上那一张
    }

    /// 过了期限、定时器还没来得及标过期的那一刻在页上付了款：同样按「在页上办成了」，⛔ 不印过期。
    @Test func payingOnThePageJustPastTheDeadlineIsNotExpired() async throws {
        let w = try AIR1World()
        let (task, turn) = await start(w, ProposeReceiptTool(), ["amount": .number(3), "merchant": "FXB Edge Cafe", "shop": "Coffee"])
        let card = try #require(AIR1World.draftCard(turn))
        let route = try #require(w.previews.editRoute(card.previewID))
        guard case .shopPay(let shopID, let opened?) = route, let shopID else { Issue.record("改一下应该去进店页"); return }
        w.clock.advance(AssistantLimits.previewNudgeAfter + AssistantLimits.previewExpiresAfterNudge + 1)
        let shop = try #require(ShopsEngine.shop(id: shopID, context: w.context))
        let payment = try ReceiptWriter.pay(opened, shop: shop, learn: false, context: w.context, now: w.clock.now)
        let reported = w.previews.pagePaid(openedWith: opened, payment: payment, now: w.clock.now)
        #expect(reported?.status == .editedApplied)
        #expect(card.state == .applied)
        let json = await task.value.air1Value
        #expect(json?["status"]?.stringValue == "edited_applied")
    }

    // MARK: - R1-9 propose_receipt 的入参

    @Test func aaNamesAndAncientDatesAreInvalid() async throws {
        let w = try AIR1World()
        let longName = String(repeating: "长", count: AssistantReceiptInput.maxAANameLength + 1)
        let bad: [AssistantJSON] = [
            ["amount": .number(30), "shop": "Food", "aa": ["people": .number(3), "names": ["A", "B", "C"]]],      // 3 个人最多 2 个名字
            ["amount": .number(30), "shop": "Food", "aa": ["people": .number(2), "names": [.string(longName)]]],
            ["amount": .number(30), "shop": "Food", "aa": ["people": .number(2), "names": [.number(1)]]],
            ["amount": .number(30), "shop": "Food", "aa": ["people": .number(2), "names": "A"]],
            ["amount": .number(30), "shop": "Food", "date": "0001-01-01"],
            ["amount": .number(30), "shop": "Food", "date": "1999-12-31"],
        ]
        for input in bad {
            let before = digest(w)
            let (result, turn, approved) = await w.callAndApprove(ProposeReceiptTool(), input)
            #expect(result.error?.code == .invalid, "\(input.rendered())")
            #expect(approved == nil, "\(input.rendered())")
            #expect(turn.blocks.isEmpty, "\(input.rendered())")
            #expect(digest(w) == before, "\(input.rendered())")
        }
        // 边上那几个照常：「我」不算一个名字；最早那一天本身可以。
        let fine: [AssistantJSON] = [
            ["amount": .number(30), "shop": "Food", "aa": ["people": .number(3), "names": ["我", "A", "B"]], "dry_run": true],
            ["amount": .number(30), "shop": "Food", "date": .string(AssistantReceiptInput.earliestDay), "dry_run": true],
        ]
        for input in fine {
            let result = await ProposeReceiptTool().call(input, w.ctx())
            #expect(result.air1Value != nil, "\(input.rendered())")
        }
    }

    // MARK: - R1-10 目标店在预览之后关了

    @Test func movingToAShopClosedAfterThePreviewFailsAndWritesNothing() async throws {
        let w = try AIR1World()
        let tx = try w.freshReceipt(merchant: "FXB Move Me", amount: 6.5)
        let (task, turn) = await start(w, ProposeReceiptEditTool(), ["id": .string(tx.id.uuidString), "set": ["shop": "Grocery"]])
        let id = try #require(previewID(turn))
        let grocery = try #require(ShopNaming.resolve("Grocery", context: w.context))
        try ShopsEngine.close(grocery, context: w.context)               // 卡摆着的时候用户把目标店关了
        let before = digest(w)
        let outcome = w.previews.approve(id)
        #expect(outcome.status == .failed)
        #expect(digest(w) == before)
        #expect(w.transaction(tx.id)?.category == "Coffee")
        #expect(await task.value.air1Value?["status"]?.stringValue == "failed")
    }

    @Test func bulkMoveAndRuleMoveToAClosedShopFailToo() async throws {
        let w = try AIR1World()
        _ = try w.freshReceipt(merchant: "FXB Bulk Mart", amount: 3)
        _ = try w.freshReceipt(merchant: "FXB Bulk Mart", amount: 4)
        let (bulkTask, bulkTurn) = await start(w, ProposeBulkEditTool(),
                                               ["merchant": "FXB Bulk Mart", "action": "move_shop", "to_shop": "Grocery"])
        let bulkID = try #require(previewID(bulkTurn), "前提：批量换店摆了卡")
        let (ruleTask, ruleTurn) = await start(w, ProposeRuleTool(),
                                               ["action": "set", "merchant": "FXB Bulk Mart", "shop": "Grocery", "move_history": true])
        let ruleID = try #require(previewID(ruleTurn), "前提：规则摆了卡")

        let grocery = try #require(ShopNaming.resolve("Grocery", context: w.context))
        try ShopsEngine.close(grocery, context: w.context)
        let before = digest(w)
        #expect(w.previews.approve(bulkID).status == .failed)
        #expect(w.previews.approve(ruleID).status == .failed)
        #expect(digest(w) == before)
        _ = await bulkTask.value
        _ = await ruleTask.value
    }
}
