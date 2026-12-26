//
//  STBlackBlock.swift —— kit.js `blk({ k, right, big, side, capL, capR, body })` / kit.css `.blk`
//
//  .blk { margin-top: 14px; background: --black; color: --white; border: 3px solid --black; padding: 12px 14px 12px;
//         box-shadow: var(--shadow-pop) }                                   ← 6,6 硬阴影：夜街 lime / 白天 #0C0C0E
//  .blk .k { font: 400 11px/1 mono; letter-spacing: .24em; color: --lime; flex; space-between; align-items: center }
//  .blk .v { display: flex; align-items: baseline; gap: 12px; margin-top: 8px }
//  .blk .v b { font: 400 54px/1 Anton; letter-spacing: .01em }   .v b.ph { color: #555 }（白天 #B9B6AD）
//  .blk .v > span { font: 400 11px/1.55 mono; color: #BDBDB5 }
//  .blk .cap { margin-top: 8px; font: 400 10px/1.5 mono; color: #BDBDB5; flex; space-between; letter-spacing: .04em; gap: 10px }
//  .blk .cap b { color: --white; font-weight: 400 }
//  白天：.blk { background: #FFFFFF; color: --black; border-color: --black }；.k → --lime-text；.v > span / .cap → #4F4E4A；.cap b → --black
//  英文：.blk .k letter-spacing .14em
//  里面的 body（章的小方块、20 格条、按钮）按 CSS 块级流排（STFlow：各自的 margin-top）。
//

import SwiftUI

struct STBlackBlock<Right: View, Body: View>: View {
    var k: String
    var big: String
    /// 大数是占位（灰）：.v b.ph
    var bigPlaceholder: Bool = false
    /// 大数右边的小字（可多行，"\n" 换行）
    var side: String?
    var side2: [String] = []
    var capL: STStripPart?
    var capR: STStripPart?
    var right: Right
    var content: Body

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    init(k: String, big: String, bigPlaceholder: Bool = false, side: String? = nil,
         capL: STStripPart? = nil, capR: STStripPart? = nil,
         @ViewBuilder right: () -> Right, @ViewBuilder body: () -> Body) {
        self.k = k; self.big = big; self.bigPlaceholder = bigPlaceholder; self.side = side
        self.capL = capL; self.capR = capR; self.right = right(); self.content = body()
    }

    var body: some View {
        let light = scheme == .light
        let capColor = light ? ST.Color.hex(0x4F4E4A) : ST.Color.hex(0xBDBDB5)
        let capBold = light ? ST.Color.black : ST.Color.white
        STFlow {
            HStack(alignment: .center, spacing: 0) {
                Text(verbatim: k)
                    .stType(.mono(11, lh: 1, em: en ? 0.14 : 0.24))
                    .foregroundStyle(light ? ST.Color.limeText : ST.Color.lime)
                    .lineLimit(1)
                    .fixedSize()
                Spacer(minLength: 8)
                right
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(verbatim: big)
                    .stType(.display(54, lh: 1, em: 0.01))
                    .foregroundStyle(bigPlaceholder ? (light ? ST.Color.hex(0xB9B6AD) : ST.Color.hex(0x555555)) : (light ? ST.Color.black : ST.Color.white))
                    .lineLimit(1)
                    .fixedSize()
                if let side {
                    STRich.plain(side)
                        .stType(.mono(11, lh: 1.55))
                        .foregroundStyle(capColor)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .stDefaultMargin(top: 8)
            content
            if capL != nil || capR != nil {
                STFlexRow(gap: 10) {
                    capText(capL ?? "", capColor, capBold)
                    capText(capR ?? "", capColor, capBold)
                }
                .stDefaultMargin(top: 8)
            }
        }
        .padding(.top, 15)
        .padding(.bottom, 15)
        .padding(.horizontal, 17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(light ? ST.Color.pureWhite : ST.Color.black)
        .stBorder(3, ST.Color.black)
        .stPopShadow()
        .stDefaultMargin(top: 14)
    }

    private func capText(_ p: STStripPart, _ c: Color, _ b: Color) -> some View {
        let t = STType.mono(10, lh: 1.5, em: 0.04)
        return STRich.text(STRich.runs(p.text, bold: p.bold), boldColor: b)
            .stType(t)
            .foregroundStyle(c)
            .stMinContentWidth(STMeasure.minContent(p.text, t))
    }
}

extension STBlackBlock where Body == EmptyView {
    init(k: String, big: String, bigPlaceholder: Bool = false, side: String? = nil,
         capL: STStripPart? = nil, capR: STStripPart? = nil, @ViewBuilder right: () -> Right) {
        self.init(k: k, big: big, bigPlaceholder: bigPlaceholder, side: side, capL: capL, capR: capR, right: right, body: { EmptyView() })
    }
}

extension STBlackBlock where Right == EmptyView, Body == EmptyView {
    init(k: String, big: String, bigPlaceholder: Bool = false, side: String? = nil,
         capL: STStripPart? = nil, capR: STStripPart? = nil) {
        self.init(k: k, big: big, bigPlaceholder: bigPlaceholder, side: side, capL: capL, capR: capR, right: { EmptyView() }, body: { EmptyView() })
    }
}
