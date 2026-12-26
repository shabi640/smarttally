//
//  AIFXATransportTests.swift
//  financeTests · v7 AI 接口批 · 修复 FX-A：传输那一层的联网同意闸、握手失败的记号、读进来的数字原样回传
//
//  对应 docs/v7/ai/FXA-NOTES.md 的 R1-1 / R3-01（传输一层）、R3-12（握手记号）、R3-05（数字）。
//  `RelayTransport` 经 F2 的 `URLProtocol` 桩 + 假转发服务 + 假 App Attest 跑；⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
struct AIFXATransportTests {

    /// 一只带同意闸的 `RelayTransport`（其余同 `AIF2Rig`）。
    private func gated(_ relay: AIF2FakeRelay, allowed: @escaping @Sendable () -> Bool) -> RelayTransport {
        let clock = AIF2Clock(Date(timeIntervalSince1970: 1_795_000_000))
        return RelayTransport(config: RelayConfig(baseURL: AIF2Rig.base), session: AIF2StubProtocol.session(),
                              attest: AppAttestClient(service: AIF2FakeAttest(), keys: AIF2MemoryKeyStore()),
                              clock: { clock.now }, subscription: AIF2FakeSubscription().access, allowed: allowed)
    }

    // MARK: R1-1 / R3-01 · 传输一层

    /// 同意不是「同意」：一个字节都不发（连握手的挑战都不领），回 `consentWithdrawn`。
    @Test func nothingLeavesTheDeviceWhenConsentIsNotGranted() async {
        let relay = AIF2FakeRelay.install()
        let transport = gated(relay, allowed: { false })
        await #expect(throws: AssistantTransportError.consentWithdrawn) { try await transport.send(AIF2Rig.toolsRequest()) }
        await #expect(throws: AssistantTransportError.consentWithdrawn) { try await transport.send(AIF2Rig.extractRequest()) }
        #expect(relay.requests.isEmpty, "没同意：握手、掌柜请求一个都不许发")
    }

    /// 第一发出去之后才撤回（401 要重握手再重发）：重握手、重发都不许再发。
    @Test func aWithdrawalAfterTheFirstSendStopsTheReHandshakeAndTheResend() async {
        let relay = AIF2FakeRelay.install()
        relay.keeperReplies = [.error(401, "token_expired")]
        let transport = gated(relay, allowed: { relay.requests(to: "/v1/keeper/messages").isEmpty })
        await #expect(throws: AssistantTransportError.consentWithdrawn) { try await transport.send(AIF2Rig.toolsRequest()) }
        #expect(relay.requests(to: "/v1/keeper/messages").count == 1, "撤回之后又重发了一次")
        #expect(relay.requests(to: "/v1/session").count == 1, "撤回之后又去换了令牌")
    }

    /// 上游输出坏了要原样重发一次：撤回之后不重发。
    @Test func aWithdrawalStopsTheBadOutputResend() async {
        let relay = AIF2FakeRelay.install()
        relay.keeperReplies = [.error(502, "upstream_bad_output")]
        let transport = gated(relay, allowed: { relay.requests(to: "/v1/keeper/messages").isEmpty })
        await #expect(throws: AssistantTransportError.consentWithdrawn) { try await transport.send(AIF2Rig.extractRequest()) }
        #expect(relay.requests(to: "/v1/keeper/messages").count == 1)
    }

    // MARK: R3-12 · 握手失败的记号

    /// 服务器配错（证明一再不过）：握手失败之后冷却期内每一句都直接报冷却那一档（第四轮 W7b：`handshakeCooldown(until:)`，带上到点的时刻；
    /// 原来报的还是 `unauthorized`），⛔ 不再领挑战、不再建新 key；过了冷却期照常再试。
    @Test func aFailedHandshakeIsNotRetriedDuringTheCooldown() async throws {
        let rig = AIF2Rig()
        rig.relay.registerReplies = [.error(403, "attestation_invalid"), .error(403, "attestation_invalid")]
        await #expect(throws: AssistantTransportError.unauthorized) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        let requestsAfterFailure = rig.relay.requests.count
        let keysAfterFailure = rig.attest.generatedKeys
        let until = rig.clock.now.addingTimeInterval(RelayAuthenticator.handshakeCooldown)
        await #expect(throws: AssistantTransportError.handshakeCooldown(until: until)) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        await #expect(throws: AssistantTransportError.handshakeCooldown(until: until)) { try await rig.transport.send(AIF2Rig.toolsRequest()) }
        #expect(rig.relay.requests.count == requestsAfterFailure, "冷却期里又走了一遍握手")
        #expect(rig.attest.generatedKeys == keysAfterFailure, "冷却期里又建了新 key")

        rig.clock.advance(RelayAuthenticator.handshakeCooldown + 1)
        let response = try await rig.transport.send(AIF2Rig.extractRequest())     // 服务器修好了（假服务不再拒）
        #expect(response.text == "好")
        #expect(rig.relay.requests.count > requestsAfterFailure)
    }

    /// 没网（握手中途）不留记号：下一句照常再试。
    @Test func anOfflineHandshakeLeavesNoMark() async throws {
        let rig = AIF2Rig()
        rig.relay.challengeReplies = [.offline()]
        await #expect(throws: AssistantTransportError.offline) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        let response = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(response.text == "好")
    }

    // MARK: R3-05 · 读进来的数字原样回传，App 自己拼的照旧干净

    /// 大整数、高精度小数、科学计数：解析之后再渲染，值一点不变（`AIR3CloudPathDefectTests.modelWrittenNumbersSurviveTheEcho` 之外的三种）。
    @Test(arguments: ["9007199254740993", "0.1234567890123456789", "1.5e-7", "37.300000000000004", "-12345678901234567890"])
    func parsedNumbersKeepTheirValueWhenRenderedAgain(_ literal: String) throws {
        let parsed = try AssistantJSON.parse("{\"amount\":\(literal)}")
        let echoed = parsed.rendered()
        let original = try #require(Decimal(string: literal, locale: Locale(identifier: "en_US_POSIX")))
        let text = String(echoed.dropFirst("{\"amount\":".count).dropLast())
        let back = try #require(Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")))
        if literal == "37.300000000000004" || literal == "1.5e-7" {
            // 双精度：比的是解析回来的 Double（Swift 最短往返写法，`1.5e-07` 与 `1.5e-7` 是同一个数）。
            #expect(Double(text) == Double(literal), "回传的数变了：\(literal) → \(text)")
        } else {
            #expect(back == original, "回传的数变了：\(literal) → \(text)")
        }
    }

    /// 规范写法不改值的数（整数、≤ 4 位小数）解析出来还是 `.number`，字节与改之前逐字节相同。
    @Test func shortNumbersStillRenderTheCanonicalWay() throws {
        let parsed = try AssistantJSON.parse(#"{"a":4.6,"b":32,"c":1.0,"d":73.8,"e":-0.0,"f":1180}"#)
        #expect(parsed.rendered() == #"{"a":4.6,"b":32,"c":1,"d":73.8,"e":0,"f":1180}"#)
        #expect(parsed["a"] == .number(4.6))
    }

    /// App 自己拼的 `.number` 照旧收掉浮点尾巴；解析来的与字面量按数值相等；取值两种都认。
    @Test func appBuiltNumbersStayCleanAndParsedOnesCompareByValue() throws {
        let sum: Double = 20.1 + 17.2                                     // 37.300000000000004
        #expect(AssistantJSON.number(sum).rendered() == "37.3")
        let parsed = try AssistantJSON.parse("33.333333")
        #expect(parsed == .number(33.333333))
        #expect(parsed.rendered() == "33.333333")
        #expect(parsed.doubleValue == 33.333333)
        let big = try AssistantJSON.parse("9007199254740993")
        #expect(big.rendered() == "9007199254740993")
        #expect(big.intValue == nil)                                       // ≥ 1e15 不当整数用（与改之前同一条线）
        let set: Set<AssistantJSON> = [parsed, .number(33.333333)]
        #expect(set.count == 1)
    }
}
