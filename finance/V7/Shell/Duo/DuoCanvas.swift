//
//  DuoCanvas.swift
//  finance · V7 / Shell / Duo（iPhone Duo 适配 D4 · 壳的画布，契约 docs/v7/duo/CONTRACT.md §5）
//
//  Duo 壳是一棵固定的树：每一层各一个孩子，样子（外屏 / 内屏横 / 内屏竖）只改每一层的矩形、透明度、能不能点、读屏隐藏和往下传的度量。
//  摆法全由 `DuoShellPlan` 算（场景坐标）；这里只把算出来的摆法落到视图上：
//    · `DuoCanvas`（`Layout`）：每个孩子按它带的矩形（`DuoSlotFrame`）摆，画布自己的原点 = 场景原点（壳把画布 `.ignoresSafeArea()` 四边铺满）。
//    · `DuoPlace`（`ViewModifier`）：一层的摆法 → `.safeAreaPadding` 补回上下安全区（第 0 轮实测的 B 法）、`.opacity`、`.allowsHitTesting`、
//      `.accessibilityHidden`，最外面写 `DuoSlotFrame`。
//  不加动画：样子换了矩形直接跳（系统开合时自己有缩放，契约 G2-7「不做自己的转场」）。
//  类型深度：`DuoPlace` 是具名 `ViewModifier`（类型边界，五层修饰收在它的 body 里），`duoPlace(_:)` 的返回类型逐字写出，不写 `some View`。
//

import SwiftUI

/// 一层在场景坐标里的矩形（`DuoPlace` 写、`DuoCanvas` 读）。
struct DuoSlotFrame: LayoutValueKey {
    static let defaultValue = CGRect.zero
}

/// 画布：每个孩子摆在 `bounds.origin + 它带的矩形.origin`，提议尺寸 = 那个矩形的大小（左上角对齐）。不缓存、不做别的。
struct DuoCanvas: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for sub in subviews {
            let frame = sub[DuoSlotFrame.self]
            sub.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                      anchor: .topLeading,
                      proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }
}

/// 把 `DuoShellPlan` 里一层的摆法落到视图上。
struct DuoPlace: ViewModifier {
    let layer: DuoLayer

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(layer.insets)
            .opacity(layer.visible ? 1 : 0)
            .allowsHitTesting(layer.interactive)
            .accessibilityHidden(!layer.accessible)
            .layoutValue(key: DuoSlotFrame.self, value: layer.frame)
    }
}

extension View {
    /// 摆进 `DuoCanvas`：调用点要紧挨着画布的孩子（`layoutValue` 要落在画布直接管的那一层上）。
    func duoPlace(_ layer: DuoLayer) -> ModifiedContent<Self, DuoPlace> {
        modifier(DuoPlace(layer: layer))
    }

    /// 往这一层传这一格的度量 `\.stPane` + 这一格的窄屏判据 `\.stNarrow`（题 530 = A）+ 撑满时左右两半的判据 `\.stSpanNarrow`（没撑满 = nil）。
    /// 一个具名修饰符顶替原来那一个 `.environment(\.stPane, …)`：调用点的类型只多换一个名字、不多一层。
    func duoPane(_ metrics: STPaneMetrics, narrow: Bool, span: STSpanNarrow? = nil) -> ModifiedContent<Self, DuoPaneEnvironment> {
        modifier(DuoPaneEnvironment(metrics: metrics, narrow: narrow, span: span))
    }
}

/// 见 `duoPane(_:narrow:span:)`。
struct DuoPaneEnvironment: ViewModifier {
    let metrics: STPaneMetrics
    let narrow: Bool
    let span: STSpanNarrow?

    func body(content: Content) -> some View {
        content
            .environment(\.stPane, metrics)
            .environment(\.stNarrow, narrow)
            .environment(\.stSpanNarrow, span)
    }
}
