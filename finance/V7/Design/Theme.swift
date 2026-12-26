//
//  Theme.swift
//  v7 设计层 · 修饰符、形状、底纹、语言开关
//
//  kit.css 里反复出现的几样东西：粗黑边、偏移实色阴影（不是模糊阴影）、右上切角、
//  小票锯齿底（mask）、半调点底、135° 斜纹、横向条纹（遮阳棚 / 人行道）、虚线边。
//

import SwiftUI

// MARK: - 语言

/// 组件里按语言收缩（kit.css 最后一节 `html[lang="en"]`）用的开关。
/// 默认跟 `AppLanguage.current`（P0-A 之后只会是 zh-Hans / en）；画廊和自检可以用环境值钉死。
struct STEnglishKey: EnvironmentKey {
    static var defaultValue: Bool { ST.isEnglish }
}

extension EnvironmentValues {
    var stEnglish: Bool {
        get { self[STEnglishKey.self] }
        set { self[STEnglishKey.self] = newValue }
    }
}

/// 在不在底部弹层里（kit.css `.sheet …` 的那一串覆盖：字段、键盘、列表、纸白钮在弹层里换色）。
struct STInSheetKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var stInSheet: Bool {
        get { self[STInSheetKey.self] }
        set { self[STInSheetKey.self] = newValue }
    }
}

extension ST {
    /// 只给测试 / 画廊用的语言覆盖：nil = 跟 `AppLanguage.current`。（不碰 AppLanguage 的存储，P0-A 合流前后都一样。）
    nonisolated(unsafe) static var languageOverride: Bool? = nil
    /// 当前是不是英文（组件外用；组件内读 `@Environment(\.stEnglish)`）。
    static var isEnglish: Bool { languageOverride ?? AppLanguage.current.hasPrefix("en") }
    /// 设计层自己的两语文案（只给组件内部的固定字用；屏幕文案走 `L()`）。英文那半换直引号（见 `straightQuotes`）。
    static func t(_ zh: String, _ en: String, _ english: Bool) -> String { english ? straightQuotes(en) : zh }
    /// 同上，按当前语言（画廊示例数据用）。
    static func t(_ zh: String, _ en: String) -> String { t(zh, en, isEnglish) }

    /// 英文用直引号：’ ‘ → '，“ ” → "（D2）。英文也用 Noto Sans SC 排，它的这四个弯引号是全角字形，排出来有空隙
    /// （U2 实拍「Nando’ s」「“Starbucks 32” :」）；稿图英文版同样在翻译后统一换掉（mockups/i18n.js `fixq`，它只换 ’ “ ”，
    /// ‘ 一并换是因为它在 Noto 里同样全角）。只给英文串用：中文里的 “ ” 本来就该是全角。
    static func straightQuotes(_ s: String) -> String {
        guard s.unicodeScalars.contains(where: { (0x2018...0x201D).contains($0.value) }) else { return s }
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            switch u.value {
            case 0x2018, 0x2019: out.append("'")
            case 0x201C, 0x201D: out.append("\"")
            default: out.append(u)
            }
        }
        return String(out)
    }
}

// MARK: - 修饰符

extension View {
    /// letter-spacing: <em>em ⇒ .tracking(em × size)
    func stTracking(_ em: CGFloat, size: CGFloat) -> some View {
        tracking(em * size)
    }

    /// border: <width>px solid <color>（box-sizing: border-box ⇒ 边画在框里面）
    func stBorder(_ width: CGFloat = 3, _ color: Color = ST.Color.black) -> some View {
        overlay(Rectangle().strokeBorder(color, lineWidth: width))
    }

    /// 虚线边（border-style: dashed）：四条边各自从角起画，角上总是一段实线（Chrome 的画法）。
    func stDashedBorder(_ width: CGFloat, _ color: Color) -> some View {
        overlay(STDashedRect(lineWidth: width).fill(color))
    }

    /// --shadow-pop：6px 6px 0，夜街 lime / 白天 #0C0C0E。
    func stPopShadow(_ offset: CGFloat = 6) -> some View {
        stHardShadow(ST.Color.popShadow, offset)
    }

    /// --shadow-blk：6px 6px 0 #000（白天 #0C0C0E）。
    func stBlackShadow(_ offset: CGFloat = 6) -> some View {
        stHardShadow(ST.Color.blackShadow, offset)
    }

    /// 任意颜色、任意偏移的硬阴影：同形状的实色矩形，往右下挪，压在自己后面。
    func stHardShadow(_ color: Color, _ dx: CGFloat, _ dy: CGFloat? = nil) -> some View {
        background(alignment: .topLeading) {
            Rectangle().fill(color).offset(x: dx, y: dy ?? dx)
        }
    }

    /// clip-path: polygon(0 0, calc(100% - 12px) 0, 100% 12px, 100% 100%, 0 100%) —— 右上切角。
    /// 先压成一层再裁（compositingGroup）：不然底色和边各自被裁、斜边上抗锯齿会把底色透出一条细线。
    func stCutCorner(_ cut: CGFloat = 12) -> some View {
        compositingGroup().clipShape(STCutCornerShape(cut: cut))
    }

    /// 透明扩触区到 44pt：只改命中形状，不改布局和视觉。
    func stTouchTarget(min: CGFloat = 44) -> some View {
        contentShape(STMinHitShape(minSide: min))
    }

    /// white-space: nowrap; overflow: hidden —— 一行、超出直接裁掉（CSS 没写 text-overflow，不出省略号）。
    /// 只裁左右：行高 1 的字，p / y / g 的字尾伸出行盒，原来的 `.clipped()` 把上下也裁了（146 英「Try the Keeper online」的 y、p 少一截）。
    /// 行的位置、间距不动，只是字尾露出来（`STSideClip`）。
    func stClipLine(alignment: Alignment = .leading) -> some View {
        fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: alignment)
            .clipShape(STSideClip())
    }

    /// CSS `vertical-align: middle`（行内块放在一行 Noto Sans SC 字里，例：小票行名字后面的「补记」标签）：
    /// 盒子的中线对齐「基线上方半个 x-height」（Noto Sans SC 的 x-height = 0.543em）。
    /// 放进 `HStack(alignment: .firstTextBaseline)` 里用；行盒会被它撑高（和 Chrome 一样）。
    func stInlineMiddle(_ parentFontSize: CGFloat, xHeight: CGFloat = 0.543) -> some View {
        alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.center] + parentFontSize * xHeight / 2 }
    }

    /// 按条件套修饰（只在组件内部用，别在会频繁切换的分支上用：会换视图身份）。
    @ViewBuilder
    func stIf<V: View>(_ cond: Bool, _ transform: (Self) -> V) -> some View {
        if cond { transform(self) } else { self }
    }
}

// MARK: - 形状

/// 右上切角（.bt / .wg .big）。
struct STCutCornerShape: Shape {
    var cut: CGFloat = 12
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - cut, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + cut))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// 命中形状：小于 minSide 的边对称外扩到 minSide。
struct STMinHitShape: Shape {
    var minSide: CGFloat
    func path(in r: CGRect) -> Path {
        Path(r.insetBy(dx: -max(0, (minSide - r.width) / 2), dy: -max(0, (minSide - r.height) / 2)))
    }
}

/// 小票锯齿底（.rc / .stmt 的 mask）：
/// `linear-gradient(#000 0 0) top/100% calc(100% - 7px) no-repeat,
///  conic-gradient(from -45deg at bottom, #0000, #000 1deg 89deg, #0000 90deg) bottom/12px 7px repeat-x`
/// ⇒ 底下 7px 一条，12px 一齿，齿尖朝下落在每格正中、齿根在格边离底 6px；
///    `bottom` 只给了纵向 ⇒ 横向居中：正中那格的中心对齐宽度的一半。
struct STZigzagBottom: Shape {
    var toothWidth: CGFloat = 12
    var bandHeight: CGFloat = 7
    func path(in r: CGRect) -> Path {
        let w = toothWidth, half = toothWidth / 2
        let depth = min(half, bandHeight)                 // 齿高：45° 斜边 ⇒ 半格宽 6（band 7 的顶上 1px 在格边是满的）
        let rootY = r.maxY - depth
        // 正中那格的左边界 = W/2 − 6 ⇒ 相位
        var phase = (r.width / 2 - half).truncatingRemainder(dividingBy: w)
        if phase < 0 { phase += w }
        func y(_ x: CGFloat) -> CGFloat {
            var u = (x - phase).truncatingRemainder(dividingBy: w)
            if u < 0 { u += w }
            return rootY + min(u, w - u) * depth / half
        }
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: y(r.width)))
        // 从右往左走一遍所有拐点（格边 = 齿根，格心 = 齿尖）
        let jMax = Int(((r.width - phase) / half).rounded(.down))
        let jMin = Int(((0 - phase) / half).rounded(.up))
        if jMax >= jMin {
            for j in stride(from: jMax, through: jMin, by: -1) {
                let x = phase + CGFloat(j) * half
                if x > 0 && x < r.width { p.addLine(to: CGPoint(x: r.minX + x, y: y(x))) }
            }
        }
        p.addLine(to: CGPoint(x: r.minX, y: y(0)))
        p.closeSubpath()
        return p
    }
}

/// Chrome（Blink StrokeData）画 dashed 边的段长 / 间隔：
///   线宽 < 3：段 = 3 × 线宽、间隔目标 = 2 × 线宽；3 ≤ 线宽 < 6：段 = 2 × 线宽、间隔目标 = 1 × 线宽；
///   再按 SelectBestDashGap 选段数，让两头都是整段、间隔最接近目标（稿图实测：2px 虚线 342pt 长 = 35 段，段 6、间隔 3.88）。
enum STDash {
    static func pattern(lineWidth w: CGFloat) -> (dash: CGFloat, gap: CGFloat) {
        if w < 3 { return (3 * w, 2 * w) }
        if w < 6 { return (2 * w, w) }
        return (2 * w, 2 * w)
    }
    /// 一条长 length 的边上，各段的起点与段长（两头都是整段）。
    static func segments(length: CGFloat, dash: CGFloat, gap: CGFloat) -> [(CGFloat, CGFloat)] {
        if length < 2 * dash + gap { return [(0, length)] }    // 放不下两段一隔：画实线（16pt 的章格正好放下 2 段：角上两截，稿图实测）
        let minN = ((length + gap) / (dash + gap)).rounded(.down)
        let maxN = minN + 1
        let minGap = minN > 1 ? (length - minN * dash) / (minN - 1) : .infinity
        let maxGap = (length - maxN * dash) / (maxN - 1)
        let useMax = maxGap > 0 && abs(maxGap - gap) < abs(minGap - gap)
        let n = Int(useMax ? maxN : minN), g = useMax ? maxGap : minGap
        return (0..<n).map { (CGFloat($0) * (dash + g), dash) }
    }
}

/// 虚线框（border-style: dashed）：四边各自按 STDash 排段，两头的段贴着角 —— 角上永远是实的。
struct STDashedRect: Shape {
    var lineWidth: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        let lw = lineWidth
        let (d, g) = STDash.pattern(lineWidth: lw)
        for (s, l) in STDash.segments(length: r.width, dash: d, gap: g) {
            p.addRect(CGRect(x: r.minX + s, y: r.minY, width: l, height: lw))
            p.addRect(CGRect(x: r.minX + s, y: r.maxY - lw, width: l, height: lw))
        }
        for (s, l) in STDash.segments(length: r.height, dash: d, gap: g) {
            let y0 = max(r.minY + lw, r.minY + s), y1 = min(r.maxY - lw, r.minY + s + l)
            if y1 > y0 {
                p.addRect(CGRect(x: r.minX, y: y0, width: lw, height: y1 - y0))
                p.addRect(CGRect(x: r.maxX - lw, y: y0, width: lw, height: y1 - y0))
            }
        }
        return p
    }
}

/// 一条横虚线（border-bottom / border-top: 2px dashed）或点线（1px dotted：dotted = true，段 = 间隔 = 线宽）。
struct STDashLine: View {
    var color: Color
    var width: CGFloat = 2
    var dotted: Bool = false
    var body: some View {
        Canvas { ctx, size in
            let (d, g) = dotted ? (width, width) : STDash.pattern(lineWidth: width)
            let segs = dotted
                ? stride(from: CGFloat(0), to: size.width, by: d + g).map { ($0, min(d, size.width - $0)) }
                : STDash.segments(length: size.width, dash: d, gap: g)
            var path = Path()
            for (x, l) in segs { path.addRect(CGRect(x: x, y: 0, width: l, height: width)) }
            ctx.fill(path, with: .color(color))
        }
        .frame(height: width)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 底纹

/// 半调点底：`radial-gradient(<color> .9px, transparent 1.1px); background-size: 7px 7px`
/// ⇒ 每 7×7 一格，格心一个半径约 1px 的点。
struct STHalftone: View {
    var color: Color
    var spacing: CGFloat = 7
    var radius: CGFloat = 1.0
    var body: some View {
        Canvas { ctx, size in
            var path = Path()
            var y = spacing / 2
            while y < size.height + spacing {
                var x = spacing / 2
                while x < size.width + spacing {
                    path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                    x += spacing
                }
                y += spacing
            }
            ctx.fill(path, with: .color(color))
        }
        .allowsHitTesting(false)
    }
}

/// 135° 斜纹：`repeating-linear-gradient(135deg, a 0 <w>px, b <w>px <2w>px)`。
/// 渐变线朝右下，起点在左上角的投影 ⇒ t = (x + y) / √2，floor(t / w) 偶数 = a，奇数 = b。
struct STStripes: View {
    var a: Color
    var b: Color
    var width: CGFloat = 7
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(b))
            let s2 = CGFloat(2).squareRoot()
            let step = width * s2          // 沿 x 轴量的条宽
            let total = size.width + size.height
            var path = Path()
            var k: CGFloat = 0
            while k * step < total + step {
                let c0 = 2 * k * step, c1 = c0 + step      // x + y ∈ [c0, c1) 是 a
                path.move(to: CGPoint(x: c0, y: 0))
                path.addLine(to: CGPoint(x: c1, y: 0))
                path.addLine(to: CGPoint(x: c1 - total, y: total))
                path.addLine(to: CGPoint(x: c0 - total, y: total))
                path.closeSubpath()
                k += 1
            }
            ctx.clip(to: Path(CGRect(origin: .zero, size: size)))
            ctx.fill(path, with: .color(a))
        }
        .allowsHitTesting(false)
    }
}

/// 竖条纹：`repeating-linear-gradient(90deg, a 0 <w>px, b <w>px <2w>px)`（遮阳棚、人行道）。
struct STBands: View {
    var a: Color
    var b: Color
    var width: CGFloat
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(b))
            var path = Path()
            var x: CGFloat = 0
            while x < size.width {
                path.addRect(CGRect(x: x, y: 0, width: min(width, size.width - x), height: size.height))
                x += width * 2
            }
            ctx.fill(path, with: .color(a))
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 光晕（box-shadow: 0 0 <blur>px rgba(...)）

extension View {
    /// 发光：CSS `box-shadow: 0 0 <blur>px <color>`。CSS 的 blur 半径 ≈ 2σ，SwiftUI 的 radius 取 σ ⇒ blur / 2。
    func stGlow(_ color: Color, blur: CGFloat) -> some View {
        shadow(color: color, radius: blur / 2)
    }
}

/// 只裁左右的剪裁形状：宽 = 视图的宽，上下各放开一个视图高（字尾、字头伸出行盒也看得见）。
struct STSideClip: Shape {
    func path(in rect: CGRect) -> Path {
        Rectangle().path(in: rect.insetBy(dx: 0, dy: -rect.height))
    }
}
