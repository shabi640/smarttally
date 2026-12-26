//
//  STSwitch.swift —— kit.css `.sw`（kit.js `li({ sw })` / `fld({ sw })` 里的方形开关）
//
//  .sw { width: 46px; height: 24px; background: #3A3A40; border: 2px solid var(--black); position: relative }
//  .sw::after { content: ""; position: absolute; top: 2px; left: 2px; width: 16px; height: 16px; background: #888 }
//  .sw.on { background: var(--lime) }
//  .sw.on::after { left: 24px; background: var(--black) }
//  [data-theme="light"] .sw { background: #D6D4CC }
//  [data-theme="light"] .sw::after { background: #8B8A85 }
//  [data-theme="light"] .sw.on::after { background: var(--black) }
//
//  ⚠️ 层叠照稿：`[data-theme="light"] .sw`（0,2,0）写在 `.sw.on`（0,2,0）后面 ⇒ 白天开着的底也是 #D6D4CC，
//     不是荧光黄（16-settings-light 实测：开关底 #D6D4CC、黑块在右）。白天开 / 关只差黑块的位置和颜色。
//  ::after 的 top / left 量自 padding box（边框里面）⇒ 黑块离外框 2 + 2 = 4；开着 2 + 24 = 26。
//  ✅ 总控 11-09 拍板（UI-SPEC §3.12「选中永远是荧光黄 + 黑字」）：上面这条层叠是稿图工具的 bug、不是设计意图 ——
//     白天选中一律 = 荧光黄底 + 黑字 + 黑边，和夜街一致（稿图白天那几屏这里会和 PNG 不同，以拍板为准）。
//

import SwiftUI

struct STSwitch: View {
    @Binding var isOn: Bool
    /// 无障碍标签：开关管的是哪一项（列表行传那一行的标题）。nil = 没有（开关本身没有字，VoiceOver 只能读出 0 / 1，SMOKE-NOTES D3）。
    var label: String?
    /// 无障碍提示：那一行的小字（可以没有）。
    var hint: String?

    init(isOn: Binding<Bool>, label: String? = nil, hint: String? = nil) {
        self._isOn = isOn
        self.label = label
        self.hint = hint
    }

    var body: some View {
        Button { isOn.toggle() } label: {
            STSwitchFace(isOn: isOn)
        }
        .buttonStyle(STPressStyle())
        .stTouchTarget()
        .accessibilityAddTraits(.isToggle)
        // 空字符串 = 不给（和原来什么都不设一样：钮里只有图形、没有字）；只动无障碍树，画面不变。
        .accessibilityLabel(Text(verbatim: label ?? ""))
        .accessibilityHint(Text(verbatim: hint ?? ""))
        .accessibilityValue(Text(verbatim: isOn ? "1" : "0"))
    }
}

/// 开关的样子（不接点按）。整行可点的列表行、自己接管点按的调用方用它。
struct STSwitchFace: View {
    var isOn: Bool

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = scheme == .light
        // 底：夜 = 开 lime / 关 #3A3A40；白天开关都是 #D6D4CC（层叠照稿，见文件头 ⚠️：稿图 16 / 16b 白天实拍开着的也是灰底黑块在右；
        // 原来这里写成白天也 lime，和稿图不符 —— 总控 11-09 按门的对照改回）
        let bg: Color = light ? ST.Color.hex(0xD6D4CC) : (isOn ? ST.Color.lime : ST.Color.hex(0x3A3A40))
        // 黑块：#888 / 白天 #8B8A85；开着一律 --black
        let knob: Color = isOn ? ST.Color.black : (light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x888888))
        Rectangle()
            .fill(knob)
            .frame(width: 16, height: 16)
            .padding(.leading, isOn ? 26 : 4)
            .padding(.top, 4)
            .frame(width: 46, height: 24, alignment: .topLeading)
            .background(bg)
            .stBorder(2, ST.Color.black)
    }
}
