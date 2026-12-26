//
//  Tight320Tests.swift
//  题 619 A · 放大显示的 320（`\.stTight`）上各处的判据（纯函数 + 一个触区形状）。
//
//  钉住：
//  ① 切换胶囊（T3，`STStreetFold`）：整排要多宽按「每颗都显示得全」算（改前一行显示得全的照旧一行）；折的那一排里先「 · 」后、再空格处、最后照原来一行；
//  ② 街上的东西（T6，`STItemTileFit`）：只有拉丁字母的词算「不能从中间断」，中文名不算；
//  ③ 店的管理（T4，`STListActsFit`）：名字那一列放不下最长的词才把小钮挪下去；
//  ④ 订阅页链接两行的触区：上一行只朝上长、下一行朝下长，不小于 44、不叠、下面不伸进钮那一栏；
//  ⑤ 确认小票黄底的值（T5，`KeeperCardEmphasisFold`）：只在「 → 」前、「 · 」后折，黄底段不拆；
//  ⑥ 草稿卡三颗钮：收到头还放不下才让第一颗独占一行；
//  ⑦ 答案卡卡底两颗小钮上下排时的触区：各够 44、不叠。
//  ⑧ 出票的右上贴纸只在顶上有大字时下移；分钱说明条只在窄且矮的屏上提上来；换店的店列表按截掉多少收。
//  ⑨ 引导页头：原来那一排标题看着是全的就照旧（`STGuideBarTight.needed`）。
//  跑法：bash scripts/v7/test.sh financeTests/Tight320Tests
//

import Testing
import SwiftUI
@testable import finance

@MainActor
@Suite("放大显示的 320 · 各处判据（题 619 A）")
struct Tight320Tests {

    /// 量具：一个字符 10 宽。
    private func w(_ s: String) -> CGFloat { CGFloat(s.count) * 10 }

    // MARK: 切换胶囊

    @Test func streetRowNeedsEveryChipShownInFull() {
        // 一颗 = 「最短写法 + 两边各 10」和「最后那种写法 + 左边 10」里小的那个，再加框 4；几颗等宽按最宽的那颗
        #expect(STStreetFold.needed([[60], [120, 90]], spacing: 6) == 214)        // (90 + 10 + 4) × 2 + 6
        #expect(STStreetFold.needed([[60]], spacing: 6) == 74)
        #expect(STStreetFold.needed([[60, 90]], spacing: 6) == 84)                // 前面那种放得进两边留白的写法更省
        #expect(STStreetFold.needed([], spacing: 6) == 0)
    }

    /// 补修二：320 上切换胶囊那一排宽 288。改前显示得全的照旧一行，改前顶到框上的才折。
    @Test func streetRowStaysOneLineWhenItAlreadyShowedInFull() {
        let type = STType.mono(11, bold: true, lh: 1, em: 0.08)
        let m = { (t: String) in STMeasure.width(t, type) }
        #expect(STStreetFold.needed([[m("进账")], [m("借还 · 欠条")], [m("金库")]], spacing: 6) <= 288)
        #expect(STStreetFold.needed([[m("截图记账 · 自己按一下")], [m("刷卡记账 · 自动记")]], spacing: 6) > 288)
    }

    @Test func streetChipFoldsAtTheDotThenAtSpacesThenStaysOneLine() {
        #expect(STStreetFold.candidates(["¥ Yen · from 10.03"], width: w).first == ["¥ Yen ·", "from 10.03"])
        #expect(STStreetFold.candidates(["账单 · 每月付的"], width: w).first == ["账单 ·", "每月付的"])
        // 没有「 · 」的那颗先试一行，再试空格处
        #expect(STStreetFold.candidates(["£ Pound street"], width: w) == [["£ Pound street"], ["£ Pound", "street"], ["£ Pound street"]])
        // 有备选写法（少见币种）：每种写法按顺序试，最后是最后一种写法的一行
        let long = STStreetFold.candidates(["Dobra street · from 10.03", "STN · from 10.03"], width: w)
        #expect(long[0] == ["Dobra street ·", "from 10.03"])
        #expect(long[1] == ["STN ·", "from 10.03"])
        #expect(long.last == ["STN · from 10.03"])
    }

    // MARK: 引导页头

    /// 补修二：带页签栏的引导页头那一排宽 241。中文标题改前看着是全的就照旧一排，英文放不下的照旧折。
    @Test func guideBarStaysOneRowWhenTheTitleAlreadyShowedInFull() {
        let mono = STType.mono(10, bold: true, lh: 1, em: 0.18)
        func need(_ title: String, en: Bool) -> CGFloat {
            STGuideBarTight<EmptyView>.needed(badge: STMeasure.width("GUIDE · 2 / 4", mono),
                                             title: STMeasure.width(title, .sans(.black, 14, lh: 1, em: en ? 0.02 : 0.08)),
                                             tracking: 14 * (en ? 0.02 : 0.08),
                                             skip: STMeasure.width(en ? "skip" : "跳过", mono))
        }
        #expect(need("记第一笔", en: false) <= 241)
        #expect(need("晚上收摊", en: false) <= 241)
        #expect(need("First receipt", en: true) > 241)
        #expect(need("Closing up", en: true) > 241)
    }

    // MARK: 确认小票

    @Test func arrowKeepsItsSpaceBeforeTheYellowBlock() {
        let arrow = KeeperCardEmphasisFold.trailingSpace("→ ")
        #expect(arrow.text == "→" && arrow.hasSpace)
        let other = KeeperCardEmphasisFold.trailingSpace(" · x")
        #expect(other.text == " · x" && !other.hasSpace)
    }

    // MARK: 街上的东西

    @Test func onlyLatinWordsCannotBreak() {
        #expect(STItemTileFit.words(["Ground · left", "Snowflakes", "雪花灯", "地上 · 左"]) == ["Ground", "left", "Snowflakes"])
        #expect(STItemTileFit.needed(names: ["雪花灯", "气球"], columns: 6, gap: 6, padding: 8, width: w) == 0)
        // 最长的词 Snowflakes（10 个字符 = 100）：4 列要 (100 + 12) × 4 + 8 × 3
        #expect(STItemTileFit.needed(names: ["Star lights", "Snowflakes"], columns: 4, gap: 8, padding: 12, width: w) == 472)
    }

    // MARK: 店的管理

    @Test func listActsMoveDownOnlyWhenANameWordDoesNotFit() {
        // 单子内宽 284、三颗小钮字宽 50、拖手 22：名字那一列 = 284 − 28 − (64 × 3 + 8) − 22 − 20 = 14
        #expect(STListActsFit.labelColumn(list: 284, actTitleWidths: [50, 50, 50], grip: 22) == 14)
        #expect(STListActsFit.stacks(names: ["Fun", "Shopping"], column: 79, width: w))
        #expect(!STListActsFit.stacks(names: ["Fun", "Food"], column: 79, width: w))
        // 中文名不算
        #expect(!STListActsFit.stacks(names: ["咖啡铺子小店"], column: 14, width: w))
    }

    // MARK: 订阅页链接的触区

    @Test func stackedLinkHitAreasDoNotOverlap() {
        // 两行字各 16 高、行距 10
        let upper = CGRect(x: 0, y: 0, width: 80, height: 16)
        let lower = CGRect(x: 20, y: 26, width: 80, height: 16)
        let a = PaywallLinkHitShape(grows: .top).path(in: upper).boundingRect
        let b = PaywallLinkHitShape(grows: .bottom).path(in: lower).boundingRect
        #expect(a.height == 44 && b.height == 44)
        #expect(a.maxY == upper.maxY && b.minY == upper.maxY)
        #expect(!a.intersects(b))
        // 下一行朝下只伸 18 = 它到钮那一栏上沿的那一截
        #expect(b.maxY - lower.maxY == 18)
    }

    // MARK: 确认小票黄底的值

    private func texts(_ atoms: [[KeeperCardEmphasisFold.Piece]]) -> [String] {
        atoms.map { $0.map { $0.bold ? "[\($0.text)]" : $0.text }.joined() }
    }

    @Test func emphasisValueBreaksBeforeArrowsAndAfterDots() {
        // 箭头跟着黄块走
        #expect(texts(KeeperCardEmphasisFold.atoms(value: "\"price went up\" → landlord", emphasis: "landlord"))
                == ["\"price went up\"", "→ [landlord]"])
        #expect(texts(KeeperCardEmphasisFold.atoms(value: "marked skipped · no auto-log", emphasis: "no auto-log"))
                == ["marked skipped ·", "[no auto-log]"])
        // 黄底段在中间：后面的「 · 」也能折，「·」跟着上一截
        #expect(texts(KeeperCardEmphasisFold.atoms(value: "£1,250 → £1,300 · from next bill", emphasis: "£1,300"))
                == ["£1,250", "→ [£1,300] ·", "from next bill"])
        // 整个值就是黄底段：一截，没有可折的地方
        #expect(texts(KeeperCardEmphasisFold.atoms(value: "landlord pays half · from 12.01", emphasis: "landlord pays half · from 12.01"))
                == ["[landlord pays half · from 12.01]"])
        #expect(texts(KeeperCardEmphasisFold.atoms(value: "no block here", emphasis: "zzz")) == ["no block here"])
    }

    @Test func emphasisGroupingsTryFewerLinesFirst() {
        #expect(KeeperCardEmphasisFold.groupings(1).isEmpty)
        #expect(KeeperCardEmphasisFold.groupings(2) == [[[0], [1]]])
        #expect(KeeperCardEmphasisFold.groupings(3) == [[[0, 1], [2]], [[0], [1, 2]], [[0], [1], [2]]])
    }

    /// 5 截以内：拿去试的分法和全列出来的逐个相同（已经拍过的样子不变）。
    @Test func fewAtomsStillTryEveryGrouping() {
        func candidates(_ n: Int) -> [[[Int]]] {
            KeeperCardEmphasisFold.candidates(widths: Array(repeating: 100, count: n), space: 6)
        }
        #expect(candidates(1).isEmpty)
        #expect(candidates(2) == [[[0], [1]]])
        #expect(candidates(3) == [[[0, 1], [2]], [[0], [1, 2]], [[0], [1], [2]]])
        let four = candidates(4)
        #expect(four.count == 7)
        #expect(four.first == [[0, 1, 2], [3]])
        #expect(four.last == [[0], [1], [2], [3]])
        let five = candidates(5)
        #expect(five.count == 15)
        #expect(five.first == [[0, 1, 2, 3], [4]])
        #expect(five.last == [[0], [1], [2], [3], [4]])
    }

    /// 6 截起不全列：个数有上限、不翻倍地长；每种行数一种、行少的在前，一截不丢、次序不乱。
    @Test func manyAtomsTryABoundedNumberOfGroupings() {
        let cap = KeeperCardEmphasisFold.packLimits.count
        #expect(cap == 27)
        for n in [6, 12, 30, 200] {
            let widths = (0..<n).map { (i: Int) -> CGFloat in i % 3 == 0 ? 60 : 34 }
            let out = KeeperCardEmphasisFold.candidates(widths: widths, space: 6)
            #expect(!out.isEmpty && out.count <= cap, "\(n) 截出了 \(out.count) 个")
            #expect(out.count < n)
            let rowCounts = out.map(\.count)
            #expect(rowCounts == rowCounts.sorted() && Set(rowCounts).count == rowCounts.count, "\(n) 截的行数 \(rowCounts)")
            #expect(out.allSatisfy { $0.flatMap { $0 } == Array(0..<n) }, "\(n) 截丢了或换了次序")
        }
    }

    /// 能装就装：一行不超过行宽上限，单独一截比上限还宽也占一行；同样行数留下装得匀的那一种。
    @Test func packingFillsEachLineFromTheFront() {
        #expect(KeeperCardEmphasisFold.pack([50, 50, 50, 50], space: 10, limit: 110) == [[0, 1], [2, 3]])
        #expect(KeeperCardEmphasisFold.pack([50, 300, 50], space: 10, limit: 110) == [[0], [1], [2]])
        // 6 截各 40：两行的分法里留 3 + 3（最宽那行 140），不留 5 + 1
        let out = KeeperCardEmphasisFold.candidates(widths: Array(repeating: 40, count: 6), space: 10)
        #expect(out.first == [[0, 1, 2], [3, 4, 5]])
    }

    // MARK: 草稿卡的三颗钮

    @Test func firstCardButtonGetsItsOwnRowOnlyAfterEverySqueeze() {
        // 三颗最小宽之和 + 两个 8 的缝放得下：照原来一排
        #expect(!KeeperCardButtonGrid.splitsFirst(total: 212, mins: [96, 50, 40]))
        // 差的那点收内边距、列间距、第一颗的字收得回来：还是一排
        #expect(!KeeperCardButtonGrid.splitsFirst(total: 212, mins: [120, 60, 60]))
        // 收到头还放不下（长金额）：第一颗独占一行
        #expect(KeeperCardButtonGrid.splitsFirst(total: 212, mins: [170, 62, 66]))
        // 两颗钮不归这条
        #expect(!KeeperCardButtonGrid.splitsFirst(total: 100, mins: [90, 90]))
    }

    // MARK: 卡底两颗小钮

    @Test func stackedCardFootHitAreasReach44WithoutOverlapping() {
        let upper = CGRect(x: 0, y: 0, width: 100, height: 30)
        let lower = CGRect(x: 60, y: 30 + KeeperCardFootStack.gap, width: 150, height: 30)
        let a = KeeperCardFootStack(upper: true).path(in: upper).boundingRect
        let b = KeeperCardFootStack(upper: false).path(in: lower).boundingRect
        #expect(a.height == 44 && b.height == 44)
        #expect(!a.intersects(b))
        #expect(a.maxY <= b.minY)
    }

    // MARK: 右上贴纸下移

    @Test func printedGainMovesDownOnlyWithAHeadlineOnTheNarrowScreen() {
        #expect(STPrintedPlace.gainDrop(tight: true, underLead: true) == 24)
        // 没有大字的出票（贴纸下移会盖住票号）、平时的屏：不动
        #expect(STPrintedPlace.gainDrop(tight: true, underLead: false) == 0)
        #expect(STPrintedPlace.gainDrop(tight: false, underLead: true) == 0)
    }

    // MARK: 分钱说明条

    @Test func warnNoteMovesUpOnlyOnTheNarrowAndShortScreen() {
        func short(_ w: CGFloat, _ h: CGFloat, duo: Bool = false, pad: Bool = false) -> Bool {
            STNarrow.isTightShort(windowWidth: w, windowHeight: h, duo: duo, isPadCompat: pad)
        }
        #expect(short(320, 568))
        #expect(!short(320, 693))      // 放大显示的 693：窄但不矮
        #expect(!short(375, 667))      // SE 不放大
        #expect(!short(320, 568, duo: true))
        #expect(!short(320, 480, pad: true))
    }

    // MARK: 换店弹层的店列表

    @Test func shopListShrinksByWhatTheSheetCutsAndNeverGrowsBack() {
        // 中段超出 100：列表从现在画的 300 收到 200
        #expect(STShopPickerCap.next(cap: 420, shown: 300, cut: 100) == 200)
        // 不超出（含浮点尾巴）：不动
        #expect(STShopPickerCap.next(cap: 200, shown: 200, cut: 0) == 200)
        #expect(STShopPickerCap.next(cap: 200, shown: 200, cut: 0.3) == 200)
        #expect(STShopPickerCap.next(cap: 200, shown: 200, cut: -40) == 200)
        // 不矮过 160
        #expect(STShopPickerCap.next(cap: 420, shown: 300, cut: 400) == STShopPickerCap.floor)
        // 现在画的高：行少时是内容的高 + 两条框，行多时顶到最高
        #expect(STShopPickerCap.shown(rows: 180, cap: 420, border: 3) == 186)
        #expect(STShopPickerCap.shown(rows: 900, cap: 420, border: 3) == 420)
        // 给的高只认放不下时的最大值：试排的矮值盖不掉真的，放得下的那几次不记
        var seen: CGFloat = 0
        for (content, given) in [(558.0, 145.0), (145, 145), (558, 437), (558, 410), (437, 145), (437, 437)] {
            seen = STShopPickerCap.available(seen, content: content, given: given)
        }
        #expect(seen == 437)
    }
}
