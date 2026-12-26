//
//  DuoPageChrome.swift
//  finance · V7 / Shell / Duo（iPhone Duo 适配 D4 · 每一页的外框，契约 §2.4、§6.2）
//
//  Duo 壳给每一页（频道根页与 push 进来的页、掌柜对话）套 `STDuoPageChrome`，代替手机的 `STRoutePageChrome`：
//   ① 条那一边让出条宽：`safeAreaPadding`（不是 `padding`）。页面内容在格里排；页面里 `.ignoresSafeArea()` 的东西（页面自带的弹层宿主、页底色）
//      照样铺到条那一列上，暗幕才压得暗条（契约 §2.4 末条、§4「宿主留在页面里」）。读 `stPane.sheetRailInset`：Duo 且条在那一边 = 条宽，否则 0。
//      ⚠️ 要扣掉 UIKit 已经给的那一份：导航栈里的页背后是 UIKit 的导航控制器，拿的是窗口的真安全区，SwiftUI 这边祖先上的 `.ignoresSafeArea()` 去不掉它
//      （`DuoShellHostTests.railInsetIsYieldedOnlyOnceInsideNavigationPages`：用 `additionalSafeAreaInsets.right = 84` 模拟 Duo 上条那 84，
//      不扣时页面那一行宽 298 = 466 − 84 − 84，让了两份）。真安全区由壳读（`\.duoRealInsets`），这里只补差额 `max(0, 条宽 − 真安全区)`；
//      条那一边的真安全区是 0（分屏左的条实测是 0，用兜底宽 84）时照旧补满条宽，并且先忽略外面给这一页的那一边（`droppedEdges`）：
//      第 5 轮在多窗口变体上量到分屏左导航栈里的页从外面收到左边 84、壳读到的是 0，不忽略就让了两份（内容左边 180，契约 96）。
//   ② 藏掉系统导航栏与返回钮、铺页底色（同 `STRoutePageChrome`）。
//   ③ 页面往上发的方钮（`STRailToolsKey`）：`overlayPreferenceValue` 收**这一页自己发的**（栈里底下的页也在发，D3a 量过，所以每页自己的外框各收各的），
//      画在条那一列里（`DuoRailToolsColumn`）。
//      ⛔ 不用 `onPreferenceChange` 把工具存进状态再画：`STRailTool` 的 `==` 不比 action，存下的闭包会停在旧的那一份（见 `STRailTool.swift` 文件头）。
//  手机族没人套它（走 `STRoutePageChrome`）；`stPane.rail == nil`（手机、竖着的上格、两格里不挨条的 App 格）时第 ① ③ 两样什么都不做。
//

import SwiftUI

/// 壳读到的窗口真安全区（不含键盘；`DuoShell` 放进环境）。导航栈里的页（UIKit 导航控制器）自己已经拿着这一份，`STDuoPageChrome` 让条宽时要扣掉它。
/// 没人放 = 全 0（只有 Duo 的壳套 `STDuoPageChrome`，手机没人读）。
struct DuoRealInsetsKey: EnvironmentKey {
    static let defaultValue = EdgeInsets()
}

extension EnvironmentValues {
    var duoRealInsets: EdgeInsets {
        get { self[DuoRealInsetsKey.self] }
        set { self[DuoRealInsetsKey.self] = newValue }
    }
}

struct STDuoPageChrome: ViewModifier {
    @Environment(\.stPane) private var pane
    @Environment(\.duoRealInsets) private var real

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.leading, max(0, pane.sheetRailInset(.leading) - real.leading))
            .safeAreaPadding(.trailing, max(0, pane.sheetRailInset(.trailing) - real.trailing))
            .ignoresSafeArea(.container, edges: Self.droppedEdges(pane: pane, real: real))
            .toolbar(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden(true)
            .background(ST.Color.page.ignoresSafeArea())
            .overlayPreferenceValue(STRailToolsKey.self) { tools in
                DuoRailToolsColumn(tools: tools, rail: pane.rail)
            }
    }

    /// 条那一边、壳读到的真安全区是 0（只有分屏左：竖条在左、那一边安全区实测 0，条宽用兜底 84）⇒ 先忽略外面给这一页的那一边，再由上面补满条宽。
    /// 为什么（第 5 轮实测，多窗口变体、Duo 模拟器 27.2，`1.1-材料/折叠屏/第5轮/分屏翻转-分析.md`）：分屏左的窗口安全区左边是 0（壳读到 0、UIKit 窗口也是 0），
    /// 可导航栈里的页从外面收到的左边是 84 —— 系统在竖条那一边又给了一份，壳读不到 ⇒ 上面补满 84 之后页面让了 168（稿图 163 / 236 的内容左边到了 180，契约是 96）。
    /// 那一边真安全区不是 0（外屏、横着两格、分屏右：都是 84）时一个都不忽略，和改前逐字一样；没有条的那一边也不忽略。
    /// 不在导航栈里的掌柜对话拿默认的全 0 真安全区，也会走到这一支，但它从外面收到的左右本来就是 0（画布忽略了所有安全区），忽略 0 什么都不变。
    static func droppedEdges(pane: STPaneMetrics, real: EdgeInsets) -> Edge.Set {
        let tol = STPostureRules.edgeTolerance
        var edges: Edge.Set = []
        if pane.sheetRailInset(.leading) > 0, real.leading <= tol { edges.insert(.leading) }
        if pane.sheetRailInset(.trailing) > 0, real.trailing <= tol { edges.insert(.trailing) }
        return edges
    }
}

/// 条那一列里的方钮：在 `rail.edge` 那一边、宽 `rail.width`、水平居中，顶 = `rail.toolsTop`（`STRailSpec.toolsTop` 已含设计层的 14）。
/// 页面的原点就是场景顶（strip / dual 的 App 列 minY 都是 0），所以从页面顶往下量就是场景坐标。整块 `.ignoresSafeArea()`：条在安全区里。
/// `rail == nil` 或 `tools.isEmpty` 时什么都不画。
struct DuoRailToolsColumn: View {
    let tools: [STRailTool]
    let rail: STRailSpec?

    var body: some View {
        if let rail, !tools.isEmpty {
            STRailToolColumn(tools: tools.stRailOrdered)
                .frame(width: rail.width)
                .padding(.top, rail.toolsTop)
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: rail.edge == .trailing ? .topTrailing : .topLeading)
                .ignoresSafeArea()
        }
    }
}
