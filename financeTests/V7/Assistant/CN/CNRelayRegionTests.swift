//
//  CNRelayRegionTests.swift
//  financeTests · v7 中国内地版 · `RelayTransport` 对换票回包里 `upstream_region` 的处理（经 `URLProtocol` 桩，照 `relay/PROTOCOL.md` 回放的假服务）
//
//  钉的是：① 服务器说 cn、同意卡点头的是 us ⇒ 抛 `consentRegionChanged(to: .cn)`，掌柜端点一个请求都没有（只换了票）；
//  ② 服务器回 us / 不带这一格 / JSON null ⇒ 照常发一次，`onServerRegion` 收到 us；③ 同意是 cn、服务器也说 cn ⇒ 照常发；
//  ④ 服务器说了不认的值（别的字符串、大小写不对、不是字符串）⇒ `malformed`，掌柜端点零次、`onServerRegion` 没收到；
//  ⑤ 对不上之后同意改对了，下一发复用同一张票、不再握手；⑥ 401 之后重握手换来的票区变了，也拦得住（每一发都过这一道）；⑦ 开发旁路（DEBUG）。
//  `onServerRegion` 与 `consentRegion` 一律注入（`CNRelayRig`），⛔ 不写全局存储。
//  跑法：`bash scripts/v7/test.sh financeTests/CNRelayRegionTests`
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
struct CNRelayRegionTests {

    private static let keeperPath = RelayWire.keeperPath

    // MARK: - 对不上：不发

    @Test func aCnTicketAgainstAUsConsentSendsNothingToTheKeeperEndpoint() async {
        let rig = CNRelayRig(consent: .us)
        rig.relay.sessionReplies = [CNRelayRig.session(region: "cn")]
        await #expect(throws: AssistantTransportError.consentRegionChanged(to: .cn)) {
            try await rig.transport.send(AIF2Rig.extractRequest())
        }
        #expect(rig.relay.requests(to: Self.keeperPath).isEmpty, "只换了票：用户说的话一句都没出设备")
        #expect(rig.relay.requests(to: "/v1/session").count == 1)
        #expect(rig.noted.values == [KeeperRegion.cn], "服务器说了 cn，记下了")
    }

    @Test func theSessionRequestCarriesNoUtterance() async throws {
        // 换票只带设备签名和订阅凭据：请求体里没有掌柜请求的任何字段。
        let rig = CNRelayRig(consent: .us)
        rig.relay.sessionReplies = [CNRelayRig.session(region: "cn")]
        _ = try? await rig.transport.send(AIF2Rig.extractRequest("咖啡 4.5"))
        let session = try #require(rig.relay.requests(to: "/v1/session").first?.json)
        #expect(session.keys == ["key_id", "assertion", "client_data", "subscription"])
        for request in rig.relay.requests {
            if String(decoding: request.body, as: UTF8.self).contains("咖啡") { Issue.record("出设备的请求里不该有用户说的话：\(request.path)") }
        }
    }

    @Test func afterTheConsentCatchesUpTheSameTicketIsReusedWithoutAnotherHandshake() async throws {
        let rig = CNRelayRig(consent: .us)
        rig.relay.sessionReplies = [CNRelayRig.session(region: "cn")]
        await #expect(throws: AssistantTransportError.consentRegionChanged(to: .cn)) {
            try await rig.transport.send(AIF2Rig.extractRequest())
        }
        rig.consent.value = .cn                                  // 用户在同意卡上点了「好，可以」（卡写的是 cn）
        let response = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(response.text == "好")
        #expect(rig.relay.requests(to: Self.keeperPath).count == 1)
        #expect(rig.relay.requests(to: "/v1/session").count == 1, "换过的那张票照用，不再握手")
        #expect(rig.relay.requests(to: Self.keeperPath).first?.headers["Authorization"] == "Bearer tok-1")
    }

    // MARK: - 对得上：照常发

    @Test func aUsTicketOrAMissingFieldOrNullSendsOnce() async throws {
        let cases: [(name: String, region: AssistantJSON?)] = [(name: "us", region: AssistantJSON.string("us")),
                                                               (name: "missing", region: nil),
                                                               (name: "null", region: AssistantJSON.null)]
        for (name, region) in cases {
            let rig = CNRelayRig(consent: .us)
            rig.relay.sessionReplies = [CNRelayRig.session(region: region)]
            let response = try await rig.transport.send(AIF2Rig.extractRequest())
            if response.text != "好" { Issue.record("回的不对：\(name)") }
            if rig.relay.requests(to: Self.keeperPath).count != 1 { Issue.record("该只发一次：\(name)") }
            if rig.noted.values != [KeeperRegion.us] { Issue.record("onServerRegion 该收到 us：\(name)") }
        }
    }

    @Test func aCnTicketWithACnConsentSends() async throws {
        let rig = CNRelayRig(consent: .cn)
        rig.relay.sessionReplies = [CNRelayRig.session(region: "cn")]
        let response = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(response.text == "好")
        #expect(rig.relay.requests(to: Self.keeperPath).count == 1)
        #expect(rig.noted.values == [KeeperRegion.cn])
    }

    @Test func aUsTicketAgainstACnConsentIsAlsoCaughtBecauseTheRegionsDiffer() async {
        // 反过来：同意卡点头的是 cn，服务器这回说 us（例如服务器那头改了）⇒ 同样不发，回到同意卡。
        let rig = CNRelayRig(consent: .cn)
        rig.relay.sessionReplies = [CNRelayRig.session(region: "us")]
        await #expect(throws: AssistantTransportError.consentRegionChanged(to: .us)) {
            try await rig.transport.send(AIF2Rig.extractRequest())
        }
        #expect(rig.relay.requests(to: Self.keeperPath).isEmpty)
    }

    // MARK: - 不认的值：不发

    @Test func anUnknownRegionIsMalformedAndNothingIsSent() async {
        let bad: [AssistantJSON] = ["eu", "CN", "Us", "", .number(1), .bool(true), .array([]), .object([:])]
        for region in bad {
            let rig = CNRelayRig(consent: .us)
            rig.relay.sessionReplies = [CNRelayRig.session(region: region)]
            await #expect(throws: AssistantTransportError.malformed) {
                try await rig.transport.send(AIF2Rig.extractRequest())
            }
            if !rig.relay.requests(to: Self.keeperPath).isEmpty { Issue.record("不认的值不该发掌柜请求：\(region.rendered())") }
            if !rig.noted.values.isEmpty { Issue.record("不认的值不该记下：\(region.rendered())") }
            let token = await rig.transport.authenticator.currentToken
            if token != nil { Issue.record("不认的值不该留票：\(region.rendered())") }
        }
    }

    // MARK: - 每一发都过这一道

    @Test func aRehandshakeAfter401IsCheckedToo() async {
        let rig = CNRelayRig(consent: .us)
        rig.relay.sessionReplies = [CNRelayRig.session(token: "tok-1", region: "us"), CNRelayRig.session(token: "tok-2", region: "cn")]
        rig.relay.keeperReplies = [.error(401, "token_expired")]
        await #expect(throws: AssistantTransportError.consentRegionChanged(to: .cn)) {
            try await rig.transport.send(AIF2Rig.extractRequest())
        }
        #expect(rig.relay.requests(to: Self.keeperPath).count == 1, "只有那一发被 401 的；换来的新票区变了，第二发没出门")
        #expect(rig.relay.requests(to: "/v1/session").count == 2)
        #expect(rig.noted.values == [KeeperRegion.us, KeeperRegion.cn])
    }

    // MARK: - 开发旁路（只有 DEBUG）

    #if DEBUG
    @Test func theDevBypassTicketCountsAsTheDebugOverrideRegion() async throws {
        // 旁路令牌当作 DEBUG 调试覆盖说的那一区（没设 = us）；同意的一区与它对得上才发。
        let bypass = KeeperRegionStore.bypassRegion
        let other: KeeperRegion = bypass == .us ? .cn : .us
        let same = CNRelayRig(consent: bypass, supported: false, bypass: "dev-bypass")
        let response = try await same.transport.send(AIF2Rig.extractRequest())
        #expect(response.text == "好")
        #expect(same.relay.requests(to: Self.keeperPath).first?.headers["Authorization"] == "Bearer dev-bypass")
        #expect(same.relay.requests(to: "/v1/session").isEmpty, "旁路没有握手")

        let differ = CNRelayRig(consent: other, supported: false, bypass: "dev-bypass")
        await #expect(throws: AssistantTransportError.consentRegionChanged(to: bypass)) {
            try await differ.transport.send(AIF2Rig.extractRequest())
        }
        #expect(differ.relay.requests(to: Self.keeperPath).isEmpty)
    }
    #endif
}
