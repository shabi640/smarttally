//
//  UX1ChatTurnOrderTests.swift
//  financeTests · v7 AI 接口批 · UX1 —— 一轮里哪几块排在掌柜那句话前面（`KeeperChatTurnOrder`，SMOKE-NOTES D2）
//
//  视图怎么画看冒烟（`financeUITests/V7/AIChatSmokeUITests.swift` 里 S1 / S3 的 y 坐标断言）；这里测它读的那份纯数据。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct UX1ChatTurnOrderTests {

    private func consent(_ decision: AssistantConsent? = nil) -> KeeperChatBlock {
        let card = KeeperConsentCardModel(onDeviceReady: true, heldUtterance: "为什么这个月比上个月多")
        card.decision = decision
        return .consent(card)
    }

    private func picks() -> KeeperChatBlock {
        .picks(KeeperPicksModel([KeeperChip("再试一次", target: .retry(utterance: "为什么这个月比上个月多"))]))
    }

    private func needsCloud() -> KeeperChatBlock {
        .needsCloud(KeeperNeedsCloudModel(utterance: "为什么这个月比上个月多"))
    }

    private func ids(_ blocks: [KeeperChatBlock]) -> [UUID] { blocks.map(\.id) }

    @Test func noBlocksNothingLeads() {
        let order = KeeperChatTurnOrder([])
        #expect(order.lead.isEmpty)
        #expect(order.rest.isEmpty)
    }

    /// 平常的一轮：话在卡上面（UI-SPEC §3.18），一块都不提前。
    @Test func ordinaryBlocksStayAfterTheSay() {
        let blocks = [picks(), needsCloud()]
        let order = KeeperChatTurnOrder(blocks)
        #expect(order.lead.isEmpty)
        #expect(ids(order.rest) == ids(blocks))
    }

    /// 第一次用掌柜：同意卡是第一块 ⇒ 排在话前面（没答、答了「先不用」、答了「好」都一样）。
    @Test(arguments: [nil, AssistantConsent.declined, .granted])
    func firstConsentLeads(_ decision: AssistantConsent?) {
        let blocks = [consent(decision), needsCloud()]
        let order = KeeperChatTurnOrder(blocks)
        #expect(ids(order.lead) == [blocks[0].id])
        #expect(ids(order.rest) == [blocks[1].id])
    }

    /// 「让掌柜联网」换出来的第二张卡：没答 / 答了「先不用」留在话后面（它是那句「要联网」之后才摆的）。
    @Test(arguments: [nil, AssistantConsent.declined])
    func reofferedConsentNotGrantedStaysAfter(_ decision: AssistantConsent?) {
        let blocks = [consent(.declined), consent(decision)]
        let order = KeeperChatTurnOrder(blocks)
        #expect(ids(order.lead) == [blocks[0].id])
        #expect(ids(order.rest) == [blocks[1].id])
    }

    /// 第二张答了「好」：那句话在同一轮上重办、掌柜那句是之后的回法 ⇒ 两张卡都在话前面，「再试一次」在后面。
    @Test func reofferedConsentGrantedLeadsToo() {
        let blocks = [consent(.declined), consent(.granted), picks()]
        let order = KeeperChatTurnOrder(blocks)
        #expect(ids(order.lead) == [blocks[0].id, blocks[1].id])
        #expect(ids(order.rest) == [blocks[2].id])
    }

    /// 同意卡不是第一块（前面已经有别的卡）：不提前。
    @Test func consentAfterAnotherBlockStaysAfter() {
        let blocks = [picks(), consent(.granted)]
        let order = KeeperChatTurnOrder(blocks)
        #expect(order.lead.isEmpty)
        #expect(ids(order.rest) == ids(blocks))
    }

    /// 稿图 88：只有同意卡，就这一轮（R7A，2026-11-17：同意卡变长了，「连不上 + 再试一次」那一轮挪到了 137；「在想」那一轮第四轮 W7 就搬到了 167；
    /// R8A 第七轮：你的一句也不画了，`said` 是空串）。
    /// 同意卡是这一轮的第一块、没有掌柜的话 ⇒ 排法照旧：在前段（`lead`），后段（`rest`）空。
    @Test func mockup88ConsentTurnUnchanged() {
        KeeperChat.shared.reset()
        defer { KeeperChat.shared.reset() }
        MockupAIA3.prepareWait(lang: "zh-Hans")
        let turns = KeeperChat.shared.turns
        #expect(turns.count == 1)
        guard let only = turns.first else { return }
        #expect(only.said.isEmpty)
        #expect(only.say == nil)
        let order = KeeperChatTurnOrder(only.blocks)
        #expect(order.lead.count == 1)
        #expect(order.rest.isEmpty)
    }

    /// 稿图 137 第一轮（从 88 搬来的「连不上 + 再试一次」）：贴纸有话在前，贴纸照旧排在话后面（`lead` 空、`rest` 一块）。
    @Test func mockup137OfflineTurnKeepsThePicksAfterTheWords() {
        let chat = KeeperChat()
        MockupSUBB.prepareCloudLimits(lang: "zh-Hans", chat: chat)
        guard let first = chat.turns.first else {
            Issue.record("137 没有轮次")
            return
        }
        let order = KeeperChatTurnOrder(first.blocks)
        #expect(order.lead.isEmpty)
        #expect(order.rest.count == 1)
    }
}
