//
//  CloseTodayIntent.swift
//  finance · v7 W（AI 接口批 fix10 · 规格 §10 第 2 条）
//
//  70「街 + 小票」底部的收摊钮：原来是 `Link(destination: paylog://close)`，App 一打开那条深链就直接收摊。
//  深链没有来源校验 —— 网页、别的 App、二维码都能打开它 ⇒ 一条 URL 就能往库里写日结单。
//  现在：深链 `paylog://close` 只回街区根页（`AppRouter.open`）；小组件的钮改成 `Button(intent: CloseTodayFromWidgetIntent())`，
//  一按仍然直接收摊，之后的表现与原来一致（App 起来、回街区根页、04 日结单覆盖层）。别的 App 没法替用户按小组件上的钮。
//
//  怎么从 intent 走到「收」：和 `OpenQuickAddIntent` → `DraftHandoffRouter.handOffQuickAdd` 同一个姿势 ——
//  intent 只在 App Group defaults 里落一个时间戳（**零账本内容**）、再举一下同进程的旗；App 那边的 `ShellHandoff.drainWidgetClose`
//  在回前台 / 启动 / 旗变时取走它，调 `AppRouter.closeTodayFromWidget()`（收 + 04）。
//  为什么不在 `perform()` 里直接收：这个文件也编进小组件扩展（`Button(intent:)` 要看见类型），扩展里没有库和引擎；
//  落盘的槽不管 intent 跑在哪个进程都取得到（`DraftHandoffRouter` 文件头记过「intent 的进程随时会死」的实证）。
//
//  ⚠️ 这个文件要同时在主 App 与 PayLogWidgetExtension 两个 target 里（pbxproj 小组件那张 membershipExceptions 加了一行）。
//

import AppIntents
import Foundation
import Observation

/// 小组件「收摊」钮的交接槽：App Group defaults 里一个时间戳。
enum WidgetCloseHandoff {
    static let key = "widgetCloseTodayHandoffAt"
    /// 过期：同 `DraftHandoffRouter.ttl`（10 分钟）。按下之后 App 迟迟没起来（崩了 / 被杀），过了这么久就不再替他收。
    static let ttl: TimeInterval = 10 * 60

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: WidgetSnapshotStore.appGroupID) ?? .standard
    }

    /// intent 侧：落槽（后按的覆盖先按的）。
    static func request(at date: Date = Date(), defaults: UserDefaults = sharedDefaults) {
        defaults.set(date, forKey: key)
    }

    /// App 侧：取走（读到就删，过期的也删）。返回「有一次没过期的按下在等着」。
    static func take(now: Date = Date(), defaults: UserDefaults = sharedDefaults) -> Bool {
        guard let at = defaults.object(forKey: key) as? Date else { return false }
        defaults.removeObject(forKey: key)
        let age = now.timeIntervalSince(at)
        return age >= -60 && age < ttl   // 往回拨钟的一分钟容差；更早 / 更晚的都不认
    }
}

/// 同进程的旗：intent 的 `perform()` 跑在已经活着的 App 里时，让壳立刻再取一次槽
/// （场景激活那次 drain 可能抢在 `perform()` 前面跑掉，同 `DraftHandoffRouter.pendingQuickAddAt` 的理由）。
@Observable @MainActor
final class WidgetCloseSignal {
    static let shared = WidgetCloseSignal()
    var requestedAt: Date?
}

/// 小组件「收摊」钮。只给小组件用（快捷指令 / Siri 里不出现）。
struct CloseTodayFromWidgetIntent: AppIntent {
    // 元数据英文（同 `OpenQuickAddIntent` 文件头的约定：系统在 App 启动前抽取，读不到 App 语言）。
    static let title: LocalizedStringResource = "Close Up Today"
    static let description = IntentDescription("Closes today's stall in Smart Tally and prints the day slip.")
    /// 收完要摆 04 日结单 ⇒ 必须把 App 拉到前台。
    static let supportedModes: IntentModes = .foreground(.immediate)
    /// 只在主 App 里执行（iOS 27 起有这一格；扩展里没有库）。
    static let allowedExecutionTargets: IntentExecutionTargets = .main
    static let isDiscoverable: Bool = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        let now = Date()
        WidgetCloseHandoff.request(at: now)
        WidgetCloseSignal.shared.requestedAt = now
        return .result()
    }
}
