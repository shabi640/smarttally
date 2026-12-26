//
//  STChoiceCard.swift —— kit.js `choice({ t, s, on })` / kit.css `.choice`（选一个：新手引导最后一步「先看看 / 设电力」）
//
//  .choice { margin-top: 10px; background: --panel; color: --ink; border: 3px solid --line; padding: 14px 14px 14px 54px }
//  .choice .ck { position: absolute; left: 12px; top: 15px; width: 26px; height: 26px; border: 3px solid --ink-3; place-items: center }
//      ⇒ 相对内边距盒：离外框左 15、上 18
//  .choice .ck svg { width: 16px; height: 16px; stroke-width: 3.2 }   （on 时里面一个 check）
//  .choice.on { background: --lime; color: --black; border-color: --black; box-shadow: 5px 5px 0 --black }
//  .choice.on .ck { background: --black; color: --lime; border-color: --black }
//  .choice b { display: block; font: 900 17px/1.3 }
//  .choice small { display: block; margin-top: 4px; font: 400 10px/1.6 mono; color: --ink-2; letter-spacing: .04em }
//  .choice.on small { color: #3A4A00 }
//  [data-theme="light"] .choice { border-color: --black }
//  英文：.choice b { font-size: 16px }
//

import SwiftUI

struct STChoiceCard: View {
    var title: String
    var sub: String
    var on: Bool
    var action: () -> Void

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    init(title: String, sub: String, on: Bool = false, action: @escaping () -> Void = {}) {
        self.title = title; self.sub = sub; self.on = on; self.action = action
    }

    var body: some View {
        Button(action: action) { card }
            .buttonStyle(STPressStyle())
            .stDefaultMargin(top: 10)
    }

    private var card: some View {
        let light = scheme == .light
        return VStack(alignment: .leading, spacing: 0) {
            STRich.plain(title)
                .stType(.sans(.black, en ? 16 : 17, lh: 1.3))
                .foregroundStyle(on ? ST.Color.black : ST.Color.ink)
                .fixedSize(horizontal: false, vertical: true)
            STRich.plain(sub)
                .stType(.mono(10, lh: 1.6, em: 0.04))
                .foregroundStyle(on ? ST.Color.hex(0x3A4A00) : ST.Color.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 17, leading: 57, bottom: 17, trailing: 17))
        .background(on ? ST.Color.lime : ST.Color.panel)
        .overlay(alignment: .topLeading) {
            ZStack {
                if on {
                    ST.Color.black
                    STIcon("check", size: 16, strokeWidth: 3.2).foregroundStyle(ST.Color.lime)
                }
            }
            .frame(width: 26, height: 26)
            .stBorder(3, on ? ST.Color.black : ST.Color.ink3)
            .offset(x: 15, y: 18)
        }
        .stBorder(3, (on || light) ? ST.Color.black : ST.Color.line)
        .stHardShadow(on ? ST.Color.black : Color.clear, 5)
        .contentShape(Rectangle())
    }
}
