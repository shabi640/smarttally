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
//      其余八列 ≈21.8（不是 12 等分）；12 月那列的「12 月」放不下折成两行（左对齐、盒子占满列宽）。
//   ② 柱子是 flex 子项、flex-shrink 默认 1：val + 柱 + small 加起来超过 150 时柱子被压短（字不压）⇒ 最高那根 = 150 − 字。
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
    var onTap: ((Int) -> Void)?

    init(items: [STBarItem], onTap: ((Int) -> Void)? = nil) {
        self.items = items; self.onTap = onTap
    }

    private static let valType = STType.mono(8, bold: true, lh: 1)
    private static func smallType(_ on: Bool) -> STType { .mono(8, bold: on, lh: 1) }

    var body: some View {
        let maxV = items.map(\.value).max() ?? 0
        STBars12Grid(gap: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                column(it, pct: maxV > 0 ? (it.value / maxV * 100).rounded() / 100 : 0)
                    .contentShape(Rectangle())
                    .onTapGesture { onTap?(i) }
                    .layoutValue(key: STBars12MinKey.self, value: minWidth(it))
            }
        }
        .frame(height: 150)
        .frame(maxWidth: .infinity)
    }

    private func minWidth(_ it: STBarItem) -> CGFloat {
        let v = it.label.map { STMeasure.width($0, Self.valType) } ?? 0
        return max(v, STMeasure.minContent(it.month, Self.smallType(it.on)))
    }

    @ViewBuilder private func column(_ it: STBarItem, pct: Double) -> some View {
        STBars12Column(hasVal: it.label != nil, pct: pct) {
            if let label = it.label {
                Text(verbatim: label)
                    .stType(Self.valType)
                    .foregroundStyle(ST.Color.black)
                    .lineLimit(1)
                    .fixedSize()
            }
            bar(it)
            Text(verbatim: it.month)
                .stType(Self.smallType(it.on))
                .foregroundStyle(it.on ? ST.Color.black : ST.Color.hex(0x666666))
                .fixedSize(horizontal: false, vertical: true)
        }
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

/// repeat(N, 1fr) + gap：每列底 = 自己的 min-content；fr = 剩余 / 列数，min-content 比 fr 大的列钉死在 min-content、
/// 其余列重新分（CSS Grid §12.7.1「find the size of an fr」）。子视图按算出的列宽、整高摆放。
struct STBars12Grid: Layout {
    var gap: CGFloat

    func widths(_ W: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        let mins = subviews.map { $0[STBars12MinKey.self] }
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
        let W = proposal.width ?? (subviews.reduce(0) { $0 + $1[STBars12MinKey.self] } + gap * CGFloat(max(0, subviews.count - 1)))
        return CGSize(width: W, height: proposal.height ?? 150)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ws = widths(bounds.width, subviews)
        var x = bounds.minX
        for (i, sv) in subviews.enumerated() {
            sv.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                     proposal: ProposedViewSize(width: ws[i], height: bounds.height))
            x += ws[i] + gap
        }
    }
}

/// 一列（.b）：从下往上 small（margin-top 5）→ 柱 → val（margin-bottom 4）。柱高 = pct × 列高；
/// 三样加起来超出列高时只压柱子（flex-shrink：字的 min-content 压不动）。
/// small 的盒子：一行放得下 = 收缩包裹、居中；放不下 = 占满列宽、字左对齐折行（CSS shrink-to-fit）。
struct STBars12Column: Layout {
    var hasVal: Bool
    var pct: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 20, height: proposal.height ?? 150)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let W = bounds.width, H = bounds.height
        let valV: LayoutSubview? = hasVal ? subviews[0] : nil
        let barV = subviews[hasVal ? 1 : 0]
        let smallV = subviews[hasVal ? 2 : 1]

        let smallIdeal = smallV.sizeThatFits(.unspecified)
        let wraps = smallIdeal.width > W + 0.01
        let smallSize = wraps ? smallV.sizeThatFits(ProposedViewSize(width: W, height: nil)) : smallIdeal
        let valSize = valV?.sizeThatFits(.unspecified) ?? .zero
        let valBlock = valV == nil ? 0 : valSize.height + 4
        let smallBlock = 5 + smallSize.height
        var barH = CGFloat(pct) * H
        if valBlock + barH + smallBlock > H { barH = max(0, H - valBlock - smallBlock) }

        let smallY = bounds.maxY - smallSize.height
        let smallX = wraps ? bounds.minX : bounds.midX - smallSize.width / 2
        smallV.place(at: CGPoint(x: smallX, y: smallY), anchor: .topLeading,
                     proposal: ProposedViewSize(width: wraps ? W : smallSize.width, height: smallSize.height))
        let barY = smallY - 5 - barH
        barV.place(at: CGPoint(x: bounds.minX, y: barY), anchor: .topLeading, proposal: ProposedViewSize(width: W, height: barH))
        if let valV {
            valV.place(at: CGPoint(x: bounds.midX - valSize.width / 2, y: barY - 4 - valSize.height), anchor: .topLeading,
                       proposal: ProposedViewSize(valSize))
        }
    }
}
