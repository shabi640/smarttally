//
//  STShopPayPage.swift —— kit.js `shopPage({ cat, skText, skPaper, amount, fields, go })`（06 进店 / 07 掌柜带路 / 18 AA 的整页组合件）
//
//  .page.full > .shophead（店招 shopsign(cat, 'SHOP · 进店') + 右边 .sq ×）
//             + sk(掌柜一句) + .amt2（「£ GBP」+ 金额 / 占位 0）+ .fields + .pad
//  .dock（left 16 / right 16 / bottom 30）：有金额 → lime 付款钮；没有 → dim「先输入金额」
//  .shophead { padding-top: 60px; display: flex; align-items: center; justify-content: space-between; gap: 10px }
//  ⚠️ 和所有页头一样从屏幕顶量（含状态栏）：整页贴屏幕顶放。
//

import SwiftUI

struct STShopPayPage<Fields: View>: View {
    var icon: String
    var name: String
    var keeperText: STStripPart
    var keeperPaper: Bool = false
    var currency: String
    var amount: String?
    /// 付款钮文案；nil = 还没金额（dim「先输入金额」）
    var go: String?
    var goIcon: String? = "check"
    var onClose: () -> Void
    var onKey: (STNumPad.Key) -> Void
    var onGo: () -> Void
    var fields: Fields

    @Environment(\.stEnglish) private var en

    init(icon: String, name: String, keeperText: STStripPart, keeperPaper: Bool = false, currency: String, amount: String?,
         go: String?, goIcon: String? = "check", onClose: @escaping () -> Void = {}, onKey: @escaping (STNumPad.Key) -> Void = { _ in },
         onGo: @escaping () -> Void = {}, @ViewBuilder fields: () -> Fields) {
        self.icon = icon; self.name = name; self.keeperText = keeperText; self.keeperPaper = keeperPaper; self.currency = currency
        self.amount = amount; self.go = go; self.goIcon = goIcon; self.onClose = onClose; self.onKey = onKey; self.onGo = onGo
        self.fields = fields()
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            STFlow {
                HStack(alignment: .center, spacing: 10) {
                    STShopSign(icon: icon, name: name, small: en ? "SHOP · ENTER" : "SHOP · 进店")
                    Spacer(minLength: 0)
                    STSquareButton(icon: "x", action: onClose)
                }
                .padding(.top, 60)
                STKeeperBubble(text: keeperText, paper: keeperPaper)
                STAmountBox(currency: currency, amount: amount)
                STFields { fields }
                STNumPad(onKey: onKey)
            }
            .padding(.horizontal, ST.M.pageLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            STDock {
                if let go {
                    STButton(go, icon: goIcon, style: .lime, expand: true, fitting: [], action: onGo)
                } else {
                    STButton(en ? "Enter an amount first" : "先输入金额", style: .dim, expand: true)
                }
            }
        }
        .background(ST.Color.page)
    }
}
