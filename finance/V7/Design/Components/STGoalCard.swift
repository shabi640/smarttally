//
//  STGoalCard.swift —— kit.js `goal({ name, by, have, want, on, left, pace, done })` / kit.css `.goal`（金库里的一个存钱目标）
//
//  .goal { margin-top: 10px; background: --white; color: --black; border: 3px solid --black; padding: 10px 12px 12px }
//  .goal .h { display: flex; justify-content: space-between; align-items: center; font: 900 14px/1.2 }
//  .goal .h span { font: 400 9px/1 mono; color: #666; letter-spacing: .1em }
//  .goal .n { font: 400 28px/1 Anton; margin-top: 8px }   内容「£800 <small>/ £1,200</small>」
//  .goal .n small { font-size: 14px; color: #666 }       （同一行、按基线对齐；行高由 28 的支柱定）
//  .goal .segs { margin-top: 8px; height: 10px }   .goal .segs i { background: #E5E3DA }   .goal .segs i.on { background: --lime }
//      （[light] .segs i #E3E1D9 与 .goal .segs i 同权重、goal 那条在后 ⇒ 白天也是 #E5E3DA）
//  .goal .cap { display: flex; justify-content: space-between; font: 400 9px/1.5 mono; color: #555; margin-top: 6px; letter-spacing: .02em }
//  .goal.done { border-color: #6F8A00 }   .goal.done .segs i.on { background: #6F8A00 }
//  [data-theme="light"] .goal { box-shadow: inset 0 0 0 0 transparent }（等于没有，两种主题一样）
//  段条用 STSegments（20 格，gap 3）。
//

import SwiftUI

struct STGoalCard: View {
    var name: String
    /// 到哪天（「12.15 前」「不急」）
    var by: String
    var have: String
    var want: String
    /// 20 格里亮几格
    var on: Int
    /// 还差多少（「还差 £400」）
    var left: String
    /// 按现在的速度（「按每月 £300 · 2 个月到」）
    var pace: String
    var done: Bool = false

    init(name: String, by: String, have: String, want: String, on: Int, left: String, pace: String, done: Bool = false) {
        self.name = name; self.by = by; self.have = have; self.want = want; self.on = on
        self.left = left; self.pace = pace; self.done = done
    }

    var body: some View {
        let byType = STType.mono(9, lh: 1, em: 0.1)
        let capType = STType.mono(9, lh: 1.5, em: 0.02)
        let grey = ST.Color.hex(0x666666)
        VStack(alignment: .leading, spacing: 0) {
            STFlexRow(center: true) {
                STRich.plain(name).stType(.sans(.black, 14, lh: 1.2))
                    .stMinContentWidth(STMeasure.minContent(name, .sans(.black, 14, lh: 1.2)))
                STRich.plain(by).stType(byType).foregroundStyle(grey)
                    .stMinContentWidth(STMeasure.minContent(by, byType))
            }

            Text(numberLine).stType(.display(28, lh: 1))
                .lineLimit(1)
                .fixedSize()
                .padding(.top, 8)

            STSegments(on: on, total: 20, height: 10, gap: 3,
                       onColor: done ? ST.Color.hex(0x6F8A00) : ST.Color.lime,
                       offColor: ST.Color.hex(0xE5E3DA))
                .padding(.top, 8)

            STFlexRow {
                STRich.plain(left).stType(capType).stMinContentWidth(STMeasure.minContent(left, capType))
                STRich.plain(pace).stType(capType).stMinContentWidth(STMeasure.minContent(pace, capType))
            }
            .foregroundStyle(ST.Color.hex(0x555555))
            .padding(.top, 6)
        }
        .foregroundStyle(ST.Color.black)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 13, leading: 15, bottom: 15, trailing: 15))
        .background(ST.Color.white)
        .stBorder(3, done ? ST.Color.hex(0x6F8A00) : ST.Color.black)
        .stDefaultMargin(top: 10)
    }

    /// 「£800 」+ 小一号灰的「/ £1,200」，一个 Text（两种字号同一基线）。
    private var numberLine: AttributedString {
        var a = AttributedString(have + " ")
        var b = AttributedString("/ " + want)
        b.font = STType.display(14).font
        b.foregroundColor = ST.Color.hex(0x666666)
        a += b
        return a
    }
}
