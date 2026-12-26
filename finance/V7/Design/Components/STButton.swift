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
    var action: () -> Void

    @Environment(\.stEnglish) private var en
    @Environment(\.stInSheet) private var inSheet
    @Environment(\.colorScheme) private var scheme

    init(_ title: String, icon: String? = nil, trailingIcon: String? = nil, iconSize: CGFloat = 18,
         style: Style = .black, small: Bool = false, expand: Bool = false,
         action: @escaping () -> Void = {}) {
        self.title = title; self.icon = icon; self.trailingIcon = trailingIcon; self.iconSize = iconSize
        self.style = style; self.small = small; self.expand = expand; self.action = action
    }

    var body: some View {
        Button(action: action) { label }
            .buttonStyle(STPressStyle())
            .disabled(style == .dim)
    }

    var label: some View {
        let size: CGFloat = small ? (en ? 12 : 13) : (en ? 14 : 15)
        return HStack(spacing: 8) {
            if let icon { STIcon(icon, size: iconSize, strokeWidth: 2.4) }
            Text(verbatim: title)
                .stType(.sans(.black, size, lh: 1, em: en ? 0.04 : 0.1))
                .lineLimit(1)
                .fixedSize()
            if let trailingIcon { STIcon(trailingIcon, size: iconSize, strokeWidth: 2.4) }
        }
        .foregroundStyle(fg)
        .padding(.horizontal, (small ? 14 : 20) + 3)      // border-box：padding 在 3px 边里面
        .frame(height: small ? 44 : 54)
        .frame(maxWidth: expand ? .infinity : nil)
        .background(bg)
        .stBorder(3, border)
        .stCutCorner(12)
        .contentShape(STCutCornerShape(cut: 12))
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

/// .btrow { display: flex; gap: 10px; margin-top: 12px } —— 里面的 .bt flex: 1（等宽）。
struct STButtonRow<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 10) { content }
            .frame(maxWidth: .infinity)
            .stDefaultMargin(top: 12)
    }
}

/// .dock { position: absolute; left: 16px; right: 16px; bottom: 30px } —— 底部整宽一颗钮。
/// 用法：页面 ZStack 底部对齐 + `.padding(.horizontal, 16).padding(.bottom, 30)`；这里只给容器。
struct STDock<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
    }
}
