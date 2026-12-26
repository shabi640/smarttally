//
//  SmallKeeperBubblePageTests.swift
//  下一版 · 小屏兼容档（compact-switch）件 2：页面上那种大掌柜气泡（`STKeeperBubble`，头像 40 + 气泡）窄屏上末行不留孤字（W2，设计 DA §3 第一类）
//  —— 393 上 07 英「…check and」/「pay.」、72 英（关于页）「…never」/「do.」。
//  气泡里字宽 = 屏宽 − 左右边距 16 × 2 − 头像 40 − 头像和气泡的空 10 − 气泡左右内边距 14 × 2 − 2px 边（393 → 283、SE 375 → 265、402 → 292，I/plan.md A1 量过）。
//  纯函数部分按真实字体量宽（`SmallFoldRows.rows` = `STMeasure` 量宽 + `STFold.flow`）喂可用宽；判「接管还是留原视图」的部分真画出来比像素（`SmallFoldRows.render`）：
//  和「一段一段摆」那一支（`STFoldLines`）一样 = 接管，和原来的 `Text` 一样 = 留原视图。
//  跑法：bash scripts/v7/test.sh financeTests/SmallKeeperBubblePageTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 掌柜气泡（页面上那种）", .v7Serial)
struct SmallKeeperBubblePageTests {

    private static let style = STType.sans(.medium, 13, lh: 1.55)
    private static let boldStyle = STType.sans(.black, 13, lh: 1.55)
    private static var boldFont: Font { boldStyle.font }
    private static let boldColor = Color.green

    /// 07 英掌柜带路那一句（`ReceiptCopy.draftLine` 的英文 + 店名加粗）。
    private static let line07 = STStripPart("\"Starbucks 32\": taking you to the Coffee shop. Name and time are filled in; check and pay.", bold: ["Coffee shop"])
    /// 72 英关于页掌柜那一段（`AboutPrivacyCopy.keeperLine`，美国那一句；加粗两截 `off` / `on`）。
    private static var line72: STStripPart {
        let l = AboutPrivacyCopy.keeperLine(lang: "en")
        return STStripPart(l.text, bold: l.bold)
    }

    private func rows(_ text: String, in maxWidth: CGFloat, orphans: Bool = false) -> [String] {
        SmallFoldRows.rows(text, Self.style, in: maxWidth, orphans: orphans)
    }

    /// 窄屏那一支真画出来的三张：窄屏的视图 / 一段一段摆（`STFoldLines`）/ 原来的 `Text`。
    private func drawn(_ part: STStripPart, width: CGFloat) throws -> (narrow: Data, folded: Data, original: Data, wide: Data) {
        let narrow = try #require(SmallFoldRows.render(STKeeperBubbleText(text: part, boldColor: Self.boldColor), width: width))
        let folded = try #require(SmallFoldRows.render(
            STFoldLines(atoms: STFold.atoms(part.text), style: Self.style, label: part.text, avoidOrphan: true,
                        rich: STFoldRich(part.text, bold: part.bold, color: Self.boldColor, font: Self.boldFont, boldStyle: Self.boldStyle)), width: width))
        let original = try #require(SmallFoldRows.render(
            STRich.text(STRich.runs(part.text, bold: part.bold), boldFont: Self.boldFont, boldColor: Self.boldColor).stType(Self.style), width: width))
        let wide = try #require(SmallFoldRows.render(STKeeperBubbleText(text: part, boldColor: Self.boldColor), width: width, narrow: false))
        let tag = "\(Int(width))-\(part.text.prefix(6).filter { $0.isLetter })"
        Attachment.record(narrow, named: "x3-\(tag)-narrow.png")
        Attachment.record(folded, named: "x3-\(tag)-folded.png")
        Attachment.record(original, named: "x3-\(tag)-original.png")
        return (narrow, folded, original, wide)
    }

    // MARK: 393（字宽 283）：末行不留孤字

    @Test func line07On393EndsOnAndPayNotOnPay() {
        let s = Self.line07.text
        let plain = rows(s, in: 283)
        #expect(plain.count == 3)
        #expect(plain.last == "pay.")
        let fixed = rows(s, in: 283, orphans: true)
        #expect(fixed.count == 3)
        #expect(fixed.last == "and pay.")
    }

    @Test func line72On393EndsOnNeverDoNotOnDo() {
        let s = Self.line72.text
        #expect(s.hasSuffix("never do."))
        let plain = rows(s, in: 283)
        #expect(plain.last == "do.")
        let fixed = rows(s, in: 283, orphans: true)
        #expect(fixed.count == plain.count)
        #expect(fixed.last == "never do.")
        // 「built-in」是一整块：任何一行都不以「built-」结尾
        #expect(fixed.allSatisfy { !$0.hasSuffix("built-") })
    }

    @Test func the393DrawingIsTheFoldedOneNotTheSystemWrap() throws {
        // 393：系统折出来末行是孤词（07「pay.」、72「do.」），窄屏的视图接管 = 画的是一段一段摆的那一支
        for part in [Self.line07, Self.line72] {
            let d = try drawn(part, width: 283)
            #expect(SmallFoldRows.diffPixels(d.narrow, d.folded) == 0)
            #expect(SmallFoldRows.diffPixels(d.narrow, d.original) > 50)
            // 505：宽屏（环境值 stNarrow = false）同一个宽里系统也折坏了（末行孤词）⇒ 宽屏判法同样接管
            #expect(SmallFoldRows.diffPixels(d.wide, d.folded) == 0)
        }
    }

    // MARK: SE（字宽 265）：系统折得合规（07 末行「and pay.」、72 末行「…never do.」），留原视图，一个像素不动

    @Test func onSETheSystemWrapIsKeptWhenItIsAlreadyCompliant() throws {
        // 07：SE 第 2 行排到「…check」，末行「and pay.」；72：SE 九行，末行「backups and receipt photos never do.」，「built-in」在第 4 行中间
        for part in [Self.line07, Self.line72] {
            let d = try drawn(part, width: 265)
            #expect(SmallFoldRows.diffPixels(d.narrow, d.original) == 0)
        }
        #expect(rows(Self.line07.text, in: 265).last == "and pay.")
        #expect((rows(Self.line72.text, in: 265).last ?? "").hasSuffix("never do."))
    }

    @Test func line72KeepsTheOriginalOnSEOnlyBecauseOfWhenSplit() {
        // 72 英「built-in」在 SE 上第 4 行中间：`.whenSplit` 才留得住原视图；旧判法（`.always`：带连字符又放不下一行一律接管）会把它接管、整段变样
        let atoms = STFold.atoms(Self.line72.text)
        let ws = atoms.map { STMeasure.width($0.text, Self.style) }
        let gap = STMeasure.width("a a", Self.style) - 2 * STMeasure.width("a", Self.style)
        let dot = STMeasure.width("·", Self.style)
        let host = UIHostingController(rootView: STRich.text(STRich.runs(Self.line72.text, bold: Self.line72.bold), boldFont: Self.boldFont,
                                                             boldColor: Self.boldColor).stType(Self.style))
        let size = host.sizeThatFits(in: CGSize(width: 265, height: 10_000))
        let one = UIHostingController(rootView: STRich.plain("a").stType(Self.style)).sizeThatFits(in: CGSize(width: 10_000, height: 10_000)).height
        let lines = max(1, Int((size.height / one).rounded()))
        let cuts = STFold.hyphenCuts(atoms: atoms) { STMeasure.width($0, Self.style) }
        let always = STFold.keepsNaturalWrap(atoms: atoms, widths: ws, space: gap, dotWidth: dot, maxWidth: 265, avoidOrphan: true,
                                             measuredLines: lines, measuredWidth: size.width)
        let whenSplit = STFold.keepsNaturalWrap(atoms: atoms, widths: ws, space: gap, dotWidth: dot, maxWidth: 265, avoidOrphan: true,
                                                measuredLines: lines, measuredWidth: size.width, hyphenCuts: cuts)
        #expect(!always)
        #expect(whenSplit)
    }

    // MARK: 402 及更宽 / 放得下一行：和原来一样

    @Test func fitsOnOneLineKeepsTheOriginalHeight() {
        let part = STStripPart("Name and time are filled in.", bold: ["Name"])
        let a = SmallFoldRows.height(STKeeperBubbleText(text: part, boldColor: Self.boldColor), width: 400)
        let b = SmallFoldRows.height(STKeeperBubbleText(text: part, boldColor: Self.boldColor), width: 400, narrow: false)
        #expect(a == b)
        // 402 的字宽 292：07 两行、末行完整（原来就不孤），两种环境值一样高
        let c = SmallFoldRows.height(STKeeperBubbleText(text: Self.line07, boldColor: Self.boldColor), width: 292)
        let d = SmallFoldRows.height(STKeeperBubbleText(text: Self.line07, boldColor: Self.boldColor), width: 292, narrow: false)
        #expect(c == d)
    }

    @Test func the393FoldKeepsTheLineCount() {
        // 接管之后行数不变（07 三行、72 同系统折的行数），卡片高不变
        for part in [Self.line07, Self.line72] {
            let narrow = SmallFoldRows.height(STKeeperBubbleText(text: part, boldColor: Self.boldColor), width: 283)
            let old = SmallFoldRows.height(STKeeperBubbleText(text: part, boldColor: Self.boldColor), width: 283, narrow: false)
            #expect(abs(narrow - old) < 0.6)
        }
    }

    // MARK: 句子中间夹着「 · 」的整句（06 屏：「吃饭铺本月 £388 · 12 次，上次是昨天…」）不按 W1 接管

    @Test func aSentenceWithADotInTheMiddleIsNotTakenOverByW1() throws {
        // 掌柜气泡是整句的话（W2）：句子中间的「 · 」不是一行用「 · 」连起来的小字。系统折得合规（末行不孤）就留原视图，393 上和改前一个像素不差（改前版把它当 W1 接管，中文多出一行、整屏下挪 30 点）
        let zh = STStripPart("吃饭铺本月 £388 · 12 次，上次是昨天 Nando's。这家店没定额度，本月电力还剩 £318。付完我给你打小票。", bold: ["£388", "£318"])
        let en = STStripPart("Food shop this month: £388 · 12 visits, last one yesterday at Nando's. No limit on this shop; monthly power left: £318. Pay and I'll print your receipt.", bold: ["£388", "£318"])
        for (part, english) in [(zh, false), (en, true)] {
            let narrow = try #require(SmallFoldRows.render(STKeeperBubbleText(text: part, boldColor: Self.boldColor), width: 283, english: english))
            let original = try #require(SmallFoldRows.render(
                STRich.text(STRich.runs(part.text, bold: part.bold), boldFont: Self.boldFont, boldColor: Self.boldColor).stType(Self.style), width: 283, english: english))
            #expect(SmallFoldRows.diffPixels(narrow, original) == 0)
        }
    }
}
