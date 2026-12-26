//
//  STButton.swift —— kit.css `.bt`（方角、切一个角）+ `.btrow` + `.dock`
//
//  .bt { display: inline-flex; gap: 8px; height: 54px; padding: 0 20px; background: --black; color: --white;
//        border: 3px solid --black; font: 900 15px/1; letter-spacing: .1em; white-space: nowrap;
//        clip-path: polygon(0 0, calc(100% - 12px) 0, 100% 12px, 100% 100%, 0 100%) }
//  .bt svg { 18×18; stroke-width: 2.4 }
//  .lime / .paper / .orange（#000 字、橙边）/ .dim（#2A2A2E 底 #777 字；白天 #D6D4CC / #8B8A85）
//  .sm { height: 44px; font-size: 13px; padding: 0 14px }
//  英文：letter-spacing .04em、15→14px、sm 13→12px。
//  另：稿里「删除」是黑钮 + 橙字（style="color:var(--orange)"）⇒ .danger；
//      白天弹层里的纸白钮是 #FFFFFF（.sheet .btrow .bt.paper）。
//
//  下一版 · 小屏（设计 DA §5 37 英，B1）：窄屏（`\.stNarrow`，窗口宽 < 402）上两颗并排钮放不下时，一步一步试，放得下就停（`STButtonRow`）：
//   ① 两颗不再等宽：短的收到自己的字宽（不小于 96）、长的拿剩下的；② 钮里字距 .1em → .04em、左右内边距收到 10；③ 字号 15 → 小钮的字号（zh 13 / en 12；已经是小钮的不再降）；
//   ④ 上下两排、主钮（荧光黄 / 橙）在上，每颗整宽。永远在弹层左右 16 以内。402 及更宽一律是原来的排法（`HStack(spacing: 10)`、钮 `expand` 等宽），一个像素不变；
//   窄屏上原来的 HStack 放得下（理想宽之和 + 10 ≤ 行宽）也还是它，一个像素不变 —— 只有它放不下才进 ② ③ ④（① 的分宽方式并进 ② ③，见 `STButtonFitRow`）。
//   ②③ 靠环境值 `\.stButtonFit`（0 = 原样、1 = ②、2 = ②③），只在 `STButtonRow` 的窄屏那几档里设；单颗钮、402 上永远是 0。
//
//  位数多 / 店名长（宽一）：单独一颗整宽、字里带金额或店名的钮（`fitting:` 显式打开，别的钮一个像素不变）放不下时一档一档往下走，放得下就停：
//   原样 → `stButtonFit` 1（字距 .04em + 内边距 10）→ 2（小一号）→ 调用方给的几个短一点的说法（只删尾巴，按 2 档排）→ 最后一个说法按 2 档排、字缩到放得下。
//   读屏念的永远是完整的原句。排法的先后在 `STButtonFitLadder`（纯函数，单测钉）。
//
//  题 619 A · T1：钮里的字折两行（`STButton(wrap:)` + 环境值 `\.stButtonWrap`，默认都不开）。钮高不变、字号不变，字在「 · 」后（中文没有「 · 」就在「，」后）
//   折成两行、居中，行高 1.15；读屏念原句。折点是纯函数 `STButtonWrap`（订阅页那两颗另一套画法的钮也用它）。
//   钮行这头：`STButtonRow(holdsRow:)`（`STBottomSheet(holdsRow:)` 往下传），今天只有打这张 / 本月电力几张带数字键盘的弹层开。前三档和原来逐字相同，
//   只把 ④「上下两排」换成几步折两行（`STButtonHeldRow`）：钮行永远一排、高 44 ⇒ 打数字时钮上面的键盘不再上下跳（第 20 处，平时的屏也用；折叠屏各格不开）。
//
//  D5：被按下（动作触发）时先把自己在全局（= 窗口）坐标里的框记进 `STPressedFrame`，再做动作；系统分享面板在 Duo 内屏上是 popover，
//      `STShareSource.apply` 没拿到调用方给的出处时就用这里记下的「刚按的那颗钮」。手机上看不出任何区别（逐像素相同，见 D5PressSourceTests）。
//

import SwiftUI

struct STButton: View {
    enum Style: Hashable { case black, lime, paper, orange, dim, danger }

    let title: String
    var icon: String?
    /// 字后面的图标（快捷指令引导 207「打开快捷指令 ›」）；nil = 不画。
    var trailingIcon: String?
    /// 图标边长（默认 18；快捷指令引导的两颗小钮是 16 —— kit.css `.scguide .scbt svg { width: 16px; height: 16px }`）。
    var iconSize: CGFloat = 18
    var style: Style = .black
    var small: Bool = false
    /// 撑满宽度（.btrow 里的 flex: 1、.dock / .today .act 里的 width: 100%）
    var expand: Bool = false
    /// 打开「放不下就收」（只对 `expand` 的钮有用）：nil = 不开（原来的钮，一个像素不变）；非 nil = 开，里面是比 `title` 短一点的说法（从长到短，可以是空的）。
    var fitting: [String]?
    /// 这颗钮在「放不下就折两行」的钮行里是哪一颗（题 619 A · T1）：nil = 不参加（画法和原来一样）。折不折、折哪一种还要看 `\.stButtonWrap`。
    var wrap: STButtonWrap.Role?
    var action: () -> Void

    @Environment(\.stButtonWrap) private var wrapStep
    @Environment(\.stEnglish) private var en
    @Environment(\.stInSheet) private var inSheet
    @Environment(\.colorScheme) private var scheme
    @Environment(\.stButtonFit) private var fit
    @Environment(\.stButtonShrink) private var shrinkEnv
    /// 自己在全局坐标里的框（写进 class 的属性，不触发重画：滚动时每帧都会变，用 @State 存值会让每颗钮每帧重画）。
    @State private var frame = STFrameBox()

    init(_ title: String, icon: String? = nil, trailingIcon: String? = nil, iconSize: CGFloat = 18,
         style: Style = .black, small: Bool = false, expand: Bool = false, fitting: [String]? = nil, wrap: STButtonWrap.Role? = nil,
         action: @escaping () -> Void = {}) {
        self.title = title; self.icon = icon; self.trailingIcon = trailingIcon; self.iconSize = iconSize
        self.style = style; self.small = small; self.expand = expand; self.fitting = fitting; self.wrap = wrap; self.action = action
    }

    var body: some View {
        Button { STPressedFrame.fire(frame.value, action) } label: { content }
            .modifier(STButtonFullReadout(title: title, on: fitting != nil && expand))
            .buttonStyle(STPressStyle())
            .disabled(style == .dim)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame.value = $0 }
            .layoutValue(key: STButtonPriorityKey.self, value: style == .lime ? 2 : (style == .orange ? 1 : 0))
    }

    @ViewBuilder private var content: some View {
        if let shorter = fitting, expand {
            fitted(shorter)
        } else {
            label
        }
    }

    var label: some View { label(title, fit: fit, shrink: shrinkEnv) }

    /// 放不下就收（`fitting`）：`STButtonFitLadder.steps` 那几档，`ViewThatFits` 按顺序挑第一档放得下的；都放不下就用最后一档（字缩到放得下）。读屏标签 = 原句。
    private func fitted(_ shorter: [String]) -> some View {
        let steps = STButtonFitLadder.steps(title: title, shorter: shorter, baseFit: fit)
        return ViewThatFits(in: .horizontal) {
            ForEach(Array(steps.enumerated()), id: \.offset) { (_: Int, step: STButtonFitLadder.Step) in
                label(step.title, fit: step.fit, shrink: step.shrinks)
            }
        }
    }

    /// 一档的样子。`shrink`：字不钉死宽度，放不下就缩（最小 0.4 倍），整颗钮永远不比给它的宽更宽。
    private func label(_ text: String, fit: Int, shrink: Bool) -> some View {
        // fit（B1，只在窄屏的 `STButtonRow` 里设）：≥ 1 字距 .04em + 左右内边距 10；≥ 2 字号用小钮的
        let size: CGFloat = (small || fit >= 2) ? (en ? 12 : 13) : (en ? 14 : 15)
        let em: CGFloat = (fit >= 1 || en) ? 0.04 : 0.1
        let pad: CGFloat = fit >= 1 ? 10 : (small ? 14 : 20)
        return HStack(spacing: 8) {
            if let icon { STIcon(icon, size: iconSize, strokeWidth: 2.4) }
            labelText(text, size: size, em: em, shrink: shrink)
            if let trailingIcon { STIcon(trailingIcon, size: iconSize, strokeWidth: 2.4) }
        }
        .foregroundStyle(fg)
        .padding(.horizontal, pad + 3)      // border-box：padding 在 3px 边里面
        .frame(height: small ? 44 : 54)
        .frame(maxWidth: expand ? .infinity : nil)
        .background(bg)
        .stBorder(3, border)
        .stCutCorner(12)
        .contentShape(STCutCornerShape(cut: 12))
    }

    @ViewBuilder private func labelText(_ text: String, size: CGFloat, em: CGFloat, shrink: Bool) -> some View {
        if let wrap, wrapStep != .off {
            STButtonWrappedText(title: text, role: wrap, step: wrapStep, size: size, em: em)
        } else if shrink {
            Text(verbatim: text)
                .stType(.sans(.black, size, lh: 1, em: em))
                .lineLimit(1)
                .minimumScaleFactor(STButtonFitLadder.minScale)
        } else {
            Text(verbatim: text)
                .stType(.sans(.black, size, lh: 1, em: em))
                .lineLimit(1)
                .fixedSize()
        }
    }

    private var fg: Color {
        switch style {
        case .black: return ST.Color.white
        case .lime, .paper: return ST.Color.black
        case .orange: return ST.Color.hex(0x000000)
        case .dim: return scheme == .light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x777777)
        case .danger: return ST.Color.orange
        }
    }
    private var bg: Color {
        switch style {
        case .black, .danger: return ST.Color.black
        case .lime: return ST.Color.lime
        case .paper: return (scheme == .light && inSheet) ? ST.Color.pureWhite : ST.Color.white
        case .orange: return ST.Color.orange
        case .dim: return scheme == .light ? ST.Color.hex(0xD6D4CC) : ST.Color.hex(0x2A2A2E)
        }
    }
    private var border: Color {
        switch style {
        case .orange: return ST.Color.orange
        case .dim: return scheme == .light ? ST.Color.hex(0xD6D4CC) : ST.Color.hex(0x2A2A2E)
        default: return ST.Color.black
        }
    }
}

/// 按下的反馈：稿图没画按下态，只给一点透明度，不改形状。
struct STPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// 一颗钮在全局坐标里的框的盒子：只存不通知（`STButton` / `STSquareButton` 各拿一个当 `@State`，`onGeometryChange` 往里写）。
final class STFrameBox {
    var value: CGRect = .zero
}

/// 「刚按的是哪颗钮」（D5，契约 §4 末条）：`STButton` / `STSquareButton` 被按下时先把自己的全局框记在这里，再做动作；
/// 系统分享面板（`UIActivityViewController`）在 Duo 内屏上是 popover，要指着点它的那颗钮 ⇒ `STShareSource.apply` 没拿到调用方给的出处时来这里取。
/// 只留最近一个；离现在太久的不给（`recent`）；空的框（宽或高是 0，例如还没量到的 `.zero`）不给。
@MainActor
enum STPressedFrame {
    /// 「刚刚」的上限：10 秒。⚠️ 这是取值，不是量出来的：推的是报税导出要先生成文件再弹分享（`TaxExportSheet` 里还特意等了 260 ms），
    /// 导出 / 备份也是按下才现做文件，10 秒内一般都弹出来了；再久就多半是别的原因弹的，宁可不指（回到调用方原来的位置）。
    nonisolated static let window: TimeInterval = 10   // nonisolated：`recent` 的默认参数在调用方那边求值

    private static var last: (frame: CGRect, at: Date)?

    /// 记下框和时刻（只留最近一个：后记的顶掉先记的，空框也顶掉）。
    static func record(_ frame: CGRect, at: Date = Date()) {
        last = (frame, at)
    }

    /// 最近一次记的框：离 `now` 不超过 `seconds` 秒才给；空框、没记过、过期了都是 nil。
    static func recent(within seconds: TimeInterval = STPressedFrame.window, now: Date = Date()) -> CGRect? {
        guard let last, last.frame.width > 0, last.frame.height > 0 else { return nil }
        return now.timeIntervalSince(last.at) <= seconds ? last.frame : nil
    }

    /// 「先记再做」：钮被按下时调它，先 `record` 再跑动作（`STButton` / `STSquareButton` 的 `Button` 都只调这一句）。
    /// 抽成一个函数是因为单测里没法用读屏去「按」SwiftUI 的钮（读屏树里只有宿主 view 一个节点，见 D5PressSourceTests 头注释），只能直接测它。
    static func fire(_ frame: CGRect, _ action: () -> Void) {
        record(frame)
        action()
    }

    /// 只给测试用：清空。
    static func reset() {
        last = nil
    }
}

/// .btrow { display: flex; gap: 10px; margin-top: 12px } —— 里面的 .bt flex: 1（等宽）。
/// 放不下时一步一步试（见文件头 B1；宽一起所有宽都走 `STButtonFitRow`，402 上放不下也不再冲出右边）；放得下 = 原来的 HStack，一个像素不变。
struct STButtonRow<Content: View>: View {
    /// 放不下时不改上下两排、改成钮里的字折两行（题 619 A 第 20 处）；折叠屏各格不管这个开关。
    var holdsRow: Bool
    var content: Content
    @Environment(\.stPane) private var pane
    @Environment(\.stInSheet) private var inSheet

    init(holdsRow: Bool = false, @ViewBuilder content: () -> Content) {
        self.holdsRow = holdsRow
        self.content = content()
    }

    var body: some View {
        row
            .frame(maxWidth: .infinity)
            .stDefaultMargin(top: Self.topMargin(compactHeight: pane.compactHeight, inSheet: inSheet))
    }

    /// 按钮行离上一块的距：手机 12（kit.css `.btrow { margin-top: 12px }`）；矮屏档（SE）上的弹层里收到 8（题 141 第 1 条后一半）。页面上的按钮行不变。
    static func topMargin(compactHeight: Bool, inSheet: Bool) -> CGFloat {
        compactHeight && inSheet ? 8 : 12
    }

    /// 这一行用不用「永远一排」那一套：开关开着、又是手机那一格。
    static func holds(_ holdsRow: Bool, pane: STPaneMetrics) -> Bool { holdsRow && pane.kind == .phone }

    @ViewBuilder private var row: some View {
        // 内容抹成 AnyView：不再带着每个调用点的 Content 泛型（四档 × 嵌套的 Layout 会让每个用到 STButtonRow 的文件的类型深度多一层）
        if Self.holds(holdsRow, pane: pane) {
            STButtonHeldRow(content: AnyView(content))
        } else {
            STButtonFitRow(content: AnyView(content))
        }
    }
}

/// 钮那一排（所有宽度）：[原样（HStack：等宽放得下就等宽，不然长的拿它要的、短的拿剩下的 —— 放得下时和 402 逐点一样）, ② 紧一点（两颗不等宽：短的收到字宽、不小于 96，长的拿剩下的 = ①）,
/// ③ 再小一号, ④ 上下两排]，取第一档放得下的。
/// ① 不单独成一档：HStack 放不下（理想宽之和 + 10 > 行宽）时，短的收到字宽、长的拿剩下的也一样放不下（总和不变），所以 ① 的分宽方式并进 ② ③ 里。
struct STButtonFitRow: View {
    var content: AnyView

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { content }                                              // 原来的排法：放得下就和 402 一模一样
            STButtonRowLayout { content }.environment(\.stButtonFit, 1)
            STButtonRowLayout { content }.environment(\.stButtonFit, 2)
            STButtonStackLayout { content }.environment(\.stButtonShrink, true)
        }
    }
}

/// 永远一排的钮行（题 619 A · T1）：前三档和 `STButtonFitRow` 逐字相同，放不下不改上下两排，改成钮里的字折两行（`STButtonWrap.Step`）：
/// ④ 左钮折 → ⑤ 右钮也折 → ⑥ 左钮改在任意空格处折 → ⑦ 右钮的字缩。钮高都不变，字号不变（⑦ 除外）。
struct STButtonHeldRow: View {
    var content: AnyView

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { content }
            STButtonRowLayout { content }.environment(\.stButtonFit, 1)
            STButtonRowLayout { content }.environment(\.stButtonFit, 2)
            folded(.side)
            folded(.both)
            folded(.narrow)
            STButtonSqueezeLayout { content }.environment(\.stButtonFit, 2).environment(\.stButtonWrap, .shrink)
        }
    }

    private func folded(_ step: STButtonWrap.Step) -> some View {
        STButtonRowLayout { content }.environment(\.stButtonFit, 2).environment(\.stButtonWrap, step)
    }
}

/// 紧一点的档（B1）：0 = 原样；1 = 字距 .04em + 左右内边距 10；2 = 再加字号用小钮的。
struct STButtonFitKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    var stButtonFit: Int {
        get { self[STButtonFitKey.self] }
        set { self[STButtonFitKey.self] = newValue }
    }
}

/// 上下两排那一档（`STButtonFitRow` 最后一档）里的钮：字放不下就缩（整颗钮不比给它的宽更宽）。别处永远是 false。
struct STButtonShrinkKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var stButtonShrink: Bool {
        get { self[STButtonShrinkKey.self] }
        set { self[STButtonShrinkKey.self] = newValue }
    }
}

/// 「放不下就收」的钮：读屏念完整的原句（选中的那一档可能是删短的说法）。
struct STButtonFullReadout: ViewModifier {
    var title: String
    var on: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if on { content.accessibilityLabel(Text(verbatim: title)) } else { content }
    }
}

/// 钮里的字折两行（题 619 A · T1）：折在哪、哪一颗在哪一步折（纯函数，单测钉）。
enum STButtonWrap {
    /// `side` = 左边那颗（跳过 / 取消）；`main` = 右边的确认钮。
    enum Role: Hashable { case side, main }

    /// 一排钮放不下时走到哪一步（设计表里的 ④–⑦）；`off` = 不折（别处永远是它）。
    enum Step: Int, Comparable {
        case off = 0
        /// ④ 左钮在「 · 」后折两行，右钮仍一行。
        case side = 4
        /// ⑤ 右钮也在「 · 」后折两行。
        case both = 5
        /// ⑥ 左钮改在任意空格处折，取最窄的两行（只有英文走得到）。
        case narrow = 6
        /// ⑦ 右钮的字略缩（最小 `minScale`）。
        case shrink = 7

        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    /// ⑦ 里字缩的下限。
    static let minScale: CGFloat = 0.75

    /// 在标点后折：先认「 · 」（「·」留在第一行行尾），没有「 · 」认「，」（逗号留在第一行）；有几处取两行里较宽那行最窄的一处。都没有 = nil。
    static func splitAtMarks(_ title: String, width: (String) -> CGFloat) -> [String]? {
        var dots: [[String]] = []
        var from = title.startIndex
        while let r = title.range(of: " · ", range: from..<title.endIndex) {
            dots.append([String(title[..<r.lowerBound]) + " ·", String(title[r.upperBound...])])
            from = r.upperBound
        }
        if let best = narrowest(dots, width: width) { return best }
        var commas: [[String]] = []
        for i in title.indices where title[i] == "，" {
            let next = title.index(after: i)
            if next < title.endIndex { commas.append([String(title[...i]), String(title[next...])]) }
        }
        return narrowest(commas, width: width)
    }

    /// 在任意空格处折，取两行里较宽那行最窄的一处；第二行不以「·」开头（「·」跟着上一行）。没有可折的空格 = nil。
    static func splitAtSpaces(_ title: String, width: (String) -> CGFloat) -> [String]? {
        var out: [[String]] = []
        for i in title.indices where title[i] == " " {
            let head = String(title[..<i]), tail = String(title[title.index(after: i)...])
            if head.isEmpty || tail.isEmpty || tail.hasPrefix("·") { continue }
            out.append([head, tail])
        }
        return narrowest(out, width: width)
    }

    /// 「 · 」后 →「，」后 → 空格取最窄。
    static func split(_ title: String, width: (String) -> CGFloat) -> [String]? {
        splitAtMarks(title, width: width) ?? splitAtSpaces(title, width: width)
    }

    /// 这颗钮在这一步画成哪两行；nil = 还是一行。
    static func lines(_ title: String, role: Role, step: Step, width: (String) -> CGFloat) -> [String]? {
        switch role {
        case .side:
            if step >= .narrow { return splitAtSpaces(title, width: width) ?? splitAtMarks(title, width: width) }
            return step >= .side ? splitAtMarks(title, width: width) : nil
        case .main:
            return step >= .both ? splitAtMarks(title, width: width) : nil
        }
    }

    private static func narrowest(_ splits: [[String]], width: (String) -> CGFloat) -> [String]? {
        splits.min { a, b in a.map(width).max() ?? 0 < b.map(width).max() ?? 0 }
    }
}

struct STButtonWrapKey: EnvironmentKey {
    static let defaultValue = STButtonWrap.Step.off
}

extension EnvironmentValues {
    var stButtonWrap: STButtonWrap.Step {
        get { self[STButtonWrapKey.self] }
        set { self[STButtonWrapKey.self] = newValue }
    }
}

/// 参加折两行的钮里的那一块字（`STButton` 只在 `wrap` 非 nil 且 `\.stButtonWrap` 不是 `.off` 时用它）：这一步该折的折两行（居中、行高 1.15、读屏念原句），
/// 不该折的一行；⑦ 里右钮的字可以缩。
struct STButtonWrappedText: View {
    let title: String
    let role: STButtonWrap.Role
    let step: STButtonWrap.Step
    let size: CGFloat
    let em: CGFloat

    var body: some View {
        let type = STType.sans(.black, size, lh: 1.15, em: em)
        let lines = STButtonWrap.lines(title, role: role, step: step) { STMeasure.width($0, type) }
        let shrinks = step == .shrink && role == .main
        if let lines {
            // 行内的空格换成不换行空格：缩字的时候系统不许自己再多折一行
            let drawn = lines.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: "\n")
            Text(verbatim: drawn)
                .stType(type)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(shrinks ? STButtonWrap.minScale : 1)
                .fixedSize(horizontal: !shrinks, vertical: true)
                .accessibilityLabel(Text(verbatim: title))
        } else {
            Text(verbatim: title)
                .stType(.sans(.black, size, lh: 1, em: em))
                .lineLimit(1)
                .minimumScaleFactor(shrinks ? STButtonWrap.minScale : 1)
                .fixedSize(horizontal: !shrinks, vertical: true)
        }
    }
}

/// 单颗整宽钮「放不下就收」的先后（`STButton(fitting:)`；纯函数，单测钉）。
enum STButtonFitLadder {
    struct Step: Equatable {
        var title: String
        var fit: Int
        var shrinks: Bool
    }

    /// 字缩的下限（最后一档）。
    static let minScale: CGFloat = 0.4

    /// 从上往下试，第一档放得下的就用：原样（`baseFit` 档、原句）→ fit 1 → fit 2（原句）→ 每个短一点的说法（fit 2）→ 最后一个说法 fit 2 + 缩字。
    /// 已经在更紧的档里的钮（`baseFit` ≥ 1）不再往回退。
    static func steps(title: String, shorter: [String], baseFit: Int) -> [Step] {
        var out: [Step] = []
        for f in max(0, baseFit)...2 { out.append(Step(title: title, fit: f, shrinks: false)) }
        for t in shorter { out.append(Step(title: t, fit: 2, shrinks: false)) }
        out.append(Step(title: shorter.last ?? title, fit: 2, shrinks: true))
        return out
    }
}

/// 钮的主次（上下两排时主钮在上）：荧光黄 2、橙 1、别的 0。
struct STButtonPriorityKey: LayoutValueKey {
    static let defaultValue = 0
}

/// 一排钮的宽怎么分（纯函数，单测钉）。`natural` = 每颗钮的理想宽，`width` = 这一排的宽，`gap` = 钮之间的空。
enum STButtonFit {
    /// 两颗不等宽时短的那颗最少多宽（设计：不小于 96）。
    static let minShort: CGFloat = 96
    static let gap: CGFloat = 10

    /// 每颗钮的宽。等宽放得下（每颗理想宽 ≤ (宽 − 空) / 颗数）就等宽（和原来的 HStack 一样）；
    /// 放不下 = ① 两颗不等宽：短的收到自己的字宽（不小于 96）、长的拿剩下的；别的颗数：每颗理想宽，多出来的平分。
    static func widths(natural: [CGFloat], width: CGFloat) -> [CGFloat] {
        let n = natural.count
        guard n > 0 else { return [] }
        let gaps = gap * CGFloat(n - 1)
        let equal = (width - gaps) / CGFloat(n)
        if natural.allSatisfy({ $0 <= equal + STFold.tolerance }) { return Array(repeating: equal, count: n) }
        if n == 2 {
            let shortIdx = natural[0] <= natural[1] ? 0 : 1
            let s = max(natural[shortIdx], minShort)
            var out = [CGFloat](repeating: 0, count: 2)
            out[shortIdx] = s
            out[1 - shortIdx] = max(natural[1 - shortIdx], width - gap - s)
            return out
        }
        let extra = max(0, width - gaps - natural.reduce(0, +)) / CGFloat(n)
        return natural.map { $0 + extra }
    }

    /// 理想宽（ViewThatFits 量的）：两颗 = 短的（不小于 96）+ 空 + 长的；别的 = 理想宽之和 + 空。
    static func ideal(natural: [CGFloat]) -> CGFloat {
        let n = natural.count
        guard n > 0 else { return 0 }
        let gaps = gap * CGFloat(n - 1)
        if n == 2 {
            let shortIdx = natural[0] <= natural[1] ? 0 : 1
            return max(natural[shortIdx], minShort) + gap + natural[1 - shortIdx]
        }
        return natural.reduce(0, +) + gaps
    }

    /// 两颗钮挤到最后（`STButtonSqueezeLayout`）：左边收到自己的字宽（不小于 96），右边拿剩下的（字在钮里缩）；别的颗数和 `widths` 一样。
    static func squeezed(natural: [CGFloat], width: CGFloat) -> [CGFloat] {
        guard natural.count == 2 else { return widths(natural: natural, width: width) }
        let left = max(natural[0], minShort)
        return [left, max(0, width - gap - left)]
    }

    /// 上下两排时的顺序：主钮（优先级高的）在上，同级保持原来的先后。
    static func stackOrder(priorities: [Int]) -> [Int] {
        priorities.indices.sorted { a, b in priorities[a] != priorities[b] ? priorities[a] > priorities[b] : a < b }
    }
}

/// 一排并排的钮（见 `STButtonFit.widths`）。没给宽 = 理想宽。高 = 最高的一颗。
struct STButtonRowLayout: Layout {
    private func natural(_ subviews: Subviews) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(.unspecified).width }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let nat = natural(subviews)
        let h = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        guard let W = proposal.width, W.isFinite else { return CGSize(width: STButtonFit.ideal(natural: nat), height: h) }
        return CGSize(width: W, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let ws = STButtonFit.widths(natural: natural(subviews), width: bounds.width)
        var x = bounds.minX
        for (i, sv) in subviews.enumerated() {
            sv.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: ws[i], height: bounds.height))
            x += ws[i] + STButtonFit.gap
        }
    }
}

/// 永远一排的最后一步（见 `STButtonFit.squeezed`）：宽不够也不换行、不冲出去，右钮拿到多少画多少。
struct STButtonSqueezeLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        STButtonRowLayout().sizeThatFits(proposal: proposal, subviews: subviews, cache: &cache)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let natural = subviews.map { $0.sizeThatFits(.unspecified).width }
        var x = bounds.minX
        for (sv, w) in zip(subviews, STButtonFit.squeezed(natural: natural, width: bounds.width)) {
            sv.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: w, height: bounds.height))
            x += w + STButtonFit.gap
        }
    }
}

/// 上下两排：每颗整宽，主钮在上，两排之间 10。
struct STButtonStackLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }
        let w = proposal.width ?? (sizes.map(\.width).max() ?? 0)
        return CGSize(width: w, height: sizes.map(\.height).reduce(0, +) + STButtonFit.gap * CGFloat(max(0, sizes.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let order = STButtonFit.stackOrder(priorities: subviews.map { $0[STButtonPriorityKey.self] })
        var y = bounds.minY
        for i in order {
            let h = subviews[i].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
            subviews[i].place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: h))
            y += h + STButtonFit.gap
        }
    }
}

/// .dock { position: absolute; left: 16px; right: 16px; bottom: 30px } —— 底部整宽一颗钮。
/// 用法：页面 ZStack 底部对齐 + `.padding(.horizontal, 16).padding(.bottom, 30)`；这里只给容器。
/// 读表（`\.stPane`，小屏兼容档 开关进主线 ③；手机上读到 16 / 16 / 30 = 原来写死的数）：左 `pageLeading`、右 `pageTrailing`、离底 `dockBottom`。
///
/// 底托（G4，设计答复 G4；`STDockBase`）：钮上方 6 起一直铺到屏幕底（页面色，左右铺满），内容从后面滑过去不再从钮四周透出来；
/// `fades == true`（页面还能往下滑，见 `stScrollsDown`）时再往上 18 点从透明渐变到页面色。样子同订阅页 / `OnboardingStartPage` 的价钱行底托（那里是 8 + 18，这里是 6 + 18）。
/// 默认 `fades == false`：只有页面色那一块，放得下的页上它后面没东西，看不出任何变化。
/// `base == false`：连底托都不画（进店页键盘起来时：正在打的那一行停在钮上方 2–3 点，底托那 6 点会盖住这一行的下沿）。
struct STDock<Content: View>: View {
    @ViewBuilder var content: Content
    var fades: Bool
    var base: Bool

    @Environment(\.stPane) private var pane

    /// 显式写：加了 private 的环境属性之后，合成的成员初始化器在别的文件里用不了（全 App 十几处 `STDock { … }`）。
    init(fades: Bool = false, base: Bool = true, @ViewBuilder content: () -> Content) {
        self.fades = fades
        self.base = base
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .padding(.leading, pane.pageLeading)
            .padding(.trailing, pane.pageTrailing)
            .padding(.bottom, pane.dockBottom)
            .background(alignment: .top) { if base { STDockBase(fades: fades) } }
    }
}

/// 底钮的底托：页面色，从钮上方 `above`（6）起往下铺到钮所在那一块的底（钮在屏幕底，所以就是屏幕底），再往上 `fade`（18）点是渐隐（`fades` 才画）。
/// 纯数和判据放在 `STDockBase`（下面）；这里只画。
struct STDockBase: View {
    var fades: Bool

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [ST.Color.page.opacity(0), ST.Color.page], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.fade)
                .opacity(fades ? 1 : 0)
            ST.Color.page
        }
        .padding(.top, -(Self.fade + Self.above))
        .accessibilityHidden(true)
    }

    /// 钮上沿往上铺页面色的高（kit.css 订阅那一节是 8，这里 6）。
    static let above: CGFloat = 6
    /// 再往上渐隐的高（18，同 `STSheetScrollFade.height`）。
    static let fade: CGFloat = STSheetScrollFade.height
    /// 钮高。
    static let buttonHeight: CGFloat = 54
    /// 能滑的页，内容末尾离钮顶留多少（「放得下」= 内容的底 ≤ 钮顶 − 8）。
    static let clearance: CGFloat = 8

    /// 内容末尾离屏幕底要空出多少：离底 + 钮高 + 8。手机 30 ⇒ 92；SE 16 ⇒ 78；Duo 24 ⇒ 86。
    static func reserve(dockBottom: CGFloat) -> CGFloat { dockBottom + buttonHeight + clearance }

    /// 还没量到底部安全区时的猜法（只管量到之前的第一帧）：有横条的手机 34；没有横条的 SE（`dockBottom` = 16，`STPhoneTier.homeIndicatorlessDockBottom`）是 0。
    static func homeBar(dockBottom: CGFloat) -> CGFloat { dockBottom == STPhoneTier.homeIndicatorlessDockBottom ? 0 : 34 }

    /// 这一层记哪个底部安全区：键盘起来时不动；没有键盘时记量到的最后一个数（还没量到过就不动）。
    static func keptSafeBottom(old: CGFloat?, measured: CGFloat?, keyboardUp: Bool) -> CGFloat? {
        keyboardUp ? old : (measured ?? old)
    }

    /// ScrollView 末尾垫的空（`STDockTail`）：`reserve` 减去页面本来就让过的底部安全区（`safeBottom`，`stScrollsDown` 量到的真值；nil = 还没量到，按 `homeBar` 猜）。
    /// 安全区 0（SE、折叠屏上半格）⇒ 78 / 86；34（有横条的手机）⇒ 58 / 52；20（iPad 兼容窗口）⇒ 72。
    static func tail(dockBottom: CGFloat, safeBottom: CGFloat? = nil) -> CGFloat {
        max(0, reserve(dockBottom: dockBottom) - (safeBottom ?? homeBar(dockBottom: dockBottom)))
    }

    /// 用 `onScrollGeometryChange` 量到的几何判「还能不能往下滑」。⚠️ 量到的 `containerSize` **已经扣掉了 `contentInsets`**（17 Pro 上 C5 滑到底停稳：
    /// offset 4.667、content 844.667、containerSize 840、contentInsets.bottom 34、visibleRect 874 —— 真能滑的量 = 844.667 + 34 − 874 = 4.667），
    /// 而 `scrollsDown(offset:…)` 的 `containerHeight` 是滚动视图本身的高（不扣 inset），所以这里先把两头的 inset 加回去再交给它；否则有底部安全区的机型上
    /// 滑到底还算「还能滑 34」，钮上方的渐隐一直画着（SE 的 inset 是 0，不受影响）。
    static func scrollsDown(scrollGeometryOffset offset: CGFloat, contentHeight: CGFloat, containerHeight: CGFloat,
                            insetTop: CGFloat, insetBottom: CGFloat) -> Bool {
        scrollsDown(offset: offset, contentHeight: contentHeight, containerHeight: containerHeight + insetTop + insetBottom,
                    insetTop: insetTop, insetBottom: insetBottom)
    }

    /// 「还能往下滑」：判据照 `STSheetScrollFade.edges` 的下沿那一半（insetBottom 要带上页面自己加的底内边距，比如键盘起来时那一截）。纯函数，单测直接测。
    static func scrollsDown(offset: CGFloat, contentHeight: CGFloat, containerHeight: CGFloat,
                            insetTop: CGFloat = 0, insetBottom: CGFloat = 0) -> Bool {
        STSheetScrollFade.edges(offset: offset, contentHeight: contentHeight, containerHeight: containerHeight,
                                insetTop: insetTop, insetBottom: insetBottom).bottom
    }
}

/// `stScrollsDown` 量到的这一层的底部安全区（`safeAreaInsets.bottom`）；nil = 还没量到。`STDockTail` 读它。
struct STDockSafeBottomKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    var stDockSafeBottom: CGFloat? {
        get { self[STDockSafeBottomKey.self] }
        set { self[STDockSafeBottomKey.self] = newValue }
    }
}

/// ScrollView 内容末尾给钮让的空：高 = `STDockBase.tail`（离底 + 钮 54 + 8 − 页面已让过的底部安全区）。安全区读 `stScrollsDown` 量到的真值，不猜。
struct STDockTail: View {
    @Environment(\.stPane) private var pane
    @Environment(\.stDockSafeBottom) private var safeBottom

    var body: some View {
        Color.clear.frame(height: STDockBase.tail(dockBottom: pane.dockBottom, safeBottom: safeBottom))
    }
}

/// `stScrollsDown` 的修饰符本体（具名 struct = 类型边界）。
/// 顺手量这一层的底部安全区写进环境值 `stDockSafeBottom`：键盘起来时（`STKeyboard.shared.height > 0`）不更新，保持上一次的数，内容高不跟着键盘跳；
/// 量到之前是 nil（`STDockTail` 按 `homeBar` 猜），量到之后重排一次，末尾在屏外看不出。
/// ⚠️ 安全区变得比 `STKeyboard` 的高早：起键盘时含着键盘的大数在高还是 0 时就到了、会记下来；收键盘时回到原值的那一次在高还没清零时就到了，只看高会把它丢掉、
/// 之后安全区不再变，含键盘的大数永远留着（末尾的空变 0，页面能滑的范围少一截，SE 进店页一点也滑不动）。所以量到的数先另记一份，键盘收完（`keyboardDidHide`）再拿它更新一次。
/// 要等收完、不在高一清零就更新：收起的动画里内容还是短的，页面照原来回到靠上；完了才长回来，只是又能滑了。
private struct STScrollsDownModifier: ViewModifier {
    @Binding var scrolls: Bool
    @State private var safeBottom: CGFloat?
    /// 量到的最后一个数（键盘起来时也记）。
    @State private var measured: CGFloat?

    private func keepSafeBottom() {
        let kept = STDockBase.keptSafeBottom(old: safeBottom, measured: measured, keyboardUp: STKeyboard.shared.height > 0)
        if safeBottom != kept { safeBottom = kept }
    }

    func body(content: Content) -> some View {
        content
            .environment(\.stDockSafeBottom, safeBottom)
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { new in
                measured = new
                keepSafeBottom()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
                keepSafeBottom()
            }
            .onScrollGeometryChange(for: Bool.self) { geo in
            STDockBase.scrollsDown(scrollGeometryOffset: geo.contentOffset.y, contentHeight: geo.contentSize.height,
                                   containerHeight: geo.containerSize.height,
                                   insetTop: geo.contentInsets.top, insetBottom: geo.contentInsets.bottom)
        } action: { _, new in
            if new != scrolls { scrolls = new }
        }
    }
}

extension View {
    /// 把「这页的 ScrollView 还能不能往下滑」写进 `binding`（给 `STDock(fades:)` 用）。加在 ScrollView 上，或者包着它的 `STPage` 外面。
    func stScrollsDown(_ binding: Binding<Bool>) -> some View {
        modifier(STScrollsDownModifier(scrolls: binding))
    }
}
