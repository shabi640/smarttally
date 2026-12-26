//
//  MockupScreensU5.swift
//  finance · v7 U5 店 —— `-v7Screen <id>` / `paylog://mock/<id>` 的十屏（总控把 `screens` 拼进 `MockupScreenRegistry.all()`）
//
//  prepare 时壳已经装好引擎、库里是稿图数据集（MockupFixture），router 停在街区根页。每一屏：
//  · 12-shop-eat    规划派（`seedPowerPlan`：黑块右下「本月电力 剩 £318」）→ 街区 push 吃饭铺
//  · 13-shop-budget 记了星巴克 32 之后（`seedAfterKeeperEntry`：咖啡 £73.80 · 10 次 · 剩 £46.20 · 8 格）→ 街区 push 咖啡铺
//  · 41-limit       13 + 金额框里打了「150」+ present `.limit(咖啡)`
//  · 24-newshop     掌柜频道 设置 → 店 → 开新店；表单填成稿图（健身 · 哑铃 · 健身房、PureGym）。
//                   夹具里已经有一家「健身」（FIXTURE §3），这一屏演的是「还没开健身」那一刻 ⇒ 先把夹具那行健身拿掉（只在这个实拍进程里）
//  · 29-shops       掌柜频道 设置 → 店（返回头「‹ 设置」）
//  · 36-reorder     29 + 拖着排的静止样子：吃饭提起来、虚线落点在咖啡和日用之间
//  · 30-merge       记了星巴克之后（「吃饭铺变成 £461.80 · 22 次」）→ 设置 → 店 → 合并咖啡铺（并进吃饭铺）
//  · 32-rename      29 + NAME 打了「咖啡馆」/「Café」+ present `.rename(咖啡)`
//  · 33-pick        30 + present `.pickShop(.mergeInto(咖啡))`（吃饭预选、排第一）
//  · 34-close-shop  29 + present `.closeShop(咖啡)`
//

import Foundation
import SwiftData

enum MockupScreensU5 {

    static let ids = ["12-shop-eat", "13-shop-budget", "41-limit", "24-newshop", "29-shops",
                      "36-reorder", "30-merge", "32-rename", "33-pick", "34-close-shop"]

    static let screens: [MockupScreen] = [
        MockupScreen(id: "12-shop-eat") { router, context in
            try? MockupFixture.seedPowerPlan(context: context)
            if let id = shopID("eat", context) { router.push(.shop(id)) }
        },
        MockupScreen(id: "13-shop-budget") { router, context in
            try? MockupFixture.seedAfterKeeperEntry(context: context)
            if let id = shopID("coffee", context) { router.push(.shop(id)) }
        },
        MockupScreen(id: "41-limit") { router, context in
            try? MockupFixture.seedAfterKeeperEntry(context: context)
            guard let id = shopID("coffee", context) else { return }
            router.push(.shop(id))
            ShopMockupState.limitDraft = "150"
            router.present(.limit(shopID: id))
        },
        MockupScreen(id: "24-newshop") { router, context in
            if let gym = ShopsEngine.allShops(context: context).first(where: { $0.isUserCreated && !$0.isClosed }) {
                context.delete(gym)
                try? context.save()
            }
            ShopMockupState.newShopDraft = (name: L("健身", "Gym"), icon: "gym", guess: L("健身房、PureGym", "gym, PureGym"))
            toShops(router)
            router.push(.newShop)
        },
        MockupScreen(id: "29-shops") { router, _ in
            toShops(router)
        },
        MockupScreen(id: "36-reorder") { router, context in
            if let eat = shopID("eat", context) { ShopMockupState.reorderPreview = (lifted: eat, hole: 1) }
            toShops(router)
        },
        MockupScreen(id: "30-merge") { router, context in
            try? MockupFixture.seedAfterKeeperEntry(context: context)
            guard let coffee = shopID("coffee", context) else { return }
            ShopMockupState.mergeTarget = shopID("eat", context)
            toShops(router)
            router.push(.merge(coffee))
        },
        MockupScreen(id: "32-rename") { router, context in
            guard let coffee = shopID("coffee", context) else { return }
            ShopMockupState.renameDraft = L("咖啡馆", "Café")
            toShops(router)
            router.present(.rename(shopID: coffee))
        },
        MockupScreen(id: "33-pick") { router, context in
            try? MockupFixture.seedAfterKeeperEntry(context: context)
            guard let coffee = shopID("coffee", context) else { return }
            let eat = shopID("eat", context)
            ShopMockupState.mergeTarget = eat
            toShops(router)
            router.push(.merge(coffee))
            let purpose = STShopPickPurpose.mergeInto(sourceShopID: coffee)
            ShopPickContext.preselect(eat, for: purpose)
            router.present(.pickShop(purpose))
        },
        MockupScreen(id: "34-close-shop") { router, context in
            guard let coffee = shopID("coffee", context) else { return }
            toShops(router)
            router.present(.closeShop(shopID: coffee))
        },
    ]

    /// 默认店按 systemKey 找身份（店的身份 = `TransactionCategory.id`）。
    @MainActor
    static func shopID(_ systemKey: String, _ context: ModelContext) -> UUID? {
        ShopsEngine.allShops(context: context).first { $0.systemKey == systemKey }?.id
    }

    /// 29 的来路：掌柜频道 → 设置（16）→ 店（29）—— 返回头才是稿图的「‹ 设置」（设置的正门在掌柜页右上的齿轮，N-NOTES ③-6）。
    @MainActor
    static func toShops(_ router: AppRouter) {
        router.go(.keeper)
        router.popToRoot()
        router.push(.settings)
        router.push(.shops)
    }
}
