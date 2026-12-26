//
//  STTimePicker.swift —— kit.js `timepick(h, m)` / kit.css `.tp`（40 改时间：时 / 分两列）
//
//  .tp { display: flex; justify-content: center; align-items: center; gap: 14px; margin-top: 12px }
//  .tp .col { display: flex; flex-direction: column; align-items: center; gap: 2px }
//  .tp .col span { font: 400 24px/1.3 var(--font-disp); color: var(--ink-3) }
//  .tp .col span.on { font-size: 40px; line-height: 1.1; color: var(--black); background: var(--lime); padding: 0 12px;
//                     border: 2px solid var(--black) }
//  .tp .colon { font: 400 40px/1 var(--font-disp); color: var(--ink) }
//  [data-theme="light"] .tp .col span { color: #B9B6AD }
//  kit.js：每列上下各一格 —— 时 h−1 / h / h+1（模 24），分 m−5 / m / m+5（模 60），都补成两位。
//
//  ⚠️ 层叠照稿：`[data-theme="light"] .tp .col span`（0,3,1，800 行）写在 `.on`（0,3,1，772 行）后面
//     ⇒ 白天选中的那两个数字也是 #B9B6AD（荧光黄底上的浅灰字），不是黑字。
//  点按：点上面那格往回一步、点下面那格往前一步（时 ±1、分 ±minuteStep），各列自己绕圈、不进位。
//  ✅ 总控 11-09 拍板（UI-SPEC §3.12「选中永远是荧光黄 + 黑字」）：上面这条层叠是稿图工具的 bug、不是设计意图 ——
//     白天选中一律 = 荧光黄底 + 黑字 + 黑边，和夜街一致（稿图白天那几屏这里会和 PNG 不同，以拍板为准）。
//

import SwiftUI

struct STTimePicker: View {
    @Binding var hour: Int
    @Binding var minute: Int
    var minuteStep: Int

    @Environment(\.colorScheme) private var scheme

    init(hour: Binding<Int>, minute: Binding<Int>, minuteStep: Int = 5) {
        self._hour = hour; self._minute = minute; self.minuteStep = minuteStep
    }

    /// 只画（稿图 / 画廊）：kit.js `timepick(h, m)`。
    init(hour: Int, minute: Int) {
        self.init(hour: .constant(hour), minute: .constant(minute))
    }

    var body: some View {
        HStack(spacing: 14) {
            column(prev: wrap(hour - 1, 24), cur: wrap(hour, 24), next: wrap(hour + 1, 24),
                   dec: { hour = wrap(hour - 1, 24) }, inc: { hour = wrap(hour + 1, 24) })
            Text(verbatim: ":")
                .stType(.display(40, lh: 1))
                .foregroundStyle(ST.Color.ink)
                .fixedSize()
            column(prev: wrap(minute - minuteStep, 60), cur: wrap(minute, 60), next: wrap(minute + minuteStep, 60),
                   dec: { minute = wrap(minute - minuteStep, 60) }, inc: { minute = wrap(minute + minuteStep, 60) })
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 12)
    }

    private func column(prev: Int, cur: Int, next: Int, dec: @escaping () -> Void, inc: @escaping () -> Void) -> some View {
        let light = scheme == .light
        let dim: Color = light ? ST.Color.hex(0xB9B6AD) : ST.Color.ink3
        return VStack(spacing: 2) {
            Button(action: dec) { side(prev, dim) }
                .buttonStyle(STPressStyle())
                .stTouchTarget()
            Text(verbatim: pad2(cur))
                .stType(.display(40, lh: 1.1))
                .foregroundStyle(ST.Color.black)          // 选中的两个数字：黑字（拍板），不照稿图白天的 #B9B6AD
                .fixedSize()
                .padding(.horizontal, 12 + 2)
                .padding(.vertical, 2)
                .background(ST.Color.lime)
                .stBorder(2, ST.Color.black)
            Button(action: inc) { side(next, dim) }
                .buttonStyle(STPressStyle())
                .stTouchTarget()
        }
    }

    private func side(_ n: Int, _ color: Color) -> some View {
        Text(verbatim: pad2(n))
            .stType(.display(24, lh: 1.3))
            .foregroundStyle(color)
            .fixedSize()
    }

    private func wrap(_ n: Int, _ m: Int) -> Int { ((n % m) + m) % m }
    private func pad2(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
}
