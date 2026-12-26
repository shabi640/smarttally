//
//  OpenShortcutsGuideIntent.swift
//  finance · 快捷指令 App 里的磁贴「Set Up Wallet Logging」（2026-11-18 所有者定的）
//
//  磁贴点了做什么：打开 App，停在 设置 › 快捷指令 › 刷卡记账 那一段的节头（`STRoute.shortcutsGuide(.wallet)`）。
//  为什么另做一个动作、而不是把记账动作 `LogWalletTransactionIntent` 本身放上磁贴：记账动作只该被「钱包」自动化触发
//  （手动跑一个 Amount 没接线的它只会得到一条报错，理由见 `FinanceAppShortcuts.swift` 文件头第 4 条），
//  所以它仍然不上磁贴；磁贴放的是这个只负责「打开设置步骤」的小动作 —— 用户主动点、点完就有事发生。
//
//  怎么从 intent 走到「开页」：和 `CloseTodayFromWidgetIntent`（`Screens/Widgets/Shared/CloseTodayIntent.swift`）同一个姿势 ——
//  intent 只在 App Group defaults 里落一个时间戳（**零账本内容**）、再举一下同进程的旗；App 那边的
//  `ShellHandoff.drainShortcutsGuide` 在回前台 / 启动 / 旗变 / 闸门放开时取走它，调 `AppRouter.openShortcutsGuide(.wallet)`。
//  弹层、覆盖层开着或在新手引导里时不取槽，槽留着等下一次触发（过期 10 分钟）。
//
//  ⚠️ 这个文件只进主 App（⛔ 不加进小组件那张 membershipExceptions）：它不在小组件里用。
//  ⚠️ 元数据（title / description / 磁贴短语）一律英文、不走 `L()`：系统在 App 启动前抽取，读不到 App 语言（理由见 `FinanceAppShortcuts.swift` 文件头）。
//

import AppIntents
import Foundation
import Observation

/// 「打开快捷指令引导」的交接槽：App Group defaults 里一个时间戳。
enum ShortcutsGuideHandoff {
    static let key = "shortcutsGuideHandoffAt"
    /// 过期：同 `WidgetCloseHandoff.ttl`（10 分钟）。点了磁贴之后 App 迟迟没起来（崩了 / 被杀），过了这么久就不再替他开。
    static let ttl: TimeInterval = 10 * 60

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: WidgetSnapshotStore.appGroupID) ?? .standard
    }

    /// intent 侧：落槽（后点的覆盖先点的）。
    static func request(at date: Date = Date(), defaults: UserDefaults = sharedDefaults) {
        defaults.set(date, forKey: key)
    }

    /// App 侧：取走（读到就删，过期的也删）。返回「有一次没过期的点击在等着」。
    static func take(now: Date = Date(), defaults: UserDefaults = sharedDefaults) -> Bool {
        guard let at = defaults.object(forKey: key) as? Date else { return false }
        defaults.removeObject(forKey: key)
        let age = now.timeIntervalSince(at)
        return age >= -60 && age < ttl   // 往回拨钟的一分钟容差；更早 / 更晚的都不认（同 `WidgetCloseHandoff.take`）
    }
}

/// 同进程的旗：intent 的 `perform()` 跑在已经活着的 App 里时，让壳立刻再取一次槽
/// （场景激活那次 drain 可能抢在 `perform()` 前面跑掉，同 `WidgetCloseSignal` 的理由）。
@Observable @MainActor
final class ShortcutsGuideSignal {
    static let shared = ShortcutsGuideSignal()
    var requestedAt: Date?
}

/// 快捷指令 App 磁贴「Set Up Wallet Logging」：打开 App 里刷卡记账的设置步骤。
struct OpenShortcutsGuideIntent: AppIntent {
    // 元数据英文（理由见文件头）。这个动作没有参数，title 只是显示标签。
    static let title: LocalizedStringResource = "Set Up Wallet Logging"
    static let description = IntentDescription(
        "Opens Smart Tally at the steps for logging card payments automatically with a Wallet automation.",
        searchKeywords: ["Smart Tally", "wallet", "card", "automation", "set up", "记账", "刷卡", "设置"])
    /// 要把 App 拉到前台、停在引导页上。
    static let openAppWhenRun: Bool = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        let now = Date()
        ShortcutsGuideHandoff.request(at: now)
        ShortcutsGuideSignal.shared.requestedAt = now
        return .result()
    }
}
