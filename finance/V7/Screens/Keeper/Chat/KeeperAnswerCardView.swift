//
//  KeeperAnswerCardView.swift
//  finance · v7 AI 接口批 · 答案卡 + 卡底（单元 A2；契约 docs/v7/ai/AI-CONTRACTS.md §3）
//
//  稿图 15 / 79 / 80 / 84（kit.js `ansCard` + `cfoot`）：黑块（小标题、荧光黄大数、一句、口径小灰字）+ 贴一张小票，
//  先印 3 行（`KeeperAnswerCardModel.collapsedRows`），卡底左边「展开 · 还有 N 张」/「展开到 20 张」/「收起 · 只留 3 行」就地摊开收回
//  （改 `model.expanded`，每行 40ms 错开），右边 `model.more`（黑底荧光黄 = 要离开聊天）；下面一排追问贴纸 `model.chips`。
//  行的写法见 `KeeperCardRows`（钱庄的行照钱庄页）；点一行 → `.route(.receipt(id), channel: nil)`。
//
//  黑块是 `.ans.cmp`（kit.css 866–876）：
//    .ans { background: --black; border: 3px solid --black }  .ans.cmp { margin-top: 8px; padding: 9px 12px 10px; box-shadow: 4px 4px 0 --lime }
//    .k { mono 10/1、字距 .24em（英文 .14）、荧光黄 }  .v { flex; baseline; gap 10; margin-top 6 }  .v b { Anton 38/1（英文 34）、字距 .01em、荧光黄 }
//    .v span { 500 12/1.45 #E4E2DA }  .v span b { 900 白 }  .s2 { margin-top 5; mono 9/1.4 #A9A8A1 字距 .04em }
//    白天：底 #FFFFFF、阴影黑、.k --lime-text、大数黑、span #4F4E4A、span b 黑、.s2 #6A6A70
//  这张卡在会话流里是一块：自己的四样（黑块 · 小票 · 卡底 · 贴纸）用一个 STFlow 排，外边距照 kit.css 折叠（8 · 8 · 6 · 8）。
//

import SwiftUI
import SwiftData

struct KeeperAnswerCardView: View {
    let model: KeeperAnswerCardModel

    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let lang = AppLanguage.current
        let keep = KeeperAnswerCardModel.collapsedRows
        // 行（第五轮 R5A · 187 / 188）：主币种的在前、别的币种排在后面，每个币种前面一道小标题；收起时先印的 3 行就是这个先后的前 3 行。
        let sections = KeeperAnswerSections.make(model, context: context, lang: lang)
        let shown = KeeperCardFold.visible(sections.rows, expanded: model.expanded)
        let left = KeeperCardFootCopy.left(listed: sections.rows.count, total: model.total, expanded: model.expanded, lang: lang)
        STFlow {
            KeeperAnswerBlock(k: model.k, big: model.big, text: model.text, note: model.note, split: model.split,
                              also: model.split == nil ? KeeperAnswerCurrencyCopy.alsoLine(model.others, lang) : nil)
            if !shown.isEmpty {
                KeeperSlip(rows: shown, fixedRows: keep, heads: sections.heads,
                           onTapRow: model.rowKind == .iOweIOUs ? KeeperIOUOweCard.open : Self.open)
            }
            if left != nil || model.more != nil {
                KeeperCardFoot(left: left, onLeft: toggle, right: model.more)
            }
            if !model.chips.isEmpty {
                KeeperCardStickers(chips: model.chips)
            }
        }
        .stDefaultMargin(top: 8)
    }

    private func toggle() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { model.expanded.toggle() }
    }

    static func open(_ row: STReceiptRowModel) {
        guard let id = UUID(uuidString: row.id) else { return }
        KeeperChatActions.shared.perform(.route(.receipt(id), channel: nil))
    }
}

/// `.ans.cmp`：答案卡的黑块。钱两个方向都有时（`split`，第四轮 W12 · 稿图 174 `.ans.cmp.two`）大数那一行换成几栏、口径小字换成那一栏的小字。
/// 别的币种（第五轮 R5A · 稿图 187）：大数下面单起一行 `.s2`「另有 €40 · 1 张」（`also`；分栏的卡写在栏下，这里给 nil），
/// 口径小字（有的话）接在它下面。
struct KeeperAnswerBlock: View {
    let k: String
    let big: String?
    let text: KeeperSay
    let note: String?
    var split: KeeperAnswerSplit? = nil
    var also: String? = nil

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = scheme == .light
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: k)
                .stType(.mono(10, lh: 1, em: en ? 0.14 : 0.24))
                .foregroundStyle(light ? ST.Color.limeText : ST.Color.lime)
            if let split {
                KeeperAnswerSplitColumns(split: split, light: light)
            } else {
                KeeperAnswerBigLine(big: big, text: text, light: light)
                    .padding(.top, 6)
                KeeperAnswerSmallNotes(lines: [also, note].compactMap { $0 }, light: light)
            }
        }
        .padding(EdgeInsets(top: 12, leading: 15, bottom: 13, trailing: 15))     // 9 12 10 + 3px 边
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(light ? ST.Color.pureWhite : ST.Color.black)
        .stBorder(3, ST.Color.black)
        .stHardShadow(light ? ST.Color.black : ST.Color.lime, 4)
    }
}

/// `.v`：大数 + 旁边那一句，首行基线对齐。大数英文 34（kit.css `html[lang="en"] .ans.cmp .v > b { font-size: 34px }`）。
/// 位数多时（宽二）照黑块同一条判法（`STTodayBigFit`）：右边剩下的宽（行宽 − 大数 − 10）放得下旁边那句里最宽的一小段 = 原来那一行（一个像素不变，旁边那句照旧在右边折行）；
/// 放不下 = 旁边那句整个挪到大数下面（靠左，间距 6，折行还是 `STFoldText` 那一套）；大数自己比一行还宽才一档一档缩。
struct KeeperAnswerBigLine: View {
    let big: String?
    let text: KeeperSay
    let light: Bool

    @Environment(\.stEnglish) private var en

    private var fullSize: CGFloat { en ? 34 : 38 }
    private var shrunkSizes: [CGFloat] { stride(from: Int(fullSize) - 2, through: 16, by: -2).map { (v: Int) -> CGFloat in CGFloat(v) } }

    private func bigText(_ big: String, _ size: CGFloat) -> some View {
        Text(verbatim: big)
            .stType(.display(size, lh: 1, em: 0.01))
            .foregroundStyle(light ? ST.Color.black : ST.Color.lime)
            .lineLimit(1)
            .fixedSize()
    }

    private var side: some View {
        KeeperAnswerSideText(text: text, boldColor: light ? ST.Color.black : ST.Color.white)
            .foregroundStyle(light ? ST.Color.hex(0x4F4E4A) : ST.Color.hex(0xE4E2DA))
    }

    private func below(_ big: String, _ size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: STTodayBigFit.stackGap) {
            bigText(big, size)
            side.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    var body: some View {
        if let big {
            let minSide: CGFloat? = STTodayBigFit.minSegmentWidth(side: text.text, style: .sans(.medium, 12, lh: 1.45))
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    bigText(big, fullSize)
                    side.frame(minWidth: minSide, idealWidth: minSide, maxWidth: .infinity, alignment: .leading)
                }
                below(big, fullSize)
                ForEach(shrunkSizes, id: \.self) { (size: CGFloat) in
                    below(big, size)
                }
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                side.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// 大数旁边那一句（500 12 / 1.45，加粗段 900）：原来的 `STRich.text`；一行放不下时（所有宽都接，`wideJudged: true`：402 及更宽系统折得合规 / 判不准留原视图）（大数占去一半宽，这一句只剩 127–145 点）只在「 · 」后折（W1：「·」留在上一行行尾、
/// 一段之内不断；一段自己比一行宽才在段里折，W2 / W3 照守），排成「39 receipts ·」/「newest first」，不再「…newest」/「first」（compact-switch I A11，设计 DA §3 第一类）。
/// `STFoldText` + `STFoldRich`：带「 · 」的串窄屏上一行放不下就按规矩排；一块一块摆时每块带着自己那段的字重 / 颜色；读屏标签 = 原句。
/// `hyphen: .whenSplit`：没有「 · 」的整句里有带连字符的词时，系统折得合规就留原视图。
struct KeeperAnswerSideText: View {
    let text: KeeperSay
    let boldColor: Color

    private var style: STType { .sans(.medium, 12, lh: 1.45) }
    private var boldStyle: STType { .sans(.black, 12, lh: 1.45) }

    private func original() -> some View {
        STRich.text(STRich.runs(text.text, bold: text.bold), boldFont: boldStyle.font, boldColor: boldColor).stType(style)
    }

    var body: some View {
        STFoldText(text.text, style: style, hyphen: .whenSplit,
                   rich: text.bold.isEmpty ? nil : STFoldRich(text.text, bold: text.bold, color: boldColor, font: boldStyle.font, boldStyle: boldStyle),
                   wideJudged: true, original: original())
    }
}

/// `.s2`：黑块底下那行小字（口径 /「两个方向各算各的」/ 别的币种「另有 €40 · 1 张」）。
struct KeeperAnswerSmallNote: View {
    let text: String
    let light: Bool

    var body: some View {
        Text(verbatim: text)
            .stType(.mono(9, lh: 1.4, em: 0.04))
            .foregroundStyle(light ? ST.Color.hex(0x6A6A70) : ST.Color.hex(0xA9A8A1))
            .padding(.top, 5)
    }
}

/// 几行 `.s2`（第五轮 R5A：别的币种那一行在上、口径那一行在下；一行都没有就什么都不画）。
struct KeeperAnswerSmallNotes: View {
    let lines: [String]
    let light: Bool

    var body: some View {
        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
            KeeperAnswerSmallNote(text: line, light: light)
        }
    }
}

/// `.ans.cmp.two .v2`（kit.css 1313–1317 / 1351–1354，稿图 174）：两列的格子，一栏 = 一个方向；三栏以上两栏一排往下排；底下那行小字。
///   .v2 { grid 1fr 1fr; gap 12; margin-top 8 }  span { border-left 3px --lime（白天黑）; padding-left 9 }
///   small { 700 11/1 Noto、字距 .1em、#E4E2DA（白天 #4F4E4A）}  b { margin-top 6; Anton 32/1、字距 .01em、荧光黄（白天黑）}
///   i { margin-top 5; mono 9/1.4、字距 .04em、#A9A8A1（白天 #6A6A70）}
///   第五轮（kit.css 1361–1363 / 1388，稿图 188 / 189）：`.v2 { row-gap: 10px }`（两栏一排往下排时排与排之间 10）；
///   `i.also { margin-top: 2px; color: #E4E2DA（白天 #0C0C0E）}`（栏下另起的「另有 ¥5,000 · 1 笔」）；英文 `.v2 i { letter-spacing: 0 }`。
struct KeeperAnswerSplitColumns: View {
    let split: KeeperAnswerSplit
    let light: Bool

    var body: some View {
        let rows = stride(from: 0, to: split.columns.count, by: 2).map { Array(split.columns[$0..<min($0 + 2, split.columns.count)]) }
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, pair in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Array(pair.enumerated()), id: \.offset) { _, column in
                        KeeperAnswerSplitColumn(column: column, light: light)
                    }
                    if pair.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                }
            }
        }
        .padding(.top, 8)
        KeeperAnswerSmallNote(text: split.note, light: light)
    }
}

/// 一栏：左边一道 3pt 的竖线、小标题、大数、「N 笔 · 我欠的」、别的币种一个一行（188）。
struct KeeperAnswerSplitColumn: View {
    let column: KeeperAnswerSplit.Column
    let light: Bool

    @Environment(\.stEnglish) private var en

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: column.title)
                .stType(.sans(.bold, 11, lh: 1, em: 0.1))
                .foregroundStyle(light ? ST.Color.hex(0x4F4E4A) : ST.Color.hex(0xE4E2DA))
            // 稿图 32pt；放不下（一栏约 148pt，「£123,456.78」这种）才一档一档换小（⛔ 不用 minimumScaleFactor：`.stType` 钉死了行高，
            // Anton 的字身比行盒高，它会把放得下的数也缩成一半 —— 第一版实拍 174 就是这样）。
            ViewThatFits(in: .horizontal) {
                KeeperAnswerSplitBig(text: column.big, size: 32, light: light)
                KeeperAnswerSplitBig(text: column.big, size: 24, light: light)
                KeeperAnswerSplitBig(text: column.big, size: 18, light: light)
            }
            .padding(.top, 6)
            Text(verbatim: column.sub)
                .stType(.mono(9, lh: 1.4, em: en ? 0 : 0.04))
                .foregroundStyle(light ? ST.Color.hex(0x6A6A70) : ST.Color.hex(0xA9A8A1))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 5)
            KeeperAnswerSplitAlso(lines: column.also, light: light, en: en)
        }
        .padding(.leading, 12)                                      // 3px 竖线 + 9px
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) {
            Rectangle().fill(light ? ST.Color.black : ST.Color.lime).frame(width: 3)
        }
    }
}

/// 栏下另起的那几行（188 `i.also`）：别的币种一个一行「另有 ¥5,000 · 1 笔」；mono 9/1.4、margin-top 2、#E4E2DA（白天 #0C0C0E）；英文字距 0。
struct KeeperAnswerSplitAlso: View {
    let lines: [String]
    let light: Bool
    let en: Bool

    var body: some View {
        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
            Text(verbatim: line)
                .stType(.mono(9, lh: 1.4, em: en ? 0 : 0.04))
                .foregroundStyle(light ? ST.Color.hex(0x0C0C0E) : ST.Color.hex(0xE4E2DA))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
    }
}

/// 一栏的大数（`.v2 b`：Anton、字距 .01em、荧光黄 / 白天黑），按给的字号、不折行。
struct KeeperAnswerSplitBig: View {
    let text: String
    let size: CGFloat
    let light: Bool

    var body: some View {
        Text(verbatim: text)
            .stType(.display(size, lh: 1, em: 0.01))
            .foregroundStyle(light ? ST.Color.black : ST.Color.lime)
            .lineLimit(1)
            .fixedSize()
    }
}

/// 一行小票卡（`show_receipt`；稿图 84 的「打开刚才那笔」）：点了才进小票页。今天的写时刻，更早的写日期。
struct KeeperReceiptRowCardView: View {
    let model: KeeperReceiptRowModel

    @Environment(\.modelContext) private var context

    var body: some View {
        let lang = AppLanguage.current
        let rows = KeeperCardRows.rows(ids: [model.receiptID], clock: .auto(now: StreetClock.now()), showShop: true,
                                       context: context, lang: lang)
        if rows.isEmpty {
            STNote(L("那张小票已经不在了。", "That receipt is gone.", lang))
                .stDefaultMargin(top: 8)
        } else {
            KeeperSlip(rows: rows, onTapRow: KeeperAnswerCardView.open)
        }
    }
}
