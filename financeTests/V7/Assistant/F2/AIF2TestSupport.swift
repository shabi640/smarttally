//
//  AIF2TestSupport.swift
//  financeTests · v7 AI 接口批 · 单元 F2 的测试件：`URLProtocol` 桩 + 照 `relay/PROTOCOL.md` 回放的假转发服务 + 假 App Attest + 内存钥匙串。
//
//  ⛔ 不连网络、不出现任何 key / 令牌的真值：挑战、令牌、attestation、assertion 都是 "ch-1" / "tok-1" 这类假串。
//  桩是进程级的（`URLProtocol` 只认类），所以用它的套件都挂 `.v7Serial`，每条测试开头 `AIF2FakeRelay.install()` 换一个新的假服务。
//

import Foundation
import CryptoKit
import DeviceCheck
@testable import finance

// MARK: - 假的转发服务

/// 一条桩回复：状态码 + 响应头 + 正文；或者干脆连不上。
struct AIF2Reply {
    var status: Int = 200
    var headers: [String: String] = [:]
    var body: Data = Data()
    var urlError: URLError.Code?

    static func json(_ status: Int, _ value: AssistantJSON, headers: [String: String] = [:]) -> AIF2Reply {
        var h = headers
        h["Content-Type"] = "application/json"
        return AIF2Reply(status: status, headers: h, body: value.renderedData())
    }

    /// 协议 §1 的错误体：`{"error": {"code", "message", "retry_after"?}, "request_id"}`。
    static func error(_ status: Int, _ code: String, retryAfter: Int? = nil, header retryAfterHeader: Int? = nil) -> AIF2Reply {
        var error: [String: AssistantJSON] = ["code": .string(code), "message": "测试"]
        if let retryAfter { error["retry_after"] = .number(Double(retryAfter)) }
        var headers: [String: String] = [:]
        if let retryAfterHeader { headers["Retry-After"] = String(retryAfterHeader) }
        return json(status, ["error": .object(error), "request_id": "req_test"], headers: headers)
    }

    static func offline(_ code: URLError.Code = .notConnectedToInternet) -> AIF2Reply {
        AIF2Reply(urlError: code)
    }
}

/// 桩收到的一次请求。
struct AIF2Recorded {
    var method: String
    var url: URL
    var path: String
    var headers: [String: String]
    var body: Data
    /// 这一发的请求超时（`URLRequest.timeoutInterval`；第四轮 W6 加，钉掌柜请求 100 秒 / 握手 30 秒）。
    var timeout: TimeInterval = 0

    var json: AssistantJSON? { try? AssistantJSON.parse(body) }
}

/// 照协议回放的假转发服务。默认：挑战 "ch-N"、登记 201、换令牌 "tok-N"（3600 秒）、掌柜按 `keeperReplies` 排队回。
/// 想让某一步出错：往对应的队列里塞回复（先进先出，用完回到默认）。
final class AIF2FakeRelay: @unchecked Sendable {

    private let lock = NSLock()
    private var _requests: [AIF2Recorded] = []
    private var challengeCount = 0
    private var tokenCount = 0

    var challengeReplies: [AIF2Reply] = []
    var registerReplies: [AIF2Reply] = []
    var sessionReplies: [AIF2Reply] = []
    var keeperReplies: [AIF2Reply] = []
    /// 换令牌时回的有效期（秒）。
    var tokenTTL = 3600
    /// 换令牌时回的 `server_time`（毫秒；协议 §5）。nil = 不带这个字段。
    var serverTimeMs: Double?
    /// 换令牌的自定义回复（第四轮 W6：按测试的钟算票的寿命、照服务器的样子限速）。`sessionReplies` 用完之后、默认回复之前问它，回 nil 就走默认。
    /// ⚠️ 在这个假服务的锁里被调：闭包里别回头碰这个假服务（会死锁）。
    var sessionHook: (@Sendable (AIF2Recorded) -> AIF2Reply?)?

    /// 当前装在桩上的那一个。
    nonisolated(unsafe) static var current: AIF2FakeRelay?

    /// 换一个新的假服务装上（每条测试开头调）。
    @discardableResult
    static func install() -> AIF2FakeRelay {
        let relay = AIF2FakeRelay()
        current = relay
        return relay
    }

    var requests: [AIF2Recorded] {
        lock.lock(); defer { lock.unlock() }
        return _requests
    }

    var paths: [String] { requests.map(\.path) }

    func requests(to path: String) -> [AIF2Recorded] { requests.filter { $0.path == path } }

    /// 一个只回掌柜的 200：最小的完整 message。
    static func message(_ content: [AssistantJSON] = [["type": "text", "text": "好"]], stop: String = "end_turn",
                        usage: AssistantJSON = ["input_tokens": 10, "output_tokens": 2]) -> AIF2Reply {
        .json(200, ["id": "msg_test", "type": "message", "role": "assistant", "model": "claude-haiku-5-5",
                    "content": .array(content), "stop_reason": .string(stop), "stop_sequence": nil, "usage": usage])
    }

    fileprivate func handle(_ recorded: AIF2Recorded) -> AIF2Reply {
        lock.lock(); defer { lock.unlock() }
        _requests.append(recorded)
        func pop(_ queue: inout [AIF2Reply]) -> AIF2Reply? { queue.isEmpty ? nil : queue.removeFirst() }
        switch recorded.path {
        case "/v1/attest/challenge":
            if let r = pop(&challengeReplies) { return r }
            challengeCount += 1
            return .json(200, ["challenge": .string("ch-\(challengeCount)"), "expires_in": 300])
        case "/v1/attest/register":
            if let r = pop(&registerReplies) { return r }
            return .json(201, ["registered": true, "environment": "development"])
        case "/v1/session":
            if let r = pop(&sessionReplies) { return r }
            if let hook = sessionHook, let r = hook(recorded) { return r }
            tokenCount += 1
            var body: [String: AssistantJSON] = ["token": .string("tok-\(tokenCount)"), "token_type": "Bearer",
                                                 "expires_in": .number(Double(tokenTTL)), "expires_at": "2026-11-24T10:41:00.000Z"]
            if let serverTimeMs { body["server_time"] = .number(serverTimeMs) }
            return .json(200, .object(body))
        case "/v1/keeper/messages":
            if let r = pop(&keeperReplies) { return r }
            return Self.message()
        default:
            return .error(404, "not_found")
        }
    }
}

/// `URLProtocol` 桩：把请求交给 `AIF2FakeRelay.current`。
final class AIF2StubProtocol: URLProtocol {

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url ?? URL(string: "https://invalid.test")!
        let recorded = AIF2Recorded(method: request.httpMethod ?? "GET", url: url, path: url.path,
                                    headers: request.allHTTPHeaderFields ?? [:], body: Self.body(of: request), timeout: request.timeoutInterval)
        guard let relay = AIF2FakeRelay.current else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let reply = relay.handle(recorded)
        if let code = reply.urlError {
            client?.urlProtocol(self, didFailWithError: URLError(code))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    /// 经 URLSession 之后 `httpBody` 变成了 `httpBodyStream`。
    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open(); defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }

    /// 挂着这个桩的 `URLSession`。
    static func session() -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [AIF2StubProtocol.self]
        return URLSession(configuration: c)
    }
}

// MARK: - 假 App Attest

/// 假的 `DCAppAttestService`：key id 是 32 字节的 base64（"key-1" 的 SHA256），attestation / assertion 是能认出来的假字节。
final class AIF2FakeAttest: AppAttestService, @unchecked Sendable {

    private let lock = NSLock()
    private let supported: Bool
    private var keyCount = 0
    private var _attestCalls: [(keyId: String, hash: Data)] = []
    private var _assertCalls: [(keyId: String, hash: Data)] = []
    /// 下一次 attest / assert 抛的错（先进先出）。
    var attestErrors: [Error] = []
    var assertErrors: [Error] = []

    init(supported: Bool = true) { self.supported = supported }

    var isSupported: Bool { supported }

    var generatedKeys: Int { lock.lock(); defer { lock.unlock() }; return keyCount }
    var attestCalls: [(keyId: String, hash: Data)] { lock.lock(); defer { lock.unlock() }; return _attestCalls }
    var assertCalls: [(keyId: String, hash: Data)] { lock.lock(); defer { lock.unlock() }; return _assertCalls }

    static func keyId(_ n: Int) -> String { Data(SHA256.hash(data: Data("key-\(n)".utf8))).base64EncodedString() }
    static func attestation(_ keyId: String) -> Data { Data("attestation-\(keyId)".utf8) }

    func generateKey() async throws -> String {
        lock.withLock {
            keyCount += 1
            return Self.keyId(keyCount)
        }
    }

    func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data {
        try lock.withLock {
            _attestCalls.append((keyId, clientDataHash))
            if !attestErrors.isEmpty { throw attestErrors.removeFirst() }
            return Self.attestation(keyId)
        }
    }

    func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data {
        try lock.withLock {
            _assertCalls.append((keyId, clientDataHash))
            if !assertErrors.isEmpty { throw assertErrors.removeFirst() }
            return Data("assertion-\(_assertCalls.count)".utf8)
        }
    }

    static func dcError(_ code: DCError.Code) -> NSError {
        NSError(domain: DCErrorDomain, code: code.rawValue)
    }
}

/// 内存里的「钥匙串」。
final class AIF2MemoryKeyStore: AppAttestKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: AppAttestStoredKey?

    init(_ initial: AppAttestStoredKey? = nil) { stored = initial }

    func load() -> AppAttestStoredKey? { lock.lock(); defer { lock.unlock() }; return stored }
    func save(_ key: AppAttestStoredKey) { lock.lock(); defer { lock.unlock() }; stored = key }
    func clear() { lock.lock(); defer { lock.unlock() }; stored = nil }
}

/// 假的订阅这一侧（第三轮 RS1）：给什么凭据可以改；服务器说订阅不行时被叫了几次记下来。
/// 凭据是认得出来的假串（不是 JWS、不是任何真凭据）。
final class AIF2FakeSubscription: @unchecked Sendable {
    private let lock = NSLock()
    private var _credentials: SubscriptionCredentials?
    private var _rejections = 0
    private var _fetches = 0
    /// 服务器说订阅不行之后要做的事（模拟「本机快照刷新之后发现真的没订着了」）。
    var onRejected: (@Sendable () -> Void)?

    static let transactionJWS = "fake.transaction.jws-1"
    static func credentials(_ jws: String = transactionJWS, original: String = "2000000000000001") -> SubscriptionCredentials {
        SubscriptionCredentials(transactionJWS: jws, renewalInfoJWS: "fake.renewal.jws-1", originalTransactionID: original, environment: .production)
    }

    init(_ credentials: SubscriptionCredentials? = AIF2FakeSubscription.credentials()) { _credentials = credentials }

    var credentials: SubscriptionCredentials? {
        get { lock.lock(); defer { lock.unlock() }; return _credentials }
        set { lock.lock(); _credentials = newValue; lock.unlock() }
    }
    var rejections: Int { lock.lock(); defer { lock.unlock() }; return _rejections }
    var fetches: Int { lock.lock(); defer { lock.unlock() }; return _fetches }

    var access: RelaySubscriptionAccess {
        RelaySubscriptionAccess(credentials: { [self] in fetch() }, serverRejected: { [self] in reject() })
    }

    private func fetch() -> SubscriptionCredentials? {
        lock.lock(); defer { lock.unlock() }
        _fetches += 1
        return _credentials
    }

    private func reject() {
        lock.lock(); _rejections += 1; let hook = onRejected; lock.unlock()
        hook?()
    }
}

/// 可推的钟。
final class AIF2Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var _now: Date
    init(_ start: Date) { _now = start }
    var now: Date { lock.lock(); defer { lock.unlock() }; return _now }
    func advance(_ seconds: TimeInterval) { lock.lock(); defer { lock.unlock() }; _now = _now.addingTimeInterval(seconds) }
}

// MARK: - 一套装好的

/// 一个 `RelayTransport` + 它的假件。地址是 `https://relay.example.test`（.test 顶级域保证不会真的解析到哪）。
struct AIF2Rig {
    static let base = URL(string: "https://relay.example.test")!

    let relay: AIF2FakeRelay
    let attest: AIF2FakeAttest
    let keys: AIF2MemoryKeyStore
    let clock: AIF2Clock
    let subscription: AIF2FakeSubscription
    let transport: RelayTransport

    init(supported: Bool = true, bypass: String? = nil, keys: AIF2MemoryKeyStore = AIF2MemoryKeyStore(),
         relay: AIF2FakeRelay = AIF2FakeRelay.install(), base: URL? = AIF2Rig.base,
         subscription: AIF2FakeSubscription = AIF2FakeSubscription(), allowed: @escaping @Sendable () -> Bool = { true }) {
        self.relay = relay
        self.attest = AIF2FakeAttest(supported: supported)
        self.keys = keys
        let clock = AIF2Clock(Date(timeIntervalSince1970: 1_795_000_000))
        self.clock = clock
        self.subscription = subscription
        self.transport = RelayTransport(config: RelayConfig(baseURL: base, devBypassToken: bypass), session: AIF2StubProtocol.session(),
                                        attest: AppAttestClient(service: attest, keys: keys), clock: { clock.now },
                                        subscription: subscription.access, allowed: allowed)
    }

    /// 一条抽取请求（单发、带输出结构）。
    static func extractRequest(_ text: String = "咖啡 4.5") -> AssistantCloudRequest {
        AssistantCloudRequest(route: .extract,
                              system: [["type": "text", "text": "规则", "cache_control": ["type": "ephemeral"]]],
                              messages: [["role": "user", "content": [["type": "text", "text": .string(text)]]]],
                              outputFormat: ["type": "json_schema", "schema": ["type": "object", "properties": ["kind": ["type": "string"]]]])
    }

    /// 一条带工具的请求。
    static func toolsRequest(_ messages: [AssistantJSON] = [["role": "user", "content": [["type": "text", "text": "{\"now\":\"2026-11-24T09:41\"}"],
                                                                                         ["type": "text", "text": "上周咖啡花了多少"]]]]) -> AssistantCloudRequest {
        AssistantCloudRequest(route: .tools, system: [["type": "text", "text": "规则"]],
                              tools: [["name": "find_receipts", "description": "找小票", "input_schema": ["type": "object"]]],
                              messages: messages)
    }
}
