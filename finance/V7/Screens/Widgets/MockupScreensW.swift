//
//  MockupScreensW.swift
//  v7 W · `-v7Screen` 的三屏：69-widgets · 70-widgets-2 · 71-lockscreen（U-COMMON「MockupScreens<组>」）
//
//  ⚠️ 导航壳（P1-N 的 `MockupScreen` / `AppRouter` / `STRoute`）还没合进这条分支：`screens` 先写成注释（编不过），
//     能编的「往库里补这一屏的状态」那一半（`seed`）和页码（`page(for:)`）先放出来，总控合流时解开注释即可。
//

import Foundation
import SwiftData

enum MockupScreensW {

    static let ids = ["69-widgets", "70-widgets-2", "71-lockscreen"]

    /// 屏号 → 画廊页（`.widgetsGallery(page:)` 的 page：0 / 1 / 2）。
    static func page(for id: String) -> Int? {
        ids.firstIndex(of: id)
    }

    /// 这一屏要往夹具库里补的状态（`-v7Fixture mockup` 起来以后）：
    /// · 69：规划派（街的中号多一条电力，稿图「剩 £318 / 1,200 · 还有 6 天 · 每天 £53 · 节奏稳」）→ `seedPowerPlan`；
    /// · 70：基础数据就是稿图（大号不画电力）；
    /// · 71：电力 + 「记了星巴克 32 之后」（锁屏「£81.50 · 4 张」「5 章」「电力剩 £286」）→ `seedPowerPlan` + `seedAfterKeeperEntry`。
    static func seed(_ id: String, context: ModelContext) throws {
        switch id {
        case "69-widgets":
            try MockupFixture.seedPowerPlan(context: context)
        case "71-lockscreen":
            try MockupFixture.seedPowerPlan(context: context)
            try MockupFixture.seedAfterKeeperEntry(context: context)
        default:
            break
        }
    }

    // 壳已合流（总控 2026-11-09 解开）
    static let screens: [MockupScreen] = ids.map { id in
        MockupScreen(id: id) { router, context in
            try? seed(id, context: context)
            router.push(.widgetsGallery(page: page(for: id) ?? 0))
        }
    }
}
