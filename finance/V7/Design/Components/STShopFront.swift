//
//  STShopFront.swift —— kit.js `shop({ cat, amt, times, state, flag, deco, left, win })` / kit.css `.shop`
//
//  .shop { width: 78px; background: --black; color: --white; border: 3px solid #4A4A52; padding: 10px 4px 0;
//          display: flex; flex-direction: column; align-items: center; gap: 5px }
//  .shop .awn { left: -3px; right: -3px; top: -11px; height: 11px; border: 2px solid --black;
//               background: repeating-linear-gradient(90deg, #6A6A72 0 7px, #2A2A2E 7px 14px) }      ← 遮阳棚
//  .shop .ic { 30×30; background: --white; color: --black }  svg 18×18 stroke 2.4
//  .shop .nm { font: 900 12px/1; letter-spacing: .12em }                   英文 9px / .04em
//  .shop .amt { font: 400 20px/1 Anton; letter-spacing: .01em }     放不下牌子就缩小（550，`STShopAmount`；放得下的不变）
//  .shop .of { font: 400 8px/1.4 mono; color: #A9A8A1; letter-spacing: .02em; min-height: 11px; nowrap }
//  .shop .left { font: 700 8px/1.4 mono; color: --lime; letter-spacing: .04em; margin-top: -3px }   ← 定了额度才有「剩 £X」
//  .shop .win { margin-top: 4px; width: calc(100% + 8px); height: 22px; background: #141418; border-top: 3px solid #4A4A52;
//               display: flex; gap: 4px; padding: 4px 8px 0 }   .win i { flex: 1; background: #202026 }   ← 橱窗两格
//  .shop .win .wd { left: 50%; top: 3px; margin-left: -8px; 16×16; color: #777 }  svg 16 stroke 2.4 ← 橱窗里摆的一样
//  .lit：边 / 棚 / 图标块荧光黄；.win { border-top-color: --lime; background: #1C2200 }；
//        .win i { background: --lime; box-shadow: 0 0 14px rgba(216,255,42,.55) }；.win .wd { color: #0C0C0E }
//  .dim：border #333 dashed；.ic #3A3A40 / #999；.nm .amt #777；.win { border-top-color: #333 }
//  .low：.left 橙。  .out：border #333；底 135° 斜纹 #111 / #1B1B1F 7px；.ic #2A2A2E / #555；.nm .amt .left #666
//  .fixed：border #4A4A52；.ic --white
//  .flag { top: -24px; right: -8px }（一张 tg）   .neon { top: -34px; left: -8px; 黑底荧光黄字 2px 荧光黄边; padding 3px 6px;
//          font: 700 9px/1 mono; letter-spacing: .24em; rotate(-4deg); 外发光 12px .5 + 内发光 6px .3 }
//  白天（[data-theme="light"]，同特异度后写的赢，逐条合成后的终值）：
//    .shop { background: #FFFFFF; color: --black; border-color: #B9B6AD }   .awn 斜条 #B9B6AD / #EDEBE4（.lit 仍是荧光黄 / 黑）
//    .ic { background: --black; color: #FFFFFF }（.fixed 也是黑：白天那条后写）   .of #6A6A70   .left --lime-text
//    .win { background: #D6D4CC; border-top-color: #B9B6AD }  .win i #EDEBE4   .win .wd #8B8A85
//    .lit { border-color: --black }  .lit .ic 荧光黄 / 黑  .lit .win { background: #FFFFFF; border-top-color: --black }
//    .lit .win i { background: --lime; box-shadow: 0 0 10px rgba(216,255,42,.9) }  .lit .win .wd #0C0C0E
//    .dim { border-color: #C9C6BD }  .dim .ic #E3E1D9 / #8B8A85  .dim .nm .amt #9A9890
//    .out { 斜纹 #F1EFE8 / #FFFFFF; border-color: #C9C6BD }  .out .ic #E3E1D9 / #8B8A85  .out .nm .amt .left #9A9890
//    .neon { background: #FFFFFF; color: --lime-text; border-color: --lime-text; box-shadow: 0 0 10px rgba(216,255,42,.8) }
//  坐标：.awn / .flag / .neon 都相对店的 padding box（边内 3px）定位，照算到边框盒坐标。
//

import SwiftUI

/// 店面的状态（kit.js shop 的 state 类；默认 = 本月来过）。
enum STShopState: Hashable, Sendable {
    case normal     // 本月来过
    case lit        // 今天来过：灯亮
    case dim        // 本月还没来过：虚线
    case fixed      // 房租这类自动打小票的
    case low        // 额度快见底：「剩」那行变橙
    case out        // 额度见底：斜纹、招牌熄灭
}

struct STShopFrontModel: Hashable, Identifiable, Sendable {
    var id: String
    var icon: String
    var name: String
    var amount: String
    var times: String
    /// `times` 比牌子里面（店面宽 − 两边各 3 的边）还宽时改写的短句（只有「电费 · 今天到日子」这种前半句是账单名的才有：只写「今天到日子」）；nil = 一律写全。
    /// 读屏标签仍用全句（`times`）。
    var timesShort: String?
    var state: STShopState = .normal
    /// 右上角的小标签（「固定」paper /「到日子了」orange …）
    var flag: String?
    var flagStyle: STTag.Style = .paper
    /// 霓虹 OPEN 牌（kit.js deco: 'neon'）
    var neon: Bool = false
    /// 定了额度才有的「剩 £78」
    var left: String?
    /// 橱窗里摆的那一样（STIcon 名；街上的东西「橱窗」位）
    var window: String?

    init(id: String, icon: String, name: String, amount: String, times: String, timesShort: String? = nil, state: STShopState = .normal,
         flag: String? = nil, flagStyle: STTag.Style = .paper, neon: Bool = false, left: String? = nil, window: String? = nil) {
        self.id = id; self.icon = icon; self.name = name; self.amount = amount; self.times = times; self.timesShort = timesShort; self.state = state
        self.flag = flag; self.flagStyle = flagStyle; self.neon = neon; self.left = left; self.window = window
    }

    /// 稿图那套店的简写。
    init(_ cat: STShopCat, amount: String, times: String, timesShort: String? = nil, state: STShopState = .normal, flag: String? = nil,
         flagStyle: STTag.Style = .paper, neon: Bool = false, left: String? = nil, window: String? = nil, english: Bool = ST.isEnglish) {
        self.init(id: cat.rawValue, icon: cat.icon, name: cat.name(english: english), amount: amount, times: times, timesShort: timesShort, state: state,
                  flag: flag, flagStyle: flagStyle, neon: neon, left: left, window: window)
    }
}

struct STShopFront: View {
    var model: STShopFrontModel

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme
    /// 店面宽（窄屏上放不下三家整块时 78 → 72 / 70，见 `STShopFit`）；默认 78。
    @Environment(\.stShopMetrics) private var metrics

    init(model: STShopFrontModel) { self.model = model }

    static let timesType = STType.mono(8, lh: 1.4, em: 0.02)

    /// `.of` 那行字：全句比牌子里面（店面宽 − 两边各 3）宽、又有短句（`timesShort`）时只写短句，放得下照旧写全。
    /// 留 0.5 的余量：量出来的宽带着最后一个字后面的字距（mono 8 × .02 = 0.16，看不见），402 中文「电费 · 今天到日子」量出来正好 72.0 = 牌子里面的宽、字是放得下的，不该换。
    static let timesSlack: CGFloat = 0.5
    static func timesLine(_ model: STShopFrontModel, shopWidth: CGFloat) -> String {
        guard let short = model.timesShort, STMeasure.width(model.times, timesType) > shopWidth - 6 + timesSlack else { return model.times }
        return short
    }

    var body: some View {
        let light = scheme == .light
        VStack(spacing: 0) {
            // .ic
            STIcon(model.icon, size: 18, strokeWidth: 2.4)
                .foregroundStyle(icFG)
                .frame(width: 30, height: 30)
                .background(icBG)
            // .nm
            Text(verbatim: model.name)
                .stType(.sans(.black, en ? 9 : 12, lh: 1, em: en ? 0.04 : 0.12))
                .foregroundStyle(nameColor)
                .fixedSize()
                .padding(.top, 5)
            // .amt
            STShopAmount(text: model.amount, color: nameColor, shopWidth: metrics.shopWidth)
                .padding(.top, 5)
            // .of
            Text(verbatim: Self.timesLine(model, shopWidth: metrics.shopWidth))
                .stType(Self.timesType)
                .foregroundStyle(light ? ST.Color.hex(0x6A6A70) : ST.Color.hex(0xA9A8A1))
                .fixedSize()
                .frame(width: 64, height: 11.2)
                .padding(.top, 5)
            // .left
            if let left = model.left {
                STShopLeftLine(text: left, color: leftColor, shopWidth: metrics.shopWidth)
                    .padding(.top, 2)
            }
            window.padding(.top, 9)
        }
        .padding(.top, 13)
        .padding(.horizontal, 3)
        .padding(.bottom, 3)
        .frame(width: metrics.shopWidth)
        .background { shopBackground }
        .overlay { shopBorder }
        .overlay(alignment: .topLeading) { awning.offset(y: -8) }
        .overlay(alignment: .topTrailing) {
            if let flag = model.flag { STTag(flag, style: model.flagStyle).fixedSize().offset(x: 5, y: -21) }
        }
        .overlay(alignment: .topLeading) {
            if model.neon { neon.offset(x: -5, y: -31) }
        }
    }

    // MARK: 部件

    private var window: some View {
        let s = model.state
        let light = scheme == .light
        let lit = s == .lit
        let winBG: Color = light ? (lit ? ST.Color.pureWhite : ST.Color.hex(0xD6D4CC)) : (lit ? ST.Color.hex(0x1C2200) : ST.Color.hex(0x141418))
        let winTop: Color = light ? (lit ? ST.Color.black : ST.Color.hex(0xB9B6AD))
                                  : (lit ? ST.Color.lime : (s == .dim ? ST.Color.hex(0x333333) : ST.Color.hex(0x4A4A52)))
        let pane: Color = lit ? ST.Color.lime : (light ? ST.Color.hex(0xEDEBE4) : ST.Color.hex(0x202026))
        let glow: (Color, CGFloat)? = lit ? (light ? (ST.Color.hex(0xD8FF2A, 0.9), 10) : (ST.Color.hex(0xD8FF2A, 0.55), 14)) : nil
        return VStack(spacing: 0) {
            Rectangle().fill(winTop).frame(height: 3)
            HStack(spacing: 4) {
                ForEach(0..<2, id: \.self) { _ in
                    Rectangle().fill(pane)
                        .stIf(glow != nil) { $0.stGlow(glow!.0, blur: glow!.1) }
                }
            }
            .padding(.top, 4)
            .padding(.horizontal, 8)
            .frame(height: 19)
            .background(winBG)
            .overlay(alignment: .top) {
                if let w = model.window {
                    STIcon(w, size: 16, strokeWidth: 2.4)
                        .foregroundStyle(lit ? ST.Color.hex(0x0C0C0E) : (light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x777777)))
                        .padding(.top, 3)
                }
            }
        }
        .frame(width: metrics.shopWidth - 6, height: 22)   // 橱窗宽 = 店面宽 − 两边的边（3 + 3）
    }

    @ViewBuilder private var shopBackground: some View {
        let light = scheme == .light
        if model.state == .out {
            STStripes(a: light ? ST.Color.hex(0xF1EFE8) : ST.Color.hex(0x111111),
                      b: light ? ST.Color.pureWhite : ST.Color.hex(0x1B1B1F), width: 7)
        } else {
            light ? ST.Color.pureWhite : ST.Color.black
        }
    }

    @ViewBuilder private var shopBorder: some View {
        let light = scheme == .light
        switch model.state {
        case .lit: Rectangle().strokeBorder(light ? ST.Color.black : ST.Color.lime, lineWidth: 3)
        case .dim: Color.clear.stDashedBorder(3, light ? ST.Color.hex(0xC9C6BD) : ST.Color.hex(0x333333))
        case .out: Rectangle().strokeBorder(light ? ST.Color.hex(0xC9C6BD) : ST.Color.hex(0x333333), lineWidth: 3)
        default: Rectangle().strokeBorder(light ? ST.Color.hex(0xB9B6AD) : ST.Color.hex(0x4A4A52), lineWidth: 3)
        }
    }

    /// .awn：78 宽、11 高，2px 黑边，里面 7px 一条的竖条纹（条纹从 padding box 左边起）。
    private var awning: some View {
        let light = scheme == .light
        let lit = model.state == .lit
        let a: Color = lit ? ST.Color.lime : (light ? ST.Color.hex(0xB9B6AD) : ST.Color.hex(0x6A6A72))
        let b: Color = lit ? ST.Color.black : (light ? ST.Color.hex(0xEDEBE4) : ST.Color.hex(0x2A2A2E))
        return STBands(a: a, b: b, width: 7)
            .padding(2)
            .background(ST.Color.black)
            .frame(width: metrics.shopWidth, height: 11)
    }

    private var neon: some View {
        let light = scheme == .light
        let c: Color = light ? ST.Color.limeText : ST.Color.lime
        return Text(verbatim: "OPEN")
            .stType(.mono(9, bold: true, lh: 1, em: 0.24))
            .foregroundStyle(c)
            .fixedSize()
            .padding(.vertical, 5)
            .padding(.horizontal, 8)
            .background(light ? ST.Color.pureWhite : ST.Color.black)
            .overlay {
                if !light {
                    Rectangle().strokeBorder(ST.Color.hex(0xD8FF2A, 0.3), lineWidth: 4).blur(radius: 3).clipped()
                }
            }
            .stBorder(2, c)
            .stGlow(ST.Color.hex(0xD8FF2A, light ? 0.8 : 0.5), blur: light ? 10 : 12)
            .rotationEffect(.degrees(-4))
    }

    // MARK: 颜色

    private var icBG: Color {
        let light = scheme == .light
        switch model.state {
        case .lit: return ST.Color.lime
        case .dim: return light ? ST.Color.hex(0xE3E1D9) : ST.Color.hex(0x3A3A40)
        case .out: return light ? ST.Color.hex(0xE3E1D9) : ST.Color.hex(0x2A2A2E)
        default: return light ? ST.Color.black : ST.Color.white
        }
    }
    private var icFG: Color {
        let light = scheme == .light
        switch model.state {
        case .lit: return ST.Color.black
        case .dim: return light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x999999)
        case .out: return light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x555555)
        default: return light ? ST.Color.pureWhite : ST.Color.black
        }
    }
    private var nameColor: Color {
        let light = scheme == .light
        switch model.state {
        case .dim: return light ? ST.Color.hex(0x9A9890) : ST.Color.hex(0x777777)
        case .out: return light ? ST.Color.hex(0x9A9890) : ST.Color.hex(0x666666)
        default: return light ? ST.Color.black : ST.Color.white
        }
    }
    private var leftColor: Color {
        let light = scheme == .light
        switch model.state {
        case .low: return ST.Color.orange
        case .out: return light ? ST.Color.hex(0x9A9890) : ST.Color.hex(0x666666)
        default: return light ? ST.Color.limeText : ST.Color.lime
        }
    }
}

/// `.shop .amt`：Anton 20 的钱数。比牌子里面（店面宽 − 两边的边 3 + 3）再各留 2 点的空还宽，就整体缩到牌子里面再各留 2 的空（550：带三字码的少见币种，
/// 「STN 12,480」这一类；宽四：原来「不比牌子里面宽就不缩」，393 越南盾「VND 1,464,000」左右贴着黑框，放得下也要两边各留至少 2）；
/// 不比这个宽 = 原来那一个 `Text`（一个像素不变，英镑的数都远小于这个宽）。缩了的行高仍是 20，几家店的下一行还对得齐。
struct STShopAmount: View {
    var text: String
    var color: Color
    var shopWidth: CGFloat

    static let type = STType.display(20, lh: 1, em: 0.01)
    /// 牌子里面左右各让出的边（3）。
    static let borderInset: CGFloat = 3
    /// 字离黑框内沿至少留的空（2）：放得下也要留这么多，缩的时候缩到正好留这么多。
    static let airInset: CGFloat = 2

    /// 缩放比：不比「牌子里面 − 两边各 2」宽 = 1。
    static func scale(width: CGFloat, shopWidth: CGFloat) -> CGFloat {
        let room = shopWidth - 2 * borderInset - 2 * airInset
        guard width > room + 0.01 else { return 1 }
        return room / width
    }

    var body: some View {
        let w = STMeasure.width(text, Self.type)
        let k = Self.scale(width: w, shopWidth: shopWidth)
        if k >= 1 {
            Text(verbatim: text).stType(Self.type).foregroundStyle(color).fixedSize()
        } else {
            Text(verbatim: text).stType(Self.type).foregroundStyle(color).fixedSize()
                .scaleEffect(k)
                .frame(width: w * k, height: Self.type.lineBox)
        }
    }
}

/// `.shop .left`：「剩 £78」那一行（mono 8 粗、字距 .04em、居中在 64 宽 × 11.2 高里）。位数多时放不下牌子（宽二）：
/// ① 不比牌子里面（店面宽 − 6）再各留 2 的空宽 = 原来那个 `Text`（一个像素不变，英镑那套全在这一档）；
/// ② 去掉币种符号（同一张图上别处已经写着币种：「剩 VND 2,736,000」→「剩 2,736,000」）；
/// ③ 还放不下整行缩，最小 7 号（0.875）；④ 缩到 7 还放不下 = 只留数字那一段（「2,736,000」）再缩到放得下。读屏念带币种的原句。
enum STShopLeftFit {
    static let type = STType.mono(8, bold: true, lh: 1.4, em: 0.04)
    static let minScale: CGFloat = 7.0 / 8.0
    /// 牌子里面再各留的空。
    static let air: CGFloat = 2

    /// 去掉紧挨着第一个数字的币种符号 / 三字母代码（「VND 2,736,000」「£78」「HK$1,234」）；没有币种的原样返回。
    static func bare(_ text: String) -> String {
        guard let first = text.firstIndex(where: { $0.isNumber }) else { return text }
        func isCode(_ c: Character) -> Bool { c.isCurrencySymbol || (c.isASCII && c.isLetter && c.isUppercase) }
        var i = first
        while i > text.startIndex {
            let prev = text.index(before: i)
            let c = text[prev]
            if isCode(c) { i = prev; continue }
            if c == " ", prev > text.startIndex, isCode(text[text.index(before: prev)]) { i = prev; continue }
            break
        }
        return String(text[..<i]) + String(text[first...])
    }

    /// 只留数字那一段（第一个数字起到最后一个数字止）。
    static func numberOnly(_ text: String) -> String {
        guard let a = text.firstIndex(where: { $0.isNumber }), let b = text.lastIndex(where: { $0.isNumber }) else { return text }
        return String(text[a...b])
    }

    struct Plan: Equatable {
        var text: String
        var scale: CGFloat
    }

    static func plan(_ text: String, shopWidth: CGFloat) -> Plan {
        let room = shopWidth - 6 - 2 * air
        func w(_ s: String) -> CGFloat { STMeasure.width(s, type) }
        if w(text) <= room + 0.01 { return Plan(text: text, scale: 1) }
        let b = bare(text)
        if w(b) <= room + 0.01 { return Plan(text: b, scale: 1) }
        if w(b) * minScale <= room + 0.01 { return Plan(text: b, scale: room / w(b)) }
        let n = numberOnly(b)
        return Plan(text: n, scale: min(1, room / max(w(n), 1)))
    }
}

struct STShopLeftLine: View {
    var text: String
    var color: Color
    var shopWidth: CGFloat

    var body: some View {
        let plan = STShopLeftFit.plan(text, shopWidth: shopWidth)
        if plan.text == text {
            Text(verbatim: text)
                .stType(STShopLeftFit.type)
                .foregroundStyle(color)
                .fixedSize()
                .frame(width: 64, height: 11.2)
        } else {
            Text(verbatim: plan.text)
                .stType(STShopLeftFit.type)
                .foregroundStyle(color)
                .fixedSize()
                .scaleEffect(plan.scale)
                .frame(width: 64, height: 11.2)
                .accessibilityLabel(Text(verbatim: text))
        }
    }
}
