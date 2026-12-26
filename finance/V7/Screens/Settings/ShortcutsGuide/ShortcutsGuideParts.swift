//
//  ShortcutsGuideParts.swift
//  finance · v7 设置 › 快捷指令：引导页用的零件（稿图 206 / 207；kit.css「第八轮（2026-11-18）：快捷指令引导」那一块 `.scguide …`）
//
//  只在这一页用，所以放在这个目录里、不进设计层。每一件都是具名的小 struct（真机的 SwiftUI 类型深度有上限：可选的部分用参数传、
//  不在一个 body 里堆分支；每个 body 至多一处 `if let`）。现成的照旧用现成的：`STButton`（lime · small）、`STTag`、`STNote`、`STStreetSwitcher`。
//    · 步骤卡 `.scstep`：号块 30（紧凑 24）+ 标题（900 15 / 紧凑 13.5）+ 小字；panel 底、3px（紧凑 2px）--line 边；重点卡夜里 lime 边、白天黑边。
//    · 按法 `.scways`：左边 4px --line 竖线，名字 700 13，路径是小字；名字后的小标不转大写、字距 .06em（`.scways b .tg`）。
//    · 接线示意 `.scwire`：--white 底、黑字、2px 黑边，三列 74 / 18 / 1fr；值里加粗的那段 900、荧光黄底、左右各 4。
//    · 打开快捷指令那张卡 `.sclead`、页底带点的小字 `.scnotes`。
//

import SwiftUI

// MARK: - 一摞卡

/// `.scsteps`：几张卡竖着排。普通档 gap 8、离上面 12；紧凑档（`.tight`）gap 5、离上面 10。
struct ShortcutsGuideStepStack<Content: View>: View {
    var tight = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: tight ? 5 : 8) { content }
            .frame(maxWidth: .infinity)
            .stDefaultMargin(top: tight ? 10 : 12)
    }
}

// MARK: - 一张步骤卡

/// 一张带号的步骤卡：号块 + 标题（+ 小标）+ 调用方塞的东西（`extra`：钮、三行按法）+ 接线示意 + 小字 + 橙字警告。
struct ShortcutsGuideStepCard<Extra: View>: View {
    let no: Int
    let step: ShortcutsGuideStep
    var tight = false
    @ViewBuilder var extra: Extra

    @Environment(\.colorScheme) private var scheme

    private var borderWidth: CGFloat { tight ? 2 : 3 }

    /// `.scstep.key`：夜里荧光黄边；白天黑边（`[data-theme="light"] .scguide .scstep.key`）。
    private var borderColor: Color {
        guard step.isKey else { return ST.Color.line }
        return scheme == .dark ? ST.Color.lime : ST.Color.black
    }

    var body: some View {
        HStack(alignment: .top, spacing: tight ? 10 : 12) {
            ShortcutsGuideNumberBlock(no: no, tight: tight)
            ShortcutsGuideStepBody(step: step, tight: tight) { extra }
        }
        .padding(.top, tight ? 6 + 2 : 11 + 3)
        .padding(.bottom, tight ? 7 + 2 : 12 + 3)
        .padding(.horizontal, tight ? 10 + 2 : 12 + 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ST.Color.panel)
        .stBorder(borderWidth, borderColor)
    }
}

/// `.scstep .no`：荧光黄方块、黑边 2、黑色的号（`--font-disp`）。
struct ShortcutsGuideNumberBlock: View {
    let no: Int
    var tight = false

    var body: some View {
        let side: CGFloat = tight ? 24 : 30
        Text(verbatim: String(no))
            .stType(.display(tight ? 15 : 18))
            .foregroundStyle(ST.Color.black)
            .frame(width: side, height: side)
            .background(ST.Color.lime)
            .stBorder(2, ST.Color.black)
    }
}

/// `.scstep .tx`：标题行、extra、接线示意、小字、警告，竖着排。
struct ShortcutsGuideStepBody<Extra: View>: View {
    let step: ShortcutsGuideStep
    var tight = false
    @ViewBuilder var extra: Extra

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ShortcutsGuideStepTitle(title: step.title, tag: step.tag, tagStyle: step.tagStyle, tight: tight)
            extra
            ShortcutsGuideWireDiagram(rows: step.wire)
            ShortcutsGuideHint(text: step.hint, gap: tight ? 1 : 4, blocks: step.hintBlocks)
            ShortcutsGuideHint(text: step.warning, gap: tight ? 1 : 5, warn: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// `.scstep .tx > b`：标题 + 小标，最矮和号块一样高（号块 30 / 紧凑 24），垂直居中。
struct ShortcutsGuideStepTitle: View {
    let title: String
    var tag: String?
    var tagStyle: ShortcutsGuideStep.TagStyle = .ghost
    var tight = false

    var body: some View {
        HStack(spacing: 8) {
            ShortcutsGuideFoldText(text: title, style: .sans(.black, tight ? 13.5 : 15, lh: 1.3))
                .foregroundStyle(ST.Color.ink)
                .fixedSize(horizontal: false, vertical: true)
            ShortcutsGuideTag(text: tag, style: tagStyle)
        }
        .frame(maxWidth: .infinity, minHeight: tight ? 24 : 30, alignment: .leading)
    }
}

/// 标题后面的小标：用现成的 `STTag`（没有小标就什么都不画）。
struct ShortcutsGuideTag: View {
    var text: String?
    var style: ShortcutsGuideStep.TagStyle = .ghost

    var body: some View {
        if let text {
            STTag(text, style: style == .lime ? .lime : .ghost)
        }
    }
}

// MARK: - 小字

/// `.scstep small`：mono 10 / 1.6、字距 .04em、--ink-2（警告是橙色），离上面 `gap`。没有字就什么都不画。
struct ShortcutsGuideHint: View {
    var text: String?
    var gap: CGFloat = 4
    var warn = false
    /// 字里界面上的名字（窄屏折行时一整块不拆）和「›」跟前一块（只给 206 的第 1 步小字和第 2 步三行按法的路径传）。
    var blocks: [String] = []
    var glueArrows = false

    var body: some View {
        if let text {
            ShortcutsGuideFoldText(text: text, style: .mono(10, lh: 1.6, em: 0.04), blocks: blocks, glueArrows: glueArrows)
                .foregroundStyle(warn ? ST.Color.orange : ST.Color.ink2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, gap)
        }
    }
}

/// 步骤里会折行的整句（标题、小字、警告、三行按法的路径、页底带点的小注）。所有宽都走 `STFoldText`（`wideJudged: true`）；照 W2（DA §3，D1 Q10）：
/// 折成几行都行，但最后一行不许只剩一个汉字 / ≤ 6 个字母的英文词（把前面那个词，中文前面两个字，一起带下去）。
/// 一行放得下 = 原来的 Text（`STFoldText` 的第一支）；读屏标签 = 原句，不变。
/// `hyphen`：带连字符的词放不下一行时怎么判（`STFold.Hyphen`）。默认 `.always` = 旧判法（步骤正文那几处传的就是它，一字不动）；
/// `.whenSplit` = 系统没在连字符处断、折得合规就留原视图（页底小注用：207 英第一条「in-person」在 393 上落在行中间，不该被一刀切接管）。
struct ShortcutsGuideFoldText: View {
    let text: String
    let style: STType
    var hyphen: STFold.Hyphen = .always
    /// 界面上的名字（钮名 / 页名，按在句里出现的先后）一整块不拆；`glueArrows`：句里的「›」不出现在行首（设计 D/answers.md 2.5）。默认没有 = 和以前一样。
    var blocks: [String] = []
    var glueArrows = false

    /// 所有宽都接（小屏这一轮，505：`wideJudged: true`，402 及更宽系统折得合规 / 判不准 / 按规矩排要多占一行就留原视图，一行放得下时和原来逐点一样）。
    var body: some View {
        STFoldText(text, style: style, blocks: blocks, avoidOrphan: true, hyphen: hyphen, glueArrows: glueArrows,
                   wideJudged: true, original: STRich.plain(text).stType(style))
    }
}

// MARK: - 206 第 1 步的钮

/// `.scbt`：卡里一颗荧光黄小钮，满宽，带前置 ＋ 图标（16）；离上面 8。
struct ShortcutsGuideAddButton: View {
    let title: String
    var action: () -> Void

    var body: some View {
        STButton(title, icon: "plus", iconSize: 16, style: .lime, small: true, expand: true, action: action)
            .padding(.top, 8)
            .accessibilityIdentifier("sg-scan-add")
    }
}

// MARK: - 206 第 2 步的三行按法

/// `.scways`：三行按法，行距 6、离标题 6。
struct ShortcutsGuideWays: View {
    let ways: [ShortcutsGuideWay]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(ways.enumerated()), id: \.offset) { _, way in
                ShortcutsGuideWayRow(way: way)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 6)
    }
}

/// `.scways > div`：左边 4px --line 竖线、竖线右边 10 的空，名字（+ 小标）一行、路径小字（离名字 1）。
struct ShortcutsGuideWayRow: View {
    let way: ShortcutsGuideWay

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ShortcutsGuideWayHead(name: way.name, badge: way.badge)
            ShortcutsGuideHint(text: way.path, gap: 1, blocks: way.pathBlocks, glueArrows: true)
        }
        .padding(.leading, 4 + 10)
        .padding(.vertical, 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) { Rectangle().fill(ST.Color.line).frame(width: 4) }
    }
}

/// 一行按法的名字 + 后面的小标。402 及更宽 = 原来的 HStack（名字可折、小标贴右，一个像素不变）；
/// 窄屏（DA §5 206）：名字不折；小标放不下就掉到名字下面一行（靠左）。说明（路径）不限行数、不加省略号（`ShortcutsGuideHint` 本来就会折）。
struct ShortcutsGuideWayHead: View {
    let name: String
    var badge: String?

    @Environment(\.stNarrow) private var narrow

    private var nameText: some View {
        STRich.plain(name)
            .stType(.sans(.bold, 13, lh: 1.3))
            .foregroundStyle(ST.Color.ink)
    }

    var body: some View {
        if narrow {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    nameText.fixedSize()
                    ShortcutsGuideBadge(text: badge)
                }
                VStack(alignment: .leading, spacing: 4) {
                    nameText.fixedSize()
                    ShortcutsGuideBadge(text: badge)
                }
            }
        } else {
            HStack(spacing: 8) {
                nameText.fixedSize(horizontal: false, vertical: true)
                ShortcutsGuideBadge(text: badge)
            }
        }
    }
}

/// 名字后面的 ghost 小标，**不转大写、字距 .06em**（`.scways b .tg`）：「iPhone 15 Pro 及以后」不能被改成全大写。
/// 不改 `STTag`（它的 ghost 小标恒转大写）：这里照 `STTag` 的 ghost 画一份，只差这两处。
struct ShortcutsGuideBadge: View {
    var text: String?

    var body: some View {
        if let text {
            Text(verbatim: text)
                .stType(.mono(10, bold: true, lh: 1, em: 0.06))
                .foregroundStyle(ST.Color.ink2)
                .fixedSize()
                .padding(EdgeInsets(top: 4, leading: 7, bottom: 3, trailing: 7))
                .background(ST.Color.panel2)
        }
    }
}

// MARK: - 207 的接线示意

/// `.scwire`：--white 底、黑字、2px 黑边，padding 7 10；两行「参数名 ← 来源 › 值」，行距 4，离标题 6。
struct ShortcutsGuideWireDiagram: View {
    let rows: [ShortcutsGuideWire]

    var body: some View {
        if !rows.isEmpty {
            ShortcutsGuideWireRows(rows: rows)
                .padding(.vertical, 7 + 2)
            .padding(.horizontal, 10 + 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ST.Color.white)
            .stBorder(2, ST.Color.black)
            .padding(.top, 6)
        }
    }
}

/// 接线示意的几行（行距 4）。402 及更宽 = 原来的几行（一行一根线）。
/// 窄屏（DA §5 207）：几行里只要有一行放不下（来源 + 荧光块比第三列宽），**几行一起**改成两层 —— 第一层「参数名 ← 来源 ›」，
/// 第二层荧光块（缩进到箭头那一列），几行长得一样；荧光块里的字不截、不缩（`ShortcutsGuideWireRow(layered:)`）。
struct ShortcutsGuideWireRows: View {
    let rows: [ShortcutsGuideWire]

    @Environment(\.stNarrow) private var narrow

    var body: some View {
        if narrow {
            ViewThatFits(in: .horizontal) {
                column(layered: false)
                column(layered: true)
            }
        } else {
            column(layered: false)
        }
    }

    private func column(layered: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                ShortcutsGuideWireRow(row: row, layered: layered)
            }
        }
    }
}

/// `.scwire > div`：三列 74 / 18 / 1fr，基线对齐。参数名 mono 12 粗；箭头 #666；值 sans 12，加粗那段 900、荧光黄底、左右各 4。
/// `layered`（只在窄屏、一行放不下时）：来源留在第一层，值（荧光块）掉到第二层、缩进 `valueIndent` = 74 + 18 = 92（和第一层里「Shortcut」的 S 左对齐：
/// 稿图 kit.css 1517 的格子 74 / 18 / 1fr，箭头单独占 18 宽的一列，值那一列的字折行，第二行从值那一列的左缘起；小屏第二轮 W8 件 3，设计 D2 第 4 条，原来写的是 74）。
/// 两层之间 0（两个行框紧挨着），两行之间 4（`.scwire { gap: 4px }`，在 `ShortcutsGuideWireRows`）。
struct ShortcutsGuideWireRow: View {
    let row: ShortcutsGuideWire
    var layered = false

    /// 三列格子的前两列：参数名 74、箭头 18（kit.css 1517）。
    static let paramColumn: CGFloat = 74
    static let arrowColumn: CGFloat = 18
    /// 第二层荧光块的缩进 = 参数名列 + 箭头列 = 值那一列的左缘（和「Shortcut」的 S 对齐）。
    static let valueIndent: CGFloat = paramColumn + arrowColumn

    var body: some View {
        if layered {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    paramText
                    arrowText
                    Text(verbatim: row.source)
                        .stType(.sans(.regular, 12, lh: 1.4))
                        .foregroundStyle(ST.Color.black)
                        .fixedSize()
                }
                valueText
                    .fixedSize()
                    .padding(.leading, Self.valueIndent)
            }
        } else {
            oneLine
        }
    }

    private var paramText: some View {
        Text(verbatim: row.param)
            .stType(.mono(12, bold: true, lh: 1.4))
            .foregroundStyle(ST.Color.black)
            .frame(width: Self.paramColumn, alignment: .leading)
    }

    private var arrowText: some View {
        Text(verbatim: "←")
            .stType(.mono(12, lh: 1.4))
            .foregroundStyle(ST.Color.hex(0x666666))
            .frame(width: Self.arrowColumn, alignment: .leading)
    }

    private var valueText: some View {
        Text(verbatim: row.value)
            .stType(.sans(.black, 12, lh: 1.4))
            .foregroundStyle(ST.Color.black)
            .padding(.horizontal, 4)
            .background(ST.Color.lime)
    }

    private var oneLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            paramText
            arrowText
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(verbatim: row.source + " ")
                    .stType(.sans(.regular, 12, lh: 1.4))
                    .foregroundStyle(ST.Color.black)
                valueText
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - 207 打开快捷指令那张卡

/// `.sclead`：panel 底、3px --line 边、padding 4 12 10；里面一颗满宽的荧光黄小钮（图标在字后面，chevR），钮下居中一句小字。离上面 12。
struct ShortcutsGuideLeadCard: View {
    let buttonTitle: String
    let hint: String
    var action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            STButton(buttonTitle, trailingIcon: "chevR", iconSize: 16, style: .lime, small: true, expand: true, action: action)
                .padding(.top, 8)
                .accessibilityIdentifier("sg-wallet-open")
            STRich.plain(hint)
                .stType(.mono(10, lh: 1.6, em: 0.04))
                .foregroundStyle(ST.Color.ink2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 6)
        }
        .padding(.top, 4 + 3)
        .padding(.bottom, 10 + 3)
        .padding(.horizontal, 12 + 3)
        .frame(maxWidth: .infinity)
        .background(ST.Color.panel)
        .stBorder(3, ST.Color.line)
        .stDefaultMargin(top: 12)
    }
}

// MARK: - 页底带点的小字

/// `.note.scnotes`：几句小字，每句前面一个「·」（左边留 12，点在 2 的位置），行距 3，离上面 10。字样同 `STNote`（mono 10 / 1.6、字距 .04em、--ink-3）。
struct ShortcutsGuideDottedNotes: View {
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                ShortcutsGuideDottedLine(text: line)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stMargin(top: 10, bottom: 24)
    }
}

/// 页底小注的一句：窄屏一行放不下时末行不留孤字（W2，compact-switch I A7：207 英第二条「…within a minute: logged」/「once.」⇒「…within a minute:」/「logged once.」；
/// 中文第一条「…用截图记」/「账。」⇒「…用截」/「图记账。」）。`ShortcutsGuideFoldText`（`hyphen: .whenSplit`）：所有宽都接（402 及更宽同理）；
/// 放得下 / 系统折得合规 / 判不准 = 原视图。左边那 12 和圆点那层 overlay 不动。
struct ShortcutsGuideDottedLine: View {
    let text: String

    var body: some View {
        ShortcutsGuideFoldText(text: text, style: .mono(10, lh: 1.6, em: 0.04), hyphen: .whenSplit)
            .foregroundStyle(ST.Color.ink3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 12)
            .overlay(alignment: .topLeading) {
                Text(verbatim: "·")
                    .stType(.mono(10, lh: 1.6, em: 0.04))
                    .foregroundStyle(ST.Color.ink3)
                    .padding(.leading, 2)
            }
    }
}

// MARK: - 没有额外内容的步骤卡

extension ShortcutsGuideStepCard where Extra == EmptyView {
    init(no: Int, step: ShortcutsGuideStep, tight: Bool = false) {
        self.init(no: no, step: step, tight: tight) { EmptyView() }
    }
}
