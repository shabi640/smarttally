//
//  AIR1HandoffAndConsentTests.swift
//  financeTests · v7 AI 接口批 · 对抗复审 R1：联网同意被撤回之后还发不发、带去页面办的预览留下什么
//
//  ⚠️ 这一套是**红测试**（现在会失败，修好后通过），每条对应 docs/v7/ai/R1-FINDINGS.md 的一条发现：
//   · R1-1  一句话停在卡上的时候用户去设置里关了「掌柜联网」：这一句的工具循环照旧往云端发下一次请求（带着整段历史和工具结果）；
//   · R1-5  带去页面办的预览把「之后任何一条同类的新回执」都算成自己办成的（新建类不认对象）；
//   · R1-7  `propose_setting` 放的预填槽（主币种 / 结账日）没有期限：预览过期了槽还在，下一次打开那一页被它缠上。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIR1HandoffAndConsentTests {

    // MARK: - R1-1 撤回同意之后

    /// 「帮我看看这个」→ 升级到带工具那条路 → 模型摆了一张确认小票，这一句停在卡上（最长等 4 分钟）
    /// → 用户去设置把「掌柜联网」关了 → 之后什么都没按，4 分钟那一声提醒到点。
    /// 撤回之后不许再有任何请求出设备：这一句该就地停下（卡留着，用户照样能按），而不是把「还没按」连同整段历史再发一次。
    @Test func revokingConsentWhileACardIsParkedStopsFurtherCloudRequests() async throws {
        let w = try AIR1World()
        let tx = try w.freshReceipt(merchant: "R1 Parked Cafe", amount: 6.5)
        let transport = ScriptedAssistantTransport([
            ScriptedAssistantTransport.toolUse([(id: "tu_r1", name: AssistantToolName.proposeReceiptEdit.rawValue,
                                                 input: ["id": .string(tx.id.uuidString), "set": ["note": "R1 备注"]])]),
            ScriptedAssistantTransport.text("摆好了，你看一眼再按。"),
        ])
        let consent = AIR1ConsentBox(.granted)
        let clock = w.clock
        let conversation = KeeperConversation(chat: w.chat, services: w.services, transport: transport, cloudModel: AIR1EscalatingModel(),
                                              deviceModel: RulesOnlyKeeperModel(), clock: { clock.now }, lang: { "zh-Hans" },
                                              onDeviceReady: { true })
        conversation.consentReader = { consent.value }
        conversation.consentWriter = { value, _ in consent.value = value }
        conversation.feedback = false

        await conversation.submit("帮我看看这个", router: w.router, context: w.context)      // 回来 = 这一句停在卡上了
        let turn = try #require(w.chat.turns.last)
        try #require(AIR1World.confirmCard(turn) != nil, "前提：工具循环摆出了确认小票、停在卡上")
        try #require(transport.requests.count == 1, "前提：到这里只发过一次请求")

        consent.value = .declined                                    // 用户在设置里把「掌柜联网」关了
        conversation.consentChanged()                                // 设置页发的 settingsChanged 就是调它

        clock.advance(AssistantLimits.previewNudgeAfter + 1)         // 之后什么都没按：4 分钟到点
        w.previews.expireDue(now: clock.now)
        await conversation.waitUntilIdle()

        #expect(transport.requests.count == 1, "撤回联网同意之后，停在卡上的那一句又往云端发了一次请求")
    }

    // MARK: - R1-5 带去页面办的预览认错回执

    /// `propose_bill(add)` 带去 28 屏（预填好「R1 健身房 £30 · 5 号」），预填条还没人取（那一页没按「加上」）。
    /// 10 分钟内用户自己另加了一条毫不相干的账单：不能算成这次提议办成了（会话流里不该多出一行「已记 · 在账单页上按的…」，
    /// 模型也不该收到一条 `preview_resolved / edited_applied`）。
    @Test func anUnrelatedManualBillIsNotCreditedToThePendingProposal() async throws {
        let w = try AIR1World(realNow: true)
        let said = "加一条健身房月费 30"
        let turn = w.chat.begin(said: said, at: w.clock.now, scrollsIntoView: false)
        let result = await ProposeBillTool().call(["action": "add", "name": "R1 健身房", "amount": .number(30), "day": .number(5)],
                                                  w.ctx(said, turn: turn))
        let id = try #require(result.air1Value?["preview_id"]?.stringValue)
        try #require(AssistantPagePrefill.slot != nil, "前提：预填条还在，没有哪一页取走它")

        _ = try BillsEngine.add(name: "R1 网费", amount: 25, day: 9, shop: "Home", context: w.context)   // 用户自己另加的一条
        AssistantPageWatch.shared.check()

        let outcome = w.previews.outcome(id)
        let stubs = AIR1World.stubs(turn)
        AssistantPageWatch.shared.reset()
        AssistantPagePrefill.clear()
        #expect(outcome == nil, "用户另加的一条不相干的账单被算成这次提议办成了")
        #expect(stubs.isEmpty, "会话流里多了一行回执卡，说这次提议在账单页上办成了")
    }

    // MARK: - R1-7 预填槽没有期限

    /// `propose_setting(home_currency)` 放了预填槽、跳去设置页。那一页没取（设置页已经在栈顶不再 onAppear / 弹层没开出来），
    /// 预览 10 分钟后过期 —— 槽也该一起清掉，不然下一次（几天后）用户自己进设置页，主币种弹层会自己弹出来、预选着模型给的币种。
    @Test func anExpiredSettingProposalDoesNotLeaveItsPrefillBehind() async throws {
        let w = try AIR1World(realNow: true)
        let said = "主币种换成欧元"
        let turn = w.chat.begin(said: said, at: w.clock.now, scrollsIntoView: false)
        let result = await ProposeSettingTool().call(["key": "home_currency", "value": "EUR"], w.ctx(said, turn: turn))
        let id = try #require(result.air1Value?["preview_id"]?.stringValue)
        try #require(AssistantPrefill.homeCurrency == "EUR", "前提：预填槽放上了")

        w.clock.advance(AssistantLimits.previewExpiresAfterNudge + 1)
        w.previews.expireDue(now: w.clock.now)
        try #require(w.previews.outcome(id)?.status == .expired, "前提：预览已经过期")

        let leftover = AssistantPrefill.homeCurrency
        AssistantPrefill.reset()
        AssistantSettingSheets.reset()
        #expect(leftover == nil, "预览过期了，主币种的预填槽还留着")
    }
}
