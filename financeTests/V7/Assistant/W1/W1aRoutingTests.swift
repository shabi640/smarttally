//
//  W1aRoutingTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W1a：联网时一句话落在哪条路（UNITS W1a 第 6 条）
//
//  例句：清单 A1 那张表（拆到每一句）、A2、B5、B2，加 RULINGS H1-78「留给规则的那一小撮」对照句（`W1aCorpus`）。
//  联网 = 同意 + 订阅着；云端那只模型是只跑 1.0 规则层的替身（`F5SpyModel`），传输脚本是空的 —— 只看第一跳落在哪（规则 / 抽取 / 工具循环），
//  工具循环之后模型怎么办不归 W1a 验。W1a 之前这张表的「现在」那一列见 docs/v7/ai/W1a-NOTES.md（例句表 baseline）。
//  另钉：B2（被放手的句子不再先发一次抽取，用真的 `ClaudeKeeperModel` 数请求）、交给工具循环之后「上个月呢」不再接到引擎更早那一问上。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W1aRoutingTests {

    /// 改完之后每一句联网时的第一跳（编号同 `W1aCorpus`）。
    /// 第四轮 W14（RULINGS H4-104「只砍抽取快路」）：联网时不再有「抽取」「抽取→工具循环」两档 —— 留给规则的那几支之外一律直接交工具循环。
    /// 改前（W1b 之后）落「抽取」的：A1-25 / A1-28 / B5-2 / K-18 / K-19 / K-20 / K-22 / K-23；落「抽取→工具循环」的：A1-24 / B5-1。
    /// 改前落「规则」、现在交工具循环的：K-21「改成 35」、K-27「这个贴报销」、K-28「是昨天的」（上一句「星巴克 32」改前由引擎出了草稿卡、这一句接它；
    /// 现在上一句交了工具循环（空脚本 ⇒ 连不上、没有卡），这一句照放手的条件走）。
    static let expected: [String: W1aPath] = {
        var out: [String: W1aPath] = [:]
        for c in W1aCorpus.all { out[c.id] = .tools }
        // 留给规则的那一小撮：撤销、收摊、电力 / 额度的精确句式、钱庄印出来的原样问句、订阅问句（RULINGS H1-78 / H4-100 / H4-104）。
        for i in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 13, 14, 15] { out[String(format: "K-%02d", i)] = .rules }
        // K-16「怎么取消订阅」：W14 第四件（RULINGS H4-105）起订阅同钱庄、只留印出来的那一句（「订阅到哪天」= K-15）⇒ 交工具循环（改前 .rules）。
        return out
    }()

    @Test(arguments: W1aCorpus.all)
    func onlineLandsOnTheRightPath(_ c: W1aCase) async throws {
        let run = try await W1aHarness.cloud(c)
        #expect(run.path == Self.expected[c.id], "\(c.id) \(c.said) → \(run.path?.rawValue ?? "?") · \(run.summary)")
    }

    @Test(arguments: W1aCorpus.all)
    func offlineNeverTouchesTheNetwork(_ c: W1aCase) async throws {
        let run = try await W1aHarness.device(c)
        #expect(run.world.transport.requests.isEmpty, "\(c.id) \(c.said)")
    }

    // MARK: - B2：被放手的句子不再先白跑一次抽取

    @Test func handedOffSentencesSkipTheExtractionHop() async throws {
        for said in ["怎么设置预算", "给妈妈转了 200", "10 月花了多少", "Tesco 12.40 on the 8th"] {
            let w = try F5World(consent: .granted, steps: [ScriptedAssistantTransport.text("好。")])
            w.conversation.entitledReader = { true }
            let turn = await w.say(said)
            #expect(w.transport.requests.map(\.route) == [.tools], "\(said)")     // 真的 `ClaudeKeeperModel`：抽取那一跳一次都没发
            #expect(turn.say?.text == "好。", "\(said)")
        }
    }

    /// 第四轮 W14：单句「商户 + 金额」也不再先发抽取（改前 `[.extract]`、由引擎出草稿卡）—— 直接交工具循环，卡由工具摆。
    @Test func merchantAndAmountNowGoesStraightToTheToolLoop() async throws {
        let w = try F5World(consent: .granted, steps: [ScriptedAssistantTransport.toolUse([(id: "p1", name: "propose_receipt",
                                                                                              input: ["amount": 32, "merchant": "星巴克", "shop": "咖啡"])])])
        w.conversation.entitledReader = { true }
        let turn = await w.submitOnly("星巴克 32")
        #expect(w.transport.requests.map(\.route) == [.tools])
        #expect(turn.draftCard?.draft.amount == 32)
    }

    // MARK: - 交给工具循环之后，引擎的「上一问」作废

    @Test func afterAToolTurnLastMonthNoLongerFollowsAnOlderBankAnswer() async throws {
        let w = try F5World(consent: .granted, steps: [ScriptedAssistantTransport.text("这个月咖啡 £42。"),
                                                        ScriptedAssistantTransport.text("上个月咖啡 £38。")],
                            cloud: F5SpyModel())
        w.conversation.entitledReader = { true }
        let bank = await w.say("谁还欠我钱")                     // 钱庄的原样问句（App 印出来的那一句，用户 11-14 定）：规则答
        #expect(bank.answerCard != nil)
        #expect(w.transport.requests.isEmpty)
        _ = await w.say("这个月咖啡花了多少")                     // 问句：交工具循环
        let follow = await w.say("上个月呢")                      // 接的是工具循环那一问 ⇒ 也交工具循环，⛔ 不再答「别人欠我 · 10 月」
        #expect(w.transport.requests.map(\.route) == [.tools, .tools])
        #expect(follow.answerCard == nil)
        #expect(follow.say?.text == "上个月咖啡 £38。")
    }

    /// 改前：引擎出的草稿卡挂着时「这个贴报销」接那张草稿（引擎打补丁）。第四轮 W14 起联网时草稿卡都由工具循环摆，
    /// 接那张卡的话交回工具循环（模型手里有那张卡），⛔ 不交引擎、不问模型。
    @Test func aHeldToolCardTakesItsFollowUpsInTheToolLoop() async throws {
        let spy = F5SpyModel()
        let w = try F5World(consent: .granted,
                            steps: [ScriptedAssistantTransport.toolUse([(id: "p1", name: "propose_receipt",
                                                                          input: ["amount": 32, "merchant": "星巴克", "shop": "咖啡"])]),
                                    ScriptedAssistantTransport.text("摆好了。"),
                                    ScriptedAssistantTransport.text("好，贴上报销。")],
                            cloud: spy)
        w.conversation.entitledReader = { true }
        let first = await w.submitOnly("星巴克 32")
        #expect(first.draftCard?.draft.amount == 32)
        let claim = await w.say("这个贴报销")
        #expect(spy.calls.isEmpty)
        #expect(w.transport.requests.map(\.route) == [.tools, .tools, .tools])
        #expect(claim.confirmCard == nil)
        #expect(claim.say?.text == "好，贴上报销。")
    }
}
