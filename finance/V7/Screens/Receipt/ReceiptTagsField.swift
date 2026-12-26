//
//  ReceiptTagsField.swift —— 小票页（14 / 119 / 138 / 139）的 TAGS 一行
//
//  从 ReceiptPage.swift 挪出来（下一版 · 小屏 1.2，F1）：这一行放不下时要折行，多出来的两支视图放在这里，不撑深 ReceiptPage.o 的类型。
//
//  TAGS 一行（STField 的版式：k 56 宽 · 值 · 第三列「贴纸」灰标签）：普通的记号用字，税 / 保画成黑底荧光黄的小块
//  （UI-SPEC §8「贴了『税』→ 小票 TAGS 多一张黑底荧光黄的『税』」；稿里 `<b style="background:var(--black);color:var(--lime)">税</b>`）。
//
//  F1（设计 DA §3 第四类 + §5 14）：值那一格被右边「贴纸」标签硬切（备注截成「…」）时折行，「只在「 · 」和空格处断」：
//  一行放得下 = 原来的那一排（理想宽，一个像素不变）；放不下 = 「补记 · 线下 ·」「税」「和客户吃饭」一块一块排（`STFieldFlowLayout`），放不下就换行，行跟着长高，
//  右边的「贴纸」标签竖直居中。402 上现在被截的（14 英）会变，没被截的不动。
//

import SwiftUI

struct ReceiptTagsField: View {
    let marks: [String]
    let stickers: [String]
    /// 贴纸块后面跟的一句（报税备注），没有就不画。
    var trailing: String? = nil

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = scheme == .light
        HStack(alignment: .center, spacing: 10) {
            Text(verbatim: "TAGS")
                .stType(.mono(9, lh: 1.3, em: en ? 0.12 : 0.18))
                .foregroundStyle(ST.Color.ink2)
                .frame(width: 56, alignment: .leading)
            ViewThatFits(in: .horizontal) {
                STIdealWidthShell(extra: -STFieldFold.hairline) {
                    ReceiptTagsInline(marks: marks, stickers: stickers, trailing: trailing)
                }
                ReceiptTagsFolded(marks: marks, stickers: stickers, trailing: trailing)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
            STTag(L("贴纸", "stickers"), style: .ghost)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 14)
        .frame(minHeight: 40)
        .frame(maxWidth: .infinity)
        .background(light ? ST.Color.pureWhite : ST.Color.panel)
        .stBorder(2, light ? ST.Color.hex(0xD6D4CC) : ST.Color.line)
    }
}

/// 普通的记号连成的一串（「补记 · 线下 ·」；后面还有税 / 保的块就多带一个「 ·」）。
private func tagsPlain(_ marks: [String], _ stickers: [String]) -> String {
    marks.joined(separator: " · ") + (stickers.isEmpty || marks.isEmpty ? "" : " ·")
}

private let tagsValueType = STType.sans(.bold, 15, lh: 1.3)

/// 税 / 保那种黑底荧光黄的小块（稿里是行内 `color: var(--lime)`，固定 #D8FF2A，两种主题都一样，不是 --lime-text）。
private struct ReceiptTagSticker: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .stType(tagsValueType)
            .foregroundStyle(ST.Color.lime)
            .fixedSize()
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(ST.Color.black)
    }
}

/// 放不下那一支里「贴纸块 + 报税备注」合成的一段（章和备注并排、间距 6，和一行里一样；备注自己比一行宽就在这一段里折）。
private struct ReceiptTagsStickerRun: View {
    let stickers: [String]
    let trailing: String

    var body: some View {
        HStack(spacing: 6) {
            ForEach(stickers, id: \.self) { ReceiptTagSticker(text: $0) }
            Text(verbatim: trailing).stType(tagsValueType).foregroundStyle(ST.Color.ink)
        }
    }
}

/// 原来的一排（一行放得下的那一支）。
private struct ReceiptTagsInline: View {
    let marks: [String]
    let stickers: [String]
    let trailing: String?

    var body: some View {
        HStack(spacing: 6) {
            if marks.isEmpty && stickers.isEmpty {
                Text(verbatim: L("没贴", "none"))
                    .stType(.sans(.medium, 15, lh: 1.3))
                    .foregroundStyle(ST.Color.ink3)
            } else {
                let plain = tagsPlain(marks, stickers)
                if !plain.isEmpty {
                    Text(verbatim: plain).stType(tagsValueType).foregroundStyle(ST.Color.ink).fixedSize()
                }
                ForEach(stickers, id: \.self) { ReceiptTagSticker(text: $0) }
                if let trailing {
                    Text(verbatim: trailing).stType(tagsValueType).foregroundStyle(ST.Color.ink).lineLimit(1)
                }
            }
        }
    }
}

/// 放不下的那一支：每个记号（连着它后面的「 ·」）、每块贴纸、备注各是一块，按 `STFieldFlowLayout` 分行；备注自己比一行宽就在自己那一行里折。
/// 所有宽（compact-switch X6，设计 D/answers.md 2.6：237 英「Late · In person ·」/「[Tax] client dinner」；小屏这一轮起 402 及更宽也这么排，237 英 / 14 英 TAGS 行
/// 「Tax c」被切 / 拆两行）：章和它后面那句报税备注是一段（章是这一段的头，后面是这张报税贴纸的说明，段里不断），整段当一块排、章跟着备注走，
/// 不再把「Tax」留在上一行、「client dinner」另起一行。这一支只在「原来的一排」一行放不下时才用（`ViewThatFits` 的第二支），一行放得下的屏一个像素不变。
/// 读屏合成一个元素，标签 = 原来几块的标签按顺序用「, 」连起来。
private struct ReceiptTagsFolded: View {
    let marks: [String]
    let stickers: [String]
    let trailing: String?

    var body: some View {
        STFieldFlowLayout(gap: 6) {
            ForEach(Array(marks.enumerated()), id: \.offset) { i, m in
                Text(verbatim: m + (i < marks.count - 1 || !stickers.isEmpty ? " ·" : ""))
                    .stType(tagsValueType).foregroundStyle(ST.Color.ink).fixedSize()
            }
            if !stickers.isEmpty, let trailing {
                ReceiptTagsStickerRun(stickers: stickers, trailing: trailing)
            } else {
                ForEach(stickers, id: \.self) { ReceiptTagSticker(text: $0) }
                if let trailing {
                    Text(verbatim: trailing).stType(tagsValueType).foregroundStyle(ST.Color.ink)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
    }

    private var label: String {
        let plain = tagsPlain(marks, stickers)
        return ((plain.isEmpty ? [] : [plain]) + stickers + (trailing.map { [$0] } ?? [])).joined(separator: ", ")
    }
}
