//
//  AISmoke2DebugScriptTests.swift
//  financeTests · v7 AI 接口批 · SMOKE2 调试口子（`AssistantDebugScript`）的单测
//
//  证明三件事（任务书 docs/v7/ai/SMOKE2-BRIEF.md「跑法」末条）：
//  ① 没有那个环境变量时 `wire` 用的是真的 `RelayTransport`；② 不是夹具模式时口子不生效；③ 脚本 JSON 坏了时不崩、落「现在连不上」。
//  另外钉住口子自己的规矩：回复走 `RelayWire.response(from:)`、错误走 `RelayWire.error`、同意闸挡下的不取脚本、路线错位按 `malformed` 落。
//  最后一组：界面冒烟里每条路的那一句，配上抽取那一跳的脚本回复，在同一套会话编排里确实升级到了带工具的那条路（不然界面上的脚本会错位）。
//  ⛔ 不连网络、不出现任何 key、不跑真 Claude。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct AISmoke2DebugScriptTests {

    // MARK: 脚本样本（上游原样的 message JSON）

    static func message(_ content: String, stop: String) -> String {
        """
        {"id":"msg_smoke2","type":"message","role":"assistant","model":"claude-haiku-5-5","content":\(content),\
        "stop_reason":"\(stop)","stop_sequence":null,"usage":{"input_tokens":900,"cache_creation_input_tokens":0,\
        "cache_read_input_tokens":0,"output_tokens":120}}
        """
    }

    static func textMessage(_ text: String) -> String {
        message(#"[{"type":"text","text":"\#(text)"}]"#, stop: "end_turn")
    }

    /// 抽取那一跳：一份完整的抽取结果（verb = teach，其余全空）当 text 块。
    static var teachExtraction: String {
        let json = f5Extraction(verb: "teach").rendered()
        let escaped = AssistantJSON.string(json).rendered()       // 当 JSON 串嵌进 text 块
        return message(#"[{"type":"thinking","thinking":"","signature":"c21va2Uy"},{"type":"text","text":\#(escaped)}]"#, stop: "end_turn")
    }

    static func script(_ steps: [String]) -> String { #"{"steps":["# + steps.joined(separator: ",") + "]}" }

    static func step(_ route: String, message: String) -> String { #"{"route":"\#(route)","message":\#(message)}"# }

    static func step(_ route: String, status: Int, code: String) -> String {
        #"{"route":"\#(route)","error":{"status":\#(status),"code":"\#(code)"}}"#
    }

    static let allowAll: @Sendable () -> Bool = { true }

    static func request(_ route: AssistantCloudRequest.Route) -> AssistantCloudRequest {
        AssistantCloudRequest(route: route, system: [], messages: [["role": "user", "content": [["type": "text", "text": "x"]]]])
    }

    // MARK: ① ② 什么时候用真的 RelayTransport

    @Test func withoutTheEnvironmentVariableWireKeepsTheRealRelay() {
        let picked = AssistantDebugScript.transport(or: RelayTransport(allowed: Self.allowAll), allowed: Self.allowAll,
                                                    environment: [:], mockupFixture: true, showsLabel: false)
        #expect(picked is RelayTransport)
        let empty = AssistantDebugScript.transport(or: RelayTransport(allowed: Self.allowAll), allowed: Self.allowAll,
                                                   environment: [AssistantDebugScript.environmentKey: ""], mockupFixture: true,
                                                   showsLabel: false)
        #expect(empty is RelayTransport)
    }

    @Test func outsideTheMockupFixtureTheScriptIsIgnored() {
        let env = [AssistantDebugScript.environmentKey: Self.script([Self.step("tools", message: Self.textMessage("hi"))])]
        let picked = AssistantDebugScript.transport(or: RelayTransport(allowed: Self.allowAll), allowed: Self.allowAll,
                                                    environment: env, mockupFixture: false, showsLabel: false)
        #expect(picked is RelayTransport)
        let fixture = AssistantDebugScript.transport(or: RelayTransport(allowed: Self.allowAll), allowed: Self.allowAll,
                                                     environment: env, mockupFixture: true, showsLabel: false)
        #expect(fixture is AssistantDebugScriptTransport)
    }

    // MARK: 回放走真的解码器、同意闸、路线核对

    @Test func repliesGoThroughTheRelayDecoderAndErrorsThroughTheRelayErrorTable() async throws {
        let raw = Self.script([Self.step("tools", message: Self.textMessage("第一句")),
                               Self.step("tools", status: 504, code: "upstream_timeout"),
                               Self.step("tools", status: 429, code: "quota_requests_exceeded")])
        let t = AssistantDebugScriptTransport(script: AssistantDebugScript.parse(raw), allowed: Self.allowAll)
        #expect(t.tally.left == 3)
        let reply = try await t.send(Self.request(.tools))
        #expect(reply.text == "第一句")
        #expect(reply.stopReason == .endTurn)
        #expect(reply.usage.inputTokens == 900)
        await #expect(throws: AssistantTransportError.offline) { try await t.send(Self.request(.tools)) }
        await #expect(throws: AssistantTransportError.quotaExceeded(retryAfter: nil)) { try await t.send(Self.request(.tools)) }
        // 脚本用完了还在要：malformed，不多取。
        await #expect(throws: AssistantTransportError.malformed) { try await t.send(Self.request(.tools)) }
        let tally = t.tally
        #expect(tally.taken == 3)
        #expect(tally.asked == 4)
        #expect(tally.left == 0)
        #expect(tally.tools == 4)
    }

    @Test func aWithdrawnConsentTakesNoStep() async throws {
        let box = ConsentBox()
        let t = AssistantDebugScriptTransport(script: AssistantDebugScript.parse(Self.script([Self.step("tools", message: Self.textMessage("a"))])),
                                              allowed: { box.value })
        box.value = false
        await #expect(throws: AssistantTransportError.consentWithdrawn) { try await t.send(Self.request(.tools)) }
        #expect(t.tally.taken == 0)
        #expect(t.tally.blocked == 1)
        #expect(t.tally.left == 1)
        #expect(t.requests.isEmpty)
        box.value = true
        _ = try await t.send(Self.request(.tools))
        #expect(t.tally.taken == 1)
    }

    @Test func aStepTakenByTheWrongRouteIsCountedAndLandsAsMalformed() async throws {
        let raw = Self.script([Self.step("tools", message: Self.textMessage("a")), Self.step("tools", message: Self.textMessage("b"))])
        let t = AssistantDebugScriptTransport(script: AssistantDebugScript.parse(raw), allowed: Self.allowAll)
        await #expect(throws: AssistantTransportError.malformed) { try await t.send(Self.request(.extract)) }
        #expect(t.tally.mismatched == 1)
        #expect(t.tally.taken == 1)
        #expect(t.tally.extract == 1)
        let next = try await t.send(Self.request(.tools))
        #expect(next.text == "b")
    }

    // MARK: ③ 坏脚本

    @Test(arguments: ["{not json", #"{"steps":[{"route":"tools"}]}"#, #"{"steps":[{"route":"elsewhere","message":{}}]}"#,
                      #"{"steps":[{"message":{"content":"x"}}]}"#, #"{"nosteps":[]}"#])
    func aBrokenScriptNeverCrashesAndAlwaysFails(_ raw: String) async throws {
        let script = AssistantDebugScript.parse(raw)
        guard case .broken = script else {
            Issue.record("这份脚本应当算坏的")
            return
        }
        let t = AssistantDebugScriptTransport(script: script, allowed: Self.allowAll)
        await #expect(throws: AssistantTransportError.malformed) { try await t.send(Self.request(.extract)) }
        #expect(t.tally.broken != nil)
        #expect(t.tally.taken == 0)
    }

    @Test func aBrokenScriptLandsAsCannotConnectInTheChat() async throws {
        let w = try Smoke2World(raw: "{not json")
        let before = w.digest
        let turn = await w.say("帮我看看最近钱都花哪了")
        #expect(turn.say?.text == AssistantConsentCopy.offline("zh-Hans"))
        #expect(turn.hasRetry)
        #expect(w.digest == before)
    }

    // 「界面冒烟那几句先过抽取（teach）再升级」那一条（`theSmokeSentencesEscalateToTheToolLoop`）第四轮 W1b 删了：界面冒烟里原来先过抽取的三句
    // （C1 / C3 / C4 的第一句）都不带数，WIN-028 · 二之后闸直接交工具循环（并进下面 `handedOff`）；界面冒烟里已经没有「先抽取、抽取读成 teach、再升级」的句子了。
    // 换成带一个数的同样说法试过：抽取读成 teach 时 1.0 照原话读出金额、引擎摆草稿（不升级）—— 那不是界面冒烟走的路，没留。

    /// 第四轮 W1a（RULINGS H1-78）：放手的闸直接交工具循环的那几句 —— 一次抽取都不发（原来先过一次抽取再升级，清单 B2）。
    @Test(arguments: Smoke2Sentences.handedOff)
    func theHandedOffSmokeSentencesGoStraightToTheToolLoop(_ sentence: String) async throws {
        let w = try Smoke2World(raw: Self.script([Self.step("tools", message: Self.textMessage("工具路线答的一句。"))]))
        let turn = await w.say(sentence)
        let tally = w.transport.tally
        if tally.extract != 0 || tally.tools != 1 || tally.mismatched != 0 || turn.say?.text != "工具路线答的一句。" {
            Issue.record("「\(sentence)」没直接走 tools：\(tally.line) say=\(turn.say?.text ?? "-") blocks=\(turn.blockNames)")
        }
    }

    /// 规则就认得的句子：不发任何请求（界面冒烟里「撤销」与「咖啡额度改成 150」两句的对照）。
    @Test(arguments: Smoke2Sentences.rulesOnly)
    func theRuleSentencesSendNothing(_ sentence: String) async throws {
        let w = try Smoke2World(raw: Self.script([Self.step("extract", message: Self.teachExtraction)]))
        let turn = await w.say(sentence)
        if w.transport.tally.asked != 0 {
            Issue.record("「\(sentence)」不该发请求：\(w.transport.tally.line) say=\(turn.say?.text ?? "-") blocks=\(turn.blockNames)")
        }
    }
}

/// 界面冒烟（`AICloudPathSmokeUITests`）里各条路说的那一句。
/// 第四轮 W1a（RULINGS H1-78）拆成两组：先过抽取再升级的（`escalating`）、放手的闸直接交工具循环的（`handedOff`：带「每个月」「最近」
/// 这类时段、带「收回」这类方向词）。原来的 `answeredAfterExtract`（「今年的 Tesco 都列出来」抽取回来之后规则层就答了）现在带「今年」，
/// 也直接交工具循环，并进 `handedOff`。
/// 第四轮 W1b（WIN-028 · 二：一个像钱的数都没有 ⇒ 交工具循环）：界面冒烟 C1 / C3 / C4 的第一句「把 Tesco 的小票都翻出来」「早上那杯燕麦拿铁帮我记上」
/// 「帮我记一下昨天那顿饭」不带数，也直接交工具循环、并进 `handedOff`（界面冒烟那边同样去掉了 extractTeach）；原来的 `escalating` 一组就此空了、删掉。
enum Smoke2Sentences {
    static let handedOff = ["以后咖啡每个月别超过一百五", "以后咖啡每个月别超过两百", "刚才那杯算我记错了，帮我收回来",
                            "健身房每个月扣三十五，帮我加上", "再加一条游泳，每个月二十", "帮我看看最近钱都花哪了", "今年的 Tesco 都列出来",
                            "把 Tesco 的小票都翻出来", "早上那杯燕麦拿铁帮我记上", "帮我记一下昨天那顿饭"]
    static let rulesOnly = ["撤销", "咖啡额度改成 150"]
}

final class ConsentBox: @unchecked Sendable {
    var value = true
}

/// 一份种好稿图数据集的内存库 + 一只会话编排（真的 `ClaudeKeeperModel`、真的工具注册表），传输 = 调试口子的那只。
@MainActor
struct Smoke2World {
    let context: ModelContext
    let chat: KeeperChat
    let services: AssistantServices
    let transport: AssistantDebugScriptTransport
    let conversation: KeeperConversation
    let router: AppRouter

    init(raw: String, lang: String = "zh-Hans") throws {
        MockupFixture.apply(settings: ())
        let container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: lang)
        chat = KeeperChat()
        services = AssistantServices(help: AssistantHelpIndex.bundled)
        services.previews.clock = { MockupFixture.now }
        services.previews.timer = { _, _ in }
        router = AppRouter(channel: .street)
        services.presenter.router = router
        services.presenter.chat = chat
        transport = AssistantDebugScriptTransport(script: AssistantDebugScript.parse(raw), allowed: { true })
        conversation = KeeperConversation(chat: chat, services: services, transport: transport, deviceModel: F5SpyModel(),
                                          actions: SpyKeeperActions(), clock: { MockupFixture.now },
                                          lang: { lang }, onDeviceReady: { true })
        conversation.consentReader = { .granted }
        conversation.consentWriter = { _, _ in }
        conversation.feedback = false
        conversation.install(on: KeeperChatActions(), router: router, context: context)
    }

    @discardableResult
    func say(_ text: String) async -> KeeperChatTurn {
        await conversation.submit(text, router: router, context: context)
        await conversation.waitUntilIdle()
        return chat.turns.last!
    }

    var digest: String { f5Digest(context) }
}
