//
//  AIC3PageHandoffTests.swift
//  financeTests · v7 AI 接口批 · C3：「带去现有页面办」那一条路的共用件
//
//  跳页面 + 去处条 + 立刻 awaiting_user；预填槽取走即清 / 认对象 / 过期作废；手上有活回 busy 不跳不放槽；没有路由 unavailable；
//  用户在页上办成（引擎记回执）→ 监听了结预览、会话流多一行回执、`drainEvents` 有一条；改了别的 / 没办 → 不了结；过期不追加回执。
//  车用 `propose_shop(create)`（稿图 87 第一轮）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
@Suite("AIC3 页面交接", .v7Serial)
struct AIC3PageHandoffTests {

    @Test("开新店：跳到 24、留去处条、立刻 awaiting_user、槽里是预填、库一个字节没变")
    func createShopJumpsAndWaits() async throws {
        let w = try AIC3World()
        let before = w.digest()
        let (result, turn) = await w.call(ProposeShopTool(), ["action": "create", "name": "园艺"], said: "开一家宠物店")
        let value = try #require(result.c3Value)
        #expect(value.c3Status == "awaiting_user")
        #expect(value.c3PreviewID.hasPrefix("p_"))
        #expect(value["tap"]?.stringValue == "开张")
        #expect(value.renderedCount <= AssistantToolName.proposeShop.maxResultChars)
        #expect(w.router.channel == .keeper)
        #expect(w.router.path(for: .keeper).last == .newShop)
        let strip = try #require(AIC3World.gostrip(turn))
        #expect(strip.title == "开新店 · 园艺")
        #expect(strip.sub == "填好了 · 还没开张 · 点这儿回到那一页")
        #expect(strip.icon == "store")
        #expect(AssistantPagePrefill.slot == .newShop)
        #expect(AssistantPrefill.newShop?.name == "园艺")
        #expect(w.digest() == before)
        #expect(w.previews.pendingIDs == [value.c3PreviewID])
    }

    @Test("槽取走即清：第一次取到、第二次没有，值槽也清了")
    func prefillIsTakenOnce() async throws {
        let w = try AIC3World()
        _ = await w.call(ProposeShopTool(), ["action": "create", "name": "园艺", "limit": 60])
        let first = AssistantPagePrefill.takeNewShop()
        #expect(first?.name == "园艺")
        #expect(first?.limit == 60)
        #expect(AssistantPagePrefill.takeNewShop() == nil)
        #expect(AssistantPrefill.newShop == nil)
        #expect(AssistantPagePrefill.slot == nil)
    }

    @Test("槽认对象：改名条只给那一家；过了 60 秒没人取就作废")
    func prefillIsKeyedAndExpires() async throws {
        let w = try AIC3World()
        let coffee = try w.shop("Coffee")
        let food = try w.shop("Food")
        _ = await w.call(ProposeShopTool(), ["action": "rename", "shop": "咖啡", "name": "咖啡馆"])
        #expect(w.router.sheet == .rename(shopID: coffee.id))
        #expect(AssistantPagePrefill.takeRename(shopID: food.id) == nil)
        #expect(AssistantPagePrefill.slot != nil)
        #expect(AssistantPagePrefill.takeRename(shopID: coffee.id) == "咖啡馆")
        #expect(AssistantPagePrefill.slot == nil)

        AssistantPagePrefill.put(.newShop, at: StreetClock.now().addingTimeInterval(-61))
        AssistantPrefill.newShop = AssistantPrefill.NewShop(name: "过期的", limit: nil)
        #expect(AssistantPagePrefill.takeNewShop() == nil)
        #expect(AssistantPrefill.newShop == nil)
        #expect(AssistantPagePrefill.slot == nil)
    }

    @Test("28 加一条：BillPage 的 init 取走槽（新建态），改一条的那一页取不到")
    func billPageInitTakesTheSlot() async throws {
        let w = try AIC3World()
        _ = await w.call(ProposeBillTool(), ["action": "add", "name": "房租", "amount": 950, "day": 1])
        _ = BillPage(MockupFixture.IDs.billRent)        // 栈里已有的那张 28 重画：不是新建态，不取
        #expect(AssistantPagePrefill.slot != nil)
        _ = BillPage(BillPage.newID)
        #expect(AssistantPagePrefill.slot == nil)
        #expect(AssistantPrefill.bill == nil)
    }

    @Test("手上有活（开着弹层 / 栈顶是进店页）：回 busy、会话流留「等着」、不跳、不放槽、不登记")
    func busyDoesNotJump() async throws {
        let w = try AIC3World()
        w.router.present(.power)
        let before = w.digest()
        let (result, turn) = await w.call(ProposeShopTool(), ["action": "create", "name": "园艺"])
        #expect(result.c3Code == .busy)
        #expect(result.error?.message == KeeperChatCopy.busy("zh-Hans"))
        let stub = try #require(AIC3World.stubs(turn).first)
        #expect(stub.stamp == KeeperChatCopy.stampWaiting("zh-Hans"))
        #expect(stub.title == "开新店 · 园艺")
        #expect(stub.sub == KeeperChatCopy.sheetOpenNotInterrupting("zh-Hans"))
        #expect(stub.style == .off)
        #expect(AIC3World.gostrip(turn) == nil)
        #expect(w.router.path(for: .keeper).isEmpty)
        #expect(AssistantPagePrefill.slot == nil)
        #expect(AssistantPrefill.newShop == nil)
        #expect(w.previews.pendingIDs.isEmpty)
        #expect(w.digest() == before)

        w.router.dismissSheet()
        w.router.push(.shopPay(shopID: nil, draft: nil))
        let (paying, _) = await w.call(ProposeIOUTool(), ["action": "settle", "person": "阿明"])
        #expect(paying.c3Code == .busy)
        #expect(w.previews.pendingIDs.isEmpty)
    }

    @Test("没有路由（无界面入口）：unavailable，什么都不登记")
    func noRouterIsUnavailable() async throws {
        let w = try AIC3World(withRouter: false)
        let (result, _) = await w.call(ProposeShopTool(), ["action": "create", "name": "园艺"])
        #expect(result.c3Code == .unavailable)
        #expect(w.previews.pendingIDs.isEmpty)
        #expect(AssistantPagePrefill.slot == nil)
    }

    @Test("在页上按了「开张」：预览办成、会话流多一行回执、drainEvents 一条、去处条还在")
    func doneOnPageComesBackAsAStub() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeShopTool(), ["action": "create", "name": "园艺"])
        let id = try #require(result.c3Value).c3PreviewID
        _ = AssistantPagePrefill.takeNewShop()            // 24 出现时取走
        let (shop, record) = try ShopsEngine.create(name: "园艺", iconName: "pig", limit: nil, context: w.context)   // 用户按「开张」
        w.pageDone()
        let outcome = try #require(w.previews.outcome(id))
        #expect(outcome.status == .applied)
        #expect(outcome.recordID == record.id)
        #expect(outcome.fields["record_id"]?.stringValue == AssistantRecordRef.short(record.id))
        #expect(outcome.fields["shop"]?["id"]?.stringValue == AssistantShortID.short(shop.id))
        let stub = try #require(AIC3World.stubs(turn).last)
        #expect(stub.style == .done)
        #expect(stub.recordID == record.id)
        #expect(stub.title == record.titleZh)
        #expect(stub.sub == "\(STDates.hm(record.at)) · 在开新店那页上按的「开张」")
        #expect(AIC3World.gostrip(turn) != nil)
        let events = w.previews.drainEvents()
        #expect(events.count == 1)
        #expect(events.first?["event"]?.stringValue == "preview_resolved")
        #expect(events.first?["preview_id"]?.stringValue == id)
        #expect(events.first?["status"]?.stringValue == "applied")
        #expect(w.previews.drainEvents().isEmpty)
        #expect(AssistantPageWatch.shared.waitingIDs.isEmpty)
    }

    @Test("不手动查：引擎落库的 didSave 一到，监听自己了结")
    func didSaveTriggersTheWatch() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeShopTool(), ["action": "create", "name": "园艺"])
        let id = try #require(result.c3Value).c3PreviewID
        _ = AssistantPagePrefill.takeNewShop()            // FX-B（R1-5）：先模拟 24 出现时取走交接条，再按「开张」
        _ = try ShopsEngine.create(name: "园艺", iconName: "pig", limit: nil, context: w.context)
        for _ in 0..<200 where w.previews.outcome(id) == nil { await Task.yield() }
        #expect(w.previews.outcome(id)?.status == .applied)
        #expect(AIC3World.stubs(turn).count == 1)
    }

    @Test("在页上改了名字再开张 → edited_applied，返回的是最终值")
    func editedOnPage() async throws {
        let w = try AIC3World()
        let (result, _) = await w.call(ProposeShopTool(), ["action": "create", "name": "园艺"])
        let id = try #require(result.c3Value).c3PreviewID
        _ = AssistantPagePrefill.takeNewShop()            // FX-B（R1-5）：先模拟 24 出现时取走交接条
        _ = try ShopsEngine.create(name: "花草", iconName: "pig", limit: nil, context: w.context)
        w.pageDone()
        let outcome = try #require(w.previews.outcome(id))
        #expect(outcome.status == .editedApplied)
        #expect(outcome.fields["shop"]?["name"]?.stringValue == "花草")
    }

    @Test("别的写入不了结它；没人按 10 分钟后过期：不追加回执，过期进事件")
    func unrelatedWritesAndExpiry() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeShopTool(), ["action": "create", "name": "园艺"])
        let id = try #require(result.c3Value).c3PreviewID
        try ShopsEngine.rename(try w.shop("Coffee"), to: "咖啡馆", context: w.context)   // 别的事
        w.pageDone()
        #expect(w.previews.outcome(id) == nil)
        w.clock.advance(AssistantLimits.previewExpiresAfterNudge + 1)
        w.previews.expireDue(now: w.clock.now)
        #expect(w.previews.outcome(id)?.status == .expired)
        #expect(AIC3World.stubs(turn).isEmpty)
        let events = w.previews.drainEvents()
        #expect(events.count == 1)
        #expect(events.first?["status"]?.stringValue == "expired")
        // 过期之后再开同名店：不再算到它头上。
        _ = try ShopsEngine.create(name: "园艺", iconName: "pig", limit: nil, context: w.context)
        w.pageDone()
        #expect(AIC3World.stubs(turn).isEmpty)
    }

    /// FX-B 改写（R1-5：新建类只认交接条被那一页取走之后的回执）。原来断言「两个开店预览，先登记的 A 了结、B 不动」；
    /// 第二次交接放条时把 A 的条顶掉了，24 出现时取走的是 B 的条 ⇒ 现在断言 B 了结、A 不动（「一条回执只了结一个」不变）。
    @Test("一条回执只了结一个预览（两个开店预览：交接条被页面取走的那一个了结）")
    func oneRecordResolvesOnePreview() async throws {
        let w = try AIC3World()
        let (a, _) = await w.call(ProposeShopTool(), ["action": "create", "name": "园艺"])
        w.router.setPath([], for: .keeper)
        let (b, _) = await w.call(ProposeShopTool(), ["action": "create", "name": "花店"])
        let idA = try #require(a.c3Value).c3PreviewID
        let idB = try #require(b.c3Value).c3PreviewID
        _ = AssistantPagePrefill.takeNewShop()            // 24 出现时取走的是第二次放的那张条
        _ = try ShopsEngine.create(name: "园艺", iconName: "pig", limit: nil, context: w.context)
        w.pageDone()
        #expect(w.previews.outcome(idB)?.status.isApplied == true)
        #expect(w.previews.outcome(idA) == nil)
    }

    @Test("五个接口都在注册表里，名字对得上")
    func registered() {
        let names = AssistantWriteToolsPages.tools.map(\.name)
        #expect(names == [.proposeBill, .proposeIOU, .proposeShop, .proposeVault, .proposeWarranty])
        let catalog = Set(AssistantToolCatalog.names)
        for name in names { #expect(catalog.contains(name.rawValue)) }
    }
}
