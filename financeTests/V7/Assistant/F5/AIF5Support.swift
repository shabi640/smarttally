//
//  AIF5Support.swift
//  financeTests · v7 AI 接口批 · F5 会话编排的单测夹具
//
//  一份种好稿图数据集的内存库 + 一只会话编排（自己的会话流、自己的一套服务、自己的路由、自己的一份 `KeeperChatActions`）。
//  · 云端那一半：`ScriptedAssistantTransport`（脚本化假传输）—— ⛔ 不连网络、不出现任何 key、不跑真 Claude（RULINGS A8）。
//  · 端侧那一半：规则模型（`RulesOnlyKeeperModel`）套一层记账的壳（`F5SpyModel`），⛔ 不依赖真的 Apple 智能。
//  · 联网同意：读写这一份夹具里的一格，⛔ 不碰 App Group 里用户的答复。
//  · 时间：一律 `MockupFixture.now`（2026-11-24 周二 09:41），⛔ 不改全局时钟；预览存储的定时器换成什么都不做（推钟自己调 `expireDue`）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 记下端侧模型被问过几次（「云端连不上绝不退回端侧」「不同意时一个请求都不发」都靠它断言），答法照规则模型。
@MainActor
final class F5SpyModel: KeeperCloudModelPort {
    private let inner: KeeperModelPort
    private(set) var calls: [String] = []
    /// 指定第一跳的答案（nil = 照规则模型）。
    var route: AssistantRoute?
    /// 指定「问」那一跳的答案（nil = 照规则模型）。
    var query: LedgerQuery?
    /// 指定「改」那一跳的答案（nil = 照规则模型）。
    var edit: LedgerEditRequest?
    /// 下一次 `takeFailure()` 交出去的错（假装云端连不上）。
    var failure: AssistantTransportError?

    init(_ inner: KeeperModelPort = RulesOnlyKeeperModel(), route: AssistantRoute? = nil) {
        self.inner = inner
        self.route = route
    }

    func route(_ text: String, names: [String], runtime: AssistantRouterRules.RuntimeNames) async -> AssistantRoute {
        calls.append("route:\(text)")
        if let route { return route }
        return await inner.route(text, names: names, runtime: runtime)
    }

    func sentence(_ text: String, manager: TransactionManager, homeCurrency: String) async throws -> LedgerSentenceDraft {
        calls.append("sentence:\(text)")
        return try await inner.sentence(text, manager: manager, homeCurrency: homeCurrency)
    }

    func query(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerQuery {
        calls.append("query:\(text)")
        if let query { return query }
        return try await inner.query(text, manager: manager, today: today)
    }

    func edit(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerEditRequest {
        calls.append("edit:\(text)")
        if let edit { return edit }
        return try await inner.edit(text, manager: manager, today: today)
    }

    func capability(_ text: String, allKeys: [String], runtime: AssistantRouterRules.RuntimeNames) async -> String? {
        calls.append("capability:\(text)")
        return await inner.capability(text, allKeys: allKeys, runtime: runtime)
    }

    func takeFailure() -> AssistantTransportError? {
        defer { failure = nil }
        return failure
    }
}

/// 一个什么都不写的假读取接口（轮数用完那一条用它垫轮）。
@MainActor
struct F5FakeReadTool: AssistantTool {
    let name = AssistantToolName.getOverview
    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult { .ok(["ok": true]) }
}

/// 库里的全部东西拍成一串字（「按钮之前库没变」「按了算了库没变」「失败的落点一行都没写」都比它）。照 C1 的 `ledgerDigest`，多了日结单。
@MainActor
func f5Digest(_ context: ModelContext) -> String {
    let txs = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).map { String(describing: TransactionSnapshot($0)) }.sorted()
    let records = ((try? context.fetch(FetchDescriptor<ChangeRecord>())) ?? []).map {
        "\($0.id)|\($0.kind)|\($0.actor)|\(String(describing: $0.undoneAt))|\($0.titleZh)|\($0.detailZh ?? "-")|\($0.entityIDs)"
    }.sorted()
    let awards = ((try? context.fetch(FetchDescriptor<Award>())) ?? []).map { "\($0.id)|\($0.kind)|\(String(describing: $0.revokedAt))" }.sorted()
    let rules = ((try? context.fetch(FetchDescriptor<CategoryRule>())) ?? []).map { "\($0.merchantKeyword)|\($0.category)" }.sorted()
    let shops = ((try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []).map {
        "\($0.name)|\($0.isClosed)|\(String(describing: $0.monthlyLimit))"
    }.sorted()
    let power = ((try? context.fetch(FetchDescriptor<PowerPlan>())) ?? []).map { "\($0.periodKey)|\($0.amount)" }.sorted()
    let closes = ((try? context.fetch(FetchDescriptor<DayClose>())) ?? []).map { "\($0.dayKey)|\($0.receiptCount)" }.sorted()
    return [txs, records, awards, rules, shops, power, closes].map { $0.joined(separator: "\n") }.joined(separator: "\n====\n")
}

/// 一份完整的抽取结果（没给的格一律 ""；照 F3 的单测写法，键与输出结构逐一对应）。
func f5Extraction(verb: String = "log", topics: [String] = [], log: [String: String] = [:],
                  query: [String: String] = [:], edit: [String: String] = [:], capability: String = "") -> AssistantJSON {
    var object: [String: AssistantJSON] = ["verb": .string(verb), "topics": .array(topics.map { .string($0) }),
                                           "capability": .string(capability)]
    let given = ["log": log, "query": query, "edit": edit]
    for section in ClaudeExtractPrompt.sections {
        var fields: [String: AssistantJSON] = [:]
        for plan in section.plans { fields[plan.name] = .string(given[section.key]?[plan.name] ?? "") }
        object[section.key] = .object(fields)
    }
    return .object(object)
}

/// 抽取那一跳的一次回复：一个空的 thinking 块 + 一个 text 块装 JSON。
func f5ExtractReply(_ json: AssistantJSON) -> ScriptedAssistantTransport.Step {
    .reply(AssistantCloudResponse(content: [["type": "thinking", "thinking": "", "signature": "c2lnbmF0dXJl"],
                                            ["type": "text", "text": .string(json.rendered())]],
                                  stopReason: .endTurn, usage: AssistantUsage(inputTokens: 300, cacheReadTokens: 900, outputTokens: 120)))
}

/// 「星巴克 32」的抽取结果（F3 单测里同一份）。
func f5StarbucksLog() -> ScriptedAssistantTransport.Step {
    f5ExtractReply(f5Extraction(verb: "log", topics: ["coffee"], log: ["merchant": "星巴克", "category": "Coffee"],
                                query: ["merchant": "星巴克"], edit: ["merchant": "星巴克"]))
}

/// 第四轮 W14（RULINGS H4-104「只砍抽取快路」）：联网时「星巴克 32」不再走抽取 → 引擎出草稿，第一发就是工具循环 ——
/// 这是那一发的脚本化回话：模型调 `propose_receipt` 摆同样的一张草稿卡（星巴克 £32、咖啡铺）。卡停着等用户按，之后的那一句另给一步。
func f5StarbucksPropose(id: String = "w14-sb") -> ScriptedAssistantTransport.Step {
    ScriptedAssistantTransport.toolUse([(id: id, name: "propose_receipt", input: ["amount": 32, "merchant": "星巴克", "shop": "咖啡"])])
}

/// 「这个月咖啡多少」的抽取结果。
func f5CoffeeQuery() -> ScriptedAssistantTransport.Step {
    f5ExtractReply(f5Extraction(verb: "query", topics: ["spending"],
                                query: ["aggregate": "total", "period": "thisPeriod", "category": "Coffee"]))
}

/// 停止原因不是 end_turn 的一次回复（拒答 / 撞上限）。
func f5Stop(_ reason: AssistantCloudResponse.StopReason) -> ScriptedAssistantTransport.Step {
    .reply(AssistantCloudResponse(content: [], stopReason: reason, usage: AssistantUsage()))
}

/// 夹具里同意那一格（⛔ 不碰 `AssistantConsentStore`）。
@MainActor
final class F5Consent {
    var value: AssistantConsent
    var deviceReady: Bool
    init(_ value: AssistantConsent, deviceReady: Bool) {
        self.value = value
        self.deviceReady = deviceReady
    }
}

/// 一份内存库 + 一只会话编排。
@MainActor
struct F5World {
    let container: ModelContainer
    let context: ModelContext
    let chat: KeeperChat
    let services: AssistantServices
    let transport: ScriptedAssistantTransport
    let conversation: KeeperConversation
    let router: AppRouter
    let actions: KeeperChatActions
    let device: F5SpyModel
    let consent: F5Consent
    let lang: String
    /// 预览存储的钟（推它，再 `expireDue`）。
    let clock: F5Clock

    /// - Parameters:
    ///   - cloud: 云端那只模型（nil = 真的 `ClaudeKeeperModel`，接 `steps` 那个假传输）。
    ///   - device: 端侧那只模型（nil = 规则模型套记账的壳）。
    init(lang: String = "zh-Hans", consent: AssistantConsent = .granted, deviceReady: Bool = true,
         steps: [ScriptedAssistantTransport.Step] = [], cloud: (any KeeperCloudModelPort)? = nil, device: F5SpyModel? = nil,
         registry: AssistantToolRegistry? = nil, afterKeeperEntry: Bool = false) throws {
        MockupFixture.apply(settings: ())
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: lang)
        if afterKeeperEntry { try MockupFixture.seedAfterKeeperEntry(context: context, lang: lang) }
        self.lang = lang
        let clock = F5Clock()
        self.clock = clock
        chat = KeeperChat()
        services = AssistantServices(help: AssistantHelpIndex.bundled)
        services.previews.clock = { clock.now }
        services.previews.timer = { _, _ in }
        router = AppRouter(channel: .street)
        services.presenter.router = router
        services.presenter.chat = chat
        transport = ScriptedAssistantTransport(steps)
        let spy = device ?? F5SpyModel()
        self.device = spy
        let consentBox = F5Consent(consent, deviceReady: deviceReady)
        self.consent = consentBox
        conversation = KeeperConversation(chat: chat, services: services, transport: transport, cloudModel: cloud, deviceModel: spy,
                                          actions: SpyKeeperActions(), registry: registry, clock: { MockupFixture.now },
                                          lang: { lang }, onDeviceReady: { consentBox.deviceReady })
        conversation.consentReader = { consentBox.value }
        conversation.consentWriter = { value, _ in consentBox.value = value }
        conversation.feedback = false
        actions = KeeperChatActions()
        conversation.install(on: actions, router: router, context: context)
    }

    /// 在掌柜条上说一句，等它办完（停在卡上的那种也等到底：工具循环要等用户按，单测里先别按的话用 `submitOnly`）。
    @discardableResult
    func say(_ text: String) async -> KeeperChatTurn {
        await conversation.submit(text, router: router, context: context)
        await conversation.waitUntilIdle()
        return chat.turns.last!
    }

    /// 只等到「办完或停在卡上」（同掌柜条：`submit` 回来）。
    @discardableResult
    func submitOnly(_ text: String) async -> KeeperChatTurn {
        await conversation.submit(text, router: router, context: context)
        return chat.turns.last!
    }

    var digest: String { f5Digest(context) }

    func transaction(_ id: UUID) -> Transaction? { ReceiptRules.transaction(id, context: context) }

    /// 让「刚才那笔」指这一张（两只引擎都设）。
    func pointAt(_ id: UUID) {
        conversation.cloudEngine.lastReceiptID = id
        conversation.deviceEngine.lastReceiptID = id
    }

    /// 等后台办完（按了卡之后工具循环接着走）。
    func settle() async { await conversation.waitUntilIdle() }
}

/// 可推的钟（预览存储的 4 分钟 / 10 分钟）。只在主线程上用。
final class F5Clock: @unchecked Sendable {
    var now = MockupFixture.now
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

extension KeeperChatTurn {
    var draftCard: KeeperDraftCardModel? {
        for block in blocks { if case .draft(let m) = block { return m } }
        return nil
    }
    var confirmCard: KeeperConfirmCardModel? {
        for block in blocks { if case .confirm(let m) = block { return m } }
        return nil
    }
    var consentCard: KeeperConsentCardModel? {
        for block in blocks { if case .consent(let m) = block { return m } }
        return nil
    }
    var answerCard: KeeperAnswerCardModel? {
        for block in blocks { if case .answer(let m) = block { return m } }
        return nil
    }
    var needsCloudBlock: KeeperNeedsCloudModel? {
        for block in blocks { if case .needsCloud(let m) = block { return m } }
        return nil
    }
    /// 「再试一次」那颗贴纸在不在。
    var hasRetry: Bool {
        blocks.contains { block in
            if case .picks(let p) = block { return p.items.contains { if case .retry = $0.target { return true }; return false } }
            return false
        }
    }
    var blockNames: [String] { blocks.map(KeeperHeadless.blockName) }
}
