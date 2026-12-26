//
//  STBlackBlock.swift —— kit.js `blk({ k, right, big, side, capL, capR, body })` / kit.css `.blk`
//
//  .blk { margin-top: 14px; background: --black; color: --white; border: 3px solid --black; padding: 12px 14px 12px;
//         box-shadow: var(--shadow-pop) }                                   ← 6,6 硬阴影：夜街 lime / 白天 #0C0C0E
//  .blk .k { font: 400 11px/1 mono; letter-spacing: .24em; color: --lime; flex; space-between; align-items: center }
//  .blk .v { display: flex; align-items: baseline; gap: 12px; margin-top: 8px }
//  .blk .v b { font: 400 54px/1 Anton; letter-spacing: .01em }   .v b.ph { color: #555 }（白天 #B9B6AD）
//  .blk .v > span { font: 400 11px/1.55 mono; color: #BDBDB5 }
//  .blk .cap { margin-top: 8px; font: 400 10px/1.5 mono; color: #BDBDB5; flex; space-between; letter-spacing: .04em; gap: 10px }
//  .blk .cap b { color: --white; font-weight: 400 }
//  白天：.blk { background: #FFFFFF; color: --black; border-color: --black }；.k → --lime-text；.v > span / .cap → #4F4E4A；.cap b → --black
//  英文：.blk .k letter-spacing .14em
//  里面的 body（章的小方块、20 格条、按钮）按 CSS 块级流排（STFlow：各自的 margin-top）。
//
//  下一版 · 小屏（设计 DA §3，所有者已点头；都只在窄屏 = 窗口宽 < 402 上生效，402 及更宽一个像素不变）：
//  · R2  `.cap` 两段 + 12 一行放不下 ⇒ 上下两行、都靠左、左段在上（`STCapRow` = `STMetaRow(gap: 12, flexGap: 10)`）；叠开后某一段自己还比行宽长，
//        那一段只在「 · 」后折（W1，`STFoldText`，亮段 `.cap b` 照样亮）；放得下 = 原来的 `STFlexRow(gap: 10)`，逐点同。
//  · W1  `side` 小字只在「 · 」后折（`STBlackBlockSide`；「\n」隔开的几行各算各的）；每一行都放得下 = 原来那一个 `Text`；有一行要折，叠起来的高按总行数算、取整一次（`STLineStackLayout`）。
//  · 位数多（宽一）：别的黑块（没开 `fitsBig`）大数右边的小字本来就会在右边折行（SE 上英镑也折成三四行，那是对的）；只有右边剩下的宽（块宽 − 大数 − 12）
//        连小字里最宽的一小段（按换行和「 · 」切开）一行都放不下时，小字整个挪到大数下面、靠左、宽 = 整块宽（折行照现在那一套）；大数自己比块宽就一档一档缩（`STTodayBigFit.shrunkSizes`）。
//        放得下 = 原来的 `HStack`，一个像素不变。判法在 `STTodayBigFit.mode`（`sideWidth` 传「最宽的一小段」）。
//  · K1  `.k` 那一行：小标 + 8 + 角标放不下 ⇒ 角标掉到小标下面一行、靠左，隔 6，右缘不出块的内边距（`STBlackBlockKRow`）；放得下 = 原来那一行（小标和角标按各自的中线对齐，同 `HStack(alignment: .center)`）。
//


import SwiftUI

struct STBlackBlock<Right: View, Body: View>: View {
    var k: String
    var big: String
    /// 大数是占位（灰）：.v b.ph
    var bigPlaceholder: Bool = false
    /// 大数右边的小字（可多行，"\n" 换行）
    var side: String?
    var side2: [String] = []
    var capL: STStripPart?
    var capR: STStripPart?
    var right: Right
    var content: Body
    /// 大数和右边小字并排放不下时的处理（`STTodayBigFit`，550）：小字挪到大数下一行；大数自己比块宽就缩。只有今天块打开，别的黑块照旧。
    var fitsBig = false

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    init(k: String, big: String, bigPlaceholder: Bool = false, side: String? = nil,
         capL: STStripPart? = nil, capR: STStripPart? = nil, fitsBig: Bool = false,
         @ViewBuilder right: () -> Right, @ViewBuilder body: () -> Body) {
        self.k = k; self.big = big; self.bigPlaceholder = bigPlaceholder; self.side = side
        self.capL = capL; self.capR = capR; self.fitsBig = fitsBig; self.right = right(); self.content = body()
    }

    var body: some View {
        let light = scheme == .light
        let capColor = light ? ST.Color.hex(0x4F4E4A) : ST.Color.hex(0xBDBDB5)
        let capBold = light ? ST.Color.black : ST.Color.white
        STFlow {
            STBlackBlockKRow(k: k, color: light ? ST.Color.limeText : ST.Color.lime, english: en) { right }
            STBlackBlockValueRow(big: big, placeholder: bigPlaceholder, side: side, capColor: capColor, fitsBig: fitsBig)
                .frame(maxWidth: .infinity, alignment: .leading)
                .stDefaultMargin(top: 8)
            content
            if capL != nil || capR != nil {
                STCapRow(capL: capL ?? "", capR: capR ?? "", color: capColor, bold: capBold, flexGap: 10)
                    .stDefaultMargin(top: 8)
            }
        }
        .padding(.top, 15)
        .padding(.bottom, 15)
        .padding(.horizontal, 17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(light ? ST.Color.pureWhite : ST.Color.black)
        .stBorder(3, ST.Color.black)
        .stPopShadow()
        .stDefaultMargin(top: 14)
    }
}

/// 今天块大数 + 右边小字的排法（550；只给 `fitsBig` 的黑块用，别的黑块照旧并排）。纯规则，单测钉。
/// 先并排（大数 + 12 + 小字放得下 = 原来那一行，一个像素不变）→ 放不下小字挪到大数下一行、靠左（原字号）→ 大数自己比块宽才一档一档缩（小字仍在下一行）。
enum STTodayBigFit {
    static let fullSize: CGFloat = 54
    /// 缩的各档字号（从大到小，每档 2）；缩到最小一档还放不下就用最小一档。
    static let shrunkSizes: [CGFloat] = stride(from: 52, through: 20, by: -2).map { (v: Int) -> CGFloat in CGFloat(v) }
    /// `.blk .v { gap: 12 }`
    static let gap: CGFloat = 12
    /// 小字掉到下一行时和大数之间的空（同 K1 叠开后的 6：`STBlackBlockKLayout.stackGap`）。
    static let stackGap: CGFloat = 6

    enum Mode: Equatable {
        case beside
        case below
        case shrunk(CGFloat)
    }

    /// 小字里一行放得下的「一小段」：先按换行切行、再按「 · 」切段（别的黑块判「右边放不下」只看最宽的一段，宽一）。
    static func sideSegments(_ side: String) -> [String] {
        side.components(separatedBy: "\n").flatMap { (row: String) -> [String] in
            row.components(separatedBy: " · ").map { (seg: String) -> String in seg.trimmingCharacters(in: .whitespaces) }
        }.filter { (seg: String) -> Bool in !seg.isEmpty }
    }

    /// 最宽的一小段一行要多宽（CoreText 量的，加 `measuredSlack`）。没有小字 = nil。
    static func minSegmentWidth(side: String?, style: STType) -> CGFloat? {
        guard let side else { return nil }
        // 每一段连行尾的「 ·」一起量（折行时「·」留在上一行行尾，一行实际要的宽 = 段 + 「 ·」；宽三：KRW SE 中文 42「工资 1 ·」差一个点就被折成一字一行）；每一行最后一段后面没有「·」
        var widest: CGFloat = 0
        for row in side.components(separatedBy: "\n") {
            let segs = row.components(separatedBy: " · ").map { (seg: String) -> String in seg.trimmingCharacters(in: .whitespaces) }.filter { (seg: String) -> Bool in !seg.isEmpty }
            for (i, seg) in segs.enumerated() {
                widest = max(widest, STMeasure.width(i < segs.count - 1 ? seg + " ·" : seg, style))
            }
        }
        guard widest > 0 else { return nil }
        return widest + measuredSlack
    }
    /// 负数：差 0.5 点以内的边界上宁可不挪（今天就放得下、一行贴着右边的英镑样子一个像素都不许变，GBPP 套 65 英 SE 就是这样）；真放不下的差得远（韩元 / 越南盾差几十点）。
    /// 宽二定的是 2；宽三 KRW SE 中文 42（钱庄进账）右边小字比最宽的一段「工资 1」差在 2 点以内，系统在空格处把它折成一字一行（实拍），2 点太松，改 0.5；
    /// 同一笔里最宽的一段改成连行尾的「 ·」一起量（折行时「·」留在上一行行尾）。
    static let measuredSlack: CGFloat = -0.5

    /// `bigWidth(size)` = 大数在这个字号上的一行宽；`sideWidth` = 小字最宽那一行的宽（没有小字 = nil）；`available` = 这一行的宽。
    static func mode(bigWidth: (CGFloat) -> CGFloat, sideWidth: CGFloat?, available: CGFloat) -> Mode {
        let eps: CGFloat = 0.01
        let full = bigWidth(fullSize)
        if let sideWidth {
            if full + gap + sideWidth <= available + eps { return .beside }
            if full <= available + eps { return .below }
        } else if full <= available + eps {
            return .beside
        }
        for size in shrunkSizes where bigWidth(size) <= available + eps { return .shrunk(size) }
        return .shrunk(shrunkSizes.last ?? fullSize)
    }
}

/// `.blk .v`：大数（左，基线对齐）+ 右边小字。两种判法都是 `STTodayBigFit` 的三种排法（`ViewThatFits` 按同一顺序挑）：`fitsBig`（今天块）= 大数 + 12 + 小字一整行放得下才并排；
/// 别的黑块 = 大数 + 12 + 小字里最宽的一小段放得下就并排（小字照旧在右边折行），放不下才挪下去 / 缩（宽一）。
struct STBlackBlockValueRow: View {
    var big: String
    var placeholder: Bool
    var side: String?
    var capColor: Color
    var fitsBig: Bool

    @Environment(\.colorScheme) private var scheme
    @Environment(\.stNarrow) private var narrow

    private func bigText(_ size: CGFloat) -> some View {
        let light = scheme == .light
        let color: Color = placeholder ? (light ? ST.Color.hex(0xB9B6AD) : ST.Color.hex(0x555555)) : (light ? ST.Color.black : ST.Color.white)
        return Text(verbatim: big)
            .stType(.display(size, lh: 1, em: 0.01))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }

    private var beside: some View {
        HStack(alignment: .firstTextBaseline, spacing: STTodayBigFit.gap) {
            bigText(STTodayBigFit.fullSize)
            if let side {
                STBlackBlockSide(side: side, color: capColor)
            }
        }
    }

    private func below(_ size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: STTodayBigFit.stackGap) {
            bigText(size)
            if let side {
                belowSide(side)
            }
        }
    }

    /// 挪到大数下面的小字。窄屏上「\n」隔开的几行：一行一行各自折（`STBlackBlockSideRow`），各拿整块的宽。
    /// （宽二：原来走 `STBlackBlockSideRows` 里那一支 `STLineStackLayout`，套在这两层 `ViewThatFits` 里时第一行被截成「31…」、第二行没了：11 英文 SE 越南盾。）
    @ViewBuilder private func belowSide(_ side: String) -> some View {
        let rows = side.components(separatedBy: "\n")
        if narrow, rows.count > 1 {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    STBlackBlockSideRow(text: row)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(capColor)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: side))
        } else {
            STBlackBlockSide(side: side, color: capColor)
        }
    }

    /// 别的黑块：并排那一档（原来的 `HStack`）。大数 + 12 + 「最宽的一小段」放不下就不选它（`ViewThatFits` 量的理想宽 = 这个和）；选中以后小字照旧拿剩下的宽折行。
    private var besideWrapping: some View {
        let minSide: CGFloat? = STTodayBigFit.minSegmentWidth(side: side, style: STBlackBlockSide.style)
        return HStack(alignment: .firstTextBaseline, spacing: STTodayBigFit.gap) {
            bigText(STTodayBigFit.fullSize)
            if let side {
                STBlackBlockSide(side: side, color: capColor)
                    .frame(minWidth: minSide, idealWidth: minSide, alignment: .leading)
            }
        }
    }

    var body: some View {
        if fitsBig {
            ViewThatFits(in: .horizontal) {
                beside.fixedSize(horizontal: true, vertical: false)
                if side != nil { below(STTodayBigFit.fullSize) }
                ForEach(STTodayBigFit.shrunkSizes, id: \.self) { (size: CGFloat) in
                    below(size)
                }
            }
        } else {
            ViewThatFits(in: .horizontal) {
                besideWrapping
                if side != nil { below(STTodayBigFit.fullSize) }
                ForEach(STTodayBigFit.shrunkSizes, id: \.self) { (size: CGFloat) in
                    below(size)
                }
            }
        }
    }
}

// MARK: - 下一版 · 小屏

/// 黑块 / 电力条底下那一行（`.cap`：左右两段，`.cap b` 提亮的几段 = `STStripPart.bold`）。
/// 402 及更宽：原来的 `STFlexRow(gap: flexGap)`，一个像素不变。
/// 窄屏（`\.stNarrow`）：R2 两段之间至少 12，放不下上下叠成两行、都靠左；叠开后某一段自己还比一行长，只在「 · 」后折（W1）。
struct STCapRow: View {
    var capL: STStripPart
    var capR: STStripPart
    var color: Color
    var bold: Color
    /// 放得下时 `STFlexRow` 的 gap（黑块 10、电力条 0）。
    var flexGap: CGFloat

    @Environment(\.stNarrow) private var narrow

    /// `.cap`：mono 10 / 行高 1.5 / 字距 .04em。
    static let style = STType.mono(10, lh: 1.5, em: 0.04)

    var body: some View {
        if narrow {
            STMetaRow(gap: STMetaRow.minGap, flexGap: flexGap) {
                segment(capL)
                segment(capR)
            }
        } else {
            STWideCapRow(row: self)
        }
    }

    private func original(_ p: STStripPart) -> some View {
        STRich.text(STRich.runs(p.text, bold: p.bold), boldColor: bold).stType(Self.style)
    }

    func plainSegment(_ p: STStripPart) -> some View {
        original(p)
            .foregroundStyle(color)
            .stMinContentWidth(STMeasure.minContent(p.text, Self.style))
    }

    /// 窄屏上的一段：一行放得下 = 原来那个 `Text`；放不下只在「 · 」后折（读屏标签 = 原句）。空段（只有一边有字）不折。
    @ViewBuilder func segment(_ p: STStripPart) -> some View {
        if p.text.isEmpty {
            plainSegment(p)
        } else {
            STFoldText(p.text, style: Self.style, rich: p.bold.isEmpty ? nil : STFoldRich(p.text, bold: p.bold, color: bold), original: original(p))
                .foregroundStyle(color)
                .stMinContentWidth(STMeasure.minContent(p.text, Self.style))
        }
    }
}

/// 402 及更宽的屏上的底行（辰补，所有者点过头的「402 也照同一套规矩排，只动真坏了的地方」；505 只接了 `STFoldText` 的折行点，这里走的是另一条路，漏了）：
/// ① 一行放得下 = 原来的 `STFlexRow(gap: flexGap)`，一个像素不动；② 放不下但两段各自折得合规矩（`STFold.keepsNaturalWrap`，判不准算合规）= 原样；
/// ③ 折坏了（在「 · 」以外断段、拆了数字和单位、末行孤字），而且窄屏那一份（上下叠、都靠左，叠开后某一段自己还超一行只在「 · 」后折）不比现在多占行 = 换成窄屏那一份；
/// ④ 折坏了、但换了要多占一行 = 原样。判据在 `STFold.wideChoice`，这里只是把两支和探针交给 `STWideFoldChoiceLayout`。
struct STWideCapRow: View {
    var row: STCapRow

    var body: some View {
        STWideFoldChoiceLayout(arrangement: .flex(gap: row.flexGap), atoms: [STFold.atoms(row.capL.text), STFold.atoms(row.capR.text)],
                               style: STCapRow.style) {
            STFlexRow(gap: row.flexGap) {
                row.plainSegment(row.capL)
                row.plainSegment(row.capR)
            }
            STMetaRow(gap: STMetaRow.minGap, flexGap: row.flexGap) {
                row.segment(row.capL)
                row.segment(row.capR)
            }
            row.plainSegment(row.capL)
            row.plainSegment(row.capR)
        }
        .stSegmentedReadout {
            if !row.capL.text.isEmpty { Text(verbatim: row.capL.text) }
            if !row.capR.text.isEmpty { Text(verbatim: row.capR.text) }
        }
    }
}

/// `side` 小字（大数右边，mono 11 / 行高 1.55；「\n」隔开几行）。402 及更宽：原来那一个 `Text`。
/// 窄屏：每一行（一行放得下 = 原来那个 `Text`）放不下只在「 · 」后折（W1），「·」留在上一行行尾；几行时外面合成一个读屏元素，标签 = 原串。
struct STBlackBlockSide: View {
    var side: String
    var color: Color

    @Environment(\.stNarrow) private var narrow

    static let style = STType.mono(11, lh: 1.55)

    var body: some View {
        if narrow {
            lines
        } else {
            STWideBlackBlockSide(side: side).foregroundStyle(color)
        }
    }

    @ViewBuilder private var lines: some View {
        let rows = side.components(separatedBy: "\n")
        if rows.count == 1 {
            STBlackBlockSideRow(text: side).foregroundStyle(color)
        } else {
            STBlackBlockSideRows(side: side, rows: rows).foregroundStyle(color)
        }
    }
}

/// 402 及更宽的屏上的大数右边小字（辰补）：原来是一个裸 `Text`。每一行（「\n」隔开的）各自按 `STFold.wideChoice` 判：一行放得下 / 现在折得合规矩 / 折坏了但换了要多占行
/// = 还是原来那一个 `Text`（整段高一个像素不差）；折坏了（11 英「Income £3,204 · to vault / £300」在「 · 」以外断了）而且换了不多占行 = 窄屏那一份（每一行只在「 · 」后折，「·」留在行尾）。
/// 末行孤字也算折坏（换的那一份也守 W2，窄屏那一支不传、一个字不动）。读屏标签 = 原串；基线跟着选中的那一支（它挂在大数旁边的 `HStack(.firstTextBaseline)` 里）。
struct STWideBlackBlockSide: View {
    var side: String

    var body: some View {
        let rows = side.components(separatedBy: "\n")
        STWideFoldChoiceLayout(arrangement: .rows, atoms: rows.map { STFold.atoms($0) }, style: STBlackBlockSide.style, forwardsBaseline: true) {
            STRich.plain(side).stType(STBlackBlockSide.style)
            if rows.count == 1 {
                STBlackBlockSideRow(text: side, avoidOrphan: true)
            } else {
                STBlackBlockSideRows(side: side, rows: rows, avoidOrphan: true)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                STRich.plain(row).stType(STBlackBlockSide.style)
            }
        }
        .stOneReadout(side)
    }
}

/// `side` 里的一行（一行放得下 = 原来那个 `Text`，放不下只在「 · 」后折）。`avoidOrphan`：末行不许只剩一个孤字（402 及更宽那一份传 true；窄屏默认 false，一个字不动）。
struct STBlackBlockSideRow: View {
    var text: String
    var avoidOrphan = false

    var body: some View {
        if text.isEmpty {
            STRich.plain(text).stType(STBlackBlockSide.style)
        } else {
            STFoldText(text, style: STBlackBlockSide.style, avoidOrphan: avoidOrphan, original: STRich.plain(text).stType(STBlackBlockSide.style))
        }
    }
}

/// `side` 有「\n」隔开的几行（窄屏）：每一行都放得下 = 原来那一个 `Text`（整段按系统排的高：mono 11 / 1.55 两行 34.5）。
/// 一行一行各摆各的会让每行的高先取整到像素（17.05 → 17.5），两行比原来高 0.5 点、黑块底下的整屏往下低 1 像素（小屏第二轮收口 W9）。
/// 判据只看「最宽那一行放不放得下一行」（`ViewThatFits` 量原来那个 `Text` 的理想宽）；有一行放不下：一行一行各自折，叠起来的高按总行数算、取整一次
/// （`STLineStackLayout`；各行各自取整再相加会比原来的一个 `Text` 高 0.5 点）。读屏标签 = 原串。
struct STBlackBlockSideRows: View {
    var side: String
    var rows: [String]
    var avoidOrphan = false

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ViewThatFits(in: .horizontal) {
            STRich.plain(side).stType(STBlackBlockSide.style).fixedSize(horizontal: true, vertical: false)
            stacked
        }
    }

    private var stacked: some View {
        STLineStackLayout(lineBox: STBlackBlockSide.style.lineBox, scale: displayScale) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in STBlackBlockSideRow(text: row, avoidOrphan: avoidOrphan) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: side))
    }
}

/// `.blk .k` 那一行：小标（左，不折）+ 右上角标（右）。
/// 放得下：原来的 `HStack(alignment: .center, spacing: 0) { 小标; Spacer(minLength: 8); 右 }`，一个像素不变。
/// （K1，设计 DA §3 第三类；宽一起 402 及更宽也一样）小标 + 8 + 角标比这一行宽 ⇒ 角标掉到小标下面一行、靠左，隔 6；角标的右缘不出块的内边距；叠开后角标还比一行宽就缩角标的字。
struct STBlackBlockKRow<Right: View>: View {
    var k: String
    var color: Color
    var english: Bool
    var right: Right

    @Environment(\.stNarrow) private var narrow

    init(k: String, color: Color, english: Bool, @ViewBuilder right: () -> Right) {
        self.k = k; self.color = color; self.english = english; self.right = right()
    }

    private var kText: some View {
        Text(verbatim: k)
            .stType(.mono(11, lh: 1, em: english ? 0.14 : 0.24))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }

    private func line(forceStack: Bool, tagScale: CGFloat) -> some View {
        STBlackBlockKLayout(forceStack: forceStack) {
            kText
            HStack(spacing: 0) { right }
        }
        .environment(\.stTagScale, tagScale)
    }

    /// 宽一：所有宽都走 `STBlackBlockKLayout`（402 上角标放不下也不再冲出右边）。一档一档试：一行放得下（= 原来的 `HStack`，一个像素不变）→ 角标掉到小标下面一行（K1 原来的叠法）→
    /// 叠开之后角标自己还比这一行宽，角标里的字（`STTag`）一档一档缩（0.85 / 0.7 / 0.55），都不够就用最小一档。
    /// 402 及更宽放得下的那一档：原来的 `HStack`（右边有弹性的（11 屏两颗标签 space-between）照旧吃满剩下的宽，一个像素不变）。
    private var originalLine: some View {
        HStack(alignment: .center, spacing: 0) {
            kText
            Spacer(minLength: 8)
            right
        }
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if narrow {
                line(forceStack: false, tagScale: 1)
            } else {
                // 理想宽少报 8：402 上原来从不叠，42 英「INCOME · THIS MONTH」+「NOT SPENDING · NOT POWER」两段加起来比块里的内容宽还多出约 6 点、徽章右缘伸进右内边距（17）里，
                // 离块边框还有 10 点，今天就是这个样子（英镑一个像素不许变）；多出 8 点以内都还是这一档，再多才叠下去
                STIdealWidthShell(extra: -8) { originalLine }
            }
            ForEach(STBlackBlockKLayout.tagScales, id: \.self) { (scale: CGFloat) in
                line(forceStack: true, tagScale: scale)
            }
        }
    }
}

/// 两个子视图：小标、角标。放得下 = 一行（小标靠左、角标靠右，竖直居中；同 `HStack(.center)` + `Spacer(minLength: 8)`），放不下 = 两行（都靠左，隔 6）。
struct STBlackBlockKLayout: Layout {
    /// true = 不看一行放不放得下，直接叠（`STBlackBlockKRow` 的 `ViewThatFits` 靠它量「叠开之后角标放不放得下」：理想宽 = 两者较宽的那个）。
    var forceStack = false
    /// 角标字缩的各档（叠开之后角标自己比这一行宽才用）。
    static let tagScales: [CGFloat] = [1, 0.85, 0.7, 0.55]

    /// 小标和角标之间至少留的空（`Spacer(minLength: 8)`）。
    static let minGap: CGFloat = 8
    /// 叠开后两行之间的空（设计：隔 6）。
    static let stackGap: CGFloat = 6
    /// 理想宽不超过它的角标当作没有（空视图）。
    static let emptyWidth: CGFloat = 0.5

    /// 叠不叠：有角标，且 小标 + 8 + 角标 > 这一行的宽。
    static func stacks(k: CGFloat, right: CGFloat, width: CGFloat) -> Bool {
        guard right > emptyWidth else { return false }
        let need: CGFloat = k + minGap + right
        return need > width
    }

    private func stacked(_ width: CGFloat?, _ subviews: Subviews) -> Bool {
        if forceStack, subviews.count == 2, subviews[1].sizeThatFits(.unspecified).width > Self.emptyWidth { return true }
        guard let width, subviews.count == 2 else { return false }
        return Self.stacks(k: subviews[0].sizeThatFits(.unspecified).width, right: subviews[1].sizeThatFits(.unspecified).width, width: width)
    }

    /// 放得下那一行的排法：同 `HStack(alignment: .center)`（小标和角标按各自的「中线」对齐：角标可以给自己定一条中线，例：订阅页的角标垫了 14、中线落在标的中线上），
    /// 整行高 = 两边「中线以上」的较大者 + 「中线以下」的较大者；小标、角标各自离行顶的距离 = 行的「中线以上」 − 自己的中线。
    /// 按各自的高对半放会把小标放到角标整个框的中央，比原来高 7 点（小屏第二轮收口 W9：99 / 102 / 111 / 146 一族）。纯函数，单测钉。
    static func oneLine(kHeight: CGFloat, kCenter: CGFloat, rHeight: CGFloat, rCenter: CGFloat) -> (height: CGFloat, kY: CGFloat, rY: CGFloat) {
        let above = max(kCenter, rCenter), below = max(kHeight - kCenter, rHeight - rCenter)
        return (above + below, above - kCenter, above - rCenter)
    }

    private func oneLine(_ subviews: Subviews) -> (height: CGFloat, kY: CGFloat, rY: CGFloat) {
        let kd = subviews[0].dimensions(in: .unspecified), rd = subviews[1].dimensions(in: .unspecified)
        return Self.oneLine(kHeight: kd.height, kCenter: kd[VerticalAlignment.center], rHeight: rd.height, rCenter: rd[VerticalAlignment.center])
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return subviews.first?.sizeThatFits(proposal) ?? .zero }
        let k = subviews[0].sizeThatFits(.unspecified), r = subviews[1].sizeThatFits(.unspecified)
        guard let w = proposal.width else {
            if stacked(nil, subviews) { return CGSize(width: max(k.width, r.width), height: k.height + Self.stackGap + r.height) }
            return CGSize(width: k.width + Self.minGap + r.width, height: oneLine(subviews).height)
        }
        if stacked(w, subviews) { return CGSize(width: w, height: k.height + Self.stackGap + r.height) }
        return CGSize(width: w, height: oneLine(subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else {
            subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: .unspecified)
            return
        }
        let k = subviews[0].sizeThatFits(.unspecified), r = subviews[1].sizeThatFits(.unspecified)
        if stacked(bounds.width, subviews) {
            subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: .unspecified)
            subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + k.height + Self.stackGap), anchor: .topLeading, proposal: .unspecified)
        } else {
            let line = oneLine(subviews)
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY + line.kY), anchor: .topLeading, proposal: .unspecified)
            subviews[1].place(at: CGPoint(x: bounds.maxX - r.width, y: bounds.minY + line.rY), anchor: .topLeading, proposal: .unspecified)
        }
    }
}

extension STBlackBlock where Body == EmptyView {
    init(k: String, big: String, bigPlaceholder: Bool = false, side: String? = nil,
         capL: STStripPart? = nil, capR: STStripPart? = nil, @ViewBuilder right: () -> Right) {
        self.init(k: k, big: big, bigPlaceholder: bigPlaceholder, side: side, capL: capL, capR: capR, right: right, body: { EmptyView() })
    }
}

extension STBlackBlock where Right == EmptyView, Body == EmptyView {
    init(k: String, big: String, bigPlaceholder: Bool = false, side: String? = nil,
         capL: STStripPart? = nil, capR: STStripPart? = nil) {
        self.init(k: k, big: big, bigPlaceholder: bigPlaceholder, side: side, capL: capL, capR: capR, right: { EmptyView() }, body: { EmptyView() })
    }
}
