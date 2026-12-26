//
//  STConfetti.swift —— kit.js `pops()` / kit.css `.pops`（打出小票时的纸屑）
//
//  .pops { position: absolute; inset: 0; pointer-events: none }
//  .pops i { position: absolute; 8×8; background: --lime }
//  .pops i:nth-child(3n) { background: --white }   .pops i:nth-child(4n) { background: --orange; width: 12px; height: 4px }
//  22 片，第 i 片（从 0 数）：left = (i × 41 + 9) % 100 %，top = (i × 59 + 5) % 40 + 4 %，rotate((i × 37) % 90 deg)（kit.js）
//  nth-child 从 1 数：第 i 片是第 i + 1 个孩子。
//

import SwiftUI

struct STConfetti: View {
    var count: Int = 22
    var body: some View {
        GeometryReader { g in
            ForEach(0..<count, id: \.self) { i in
                let n = i + 1
                let orange = n % 4 == 0
                let white = !orange && n % 3 == 0
                Rectangle()
                    .fill(orange ? ST.Color.orange : (white ? ST.Color.white : ST.Color.lime))
                    .frame(width: orange ? 12 : 8, height: orange ? 4 : 8)
                    .rotationEffect(.degrees(Double((i * 37) % 90)))
                    .position(x: g.size.width * CGFloat((i * 41 + 9) % 100) / 100 + (orange ? 6 : 4),
                              y: g.size.height * CGFloat((i * 59 + 5) % 40 + 4) / 100 + (orange ? 2 : 4))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
