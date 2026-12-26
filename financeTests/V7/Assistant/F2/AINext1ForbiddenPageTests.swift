//
//  AINext1ForbiddenPageTests.swift
//  financeTests · v7 · 下一版五件小事之一（docs/v7/POST-1.0.md 1.9；RULINGS H5-150）：
//  转发服务前面那层代理（Cloudflare）自己回的 403 —— 回包是它自己的网页、没有我们服务器的 `error.code` —— 当「现在连不上」，不当「这台设备用不了」。
//
//  钉四件事（`RelayTransport` 经 F2 的 `URLProtocol` 桩 + 假转发服务；⛔ 不连网、不出现任何 key、不跑真模型）：
//   ① 握手四个请求（挑战 / 登记 / 第二个挑战 / 换票）里任一个回没有 code 的 403 ⇒ 抛 `.offline`、不留握手失败的记号，紧接着的下一句真的又去握手（不报冷却）；
//   ② 掌柜请求本身回没有 code 的 403 ⇒ `.offline`，不进「重握手一次」那一支（那一支只认 401 / `device_unknown`）；没有 code 的 401 照旧重握手；
//   ③ `KeeperConversationCopy.noRetryLine(for: .offline)` 是 nil（落照常的「现在连不上」+「再试一次」那一路）；
//   ④ 刷卡定店（`WalletShopPicker`）云端那一跳拿到这个 `.offline` ⇒ 改问手机模型，下一张小票也照样先去问云端。
//  带 code 的 403 一个都没变：另有一条对照（`device_revoked` 照旧 `unauthorized` + 冷却）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
struct AINext1ForbiddenPageTests {

    private static let challenge = "/v1/attest/challenge"
    private static let register = "/v1/attest/register"
    private static let session = "/v1/session"
    private static let keeper = "/v1/keeper/messages"

    /// 代理的拦截页：403、HTML、没有 `error.code`。
    private static func blockPage() -> AIF2Reply {
        AIF2Reply(status: 403, headers: ["Content-Type": "text/html; charset=UTF-8"],
                  body: Data("<html><head><title>Blocked</title></head><body>Sorry, you have been blocked.</body></html>".utf8))
    }

    // MARK: ① 握手四步

    /// 握手里任一步回「没有 code 的 403」：这一句报 `.offline`（掌柜的话一个字没发）；⛔ 不留记号 ⇒ 时钟一秒没动的下一句仍然真的去握手，握成了就把话发出去。
    /// 每一步的完整请求顺序都钉死：挑战是第 1 / 3 个请求，登记是第 2 个，换票是第 4 个；登记成功之后留下的钥匙不再登记、也不换新钥匙。
    @Test(arguments: ["firstChallenge", "register", "secondChallenge", "session"])
    func aBareForbiddenInTheHandshakeIsOfflineAndLeavesNoMark(_ step: String) async throws {
        let rig = AIF2Rig()
        let expected: [String]
        switch step {
        case "firstChallenge":
            rig.relay.challengeReplies = [Self.blockPage()]
            expected = [Self.challenge,
                        Self.challenge, Self.register, Self.challenge, Self.session, Self.keeper]
        case "register":
            rig.relay.registerReplies = [Self.blockPage()]
            expected = [Self.challenge, Self.register,
                        Self.challenge, Self.register, Self.challenge, Self.session, Self.keeper]
        case "secondChallenge":
            rig.relay.challengeReplies = [.json(200, ["challenge": "ch-a", "expires_in": 300]), Self.blockPage()]
            expected = [Self.challenge, Self.register, Self.challenge,
                        Self.challenge, Self.session, Self.keeper]
        case "session":
            rig.relay.sessionReplies = [Self.blockPage()]
            expected = [Self.challenge, Self.register, Self.challenge, Self.session,
                        Self.challenge, Self.session, Self.keeper]
        default:
            fatalError("unknown step \(step)")
        }

        await #expect(throws: AssistantTransportError.offline) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests(to: Self.keeper).isEmpty, "\(step)：握手没成，掌柜的话一个字没发")
        let afterFailure = rig.relay.requests.count

        // 紧接着的下一句（钟没动）：没有冷却记号 ⇒ 不报「几点之后再试」，真的又去握手，握成了把话发出去。
        let response = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(response.text == "好")
        #expect(rig.relay.requests.count > afterFailure, "\(step)：下一句没有再去握手")
        #expect(rig.relay.paths == expected, "\(step)")
        #expect(rig.attest.generatedKeys == 1, "\(step)：不因为这个换新钥匙")
        #expect(rig.keys.load()?.registered == true)
    }

    /// 对照：**带 code** 的 403 一个都没变 —— `device_revoked` 照旧 `unauthorized`、留下握手失败的记号、冷却期内不再发请求。
    @Test func aCodedForbiddenInTheHandshakeStillStartsTheCooldown() async {
        let rig = AIF2Rig()
        rig.relay.sessionReplies = [.error(403, "device_revoked")]
        await #expect(throws: AssistantTransportError.unauthorized) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        let requestsAfterFailure = rig.relay.requests.count
        let until = rig.clock.now.addingTimeInterval(RelayAuthenticator.handshakeCooldown)
        await #expect(throws: AssistantTransportError.handshakeCooldown(until: until)) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests.count == requestsAfterFailure, "冷却期里不再发请求")
    }

    // MARK: ② 掌柜请求本身

    /// 掌柜请求回「没有 code 的 403」：报 `.offline`；不重握手（`/v1/session` 还是只有握手那一次、挑战还是两次）、不换钥匙、票留着，下一句照用同一张票。
    @Test func aBareForbiddenOnTheKeeperRequestIsOfflineAndDoesNotReHandshake() async throws {
        let rig = AIF2Rig()
        _ = try await rig.transport.send(AIF2Rig.extractRequest())          // 先握好手
        let keepersBefore = rig.relay.requests(to: Self.keeper).count

        rig.relay.keeperReplies = [Self.blockPage()]
        await #expect(throws: AssistantTransportError.offline) { try await rig.transport.send(AIF2Rig.toolsRequest()) }
        #expect(rig.relay.requests(to: Self.keeper).count == keepersBefore + 1, "只发了这一次，没有重发")
        #expect(rig.relay.requests(to: Self.session).count == 1, "没有重握手")
        #expect(rig.relay.requests(to: Self.challenge).count == 2, "握手的两个挑战之外没有新的")
        #expect(rig.relay.requests(to: Self.register).count == 1)
        #expect(rig.attest.generatedKeys == 1)

        let response = try await rig.transport.send(AIF2Rig.toolsRequest())    // 紧接着的下一句：照常发，用的还是原来那张票
        #expect(response.text == "好")
        #expect(rig.relay.requests(to: Self.session).count == 1, "票没有被扔")
        #expect(rig.relay.requests.last?.headers["Authorization"] == "Bearer tok-1")
    }

    /// 对照：**没有 code 的 401** 照旧「票过期」处理 —— 重握手一次再发同一个请求（再被拒才报 `unauthorized`）。
    @Test func aBare401StillReHandshakesOnce() async throws {
        let rig = AIF2Rig()
        rig.relay.keeperReplies = [AIF2Reply(status: 401, headers: ["Content-Type": "text/html"], body: Data("<html>unauthorized</html>".utf8))]
        let response = try await rig.transport.send(AIF2Rig.extractRequest())
        #expect(response.text == "好")
        #expect(rig.relay.requests(to: Self.keeper).count == 2, "重发了一次")
        #expect(rig.relay.requests(to: Self.session).count == 2, "先重握手")

        let bad = AIF2Rig()
        bad.relay.keeperReplies = [AIF2Reply(status: 401, body: Data("x".utf8)), AIF2Reply(status: 401, body: Data("x".utf8))]
        await #expect(throws: AssistantTransportError.unauthorized) { try await bad.transport.send(AIF2Rig.extractRequest()) }
        #expect(bad.relay.requests(to: Self.keeper).count == 2)
    }

    // MARK: ③ 落点

    /// `.offline` 不在「重试也没用」那几种里 ⇒ `noRetryLine` 是 nil，会话落照常的「现在连不上」+「再试一次」；这一轮先办成了卡的也一样。
    @Test func offlineIsNotANoRetryLine() {
        let now = Date(timeIntervalSince1970: 1_795_000_000)
        for lang in ["zh-Hans", "en"] {
            #expect(KeeperConversationCopy.noRetryLine(for: .offline, now: now, lang) == nil, "\(lang)")
            #expect(KeeperConversationCopy.noRetryLine(for: .offline, done: ["咖啡"], now: now, lang) == nil, "\(lang)")
        }
        // 对照：真正「这台设备用不了」的那一档仍然有句子。
        #expect(KeeperConversationCopy.noRetryLine(for: .unauthorized, now: now, "zh-Hans") != nil)
    }

    // MARK: ④ 刷卡定店

    /// 云端那一跳（真 `RelayTransport`，握手的挑战被代理拦成没有 code 的 403）⇒ `.offline` ⇒ 改问手机模型、小票挪进它挑的店、不写规则；
    /// 紧接着的下一张小票（钟没动）云端那一跳照样真的去问（又去握手），不是被冷却挡在门外、也不是直接当「设备不行」。
    @Test @MainActor func theWalletShopPickerFallsToTheDeviceOnABareForbidden() async throws {
        let rig = AIF2Rig()
        rig.relay.challengeReplies = [Self.blockPage(), Self.blockPage()]
        let ctx = try makeContext()
        let device = PickCounter(answer: "Fun")
        let picker = WalletShopPicker(context: ctx,
                                      transport: rig.transport,
                                      cloudPermitted: { true },
                                      deviceReady: { true },
                                      devicePick: { _, _ in device.pick() },
                                      isDegraded: { false },
                                      cloudDeadline: 5,
                                      deviceDeadline: 5)

        let first = try saveReceipt(ctx, merchant: "HOBBY STUDIO 08", amount: "£47.31")
        let firstResult = await picker.assign(first)
        #expect(firstResult.outcome == .devicePicked)
        #expect(firstResult.movedTo == "Fun")
        #expect(firstResult.cloudFailure == "AssistantTransportError")
        #expect(first.transaction.category == "Fun")
        #expect(device.count == 1)
        #expect(rig.relay.paths == [Self.challenge], "云端那一跳停在被拦的那个挑战上，一句话都没发")
        #expect(try ctx.fetch(FetchDescriptor<CategoryRule>()).isEmpty, "手机挑中不写规则")

        let second = try saveReceipt(ctx, merchant: "ROCK GYM 21", amount: "£12.00")
        let secondResult = await picker.assign(second)
        #expect(secondResult.outcome == .devicePicked)
        #expect(secondResult.cloudFailure == "AssistantTransportError", "第二张：云端照样去问了，不是被冷却挡掉")
        #expect(rig.relay.paths == [Self.challenge, Self.challenge], "第二张又去领了一次挑战")
        #expect(device.count == 2)
    }

    // MARK: 世界

    /// 内存容器 + 当前 schema，播默认九家店（含「其他」）。
    @MainActor
    private func makeContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let ctx = ModelContext(container)
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: ctx)
        try ctx.save()
        return ctx
    }

    /// 刷卡记账那一步的固定调用形状（与 `WSWalletShopPickerTests` 同一个：规则恒 `.none`、isAutoRecord、非显式分类）。
    @MainActor
    private func saveReceipt(_ ctx: ModelContext, merchant: String, amount: String) throws -> TransactionManager.SaveOutcome {
        let draft = try LogWalletTransactionIntent.makeDraft(amount: amount, merchant: merchant, card: nil, date: nil,
                                                             currency: nil, homeCurrency: "GBP")
        return try TransactionSharedLogic.saveAndFinish(draft: draft, rule: .none, context: ctx,
                                                        isAutoRecord: true, categoryIsExplicit: false)
    }
}

/// 手机模型的假实现：每次被问就数一下、回固定的店名。
private final class PickCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    private let answer: String

    init(answer: String) { self.answer = answer }

    var count: Int { lock.lock(); defer { lock.unlock() }; return n }

    func pick() -> String? {
        lock.lock(); defer { lock.unlock() }
        n += 1
        return answer
    }
}
