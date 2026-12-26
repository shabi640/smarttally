//
//  W14SubscriptionAskTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W14 第四件：联网时订阅问句同钱庄 —— 整句等于 App 印出来的问法才留给规则（RULINGS H4-105，总控转述）
//
//  ① 印出来的订阅问法从印它的那一处取（聊天空页例句 `KeeperFormat.exampleRows`），今天是「订阅到哪天」/ "My subscription"；
//  ② 闸：印出来的原样问法（去首尾空白与句末标点、不计大小写）留给规则；订阅规则认得的别的问法联网时交工具循环；
//  ③ 会话：联网时印出来的那一句由规则当场答、不发请求；别的订阅问句交工具循环；
//  ④ 没联网：订阅问句照旧全由规则答（一个请求都不发、端侧模型一次不问）；`KeeperSubscriptionRules` 本身认什么、答什么一个字不变。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W14SubscriptionAskTests {

    // MARK: - ① 印出来的问法

    @Test func printedSubscriptionAsksComeFromTheEmptyStateExamples() {
        #expect(KeeperHandoff.subscriptionExamples("zh-Hans") == ["订阅到哪天"])
        #expect(KeeperHandoff.subscriptionExamples("en") == ["My subscription"])
    }

    // MARK: - ② 闸

    static let printed = ["订阅到哪天", "订阅到哪天？", " 订阅到哪天。", "My subscription", "my subscription", "My subscription?"]

    @Test(arguments: printed)
    func printedAsksStayWithTheRules(_ said: String) {
        #expect(KeeperHandoff.route(said) == .engine(.subscription), "\(said) → \(KeeperHandoff.route(said))")
    }

    /// 订阅规则认得（没联网时它答）、但不是印出来的原样问法 ⇒ 联网时交工具循环（改前 `.engine(.subscription)`）。
    static let notPrinted = ["怎么订阅", "怎么取消订阅", "我有个优惠码", "When does my subscription renew?", "How do I cancel my subscription",
                             "订阅到哪天了", "我的订阅到哪天", "my subscription status"]

    @Test(arguments: notPrinted)
    func otherSubscriptionAsksGoToTheToolLoopOnline(_ said: String) {
        let d = KeeperHandoff.route(said)
        #expect(d.handsOff, "\(said) → \(d)")
    }

    @Test func theSubscriptionRulesStillRecogniseThem() {
        // 订阅规则本身一个字没动：这几句它照旧认得（没联网时由它答）。
        #expect(KeeperSubscriptionRules.ask("订阅到哪天") == .status)
        #expect(KeeperSubscriptionRules.ask("My subscription") == .status)
        #expect(KeeperSubscriptionRules.ask("怎么取消订阅") == .cancel)
        #expect(KeeperSubscriptionRules.ask("我有个优惠码") == .promoCode)
        #expect(KeeperSubscriptionRules.ask("怎么订阅") != nil)
    }

    // MARK: - ③ 会话（联网）

    @Test func onlineThePrintedAskIsAnsweredOnTheSpotAndTheRestGoToTheToolLoop() async throws {
        let spy = F5SpyModel()
        let w = try F5World(consent: .granted, deviceReady: false,
                            steps: [ScriptedAssistantTransport.text("工具循环答的一句。"), ScriptedAssistantTransport.text("工具循环又答一句。")],
                            cloud: spy)
        w.conversation.entitledReader = { true }
        w.conversation.cloudEngine.subscriptionReader = { SubscriptionFixture.active.snapshot }
        let printed = await w.say("订阅到哪天")
        #expect(printed.say?.text.hasPrefix("订阅中") == true, "\(String(describing: printed.say))")
        #expect(printed.blockNames == ["gostrip"])
        #expect(w.transport.requests.isEmpty)
        let cancel = await w.say("怎么取消订阅")
        #expect(cancel.say?.text == "工具循环答的一句。")
        #expect(cancel.blockNames.contains("gostrip") == false)
        let code = await w.say("我有个优惠码")
        #expect(code.say?.text != nil)
        #expect(w.transport.requests.map(\.route) == [.tools, .tools])
        #expect(spy.calls.isEmpty)
    }

    // MARK: - ④ 没联网：照旧全由规则答

    @Test(arguments: [true, false])
    func offlineEveryRecognisedAskIsStillAnsweredByTheRules(deviceReady: Bool) async throws {
        let w = try F5World(consent: .declined, deviceReady: deviceReady, steps: [])
        w.conversation.deviceEngine.subscriptionReader = { SubscriptionFixture.active.snapshot }
        for said in ["订阅到哪天", "怎么取消订阅", "我有个优惠码", "怎么订阅", "把 Netflix 的订阅取消"] {
            let turn = await w.say(said)
            #expect(turn.blockNames.contains("gostrip"), "\(said) → \(turn.blockNames) \(String(describing: turn.say))")
            #expect(turn.needsCloudBlock == nil, "\(said)")
        }
        #expect(w.transport.requests.isEmpty)
        #expect(w.device.calls.isEmpty)
    }

    @Test func offlineEnglishToo() async throws {
        let w = try F5World(lang: "en", consent: .declined, deviceReady: false, steps: [])
        w.conversation.deviceEngine.subscriptionReader = { SubscriptionFixture.active.snapshot }
        for said in ["My subscription", "When does my subscription renew?", "How do I cancel my subscription"] {
            let turn = await w.say(said)
            #expect(turn.blockNames.contains("gostrip"), "\(said) → \(turn.blockNames)")
        }
        #expect(w.transport.requests.isEmpty)
    }
}
