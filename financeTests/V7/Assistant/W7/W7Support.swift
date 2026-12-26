//
//  W7Support.swift
//  financeTests · v7 AI 接口批 · 第四轮 W7（会话流程：审查清单 B6、B7 客户端那一半、B8、B12）的夹具
//
//  · `W7Transport`：脚本化的假上游，比 `ScriptedAssistantTransport` 多两样 —— 「挂住」（一直不回，直到这一发被取消，或测试放行）
//    和「回之前先把手拨的钟往前拨几秒」（演这一发在路上花了多久）。记下每一发、被取消了几发。
//  · `W7TurnClock`：一句话总时限用的手拨钟（`KeeperTurnGuard.Clock`）：「现在」测试自己拨；「等这么久」记下要等几秒、测试 `fire()` 才到点。
//  · `W7World`：同 F5 的 `F5World`（稿图数据集的内存库 + 一只会话编排 + 自己的会话流 / 服务 / 路由 / 钮），传输换成 `W7Transport`、
//    掌柜的钟可以往前拨（演「5 分钟没接话」）。
//  ⛔ 不连网、不出现任何 key、不跑真模型（RULINGS A8）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 脚本化的假上游（见文件头）。
final class W7Transport: AssistantTransport, @unchecked Sendable {

    enum Step {
        /// 照 `ScriptedAssistantTransport` 的一步回。
        case step(ScriptedAssistantTransport.Step)
        /// 一直不回，直到这一发被取消（→ `CancellationError`）或测试 `release`。
        case hang
        /// 先把手拨的钟往前拨这么多秒（演这一发在路上花的时间），再照 `then` 回。
        case advance(TimeInterval, then: ScriptedAssistantTransport.Step)
    }

    private let lock = NSLock()
    private var steps: [Step]
    private var recorded: [AssistantCloudRequest] = []
    private var hanging: [UUID: CheckedContinuation<AssistantCloudResponse, Error>] = [:]
    private var cancelledEarly: Set<UUID> = []
    private var cancelCount = 0
    private let clock: W7TurnClock?

    init(_ steps: [Step] = [], clock: W7TurnClock? = nil) {
        self.steps = steps
        self.clock = clock
    }

    func enqueue(_ more: Step...) {
        lock.withLock { steps.append(contentsOf: more) }
    }

    /// 到目前为止收到的请求（含挂住的那一发）。
    var requests: [AssistantCloudRequest] { lock.withLock { recorded } }
    /// 有一发正挂着。
    var isHanging: Bool { lock.withLock { !hanging.isEmpty } }
    /// 挂着的那几发里，被取消（停掉）了几发。
    var cancellations: Int { lock.withLock { cancelCount } }

    /// 把挂着的那几发放行：一律回这个错。
    func release(_ error: AssistantTransportError) {
        let waiting = lock.withLock { () -> [CheckedContinuation<AssistantCloudResponse, Error>] in
            let all = Array(hanging.values)
            hanging = [:]
            return all
        }
        waiting.forEach { $0.resume(throwing: error) }
    }

    func send(_ request: AssistantCloudRequest) async throws -> AssistantCloudResponse {
        let step = lock.withLock { () -> Step? in
            recorded.append(request)
            return steps.isEmpty ? nil : steps.removeFirst()
        }
        switch step {
        case nil:
            throw AssistantTransportError.malformed          // 脚本用完了还在发：测试写漏了一步
        case .step(let s)?:
            return try Self.play(s)
        case .advance(let seconds, let s)?:
            clock?.advance(seconds)
            return try Self.play(s)
        case .hang?:
            let id = UUID()
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<AssistantCloudResponse, Error>) in
                    let cancelled = lock.withLock { () -> Bool in
                        if cancelledEarly.remove(id) != nil { return true }
                        hanging[id] = continuation
                        return false
                    }
                    if cancelled { continuation.resume(throwing: CancellationError()) }
                }
            } onCancel: {
                let continuation = lock.withLock { () -> CheckedContinuation<AssistantCloudResponse, Error>? in
                    cancelCount += 1
                    if let c = hanging.removeValue(forKey: id) { return c }
                    cancelledEarly.insert(id)
                    return nil
                }
                continuation?.resume(throwing: CancellationError())
            }
        }
    }

    private static func play(_ step: ScriptedAssistantTransport.Step) throws -> AssistantCloudResponse {
        switch step {
        case .reply(let response): return response
        case .fail(let error): throw error
        }
    }
}

/// 一句话总时限用的手拨钟（见文件头）。
final class W7TurnClock: @unchecked Sendable {
    private let lock = NSLock()
    private var nowValue: TimeInterval = 1_000
    private var sleepers: [UUID: CheckedContinuation<Void, Never>] = [:]
    private var cancelledEarly: Set<UUID> = []
    private var asked: [TimeInterval] = []

    var now: TimeInterval { lock.withLock { nowValue } }
    func advance(_ seconds: TimeInterval) { lock.withLock { nowValue += seconds } }
    /// 每一次「等这么久」要等的秒数，按先后。
    var requested: [TimeInterval] { lock.withLock { asked } }
    /// 有计时器在等。
    var isWaiting: Bool { lock.withLock { !sleepers.isEmpty } }

    /// 到点：叫醒所有在等的计时器。
    func fire() {
        let waiting = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            let all = Array(sleepers.values)
            sleepers = [:]
            return all
        }
        waiting.forEach { $0.resume() }
    }

    func sleep(_ seconds: TimeInterval) async {
        let id = UUID()
        lock.withLock { asked.append(seconds) }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let cancelled = lock.withLock { () -> Bool in
                    if cancelledEarly.remove(id) != nil { return true }
                    sleepers[id] = continuation
                    return false
                }
                if cancelled { continuation.resume() }
            }
        } onCancel: {
            let continuation = lock.withLock { () -> CheckedContinuation<Void, Never>? in
                if let c = sleepers.removeValue(forKey: id) { return c }
                cancelledEarly.insert(id)
                return nil
            }
            continuation?.resume()
        }
    }

    var clock: KeeperTurnGuard.Clock {
        KeeperTurnGuard.Clock(now: { [self] in self.now }, sleep: { [self] seconds in await self.sleep(seconds) })
    }
}

/// 掌柜的钟（可以往前拨）。
@MainActor
final class W7Now {
    var date = MockupFixture.now
    func advance(_ seconds: TimeInterval) { date = date.addingTimeInterval(seconds) }
}

/// 一份内存库 + 一只会话编排（同 `F5World`，传输换成 `W7Transport`）。
@MainActor
struct W7World {
    let container: ModelContainer
    let context: ModelContext
    let chat: KeeperChat
    let services: AssistantServices
    let transport: W7Transport
    let conversation: KeeperConversation
    let router: AppRouter
    let actions: KeeperChatActions
    let device: F5SpyModel
    let consent: F5Consent
    let lang: String
    /// 预览存储的钟。
    let clock: F5Clock
    /// 掌柜的钟（工具循环的「5 分钟没接话」也读它）。
    let now: W7Now
    /// 一句话总时限的手拨钟。
    let turnClock: W7TurnClock

    init(lang: String = "zh-Hans", consent: AssistantConsent = .granted, deviceReady: Bool = true,
         steps: [W7Transport.Step] = [], cloud: (any KeeperCloudModelPort)? = nil,
         registry: AssistantToolRegistry? = nil) throws {
        MockupFixture.apply(settings: ())
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: lang)
        self.lang = lang
        let clock = F5Clock()
        self.clock = clock
        let now = W7Now()
        self.now = now
        let turnClock = W7TurnClock()
        self.turnClock = turnClock
        chat = KeeperChat()
        services = AssistantServices(help: AssistantHelpIndex.bundled)
        services.previews.clock = { clock.now }
        services.previews.timer = { _, _ in }
        router = AppRouter(channel: .street)
        services.presenter.router = router
        services.presenter.chat = chat
        transport = W7Transport(steps, clock: turnClock)
        let spy = F5SpyModel()
        device = spy
        let consentBox = F5Consent(consent, deviceReady: deviceReady)
        self.consent = consentBox
        conversation = KeeperConversation(chat: chat, services: services, transport: transport, cloudModel: cloud, deviceModel: spy,
                                          actions: SpyKeeperActions(), registry: registry, clock: { now.date },
                                          lang: { lang }, onDeviceReady: { consentBox.deviceReady })
        conversation.consentReader = { consentBox.value }
        conversation.consentWriter = { value, _ in consentBox.value = value }
        conversation.entitledReader = { true }
        conversation.feedback = false
        conversation.turnGuard.clock = turnClock.clock
        actions = KeeperChatActions()
        conversation.install(on: actions, router: router, context: context)
    }

    @discardableResult
    func say(_ text: String) async -> KeeperChatTurn {
        await conversation.submit(text, router: router, context: context)
        await conversation.waitUntilIdle()
        return chat.turns.last!
    }

    @discardableResult
    func submitOnly(_ text: String) async -> KeeperChatTurn {
        await conversation.submit(text, router: router, context: context)
        return chat.turns.last!
    }

    /// 在后台说一句（这一发会挂住时用：`submit` 要等它落定或停在卡上才回来）。
    func start(_ text: String) -> Task<Void, Never> {
        let conversation = self.conversation, router = self.router, context = self.context
        return Task { @MainActor in await conversation.submit(text, router: router, context: context) }
    }

    func settle() async { await conversation.waitUntilIdle() }

    var digest: String { f5Digest(context) }
}

/// 等到条件成立（最多约 `seconds` 秒；每 2 毫秒看一次，让后台的发送 / 回复有机会跑完）。
@MainActor
func w7Wait(seconds: Double = 5, until condition: () -> Bool) async {
    let deadline = Date().addingTimeInterval(seconds)
    while !condition() && Date() < deadline {
        try? await Task.sleep(nanoseconds: 2_000_000)
    }
}

/// 点会话流里那一颗「让掌柜联网」：和 `KeeperNeedsCloudView` 的钮做同一件事。
/// （红的那一趟这里是 `actions.perform(.consent)` —— 改之前那颗钮发的就是它，不带是哪一颗。）
@MainActor
func w7TapTurnOn(_ block: KeeperNeedsCloudModel, _ actions: KeeperChatActions) {
    actions.tapTurnOnCloud(block)
}

/// 一条 user 消息里的 `tool_result` 块。
func w7ToolResults(_ message: AssistantJSON?) -> [AssistantJSON] {
    (message?["content"]?.arrayValue ?? []).filter { $0["type"]?.stringValue == "tool_result" }
}

/// 一条 user 消息里的 text 块。
func w7Texts(_ message: AssistantJSON?) -> [String] {
    (message?["content"]?.arrayValue ?? []).compactMap { $0["type"]?.stringValue == "text" ? $0["text"]?.stringValue : nil }
}

extension KeeperChatTurn {
    /// 这一轮里所有「让掌柜联网」。
    var needsCloudBlocks: [KeeperNeedsCloudModel] {
        blocks.compactMap { if case .needsCloud(let m) = $0 { return m } else { return nil } }
    }
    /// 这一轮最后那一排贴纸的字。
    var chipTitles: [String] {
        lastPicks?.items.map(\.title) ?? []
    }
    /// 这一轮最后那一排贴纸。
    var lastPicks: KeeperPicksModel? {
        for block in blocks.reversed() { if case .picks(let p) = block { return p } }
        return nil
    }
    /// 卡后面的那几句（`KeeperChatBlock.line`，W7b · 稿图 169 / 170）。
    var lineTexts: [String] {
        blocks.compactMap { if case .line(let m) = $0 { return m.say.text } else { return nil } }
    }
    /// 「再试一次」那一排。
    var retryPicks: KeeperPicksModel? {
        for block in blocks {
            if case .picks(let p) = block, p.items.contains(where: { if case .retry = $0.target { return true }; return false }) { return p }
        }
        return nil
    }
}

/// 点会话流里一排贴纸里的一颗：和 `KeeperPicksView` 的钮做同一件事（灰了的点不动，回 false）。
@MainActor
@discardableResult
func w7Tap(_ row: KeeperPicksModel, _ title: String, _ actions: KeeperChatActions) -> Bool {
    guard let chip = row.items.first(where: { $0.title == title }) else {
        Issue.record("这一排里没有「\(title)」这颗贴纸")
        return false
    }
    return row.tap(chip, actions: actions)
}
