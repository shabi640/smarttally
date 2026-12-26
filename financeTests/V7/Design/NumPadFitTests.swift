//
//  NumPadFitTests.swift —— 题 606 A：矮屏排法的数字键盘放不下时键高 50 → 44（`STNumPadFit`）。
//   · 键高怎么选：放得下 = 50 / 6；差 ≤ 18 = 44 / 6；再差 ≤ 20 = 44 / 5；再差 = 原样 50 / 6（44 不够，不再往下矮）；没量到 = 50 / 6；
//   · 判据的几个数：「页面不用往下滑」的线 = 滚动区高 − 离底 − 钮 54 − 留空 8（`STDockBase.clearance`，`STDockTail` 照它留空）；键高 50 时三排整块 162；
//   · 没人交判据 / 非矮屏：键盘的高和原来一样（弹层、别的页一个像素不变）。
//  题 608 A 第 1 步：弹层里的键盘（`STNumPadFit.sheetStep`）按「中段被截掉多少」选键高，只往下走（50 → 44，不回头）；
//  题 608 A 第 2 步（钉键盘）：手机那一格差 > 20.5 ⇒ 44 / 6 且 `pinned`，折叠屏各格（`phone == false`）仍是原样 50；弹层的键盘槽只开在手机那一格、给了 `pad:` 的弹层上；
//  真页面上的样子（SE 英文进店页、折叠屏右格）看 1.1-材料/折叠屏/第5轮/键盘606/ 里的实拍。
//
//  跑法：bash scripts/v7/test.sh financeTests/NumPadFitTests
//

import Testing
import SwiftUI
@testable import finance

@MainActor
@Suite("矮屏数字键盘放不下时键高 44（题 606 A）", .serialized, .v7Serial)
struct NumPadFitTests {

    @Test func constantsAreTheOldOnes() {
        #expect(STNumPadFit.tallKey == 50)
        #expect(STNumPadFit.tallHeight == 162)
        #expect(STNumPadFit.shortSaving == 18)
        #expect(STNumPadFit.tightSaving == 20)
        #expect(STNumPadFit.Layout.normal == STNumPadFit.Layout(keyHeight: 50, rowGap: 6))
    }

    /// 放得下 = 50（含刚好贴着渐隐上沿、没量到）；一个像素不变。
    @Test func fitsKeepsFifty() {
        #expect(STNumPadFit.layout(overflow: nil) == .normal)
        #expect(STNumPadFit.layout(overflow: -32) == .normal)
        #expect(STNumPadFit.layout(overflow: 0) == .normal)
        #expect(STNumPadFit.layout(overflow: 0.2) == .normal, "浮点余量内当作放得下")
    }

    /// 差 18 点以内 = 44，行距不动。
    @Test func shortByUpToEighteenGoesTo44() {
        let want = STNumPadFit.Layout(keyHeight: 44, rowGap: 6)
        #expect(STNumPadFit.layout(overflow: 1) == want)
        #expect(STNumPadFit.layout(overflow: 18) == want)
        #expect(STNumPadFit.layout(overflow: 18.3) == want)
    }

    /// 再差 ≤ 2 点：44，行距每道收 1（6 → 5）。
    @Test func shortByEighteenToTwentyTightensGap() {
        let want = STNumPadFit.Layout(keyHeight: 44, rowGap: 5)
        #expect(STNumPadFit.layout(overflow: 18.6) == want)
        #expect(STNumPadFit.layout(overflow: 20) == want)
    }

    /// 再差：折叠屏各格（`phone == false`，默认）不再往下矮，原样 50（题 606 那一步照旧）。
    @Test func shortByMoreThanTwentyStaysAsIs() {
        #expect(STNumPadFit.layout(overflow: 20.6) == .normal)
        #expect(STNumPadFit.layout(overflow: 60) == .normal)
        #expect(STNumPadFit.layout(overflow: 60, phone: false) == .normal)
    }

    /// 再差：手机那一格（SE）44 / 6 且钉住（题 608 A）；20.5 以内不钉，和折叠屏同一套。
    @Test func shortByMoreThanTwentyPinsOnPhone() {
        let pinned = STNumPadFit.Layout(keyHeight: 44, rowGap: 6, pinned: true)
        #expect(STNumPadFit.layout(overflow: 20.6, phone: true) == pinned)
        #expect(STNumPadFit.layout(overflow: 62, phone: true) == pinned)     // A2 AA 中文
        #expect(STNumPadFit.layout(overflow: 95, phone: true) == pinned)     // A2 AA 英文
        #expect(STNumPadFit.layout(overflow: 20.4, phone: true) == STNumPadFit.Layout(keyHeight: 44, rowGap: 5))
        #expect(STNumPadFit.layout(overflow: 18, phone: true) == STNumPadFit.Layout(keyHeight: 44, rowGap: 6))
        #expect(STNumPadFit.layout(overflow: 0.2, phone: true) == .normal, "放得下一个像素不变")
        #expect(STNumPadFit.layout(overflow: nil, phone: true) == .normal)
    }

    /// 三档整块高：50×3+12 = 162、44×3+12 = 144、44×3+10 = 142。
    @Test func blockHeights() {
        func h(_ l: STNumPadFit.Layout) -> CGFloat { 3 * l.keyHeight + 2 * l.rowGap }
        #expect(h(.normal) == 162)
        #expect(h(STNumPadFit.layout(overflow: 10)) == 144)
        #expect(h(STNumPadFit.layout(overflow: 19)) == 142)
    }

    /// 那条线：SE（滚动区 667、离底 16）= 667 − 16 − 54 − 8 = 589；17 Pro（容器 840 + 底 inset 34、离底 30）= 874 − 30 − 54 − 8 = 782。
    /// 和 `STDockBase.tail` 对得上：内容末尾垫的空 = 离底 + 54 + 8 − 底部安全区，键盘最下一排的底在这条线上 ⇔ 内容刚好等于滚动区高（刚好不用滑）。
    @Test func limitFromGeometry() {
        #expect(STNumPadFit.limit(containerHeight: 667, insetBottom: 0, dockBottom: 16) == 589)
        #expect(STNumPadFit.limit(containerHeight: 840, insetBottom: 34, dockBottom: 30) == 782)
        for (c, inset, dock): (CGFloat, CGFloat, CGFloat) in [(667, 0, 16), (840, 34, 30)] {
            let line = STNumPadFit.limit(containerHeight: c, insetBottom: inset, dockBottom: dock)
            let content = line + STDockBase.tail(dockBottom: dock, safeBottom: inset)
            #expect(content == c, "最下一排的底在线上 ⇒ 内容高 = 滚动区高 \(c)（刚好不滑）")
        }
    }

    /// 手机普通档（`compactHeight` 为假）：页面不量那条线（nil ⇒ 不写状态）；矮屏档照量。
    @Test func limitOnlyMeasuredOnCompactHeight() {
        #expect(STNumPadFit.limitIfMeasuring(false, containerHeight: 840, insetBottom: 34, dockBottom: 30) == nil)
        #expect(STNumPadFit.limitIfMeasuring(true, containerHeight: 667, insetBottom: 0, dockBottom: 16) == 589)
    }

    /// SE 英文进店页实测（07 屏）：键盘块上沿 438.5 ⇒ 键高 50 时差 11.5 点 ⇒ 44 / 6。
    @Test func overflowNeedsBothReadings() {
        #expect(STNumPadFit.overflow(padTop: nil, limit: 589) == nil)
        #expect(STNumPadFit.overflow(padTop: 400, limit: nil) == nil)
        #expect(STNumPadFit.overflow(padTop: 400, limit: 589) == -27)
        #expect(STNumPadFit.overflow(padTop: 438.5, limit: 589) == 11.5)
        #expect(STNumPadFit.layout(overflow: STNumPadFit.overflow(padTop: 438.5, limit: 589)) == STNumPadFit.Layout(keyHeight: 44, rowGap: 6))
    }

    /// 没人交判据（默认）/ 交了判据但没量到键盘块的位置（离屏渲染不触发几何回调）：键盘的高还是原来的（矮屏 162，手机 226）。
    @Test func padHeightUnchangedWithoutReadings() {
        let se = STPhoneTier.metrics(windowHeight: 667, safeTop: 20, safeBottom: 0)
        func h<V: View>(_ v: V) -> CGFloat? {
            let r = ImageRenderer(content: v.frame(width: 358))
            r.scale = 2
            return r.uiImage.map { $0.size.height }
        }
        #expect(h(STNumPad().environment(\.stPane, se)) == 162)
        #expect(h(STNumPad().environment(\.stPane, se).environment(\.stNumPadLimit, 100)) == 162)
        #expect(h(STNumPad().environment(\.stPane, .phone).environment(\.stNumPadLimit, 100)) == 226)
    }

    // MARK: 弹层里的键盘（题 608 A 第 1 步）

    /// 整块高 = 3 × 键高 + 2 × 行距：162 / 144 / 142。
    @Test func layoutHeights() {
        #expect(STNumPadFit.Layout.normal.height == 162)
        #expect(STNumPadFit.Layout(keyHeight: 44, rowGap: 6).height == 144)
        #expect(STNumPadFit.Layout(keyHeight: 44, rowGap: 5).height == 142)
    }

    /// 没被截（放得下，含浮点余量）= 不动：不知道有多宽裕，键高不改。
    @Test func sheetStepIgnoresFits() {
        #expect(STNumPadFit.sheetStep(current: .normal, cut: 0) == .normal)
        #expect(STNumPadFit.sheetStep(current: .normal, cut: 0.4) == .normal)
        let short = STNumPadFit.Layout(keyHeight: 44, rowGap: 6)
        #expect(STNumPadFit.sheetStep(current: short, cut: 0) == short, "矮下来放得下了也不回 50")
    }

    /// 题 619 A · 补修二：放大显示的 320 上按过键以后（`locked`）不管量到被截多少都不改键高和行距；没锁照旧。
    @Test func sheetStepLockedNeverMoves() {
        let short = STNumPadFit.Layout(keyHeight: 44, rowGap: 6)
        #expect(STNumPadFit.sheetStep(current: .normal, cut: 1, locked: true) == .normal)
        #expect(STNumPadFit.sheetStep(current: .normal, cut: 49, locked: true) == .normal)
        #expect(STNumPadFit.sheetStep(current: short, cut: 1, locked: true) == short)
        #expect(STNumPadFit.sheetStep(current: .normal, cut: 1, locked: false) == short)
    }

    /// 键高 50 时被截 14（126 中）/ 16（127、140 中）/ 18 ⇒ 44 / 6；被截 19 ⇒ 44 / 5。
    @Test func sheetStepFromFifty() {
        let want = STNumPadFit.Layout(keyHeight: 44, rowGap: 6)
        #expect(STNumPadFit.sheetStep(current: .normal, cut: 14) == want)
        #expect(STNumPadFit.sheetStep(current: .normal, cut: 16) == want)
        #expect(STNumPadFit.sheetStep(current: .normal, cut: 18) == want)
        #expect(STNumPadFit.sheetStep(current: .normal, cut: 19) == STNumPadFit.Layout(keyHeight: 44, rowGap: 5))
    }

    /// 键高 50 时被截太多（> 20.5，118 英 32 / 128 英 49）：弹层里也是 44 / 6（键盘在槽里，被截的是上面的说明小票；槽里没有「钉不钉」，`pinned` 恒 false）。
    @Test func sheetStepTooFarGoesTo44() {
        let want = STNumPadFit.Layout(keyHeight: 44, rowGap: 6)
        #expect(STNumPadFit.sheetStep(current: .normal, cut: 32) == want)
        #expect(STNumPadFit.sheetStep(current: .normal, cut: 49) == want)
        #expect(STNumPadFit.sheetStep(current: want, cut: 32 - 18) == want, "已经是 44，被截 14 = 键 50 时被截 32，不变")
    }

    /// 弹层的键盘槽：只有给了 `pad:`、又是手机那一格（`kind == .phone && compactHeight`）才开；402 / 393（不矮）、折叠屏各格（kind 不是 .phone）、没给 `pad:` 的弹层都不开。
    @Test func sheetSlotOnlyOnPhoneCompact() {
        let se = STPhoneTier.metrics(windowHeight: 667, safeTop: 20, safeBottom: 0)
        #expect(STNumPadFit.slotsPadInSheet(hasPad: true, pane: se))
        #expect(!STNumPadFit.slotsPadInSheet(hasPad: false, pane: se))
        #expect(!STNumPadFit.slotsPadInSheet(hasPad: true, pane: .phone))
        var fold = se
        fold.kind = .keeper
        #expect(!STNumPadFit.slotsPadInSheet(hasPad: true, pane: fold), "折叠屏格 compactHeight 恒 true、kind 不是 phone ⇒ 不进")
        #expect(STNumPadFit.sheetPadTop == 8)
    }

    /// 题 619 A · T2：打这张 / 本月电力只在窄屏里的窄屏（放大显示 320）开槽；SE、402、折叠屏都不开。默认那一种（题 608 A）不看这个。
    @Test func tightOnlySlotNeedsTheTightScreen() {
        let se = STPhoneTier.metrics(windowHeight: 667, safeTop: 20, safeBottom: 0)
        let zoomed = STPhoneTier.metrics(windowHeight: 693, safeTop: 43, safeBottom: 29)
        #expect(STNumPadFit.slotsPadInSheet(hasPad: true, pane: se), "默认：SE 开槽")
        #expect(!STNumPadFit.slotsPadInSheet(hasPad: true, pane: se, only: .tightOnly, tight: false))
        #expect(STNumPadFit.slotsPadInSheet(hasPad: true, pane: se, only: .tightOnly, tight: true))
        #expect(STNumPadFit.slotsPadInSheet(hasPad: true, pane: zoomed, only: .tightOnly, tight: true))
        #expect(!STNumPadFit.slotsPadInSheet(hasPad: false, pane: zoomed, only: .tightOnly, tight: true))
        #expect(!STNumPadFit.slotsPadInSheet(hasPad: true, pane: .phone, only: .tightOnly, tight: true))
        var fold = zoomed
        fold.kind = .keeper
        #expect(!STNumPadFit.slotsPadInSheet(hasPad: true, pane: fold, only: .tightOnly, tight: true))
    }

    private func line(_ y: CGFloat, _ inset: CGFloat) -> STNumPadFit.Line { STNumPadFit.Line(y: y, bottomInset: inset) }

    /// 手机那一格：底边让得一样多时只往大记，让得更多（半路）不认，让得更少换新的；折叠屏各格照新的记。
    @Test func keptLineOnPhone() {
        #expect(STNumPadFit.keptLine(old: nil, new: line(589, 0), phone: true) == line(589, 0))
        #expect(STNumPadFit.keptLine(old: line(589, 0), new: line(329, 0), phone: true) == line(589, 0))
        #expect(STNumPadFit.keptLine(old: line(589, 0), new: line(600, 0), phone: true) == line(600, 0))
        #expect(STNumPadFit.keptLine(old: line(595, 78), new: line(589, 0), phone: true) == line(589, 0))
        #expect(STNumPadFit.keptLine(old: line(589, 0), new: line(400, 0), phone: false) == line(400, 0))
    }

    /// SE 实测的系统键盘起、收一轮（键盘起着时不量，这里不列）：线一直是起键盘之前的 589；键盘正收着才进来的页面，收完也是 589。
    @Test func keyboardCycleKeepsTheLine() {
        let rise = [line(329, 0), line(589, 260)]
        let fall = [line(595.33, 78), line(589, 71.67), line(594.33, 71.67), line(589.69, 0.89), line(589.2, 0.2), line(589.004, 0.004), line(589, 0)]
        var kept: STNumPadFit.Line? = line(589, 0)
        for _ in 1...3 {
            for sample in rise + fall {
                kept = STNumPadFit.keptLine(old: kept, new: sample, phone: true)
                #expect(kept == line(589, 0))
            }
        }
        var late: STNumPadFit.Line?
        for sample in fall { late = STNumPadFit.keptLine(old: late, new: sample, phone: true) }
        #expect(late == line(589, 0))
    }

    /// 已经是 44 时按「键高 50 的理想高度」判，不随当前键高变：被截 14（= 键 50 时被截 32）仍是 44 / 6，不会因为判据「变小」弹回 50 或跳别档。
    @Test func sheetStepFromShortUsesFiftyBasis() {
        let short = STNumPadFit.Layout(keyHeight: 44, rowGap: 6)
        #expect(STNumPadFit.sheetStep(current: short, cut: 14) == short)
        // 键 44 / 6 时被截 1 点 = 键 50 时被截 19 ⇒ 44 / 5（再矮 2 点）
        #expect(STNumPadFit.sheetStep(current: short, cut: 1) == STNumPadFit.Layout(keyHeight: 44, rowGap: 5))
        // 已经是 44 / 5：不会再变
        let tight = STNumPadFit.Layout(keyHeight: 44, rowGap: 5)
        #expect(STNumPadFit.sheetStep(current: tight, cut: 1) == tight)
    }
}
