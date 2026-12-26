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

    @Environment(\.stEnglish) private var en

    var body: some View {
        let grey = ST.Color.hex(0x666666)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(verbatim: left).lineLimit(1)
                    .foregroundStyle(draft ? grey : ST.Color.black)
                Spacer(minLength: 0)
                Text(verbatim: right).lineLimit(1).fixedSize()
                    .foregroundStyle(rightWarning ? ST.Color.orange : grey)
            }
            .stType(.mono(11, bold: true, lh: 1.6, em: en ? 0.06 : 0.12, upper: true))
            if !draft {
                STDashLine(color: ST.Color.hex(0x000000), width: 2)
                    .padding(.top, 6)
                    .padding(.bottom, 6)
            }
        }
    }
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

    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let light = scheme == .light
        content
            .padding(EdgeInsets(top: 10, leading: 14, bottom: bottom, trailing: 14))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(light ? ST.Color.pureWhite : ST.Color.white)
            .overlay { if light { Rectangle().strokeBorder(ST.Color.black, lineWidth: 2) } }
            .compositingGroup()
            .clipShape(STZigzagBottom())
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

    var body: some View {
        let kt = STType.sans(.bold, 12, lh: 1.6)
        let vt = valueType
        STFlexRow(gap: 12, baseline: true) {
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
        .padding(.vertical, rowPadding)
        .padding(.bottom, 1)
        .overlay(alignment: .bottom) {
            STDashLine(color: ST.Color.hex(0x999999), width: 1, dotted: true)
        }
        .frame(maxWidth: .infinity)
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
            STRich.plain(value)
                .stType(vt)
                .foregroundStyle(placeholder ? ST.Color.hex(0x999999) : ST.Color.black)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// 「£32.00 → **£23.00**」：加粗那段 sans 900 12、荧光黄底、左右 4。
struct KeeperCardEmphasisValue: View {
    var prefix: String
    var emphasis: String
    var suffix: String

    var body: some View {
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

    var body: some View {
        KeeperCardButtonGrid(fractions: items.count == 3 ? [1.7, 1, 0.8] : (items.count == 2 ? [1, 1.5] : [1])) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                KeeperCardButton(item: item)
            }
        }
        .padding(.top, top)
    }
}

/// CSS grid 的 fr 列：(总宽 − 列间距) 按比例分。
struct KeeperCardButtonGrid: Layout {
    var fractions: [CGFloat]
    var gap: CGFloat = 8

    private func widths(_ total: CGFloat, count: Int) -> [CGFloat] {
        let fr = Array(fractions.prefix(count)) + Array(repeating: 1, count: max(0, count - fractions.count))
        let sum = fr.reduce(0, +)
        let avail = max(0, total - gap * CGFloat(max(0, count - 1)))
        return fr.map { avail * $0 / max(sum, 0.0001) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 320
        let ws = widths(w, count: subviews.count)
        var h: CGFloat = 0
        for (i, sv) in subviews.enumerated() {
            h = max(h, sv.sizeThatFits(ProposedViewSize(width: ws[i], height: nil)).height)
        }
        return CGSize(width: w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ws = widths(bounds.width, count: subviews.count)
        var x = bounds.minX
        for (i, sv) in subviews.enumerated() {
            sv.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                     proposal: ProposedViewSize(width: ws[i], height: bounds.height))
            x += ws[i] + gap
        }
    }
}

/// `.cbtns .bt`。
struct KeeperCardButton: View {
    var item: KeeperCardButtonSpec

    @Environment(\.stEnglish) private var en

    var body: some View {
        Button(action: item.action) { label }
            .buttonStyle(STPressStyle())
            .disabled(item.style == .dim)
    }

    private var label: some View {
        let colors = KeeperCardButtonColors(item.style)
        return HStack(spacing: 6) {
            if let icon = item.icon { STIcon(icon, size: 15, strokeWidth: 2.4) }
            Text(verbatim: item.title)
                .stType(.sans(.black, en ? 12 : 13, lh: 1, em: en ? 0.02 : 0.1))
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(colors.fg)
        .padding(.horizontal, 8 + 3)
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

    /// 从「摆着」变成「办成」那一下：草稿卡付款 = 打印音 + 一下震动（同进店页付款）；确认小票只震一下。
    @MainActor static func feedback(from old: KeeperCardState, to new: KeeperCardState, sound: Bool) {
        guard old == .pending, new == .applied else { return }
        if sound { PrintSound.play() }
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
