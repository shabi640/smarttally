//
//  STPaperNote.swift —— kit.js `pnote(text, { btn, btnCls = 'paper' })` / kit.css `.pnote`
//
//  .pnote { margin-top: 10px; background: --white; color: --black; border: 3px solid --black; padding: 10px 12px;
//           display: flex; gap: 12px; align-items: center; justify-content: space-between }
//  .pnote .tx { font: 500 12px/1.55; flex: 1 }   .tx b { font-weight: 900 }
//  .pnote .tx small { display: block; font: 400 9px/1.4 mono; letter-spacing: .18em; color: #666; margin-bottom: 4px }  英文 .1em
//  .pnote .bt { flex: none }（kit.js：`bt ${btnCls} sm`，默认 paper）
//  .pnote ul { margin: 6px 0 0; padding-left: 16px; font: 500 12px/1.6 }   英文 11px/1.5
//  纸条两种主题一样（纸白）。
//  `size`：正文字号，默认 12（上面的 .pnote .tx）；「从备份恢复」那一族（弹层里的纸条、217b 页上那张）是 13（设计 §21 的 `.pnote.rsay`：500 13/1.55）。
//  `warn`：.pnote.warn { border-left: 8px solid var(--orange) } —— 左边换成 8px 的橙边（CSS 的边在拐角斜着对接，橙边上下两头是斜的）；左内边距补到 8 + 12。默认 false。
//        （设置 › 订阅的 `SubWarnNote`、欠条的 `OwedWarnNote` 各有一份只给自己那一族用的同样的画法，没动；这里是设计层里的版本。）
//

import SwiftUI

struct STPaperNote: View {
    /// <small> 那一行（「11.23 · 昨天没收摊」）
    var small: String?
    var text: STStripPart?
    /// <ul><li>…（「HOW · 怎么玩」那种）
    var items: [String] = []
    var button: String?
    var buttonIcon: String?
    var buttonStyle: STButton.Style = .paper
    /// 正文字号（默认 12；见文件头）。
    var size: CGFloat = 12
    /// 正文里不许拆开的整块（W3：日期「30 Nov」、名字……原句里的子串；窄屏折行时用，402 不看）。默认空。
    var blocks: [String] = []
    /// 橙边（`.pnote.warn`；见文件头）。
    var warn: Bool = false
    var onButton: () -> Void

    @Environment(\.stEnglish) private var en

    init(small: String? = nil, text: STStripPart? = nil, items: [String] = [], button: String? = nil, buttonIcon: String? = nil,
         buttonStyle: STButton.Style = .paper, size: CGFloat = 12, blocks: [String] = [], warn: Bool = false, onButton: @escaping () -> Void = {}) {
        self.small = small; self.text = text; self.items = items; self.button = button; self.buttonIcon = buttonIcon
        self.buttonStyle = buttonStyle; self.size = size; self.blocks = blocks; self.warn = warn; self.onButton = onButton
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                if let small {
                    STPaperNoteSmall(text: small, style: .mono(9, lh: 1.4, em: en ? 0.1 : 0.18))
                        .foregroundStyle(ST.Color.hex(0x666666))
                        .padding(.bottom, 4)
                }
                if let text {
                    STPaperNoteText(text: text, size: size, blocks: blocks)
                }
                if !items.isEmpty {
                    let li = en ? STType.sans(.medium, 11, lh: 1.5) : STType.sans(.medium, 12, lh: 1.6)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 0) {
                                // list-style disc：圆点在 padding-left 16 的区里（Chrome 的 disc ≈ 0.33em 直径，离字 ~0.5em）
                                Circle().fill(ST.Color.black).frame(width: li.size * 0.36, height: li.size * 0.36)
                                    .frame(width: 16, alignment: .center)
                                    .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + li.size * 0.08 }
                                STPaperNoteItemText(text: item, style: li)
                            }
                        }
                    }
                    .padding(.top, 6)
                }
            }
            .foregroundStyle(ST.Color.black)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let button {
                STButton(button, icon: buttonIcon, style: buttonStyle, small: true, action: onButton)
                    .fixedSize()
            }
        }
        .padding(.vertical, 13)
        .padding(.leading, warn ? 8 + 12 : 15)
        .padding(.trailing, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ST.Color.white)
        .modifier(STPaperNoteFrame(warn: warn))
        .stDefaultMargin(top: 10)
    }
}

/// 纸条的 <small> 一行：402 及更宽 = 原来的 `Text`；窄屏一行放不下只在「 · 」后折（W1：「·」留在上一行行尾、一段之内不断，「首月免费」这种连着写的一段不拆；
/// 没有「 · 」的整句末行不留孤字，`STFoldText`：折得合规还是原来那个 `Text`；读屏标签 = 原句）。
struct STPaperNoteSmall: View {
    let text: String
    let style: STType

    var body: some View {
        STFoldText(text, style: style, avoidOrphan: !text.contains(" · "), naturalWrap: !text.contains(" · "),
                   wideJudged: true, original: STRich.plain(text).stType(style))
    }
}

/// 纸条里 <li> 的一条（500 11 / 1.5 英文、12 / 1.6 中文，前面一个圆点）：402 及更宽 = 原来的 `STRich.plain`；窄屏一行放不下时末行不留孤字（W2，一个汉字 / ≤ 6 个字母的词 / 一个金额，
/// 把前面那个词带下去，设计 DA §3 第一类，compact-switch I A5：05 英「…even on a no-spend」/「day」⇒「…even on a」/「no-spend day」；「no-spend」是一整块，D1 Q13）。
/// `STFoldText`：折得合规还是原来那个 `Text`（`hyphen: .whenSplit`：系统没在连字符处断、折得合规就留原视图）；读屏标签 = 原句；外面那层 `HStack(alignment: .firstTextBaseline)` 照旧按首行基线对齐圆点。
struct STPaperNoteItemText: View {
    let text: String
    let style: STType

    var body: some View {
        STFoldText(text, style: style, avoidOrphan: true, hyphen: .whenSplit, wideJudged: true, original: STRich.plain(text).stType(style))
    }
}

/// 纸条正文（500 12 / 1.55，加粗段 900）：402 及更宽 = 原来的 `STRich.text`；窄屏一行放不下时末行不留孤字（W2，一个汉字 / ≤ 6 个字母的词 / 一个金额，把前面那个词带下去；
/// `STFoldText` + `STFoldRich`：折得合规还是原来那个 `Text`，一块一块摆时每块带着自己那段的字重；读屏标签 = 原句）。
struct STPaperNoteText: View {
    let text: STStripPart
    let size: CGFloat
    /// 正文里不许拆开的整块（W3：日期「30 Nov」……；原句里的子串，按出现顺序找，找不到的跳过）。默认空 = 和以前一样。
    var blocks: [String] = []

    private var style: STType { .sans(.medium, size, lh: 1.55) }
    private var boldFont: Font { STType.sans(.black, size, lh: 1.55).font }
    /// 加粗段的字样（量宽用）：402 及更宽才给（辰补）—— 不给的话带加粗段的句子判「系统折得合不合规」用的是子视图量的宽（每块向上取整、十几块加起来多出 2、3 点），
    /// 模拟的断点比系统实际的早一块，判不准一律留原视图（24 中「· 房 / 子 ·」、127 中「删空不 / 写」就这么漏掉的）。窄屏不给（一个字不动）。
    private var boldStyle: STType { .sans(.black, size, lh: 1.55) }

    @Environment(\.stNarrow) private var narrow

    private func original() -> some View {
        STRich.text(STRich.runs(text.text, bold: text.bold), boldFont: boldFont).stType(style)
    }

    var body: some View {
        STFoldText(text.text, style: style, blocks: blocks, avoidOrphan: true,
                   rich: text.bold.isEmpty ? nil : STFoldRich(text.text, bold: text.bold, font: boldFont, boldStyle: narrow ? nil : boldStyle),
                   wideJudged: true, original: original())
    }
}

/// 橙边纸条那两份各自的画法（`OwedWarnNote`、`SubWarnNote`，127 / 129）用的正文：窄屏 = 它们原来的那个 `Text`（一个字不动）；402 及更宽 = `STPaperNoteText`
/// （同样的字样、同样的加粗段，一行放得下 / 折得合规 / 判不准都还是原来那个 `Text`；折坏了才按规矩排：127 中「删空不 / 写。」、129 中「就接着联 / 网。」）。
struct STPaperNoteWideText: View {
    let text: String
    var bold: [String] = []

    @Environment(\.stNarrow) private var narrow

    var body: some View {
        if narrow {
            STRich.text(STRich.runs(text, bold: bold), boldFont: STType.sans(.black, 12, lh: 1.55).font)
                .stType(.sans(.medium, 12, lh: 1.55))
        } else {
            STPaperNoteText(text: STStripPart(text, bold: bold), size: 12)
        }
    }
}

/// 到期后掌柜页上那张纸条（`SubscriptionLapseCard`，110 / 129 / 130）画正文用的：它原来是裸 `Text(verbatim:)`（没有防孤字的隐形尾巴）。
/// 现在窄屏、宽屏一样：`STFoldText`（`wideJudged`，原视图仍是同一个 `Text(verbatim:)`），整句末行不留孤字（SE 110 英「…work as / usual.」末行只剩「usual.」）：
/// 放得下 / 折得合规 / 判不准都是原视图一个像素不挪，折坏了（129 中「就接着联 / 网。」、110 英孤词）才按规矩排。
struct STPaperNotePlainWideText: View {
    let text: String

    private static let style = STType.sans(.medium, 12, lh: 1.55)

    var body: some View {
        STFoldText(text, style: Self.style, avoidOrphan: true, wideJudged: true, original: Text(verbatim: text).stType(Self.style))
    }
}

/// 纸条的边：默认 3px 黑边（`stBorder`，和以前一样）；`warn` 时上、右、下三道 3px 黑边 + 左边 8px 的橙边（上下两头按 CSS 边的对接斜切）。
private struct STPaperNoteFrame: ViewModifier {
    let warn: Bool

    func body(content: Content) -> some View {
        if warn {
            content
                .overlay { STPaperWarnBorder().fill(ST.Color.black, style: FillStyle(eoFill: true)) }
                .overlay(alignment: .leading) { STPaperWarnEdge().fill(ST.Color.orange).frame(width: 8) }
        } else {
            content.stBorder(3, ST.Color.black)
        }
    }
}

/// 上、右、下三道 3px 的黑边（左边那道归橙边）。
private struct STPaperWarnBorder: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addRect(r)
        p.addRect(CGRect(x: r.minX, y: r.minY + 3, width: r.width - 3, height: r.height - 6))
        return p
    }
}

/// 左边 8px 的橙边：上下两头按 CSS 边的对接斜切（上边、下边各 3px 厚）。
private struct STPaperWarnEdge: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + 3))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - 3))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
