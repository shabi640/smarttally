//
//  Bars12ScaleTests.swift
//  下一版 · 小屏（辰 §1）：12 根柱「整排一把尺」（`STBars12` / `KeeperTrendBars`）。
//
//  毛病：原来一列一列各算各的，柱顶数 + 柱 + 月份加起来超过列高就只压柱子（照抄 CSS flex-shrink），
//  所以带数的几根最高只有 83%、不带数的 91%，51 屏示例里最高的 9 月（£2,490）画得比 6 月、12 月还矮。
//  钉住：
//  ① 纯算法 `STBars12Metrics.plan`：柱底线 = 列高 − 最高的月份块、满高 = 列高 − 最高的柱顶数块 − 最高的月份块，各根 = pct × 满高；
//  ② 真视图（`ImageRenderer` 画出来数像素）：51 屏示例数据，9 月最高、各根高之比 = 值之比（0.5 点内）、所有柱底同一条线、
//     「12 月」折两行时它的柱底仍在同一条线上；62 高的趋势卡（没有柱顶数）同样；
//  ③ 点按：每列一块摆满整列的透明点按区，点哪一列回调第几列。
//  跑法：bash scripts/v7/test.sh financeTests/Bars12ScaleTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("12 根柱 · 整排一把尺（STBars12）", .v7Serial)
struct Bars12ScaleTests {

    // MARK: 51 屏示例数据（STGallery+Board 的 trendMonths；12 月在最左，11 月是这个月）

    private static let ms = [12, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
    private static let vs: [Double] = [2380, 2120, 1980, 2260, 2310, 2090, 2440, 2180, 1870, 2490, 2140, 2098]
    private static let labs: [Int: String] = [8: "£1,870", 9: "£2,490", 10: "£2,140", 11: "£2,098"]

    private static func items51(english: Bool) -> [STBarItem] {
        let names = ["Dec", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov"]
        return (0..<12).map { (i: Int) -> STBarItem in
            STBarItem(month: english ? names[i] : "\(ms[i]) 月", value: vs[i], label: labs[ms[i]], on: ms[i] == 11, part: ms[i] == 11)
        }
    }

    /// 82 屏趋势卡的柱子：不写柱顶数，月份字只写数字，这个月斜纹。
    private static func itemsCard() -> [STBarItem] {
        (0..<12).map { (i: Int) -> STBarItem in
            STBarItem(month: "\(ms[i])", value: vs[i], label: nil, on: ms[i] == 11, part: ms[i] == 11)
        }
    }

    private static let unit = Double(2490)

    // MARK: 工具：把柱子画出来、从像素里读每根柱的顶和底

    private struct Bar { var top: CGFloat; var bottom: CGFloat; var height: CGFloat { bottom - top } }

    /// 每列的 min-content、带空格的一行宽、极窄空格写法的宽（有空格的月份才有）。
    static func monthWidths(_ items: [STBarItem]) -> (mins: [CGFloat], normal: [CGFloat], hair: [CGFloat?]) {
        let mins = items.map { (it: STBarItem) -> CGFloat in
            let v = it.label.map { STMeasure.width($0, STBars12.valType) } ?? 0
            return max(v, STMeasure.minContent(it.month, STBars12.smallType(it.on)))
        }
        let normal = items.map { STMeasure.width($0.month, STBars12.smallType($0.on)) }
        let hair = items.map { (it: STBarItem) -> CGFloat? in
            STBars12.hasMonthSpace(it) ? STBars12.hairWidth(it.month, on: it.on) : nil
        }
        return (mins, normal, hair)
    }

    /// 真视图的列宽：原样那一档放得下（英镑那套）= 带数的列被数撑宽；放不下（窄的图框 250 宽、越南盾）= 十二根一样宽（宽二，`STBars12ValueFit`）。
    static func columnWidths(_ items: [STBarItem], width: CGFloat) -> (widths: [CGFloat], hair: Bool) {
        let m = monthWidths(items)
        let orig = STBars12Metrics.monthMode(width: width, mins: m.mins, normalW: m.normal, hairW: m.hair, gap: 4)
        let monthMins = items.map { (it: STBarItem) -> CGFloat in STMeasure.minContent(it.month, STBars12.smallType(it.on)) }
        var lw: [[CGFloat?]] = [items.map { (it: STBarItem) -> CGFloat? in it.label.map { STMeasure.width($0, STBars12.valType) } }]
        for size in STBars12ValueFit.sizes {
            lw.append(items.map { (it: STBarItem) -> CGFloat? in it.label.map { STMeasure.width(STDayAmountFit.bare($0), .mono(size, bold: true, lh: 1)) } })
        }
        let total = orig.widths.reduce(0, +) + 4 * CGFloat(items.count - 1)
        let c = STBars12ValueFit.choose(width: width, gap: 4, monthMins: monthMins, labelWidths: lw, values: items.map(\.value), originalFits: total <= width + 0.01)
        guard c.equalColumns else { return orig }
        return STBars12Metrics.monthMode(width: width, mins: monthMins, normalW: m.normal, hairW: m.hair, gap: 4)
    }

    private static func columnLefts(_ items: [STBarItem], width: CGFloat) -> [CGFloat] {
        let ws = columnWidths(items, width: width).widths
        var x: CGFloat = 0
        return ws.map { (w: CGFloat) -> CGFloat in defer { x += w + 4 }; return x }
    }

    /// 白底上画 `STBars12`（宽 `width`、高 `height`），在每一列左边内 1 点（黑边里）那一条竖线上找最长的一段深色 = 柱。
    private static func bars(_ items: [STBarItem], width: CGFloat, height: CGFloat) -> [Bar]? {
        let view = STBars12(items: items, height: height)
            .frame(width: width, height: height)
            .background(Color.white)
            .environment(\.colorScheme, .light).environment(\.stEnglish, true)
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let cg = r.uiImage?.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        func dark(_ x: Int, _ y: Int) -> Bool { data[(y * w + x) * 4] < 60 }
        return columnLefts(items, width: width).map { (left: CGFloat) -> Bar in
            let x = min(w - 1, Int(((left + 1) * 2).rounded(.down)))
            var best = (start: 0, len: 0), cur = (start: 0, len: 0)
            for y in 0..<h {
                if dark(x, y) {
                    if cur.len == 0 { cur.start = y }
                    cur.len += 1
                    if cur.len > best.len { best = cur }
                } else { cur.len = 0 }
            }
            return Bar(top: CGFloat(best.start) / 2, bottom: CGFloat(best.start + best.len) / 2)
        }
    }

    // MARK: ① 纯算法

    @Test func planUsesOneRulerForTheWholeRow() {
        // 51 屏英文：柱顶数 8 高（块 12）、月份 8 高（块 13）、列高 150
        let plan = STBars12Metrics.plan(height: 150, pcts: [1, 0.5, 0],
                                        valHeights: [8, nil, nil], smallHeights: [8, 8, 8])
        #expect(plan.barMax == CGFloat(125))
        #expect(plan.baseline == CGFloat(137))
        #expect(plan.smallTop == plan.baseline + 5)
        #expect(plan.barHeight == [125, 62.5, 0])
        #expect(plan.barTop == [12, 74.5, 137])
        #expect(plan.valTop[0] == CGFloat(0))
        #expect(plan.valTop[1] == nil)
    }

    @Test func aWrappedMonthTakesTheExtraLineBelowAndMovesNothingElse() {
        // 「12 月」折两行：月份块 5 + 16 = 21。柱底线整排一起上移到 150 − 21，它的柱底和别的柱一样
        let one = STBars12Metrics.plan(height: 150, pcts: [0.8, 1], valHeights: [nil, 8], smallHeights: [8, 8])
        let two = STBars12Metrics.plan(height: 150, pcts: [0.8, 1], valHeights: [nil, 8], smallHeights: [16, 8])
        #expect(two.baseline == CGFloat(129))
        #expect(one.baseline == CGFloat(137))
        #expect(two.barTop[0] + two.barHeight[0] == two.baseline)
        #expect(two.barTop[1] + two.barHeight[1] == two.baseline)
        #expect(two.smallTop == two.baseline + 5)
    }

    @Test func noValuesMeansNoRoomReservedForThem() {
        let plan = STBars12Metrics.plan(height: 62, pcts: [1], valHeights: [nil], smallHeights: [8])
        #expect(plan.barMax == CGFloat(49))
    }

    @Test func pctIsRoundedToWholePercentLikeKitJS() {
        #expect(STBars12Metrics.pct(2490, max: 2490) == 1)
        #expect(STBars12Metrics.pct(1870, max: 2490) == 0.75)          // 75.1 → 75
        #expect(STBars12Metrics.pct(5, max: 0) == 0)
    }

    // MARK: ② 真视图（51 屏）

    private func check51(english: Bool, width: CGFloat) throws {
        let items = Self.items51(english: english)
        let bars = try #require(Self.bars(items, width: width, height: 150))
        #expect(bars.count == 12)
        let hMax = bars.map(\.height).max() ?? 0
        // 9 月（下标 9）最高
        #expect(bars[9].height == hMax, "9 月最高（\(bars.map(\.height))）")
        #expect(bars[9].height > bars[6].height && bars[9].height > bars[0].height, "9 月比 6 月、12 月高")
        // 各根高之比 = 值之比
        for (i, v) in Self.vs.enumerated() {
            let want = CGFloat(STBars12Metrics.pct(v, max: Self.unit)) * hMax
            #expect(abs(bars[i].height - want) <= 0.5, "第 \(i) 根：高 \(bars[i].height)、该是 \(want)")
        }
        // 所有柱底同一条线
        let base = bars[0].bottom
        for (i, b) in bars.enumerated() { #expect(abs(b.bottom - base) <= 0.5, "第 \(i) 根柱底 \(b.bottom) ≠ \(base)") }
    }

    @Test func the51ScreenEnglishNinthMonthIsTallestAndBottomsAlign() throws {
        try check51(english: true, width: 290)
    }

    @Test func the51ScreenChineseTwelveMonthStaysOnOneLineAndKeepsTheBaseline() throws {
        // 中文「12 月」在 ≈21.8 宽的列里一行放不下 ⇒ 整排「数字 月」收窄、一行；月份块只有一行高（5 + 8），柱底线 = 150 − 13 = 137
        let items = Self.items51(english: false)
        let m = Self.monthWidths(items)
        let w0 = STBars12Grid.widths(290, mins: m.mins, gap: 4)[0]
        #expect(m.normal[0] > w0, "前提：带空格的「12 月」在这一列放不下一行")
        let mode = Self.columnWidths(items, width: 290)
        #expect(mode.hair)
        #expect((m.hair[0] ?? 99) - mode.widths[0] <= 4 + 0.01, "收窄后最多每边溢出 2")
        try check51(english: false, width: 290)
        let bars = try #require(Self.bars(items, width: 290, height: 150))
        #expect(abs(bars[0].bottom - 137) <= 0.5, "月份只占一行：柱底线 137（原来折两行是 129）：\(bars[0].bottom)")
    }

    @Test func englishMonthsHaveNoSpaceAndNothingChanges() {
        let items = Self.items51(english: true)
        let m = Self.monthWidths(items)
        #expect(m.hair.allSatisfy { $0 == nil })
        let mode = STBars12Metrics.monthMode(width: 250, mins: m.mins, normalW: m.normal, hairW: m.hair, gap: 4)
        #expect(!mode.hair)
        #expect(mode.widths == STBars12Grid.widths(250, mins: m.mins, gap: 4))
    }

    @Test func aRowThatFitsOnOneLineIsLaidOutAsBefore() {
        // 402（图表盒里 ≈ 324 − 2 × 17）中文：每个「数字 月」都放得下一行 ⇒ 不收窄、列宽就是原来的
        let items = Self.items51(english: false)
        let m = Self.monthWidths(items)
        for w in [CGFloat(296), 310, 324] {
            let mode = STBars12Metrics.monthMode(width: w, mins: m.mins, normalW: m.normal, hairW: m.hair, gap: 4)
            let plain = STBars12Grid.widths(w, mins: m.mins, gap: 4)
            let fits = (0..<12).allSatisfy { m.normal[$0] <= plain[$0] + 0.01 }
            if fits { #expect(!mode.hair && mode.widths == plain, "宽 \(w)") }
        }
    }

    /// 一排里相邻两个月份字之间的空：列间距 + 两边各自留的余量（字比列窄 = 正、字比列宽 = 负）。
    private func gaps(_ ws: [CGFloat], _ textW: [CGFloat]) -> [CGFloat] {
        (0..<(ws.count - 1)).map { (i: Int) -> CGFloat in 4 + (ws[i] - textW[i]) / 2 + (ws[i + 1] - textW[i + 1]) / 2 }
    }

    @Test func threeTwoDigitMonthsNextToEachOtherNeverTouch() {
        // 3 月看的时候：4…12 月、1、2、3 月，10 / 11 / 12 月挨在中间，没有柱顶数；SE（图表盒 ≈ 309）上也要一行、不压字：
        // 每个字溢出列外每边 ≤ 2，相邻两个字之间 ≥ 1。再窄的盒子（250…330 扫一遍）同样。
        let ms = [4, 5, 6, 7, 8, 9, 10, 11, 12, 1, 2, 3]
        let items = ms.map { (m: Int) -> STBarItem in STBarItem(month: "\(m) 月", value: 100, on: m == 3) }
        let mm = Self.monthWidths(items)
        var sawHair = false
        for w in stride(from: 240.0, through: 330.0, by: 1.0) {
            let mode = STBars12Metrics.monthMode(width: CGFloat(w), mins: mm.mins, normalW: mm.normal, hairW: mm.hair, gap: 4)
            let textW = (0..<12).map { mode.hair ? (mm.hair[$0] ?? mm.normal[$0]) : mm.normal[$0] }
            if mode.hair {
                sawHair = true
                for i in 0..<12 {
                    #expect(textW[i] - mode.widths[i] <= 4 + 0.01, "宽 \(w) 第 \(i) 个字溢出超过每边 2：字 \(textW[i]) 列 \(mode.widths[i])")
                }
                for (i, g) in gaps(mode.widths, textW).enumerated() { #expect(g >= 1 - 0.01, "宽 \(w) 第 \(i)、\(i + 1) 两个字之间只有 \(g)") }
            } else {
                // 没换 = 每个字在自己那列里一行放得下
                for i in 0..<12 { #expect(textW[i] <= mode.widths[i] + 0.01, "宽 \(w) 第 \(i) 个字") }
            }
        }
        #expect(sawHair, "前提：这一段宽里有需要收窄的")
        // 真视图：SE 上 12 根柱的月份字一行（柱底线 = 150 − 13）
        let bars = Self.bars(items, width: 309, height: 150)
        #expect(bars != nil && abs((bars?.first?.bottom ?? 0) - 137) <= 0.5)
    }

    @Test func the51SeRowsAlsoNeverTouch() {
        // 51 屏：四根带数的 8–11 月列把别的列挤窄，「12 月」在 SE 上也是一行、不压字
        let items = Self.items51(english: false)
        let mm = Self.monthWidths(items)
        for w in stride(from: 240.0, through: 330.0, by: 1.0) {
            let mode = STBars12Metrics.monthMode(width: CGFloat(w), mins: mm.mins, normalW: mm.normal, hairW: mm.hair, gap: 4)
            let textW = (0..<12).map { mode.hair ? (mm.hair[$0] ?? mm.normal[$0]) : mm.normal[$0] }
            for i in 0..<12 { #expect(textW[i] - mode.widths[i] <= 4 + 0.01, "宽 \(w) 第 \(i)") }
            for g in gaps(mode.widths, textW) { #expect(g >= 1 - 0.01, "宽 \(w)") }
        }
    }

    @Test func theNarrowFormIsReallyNarrowerThanTheSpace() {
        // U+200A 在这个等宽字体里和空格一样宽（量出来 4.816 对 4.896），所以不用它：数字和「月」分两块、中间 1 点
        let t = STBars12.smallType(false)
        #expect(abs(STMeasure.width("12\u{200A}月", t) - STMeasure.width("12 月", t)) < 0.2, "前提：极窄空格在这个字体里不窄")
        #expect(STBars12.monthParts("12 月") == ["12", "月"])
        #expect(STBars12.hairWidth("12 月", on: false) < STMeasure.width("12 月", t) - 3)
        #expect(STBars12.hairWidth("1 月", on: true) < STMeasure.width("1 月", STBars12.smallType(true)) - 3)
    }

    @Test func the51ScreenOnANarrowerChartBoxToo() throws {
        try check51(english: true, width: 250)
    }

    // MARK: ② 真视图（82 屏趋势卡，62 高、没有柱顶数）

    @Test func theChatTrendCardUsesTheSameRuler() throws {
        let items = Self.itemsCard()
        let bars = try #require(Self.bars(items, width: 300, height: 62))
        let hMax = bars.map(\.height).max() ?? 0
        #expect(abs(hMax - (62 - 13)) <= 0.5, "满高 = 62 − 月份块 13：\(hMax)")
        #expect(bars[9].height == hMax)
        for (i, v) in Self.vs.enumerated() {
            let want = CGFloat(STBars12Metrics.pct(v, max: Self.unit)) * hMax
            #expect(abs(bars[i].height - want) <= 0.5, "第 \(i) 根：高 \(bars[i].height)、该是 \(want)")
        }
        let base = bars[0].bottom
        for b in bars { #expect(abs(b.bottom - base) <= 0.5) }
        // KeeperTrendBars 就是 62 高的 STBars12
        let viaCard = KeeperTrendBars(items: items)
        let direct = STBars12(items: items, height: 62)
        func png<V: View>(_ v: V) -> Data? {
            let r = ImageRenderer(content: v.frame(width: 300, height: 62).background(Color.white).environment(\.colorScheme, .light).environment(\.stEnglish, true))
            r.scale = 2
            return r.uiImage?.pngData()
        }
        #expect(png(viaCard) != nil && png(viaCard) == png(direct))
    }

    // MARK: ③ 点按

    /// 点按区由 `STBars12Metrics.tapFrames` 摆（`STBars12Grid` 用的就是它）：每列一块、摆满整列；点哪一列回调第几列（`column(atX:)`）。
    @Test func tapAreasCoverEachColumnAndNothingBetween() {
        let items = Self.items51(english: true)
        let mins = items.map { (it: STBarItem) -> CGFloat in
            max(it.label.map { STMeasure.width($0, STBars12.valType) } ?? 0, STMeasure.minContent(it.month, STBars12.smallType(it.on)))
        }
        let ws = STBars12Grid.widths(290, mins: mins, gap: 4)
        let frames = STBars12Metrics.tapFrames(widths: ws, gap: 4, height: 150)
        #expect(frames.count == 12)
        for (i, f) in frames.enumerated() {
            #expect(f.height == 150 && f.width == ws[i] && f.minY == 0)
            #expect(STBars12Metrics.column(atX: f.midX, widths: ws, gap: 4) == i)
            #expect(STBars12Metrics.column(atX: f.minX, widths: ws, gap: 4) == i)
            #expect(STBars12Metrics.column(atX: f.maxX - 0.01, widths: ws, gap: 4) == i)
            if i < 11 { #expect(STBars12Metrics.column(atX: f.maxX + 2, widths: ws, gap: 4) == nil, "列间的空不算") }
        }
        #expect(abs(frames[11].maxX - 290) < 0.001, "十二列加十一个空正好是整排的宽")
    }

    /// 辰补：没传 `onTap` 的柱图（聊天里的趋势卡 `KeeperTrendBars`）不接手指（透明点按区 `allowsHitTesting(false)`），点击穿过去给外面的卡；传了 `onTap` 的照旧接手指。
    @Test func barsWithoutOnTapDoNotTakeTheTouch() {
        let items = Self.items51(english: true)
        #expect(STBars12(items: items).tapEnabled == false)
        #expect(STBars12(items: items, onTap: { _ in }).tapEnabled == true)
    }
}
