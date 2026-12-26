//
//  SmallShortcutsNotesTests.swift
//  小屏兼容档（compact-switch）件 6：207 刷卡记账页页底三条带点的小注（`ShortcutsGuideDottedLine`）窄屏接上折行
//  （设计 DA §3 第一类 W2；调查员 I 的 A7：207 英第二条「…within a minute: logged」/「once.」；中文第一条「…用截图记」/「账。」）。
//  可用宽：页内容宽（SE 343 / 393 上 361 / 402 上 370）− 左边留的 12 = SE 331 / 393 上 349 / 402 上 358；字样 mono 10 / 1.6 / .04em。
//  纯函数部分按真实字体量宽（`SmallFoldRows.rows`）喂 393 / SE 的宽（D1 Q2）；排版部分（UIHostingController）：窄屏放得下 / 系统折得合规 = 原视图，
//  402 及更宽（`stNarrow` = false）= 原来的视图。
//  跑法：bash scripts/v7/test.sh financeTests/SmallShortcutsNotesTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 207 页底小注折行", .v7Serial)
struct SmallShortcutsNotesTests {

    private static let style = STType.mono(10, lh: 1.6, em: 0.04)

    private func notes(_ lang: String) -> [String] { ShortcutsGuideCopy.walletNotes(lang: lang) }

    private func rows(_ text: String, in maxWidth: CGFloat, orphans: Bool = true) -> [String] {
        SmallFoldRows.rows(text, Self.style, in: maxWidth, orphans: orphans)
    }

    /// 原来的 `Text` 在宽 `width` 里折行时系统报的大小。
    private func system(_ text: String, width: CGFloat) -> CGSize {
        UIHostingController(rootView: STRich.plain(text).stType(Self.style)).sizeThatFits(in: CGSize(width: width, height: 10_000))
    }

    // MARK: 207 英第二条（A7）

    @Test func secondEnglishNoteNeverLeavesOnceAlone() {
        let s = notes("en")[1]
        #expect(s == "Same merchant and amount within a minute: logged once.")
        // 393（349）：改前排成「…within a minute: logged」/「once.」
        let old = rows(s, in: 349, orphans: false)
        let new = rows(s, in: 349)
        Attachment.record((old + ["---"] + new).joined(separator: "\n") + "\n", named: "x4-207en-note2-rows.txt")
        #expect(old.last == "once.")
        #expect(new == ["Same merchant and amount within a minute:", "logged once."])
        // SE（331）：一样的规矩（原来也是「once.」孤词）
        let se = rows(s, in: 331)
        #expect(se.last != "once.")
        #expect(se.joined(separator: " ") == s)
        // 402（358）一行放得下
        #expect(rows(s, in: 358) == [s])
    }

    @Test func firstChineseNoteNeverLeavesTheLoneZhang() {
        let s = notes("zh")[0]
        let old = rows(s, in: 349, orphans: false)
        let new = rows(s, in: 349)
        Attachment.record((old + ["---"] + new).joined(separator: "\n") + "\n", named: "x4-207zh-note1-rows.txt")
        #expect(old.last == "账。")
        #expect(new.last == "图记账。")
        #expect(new.count == old.count)
        #expect(new.joined() == s)
    }

    @Test func noNoteEndsOnAnOrphanOnTheNarrowWidths() {
        for lang in ["zh", "en"] {
            for s in notes(lang) {
                for w in [331.0, 349.0] as [CGFloat] {
                    let last = rows(s, in: w).last ?? ""
                    #expect(lang == "en" ? last.contains(" ") || last.count > 6 : last.count >= 2, "末行不能只剩一个字 / 一个短词")
                }
            }
        }
    }

    // MARK: 带连字符的第一条英文「in-person」：393 上落在行中间，系统折得合规 ⇒ 留原视图

    @Test func firstEnglishNoteWithAHyphenKeepsTheOriginalWhereTheSystemWrapsCompliantly() throws {
        let s = notes("en")[0]
        #expect(s.contains("in-person"))
        let narrow = try #require(SmallFoldRows.render(ShortcutsGuideFoldText(text: s, style: Self.style, hyphen: .whenSplit), width: 349))
        let original = try #require(SmallFoldRows.render(STRich.plain(s).stType(Self.style), width: 349))
        let always = try #require(SmallFoldRows.render(ShortcutsGuideFoldText(text: s, style: Self.style), width: 349))
        // `.whenSplit`：「in-person」在第一行中间、系统没在连字符处断、末行不是孤字 ⇒ 原视图
        #expect(SmallFoldRows.diffPixels(narrow, original) == 0)
        // 旧判法（`.always`）会因为带连字符一律接管：这一条钉住「所以要传 .whenSplit」
        Attachment.record("always-vs-original diff = \(SmallFoldRows.diffPixels(always, original))\n", named: "x4-207en-note1-always.txt")
    }

    // MARK: 真画出来

    @Test func secondEnglishNoteOn393IsDrawnAsTheFoldedLinesAndOn402TheOriginal() throws {
        let s = notes("en")[1]
        let narrow = try #require(SmallFoldRows.render(ShortcutsGuideFoldText(text: s, style: Self.style, hyphen: .whenSplit), width: 349))
        let folded = try #require(SmallFoldRows.render(STFoldLines(atoms: STFold.atoms(s), style: Self.style, label: s, avoidOrphan: true), width: 349))
        let original = try #require(SmallFoldRows.render(STRich.plain(s).stType(Self.style), width: 349))
        #expect(SmallFoldRows.diffPixels(narrow, folded) == 0)
        #expect(SmallFoldRows.diffPixels(narrow, original) > 20)
        // 402（358）一行：窄屏分支也是原视图；stNarrow = false 同
        let n402 = try #require(SmallFoldRows.render(ShortcutsGuideFoldText(text: s, style: Self.style, hyphen: .whenSplit), width: 358))
        let o402 = try #require(SmallFoldRows.render(STRich.plain(s).stType(Self.style), width: 358))
        #expect(SmallFoldRows.diffPixels(n402, o402) == 0)
        let wide = try #require(SmallFoldRows.render(ShortcutsGuideFoldText(text: s, style: Self.style, hyphen: .whenSplit), width: 349, narrow: false))
        // 505：宽屏判法在同一个宽里也看出系统折坏了（末行孤词）⇒ 同样接管；402（358）一行放得下 = 原视图
        #expect(SmallFoldRows.diffPixels(wide, folded) == 0)
        let w402 = try #require(SmallFoldRows.render(ShortcutsGuideFoldText(text: s, style: Self.style, hyphen: .whenSplit), width: 358, narrow: false))
        #expect(SmallFoldRows.diffPixels(w402, o402) == 0)
    }

    @Test func firstChineseNoteOn393IsDrawnAsTheFoldedLines() throws {
        let s = notes("zh")[0]
        let narrow = try #require(SmallFoldRows.render(ShortcutsGuideFoldText(text: s, style: Self.style, hyphen: .whenSplit), width: 349, english: false))
        let folded = try #require(SmallFoldRows.render(STFoldLines(atoms: STFold.atoms(s), style: Self.style, label: s, avoidOrphan: true), width: 349, english: false))
        let original = try #require(SmallFoldRows.render(STRich.plain(s).stType(Self.style), width: 349, english: false))
        #expect(SmallFoldRows.diffPixels(narrow, folded) == 0)
        #expect(SmallFoldRows.diffPixels(narrow, original) > 20)
    }

    @Test func dottedLineKeepsItsHeightAndTheStepTextsKeepTheOldJudge() {
        // 接管之后行数不变：整条一样高；402（stNarrow = false）照旧
        for lang in ["zh", "en"] {
            for s in notes(lang) {
                let en = lang == "en"
                let a = SmallFoldRows.height(ShortcutsGuideDottedLine(text: s), width: 361, narrow: true, english: en)
                let b = SmallFoldRows.height(ShortcutsGuideDottedLine(text: s), width: 361, narrow: false, english: en)
                #expect(abs(a - b) < 0.6)
            }
        }
        // 步骤正文那几处不传 hyphen：默认 .always（旧判法一字不动）
        #expect(ShortcutsGuideFoldText(text: "x", style: Self.style).hyphen == .always)
    }

    @Test func labelIsTheOriginalSentence() {
        let s = notes("en")[1]
        let t = STFoldText(s, style: Self.style, avoidOrphan: true, hyphen: .whenSplit, original: STRich.plain(s).stType(Self.style))
        #expect(t.label == s)
    }
}
