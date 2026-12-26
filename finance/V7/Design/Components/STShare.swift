//
//  STShare.swift —— kit.css `.share`（占比：左边分段高柱 + 右边按大小排的行）
//
//  .share { display: flex; gap: 14px; align-items: stretch }
//  51 屏：`<div class="share">${segbar(parts)}${ranked(parts)}</div>`，放在 STChartBox 里。
//  两边一样高：高 = max(分段柱 min-height 230, 行列的自然高)（fixedSize 竖向 + 两边 maxHeight: .infinity = CSS stretch）。
//

import SwiftUI

struct STShare: View {
    var parts: [STSharePart]

    init(parts: [STSharePart]) { self.parts = parts }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            STSegBar(parts: parts)
                .frame(maxHeight: .infinity)
            STRanked(parts: parts)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }
}
