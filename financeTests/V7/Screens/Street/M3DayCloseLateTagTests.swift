//
//  M3DayCloseLateTagTests.swift
//  financeTests · v7 第三轮 M3 追加：04 日结单上的「补收」标（RULINGS F1-2「日结单和回执上标『补收』」）
//
//  补收的那一天（过了 0 点才收的，`DayClose.isLate`）打出来的日结单页眉多一枚「补收」/ "LATE"；当天收的不带。
//  从街区纸条、账本补收、掌柜「帮我收摊」、22:00 通知打开日结单，都是同一个 `DayCloseSlip.load`，所以钉这一层。
//  数据用稿图夹具（`StreetWorld`，见 StreetScreensTests.swift；现在 = 2026-11-24 09:41，11.23 有 3 张小票、没收摊）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct M3DayCloseLateTagTests {

    @Test func lateCloseSlipCarriesTheTag() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        // 11.24 09:41 收 11.23 = 补收（街区「昨天没收摊」纸条上的那颗钮）
        #expect(StreetActions.closeDay(dayKey: "2026-11-23", context: w.ctx, feedback: false) == .closed(dayKey: "2026-11-23"))
        let close = try #require(DayCloseEngine.dayClose(dayKey: "2026-11-23", context: w.ctx))
        #expect(close.isLate)
        let zh = try #require(DayCloseSlip.load(dayKey: "2026-11-23", context: w.ctx, lang: "zh-Hans"))
        #expect(zh.lateTag == "补收")
        #expect(zh.head == "DAILY CLOSE · 11.23 MON")          // 标是另放的一枚，页眉那串字不变
        let en = try #require(DayCloseSlip.load(dayKey: "2026-11-23", context: w.ctx, lang: "en"))
        #expect(en.lateTag == "LATE")
        #expect(en.head == "DAILY CLOSE · 11.23 MON")
    }

    @Test func sameDayCloseSlipHasNoTag() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        // 04 稿图那一刻：22:10 收今天（`night` 里先把 11.23 补收了，那一张不看）
        MockupScreensU1.night(w.ctx)
        #expect(StreetActions.closeDay(dayKey: "2026-11-24", context: w.ctx, feedback: false) == .closed(dayKey: "2026-11-24"))
        let close = try #require(DayCloseEngine.dayClose(dayKey: "2026-11-24", context: w.ctx))
        #expect(close.isLate == false)
        let zh = try #require(DayCloseSlip.load(dayKey: "2026-11-24", context: w.ctx, lang: "zh-Hans"))
        #expect(zh.lateTag == nil)
        let en = try #require(DayCloseSlip.load(dayKey: "2026-11-24", context: w.ctx, lang: "en"))
        #expect(en.lateTag == nil)
    }
}
