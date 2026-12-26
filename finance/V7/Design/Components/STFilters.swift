//
//  STFilters.swift —— kit.css `.filters`（搜索、鞋盒、弹层里的快捷项）
//
//  .filters { display: flex; gap: 6px; flex-wrap: wrap; margin-top: 10px }
//  .filters span { background: var(--panel); border: 2px solid var(--line); padding: 6px 9px;
//                  font: 700 10px/1 var(--font-mono); letter-spacing: .06em; color: var(--ink-2) }
//  .filters span.on { background: var(--lime); color: var(--black); border-color: var(--black) }
//  .filters span.k { background: transparent; border-color: transparent; color: var(--ink-3); padding-left: 0 }（「店」「月」这种前缀）
//  [data-theme="light"] .filters span { background: #FFFFFF; border-color: #D6D4CC }
//  .sheet .filters span { background: var(--panel-2); border-color: var(--line); color: var(--ink-2) }
//  .sheet .filters span.on { background: var(--lime); color: var(--black); border-color: var(--black) }
//  .sheet .filters span.k { background: transparent; border-color: transparent }
//  [data-theme="light"] .sheet .filters span { background: #FFFFFF; border-color: #D6D4CC; color: #4F4E4A }
//  [data-theme="light"] .sheet .filters span.on { background: var(--lime); color: var(--black); border-color: var(--black) }
//  [data-theme="light"] .sheet .filters span.k { background: transparent; border-color: transparent }
//  html[lang="en"] .filters span { letter-spacing: 0 }
//  稿里另有 `<span style="color:var(--orange)">不要额度</span>`（41 / 61 屏）⇒ `.danger`：行内样式压过一切，字一律橙。
//
//  ⚠️ 层叠照稿（31-search-light 实测）：
//   · 页面上（不在弹层里）白天：`[data-theme="light"] .filters span`（0,2,1，517 行）写在 `.on` / `.k`（0,2,1，511 / 513 行）后面
//     ⇒ 选中项也是白底 #D6D4CC 边（只剩黑字区分），前缀 .k 也是白底灰边（字 --ink-3、左 padding 0，字贴着左边框）。
//   · 弹层里：`.sheet .filters span`（0,2,1，735 行）写在 `.filters span.k` 后面 ⇒ 前缀字是 --ink-2（白天 #4F4E4A），不是 --ink-3。
//  ✅ 总控 11-09 拍板（UI-SPEC §3.12「选中永远是荧光黄 + 黑字」）：上面这条层叠是稿图工具的 bug、不是设计意图 ——
//     白天选中一律 = 荧光黄底 + 黑字 + 黑边，和夜街一致（稿图白天那几屏这里会和 PNG 不同，以拍板为准）。
//     同一次拍板：页面上的 .k 前缀白天也是透明底透明边（不照层叠出来的白底灰边）。
//

import SwiftUI
import CoreText

/// 一项。`id` 默认 = 字（同一排里字重复时自己给 id，例：31 屏两个「全部」）。
struct STFilterItem: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        /// `.k`：前缀标签（不可点）
        case label
        /// 普通可选项（选中 = `.on`）
        case chip
        /// `style="color:var(--orange)"`：橙字的「不要额度 / 不要电力」
        case danger
        /// `.k.warn`：橙字的前缀标签（不可点；118「对不上 · 用哪个」，kit.css `.sheet .filters span.k.warn`）
        case warnLabel
    }

    var id: String
    var title: String
    var kind: Kind

    init(_ title: String, kind: Kind = .chip, id: String? = nil) {
        self.title = title; self.kind = kind; self.id = id ?? title
    }

    static func label(_ title: String) -> STFilterItem { STFilterItem(title, kind: .label, id: "k:" + title) }
    static func chip(_ title: String, id: String? = nil) -> STFilterItem { STFilterItem(title, kind: .chip, id: id) }
    static func danger(_ title: String, id: String? = nil) -> STFilterItem { STFilterItem(title, kind: .danger, id: id) }
    static func warnLabel(_ title: String) -> STFilterItem { STFilterItem(title, kind: .warnLabel, id: "k:" + title) }
}

struct STFilters: View {
    let items: [STFilterItem]
    var selected: Set<String>
    var onSelect: (STFilterItem) -> Void

    @Environment(\.stEnglish) private var en
    @Environment(\.stInSheet) private var inSheet
    @Environment(\.colorScheme) private var scheme

    init(items: [STFilterItem], selected: Set<String> = [], onSelect: @escaping (STFilterItem) -> Void = { _ in }) {
        self.items = items; self.selected = selected; self.onSelect = onSelect
    }

    var body: some View {
        STFlexWrap(spacing: 6, lineSpacing: 6) {
            ForEach(items.indices, id: \.self) { i in
                cell(items[i])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stDefaultMargin(top: 10)
    }

    @ViewBuilder private func cell(_ it: STFilterItem) -> some View {
        let s = style(it)
        let type = STType.mono(10, bold: true, lh: 1, em: en ? 0 : 0.06)
        let face = Text(verbatim: it.title)
            .stType(type)
            .foregroundStyle(s.fg)
            .fixedSize()
            .frame(width: STCSSText.width(it.title, type), alignment: .leading)
            .padding(EdgeInsets(top: 8, leading: isLabel(it) ? 2 : 11, bottom: 8, trailing: 11))
            .background(s.bg)
            .stBorder(2, s.border)
        if isLabel(it) {
            face
        } else {
            Button { onSelect(it) } label: { face }
                .buttonStyle(STPressStyle())
                .stTouchTarget()
        }
    }

    private struct Style { var bg: Color; var border: Color; var fg: Color }

    /// 前缀标签（灰的 `.k` 与橙的 `.k.warn`）：不可点、没有底和边。
    private func isLabel(_ it: STFilterItem) -> Bool { it.kind == .label || it.kind == .warnLabel }

    private func style(_ it: STFilterItem) -> Style {
        let light = scheme == .light
        let label = isLabel(it)
        let on = !label && selected.contains(it.id)
        var s: Style
        if inSheet {
            if on {
                s = Style(bg: ST.Color.lime, border: ST.Color.black, fg: ST.Color.black)
            } else if label {
                s = Style(bg: .clear, border: .clear, fg: light ? ST.Color.hex(0x4F4E4A) : ST.Color.ink2)
            } else {
                s = light ? Style(bg: ST.Color.pureWhite, border: ST.Color.hex(0xD6D4CC), fg: ST.Color.hex(0x4F4E4A))
                          : Style(bg: ST.Color.panel2, border: ST.Color.line, fg: ST.Color.ink2)
            }
        } else if light {
            // 白天页面上（拍板：层叠 bug 不照）：选中 = 荧光黄 + 黑字 + 黑边；.k 前缀透明底透明边、--ink-3 字（和夜街一致）；其余白底 #D6D4CC 边
            if on {
                s = Style(bg: ST.Color.lime, border: ST.Color.black, fg: ST.Color.black)
            } else if label {
                s = Style(bg: .clear, border: .clear, fg: ST.Color.ink3)
            } else {
                s = Style(bg: ST.Color.pureWhite, border: ST.Color.hex(0xD6D4CC), fg: ST.Color.ink2)
            }
        } else if on {
            s = Style(bg: ST.Color.lime, border: ST.Color.black, fg: ST.Color.black)
        } else if label {
            s = Style(bg: .clear, border: .clear, fg: ST.Color.ink3)
        } else {
            s = Style(bg: ST.Color.panel, border: ST.Color.line, fg: ST.Color.ink2)
        }
        if it.kind == .danger || it.kind == .warnLabel { s.fg = ST.Color.orange }
        return s
    }
}

// MARK: - 共用版式（lists 组几个组件共用：.filters / .chips2 / .merge 的折行，各种 repeat(N, 1fr) 的等宽格）

/// CSS `display: flex; flex-wrap: wrap; gap: <lineSpacing> <spacing>`：从左往右排，放不下换行；
/// 每行高 = 这一行最高的那个，行内按 `alignment` 竖向对齐（flex 默认 stretch，等高的格子看起来一样）。
struct STFlexWrap: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat
    var alignment: VerticalAlignment = .center

    private struct Line { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func lines(_ maxWidth: CGFloat, _ sizes: [CGSize]) -> [Line] {
        var out: [Line] = []
        var cur = Line()
        for (i, s) in sizes.enumerated() {
            let w = min(s.width, maxWidth)
            let add = cur.indices.isEmpty ? w : cur.width + spacing + w
            if !cur.indices.isEmpty && add > maxWidth + 0.001 {
                out.append(cur)
                cur = Line()
                cur.indices = [i]; cur.width = w; cur.height = s.height
            } else {
                cur.indices.append(i); cur.width = add; cur.height = max(cur.height, s.height)
            }
        }
        if !cur.indices.isEmpty { out.append(cur) }
        return out
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let maxW = proposal.width ?? .infinity
        let ls = lines(maxW, sizes)
        let h = ls.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(ls.count - 1, 0))
        let w = proposal.width ?? (ls.map(\.width).max() ?? 0)
        return CGSize(width: w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var y = bounds.minY
        for line in lines(bounds.width, sizes) {
            var x = bounds.minX
            for i in line.indices {
                let s = sizes[i]
                let w = min(s.width, bounds.width)
                let dy: CGFloat
                switch alignment {
                case .top: dy = 0
                case .bottom: dy = line.height - s.height
                default: dy = (line.height - s.height) / 2
                }
                subviews[i].place(at: CGPoint(x: x, y: y + dy), anchor: .topLeading,
                                  proposal: ProposedViewSize(width: w, height: s.height))
                x += w + spacing
            }
            y += line.height + lineSpacing
        }
    }
}

/// 等宽格（CSS `grid-template-columns: repeat(N, 1fr)` 的一行、`flex: 1` 的一排）：
/// 每格宽 = (总宽 − gap × (N − 1)) / N；行高 = 最高的那格，格子按行高拉齐（grid 的 stretch）。
/// 跨列：子视图 `.layoutValue(key: STColumnSpanKey.self, value: 4)`（`.days span.eom { grid-column: span 4 }`）。
/// `columns` 不给 = 子视图跨列数之和（一排全满）；给了 = 固定列数（最后一行不满时格宽不变）。
struct STEqualColumns: Layout {
    var columns: Int?
    var spacing: CGFloat

    init(columns: Int? = nil, spacing: CGFloat) {
        self.columns = columns; self.spacing = spacing
    }

    private func count(_ subviews: Subviews) -> Int {
        max(columns ?? subviews.reduce(0) { $0 + max(1, $1[STColumnSpanKey.self]) }, 1)
    }

    private func cellWidth(_ total: CGFloat, _ n: Int) -> CGFloat {
        (total - spacing * CGFloat(n - 1)) / CGFloat(n)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let n = count(subviews)
        let total: CGFloat
        if let w = proposal.width {
            total = w
        } else {
            let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
            total = widest * CGFloat(n) + spacing * CGFloat(n - 1)
        }
        let w = cellWidth(total, n)
        var h: CGFloat = 0
        for sv in subviews {
            let span = CGFloat(max(1, sv[STColumnSpanKey.self]))
            let cw = w * span + spacing * (span - 1)
            h = max(h, sv.sizeThatFits(ProposedViewSize(width: cw, height: nil)).height)
        }
        return CGSize(width: total, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let n = count(subviews)
        let w = cellWidth(bounds.width, n)
        var x = bounds.minX
        for sv in subviews {
            let span = CGFloat(max(1, sv[STColumnSpanKey.self]))
            let cw = w * span + spacing * (span - 1)
            sv.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                     proposal: ProposedViewSize(width: cw, height: bounds.height))
            x += cw + spacing
        }
    }
}

/// STEqualColumns 里一格跨几列（默认 1）。
struct STColumnSpanKey: LayoutValueKey {
    static let defaultValue = 1
}

/// 一行字在 Chrome 里的盒宽：字形前进宽之和（CTLine，回落表同 STType）+ 每个字一份 letter-spacing（含最后一个，Chrome 的算法）。
/// 用途：折行排的小块（.filters / .chip）一个挨一个排，SwiftUI 的 Text 理想宽按像素进位（43.2 → 43.5），
/// 一排八九块会累出 2 ~ 3pt、甚至改变折行位置；给字一个算出来的精确宽就和稿图一样不累积。
enum STCSSText {
    static func width(_ s: String, _ t: STType) -> CGFloat {
        let str = t.uppercase ? s.uppercased() : s
        let attr = NSAttributedString(string: str, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): t.ctFont])
        let line = CTLineCreateWithAttributedString(attr as CFAttributedString)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) + CGFloat(str.count) * t.trackingPoints
    }
}
