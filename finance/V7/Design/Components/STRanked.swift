//
//  STRanked.swift —— kit.js `ranked(parts)` / kit.css `.ranked` `.rk`（占比旁边那一列：按大小排的行）
//
//  .ranked { flex: 1; display: flex; flex-direction: column; justify-content: space-between; gap: 4px }
//  .rk { display: grid; grid-template-columns: 10px 62px 1fr 44px 26px; gap: 6px; align-items: center; font: 400 10px/1 mono; color: #0C0C0E }
//  .rk > i { width: 10px; height: 10px; border: 1px solid #0C0C0E }          inline background = SHARE_C[i]
//  .rk b { font: 700 11px/1; white-space: nowrap; overflow: hidden }
//  .rk .bar { height: 8px; background: #E8E6DF }   .rk .bar i { height: 100%; width: pct%; background: SHARE_C[i] }
//  .rk .a { text-align: right }   .rk .p { text-align: right; color: #666 }
//  英文：.rk { grid-template-columns: 10px 74px 1fr 44px 26px }
//  在 .share 里被拉到和分段柱一样高（align-items: stretch），行与行之间 space-between、至少隔 4。
//

import SwiftUI

struct STRanked: View {
    var parts: [STSharePart]

    @Environment(\.stEnglish) private var en

    init(parts: [STSharePart]) { self.parts = parts }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                if i > 0 { Spacer(minLength: 4) }
                row(p, i)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func row(_ p: STSharePart, _ i: Int) -> some View {
        let fill = ST.Color.shareFill[min(i, ST.Color.shareFill.count - 1)]
        let mono = STType.mono(10, lh: 1)
        return HStack(alignment: .center, spacing: 6) {
            fill.frame(width: 10, height: 10).stBorder(1, ST.Color.black)
            Text(verbatim: p.name)
                .stType(.sans(.bold, 11, lh: 1))
                .stClipLine()
                .frame(width: en ? 74 : 62)
            ST.Color.hex(0xE8E6DF)
                .frame(height: 8)
                .overlay(alignment: .leading) {
                    GeometryReader { g in
                        fill.frame(width: g.size.width * CGFloat(min(max(p.pct, 0), 100)) / 100)
                    }
                }
                .frame(maxWidth: .infinity)
            Text(verbatim: p.amount)
                .stType(mono)
                .lineLimit(1)
                .fixedSize()
                .frame(width: 44, alignment: .trailing)
            Text(verbatim: "\(p.pct)%")
                .stType(mono)
                .foregroundStyle(ST.Color.hex(0x666666))
                .lineLimit(1)
                .fixedSize()
                .frame(width: 26, alignment: .trailing)
        }
        .foregroundStyle(ST.Color.black)
    }
}
