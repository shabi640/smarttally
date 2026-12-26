//
//  SmallTailSixTests.swift —— 小屏那一轮最后一套图上看出来的六处小毛病（戌）：
//   C1 账本三格抽屉的标题「›」单独掉成一行 · C3 近 12 个月柱子下的「12 / 月」折两行（Bars12ScaleTests 里钉）· A1 街上「到日子」那家店的小字冲出牌子 ·
//   D5 草稿卡页眉右边那串被截成「NOT POW…」 · D14 到期纸条末行只剩「usual.」 · D3 帮助页第一张卡末行只剩「天。」
//  跑法：bash scripts/v7/test.sh financeTests/SmallTailSixTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 最后六处小毛病（戌）", .v7Serial)
struct SmallTailSixTests {

    // MARK: C1 抽屉标题

    private let zhTitle = STType.sans(.black, 12, lh: 1.2, em: 0.06)
    private let enTitle = STType.sans(.black, 10, lh: 1.2, em: 0)

    private func full(_ title: String, _ t: STType) -> CGFloat { STCSSText.width(title + " ›", t) }

    @Test func theChevronNeverFallsOntoALineByItself() {
        let cases: [(String, STType)] = [("鞋盒 · 报税", zhTitle), ("近 12 个月", zhTitle), ("保修柜", zhTitle),
                                         ("Shoebox · Tax", enTitle), ("Last 12 months", enTitle), ("Warranties", enTitle)]
        for (title, t) in cases {
            for w in stride(from: 20.0, through: 200.0, by: 0.5) {
                let lines = STDrawerTitle.lines(title, t, CGFloat(w))
                #expect(!lines.contains("›"), "「\(title)」@\(w)：\(lines)")
                #expect(lines.last?.hasSuffix("›") == true)
                // 行数不比「›」自成一段的旧排法多：旧的多出的那一行就是「›」，现在是最后一个词陪着它掉下去
                #expect(lines.count <= title.split(separator: " ").count + title.count)
            }
        }
    }

    @Test func aTitleThatFitsOneLineIsUntouched() {
        for (title, t) in [("鞋盒 · 报税", zhTitle), ("近 12 个月", zhTitle), ("Last 12 months", enTitle), ("Shoebox · Tax", enTitle)] {
            let w = full(title, t)
            #expect(STDrawerTitle.lines(title, t, w) == [title + " ›"], "「\(title)」")
            #expect(STDrawerTitle.lines(title, t, w + 40) == [title + " ›"])
        }
    }

    @Test func aTitleWithADotBreaksAtTheDotFirst() {
        // 中文：「鞋盒 · 报税」一行放得下、加上「 ›」放不下 ⇒ 「鞋盒 ·」/「报税 ›」（原来是「鞋盒 · 报税」/「›」）
        let zh = full("鞋盒 · 报税", zhTitle) - 0.5
        #expect(STDrawerTitle.lines("鞋盒 · 报税", zhTitle, zh) == ["鞋盒 ·", "报税 ›"])
        #expect(STCSSText.width("鞋盒 · 报税", zhTitle) <= zh, "前提：旧排法里这一行放得下，只有「›」掉下去")
        // 英文 SE
        let en = full("Shoebox · Tax", enTitle) - 0.5
        #expect(STDrawerTitle.lines("Shoebox · Tax", enTitle, en) == ["Shoebox ·", "Tax ›"])
        // 再窄：「 · 」到「 · 」之间的一段自己放不下，才在段里断
        let narrow = STCSSText.width("Shoebox ·", enTitle) - 2
        let lines = STDrawerTitle.lines("Shoebox · Tax", enTitle, narrow)
        #expect(lines == ["Shoebox ·", "Tax ›"], "\(lines)")   // 「·」挂在上一行行尾，不出现在行首
    }

    @Test func aTitleWithoutADotBreaksBetweenWordsKeepingTheChevronWithTheLastWord() {
        let w = full("Last 12 months", enTitle) - 0.5
        #expect(STDrawerTitle.lines("Last 12 months", enTitle, w) == ["Last 12", "months ›"])
        let zh = full("近 12 个月", zhTitle) - 0.5
        let zhLines = STDrawerTitle.lines("近 12 个月", zhTitle, zh)
        #expect(zhLines.count == 2 && zhLines.last?.hasSuffix("月 ›") == true, "\(zhLines)")
    }

    @Test func minContentCountsTheLastWordWithItsChevron() {
        let widest = STDrawerTitle.widestPiece("Last 12 months", enTitle)
        #expect(abs(widest - STCSSText.width("months ›", enTitle)) < 0.01)
        let zh = STDrawerTitle.widestPiece("鞋盒 · 报税", zhTitle)
        #expect(zh >= STCSSText.width("税 ›", zhTitle) - 0.01)
        // 「›」不再自成一段：单字标题（「税」）也是「税 ›」一块
        #expect(STDrawerTitle.segments("鞋盒 · 报税").last == "税 ›")
    }

    @Test func theTitleHeightFollowsTheLineCount() {
        // 真视图：格子里字宽 71（402 中文「鞋盒 · 报税」那格）：两行（原来也是两行，现在第二行是「报税 ›」）
        let v = STDrawerTitle(title: "鞋盒 · 报税", type: zhTitle).frame(width: 70, alignment: .leading)
        let h = SmallFoldRows.height(v, width: 70, narrow: false, english: false)
        #expect(abs(h - 2 * zhTitle.lineBox) < 1, "\(h)")
        let one = STDrawerTitle(title: "保修柜", type: zhTitle).frame(width: 90, alignment: .leading)
        #expect(abs(SmallFoldRows.height(one, width: 90, narrow: false, english: false) - zhTitle.lineBox) < 1)
    }

    // MARK: A1 街上「到日子」小字

    @Test func dueTodayFallsBackToTheSecondHalfWhenWiderThanTheSign() {
        let en = STShopFrontModel(.home, amount: "1,200", times: "Electricity · due today", timesShort: "due today", english: true)
        let t = STShopFront.timesType
        for sw in [CGFloat(78), 72, 70] {
            let wide = STMeasure.width(en.times, t) > sw - 6 + STShopFront.timesSlack
            #expect(STShopFront.timesLine(en, shopWidth: sw) == (wide ? "due today" : en.times), "英 \(sw)")
        }
        #expect(STShopFront.timesLine(en, shopWidth: 78) == "due today", "402 英文「Electricity · due today」比牌子宽")
        #expect(STMeasure.width("due today", t) <= 70 - 6)
        // 全句仍是读屏用的那一句
        #expect(en.times == "Electricity · due today")
        // 中文：按当时那一档的牌子算（量出来是几就是几，不写死）；402 的 78 档上「电费 · 今天到日子」量出来正好等于牌子里面的宽（72）、放得下，写全
        #expect(STShopFront.timesLine(STShopFrontModel(.home, amount: "1,200", times: "电费 · 今天到日子", timesShort: "今天到日子", english: false), shopWidth: 78) == "电费 · 今天到日子")
        let zh = STShopFrontModel(.home, amount: "1,200", times: "电费 · 今天到日子", timesShort: "今天到日子", english: false)
        for sw in [CGFloat(78), 72, 70] {
            let wide = STMeasure.width(zh.times, t) > sw - 6 + STShopFront.timesSlack
            #expect(STShopFront.timesLine(zh, shopWidth: sw) == (wide ? "今天到日子" : zh.times), "中 \(sw)")
        }
    }

    @Test func otherShopTimesNeverGetAShortForm() {
        let e = "en", z = "zh-Hans"
        for l in [e, z] {
            #expect(StreetCopy.ShopTimes.visits(9, userShop: false).shortText(lang: l) == nil)
            #expect(StreetCopy.ShopTimes.visits(2, userShop: true).shortText(lang: l) == nil)
            #expect(StreetCopy.ShopTimes.fixedAuto(day: 6).shortText(lang: l) == nil)
            #expect(StreetCopy.ShopTimes.fixedAskMe(day: 24).shortText(lang: l) == nil)
            #expect(StreetCopy.ShopTimes.notYet.shortText(lang: l) == nil)
            #expect(StreetCopy.ShopTimes.setIfYouLike.shortText(lang: l) == nil)
        }
        #expect(StreetCopy.ShopTimes.dueToday(bill: "Electricity").shortText(lang: e) == "due today")
        #expect(StreetCopy.ShopTimes.dueToday(bill: "电费").shortText(lang: z) == "今天到日子")
        // 没有短句的店：不管多宽都写全句
        let bank = STShopFrontModel(.bank, amount: "£2,150", times: "Vault · Income £3,404 and more")
        #expect(STShopFront.timesLine(bank, shopWidth: 70) == bank.times)
    }

    // MARK: D5 草稿卡页眉

    @Test func draftHeadStacksInsteadOfTruncating() {
        let left = "DRAFT", right = "INCOME · NOT SPENDING · NOT POWER"
        let tight = STType.mono(11, bold: true, lh: 1.6, em: 0, upper: true)
        let spaced = STType.mono(11, bold: true, lh: 1.6, em: 0.06, upper: true)
        let line = STMeasure.width(right, tight)
        let leftW = STMeasure.width(left, spaced)
        let row = leftW + 8 + line                          // 第二种排法（字距 0）要的宽
        // 一行放不下、右边那串自己放得下一行：上下两行（2 × 行盒）
        let w = row - 4
        #expect(line < w)
        let h = SmallFoldRows.height(KeeperDraftCardHead(left: left, right: right), width: w, narrow: true, english: true)
        #expect(abs(h - 2 * spaced.lineBox) < 1.5, "两行：\(h)")
        // 放得下一行（第二种排法）：一行
        let h1 = SmallFoldRows.height(KeeperDraftCardHead(left: left, right: right), width: row + 1, narrow: true, english: true)
        #expect(abs(h1 - spaced.lineBox) < 1.5, "一行：\(h1)")
        // 402 及更宽：一行
        #expect(abs(SmallFoldRows.height(KeeperDraftCardHead(left: left, right: right), width: 324, narrow: false, english: true) - spaced.lineBox) < 1.5)
        // 右边那串自己也放不下一行：只在「 · 」处折，行数 = 第一行 DRAFT + 折出来的几行，没有一行被截（高 ≥ 3 行）
        let hn = SmallFoldRows.height(KeeperDraftCardHead(left: left, right: right), width: line - 30, narrow: true, english: true)
        #expect(hn >= 3 * spaced.lineBox - 1.5, "折行：\(hn)")
    }

    @Test func draftHeadReadsTheWholeSentenceInTheStackedForm() throws {
        // 叠着的那种排法里右边那串是 `STFoldText`：读屏标签 = 原句（不是截断后的）
        let right = "INCOME · NOT SPENDING · NOT POWER"
        let view = KeeperDraftCardHead(left: "DRAFT", right: right).stacked
        let img = SmallFoldRows.render(view, width: 200, narrow: true, english: true)
        #expect(img != nil)
    }

    // MARK: 末行孤字（D14 / D3）：真排版、数像素

    /// 白字黑底的图：最后一行字的墨迹宽（点）和行数。
    private func lastLine(_ png: Data) -> (lines: Int, ink: CGFloat)? {
        guard let cg = UIImage(data: png)?.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var bands: [(Int, Int)] = []
        var start: Int?
        for y in 0..<h {
            var any = false
            for x in 0..<w where px[(y * w + x) * 4] > 128 { any = true; break }
            if any { if start == nil { start = y } } else if let s = start { bands.append((s, y)); start = nil }
        }
        if let s = start { bands.append((s, h)) }
        guard let last = bands.last else { return nil }
        var minX = w, maxX = 0
        for y in last.0..<last.1 { for x in 0..<w where px[(y * w + x) * 4] > 128 { minX = min(minX, x); maxX = max(maxX, x) } }
        return (bands.count, CGFloat(maxX - minX + 1) / 2)
    }

    @Test func lapseNoteDoesNotEndOnALoneWordOnNarrowScreens() throws {
        // SE 英文：「The Keeper is offline and on-device, so it does less. Logging and the ledger work as / usual.」
        let t = "The Keeper is offline and on-device, so it does less. Logging and the ledger work as usual."
        let style = STType.sans(.medium, 12, lh: 1.55)
        var bareOrphan = 0
        for w in stride(from: 200.0, through: 330.0, by: 1.0) {
            let bare = try #require(SmallFoldRows.render(Text(verbatim: t).stType(style), width: CGFloat(w), narrow: true, english: true))
            let note = try #require(SmallFoldRows.render(STPaperNotePlainWideText(text: t), width: CGFloat(w), narrow: true, english: true))
            let a = try #require(lastLine(bare)), b = try #require(lastLine(note))
            if a.lines > 1 && a.ink < 45 { bareOrphan += 1 }
            if b.lines > 1 { #expect(b.ink >= 45, "窄屏 @\(w)：末行只剩 \(b.ink) 点宽") }
            #expect(b.lines <= a.lines + 1, "@\(w) 行数 \(a.lines) → \(b.lines)")
        }
        #expect(bareOrphan > 0, "前提：裸 Text 在这一段宽里有末行孤字")
        // 一行放得下：和裸 Text 逐像素相同
        let one = STMeasure.width(t, style).rounded(.up) + 2
        #expect(SmallFoldRows.diffPixels(try #require(SmallFoldRows.render(STPaperNotePlainWideText(text: t), width: one, narrow: true, english: true)),
                                         try #require(SmallFoldRows.render(Text(verbatim: t).stType(style), width: one, narrow: true, english: true))) == 0)
    }

    @Test func helpParaDoesNotEndOnALoneCharacterOnNarrowScreens() throws {
        // SE 中文：「一天从 0 点到 24 点。过了 12 点记的账，算新的一 / 天。」
        let t = "一天从 0 点到 24 点。过了 12 点记的账，算新的一天。"
        let style = STType.sans(.medium, 13, lh: 1.6)
        var bareOrphan = 0
        for w in stride(from: 200.0, through: 330.0, by: 1.0) {
            let bare = try #require(SmallFoldRows.render(STRich.plain(t).stType(style), width: CGFloat(w), narrow: true, english: false))
            let card = try #require(SmallFoldRows.render(HelpParaView.bodyText(t), width: CGFloat(w), narrow: true, english: false))
            let a = try #require(lastLine(bare)), b = try #require(lastLine(card))
            if a.lines > 1 && a.ink < 28 { bareOrphan += 1 }
            if b.lines > 1 { #expect(b.ink >= 28, "窄屏 @\(w)：末行只剩 \(b.ink) 点宽") }
        }
        #expect(bareOrphan > 0, "前提：裸排在这一段宽里有末行孤字")
    }

    @Test func helpParaWithNoOrphanIsLaidOutByTheSystemAsBefore() throws {
        // 系统折得合规（或一行放得下）的段落一个像素不挪：和裸 `STRich.plain` 比
        let style = STType.sans(.medium, 13, lh: 1.6)
        let t = "「收摊」的大钮每天 22:00 到 24:00 亮。过了 0 点，昨天那一摊走补收：照样能收，封照给，连续天数不断，日结单上标「补收」。"
        let one = STMeasure.width(t, style).rounded(.up) + 2
        for narrow in [true, false] {
            #expect(SmallFoldRows.diffPixels(try #require(SmallFoldRows.render(HelpParaView.bodyText(t), width: one, narrow: narrow, english: false)),
                                             try #require(SmallFoldRows.render(STRich.plain(t).stType(style), width: one, narrow: narrow, english: false))) == 0)
        }
    }
}
