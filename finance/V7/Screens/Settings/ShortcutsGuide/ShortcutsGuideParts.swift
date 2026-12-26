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
            ShortcutsGuideHint(text: step.hint, gap: tight ? 1 : 4)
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
            STRich.plain(title)
                .stType(.sans(.black, tight ? 13.5 : 15, lh: 1.3))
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

    var body: some View {
        if let text {
            STRich.plain(text)
                .stType(.mono(10, lh: 1.6, em: 0.04))
                .foregroundStyle(warn ? ST.Color.orange : ST.Color.ink2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, gap)
        }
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
            HStack(spacing: 8) {
                STRich.plain(way.name)
                    .stType(.sans(.bold, 13, lh: 1.3))
                    .foregroundStyle(ST.Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                ShortcutsGuideBadge(text: way.badge)
            }
            ShortcutsGuideHint(text: way.path, gap: 1)
        }
        .padding(.leading, 4 + 10)
        .padding(.vertical, 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) { Rectangle().fill(ST.Color.line).frame(width: 4) }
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
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    ShortcutsGuideWireRow(row: row)
                }
            }
            .padding(.vertical, 7 + 2)
            .padding(.horizontal, 10 + 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ST.Color.white)
            .stBorder(2, ST.Color.black)
            .padding(.top, 6)
        }
    }
}

/// `.scwire > div`：三列 74 / 18 / 1fr，基线对齐。参数名 mono 12 粗；箭头 #666；值 sans 12，加粗那段 900、荧光黄底、左右各 4。
struct ShortcutsGuideWireRow: View {
    let row: ShortcutsGuideWire

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: row.param)
                .stType(.mono(12, bold: true, lh: 1.4))
                .foregroundStyle(ST.Color.black)
                .frame(width: 74, alignment: .leading)
            Text(verbatim: "←")
                .stType(.mono(12, lh: 1.4))
                .foregroundStyle(ST.Color.hex(0x666666))
                .frame(width: 18, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(verbatim: row.source + " ")
                    .stType(.sans(.regular, 12, lh: 1.4))
                    .foregroundStyle(ST.Color.black)
                Text(verbatim: row.value)
                    .stType(.sans(.black, 12, lh: 1.4))
                    .foregroundStyle(ST.Color.black)
                    .padding(.horizontal, 4)
                    .background(ST.Color.lime)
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

struct ShortcutsGuideDottedLine: View {
    let text: String

    var body: some View {
        STRich.plain(text)
            .stType(.mono(10, lh: 1.6, em: 0.04))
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
