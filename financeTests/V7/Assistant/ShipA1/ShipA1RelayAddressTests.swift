//
//  ShipA1RelayAddressTests.swift
//  financeTests · v7 上架批 · 单元 SHIP-A1：转发服务地址写进发版构建之后，App 这一侧该成立的几件事
//
//  依据：`relay/PROTOCOL.md` 顶部「路径前缀 `/v1`」——App 自己拼 `v1/attest/challenge`、`v1/attest/register`、`v1/session`、`v1/keeper/messages`，
//  所以 `STRelayBaseURL`（构建设置 `ST_RELAY_BASE_URL`）只能写 `https://主机名`：不带尾斜杠、不带 `/v1`（`RelayTransport.swift` 里 `base.appending(path:)`）。
//  发版（Release）构建里填的是 `https://api.smarttally.bid`；Debug 构建保持空串，所以单测 / 界面测试 / 实拍 / 评测一律碰不到真服务器。
//
//  ⛔ 本套件不连网络：
//   · 真域名 `api.smarttally.bid` 只出现在纯函数（`RelayConfig.make` / `URL.appending`）的断言里，不交给 `RelayTransport`、`AIF2Rig`、任何 `URLSession`；
//   · 要跑握手的两条（尾斜杠、没展开的宏）用 `AIF2Rig`——它的 `URLSession` 只挂 `URLProtocol` 桩（`canInit` 恒为真），请求出不了进程，地址是 `.test` 顶级域。
//  机检配套：`scripts/v7/check-relay-url.py`（门的第 2 步对 Release 产物的 Info.plist 跑它）。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
struct ShipA1RelayAddressTests {

    /// 发版构建里填的值（与 `finance.xcodeproj` 里 target `finance` 的 Release 配置一致；两处要一起改）。
    private static let releaseValue = "https://api.smarttally.bid"

    /// 握手三步 + 一条掌柜请求，服务器那头收到的路径。
    private static let expectedPaths = ["/v1/attest/challenge", "/v1/attest/register", "/v1/attest/challenge", "/v1/session", "/v1/keeper/messages"]

    // MARK: (a) 发版那个值的解析（纯函数）

    @Test func releaseValueParsesToHostWithoutPath() throws {
        let config = RelayConfig.make(plistValue: Self.releaseValue, debugOverride: nil, debugBypass: nil)
        #expect(config.isConfigured)
        let base = try #require(config.baseURL)
        #expect(base.scheme == "https")
        #expect(base.host == "api.smarttally.bid")
        #expect(base.path.isEmpty, "地址里不带路径：`/v1/…` 由 App 自己拼")
        #expect(base.query == nil)
        #expect(base.fragment == nil)
        #expect(base.port == nil)
        #expect(base.absoluteString == Self.releaseValue)
    }

    @Test func releaseValueBuildsTheFourEndpointsExactly() throws {
        let base = try #require(RelayConfig.make(plistValue: Self.releaseValue, debugOverride: nil, debugBypass: nil).baseURL)
        #expect(base.appending(path: "v1/attest/challenge").absoluteString == "https://api.smarttally.bid/v1/attest/challenge")
        #expect(base.appending(path: "v1/attest/register").absoluteString == "https://api.smarttally.bid/v1/attest/register")
        #expect(base.appending(path: "v1/session").absoluteString == "https://api.smarttally.bid/v1/session")
        #expect(base.appending(path: "v1/keeper/messages").absoluteString == "https://api.smarttally.bid/v1/keeper/messages")
        // 生产代码拼掌柜地址用的就是这一句（`RelayTransport.send`）
        #expect(base.appending(path: String(RelayWire.keeperPath.dropFirst())).absoluteString == "https://api.smarttally.bid/v1/keeper/messages")
    }

    @Test func trailingSlashOnTheReleaseValueBuildsTheSameEndpoints() throws {
        let slash = try #require(RelayConfig.make(plistValue: Self.releaseValue + "/", debugOverride: nil, debugBypass: nil).baseURL)
        #expect(slash.appending(path: "v1/session").absoluteString == "https://api.smarttally.bid/v1/session")
        #expect(slash.appending(path: "v1/keeper/messages").absoluteString == "https://api.smarttally.bid/v1/keeper/messages")
        #expect(slash.appending(path: "v1/attest/challenge").absoluteString == "https://api.smarttally.bid/v1/attest/challenge")
        #expect(slash.appending(path: "v1/attest/register").absoluteString == "https://api.smarttally.bid/v1/attest/register")
    }

    // MARK: (b) 带不带尾斜杠，发出去的请求一样（经桩，不出进程）

    /// 一次首次握手 + 一条掌柜请求，桩收到的每个请求的完整地址（按先后）。
    private static func recordedURLs(base: String) async throws -> [URL] {
        let rig = AIF2Rig(base: URL(string: base))
        _ = try await rig.transport.send(AIF2Rig.extractRequest())
        return rig.relay.requests.map(\.url)
    }

    @Test func trailingSlashDoesNotChangeTheRequestsThatGoOut() async throws {
        let plain = try await Self.recordedURLs(base: "https://relay.example.test")
        let slash = try await Self.recordedURLs(base: "https://relay.example.test/")
        let plainTexts = plain.map(\.absoluteString)
        let slashTexts = slash.map(\.absoluteString)
        #expect(plainTexts == slashTexts, "尾斜杠写不写，发出去的请求逐条相同")
        let expected = Self.expectedPaths.map { "https://relay.example.test" + $0 }
        #expect(plainTexts == expected)
        #expect(slashTexts == expected)
        for url in plain + slash {
            let text = url.absoluteString
            #expect(!text.contains("//v1"), "路径里不会出现 //v1")
            #expect(url.query == nil)
            #expect(url.scheme == "https")
        }
    }

    // MARK: (c) 空的几种 ⇒ 没配好，零请求

    @Test func emptyOrUnexpandedValuesAreNotConfigured() {
        let values: [String?] = [nil, "", "   ", "\n\t ", "$(ST_RELAY_BASE_URL)", "  $(ST_RELAY_BASE_URL)  "]
        for value in values {
            let config = RelayConfig.make(plistValue: value, debugOverride: nil, debugBypass: nil)
            if config.isConfigured || config.baseURL != nil {
                Issue.record("这个值不该算配好了：\(String(describing: value))")
            }
        }
    }

    @Test func unexpandedMacroSendsNothingAndReportsNotConfigured() async {
        // Info.plist 里的 `$(ST_RELAY_BASE_URL)` 没被构建设置展开（键名写错 / 构建设置整行没了）时 App 读到的就是这串字面值
        let config = RelayConfig.make(plistValue: "$(ST_RELAY_BASE_URL)", debugOverride: nil, debugBypass: nil)
        let rig = AIF2Rig(base: config.baseURL)
        await #expect(throws: AssistantTransportError.notConfigured) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests.isEmpty, "没配好：一个请求都不发")
        #expect(rig.attest.generatedKeys == 0, "没配好：连设备钥匙都不建")
    }

    // MARK: (d) 不是 https / 格式不对 ⇒ 没配好

    @Test func releaseHostOverNonHTTPSOrMalformedIsNotConfigured() {
        // 现有的 `AIF2RelayWireTests.debugOverrideWinsAndIsStillHTTPSOnly` 已钉：DEBUG 覆盖值是 http:// 时不悄悄退回 Info.plist 里的 https 值；这里不重复。
        let values = ["http://api.smarttally.bid", "ftp://api.smarttally.bid", "api.smarttally.bid", "https://"]
        for value in values {
            let config = RelayConfig.make(plistValue: value, debugOverride: nil, debugBypass: nil)
            if config.baseURL != nil || config.isConfigured {
                Issue.record("不是 https 或格式不对，不该算配好了：\(value)")
            }
        }
    }

    // MARK: (e) Debug 构建不带地址 ⇒ 自动化碰不到真服务

    @Test func debugBuildCarriesNoRelayAddress() {
        // 单测宿主就是 Debug 构建的 App（`TEST_HOST` = smart tally.app），`Bundle.main` 是它的包。
        let raw = Bundle.main.object(forInfoDictionaryKey: RelayConfig.infoPlistKey) as? String
        #expect(raw != nil, "Info.plist 里该有 STRelayBaseURL 这个键（值来自构建设置 ST_RELAY_BASE_URL）")
        let value = raw ?? "（键不在）"
        if value != "" {
            Issue.record("""
                Debug 构建的 STRelayBaseURL 不是空串（现在是：\(value)）。单测、界面测试、实拍、评测跑的都是 Debug 构建，\
                Debug 填了真地址，它们就会碰到真的转发服务。Debug 填真地址之前先给夹具 / 测试加防护（见 docs/v7/ai/SHIP-A1-NOTES.md），再改这条。
                """)
        }
        let fromPlistOnly = RelayConfig.make(plistValue: raw, debugOverride: nil, debugBypass: nil)
        #expect(fromPlistOnly.isConfigured == false, "Debug 构建只看 Info.plist 的值：没配好 ⇒ 联网那条路整条不通")
        let bundled = RelayConfig.bundled
        if bundled.isConfigured {
            Issue.record("""
                RelayConfig.bundled 在单测里算作「配好了」。单测、界面测试、实拍、评测跑的都是 Debug 构建，不该碰真的转发服务：\
                要么 Debug 的 ST_RELAY_BASE_URL 不是空串，要么这个测试进程带了 -STRelayBaseURL 启动参数或 ST_RELAY_BASE_URL 环境变量。
                """)
        }
    }
}
