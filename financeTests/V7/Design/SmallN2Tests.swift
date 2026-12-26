//
//  SmallN2Tests.swift
//  下一版 · 小屏 N2（设计答复 151 末尾那条，所有者已点头）：弹层中段放不下、正在能滑时，点亮着的大金额框 = 把中段滚到底（键盘全露）。
//
//  钉住两样纯的东西：
//  ① 环境值 `\.stSheetRevealEnd` 默认是 nil（放得下的弹层 / 页面上的数框读到的就是它：不加手势、不加读屏特征，和改之前一样），设了能取回、再设回 nil 能清掉；
//  ② `STSheetAmountTap.outcome(lit:canReveal:)`：亮着 + 有动作 ⇒ 滚；亮着 + 没动作 ⇒ 照旧；没亮 ⇒ 照旧（换焦点），不管有没有动作。
//  滚动本身（`ScrollPosition.scrollTo(edge: .bottom)` + 动画）是 SwiftUI 的事，这里测不到，要真机 / 模拟器的矮屏实拍看。
//  跑法：bash scripts/v7/test.sh financeTests/V7/Design（一次只传一个套件，见 CLAUDE.md）
//

import Testing
import SwiftUI
@testable import finance

@MainActor
@Suite("小屏 N2 · 点亮着的大金额框滚到底")
struct SmallN2Tests {

    // MARK: ① 环境值

    @Test func revealEndDefaultsToNil() {
        // 默认没有动作：放得下的弹层不进 ScrollView，不设；页面上的数框（进店页）更不设
        #expect(STSheetRevealEndKey.defaultValue == nil)
        #expect(EnvironmentValues().stSheetRevealEnd == nil)
    }

    @Test func revealEndRoundTripsThroughEnvironmentValues() {
        var env = EnvironmentValues()
        var calls = 0
        env.stSheetRevealEnd = { calls += 1 }
        #expect(env.stSheetRevealEnd != nil)
        env.stSheetRevealEnd?()
        env.stSheetRevealEnd?()
        #expect(calls == 2)
        env.stSheetRevealEnd = nil
        #expect(env.stSheetRevealEnd == nil)
    }

    @Test func revealDoesNotChangeTheDefaultStartAnchor() {
        // 一进来仍然停在顶上（答复 151 的决定不变；这一条只加点按）
        #expect(STOverflowStart.anchor == nil)
    }

    // MARK: ② 点了做什么

    @Test func litAndCanRevealScrolls() {
        #expect(STSheetAmountTap.outcome(lit: true, canReveal: true) == .reveal)
    }

    @Test func litWithoutActionStaysAsBefore() {
        // 放得下（环境值 nil）：单个数框什么都不发生，两个数框亮着的那个照旧走原来的点按
        #expect(STSheetAmountTap.outcome(lit: true, canReveal: false) == .asBefore)
    }

    @Test func notLitStaysAsBeforeEvenWhenItCouldScroll() {
        // 两个数框里没亮的那个：照旧只换焦点，不滚
        #expect(STSheetAmountTap.outcome(lit: false, canReveal: true) == .asBefore)
        #expect(STSheetAmountTap.outcome(lit: false, canReveal: false) == .asBefore)
    }

    @Test func outcomeTableIsExhaustive() {
        // 四种组合里只有「亮着 + 有动作」会滚
        let cases: [(lit: Bool, can: Bool, want: STSheetAmountTap.Outcome)] = [
            (true, true, .reveal), (true, false, .asBefore), (false, true, .asBefore), (false, false, .asBefore),
        ]
        for c in cases {
            #expect(STSheetAmountTap.outcome(lit: c.lit, canReveal: c.can) == c.want)
        }
    }

    @Test func singleBoxCountsAsLitAndFollowsTheEnvironmentValue() {
        // 单个数框（`STAmountBox`）永远算亮着：有动作才滚，没动作什么都不发生（outcome 只看环境值有没有）
        var env = EnvironmentValues()
        #expect(STSheetAmountTap.outcome(lit: true, canReveal: env.stSheetRevealEnd != nil) == .asBefore)
        env.stSheetRevealEnd = {}
        #expect(STSheetAmountTap.outcome(lit: true, canReveal: env.stSheetRevealEnd != nil) == .reveal)
    }
}
