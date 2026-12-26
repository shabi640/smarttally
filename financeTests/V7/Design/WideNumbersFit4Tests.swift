//
//  WideNumbersFit4Tests.swift
//  financeTests · 位数多的钱（宽四）：85 草稿卡按 SE 栏宽渲图（金额被输入栏挡着时看叠档）、图表框头两段至少留 12、按店行几行同一档
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("位数多（宽四）", .v7Serial)
struct WideNumbersFit4Tests {

    /// 85 草稿卡（缺店）的上半截（店招 + 金额 + 币种那一行）按聊天栏宽渲成 PNG：越南盾 / 韩元主币种下草稿是英镑，金额底下多一行「GBP British pound」。
    /// SE 聊天栏 297 宽（卡外框 297、里面左右各 15 ⇒ 267），402 宽 349（⇒ 319）。写到 /tmp/v7-k3/draft85/。
    @Test func renderDraftCardTopAtSEBubbleWidth() throws {
        let dir = URL(fileURLWithPath: "/tmp/v7-k3/draft85")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { AppLanguage.testOverride = nil }
        for (lang, tag) in [("zh-Hans", "zh"), ("en", "en")] {
            AppLanguage.testOverride = lang
            for (barName, barWidth) in [("SE", CGFloat(297)), ("402", CGFloat(349))] {
                let tagCurrency = KeeperDraftCardFace.CurrencyTag(code: "GBP", name: CurrencyCatalog.draftCardName("GBP", lang: lang))
                let card = VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: "DRAFT").stType(.mono(11, bold: true, lh: 1.6, em: 0.06)).foregroundStyle(ST.Color.hex(0x666666))
                    KeeperDraftCardTop(name: nil, icon: "unfiled", amount: "£18.00", cap: nil, currency: tagCurrency)
                }
                .padding(EdgeInsets(top: 11, leading: 15, bottom: 12, trailing: 15))
                .frame(width: barWidth, alignment: .leading)
                .background(ST.Color.pureWhite)
                .stDashedBorder(3, ST.Color.black)
                .environment(\.stEnglish, lang == "en")
                .padding(12)
                .background(ST.Color.hex(0xEDEBE4))
                let r = ImageRenderer(content: card)
                r.scale = 3
                let png = try #require(r.uiImage?.pngData())
                try png.write(to: dir.appendingPathComponent("85-\(barName)-\(tag).png"))
            }
        }
    }

    /// 图表框头两段：窄屏至少 12；402 及更宽只认「真坏了」，**唯独**左段以数字结尾、右段以数字开头（「…¥486,900」+「7 SHOPS…」）也要留 12。
    @Test func chartBoxHeadKeepsTwelveBetweenTwoNumbers() {
        #expect(STChartBoxGap.minimum(title: "By shop · Oct · ¥486,900", right: "7 shops · largest first", narrow: false) == 12)
        #expect(STChartBoxGap.minimum(title: "按店 · 10 月 · ¥486,900", right: "7 家 · 按大小排", narrow: false) == 12)
        #expect(STChartBoxGap.minimum(title: "Spent per month · £", right: "Black = full month ok", narrow: false) == 0)
        #expect(STChartBoxGap.minimum(title: "By shop · Oct · £2,140", right: "Not a number", narrow: false) == 0)
        #expect(STChartBoxGap.minimum(title: "Spent per month · £", right: "Black = full month", narrow: true) == 12)
        #expect(STMetaRow.stacks(left: 300, right: 100, width: 406, gap: 12) == true, "空 6 点（日元那一行）⇒ 叠")
        #expect(STMetaRow.stacks(left: 300, right: 100, width: 417, gap: 12) == false, "英镑那一行有 17 点：不叠")
    }

    /// 按店行：几行用同一档（最宽的那个金额决定）。
    @Test func shareRowsPickOneTierForTheWholeCard() {
        let mono = STType.mono(10, lh: 1)
        let widest = "¥11,756,410"
        let bare = STDayAmountFit.bare(widest)
        let widths = [STMeasure.width(widest, mono)] + STShareRowFit.sizes.map { STMeasure.width(bare, .mono($0, lh: 1)) }
        // 行宽 190（放不下：横条缩到 0 也不够）：同一份宽算出来的档，对所有行都是同一个
        let plan = STShareRowFit.plan(width: 190, nameWidth: 74, amountWidths: widths)
        #expect(plan.alt >= 1, "放不下带符号的最宽金额 ⇒ 整张卡去符号")
        // 英镑（最宽 £1,228 不比 44 宽）：alt 0、原样
        let gbp = [STMeasure.width("£1,228", mono)] + STShareRowFit.sizes.map { STMeasure.width("1,228", .mono($0, lh: 1)) }
        #expect(gbp[0] <= STShareRowFit.amountBase)
    }
}
