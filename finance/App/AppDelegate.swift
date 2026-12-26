//
//  AppDelegate.swift
//  finance · v7 App 入口（P1-N）
//
//  只为一件事存在：通知中心的 delegate 必须在 `application(_:didFinishLaunchingWithOptions:)` 返回之前挂上 ——
//  点 22:00 那条通知上的「☾ 收摊」冷启动 App 时，系统要在那之前找到 delegate，不然那一下会丢（E7 NotificationDelegate 文件头）。
//  （调试构建里另挂着 iPhone Duo 探针的入口 `DuoProbe.installIfRequested()`，只认 `-v7DuoProbe*` 启动参数；发版构建里没有这一行。）
//

import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // 设成通知中心的 delegate + 注册 22:00 那条的两个钮（「☾ 收摊」/「一会儿」）。
        NotificationDelegate.shared.install()
        #if DEBUG
        DuoProbe.installIfRequested()   // iPhone Duo 探针与分屏试验（只认 -v7DuoProbe* 启动参数；不给就什么都不做）—— docs/v7/duo/D0-NOTES.md ⑥
        DuoPortalProbe.installIfRequested()   // 弹层「转交给壳」探针（只认 -v7DuoPortal 启动参数；不给就什么都不做）—— docs/v7/duo/D3a-NOTES.md
        #endif
        return true
    }
}
