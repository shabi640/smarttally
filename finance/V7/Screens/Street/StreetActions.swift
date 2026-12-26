//
//  StreetActions.swift
//  finance · v7 屏幕组 U1（街区）—— 收摊这一个动作（UI-SPEC §3.2；契约 §5.1 `DayCloseEngine.close`）
//
//  谁调它：01 / 03 今天块的大钮「收摊 · 打日结单」、纸条「收摊 11.23」、账本格子里的「收摊」（U4）、
//  22:00 通知的「☾ 收摊 · 打日结单」钮（带 `.foreground`，打开 App；E7 的 `NotificationActions.requestClose` 交给壳，
//  壳等启动那一趟跑完再走 `AppRouterEffects.closeDay` → `closeDayForNotification`，router 传 nil、日结单由壳摆）、
//  小组件的「收摊」钮（壳的 `AppRouterEffects.closeToday`）。接法写在 U1-NOTES ②。
//
//  一步：`DayCloseEngine.close(dayKey:)`（写日结单 + 封 + 回执 + 发事件）→ `router.show(.dayClosed(dayKey))`（04 覆盖层）
//  → 一下重震（`Haptics.seal()`；1.1 起没有声音了）。
//  已经收过的那天：不再收，只把那张日结单再给你看一眼（深链 `paylog://close` 点两次同理，与壳的口径一致）。
//

import Foundation
import SwiftData

@MainActor
enum StreetActions {

    enum CloseOutcome: Equatable {
        /// 刚收的。
        case closed(dayKey: String)
        /// 早就收过（只把日结单再给你看）。
        case alreadyClosed(dayKey: String)
        /// 收不了（还没到的日子 / 坏键 / 写库失败）。
        case failed(dayKey: String, reason: String)

        var dayKey: String {
            switch self {
            case .closed(let k), .alreadyClosed(let k), .failed(let k, _): return k
            }
        }

        /// 有没有日结单可看。
        var hasSlip: Bool {
            if case .failed = self { return false }
            return true
        }
    }

    /// 收摊一天。
    /// - Parameters:
    ///   - router: 有 = 收完（或早收过）打出日结单（04）；nil = 只收、不摆（壳自己摆：小组件 / 通知钮的 `closeTodayForDeepLink` / `closeDayForNotification`
    ///     拿返回值去设覆盖层）。
    ///   - feedback: 新收的那一下震一下（`Haptics.seal()`）；早收过的那一支不震；单测传 false。
    @discardableResult
    static func closeDay(dayKey: String, router: AppRouter? = nil, context: ModelContext,
                         feedback: Bool = true) -> CloseOutcome {
        if DayCloseEngine.dayClose(dayKey: dayKey, context: context) != nil {
            router?.show(.dayClosed(dayKey: dayKey))
            return .alreadyClosed(dayKey: dayKey)
        }
        do {
            try DayCloseEngine.close(dayKey: dayKey, context: context)
        } catch {
            print("⚠️ StreetActions.closeDay(\(dayKey)) 收摊失败：\(error)")
            return .failed(dayKey: dayKey, reason: String(describing: error))
        }
        router?.show(.dayClosed(dayKey: dayKey))
        if feedback {
            Haptics.seal()
        }
        return .closed(dayKey: dayKey)
    }

    /// 收今天（日历日；过了 0 点昨天那摊走 `closeDay(dayKey:)` 补收）。
    @discardableResult
    static func closeToday(router: AppRouter? = nil, context: ModelContext, feedback: Bool = true) -> CloseOutcome {
        closeDay(dayKey: DayCloseEngine.currentDayKey(), router: router, context: context, feedback: feedback)
    }

    /// 给壳的 `AppRouterEffects.closeToday`（小组件「收摊」钮，App Intent 交接）用的形状：收哪天见 `widgetCloseDayKey`，
    /// 返回该给哪天的日结单看（收不了 / 什么都不做 = nil）。
    /// 壳自己负责 `overlay = .dayClosed(dayKey)`，这里不碰 router；App 在前台，照样震一下。
    static func closeTodayForDeepLink(context: ModelContext, now: Date = StreetClock.now(), feedback: Bool = true) -> String? {
        guard let dayKey = widgetCloseDayKey(now: now, context: context) else { return nil }
        let outcome = closeDay(dayKey: dayKey, router: nil, context: context, feedback: feedback)
        return outcome.hasSlip ? outcome.dayKey : nil
    }

    /// 给壳的 `AppRouterEffects.closeDay`（22:00 通知上的「☾ 收摊 · 打日结单」钮）用的形状：收**那条通知所属的那一天**（`dayKey`，F1-3：
    /// 过了 0 点才按 = 通知那一天，补收；隔了几天才按也一样；不看钟、不看「昨天」的判据），返回该给哪天的日结单看。
    /// 早收过 = 照样返回那天（`closeDay` 的「已经收过」那一支：不写、不给封、不震）；收不了（还没到的日子 / 坏键 / 写库失败）= nil。
    /// 壳自己负责 `overlay = .dayClosed(dayKey)`，这里不碰 router；App 在前台，新收的那一下震一下。
    static func closeDayForNotification(dayKey: String, context: ModelContext, feedback: Bool = true) -> String? {
        let outcome = closeDay(dayKey: dayKey, router: nil, context: context, feedback: feedback)
        return outcome.hasSlip ? outcome.dayKey : nil
    }

    /// 小组件的收摊钮被按到时收哪一天（同 22:00 通知钮过 0 点的规矩，RULINGS F1-3；总控 11-11 追加）：
    /// 22:00–24:00 = 今天（照旧，收过了就只给看日结单）；不在 22:00–24:00（时间线还没翻页、钮还亮着的那一下）=
    /// 昨天还没收、而且有「昨天」（同街区「昨天忘了收摊」纸条的判据 `unclosedYesterday`）就补收昨天，
    /// 否则 nil —— 什么都不做，别把刚开始的今天收掉。
    static func widgetCloseDayKey(now: Date, context: ModelContext) -> String? {
        if DayCloseEngine.isCloseTime(now) { return DayCloseEngine.currentDayKey(at: now) }
        var env = PeriodEngine.Env.current
        env.now = now
        return DayCloseEngine.unclosedYesterday(env: env, context: context)?.dayKey
    }
}
