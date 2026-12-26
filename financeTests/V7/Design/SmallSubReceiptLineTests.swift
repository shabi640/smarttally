//
//  SmallSubReceiptLineTests.swift
//  小屏第二轮 W8 件 4（设计 DA §3 W1；W5 没修到的 148-16-104英-208）：订阅小票灰行（`SubReceiptLine`，设置 › 订阅「Next」那一行）的小字
//  （`SubReceiptLineSub`）窄屏上一行放不下只在「 · 」后折：「Auto-renews ·」/「cancel by 11.30: no charge」，不再折成「…cancel by 11.30:」/「no charge」；
//  放得下 = 原来那一个 `Text` 一行；402 及更宽（`stNarrow` = false）永远是原来的。
//
//  数：SE 上这一行的小字列宽约 224（SE 实拍：小字起点 x 79、金额起点 x 311、间距 8 ⇒ 列右缘 303）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallSubReceiptLineTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 订阅小票灰行小字折行（SubReceiptLineSub）", .v7Serial)
struct SmallSubReceiptLineTests {
    private let text = "Auto-renews · cancel by 11.30: no charge"
    private let style = SubReceiptLineSub.style
    /// SE 上小字那一列的宽（见文件头）。
    private let seColumn: CGFloat = 224

    private func height(narrow: Bool, width: CGFloat) -> CGFloat {
        let v = SubReceiptLineSub(text: text)
            .frame(width: width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.stNarrow, narrow)
        return UIHostingController(rootView: v).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    @Test func oneLineDoesNotFitOnSE() {
        let ideal = STMeasure.width(text, style)
        #expect(ideal > seColumn, "前提：一行放不下 SE 的小字列（\(ideal) 对 \(seColumn)）")
    }

    @Test func foldsOnlyAtTheDotAndTheDotStaysOnTheFirstLine() {
        #expect(SmallFoldRows.rows(text, style, in: seColumn) == ["Auto-renews ·", "cancel by 11.30: no charge"])
    }

    @Test func theSystemsOwnWrapBreaksW1SoTheFoldTakesOver() {
        // 系统自己折成「Auto-renews · cancel by 11.30:」/「no charge」：「no charge」是 W1 一段里的字，不许断开 ⇒ 违规，接管
        let atoms = STFold.atoms(text)
        let ws = atoms.map { STMeasure.width($0.text, style) }
        let space = STMeasure.width(" ", style)
        let dot = STMeasure.width("·", style)
        #expect(STFold.keepsNaturalWrap(atoms: atoms, widths: ws, space: space, dotWidth: dot, maxWidth: seColumn, avoidOrphan: false) == false)
    }

    @Test func narrowIsTwoLinesOnSEAndOneLineWhenItFits() {
        let ideal = STMeasure.width(text, style)
        let one = height(narrow: true, width: ideal + 1)
        #expect(abs(one - 14) < 0.6, "一行 = 10 × 1.4")
        #expect(abs(height(narrow: true, width: seColumn) - 2 * one) < 0.6)
    }

    @Test func notNarrowIsTheOldSingleText() {
        // 402：放得下一行，一行；窄的宽上原来那个 Text 自己折（这里不拿它的折法断言，只断言没有接管：行数不多于窄屏接管的）
        let ideal = STMeasure.width(text, style)
        #expect(abs(height(narrow: false, width: ideal + 1) - 14) < 0.6)
        #expect(height(narrow: false, width: seColumn) <= height(narrow: true, width: seColumn) + 0.6)
    }
}
