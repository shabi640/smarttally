//
//  CNConsentFlowTests.swift
//  financeTests · v7 中国内地版 · 会话编排里的落点：服务器说的一区与同意那一区对不上 ⇒ 回到同意卡、押着原话；答「好」才记区
//
//  `F5World`（假传输 `ScriptedAssistantTransport`、规则模型替身、内存库）+ 注入的 `consentRegionWriter`（⛔ 不碰用户的存储）。
//  钉的是：① 第一发就是 `.fail(.consentRegionChanged(to: .cn))` ⇒ 同意被写回「没问过」、这一轮多一张没答的同意卡（region == cn、heldUtterance 是原话）、
//  没有「再试一次」、没有「连不上」那句、库没变；② 对它答「好」⇒ `consentRegionWriter` 收到 cn、同意记回「同意」、原话在同一轮上接着办（脚本第二步回一张草稿卡，断言落了）；
//  ③ 答「先不用」不写区；④ 设置里那颗开关往开拨直接记回同意（`offerConsent` 的 `.grant` 那一支）不写区；
//  ⑤ 第一次用掌柜的同意卡默认取显示用的那一区（内地店面 ⇒ cn），点「好」写的就是卡上的区。
//  跑法：`bash scripts/v7/test.sh financeTests/CNConsentFlowTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct CNConsentFlowTests {

    private func regionChangedWorld(second: ScriptedAssistantTransport.Step = f5StarbucksPropose()) throws -> F5World {
        let w = try F5World(consent: .granted, deviceReady: true, steps: [.fail(.consentRegionChanged(to: .cn)), second])
        w.conversation.entitledReader = { true }
        return w
    }

    // MARK: - ① 对不上：回到同意卡

    @Test func aRegionChangeBringsBackTheConsentCardWithTheHeldSentence() async throws {
        let w = try regionChangedWorld()
        let writes = CNRecorder<KeeperRegion>()
        w.conversation.consentRegionWriter = { writes.append($0) }
        let before = w.digest
        let turn = await w.say("星巴克 32")
        #expect(w.consent.value == AssistantConsent.undecided, "回到没问过（区一起清）")
        let card = try #require(turn.consentCard)
        #expect(card.region == KeeperRegion.cn)
        #expect(card.heldUtterance == "星巴克 32")
        #expect(card.decision == nil)
        #expect(turn.blockNames == ["consent"])
        #expect(!turn.hasRetry, "不放「再试一次」")
        #expect(turn.say == nil, "不说「连不上」，也不设 say")
        #expect(w.transport.requests.count == 1, "只发过那一发（它没出设备）")
        #expect(writes.values.isEmpty, "这时还没点头，不写区")
        #expect(w.digest == before)
        #expect(w.chat.turns.count == 1)
    }

    @Test func theRegionChangedCardWritesTheNewRegionOnlyWhenTheUserSaysYes() async throws {
        let w = try regionChangedWorld()
        let writes = CNRecorder<KeeperRegion>()
        w.conversation.consentRegionWriter = { writes.append($0) }
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard)
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        #expect(writes.values == [KeeperRegion.cn])
        #expect(w.consent.value == AssistantConsent.granted)
        #expect(card.decision == AssistantConsent.granted)
        #expect(w.chat.turns.count == 1, "同一轮，不多一条「你」的话")
        #expect(turn.blockNames == ["consent", "draft"], "原话在同一轮上接着办，脚本第二步摆了一张草稿卡")
        #expect(turn.draftCard?.draft.amount == 32)
        #expect(w.transport.requests.count == 2)
        #expect(w.transport.requests.map(\.route) == [.tools, .tools])
    }

    @Test func decliningTheRegionChangedCardWritesNoRegion() async throws {
        let w = try regionChangedWorld()
        let writes = CNRecorder<KeeperRegion>()
        w.conversation.consentRegionWriter = { writes.append($0) }
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard)
        await w.conversation.answerConsent(card, granted: false, router: w.router, context: w.context)
        await w.settle()
        #expect(writes.values.isEmpty)
        #expect(w.consent.value == AssistantConsent.declined)
        #expect(card.decision == AssistantConsent.declined)
        #expect(w.transport.requests.count == 1, "先不用：没有再发请求，办在端侧")
    }

    // MARK: - ④ 设置里那颗开关往开拨：不写区

    @Test func theSettingsSwitchGrantPathDoesNotWriteTheRegion() async throws {
        AssistantConsentStore.reset(); SettingsConsentToggle.reset()
        defer { AssistantConsentStore.reset(); SettingsConsentToggle.reset() }
        // 设置里拨到关的那一下：真的同意存储记「不同意」+「自己关掉的」那一笔（同 `S4FinalRoundTests`）。
        let at = MockupFixture.date(2026, 11, 24, 9, 0)
        AssistantConsentStore.set(.declined, now: at)
        AssistantConsentStore.defaults.set(at, forKey: SettingsConsentToggle.switchedOffKey)
        let w = try F5World(consent: .declined, deviceReady: false, steps: [f5StarbucksPropose()])
        w.conversation.entitledReader = { true }
        let writes = CNRecorder<KeeperRegion>()
        w.conversation.consentRegionWriter = { writes.append($0) }
        let turn = await w.say("星巴克 32")
        #expect(turn.needsCloudBlock != nil)
        w.actions.perform(.consent)                                     // 「让掌柜联网」：订着、自己关掉的 ⇒ 直接记回同意（`.grant`）
        for _ in 0..<500 where turn.draftCard == nil { await Task.yield() }
        #expect(turn.consentCard == nil, "不摆卡")
        #expect(w.consent.value == AssistantConsent.granted)
        #expect(turn.draftCard?.draft.amount == 32, "押着的那一句在那一轮上接着办")
        #expect(writes.values.isEmpty, "往开拨直接记回同意，不写区")
    }

    // MARK: - ⑤ 第一次用掌柜的同意卡取显示用的那一区

    @Test func theFirstConsentCardInMainlandCarriesCnAndYesWritesIt() async throws {
        KeeperRegionStore.setTestOverride(storefront: "CHN", server: nil)
        defer { KeeperRegionStore.clearTestOverride() }
        let w = try F5World(consent: .undecided, deviceReady: false, steps: [f5StarbucksPropose()])
        w.conversation.entitledReader = { true }
        let writes = CNRecorder<KeeperRegion>()
        w.conversation.consentRegionWriter = { writes.append($0) }
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard)
        #expect(card.region == KeeperRegion.cn)
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        #expect(writes.values == [KeeperRegion.cn])
        #expect(turn.draftCard?.draft.amount == 32)
    }

    @Test func aCardOutsideMainlandWritesUs() async throws {
        KeeperRegionStore.setTestOverride(storefront: "GBR", server: nil)
        defer { KeeperRegionStore.clearTestOverride() }
        let w = try F5World(consent: .undecided, deviceReady: false, steps: [f5StarbucksPropose()])
        w.conversation.entitledReader = { true }
        let writes = CNRecorder<KeeperRegion>()
        w.conversation.consentRegionWriter = { writes.append($0) }
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard)
        #expect(card.region == KeeperRegion.us)
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        #expect(writes.values == [KeeperRegion.us], "写 us = 删掉区那个键（存储里一个新键都没有）")
    }

    // MARK: - 错误名（评测入口）

    @Test func theHeadlessErrorNameForARegionChange() {
        #expect(KeeperHeadlessRecorder.errorName(.consentRegionChanged(to: .cn)) == "consent_region_changed")
        #expect(KeeperHeadlessRecorder.errorName(.consentRegionChanged(to: .us)) == "consent_region_changed")
    }
}
