//
//  STAnswerBlock.swift —— kit.css `.ans`（掌柜问答的答案块，15 屏）
//
//  .ans { margin-top: 12px; background: --black; color: --white; border: 3px solid --black; padding: 12px 14px 14px; box-shadow: var(--shadow-pop) }
//  .ans .k { font: 400 10px/1 mono; letter-spacing: .24em; color: --lime }        英文 .14em
//  .ans .n { margin-top: 8px; font: 400 56px/1 Anton; color: --lime; letter-spacing: .01em }
//  .ans .s { margin-top: 8px; font: 500 13px/1.6; color: #E4E2DA }   .s b { color: --white; font-weight: 900 }
//  白天：.ans { background: #FFFFFF; color: --black; border-color: --black }；.k → --lime-text；.n → --black；.s → #4F4E4A；.s b → --black
//  钱数和小票，不出百分比。
//

import SwiftUI

struct STAnswerBlock: View {
    var k: String
    var big: String?
    var text: STStripPart

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    init(k: String, big: String? = nil, text: STStripPart) { self.k = k; self.big = big; self.text = text }

    var body: some View {
        let light = scheme == .light
        STFlow {
            Text(verbatim: k)
                .stType(.mono(10, lh: 1, em: en ? 0.14 : 0.24))
                .foregroundStyle(light ? ST.Color.limeText : ST.Color.lime)
            if let big {
                Text(verbatim: big)
                    .stType(.display(56, lh: 1, em: 0.01))
                    .foregroundStyle(light ? ST.Color.black : ST.Color.lime)
                    .lineLimit(1)
                    .fixedSize()
                    .stDefaultMargin(top: 8)
            }
            STRich.text(STRich.runs(text.text, bold: text.bold), boldFont: STType.sans(.black, 13, lh: 1.6).font,
                        boldColor: light ? ST.Color.black : ST.Color.white)
                .stType(.sans(.medium, 13, lh: 1.6))
                .foregroundStyle(light ? ST.Color.hex(0x4F4E4A) : ST.Color.hex(0xE4E2DA))
                .stDefaultMargin(top: 8)
        }
        .padding(.top, 15)
        .padding(.bottom, 17)
        .padding(.horizontal, 17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(light ? ST.Color.pureWhite : ST.Color.black)
        .stBorder(3, ST.Color.black)
        .stPopShadow()
        .stDefaultMargin(top: 12)
    }
}
