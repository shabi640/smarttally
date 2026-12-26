//
//  SmallMergeRowTests.swift
//  下一版 · 小屏 148（设计 DA §3 点名表 30 合并，所有者已点头）：「A → B」是一组、箭头跟着 B 走：一行放不下 A 和「→ B」时上下排（A / 「→ B」），
//  「换一家」小钮跟在 B 右边（放得下同一行，放不下才再换一行）。A + 「→ B」放得下时断行和原来的逐个流式折行（`STFlexWrap`）一模一样。
//
//  钉住纯函数 `STMergeFlow.lines`（宽按 30 屏那几件：店牌 A / B、28 号箭头、「换一家」小钮；SE / iPhone 16 / 402 的内容宽 297 / 315 / 324）。
//  题 472 A（所有者 2026-12-08 19:44 UTC「都按推荐」）：402 上也绑 —— 30 中在 402 上「咖啡 →」/「吃饭 换一家」改成「咖啡」/「→ 吃饭 换一家」；30 英（A + 「→ B」一行放得下）一个像素不变。
//  402 的页内容宽 370（402 拍图量：30 中 A 约 181、B 约 163、钮约 48；30 英 A 约 147、B 约 174、钮约 55）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallMergeRowTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 合并行 A → B", .v7Serial)
struct SmallMergeRowTests {

    private let glued = [false, true, false, false]          // 箭头（下标 1）和后一个（B）绑在一起

    @Test func fitsOnOneRowThenTheButtonBelow() {
        // 402：A（120）+ 10 +「→ B」（28 + 10 + 120 = 158）= 288 ≤ 324；再加钮（60）放不下 ⇒ 钮在下一行（和原来 402 实拍一样）
        #expect(STMergeFlow.lines(widths: [120, 28, 120, 60], glued: glued, spacing: 10, maxWidth: 324) == [[0, 1, 2], [3]])
        // 同一串不绑（原来的写法）：行为一样
        #expect(STMergeFlow.lines(widths: [120, 28, 120, 60], glued: [false, false, false, false], spacing: 10, maxWidth: 324) == [[0, 1, 2], [3]])
    }

    @Test func stacksAandArrowBWithTheButtonNextToB() {
        // 375（297）：A + 10 +「→ B」= 288 ≤ 297 放得下 ⇒ 还是一行；A 再宽一点（130）放不下 ⇒ A /「→ B 换一家」
        #expect(STMergeFlow.lines(widths: [130, 28, 120, 60], glued: glued, spacing: 10, maxWidth: 297) == [[0], [1, 2, 3]])
    }

    @Test func theArrowNeverStrandsAtTheEndOfARow() {
        // 原来的写法：A + 箭头放得下、B 放不下 ⇒ 箭头孤零零留在第一行（毛病）；绑上之后箭头跟着 B 下去
        #expect(STMergeFlow.lines(widths: [130, 28, 140, 60], glued: [false, false, false, false], spacing: 10, maxWidth: 240) == [[0, 1], [2, 3]])
        #expect(STMergeFlow.lines(widths: [130, 28, 140, 60], glued: glued, spacing: 10, maxWidth: 240) == [[0], [1, 2], [3]])
        // 270：「→ B」（178）+ 钮（60）还放得下 ⇒ 钮跟在 B 右边
        #expect(STMergeFlow.lines(widths: [130, 28, 140, 60], glued: glued, spacing: 10, maxWidth: 270) == [[0], [1, 2, 3]])
    }

    @Test func the402ChineseRowNoLongerStrandsTheArrow() {
        // 402（内容宽 370）30 中：A（181）+ 10 + 箭头（28）= 219 放得下、B（163）放不下 ⇒ 原来箭头留在第一行末尾；绑上之后「咖啡」/「→ 吃饭 换一家」
        #expect(STMergeFlow.lines(widths: [181, 28, 163, 48], glued: [false, false, false, false], spacing: 10, maxWidth: 370) == [[0, 1], [2, 3]])
        #expect(STMergeFlow.lines(widths: [181, 28, 163, 48], glued: glued, spacing: 10, maxWidth: 370) == [[0], [1, 2, 3]])
    }

    @Test func the402EnglishRowIsUnchanged() {
        // 402 30 英：A（147）+ 箭头 + B（174）= 369 ≤ 370，一行放得下 ⇒ 绑不绑断行一样（钮在下一行）
        #expect(STMergeFlow.lines(widths: [147, 28, 174, 55], glued: glued, spacing: 10, maxWidth: 370)
                == STMergeFlow.lines(widths: [147, 28, 174, 55], glued: [false, false, false, false], spacing: 10, maxWidth: 370))
        #expect(STMergeFlow.lines(widths: [147, 28, 174, 55], glued: glued, spacing: 10, maxWidth: 370) == [[0, 1, 2], [3]])
    }

    @Test func aUnitWiderThanTheRowIsSplit() {
        // 「→ B」自己（28 + 10 + 150 = 188）比一行（170）宽：拆开，各走各的
        #expect(STMergeFlow.lines(widths: [100, 28, 150], glued: [false, true, false], spacing: 10, maxWidth: 170) == [[0, 1], [2]])
    }

    @Test func withoutATargetTheArrowGluesToTheButton() {
        #expect(STMergeFlow.lines(widths: [120, 28, 60], glued: [false, true, false], spacing: 10, maxWidth: 324) == [[0, 1, 2]])
    }
}
