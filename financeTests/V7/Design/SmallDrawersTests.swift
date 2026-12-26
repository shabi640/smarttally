//
//  SmallDrawersTests.swift
//  下一版 · 小屏 148（设计 DA §3 T3、§4 #5，D1 Q19，所有者已点头）：账本三格抽屉合起来比容器宽（第三格被右边栏盖住 / 切掉）时，
//  小字去掉「不折行」、三格重新按 1fr 等宽分，小字最多两行、只在「 · 」处折，三格一起长高；合起来放得下时一点不动（402 中文）。
//
//  钉住：
//  ① `STDrawersGrid.fits / solve`（纯函数）：402 英文那组 min-content（121 / 78 / 143，合计 + 12 = 354 > 324 + 16，第三格伸到竖栏下面）放不下，
//     小字可折行时（min-content 取最长的一个词）重新分成等宽三格；放得下的（402 中文 115 / 99 / 111，合计 + 12 = 337，离竖栏还有空当）原样；
//  ② 小字实际排版（`STDrawerSmall`，UIHostingController 按 SwiftUI 量的宽量高；格子里字宽：SE 77、402 86）：放得下一行、放不下在「 · 」处折两行。
//  跑法：bash scripts/v7/test.sh financeTests/SmallDrawersTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 账本三格抽屉小字折行", .v7Serial)
struct SmallDrawersTests {

    // MARK: 纯函数

    @Test func overflowDetection() {
        // 402 中文（实拍三格 115 / 99 / 111）：合起来 + 12 = 337 比容器 324 宽 13，但没伸到竖栏下面（空当 16）⇒ 放得下，原样
        let zh = STDrawersGrid.solve(324, spacing: 6, mins: [115, 99, 111])
        #expect(zh == [115, 99, 111])                                          // 都冻结在 min-content
        #expect(!STDrawersGrid.fits(zh, total: 324, spacing: 6))               // 不留空当时算放不下
        #expect(STDrawersGrid.fits(zh, total: 324, spacing: 6, slack: 16))      // 留竖栏前的 16 空当：放得下
        // 402 英文（第三格小字「6 items · next in 2 mo」一整行 121 + 18 + 4 = 143）：354 > 340，伸到竖栏下面 ⇒ 放不下
        let en = STDrawersGrid.solve(324, spacing: 6, mins: [121, 78, 143])
        #expect(!STDrawersGrid.fits(en, total: 324, spacing: 6, slack: 16))
        let ok = STDrawersGrid.solve(324, spacing: 6, mins: [90, 80, 100])
        #expect(STDrawersGrid.fits(ok, total: 324, spacing: 6))
        #expect(abs(ok.reduce(0, +) + 12 - 324) < 0.01)
    }

    @Test func wrapMinContentSplitsIntoEqualThirds() {
        let w = STDrawersGrid.solve(324, spacing: 6, mins: [70, 80, 75])
        #expect(w.allSatisfy { abs($0 - 104) < 0.01 })
        #expect(STDrawersGrid.fits(w, total: 324, spacing: 6))
        // SE（297）
        let se = STDrawersGrid.solve(297, spacing: 6, mins: [70, 80, 75])
        #expect(se.allSatisfy { abs($0 - 95) < 0.01 })
    }

    @Test func aWideTitleWordStillFreezesItsCell() {
        let w = STDrawersGrid.solve(297, spacing: 6, mins: [70, 120, 75])
        #expect(w[1] == 120)
        #expect(abs(w[0] - 82.5) < 0.01 && abs(w[2] - 82.5) < 0.01)
    }

    // MARK: 实际排版

    private func height<V: View>(_ view: V, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    private func small(_ text: String, width: CGFloat) -> CGFloat {
        let v = STDrawerSmall(text: text, type: .mono(9, lh: 1.3)).frame(width: width, alignment: .leading)
        return height(v, width: width)
    }

    @Test func smallTextStaysOneLineWhenTheCellIsWideEnough() {
        // 格子里字宽 = (297 − 12) ÷ 3 − 2 × (7 + 2) = 77（SE 英文）；「avg £2,205」「23 · £1,842」放得下一行
        let one = small("6 items", width: 77)
        #expect(abs(small("avg £2,205", width: 77) - one) < 0.01)
        #expect(abs(small("23 · £1,842", width: 77) - one) < 0.01)
        // 很宽：「6 items · next in 2 mo」也是一行
        #expect(abs(small("6 items · next in 2 mo", width: 400) - one) < 0.01)
    }

    @Test(arguments: [77.0, 86.0])
    func smallTextFoldsToTwoLinesAtTheDot(_ width: Double) {
        // 77 = SE 英文、86 = 402 英文（(324 − 12) ÷ 3 − 18）：「6 items · next in 2 mo」和「avg £2,205 · shares」折成两行（11.7 × 2）
        let one = small("6 items", width: CGFloat(width))
        #expect(abs(small("6 items · next in 2 mo", width: CGFloat(width)) - 2 * one) < 0.6)
        #expect(abs(small("avg £2,205 · shares", width: CGFloat(width)) - 2 * one) < 0.6)
    }
}
