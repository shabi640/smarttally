//
//  STDayGrid.swift —— kit.js `daygrid(sel, { eom })` / kit.css `.days`（35 改日期「每月几号」、62 结账日）
//
//  .days { display: grid; grid-template-columns: repeat(7, 1fr); gap: 5px; margin-top: 12px }
//  .days span { height: 38px; background: var(--panel-2); border: 2px solid var(--line); display: grid; place-items: center;
//               font: 400 15px/1 var(--font-disp); color: var(--ink) }
//  .days span.on { background: var(--lime); border-color: var(--black); color: var(--black) }
//  .days span.eom { grid-column: span 4; font: 700 11px/1 var(--font) }（「月底 · 每月最后一天」接在 31 后面，占 4 格）
//  [data-theme="light"] .days span { background: #FFFFFF; border-color: #D6D4CC }
//  没有 .sheet 覆盖：在弹层里也是 --panel-2 格子。英文：eom 字查词典 "Month end · last day"。
//
//  ⚠️ 层叠照稿（35-day-light 实测）：`[data-theme="light"] .days span`（0,2,1，795 行）写在 `.on`（0,2,1，751 行）后面
//     ⇒ 白天选中的那天也是白底 #D6D4CC 边、黑字 —— 和没选的一模一样（稿图上白天看不出选了哪天）。照稿，报告里提了。
//  ✅ 总控 11-09 拍板（UI-SPEC §3.12「选中永远是荧光黄 + 黑字」）：上面这条层叠是稿图工具的 bug、不是设计意图 ——
//     白天选中一律 = 荧光黄底 + 黑字 + 黑边，和夜街一致（稿图白天那几屏这里会和 PNG 不同，以拍板为准）。
//

import SwiftUI

/// 选了哪一格：几号，或「月底」。
enum STDayChoice: Hashable, Sendable {
    case day(Int)
    case endOfMonth
}

struct STDayGrid: View {
    var selected: Int?
    var endOfMonth: Bool
    var onSelect: (STDayChoice) -> Void

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    init(selected: Int?, endOfMonth: Bool = false, onSelect: @escaping (STDayChoice) -> Void = { _ in }) {
        self.selected = selected; self.endOfMonth = endOfMonth; self.onSelect = onSelect
    }

    var body: some View {
        VStack(spacing: 5) {
            ForEach(0..<4, id: \.self) { r in
                STEqualColumns(columns: 7, spacing: 5) {
                    ForEach(1...7, id: \.self) { c in
                        dayCell(r * 7 + c)
                    }
                }
            }
            STEqualColumns(columns: 7, spacing: 5) {
                dayCell(29)
                dayCell(30)
                dayCell(31)
                cell(on: endOfMonth, choice: .endOfMonth) {
                    Text(verbatim: ST.t("月底 · 每月最后一天", "Month end · last day", en))
                        .stType(.sans(.bold, 11, lh: 1))
                }
                .layoutValue(key: STColumnSpanKey.self, value: 4)
            }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 12)
    }

    private func dayCell(_ d: Int) -> some View {
        cell(on: d == selected, choice: .day(d)) {
            Text(verbatim: String(d))
                .stType(.display(15, lh: 1))
        }
    }

    private func cell<Label: View>(on: Bool, choice: STDayChoice, @ViewBuilder label: () -> Label) -> some View {
        let light = scheme == .light
        let bg: Color = on ? ST.Color.lime : (light ? ST.Color.pureWhite : ST.Color.panel2)
        let border: Color = on ? ST.Color.black : (light ? ST.Color.hex(0xD6D4CC) : ST.Color.line)
        let fg: Color = on ? ST.Color.black : ST.Color.ink
        return Button { onSelect(choice) } label: {
            label()
                .foregroundStyle(fg)
                .lineLimit(1)
                .fixedSize()
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(bg)
                .stBorder(2, border)
                .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
    }
}
