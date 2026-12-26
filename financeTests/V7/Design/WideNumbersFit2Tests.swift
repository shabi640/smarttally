//
//  WideNumbersFit2Tests.swift
//  下一版 · 小屏（宽二）：位数多的钱不许把版面撑坏 —— 日格三档、月结单上层、柱顶数、按店行、店面「剩」一行、币种码和数不拆、合计行章的上下空。
//  纯函数直接喂数（四套各一个真实的数：英镑 £1,246 / 韩元 ₩2,491,600 / 越南盾 VND 43,603,000 / 日元 ¥498,000）；英镑那套放得下的一律「原样」。
//  跑法：bash scripts/v7/test.sh financeTests/WideNumbersFit2Tests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("位数多（宽二）", .v7Serial)
struct WideNumbersFit2Tests {

    // MARK: 日格（402 墙宽 324、SE 297；格宽 = (墙宽 − 30) / 6）

    private let poundCells = ["£52", "£1,246", "£48", "£49", "—"]

    @Test func dayWallPoundStaysOriginalOn402AndSE() {
        for wall: CGFloat in [324, 297] {
            let cw = STDayAmountFit.cellWidth(wallWidth: wall)
            #expect(STDayAmountFit.tier(amounts: poundCells, cellWidth: cw) == .original)
            for a in poundCells {
                let r = STDayAmountFit.resolve(a, tier: .original, cellWidth: cw)
                #expect(r.text == a && r.size == STDayAmountFit.fullSize)
            }
        }
    }

    @Test func dayWallKoreanWonDropsTheSymbolAndShrinksTheLongOne() {
        let cw = STDayAmountFit.cellWidth(wallWidth: 324)
        let amounts = ["₩104,000", "₩62,000", "₩2,491,600", "—"]
        #expect(STDayAmountFit.tier(amounts: amounts, cellWidth: cw) == .bare)
        let long = STDayAmountFit.resolve("₩2,491,600", tier: .bare, cellWidth: cw)
        #expect(long.text == "2,491,600")
        #expect(long.size < STDayAmountFit.fullSize && long.size >= STDayAmountFit.bareFloor)
        #expect(STDayAmountFit.width(long.text, size: long.size) <= STDayAmountFit.inner(cellWidth: cw) + 0.01)
        // 短的那几格仍然 13 号（各自缩，不连坐）
        #expect(STDayAmountFit.resolve("₩62,000", tier: .bare, cellWidth: cw).size == STDayAmountFit.fullSize)
        // 「没登记」那格的「—」不动
        #expect(STDayAmountFit.resolve("—", tier: .bare, cellWidth: cw) == ("—", STDayAmountFit.fullSize))
    }

    @Test func dayWallVietnameseDongOnSE() {
        let cw = STDayAmountFit.cellWidth(wallWidth: 297)
        let amounts = ["VND 1,820,000", "VND 43,603,000"]
        #expect(STDayAmountFit.tier(amounts: amounts, cellWidth: cw) == .bare)
        let r = STDayAmountFit.resolve("VND 43,603,000", tier: .bare, cellWidth: cw)
        #expect(r.text == "43,603,000" && r.size >= STDayAmountFit.bareFloor)
        #expect(STDayAmountFit.width(r.text, size: r.size) <= STDayAmountFit.inner(cellWidth: cw) + 0.01)
    }

    /// 日元（×200）：¥249,200 在 402 上 10 号带符号放得下 = 「各格自己缩」；SE 上放不下 = 整个日历去符号。带零头的英镑（×1.37）格子里仍是整数 = 原样。
    @Test func dayWallJapaneseYenAndFractionalPound() {
        let yen = ["¥10,400", "¥249,200", "¥9,600", "—"]
        #expect(STDayAmountFit.tier(amounts: yen, cellWidth: STDayAmountFit.cellWidth(wallWidth: 324)) == .shrunk)
        #expect(STDayAmountFit.tier(amounts: yen, cellWidth: STDayAmountFit.cellWidth(wallWidth: 297)) == .bare)
        let gbpp = ["£71", "£1,707", "£66", "—"]
        for wall: CGFloat in [324, 297] {
            #expect(STDayAmountFit.tier(amounts: gbpp, cellWidth: STDayAmountFit.cellWidth(wallWidth: wall)) == .original)
        }
    }

    @Test func dayWallSymbolStripKeepsSignAndLeadingWords() {
        #expect(STDayAmountFit.bare("₩2,491,600") == "2,491,600")
        #expect(STDayAmountFit.bare("−VND 1,820,000") == "−1,820,000")
        #expect(STDayAmountFit.bare("¥498,000") == "498,000")
        #expect(STDayAmountFit.bare("£1,246.50") == "1,246.50")
        #expect(STDayAmountFit.bare("—") == "—")
        #expect(STDayAmountFit.bare("最近 2 个月") == "最近 2 个月")
    }

    // MARK: 月结单上层（402 卡内宽 294 = 324 − 30）

    @Test func statementPoundStaysOriginal() {
        let type = STType.display(22, lh: 1)
        let month = STMeasure.width("10 月", .sans(.black, 15, lh: 1.2, em: 0.08))
        let plan = STStatementFit.plan(innerWidth: 294, monthWidth: month, sealPad: 82) { STMeasure.width("£4,280", type.size($0)) }
        #expect(plan == STStatementFit.Plan(totalSize: 22, sealsBelow: false))
    }

    @Test func statementKoreanWonFits402ButVietnameseDongShrinksThenMovesSeals() {
        let month = STMeasure.width("10.20 period", .sans(.black, 14, lh: 1.2, em: 0.02))
        let won = STStatementFit.plan(innerWidth: 294, monthWidth: month, sealPad: 82) { STMeasure.width("₩4,360,000", .display($0, lh: 1)) }
        #expect(won.sealsBelow == false)
        let dong = STStatementFit.plan(innerWidth: 294, monthWidth: month, sealPad: 82) { STMeasure.width("VND 76,300,000", .display($0, lh: 1)) }
        #expect(dong.totalSize < 22 || dong.sealsBelow)
        #expect(dong.totalSize >= 22 * STStatementFit.minScale - 0.01)
        let wide = STStatementFit.plan(innerWidth: 294, monthWidth: month, sealPad: 82) { STMeasure.width("VND 7,630,000,000", .display($0, lh: 1)) }
        #expect(wide.sealsBelow)
    }

    // MARK: 柱顶数（402 柱区宽 ≈ 304）

    @Test func barsPoundLabelsStayOriginal() {
        let mins = Array(repeating: CGFloat(12), count: 12)
        var labels: [[CGFloat?]] = [Array(repeating: nil, count: 12)]
        for i in 7...10 { labels[0][i] = STMeasure.width(["£1,812", "£2,490", "£2,140", "£2,206"][i - 7], STBars12.valType) }
        let c = STBars12ValueFit.choose(width: 304, gap: 4, monthMins: mins, labelWidths: labels, values: Array(repeating: 1, count: 12))
        #expect(c.equalColumns == false && c.alt == 0)
    }

    @Test func barsKoreanWonDropsSymbolAndKeepsLabelsApartOrOnlyTheBestThree() {
        let mins = Array(repeating: CGFloat(12), count: 12)
        let texts: [Int: String] = [7: "₩3,740,100", 8: "₩4,980,500", 9: "₩4,280,000", 10: "₩4,195,600"]
        var widths = [[CGFloat?]](repeating: Array(repeating: nil, count: 12), count: STBars12ValueFit.sizes.count + 1)
        for (i, t) in texts {
            widths[0][i] = STMeasure.width(t, STBars12.valType)
            for (k, size) in STBars12ValueFit.sizes.enumerated() { widths[k + 1][i] = STMeasure.width(STDayAmountFit.bare(t), .mono(size, bold: true, lh: 1)) }
        }
        let c = STBars12ValueFit.choose(width: 304, gap: 4, monthMins: mins, labelWidths: widths, values: (0..<12).map { Double($0) })
        #expect(c.equalColumns && c.alt >= 1)
        #expect(c.show.filter { $0 }.count >= 3)
        // 摆出来：同一排里左右不出 [0, 304]
        let ws = STBars12Grid.widths(304, mins: mins, gap: 4)
        var xs: [CGFloat] = []; var x: CGFloat = 0
        for w in ws { xs.append(x); x += w + 4 }
        let lw = (0..<12).map { widths[c.alt][$0] ?? 0 }
        let spots = STBars12ValueFit.place(xs: xs, ws: ws, barTops: Array(repeating: 40, count: 12), widths: lw, heights: Array(repeating: 8, count: 12), show: c.show, total: 304, valGap: 4)
        for (i, s) in spots.enumerated() { if let s { #expect(s.left >= 0 && s.left + lw[i] <= 304.01) } }
        // 相邻两个数不叠：横向挨着的两个，竖向分开
        let shown = spots.enumerated().compactMap { (i, s) in s.map { (i, $0) } }
        for (a, b) in zip(shown, shown.dropFirst()) {
            let xo = a.1.left < b.1.left + lw[b.0] && b.1.left < a.1.left + lw[a.0]
            if xo { #expect(abs(a.1.top - b.1.top) >= 8) }
        }
    }

    @Test func barsPlaceLiftsALabelAboveANeighbourBarItOverlaps() {
        let xs: [CGFloat] = [0, 28, 56], ws: [CGFloat] = [24, 24, 24]
        let s = STBars12ValueFit.place(xs: xs, ws: ws, barTops: [60, 80, 20], widths: [0, 40, 0], heights: [0, 8, 0], show: [false, true, false], total: 80, valGap: 4)
        // 中间那根的数（宽 40）伸到右边那根（顶在 20）的上方：数的下沿在 20 − 4 以上
        #expect((s[1]?.top ?? 99) + 8 <= 20 - 4 + 0.01)
    }

    // MARK: 按店行

    @Test func shareRowPoundKeepsOriginalAndLongAmountShrinksTheBarFirst() {
        let pound = STShareRowFit.plan(width: 203, nameWidth: 74, amountWidths: [STMeasure.width("£1,228", .mono(10, lh: 1))])
        #expect(pound.alt == 0 && pound.amountWidth == STShareRowFit.amountBase)
        let vnd = "VND 42,980,000", bare = "42,980,000"
        let widths = [STMeasure.width(vnd, .mono(10, lh: 1))] + STShareRowFit.sizes.map { STMeasure.width(bare, .mono($0, lh: 1)) }
        let p = STShareRowFit.plan(width: 203, nameWidth: 74, amountWidths: widths)
        #expect(p.alt >= 1)                       // 带符号放不下 → 去符号
        #expect(p.barWidth >= 0)
        let sum = STShareRowFit.swatch + 4 * STShareRowFit.gap + 74 + p.barWidth + p.amountWidth + STShareRowFit.pct
        #expect(sum <= 203.01)
    }

    // MARK: 店面「剩」一行

    @Test func shopLeftLineKeepsPoundThenDropsSymbolThenShrinks() {
        #expect(STShopLeftFit.plan("剩 £78", shopWidth: 78) == STShopLeftFit.Plan(text: "剩 £78", scale: 1))
        let vnd = STShopLeftFit.plan("剩 VND 2,736,000", shopWidth: 78)
        #expect(vnd.text == "剩 2,736,000")
        #expect(STShopLeftFit.bare("left VND 2,736,000") == "left 2,736,000")
        #expect(STShopLeftFit.bare("£78 left") == "78 left")
        let huge = STShopLeftFit.plan("剩 VND 273,600,000,000", shopWidth: 78)
        #expect(huge.scale <= 1 && huge.text.allSatisfy { $0.isNumber || $0 == "," })
    }

    // MARK: 币种码和数不拆

    @Test func currencyCodeGluesToItsNumberOnly() {
        let a = STFold.atoms("limit VND 4,200,000, VND 840,000 left")
        let code = a.first { $0.text == "VND" }
        #expect(code?.breakAfter == nil && code?.gluesNumber == true)
        // 「IOU 2」不是币种码，照旧能断
        let b = STFold.atoms("IOU 2 open")
        #expect(b.first?.breakAfter != nil && b.first?.gluesNumber == false)
        // 英镑没有三字码：一个原子都不带粘
        #expect(STFold.atoms("limit £4,200 · £840 left").allSatisfy { !$0.gluesNumber })
        let lines = STFold.ruleLines("limit VND 4,200,000, VND 840,000 left", width: 120, measure: { STMeasure.width($0, .mono(10, lh: 1.4)) })
        #expect(lines.allSatisfy { !$0.hasSuffix("VND") })
    }

    /// 402 上系统把「Biggest: Amazon VND 2,065,000 · 10.14」折成「…2,065,000」/「· 10.14」：量出来行数 2、最宽一行 = 第一行 + 词距，判成违规（不是合规 / 判不准）。
    @Test func dotAtLineStartIsAViolationWhenTheMeasuredWrapAgrees() {
        let style = STType.mono(10, lh: 1.4)
        let text = "Biggest: Amazon VND 2,065,000 · 10.14"
        let atoms = STFold.atoms(text)
        let widths = atoms.map { STMeasure.width($0.text, style) }
        let space = STMeasure.width("a a", style) - 2 * STMeasure.width("a", style)
        let dot = STMeasure.width("·", style)
        // 第一行 = 前四块去掉行尾的「 ·」
        let first = widths[0] + space + widths[1] + space + widths[2] + space + (widths[3] - space - dot)
        let maxWidth = first + 2                       // 放得下第一行，放不下再加一个「 ·」
        let keeps = STFold.keepsNaturalWrap(atoms: atoms, widths: widths, space: space, dotWidth: dot, maxWidth: maxWidth, avoidOrphan: false,
                                            measuredLines: 2, measuredWidth: first + space, hyphenCuts: STFold.hyphenCuts(atoms: atoms, signBeforeCurrency: true) { STMeasure.width($0, style) },
                                            strictWidth: true, keepWhenUnsure: true)
        #expect(keeps == false)
    }

    // MARK: 合计行章的上下空

    @Test func stampStackLeavesRoomForTheTiltedCorners() {
        let over = STReceiptStampStack.verticalOverhang(stamp: "CLOSED", stamp2: "HELD")
        #expect(over > 0 && over < 10)
        #expect(STReceiptStampStack.verticalOverhang(stamp: "守", stamp2: nil) > 0)
    }

    /// 收尾：单枚章叠在金额上面（窄屏最后一档：字距 .08em、缩 0.85）。章歪出去的角离金额 ≥ 1（英镑那套、短章配长数）= 宽二之前的排法；角压到数上（长章配长数）= 宽二的排法。
    @Test func singleStampStackKeepsPlainSpacingOnlyWhenTheTiltedCornerClearsTheAmount() {
        let amountType = STType.display(24, lh: 1, em: 0.06 * 11 / 24)
        func keeps(_ stamp: String, _ amount: String) -> Bool {
            let w = STStampFit.width(text: stamp, size: 13, em: STStampFit.tightEm, scale: STStampFit.smallScale)
            let h = STStampFit.height(size: 13, scale: STStampFit.smallScale)
            return STReceiptStampStack.keepsPlainSpacing(stampWidth: w, stampHeight: h, amountWidth: STMeasure.width(amount, amountType), degrees: -8)
        }
        #expect(keeps("LOGGED", "£24.00"))
        #expect(keeps("已记", "VND 840,000"))
        #expect(!keeps("LOGGED", "VND 24,000,000"))
        #expect(!keeps("LOGGED", "₩192,000,000"))
        #expect(!keeps("CLOSED", "VND 74,900,000"))
    }

    /// 题 594 A（设计的条件）：柱顶数最小缩到 7 号（8 → 7），再放不下少标几根。
    @Test func barLabelsNeverShrinkBelowSeven() {
        #expect(STBars12ValueFit.sizes == [8, 7])
    }
}
