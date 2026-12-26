//
//  SmallBlackBlockTests.swift
//  下一版 · 小屏 148 第一批（设计 DA §3，所有者已点头）：黑块 / 电力条：底行两段放不下上下叠（`STCapRow`，R2）、角标放不下掉到小标下面（`STBlackBlockKLayout`，K1）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallBlackBlockTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 黑块底行与角标", .v7Serial)
struct SmallBlackBlockTests {

    // MARK: K1 黑块角标

    @Test func kRowStacksOnlyWhenKPlusEightPlusBadgeIsWiderThanTheRow() {
        // 13 英：LIMIT SET 一行放得下 / 放不下
        #expect(STBlackBlockKLayout.stacks(k: 190, right: 70, width: 270) == false)     // 190 + 8 + 70 = 268
        #expect(STBlackBlockKLayout.stacks(k: 190, right: 73, width: 270) == true)      // 271 > 270
        // 没有角标（空视图）永远不叠
        #expect(STBlackBlockKLayout.stacks(k: 400, right: 0, width: 270) == false)
    }

    @Test func kRowConstantsMatchTheAnswer() {
        let eight: CGFloat = 8, six: CGFloat = 6
        #expect(STBlackBlockKLayout.minGap == eight)
        #expect(STBlackBlockKLayout.stackGap == six)
    }

    private func height<V: View>(_ v: V, width: CGFloat, narrow: Bool) -> CGFloat {
        let host = UIHostingController(rootView: v.frame(width: width).environment(\.stNarrow, narrow).environment(\.stEnglish, true))
        return host.sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    private let cap = STCapRow.style

    @Test func capRowStacksOnTwoLinesOnNarrowWhenTheTwoSegmentsDoNotFit() {
        let l = STStripPart("Left £318 / 1,200", bold: ["£318"])
        let r = STStripPart("6 days to go · per day £53", bold: ["£53"])
        let row = STCapRow(capL: l, capR: r, color: .gray, bold: .white, flexGap: 0)
        let lh: CGFloat = 15
        // 一行放得下的宽（402 宽的黑块里）：一行
        #expect(height(row, width: 520, narrow: true) == lh)
        // 窄（SE 黑块内宽 297 − 2 × 20 = 257）：两段 + 12 放不下 ⇒ 叠成两行，每段一行
        #expect(height(row, width: 257, narrow: true) == 2 * lh)
    }

    @Test func capRowAtNonNarrowKeepsTheOriginalFlexRowHeight() {
        // 402 及更宽（`stNarrow` = false）：原来的 `STFlexRow`，窄了照旧各自折行（不叠）
        let l = STStripPart("Left £318 / 1,200", bold: ["£318"])
        let r = STStripPart("6 days to go · per day £53", bold: ["£53"])
        let row = STCapRow(capL: l, capR: r, color: .gray, bold: .white, flexGap: 0)
        let old = UIHostingController(rootView: STFlexRow(gap: 0) {
            STRich.text(STRich.runs(l.text, bold: l.bold), boldColor: .white).stType(cap).stMinContentWidth(STMeasure.minContent(l.text, cap))
            STRich.text(STRich.runs(r.text, bold: r.bold), boldColor: .white).stType(cap).stMinContentWidth(STMeasure.minContent(r.text, cap))
        }.frame(width: 257).environment(\.stEnglish, true)).sizeThatFits(in: CGSize(width: 257, height: 10_000)).height
        #expect(height(row, width: 257, narrow: false) == old)
    }

    // MARK: 小屏第二轮收口 W9：放得下的时候和原来一个像素不差

    @Test func kRowOneLineAlignsTheTwoByTheirCenterGuides() {
        // 订阅页的角标（`PaywallBlockCorner`）上面垫了 14、自己把中线挪到标的中线上：小标要和标的中线对齐，不是和整个框的中央对齐
        let kH: CGFloat = 11, tagH: CGFloat = 17, pad: CGFloat = 14
        let rH = pad + tagH, rC = pad + tagH / 2
        let line = STBlackBlockKLayout.oneLine(kHeight: kH, kCenter: kH / 2, rHeight: rH, rCenter: rC)
        #expect(line.height == pad + tagH)
        #expect(line.rY == 0)
        // 小标的中线 = 标的中线
        #expect(abs((line.kY + kH / 2) - (line.rY + rC)) < 0.001)
        // 按各自的高对半放（原来的写法）会把小标放在整个框的中央，比标的中线高 7
        #expect(abs((rH - kH) / 2 + kH / 2 - rC) == pad / 2)
        // 没有垫的普通角标：两边中线都是自己高的一半，和原来的对半放一样
        let plain = STBlackBlockKLayout.oneLine(kHeight: 11, kCenter: 5.5, rHeight: 17, rCenter: 8.5)
        #expect(plain.height == 17)
        #expect(plain.kY == 3)
        #expect(plain.rY == 0)
        // 没有角标（空视图，高 0 中线 0）：整行就是小标一行
        let none = STBlackBlockKLayout.oneLine(kHeight: 11, kCenter: 5.5, rHeight: 0, rCenter: 0)
        #expect(none.height == 11)
        #expect(none.kY == 0)
    }

    @Test func sideRowsThatAllFitAreTheOriginalTextHeight() {
        // 大数右边的小字有「\n」隔开的几行：每一行都放得下，整段就是原来那一个 `Text`（mono 11 / 1.55 两行 34.5，不是每行各取整再相加的 35）
        let side = "a month · auto-renews\ncancel any time"
        let v = STBlackBlockSide(side: side, color: .gray)
        let old = height(v, width: 400, narrow: false)
        #expect(height(v, width: 400, narrow: true) == old)
        // 刚好放得下最宽那一行的宽（量出来：窄屏、不限宽时第一支的理想宽）也一样
        let need = UIHostingController(rootView: v.fixedSize().environment(\.stNarrow, true).environment(\.stEnglish, true))
            .sizeThatFits(in: CGSize(width: 2_000, height: 10_000)).width
        #expect(height(v, width: need + 1, narrow: true) == old)
        // 有一行放不下：改成一行一行各自折（比原来的两行高）
        #expect(height(v, width: need - 40, narrow: true) > old)
    }

    @Test func sideRowsThatFoldStackAtTheHeightOfOneTextWithTheSameLineCount() {
        // 11 英的黑块右边四行小字（「\n」隔开两段，每段自己折成两行）：窄屏上叠起来的高 = 一个四行的 `Text`（总行数 × 17.05 取整一次），
        // 不是每段各取整（34.5 + 34.5 = 69）再相加比它多 0.5 点
        let side = "31 days · 86 receipts · closed 31 / 31\nIncome £3,204 · to vault £300"
        let style = STType.mono(11, lh: 1.55)
        let four = height(STRich.plain("a\na\na\na").stType(style), width: 160, narrow: false)
        #expect(abs(height(STBlackBlockSide(side: side, color: .gray), width: 160, narrow: true) - four) < 0.001)
    }
}
