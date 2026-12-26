//
//  MockupScreensU3.swift
//  finance · v7 屏幕组 U3 · `-v7Screen` 的两屏：09-board · 22-items（U-COMMON「MockupScreens<组>」）
//
//  总控把 `MockupScreensU3.screens` 那一行在 `MockupScreenRegistry.all()` 里解开即可。
//  prepare 执行时壳在街区根页、库里是稿图数据（FIXTURE.md）、引擎已装（夹具模式不跑维护，告示进度保持稿图的数）。
//

import Foundation
import SwiftData

enum MockupScreensU3 {

    static let ids = ["09-board", "22-items"]

    /// 这一屏要往夹具库里补的状态：09 稿图是规划派（板上有「本月 · 守住本月电力 · 剩 £318 · 11.30 结算」），
    /// 基础数据集默认不种电力（FIXTURE.md §1「02 电力 £1,200 默认不种」）⇒ `seedPowerPlan`。22 用基础数据就是稿图。
    static func seed(_ id: String, context: ModelContext) throws {
        if id == "09-board" { try MockupFixture.seedPowerPlan(context: context) }
    }

    static let screens: [MockupScreen] = [
        MockupScreen(id: "09-board") { router, context in
            try? seed("09-board", context: context)
            router.go(.board)
        },
        // 22 从街区根页 push（01 的牌子 / 天上进来）：返回头「‹ 街区」
        MockupScreen(id: "22-items") { router, context in
            try? seed("22-items", context: context)
            router.push(.items)
        },
    ]
}
