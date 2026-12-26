//
//  ButtonWrapTests.swift
//  题 619 A · T1：钮里的字折两行。
//
//  钉住：
//  ① 折点（纯函数 `STButtonWrap`）：「 · 」后 →「，」后 → 空格取最窄；第二行不以「·」开头；「取消」/ Cancel 不折；
//  ② 哪一颗在哪一步折（④ 只左钮、⑤ 两颗、⑥ 左钮改在空格处、⑦ 右钮缩字）；
//  ③ 画法（`STButton(wrap:)`）：没给 `wrap` 的钮不认这个环境值；折两行的钮高还是 44、宽 = 长的那行 + 26（带图标再加 26）。
//  跑法：bash scripts/v7/test.sh financeTests/ButtonWrapTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("钮里的字折两行（题 619 A · T1）", .v7Serial)
struct ButtonWrapTests {

    private let type = STType.sans(.black, 12, lh: 1.15, em: 0.04)
    private func w(_ s: String) -> CGFloat { STMeasure.width(s, type) }

    // MARK: 折点

    @Test func foldsAfterTheMiddleDot() {
        #expect(STButtonWrap.splitAtMarks("None this month · skip", width: w) == ["None this month ·", "skip"])
        #expect(STButtonWrap.splitAtMarks("£12,345.00 · print", width: w) == ["£12,345.00 ·", "print"])
        #expect(STButtonWrap.splitAtMarks("就 £12,345.00 · 打小票", width: w) == ["就 £12,345.00 ·", "打小票"])
        #expect(STButtonWrap.splitAtMarks("这月没有 · 跳过", width: w) == ["这月没有 ·", "跳过"])
    }

    @Test func foldsAfterTheChineseCommaWhenThereIsNoDot() {
        #expect(STButtonWrap.splitAtMarks("先不订，进街区", width: w) == ["先不订，", "进街区"])
        #expect(STButtonWrap.split("先不订，进街区", width: w) == ["先不订，", "进街区"])
    }

    @Test func narrowestSpaceSplitNeverStartsALineWithTheDot() {
        #expect(STButtonWrap.splitAtSpaces("None this month · skip", width: w) == ["None this", "month · skip"])
        #expect(STButtonWrap.splitAtSpaces("这月没有 · 跳过", width: w) == ["这月没有 ·", "跳过"])
    }

    @Test func oneWordOrNoBreakStaysOnOneLine() {
        for s in ["Cancel", "取消", "撤掉电力", "通电"] {
            #expect(STButtonWrap.split(s, width: w) == nil, "\(s)")
        }
        // 「 · 」「，」都没有的才看空格
        #expect(STButtonWrap.splitAtMarks("Turn power off", width: w) == nil)
        #expect(STButtonWrap.split("Turn power off", width: w) == ["Turn", "power off"])
    }

    // MARK: 哪一颗在哪一步折

    @Test func theSideButtonFoldsFirstThenAtAnySpace() {
        let s = "None this month · skip"
        #expect(STButtonWrap.lines(s, role: .side, step: .off, width: w) == nil)
        #expect(STButtonWrap.lines(s, role: .side, step: .side, width: w) == ["None this month ·", "skip"])
        #expect(STButtonWrap.lines(s, role: .side, step: .both, width: w) == ["None this month ·", "skip"])
        #expect(STButtonWrap.lines(s, role: .side, step: .narrow, width: w) == ["None this", "month · skip"])
        #expect(STButtonWrap.lines(s, role: .side, step: .shrink, width: w) == ["None this", "month · skip"])
    }

    @Test func theMainButtonFoldsOnlyAtTheDot() {
        let s = "£62.00 · print"
        #expect(STButtonWrap.lines(s, role: .main, step: .side, width: w) == nil)
        for step in [STButtonWrap.Step.both, .narrow, .shrink] {
            #expect(STButtonWrap.lines(s, role: .main, step: step, width: w) == ["£62.00 ·", "print"], "\(step)")
        }
        #expect(STButtonWrap.lines("Turn power off", role: .main, step: .shrink, width: w) == nil)
    }

    // MARK: 画法

    private func size<V: View>(_ view: V, en: Bool) -> CGSize {
        UIHostingController(rootView: view.environment(\.stEnglish, en)).sizeThatFits(in: CGSize(width: 10_000, height: 200))
    }

    @Test func aButtonWithoutARoleIgnoresTheStep() {
        let plain = size(STButton("None this month · skip", small: true), en: true)
        let asked = size(STButton("None this month · skip", small: true).environment(\.stButtonWrap, .shrink), en: true)
        #expect(plain == asked)
    }

    @Test func aFoldedButtonKeepsItsHeightAndIsTheLongerLinePlusPadding() {
        let zh = STType.sans(.black, 13, lh: 1.15, em: 0.04)
        let side = size(STButton("这月没有 · 跳过", small: true, wrap: .side)
            .environment(\.stButtonFit, 2).environment(\.stButtonWrap, .side), en: false)
        #expect(abs(side.height - 44) < 0.5)
        #expect(abs(side.width - (STMeasure.width("这月没有 ·", zh) + 26)) < 1)
        let main = size(STButton("£12,345.00 · print", icon: "check", small: true, wrap: .main)
            .environment(\.stButtonFit, 2).environment(\.stButtonWrap, .both), en: true)
        #expect(abs(main.height - 44) < 0.5)
        #expect(abs(main.width - (w("£12,345.00 ·") + 26 + 18 + 8)) < 1)
    }

    // MARK: 永远一排的钮行（`holdsRow`，第 20 处）

    @Test func onlyThePhoneKindHolds() {
        #expect(STButtonRow<EmptyView>.holds(true, pane: .phone))
        #expect(!STButtonRow<EmptyView>.holds(false, pane: .phone))
        var fold = STPaneMetrics.phone
        fold.kind = .keeper
        #expect(!STButtonRow<EmptyView>.holds(true, pane: fold))
    }

    @Test func theSqueezeGivesTheRightButtonWhatIsLeft() {
        #expect(STButtonFit.squeezed(natural: [60, 300], width: 288) == [96, 182])
        #expect(STButtonFit.squeezed(natural: [110, 300], width: 288) == [110, 168])
    }

    private func height(width: CGFloat, holds: Bool, value: String, en: Bool) -> CGFloat {
        let row = STButtonRow(holdsRow: holds) {
            STButton(en ? "None this month · skip" : "这月没有 · 跳过", style: .paper, small: true, expand: true, wrap: .side)
            STButton(en ? "\(value) · print" : "就 \(value) · 打小票", icon: "check", style: .lime, small: true, expand: true, wrap: .main)
        }
        .frame(width: width)
        .environment(\.stEnglish, en)
        return UIHostingController(rootView: row).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    /// 弹层里钮行的宽 = 屏宽 − 32：320 → 288、375 → 343、402 → 370。多长的数都是一排（高 = 一颗钮）。
    @Test(arguments: [288.0, 343.0, 370.0])
    func theHeldRowIsAlwaysOneRow(_ width: Double) {
        for value in ["£0.00", "£62.00", "£123.00", "£12,345.00", "£123,456,789.00", "VND 123,456,789"] {
            for en in [true, false] {
                let h = height(width: CGFloat(width), holds: true, value: value, en: en)
                #expect(abs(h - 44) < 0.5, "\(value) en=\(en) 宽 \(width)：高 \(h)")
            }
        }
    }

    /// 同样的字不开 `holdsRow` 照旧上下两排（别的弹层不变）。
    @Test func withoutHoldsTheRowStillStacks() {
        #expect(abs(height(width: 343, holds: false, value: "£12,345.00", en: true) - (44 + 10 + 44)) < 0.5)
    }

    /// 不开 `holdsRow`（默认）的钮行 = 原来那一支（`STButtonFitRow`），量出来一样大；平时的屏（`\.stTight` 为 false）不受这一轮影响。
    @Test(arguments: [288.0, 343.0, 370.0])
    func theDefaultRowMeasuresLikeTheOriginalOne(_ width: Double) {
        func measure<V: View>(_ v: V, en: Bool) -> CGSize {
            UIHostingController(rootView: v.frame(width: CGFloat(width)).environment(\.stEnglish, en).environment(\.stTight, false))
                .sizeThatFits(in: CGSize(width: CGFloat(width), height: 10_000))
        }
        for value in ["£0.00", "£62.00", "£12,345.00", "VND 123,456,789"] {
            for en in [true, false] {
                let buttons = TupleView((
                    STButton(en ? "None this month · skip" : "这月没有 · 跳过", style: .paper, small: true, expand: true, wrap: .side),
                    STButton(en ? "\(value) · print" : "就 \(value) · 打小票", icon: "check", style: .lime, small: true, expand: true, wrap: .main)))
                let now = measure(STButtonRow { buttons }, en: en)
                let original = measure(STButtonFitRow(content: AnyView(buttons)), en: en)
                #expect(now == original, "\(value) en=\(en) 宽 \(width)：\(now) / \(original)")
            }
        }
    }
}
