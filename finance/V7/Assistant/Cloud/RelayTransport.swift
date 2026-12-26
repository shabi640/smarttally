//
//  RelayTransport.swift
//  finance · v7 AI 接口批 · 转发服务的客户端（单元 F2；契约 docs/v7/ai/AI-CONTRACTS.md §2.15；线上格式见仓库 `relay/PROTOCOL.md`）
//
//  · `RelayConfig`：地址从 Info.plist 的 `STRelayBaseURL` 读（共享文件，总控加）；DEBUG 构建可被启动参数 / 环境变量覆盖；
//    只认 https，空 / 不是 https ⇒ `notConfigured`。
//  · `RelayAuthenticator`：握手（协议 §3–§6）= 领挑战 → 登记 attestation（每次安装一次）→ 领挑战 → 用 assertion + **订阅凭据**换会话票
//    （最长 1 小时，不会活过订阅）。票只在内存里；过期前 60 秒主动换，但提前量不超过票寿命的四分之一（第四轮 W6，审查清单 B4 ②：
//    一期最后一分钟里发的票只有几十秒，固定提前 60 秒会让每个请求都换票、撞上服务器每把钥匙每分钟 6 次的换票限速）；
//    `isSupported == false`（模拟器）时 DEBUG 走开发旁路（令牌只从启动参数 / 环境变量来），Release 直接 `unauthorized`，不降级、不旁路。
//  · 订阅（第三轮 RS1；RULINGS F8-46；契约 docs/v7/ai/SUB-CONTRACT.md §5「R1」）：每次要票之前先取苹果签名的订阅凭据
//    （`SubscriptionService.credentials()`）。**拿不到 ⇒ 不握手、不发请求**，抛 `consentWithdrawn`（「这一次一个字节都没发」那一档）；
//    拿到了，建会话时带上交易 JWS，设备钥匙签的 client_data 里写着它的摘要。服务器说订阅不行（`subscription_*`）⇒ 刷新一遍本机的订阅快照，
//    再取一次凭据：变了（续订之后 StoreKit 给了新一期的交易）就带新的重握一次，只这一次（第四轮 W6，审查清单 B4 ①；在 `RelayTransport.send`）。
//  · 订阅那三档的落点（第三轮 RS2；RULINGS F9-50 / 51 / 53）：服务器说订阅没通过验证、刷新之后本机仍认为订着 ⇒ `subscriptionRejected`
//    （刷新之后本机也认为没订着 ⇒ `consentWithdrawn`，落「订阅停了」那一套）；第 4 台设备 ⇒ `subscriptionDeviceLimit`（带回包的 `limit`）；
//    这一期的额度用完 ⇒ `subscriptionPeriodQuotaExceeded`（带回包的 `resets_at`）。三档都不重试（订阅没过验证那一档：凭据变了的那一次除外，见上）。
//  · 逐请求签名（协议 §8.0）：**每一个**掌柜请求（含 401 之后与坏输出之后的重发）都现签一份 App Attest assertion，
//    盖住方法、路径、请求体、这张票、时间戳（按握手时对过的服务器的钟）；放在 `X-ST-Assertion` / `X-ST-Timestamp` 两个头里。开发旁路不签。
//  · `RelayTransport.send`：`POST /v1/keeper/messages`（协议 §8），非流式；401（票过期 / 作废 / 签名没过）/ `device_unknown` ⇒ 重握手**一次**
//    再发同一个请求；`upstream_bad_output` ⇒ 原样重发一次（协议 §9）；其余按错误码映射到 `AssistantTransportError`（表在 `RelayWire.error`）。
//  · 联网同意闸（FX-A · R1-1 / R3-01）：`allowed` 在**每一次 HTTP 请求之前**现读（掌柜请求、401 之后的重发、`upstream_bad_output`
//    的重发、握手的每一步都算）；不是「同意」⇒ 一个字节不发、抛 `consentWithdrawn`。`RootComposition.wire` 传的是现读
//    `AssistantConsentStore.current == .granted`。
//  · 分区与同意（下一版 · 中国内地，所有者 2026-11-24）：换票 `POST /v1/session` 的 200 回包多一格 `upstream_region`（"us" 或 "cn"，服务器说这个设备的请求发到哪一区；
//    今天线上的服务器不带这一格 = us）。`RelayAuthenticator.session` 照 `KeeperRegion.fromServer` 读：不认的值（别的字符串、不是字符串）⇒ `malformed`，不发；
//    认得 ⇒ 记下（`onServerRegion`，默认写 `KeeperRegionStore`）并放进票（`RelaySessionToken.upstreamRegion`）。
//    `RelayTransport.send` 每一发之前（拿到票、逐请求签名之前；401 重握手之后也过这一道）拿票的一区跟同意那张卡的一区（`consentRegion`，默认
//    `AssistantConsentStore.consentRegion`）比：对不上 ⇒ 抛 `consentRegionChanged(to: 票的一区)`，这一次一句话都没发（换票只带设备签名和订阅凭据）。
//    开发旁路令牌（只有 DEBUG）当作 DEBUG 调试覆盖说的那一区（没设 = us）。非内地、服务器回 us 或不带这一格：行为与改前相同。
//  · 握手失败的记号（FX-A · R3-12）：握手以 `unauthorized` 失败（服务器配错 / 设备被停用 / 证明一再不过）之后
//    `handshakeCooldown` 秒内不再重走握手，直接报 `handshakeCooldown(until:)`（第四轮 W7b；原来报 `unauthorized`）
//    （免得每句话都领挑战、建新 key、撞未鉴权端点的限速）。
//  · 请求体只带 App 能决定的字段：`system` / `tools` / `messages` / `output_config.format`；模型、effort、`max_tokens`、thinking、
//    beta、`context_management`、采样参数一个都不带（服务器钉死，协议 §8.2）。回来的 message 原样交回上层。
//  · ⛔ 不记录、不落盘请求和回复的内容（没有 print / os_log）；⛔ URL 只有固定的路径，不放任何用户数据；⛔ App 里没有任何 key；
//    ⛔ 除了配置的转发服务地址不连别处。单测用 `URLProtocol` 桩 + 假的 `AppAttestService`，不连真服务。
//

import Foundation
import CryptoKit

// MARK: - 配置

/// 转发服务在哪。
struct RelayConfig: Hashable, Sendable {
    /// Info.plist 里放地址的键（共享文件，由总控加；值来自构建配置）。
    static let infoPlistKey = "STRelayBaseURL"
    /// DEBUG 构建的覆盖：启动参数 `-STRelayBaseURL https://…` 或环境变量 `ST_RELAY_BASE_URL`。
    static let debugBaseURLArgument = "-STRelayBaseURL"
    static let debugBaseURLEnvironment = "ST_RELAY_BASE_URL"
    /// DEBUG 构建的开发旁路令牌（协议 §7）：启动参数 `-STRelayDevBypassToken …` 或环境变量 `ST_RELAY_DEV_BYPASS_TOKEN`。
    /// ⛔ 这串字符不进代码、不进仓库，只放在本机 scheme 的环境变量里。
    static let debugBypassArgument = "-STRelayDevBypassToken"
    static let debugBypassEnvironment = "ST_RELAY_DEV_BYPASS_TOKEN"

    /// 只会是 https 的地址；没配 / 不是 https ⇒ nil。
    var baseURL: URL?
    /// 开发旁路令牌。只有 DEBUG 构建的 `bundled` 会填；Release 构建即便有人填了，`RelayAuthenticator` 也不用（编译期就没有那条路）。
    var devBypassToken: String?

    init(baseURL: URL?, devBypassToken: String? = nil) {
        self.baseURL = baseURL
        self.devBypassToken = devBypassToken
    }

    /// 从 App 包里读（DEBUG 下先看启动参数 / 环境变量）。
    static var bundled: RelayConfig {
        let plist = Bundle.main.object(forInfoDictionaryKey: infoPlistKey) as? String
        #if DEBUG
        let info = ProcessInfo.processInfo
        return make(plistValue: plist,
                    debugOverride: launchValue(info.arguments, debugBaseURLArgument) ?? info.environment[debugBaseURLEnvironment],
                    debugBypass: launchValue(info.arguments, debugBypassArgument) ?? info.environment[debugBypassEnvironment])
        #else
        return make(plistValue: plist, debugOverride: nil, debugBypass: nil)
        #endif
    }

    /// 纯函数（单测用）：覆盖值非空就用覆盖值（照样只认 https，不悄悄退回 Info.plist），否则用 Info.plist 的值。
    static func make(plistValue: String?, debugOverride: String?, debugBypass: String?) -> RelayConfig {
        let override = debugOverride?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let url = override.isEmpty ? httpsURL(plistValue) : httpsURL(override)
        let bypass = debugBypass?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return RelayConfig(baseURL: url, devBypassToken: bypass.isEmpty ? nil : bypass)
    }

    /// 只认带主机名的 https 地址。
    static func httpsURL(_ text: String?) -> URL? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// 能用的地址（手写的 `RelayConfig(baseURL:)` 也再核一遍 https）。
    var validatedBaseURL: URL? {
        guard let baseURL, baseURL.scheme?.lowercased() == "https", baseURL.host?.isEmpty == false else { return nil }
        return baseURL
    }

    var isConfigured: Bool { validatedBaseURL != nil }

    private static func launchValue(_ arguments: [String], _ flag: String) -> String? {
        guard let i = arguments.firstIndex(of: flag), arguments.indices.contains(i + 1) else { return nil }
        return arguments[i + 1]
    }
}

// MARK: - HTTP

/// 发一次 POST、读回状态码与错误码。只认协议里的固定路径。
struct RelayHTTP: Sendable {

    /// 掌柜请求的超时：服务器给一次掌柜请求的全程 90 秒（协议 §1「超时」，`UPSTREAM_TIMEOUT_MS`），App 至少等 100 秒才一定拿得到服务器的回答
    /// （RULINGS H3-82；原来服务器 180 秒、App 190 秒）。依据是 Windows 评测会话 2026-11-13 实测（直连 API 15,017 次调用）：工具路线首轮最长 7.70 秒、
    /// 后续轮最长 8.02 秒，带压缩的一轮 6.5 / 11 秒，跑满 12,000 上限的两次 63.8 / 66.6 秒。服务器那头调长之前，这里要先跟着调。
    static let keeperTimeout: TimeInterval = 100
    /// 握手三个端点的超时（服务器那边不调上游；这个数是工程取值，不是协议规定）。
    static let handshakeTimeout: TimeInterval = 30

    struct Reply: Sendable {
        var status: Int
        var body: Data
        /// 错误体里的 `error.code`（协议 §1：App 只按 `code` 分支）。
        var code: String?
        /// `error.retry_after`，没有就看响应头 `Retry-After`。
        var retryAfter: Int?
        /// `error.limit`（`subscription_device_limit` 带的「几台」；协议 §5）。原样的整数，合不合用由 `RelayWire.deviceLimit` 判。
        var limit: Int?
        /// `error.resets_at`（`subscription_period_quota_exceeded` 带的下一次续费日；协议 §8.5）。读不出 = nil。
        var resetsAt: Date?

        var isSuccess: Bool { (200..<300).contains(status) }
    }

    let session: URLSession

    func post(_ url: URL, json body: Data?, bearer: String?, timeout: TimeInterval, headers: [String: String] = [:]) async throws -> Reply {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let bearer { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw error.code == .cancelled ? AssistantTransportError.cancelled : AssistantTransportError.offline
        } catch is CancellationError {
            throw AssistantTransportError.cancelled
        } catch {
            throw AssistantTransportError.offline
        }
        guard let http = response as? HTTPURLResponse else { throw AssistantTransportError.malformed }
        var reply = Reply(status: http.statusCode, body: data)
        if !reply.isSuccess {
            let parsed = try? AssistantJSON.parse(data)
            reply.code = parsed?["error"]?["code"]?.stringValue
            reply.retryAfter = parsed?["error"]?["retry_after"]?.intValue
                ?? (http.value(forHTTPHeaderField: "Retry-After")).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            reply.limit = parsed?["error"]?["limit"]?.intValue
            reply.resetsAt = RelayWire.resetsAt(parsed?["error"]?["resets_at"])
        }
        return reply
    }
}

extension URLSession {
    /// 转发服务专用：不存 cookie、不走缓存、没网立刻失败（不排队等网）。
    static let relayDefault: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = RelayHTTP.keeperTimeout
        c.waitsForConnectivity = false
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()
}

// MARK: - 握手与会话令牌

/// 会话票（协议 §6）：不透明字符串，只放内存。服务器把它绑在一把设备钥匙和一笔订阅上。
struct RelaySessionToken: Hashable, Sendable {
    var value: String
    var expiresAt: Date
    /// 什么时候主动换新（`RelayAuthenticator.refreshAt`：过期前 60 秒，但提前量不超过这张票寿命的四分之一）。
    var refreshAt: Date
    /// 哪个转发服务发的（换了地址就不能用）。
    var baseURL: URL
    /// 换这张票时用的那把 App Attest key：之后每个请求都得用它签名（协议 §8.0）。
    var keyId: String = ""
    /// 这张票绑着的那笔订阅（原始交易号）：本机的订阅换了一笔，这张票就不再用。
    var originalTransactionID: String = ""
    /// 服务器的钟 − 本机的钟（秒），握手那一刻量的（响应里的 `server_time`；没给 = 0）。逐请求签名的时间戳按服务器的钟写，
    /// 本机的钟不准也不会被拒。
    var clockOffset: TimeInterval = 0
    /// 换这张票时服务器说的那一区（回包的 `upstream_region`；没有这一格 = us）。`RelayTransport.send` 每一发之前拿它跟同意那张卡的一区比。
    var upstreamRegion: KeeperRegion = .us
}

/// 订阅这一侧给转发层的两个口子（生产 = `SubscriptionCenter.shared.service`；单测注入假的）。
struct RelaySubscriptionAccess: Sendable {
    /// 苹果签名的订阅凭据；nil = 现在没订着 / 本机验签没过 ⇒ 不握手、不发请求。
    var credentials: @Sendable () async -> SubscriptionCredentials?
    /// 服务器说这笔订阅不行（无效 / 到期 / 已撤销 / 沙盒被拒）：让本机的订阅快照重新取一遍，「订阅到期」那一套落点由快照驱动。
    var serverRejected: @Sendable () async -> Void

    static let live = RelaySubscriptionAccess(credentials: { await liveCredentials() }, serverRejected: { await liveRefresh() })

    @MainActor private static func liveCredentials() async -> SubscriptionCredentials? {
        await SubscriptionCenter.shared.service.credentials()
    }

    @MainActor private static func liveRefresh() async {
        await SubscriptionCenter.shared.service.refresh()
    }
}

/// 握手：拿到能放进 `Authorization: Bearer` 的那串。同一时刻只有一次握手在跑，几个请求一起等它。
actor RelayAuthenticator {

    enum Bearer: Hashable, Sendable {
        case session(RelaySessionToken)
        /// DEBUG 构建的开发旁路（协议 §7）：被拒了也没法重握手；没有设备钥匙，不做逐请求签名。
        case bypass(String)

        var value: String {
            switch self {
            case .session(let token): return token.value
            case .bypass(let s): return s
            }
        }
    }

    /// 逐请求签名的两个头（协议 §8.0）。
    static let assertionHeader = "X-ST-Assertion"
    static let timestampHeader = "X-ST-Timestamp"

    /// 令牌在 `expires_at` 之前多久就主动换（协议 §6 的建议）。
    static let refreshMargin: TimeInterval = 60
    /// 提前量最多占这张票寿命的几分之几（第四轮 W6，审查清单 B4 ②；协议 §6）。服务器发的票不会活过订阅这一期，一期最后一分钟里发的只有几十秒：
    /// 固定提前 60 秒的话这种票一拿到就「该换了」，每个请求都换一次票，一分钟第 7 次撞上服务器每把钥匙每分钟 6 次的换票限速。
    /// 取四分之一：一期最后 60 秒里每秒一句（最坏的节奏）一共换 3 次票（`AIW6RelayRenewalTests.theLastMinuteOfAPeriodNeverHitsTheExchangeLimit` 量的）。
    /// 一小时的票四分之一是 15 分钟，照旧按 60 秒。很短的票提前量也很短，请求在路上过期 ⇒ 401 ⇒ `send` 现成的「重握手一次再发」接住。
    static let refreshMarginFraction: Double = 0.25

    /// 这张票什么时候该主动换：过期前 `refreshMargin`，但不超过票寿命（发票到过期）的 `refreshMarginFraction`。
    static func refreshAt(issuedAt: Date, expiresAt: Date) -> Date {
        let life = max(0, expiresAt.timeIntervalSince(issuedAt))
        return expiresAt.addingTimeInterval(-min(refreshMargin, life * refreshMarginFraction))
    }
    /// 握手以 `unauthorized` 失败之后多久内不再重走（FX-A · R3-12；工程取值，取与 5 分钟分段同一个数，没有量过）。
    /// 没网 / 忙 / 服务器 5xx 不留记号（下一句照常再试）；握手成功就清掉。
    static let handshakeCooldown: TimeInterval = 300

    /// App 里共用的那一个（令牌只在内存里，几个 `RelayTransport` 共用才不会各握各的手）。
    static let shared = RelayAuthenticator(attest: AppAttestClient(), http: RelayHTTP(session: .relayDefault))

    private let attest: AppAttestClient
    private let http: RelayHTTP
    private let clock: @Sendable () -> Date
    private let subscription: RelaySubscriptionAccess
    /// 换票成功、认得服务器说的那一区时调（默认写 `KeeperRegionStore`，给「显示用的那一区」读；单测注入自己的、⛔ 不碰全局）。
    private let onServerRegion: @Sendable (KeeperRegion) -> Void
    private var cached: RelaySessionToken?
    private var inflight: (base: URL, task: Task<RelaySessionToken, Error>)?
    /// 上一次握手以 `unauthorized` / `subscriptionRejected` 失败：哪个地址、什么时候、当时带的是哪一份订阅凭据（它的摘要）、报的是哪一档。
    /// `handshakeCooldown` 内**带着同一份凭据**再来就直接报同一档，不再发请求（落的还是同一句话）；凭据换了（重新订上了 / 续订了）照常再握。
    private var failedHandshake: (base: URL, at: Date, credential: String, error: AssistantTransportError)?

    init(attest: AppAttestClient, http: RelayHTTP, clock: @escaping @Sendable () -> Date = { StreetClock.now() },
         subscription: RelaySubscriptionAccess = .live,
         onServerRegion: @escaping @Sendable (KeeperRegion) -> Void = { KeeperRegionStore.noteServerRegion($0) }) {
        self.attest = attest
        self.http = http
        self.clock = clock
        self.subscription = subscription
        self.onServerRegion = onServerRegion
    }

    /// 发请求用的令牌。`forceRefresh`：上一次被拒了（401 / `device_unknown`），扔掉内存里的令牌重新握手。
    /// `allowed`：握手的每一步 HTTP 请求之前现读（联网同意闸，见文件头）；不许 ⇒ 抛 `consentWithdrawn`、一步都不发。
    func bearer(base: URL, config: RelayConfig, forceRefresh: Bool,
                allowed: @escaping @Sendable () -> Bool = { true }) async throws -> Bearer {
        if !attest.isSupported {
            #if DEBUG
            if let token = config.devBypassToken, !token.isEmpty { return .bypass(token) }
            #endif
            throw AssistantTransportError.unauthorized
        }
        if forceRefresh { cached = nil }
        // 订阅凭据每次现取（本机的事，不出网）：拿不到 = 现在没订着 ⇒ 手里还有没过期的票也不用，一个字节都不发。
        guard let credentials = await subscription.credentials(), !credentials.transactionJWS.isEmpty else {
            cached = nil
            throw AssistantTransportError.consentWithdrawn
        }
        // 上面等了一下（actor 可重入）：这期间别人可能已经握好了手，所以缓存在这之后才看。
        if let c = cached, c.baseURL == base, c.originalTransactionID == credentials.originalTransactionID, c.refreshAt > clock() {
            return .session(c)
        }
        let credential = AppAttestClient.sha256Hex(Data(credentials.transactionJWS.utf8))
        if let failed = failedHandshake, failed.base == base, failed.credential == credential,
           clock().timeIntervalSince(failed.at) < Self.handshakeCooldown {
            // 刚握手失败过：这几分钟里不再领挑战、不再建 key（R3-12）。上回是 `unauthorized` ⇒ 报冷却这一档、带上到点的时刻
            // （第四轮 W7b，稿图 173 第 3 句；原来报的还是 `unauthorized`，会话那边说不出「几点之后再试」）；订阅没过验证照旧报上回那一档。
            if failed.error == .unauthorized {
                throw AssistantTransportError.handshakeCooldown(until: failed.at.addingTimeInterval(Self.handshakeCooldown))
            }
            throw failed.error
        }
        guard allowed() else { throw AssistantTransportError.consentWithdrawn }
        if let running = inflight, running.base == base {
            do {
                return .session(try await running.task.value)
            } catch {
                throw Self.transportError(error)
            }
        }
        let task = Task { try await self.handshake(base: base, credentials: credentials, allowed: allowed) }
        inflight = (base, task)
        do {
            let token = try await task.value
            inflight = nil
            cached = token
            failedHandshake = nil
            return .session(token)
        } catch {
            inflight = nil
            let mapped = Self.transportError(error)
            if mapped == .unauthorized || mapped == .subscriptionRejected { failedHandshake = (base, clock(), credential, mapped) }
            throw mapped
        }
    }

    /// 给这一个请求签名（协议 §8.0）：assertion 盖住方法、路径、请求体、这张票、时间戳。每发一次都要现签（计数器每签一次加一，
    /// 服务器只收变大的）。签不出来（系统不认这把 key 了）⇒ 抛错，调用方当作要重握手。
    func requestSignature(for token: RelaySessionToken, method: String, path: String, body: Data) async throws -> [String: String] {
        let timestamp = String(Int64(((clock().timeIntervalSince1970 + token.clockOffset) * 1000).rounded()))
        let clientData = AppAttestClient.requestClientData(method: method, path: path, body: body, token: token.value, timestampMs: timestamp)
        let assertion = try await attest.assert(keyId: token.keyId, clientData: clientData)
        return [Self.assertionHeader: assertion.base64EncodedString(), Self.timestampHeader: timestamp]
    }

    /// 内存里的令牌（单测看）。
    var currentToken: RelaySessionToken? { cached }

    // MARK: 三步

    private enum SessionOutcome {
        case token(RelaySessionToken)
        /// 挑战作废 / 签名没过：重领挑战再签一次。
        case retry
        /// key 不行了（服务器不认识这台设备、系统说 key 坏了、签名一再不过）：新建 key 重新登记。
        case needsNewKey
    }

    private func handshake(base: URL, credentials: SubscriptionCredentials,
                           allowed: @escaping @Sendable () -> Bool) async throws -> RelaySessionToken {
        var key = try await attest.currentKey()
        var retried = false
        var renewed = false
        while true {
            try Task.checkCancellation()
            if !key.registered {
                key = try await register(base: base, key: key, allowed: allowed)
            }
            switch try await session(base: base, key: key, credentials: credentials, allowed: allowed) {
            case .token(let token):
                return token
            case .retry where !retried:
                retried = true
            case .retry, .needsNewKey:
                // 签名第二次还不过，按 `device_unknown` 处理（协议 §5）；新 key 只换一次，再不行就是用不了。
                guard !renewed else { throw AssistantTransportError.unauthorized }
                renewed = true
                retried = false
                key = try await attest.newKey()
            }
        }
    }

    /// 领挑战（协议 §3）。挑战是不透明字符串，原样用。
    private func fetchChallenge(base: URL, allowed: @Sendable () -> Bool) async throws -> String {
        guard allowed() else { throw AssistantTransportError.consentWithdrawn }
        let reply = try await http.post(base.appending(path: "v1/attest/challenge"), json: nil, bearer: nil, timeout: RelayHTTP.handshakeTimeout)
        guard reply.isSuccess else { throw RelayWire.error(reply) }
        guard let challenge = (try? AssistantJSON.parse(reply.body))?["challenge"]?.stringValue, !challenge.isEmpty else {
            throw AssistantTransportError.malformed
        }
        return challenge
    }

    /// 登记（协议 §4）：`{key_id, attestation, challenge}`。成功或 409（之前已登记）都记成「登记过」，以后不再登记。
    private func register(base: URL, key start: AppAttestStoredKey, allowed: @Sendable () -> Bool) async throws -> AppAttestStoredKey {
        var key = start
        var replacedKey = false
        var retriedChallenge = false
        while true {
            try Task.checkCancellation()
            let challenge = try await fetchChallenge(base: base, allowed: allowed)
            let attestation: Data
            do {
                attestation = try await attest.attest(keyId: key.keyId, challenge: challenge)
            } catch AppAttestFailure.invalidKey {
                // 系统不认这把 key（例如上一次 attest 过但服务器没收到）：新建一把，只换一次。
                guard !replacedKey else { throw AssistantTransportError.unauthorized }
                replacedKey = true
                key = try await attest.newKey()
                continue
            }
            let body: AssistantJSON = ["key_id": .string(key.keyId),
                                       "attestation": .string(attestation.base64EncodedString()),
                                       "challenge": .string(challenge)]
            guard allowed() else { throw AssistantTransportError.consentWithdrawn }
            let reply = try await http.post(base.appending(path: "v1/attest/register"), json: body.renderedData(), bearer: nil,
                                            timeout: RelayHTTP.handshakeTimeout)
            if reply.isSuccess || reply.code == "device_already_registered" {
                await attest.markRegistered(key.keyId)
                return AppAttestStoredKey(keyId: key.keyId, registered: true)
            }
            switch reply.code {
            case "challenge_invalid" where !retriedChallenge:
                retriedChallenge = true
            case "attestation_invalid" where !replacedKey:
                // 丢掉这把 key，新建一把再试一次；仍失败就当作设备不支持（协议 §4）。
                replacedKey = true
                key = try await attest.newKey()
            case "challenge_invalid", "attestation_invalid":
                throw AssistantTransportError.unauthorized
            default:
                throw RelayWire.error(reply)
            }
        }
    }

    /// 换会话票（协议 §5）：`{key_id, assertion, client_data, subscription: {transaction}}`；签的和上传的是同一份 `client_data` 字节，
    /// 里面写着订阅凭据的摘要。只带交易 JWS：续订信息服务器自己去问苹果，带上去只会多一种被拒的可能。
    private func session(base: URL, key: AppAttestStoredKey, credentials: SubscriptionCredentials,
                         allowed: @Sendable () -> Bool) async throws -> SessionOutcome {
        let challenge = try await fetchChallenge(base: base, allowed: allowed)
        let clientData = AppAttestClient.sessionClientData(challenge: challenge, transactionJWS: credentials.transactionJWS)
        let assertion: Data
        do {
            assertion = try await attest.assert(keyId: key.keyId, clientData: clientData)
        } catch AppAttestFailure.invalidKey {
            return .needsNewKey      // 重装之后钥匙串里还留着旧 key id，系统已经不认了
        }
        let body: AssistantJSON = ["key_id": .string(key.keyId),
                                   "assertion": .string(assertion.base64EncodedString()),
                                   "client_data": .string(clientData.base64EncodedString()),
                                   "subscription": ["transaction": .string(credentials.transactionJWS)]]
        guard allowed() else { throw AssistantTransportError.consentWithdrawn }
        let reply = try await http.post(base.appending(path: "v1/session"), json: body.renderedData(), bearer: nil,
                                        timeout: RelayHTTP.handshakeTimeout)
        if reply.isSuccess {
            guard let parsed = try? AssistantJSON.parse(reply.body), let token = parsed["token"]?.stringValue, !token.isEmpty else {
                throw AssistantTransportError.malformed
            }
            let now = clock()
            let expiresAt: Date
            if let seconds = parsed["expires_in"]?.doubleValue, seconds > 0 {
                expiresAt = now.addingTimeInterval(seconds)
            } else if let text = parsed["expires_at"]?.stringValue, let date = Self.isoDate(text) {
                expiresAt = date
            } else {
                throw AssistantTransportError.malformed
            }
            // 服务器的钟（毫秒）：逐请求签名的时间戳按它算。没给就当两边的钟一样。
            let offset = parsed["server_time"]?.doubleValue.map { $0 / 1000 - now.timeIntervalSince1970 } ?? 0
            // 服务器说这个设备的请求发到哪一区（下一版 · 中国内地）：没有这一格 / null = us；认得的 us / cn 记下并放进票；
            // 不认的值（别的字符串、不是字符串）= 回包坏了，不发（`malformed`）。
            guard let region = KeeperRegion.fromServer(parsed["upstream_region"]) else { throw AssistantTransportError.malformed }
            onServerRegion(region)
            return .token(RelaySessionToken(value: token, expiresAt: expiresAt, refreshAt: Self.refreshAt(issuedAt: now, expiresAt: expiresAt),
                                            baseURL: base, keyId: key.keyId,
                                            originalTransactionID: credentials.originalTransactionID, clockOffset: offset,
                                            upstreamRegion: region))
        }
        switch reply.code {
        case "challenge_invalid", "assertion_invalid": return .retry
        case "device_unknown": return .needsNewKey
        case "device_revoked": throw AssistantTransportError.unauthorized   // 停用了：不再重试、不换 key
        case let code? where RelayWire.subscriptionRejections.contains(code):
            // 服务器（问过苹果）说这笔订阅不行：不重试、不换 key；让本机的订阅快照重新取一遍。
            // 刷新之后本机也认为没订着：`send` 那头看到闸关了，改报 `consentWithdrawn`（「订阅停了」那一套）；仍认为订着 = 这一档（F9-50）。
            await subscription.serverRejected()
            throw AssistantTransportError.subscriptionRejected
        default: throw RelayWire.error(reply)
        }
    }

    private static func isoDate(_ text: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: text) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: text)
    }

    /// 握手里冒出来的错 → 传输错。
    static func transportError(_ error: Error) -> AssistantTransportError {
        if let e = error as? AssistantTransportError { return e }
        if error is CancellationError { return .cancelled }
        switch error as? AppAttestFailure {
        case .serverUnavailable?: return .offline        // 苹果的 App Attest 服务连不上：多半是没网
        case .unsupported?, .invalidKey?, .failed?: return .unauthorized
        case nil: return .unauthorized
        }
    }
}

// MARK: - 线上的字节

/// 请求体、回复、错误码 ↔ Swift 这一侧。纯函数，单测直接对拍。
enum RelayWire {

    /// 掌柜端点的路径：发请求用它，逐请求签名里签的也是它（协议 §8.0；转发服务前面有没有路径前缀都签这一串）。
    static let keeperPath = "/v1/keeper/messages"

    /// 服务器说「这笔订阅不行」的四种码（协议 §9）：订阅凭据没过 / 苹果说到期了 / 已撤销（退款）/ 沙盒订阅而服务器不收。
    static let subscriptionRejections: Set<String> = ["subscription_invalid", "subscription_expired", "subscription_revoked",
                                                      "subscription_sandbox_rejected"]

    /// 每个进程一份随机盐：`conversation_id` 由它和这段对话的第一条消息算出来（见 `conversationID`）。
    private static let conversationSalt = UUID().uuidString

    /// `POST /v1/keeper/messages` 的请求体（协议 §8.1）：顶层只有 `route`、`conversation_id`（`tools` 路线）、`request`。
    static func body(for request: AssistantCloudRequest) -> AssistantJSON {
        var inner: [String: AssistantJSON] = ["messages": .array(request.messages)]
        if !request.system.isEmpty { inner["system"] = .array(request.system) }
        if let tools = request.tools, !tools.isNull, tools.arrayValue?.isEmpty != true { inner["tools"] = tools }
        // 整个格式对象原样放进 `output_config.format`；`output_config` 里不放别的键（effort 由服务器钉死）。
        if let format = request.outputFormat, !format.isNull { inner["output_config"] = ["format": format] }
        var top: [String: AssistantJSON] = ["route": .string(request.route.rawValue), "request": .object(inner)]
        if request.route == .tools, let id = request.conversationId ?? conversationID(for: request) { top["conversation_id"] = .string(id) }
        return .object(top)
    }

    /// `tools` 路线的 `conversation_id`（协议 §8.1：一段对话一个值，新开一段就换）。
    /// 契约的 `AssistantCloudRequest` 还没有放这个值的格（见 F2-NOTES ⑥），这里先用本地适配：
    /// 一段对话 = 一份只追加的 messages，第一条（带上下文头的那条 user 消息）在整段里不变、新开一段必然不同，
    /// 所以取 `SHA256(进程盐 ‖ 第一条消息的规范写法)` 的前 16 字节（hex）。加盐 ⇒ 服务器拿到的串反推不出内容。
    static func conversationID(for request: AssistantCloudRequest) -> String? {
        guard let first = request.messages.first else { return nil }
        let digest = SHA256.hash(data: Data((conversationSalt + "\u{1F}" + first.rendered()).utf8))
        return "c" + digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// 200 的 body（上游的完整 message，原样）→ 回复。`content` 整个数组原样留着。
    static func response(from data: Data) throws -> AssistantCloudResponse {
        guard let message = try? AssistantJSON.parse(data), let content = message["content"]?.arrayValue else {
            throw AssistantTransportError.malformed
        }
        let stop = message["stop_reason"]?.stringValue.flatMap(AssistantCloudResponse.StopReason.init(rawValue:)) ?? .other
        return AssistantCloudResponse(content: content, stopReason: stop, usage: usage(message["usage"]),
                                      model: message["model"]?.stringValue)
    }

    /// 用量：顶层四项 + `usage.iterations` 里压缩那一步的四项（契约「含压缩那一步」；与服务器记账同口径，见 relay/src/keeper/pricing.ts）。
    static func usage(_ json: AssistantJSON?) -> AssistantUsage {
        func part(_ j: AssistantJSON?) -> AssistantUsage {
            AssistantUsage(inputTokens: j?["input_tokens"]?.intValue ?? 0,
                           cacheReadTokens: j?["cache_read_input_tokens"]?.intValue ?? 0,
                           cacheWriteTokens: j?["cache_creation_input_tokens"]?.intValue ?? 0,
                           outputTokens: j?["output_tokens"]?.intValue ?? 0)
        }
        var total = part(json)
        for step in json?["iterations"]?.arrayValue ?? [] where step["type"]?.stringValue == "compaction" {
            total = total + part(step)
        }
        return total
    }

    /// 错误码 → 传输错（协议 §9 全表；落点见契约 §2.16）。先认 `code`，认不得再看状态码。
    static func error(_ reply: RelayHTTP.Reply) -> AssistantTransportError {
        error(status: reply.status, code: reply.code, retryAfter: reply.retryAfter, limit: reply.limit, resetsAt: reply.resetsAt)
    }

    /// `limit` / `resetsAt`：回包 `error` 里的那两格（只有设备数到顶 / 这一期用完两种码用得上；别处不传 = 没有）。
    static func error(status: Int, code: String?, retryAfter: Int?, limit: Int? = nil, resetsAt: Date? = nil) -> AssistantTransportError {
        switch code {
        // 新开一段再发（循环自己会做一次）
        case "context_too_large", "payload_too_large", "upstream_invalid_request":
            return .contextTooLarge
        // 今天这台设备的额度用完；这笔订阅（名下几台设备合计）今天的量用完 —— 同一句「今天的次数用完了，明天再来」
        case "quota_requests_exceeded", "quota_tokens_exceeded", "subscription_quota_exceeded":
            return .quotaExceeded(retryAfter: retryAfter)
        // 第三轮 RS2：这一期（跟续费日走）的额度用完了（F9-53）—— 专门一句，日子取 `resets_at`
        case "subscription_period_quota_exceeded":
            return .subscriptionPeriodQuotaExceeded(resetsAt: resetsAt)
        // 第三轮 RS2：同一笔订阅最近一天里用过的设备到顶了（F9-51 / 52）—— 专门一句，几台取 `limit`
        case "subscription_device_limit":
            return .subscriptionDeviceLimit(limit: deviceLimit(limit))
        // 第三轮 RS2：服务器说订阅没通过验证（F9-50）。握手那条路先刷新本机快照、再看闸（见 `RelayAuthenticator.session` 与 `send`）。
        case let c? where subscriptionRejections.contains(c):
            return .subscriptionRejected
        // 等一会儿：限流、并发、上游忙 / 被限流、全服务预算用完、新登记太多、服务器这会儿向苹果查不到订阅状态（协议：一律提示「现在连不上」）
        case "rate_limited", "too_many_concurrent", "upstream_rate_limited", "upstream_busy", "budget_exhausted", "registration_limited",
             "subscription_check_unavailable":
            return .busy(retryAfter: retryAfter)
        // 连不上 / 超时
        case "upstream_unreachable", "upstream_timeout":
            return .offline
        // 上游输出解析不了（已经原样重发过一次）
        case "upstream_bad_output":
            return .malformed
        // 设备验证：走到这里说明已经重握手过一次。逐请求签名没过同此。
        case "unauthorized", "token_invalid", "token_expired", "device_unknown", "device_revoked",
             "attestation_invalid", "assertion_invalid", "challenge_invalid", "request_signature_invalid":
            return .unauthorized
        // 上游 5xx、服务器配置错、内部错误、客户端 bug（invalid_json / invalid_request / field_not_allowed / tool_not_allowed /
        // block_not_allowed / unsupported_media_type / not_found）：一律按状态码报 server
        case .some:
            return .server(status: status)
        case nil:
            switch status {
            case 401: return .unauthorized
            // 没带 `error.code` 的 403 = 不是我们的服务器回的：转发服务回的每一个错都带 `code`（`relay/src` 里全是 `RelayError(status, code, …)`），
            // 没有 code 的 403 只可能是服务器前面那一层代理（Cloudflare 的质询 / 拦截页，回包是它自己的网页）。当「现在连不上」：
            // 不当「这台设备用不了」，也就不留握手失败的记号、不进 5 分钟冷却（POST-1.0 1.9；RULINGS H5-150；题 104）。带 code 的 403 照上面按 code 走，一个都没动。
            case 403: return .offline
            case 413, 422: return .contextTooLarge
            case 429: return .busy(retryAfter: retryAfter)
            case 504: return .offline
            default: return .server(status: status)
            }
        }
    }

    /// 回包 `error.limit` 合不合用：只认 1–100 的整数（与转发服务 `SUBSCRIPTION_MAX_DEVICES` 的取值范围一样）；别的当没给（那句话按 3 台印）。
    static func deviceLimit(_ raw: Int?) -> Int? {
        guard let raw, (1...100).contains(raw) else { return nil }
        return raw
    }

    /// 回包 `error.resets_at`：转发服务写的是 ISO 8601（`Date.toISOString()`，带毫秒、`Z` 结尾）；不带毫秒的也认。
    /// 不是字符串 / 读不出 = nil（当没有：那句话只说前半句，不编日子）。
    static func resetsAt(_ json: AssistantJSON?) -> Date? {
        guard let text = json?.stringValue?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: text) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: text)
    }
}

// MARK: - 传输

struct RelayTransport: AssistantTransport {
    let config: RelayConfig
    private let http: RelayHTTP
    private let auth: RelayAuthenticator
    /// 联网同意闸（见文件头）：每一次 HTTP 请求之前现读；false ⇒ 抛 `consentWithdrawn`，一个字节都不发。
    let allowed: @Sendable () -> Bool
    /// 用户点头的那张同意卡写的是哪一区（下一版 · 中国内地）：每一发之前现读，跟这张票的一区比（见文件头）。默认读 `AssistantConsentStore.consentRegion`。
    let consentRegion: @Sendable () -> KeeperRegion

    /// App 用的：包里的地址、共用的握手（令牌只在内存里）。`allowed` 由 `RootComposition.wire` 给（现读联网同意）。
    init(config: RelayConfig = .bundled, allowed: @escaping @Sendable () -> Bool = { true },
         consentRegion: @escaping @Sendable () -> KeeperRegion = { AssistantConsentStore.consentRegion }) {
        self.config = config
        self.http = RelayHTTP(session: .relayDefault)
        self.auth = .shared
        self.allowed = allowed
        self.consentRegion = consentRegion
    }

    /// 单测用：自己的 `URLSession`（挂 `URLProtocol` 桩）、自己的 App Attest（假服务 + 内存钥匙串）、自己的钟、自己的订阅凭据。
    /// `consentRegion` / `onServerRegion`：单测注入自己的（⛔ 不碰全局存储）。
    init(config: RelayConfig, session: URLSession, attest: AppAttestClient, clock: @escaping @Sendable () -> Date = { StreetClock.now() },
         subscription: RelaySubscriptionAccess, allowed: @escaping @Sendable () -> Bool = { true },
         consentRegion: @escaping @Sendable () -> KeeperRegion = { AssistantConsentStore.consentRegion },
         onServerRegion: @escaping @Sendable (KeeperRegion) -> Void = { KeeperRegionStore.noteServerRegion($0) }) {
        self.config = config
        self.http = RelayHTTP(session: session)
        self.auth = RelayAuthenticator(attest: attest, http: http, clock: clock, subscription: subscription, onServerRegion: onServerRegion)
        self.allowed = allowed
        self.consentRegion = consentRegion
    }

    /// 握手状态（单测看内存里的令牌）。
    var authenticator: RelayAuthenticator { auth }

    func send(_ request: AssistantCloudRequest) async throws -> AssistantCloudResponse {
        guard allowed() else { throw AssistantTransportError.consentWithdrawn }
        guard let base = config.validatedBaseURL else { throw AssistantTransportError.notConfigured }
        let url = base.appending(path: String(RelayWire.keeperPath.dropFirst()))
        let body = RelayWire.body(for: request).renderedData()
        var forceRefresh = false
        var reauthed = false
        var resent = false
        var recheckedCredential = false
        while true {
            if Task.isCancelled { throw AssistantTransportError.cancelled }
            let bearer: RelayAuthenticator.Bearer
            do {
                bearer = try await auth.bearer(base: base, config: config, forceRefresh: forceRefresh, allowed: allowed)
            } catch AssistantTransportError.unauthorized where !allowed(), AssistantTransportError.subscriptionRejected where !allowed() {
                // 握手没成、而且这会儿已经不许联网了（例如服务器说订阅不行 → 本机快照刷新 → 订阅那一半的闸关了）：
                // 照「不许联网」那一档报（会话编排落「订阅停了」那一套），不说「连不上、再试一次」，也不说「订阅没通过验证」。
                throw AssistantTransportError.consentWithdrawn
            } catch AssistantTransportError.subscriptionRejected where !recheckedCredential {
                // 第四轮 W6（审查清单 B4 ①）：服务器说订阅不行，最常见的是续期之后的头一句——票卡在上一期的结束（协议 §5「票不会活过订阅」），
                // 重握手时手机带的还是上一期的凭据，服务器回 `subscription_expired`。握手那头已经让本机快照刷新过一遍（`serverRejected`），
                // 这里再要一次票：`bearer` 现取凭据，变了（StoreKit 给了新一期的交易）就带新的重握一次；没变，握手的冷却记号直接报同一档、
                // 一个字节都不多发；刷新之后拿不到凭据了 ⇒ `consentWithdrawn`（「订阅停了」那一套）。只这一次，不循环。
                recheckedCredential = true
                continue
            }
            forceRefresh = false
            // 同意的一区 ≠ 这张票的一区（下一版 · 中国内地）：这一次不发。每一发都过这一道（401 重握手之后区变了也拦得住）；
            // 这时只换过票（只带设备签名和订阅凭据），用户说的话一句都没出设备。开发旁路（只有 DEBUG）当作 DEBUG 调试覆盖说的那一区。
            let ticketRegion: KeeperRegion
            switch bearer {
            case .session(let token): ticketRegion = token.upstreamRegion
            case .bypass: ticketRegion = KeeperRegionStore.bypassRegion
            }
            if ticketRegion != consentRegion() { throw AssistantTransportError.consentRegionChanged(to: ticketRegion) }
            // 逐请求签名（协议 §8.0）：每一发都现签，重发也是。签不出来（系统不认这把 key 了）⇒ 重握手一次。
            var signature: [String: String] = [:]
            if case .session(let token) = bearer {
                do {
                    signature = try await auth.requestSignature(for: token, method: "POST", path: RelayWire.keeperPath, body: body)
                } catch {
                    guard !reauthed else { throw AssistantTransportError.unauthorized }
                    reauthed = true
                    forceRefresh = true
                    continue
                }
            }
            // 重发（401 之后 / 上游输出坏了）也是一次出设备：每一发之前都现读一次（撤回可能就发生在上一发的路上）。
            guard allowed() else { throw AssistantTransportError.consentWithdrawn }
            // 截止已过（调用方把这个任务取消了）就别再发：等握手的那一跳（`task.value`）不响应取消，握手回来时截止可能早就过了；
            // 到点之后才出门的请求没有人等它。和循环开头那一道同一个错。
            if Task.isCancelled { throw AssistantTransportError.cancelled }
            let reply = try await http.post(url, json: body, bearer: bearer.value, timeout: RelayHTTP.keeperTimeout, headers: signature)
            if reply.isSuccess { return try RelayWire.response(from: reply.body) }
            // 票过期 / 作废（含订阅被收紧）/ 签名没过 / 服务器不认识这台设备：重握手一次再发同一个请求（旁路令牌没得换）。
            let rejected = reply.status == 401 || reply.code == "device_unknown"
            if rejected, !reauthed, case .session = bearer {
                reauthed = true
                forceRefresh = true
                continue
            }
            // 上游输出解析不了：原样重发一次（协议 §9）。
            if reply.code == "upstream_bad_output", !resent {
                resent = true
                continue
            }
            throw RelayWire.error(reply)
        }
    }
}
