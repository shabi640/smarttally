//
//  WidgetDotFoldTests.swift
//  下一版 · 小屏（辰）：§3 507：`WGDotFoldRules` 切段 / 贪心排行，设计点名的四句各在给定宽上的行。
//  跑法：bash scripts/v7/test.sh financeTests/WidgetDotFoldTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小组件小字只在「 · 」处折（WGDotFold）", .v7Serial)
struct WidgetDotFoldTests {

    // MARK: ② 小组件：只在「 · 」处折

    private let type = STType.mono(10, lh: 1.5)
    private func rows(_ text: String, width: CGFloat, type t: STType) -> [String] {
        let segs = WGDotFoldRules.segments(text)
        let ws = segs.map { STMeasure.width($0, t) }
        let lines = WGDotFoldRules.lines(widths: ws, space: STMeasure.width(" ", t), maxWidth: width)
        return lines.map { (l: [Int]) -> String in l.map { segs[$0] }.joined(separator: " ") }
    }

    @Test func segmentsKeepTheDotAtTheEndOfThePreviousOne() {
        #expect(WGDotFoldRules.segments("pay · transfer · interest") == ["pay ·", "transfer ·", "interest"])
        #expect(WGDotFoldRules.segments("Not closed · from 22:00") == ["Not closed ·", "from 22:00"])
        #expect(WGDotFoldRules.segments("no dots here") == ["no dots here"])
    }

    @Test func linesAreGreedyAndNeverBreakInsideASegment() {
        // 宽 10 的三段，空格 1：放两段要 21
        #expect(WGDotFoldRules.lines(widths: [10, 10, 10], space: 1, maxWidth: 21) == [[0, 1], [2]])
        #expect(WGDotFoldRules.lines(widths: [10, 10, 10], space: 1, maxWidth: 20) == [[0], [1], [2]])
        #expect(WGDotFoldRules.lines(widths: [10, 10, 10], space: 1, maxWidth: 32) == [[0, 1, 2]])
        // 一段自己比一行宽：单独一行（自己折），后面的另起一行
        #expect(WGDotFoldRules.lines(widths: [5, 40, 5], space: 1, maxWidth: 20) == [[0], [1], [2]])
    }

    @Test func theFourDesignSentencesFoldAtTheDotsOnly() {
        // 小组件内容宽 132（小号：158 − 2 × 13）；英文 8 号小字（柜台）宽 ≈ 38
        let t8 = STType.mono(8, lh: 1.4)
        let counter = STMeasure.width("4 IOUs · I owe £300", t8)
        #expect(rows("4 IOUs · I owe £300", width: 45, type: t8) == ["4 IOUs ·", "I owe £300"])
        #expect(counter > 45)
        #expect(rows("pay · transfer · interest", width: 80, type: t8) == ["pay · transfer ·", "interest"])
        // 今天（小）：10 号字
        #expect(rows("Not closed · from 22:00", width: 100, type: type) == ["Not closed ·", "from 22:00"])
        // 锁屏长条：9 号字、宽 146
        let t9 = STType.mono(9, lh: 1.3)
        #expect(rows("比上月同期 +£118 · 电力剩 £286", width: 120, type: t9) == ["比上月同期 +£118 ·", "电力剩 £286"])
        // 一行放得下 = 一行
        #expect(rows("Not closed · from 22:00", width: 300, type: type) == ["Not closed · from 22:00"])
    }


    /// 街（中）左栏（宽 118）、本月已花（小）第二行（宽 132）：同一种「 · 」折法，名字和钱数不拆。
    @Test func streetAndMonthSubLinesFoldAtTheDot() {
        #expect(rows("3 receipts · month £2,098", width: 118, type: type) == ["3 receipts ·", "month £2,098"])
        #expect(rows("24 days · +£86 vs last month", width: 132, type: type) == ["24 days ·", "+£86 vs last month"])
        #expect(rows("3 张 · 本月 £2,098", width: 50, type: type) == ["3 张 ·", "本月 £2,098"])
    }

    // MARK: 辰补：某一段自己比一行还宽 ⇒ 整句退回改前的样子（系统自己折）

    @Test func branchPicksTheFirstThatFits() {
        // 整句一行放得下
        #expect(WGDotFoldRules.branch(textWidth: 180, segmentWidths: [60, 110], available: 180) == .oneLine)
        // 整句放不下、每一段都放得下 ⇒ 按「 · 」折
        #expect(WGDotFoldRules.branch(textWidth: 180, segmentWidths: [60, 110], available: 120) == .dotFold)
        #expect(WGDotFoldRules.branch(textWidth: 180, segmentWidths: [60, 110], available: 110) == .dotFold)
        // 有一段比一行还宽 ⇒ 退回改前
        #expect(WGDotFoldRules.branch(textWidth: 180, segmentWidths: [60, 110], available: 109) == .system)
        // 没有「 · 」的整句只有一段，放不下就是系统自己折
        #expect(WGDotFoldRules.branch(textWidth: 180, segmentWidths: [180], available: 120) == .system)
    }

    private func lines(_ v: some View, width: CGFloat, lineHeight: CGFloat) -> Int {
        Int((SmallFoldRows.height(v, width: width, narrow: false) / lineHeight).rounded())
    }

    @Test func aSegmentWiderThanTheLineFallsBackToTheSystemWrap() {
        // 小组件（小）一行约 20 个字：「24 days · +£1,286 vs last month」最宽一段「+£1,286 vs last month」21 个字放不下 ⇒ 改前的两行（不是「·」单独一行的三行）
        let text = "24 days · +£1,286 vs last month"
        let widest = STMeasure.width("+£1,286 vs last month", type)
        let narrow = widest - 6
        #expect(WGDotFoldRules.branch(textWidth: STMeasure.width(text, type),
                                      segmentWidths: WGDotFoldRules.segments(text).map { STMeasure.width($0, type) }, available: narrow) == .system)
        let fold = WGDotFold(text, type, color: .gray)
        let plain = STText(text, type, color: .gray)
        #expect(lines(fold, width: narrow, lineHeight: 15) == 2)
        #expect(SmallFoldRows.height(fold, width: narrow, narrow: false) == SmallFoldRows.height(plain, width: narrow, narrow: false))
        // 每一段都放得下 ⇒ 按「 · 」折：两行
        #expect(lines(fold, width: widest + 2, lineHeight: 15) == 2)
        // 一行放得下 ⇒ 一行
        #expect(lines(fold, width: STMeasure.width(text, type).rounded(.up) + 2, lineHeight: 15) == 1)
    }

    @Test func theLockScreenLineFallsBackWithItsOwnTwoLineLimit() {
        // 锁屏长条：「+HK$1,118 vs last month · power HK$286 left」窄到有一段放不下 ⇒ 改前的样子（带 `.lineLimit(2)`）
        let t9 = STType.mono(9, lh: 1.3)
        let text = "+HK$1,118 vs last month · power HK$286 left"
        let narrow = STMeasure.width("+HK$1,118 vs last month ·", t9) - 6
        let fold = WGDotFold(text, t9, color: .gray, fallbackLineLimit: 2)
        let old = STText(text, t9, color: .gray).lineLimit(2)
        #expect(SmallFoldRows.height(fold, width: narrow, narrow: false) == SmallFoldRows.height(old, width: narrow, narrow: false))
        // 放得下每一段 ⇒ 按「 · 」折：「+HK$1,118 vs last month ·」/「power HK$286 left」
        let ok = STMeasure.width("+HK$1,118 vs last month ·", t9) + 3
        #expect(WGDotFoldRules.branch(textWidth: STMeasure.width(text, t9),
                                      segmentWidths: WGDotFoldRules.segments(text).map { STMeasure.width($0, t9) }, available: ok) == .dotFold)
    }

    /// 辰已经换好的那几句在现在的尺寸下结果不变：每一段都放得下的，仍是按「 · 」折的两行（公开的宽就是单测里 69 / 70 / 71 用的）。
    @Test func theAlreadyFoldedSentencesStayFolded() {
        let cases: [(String, STType, CGFloat, Int)] = [
            ("Not closed · from 22:00", type, 100, 2),
            ("3 receipts · month £2,098", type, 118, 2),
            ("24 days · +£86 vs last month", type, 132, 2),
        ]
        for (text, t, w, n) in cases {
            let segs = WGDotFoldRules.segments(text).map { STMeasure.width($0, t) }
            #expect(WGDotFoldRules.branch(textWidth: STMeasure.width(text, t), segmentWidths: segs, available: w) == .dotFold, "\(text)")
            #expect(lines(WGDotFold(text, t, color: .gray), width: w, lineHeight: 15) == n, "\(text)")
        }
    }
}
