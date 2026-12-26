//
//  AIFXFHandoffTests.swift
//  financeTests · v7 AI 接口批 FX-F —— SD2：带去页面办的交接了结之后，去处条不再说「还没按」；Q3：掌柜带去的 28 返回钮写「掌柜」
//
//  SD2：SMOKE2 C5 加完健身房回到聊天，回执行写「在账单页上按的「加上」」，紧贴着的去处条还写「填好了 · 还没按「加上」」。
//  修法（总控定）：这次交接了结之后（办成 / 到期作废 …），小字换成稿图 87 那种中性的「已带你去过 · 点这儿再去一次」。
//  带去页面办的写入全走同一个 `AssistantPageHandoff.run`，这里每一种各钉一条：了结之前小字照旧、了结之后换了。
//  页上「按保存」照 C3 的单测做法：直接调那一页按钮背后的引擎函数（actor = 你），再 `pageDone()` 让监听查一遍。
//  夹具用 C3 的 `AIC3World`（内存库 + 稿图数据 + 自己那套服务 + 不挂界面的路由）；⛔ 不连网、不跑模型。
//
//  跑法：bash scripts/v7/test.sh financeTests/AIFXFHandoffTests
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
@Suite("AIFXF 去处条了结之后 · 28 返回钮", .v7Serial)
struct AIFXFHandoffTests {

    typealias IDs = MockupFixture.IDs

    private let after = KeeperChatCopy.alreadyTookYou("zh-Hans")

    /// 了结之前那一行小字照旧；了结之后换成「已带你去过 · 点这儿再去一次」。
    private func expectSettledSub(_ strip: KeeperGoStripModel?, before: String, settle: () throws -> Void,
                                  outcome: @autoclosure () -> AssistantPreviewOutcome?, status: AssistantPreviewStatus = .applied) throws {
        let strip = try #require(strip)
        #expect(strip.sub == before)
        try settle()
        let result = try #require(outcome())
        #expect(result.status == status)
        #expect(strip.sub == after)
    }

    // MARK: - 账单（28）

    @Test("账单 · 加一条：页上按「加上」之后去处条换成「已带你去过」")
    func billAdd() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeBillTool(), ["action": "add", "name": "健身房", "amount": 35, "day": 5])
        let id = try #require(result.c3Value).c3PreviewID
        _ = AssistantPagePrefill.takeBill(billID: BillPage.newID, isNew: true)       // 28 出现时取走交接条
        try expectSettledSub(AIC3World.gostrip(turn), before: "填好了 · 还没按「加上」· 点这儿回到那一页", settle: {
            _ = try BillsEngine.add(name: "健身房", amount: 35, day: 5, shop: nil, context: w.context)
            w.pageDone()
        }, outcome: w.previews.outcome(id))
    }

    @Test("账单 · 改金额：页上改好之后去处条换了")
    func billEdit() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeBillTool(), ["action": "edit", "bill": "房租", "amount": 1000])
        let value = try #require(result.c3Value)
        let tap = value["tap"]?.stringValue ?? ""
        _ = AssistantPagePrefill.takeBill(billID: IDs.billRent, isNew: false)
        try expectSettledSub(AIC3World.gostrip(turn), before: AssistantWriteToolsPagesCopy.handoffSub(tap: tap, prefilled: true, "zh-Hans"), settle: {
            let bill = try #require(BillsEngine.bill(id: IDs.billRent, context: w.context))
            try BillsEngine.update(bill, amount: 1000, context: w.context)
            w.pageDone()
        }, outcome: w.previews.outcome(value.c3PreviewID))
    }

    // MARK: - 店（24 / 32）

    @Test("店 · 开新店：页上按「开张」之后去处条换了")
    func shopCreate() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeShopTool(), ["action": "create", "name": "园艺"])
        let id = try #require(result.c3Value).c3PreviewID
        _ = AssistantPagePrefill.takeNewShop()
        try expectSettledSub(AIC3World.gostrip(turn), before: "填好了 · 还没开张 · 点这儿回到那一页", settle: {
            _ = try ShopsEngine.create(name: "园艺", iconName: "pig", limit: nil, context: w.context)
            w.pageDone()
        }, outcome: w.previews.outcome(id))
    }

    @Test("店 · 开新店没人按、10 分钟到期作废：去处条同样换了（不再说「还没开张」）")
    func shopCreateExpires() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeShopTool(), ["action": "create", "name": "园艺"])
        let id = try #require(result.c3Value).c3PreviewID
        try expectSettledSub(AIC3World.gostrip(turn), before: "填好了 · 还没开张 · 点这儿回到那一页", settle: {
            w.clock.advance(AssistantLimits.previewExpiresAfterNudge + 1)
            w.previews.expireDue(now: w.clock.now)
        }, outcome: w.previews.outcome(id), status: .expired)
    }

    @Test("店 · 改名（32 弹层）：按「改好」之后去处条换了")
    func shopRename() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeShopTool(), ["action": "rename", "shop": "咖啡", "name": "咖啡馆"])
        let id = try #require(result.c3Value).c3PreviewID
        let coffee = try w.shop("Coffee")
        _ = AssistantPagePrefill.takeRename(shopID: coffee.id)
        let strip = try #require(AIC3World.gostrip(turn))
        let before = strip.sub ?? ""
        #expect(before.contains("还没"))
        try expectSettledSub(strip, before: before, settle: {
            try ShopsEngine.rename(coffee, to: "咖啡馆", context: w.context)
            w.pageDone()
        }, outcome: w.previews.outcome(id))
    }

    // MARK: - 欠条 / 报销（37 / 48）

    @Test("欠条 · 收到了（稿图 87）：按「收到了」之后去处条换了，回执行照旧追加")
    func iouSettle() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeIOUTool(), ["action": "settle", "person": "阿明"], said: "阿明把那 24 还我了")
        let id = try #require(result.c3Value).c3PreviewID
        _ = AssistantPagePrefill.takeIOU(id: IDs.iouMing)
        try expectSettledSub(AIC3World.gostrip(turn), before: "打开了 · 还没按「收到了 £24」· 点这儿回到那一页", settle: {
            _ = try IOUEngine.settle(IDs.iouMing, amount: 24, context: w.context)
            w.pageDone()
        }, outcome: w.previews.outcome(id))
        #expect(AIC3World.stubs(turn).count == 1)
    }

    @Test("报销 · 到账（48）：按「就收」之后去处条换了")
    func claimPaid() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeIOUTool(), ["action": "claim_paid", "id": .string(IDs.claimUber.uuidString), "amount": 32])
        let id = try #require(result.c3Value).c3PreviewID
        _ = AssistantPagePrefill.takeClaim(id: IDs.claimUber)
        let strip = try #require(AIC3World.gostrip(turn))
        let before = strip.sub ?? ""
        #expect(before.contains("还没"))
        try expectSettledSub(strip, before: before, settle: {
            _ = try IOUEngine.claimPaid(IDs.claimUber, received: 32, context: w.context)
            w.pageDone()
        }, outcome: w.previews.outcome(id))
    }

    // MARK: - 金库（44 / 46）

    @Test("金库 · 存进去（44 弹层）：按「就存」之后去处条换了")
    func vaultSave() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeVaultTool(), ["action": "save", "goal": "日本机票", "amount": 200])
        let id = try #require(result.c3Value).c3PreviewID
        _ = AssistantPagePrefill.takeVault(goalID: IDs.goalJapan, withdraw: false)
        let strip = try #require(AIC3World.gostrip(turn))
        let before = strip.sub ?? ""
        #expect(before.contains("还没"))
        try expectSettledSub(strip, before: before, settle: {
            _ = try VaultEngine.save(goalID: IDs.goalJapan, amount: 200, context: w.context)
            w.pageDone()
        }, outcome: w.previews.outcome(id))
    }

    @Test("金库 · 新目标（46 弹层）：建好之后去处条换了")
    func vaultAddGoal() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeVaultTool(), ["action": "add_goal", "name": "换电脑", "target": 1500])
        let id = try #require(result.c3Value).c3PreviewID
        _ = AssistantPagePrefill.takeGoal()
        let strip = try #require(AIC3World.gostrip(turn))
        let before = strip.sub ?? ""
        #expect(before.contains("还没"))
        try expectSettledSub(strip, before: before, settle: {
            _ = try VaultEngine.addGoal(name: "换电脑", target: 1500, context: w.context)
            w.pageDone()
        }, outcome: w.previews.outcome(id))
    }

    // MARK: - 保修（67 / 68）

    @Test("保修 · 登记一件（67 + 68）：按「登记」之后去处条换了")
    func warrantyAdd() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeWarrantyTool(), ["action": "add", "name": "冰箱", "until": "2028-03-31"])
        let id = try #require(result.c3Value).c3PreviewID
        let pre = try #require(AssistantPagePrefill.takeWarranty(itemID: nil))
        let draft = AssistantPagePrefill.apply(try #require(pre.fields), to: WarrantyDraft.blank())
        let strip = try #require(AIC3World.gostrip(turn))
        let before = strip.sub ?? ""
        #expect(before.contains("还没按「登记」"))
        try expectSettledSub(strip, before: before, settle: {
            _ = try StickerEngine.addWarranty(name: "冰箱", boughtOn: StreetClock.now(), until: draft.until, context: w.context)
            w.pageDone()
        }, outcome: w.previews.outcome(id))
    }

    // MARK: - 还没了结的不动

    @Test("没了结（页上什么都没存、别的写入不算）：去处条照旧写「还没按」")
    func unsettledKeepsTheSub() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeBillTool(), ["action": "add", "name": "游泳", "amount": 20, "day": 10])
        let id = try #require(result.c3Value).c3PreviewID
        try ShopsEngine.rename(try w.shop("Coffee"), to: "咖啡馆", context: w.context)   // 别的事
        w.pageDone()
        #expect(w.previews.outcome(id) == nil)
        #expect(AIC3World.gostrip(turn)?.sub == "填好了 · 还没按「加上」· 点这儿回到那一页")
    }

    // MARK: - Q3 · 28 的返回钮

    @Test("28 返回钮：掌柜带去（压在掌柜频道根上）写「掌柜」；设置 → 固定账单进来的照旧「固定账单」")
    func billBackLabel() {
        let rent = IDs.billRent
        let new = BillPage.newID
        // 掌柜带去页面办：`go(.keeper)` + `push(.bill)` ⇒ 栈 = [.bill]
        #expect(BillCopy.backLabel(path: [.bill(new)], channel: .keeper, billID: new, lang: "zh-Hans") == "掌柜")
        #expect(BillCopy.backLabel(path: [.bill(rent)], channel: .keeper, billID: rent, lang: "en") == "Keeper")
        // 退场那一拍：栈已经空了（从根上退）
        #expect(BillCopy.backLabel(path: [], channel: .keeper, billID: new, lang: "zh-Hans") == "掌柜")
        // 稿图 27 → 28 的入口（设置在掌柜频道）：照旧
        #expect(BillCopy.backLabel(path: [.settings, .bills, .bill(rent)], channel: .keeper, billID: rent, lang: "zh-Hans") == "固定账单")
        #expect(BillCopy.backLabel(path: [.settings, .bills, .bill(new)], channel: .keeper, billID: new, lang: "en") == "Fixed bills")
        #expect(BillCopy.backLabel(path: [.settings, .bills], channel: .keeper, billID: rent, lang: "zh-Hans") == "固定账单")   // 从 27 退场那一拍
        // 别的频道进来的：照旧
        #expect(BillCopy.backLabel(path: [.bill(rent)], channel: .street, billID: rent, lang: "zh-Hans") == "固定账单")
    }

    @Test("掌柜带去的加一条：路由栈真的是 [.bill]（返回钮那条规则对得上）")
    func handoffPushesBillAtTheKeeperRoot() async throws {
        let w = try AIC3World()
        _ = await w.call(ProposeBillTool(), ["action": "add", "name": "健身房", "amount": 35, "day": 5])
        #expect(w.router.channel == .keeper)
        #expect(w.router.path(for: .keeper) == [.bill(BillPage.newID)])
        #expect(BillCopy.backLabel(path: w.router.path, channel: w.router.channel, billID: BillPage.newID, lang: "zh-Hans") == "掌柜")
    }
}
