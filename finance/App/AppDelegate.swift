//
//  AppDelegate.swift
//  finance · v7 App 入口（P1-N）
//
//  只为一件事存在：通知中心的 delegate 必须在 `application(_:didFinishLaunchingWithOptions:)` 返回之前挂上 ——
//  点 22:00 那条通知上的「☾ 收摊」冷启动 App 时，系统要在那之前找到 delegate，不然那一下会丢（E7 NotificationDelegate 文件头）。
//

import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // 设成通知中心的 delegate + 注册 22:00 那条的两个钮（「☾ 收摊」/「一会儿」）。
        NotificationDelegate.shared.install()
        return true
    }
}
