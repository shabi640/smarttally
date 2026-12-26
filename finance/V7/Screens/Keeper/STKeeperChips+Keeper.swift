//
//  STKeeperChips+Keeper.swift
//  finance · v7 屏幕组 U6 —— 15 屏追问贴纸那一排：照设计层 `STKeeperChips`，只多一样 —— **宽钉在页面给的宽，超出的裁掉**。
//
//  kit.css `.chips { display: flex; gap: 12px; overflow: hidden }`：一排放不下的贴纸被裁掉。设计层的 `STKeeperChips`
//  用 `.frame(maxWidth: .infinity).clipped()` 裁 —— 可孩子比提议宽的时候，maxWidth 无穷大的 frame 跟着孩子变宽，裁不到
//  （实拍：英文「And last month? / Only Starbucks / Set limit to £150」一排伸出内容区、跨进竖栏那一列，从竖栏底下露出「£150」）。
//  这里先把宽钉成提议的宽，再只裁左右（旋转 −5° 的贴纸和 3,3 黑影上下照旧伸出去，同 STKeeperChips 自己留的 6pt）。
//  ⚠️ 建议设计层在 `STKeeperChips` 里改成同样的裁法（U6-NOTES ⑤），这个文件就可以删。
//

import SwiftUI

struct KeeperChipsRow: View {
    let items: [STKeeperChips.Chip]
    var onTap: (String) -> Void

    init(items: [STKeeperChips.Chip], onTap: @escaping (String) -> Void) {
        self.items = items; self.onTap = onTap
    }

    var body: some View {
        KeeperProposedWidth {
            STKeeperChips(items: items, onTap: onTap)
        }
        .mask { Rectangle().padding(.vertical, -12) }
        .stMargin(top: 18)          // .chips { margin-top: 18px }（包了一层，STKeeperChips 里的默认外边距 STFlow 看不见了，补在外面）
    }
}

/// 宽 = 提议的宽（孩子再宽也不撑开）；孩子从左上角摆，超出的部分交给外面裁。
struct KeeperProposedWidth: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let child = subviews.first?.sizeThatFits(proposal) ?? .zero
        return CGSize(width: proposal.width ?? child.width, height: child.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading,
                              proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}
