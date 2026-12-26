//
//  SmallHeadSplitTests.swift
//  下一版 · 小屏 1.7（设计 DA §3 R1 + §5 81 / 88 / 55，所有者已点头）：小票页眉一行两头（左 = 「这是什么」，右 = 补充），左段永远完整、不折、不截，
//  右段放不下 ⇒ 另起一行、靠右。三处共用一个 `STHeadSplit`：小票页眉 `STReceiptHeadRow`（55）、掌柜答案小票页眉 `KeeperSlipHead`（81）、
//  确认小票 / 同意卡页眉 `KeeperPaperHead`（88）。
//
//  钉住：
//  ① 判法：左 + 16 + 右 > 行宽 ⇒ 右段下去；16 = 原来 `HStack(spacing: 8) { 左; Spacer(minLength: 0); 右 }` 里 Spacer 两边各算一次 8（SwiftUI 实际量的，不是猜的）；
//  ② 真排版（UIHostingController 里按 SwiftUI 量的高；行高 = 11 × 1.6 = 17.6）：窄屏上放得下 = 一行高、放不下 = 两行高、宽不超过给的宽；
//     页眉的行宽 = 卡宽 − 内边距：81 答案小票 SE 273 / iPhone 16 291 / 402 300（页内容宽 297 / 315 / 324 − 左右各 12）、
//     88 同意卡 SE 269 / iPhone 16 287 / 402 296（− 左右各 14）；
//  ③ 402 及更宽（`stNarrow` = false）走的就是原来的 HStack：放不下时仍是一行（左段被截，不换行）—— 视图结构不变。
//  跑法：bash scripts/v7/test.sh financeTests/SmallHeadSplitTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 页眉左段完整、右段另起一行（STHeadSplit）", .v7Serial)
struct SmallHeadSplitTests {

    // MARK: 判法

    @Test func minGapIsTheOldHStacksSixteen() {
        #expect(STHeadSplitLayout.minGap == 16)
        // 原来的 HStack(spacing: 8) { 左; Spacer(minLength: 0); 右 }：理想宽 = 左 + 8 + 0 + 8 + 右（Spacer 两边各算一次）
        let old = HStack(spacing: 8) {
            Color.red.frame(width: 10, height: 10)
            Spacer(minLength: 0)
            Color.blue.frame(width: 10, height: 10)
        }
        .fixedSize()
        let idealWidth = UIHostingController(rootView: old).sizeThatFits(in: CGSize(width: 1_000, height: 1_000)).width
        let reserved = idealWidth - 20
        #expect(reserved == STHeadSplitLayout.minGap)
    }

    @Test func stacksWhenLeftPlusGapPlusRightExceedsTheWidth() {
        #expect(STHeadSplitLayout.stacks(left: 100, right: 80, width: 196) == false)
        #expect(STHeadSplitLayout.stacks(left: 100, right: 80, width: 195.9) == true)
        #expect(STHeadSplitLayout.stacks(left: 100, right: 80, width: 400) == false)
    }

    // MARK: 真排版

    private func style(_ en: Bool) -> STType { .mono(11, bold: true, lh: 1.6, em: en ? 0.06 : 0.12, upper: true) }

    private func host<V: View>(_ view: V, width: CGFloat) -> CGSize {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000))
    }

    /// 页眉那一行（和 `KeeperSlipHead` 同一种写法：左 lineLimit(1)、右 lineLimit(1) + fixedSize）。
    private func headSize(_ left: String, _ right: String, en: Bool, width: CGFloat, narrow: Bool) -> CGSize {
        let view = STHeadSplit {
            Text(verbatim: left).lineLimit(1)
        } right: {
            Text(verbatim: right).lineLimit(1).fixedSize()
        }
        .stType(style(en))
        .environment(\.stNarrow, narrow)
        return host(view, width: width)
    }

    private func idealWidth(_ text: String, en: Bool) -> CGFloat {
        host(Text(verbatim: text).stType(style(en)).lineLimit(1).fixedSize(), width: 10_000).width
    }

    /// 一行页眉的高：11 号字、行高 1.6 = 17.6，真机按像素取整（3x 屏 = 17.667）—— 量出来，不写死。
    private var lineH: CGFloat { headSize("A", "B", en: true, width: 1_000, narrow: true).height }

    @Test func fitsOnOneLineKeepsTheHStackSize() {
        let l = "STATEMENT · Oct", r = "31 days · 86 receipts"
        let need = idealWidth(l, en: true) + 16 + idealWidth(r, en: true)
        let fit = headSize(l, r, en: true, width: need + 0.5, narrow: true)
        #expect(abs(fit.height - lineH) < 0.2)
        #expect(abs(fit.width - (need + 0.5)) < 0.4)           // 真机按像素取整（3x = 1/3 点）
        // 一行放不下的最小宽以下，右段另起一行：两行高
        let tight = headSize(l, r, en: true, width: need - 0.5, narrow: true)
        #expect(abs(tight.height - 2 * lineH) < 0.2)
        #expect(tight.width <= need - 0.5 + 0.7)                // 不超过给的宽（真机按像素取整，最多多不到一个点）
    }

    @Test func statementHeaderOnSE() {
        // 81 英（SE）：「STATEMENT · OCT」完整，「31 DAYS · 86 RECEIPTS」另起一行靠右。答案小票页眉行宽 = 297 − 24
        let l = "STATEMENT · Oct", r = "31 days · 86 receipts"
        #expect(abs(headSize(l, r, en: true, width: 273, narrow: true).height - 2 * lineH) < 0.2)
        // iPhone 16（291）、402（300）一行放得下
        #expect(abs(headSize(l, r, en: true, width: 291, narrow: true).height - lineH) < 0.2)
        #expect(abs(headSize(l, r, en: true, width: 300, narrow: false).height - lineH) < 0.2)
    }

    @Test func consentHeaderOnSmallScreens() {
        // 88 同意卡页眉行宽 = 卡宽 − 28：SE 269、iPhone 16 287、402 296
        let zhL = KeeperChatCopy.confirmHead("zh"), zhR = AssistantConsentCopy.tag("zh")
        let enL = KeeperChatCopy.confirmHead("en"), enR = AssistantConsentCopy.tag("en")
        // 中文：SE、iPhone 16 都放不下（DA：「88 中英（SE；16 中）」）；402 放得下
        #expect(abs(headSize(zhL, zhR, en: false, width: 269, narrow: true).height - 2 * lineH) < 0.2)
        #expect(abs(headSize(zhL, zhR, en: false, width: 287, narrow: true).height - 2 * lineH) < 0.2)
        #expect(abs(headSize(zhL, zhR, en: false, width: 296, narrow: true).height - lineH) < 0.2)
        // 英文：SE 放不下；iPhone 16、402 放得下
        #expect(abs(headSize(enL, enR, en: true, width: 269, narrow: true).height - 2 * lineH) < 0.2)
        #expect(abs(headSize(enL, enR, en: true, width: 287, narrow: true).height - lineH) < 0.2)
        #expect(abs(headSize(enL, enR, en: true, width: 296, narrow: true).height - lineH) < 0.2)
    }

    @Test func dailyCloseHeaderOnSE() {
        // 55 中（SE）：「DAILY CLOSE · 11.01 SUN」完整（原来被截成「S…」），「NO.D-0001」另起一行。中文的字距 .12em
        let l = "DAILY CLOSE · 11.01 SUN", r = "No.D-0001"
        let need = idealWidth(l, en: false) + 16 + idealWidth(r, en: false)
        #expect(abs(headSize(l, r, en: false, width: need - 1, narrow: true).height - 2 * lineH) < 0.2)
        #expect(abs(headSize(l, r, en: false, width: need + 1, narrow: true).height - lineH) < 0.2)
    }

    /// 左右两段各自在窗口里的框（SwiftUI 实际摆出来的位置）。
    private final class Frames { var left: CGRect = .zero; var right: CGRect = .zero }

    private func placed(_ left: String, _ right: String, en: Bool, width: CGFloat, narrow: Bool) -> Frames {
        let frames = Frames()
        let view = STHeadSplit {
            Text(verbatim: left).lineLimit(1)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("head")) } action: { frames.left = $0 }
        } right: {
            Text(verbatim: right).lineLimit(1).fixedSize()
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("head")) } action: { frames.right = $0 }
        }
        .stType(style(en))
        .environment(\.stNarrow, narrow)
        .coordinateSpace(name: "head")
        .frame(width: width)
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 200))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        host.view.layoutIfNeeded()
        return frames
    }

    @Test func leftSegmentIsNeverTruncated() {
        // 放不下：左段在第一行、宽 = 它自己的理想宽（没被压窄 / 截短）；右段在第二行、右缘 = 行的右缘
        let l = "STATEMENT · Oct", r = "31 days · 86 receipts"
        let f = placed(l, r, en: true, width: 273, narrow: true)
        #expect(abs(f.left.width - idealWidth(l, en: true)) < 0.01)
        #expect(f.left.minX == 0)
        #expect(abs(f.right.width - idealWidth(r, en: true)) < 0.01)
        #expect(abs(f.right.maxX - 273) < 0.01)
        #expect(abs(f.right.minY - f.left.minY - lineH) < 0.2)       // 右段在左段正下面一行
    }

    @Test func fitsOnOneLineLeftHugsLeftRightHugsRight() {
        // 放得下：左贴左、右贴右、同一行（和原来的 HStack 逐点相同：402 上的位置）
        let l = "STATEMENT · Oct", r = "31 days · 86 receipts"
        let narrow = placed(l, r, en: true, width: 300, narrow: true)
        let old = placed(l, r, en: true, width: 300, narrow: false)
        #expect(narrow.left == old.left)
        #expect(narrow.right == old.right)
        #expect(narrow.left.minX == 0)
        #expect(abs(narrow.right.maxX - 300) < 0.01)
        #expect(narrow.right.minY == narrow.left.minY)                  // 同一行
    }

    @Test func notNarrowKeepsTheOldHStack() {
        // 402 及更宽：窄的行宽上还是原来的 HStack —— 一行高（左段被截成「…」），不换行
        let l = "STATEMENT · Oct", r = "31 days · 86 receipts"
        let oldOne = headSize(l, r, en: true, width: 273, narrow: false)
        #expect(abs(oldOne.height - lineH) < 0.2)
        #expect(oldOne.width <= 273 + 0.01)
    }
}
