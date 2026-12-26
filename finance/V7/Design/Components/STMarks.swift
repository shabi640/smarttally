//
//  STMarks.swift —— kit.js `marks(n, { next = true })` / kit.css `.marks`
//
//  .marks { display: flex; gap: 5px; margin-top: 10px; flex-wrap: wrap }
//  .marks i { width: 16px; height: 16px; background: --lime }
//  .marks i::after { left: 4px; top: 4px; width: 8px; height: 8px; border: 2px solid --black; border-width: 0 0 2px 2px;
//                    transform: rotate(-45deg) translate(1px, -2px) }   ← 一个小勾
//  .marks i.next { background: transparent; border: 2px dashed #555 }（白天 #B9B6AD）——「下一个章」的虚线格
//

import SwiftUI

struct STMarks: View {
    var n: Int
    var next: Bool = true

    @Environment(\.colorScheme) private var scheme

    init(n: Int, next: Bool = true) { self.n = n; self.next = next }

    var body: some View {
        STWrap(spacing: 5, lineSpacing: 5) {
            ForEach(0..<n, id: \.self) { _ in STMarkBox() }
            if next {
                Color.clear.frame(width: 16, height: 16)
                    .stDashedBorder(2, scheme == .light ? ST.Color.hex(0xB9B6AD) : ST.Color.hex(0x555555))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stDefaultMargin(top: 10)
    }
}

/// 一个章：16×16 荧光黄方块 + 小勾。
struct STMarkBox: View {
    var side: CGFloat = 16
    var body: some View {
        let k = side / 16
        ZStack {
            Rectangle().fill(ST.Color.lime)
            STMarkCheck()
                .stroke(ST.Color.black, style: StrokeStyle(lineWidth: 2 * k, lineCap: .butt, lineJoin: .miter))
                .frame(width: 8 * k, height: 8 * k)
                .offset(x: 1 * k, y: -2 * k)
                .rotationEffect(.degrees(-45))
        }
        .frame(width: side, height: side)
    }
}

/// ::after 的左边 + 下边两条 2px 边（画成 L 的中线：离边 1px）。
struct STMarkCheck: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let h = r.width / 8   // 1 个「CSS px」
        p.move(to: CGPoint(x: r.minX + h, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + h, y: r.maxY - h))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - h))
        return p
    }
}

/// flex-wrap: wrap 的简单折行容器（左对齐）。
struct STWrap: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0, w: CGFloat = 0
        for sv in subviews {
            let s = sv.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { y += lineH + lineSpacing; x = 0; lineH = 0 }
            x += s.width + spacing; lineH = max(lineH, s.height); w = max(w, x - spacing)
        }
        return CGSize(width: proposal.width ?? w, height: y + lineH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineH: CGFloat = 0
        for sv in subviews {
            let s = sv.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { y += lineH + lineSpacing; x = bounds.minX; lineH = 0 }
            sv.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(s))
            x += s.width + spacing; lineH = max(lineH, s.height)
        }
    }
}
