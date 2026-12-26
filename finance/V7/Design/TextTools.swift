//
//  TextTools.swift
//  v7 设计层 · 文字工具（board 组助手写的，主线收进地基）
//
//    STRich     —— `<b>` 段：String + 高亮词 → 段，拼成一个 Text（AttributedString；iOS 26 起 Text + Text 已弃用）；
//                  段尾接 greedyTail 关掉 SwiftUI 的「防孤字」，让折行和 Chrome 一样
//    STMeasure  —— 按 STType 量字宽（CSS：字宽之和 + 每个字后面一个 letter-spacing）和 min-content（最长不可断的一段）
//    STFlexRow  —— CSS `display: flex; justify-content: space-between` 的一行：放得下就照 max-content 排开，
//                  放不下按 flex-shrink: 1（按 max-content 加权）收窄、min-content 封底（Flexbox §9.7）
//

import SwiftUI
import CoreText

// MARK: - 共用：<b> 段

enum STRich {
    struct Run: Hashable, Sendable {
        var text: String
        var bold: Bool
    }

    /// 在 s 里按顺序找 words（每个从上一个找到的位置之后开始找），找到的标成 bold；找不到的词跳过。
    static func runs(_ s: String, bold words: [String]) -> [Run] {
        var out: [Run] = []
        var rest = s[...]
        for w in words where !w.isEmpty {
            guard let r = rest.range(of: w) else { continue }
            if r.lowerBound > rest.startIndex { out.append(Run(text: String(rest[..<r.lowerBound]), bold: false)) }
            out.append(Run(text: w, bold: true))
            rest = rest[r.upperBound...]
        }
        if !rest.isEmpty { out.append(Run(text: String(rest), bold: false)) }
        return out
    }

    /// 段 → 一个 Text：bold 段换字体 / 颜色 / 加下划线（nil = 不改，跟外面的 .stType / .foregroundStyle）。
    /// 段尾自动接 greedyTail（见下）；读屏念原文。
    static func text(_ runs: [Run], boldFont: SwiftUI.Font? = nil, boldColor: SwiftUI.Color? = nil,
                     underline: SwiftUI.Color? = nil) -> Text {
        var a = AttributedString()
        // 币种码和数不拆开（宽四）：整句一起换（码在前一段、数在亮的一段里也要接上），再按每段原来的字数切回去；读屏标签仍是原句
        let glued = Array(runs.map(\.text).joined().stGlued)
        var at = 0
        for r in runs {
            let n = r.text.count
            let lo = min(at, glued.count), hi = min(at + n, glued.count)
            var piece = AttributedString(String(glued[lo..<hi]))
            at += n
            if r.bold {
                if let boldFont { piece.font = boldFont }
                if let boldColor { piece.foregroundColor = boldColor }
                if let underline { piece.underlineStyle = Text.LineStyle(pattern: .solid, color: underline) }
            }
            a += piece
        }
        a += greedyTail
        return Text(a).accessibilityLabel(runs.map(\.text).joined())
    }

    /// 会折行的纯文字：同上，只是没有 bold 段。
    static func plain(_ s: String) -> Text {
        var a = AttributedString(s.stGlued)
        a += greedyTail
        return Text(a).accessibilityLabel(s)
    }

    /// 同 `plain`，另照 Chrome 默认的 `text-spacing-trim: normal`：句末的全角收尾标点（」』）】，。、：；！？）在行尾放不下时
    /// 挤掉后半个字宽。这些标点的字形在左半格、右半格是空的，挤掉看不出来，只决定这一行放不放得下 —— 这里直接把那半格让出来
    /// （那一个字的字距 = 原字距 − 0.5em），放得下时左对齐的字一个像素不动。只管句末这一个（Chrome 每个行尾都管；行中间的没做）。
    /// 68 保修件开关那行小字「2026.12.14 掌柜在街上贴纸条 · 过了就收进「过保的」」：一行排开 273.672（CoreText 与 Chrome 1208
    /// 量的同数）、可用 270（`.li` 的 1fr 列，同 Chrome）；Chrome 关掉这一条（`text-spacing-trim: space-all`）也折成两行（K2 实测）。
    /// ⚠️ `.allowsTightening(true)` 不管用：不加 lineLimit 照样折行，加 `.lineLimit(1)` 压不够、截成「「过保的…」（macOS 预览台实拍）。
    static func plain(_ s: String, trimEnd t: STType) -> Text {
        var a = AttributedString(s.stGlued)
        if let last = a.characters.indices.last, closingPunctuation.contains(a.characters[last]) {
            a[last..<a.characters.index(after: last)].tracking = t.trackingPoints - 0.5 * t.size
        }
        a += greedyTail
        return Text(a).accessibilityLabel(s)
    }

    /// 全角收尾标点（`text-spacing-trim` 在行尾挤的那一类；同 `STMeasure.segments` 的 .close）。
    static let closingPunctuation: Set<Character> = ["」", "』", "）", "】", "，", "。", "、", "：", "；", "！", "？"]

    /// 关掉 SwiftUI Text 的「防孤字」：系统默认的断行策略（NSLineBreakStrategy.pushOut）在末行只剩一个词时
    /// 把上一行的末词挤下来；Chrome（稿图）没有这一手 ⇒ 09 屏英文「…only if you set / power」会被排成「…only if you / set power」。
    /// SwiftUI 没有开关；做法：段尾接一个 0.01pt、透明、字距 0 的「 x」，末行就永远不止一个词。
    /// 量过：宽只多 0.008pt；行高被 .stType 的 exact 行高钉死，多行高度不变（macOS 预览台实测）。
    static var greedyTail: AttributedString {
        var t = AttributedString(" x")
        t.font = .system(size: 0.01)
        t.foregroundColor = .clear
        t.tracking = 0
        return t
    }
}

// MARK: - 共用：量字

enum STMeasure {
    /// 一行排开的宽：CSS 的 inline 宽 = 字宽之和 + 每个字后面一个 letter-spacing（含最后一个）。
    static func width(_ s: String, _ t: STType) -> CGFloat {
        let str = t.uppercase ? s.uppercased() : s
        guard !str.isEmpty else { return 0 }
        let attr = NSAttributedString(string: str, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): t.ctFont])
        let line = CTLineCreateWithAttributedString(attr)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) + CGFloat(str.count) * t.trackingPoints
    }

    /// 一行字的墨迹（字形外沿，`.useGlyphPathBounds`）离排版盒子左 / 右沿多远（盒子宽 = `width`）。
    /// 「4」「2」「7」左边几乎没有侧边距、「万」右边的侧边距大：盒子居中时墨迹偏一边，会贴到邻近的边框（小组件店牌，题 603）。
    /// 回 (left, right)：left = 第一个字形的墨迹左沿到盒子左沿；right = 最后一个字形的墨迹右沿到盒子右沿。
    static func inkInsets(_ s: String, _ t: STType) -> (left: CGFloat, right: CGFloat) {
        let str = t.uppercase ? s.uppercased() : s
        guard !str.isEmpty else { return (0, 0) }
        let attr = NSAttributedString(string: str, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): t.ctFont])
        let line = CTLineCreateWithAttributedString(attr)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        return (ink.minX, width(s, t) - ink.maxX)
    }

    /// min-content：最长的一段不可断开的字。
    static func minContent(_ s: String, _ t: STType) -> CGFloat {
        glueCodes(segments(s)).reduce(0) { max($0, width($1, t)) }
    }

    /// 画出来的字里「VND」和后面的数之间是不换行空格（`String.stGlued`），所以它们是不可断开的同一段：「VND」「11,132,000」并成「VND 11,132,000」（宽四）。
    /// 不并的话 min-content 少报一个码的宽，flex 行把这一段收到比「VND 11,132,000」还窄，系统只好在码和数之间断。
    static func glueCodes(_ segs: [String]) -> [String] {
        var out: [String] = []
        var i = 0
        while i < segs.count {
            if i + 1 < segs.count, segs[i].isSignedCurrencyCode, let f = segs[i + 1].first(where: { !"−-+(~≈".contains($0) }), f.isNumber {
                out.append(segs[i] + " " + segs[i + 1]); i += 2
            } else {
                out.append(segs[i]); i += 1
            }
        }
        return out
    }

    /// 按断行机会切段（近似 UAX #14 / Chrome）：空格处能断；汉字前后能断；
    /// 收尾标点（，。、：；！？」』）】）不出现在行首（粘前一个字），开头标点（「『（【）不出现在行尾（粘后一个字）。
    static func segments(_ s: String) -> [String] {
        enum Kind { case ideo, close, open, other }
        func kind(_ ch: Character) -> Kind {
            if "，。、：；！？」』）】".contains(ch) { return .close }
            if "「『（【".contains(ch) { return .open }
            if ch.unicodeScalars.contains(where: { STVerticalText.isUpright($0) }) { return .ideo }
            return .other
        }
        var out: [String] = []
        var cur = ""
        var breakAfterPrev = false
        var prevOpen = false
        for ch in s {
            if ch.isWhitespace {
                if !cur.isEmpty { out.append(cur); cur = "" }
                breakAfterPrev = false; prevOpen = false
                continue
            }
            let k = kind(ch)
            let breakBefore: Bool
            switch k {
            case .close: breakBefore = false
            case .ideo, .open: breakBefore = true
            case .other: breakBefore = breakAfterPrev
            }
            if breakBefore && !prevOpen && !cur.isEmpty { out.append(cur); cur = "" }
            cur.append(ch)
            breakAfterPrev = (k == .ideo || k == .close)
            prevOpen = (k == .open)
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }
}

// MARK: - 共用：flex 一行（space-between + shrink）

struct STMinContentWidthKey: LayoutValueKey {
    static let defaultValue: CGFloat? = nil
}

extension View {
    /// 给 STFlexRow 报自己的 min-content（CSS 最长不可断的一段）。不报 = 不能收窄。
    /// ⚠️ 报的是 CoreText 量的字宽（`STMeasure.minContent`），可能比 SwiftUI 实际排这一段需要的少一丝 —— STFlexRow 收窄到下限时
    /// 会多给 0.5（不超过 max-content），见 `widths` 的注释（11-10 总控：62 英文值折两行的行高多出一个键行，就是键被收到下限后
    /// 句尾那个隐形的 greedyTail 折到了第二行）。
    func stMinContentWidth(_ w: CGFloat) -> some View {
        layoutValue(key: STMinContentWidthKey.self, value: w)
    }
}

/// `display: flex; justify-content: space-between`（+ 可选 column-gap、align-items: center / baseline）。
/// 子视图的 flex-basis = max-content（`.unspecified` 量出来的理想宽）；放不下时按 flex-shrink: 1 收窄，
/// 每项不低于它报的 min-content（`stMinContentWidth`）；收窄后的宽作为提议宽交给子视图（Text 就地折行）。
struct STFlexRow: Layout {
    var gap: CGFloat = 0
    /// align-items: center；false = stretch（文字贴顶）
    var center: Bool = false
    /// align-items: baseline（首行基线对齐，`.rc .kv` / `.sec`；`.stType` 已把基线参考线挪到 CSS 的位置）。优先于 center。
    var baseline: Bool = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ws = widths(proposal.width, subviews)
        var h: CGFloat = 0
        if baseline {
            let (above, below) = baselineExtents(ws, subviews)
            h = above + below
        } else {
            for (i, sv) in subviews.enumerated() {
                h = max(h, sv.sizeThatFits(ProposedViewSize(width: ws[i], height: nil)).height)
            }
        }
        let total = ws.reduce(0, +) + gap * CGFloat(max(0, subviews.count - 1))
        return CGSize(width: proposal.width ?? total, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ws = widths(bounds.width, subviews)
        let n = subviews.count
        let used = ws.reduce(0, +) + gap * CGFloat(max(0, n - 1))
        let extra = n > 1 ? max(0, bounds.width - used) / CGFloat(n - 1) : 0
        let above = baseline ? baselineExtents(ws, subviews).above : 0
        var x = bounds.minX
        for (i, sv) in subviews.enumerated() {
            let p = ProposedViewSize(width: ws[i], height: nil)
            let y: CGFloat
            if baseline {
                y = bounds.minY + above - sv.dimensions(in: p)[VerticalAlignment.firstTextBaseline]
            } else {
                let h = sv.sizeThatFits(p).height
                y = center ? bounds.midY - h / 2 : bounds.minY
            }
            sv.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: p)
            x += ws[i] + gap + extra
        }
    }

    /// 基线对齐时一行的上半（最高的「顶到首行基线」）与下半（最深的「首行基线到底」）。
    private func baselineExtents(_ ws: [CGFloat], _ subviews: Subviews) -> (above: CGFloat, below: CGFloat) {
        var above: CGFloat = 0, below: CGFloat = 0
        for (i, sv) in subviews.enumerated() {
            let d = sv.dimensions(in: ProposedViewSize(width: ws[i], height: nil))
            let b = d[VerticalAlignment.firstTextBaseline]
            above = max(above, b)
            below = max(below, d.height - b)
        }
        return (above, below)
    }

    /// Flexbox §9.7（只有 shrink、只有 min 约束）。
    /// 下限 = 报的 min-content + 0.5（不超过 max-content）：报的是 CoreText 量的字宽，SwiftUI 排同一段字实际要的可能多一丝
    /// （62 英文稿「Statement」键被收到 37.66 后，句尾隐形的 greedyTail 折到第二行，行高多出一个键行 19.3 —— 11-10 探针
    /// `STReceiptKVProbeTests` 量出 kv 行 47.67 vs 单行 29.67，差一个键行而不是一个值行）。多 0.5 对值那格只少 0.5，看不出。
    /// V2B（11-11）起 kv 的键照 kit.css 末尾 `flex: none; white-space: nowrap` 不报 min-content、不再收窄，上面那一例不会再出；
    /// 这 0.5 今天护的是 kv 的值那格和别的报了 min-content 的 STFlexRow 子项（小票 meta 行、黑块 cap 等）。
    static let minSlack: CGFloat = 0.5

    func widths(_ W: CGFloat?, _ subviews: Subviews) -> [CGFloat] {
        let bases = subviews.map { $0.sizeThatFits(.unspecified).width }
        guard let W, !bases.isEmpty else { return bases }
        let avail = W - gap * CGFloat(bases.count - 1)
        if bases.reduce(0, +) <= avail { return bases }
        let mins = subviews.indices.map { i -> CGFloat in
            guard let m = subviews[i][STMinContentWidthKey.self] else { return bases[i] }
            return min(m + Self.minSlack, bases[i])
        }
        var target = bases
        var frozen = Array(repeating: false, count: bases.count)
        for _ in 0..<bases.count + 1 {
            var used: CGFloat = 0, scaled: CGFloat = 0
            for i in bases.indices {
                if frozen[i] { used += target[i] } else { used += bases[i]; scaled += bases[i] }
            }
            guard scaled > 0 else { break }
            let free = avail - used
            var violation: CGFloat = 0
            var clamped = Array(repeating: false, count: bases.count)
            for i in bases.indices where !frozen[i] {
                let t = bases[i] + free * bases[i] / scaled
                if t < mins[i] { target[i] = mins[i]; violation += mins[i] - t; clamped[i] = true } else { target[i] = t }
            }
            if violation > 0 {
                for i in bases.indices where clamped[i] { frozen[i] = true }
            } else {
                break
            }
        }
        return target
    }
}
