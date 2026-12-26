//
//  STStreetBits.swift —— 街上的小东西：邮筒 / 长椅 / 街口的牌子 / 人行道
//
//  .postbox { 14×42; background: #C0392B; border: 2px solid #000; border-radius: 7px 7px 0 0 }
//  .postbox i { left: 2px; right: 2px; top: 11px; height: 3px; background: #000 }                ← 投信口
//  .bench { 30×12; margin-bottom: 2px; background: #555; border-top: 3px solid #777 }            白天 background #8B8A85
//  .bench::before / ::after { bottom: -4px; 3×4; background: #555; left: 4px / right: 4px }     ← 两条腿（白天规则没覆盖腿，仍 #555）
//  .plaque { margin-top: 6px; background: --white; color: --black; border: 2px solid --black; padding: 4px 8px;
//            display: flex; justify-content: space-between; gap: 8px; font: 700 8px/1.3 mono; letter-spacing: .06em }  英文 span .04em
//  .curb { height: 7px; background: repeating-linear-gradient(90deg, #4A4A52 0 12px, #2A2A2E 12px 24px); border-top: 3px solid #6A6A72 }
//        白天：#B9B6AD / #D6D4CC，border-top #8B8A85
//  （「一个组件一个文件」的例外：这四样都是十几行的街景零件，放一起好对照。）
//
//  下一版 · 小屏（设计 DA §3「规矩盖不住、单独点名的」05 / 54 英，所有者已点头；窄屏 = 窗口宽 < 402 才生效）：牌子里的几段各自不折；一行放不下 ⇒ 整条变两行：
//  第一行前两段分居两端、第二行第三段靠左（`STPlaqueLayout`）；放得下 = 原来的 `STFlexRow(gap: 8)`，逐点同。
//

import SwiftUI

struct STPostbox: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            UnevenRoundedRectangle(topLeadingRadius: 7, topTrailingRadius: 7)
                .fill(ST.Color.hex(0xC0392B))
            UnevenRoundedRectangle(topLeadingRadius: 7, topTrailingRadius: 7)
                .strokeBorder(ST.Color.hex(0x000000), lineWidth: 2)
            Rectangle().fill(ST.Color.hex(0x000000)).frame(width: 6, height: 3).offset(x: 4, y: 13)
        }
        .frame(width: 14, height: 42)
    }
}

struct STBench: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let light = scheme == .light
        ZStack(alignment: .topLeading) {
            Rectangle().fill(light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x555555))
            Rectangle().fill(ST.Color.hex(0x777777)).frame(height: 3)
            Rectangle().fill(ST.Color.hex(0x555555)).frame(width: 3, height: 4).offset(x: 4, y: 12)
            Rectangle().fill(ST.Color.hex(0x555555)).frame(width: 3, height: 4).offset(x: 23, y: 12)
        }
        .frame(width: 30, height: 12, alignment: .topLeading)
        .padding(.bottom, 2)
    }
}

/// 街口的牌子：「SINCE 08.01 · 116 天 / 1,318 张 · 86 封 / 东西 11 / 32」。
struct STPlaque: View {
    var parts: [String]
    @Environment(\.stEnglish) private var en
    @Environment(\.stNarrow) private var narrow
    init(parts: [String]) { self.parts = parts }

    private func items(_ t: STType) -> some View {
        ForEach(Array(parts.enumerated()), id: \.offset) { _, s in
            STRich.plain(s)
                .stType(t)
                .stMinContentWidth(STMeasure.minContent(s, t))
        }
    }

    var body: some View {
        let t = STType.mono(8, bold: true, lh: 1.3, em: en ? 0.04 : 0.06)
        STPlaqueRow(narrow: narrow, parts: parts, type: t) { items(t) }
        .foregroundStyle(ST.Color.black)
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ST.Color.white)
        .stBorder(2, ST.Color.black)
        .stDefaultMargin(top: 6)
    }
}

/// 牌子里那一行：402 及更宽（`narrow == false`）= 原来的 `STFlexRow(gap: 8)`；窄屏 = `STPlaqueLayout`。
struct STPlaqueRow<Content: View>: View {
    var narrow: Bool
    var parts: [String]
    var type: STType
    var content: Content
    init(narrow: Bool, parts: [String], type: STType, @ViewBuilder content: () -> Content) {
        self.narrow = narrow; self.parts = parts; self.type = type; self.content = content()
    }

    var body: some View {
        if narrow {
            STPlaqueLayout { content }
        } else {
            STWidePlaqueRow(parts: parts, type: type) { content }
        }
    }
}

/// 402 及更宽的屏上牌子里那一行（辰补，同 `STWideCapRow`）：一行放得下 = 原来的 `STFlexRow(gap: 8)`；各段折得合规 = 原样；
/// 折坏了（25 英「¥ YEN STREET · SINCE 10.03 / · 5 days」「23 receipts · 6 / seals」「£ street as / usual」）而且窄屏那一份（`STPlaqueLayout`，一段一段装行）不多占行 = 窄屏那一份。
/// 判据在 `STFold.wideChoice`；牌子里的字每一段各自不折（窄屏那一份不折段，一段自己还比一行宽就在这一行的宽里折）。
struct STWidePlaqueRow<Content: View>: View {
    var parts: [String]
    var type: STType
    var content: Content
    init(parts: [String], type: STType, @ViewBuilder content: () -> Content) {
        self.parts = parts; self.type = type; self.content = content()
    }

    var body: some View {
        STWideFoldChoiceLayout(arrangement: .flex(gap: STPlaqueLayout.gap), atoms: parts.map { STFold.atoms($0) }, style: type) {
            STFlexRow(gap: STPlaqueLayout.gap) { content }
            STPlaqueLayout { content }
            content
        }
        .stSegmentedReadout {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, s in Text(verbatim: s) }
        }
    }
}

/// 窄屏上牌子里的几段：每一段各自不折（按理想宽摆）。几段 + 间隔 8 一行放得下 ⇒ 交给 `STFlexRow(gap: 8)`（放得下时它按理想宽排开、多的空平分在段与段之间，
/// 位置和高度和原来逐点一样）；放不下 ⇒ 整条变两行（或更多行）：一行一行装（每行尽量多放），第一行有两段以上时分居两端，后面的行靠左，行与行紧挨着。
/// 一段自己比一行还宽：独占一行，在这一行的宽里折（和原来一样，不截）。
struct STPlaqueLayout: Layout {
    static let gap: CGFloat = 8

    /// 一段一段装进行：贪心，一行放 `gap` 隔开的尽量多段；返回每一行占哪几段。一行放得下全部 = 一个区间。
    static func lines(widths: [CGFloat], width: CGFloat, gap: CGFloat = STPlaqueLayout.gap) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var s = 0
        while s < widths.count {
            var e = s + 1
            var w = widths[s]
            while e < widths.count, w + gap + widths[e] <= width + 0.01 { w += gap + widths[e]; e += 1 }
            out.append(s..<e)
            s = e
        }
        return out
    }

    private var flex: STFlexRow { STFlexRow(gap: Self.gap) }

    private func ideal(_ subviews: Subviews) -> [CGSize] { subviews.map { $0.sizeThatFits(.unspecified) } }

    private func plan(_ width: CGFloat?, _ subviews: Subviews) -> [Range<Int>]? {
        guard let width, subviews.count >= 2 else { return nil }
        let ls = Self.lines(widths: ideal(subviews).map(\.width), width: width)
        return ls.count > 1 ? ls : nil
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let ls = plan(proposal.width, subviews), let w = proposal.width else {
            return flex.sizeThatFits(proposal: proposal, subviews: subviews, cache: &cache)
        }
        let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: w, height: nil)) }
        let h = ls.reduce(CGFloat(0)) { acc, r in acc + r.map { sizes[$0].height }.max()! }
        return CGSize(width: w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let ls = plan(bounds.width, subviews) else {
            flex.placeSubviews(in: bounds, proposal: proposal, subviews: subviews, cache: &cache)
            return
        }
        let p = ProposedViewSize(width: bounds.width, height: nil)
        let sizes = subviews.map { $0.sizeThatFits(p) }
        var y = bounds.minY
        for (row, r) in ls.enumerated() {
            let h = r.map { sizes[$0].height }.max()!
            let total = r.reduce(CGFloat(0)) { $0 + sizes[$1].width }
            // 第一行有两段以上：分居两端、剩下的空平分在段与段之间；其余的行靠左、段间 8
            let spread = row == 0 && r.count > 1
            let step = spread ? max(Self.gap, (bounds.width - total) / CGFloat(r.count - 1)) : Self.gap
            var x = bounds.minX
            for i in r {
                subviews[i].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: p)
                x += sizes[i].width + step
            }
            y += h
        }
    }
}

/// 人行道（.curb）：7 高，上 3px 边，下面 12px 一段的条纹。
struct STCurb: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let light = scheme == .light
        VStack(spacing: 0) {
            Rectangle().fill(light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x6A6A72)).frame(height: 3)
            STBands(a: light ? ST.Color.hex(0xB9B6AD) : ST.Color.hex(0x4A4A52),
                    b: light ? ST.Color.hex(0xD6D4CC) : ST.Color.hex(0x2A2A2E), width: 12)
                .frame(height: 4)
        }
        .frame(maxWidth: .infinity)
    }
}
