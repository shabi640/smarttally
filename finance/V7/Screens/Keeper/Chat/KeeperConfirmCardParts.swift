//
//  KeeperConfirmCardParts.swift
//  finance · v7 AI 接口批 · 纸的三张卡共用的小件（单元 A1；契约 docs/v7/ai/AI-CONTRACTS.md §2.5、§3）
//
//  草稿卡和确认小票都是「纸」（UI-SPEC §3.18：两种主题都是纸白），共用下面几样，照 kit.css 逐条抄：
//  · 页眉 `.rc .h`：mono 11 / 1.6 粗、字距 .12em（英文 .06em）、大写；确认小票下面 2px 黑虚线 + 6 / 6；草稿卡 `.rc.draft .h` 没有虚线、两边都是 #666。
//    确认小票右边那格 `.rc.confirm .h span:last-child { color: #666 }`，删除类 / 撤销不了 `.danger` 换橙色。
//  · 一行 `.rc .kv`：左 sans 700 12 / 1.6、右 mono 11 / 1.6，padding 4 0，下 1px #999 点线（卡里 kv 后面总跟着钮那一排 div，
//    `:last-of-type` 从不落在 kv 上 ⇒ 每一行都有点线）。`.rc .kv span { text-align: right }`。
//    `.rc .kv { gap: 12px }`（kit.css 末尾补的那条；`STReceiptKV` 没有它 —— 英文 75「Coffee this month」值折行就靠这 12）。
//    确认小票里值的加粗段 `.rc.confirm .kv span b { 900 12px/1.6; background: --lime; padding: 0 4px }`；
//    草稿卡占位 `.rc.draft .kv .ph { color: #999 }`；开关 `.rc.draft .kv .sw`（缩到 .8、关 #D6D4CC、开荧光黄 + 黑块）。
//  · 一排钮 `.cbtns`：grid，gap 8，margin-top 10；三颗 1.7fr 1fr .8fr、两颗 1fr 1.5fr。`.cbtns .bt`：高 42、左右 8、字 sans 900 13
//    （英文 12、字距 .02em）、图标 15、间距 6；`.paper` 一律 #FFFFFF；`.ghost` 透明底 #666 字 #B9B6AD 边、不切角；`.dim` #D6D4CC / #8B8A85。
//  · 收起的动效（UI-SPEC §3.18「动效」）：办完 200ms 收成一行；减弱动态时直接换。
//

import SwiftUI

// MARK: - 页眉

/// 纸上的页眉一行（`.rc .h`）。`draft` = 草稿卡那种（没有虚线、两边 #666）。
struct KeeperPaperHead: View {
    var left: String
    var right: String
    /// 右边那格用橙色（删除类 / 撤销不了）。
    var rightWarning: Bool = false
    var draft: Bool = false
    /// 402 及更宽的手机上右段放不下也折到下一行（只有同意卡传 true，题 543 A；别的卡的页眉照旧只在窄屏折）。
    var splitsAtAnyWidth: Bool = false

    @Environment(\.stEnglish) private var en
    /// 放大显示的 320（题 619 A · 第 17 处 · 238）。
    @Environment(\.stTight) private var tight

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            heads
                .stType(headType)
            if !draft {
                STDashLine(color: ST.Color.hex(0x000000), width: 2)
                    .padding(.top, 6)
                    .padding(.bottom, 6)
            }
        }
    }

    private var headType: STType { .mono(11, bold: true, lh: 1.6, em: en ? 0.06 : 0.12, upper: true) }

    /// 320 上右段一整行都放不下时在「 · 」后折两行；别的一律原来那个 `STHeadSplit`。
    @ViewBuilder private var heads: some View {
        if tight, let lines = STButtonWrap.splitAtMarks(right, width: { STMeasure.width($0, headType) }) {
            ViewThatFits(in: .horizontal) {
                STIdealWidthShell(fixed: STMeasure.width(right, headType)) { split }
                VStack(alignment: .leading, spacing: 0) {
                    leftText
                    Text(verbatim: lines.joined(separator: "\n"))
                        .multilineTextAlignment(.trailing)
                        .lineLimit(2)
                        .fixedSize()
                        .foregroundStyle(rightColor)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityLabel(Text(verbatim: right))
                }
            }
        } else {
            split
        }
    }

    private var split: some View {
        STHeadSplit(splitsAtAnyWidth: splitsAtAnyWidth) {
            leftText
        } right: {
            Text(verbatim: right).lineLimit(1).fixedSize()
                .foregroundStyle(rightColor)
        }
    }

    private var leftText: some View {
        Text(verbatim: left).lineLimit(1)
            .foregroundStyle(draft ? ST.Color.hex(0x666666) : ST.Color.black)
    }

    private var rightColor: Color { rightWarning ? ST.Color.orange : ST.Color.hex(0x666666) }
}

// MARK: - 确认小票那张纸

/// `.rc.confirm` 的纸：padding 10 14 16；夜街 --white、白天 #FFFFFF + 2px 黑内框（`[data-theme="light"] .rc`）；底下锯齿。
/// 确认小票（`KeeperConfirmCardPaper`）和联网同意卡（88，`KeeperConsentCardView`）共用。
/// 卡底留白默认 16；同意卡传 12（2026-11-18 第八轮，设计 UI-SPEC §3.29 第 8 件，总控准：`.rc.confirm.consent { padding-bottom: 12px }`）。
/// 别的确认小票不传 ⇒ 仍是 16。
struct KeeperConfirmPaperStyle: ViewModifier {
    /// 卡底留白的默认值（`.rc.confirm` 的 padding-bottom）。
    static let defaultBottom: CGFloat = 16

    var bottom: CGFloat = KeeperConfirmPaperStyle.defaultBottom
    /// 纸上沿的内边距（默认 10；钉着的两颗钮那一条是 8，`KeeperConsentDockView`）。
    var top: CGFloat = 10
    /// 浅色的 2pt 黑边画不画上边（钉着的那一条没有上边：上沿是渐隐，不是纸边）。
    var drawsTopBorder: Bool = true

    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let light = scheme == .light
        content
            .padding(EdgeInsets(top: top, leading: 14, bottom: bottom, trailing: 14))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(light ? ST.Color.pureWhite : ST.Color.white)
            .overlay { if light { KeeperPaperBorder(drawsTop: drawsTopBorder) } }
            .compositingGroup()
            .clipShape(STZigzagBottom())
    }
}

/// 浅色纸的 2pt 黑内框（`strokeBorder` 的画法）；`drawsTop == false` 只画左、右、下三条（钉着的那一条）。
struct KeeperPaperBorder: View {
    var drawsTop: Bool

    var body: some View {
        if drawsTop {
            Rectangle().strokeBorder(ST.Color.black, lineWidth: 2)
        } else {
            KeeperOpenTopBorder().stroke(ST.Color.black, lineWidth: 2)
        }
    }
}

/// 左、右、下三条边（线宽 2 画在框里面，同 `strokeBorder`：线心离边 1）。
struct KeeperOpenTopBorder: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + 1, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + 1, y: r.maxY - 1))
        p.addLine(to: CGPoint(x: r.maxX - 1, y: r.maxY - 1))
        p.addLine(to: CGPoint(x: r.maxX - 1, y: r.minY))
        return p
    }
}

// MARK: - 一行（标签 | 值）

/// 卡上的一行。值里可以有一段荧光黄底的加粗（`emphasis`）、可以是灰字占位（`placeholder`）、后面可以跟一个开关（`switchOn`）。
struct KeeperCardKV: View {
    var label: String
    var value: String
    var emphasis: String? = nil
    var placeholder: Bool = false
    /// nil = 没有开关。
    var switchOn: Bool? = nil
    var onToggle: (() -> Void)? = nil
    /// 值那格的字。默认 = 原来的等宽 11 / 1.6；联网同意卡（88，R7A）各行的值是话不是数，传正文字（UI-SPEC §3.27）。
    var valueType: STType = .mono(11, lh: 1.6)
    /// 一行上下各留多少。默认 4（`.rc .kv { padding: 4px 0 }`）；同意卡是 3（`.rc.confirm.consent .kv`）。
    var rowPadding: CGFloat = 4
    /// 值那格往下多撑多少。默认 `valueDrop`（1，对着等宽字量的）；同意卡的值是正文字，实拍对稿图量过：两行的值多撑 1 就比稿图高 1，传 0。
    var bottomDrop: CGFloat = KeeperCardKV.valueDrop

    /// 值那格比字多往下撑 1pt（同 `STReceiptKV.pngValueDrop`：稿图 kv 行 29.5）。
    static let valueDrop: CGFloat = STReceiptKV.pngValueDrop

    /// 放大显示的 320（题 619 A · 第 13 处）。
    @Environment(\.stTight) private var tight

    var body: some View {
        rows
            .padding(.vertical, rowPadding)
            .padding(.bottom, 1)
            .overlay(alignment: .bottom) {
                STDashLine(color: ST.Color.hex(0x999999), width: 1, dotted: true)
            }
            .frame(maxWidth: .infinity)
    }

    /// 有黄底段的行在 320 上可能要键、值上下排；别的一律原来那一行。
    @ViewBuilder private var rows: some View {
        if tight, let emphasis, switchOn == nil, value.contains(emphasis) {
            KeeperCardKVTight(label: label, value: value, emphasis: emphasis, bottomDrop: bottomDrop) { flexRow }
        } else {
            flexRow
        }
    }

    private var flexRow: some View {
        let kt = STType.sans(.bold, 12, lh: 1.6)
        let vt = valueType
        return STFlexRow(gap: 12, baseline: true) {
            // `.rc .kv b { flex: none; white-space: nowrap }`：标签不收窄、不折行（英文 92「Close up」原来被折成两行）
            Text(verbatim: label)
                .stType(kt)
                .foregroundStyle(ST.Color.black)
                .lineLimit(1)
                .fixedSize()
                .stMinContentWidth(STMeasure.width(label, kt))
            // 值那格占满 flex 给它的宽、字靠右（CSS 的 span 是 flex 项，宽 = 剩下的全部，`text-align: right` 让每行贴右边）。
            // `STFlexRow` 把子视图按左上角放进 flex 宽里，SwiftUI 的多行 Text 只报最长那行的宽 ⇒ 不撑满的话折了行的值整块贴在键后面、
            // 右边空一截（V1 实拍：英文 92「Close up」、77「Matches」「Rule」、88 同意卡三行）；单行的值本来就在最右，不受影响。
            KeeperCardKVValue(value: value, emphasis: emphasis, placeholder: placeholder, switchOn: switchOn, onToggle: onToggle,
                              valueType: vt)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.bottom, bottomDrop)
                .stMinContentWidth(STMeasure.minContent(value, vt))
        }
    }
}

/// 放大显示的 320（题 619 A · T5）：键旁边那一格放得下最宽的那一截 = 原来那一行（值在格里折，`KeeperCardEmphasisValue`）；
/// 放不下（黄底段整块不拆、自己就比那一格宽）⇒ 键占一行，值在下一行整宽靠右。
struct KeeperCardKVTight<Row: View>: View {
    var label: String
    var value: String
    var emphasis: String
    var bottomDrop: CGFloat
    @ViewBuilder var row: Row

    var body: some View {
        let kt = STType.sans(.bold, 12, lh: 1.6)
        let widest = KeeperCardEmphasisFold.atoms(value: value, emphasis: emphasis).map(KeeperCardEmphasisFold.width).max() ?? 0
        ViewThatFits(in: .horizontal) {
            STIdealWidthShell(fixed: STMeasure.width(label, kt) + 12 + widest + STFlexRow.minSlack) { row }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: label)
                    .stType(kt)
                    .foregroundStyle(ST.Color.black)
                    .lineLimit(1)
                KeeperCardKVValue(value: value, emphasis: emphasis, placeholder: false, switchOn: nil, onToggle: nil)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.bottom, bottomDrop)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// 黄底值在 320 上折在哪（题 619 A · T5，纯函数，单测钉）：「 → 」前面（箭头跟着黄块走）、「 · 」后面（「·」留在上一行）；黄底段整块不拆。
enum KeeperCardEmphasisFold {
    struct Piece: Equatable {
        var text: String
        var bold: Bool = false
    }

    /// 整句 → 不能再拆开的几截（每一截是一串字，其中黄底段是 `bold`）。
    static func atoms(value: String, emphasis: String) -> [[Piece]] {
        guard let range = value.range(of: emphasis) else { return [[Piece(text: value)]] }
        return atoms(prefix: String(value[..<range.lowerBound]), emphasis: emphasis, suffix: String(value[range.upperBound...]))
    }

    static func atoms(prefix: String, emphasis: String, suffix: String) -> [[Piece]] {
        var out: [[Piece]] = [[]]
        func add(_ s: String) {
            for (i, part) in parts(s).enumerated() {
                if i > 0 { out.append([]) }
                if !part.isEmpty { out[out.count - 1].append(Piece(text: part)) }
            }
        }
        add(prefix)
        out[out.count - 1].append(Piece(text: emphasis, bold: true))
        add(suffix)
        return out.filter { !$0.isEmpty }
    }

    /// 一段普通字在可以折的地方切开，切口上的那一个空格拿掉。
    static func parts(_ s: String) -> [String] {
        let chars = Array(s)
        var out: [String] = []
        var cur = ""
        for (i, ch) in chars.enumerated() {
            let beforeArrow = ch == " " && i > 0 && i + 1 < chars.count && chars[i + 1] == "→"
            let afterDot = ch == " " && i > 0 && chars[i - 1] == "·"
            if beforeArrow || afterDot {
                out.append(cur)
                cur = ""
            } else {
                cur.append(ch)
            }
        }
        out.append(cur)
        return out
    }

    /// 几截排成几行的各种分法（行少的在前；同样行数里前面的行装得多的在前）。一行那一种不在里面（那是原来的样子）。
    /// ⚠️ n 截有 2^(n−1)−1 种，只给 `enumerateLimit` 截以内用；别处一律走 `candidates`。
    static func groupings(_ count: Int) -> [[[Int]]] {
        guard count > 1 else { return [] }
        var all: [[[Int]]] = []
        func build(_ from: Int, _ acc: [[Int]]) {
            if from == count { all.append(acc); return }
            for end in stride(from: count, to: from, by: -1) { build(end, acc + [Array(from..<end)]) }
        }
        build(0, [])
        return all.filter { $0.count > 1 }.enumerated()
            .sorted { a, b in a.element.count != b.element.count ? a.element.count < b.element.count : a.offset < b.offset }
            .map(\.element)
    }

    /// 这么多截以内把分法全列出来（最多 15 种）；再多就不列了（旧备注是手打的、不限长，「 · 」能有几十个，全列会把界面卡死）。
    static let enumerateLimit = 5
    /// 超过之后拿来试装的行宽，从宽到窄（这一支只在窗口宽 < 360 时走，值那格不会比 320 宽）。候选最多这么多个。
    static let packLimits: [CGFloat] = Array(stride(from: CGFloat(320), through: 60, by: -10))

    /// 拿去逐个试的分法。截数少 = 全部（`groupings`）；截数多 = 每种行数只出一种「从前往后能装就装」的，行少的在前。
    /// `widths` = 每一截排开多宽，`space` = 同一行两截之间的空。
    static func candidates(widths: [CGFloat], space: CGFloat) -> [[[Int]]] {
        guard widths.count > enumerateLimit else { return groupings(widths.count) }
        var byRows: [Int: [[Int]]] = [:]
        for limit in packLimits {
            let rows = pack(widths, space: space, limit: limit)
            // 同样行数里后写的（行宽上限更窄的）盖掉前面的：几行装得更匀，最宽的那一行更窄、更容易放得下
            if rows.count > 1 { byRows[rows.count] = rows }
        }
        return byRows.sorted { $0.key < $1.key }.map(\.value)
    }

    /// 从前往后装，一行装不下 `limit` 就另起一行；单独一截比 `limit` 还宽也占一行。
    static func pack(_ widths: [CGFloat], space: CGFloat, limit: CGFloat) -> [[Int]] {
        var rows: [[Int]] = []
        var used: CGFloat = 0
        for (i, w) in widths.enumerated() {
            if !rows.isEmpty, used + space + w <= limit {
                rows[rows.count - 1].append(i)
                used += space + w
            } else {
                rows.append([i])
                used = w
            }
        }
        return rows
    }

    /// 把末尾的那一个空格摘出来（排的时候另外留一个等宽空格的宽）。
    static func trailingSpace(_ text: String) -> (text: String, hasSpace: Bool) {
        text.hasSuffix(" ") ? (String(text.dropLast()), true) : (text, false)
    }

    /// 一截一行排开多宽。
    static func width(_ atom: [Piece]) -> CGFloat {
        atom.reduce(0) { sum, p in
            sum + (p.bold ? STMeasure.width(p.text, .sans(.black, 12, lh: 1.6)) + 8 : STMeasure.width(p.text, .mono(11, lh: 1.6)))
        }
    }
}

/// 值那格：纯字 / 有加粗段 / 带开关。
struct KeeperCardKVValue: View {
    var value: String
    var emphasis: String?
    var placeholder: Bool
    var switchOn: Bool?
    var onToggle: (() -> Void)?
    /// 值的字（默认等宽 11 / 1.6）。有加粗段的那一支（`KeeperCardEmphasisValue`）自己写死等宽，只有确认小票用，同意卡不走它。
    var valueType: STType = .mono(11, lh: 1.6)

    var body: some View {
        let vt = valueType
        if let switchOn {
            HStack(alignment: .center, spacing: 6) {
                STRich.plain(value).stType(vt).foregroundStyle(ST.Color.black)
                    .multilineTextAlignment(.trailing)
                KeeperDraftCardSwitch(isOn: switchOn, onToggle: onToggle ?? {})
            }
        } else if let emphasis, let range = value.range(of: emphasis) {
            KeeperCardEmphasisValue(prefix: String(value[..<range.lowerBound]), emphasis: emphasis,
                                    suffix: String(value[range.upperBound...]))
        } else {
            KeeperCardKVPlain(value: value, type: vt)
                .foregroundStyle(placeholder ? ST.Color.hex(0x999999) : ST.Color.black)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// 值那格的纯字：原来的 `STRich.plain` + 字样；一行放不下时（所有宽都接，`wideJudged: true`：402 及更宽系统折得合规 / 判不准 / 按规矩排要多占一行就留原视图）（设计 DA §3 W1 / W2 / W3，D1 Q10，所有者已点头）：
/// 有「 · 」的只在「 · 」后折（「·」留在上一行行尾、一段之内不断）；没有「 · 」的「 → 」前断、「→ 名字 / 金额」整块、末行不留孤字（一个汉字 / ≤ 6 个字母的词 / 一个金额）。
/// 系统自己折出来的样子合规就还是原来那个 `Text`（`STFoldText`），违规才一段一段摆；每行靠哪边跟着外面的 `multilineTextAlignment`；读屏标签 = 原句。
struct KeeperCardKVPlain: View {
    let value: String
    let type: STType

    var body: some View {
        if !value.isEmpty {
            STFoldText(value, style: type, blocks: STFieldFold.blocks(value), avoidOrphan: !value.contains(" · "),
                       wideJudged: true, original: STRich.plain(value).stType(type))
        } else {
            STRich.plain(value).stType(type)
        }
    }
}

/// 「£32.00 → **£23.00**」：加粗那段 sans 900 12、荧光黄底、左右 4。
struct KeeperCardEmphasisValue: View {
    var prefix: String
    var emphasis: String
    var suffix: String

    /// 放大显示的 320（题 619 A · 第 13 处）。
    @Environment(\.stTight) private var tight

    var body: some View {
        if tight {
            KeeperCardEmphasisTight(atoms: KeeperCardEmphasisFold.atoms(prefix: prefix, emphasis: emphasis, suffix: suffix)) { oneLine }
        } else {
            oneLine
        }
    }

    private var oneLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            if !prefix.isEmpty {
                Text(verbatim: prefix).stType(.mono(11, lh: 1.6))
            }
            Text(verbatim: emphasis)
                .stType(.sans(.black, 12, lh: 1.6))
                .padding(.horizontal, 4)
                .background(ST.Color.lime)
            if !suffix.isEmpty {
                Text(verbatim: suffix).stType(.mono(11, lh: 1.6))
            }
        }
        .foregroundStyle(ST.Color.black)
        .fixedSize()
    }
}

/// 放大显示的 320（题 619 A · T5）：一行放得下 = 原来那一行；放不下在可以折的地方折、靠右；
/// 连一截一行都放不下时，普通字自己再折（黄底段不拆）。
struct KeeperCardEmphasisTight<Line: View>: View {
    var atoms: [[KeeperCardEmphasisFold.Piece]]
    @ViewBuilder var line: Line

    var body: some View {
        ViewThatFits(in: .horizontal) {
            line
            ForEach(Array(KeeperCardEmphasisFold.candidates(widths: atoms.map(KeeperCardEmphasisFold.width),
                                                            space: STMeasure.width(" ", .mono(11, lh: 1.6))).enumerated()), id: \.offset) { _, rows in
                stack(rows, wraps: false)
            }
            stack(atoms.indices.map { [$0] }, wraps: true)
        }
        .foregroundStyle(ST.Color.black)
        .accessibilityElement(children: .combine)
    }

    private func stack(_ rows: [[Int]], wraps: Bool) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .firstTextBaseline, spacing: STMeasure.width(" ", .mono(11, lh: 1.6))) {
                    ForEach(row, id: \.self) { i in atom(atoms[i], wraps: wraps) }
                }
            }
        }
    }

    private func atom(_ pieces: [KeeperCardEmphasisFold.Piece], wraps: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, p in
                if p.bold {
                    Text(verbatim: p.text)
                        .stType(.sans(.black, 12, lh: 1.6))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 4)
                        .background(ST.Color.lime)
                } else {
                    // 黄底段前面那个空格（「→ 」）改成字外面的空：靠右对齐的 Text 把行尾空格挂到框外，箭头会贴上黄块（补修二）。
                    let tail = KeeperCardEmphasisFold.trailingSpace(p.text)
                    Text(verbatim: tail.text)
                        .stType(.mono(11, lh: 1.6))
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: !wraps, vertical: true)
                        .padding(.trailing, tail.hasSpace ? STMeasure.width(" ", .mono(11, lh: 1.6)) : 0)
                }
            }
        }
    }
}

/// 草稿卡「以后都记到这家店」后面的小开关（`.rc.draft .kv .sw`：46×24 缩到 .8；关 #D6D4CC、开荧光黄 + 黑块；两种主题一样）。
struct KeeperDraftCardSwitch: View {
    var isOn: Bool
    var onToggle: () -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let s: CGFloat = 0.8
        // 关着的小黑块：夜 #888、白天 #8B8A85（`.sw::after` / 白天那条）；开着 --black。
        let knob: Color = isOn ? ST.Color.black : (scheme == .light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x888888))
        Button(action: onToggle) {
            Rectangle()
                .fill(knob)
                .frame(width: 16 * s, height: 16 * s)
                .padding(.leading, (isOn ? 26 : 4) * s)
                .padding(.top, 4 * s)
                .frame(width: 46 * s, height: 24 * s, alignment: .topLeading)
                .background(isOn ? ST.Color.lime : ST.Color.hex(0xD6D4CC))
                .stBorder(2 * s, ST.Color.black)
        }
        .buttonStyle(STPressStyle())
        .stTouchTarget()
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(Text(verbatim: isOn ? "1" : "0"))
    }
}

// MARK: - 一排钮

/// `.cbtns` 里的一颗。
struct KeeperCardButtonSpec {
    enum Style: Equatable { case lime, paper, ghost, orange, dim }
    var title: String
    var icon: String?
    var style: Style
    var action: () -> Void

    init(_ title: String, icon: String? = nil, style: Style, action: @escaping () -> Void = {}) {
        self.title = title
        self.icon = icon
        self.style = style
        self.action = action
    }
}

/// 一排钮（`.cbtns.n2` / `.n3`）。上面的空默认 10（`.cbtns { margin-top: 10px }`）；同意卡传 8
/// （2026-11-18 第八轮，设计 UI-SPEC §3.29 第 8 件，总控准：`.rc.confirm.consent .cbtns { margin-top: 8px }`），别的卡不传 ⇒ 仍是 10。
struct KeeperCardButtons: View {
    /// 钮上面的空的默认值。
    static let defaultTop: CGFloat = 10

    var items: [KeeperCardButtonSpec]
    var top: CGFloat = KeeperCardButtons.defaultTop
    /// 两颗钮时，只要有一颗的字在它那一列里一行放不下，就上下叠（后一颗在上）。只有同意卡和钉着的那一条传 true（题 544 A），别的卡不传 ⇒ 照旧。
    var stacksWhenCramped = false

    /// 放大显示的 320（题 619 A · 第 4 处）。
    @Environment(\.stTight) private var tight

    var body: some View {
        KeeperCardButtonGrid(fractions: items.count == 3 ? [1.7, 1, 0.8] : (items.count == 2 ? [1, 1.5] : [1]),
                             stacksWhenCramped: stacksWhenCramped, splitsFirstWhenCramped: tight) {
            ForEach(Array(items.enumerated()), id: \.offset) { (i: Int, item: KeeperCardButtonSpec) in
                KeeperCardButton(item: item, shrinks: items.count == 3 && i == 0)
            }
        }
        .padding(.top, top)
    }
}

/// CSS grid 的 fr 列：(总宽 − 列间距) 按比例分。
struct KeeperCardButtonGrid: Layout {
    var fractions: [CGFloat]
    var gap: CGFloat = 8
    /// 只有两颗钮时才看：任何一颗钮自己的宽（字 + 图标 + 左右内边距）超出它那一列 ⇒ 改成上下叠（`KeeperCardButtonGrid.stacks`）：
    /// 第二颗（「✓ 好，可以」）在上、第一颗（「先不用」）在下，各占满整宽、中间空 `gap`。
    var stacksWhenCramped = false
    /// 只有三颗钮时才看（放大显示的 320 传 true，题 619 A）：内边距、列间距、第一颗的字都收到头还放不下 ⇒
    /// 第一颗（记上 / 付款）独占一行，另两颗在第二行平分。
    var splitsFirstWhenCramped = false

    /// 三颗钮要不要让第一颗独占一行（纯函数，单测钉）：`squeeze` 收到头以后，几颗的最小宽加列间距还是比这一排宽。
    static func splitsFirst(total: CGFloat, mins: [CGFloat], gap: CGFloat = 8) -> Bool {
        guard mins.count == 3 else { return false }
        let sq = squeeze(total: total, mins: mins, gap: gap)
        return squeezedMins(mins, sq).reduce(0, +) + sq.gap * 2 > total + 0.5
    }

    private func isSplit(_ total: CGFloat, _ subviews: Subviews) -> Bool {
        guard splitsFirstWhenCramped, subviews.count == 3 else { return false }
        return Self.splitsFirst(total: total, mins: subviews.map { $0.sizeThatFits(.unspecified).width }, gap: gap)
    }

    /// 拆成两行时的三个提议宽：第一颗整宽，后两颗平分。
    private func splitWidths(_ total: CGFloat) -> [CGFloat] {
        let half = max(0, total - gap) / 2
        return [total, half, half]
    }

    /// 这两颗钮要不要上下叠（纯函数，单测直接测）：`idealWidths` = 每颗钮自己要的宽，`width` = 这一排的宽。
    static func stacks(idealWidths: [CGFloat], fractions: [CGFloat], gap: CGFloat, width: CGFloat) -> Bool {
        guard idealWidths.count == 2, fractions.count >= 2 else { return false }
        let avail = max(0, width - gap)
        let sum = max(fractions[0] + fractions[1], 0.0001)
        let cols = [avail * fractions[0] / sum, avail * fractions[1] / sum]
        return zip(idealWidths, cols).contains { $0 > $1 + 0.5 }
    }

    private func isStacked(_ total: CGFloat, _ subviews: Subviews) -> Bool {
        guard stacksWhenCramped, subviews.count == 2 else { return false }
        let ideal = subviews.map { $0.sizeThatFits(.unspecified).width }
        return Self.stacks(idealWidths: ideal, fractions: fractions, gap: gap, width: total)
    }

    /// 每一列的宽（`grid-template-columns: 1.7fr 1fr .8fr`，CSS 的 `fr` = `minmax(auto, Nfr)`：自己的字比分到的宽，这一列就按自己的宽冻住，
    /// 剩下的几列再按比例分，直到不再变；CSS Grid §12.7.1）。各列都放得下时 = 原来的按比例硬分，一个像素不变。纯函数，单测直接喂数。
    /// `mins` = 每颗钮自己的宽（字 + 图标 + 左右内边距）；总宽连最小宽都放不下时按最小宽摆（和 CSS 一样会冲出去，那是整排太窄、不归这里管）。
    static func columnWidths(total: CGFloat, fractions: [CGFloat], mins: [CGFloat], gap: CGFloat) -> [CGFloat] {
        let n = mins.count
        guard n > 0 else { return [] }
        let fr = Array(fractions.prefix(n)) + Array(repeating: CGFloat(1), count: max(0, n - fractions.count))
        let avail = max(0, total - gap * CGFloat(n - 1))
        var frozen = Array(repeating: false, count: n)
        var unit: CGFloat = 0
        for _ in 0...n {
            let flex = (0..<n).filter { !frozen[$0] }
            guard !flex.isEmpty else { break }
            let left = avail - (0..<n).reduce(CGFloat(0)) { $0 + (frozen[$1] ? mins[$1] : 0) }
            let sum = max(flex.reduce(CGFloat(0)) { $0 + fr[$1] }, 0.0001)
            unit = max(0, left) / sum
            var changed = false
            for i in flex where mins[i] > unit * fr[i] + 0.01 { frozen[i] = true; changed = true }
            if !changed { break }
        }
        return (0..<n).map { frozen[$0] ? mins[$0] : unit * fr[$0] }
    }

    /// 三颗钮连最小宽都放不下时往下收的几步（宽一；先收内边距、再收列间距、最后第一颗的字缩，三颗一起收同样多）。
    struct Squeeze: Equatable {
        /// 每颗钮左右内边距各收多少点（0…`maxInset`；内边距从 11 往下，最多收到 6）。
        var inset: CGFloat = 0
        /// 列间距（8，收到 6）。
        var gap: CGFloat = 8
        /// 第一颗的字再让出多少点（字缩小：最小 0.7 倍，由钮自己的 `minimumScaleFactor` 卡）。
        var textDeficit: CGFloat = 0

        var isNone: Bool { inset == 0 && gap == 8 && textDeficit == 0 }
    }

    static let maxInset: CGFloat = 5
    static let squeezedGap: CGFloat = 6

    /// 第一颗的字最多缩掉的比例（钮里 `minimumScaleFactor(0.7)`）。
    static let maxTextShrink: CGFloat = 0.3
    /// 第一颗钮里字本身大约多宽：自己的最小宽减去图标（15）、图标和字的空（6）、左右内边距（11 × 2）。
    static func approxFirstTextWidth(minWidth: CGFloat) -> CGFloat { max(0, minWidth - 43) }

    /// 三颗钮的最小宽之和 + 列间距比这一排宽多出来多少点，就收多少（纯函数，单测钉）：
    /// ① 每颗左右各收 `inset`（整数点，每多 1 点三颗共省 6）最多 5；② 还不够，列间距 8 → 6（省 4）；③ 还不够，第一颗的字让出剩下的。
    /// 放得下（含刚好）、不是三颗：什么都不收（两颗钮的样子和判法不变）。
    static func squeeze(total: CGFloat, mins: [CGFloat], gap: CGFloat = 8) -> Squeeze {
        let n = mins.count
        guard n == 3 else { return Squeeze(gap: gap) }
        let need = mins.reduce(0, +) + gap * CGFloat(n - 1)
        var deficit = need - total
        guard deficit > 0.01 else { return Squeeze(gap: gap) }
        var out = Squeeze(gap: gap)
        out.inset = min(maxInset, (deficit / CGFloat(2 * n)).rounded(.up))
        deficit -= out.inset * CGFloat(2 * n)
        if deficit > 0.01 {
            out.gap = min(gap, squeezedGap)
            deficit -= (gap - out.gap) * CGFloat(n - 1)
        }
        // 字最多缩 0.3：再多的差不再硬收（整排照样比一排宽一点，和 CSS 的 fr 列一样；也不让第一颗压到第二颗上）
        if deficit > 0.01 { out.textDeficit = min(deficit, maxTextShrink * approxFirstTextWidth(minWidth: mins[0])) }
        return out
    }

    /// 收过之后每颗钮的最小宽（第一颗再让出字的那一截）。
    static func squeezedMins(_ mins: [CGFloat], _ sq: Squeeze) -> [CGFloat] {
        mins.enumerated().map { (i: Int, m: CGFloat) -> CGFloat in max(0, m - 2 * sq.inset - (i == 0 ? sq.textDeficit : 0)) }
    }

    /// 这一排每颗钮的宽 + 列间距（收过的话两样都是收过之后的）。
    private func layout(_ total: CGFloat, _ subviews: Subviews) -> (widths: [CGFloat], gap: CGFloat, squeezed: Bool) {
        let mins = subviews.map { $0.sizeThatFits(.unspecified).width }
        let sq = Self.squeeze(total: total, mins: mins, gap: gap)
        guard !sq.isNone else { return (Self.columnWidths(total: total, fractions: fractions, mins: mins, gap: gap), gap, false) }
        let squeezed = Self.squeezedMins(mins, sq)
        return (Self.columnWidths(total: total, fractions: fractions, mins: squeezed, gap: sq.gap), sq.gap, true)
    }

    private func widths(_ total: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        layout(total, subviews).widths
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 320
        if isStacked(w, subviews) {
            let hs = subviews.map { $0.sizeThatFits(ProposedViewSize(width: w, height: nil)).height }
            return CGSize(width: w, height: hs.reduce(0, +) + gap)
        }
        if isSplit(w, subviews) {
            let hs = zip(subviews, splitWidths(w)).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }
            return CGSize(width: w, height: hs[0] + gap + max(hs[1], hs[2]))
        }
        let ws = widths(w, subviews)
        var h: CGFloat = 0
        for (i, sv) in subviews.enumerated() {
            h = max(h, sv.sizeThatFits(ProposedViewSize(width: ws[i], height: nil)).height)
        }
        return CGSize(width: w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        if isStacked(bounds.width, subviews) {
            var y = bounds.minY
            for sv in subviews.reversed() {
                let h = sv.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
                sv.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: h))
                y += h + gap
            }
            return
        }
        if isSplit(bounds.width, subviews) {
            let ws = splitWidths(bounds.width)
            let hs = zip(subviews, ws).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY), anchor: .topLeading,
                              proposal: ProposedViewSize(width: ws[0], height: hs[0]))
            var x = bounds.minX
            for i in 1...2 {
                subviews[i].place(at: CGPoint(x: x, y: bounds.minY + hs[0] + gap), anchor: .topLeading,
                                  proposal: ProposedViewSize(width: ws[i], height: max(hs[1], hs[2])))
                x += ws[i] + gap
            }
            return
        }
        let l = layout(bounds.width, subviews)
        let ws = l.widths
        var x = bounds.minX
        for (i, sv) in subviews.enumerated() {
            // 收过的那几颗：提议宽多给 0.01，免得浮点误差让钮自己的「放得下」判成放不下
            sv.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                     proposal: ProposedViewSize(width: ws[i] + (l.squeezed ? 0.01 : 0), height: bounds.height))
            x += ws[i] + l.gap
        }
    }
}

/// `.cbtns .bt`。放得下 = 原来那一档（左右内边距 8 + 3 = 11）；排它的格子比它自己要的窄（`KeeperCardButtonGrid.squeeze`）时，
/// 左右内边距一点一点往下收（10 … 6，`ViewThatFits` 取第一档放得下的），再不行 `shrinks` 的那一颗（三颗钮的第一颗，带金额）字缩（最小 0.7 倍）。
struct KeeperCardButton: View {
    var item: KeeperCardButtonSpec
    var shrinks = false

    @Environment(\.stEnglish) private var en

    /// 左右内边距各档（11 是原来的）。
    static let insets: [CGFloat] = [11, 10, 9, 8, 7, 6]

    var body: some View {
        Button(action: item.action) {
            ViewThatFits(in: .horizontal) {
                ForEach(Array(Self.insets.enumerated()), id: \.offset) { (i: Int, inset: CGFloat) in
                    label(inset: inset, scales: i == Self.insets.count - 1 && shrinks)
                }
            }
        }
        .buttonStyle(STPressStyle())
        .disabled(item.style == .dim)
    }

    @ViewBuilder private func labelText(scales: Bool) -> some View {
        if scales {
            Text(verbatim: item.title)
                .stType(.sans(.black, en ? 12 : 13, lh: 1, em: en ? 0.02 : 0.1))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        } else {
            Text(verbatim: item.title)
                .stType(.sans(.black, en ? 12 : 13, lh: 1, em: en ? 0.02 : 0.1))
                .lineLimit(1)
                .fixedSize()
        }
    }

    private func label(inset: CGFloat, scales: Bool) -> some View {
        let colors = KeeperCardButtonColors(item.style)
        return HStack(spacing: 6) {
            if let icon = item.icon { STIcon(icon, size: 15, strokeWidth: 2.4) }
            labelText(scales: scales)
        }
        .foregroundStyle(colors.fg)
        .padding(.horizontal, inset)
        .frame(maxWidth: .infinity)
        .frame(height: 42)
        .background(colors.bg)
        .stBorder(3, colors.border)
        .clipShape(STCutCornerShape(cut: item.style == .ghost ? 0 : 12))
        .contentShape(Rectangle())
    }
}

/// 一颗钮的三种颜色（`.cbtns .bt.*`；纸上的钮两种主题一样）。
struct KeeperCardButtonColors: Equatable {
    var fg: Color
    var bg: Color
    var border: Color

    init(_ style: KeeperCardButtonSpec.Style) {
        switch style {
        case .lime: fg = ST.Color.black; bg = ST.Color.lime; border = ST.Color.black
        case .paper: fg = ST.Color.black; bg = ST.Color.pureWhite; border = ST.Color.black
        case .ghost: fg = ST.Color.hex(0x666666); bg = .clear; border = ST.Color.hex(0xB9B6AD)
        case .orange: fg = ST.Color.hex(0x000000); bg = ST.Color.orange; border = ST.Color.orange
        case .dim: fg = ST.Color.hex(0x8B8A85); bg = ST.Color.hex(0xD6D4CC); border = ST.Color.hex(0xD6D4CC)
        }
    }
}

// MARK: - 收起

/// 卡办完之后收成一行的动效与反馈（UI-SPEC §3.18「动效」）。
enum KeeperCardMotion {
    /// 收起的时长（UI-SPEC §3.18：200ms）。
    static let collapseSeconds: Double = 0.2

    static func collapse(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: collapseSeconds)
    }

    /// 卡 → 一行：卡淡出并往上收，一行从上面落下来。
    static var cardTransition: AnyTransition {
        .asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
    }

    static var stubTransition: AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .move(edge: .top)), removal: .opacity)
    }

    /// 从「摆着」变成「办成」那一下：一下震动（草稿卡付款同进店页付款；1.1 起没有声音了）。
    @MainActor static func feedback(from old: KeeperCardState, to new: KeeperCardState) {
        guard old == .pending, new == .applied else { return }
        Haptics.stamp()
    }
}

/// 卡收起之后那一行：有 `outcome` 用它，没有就按状态现拼一行（防御：预览存储没填 `outcome` 时不出空白）。
struct KeeperCardCollapsed: View {
    let outcome: KeeperStubModel?
    let state: KeeperCardState
    let title: String
    let appliedStamp: String

    var body: some View {
        KeeperStubRow(model: outcome ?? KeeperStubCopy.fallback(state: state, title: title, appliedStamp: appliedStamp,
                                                                lang: AppLanguage.current))
    }
}
