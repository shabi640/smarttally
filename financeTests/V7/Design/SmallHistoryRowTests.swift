//
//  SmallHistoryRowTests.swift
//  下一版 · 小屏 148（设计 DA §3 W1 / W2 / W3，D1 Q10，所有者已点头）：52 回执的一行（`KeeperLogRow`）窄屏上
//  ① 标题（后面接谁做的标签）一行放不下：金额不单独掉下去（W2：末行不留孤词 / 金额，把前一个词带下去）、「 → 」前断、标签跟在最后一个词后面；
//  ② 说明行只在「 · 」后折（W1）。说明行（`Text`）所有宽都接折行件（`wideJudged: true`，放得下 = 原视图）；标题那一支（`HStack`）402 及更宽不动。
//
//  钉住：`KeeperLogTitleLayout.rows`（纯函数，标签和最后一个词绑在一起、W2 只看字）；实际排版（UIHostingController）：说明行 W1、标题折行后标签在最后一行。
//  回执列里字的可用宽：SE（375）≈ 217、iPhone 16（393）≈ 235。
//  跑法：bash scripts/v7/test.sh financeTests/SmallHistoryRowTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 回执行折行", .v7Serial)
struct SmallHistoryRowTests {

    // 假量法：14 号粗体每个字符约 7.4（汉字 14），一个空格 3.4，标签 58
    private func width(_ s: String) -> CGFloat {
        s.reduce(CGFloat(0)) { $0 + ($1.unicodeScalars.contains { STVerticalText.isUpright($0) } ? 14 : 7.4) }
    }
    private let space: CGFloat = 3.4
    private let tagW: CGFloat = 58
    private let tagGap: CGFloat = 14 * 0.224

    private func rows(_ title: String, tag: Bool, in maxWidth: CGFloat) -> [String] {
        let atoms = STFold.atoms(title, blocks: STFieldFold.blocks(title))
        let rs = KeeperLogTitleLayout.rows(atoms: atoms, widths: atoms.map { width($0.text) }, space: space,
                                           tagWidth: tag ? tagW : nil, tagGap: tagGap, maxWidth: maxWidth)
        return rs.map { r in r.map { i in atoms[i].text + (i < r.upperBound - 1 && atoms[i].gapAfter ? " " : "") }.joined() }
    }

    @Test func amountNeverFallsAloneAndTheTagStaysWithIt() {
        // 52 英：「Logged Starbucks £32.00」+ 标签放不下一行 ⇒「Logged」/「Starbucks £32.00 [标签]」
        #expect(rows("Logged Starbucks £32.00", tag: true, in: 217) == ["Logged", "Starbucks £32.00"])
        #expect(rows("Logged Starbucks £32.00", tag: true, in: 200) == ["Logged", "Starbucks £32.00"])
    }

    @Test func fitsOnOneRowWithTheTag() {
        #expect(rows("Logged TfL £6.70", tag: true, in: 217) == ["Logged TfL £6.70"])
        #expect(rows("Logged Starbucks £32.00", tag: false, in: 217) == ["Logged Starbucks £32.00"])
    }

    @Test func arrowGoesWithWhatFollowsIt() {
        // 75 中「改金额 星巴克 £32.00 → £23.00」：「→ £23.00」整块下去
        #expect(rows("改金额 星巴克 £32.00 → £23.00", tag: false, in: 150) == ["改金额 星巴克 £32.00", "→ £23.00"])
    }

    // MARK: 实际排版

    private func height<V: View>(_ view: V, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    private func detail(_ s: String, width: CGFloat, narrow: Bool) -> CGFloat {
        height(KeeperLogDetail(text: s).frame(width: width, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    .environment(\.stNarrow, narrow), width: width)
    }

    @Test func detailFoldsAtTheDotOnNarrowOnly() {
        let one = detail("X", width: 300, narrow: true)
        let s = "Coffee shop · Keeper, from \"Starbucks 32\""
        let ideal = STMeasure.width(s, STType.mono(10, lh: 1.4))
        // 一行放得下
        #expect(abs(detail(s, width: ideal + 1, narrow: true) - one) < 0.01)
        // 放不下：「Coffee shop ·」/「Keeper, from "Starbucks 32"」两行（第二段 27 个字符放得进 217）
        #expect(abs(detail(s, width: 217, narrow: true) - 2 * one) < 0.6)
    }

    @Test func titleWithTagIsTallerOnNarrowOnlyWhenItDoesNotFit() {
        let row = HistoryModel.Row(id: UUID(), tm: "14:03", title: "Logged Starbucks £32.00", tag: "Keeper", detail: nil, trailing: .undo, struck: false)
        let wide = height(KeeperLogTitle(row: row).frame(width: 400, alignment: .leading).environment(\.stNarrow, true), width: 400)
        let tight = height(KeeperLogTitle(row: row).frame(width: 217, alignment: .leading).environment(\.stNarrow, true), width: 217)
        #expect(tight > wide + 10)                                             // 折成两行：比一行高
        // 402 及更宽（narrow == false）：原来的 HStack，放得下时和窄屏那一支一样高
        let old = height(KeeperLogTitle(row: row).frame(width: 400, alignment: .leading).environment(\.stNarrow, false), width: 400)
        #expect(abs(old - wide) < 0.01)
    }
}
