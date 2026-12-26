//
//  AIF2RelayWireTests.swift
//  financeTests · v7 AI 接口批 · 单元 F2：线上字节的纯函数（配置、请求体、回复、错误码表、两种哈希）
//
//  依据 `relay/PROTOCOL.md`：§1（https / 错误体）、§4 / §5（哈希怎么算）、§8.1 / §8.2（请求体只许哪些键、钉死的字段）、§8.3（回复原样）、§9（错误码全表）。
//

import Testing
import Foundation
import CryptoKit
@testable import finance

@Suite(.v7Serial)
struct AIF2RelayWireTests {

    // MARK: 配置

    @Test func configOnlyAcceptsHTTPS() {
        #expect(RelayConfig.make(plistValue: "https://relay.example.test", debugOverride: nil, debugBypass: nil).baseURL?.absoluteString == "https://relay.example.test")
        #expect(RelayConfig.make(plistValue: "  https://relay.example.test/base  ", debugOverride: nil, debugBypass: nil).isConfigured)
        #expect(RelayConfig.make(plistValue: "http://relay.example.test", debugOverride: nil, debugBypass: nil).baseURL == nil)
        #expect(RelayConfig.make(plistValue: "", debugOverride: nil, debugBypass: nil).baseURL == nil)
        #expect(RelayConfig.make(plistValue: nil, debugOverride: nil, debugBypass: nil).isConfigured == false)
        #expect(RelayConfig.make(plistValue: "https://", debugOverride: nil, debugBypass: nil).baseURL == nil)
        #expect(RelayConfig.make(plistValue: "relay.example.test", debugOverride: nil, debugBypass: nil).baseURL == nil)
        // 手写的配置也再核一遍
        #expect(RelayConfig(baseURL: URL(string: "http://relay.example.test")).isConfigured == false)
    }

    @Test func debugOverrideWinsAndIsStillHTTPSOnly() {
        let a = RelayConfig.make(plistValue: "https://a.example.test", debugOverride: "https://b.example.test", debugBypass: nil)
        #expect(a.baseURL?.host == "b.example.test")
        // 覆盖值不是 https：不悄悄退回 Info.plist 的值
        let b = RelayConfig.make(plistValue: "https://a.example.test", debugOverride: "http://b.example.test", debugBypass: nil)
        #expect(b.baseURL == nil)
        let c = RelayConfig.make(plistValue: "https://a.example.test", debugOverride: "  ", debugBypass: " dev-bypass-placeholder ")
        #expect(c.baseURL?.host == "a.example.test")
        #expect(c.devBypassToken == "dev-bypass-placeholder")
        #expect(RelayConfig.make(plistValue: nil, debugOverride: nil, debugBypass: "").devBypassToken == nil)
    }

    // MARK: 请求体

    /// 协议 §8.2：服务器钉死的字段。App 一个都不该带（不论在 request 顶层还是 output_config 里）。
    private static let pinned: Set<String> = ["model", "max_tokens", "thinking", "betas", "context_management", "cache_control",
                                              "temperature", "top_p", "top_k", "effort", "metadata", "stop_sequences", "fallbacks"]

    @Test func extractBodyCarriesOnlyAllowedFields() throws {
        let request = AIF2Rig.extractRequest()
        let body = RelayWire.body(for: request)
        #expect(body.keys == ["route", "request"], "extract 单发：顶层只有 route 与 request，不带 conversation_id")
        #expect(body["route"]?.stringValue == "extract")
        let inner = try #require(body["request"])
        #expect(inner.keys == ["system", "messages", "output_config"])
        #expect(inner.keys.isDisjoint(with: Self.pinned))
        let outputConfig = try #require(inner["output_config"])
        #expect(outputConfig.keys == ["format"], "output_config 里只放 format")
        #expect(outputConfig["format"] == request.outputFormat, "整个格式对象原样放进 output_config.format")
        #expect(inner["system"] == .array(request.system))
        #expect(inner["messages"] == .array(request.messages))
        // 渲染出来的字节里也找不到这些键（防嵌套处混进去）
        let text = body.rendered()
        for key in ["\"model\"", "\"max_tokens\"", "\"thinking\"", "\"betas\"", "\"context_management\"", "\"temperature\"",
                    "\"top_p\"", "\"top_k\"", "\"effort\"", "\"stream\""] {
            #expect(text.contains(key) == false, "请求体里不该有 \(key)")
        }
    }

    @Test func toolsBodyCarriesConversationID() throws {
        let request = AIF2Rig.toolsRequest()
        let body = RelayWire.body(for: request)
        #expect(body.keys == ["route", "conversation_id", "request"])
        #expect(body["route"]?.stringValue == "tools")
        let inner = try #require(body["request"])
        #expect(inner.keys == ["system", "tools", "messages"])
        #expect(inner["tools"] == request.tools)
        let id = try #require(body["conversation_id"]?.stringValue)
        #expect(id.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil, "协议 §8.1：1–64 个 [A-Za-z0-9_-]")
        #expect(id.contains("咖啡") == false)
    }

    @Test func conversationIDStableWithinSegmentAndChangesWithNewSegment() throws {
        let first = AIF2Rig.toolsRequest()
        var appended = first
        appended.messages += [["role": "assistant", "content": [["type": "text", "text": "12 镑"]]],
                              ["role": "user", "content": [["type": "text", "text": "那这周呢"]]]]
        let other = AIF2Rig.toolsRequest([["role": "user", "content": [["type": "text", "text": "{\"now\":\"2026-11-24T10:02\"}"],
                                                                        ["type": "text", "text": "上周咖啡花了多少"]]]])
        let a = try #require(RelayWire.conversationID(for: first))
        #expect(RelayWire.conversationID(for: appended) == a, "同一段只追加：id 不变")
        #expect(RelayWire.conversationID(for: other) != a, "新开一段（上下文头不同）：id 换了")
    }

    @Test func emptyToolsAndNullFormatAreOmitted() {
        let request = AssistantCloudRequest(route: .tools, system: [], tools: [], messages: [["role": "user", "content": "x"]], outputFormat: nil)
        let inner = RelayWire.body(for: request)["request"]
        #expect(inner?.keys == ["messages"])
    }

    // MARK: 回复

    @Test func responseKeepsContentBlocksAsIs() throws {
        let content: [AssistantJSON] = [
            ["type": "thinking", "thinking": "", "signature": "c2lnLWJ5dGVz"],
            ["type": "compaction", "content": nil],
            ["type": "text", "text": "查到了"],
            ["type": "tool_use", "id": "toolu_1", "name": "find_receipts", "input": ["shop": "咖啡", "limit": 5]],
        ]
        let reply = AIF2FakeRelay.message(content, stop: "tool_use",
                                          usage: ["input_tokens": 812, "cache_creation_input_tokens": 3, "cache_read_input_tokens": 4096,
                                                  "output_tokens": 211,
                                                  "iterations": [["type": "compaction", "input_tokens": 80000, "output_tokens": 900],
                                                                 ["type": "message", "input_tokens": 812, "output_tokens": 211]]])
        let response = try RelayWire.response(from: reply.body)
        #expect(response.content == content, "thinking 空串、compaction 的 null、tool_use 的 input 都原样")
        #expect(response.stopReason == .toolUse)
        #expect(response.usage.inputTokens == 812 + 80000)
        #expect(response.usage.cacheWriteTokens == 3)
        #expect(response.usage.cacheReadTokens == 4096)
        #expect(response.usage.outputTokens == 211 + 900)
        #expect(response.toolUses.first?.name == "find_receipts")
    }

    @Test func stopReasonsMap() throws {
        let cases: [(String, AssistantCloudResponse.StopReason)] = [("end_turn", .endTurn), ("tool_use", .toolUse), ("max_tokens", .maxTokens),
                                                                   ("refusal", .refusal), ("pause_turn", .pauseTurn), ("stop_sequence", .stopSequence),
                                                                   ("model_context_window_exceeded", .other)]
        for (raw, expected) in cases {
            #expect(try RelayWire.response(from: AIF2FakeRelay.message(stop: raw).body).stopReason == expected)
        }
    }

    /// 回包顶层的 `model` 带出来（截图记账评测要核「答的是不是要的那个模型」）；没有 / 不是字符串 = nil；别的格不受影响。
    @Test func responseCarriesTheModelName() throws {
        let withModel = try RelayWire.response(from: AIF2FakeRelay.message().body)
        #expect(withModel.model == "claude-haiku-5-5")
        #expect(withModel.stopReason == .endTurn)
        #expect(withModel.text == "好")

        func message(model: AssistantJSON?) -> Data {
            var object: [String: AssistantJSON] = ["id": "msg_test", "type": "message", "role": "assistant",
                                                   "content": [["type": "text", "text": "好"]], "stop_reason": "end_turn",
                                                   "usage": ["input_tokens": 10, "output_tokens": 2]]
            object["model"] = model
            return AssistantJSON.object(object).renderedData()
        }
        #expect(try RelayWire.response(from: message(model: nil)).model == nil, "回包里没有 model")
        #expect(try RelayWire.response(from: message(model: 5)).model == nil, "不是字符串当没有")
        #expect(try RelayWire.response(from: message(model: "claude-haiku-5-5")).model == "claude-haiku-5-5")

        // 别处造的回复（测试里的假传输）不用管它：默认 nil；带不带它，回复就是不同的两份。
        let plain = AssistantCloudResponse(content: [], stopReason: .endTurn)
        #expect(plain.model == nil)
        #expect(plain != AssistantCloudResponse(content: [], stopReason: .endTurn, model: "claude-haiku-5-5"))
        #expect(plain == AssistantCloudResponse(content: [], stopReason: .endTurn, usage: AssistantUsage(), model: nil))
    }

    @Test func unreadableResponseIsMalformed() {
        #expect(throws: AssistantTransportError.malformed) { try RelayWire.response(from: Data("<html>".utf8)) }
        #expect(throws: AssistantTransportError.malformed) { try RelayWire.response(from: Data("{\"type\":\"message\"}".utf8)) }
    }

    // MARK: 错误码表（协议 §9）

    @Test func everyErrorCodeMapsToContractError() {
        let table: [(Int, String, AssistantTransportError)] = [
            (400, "invalid_json", .server(status: 400)),
            (400, "invalid_request", .server(status: 400)),
            (400, "field_not_allowed", .server(status: 400)),
            (400, "tool_not_allowed", .server(status: 400)),
            (400, "block_not_allowed", .server(status: 400)),
            (400, "challenge_invalid", .unauthorized),
            (400, "upstream_invalid_request", .contextTooLarge),
            (401, "unauthorized", .unauthorized),
            (401, "token_invalid", .unauthorized),
            (401, "token_expired", .unauthorized),
            (403, "device_unknown", .unauthorized),
            (403, "device_revoked", .unauthorized),
            (403, "attestation_invalid", .unauthorized),
            (403, "assertion_invalid", .unauthorized),
            (404, "not_found", .server(status: 404)),
            (413, "payload_too_large", .contextTooLarge),
            (415, "unsupported_media_type", .server(status: 415)),
            (422, "context_too_large", .contextTooLarge),
            (429, "rate_limited", .busy(retryAfter: 7)),
            (429, "too_many_concurrent", .busy(retryAfter: 7)),
            (429, "quota_requests_exceeded", .quotaExceeded(retryAfter: 7)),
            (429, "quota_tokens_exceeded", .quotaExceeded(retryAfter: 7)),
            (429, "registration_limited", .busy(retryAfter: 7)),
            (503, "budget_exhausted", .busy(retryAfter: 7)),
            (503, "upstream_rate_limited", .busy(retryAfter: 7)),
            (503, "upstream_busy", .busy(retryAfter: 7)),
            (502, "upstream_unavailable", .server(status: 502)),
            (502, "upstream_unreachable", .offline),
            (504, "upstream_timeout", .offline),
            (502, "upstream_bad_output", .malformed),
            (503, "relay_misconfigured", .server(status: 503)),
            (500, "internal_error", .server(status: 500)),
            (418, "some_future_code", .server(status: 418)),
        ]
        for (status, code, expected) in table {
            let got = RelayWire.error(status: status, code: code, retryAfter: 7)
            if got != expected { Issue.record("\(status) \(code) → \(got)，应为 \(expected)") }
        }
        #expect(table.count == 33)
    }

    @Test func errorsWithoutCodeFallBackToStatus() {
        #expect(RelayWire.error(status: 401, code: nil, retryAfter: nil) == .unauthorized)
        #expect(RelayWire.error(status: 413, code: nil, retryAfter: nil) == .contextTooLarge)
        #expect(RelayWire.error(status: 429, code: nil, retryAfter: 3) == .busy(retryAfter: 3))
        #expect(RelayWire.error(status: 504, code: nil, retryAfter: nil) == .offline)
        #expect(RelayWire.error(status: 502, code: nil, retryAfter: nil) == .server(status: 502))
    }

    /// 没带 `code` 的 403 = 服务器前面那层代理（Cloudflare）自己回的网页，不是我们的服务器：当「现在连不上」，⛔ 不当「这台设备用不了」
    /// （POST-1.0 1.9；RULINGS H5-150）。带 code 的 403 一个都没变（上面那张表钉着）；没带 code 的 401 照旧 `unauthorized`（上面那条钉着）。
    @Test func aForbiddenWithoutCodeIsOfflineNotUnauthorized() {
        #expect(RelayWire.error(status: 403, code: nil, retryAfter: nil) == .offline)
        #expect(RelayWire.error(status: 403, code: nil, retryAfter: 30) == .offline, "带不带 Retry-After 都一样")
        for code in ["device_revoked", "device_unknown", "attestation_invalid", "assertion_invalid"] {
            #expect(RelayWire.error(status: 403, code: code, retryAfter: nil) == .unauthorized, "\(code)")
        }
        for code in RelayWire.subscriptionRejections.sorted() {
            #expect(RelayWire.error(status: 403, code: code, retryAfter: nil) == .subscriptionRejected, "\(code)")
        }
    }

    // MARK: 两种哈希（协议 §4 / §5）

    @Test func attestationHashIsSHA256OfChallengeUTF8() {
        let challenge = "AQAAAZ-opaque_challenge"
        #expect(AppAttestClient.attestationClientDataHash(challenge: challenge) == Data(SHA256.hash(data: Data(challenge.utf8))))
        #expect(AppAttestClient.attestationClientDataHash(challenge: challenge).count == 32)
    }

    @Test func sessionClientDataIsTheJSONObject() throws {
        // 第三轮 RS1：多一格 `transaction_sha256`（订阅凭据的摘要，协议 §5）；键按字母序。
        let data = AppAttestClient.sessionClientData(challenge: "ch-9", transactionJWS: "abc")
        #expect(String(decoding: data, as: UTF8.self)
                == "{\"challenge\":\"ch-9\",\"purpose\":\"session\",\"transaction_sha256\":\"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad\"}")
        let parsed = try AssistantJSON.parse(data)
        #expect(parsed["challenge"]?.stringValue == "ch-9")
        #expect(parsed["purpose"]?.stringValue == "session")
    }
}
