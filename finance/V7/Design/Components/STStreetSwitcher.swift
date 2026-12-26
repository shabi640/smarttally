//
//  STStreetSwitcher.swift —— kit.js `streets(items)` / kit.css `.streets`（几条街 = 几种币种，切换；25 日元街）
//
//  .streets { display: flex; gap: 6px; margin-top: 12px }
//  .streets span { flex: 1; background: var(--panel); border: 2px solid var(--line); padding: 8px 10px;
//                  font: 700 11px/1 var(--font-mono); letter-spacing: .08em; text-align: center; color: var(--ink-2);
//                  white-space: nowrap; overflow: hidden }
//  .streets span.on { background: var(--lime); color: var(--black); border-color: var(--black) }
//  [data-theme="light"] .streets span { background: #FFFFFF; border-color: #D6D4CC }
//  html[lang="en"] .streets span { font-size: 10px; letter-spacing: .02em }
//  kit.js：「只有一条街时不显示」⇒ items.count ≤ 1 什么都不画。
//
//  ⚠️ 层叠照稿：`[data-theme="light"] .streets span`（0,2,1，499 行）写在 `.on`（0,2,1，494 行）后面
//     ⇒ 白天选中的那条街也是白底 #D6D4CC 边，只剩黑字（未选 --ink-2）区分。
//  flex: 1（basis 0）⇒ 等宽；overflow: hidden 的 flex 项最小宽 0 ⇒ 字长也不撑宽。
//  字放得下按 text-align 居中；放不下时 CSS 让溢出的行内容从起始边排、裁在 padding box（边框里面）。
//  ✅ 总控 11-09 拍板（UI-SPEC §3.12「选中永远是荧光黄 + 黑字」）：上面这条层叠是稿图工具的 bug、不是设计意图 ——
//     白天选中一律 = 荧光黄底 + 黑字 + 黑边，和夜街一致（稿图白天那几屏这里会和 PNG 不同，以拍板为准）。
//  题 619 A · T3（只在 `\.stTight`，放大显示的 320）：整排一起判 —— 有一颗在原来那一排里显示不全，这排里带「 · 」的都在「 · 」后折两行、居中，
//  不带的一行、上下居中（还放不下的在空格处折，再不行照原来裁），几颗一样高；行高 1.2，胶囊约 31 → 44。几颗都显示得全 = 原来那一排。
//  「显示得全」照原来那一排实际怎么画（补修二）：有一种写法「字宽 + 两边各 10」放得下 = 居中；都放不下用最后一种、从左边 10 起排（`STCenteredLine`），
//  「字宽 + 左边 10」不出框里面就还是全的（中文「借还 · 欠条」占掉右边的留白，改前就是一行）。
//

import SwiftUI

/// 一条街。`id` 给币种代码之类（默认 = 字）。
struct STStreetItem: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    /// 备选写法（从长到短，550）：`title` 放不下按顺序换下一种；都放不下用最后一种、从右边裁。没有备选 = 只有 `title`（常用币种、别的页的胶囊）。
    var alt: [String]

    init(_ title: String, id: String? = nil, alt: [String] = []) {
        self.title = title; self.id = id ?? title; self.alt = alt
    }

    /// 这条街的几种写法，第一种是 `title`。
    var forms: [String] { [title] + alt }
}

/// 胶囊挑哪一种写法的规矩（和下面 `ViewThatFits` 同一条：第一种「字宽 + 两边各 10」放得下这一格的，都放不下取最后一种）。纯函数，单测钉。
enum STStreetChipPick {
    static let inset: CGFloat = 10

    /// `widths[i]` = 第 i 种写法一行排开的宽；`cell` = 这一格里面（`STCenteredLine` 拿到的）宽。
    static func pick(widths: [CGFloat], cell: CGFloat) -> Int {
        for (i, w) in widths.enumerated() where w + inset * 2 <= cell + 0.0001 { return i }
        return max(0, widths.count - 1)
    }
}

struct STStreetSwitcher: View {
    let items: [STStreetItem]
    var selected: String?
    var onSelect: (STStreetItem) -> Void

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme
    @Environment(\.stTight) private var tight

    init(items: [STStreetItem], selected: String?, onSelect: @escaping (STStreetItem) -> Void = { _ in }) {
        self.items = items; self.selected = selected; self.onSelect = onSelect
    }

    var body: some View {
        if items.count > 1 {
            row
                .frame(maxWidth: .infinity)
                .stDefaultMargin(top: 12)
        }
    }

    /// `\.stTight` 之外 = 原来那一排。
    @ViewBuilder private var row: some View {
        if tight { tightRow } else { plainRow }
    }

    private var plainRow: some View {
        STEqualColumns(spacing: 6) {
            ForEach(items) { it in
                cell(it)
            }
        }
    }

    /// 320：原来那一排放得下（每一颗总有一种写法放得进一格）就用它，放不下整排改成折两行的那一排（T3）。
    private var tightRow: some View {
        let style = chipType(lh: 1)
        let need = STStreetFold.needed(items.map { it in it.forms.map { STMeasure.width($0, style) } }, spacing: 6)
        return ViewThatFits(in: .horizontal) {
            STIdealWidthShell(fixed: need) { plainRow }
            STEqualColumns(spacing: 6) {
                ForEach(items) { it in
                    foldedCell(it)
                }
            }
        }
    }

    private func chipType(lh: CGFloat) -> STType { .mono(en ? 10 : 11, bold: true, lh: lh, em: en ? 0.02 : 0.08) }

    /// 折两行的那一排里的一颗：颜色、边、内边距照 `cell`，多撑满整排的高（几颗一样高）。
    private func foldedCell(_ it: STStreetItem) -> some View {
        let light = scheme == .light
        let on = it.id == selected
        let fg: Color = on ? ST.Color.black : ST.Color.ink2
        let bg: Color = on ? ST.Color.lime : (light ? ST.Color.pureWhite : ST.Color.panel)
        let border: Color = on ? ST.Color.black : (light ? ST.Color.hex(0xD6D4CC) : ST.Color.line)
        let type = chipType(lh: 1.2)
        let candidates = STStreetFold.candidates(it.forms) { STMeasure.width($0, type) }
        return Button { onSelect(it) } label: {
            ViewThatFits(in: .horizontal) {
                ForEach(Array(candidates.enumerated()), id: \.offset) { _, lines in
                    STStreetFoldedLine(lines: lines, type: type, color: fg)
                }
            }
            .accessibilityLabel(it.title)
            .padding(.vertical, 8)
            .clipped()
            .padding(2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(bg)
            .stBorder(2, border)
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
    }

    private func cell(_ it: STStreetItem) -> some View {
        let light = scheme == .light
        let on = it.id == selected
        let fg: Color = on ? ST.Color.black : ST.Color.ink2
        let bg: Color = on ? ST.Color.lime : (light ? ST.Color.pureWhite : ST.Color.panel)
        let border: Color = on ? ST.Color.black : (light ? ST.Color.hex(0xD6D4CC) : ST.Color.line)
        return Button { onSelect(it) } label: {
            // 一种写法放得下就是原来那一行；放不下换下一种（550），读屏标签照旧用第一种
            ViewThatFits(in: .horizontal) {
                ForEach(Array(it.forms.enumerated()), id: \.offset) { _, form in
                    line(form, fg)
                }
            }
            .accessibilityLabel(it.title)
            .padding(.vertical, 8)
            .clipped()
            .padding(2)
            .frame(maxWidth: .infinity)
            .background(bg)
            .stBorder(2, border)
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
    }
}

/// 320 上胶囊折两行的规矩（题 619 A · T3，纯函数，单测钉）。
enum STStreetFold {
    /// 原来那一排要多宽，每一颗才都显示得全（`forms` 从长到短）：一颗要么有一种写法放得进「字 + 两边各 10」，
    /// 要么最后那种写法放得进「字 + 左边 10」（原来那一排都放不下时就用它、从左边 10 起排）；再加框 2 × 2。几颗等宽、按最宽的那颗算。
    static func needed(_ widths: [[CGFloat]], spacing: CGFloat) -> CGFloat {
        let cell = widths.map { forms -> CGFloat in
            let centred = (forms.min() ?? 0) + STStreetChipPick.inset * 2
            let fromLeft = (forms.last ?? 0) + STStreetChipPick.inset
            return min(centred, fromLeft) + 4
        }.max() ?? 0
        return cell * CGFloat(widths.count) + spacing * CGFloat(max(0, widths.count - 1))
    }

    /// 折的那一排里一颗依次试的排法（每一项是几行字）：先每种写法按「 · 」后折两行（没有「 · 」= 一行），
    /// 再每种写法在空格处折两行，最后是最后一种写法的一行（放不下从右边裁，和原来一样）。
    static func candidates(_ forms: [String], width: (String) -> CGFloat) -> [[String]] {
        let marked = forms.map { f in (f.contains(" · ") ? STButtonWrap.splitAtMarks(f, width: width) : nil) ?? [f] }
        let spaced = forms.compactMap { STButtonWrap.splitAtSpaces($0, width: width) }
        return marked + spaced + [[forms.last ?? ""]]
    }
}

private struct STStreetFoldedLine: View {
    let lines: [String]
    let type: STType
    let color: Color

    var body: some View {
        STCenteredLine(inset: STStreetChipPick.inset) {
            Text(verbatim: lines.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: "\n"))
                .stType(type)
                .foregroundStyle(color)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize()
        }
    }
}

extension STStreetSwitcher {
    fileprivate func line(_ text: String, _ fg: Color) -> some View {
        STCenteredLine(inset: STStreetChipPick.inset) {
            Text(verbatim: text)
                .stType(.mono(en ? 10 : 11, bold: true, lh: 1, em: en ? 0.02 : 0.08))
                .foregroundStyle(fg)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

/// 一行不折的字（`white-space: nowrap; text-align: center`）：放得下就在内容框里居中；
/// 放不下从内容框左边起排，伸进左右 padding（`inset`）里，由外面的 clipped 裁在 padding box。
struct STCenteredLine: Layout {
    var inset: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let s = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        return CGSize(width: proposal.width ?? (s.width + inset * 2), height: s.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let sv = subviews.first else { return }
        let s = sv.sizeThatFits(.unspecified)
        let content = bounds.width - inset * 2
        let x = s.width <= content ? bounds.midX - s.width / 2 : bounds.minX + inset
        sv.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading, proposal: .unspecified)
    }
}
