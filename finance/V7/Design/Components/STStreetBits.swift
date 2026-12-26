//
//  STStreetBits.swift —— 街上的小东西：邮筒 / 长椅 / 街口的牌子 / 人行道
//
//  .postbox { 14×42; background: #C0392B; border: 2px solid #000; border-radius: 7px 7px 0 0 }
//  .postbox i { left: 2px; right: 2px; top: 11px; height: 3px; background: #000 }                ← 投信口
//  .bench { 30×12; margin-bottom: 2px; background: #555; border-top: 3px solid #777 }            白天 background #8B8A85
//  .bench::before / ::after { bottom: -4px; 3×4; background: #555; left: 4px / right: 4px }     ← 两条腿（白天规则没覆盖腿，仍 #555）
//  .plaque { margin-top: 6px; background: --white; color: --black; border: 2px solid --black; padding: 4px 8px;
//            display: flex; justify-content: space-between; gap: 8px; font: 700 8px/1.3 mono; letter-spacing: .06em }  英文 span .04em
//  .curb { height: 7px; background: repeating-linear-gradient(90deg, #4A4A52 0 12px, #2A2A2E 12px 24px); border-top: 3px solid #6A6A72 }
//        白天：#B9B6AD / #D6D4CC，border-top #8B8A85
//  （「一个组件一个文件」的例外：这四样都是十几行的街景零件，放一起好对照。）
//

import SwiftUI

struct STPostbox: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            UnevenRoundedRectangle(topLeadingRadius: 7, topTrailingRadius: 7)
                .fill(ST.Color.hex(0xC0392B))
            UnevenRoundedRectangle(topLeadingRadius: 7, topTrailingRadius: 7)
                .strokeBorder(ST.Color.hex(0x000000), lineWidth: 2)
            Rectangle().fill(ST.Color.hex(0x000000)).frame(width: 6, height: 3).offset(x: 4, y: 13)
        }
        .frame(width: 14, height: 42)
    }
}

struct STBench: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let light = scheme == .light
        ZStack(alignment: .topLeading) {
            Rectangle().fill(light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x555555))
            Rectangle().fill(ST.Color.hex(0x777777)).frame(height: 3)
            Rectangle().fill(ST.Color.hex(0x555555)).frame(width: 3, height: 4).offset(x: 4, y: 12)
            Rectangle().fill(ST.Color.hex(0x555555)).frame(width: 3, height: 4).offset(x: 23, y: 12)
        }
        .frame(width: 30, height: 12, alignment: .topLeading)
        .padding(.bottom, 2)
    }
}

/// 街口的牌子：「SINCE 08.01 · 116 天 / 1,318 张 · 86 封 / 东西 11 / 32」。
struct STPlaque: View {
    var parts: [String]
    @Environment(\.stEnglish) private var en
    init(parts: [String]) { self.parts = parts }
    var body: some View {
        let t = STType.mono(8, bold: true, lh: 1.3, em: en ? 0.04 : 0.06)
        STFlexRow(gap: 8) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, s in
                STRich.plain(s)
                    .stType(t)
                    .stMinContentWidth(STMeasure.minContent(s, t))
            }
        }
        .foregroundStyle(ST.Color.black)
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ST.Color.white)
        .stBorder(2, ST.Color.black)
        .stDefaultMargin(top: 6)
    }
}

/// 人行道（.curb）：7 高，上 3px 边，下面 12px 一段的条纹。
struct STCurb: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let light = scheme == .light
        VStack(spacing: 0) {
            Rectangle().fill(light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x6A6A72)).frame(height: 3)
            STBands(a: light ? ST.Color.hex(0xB9B6AD) : ST.Color.hex(0x4A4A52),
                    b: light ? ST.Color.hex(0xD6D4CC) : ST.Color.hex(0x2A2A2E), width: 12)
                .frame(height: 4)
        }
        .frame(maxWidth: .infinity)
    }
}
