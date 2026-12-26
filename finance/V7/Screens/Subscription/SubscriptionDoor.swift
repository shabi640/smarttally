//
//  SubscriptionDoor.swift
//  finance · v7 第三轮 · 单元 S2b（设置里的订阅一族）—— 路由的那一档与去处
//
//  `STRoute.subscription(SubscriptionDoor)`（⚠️ 这一档是 S2b 加进 `Routes.swift` / `RouteDestinations.swift` 的，纯新增；
//  会话流的去处条只认 `KeeperLinkTarget.route(STRoute, …)`，没有这一档 112 的去处条点不到订阅页 —— 见 S2B-NOTES「需要总控合并」）：
//  · `.manage`  设置 › 订阅（稿图 103 / 104 / 106 / 107 / 125 与到期那几档）；
//  · `.cancel`  同一页，进去就开苹果的管理订阅弹层（稿图 105 = 104 压暗 + 苹果的弹层；112「怎么取消订阅」的去处条）；
//  · `.notice`  快到日子的那条通知长什么样（稿图 109；从 103 小票上「提醒你一次」那一行进来）；
//  · `.boardSettings` / `.boardOnline`  稿图 144 / 145 两块对照板（第三轮 S4；只有稿图屏推得到，App 里没有入口）。
//
//  订阅页（稿图 99 / 111）是 S2a 的页：这一族要去订阅页的地方统一走 `SubscriptionNav.openPaywall` → `PaywallRouting.open(.link, router:)`
//  （S4 合线时接上；S2b 原来留的口子 `paywallOpener` 与「没接时退到 requestPaywall(.settingsToggle)」那一支一起删了）。
//

import SwiftUI

/// `STRoute.subscription` 带的那一格。rawValue 只进日志（`STRoute.debugName`）。
enum SubscriptionDoor: String, Hashable, Sendable {
    case manage
    case cancel
    case notice
    case boardSettings
    case boardOnline
}

/// 订阅这一族的去处（设置第一行、街上的纸条、到期纸条、通知的钮、会话流的去处条都从这里走）。
@MainActor
enum SubscriptionNav {

    /// 去 设置 › 订阅。不管现在在哪个频道：设置的正门在掌柜频道（同深链 `paylog://settings`），栈 = 设置 → 订阅，返回钮回设置。
    /// 已经在设置里（从第一行点进来）就只 push 一页。
    static func openManage(_ router: AppRouter, door: SubscriptionDoor = .manage) {
        router.dismissSheet()
        if router.channel == .keeper, router.path.last == .settings {
            router.push(.subscription(door))
            return
        }
        router.go(.keeper)
        router.path = [.settings, .subscription(door)]
    }

    /// 去订阅页（111）：推到当前频道的栈上，来路记成「页面上点进来的」（出口写「先不订」、退回来的那一页）。
    /// 用的地方：设置 › 订阅（到期 / 退款）的「续上」、到期纸条的「续上」。
    static func openPaywall(_ router: AppRouter) {
        PaywallRouting.open(.link, router: router)
    }

    /// 通知上「管理订阅」那颗钮、点通知本体的去处（通知的调度与响应归 S1 的 `NotificationEngine`；它调这里）。
    /// 「知道了」那颗钮什么都不做（系统自己收起通知）。
    static func openFromNotification(_ router: AppRouter) {
        openManage(router)
    }
}

/// `STRoute.subscription(door)` → 视图。
struct SubscriptionDoorPage: View {
    let door: SubscriptionDoor

    var body: some View {
        switch door {
        case .manage: SubscriptionManagePage(opensAppleSheet: false)
        case .cancel: SubscriptionManagePage(opensAppleSheet: true)
        case .notice: SubscriptionNoticePage()
        case .boardSettings: SubscriptionSettingsBoard()
        case .boardOnline: SubscriptionOnlineBoard()
        }
    }
}
