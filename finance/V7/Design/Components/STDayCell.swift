//
//  STDayCell.swift —— kit.js `day({ d, amt, state })` / kit.css `.day`（账本：一天一格）
//
//  .day { aspect-ratio: 1 / 1.08; background: #1A1A1E; border: 3px solid #2E2E34; display: flex; flex-direction: column;
//         align-items: center; justify-content: center; gap: 2px; color: --ink-3 }
//  .day .d { position: absolute; left: 4px; top: 3px; font: 400 8px/1 mono; color: #8A8A90 }
//  .day .a { font: 400 13px/1 Anton; letter-spacing: .01em; color: --white; margin-top: 6px }
//  .day .s { font: 700 7px/1 mono; letter-spacing: .08em }      open「未收摊」/ miss「没登记」/ today「今天」（英文 open / no entry / today）
//  .day.sealed { background: --white; border-color: --white }   .sealed .d { color: #555 }   .sealed .a { color: --black }
//  .day.sealed .seal { position: absolute; right: 3px; bottom: 3px; width: 10px; height: 10px; background: --lime;
//                      border: 2px solid --black; transform: rotate(-8deg) }
//  .day.sealed.big { border-color: --orange }
//  .day.open { border-color: --lime }   .open .s { color: --lime }
//  .day.miss { border-style: dashed; border-color: #3A3A40; background: transparent }   .miss .a { color: #555 }   .miss .s { color: #666 }
//  .day.future { opacity: .32; background-image: radial-gradient(#4A4A50 .7px, transparent .9px); background-size: 3px 3px }
//  .day.today { outline: 3px solid --lime; outline-offset: 2px; background: --black }   .today .s { color: --lime }
//  .day.pay::after { content: "+"; position: absolute; right: 4px; top: 1px; font: 700 11px/1 mono; color: --green }
//  .day .d.m1 { color: --lime-text; font-weight: 700 }
//  白天（307–312 行先写了一遍，432–442 行又写一遍，按「同权重后者胜」合并后的终值）：
//    .day { background: #FFFFFF; border-color: #D6D4CC }   .day .a { color: --black }   .day .d { color: #8B8A85 }
//      （.sealed .d 的 #555 和 [light] .day .d 同权重、白天那条在后 ⇒ 白天封了的格日期也是 #8B8A85）
//    .sealed { background: #FFFFFF; border-color: --black }（同权重在后 ⇒ 白天 big 的橙边被盖成黑边，10 屏白天稿 6 号格实测黑边）
//    .open { border-color: --lime-text }   .open .s { color: --lime-text }
//    .miss { background: transparent; border-color: #C9C6BD }   .miss .a, .miss .s { color: #9A9890 }
//    .future { background: #F1EFE8; background-image: radial-gradient(#B9B6AD .7px, transparent .9px); background-size: 3px 3px; opacity: .6 }
//    .today { background: #FFFFFF; border-color: --black }   .today .a { color: --black }   .today .s { color: --lime-text }
//  英文：.day .s { font-size: 6px; letter-spacing: .04em }
//  题 619 A（只在 `\.stTight`，放大显示的 320）：格子只有约 35 × 38，10 × 10 的封压住金额最后一位 ⇒ 封收成 8 × 8、离右下各 4；
//  封了的格子金额一律照位数多时那样抬高（`STDayAmountFit.sealLift`），不分这个月有没有长数字（补修二：63 屏不抬的格子还压着一角）。
//  ⚠️ m1：kit.css 写的是 `.day .d.m1`，可 63 屏的 DOM 是 `<span class="d"><span class="m1">12·1</span></span>`，选择器没命中，
//     稿图上「12·1」是普通灰字。✅ 总控 11-09 拍板按 kit.css 本意画（--lime-text 加粗）：`STDayCell.m1Highlight = true`。
//

import SwiftUI

/// 一格的状态（kit.js 的 state 类名，可以叠：sealed + big、sealed + pay、future + m1…）。
enum STDayState: Hashable, Sendable, CaseIterable {
    /// 收摊了：纸白 + 右下角一个封
    case sealed
    /// 大额那天：夜街橙边（白天被 sealed 的黑边盖掉）
    case big
    /// 没收摊：荧光边 +「未收摊」
    case open
    /// 没登记：虚线边 +「没登记」
    case miss
    /// 还没到：静噪点、半透明
    case future
    /// 今天：外面一圈荧光框 +「今天」
    case today
    /// 那天进过账：右上角绿色「+」
    case pay
    /// 日期字标出来（结账日制下的「12·1」）：荧光黄加粗
    case m1
}

struct STDayCell: View {
    /// `.day .d.m1` 要不要生效：true = 照 kit.css 本意（--lime-text 加粗；总控 11-09 拍板）；false = 照稿图（选择器没命中、灰字）。
    static let m1Highlight = true

    /// 日期字（「1」…「31」，结账日制下可以是「12·1」）
    var d: String
    /// 金额（已格式化，「£52」「—」）；nil = 不写
    var amount: String?
    var state: Set<STDayState>
    /// 金额的字号（13 = 原样；位数多时 `STWall` 按 `STDayAmountFit` 算出来的）。
    var amountSize: CGFloat = STDayAmountFit.fullSize
    /// 金额去了币种符号时，读屏念的完整原句（nil = 就念显示的字）。
    var amountLabel: String?
    /// 位数多、金额缩过 / 去了符号（日历排在后两档）：封了的格子把金额往上抬一点，右下角的封不压到数字最后几位。
    var amountLifted = false

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme
    @Environment(\.stTight) private var tight

    init(d: String, amount: String? = nil, state: Set<STDayState> = [], amountSize: CGFloat = STDayAmountFit.fullSize, amountLabel: String? = nil,
         amountLifted: Bool = false) {
        self.d = d; self.amount = amount; self.state = state; self.amountSize = amountSize; self.amountLabel = amountLabel
        self.amountLifted = amountLifted
    }
    init(d: Int, amount: String? = nil, state: Set<STDayState> = []) {
        self.init(d: String(d), amount: amount, state: state)
    }

    private func has(_ s: STDayState) -> Bool { state.contains(s) }

    var body: some View {
        let light = scheme == .light
        VStack(spacing: 2) {
            if let amount {
                Text(verbatim: amount)
                    .stType(.display(amountSize, lh: 1, em: 0.01))
                    .foregroundStyle(amountColor(light))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.top, 6)
                    .padding(.bottom, (amountLifted || tight) && has(.sealed) ? STDayAmountFit.sealLift : 0)
                    .accessibilityLabel(amountLabel.map { Text(verbatim: $0) } ?? Text(verbatim: amount))
            }
            if let s = statusText {
                Text(verbatim: s)
                    .stType(.mono(en ? 6 : 7, bold: true, lh: 1, em: en ? 0.04 : 0.08))
                    .foregroundStyle(statusColor(light))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                background(light)
                if has(.future) {
                    STHalftone(color: light ? ST.Color.hex(0xB9B6AD) : ST.Color.hex(0x4A4A50), spacing: 3, radius: 0.8)
                        .padding(3)
                        .clipped()
                }
            }
        }
        .overlay(alignment: .topLeading) {
            Text(verbatim: d)
                .stType(.mono(8, bold: has(.m1) && Self.m1Highlight, lh: 1))
                .foregroundStyle(dateColor(light))
                .lineLimit(1)
                .fixedSize()
                .offset(x: 7, y: 6)
        }
        .overlay(alignment: .bottomTrailing) {
            if has(.sealed) {
                if tight {
                    seal(side: Self.tightSeal.side, inset: Self.tightSeal.inset)
                } else {
                    seal(side: 10, inset: 6)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if has(.pay) {
                Text(verbatim: "+")
                    .stType(.mono(11, bold: true, lh: 1))
                    .foregroundStyle(ST.Color.green)
                    .fixedSize()
                    .offset(x: -7, y: 4)
            }
        }
        .overlay { border(light) }
        .overlay {
            if has(.today) {
                Rectangle().strokeBorder(ST.Color.lime, lineWidth: 3).padding(-5)
            }
        }
        .aspectRatio(1 / 1.08, contentMode: .fit)
        .opacity(has(.future) ? (light ? 0.6 : 0.32) : 1)
    }

    /// 320 上的封：边长、离右下的距离（题 619 A）。
    static let tightSeal: (side: CGFloat, inset: CGFloat) = (8, 4)

    private func seal(side: CGFloat, inset: CGFloat) -> some View {
        Rectangle().fill(ST.Color.lime)
            .frame(width: side, height: side)
            .stBorder(2, ST.Color.black)
            .rotationEffect(.degrees(-8))
            .offset(x: -inset, y: -inset)
    }

    // MARK: 状态 → 字与颜色

    private var statusText: String? {
        if has(.open) { return en ? "open" : "未收摊" }
        if has(.miss) { return en ? "no entry" : "没登记" }
        if has(.today) { return en ? "today" : "今天" }
        return nil
    }

    @ViewBuilder private func background(_ light: Bool) -> some View {
        if has(.miss) {
            Color.clear
        } else if has(.future) {
            light ? ST.Color.hex(0xF1EFE8) : ST.Color.hex(0x1A1A1E)
        } else if has(.today) {
            light ? ST.Color.pureWhite : ST.Color.black
        } else if has(.sealed) {
            light ? ST.Color.pureWhite : ST.Color.white
        } else {
            light ? ST.Color.pureWhite : ST.Color.hex(0x1A1A1E)
        }
    }

    @ViewBuilder private func border(_ light: Bool) -> some View {
        if has(.miss) {
            Color.clear.stDashedBorder(3, light ? ST.Color.hex(0xC9C6BD) : ST.Color.hex(0x3A3A40))
        } else {
            Rectangle().strokeBorder(borderColor(light), lineWidth: 3)
        }
    }

    private func borderColor(_ light: Bool) -> Color {
        if light {
            if has(.sealed) || has(.today) { return ST.Color.black }
            if has(.open) { return ST.Color.hex(0x6F8A00) }
            return ST.Color.hex(0xD6D4CC)
        }
        if has(.sealed) { return has(.big) ? ST.Color.orange : ST.Color.white }
        if has(.open) { return ST.Color.lime }
        return ST.Color.hex(0x2E2E34)
    }

    private func amountColor(_ light: Bool) -> Color {
        if has(.miss) { return light ? ST.Color.hex(0x9A9890) : ST.Color.hex(0x555555) }
        if light || has(.sealed) { return ST.Color.black }
        return ST.Color.white
    }

    private func statusColor(_ light: Bool) -> Color {
        if has(.open) || has(.today) { return light ? ST.Color.hex(0x6F8A00) : ST.Color.lime }
        if has(.miss) { return light ? ST.Color.hex(0x9A9890) : ST.Color.hex(0x666666) }
        return ST.Color.ink3
    }

    private func dateColor(_ light: Bool) -> Color {
        if has(.m1) && Self.m1Highlight { return light ? ST.Color.hex(0x6F8A00) : ST.Color.lime }
        if light { return ST.Color.hex(0x8B8A85) }
        return has(.sealed) ? ST.Color.hex(0x555555) : ST.Color.hex(0x8A8A90)
    }
}
