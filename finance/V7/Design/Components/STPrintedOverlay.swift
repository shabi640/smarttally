//
//  STPrintedOverlay.swift —— kit.css `.printed` `.slot` `.gain` `.gain2` `.lead`（08 / 19 打印小票、04 日结单打出来）
//
//  .printed { position: absolute; inset: 0; background: --scrim; display: flex; flex-direction: column; align-items: center;
//             justify-content: center; padding: 0 34px }
//  .printed .slot { width: 240px; height: 12px; background: #000; border: 3px solid #3A3A40; margin-bottom: -4px; z-index: 2 }   ← 出票口
//                   白天：background --black; border-color --black
//  .printed .rc { width: 100%; margin-top: 0; box-shadow: 0 30px 60px rgba(0,0,0,.6) }   白天 rgba(0,0,0,.35)（+ 内描边，STReceipt 自带）
//  .printed .gain { top: 120px; right: 34px; rotate(6deg) }    .gain2 { top: 150px; left: 34px; rotate(-6deg) }   ← 「+1 章」「今天 5 章」贴纸
//  .printed .lead { top: 90px; left: 0; right: 0; text-align: center; font: 400 11px/1.6 mono; letter-spacing: .24em; color: --lime }
//  .printed .lead b { display: block; font: 900 22px/1.3; color: --white; letter-spacing: .2em; margin-top: 4px }
//  .printed .btrow { width: 100% }（两颗 sm 钮）
//  + 纸屑（STConfetti，盖在最上面）。整页盖在竖栏和掌柜条上面。
//

import SwiftUI

struct STPrintedOverlay<Receipt: View, Buttons: View>: View {
    /// 收摊时顶上那行（「CLOSED · 收摊」+ 粗字「街上的灯亮了」）
    var lead: (String, String)?
    /// 右上贴纸（lime）「+1 章」/「+1 封」
    var gain: String?
    /// 左上贴纸（白）「今天 5 章」
    var gain2: String?
    var confetti: Bool = true
    var receipt: Receipt
    var buttons: Buttons

    @Environment(\.colorScheme) private var scheme

    init(lead: (String, String)? = nil, gain: String? = nil, gain2: String? = nil, confetti: Bool = true,
         @ViewBuilder receipt: () -> Receipt, @ViewBuilder buttons: () -> Buttons) {
        self.lead = lead; self.gain = gain; self.gain2 = gain2; self.confetti = confetti
        self.receipt = receipt(); self.buttons = buttons()
    }

    var body: some View {
        let light = scheme == .light
        ZStack(alignment: .topLeading) {
            ST.Color.scrim
            VStack(spacing: 0) {
                Rectangle()
                    .fill(light ? ST.Color.black : ST.Color.hex(0x000000))
                    .overlay(Rectangle().strokeBorder(light ? ST.Color.black : ST.Color.hex(0x3A3A40), lineWidth: 3))
                    .frame(width: 240, height: 12)
                    .zIndex(2)
                receipt
                    .shadow(color: ST.Color.hex(0x000000, light ? 0.35 : 0.6), radius: 30, x: 0, y: 30)
                    .padding(.top, -4)
                HStack(spacing: 10) { buttons }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
            }
            .padding(.horizontal, 34)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let lead {
                VStack(spacing: 0) {
                    Text(verbatim: lead.0)
                        .stType(.mono(11, lh: 1.6, em: 0.24))
                        .foregroundStyle(ST.Color.lime)
                    Text(verbatim: lead.1)
                        .stType(.sans(.black, 22, lh: 1.3, em: 0.2))
                        .foregroundStyle(ST.Color.white)
                        .padding(.top, 4)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 90)
            }
            if let gain {
                STSticker(gain, lime: true).rotationEffect(.degrees(6))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 34)
                    .padding(.top, 120)
            }
            if let gain2 {
                STSticker(gain2).rotationEffect(.degrees(-6))
                    .padding(.leading, 34)
                    .padding(.top, 150)
            }
            if confetti { STConfetti() }
        }
    }
}
