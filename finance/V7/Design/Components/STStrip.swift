//
//  STStrip.swift —— kit.css `.strip`（账本墙下面那条一行字）+ board 组共用的三件小工具
//
//  .strip { margin-top: 10px; background: --black; color: --white; padding: 8px 12px; font: 400 10px/1.6 mono;
//           letter-spacing: .08em; display: flex; justify-content: space-between }
//  .strip b { color: --lime; font-weight: 400 }
//  [data-theme="light"] .strip { background: #FFFFFF; color: --black; border-color: --black }（strip 没有边，border-color 不起作用）
//  [data-theme="light"] .strip b { color: --lime-text; font-weight: 700 }
//  html[lang="en"] .strip { letter-spacing: .04em }
//  稿里三处（10 / 31 / 63 屏）都是三段 <span>：space-between 排开；放不下时（英文）每段按 flex-shrink 收窄、段内折行
//  （英文 10 屏「Closed 21 · missed」「Power left」两段之间一个空都没有 —— 照抄）。
//  段间最小间距（D2）：CSS 没有 gap，三段加起来「刚好」塞满一行时会贴在一起（英文 63「£205Closed」）—— Chrome 那边量出来恰好溢出、
//  所以稿图折成两行，这边 CoreText 量的字宽差一点点就没溢出。⇒ 段间至少留一个空格宽（这一行的字样量出来的「 」宽），
//  放不下就照 flex-shrink 收窄折行。放得下时三段的位置和没有间距时一模一样（space-between 的剩余空间里扣掉）。
//
//  502（下一版 · 小屏，所有者 501–508 题）：带「 · 」的那一段放不下时只在「 · 」处折（`STFoldText`，原来按词折出「Closed 3 · missed」/「1」）。
//
//  共用的富文本 / 量字 / flex 一行在 TextTools.swift（STRich、STMeasure、STFlexRow）。
//

import SwiftUI
import CoreText

// MARK: - STStrip

/// strip 的一段：文字 + 要高亮的词（kit 里的 `<b>`；按出现顺序逐个找）。
struct STStripPart: Hashable, ExpressibleByStringLiteral {
    var text: String
    var bold: [String]

    init(_ text: String, bold: [String] = []) { self.text = text; self.bold = bold }
    init(stringLiteral value: String) { self.text = value; self.bold = [] }
}

struct STStrip: View {
    var parts: [STStripPart]

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    init(_ parts: [STStripPart]) { self.parts = parts }
    /// 契约里的「左右两段」写法。
    init(left: STStripPart, right: STStripPart) { self.parts = [left, right] }

    var body: some View {
        let light = scheme == .light
        let type = STType.mono(10, lh: 1.6, em: en ? 0.04 : 0.08)
        let boldFont = light ? type.bold().font : nil
        let boldColor = light ? ST.Color.hex(0x6F8A00) : ST.Color.lime
        STFlexRow(gap: STMeasure.width(" ", type)) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                segment(part, type: type, light: light, boldFont: boldFont, boldColor: boldColor)
            }
        }
        .foregroundStyle(light ? ST.Color.black : ST.Color.white)
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(light ? ST.Color.pureWhite : ST.Color.black)
        .stDefaultMargin(top: 10)
    }

    /// 一段。带「 · 」的段（63 英中间那格「Closed 3 · missed 1」）放不下一行时只在「 · 」处折（502，所有者 501–508 题）：`STFoldText`，
    /// 一行放得下 / 系统折得合规就是原来那个 `STRich.text`（402 / 393 上英文 63 的中间那格原来折成「Closed 3 · missed」/「1」，现在是「Closed 3 ·」/「missed 1」）。
    /// 它的 min-content = 按「 · 」切开后最宽的那一截（整截量宽，「·」带在上一截尾上，不是按词）；没有「 · 」的段照旧按词。
    @ViewBuilder private func segment(_ part: STStripPart, type: STType, light: Bool, boldFont: Font?, boldColor: Color) -> some View {
        let original = STRich.text(STRich.runs(part.text, bold: part.bold), boldFont: boldFont, boldColor: boldColor).stType(type)
        if part.text.contains(" · ") {
            STFoldText(part.text, style: type, hyphen: .whenSplit,
                       rich: part.bold.isEmpty ? nil : STFoldRich(part.text, bold: part.bold, color: boldColor, font: boldFont, boldStyle: light ? type.bold() : type),
                       judgeDots: true, wideJudged: true, original: original)
                .stMinContentWidth(Self.dotCutsMinWidth(part.text, light ? type.bold() : type))
        } else {
            original.stMinContentWidth(STMeasure.minContent(part.text, light ? type.bold() : type))
        }
    }

    /// 按「 · 」切开后最宽的那一截的宽（非末截带着行尾的「 ·」）。
    static func dotCutsMinWidth(_ text: String, _ type: STType) -> CGFloat {
        let cuts = text.components(separatedBy: " · ")
        return cuts.enumerated().reduce(0) { (acc: CGFloat, e: (offset: Int, element: String)) -> CGFloat in
            max(acc, STMeasure.width(e.offset < cuts.count - 1 ? e.element + " ·" : e.element, type))
        }
    }
}
