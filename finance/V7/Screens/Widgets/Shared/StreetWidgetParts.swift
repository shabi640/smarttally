//
//  StreetWidgetParts.swift
//  v7 W · 小组件的零件（kit.css `.wg .k` `.lampdot` `.marks` `.big` `.av` `.wshop` `.pwrm` `.wrows` `.close` `.counters`）
//
//  ⚠️ 主 App 与小组件 target 都编它：只用 SwiftUI + 设计层里已进小组件例外表的几样
//     （ST token / 字体 / Theme / STIcon / STSegments / STMarks 的 STWrap）。⛔ 别引 Components/ 里别的组件（小组件 target 编不到）。
//  稿图 1px = 1pt；每个数照 kit.css 那一行（行号在 design/v7-street/mockups/kit.css 639–717，英文收缩 819 / 839）。
//  颜色：小组件永远是黑底（简报：浅色主屏下也是黑底，69 light 稿同），所以这里一律用固定色，不跟主题。
//

import SwiftUI

/// 小组件里用到的固定色（kit.css 原值）。
enum WG {
    /// .wg 底 #0C0C0E
    static let bg = ST.Color.black
    /// .wg 字 #F4F3EE
    static let ink = ST.Color.white
    /// .wg .s1 / .wshop span / .cap #BDBDB5
    static let ink2 = ST.Color.hex(0xBDBDB5)
    /// .wshop 底、.c 底 #1A1A1E
    static let tile = ST.Color.hex(0x1A1A1E)
    /// .wshop / .c / .close 的边、.lampdot.off、虚线 #3A3A40
    static let line = ST.Color.hex(0x3A3A40)
    /// .wshop.dim 图标字、.close 字 #8A8A90
    static let dimInk = ST.Color.hex(0x8A8A90)
    /// .segs i（夜街）#2E2E34
    static let segOff = ST.Color.hex(0x2E2E34)
    /// .marks i.next 的虚线 #555
    static let nextMark = ST.Color.hex(0x555555)
    /// .wg 圆角 22（系统切圆角；画廊里自己切）
    static let corner: CGFloat = 22
    /// .wg padding: 12px 13px
    static let padV: CGFloat = 12, padH: CGFloat = 13
    /// 补一：判「这一档在这么高的小组件里放不放得下」时，内容底边（最后一行的行框）到小组件底边至少留这么多点；
    /// 比 `padV`（12）小：158 高的英镑版「本月已花」英文最低那行的行框离底边只有约 4 点，照 12 判会把它也挤到下一档。
    static let keepBottom: CGFloat = 2
    /// .wg.s 158 × 158、.wg.m 338 × 158、.wg.l 338 × 354（稿图 402pt 机身、.ios 左右 padding 32 ⇒ 338）
    static let small = CGSize(width: 158, height: 158)
    static let medium = CGSize(width: 338, height: 158)
    static let large = CGSize(width: 338, height: 354)
    /// .lw.circ 64 × 64、.lw.rect 170 × 64
    static let circle = CGSize(width: 64, height: 64)
    static let rect = CGSize(width: 170, height: 64)
}

// MARK: - .wg .k（一行荧光黄小字，左右两端）

/// `.wg .k { font: 400 9px/1 mono; letter-spacing: .22em（英文 .12em）; color: lime; flex; space-between; align-items: center }`
/// 左边那句可以给几档候选（从长到短）：放不下就退一档，最后一档裁掉尾巴（右端的那个永远整个画出来）。
/// 稿图英文版里「LIT = VISITED TODAY · 9 shops」顶出了小组件右边（CSS 没管），这里宁可短一点也不出框。
struct WGHeader<Trailing: View>: View {
    let texts: [String]
    let english: Bool
    @ViewBuilder var trailing: Trailing

    init(_ text: String, english: Bool, @ViewBuilder trailing: () -> Trailing) {
        self.texts = [text]; self.english = english; self.trailing = trailing()
    }

    init(candidates: [String], english: Bool, @ViewBuilder trailing: () -> Trailing) {
        self.texts = candidates.isEmpty ? [""] : candidates; self.english = english; self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            WGFitLine(texts: texts, type: WGKText.type(english), color: ST.Color.lime)
            trailing.fixedSize()
        }
    }
}

extension WGHeader where Trailing == EmptyView {
    init(_ text: String, english: Bool) { self.init(text, english: english) { EmptyView() } }
}

/// `.wg .k` 那种字（右端的「9 家」「1,318 章」「下次工资 12.20」也是它）。
struct WGKText: View {
    let text: String
    let english: Bool
    init(_ text: String, english: Bool) { self.text = text; self.english = english }
    static func type(_ english: Bool) -> STType { .mono(9, lh: 1, em: english ? 0.12 : 0.22) }
    var body: some View {
        STText(text, Self.type(english), color: ST.Color.lime)
            .lineLimit(1)
            .fixedSize()
    }
}

// MARK: - 小字只在「 · 」处折（507）

/// 「 · 」折行的纯规则（单测直接喂数；`WGDotFoldLayout` 量出各段的宽之后交给它）。
enum WGDotFoldRules {
    /// 按「 · 」切段，「·」留在上一段末尾：「pay · transfer · interest」→ ["pay ·", "transfer ·", "interest"]。空段丢掉。
    static func segments(_ s: String) -> [String] {
        let parts = s.components(separatedBy: " · ")
        let last = parts.count - 1
        return parts.enumerated().compactMap { (i: Int, p: String) -> String? in
            if p.isEmpty { return nil }
            return i < last ? p + " ·" : p
        }
    }

    /// 贪心排：一段一段往当前行放，段与段之间一个空格 `space`；放不下换行，段内不断。
    /// 某一段自己就比一行宽：单独占一行（交给子视图自己折），它后面的段另起一行。返回每行放哪几段（下标）。
    static func lines(widths: [CGFloat], space: CGFloat, maxWidth: CGFloat) -> [[Int]] {
        let eps: CGFloat = 0.01
        var out: [[Int]] = []
        var cur: [Int] = []
        var curW: CGFloat = 0
        for (i, w) in widths.enumerated() {
            if !cur.isEmpty {
                if curW + space + w <= maxWidth + eps { cur.append(i); curW += space + w; continue }
                out.append(cur); cur = []; curW = 0
            }
            if w > maxWidth + eps { out.append([i]) } else { cur = [i]; curW = w }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    /// 一句话走哪一支（`WGDotFoldCore` 里 `ViewThatFits` 的三支，单测喂宽断言）。
    enum Branch: Equatable {
        /// 一行放得下：原样。
        case oneLine
        /// 每一段都一行放得下：按「 · 」折。
        case dotFold
        /// 有一段自己比一行还宽：整句退回改前的样子（系统自己折）。
        case system
    }

    /// `textWidth` = 整句一行的宽；`segmentWidths` = 每一段（含行尾的「·」）一行的宽；`available` = 这一行能用的宽。
    static func branch(textWidth: CGFloat, segmentWidths: [CGFloat], available: CGFloat) -> Branch {
        let eps: CGFloat = 0.01
        if textWidth <= available + eps { return .oneLine }
        if let widest = segmentWidths.max(), widest <= available + eps { return .dotFold }
        return .system
    }
}

/// 一排排好的段（每行左对齐；`centered` 时每行居中）。子视图 = 各段（`WGDotFoldRules.segments` 的顺序）。
struct WGDotFoldLayout: Layout {
    var space: CGFloat
    var centered = false

    private func idealWidths(_ subviews: Subviews) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(.unspecified).width }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ws = idealWidths(subviews)
        // 没给宽（`ViewThatFits` 量理想宽）：报最宽那一段的宽 —— 每一段一行放得下这一支才算放得下，有一段放不下就轮到下一支（改前的样子）。
        let W = proposal.width ?? (ws.max() ?? 0)
        var width: CGFloat = 0, height: CGFloat = 0
        for row in WGDotFoldRules.lines(widths: ws, space: space, maxWidth: W) {
            let (w, h) = rowSize(row, ws, W, subviews)
            width = max(width, w); height += h
        }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ws = idealWidths(subviews)
        var y = bounds.minY
        for row in WGDotFoldRules.lines(widths: ws, space: space, maxWidth: bounds.width) {
            let (rowW, rowH) = rowSize(row, ws, bounds.width, subviews)
            var x = centered ? bounds.minX + (bounds.width - rowW) / 2 : bounds.minX
            for i in row {
                let over = ws[i] > bounds.width + 0.01
                subviews[i].place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                                  proposal: over ? ProposedViewSize(width: bounds.width, height: nil) : .unspecified)
                x += ws[i] + space
            }
            y += rowH
        }
    }

    private func rowSize(_ row: [Int], _ ws: [CGFloat], _ W: CGFloat, _ subviews: Subviews) -> (CGFloat, CGFloat) {
        if row.count == 1, ws[row[0]] > W + 0.01 {
            let s = subviews[row[0]].sizeThatFits(ProposedViewSize(width: W, height: nil))
            return (min(W, s.width), s.height)
        }
        let w = row.reduce(CGFloat(0)) { $0 + ws[$1] } + space * CGFloat(row.count - 1)
        let h = row.reduce(CGFloat(0)) { max($0, subviews[$1].sizeThatFits(.unspecified).height) }
        return (w, h)
    }
}

/// 小字一行放得下 = 原来的那一个视图（`original`，一个像素不变）；放不下 = 只在「 · 」处折（名字不拆）：
/// 「Not closed · / from 22:00」「pay · transfer · / interest」。读屏标签 = 原句。
/// 小组件扩展里没有 `STFold`（`STFoldText` 那一族），所以这里自己写一份小的。
struct WGDotFoldCore<Original: View, Seg: View>: View {
    let text: String
    let type: STType
    var centered = false
    let original: Original
    let segment: (String) -> Seg
    /// 退回改前的样子（有一段自己放不下）时套的行数上限（锁屏长条那一句原来带 `.lineLimit(2)`）；nil = 不套。
    var fallbackLineLimit: Int?
    /// 读屏念的整句（nil = 念 `text`）；位数多时 `text` 可能是去了币种符号的短说法（宽四）。
    var label: String?

    init(_ text: String, type: STType, centered: Bool = false, fallbackLineLimit: Int? = nil, label: String? = nil, original: Original,
         segment: @escaping (String) -> Seg) {
        self.text = text; self.type = type; self.centered = centered; self.fallbackLineLimit = fallbackLineLimit; self.label = label
        self.original = original; self.segment = segment
    }

    /// 三支（`ViewThatFits` 按顺序挑第一支放得下的，都放不下取最后一支）：① 一行的原样；② 每一段都一行放得下才按「 · 」折
    /// （理想宽 = 最宽一段的宽，见 `WGDotFoldLayout`）；③ 有一段放不下 = 整句退回改前的样子（系统自己折，不再排出「·」单独一行、比原来多一行）。
    /// 读屏标签三支都是原句。选哪一支的规则在 `WGDotFoldRules.branch`。
    var body: some View {
        ViewThatFits(in: .horizontal) {
            original.fixedSize(horizontal: true, vertical: false)
            WGDotFoldLayout(space: STMeasure.width(" ", type), centered: centered) {
                ForEach(Array(WGDotFoldRules.segments(text).enumerated()), id: \.offset) { _, seg in
                    segment(seg)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label ?? text)
            original.lineLimit(fallbackLineLimit)
        }
    }
}

/// 一句灰（或别的颜色）的小字，按上面的规矩折。
struct WGDotFold: View {
    let text: String
    let type: STType
    let color: Color
    var centered = false
    var fallbackLineLimit: Int?

    init(_ text: String, _ type: STType, color: Color, centered: Bool = false, fallbackLineLimit: Int? = nil) {
        self.text = text; self.type = type; self.color = color; self.centered = centered; self.fallbackLineLimit = fallbackLineLimit
    }

    var body: some View {
        WGDotFoldCore(text, type: type, centered: centered, fallbackLineLimit: fallbackLineLimit,
                      original: STText(text, type, color: color)) { (seg: String) -> STText in
            STText(seg, type, color: color)
        }
    }
}

/// 小字几档候选（从长到短）都按「 · 」折：每一档先试「一行」、再试「每一段一行放得下的折法」，第一个放得下的用；
/// 都放不下取最后一档、退回系统自己折（`fallbackLineLimit` 行封顶）。第一档的两支就是 `WGDotFold` 的前两支（放得下时一个像素不变）。
/// 位数多时（宽三）：后几档是去掉币种符号、只留前半句。
struct WGDotFoldChain: View {
    let texts: [String]
    let type: STType
    let color: Color
    var fallbackLineLimit: Int?

    private struct Step: Hashable { var index: Int; var fold: Bool }

    /// 一整句一行（或系统自己折）：后面几档（去符号 / 只留前半句）读屏念第一档那句（宽四）。
    @ViewBuilder private func plain(_ i: Int) -> some View {
        if i > 0 && texts[i] != texts[0] {
            STText(texts[i], type, color: color).accessibilityLabel(Text(verbatim: texts[0]))
        } else {
            STText(texts[i], type, color: color)
        }
    }
    private var steps: [Step] { texts.indices.flatMap { (i: Int) -> [Step] in [Step(index: i, fold: false), Step(index: i, fold: true)] } }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(steps, id: \.self) { (step: Step) in
                if step.fold {
                    WGDotFoldLayout(space: STMeasure.width(" ", type)) {
                        ForEach(Array(WGDotFoldRules.segments(texts[step.index]).enumerated()), id: \.offset) { _, seg in
                            STText(seg, type, color: color)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(texts[0])
                } else {
                    plain(step.index).fixedSize(horizontal: true, vertical: false)
                }
            }
            plain(texts.count - 1).lineLimit(fallbackLineLimit)
        }
    }
}

// MARK: - 放不下就换一档（替代 minimumScaleFactor）

/// 同一句话的几档候选（从长到短），第一档放得下的整句画；都放不下用最后一档并裁掉尾巴（CSS overflow: hidden，不出省略号）。
struct WGFitLine: View {
    let texts: [String]
    let type: STType
    let color: Color
    var alignment: Alignment = .leading

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Array(texts.enumerated()), id: \.offset) { i, t in
                if i == texts.count - 1 {
                    STText(t, type, color: color).lineLimit(1).stClipLine(alignment: alignment)
                } else {
                    STText(t, type, color: color).lineLimit(1).fixedSize()
                }
            }
        }
    }
}

/// 一句话放不下就换小一号字（几档字样从大到小）。
/// ⚠️ 不用 `minimumScaleFactor`：它和 stType 的定行高（`.lineHeight(.exact)` + 基线 offset）一起用，
///    模拟器实测会把放得下的字也缩掉（钱庄柜台的 £3,404 缩成 0.6 倍）、或者把大数往左挪出边距（今天的 £49.50）。
struct WGFitText: View {
    let text: String
    let types: [STType]
    let color: Color
    var alignment: Alignment = .leading

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Array(types.enumerated()), id: \.offset) { i, t in
                if i == types.count - 1 {
                    STText(text, t, color: color).lineLimit(1).stClipLine(alignment: alignment)
                } else {
                    STText(text, t, color: color).lineLimit(1).fixedSize()
                }
            }
        }
    }
}

/// 一句话的几档「字 + 字样」（从好到差）：第一档放得下的整句画，都放不下用最后一档并裁掉尾巴。
/// 位数多时（宽三）：先照原来的几档字号（带币种符号），都放不下再去掉符号、一档档缩；`WGVariants.amount` 排这个次序。
struct WGFitVariantText: View {
    let variants: [WGVariants.Variant]
    let color: Color
    var alignment: Alignment = .leading

    /// 读屏念的整句 = 第一档（最长、带币种的那句）。位数多时画出来的是去符号 / 只留前半句的短说法，读屏不跟着变短（宽四）。
    static func readLabel(_ variants: [WGVariants.Variant]) -> String { variants.first?.text ?? "" }

    var body: some View {
        let label = Self.readLabel(variants)
        ViewThatFits(in: .horizontal) {
            ForEach(Array(variants.enumerated()), id: \.offset) { i, v in
                if i == variants.count - 1 {
                    tier(v, label: label, i: i).lineLimit(1).stClipLine(alignment: alignment).padding(.horizontal, -v.bleed)
                } else {
                    tier(v, label: label, i: i).lineLimit(1).fixedSize().padding(.horizontal, -v.bleed)
                }
            }
        }
    }

    /// 第一档就是原来的样子（读屏标签也和原来一样：画出来的字）；后面各档念第一档那句。
    @ViewBuilder private func tier(_ v: WGVariants.Variant, label: String, i: Int) -> some View {
        if i > 0 && v.text != label {
            STText(v.text, v.type, color: color).accessibilityLabel(Text(verbatim: label))
        } else {
            STText(v.text, v.type, color: color)
        }
    }
}

enum WGVariants {
    /// `bleed` = 左右各可以压到外面的点数（负的 padding，招牌下的金额压进招牌的内边距，宽三）；带符号的各档恒为 0（和原来一样）。
    struct Variant { var text: String; var type: STType; var bleed: CGFloat = 0 }

    /// 钱数的几档：带符号的各档字号（和原来逐档一样）→ 去掉符号的各档字号（可以再多几档更小的字、可以左右压出去一点）。
    /// 没有符号可去（固定账单那种纯数）就只有前一半。
    static func amount(_ text: String, bare: String, types: [STType], bareBleed: CGFloat = 0, bareExtra: [STType] = []) -> [Variant] {
        let withSymbol = types.map { Variant(text: text, type: $0) }
        guard bare != text else { return withSymbol }
        return withSymbol + (types + bareExtra).map { Variant(text: bare, type: $0, bleed: bareBleed) }
    }
}

extension View {
    /// 小组件根：内容按自己的高度从上往下排（CSS 块级流），比小组件高就从底边裁掉（系统切 / 画廊切），
    /// ⛔ 不压缩、不居中 —— `frame(minHeight: 0…)` 让外框永远等于小组件的大小、内容贴顶。
    /// `bottomKeep`：给 `WGHeightTiers` 判「放不放得下」用的底边余量（比 `padV` 小：英镑版放得下的那一档本来就压着底边的内边距，见 `WG.keepBottom`）。
    /// 内容的排法和位置与不带它时一样（内容贴顶），只是整块「想要的高度」少算了底下那一截。
    func wgRoot(bottomKeep: CGFloat = WG.padV) -> some View {
        self
            .multilineTextAlignment(.leading)   // 画廊里外面包了 Link，Link 的标签默认把多行字居中
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, WG.padV)
            .padding(.bottom, bottomKeep)
            .padding(.horizontal, WG.padH)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// 最小那档小号小组件（148 高，iPhone SE 那一档）放不下时按「放不下时的先后」往下走一档（补一）：
/// `content(level)` 从 0（= 158 那档的原样）排到 `levels - 1`（最省高），按小组件真实的高度挑第一档放得下的（`ViewThatFits(in: .vertical)`）；
/// 都放不下取最后一档。放得下的尺寸（158 及以上的英镑版）第 0 档就过，样子一个像素不变；读屏每一档念同一句（调用方各档给同样的读屏标签）。
struct WGHeightTiers<Content: View>: View {
    let levels: Int
    @ViewBuilder let content: (Int) -> Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            ForEach(0..<levels, id: \.self) { (level: Int) in
                content(level).wgRoot(bottomKeep: WG.keepBottom)
            }
        }
    }
}

// MARK: - .lampdot

/// `.wg .lampdot { 12×12; lime; box-shadow: 0 0 10px rgba(216,255,42,.9) }`、`.off { #3A3A40; 无光 }`；锁屏圆里 14×14（.lw.circ .lampdot）。
struct WGLampDot: View {
    var lit: Bool
    var side: CGFloat = 12
    /// 锁屏上的「灭」：画成 2px 的空框（稿图没画灭的锁屏灯；#3A3A40 实心在 14% 白的底上几乎看不见，71 实拍）。
    var outlineWhenOff: Bool = false
    var body: some View {
        if !lit && outlineWhenOff {
            Rectangle()
                .strokeBorder(WG.dimInk, lineWidth: 2)
                .frame(width: side, height: side)
        } else {
            Rectangle()
                .fill(lit ? ST.Color.lime : WG.line)
                .frame(width: side, height: side)
                .shadow(color: lit ? ST.Color.lime.opacity(0.9) : .clear, radius: 5)   // CSS blur 10 ≈ 2σ（同 stGlow）
        }
    }
}

// MARK: - .marks（12px 的章方块 + 下一个的虚框）

/// `.wg .marks i { 12×12 }  ::after { left 3; top 2; 6×6; border 0 0 2px 2px; rotate(-45deg) translate(1px,-2px) }`
struct WGMarkBox: View {
    var body: some View {
        ZStack {
            Rectangle().fill(ST.Color.lime)
            WGCheckShape()
                .stroke(ST.Color.black, style: StrokeStyle(lineWidth: 2, lineCap: .butt, lineJoin: .miter))
                .frame(width: 6, height: 6)
                .offset(x: 1, y: -2)
                .rotationEffect(.degrees(-45))
                .frame(width: 6, height: 6)
                .position(x: 6, y: 5)       // ::after 盒子 (3…9, 2…8) 的中心
        }
        .frame(width: 12, height: 12)
    }
}

/// 6×6 盒子的左边 + 下边（2px 边的中线离盒边 1px）。
struct WGCheckShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + 1, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + 1, y: r.maxY - 1))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - 1))
        return p
    }
}

/// 今天的章（一行最多 7 个，小号宽 132pt 放得下 7 个 + 虚框：7 × 17 + 12 = 131）；不到 7 个时后面跟一个虚框（.marks i.next）。
struct WGMarks: View {
    var n: Int
    static let maxShown = 7
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<min(max(0, n), Self.maxShown), id: \.self) { _ in WGMarkBox() }
            if n < Self.maxShown {
                Color.clear.frame(width: 12, height: 12).stDashedBorder(2, WG.nextMark)
            }
        }
    }
}

// MARK: - .wg .big / .av（记一笔）

/// `.wg .big { height 44; lime; black; gap 8; font 900 14px/1; .1em; clip-path 右上切 10 }`，svg 16×16 stroke 2.6。
struct WGBigButton: View {
    let title: String
    var body: some View {
        HStack(spacing: 8) {
            STIcon("mic", size: 16, strokeWidth: 2.6)
            STText(title, .sans(.black, 14, lh: 1, em: 0.1))
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(ST.Color.black)
        .frame(maxWidth: .infinity)
        .frame(height: 44)
        .background(ST.Color.lime)
        .stCutCorner(10)
    }
}

/// `.wg .av { 26×26; lime; black; Anton 14px }`：掌柜头像「掌 / K」。
struct WGAvatar: View {
    let text: String
    var body: some View {
        STText(text, .display(14, lh: 1), color: ST.Color.black)
            .frame(width: 26, height: 26)
            .background(ST.Color.lime)
    }
}

// MARK: - .wshop（小招牌）

/// `.wshop { flex 1; #1A1A1E; border 2px #3A3A40; padding 6px 2px 5px; column; center; gap 3 }`
/// `.ic { 20×20; #F4F3EE 底 #0C0C0E 字 }` svg 13 stroke 2.6；`b { 900 9px/1; .08em }`（英文 7.5px .02em）；`span { Anton 10px; #BDBDB5 }`
/// `.lit { 边 lime; .ic 底 lime; span #F4F3EE }`、`.dim { 虚线边; .ic #3A3A40 底 #8A8A90 字 }`
struct WGShopTile: View {
    let icon: String
    let name: String
    let amount: String
    /// 不带币种符号的数（位数多、带符号放不下 7 号时的退路，宽三）；nil / 和 `amount` 一样 = 没有退路。
    var bareAmount: String? = nil
    /// 题 596 D：这一排「一起换短数」时下面印的短数（「1358万」「1.46M」，不带币种）；读屏仍念 `amount`（带币种整句）。nil = 这一块没有短数这条路（「进店」那句）。
    var shortAmount: String? = nil
    /// 整排的判法（`WGShopRow.rowNeeds`）：每块招牌都拿同一份，所以各块各自判出来的是同一档（招牌一样宽）。nil = 照旧各块自己挑档。
    var needs: WGShopRow.Needs? = nil
    var lit: Bool
    var dim: Bool
    let english: Bool

    /// 店名的几档字（从大到小，放不下才往下走）。
    static func nameTypes(english: Bool) -> [STType] {
        english
            ? [.sans(.black, 7.5, lh: 1, em: 0.02), .sans(.black, 6.5, lh: 1), .sans(.black, 5.5, lh: 1), .sans(.black, 5, lh: 1, em: -0.02)]
            : [.sans(.black, 9, lh: 1, em: 0.08), .sans(.black, 7.5, lh: 1), .sans(.black, 6.5, lh: 1)]
    }

    var body: some View {
        VStack(spacing: 3) {
            STIcon(icon, size: 13, strokeWidth: 2.6)
                .foregroundStyle(dim && !lit ? WG.dimInk : ST.Color.black)
                .frame(width: 20, height: 20)
                .background(lit ? ST.Color.lime : (dim ? WG.line : ST.Color.white))
            // 英文最后多一档 5 号、字距收 0.02em（`nameTypes`）：只有最窄那档（中号 321 宽）的「Shopping」5.5 号也比招牌里看得见的宽（量 26.65 > 23.8）、
            // 左右各被边框盖掉约 1.4 点（S 缺一截、g 缺一截）才会走到这一档；别的名字、别的尺寸都在前三档里放得下，一个像素没动。
            WGFitText(text: name, types: Self.nameTypes(english: english),
                      color: WG.ink, alignment: .center)
                .padding(.horizontal, -3)   // 店名可以压进 2px 的 padding 和半条边（CSS 里 b 本来就会溢出 .wshop 的内容区）
            amountView
        }
        // border-box：边 2 + padding 6 / 2 / 5
        .padding(.top, 8)
        .padding(.bottom, 7)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .background(WG.tile)
        .overlay { border }
    }

    @ViewBuilder private var amountView: some View {
        if let short = shortAmount, let needs {
            // 题 596 D：整排一起判，每块招牌一样宽、拿的是同一份 `needs`，所以整排落在同一档：
            // ① 每块都放得下带符号的 7 号 → 原样（各块自己挑 10 / 8.5 / 7 号，和原来一样）；
            // ② 有一块带符号放不下、但每块去符号的 10 号（不压进边距）放得下 → 整排去符号写全数，10 号（同一排不许有的带币种有的不带）；
            // ③ 有一块去符号的 10 号不压边距也放不下 → 整排短数，字号整排一个（`WGShopRow.shortSizes`，不走 6 号）；
            //    整排里有一块盒子居中会让墨迹碰框，就从老规矩那一档起往下找小半号（题 603，`WGShopRow.shortTierNeed`）。
            // 每一档给一个「理想宽」让 `ViewThatFits` 比（比的宽不小于图标的宽 20，见下面 `minTileWidth`）（招牌内边距 4 + 4 不算在里面）。
            ViewThatFits(in: .horizontal) {
                fullAmount.frame(idealWidth: needs.sym - 2 * WGShopRow.tilePad)
                // 去符号写全数 / 短数那几档：判的宽不小于图标的宽（招牌不能比图标窄。一排挤不下时各块拿到的提议宽一块比一块小，
                // 实量中号 321 宽：19.8 / 19.75 / 19.67 / 19.5 / 19.0，各块各判，最后一块就落进更小的一档、整块矮一截），各块判的是同一个数
                ViewThatFits(in: .horizontal) {
                    bareRow.frame(idealWidth: needs.full - 2 * WGShopRow.tilePad)
                    ForEach(Array(WGShopRow.shortSizes.enumerated()), id: \.offset) { (i: Int, size: CGFloat) in
                        if i == WGShopRow.shortSizes.count - 1 {
                            shortView(short, size: size)
                        } else {
                            shortView(short, size: size).frame(idealWidth: needs.short[i] - 2 * WGShopRow.tilePad)
                        }
                    }
                }
                .frame(minWidth: WGShopRow.minTileWidth - 2 * WGShopRow.tilePad)
            }
        } else {
            fullAmount
        }
    }

    /// 带符号的 10 / 8.5 / 7 号（一个像素不变，英镑就是这一档）。位数多时整排的判法在 `WGShopRow.plan`，这一档只在每块都放得下带符号 7 号时才会被选中。
    private var fullAmount: some View {
        WGFitVariantText(variants: WGVariants.amount(amount, bare: bareAmount ?? amount,
                                                     types: [.display(10, lh: 1), .display(8.5, lh: 1), .display(7, lh: 1)],
                                                     bareBleed: WGShopRow.bleed),
                         color: lit ? WG.ink : WG.ink2, alignment: .center).privacySensitive()
    }

    /// 整排去符号的全数，只有 10 号、不压进边距（题 600 B：`fullNeed` 判的就是这一档；放不下就是整排短数，不会走到更小的字号）。
    /// 读屏念带币种的整句：`WGFitVariantText` 第一档不是它，所以这里自己设。
    private var bareRow: some View {
        let text = bareAmount ?? amount
        return WGFitVariantText(variants: [WGVariants.Variant(text: text, type: .display(10, lh: 1))],
                         color: lit ? WG.ink : WG.ink2, alignment: .center).privacySensitive()
            .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: amount))
    }

    /// 短数：整排同一个字号；可以压进招牌的 padding（左右各 3，同去符号那几档）；读屏念带币种的整句。
    private func shortView(_ text: String, size: CGFloat) -> some View {
        WGFitVariantText(variants: [WGVariants.Variant(text: text, type: .display(size, lh: 1), bleed: WGShopRow.bleed)],
                         color: lit ? WG.ink : WG.ink2, alignment: .center).privacySensitive()
            .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: amount))
    }

    @ViewBuilder private var border: some View {
        if lit {
            Rectangle().strokeBorder(ST.Color.lime, lineWidth: 2)
        } else if dim {
            STDashedRect(lineWidth: 2).fill(WG.line)
        } else {
            Rectangle().strokeBorder(WG.line, lineWidth: 2)
        }
    }
}

/// 题 596 D 的短数写法（只给小组件店牌用，所有者批的写法）。
/// 中文：不小于 100万写整数万（「1358万」），1万到 100万留一位小数（「8.4万」，去掉末尾 .0），不到 1万写全数；
/// 英文：K / M / B、三位有效数字、四舍五入、去掉末尾 0（`1.46M`、`13.6M`、`452K`），不到 1,000 写全数。
/// 不带币种符号；0 写 `0`；负数留负号（「−」同 `StreetWidgetMoney`）。
enum WGShortNumber {
    static func text(_ v: Double, english: Bool) -> String {
        let x = abs(v).rounded()
        let sign = (v < 0 && x != 0) ? "−" : ""
        return sign + (english ? englishBody(x) : chineseBody(x))
    }

    private static func englishBody(_ x: Double) -> String {
        let units: [(Double, String)] = [(1e9, "B"), (1e6, "M"), (1e3, "K")]
        for (i, u) in units.enumerated() where x >= u.0 {
            var unit = u
            var r = sig3(x / u.0)
            if r >= 1000, i > 0 { unit = units[i - 1]; r = sig3(x / unit.0) }   // 999,600 → 1M，不是 1000K
            return trim(r) + unit.1
        }
        return StreetWidgetMoney.plain(x)
    }

    private static func chineseBody(_ x: Double) -> String {
        if x >= 1_000_000 { return "\(Int((x / 10_000).rounded()))万" }
        if x >= 10_000 {
            let r = (x / 1_000).rounded() / 10
            return (r >= 100 ? "\(Int(r))" : trim(r)) + "万"   // 999,960 → 「100万」，不是「100.0万」
        }
        return StreetWidgetMoney.plain(x)
    }

    /// 三位有效数字（四舍五入）。
    private static func sig3(_ v: Double) -> Double {
        let d = v >= 100 ? 1.0 : (v >= 10 ? 10.0 : 100.0)
        return (v * d).rounded() / d
    }

    private static func trim(_ v: Double) -> String {
        var t = String(format: "%.2f", v)
        while t.hasSuffix("0") { t.removeLast() }
        if t.hasSuffix(".") { t.removeLast() }
        return t
    }
}

/// `.wshops { flex; gap 6 }`：一排小招牌，各自点进那家店（`link` 给出每家的深链）。
/// 题 596 D（所有者批的规矩）+ 题 600 B（门槛）：先看每块带符号的 7 号放不放得下（放得下 = 英镑那样，各块自己挑 10 / 8.5 / 7 号，和原来一样）；
/// 放不下，再看每块去符号的**全数 10 号、不压进招牌边距**放不放得下（放得下 = 整排 10 号写全数）；
/// **只要有一块在 10 号不压边距的条件下写不下全数，这一排一起换短数**（「1358万」「1.46M」，不带币种），字号整排一样（10 → 8.5 → 7），不走 6 号。
/// 短数 7 号整排还放不下 ⇒ `Plan.clipped`（照样 7 号、裁尾巴；真遇到要回报所有者，不自己想办法）。
struct WGShopRow: View {
    let shops: [StreetWidgetSnapshot.ShopMini]
    let currency: String
    let lang: String
    /// nil = 招牌下面印金额；否则印这句（「记一笔」里是「进店」）。
    var caption: String?
    let link: (StreetWidgetSnapshot.ShopMini) -> URL

    /// 金额可以压进招牌内边距的点数（左右各，去符号和短数那几档）。
    static let bleed: CGFloat = 3
    /// 招牌：内边距左右各 4（`WGShopTile`）、招牌之间 6。
    static let tilePad: CGFloat = 4, gap: CGFloat = 6

    /// 这一排印什么：写全数（带符号，各块自己挑档）· 整排去符号写全数 10 号 · 整排短数 10 / 8.5 / 7 号 · 短数 7 号也放不下（裁）。
    enum Plan: Equatable {
        /// 每块都带符号放得下 7 号：各块自己挑 10 / 8.5 / 7 号（原样）。
        case full
        /// 有一块带符号放不下、每块去符号的 10 号（不压边距）放得下：整排去符号写全数，10 号。
        case bare
        case short(CGFloat)
        case clipped
    }

    /// 短数的字号，从大到小，整排一个。老规矩是 10 / 8.5 / 7；题 603 起放不下「不碰框」时在中间加细档 9.5 / 9 / 8 / 7.5（只在老规矩选中的那一档碰框时才用，见 `shortTierNeed`）。
    static let shortSizes: [CGFloat] = [10, 9.5, 9, 8.5, 8, 7.5, 7]

    /// 墨迹离框内沿（招牌边往里 `borderWidth`）至少多少点才算不碰框：0.5 点是 2 倍屏的一个像素，再留 0.25 给像素取整（题 603）。
    static let inkGap: CGFloat = 0.75
    /// 细档（9.5 / 9 / 8 / 7.5）让得更开：3 倍屏上 0.75 的算数实量会少约 0.4，肉眼还是贴着，所以细档按 1.0 判（老三档照旧 0.75，一个像素不动）。
    static let fineInkGap: CGFloat = 1.0
    static let borderWidth: CGFloat = 2

    /// 短数的量字余量（点）：量字（CoreText）和真画出来（SwiftUI）差一点点，量得刚好放得下的实拍里会被裁（英文 321 宽中号 10 号的 `3.08M` 贴着框）。
    /// 英文留 2 点（一个像素没动）。中文「万」是后备字体，8d1ee392 时「1358 万」（带空）实拍被裁，当时中文也留了 2 点；
    /// 题 596 D 的题图是「1358万」（没有空）、中号 338 宽整排 10 号：去掉空以后同一个 338 档实拍里左右各还剩约 1.3 点，所以中文留 1 点（量字 30.13 + 1 ≤ 招牌 31.2 → 10 号）。
    static func shortSlack(english: Bool) -> CGFloat { english ? 2 : 1 }

    /// 一块招牌里放得下这串字（某个字号、可以各压出去 `bleed`）所要的招牌宽：字宽 − 2 × bleed + 2 × padding。
    static func tileNeed(_ text: String, size: CGFloat, bleed: CGFloat = WGShopRow.bleed) -> CGFloat {
        STMeasure.width(text, .display(size, lh: 1)) - 2 * bleed + 2 * tilePad
    }

    /// 每块都写带符号的 7 号（不压边）所要的招牌宽 = 最宽那块的。
    static func symbolNeed(_ shops: [StreetWidgetSnapshot.ShopMini], currency: String) -> CGFloat {
        shops.map { tileNeed(StreetWidgetCopy.shopAmount($0, currency: currency), size: 7, bleed: 0) }.max() ?? 0
    }

    /// 每块都写全数（去符号、10 号、**不压进招牌边距**）所要的招牌宽 = 最宽那块的。
    /// 题 600 B：只要有一块在 10 号不压边距的条件下写不下全数，整排换短数；所以写全数的那一排永远是 10 号（不缩到 8.5 / 7、不压边）。
    static func fullNeed(_ shops: [StreetWidgetSnapshot.ShopMini]) -> CGFloat {
        shops.map { tileNeed(StreetWidgetMoney.plain($0.monthTotal), size: 10, bleed: 0) }.max() ?? 0
    }

    /// 整排短数在某个字号下所要的招牌宽。
    static func shortNeed(_ shops: [StreetWidgetSnapshot.ShopMini], english: Bool, size: CGFloat) -> CGFloat {
        (shops.map { tileNeed(WGShortNumber.text($0.monthTotal, english: english), size: size) }.max() ?? 0) + shortSlack(english: english)
    }

    /// 老规矩的三档（10 / 8.5 / 7）里，这个字号属于哪一档：10 / 9.5 / 9 → 10；8.5 / 8 / 7.5 → 8.5；7 → 7。
    static func oldLadderSize(_ size: CGFloat) -> CGFloat { size >= 9 ? 10 : (size >= 7.5 ? 8.5 : 7) }

    /// 盒子居中摆时，墨迹碰不碰框所要的招牌宽（最宽那块的）：A + 4 + 2g − 2 × min(L, R)
    ///（A 量字盒宽、L / R 墨迹左右侧边距，都按这个字号量）。「4」「2」「7」开头的数左边几乎没有侧边距，所以比 `shortNeed` 的余量更紧。
    static func inkGap(for size: CGFloat) -> CGFloat { size == 10 || size == 8.5 || size == 7 ? inkGap : fineInkGap }

    static func inkNeed(_ shops: [StreetWidgetSnapshot.ShopMini], english: Bool, size: CGFloat) -> CGFloat {
        let t = STType.display(size, lh: 1)
        return shops.map { (m: StreetWidgetSnapshot.ShopMini) -> CGFloat in
            let text = WGShortNumber.text(m.monthTotal, english: english)
            let ink = STMeasure.inkInsets(text, t)
            return STMeasure.width(text, t) + 2 * borderWidth + 2 * inkGap(for: size) - 2 * min(ink.left, ink.right)
        }.max() ?? 0
    }

    /// 整排短数在某个字号下所要的招牌宽：老规矩那一档的 `shortNeed`（9.5 / 9 带着 10 号的、8 / 7.5 带着 8.5 号的，所以细档只在老规矩选中那一档碰框时才轮到）和不碰框的 `inkNeed` 取大。
    static func shortTierNeed(_ shops: [StreetWidgetSnapshot.ShopMini], english: Bool, size: CGFloat) -> CGFloat {
        max(shortNeed(shops, english: english, size: oldLadderSize(size)), inkNeed(shops, english: english, size: size))
    }

    /// 一块招牌有多宽（= 这排的宽扣掉招牌之间的空隙，平分）。
    static func tileWidth(rowWidth: CGFloat, count: Int) -> CGFloat {
        count == 0 ? rowWidth : (rowWidth - gap * CGFloat(count - 1)) / CGFloat(count)
    }

    /// 招牌不能比图标（20）加两边内边距更窄：一排挤不下时招牌仍占这么宽（整排多出一点，各块拿到的提议宽一块比一块小）。
    static let minTileWidth: CGFloat = 20 + 2 * tilePad

    /// 纯函数：按这排的宽挑 `Plan`（和每块招牌 `WGShopTile.amountView` 里 `ViewThatFits` 的判法同一套数）。
    /// 带符号那一档（`.full`）照旧比招牌的宽；去符号写全数 / 短数那几档比的宽不小于 `minTileWidth`（见 `WGShopTile.amountView`）。
    static func plan(shops: [StreetWidgetSnapshot.ShopMini], currency: String, english: Bool, rowWidth: CGFloat) -> Plan {
        let w = tileWidth(rowWidth: rowWidth, count: shops.count)
        if symbolNeed(shops, currency: currency) <= w { return .full }
        let w2 = max(w, minTileWidth)
        if fullNeed(shops) <= w2 { return .bare }
        for size in shortSizes where shortTierNeed(shops, english: english, size: size) <= w2 { return .short(size) }
        return .clipped
    }

    /// 整排的判法：带符号 7 号 / 去符号 7 号所要的招牌宽，和整排短数在 10 / 8.5 / 7 号下所要的招牌宽（都是最宽那块的）。
    struct Needs: Equatable { var sym: CGFloat; var full: CGFloat; var short: [CGFloat] }

    static func rowNeeds(_ shops: [StreetWidgetSnapshot.ShopMini], currency: String, english: Bool) -> Needs {
        Needs(sym: symbolNeed(shops, currency: currency), full: fullNeed(shops), short: shortSizes.map { shortTierNeed(shops, english: english, size: $0) })
    }

    var body: some View {
        let en = StreetWidgetCopy.isEnglish(lang)
        // 「进店」那一排没有金额，不走短数；金额那几排：每块招牌自己按同一份 `needs` 判（见 `WGShopTile.amountView`），行本身的排法一个像素没动
        let needs: Needs? = caption == nil ? Self.rowNeeds(shops, currency: currency, english: en) : nil
        HStack(alignment: .top, spacing: Self.gap) {
            ForEach(shops) { m in
                Link(destination: link(m)) {
                    WGShopTile(icon: m.iconName, name: StreetWidgetCopy.shopName(m, lang),
                               amount: caption ?? StreetWidgetCopy.shopAmount(m, currency: currency),
                               bareAmount: caption == nil ? StreetWidgetMoney.plain(m.monthTotal) : nil,
                               shortAmount: caption == nil ? WGShortNumber.text(m.monthTotal, english: en) : nil, needs: needs,
                               lit: m.lit, dim: m.dim, english: en)
                }
            }
        }
    }
}

// MARK: - .pwrm（电力迷你条）

/// `.wg .pwrm .segs { height 8; gap 2 }`（20 格，`.pwr.low` 亮的格变橙）+ `.cap { space-between; 400 9px/1.6 mono; #BDBDB5; margin-top 4 }`、`b { #F4F3EE }`。
/// 放不下（英文）就退一档：右边那句去掉节奏词；再放不下就各自裁掉尾巴（CSS 没写 overflow，但宁可裁也不出框）。
struct WGPowerMini: View {
    let power: StreetWidgetSnapshot.Power
    let currency: String
    let lang: String

    var body: some View {
        let pairs = Self.pairs(power: power, currency: currency, lang: lang)
        let full = pairs[0]
        // 前两档就是原来的两档（读屏念画出来的句子，一个字不变）；后面几档是位数多时才会走到的（宽四）：读屏念带币种的完整一句
        let smaller: [STType] = [.mono(8, lh: 1.6), .mono(7, lh: 1.6)]
        // 最后一档的字放不下先缩字号（8 → 7），再不行才各自裁尾巴：要紧的状态（「用完了」）不能被裁掉
        let tiers: [Tier] = pairs.enumerated().map { (i: Int, p: (left: StreetWidgetCopy.Cap, right: StreetWidgetCopy.Cap)) -> Tier in
            Tier(left: p.left, right: p.right, readsFull: i >= 2, type: WGCapText.type)
        } + smaller.map { (t: STType) -> Tier in Tier(left: pairs[pairs.count - 1].left, right: pairs[pairs.count - 1].right, readsFull: true, type: t) }
        VStack(spacing: 4) {
            STSegments(on: power.segmentsOn, total: 20, height: 8, gap: 2,
                       onColor: power.state == "low" ? ST.Color.orange : ST.Color.lime, offColor: WG.segOff)
            ViewThatFits(in: .horizontal) {
                // 一个 ForEach 排完所有档（两个 ForEach 的下标都从 0 起，放进同一个 `ViewThatFits` 会撞）
                ForEach(Array(tiers.enumerated()), id: \.offset) { _, t in
                    capRow(t.left, t.right, full: t.readsFull ? full : nil, type: t.type)
                }
                HStack(spacing: 8) {
                    WGCapText(cap: pairs[pairs.count - 1].left, label: full.left.text, type: smaller[1]).stClipLine()
                    WGCapText(cap: pairs[pairs.count - 1].right, label: full.right.text, type: smaller[1]).stClipLine(alignment: .trailing)
                }
            }
        }
    }

    private struct Tier { var left: StreetWidgetCopy.Cap; var right: StreetWidgetCopy.Cap; var readsFull: Bool; var type: STType }

    /// 左右两句往下退的几档（从长到短）：原样（带节奏词）→ 去掉节奏词 → 去掉币种符号 → 左边只写「剩多少」（去掉「/ 总额」）→ 右边也只写前半句。
    /// 前两档就是原来的两档（放得下的样子一个像素不变）；后几档是位数多时才会走到的（宽三）。
    /// 宽四：「用完了」是要紧的状态，右边只留前半句时它跟着「还有 6 天」一起留下（「还有 6 天 · 用完了」，去掉后面的「多出 £62」）。
    static func pairs(power: StreetWidgetSnapshot.Power, currency: String, lang: String) -> [(left: StreetWidgetCopy.Cap, right: StreetWidgetCopy.Cap)] {
        let left = StreetWidgetCopy.powerLeft(power, currency: currency, lang: lang)
        let rightFull = StreetWidgetCopy.powerRight(power, currency: currency, lang: lang, withPace: true)
        let right = StreetWidgetCopy.powerRight(power, currency: currency, lang: lang, withPace: false)
        func strip(_ c: StreetWidgetCopy.Cap) -> StreetWidgetCopy.Cap {
            StreetWidgetCopy.Cap(text: StreetWidgetMoney.stripSymbol(c.text, currency), bold: c.bold.map { StreetWidgetMoney.stripSymbol($0, currency) })
        }
        func head(_ c: StreetWidgetCopy.Cap, _ sep: String, keep: Int = 1) -> StreetWidgetCopy.Cap {
            StreetWidgetCopy.Cap(text: c.text.components(separatedBy: sep).prefix(keep).joined(separator: sep), bold: c.bold)
        }
        var out: [(left: StreetWidgetCopy.Cap, right: StreetWidgetCopy.Cap)] = [(left, rightFull), (left, right)]
        if strip(left) != left || strip(right) != right { out.append((strip(left), strip(right))) }
        out.append((head(strip(left), " / "), strip(right)))
        out.append((head(strip(left), " / "), head(strip(right), " · ", keep: power.state == "out" ? 2 : 1)))
        return out
    }

    /// `full` = 读屏念的整句（nil = 念画出来的原句）。
    private func capRow(_ l: StreetWidgetCopy.Cap, _ r: StreetWidgetCopy.Cap,
                        full: (left: StreetWidgetCopy.Cap, right: StreetWidgetCopy.Cap)?, type: STType = WGCapText.type) -> some View {
        HStack(spacing: 8) {
            WGCapText(cap: l, label: full?.left.text, type: type).fixedSize()
            Spacer(minLength: 0)
            WGCapText(cap: r, label: full?.right.text, type: type).fixedSize()
        }
    }
}

/// 一句 cap：灰字，`bold` 那一段提亮（.cap b）。`wraps` = 放不下就在自己那段里折行（本月已花的 cap，见 `WGSpaceBetween`）。
/// `label` = 读屏念的整句（位数多时画出来的是去掉币种符号 / 只留前半句的短说法，读屏仍念带币种的完整一句，宽四）；nil = 念画出来的原句。
struct WGCapText: View {
    let cap: StreetWidgetCopy.Cap
    var wraps: Bool = false
    var label: String? = nil
    var type: STType = WGCapText.type
    static let type = STType.mono(9, lh: 1.6)

    var body: some View {
        if wraps {
            // 507：放得下 = 原来那个 Text；放不下只在「 · 」处折（`.cap b` 提亮的那段照样提亮）
            WGDotFoldCore(cap.text, type: type, label: label, original: styled(Self.text(cap))) { seg in
                styled(Self.text(StreetWidgetCopy.Cap(text: seg, bold: cap.bold)))
            }
        } else {
            styled(Self.text(cap)).lineLimit(1)
        }
    }

    @ViewBuilder private func styled(_ t: Text) -> some View {
        let base = t.stType(type)
            .privacySensitive()   // 电力剩 £318 之类带钱数：锁屏「锁定时隐藏」打码（1.0 的规矩，金额一律挂；K3 发现 v7 一处没挂，总控 11-09 补）
        if label != nil || cap.text.stGlued != cap.text {
            base.accessibilityLabel(Text(verbatim: label ?? cap.text))
        } else {
            base
        }
    }

    static func text(_ cap: StreetWidgetCopy.Cap) -> Text {
        // 画出来的字里「VND 11,137,000」的空格换成不换行空格（宽四）；读屏标签由调用方设回原句
        guard let b = cap.bold, let r = cap.text.range(of: b) else {
            return Text(verbatim: cap.text.stGlued).foregroundStyle(WG.ink2)
        }
        // Text + Text 在 iOS 26 起弃用（SDK 原话：用 Text 的字符串插值），照新写法拼
        let head = Text(verbatim: String(cap.text[..<r.lowerBound]).stGlued).foregroundStyle(WG.ink2)
        let mid = Text(verbatim: b.stGlued).foregroundStyle(WG.ink)
        let tail = Text(verbatim: String(cap.text[r.upperBound...]).stGlued).foregroundStyle(WG.ink2)
        return Text("\(head)\(mid)\(tail)")
    }
}

// MARK: - .wg.month .pwrm（本月已花的电力，R1）

/// `.wg.month .pwrm { margin-top 10 }`、`.wg.month .pwrm .segs { height 8; gap 2; margin-top 0 }`（kit.css 853–854，
/// 20 格，`.pwr.low` 亮的格变橙）+ `.cap`（同上：400 9px/1.6 mono #BDBDB5、margin-top 4、b 提亮）。
/// cap 是左「电力剩 £318」右「还有 6 天」两段；英文 132pt 放不下一行，照 CSS flex 在各自那段里折行（png-en 69：
/// 「Power left / £318」「6 days / left」），⛔ 不缩字、不裁。
struct WGMonthPower: View {
    let power: StreetWidgetSnapshot.Power
    let currency: String
    let lang: String
    /// 英镑版这一块占几行（小号：中文 1 行、英文 2 行；中号：中英都 1 行）：位数多时不许比它多占行，超了就往下一档（宽四）。
    var maxLines: Int = 1
    /// 补一：≥ 1 = 148 高放不下时直接从第几档起（8 / 7 号去符号那几档），高度按那一档自己占的行数算（不再按英镑版的行数留）。0 = 原样。
    var minTier: Int = 0

    /// 位数多（宽四）：几档（从好到差）：原样 → 去币种符号（大数 / 大数旁已写着币种）→ 去符号再缩字号（8 → 7）。
    /// 每一档按「不比英镑版多占行」判：英镑版中文一行、英文两行（「Power left / £436」「6 days / left」）；超了就往下一档。
    /// 放得下的英镑一档就过，样子不变。读屏念带币种的原句。
    static func tiers(power: StreetWidgetSnapshot.Power, currency: String, lang: String)
        -> [(left: StreetWidgetCopy.Cap, label: String?, type: STType)] {
        let left = StreetWidgetCopy.monthPowerLeft(power, currency: currency, lang: lang)
        let bare = StreetWidgetCopy.Cap(text: StreetWidgetMoney.stripSymbol(left.text, currency), bold: left.bold.map { StreetWidgetMoney.stripSymbol($0, currency) })
        var out: [(left: StreetWidgetCopy.Cap, label: String?, type: STType)] = [(left, nil, WGCapText.type)]
        if bare != left {
            out.append((bare, left.text, WGCapText.type))
            out.append((bare, left.text, .mono(8, lh: 1.6)))
            out.append((bare, left.text, .mono(7, lh: 1.6)))
        }
        return out
    }

    var body: some View {
        let tiers = Self.tiers(power: power, currency: currency, lang: lang)
        let right = StreetWidgetCopy.monthPowerRight(power, lang: lang)
        if minTier > 0 {
            let t = tiers[min(minTier, tiers.count - 1)]
            squeezed(t, right: right)
        } else {
            standard(tiers, right: right)
        }
    }

    private func squeezed(_ t: (left: StreetWidgetCopy.Cap, label: String?, type: STType), right: StreetWidgetCopy.Cap) -> some View {
        VStack(spacing: 4) {
            STSegments(on: power.segmentsOn, total: 20, height: 8, gap: 2,
                       onColor: power.state == "low" ? ST.Color.orange : ST.Color.lime, offColor: WG.segOff)
            WGSpaceBetween {
                WGCapText(cap: t.left, wraps: true, label: t.label, type: t.type)
                    .padding(.trailing, t.label == nil ? 0 : 4)
                WGCapText(cap: right, wraps: true, type: t.type)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func standard(_ tiers: [(left: StreetWidgetCopy.Cap, label: String?, type: STType)], right: StreetWidgetCopy.Cap) -> some View {
        // 英镑版占几行（贴顶、给 `ViewThatFits` 一个定高来比：外面 `wgRoot` 的 `fixedSize` 给的是「没限定高」，不给定高它永远选第一档）
        let budget = WGCapText.type.lineBox * CGFloat(maxLines)
        VStack(spacing: 4) {
            STSegments(on: power.segmentsOn, total: 20, height: 8, gap: 2,
                       onColor: power.state == "low" ? ST.Color.orange : ST.Color.lime, offColor: WG.segOff)
            ViewThatFits(in: .vertical) {
                ForEach(Array(tiers.enumerated()), id: \.offset) { _, t in
                    WGSpaceBetween {
                        WGCapText(cap: t.left, wraps: true, label: t.label, type: t.type)
                            .padding(.trailing, t.label == nil ? 0 : 4)   // 去符号 / 缩字那几档：左右两句之间至少留 4 点（不然「11,132,000还有 6 天」贴在一起）
                        WGCapText(cap: right, wraps: true, type: t.type)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(height: budget + 2, alignment: .top)   // 比「几行」多 2 点：留一点量字的误差（多一行是 +14.4，不会误放）
            .frame(height: budget, alignment: .top)       // 占的高度仍是整数行，下面的东西位置不变
        }
    }
}

/// CSS `display: flex; justify-content: space-between`（没写 gap；flex-shrink 1、flex-basis auto）：
/// 放得下 → 第一段贴左、最后一段贴右；放不下 → 各段按自己的一行宽（max-content）等比例缩（CSS 的 flex-shrink 算法：
/// 缩掉的量 ∝ 各自的 basis），字在缩后的宽里折行、左对齐。和 Chrome 排稿图一样，所以英文的折法和 png-en 一致。
/// （没做 CSS 的 min-content 下限：这里的几段都是短句，缩的量远小于最长那个词。）
struct WGSpaceBetween: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified).width }
        let total = proposal.width ?? ideal.reduce(0, +)
        let widths = Self.widths(ideal: ideal, total: total)
        let h = zip(subviews, widths).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        return CGSize(width: total, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = Self.widths(ideal: subviews.map { $0.sizeThatFits(.unspecified).width }, total: bounds.width)
        let free = max(0, bounds.width - widths.reduce(0, +))
        let step = subviews.count > 1 ? free / CGFloat(subviews.count - 1) : 0
        var x = bounds.minX
        for (sv, w) in zip(subviews, widths) {
            sv.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: w, height: nil))
            x += w + step
        }
    }

    /// 每段的宽：总和放得下就是各自的一行宽；放不下按 basis 等比例缩（缩掉的量 = 超出的量 × basis / basis 之和）。
    static func widths(ideal: [CGFloat], total: CGFloat) -> [CGFloat] {
        let sum = ideal.reduce(0, +)
        guard sum > total, sum > 0 else { return ideal }
        let over = sum - total
        return ideal.map { max(0, $0 - over * $0 / sum) }
    }
}

// MARK: - .wrows（今天的小票三行）

/// `.wg .wrows { margin-top 8; border-top 1px dashed #3A3A40 }`
/// `.wrow { grid 38px 1fr auto; gap 8; center; padding 5px 0; border-bottom 1px dotted #3A3A40; 400 10px/1.3 mono; #BDBDB5 }`
/// `b { 700 12px/1.2 sans; #F4F3EE }`、`.a { Anton 15px/1; #F4F3EE }`
struct WGReceiptRows: View {
    let receipts: [StreetWidgetSnapshot.ReceiptMini]
    let lang: String
    let calendar: Calendar

    var body: some View {
        VStack(spacing: 0) {
            STDashLine(color: WG.line, width: 1)
            if receipts.isEmpty {
                STText(StreetWidgetCopy.noReceiptsYet(lang), .mono(10, lh: 1.3), color: WG.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 5)
                STDashLine(color: WG.line, width: 1, dotted: true)
            }
            ForEach(receipts) { r in
                Link(destination: StreetWidgetLinks.receipt(r.id)) { row(r).multilineTextAlignment(.leading) }
                STDashLine(color: WG.line, width: 1, dotted: true)
            }
        }
    }

    private func row(_ r: StreetWidgetSnapshot.ReceiptMini) -> some View {
        HStack(alignment: .center, spacing: 8) {
            STText(StreetWidgetCopy.time(r.time, calendar), .mono(10, lh: 1.3), color: WG.ink2)
                .frame(width: 38, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                STText(r.merchant, .sans(.bold, 12, lh: 1.2), color: WG.ink)
                    .lineLimit(1)
                STText(StreetWidgetCopy.receiptSub(r, lang), .mono(10, lh: 1.3), color: WG.ink2)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            STText(StreetWidgetMoney.bare(r.amount, r.currency), .display(15, lh: 1),
                   color: r.amount < 0 ? ST.Color.green : WG.ink).privacySensitive()
                .fixedSize()
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }
}

// MARK: - .close（大组件底部收摊钮）

/// `.wg .close { height 40; gap 8; 900 13px/1; .1em; border 2px #3A3A40; #8A8A90 }` svg 15；`.on { lime 底; black; lime 边 }`。
struct WGCloseButton: View {
    let title: String
    let on: Bool
    var body: some View {
        HStack(spacing: 8) {
            STIcon("moon", size: 15)
            WGFitText(text: title, types: [.sans(.black, 13, lh: 1, em: 0.1), .sans(.black, 12, lh: 1, em: 0.04), .sans(.black, 11, lh: 1)],
                      color: on ? ST.Color.black : WG.dimInk, alignment: .center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(on ? ST.Color.black : WG.dimInk)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .frame(height: 40)
        .background(on ? ST.Color.lime : Color.clear)
        .overlay(Rectangle().strokeBorder(on ? ST.Color.lime : WG.line, lineWidth: 2))
    }
}

/// 后面几档（拆行 / 去币种符号）读屏念第一档那句（宽四）；第一档不动。
struct WGReadFirstTier: ViewModifier {
    var active: Bool
    var label: String
    func body(content: Content) -> some View {
        if active && !label.isEmpty {
            content.accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: label))
        } else {
            content
        }
    }
}

// MARK: - .counters（钱庄三个柜台）

/// `.wg .c { #1A1A1E; border 2px #3A3A40; padding 8px 8px 9px }`
/// `small { 400 8px/1 mono; .16em; lime }`、`b { Anton 22px/1; margin-top 6 }`、`span { 400 8px/1.4 mono; #BDBDB5; margin-top 3; nowrap; overflow hidden }`
/// 稿图的三个柜台是 CSS grid `repeat(3, 1fr)`，nowrap 的小字把列撑宽、整排顶出小组件右边 10pt（70 稿，中英都是）。
/// 这里三列等宽、不出框：小字给几档候选（每档一到三行，从「一行整句」到「拆成几行」），第一档放得下的用；
/// 三个柜台一样高（CSS grid 的 stretch）由外面的 HStack 管。
struct WGCounter: View {
    let labels: [String]
    let amount: String
    /// 不带币种符号的数（位数多放不下 15 号时的退路，宽三）；nil = 没有退路。
    var bareAmount: String? = nil
    /// 候选：每一档是几行字。
    let lines: [[String]]
    /// 英文（第五轮 R5A · 稿图 70 英文，kit.css 1381–1384）：小字放不下就自然折行（`.wg .c span { white-space: normal }`，
    /// 三格一样宽、不把第三格挤出去），标签字距 .08em（`.wg .c small { letter-spacing: .08em }`）。中文照旧：一行放不下按候选拆行。
    var english = false
    /// 主币种代码（英文小字去符号的退路用；nil = 没有退路）。
    var code: String? = nil

    /// 英文小字的候选：整句 → 去符号（没有符号可去就只有整句）。
    static func englishCandidates(_ full: String, code: String?) -> [String] {
        // 只有三字码（码和数粘在一起、比柜台还宽时系统只能在码前面断）才有这条退路；£ ¥ ₩ 的样子不动
        guard let code, StreetWidgetMoney.symbol(code).hasSuffix(" ") else { return [full] }
        let bare = StreetWidgetMoney.stripSymbol(full, code)
        return bare == full ? [full] : [full, bare]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WGFitLine(texts: labels, type: .mono(8, lh: 1, em: english ? 0.08 : 0.16), color: ST.Color.lime)
            WGFitVariantText(variants: WGVariants.amount(amount, bare: bareAmount ?? amount,
                                                         types: [.display(22, lh: 1), .display(18, lh: 1), .display(15, lh: 1)]),
                             color: WG.ink).privacySensitive()
                .padding(.top, 6)
            if english {
                // 一行的那一档（候选第一档）整句交给系统折行：稿图英文「4 IOUs · I owe / £300」「pay · transfer · / interest」。
                // 靠左（三个柜台外面各包了一层 Link，Link 的标签默认把多行字居中 —— 第一版实拍就是居中的）。
                // 507：一行放不下只在「 · 」处折（名字不拆）；放得下照旧是原来那个 Text。
                // 位数多（宽四）：带币种的整句放不下（「VND 28,000,000」自己就比柜台宽，系统只能在码和数之间断）→ 去掉币种符号的那一句（别处——大数、抬头——已写着币种）
                WGDotFoldChain(texts: Self.englishCandidates(lines.first?.joined(separator: " ") ?? "", code: code), type: .mono(8, lh: 1.4), color: WG.ink2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 3)
            } else {
                ViewThatFits(in: .horizontal) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, block in
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(block.enumerated()), id: \.offset) { _, t in
                                if i == lines.count - 1 {
                                    STText(t, .mono(8, lh: 1.4), color: WG.ink2).lineLimit(1).stClipLine()
                                } else {
                                    STText(t, .mono(8, lh: 1.4), color: WG.ink2).lineLimit(1).fixedSize()
                                }
                            }
                        }
                        .modifier(WGReadFirstTier(active: i > 0, label: lines[0].joined(separator: " ")))
                    }
                }
                .padding(.top, 3)
            }
        }
        // border-box：边 2 + padding 8 / 8 / 9
        .padding(.top, 10)
        .padding(.horizontal, 10)
        .padding(.bottom, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(WG.tile)
        .overlay(Rectangle().strokeBorder(WG.line, lineWidth: 2))
    }
}
