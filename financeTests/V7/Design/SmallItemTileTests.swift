//
//  SmallItemTileTests.swift
//  下一版 · 小屏 148（设计 DA §3 W1 / 点名表 22 摆件，所有者已点头）：目录小格下面那行小字（`how`）窄屏一行放不下只在「 · 」后折（「Aug ·」/「fully lit」），
//  「2 / 4」这种「数 / 数」一段不拆（「Lights 2 /」/「4」→「Lights」/「2 / 4」）。
//  题 472 A（所有者 2026-12-08 19:44 UTC「都按推荐」）：402 上「Up now」六格的「Lights 2 / 4」也要改；505：折行点对所有宽都接（不再有 `foldsOnWide` 那道门），
//  402 上一行放得下 / 系统折得合规的仍是原视图（见最后一条）。
//
//  钉住：① `STItemTileHow.blocks` 找出「数 / 数」；② 按小格里字的可用宽喂数（假量法：mono 7 / 7.5 号每个字符约 4.4 / 4.7，一个空格同宽）断言折法；
//  ③ 实际排版：窄屏（SE 小格里字宽约 52）折两行、「fully lit」不拆。
//  跑法：bash scripts/v7/test.sh financeTests/SmallItemTileTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 目录小格小字折行", .v7Serial)
struct SmallItemTileTests {

    @Test func fractionIsOneBlock() {
        #expect(STItemTileHow.blocks("Lights 2 / 4") == ["2 / 4"])
        #expect(STItemTileHow.blocks("灯串 2 / 4") == ["2 / 4"])
        #expect(STItemTileHow.blocks("Nov · 2 / 4 · up") == ["2 / 4"])
        #expect(STItemTileHow.blocks("£318 / 1,200") == ["£318 / 1,200"])
        #expect(STItemTileHow.blocks("Gas lamp").isEmpty)
        #expect(STItemTileHow.blocks("Aug · fully lit").isEmpty)
    }

    @Test func the402SlotKeepsTheFractionWholeAndTheChineseOneStaysOnOneLine() {
        // 402：页内容宽 370、六格 gap 6 ⇒ 每格 (370 − 5 × 6) / 6 = 56.7，减左右内边距 4 + 4 = 48.7 是字能用的宽。真字体量（mono 7、粗体 = 挂着的格）
        let style = STType.mono(7, bold: true, lh: 1.3, em: 0.02)
        let page: CGFloat = 370, gap: CGFloat = 6, pad: CGFloat = 8
        let avail: CGFloat = (page - 5 * gap) / 6 - pad
        let space = STMeasure.width(" ", style)
        func rows(_ text: String, blocks: [String]) -> [String] {
            let atoms = STFold.atoms(text, blocks: blocks)
            let f = STFold.flow(atoms: atoms, widths: atoms.map { STMeasure.width($0.text, style) }, space: space, maxWidth: avail)
            return f.ranges.map { r in r.map { atoms[$0].text + (atoms[$0].gapAfter && $0 < r.upperBound - 1 ? " " : "") }.joined() }
        }
        // 22 英：不带块（原来的写法）断在「2 /」后面，带块「2 / 4」一起下去
        #expect(rows("Lights 2 / 4", blocks: []) == ["Lights 2 /", "4"])
        #expect(rows("Lights 2 / 4", blocks: STItemTileHow.blocks("Lights 2 / 4")) == ["Lights", "2 / 4"])
        // 22 中：一行放得下，不折（`STFoldText` 的第一支 = 原来的 `Text`）
        #expect(rows("灯串 2 / 4", blocks: STItemTileHow.blocks("灯串 2 / 4")).count == 1)
    }

    // MARK: 假量法

    private let char: CGFloat = 4.6
    private func width(_ s: String) -> CGFloat { CGFloat(s.count) * char }
    private func rows(_ text: String, in maxWidth: CGFloat) -> [String] {
        let blocks = STItemTileHow.blocks(text)
        let atoms = STFold.atoms(text, blocks: blocks)
        let f = STFold.flow(atoms: atoms, widths: atoms.map { width($0.text) }, space: char, maxWidth: maxWidth)
        return f.ranges.map { r in r.map { i in atoms[i].text + (i < r.upperBound - 1 && atoms[i].gapAfter ? " " : "") }.joined() }
    }

    @Test func fractionStaysTogether() {
        // 22 英上面「Up now」六格（SE：格子 44.5，字宽约 36）：「Lights 2 /」/「4」→「Lights」/「2 / 4」
        #expect(rows("Lights 2 / 4", in: 36) == ["Lights", "2 / 4"])
        // 同一串不带块（原来的写法）会断在「2 /」后面：这正是要修的
        let atoms = STFold.atoms("Lights 2 / 4")
        let old = STFold.flow(atoms: atoms, widths: atoms.map { width($0.text) }, space: char, maxWidth: 52).ranges
        #expect(old.count == 2 && old[1].count == 1)
    }

    @Test func dotKeepsTheNextSegmentWhole() {
        // 22 英「Bunting」小格（SE，字宽约 52）：「Aug · fully / lit」→「Aug ·」/「fully lit」
        #expect(rows("Aug · fully lit", in: 52) == ["Aug ·", "fully lit"])
        // 一行放得下的不折
        #expect(rows("Aug · fully lit", in: 80) == ["Aug · fully lit"])
    }

    // MARK: 实际排版

    private func height<V: View>(_ view: V, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    private func how(_ s: String, width: CGFloat, narrow: Bool) -> CGFloat {
        let v = STItemTileHow(how: s, bold: false, slot: false)
            .multilineTextAlignment(.center)
            .frame(width: width)
            .environment(\.stNarrow, narrow)
        return height(v, width: width)
    }

    @Test func narrowAndWideBothFoldAtTheDotAndAFittingLineIsTheOriginal() {
        let line = how("Aug", width: 200, narrow: true)                       // 一行高
        let style = STType.mono(7.5, lh: 1.3, em: 0.02)
        // 两行的高 = 系统自己排的两行 `Text`（两行整段向上取整到像素一次，行盒高 9.75 不是整像素：不是一行高 × 2；小屏第二轮收口 W9）
        let two = height(Text(verbatim: "a\na").stType(style), width: 200)
        let ideal = STMeasure.width("Aug · fully lit", style)
        #expect(abs(how("Aug · fully lit", width: ideal + 1, narrow: true) - line) < 0.01)
        #expect(abs(how("Aug · fully lit", width: ideal - 6, narrow: true) - two) < 0.01)
        // 505：宽屏（402 及更宽）也走折行件 —— 一行放得下 = 原视图（一行高），放不下 = 只在「 · 」后折
        #expect(abs(how("Aug · fully lit", width: ideal + 1, narrow: false) - line) < 0.01)
        #expect(abs(how("Aug · fully lit", width: ideal - 6, narrow: false) - two) < 0.01)
    }
}
