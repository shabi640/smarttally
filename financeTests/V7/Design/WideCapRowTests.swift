//
//  WideCapRowTests.swift
//  下一版 · 小屏（辰补）：402 及更宽的屏上，黑块 / 电力条底行（`STCapRow`）、大数右边小字（`STBlackBlockSide`）、街口牌子（`STPlaque`）、
//  聊天回执小条的标题 / 小字、纸条正文、橙字提示、同意卡里的「数字 + 单位」，按「四条口径」判要不要换成窄屏那一份：
//   ① 一行放得下 → 原样；② 放不下但折得合规矩（判不准也算）→ 原样；③ 折坏了、按规矩排不多占行 → 换；④ 折坏了、按规矩排要多占一行 → 原样。
//  句子来自任务书和所有者的清单；宽按 402 的真实可用宽：街口那一屏（右边有一条频道栏）黑块内宽 ≈ 284、牌子内宽 ≈ 300；别的页黑块内宽 ≈ 330、牌子内宽 ≈ 346。
//  「走哪一条」靠逐像素比：宽屏画出来 = 原来的 `STFlexRow` / 裸 `Text`（原样）还是 = 窄屏那一份（换）。
//  跑法：bash scripts/v7/test.sh financeTests/WideCapRowTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("402 上的底行 / 右边小字 / 牌子（辰补）", .v7Serial)
struct WideCapRowTests {

    enum Branch: Equatable { case original, stacked, same, other }

    private let cap = STCapRow.style
    private static let tabW: CGFloat = 284
    private static let fullW: CGFloat = 330

    // MARK: 底行

    private func capRow(_ l: String, _ r: String, gap: CGFloat = 10) -> STCapRow {
        STCapRow(capL: STStripPart(l), capR: STStripPart(r), color: .gray, bold: .white, flexGap: gap)
    }

    private func capOriginal(_ l: String, _ r: String, gap: CGFloat = 10) -> some View {
        STFlexRow(gap: gap) {
            STRich.plain(l).stType(cap).foregroundStyle(Color.gray).stMinContentWidth(STMeasure.minContent(l, cap))
            STRich.plain(r).stType(cap).foregroundStyle(Color.gray).stMinContentWidth(STMeasure.minContent(r, cap))
        }
    }

    private func capBranch(_ l: String, _ r: String, width w: CGFloat, gap: CGFloat = 10) throws -> Branch {
        let wide = try #require(SmallFoldRows.render(capRow(l, r, gap: gap), width: w, narrow: false))
        let o = try #require(SmallFoldRows.render(capOriginal(l, r, gap: gap), width: w, narrow: false))
        let s = try #require(SmallFoldRows.render(capRow(l, r, gap: gap), width: w, narrow: true))
        let isO = SmallFoldRows.diffPixels(wide, o) == 0, isS = SmallFoldRows.diffPixels(wide, s) == 0
        if isO && isS { return .same }
        return isO ? .original : (isS ? .stacked : .other)
    }

    /// 任务书点名的、402 上折坏了的底行：英文原句。
    private static let broken: [(id: String, l: String, r: String)] = [
        ("01", "This month £2,098 · +£86 vs last month", "Closed 21 / 23 days"),
        ("20", "I owe £300 · 1 IOU", "Got back £0 · repaid £200 this month"),
        ("25", "This street: 5 days · ¥58,900 · 23 receipts", "≈ £285"),
        ("26", "Out at 08:12 · last stop 14:03", "Coordinates stay on this phone"),
        ("51", "Most Sep £2,490 · least Aug £1,870", "Nov to date £2,098"),
        ("72", "Smart Tally · Street · Close up", "Your books stay on your phone"),
    ]

    @Test func brokenCapRowsAreStackedAtTheRealWidths() throws {
        for (id, l, r) in Self.broken {
            for w in [Self.tabW, Self.fullW] {
                let b = try capBranch(l, r, width: w)
                #expect(b == .stacked, "\(id) 英 @\(w)：\(b)")
            }
        }
    }

    @Test func stackedRowsAreTheRuleRows() {
        let m: (String) -> CGFloat = { STMeasure.width($0, STCapRow.style) }
        func rows(_ s: String, _ w: CGFloat) -> [String] { STFold.ruleLines(s, width: w, measure: m) }
        // 01 英：左段一行放得下，右段一行放得下 ⇒ 叠开两行（现在两行）
        #expect(rows("This month £2,098 · +£86 vs last month", Self.tabW) == ["This month £2,098 · +£86 vs last month"])
        #expect(rows("Closed 21 / 23 days", Self.tabW) == ["Closed 21 / 23 days"])
        // 25 英：左段在 284 里放得下一行（现在折成「… · 23 / receipts」「≈ / £285」三行）
        #expect(rows("This street: 5 days · ¥58,900 · 23 receipts", Self.tabW) == ["This street: 5 days · ¥58,900 · 23 receipts"])
        // 叠开后某一段自己还超一行：只在「 · 」后折（这里窄到 200）
        #expect(rows("This month £2,098 · +£86 vs last month", 200) == ["This month £2,098 ·", "+£86 vs last month"])
    }

    @Test func fittingOnOneLineIsTheOriginal() throws {
        // ① 一行放得下：和原来的 STFlexRow 逐像素相同
        let l = "Left £318 / 1,200", r = "6 days to go · per day £53"
        let wide = try #require(SmallFoldRows.render(capRow(l, r), width: 520, narrow: false))
        let o = try #require(SmallFoldRows.render(capOriginal(l, r), width: 520, narrow: false))
        #expect(SmallFoldRows.diffPixels(wide, o) == 0)
    }

    @Test func compliantOrCostlyWrapsStayTheOriginal() throws {
        // 57 英：左段是一整句话（不带「 · 」），右边一小句 —— 现在折得合规，或叠起来要多一行（② / ④）：和原来逐像素相同
        let l57 = "No rule? The Keeper guesses from the name; move it and it learns", r57 = "merge shops, rules move too"
        // 65 / 67 英：各段带「 · 」，折在「 · 」后 / 叠开要多一行
        let l65 = "Food £612 · Travel £488 · Shopping £420 · Subs £322", r65 = "4 months to go · last year £3,960"
        let l67 = "Next to expire · Washing machine · 51 days", r67 = "2 expired · below"
        // 这三屏黑块里没有右边的频道栏：内宽 330
        for (id, l, r) in [("57", l57, r57), ("65", l65, r65), ("67", l67, r67)] {
            let b = try capBranch(l, r, width: Self.fullW)
            #expect(b == .original || b == .same, "\(id) 英 @\(Self.fullW)：\(b)")
        }
    }

    @Test func narrowCapRowIsUntouched() throws {
        // 窄屏那一支一个字不动：和原来的 STMetaRow + STFoldText 逐像素相同
        let l = "This month £2,098 · +£86 vs last month", r = "Closed 21 / 23 days"
        for w in [257.0, 284] {
            let now = try #require(SmallFoldRows.render(capRow(l, r), width: w, narrow: true))
            let ref = try #require(SmallFoldRows.render(
                STMetaRow(gap: STMetaRow.minGap, flexGap: 10) {
                    STFoldText(l, style: STCapRow.style, original: STRich.plain(l).stType(STCapRow.style)).foregroundStyle(Color.gray)
                        .stMinContentWidth(STMeasure.minContent(l, STCapRow.style))
                    STFoldText(r, style: STCapRow.style, original: STRich.plain(r).stType(STCapRow.style)).foregroundStyle(Color.gray)
                        .stMinContentWidth(STMeasure.minContent(r, STCapRow.style))
                }, width: w, narrow: true))
            #expect(SmallFoldRows.diffPixels(now, ref) == 0)
        }
    }

    // MARK: 判据（纯函数）

    private func seg(_ text: String, base: CGFloat, minContent: CGFloat? = nil, system: @escaping (CGFloat) -> (Int, CGFloat)) -> STFold.WideSeg {
        let atoms = STFold.atoms(text)
        let style = STCapRow.style
        return STFold.WideSeg(base: base, minContent: minContent ?? STMeasure.minContent(text, style), atoms: atoms,
                              atomWidths: atoms.map { STMeasure.width($0.text, style) },
                              space: STMeasure.width("a a", style) - 2 * STMeasure.width("a", style), dot: STMeasure.width("·", style),
                              hyphenCuts: STFold.hyphenCuts(atoms: atoms) { STMeasure.width($0, style) },
                              system: { w in let r = system(w); return (lines: r.0, width: r.1) })
    }

    /// 用 STFold 自己的系统折行模拟当「系统实际折出来的」。
    private func simulated(_ text: String) -> (CGFloat) -> (Int, CGFloat) {
        let style = STCapRow.style
        let atoms = STFold.atoms(text)
        let ws = atoms.map { STMeasure.width($0.text, style) }
        let gap = STMeasure.width("a a", style) - 2 * STMeasure.width("a", style)
        let ps = STFold.pieces(atoms: atoms, widths: ws, space: gap, dotWidth: STMeasure.width("·", style))
        return { w in
            let nat = STFold.naturalStarts(ps.pieces, space: gap, maxWidth: w)
            return (nat.starts.count, STFold.widestLine(nat.starts, ps.pieces, space: gap))
        }
    }

    @Test func choiceFollowsTheFourRules() {
        let style = STCapRow.style
        let l = "This month £2,098 · +£86 vs last month", r = "Closed 21 / 23 days"
        let segs = [seg(l, base: STMeasure.width(l, style), system: simulated(l)), seg(r, base: STMeasure.width(r, style), system: simulated(r))]
        let one = segs[0].base + 10 + segs[1].base
        // ① 一行放得下
        #expect(STFold.wideChoice(segs, arrangement: .flex(gap: 10), width: one + 1, avoidOrphan: true) { 2 } == .original(.oneLine))
        // ③ 放不下、现在折坏了（左段在「vs」后断），叠开两行不比现在多
        #expect(STFold.wideChoice(segs, arrangement: .flex(gap: 10), width: 284, avoidOrphan: true) { 2 } == .stacked)
        // ④ 同一句，假装叠开要三行：多占一行 ⇒ 原样
        #expect(STFold.wideChoice(segs, arrangement: .flex(gap: 10), width: 284, avoidOrphan: true) { 3 } == .original(.moreRows))
        // ② 只有左段、宽刚好让系统在「 · 」后断：折得合规 ⇒ 原样（再怎么「叠开更少行」也不换）
        let compliantWidth = STMeasure.width("This month £2,098 ·", style) + 3
        #expect(STFold.wideChoice([segs[0]], arrangement: .flex(gap: 10), width: compliantWidth, avoidOrphan: true) { 1 } == .original(.compliant))
    }

    /// 收尾：有「三字码 + 数」的底行（402 越南盾 01 英 / 13 英的真句子），一行放不下、叠开不比现在多占行 ⇒ 叠开；叠开要多占一行 ⇒ 不走这一条（这一条之外的判法照旧，见上面「四条口径」）。
    @Test func codeAndNumberRowStacksWhenItCostsNoMoreRows() {
        let style = STCapRow.style
        let cases: [(String, String, CGFloat)] = [
            ("This month VND 73,428,000 · +VND 3,015,000 vs last month", "Closed 21 / 23 days", 290),
            ("Limit VND 4,200,000 · VND 1,616,000 left · 6 days to go", "VND 2,380,000 same time last month", 330),
        ]
        for (l, r, w) in cases {
            let segs = [seg(l, base: STMeasure.width(l, style), system: simulated(l)), seg(r, base: STMeasure.width(r, style), system: simulated(r))]
            let glues = segs[0].atoms.contains { (a: STFold.Atom) -> Bool in a.gluesNumber }
            #expect(glues)
            let now = STFold.wideRowsNow(segs, arrangement: .flex(gap: 10), widths: STFold.wideWidths(segs, arrangement: .flex(gap: 10), width: w))
            #expect(STFold.wideChoice(segs, arrangement: .flex(gap: 10), width: w, avoidOrphan: true) { now } == .stacked)
            #expect(STFold.wideChoice(segs, arrangement: .flex(gap: 10), width: w, avoidOrphan: true) { now - 1 } == .stacked)
        }
    }

    @Test func flexWidthsShareTheShortfallAndRespectMinContent() {
        let ws = STFold.flexWidths(bases: [200, 100], mins: [20, 20], gap: 10, width: 190)
        #expect(abs(ws[0] + ws[1] - 180) < 0.001)
        #expect(abs(ws[0] - 120) < 0.001)
        // 没报 min-content 的不收窄（同 STFlexRow）
        #expect(STFold.flexWidths(bases: [200, 100], mins: [nil, nil], gap: 10, width: 190) == [200, 100])
        // 放得下 = 各自的理想宽
        #expect(STFold.flexWidths(bases: [100, 50], mins: [20, 20], gap: 10, width: 400) == [100, 50])
        // 下限：右段不低于 min-content + 0.5
        let clamped = STFold.flexWidths(bases: [200, 100], mins: [nil, 95], gap: 10, width: 150)
        #expect(clamped[1] == 95.5)
    }

    // MARK: 大数右边的小字

    private func side(_ s: String) -> some View { STBlackBlockSide(side: s, color: .gray) }
    private func sideOriginal(_ s: String) -> some View { STRich.plain(s).stType(STBlackBlockSide.style).foregroundStyle(Color.gray) }

    private func sideBranch(_ s: String, width w: CGFloat) throws -> Branch {
        let a = try #require(SmallFoldRows.render(side(s), width: w, narrow: false))
        let b = try #require(SmallFoldRows.render(sideOriginal(s), width: w, narrow: false))
        let c = try #require(SmallFoldRows.render(side(s), width: w, narrow: true))
        let isO = SmallFoldRows.diffPixels(a, b) == 0, isS = SmallFoldRows.diffPixels(a, c) == 0
        if isO && isS { return .same }
        return isO ? .original : (isS ? .stacked : .other)
    }

    @Test func sideSmallTextFollowsTheRules() throws {
        let st = STBlackBlockSide.style
        let text = "Income £3,204 · to vault £300"
        // 11 英：宽放不下整句、也放不下「Income £3,204 · to vault」，系统在「to vault」后断 = 折坏了 ⇒ 换成「Income £3,204 ·」/「to vault £300」
        let broken = STMeasure.width("Income £3,204 · to vault", st) + 2
        #expect(try sideBranch(text, width: broken) == .stacked)
        let m: (String) -> CGFloat = { STMeasure.width($0, st) }
        #expect(STFold.ruleLines(text, width: broken, measure: m) == ["Income £3,204 ·", "to vault £300"])
        // 系统在「 · 」后断 = 折得合规 ⇒ 原样
        let good = STMeasure.width("Income £3,204 ·", st) + 4
        #expect(try sideBranch(text, width: good) != .stacked)
        // 一行放得下 ⇒ 原样（和裸 Text 逐像素同）
        let one = STMeasure.width(text, st).rounded(.up) + 2
        let a = try #require(SmallFoldRows.render(side(text), width: one, narrow: false))
        let b = try #require(SmallFoldRows.render(sideOriginal(text), width: one, narrow: false))
        #expect(SmallFoldRows.diffPixels(a, b) == 0)
    }

    @Test func sideSmallTextRowsAreJudgedOneByOne() throws {
        let st = STBlackBlockSide.style
        let text = "Income £3,204 · to vault £300\nowed to me"
        let broken = STMeasure.width("Income £3,204 · to vault", st) + 2
        // 第一行折坏了、第二行一行放得下 ⇒ 换成叠开的；整段高 = 3 行（原来也是 3 行）
        #expect(try sideBranch(text, width: broken) == .stacked)
        #expect(SmallFoldRows.height(side(text), width: broken, narrow: false) == SmallFoldRows.height(sideOriginal(text), width: broken, narrow: false))
        // 每一行都不用换 ⇒ 还是原来那一个 Text，高一个像素不差
        let fine = "Day 24 · 3 receipts\nowed to me"
        let w = STMeasure.width("Day 24 · 3 receipts", st).rounded(.up) + 2
        #expect(SmallFoldRows.height(side(fine), width: w, narrow: false) == SmallFoldRows.height(sideOriginal(fine), width: w, narrow: false))
    }

    // MARK: 牌子

    private func plaqueOriginal(_ parts: [String], _ en: Bool) -> some View {
        let t = STType.mono(8, bold: true, lh: 1.3, em: en ? 0.04 : 0.06)
        return STFlexRow(gap: 8) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, s in
                STRich.plain(s).stType(t).stMinContentWidth(STMeasure.minContent(s, t))
            }
        }
        .foregroundStyle(ST.Color.black).padding(.vertical, 6).padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading).background(ST.Color.white).stBorder(2, ST.Color.black)
    }

    private func plaqueBranch(_ parts: [String], _ en: Bool, inner: CGFloat) throws -> Branch {
        let w = inner + 24
        let a = try #require(SmallFoldRows.render(STPlaque(parts: parts), width: w, narrow: false, english: en))
        let o = try #require(SmallFoldRows.render(plaqueOriginal(parts, en), width: w, narrow: false, english: en))
        let s = try #require(SmallFoldRows.render(STPlaque(parts: parts), width: w, narrow: true, english: en))
        let isO = SmallFoldRows.diffPixels(a, o) == 0, isS = SmallFoldRows.diffPixels(a, s) == 0
        if isO && isS { return .same }
        return isO ? .original : (isS ? .stacked : .other)
    }

    @Test func plaqueIsStackedWhenItBreaksBadly() throws {
        // 25 英：「¥ YEN STREET · SINCE 10.03 / · 5 days」「23 receipts · 6 / seals」「£ street as / usual」
        let en = ["¥ YEN STREET · SINCE 10.03 · 5 days", "23 receipts · 6 seals", "£ street as usual"]
        #expect(try plaqueBranch(en, true, inner: 300) == .stacked)
        #expect(try plaqueBranch(en, true, inner: 346) == .stacked)
        // 01 英：「SINCE 08.01 · 116 / days」「530 receipts · 86 / seals」「Items 11 / 32」
        let street = ["SINCE 08.01 · 116 days", "530 receipts · 86 seals", "Items 11 / 32"]
        #expect(try plaqueBranch(street, true, inner: 300) == .stacked)
        // 25 中（长街名）：「23 张 · 6 / 封」「英镑街照 / 常」
        let zh = ["¥ 日元街 · 自 10.03 起 · 5 天", "23 张 · 6 封", "英镑街照常"]
        #expect(try plaqueBranch(zh, false, inner: 300) != .original)
    }

    @Test func plaqueThatFitsIsTheOriginal() throws {
        let parts = ["SINCE 11.01 · Day 1", "0 receipts · 0 seals", "Items 0 / 32"]
        #expect(try plaqueBranch(parts, true, inner: 346) == .same || (try plaqueBranch(parts, true, inner: 346)) == .original)
        let w: CGFloat = 346 + 24
        let a = try #require(SmallFoldRows.render(STPlaque(parts: parts), width: w, narrow: false))
        let o = try #require(SmallFoldRows.render(plaqueOriginal(parts, true), width: w, narrow: false))
        #expect(SmallFoldRows.diffPixels(a, o) == 0)
    }

    @Test func costlierStackedPlaqueStaysTheOriginal() {
        // ④：折坏了、但叠开要多占一行 ⇒ 原样（纯函数：叠开 3 行、现在 2 行）
        let style = STType.mono(8, bold: true, lh: 1.3, em: 0.04)
        let t = "23 receipts · 6 seals"
        let atoms = STFold.atoms(t)
        let ws = atoms.map { STMeasure.width($0.text, style) }
        let gap = STMeasure.width("a a", style) - 2 * STMeasure.width("a", style)
        let ps = STFold.pieces(atoms: atoms, widths: ws, space: gap, dotWidth: STMeasure.width("·", style))
        let full = STMeasure.width(t, style)
        let sysFn: (CGFloat) -> (lines: Int, width: CGFloat) = { w in
            let nat = STFold.naturalStarts(ps.pieces, space: gap, maxWidth: w)
            return (nat.starts.count, STFold.widestLine(nat.starts, ps.pieces, space: gap))
        }
        let s = STFold.WideSeg(base: full, minContent: STMeasure.minContent(t, style), atoms: atoms, atomWidths: ws, space: gap,
                               dot: STMeasure.width("·", style), hyphenCuts: nil, system: sysFn)
        let w = STMeasure.width("23 receipts · 6", style) + 1
        #expect(STFold.wideChoice([s], arrangement: .flex(gap: 8), width: w, avoidOrphan: true) { 3 } == .original(.moreRows))
        #expect(STFold.wideChoice([s], arrangement: .flex(gap: 8), width: w, avoidOrphan: true) { 2 } == .stacked)
    }
}
