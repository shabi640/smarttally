//
//  AIW10SpendingOtherTests.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W10 跟进三 ④：`get_spending` 分组结果里的 `other`
//
//  改前 `other: {n, total}`：`n` 是没列出来的**组数**，旁边每组的 `count` 是张数 —— 模型把 `n: 3` 说成「3 张小票」。
//  改后 `other: {groups, count, total}`：几组、合起来几张（和每组的 `count` 同一个意思）、合计。
//  世界：`W8World.seedSpending` 那一套（「现在」2026-11-24 09:41，结账日 1 号；数见 `AIW8Support.swift` 那张表）。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW10SpendingOtherTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW10SpendingOtherTests {

    /// 按月、近三个月、只列 1 组：列出的是 11 月，没列出的 9 月（£11 + £9，2 张）+ 10 月（£5 + £30 + £10，3 张）
    /// ⇒ `other` = 2 组、5 张、£65（手算，见 seedSpending 那张表）。
    @Test func otherSaysHowManyGroupsAndHowManyReceipts() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let value = try #require(await w.call("get_spending", ["group_by": "month", "period": "last_3_months", "top": 1]).w8Value)
        #expect(value["groups"]?.arrayValue?.compactMap { $0["key"]?.stringValue } == ["2026-11"], "\(value.rendered())")
        #expect(value["other"]?.rendered() == #"{"count":5,"groups":2,"total":65}"#, "\(value.rendered())")
        #expect(value["other"]?["n"] == nil)
    }

    /// 对得上：列出的各组张数 + `other.count` = 同一币种的总张数；各组合计 + `other.total` = 总合计（按店分组，本期）。
    @Test func shownGroupsPlusOtherAddUpToTheTotal() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let value = try #require(await w.call("get_spending", ["group_by": "shop", "top": 2]).w8Value)
        let groups = value["groups"]?.arrayValue ?? []
        #expect(groups.count == 2)
        let other = try #require(value["other"], "\(value.rendered())")
        let gbp = try #require(value["totals"]?.arrayValue?.first { $0["cur"]?.stringValue == "GBP" })
        let shownCount = groups.compactMap { $0["count"]?.intValue }.reduce(0, +)
        let otherCount = other["count"]?.intValue ?? -1
        let allCount = gbp["count"]?.intValue ?? -2
        #expect(shownCount + otherCount == allCount, "\(value.rendered())")
        let shownTotal = groups.compactMap { $0["total"]?.doubleValue }.reduce(0, +)
        let otherTotal = other["total"]?.doubleValue ?? .nan
        let allTotal = gbp["total"]?.doubleValue ?? .nan
        #expect(abs(shownTotal + otherTotal - allTotal) < 0.005, "\(value.rendered())")
        // 本期 GBP 按店：咖啡 / 吃饭 / 出行 / 买买 四家 ⇒ 列 2 家、other 2 组。
        #expect(other["groups"]?.intValue == 2, "\(value.rendered())")
    }
}
