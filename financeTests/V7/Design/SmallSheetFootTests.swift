//
//  SmallSheetFootTests.swift
//  小屏第二轮 W8 题 400（所有者选 A，设计 D2 第 8 条）：59「删这条规则 · 以后 <商家> 掌柜重新猜」从中段的 `STNote` 搬进 `STBottomSheet(footParts:)`（`STSheetFoot`）。
//
//  钉住：
//  ① `STSheetFootPart.wraps` 默认 false（68 的三段并排、不折行，和改之前一样）；
//  ② 单独一段又标了 `wraps`：横向撑满、居中、放不下自己折 —— 402（`stNarrow` = false）上商家名再长也只是折行，不顶出屏；
//  ③ 窄屏上这种段带「 · 」且一行放不下：只在「 · 」处折成两行（「…Delete this rule ·」/「the Keeper guesses <商家> again」），一行放得下 = 一行；
//  ④ 没标 `wraps` 的段在窄屏上也不折（68 三段 SE 放得下，不动）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallSheetFootTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 弹层 foot 单段整句（题 400）", .v7Serial)
struct SmallSheetFootTests {
    private let text = "Delete this rule · the Keeper guesses Pret again"
    private let long = "Delete this rule · the Keeper guesses Gail's Artisan Bakery again"
    private let style = STSheetFoot.type

    private func part(_ text: String, wraps: Bool) -> STSheetFootPart {
        STSheetFootPart(id: "delete", text: text, orange: true, wraps: wraps) {}
    }

    private func size(_ text: String, wraps: Bool, narrow: Bool, width: CGFloat) -> CGSize {
        let v = STSheetFoot(parts: [part(text, wraps: wraps)]).environment(\.stNarrow, narrow)
        return UIHostingController(rootView: v).sizeThatFits(in: CGSize(width: width, height: 10_000))
    }

    @Test func wrapsIsOffByDefault() {
        #expect(STSheetFootPart(id: "a", text: "甲").wraps == false)
        #expect(STSheetFootPart(id: "a", text: "甲", orange: true) { }.wraps == false)
    }

    @Test func oneLineWhenItFits() {
        let ideal = STMeasure.width(text, style)
        // 402（370 宽）和 SE（343）都放得下 Pret：一行（行高 16 = 10 × 1.6）
        #expect(ideal < 343, "前提：Pret 那一句 SE 放得下（\(ideal)）")
        for narrow in [false, true] {
            #expect(abs(size(text, wraps: true, narrow: narrow, width: 343).height - 16) < 0.6)
        }
    }

    @Test func wrapsOnTheWideScreenInsteadOfOverflowing() {
        // 402：商家名很长，一行放不下 ⇒ 自己折行（两行以上），不是顶出屏
        let w: CGFloat = 370
        #expect(STMeasure.width(long, style) > w, "前提：这句 402 也放不下一行")
        #expect(size(long, wraps: true, narrow: false, width: w).height > 16 + 0.6)
    }

    @Test func narrowFoldsOnlyAtTheDotAndKeepsTheDotOnTheFirstLine() {
        let w: CGFloat = 343
        #expect(STMeasure.width(long, style) > w, "前提：SE 放不下一行")
        #expect(SmallFoldRows.rows(long, style, in: w) == ["Delete this rule ·", "the Keeper guesses Gail's Artisan Bakery again"])
        #expect(abs(size(long, wraps: true, narrow: true, width: w).height - 32) < 0.6, "两行 × 16")
    }

    @Test func partsSideBySideAreNotFoldedEvenOnNarrow() {
        // 没标 wraps（68 的三段那种）：SE 上也还是原来那一个不折行的 Text，一行
        #expect(abs(size(text, wraps: false, narrow: true, width: 343).height - 16) < 0.6)
        // 比宽还长也不折（原来就是这样，68 的三段加起来 SE 放得下，没有这个情况）
        let h = size(long, wraps: false, narrow: true, width: 343).height
        #expect(abs(h - 16) < 0.6)
    }
}
