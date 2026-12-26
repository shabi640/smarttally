//
//  SmallChannelHeaderTests.swift
//  下一版 · 小屏 1.1（设计 DA §4 #4 / §5 03 中 + D1 Q5，所有者已点头）：频道页头副标题放不下 ⇒ 折成两行、只在「 · 」处断，不再截「…」；
//  窄屏上外层「放得下」按两行量（账本页眉 / 03 夜间页眉退档）。
//
//  钉住（SwiftUI 实际排版，UIHostingController 里按页内容宽量高：402 → 324、393 → 315、375 → 297，页内容宽 = 窗口宽 − 16 − 62）：
//  ① 副标题放得下 = 一行高（和原来一样）；② 402 上 03 中走 K2（伸进竖栏空当）仍是一行高；③ 副标题（右边是固定 80 宽的一块）放不下 ⇒ 折成两行，402 及更窄都是；
//  ④ 03 中（真章数块）在 393 / 375 上折成两行；⑤ 窄屏外层退档：整句只有折两行才放得下的那一档，窄屏选它、402 不选（选下一档一行的）；
//  ⑥ `narrowestLeft`（窄屏外层退档用的「折成两行最窄要多宽」）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallChannelHeaderTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 频道页头副标题折两行", .v7Serial)
struct SmallChannelHeaderTests {

    // 页内容宽：402 → 324，393 → 315，375 → 297
    private let w402: CGFloat = 324, w393: CGFloat = 315, w375: CGFloat = 297

    private func height<V: View>(_ view: V, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    /// 页头小字多一行多出来的高（SwiftUI 实际量：系统自己排的两行 `Text` 的高 − 一行的高。11 × 1.4 = 15.4 落在像素格上：
    /// 两行整段向上取整一次，比一行高 ≤ 一个行高，不是「每行各取整」再相加；小屏第二轮收口 W9 起折行件按这个高报）。
    private func subLine(english: Bool) -> CGFloat {
        let t = STChannelHeader<EmptyView>.subType(english: english)
        return height(Text(verbatim: "x\nx").stType(t), width: 200) - height(Text(verbatim: "x").stType(t).lineLimit(1), width: 200)
    }

    private enum Right { case fixed80, stamps }

    private func header(sub: String?, english: Bool, narrow: Bool, width: CGFloat, right: Right = .fixed80) -> CGFloat {
        let v = Group {
            if right == .stamps {
                STChannelHeader(no: "01", title: english ? "Street" : "街区", sub: sub) { STStampCounter(n: "1,323", bars: 7) }
            } else {
                STChannelHeader(no: "01", title: english ? "Street" : "街区", sub: sub) { Color.clear.frame(width: 80, height: 28) }
            }
        }
        .frame(width: width)
        .environment(\.stEnglish, english)
        .environment(\.stNarrow, narrow)
        return height(v, width: width)
    }

    // MARK: 一行放得下 = 一行高

    @Test func shortSubStaysOnOneLine() {
        for narrow in [false, true] {
            let none = header(sub: nil, english: true, narrow: narrow, width: w375)
            let one = header(sub: "11.24 TUE · Day 24", english: true, narrow: narrow, width: w375)
            #expect(one > none)                     // 有副标题比没有高
            #expect(one == header(sub: "11.24 TUE · Day 24", english: true, narrow: narrow, width: w402))
        }
    }

    // MARK: 放不下 ⇒ 折成两行（402 上也折：现在截「…」是真坏了）

    @Test(arguments: [324.0, 315.0, 297.0])
    func longSubFoldsToTwoLines(_ width: Double) {
        // 09 英「5 days left this week · new batch Monday」：右边固定 80 宽时第一段连「·」放得下（154.8 < 207），折成「…week ·」/「new batch Monday」两行
        let sub = "5 days left this week · new batch Monday"
        let line = subLine(english: true)
        let oneLine = header(sub: "11.24 TUE · Day 24", english: true, narrow: false, width: CGFloat(width))
        for narrow in [false, true] {
            let h = header(sub: sub, english: true, narrow: narrow, width: CGFloat(width))
            #expect(abs(h - (oneLine + line)) < 0.01)
        }
    }

    // MARK: 03 中

    @Test func night03ChineseStaysOnOneLineAt402ByK2() {
        let sub = "11.24 TUE · 22:10 · 收摊时间"
        let oneLine = header(sub: "11.24 TUE · 第 24 天", english: false, narrow: false, width: w402, right: .stamps)
        #expect(header(sub: sub, english: false, narrow: false, width: w402, right: .stamps) == oneLine)
    }

    @Test(arguments: [315.0, 297.0])
    func night03ChineseFoldsOnNarrowScreens(_ width: Double) {
        let sub = "11.24 TUE · 22:10 · 收摊时间"
        let line = subLine(english: false)
        let oneLine = header(sub: "11.24 TUE · 第 24 天", english: false, narrow: true, width: CGFloat(width), right: .stamps)
        let h = header(sub: sub, english: false, narrow: true, width: CGFloat(width), right: .stamps)
        #expect(abs(h - (oneLine + line)) < 0.01)
    }

    // MARK: 窄屏外层退档按两行量

    /// 外层 ViewThatFits（同账本页眉 / 03 页眉）：第一档只有折成两行才放得下，第二档一行就放得下。
    private func picked(narrow: Bool, width: CGFloat) -> CGFloat {
        let long = "aaaaaaaaaa · bbbbbbbbbb · cccccccccc · dddddddddd"
        let short = "aaaaaaaaaa · bbbbbbbbbb"
        let v = ViewThatFits(in: .horizontal) {
            STChannelHeader(no: "03", title: "Ledger", sub: long) { Color.clear.frame(width: 80, height: 28) }
            STChannelHeader(no: "03", title: "Ledger", sub: short) { Color.clear.frame(width: 80, height: 28) }
        }
        .frame(width: width)
        .environment(\.stEnglish, true)
        .environment(\.stNarrow, narrow)
        return height(v, width: width)
    }

    @Test(arguments: [315.0, 297.0])
    func narrowOuterFitMeasuresTwoLines(_ width: Double) {
        let line = subLine(english: true)
        let short = header(sub: "aaaaaaaaaa · bbbbbbbbbb", english: true, narrow: false, width: CGFloat(width))
        // 402 及更宽照旧按一行量：第一档放不下 ⇒ 选第二档（一行）；窄屏按两行量：第一档折成两行放得下 ⇒ 选第一档
        #expect(picked(narrow: false, width: CGFloat(width)) == short)
        #expect(abs(picked(narrow: true, width: CGFloat(width)) - (short + line)) < 0.01)
    }

    @Test func narrowestLeftOnlyWhenThereIsASub() {
        #expect(STChannelHeader<EmptyView>.narrowestLeft(no: "03", title: "账本", sub: nil, english: false) == nil)
    }

    @Test func narrowestLeftIsNarrowerThanOneLineButNotBelowTheTitle() {
        let sub = "Nov · Day 24 · closed 21 days · 21 seals"
        let t = STChannelHeader<EmptyView>.subType(english: true)
        let one = STMeasure.width(sub, t)
        let two = STChannelHeader<EmptyView>.narrowestLeft(no: "03", title: "Ledger", sub: sub, english: true)
        #expect(two != nil)
        #expect((two ?? 0) < one)
        #expect((two ?? 0) >= STMeasure.width("Ledger", .sans(.black, 34, lh: 1, em: -0.01)))
    }
}
