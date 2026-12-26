//
//  DayCloseReviewAsk.swift
//  finance · v7 街区：第 7 次收摊之后请一次系统评分（所有者定，领班转述）
//
//  口径（逐条是定死的，改之前先问）：
//  · 「收过摊的天数」= `DayClose` 的行数（每收一天摊写一行；撤销 / 重开会删掉那一行；同一天重开再收不重复算）。
//  · 行数 ≥ 7（`closedDaysNeeded`）、而且以前从没请过（`askedAtKey` 里没有时刻），就在「日结单（04 覆盖层 `DayClosedOverlay`）被关掉」
//    之后约 1 秒、界面平静时，调一次系统评分（`AppStore.requestReview(in:)`）。一生只调这一次。
//  · 不带任何奖励；不先问「喜不喜欢」；不挂在任何按钮上。关于页的「给个好评」是另一回事：它直接打开商店的写评价页（`AboutInfo.reviewURL`）。
//
//  为什么挂在「日结单覆盖层消失」这一个点上：
//  收摊有五条路会写 `DayClose`（街区大钮 / 纸条 `StreetActions.closeDay`、账本格子 `LedgerHome`、22:00 通知上的「☾ 收摊 · 打日结单」钮
//  `AppRouter.closeDayFromNotification`、小组件 `AppRouter.closeTodayFromWidget`、掌柜聊天 `KeeperEngine`）。五条都会 `router.show(.dayClosed(dayKey:))`
//  （或壳设 `overlay = .dayClosed`）打出日结单，用户点「好」/「看看街区」/ 地图把它关掉（`router.hideOverlay()`）。
//  挂在这一刻，五条路的计数自然都算上，不用去改任何一条收摊路径。
//  覆盖层的淡出动画是 0.22 秒（`StreetShell.overlayLayer`），所以等 1 秒再请：动画早走完，用户眼前是平静的街。
//
//  ⛔ 「请过」的记号 `askedAtKey`（Date）**不要**加进 `StreetSettings.Key.all`：`resetAll()` 会清 `all` 里的键，清了就可能再请一次。
//     它和 `v7.lastPaydayAt` 之类同住 App Group 那一份 defaults（`StreetSettings.defaults`），但不在 `all` 里；单测钉着。
//  ⚠️ `requestReview` 是系统的「请求」：系统自己决定弹不弹（一年最多 3 次、用户可在设置里关掉），所以这里只记「请过」，不记「弹了」。
//  界面测试和实拍都带 `-v7Fixture mockup`：那时绝不请，免得系统评分框挡住测试。
//

import Foundation
import SwiftData
import StoreKit
import UIKit

enum DayCloseReviewAsk {

    /// 收满这么多天摊才请。
    static let closedDaysNeeded = 7

    /// 请过的时刻（Date，存在 `StreetSettings.defaults`）。⛔ 不在 `StreetSettings.Key.all` 里（见文件头）。
    static let askedAtKey = "v7.reviewAskedAt"

    // MARK: - 读写

    /// 账本里收过摊的天数 = `DayClose` 的行数。
    static func closedDays(context: ModelContext) -> Int {
        (try? context.fetchCount(FetchDescriptor<DayClose>())) ?? 0
    }

    /// 请过的时刻；没请过 = nil。
    static func askedAt(defaults: UserDefaults = StreetSettings.defaults) -> Date? {
        defaults.object(forKey: askedAtKey) as? Date
    }

    static func markAsked(at date: Date, defaults: UserDefaults = StreetSettings.defaults) {
        defaults.set(date, forKey: askedAtKey)
    }

    // MARK: - 判断

    /// 该不该请：不是夹具 / 实拍、以前没请过、收满 7 天。
    /// `isFixture` 默认取 `V7LaunchOptions.fixture != nil`（界面测试和实拍都带 `-v7Fixture mockup`）。
    static func shouldAsk(closedDays: Int, askedAt: Date?,
                          isFixture: Bool = V7LaunchOptions.fixture != nil) -> Bool {
        !isFixture && askedAt == nil && closedDays >= closedDaysNeeded
    }

    /// 界面平静：没有覆盖层、没有弹层（也没有排队等开的弹层）、不在新手引导里。
    @MainActor
    static func isCalm(router: AppRouter) -> Bool {
        router.overlay == nil && router.sheet == nil && router.pendingSheet == nil && router.onboarding == nil
    }

    // MARK: - 挂点

    /// 日结单覆盖层被关掉了（`DayClosedOverlay` 的 `onDisappear`）。该请就起一个任务：等 `delay`（约 1 秒），
    /// 醒来**再判一次**（期间别处可能已经请过、或撤销了收摊）和界面是否平静，都过了才请；请成了才记下时刻。
    /// 不平静、或没找到前台的窗口（`request` 返回 false）就什么都不记，下次日结单关掉时再试。
    /// - Returns: 起了任务就返回它（单测 `await task?.value`）；一开始就不该请 = nil。
    @MainActor @discardableResult
    static func slipDismissed(context: ModelContext, router: AppRouter,
                              defaults: UserDefaults = StreetSettings.defaults,
                              isFixture: Bool = V7LaunchOptions.fixture != nil,
                              delay: Duration = .seconds(1),
                              now: @escaping @MainActor () -> Date = { StreetClock.now() },
                              request: @escaping @MainActor () -> Bool = DayCloseReviewAsk.requestSystemReview) -> Task<Void, Never>? {
        guard shouldAsk(closedDays: closedDays(context: context), askedAt: askedAt(defaults: defaults),
                        isFixture: isFixture) else { return nil }
        return Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            guard shouldAsk(closedDays: closedDays(context: context), askedAt: askedAt(defaults: defaults),
                            isFixture: isFixture),
                  isCalm(router: router) else { return }
            if request() { markAsked(at: now(), defaults: defaults) }
        }
    }

    /// 请系统评分：在前台那一扇窗口上调 `AppStore.requestReview(in:)`（`SKStoreReviewController` 那套已弃用）。
    /// 找到前台窗口并调了 = true；找不到（App 不在前台）= false。
    @MainActor
    static func requestSystemReview() -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) else { return false }
        AppStore.requestReview(in: scene)
        return true
    }
}
