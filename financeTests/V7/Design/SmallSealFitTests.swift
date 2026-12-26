//
//  SmallSealFitTests.swift
//  下一版 · 小屏 148 第一批（设计 DA §3，所有者已点头）：月结单两枚章（HELD / DONE）之间至少留 2（M1）：`STSealFit`。
//  跑法：bash scripts/v7/test.sh financeTests/SmallSealFitTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 月结单两枚章", .v7Serial)
struct SmallSealFitTests {

    // MARK: 月结单两枚章（STSealFit）

    @Test func chineseSealsDoNotOverlapSoNothingChanges() {
        // 「守」「结」14 号字都在 32 的框里：两枚之间 ≈ 3.4（≥ 2）⇒ 不缩，402 中文一个像素不变
        let held = STSealFit.textWidth("守"), done = STSealFit.textWidth("结")
        #expect(STSealFit.gap(heldText: held, doneText: done, distance: STSealFit.distance, scale: 1) >= STSealFit.minBetween)
        #expect(STSealFit.scale(heldText: held, doneText: done, distance: STSealFit.distance) == 1)
    }

    @Test func englishSealsAtFourteenWouldOverlapButTheTextShrinksIntoTheBoxSoScaleStaysOne() {
        // 稿图里英文 14 号的 HELD / DONE 比 32 宽、溢出两边、本来就压着（402 英也是）；所有者 501–508 题 503 A：字缩到框里（字宽 ≤ 23），两枚不再压上，缩 0.85 那一档不触发
        let held14 = STSealFit.textWidth("HELD"), done14 = STSealFit.textWidth("DONE")
        #expect(held14 > STSealFit.box && done14 > STSealFit.box)
        #expect(STSealFit.gap(heldText: held14, doneText: done14, distance: STSealFit.distance, scale: 1) < STSealFit.minBetween)
        let size = STSealFit.englishSize
        let held = STSealFit.textWidth("HELD", size: size), done = STSealFit.textWidth("DONE", size: size)
        #expect(held <= STSealFit.maxTextWidth && done <= STSealFit.maxTextWidth)
        #expect(STSealFit.scale(heldText: held, doneText: done, distance: STSealFit.distance) == 1)
        #expect(STSealFit.gap(heldText: held, doneText: done, distance: STSealFit.distance, scale: 1) >= STSealFit.minBetween)
    }

    @Test func sealScaleStepsAreMonotonic() {
        var last: CGFloat = 2
        for s in STSealFit.scales { #expect(s < last); last = s }
        let first = STSealFit.scales.first
        let second = STSealFit.scales.dropFirst().first
        #expect(first == 1)
        #expect(second == STStampFit.smallScale)
    }
}
