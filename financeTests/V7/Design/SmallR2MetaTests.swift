//
//  SmallR2MetaTests.swift
//  下一版 · 小屏 R2-2（设计答复，所有者已点头）：小票底那一行（`STReceipt` 的 meta）放不下时上下叠。
//
//  钉住纯函数 `STMetaRow.stacks(left:right:width:)`（叠不叠）与两个常量：
//  ① 左段理想宽 + 12 + 右段理想宽 ≤ 行宽 ⇒ 不叠（一行，左靠左、右靠右）；刚好等于也不叠；
//  ② 比行宽多一丁点 ⇒ 叠（上下两行、都靠左）；
//  ③ 设计给的几组实测宽（402 上小票内行宽 306、342 是另一档行宽）；
//  ④ 只有一段的行（另一段空串，理想宽只剩 0.008 的隐形尾巴）不叠 —— 哪怕那一段自己就比整行宽。
//  ⑤（R2-2b，设计 DA §3 R2 末条）：叠成两行后某一段自己还比行宽长，窄屏上只在「 · 」后折（`STReceiptMetaSegment`，W1；375 / 393 的小票行宽喂数）；
//     402 及更宽（`stNarrow` = false）逐点同原来（同一个 `STRich.plain(…).stType(…)`），放得下的行窄屏上也和原来一样高。
//  放得下那条路交给 `STFlexRow(gap: 0)` 逐点同原来是 SwiftUI 的事，这里只量高度，位置要 402 / 小屏实拍看。
//  跑法：bash scripts/v7/test.sh financeTests/V7/Design（一次只传一个套件，见 CLAUDE.md）
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 R2-2 · 小票底那一行放不下上下叠")
struct SmallR2MetaTests {

    private func stacks(_ left: CGFloat, _ right: CGFloat, in width: CGFloat) -> Bool {
        STMetaRow.stacks(left: left, right: right, width: width)
    }

    // MARK: 常量

    @Test func constantsMatchTheAnswer() {
        let gap: CGFloat = 12
        #expect(STMetaRow.minGap == gap)
        let empty: CGFloat = 1
        #expect(STMetaRow.emptyWidth == empty)
    }

    // MARK: 设计给的几组（行宽 306 / 342）

    @Test func leftTooWideStacksAt306() {
        // 269.3 + 12 + 153 = 434.3 > 306
        #expect(stacks(269.3, 153, in: 306) == true)
    }

    @Test func fitsOnOneLineAt306() {
        // 153 + 12 + 134.6 = 299.6 ≤ 306
        #expect(stacks(153, 134.6, in: 306) == false)
    }

    @Test func shortPairFitsAt306() {
        // 128.5 + 12 + 104.1 = 244.6 ≤ 306
        #expect(stacks(128.5, 104.1, in: 306) == false)
    }

    @Test func stacksAt342() {
        // 153 + 12 + 189.7 = 354.7 > 342
        #expect(stacks(153, 189.7, in: 342) == true)
    }

    // MARK: 边界

    @Test func exactlyEqualDoesNotStack() {
        // 150 + 12 + 144 = 306：刚好 = 放得下
        #expect(stacks(150, 144, in: 306) == false)
    }

    @Test func justOverStacks() {
        // 比 306 多 0.5 就叠
        #expect(stacks(150, 144.5, in: 306) == true)
    }

    @Test func gapIsPartOfTheTest() {
        // 左 + 右 = 300 ≤ 306 但 + 12 = 312 > 306 ⇒ 叠（原来 STFlexRow(gap: 0) 会让两段贴在一起）
        #expect(stacks(150, 150, in: 306) == true)
    }

    // MARK: 只有一段的行不受影响

    @Test func emptyRightNeverStacks() {
        // 本月第几次来那一段没有（right = ""）：理想宽只有 greedyTail 的 0.008；左段再长也不叠（照旧一行，自己折行）
        let tail: CGFloat = 0.008
        #expect(stacks(200, tail, in: 306) == false)
        #expect(stacks(400, tail, in: 306) == false)
    }

    @Test func emptyLeftNeverStacks() {
        let tail: CGFloat = 0.008
        #expect(stacks(tail, 200, in: 306) == false)
        #expect(stacks(tail, 400, in: 306) == false)
    }

    @Test func bothEmptyNeverStacks() {
        let tail: CGFloat = 0.008
        #expect(stacks(tail, tail, in: 306) == false)
    }

    // MARK: 判据只看行宽

    @Test func decisionDependsOnlyOnWidth() {
        // 同一对宽：行宽够 ⇒ 不叠，行宽不够 ⇒ 叠（iPad 那种宽行不叠，小屏窄行叠）
        #expect(stacks(269.3, 153, in: 500) == false)
        #expect(stacks(269.3, 153, in: 306) == true)
    }

    // MARK: R2-2b 叠开后一段自己还比一行宽：只在「 · 」后折（窄屏）

    private let metaStyle = STReceiptMetaSegment.style
    /// 一行高：mono 10 × 行高 1.6。
    private let metaLine: CGFloat = 16
    /// 一段很长的字（> 333）：「 · 」连起来的四小段，段内有空格。
    private let longLeft = "Visit no. 11 · Seal 5 of 23 this month · Printed Tue 11.24 22:00 · Day closed"
    private let rightPart = "Keeper"

    /// 小票里的行宽：页内容宽（375 / 393 带竖栏 297 / 315，不带竖栏 343 / 361）− 小票内边距 28。
    private let metaWidths: [CGFloat] = [269, 287, 315, 333]

    private func metaHeight(left: String, right: String, width: CGFloat, narrow: Bool, legacy: Bool = false) -> CGFloat {
        let st = metaStyle
        let row: AnyView
        if legacy {
            // 改前的写法：直接是 `STRich.plain(…).stType(…)`
            row = AnyView(STMetaRow {
                STRich.plain(left).stType(st).stMinContentWidth(STMeasure.minContent(left, st))
                STRich.plain(right).stType(st).stMinContentWidth(STMeasure.minContent(right, st))
            })
        } else {
            row = AnyView(STMetaRow {
                STReceiptMetaSegment(text: left).stMinContentWidth(STMeasure.minContent(left, st))
                STReceiptMetaSegment(text: right).stMinContentWidth(STMeasure.minContent(right, st))
            })
        }
        let v = row.frame(width: width).environment(\.stNarrow, narrow).environment(\.stEnglish, true)
        return UIHostingController(rootView: v).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    /// `STFold` 把一段排进 `width` 的行：行数、有没有硬放、每个断点是不是都在「 ·」之后。
    private func fold(_ text: String, width: CGFloat) -> (lines: Int, forced: Bool, onlyAfterDots: Bool) {
        let atoms = STFold.atoms(text)
        let widths = atoms.map { STMeasure.width($0.text, metaStyle) }
        let flow = STFold.flow(atoms: atoms, widths: widths, space: STMeasure.width(" ", metaStyle), maxWidth: width)
        let afterDots = flow.ranges.dropLast().allSatisfy { atoms[$0.upperBound - 1].text.hasSuffix(" ·") }
        return (flow.ranges.count, flow.forced, afterDots)
    }

    @Test(arguments: [269.0, 287.0, 315.0, 333.0])
    func overWideSegmentFoldsOnlyAfterTheDotsOnNarrow(_ width: Double) {
        let w = CGFloat(width)
        #expect(STMeasure.width(longLeft, metaStyle) > w)                    // 这一段自己比行宽长
        let f = fold(longLeft, width: w)
        #expect(f.onlyAfterDots)                                             // 每一处断点都在「 ·」之后
        #expect(f.forced == false)                                           // 没有哪一小段自己放不下
        // 叠开后：左段折成 f.lines 行 + 右段一行，每行 16
        let expected = CGFloat(f.lines + 1) * metaLine
        #expect(metaHeight(left: longLeft, right: rightPart, width: w, narrow: true) == expected)
    }

    @Test(arguments: [269.0, 287.0, 315.0, 333.0])
    func at402AndWiderItIsExactlyTheOldLayout(_ width: Double) {
        // stNarrow = false：和改前直接用 `STRich.plain(…)` 的写法逐点同（同样的高）
        let w = CGFloat(width)
        #expect(metaHeight(left: longLeft, right: rightPart, width: w, narrow: false)
                == metaHeight(left: longLeft, right: rightPart, width: w, narrow: false, legacy: true))
        // 放得下的一对也同
        #expect(metaHeight(left: "Visit no. 11", right: "Seal 5", width: w, narrow: false)
                == metaHeight(left: "Visit no. 11", right: "Seal 5", width: w, narrow: false, legacy: true))
    }

    @Test(arguments: [269.0, 287.0, 315.0, 333.0])
    func fittingRowsAreUnchangedOnNarrowToo(_ width: Double) {
        // 窄屏上，两段放得下（一行）/ 叠开后每段都放得下（两行）的行，和改前一样高
        let w = CGFloat(width)
        for (l, r) in [("Visit no. 11", "Seal 5"), ("15 days closed in a row", "23 seals this month"), ("GBP · in person · split 4", "Keeper online")] {
            #expect(metaHeight(left: l, right: r, width: w, narrow: true) == metaHeight(left: l, right: r, width: w, narrow: true, legacy: true))
        }
    }

    @Test func narrowSegmentKeepsTheOriginalSentenceForVoiceOver() {
        // 折开的那支读屏标签 = 原句（`STFoldLines` 合成一个元素、标签 = 原句；这里钉原子拼回来就是原句）
        let atoms = STFold.atoms(longLeft)
        let joined = atoms.enumerated().reduce("") { acc, e in acc + e.element.text + (e.element.gapAfter ? " " : "") }
        #expect(joined == longLeft)
    }
}
