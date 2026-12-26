//
//  SmallFieldFoldTests.swift
//  下一版 · 小屏 1.2（设计 DA §3 F1 + §5 的 07 / 14 / 18 / 64 / 115 / 138 / 139，所有者已点头）：字段行（`STField` / TAGS 那一行）的值被右边那件硬切成半个字，
//  现在放不下就折成两行（只在「 · 」后、「 → 」前、空格处断），行跟着长高，字号 15 不变。
//
//  钉住：
//  ① 纯函数 `STFieldFold.blocks`（箭头跟着后面那一块走）、`STFieldFold.flowLines`（TAGS 一行分行）；
//  ② 值那一格的排法（`STFold.atoms` + `flow`，宽按真字体 `STMeasure` 量；值那一格的宽 = 页内容宽 − 28 − 56 − 20 − 右边那件）：
//     07 英「Starbucks → Coffee, always」箭头前断、14 英「Nando's · Soho · in person」/ 「24 Nov 09:12 · logged late」、18 英 AA 行、
//     138 / 139 英 IOU / AA 行、64 英 TAX YEAR 都只在「 · 」后断；
//  ③ 实际排版（UIHostingController 里按 SwiftUI 量的高）：放得下 = 原来那一行的高（402 上没被切的屏一个像素不变）、放不下 = 行跟着长高；
//     TAGS 一行放得下 = 一行、放不下 = 「补记 · 线下 · 税」/「和客户吃饭」两行。
//  跑法：bash scripts/v7/test.sh financeTests/SmallFieldFoldTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 字段行值折行", .v7Serial)
struct SmallFieldFoldTests {

    private let vType = STType.sans(.bold, 15, lh: 1.3)
    private let space: CGFloat = STMeasure.width(" ", STType.sans(.bold, 15, lh: 1.3))

    // MARK: 纯函数

    @Test func arrowBlocksFollowTheArrow() {
        #expect(STFieldFold.blocks("Starbucks → Coffee, always") == ["Starbucks", "→ Coffee, always"])
        #expect(STFieldFold.blocks("A → B → C") == ["A", "→ B", "→ C"])
    }

    @Test func arrowBlocksIgnoreDottedAndPlainStrings() {
        #expect(STFieldFold.blocks("Nando's · Soho · in person").isEmpty)
        #expect(STFieldFold.blocks("以后「星巴克」都记到咖啡铺").isEmpty)
        #expect(STFieldFold.blocks("a → b · c").isEmpty)            // 带「 · 」的整串按 W1 切
    }

    @Test func onlyPlainValuesFold() {
        #expect(STFieldFold.folds(cursor: false, tag2: nil))
        #expect(!STFieldFold.folds(cursor: true, tag2: nil))
        #expect(!STFieldFold.folds(cursor: false, tag2: "x"))
    }

    @Test func flowLinesPackInOrderAndWrapWhenFull() {
        // 三块 60 / 30 / 80，空 6：宽 100 → 60 + 6 + 30 = 96 放得下，再放 80 放不下
        #expect(STFieldFold.flowLines(widths: [60, 30, 80], gap: 6, maxWidth: 100) == [0..<2, 2..<3])
        #expect(STFieldFold.flowLines(widths: [60, 30, 80], gap: 6, maxWidth: 400) == [0..<3])
        // 一块自己比一行还宽：自己占一行
        #expect(STFieldFold.flowLines(widths: [20, 150, 20], gap: 6, maxWidth: 100) == [0..<1, 1..<2, 2..<3])
        #expect(STFieldFold.flowLines(widths: [], gap: 6, maxWidth: 100).isEmpty)
        // 刚好等于行宽 = 放得下
        #expect(STFieldFold.flowLines(widths: [50, 50], gap: 6, maxWidth: 106) == [0..<2])
    }

    // MARK: 值那一格怎么折

    /// 值那一格的宽：页内容宽 − 左右内边距 28 − 键 56 − 两道间距 20 − 右边那件（`trailing`，0 = 没有）。
    private func valueWidth(page: CGFloat, trailing: CGFloat) -> CGFloat {
        page - 28 - 56 - 20 - (trailing > 0 ? trailing : -10)
    }

    private func rows(_ text: String, in maxWidth: CGFloat) -> [String] {
        let blocks = STFieldFold.blocks(text)
        let atoms = STFold.atoms(text, blocks: blocks)
        let ws = atoms.map { STMeasure.width($0.text, vType) }
        let f = STFold.flow(atoms: atoms, widths: ws, space: space, maxWidth: maxWidth, avoidOrphan: !text.contains(" · "))
        return f.ranges.map { r in
            r.map { i in atoms[i].text + (i < r.upperBound - 1 && atoms[i].gapAfter ? " " : "") }.joined()
        }
    }

    // 页内容宽：SE 375 → 343（iPhone 16 的 393 → 361 上这几行有的放得下，见 `everyBreakFallsAfterADot`）
    @Test func learnRowBreaksBeforeTheArrow() {
        // 07 英：值那一格右边是 44 宽的开关
        let w = valueWidth(page: 343, trailing: 44)
        #expect(rows("Starbucks → Coffee, always", in: w) == ["Starbucks", "→ Coffee, always"])
    }

    @Test func whereRowBreaksAfterTheDot() {
        // 14 英 WHERE：右边「MAP」小钮约 36 宽
        let w = valueWidth(page: 343, trailing: 36)
        #expect(rows("Nando's · Soho · in person", in: w) == ["Nando's · Soho ·", "in person"])
    }

    @Test func addedRowBreaksAfterTheDot() {
        // 14 英 ADDED：右边「+1 stamp」贴纸约 78 宽
        let w = valueWidth(page: 343, trailing: 78)
        #expect(rows("24 Nov 09:12 · logged late", in: w) == ["24 Nov 09:12 ·", "logged late"])
    }

    @Test func aaRowKeepsTheSegmentsWhole() {
        // 18 英 AA 行：右边「BY KEEPER」贴纸约 78 宽
        let w = valueWidth(page: 343, trailing: 78)
        #expect(rows("4 people · equal · I paid", in: w) == ["4 people · equal ·", "I paid"])
    }

    @Test func iouAndAARowsOfThe138Receipt() {
        // 138 / 139 英：右边「EDIT」「IOU」小钮约 41 / 34 宽
        #expect(rows("4 people · even · £96 in all", in: valueWidth(page: 343, trailing: 41)) == ["4 people · even ·", "£96 in all"])
        #expect(rows("I owe Li · repaid £10 · £14 left", in: valueWidth(page: 343, trailing: 34)) == ["I owe Li · repaid £10 ·", "£14 left"])
    }

    @Test func chineseIOURowBreaksAfterADot() {
        // 138 中：「我欠小李 · 还了 £10 · 剩 £14」，右边「欠条」小钮约 40 宽。SE 上放得下（zh 字窄）就一行；窄到放不下才在「 · 」后断
        let r = rows("我欠小李 · 还了 £10 · 剩 £14", in: 150)
        #expect(r.count == 2)
        #expect(r.first?.hasSuffix(" ·") == true)
    }

    @Test(arguments: [343.0, 361.0])
    func everyBreakFallsAfterADot(_ page: Double) {
        // 任何页宽：在「 · 」处断的串，每一处换行都落在「·」后面，拼回去还是原句
        for s in ["Nando's · Soho · in person", "24 Nov 09:12 · logged late", "4 people · equal · I paid",
                  "4 people · even · £96 in all", "I owe Li · repaid £10 · £14 left"] {
            for tag in [CGFloat(34), 41, 78] {
                let r = rows(s, in: valueWidth(page: CGFloat(page), trailing: tag))
                #expect(r.joined(separator: " ") == s)
                for line in r.dropLast() { #expect(line.hasSuffix(" ·")) }
            }
        }
    }

    @Test func taxYearRowOnTheSticker() {
        // 64 英（弹层里，字段行比页内容窄 16 + 弹层内边距）：402 的弹层里值那一格约 276（没有右边那件）、SE 约 249
        for w in [CGFloat(276), CGFloat(249)] {
            let r = rows("2026 / 27 · from 6 Apr · receipt no. 23", in: w)
            #expect(r.count == 2)
            #expect(r.joined(separator: " ") == "2026 / 27 · from 6 Apr · receipt no. 23")
            #expect(r.first?.hasSuffix(" ·") == true)           // 断在「·」后，段内不断
        }
    }

    @Test func placeholderFoldsAtSpacesAndKeepsTheLastLineLong() {
        // 115 英灰色占位字「Add total and head count (optional)」：没有「 · 」，在空格处折，末行不孤字（W2）
        let r = rows("Add total and head count (optional)", in: 170)
        #expect(r.count == 2)
        #expect(r.joined(separator: " ") == "Add total and head count (optional)")
    }

    // MARK: 实际排版（SwiftUI 量的高）

    private func height<V: View>(_ view: V, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    private func field(_ v: String, tag: String? = nil, width: CGFloat) -> CGFloat {
        let f = STField(k: "WHERE", v: v, tag: tag, tight: true)
            .frame(width: width)
            .environment(\.stEnglish, true)
        return height(f, width: width)
    }

    @Test func shortValueKeepsTheOneLineRow() {
        // 放得下 = 原来那一行：tight 行最小高 40
        #expect(abs(field("Nando's", tag: "MAP", width: 343) - 40) < 0.01)
        #expect(abs(field("Nando's", tag: "MAP", width: 370) - 40) < 0.01)
    }

    @Test func longValueGrowsTheRow() {
        // 放不下：折成两行，行跟着长高：39（两行 19.5）+ 上下内边距 14 = 53
        let one = field("Nando's", tag: "MAP", width: 343)
        let two = field("Nando's · Soho · in person", tag: "MAP", width: 343)
        #expect(abs(two - (14 + 2 * 19.5)) < 0.5)           // @3x 的机器上落在 1/3 点格上
        #expect(two > one)
    }

    @Test func the402RowThatFitsStaysOneLine() {
        // 402 的页内容宽 370：「Nando's · Soho · in person」放得下（约 200 < 值那一格 ≈ 250）= 一行；没被切的不动
        #expect(abs(field("Nando's · Soho · in person", tag: "MAP", width: 370) - 40) < 0.01)
    }

    // MARK: TAGS 一行

    private func tags(_ marks: [String], _ stickers: [String], _ trailing: String?, width: CGFloat) -> CGFloat {
        height(ReceiptTagsField(marks: marks, stickers: stickers, trailing: trailing).frame(width: width).environment(\.stEnglish, true),
               width: width)
    }

    @Test func tagsRowFitsOnOneLineWhenItFits() {
        #expect(abs(tags(["Late"], [], nil, width: 343) - 40) < 0.01)
        #expect(abs(tags(["Late", "In person"], ["Tax"], nil, width: 370) - 40) < 0.01)
    }

    @Test func tagsRowFoldsWhenTheNoteDoesNotFit() {
        // 「Late · In person · [Tax] client dinner」+ 右边「stickers」标签放不下 ⇒ 备注掉到下一行：
        // 14 上下内边距 + 第一行（贴纸块 21.5）+ 第二行（备注 19.5）
        let h = tags(["Late", "In person"], ["Tax"], "client dinner", width: 343)
        #expect(abs(h - (14 + 21.5 + 19.5)) < 0.5)
    }
}
