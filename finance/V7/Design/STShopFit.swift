//
//  STShopFit.swift —— 街上那一排店面的尺寸：窄屏上放不下前三家整块时，店面宽 78 → 72、间距 9 → 8（实拍还差就到 70）
//  （下一版 · 小屏 1.4，设计 DA §3 第六类 + §5 25 中英；所有者已点头）
//
//  DA：「内容宽放不下三家整块时（SE：内容宽 297），店面宽 78 → 72、店与店的间距 9 → 8（`ST.M.shopWidth` / `shopGap`）。
//  SE 上第三家原来超出约 19，收完刚好整块露出（估，只余 2；实拍还差就到 70）。店面里的字号、图标块、橱窗都不动。iPhone 16、402 不变。」
//
//  做法（`ST.M.shopWidth` / `shopGap` 两个常量不改，小组件也没用它们）：
//   · 「这一排能用多宽」= 街那一块（`STStreetScroller` 里放那一排的 `ScrollViewReader`）自己的宽，用 `onGeometryChange` 量；只有窄屏（`\.stNarrow`，窗口宽 < 402）才按它算，
//     402 及更宽永远是 78 / 9，视图结构、每个像素都不变。设计层画廊里的 `STStreetRow`（`scrollable: false`，不是 App 里的屏）这一组没接，它读环境值的默认 78 / 9，一点没变。
//   · 「三家整块」= 一排里前三家店，连同插在它们前面的路灯 / 长椅 / 邮筒，从左边那 2pt 内边距量到第三家的右缘（不含右边那 2pt）。
//     一排不够三家就量整排。按算出来的宽判，不按机型：三家整块在 78 / 9 下放得下就不动；放不下收到 72 / 8；还放不下收到 70 / 8。
//     「放得下」留 1 点余量（`fitSlack`）：超出能用的宽不到（含）1 点也算放得下 —— iPhone 16（393）上有长椅的那一排整块 316、内容宽 315，设计要它不变。
//   · 算出来的 `Metrics` 用环境值 `\.stShopMetrics` 往下传（默认 78 / 9）：店面（`STShopFront`）读宽（招牌条、橱窗跟着：橱窗宽 = 店面宽 − 6），
//     一排的 HStack 读间距。店面里的字号、图标块、橱窗的高都不动。
//   · 引导页（54）的街也是 `STStreetScroller`，跟着走；它的气泡锚点以后跟着街的几何走（143，另一组）。
//

import SwiftUI

enum STShopFit {

    /// 店面宽 + 店与店的间距。
    struct Metrics: Equatable, Sendable {
        var shopWidth: CGFloat
        var gap: CGFloat
    }

    /// 稿图的尺寸（`ST.M.shopWidth` 78 / `shopGap` 9）。
    static let normal = Metrics(shopWidth: ST.M.shopWidth, gap: ST.M.shopGap)
    /// 三家整块放不下时（DA 第六类）。
    static let compact = Metrics(shopWidth: 72, gap: 8)
    /// 实拍还差时（DA：「实拍还差就到 70」）。
    static let tight = Metrics(shopWidth: 70, gap: 8)

    /// 一排左边的内边距（`.row { padding: 0 2px }`）。
    static let rowPadding: CGFloat = 2
    /// 插在店前面的东西的宽：路灯 14（`STLamp`）、长椅 30（`STBench`）、邮筒 14（`STPostbox`）。
    static let lampWidth: CGFloat = 14, benchWidth: CGFloat = 30, postWidth: CGFloat = 14
    /// 「整块」数几家店。
    static let blockShops = 3

    /// 一排里前三家店（连同插在它们前面的东西）按排的顺序各占多宽；`shopWidth` 是店面宽。插入规则同 `STStreetRow` / kit.js。
    static func itemWidths(shopCount: Int, decorations d: STStreetDecorations, shopWidth: CGFloat) -> [CGFloat] {
        var out: [CGFloat] = []
        for i in 0..<min(shopCount, blockShops) {
            if d.lamps.contains(i) { out.append(lampWidth) }
            if d.bench && i == d.benchAt { out.append(benchWidth) }
            if d.post && i == d.postAt { out.append(postWidth) }
            out.append(shopWidth)
        }
        return out
    }

    /// 前三家整块的宽：左边内边距 + 各项的宽 + 项与项之间的间距（不含右边那 2pt）。没有店 = 0。
    static func blockWidth(shopCount: Int, decorations: STStreetDecorations, metrics: Metrics) -> CGFloat {
        let items = itemWidths(shopCount: shopCount, decorations: decorations, shopWidth: metrics.shopWidth)
        guard !items.isEmpty else { return 0 }
        return rowPadding + items.reduce(0, +) + CGFloat(items.count - 1) * metrics.gap
    }

    /// 「放不放得下」留的 1 点余量：整块的理想宽超出能用的宽不到（含）1 点，也当放得下。
    /// 来由：iPhone 16（393）上有长椅的那一排前三家整块 316、内容宽 393 − 16 − 62 = 315，只超 1 点；设计原答复写明「iPhone 16、402 不变」，
    /// 所以这 1 点算放得下（第三家右缘被切掉 1 点，肉眼看不出）；SE（375，内容宽 297）超出 19，照旧收。
    static let fitSlack: CGFloat = 1

    /// 量不出宽 / 没有店 / 三家整块放得下（超出不到 `fitSlack`）= 稿图的 78 / 9；放不下 = 72 / 8；还放不下 = 70 / 8。
    static func metrics(available: CGFloat, shopCount: Int, decorations: STStreetDecorations) -> Metrics {
        guard available > 0, shopCount > 0 else { return normal }
        for m in [normal, compact, tight] where blockWidth(shopCount: shopCount, decorations: decorations, metrics: m) <= available + fitSlack {
            return m
        }
        return tight
    }
}

private struct STShopMetricsKey: EnvironmentKey {
    static let defaultValue = STShopFit.normal
}

extension EnvironmentValues {
    /// 街上店面的宽 / 间距（见 `STShopFit`）。默认 78 / 9。
    var stShopMetrics: STShopFit.Metrics {
        get { self[STShopMetricsKey.self] }
        set { self[STShopMetricsKey.self] = newValue }
    }
}

/// 量这一块街自己的宽（`onGeometryChange`）、按它算店面宽 / 间距、用 `\.stShopMetrics` 往下传。402 及更宽（`\.stNarrow` = false）永远是 78 / 9。
/// 套在 `STStreetScroller` 里放那一排的 `ScrollViewReader` 外面：量到的宽 = 这一块街的宽（占满整行）；里面的店面和那一排的 HStack（`STShopRowStack`）读环境值。
/// ⚠️ 类型深度（`scripts/measure-type-depth.py`，峰值 ≈ genD × 1,216 + opqD × 7,184）：直接写 `.modifier(STShopFitModifier(…))`，别包成返回 `some View` 的扩展方法
/// （多一层不透明类型：实测包成 `.stShopFit(…)` 套在 body 最外层时，画廊用的 STStreetRow.o 33,824 → 49,408 B）。
/// 第一帧还没量到宽（0）时按稿图的 78 / 9 排，量到之后立刻按算出来的排。
struct STShopFitModifier: ViewModifier {
    let shopCount: Int
    let decorations: STStreetDecorations

    @Environment(\.stNarrow) private var narrow
    @State private var availableWidth: CGFloat = 0

    private var metrics: STShopFit.Metrics {
        narrow ? STShopFit.metrics(available: availableWidth, shopCount: shopCount, decorations: decorations) : STShopFit.normal
    }

    func body(content: Content) -> some View {
        content
            .environment(\.stShopMetrics, metrics)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
    }
}

/// 一排店面的 HStack（底对齐）：店与店的间距读环境值 `\.stShopMetrics`（默认 9）。
struct STShopRowStack<Content: View>: View {
    @Environment(\.stShopMetrics) private var metrics
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .bottom, spacing: metrics.gap) { content }
    }
}
