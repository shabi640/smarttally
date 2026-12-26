//
//  TodayBlockShopAmountFitTests.swift
//  下一版 · 小屏（辰）：§4 今天块：小字下移 / 大数缩的判据（`STTodayBigFit`）；店面金额缩放（`STShopAmount`）。
//  跑法：bash scripts/v7/test.sh financeTests/TodayBlockShopAmountFitTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("今天块 / 店面金额放不下（550）", .v7Serial)
struct TodayBlockShopAmountFitTests {

    // MARK: ④ 今天块 / 店面

    private func bigWidth(_ text: String) -> (CGFloat) -> CGFloat {
        { (size: CGFloat) -> CGFloat in STMeasure.width(text, .display(size, lh: 1, em: 0.01)) }
    }

    @Test func todayBlockBesideWhenItFits() {
        let bw = bigWidth("£49.50")
        #expect(STTodayBigFit.mode(bigWidth: bw, sideWidth: 70, available: 320) == .beside)
    }

    @Test func todayBlockSideDropsBelowWhenBesideDoesNotFit() {
        let bw = bigWidth("STN 12,480.00")
        let full = bw(54)
        #expect(STTodayBigFit.mode(bigWidth: bw, sideWidth: 70, available: full + 12 + 69) == .below)
        #expect(STTodayBigFit.mode(bigWidth: bw, sideWidth: 70, available: full) == .below)
        #expect(STTodayBigFit.mode(bigWidth: bw, sideWidth: 70, available: full + 12 + 70) == .beside)
    }

    @Test func todayBlockBigShrinksOnlyWhenItselfIsWiderThanTheBlock() {
        let bw = bigWidth("STN 12,480.00")
        let avail = bw(54) - 20
        let m = STTodayBigFit.mode(bigWidth: bw, sideWidth: 70, available: avail)
        guard case .shrunk(let size) = m else { Issue.record("该缩：\(m)"); return }
        #expect(size < 54)
        #expect(bw(size) <= avail + 0.01)
        #expect(bw(size + 2) > avail, "缩到刚好放得下的那一档")
        // 没有小字：放得下就并排（= 单独一个大数）
        #expect(STTodayBigFit.mode(bigWidth: bw, sideWidth: nil, available: bw(54)) == .beside)
        // 最小一档还放不下：用最小一档
        #expect(STTodayBigFit.mode(bigWidth: bw, sideWidth: 70, available: 10) == .shrunk(20))
    }

    @Test func shopAmountOnlyShrinksWhenWiderThanTheSign() {
        // 宽四：牌子里面 78 − 3 × 2 = 72，字离黑框内沿两边各至少 2 ⇒ 放得下的宽 = 68
        #expect(STShopAmount.scale(width: 60, shopWidth: 78) == 1)
        #expect(STShopAmount.scale(width: 68, shopWidth: 78) == 1, "68 = 72 − 2 × 2：刚好留两边各 2，不动")
        let k = STShopAmount.scale(width: 100, shopWidth: 78)
        #expect(abs(k - 0.68) < 0.0001)
        #expect(abs(100 * k - 68) < 0.001, "缩的时候缩到牌子里面再各留 2 的空（72 − 4 = 68）")
        #expect(STShopAmount.scale(width: 68.5, shopWidth: 78) < 1)
        #expect(STShopAmount.scale(width: 100, shopWidth: 70) < k)
    }

    @Test func commonCurrencyShopAmountsAreNotShrunk() {
        for text in ["£1,234", "£12,480", "¥12,480", "€1,234", "$1,234", "CHF 123", "£0", "£49.50"] {
            let w = STMeasure.width(text, STShopAmount.type)
            #expect(STShopAmount.scale(width: w, shopWidth: 78) == 1, "\(text)：宽 \(w)")
        }
    }

    /// 带三字码的瑞郎四位数（「CHF 1,234」宽 74.9，比牌子里面 72 还宽，原来压在边框上）：这一类就是要缩的。
    @Test func codePrefixedAmountThatOverflowsTheSignShrinks() {
        let w = STMeasure.width("CHF 1,234", STShopAmount.type)
        #expect(w > 72)
        #expect(STShopAmount.scale(width: w, shopWidth: 78) < 1)
    }

    /// 日元六位数 / 港币四位数（71.6 / 71.2，牌子里面 72）原来放得下但两边只剩 0.2–0.4 点；宽四起两边至少留 2，缩到 68（0.95 倍上下）。
    @Test func sixDigitYenAndHongKongFourDigitsKeepTwoPointsOfAir() {
        for text in ["¥123,456", "HK$1,234"] {
            let w = STMeasure.width(text, STShopAmount.type)
            let k = STShopAmount.scale(width: w, shopWidth: 78)
            #expect(k < 1 && k > 0.9, "\(text)：宽 \(w)")
            #expect(abs(w * k - 68) < 0.001)
        }
    }
}
