//
//  STSquareButton.swift —— kit.css `.sq`
//
//  .sq { width: 44px; height: 44px; background: --white; color: --black; border: 3px solid --black }
//  .sq svg { 20×20; stroke-width: 2.4 }
//
//  Duo（D3b）：页眉里的方钮在贴着条的格里搬到条上 —— kit.css 1183 `.duo .dpane.bar .hdr > .sq, .chh .r .sq { display: none }`。
//  只有页眉（STBackHeader / STChannelHeader）把环境值 `\.stSquareToRail` 设成 true；贴着条（`stPane.rail != nil`）时这颗钮
//  透明、不可点、读屏藏起，同一个钮改成往条上发一颗 `STRailTool`（契约 §6.2）。CSS 是 display: none；这里照 STShopHead 的先例用透明，
//  占位不变、不重排。条那一列（STRailToolColumn）自己不设它，所以条上的钮不会被再搬一次。
//
//  D5：被按下（动作触发）时先把自己在全局（= 窗口）坐标里的框记进 `STPressedFrame`，再做动作，给系统分享面板当出处；手机上看不出任何区别。
//      发到条上的那颗 `STRailTool` 的动作照旧（不记）：条上画的是另一颗 `STSquareButton`，它按下时记自己的框。
//

import SwiftUI

/// 「这一块里的方钮，贴着条时搬到条上」。默认 false；页眉给它的方钮设 true。
struct STSquareToRailKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var stSquareToRail: Bool {
        get { self[STSquareToRailKey.self] }
        set { self[STSquareToRailKey.self] = newValue }
    }
}

struct STSquareButton: View {
    let icon: String
    /// 读屏念的名字（只有图标的钮必须给；没给就念图标名）
    var label: String?
    var action: () -> Void

    @Environment(\.stPane) private var pane
    @Environment(\.stSquareToRail) private var toRail
    /// 自己在全局坐标里的框（写进 class 的属性，不触发重画；见 `STFrameBox`）。
    @State private var frame = STFrameBox()

    init(icon: String, label: String? = nil, action: @escaping () -> Void = {}) {
        self.icon = icon; self.label = label; self.action = action
    }

    var body: some View {
        let moved = toRail && pane.kind != .phone && pane.rail != nil
        Button { STPressedFrame.fire(frame.value, action) } label: {
            STIcon(icon, size: 20, strokeWidth: 2.4)
                .foregroundStyle(ST.Color.black)
                .frame(width: 44, height: 44)
                .background(ST.Color.white)
                .stBorder(3, ST.Color.black)
        }
        .buttonStyle(STPressStyle())
        .accessibilityLabel(Text(verbatim: label ?? icon))
        .opacity(moved ? 0 : 1)
        .allowsHitTesting(!moved)
        .accessibilityHidden(moved)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame.value = $0 }
        .stRailTools(moved ? [STRailTool(id: icon, icon: icon, label: label ?? icon, role: .action, action: action)] : [])
    }
}
