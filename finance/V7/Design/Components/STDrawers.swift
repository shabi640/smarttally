//
//  STDrawers.swift —— kit.css `.drawers`（账本页的三格抽屉：近 12 个月 / 鞋盒 · 报税 / 保修柜）
//
//  .drawers { display: grid; grid-template-columns: repeat(3, 1fr); gap: 6px; margin-top: 12px }
//  .drawers > div { background: var(--panel); border: 2px solid var(--line); padding: 8px 10px }
//  .drawers b { display: block; font: 900 12px/1.2 var(--font); letter-spacing: .06em }
//  .drawers small { display: block; margin-top: 3px; font: 400 9px/1.3 var(--font-mono); color: var(--ink-2);
//                   white-space: nowrap; overflow: hidden }
//  .drawers b::after { content: " ›"; color: var(--lime-text) }
//  [data-theme="light"] .drawers > div { background: #FFFFFF; border-color: var(--black) }
//  英文：html[lang="en"] .drawers b { font-size: 11px; letter-spacing: 0 }（816 行）
//        html[lang="en"] .drawers b { font-size: 10px }（840 行，后写的赢 ⇒ 10px、字距 0）
//        html[lang="en"] .drawers > div { padding: 8px 7px }
//  grid 默认 stretch：三格一样高。small 不折行、超出直接裁（overflow 在 small 自己身上 ⇒ 裁在内容宽）。
//
//  ⚠️ 1fr = minmax(auto, 1fr)：格子（div，overflow 可见）的最小宽 = min-content，里面不折行的 small 整行都算进去
//     ⇒ 小字比均分宽长的那格不收窄，别的格子分剩下的；都放不下就整体溢出容器（63-ledger-period 实测三格 115 / 99 / 113，
//     合计 339 > 324，第三格右缘 355 正好顶到竖栏 356）。标题在自己那格里照常折行（「›」跟着最后一个词，不再单独掉成一行，见 `STDrawerTitle`）。
//     这里照 CSS 的「求 1fr 大小」做：min-content 比均分宽大的格子冻结在 min-content，剩下的再均分，直到不再变。
//  下一版 · 小屏（设计 DA §3 T3、§4 #5，所有者已点头；D1 Q19）：三格合起来伸到右边竖栏下面（超出容器 > 16 = 页内容区右缘离竖栏的空当：
//     `ST.M.pageTrailingWithSpine − ST.M.spineWidth`；第三格被盖住 / 切掉，「真坏了」）时，
//     小字去掉「不折行」：按「只在「 · 」处断」（W1，`STDrawerSmall` + 共用折行件）折，一般两行（再窄才在段里按空格折）；三格重新按 1fr 等宽分（小字的 min-content 换成最长的一个词），
//     行高 = 最高那格，三格一起长高。没伸到竖栏下面时一点不动（402 中文：三格合起来比容器宽 12 左右、右缘离竖栏还有 1 点多，小字整行放得下，一个像素不变；
//     402 英文第三格被竖栏盖住、「next in 2 m」被切，会变 —— 10 / 63 英）。判据只看「伸没伸到竖栏下面」，不按屏宽、不按页开关（D1 Q6）。
//

import SwiftUI

/// 一格抽屉：粗字标题（后面自动跟荧光黄「 ›」）+ 一行小字。
struct STDrawerItem {
    var title: String
    var small: String
    var action: () -> Void

    init(_ title: String, small: String, action: @escaping () -> Void = {}) {
        self.title = title; self.small = small; self.action = action
    }
}

struct STDrawers: View {
    let items: [STDrawerItem]

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    init(items: [STDrawerItem]) {
        self.items = items
    }

    var body: some View {
        STDrawersGrid(spacing: 6, trailingSlack: ST.M.pageTrailingWithSpine - ST.M.spineWidth) {
            ForEach(items.indices, id: \.self) { i in
                cell(items[i])
                    .layoutValue(key: STDrawerMinWidthKey.self, value: minContent(items[i]))
                    .layoutValue(key: STDrawerWrapMinWidthKey.self, value: wrapMinContent(items[i]))
            }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 12)
    }

    private var titleType: STType { STType.sans(.black, en ? 10 : 12, lh: 1.2, em: en ? 0 : 0.06) }
    private static let smallType = STType.mono(9, lh: 1.3)

    /// 这一格的 min-content（border-box）：max(标题里最长的不可断一段, 不折行的 small) + 左右 padding + 2 × 2 边。
    /// 可断处：空格、汉字逐字可断（「 ›」跟着最后一个词，不自成一段）。
    private func minContent(_ it: STDrawerItem) -> CGFloat {
        let small = STCSSText.width(it.small, Self.smallType)
        return max(titleWidest(it), small) + (en ? 7 : 10) * 2 + 4
    }

    /// 标题里最长的不可断一段：一个词（汉字逐字），最后那一段带着后面的「 ›」（「›」不自成一段，永远跟着最后一个词）。
    private func titleWidest(_ it: STDrawerItem) -> CGFloat {
        STDrawerTitle.widestPiece(it.title, titleType)
    }

    /// 小字可以折行时这一格的 min-content：标题里最长的一段、小字里最长的一个词（汉字逐字；留在行尾的「 ·」不算），取大的，加左右 padding + 2 × 2 边。
    /// 三格合起来放不下时（`STDrawersGrid.widths`）用它代替 `minContent`。
    private func wrapMinContent(_ it: STDrawerItem) -> CGFloat {
        let word = STFold.atoms(it.small).map { a in
            STCSSText.width(a.dotted ? String(a.text.dropLast(2)) : a.text, Self.smallType)
        }.max() ?? 0
        return max(titleWidest(it), word) + (en ? 7 : 10) * 2 + 4
    }

    private func cell(_ it: STDrawerItem) -> some View {
        let light = scheme == .light
        let padH: CGFloat = en ? 7 : 10
        let b = titleType
        return Button(action: it.action) {
            VStack(alignment: .leading, spacing: 3) {
                STDrawerTitle(title: it.title, type: b)
                STDrawerSmall(text: it.small, type: Self.smallType)
                    .foregroundStyle(ST.Color.ink2)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .clipped()
            }
            .padding(.vertical, 8 + 2)
            .padding(.horizontal, padH + 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(light ? ST.Color.pureWhite : ST.Color.panel)
            .stBorder(2, light ? ST.Color.black : ST.Color.line)
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
    }

}

/// 标题 + `b::after { content: " ›"; color: var(--lime-text) }`。稿图（Chrome 的贪心折行）会让「›」单独掉成一行，这里不照抄：
/// 「›」永远跟着最后一个词（汉字逐字、最后一个字带着「 ›」）；一行放不下，先在「 · 」处断（「鞋盒 · / 报税 ›」「Shoebox · / Tax ›」），
/// 没有「 · 」的在词与词之间断（「Last 12 / months ›」）；某一段（「 · 」到「 · 」之间）自己比一行还宽，才在它里面按词 / 按字断。
/// 一行放得下的一个像素不变（行数不会比以前多：以前「›」单独成行的地方，现在是最后一个词陪着它掉下去）。
struct STDrawerTitle: View {
    let title: String
    let type: STType

    var body: some View {
        GeometryReader { geo in
            let lines = Self.lines(title, type, geo.size.width)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(lines.indices, id: \.self) { i in
                    Text(Self.styled(lines[i]))
                        .stType(type)
                        .foregroundStyle(ST.Color.ink)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .modifier(STDrawerTitleHeight(title: title, type: type))
    }

    /// 「›」那一段换成 --lime-text（AttributedString：不走本地化查表）
    static func styled(_ line: String) -> AttributedString {
        guard let r = line.range(of: "›") else { return AttributedString(line) }
        var head = AttributedString(String(line[..<r.lowerBound]))
        var tail = AttributedString(String(line[r.lowerBound...]))
        tail.foregroundColor = ST.Color.limeText
        head.append(tail)
        return head
    }

    /// 段 = 一个汉字 / 一个拉丁词（后面跟着的空格挂在段尾、量宽时不算）；「·」永远挂在前一段的尾上（不出现在行首）；最后一段带着「 ›」。
    static func segments(_ title: String) -> [String] {
        var segs: [String] = []
        var cur = ""
        for ch in title {
            let cjk = ch.unicodeScalars.contains { STVerticalText.isUpright($0) }
            if ch == " " { cur.append(ch); segs.append(cur); cur = ""; continue }
            if cjk {
                if !cur.isEmpty { segs.append(cur); cur = "" }
                segs.append(String(ch))
            } else {
                cur.append(ch)
            }
        }
        if !cur.isEmpty { segs.append(cur) }
        // 单独的空格、单独的「·」都并进前一段的尾巴
        var merged: [String] = []
        for seg in segs {
            let bare = seg.trimmingCharacters(in: .whitespaces)
            if (bare.isEmpty || bare == "·"), !merged.isEmpty { merged[merged.count - 1] += seg } else { merged.append(seg) }
        }
        if merged.isEmpty { merged = [""] }
        merged[merged.count - 1] = merged[merged.count - 1].trimmingCharacters(in: .whitespaces) + " ›"
        return merged
    }

    /// 标题里最长的不可断一段（最后一段带着「 ›」）。
    static func widestPiece(_ title: String, _ t: STType) -> CGFloat {
        segments(title).map { STCSSText.width($0.trimmingCharacters(in: .whitespaces), t) }.max() ?? 0
    }

    /// 贪心折行：先按「 · 」分成几大段（一段带着它后面的「 ·」；最后一段带着「 ›」），整段整段地排；
    /// 一整段自己比一行还宽，才在它里面按词 / 按字排。
    static func lines(_ title: String, _ t: STType, _ maxW: CGFloat) -> [String] {
        let segs = segments(title)
        // 大段：以「·」收尾的一段（「·」挂在前一个词 / 字的尾上）收尾
        var groups: [[String]] = [[]]
        for seg in segs {
            groups[groups.count - 1].append(seg)
            if seg.trimmingCharacters(in: .whitespaces).hasSuffix("·") { groups.append([]) }
        }
        groups = groups.filter { !$0.isEmpty }
        func width(_ s: String) -> CGFloat { STCSSText.width(s.trimmingCharacters(in: .whitespaces), t) }
        var out: [String] = []
        var line = ""
        for g in groups {
            let text = g.joined()
            if !line.isEmpty && width(line + text) <= maxW + 0.01 { line += text; continue }
            if !line.isEmpty { out.append(line.trimmingCharacters(in: .whitespaces)); line = "" }
            if width(text) <= maxW + 0.01 { line = text; continue }
            for seg in g {
                let trial = line + seg
                if !line.isEmpty && width(trial) > maxW + 0.01 {
                    out.append(line.trimmingCharacters(in: .whitespaces))
                    line = seg
                } else {
                    line = trial
                }
            }
        }
        if !line.isEmpty { out.append(line.trimmingCharacters(in: .whitespaces)) }
        return out
    }
}

/// 标题的高 = 行数 × 行盒（行数要按提议宽先折一遍才知道）。
private struct STDrawerTitleHeight: ViewModifier {
    let title: String
    let type: STType
    func body(content: Content) -> some View {
        STDrawerTitleLayout(title: title, type: type) { content }
    }
}

private struct STDrawerTitleLayout: Layout {
    let title: String
    let type: STType
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? STCSSText.width(title + " ›", type)
        let n = STDrawerTitle.lines(title, type, w).count
        return CGSize(width: w, height: type.lineBox * CGFloat(max(n, 1)))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}

/// 一格抽屉的小字：一行放得下（格子够宽）= 原来那一个 `Text`（不折行、`fixedSize`，一个像素不变）；放不下 = 只在「 · 」处折（W1，一般两行，再窄才在段里折），读屏标签 = 原句。
/// 二选一用 `STFitGate`（留 0.5 的余量：格子宽来自 CSS 量法 `STCSSText.width`、字的理想宽是 SwiftUI 量的，两边差零点几不该让它折；不用 `ViewThatFits` + `slack` 的壳，
/// 那个会让一行那一支差零点几个像素）。
struct STDrawerSmall: View {
    var text: String
    var type: STType

    /// 自己的宽（`onGeometryChange` 量；没量到 = 0 = 原句）。
    @State private var width: CGFloat = 0

    /// 位数多放不下（宽二）：按「 · 」折完还有一行比格子宽（「VND 77,192,364」连着币种码不拆，比格子还宽），整句去掉币种符号再排；去了还放不下也不截（只是少了符号）。读屏念原句。
    static func display(_ text: String, width: CGFloat, type: STType) -> String {
        guard width > 1 else { return text }
        let measure = { (s: String) -> CGFloat in STMeasure.width(s, type) }
        let fits = { (t: String) -> Bool in
            measure(t) <= width + 0.5 || STFold.ruleLines(t, width: width, measure: measure).allSatisfy { measure($0) <= width + 0.5 }
        }
        if fits(text) { return text }
        let bare = text.components(separatedBy: " · ").map { STShopLeftFit.bare($0) }.joined(separator: " · ")
        return bare
    }

    var body: some View {
        let shown = Self.display(text, width: width, type: type)
        STFitGate(slack: 0.5) {
            Text(verbatim: shown).stType(type).fixedSize()
            STFoldLines(atoms: STFold.atoms(shown), style: type, label: shown, avoidOrphan: false, readout: false)
            Text(verbatim: shown).stType(type).fixedSize()
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .stOneReadout(text)
    }
}

/// 一格抽屉的 min-content 宽（STDrawersGrid 读）。
struct STDrawerMinWidthKey: LayoutValueKey {
    static let defaultValue: CGFloat = 0
}

/// 一格抽屉的 min-content 宽，小字可以折行时（STDrawersGrid 在三格合起来放不下时读）。
struct STDrawerWrapMinWidthKey: LayoutValueKey {
    static let defaultValue: CGFloat = 0
}

/// `grid-template-columns: repeat(N, 1fr)` 带 min-content 下限：先均分，比均分宽大的格子冻结在 min-content，
/// 剩下的宽再均分给其余格子，直到不再有格子被冻结；全冻结时整体比容器宽（照 CSS 溢出，不压缩）。行高 = 最高那格（stretch）。
struct STDrawersGrid: Layout {
    var spacing: CGFloat
    /// 三格合起来可以比容器宽出多少还算「放得下」（页内容区右缘到右边竖栏的空当；只有一页没有竖栏时给 0）。
    var trailingSlack: CGFloat = 0

    func widths(_ total: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        let n = subviews.count
        guard n > 0 else { return [] }
        let old = Self.solve(total, spacing: spacing, mins: subviews.map { $0[STDrawerMinWidthKey.self] })
        // 三格合起来放得下：一点不动。放不下（第三格被右边栏盖住）：小字可以折行，min-content 换成「最长的一个词」重新分。
        if Self.fits(old, total: total, spacing: spacing, slack: trailingSlack) { return old }
        return Self.solve(total, spacing: spacing, mins: subviews.map { $0[STDrawerWrapMinWidthKey.self] })
    }

    /// 几格的宽加上间距有没有超出容器 + `slack`（0.01 的浮点余量）。
    static func fits(_ widths: [CGFloat], total: CGFloat, spacing: CGFloat, slack: CGFloat = 0) -> Bool {
        widths.reduce(0, +) + spacing * CGFloat(max(widths.count - 1, 0)) <= total + slack + 0.01
    }

    /// `repeat(N, 1fr)` 带 min-content 下限（见类型注释）：纯函数，单测直接喂 min-content。
    static func solve(_ total: CGFloat, spacing: CGFloat, mins: [CGFloat]) -> [CGFloat] {
        let n = mins.count
        guard n > 0 else { return [] }
        var frozen = Array(repeating: false, count: n)
        var avail = total - spacing * CGFloat(n - 1)
        var fr: CGFloat = 0
        while true {
            let flex = (0..<n).filter { !frozen[$0] }
            if flex.isEmpty { break }
            fr = max(0, avail) / CGFloat(flex.count)
            var changed = false
            for i in flex where mins[i] > fr {
                frozen[i] = true; avail -= mins[i]; changed = true
            }
            if !changed { break }
        }
        return (0..<n).map { frozen[$0] ? mins[$0] : fr }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.width ?? (subviews.map { $0[STDrawerMinWidthKey.self] }.reduce(0, +) + spacing * CGFloat(max(subviews.count - 1, 0)))
        let ws = widths(total, subviews)
        var h: CGFloat = 0
        for (i, sv) in subviews.enumerated() {
            h = max(h, sv.sizeThatFits(ProposedViewSize(width: ws[i], height: nil)).height)
        }
        return CGSize(width: total, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ws = widths(bounds.width, subviews)
        var x = bounds.minX
        for (i, sv) in subviews.enumerated() {
            sv.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                     proposal: ProposedViewSize(width: ws[i], height: bounds.height))
            x += ws[i] + spacing
        }
    }
}
