//
//  SmallSectionHeaderTests.swift
//  下一版 · 小屏 1.3（设计 DA §3 S1 + §4 #9 + §5 22 中，D1 Q7，所有者已点头）：分区标题和右段（计数 + 提示）并排，标题被压成「天 / 上」、计数贴着标题 ——
//  现在标题 + 计数不压缩、之间留 8，提示放不下掉到标题下面一行（靠左、和标题的字对齐，自己可再折）；右段在第一个「 · 」处分成「计数 ·」和「提示」，没有「 · 」的整块走。
//
//  钉住：
//  ① 纯函数：`STSectionSplit.split`（第一个「 · 」处分段，「·」跟着计数）、窄屏 / 402 两种换排法的判据；
//  ② 实际排版（UIHostingController 里按 SwiftUI 量的高，页内容宽 SE 343 / iPhone 16 361 / 402 370）：
//     窄屏：一行放得下 = 原来那一行的高；放不下 = 标题 + 计数一行、提示掉到下面一行（22 英 / 20 英 / 42 英 / 22 中），提示自己放不下再折；
//     402 及更宽：一行放得下且标题和右段之间 ≥ 8 = 原来的；贴着（< 8，22 英 3.7 / 22 中 4.7，题 470 A 所有者定了中英都换）= 换；
//     一行放不下（42 英：右段折两行）/ 按钮右段 / 无「 · 」的 = 一个像素不变（和旧写法的高逐点相同）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallSectionHeaderTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 分区标题 S1", .v7Serial)
struct SmallSectionHeaderTests {

    // MARK: 纯函数

    @Test func splitAtTheFirstDotKeepsTheDotWithTheCount() {
        let p = STSectionSplit.split("2 / 6 · one a month, lit weekly; full = catalog")
        #expect(p?.count == "2 / 6 ·")
        #expect(p?.hint == "one a month, lit weekly; full = catalog")
        // 提示里后面的「 · 」留着
        let q = STSectionSplit.split("4 IOUs · tap a row · received / nudge")
        #expect(q?.count == "4 IOUs ·")
        #expect(q?.hint == "tap a row · received / nudge")
    }

    @Test func rightWithoutDotIsOneBlock() {
        #expect(STSectionSplit.split("11 / 32") == nil)
        #expect(STSectionSplit.split("HOURS") == nil)
        #expect(STSectionSplit.split("3 ·") == nil)
        #expect(STSectionSplit.split(" · hint") == nil)
    }

    @Test func narrowStacksWhenTitleGapAndRightDoNotFitOneLine() {
        #expect(STSectionSplit.minGap == 8)
        #expect(STSectionSplit.stacksNarrow(title: 100, right: 190, width: 298) == false)    // 100 + 8 + 190 = 298：刚好放得下
        #expect(STSectionSplit.stacksNarrow(title: 100, right: 191, width: 298) == true)
    }

    @Test func wideOnlyStacksWhenItFitsButTouches() {
        #expect(STSectionSplit.stacksWide(title: 100, right: 190, width: 300) == false)      // 间隙 10 ≥ 8：原来的
        #expect(STSectionSplit.stacksWide(title: 100, right: 192, width: 300) == false)      // 间隙 8：不算贴着
        #expect(STSectionSplit.stacksWide(title: 100, right: 193, width: 300) == true)       // 间隙 7 < 8：贴着，换
        #expect(STSectionSplit.stacksWide(title: 100, right: 200, width: 300) == true)       // 刚好放满（间隙 0）：贴着，换
        #expect(STSectionSplit.stacksWide(title: 100, right: 201, width: 300) == false)      // 一行放不下：照旧（含收窄），不换
    }

    // MARK: 实际排版

    private func height<V: View>(_ view: V, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    private func header(_ title: String, _ right: String?, width: CGFloat, narrow: Bool, en: Bool = true) -> CGFloat {
        let v = STSectionHeader(title, right: right)
            .frame(width: width)
            .environment(\.stEnglish, en)
            .environment(\.stNarrow, narrow)
        return height(v, width: width)
    }

    /// 旧写法（改之前的 `STSectionHeader.body`）：`STFlexRow` 两边都是 flex 项。402 上不该变的屏，高度必须和它逐点相同。
    private func legacy(_ title: String, _ right: String?, width: CGFloat, en: Bool = true) -> CGFloat {
        let h3 = STType.sans(.black, en ? 13 : 15, lh: 1, em: en ? 0.06 : 0.14)
        let r = STType.mono(10, lh: 1, em: en ? 0.08 : 0.2)
        let v = STFlexRow(baseline: true) {
            STRich.plain(title).stType(h3).foregroundStyle(ST.Color.ink)
                .padding(.leading, 4 + 10)
                .background(alignment: .leading) { Rectangle().fill(ST.Color.lime).frame(width: 4) }
                .stMinContentWidth(STMeasure.minContent(title, h3) + 4 + 10)
            if let right {
                STRich.plain(right).stType(r).foregroundStyle(ST.Color.ink2)
                    .stMinContentWidth(STMeasure.minContent(right, r))
            }
        }
        .frame(width: width)
        .environment(\.stEnglish, en)
        return height(v, width: width)
    }

    private let sky = "Sky"
    private let skyRight = "2 / 6 · one a month, lit weekly; full = catalog"
    private let owed = "Owed to me"
    private let owedRight = "4 IOUs · tap a row: received / nudge"
    private let income = "This month's income"
    private let incomeRight = "3 · the Bank lights up on payday"

    @Test(arguments: [343.0, 361.0])
    func narrowStacksTheSkyHeaderIntoTwoRows(_ width: Double) {
        // 「Sky 2 / 6 ·」一行 + 提示一行（提示一行放得下）：比只有标题 + 计数的一行多 4 + 一个提示行高 10
        let one = header(sky, "2 / 6", width: CGFloat(width), narrow: true)
        let stacked = header(sky, skyRight, width: CGFloat(width), narrow: true)
        #expect(abs(stacked - (one + 4 + 10)) < 0.6)
    }

    @Test func narrowStacksTheOwedAndIncomeHeadersOnTheSE() {
        // 20 英 / 42 英在 SE（343）：原来标题被压成两行、右段也折两行 ⇒ 现在标题一行 + 计数、提示一行
        for (t, r) in [(owed, owedRight), (income, incomeRight)] {
            let one = header(t, "3", width: 343, narrow: true)
            let stacked = header(t, r, width: 343, narrow: true)
            #expect(abs(stacked - (one + 4 + 10)) < 0.6)
        }
    }

    @Test func on361TheOwedHeaderStillFitsOneRowButTheIncomeOneDoesNot() {
        // iPhone 16（361）：「Owed to me」+ 8 + 右段一行放得下 = 原来那一行；「This month's income」放不下 ⇒ 换
        #expect(abs(header(owed, owedRight, width: 361, narrow: true) - legacy(owed, owedRight, width: 361)) < 0.01)
        let one = header(income, "3", width: 361, narrow: true)
        #expect(abs(header(income, incomeRight, width: 361, narrow: true) - (one + 4 + 10)) < 0.6)
    }

    @Test func narrowKeepsTheOriginalRowWhenItAllFits() {
        // 标题 + 8 + 右段一行放得下 = 原来那一行，和旧写法的高逐点相同
        #expect(abs(header("Hours", "HOURS", width: 343, narrow: true) - legacy("Hours", "HOURS", width: 343)) < 0.01)
        #expect(abs(header("Closed shops", "1 shop", width: 343, narrow: true) - legacy("Closed shops", "1 shop", width: 343)) < 0.01)
    }

    @Test func narrowRightWithoutADotDropsAsOneBlock() {
        // 右段没有「 · 」、一行放不下：整块掉到标题下面一行
        let long = "this is a long hint without any dots that cannot sit beside the title"
        let one = header("Goals", "3", width: 343, narrow: true)
        let dropped = header("Goals", long, width: 343, narrow: true)
        #expect(dropped > one + 4)
        #expect(dropped < one + 4 + 3 * 10)
    }

    @Test func narrowTappableRightDropsAsOneBlockAndStaysAButton() {
        let long = "all receipts · of this month in this shop, newest first"
        let v = STSectionHeader("This month's receipts", right: long, onTapRight: {})
            .frame(width: 343).environment(\.stEnglish, true).environment(\.stNarrow, true)
        let one = header("This month's receipts", "all", width: 343, narrow: true)
        #expect(height(v, width: 343) >= one + 4 + 10 - 0.6)
    }

    @Test func the402SkyHeaderStacksOnlyWhenItTouches() {
        // 402 的页内容宽 370。真字体量：标题 + 右段 = T + R；22 英在 402 上一行放得下、但标题和计数之间只有 3.7（< 8）= 贴着 ⇒ 换（题 470 A）
        let h3 = STType.sans(.black, 13, lh: 1, em: 0.06), r = STType.mono(10, lh: 1, em: 0.08)
        let t = STMeasure.width(sky, h3) + 14, rr = STMeasure.width(skyRight, r)
        #expect(STSectionSplit.stacksWide(title: t, right: rr, width: 370))
        let one = header(sky, "2 / 6", width: 370, narrow: false)
        #expect(abs(header(sky, skyRight, width: 370, narrow: false) - (one + 4 + 10)) < 0.6)
        // 把宽挪到刚好贴着（比 T + R 宽 3）：换
        let w = (t + rr + 3).rounded(.up)
        #expect(STSectionSplit.stacksWide(title: t, right: rr, width: w))
        #expect(abs(header(sky, skyRight, width: w, narrow: false) - (header(sky, "2 / 6", width: w, narrow: false) + 4 + 10)) < 0.6)
        // 宽出 12：间隙够，原来的一行
        #expect(!STSectionSplit.stacksWide(title: t, right: rr, width: (t + rr + 12).rounded(.up)))
        #expect(abs(header(sky, skyRight, width: (t + rr + 12).rounded(.up), narrow: false)
                    - legacy(sky, skyRight, width: (t + rr + 12).rounded(.up))) < 0.01)
    }

    @Test func the402ChineseSkyHeaderStacksToo() {
        // 22 中：402 上标题和计数之间只有 4.7（22 英 3.7）⇒ 同一条「贴着」的规矩也换（题 470 A：所有者定了中英都改）
        let zhRight = "2 / 6 · 一个月一件应季的，分四周点亮；亮满才进目录"
        let h3 = STType.sans(.black, 15, lh: 1, em: 0.14), r = STType.mono(10, lh: 1, em: 0.2)
        #expect(STSectionSplit.stacksWide(title: STMeasure.width("天上", h3) + 14, right: STMeasure.width(zhRight, r), width: 370))
        let one = header("天上", "2 / 6", width: 370, narrow: false, en: false)
        #expect(abs(header("天上", zhRight, width: 370, narrow: false, en: false) - (one + 4 + 10)) < 0.6)
    }

    @Test func narrowStacksTheChineseSkyHeaderToo() {
        // 同一对字放在窄屏宽（361）上：放不下 ⇒ 换（和 402 上同一副样子）
        let zhRight = "2 / 6 · 一个月一件应季的，分四周点亮；亮满才进目录"
        let one = header("天上", "2 / 6", width: 361, narrow: true, en: false)
        #expect(abs(header("天上", zhRight, width: 361, narrow: true, en: false) - (one + 4 + 10)) < 0.6)
    }

    @Test func the402OtherHeadersWithADotKeepTheOldRowWhenTheyDoNotTouch() {
        // 402 上同样带「 · 」的别的标题：一行放得下且之间 ≥ 8（20 英）= 原来那一行；按钮右段（onTapRight）一律不进这一档
        #expect(abs(header(owed, owedRight, width: 370, narrow: false) - legacy(owed, owedRight, width: 370)) < 0.01)
        let long = "all receipts · of this month in this shop"
        let v = STSectionHeader("Receipts", right: long, onTapRight: {})
            .frame(width: 370).environment(\.stEnglish, true).environment(\.stNarrow, false)
        #expect(abs(height(v, width: 370) - legacy("Receipts", long, width: 370)) < 0.01)
    }

    @Test func the402IncomeHeaderIsExactlyTheOldLayout() {
        // 42 英：402 上标题压成两行、右段也折两行（§4 没点名）：一个像素不变
        #expect(abs(header(income, incomeRight, width: 370, narrow: false) - legacy(income, incomeRight, width: 370)) < 0.01)
        #expect(abs(header(owed, owedRight, width: 370, narrow: false) - legacy(owed, owedRight, width: 370)) < 0.01)
    }

    @Test func the402HeadersWithoutADotAreExactlyTheOldLayout() {
        #expect(abs(header("Hours", "HOURS", width: 370, narrow: false) - legacy("Hours", "HOURS", width: 370)) < 0.01)
        #expect(abs(header("Goals", "11 / 32", width: 370, narrow: false) - legacy("Goals", "11 / 32", width: 370)) < 0.01)
    }
}
