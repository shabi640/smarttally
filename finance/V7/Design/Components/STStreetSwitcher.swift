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
//

import SwiftUI

/// 一条街。`id` 给币种代码之类（默认 = 字）。
struct STStreetItem: Identifiable, Hashable, Sendable {
    var id: String
    var title: String

    init(_ title: String, id: String? = nil) {
        self.title = title; self.id = id ?? title
    }
}

struct STStreetSwitcher: View {
    let items: [STStreetItem]
    var selected: String?
    var onSelect: (STStreetItem) -> Void

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    init(items: [STStreetItem], selected: String?, onSelect: @escaping (STStreetItem) -> Void = { _ in }) {
        self.items = items; self.selected = selected; self.onSelect = onSelect
    }

    var body: some View {
        if items.count > 1 {
            STEqualColumns(spacing: 6) {
                ForEach(items) { it in
                    cell(it)
                }
            }
            .frame(maxWidth: .infinity)
            .stDefaultMargin(top: 12)
        }
    }

    private func cell(_ it: STStreetItem) -> some View {
        let light = scheme == .light
        let on = it.id == selected
        let fg: Color = on ? ST.Color.black : ST.Color.ink2
        let bg: Color = on ? ST.Color.lime : (light ? ST.Color.pureWhite : ST.Color.panel)
        let border: Color = on ? ST.Color.black : (light ? ST.Color.hex(0xD6D4CC) : ST.Color.line)
        return Button { onSelect(it) } label: {
            STCenteredLine(inset: 10) {
                Text(verbatim: it.title)
                    .stType(.mono(en ? 10 : 11, bold: true, lh: 1, em: en ? 0.02 : 0.08))
                    .foregroundStyle(fg)
                    .lineLimit(1)
                    .fixedSize()
            }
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
