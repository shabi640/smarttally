//
//  STGuideBar.swift —— kit.js `guide(step, total, t)` / kit.css `.guide`（新手引导：步骤条，代替页眉）
//
//  .guide { margin-top: 64px; display: flex; align-items: center; gap: 8px; font: 700 10px/1 mono; letter-spacing: .18em }
//  .guide .st { background: --lime; color: --black; border: 2px solid --black; padding: 7px 8px 6px; white-space: nowrap }   「GUIDE · 1 / 4」
//  .guide .t { flex: 1; font: 900 14px/1; letter-spacing: .08em; color: --ink; white-space: nowrap; overflow: hidden }
//  .guide .skip { background: --panel; color: --ink-2; border: 2px solid --line; padding: 7px 8px 6px }   「跳过」/ 英文 skip
//  英文：.guide .t { letter-spacing: .02em }
//  （.t 行高 1 + overflow: hidden ⇒ 英文「Open your street」的 y 下伸部被裁掉一截 —— 53 屏英文稿就是这样，照抄。）
//

import SwiftUI

struct STGuideBar: View {
    var step: Int
    var total: Int
    var title: String
    var onSkip: () -> Void

    @Environment(\.stEnglish) private var en

    init(step: Int, total: Int, title: String, onSkip: @escaping () -> Void = {}) {
        self.step = step; self.total = total; self.title = title; self.onSkip = onSkip
    }

    var body: some View {
        let mono = STType.mono(10, bold: true, lh: 1, em: 0.18)
        HStack(alignment: .center, spacing: 8) {
            Text(verbatim: "GUIDE · \(step) / \(total)")
                .stType(mono)
                .foregroundStyle(ST.Color.black)
                .lineLimit(1)
                .fixedSize()
                .padding(EdgeInsets(top: 9, leading: 10, bottom: 8, trailing: 10))
                .background(ST.Color.lime)
                .stBorder(2, ST.Color.black)
            Text(verbatim: title)
                .stType(.sans(.black, 14, lh: 1, em: en ? 0.02 : 0.08))
                .foregroundStyle(ST.Color.ink)
                .stClipLine()
            Button(action: onSkip) {
                Text(verbatim: en ? "skip" : "跳过")
                    .stType(mono)
                    .foregroundStyle(ST.Color.ink2)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(EdgeInsets(top: 9, leading: 10, bottom: 8, trailing: 10))
                    .background(ST.Color.panel)
                    .stBorder(2, ST.Color.line)
                    .stTouchTarget()
            }
            .buttonStyle(STPressStyle())
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 64)
    }
}
