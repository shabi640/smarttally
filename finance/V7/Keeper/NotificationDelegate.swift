//
//  NotificationDelegate.swift
//  finance · v7 通知（P1-E7）
//
//  `UNUserNotificationCenterDelegate`：前台也弹横幅；点通知 / 点钮交给 `NotificationEngine.handle`。
//  挂法（P1-N 的 `financeApp` / AppDelegate 里，启动时调一次）：`NotificationDelegate.shared.install()`
//  —— 它会把自己设成通知中心的 delegate，并注册 22:00 那条的两个钮。
//  ⚠️ 必须在 `application(_:didFinishLaunchingWithOptions:)` 返回之前挂上：点通知冷启动 App 时，系统要在那之前找到 delegate，
//     不然「☾ 收摊」那一下会丢（Apple 文档对 delegate 时机的要求）。
//

import Foundation
import SwiftData
import UserNotifications

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {

    static let shared = NotificationDelegate()

    /// 设成 delegate + 注册类别。
    func install() {
        UNUserNotificationCenter.current().delegate = self
        NotificationEngine.registerCategories()
    }

    /// App 在前台时 22:00 那条照样弹（横幅 + 列表 + 声音）。
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// 点了通知或钮。
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        await NotificationDelegate.route(response)
    }

    @MainActor
    private static func route(_ response: UNNotificationResponse) async {
        guard !SharedModelContainer.shared.isDegraded else { return }
        await NotificationEngine.handle(response: response, context: SharedModelContainer.shared.container.mainContext)
    }
}
