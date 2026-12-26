//
//  STSquareButton.swift —— kit.css `.sq`
//
//  .sq { width: 44px; height: 44px; background: --white; color: --black; border: 3px solid --black }
//  .sq svg { 20×20; stroke-width: 2.4 }
//

import SwiftUI

struct STSquareButton: View {
    let icon: String
    /// 读屏念的名字（只有图标的钮必须给；没给就念图标名）
    var label: String?
    var action: () -> Void

    init(icon: String, label: String? = nil, action: @escaping () -> Void = {}) {
        self.icon = icon; self.label = label; self.action = action
    }

    var body: some View {
        Button(action: action) {
            STIcon(icon, size: 20, strokeWidth: 2.4)
                .foregroundStyle(ST.Color.black)
                .frame(width: 44, height: 44)
                .background(ST.Color.white)
                .stBorder(3, ST.Color.black)
        }
        .buttonStyle(STPressStyle())
        .accessibilityLabel(Text(verbatim: label ?? icon))
    }
}
