//
//  OCRReconsentFlowTests.swift
//  financeTests · 下一版 · 截图记账交给掌柜 AI 读 · 同意卡再摆一次（题 490 = A、491 = A；方案 §2.5）：会话编排里的落点
//
//  `F5World`（假传输 `ScriptedAssistantTransport`、规则模型替身、内存库）+ 注入的同意读写、区读写、卡版本读写（⛔ 不碰用户的存储；`cardRevReader` 默认是 nil = 不查，
//  所以别的套件里的 `.granted` 世界不会被「再摆」拦下）。区的显示值用测试覆盖（`KeeperRegionStore.setTestOverride`）。
//
//  钉的是：① 同意 + 订着 + 美国 + 版本 1 ⇒ 说一句话先摆卡（页眉是再摆那句、押着这句话、一个请求都没发、同意仍是「同意」）；② 没订 / 内地同意 / 内地店面 / 版本 2 / 没问过 / 先不用过 /
//  没接版本读写，都不按「再摆」摆；③ 答「好」⇒ 记区（美国）、记版本 2、在同一轮上接着办押着的那句；④ 答「先不用」⇒ 关掉联网、不记版本、不写区、不发请求；
//  ⑤ 内地那张卡点「好」不记版本；第一次摆的美国卡点「好」记 2；⑥ 设置里自己关掉的再打开不动版本、再说话仍先摆卡；
//  ⑦ 再摆答「好」之后接着办的那一发撞上换区 ⇒ 先再摆、后换区，各一张卡。
//  跑法：`bash scripts/v7/test.sh financeTests/OCRReconsentFlowTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 一格可以读写的版本（盒子是 `@MainActor` 的，只在主线程上用）。
@MainActor
final class OCRRevBox {
    var value: Int
    init(_ value: Int) { self.value = value }
}

@Suite(.v7Serial) @MainActor
struct OCRReconsentFlowTests {

    /// 一个世界 + 三个记录盒子（版本写了什么、区写了什么、现在的版本）。
    private struct Rig {
        let world: F5World
        let revWrites: CNRecorder<Int>
        let regionWrites: CNRecorder<KeeperRegion>
        let rev: OCRRevBox
    }

    /// - Parameters:
    ///   - rev: nil = 不接卡版本读写（`cardRevReader` 留默认的 nil）。
    ///   - consentRegion: 同意的那一区（`consentRegionReader`）。
    ///   - deviceReady: 手机上有没有 Apple 智能（`false` + 不同意 ⇒ 说一句话落「这句要联网才答得了」+「让掌柜联网」，同 `CNConsentFlowTests`）。
    private func rig(consent: AssistantConsent = .granted, entitled: Bool = true, consentRegion: KeeperRegion = .us, rev: Int? = 1,
                     deviceReady: Bool = true,
                     steps: [ScriptedAssistantTransport.Step] = [ScriptedAssistantTransport.text("好的")]) throws -> Rig {
        let world = try F5World(consent: consent, deviceReady: deviceReady, steps: steps)
        world.conversation.entitledReader = { entitled }
        let regionWrites = CNRecorder<KeeperRegion>()
        world.conversation.consentRegionWriter = { regionWrites.append($0) }
        world.conversation.consentRegionReader = { consentRegion }
        let box = OCRRevBox(rev ?? 1)
        let revWrites = CNRecorder<Int>()
        if rev != nil {
            world.conversation.cardRevReader = { box.value }
            world.conversation.cardRevWriter = { newValue in
                box.value = newValue
                revWrites.append(newValue)
            }
        }
        return Rig(world: world, revWrites: revWrites, regionWrites: regionWrites, rev: box)
    }

    /// 非内地店面（显示用的那一区是美国）。用完要 `KeeperRegionStore.clearTestOverride()`。
    private func usStorefront() { KeeperRegionStore.setTestOverride(storefront: "GBR", server: nil) }

    // MARK: - ① 该摆就摆

    @Test func aGrantedSubscribedUsPersonOnTheOldCardSeesTheCardFirstWithTheSentenceHeld() async throws {
        usStorefront()
        defer { KeeperRegionStore.clearTestOverride() }
        let r = try rig()
        let w = r.world
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard)
        #expect(card.reprompt == true, "页眉是再摆那一句")
        #expect(card.region == KeeperRegion.us)
        #expect(card.heldUtterance == "星巴克 32")
        #expect(card.decision == nil)
        #expect(turn.blockNames == ["consent"])
        #expect(turn.say == nil)
        #expect(w.transport.requests.isEmpty, "答之前一个请求都没发（这句话押着）")
        #expect(w.consent.value == AssistantConsent.granted, "摆卡不动同意：答之前截图照旧在手机上读（版本 < 2 时截图那一跳不发）")
        #expect(r.revWrites.values.isEmpty)
        #expect(r.regionWrites.values.isEmpty)
        #expect(w.chat.turns.count == 1)
    }

    // MARK: - ② 不该摆的

    enum NoReprompt: String, CaseIterable, Sendable {
        case notSubscribed, mainlandConsent, mainlandStorefront, alreadyLatest, neverAsked, declinedBefore, versionNotWired
    }

    @Test(arguments: NoReprompt.allCases)
    func theCardIsNotRepromptedWhen(_ reason: NoReprompt) async throws {
        usStorefront()
        defer { KeeperRegionStore.clearTestOverride() }
        let r: Rig
        switch reason {
        case .notSubscribed: r = try rig(entitled: false)
        case .mainlandConsent: r = try rig(consentRegion: .cn)
        case .mainlandStorefront:
            KeeperRegionStore.setTestOverride(storefront: "CHN", server: nil)
            r = try rig()
        case .alreadyLatest: r = try rig(rev: AssistantConsentStore.latestCardRev)
        case .neverAsked: r = try rig(consent: .undecided)
        case .declinedBefore: r = try rig(consent: .declined)
        case .versionNotWired: r = try rig(rev: nil)
        }
        let turn = await r.world.say("星巴克 32")
        if reason == .neverAsked {
            // 没问过：还是原来那一支（第一次摆的卡，页眉「只问这一次」）；不看版本。
            let card = try #require(turn.consentCard)
            #expect(card.reprompt == false)
            #expect(card.heldUtterance == "星巴克 32")
        } else {
            #expect(turn.consentCard == nil, "\(reason.rawValue)：不摆卡")
        }
        #expect(r.revWrites.values.isEmpty)
    }

    @Test func aPersonWhoAgreedButNeverSubscribedIsNotAskedUntilTheySubscribe() async throws {
        usStorefront()
        defer { KeeperRegionStore.clearTestOverride() }
        let r = try rig(entitled: false)
        let w = r.world
        let first = await w.say("星巴克 32")
        #expect(first.consentCard == nil, "同意了但没订：点「好」会接着弹订阅页，等于催他订，这时不摆")
        w.conversation.entitledReader = { true }            // 他订上了
        let second = await w.say("星巴克 32")
        let card = try #require(second.consentCard, "订上之后的下一句再摆")
        #expect(card.reprompt == true)
    }

    // MARK: - ③ 答「好」

    @Test func yesRecordsTheRegionAndVersionTwoAndCarriesOnTheHeldSentenceInTheSameTurn() async throws {
        usStorefront()
        defer { KeeperRegionStore.clearTestOverride() }
        let r = try rig()
        let w = r.world
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard)
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        await w.settle()
        #expect(r.regionWrites.values == [KeeperRegion.us])
        #expect(r.revWrites.values == [AssistantConsentStore.latestCardRev])
        #expect(r.revWrites.values == [2])
        #expect(r.rev.value == 2)
        #expect(w.consent.value == AssistantConsent.granted)
        #expect(card.decision == AssistantConsent.granted)
        #expect(w.chat.turns.count == 1, "同一轮，不多一条「你」的话")
        #expect(w.transport.requests.count == 1, "押着的那句话在同一轮上接着办了（走联网）")
        #expect(turn.say != nil)
        #expect(turn.blockNames == ["consent"])
        // 记了 2 之后下一句不再摆
        w.transport.enqueue(ScriptedAssistantTransport.text("好的"))
        let next = await w.say("星巴克 32")
        #expect(next.consentCard == nil)
        #expect(w.transport.requests.count == 2)
    }

    // MARK: - ④ 答「先不用」

    @Test func notNowTurnsTheKeeperOnlineOffWithoutTouchingTheVersionOrTheRegion() async throws {
        usStorefront()
        defer { KeeperRegionStore.clearTestOverride() }
        let r = try rig()
        let w = r.world
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard)
        await w.conversation.answerConsent(card, granted: false, router: w.router, context: w.context)
        await w.settle()
        #expect(w.consent.value == AssistantConsent.declined, "关掉联网，和卡本来的意思一样")
        #expect(card.decision == AssistantConsent.declined)
        #expect(r.revWrites.values.isEmpty, "先不用不记版本")
        #expect(r.regionWrites.values.isEmpty, "先不用不动区")
        #expect(r.rev.value == 1)
        #expect(w.transport.requests.isEmpty, "先不用：不再有请求出设备，押着的那句办在端侧")
    }

    // MARK: - ⑤ 哪些卡上点「好」记版本

    @Test func theMainlandCardDoesNotRecordTheVersion() async throws {
        let r = try rig(consent: .undecided)
        let w = r.world
        let card = KeeperConsentCardModel(onDeviceReady: true, region: .cn)
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        #expect(r.regionWrites.values == [KeeperRegion.cn])
        #expect(r.revWrites.values.isEmpty, "内地那张卡没有新那一行，点「好」不记 2")
        #expect(w.consent.value == AssistantConsent.granted)
    }

    @Test func theFirstTimeUsCardRecordsVersionTwoToo() async throws {
        usStorefront()
        defer { KeeperRegionStore.clearTestOverride() }
        let r = try rig(consent: .undecided)
        let w = r.world
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard)
        #expect(card.reprompt == false, "第一次摆的：页眉照旧「只问这一次」")
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        await w.settle()
        #expect(r.regionWrites.values == [KeeperRegion.us])
        #expect(r.revWrites.values == [2])
    }

    @Test func aBareUsCardFromSettingsOrTheSubscribePageAlsoRecordsVersionTwoOnYes() async throws {
        // 设置 / 订阅页前摆的卡没有押着的话（`heldUtterance` nil）：答「好」一样记（所有「卡上点好」都走 `answerConsent`）。
        let r = try rig(consent: .undecided)
        let w = r.world
        let card = KeeperConsentCardModel(onDeviceReady: true, region: .us)
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        #expect(r.revWrites.values == [2])
        let declined = KeeperConsentCardModel(onDeviceReady: true, region: .us)
        await w.conversation.answerConsent(declined, granted: false, router: w.router, context: w.context)
        #expect(r.revWrites.values == [2], "先不用不记")
    }

    // MARK: - ⑥ 设置里自己关掉的再打开：不动版本

    @Test func turningTheSwitchBackOnFromSettingsLeavesTheVersionAloneAndTheNextSentenceStillAsks() async throws {
        usStorefront()
        defer { KeeperRegionStore.clearTestOverride() }
        AssistantConsentStore.reset(); SettingsConsentToggle.reset()
        defer { AssistantConsentStore.reset(); SettingsConsentToggle.reset() }
        // 设置里拨到关的那一下：真的同意存储记「不同意」+「自己关掉的」那一笔（同 `CNConsentFlowTests` ④）。
        let at = MockupFixture.date(2026, 11, 24, 9, 0)
        AssistantConsentStore.set(.declined, now: at)
        AssistantConsentStore.defaults.set(at, forKey: SettingsConsentToggle.switchedOffKey)
        let r = try rig(consent: .declined, deviceReady: false, steps: [ScriptedAssistantTransport.text("好的")])
        let w = r.world
        let turn = await w.say("星巴克 32")
        #expect(turn.needsCloudBlock != nil)
        w.actions.perform(.consent)                           // 「让掌柜联网」：订着、自己关掉的 ⇒ 直接记回同意（`.grant`），押着的那句在那一轮上重办
        for _ in 0..<500 where turn.say == nil { await Task.yield() }
        await w.settle()
        #expect(turn.consentCard == nil, "不摆卡")
        #expect(w.consent.value == AssistantConsent.granted)
        #expect(r.revWrites.values.isEmpty, "往开拨直接记回同意，不动版本")
        #expect(r.rev.value == 1)
        // 版本还是 1 ⇒ 下一句话先再摆（点的是没有新那一行的旧卡）
        let next = await w.say("再记一笔 5")
        let card = try #require(next.consentCard)
        #expect(card.reprompt == true)
    }

    // MARK: - 接线

    /// App 里（`RootComposition.wire`）要把卡版本接到真的那一份（`useLiveCardRevision()`）；不接 = `cardRevReader` 是 nil = 永远不再摆、也不记版本。
    /// ⚠️ 写这一件的写手没有 `finance/App/RootComposition.swift` 的改动权：这一条在那一行加上之前是红的（要加的那一行见交回）。
    @Test func theAppWiresTheLiveCardRevisionIntoTheConversation() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repo.appending(path: "finance/App/RootComposition.swift"), encoding: .utf8)
        #expect(source.contains("conversation.useLiveCardRevision()"), "RootComposition.wire 里要有 conversation.useLiveCardRevision()")
    }

    // MARK: - ⑦ 再摆先、换区后

    @Test func repromptComesBeforeTheRegionChangeAndTheTwoAreTwoCards() async throws {
        usStorefront()
        defer { KeeperRegionStore.clearTestOverride() }
        // 答「好」之后接着办的那一发，服务器说换成内地：走现成的换区重摆（同意写回「没问过」、摆写着内地的卡、押着同一句）。
        let r = try rig(steps: [.fail(.consentRegionChanged(to: .cn)), ScriptedAssistantTransport.text("好的")])
        let w = r.world
        let turn = await w.say("星巴克 32")
        #expect(w.transport.requests.isEmpty, "再摆在发之前判：这时还没有哪一发能告诉我们服务器说的一区")
        let first = try #require(turn.consentCard)
        #expect(first.reprompt == true)
        await w.conversation.answerConsent(first, granted: true, router: w.router, context: w.context)
        await w.settle()
        #expect(r.revWrites.values == [2])
        #expect(w.transport.requests.count == 1, "答「好」之后那一发撞上换区，一句话都没发出去")
        #expect(w.consent.value == AssistantConsent.undecided, "换区那一支把同意写回「没问过」")
        #expect(turn.blockNames == ["consent", "consent"])
        let cards: [KeeperConsentCardModel] = turn.blocks.compactMap { block in
            if case .consent(let card) = block { return card }
            return nil
        }
        #expect(cards.count == 2)
        guard cards.count == 2 else { return }
        #expect(cards[0].decision == AssistantConsent.granted)
        #expect(cards[1].region == KeeperRegion.cn)
        #expect(cards[1].reprompt == false, "换区重摆的卡不是「再摆」，页眉不换字")
        #expect(cards[1].heldUtterance == "星巴克 32")
        #expect(cards[1].decision == nil)
    }
}
