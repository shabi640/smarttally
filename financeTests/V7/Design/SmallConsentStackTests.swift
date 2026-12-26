//
//  SmallConsentStackTests.swift
//  下一版 · 小屏兼容档（compact-switch）件 3：
//   · 联网同意卡「会发出去」那五小行（`KeeperCardKVStack` → `KeeperCardKVLineText`）窄屏上末行不留孤字（W2）：393 中文第 5 小行「…给掌柜 AI 定」/「店」⇒「…给掌柜 AI」/「定店」（不拆「掌柜 AI」，设计 D / 3），
//     SE 英文第 1 小行「…this chat's earlier」/「turns」⇒「…this chat's」/「earlier turns」（88 中 / 英）；
//   · 答案黑卡大数旁边那一句（`KeeperAnswerBigLine` → `KeeperAnswerSideText`）窄屏上只在「 · 」后折（W1）：79 英「39 receipts · newest first」⇒「39 receipts ·」/「newest first」。
//  可用宽：同意卡里字宽 = 卡内宽（393 → 287、SE 375 → 269、402 → 296，I/plan.md A4 量过）；大数旁的字宽 = 卡内宽 285 − 大数「£1,063.93」130.21 − 间隔 10 = 144.79（393）/ 126.79（SE）/ 153.79（402）。
//  纯函数部分按真实字体量宽（`SmallFoldRows.rows`）；判「接管还是留原视图」真画出来比像素（`SmallFoldRows.render`）：和一段一段摆的那一支（`STFoldLines`）一样 = 接管，和原来的 `Text` 一样 = 留原视图。
//  跑法：bash scripts/v7/test.sh financeTests/SmallConsentStackTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 同意卡上下排小行 / 答案卡大数旁的字", .v7Serial)
struct SmallConsentStackTests {

    // MARK: 同意卡「会发出去」五小行

    private func lines(_ lang: String) -> [String] { AssistantConsentCopy.sentLines(lang) }
    private func style(_ en: Bool) -> STType { KeeperConsentType.value(english: en) }

    private func rows(_ text: String, english: Bool, in width: CGFloat, orphans: Bool = false) -> [String] {
        SmallFoldRows.rows(text, style(english), in: width, orphans: orphans)
    }

    /// 末行是不是孤字：中文 = 只剩一个汉字（带不带标点都算）；英文 = 只剩一个 ≤ 6 个字母的词或一个数。
    private func endsOnAnOrphan(_ last: String, english: Bool) -> Bool {
        if english { return !last.contains(" ") && STFold.isOrphan(STFold.classify(last)) }
        return last.filter { !STFold.closePunct.contains($0) }.count < 2
    }

    @Test func chineseFifthLineEndsOnDingDianNotOnDianAt393() {
        // 88 中第 5 小行「刷卡记的账：没有规则的商家名和你的店名，给掌柜 AI 定店」：卡内宽 287，系统折出来「…给掌柜 AI 定」/「店」（孤字）
        let s = lines("zh-Hans")[4]
        #expect(s.hasSuffix("给掌柜 AI 定店"))
        let plain = rows(s, english: false, in: 287)
        #expect(plain.count == 2)
        #expect(plain.last == "店")
        let fixed = rows(s, english: false, in: 287, orphans: true)
        #expect(fixed.count == 2)
        #expect(fixed.first?.hasSuffix("给掌柜 AI") == true)     // 不拆「掌柜 AI」
        #expect(fixed.last == "定店")
    }

    @Test func chineseFifthLineStaysOnOneLineAt402() {
        // 402（卡内宽 296）一行排下（289.83）
        let s = lines("zh-Hans")[4]
        #expect(rows(s, english: false, in: 296).count == 1)
    }

    @Test func englishFirstLineKeepsEarlierTurnsTogetherOnSE() {
        // 88 英第 1 小行「What you say: this message and this chat's earlier turns」：SE（卡内宽 269）系统折成「…earlier」/「turns」
        let s = lines("en")[0]
        #expect(s.hasSuffix("this chat's earlier turns"))
        let plain = rows(s, english: true, in: 269)
        #expect(plain.count == 2)
        #expect(plain.last == "turns")
        let fixed = rows(s, english: true, in: 269, orphans: true)
        #expect(fixed.count == 2)
        #expect(fixed.first?.hasSuffix("this chat's") == true)
        #expect(fixed.last == "earlier turns")
        // 393 / 402（287 / 296）一行排下（280.50）
        #expect(rows(s, english: true, in: 287).count == 1)
        #expect(rows(s, english: true, in: 296).count == 1)
    }

    @Test func noSmallLineEndsOnAnOrphanOnTheNarrowWidths() {
        for (lang, english) in [("zh-Hans", false), ("en", true)] {
            for width in [269.0, 287.0] as [CGFloat] {
                for s in lines(lang) {
                    let fixed = rows(s, english: english, in: width, orphans: true)
                    #expect(!endsOnAnOrphan(fixed.last ?? "", english: english), "末行不能是孤字")
                }
            }
        }
    }

    // 判接管还是留原视图（真画出来比像素）

    private func drawn(_ line: String, english: Bool, width: CGFloat) throws -> (narrow: Data, folded: Data, original: Data, wide: Data) {
        let st = style(english)
        let narrow = try #require(SmallFoldRows.render(KeeperCardKVLineText(line: line, style: st), width: width, english: english))
        let folded = try #require(SmallFoldRows.render(STFoldLines(atoms: STFold.atoms(line), style: st, label: line, avoidOrphan: true), width: width, english: english))
        let original = try #require(SmallFoldRows.render(STRich.plain(line).stType(st), width: width, english: english))
        let wide = try #require(SmallFoldRows.render(KeeperCardKVLineText(line: line, style: st), width: width, narrow: false, english: english))
        return (narrow, folded, original, wide)
    }

    @Test func chineseFifthLineOn393TakesOverAndOnSEKeepsTheSystemWrap() throws {
        let s = lines("zh-Hans")[4]
        // 393：系统折出来末行孤「店」⇒ 接管，画的是一段一段摆的那一支
        let a = try drawn(s, english: false, width: 287)
        #expect(SmallFoldRows.diffPixels(a.narrow, a.folded) == 0)
        #expect(SmallFoldRows.diffPixels(a.narrow, a.original) > 50)
        // 505（小屏这一轮）：宽屏判法在同一个宽里也看出系统折坏了（末行孤「店」）⇒ 同样接管（402 及更宽放得下 / 折得合规 / 判不准 = 原视图，见下面 402 那一条）
        #expect(SmallFoldRows.diffPixels(a.wide, a.folded) == 0)
        // SE（269）：系统自己折成「…AI」/「定店」，合规，留原视图
        let b = try drawn(s, english: false, width: 269)
        #expect(SmallFoldRows.diffPixels(b.narrow, b.original) == 0)
        // 402（296）：一行，原视图
        let c = try drawn(s, english: false, width: 296)
        #expect(SmallFoldRows.diffPixels(c.narrow, c.original) == 0)
    }

    @Test func englishFirstLineOnSETakesOverAndOn393KeepsTheOriginal() throws {
        let s = lines("en")[0]
        let se = try drawn(s, english: true, width: 269)
        #expect(SmallFoldRows.diffPixels(se.narrow, se.folded) == 0)
        #expect(SmallFoldRows.diffPixels(se.narrow, se.original) > 50)
        let w393 = try drawn(s, english: true, width: 287)
        #expect(SmallFoldRows.diffPixels(w393.narrow, w393.original) == 0)
    }

    @Test func theStackHasTheSameHeightWhereTheFoldKeepsTheLineCount() {
        // 窄屏接管之后行数不变（88 中第 5 小行两行、88 英第 1 小行两行），整个上下排的块一样高；402 及更宽（stNarrow = false）还是原来的
        for (lang, english, width) in [("zh-Hans", false, 287.0), ("zh-Hans", false, 269.0), ("en", true, 269.0), ("en", true, 287.0)] as [(String, Bool, CGFloat)] {
            let v = KeeperCardKVStack(label: english ? "Sent" : "会发出去", lines: lines(lang))
            let narrow = SmallFoldRows.height(v, width: width, english: english)
            let old = SmallFoldRows.height(v, width: width, narrow: false, english: english)
            #expect(abs(narrow - old) < 0.6)
        }
    }

    // MARK: 答案黑卡大数旁边那一句

    private static let sideStyle = STType.sans(.medium, 12, lh: 1.45)
    private static let sideBold = STType.sans(.black, 12, lh: 1.45)
    private static let side = KeeperSay("39 receipts · newest first", bold: ["39 receipts"])

    private func sideRows(_ s: String, in width: CGFloat) -> [String] {
        SmallFoldRows.rows(s, Self.sideStyle, in: width)
    }

    @Test func sideLineBreaksOnlyAfterTheDot() {
        // 79 英「39 receipts · newest first」：整句 149.16；393 大数旁 144.79、SE 126.79 都放不下 ⇒ 「39 receipts ·」/「newest first」，「newest」「first」不拆
        let s = Self.side.text
        let whole = STMeasure.width(s, Self.sideStyle)
        #expect(whole > 144.79 && whole < 153.79)
        for w in [144.79, 126.79] as [CGFloat] {
            #expect(sideRows(s, in: w) == ["39 receipts ·", "newest first"])
        }
        // 402（153.79）一行
        #expect(sideRows(s, in: 153.79) == [s])
    }

    @Test func chineseSideLineFitsOnOneLine() {
        // 中文大数是 38 号字，旁边「39 张 · 新的在上」一行放得下（129.5：SE 上最窄）
        let s = "39 张 · 新的在上"
        #expect(STMeasure.width(s, Self.sideStyle) < 129.5)
        #expect(sideRows(s, in: 129.5) == [s])
    }

    private func drawnSide(_ say: KeeperSay, width: CGFloat) throws -> (narrow: Data, folded: Data, original: Data, wide: Data) {
        let color = Color.green
        let narrow = try #require(SmallFoldRows.render(KeeperAnswerSideText(text: say, boldColor: color), width: width))
        let folded = try #require(SmallFoldRows.render(
            STFoldLines(atoms: STFold.atoms(say.text), style: Self.sideStyle, label: say.text, avoidOrphan: false,
                        rich: STFoldRich(say.text, bold: say.bold, color: color, font: Self.sideBold.font, boldStyle: Self.sideBold)), width: width))
        let original = try #require(SmallFoldRows.render(
            STRich.text(STRich.runs(say.text, bold: say.bold), boldFont: Self.sideBold.font, boldColor: color).stType(Self.sideStyle), width: width))
        let wide = try #require(SmallFoldRows.render(KeeperAnswerSideText(text: say, boldColor: color), width: width, narrow: false))
        return (narrow, folded, original, wide)
    }

    @Test func sideLineOn393AndSETakesOverAndOn402KeepsTheOriginal() throws {
        for w in [144.79, 126.79] as [CGFloat] {
            let d = try drawnSide(Self.side, width: w)
            #expect(SmallFoldRows.diffPixels(d.narrow, d.folded) == 0)
            #expect(SmallFoldRows.diffPixels(d.narrow, d.original) > 50)
            // 505：宽屏判法在这个窄的可用宽里同样接管（系统折成「…newest」/「first」，违规）
            #expect(SmallFoldRows.diffPixels(d.wide, d.folded) == 0)
        }
        let d402 = try drawnSide(Self.side, width: 153.79)
        #expect(SmallFoldRows.diffPixels(d402.narrow, d402.original) == 0)
        // 402（stNarrow = false）一行放得下：和原视图像素一样
        #expect(SmallFoldRows.diffPixels(d402.wide, d402.original) == 0)
    }

    @Test func sideLineKeepsTwoLinesSoTheCardHeightDoesNotChange() {
        // 接管之后和系统折出来一样是两行（系统「…newest」/「first」）：卡片高不变
        for w in [144.79, 126.79] as [CGFloat] {
            let narrow = SmallFoldRows.height(KeeperAnswerSideText(text: Self.side, boldColor: .green), width: w)
            let old = SmallFoldRows.height(KeeperAnswerSideText(text: Self.side, boldColor: .green), width: w, narrow: false)
            #expect(abs(narrow - old) < 0.6)
        }
    }
}
