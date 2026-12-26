//
//  STChartBox.swift —— kit.js `chartbox(h, r, body)` / kit.css `.chartbox`（图表印在一张纸上）
//
//  .chartbox { margin-top: 10px; background: --white; color: --black; border: 3px solid --black; padding: 10px 14px 12px }
//  .chartbox .h { display: flex; justify-content: space-between; font: 700 9px/1 mono; letter-spacing: .18em; color: #666;
//                 text-transform: uppercase; margin-bottom: 10px }
//  没有白天覆盖（纸白两种主题一样）。英文标题长，两段放不下时按 flex-shrink 收窄、段内折行（51 屏英文稿就是两行）。
//

import SwiftUI

struct STChartBox<Content: View>: View {
    var title: String
    var right: String?
    var content: Content

    init(title: String, right: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.right = right; self.content = content()
    }

    var body: some View {
        let h = STType.mono(9, bold: true, lh: 1, em: 0.18, upper: true)
        VStack(alignment: .leading, spacing: 0) {
            STFlexRow {
                STRich.plain(title).stType(h).stMinContentWidth(STMeasure.minContent(title, h))
                if let right, !right.isEmpty {
                    STRich.plain(right).stType(h).stMinContentWidth(STMeasure.minContent(right, h))
                }
            }
            .foregroundStyle(ST.Color.hex(0x666666))
            .padding(.bottom, 10)
            content
        }
        .foregroundStyle(ST.Color.black)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 13, leading: 17, bottom: 15, trailing: 17))
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .stDefaultMargin(top: 10)
    }
}
