//
//  STSegments.swift —— kit.js `segs(on, total = 20)` / kit.css `.segs`
//
//  .segs { display: grid; grid-template-columns: repeat(20, 1fr); gap: 3px; margin-top: 10px; height: 14px }
//  .segs i { background: #2E2E34 }   .segs i.on { background: --lime }
//  白天：.segs i { background: #E3E1D9 }
//  别处的变体（参数给出来，默认值 = .segs 本身）：
//    .pwr .segs { margin-top: 8px; height: 10px }   .pwr.low .segs i.on { background: --orange }
//    .goal .segs { margin-top: 8px; height: 10px }  .goal .segs i { background: #E5E3DA }  .goal.done .segs i.on { background: #6F8A00 }
//  电力 / 金库都是「段」不是百分比：on = 亮几格。
//

import SwiftUI

struct STSegments: View {
    var on: Int
    var total: Int = 20
    var height: CGFloat = 14
    var gap: CGFloat = 3
    /// nil = 默认 lime
    var onColor: Color?
    /// nil = 跟主题（#2E2E34 / 白天 #E3E1D9）
    var offColor: Color?

    @Environment(\.colorScheme) private var scheme

    init(on: Int, total: Int = 20, height: CGFloat = 14, gap: CGFloat = 3, onColor: Color? = nil, offColor: Color? = nil) {
        self.on = on; self.total = total; self.height = height; self.gap = gap; self.onColor = onColor; self.offColor = offColor
    }

    var body: some View {
        let off = offColor ?? (scheme == .light ? ST.Color.hex(0xE3E1D9) : ST.Color.hex(0x2E2E34))
        let lit = onColor ?? ST.Color.lime
        HStack(spacing: gap) {
            ForEach(0..<total, id: \.self) { i in
                Rectangle().fill(i < on ? lit : off).frame(maxWidth: .infinity)
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 10)
    }
}
