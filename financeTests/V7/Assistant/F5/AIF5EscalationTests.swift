//
//  AIF5EscalationTests.swift
//  financeTests · v7 AI 接口批 · F5 会话编排 —— 契约 §0.3「办不了的原因」七行，每行一条（两边各跑一遍：云端 / 端侧）
//
//  云端：掌柜办不了 ⇒ 升级到工具循环（假传输回一句答话，断言发出去的是 `tools` 路线、答句进了这一轮的 `say`）。
//  端侧：「这句要联网才答得了。」+「让掌柜联网」，三处例外照 RULINGS E2（unclear 照旧追问、elsewhere 留指路话再加钮、cutFeature 照旧一句）。
//  第一跳的答案用替身钉死（`F5SpyModel.route`），两边同一个答案，比的是会话编排怎么落。每条都断言库没变。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct AIF5EscalationTests {

    /// 同一句、同一个第一跳答案，云端一遍、端侧一遍。
    private func both(_ sentence: String, route: AssistantRoute? = nil, query: LedgerQuery? = nil, edit: LedgerEditRequest? = nil)
        async throws -> (cloud: KeeperChatTurn, cloudWorld: F5World, device: KeeperChatTurn, deviceWorld: F5World) {
        let r = try await cloudOnly(sentence, route: route, query: query, edit: edit)
        let d = try await deviceOnly(sentence, route: route, query: query, edit: edit)
        return (r.turn, r.world, d.turn, d.world)
    }

    /// 云端那一遍（同一个第一跳答案；断言库没变）。
    private func cloudOnly(_ sentence: String, route: AssistantRoute? = nil, query: LedgerQuery? = nil, edit: LedgerEditRequest? = nil)
        async throws -> (turn: KeeperChatTurn, world: F5World) {
        let cloudModel = F5SpyModel(route: route)
        cloudModel.query = query
        cloudModel.edit = edit
        let cloudWorld = try F5World(consent: .granted, steps: [ScriptedAssistantTransport.text("工具路线答的一句。")], cloud: cloudModel)
        let cloudBefore = cloudWorld.digest
        let cloud = await cloudWorld.say(sentence)
        #expect(cloudWorld.digest == cloudBefore)
        return (cloud, cloudWorld)
    }

    /// 端侧那一遍（断言库没变、一个请求都不发）。
    private func deviceOnly(_ sentence: String, route: AssistantRoute? = nil, query: LedgerQuery? = nil, edit: LedgerEditRequest? = nil)
        async throws -> (turn: KeeperChatTurn, world: F5World) {
        let deviceModel = F5SpyModel(route: route)
        deviceModel.query = query
        deviceModel.edit = edit
        let deviceWorld = try F5World(consent: .declined, deviceReady: true, steps: [], device: deviceModel)
        let deviceBefore = deviceWorld.digest
        let device = await deviceWorld.say(sentence)
        #expect(deviceWorld.digest == deviceBefore)
        #expect(deviceWorld.transport.requests.isEmpty)               // 端侧那一遍一个请求都不发
        return (device, deviceWorld)
    }

    /// 工具循环收到的就是用户那句话（开场 user 消息里有一块 text 正是它）。
    private func expectLoopHeard(_ sentence: String, _ w: F5World) {
        let blocks = w.transport.requests.first?.messages.last?["content"]?.arrayValue ?? []
        let heard = blocks.contains { $0["text"]?.stringValue == sentence }
        #expect(heard)
    }

    /// 云端那一遍升级了：发了一次 `tools` 路线的请求，工具循环那句答话进了 `say`。
    private func expectEscalated(_ turn: KeeperChatTurn, _ w: F5World) {
        #expect(w.transport.requests.count == 1)
        #expect(w.transport.requests.first?.route == .tools)
        #expect(turn.say?.text == "工具路线答的一句。")
        #expect(turn.needsCloudBlock == nil)
    }

    /// 端侧那一遍：「这句要联网才答得了。」+「让掌柜联网」（原来那句不留）。
    private func expectNeedsCloud(_ turn: KeeperChatTurn, _ sentence: String) {
        #expect(turn.say?.text == AssistantConsentCopy.needsCloud("zh-Hans"))
        #expect(turn.needsCloudBlock?.utterance == sentence)
        #expect(turn.blockNames == ["needsCloud"])
    }

    // MARK: teach

    @Test func teachEscalatesInTheCloudAndAsksToGoOnlineOnDevice() async throws {
        let r = try await both("这个怎么用", route: .verb(.teach))
        expectEscalated(r.cloud, r.cloudWorld)
        expectNeedsCloud(r.device, "这个怎么用")
    }

    // MARK: unclear（端侧照旧追问）

    @Test func unclearEscalatesInTheCloudAndStillAsksOnDevice() async throws {
        // 第四轮 W1b · WIN-028 二：联网时不带数的句子闸就交工具循环、到不了引擎 —— 这一条验的是「引擎说不清 ⇒ 升级、之后不留那一问」，
        // 所以两句都带一个数（原来是「星巴克」「记一笔」）。
        let r = try await both("星巴克 32", route: .unclear)
        expectEscalated(r.cloud, r.cloudWorld)
        let u = KeeperCopy.unclear("zh-Hans")
        #expect(r.device.say?.text == u.question)                      // 照旧追问「记还是问」+ 贴纸，不提示联网
        #expect(r.device.blockNames == ["picks"])
        #expect(r.device.needsCloudBlock == nil)
        // 云端升级之后引擎里不留这句的追问：下一句「记一笔」不会被当成「记还是问」的答案接走（又去问第一跳）。
        r.cloudWorld.transport.enqueue(ScriptedAssistantTransport.text("第二句。"))
        let next = await r.cloudWorld.say("记一笔 32")
        let spy = try #require(r.cloudWorld.conversation.cloudModel as? F5SpyModel)
        // 第四轮 W14（RULINGS H4-104）：联网时引擎不再问模型（改前断言「问的是这一句的第一跳」`route:记一笔 32`）——
        // 这一句直接交工具循环，⛔ 不是拿上一句「星巴克 32」去记。
        #expect(spy.calls.isEmpty)
        #expect(r.cloudWorld.transport.requests.map(\.route) == [.tools, .tools])
        #expect(next.say?.text == "第二句。")                              // 「又」是掌柜的禁词，会被滤掉
    }

    // MARK: outOfScope

    @Test func outOfScopeEscalatesInTheCloudAndAsksToGoOnlineOnDevice() async throws {
        let r = try await both("今天天气怎么样", route: .outOfScope)
        expectEscalated(r.cloud, r.cloudWorld)
        expectNeedsCloud(r.device, "今天天气怎么样")
    }

    // MARK: queryRefused

    @Test func refusedQueryEscalatesInTheCloudAndAsksToGoOnlineOnDevice() async throws {
        let r = try await both("一直以来比上期多多少", route: .verb(.query), query: LedgerQuery(aggregate: .delta, period: .allTime))
        expectEscalated(r.cloud, r.cloudWorld)
        expectNeedsCloud(r.device, "一直以来比上期多多少")
    }

    // MARK: elsewhere（端侧留着指路话，再加「让掌柜联网」）

    @Test func elsewhereEscalatesInTheCloudAndKeepsTheSignpostOnDevice() async throws {
        let r = try await both("每月房租 800")
        expectEscalated(r.cloud, r.cloudWorld)
        #expect(r.device.say?.text == KeeperCopy.elsewhere(.bills, "zh-Hans"))
        #expect(r.device.needsCloudBlock?.utterance == "每月房租 800")
    }

    // MARK: cutFeature（端侧照旧一句，不提示联网）

    @Test func cutFeatureEscalatesInTheCloudAndStaysOneLineOnDevice() async throws {
        let r = try await both("开 App 锁")
        expectEscalated(r.cloud, r.cloudWorld)
        #expect(r.device.say?.text == KeeperCopy.cutFeature("zh-Hans"))
        #expect(r.device.needsCloudBlock == nil)
        #expect(r.device.blocks.isEmpty)
    }

    // MARK: editRefused / editNoMatch（总控 11-11 裁定补的两处：云端升级；端侧原句留着，下面加「让掌柜联网」）

    /// 「改」那一跳读成「换店但没说换到哪」⇒ 1.0 批量改不支持 ⇒「这个改不了」。
    private let refusedSentence = "把这个月所有 Tesco 都改一改"
    private var refusedEdit: LedgerEditRequest { LedgerEditRequest(action: .recategorize, period: .thisPeriod, merchant: "Tesco") }
    /// 「改」那一跳读成「删掉这个月某家没来过的店的」⇒ 一张都没对上。
    private let noMatchSentence = "把这个月所有无名小馆的都删了"
    private var noMatchEdit: LedgerEditRequest { LedgerEditRequest(action: .delete, period: .thisPeriod, merchant: "无名小馆") }

    @Test func refusedEditEscalatesInTheCloud() async throws {
        let r = try await cloudOnly(refusedSentence, route: .verb(.edit), edit: refusedEdit)
        expectEscalated(r.turn, r.world)
        expectLoopHeard(refusedSentence, r.world)
    }

    @Test func noMatchEditEscalatesInTheCloud() async throws {
        let r = try await cloudOnly(noMatchSentence, route: .verb(.edit), edit: noMatchEdit)
        expectEscalated(r.turn, r.world)
        expectLoopHeard(noMatchSentence, r.world)
    }

    @Test func refusedEditKeepsTheLineAndAddsTheButtonOnDevice() async throws {
        let d = try await deviceOnly(refusedSentence, route: .verb(.edit), edit: refusedEdit)
        #expect(d.turn.say?.text == KeeperCopy.editRefusal("zh-Hans"))     // 原句还在
        #expect(d.turn.needsCloudBlock?.utterance == refusedSentence)       // 多了「让掌柜联网」
        #expect(d.turn.blockNames == ["needsCloud"])
    }

    @Test func noMatchEditKeepsTheLineAndAddsTheButtonOnDevice() async throws {
        let d = try await deviceOnly(noMatchSentence, route: .verb(.edit), edit: noMatchEdit)
        #expect(d.turn.say?.text == "按你说的一张都没对上。")
        #expect(d.turn.needsCloudBlock?.utterance == noMatchSentence)
        #expect(d.turn.blockNames == ["needsCloud"])
    }

    // MARK: modelUnavailable（云端不会出现；端侧 =「要联网」+ 钮）

    @Test func modelUnavailableOnlyHappensOnTheDevice() async throws {
        // 云端：手机没有 Apple 智能也不影响，「星巴克 32」照常出草稿卡（第四轮 W14 起由工具循环摆，不走抽取；卡停着等按，用 `submitOnly`）。
        let cloud = try F5World(consent: .granted, deviceReady: false, steps: [f5StarbucksPropose()])
        let cloudTurn = await cloud.submitOnly("星巴克 32")
        #expect(cloudTurn.draftCard != nil)
        #expect(cloud.transport.requests.map(\.route) == [.tools])
        // 端侧：模型没就绪，要模型的那一跳 ⇒「这句要联网才答得了。」+「让掌柜联网」。
        let device = try F5World(consent: .declined, deviceReady: false, steps: [])
        let before = device.digest
        let deviceTurn = await device.say("星巴克 32")
        expectNeedsCloud(deviceTurn, "星巴克 32")
        #expect(device.digest == before)
        #expect(device.transport.requests.isEmpty)
    }
}
