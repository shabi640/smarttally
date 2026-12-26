//
//  W19PerDayStartTests.swift
//  financeTests · v7 AI 接口批 · 第五批 W19：日均从开始记账那天算（RULINGS H5-110 ⑪）
//
//  `get_spending` 的 `totals[].per_day` = 合计 ÷ `range.days`；区间起点早于「开始记账那天」（第一次开街那天与库里最早一行取早）时，
//  `range.days` 从那天数起、`range.since` 写那一天。夹具是 W8 的空库（`W8World`，「现在」2026-11-24 09:41、结账日 1 号、主币种 GBP），小票由这里种。
//  先红后绿：`thisYearCountsFromTheDayRecordingStarted` / `importedOlderReceiptsMoveTheStartEarlier` 改前红（改前 ÷ 1 月 1 日起的 328 天）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W19PerDayStartTests {

    @Test func thisYearCountsFromTheDayRecordingStarted() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        StreetSettings.firstOpenAt = MockupFixture.date(2026, 10, 3, 9, 0)
        w.spend(10.00, "Food", 2026, 10, 5, merchant: "面馆")
        w.spend(43.00, "Coffee", 2026, 11, 20, merchant: "街角咖啡")
        try w.context.save()
        let value = try #require(await w.call("get_spending", ["period": "this_year"]).w8Value)
        // 10.03–11.24 两头都含：10 月 29 天 + 11 月 24 天 = 53 天；53.00 / 53 = 1.00（改前 ÷ 328 天 = 0.16）
        #expect(value["range"]?["from"]?.stringValue == "2026-01-01", "\(value.rendered())")
        #expect(value["range"]?["since"]?.stringValue == "2026-10-03", "\(value.rendered())")
        #expect(value["range"]?["days"]?.intValue == 53, "\(value.rendered())")
        #expect(w8Same(value["totals"]?.w8Entry("GBP")?["per_day"]?.doubleValue, 1.00), "\(value.rendered())")
        #expect(w8Same(value["totals"]?.w8Entry("GBP")?["total"]?.doubleValue, 53.00), "取数不变：\(value.rendered())")
    }

    @Test func importedOlderReceiptsMoveTheStartEarlier() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        // 11 月 1 日才开街，导进来的旧账最早一张是 10 月 3 日 ⇒ 从 10 月 3 日数
        StreetSettings.firstOpenAt = MockupFixture.date(2026, 11, 1, 9, 0)
        w.spend(53.00, "Food", 2026, 10, 3, merchant: "面馆")
        try w.context.save()
        let value = try #require(await w.call("get_spending", ["period": "this_year"]).w8Value)
        #expect(value["range"]?["since"]?.stringValue == "2026-10-03", "\(value.rendered())")
        #expect(value["range"]?["days"]?.intValue == 53, "\(value.rendered())")
    }

    @Test func aRangeInsideTheRecordedStretchIsUnchanged() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        StreetSettings.firstOpenAt = MockupFixture.date(2026, 10, 3, 9, 0)
        w.spend(48.00, "Food", 2026, 11, 5, merchant: "面馆")
        try w.context.save()
        // 本期（11.01 起）晚于开始记账那天：不出 since，照旧 24 天
        let value = try #require(await w.call("get_spending", ["period": "this_period"]).w8Value)
        #expect(value["range"]?["since"] == nil, "\(value.rendered())")
        #expect(value["range"]?["days"]?.intValue == 24, "\(value.rendered())")
        #expect(w8Same(value["totals"]?.w8Entry("GBP")?["per_day"]?.doubleValue, 2.00), "\(value.rendered())")
    }

    @Test func aRangeWhollyBeforeTheStartKeepsTheOldEmptyShape() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        StreetSettings.firstOpenAt = MockupFixture.date(2026, 10, 3, 9, 0)
        w.spend(10.00, "Food", 2026, 10, 5, merchant: "面馆")
        try w.context.save()
        // 去年整年都在开始记账之前：照改前的写法（合计 0、365 天），不出 since
        let value = try #require(await w.call("get_spending", ["period": "last_year"]).w8Value)
        #expect(value["range"]?["since"] == nil, "\(value.rendered())")
        #expect(value["range"]?["days"]?.intValue == 365, "\(value.rendered())")
        #expect(w8Same(value["totals"]?.w8Entry("GBP")?["total"]?.doubleValue, 0), "\(value.rendered())")
    }

    @Test func theStartDayIsTheEarlierOfFirstOpenAndTheFirstRow() throws {
        let w = try W8World()
        defer { w.tearDown() }
        StreetSettings.firstOpenAt = nil
        #expect(AssistantToolGetSpending.recordsStartDay(context: w.context) == nil)
        StreetSettings.firstOpenAt = MockupFixture.date(2026, 10, 3, 9, 0)
        #expect(AssistantToolGetSpending.recordsStartDay(context: w.context) == "2026-10-03")
        // 最早一行不管档位（进账也算记过）
        w.spend(-3_000, "salary", 2026, 9, 20, merchant: "公司", entryKind: LedgerEntryKind.income.rawValue)
        try w.context.save()
        #expect(AssistantToolGetSpending.recordsStartDay(context: w.context) == "2026-09-20")
        // 纯函数：只在区间起点早于那天、那天又不晚于区间最后一天时给
        #expect(AssistantToolGetSpending.countedSince(from: "2026-01-01", to: "2026-11-24", start: "2026-10-03") == "2026-10-03")
        #expect(AssistantToolGetSpending.countedSince(from: "2026-11-01", to: "2026-11-24", start: "2026-10-03") == nil)
        #expect(AssistantToolGetSpending.countedSince(from: "2026-10-03", to: "2026-11-24", start: "2026-10-03") == nil)
        #expect(AssistantToolGetSpending.countedSince(from: "2025-01-01", to: "2025-12-31", start: "2026-10-03") == nil)
        #expect(AssistantToolGetSpending.countedSince(from: "2026-01-01", to: nil, start: "2026-10-03") == "2026-10-03")
        #expect(AssistantToolGetSpending.countedSince(from: nil, to: "2026-11-24", start: "2026-10-03") == nil)
        #expect(AssistantToolGetSpending.countedSince(from: "2026-01-01", to: "2026-11-24", start: nil) == nil)
    }

    // MARK: 工具说明（运行时发给模型的那一份）

    /// 日均那半句（W19）；带 `group_by` 又 `show: true` 时卡上没有分组、要模型自己说（总控 11-15 转来、评测方真模型量过的原文，一字不改）。
    /// 另两个带 `show` 的工具（`get_bank` / `get_budget`）这两处逐字没变。
    @Test func spendingDescriptionCarriesTheNewSentences() {
        let spending = AIW2Catalog.text("get_spending")
        #expect(spending.contains("(the days of the range passed so far, today included, counted from range.since when the user started recording later than the range starts; none for all time)"), "\(spending)")
        #expect(spending.contains("show=true also puts the answer card in the chat; that card shows the total and its receipts, never the groups, so state the groups in your reply."), "\(spending)")
        #expect(AIW2Catalog.paramText("get_spending", "show") == "Also put the answer card in the chat (total and receipts only, no groups). Does not open a page.")
        for tool in ["get_bank", "get_budget"] {
            let text = AIW2Catalog.text(tool)
            #expect(text.contains("show=true also puts the answer card in the chat."), "\(tool)：\(text)")
            #expect(text.contains("never the groups") == false, "\(tool)")
            #expect(AIW2Catalog.paramText(tool, "show") == "Also put the answer card in the chat. Does not open a page.", "\(tool)")
        }
        #expect(AIW2Catalog.text("get_budget").contains("and state (on power and on every shop limit), the pace:"))
    }
}
