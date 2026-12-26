//
//  W14GateTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W14：闸「留给规则的那几支之外全交工具循环」+ 会话里联网时不再发抽取（RULINGS H4-104）
//
//  (e) 闸：原来走快路的普通记账句现在回 `.tools(.notKept)`；原来各种放手的理由照旧当标签报；留给规则的各支照旧交引擎。
//  (a) 会话：联网时一句话一次抽取都不发（真的 `ClaudeKeeperModel` 接脚本化传输，数请求的路线；替身数模型调用）。
//  (b) 会话：留给规则的那几支，规则接住时照旧当场答（不发请求、不问模型）。
//  (c) 会话：规则没接住 ⇒ 升级到工具循环、带 `cloudNoModel`（`onTrace` 里看得见）。
//  (d) 会话：没联网照旧走端侧模型（替身被问到）、一个请求都不发。
//  例句自己写的（不用真公司名、不用评测题）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W14GateTests {

    static let lexicon = KeeperBankLexicon(people: ["阿明", "Tom"], goals: ["日本机票"])
    static let facts = KeeperHandoff.Facts(lexicon: { Self.lexicon }, home: "GBP")

    // MARK: - (e) 闸

    /// 改前「交引擎 · plain」的句子（单句「东西 / 店 + 金额」、可带今天 / 昨天 / 前天）⇒ 现在交工具循环，理由 `notKept`。
    static let formerlyPlain = ["花店 18", "昨天面包 4.5", "前天打车 23", "bakery 6.20", "flowers 18 yesterday", "刚才那笔改成 23",
                                "洗衣机 3000 保两年", "火锅 200 元", "咖啡预算 100", "Coffee budget 100", "还买了水 3 块"]

    @Test(arguments: formerlyPlain)
    func formerlyPlainNowGoesToTheToolLoop(_ said: String) {
        #expect(KeeperHandoff.route(said, facts: Self.facts) == .tools(.notKept), "\(said) → \(KeeperHandoff.route(said, facts: Self.facts))")
        #expect(KeeperHandoff.Reason.notKept.rawValue == "notKept")
    }

    /// 原来放手的那几种照旧报原来的理由（只当标签；走的路一样）。
    static let labelled: [(String, KeeperHandoff.Reason)] = [
        ("给表姐转了 150", .direction), ("上周五面包 4", .date), ("面包 3 点 4.5", .time), ("拉面 ¥900", .currency),
        ("午饭 12，面包 3", .numbers), ("每斤 8 块的樱桃", .unitPrice), ("把面包改成 4.5", .correction), ("和小周吃饭 60", .person),
        ("面包算哪一类？", .question), ("买了个面包", .noAmount), ("AA，小周付的，我欠他 30", .phrase),
    ]

    @Test(arguments: labelled)
    func earlierHandOffReasonsAreStillReported(_ said: String, _ reason: KeeperHandoff.Reason) {
        #expect(KeeperHandoff.route(said, facts: Self.facts) == .tools(reason), "\(said) → \(KeeperHandoff.route(said, facts: Self.facts))")
    }

    /// 留给规则的那几支照旧交引擎。
    static let kept: [(String, KeeperHandoff.Keep)] = [
        ("撤销", .undo), ("帮我收摊", .closeDay), ("电力改成 900", .budget), ("Coffee limit 40", .budget), ("电力还剩多少", .budget),
        ("谁还欠我钱", .bank), ("日本机票还差多少", .bank), ("订阅到哪天", .subscription), ("My subscription", .subscription),
    ]

    @Test(arguments: kept)
    func keptBranchesStillGoToTheEngine(_ said: String, _ keep: KeeperHandoff.Keep) {
        #expect(KeeperHandoff.route(said, facts: Self.facts) == .engine(keep), "\(said)")
    }

    @Test func threadToolThreadAndNoteEditAreUnchanged() {
        let thread = KeeperHandoff.Facts(continuesThread: true, lexicon: { Self.lexicon }, home: "GBP")
        #expect(KeeperHandoff.route("上个月呢", facts: thread) == .engine(.thread))
        let card = KeeperHandoff.Facts(toolsHoldCard: true, lexicon: { Self.lexicon }, home: "GBP")
        #expect(KeeperHandoff.route("改成 35", facts: card) == .tools(.toolThread))
        #expect(KeeperHandoff.route("面包 4.5", facts: card) == .tools(.notKept))      // 改前 .engine(.plain)
        let recent = KeeperHandoff.Facts(lexicon: { Self.lexicon }, home: "GBP", hasRecentReceipt: { true })
        #expect(KeeperHandoff.route("刚才那笔备注写上 给表姐的", facts: recent) == .engine(.noteEdit))
        #expect(KeeperHandoff.route("刚才那笔备注写上 给表姐的", facts: Self.facts).handsOff)
        #expect(KeeperHandoff.route("   ") == .engine(.plain))                          // 空句：引擎回「说点什么」，不问模型
    }

    // MARK: - (a) 会话：联网时一次抽取都不发

    private func online(_ steps: [ScriptedAssistantTransport.Step], cloud: (any KeeperCloudModelPort)? = nil) throws -> F5World {
        let w = try F5World(consent: .granted, steps: steps, cloud: cloud)
        w.conversation.entitledReader = { true }
        return w
    }

    private static func proposeFlowers() -> ScriptedAssistantTransport.Step {
        ScriptedAssistantTransport.toolUse([(id: "w14p", name: "propose_receipt", input: ["amount": 18, "merchant": "花店", "shop": "买买"])])
    }

    @Test func aPlainLogSentenceGoesStraightToTheToolLoop() async throws {
        let w = try online([Self.proposeFlowers(), ScriptedAssistantTransport.text("摆好了。")])
        var gates: [KeeperHandoff.Decision?] = []
        var escalations: [String] = []
        w.conversation.onTrace = { trace in
            if case .gate(_, let d) = trace { gates.append(d) }
            if case .escalated(_, let r) = trace { escalations.append(r.rawValue) }
        }
        let turn = await w.submitOnly("花店 18")
        #expect(w.transport.requests.map(\.route) == [.tools])            // 真的 `ClaudeKeeperModel`：抽取那一跳一次都没发
        #expect(turn.draftCard?.draft.amount == 18)                         // 卡由工具摆
        #expect(gates == [.tools(.notKept)], "\(gates)")
        #expect(escalations.isEmpty)
    }

    @Test func noSentenceAsksTheCloudModel() async throws {
        let spy = F5SpyModel()
        let steps = (0..<6).map { ScriptedAssistantTransport.text("好的 \($0)。") }
        let w = try online(steps, cloud: spy)
        for said in ["面包 4.5", "这个月吃饭花了多少", "删掉昨天所有的面包店", "bakery 6.20", "撤销", "电力还剩多少"] {
            _ = await w.say(said)
        }
        #expect(spy.calls.isEmpty, "\(spy.calls)")
        #expect(w.transport.requests.allSatisfy { $0.route == .tools })
        #expect(w.transport.requests.count == 4)                            // 留给规则的两句（撤销、电力还剩多少）当场答
    }

    // MARK: - (b) 会话：留给规则的那几支照旧当场答

    @Test func keptBranchesAnswerOnTheSpotOnline() async throws {
        let spy = F5SpyModel()
        let w = try online([], cloud: spy)
        let power = await w.say("电力还剩多少")
        #expect(power.answerCard != nil || power.say?.text == KeeperCopy.noPower("zh-Hans"))   // 夹具这一期没设电力 ⇒ 规则照实说
        let bank = await w.say("谁还欠我钱")
        #expect(bank.answerCard != nil)
        let follow = await w.say("上个月呢")                              // 接钱庄答案（`thread`）
        #expect(follow.answerCard != nil)
        let undo = await w.say("撤销")
        #expect(undo.confirmCard != nil || undo.say != nil)
        let sub = await w.say("订阅到哪天")
        #expect(sub.say != nil)
        w.pointAt(MockupFixture.IDs.todayStarbucks)
        let note = await w.say("刚才那笔备注写上 给表姐带的")
        #expect(note.confirmCard != nil)
        #expect(w.transport.requests.isEmpty, "\(w.transport.requests.map(\.route))")
        #expect(spy.calls.isEmpty, "\(spy.calls)")
    }

    // MARK: - (c) 会话：留给规则的那一支规则没接住 ⇒ 升级 `cloudNoModel`、交工具循环

    /// 自然的句子里没找到能走到这一步的（`W14EngineGuardTests.keptBranchesNeverAskTheModelOnline` 的 61 句都被规则接住（57）或反问升级（4）），
    /// 所以先让引擎手里挂一问「记还是问」（`.full` 档、替身路由说不清 —— 联网时这一问本来出不来），再说「记一笔」：
    /// 闸认「接上一句」交引擎，引擎接住这一问要去记上一句，要问模型 ⇒ 联网那一档升级 `cloudNoModel`，整句交工具循环，替身一次没被问。
    @Test func aKeptSentenceTheRulesCannotFinishGoesToTheToolLoop() async throws {
        let spy = F5SpyModel(route: .unclear)
        let w = try online([ScriptedAssistantTransport.text("好，记哪一笔？")], cloud: spy)
        let held = await w.conversation.cloudEngine.reply("花店 18", context: w.context)       // `.full`：挂起「记还是问」
        #expect(held.escalation == .unclear)
        let callsBefore = spy.calls.count
        var gates: [KeeperHandoff.Decision?] = []
        var escalations: [KeeperEscalationReason] = []
        w.conversation.onTrace = { trace in
            if case .gate(_, let d) = trace { gates.append(d) }
            if case .escalated(_, let r) = trace { escalations.append(r) }
        }
        let turn = await w.say("记一笔")
        #expect(gates == [.engine(.thread)], "\(gates)")
        #expect(escalations == [.cloudNoModel], "\(escalations)")
        #expect(spy.calls.count == callsBefore, "\(spy.calls)")
        #expect(w.transport.requests.map(\.route) == [.tools])
        #expect(turn.say?.text == "好，记哪一笔？")
        #expect(turn.draftCard == nil)
    }

    // MARK: - (d) 没联网照旧

    @Test func offlineStillUsesTheOnDeviceModel() async throws {
        let w = try F5World(consent: .declined, deviceReady: true, steps: [])
        let turn = await w.say("花店 18")
        #expect(w.device.calls.contains("route:花店 18"), "\(w.device.calls)")
        #expect(turn.draftCard?.draft.amount == 18)
        #expect(w.transport.requests.isEmpty)
    }
}
