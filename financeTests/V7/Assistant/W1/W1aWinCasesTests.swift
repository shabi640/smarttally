//
//  W1aWinCasesTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W1a：对方（WIN）给的 52 句联网时落在哪 + 仍走抽取的那一批
//
//  例句原字照抄 `docs/v7/ai/win/win-routing-expectations-20261113.json`（集成 worktree，总控 11-13 转来；`W1aCorpus.win`）。
//  对方每句的 `route_when_online` 是他按清单 A1 改法写的建议，⛔ 不是这里的期望：下面 `expected` 是 W1a 实际的分法，
//  和对方不一样的每一句在 docs/v7/ai/W1a-NOTES.md 第 11 节列了理由（`differsFromWin` 是那几句的编号，单测钉着「不一样的就是这几句」）。
//  第 49 句（引擎 / 工具循环刚问过「还给谁的？」）与第 52 句（工具路线刚摆了一张草稿卡）要脚本化的上游，各写一条。
//  另：`W1aCorpus.extracting`（W1a 改完后联网时仍然先走抽取的那一批，交付说明第 12 节）—— 第四轮 W14（RULINGS H4-104）起每一句的第一跳都是工具循环。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W1aWinCasesTests {

    /// 每一句联网时的第一跳（编号 = 对方的 n）。
    /// 第四轮 W14（RULINGS H4-104「只砍抽取快路」）：51 句全部直接交工具循环。改前（W1b 之后）落「抽取」的 W-25 / W-46 / W-47 / W-50 / W-51、
    /// 落「抽取→工具循环」的 W-38 / W-42 都改成工具循环。
    static let expected: [String: W1aPath] = {
        var out: [String: W1aPath] = [:]
        for i in 1...51 { out[String(format: "W-%02d", i)] = .tools }
        return out
    }()

    /// 和对方 `route_when_online` 不一样的几句（对方建议「规则」或「抽取」、现在都走工具循环的）。
    /// W14 之前是 W-13 / W-18 / W-25 / W-38 / W-42 / W-49（W1a-NOTES 第 11 节、W1b-NOTES 第 6 节）。
    static let differsFromWin: Set<String> = ["W-13", "W-18", "W-38", "W-46", "W-47", "W-49", "W-50", "W-51"]

    /// 对方 `route_when_online` 那一格（照原字换成这里的四档；「…也可以」的几种都算）。
    static let winSuggests: [String: Set<W1aPath>] = {
        var out: [String: Set<W1aPath>] = [:]
        for i in 1...52 { out[String(format: "W-%02d", i)] = [.tools] }
        out["W-13"] = [.rules]
        out["W-16"] = [.tools, .rules]                 // 工具路线；规则改对了也可以
        out["W-17"] = [.tools, .rules]
        out["W-18"] = [.extract]
        out["W-19"] = [.extract, .tools]               // 抽取或工具路线
        out["W-38"] = [.extract]
        out["W-42"] = [.rules, .extract, .tools]       // 规则或抽取，工具路线也可以
        out["W-46"] = [.extract]
        out["W-47"] = [.extract]
        out["W-49"] = [.rules]
        out["W-50"] = [.extract]
        out["W-51"] = [.extract]
        return out
    }()

    @Test func theSentencesThatDifferFromTheirSuggestionAreExactlyTheListedOnes() {
        let differ = Set(Self.expected.compactMap { id, path in Self.winSuggests[id]?.contains(path) == false ? id : nil })
        #expect(differ == Self.differsFromWin)
    }

    @Test(arguments: W1aCorpus.win)
    func onlineLandsWhereW1aRoutesIt(_ c: W1aCase) async throws {
        let run = try await W1aHarness.cloud(c)
        #expect(run.path == Self.expected[c.id], "\(c.id) \(c.said) → \(run.path?.rawValue ?? "?") · \(run.summary)")
    }

    /// 第 49 句：工具循环刚用 `ask_choice` 问过「还给谁的？」（联网时「还了 200」带方向词，先交了工具循环）——「算了」不是贴纸上的字，
    /// 也直接交回工具循环（模型手里有那一问），⛔ 不先过抽取、不交引擎。
    @Test func cancelAfterTheToolLoopAskedGoesBackToTheToolLoop() async throws {
        let spy = F5SpyModel()
        let w = try F5World(consent: .granted,
                            steps: [ScriptedAssistantTransport.toolUse([(id: "c1", name: "ask_choice",
                                                                          input: ["question": "还给谁的？", "options": ["小王", "小赵"]])]),
                                    ScriptedAssistantTransport.text("好，不记了。")],
                            cloud: spy)
        w.conversation.entitledReader = { true }
        _ = await w.say("还了 200")
        #expect(w.conversation.toolLoop.pendingChoice != nil)
        let turn = await w.say("算了")
        #expect(spy.calls.isEmpty)                                       // 抽取那一跳一次都没调
        #expect(w.transport.requests.map(\.route) == [.tools, .tools])
        #expect(turn.say?.text == "好，不记了。")
        #expect(turn.draftCard == nil)
    }

    /// 第 52 句：工具路线刚摆了一张草稿卡（「AA，小李付的，我欠他 24」），用户说「那张是昨天的」—— 交回工具循环（模型手里有那张卡）；
    /// ⛔ 不交引擎（引擎不知道那张卡：它的「刚才那笔改日子」会去改最近写下的那一张）。
    @Test func correctingTheToolLoopsCardGoesBackToTheToolLoop() async throws {
        let spy = F5SpyModel()
        let w = try F5World(consent: .granted,
                            steps: [ScriptedAssistantTransport.toolUse([(id: "p1", name: "propose_receipt",
                                                                          input: ["amount": 24, "merchant": "Nando's", "shop": "吃饭",
                                                                                  "aa": ["paid_by": "小李", "amount_is": "mine"]])]),
                                    ScriptedAssistantTransport.text("摆好了，你看一眼再按。"),
                                    ScriptedAssistantTransport.text("好，那张改成昨天。")],
                            cloud: spy)
        w.conversation.entitledReader = { true }
        w.pointAt(MockupFixture.IDs.todayStarbucks)                     // 引擎的「刚才那笔」指着另一张 —— 交给引擎就会改错
        let first = await w.submitOnly("AA，小李付的，我欠他 24")
        let card = try #require(first.draftCard)
        #expect(card.state == .pending)
        let before = w.digest
        let second = await w.say("那张是昨天的")
        await w.settle()
        #expect(spy.calls.isEmpty)
        #expect(w.transport.requests.map(\.route) == [.tools, .tools, .tools])
        #expect(second.confirmCard == nil)                              // 引擎的改日子确认小票没摆出来
        #expect(second.say?.text == "好，那张改成昨天。")
        #expect(w.digest == before)
        let last = w.transport.requests.last?.messages.last?.rendered() ?? ""
        #expect(last.contains("那张是昨天的"))
        // W1a 之前这一句交引擎（默认那套规则）：「刚才那张改日子」接住，改的是最近写下的那一张（今天那张星巴克）—— 不是那张卡。
        let old = await w.conversation.cloudEngine.reply("那张是昨天的", context: w.context)
        if case .proposal(let p) = old.outcome, case .edit(let id, _) = p.kind {
            #expect(id == MockupFixture.IDs.todayStarbucks)
        } else {
            Issue.record("W1a 之前的引擎对这一句的回法变了：\(old.outcome.shape)")
        }
    }

    // MARK: - 改前「联网时仍然先走抽取」的那一批（W1a 交付说明第 12 节）

    /// 第四轮 W14：这一批现在一句都不走抽取，第一跳就是工具循环（闸的理由多半是 `notKept`）。
    @Test(arguments: W1aCorpus.extracting)
    func theseNowGoStraightToTheToolLoop(_ c: W1aCase) async throws {
        let run = try await W1aHarness.cloud(c)
        #expect(run.path == .tools, "\(c.id) \(c.said) → \(run.path?.rawValue ?? "?") · \(run.summary)")
        #expect(KeeperHandoff.route(c.said).handsOff, "\(c.id) \(c.said)")
    }
}
