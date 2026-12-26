//
//  SmallKeeperBubbleTests.swift
//  下一版 · 小屏 148 第三批（设计 DA §3，D1 Q10 / Q11 / Q13，所有者已点头）：聊天里你的那句话和掌柜的话，窄屏上末行不留孤字（W2，用户自己那句也算）
//  纯函数部分按真实字体量宽（`SmallFoldRows.rows` = `STMeasure` 量宽 + `STFold.flow`）喂可用宽；聊天栏宽 = 屏宽 − 左边距 16 − 右边的频道条 62（375 → 297、393 → 315；
//  只在 393 上出的毛病按 393 的宽断言，D1 Q2）。排版部分（UIHostingController）：窄屏放得下 = 原来的高、放不下才变高；402 及更宽（`stNarrow` = false）原来的视图不动。
//  跑法：bash scripts/v7/test.sh financeTests/SmallKeeperBubbleTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 聊天气泡", .v7Serial)
struct SmallKeeperBubbleTests {

    private func rows(_ text: String, _ style: STType, blocks: [String] = [], in maxWidth: CGFloat, orphans: Bool = false) -> [String] {
        SmallFoldRows.rows(text, style, blocks: blocks, in: maxWidth, orphans: orphans)
    }

    private func height<V: View>(_ v: V, width: CGFloat, narrow: Bool = true, english: Bool = true) -> CGFloat {
        SmallFoldRows.height(v, width: width, narrow: narrow, english: english)
    }

    @Test func youLineNeverEndsOnTheLoneAmount() {
        // 93 / 94 英用户那句（只在 393 上出）：「…I owe him 24」末行不许只剩「24」（你的那句：栏宽 315 − 2 × 15 = 285）
        let s = "Nando's split four ways, Li paid, I owe him 24"
        let style = STType.sans(.bold, 13, lh: 1.4)
        let plain = rows(s, style, in: 285)
        #expect(plain.last == "24")
        let fixed = rows(s, style, in: 285, orphans: true)
        #expect(fixed.last == "him 24")
        #expect(fixed.count == plain.count)
    }

    @Test func sayBubbleNeverEndsOnAShortWordOrAnAmount() {
        let style = STType.sans(.medium, 12, lh: 1.5)
        // 79 英「…, £1,063.93 in total.」（393：气泡里字宽 315 − 32 − 10 − 24 = 249）
        let a = rows("39 Tesco receipts this year, £1,063.93 in total.", style, in: 249, orphans: true)
        #expect(a.last != "total.")
        #expect((a.last ?? "").split(separator: " ").count >= 2)
        // 98 英「Undone. The Starbucks one is back to £32.00.」
        let b = rows("Undone. The Starbucks one is back to £32.00.", style, in: 249, orphans: true)
        #expect(b.last != "£32.00.")
        // 202 英问句「Three coffee receipts this month. Which one?」
        let c = rows("Three coffee receipts this month. Which one?", style, in: 249, orphans: true)
        #expect(c.last != "one?")
    }

    @Test func chineseSayBubbleNeverEndsOnASingleCharacter() {
        let style = STType.sans(.medium, 12.5, lh: 1.5)
        for w in [231.0, 249.0, 267.0] {
            for s in ["开新店那页填好了，选个图标按「开张」。", "周回顾没有了，每期的月结单还在，要看吗？", "10 月 50 镑以上的有 7 张，一共 £1,671.99。"] {
                let lines = rows(s, style, in: CGFloat(w), orphans: true)
                let last = lines.last ?? ""
                #expect(last.count >= 2, "末行不能只剩一个字（带标点也算）")
                #expect(!STFold.closePunct.contains(last.first ?? " "))
            }
        }
    }

    @Test func chineseSayBubbleNeverEndsOnTheLoneAmountWithAFullStop() {
        // 80 中（SE：气泡里字宽 297 − 32 − 10 − 24 = 231）：「…一共 / £1,671.99。」⇒「一共 £1,671.99。」
        let style = STType.sans(.medium, 12.5, lh: 1.5)
        let s = "10 月 50 镑以上的有 7 张，一共 £1,671.99。"
        let plain = rows(s, style, in: 231)
        #expect(plain.last == "£1,671.99。")
        #expect(rows(s, style, in: 231, orphans: true).last == "一共 £1,671.99。")
    }

    // MARK: 整句只比可用宽多不到 0.75（393 上 93 / 94 / 189 英）：判成接管，不留系统折出来的孤字

    /// 判「系统折得合不合规」用的几个数（真字体：`STMeasure` 量宽，系统报的宽 / 行数用 `UIHostingController` 量）。
    private struct Verdict {
        var whole: CGFloat                 // 整句一行排开的宽（STMeasure）
        var systemWidth: CGFloat           // 原来的 `Text` 在这个宽里折行时系统报的宽（折成多行时 = 最宽一行，向上取整到像素）
        var systemLines: Int               // 系统实际折了几行
        var firstLine: String              // 按系统的贪心折法排出来的第一行
        var firstLineWidth: CGFloat        // 第一行的字宽（没带行尾空格）
        var firstLineSpacedWidth: CGFloat  // 第一行带一个行尾空格的宽
        var keeps: Bool                    // `keepsNaturalWrap`（带系统报的宽和行数）
        var keepsWithoutWidth: Bool        // 同上，不传系统报的宽
        var report: String
    }

    private func verdict(_ s: String, _ style: STType, width: CGFloat) -> Verdict {
        let atoms = STFold.atoms(s)
        let ws = atoms.map { STMeasure.width($0.text, style) }
        let gap = STMeasure.width("a a", style) - 2 * STMeasure.width("a", style)
        let dot = STMeasure.width("·", style)
        func host<V: View>(_ v: V) -> CGSize {
            UIHostingController(rootView: v).sizeThatFits(in: CGSize(width: width, height: 10_000))
        }
        let size = host(STRich.plain(s).stType(style))
        let one = UIHostingController(rootView: STRich.plain("a").stType(style)).sizeThatFits(in: CGSize(width: 10_000, height: 10_000)).height
        let lines = max(1, Int((size.height / one).rounded()))
        let first = rows(s, style, in: width).first ?? ""
        let firstW = STMeasure.width(first, style)
        let firstSpaced = STMeasure.width(first + " ", style)
        func keeps(_ measuredWidth: CGFloat?) -> Bool {
            STFold.keepsNaturalWrap(atoms: atoms, widths: ws, space: gap, dotWidth: dot, maxWidth: width, avoidOrphan: true,
                                    measuredLines: lines, measuredWidth: measuredWidth)
        }
        let withWidth = keeps(size.width), withoutWidth = keeps(nil)
        let f = { (x: CGFloat) in String(format: "%.4f", Double(x)) }
        let report = "「\(s)」 栏宽 \(width)：整句一行 \(f(STMeasure.width(s, style)))；系统报宽 \(f(size.width))、高 \(f(size.height))、单行高 \(f(one))、行数 \(lines)；"
            + "第一行「\(first)」字宽 \(f(firstW))、带行尾空格 \(f(firstSpaced))；系统报宽 − 第一行字宽 = \(f(size.width - firstW))；"
            + "keepsNaturalWrap（带系统报宽）= \(withWidth)、（不带）= \(withoutWidth)"
        return Verdict(whole: STMeasure.width(s, style), systemWidth: size.width, systemLines: lines, firstLine: first, firstLineWidth: firstW,
                       firstLineSpacedWidth: firstSpaced, keeps: withWidth, keepsWithoutWidth: withoutWidth, report: report)
    }

    @Test func youLineThatOverflowsByAFractionTakesOverOn393() {
        // 93 / 94 英用户那句，393（栏宽 315 − 2 × 15 = 285）：整句一行排开 285.30，只比可用宽多 0.30，+0.75 的宽上一行放得下；系统实际折成「…I owe him」/「24」
        let s = "Nando's split four ways, Li paid, I owe him 24"
        let style = STType.sans(.bold, 13, lh: 1.4)
        let narrow = verdict(s, style, width: 285)
        let se = verdict(s, style, width: 267)
        print("X1 systemWidth 93英 393: \(narrow.report)")
        print("X1 systemWidth 93英 SE: \(se.report)")
        Attachment.record(narrow.report + "\n" + se.report + "\n", named: "x1-93en-system-width.txt")
        #expect(narrow.whole > 285 && narrow.whole <= 285.75)
        #expect(narrow.systemLines == 2)
        #expect(!narrow.keeps)
        #expect(!narrow.keepsWithoutWidth)
        // SE（栏宽 297 − 30 = 267）：系统自己折成「…I owe」/「him 24」，合规，留原视图
        #expect(se.systemLines == 2)
        #expect(se.keeps)
    }

    @Test func sayBubbleThatOverflowsByAFractionTakesOverOn393() {
        // 189 英掌柜那句，393（气泡里字宽 315 − 32 − 10 − 24 = 249）：整句 249.28，多 0.28；系统实际折成「…directions; shown」/「apart.」
        let s = "The 20th had three directions; shown apart."
        let style = STType.sans(.medium, 12, lh: 1.5)
        let narrow = verdict(s, style, width: 249)
        let se = verdict(s, style, width: 231)
        print("X1 systemWidth 189英 393: \(narrow.report)")
        print("X1 systemWidth 189英 SE: \(se.report)")
        Attachment.record(narrow.report + "\n" + se.report + "\n", named: "x1-189en-system-width.txt")
        #expect(narrow.whole > 249 && narrow.whole <= 249.75)
        #expect(narrow.systemLines == 2)
        #expect(!narrow.keeps)
        #expect(!narrow.keepsWithoutWidth)
        // SE（297 − 66 = 231）：三个宽都是两行、末行孤词，接管
        #expect(se.systemLines == 2)
        #expect(!se.keeps)
    }

    @Test func fitsOnOneLineKeepsTheOriginalHeight() {
        let say = KeeperSay("Undone. The Starbucks one is back to £32.00.", bold: ["£32.00"])
        let wide = height(KeeperSayText(say: say, size: 12, boldColor: .green), width: 400)
        let old = height(KeeperSayText(say: say, size: 12, boldColor: .green), width: 400, narrow: false)
        #expect(wide == old)
        // 窄到折行：比一行高
        #expect(height(KeeperSayText(say: say, size: 12, boldColor: .green), width: 150) > wide + 10)
        let you = height(KeeperYouLineText(text: "Starbucks 32", style: .sans(.bold, 13, lh: 1.4)), width: 285)
        #expect(you == height(KeeperYouLineText(text: "Starbucks 32", style: .sans(.bold, 13, lh: 1.4)), width: 285, narrow: false))
    }
}
