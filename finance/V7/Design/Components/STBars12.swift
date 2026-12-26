//
//  STBars12.swift —— kit.js `bars12(items)` / kit.css `.bars12`（近 12 个月：一根柱一个月）
//
//  .bars12 { display: grid; grid-template-columns: repeat(12, 1fr); gap: 4px; height: 150px; align-items: end }
//  .bars12 .b { height: 100%; display: flex; flex-direction: column; justify-content: flex-end; align-items: center }
//  .bars12 .b i { display: block; width: 100%; background: #0C0C0E }          高 = round(v / max × 100)%（kit.js）
//  .bars12 .b.on i { background: --lime; border: 2px solid #0C0C0E }
//  .bars12 .b.part i { background: repeating-linear-gradient(135deg, --lime 0 4px, #FFFFFF 4px 7px); border: 2px solid #0C0C0E }
//  .bars12 .b small { margin-top: 5px; font: 400 8px/1 mono; color: #666 }   .b.on small { color: #0C0C0E; font-weight: 700 }
//  .bars12 .b .val { font: 700 8px/1 mono; margin-bottom: 4px; white-space: nowrap; color: #0C0C0E }   （只给几根柱写数）
//  图印在纸上（STChartBox 的纸白底），没有白天覆盖。
//  三处 CSS 自己算出来的效果（51 屏稿图实测，照抄）：
//   ① 1fr = minmax(auto, 1fr)：带 .val 的列（nowrap）至少有 .val 那么宽，其余列分剩下的 ⇒ 51 屏 8–11 月四列 ≈29.4、
//      其余八列 ≈21.8（不是 12 等分）。
//      （改了，不照抄「12 月」折两行）月份字永远一行：这一排里只要有一个「数字 月」在自己那列里一行放不下，整排的「数字 月」中间那个空格都收窄再量
//      （`STBars12Metrics.monthMode`）。收窄的写法：数字和「月」各一个 `Text`、中间留 1 点（`hairGap`）。⚠️ 原本要换成 U+200A（极窄空格），实测这个等宽字体里它和空格
//      一样宽（mono 8：空格 4.896、U+200A 4.816，U+2009 / 2006 / 2005 也一样），换了等于没换，所以改成分两块摆；
//      收窄了还放不下的，列宽先加到「字宽 − 3」，字居中、两边各溢出列外 ≤ 1.5（不超过 2），相邻两个月份字之间 ≥ 1（列间距 4 − 1.5 − 1.5 = 1）。
//      一行放得下的排法一个像素不变；英文「Dec」没有空格、不受影响。
//      读屏标签仍是原来带空格的字（两种写法的 `Text` 都不进读屏树，真正的读屏元素是叠在字上的一块透明件）。
//   ② （改了，不照抄）柱子高度整排一把尺。稿图里每一列各算各的：柱顶数 + 柱 + 月份加起来超过列高时 CSS 把柱子压短（flex-shrink），
//      于是带数的几根最高只有 83%、不带数的 91%，聊天里 62 高的趋势卡只有 79%，51 屏示例里最高的 9 月（£2,490）画得比 6 月、12 月还矮。
//      这是 CSS 的副作用、不是设计（所有者 / 总控 2026-12-17 定：不照抄）。新规矩：先量全排最高的「柱顶数块」maxVal（数高 + 4，整排没数 = 0）和
//      最高的「月份块」maxSmall（5 + 月份在本列宽上的高，「12 月」折两行就按两行），柱底线 baseline = 列高 − maxSmall，所有柱子底对齐在这条线上；
//      满高 barMax = 列高 − maxVal − maxSmall，每根 = pct × barMax（pct = round(v / max × 100) / 100，同 kit.js）；
//      月份字顶在 baseline + 5，柱顶数在各自柱顶上方 4。⇒ 各根高之比 = 值之比，最高的月份一定最高。
//   ③ 斜纹周期 7、荧光 4 白 3（不对称；Theme.swift 的 STStripes 是对称的，这里自己画），从柱子内边距盒左上角起算。
//

import SwiftUI

/// 一根柱（kit.js bars12 的 item：m / v / lab / on / part）。
struct STBarItem: Hashable, Sendable {
    /// 柱下的月份字（「12 月」「Dec」）
    var month: String
    /// 钱数（只比高低，不显示）
    var value: Double
    /// 柱顶写的数（「£2,490」）；nil = 不写
    var label: String?
    /// 这个月（荧光黄 + 黑边）
    var on: Bool = false
    /// 还没过完（斜纹）
    var part: Bool = false

    init(month: String, value: Double, label: String? = nil, on: Bool = false, part: Bool = false) {
        self.month = month; self.value = value; self.label = label; self.on = on; self.part = part
    }
}

struct STBars12: View {
    var items: [STBarItem]
    var height: CGFloat
    var onTap: ((Int) -> Void)?

    init(items: [STBarItem], height: CGFloat = 150, onTap: ((Int) -> Void)? = nil) {
        self.items = items; self.height = height; self.onTap = onTap
    }

    static let valType = STType.mono(8, bold: true, lh: 1)
    static func smallType(_ on: Bool) -> STType { .mono(8, bold: on, lh: 1) }

    var body: some View {
        let maxV = items.map(\.value).max() ?? 0
        STBars12Grid(gap: 4, pcts: items.map { (it: STBarItem) -> Double in STBars12Metrics.pct(it.value, max: maxV) },
                     values: items.map(\.value)) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                if let label = it.label {
                    valText(label).layoutValue(key: STBars12SlotKey.self, value: STBars12Slot(col: i, kind: .val))
                    // 位数多时（宽二）：去掉币种符号、整排一起缩的几个写法；哪个上场由 `STBars12Grid` 按列宽定，没选中的摆到屏外、读屏只念 `valRead` 那一块
                    ForEach(Array(STBars12ValueFit.sizes.enumerated()), id: \.offset) { k, size in
                        valAlt(STDayAmountFit.bare(label), size: size)
                            .layoutValue(key: STBars12SlotKey.self, value: STBars12Slot(col: i, kind: .valAlt, alt: k + 1))
                    }
                    valReadout(label).layoutValue(key: STBars12SlotKey.self, value: STBars12Slot(col: i, kind: .valRead))
                }
                bar(it).layoutValue(key: STBars12SlotKey.self, value: STBars12Slot(col: i, kind: .bar))
                smallText(it).layoutValue(key: STBars12SlotKey.self, value: STBars12Slot(col: i, kind: .small))
                if Self.hasMonthSpace(it) {
                    hairText(it).layoutValue(key: STBars12SlotKey.self, value: STBars12Slot(col: i, kind: .smallHair))
                    monthReadout(it).layoutValue(key: STBars12SlotKey.self, value: STBars12Slot(col: i, kind: .smallRead))
                }
                tapArea(i).layoutValue(key: STBars12SlotKey.self, value: STBars12Slot(col: i, kind: .tap))
                    .layoutValue(key: STBars12MinKey.self, value: minWidth(it))
                    .layoutValue(key: STBars12MonthMinKey.self, value: STMeasure.minContent(it.month, Self.smallType(it.on)))
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
    }

    /// 这一列的 min-content：柱顶数（有的话，CoreText 量的）和月份字里最长的一段取大的（原样那一档用；英镑一个像素不变）。
    private func minWidth(_ it: STBarItem) -> CGFloat {
        let v = it.label.map { STMeasure.width($0, Self.valType) } ?? 0
        return max(v, STMeasure.minContent(it.month, Self.smallType(it.on)))
    }

    private func valText(_ label: String) -> some View {
        Text(verbatim: label)
            .stType(Self.valType)
            .foregroundStyle(ST.Color.black)
            .lineLimit(1)
            .fixedSize()
            .accessibilityRepresentation { EmptyView() }
    }

    private func valAlt(_ text: String, size: CGFloat) -> some View {
        Text(verbatim: text)
            .stType(.mono(size, bold: true, lh: 1))
            .foregroundStyle(ST.Color.black)
            .lineLimit(1)
            .fixedSize()
            .accessibilityRepresentation { EmptyView() }
    }

    /// 读屏元素：叠在柱顶数真占的地方，标签 = 带币种的原句。
    private func valReadout(_ label: String) -> some View {
        Color.clear
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityAddTraits(.isStaticText)
    }

    /// 月份字是「数字 月」（中间有空格）：整排要不要收窄由 `STBars12Grid` 看列宽定。
    static func hasMonthSpace(_ it: STBarItem) -> Bool { it.month.contains(" ") }

    /// 收窄的写法里数字和「月」之间留的空（点）。
    static let hairGap: CGFloat = 1

    /// 「数字 月」按空格切成几块（收窄的写法一块一个 `Text`）。
    static func monthParts(_ month: String) -> [String] { month.split(separator: " ").map(String.init) }

    /// 收窄写法的一行宽（`STMeasure` 量的；真视图里 `HStack` 报的就是各块的宽加空）。
    static func hairWidth(_ month: String, on: Bool) -> CGFloat {
        let parts = monthParts(month)
        return parts.reduce(CGFloat(0)) { $0 + STMeasure.width($1, smallType(on)) } + hairGap * CGFloat(max(parts.count - 1, 0))
    }

    private func smallText(_ it: STBarItem) -> some View {
        let t = Text(verbatim: it.month)
            .stType(Self.smallType(it.on))
            .foregroundStyle(it.on ? ST.Color.black : ST.Color.hex(0x666666))
            .fixedSize(horizontal: false, vertical: true)
        return Group {
            if Self.hasMonthSpace(it) { t.accessibilityRepresentation { EmptyView() } } else { t }
        }
    }

    /// 收窄的那一支（一行、不折）：月份字按整排的决定二选一，没选中的摆到屏外。
    private func hairText(_ it: STBarItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Self.hairGap) {
            ForEach(Array(Self.monthParts(it.month).enumerated()), id: \.offset) { _, part in
                Text(verbatim: part).stType(Self.smallType(it.on)).lineLimit(1).fixedSize()
            }
        }
        .foregroundStyle(it.on ? ST.Color.black : ST.Color.hex(0x666666))
        .fixedSize()
        .accessibilityRepresentation { EmptyView() }
    }

    /// 读屏元素：叠在月份字真占的地方，标签 = 原来带空格的字。
    private func monthReadout(_ it: STBarItem) -> some View {
        Color.clear
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: it.month))
            .accessibilityAddTraits(.isStaticText)
    }

    /// 传了 `onTap` 才接手指（聊天里的趋势卡没传：点击穿过去给外面的卡）。
    var tapEnabled: Bool { onTap != nil }

    /// 摆满整列的透明点按区（放在这一列最上面）。
    private func tapArea(_ i: Int) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture { onTap?(i) }
            .allowsHitTesting(tapEnabled)
    }

    @ViewBuilder private func bar(_ it: STBarItem) -> some View {
        if it.part {
            STBars12Stripes().padding(2).stBorder(2, ST.Color.black)
        } else if it.on {
            ST.Color.lime.stBorder(2, ST.Color.black)
        } else {
            ST.Color.black
        }
    }
}

/// 斜纹：repeating-linear-gradient(135deg, --lime 0 4px, #FFFFFF 4px 7px) —— t = (x + y) / √2，t mod 7 < 4 是荧光黄。
struct STBars12Stripes: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(ST.Color.pureWhite))
            let s2 = CGFloat(2).squareRoot()
            let total = size.width + size.height
            var path = Path()
            var k: CGFloat = 0
            while 7 * k * s2 < total + 7 * s2 {
                let c0 = 7 * k * s2, c1 = (7 * k + 4) * s2     // x + y ∈ [c0, c1) 是荧光黄
                path.move(to: CGPoint(x: c0, y: 0))
                path.addLine(to: CGPoint(x: c1, y: 0))
                path.addLine(to: CGPoint(x: c1 - total, y: total))
                path.addLine(to: CGPoint(x: c0 - total, y: total))
                path.closeSubpath()
                k += 1
            }
            ctx.clip(to: Path(CGRect(origin: .zero, size: size)))
            ctx.fill(path, with: .color(ST.Color.lime))
        }
        .allowsHitTesting(false)
    }
}

struct STBars12MinKey: LayoutValueKey {
    static let defaultValue: CGFloat = 0
}

/// 只算月份字的 min-content（十二根一样宽的那档用，不带柱顶数）。
struct STBars12MonthMinKey: LayoutValueKey {
    static let defaultValue: CGFloat = 0
}

/// 一个子视图是「第几列的哪一样」。
struct STBars12Slot: Equatable {
    enum Kind: Equatable { case val, valAlt, valRead, bar, small, smallHair, smallRead, tap }
    var col: Int
    var kind: Kind
    /// `valAlt` 的第几个写法（1 起，对应 `STBars12ValueFit.sizes`）。
    var alt: Int = 0
}

struct STBars12SlotKey: LayoutValueKey {
    static let defaultValue = STBars12Slot(col: -1, kind: .tap)
}

/// 整排一把尺的纯算法（`STBars12Grid.placeSubviews` 量出各块的高之后交给它；单测直接喂数）。
/// 坐标以这一排的左上角为原点。
enum STBars12Metrics {
    static let valGap: CGFloat = 4      // .val { margin-bottom: 4px }
    static let smallGap: CGFloat = 5    // small { margin-top: 5px }

    struct Plan: Equatable {
        /// 柱底线（所有柱子的底）
        var baseline: CGFloat
        /// 满高（pct = 1 的柱）
        var barMax: CGFloat
        /// 每列：柱的顶 y、高
        var barTop: [CGFloat]
        var barHeight: [CGFloat]
        /// 每列：柱顶数的顶 y（没有数 = nil）
        var valTop: [CGFloat?]
        /// 月份字的顶 y（每列都一样：baseline + 5）
        var smallTop: CGFloat
    }

    /// 每列的点按区：左右就是这一列，上下摆满整列（列与列之间的空 `gap` 不属于任何一列）。`STBars12Grid` 摆点按区就用它。
    static func tapFrames(widths: [CGFloat], gap: CGFloat, height: CGFloat) -> [CGRect] {
        var x: CGFloat = 0
        return widths.map { (w: CGFloat) -> CGRect in
            defer { x += w + gap }
            return CGRect(x: x, y: 0, width: w, height: height)
        }
    }

    /// 点在横坐标 `x`（这一排的左边为 0）落在第几列；落在列间的空里 = nil。
    static func column(atX x: CGFloat, widths: [CGFloat], gap: CGFloat) -> Int? {
        tapFrames(widths: widths, gap: gap, height: 1).firstIndex { $0.minX <= x && x < $0.maxX }
    }

    /// 一格月份字放不下一行时，字最多比列宽多出的（两边加起来）：每边 1.5，列间距 4 − 1.5 − 1.5 = 1，相邻两个字之间至少留 1。
    static let monthOverflow: CGFloat = 3

    /// 月份字怎么排（整排一起定）：先按各列自己的 min-content 分列宽；只要有一个「数字 月」（有极窄空格那一支）在自己那列里一行放不下
    /// （`normalW[i]` = 带空格的一行宽），整排换收窄写法（`hairW[i]`，没有空格的月份 = nil）；换了之后列宽先加到「字宽 − `monthOverflow`」再分
    /// （放得下的列不动），字居中、放不下的两边各溢出列外 ≤ 1.5。返回列宽和是否换了收窄写法。
    static func monthMode(width W: CGFloat, mins: [CGFloat], normalW: [CGFloat], hairW: [CGFloat?], gap: CGFloat) -> (widths: [CGFloat], hair: Bool) {
        let ws = STBars12Grid.widths(W, mins: mins, gap: gap)
        let n = mins.count
        let wraps = (0..<n).contains { (i: Int) -> Bool in hairW[i] != nil && normalW[i] > ws[i] + 0.01 }
        guard wraps else { return (ws, false) }
        let mins2 = (0..<n).map { (i: Int) -> CGFloat in hairW[i].map { max(mins[i], $0 - monthOverflow) } ?? mins[i] }
        return (STBars12Grid.widths(W, mins: mins2, gap: gap), true)
    }

    /// kit.js：高 = round(v / max × 100)%。
    static func pct(_ v: Double, max m: Double) -> Double {
        m > 0 ? (v / m * 100).rounded() / 100 : 0
    }

    /// `valHeights[i]` = 第 i 列柱顶数的字高（nil = 这一列不写数）；`smallHeights[i]` = 月份字在本列宽上的高（折行算几行）。
    static func plan(height H: CGFloat, pcts: [Double], valHeights: [CGFloat?], smallHeights: [CGFloat], tierOffsets: [CGFloat]? = nil) -> Plan {
        let n = pcts.count
        let offs = tierOffsets ?? Array(repeating: 0, count: n)
        let maxVal = zip(valHeights, offs).reduce(CGFloat(0)) { (m: CGFloat, e: (CGFloat?, CGFloat)) -> CGFloat in e.0.map { max(m, $0 + valGap + e.1) } ?? m }
        let maxSmall = smallHeights.reduce(CGFloat(0)) { max($0, smallGap + $1) }
        let baseline = H - maxSmall
        let barMax = max(0, H - maxVal - maxSmall)
        var tops: [CGFloat] = [], heights: [CGFloat] = [], vals: [CGFloat?] = []
        for i in 0..<n {
            let h = CGFloat(pcts[i]) * barMax
            heights.append(h)
            tops.append(baseline - h)
            vals.append(valHeights[i].map { baseline - h - valGap - $0 - offs[i] })
        }
        return Plan(baseline: baseline, barMax: barMax, barTop: tops, barHeight: heights, valTop: vals, smallTop: baseline + smallGap)
    }
}

/// 柱顶数放不下时的排法（宽二；`STBars12Grid` 在 `placeSubviews` 里按列宽量出各写法的宽、交给它；纯函数，单测直接喂数）。
/// ① 原样（带符号、8 号、CSS 列宽：带数的列至少有数那么宽）：各列最小宽之和放得下 = 一个像素不变（英镑那套）；
/// ② 放不下：12 根柱子一样宽，柱顶数去掉币种符号（图的标题行已经写着币种），整排一起缩（8 → 7，不小于 7；题 594 A，设计的条件）；
/// ③ 缩到 7 还有相邻两个数叠在一起：错开高低（隔一个抬高一层）；还不行 ④ 只留最近、最高、最低三个里放得下的（先留最近那个）。
/// 数永远写全，数的左右不出这一排（最右那个贴着右边，不压到卡边）。
enum STBars12ValueFit {
    /// 去符号之后各写法的字号（`valAlt` 的 alt = 下标 + 1）。
    static let sizes: [CGFloat] = [8, 7]
    /// 同一层上两个数之间至少留的空。
    static let minBetween: CGFloat = 1
    /// 原样那一档最宽放几点宽的数（8 号粗等宽，7 个字 = 33.6，留一点余量）。
    static let maxOriginalLabel: CGFloat = 36

    struct Choice: Equatable {
        /// true = 12 根一样宽（去符号写法）；false = 原样。
        var equalColumns: Bool
        /// 0 = 带符号的原写法；1… = `sizes[alt - 1]` 的去符号写法。
        var alt: Int
        /// 每列所在的层（0 = 贴着柱顶，1 = 抬高一层）。
        var tiers: [Int]
        /// 每列的数要不要画（没有数的列 = false）。
        var show: [Bool]
    }

    /// 一个数在整排里的位置（左缘）：居中，但不出 [0, W]。
    static func left(center: CGFloat, width w: CGFloat, total W: CGFloat) -> CGFloat {
        max(0, min(center - w / 2, W - w))
    }

    /// 这一组（已选的列）在这个写法 / 分层下放不放得下：同一层上相邻两个数之间 ≥ `minBetween`。
    static func feasible(cols: [Int], widths: [CGFloat], centers: [CGFloat], tiers: [Int], total W: CGFloat) -> Bool {
        for t in 0...1 {
            var lastRight: CGFloat?
            for c in cols where tiers[c] == t {
                if widths[c] > W + 0.01 { return false }
                let l = left(center: centers[c], width: widths[c], total: W)
                if let r = lastRight, l < r + minBetween - 0.01 { return false }
                lastRight = l + widths[c]
            }
        }
        return true
    }

    /// 12 根一样宽的写法下每个数的位置（宽二）：横向居中、不出 [0, W]；竖向先放在「自己压到的那几列里最高的柱」上面（数比列宽，会伸到邻居的柱子上方，不许盖住柱子），
    /// 再和已经摆好的数比：横竖都挨着（空 < `minBetween`）就整个抬到那个数上面。从左往右摆。
    /// `barTops[c]` = 第 c 根柱顶的 y（小 = 高）；返回每个要画的数的（左缘，顶 y）；不画的 = nil。
    static func place(xs: [CGFloat], ws: [CGFloat], barTops: [CGFloat], widths: [CGFloat], heights: [CGFloat], show: [Bool],
                      total W: CGFloat, valGap: CGFloat) -> [(left: CGFloat, top: CGFloat)?] {
        let n = xs.count
        var out = [(left: CGFloat, top: CGFloat)?](repeating: nil, count: n)
        for i in 0..<n where show[i] {
            let l = left(center: xs[i] + ws[i] / 2, width: widths[i], total: W)
            let r = l + widths[i]
            var floorTop = barTops[i]
            for c in 0..<n where xs[c] < r - 0.01 && xs[c] + ws[c] > l + 0.01 { floorTop = min(floorTop, barTops[c]) }
            var top = floorTop - valGap - heights[i]
            var moved = true
            while moved {
                moved = false
                for j in 0..<i {
                    guard let o = out[j] else { continue }
                    let ow = widths[j], oh = heights[j]
                    let xOverlap = l < o.left + ow + minBetween && o.left < r + minBetween
                    let yOverlap = top < o.top + oh + 1 && o.top < top + heights[i] + 1
                    if xOverlap && yOverlap { top = o.top - 1 - heights[i]; moved = true }
                }
            }
            out[i] = (l, top)
        }
        return out
    }

    /// `labelWidths[alt][col]`：alt 0 = 原写法、1… = `sizes`（该列没有数 = nil）；`values` 只在第 ④ 步挑最高 / 最低用。
    /// `originalFits`：原样那一档排下来（包括月份字放不下列宽时整排换收窄写法、列宽再加到「字宽 − 3」）总宽放不放得进 W；nil = 只看各列最小宽之和。
    static func choose(width W: CGFloat, gap: CGFloat, monthMins: [CGFloat], labelWidths: [[CGFloat?]], values: [Double], originalFits: Bool? = nil) -> Choice {
        let n = monthMins.count
        let labelled = (0..<n).filter { (i: Int) -> Bool in labelWidths.first?[i] != nil }
        let zero = Array(repeating: 0, count: n)
        let showAll = (0..<n).map { (i: Int) -> Bool in labelWidths.first?[i] != nil }
        let original = Choice(equalColumns: false, alt: 0, tiers: zero, show: showAll)
        guard n > 0, W > 1 else { return original }
        let mins = (0..<n).map { (i: Int) -> CGFloat in max(monthMins[i], labelWidths.first?[i] ?? 0) }
        // 原样那一档只给「数不比 7 个字宽」的（英镑 £2,490、£12,345 都在内）：更长的数会把带数的几根撑得比别的粗好几倍，十二根不一样宽（韩元 / 越南盾）
        let labelsShort = labelWidths.first.map { (row: [CGFloat?]) -> Bool in row.allSatisfy { ($0 ?? 0) <= maxOriginalLabel } } ?? true
        if labelsShort, originalFits ?? (mins.reduce(0, +) + gap * CGFloat(n - 1) <= W + 0.01) { return original }
        // 12 根一样宽（带数的列不再被数撑宽）
        let ws = STBars12Grid.widths(W, mins: monthMins, gap: gap)
        var centers: [CGFloat] = []
        var x: CGFloat = 0
        for w in ws { centers.append(x + w / 2); x += w + gap }
        func widths(_ alt: Int) -> [CGFloat] { (0..<n).map { labelWidths[alt][$0] ?? 0 } }
        for stagger in [false, true] {
            let tiers = (0..<n).map { (i: Int) -> Int in stagger ? (labelled.firstIndex(of: i).map { $0 % 2 } ?? 0) : 0 }
            for alt in 1..<labelWidths.count where feasible(cols: labelled, widths: widths(alt), centers: centers, tiers: tiers, total: W) {
                return Choice(equalColumns: true, alt: alt, tiers: tiers, show: showAll)
            }
        }
        // 只留最近、最高、最低里放得下的
        let last = labelled.last
        let hi = labelled.max { values[$0] < values[$1] }
        let lo = labelled.min { values[$0] < values[$1] }
        let alt = labelWidths.count - 1
        var keep: [Int] = []
        for c in [last, hi, lo].compactMap({ $0 }) where !keep.contains(c) {
            let trial = (keep + [c]).sorted()
            if feasible(cols: trial, widths: widths(alt), centers: centers, tiers: zero, total: W) { keep = trial }
        }
        return Choice(equalColumns: true, alt: alt, tiers: zero, show: (0..<n).map { keep.contains($0) })
    }
}

/// repeat(N, 1fr) + gap：每列底 = 自己的 min-content；fr = 剩余 / 列数，min-content 比 fr 大的列钉死在 min-content、
/// 其余列重新分（CSS Grid §12.7.1「find the size of an fr」）。子视图按 `STBars12Slot` 认列、认是哪一样：每列有（柱顶数）、柱、月份、点按区；
/// 摆的时候整排一起算（`STBars12Metrics`）。
struct STBars12Grid: Layout {
    private static let offscreen: CGFloat = 50_000
    var gap: CGFloat
    /// 每列的 pct（0…1）
    var pcts: [Double]
    /// 每列的钱数（只在柱顶数放不下、要挑「最高 / 最低」时用）
    var values: [Double] = []

    /// 每列的 min-content（取这一列各子视图上标的最大值）。
    private func mins(_ subviews: Subviews) -> [CGFloat] {
        var out = Array(repeating: CGFloat(0), count: pcts.count)
        for sv in subviews {
            let c = sv[STBars12SlotKey.self].col
            if out.indices.contains(c) { out[c] = max(out[c], sv[STBars12MinKey.self]) }
        }
        return out
    }

    /// 每列只算月份字的 min-content。
    private func monthMinWidths(_ subviews: Subviews) -> [CGFloat] {
        var out = Array(repeating: CGFloat(0), count: pcts.count)
        for sv in subviews {
            let c = sv[STBars12SlotKey.self].col
            if out.indices.contains(c) { out[c] = max(out[c], sv[STBars12MonthMinKey.self]) }
        }
        return out
    }

    func widths(_ W: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        Self.widths(W, mins: mins(subviews), gap: gap)
    }

    static func widths(_ W: CGFloat, mins: [CGFloat], gap: CGFloat) -> [CGFloat] {
        let n = mins.count
        guard n > 0 else { return [] }
        let avail = W - gap * CGFloat(n - 1)
        var fixed = Array(repeating: false, count: n)
        var fr: CGFloat = avail / CGFloat(n)
        for _ in 0...n {
            let fixedSum = (0..<n).reduce(CGFloat(0)) { $0 + (fixed[$1] ? mins[$1] : 0) }
            let flexCount = fixed.filter { !$0 }.count
            guard flexCount > 0 else { break }
            fr = (avail - fixedSum) / CGFloat(flexCount)
            var changed = false
            for i in 0..<n where !fixed[i] && mins[i] > fr { fixed[i] = true; changed = true }
            if !changed { break }
        }
        return (0..<n).map { fixed[$0] ? mins[$0] : fr }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ms = mins(subviews)
        let W = proposal.width ?? (ms.reduce(0, +) + gap * CGFloat(max(0, ms.count - 1)))
        return CGSize(width: W, height: proposal.height ?? 150)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let n = pcts.count
        guard n > 0 else { return }

        var vals = [LayoutSubview?](repeating: nil, count: n), bars = vals, smalls = vals, hairs = vals, reads = vals, taps = vals, valReads = vals
        var valAlts = Array(repeating: [LayoutSubview?](repeating: nil, count: n), count: STBars12ValueFit.sizes.count + 1)
        for sv in subviews {
            let slot = sv[STBars12SlotKey.self]
            guard slot.col >= 0, slot.col < n else { continue }
            switch slot.kind {
            case .valAlt: if valAlts.indices.contains(slot.alt) { valAlts[slot.alt][slot.col] = sv }
            case .valRead: valReads[slot.col] = sv
            case .val: vals[slot.col] = sv; valAlts[0][slot.col] = sv
            case .bar: bars[slot.col] = sv
            case .small: smalls[slot.col] = sv
            case .smallHair: hairs[slot.col] = sv
            case .smallRead: reads[slot.col] = sv
            case .tap: taps[slot.col] = sv
            }
        }

        // 柱顶数：原写法放得下 = 不动；放不下 = 12 根一样宽 + 去符号整排缩 / 错层 / 只留几个（见 `STBars12ValueFit`）。
        let monthMins = monthMinWidths(subviews)
        let labelWidths: [[CGFloat?]] = valAlts.map { (row: [LayoutSubview?]) -> [CGFloat?] in row.map { (sv: LayoutSubview?) -> CGFloat? in sv?.sizeThatFits(.unspecified).width } }
        // 月份字：整排一起定要不要收窄（见 `STBars12Metrics.monthMode`）；原样那一档排下来的总宽也算进「放不放得下」（SE 韩元：各列最小宽加起来放得下，可月份字被压得挤在一起、收窄后又把整排撑出去）。
        let normalW = (0..<n).map { smalls[$0]?.sizeThatFits(.unspecified).width ?? 0 }
        let hairW = (0..<n).map { hairs[$0]?.sizeThatFits(.unspecified).width }
        let origMins = mins(subviews)
        let origMode = STBars12Metrics.monthMode(width: bounds.width, mins: origMins, normalW: normalW, hairW: hairW, gap: gap)
        let origTotal = origMode.widths.reduce(0, +) + gap * CGFloat(max(0, n - 1))
        let valChoice = STBars12ValueFit.choose(width: bounds.width, gap: gap, monthMins: monthMins, labelWidths: labelWidths,
                                                values: values.count == n ? values : Array(repeating: 0, count: n),
                                                originalFits: origTotal <= bounds.width + 0.01)
        let useMins: [CGFloat] = valChoice.equalColumns ? monthMins : origMins
        let mode = STBars12Metrics.monthMode(width: bounds.width, mins: useMins, normalW: normalW, hairW: hairW, gap: gap)
        let ws = mode.widths
        var xs: [CGFloat] = []
        var x = bounds.minX
        for w in ws { xs.append(x); x += w + gap }

        // small 的盒子：一行放得下 = 收缩包裹、居中；放不下 = 占满列宽、字左对齐折行（CSS shrink-to-fit）。收窄的一排：一行、居中（可以比列宽多出 ≤ 3）。
        var smallSizes: [CGSize] = [], wraps: [Bool] = [], valSizes: [CGSize?] = []
        for i in 0..<n {
            if mode.hair, let h = hairs[i] {
                wraps.append(false)
                smallSizes.append(h.sizeThatFits(.unspecified))
            } else {
                let ideal = smalls[i]?.sizeThatFits(.unspecified) ?? .zero
                let wrap = ideal.width > ws[i] + 0.01
                wraps.append(wrap)
                smallSizes.append(wrap ? (smalls[i]?.sizeThatFits(ProposedViewSize(width: ws[i], height: nil)) ?? .zero) : ideal)
            }
            valSizes.append(valAlts[valChoice.alt][i]?.sizeThatFits(.unspecified))
        }
        // 抬高一层的数要比本层高一个数高 + 1（错开）
        let tierOffsets = (0..<n).map { (i: Int) -> CGFloat in valChoice.tiers[i] == 1 ? (valSizes[i]?.height ?? 0) + 1 : 0 }
        let plan = STBars12Metrics.plan(height: bounds.height, pcts: pcts,
                                        valHeights: (0..<n).map { (i: Int) -> CGFloat? in valChoice.show[i] ? valSizes[i]?.height : nil },
                                        smallHeights: smallSizes.map(\.height), tierOffsets: tierOffsets)
        // 12 根一样宽时数比列宽：摆在压到的那几列里最高的柱上面，互相抬开（`STBars12ValueFit.place`）；原样那一档不动
        let spots: [(left: CGFloat, top: CGFloat)?]? = valChoice.equalColumns
            ? STBars12ValueFit.place(xs: xs.map { $0 - bounds.minX }, ws: ws, barTops: plan.barTop,
                                     widths: (0..<n).map { valSizes[$0]?.width ?? 0 }, heights: (0..<n).map { valSizes[$0]?.height ?? 0 },
                                     show: valChoice.show, total: bounds.width, valGap: STBars12Metrics.valGap)
            : nil

        let tapRects = STBars12Metrics.tapFrames(widths: ws, gap: gap, height: bounds.height)
        for i in 0..<n {
            bars[i]?.place(at: CGPoint(x: xs[i], y: bounds.minY + plan.barTop[i]), anchor: .topLeading,
                           proposal: ProposedViewSize(width: ws[i], height: plan.barHeight[i]))
            let away = CGPoint(x: bounds.minX - Self.offscreen, y: bounds.minY)
            if let vs = valSizes[i] {
                // 没有选中的写法摆到屏外；选中的写法：居中、不出这一排；读屏块叠在数真占的地方（没画的数也念，放在柱顶）
                var spot = CGPoint(x: bounds.minX + STBars12ValueFit.left(center: xs[i] + ws[i] / 2 - bounds.minX, width: vs.width, total: bounds.width),
                                   y: bounds.minY + (plan.valTop[i] ?? plan.barTop[i] - vs.height))
                if let sp = spots?[i] { spot = CGPoint(x: bounds.minX + sp.left, y: bounds.minY + sp.top) }
                if !valChoice.show[i] { spot.y = bounds.minY + plan.barTop[i] - STBars12Metrics.valGap - vs.height }
                for alt in valAlts.indices {
                    guard let sv = valAlts[alt][i] else { continue }
                    sv.place(at: alt == valChoice.alt && valChoice.show[i] ? spot : away, anchor: .topLeading, proposal: ProposedViewSize(vs))
                }
                valReads[i]?.place(at: spot, anchor: .topLeading, proposal: ProposedViewSize(vs))
            }
            let sx = wraps[i] ? xs[i] : xs[i] + ws[i] / 2 - smallSizes[i].width / 2
            let spot = CGPoint(x: sx, y: bounds.minY + plan.smallTop)
            let spotProposal = ProposedViewSize(width: wraps[i] ? ws[i] : smallSizes[i].width, height: smallSizes[i].height)
            let onHair = mode.hair && hairs[i] != nil
            smalls[i]?.place(at: onHair ? away : spot, anchor: .topLeading, proposal: spotProposal)
            hairs[i]?.place(at: onHair ? spot : away, anchor: .topLeading, proposal: spotProposal)
            reads[i]?.place(at: spot, anchor: .topLeading, proposal: ProposedViewSize(smallSizes[i]))
            if let t = taps[i] {
                let f = tapRects[i]
                t.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), anchor: .topLeading,
                        proposal: ProposedViewSize(width: f.width, height: f.height))
            }
        }
    }
}
