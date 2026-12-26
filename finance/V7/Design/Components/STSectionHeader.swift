//
//  STSectionHeader.swift —— kit.js `sec(h, r)` / kit.css `.sec`
//
//  .sec { display: flex; justify-content: space-between; align-items: baseline; margin: 20px 0 8px }
//  .sec h3 { font: 900 15px/1; letter-spacing: .14em; padding-left: 10px; border-left: 4px solid --lime }
//  .sec span { font: 400 10px/1 mono; letter-spacing: .2em; color: --ink-2 }
//  英文：h3 13px / .06em；span .08em。
//
//  D2：
//  · 标题字离荧光黄竖条左缘 14（border-left 4 + padding-left 10；原来只让了 10，字比稿图偏左 4 ——
//    20 屏稿图竖条 16–20pt、标题字起 30.5pt，U8 实拍 26.5pt）。
//  · 会折行（收编 U8 的 `STSectionHeaderWrap`；钱庄页 6 处调用点 K2 改回本名，过渡用的同名 typealias 删了）：两边都是 flex 项（`STFlexRow`：放不下按 flex-shrink 收窄、不低于 min-content），
//    首行基线对齐；右边那段折行时各行靠左（CSS 默认 text-align: start —— 英文 42 稿「3 · the Bank lights up on / payday」）。
//    放得下时（中文稿全部）和原来一样：标题靠左、右边贴右。CSS 没有 gap ⇒ 这里也是 0（原来 Spacer(minLength: 8) 硬留 8：
//    英文 42 两边一起收窄时右段因此比稿图右移 4pt —— macOS 预览台量的 163 对稿图 159，改 0 后对上）。
//

import SwiftUI

struct STSectionHeader: View {
    let title: String
    var right: String?
    var onTapRight: (() -> Void)?

    @Environment(\.stEnglish) private var en

    init(_ title: String, right: String? = nil, onTapRight: (() -> Void)? = nil) {
        self.title = title; self.right = right; self.onTapRight = onTapRight
    }

    var body: some View {
        let h3 = STType.sans(.black, en ? 13 : 15, lh: 1, em: en ? 0.06 : 0.14)
        let r = STType.mono(10, lh: 1, em: en ? 0.08 : 0.2)
        STFlexRow(baseline: true) {
            STRich.plain(title)
                .stType(h3)
                .foregroundStyle(ST.Color.ink)
                .padding(.leading, 4 + 10)
                .background(alignment: .leading) { Rectangle().fill(ST.Color.lime).frame(width: 4) }
                .stMinContentWidth(STMeasure.minContent(title, h3) + 4 + 10)
            if let right {
                rightLabel(right, r)
                    .stMinContentWidth(STMeasure.minContent(right, r))
            }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 20, bottom: 8)
    }

    @ViewBuilder private func rightLabel(_ text: String, _ r: STType) -> some View {
        let label = STRich.plain(text).stType(r).foregroundStyle(ST.Color.ink2)
        if let onTapRight {
            Button(action: onTapRight) { label }.buttonStyle(.plain).stTouchTarget()
        } else {
            label
        }
    }
}
