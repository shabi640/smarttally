//
//  AIR1KeeperDraftThreadTests.swift
//  financeTests · v7 AI 接口批 · 对抗复审 R1：掌柜引擎那条路的草稿卡，和引擎里「草稿还挂着」的那份多轮状态对不上
//
//  ⚠️ 这一套是**红测试**（现在会失败，修好后通过），对应 docs/v7/ai/R1-FINDINGS.md 的 R1-13：
//  草稿改成画在会话流里的卡之后（契约 §0.4 第 1 条），卡的去向（付了 / 算了 / 被新的一张顶替）没有告诉掌柜引擎，
//  引擎的回法也没有告诉卡：
//   · 付过款之后说「改成 35」：引擎还当那张草稿没付，又摆一张 £35 的新草稿卡 —— 按下去就是第二张小票；
//   · 说「改成 35」：新卡摆出来，旧的那张 £32 照样挂着能付（两张卡同时挂着）；
//   · 说「算了」：掌柜回「不记了」，那张卡照样挂着能付。
//  走的是不联网那一边（规则模型替身，⛔ 不调任何云端 / 端侧模型）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIR1KeeperDraftThreadTests {

    /// 一只不联网的会话编排（同意 = 先不用；端侧那只引擎用规则模型）。
    private func conversation(_ w: AIR1World) -> KeeperConversation {
        let clock = w.clock
        let c = KeeperConversation(chat: w.chat, services: w.services, transport: ScriptedAssistantTransport([]),
                                   cloudModel: AIR1EscalatingModel(), deviceModel: RulesOnlyKeeperModel(),
                                   clock: { clock.now }, lang: { "zh-Hans" }, onDeviceReady: { true })
        c.consentReader = { .declined }
        c.consentWriter = { _, _ in }
        c.feedback = false
        return c
    }

    /// 说一句，等它办完，回这一轮。
    private func say(_ text: String, _ c: KeeperConversation, _ w: AIR1World) async throws -> KeeperChatTurn {
        await c.submit(text, router: w.router, context: w.context)
        await c.waitUntilIdle()
        return try #require(w.chat.turns.last)
    }

    /// 「星巴克 32」→ 草稿卡（前提：店认得出来、能直接付）。
    private func firstDraft(_ c: KeeperConversation, _ w: AIR1World) async throws -> KeeperDraftCardModel {
        let turn = try await say("星巴克 32", c, w)
        let card = try #require(AIR1World.draftCard(turn), "前提：这一句摆出了草稿卡")
        try #require(card.draft.shopID != nil, "前提：草稿上已经有店，能直接付")
        return card
    }

    /// 付过款之后再说「改成 35」：不许变成第二张小票。
    @Test func correctingAfterPayingDoesNotBecomeASecondReceipt() async throws {
        let w = try AIR1World()
        let c = conversation(w)
        let card = try await firstDraft(c, w)
        let paid = c.approve(card.previewID)
        try #require(paid.status.isApplied, "前提：第一张付成了")
        let countAfterPay = w.transactions().count

        let turn = try await say("改成 35", c, w)                     // 用户的意思：刚才那笔记错了，是 35
        if let again = AIR1World.draftCard(turn), again.state.isPending {
            _ = c.approve(again.previewID)                           // 卡摆出来了，用户照着按
        }

        #expect(w.transactions().count == countAfterPay, "付过款之后说「改成 35」又记了一张新的小票（£32 和 £35 各一张）")
    }

    /// 没付的时候说「改成 35」：新卡顶替旧卡，旧的那张不该还能付。
    @Test func aCorrectedDraftRetiresTheOldCard() async throws {
        let w = try AIR1World()
        let c = conversation(w)
        let old = try await firstDraft(c, w)
        let turn = try await say("改成 35", c, w)
        let new = try #require(AIR1World.draftCard(turn), "前提：改口之后摆出了新的草稿卡")
        try #require(new.draft.amount == 35, "前提：新卡是 £35")
        #expect(old.state.isPending == false, "新卡摆出来了，旧的那张 £32 的草稿卡还挂着能付")
    }

    /// 说「算了」：掌柜回「不记了」，那张卡也该收掉。
    @Test func sayingNeverMindRetiresTheCard() async throws {
        let w = try AIR1World()
        let c = conversation(w)
        let card = try await firstDraft(c, w)
        let before = w.transactions().count
        let turn = try await say("算了", c, w)
        // 前提：这一句被当成了「不记了」—— 掌柜只回了一句、没有再摆卡（原句是 `KeeperCopy.draftDropped`）。
        try #require(turn.say != nil && turn.blocks.isEmpty, "前提：掌柜只回了一句话，没有再摆卡")
        #expect(card.state.isPending == false, "掌柜说了不记，那张草稿卡还挂着能付")
        #expect(w.transactions().count == before)
    }
}
