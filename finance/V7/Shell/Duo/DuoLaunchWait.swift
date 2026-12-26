//
//  DuoLaunchWait.swift
//  finance · V7 / Shell / Duo（iPhone Duo 适配 D4 · 实拍启动参数 `-v7DuoWaitPosture 1`，契约 §2.2「实拍」）
//
//  Duo 的实拍加 `-v7DuoWaitPosture 1`：`financeApp.startUp` 在跑 `-v7Screen` 的 prepare 之前先等「样子定了、壳也把排法交给了路由」（最多 1 秒）。
//  原来想的「等族定了」不够：族比样子早 53–232 ms 定（契约 §2.2），那时路由多半还是一格，夹具里只有两格才生效的动作
//  （179 让掌柜条拿焦点，`requestKeeperFocus` 一格时什么都不做）会落空。
//  也不能只等 `posture != nil`：壳的 `setArrangement` 在 posture 变了之后的那一拍才调，所以条件是两样都满足：
//  `layout.posture != nil` 且 `router.arrangement == layout.arrangement`。
//  手机的实拍不给这个参数，时序一点不变（契约 §7）。
//

import Foundation

enum DuoLaunchWait {
    /// 启动参数名（`-v7DuoWaitPosture 1`）。
    static let launchArgument = "v7DuoWaitPosture"

    /// 启动参数进 `UserDefaults` 的参数域（同 `-v7OpenURL` 的读法）。
    static var requested: Bool { UserDefaults.standard.bool(forKey: launchArgument) }

    /// 等样子定了、壳也把排法交给了路由；最多等 `timeout`。满足立刻回 true，到时还不满足回 false（被取消也回 false）。
    @MainActor
    static func untilSettled(layout: STLayoutModel, router: AppRouter,
                             timeout: Duration = .seconds(1), poll: Duration = .milliseconds(20)) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while true {
            if layout.posture != nil && router.arrangement == layout.arrangement { return true }
            if clock.now >= deadline || Task.isCancelled { return false }
            try? await Task.sleep(for: poll)
        }
    }
}
