//
//  STDrawers.swift —— kit.css `.drawers`（账本页的三格抽屉：近 12 个月 / 鞋盒 · 报税 / 保修柜）
//
//  .drawers { display: grid; grid-template-columns: repeat(3, 1fr); gap: 6px; margin-top: 12px }
//  .drawers > div { background: var(--panel); border: 2px solid var(--line); padding: 8px 10px }
//  .drawers b { display: block; font: 900 12px/1.2 var(--font); letter-spacing: .06em }
//  .drawers small { display: block; margin-top: 3px; font: 400 9px/1.3 var(--font-mono); color: var(--ink-2);
//                   white-space: nowrap; overflow: hidden }
//  .drawers b::after { content: " ›"; color: var(--lime-text) }
//  [data-theme="light"] .drawers > div { background: #FFFFFF; border-color: var(--black) }
//  英文：html[lang="en"] .drawers b { font-size: 11px; letter-spacing: 0 }（816 行）
//        html[lang="en"] .drawers b { font-size: 10px }（840 行，后写的赢 ⇒ 10px、字距 0）
//        html[lang="en"] .drawers > div { padding: 8px 7px }
//  grid 默认 stretch：三格一样高。small 不折行、超出直接裁（overflow 在 small 自己身上 ⇒ 裁在内容宽）。
//
//  ⚠️ 1fr = minmax(auto, 1fr)：格子（div，overflow 可见）的最小宽 = min-content，里面不折行的 small 整行都算进去
//     ⇒ 小字比均分宽长的那格不收窄，别的格子分剩下的；都放不下就整体溢出容器（63-ledger-period 实测三格 115 / 99 / 113，
//     合计 339 > 324，第三格右缘 355 正好顶到竖栏 356）。标题在自己那格里照常折行（「鞋盒 · 报税 ›」的 › 掉到第二行）。
//     这里照 CSS 的「求 1fr 大小」做：min-content 比均分宽大的格子冻结在 min-content，剩下的再均分，直到不再变。
//

import SwiftUI

/// 一格抽屉：粗字标题（后面自动跟荧光黄「 ›」）+ 一行小字。
struct STDrawerItem {
    var title: String
    var small: String
    var action: () -> Void

    init(_ title: String, small: String, action: @escaping () -> Void = {}) {
        self.title = title; self.small = small; self.action = action
    }
}

struct STDrawers: View {
    let items: [STDrawerItem]

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    init(items: [STDrawerItem]) {
        self.items = items
    }

    var body: some View {
        STDrawersGrid(spacing: 6) {
            ForEach(items.indices, id: \.self) { i in
                cell(items[i])
                    .layoutValue(key: STDrawerMinWidthKey.self, value: minContent(items[i]))
            }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 12)
    }

    private var titleType: STType { STType.sans(.black, en ? 10 : 12, lh: 1.2, em: en ? 0 : 0.06) }
    private static let smallType = STType.mono(9, lh: 1.3)

    /// 这一格的 min-content（border-box）：max(标题里最长的不可断一段, 不折行的 small) + 左右 padding + 2 × 2 边。
    /// 可断处：空格（「 ›」前有空格 ⇒ › 自成一段）、汉字逐字可断。
    private func minContent(_ it: STDrawerItem) -> CGFloat {
        let t = titleType
        var widest = STCSSText.width("›", t)
        for word in it.title.split(separator: " ") {
            if word.unicodeScalars.contains(where: { STVerticalText.isUpright($0) }) {
                for ch in word { widest = max(widest, STCSSText.width(String(ch), t)) }
            } else {
                widest = max(widest, STCSSText.width(String(word), t))
            }
        }
        let small = STCSSText.width(it.small, Self.smallType)
        return max(widest, small) + (en ? 7 : 10) * 2 + 4
    }

    private func cell(_ it: STDrawerItem) -> some View {
        let light = scheme == .light
        let padH: CGFloat = en ? 7 : 10
        let b = titleType
        return Button(action: it.action) {
            VStack(alignment: .leading, spacing: 3) {
                STDrawerTitle(title: it.title, type: b)
                Text(verbatim: it.small)
                    .stType(Self.smallType)
                    .foregroundStyle(ST.Color.ink2)
                    .fixedSize()
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .clipped()
            }
            .padding(.vertical, 8 + 2)
            .padding(.horizontal, padH + 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(light ? ST.Color.pureWhite : ST.Color.panel)
            .stBorder(2, light ? ST.Color.black : ST.Color.line)
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
    }

}

/// 标题 + `b::after { content: " ›"; color: var(--lime-text) }`，按 Chrome 的贪心折行一行一行排：
/// SwiftUI 的 Text 折行会避免末行只剩一小段（把「报税」「Tax」推到第二行陪「›」），稿图（Chrome）不这样 ——
/// 「鞋盒 · 报税」70.5 ≤ 75 放得下就放，「›」单独掉到第二行。可断处：空格（行尾空格不占宽）、汉字逐字。
struct STDrawerTitle: View {
    let title: String
    let type: STType

    var body: some View {
        GeometryReader { geo in
            let lines = Self.lines(title + " ›", type, geo.size.width)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(lines.indices, id: \.self) { i in
                    Text(Self.styled(lines[i]))
                        .stType(type)
                        .foregroundStyle(ST.Color.ink)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .modifier(STDrawerTitleHeight(title: title, type: type))
    }

    /// 「›」那一段换成 --lime-text（AttributedString：不走本地化查表）
    static func styled(_ line: String) -> AttributedString {
        guard let r = line.range(of: "›") else { return AttributedString(line) }
        var head = AttributedString(String(line[..<r.lowerBound]))
        var tail = AttributedString(String(line[r.lowerBound...]))
        tail.foregroundColor = ST.Color.limeText
        head.append(tail)
        return head
    }

    /// 贪心折行：段 = 一个汉字 / 一个拉丁词（后面跟着的空格挂在段尾、量宽时不算）。
    static func lines(_ s: String, _ t: STType, _ maxW: CGFloat) -> [String] {
        var segs: [String] = []
        var cur = ""
        for ch in s {
            let cjk = ch.unicodeScalars.contains { STVerticalText.isUpright($0) }
            if ch == " " { cur.append(ch); segs.append(cur); cur = ""; continue }
            if cjk {
                if !cur.isEmpty { segs.append(cur); cur = "" }
                segs.append(String(ch))
            } else {
                cur.append(ch)
            }
        }
        if !cur.isEmpty { segs.append(cur) }
        var out: [String] = []
        var line = ""
        for seg in segs {
            let trial = line + seg
            let w = STCSSText.width(trial.trimmingCharacters(in: .whitespaces), t)
            if !line.isEmpty && w > maxW + 0.01 {
                out.append(line.trimmingCharacters(in: .whitespaces))
                line = seg
            } else {
                line = trial
            }
        }
        if !line.isEmpty { out.append(line.trimmingCharacters(in: .whitespaces)) }
        return out
    }
}

/// 标题的高 = 行数 × 行盒（行数要按提议宽先折一遍才知道）。
private struct STDrawerTitleHeight: ViewModifier {
    let title: String
    let type: STType
    func body(content: Content) -> some View {
        STDrawerTitleLayout(title: title, type: type) { content }
    }
}

private struct STDrawerTitleLayout: Layout {
    let title: String
    let type: STType
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? STCSSText.width(title + " ›", type)
        let n = STDrawerTitle.lines(title + " ›", type, w).count
        return CGSize(width: w, height: type.lineBox * CGFloat(max(n, 1)))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}

/// 一格抽屉的 min-content 宽（STDrawersGrid 读）。
struct STDrawerMinWidthKey: LayoutValueKey {
    static let defaultValue: CGFloat = 0
}

/// `grid-template-columns: repeat(N, 1fr)` 带 min-content 下限：先均分，比均分宽大的格子冻结在 min-content，
/// 剩下的宽再均分给其余格子，直到不再有格子被冻结；全冻结时整体比容器宽（照 CSS 溢出，不压缩）。行高 = 最高那格（stretch）。
struct STDrawersGrid: Layout {
    var spacing: CGFloat

    func widths(_ total: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        let n = subviews.count
        guard n > 0 else { return [] }
        let mins = subviews.map { $0[STDrawerMinWidthKey.self] }
        var frozen = Array(repeating: false, count: n)
        var avail = total - spacing * CGFloat(n - 1)
        var fr: CGFloat = 0
        while true {
            let flex = (0..<n).filter { !frozen[$0] }
            if flex.isEmpty { break }
            fr = max(0, avail) / CGFloat(flex.count)
            var changed = false
            for i in flex where mins[i] > fr {
                frozen[i] = true; avail -= mins[i]; changed = true
            }
            if !changed { break }
        }
        return (0..<n).map { frozen[$0] ? mins[$0] : fr }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.width ?? (subviews.map { $0[STDrawerMinWidthKey.self] }.reduce(0, +) + spacing * CGFloat(max(subviews.count - 1, 0)))
        let ws = widths(total, subviews)
        var h: CGFloat = 0
        for (i, sv) in subviews.enumerated() {
            h = max(h, sv.sizeThatFits(ProposedViewSize(width: ws[i], height: nil)).height)
        }
        return CGSize(width: total, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ws = widths(bounds.width, subviews)
        var x = bounds.minX
        for (i, sv) in subviews.enumerated() {
            sv.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                     proposal: ProposedViewSize(width: ws[i], height: bounds.height))
            x += ws[i] + spacing
        }
    }
}
