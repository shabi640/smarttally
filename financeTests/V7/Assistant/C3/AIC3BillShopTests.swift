//
//  AIC3BillShopTests.swift
//  financeTests · v7 AI 接口批 · C3：propose_bill 七种动作 + propose_shop 五种（+ 删店 unsupported）
//
//  例子 / 出错 / 不许做的（规格 §5.4 两节）：账单的加 / 改带去 28 预填，删 / 跳过开 38 / 50，打这张 / 停 / 再开在聊天里的确认小票；
//  `post` 只对今天到期的「先问我」账单算平常的打，别的照样摆卡但标提前（`early: true`，§10 第 5 条）；店的开 / 改名 / 合并 / 关带去页面，再开是确认小票。
//  没按之前库逐字节不变；按了「好」写入记成掌柜做的。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
@Suite("AIC3 账单与店", .v7Serial)
struct AIC3BillShopTests {

    typealias IDs = MockupFixture.IDs

    // MARK: - 账单：加 / 改（28 预填）

    @Test("加一条：28 新建态、草稿预填（名字 / 金额 / 几号 / 店的规范名 / 先问我），页上按「加上」→ applied + bill")
    func addBillPrefillsAndLands() async throws {
        let w = try AIC3World()
        let before = w.digest()
        let (result, turn) = await w.call(ProposeBillTool(),
                                          ["action": "add", "name": "房租二", "amount": 950, "day": 1, "shop": "房子", "mode": "ask"])
        let value = try #require(result.c3Value)
        #expect(value.c3Status == "awaiting_user")
        #expect(value["tap"]?.stringValue == "加上")
        #expect(w.router.path(for: .keeper).last == .bill(BillPage.newID))
        #expect(w.digest() == before)
        let page = try #require(AssistantPagePrefill.takeBill(billID: BillPage.newID, isNew: true))
        let draft = try #require(page.draft)
        #expect(draft.name == "房租二")
        #expect(draft.amount == 950)
        #expect(draft.day == 1)
        #expect(draft.shopName == "Home")
        #expect(draft.auto == false)
        #expect(AIC3World.gostrip(turn)?.sub == "填好了 · 还没按「加上」· 点这儿回到那一页")

        let record = try BillsEngine.add(name: "房租二", amount: 950, day: 1, shop: "Home", askFirst: true, context: w.context)
        w.pageDone()
        let outcome = try #require(w.previews.outcome(value.c3PreviewID))
        #expect(outcome.status == .applied)
        #expect(outcome.fields["bill"]?["name"]?.stringValue == "房租二")
        #expect(outcome.fields["bill"]?["mode"]?.stringValue == "ask")
        #expect(outcome.fields["record_id"]?.stringValue == AssistantRecordRef.short(record.id))
        #expect(outcome.json(previewID: value.c3PreviewID).renderedCount <= AssistantToolName.proposeBill.maxResultChars)
    }

    @Test("改一条金额：28 那一条、AMOUNT 小弹层一进来就弹出且填好；页上改好 → applied")
    func editBillAmount() async throws {
        let w = try AIC3World()
        let (result, _) = await w.call(ProposeBillTool(), ["action": "edit", "bill": "房租", "amount": 1000])
        let value = try #require(result.c3Value)
        #expect(value["tap"]?.stringValue == "就 £1,000 / 月")
        #expect(w.router.path(for: .keeper).last == .bill(IDs.billRent))
        #expect(AssistantPagePrefill.takeBill(billID: BillPage.newID, isNew: true) == nil)
        let page = try #require(AssistantPagePrefill.takeBill(billID: IDs.billRent, isNew: false))
        #expect(page.edit == AssistantPagePrefill.BillEdit(sheet: .amount, amount: 1000))
        let bill = try #require(BillsEngine.bill(id: IDs.billRent, context: w.context))
        try BillsEngine.update(bill, amount: 1000, context: w.context)
        w.pageDone()
        #expect(w.previews.outcome(value.c3PreviewID)?.status == .applied)
        #expect(w.previews.outcome(value.c3PreviewID)?.fields["bill"]?["amount"]?.doubleValue == 1000)
    }

    @Test("改日子：开 28 不预填（那一格点了走 35），去处条写「打开了」")
    func editBillDayOnlyOpens() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeBillTool(), ["action": "edit", "bill": "房租", "day": 20])
        #expect(result.c3Value?["tap"]?.stringValue == "改日期")
        #expect(AIC3World.gostrip(turn)?.sub == "打开了 · 还没按「改日期」· 点这儿回到那一页")
        let page = try #require(AssistantPagePrefill.takeBill(billID: IDs.billRent, isNew: false))
        #expect(page.edit == nil)
    }

    @Test("改一条的拒绝：一次改两样 / 值没变 / 改币种 / 什么都没给 / 周频率 → 什么都不摆")
    func editBillRefusals() async throws {
        let w = try AIC3World()
        let before = w.digest()
        let cases: [(AssistantJSON, AssistantToolErrorCode)] = [
            (["action": "edit", "bill": "房租", "amount": 1000, "day": 3], .invalid),
            (["action": "edit", "bill": "房租", "amount": 1200], .invalid),
            (["action": "edit", "bill": "房租", "currency": "EUR"], .invalid),
            (["action": "edit", "bill": "房租"], .invalid),
            (["action": "add", "name": "健身房", "amount": 30, "frequency": "weekly"], .unsupported),
            (["action": "edit", "bill": "没有这条"], .notFound),
            (["action": "fly"], .invalid),
            (["bill": "房租"], .invalid),
        ]
        for (input, code) in cases {
            let (result, turn) = await w.call(ProposeBillTool(), input)
            #expect(result.c3Code == code, "\(input.rendered())")
            #expect(turn.blocks.isEmpty)
        }
        #expect(w.previews.pendingIDs.isEmpty)
        #expect(w.router.path(for: .keeper).isEmpty)
        #expect(w.digest() == before)
    }

    @Test("删一条开 38、跳过开 50；dry_run 说已打的小票留着几张、什么都不开")
    func deleteAndSkipOpenSheets() async throws {
        let w = try AIC3World()
        let (dry, dryTurn) = await w.call(ProposeBillTool(), ["action": "delete", "bill": "房租", "dry_run": true])
        let dv = try #require(dry.c3Value)
        #expect(dv["dry_run"]?.boolValue == true)
        #expect(dv["kept_receipts"]?.intValue == BillsEngine.postedReceipts(for: try #require(BillsEngine.bill(id: IDs.billRent, context: w.context)), context: w.context).count)
        #expect(dryTurn.blocks.isEmpty)
        #expect(w.router.sheet == nil)
        let (del, _) = await w.call(ProposeBillTool(), ["action": "delete", "bill": "房租"])
        #expect(del.c3Value?.c3Status == "awaiting_user")
        #expect(w.router.sheet == .deleteBill(IDs.billRent))
        w.router.dismissSheet()
        let (skip, _) = await w.call(ProposeBillTool(), ["action": "skip", "bill": "电费"])
        #expect(skip.c3Value?["tap"]?.stringValue == "这月没有 · 跳过")
        #expect(w.router.sheet == .dueBill(IDs.billElectricity))
        w.router.dismissSheet()
        let (stopped, _) = await w.call(ProposeBillTool(), ["action": "skip", "bill": "Spotify"])
        #expect(stopped.c3Code == .invalid)
    }

    // MARK: - 账单：停 / 再开 / 打这张（聊天里的确认小票）

    @Test("停掉：确认小票、没按之前库不变；按「好」→ 停了、回执是掌柜做的；算了 → 不变")
    func stopBill() async throws {
        let w = try AIC3World()
        let before = w.digest()
        let (task, turn) = await w.start(ProposeBillTool(), ["action": "stop", "bill": "Netflix"], said: "把 Netflix 停了")
        let card = try #require(AIC3World.confirmCard(turn))
        #expect(card.title == "停掉 · Netflix")
        #expect(card.said == "你说：「把 Netflix 停了」")
        #expect(w.digest() == before)
        w.previews.approve(card.previewID)
        let value = try #require(await task.value.c3Value)
        #expect(value.c3Status == "applied")
        let bill = try #require(BillsEngine.bill(id: IDs.billNetflix, context: w.context))
        #expect(bill.isActive == false)
        let record = try #require(w.record(value))
        #expect(record.changeKind == .stopBill)
        #expect(record.changeActor == .keeper)
        #expect(card.state == .applied)

        let w2 = try AIC3World()
        let before2 = w2.digest()
        let (task2, turn2) = await w2.start(ProposeBillTool(), ["action": "stop", "bill": "Netflix"])
        w2.previews.decline(try #require(AIC3World.confirmCard(turn2)).previewID)
        #expect(await task2.value.c3Value?.c3Status == "declined")
        #expect(w2.digest() == before2)
    }

    @Test("读取那一路给的 id / 名字能拿来写：8 位短 id、完整 UUID、固定进账的来源名「工资」")
    func readIDsWorkForWrites() async throws {
        let w = try AIC3World()
        let record = try BillsEngine.add(name: "C3 网费", amount: 30, day: 5, shop: "Home", context: w.context)
        let id = try #require(record.entityIDs.first)
        for text in [AssistantShortID.short(id), id.uuidString] {
            let (task, turn) = await w.start(ProposeBillTool(), ["action": "stop", "bill": .string(text)])
            let card = try #require(AIC3World.confirmCard(turn))
            #expect(card.title == "停掉 · C3 网费")
            w.previews.decline(card.previewID)
            _ = await task.value
        }
        let (task, turn) = await w.start(ProposeBillTool(), ["action": "stop", "bill": "工资"])
        let card = try #require(AIC3World.confirmCard(turn))
        #expect(card.title == "停掉 · 公司")
        w.previews.decline(card.previewID)
        _ = await task.value
        #expect(await w.call(ProposeBillTool(), ["action": "stop", "bill": "f1c7"]).result.c3Code == .notFound)
    }

    @Test("停 / 再开的拒绝：停着的再停、在跑的再开 → invalid；再开 Spotify → 按了就在跑")
    func resumeBill() async throws {
        let w = try AIC3World()
        #expect(await w.call(ProposeBillTool(), ["action": "stop", "bill": "Spotify"]).result.c3Code == .invalid)
        #expect(await w.call(ProposeBillTool(), ["action": "resume", "bill": "房租"]).result.c3Code == .invalid)
        let (task, turn) = await w.start(ProposeBillTool(), ["action": "resume", "bill": "Spotify"])
        w.previews.approve(try #require(AIC3World.confirmCard(turn)).previewID)
        #expect(await task.value.c3Value?.c3Status == "applied")
        #expect(BillsEngine.bill(id: IDs.billSpotify, context: w.context)?.isActive == true)
    }

    @Test("打这张：今天到期的「先问我」电费 → 平常的卡、按了打一张、不标 early")
    func postDueBill() async throws {
        let w = try AIC3World(now: MockupFixture.now)
        try MockupFixture.makeBillDue(context: w.context)
        let (task, turn) = await w.start(ProposeBillTool(), ["action": "post", "bill": "电费", "amount": 68.4], said: "电费这次是 68.4")
        let card = try #require(AIC3World.confirmCard(turn))
        #expect(card.warn == nil)
        #expect(card.title == "打这张 · 电费")
        w.previews.approve(card.previewID)
        let value = try #require(await task.value.c3Value)
        #expect(value.c3Status == "applied")
        #expect(value["early"] == nil)
        #expect(value["receipt"]?["amount"]?.doubleValue == 68.4)
        #expect(value.renderedCount <= AssistantToolName.proposeBill.maxResultChars)
        let record = try #require(w.record(value))
        #expect(record.changeKind == .postBill)
        #expect(record.changeActor == .keeper)
    }

    @Test("打这张：没到日子（自动打的 Netflix）→ 卡上橙线写提前、按了标 early: true；dry_run 同样标；停着的不能打")
    func postEarly() async throws {
        let w = try AIC3World(now: MockupFixture.now)
        let before = w.digest()
        let (dry, dryTurn) = await w.call(ProposeBillTool(), ["action": "post", "bill": "Netflix", "dry_run": true])
        #expect(dry.c3Value?["early"]?.boolValue == true)
        #expect(dryTurn.blocks.isEmpty)
        #expect(w.previews.pendingIDs.isEmpty)
        #expect(w.digest() == before)
        #expect(await w.call(ProposeBillTool(), ["action": "post", "bill": "Spotify"]).result.c3Code == .invalid)
        let (task, turn) = await w.start(ProposeBillTool(), ["action": "post", "bill": "Netflix"])
        let card = try #require(AIC3World.confirmCard(turn))
        let warn = card.warn ?? ""
        #expect(warn.contains("提前"))
        w.previews.approve(card.previewID)
        #expect(await task.value.c3Value?["early"]?.boolValue == true)
    }

    @Test("打这张：摆着的时候账单被别处打过了（下一张变了）→ failed，不再打一张")
    func postFailsWhenBillChanged() async throws {
        let w = try AIC3World(now: MockupFixture.now)
        try MockupFixture.makeBillDue(context: w.context)
        let (task, turn) = await w.start(ProposeBillTool(), ["action": "post", "bill": "电费"])
        let bill = try #require(BillsEngine.bill(id: IDs.billElectricity, context: w.context))
        try BillsEngine.skipThisPeriod(bill, context: w.context, now: MockupFixture.now)
        let count = w.recordCount
        w.previews.approve(try #require(AIC3World.confirmCard(turn)).previewID)
        #expect(await task.value.c3Value?.c3Status == "failed")
        #expect(w.recordCount == count)
    }

    // MARK: - 店

    @Test("开店的拒绝：保留名 / 和已有的店同名（中英都认）/ 超过 12 个字 / 没给名字")
    func createShopRefusals() async throws {
        let w = try AIC3World()
        for input: AssistantJSON in [["action": "create", "name": "钱庄"], ["action": "create", "name": "Bank"],
                                     ["action": "create", "name": "咖啡"], ["action": "create", "name": "coffee"],
                                     ["action": "create", "name": "一二三四五六七八九十一二三"], ["action": "create"]] {
            let (result, turn) = await w.call(ProposeShopTool(), input)
            #expect(result.c3Code == .invalid, "\(input.rendered())")
            #expect(turn.blocks.isEmpty)
        }
        #expect(w.previews.pendingIDs.isEmpty)
    }

    @Test("删店 → unsupported 并给出关店 / 合并两条路；不摆、不跳")
    func deleteShopUnsupported() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeShopTool(), ["action": "delete", "shop": "咖啡"])
        #expect(result.c3Code == .unsupported)
        let message = result.error?.message ?? ""
        #expect(message.contains("关店"))
        #expect(message.contains("并进"))
        #expect(turn.blocks.isEmpty)
        #expect(w.router.path(for: .keeper).isEmpty)
    }

    @Test("改名：32 弹层、新名字填好；按「改好」→ applied；同名 / 撞别的店 → invalid")
    func renameShop() async throws {
        let w = try AIC3World()
        #expect(await w.call(ProposeShopTool(), ["action": "rename", "shop": "咖啡", "name": "咖啡"]).result.c3Code == .invalid)
        #expect(await w.call(ProposeShopTool(), ["action": "rename", "shop": "咖啡", "name": "吃饭"]).result.c3Code == .invalid)
        let (result, _) = await w.call(ProposeShopTool(), ["action": "rename", "shop": "咖啡", "name": "咖啡馆"])
        let id = try #require(result.c3Value).c3PreviewID
        let coffee = try w.shop("Coffee")
        #expect(AssistantPagePrefill.takeRename(shopID: coffee.id) == "咖啡馆")
        try ShopsEngine.rename(coffee, to: "咖啡馆", context: w.context)
        w.pageDone()
        #expect(w.previews.outcome(id)?.status == .applied)
        #expect(w.previews.outcome(id)?.fields["shop"]?["name"]?.stringValue == "咖啡馆")
    }

    @Test("合并：dry_run 给 preview{moved, rules}、不跳；真的 → 压 30；并进自己 / 并进关着的 → invalid")
    func mergeShop() async throws {
        let w = try AIC3World()
        let coffee = try w.shop("Coffee")
        let food = try w.shop("Food")
        let (dry, _) = await w.call(ProposeShopTool(), ["action": "merge", "shop": "咖啡", "into": "吃饭", "dry_run": true])
        let preview = try #require(dry.c3Value?["preview"])
        #expect(preview["moved"]?.intValue == ShopsEngine.mergePreview(coffee, into: food, context: w.context).receiptCount)
        #expect(w.router.path(for: .keeper).isEmpty)
        #expect(await w.call(ProposeShopTool(), ["action": "merge", "shop": "咖啡", "into": "咖啡"]).result.c3Code == .invalid)
        let (result, _) = await w.call(ProposeShopTool(), ["action": "merge", "shop": "咖啡", "into": "吃饭"])
        #expect(result.c3Value?.c3Status == "awaiting_user")
        #expect(w.router.path(for: .keeper).last == .merge(coffee.id))
    }

    @Test("关店开 34；关着的再开 → 确认小票 → 按「好」开回来（掌柜做的）；开着的再开 → invalid")
    func closeAndReopenShop() async throws {
        let w = try AIC3World()
        let (close, _) = await w.call(ProposeShopTool(), ["action": "close", "shop": "玩乐"])
        let fun = try w.shop("Fun")
        #expect(close.c3Value?.c3Status == "awaiting_user")
        #expect(w.router.sheet == .closeShop(shopID: fun.id))
        w.router.dismissSheet()
        #expect(await w.call(ProposeShopTool(), ["action": "reopen", "shop": "玩乐"]).result.c3Code == .invalid)
        try ShopsEngine.close(fun, context: w.context)
        w.pageDone()
        let before = w.digest()
        let (task, turn) = await w.start(ProposeShopTool(), ["action": "reopen", "shop": "玩乐"])
        let card = try #require(AIC3World.confirmCard(turn))
        #expect(w.digest() == before)
        w.previews.approve(card.previewID)
        let value = await task.value.c3Value
        #expect(value?.c3Status == "applied")
        #expect(fun.isClosed == false)
        #expect(w.record(value)?.changeActor == .keeper)
    }
}
