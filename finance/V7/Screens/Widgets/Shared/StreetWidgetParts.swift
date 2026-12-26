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

extension View {
    /// 小组件根：内容按自己的高度从上往下排（CSS 块级流），比小组件高就从底边裁掉（系统切 / 画廊切），
    /// ⛔ 不压缩、不居中 —— `frame(minHeight: 0…)` 让外框永远等于小组件的大小、内容贴顶。
    func wgRoot() -> some View {
        self
            .multilineTextAlignment(.leading)   // 画廊里外面包了 Link，Link 的标签默认把多行字居中
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, WG.padV)
            .padding(.horizontal, WG.padH)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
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
    var lit: Bool
    var dim: Bool
    let english: Bool

    var body: some View {
        VStack(spacing: 3) {
            STIcon(icon, size: 13, strokeWidth: 2.6)
                .foregroundStyle(dim && !lit ? WG.dimInk : ST.Color.black)
                .frame(width: 20, height: 20)
                .background(lit ? ST.Color.lime : (dim ? WG.line : ST.Color.white))
            WGFitText(text: name, types: english
                        ? [.sans(.black, 7.5, lh: 1, em: 0.02), .sans(.black, 6.5, lh: 1), .sans(.black, 5.5, lh: 1)]
                        : [.sans(.black, 9, lh: 1, em: 0.08), .sans(.black, 7.5, lh: 1), .sans(.black, 6.5, lh: 1)],
                      color: WG.ink, alignment: .center)
                .padding(.horizontal, -3)   // 店名可以压进 2px 的 padding 和半条边（CSS 里 b 本来就会溢出 .wshop 的内容区）
            WGFitText(text: amount, types: [.display(10, lh: 1), .display(8.5, lh: 1), .display(7, lh: 1)],
                      color: lit ? WG.ink : WG.ink2, alignment: .center).privacySensitive()
        }
        // border-box：边 2 + padding 6 / 2 / 5
        .padding(.top, 8)
        .padding(.bottom, 7)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .background(WG.tile)
        .overlay { border }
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

/// `.wshops { flex; gap 6 }`：一排小招牌，各自点进那家店（`link` 给出每家的深链）。
struct WGShopRow: View {
    let shops: [StreetWidgetSnapshot.ShopMini]
    let currency: String
    let lang: String
    /// nil = 招牌下面印金额；否则印这句（「记一笔」里是「进店」）。
    var caption: String?
    let link: (StreetWidgetSnapshot.ShopMini) -> URL

    var body: some View {
        let en = StreetWidgetCopy.isEnglish(lang)
        HStack(alignment: .top, spacing: 6) {
            ForEach(shops) { m in
                Link(destination: link(m)) {
                    WGShopTile(icon: m.iconName, name: StreetWidgetCopy.shopName(m, lang),
                               amount: caption ?? StreetWidgetCopy.shopAmount(m, currency: currency),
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
        let left = StreetWidgetCopy.powerLeft(power, currency: currency, lang: lang)
        VStack(spacing: 4) {
            STSegments(on: power.segmentsOn, total: 20, height: 8, gap: 2,
                       onColor: power.state == "low" ? ST.Color.orange : ST.Color.lime, offColor: WG.segOff)
            ViewThatFits(in: .horizontal) {
                capRow(left, StreetWidgetCopy.powerRight(power, currency: currency, lang: lang, withPace: true))
                capRow(left, StreetWidgetCopy.powerRight(power, currency: currency, lang: lang, withPace: false))
                HStack(spacing: 8) {
                    WGCapText(cap: left).stClipLine()
                    WGCapText(cap: StreetWidgetCopy.powerRight(power, currency: currency, lang: lang, withPace: false))
                        .stClipLine(alignment: .trailing)
                }
            }
        }
    }

    private func capRow(_ l: StreetWidgetCopy.Cap, _ r: StreetWidgetCopy.Cap) -> some View {
        HStack(spacing: 8) {
            WGCapText(cap: l).fixedSize()
            Spacer(minLength: 0)
            WGCapText(cap: r).fixedSize()
        }
    }
}

/// 一句 cap：灰字，`bold` 那一段提亮（.cap b）。`wraps` = 放不下就在自己那段里折行（本月已花的 cap，见 `WGSpaceBetween`）。
struct WGCapText: View {
    let cap: StreetWidgetCopy.Cap
    var wraps: Bool = false
    var body: some View {
        Self.text(cap)
            .stType(.mono(9, lh: 1.6))
            .lineLimit(wraps ? nil : 1)
            .privacySensitive()   // 电力剩 £318 之类带钱数：锁屏「锁定时隐藏」打码（1.0 的规矩，金额一律挂；K3 发现 v7 一处没挂，总控 11-09 补）
    }

    static func text(_ cap: StreetWidgetCopy.Cap) -> Text {
        guard let b = cap.bold, let r = cap.text.range(of: b) else {
            return Text(verbatim: cap.text).foregroundStyle(WG.ink2)
        }
        // Text + Text 在 iOS 26 起弃用（SDK 原话：用 Text 的字符串插值），照新写法拼
        let head = Text(verbatim: String(cap.text[..<r.lowerBound])).foregroundStyle(WG.ink2)
        let mid = Text(verbatim: b).foregroundStyle(WG.ink)
        let tail = Text(verbatim: String(cap.text[r.upperBound...])).foregroundStyle(WG.ink2)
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

    var body: some View {
        VStack(spacing: 4) {
            STSegments(on: power.segmentsOn, total: 20, height: 8, gap: 2,
                       onColor: power.state == "low" ? ST.Color.orange : ST.Color.lime, offColor: WG.segOff)
            WGSpaceBetween {
                WGCapText(cap: StreetWidgetCopy.monthPowerLeft(power, currency: currency, lang: lang), wraps: true)
                WGCapText(cap: StreetWidgetCopy.monthPowerRight(power, lang: lang), wraps: true)
            }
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

// MARK: - .counters（钱庄三个柜台）

/// `.wg .c { #1A1A1E; border 2px #3A3A40; padding 8px 8px 9px }`
/// `small { 400 8px/1 mono; .16em; lime }`、`b { Anton 22px/1; margin-top 6 }`、`span { 400 8px/1.4 mono; #BDBDB5; margin-top 3; nowrap; overflow hidden }`
/// 稿图的三个柜台是 CSS grid `repeat(3, 1fr)`，nowrap 的小字把列撑宽、整排顶出小组件右边 10pt（70 稿，中英都是）。
/// 这里三列等宽、不出框：小字给几档候选（每档一到三行，从「一行整句」到「拆成几行」），第一档放得下的用；
/// 三个柜台一样高（CSS grid 的 stretch）由外面的 HStack 管。
struct WGCounter: View {
    let labels: [String]
    let amount: String
    /// 候选：每一档是几行字。
    let lines: [[String]]
    /// 英文（第五轮 R5A · 稿图 70 英文，kit.css 1381–1384）：小字放不下就自然折行（`.wg .c span { white-space: normal }`，
    /// 三格一样宽、不把第三格挤出去），标签字距 .08em（`.wg .c small { letter-spacing: .08em }`）。中文照旧：一行放不下按候选拆行。
    var english = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WGFitLine(texts: labels, type: .mono(8, lh: 1, em: english ? 0.08 : 0.16), color: ST.Color.lime)
            WGFitText(text: amount, types: [.display(22, lh: 1), .display(18, lh: 1), .display(15, lh: 1)], color: WG.ink).privacySensitive()
                .padding(.top, 6)
            if english {
                // 一行的那一档（候选第一档）整句交给系统折行：稿图英文「4 IOUs · I owe / £300」「pay · transfer · / interest」。
                // 靠左（三个柜台外面各包了一层 Link，Link 的标签默认把多行字居中 —— 第一版实拍就是居中的）。
                STText(lines.first?.joined(separator: " ") ?? "", .mono(8, lh: 1.4), color: WG.ink2)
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
