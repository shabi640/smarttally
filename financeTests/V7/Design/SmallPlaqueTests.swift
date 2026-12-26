//
//  SmallPlaqueTests.swift
//  下一版 · 小屏 148 第一批（设计 DA §3，所有者已点头）：白统计牌（`STPlaque`）一行放不下整条变两行：纯函数 `STPlaqueLayout.lines` 按 SE（375）/ iPhone 16（393）的牌子内宽喂数。
//  跑法：bash scripts/v7/test.sh financeTests/SmallPlaqueTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 统计牌两行", .v7Serial)
struct SmallPlaqueTests {

    // MARK: 牌子（STPlaque）一行放不下

    @Test func plaqueFitsOnOneLine() {
        #expect(STPlaqueLayout.lines(widths: [100, 100, 65], width: 300) == [0..<3])
    }

    @Test func plaqueOverflowsIntoTwoLinesFirstTwoThenThird() {
        // 05 / 54 英在 SE（牌子内宽 375 − 32 − 24 = 319）：三段各不折，合起来 + 16 放不下
        #expect(STPlaqueLayout.lines(widths: [118, 124, 80], width: 319) == [0..<2, 2..<3])
        // 393（内宽 337）同理
        #expect(STPlaqueLayout.lines(widths: [118, 124, 100], width: 337) == [0..<2, 2..<3])
    }

    @Test func plaqueSingleWidePartTakesALineAlone() {
        #expect(STPlaqueLayout.lines(widths: [400, 80, 60], width: 300) == [0..<1, 1..<3])
    }

    @Test func plaqueExactFitCountsAsFitting() {
        #expect(STPlaqueLayout.lines(widths: [100, 100, 84], width: 300) == [0..<3])
        #expect(STPlaqueLayout.lines(widths: [100, 100, 85], width: 300) == [0..<2, 2..<3])
    }
}
