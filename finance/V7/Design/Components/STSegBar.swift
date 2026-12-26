//
//  STSegBar.swift —— kit.js `segbar(parts)` / kit.css `.segbar`（占比：一根分段的高柱，方角的世界里不放饼）
//
//  .segbar { width: 118px; flex: none; display: flex; flex-direction: column; border: 2px solid #0C0C0E; min-height: 230px }
//  .segbar .sg { display: flex; flex-direction: column; justify-content: center; align-items: center; min-height: 5px;
//                border-bottom: 2px solid #F4F3EE; overflow: hidden; text-align: center }      inline: flex: <pct>; background / color = SHARE_C / SHARE_T[i]
//  .segbar .sg:last-child { border-bottom: 0 }
//  .segbar .sg b { font: 900 11px/1.2; letter-spacing: .1em }   .segbar .sg span { font: 400 8px/1.4 mono }   「£1,228 · 57%」
//  pct < 10 的段只留色块（kit.js：p.pct >= 10 才写字）。颜色按序号取 ST.Color.shareFill / shareText（kit.js SHARE_C / SHARE_T）。
//  段高 = flex: <pct> 0 0%（flex-basis 0、border-box）：底 = 自己的下边 2（最后一段 0），剩余按 pct 分；
//  分到不足 min-height 5 的段钉在 5、其余重分（Flexbox §9.7）⇒ 51 屏 226 内高分成 123.56 / 40.39 / 25.46 / 10.53×3 / 5（稿图实测对上）。
//

import SwiftUI

/// 占比的一项（kit.js { n, amt, pct }）。
struct STSharePart: Hashable, Sendable {
    var name: String
    /// 已格式化的钱数（「£1,228」）
    var amount: String
    /// 百分比（整数，「57」）
    var pct: Int

    init(name: String, amount: String, pct: Int) {
        self.name = name; self.amount = amount; self.pct = pct
    }
}

struct STSegBar: View {
    var parts: [STSharePart]

    init(parts: [STSharePart]) { self.parts = parts }

    var body: some View {
        STSegBarLayout(pcts: parts.map { CGFloat(max(0, $0.pct)) }) {
            ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                segment(p, i, last: i == parts.count - 1)
            }
        }
        .padding(2)
        .frame(width: 118)
        .stBorder(2, ST.Color.black)
    }

    private func segment(_ p: STSharePart, _ i: Int, last: Bool) -> some View {
        let fill = ST.Color.shareFill[min(i, ST.Color.shareFill.count - 1)]
        let ink = ST.Color.shareText[min(i, ST.Color.shareText.count - 1)]
        return VStack(spacing: 0) {
            ZStack {
                fill
                if p.pct >= 10 {
                    VStack(spacing: 0) {
                        STRich.plain(p.name)
                            .stType(.sans(.black, 11, lh: 1.2, em: 0.1))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        STRich.plain("\(p.amount) · \(p.pct)%")
                            .stType(.mono(8, lh: 1.4))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(ink)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            if !last {
                ST.Color.white.frame(height: 2)
            }
        }
    }
}

/// 竖排各段：高度按 flex-grow 分（见文件头），总高 = 提议高（.share 里被拉伸）或至少 226（min-height 230 − 上下边 2×2）。
struct STSegBarLayout: Layout {
    var pcts: [CGFloat]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 114, height: max(226, proposal.height ?? 226))
    }

    func heights(_ H: CGFloat) -> [CGFloat] {
        let n = pcts.count
        guard n > 0 else { return [] }
        let base: [CGFloat] = (0..<n).map { $0 < n - 1 ? 2 : 0 }
        var target = (0..<n).map { max(base[$0], 5) }
        var frozen = (0..<n).map { pcts[$0] <= 0 }
        for _ in 0...n {
            var used: CGFloat = 0, grow: CGFloat = 0
            for i in 0..<n {
                if frozen[i] { used += target[i] } else { used += base[i]; grow += pcts[i] }
            }
            guard grow > 0 else { break }
            let free = H - used
            var violation: CGFloat = 0
            var clamped = Array(repeating: false, count: n)
            for i in 0..<n where !frozen[i] {
                let t = base[i] + free * pcts[i] / grow
                if t < 5 { target[i] = 5; violation += 5 - t; clamped[i] = true } else { target[i] = t }
            }
            if violation > 0 {
                for i in 0..<n where clamped[i] { frozen[i] = true }
            } else {
                break
            }
        }
        return target
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let hs = heights(bounds.height)
        var y = bounds.minY
        for (i, sv) in subviews.enumerated() where i < hs.count {
            sv.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading,
                     proposal: ProposedViewSize(width: bounds.width, height: hs[i]))
            y += hs[i]
        }
    }
}
