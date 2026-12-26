//
//  CNSupport.swift
//  financeTests · v7 中国内地版（App 这一半）的测试件：几个小盒子 + 一套带「同意的一区 / 服务器说的一区」的传输装置
//
//  ⛔ 不连网络、不出现任何 key / 令牌的真值（挑战、令牌、attestation、assertion 都是 AIF2 那套假串）。
//  传输装置照 `AIF2Rig` 写（复用 `AIF2FakeRelay` / `AIF2StubProtocol` / `AIF2FakeAttest` / `AIF2MemoryKeyStore` / `AIF2FakeSubscription` / `AIF2Clock`），
//  多出来的是：同意的那一区（可中途改）与「服务器说了哪一区」都注入进来、不碰全局存储（`consentRegion` / `onServerRegion` 一律注入）。
//

import Foundation
@testable import finance

/// 记下收到的东西（跨线程调用的闭包用；测试里读 `values`）。
final class CNRecorder<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [T] = []

    func append(_ item: T) {
        lock.lock(); defer { lock.unlock() }
        items.append(item)
    }

    var values: [T] {
        lock.lock(); defer { lock.unlock() }
        return items
    }
}

/// 一格可以中途改的「同意的那一区」。
final class CNRegionBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: KeeperRegion

    init(_ initial: KeeperRegion) { stored = initial }

    var value: KeeperRegion {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}

/// 一个 `RelayTransport` + 它的假件。地址是 `AIF2Rig.base`。
struct CNRelayRig {
    let relay: AIF2FakeRelay
    let transport: RelayTransport
    /// 换票成功之后 `onServerRegion` 收到的区（按先后）。
    let noted: CNRecorder<KeeperRegion>
    /// 同意卡点头的那一区（`consentRegion` 每一发之前现读它）。
    let consent: CNRegionBox

    init(consent initial: KeeperRegion, supported: Bool = true, bypass: String? = nil) {
        let relay = AIF2FakeRelay.install()
        let noted = CNRecorder<KeeperRegion>()
        let consent = CNRegionBox(initial)
        let attest = AIF2FakeAttest(supported: supported)
        let clock = AIF2Clock(Date(timeIntervalSince1970: 1_795_000_000))
        let subscription = AIF2FakeSubscription()
        self.relay = relay
        self.noted = noted
        self.consent = consent
        self.transport = RelayTransport(config: RelayConfig(baseURL: AIF2Rig.base, devBypassToken: bypass),
                                        session: AIF2StubProtocol.session(),
                                        attest: AppAttestClient(service: attest, keys: AIF2MemoryKeyStore()),
                                        clock: { clock.now }, subscription: subscription.access, allowed: { true },
                                        consentRegion: { consent.value }, onServerRegion: { noted.append($0) })
    }

    /// 换票（`POST /v1/session`）的 200 回包：`region` = `upstream_region` 那一格（nil = 不带这一格，今天线上的服务器就是这样）。
    static func session(token: String = "tok-1", region: AssistantJSON?) -> AIF2Reply {
        var body: [String: AssistantJSON] = ["token": .string(token), "token_type": "Bearer", "expires_in": 3600,
                                             "expires_at": "2026-11-24T10:41:00.000Z"]
        if let region { body["upstream_region"] = region }
        return .json(200, .object(body))
    }
}
