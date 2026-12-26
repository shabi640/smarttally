//
//  STGuideBar.swift —— kit.js `guide(step, total, t)` / kit.css `.guide`（新手引导：步骤条，代替页眉）
//
//  .guide { margin-top: 64px; display: flex; align-items: center; gap: 8px; font: 700 10px/1 mono; letter-spacing: .18em }
//  .guide .st { background: --lime; color: --black; border: 2px solid --black; padding: 7px 8px 6px; white-space: nowrap }   「GUIDE · 1 / 4」
//  .guide .t { flex: 1; font: 900 14px/1; letter-spacing: .08em; color: --ink; white-space: nowrap; overflow: hidden }
//  .guide .skip { background: --panel; color: --ink-2; border: 2px solid --line; padding: 7px 8px 6px }   「跳过」/ 英文 skip
//  英文：.guide .t { letter-spacing: .02em }
//  （.t 行高 1 + overflow: hidden ⇒ 英文「Open your street」的 y 下伸部被裁掉一截 —— 53 屏英文稿就是这样，照抄。）
//  读表（`\.stPane`，小屏兼容档 开关进主线 ③；手机上读到的就是上面这个常数）：离顶读 `guideTop`（原来写死的 64）。
//

import SwiftUI

struct STGuideBar: View {
    var step: Int
    var total: Int
    var title: String
    var onSkip: () -> Void

    @Environment(\.stEnglish) private var en
    @Environment(\.stPane) private var pane
    /// 放大显示的 320（题 619 A · 第 11 处）。
    @Environment(\.stTight) private var tight

    init(step: Int, total: Int, title: String, onSkip: @escaping () -> Void = {}) {
        self.step = step; self.total = total; self.title = title; self.onSkip = onSkip
    }

    var body: some View {
        bar
            .frame(maxWidth: .infinity)
            .stDefaultMargin(top: pane.guideTop)
    }

    /// 320 上标题可能放不下：那时左右两块收字距、标题折两行（`STGuideBarTight`）；别的一律原来那一排。
    @ViewBuilder private var bar: some View {
        if tight {
            STGuideBarTight(step: step, total: total, title: title, onSkip: onSkip) { plainBar }
        } else {
            plainBar
        }
    }

    private var plainBar: some View {
        let mono = STType.mono(10, bold: true, lh: 1, em: 0.18)
        return HStack(alignment: .center, spacing: 8) {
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
    }
}

/// 放大显示的 320（题 619 A · 第 11 处）：原来那一排标题显示得全 = 原来那一排；显示不全 = ① 左右两块字距 .18em → .06em、左右内边距 10 → 7，
/// ② 标题折两行（14 号、行高 1.15、靠左）。「跳过」的触区照旧 44。
/// 「显示得全」不是「整排理想宽放得下」（补修二）：标题格右边裁掉的若只是末尾字距和字的右留白（≤ 字距 + 1），看着还是全的（中文「记第一笔」改前就是这样）。
struct STGuideBarTight<Plain: View>: View {
    var step: Int
    var total: Int
    var title: String
    var onSkip: () -> Void
    @ViewBuilder var plain: Plain

    @Environment(\.stEnglish) private var en

    var body: some View {
        let mono = STType.mono(10, bold: true, lh: 1, em: 0.18)
        let need = Self.needed(badge: STMeasure.width("GUIDE · \(step) / \(total)", mono),
                               title: STMeasure.width(title, .sans(.black, 14, lh: 1, em: en ? 0.02 : 0.08)),
                               tracking: 14 * (en ? 0.02 : 0.08),
                               skip: STMeasure.width(en ? "skip" : "跳过", mono))
        return ViewThatFits(in: .horizontal) {
            STIdealWidthShell(fixed: need) { plain }
            folded
        }
    }

    /// 原来那一排要多宽标题才看着是全的：两块（字 + 两边各 10）+ 两道缝 8 + 标题（少算末尾字距和右留白 1）。纯函数，单测钉。
    static func needed(badge: CGFloat, title: CGFloat, tracking: CGFloat, skip: CGFloat) -> CGFloat {
        (badge + 20) + 8 + max(0, title - tracking - 1) + 8 + (skip + 20)
    }

    private var folded: some View {
        let mono = STType.mono(10, bold: true, lh: 1, em: 0.06)
        let titleType = STType.sans(.black, 14, lh: 1.15, em: en ? 0.02 : 0.08)
        let lines = STButtonWrap.splitAtSpaces(title) { STMeasure.width($0, titleType) }
        return HStack(alignment: .center, spacing: 8) {
            Text(verbatim: "GUIDE · \(step) / \(total)")
                .stType(mono)
                .foregroundStyle(ST.Color.black)
                .lineLimit(1)
                .fixedSize()
                .padding(EdgeInsets(top: 9, leading: 7, bottom: 8, trailing: 7))
                .background(ST.Color.lime)
                .stBorder(2, ST.Color.black)
            Text(verbatim: lines?.joined(separator: "\n") ?? title)
                .stType(titleType)
                .foregroundStyle(ST.Color.ink)
                .lineLimit(lines == nil ? 1 : 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(Text(verbatim: title))
            Button(action: onSkip) {
                Text(verbatim: en ? "skip" : "跳过")
                    .stType(mono)
                    .foregroundStyle(ST.Color.ink2)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(EdgeInsets(top: 9, leading: 7, bottom: 8, trailing: 7))
                    .background(ST.Color.panel)
                    .stBorder(2, ST.Color.line)
                    .stTouchTarget()
            }
            .buttonStyle(STPressStyle())
        }
    }
}
