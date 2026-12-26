//
//  Small153Tests.swift
//  下一版 · 题 153-A（所有者已点头）：iPhone SE 上带输入框的底部弹层，键盘起来时弹层也收到宿主给的高为止，正在打字的那一格露进看得见的地方。
//
//  钉住三个纯函数（都在 `STSheetOverflow`）：
//  ① `shiftsContent`：键盘起来 + 中段不进 ScrollView + 放得下 / 放不下 ⇒ 裁 + 挪；键盘没起来 / 已经是 ScrollView / 还没量到 ⇒ 不；
//  ② `revealOffset`：把「正在打字的那一格」露进 [offset, offset + viewport]（下沿优先于现在的位置、上沿优先于下沿、夹在 0 … 内容高 − 视口）；
//  ③ `lift`：不进 ScrollView 那一支往上挪多少（放得下 / 没有正在打字的格子 ⇒ 0；不超过 内容高 − 给的高）。
//  不测：SwiftUI 的排版、UIKit 的 begin / endEditing 通知、ScrollPosition 的滚动（要模拟器的矮屏实拍看）。
//  `#expect` 右边只放落成 CGFloat 的局部量（整数算式会按 Int 算）。
//  跑法：bash scripts/v7/test.sh financeTests/V7/Design（一次只传一个套件，见 CLAUDE.md）
//

import Testing
import SwiftUI
@testable import finance

@MainActor
@Suite("题 153-A · 键盘起来时弹层收到宿主高 + 正在打字的那一格露出来")
struct Small153Tests {

    // MARK: ① shiftsContent

    @Test func shiftsOnlyWhenKeyboardUpNotScrollingAndOverflowing() {
        // 键盘起来、不进 ScrollView、内容 700 > 给的 500
        #expect(STSheetOverflow.shiftsContent(contentHeight: 700, givenHeight: 500, keyboard: 300, scrolls: false))
        // 放得下（含 0.5 浮点尾巴）不动
        #expect(!STSheetOverflow.shiftsContent(contentHeight: 500, givenHeight: 500, keyboard: 300, scrolls: false))
        #expect(!STSheetOverflow.shiftsContent(contentHeight: 500.5, givenHeight: 500, keyboard: 300, scrolls: false))
        #expect(STSheetOverflow.shiftsContent(contentHeight: 500.75, givenHeight: 500, keyboard: 300, scrolls: false))
    }

    @Test func doesNotShiftWithoutKeyboardOrInsideScrollView() {
        // 键盘没起来：不裁不挪（放不下的那条路是换成 ScrollView，不是这一条）
        #expect(!STSheetOverflow.shiftsContent(contentHeight: 700, givenHeight: 500, keyboard: 0, scrolls: false))
        // 已经是 ScrollView：它自己截、自己滚
        #expect(!STSheetOverflow.shiftsContent(contentHeight: 700, givenHeight: 500, keyboard: 300, scrolls: true))
        // 还没量到
        #expect(!STSheetOverflow.shiftsContent(contentHeight: nil, givenHeight: 500, keyboard: 300, scrolls: false))
        #expect(!STSheetOverflow.shiftsContent(contentHeight: 700, givenHeight: nil, keyboard: 300, scrolls: false))
    }

    // MARK: ② revealOffset

    @Test func revealOffsetLeavesAVisibleFieldAlone() {
        // 视口 300、从 0 开始，格子 [100, 150] 已经在里面
        let r: CGFloat = STSheetOverflow.revealOffset(current: 0, viewport: 300, contentHeight: 600, focusTop: 100, focusBottom: 150)
        let expected: CGFloat = 0
        #expect(r == expected)
        // 已经滚到 200，格子 [300, 350] 在 [200, 500] 里
        let r2: CGFloat = STSheetOverflow.revealOffset(current: 200, viewport: 300, contentHeight: 600, focusTop: 300, focusBottom: 350)
        let expected2: CGFloat = 200
        #expect(r2 == expected2)
    }

    @Test func revealOffsetScrollsDownToShowTheBottomWithMargin() {
        // 视口 300，格子 [400, 450]：下沿 450 + 余量 10 − 视口 300 = 160
        let r: CGFloat = STSheetOverflow.revealOffset(current: 0, viewport: 300, contentHeight: 700, focusTop: 400, focusBottom: 450)
        let expected: CGFloat = 160
        #expect(r == expected)
    }

    @Test func revealOffsetScrollsUpToShowTheTopWithMargin() {
        // 已经滚到 400，格子 [100, 150] 在上面看不见：上沿 100 − 余量 10 = 90
        let r: CGFloat = STSheetOverflow.revealOffset(current: 400, viewport: 300, contentHeight: 700, focusTop: 100, focusBottom: 150)
        let expected: CGFloat = 90
        #expect(r == expected)
    }

    @Test func revealOffsetClampsToTheContent() {
        // 格子贴着内容底：算出来 > 内容高 − 视口，夹到最大滚动量
        let r: CGFloat = STSheetOverflow.revealOffset(current: 0, viewport: 300, contentHeight: 500, focusTop: 450, focusBottom: 500)
        let expected: CGFloat = 200
        #expect(r == expected)
        // 格子贴着内容顶：上沿 − 余量 < 0，夹到 0
        let r2: CGFloat = STSheetOverflow.revealOffset(current: 100, viewport: 300, contentHeight: 500, focusTop: 5, focusBottom: 50)
        let expected2: CGFloat = 0
        #expect(r2 == expected2)
    }

    @Test func revealOffsetPrefersTheTopWhenTheFieldIsTallerThanTheViewport() {
        // 视口 40，格子 [100, 200]：下沿要求 170，上沿要求不超过 90 → 上沿优先
        let r: CGFloat = STSheetOverflow.revealOffset(current: 0, viewport: 40, contentHeight: 600, focusTop: 100, focusBottom: 200)
        let expected: CGFloat = 90
        #expect(r == expected)
    }

    // MARK: ③ lift

    @Test func liftIsZeroWhenItFitsOrNothingIsFocused() {
        // 放得下
        let a: CGFloat = STSheetOverflow.lift(contentHeight: 300, viewport: 300, focusTop: 250, focusBottom: 290)
        let zero: CGFloat = 0
        #expect(a == zero)
        // 放不下但没有正在打字的格子：停在顶上
        let b: CGFloat = STSheetOverflow.lift(contentHeight: 500, viewport: 300, focusTop: nil, focusBottom: nil)
        #expect(b == zero)
        // 视口不是有限数（没给高度）
        let c: CGFloat = STSheetOverflow.lift(contentHeight: 500, viewport: .infinity, focusTop: 450, focusBottom: 490)
        #expect(c == zero)
    }

    @Test func liftRevealsTheFocusedFieldAndNeverExceedsTheOverflow() {
        // 68「名字」那一格 [380, 430]：视口 300、内容 520 → 要 430 + 10 − 300 = 140（≤ 超出 220）
        let a: CGFloat = STSheetOverflow.lift(contentHeight: 520, viewport: 300, focusTop: 380, focusBottom: 430)
        let expectedA: CGFloat = 140
        #expect(a == expectedA)
        // 格子在最底：夹在超出量 220
        let b: CGFloat = STSheetOverflow.lift(contentHeight: 520, viewport: 300, focusTop: 480, focusBottom: 520)
        let expectedB: CGFloat = 220
        #expect(b == expectedB)
        // 格子本来就在视口里（顶部的 NAME 格）：不挪
        let c: CGFloat = STSheetOverflow.lift(contentHeight: 520, viewport: 300, focusTop: 40, focusBottom: 90)
        let zero: CGFloat = 0
        #expect(c == zero)
    }

    @Test func existingOverflowFunctionsAreUntouched() {
        // 题 153-A 没改 cut / scrolls：键盘 > 0 时 scrolls 仍保持 current，cut 的 clamps 参数仍在
        #expect(STSheetOverflow.scrolls(contentHeight: 700, givenHeight: 500, keyboard: 300, current: false) == false)
        #expect(STSheetOverflow.scrolls(contentHeight: 700, givenHeight: 500, keyboard: 300, current: true) == true)
        #expect(STSheetOverflow.cut(ideal: 700, proposed: 600, clamps: true, hasScroller: true) == 100)
    }
}
