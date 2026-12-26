//
//  SmallKeeperCardValueTests.swift
//  下一版 · 小屏 148 第三批（设计 DA §3，D1 Q10 / Q11 / Q13，所有者已点头）：确认卡 / 草稿卡的值（`KeeperCardKV`，草稿卡的行也走它）：「 → 名字 / 金额」整块、有「 · 」的只在「 · 」后折
//  纯函数部分按真实字体量宽（`SmallFoldRows.rows` = `STMeasure` 量宽 + `STFold.flow`）喂可用宽；聊天栏宽 = 屏宽 − 左边距 16 − 右边的频道条 62（375 → 297、393 → 315；
//  只在 393 上出的毛病按 393 的宽断言，D1 Q2）。排版部分（UIHostingController）：窄屏放得下 = 原来的高、放不下才变高；402 及更宽（`stNarrow` = false）小屏这一轮起也接折行件（`wideJudged: true`）：一行放得下 / 系统折得合规 / 判不准 = 原视图，一个像素不动（放得下的那条用像素比）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallKeeperCardValueTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 确认卡与草稿卡的值", .v7Serial)
struct SmallKeeperCardValueTests {

    private func rows(_ text: String, _ style: STType, blocks: [String] = [], in maxWidth: CGFloat, orphans: Bool = false) -> [String] {
        SmallFoldRows.rows(text, style, blocks: blocks, in: maxWidth, orphans: orphans)
    }

    private func height<V: View>(_ v: V, width: CGFloat, narrow: Bool = true, english: Bool = true) -> CGFloat {
        SmallFoldRows.height(v, width: width, narrow: narrow, english: english)
    }

    @Test func confirmCardValueKeepsTheArrowBlock() {
        let style = STType.mono(11, lh: 1.6)
        // 77 英「Shopping ×7, Food ×5 → Grocery」（SE：值那格 ≈ 185）
        let a = "Shopping ×7, Food ×5 → Grocery"
        #expect(rows(a, style, blocks: STFieldFold.blocks(a), in: 185, orphans: true) == ["Shopping ×7, Food ×5", "→ Grocery"])
        // 185 英「removed · income £3,404 → £204」：只在「·」后断，「→ £204」不留在下一行
        let b = "removed · income £3,404 → £204"
        #expect(rows(b, style, in: 185) == ["removed ·", "income £3,404 → £204"])
    }

    @Test func draftCardValueKeepsTheTargetNameWhole() {
        let style = STType.mono(11, lh: 1.6)
        // 174 英「auto-save £300 → Japan flights」（393：值那格 ≈ 190）：「→ Japan flights」整块、连字符的词不拆
        let u = "auto-save £300 → Japan flights"
        #expect(rows(u, style, blocks: STFieldFold.blocks(u), in: 150, orphans: true) == ["auto-save £300", "→ Japan flights"])
        // 中文「自动存 £300 → 日本机票」
        let z = "自动存 £300 → 日本机票"
        let zs = rows(z, style, blocks: STFieldFold.blocks(z), in: 100, orphans: true)
        #expect(zs.last == "→ 日本机票")
    }

    @Test func narrowFoldsOnlyWhenItDoesNotFit() {
        let style = STType.mono(11, lh: 1.6)
        let v = "Shopping ×7, Food ×5 → Grocery"
        let one = height(KeeperCardKVPlain(value: "x", type: style), width: 400)
        let ideal = STMeasure.width(v, style)
        #expect(abs(height(KeeperCardKVPlain(value: v, type: style), width: ideal + 6) - one) < 0.01)
        #expect(abs(height(KeeperCardKVPlain(value: v, type: style), width: 185) - 2 * one) < 0.6)
        // 402 及更宽（505 起也接折行件，判法见文件头）：放不下折成多行（比一行高）
        let old = height(KeeperCardKVPlain(value: v, type: style), width: 185, narrow: false)
        #expect(old > one)
    }
}
