//
//  STStampCounter.swift —— kit.js `stamps(n, bars = 7)` / kit.css `.stm`
//
//  页眉右上的章：十根小柱（离下一件装饰还差多少）+ 数字 + 「章」。
//  .stm { display: inline-flex; align-items: flex-end; gap: 6px }
//  .stm .bars { display: flex; gap: 2px; align-items: flex-end; height: 20px; margin-bottom: 1px }
//  .stm .bars i { width: 4px; background: --lime }  高 = 6 + i × 1.5（kit.js）  .off { background: --line }
//  .stm b { font: 400 24px/1 Anton; letter-spacing: .02em }
//  .stm small { font: 700 11px/1; letter-spacing: .1em; color: --ink-2; margin-bottom: 3px }   「章」/ 英文 stamps
//

import SwiftUI

struct STStampCounter: View {
    /// 已格式化的章数（「1,318」）
    var n: String
    var bars: Int = 7

    @Environment(\.stEnglish) private var en

    init(n: String, bars: Int = 7) { self.n = n; self.bars = bars }
    init(n: Int, bars: Int = 7) { self.n = n.formatted(.number.locale(Locale(identifier: "en_GB"))); self.bars = bars }

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<10, id: \.self) { i in
                    Rectangle()
                        .fill(i < bars ? ST.Color.lime : ST.Color.line)
                        .frame(width: 4, height: 6 + CGFloat(i) * 1.5)
                }
            }
            .frame(height: 20, alignment: .bottom)
            .padding(.bottom, 1)
            Text(verbatim: n)
                .stType(.display(24, lh: 1, em: 0.02))
                .foregroundStyle(ST.Color.ink)
                .fixedSize()
            Text(verbatim: en ? "stamps" : "章")
                .stType(.sans(.bold, 11, lh: 1, em: 0.1))
                .foregroundStyle(ST.Color.ink2)
                .fixedSize()
                .padding(.bottom, 3)
        }
    }
}
