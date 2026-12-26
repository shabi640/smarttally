//
//  STTagPicker.swift —— kit.css `.tagpick`（64 贴纸：税 / 保 / 线上 / AA / 报销 / 退款，三列）
//
//  .tagpick { display: grid; grid-template-columns: repeat(3, 1fr); gap: 6px; margin-top: 12px }
//  .tagpick span { border: 2px solid var(--line); background: var(--panel-2); padding: 9px 8px; font: 900 13px/1.2 var(--font);
//                  color: var(--ink); display: flex; flex-direction: column; gap: 3px }
//  .tagpick span small { font: 400 9px/1.3 var(--font-mono); color: var(--ink-2); letter-spacing: .02em }
//  .tagpick span.on { background: var(--lime); border-color: var(--black); color: var(--black) }
//  .tagpick span.on small { color: #3A4A00 }
//  [data-theme="light"] .tagpick span { background: #FFFFFF; border-color: #D6D4CC }
//  grid 默认 stretch：同一行的格子一样高。
//
//  ⚠️ 层叠照稿：`[data-theme="light"] .tagpick span`（0,2,1，801 行）写在 `.on`（0,2,1，777 行）后面
//     ⇒ 白天贴上的那张也是白底 #D6D4CC 边、黑字，只剩小字 #3A4A00 区分。
//  ✅ 总控 11-09 拍板（UI-SPEC §3.12「选中永远是荧光黄 + 黑字」）：上面这条层叠是稿图工具的 bug、不是设计意图 ——
//     白天选中一律 = 荧光黄底 + 黑字 + 黑边，和夜街一致（稿图白天那几屏这里会和 PNG 不同，以拍板为准）。
//

import SwiftUI

/// 一张贴纸：粗字 + 一行说明。
struct STTagPickItem: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var sub: String

    init(_ title: String, sub: String, id: String? = nil) {
        self.title = title; self.sub = sub; self.id = id ?? title
    }
}

struct STTagPicker: View {
    let items: [STTagPickItem]
    var selected: Set<String>
    var onToggle: (STTagPickItem) -> Void

    @Environment(\.colorScheme) private var scheme

    init(items: [STTagPickItem], selected: Set<String>, onToggle: @escaping (STTagPickItem) -> Void = { _ in }) {
        self.items = items; self.selected = selected; self.onToggle = onToggle
    }

    var body: some View {
        let rows = stride(from: 0, to: items.count, by: 3).map { Array(items[$0..<min($0 + 3, items.count)]) }
        VStack(spacing: 6) {
            ForEach(rows.indices, id: \.self) { r in
                STEqualColumns(columns: 3, spacing: 6) {
                    ForEach(rows[r]) { it in
                        cell(it)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 12)
    }

    private func cell(_ it: STTagPickItem) -> some View {
        let light = scheme == .light
        let on = selected.contains(it.id)
        let bg: Color = on ? ST.Color.lime : (light ? ST.Color.pureWhite : ST.Color.panel2)
        let border: Color = on ? ST.Color.black : (light ? ST.Color.hex(0xD6D4CC) : ST.Color.line)
        return Button { onToggle(it) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: it.title)
                    .stType(.sans(.black, 13, lh: 1.2))
                    .foregroundStyle(on ? ST.Color.black : ST.Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: it.sub)
                    .stType(.mono(9, lh: 1.3, em: 0.02))
                    .foregroundStyle(on ? ST.Color.hex(0x3A4A00) : ST.Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 9 + 2)
            .padding(.horizontal, 8 + 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(bg)
            .stBorder(2, border)
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
    }
}
