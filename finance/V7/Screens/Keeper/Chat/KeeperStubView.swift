//
//  KeeperStubView.swift
//  finance · v7 AI 接口批 · 回执卡 / 没办 / 没办成 / 过期 / 等着（单元 A1；契约 docs/v7/ai/AI-CONTRACTS.md §3）
//
//  稿图 74–76 / 87（kit.js `stub`，kit.css `.stub`）：
//  .stub { margin-top: 7px; background: --white; color: --black; display: grid; grid-template-columns: auto 1fr auto auto; gap: 8px;
//          align-items: center; padding: 8px 10px 8px 8px; border-left: 6px solid --lime }
//  .stub .st { border: 2px solid --orange; color: --orange; font: 900 10px/1; letter-spacing: .16em（英文 .06em、9px）;
//              padding: 4px 3px 4px 5px; rotate(-6deg) }
//  .stub .n { font: 700 13px/1.3（英文 12px）}  .n small { block; font: 400 9px/1.45 mono; color: #666 }
//  .stub .stk { rotate(4deg) }（英文整颗藏掉）  撤销 = tg(撤销, ghost)
//  .stub.off { 透明底; color: --ink-3; border: 2px dashed --ink-3 }（左边那道也换成 2px 虚线）  .off .st / small → --ink-3
//  .stub.fail { border-left-color: --orange }  .fail .st { background: --orange; color: #000 }
//  白天：.stub { box-shadow: inset 0 0 0 2px --black; border-left: 6px solid --black }；.off { 无阴影; 2px dashed #9A9890; #8B8A85 }；
//        .fail { border-left-color: --orange }
//  .stub .n small b { font-weight: 700; color: --black }（第六轮 R6B · 稿图 197：不是主币种的回执，时刻后面那截「JPY 日元」黑色加粗；
//    撤销之后的灰纸、没办 / 没办成 / 过期的小字没有这一截）
//  grid 的后两列空着也照样占 gap（kit.js 没有 gain / undo 时塞空 span）⇒ 这里四格总在、空格宽 0。
//  点一行 → `KeeperChatActions.shared.perform(link)`；「撤销」→ `KeeperChatActions.shared.undo(recordID)`；
//  撤没撤去库里看（`KeeperStubUndone.face`），库存盘之后重画。
//  撤销之后（稿图 98，N4）：.stub.undone { background: #C9C6BD; color: #4F4E4A; border-left-color: #6A6A70 }
//    .undone .tt { line-through 2px }  .undone .st { border-color / color #4F4E4A; 透明底; rotate(-3deg) }  .undone small { #4F4E4A }
//    白天：.stub.undone { background: #DDDBD3; inset 0 0 0 2px #9A9890; border-left: 6px solid #9A9890 }
//    （kit.js `stub({ cls: 'undone', undo: false })`：没有「撤销」，也没有「+1 章」。）
//    划线粗细：SwiftUI 的 `Text.strikethrough` 不给粗细，用系统默认那一档（稿是 2px，见 N4-NOTES）。
//

import SwiftUI
import SwiftData

struct KeeperStubView: View {
    let model: KeeperStubModel

    var body: some View {
        KeeperStubRow(model: model)
            .stDefaultMargin(top: 7)
    }
}

/// 回执那一行本身（卡收起之后也用它）。
struct KeeperStubRow: View {
    let model: KeeperStubModel

    @Environment(\.modelContext) private var context
    @Environment(\.colorScheme) private var scheme
    @Environment(\.stEnglish) private var en
    /// 库存盘之后 +1（只用来让「撤销」/ 撤销之后的灰纸重算）。
    @State private var dataVersion = 0

    var body: some View {
        let _ = dataVersion
        let lang = AppLanguage.current
        let face = KeeperStubUndone.face(model, context: context, lang: lang)
        let row = HStack(alignment: .center, spacing: 8) {
            KeeperStubStamp(text: face.stamp, look: face.look)
            KeeperStubText(title: model.title, tag: model.titleTag, sub: face.sub, look: face.look, subBold: face.subBold)
            KeeperStubGain(text: en ? nil : face.gain)
            KeeperStubUndoTag(state: face.undo, recordID: model.recordID, lang: lang)
        }
        .padding(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 10))
        .modifier(KeeperStubFrame(look: face.look, light: scheme == .light))
        .contentShape(Rectangle())
        .onKeeperDataChange { dataVersion &+= 1 }
        if face.link != nil || model.undid != nil {
            row.onTapGesture { open(face.link) }
                .accessibilityAddTraits(.isButton)
        } else {
            row
        }
    }

    /// 「已撤」那一条点的时候才去查它撤回来的那样东西（`HistoryModel.destination` 要翻库，别在每次画的时候查）。
    private func open(_ link: KeeperLinkTarget?) {
        if let link {
            KeeperChatActions.shared.perform(link)
        } else if let id = model.undid, let target = KeeperStubUndone.link(undid: id, context: context) {
            KeeperChatActions.shared.perform(target)
        }
    }
}

/// 外框：办成 / 没办成是纸白条 + 左边一道（夜荧光黄 / 白天黑；没办成橙）；没办 / 过期 / 等着是虚线空框；撤销之后是灰纸。
struct KeeperStubFrame: ViewModifier {
    let look: KeeperStubFace.Look
    let light: Bool

    func body(content: Content) -> some View {
        switch look {
        case .off:
            content
                .padding(2)
                .stDashedBorder(2, light ? ST.Color.hex(0x9A9890) : ST.Color.ink3)
        case .done, .fail, .undone:
            let paper = look == .undone ? ST.Color.hex(light ? 0xDDDBD3 : 0xC9C6BD) : ST.Color.white
            let edge = look == .undone ? ST.Color.hex(0x9A9890) : ST.Color.black
            let bar: Color = switch look {
            case .fail: ST.Color.orange
            case .undone: ST.Color.hex(light ? 0x9A9890 : 0x6A6A70)
            default: light ? ST.Color.black : ST.Color.lime
            }
            content
                .background(paper)
                .overlay { if light { Rectangle().strokeBorder(edge, lineWidth: 2) } }
                .padding(.leading, 6)
                .background(alignment: .leading) { bar.frame(width: 6) }
        }
    }
}

/// 斜盖的小章。撤销之后是灰框灰字、透明底，只歪 3°（kit.css `.stub.undone .st`）。
struct KeeperStubStamp: View {
    let text: String
    let look: KeeperStubFace.Look

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink: Color = switch look {
        case .off: scheme == .light ? ST.Color.hex(0x8B8A85) : ST.Color.ink3
        case .undone: KeeperStubFace.undoneInk
        case .done, .fail: ST.Color.orange
        }
        Text(verbatim: text)
            .stType(.sans(.black, en ? 9 : 10, lh: 1, em: en ? 0.06 : 0.16))
            .foregroundStyle(look == .fail ? ST.Color.hex(0x000000) : ink)
            .lineLimit(1)
            .fixedSize()
            .padding(EdgeInsets(top: 6, leading: 7, bottom: 6, trailing: 5))   // 4 3 4 5 + 2px 边
            .background(look == .fail ? ST.Color.orange : Color.clear)
            .stBorder(2, look == .fail ? ST.Color.orange : ink)
            .rotationEffect(.degrees(look == .undone ? -3 : -6))
    }
}

/// 标题 + 一行小字。撤销之后标题划掉、字一律 #4F4E4A（kit.css `.stub.undone`）。
/// 牵涉欠条的标题里夹一颗方向标（稿图 94 / 95：`.stub .tt .tg { vertical-align: 1px }`，N5）。
/// 下一版 · 小屏（设计 DA §3 W1 / W2 / W3，D1 Q10，所有者已点头；窄屏 = 窗口宽 < 402 才生效，402 及更宽原来的视图一个像素不变）：
/// 标题里店名 / 「→ 名字」/ 金额是一整块不拆（「咖 / 啡铺」）、末行不留孤字、有「 · 」的只在「 · 」后断；小字也只在「 · 」后断（`KeeperStubTitle` / `KeeperStubSub`）。
struct KeeperStubText: View {
    let title: String
    var tag: KeeperStubTitleTag? = nil
    let sub: String?
    let look: KeeperStubFace.Look
    /// 小字里黑色加粗的那几段（只在办成的 `.done` 上画；默认没有）。
    var subBold: [String] = []

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink3: Color = scheme == .light ? ST.Color.hex(0x8B8A85) : ST.Color.ink3
        let (titleInk, subInk): (Color, Color) = switch look {
        case .off: (ink3, ink3)
        case .undone: (KeeperStubFace.undoneInk, KeeperStubFace.undoneInk)
        case .done, .fail: (ST.Color.black, ST.Color.hex(0x666666))
        }
        VStack(alignment: .leading, spacing: 0) {
            KeeperStubTitle(title: title, tag: tag, struck: look == .undone, ink: titleInk)
                .foregroundStyle(titleInk)
                .fixedSize(horizontal: false, vertical: true)
            if let sub {
                KeeperStubSub(sub: sub, bold: look == .done ? subBold : [])
                    .foregroundStyle(subInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 回执小条的标题（sans 700 13 / 1.3，英文 12）：402 及更宽 = 原来的 `Text`（有方向标的夹一颗标）；窄屏一行放得下 = 同一个 `Text`（`ViewThatFits` / `STFoldText` 的第一支），
/// 放不下 = 按规矩排：店名 / 目标名 / 金额不拆，「 → 名字」整块跟在前面那块后面（箭头前断），有「 · 」的只在「 · 」后断，末行不留孤字；
/// 方向标和前后的字一起排（`KeeperStubTitleLayout`）。读屏标签 = 原句（标题的纯字）。
struct KeeperStubTitle: View {
    let title: String
    var tag: KeeperStubTitleTag? = nil
    let struck: Bool
    let ink: Color

    @Environment(\.stEnglish) private var en
    @Environment(\.stNarrow) private var narrow
    @Environment(\.displayScale) private var scale

    private var style: STType { .sans(.bold, en ? 12 : 13, lh: 1.3) }

    var body: some View {
        if !narrow, tag != nil {
            titleText.strikethrough(struck, color: ink).stType(style)
        } else if let tag {
            ViewThatFits(in: .horizontal) {
                titleText.strikethrough(struck, color: ink).stType(style).fixedSize(horizontal: true, vertical: false)
                KeeperStubTitleMarkFold(tag: tag, label: title, style: style, struck: struck, ink: ink)
            }
        } else {
            // 402 及更宽（辰补）：没有方向标的标题也接折行件（`wideJudged`：一行放得下 / 系统折得合规 / 判不准 = 原来那个 `Text`；带方向标的标题这一轮不动）
            STFoldText(title, style: style, blocks: Self.blocks(title), avoidOrphan: !title.contains(" · "),
                       naturalWrap: !title.contains(" · "), wideJudged: true, original: STRich.plain(title).stType(style))
                .strikethrough(struck, color: ink)
        }
    }

    /// 标题里整块不拆的（W3）：有「 → 」的按箭头切（`STFieldFold.blocks`：「店名 金额」一块、「→ 名字」一块）；没有「 · 」也没有箭头的，
    /// 空格隔开的带汉字的词（店名 / 人名 / 「还剩」这样的词，≥ 2 个字）各自一块，不在字中间断；有「 · 」的每一段本来就是一块。
    static func blocks(_ s: String) -> [String] {
        if s.contains(" → ") { return STFieldFold.blocks(s) }
        guard !s.contains(" · ") else { return [] }
        return s.split(separator: " ").map(String.init).filter { word in
            word.count >= 2 && word.unicodeScalars.contains { STVerticalText.isUpright($0) }
        }
    }

    private var titleText: Text {
        guard let tag else { return STRich.plain(title) }
        let lang = AppLanguage.current
        let mark = STDirTag.inline(tag.dir, lang: lang, english: en, scale: scale, placement: .raised(1))
        let head = tag.before.isEmpty ? Text(verbatim: "") : Text(verbatim: tag.before + " ")
        let tail = tag.after.isEmpty ? Text(verbatim: "") : Text(verbatim: " " + tag.after)
        return (head + mark + tail + Text(STRich.greedyTail)).accessibilityLabel(Text(verbatim: title))
    }
}

/// 带方向标的标题放不下一行：前半句、标、后半句一块一块排（`STFold.flow`：「→ 名字」整块、末行不留孤字，中文「词」按前面两个字算），标和字一样当一块、前后各一个空格。
/// 读屏合成一个元素，标签 = 原句（标题的纯字，标不单独念）。
struct KeeperStubTitleMarkFold: View {
    let tag: KeeperStubTitleTag
    let label: String
    let style: STType
    /// 撤销之后的灰纸：字划掉（标不划，和原来夹在 `Text` 里的那张图一样）。
    let struck: Bool
    let ink: Color

    /// 标题的块：前半句的块 + 标（`markIndex`）+ 后半句的块。
    static func atoms(before: String, after: String) -> (atoms: [STFold.Atom], markIndex: Int) {
        var out = before.isEmpty ? [] : STFold.atoms(before, blocks: KeeperStubTitle.blocks(before))
        if !out.isEmpty { out[out.count - 1].gapAfter = true; out[out.count - 1].breakAfter = 0 }
        let tail = after.isEmpty ? [] : STFold.atoms(after, blocks: KeeperStubTitle.blocks(after))
        let markIndex = out.count
        out.append(STFold.Atom(text: "", gapAfter: !tail.isEmpty, breakAfter: tail.isEmpty ? nil : 0, kind: .other))
        return (out + tail, markIndex)
    }

    var body: some View {
        let lang = AppLanguage.current
        let built = Self.atoms(before: tag.before, after: tag.after)
        KeeperStubTitleLayout(atoms: built.atoms, space: STMeasure.width(" ", style), markIndex: built.markIndex, raise: 1) {
            ForEach(built.atoms.indices, id: \.self) { i in
                if i == built.markIndex {
                    STDirTag(dir: tag.dir, lang: lang).fixedSize()
                } else {
                    STFoldAtomText(atom: built.atoms[i], style: style, rich: nil).strikethrough(struck, color: ink)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityAddTraits(.isStaticText)
    }
}

/// `KeeperStubTitleMarkFold` 的排版：子视图 = 每块字 + 在 `markIndex` 的那颗方向标，按 `STFold.flow` 排成一行一行；每行高 = 一块字的行盒；
/// 标的字基线比这一行的基线高 `raise`（`.stub .tt .tg { vertical-align: 1px }`），标自己的上下探出不撑高这一行（和原来夹在 `Text` 里的图一样）。
struct KeeperStubTitleLayout: Layout {
    var atoms: [STFold.Atom]
    var space: CGFloat
    var markIndex: Int
    var raise: CGFloat

    struct Cache {
        var widths: [CGFloat] = []
        var lineHeight: CGFloat = 0
        var baseline: CGFloat = 0
        var markBaseline: CGFloat = 0
    }

    func makeCache(subviews: Subviews) -> Cache {
        var c = Cache()
        c.widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        if let i = subviews.indices.first(where: { $0 != markIndex }) {
            let d = subviews[i].dimensions(in: .unspecified)
            c.lineHeight = d.height
            c.baseline = d[.firstTextBaseline]
        }
        if subviews.indices.contains(markIndex) { c.markBaseline = subviews[markIndex].dimensions(in: .unspecified)[.firstTextBaseline] }
        return c
    }

    private func rows(_ width: CGFloat?, _ cache: Cache) -> [Range<Int>] {
        let n = min(atoms.count, cache.widths.count)
        guard n > 0 else { return [] }
        guard let width, width.isFinite else { return [0..<n] }
        return STFold.flow(atoms: atoms, widths: cache.widths, space: space, maxWidth: width, avoidOrphan: true).ranges
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let rs = rows(proposal.width, cache)
        guard !rs.isEmpty else { return .zero }
        let widest = rs.map { STFold.lineWidth($0, atoms: atoms, widths: cache.widths, space: space) }.max() ?? 0
        var w = widest
        if rs.count > 1, let p = proposal.width, p.isFinite { w = max(p, widest) }
        return CGSize(width: w, height: CGFloat(rs.count) * cache.lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        for (row, r) in rows(bounds.width, cache).enumerated() {
            var x = bounds.minX
            let y = bounds.minY + CGFloat(row) * cache.lineHeight
            for i in r {
                let dy = i == markIndex ? cache.baseline - cache.markBaseline - raise : 0
                subviews[i].place(at: CGPoint(x: x, y: y + dy), anchor: .topLeading, proposal: .unspecified)
                x += cache.widths[i] + (atoms[i].gapAfter ? space : 0)
            }
        }
    }
}

/// 回执小条标题下面那行小字（mono 9 / 1.45；办成的、带加粗段的那几段 mono 9 粗、黑）：402 及更宽 = 原来的 `Text`（读屏念整句）；
/// 窄屏一行放不下只在「 · 」后折（W1：「·」留在上一行行尾、一段之内不断；有 `\n` 的小字一行一行各自排），读屏标签 = 原句。
struct KeeperStubSub: View {
    let sub: String
    let bold: [String]

    @Environment(\.stNarrow) private var narrow

    private static let style = STType.mono(9, lh: 1.45)
    private static let boldFont = STType.mono(9, bold: true, lh: 1.45).font

    /// 按「\n」拆成一行一行，每行带着自己那几段（亮段怎么找同 `STRich.runs`：在整句里按顺序找一遍再按行切开）。
    static func lines(_ sub: String, bold: [String]) -> [[STRich.Run]] {
        var out: [[STRich.Run]] = [[]]
        for r in STRich.runs(sub, bold: bold) {
            let pieces = r.text.components(separatedBy: "\n")
            for (k, piece) in pieces.enumerated() {
                if k > 0 { out.append([]) }
                if !piece.isEmpty { out[out.count - 1].append(STRich.Run(text: piece, bold: r.bold)) }
            }
        }
        return out
    }

    var body: some View {
        if narrow {
            VStack(alignment: .leading, spacing: 0) {
                let rows = Self.lines(sub, bold: bold)
                ForEach(rows.indices, id: \.self) { i in
                    KeeperStubSubLine(runs: rows[i], hasBold: !bold.isEmpty)
                }
            }
        } else if sub.contains("\n") {
            KeeperStubSubWideRows(sub: sub, bold: bold)
        } else {
            // 402 及更宽（辰补）：一行的小字走折行件（`wideJudged`：放得下 / 折得合规 / 判不准 = 原来那个 `Text`）
            KeeperStubSubLine(runs: Self.lines(sub, bold: bold)[0], hasBold: !bold.isEmpty, wide: true)
        }
    }

    /// 原来的整段（402 及更宽）。
    static func original(_ sub: String, bold: [String]) -> Text {
        bold.isEmpty ? STRich.plain(sub) : STRich.text(STRich.runs(sub, bold: bold), boldFont: boldFont, boldColor: ST.Color.black)
    }
}

/// 402 及更宽、有「\n」的小字（辰补）：每一行各自按 `STFold.wideChoice` 判，都不用换 = 还是原来那一个 `Text`（整段高一个像素不差）；
/// 有一行折坏了（「…month / £64.80」）而且换了不多占行 = 窄屏那一份（每一行各自折、「·」后断、末行不留孤字）。
struct KeeperStubSubWideRows: View {
    let sub: String
    let bold: [String]

    private static let style = STType.mono(9, lh: 1.45)

    var body: some View {
        let rows = KeeperStubSub.lines(sub, bold: bold)
        let texts = rows.map { $0.map(\.text).joined() }
        STWideFoldChoiceLayout(arrangement: .rows, atoms: texts.map { STFold.atoms($0) }, style: Self.style) {
            KeeperStubSub.original(sub, bold: bold).stType(Self.style)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows.indices, id: \.self) { i in
                    KeeperStubSubLine(runs: rows[i], hasBold: !bold.isEmpty)
                }
            }
            ForEach(texts.indices, id: \.self) { i in
                STRich.plain(texts[i]).stType(Self.style)
            }
        }
        .stOneReadout(sub)
    }
}

/// 小字的一行（`KeeperStubSub` 窄屏那一支）。
struct KeeperStubSubLine: View {
    let runs: [STRich.Run]
    let hasBold: Bool
    /// 402 及更宽那一支（辰补）：判法按宽屏（`STFoldText(wideJudged:)`）；窄屏那一份默认 false，一个字不动。
    var wide = false

    private static let style = STType.mono(9, lh: 1.45)
    private static let boldStyle = STType.mono(9, bold: true, lh: 1.45)
    private static let boldFont = STType.mono(9, bold: true, lh: 1.45).font

    private func original(_ text: String) -> Text {
        hasBold ? STRich.text(runs, boldFont: Self.boldFont, boldColor: ST.Color.black) : STRich.plain(text)
    }

    var body: some View {
        let text = runs.map(\.text).joined()
        if text.isEmpty {
            Text(verbatim: "").stType(Self.style)
        } else {
            STFoldText(text, style: Self.style, avoidOrphan: !text.contains(" · "), naturalWrap: !text.contains(" · "),
                       rich: hasBold ? STFoldRich(runs: runs, color: ST.Color.black, font: Self.boldFont, boldStyle: wide ? Self.boldStyle : nil) : nil,
                       wideJudged: wide, original: original(text).stType(Self.style))
        }
    }
}

extension KeeperStubFace {
    /// 撤销之后灰纸上的字和章（kit.css `.stub.undone` 的 #4F4E4A，夜昼同一个）。
    static let undoneInk = ST.Color.hex(0x4F4E4A)
}

/// 右边「+1 章」：荧光黄贴纸，转 4°（`.stub .stk`）。没有就是一格空的。
struct KeeperStubGain: View {
    let text: String?

    @Environment(\.stEnglish) private var en

    var body: some View {
        if let text {
            Text(verbatim: text)
                .stType(.mono(10, bold: true, lh: 1, em: en ? 0.04 : 0.08))
                .foregroundStyle(ST.Color.black)
                .fixedSize()
                .padding(EdgeInsets(top: 6, leading: 9, bottom: 6, trailing: 9))
                .background(ST.Color.lime)
                .stBorder(2, ST.Color.black)
                .stHardShadow(ST.Color.black, 3)
                .rotationEffect(.degrees(4))
        } else {
            Color.clear.frame(width: 0, height: 0)
        }
    }
}

/// 「撤销」/「已撤销」（tg ghost）。没有就是一格空的。
struct KeeperStubUndoTag: View {
    let state: KeeperStubCopy.Undo
    let recordID: UUID?
    let lang: String

    var body: some View {
        if let title = KeeperStubCopy.undoTitle(state, lang: lang) {
            if state == .available, let recordID {
                Button { KeeperChatActions.shared.undo(recordID) } label: { STTag(title, style: .ghost) }
                    .buttonStyle(STPressStyle())
                    .stTouchTarget()
            } else {
                STTag(title, style: .ghost)
            }
        } else {
            Color.clear.frame(width: 0, height: 0)
        }
    }
}
