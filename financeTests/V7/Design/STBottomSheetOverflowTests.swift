//
//  STBottomSheetOverflowTests.swift
//  v7 设计层 · 弹层放不下时（矮屏，例 iPhone SE）：标题 / 钮钉住、只有中段能滑；放得下时和改之前逐点一样。
//
//  ① `STSheetOverflow.cut`（扣多少）、`STSheetOverflow.scrolls`（中段该不该换成 ScrollView）与 `STSheetOverflow.tail`（内层竖排结尾补多少）三个纯函数；
//  ② 用 `UIHostingController.sizeThatFits(in:)` 量整张 `STBottomSheet`：放得下 = 旧写法参照（`OldSheetReference`，改之前的 body 抄一份）；
//     放不下 ≤ 提议高度（键盘没起来 / 起来都一样：题 153-A 起键盘起来时也收）；
//  ③ `STOverflowStart.anchor` 默认 nil（一进来停在顶上）。
//  跑法：bash scripts/v7/test.sh financeTests/V7/Design
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("ST 弹层放不下", .serialized, .v7Serial)
struct STBottomSheetOverflowTests {

    // MARK: ① 纯函数

    @Test func cutIsZeroWhenItFits() {
        // 放得下（理想高度 ≤ 提议高度）
        #expect(STSheetOverflow.cut(ideal: 300, proposed: 600, clamps: true, hasScroller: true) == 0)
        #expect(STSheetOverflow.cut(ideal: 600, proposed: 600, clamps: true, hasScroller: true) == 0)
    }

    @Test func cutIsTheOverflowWhenItDoesNotFit() {
        #expect(STSheetOverflow.cut(ideal: 700, proposed: 600, clamps: true, hasScroller: true) == 100)
        #expect(STSheetOverflow.cut(ideal: 600.75, proposed: 600, clamps: true, hasScroller: true) == 0.75)
    }

    @Test func cutIsZeroWhenKeyboardIsUp() {
        // clamps == false（键盘起来了）：不收
        #expect(STSheetOverflow.cut(ideal: 700, proposed: 600, clamps: false, hasScroller: true) == 0)
    }

    @Test func cutIsZeroWithoutAFiniteProposal() {
        #expect(STSheetOverflow.cut(ideal: 700, proposed: nil, clamps: true, hasScroller: true) == 0)
        #expect(STSheetOverflow.cut(ideal: 700, proposed: .infinity, clamps: true, hasScroller: true) == 0)
    }

    @Test func cutIsZeroWithoutAScroller() {
        #expect(STSheetOverflow.cut(ideal: 700, proposed: 600, clamps: true, hasScroller: false) == 0)
    }

    @Test func cutIgnoresFloatingPointDust() {
        // 超出 0.3（≤ 0.5）当放得下
        #expect(STSheetOverflow.cut(ideal: 600.3, proposed: 600, clamps: true, hasScroller: true) == 0)
        #expect(STSheetOverflow.cut(ideal: 600.5, proposed: 600, clamps: true, hasScroller: true) == 0)
    }

    @Test func scrollsOnlyWhenContentReallyExceedsTheGivenHeight() {
        // 放得下 → 不滑（含「刚好」与 ≤ 0.5 的浮点尾巴）；超过 0.5 → 滑。键盘没起来（0）。
        #expect(STSheetOverflow.scrolls(contentHeight: 300, givenHeight: 400, keyboard: 0, current: false) == false)
        #expect(STSheetOverflow.scrolls(contentHeight: 400, givenHeight: 400, keyboard: 0, current: false) == false)
        #expect(STSheetOverflow.scrolls(contentHeight: 400.3, givenHeight: 400, keyboard: 0, current: false) == false)
        #expect(STSheetOverflow.scrolls(contentHeight: 400.5, givenHeight: 400, keyboard: 0, current: false) == false)
        #expect(STSheetOverflow.scrolls(contentHeight: 400.6, givenHeight: 400, keyboard: 0, current: false) == true)
        #expect(STSheetOverflow.scrolls(contentHeight: 700, givenHeight: 400, keyboard: 0, current: false) == true)
        // 现在的值不影响键盘没起来时的结论（能从滑回到不滑，也能从不滑到滑）
        #expect(STSheetOverflow.scrolls(contentHeight: 300, givenHeight: 400, keyboard: 0, current: true) == false)
        #expect(STSheetOverflow.scrolls(contentHeight: 700, givenHeight: 400, keyboard: 0, current: true) == true)
    }

    @Test func scrollsKeepsItsValueWhileTheKeyboardIsUp() {
        // 键盘起来（> 0）：不管量到什么，保持原值（两种原值都测；放得下 / 放不下的量值各一）
        for current in [true, false] {
            #expect(STSheetOverflow.scrolls(contentHeight: 300, givenHeight: 400, keyboard: 300, current: current) == current)
            #expect(STSheetOverflow.scrolls(contentHeight: 700, givenHeight: 400, keyboard: 300, current: current) == current)
            #expect(STSheetOverflow.scrolls(contentHeight: 700, givenHeight: 700, keyboard: 0.5, current: current) == current)
        }
    }

    @Test func isAtBottomOnlyWhenTheContentReallyScrollsAndTheOffsetIsAtTheEnd() {
        // 小屏第二轮 W8 件 1（设计 D2 第 1 条）：中段在底 ⇒ 内容变高 / 变矮仍停在底；不在底照旧顶上不动。判据：最多能滑的量 > 1，且滚动量 ≥ 最大量 − 1。
        // 内容 600、视口 400 ⇒ 最大量 200
        #expect(STSheetOverflow.isAtBottom(offset: 200, viewport: 400, content: 600) == true)
        #expect(STSheetOverflow.isAtBottom(offset: 199, viewport: 400, content: 600) == true)     // 差 1 吃浮点尾巴
        #expect(STSheetOverflow.isAtBottom(offset: 198.9, viewport: 400, content: 600) == false)
        #expect(STSheetOverflow.isAtBottom(offset: 0, viewport: 400, content: 600) == false)       // 在顶上
        #expect(STSheetOverflow.isAtBottom(offset: 100, viewport: 400, content: 600) == false)     // 拖到一半
        #expect(STSheetOverflow.isAtBottom(offset: 214, viewport: 400, content: 600) == true)      // 回弹拉过头也算在底
    }

    @Test func isAtBottomIsFalseWhenNothingToScroll() {
        // 放得下 / 只多出 1 以内：没得滑，算不在底（之后内容再长出来时停在顶上，不被往下拽）
        #expect(STSheetOverflow.isAtBottom(offset: 0, viewport: 400, content: 300) == false)
        #expect(STSheetOverflow.isAtBottom(offset: 0, viewport: 400, content: 400) == false)
        #expect(STSheetOverflow.isAtBottom(offset: 0, viewport: 400, content: 401) == false)
        #expect(STSheetOverflow.isAtBottom(offset: 0, viewport: 400, content: 401.5) == false)     // 多出 1.5：有得滑，但在顶上（0 < 1.5 − 1）
        #expect(STSheetOverflow.isAtBottom(offset: 1.5, viewport: 400, content: 401.6) == true)
    }

    @Test func tailLiteralValues() {
        // nextTop 12（后面有钮 / foot）：最后一块的下外边距 0 / 8 / 20 / −4
        #expect(STSheetOverflow.tail(prevBottom: 0, nextTop: 12) == 0)
        #expect(STSheetOverflow.tail(prevBottom: 8, nextTop: 12) == 0)
        #expect(STSheetOverflow.tail(prevBottom: 20, nextTop: 12) == 8)
        #expect(STSheetOverflow.tail(prevBottom: -4, nextTop: 12) == -4)
        // nextTop 0（后面什么都没有）：补的就是原来结尾的下外边距
        #expect(STSheetOverflow.tail(prevBottom: 0, nextTop: 0) == 0)
        #expect(STSheetOverflow.tail(prevBottom: 8, nextTop: 0) == 8)
        #expect(STSheetOverflow.tail(prevBottom: 20, nextTop: 0) == 20)
        #expect(STSheetOverflow.tail(prevBottom: -4, nextTop: 0) == -4)
        // 中段没有孩子
        #expect(STSheetOverflow.tail(prevBottom: nil, nextTop: 12) == 0)
        #expect(STSheetOverflow.tail(prevBottom: nil, nextTop: 0) == 0)
    }

    @Test func tailPlusOuterCollapseEqualsOldSTFlowSpacing() {
        // 原来：`STFlow` 里最后一块的下外边距直接和后面那块的上外边距折叠（后面没有块 = 结尾加它自己）。
        // 现在：内层结尾补 tail，外层再把「上下外边距都是 0 的中段」和后面那块折叠。两边必须逐个相等。
        for nextTop: CGFloat in [0, 12] {
            for bottom: CGFloat in [0, 8, 20, -4] {
                let old = STFlow.collapse(bottom, nextTop)
                let new = STSheetOverflow.tail(prevBottom: bottom, nextTop: nextTop) + STFlow.collapse(0, nextTop)
                #expect(old == new, "nextTop \(nextTop) · 下外边距 \(bottom)：旧 \(old) ≠ 新 \(new)")
            }
        }
    }

    // MARK: ①b limit（弹层最高 = 窗口高 − 顶部安全区；SE 上真键盘验出来的补丁）

    @Test func limitLeavesTheProposalAloneWhenTheHostIsNotTallerThanTheScreen() {
        // 壳的宿主（SE 375×667、顶部安全区 20）：宿主给 647，竖排外面上 13 + 下 34 ⇒ 竖排拿到 600；窗口那边也是 647 − 47 = 600 ⇒ 不变
        let screen: CGFloat = 647
        let reserve: CGFloat = 47
        let proposed: CGFloat = 600
        let r: CGFloat? = STSheetOverflow.limit(proposed: proposed, screenMax: screen, reserve: reserve)
        #expect(r == proposed)
        // 宿主给得比窗口小（分屏 / 小窗）：用宿主给的
        let small: CGFloat = 300
        let r2: CGFloat? = STSheetOverflow.limit(proposed: small, screenMax: screen, reserve: reserve)
        #expect(r2 == small)
    }

    @Test func limitPullsInAHostThatIncludesTheStatusBar() {
        // 套了 `.ignoresSafeArea()` 的本页弹层宿主：给 667，键盘 260：竖排拿到 667 − 13 − 260 = 394；窗口那边 647 − 273 = 374 ⇒ 收到 374（顶边落在状态栏底，不是 y = 0）
        let screen: CGFloat = 647
        let reserve: CGFloat = 273
        let proposed: CGFloat = 394
        let r: CGFloat? = STSheetOverflow.limit(proposed: proposed, screenMax: screen, reserve: reserve)
        let expected: CGFloat = 374
        #expect(r == expected)
    }

    @Test func limitPullsInTheKeyboardOvershootOfTheShellHost() {
        // SE 真键盘实测（45 记一笔进账）：壳的宿主给的比 647 多 7.75，竖排拿到 381.75；窗口那边 374 ⇒ 收到 374
        let screen: CGFloat = 647
        let reserve: CGFloat = 273
        let proposed: CGFloat = 381.75
        let r: CGFloat? = STSheetOverflow.limit(proposed: proposed, screenMax: screen, reserve: reserve)
        let expected: CGFloat = 374
        #expect(r == expected)
    }

    @Test func limitDoesNothingWithoutAFiniteProposalOrAWindow() {
        let reserve: CGFloat = 47
        let screen: CGFloat = 647
        #expect(STSheetOverflow.limit(proposed: nil, screenMax: screen, reserve: reserve) == nil)
        let inf: CGFloat = .infinity
        let r: CGFloat? = STSheetOverflow.limit(proposed: inf, screenMax: screen, reserve: reserve)
        #expect(r == inf)
        // 取不到窗口 = 不另限
        let proposed: CGFloat = 600
        let r2: CGFloat? = STSheetOverflow.limit(proposed: proposed, screenMax: nil, reserve: reserve)
        #expect(r2 == proposed)
    }

    @Test func limitNeverGoesNegative() {
        // 窗口比 reserve 还矮（不会发生，保险）：给 0，不给负数
        let proposed: CGFloat = 100
        let r: CGFloat? = STSheetOverflow.limit(proposed: proposed, screenMax: 50, reserve: 300)
        let zero: CGFloat = 0
        #expect(r == zero)
    }

    // MARK: ② 整张弹层量高

    @Test func fittingSheetIsPointForPointTheOldOne() {
        var mismatches: [String] = []
        for width: CGFloat in [375, 402] {
            for firstTop: CGFloat in [6, -4] {
                for lastBottom: CGFloat in [0, 20, -4] {
                    for buttons in [true, false] {
                        for foot in OverflowSheetSpec.Foot.allCases {
                            let spec = OverflowSheetSpec(lines: 2, firstTop: firstTop, lastBottom: lastBottom,
                                                         buttons: buttons, foot: foot, sub: true,
                                                         width: width, keyboard: 0, proposedHeight: 10_000)
                            let h = heights(spec)
                            if abs(h.new - h.old) > 0.01 {
                                mismatches.append("宽 \(width) 首上 \(firstTop) 末下 \(lastBottom) 钮 \(buttons) foot \(foot)：新 \(h.new) 旧 \(h.old)")
                            }
                        }
                    }
                }
            }
        }
        if !mismatches.isEmpty { Issue.record("放得下时和旧写法不一样：\n\(mismatches.joined(separator: "\n"))") }
    }

    @Test func overflowingSheetNeverTallerThanTheProposal() {
        for width: CGFloat in [375, 402] {
            let spec = OverflowSheetSpec(lines: 30, firstTop: 6, lastBottom: 20, buttons: true, foot: .text, sub: true,
                                         width: width, keyboard: 0, proposedHeight: 600)
            let h = heights(spec)
            #expect(h.old > 600.5, "前提：旧写法在 600 里放不下（\(h.old)）")
            #expect(h.new <= 600.5, "宽 \(width)：放不下时弹层应该收到提议高度以内，实际 \(h.new)")
        }
    }

    @Test func overflowingSheetIsClampedToTheProposalEvenWhenKeyboardIsUp() {
        // 键盘起来（300）：题 153-A 起也收 —— 外层收到宿主给的高（提议高度 600），底边距仍撑到键盘顶；
        // 旧写法键盘起来时不收、整张往上顶出屏（旧高 > 提议高度），那是 153-A 之前的规矩。
        for width: CGFloat in [375, 402] {
            let spec = OverflowSheetSpec(lines: 30, firstTop: 6, lastBottom: 20, buttons: true, foot: .text, sub: true,
                                         width: width, keyboard: 300, proposedHeight: 600)
            let h = heights(spec)
            #expect(h.old > 600.5, "前提：旧写法在 600 里放不下（\(h.old)）")
            #expect(h.new <= 600.5, "宽 \(width)：键盘起来时也该收到提议高度以内，实际 \(h.new)")
            #expect(abs(h.new - 600) <= 0.5, "宽 \(width)：放不下时就等于提议高度，实际 \(h.new)")
        }
    }

    // MARK: ③ 常量

    @Test func overflowStartDefaultsToTop() {
        // nil = 放不下时一进来停在顶上。所有者题 151 定了「滚到底」就一起改这条与常量本身。
        #expect(STOverflowStart.anchor == nil)
    }
}

// MARK: - 测试用的零件

/// 一次量高的参数。
private struct OverflowSheetSpec {
    enum Foot: CaseIterable { case none, text, parts }
    var lines: Int
    var firstTop: CGFloat
    var lastBottom: CGFloat
    var buttons: Bool
    var foot: Foot
    var sub: Bool
    var width: CGFloat
    var keyboard: CGFloat
    var proposedHeight: CGFloat

    var footText: String? { foot == .text ? "foot" : nil }
    var footParts: [STSheetFootPart] { foot == .parts ? [STSheetFootPart(id: "a", text: "甲"), STSheetFootPart(id: "b", text: "乙")] : [] }
}

/// 中段内容：首块带 `firstTop` 的上外边距、中间若干行、末块带 `lastBottom` 的下外边距（含负值）。
@ViewBuilder
private func overflowTestContent(lines: Int, firstTop: CGFloat, lastBottom: CGFloat) -> some View {
    Color.clear.frame(height: 20).stDefaultMargin(top: firstTop, bottom: 14)
    ForEach(0..<lines, id: \.self) { i in
        Text(verbatim: "第 \(i) 行")
            .frame(maxWidth: .infinity, alignment: .leading)
            .stDefaultMargin(top: 4, bottom: 4)
    }
    Color.clear.frame(height: 30).stDefaultMargin(top: 8, bottom: lastBottom)
}

@MainActor
private func fittedHeight(_ view: some View, width: CGFloat, height: CGFloat) -> CGFloat {
    UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: height)).height
}

@MainActor
private func heights(_ s: OverflowSheetSpec) -> (new: CGFloat, old: CGFloat) {
    if s.buttons {
        return heights(s) { Text(verbatim: "确认") }
    } else {
        return heights(s) { EmptyView() }
    }
}

@MainActor
private func heights<B: View>(_ s: OverflowSheetSpec, @ViewBuilder buttons: () -> B) -> (new: CGFloat, old: CGFloat) {
    let new = STBottomSheet(title: "标题", sub: s.sub ? "副标题" : nil, foot: s.footText, footParts: s.footParts,
                            body: { overflowTestContent(lines: s.lines, firstTop: s.firstTop, lastBottom: s.lastBottom) },
                            buttons: buttons)
        .environment(\.stKeyboardOverlap, s.keyboard)
    let old = OldSheetReference(title: "标题", sub: s.sub ? "副标题" : nil, foot: s.footText, footParts: s.footParts,
                                body: { overflowTestContent(lines: s.lines, firstTop: s.firstTop, lastBottom: s.lastBottom) },
                                buttons: buttons)
        .environment(\.stKeyboardOverlap, s.keyboard)
    return (fittedHeight(new, width: s.width, height: s.proposedHeight),
            fittedHeight(old, width: s.width, height: s.proposedHeight))
}

/// 改之前 `STBottomSheet.body` 的抄本（`STFlow` 包同样的五样、孩子直接排在 `STFlow` 里、不套 ScrollView、不收）。
/// 参照物：新的 `STBottomSheet` 放得下时必须和它逐点同高。
private struct OldSheetReference<Content: View, Buttons: View>: View {
    var title: String
    var sub: String?
    var foot: String?
    var footParts: [STSheetFootPart] = []
    var content: Content
    var buttons: Buttons

    @Environment(\.colorScheme) private var scheme
    @Environment(\.stKeyboardOverlap) private var keyboard

    init(title: String, sub: String? = nil, foot: String? = nil, footParts: [STSheetFootPart] = [],
         @ViewBuilder body: () -> Content, @ViewBuilder buttons: () -> Buttons) {
        self.title = title; self.sub = sub; self.foot = foot; self.footParts = footParts
        self.content = body(); self.buttons = buttons()
    }

    var body: some View {
        let light = scheme == .light
        STFlow {
            Rectangle()
                .fill(light ? ST.Color.black : ST.Color.lime)
                .frame(width: 44, height: 4)
                .frame(maxWidth: .infinity)
                .stDefaultMargin(bottom: 12)
            VStack(alignment: .leading, spacing: 0) {
                STRich.plain(title)
                    .stType(.sans(.black, 18, lh: 1.3))
                    .foregroundStyle(ST.Color.ink)
                if let sub {
                    STRich.plain(sub)
                        .stType(.mono(10, lh: 1.5, em: 0.06))
                        .foregroundStyle(ST.Color.ink2)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            content
            if Buttons.self != EmptyView.self {
                STButtonRow { buttons }
            }
            if let foot {
                STNote(foot, center: true)
            } else if !footParts.isEmpty {
                STSheetFoot(parts: footParts)
            }
        }
        .environment(\.stInSheet, true)
        .padding(.top, 3 + 10)
        .padding(.horizontal, 16)
        .padding(.bottom, max(34, keyboard))
        .frame(maxWidth: .infinity)
        .background(light ? ST.Color.white : ST.Color.panel)
        .overlay(alignment: .top) {
            Rectangle().fill(light ? ST.Color.black : ST.Color.lime).frame(height: 3)
        }
        .padding(.top, 0)
    }
}
