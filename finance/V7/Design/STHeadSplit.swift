//
//  STHeadSplit.swift —— 一行两头：左段永远完整，放不下右段另起一行靠右（下一版 · 小屏 1.7，设计 DA §3 R1 + §5 81 / 88 / 55）
//
//  三处页眉原来都是同一种写法：`HStack(spacing: 8) { 左 Text.lineLimit(1); Spacer(minLength: 0); 右 Text.lineLimit(1).fixedSize() }`
//  （小票页眉 `STReceiptHeadRow`、掌柜答案小票页眉 `KeeperSlipHead`、确认小票 / 同意卡页眉 `KeeperPaperHead`）。右段 `fixedSize` 不让，
//  所以窄屏上放不下时是左段被截成「STATEMENT ·…」「确…」「S…」。
//
//  规矩（DA §3 R1）：左段（标题、月份、小标）永远完整、不折、不截；右段放不下 → 另起一行、靠右（右缘和它原来的右缘对齐）。
//
//  怎么用：`STHeadSplit { 左 } right: { 右 }`（和原来 HStack 里那两个视图一字不差地传进来，颜色、`.lineLimit`、`.fixedSize` 都留在调用处）。
//  只在窄屏（`\.stNarrow`，窗口宽 < 402）换成下面的 Layout；402 及更宽走的就是原来那个 HStack，视图结构一个像素不变。
//  Layout 放得下时和原来的 HStack 逐点相同：左贴左、右贴右、一行高 = 两段里高的那个、竖直居中。
//
//  「放得下」的判据 = 左宽 + 16 + 右宽 ≤ 行宽。16 = 原来 HStack 里 `spacing: 8` 在 Spacer 两边各算一次（`STHeadSplitTests` 用 SwiftUI 实际量的宽钉过），
//  所以原来「左段被截」的那些宽度，现在都是右段另起一行；原来没被截的，一个像素不变。
//

import SwiftUI

struct STHeadSplit<Left: View, Right: View>: View {
    @Environment(\.stNarrow) private var narrow
    private let left: Left
    private let right: Right
    /// true = 402 及更宽也用 Layout（放得下时和 HStack 逐点相同，放不下右段另起一行）。同意卡的页眉传 true（题 543 A：再摆那张卡英文页眉在 402 上放不下）。
    private let splitsAtAnyWidth: Bool

    init(splitsAtAnyWidth: Bool = false, @ViewBuilder _ left: () -> Left, @ViewBuilder right: () -> Right) {
        self.splitsAtAnyWidth = splitsAtAnyWidth
        self.left = left()
        self.right = right()
    }

    var body: some View {
        if narrow || splitsAtAnyWidth {
            STHeadSplitLayout {
                left
                right
            }
        } else {
            HStack(spacing: 8) {
                left
                Spacer(minLength: 0)
                right
            }
        }
    }
}

/// 两个子视图：[0] 左段、[1] 右段。
struct STHeadSplitLayout: Layout {
    /// 左右两段之间最少留多少（原来 `HStack(spacing: 8)` 里 Spacer 两边各算一次 8）。
    static let minGap: CGFloat = 16

    /// 左宽 + 最小间距 + 右宽 > 行宽 ⇒ 右段另起一行。
    static func stacks(left: CGFloat, right: CGFloat, width: CGFloat) -> Bool {
        left + minGap + right > width + STFold.tolerance
    }

    struct Cache {
        var left: CGSize = .zero
        var right: CGSize = .zero
    }

    func makeCache(subviews: Subviews) -> Cache {
        guard subviews.count == 2 else { return Cache() }
        return Cache(left: subviews[0].sizeThatFits(.unspecified), right: subviews[1].sizeThatFits(.unspecified))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let l = cache.left, r = cache.right
        guard let w = proposal.width, w.isFinite else {
            return CGSize(width: l.width + Self.minGap + r.width, height: max(l.height, r.height))
        }
        let stacked = Self.stacks(left: l.width, right: r.width, width: w)
        return CGSize(width: w, height: stacked ? l.height + r.height : max(l.height, r.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        guard subviews.count == 2 else { return }
        let l = cache.left, r = cache.right
        let rightX = max(bounds.minX, bounds.maxX - r.width)
        if Self.stacks(left: l.width, right: r.width, width: bounds.width) {
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(l))
            subviews[1].place(at: CGPoint(x: rightX, y: bounds.minY + l.height), anchor: .topLeading, proposal: ProposedViewSize(r))
        } else {
            let rowH = max(l.height, r.height)
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY + (rowH - l.height) / 2), anchor: .topLeading,
                              proposal: ProposedViewSize(l))
            subviews[1].place(at: CGPoint(x: rightX, y: bounds.minY + (rowH - r.height) / 2), anchor: .topLeading,
                              proposal: ProposedViewSize(r))
        }
    }
}
