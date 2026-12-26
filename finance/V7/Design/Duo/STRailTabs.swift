//
//  STRailTabs.swift —— iPhone Duo 适配 · 条底四格（契约 §6.2「条底四格」，kit.css 1198–1205 行）
//
//  .duo .dtabs { margin-top: auto; width: 48px; background: --black; flex column; outline: 2px solid #26262B }   1198
//  .duo .dtabs .ch { height: 68px; center; writing-mode: vertical-rl; color: --white; font: 900 14px/1;
//                    letter-spacing: .22em; border-bottom: 2px solid #26262B }                                    1199
//  .duo .dtabs .ch small { display: none }   只写名字，不写「CH·01」                                              1200
//  .duo .dtabs .ch.on { background: --lime; color: --black }                                                       1201
//  .duo .dtabs .ch:last-child { border-bottom: 0 }                                                                 1202
//  英文：.ch { font-size: 12px; letter-spacing: .08em; height: 76px }                                             1205
//  ⇒ kit.css 7 行 `* { box-sizing: border-box }`：每格高 68 / 76 含下边那 2pt，四格共 272 / 304；
//    outline 画在框外、不占位（这里用比框大 2pt 的底板画，不改布局尺寸）。
//  颜色两种主题一样：kit.css 没有给 `.dtabs` 写白天的覆盖（稿图 147 白天也是黑底）。
//
//  亮的是 App 格的频道；两格时「掌柜」那一格也亮（`keeperLit`，契约 §6.2）。点哪一格怎么办由壳定（`onSelect`）。
//  ⚠️ 名字别叫 STStrip：`Design/Components/STStrip.swift` 已占。
//
//  主线上的现状：从折叠屏支线 `1.1-wip/duo`（`5612c654`）逐字照搬，只多这一段说明。主线上没有任何视图放它（壳在折叠屏那一轮来）
//  ⇒ 手机上不起作用，只是编进去、由 `D3aRailTests` 量它渲出来的尺寸。
//

import SwiftUI

struct STRailTabs: View {
    /// App 格的频道（亮）
    var active: STChannel
    /// 两格时「掌柜」那一格也亮
    var keeperLit: Bool = false
    var onSelect: (STChannel) -> Void = { _ in }

    @Environment(\.stEnglish) private var en

    /// 宽：kit.css 1198 行
    static let width: CGFloat = STRailSpec.tabsWidth

    /// 每格高：中文 68（kit.css 1199）/ 英文 76（kit.css 1205）
    static func cellHeight(english: Bool) -> CGFloat { english ? 76 : 68 }

    /// 格与格之间、outline 的颜色：kit.css 1198 / 1199 行的 `#26262B`（和 STSpine 的夜街分隔线同一个值）
    private static let line = ST.Color.hex(0x26262B)

    var body: some View {
        let count = STChannel.allCases.count
        let cellH = Self.cellHeight(english: en)
        VStack(spacing: 0) {
            ForEach(Array(STChannel.allCases.enumerated()), id: \.element) { i, ch in
                let on = ch == active || (keeperLit && ch == .keeper)
                Button { onSelect(ch) } label: {
                    STVerticalText(ch.title(english: en),
                                   .sans(.black, en ? 12 : 14, lh: 1, em: en ? 0.08 : 0.22))
                        .foregroundStyle(on ? ST.Color.black : ST.Color.white)
                        .frame(width: Self.width, height: cellH)
                        // 条在安全区里，底色默认会铺出去（Duo 内屏横着实拍：荧光黄铺到屏幕右边缘、「掌柜」那格铺到屏幕底）⇒ 不忽略安全区
                        .background(on ? ST.Color.lime : Color.clear, ignoresSafeAreaEdges: [])
                        .overlay(alignment: .bottom) {
                            if i < count - 1 { Rectangle().fill(Self.line).frame(height: 2) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(STPressStyle())
                .accessibilityLabel(Text(verbatim: ch.title(english: en)))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(width: Self.width)
        .background(ST.Color.black, ignoresSafeAreaEdges: [])   // 同上：条在安全区里，黑底不往安全区里铺
        .background {
            // outline: 2px solid #26262B —— 画在框外、不占位：底板比框每边大 2pt，压在黑底后面
            Rectangle().fill(Self.line).padding(-2)
        }
    }
}
