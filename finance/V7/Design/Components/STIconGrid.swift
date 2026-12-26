//
//  STIconGrid.swift —— kit.js `icongrid(names, on)` / kit.css `.icongrid`（24 开新店挑图标）
//
//  .icongrid { display: grid; grid-template-columns: repeat(6, 1fr); gap: 6px; margin-top: 6px }
//  .icongrid span { height: 44px; background: var(--panel); border: 2px solid var(--line); display: grid; place-items: center; color: var(--ink-2) }
//  .icongrid span svg { width: 20px; height: 20px; stroke-width: 2.2 }
//  .icongrid span.on { background: var(--lime); color: var(--black); border-color: var(--black) }
//  [data-theme="light"] .icongrid span { background: #FFFFFF; border-color: #D6D4CC }
//
//  ⚠️ 层叠照稿：`[data-theme="light"] .icongrid span`（0,2,1，500 行）写在 `.on`（0,2,1，498 行）后面
//     ⇒ 白天选中格也是白底 #D6D4CC 边，只剩图标黑色（未选 --ink-2）区分。
//  ✅ 总控 11-09 拍板（UI-SPEC §3.12「选中永远是荧光黄 + 黑字」）：上面这条层叠是稿图工具的 bug、不是设计意图 ——
//     白天选中一律 = 荧光黄底 + 黑字 + 黑边，和夜街一致（稿图白天那几屏这里会和 PNG 不同，以拍板为准）。
//

import SwiftUI

struct STIconGrid: View {
    let names: [String]
    var selected: String?
    var onSelect: (String) -> Void

    @Environment(\.colorScheme) private var scheme

    init(names: [String], selected: String?, onSelect: @escaping (String) -> Void = { _ in }) {
        self.names = names; self.selected = selected; self.onSelect = onSelect
    }

    var body: some View {
        let rows = stride(from: 0, to: names.count, by: 6).map { Array(names[$0..<min($0 + 6, names.count)]) }
        VStack(spacing: 6) {
            ForEach(rows.indices, id: \.self) { r in
                STEqualColumns(columns: 6, spacing: 6) {
                    ForEach(rows[r], id: \.self) { n in
                        cell(n)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 6)
    }

    private func cell(_ name: String) -> some View {
        let light = scheme == .light
        let on = name == selected
        let fg: Color = on ? ST.Color.black : ST.Color.ink2
        let bg: Color = on ? ST.Color.lime : (light ? ST.Color.pureWhite : ST.Color.panel)
        let border: Color = on ? ST.Color.black : (light ? ST.Color.hex(0xD6D4CC) : ST.Color.line)
        return Button { onSelect(name) } label: {
            STIcon(name, size: 20, strokeWidth: 2.2)
                .foregroundStyle(fg)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(bg)
                .stBorder(2, border)
                .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
    }
}
