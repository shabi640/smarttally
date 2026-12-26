//
//  RenameSheet.swift
//  finance · v7 U5 店 —— 32 改名（底部弹层，带系统键盘）
//
//  screens.html 32-rename：sheet({ title: 改名 · 咖啡, sub: 小票、月结单、掌柜的猜词、街上的招牌都跟着换 })
//   → fields（NAME 咖啡馆| + 灰标「9 次 · £42」：提醒改的是谁）→ 键盘（稿里画的是示意，契约：用系统键盘）→「取消」「✓ 改好」。
//  确认 → `ShopsEngine.rename`（小票、规则、固定账单、月结单的行、保修柜一起换；可撤销）。
//  默认店：写回它自己的默认名（「咖啡」/「Coffee」）= 还原成规范名，两种语言照旧各印各的；和现在一样 = 什么都不写。
//  键盘：D2 起设计层的 `STSheetHost` 自己让键盘（面板底边距撑到键盘顶）；原来本文件的 `ShopKeyboardLift` 垫高 K2 删了。
//

import SwiftUI
import SwiftData

struct RenameSheet: View {
    let shopID: UUID

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @State private var draft = ""
    @State private var shownName = ""
    @State private var tag = ""
    @State private var error: String?
    @State private var prepared = false
    @FocusState private var focused: Bool

    init(shopID: UUID) { self.shopID = shopID }

    private var clean: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        STBottomSheet(title: L("改名 · \(shownName)", "Rename · \(shownName)"),
                      sub: L("小票、月结单、掌柜的猜词、街上的招牌都跟着换",
                             "Receipts, statements, the Keeper's guesses and the street sign all follow")) {
            STFields {
                STInputField(k: "NAME", text: $draft, placeholder: shownName, focus: $focused) {
                    STTag(tag, style: .ghost)
                }
                .onSubmit { save() }
            }
            if let error {
                STNote(error, color: ST.Color.orange)
            }
        } buttons: {
            STButton(L("取消", "Cancel"), style: .paper, small: true, expand: true) { router.dismissSheet() }
            STButton(L("改好", "Done"), icon: "check", style: clean.isEmpty ? .dim : .lime, small: true, expand: true) { save() }
        }
        .onChange(of: draft) { _, _ in error = nil }
        .task {
            prepare()
            try? await Task.sleep(for: .milliseconds(320))      // 等弹层滑上来（STSheetHost 220ms）再弹键盘
            focused = true
        }
        .onDisappear { ShopMockupState.renameDraft = nil }
    }

    private func prepare() {
        guard !prepared, let shop = ShopsEngine.shop(id: shopID, context: context) else { return }
        prepared = true
        shownName = ShopCopy.name(shop)
        let tile = StreetEngine.shops(currency: ShopMoney.home, context: context).first { $0.category.id == shopID }
        if let tile, tile.visits > 0 {
            tag = "\(ShopCopy.visits(tile.visits)) · \(ShopMoney.whole(tile.monthTotal, ShopMoney.home))"
        } else {
            tag = L("本月还没来过", "not yet this month")
        }
        // AI 接口批 C3：掌柜带来的新名字（`propose_shop(rename)`，取走即清；按「改好」才写）。
        draft = AssistantPagePrefill.takeRename(shopID: shopID) ?? ShopMockupState.renameDraft ?? shownName
    }

    private func save() {
        guard let shop = ShopsEngine.shop(id: shopID, context: context) else { router.dismissSheet(); return }
        guard !clean.isEmpty else {
            error = L("名字不能空着", "The name can't be empty")
            return
        }
        let target = Self.storedName(for: clean, shop: shop)
        guard target != shop.name else { router.dismissSheet(); return }
        do {
            try ShopsEngine.rename(shop, to: target, context: context)
            router.dismissSheet()
        } catch ShopsEngine.ShopError.unchanged {
            router.dismissSheet()
        } catch ShopsEngine.ShopError.duplicateName {
            error = L("已经有一家叫「\(clean)」的店了", "There's already a shop called \"\(clean)\"")
        } catch ShopsEngine.ShopError.reservedName {
            error = L("「钱庄」留给钱庄了，换个名字", "\"Bank\" belongs to the Bank, pick another name")
        } catch {
            self.error = LedgerWriteGate.failureLine(otherwise: L("出票口卡纸了，再来一次", "The printer jammed, try again"))
        }
    }

    /// 写进库的名字：默认店写回它自己的默认名（中文 / 英文都算）⇒ 规范名（显示照旧按语言翻）；其余原样。
    static func storedName(for clean: String, shop: TransactionCategory) -> String {
        if let key = shop.systemKey, let def = DefaultShops.shop(systemKey: key) {
            let k = ShopNaming.foldKey(clean)
            if k == ShopNaming.foldKey(def.zh) || k == ShopNaming.foldKey(def.canonicalName) { return def.canonicalName }
        }
        return clean
    }
}
