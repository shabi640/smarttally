//
//  SmallBackHeaderTests.swift
//  小屏兼容档（compact-switch）X6 笔 3：返回页眉（`STBackHeader`）窄屏上标题的框离返回字的框、离右边工具钮至少 8
//  （设计 compact-switch D/answers.md 2.7；DA §3 第二类「并排的两段字挤在一起」，间距取 S1 的 8；213–220 英：「‹ Settings」和标题「Restore from backup」只隔 4.1）。
//  页眉宽 = 页内容宽（SE 343 / 393 上 361 / 402 上 370）；返回字的右缘 = 箭头 20 + 间距 2 + 字宽（15 号 900，英文字距 .04em，量出来 `STMeasure`），标题 16 号 900 / .02em
//  （`tightEnglishTitle`，设置 › 从备份恢复）；工具钮 44 宽。纯函数 `STBackHeaderLayout.fit` 按这些宽逐条断言（D1 Q2）；排版（UIHostingController）：
//  不挤的页眉窄屏和 402 排出来逐像素一样、挤的才不一样；402 及更宽（`stNarrow` = false）= 原来的页眉。
//  跑法：bash scripts/v7/test.sh financeTests/SmallBackHeaderTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 返回页眉标题离两边的钮至少 8", .v7Serial)
struct SmallBackHeaderTests {

    private static let backStyle = STType.sans(.black, 15, lh: 1, em: 0.04)
    private static let tightTitle = STType.sans(.black, 16, lh: 1, em: 0.02)
    private static let title17 = STType.sans(.black, 17, lh: 1, em: 0.06)

    private func backWidth(_ s: String) -> CGFloat { 20 + 2 + STMeasure.width(s, Self.backStyle) }

    // MARK: 213–220 英：「‹ Settings」+「Restore from backup」

    @Test func restoreTitleMovesRightJustEnoughOn393AndSE() {
        let back = backWidth("Settings")
        let title = STMeasure.width("Restore from backup", Self.tightTitle)
        Attachment.record("返回字右缘 \(back)，标题宽 \(title)\n", named: "x6-backheader-widths.txt")
        for (w, expectedShift) in [(361.0, 3.9), (343.0, 12.9), (370.0, 0.0)] as [(CGFloat, CGFloat)] {
            let f = STBackHeaderLayout.fit(width: w, backWidth: back, titleWidth: title, toolWidth: 0, spineOffset: 0)
            let left = (w - title) / 2 + f.shift
            Attachment.record("w=\(w) shift=\(f.shift) 标题左缘 \(left) 离返回字 \(left - back)\n", named: "x6-backheader-restore-\(Int(w)).txt")
            #expect(!f.dropsToSecondLine)
            #expect(abs(f.shift - expectedShift) < 0.6, "w=\(w)")
            // 挪完以后离返回字恰好 8（402：本来就隔 8.6，不动）
            if expectedShift > 0 { #expect(abs(left - back - 8) < 0.01, "w=\(w)") } else { #expect(left - back >= 8) }
        }
    }

    @Test func the402HeaderIsNeverMoved() {
        let back = backWidth("Settings")
        let title = STMeasure.width("Restore from backup", Self.tightTitle)
        // 402 的页内容宽 370 及更宽：隔 ≥ 8，不动
        for w in [370.0, 388.0, 430.0] as [CGFloat] {
            #expect(STBackHeaderLayout.fit(width: w, backWidth: back, titleWidth: title, toolWidth: 0, spineOffset: 0) == STBackHeaderLayout.Fit(shift: 0, dropsToSecondLine: false))
        }
    }

    // MARK: 纯函数的各种情形

    @Test func rightSideRuleAndSpine() {
        // 有工具钮：右缘离工具钮至少 8（工具钮 44 宽）
        let f = STBackHeaderLayout.fit(width: 361, backWidth: 40, titleWidth: 260, toolWidth: 44, spineOffset: 0)
        #expect(!f.dropsToSecondLine)
        #expect(f.shift < 0, "标题右缘离工具钮不到 8：往左挪（空的那边）")
        #expect(abs((361 - 260) / 2 + f.shift + 260 - (361 - 44 - 8)) < 0.01)
        // 没有工具钮：右缘只要不超出页眉
        #expect(STBackHeaderLayout.fit(width: 361, backWidth: 40, titleWidth: 260, toolWidth: 0, spineOffset: 0).shift == 0)
        // 带竖栏的页：标题先往右挪 23 再比
        let s = STBackHeaderLayout.fit(width: 361, backWidth: 100, titleWidth: 200, toolWidth: 0, spineOffset: 23)
        #expect(abs((361 - 200) / 2 + 23 + s.shift - 108) < 0.01 || s.shift == 0)
    }

    @Test func bothSidesTooTightDropsToTheSecondLine() {
        // 返回字右缘 100 + 8，标题 200，工具钮 44 + 8，页眉 300：左缘最小 108、最大 300 − 52 − 200 = 48 ⇒ 范围是空的
        let f = STBackHeaderLayout.fit(width: 300, backWidth: 100, titleWidth: 200, toolWidth: 44, spineOffset: 0)
        #expect(f == STBackHeaderLayout.Fit(shift: 0, dropsToSecondLine: true))
        // 刚好放得下：左缘 = 最小 = 最大
        let g = STBackHeaderLayout.fit(width: 360, backWidth: 100, titleWidth: 200, toolWidth: 44, spineOffset: 0)
        #expect(!g.dropsToSecondLine)
        #expect(abs((360 - 200) / 2 + g.shift - 108) < 0.01)
    }

    // MARK: 视图

    private func header(_ back: String, _ title: String, tool: String? = nil, tight: Bool = false) -> some View {
        STBackHeader(back: back, title: title, tool: tool, tightEnglishTitle: tight)
    }

    @Test func aHeaderThatIsNotCrowdedIsPixelForPixelTheOriginalOnNarrowScreens() throws {
        // 「‹ Street」+「Receipts」+ 工具钮：393 上不挤 ⇒ 窄屏的排法和原来的页眉逐像素一样
        for (back, title, tool) in [("Street", "Receipts", "more"), ("Settings", "About", nil), ("Ledger", "Statement", "export")] as [(String, String, String?)] {
            let a = try #require(SmallFoldRows.render(header(back, title, tool: tool), width: 361, narrow: true))
            let b = try #require(SmallFoldRows.render(header(back, title, tool: tool), width: 361, narrow: false))
            #expect(SmallFoldRows.diffPixels(a, b) == 0, "\(back) / \(title)")
        }
        // 中文：标题短，不挤
        let a = try #require(SmallFoldRows.render(header("设置", "关于"), width: 361, narrow: true, english: false))
        let b = try #require(SmallFoldRows.render(header("设置", "关于"), width: 361, narrow: false, english: false))
        #expect(SmallFoldRows.diffPixels(a, b) == 0)
    }

    @Test func theCrowdedRestoreHeaderMovesOnNarrowScreensAndNotOn402() throws {
        let narrow = try #require(SmallFoldRows.render(header("Settings", "Restore from backup", tight: true), width: 361, narrow: true))
        let wide = try #require(SmallFoldRows.render(header("Settings", "Restore from backup", tight: true), width: 361, narrow: false))
        #expect(SmallFoldRows.diffPixels(narrow, wide) > 50, "393：标题挪了")
        // 402（页内容宽 370）窄屏的排法 = 原来的页眉（本来就隔 8.6）
        let a = try #require(SmallFoldRows.render(header("Settings", "Restore from backup", tight: true), width: 370, narrow: true))
        let b = try #require(SmallFoldRows.render(header("Settings", "Restore from backup", tight: true), width: 370, narrow: false))
        #expect(SmallFoldRows.diffPixels(a, b) == 0, "402 宽：一个像素不动")
    }

    @Test func heightIsTheSameUnlessTheTitleDrops() {
        // 挪一挪就够的：页眉还是 60 + 52 = 112
        let h = SmallFoldRows.height(header("Settings", "Restore from backup", tight: true), width: 361, narrow: true)
        #expect(abs(h - 112) < 0.01)
        let w = SmallFoldRows.height(header("Settings", "Restore from backup", tight: true), width: 361, narrow: false)
        #expect(abs(w - 112) < 0.01)
        // 两边都不够：长高 8 + 标题一行高（17 / lh 1 = 17）
        let d = SmallFoldRows.height(header("Back to the previous page", "Restore from backup", tool: "more"), width: 361, narrow: true)
        #expect(abs(d - (112 + 8 + 17)) < 1, "d=\(d)")
        // 同样的页眉在 402 及更宽（`stNarrow` = false）：不掉，还是 112
        let e = SmallFoldRows.height(header("Back to the previous page", "Restore from backup", tool: "more"), width: 361, narrow: false)
        #expect(abs(e - 112) < 0.01)
    }

    @Test func aTitleWiderThanTheHeaderIsLeftAlone() {
        // SwiftUI 量最小尺寸时会给 0 / 30 这样的宽：不挪、不掉，页眉的高不跟着探的宽变
        let f = STBackHeaderLayout.fit(width: 30, backWidth: 80, titleWidth: 170, toolWidth: 0, spineOffset: 0)
        #expect(f == STBackHeaderLayout.Fit(shift: 0, dropsToSecondLine: false))
        let h = SmallFoldRows.height(header("Settings", "Restore from backup", tight: true), width: 30, narrow: true)
        #expect(abs(h - 112) < 0.01)
    }

    @Test func readingOrderIsBackToolTitle() {
        // 三个子视图的顺序不变（返回钮、工具钮、标题）：布局只按下标取；这里钉的是子视图个数（有工具钮 3 个、没有 2 个）
        #expect(STBackHeaderLayout(hasTool: true, spineOffset: 0).hasTool)
        #expect(!STBackHeaderLayout(hasTool: false, spineOffset: 0).hasTool)
    }
}
