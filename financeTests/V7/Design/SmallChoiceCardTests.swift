//
//  SmallChoiceCardTests.swift
//  小屏兼容档（compact-switch）件 5b：选择卡的小字（`STChoiceCard` 的 `sub`，`STChoiceSub`）窄屏上带「 · 」的只在「 · 」处折
//  （设计 DA §3 第一类 W1、D1 Q12、compact-switch D/answers.md 第 1 节；调查员 I 的 A8：56 英「Today's receipts · this month · vs last」/「month」，
//  连带同屏第二张「设本月电力」卡和导出备份弹层（ExportBackupSheet）的 CSV / JSON 两张卡）。
//  可用宽：卡的左内边距 57、右 17 ⇒ 卡内宽 = 卡宽 − 74；卡宽 = 屏宽 − 32：393 上 287 / SE 上 269 / 402 上 296（402 走不到窄屏这一支）。
//  字样 mono 10 / 1.6 / .04em。按真实字体量宽（`SmallFoldRows.rows`）逐行断言（D1 Q2）；设计说第三行两种排法都合规的（56 英第二张卡 393 上「HELD seal ·」那一行）不钉死哪一种。
//  「系统折得合规的一个像素不挪」：`STFoldText(judgeDots: true)` 先判系统折得合不合规 —— 合规留原视图，违规才接管；排版部分（UIHostingController）按像素比。
//  跑法：bash scripts/v7/test.sh financeTests/SmallChoiceCardTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 选择卡小字折行（件 5b）", .v7Serial)
struct SmallChoiceCardTests {

    private static let style = STType.mono(10, lh: 1.6, em: 0.04)
    /// 卡内宽（卡宽 − 57 − 17）：393 / SE / 402。
    private static let w393: CGFloat = 287
    private static let wSE: CGFloat = 269
    private static let w402: CGFloat = 296

    // MARK: 实物（56 两张卡 = `OnboardingCopy`；导出备份弹层两张卡 = `ExportBackupSheet` 里的字面量）

    private let watchEN = OnboardingCopy.watchChoice(lang: "en").sub
    private let watchZH = OnboardingCopy.watchChoice(lang: "zh-Hans").sub
    private let powerEN = OnboardingCopy.powerChoice(lang: "en").sub
    private let powerZH = OnboardingCopy.powerChoice(lang: "zh-Hans").sub
    private let csvEN = "All receipts · one per row · opens in any spreadsheet"
    private let csvZH = "全部小票 · 一张一行 · 表格软件都能开"
    private let jsonEN = "For a new phone · receipts, shops, stamps, rules and history in one file"
    private let jsonZH = "换机用 · 小票、店、章、规则、回执都在一个文件里"

    private func rows(_ text: String, in w: CGFloat) -> [String] {
        SmallFoldRows.rows(text, Self.style, in: w, orphans: false)
    }

    private func isChinese(_ text: String) -> Bool { text.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF } }

    // MARK: 设计第 1 节逐行（393 = 287、SE = 269）

    @Test func theWatchCardBreaksOnlyAfterTheDot() {
        // 英：393 和 SE 都是「…this month ·」后断；中文一行放得下
        for w in [Self.w393, Self.wSE] {
            #expect(rows(watchEN, in: w) == ["Today's receipts · this month ·", "vs last month"], "@\(w)")
        }
        #expect(rows(watchZH, in: Self.w393) == [watchZH])
        #expect(rows(watchZH, in: Self.wSE) == [watchZH])
        // 402（296）一行放得下（走不到窄屏这一支，只钉前提）
        #expect(rows(watchEN, in: Self.w402) == [watchEN])
    }

    @Test func thePowerCardChinese() {
        // 「）·」前面没有空格，不算 W1 的「 · 」；前半整句比一行宽，在「· 」后面的空格处折（D1 Q12），两行，和系统排的一样多
        for w in [Self.w393, Self.wSE] {
            let r = rows(powerZH, in: w)
            Attachment.record(r.joined(separator: "\n") + "\n", named: "x5-choice-power-zh-\(Int(w)).txt")
            #expect(r == ["给这个月定一个数（不含房租订阅）·", "月底守住了月结单盖「守」章 · 没守住什么都不扣"], "@\(w)")
        }
    }

    @Test func thePowerCardEnglishOn393() {
        let r = rows(powerEN, in: Self.w393)
        Attachment.record(r.joined(separator: "\n") + "\n", named: "x5-choice-power-en-287.txt")
        // 前两行钉死（506 A：括号里那一组（连括号）算一整块，自己放得下一行就整块下去）：「(rent and subs excluded) ·」整块在第二行，
        // 不再是「…(rent and subs」/「excluded) ·」
        #expect(Array(r.prefix(2)) == ["Pick a figure for the month", "(rent and subs excluded) ·"])
        // 后面两行：第 3 行整段宽 286.88 / 卡里 287，只余 0.12 —— 两种排法都合规（整段一行，或「…gets a」/「HELD seal · miss it…」），不钉死哪一种
        #expect(r.count == 4)
        #expect(r.dropFirst(2).joined(separator: " ") == "hold it and the statement gets a HELD seal · miss it and nothing is taken")
        #expect(r.allSatisfy { !$0.hasPrefix("·") }, "「·」不出现在行首")
        #expect(!(r.last ?? "").isEmpty)
        let lastWords = (r.last ?? "").split(separator: " ")
        #expect(lastWords.count > 1, "末行不是孤字")
    }

    @Test func thePowerCardEnglishOnSE() {
        // 506 A：前两行和 393 同（括号一整块）；第 3、4 行 SE 宽不够放下「…gets a HELD seal ·」，在段里折
        #expect(rows(powerEN, in: Self.wSE) == [
            "Pick a figure for the month", "(rent and subs excluded) ·",
            "hold it and the statement gets a", "HELD seal · miss it and nothing is taken",
        ])
    }

    @Test func theExportCards() {
        #expect(rows(csvEN, in: Self.w393) == ["All receipts · one per row ·", "opens in any spreadsheet"])
        #expect(rows(csvEN, in: Self.wSE) == ["All receipts · one per row ·", "opens in any spreadsheet"])
        #expect(rows(csvZH, in: Self.w393) == [csvZH])
        #expect(rows(jsonEN, in: Self.w393) == ["For a new phone ·", "receipts, shops, stamps, rules and history", "in one file"])
        #expect(rows(jsonEN, in: Self.wSE) == ["For a new phone ·", "receipts, shops, stamps, rules and", "history in one file"])
        #expect(rows(jsonZH, in: Self.w393) == [jsonZH])
        #expect(rows(jsonZH, in: Self.wSE) == [jsonZH])
    }

    // MARK: 真系统怎么折（改前 56 / 导出弹层上看到的）

    private let changing: [(id: String, text: String, width: CGFloat)] = [
        ("56 英 先看看", "Today's receipts · this month · vs last month", 287),
        ("56 英 先看看 SE", "Today's receipts · this month · vs last month", 269),
        ("56 英 设电力", "Pick a figure for the month (rent and subs excluded) · hold it and the statement gets a HELD seal · miss it and nothing is taken", 287),
        ("导出 CSV 英", "All receipts · one per row · opens in any spreadsheet", 287),
        ("导出 JSON 英", "For a new phone · receipts, shops, stamps, rules and history in one file", 287),
    ]

    private func system(_ text: String, width: CGFloat, english: Bool) -> (lines: Int, width: CGFloat) {
        let host = UIHostingController(rootView: STRich.plain(text).stType(Self.style).environment(\.stEnglish, english))
        let size = host.sizeThatFits(in: CGSize(width: width, height: 10_000))
        return (Int((size.height / Self.style.lineBox).rounded()), size.width)
    }

    @Test func theSystemBreaksTheseMidSegmentSoTheyAreTakenOver() {
        for c in changing {
            let atoms = STFold.atoms(c.text)
            let ws = atoms.map { STMeasure.width($0.text, Self.style) }
            let gap = STMeasure.width("a a", Self.style) - 2 * STMeasure.width("a", Self.style)
            let dot = STMeasure.width("·", Self.style)
            let cuts = STFold.hyphenCuts(atoms: atoms) { STMeasure.width($0, Self.style) }
            let sys = system(c.text, width: c.width, english: true)
            Attachment.record("\(c.id) @\(c.width): system lines=\(sys.lines) width=\(sys.width)\n", named: "x5-choice-system-\(c.id).txt")
            #expect(!STFold.keepsNaturalWrap(atoms: atoms, widths: ws, space: gap, dotWidth: dot, maxWidth: c.width, avoidOrphan: false,
                                             measuredLines: sys.lines, measuredWidth: sys.width, hyphenCuts: cuts, strictWidth: true), "\(c.id) @\(c.width)")
        }
    }

    // MARK: 画出来的样子

    private func render<V: View>(_ v: V, width: CGFloat, narrow: Bool = true, english: Bool = true) throws -> Data {
        try #require(SmallFoldRows.render(v, width: width, narrow: narrow, english: english))
    }

    private func original(_ text: String) -> some View { STRich.plain(text).stType(Self.style) }

    @Test func aSystemWrapThatIsAlreadyCompliantKeepsTheOriginalViewPixelForPixel() throws {
        // CSV 英在「All receipts · one per row ·」刚好放得下、「opens」放不下的宽里：系统自己就断在「·」后（合规）⇒ 留原视图，一个像素不挪
        let first = STMeasure.width("All receipts · one per row ·", Self.style)
        let w = first.rounded(.up) + 2
        #expect(rows(csvEN, in: w) == ["All receipts · one per row ·", "opens in any spreadsheet"])
        let sys = system(csvEN, width: w, english: true)
        #expect(sys.lines == 2)
        let narrow = try render(STChoiceSub(text: csvEN), width: w)
        let plain = try render(original(csvEN), width: w)
        let folded = try render(STFoldLines(atoms: STFold.atoms(csvEN), style: Self.style, label: csvEN, avoidOrphan: false), width: w)
        #expect(SmallFoldRows.diffPixels(narrow, plain) == 0)
        Attachment.record("compliant @\(w): narrow-vs-folded diff = \(SmallFoldRows.diffPixels(narrow, folded))\n", named: "x5-choice-compliant.txt")
    }

    @Test func aViolatingWrapIsDrawnAsTheFoldedLines() throws {
        for c in changing {
            let atoms = STFold.atoms(c.text)
            let narrow = try render(STChoiceSub(text: c.text), width: c.width)
            let folded = try render(STFoldLines(atoms: atoms, style: Self.style, label: c.text, avoidOrphan: false), width: c.width)
            let plain = try render(original(c.text), width: c.width)
            #expect(SmallFoldRows.diffPixels(narrow, folded) == 0, "\(c.id) @\(c.width)")
            #expect(SmallFoldRows.diffPixels(narrow, plain) > 20, "\(c.id) @\(c.width)")
        }
    }

    @Test func wideScreensKeepTheOriginalViewWhereTheSystemWrapIsFine() throws {
        // 402（stNarrow = false，卡内宽 296）：一行放得下 / 系统折得合规的 = 原视图（505：折行点所有宽都接，判不准也留原视图）
        for text in [watchEN, watchZH, csvZH, jsonZH] {
            let english = !isChinese(text)
            let wide = try render(STChoiceSub(text: text), width: Self.w402, narrow: false, english: english)
            let plain = try render(original(text), width: Self.w402, narrow: false, english: english)
            #expect(SmallFoldRows.diffPixels(wide, plain) == 0, "\(text) @\(Self.w402)")
        }
    }

    @Test func wideScreensDoNotTakeOverWhenItWouldCostAnExtraLine() throws {
        // 56 英「设本月电力」卡 402（卡内宽 296）：系统折三行（在「(rent and subs」/「excluded) ·」处断，违规），按规矩排要四行 ⇒ 宽屏多占一行，留原视图；
        // 同一个宽在窄屏（stNarrow = true）照旧接管成四行（393 / SE 的四行不变）
        let wide = try render(STChoiceSub(text: powerEN), width: Self.w402, narrow: false)
        let plain = try render(original(powerEN), width: Self.w402, narrow: false)
        #expect(SmallFoldRows.diffPixels(wide, plain) == 0)
        let narrow = try render(STChoiceSub(text: powerEN), width: Self.w402, narrow: true)
        let folded = try render(STFoldLines(atoms: STFold.atoms(powerEN), style: Self.style, label: powerEN, avoidOrphan: false), width: Self.w402, narrow: true)
        #expect(SmallFoldRows.diffPixels(narrow, folded) == 0)
        #expect(SmallFoldRows.diffPixels(narrow, plain) > 20)
        #expect(rows(powerEN, in: Self.w402) == ["Pick a figure for the month", "(rent and subs excluded) ·",
                                                 "hold it and the statement gets a HELD seal ·", "miss it and nothing is taken"])
    }

    @Test func undottedTextIsTheOriginalView() throws {
        // 窄屏上一行放得下的（中文几句在 393 / SE 上一行）：原视图
        for text in [watchZH, csvZH, jsonZH] {
            for w in [Self.wSE, Self.w393] {
                let a = try render(STChoiceSub(text: text), width: w, english: false)
                let b = try render(original(text), width: w, english: false)
                #expect(SmallFoldRows.diffPixels(a, b) == 0, "\(text) @\(w)")
            }
        }
        // 不带「 · 」的小字（W1 管不到）：窄屏也是原视图
        for s in ["Signs, receipts and history all follow", "只是招牌收起来，不是删"] {
            let english = !isChinese(s)
            for w in [150.0, Self.wSE] as [CGFloat] {
                let a = try render(STChoiceSub(text: s), width: w, english: english)
                let b = try render(original(s), width: w, english: english)
                #expect(SmallFoldRows.diffPixels(a, b) == 0, "\(s) @\(w)")
            }
        }
    }

    @Test func theHeightIsRowsTimesTheLineBox() {
        // 接管之后的高 = 行数 × 行盒高（16）；行数和「按规矩排」一致（56 英第二张卡 393 上四行、JSON 英 393 上三行；CSV / 先看看两行没变）
        let lineBox = Self.style.lineBox
        for c in changing {
            let n = rows(c.text, in: c.width).count
            let h = SmallFoldRows.height(STChoiceSub(text: c.text), width: c.width, narrow: true, english: true)
            #expect(abs(h - CGFloat(n) * lineBox) < 0.6, "\(c.id) @\(c.width)：\(n) 行，高 \(h)")
        }
    }

    @Test func theWholeCardKeepsItsShellWhereNothingChanges() throws {
        // 整张卡（393 上卡宽 361）：中文几张小字一行放得下 ⇒ 窄屏和 402 画出来一样；402（stNarrow = false）上所有卡都一样
        let cards: [(title: String, sub: String, on: Bool)] = [
            ("CSV 表格", csvZH, true), ("JSON 备份", jsonZH, false),
            ("先看看 · 什么都不设", watchZH, true),
        ]
        for c in cards {
            let a = try render(STChoiceCard(title: c.title, sub: c.sub, on: c.on), width: 361, narrow: true, english: false)
            let b = try render(STChoiceCard(title: c.title, sub: c.sub, on: c.on), width: 361, narrow: false, english: false)
            #expect(SmallFoldRows.diffPixels(a, b) == 0, "\(c.title)")
        }
        for c in [("JSON backup", jsonEN, false), ("Set monthly power", powerEN, true)] as [(String, String, Bool)] {
            let a = try render(STChoiceCard(title: c.0, sub: c.1, on: c.2), width: 370, narrow: false, english: true)
            let b = try render(STChoiceCard(title: c.0, sub: c.1, on: c.2).environment(\.stNarrow, false), width: 370, narrow: false, english: true)
            #expect(SmallFoldRows.diffPixels(a, b) == 0, "\(c.0)")
        }
    }

    @Test func labelIsTheOriginalSentence() {
        for text in [watchEN, powerEN, csvEN, jsonEN, watchZH, powerZH, csvZH, jsonZH] {
            let t = STFoldText(text, style: Self.style, hyphen: .whenSplit, judgeDots: true, original: STRich.plain(text).stType(Self.style))
            #expect(t.label == text)
        }
    }
}
