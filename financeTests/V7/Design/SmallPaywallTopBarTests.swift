//
//  SmallPaywallTopBarTests.swift
//  下一版 · 小屏 1.8（设计 DA §5 99 / 102 英，所有者已点头）：订阅页顶条「左边标或返回钮 + 一句标题 + 右边恢复购买」窄屏上放不下时，
//  标题掉到第二行、靠左、原字号，第一行两端是左边那个标和「Restore」，顶条高一行。原来是一行、标题 `stClipLine` 被「Restore」硬切成「…onli」。
//
//  钉住（整条顶条 `PaywallTopBar`，UIHostingController 里按 SwiftUI 量的高；页内容宽 SE 343 / iPhone 16 361 / 402 370）：
//  ① 99 / 102 英（「SUBSCRIPTION」那个标 + 「Try the Keeper online」）SE 和 iPhone 16 放不下 ⇒ 标题掉到第二行：高 = 一行 + 8 + 标题一行（14）；
//  ② 402 放得下 ⇒ 一行；99 中、146 英（「‹ Keeper」返回钮，比标窄）SE 放得下 ⇒ 一行（`ViewThatFits` 的第一支就是原来那个 HStack）；
//  ③ 402 及更宽（`stNarrow` = false）永远是原来的一行（`stClipLine`，标题放不下就裁），再窄的宽也不换行；
//  ④ 一行放得下的最小宽以上一行、以下两行（按量出来的理想宽判，不写死）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallPaywallTopBarTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 订阅页顶条标题掉到第二行", .v7Serial)
struct SmallPaywallTopBarTests {

    private func barSize(lead: PaywallPageModel.Lead, title: String, restore: String, en: Bool, width: CGFloat, narrow: Bool) -> CGSize {
        let view = PaywallTopBar(lead: lead, title: title, restore: restore, onBack: {}, onRestore: {})
            .environment(\.stNarrow, narrow)
            .environment(\.stEnglish, en)
        return UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000))
    }

    private let freshEn = (lead: PaywallPageModel.Lead.tag(PaywallCopy.tag("en")), title: PaywallCopy.titleFresh("en"), restore: PaywallCopy.restore("en"))

    private func fresh(width: CGFloat, narrow: Bool) -> CGSize {
        barSize(lead: freshEn.lead, title: freshEn.title, restore: freshEn.restore, en: true, width: width, narrow: narrow)
    }

    /// 一行的高（标 / 钮的高）：标题放得下的宽里量。
    private var oneRow: CGFloat { fresh(width: 1_000, narrow: true).height }

    /// 标题（14 号字，行高 1）一行的高。
    private let titleRow: CGFloat = 14

    @Test func freshPaywallEnglishDropsTheTitleOnSmallScreens() {
        // SE（343）、iPhone 16（361）：「SUBSCRIPTION」+ 标题 + 「Restore」一行放不下 ⇒ 高一行：一行 + 8 + 标题 14
        for w: CGFloat in [343, 361] {
            let h = fresh(width: w, narrow: true).height
            #expect(abs(h - (oneRow + 8 + titleRow)) < 0.5)
        }
    }

    @Test func freshPaywallEnglishFitsOnOneRowOn402() {
        // 402：页内容宽 370 放得下（DA：「402 上放得下」）；窄屏判据开着也一样（402 本来就不窄，这里只验宽够就是一行）
        #expect(abs(fresh(width: 370, narrow: true).height - oneRow) < 0.5)
        #expect(abs(fresh(width: 370, narrow: false).height - oneRow) < 0.5)
    }

    @Test func notNarrowStaysOnOneRowEvenWhenTheTitleDoesNotFit() {
        // stNarrow = false 走原来的 HStack：再窄也是一行（标题被裁），不换行
        #expect(abs(fresh(width: 343, narrow: false).height - oneRow) < 0.5)
        #expect(abs(fresh(width: 300, narrow: false).height - oneRow) < 0.5)
    }

    @Test func chineseAndBackButtonFitOnOneRowOnSE() {
        let zh = barSize(lead: .tag(PaywallCopy.tag("zh")), title: PaywallCopy.titleFresh("zh"), restore: PaywallCopy.restore("zh"),
                         en: false, width: 343, narrow: true).height
        #expect(abs(zh - oneRow) < 0.5)
        // 146 英：「‹ Keeper」返回钮比「SUBSCRIPTION」标窄，一行放得下
        let back = barSize(lead: .back("Keeper"), title: PaywallCopy.titleFresh("en"), restore: PaywallCopy.restore("en"),
                           en: true, width: 343, narrow: true).height
        #expect(abs(back - barOneRow(back: true)) < 0.5)
        // 111：返回钮 +「Back online」，一行
        let returning = barSize(lead: .back("Keeper"), title: PaywallCopy.titleReturning("en"), restore: PaywallCopy.restore("en"),
                                en: true, width: 343, narrow: true).height
        #expect(abs(returning - barOneRow(back: true)) < 0.5)
    }

    /// 带返回钮那种顶条一行的高（返回钮比标高 1–2 点）。
    private func barOneRow(back: Bool) -> CGFloat {
        barSize(lead: back ? .back("Keeper") : .tag("SUBSCRIPTION"), title: "Hi", restore: "Restore", en: true, width: 1_000, narrow: true).height
    }

    @Test func switchesToTwoRowsExactlyWhereOneRowStopsFitting() {
        // 一行要的宽 = 一行放得下的最小宽：用 fixedSize 量顶条自己的理想宽
        let view = PaywallTopBar(lead: freshEn.lead, title: freshEn.title, restore: freshEn.restore, onBack: {}, onRestore: {})
            .environment(\.stNarrow, true)
            .environment(\.stEnglish, true)
            .fixedSize()
        let need = UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 2_000, height: 10_000)).width
        #expect(abs(fresh(width: need + 1, narrow: true).height - oneRow) < 0.5)
        #expect(abs(fresh(width: need - 1, narrow: true).height - (oneRow + 8 + titleRow)) < 0.5)
        // SE / iPhone 16 / 402 的页内容宽落在哪一边
        #expect(need > 361)
        #expect(need <= 370)
    }
}
