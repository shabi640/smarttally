//
//  SmallPaperNoteTests.swift
//  下一版 · 小屏 148 第三批（设计 DA §3，D1 Q10 / Q11 / Q13，所有者已点头）：纸条（`STPaperNote`）：小标只在「 · 」后折、正文末行不留孤词（W1 / W2；108 中英、01 英「seal.」）
//  纯函数部分按真实字体量宽（`SmallFoldRows.rows` = `STMeasure` 量宽 + `STFold.flow`）喂可用宽；聊天栏宽 = 屏宽 − 左边距 16 − 右边的频道条 62（375 → 297、393 → 315；
//  只在 393 上出的毛病按 393 的宽断言，D1 Q2）。排版部分（UIHostingController）：窄屏放得下 = 原来的高、放不下才变高；402 及更宽（`stNarrow` = false）原来的视图不动。
//  跑法：bash scripts/v7/test.sh financeTests/SmallPaperNoteTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 纸条", .v7Serial)
struct SmallPaperNoteTests {

    private func rows(_ text: String, _ style: STType, blocks: [String] = [], in maxWidth: CGFloat, orphans: Bool = false) -> [String] {
        SmallFoldRows.rows(text, style, blocks: blocks, in: maxWidth, orphans: orphans)
    }

    private func height<V: View>(_ v: V, width: CGFloat, narrow: Bool = true, english: Bool = true) -> CGFloat {
        SmallFoldRows.height(v, width: width, narrow: narrow, english: english)
    }

    @Test func smallLineBreaksOnlyAtTheDotsAndKeepsFirstMonthTogether() {
        // 108 中「SUBSCRIPTION · 掌柜联网 · 首月免费还剩 3 天」：「首月免费」不拆（小标 mono 9、字距 .18em）
        let style = STType.mono(9, lh: 1.4, em: 0.18)
        let s = "SUBSCRIPTION · 掌柜联网 · 首月免费还剩 3 天"
        for w in [120.0, 150.0, 190.0] {
            let lines = rows(s, style, in: CGFloat(w))
            #expect(lines.allSatisfy { !$0.hasSuffix("首月免") && !$0.hasSuffix("首月") && !$0.hasSuffix("首") })
        }
        // 108 英「KEEPER ONLINE · FREE MONTH · 3 DAYS LEFT」不再拆成「3 / DAYS LEFT」
        let e = "KEEPER ONLINE · FREE MONTH · 3 DAYS LEFT"
        let en = rows(e, STType.mono(9, lh: 1.4, em: 0.1), in: 150)
        #expect(en.allSatisfy { !$0.hasSuffix(" 3") && !$0.hasSuffix(" DAYS") })
    }

    @Test func bodyNeverEndsOnAShortWord() {
        // 01 英「昨天没收摊」白卡（D1 Q11）：正文末行不剩「seal.」
        let style = STType.sans(.medium, 12, lh: 1.55)
        let s = "3 receipts £48.50 are all here, just close it up; a late close still earns a seal."
        for w in stride(from: 150.0, through: 260.0, by: 5.0) {
            let lines = rows(s, style, in: CGFloat(w), orphans: true)
            #expect((lines.last ?? "").contains(" "), "末行不能只剩一个词")
        }
    }

    @Test func smallAndBodyFoldOnlyOnNarrow() {
        let small = "KEEPER ONLINE · FREE MONTH · 3 DAYS LEFT"
        let sStyle = STType.mono(9, lh: 1.4, em: 0.1)
        let one = height(STPaperNoteSmall(text: "x", style: sStyle), width: 400)
        let ideal = STMeasure.width(small, sStyle)
        #expect(abs(height(STPaperNoteSmall(text: small, style: sStyle), width: ideal + 6) - one) < 0.01)
        #expect(abs(height(STPaperNoteSmall(text: small, style: sStyle), width: ideal - 40) - 2 * one) < 0.6)
        #expect(height(STPaperNoteSmall(text: small, style: sStyle), width: ideal + 6, narrow: false) == one)
        // 正文：放得下 = 窄屏和 402 一样高
        let part = STStripPart("3 receipts £48.50 are all here.", bold: ["£48.50"])
        let a = height(STPaperNoteText(text: part, size: 12), width: 400)
        let b = height(STPaperNoteText(text: part, size: 12), width: 400, narrow: false)
        #expect(a == b)
    }

    // MARK: 小屏兼容档（compact-switch）件 4：05 英 HOW IT WORKS 第二条 + 108 英提醒纸条的日期整块

    private static let li = STType.sans(.medium, 11, lh: 1.5)

    @Test func howItWorksSecondItemKeepsNoSpendDayTogether() {
        // 05 英第二条「Close up at night = one seal, even on a no-spend day」：纸条在街区栏里，栏宽 315 − 2 × 15 − 圆点那一格 16 = 269（393）、SE 251、402 278
        let s = StreetCopy.firstDayHow(lang: "en").items[1]
        #expect(s == "Close up at night = one seal, even on a no-spend day")
        let plain = rows(s, Self.li, in: 269)
        #expect(plain.count == 2)
        #expect(plain.last == "day")
        let fixed = rows(s, Self.li, in: 269, orphans: true)
        #expect(fixed.count == 2)
        #expect(fixed.last == "no-spend day")
        #expect(fixed.first?.hasSuffix("even on a") == true)
        // SE 一样（系统折出来末行也是孤「day」）
        let se = rows(s, Self.li, in: 251, orphans: true)
        #expect(se.last != "day")
        #expect(se.allSatisfy { !$0.hasSuffix("no-") })
        // 402 一行放得下
        #expect(rows(s, Self.li, in: 278) == [s])
    }

    @Test func noHowItWorksItemEndsOnAnOrphanOnTheNarrowWidths() {
        for (lang, style) in [("en", Self.li), ("zh-Hans", STType.sans(.medium, 12, lh: 1.6))] {
            for item in StreetCopy.firstDayHow(lang: lang).items {
                for w in [251.0, 269.0] as [CGFloat] {
                    let last = rows(item, style, in: w, orphans: true).last ?? ""
                    #expect(lang == "en" ? last.contains(" ") || last.count > 6 : last.count >= 2, "末行不能只剩一个字 / 一个短词")
                }
            }
        }
    }

    @Test func howItWorksItemOn393TakesOverAndOnTheWideScreenKeepsTheOriginal() throws {
        let s = StreetCopy.firstDayHow(lang: "en").items[1]
        let narrow = try #require(SmallFoldRows.render(STPaperNoteItemText(text: s, style: Self.li), width: 269))
        let folded = try #require(SmallFoldRows.render(STFoldLines(atoms: STFold.atoms(s), style: Self.li, label: s, avoidOrphan: true), width: 269))
        let original = try #require(SmallFoldRows.render(STRich.plain(s).stType(Self.li), width: 269))
        let wide = try #require(SmallFoldRows.render(STPaperNoteItemText(text: s, style: Self.li), width: 269, narrow: false))
        #expect(SmallFoldRows.diffPixels(narrow, folded) == 0)
        #expect(SmallFoldRows.diffPixels(narrow, original) > 50)
        #expect(SmallFoldRows.diffPixels(wide, folded) == 0)      // 505：宽屏判法同样接管
        // 402（278）一行：窄屏的视图也是原视图
        let n402 = try #require(SmallFoldRows.render(STPaperNoteItemText(text: s, style: Self.li), width: 278))
        let o402 = try #require(SmallFoldRows.render(STRich.plain(s).stType(Self.li), width: 278))
        #expect(SmallFoldRows.diffPixels(n402, o402) == 0)
    }

    @Test func howItWorksNoteKeepsTheLineCountOn393() {
        // 接管之后两行不变（系统「…no-spend」/「day」也是两行），整张纸条一样高；402（stNarrow = false）照旧
        let how = StreetCopy.firstDayHow(lang: "en")
        let note = STPaperNote(small: how.small, items: how.items)
        let narrow = height(note, width: 315)
        let old = height(note, width: 315, narrow: false)
        #expect(abs(narrow - old) < 0.6)
    }

    @Test func reminderNoteBlocksAreTheDatesThatReallyAppearInTheText() throws {
        let trial = try #require(SubscriptionFixture.trial.snapshot.reminder)
        let at = MockupFixture.date(2026, 11, 28, 10, 5)
        let en = SubscriptionReminderCopy.make(trial, now: at, lang: "en")
        #expect(en.noteBlocks == ["1 Dec", "30 Nov"])
        // 中文正文写「12.01」「11.30」（一整块）：没有要拆不开的两截，空
        let zh = SubscriptionReminderCopy.make(trial, now: at, lang: "zh-Hans")
        #expect(zh.noteBlocks.isEmpty)
        // 优惠价那一种 / 已取消那一种（只有一个日子）
        let offer = try #require(SubscriptionFixture.promo.snapshot.reminder)
        let offerEN = SubscriptionReminderCopy.make(offer, now: MockupFixture.date(2027, 2, 26, 10, 5), lang: "en")
        #expect(offerEN.noteBlocks == ["1 Mar", "28 Feb"])
        let ending = try #require(SubscriptionFixture.cancelled.snapshot.reminder)
        let endingEN = SubscriptionReminderCopy.make(ending, now: MockupFixture.date(2026, 11, 28, 10, 5), lang: "en")
        #expect(endingEN.noteBlocks == [SubFormat.spoken(ending.eventDate, lang: "en")])
        // 每个块都真在正文里
        for c in [en, offerEN, endingEN] { #expect(c.noteBlocks.allSatisfy { c.noteText.contains($0) }) }
    }

    @Test func reminderNoteNeverSplitsTheDatesOn393() throws {
        // 108 英「…to stop, cancel by 30 Nov and pay nothing.」：纸条正文可用宽 393 = 188.67、SE 170.67、402 197.67（Manage 钮左缘 231.67 − 12 − 31）；
        // 改前（不带整块）393 排成「…cancel by 30」/「Nov and pay nothing.」（日期被拆开）
        let trial = try #require(SubscriptionFixture.trial.snapshot.reminder)
        let en = SubscriptionReminderCopy.make(trial, now: MockupFixture.date(2026, 11, 28, 10, 5), lang: "en")
        let style = STType.sans(.medium, 12, lh: 1.55)
        let blocks = en.noteBlocks
        let old393 = rows(en.noteText, style, in: 188.67, orphans: true)
        let new393 = rows(en.noteText, style, blocks: blocks, in: 188.67, orphans: true)
        Attachment.record((old393 + ["---"] + new393).joined(separator: "\n") + "\n", named: "x3-108en-rows.txt")
        #expect(old393.contains { $0.hasSuffix(" 30") }, "改前：「30」和「Nov」被拆开")
        #expect(new393.allSatisfy { !$0.hasSuffix(" 30") && !$0.hasPrefix("Nov") && !$0.hasSuffix(" 1") && !$0.hasPrefix("Dec") })
        #expect(new393.joined(separator: " ") == en.noteText)
        #expect(new393.count == old393.count)
        #expect(old393.suffix(2) == ["stay online; to stop, cancel by 30", "Nov and pay nothing."])
        #expect(new393 == ["From 1 Dec it's £2.99 a month,", "auto-renewing. Do nothing to", "stay online; to stop, cancel by", "30 Nov and pay nothing."])
        // SE / 402：日期本来就在同一行，带不带整块排出来一样
        for w in [170.67, 197.67] as [CGFloat] {
            #expect(rows(en.noteText, style, blocks: blocks, in: w, orphans: true) == rows(en.noteText, style, in: w, orphans: true))
        }
    }

    @Test func reminderNoteOn393IsDrawnWithTheDatesWholeAndKeepsItsHeight() throws {
        let trial = try #require(SubscriptionFixture.trial.snapshot.reminder)
        let en = SubscriptionReminderCopy.make(trial, now: MockupFixture.date(2026, 11, 28, 10, 5), lang: "en")
        let part = STStripPart(en.noteText, bold: en.noteBold)
        let boldFont = STType.sans(.black, 12, lh: 1.55).font
        let with = try #require(SmallFoldRows.render(STPaperNoteText(text: part, size: 12, blocks: en.noteBlocks), width: 188.67))
        let folded = try #require(SmallFoldRows.render(
            STFoldLines(atoms: STFold.atoms(en.noteText, blocks: en.noteBlocks), style: .sans(.medium, 12, lh: 1.55), label: en.noteText, avoidOrphan: true,
                        rich: STFoldRich(en.noteText, bold: en.noteBold, font: boldFont)), width: 188.67))
        // 句里有「auto-renewing.」：窄屏一行放不下一律接管（hyphen: .always）⇒ 画的是一段一段摆的那一支，日期整块
        #expect(SmallFoldRows.diffPixels(with, folded) == 0)
        // 402 及更宽（stNarrow = false）还是原来的 Text，和带不带整块无关
        let wideWith = try #require(SmallFoldRows.render(STPaperNoteText(text: part, size: 12, blocks: en.noteBlocks), width: 197.67, narrow: false))
        let wideWithout = try #require(SmallFoldRows.render(STPaperNoteText(text: part, size: 12), width: 197.67, narrow: false))
        #expect(SmallFoldRows.diffPixels(wideWith, wideWithout) == 0)
        // 行数不变（4 行）：纸条一样高
        let a = height(STPaperNoteText(text: part, size: 12, blocks: en.noteBlocks), width: 188.67)
        let b = height(STPaperNoteText(text: part, size: 12), width: 188.67, narrow: false)
        #expect(abs(a - b) < 0.6)
    }
}
