//
//  STTag.swift —— kit.js `tg(t, cls)` / kit.css `.tg`
//
//  .tg { padding: 4px 7px 3px; background: --black; color: --white; font: 700 10px/1 mono;
//        letter-spacing: .14em; text-transform: uppercase; white-space: nowrap }
//  .lime / .orange（#000 字）/ .paper（纸白 + 2px 黑边）/ .ghost（--panel-2 + --ink-2）/ .tax（黑底荧光黄字，小票行里的「税」）
//  英文：letter-spacing .06em。
//

import SwiftUI

struct STTag: View {
    enum Style: Hashable { case black, lime, orange, paper, ghost, tax }

    let text: String
    var style: Style = .black

    @Environment(\.stEnglish) private var en
    @Environment(\.stInSheet) private var inSheet
    @Environment(\.colorScheme) private var scheme
    /// 字缩到几倍（黑块右上角的角标放不下时，`STBlackBlockKRow` 往下传；别处永远是 1）。
    @Environment(\.stTagScale) private var scale

    init(_ text: String, style: Style = .black) {
        self.text = text; self.style = style
    }

    var body: some View {
        let core = Text(verbatim: text)
            .stType(.mono(10 * scale, bold: true, lh: 1, em: en ? 0.06 : 0.14, upper: true))
            .foregroundStyle(fg)
            .fixedSize()
            .padding(EdgeInsets(top: 4, leading: 7, bottom: 3, trailing: 7))
            .background(bg)
        if style == .paper {
            core.padding(2).background(ST.Color.black)
        } else {
            core
        }
    }

    private var fg: Color {
        switch style {
        case .black: return ST.Color.white
        case .lime, .paper: return ST.Color.black
        case .orange: return ST.Color.hex(0x000000)
        case .ghost:
            // 白天弹层里：.sheet .tg.ghost { background: #E5E3DA; color: #4F4E4A }
            return ST.Color.ink2
        case .tax: return ST.Color.lime
        }
    }

    private var bg: Color {
        switch style {
        case .black, .tax: return ST.Color.black
        case .lime: return ST.Color.lime
        case .orange: return ST.Color.orange
        case .paper: return ST.Color.white
        case .ghost:
            if scheme == .light && inSheet { return ST.Color.hex(0xE5E3DA) }
            return ST.Color.panel2
        }
    }
}


/// `STTag` 的字缩到几倍（默认 1 = 原样）。
struct STTagScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    var stTagScale: CGFloat {
        get { self[STTagScaleKey.self] }
        set { self[STTagScaleKey.self] = newValue }
    }
}
