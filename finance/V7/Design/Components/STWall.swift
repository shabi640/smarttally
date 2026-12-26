//
//  STWall.swift —— kit.js `wall(days)` / kit.css `.wall`（账本：一天一格的墙）
//
//  .wall { margin-top: 14px; display: grid; grid-template-columns: repeat(6, 1fr); gap: 6px }
//  格子见 STDayCell（aspect-ratio 1 / 1.08 ⇒ 6 列铺满时格高 = 格宽 × 1.08）。
//

import SwiftUI

/// 墙上的一格（kit.js day 的参数）。
struct STWallDay: Hashable, Sendable {
    var d: String
    var amount: String?
    var state: Set<STDayState>

    init(d: String, amount: String? = nil, state: Set<STDayState> = []) {
        self.d = d; self.amount = amount; self.state = state
    }
    init(d: Int, amount: String? = nil, state: Set<STDayState> = []) {
        self.init(d: String(d), amount: amount, state: state)
    }
}

struct STWall: View {
    var days: [STWallDay]
    /// 点一格（nil = 只展示）；参数是那一格在 days 里的下标
    var onTap: ((Int) -> Void)?

    init(days: [STWallDay], onTap: ((Int) -> Void)? = nil) {
        self.days = days; self.onTap = onTap
    }

    var body: some View {
        let rows = stride(from: 0, to: days.count, by: 6).map { Array($0..<min($0 + 6, days.count)) }
        VStack(spacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 6) {
                    ForEach(0..<6, id: \.self) { col in
                        if col < row.count {
                            cell(row[col]).frame(maxWidth: .infinity)
                        } else {
                            Color.clear.aspectRatio(1 / 1.08, contentMode: .fit).frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 14)
    }

    @ViewBuilder private func cell(_ i: Int) -> some View {
        let day = days[i]
        let v = STDayCell(d: day.d, amount: day.amount, state: day.state)
        if let onTap {
            Button { onTap(i) } label: { v }.buttonStyle(STPressStyle())
        } else {
            v
        }
    }
}
