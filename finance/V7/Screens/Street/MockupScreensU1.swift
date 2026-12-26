//
//  MockupScreensU1.swift
//  finance · v7 屏幕组 U1（街区）—— `-v7Screen <id>` / `paylog://mock/<id>` 的 prepare（总控把 `MockupScreensU1.screens`
//  拼进 `MockupScreenRegistry.all()`，见 U1-NOTES ③）
//
//  壳跑 prepare 时：引擎已装好、router 在街区根页、库里是稿图数据（`-v7Fixture mockup`，现在 = 11.24 09:41）。
//  ⚠️ 除了 01，每一屏都要改库或拨钟（05 甚至清空整个库）：⛔ 只在夹具模式下动（`SharedModelContainer.shared.isMockupFixture`），
//     免得真用户的库被一条 `paylog://mock/05-first` 抹掉；不在夹具模式就只跳页面、不碰数据。
//  拨钟走 `StreetClock.now`（数据层留的注入点；`-v7Now` 已被 shot.sh 钉在 09:41，所以 03 / 04 / 05 / 25 在这里另钉）。
//  「昨天已收摊」（02 / 03 / 04 / 49 的 `ySealed || plan`：没有昨天那张纸条、昨天的小票盖「已封」）用 `DayCloseEngine.close` 收 11.23。
//

import Foundation
import SwiftData

enum MockupScreensU1 {

    static let screens: [MockupScreen] = [
        // 01 看看派：「什么额度都没设」—— 夹具底子里咖啡 / 买买定了额度（给 02 / 13 用），这一屏把它们撤掉。
        MockupScreen(id: "01-street") { router, context in
            router.go(.street); router.popToRoot()
            guard fixtureMode else { return }
            watching(context)
        },
        // 02 规划派：本月电力 £1,200 + 昨天已收摊。
        MockupScreen(id: "02-plan") { router, context in
            router.go(.street); router.popToRoot()
            guard fixtureMode else { return }
            plan(context)
        },
        // 03 22:10：规划派 + 记了星巴克 32 之后（今天 4 张 £81.50 · 5 个章）+ 时钟拨到 22:10。
        MockupScreen(id: "03-night") { router, context in
            router.go(.street); router.popToRoot()
            guard fixtureMode else { return }
            night(context)
        },
        // 04 收摊：03 的样子，再收今天 → 日结单打出来。
        MockupScreen(id: "04-close") { router, context in
            router.go(.street); router.popToRoot()
            guard fixtureMode else { return }
            night(context)
            StreetActions.closeDay(dayKey: "2026-11-24", router: router, context: context)
        },
        // 04 补收（自检用，稿图没有这一屏；M3）：01 的样子（11.24 09:41），点「昨天没收摊」纸条上的「收摊 11.23」那一下 —— 补收 11.23，
        // 打出来的日结单页眉多一枚「补收」/ "LATE" 的标（RULINGS F1-2）。拿来和 04（当天收的，不带标）并排看。
        MockupScreen(id: "04-close-late") { router, context in
            router.go(.street); router.popToRoot()
            guard fixtureMode else { return }
            watching(context)
            StreetActions.closeDay(dayKey: "2026-11-23", router: router, context: context)
        },
        // 05 第一天：清空库，只剩九家默认店；今天 = 11.01（周日）、SINCE 11.01。
        MockupScreen(id: "05-first") { router, context in
            router.go(.street); router.popToRoot()
            guard fixtureMode else { return }
            firstDay(context)
        },
        // 25 日元街：时钟拨到 10.07 21:00（东京那周第 5 天），推 `.street(currency: "JPY")`。
        MockupScreen(id: "25-yen") { router, context in
            router.go(.street); router.popToRoot()
            if fixtureMode { yen(context) }
            router.push(.street(currency: MockupFixture.debugStreetCurrency ?? "JPY"))   // 调试口子 -STDebugStreetCurrency（长街名拍版式用）
        },
        // 26 今天的路线：记了星巴克 32 之后的四站。
        MockupScreen(id: "26-route") { router, context in
            router.go(.street); router.popToRoot()
            if fixtureMode { try? MockupFixture.seedAfterKeeperEntry(context: context) }
            router.push(.dayRoute(dayKey: "2026-11-24"))
        },
        // 49 到日子了：规划派 + 昨天已收摊 + 电费（先问我）今天到日子。
        MockupScreen(id: "49-due") { router, context in
            router.go(.street); router.popToRoot()
            guard fixtureMode else { return }
            plan(context)
            try? MockupFixture.makeBillDue(context: context)
        },
    ]

    // MARK: - 各屏的数据

    /// 只在 `-v7Fixture mockup`（内存库）里改数据。
    @MainActor static var fixtureMode: Bool { SharedModelContainer.shared.isMockupFixture }

    /// 01：撤掉按店额度（走 ShopsEngine，和用户在 41 屏点「不要额度」同一条路）。
    @MainActor static func watching(_ context: ModelContext) {
        for shop in ShopsEngine.allShops(context: context) where shop.monthlyLimit != nil {
            _ = try? ShopsEngine.setLimit(shop, amount: nil, context: context)
        }
    }

    /// 02 / 49：电力 £1,200 + 收 11.23（补收）。
    @MainActor static func plan(_ context: ModelContext) {
        try? MockupFixture.seedPowerPlan(context: context)
        closeIfOpen("2026-11-23", context)
    }

    /// 03 / 04：先拨钟到 22:10，再电力、记了星巴克、收 11.23。
    @MainActor static func night(_ context: ModelContext) {
        pin(MockupFixture.date(2026, 11, 24, 22, 10))
        try? MockupFixture.seedPowerPlan(context: context)
        try? MockupFixture.seedAfterKeeperEntry(context: context)
        closeIfOpen("2026-11-23", context)
    }

    /// 05：清空 + 九家默认店 + 第一天。
    @MainActor static func firstDay(_ context: ModelContext) {
        let day1 = MockupFixture.date(2026, 11, 1, 9, 41)
        pin(day1)
        try? MockupFixture.clearAll(context)
        StreetSettings.firstOpenAt = MockupFixture.date(2026, 11, 1, 9, 0)
        try? ShopsEngine.seedIfEmpty(context: context)
        try? context.save()
    }

    /// 25：东京那周第 5 天的晚上（20:10 居酒屋之后、22:00 之前）；10.06 那摊收掉（稿图里没有「昨天没收摊」那张纸条）。
    @MainActor static func yen(_ context: ModelContext) {
        pin(MockupFixture.date(2026, 10, 7, 21, 0))
        closeIfOpen("2026-10-06", context)
    }

    @MainActor static func closeIfOpen(_ dayKey: String, _ context: ModelContext) {
        guard DayCloseEngine.canClose(dayKey: dayKey, context: context) else { return }
        _ = try? DayCloseEngine.close(dayKey: dayKey, context: context)
    }

    @MainActor static func pin(_ date: Date) {
        StreetClock.now = { date }
    }
}
