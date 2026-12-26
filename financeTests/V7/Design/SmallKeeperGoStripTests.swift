//
//  SmallKeeperGoStripTests.swift
//  下一版 · 小屏 148 第三批（设计 DA §3，D1 Q10 / Q11 / Q13，所有者已点头）：去处条的小字：窄屏上只在「 · 」后折
//  纯函数部分按真实字体量宽（`SmallFoldRows.rows` = `STMeasure` 量宽 + `STFold.flow`）喂可用宽；聊天栏宽 = 屏宽 − 左边距 16 − 右边的频道条 62（375 → 297、393 → 315；
//  只在 393 上出的毛病按 393 的宽断言，D1 Q2）。排版部分（UIHostingController）：窄屏放得下 = 原来的高、放不下才变高；402 及更宽（`stNarrow` = false）小屏这一轮起也接折行件（`wideJudged: true`）：一行放得下 / 系统折得合规 / 判不准 = 原视图，一个像素不动（放得下的那条用像素比）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallKeeperGoStripTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 去处条小字", .v7Serial)
struct SmallKeeperGoStripTests {

    private func rows(_ text: String, _ style: STType, blocks: [String] = [], in maxWidth: CGFloat, orphans: Bool = false) -> [String] {
        SmallFoldRows.rows(text, style, blocks: blocks, in: maxWidth, orphans: orphans)
    }

    private func height<V: View>(_ v: V, width: CGFloat, narrow: Bool = true, english: Bool = true) -> CGFloat {
        SmallFoldRows.height(v, width: width, narrow: narrow, english: english)
    }

    @Test func goStripSubBreaksOnlyAtTheDot() {
        // 86 / 87 英（393）：去处条小字，卡 315 − 2 × 13 − 26 − 16 − 2 × 10 ≈ 227
        let style = STType.mono(9, lh: 1.5, em: 0.04)
        #expect(rows("already took you there · tap to go again", style, in: 190) == ["already took you there ·", "tap to go again"])
        #expect(rows("you have a sheet open · not interrupting", style, in: 175) == ["you have a sheet open ·", "not interrupting"])
    }

    @Test func narrowSubFoldsToTwoLinesAndWideScreensStayAsBefore() {
        let s = "already took you there · tap to go again"
        let one = height(KeeperGoStripSub(text: "x"), width: 400)
        let ideal = STMeasure.width(s, STType.mono(9, lh: 1.5, em: 0.04))
        // 一行放得下
        #expect(abs(height(KeeperGoStripSub(text: s), width: ideal + 6) - one) < 0.01)
        // 放不下：窄屏折成两行，「·」留在上一行行尾
        #expect(abs(height(KeeperGoStripSub(text: s), width: ideal - 40) - 2 * one) < 0.6)
        #expect(height(KeeperGoStripSub(text: s), width: ideal + 6, narrow: false) == one)
        // 505：宽屏放得下 = 原视图（像素一样）
        let w = ideal + 6
        let st = STType.mono(9, lh: 1.5, em: 0.04)
        let drawn = SmallFoldRows.render(KeeperGoStripSub(text: s), width: w, narrow: false)
        let plain = SmallFoldRows.render(STRich.plain(s).stType(st), width: w, narrow: false)
        #expect(drawn != nil && plain != nil && SmallFoldRows.diffPixels(drawn!, plain!) == 0)
    }
}
