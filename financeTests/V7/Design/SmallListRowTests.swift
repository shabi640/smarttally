//
//  SmallListRowTests.swift
//  下一版 · 小屏 148（设计 DA §3 W1 / 点名表 144 / 145，D1 Q8，所有者已点头）：设置行（`STListRow`）的小字窄屏一行放不下只在「 · 」后折
//  （「保到 2027.01.14」「£2.99」这些段不被拆开 / 单独掉下去），402 及更宽（含 144 英在 402 上本来就有的折法）原来那一个 `STRich.plain` 不动；只守 W1。
//
//  钉住：假量法（mono 9 号：英文 / 数字约 5.5、汉字 9 + 字距 1.1 = 10.1，空格 5.5）按小字可用宽（SE 270、iPhone 16 288）喂数的折法；
//  实际排版：窄屏一行放不下折两行、放得下一行、402（narrow == false）一律原来的。
//  跑法：bash scripts/v7/test.sh financeTests/SmallListRowTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 设置行小字折行", .v7Serial)
struct SmallListRowTests {

    private func width(_ s: String) -> CGFloat {
        s.reduce(CGFloat(0)) { $0 + ($1.unicodeScalars.contains { STVerticalText.isUpright($0) } ? 10.1 : 5.5) }
    }
    private func rows(_ text: String, in maxWidth: CGFloat) -> [String] {
        let atoms = STFold.atoms(text)
        let f = STFold.flow(atoms: atoms, widths: atoms.map { width($0.text) }, space: 5.5, maxWidth: maxWidth)
        return f.ranges.map { r in r.map { i in atoms[i].text + (i < r.upperBound - 1 && atoms[i].gapAfter ? " " : "") }.joined() }
    }

    @Test func warrantyDateStaysOneSegment() {
        // 67 中：「房子铺 · 2025.01.14 买 · £449 · 保到 2027.01.14」SE 上原来拆成「保」/「到 2027.01.14」
        let r = rows("房子铺 · 2025.01.14 买 · £449 · 保到 2027.01.14", in: 200)
        #expect(r.joined(separator: " ") == "房子铺 · 2025.01.14 买 · £449 · 保到 2027.01.14")
        #expect(r.last == "保到 2027.01.14")
    }

    @Test func privacyRowFoldsAtTheDot() {
        // 72 中：「smarttally.bid/privacy · 收什么、不收什么、怎么删」
        #expect(rows("smarttally.bid/privacy · 收什么、不收什么、怎么删", in: 200) == ["smarttally.bid/privacy ·", "收什么、不收什么、怎么删"])
    }

    @Test func priceNeverFallsAlone() {
        // 144 中：「掌柜联网 · 首月免费到 12.01 · 之后每月 £2.99」金额跟它那一段一起走
        let r = rows("掌柜联网 · 首月免费到 12.01 · 之后每月 £2.99", in: 200)
        #expect(r.last == "之后每月 £2.99")
    }

    // MARK: 实际排版

    private func height<V: View>(_ view: V, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    private func small(_ s: String, width: CGFloat, narrow: Bool) -> CGFloat {
        let t = STType.mono(9, lh: 1.6, em: 0.12)
        let v = STListRowSmall(text: s, type: t)
            .frame(width: width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.stNarrow, narrow)
        return height(v, width: width)
    }

    @Test func narrowFoldsAtTheDotAndOneLineWhenItFits() {
        let t = STType.mono(9, lh: 1.6, em: 0.12)
        let s = "smarttally.bid/privacy · 收什么、不收什么、怎么删"
        let ideal = STMeasure.width(s, t)
        let line = small("X", width: 300, narrow: true)
        #expect(abs(small(s, width: ideal + 1, narrow: true) - line) < 0.6)
        #expect(abs(small(s, width: ideal - 20, narrow: true) - 2 * line) < 0.6)
    }
}
