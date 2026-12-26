//
//  MockupScreensAIB2.swift
//  finance · v7 AI 接口批 · 单元 B2 的稿图屏注册（`-v7Screen <id>` / 夹具模式下的 `paylog://mock/<id>`）
//
//  自检用：31-search-filter（带四维筛选打开的搜索页；稿图没有这一屏）。
//  走真的那条路：一份接口入参 → `AssistantFilter.parse` → `searchFilterState(now:)` → `STRoute.search(…)`，
//  也就是答案卡「看全部 N 张」点下去之后的样子。入参：本期（结账日口径）· 金额 ≥ £20 · 只看 GBP · 消费和退款两档，
//  于是第三排印出「条件 · 11.1 – 11.30 · ≥ £20 · GBP · 消费 · 退款」四颗。⛔ 不往库里写任何东西。
//

import Foundation
import SwiftData

enum MockupScreensAIB2 {

    /// 这一屏的接口入参（单测 `AIB2SearchPageTests` 用同一份对张数）。
    static let filterInput: AssistantJSON = ["period": "this_period", "amount_min": 20, "currency": "GBP", "kinds": ["spend", "refund"]]

    static let screens: [MockupScreen] = [
        MockupScreen(id: "31-search-filter") { router, context in
            let ctx = AssistantToolContext(modelContext: context, now: MockupFixture.now, lang: MockupFixture.defaultLang,
                                           services: AssistantServices())
            guard case .success(let filter) = AssistantFilter.parse(filterInput, ctx: ctx) else { return }
            router.go(.ledger)
            router.push(.search(filter.searchFilterState(now: ctx.now)))
        },
    ]
}
