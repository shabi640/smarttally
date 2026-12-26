//
//  VaultSaveSheet.swift
//  finance · v7 屏幕组 U8 钱庄 —— 44 往金库存 / 取出来（壳托管的弹层 `.vaultSave(goalID:, withdraw:)`）
//
//  稿图 44：sheet({ title: '往金库存 · 日本机票', sub: '现在 £800 / £1,200 · 还差 £400 · 存了打一张小票，+1 章',
//    body: amt2('£ GBP · 从活期', 200) + filters([£100, £200(on), £400 · 一次存够, k:存到, 日本机票(on), 应急]) + pad(),
//    btns: 取消 / 就存 £200 })
//  「取出来是同一层反过来」（UI-SPEC §7 44）：标题「取出来 · 应急」、快捷项 £100 / £200 / 全部 £X、前缀「从」、钮「就取 £X」。
//  · 简报写「存到哪个目标 STShopPicker 式列表」，稿图是同一排 `.filters` 里的芯片 —— 照稿图。
//  · goalID 为 nil（43 底部两颗钮）：存 = 第一个还没存满的目标；取 = 第一个存着钱的目标。
//  · 确认 → `VaultEngine.save / withdraw`（存取各打一张小票，+1 章，由 E1 监听发）→ `router.show(.printed(那张))`。
//

import SwiftUI
import SwiftData

struct VaultSaveSheet: View {
    let goalID: UUID?
    let withdraw: Bool

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var selected: UUID?
    @State private var amount = BankAmountText(currency: StreetSettings.homeCurrency)
    @State private var error: String?
    @State private var applied = false

    init(goalID: UUID?, withdraw: Bool) {
        self.goalID = goalID
        self.withdraw = withdraw
    }

    var body: some View {
        let goals = VaultEngine.goals(context: context)
        Group {
            if let goal = current(goals) {
                VaultSaveForm(goal: goal, goals: goals, withdraw: withdraw,
                              progress: VaultEngine.progress(goal, context: context),
                              amount: $amount, error: error,
                              onPickGoal: { id in selected = id; error = nil },
                              onCancel: { router.dismissSheet() },
                              onConfirm: { v in confirm(goal, v) })
            } else {
                STBottomSheet(title: withdraw ? L("取出来", "Take out") : L("往金库存", "Save to vault"),
                              sub: L("金库里还没有目标，先开一个", "No goals in the vault yet; add one first")) {
                    EmptyView()
                } buttons: {
                    STButton(L("取消", "Cancel"), style: .paper, small: true, expand: true) { router.dismissSheet() }
                    STButton(L("新目标", "New goal"), icon: "plus", style: .lime, small: true, expand: true) { router.present(.newGoal) }
                }
            }
        }
        .onAppear {
            guard !applied else { return }
            applied = true
            if let p = BankMockupPresets.takeVaultSave() { amount = BankAmountText(p.amount, currency: amount.currency) }
            // AI 接口批 C3：掌柜带来的金额（`propose_vault(save | withdraw)`，取走即清；按「就存 / 就取」才写）。
            if let v = AssistantPagePrefill.takeVault(goalID: goalID, withdraw: withdraw) { amount = BankAmountText(value: v, currency: amount.currency) }
        }
    }

    /// 选中的目标：点过的 → 进来时指定的 → 默认（存：第一个没存满的；取：第一个存着钱的）。
    private func current(_ goals: [VaultGoal]) -> VaultGoal? {
        if let id = selected ?? goalID, let g = goals.first(where: { $0.id == id }) { return g }
        let fallback = withdraw
            ? goals.first { BankKit.minor(VaultEngine.have($0, context: context), $0.currencyCode) > 0 }
            : goals.first { $0.completedAt == nil && BankKit.minor(VaultEngine.progress($0, context: context).left, $0.currencyCode) > 0 }
        return fallback ?? goals.first
    }

    private func confirm(_ goal: VaultGoal, _ value: Double) {
        do {
            let record = withdraw
                ? try VaultEngine.withdraw(goalID: goal.id, amount: value, context: context)
                : try VaultEngine.save(goalID: goal.id, amount: value, context: context)
            if let receipt = record.entityIDs.first { router.show(.printed(receiptID: receipt)) } else { router.dismissSheet() }
        } catch {
            self.error = BankErrors.text(error, currency: goal.currencyCode, limit: VaultEngine.have(goal, context: context))
        }
    }
}

/// 44 的面板本体（选中的目标已经定了）。
private struct VaultSaveForm: View {
    let goal: VaultGoal
    let goals: [VaultGoal]
    let withdraw: Bool
    let progress: (have: Double, left: Double, monthsToGo: Int?, segmentsOn: Int)
    @Binding var amount: BankAmountText
    var error: String?
    var onPickGoal: (UUID) -> Void
    var onCancel: () -> Void
    var onConfirm: (Double) -> Void

    private var c: String { goal.currencyCode }

    var body: some View {
        STBottomSheet(title: title, sub: sub) {
            STAmountBox(currency: BankCopy.currencyLabel(c) + (withdraw ? L(" · 回活期", " · back to current account")
                                                                       : L(" · 从活期", " · from current account")),
                        amount: amount.display)
            STFilters(items: chipItems, selected: selectedIDs, onSelect: tap)
            STNumPad { amount.apply($0) }
            if let error { STNote(error, color: ST.Color.orange) }
        } buttons: {
            STButton(L("取消", "Cancel"), style: .paper, small: true, expand: true, action: onCancel)
            STButton(confirmTitle, icon: "check", style: valid ? .lime : .dim, small: true, expand: true) {
                if valid, let v = amount.value { onConfirm(v) }
            }
        }
    }

    private var title: String {
        withdraw ? L("取出来 · \(goal.name)", "Take out · \(goal.name)") : L("往金库存 · \(goal.name)", "Save to vault · \(goal.name)")
    }

    private var sub: String {
        let have = BankMoney.whole(progress.have, c)
        if withdraw {
            return L("现在 \(have) · 取出来就回到街上花 · 打一张小票，+1 章",
                     "Now \(have) · back on the street to spend · prints a receipt, +1 stamp")
        }
        let target = BankMoney.whole(goal.target, c)
        if BankKit.minor(progress.left, c) == 0 {
            return L("现在 \(have) / \(target) · 存到了 · 再存也行，+1 章", "Now \(have) / \(target) · reached · saving more is fine, +1 stamp")
        }
        let left = BankMoney.whole(progress.left, c)
        return L("现在 \(have) / \(target) · 还差 \(left) · 存了打一张小票，+1 章",
                 "Now \(have) / \(target) · \(left) to go · saving prints a receipt, +1 stamp")
    }

    /// 常用数：£100 / £200 /（存）一次存够 = 还差多少；（取）全部 = 存着多少。和前两项重了就不再列。
    private var quick: [(id: String, title: String, value: Double)] {
        var out: [(id: String, title: String, value: Double)] = [
            ("q100", BankMoney.whole(100, c), 100), ("q200", BankMoney.whole(200, c), 200),
        ]
        let extra = withdraw ? progress.have : progress.left
        if BankKit.minor(extra, c) > 0, !out.contains(where: { BankKit.minor($0.value, c) == BankKit.minor(extra, c) }) {
            let m = BankMoney.compact(extra, c)
            out.append(("qall", withdraw ? L("全部 \(m)", "all \(m)") : L("\(m) · 一次存够", "\(m) · all at once"), extra))
        }
        return out
    }

    private var chipItems: [STFilterItem] {
        quick.map { STFilterItem.chip($0.title, id: $0.id) }
            + [.label(withdraw ? L("从", "From") : L("存到", "Into"))]
            + goals.map { STFilterItem.chip($0.name, id: "g:" + $0.id.uuidString) }
    }

    private var selectedIDs: Set<String> {
        var ids: Set<String> = ["g:" + goal.id.uuidString]
        if let v = amount.value {
            for q in quick where BankKit.minor(q.value, c) == BankKit.minor(v, c) { ids.insert(q.id) }
        }
        return ids
    }

    private func tap(_ item: STFilterItem) {
        if item.id.hasPrefix("g:"), let id = UUID(uuidString: String(item.id.dropFirst(2))) {
            onPickGoal(id)
        } else if let q = quick.first(where: { $0.id == item.id }) {
            amount = BankAmountText(value: q.value, currency: c)
        }
    }

    private var valid: Bool {
        guard let v = amount.value, BankKit.minor(v, c) > 0 else { return false }
        return !withdraw || BankKit.minor(v, c) <= BankKit.minor(progress.have, c)
    }

    private var confirmTitle: String {
        guard let v = amount.value, BankKit.minor(v, c) > 0 else { return withdraw ? L("就取", "Take out") : L("就存", "Save") }
        let m = BankMoney.compact(v, c)
        return withdraw ? L("就取 \(m)", "Take out \(m)") : L("就存 \(m)", "Save \(m)")
    }
}
