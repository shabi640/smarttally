//
//  STMergeRow.swift —— kit.css `.merge` `.merge .arrow`（30 合并：招牌 → 招牌 + 「换一家」）
//
//  .merge { display: flex; align-items: center; gap: 10px; margin-top: 14px; flex-wrap: wrap }
//  .merge .arrow { font: 400 28px/1 var(--font-disp); color: var(--lime-text) }
//  ⚠️「→」：稿图用的是 Google Fonts 按 unicode-range 切的 Anton（latin 子集没有 U+2192）⇒ Chrome 回落到 Noto Sans SC 400 的细箭头
//     （30-merge 实测：细线箭头、宽 1em）。打包的 Anton 是全字库、有一个粗箭头 ⇒ 这里直接用 Noto Sans SC 400 28px 画，才和稿图一样。
//  30 屏：`<div class="merge">${shopsign(…)}<span class="arrow">→</span>${shopsign(…)}<span data-go="33-pick">${tg('换一家', 'ghost')}</span></div>`
//

import SwiftUI

/// `.merge`：横排、竖向居中、放不下折行（gap 10）。
struct STMergeRow<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        STFlexWrap(spacing: 10, lineSpacing: 10, alignment: .center) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stDefaultMargin(top: 14)
    }
}

/// `.merge .arrow`：28 的「→」（字形按稿图取 Noto Sans SC 400，见文件头），--lime-text。
struct STMergeArrow: View {
    var body: some View {
        Text(verbatim: "→")
            .stType(.sans(.regular, 28, lh: 1))
            .foregroundStyle(ST.Color.limeText)
            .fixedSize()
    }
}
