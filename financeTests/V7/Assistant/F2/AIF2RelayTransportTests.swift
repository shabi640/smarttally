//
//  AIF2RelayTransportTests.swift
//  financeTests · v7 AI 接口批 · 单元 F2：`RelayTransport` 经 `URLProtocol` 桩跑完整的握手与掌柜请求
//
//  假转发服务照 `relay/PROTOCOL.md` 回放（`AIF2FakeRelay`），App Attest 用假服务（`AIF2FakeAttest`），钥匙串用内存版。
//  覆盖：没配置、首次握手三步各发了什么、令牌复用 / 过期前换新、401 重握手一次（再拒就报错）、登记 409 / 证明没过 / 设备没登记 / 停用、
//  苹果服务连不上、开发旁路（DEBUG）、每种错误体 → 对的 `AssistantTransportError`、`upstream_bad_output` 重发一次、没网、并发只握一次手、
//  握手进行中任务被取消（截止已过）⇒ 掌柜那一发不出门（独立审查 P2-1）。
//

import Testing
import Foundation
import CryptoKit
@testable import finance

@Suite(.v7Serial)
struct AIF2RelayTransportTests {

    private static let handshakePaths = ["/v1/attest/challenge", "/v1/attest/register", "/v1/attest/challenge", "/v1/session"]

    // MARK: 没配置

    @Test func notConfiguredWhenNoHTTPSBase() async {
        let none = AIF2Rig(base: nil)
        await #expect(throws: AssistantTransportError.notConfigured) { try await none.transport.send(AIF2Rig.extractRequest()) }
        let plain = AIF2Rig(base: URL(string: "http://relay.example.test"))
        await #expect(throws: AssistantTransportError.notConfigured) { try await plain.transport.send(AIF2Rig.extractRequest()) }
        #expect(plain.relay.requests.isEmpty, "没配置：一个请求都不发")
        #expect(plain.attest.generatedKeys == 0)
    }

    // MARK: 首次握手

    @Test func firstSendRegistersThenExchangesTokenThenSends() async throws {
        let rig = AIF2Rig()
        let response = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(response.text == "好")
        #expect(rig.relay.paths == Self.handshakePaths + ["/v1/keeper/messages"])
        #expect(rig.relay.requests.allSatisfy { $0.method == "POST" && $0.url.query == nil && $0.url.scheme == "https" })

        // 第一步：挑战没有请求体
        #expect(rig.relay.requests[0].body.isEmpty)

        // 第二步：登记 {key_id, attestation, challenge}；attestKey 的 clientDataHash = SHA256(UTF-8("ch-1"))
        let keyId = AIF2FakeAttest.keyId(1)
        let register = try #require(rig.relay.requests[1].json)
        #expect(register.keys == ["key_id", "attestation", "challenge"])
        #expect(register["key_id"]?.stringValue == keyId, "key id 原样（generateKey 给的 base64）")
        #expect(register["attestation"]?.stringValue == AIF2FakeAttest.attestation(keyId).base64EncodedString())
        #expect(register["challenge"]?.stringValue == "ch-1")
        #expect(rig.relay.requests[1].headers["Content-Type"] == "application/json")
        #expect(rig.attest.attestCalls.count == 1)
        #expect(rig.attest.attestCalls.first?.hash == Data(SHA256.hash(data: Data("ch-1".utf8))))

        // 第三步：换会话票 {key_id, assertion, client_data, subscription}；签的就是上传的那串 client_data，里面写着订阅凭据的摘要
        let session = try #require(rig.relay.requests[3].json)
        #expect(session.keys == ["key_id", "assertion", "client_data", "subscription"])
        #expect(session["key_id"]?.stringValue == keyId)
        #expect(session["assertion"]?.stringValue == Data("assertion-1".utf8).base64EncodedString())
        #expect(session["subscription"] == ["transaction": .string(AIF2FakeSubscription.transactionJWS)], "只带交易 JWS")
        let clientData = try #require(Data(base64Encoded: session["client_data"]?.stringValue ?? ""))
        let parsed = try AssistantJSON.parse(clientData)
        #expect(parsed.keys == ["challenge", "purpose", "transaction_sha256"])
        #expect(parsed["challenge"]?.stringValue == "ch-2")
        #expect(parsed["purpose"]?.stringValue == "session")
        #expect(parsed["transaction_sha256"]?.stringValue == AppAttestClient.sha256Hex(Data(AIF2FakeSubscription.transactionJWS.utf8)))
        #expect(rig.attest.assertCalls.first?.hash == Data(SHA256.hash(data: clientData)))

        // 掌柜：Bearer 令牌、JSON、请求体就是 RelayWire.body；带逐请求签名的两个头（细节在 AIRS1RelaySubscriptionTests）
        let keeper = rig.relay.requests[4]
        #expect(keeper.headers["Authorization"] == "Bearer tok-1")
        #expect(keeper.headers["Content-Type"] == "application/json")
        #expect(keeper.json == RelayWire.body(for: AIF2Rig.extractRequest()))
        #expect(keeper.headers[RelayAuthenticator.assertionHeader] == Data("assertion-2".utf8).base64EncodedString())
        #expect(keeper.headers[RelayAuthenticator.timestampHeader] == "1795000000000")

        // 钥匙串里只有 key id + 登记过；令牌只在内存
        #expect(rig.keys.load() == AppAttestStoredKey(keyId: keyId, registered: true))
        let token = await rig.transport.authenticator.currentToken
        #expect(token?.value == "tok-1")
        #expect(token?.expiresAt == rig.clock.now.addingTimeInterval(3600))
    }

    @Test func wireBodyHasNoPinnedFields() async throws {
        let rig = AIF2Rig()
        _ = try await rig.transport.send(AIF2Rig.toolsRequest())
        let keeper = try #require(rig.relay.requests(to: "/v1/keeper/messages").first?.json)
        #expect(keeper.keys == ["route", "conversation_id", "request"])
        let inner = try #require(keeper["request"])
        #expect(inner.keys.isSubset(of: ["system", "tools", "messages", "tool_choice", "output_config"]))
        for pinned in ["model", "max_tokens", "thinking", "betas", "context_management", "temperature", "top_p", "top_k", "stream"] {
            #expect(inner[pinned] == nil, "被钉死的 \(pinned) 不该出现")
        }
        #expect(rig.relay.requests(to: "/v1/keeper/messages").first?.headers["anthropic-beta"] == nil)
    }

    // MARK: 令牌复用与换新

    @Test func tokenIsReusedUntilNearExpiry() async throws {
        let rig = AIF2Rig()
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.relay.paths.count == 6, "第二次直接发，不再握手")
        rig.clock.advance(3600 - 61)
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.relay.paths.count == 7, "离过期还有 61 秒：照用")
        rig.clock.advance(2)
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(Array(rig.relay.paths.suffix(3)) == ["/v1/attest/challenge", "/v1/session", "/v1/keeper/messages"],
                "进了最后 60 秒：主动换新，不再登记")
        #expect(rig.relay.requests(to: "/v1/attest/register").count == 1, "一次安装只登记一次")
        #expect(rig.relay.requests.last?.headers["Authorization"] == "Bearer tok-2")
    }

    @Test func registeredKeyInKeychainSkipsRegistration() async throws {
        let keyId = AIF2FakeAttest.keyId(7)
        let rig = AIF2Rig(keys: AIF2MemoryKeyStore(AppAttestStoredKey(keyId: keyId, registered: true)))
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.relay.paths == ["/v1/attest/challenge", "/v1/session", "/v1/keeper/messages"])
        #expect(rig.attest.generatedKeys == 0)
        #expect(rig.relay.requests[1].json?["key_id"]?.stringValue == keyId)
    }

    // MARK: 401 重握手一次

    @Test func expiredTokenReHandshakesOnceAndResendsSameBody() async throws {
        let rig = AIF2Rig()
        rig.relay.keeperReplies = [.error(401, "token_expired")]
        let response = try await rig.transport.send(AIF2Rig.toolsRequest())
        #expect(response.stopReason == .endTurn)
        let keepers = rig.relay.requests(to: "/v1/keeper/messages")
        #expect(keepers.count == 2)
        #expect(keepers[0].body == keepers[1].body, "重发的是同一个请求")
        #expect(keepers[0].headers["Authorization"] == "Bearer tok-1")
        #expect(keepers[1].headers["Authorization"] == "Bearer tok-2")
        #expect(rig.relay.requests(to: "/v1/attest/register").count == 1)
    }

    @Test func rejectedTwiceIsUnauthorizedNoEndlessRetry() async {
        let rig = AIF2Rig()
        rig.relay.keeperReplies = [.error(401, "token_invalid"), .error(401, "token_invalid"), .error(401, "token_invalid")]
        await #expect(throws: AssistantTransportError.unauthorized) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests(to: "/v1/keeper/messages").count == 2)
        #expect(rig.relay.requests(to: "/v1/session").count == 2)
    }

    @Test func keeperDeviceUnknownReRegistersWithNewKey() async throws {
        let rig = AIF2Rig()
        rig.relay.keeperReplies = [.error(403, "device_unknown")]
        rig.relay.sessionReplies = [.json(200, ["token": "tok-a", "expires_in": 3600]), .error(403, "device_unknown")]
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.attest.generatedKeys == 2, "服务器丢了登记：新建一把 key 重新登记")
        #expect(rig.relay.requests(to: "/v1/attest/register").count == 2)
        #expect(rig.keys.load() == AppAttestStoredKey(keyId: AIF2FakeAttest.keyId(2), registered: true))
    }

    @Test func revokedDeviceStopsImmediately() async {
        let rig = AIF2Rig()
        rig.relay.sessionReplies = [.error(403, "device_revoked")]
        await #expect(throws: AssistantTransportError.unauthorized) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests(to: "/v1/session").count == 1, "停用了：不重试")
        #expect(rig.relay.requests(to: "/v1/keeper/messages").isEmpty)
        #expect(rig.attest.generatedKeys == 1, "也不换 key 绕闸")
    }

    // MARK: 登记的几种失败

    @Test func alreadyRegisteredCountsAsRegistered() async throws {
        let rig = AIF2Rig()
        rig.relay.registerReplies = [.error(409, "device_already_registered")]
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.keys.load()?.registered == true)
        #expect(rig.relay.paths == Self.handshakePaths + ["/v1/keeper/messages"])
    }

    @Test func attestationInvalidTriesOneNewKeyThenGivesUp() async throws {
        let ok = AIF2Rig()
        ok.relay.registerReplies = [.error(403, "attestation_invalid")]
        _ = try await ok.transport.send(AIF2Rig.extractRequest())
        #expect(ok.attest.generatedKeys == 2)
        #expect(ok.keys.load()?.keyId == AIF2FakeAttest.keyId(2))

        let bad = AIF2Rig()
        bad.relay.registerReplies = [.error(403, "attestation_invalid"), .error(403, "attestation_invalid")]
        await #expect(throws: AssistantTransportError.unauthorized) { try await bad.transport.send(AIF2Rig.extractRequest()) }
        #expect(bad.relay.requests(to: "/v1/attest/register").count == 2, "新 key 只换一次")
        #expect(bad.relay.requests(to: "/v1/keeper/messages").isEmpty)
        #expect(bad.keys.load()?.registered == false)
    }

    @Test func challengeInvalidRetriesOnce() async throws {
        let rig = AIF2Rig()
        rig.relay.registerReplies = [.error(400, "challenge_invalid")]
        rig.relay.sessionReplies = [.error(400, "challenge_invalid")]
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.relay.requests(to: "/v1/attest/register").count == 2)
        #expect(rig.relay.requests(to: "/v1/session").count == 2)
    }

    @Test func registrationLimitedIsBusy() async {
        let rig = AIF2Rig()
        rig.relay.registerReplies = [.error(429, "registration_limited", retryAfter: 5000, header: 5000)]
        await #expect(throws: AssistantTransportError.busy(retryAfter: 5000)) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.keys.load()?.registered == false, "没登记上：下次还会登记")
    }

    @Test func staleKeyAfterReinstallIsReplaced() async throws {
        // 钥匙串里留着上一次安装的 key id，系统已经不认（generateAssertion 报 invalidKey）。
        let rig = AIF2Rig(keys: AIF2MemoryKeyStore(AppAttestStoredKey(keyId: AIF2FakeAttest.keyId(99), registered: true)))
        rig.attest.assertErrors = [AIF2FakeAttest.dcError(.invalidKey)]
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.attest.generatedKeys == 1)
        #expect(rig.keys.load() == AppAttestStoredKey(keyId: AIF2FakeAttest.keyId(1), registered: true))
        #expect(rig.relay.requests(to: "/v1/attest/register").count == 1)
    }

    @Test func appleAttestServiceUnavailableIsOffline() async {
        let rig = AIF2Rig()
        rig.attest.attestErrors = [AIF2FakeAttest.dcError(.serverUnavailable)]
        await #expect(throws: AssistantTransportError.offline) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests(to: "/v1/attest/register").isEmpty)
        #expect(rig.keys.load()?.keyId == AIF2FakeAttest.keyId(1), "留着同一把 key 下次再试（苹果建议同 key 重试）")
    }

    // MARK: 不支持 App Attest

    @Test func unsupportedWithoutBypassIsUnauthorized() async {
        let rig = AIF2Rig(supported: false)
        await #expect(throws: AssistantTransportError.unauthorized) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests.isEmpty)
    }

    #if DEBUG
    @Test func unsupportedInDebugUsesBypassToken() async throws {
        let rig = AIF2Rig(supported: false, bypass: "bypass-placeholder")
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.relay.paths == ["/v1/keeper/messages"], "旁路：不握手")
        #expect(rig.relay.requests[0].headers["Authorization"] == "Bearer bypass-placeholder")

        // 旁路令牌被拒：没有可换的，直接报
        rig.relay.keeperReplies = [.error(401, "token_invalid")]
        await #expect(throws: AssistantTransportError.unauthorized) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.paths == ["/v1/keeper/messages", "/v1/keeper/messages"])
    }
    #endif

    @Test func bypassIsIgnoredWhenAppAttestIsSupported() async throws {
        let rig = AIF2Rig(bypass: "bypass-placeholder")
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.relay.requests.last?.headers["Authorization"] == "Bearer tok-1")
    }

    // MARK: 掌柜的错误体 → 传输错

    @Test func keeperErrorBodiesMapToTransportErrors() async throws {
        let cases: [(AIF2Reply, AssistantTransportError)] = [
            (.error(422, "context_too_large"), .contextTooLarge),
            (.error(413, "payload_too_large"), .contextTooLarge),
            (.error(429, "quota_requests_exceeded", retryAfter: 3600, header: 3600), .quotaExceeded(retryAfter: 3600)),
            (.error(429, "quota_tokens_exceeded", retryAfter: 100), .quotaExceeded(retryAfter: 100)),
            (.error(429, "rate_limited", header: 12), .busy(retryAfter: 12)),
            (.error(429, "too_many_concurrent", retryAfter: 1), .busy(retryAfter: 1)),
            (.error(503, "upstream_busy", retryAfter: 30), .busy(retryAfter: 30)),
            (.error(503, "upstream_rate_limited", retryAfter: 20), .busy(retryAfter: 20)),
            (.error(503, "budget_exhausted", retryAfter: 900), .busy(retryAfter: 900)),
            (.error(502, "upstream_unreachable"), .offline),
            (.error(504, "upstream_timeout", retryAfter: 10), .offline),
            (.error(502, "upstream_unavailable"), .server(status: 502)),
            (.error(503, "relay_misconfigured"), .server(status: 503)),
            (.error(500, "internal_error"), .server(status: 500)),
            (.error(400, "field_not_allowed"), .server(status: 400)),
            (.error(400, "upstream_invalid_request"), .contextTooLarge),
            (.error(403, "device_revoked"), .unauthorized),
            (AIF2Reply(status: 502, headers: ["Content-Type": "text/html"], body: Data("<html>bad gateway</html>".utf8)), .server(status: 502)),
            (AIF2Reply(status: 200, body: Data("not json".utf8)), .malformed),
            (.offline(.notConnectedToInternet), .offline),
            (.offline(.timedOut), .offline),
            (.offline(.cannotFindHost), .offline),
            (.offline(.cancelled), .cancelled),
        ]
        let rig = AIF2Rig()
        _ = try await rig.transport.send(AIF2Rig.extractRequest())   // 先握好手，下面每条只打掌柜
        for (reply, expected) in cases {
            rig.relay.keeperReplies = [reply]
            do {
                _ = try await rig.transport.send(AIF2Rig.extractRequest())
                Issue.record("\(reply.status) 应该报 \(expected)，却成功了")
            } catch let error as AssistantTransportError {
                if error != expected { Issue.record("\(reply.status) \(String(decoding: reply.body, as: UTF8.self)) → \(error)，应为 \(expected)") }
            } catch {
                Issue.record("抛了契约之外的错：\(error)")
            }
        }
        #expect(rig.relay.requests(to: "/v1/session").count == 1, "这些错误都不触发重握手")
    }

    @Test func badOutputIsResentOnce() async throws {
        let rig = AIF2Rig()
        rig.relay.keeperReplies = [.error(502, "upstream_bad_output")]
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.relay.requests(to: "/v1/keeper/messages").count == 2)

        rig.relay.keeperReplies = [.error(502, "upstream_bad_output"), .error(502, "upstream_bad_output")]
        await #expect(throws: AssistantTransportError.malformed) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests(to: "/v1/keeper/messages").count == 4)
    }

    @Test func offlineDuringHandshake() async {
        let rig = AIF2Rig()
        rig.relay.challengeReplies = [.offline()]
        await #expect(throws: AssistantTransportError.offline) { try await rig.transport.send(AIF2Rig.extractRequest()) }
    }

    // MARK: 并发

    @Test func concurrentSendsShareOneHandshake() async throws {
        let rig = AIF2Rig()
        let transport = rig.transport
        try await withThrowingTaskGroup(of: AssistantCloudResponse.self) { group in
            for _ in 0..<3 { group.addTask { try await transport.send(AIF2Rig.extractRequest()) } }
            for try await _ in group {}
        }
        #expect(rig.relay.requests(to: "/v1/attest/register").count == 1)
        #expect(rig.relay.requests(to: "/v1/session").count == 1)
        #expect(rig.relay.requests(to: "/v1/keeper/messages").count == 3)
        #expect(rig.attest.generatedKeys == 1)
    }

    // MARK: 取消

    /// 截止已过（调用方取消了任务）：等握手的那一跳（`task.value`）不响应取消，握手回来时任务早已被取消；`send` 在真正 `http.post` 之前再查一次取消，
    /// 报 `cancelled`、掌柜那一路的请求桩收到 0 次。握手那一段是已经在路上的，不算。
    /// 先后用续体控制（不睡 12 秒）：握手停在「换票」那一步的签名上 → 取消任务 → 放行握手。
    @Test func aTaskCancelledDuringTheHandshakeSendsNoKeeperRequest() async {
        let relay = AIF2FakeRelay.install()
        let attest = AIF2GatedAttest()
        let clock = AIF2Clock(Date(timeIntervalSince1970: 1_795_000_000))
        let transport = RelayTransport(config: RelayConfig(baseURL: AIF2Rig.base, devBypassToken: nil), session: AIF2StubProtocol.session(),
                                       attest: AppAttestClient(service: attest, keys: AIF2MemoryKeyStore()), clock: { clock.now },
                                       subscription: AIF2FakeSubscription().access, allowed: { true },
                                       consentRegion: { .us }, onServerRegion: { _ in })

        let sending = Task { () -> AssistantCloudResponse in
            try await transport.send(AIF2Rig.extractRequest())
        }
        await attest.gate.waitUntilArrived()    // 握手走到「换票」那一步的签名，停住了
        sending.cancel()                        // 截止到了：任务被取消
        attest.gate.open()                      // 握手继续、跑完
        let outcome = await sending.result

        switch outcome {
        case .success:
            Issue.record("已取消的任务不该拿到掌柜的回复")
        case .failure(let error):
            let transportError = error as? AssistantTransportError
            #expect(transportError == AssistantTransportError.cancelled, "报取消，和循环开头那一道同一个错")
        }
        #expect(relay.requests(to: "/v1/session").count == 1, "握手那一发是已经在路上的")
        #expect(relay.requests(to: "/v1/keeper/messages").isEmpty, "截止已过 ⇒ 掌柜那一发一个字节都没出门")
    }

    /// 反面：没取消的任务照旧发（同样停一下再放行，只是不取消）。
    @Test func aTaskThatIsNotCancelledStillSendsAfterTheSameWait() async throws {
        let relay = AIF2FakeRelay.install()
        let attest = AIF2GatedAttest()
        let clock = AIF2Clock(Date(timeIntervalSince1970: 1_795_000_000))
        let transport = RelayTransport(config: RelayConfig(baseURL: AIF2Rig.base, devBypassToken: nil), session: AIF2StubProtocol.session(),
                                       attest: AppAttestClient(service: attest, keys: AIF2MemoryKeyStore()), clock: { clock.now },
                                       subscription: AIF2FakeSubscription().access, allowed: { true },
                                       consentRegion: { .us }, onServerRegion: { _ in })

        let sending = Task { () -> AssistantCloudResponse in
            try await transport.send(AIF2Rig.extractRequest())
        }
        await attest.gate.waitUntilArrived()
        attest.gate.open()
        let response = try await sending.value
        #expect(response.text == "好")
        #expect(relay.requests(to: "/v1/keeper/messages").count == 1)
    }
}

// MARK: - 取消测试用的件

/// 一道门：被拦的一方 `pass()` 先报「到了」再等开门；测试这一头 `waitUntilArrived()` 等它到、`open()` 放行（门开着时 `pass()` 直接过）。
private final class AIF2CancelGate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var hasArrived = false
    private var closedWaiters: [CheckedContinuation<Void, Never>] = []
    private var arrivalWaiters: [CheckedContinuation<Void, Never>] = []

    func pass() async {
        let toWake: [CheckedContinuation<Void, Never>] = self.lock.withLock {
            self.hasArrived = true
            let waiting = self.arrivalWaiters
            self.arrivalWaiters = []
            return waiting
        }
        for waiter in toWake { waiter.resume() }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let openNow: Bool = self.lock.withLock {
                if self.isOpen { return true }
                self.closedWaiters.append(continuation)
                return false
            }
            if openNow { continuation.resume() }
        }
    }

    func waitUntilArrived() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let alreadyThere: Bool = self.lock.withLock {
                if self.hasArrived { return true }
                self.arrivalWaiters.append(continuation)
                return false
            }
            if alreadyThere { continuation.resume() }
        }
    }

    func open() {
        let toWake: [CheckedContinuation<Void, Never>] = self.lock.withLock {
            self.isOpen = true
            let waiting = self.closedWaiters
            self.closedWaiters = []
            return waiting
        }
        for waiter in toWake { waiter.resume() }
    }
}

/// 假 App Attest 的包装：第一次 `generateAssertion`（握手里「换票」那一步的签名）停在 `gate` 上，其余原样转给 `AIF2FakeAttest`。
private final class AIF2GatedAttest: AppAttestService, @unchecked Sendable {
    let gate = AIF2CancelGate()
    private let inner = AIF2FakeAttest()
    private let lock = NSLock()
    private var assertionCalls = 0

    var isSupported: Bool { inner.isSupported }

    func generateKey() async throws -> String {
        try await inner.generateKey()
    }

    func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data {
        try await inner.attestKey(keyId, clientDataHash: clientDataHash)
    }

    func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data {
        let call: Int = self.lock.withLock {
            self.assertionCalls += 1
            return self.assertionCalls
        }
        if call == 1 { await gate.pass() }
        return try await inner.generateAssertion(keyId, clientDataHash: clientDataHash)
    }
}
