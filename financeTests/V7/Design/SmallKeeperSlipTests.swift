//
//  SmallKeeperSlipTests.swift
//  下一版 · 小屏 148 第三批（设计 DA §3，D1 Q10 / Q11 / Q13，所有者已点头）：聊天小票里的一行小字（W1）、月结单合计行的章不压字（M1）
//  纯函数部分按真实字体量宽（`SmallFoldRows.rows` = `STMeasure` 量宽 + `STFold.flow`）喂可用宽；聊天栏宽 = 屏宽 − 左边距 16 − 右边的频道条 62（375 → 297、393 → 315；
//  只在 393 上出的毛病按 393 的宽断言，D1 Q2）。排版部分（UIHostingController）：窄屏放得下 = 原来的高、放不下才变高；402 及更宽（`stNarrow` = false）原来的视图不动。
//  跑法：bash scripts/v7/test.sh financeTests/SmallKeeperSlipTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 聊天小票", .v7Serial)
struct SmallKeeperSlipTests {

    private func rows(_ text: String, _ style: STType, blocks: [String] = [], in maxWidth: CGFloat, orphans: Bool = false) -> [String] {
        SmallFoldRows.rows(text, style, blocks: blocks, in: maxWidth, orphans: orphans)
    }

    private func height<V: View>(_ v: V, width: CGFloat, narrow: Bool = true, english: Bool = true) -> CGFloat {
        SmallFoldRows.height(v, width: width, narrow: narrow, english: english)
    }

    // MARK: 行小字（W1）

    @Test func slipRowSubBreaksOnlyAtTheDot() {
        // 187 英（393）「Uber work trip · awaiting payment」：小票名字列 ≈ 231，一行放不下
        let style = STType.mono(10, lh: 1.4)
        #expect(rows("Uber work trip · awaiting payment", style, in: 190) == ["Uber work trip ·", "awaiting payment"])
    }

    @Test func slipRowSubFoldsOnlyOnNarrow() {
        let s = "Uber work trip · awaiting payment"
        let one = height(KeeperSlipRowSub(text: "x"), width: 400)
        let ideal = STMeasure.width(s, STType.mono(10, lh: 1.4))
        #expect(abs(height(KeeperSlipRowSub(text: s), width: ideal + 6) - one) < 0.01)
        #expect(abs(height(KeeperSlipRowSub(text: s), width: ideal - 40) - 2 * one) < 0.6)
        #expect(height(KeeperSlipRowSub(text: s), width: ideal + 6, narrow: false) == one)
    }

    // MARK: 章（M1）

    @Test func stampGapsAreSixPlusTheTiltAndTwoBetweenTheStamps() {
        let g = KeeperSlipStampFit.gaps(stamp: "CLOSED", stamp2: "HELD", em: KeeperSlipStampFit.normalEm, scale: 1)
        let b1 = KeeperSlipStampFit.box("CLOSED", em: KeeperSlipStampFit.normalEm, scale: 1)
        let b2 = KeeperSlipStampFit.box("HELD", em: KeeperSlipStampFit.normalEm, scale: 1)
        let o1 = STStampFit.overhang(width: b1.width, height: b1.height, degrees: KeeperSlipStampFit.angle1)
        let o2 = STStampFit.overhang(width: b2.width, height: b2.height, degrees: KeeperSlipStampFit.angle2)
        let six: CGFloat = 6, two: CGFloat = 2, four: CGFloat = 4
        #expect(abs(g.left - (six + o1)) < 0.0001)
        #expect(abs(g.right - (six + o2)) < 0.0001)
        #expect(abs(g.between - (two + o1 + o2 + four)) < 0.0001)      // 第二枚往前压的 4 加回
        #expect(g.stackGap >= four)
    }

    @Test func stampLadderShrinksTheBoxes() {
        let wide = KeeperSlipStampFit.box("CLOSED", em: KeeperSlipStampFit.normalEm, scale: 1)
        let tight = KeeperSlipStampFit.box("CLOSED", em: STStampFit.tightEm, scale: 1)
        let small = KeeperSlipStampFit.box("CLOSED", em: STStampFit.tightEm, scale: STStampFit.smallScale)
        #expect(wide.width > tight.width)
        #expect(tight.width > small.width)
        #expect(tight.height > small.height)
        let noSecond = KeeperSlipStampFit.gaps(stamp: "CLOSED", stamp2: nil, em: KeeperSlipStampFit.normalEm, scale: 1)
        #expect(noSecond.between == 0)
        #expect(noSecond.left == noSecond.right)
    }

    @Test func stampedTotalStacksTheStampsAboveWhenNothingElseFits() {
        let total = KeeperSlipTotal(label: "TOTAL", amount: "£2,140", stamp: "CLOSED", stamp2: "HELD")
        let row = KeeperSlipStampedTotal(total: total, stamp: "CLOSED", en: true)
        let wide = height(row, width: 520)
        let tight = height(row, width: 150)
        #expect(tight > wide)                       // 150 里两枚章挪到金额上面一行（多一个章高）
        // 402 上（不是窄屏）同样排：够宽就一行，窄到放不下才叠
        #expect(height(row, width: 520, narrow: false) == wide)
    }

    @Test func totalWithoutStampsIsTheOldRow() {
        let total = KeeperSlipTotal(label: "TOTAL", amount: "£2,140", stamp: nil, stamp2: nil)
        let a = height(KeeperSlipTotalRow(total: total, en: true), width: 300)
        let b = height(KeeperSlipTotalRow(total: total, en: true), width: 300, narrow: false)
        #expect(a == b)
    }
}
