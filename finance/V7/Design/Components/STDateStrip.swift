//
//  STDateStrip.swift —— kit.js `datestrip(days, sel)` / kit.css `.datestrip`（40 改时间：最近七天一排）
//
//  .datestrip { display: flex; gap: 5px; margin-top: 12px }
//  .datestrip span { flex: 1; height: 48px; border: 2px solid var(--line); background: var(--panel-2); display: flex;
//                    flex-direction: column; align-items: center; justify-content: center; gap: 2px;
//                    font: 400 14px/1 var(--font-disp); color: var(--ink) }
//  .datestrip span small { font: 400 8px/1 var(--font-mono); color: var(--ink-2); letter-spacing: .1em }
//  .datestrip span.on { background: var(--lime); border-color: var(--black); color: var(--black) }
//  .datestrip span.on small { color: #3A4A00 }
//  [data-theme="light"] .datestrip span { background: #FFFFFF; border-color: #D6D4CC }
//
//  ⚠️ 层叠照稿：`[data-theme="light"] .datestrip span`（0,2,1，799 行）写在 `.on`（0,2,1，767 行）后面
//     ⇒ 白天选中那天也是白底 #D6D4CC 边、黑字，只剩小字 #3A4A00（未选 #4F4E4A）—— 几乎看不出来。
//  ✅ 总控 11-09 拍板（UI-SPEC §3.12「选中永远是荧光黄 + 黑字」）：上面这条层叠是稿图工具的 bug、不是设计意图 ——
//     白天选中一律 = 荧光黄底 + 黑字 + 黑边，和夜街一致（稿图白天那几屏这里会和 PNG 不同，以拍板为准）。
//

import SwiftUI

/// 一天：几号 + 星期（稿里中英都是 WED THU … 三个字母）。
struct STDateStripDay: Identifiable, Hashable, Sendable {
    var day: String
    var weekday: String
    var id: String { day }

    init(day: String, weekday: String) {
        self.day = day; self.weekday = weekday
    }
}

struct STDateStrip: View {
    let days: [STDateStripDay]
    var selected: String?
    var onSelect: (STDateStripDay) -> Void

    @Environment(\.colorScheme) private var scheme

    init(days: [STDateStripDay], selected: String?, onSelect: @escaping (STDateStripDay) -> Void = { _ in }) {
        self.days = days; self.selected = selected; self.onSelect = onSelect
    }

    var body: some View {
        STEqualColumns(spacing: 5) {
            ForEach(days) { d in
                cell(d)
            }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 12)
    }

    private func cell(_ d: STDateStripDay) -> some View {
        let light = scheme == .light
        let on = d.id == selected
        let bg: Color = on ? ST.Color.lime : (light ? ST.Color.pureWhite : ST.Color.panel2)
        let border: Color = on ? ST.Color.black : (light ? ST.Color.hex(0xD6D4CC) : ST.Color.line)
        return Button { onSelect(d) } label: {
            VStack(spacing: 2) {
                Text(verbatim: d.day)
                    .stType(.display(14, lh: 1))
                    .foregroundStyle(on ? ST.Color.black : ST.Color.ink)
                    .fixedSize()
                Text(verbatim: d.weekday)
                    .stType(.mono(8, lh: 1, em: 0.1))
                    .foregroundStyle(on ? ST.Color.hex(0x3A4A00) : ST.Color.ink2)
                    .fixedSize()
            }
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(bg)
            .stBorder(2, border)
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
    }
}
