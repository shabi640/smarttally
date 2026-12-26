//
//  AIW6RelayRenewalTests.swift
//  financeTests · v7 第四轮 · 单元 W6：订阅续期前后的两种情形（Windows 评测会话的审查清单 B4，对方「已核代码、没在沙盒里跑」）
//
//  ① 续期之后第一句：转发服务把票卡在订阅这一期的结束（`relay/src/app.ts` 发票那段，协议 §5「票不会活过订阅」），所以一定重握手；
//     手机带去的凭据如果还是上一期的，服务器回 `subscription_expired`。原来客户端刷新一下本机快照就直接报「订阅没通过验证」、不重试。
//     现在：刷新之后再取一次凭据，变了就带新的重握一次（只一次）；没变照旧报错、一个字节都不多发。
//  ② 一期最后一分钟：服务器发的票只有几十秒，原来固定「过期前 60 秒就换」，这种票一拿到就该换了 ⇒ 每个请求都换票，
//     一分钟第 7 次撞上服务器「每把钥匙每分钟 6 次」的换票限速（协议 §5 第 1 步）。现在提前量不超过票寿命的四分之一。
//  另外钉着掌柜请求的超时：RULINGS H3-82 之后 App 等 100 秒（服务器 90 秒 + 10 秒余量），握手每步 30 秒。
//  经 F2 的 `URLProtocol` 桩 + 假转发服务 + 假 App Attest + 假订阅跑；取凭据 / 刷新快照用 `AIF2FakeSubscription`，不碰 StoreKit、不连苹果。
//  ⛔ 不连网、没有任何真凭据：交易 JWS 是 "fake.transaction.jws-…" 这类假串，令牌是 "tok-…"。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
struct AIW6RelayRenewalTests {

    private static let keeper = "/v1/keeper/messages"
    private static let session = "/v1/session"

    private func transactionsSent(_ rig: AIF2Rig) -> [String] {
        rig.relay.requests(to: Self.session).compactMap { $0.json?["subscription"]?["transaction"]?.stringValue }
    }

    // MARK: ① 续期之后第一句

    /// 票卡在上一期结束、重握手时带的还是上一期的凭据 ⇒ 服务器回 `subscription_expired`；本机刷新之后 StoreKit 给了新一期的凭据 ⇒ 带新的重握一次，这一句照常办成。
    @Test func aStaleCredentialAfterRenewalIsRetriedOnceWithTheFreshOne() async throws {
        let subscription = AIF2FakeSubscription()
        subscription.onRejected = { subscription.credentials = AIF2FakeSubscription.credentials("fake.transaction.jws-renewed") }
        let rig = AIF2Rig(subscription: subscription)
        rig.relay.sessionReplies = [.error(403, "subscription_expired")]
        let response = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(response.text == "好")
        #expect(transactionsSent(rig) == [AIF2FakeSubscription.transactionJWS, "fake.transaction.jws-renewed"], "第二次换票带的是新一期的凭据")
        #expect(rig.relay.requests(to: Self.keeper).count == 1)
        #expect(rig.relay.requests(to: Self.keeper).first?.headers["Authorization"] == "Bearer tok-1")
        #expect(subscription.rejections == 1)
        #expect(rig.attest.generatedKeys == 1, "订阅的事不换 key")
        let token = await rig.transport.authenticator.currentToken
        #expect(token?.value == "tok-1")
    }

    /// 刷新之后凭据没变（StoreKit 还没收到续订）：照旧报「订阅没通过验证」，不重握手、不发掌柜请求（冷却记号直接报同一档）。
    @Test func anUnchangedCredentialIsNotRetried() async {
        let rig = AIF2Rig()
        rig.relay.sessionReplies = [.error(403, "subscription_expired")]
        await #expect(throws: AssistantTransportError.subscriptionRejected) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests(to: Self.session).count == 1, "凭据没变：不再换一次票")
        #expect(rig.relay.requests(to: Self.keeper).isEmpty)
        #expect(rig.subscription.rejections == 1)
    }

    /// 只重试一次：带着新凭据重握还是被拒（每次刷新都换出一份新的也一样），就报错，不循环。
    @Test func theRetryHappensOnlyOnce() async {
        let subscription = AIF2FakeSubscription()
        let counter = AIW6Counter()
        subscription.onRejected = { subscription.credentials = AIF2FakeSubscription.credentials("fake.transaction.jws-r\(counter.next())") }
        let rig = AIF2Rig(subscription: subscription)
        rig.relay.sessionReplies = [.error(403, "subscription_expired"), .error(403, "subscription_expired"), .error(403, "subscription_expired")]
        await #expect(throws: AssistantTransportError.subscriptionRejected) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests(to: Self.session).count == 2, "第一次 + 换了凭据的那一次，没有第三次")
        #expect(rig.relay.requests(to: Self.keeper).isEmpty)
        #expect(subscription.rejections == 2)
    }

    /// 掌柜请求先撞 401（票过期）→ 重握手时才碰上过期的凭据：同样换新凭据再握一次，重发的那一发用新票、重新签名。
    @Test func theRenewalRetryAlsoWorksAfterA401ReHandshake() async throws {
        let subscription = AIF2FakeSubscription()
        let rig = AIF2Rig(subscription: subscription)
        _ = try await rig.transport.send(AIF2Rig.extractRequest())                       // 上一期里握过手，tok-1
        subscription.onRejected = { subscription.credentials = AIF2FakeSubscription.credentials("fake.transaction.jws-renewed") }
        rig.relay.keeperReplies = [.error(401, "token_expired")]
        rig.relay.sessionReplies = [.error(403, "subscription_expired")]
        let response = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(response.text == "好")
        let keepers = rig.relay.requests(to: Self.keeper)
        #expect(keepers.count == 3)
        #expect(keepers.last?.headers["Authorization"] == "Bearer tok-2")
        #expect(keepers[1].headers[RelayAuthenticator.assertionHeader] != keepers[2].headers[RelayAuthenticator.assertionHeader], "重发是新签的")
        #expect(transactionsSent(rig).last == "fake.transaction.jws-renewed")
    }

    /// 刷新之后本机认为没订着了（凭据拿不到）：照「订阅停了」那一档报，不重握。
    @Test func aRefreshThatEndsTheSubscriptionIsNotRetried() async {
        let subscription = AIF2FakeSubscription()
        subscription.onRejected = { subscription.credentials = nil }
        let rig = AIF2Rig(subscription: subscription)
        rig.relay.sessionReplies = [.error(403, "subscription_revoked")]
        await #expect(throws: AssistantTransportError.consentWithdrawn) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests(to: Self.session).count == 1)
        #expect(rig.relay.requests(to: Self.keeper).isEmpty)
    }

    // MARK: 掌柜请求的超时（RULINGS H3-82：服务器 90 秒、重试 1 次；App 100 秒）

    /// App 等一个掌柜请求 100 秒（服务器的总时限 90 秒 + 10 秒余量，协议 §1）；握手三步各 30 秒。每一发请求上都是这个数，`URLSession` 的默认也是。
    @Test func theKeeperRequestWaitsOneHundredSeconds() async throws {
        #expect(RelayHTTP.keeperTimeout == 100, "RULINGS H3-82：原来 190")
        #expect(URLSession.relayDefault.configuration.timeoutIntervalForRequest == 100)
        let rig = AIF2Rig()
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        let keepers = rig.relay.requests(to: Self.keeper)
        #expect(keepers.count == 1)
        #expect(keepers.allSatisfy { $0.timeout == 100 })
        let handshakes = rig.relay.requests.filter { $0.path != Self.keeper }
        #expect(handshakes.count == 4, "领挑战、登记、领挑战、换票")
        #expect(handshakes.allSatisfy { $0.timeout == RelayHTTP.handshakeTimeout })
    }

    // MARK: ② 一期最后一分钟

    /// 提前换票的量：过期前 60 秒，但不超过票寿命的四分之一。
    @Test func theRefreshMarginIsCappedAtAQuarterOfTheTicketsLife() {
        let t0 = Date(timeIntervalSince1970: 1_795_000_000)
        func margin(_ life: TimeInterval) -> TimeInterval {
            t0.addingTimeInterval(life).timeIntervalSince(RelayAuthenticator.refreshAt(issuedAt: t0, expiresAt: t0.addingTimeInterval(life)))
        }
        #expect(margin(3600) == 60, "一小时的票：照旧过期前 60 秒换")
        #expect(margin(240) == 60)
        #expect(margin(120) == 30)
        #expect(margin(30) == 7.5)
        #expect(margin(4) == 1)
        #expect(margin(0) == 0)
    }

    /// 只活 30 秒的票（一期最后一分钟里发的）：接下来几句直接用它，不是每句都换票。
    @Test func aShortTicketIsReusedInsteadOfHandshakingEveryRequest() async throws {
        let rig = AIF2Rig()
        rig.relay.tokenTTL = 30
        for i in 0..<8 {
            if i > 0 { rig.clock.advance(1) }
            _ = try await rig.transport.send(AIF2Rig.extractRequest("第 \(i + 1) 句"))
        }
        #expect(rig.relay.requests(to: Self.session).count == 1, "8 句只换了一次票（原来：每句都换）")
        #expect(rig.relay.requests(to: Self.keeper).count == 8)
        rig.clock.advance(30 - 7 - 7.5 + 0.5)                                            // 过了「到期前 7.5 秒」那一刻
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(rig.relay.requests(to: Self.session).count == 2, "进了提前量就换")
    }

    /// 一期最后 60 秒里每秒一句（最坏的节奏）：假服务照服务器的样子发票（票不会活过这一期）、照「每把钥匙每分钟 6 次」限速。
    /// 60 句都办成，换票不到 6 次（原来第 7 句就撞上限速，落「现在连不上」）。
    @Test func theLastMinuteOfAPeriodNeverHitsTheExchangeLimit() async throws {
        let rig = AIF2Rig()
        let clock = rig.clock
        let periodEnd = clock.now.addingTimeInterval(60)
        let window = AIW6ExchangeWindow(limit: 6, seconds: 60)
        rig.relay.sessionHook = { _ in
            let now = clock.now
            let life = min(3600, Int(periodEnd.timeIntervalSince(now)))
            guard life > 0 else { return .error(403, "subscription_expired") }
            guard let n = window.hit(now) else { return .error(429, "rate_limited", retryAfter: 60, header: 60) }
            return .json(200, ["token": .string("tok-w\(n)"), "token_type": "Bearer", "expires_in": .number(Double(life))])
        }
        for second in 0..<60 {
            if second > 0 { clock.advance(1) }
            let response = try await rig.transport.send(AIF2Rig.extractRequest("第 \(second + 1) 秒"))
            #expect(response.text == "好", "第 \(second + 1) 秒那一句没办成")
        }
        let exchanges = rig.relay.requests(to: Self.session).count
        #expect(exchanges <= 6, "最后一分钟换了 \(exchanges) 次票")
        #expect(exchanges == 3, "60 → 15 → 3 秒的三张票（提前量依次是 15 / 3.75 / 0.75 秒）")
        #expect(rig.relay.requests(to: Self.keeper).count == 60)
    }
}

/// 线程安全的计数（给 `@Sendable` 的钩子用）。
final class AIW6Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int { lock.lock(); defer { lock.unlock() }; value += 1; return value }
}

/// 照转发服务 `SlidingWindowLimiter` 的样子：最近 `seconds` 秒里已经有 `limit` 次就拒（被拒的不记）。
final class AIW6ExchangeWindow: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private let seconds: TimeInterval
    private var hits: [Date] = []
    private var accepted = 0

    init(limit: Int, seconds: TimeInterval) { self.limit = limit; self.seconds = seconds }

    /// 放行 ⇒ 这是第几次放行；超了 ⇒ nil。
    func hit(_ now: Date) -> Int? {
        lock.lock(); defer { lock.unlock() }
        hits = hits.filter { now.timeIntervalSince($0) < seconds }
        guard hits.count < limit else { return nil }
        hits.append(now)
        accepted += 1
        return accepted
    }
}
