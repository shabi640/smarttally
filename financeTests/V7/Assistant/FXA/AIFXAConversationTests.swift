//
//  AIFXAConversationTests.swift
//  financeTests · v7 AI 接口批 · 修复 FX-A：会话编排与掌柜引擎的落点
//
//  对应 docs/v7/ai/FXA-NOTES.md：R1-1（撤回之后会话流里落什么、卡还能不能按）、R1-12 + R3-07（卡办成之后连不上 → 照实说 → 「再试一次」续上）、
//  R1-13（带工具那条路的同类新卡顶掉旧卡；付过之后「改成 35」是改那张已记的；付过之后「算了」）、R1-11（老路额度 / 电力按「好」时比对）。
//  夹具用 F5 的 `F5World`（脚本化假传输 + 规则模型替身）与引擎的 `KeeperWorld`；⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIFXAConversationTests {

    private func proposeLatte(_ id: String = "p1", amount: Double = 4.6) -> ScriptedAssistantTransport.Step {
        ScriptedAssistantTransport.toolUse([(id: id, name: "propose_receipt", input: ["amount": .number(amount), "merchant": "Pret", "shop": "咖啡"])])
    }

    private func rows(_ w: F5World) -> [Transaction] { (try? w.context.fetch(FetchDescriptor<Transaction>())) ?? [] }

    // MARK: R1-1 · 停在卡上时撤回联网

    /// 停在卡上 → 设置里关了联网：这一句当场停下（不再发请求），落一句照实的话（不给「再试一次」）；卡留着，按了照样写（写库不需要联网）。
    @Test func withdrawingWhileParkedStopsTheTurnAndTheCardStillWorks() async throws {
        let w = try F5World(consent: .granted, steps: [proposeLatte(), ScriptedAssistantTransport.text("不该发出去。")],
                            cloud: F5SpyModel(route: .outOfScope))
        let turn = await w.submitOnly("早上那杯拿铁 4.6 帮我记上")
        let card = try #require(turn.draftCard)
        w.consent.value = .declined
        w.conversation.consentChanged()
        await w.settle()
        #expect(w.transport.requests.count == 1, "撤回之后又发了请求")
        #expect(turn.say?.text == KeeperConversationCopy.withdrawn(hasPendingCard: true, "zh-Hans"))
        #expect(turn.hasRetry == false)
        #expect(card.state == .pending)
        w.actions.approve(card.previewID)
        await w.settle()
        #expect(card.state == .applied)
        #expect(w.transport.requests.count == 1)
        #expect(rows(w).contains { $0.merchant == "Pret" && abs($0.amount - 4.6) < 0.001 })
    }

    /// 改前：抽取那一跳的路上撤回。第四轮 W14（RULINGS H4-104）起联网时不再发抽取，「星巴克 32」第一发就是工具循环 ——
    /// 那一发路上撤回（传输回 `consentWithdrawn`）：不摆这一句的任何结果，照实说停下了，不给「再试一次」。
    @Test func aWithdrawalOnTheFirstHopShowsNothingFromTheCloud() async throws {
        let spy = F5SpyModel(route: .verb(.log))
        let w = try F5World(consent: .granted, steps: [.fail(.consentWithdrawn)], cloud: spy)
        let before = w.digest
        let turn = await w.say("星巴克 32")
        #expect(turn.say?.text == KeeperConversationCopy.withdrawn(hasPendingCard: false, "zh-Hans"))
        #expect(turn.blocks.isEmpty)
        #expect(w.device.calls.isEmpty)                                   // ⛔ 不退回端侧
        #expect(spy.calls.isEmpty)                                        // W14：云端那只模型（抽取）一次都没调
        #expect(w.transport.requests.map(\.route) == [.tools])
        #expect(w.digest == before)
    }

    // MARK: R1-12 + R3-07 · 卡办成之后连不上

    /// 卡按了「付款」写成之后，循环的下一发连不上：这一轮照实说办成了什么、哪一步没接上（不是「这句我答不了」），给「再试一次」；
    /// 「再试一次」只把那条结果发回去续上（不过掌柜引擎、不把这句话再说一遍、不再摆卡），模型写完那一句。
    @Test func aDoneCardThenOfflineSaysWhatWasDoneAndRetryResumes() async throws {
        let spy = F5SpyModel(route: .outOfScope)
        let w = try F5World(consent: .granted, steps: [proposeLatte(), .fail(.offline), ScriptedAssistantTransport.text("记好了，在咖啡铺。")],
                            cloud: spy)
        let said = "早上那杯拿铁 4.6 帮我记上"
        let pretBefore = rows(w).filter { $0.merchant == "Pret" }.count       // 稿图夹具里本来就有 Pret 的小票
        let turn = await w.submitOnly(said)
        let card = try #require(turn.draftCard)
        w.actions.approve(card.previewID)
        await w.settle()
        #expect(card.state == .applied)
        let title = try #require(card.outcome?.title)
        // R5B 跟进（RULINGS H2「第五轮新稿实现时总控定的三处」①）：那一句排在卡后面（`KeeperChatBlock.line`），「再试一次」在它底下。
        #expect(turn.lineTexts == [KeeperConversationCopy.doneThen([title], .offline, "zh-Hans")])
        #expect(turn.say == nil)
        #expect(turn.hasRetry)
        let routesBefore = spy.calls.filter { $0.hasPrefix("route:") }.count

        await w.conversation.retry(said, router: w.router, context: w.context)
        await w.settle()
        #expect(w.transport.requests.count == 3)
        let last = w.transport.requests[2].messages.last
        #expect(AIR3.types(last) == ["tool_result"], "「再试一次」把这句话又说了一遍")
        #expect(spy.calls.filter { $0.hasPrefix("route:") }.count == routesBefore)   // 不再过掌柜引擎（抽取）
        #expect(turn.say?.text == "记好了，在咖啡铺。")
        #expect(turn.hasRetry == false)
        let drafts = turn.blocks.filter { if case .draft = $0 { return true }; return false }
        #expect(drafts.count == 1)
        #expect(rows(w).filter { $0.merchant == "Pret" }.count == pretBefore + 1)
    }

    // MARK: R1-13 · 带工具那条路：同类的新卡顶掉旧卡

    /// 模型摆了一张草稿卡、用户没按就改口：模型再提一张 —— 旧的那张收起来（「没办 · 下面摆了新的一张」，按了也不写），
    /// 新卡的结果里点名顶掉了哪一张；按新卡只记一张。
    @Test func aNewToolDraftRetiresTheOlderPendingDraft() async throws {
        let w = try F5World(consent: .granted, steps: [
            proposeLatte(), ScriptedAssistantTransport.text("摆好了，你看一眼再按。"),
            proposeLatte("p2", amount: 5.2), ScriptedAssistantTransport.text("改成 £5.20 了。"),
        ], cloud: F5SpyModel(route: .outOfScope))
        let before = Set(rows(w).map(\.id))                                 // 稿图夹具里本来就有 Pret 的小票
        let first = await w.submitOnly("早上那杯拿铁 4.6 帮我记上")
        let old = try #require(first.draftCard)
        let second = await w.submitOnly("不对，是 5.2")
        let new = try #require(second.draftCard)
        #expect(old.state == .declined, "新卡摆出来了，旧卡还挂着能付")
        #expect(old.outcome?.sub == KeeperConversationCopy.retiredReplaced("zh-Hans"))
        #expect(first.say?.text == "摆好了，你看一眼再按。")
        #expect(new.state == .pending)
        w.actions.approve(old.previewID)                                   // 滚上去按旧卡：不写
        w.actions.approve(new.previewID)
        await w.settle()
        #expect(new.state == .applied)
        let pret = rows(w).filter { $0.merchant == "Pret" && !before.contains($0.id) }
        #expect(pret.count == 1)
        #expect(pret.first.map { abs($0.amount - 5.2) < 0.001 } == true)
        let result = try #require(AIR3.blocks(w.transport.requests[3].messages.last).first)
        let content = try AssistantJSON.parse(result["content"]?.stringValue ?? "")
        let replaced: AssistantJSON = [.string(old.previewID)]
        #expect(content["replaced"] == replaced)
    }

    // MARK: R1-13 · 掌柜引擎那条路：付过之后再改口

    /// 付过之后 5 分钟内说「改成 35」：是改那张已经记上的（确认小票，按「好」把金额改成 35），⛔ 不是另记一张。
    @Test func correctingAfterPayingProposesAnEditOfThatReceipt() async throws {
        let w = try F5World(consent: .declined, deviceReady: true)
        let first = await w.say("星巴克 32")
        let card = try #require(first.draftCard)
        w.actions.approve(card.previewID)
        let paidID = try #require(w.services.previews.outcome(card.previewID)?.stub?.receiptID)
        // 稿图夹具的「记账时刻」在真时钟之后：把刚付的这张挪成账本里最后记下的那一张（App 里本来就是）。
        let all = rows(w)
        let paid = try #require(all.first { $0.id == paidID })
        paid.createdAt = (all.map(\.createdAt).max() ?? MockupFixture.now).addingTimeInterval(60)
        try w.context.save()
        let count = rows(w).count

        let fix = await w.say("改成 35")
        #expect(fix.draftCard == nil, "付过之后「改成 35」又摆了一张新草稿卡")
        let confirm = try #require(fix.confirmCard, "前提：摆出了改金额的确认小票")
        w.actions.approve(confirm.previewID)
        #expect(rows(w).count == count)
        #expect(w.transaction(paidID).map { abs($0.amount - 35) < 0.001 } == true)
    }

    /// 付过之后说「算了」：⛔ 不说「不记了」（那是假话），照实说已经记上了。
    @Test func neverMindAfterPayingSaysItIsAlreadyLogged() async throws {
        let w = try F5World(consent: .declined, deviceReady: true)
        let first = await w.say("星巴克 32")
        let card = try #require(first.draftCard)
        w.actions.approve(card.previewID)
        let turn = await w.say("算了")
        #expect(turn.say?.text == KeeperCopy.alreadyLogged("zh-Hans"))
        #expect(card.state == .applied)
    }

    // MARK: R1-11 · 老路的额度 / 电力按「好」时比对摆卡时的样子

    @Test func aLimitChangedAfterThePreviewIsNotWritten() async throws {
        let w = try KeeperWorld()
        let proposal = try #require((await w.say("咖啡额度 150")).proposal)
        let shop = try #require(ShopNaming.resolve("Coffee", context: w.context))
        shop.monthlyLimit = (shop.monthlyLimit ?? 0) + 7                    // 摆着的时候在店页上改过
        try w.context.save()
        #expect(throws: AssistantPreviewFailure.self) { try w.engine.apply(proposal, context: w.context) }
        #expect(w.spy.lastLimit == nil)
    }

    @Test func powerChangedAfterThePreviewIsNotWritten() async throws {
        let w = try KeeperWorld()
        let proposal = try #require((await w.say("这个月电力 1200")).proposal)
        let key = KeeperFacts.period(containing: MockupFixture.now).key
        w.context.insert(PowerPlan(periodKey: key, currencyCode: StreetSettings.homeCurrency, amount: 777,
                                   setAt: MockupFixture.now.addingTimeInterval(3_600)))
        try w.context.save()
        #expect(throws: AssistantPreviewFailure.self) { try w.engine.apply(proposal, context: w.context) }
        #expect(w.spy.lastPower == nil)
    }

    @Test func anUnchangedLimitIsStillWritten() async throws {
        let w = try KeeperWorld()
        let proposal = try #require((await w.say("咖啡额度 150")).proposal)
        _ = try w.engine.apply(proposal, context: w.context)
        #expect(w.spy.lastLimit?.amount == 150)
    }
}
