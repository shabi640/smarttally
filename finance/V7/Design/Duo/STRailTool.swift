//
//  STRailTool.swift —— iPhone Duo 适配 · 页面的方钮交给条（契约 §6.2）
//
//  Duo 上贴着条的那一格（`stPane.rail != nil`）不在页眉里画方钮（返回 / 关闭 / 页眉右上的方钮），
//  改成往上「发」一份 `STRailTool`；条那一列把它们画成 44 × 44 的 `STSquareButton`，间隔 8
//  （kit.css 62 行 `.sq`、1196 行 `.duo .dtools` 的 gap；1183 行 `.duo .dpane.bar …` 说明格里的方钮 display: none）。
//  带字的钮留在原地（RULINGS G2-3）。
//
//  发的一头：`.stRailTools([...])`（传 [] = 什么都不发）。用 `transformPreference` 追加在子视图发的后面，不覆盖。
//
//  收的一头怎么收（给 D3b 的 `STDuoPageChrome` 与壳）：
//    ✅ 用 `overlayPreferenceValue(STRailToolsKey.self) { tools in … }` 或 `backgroundPreferenceValue` ——
//       闭包每次拿到的都是这一轮新发的值，`action` 是新的闭包。
//    ⛔ 别用 `onPreferenceChange` 把值存进 `@State` / 模型再画：`STRailTool` 的 `==` 不比 `action`
//       （按钮的动作每轮渲染都是新闭包，比了就永远「变了」），`onPreferenceChange` 在 `==` 相等时不再回调，
//       存下来的闭包会停在旧的那一份，点下去跑的是旧页面状态。
//    画的时候交给 `STRailToolColumn(tools: tools.stRailOrdered)`（排好返回、关闭在最上面的顺序再给列）。
//
//  主线上的现状：这一份从折叠屏支线 `1.1-wip/duo`（`5612c654`）逐字照搬，只多这一段说明和下面 `stRailTools` 注释里的一处改写。
//  主线上没有任何视图往上发、也没有任何壳来收（壳、页眉里的方钮接线、`STSquareButton` 贴条的改动都在折叠屏那一轮来）
//  ⇒ 手机上不起作用，只是编进去、由 `D3aRailTests` 测它自己。
//

import SwiftUI

/// 页面发给条的一颗方钮。
struct STRailTool: Identifiable, Equatable {
    /// 返回、关闭排在最上面（`stRailOrdered`），其余（页眉右上的方钮）照发来的顺序。
    enum Role: Int, Sendable { case back, close, action }

    /// 同一页里不重复（"back"、"close"、"more"…）
    let id: String
    /// STIcon 名
    var icon: String
    /// 读屏念的名字（只有图标的钮必须给）
    var label: String
    var role: Role
    var action: () -> Void

    /// 只比 id / icon / label / role，不比 action（见文件头：为什么收的一头不能存它）。
    static func == (a: STRailTool, b: STRailTool) -> Bool {
        a.id == b.id && a.icon == b.icon && a.label == b.label && a.role == b.role
    }
}

/// 收集页面发的方钮：多个子视图各发各的，追加在一起。
struct STRailToolsKey: PreferenceKey {
    static let defaultValue: [STRailTool] = []
    static func reduce(value: inout [STRailTool], nextValue: () -> [STRailTool]) {
        value.append(contentsOf: nextValue())
    }
}

extension View {
    /// 往条上发方钮：用 `transformPreference` 追加（子视图发的在前、这里追加的在后，
    /// 折叠屏支线的 `D3aRailTests.shopHeadAppendsAfterChildrenTools` 量过，那一条随店招 `STShopHead` 在折叠屏那一轮来）；
    /// `.preference(key:value:)` 和子视图发的值怎么合没量过，别换成它。
    /// 传 [] = 什么都不发。
    func stRailTools(_ tools: [STRailTool]) -> some View {
        transformPreference(STRailToolsKey.self) { $0.append(contentsOf: tools) }
    }
}

extension Array where Element == STRailTool {
    /// 条上的顺序：返回、关闭在最上面（back 在 close 前），其余照发来的顺序（稳定排序）。
    var stRailOrdered: [STRailTool] {
        enumerated()
            .sorted { a, b in
                a.element.role.rawValue != b.element.role.rawValue
                    ? a.element.role.rawValue < b.element.role.rawValue
                    : a.offset < b.offset
            }
            .map(\.element)
    }
}

/// 条上的方钮那一列：`STSquareButton`（44 × 44），间隔 8（`STRailSpec.toolGap`，kit.css 1196 行 `.dtools`）。
/// 按给的顺序画（要排好序就传 `tools.stRailOrdered`）；`ForEach` 用下标当 id，所以两颗钮 id 重复也不出事。
struct STRailToolColumn: View {
    var tools: [STRailTool]

    var body: some View {
        VStack(spacing: STRailSpec.toolGap) {
            ForEach(Array(tools.enumerated()), id: \.offset) { _, tool in
                STSquareButton(icon: tool.icon, label: tool.label, action: tool.action)
                    // 条在安全区里，`STSquareButton` 的白底（`.background` 默认铺满安全区）会在方钮右边铺出一块（Duo 内屏横着实拍）：
                    // 裁回自己的框。它的 3pt 边是 strokeBorder 画在框里面，裁不掉。
                    .clipped()
            }
        }
    }
}
