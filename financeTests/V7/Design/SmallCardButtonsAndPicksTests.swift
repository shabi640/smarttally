//
//  SmallCardButtonsAndPicksTests.swift
//  下一版 · 小屏收尾（稿图 kit.css 本来就是这样，App 没照做）：
//  ① 一排钮 `.cbtns.n3 { grid-template-columns: 1.7fr 1fr .8fr }`：CSS 的 `1fr` = `minmax(auto, 1fr)`，哪一列自己的字比分到的宽，就按自己的宽冻住，
//     剩下的几列再按比例分（`KeeperCardButtonGrid.columnWidths`）。各列都放得下时 = 原来的按比例硬分，一个像素不变。
//  ② 草稿卡缺店的候选店 `.picks { display: flex; flex-wrap: wrap; gap: 8px }`：一行放不下换到下一行（`STWrap(spacing: 8, lineSpacing: 8)`）。
//  纯函数直接喂数；真实排版用 UIHostingController 放进窗口、用 GeometryReader 量每颗钮的框。
//  跑法：bash scripts/v7/test.sh financeTests/SmallCardButtonsAndPicksTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 卡上一排钮按 fr 冻列 / 候选店换行", .v7Serial)
struct SmallCardButtonsAndPicksTests {

    private typealias Grid = KeeperCardButtonGrid

    /// 原来的分法：(总宽 − 间距) 按比例硬分。
    private func oldSplit(_ total: CGFloat, _ fr: [CGFloat], gap: CGFloat = 8) -> [CGFloat] {
        let avail = max(0, total - gap * CGFloat(fr.count - 1))
        let sum = fr.reduce(0, +)
        return fr.map { avail * $0 / sum }
    }

    // MARK: 纯函数

    @Test func everyColumnFitsMeansTheOldSplit() {
        let fr: [CGFloat] = [1.7, 1, 0.8]
        for total in [267.0, 285, 296, 320] {
            let ws = Grid.columnWidths(total: CGFloat(total), fractions: fr, mins: [60, 40, 30], gap: 8)
            let old = oldSplit(CGFloat(total), fr)
            for (a, b) in zip(ws, old) { #expect(abs(a - b) < 0.0001) }
        }
        let two = Grid.columnWidths(total: 269, fractions: [1, 1.5], mins: [60, 80], gap: 8)
        for (a, b) in zip(two, oldSplit(269, [1, 1.5])) { #expect(abs(a - b) < 0.0001) }
        #expect(Grid.columnWidths(total: 300, fractions: [1], mins: [50], gap: 8) == [300])
    }

    @Test func aColumnWiderThanItsShareFreezesAndTheRestShareWhatIsLeft() {
        // 267：可分 251；按比例 3 列 = 122.1 / 71.8 / 57.4。第三列自己要 80 ⇒ 冻 80，剩 171 按 1.7 : 1 分
        let ws = Grid.columnWidths(total: 267, fractions: [1.7, 1, 0.8], mins: [60, 40, 80], gap: 8)
        #expect(abs(ws[2] - 80) < 0.0001)
        #expect(abs(ws[0] - 171 * 1.7 / 2.7) < 0.0001)
        #expect(abs(ws[1] - 171 * 1 / 2.7) < 0.0001)
        #expect(abs(ws.reduce(0, +) + 16 - 267) < 0.0001)
        // 冻了一列之后另一列又不够 ⇒ 接着冻（直到不再变）
        let ws2 = Grid.columnWidths(total: 267, fractions: [1.7, 1, 0.8], mins: [60, 75, 80], gap: 8)
        #expect(abs(ws2[1] - 75) < 0.0001 && abs(ws2[2] - 80) < 0.0001 && abs(ws2[0] - 96) < 0.0001)
    }

    @Test func tooNarrowForEverythingFallsBackToOwnWidthsInOrder() {
        // 连各自的宽都放不下：每列各按自己的宽（和 CSS 一样会冲出去，但三颗互不压）
        let ws = Grid.columnWidths(total: 150, fractions: [1.7, 1, 0.8], mins: [70, 50, 40], gap: 8)
        #expect(ws == [70, 50, 40])
    }

    @Test func stacksJudgementIsUnchanged() {
        let fr: [CGFloat] = [1, 1.5]
        #expect(!Grid.stacks(idealWidths: [100, 157], fractions: fr, gap: 8, width: 297))
        #expect(Grid.stacks(idealWidths: [120, 157], fractions: fr, gap: 8, width: 297))
    }

    // MARK: 真排版

    private func idealWidth(_ item: KeeperCardButtonSpec, english: Bool) -> CGFloat {
        UIHostingController(rootView: KeeperCardButton(item: item).fixedSize(horizontal: true, vertical: false)
            .environment(\.stEnglish, english))
            .sizeThatFits(in: CGSize(width: 10_000, height: 200)).width
    }

    /// 一排钮放进宽 `width` 的窗口里排一遍，量每颗钮的框（x 起点、宽）。
    private func frames(_ items: [KeeperCardButtonSpec], width: CGFloat, english: Bool) -> [CGRect] {
        let fr: [CGFloat] = items.count == 3 ? [1.7, 1, 0.8] : (items.count == 2 ? [1, 1.5] : [1])
        let root = Grid(fractions: fr) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                KeeperCardButton(item: item, shrinks: items.count == 3 && i == 0)
                    .background(GeometryReader { g in Color.clear.preference(key: CardBtnProbeKey.self, value: [i: g.frame(in: .global)]) })
            }
        }
        .frame(width: width)
        .environment(\.stEnglish, english)
        var out: [Int: CGRect] = [:]
        let host = UIHostingController(rootView: root.onPreferenceChange(CardBtnProbeKey.self) { out = $0 })
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 400))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        window.isHidden = true
        return out.sorted { $0.key < $1.key }.map(\.value)
    }

    private func draftItems(_ amount: String, english: Bool) -> [KeeperCardButtonSpec] {
        let lang = english ? "en" : "zh-Hans"
        return [KeeperCardButtonSpec(L("记上 \(amount)", "Log \(amount)", lang), icon: "check", style: .lime),
                KeeperCardButtonSpec(KeeperChatCopy.edit(lang), style: .paper),
                KeeperCardButtonSpec(KeeperChatCopy.cancel(lang), style: .ghost)]
    }

    /// 草稿卡的钮排（卡里面：聊天栏 − 30）与确认小票的钮排（聊天栏 − 28）：SE 375、393、402。
    private let rowWidths: [CGFloat] = [267, 269, 285, 287, 294, 296]

    @Test func threeButtonsNeverOverlapNorLeaveTheRow() {
        for english in [false, true] {
            for amount in ["£4.60", "£1,250.50", "£12,345.60"] {
                let items = draftItems(amount, english: english)
                let mins = items.map { idealWidth($0, english: english) }
                for w in rowWidths {
                    let fs = frames(items, width: w, english: english)
                    #expect(fs.count == 3)
                    // 连最小宽都放不下时三颗一起往下收（宽一，`Grid.squeeze`）；放得下 = 原来的分法
                    let sq = Grid.squeeze(total: w, mins: mins)
                    let expected = sq.isNone ? Grid.columnWidths(total: w, fractions: [1.7, 1, 0.8], mins: mins, gap: 8)
                                             : Grid.columnWidths(total: w, fractions: [1.7, 1, 0.8], mins: Grid.squeezedMins(mins, sq), gap: sq.gap)
                    let fits = mins.reduce(0, +) + 16 <= w
                    for i in 0..<3 {
                        #expect(abs(fs[i].width - expected[i]) < 0.6, "宽 \(w) \(amount) \(english ? "en" : "zh") 第 \(i) 颗")
                    }
                    for i in 0..<2 { #expect(fs[i].maxX <= fs[i + 1].minX + 0.01, "宽 \(w) \(amount) 第 \(i) 颗压到第 \(i + 1) 颗") }
                    if fits { #expect(fs[2].maxX <= w + 0.6, "宽 \(w) \(amount) \(english ? "en" : "zh") 冲出一排") }
                    // 各列都放得下 = 和旧分法逐点相同
                    let old = oldSplit(w, [1.7, 1, 0.8])
                    if zip(mins, old).allSatisfy({ $0 <= $1 }) {
                        for i in 0..<3 { #expect(abs(fs[i].width - old[i]) < 0.6) }
                    }
                }
            }
        }
    }

    /// 位数多（宽一）：最小宽之和放不下的，三颗钮一起收内边距 / 列间距 / 第一颗的字，整排不再冲出右边（SE 中文 £12,345.60 原来超 26 点）。
    @Test func squeezedThreeButtonsStayInsideTheRow() {
        for english in [false, true] {
            for amount in ["£12,345.60", "₩192,000", "VND 840,000", "₫8,500,000", "VND 17,500,000"] {
                let items = draftItems(amount, english: english)
                let mins = items.map { idealWidth($0, english: english) }
                for w in rowWidths {
                    let sq = Grid.squeeze(total: w, mins: mins)
                    guard !sq.isNone else { continue }
                    let after = Grid.squeezedMins(mins, sq).reduce(0, +) + sq.gap * 2
                    guard after <= w + 0.01 else { continue }   // 连收满（内边距 6、间距 6、字 0.7 倍）都放不下的（整排真的太窄）不在这条里，只管不压到邻居
                    let fs = frames(items, width: w, english: english)
                    #expect(fs.count == 3)
                    #expect(fs[2].maxX <= w + 0.6, "宽 \(w) \(amount) \(english ? "en" : "zh") 冲出一排 \(fs[2].maxX)")
                    for i in 0..<2 { #expect(fs[i].maxX <= fs[i + 1].minX + 0.01, "宽 \(w) \(amount) 第 \(i) 颗压到第 \(i + 1) 颗") }
                }
            }
        }
    }

    @Test func seEnglishCancelNoLongerSticksOut() {
        // 改前：SE 英文「Cancel」比它那一列宽，右边冲出内容区 6.5pt
        let items = draftItems("£4.60", english: true)
        let fs = frames(items, width: 267, english: true)
        #expect(fs[2].maxX <= 267 + 0.6)
    }

    @Test func twoButtonsFollowTheSameRule() {
        for english in [false, true] {
            let lang = english ? "en" : "zh-Hans"
            let items = [KeeperCardButtonSpec(KeeperChatCopy.cancel(lang), style: .paper),
                         KeeperCardButtonSpec(L("好，记上 £12,345.60", "OK, log £12,345.60", lang), icon: "check", style: .lime)]
            let mins = items.map { idealWidth($0, english: english) }
            for w in rowWidths where mins.reduce(0, +) + 8 <= w {
                let fs = frames(items, width: w, english: english)
                #expect(fs[0].maxX <= fs[1].minX + 0.01)
                #expect(fs[1].maxX <= w + 0.6)
                let exp = Grid.columnWidths(total: w, fractions: [1, 1.5], mins: mins, gap: 8)
                #expect(abs(fs[0].width - exp[0]) < 0.6 && abs(fs[1].width - exp[1]) < 0.6)
            }
        }
    }

    // MARK: 说明页长段不走折行件

    @Test func helpParaOverTheBlockLimitIsTheOriginalText() throws {
        // 一段超过 120 块：和裸 `STRich.plain` 逐像素相同（不走折行件，省首次布局的时间）；没超过的仍走折行件（单测 SmallTailSixTests 钉）
        let style = STType.sans(.medium, 13, lh: 1.6)
        let long = String(repeating: "一天从零点到二十四点，过了十二点记的账算新的一天。", count: 8)
        #expect(STFold.atoms(long).count > HelpParaView.foldBlockLimit)
        for w in [300.0, 331.0, 343.0, 370.0] {
            for narrow in [true, false] {
                #expect(SmallFoldRows.diffPixels(try #require(SmallFoldRows.render(HelpParaView.bodyText(long), width: CGFloat(w), narrow: narrow, english: false)),
                                                 try #require(SmallFoldRows.render(STRich.plain(long).stType(style), width: CGFloat(w), narrow: narrow, english: false))) == 0)
            }
        }
    }

    // MARK: 候选店换行

    private func candidatesHeight(_ names: [String], width: CGFloat, english: Bool = true) -> CGFloat {
        let items = names.map { KeeperDraftCardFace.Candidate(id: UUID(), name: $0, selected: false) }
        let model = KeeperDraftCardModel(previewID: "p_t", draft: ReceiptDraft(merchant: "x", amount: 1, currencyCode: "GBP", date: MockupFixture.now))
        return SmallFoldRows.height(KeeperDraftCardCandidates(model: model, items: items), width: width, english: english)
    }

    @Test func shortShopsStayOnOneLineLongOnesWrap() {
        let one = candidatesHeight(["Tesco"], width: 267)
        #expect(candidatesHeight(["Tesco", "Aldi", "Lidl"], width: 267) == one)
        // 三个长名字：一行放不下 ⇒ 换行（高 = 两行 + 行距 8，或更多）
        let longNames = ["Sainsbury's Local", "Marks & Spencer Food", "The Cornish Bakery"]
        let h = candidatesHeight(longNames, width: 267)
        #expect(h > one + 8)
        // 行数 = (高 − 上面的 6) 按「一颗钮的高 + 行距 8」折：三颗这么长，一行放不下 ⇒ 至少两行；两行的高 = 一行的高 × 2 − 6 + 8
        let two = candidatesHeight(["Sainsbury's Local", "Marks & Spencer Food"], width: 267)
        #expect(abs(two - (2 * one + 2)) < 0.6)
    }
}

private struct CardBtnProbeKey: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) { value.merge(nextValue()) { $1 } }
}
