//
//  STSkyLights.swift —— kit.js `sky({ lit = 2, of = 4, label })` / kit.css `.sky`（天上：这个月的装饰，分四段点亮）
//
//  .sky { position: relative; height: 20px; margin: 0 -2px 36px; display: flex; justify-content: space-between;
//         align-items: flex-start; padding: 0 8px }
//  .sky .wire { left: 0; right: 0; top: 2px; height: 12px; border-bottom: 2px solid #777;
//               border-radius: 0 0 50% 50% / 0 0 100% 100% }      ← 下垂的电线（半个椭圆的下边，两头细中间 2px）  白天 #8B8A85
//  .sky .b { 9×9; 圆; background: #2A2A2E; border: 2px solid #444; margin-top: 9px }    白天 #E3E1D9 / #B9B6AD
//  .sky .b.on { --lime 底边; box-shadow: 0 0 10px rgba(216,255,42,.85) }
//  .b.on.c1 { --white; 0 0 10px rgba(255,255,255,.7) }   .b.on.c2 { --orange; 0 0 10px rgba(255,107,26,.8) }
//  .sky .n { right: 2px; top: 24px; font: 700 8px/1 mono; letter-spacing: .12em; color: --ink-3 }
//  ⚠️ 稿图 01-light 里白天亮着的 c0（荧光黄）被白天规则盖回灰底灰边、只留光晕（同特异度后写的赢）；
//     ✅ 总控 11-09 拍板按 kit.css 意图：白天亮着也是荧光黄实心 + 光晕（01-light 那几颗会和 PNG 不同，以拍板为准）。
//  灯泡数 = of × 3，前 lit × 3 个亮，颜色按 i % 3 轮换（kit.js）。
//  外边距 0 −2px 36px：横向伸出街两边各 2，这里自己处理（.padding(.horizontal, -2)）；下 36 用 stDefaultMargin。
//

import SwiftUI

struct STSkyLights: View {
    var lit: Int
    var of: Int = 4
    var label: String

    @Environment(\.colorScheme) private var scheme

    init(lit: Int, of: Int = 4, label: String) { self.lit = lit; self.of = of; self.label = label }

    var body: some View {
        let light = scheme == .light
        ZStack(alignment: .topLeading) {
            STSkyWire()
                .fill(light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x777777))
                .frame(height: 12)
                .offset(y: 2)
            HStack(spacing: 0) {
                ForEach(0..<(of * 3), id: \.self) { i in
                    if i > 0 { Spacer(minLength: 0) }
                    bulb(on: i < lit * 3, c: i % 3)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 9)
        }
        .frame(height: 20, alignment: .top)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            Text(verbatim: label)
                .stType(.mono(8, bold: true, lh: 1, em: 0.12))
                .foregroundStyle(ST.Color.ink3)
                .fixedSize()
                .padding(.trailing, 2)
                .offset(y: 24)
        }
        .padding(.horizontal, -2)
    }

    private func bulb(on: Bool, c: Int) -> some View {
        let light = scheme == .light
        let fill: Color, glow: Color
        switch c {
        case 1: fill = ST.Color.white; glow = ST.Color.hex(0xFFFFFF, 0.7)
        case 2: fill = ST.Color.orange; glow = ST.Color.hex(0xFF6B1A, 0.8)
        default: fill = ST.Color.lime; glow = ST.Color.hex(0xD8FF2A, 0.85)
        }
        // 白天：稿图里 [data-theme="light"] .sky .b（0,3,0）写在 .sky .b.on（0,3,0）后面，亮着的荧光黄那颗（c0）被盖回灰底灰边、
        // 只剩光晕 —— 总控 11-09 拍板：层叠 bug 不照，白天亮着也是荧光黄实心 + 光晕（和夜街一致）。
        let litFill = on
        return Circle()
            .fill(litFill ? fill : (light ? ST.Color.hex(0xE3E1D9) : ST.Color.hex(0x2A2A2E)))
            .overlay { if !litFill { Circle().strokeBorder(light ? ST.Color.hex(0xB9B6AD) : ST.Color.hex(0x444444), lineWidth: 2) } }
            .frame(width: 9, height: 9)
            .stIf(on) { $0.stGlow(glow, blur: 10) }
    }
}

/// 电线：盒子的下边框（2px）沿 border-radius 0 0 50% 50% / 0 0 100% 100% 弯成半个椭圆；
/// 左右边框宽 0 ⇒ 弯上去的两头渐细到 0。外沿 = 整个半椭圆，内沿 = 往上缩 2px 的半椭圆（宽不变）。
struct STSkyWire: Shape {
    var thickness: CGFloat = 2
    func path(in r: CGRect) -> Path {
        var p = Path()
        let rx = r.width / 2
        // 外沿：从左上 (minX, minY) 沿下半椭圆到右上
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addCurve(to: CGPoint(x: r.midX, y: r.maxY),
                   control1: CGPoint(x: r.minX, y: r.minY + r.height * 0.5523),
                   control2: CGPoint(x: r.midX - rx * 0.5523, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.minY),
                   control1: CGPoint(x: r.midX + rx * 0.5523, y: r.maxY),
                   control2: CGPoint(x: r.maxX, y: r.minY + r.height * 0.5523))
        // 内沿：半椭圆竖半径少 2px，回到左上
        let iy = r.height - thickness
        p.addCurve(to: CGPoint(x: r.midX, y: r.minY + iy),
                   control1: CGPoint(x: r.maxX, y: r.minY + iy * 0.5523),
                   control2: CGPoint(x: r.midX + rx * 0.5523, y: r.minY + iy))
        p.addCurve(to: CGPoint(x: r.minX, y: r.minY),
                   control1: CGPoint(x: r.midX - rx * 0.5523, y: r.minY + iy),
                   control2: CGPoint(x: r.minX, y: r.minY + iy * 0.5523))
        p.closeSubpath()
        return p
    }
}
