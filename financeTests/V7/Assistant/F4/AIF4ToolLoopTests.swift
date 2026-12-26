//
//  AIF4ToolLoopTests.swift
//  financeTests · v7 AI 接口批 · 单元 F4：工具循环（契约 docs/v7/ai/AI-CONTRACTS.md §2.16；UNITS.md「F4 · 工具循环」的验收）
//
//  全部用 `ScriptedAssistantTransport` + 假工具：不连网、不跑真模型、不出现任何 key。
//  看的是发出去的请求（`transport.requests`）和循环的落点，不看模型说得好不好。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 夹具

/// 记下假工具被调了什么。
@MainActor
final class AIF4ToolLog {
    var calls: [(name: String, input: AssistantJSON)] = []
    var names: [String] { calls.map(\.name) }
}

/// 一个假工具：记一笔、回给定的结果。
@MainActor
struct AIF4FakeTool: AssistantTool {
    let name: AssistantToolName
    let log: AIF4ToolLog
    var reply: (AssistantJSON) -> AssistantToolResult = { _ in .ok(["ok": true]) }

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        log.calls.append((name.rawValue, input))
        return reply(input)
    }
}

/// 卡摆出来、等用户按：调用挂在这里，测试手动放行。
@MainActor
final class AIF4Gate {
    private var continuation: CheckedContinuation<Void, Never>?
    var isWaiting: Bool { continuation != nil }
    func wait() async { await withCheckedContinuation { continuation = $0 } }
    func open() { continuation?.resume(); continuation = nil }
}

@MainActor
struct AIF4GateTool: AssistantTool {
    let name: AssistantToolName
    let gate: AIF4Gate
    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        await gate.wait()
        return .ok(AssistantPreviewOutcome(.applied, fields: ["receipt": ["amount": 32, "cur": "GBP"]]).json(previewID: "p_90"))
    }
}

@MainActor
final class AIF4Clock {
    var now = Date(timeIntervalSince1970: 1_795_000_000)
}

/// 一个空的内存库 + 各建各的服务 + 一个循环。
@MainActor
struct AIF4World {
    let context: ModelContext
    let services: AssistantServices
    let transport: ScriptedAssistantTransport
    let loop: AssistantToolLoop
    let log: AIF4ToolLog
    let clock: AIF4Clock

    init(_ steps: [ScriptedAssistantTransport.Step], tools: (AIF4ToolLog) -> [any AssistantTool] = { _ in [] }) throws {
        let container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        services = AssistantServices(presenter: AssistantPresenter(), previews: AssistantPreviewStore(), handles: AssistantHandleStore(),
                                     help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        let log = AIF4ToolLog()
        let clock = AIF4Clock()
        self.log = log
        self.clock = clock
        transport = ScriptedAssistantTransport(steps)
        loop = AssistantToolLoop(transport: transport, registry: AssistantToolRegistry(tools: tools(log)))
        loop.clock = { clock.now }
    }

    func ctx(_ utterance: String, lang: String = "zh-Hans") -> AssistantToolContext {
        AssistantToolContext(modelContext: context, now: MockupFixture.now, lang: lang, utterance: utterance, services: services)
    }

    func run(_ utterance: String) async -> AssistantLoopOutcome {
        await loop.run(utterance, ctx: ctx(utterance))
    }

    var requests: [AssistantCloudRequest] { transport.requests }
}

/// 造回复。
enum AIF4Reply {
    static func content(_ blocks: [AssistantJSON], _ stop: AssistantCloudResponse.StopReason) -> ScriptedAssistantTransport.Step {
        .reply(AssistantCloudResponse(content: blocks, stopReason: stop))
    }
    static func use(_ id: String, _ name: String, _ input: AssistantJSON = .object([:])) -> AssistantJSON {
        ["type": "tool_use", "id": .string(id), "name": .string(name), "input": input]
    }
}

/// 读消息的小工具。
enum AIF4Read {
    static func role(_ m: AssistantJSON) -> String { m["role"]?.stringValue ?? "" }
    static func blocks(_ m: AssistantJSON) -> [AssistantJSON] { m["content"]?.arrayValue ?? [] }
    static func types(_ m: AssistantJSON) -> [String] { blocks(m).map { $0["type"]?.stringValue ?? "?" } }
    static func texts(_ m: AssistantJSON) -> [String] { blocks(m).compactMap { $0["type"]?.stringValue == "text" ? $0["text"]?.stringValue : nil } }
    static func toolResults(_ m: AssistantJSON) -> [AssistantJSON] { blocks(m).filter { $0["type"]?.stringValue == "tool_result" } }
    /// 一条 user 消息里能解析成 JSON 对象、带 `event` 的那几行。
    static func events(_ m: AssistantJSON) -> [AssistantJSON] {
        texts(m).compactMap { try? AssistantJSON.parse($0) }.filter { $0["event"] != nil }
    }
}

// MARK: - 循环

@Suite(.v7Serial) @MainActor
struct AIF4ToolLoopTests {

    // MARK: 一轮 / 两轮 / 并行

    @Test func oneRoundAnswerSendsHeaderThenUtteranceUnderStaticPrefix() async throws {
        let world = try AIF4World([ScriptedAssistantTransport.text("  这个月花了 £640。\n")])
        let outcome = await world.run("这个月花了多少")
        #expect(outcome == .said("这个月花了 £640。"))
        #expect(world.requests.count == 1)
        let request = try #require(world.requests.first)
        #expect(request.route == .tools)
        #expect(request.outputFormat == nil)
        let system = try #require(AssistantPrompt.system)
        #expect(request.system == system)
        #expect(request.tools == AssistantToolCatalog.definitions)
        #expect(request.messages.count == 1)
        let user = request.messages[0]
        #expect(AIF4Read.role(user) == "user")
        #expect(AIF4Read.types(user) == ["text", "text"])
        let texts = AIF4Read.texts(user)
        let header = try AssistantJSON.parse(texts[0])
        #expect(header["lang"]?.stringValue == "zh")
        #expect(header["now"]?.stringValue == "2026-11-24T09:41")
        #expect(texts[1] == "这个月花了多少")
        #expect(world.services.eval.modelCalls == 1)
        // 答完：这一轮的两条进了历史
        #expect(world.loop.segment.messages.count == 2)
        #expect(world.loop.isRunning == false)
    }

    @Test func twoRoundsSendToolResultBackAndAnswer() async throws {
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "t1", name: "get_overview", input: ["sections": ["period"]])]),
            ScriptedAssistantTransport.text("本期花了 £640。"),
        ], tools: { log in [AIF4FakeTool(name: .getOverview, log: log, reply: { _ in .ok(["period": ["total": 640]]) })] })
        let outcome = await world.run("这个月到现在什么情况")
        #expect(outcome == .said("本期花了 £640。"))
        #expect(world.log.names == ["get_overview"])
        #expect(world.log.calls.first?.input["sections"]?.arrayValue == ["period"])
        #expect(world.requests.count == 2)
        let second = world.requests[1].messages
        #expect(second.count == 3)
        #expect(second.map(AIF4Read.role) == ["user", "assistant", "user"])
        let results = AIF4Read.toolResults(second[2])
        #expect(results.count == 1)
        #expect(results.first?["tool_use_id"]?.stringValue == "t1")
        #expect(results.first?["content"]?.stringValue == #"{"period":{"total":640}}"#)
        #expect(results.first?["is_error"] == nil)
        #expect(world.services.eval.modelCalls == 2)
        #expect(world.loop.segment.messages.count == 4)
    }

    @Test func parallelToolUsesRunInOrderAndAllResultsGoBackInOneMessage() async throws {
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "a", name: "help_search", input: ["query": "营业日"]),
                                                (id: "b", name: "get_overview", input: .object([:]))]),
            ScriptedAssistantTransport.text("凌晨 4 点前算前一天。"),
        ], tools: { log in [AIF4FakeTool(name: .helpSearch, log: log), AIF4FakeTool(name: .getOverview, log: log)] })
        _ = await world.run("为什么半夜记的账算昨天")
        #expect(world.log.names == ["help_search", "get_overview"])
        let second = world.requests[1].messages
        #expect(second.count == 3)
        let results = AIF4Read.toolResults(second[2])
        #expect(results.map { $0["tool_use_id"]?.stringValue ?? "" } == ["a", "b"])
        #expect(AIF4Read.types(second[2]) == ["tool_result", "tool_result"])
    }

    @Test func toolErrorsGoBackAsIsErrorAndNothingIsDropped() async throws {
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "x", name: "propose_receipt_edit", input: ["ref": "last"]),
                                                (id: "y", name: "delete_everything", input: .object([:]))]),
            ScriptedAssistantTransport.text("指到两张，你说的是哪一张？"),
        ], tools: { log in [AIF4FakeTool(name: .proposeReceiptEdit, log: log,
                                         reply: { _ in .failed(AssistantToolError(.ambiguous, "本周有 2 张星巴克")) })] })
        _ = await world.run("把星巴克那笔删了")
        let results = AIF4Read.toolResults(world.requests[1].messages[2])
        #expect(results.count == 2)
        #expect(results[0]["is_error"]?.boolValue == true)
        let first = try AssistantJSON.parse(results[0]["content"]?.stringValue ?? "")
        #expect(first["error"]?.stringValue == "ambiguous")
        #expect(results[1]["is_error"]?.boolValue == true)
        let second = try AssistantJSON.parse(results[1]["content"]?.stringValue ?? "")
        #expect(second["error"]?.stringValue == "invalid")
    }

    // MARK: ask_choice

    @Test func askChoiceEndsTheTurnAndItsResultOpensTheNextMessage() async throws {
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "q1", name: "ask_choice", input: ["question": "记到哪家店？", "options": ["咖啡", "吃饭"]])]),
            ScriptedAssistantTransport.text("记到咖啡了。"),
        ], tools: { log in [AIF4FakeTool(name: .askChoice, log: log, reply: { _ in .ok(["shown": true]) })] })
        let first = await world.run("星巴克 32")
        #expect(first == .asked)
        #expect(world.requests.count == 1)                       // 问完就停，不再要答句
        #expect(world.loop.segment.messages.count == 2)          // 你的话 + 带 ask_choice 的回复
        #expect(world.loop.segment.carry.count == 1)

        let second = await world.run("咖啡")
        #expect(second == .said("记到咖啡了。"))
        let messages = world.requests[1].messages
        #expect(messages.count == 3)
        #expect(AIF4Read.types(messages[2]) == ["tool_result", "text", "text"])
        #expect(AIF4Read.toolResults(messages[2]).first?["tool_use_id"]?.stringValue == "q1")
        #expect(AIF4Read.texts(messages[2]).last == "咖啡")
        #expect(world.loop.segment.carry.isEmpty)
    }

    @Test func askChoiceThatFailedDoesNotEndTheTurn() async throws {
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "q1", name: "ask_choice", input: ["question": "哪一笔？"])]),
            ScriptedAssistantTransport.text("你说的是哪一笔？"),
        ], tools: { log in [AIF4FakeTool(name: .askChoice, log: log, reply: { _ in .failed(AssistantToolError(.invalid, "options 要 2–4 个")) })] })
        let outcome = await world.run("改一下")
        #expect(outcome == .said("你说的是哪一笔？"))
        #expect(world.requests.count == 2)
    }

    // MARK: 落点

    @Test func refusalDiscardsTheSegment() async throws {
        let world = try AIF4World([
            ScriptedAssistantTransport.text("好。"),
            AIF4Reply.content([], .refusal),
            ScriptedAssistantTransport.text("这个月花了 £640。"),
        ])
        _ = await world.run("你好")
        let before = world.loop.conversationID
        let outcome = await world.run("……")
        #expect(outcome == .refused)
        #expect(world.loop.conversationID != before)
        #expect(world.loop.segment.messages.isEmpty)
        _ = await world.run("这个月花了多少")
        #expect(world.requests[2].messages.count == 1)          // 新的一段从这句开始
    }

    @Test func maxTokensIsTruncatedAndLeavesNoHalfAnswerInHistory() async throws {
        let world = try AIF4World([AIF4Reply.content([["type": "text", "text": "本期花了"]], .maxTokens)])
        let outcome = await world.run("这个月花了多少")
        #expect(outcome == .truncated)
        #expect(world.loop.segment.messages.isEmpty)
        #expect(world.services.eval.modelCalls == 1)
    }

    @Test func truncatedToolUseIsNotExecuted() async throws {
        let world = try AIF4World([AIF4Reply.content([AIF4Reply.use("t1", "propose_receipt", ["amount": 3])], .maxTokens)],
                                  tools: { log in [AIF4FakeTool(name: .proposeReceipt, log: log)] })
        #expect(await world.run("星巴克 32") == .truncated)
        #expect(world.log.calls.isEmpty)
    }

    @Test func emptyAnswerIsTruncatedUnlessSomethingWasShown() async throws {
        let quiet = try AIF4World([AIF4Reply.content([["type": "thinking", "thinking": "", "signature": "s1"]], .endTurn)])
        #expect(await quiet.run("嗯") == .truncated)

        let shown = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "s", name: "show_receipts", input: ["merchant": "Tesco"])]),
            AIF4Reply.content([["type": "thinking", "thinking": "", "signature": "s2"]], .endTurn),
        ], tools: { log in [AIF4FakeTool(name: .showReceipts, log: log, reply: { _ in .ok(["shown": true, "count": 41]) })] })
        #expect(await shown.run("今年的 Tesco 都列出来") == .said(""))
    }

    @Test func roundsRunOutAfterSixModelCalls() async throws {
        let steps = (1...7).map { i in ScriptedAssistantTransport.toolUse([(id: "t\(i)", name: "get_overview", input: .object([:]))]) }
        let world = try AIF4World(steps, tools: { log in [AIF4FakeTool(name: .getOverview, log: log)] })
        let outcome = await world.run("什么情况")
        #expect(outcome == .exhausted)
        #expect(world.requests.count == AssistantLimits.maxRoundsPerTurn)
        #expect(world.services.eval.modelCalls == AssistantLimits.maxRoundsPerTurn)
        // 历史停在最后一条 assistant 上；它要的结果留给下一句话，历史里不会有没回的 tool_use
        let messages = world.loop.segment.messages
        #expect(messages.count == 2 * AssistantLimits.maxRoundsPerTurn)
        #expect(messages.last.map(AIF4Read.role) == "assistant")
        #expect(world.loop.segment.carry.first?["tool_use_id"]?.stringValue == "t6")
    }

    @Test func pauseTurnIsSentAgainAsIs() async throws {
        let paused: [AssistantJSON] = [["type": "text", "text": "先"]]
        let world = try AIF4World([AIF4Reply.content(paused, .pauseTurn), ScriptedAssistantTransport.text("好了。")])
        #expect(await world.run("什么情况") == .said("好了。"))
        let second = world.requests[1].messages
        #expect(second.map(AIF4Read.role) == ["user", "assistant"])
        #expect(AIF4Read.blocks(second[1]) == paused)
    }

    @Test(arguments: [AssistantTransportError.offline, .server(status: 502), .busy(retryAfter: 30), .malformed, .notConfigured,
                      .quotaExceeded(retryAfter: 3_600), .unauthorized, .cancelled])
    func transportErrorsLandOfflineAndLeaveHistoryAlone(_ error: AssistantTransportError) async throws {
        let world = try AIF4World([ScriptedAssistantTransport.text("好。"), .fail(error), ScriptedAssistantTransport.text("这个月花了 £640。")])
        _ = await world.run("你好")
        let id = world.loop.conversationID
        #expect(await world.run("这个月花了多少") == .offline(error))
        #expect(world.loop.segment.messages.count == 2)          // 没人回的那句不进历史
        #expect(world.loop.segment.carry.isEmpty)
        #expect(world.loop.conversationID == id)
        // 「再试一次」= 同一句再发：接在原来的历史后面，不会多出一条重复的话
        #expect(await world.run("这个月花了多少") == .said("这个月花了 £640。"))
        #expect(world.requests[2].messages.count == 3)
    }

    @Test func failureAfterAToolRoundKeepsTheAnsweredPartAndCarriesTheResults() async throws {
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "t1", name: "get_overview", input: .object([:]))]),
            .fail(.offline),
            ScriptedAssistantTransport.text("本期花了 £640。"),
        ], tools: { log in [AIF4FakeTool(name: .getOverview, log: log)] })
        #expect(await world.run("什么情况") == .offline(.offline))
        #expect(world.loop.segment.messages.map(AIF4Read.role) == ["user", "assistant"])
        #expect(world.loop.segment.carry.count == 1)
        #expect(await world.run("什么情况") == .said("本期花了 £640。"))
        let third = world.requests[2].messages
        #expect(third.count == 3)
        #expect(AIF4Read.types(third[2]) == ["tool_result", "text", "text"])
        #expect(world.log.calls.count == 1)                     // 工具没有被再调一次
    }

    // MARK: 分段

    @Test func anIdleGapOverFiveMinutesStartsANewSegment() async throws {
        let world = try AIF4World([ScriptedAssistantTransport.text("一"), ScriptedAssistantTransport.text("二"), ScriptedAssistantTransport.text("三")])
        _ = await world.run("第一句")
        let first = world.loop.conversationID
        world.clock.now += AssistantLimits.segmentIdle - 1
        _ = await world.run("第二句")
        #expect(world.loop.conversationID == first)
        #expect(world.requests[1].messages.count == 3)
        world.clock.now += AssistantLimits.segmentIdle + 1
        _ = await world.run("第三句")
        #expect(world.loop.conversationID != first)
        #expect(world.requests[2].messages.count == 1)
    }

    @Test func contextTooLargeStartsANewSegmentAndSendsOnce() async throws {
        let world = try AIF4World([ScriptedAssistantTransport.text("一"), .fail(.contextTooLarge), ScriptedAssistantTransport.text("二")])
        _ = await world.run("第一句")
        let first = world.loop.conversationID
        #expect(await world.run("第二句") == .said("二"))
        #expect(world.requests.count == 3)
        #expect(world.requests[1].messages.count == 3)          // 原来那段
        #expect(world.requests[2].messages.count == 1)          // 新的一段，只有这句
        #expect(AIF4Read.texts(world.requests[2].messages[0]).last == "第二句")
        #expect(world.loop.conversationID != first)
    }

    @Test func contextTooLargeTwiceLandsOffline() async throws {
        let world = try AIF4World([.fail(.contextTooLarge), .fail(.contextTooLarge)])
        #expect(await world.run("第一句") == .offline(.contextTooLarge))
        #expect(world.requests.count == 2)
    }

    @Test func resetSegmentChangesTheConversation() async throws {
        let world = try AIF4World([ScriptedAssistantTransport.text("一"), ScriptedAssistantTransport.text("二")])
        _ = await world.run("第一句")
        let first = world.loop.conversationID
        world.loop.resetSegment()
        #expect(world.loop.conversationID != first)
        _ = await world.run("第二句")
        #expect(world.requests[1].messages.count == 1)
        #expect(first.hasPrefix("c_") && first.count == 34)
    }

    // MARK: 预览事件

    @Test func appliedWritesFromADiscardedSegmentReachTheNextRequestAsEvents() async throws {
        let applied = AssistantPreviewOutcome(.applied, fields: ["receipt": ["amount": 32, "cur": "GBP"]]).json(previewID: "p_81")
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "w", name: "propose_receipt", input: ["amount": 32])]),
            AIF4Reply.content([], .refusal),
            .fail(.offline),                                     // 开场就没人回：事件要还回去
            ScriptedAssistantTransport.text("刚才那笔记好了。"),
        ], tools: { log in [AIF4FakeTool(name: .proposeReceipt, log: log, reply: { _ in .ok(applied) })] })
        #expect(await world.run("星巴克 32") == .refused)
        #expect(await world.run("刚才那笔呢") == .offline(.offline))
        #expect(await world.run("刚才那笔呢") == .said("刚才那笔记好了。"))
        for index in [2, 3] {
            let opening = world.requests[index].messages[0]
            let events = AIF4Read.events(opening)
            #expect(events.count == 1)
            #expect(events.first?["event"]?.stringValue == "preview_resolved")
            #expect(events.first?["preview_id"]?.stringValue == "p_81")
            #expect(events.first?["status"]?.stringValue == "applied")
            // 顺序：上下文头 → 事件 → 这句话
            let texts = AIF4Read.texts(opening)
            #expect(texts.count == 3)
            #expect(texts.last == "刚才那笔呢")
        }
        // 送到了就不再带
        #expect(world.loop.segment.undeliveredEvents.isEmpty)
    }

    @Test func contextTooLargeMidTurnCarriesTheTurnsWritesIntoTheRetry() async throws {
        let applied = AssistantPreviewOutcome(.applied, fields: ["receipt": ["amount": 32]]).json(previewID: "p_82")
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "w", name: "propose_receipt", input: ["amount": 32])]),
            .fail(.contextTooLarge),
            ScriptedAssistantTransport.text("记好了。"),
        ], tools: { log in [AIF4FakeTool(name: .proposeReceipt, log: log, reply: { _ in .ok(applied) })] })
        #expect(await world.run("星巴克 32") == .said("记好了。"))
        let retry = world.requests[2].messages
        #expect(retry.count == 1)
        #expect(AIF4Read.events(retry[0]).first?["preview_id"]?.stringValue == "p_82")
        #expect(world.log.calls.count == 1)                     // 没有再摆一张草稿卡
    }

    @Test func carriedResultsBecomeEventsWhenTheSegmentGoesIdle() async throws {
        let applied = AssistantPreviewOutcome(.declined).json(previewID: "p_83")
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "w", name: "propose_budget", input: ["scope": "power", "amount": 800]),
                                                (id: "q", name: "ask_choice", input: ["question": "要不要顺手设咖啡额度？", "options": ["要", "不要"]])]),
            ScriptedAssistantTransport.text("好。"),
        ], tools: { log in [AIF4FakeTool(name: .proposeBudget, log: log, reply: { _ in .ok(applied) }),
                            AIF4FakeTool(name: .askChoice, log: log, reply: { _ in .ok(["shown": true]) })] })
        #expect(await world.run("电力设成 800") == .asked)
        world.clock.now += AssistantLimits.segmentIdle + 1
        _ = await world.run("不要")
        let opening = world.requests[1].messages[0]
        #expect(world.requests[1].messages.count == 1)
        #expect(AIF4Read.types(opening).first == "text")         // 旧段的 tool_use 不在了，结果块也不带
        let events = AIF4Read.events(opening)
        #expect(events.count == 1)
        #expect(events.first?["status"]?.stringValue == "declined")
    }

    // MARK: 前缀与回传

    @Test func systemAndToolsAreByteIdenticalAcrossRequestsAndSegments() async throws {
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "t1", name: "get_overview", input: .object([:]))]),
            ScriptedAssistantTransport.text("一"),
            ScriptedAssistantTransport.text("二"),
        ], tools: { log in [AIF4FakeTool(name: .getOverview, log: log)] })
        _ = await world.run("第一句")
        world.loop.resetSegment()
        _ = await world.run("第二句")
        let systems = Set(world.requests.map { AssistantJSON.array($0.system).rendered() })
        let tools = Set(world.requests.map { $0.tools?.rendered() ?? "" })
        #expect(systems.count == 1)
        #expect(tools.count == 1)
        let system = world.requests[0].system
        #expect(system.count == 1)
        let ephemeral: AssistantJSON = ["type": "ephemeral"]
        #expect(system.first?["cache_control"] == ephemeral)
        // 会变的东西不进前缀
        let prefix = (systems.first ?? "") + (tools.first ?? "")
        #expect(prefix.contains("2026-11-24") == false)
        #expect(prefix.contains(world.loop.conversationID) == false)
    }

    @Test func thinkingAndCompactionBlocksGoBackUnchanged() async throws {
        let round1: [AssistantJSON] = [
            ["type": "thinking", "thinking": "", "signature": "sig-1"],
            ["type": "redacted_thinking", "data": "opaque"],
            AIF4Reply.use("t1", "get_overview"),
        ]
        let round2: [AssistantJSON] = [
            ["type": "compaction", "content": nil],
            ["type": "thinking", "thinking": "", "signature": "sig-2"],
            ["type": "text", "text": "本期花了 £640。"],
        ]
        let world = try AIF4World([AIF4Reply.content(round1, .toolUse), AIF4Reply.content(round2, .endTurn),
                                   ScriptedAssistantTransport.text("好。")],
                                  tools: { log in [AIF4FakeTool(name: .getOverview, log: log)] })
        #expect(await world.run("这个月花了多少") == .said("本期花了 £640。"))
        _ = await world.run("谢谢")
        let messages = world.requests[2].messages
        #expect(messages.count == 5)
        #expect(AIF4Read.blocks(messages[1]) == round1)
        #expect(AIF4Read.blocks(messages[3]) == round2)
        let rendered = messages[3].rendered()
        #expect(rendered.contains(#"{"content":null,"type":"compaction"}"#))     // null 原样带着，不被「瘦身」掉
        #expect(rendered.contains(#""thinking":"""#))                             // 空的思考文本也带着
        // 之前每一次请求都是下一次请求的前缀（只追加）
        for i in 1..<world.requests.count {
            let before = world.requests[i - 1].messages
            let after = world.requests[i].messages
            let prefix = Array(after.prefix(before.count))
            #expect(prefix == before, "第 \(i) 次请求改了前一次的历史")
        }
    }

    // MARK: 一步的字符预算

    @Test func oversizedResultsInOneStepBecomeBusyAndShowsAreNotCalledPastTheBudget() async throws {
        // 第一个读取刚好放得下、只剩约 300 字符的余量；尺寸跟着上限常数走（总控 11-11：上限 5,000 → 4,000 之后原来写死的 4,680 自己就超了）。
        let big = String(repeating: "x", count: AssistantLimits.maxToolResultCharsPerRound - 320)
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "big", name: "get_overview", input: .object([:])),
                                                (id: "show", name: "show_receipts", input: ["merchant": "Tesco"]),
                                                (id: "more", name: "get_spending", input: .object([:]))]),
            ScriptedAssistantTransport.text("好。"),
        ], tools: { log in [AIF4FakeTool(name: .getOverview, log: log, reply: { _ in .ok(["blob": .string(big)]) }),
                            AIF4FakeTool(name: .showReceipts, log: log, reply: { _ in .ok(["shown": true]) }),
                            AIF4FakeTool(name: .getSpending, log: log, reply: { _ in .ok(["blob": .string(String(repeating: "y", count: 3_000))]) })] })
        _ = await world.run("什么都给我看看")
        #expect(world.log.names == ["get_overview", "get_spending"])     // 展示在调之前就判了：没摆
        let results = AIF4Read.toolResults(world.requests[1].messages[2])
        #expect(results.map { $0["tool_use_id"]?.stringValue ?? "" } == ["big", "show", "more"])
        #expect(results[0]["is_error"] == nil)
        let busy = results.dropFirst().map { (try? AssistantJSON.parse($0["content"]?.stringValue ?? ""))?["error"]?.stringValue }
        #expect(busy == ["busy", "busy"])
        let total = results.reduce(0) { $0 + ($1["content"]?.stringValue?.count ?? 0) }
        #expect(total < AssistantLimits.maxToolResultCharsPerRound + 400)
    }

    // MARK: 一次只办一句

    @Test func aSecondSentenceWaitsForTheFirstToFinish() async throws {
        let gate = AIF4Gate()
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "w", name: "propose_receipt", input: ["amount": 32])]),
            ScriptedAssistantTransport.text("记好了。"),
            ScriptedAssistantTransport.text("£32。"),
        ], tools: { _ in [AIF4GateTool(name: .proposeReceipt, gate: gate)] })
        let loop = world.loop
        let firstCtx = world.ctx("星巴克 32")
        let secondCtx = world.ctx("刚才那笔多少")
        let first = Task { @MainActor in await loop.run("星巴克 32", ctx: firstCtx) }
        var spins = 0
        while !gate.isWaiting && spins < 10_000 { await Task.yield(); spins += 1 }
        #expect(gate.isWaiting)
        let second = Task { @MainActor in await loop.run("刚才那笔多少", ctx: secondCtx) }
        for _ in 0..<200 { await Task.yield() }
        #expect(world.requests.count == 1)                       // 第二句排着，没发
        #expect(loop.isRunning)
        gate.open()
        let a = await first.value
        let b = await second.value
        #expect(a == .said("记好了。"))
        #expect(b == .said("£32。"))
        #expect(world.requests.count == 3)
        #expect(world.requests[2].messages.count == 5)           // 第一句整轮都在第二句前面
        #expect(loop.isRunning == false)
    }

    // MARK: 没配好

    @Test func rulesAndToolDefinitionsAreBundled() {
        // 规则和工具定义都随 App 打包；这里只核对它们读得到（读不到时 run 回 .offline(.notConfigured)，见 runTurn 开头）
        #expect(AssistantPrompt.rules != nil)
        #expect(AssistantToolCatalog.definitions != nil)
    }
}
