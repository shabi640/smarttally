//
//  DueBillSheet.swift
//  finance · v7 屏幕组 U9（固定账单）—— 50 打这张（弹层 `.dueBill(id)`；49 的纸条「打这张」、招牌「到日子了」开它）
//
//  screens.html 50-due-sheet：49 变暗 →「Octopus Energy · 电费」· 每月 24 号 · 先问我 · 房子铺 · 上回 £62.00
//  → 金额框「£ GBP · 这回」（预填上回的数，改一下就打）→ 快捷数「£62 · 上回 / £58 · 10 月 / £71 · 9 月 / 平均 £64」
//  （`DueNote.lastAmount / previousAmounts / average`；平均只在有往前几回时给）→ 单子：小票 记在今天 · 房子铺 · 标「固定」· +1 章 /
//  电力 不算（固定账单）/ 下一张 12.24 再问 · 想改成自动去固定账单 → 数字键盘 →「这月没有 · 跳过」+「就 £68.40 · 打小票」。
//  打小票 → `BillsEngine.post`（记今天、前进一期、回执可撤销）→ `router.show(.printed(receiptID:))`（U2 的打印覆盖层，会收掉弹层）；
//  跳过 → `BillsEngine.skipThisPeriod`。去路（UI-SPEC §3.13）：「打小票」「跳过」→ 02（弹层收起就是街区）；点暗幕 → 49。
//  两颗钮永远并排、打数字时键盘不跳（题 619 A 第 20 处，`holdsRow`）：放不下时钮里的字在「 · 」后折两行。
//  放大显示的 320 上（题 619 A · T2）数字键盘钉在两颗钮上面（`STBottomSheet(pad:, padSlot: .tightOnly)`），被截的是上面的小票说明；别的屏照旧在中段里。
//  几条同一天到（UI-SPEC §3.14「弹层一张接一张」）：跳过 → 直接开下一张；打了 → 等打出来的小票收起再开下一张（`BillDueChain`）。
//

import SwiftUI
import SwiftData
import Observation

struct DueBillSheet: View {
    let billID: UUID

    @Environment(\.modelContext) private var context

    /// 第一次出现时拼好留着：打完 / 跳过之后这条的下一张变了，弹层滑下去那 220ms 别跟着变。
    @State private var cached: DueBillModel?

    init(_ billID: UUID) { self.billID = billID }

    var body: some View {
        let model = (cached?.id == billID ? cached : nil)
            ?? BillsEngine.bill(id: billID, context: context).map { DueBillModel.load($0, context: context) }
        if let model {
            DueBillSheetBody(model: model)
                .id(model.id)
                .onAppear { if cached?.id != billID { cached = model } }
        } else {
            BillGoneSheet()
        }
    }
}

private struct DueBillSheetBody: View {
    let model: DueBillModel

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.stPane) private var pane
    @Environment(\.stTight) private var tight

    @State private var input: AmountInput
    @State private var failed: String?

    init(model: DueBillModel) {
        self.model = model
        _input = State(initialValue: AmountInput(currency: model.currency, prefill: model.prefill))
    }

    var body: some View {
        let value = input.value ?? 0
        let selected = model.chips.selected(for: input.value, currency: model.currency)
        let slot = STNumPadFit.slotsPadInSheet(hasPad: true, pane: pane, only: .tightOnly, tight: tight)
        STBottomSheet(title: model.title, sub: model.sub, padSlot: .tightOnly, holdsRow: true) {
            if let failed { STNote(failed, color: ST.Color.orange) }
            STAmountBox(currency: model.box, amount: input.display)
            STFilters(items: model.chips.map { STFilterItem.chip($0.label, id: $0.id) },
                      selected: selected.map { [$0.id] } ?? []) { item in
                if let chip = model.chips.first(where: { $0.id == item.id }) { input.set(chip.value, currency: model.currency) }
            }
            STReceipt(lines: model.lines.map(\.pair))
            if !slot { STNumPad { input.press($0) } }
        } pad: {
            if slot { STNumPad { input.press($0) } }
        } buttons: {
            STButton(BillCopy.skipButton(), style: .paper, small: true, expand: true, wrap: .side, action: skip)
            STButton(BillCopy.printButton(BillFormat.exact(value, model.currency)), icon: input.isPositive ? "check" : nil,
                     style: input.isPositive ? .lime : .dim, small: true, expand: true, wrap: .main, action: post)
        }
    }

    private func post() {
        guard let value = input.value, value > 0 else { return }
        do {
            let receiptID = try BillActions.post(model.id, amount: value, context: context)
            let next = BillActions.nextDue(after: model.id, context: context)
            if let receiptID {
                router.show(.printed(receiptID: receiptID))      // 会收掉这张弹层
                if let next { BillDueChain.presentWhenOverlayHides(next, router: router) }
            } else if let next {
                router.present(.dueBill(next))
            } else {
                router.dismissSheet()
            }
        } catch {
            failed = BillCopy.paperJam()
        }
    }

    private func skip() {
        do {
            try BillActions.skip(model.id, context: context)
            if let next = BillActions.nextDue(after: model.id, context: context) {
                router.present(.dueBill(next))                   // 先关再开（壳的 220ms）
            } else {
                router.dismissSheet()
            }
        } catch {
            failed = BillCopy.paperJam()
        }
    }
}

/// 「打完一张自动开下一张」：打出来的小票（覆盖层）收起之后再开下一张 50 —— 覆盖层与弹层互斥（`show` 收弹层、`present` 收覆盖层），
/// 不能同时开。盯 `router.overlay`（AppRouter 是 @Observable）：变成 nil 就开；换成了别的覆盖层就接着等。
@MainActor
enum BillDueChain {
    static func presentWhenOverlayHides(_ next: UUID, router: AppRouter) {
        withObservationTracking {
            _ = router.overlay
        } onChange: {
            Task { @MainActor in
                if router.overlay == nil {
                    router.present(.dueBill(next))
                } else {
                    presentWhenOverlayHides(next, router: router)
                }
            }
        }
    }
}
