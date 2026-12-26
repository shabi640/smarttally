//
//  MockupScreensU4.swift
//  finance · v7 屏幕组 U4（账本）的稿图屏注册：`-v7Screen <id>` / `paylog://mock/<id>`
//
//  总控把 `MockupScreensU4.screens` 拼进 `MockupScreenRegistry.all()`。prepare 运行时库里已是稿图数据集、路由在街区根页。
//  · 10-ledger：切到账本 + 种本月电力（10 屏稿图的条第三段是「电力剩 £318」= 规划派；不种就是看看派的「最大 £1,246」）。
//  · 63-ledger-period：`MockupFixture.applyBillingDay20`（结账日 20 号、换上 20 号起算的月结单、本期电力 £1,200）+ 切到账本。
//  · 11-month：账本 → 10 月的月结单。
//  · 51-trend：账本 → 近 12 个月。
//  · 10-ledger-day（自检用，稿图没有）：账本 + 就地展开 11.23（未收摊那天的三张小票 +「收摊 11.23」）。
//  · 31-search：「记了星巴克 32 之后」（31 屏第一行是 11.24 14:03 那张 £32）+ 预填「星巴克」· 咖啡 · 11 月（照源码的筛选态）→ 账本 → 搜索。
//

import Foundation
import SwiftData

/// 只给 mockup 的 prepare 用的一次性状态（31 屏的预填）：页面出现时取走。
@MainActor
enum LedgerMockupState {
    static var searchPrefill: SearchFilterState?
    /// 自检用：账本根页出现时就地展开这一天（`10-ledger-day` 用；稿图里没有这一屏）。
    static var openDay: String?
}

enum MockupScreensU4 {
    static let screens: [MockupScreen] = [
        MockupScreen(id: "10-ledger") { router, context in
            try? MockupFixture.seedPowerPlan(context: context)
            router.go(.ledger)
        },
        // 自检用（稿图没有这一屏）：点 23 号之后就地展开的那张小票 +「收摊 11.23」。
        MockupScreen(id: "10-ledger-day") { router, context in
            LedgerMockupState.openDay = "2026-11-23"
            router.go(.ledger)
        },
        MockupScreen(id: "63-ledger-period") { router, context in
            try? MockupFixture.applyBillingDay20(context: context)
            router.go(.ledger)
        },
        MockupScreen(id: "11-month") { router, context in
            router.go(.ledger)
            router.push(.statement(periodKey: MockupFixture.periodKey(2026, 10), currency: MockupFixture.currency))
        },
        MockupScreen(id: "51-trend") { router, context in
            router.go(.ledger)
            router.push(.trend)
        },
        MockupScreen(id: "31-search") { router, context in
            let lang = MockupFixture.defaultLang
            try? MockupFixture.seedAfterKeeperEntry(context: context, lang: lang)
            let shops = (try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []
            var prefill = SearchFilterState()
            prefill.text = L("星巴克", "Starbucks", lang)
            prefill.shopID = shops.first { $0.systemKey == "coffee" }?.id
            prefill.monthKey = SearchEngine.monthKey(StreetClock.now())
            LedgerMockupState.searchPrefill = prefill
            router.go(.ledger)
            router.push(.search(nil))
        },
    ]
}
