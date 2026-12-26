//
//  KeeperTurnGuard.swift
//  finance · v7 AI 接口批 · 一句话的总时限与「从外面叫停」（第四轮 W7；审查清单 B7 的客户端那一半）
//
//  会话编排把云端传输包一层（`KeeperConversation.init`）：抽取那一跳（`ClaudeKeeperModel`）和工具循环（`AssistantToolLoop`）的
//  每一发都经过这里。`KeeperConversation.handle` 进门 `begin()`、出门 `end()`，中间这一段就是「一句话」。
//
//  · 总时限（`deadline`，一处常量）：一句话里**等转发服务回话**的时间累加，到点还没办完 ⇒ 在路上的那一发就地停掉、抛 `offline`，
//    会话编排照现成的落点落：「现在连不上，这句我答不了…」+「再试一次」（这一轮已经有卡办成的照 R1-12 那句先说办成了什么）。
//    卡摆着等用户按的那段不算（那时没有请求在路上，计时停着）；⛔ 卡一张都不碰（用户可能正在看，到点也照样能按）。
//    计时用单调钟（`ProcessInfo.systemUptime`），不用 `StreetClock`（夹具会把它钉死）；单测换成手拨的 `Clock`。
//  · 叫停（`halt`）：在路上的那一发就地停掉、抛 `cancelled`；这一句之后的请求一律不发（抛同一个错）。落点归会话编排
//    （`KeeperConversation.stopCurrentTurn`；取消钮这一轮不做，口子先留着）。
//  · 停掉的那一发：底下的任务跟着取消（`URLSession` 收到取消就断开）；万一底下的传输不理取消，它晚到的回复直接丢掉 ——
//    这一发不进历史（`AssistantSegment` 只收有回应的消息），「再试一次」照常续上 / 重发。
//  · 不在一句话里（`begin` 之前 / `end` 之后）：原样转发，不计时。
//

import Foundation

final class KeeperTurnGuard: AssistantTransport, @unchecked Sendable {

    /// 一句话里等转发服务回话的时间累计到这么多秒就停（审查清单 B7；总控定的「先按 60 秒」，没有量过 —— 对方实测正常一次调用
    /// 0.7–6 秒、带压缩 11 秒，见 `docs/v7/ai/win/win-V7-AI-REVIEW-20261113-r2.zh-CN.md` B7）。只这一处写这个数。
    static let deadline: TimeInterval = 60

    /// 这一句是怎么停的。
    enum Stop: Equatable, Sendable {
        /// 到了总时限。
        case deadline
        /// 从外面叫停（`halt`）。
        case halted
    }

    /// 计时用的钟：单调的「现在」（秒）与「等这么久」（任务被取消就提前回来）。单测换成手拨的。
    struct Clock: Sendable {
        var now: @Sendable () -> TimeInterval
        var sleep: @Sendable (TimeInterval) async -> Void

        static let live = Clock(now: { ProcessInfo.processInfo.systemUptime },
                                sleep: { seconds in try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000)) })
    }

    /// 底下真的那一个（`RelayTransport` / 单测的脚本化假传输）。
    let base: any AssistantTransport

    private let lock = NSLock()
    private var currentClock: Clock
    private var currentLimit: TimeInterval
    /// 有一句在办（`begin` 到 `end` 之间）。
    private var active = false
    /// 这一句里等回话已经花掉的秒数。
    private var spent: TimeInterval = 0
    private var stop: Stop?
    /// 在路上的那一发（叫停时就地了结它）。
    private var inFlight: KeeperSendRace?

    init(base: any AssistantTransport, clock: Clock = .live, limit: TimeInterval = KeeperTurnGuard.deadline) {
        self.base = base
        self.currentClock = clock
        self.currentLimit = limit
    }

    /// 计时用的钟（单测换）。
    var clock: Clock {
        get { lock.withLock { currentClock } }
        set { lock.withLock { currentClock = newValue } }
    }

    /// 一句话的总时限（秒）。默认 `deadline`；单测可以改小。
    var limit: TimeInterval {
        get { lock.withLock { currentLimit } }
        set { lock.withLock { currentLimit = newValue } }
    }

    /// 一句话开始（`KeeperConversation.handle` 进门）：计时清零，停的记号清掉。
    func begin() {
        lock.withLock {
            active = true
            spent = 0
            stop = nil
            inFlight = nil
        }
    }

    /// 一句话落定（`handle` 出门）。
    func end() {
        lock.withLock {
            active = false
            stop = nil
            inFlight = nil
        }
    }

    /// 这一句停没停、怎么停的（会话编排落点时读）。nil = 没停。
    var stopReason: Stop? { lock.withLock { stop } }

    /// 这一句里等回话已经花掉的秒数（单测看）。
    var elapsed: TimeInterval { lock.withLock { spent } }

    /// 叫停这一句：在路上的那一发就地停掉（抛 `cancelled`），这一句之后不再发。没有一句在办 ⇒ false，什么都不做。
    /// 已经因为到点停了的，记号不改（先停的那个算数）。
    @discardableResult
    func halt() -> Bool {
        let (wasActive, race): (Bool, KeeperSendRace?) = lock.withLock {
            guard active else { return (false, nil) }
            if stop == nil { stop = .halted }
            return (true, inFlight)
        }
        race?.finish(.failure(Self.error(for: .halted)))
        return wasActive
    }

    func send(_ request: AssistantCloudRequest) async throws -> AssistantCloudResponse {
        let plan: Plan = lock.withLock {
            guard active else { return .passThrough }
            if let stop { return .refuse(Self.error(for: stop)) }
            let remaining = currentLimit - spent
            guard remaining > 0 else {
                stop = .deadline
                return .refuse(Self.error(for: .deadline))
            }
            return .race(remaining: remaining, startedAt: currentClock.now(), clock: currentClock)
        }
        switch plan {
        case .passThrough:
            return try await base.send(request)
        case .refuse(let error):
            throw error
        case .race(let remaining, let startedAt, let clock):
            defer {
                lock.withLock {
                    if active { spent += max(0, clock.now() - startedAt) }
                    inFlight = nil
                }
            }
            return try await race(request, remaining: remaining, clock: clock)
        }
    }

    // MARK: - 小件

    private enum Plan {
        case passThrough
        case refuse(AssistantTransportError)
        case race(remaining: TimeInterval, startedAt: TimeInterval, clock: Clock)
    }

    /// 停了之后抛什么：到点 = 连不上（照现成的「连不上…再试一次」落）；叫停 = 取消（落点由会话编排认 `stopReason`）。
    private static func error(for stop: Stop) -> AssistantTransportError {
        stop == .halted ? .cancelled : .offline
    }

    /// 这一发和它的计时器赛跑：先到的算数（只算一次），输的那一方被取消。
    private func race(_ request: AssistantCloudRequest, remaining: TimeInterval, clock: Clock) async throws -> AssistantCloudResponse {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<AssistantCloudResponse, Error>) in
            let race = KeeperSendRace(continuation)
            let base = self.base
            race.add(Task {
                do {
                    race.finish(.success(try await base.send(request)))
                } catch {
                    race.finish(.failure(error))
                }
            })
            race.add(Task { [weak self] in
                await clock.sleep(remaining)
                guard !Task.isCancelled else { return }
                self?.expire()
                race.finish(.failure(Self.error(for: .deadline)))
            })
            let halted: Bool = lock.withLock {
                inFlight = race
                return stop == .halted
            }
            if halted { race.finish(.failure(Self.error(for: .halted))) }   // 正好在这一发出门的那一刻叫停
        }
    }

    /// 计时器到点：记下「到点停的」（已经叫停的不改）。
    private func expire() {
        lock.withLock {
            if active, stop == nil { stop = .deadline }
        }
    }
}

/// 一发请求的赛跑：谁先了结谁算数，只了结一次；了结时把还没跑完的那几个任务取消掉。
private final class KeeperSendRace: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<AssistantCloudResponse, Error>?
    private var tasks: [Task<Void, Never>] = []

    init(_ continuation: CheckedContinuation<AssistantCloudResponse, Error>) {
        self.continuation = continuation
    }

    /// 记下一个参赛的任务；已经了结了就当场取消它。
    func add(_ task: Task<Void, Never>) {
        lock.lock()
        guard continuation != nil else {
            lock.unlock()
            task.cancel()
            return
        }
        tasks.append(task)
        lock.unlock()
    }

    func finish(_ result: Result<AssistantCloudResponse, Error>) {
        lock.lock()
        guard let continuation else {
            lock.unlock()
            return
        }
        self.continuation = nil
        let running = tasks
        tasks = []
        lock.unlock()
        running.forEach { $0.cancel() }
        continuation.resume(with: result)
    }
}
