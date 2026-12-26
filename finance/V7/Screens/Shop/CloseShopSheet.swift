//
//  CloseShopSheet.swift
//  finance · v7 U5 店 —— 34 关店（底部弹层）
//
//  screens.html 34-close-shop：sheet({ title: 关掉咖啡铺？, sub: 只是招牌收起来，不是删 })
//   → rc（小票 · 额度 · 掌柜 · 街上 · 再开）→「取消」「✕ 关店」（橙色：危险操作）。
//  单子 = `ShopConsequences.forClose`；确认 → `ShopsEngine.closeShop`（U5 补的：关店 + 额度作废 + 规则改指向，一条回执、可撤销）。
//  规则改指向哪家 = `ShopsEngine.suggestedTarget`（单子上写的那家就是真改过去的那家）。
//

import SwiftUI
import SwiftData

struct CloseShopSheet: View {
    let shopID: UUID

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @State private var title = ""
    @State private var lines: [ShopConsequences.Line] = []
    @State private var redirect: UUID?
    @State private var error: String?
    @State private var prepared = false

    init(shopID: UUID) { self.shopID = shopID }

    var body: some View {
        STBottomSheet(title: title, sub: L("只是招牌收起来，不是删", "The sign comes down; nothing is deleted")) {
            STReceipt(lines: lines.map { ($0.key, $0.value) })
            if let error {
                STNote(error, color: ST.Color.orange)
            }
        } buttons: {
            STButton(L("取消", "Cancel"), style: .paper, small: true, expand: true) { router.dismissSheet() }
            STButton(L("关店", "Close shop"), icon: "x", style: .orange, small: true, expand: true) { close() }
        }
        .task { prepare() }
    }

    private func prepare() {
        guard !prepared, let shop = ShopsEngine.shop(id: shopID, context: context) else { return }
        prepared = true
        let target = ShopsEngine.suggestedTarget(for: shop, context: context)
        redirect = target?.id
        title = L("关掉\(ShopCopy.pu(shop))？", "Close the \(ShopCopy.name(shop)) shop?")
        lines = ShopConsequences.forClose(shop, redirectTo: target, context: context)
    }

    private func close() {
        guard let shop = ShopsEngine.shop(id: shopID, context: context) else { router.dismissSheet(); return }
        let target = redirect.flatMap { ShopsEngine.shop(id: $0, context: context) }
        do {
            try ShopsEngine.closeShop(shop, voidLimit: true, redirectRulesTo: target, context: context)
            router.dismissSheet()
        } catch ShopsEngine.ShopError.alreadyClosed {
            router.dismissSheet()
        } catch {
            self.error = LedgerWriteGate.failureLine(otherwise: L("出票口卡纸了，再来一次", "The printer jammed, try again"))
        }
    }
}
