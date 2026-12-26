//
//  W19BudgetStateTests.swift
//  financeTests · v7 AI 接口批 · 第五批 W19 追加（总控 11-15）：`get_budget` 的店额度一直带 `state`
//
//  评测那边在真模型上看到：问某家店的额度花得快不快，节奏正常时工具结果里没有 `state`，模型只好说「光看这几个数看不出来」，
//  而卡上明明写着「稳」。改成每一行额度都带 `state`（取值同电力那边，`AssistantToolGetBudget.stateValue`：normal / fast / out）。
//  世界：稿图数据集（`B3World`，「现在」2026-11-24 09:41）：买买的额度花得偏快（`fast`），别的定了额度的店节奏稳。
//  先红后绿：`everyShopLimitCarriesItsState` 改前红（节奏稳的店没有这一格）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W19BudgetStateTests {

    @Test func everyShopLimitCarriesItsState() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        let value = try #require(await w.call(.getBudget, ["scope": "limits"]).b3Value)
        let rows = value["limits"]?.arrayValue ?? []
        #expect(rows.count >= 2, "\(value.rendered())")
        #expect(rows.allSatisfy { $0["state"]?.stringValue != nil }, "每一行都带 state：\(value.rendered())")
        #expect(rows.contains { $0["state"]?.stringValue == "normal" }, "节奏稳的店写 normal：\(value.rendered())")
        #expect(rows.first { $0["shop"]?.stringValue == "买买" }?["state"]?.stringValue == "fast", "\(value.rendered())")
        #expect(value.rendered().count <= AssistantToolName.getBudget.maxResultChars)
    }

    @Test func oneShopsLimitCarriesNormal() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        let value = try #require(await w.call(.getBudget, ["scope": "limits"]).b3Value)
        let normal = try #require((value["limits"]?.arrayValue ?? []).first { $0["state"]?.stringValue == "normal" }?["shop"]?.stringValue,
                                  "\(value.rendered())")
        let one = try #require(await w.call(.getBudget, ["shop": .string(normal)]).b3Value)
        #expect(one["limits"]?.arrayValue?.first?["state"]?.stringValue == "normal", "\(one.rendered())")
    }
}
