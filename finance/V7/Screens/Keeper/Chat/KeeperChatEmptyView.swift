//
//  KeeperChatEmptyView.swift
//  finance · v7 AI 接口批 · 掌柜频道刚打开、会话流是空的（稿图 90；单元 A3）
//
//  screens.html 90-chat-empty：`sk(招呼, { paper: true })` + 六排 `eg(标签, 例句)`（记 / 问 / 看 / 改 / 办 / 为什么）。
//  会话流只在内存里（UI-SPEC §3.18），所以 App 刚打开、被系统结束过之后都是这一屏。点一颗例句 = 当作你说的一句（同掌柜条的 →）。
//  kit.css：`.eg { grid-template-columns: 44px 1fr; gap: 6px; align-items: start; margin-top: 6px }`（英文 40px；第 994 行）；
//  `.eg .picks { gap: 6px }`（第 996 行）。
//  2026-11-17 设计 §3.27 第 8 件（开场白多了一句、整屏长了一行）：kit.css 第 1469–1471 行「上架审核要的几句字」那一节把间距再收一点，
//  盖过上面几条 ——「`.eg { margin-top: 4px }` `.eg .picks { gap: 5px }` `html[lang="en"] .eg { margin-top: 5px }`」：
//  排与排的上边距 中文 6 → 4、英文 7 → 5；颗与颗 中文 6 → 5、英文本来就是 5（第 1043–1044 行）不变。目的：最后一排不被掌柜条上面那截底盖住。
//  标签那一列（`.eg` 的 44px / 40px、`gap: 6px`、`.lb` 的 margin-top 7px）没动。
//  `.eg .lb { margin-top: 7px; font: 900 12px/1; letter-spacing: .1em; color: --lime-text; border-left: 4px solid --lime; padding-left: 6px; nowrap }`
//  （英文 11px、.02em —— 标签比 44 宽时照 CSS 伸出去，不挤例句：「为什么」就是）；
//  `.picks { flex-wrap: wrap }`；`.picks.sm .pk { border: 2px; padding: 7px 9px 6px; font: 900 12px/1; box-shadow: 2px 2px 0 --lime }`
//  （英文 11px、padding 7 7 6；白天底 #FFFFFF、影子黑）。
//  N5（稿图 90 改版 c50a46f3 新加的英文覆盖）：`.picks.sm .pk { padding: 6px 7px 5px }` —— 英文多了几句，排得更紧。
//  （N5 当时同加的英文 `.eg { margin-top: 7px }` 与 `.eg .picks { gap: 5px }` 现在是 kit.css 第 1043–1044 行；前一条被第 1471 行的 5 盖过。）
//

import SwiftUI

/// 90 屏的内容：招呼 + 六排例句。body 是多视图，摊进页面的 `STFlow`。
struct KeeperChatEmptyView: View {
    var onSend: (String) -> Void

    @Environment(\.stEnglish) private var en

    var body: some View {
        let lang = en ? "en" : "zh-Hans"
        STKeeperBubble(text: KeeperFormat.emptyGreeting(lang: lang), paper: true)
        ForEach(KeeperFormat.exampleRows(lang: lang), id: \.label) { row in
            KeeperExampleRowView(row: row, onSend: onSend)
        }
    }
}

/// 一排「可以这样说」：左边小标签，右边一排会折行的小贴纸。
struct KeeperExampleRowView: View {
    let row: KeeperFormat.ExampleRow
    var onSend: (String) -> Void

    @Environment(\.stEnglish) private var en

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Text(verbatim: row.label)
                .stType(.sans(.black, en ? 11 : 12, lh: 1, em: en ? 0.02 : 0.1))
                .foregroundStyle(ST.Color.limeText)
                .fixedSize()
                .padding(.leading, 4 + 6)
                .background(alignment: .leading) { Rectangle().fill(ST.Color.lime).frame(width: 4) }
                .padding(.top, 7)
                .frame(width: en ? 40 : 44, alignment: .leading)
            STFlexWrap(spacing: 5, lineSpacing: 5, alignment: .top) {
                ForEach(row.items, id: \.self) { item in
                    KeeperExampleChip(title: item) { onSend(item) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stDefaultMargin(top: en ? 5 : 4)
    }
}

/// 例句贴纸（`.picks.sm .pk`）。钮的 label 单独一个 struct（类型深度纪律，同 `KeeperPickLabel`）。
struct KeeperExampleChip: View {
    let title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) { KeeperExampleChipLabel(title: title) }
            .buttonStyle(STPressStyle())
            .stTouchTarget()
    }
}

struct KeeperExampleChipLabel: View {
    let title: String

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = scheme == .light
        let h: CGFloat = (en ? 7 : 9) + 2
        Text(verbatim: title)
            .stType(.sans(.black, en ? 11 : 12, lh: 1))
            .foregroundStyle(ST.Color.black)
            .lineLimit(1)
            .fixedSize()
            .padding(EdgeInsets(top: (en ? 6 : 7) + 2, leading: h, bottom: (en ? 5 : 6) + 2, trailing: h))
            .background(light ? ST.Color.pureWhite : ST.Color.white)
            .stBorder(2, ST.Color.black)
            .stHardShadow(light ? ST.Color.black : ST.Color.lime, 2)
    }
}
