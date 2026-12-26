//
//  STLamp.swift —— kit.js `lamp(lit, style)` / kit.css `.lamp`（路灯：街上两盏，样式可换）
//
//  .lamp { width: 14px; height: 126px }
//  .lamp .post { left: 5px; bottom: 0; width: 4px; height: 112px; background: #555 }          白天 #8B8A85
//  .lamp .head { left: 1px; top: 6px; width: 12px; height: 10px; background: #666 }            白天 #B9B6AD
//  .lamp.lit .head { background: --lime; box-shadow: 0 0 10px rgba(216,255,42,.8) }          白天：--lime + 2px 黑边
//  .lamp.gas .head { 12×14; top: 2px; left: 1px; background: transparent; border: 2px solid #777 }   白天边 #8B8A85
//  .lamp.gas.lit .head { border-color: --lime; background: rgba(216,255,42,.4); 发光同上 }   白天：黑边 + --lime 底
//  .lamp.lit .glow { left: -17px; top: -10px; 48×48; 圆; radial-gradient(rgba(216,255,42,.42), rgba(216,255,42,0) 70%) }
//  叠放次序：glow → head → post（灯杆压在灯头下沿上）。
//  ⚠️ kit.css 只定义了 classic（默认）和 gas 两种；目录里另有球形灯（lampB）、霓虹管（lampN）、挂灯（lampH），
//     这三种的街景画法稿图里没有 —— 按目录图标的形状补的（globe 圆灯头、neon 竖灯管、hanging 横臂吊灯），见 DESIGN-NOTES。
//

import SwiftUI

struct STLamp: View {
    enum Style: String, CaseIterable, Hashable, Sendable { case classic, gas, globe, neon, hanging }

    var lit: Bool = true
    var style: Style = .classic

    @Environment(\.colorScheme) private var scheme

    init(lit: Bool = true, style: Style = .classic) { self.lit = lit; self.style = style }

    var body: some View {
        let light = scheme == .light
        ZStack(alignment: .topLeading) {
            if lit {
                Circle()
                    .fill(RadialGradient(colors: [ST.Color.hex(0xD8FF2A, 0.42), ST.Color.hex(0xD8FF2A, 0)],
                                         center: .center, startRadius: 0, endRadius: 24 * 0.7))
                    .frame(width: 48, height: 48)
                    .offset(x: -17, y: style == .hanging ? -6 : -10)
            }
            head
            Rectangle()
                .fill(light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x555555))
                .frame(width: 4, height: 112)
                .offset(x: 5, y: 14)
            if style == .hanging {
                // 挂灯：灯杆顶上一根横臂（向右 6），灯头吊在臂下（补的样式）
                Rectangle().fill(light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x555555)).frame(width: 9, height: 3).offset(x: 5, y: 12)
            }
        }
        .frame(width: 14, height: ST.M.lampHeight, alignment: .topLeading)
    }

    @ViewBuilder private var head: some View {
        let light = scheme == .light
        let off: Color = light ? ST.Color.hex(0xB9B6AD) : ST.Color.hex(0x666666)
        let glow = ST.Color.hex(0xD8FF2A, 0.8)
        switch style {
        case .classic:
            Rectangle()
                .fill(lit ? ST.Color.lime : off)
                .overlay { if lit && light { Rectangle().strokeBorder(ST.Color.black, lineWidth: 2) } }
                .frame(width: 12, height: 10)
                .stIf(lit) { $0.stGlow(glow, blur: 10) }
                .offset(x: 1, y: 6)
        case .gas:
            Rectangle()
                .fill(lit ? (light ? ST.Color.lime : ST.Color.hex(0xD8FF2A, 0.4)) : Color.clear)
                .overlay {
                    Rectangle().strokeBorder(lit ? (light ? ST.Color.black : ST.Color.lime) : (light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x777777)), lineWidth: 2)
                }
                .frame(width: 12, height: 14)
                .stIf(lit) { $0.stGlow(glow, blur: 10) }
                .offset(x: 1, y: 2)
        case .globe:
            Circle()
                .fill(lit ? ST.Color.lime : off)
                .overlay { if lit && light { Circle().strokeBorder(ST.Color.black, lineWidth: 2) } }
                .frame(width: 12, height: 12)
                .stIf(lit) { $0.stGlow(glow, blur: 10) }
                .offset(x: 1, y: 3)
        case .neon:
            RoundedRectangle(cornerRadius: 3)
                .fill(lit ? ST.Color.lime : off)
                .frame(width: 6, height: 14)
                .stIf(lit) { $0.stGlow(glow, blur: 10) }
                .offset(x: 4, y: 1)
        case .hanging:
            Rectangle()
                .fill(lit ? ST.Color.lime : off)
                .overlay { if lit && light { Rectangle().strokeBorder(ST.Color.black, lineWidth: 2) } }
                .frame(width: 8, height: 10)
                .stIf(lit) { $0.stGlow(glow, blur: 10) }
                .offset(x: 8, y: 15)
        }
    }
}
