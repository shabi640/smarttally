//
//  DeleteBillSheet.swift
//  finance · v7 屏幕组 U9（固定账单）—— 38 删一条固定账单（弹层 `.deleteBill(id)`）
//
//  screens.html 38-del-bill：28 变暗 →「删除「房租」这条？」· 删的是日程，不是小票 → 一张单子：
//  已打的小票 4 张留着，房子铺里照样有 / 以后 6 号不再自动打，也不问 / 电力 不变（本来就不算）/ 后悔了 20 条回执里能撤销
//  →「取消」+ 橙色「删除」（UI-SPEC §3.12「危险的确认用橙色」）。
//  删除 → `BillsEngine.delete`（删日程、小票一张不动、回执能撤销）→ 关弹层、退回 27（底下那页就是这条的 28）。
//  单子在弹层第一次出现时拼好留着：删掉之后弹层还要滑下去那 220ms，别让它在滑的时候变成「已经不在了」。
//

import SwiftUI
import SwiftData

struct DeleteBillSheet: View {
    let billID: UUID

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @State private var cached: DeleteBillModel?
    @State private var failed: String?

    init(_ billID: UUID) { self.billID = billID }

    var body: some View {
        let model = (cached?.id == billID ? cached : nil)
            ?? BillsEngine.bill(id: billID, context: context).map { DeleteBillModel.load($0, context: context) }
        if let model {
            STBottomSheet(title: model.title, sub: model.sub) {
                if let failed { STNote(failed, color: ST.Color.orange) }
                STReceipt(lines: model.lines.map(\.pair))
            } buttons: {
                STButton(BillCopy.cancel(), style: .paper, small: true, expand: true) { router.dismissSheet() }
                STButton(BillCopy.deleteButton(), icon: "x", style: .orange, small: true, expand: true, action: delete)
            }
            .onAppear { if cached?.id != billID { cached = model } }
        } else {
            BillGoneSheet()
        }
    }

    private func delete() {
        do {
            try BillActions.delete(billID, context: context)
            router.dismissSheet()
            if case .bill(let id)? = router.path.last, id == billID { router.pop() }
        } catch {
            failed = BillCopy.paperJam()
        }
    }
}

/// 那一条已经不在了（别处删了 / 撤销了）：一句话 + 「好」关掉。
struct BillGoneSheet: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        STBottomSheet(title: L("这条账单已经不在了", "This bill is gone"),
                      sub: L("删了或撤销了，回执里能找回来", "Deleted or undone; History can bring it back")) {
            EmptyView()
        } buttons: {
            STButton(L("好", "OK"), style: .lime, small: true, expand: true) { router.dismissSheet() }
        }
    }
}
