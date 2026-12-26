//
//  RoundSmallLayoutTests.swift
//  下一版 · 小屏这一轮（所有者 501–508 题 502 / 503 / 504，总控表二：TOTAL 章离金额 6、135 掌柜条灰字）的版式几何。
//
//  钉住：
//  ① 502 `STStrip`：63 英中间那格「Closed 3 · missed 1」的 min-content = 按「 · 」切开最宽的一截；一行放不下只在「 · 」处折，「missed 1」在第二行。
//  ② 503 `STStatementCard` 两层（渲染成像素量）：章中心 y = 上层中心（离卡顶 = 上内边距 + 18）、章中心 x 不变（离右 29 / 夜里 29）、金额右缘 = 右内边距 + 40 / 82、
//     下层两行从左内边起；英文章的字缩到框里（字宽 ≤ 23，两枚不压、比例 = 1）。
//  ③ 504 `STPoster` 说明行：只在「 · 」处折，「no-spend」不拆。
//  ④ 135 `STKeeperHint.tail`：冒号 / 句号 / 只有空格三种；放得下一行时仍是一行（和原来那个 `Text` 同高）。
//  ⑤ TOTAL 行：两枚章那一支（11 屏）第二枚章离金额 ≥ 6（`STReceipt.stamp2Gap`）；只有一枚章的那一支放得下时和 `plainTotalRow` 同高（`SmallStampFitTests` 钉着）。
//  跑法：bash scripts/v7/test.sh financeTests/RoundSmallLayoutTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏这一轮 · 版式几何", .v7Serial)
struct RoundSmallLayoutTests {

    // MARK: 工具

    private func height<V: View>(_ view: V, width: CGFloat, english: Bool = true, scheme: ColorScheme = .dark) -> CGFloat {
        let host = UIHostingController(rootView: view.frame(width: width, alignment: .leading)
            .environment(\.stEnglish, english).environment(\.colorScheme, scheme))
        return host.sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    private struct Pixels {
        var w: Int, h: Int, scale: CGFloat
        var data: [UInt8]
        func rgb(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
            let i = (y * w + x) * 4
            return (Int(data[i]), Int(data[i + 1]), Int(data[i + 2]))
        }
    }

    private func pixels<V: View>(_ view: V, width: CGFloat, english: Bool, scheme: ColorScheme) -> Pixels? {
        let r = ImageRenderer(content: view.frame(width: width)
            .environment(\.stEnglish, english).environment(\.colorScheme, scheme).environment(\.stNarrow, width < 402))
        r.scale = 2
        guard let cg = r.uiImage?.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return Pixels(w: w, h: h, scale: 2, data: data)
    }

    // MARK: ① 502 汇总条

    @Test func dotCutsMinWidthIsTheWidestCutNotTheWidestWord() {
        let type = STType.mono(10, lh: 1.6, em: 0.04)
        let text = "Closed 3 · missed 1"
        let w = STStrip.dotCutsMinWidth(text, type)
        #expect(abs(w - max(STMeasure.width("Closed 3 ·", type), STMeasure.width("missed 1", type))) < 0.001)
        #expect(w > STMeasure.minContent(text, type))          // 比按词的 min-content 宽：不再在词中间收
        #expect(w < STMeasure.width(text, type))
        // 没有「 · 」的段：整段就是一截
        #expect(abs(STStrip.dotCutsMinWidth("Power left £995", type) - STMeasure.width("Power left £995", type)) < 0.001)
    }

    @Test func middleCellFoldsOnlyAtTheDot() {
        let type = STType.mono(10, lh: 1.6, em: 0.04)
        let text = "Closed 3 · missed 1"
        let w = STStrip.dotCutsMinWidth(text, type)
        #expect(SmallFoldRows.rows(text, type, in: w) == ["Closed 3 ·", "missed 1"])
    }

    @Test func stripGrowsToTwoLinesWhenTheThreePartsDoNotFit() {
        let parts: [STStripPart] = [STStripPart("Period 20 days · £2,205.00", bold: ["£2,205.00"]),
                                    STStripPart("Closed 3 · missed 1", bold: ["3", "1"]),
                                    STStripPart("Power left £995", bold: ["£995"])]
        let wide = height(STStrip(parts), width: 600)
        let tight = height(STStrip(parts), width: 300)
        #expect(tight > wide)
    }

    // MARK: ② 503 月结单卡两层

    private func card(held: Bool, full: Bool = false) -> STStatementCard {
        STStatementCard(month: "Oct", sub: "31 days · 86 receipts · closed 31 / 31 · FULL", total: "£2,140",
                        note: "Power £288 left · held · gas lamp lit", full: full, held: held)
    }

    @Test func englishSealTextFitsInsideTheBoxAndNeverOverlaps() {
        let size = STSealFit.englishSize
        #expect(size > 6 && size < 14)
        let held = STSealFit.textWidth("HELD", size: size), done = STSealFit.textWidth("DONE", size: size)
        #expect(held <= STSealFit.maxTextWidth && done <= STSealFit.maxTextWidth)
        #expect(STSealFit.scale(heldText: held, doneText: done, distance: STSealFit.distance) == 1)
        // 再小一档就浪费了：0.1 号大的字宽 > 23
        #expect(STSealFit.textWidth("DONE", size: size + 0.1) > STSealFit.maxTextWidth || STSealFit.textWidth("HELD", size: size + 0.1) > STSealFit.maxTextWidth)
    }

    @Test(arguments: [(false, true), (true, true), (false, false), (true, false)])
    func sealCenterIsTheUpperLayerCenter(_ pair: (dark: Bool, english: Bool)) {
        // 没有「守」章、「结」是灰章（#999）：灰色像素的外框中心 = 章中心
        let scheme: ColorScheme = pair.dark ? .dark : .light
        guard let px = pixels(card(held: false, full: false), width: 393, english: pair.english, scheme: scheme) else { Issue.record("没渲出图"); return }
        var minX = px.w, maxX = 0, minY = px.h, maxY = 0
        // 只扫上层、卡右边那一段（金额右缘在离右 55 以内之外；下层小字的抗锯齿灰点不在这个范围里）
        let top0: CGFloat = pair.dark ? 13 : 12
        let yEnd = Int((top0 + STStatementCard.upperHeight + 2) * px.scale), xStart = Int((393 - 50) * px.scale)
        for y in 0..<yEnd { for x in xStart..<px.w {
            let c = px.rgb(x, y)
            if abs(c.r - 0x99) < 6, abs(c.g - 0x99) < 6, abs(c.b - 0x99) < 6 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        } }
        #expect(maxX > minX && maxY > minY)
        let cx = CGFloat(minX + maxX) / 2 / px.scale, cy = CGFloat(minY + maxY) / 2 / px.scale
        let top: CGFloat = pair.dark ? 13 : 12, right: CGFloat = pair.dark ? 13 : 10
        #expect(abs(cy - (top + STStatementCard.upperHeight / 2)) < 1.2)       // 竖直 = 上层中心
        #expect(abs(cx - (393 - right - 16)) < 1.2)                             // 左右位置不变：离右 13 / 10
    }

    @Test(arguments: [(true, false), (false, false), (true, true)])
    func amountRightEdgeAndSmallLinesStartAtTheInset(_ pair: (held: Bool, english: Bool)) {
        // 夜里（内边距 15）：金额右缘 = 393 − 15 − (82 | 40)；下层两行的最左一个黑 / 深灰像素离卡左 ≈ 15
        guard let px = pixels(card(held: pair.held), width: 393, english: pair.english, scheme: .dark) else { Issue.record("没渲出图"); return }
        let upperTop = Int((13 * px.scale).rounded()), upperBottom = Int(((13 + STStatementCard.upperHeight) * px.scale).rounded())
        var amountRight = 0
        for y in upperTop..<upperBottom { for x in Int(8 * px.scale)..<(px.w - Int(6 * px.scale)) {
            let c = px.rgb(x, y)
            if c.r < 0x40, c.g < 0x40, c.b < 0x40 { amountRight = max(amountRight, x) }
        } }
        let expected = 393 - 15 - (pair.held ? 82 : 40)
        #expect(abs(CGFloat(amountRight) / px.scale - CGFloat(expected)) < 3)
        var leftMost = px.w
        for y in (upperBottom + Int(2 * px.scale))..<(px.h - Int(16 * px.scale)) { for x in Int(6 * px.scale)..<Int(60 * px.scale) {
            let c = px.rgb(x, y)
            if c.r < 0x90, c.g < 0x90, c.b < 0x90 { leftMost = min(leftMost, x) }
        } }
        #expect(abs(CGFloat(leftMost) / px.scale - 15) < 2.5)
    }

    @Test func cardHeightIsTwoLayersWhenEverythingFitsOnOneLine() {
        let dark = height(card(held: true), width: 402, english: false)
        let sType = STType.mono(9, lh: 1.5, em: 0.02)
        let expected = 13 + 15 + STStatementCard.upperHeight + 3 + sType.lineBox + 3 + sType.lineBox
        #expect(abs(dark - expected) < 2.5)
    }

    @Test func smallLinesFoldOnlyAtTheDotOnNarrowCard() {
        // SE 卡内宽 375 − 2×(10 + 15)=? 这里直接喂一行的宽：放不下一整串的宽里「 · 」处折、一段自己放得下一行
        let type = STType.mono(9, lh: 1.5, em: 0.02)
        let text = "31 days · 86 receipts · closed 31 / 31 · FULL"
        let w = STMeasure.width(text, type) - 30
        let rows = SmallFoldRows.rows(text, type, in: w)
        #expect(rows.count == 2)
        #expect(rows.first?.hasSuffix("·") == true)
        #expect(rows.last?.hasPrefix("·") == false)
    }

    // MARK: ③ 504 告示卡说明行

    @Test func posterSubLineFoldsAtTheDotAndKeepsNoSpendWhole() {
        let type = STType.mono(10, lh: 1.6)
        let a = "22:00–24:00: day close · even on a no-spend day"
        let wa = STMeasure.width(a, type) - 20
        #expect(SmallFoldRows.rows(a, type, in: wa) == ["22:00–24:00: day close ·", "even on a no-spend day"])
        let b = "£318 left · settles 11.30 · only if you set power"
        let wb = STMeasure.width(b, type) - 20
        #expect(SmallFoldRows.rows(b, type, in: wb) == ["£318 left · settles 11.30 ·", "only if you set power"])
    }

    @Test func posterSubLineRendersAsTwoLinesAndOneWhenItFits() {
        func poster(_ sub: String) -> STPoster {
            STPoster(when: "TUE", title: "Close the day", sub: sub, pct: 50, reward: "A coffee")
        }
        let sub = "22:00–24:00: day close · even on a no-spend day"
        let ideal = STMeasure.width(sub, STType.mono(10, lh: 1.6))
        let one = height(poster(sub), width: ideal + 14 * 2 + 30)
        let two = height(poster(sub), width: ideal + 14 * 2 - 40)
        let line = STType.mono(10, lh: 1.6).lineBox
        #expect(abs((two - one) - line) < 2)
    }

    // MARK: ④ 135 掌柜条灰字

    @Test func tailFollowsTheColonThenTheFirstSentenceThenNothing() {
        #expect(STKeeperHint.tail(of: "Tell the Keeper: Coffee 32") == "Coffee 32")
        #expect(STKeeperHint.tail(of: "跟掌柜说一句：星巴克 32") == "星巴克 32")
        #expect(STKeeperHint.tail(of: "Shut for 9 days. Log one today?") == "Log one today?")
        #expect(STKeeperHint.tail(of: "打烊九天了。今天记一笔吗？") == "今天记一笔吗？")
        #expect(STKeeperHint.tail(of: "关了 9 天！记一笔？") == "记一笔？")
        // 冒号优先于句号
        #expect(STKeeperHint.tail(of: "Hi. Tell the Keeper: Coffee 32") == "Coffee 32")
        // 只有空格：不给块（交给空格折，第二行守 W2）
        #expect(STKeeperHint.tail(of: "Tap a shop to enter") == nil)
        #expect(STKeeperHint.tail(of: "Done.") == nil)
        #expect(STKeeperHint.tail(of: "Done. ") == nil)
    }

    private let hintStyle = STKeeperHint.style
    private var hintLine: CGFloat { height(Text(verbatim: "X").stType(hintStyle).lineLimit(1), width: 400) }

    private func hint(_ text: String, width: CGFloat) -> CGFloat {
        height(STKeeperHint(text: text, tail: STKeeperHint.tail(of: text)), width: width)
    }

    @Test func sentenceHintFoldsAfterTheFirstSentenceAndStaysOneLineWhenItFits() {
        let text = "Shut for 9 days. Log one today?"
        let ideal = STMeasure.width(text, hintStyle)
        #expect(abs(hint(text, width: ideal + 1) - hintLine) < 0.6)             // 放得下：一行
        #expect(abs(hint(text, width: ideal - 11) - hintLine) < 0.6)            // 超出不到 12 的余量：一行
        #expect(abs(hint(text, width: ideal - 40) - 2 * hintLine) < 1.0)        // 放不下：两行，两行 ≤ 32
        #expect(2 * hintLine <= 32.01)
        // 402 的灰字可用宽 ≈ 203：折成「Shut for 9 days.」/「Log one today?」
        let atoms = STFold.atoms(text, blocks: ["Log one today?"])
        let widths = atoms.map { STMeasure.width($0.text, hintStyle) }
        let f = STFold.flow(atoms: atoms, widths: widths, space: STMeasure.width(" ", hintStyle), maxWidth: 203)
        let rows = f.ranges.map { r in r.map { atoms[$0].text }.joined(separator: " ") }
        #expect(rows == ["Shut for 9 days.", "Log one today?"])
    }

    @Test func spaceOnlyHintKeepsNoSingleShortWordOnTheLastLine() {
        let text = "Tap a shop to enter the shop"
        let atoms = STFold.atoms(text)
        let widths = atoms.map { STMeasure.width($0.text, hintStyle) }
        let f = STFold.flow(atoms: atoms, widths: widths, space: STMeasure.width(" ", hintStyle), maxWidth: STMeasure.width(text, hintStyle) - 30, avoidOrphan: true)
        #expect(f.ranges.count == 2)
        #expect((f.ranges.last?.count ?? 0) >= 2)
    }

    // MARK: ⑤ TOTAL 行第二枚章

    @Test func secondStampKeepsSixPlusOverhangFromTheAmount() {
        for text in ["HELD", "守 住"] {
            let w = STStampFit.width(text: text, size: 13, em: STStampFit.normalEm)
            let g = STReceipt<EmptyView, EmptyView>.stamp2Gap(text)
            #expect(g >= STStampFit.minGap)
            #expect(abs(g - STStampFit.sideGap(width: w, height: STStampFit.height(size: 13), degrees: 6)) < 0.0001)
        }
    }

    @Test func twoStampTotalRowStillFitsAt402AndKeepsSixFromTheAmount() {
        // 402 小票内宽 ≈ 358：「TOTAL」+ 两枚章 + 金额放得下，第二枚章右缘离金额左缘 ≥ 6（按像素：lime 底的章右缘到黑色金额左缘）
        let receipt = STReceipt(total: ("TOTAL", "£2,140"), stamp: "CLOSED", stampLime: true, stamp2: "HELD")
        guard let px = pixels(receipt, width: 358, english: true, scheme: .light) else { Issue.record("没渲出图"); return }
        // 找 lime 底（#D8FF2A）的最右列、和它右边第一列黑色金额像素
        var limeRight = 0, limeBandTop = px.h, limeBandBottom = 0
        for y in 0..<px.h { for x in 0..<px.w {
            let c = px.rgb(x, y)
            if abs(c.r - 0xD8) < 6, abs(c.g - 0xFF) < 6, abs(c.b - 0x2A) < 14 {
                limeRight = max(limeRight, x); limeBandTop = min(limeBandTop, y); limeBandBottom = max(limeBandBottom, y)
            }
        } }
        #expect(limeRight > 0)
        var amountLeft = px.w
        for y in limeBandTop...limeBandBottom { for x in (limeRight + 1)..<px.w {
            let c = px.rgb(x, y)
            if c.r < 0x50, c.g < 0x50, c.b < 0x50 { amountLeft = min(amountLeft, x); break }
        } }
        let gap = CGFloat(amountLeft - limeRight) / px.scale
        #expect(gap >= 5.5)
    }
}
