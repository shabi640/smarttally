//
//  StreetEvents.swift
//  finance · v7 基础件（P0-C1，契约 §1.5）
//
//  引擎之间的事件总线：一个引擎改了库就 `post`，别的引擎在自己的 `static func install()` 里
//  `StreetEvents.on { … }` 跟着更新（告示进度、街上的东西、小组件快照…）。引擎之间⛔ 不互相直接调。
//
//  · **同步、按登记顺序**投递；处理器要便宜（重活自己丢到 StreetMaintenance）。
//  · 处理器是 `@MainActor` 的，事件里带着模型对象 ⇒ **只在主线程投递**：
//    主线程上调 `post` = 当场挨个调；后台线程调 `post` = **不投递**（后台 ModelActor 的对象不能递给主线程，
//    DEBUG 打一行日志）。后台维护任务要通知别人，回到主线程用 mainContext 再 post。
//    ⚠️ 测试里要收到事件，测试函数标 `@MainActor`。
//  · `post` 本身不是 `@MainActor`（引擎的静态方法多数没标 actor，标了会逼所有调用点都标）。
//

import Foundation
import SwiftData

enum StreetEvent {
    case receiptWritten(Transaction), receiptPatched(Transaction), receiptDeleted(id: UUID)
    case dayClosed(DayClose), dayReopened(dayKey: String), statementGenerated(MonthStatement)
    case powerChanged, limitChanged(shopName: String), shopsChanged, billsChanged
    case awardsChanged, historyChanged, settingsChanged(key: String)
}

enum StreetEvents {

    typealias Handler = @MainActor (StreetEvent, ModelContext) -> Void

    private static let lock = NSLock()
    private static var handlers: [Handler] = []
    private static var installed: Set<String> = []

    /// 投递一个事件（见文件头：只在主线程投递）。
    static func post(_ e: StreetEvent, context: ModelContext) {
        lock.lock()
        let snapshot = handlers
        lock.unlock()
        guard !snapshot.isEmpty else { return }
        guard Thread.isMainThread else {
            #if DEBUG
            print("StreetEvents.post called off the main thread; event dropped: \(e)")
            #endif
            return
        }
        MainActor.assumeIsolated {
            for handler in snapshot { handler(e, context) }
        }
    }

    /// 登记一个处理器（按登记顺序被调）。
    static func on(_ handler: @escaping @MainActor (StreetEvent, ModelContext) -> Void) {
        lock.lock()
        handlers.append(handler)
        lock.unlock()
    }

    /// 清空全部处理器（测试用）。
    static func reset() {
        lock.lock()
        handlers.removeAll()
        installed.removeAll()
        lock.unlock()
    }

    /// 各引擎的 `install()` 用它登记处理器：同名只装一次；`reset()` 之后能再装
    /// （测试宿主里 reset 掉真处理器后，排在后面的套件还要用——E3 发现，总控 2026-11-09 补）。
    static func installOnce(_ name: String, _ body: () -> Void) {
        lock.lock()
        let fresh = installed.insert(name).inserted
        lock.unlock()
        if fresh { body() }
    }

    /// 现在登记了几个（测试与排查用）。
    static var handlerCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return handlers.count
    }
}
