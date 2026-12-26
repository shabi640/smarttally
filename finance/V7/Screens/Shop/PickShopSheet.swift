//
//  PickShopSheet.swift
//  finance · v7 U5 店 —— 33 选一家店（底部弹层）
//
//  screens.html 33-pick：sheet({ title: 并进哪家？, sub: 咖啡铺的 10 张小票会搬过去 · 自己开的店也能选 })
//   → pick（图标 + 名字 + 几次多少 / 额度 / 自己开的；选中的荧光黄带勾）→「取消」「✓ 就这家」。
//  UI-SPEC §3.12：合并页的「换一家」、账单的「换店」、开新店的 PLACE 都用这一层。
//   · 路由来的 `STSheet.pickShop(purpose)` = `PickShopSheet(purpose:)`：「就这家」→ `router.deliverShopPick(id, for: purpose)`，
//     打开它的那一页 `consumeShopPick(for:)` 取走（N-NOTES ②）。预选：打开前 `ShopPickContext.preselect(id, for: purpose)`。
//   · 24 PLACE（壳的 `STShopPickPurpose` 没有这一档）在自己页里开 `PickShopSheet(title:sub:…onPick:onCancel:)`。
//  列表：开着的店按街上的顺序，预选的那家挪到第一行（稿图 33：吃饭在最前）；比 420 高就在框里滚（设计层 `STShopPicker` 默认可滚，D2 收编）。
//  ⛔ 这一层不写库：选完交回去，写入由打开它的那一页在它自己的确认之后做。
//

import SwiftUI
import SwiftData

struct PickShopSheet: View {

    private enum Mode {
        case routed(STShopPickPurpose)
        case local(title: String, sub: String?, exclude: Set<UUID>, selected: UUID?,
                   onPick: (UUID) -> Void, onCancel: () -> Void)
    }

    private let mode: Mode

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @State private var items: [STShopPickItem] = []
    @State private var selected: String?
    @State private var title = ""
    @State private var sub: String?
    @State private var prepared = false

    /// 33：路由来的（合并的「换一家」/ 进店页的 SHOP / 账单的换店）。
    init(purpose: STShopPickPurpose) { self.mode = .routed(purpose) }

    /// 在自己页里开（24 PLACE）。
    init(title: String, sub: String?, exclude: Set<UUID> = [], selected: UUID?,
         onPick: @escaping (UUID) -> Void, onCancel: @escaping () -> Void) {
        self.mode = .local(title: title, sub: sub, exclude: exclude, selected: selected, onPick: onPick, onCancel: onCancel)
    }

    var body: some View {
        STBottomSheet(title: title, sub: sub) {
            if items.isEmpty && prepared {
                STNote(L("没有别的店可以选。", "No other shop to pick."))
            } else {
                STShopPicker(items: items, selected: selected) { selected = $0.id }
            }
        } buttons: {
            STButton(L("取消", "Cancel"), style: .paper, small: true, expand: true) { cancel() }
            STButton(L("就这家", "This one"), icon: "check", style: selected == nil ? .dim : .lime, small: true, expand: true) { pick() }
        }
        .task { prepare() }
    }

    private func pick() {
        guard let s = selected, let id = UUID(uuidString: s) else { return }
        switch mode {
        case .routed(let purpose): router.deliverShopPick(id, for: purpose)
        case .local(_, _, _, _, let onPick, _): onPick(id)
        }
    }

    private func cancel() {
        switch mode {
        case .routed: router.dismissSheet()
        case .local(_, _, _, _, _, let onCancel): onCancel()
        }
    }

    // MARK: - 打开时取数

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        var exclude: Set<UUID> = []
        var preselect: UUID?
        switch mode {
        case .routed(let purpose):
            preselect = ShopPickContext.current(for: purpose)
            switch purpose {
            case .mergeInto(let sourceID):
                exclude = [sourceID]
                let source = ShopsEngine.shop(id: sourceID, context: context)
                if preselect == nil {
                    preselect = ShopMockupState.mergeTarget
                        ?? source.flatMap { ShopsEngine.suggestedTarget(for: $0, context: context)?.id }
                }
                title = L("并进哪家？", "Merge into which shop?")
                if let source {
                    let n = ShopsEngine.closePreview(source, context: context).receiptCount
                    let name = ShopCopy.name(source)
                    sub = L("\(ShopCopy.pu(name))的 \(n) 张小票会搬过去 · 自己开的店也能选",
                            "\(name)'s \(ShopCopy.receipts(n)) move over · your own shops count too")
                } else {
                    sub = L("自己开的店也能选", "your own shops count too")
                }
            case .shopPay:
                title = L("记到哪家店？", "Which shop?")
                sub = L("自己开的店也能选", "your own shops count too")
            case .bill(let billID):
                if preselect == nil, let billID, let bill = BillsEngine.bill(id: billID, context: context),
                   let name = bill.categoryName, let shop = ShopNaming.resolve(name, context: context) {
                    preselect = shop.id
                }
                title = L("这条账单记到哪家店？", "Which shop gets this bill?")
                sub = L("到日子打的小票记进这家店 · 自己开的店也能选", "its receipts land in this shop · your own shops count too")
            }
        case .local(let t, let s, let ex, let sel, _, _):
            title = t; sub = s; exclude = ex; preselect = sel
        }

        let rows = ShopsPageModel.load(context: context).open.filter { !exclude.contains($0.id) }
        var ordered = rows
        if let p = preselect, let i = ordered.firstIndex(where: { $0.id == p }) {
            ordered.insert(ordered.remove(at: i), at: 0)
        }
        items = ordered.map { STShopPickItem(icon: $0.icon, name: $0.name, sub: $0.small, id: $0.id.uuidString) }
        selected = preselect.flatMap { p in ordered.contains(where: { $0.id == p }) ? p.uuidString : nil }
    }
}
