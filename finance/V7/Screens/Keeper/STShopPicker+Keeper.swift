//
//  STShopPicker+Keeper.swift
//  finance · v7 屏幕组 U6 —— 59 屏「「Pret」记到哪家店？」的选店栏：长相逐条照设计层 `STShopPicker`（kit.css `.pick` `.pi`），
//  只多一样：**超出的行能滚**。
//
//  为什么不直接用 `STShopPicker`：它照 kit.css `max-height: 420px; overflow: hidden` 把超出的行裁掉（DESIGN-NOTES：
//  「要滚动交给外面的弹层」），而规则能指向任何一家开着的店（夹具 10 家，连「房子」「订阅」都有规则）——裁掉就点不到了。
//  59 稿图只画了三行（现在这家 + 两家），所以这里默认露出三行（和稿图一样高），其余在框里往下滚；出现时闪一下滚动条提示还有。
//  三行之外还有行时，第三行底下那道 2px 分隔线落在可视区外面（和稿图三行的样子一样）。
//  ⚠️ 行的画法是从 `STShopPicker.row` 抄来的（那个函数是 private）：设计层改了行的样子要同步这里；
//     更好的做法是设计层给 `STShopPicker` 加一个「可滚 / 露几行」的参数，这个文件就可以删（U6-NOTES ⑤）。
//

import SwiftUI

struct KeeperShopList: View {
    let items: [STShopPickItem]
    var selected: String?
    /// 露出几行（稿图 59：3）。
    var visibleRows: Int = 3
    var onSelect: (STShopPickItem) -> Void

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme
    @State private var rowHeights: [Int: CGFloat] = [:]

    /// 量到之前的行高：padding 9 + 9、店名 14 × 1.2 + 小字 9 × 1.5（图标块 30 比这矮），非最后一行再加 2px 分隔线。
    private static let estimatedRow: CGFloat = 9 + 9 + 14 * 1.2 + 9 * 1.5 + 2

    init(items: [STShopPickItem], selected: String?, visibleRows: Int = 3, onSelect: @escaping (STShopPickItem) -> Void = { _ in }) {
        self.items = items; self.selected = selected; self.visibleRows = visibleRows; self.onSelect = onSelect
    }

    var body: some View {
        let light = scheme == .light
        let bw: CGFloat = light ? 3 : 2
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { i in
                    row(items[i], last: i == items.count - 1)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowHeights[i] = $0 }
                }
            }
        }
        .scrollIndicatorsFlash(onAppear: true)
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: viewportHeight)
        .padding(bw)
        .frame(maxWidth: .infinity)
        .background(light ? ST.Color.pureWhite : ST.Color.panel2)
        .stBorder(bw, light ? ST.Color.black : ST.Color.line)
        .stDefaultMargin(top: 12)
    }

    /// 可视区高 = 前几行的高之和；后面还有行时减掉最后一道分隔线（落到可视区外）。
    private var viewportHeight: CGFloat {
        let n = min(max(visibleRows, 1), items.count)
        guard n > 0 else { return 0 }
        let sum = (0..<n).reduce(CGFloat(0)) { $0 + (rowHeights[$1] ?? Self.estimatedRow) }
        return n < items.count ? sum - 2 : sum
    }

    // 以下照抄 `STShopPicker.row`（白天 / 夜街配色、选中行荧光黄 + 黑底荧光黄图标块 —— 设计层 11-09 拍板）。
    private func row(_ it: STShopPickItem, last: Bool) -> some View {
        let light = scheme == .light
        let on = it.id == selected
        let icBg: Color = on ? ST.Color.black : (light ? ST.Color.black : ST.Color.white)
        let icFg: Color = on ? ST.Color.lime : (light ? ST.Color.pureWhite : ST.Color.black)
        let line: Color = light ? ST.Color.hex(0xE5E3DA) : ST.Color.line
        return Button { onSelect(it) } label: {
            HStack(spacing: 10) {
                STIcon(it.icon, size: 17)
                    .foregroundStyle(icFg)
                    .frame(width: 30, height: 30)
                    .background(icBg)
                    .frame(width: 34, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: it.name)
                        .stType(.sans(.black, en ? 13 : 14, lh: 1.2))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: it.sub)
                        .stType(.mono(9, lh: 1.5))
                        .foregroundStyle(on ? ST.Color.hex(0x3A4A00) : ST.Color.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    if on { STIcon("check", size: 20, strokeWidth: 3) }
                }
                .frame(width: 24, alignment: .leading)
            }
            .foregroundStyle(on ? ST.Color.black : ST.Color.ink)
            .padding(.vertical, 9)
            .padding(.horizontal, 12)
            .padding(.bottom, last ? 0 : 2)
            .overlay(alignment: .bottom) {
                if !last { Rectangle().fill(line).frame(height: 2) }
            }
            .background(on ? ST.Color.lime : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
