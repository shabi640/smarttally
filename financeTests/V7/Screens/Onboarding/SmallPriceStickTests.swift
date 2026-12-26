//
//  SmallPriceStickTests.swift
//  下一版 · 小屏 144 ①（设计 DA §1 144 规格 1 + D1 Q4，所有者已点头）：引导第 1 步（53）底下那一行价钱「贴住」大钮 —— `OnboardingPriceStick.isStuck`。
//
//  钉住：
//  ① 滚动里那份价钱行的底沉到「大钮顶 − 16」以下才贴住；刚好在那条线上 / 超出不到 0.5 = 不贴（滚到底时原位正好是这条线，不会来回跳）；
//  ② 402（整页放得下、不滚）：中文价钱行底 715.7、大钮顶 790（离钮 74.3）；英文价钱行底 771.3（离钮 18.7，只比 16 多 2.7）—— 都不贴，位置一点不动；
//  ③ SE（375×667）：大钮顶 583，价钱行原位在屏外（几百点）= 贴；滚到底原位 = 567 = 583 − 16 = 不贴；
//  ④ 大钮还没量到（0）不贴。
//  数是 W4 探针在 402（iPhone 17 Pro）和 SE 上量的（XCUITest 的框，2026-12-07）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallPriceStickTests
//

import Testing
import SwiftUI
@testable import finance

@Suite("小屏 · 引导第 1 步价钱行贴住大钮（OnboardingPriceStick）")
struct SmallPriceStickTests {

    @Test func constantsMatchTheAnswer() {
        let above: CGFloat = 16
        #expect(OnboardingPriceStick.aboveButton == above)
        let tol: CGFloat = 0.5
        #expect(OnboardingPriceStick.tolerance == tol)
    }

    @Test func atTheLineIsNotStuck() {
        // SE：大钮顶 583，线 = 567
        #expect(OnboardingPriceStick.isStuck(flowBottom: 567, dockTop: 583) == false)
        #expect(OnboardingPriceStick.isStuck(flowBottom: 567.5, dockTop: 583) == false)
        #expect(OnboardingPriceStick.isStuck(flowBottom: 567.6, dockTop: 583) == true)
    }

    @Test func above402StaysPut() {
        // 402：大钮顶 790，线 = 774
        #expect(OnboardingPriceStick.isStuck(flowBottom: 715.7, dockTop: 790) == false)     // 中文：离钮 74.3
        #expect(OnboardingPriceStick.isStuck(flowBottom: 771.3, dockTop: 790) == false)     // 英文：离钮 18.7（> 16）
        #expect(OnboardingPriceStick.isStuck(flowBottom: 774, dockTop: 790) == false)
        #expect(OnboardingPriceStick.isStuck(flowBottom: 775, dockTop: 790) == true)        // 沉到 15 以内 ⇒ 贴
    }

    @Test func farBelowTheScreenSticks() {
        // SE 一进来：价钱行的原位在屏外
        #expect(OnboardingPriceStick.isStuck(flowBottom: 1_230, dockTop: 583) == true)
        #expect(OnboardingPriceStick.isStuck(flowBottom: 640, dockTop: 583) == true)
    }

    @Test func unmeasuredDockNeverSticks() {
        #expect(OnboardingPriceStick.isStuck(flowBottom: 1_230, dockTop: 0) == false)
        #expect(OnboardingPriceStick.isStuck(flowBottom: 0, dockTop: 0) == false)
    }

    @Test func rowRisingPastTheLineLetsGo() {
        // 往上滑：原位从屏外一路升上来，过了线就放手（那一刻钉住的那份和滚动里那份在同一个位置）
        var stuck: [Bool] = []
        for bottom in stride(from: CGFloat(700), through: 540, by: -20) {
            stuck.append(OnboardingPriceStick.isStuck(flowBottom: bottom, dockTop: 583))
        }
        #expect(stuck == [true, true, true, true, true, true, true, false, false])        // 700 … 580 贴（> 567.5），560 起放手
    }
}

// MARK: - 小屏第二轮 W8 件 2：英文价钱行右边那段小字在 SE 上只在「 · 」处折（设计 D2 第 3 条）

/// SE（375）内容宽 343 − 价钱「£2.99」（`.display(22, lh: 1, em: 0.02)`）− 间距 10 = 小字可用宽；英文一行 360.5 − 价钱 − 10 ≈ 300，放不下 ⇒ 折成两行：
/// 「a month · Keeper online only ·」/「logging is free」。折完报最宽那一行的宽（`hug`），外面 HStack 才能把「£2.99 + 小字」整行居中。
/// 数是 SE 实拍（W8，2026-12-07）：价钱行按钮框 343 × 49（改前 360.5 × 34），整行约 255 宽、居中。
@MainActor
@Suite("小屏 · 53 英文价钱行折行（OnboardingPriceText）", .v7Serial)
struct SmallPriceFoldTests {
    private let text = "a month · Keeper online only · logging is free"
    private let style = STType.mono(10, lh: 1.5, em: 0.04)

    /// 小字可用宽（SE）。
    private var available: CGFloat {
        343 - STMeasure.width("£2.99", .display(22, lh: 1, em: 0.02)) - 10
    }

    private func size(hug: Bool, width: CGFloat?) -> CGSize {
        let view = STFoldText(text, style: style, naturalWrap: false, hug: hug, original: Text(verbatim: text).stType(style))
            .foregroundStyle(ST.Color.ink2)
            .environment(\.stNarrow, true)
        return UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width ?? 10_000, height: 10_000))
    }

    @Test func oneLineIsWiderThanTheAvailableWidthOnSE() {
        let one = size(hug: true, width: nil)
        #expect(one.width > available, "前提：一行比 SE 的可用宽还宽（\(one.width) 对 \(available)）")
        #expect(abs(one.height - 15) < 0.01)
    }

    @Test func foldsOnlyAtTheDotAndKeepsTheDotOnTheFirstLine() {
        let rows = SmallFoldRows.rows(text, style, in: available)
        #expect(rows == ["a month · Keeper online only ·", "logging is free"])
    }

    @Test func foldedIsTwoLinesAndHugsTheWidestLine() {
        let w = available
        let hugged = size(hug: true, width: w)
        #expect(abs(hugged.height - 30) < 0.01, "两行 × 15")
        // 第一行（整串）自己排出来的宽：折行件是每块各量各的再加空格，和整串一起排差 1 点左右的字距，所以给 1.5 的余量
        let firstLine = "a month · Keeper online only ·"
        let widest = UIHostingController(rootView: Text(verbatim: firstLine).stType(style).fixedSize())
            .sizeThatFits(in: CGSize(width: 10_000, height: 10_000)).width
        #expect(abs(hugged.width - widest) < 1.5, "报最宽那一行（第一行）的宽")
        #expect(hugged.width < w, "比可用宽窄 ⇒ 外面能居中")
        // 不 hug = 报提议宽（别处折行件的老样子，没变）
        #expect(abs(size(hug: false, width: w).width - w) < 0.5)   // 宿主按像素取整，差零点几
    }

    @Test func hugIsStableWhenTheParentOffersTheReportedWidthAgain() {
        // 再按报出来的宽排一遍还是同样的两行（`foldSize` 的注释里写的前提）
        let first = size(hug: true, width: available)
        let again = size(hug: true, width: first.width)
        #expect(abs(again.height - first.height) < 0.01)
        #expect(abs(again.width - first.width) < 0.01)
    }

    @Test func labelIsTheOriginalSentence() {
        let t = STFoldText(text, style: style, naturalWrap: false, hug: true, original: Text(verbatim: text).stType(style))
        #expect(t.label == text)
    }
}
