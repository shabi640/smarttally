//
//  SmallButtonRowTests.swift
//  下一版 · 小屏 1.5（设计 DA §5 37 英，B1，所有者已点头）：窄屏上两颗并排钮放不下时，一步一步试，放得下就停：
//  ① 两颗不再等宽（短的收到自己的字宽、不小于 96，长的拿剩下的）② 钮里字距 .04em + 左右内边距 10 ③ 字号用小钮的 ④ 上下两排、主钮在上。
//  402 及更宽一律是原来的排法（HStack、钮等宽）。
//
//  钉住：
//  ① 纯函数 `STButtonFit.widths / ideal / stackOrder`；
//  ② 钮自己（`STButton` 在 `\.stButtonFit` 1 / 2 档上变窄多少）；
//  ③ 实际排版（UIHostingController 里按 SwiftUI 量的高，弹层里一排钮的宽 SE 343 / iPhone 16 361 / 402 370）：
//     放得下 = 一排（高 = 一颗钮的高）、放不下 = 上下两排（两颗钮高 + 10）；402 永远一排；
//     主钮（荧光黄）的主次值能从 Layout 里读到（上下两排时它在上）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallButtonRowTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 钮那一排 B1", .v7Serial)
struct SmallButtonRowTests {

    // MARK: 纯函数

    /// 卯 · 141 第 1 条后一半：按钮行离上一块的距 —— 矮屏档（SE）的弹层里 8，其余（手机弹层、页面上、SE 页面上）12。
    @Test func buttonRowTopMarginIsEightOnlyInASheetOnTheShortScreen() {
        #expect(STButtonRow<EmptyView>.topMargin(compactHeight: true, inSheet: true) == 8)
        #expect(STButtonRow<EmptyView>.topMargin(compactHeight: true, inSheet: false) == 12)
        #expect(STButtonRow<EmptyView>.topMargin(compactHeight: false, inSheet: true) == 12)
        #expect(STButtonRow<EmptyView>.topMargin(compactHeight: false, inSheet: false) == 12)
    }

    @Test func equalWidthsWhenEveryButtonFitsItsShare() {
        #expect(STButtonFit.widths(natural: [100, 120], width: 343) == [166.5, 166.5])
        #expect(STButtonFit.widths(natural: [200], width: 343) == [343])
        #expect(STButtonFit.widths(natural: [100, 100, 100], width: 343) == [107.666666666666671, 107.666666666666671, 107.666666666666671]
                .map { CGFloat($0) })
    }

    @Test func unequalWhenOneButtonDoesNotFitItsShare() {
        // ①：短的收到自己的字宽，长的拿剩下的
        #expect(STButtonFit.widths(natural: [145, 210], width: 365) == [145, 210])
        #expect(STButtonFit.widths(natural: [210, 145], width: 365) == [210, 145])
        let w = STButtonFit.widths(natural: [130, 200], width: 343)
        #expect(w == [130, 203])
        #expect(w.reduce(0, +) + 10 == 343)
    }

    @Test func theShortOneIsNeverNarrowerThan96() {
        let w1: CGFloat = 60, w2: CGFloat = 220
        #expect(STButtonFit.widths(natural: [w1, w2], width: 343) == [96, 237])
        let want1: CGFloat = 96 + 10 + 220, want2: CGFloat = 145 + 10 + 210, want3: CGFloat = 50 + 60 + 70 + 20
        #expect(STButtonFit.ideal(natural: [60, 220]) == want1)
        #expect(STButtonFit.ideal(natural: [145, 210]) == want2)
        #expect(STButtonFit.ideal(natural: [210, 145]) == want2)
        #expect(STButtonFit.ideal(natural: [200]) == 200)
        #expect(STButtonFit.ideal(natural: [50, 60, 70]) == want3)
    }

    @Test func stackPutsThePrimaryButtonOnTop() {
        #expect(STButtonFit.stackOrder(priorities: [0, 2]) == [1, 0])        // 取消 | 好（荧光黄）
        #expect(STButtonFit.stackOrder(priorities: [2, 0]) == [0, 1])        // 收到了 | 催一下
        #expect(STButtonFit.stackOrder(priorities: [0, 0]) == [0, 1])        // 没有主钮：原来的先后
        #expect(STButtonFit.stackOrder(priorities: [1, 2, 0]) == [1, 0, 2])
    }

    // MARK: 钮自己

    private func width<V: View>(_ view: V) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 10_000, height: 200)).width
    }

    private func button(_ title: String, small: Bool, fit: Int, en: Bool) -> CGFloat {
        width(STButton(title, small: small).environment(\.stEnglish, en).environment(\.stButtonFit, fit))
    }

    @Test func tightStepNarrowsTheSmallButtonByItsPadding() {
        // ②：左右内边距 14 → 10（两边各 4），英文字距本来就是 .04em
        let a = button("Received £24", small: true, fit: 0, en: true)
        let b = button("Received £24", small: true, fit: 1, en: true)
        #expect(abs((a - b) - 8) < 0.01)
        // ③：小钮的字号本来就是 13 / 12：再降一档什么都不变
        #expect(abs(button("Received £24", small: true, fit: 2, en: true) - b) < 0.01)
    }

    @Test func tightStepsNarrowTheBigButton() {
        let a = button("Pay £32.00 → Coffee", small: false, fit: 0, en: true)
        let b = button("Pay £32.00 → Coffee", small: false, fit: 1, en: true)
        let c = button("Pay £32.00 → Coffee", small: false, fit: 2, en: true)
        #expect(abs((a - b) - 20) < 0.01)         // 20 → 10，两边各 10
        #expect(c < b)                            // ③：字号 14 → 12（小钮的）
        let z0 = button("付款", small: false, fit: 0, en: false)
        let z1 = button("付款", small: false, fit: 1, en: false)
        #expect(z1 < z0 - 20)                     // 内边距 20 + 字距 .1em → .04em
    }

    // MARK: 实际排版

    private func height<V: View>(_ view: V, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    private func row(_ a: String, _ b: String, width: CGFloat, narrow: Bool, en: Bool, small: Bool = true) -> CGFloat {
        let v = STButtonRow {
            STButton(a, icon: "check", style: .lime, small: small, expand: true)
            STButton(b, icon: "export", style: .paper, small: small, expand: true)
        }
        .frame(width: width)
        .environment(\.stEnglish, en)
        .environment(\.stNarrow, narrow)
        return height(v, width: width)
    }

    @Test(arguments: [343.0, 361.0, 370.0])
    func shortLabelsStayOnOneRow(_ width: Double) {
        #expect(abs(row("OK", "Edit", width: CGFloat(width), narrow: width < 370, en: true) - 44) < 0.5)
        #expect(abs(row("好", "改", width: CGFloat(width), narrow: width < 370, en: false) - 44) < 0.5)
    }

    @Test func iouButtonsOnTheSEStackBecauseTightAndSmallerDoNotFit() {
        // 37 英：「Received £24」+「Nudge · send IOU card」：SE 的 343 上小钮的 ②（内边距 14 → 10）只省 16、③ 小钮本来就是 12 号，加起来还差几点 ⇒ ④ 上下两排
        let h = row("Received £24", "Nudge · send IOU card", width: 343, narrow: true, en: true)
        #expect(abs(h - (44 + 10 + 44)) < 0.5)
    }

    @Test func iouButtonsOnTheIPhone16FitOneRowAtTheTightStep() {
        // 同一对在 iPhone 16（361）：原来的 HStack 放不下（365 > 361），②（省 16 = 349）放得下 ⇒ 一排
        let h = row("Received £24", "Nudge · send IOU card", width: 361, narrow: true, en: true)
        #expect(abs(h - 44) < 0.5)
        // 402（370、不是窄屏）：原来的 HStack，一排
        #expect(abs(row("Received £24", "Nudge · send IOU card", width: 370, narrow: false, en: true) - 44) < 0.5)
    }

    @Test func the402StacksWhenNothingFits() {
        // 402（页内容宽 370、不是窄屏）：放得下是原来的一排（上面几条）；两颗放不下也不再冲出右边（宽一）：和窄屏一样往下走，到最后上下两排
        #expect(abs(row("Received £24 and more words", "Nudge · send IOU card now please", width: 370, narrow: false, en: true) - (44 + 10 + 44)) < 0.01)
    }

    @Test func narrowStacksWhenNothingFits() {
        // 两颗钮的字加起来比 200 宽太多：②③ 都放不下 ⇒ 上下两排：两颗钮高 + 10
        let h = row("Received £24 for this dinner", "Nudge · send IOU card", width: 200, narrow: true, en: true)
        #expect(abs(h - (44 + 10 + 44)) < 0.01)
        let big = row("Received £24 for this dinner", "Nudge · send IOU card", width: 200, narrow: true, en: true, small: false)
        #expect(abs(big - (54 + 10 + 54)) < 0.01)
    }

    // MARK: 窄屏上原来放得下的，一个像素不变

    /// 放进真窗口里排一遍再画（同 SmallAmountBoxTests）。
    private func render<V: View>(_ v: V, width: CGFloat) -> Data? {
        let root = v.padding(8).frame(width: width + 16).background(Color.black).environment(\.stEnglish, true)
        let host = UIHostingController(rootView: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width + 16, height: 600))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let size = host.sizeThatFits(in: CGSize(width: width + 16, height: 600))
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.layoutIfNeeded()
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 2
        let renderer = UIGraphicsImageRenderer(size: size, format: fmt)
        // 同一个进程里第一次画会差几个字节（字体 / 图层暖机），先画一遍扔掉
        _ = renderer.image { _ in host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) }
        let img = renderer.image { _ in host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) }
        window.isHidden = true
        return img.pngData()
    }

    /// 两张 PNG 差得多的像素数（任一通道差 > 8）；尺寸不同 = Int.max。同一个进程里相邻两次画偶尔差几个抗锯齿灰阶，不算。
    private func diffPixels(_ a: Data, _ b: Data) -> Int {
        func raw(_ d: Data) -> (w: Int, h: Int, px: [UInt8])? {
            guard let cg = UIImage(data: d)?.cgImage else { return nil }
            let w = cg.width, h = cg.height
            var px = [UInt8](repeating: 0, count: w * h * 4)
            let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return (w, h, px)
        }
        guard let x = raw(a), let y = raw(b), x.w == y.w, x.h == y.h else { return Int.max }
        var n = 0
        for i in stride(from: 0, to: x.px.count, by: 4) {
            let d = max(abs(Int(x.px[i]) - Int(y.px[i])), abs(Int(x.px[i + 1]) - Int(y.px[i + 1])), abs(Int(x.px[i + 2]) - Int(y.px[i + 2])))
            if d > 8 { n += 1 }
        }
        return n
    }

    private func pair(_ a: String, _ b: String) -> some View {
        STButtonRow {
            STButton(a, style: .paper, small: true, expand: true)
            STButton(b, icon: "check", style: .lime, small: true, expand: true)
        }
    }

    @Test(arguments: [("Skip", "Add · £96 · 4 people"), ("Cancel", "Done"), ("Undo", "Delete")])
    func aPairThatFitsKeepsTheOriginalHStackOnNarrow(_ p: (String, String)) throws {
        // 窄屏（SE 343）上原来的 HStack 放得下（哪怕两颗不等宽：长的拿它要的、短的拿剩下的）= 逐像素和 402 的排法相同
        let narrow = try #require(render(pair(p.0, p.1).environment(\.stNarrow, true), width: 343))
        let wide = try #require(render(pair(p.0, p.1).environment(\.stNarrow, false), width: 343))
        #expect(diffPixels(narrow, wide) == 0)
    }

    @Test func aPairThatDoesNotFitChangesTheSameWayOnNarrowAndWide() throws {
        let narrow = try #require(render(pair("Received £24 for the dinner", "Nudge · send IOU card").environment(\.stNarrow, true), width: 343))
        let wide = try #require(render(pair("Received £24 for the dinner", "Nudge · send IOU card").environment(\.stNarrow, false), width: 343))
        // 宽一起所有宽度放不下都按同一套往下走（原来 402 上放不下会冲出右边）：窄 / 宽逐像素相同
        #expect(diffPixels(narrow, wide) == 0)
    }

    // MARK: 主次值

    /// 记下 Layout 看到的每个子视图的主次值。
    private struct PriorityProbe: Layout {
        static var seen: [Int] = []
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            Self.seen = subviews.map { $0[STButtonPriorityKey.self] }
            return CGSize(width: 100, height: 50)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {}
    }

    @Test func buttonStylesAreVisibleToTheLayout() {
        PriorityProbe.seen = []
        let v = PriorityProbe {
            STButton("a", style: .paper, small: true, expand: true)
            STButton("b", style: .lime, small: true, expand: true)
            STButton("c", style: .orange, small: true, expand: true)
            STButton("d", style: .danger, small: true, expand: true)
        }
        _ = height(v, width: 300)
        #expect(PriorityProbe.seen == [0, 2, 1, 0])
    }
}
