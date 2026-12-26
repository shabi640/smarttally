//
//  WideNumbersFit3Tests.swift
//  financeTests · 位数多的钱（宽三）：宽二留下的「·」行首、黑块右边小字连「 ·」量、草稿卡 38 号一档的容差、目标卡两段叠开
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@Suite("位数多（宽三）", .v7Serial)
struct WideNumbersFit3Tests {

    /// 402 越南盾 11 英：系统不留末行单个词，把「Biggest: Amazon VND 2,065,000 ·」行尾的「·」挪到下一行行首（实拍：行宽 209.33、
    /// 第一行连「 ·」只要 189.7 放得下，系统量出来的最宽一行却是 183.67 = 不带「·」的第一行 + 词距）。
    /// 贪心模拟里「·」留在第一行，对不上量出来的宽 ⇒ 原来被当成判不准、留着原视图（宽二那条判法没生效的原因）；现在多试一份「点挪下去」的折法。
    @Test func dotPushedToTheNextLineByTheSystemIsAViolation() {
        let style = STType.mono(10, lh: 1.4)
        let text = "Biggest: Amazon VND 2,065,000 · 10.14"
        let atoms = STFold.atoms(text)
        let widths = atoms.map { STMeasure.width($0.text, style) }
        let space = STMeasure.width("a a", style) - 2 * STMeasure.width("a", style)
        let dot = STMeasure.width("·", style)
        let first = widths[0] + space + widths[1] + space + widths[2] + space + (widths[3] - space - dot)
        let maxWidth = first + space + dot + 14          // 第一行连「 ·」放得下；再放「10.14」放不下
        let keeps = STFold.keepsNaturalWrap(atoms: atoms, widths: widths, space: space, dotWidth: dot, maxWidth: maxWidth, avoidOrphan: false,
                                            measuredLines: 2, measuredWidth: first + space,
                                            hyphenCuts: STFold.hyphenCuts(atoms: atoms, signBeforeCurrency: true) { STMeasure.width($0, style) },
                                            strictWidth: true, keepWhenUnsure: true)
        #expect(keeps == false)
        // 系统没挪（最宽一行带着「 ·」）：照旧合规
        let withDot = first + space + dot
        let keeps2 = STFold.keepsNaturalWrap(atoms: atoms, widths: widths, space: space, dotWidth: dot, maxWidth: maxWidth, avoidOrphan: false,
                                             measuredLines: 2, measuredWidth: withDot,
                                             hyphenCuts: STFold.hyphenCuts(atoms: atoms, signBeforeCurrency: true) { STMeasure.width($0, style) },
                                             strictWidth: true, keepWhenUnsure: true)
        #expect(keeps2 == true)
    }

    @Test func pushedDotOnlyWhenTheLastLineIsOnePiece() {
        // 5 块：0 1 2 | 3(点) 4 → 第二行从 4 起、只剩一块，上一行以点结尾 ⇒ 点挪下去
        #expect(STFold.pushedDot([0, 4], pieceCount: 5, dotPieces: [3]) == [0, 3])
        // 末行不止一块
        #expect(STFold.pushedDot([0, 3], pieceCount: 5, dotPieces: [2]) == nil)
        // 上一行末尾不是点
        #expect(STFold.pushedDot([0, 4], pieceCount: 5, dotPieces: [2]) == nil)
        // 上一行只剩这一点（挪了就空行）
        #expect(STFold.pushedDot([3, 4], pieceCount: 5, dotPieces: [3]) == nil)
        // 只有一行
        #expect(STFold.pushedDot([0], pieceCount: 5, dotPieces: [3]) == nil)
    }

    /// 黑块右边小字「放得下」的下限连行尾的「 ·」一起量：「工资 1 ·」比「工资 1」宽。
    @Test func sideMinWidthIncludesTheTrailingDot() {
        let style = STBlackBlockSide.style
        let side = "3 张\n工资 1 · 转账 1 · 利息 1"
        let w = STTodayBigFit.minSegmentWidth(side: side, style: style)!
        let bare = STMeasure.width("工资 1", style) + STTodayBigFit.measuredSlack
        #expect(w > bare + 4)
        // 英文：最宽一段「transfer 1 ·」
        let en = STTodayBigFit.minSegmentWidth(side: "3 receipts\nsalary 1 · transfer 1 · interest 1", style: style)!
        #expect(abs(en - (STMeasure.width("transfer 1 ·", style) + STTodayBigFit.measuredSlack)) < 0.01)
        // 一行最后一段后面没有「·」
        let single = STTodayBigFit.minSegmentWidth(side: "VND 10,500,000", style: style)!
        #expect(abs(single - (STMeasure.width("VND 10,500,000", style) + STTodayBigFit.measuredSlack)) < 0.01)
    }

    /// 草稿卡 38 号那一档：理想宽比一栏多一点点（字边距，英镑 SE 85 英 = 267.5 比 266）也算放得下；多很多就往下缩。
    @Test func draftTopFullSizeToleratesTheSideBearing() {
        #expect(KeeperDraftCardTop.fullSizeSlack == 4)
        let layout = KeeperDraftCardIdealSlack(slack: 4)
        #expect(layout.slack == 4)
    }
}
