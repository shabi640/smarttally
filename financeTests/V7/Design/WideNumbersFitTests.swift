//
//  WideNumbersFitTests.swift
//  下一版 · 小屏（宽一）：位数多的钱不许把版面撑坏 —— 单颗整宽钮「放不下就收」的先后与短说法、黑块大数 + 小字的判据、草稿卡三颗钮往下收的几步。
//  纯函数直接喂数；付款钮的短说法走进店页模型。英镑那套放得下的数一律「原样」。
//  跑法：bash scripts/v7/test.sh financeTests/WideNumbersFitTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("位数多（宽一）", .v7Serial)
struct WideNumbersFitTests {

    // MARK: 单颗整宽钮的先后

    @Test func buttonLadderGoesFitOneFitTwoThenShorterThenShrinks() {
        let steps = STButtonFitLadder.steps(title: "付款 ₩96,000 → 吃饭 ₩24,000 · 欠条 ×3",
                                            shorter: ["付款 ₩96,000 → 吃饭 ₩24,000", "付款 ₩96,000"], baseFit: 0)
        #expect(steps.map(\.fit) == [0, 1, 2, 2, 2, 2])
        #expect(steps.map(\.shrinks) == [false, false, false, false, false, true])
        #expect(steps[0].title == steps[2].title)
        #expect(steps[3].title == "付款 ₩96,000 → 吃饭 ₩24,000")
        #expect(steps[5].title == "付款 ₩96,000")
    }

    @Test func buttonLadderWithoutShorterShrinksTheFullTitleLast() {
        let steps = STButtonFitLadder.steps(title: "再开 · 吃饭铺", shorter: [], baseFit: 0)
        #expect(steps.map(\.fit) == [0, 1, 2, 2])
        #expect(steps.last == STButtonFitLadder.Step(title: "再开 · 吃饭铺", fit: 2, shrinks: true))
    }

    @Test func buttonLadderNeverGoesBackWhenAlreadyTight() {
        let steps = STButtonFitLadder.steps(title: "好", shorter: [], baseFit: 1)
        #expect(steps.map(\.fit) == [1, 2, 2])
    }

    // MARK: 付款钮的短说法（只是原句删掉后半截）

    @Test func payTitleShorterIsAlwaysAPrefixCut() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let shop = try w.shop("eat")
        let split = AAMath.split(total: 96, people: 4, currency: "GBP")
        let me = ReceiptCopy.payTitle(amount: 96, currency: "GBP", shop: shop, entry: .spend, split: split, payerIsMe: true, payer: nil, lang: "zh-Hans")
        #expect(me == "付款 £96 → 吃饭 £24 · 欠条 ×3")
        let meShort = ReceiptCopy.payTitleShorter(amount: 96, currency: "GBP", shop: shop, entry: .spend, split: split, payerIsMe: true, payer: nil, lang: "zh-Hans")
        #expect(meShort == ["付款 £96 → 吃饭 £24", "付款 £96"])
        #expect(me.hasPrefix(meShort[0]) && meShort[0].hasPrefix(meShort[1]))
        let meEn = ReceiptCopy.payTitleShorter(amount: 96, currency: "GBP", shop: shop, entry: .spend, split: split, payerIsMe: true, payer: nil, lang: "en")
        #expect(meEn == ["Pay £96 → Food £24", "Pay £96"])

        let other = ReceiptCopy.payTitleShorter(amount: 96, currency: "GBP", shop: shop, entry: .spend, split: split, payerIsMe: false, payer: "小李", lang: "zh-Hans")
        #expect(other == ["记上 → 吃饭 £24", "记上 £24"])
        let otherEn = ReceiptCopy.payTitleShorter(amount: 96, currency: "GBP", shop: shop, entry: .spend, split: split, payerIsMe: false, payer: "小李", lang: "en")
        #expect(otherEn == ["Log → Food £24", "Log £24"])

        let plain = ReceiptCopy.payTitleShorter(amount: 32, currency: "GBP", shop: shop, entry: .spend, split: nil, payerIsMe: true, payer: nil, lang: "zh-Hans")
        #expect(plain == ["付款 £32.00"])
        #expect(ReceiptCopy.payTitle(amount: 32, currency: "GBP", shop: shop, entry: .spend, split: nil, payerIsMe: true, payer: nil, lang: "zh-Hans") == "付款 £32.00 → 吃饭")
    }

    // MARK: 黑块：右边放不下的判据

    private func bigWidth(_ text: String) -> (CGFloat) -> CGFloat {
        { (size: CGFloat) -> CGFloat in STMeasure.width(text, .display(size, lh: 1, em: 0.01)) }
    }

    @Test func sideSegmentsSplitOnNewlinesAndDots() {
        #expect(STTodayBigFit.sideSegments("31 天 · 86 张 · 收摊 31 / 31\n进账 £6,408 · 存进金库 £600") == ["31 天", "86 张", "收摊 31 / 31", "进账 £6,408", "存进金库 £600"])
        #expect(STTodayBigFit.sideSegments("10 visits\navg £10 a visit") == ["10 visits", "avg £10 a visit"])
        #expect(STTodayBigFit.minSegmentWidth(side: nil, style: STBlackBlockSide.style) == nil)
    }

    /// 英镑那套的实际数（402：块里一行 ≈ 356 点）：大数 + 12 + 最宽的一小段放得下，一律「原样」。
    @Test func poundSetStaysBeside() {
        let style = STBlackBlockSide.style
        let cases: [(big: String, side: String)] = [
            ("£3,204", "31 天 · 86 张 · 收摊 31 / 31\n进账 £6,408 · 存进金库 £600"),
            ("£73.80", "10 次\n平均一次 £10"),
            ("£286", "别人欠我\n4 张欠条"),
            ("£2,097.79", "10 visits\navg £10 a visit"),
        ]
        for c in cases {
            let mode = STTodayBigFit.mode(bigWidth: bigWidth(c.big), sideWidth: STTodayBigFit.minSegmentWidth(side: c.side, style: style), available: 356)
            #expect(mode == .beside, "\(c.big)")
        }
    }

    /// 韩元 / 越南盾：右边剩下的宽放不下最宽的一小段 ⇒ 挪下去；大数自己比块宽 ⇒ 缩。
    @Test func longSumsDropBelowOrShrink() {
        let style = STBlackBlockSide.style
        let side = "31 天 · 86 张 · 收摊 31 / 31\n进账 ₩6,408,000 · 存进金库 ₩600,000"
        let seg = STTodayBigFit.minSegmentWidth(side: side, style: style)
        #expect(STTodayBigFit.mode(bigWidth: bigWidth("₩4,280,000"), sideWidth: seg, available: 356) == .below)
        let huge = STTodayBigFit.mode(bigWidth: bigWidth("₫123,456,789,012,345"), sideWidth: seg, available: 356)
        guard case .shrunk(let size) = huge else { Issue.record("该缩：\(huge)"); return }
        #expect(size < 54)
        // 同一份小字，一整行放不下但最宽一段放得下 ⇒ 别的黑块仍并排（小字在右边折行），今天块（判一整行）才挪下去
        let full = bigWidth("₩428,000")(54)
        let avail = full + 12 + (seg ?? 0) + 1
        #expect(STTodayBigFit.mode(bigWidth: bigWidth("₩428,000"), sideWidth: seg, available: avail) == .beside)
    }

    // MARK: 草稿卡三颗钮往下收

    private typealias Grid = KeeperCardButtonGrid

    @Test func squeezeNothingWhenItFits() {
        // 英镑 £32.00：三颗钮的最小宽之和 + 16 ≤ 一排宽 ⇒ 什么都不收
        let s = Grid.squeeze(total: 330, mins: [150, 90, 70])
        #expect(s.isNone)
        #expect(Grid.squeeze(total: 326, mins: [150, 90, 70]).isNone)   // 刚好
        #expect(Grid.squeezedMins([150, 90, 70], s) == [150, 90, 70])
    }

    @Test func squeezeOnlyPaddingWhenShortBy26() {
        // SE 中文 £12,345.60 差 26 点：内边距每边收 5（三颗共省 30）
        let s = Grid.squeeze(total: 300, mins: [150, 90, 70])
        #expect(s == Grid.Squeeze(inset: 5, gap: 8, textDeficit: 0))
        #expect(Grid.squeezedMins([150, 90, 70], s) == [140, 80, 60])
    }

    @Test func squeezeShortBy1Point7TakesOnePoint() {
        // 402 中文 VND 85,000 差 1.7 点：只收 1
        let s = Grid.squeeze(total: 324.3, mins: [150, 90, 70])
        #expect(s == Grid.Squeeze(inset: 1, gap: 8, textDeficit: 0))
    }

    @Test func squeezeThenGapThenTextWhenShortBy53() {
        // SE VND 8,500,000 差 53 点：内边距收到 6（省 30）→ 列间距 8 → 6（省 4）→ 第一颗的字让出剩下的 19
        let s = Grid.squeeze(total: 300, mins: [200, 90, 47])
        #expect(s == Grid.Squeeze(inset: 5, gap: 6, textDeficit: 19))
        #expect(Grid.squeezedMins([200, 90, 47], s) == [200 - 10 - 19, 80, 37])
    }

    @Test func squeezeNeverShrinksTheTextBelowPointSeven() {
        // 差得太多：第一颗的字最多让出 0.3 倍（mins[0] 200 ⇒ 字约 157 ⇒ 最多 47.1），再多不收（不让第一颗压到第二颗上）
        let s = Grid.squeeze(total: 100, mins: [200, 90, 47])
        #expect(s.inset == 5 && s.gap == 6)
        #expect(abs(s.textDeficit - 0.3 * 157) < 0.01)
    }

    @Test func squeezeLeavesTwoButtonRowsAlone() {
        #expect(Grid.squeeze(total: 100, mins: [150, 90]).isNone)
        #expect(Grid.squeeze(total: 100, mins: [150]).isNone)
    }
}
