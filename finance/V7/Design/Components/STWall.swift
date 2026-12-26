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

    /// 墙自己的宽（`onGeometryChange` 量；第一帧还没量到 = 0 = 原样排）。
    @State private var wallWidth: CGFloat = 0

    var body: some View {
        let rows = stride(from: 0, to: days.count, by: 6).map { Array($0..<min($0 + 6, days.count)) }
        let cw = STDayAmountFit.cellWidth(wallWidth: wallWidth)
        let tier = STDayAmountFit.tier(amounts: days.compactMap(\.amount), cellWidth: cw)
        VStack(spacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                // 原样那一档（英镑 / 放得下的）仍用原来的 HStack，一个像素不变（393 宽时六列的宽带小数，`STEqualColumns` 排出来第一格右缘差半个像素，
                // 英镑 393 10 账本和 final2 差 578 个像素）；放不下往下走的几档才用「六列永远等宽」。
                if tier == .original {
                    HStack(spacing: 6) {
                        ForEach(0..<6, id: \.self) { col in
                            if col < row.count {
                                cell(row[col], tier: tier, cellWidth: cw).frame(maxWidth: .infinity)
                            } else {
                                Color.clear.aspectRatio(1 / 1.08, contentMode: .fit).frame(maxWidth: .infinity)
                            }
                        }
                    }
                } else {
                    STEqualColumns(columns: 6, spacing: 6) {
                        ForEach(0..<6, id: \.self) { col in
                            if col < row.count {
                                cell(row[col], tier: tier, cellWidth: cw)
                            } else {
                                Color.clear.aspectRatio(1 / 1.08, contentMode: .fit)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { wallWidth = $0 }
        .stDefaultMargin(top: 14)
    }

    @ViewBuilder private func cell(_ i: Int, tier: STDayAmountFit.Tier, cellWidth: CGFloat) -> some View {
        let day = days[i]
        let shown = day.amount.map { STDayAmountFit.resolve($0, tier: tier, cellWidth: cellWidth) }
        let v = STDayCell(d: day.d, amount: shown?.text, state: day.state, amountSize: shown?.size ?? STDayAmountFit.fullSize,
                          amountLabel: shown.flatMap { $0.text == day.amount ? nil : day.amount }, amountLifted: tier != .original)
        if let onTap {
            Button { onTap(i) } label: { v }.buttonStyle(STPressStyle())
        } else {
            v
        }
    }
}
