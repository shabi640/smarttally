//
//  ReorderShopsSheet.swift
//  finance · v7 U5 店 —— `STSheet.reorderShops`（契约「36（也可就地拖）」的弹层版）
//
//  29 页里就地拖是主路（稿图 36）；这一层给不在 29 页上、又想排街的地方用 —— 现在只有掌柜打开它：`show_page` 的 `sheet_reorder_shops`
//  （`AssistantPageTargets` 的 `.sheetReorderShops` → `.sheet(.reorderShops)`），同时在会话流里留一条去处条。
//  界面上没有别的入口：设置里没有，29 页的拖手也不开它（29 页就地拖、松手就存）。（2026-12-05 页面地图核过；旧注释写的「设置也会用」不成立。）
//  同一张 `ShopReorderList`：按住拖手拖、虚线框是落点；和 29 不一样的是**先在弹层里排好、按「排好」才写**
//  （`ShopsEngine.reorder`，可撤销）——弹层里的改动都在确认之后落库（UI-SPEC §3.12 弹层的统一样子）。
//

import SwiftUI
import SwiftData

struct ReorderShopsSheet: View {

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @State private var rows: [ShopsPageModel.Row] = []
    @State private var original: [UUID] = []
    @State private var dragging: UUID?
    @State private var contentHeight: CGFloat = 0
    @State private var error: String?

    var body: some View {
        STBottomSheet(title: L("拖着排", "Reorder"),
                      sub: L("按住右边的拖手拖 · 松手就放在这儿，街上的顺序跟着变 · 钱庄永远在街尾",
                             "Hold the handle and drag · drop it and the street follows · the Bank stays at the end")) {
            ScrollView(.vertical) {
                ShopReorderList(rows: rows, dragging: $dragging, onDrop: { order in
                    rows = order.compactMap { id in rows.first { $0.id == id } }
                }) { r, lifted, _ in
                    STListRow(label: r.name, small: r.small, lift: lifted, grip: true)
                } footer: {
                    EmptyView()
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(dragging != nil)
            .frame(height: min(max(contentHeight, 1), 420))
            .stDefaultMargin(top: 12)
            if let error {
                STNote(error, color: ST.Color.orange)
            }
        } buttons: {
            STButton(L("取消", "Cancel"), style: .paper, small: true, expand: true) { router.dismissSheet() }
            STButton(L("排好", "Done"), icon: "check", style: .lime, small: true, expand: true) { save() }
        }
        .task {
            guard rows.isEmpty else { return }
            rows = ShopsPageModel.load(context: context).open
            original = rows.map(\.id)
        }
    }

    private func save() {
        let order = rows.map(\.id)
        guard order != original else { router.dismissSheet(); return }
        do {
            try ShopsEngine.reorder(order, context: context)
            router.dismissSheet()
        } catch ShopsEngine.ShopError.unchanged {
            router.dismissSheet()
        } catch {
            self.error = LedgerWriteGate.failureLine(otherwise: L("出票口卡纸了，再来一次", "The printer jammed, try again"))
        }
    }
}
