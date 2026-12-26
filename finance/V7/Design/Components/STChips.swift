//
//  STChips.swift —— kit.js `chips2(items)` / kit.css `.chips2` `.chip`（店页「常去」：商家 + 次数）
//
//  .chips2 { display: flex; gap: 6px; flex-wrap: wrap; margin-top: 10px }
//  .chip { background: var(--panel); border: 2px solid var(--line); padding: 5px 9px; font: 700 11px/1 var(--font);
//          display: inline-flex; gap: 6px; align-items: baseline }
//  .chip b { font: 400 12px/1 var(--font-mono); color: var(--ink-2) }
//  没有白天 / 英文覆盖（--panel / --line 自己跟主题走）。
//
//  align-items: baseline：两种字（Noto 11 / Space Mono 12）按「看得见的基线」对齐。`.stType` 用 offset 补 CSS 的基线位置，
//  offset 不改对齐参考线 ⇒ 这里把 firstTextBaseline 改成补过之后的位置（字号 + baselineShift）再对齐。
//

import SwiftUI

/// 一个常去的商家：名字 + 次数。
struct STChip: Hashable, Sendable {
    var name: String
    var count: String

    init(name: String, count: String) {
        self.name = name; self.count = count
    }

    init(name: String, count: Int) {
        self.name = name; self.count = String(count)
    }
}

struct STChips: View {
    let items: [STChip]
    var onTap: ((STChip) -> Void)?

    init(items: [STChip], onTap: ((STChip) -> Void)? = nil) {
        self.items = items; self.onTap = onTap
    }

    private static let name = STType.sans(.bold, 11, lh: 1)
    private static let count = STType.mono(12, lh: 1)

    var body: some View {
        STFlexWrap(spacing: 6, lineSpacing: 6) {
            ForEach(items.indices, id: \.self) { i in
                chip(items[i])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stDefaultMargin(top: 10)
    }

    @ViewBuilder private func chip(_ c: STChip) -> some View {
        let face = HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: c.name)
                .stType(Self.name)
                .foregroundStyle(ST.Color.ink)
                .fixedSize()
                .frame(width: STCSSText.width(c.name, Self.name), alignment: .leading)
                .alignmentGuide(.firstTextBaseline) { _ in Self.name.size + Self.name.baselineShift }
            Text(verbatim: c.count)
                .stType(Self.count)
                .foregroundStyle(ST.Color.ink2)
                .fixedSize()
                .frame(width: STCSSText.width(c.count, Self.count), alignment: .leading)
                .alignmentGuide(.firstTextBaseline) { _ in Self.count.size + Self.count.baselineShift }
        }
        .padding(EdgeInsets(top: 7, leading: 11, bottom: 7, trailing: 11))
        .background(ST.Color.panel)
        .stBorder(2, ST.Color.line)
        if let onTap {
            Button { onTap(c) } label: { face }
                .buttonStyle(STPressStyle())
        } else {
            face
        }
    }
}
