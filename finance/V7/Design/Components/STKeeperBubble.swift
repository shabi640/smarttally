//
//  STKeeperBubble.swift —— kit.js `sk(text, { paper })` / kit.css `.sk`
//
//  .sk { margin-top: 12px; display: flex; gap: 10px; align-items: flex-start }
//  .sk .av { 40×40; background: --black; color: --lime; font: 400 17px/1 Anton; border: 2px solid --lime }   「掌」/ 英文「K」
//  .sk .bx { flex: 1; background: --black; color: --white; padding: 10px 12px; font: 500 13px/1.55; border: 2px solid --black }
//  .sk .bx b { color: --lime; font-weight: 900 }
//  .sk .bx::before { left: -9px; top: 12px; border: 7px solid transparent; border-right-color: --black; border-left: 0 }  ← 左三角
//  .sk.paper .bx { background: --white; color: --black; border-color: --black }   .paper .bx b { color: --black }
//  白天：.sk .bx { background: #FFFFFF; color: --black; border-color: --black }；.bx b → --lime-text；.sk.paper .bx { background: #F1EFE8 }
//

import SwiftUI

struct STKeeperBubble: View {
    var text: STStripPart
    var paper: Bool = false

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    init(text: STStripPart, paper: Bool = false) { self.text = text; self.paper = paper }
    init(_ text: String, bold: [String] = [], paper: Bool = false) { self.text = STStripPart(text, bold: bold); self.paper = paper }

    var body: some View {
        let light = scheme == .light
        let bg: Color = paper ? (light ? ST.Color.hex(0xF1EFE8) : ST.Color.white) : (light ? ST.Color.pureWhite : ST.Color.black)
        let fg: Color = (paper || light) ? ST.Color.black : ST.Color.white
        // 白天的纸白气泡加粗也是 --lime-text：kit.css `[data-theme="light"] .sk .bx b`（402 行）与 `.sk.paper .bx b`（240 行）权重相同、前者写在后面，所以前者赢。
        // （A3 交付时指出，总控 11-11 改；原来白天纸白一律黑。影响 90 的空状态与 07 / 18 掌柜带路页的白天版。）
        let boldColor: Color = light ? ST.Color.limeText : (paper ? ST.Color.black : ST.Color.lime)
        HStack(alignment: .top, spacing: 10) {
            STKeeperAvatar(side: 40, size: 17)
            STRich.text(STRich.runs(text.text, bold: text.bold), boldFont: STType.sans(.black, 13, lh: 1.55).font, boldColor: boldColor)
                .stType(.sans(.medium, 13, lh: 1.55))
                .foregroundStyle(fg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
                .padding(.horizontal, 14)
                .background(bg)
                .stBorder(2, ST.Color.black)
                .overlay(alignment: .topLeading) {
                    STLeftTriangle().fill(ST.Color.black).frame(width: 7, height: 14).offset(x: -7, y: 14)
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stDefaultMargin(top: 12)
    }
}

/// 掌柜头像（.sk .av / .aibar .av 的方块版）：黑底荧光黄「掌」/「K」+ 2px 荧光黄边。
struct STKeeperAvatar: View {
    var side: CGFloat = 40
    var size: CGFloat = 17
    var border: CGFloat = 2
    @Environment(\.stEnglish) private var en
    var body: some View {
        Text(verbatim: en ? "K" : "掌")
            .stType(.display(size, lh: 1))
            .foregroundStyle(ST.Color.lime)
            .frame(width: side, height: side)
            .background(ST.Color.black)
            .stBorder(border, ST.Color.lime)
    }
}

/// 朝左的实心三角（CSS border 三角：左 0、右 7、上下各 7 透明）。
struct STLeftTriangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.midY))
        p.closeSubpath()
        return p
    }
}
