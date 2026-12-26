//
//  STList.swift —— kit.js `list(items)` / kit.css `.list`（设置、店的管理、规则、保修柜、弹层里的开关行）
//
//  .list { margin-top: 8px; background: var(--panel); border: 3px solid var(--black) }
//  [data-theme="light"] .list { border-color: var(--black) }
//  .sheet .list { background: var(--panel-2); border-color: var(--line) }
//  [data-theme="light"] .sheet .list { background: #FFFFFF; border-color: var(--black) }
//  .compact .li { padding: 8px 14px }（16 / 16b「账本」那一节：`<div class="compact">${list(…)}</div>`）⇒ `compact: true`
//  行与行之间的 2px 线 = 行的 `border-bottom: 2px solid var(--line)`（.li:last-child { border-bottom: 0 }）。
//  由列表在两行之间画（SwiftUI 里给拆开的子视图设环境不会传进子视图 —— 实测），
//  拖起来的那一行（.li.lift 自己 3px 黑框）和虚线空位（.li.hole 四边虚线）后面不画：行用 containerValue 报给列表。
//  线色：--line；弹层里 --line；白天弹层里 #E5E3DA（.sheet .li / [data-theme="light"] .sheet .li 的 border-color）。
//
//  边框画在底层（不是 overlay）：CSS 的子元素压在父元素的边框上 —— 拖起来那一行（.li.lift：右移 6、转 −1.2°、z-index 2）
//  伸出列表右边框时，盖住边框的是行，不是边框盖住行（36-reorder）。
//

import SwiftUI

struct STList<Content: View>: View {
    var compact: Bool
    let content: Content

    @Environment(\.colorScheme) private var scheme
    @Environment(\.stInSheet) private var inSheet

    init(compact: Bool = false, @ViewBuilder content: () -> Content) {
        self.compact = compact
        self.content = content()
    }

    var body: some View {
        let light = scheme == .light
        // 底：--panel；弹层里 --panel-2，白天弹层里 #FFFFFF
        let bg: Color = inSheet ? (light ? ST.Color.pureWhite : ST.Color.panel2) : ST.Color.panel
        // 边：--black；夜街弹层里 --line（白天弹层里又回到 --black）
        let border: Color = (inSheet && !light) ? ST.Color.line : ST.Color.black
        let rule: Color = (inSheet && light) ? ST.Color.hex(0xE5E3DA) : ST.Color.line
        Group(subviews: content.environment(\.stListCompact, compact)) { subviews in
            VStack(spacing: 0) {
                ForEach(subviews) { row in
                    row
                    if row.id != subviews.last?.id && !row.containerValues.stListNoRule {
                        Rectangle().fill(rule).frame(height: 2)
                    }
                }
            }
        }
        .padding(3)
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                bg
                Rectangle().strokeBorder(border, lineWidth: 3)
            }
        }
        .stDefaultMargin(top: 8)
    }
}

// MARK: - 列表给行的环境

/// `.compact .li`：这一张列表的行收紧成 8px 14px。
struct STListCompactKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var stListCompact: Bool {
        get { self[STListCompactKey.self] }
        set { self[STListCompactKey.self] = newValue }
    }
}

// MARK: - 行报给列表的

/// 这一行后面不画 2px 分隔线（.li.lift 自带 3px 黑框、.li.hole 自带虚线框）。
struct STListNoRuleKey: ContainerValueKey {
    static let defaultValue = false
}

extension ContainerValues {
    var stListNoRule: Bool {
        get { self[STListNoRuleKey.self] }
        set { self[STListNoRuleKey.self] = newValue }
    }
}
