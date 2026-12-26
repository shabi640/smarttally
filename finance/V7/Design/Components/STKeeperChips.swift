//
//  STKeeperChips.swift —— kit.css `.chips`（掌柜答完给的几句追问，15 屏：一排歪贴纸）
//
//  .chips { display: flex; gap: 12px; margin-top: 18px; overflow: hidden; padding-left: 4px }
//  里面是 stk（STSticker）：白底黑边 −5°，可选的那一句 lime。
//

import SwiftUI

struct STKeeperChips: View {
    struct Chip: Hashable { var text: String; var lime: Bool = false }
    var items: [Chip]
    var onTap: (String) -> Void

    init(items: [Chip], onTap: @escaping (String) -> Void = { _ in }) { self.items = items; self.onTap = onTap }
    init(_ texts: [String], limeLast: Bool = false, onTap: @escaping (String) -> Void = { _ in }) {
        self.items = texts.enumerated().map { Chip(text: $1, lime: limeLast && $0 == texts.count - 1) }
        self.onTap = onTap
    }

    var body: some View {
        HStack(spacing: 12) {
            ForEach(items, id: \.self) { c in
                Button { onTap(c.text) } label: { STSticker(c.text, lime: c.lime) }
                    .buttonStyle(STPressStyle())
                    .stTouchTarget()
            }
        }
        .padding(.leading, 4)
        .padding(.vertical, 6)          // 旋转后的角和 3,3 阴影伸出框外：留出来，下面再收回（不占 CSS 的高）
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .padding(.vertical, -6)
        .stDefaultMargin(top: 18)
    }
}
