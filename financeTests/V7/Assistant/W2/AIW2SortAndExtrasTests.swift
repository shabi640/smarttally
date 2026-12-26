//
//  AIW2SortAndExtrasTests.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W2 的追加（对方第一步审计 `win-first-step-audit-20261113` 的 T3、T6，总控转来）
//
//  T3：`find_receipts.sort` 没有 `date_asc`，「最早那条回执是哪天的？」查不出来。
//  T6：两种无害的多余写法被门回 `invalid`、白走一轮：`find_receipts.fields` 里点名本来就总有的格（`shop` / `date` …）、
//      `show_receipts` 带 `limit`。改后这两种照常办；真不认识的参数 / 取值照旧拦。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW2SortAndExtrasTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW2SortAndExtrasTests {

    // MARK: - T3 · date_asc

    /// 「最早那条回执是哪天的？」：`find_receipts {sort: date_asc, limit: 1}` 回整本账日子最早的那一张。
    @Test func dateAscGivesTheOldestReceiptFirst() async throws {
        let w = try B2World()
        let value = try #require(await w.call(.findReceipts, ["sort": "date_asc", "limit": 1]).b2Value, "date_asc 应当能用")
        let oldest = try #require(w.transactions.min { $0.date < $1.date })
        #expect(value["rows"]?.arrayValue?.first?["date"]?.stringValue == StreetClock.dayKey(oldest.date), "\(value.rendered())")
        // 整份顺序：日子从早到晚
        let rows = AssistantReceiptQuery.run(try w.filter(["sort": "date_asc"]), ctx: w.ctx()).rows
        #expect(rows.count == w.transactions.count)
        #expect(zip(rows, rows.dropFirst()).allSatisfy { $0.date <= $1.date })
        // 说明里写了它
        #expect(AIW2Catalog.paramText("find_receipts", "sort").contains("date_asc"))
        let allowed = AIW2Catalog.param("find_receipts", "sort")?["enum"]?.arrayValue?.compactMap(\.stringValue) ?? []
        #expect(allowed.contains("date_asc"), "\(allowed)")
    }

    // MARK: - T6 · 无害的多余写法

    /// `fields` 里点名本来就总有的格（id / date / merchant / amount / cur / shop）：照常办，那几格本来就在；别的附加格照给。
    @Test func fieldsNamingAlwaysPresentColumnsAreIgnored() async throws {
        let w = try B2World()
        let result = await w.call(.findReceipts, ["period": "this_month", "fields": ["shop", "date", "time"]])
        let value = try #require(result.b2Value, "原来回 \(result.b2Code ?? "?")")
        let row = try #require(value["rows"]?.arrayValue?.first)
        #expect(row["shop"] != nil && row["date"] != nil)
        #expect(row["time"] != nil)                                                   // 点名的附加格照给
        let only = try #require(await w.call(.findReceipts, ["period": "this_month", "fields": ["shop"]]).b2Value)
        #expect(only["rows"]?.arrayValue?.first?["time"] == nil)
    }

    /// 真不认识的取值照旧拦（门不放松）。
    @Test func unknownFieldsAreStillInvalid() async throws {
        let w = try B2World()
        #expect(await w.call(.findReceipts, ["fields": ["lat"]]).b2Code == "invalid")
        #expect(await w.call(.findReceipts, ["fields": ["shop", "latitude"]]).b2Code == "invalid")
        #expect(await w.call(.findReceipts, ["fields": ["dir"]]).b2Code == "invalid")        // dir 不是总有的格，也不是附加格
        #expect(await w.call(.findReceipts, ["fields": "shop"]).b2Code == "invalid")          // 不是数组
        #expect(await w.call(.findReceipts, ["bogus": 1]).b2Code == "invalid")
    }

    /// `show_receipts` 带 `limit`：答案卡本来就是 3 行、展开到 20，`limit` 没有意义 —— 忽略、照常摆卡；别的多余参数照旧拦。
    @Test func showReceiptsIgnoresLimitButNotOtherExtras() async throws {
        let w = try B1World()
        w.presenter.source = .live
        let result = await w.call(.showReceipts, ["period": "this_month", "limit": 5])
        let value = try #require(result.b1OK, "原来回 \(result.b1Code?.rawValue ?? "?")")
        #expect(value["shown"]?.boolValue == true)
        #expect((value["rows"]?.arrayValue?.count ?? 0) <= AssistantLimits.readDefaultRows)
        #expect(await w.call(.showReceipts, ["period": "this_month", "bogus": 1]).b1Code == .invalid)
        #expect(await w.call(.showReceipts, ["period": "this_month", "fields": ["time"]]).b1Code == .invalid)
    }
}
