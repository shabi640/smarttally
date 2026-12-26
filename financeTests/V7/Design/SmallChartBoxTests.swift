//
//  SmallChartBoxTests.swift
//  下一版 · 小屏 1.11（设计 DA §5 51 英 + §4 #12 / §3 R2，所有者已点头）：图表框头上两段并排放不下（左 + 12 + 右 > 行宽）⇒ 上下两行都靠左、左段在上；
//  叠开后某一段自己比一行宽，只在「 · 」处折（W1）。判法和小票底那一行（R2-2）是同一个 `STMetaRow`，两段之间的空做成参数 `gap`。
//
//  钉住：
//  ① `STMetaRow.stacks(left:right:width:gap:)`：默认 gap = 12（小票底那一行的老判据一点没变），图表框也是 12；gap 当参数时按它算；
//  ② 图表框实际排版（UIHostingController 里按 SwiftUI 量的宽量高；页内容宽 402 → 324、393 → 315、375 → 297，框里字宽 = 内容宽 − 34）：
//     两段放得下 = 一行高（原来的 `STFlexRow`，没变）；放不下 = 两段各占自己的行（叠）；叠开后右段还比一行宽 = 在「 · 」处折成两行。
//  跑法：bash scripts/v7/test.sh financeTests/SmallChartBoxTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 图表框头两段叠", .v7Serial)
struct SmallChartBoxTests {

    private let h = STType.mono(9, bold: true, lh: 1, em: 0.18, upper: true)

    // MARK: 判法（STMetaRow）

    @Test func defaultGapIsStill12() {
        let gap: CGFloat = 12
        #expect(STMetaRow.minGap == gap)
        // 默认参数 = 12：和只传三个参数的老调用一样
        #expect(STMetaRow.stacks(left: 150, right: 144, width: 306) == false)
        #expect(STMetaRow.stacks(left: 150, right: 144, width: 306, gap: 12) == false)
        #expect(STMetaRow.stacks(left: 150, right: 150, width: 306) == true)
    }

    @Test func gapIsAParameter() {
        // 左 + 右 = 270，宽 280：gap 8 放得下（278 ≤ 280），gap 12 放不下（282 > 280）
        #expect(STMetaRow.stacks(left: 130, right: 140, width: 280, gap: 8) == false)
        #expect(STMetaRow.stacks(left: 130, right: 140, width: 280, gap: 12) == true)
    }

    // MARK: 实际排版

    // 框里字宽 = 页内容宽 − 34：402 → 290，393 → 281，375 → 263
    private let w402: CGFloat = 324, w393: CGFloat = 315, w375: CGFloat = 297

    private func height<V: View>(_ view: V, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    private func box(_ title: String, _ right: String?, width: CGFloat, narrow: Bool) -> CGFloat {
        let v = STChartBox(title: title, right: right) { Color.clear.frame(height: 10) }
            .frame(width: width)
            .environment(\.stEnglish, true)
            .environment(\.stNarrow, narrow)
        return height(v, width: width)
    }

    private var line: CGFloat { height(Text(verbatim: "X").stType(h).lineLimit(1), width: 100) }

    @Test(arguments: [324.0, 315.0])
    func twoShortSegmentsStayOnOneRowOnWideEnough(_ width: Double) {
        // 「SPENT PER MONTH · £」19 个字 + 「BLACK = FULL MONTH」18 个字（+ 12）≈ 259（271）≤ 290 / 281
        let narrow = width < 324                      // 324 = 402 宽的页内容宽；更窄的当窄屏排
        let one = box("Spent per month · £", nil, width: CGFloat(width), narrow: narrow)
        #expect(box("Spent per month · £", "Black = full month", width: CGFloat(width), narrow: narrow) == one)
    }

    @Test func theSamePairStacksOn375() {
        // 同一对在 375（框里字宽 263）：左 + 12 + 右 ≈ 271 放不下 ⇒ 上下两行
        let one = box("Spent per month · £", nil, width: w375, narrow: true)
        let stacked = box("Spent per month · £", "Black = full month", width: w375, narrow: true)
        #expect(abs(stacked - (one + line)) < 0.01)
    }

    @Test func at402OnlyAPairThatTheFlexRowWouldSqueezeStacks() {
        // 402 及更宽只认「真坏了」（D1 Q6）：两段加起来放得下（哪怕两段之间不到 12）= 原来的一行；窄屏才要 12
        // 「SPENT PER MONTH · £」+「BLACK = FULL MONTH OK」≈ 280（框里字宽 290）：不到 12 的空，402 上一行
        let one = box("Spent per month · £", nil, width: w402, narrow: false)
        #expect(box("Spent per month · £", "Black = full month ok", width: w402, narrow: false) == one)
        // 同一对、同一宽，当窄屏排（要留 12）就叠
        let stacked = box("Spent per month · £", "Black = full month ok", width: w402, narrow: true)
        #expect(abs(stacked - (one + line)) < 0.01)
    }

    @Test(arguments: [324.0, 315.0, 297.0])
    func longRightSegmentStacksAndFoldsAtTheDot(_ width: Double) {
        // 51 英：右段「BLACK = FULL MONTH · STRIPES = IN PROGRESS」一行放不下 ⇒ 叠开，右段在「 · 」处折成两行：共 1 + 2 行（402 上也是）
        let narrow = width < 324
        let one = box("Spent per month · £", nil, width: CGFloat(width), narrow: narrow)
        let long = box("Spent per month · £", "Black = full month · stripes = in progress", width: CGFloat(width), narrow: narrow)
        #expect(abs(long - (one + 2 * line)) < 0.01)
    }
}
