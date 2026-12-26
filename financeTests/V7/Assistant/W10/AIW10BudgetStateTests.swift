//
//  AIW10BudgetStateTests.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W10 跟进三 ③：给模型的 `state` 取值 `low` → `fast`
//
//  `low` 的意思是「剩的比按天平摊的少」= 花得偏快，卡上印「有点快」/ "A bit fast"；模型照字面说成 "the pace is low"，正好读反。
//  只在工具边界上换（`AssistantToolGetBudget.stateValue`）：`PowerEngine` 的枚举、小组件快照里的 "low" 都没动。
//  带这一格的返回：`get_budget` 的 `power` 与 `limits[].state`、`get_overview` 的 `power`（同一个 `powerJSON`）。
//  世界：稿图数据集（「现在」2026-11-24 09:41）+ 02 屏的电力 £1,200，再改成 £1,000（剩 £118.20 < 6 天 × 1,000 / 30 ⇒ 引擎 `.low`）；
//  买买的额度 £150 剩 £12（< 6 × 150 / 30 = 30 ⇒ 引擎 `.low`）。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW10BudgetStateTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW10BudgetStateTests {

    /// 电力花得偏快：引擎是 `.low`，`get_budget` 与 `get_overview` 给模型的都是 `fast`；卡上那一档印的是「有点快」/ "A bit fast"。
    @Test func powerRunningFastSaysFast() async throws {
        let w = try B3World(power: true)
        defer { w.tearDown() }
        _ = try w.at { Result { try PowerEngine.set(amount: 1000, by: PowerPlan.setByMe, context: w.context) } }.get()
        let status = try #require(w.at { PowerEngine.status(context: w.context) })
        #expect(status.state == .low)
        #expect(status.paceLabel(lang: "zh-Hans") == "有点快" && status.paceLabel(lang: "en") == "A bit fast")

        let budget = try #require(await w.call(.getBudget, ["scope": "power"]).b3Value)
        #expect(budget["power"]?["state"]?.stringValue == "fast", "\(budget.rendered())")
        let overview = try #require(await w.call(.getOverview, ["sections": ["power"]]).b3Value)
        #expect(overview["power"]?["state"]?.stringValue == "fast", "\(overview.rendered())")
        #expect(budget.rendered().contains("\"low\"") == false && overview.rendered().contains("\"low\"") == false)
    }

    /// 一家店的额度花得偏快（买买剩 £12）：`limits[].state` 是 `fast`；节奏稳的店写 `normal`（第五批 W19 起一直带，原来不带这一格）。
    @Test func shopLimitRunningFastSaysFast() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        let value = try #require(await w.call(.getBudget, ["scope": "limits"]).b3Value)
        let rows = value["limits"]?.arrayValue ?? []
        let buy = try #require(rows.first { $0["shop"]?.stringValue == "买买" }, "\(value.rendered())")
        #expect(buy["state"]?.stringValue == "fast", "\(buy.rendered())")
        #expect(rows.contains { $0["state"]?.stringValue == "normal" }, "节奏稳的店写 normal：\(value.rendered())")
        #expect(value.rendered().contains("\"low\"") == false)
    }

    /// 评测驱动的报告（`KeeperHeadlessCards`）里电力条那一块的 `state` 和工具回给模型的同一个取值（复用 `stateValue`）。
    @Test func headlessReportPowerBlockSaysFast() throws {
        let w = try B3World(power: true)
        defer { w.tearDown() }
        _ = try w.at { Result { try PowerEngine.set(amount: 1000, by: PowerPlan.setByMe, context: w.context) } }.get()
        let block = w.at { KeeperHeadlessCards.json(.power(KeeperPowerBlockModel(currency: "GBP")), context: w.context, lang: "zh-Hans") }
        #expect(block["block"]?.stringValue == "power")
        #expect(block["state"]?.stringValue == "fast", "\(block.rendered())")
    }

    /// 三档对照：normal / fast / out；没有一档还叫 low。
    @Test func everyStateHasAReadableValue() {
        let values = PowerEngine.PowerStatus.State.allCases.map(AssistantToolGetBudget.stateValue)
        #expect(values == ["normal", "fast", "out"])
    }

    /// 说明原句（逐字）：取值换成 fast，不再出现 "low"。
    @Test func descriptionNamesFast() {
        let text = AIW2Catalog.text("get_budget")
        // 第五批 W19 在 state 后面补了「电力和每一家店的额度都带」那半句。
        #expect(text.contains("state (on power and on every shop limit), the pace: normal, fast (less left than an even share of the days left) or out (used up)."), "\(text)")
        #expect(text.contains("low") == false, "\(text)")
    }
}
