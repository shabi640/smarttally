//
//  AIRS1RelaySubscriptionTests.swift
//  financeTests · v7 第三轮 · 单元 RS1：转发客户端这一侧的订阅凭据与逐请求签名（协议 relay/PROTOCOL.md §5 / §8.0 / §9）
//
//  `RelayTransport` 经 F2 的 `URLProtocol` 桩 + 假转发服务 + 假 App Attest + 假订阅（`AIF2FakeSubscription`）跑。
//  ⛔ 不连网、不出现任何真凭据：交易 JWS 是 "fake.transaction.jws-1" 这类假串，令牌是 "tok-1"。
//  覆盖：拿不到凭据就一个字节不发；建会话带凭据、设备签名盖住它；每一发掌柜请求都现签（重握手后、坏输出重发也是）；
//  时间戳按服务器的钟；订阅换了一笔 / 没了，手里的票不再用；服务器说订阅不行 ⇒ 刷新快照、不重试、冷却只认同一份凭据
//  （刷新之后凭据变了的那一种——续期之后的头一句——第四轮 W6 起重握一次，见 `AIW6RelayRenewalTests`）；
//  新错误码各落到哪一档；开发旁路不签名、不要凭据。
//

import Testing
import Foundation
import CryptoKit
@testable import finance

@Suite(.v7Serial)
struct AIRS1RelaySubscriptionTests {

    private static let keeper = "/v1/keeper/messages"

    /// 这一发的签名头签的是不是「这次请求」：照协议 §8.0 重拼 client_data，和假 App Attest 收到的哈希对。
    private func expectSigned(_ recorded: AIF2Recorded, token: String, assertCall: (keyId: String, hash: Data), keyId: String,
                              _ note: Comment) throws {
        let timestamp = try #require(recorded.headers[RelayAuthenticator.timestampHeader])
        let clientData = AppAttestClient.requestClientData(method: "POST", path: Self.keeper, body: recorded.body, token: token, timestampMs: timestamp)
        #expect(assertCall.hash == Data(SHA256.hash(data: clientData)), note)
        #expect(assertCall.keyId == keyId, note)
        #expect(recorded.headers["Authorization"] == "Bearer \(token)", note)
    }

    // MARK: client_data 的写法（与转发服务那头逐字节对拍的参照）

    @Test func requestClientDataIsSixLinesInAFixedOrder() {
        let data = AppAttestClient.requestClientData(method: "post", path: Self.keeper, body: Data("{}".utf8), token: "tok", timestampMs: "1700000000000")
        let lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
        #expect(lines.count == 6)
        #expect(lines[0] == "ST-RELAY-REQ-1")
        #expect(lines[1] == "POST", "方法大写")
        #expect(lines[2] == "/v1/keeper/messages")
        #expect(lines[3] == "44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a", "SHA256(\"{}\") 的小写十六进制")
        #expect(lines[4] == AppAttestClient.sha256Hex(Data("tok".utf8)))
        #expect(lines[5] == "1700000000000")
        #expect(AppAttestClient.sha256Hex(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test func sessionClientDataCarriesTheCredentialDigest() throws {
        let data = AppAttestClient.sessionClientData(challenge: "ch-9", transactionJWS: "a.b.c")
        #expect(String(decoding: data, as: UTF8.self)
                == #"{"challenge":"ch-9","purpose":"session","transaction_sha256":"\#(AppAttestClient.sha256Hex(Data("a.b.c".utf8)))"}"#)
    }

    // MARK: 拿不到凭据：一个字节都不发

    @Test func noCredentialsMeansNothingLeavesTheDevice() async {
        let rig = AIF2Rig(subscription: AIF2FakeSubscription(nil))
        await #expect(throws: AssistantTransportError.consentWithdrawn) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        await #expect(throws: AssistantTransportError.consentWithdrawn) { try await rig.transport.send(AIF2Rig.toolsRequest()) }
        #expect(rig.relay.requests.isEmpty, "没有订阅凭据：挑战、登记、换票、掌柜请求一个都不许发")
        #expect(rig.attest.generatedKeys == 0, "也不建 key")
        #expect(rig.subscription.fetches == 2)
    }

    @Test func anEmptyTransactionCountsAsNoCredentials() async {
        let rig = AIF2Rig(subscription: AIF2FakeSubscription(AIF2FakeSubscription.credentials("")))
        await #expect(throws: AssistantTransportError.consentWithdrawn) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests.isEmpty)
    }

    /// 订着的时候握过手、手里有票；之后订阅没了：票还没过期也不用，不发。
    @Test func aCachedTicketIsNotUsedOnceCredentialsAreGone() async throws {
        let rig = AIF2Rig()
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        let sent = rig.relay.requests.count
        rig.subscription.credentials = nil
        await #expect(throws: AssistantTransportError.consentWithdrawn) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests.count == sent, "订阅没了之后又发了请求")
        #expect(await rig.transport.authenticator.currentToken == nil, "手里的票扔掉")
        // 重新订上：重新握手（不再登记），票是新的
        rig.subscription.credentials = AIF2FakeSubscription.credentials("fake.transaction.jws-2")
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(Array(rig.relay.paths.suffix(3)) == ["/v1/attest/challenge", "/v1/session", Self.keeper])
        #expect(rig.relay.requests.last?.headers["Authorization"] == "Bearer tok-2")
    }

    /// 本机的订阅换了一笔（原始交易号变了）：绑着旧订阅的票不再用，带新凭据重新换票。
    @Test func aDifferentSubscriptionGetsItsOwnTicket() async throws {
        let rig = AIF2Rig()
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        rig.subscription.credentials = AIF2FakeSubscription.credentials("fake.transaction.jws-other", original: "2000000000000777")
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        let sessions = rig.relay.requests(to: "/v1/session")
        #expect(sessions.count == 2)
        #expect(sessions.last?.json?["subscription"] == ["transaction": "fake.transaction.jws-other"])
        // 同一笔订阅只是凭据重签了（续订）：票没过期就接着用
        rig.subscription.credentials = AIF2FakeSubscription.credentials("fake.transaction.jws-renewed", original: "2000000000000777")
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.relay.requests(to: "/v1/session").count == 2)
    }

    // MARK: 逐请求签名

    @Test func everyKeeperRequestIsSignedFresh() async throws {
        let rig = AIF2Rig()
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        _ = try await rig.transport.send(AIF2Rig.toolsRequest())
        _ = try await rig.transport.send(AIF2Rig.extractRequest("第三句"))
        let keepers = rig.relay.requests(to: Self.keeper)
        #expect(keepers.count == 3)
        let asserts = rig.attest.assertCalls
        #expect(asserts.count == 4, "换票 1 次 + 每个掌柜请求各 1 次")
        let keyId = AIF2FakeAttest.keyId(1)
        for (i, request) in keepers.enumerated() {
            #expect(request.headers[RelayAuthenticator.assertionHeader] == Data("assertion-\(i + 2)".utf8).base64EncodedString(), "每一发是新签的一份")
            try expectSigned(request, token: "tok-1", assertCall: asserts[i + 1], keyId: keyId, "第 \(i + 1) 个请求")
        }
        #expect(Set(keepers.compactMap { $0.headers[RelayAuthenticator.assertionHeader] }).count == 3)
        #expect(keepers.allSatisfy { $0.url.query == nil }, "签名不进 URL")
    }

    /// 401（票过期）之后：重握手拿新票，重发的那一发用新票重新签（不是把旧签名再发一遍）。
    @Test func theResendAfterReHandshakeIsSignedAgainWithTheNewTicket() async throws {
        let rig = AIF2Rig()
        rig.relay.keeperReplies = [.error(401, "token_expired")]
        _ = try await rig.transport.send(AIF2Rig.toolsRequest())
        let keepers = rig.relay.requests(to: Self.keeper)
        let asserts = rig.attest.assertCalls
        #expect(keepers.count == 2 && asserts.count == 4)      // 换票、签第一发、再换票、签第二发
        guard keepers.count == 2, asserts.count == 4 else { return }
        let keyId = AIF2FakeAttest.keyId(1)
        try expectSigned(keepers[0], token: "tok-1", assertCall: asserts[1], keyId: keyId, "第一发")
        try expectSigned(keepers[1], token: "tok-2", assertCall: asserts[3], keyId: keyId, "重发")
        #expect(keepers[0].headers[RelayAuthenticator.assertionHeader] != keepers[1].headers[RelayAuthenticator.assertionHeader])
    }

    /// 签名没过（服务器回 401 request_signature_invalid）：与票被拒同一条路——重握手一次、重签重发；再不过就报错，不无限重试。
    @Test func aRejectedSignatureReHandshakesOnceThenGivesUp() async throws {
        let ok = AIF2Rig()
        ok.relay.keeperReplies = [.error(401, "request_signature_invalid")]
        _ = try await ok.transport.send(AIF2Rig.extractRequest())
        #expect(ok.relay.requests(to: "/v1/session").count == 2)
        #expect(ok.relay.requests(to: Self.keeper).count == 2)

        let bad = AIF2Rig()
        bad.relay.keeperReplies = [.error(401, "request_signature_invalid"), .error(401, "request_signature_invalid")]
        await #expect(throws: AssistantTransportError.unauthorized) { try await bad.transport.send(AIF2Rig.extractRequest()) }
        #expect(bad.relay.requests(to: Self.keeper).count == 2)
        #expect(bad.relay.requests(to: "/v1/session").count == 2)
    }

    /// 上游输出坏了的原样重发：请求体不变，签名是新的一份（计数器要往前走，旧签名服务器不收第二次）。
    @Test func theBadOutputResendIsSignedAgain() async throws {
        let rig = AIF2Rig()
        rig.relay.keeperReplies = [.error(502, "upstream_bad_output")]
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        let keepers = rig.relay.requests(to: Self.keeper)
        #expect(keepers.count == 2)
        guard keepers.count == 2 else { return }
        #expect(keepers[0].body == keepers[1].body)
        #expect(keepers[0].headers[RelayAuthenticator.assertionHeader] != keepers[1].headers[RelayAuthenticator.assertionHeader])
        #expect(rig.relay.requests(to: "/v1/session").count == 1, "不重握手")
    }

    /// 时间戳按服务器的钟：握手时服务器说它的钟比本机快 1 小时，之后每一发的时间戳都带着这个差。
    @Test func theTimestampFollowsTheServerClock() async throws {
        let rig = AIF2Rig()
        let localMs = rig.clock.now.timeIntervalSince1970 * 1000
        rig.relay.serverTimeMs = localMs + 3_600_000
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.relay.requests.last?.headers[RelayAuthenticator.timestampHeader] == "1795003600000")
        rig.clock.advance(90)
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.relay.requests.last?.headers[RelayAuthenticator.timestampHeader] == "1795003690000")
        let token = await rig.transport.authenticator.currentToken
        #expect(token?.clockOffset == 3600)
        #expect(token?.keyId == AIF2FakeAttest.keyId(1))
        #expect(token?.originalTransactionID == "2000000000000001")
    }

    /// 系统不认这把 key 了（签不出来）：重握手一次（握手里会换新 key 重新登记）；还签不出来就报错。
    @Test func aSigningFailureReHandshakesOnce() async throws {
        let rig = AIF2Rig()
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        rig.attest.assertErrors = [AIF2FakeAttest.dcError(.invalidKey), AIF2FakeAttest.dcError(.invalidKey)]   // 签请求、重握手换票各一次
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.attest.generatedKeys == 2, "换了一把新 key 重新登记")
        #expect(rig.relay.requests(to: "/v1/attest/register").count == 2)
        #expect(rig.relay.requests(to: Self.keeper).count == 2)
        let last = try #require(rig.relay.requests.last)
        #expect(last.headers[RelayAuthenticator.assertionHeader] != nil)
    }

    #if DEBUG
    /// 开发旁路（模拟器）：不握手、不要订阅凭据、不签名。
    @Test func theDevBypassNeitherSignsNorNeedsCredentials() async throws {
        let rig = AIF2Rig(supported: false, bypass: "bypass-placeholder", subscription: AIF2FakeSubscription(nil))
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.relay.paths == [Self.keeper])
        let only = try #require(rig.relay.requests.first)
        #expect(only.headers[RelayAuthenticator.assertionHeader] == nil)
        #expect(only.headers[RelayAuthenticator.timestampHeader] == nil)
        #expect(rig.attest.assertCalls.isEmpty)
        #expect(rig.subscription.fetches == 0)
    }
    #endif

    // MARK: 服务器说订阅不行

    /// 第三轮 RS2 起：刷新之后本机仍认为订着 ⇒ 报 `subscriptionRejected`（掌柜说「订阅没通过验证…」，RULINGS F9-50；RS1 时借的是 `unauthorized`）。
    @Test(arguments: ["subscription_invalid", "subscription_expired", "subscription_revoked", "subscription_sandbox_rejected"])
    func aSubscriptionRejectionRefreshesTheSnapshotAndIsNotRetried(_ code: String) async {
        let rig = AIF2Rig()
        rig.relay.sessionReplies = [.error(403, code)]
        await #expect(throws: AssistantTransportError.subscriptionRejected) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests(to: "/v1/session").count == 1, "\(code)：不重试")
        #expect(rig.relay.requests(to: Self.keeper).isEmpty)
        #expect(rig.attest.generatedKeys == 1, "也不换 key")
        #expect(rig.subscription.rejections == 1, "让本机的订阅快照重新取一遍")
    }

    /// 刷新之后本机也发现没订着了（订阅那一半的闸关了）：照「不许联网」那一档报，不说「连不上、再试一次」。
    @Test func aRejectionThatClosesTheGateReportsWithdrawnNotOffline() async {
        let flag = AIRS1Flag(true)
        let subscription = AIF2FakeSubscription()
        subscription.onRejected = { flag.set(false) }
        let rig = AIF2Rig(subscription: subscription, allowed: { flag.value })
        rig.relay.sessionReplies = [.error(403, "subscription_revoked")]
        await #expect(throws: AssistantTransportError.consentWithdrawn) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests(to: Self.keeper).isEmpty)
    }

    /// 握手因订阅被拒之后的冷却只认「同一份凭据」：凭据没变，这几分钟不再握手（报的还是同一档）；换了一份（重新订上了）当场再握。
    @Test func theCooldownOnlyAppliesToTheSameCredential() async throws {
        let rig = AIF2Rig()
        rig.relay.sessionReplies = [.error(403, "subscription_expired")]
        await #expect(throws: AssistantTransportError.subscriptionRejected) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        let after = rig.relay.requests.count
        await #expect(throws: AssistantTransportError.subscriptionRejected) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests.count == after, "同一份凭据：冷却期里不再握手")
        #expect(rig.subscription.rejections == 1)

        rig.subscription.credentials = AIF2FakeSubscription.credentials("fake.transaction.jws-resubscribed")
        let response = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(response.text == "好")
        #expect(rig.relay.requests(to: "/v1/session").count == 2, "换了凭据：不等冷却")
    }

    /// 服务器这会儿向苹果查不到状态：按「忙」报（带等多久）；设备数到顶：第三轮 RS2 起是自己那一档（RS1 时借的是「忙」）。
    /// 两种都不留冷却记号、不刷新快照、不换 key。
    @Test func checkUnavailableAndDeviceLimitLeaveNoMark() async throws {
        let rig = AIF2Rig()
        rig.relay.sessionReplies = [.error(503, "subscription_check_unavailable", retryAfter: 30, header: 30)]
        await #expect(throws: AssistantTransportError.busy(retryAfter: 30)) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        rig.relay.sessionReplies = [.error(429, "subscription_device_limit", retryAfter: 1200, header: 1200)]
        await #expect(throws: AssistantTransportError.subscriptionDeviceLimit(limit: nil)) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.subscription.rejections == 0)
        #expect(rig.attest.generatedKeys == 1)
        let response = try await rig.transport.send(AIF2Rig.extractRequest())     // 下一句照常再试
        #expect(response.text == "好")
    }

    // MARK: 新错误码的落点（协议 §9）

    /// RS1 那几个码各落哪一档。设备数到顶与订阅没过的四个码第三轮 RS2 起有了自己的档（细项在 `AIRS2SubscriptionLandingTests`）。
    @Test func newErrorCodesMapToExistingLandings() {
        func map(_ status: Int, _ code: String, _ retry: Int? = nil) -> AssistantTransportError {
            RelayWire.error(status: status, code: code, retryAfter: retry)
        }
        #expect(map(429, "subscription_quota_exceeded", 3600) == .quotaExceeded(retryAfter: 3600), "订阅当日限量到顶 = 「今天的次数用完了」")
        #expect(map(429, "subscription_device_limit", 600) == .subscriptionDeviceLimit(limit: nil))
        #expect(map(503, "subscription_check_unavailable", 30) == .busy(retryAfter: 30))
        #expect(map(401, "request_signature_invalid") == .unauthorized)
        for code in RelayWire.subscriptionRejections { #expect(map(403, code) == .subscriptionRejected, "\(code)") }
        #expect(RelayWire.subscriptionRejections.count == 4)
    }

    /// 掌柜端点回「这笔订阅今天的量用完了」：不重握手、不重发。
    @Test func theSubscriptionQuotaIsNotRetried() async throws {
        let rig = AIF2Rig()
        rig.relay.keeperReplies = [.error(429, "subscription_quota_exceeded", retryAfter: 7200, header: 7200)]
        await #expect(throws: AssistantTransportError.quotaExceeded(retryAfter: 7200)) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests(to: Self.keeper).count == 1)
        #expect(rig.relay.requests(to: "/v1/session").count == 1)
    }
}

/// 线程安全的一个布尔（给 `@Sendable` 的闸用）。
final class AIRS1Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: Bool
    init(_ value: Bool) { _value = value }
    var value: Bool { lock.lock(); defer { lock.unlock() }; return _value }
    func set(_ next: Bool) { lock.lock(); _value = next; lock.unlock() }
}
