//
//  SmallKeeperDayCardTests.swift
//  下一版 · 小屏 148 第三批（设计 DA §3，D1 Q10 / Q11 / Q13，所有者已点头）：某一天的卡（黑卡右边最下面那行）：窄屏上只在「 · 」后折
//  纯函数部分按真实字体量宽（`SmallFoldRows.rows` = `STMeasure` 量宽 + `STFold.flow`）喂可用宽；聊天栏宽 = 屏宽 − 左边距 16 − 右边的频道条 62（375 → 297、393 → 315；
//  只在 393 上出的毛病按 393 的宽断言，D1 Q2）。排版部分（UIHostingController）：窄屏放得下 = 原来的高、放不下才变高；402 及更宽（`stNarrow` = false）小屏这一轮起也接折行件（`wideJudged: true`）：一行放得下 / 系统折得合规 / 判不准 = 原视图，一个像素不动（放得下的那条用像素比）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallKeeperDayCardTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 某一天的卡", .v7Serial)
struct SmallKeeperDayCardTests {

    private func rows(_ text: String, _ style: STType, blocks: [String] = [], in maxWidth: CGFloat, orphans: Bool = false) -> [String] {
        SmallFoldRows.rows(text, style, blocks: blocks, in: maxWidth, orphans: orphans)
    }

    private func height<V: View>(_ v: V, width: CGFloat, narrow: Bool = true, english: Bool = true) -> CGFloat {
        SmallFoldRows.height(v, width: width, narrow: narrow, english: english)
    }

    @Test func dayLineBreaksOnlyAtTheDot() {
        // 83 英黑卡「4 receipts · Coffee, Grocery, Food」（卡 297 − 26 − 70 − 12 = 189）
        let style = STType.sans(.medium, 12, lh: 1.45)
        #expect(rows("4 receipts · Coffee, Grocery, Food", style, in: 150) == ["4 receipts ·", "Coffee, Grocery, Food"])
        #expect(rows("4 receipts · Coffee, Grocery, Food", style, in: 189) == ["4 receipts ·", "Coffee, Grocery, Food"])
    }

    @Test func narrowFoldsTwoLinesAndWideScreensStayAsBefore() {
        let s = "4 receipts · Coffee, Grocery, Food"
        let style = STType.sans(.medium, 12, lh: 1.45)
        let one = height(KeeperDayLine(text: "x"), width: 400)
        let ideal = STMeasure.width(s, style)
        #expect(abs(height(KeeperDayLine(text: s), width: ideal + 6) - one) < 0.01)
        #expect(abs(height(KeeperDayLine(text: s), width: ideal - 40) - 2 * one) < 0.6)
        #expect(height(KeeperDayLine(text: s), width: ideal + 6, narrow: false) == one)
        // 505：宽屏放得下 = 原视图（像素一样）
        let w = ideal + 6
        let drawn = SmallFoldRows.render(KeeperDayLine(text: s), width: w, narrow: false)
        let plain = SmallFoldRows.render(STRich.plain(s).stType(style), width: w, narrow: false)
        #expect(drawn != nil && plain != nil && SmallFoldRows.diffPixels(drawn!, plain!) == 0)
    }
}
