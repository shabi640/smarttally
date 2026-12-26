//
//  SmallHelpTitleTests.swift
//  下一版 · 小屏 148 第三批（设计 DA §3，D1 Q10 / Q11 / Q13，所有者已点头）：说明页大标题：窄屏上带连字符的词不在连字符处断（W3，D1 Q13）
//  纯函数部分按真实字体量宽（`SmallFoldRows.rows` = `STMeasure` 量宽 + `STFold.flow`）喂可用宽；聊天栏宽 = 屏宽 − 左边距 16 − 右边的频道条 62（375 → 297、393 → 315；
//  只在 393 上出的毛病按 393 的宽断言，D1 Q2）。排版部分（UIHostingController）：窄屏放得下 = 原来的高、放不下才变高；402 及更宽（`stNarrow` = false）原来的视图不动。
//  跑法：bash scripts/v7/test.sh financeTests/SmallHelpTitleTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 说明页大标题", .v7Serial)
struct SmallHelpTitleTests {

    private func rows(_ text: String, _ style: STType, blocks: [String] = [], in maxWidth: CGFloat, orphans: Bool = false) -> [String] {
        SmallFoldRows.rows(text, style, blocks: blocks, in: maxWidth, orphans: orphans)
    }

    private func height<V: View>(_ v: V, width: CGFloat, narrow: Bool = true, english: Bool = true) -> CGFloat {
        SmallFoldRows.height(v, width: width, narrow: narrow, english: english)
    }

    @Test func helpTitleKeepsTheHyphenatedWordWhole() {
        // 89 英（393：页宽 361）
        let style = STType.sans(.black, 26, lh: 1.2)
        let t = "Which day does a late-night receipt count for"
        let lines = rows(t, style, in: 361, orphans: true)
        #expect(lines.allSatisfy { !$0.hasSuffix("late-") })
        #expect(lines.joined(separator: " ").contains("late-night"))
        #expect(STFold.hasInnerHyphen("late-night"))
    }

    @Test func hyphenTakesOverOnlyWhenTheTitleDoesNotFit() {
        let t = "Which day does a late-night receipt count for"
        let style = STType.sans(.black, 26, lh: 1.2)
        let ideal = STMeasure.width(t, style)
        let one = height(HelpPageTitle(title: "x"), width: 500)
        // 一行放得下 = 一行；放不下（带连字符的词，系统会在连字符后面断）= 接管、至少两行
        #expect(abs(height(HelpPageTitle(title: t), width: ideal + 6) - one) < 0.01)
        #expect(height(HelpPageTitle(title: t), width: 361) >= 2 * one - 0.6)
        #expect(height(HelpPageTitle(title: t), width: ideal + 6, narrow: false) == one)
    }
}
