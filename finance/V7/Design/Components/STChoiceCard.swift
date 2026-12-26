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

/// 选择卡的小字（mono 10 / 1.6、字距 .04em）：402 及更宽 = 原来的 `STRich.plain`；窄屏上带「 · 」的一行放不下，就只在「 · 」处折、「·」留在上一行行尾
/// （W1，设计 DA §3 第一类、compact-switch D/answers.md 第 1 节：56 英「Just watch」卡 / 同屏「Set monthly power」卡 / 导出备份弹层 CSV · JSON 两张卡；
/// 一段自己比一行还宽就在段里折，D1 Q12；段尾孤字 W2）。`STFoldText(judgeDots: true, hyphen: .whenSplit)`：系统自己折得合规（只在「 · 」后断、没拆整块、没留孤字）的，
/// 还是原来那个 `Text`，一个像素不挪；读屏标签 = 原句。不带「 · 」的小字一律原视图（W1 管不到）。
struct STChoiceSub: View {
    let text: String

    private static let style = STType.mono(10, lh: 1.6, em: 0.04)

    var body: some View {
        if text.contains(" · ") {
            STFoldText(text, style: Self.style, hyphen: .whenSplit, judgeDots: true, wideJudged: true, original: STRich.plain(text).stType(Self.style))
        } else {
            STRich.plain(text).stType(Self.style)
        }
    }
}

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
            STChoiceSub(text: sub)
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
