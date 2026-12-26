//
//  AppAttestClient.swift
//  finance · v7 AI 接口批 · App Attest 的客户端（单元 F2；线上格式见仓库 `relay/PROTOCOL.md` §3–§5；契约 §2.15）
//
//  只管设备这一侧：
//  · 生成 / 保存 / 丢弃 App Attest 的 key（钥匙串里**只存 key id 和「登记过没有」**，不存会话令牌）；
//  · `attestKey`（登记用，哈希的是挑战字符串的 UTF-8 字节）与 `generateAssertion`（换会话票、以及**每一个掌柜请求**的逐请求签名用，
//    哈希的是 client_data 的字节；两种 client_data 的写法在文件末尾，单测与转发服务那头逐字节对拍）；
//  · 把 `DCError` 归成三种：key 坏了（要新建）、苹果的服务连不上、别的。
//  跟转发服务说话（领挑战、登记、换令牌）在 `RelayTransport.swift` 的 `RelayAuthenticator`。
//
//  `DCAppAttestService` 的签名以本机 SDK（iPhoneSimulator27.2.sdk 的 `DCAppAttestService.h`）为准：
//  `isSupported`、`generateKey() async throws -> String`、`attestKey(_:clientDataHash:) async throws -> Data`、
//  `generateAssertion(_:clientDataHash:) async throws -> Data`。单测用实现 `AppAttestService` 的假服务。
//
//  App Attest 只在主 App 进程里能用（扩展里 `generateKey` 必败，SDK 头文件原话）；模拟器上 `isSupported == false`。
//  ⛔ 不记录任何东西（key id 也不打印）。
//

import Foundation
import CryptoKit
import DeviceCheck
import Security

// MARK: - 设备上的 App Attest（协议化，单测换假的）

/// `DCAppAttestService` 里用到的那几样。
protocol AppAttestService: Sendable {
    var isSupported: Bool { get }
    func generateKey() async throws -> String
    func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data
    func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data
}

/// 真的那个：转给 `DCAppAttestService.shared`。
struct SystemAppAttestService: AppAttestService {
    var isSupported: Bool { DCAppAttestService.shared.isSupported }

    func generateKey() async throws -> String {
        try await DCAppAttestService.shared.generateKey()
    }

    func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data {
        try await DCAppAttestService.shared.attestKey(keyId, clientDataHash: clientDataHash)
    }

    func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data {
        try await DCAppAttestService.shared.generateAssertion(keyId, clientDataHash: clientDataHash)
    }
}

// MARK: - key id 存哪

/// 钥匙串里的那一条：key id（`generateKey()` 给的 base64 字符串，原样）+ 转发服务那边登记过没有。
struct AppAttestStoredKey: Codable, Hashable, Sendable {
    var keyId: String
    var registered: Bool
}

protocol AppAttestKeyStore: Sendable {
    func load() -> AppAttestStoredKey?
    func save(_ key: AppAttestStoredKey)
    func clear()
}

/// 钥匙串：通用密码一条，只在本机、首次解锁之后可读（不进 iCloud 钥匙串、不进备份迁移到别的机器 ——
/// App Attest 的 key 在 Secure Enclave 里，换了机器 key id 也没用）。
struct KeychainAppAttestKeyStore: AppAttestKeyStore {
    static let service = "mingzhouli.paylog.relay.app-attest"
    static let account = "key"

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Self.service,
         kSecAttrAccount as String: Self.account]
    }

    func load() -> AppAttestStoredKey? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(AppAttestStoredKey.self, from: data)
    }

    func save(_ key: AppAttestStoredKey) {
        guard let data = try? JSONEncoder().encode(key) else { return }
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    func clear() {
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - 客户端

/// 设备这一侧出的错（`RelayAuthenticator` 再把它换成 `AssistantTransportError`）。
enum AppAttestFailure: Error, Hashable, Sendable {
    /// 这台设备 / 这个进程用不了 App Attest（`isSupported == false`，或系统说 `featureUnsupported`）。
    case unsupported
    /// 系统不认这把 key（重装之后、已经 attest 过又 attest、没 attest 过就 assert）：丢掉、新建一把。
    case invalidKey
    /// 苹果的 App Attest 服务连不上（`DCError.serverUnavailable`，多半是网）：稍后用同一把 key 再试。
    case serverUnavailable
    /// 别的系统错误。
    case failed
}

/// App Attest 的 key 与两种签名。一个 actor：同一时刻只有一个人在建 key / 改钥匙串。
actor AppAttestClient {

    private let service: AppAttestService
    private let keys: AppAttestKeyStore

    init(service: AppAttestService = SystemAppAttestService(), keys: AppAttestKeyStore = KeychainAppAttestKeyStore()) {
        self.service = service
        self.keys = keys
    }

    nonisolated var isSupported: Bool { service.isSupported }

    /// 现有的 key（钥匙串里有就用），没有就新建一把并存起来（`registered = false`）。
    func currentKey() async throws -> AppAttestStoredKey {
        if let stored = keys.load(), !stored.keyId.isEmpty { return stored }
        return try await newKey()
    }

    /// 丢掉旧的、新建一把（协议 §4 / §5：`attestation_invalid`、`device_unknown`、系统说 key 坏了）。
    func newKey() async throws -> AppAttestStoredKey {
        keys.clear()
        guard service.isSupported else { throw AppAttestFailure.unsupported }
        let id: String
        do {
            id = try await service.generateKey()
        } catch {
            throw Self.classify(error)
        }
        let key = AppAttestStoredKey(keyId: id, registered: false)
        keys.save(key)
        return key
    }

    /// 转发服务那边登记成功（201，或 409 = 早先已登记）之后记一笔：这次安装以后不再登记。
    func markRegistered(_ keyId: String) {
        keys.save(AppAttestStoredKey(keyId: keyId, registered: true))
    }

    /// 只丢 key（`device_revoked` 不用这个：停用了换 key 也只是绕闸）。
    func discardKey() {
        keys.clear()
    }

    /// 登记用：`attestKey(keyId, clientDataHash: SHA256(UTF-8(challenge)))`（协议 §4）。
    func attest(keyId: String, challenge: String) async throws -> Data {
        do {
            return try await service.attestKey(keyId, clientDataHash: Self.attestationClientDataHash(challenge: challenge))
        } catch {
            throw Self.classify(error)
        }
    }

    /// 换会话票 / 逐请求签名用：`generateAssertion(keyId, clientDataHash: SHA256(clientData))`（协议 §5 / §8.0）。
    /// 换票时签的和上传的必须是同一份 `clientData`；逐请求签名的 `clientData` 不上传，服务器照同一个写法自己拼。
    func assert(keyId: String, clientData: Data) async throws -> Data {
        do {
            return try await service.generateAssertion(keyId, clientDataHash: Data(SHA256.hash(data: clientData)))
        } catch {
            throw Self.classify(error)
        }
    }

    // MARK: 字节怎么算（单测对拍）

    /// 登记：哈希的是挑战字符串本身的 UTF-8 字节（不解码、不改写）。
    static func attestationClientDataHash(challenge: String) -> Data {
        Data(SHA256.hash(data: Data(challenge.utf8)))
    }

    /// 换会话票的 client_data：`{"challenge":"…","purpose":"session","transaction_sha256":"…"}`
    /// （键序固定，方便单测对拍；服务器对字节算哈希，键序随意）。`transaction_sha256` = 订阅凭据（交易 JWS 的 UTF-8 字节）的
    /// SHA-256 小写十六进制：设备钥匙的签名由此盖住「带的是哪一份凭据」，换一份上去签名就不算数（协议 §5）。
    static func sessionClientData(challenge: String, transactionJWS: String) -> Data {
        let object: [String: String] = ["challenge": challenge, "purpose": "session",
                                        "transaction_sha256": sha256Hex(Data(transactionJWS.utf8))]
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }

    /// 逐请求签名的版本串（协议 §8.0）。
    static let requestSignatureVersion = "ST-RELAY-REQ-1"

    /// 逐请求签名的 client_data（协议 §8.0）：六行，用 `\n` 连起来 ——
    /// 版本、方法（大写）、路径、请求体的 SHA-256、会话票（UTF-8）的 SHA-256、时间戳（毫秒，十进制）；两个摘要是小写十六进制。
    /// 这串字节不上传：服务器拿它眼前这次请求的方法 / 路径 / 请求体 / 票 / 时间戳头照同一个写法重拼，拼出来不一样签名就验不过。
    static func requestClientData(method: String, path: String, body: Data, token: String, timestampMs: String) -> Data {
        let lines = [requestSignatureVersion, method.uppercased(), path, sha256Hex(body), sha256Hex(Data(token.utf8)), timestampMs]
        return Data(lines.joined(separator: "\n").utf8)
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func classify(_ error: Error) -> AppAttestFailure {
        if let failure = error as? AppAttestFailure { return failure }
        let ns = error as NSError
        guard ns.domain == DCErrorDomain else { return .failed }
        switch DCError.Code(rawValue: ns.code) {
        case .invalidKey?: return .invalidKey
        case .serverUnavailable?: return .serverUnavailable
        case .featureUnsupported?: return .unsupported
        default: return .failed
        }
    }
}
