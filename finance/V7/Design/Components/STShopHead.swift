//
//  STShopHead.swift —— kit.css `.shophead`（进店页、新建店页顶上的「店招 + ✕」）
//
//  .shophead { padding-top: 60px; display: flex; align-items: center; justify-content: space-between; gap: 10px }   229 行
//  Duo：.duo .dpane .shophead { padding-top: 18px }                                                                1176 行
//       .duo .dpane.bar .shophead > .sq { display: none }   贴着条的格里 ✕ 不画、搬到条上                            1183 行
//
//  收编 ShopPayPage.header 与 NewShopPage.head 手写的那一份（契约 §6.2）；这一段只建组件，两个页面 D5 才换。
//
//  手机上（默认环境值 `stPane = .phone`）画出来和手写的逐像素相同：HStack(center, 10) { 店招, Spacer, ✕ }，顶上 `shopHeadTop`（= 60）。
//  贴着条（`stPane.rail != nil`）：✕ 透明、不可点、读屏藏起，同一个钮改成往条上发一颗「关闭」方钮（`STRailTool`）。
//
//  ⚠️ 类型深度（契约 §7 / 记忆「SwiftUI 类型深度撑爆真机栈」）：body 里**不用 if / switch 分两支**，
//     永远同一棵树，只改透明度 / 命中 / 读屏和发不发工具 —— D5 要把它塞进本来就深的页面。
//

import SwiftUI

struct STShopHead<Sign: View>: View {
    var closeLabel: String
    var onClose: () -> Void
    var sign: Sign

    @Environment(\.stPane) private var pane

    init(closeLabel: String, onClose: @escaping () -> Void, @ViewBuilder sign: () -> Sign) {
        self.closeLabel = closeLabel
        self.onClose = onClose
        self.sign = sign()
    }

    var body: some View {
        let onRail = pane.rail != nil
        HStack(alignment: .center, spacing: 10) {
            sign
            Spacer(minLength: 0)
            STSquareButton(icon: "x", label: closeLabel, action: onClose)
                .opacity(onRail ? 0 : 1)
                .allowsHitTesting(!onRail)
                .accessibilityHidden(onRail)
        }
        .padding(.top, pane.shopHeadTop)
        .stRailTools(onRail ? [STRailTool(id: "close", icon: "x", label: closeLabel, role: .close, action: onClose)] : [])
    }
}
