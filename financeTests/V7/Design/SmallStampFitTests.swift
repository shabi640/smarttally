//
//  SmallStampFitTests.swift
//  下一版 · 小屏 148 第一批（设计 DA §3，所有者已点头）：小票合计行的章不压字（M1）：`STStampFit`（歪出去那一截 + 6）、`STTotalStampRow` 的梯子。
//  跑法：bash scripts/v7/test.sh financeTests/SmallStampFitTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 小票章", .v7Serial)
struct SmallStampFitTests {

    // MARK: 章（M1）

    @Test func stampOverhangIsZeroWhenNotRotated() {
        #expect(STStampFit.overhang(width: 80, height: 29, degrees: 0) == 0)
    }

    @Test func stampOverhangGrowsWithHeightAndAngle() {
        let a = STStampFit.overhang(width: 80, height: 29, degrees: -8)
        // 歪 8°：外框宽 = 80 cos8 + 29 sin8 = 79.2 + 4.0，比不歪多 (83.2 − 80) / 2 ≈ 1.6
        #expect(a > 1.2 && a < 2.2)
        #expect(STStampFit.overhang(width: 80, height: 29, degrees: -12) > a)
        #expect(STStampFit.overhang(width: 80, height: 40, degrees: -8) > a)
    }

    @Test func stampSideGapIsSixPlusOverhang() {
        let g = STStampFit.sideGap(width: 80, height: 29, degrees: -8)
        let six: CGFloat = 6
        #expect(abs(g - (six + STStampFit.overhang(width: 80, height: 29, degrees: -8))) < 0.0001)
    }

    @Test func stampWidthShrinksWhenTrackingTightensAndWhenScaled() {
        let wide = STStampFit.width(text: "LOGGED", size: 13, em: STStampFit.normalEm)
        let tight = STStampFit.width(text: "LOGGED", size: 13, em: STStampFit.tightEm)
        let small = STStampFit.width(text: "LOGGED", size: 13, em: STStampFit.tightEm, scale: STStampFit.smallScale)
        #expect(wide > tight)
        #expect(tight > small)
    }

    @Test func stampLadderConstantsMatchTheAnswer() {
        let tightEm: CGFloat = 0.08, small: CGFloat = 0.85, six: CGFloat = 6
        #expect(STStampFit.tightEm == tightEm)
        #expect(STStampFit.smallScale == small)
        #expect(STStampFit.minGap == six)
    }

    private func height<V: View>(_ v: V, width: CGFloat, narrow: Bool) -> CGFloat {
        let host = UIHostingController(rootView: v.frame(width: width).environment(\.stNarrow, narrow).environment(\.stEnglish, true))
        return host.sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    @Test func totalStampRowStacksTheStampAboveWhenNothingElseFits() {
        let row = STTotalStampRow(label: "LOGGED · NOT PAID", amount: "£24.00", stamp: "LOGGED", lime: false, english: true)
        let wide = height(row, width: 520, narrow: true)
        let tight = height(row, width: 150, narrow: true)
        #expect(tight > wide)                                // 150 里章挪到金额上面一行（多一个章高）
        // 够宽的时候（402 小票内宽）和 plainTotalRow 的高一样：一行 = 11 × 1.6 与 Anton 24 的行盒，加上虚线和上下内边距
        let plain = UIHostingController(rootView: HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: "LOGGED · NOT PAID").stType(.mono(11, bold: true, lh: 1.6, em: 0.06)).fixedSize()
            Spacer(minLength: 0)
            STReceiptStamp(text: "LOGGED", size: 13).rotationEffect(.degrees(-8))
            Spacer(minLength: 0)
            Text(verbatim: "£24.00").stType(.display(24, lh: 1, em: 0.06 * 11 / 24)).fixedSize()
        }.padding(.top, 2 + 7).padding(.top, 8).frame(width: 520).environment(\.stEnglish, true))
            .sizeThatFits(in: CGSize(width: 520, height: 10_000)).height
        #expect(wide == plain)
    }
}
