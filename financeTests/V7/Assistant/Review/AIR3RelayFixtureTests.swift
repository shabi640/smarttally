//
//  AIR3RelayFixtureTests.swift
//  financeTests · v7 AI 接口批 · 对抗复审 R3：两头对拍用的请求体样本
//
//  这一套**不验对错，只产样本**：让 App 真正的代码（`ClaudeKeeperModel` → `ClaudeExtractInput.request`、`KeeperConversation` →
//  `AssistantToolLoop` → 真的工具注册表、`RelayWire.body(for:)`、`RelayAuthenticator` 的握手）把它**实际会发**的请求体写出来，
//  落到 `AIR3.fixtureDirectory`（默认 `/tmp/air3-fixtures`）。拷进 `relay/test/review2/fixtures/` 之后，
//  `relay/test/review2/r3-wire-parity.test.ts` 把它们原样打进真的转发服务代码（开发旁路 + 假上游）。
//
//  上游的回复是手写的样本（`thinking` 带签名、`compaction` 的 `content` 为 null、并行 `tool_use`、`pause_turn`、
//  SDK 类型里合法的 `citations: null` / `caller`），经 `RelayWire.response(from:)` 解码后进历史 —— 和线上同一条路。
//  数据是稿图数据集（`MockupFixture`），时间钉在 2026-11-24 09:41；`conversation_id` 每次运行不同（随机），对拍不比它的值。
//

import Testing
import Foundation
import CryptoKit
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct AIR3RelayFixtureTests {

    // MARK: 上游样本（同一份也写进样本目录，转发服务那头的假上游照着回）

    /// 第一轮：一个 thinking 块（文本为空、只有签名）+ 并行的两个 tool_use（一个能办成、一个会出错）。
    static let upstreamParallel = AIR3.upstream(content: #"""
        [{"type":"thinking","thinking":"","signature":"UjMtZmFrZS1zaWduYXR1cmUtMQ=="},\#
        {"type":"tool_use","id":"toolu_r3_find","name":"find_receipts","input":{"period":"this_period","limit":2,"amount_min":4.125}},\#
        {"type":"tool_use","id":"toolu_r3_get","name":"get_receipt","input":{"id":"zz-nope"}}]
        """#, stop: "tool_use")

    /// 第二轮：服务端压缩了（`compaction` 块，`content` 为 null）之后接着思考、再调一个展示工具。
    static let upstreamCompacted = AIR3.upstream(content: #"""
        [{"type":"compaction","content":null,"encrypted_content":"UjMtZmFrZS1jb21wYWN0aW9u"},\#
        {"type":"thinking","thinking":"","signature":"UjMtZmFrZS1zaWduYXR1cmUtMg=="},\#
        {"type":"tool_use","id":"toolu_r3_show","name":"show_receipts","input":{"period":"this_period"}}]
        """#, stop: "tool_use", input: 81_000)

    /// 第三轮：答句。
    static let upstreamAnswer = AIR3.upstream(content: #"""
        [{"type":"thinking","thinking":"","signature":"UjMtZmFrZS1zaWduYXR1cmUtMw=="},\#
        {"type":"text","text":"这一期的小票摆在上面了。"}]
        """#, stop: "end_turn")

    static let upstreamShort = AIR3.upstream(content: #"[{"type":"text","text":"上个月的在这。"}]"#, stop: "end_turn")

    static let upstreamAskChoice = AIR3.upstream(content: #"""
        [{"type":"tool_use","id":"toolu_r3_ask","name":"ask_choice","input":{"question":"记到哪家店？","options":["咖啡","吃饭"]}}]
        """#, stop: "tool_use")

    /// SDK 1.8.0 的响应类型里合法的两样：text 块的 `citations: null`（`BetaTextBlock.citations` 是必有的格）、
    /// tool_use 块的 `caller`（`BetaToolUseBlock.caller`）。真上游带不带，要真 key 联调才知道；带了，App 会原样回传。
    static let upstreamSDKFields = AIR3.upstream(content: #"""
        [{"type":"text","text":"我先看一眼。","citations":null},\#
        {"type":"tool_use","id":"toolu_r3_over","name":"get_overview","input":{"sections":["today"]},"caller":{"type":"direct"}}]
        """#, stop: "tool_use")

    static let upstreamPause = AIR3.upstream(content: #"[{"type":"text","text":"稍等。"}]"#, stop: "pause_turn")

    private func toolsWorld(_ upstream: [String]) throws -> F5World {
        try F5World(consent: .granted, steps: upstream.map(AIR3.reply), cloud: F5SpyModel(route: .outOfScope))
    }

    // MARK: 抽取

    /// 第四轮 W14（RULINGS H4-104「只砍抽取快路」）：会话里联网时不再发抽取（改前是「让会话说一句、取第一发」）——
    /// 改成不经过会话、直接调云端那只模型的那一跳（`ClaudeKeeperModel.route`，引擎改前在 `resolve` 里调的就是它），
    /// 名单照引擎的 `World.runtime` 同一个算法拼（店的规范名 + 中文名、固定账单的商户 + 备注），产出同一份请求体。
    /// 转发服务那头的抽取路还留着（这一批不删），样本照旧产。
    @Test func extractBodies() async throws {
        let w = try F5World(consent: .granted, steps: [f5StarbucksLog()])
        let model = try #require(w.conversation.cloudModel as? ClaudeKeeperModel)
        let shops = KeeperFacts.shopNames(context: w.context)
        let templates = (try? w.context.fetch(FetchDescriptor<RecurringTemplate>())) ?? []
        let runtime = AssistantRouterRules.RuntimeNames(categories: shops.flatMap { [$0.canonical, $0.zh] }, accounts: [],
                                                        templates: templates.flatMap { [$0.merchant] + ($0.note.map { [$0] } ?? []) })
        let names = shops.flatMap { [$0.canonical, $0.zh, $0.en] } + KeeperFacts.merchantNames(context: w.context)
        _ = await model.route("枫叶咖啡 32", names: names, runtime: runtime)
        #expect(w.transport.requests.count == 1)
        let first = try #require(w.transport.requests.first)
        #expect(first.route == .extract)
        try AIR3.write("extract-one.body.json", AIR3.wireBody(first))

        // 带「配」的候选（capability_options）的那一种：直接走 `ClaudeExtractInput.request`（`ClaudeKeeperModel.extract` 用的同一个函数）。
        let system = try #require(ClaudeExtractPrompt.system)
        let input = ClaudeExtractInput(utterance: "把结账日改成 25 号", today: "2026-11-24", categories: ["Coffee", "咖啡", "Food"],
                                       capabilityOptions: ["billingDay", "homeCurrency"])
        try AIR3.write("extract-capability.body.json", AIR3.wireBody(input.request(system: system)))
    }

    // MARK: 工具路线

    @Test func toolsHistoryBodies() async throws {
        let w = try toolsWorld([Self.upstreamParallel, Self.upstreamCompacted, Self.upstreamAnswer, Self.upstreamShort])
        _ = await w.say("帮我看看这个")
        _ = await w.say("帮我看看那个")
        let requests = w.transport.requests
        #expect(requests.count == 4)
        #expect(requests.allSatisfy { $0.route == .tools })
        guard requests.count == 4 else { return }

        // 形状先在这头看一眼（对不上就别产样本了）：并行的两个结果在同一条 user 消息里、顺序与 id 对得上、出错的带 is_error。
        let results = AIR3.blocks(requests[1].messages.last).filter { $0["type"]?.stringValue == "tool_result" }
        #expect(results.map { $0["tool_use_id"]?.stringValue ?? "" } == ["toolu_r3_find", "toolu_r3_get"])
        #expect(results.last?["is_error"]?.boolValue == true)
        // 压缩之后不裁：最后一次请求里，压缩块之前的 thinking 块还在。
        #expect(AIR3.types(requests[3].messages[1]) == ["thinking", "tool_use", "tool_use"])
        #expect(AIR3.types(requests[3].messages[3]).first == "compaction")
        // 同一段对话一个 conversation_id。
        #expect(Set(requests.map { $0.conversationId ?? "" }).count == 1)

        try AIR3.write("tools-round1.body.json", AIR3.wireBody(requests[0]))
        try AIR3.write("tools-round2-parallel-results.body.json", AIR3.wireBody(requests[1]))
        try AIR3.write("tools-round3-after-compaction.body.json", AIR3.wireBody(requests[2]))
        try AIR3.write("tools-turn2-full-history.body.json", AIR3.wireBody(requests[3]))
        try AIR3.write("upstream-parallel.json", Self.upstreamParallel)
        try AIR3.write("upstream-compacted.json", Self.upstreamCompacted)
        try AIR3.write("upstream-answer.json", Self.upstreamAnswer)
    }

    @Test func toolsAfterAskChoiceBody() async throws {
        let w = try toolsWorld([Self.upstreamAskChoice, Self.upstreamShort])
        _ = await w.say("早上那杯拿铁 4.6 帮我记上")
        _ = await w.say("咖啡")                      // 替身把第一跳钉成「办不了」，这一句也进工具循环：开头先放 ask_choice 的结果
        let requests = w.transport.requests
        #expect(requests.count == 2)
        guard requests.count == 2 else { return }
        #expect(AIR3.types(requests[1].messages.last).first == "tool_result")
        try AIR3.write("tools-after-ask-choice.body.json", AIR3.wireBody(requests[1]))
    }

    @Test func toolsEchoOfSDKLegalFieldsBody() async throws {
        let w = try toolsWorld([Self.upstreamSDKFields, Self.upstreamShort])
        _ = await w.say("帮我看看这个")
        let requests = w.transport.requests
        #expect(requests.count == 2)
        guard requests.count == 2 else { return }
        try AIR3.write("tools-echo-sdk-fields.body.json", AIR3.wireBody(requests[1]))
        try AIR3.write("upstream-sdk-fields.json", Self.upstreamSDKFields)
    }

    @Test func toolsAfterPauseTurnBody() async throws {
        let w = try toolsWorld([Self.upstreamPause, Self.upstreamShort])
        _ = await w.say("帮我看看这个")
        let requests = w.transport.requests
        #expect(requests.count == 2)
        guard requests.count == 2 else { return }
        #expect(AIR3.role(requests[1].messages.last) == "assistant")     // 原样再发：这一次请求以 assistant 消息结尾
        try AIR3.write("tools-after-pause-turn.body.json", AIR3.wireBody(requests[1]))
    }

    // MARK: 握手

    /// 握手三步 + 第一个掌柜请求 App 实际发出的东西：请求体、订阅凭据怎么带、三处哈希、逐请求签名的两个头与被签的那串字节
    /// （App Attest 用假服务，挑战是 "ch-1" / "ch-2"、订阅凭据是 "fake.transaction.jws-1" 这类假串）。
    @Test func handshakeBodies() async throws {
        let rig = AIF2Rig()
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        let requests = rig.relay.requests
        #expect(requests.map(\.path) == ["/v1/attest/challenge", "/v1/attest/register", "/v1/attest/challenge", "/v1/session", "/v1/keeper/messages"])
        guard requests.count == 5 else { return }
        let session = try #require(requests[3].json)
        let clientData = try #require(Data(base64Encoded: session["client_data"]?.stringValue ?? ""))
        func hex(_ data: Data?) -> String { (data ?? Data()).map { String(format: "%02x", $0) }.joined() }
        // 逐请求签名（协议 §8.0）：被签的 client_data 不上传，这里照 App 的写法再拼一遍写进样本，转发服务那头拿它和自己拼的对。
        let keeper = requests[4]
        let timestamp = keeper.headers[RelayAuthenticator.timestampHeader] ?? ""
        let keeperClientData = AppAttestClient.requestClientData(method: "POST", path: RelayWire.keeperPath, body: keeper.body,
                                                                 token: "tok-1", timestampMs: timestamp)
        #expect(rig.attest.assertCalls.count == 2)
        #expect(rig.attest.assertCalls.last?.hash == Data(SHA256.hash(data: keeperClientData)))
        let summary: AssistantJSON = [
            "challenge_request_has_body": .bool(!requests[0].body.isEmpty),
            "challenge_request_content_type": .string(requests[0].headers["Content-Type"] ?? ""),
            "register_challenge": "ch-1",
            "register_body": .string(String(decoding: requests[1].body, as: UTF8.self)),
            "attest_client_data_hash_hex": .string(hex(rig.attest.attestCalls.first?.hash)),
            "session_challenge": "ch-2",
            "session_transaction_jws": .string(AIF2FakeSubscription.transactionJWS),
            "session_body": .string(String(decoding: requests[3].body, as: UTF8.self)),
            "session_client_data_utf8": .string(String(decoding: clientData, as: UTF8.self)),
            "assert_client_data_hash_hex": .string(hex(rig.attest.assertCalls.first?.hash)),
            "keeper_authorization": .string(keeper.headers["Authorization"] ?? ""),
            "keeper_content_type": .string(keeper.headers["Content-Type"] ?? ""),
            "keeper_body": .string(String(decoding: keeper.body, as: UTF8.self)),
            "keeper_assertion_header_name": .string(RelayAuthenticator.assertionHeader),
            "keeper_assertion_header": .string(keeper.headers[RelayAuthenticator.assertionHeader] ?? ""),
            "keeper_timestamp_header_name": .string(RelayAuthenticator.timestampHeader),
            "keeper_timestamp_header": .string(timestamp),
            "keeper_client_data_utf8": .string(String(decoding: keeperClientData, as: UTF8.self)),
            "keeper_client_data_hash_hex": .string(hex(rig.attest.assertCalls.last?.hash)),
        ]
        try AIR3.write("handshake.json", summary.renderedData())
    }
}
