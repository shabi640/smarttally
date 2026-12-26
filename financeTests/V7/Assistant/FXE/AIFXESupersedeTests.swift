//
//  AIFXESupersedeTests.swift
//  financeTests · v7 AI 接口批 · 修复 FX-E：新确认小票只顶掉「同一段 + 同一个接口 + 同一个对象」的旧卡
//
//  总控合流 FX-A 时把 R1-13 的「同类」从「同一段 + 同一个接口」细到再加「同一个对象」（`KeeperConversation.retireSuperseded`，
//  对象 = 预览登记时的 `target`，`AssistantPreviewStore.target(of:)`）。这里补两条：
//  · 同一家店的额度先后提两次、第一张没按 ⇒ 第一张收起（「没办 · 下面摆了新的一张」）、第二张的结果带 `replaced`；
//  · 两家不同的店 ⇒ 两张都还摆着、结果里没有 `replaced`。
//  走 F5 的 `F5World`（脚本化假传输 `ScriptedAssistantTransport` + 规则模型替身），写法照 `AIFXAConversationTests.aNewToolDraftRetiresTheOlderPendingDraft`；
//  话故意不说「咖啡铺额度改成 150」：那种说法掌柜引擎自己就办了（FX-E 第一版这么写，实测假传输一个请求都没收到），不经工具循环；
//  这里要的是带工具那条路，店和数由脚本里的工具调用给。
//  ⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIFXESupersedeTests {

    private func limit(_ id: String, shop: String, amount: Double) -> ScriptedAssistantTransport.Step {
        ScriptedAssistantTransport.toolUse([(id: id, name: "propose_budget",
                                             input: ["scope": "shop_limit", "shop": .string(shop), "amount": .number(amount)])])
    }

    /// 第二次工具调用的结果（第 4 个请求的最后一条消息里第一块的 `content`）。卡摆着时工具调用停在那儿，按了第二张卡这一步才发回去
    /// （第一版在按之前读，实测只有 3 个请求）。
    private func secondResult(_ w: F5World) throws -> AssistantJSON {
        try #require(w.transport.requests.count >= 4, "前提：第二张卡的结果已经发回去")
        let block = try #require(AIR3.blocks(w.transport.requests[3].messages.last).first)
        return try AssistantJSON.parse(block["content"]?.stringValue ?? "")
    }

    /// 同一家店（咖啡铺）的额度先提 £150、没按又提 £160：第一张收起、按了也不写；第二张的结果点名顶掉了第一张。
    @Test func aSecondLimitForTheSameShopRetiresTheFirstCard() async throws {
        let w = try F5World(consent: .granted, steps: [
            limit("l1", shop: "咖啡", amount: 150), ScriptedAssistantTransport.text("摆好了，你看一眼再按。"),
            limit("l2", shop: "咖啡", amount: 160), ScriptedAssistantTransport.text("改成 £160 了。"),
        ], cloud: F5SpyModel(route: .outOfScope))
        let first = await w.submitOnly("这个你帮我安排一下")
        let old = try #require(first.confirmCard)
        #expect(old.state == .pending)
        let second = await w.submitOnly("不对，再高一点")
        let new = try #require(second.confirmCard)
        #expect(old.state == .declined, "同一家店的新卡摆出来了，旧卡还挂着能按")
        #expect(old.outcome?.sub == KeeperConversationCopy.retiredReplaced("zh-Hans"))
        #expect(new.state == .pending)

        // 滚上去按旧卡：不写；按新卡：额度是 £160，这一步回给模型的结果点名顶掉了旧卡。
        let before = w.digest
        w.actions.approve(old.previewID)
        #expect(w.digest == before)
        w.actions.approve(new.previewID)
        await w.settle()
        #expect(new.state == .applied)
        let coffee = try #require(ShopNaming.resolve("咖啡", context: w.context))
        #expect(coffee.monthlyLimit == 160)
        let content = try secondResult(w)
        let replaced: AssistantJSON = [.string(old.previewID)]
        #expect(content["replaced"] == replaced)
        #expect(content["preview_id"]?.stringValue == new.previewID)
    }

    /// 两家不同的店（咖啡铺、吃饭铺）先后各提一次额度：两张都还摆着、都能按，第二张的结果里没有 `replaced`。
    @Test func limitsForTwoDifferentShopsBothStay() async throws {
        let w = try F5World(consent: .granted, steps: [
            limit("l1", shop: "咖啡", amount: 150), ScriptedAssistantTransport.text("摆好了，你看一眼再按。"),
            limit("l2", shop: "吃饭", amount: 333), ScriptedAssistantTransport.text("也摆好了。"),
        ], cloud: F5SpyModel(route: .outOfScope))
        let first = await w.submitOnly("这个你帮我安排一下")
        let coffeeCard = try #require(first.confirmCard)
        let second = await w.submitOnly("另一家也照这样安排")
        let foodCard = try #require(second.confirmCard)
        #expect(coffeeCard.state == .pending, "不同的店，旧卡不该被收起")
        #expect(coffeeCard.outcome == nil)
        #expect(foodCard.state == .pending)

        w.actions.approve(coffeeCard.previewID)
        w.actions.approve(foodCard.previewID)
        await w.settle()
        let content = try secondResult(w)
        #expect(content["replaced"] == nil)
        #expect(content["preview_id"]?.stringValue == foodCard.previewID)
        #expect(coffeeCard.state == .applied)
        #expect(foodCard.state == .applied)
        let coffee = try #require(ShopNaming.resolve("咖啡", context: w.context))
        let food = try #require(ShopNaming.resolve("吃饭", context: w.context))
        #expect(coffee.monthlyLimit == 150)
        #expect(food.monthlyLimit == 333)
    }
}
