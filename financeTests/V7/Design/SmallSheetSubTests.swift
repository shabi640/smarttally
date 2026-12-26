//
//  SmallSheetSubTests.swift
//  小屏兼容档（compact-switch）件 8：弹层副标题（`STBottomSheet` 的 `sub`，`STSheetSubtitle`）窄屏上带「 · 」的只在「 · 」处折
//  （设计 DA §3 第一类 W1；调查员 I 的 A9：66 英「…4.6 → today · Tax stickers」/「only」；V 的 B 组「弹层副标题」37、96、44、116、50 英 / 60 中）。
//  可用宽：弹层左右各 16 = 屏宽 − 32：SE 343 / 393 上 361 / 402 上 370；字样 mono 10 / 1.5 / .06em。按真实字体量宽（`SmallFoldRows.rows`）按 393 / SE 的宽逐行断言（D1 Q2）。
//  「系统折得合规的一个像素不挪」：`STFoldText(judgeDots: true)` 先判系统折得合不合规 —— 合规留原视图，违规才接管；排版部分（UIHostingController）按像素比。
//  跑法：bash scripts/v7/test.sh financeTests/SmallSheetSubTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 弹层副标题折行", .v7Serial)
struct SmallSheetSubTests {

    private static let style = STType.mono(10, lh: 1.5, em: 0.06)

    /// 实拍上看到的那几句（393-before 的图：37 / 96 / 44 / 116 / 50 英、60 中、66 英）和接管之后每一行该是什么样（393 的 361 和 SE 的 343 排出来一样）。
    private let cases: [(id: String, text: String, rows: [String])] = [
        ("37 英", "Split · 11.22 Nando's dinner · split four ways · 2 days ago",
         ["Split · 11.22 Nando's dinner · split four ways ·", "2 days ago"]),
        ("96 英", "Borrowed £500 on 11.02 · repaid £200 on 11.15 · 22 days ago",
         ["Borrowed £500 on 11.02 · repaid £200 on 11.15 ·", "22 days ago"]),
        ("44 英", "Now £800 / £1,200 · £400 to go · saving prints a receipt, +1 stamp",
         ["Now £800 / £1,200 · £400 to go ·", "saving prints a receipt, +1 stamp"]),
        ("116 英", "Now: Li paid · you owe Li £24 · change the person and the IOU moves to them",
         ["Now: Li paid · you owe Li £24 ·", "change the person and the IOU moves to them"]),
        ("50 英", "Monthly on the 24th · ask me · Home shop · last time £62.00",
         ["Monthly on the 24th · ask me · Home shop ·", "last time £62.00"]),
        ("60 中", "现在 £24.50 · 11.23 · 吃饭铺本月、账本 11.23 那格、电力都跟着变 · 章不动",
         ["现在 £24.50 · 11.23 ·", "吃饭铺本月、账本 11.23 那格、电力都跟着变 · 章不动"]),
        ("66 英", "23 receipts · £1,842 · 4.6 → today · Tax stickers only",
         ["23 receipts · £1,842 · 4.6 → today ·", "Tax stickers only"]),
    ]

    private func rows(_ text: String, in maxWidth: CGFloat) -> [String] {
        SmallFoldRows.rows(text, Self.style, in: maxWidth, orphans: false)
    }

    private func isChinese(_ text: String) -> Bool { text.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF } }

    // MARK: 排出来的行（W1）

    @Test func everySubtitleBreaksOnlyAfterTheDotOn393AndOnSE() {
        for c in cases {
            for w in [343.0, 361.0] as [CGFloat] {
                let r = rows(c.text, in: w)
                Attachment.record(r.joined(separator: "\n") + "\n", named: "x4-sheetsub-\(c.id)-\(Int(w)).txt")
                #expect(r == c.rows, "\(c.id) @\(w)")
                #expect(r.dropLast().allSatisfy { $0.hasSuffix(" ·") }, "每一行（除最后一行）都以「·」收尾")
                #expect(r.allSatisfy { !$0.hasPrefix("·") }, "「·」不出现在行首")
            }
            // 402（370）：60 中、66 英一行放得下；别的还是折，但也只在「 · 」后
            let wide = rows(c.text, in: 370)
            #expect(wide.dropLast().allSatisfy { $0.hasSuffix(" ·") })
        }
        // 66 英在 402 一行放得下（366.76 ≤ 370）
        #expect(rows(cases[6].text, in: 370) == [cases[6].text])
    }

    @Test func theSystemBreaksTheseMidSegmentOn393AndOnSE() {
        // 改前这几句在 393 / SE 上系统自己折得违规：拿真系统量一遍，模拟出来的断点和「按规矩排」对不上 ⇒ strict 判法接管
        for c in cases {
            for w in [343.0, 361.0] as [CGFloat] {
                let atoms = STFold.atoms(c.text)
                let ws = atoms.map { STMeasure.width($0.text, Self.style) }
                let gap = STMeasure.width("a a", Self.style) - 2 * STMeasure.width("a", Self.style)
                let dot = STMeasure.width("·", Self.style)
                let cuts = STFold.hyphenCuts(atoms: atoms) { STMeasure.width($0, Self.style) }
                let system = UIHostingController(rootView: STRich.plain(c.text).stType(Self.style)).sizeThatFits(in: CGSize(width: w, height: 10_000))
                let lines = Int((system.height / Self.style.lineBox).rounded())
                #expect(lines == 2)
                #expect(!STFold.keepsNaturalWrap(atoms: atoms, widths: ws, space: gap, dotWidth: dot, maxWidth: w, avoidOrphan: false,
                                                 measuredLines: lines, measuredWidth: system.width, hyphenCuts: cuts, strictWidth: true), "\(c.id) @\(w)")
            }
        }
    }

    // MARK: 合规的不动

    private let borrowed = "Borrowed £500 on 11.02 · repaid £200 on 11.15 · 22 days ago"

    @Test func aSystemWrapThatIsAlreadyCompliantKeepsTheOriginalViewPixelForPixel() throws {
        // 96 英在 330 宽：第一行「Borrowed £500 on 11.02 · repaid £200 on 11.15 ·」315.84，再放「22」放不下 ⇒ 系统自己就断在「·」后（合规）；接管的话要挪几个像素，所以留原视图
        let atoms = STFold.atoms(borrowed)
        #expect(rows(borrowed, in: 330) == ["Borrowed £500 on 11.02 · repaid £200 on 11.15 ·", "22 days ago"])
        let narrow = try #require(SmallFoldRows.render(STSheetSubtitle(text: borrowed), width: 330))
        let original = try #require(SmallFoldRows.render(STRich.plain(borrowed).stType(Self.style), width: 330))
        let folded = try #require(SmallFoldRows.render(STFoldLines(atoms: atoms, style: Self.style, label: borrowed, avoidOrphan: false), width: 330))
        #expect(SmallFoldRows.diffPixels(narrow, original) == 0)
        Attachment.record("compliant 330: narrow-vs-folded diff = \(SmallFoldRows.diffPixels(narrow, folded))\n", named: "x4-sheetsub-compliant.txt")
    }

    @Test func aViolatingWrapIsTakenOverAndDrawnAsTheFoldedLines() throws {
        for c in cases {
            let atoms = STFold.atoms(c.text)
            for w in [343.0, 361.0] as [CGFloat] {
                let english = !isChinese(c.text)
                let narrow = try #require(SmallFoldRows.render(STSheetSubtitle(text: c.text), width: w, english: english))
                let folded = try #require(SmallFoldRows.render(STFoldLines(atoms: atoms, style: Self.style, label: c.text, avoidOrphan: false), width: w, english: english))
                let original = try #require(SmallFoldRows.render(STRich.plain(c.text).stType(Self.style), width: w, english: english))
                #expect(SmallFoldRows.diffPixels(narrow, folded) == 0, "\(c.id) @\(w)")
                #expect(SmallFoldRows.diffPixels(narrow, original) > 20, "\(c.id) @\(w)")
            }
        }
    }

    @Test func wideScreensFoldLikeNarrowOnesAndUndottedSubtitlesAreTheOriginalView() throws {
        // 402 及更宽（stNarrow = false）：小屏这一轮起和窄屏一样只在「 · 」处折（`wideJudged: true`，37 / 96 / 116 / 50 / 44 英、60 中）；同一个宽里宽屏和窄屏排出来逐像素相同
        for c in cases {
            let english = !isChinese(c.text)
            let wide = try #require(SmallFoldRows.render(STSheetSubtitle(text: c.text), width: 361, narrow: false, english: english))
            let narrow = try #require(SmallFoldRows.render(STSheetSubtitle(text: c.text), width: 361, narrow: true, english: english))
            #expect(SmallFoldRows.diffPixels(wide, narrow) == 0, "\(c.id)")
        }
        // 一行放得下的（402 上放得下的 66 英在 370）：原视图
        let one = try #require(SmallFoldRows.render(STSheetSubtitle(text: cases[6].text), width: 370))
        let oneOriginal = try #require(SmallFoldRows.render(STRich.plain(cases[6].text).stType(Self.style), width: 370))
        #expect(SmallFoldRows.diffPixels(one, oneOriginal) == 0)
        // 不带「 · 」的副标题（W1 管不到）：窄屏也是原视图
        for s in ["Signs, receipts and history all follow", "Deleted or undone; History can bring it back", "只是招牌收起来，不是删"] {
            let english = !isChinese(s)
            for w in [200.0, 343.0] as [CGFloat] {
                let a = try #require(SmallFoldRows.render(STSheetSubtitle(text: s), width: w, english: english))
                let b = try #require(SmallFoldRows.render(STRich.plain(s).stType(Self.style), width: w, english: english))
                #expect(SmallFoldRows.diffPixels(a, b) == 0, "\(s) @\(w)")
            }
        }
    }

    @Test func foldingKeepsTheLineCountSoTheSheetKeepsItsHeight() {
        // 接管之后和系统一样是两行：整块一样高（弹层标题下面往下的整屏不挪）
        for c in cases {
            let english = !isChinese(c.text)
            for w in [343.0, 361.0] as [CGFloat] {
                let a = SmallFoldRows.height(STSheetSubtitle(text: c.text), width: w, narrow: true, english: english)
                let b = SmallFoldRows.height(STSheetSubtitle(text: c.text), width: w, narrow: false, english: english)
                #expect(abs(a - b) < 0.6, "\(c.id) @\(w)")
            }
        }
    }

    @Test func labelIsTheOriginalSentence() {
        for c in cases {
            let t = STFoldText(c.text, style: Self.style, hyphen: .whenSplit, judgeDots: true, original: STRich.plain(c.text).stType(Self.style))
            #expect(t.label == c.text)
        }
    }
}
