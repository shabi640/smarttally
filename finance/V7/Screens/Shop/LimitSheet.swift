//
//  LimitSheet.swift
//  finance · v7 U5 店 —— 41 定额度（底部弹层）
//
//  screens.html 41-limit：sheet({ title: 咖啡铺 · 每月额度, sub: 现在 £120 · 剩 £46.20 · 不定也一样记，只是招牌上少一行 })
//   → amt2（£ GBP / 月 · 150）→ filters（£100 / £120 · 现在 / £150 / £200 / 橙字「不要额度」）→ pad → 「取消」「✓ 就 £150 / 月」。
//  一层三用（UI-SPEC §3.12「店页的额度行、开新店的 LIMIT、账单的金额都是它」），见 `LimitSheetPurpose`：
//   · 路由来的 `STSheet.limit(shopID:)` = `LimitSheet(shopID:)`：确认才写（`ShopsEngine.setLimit`，可撤销）；
//   · 24 / 28 在自己页里用 `STSheetHost` 开 `LimitSheet(purpose:onCommit:onCancel:)`：⛔ 不写库，只把数交回去。
//  「不要额度」是一个状态，不是马上执行：点了金额框变灰、确认钮变橙「不要额度」，按确认才撤（写入只在确认之后，U-COMMON 4）。
//

import SwiftUI
import SwiftData

struct LimitSheet: View {
    private let purpose: LimitSheetPurpose
    private let onCommit: ((Double?) -> Void)?
    private let onCancel: (() -> Void)?

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @State private var draft = ""
    @State private var none = false
    @State private var info: Info?
    @State private var error: String?

    /// 打开时从库里取的（标题、副标题、芯片都看它）。
    private struct Info {
        var title: String
        var sub: String
        var current: Double?
        var chips: [Double]
        var allowsNone: Bool
    }

    /// 41：店页的额度行（路由 `STSheet.limit(shopID:)`）。
    init(shopID: UUID) {
        self.purpose = .shopLimit(shopID: shopID); self.onCommit = nil; self.onCancel = nil
    }

    /// 24 开新店的 LIMIT / 28 账单的 AMOUNT：在自己页里开，确认 = `onCommit(数)`（nil = 不要额度），取消 = `onCancel()`。
    init(purpose: LimitSheetPurpose, onCommit: @escaping (Double?) -> Void, onCancel: @escaping () -> Void) {
        self.purpose = purpose; self.onCommit = onCommit; self.onCancel = onCancel
    }

    private var currency: String { ShopMoney.home }
    private var minor: Int { MoneyRounding.minorUnits(currency) }
    private var value: Double? { LimitDraft.value(draft) }

    var body: some View {
        STBottomSheet(title: info?.title ?? "", sub: info?.sub) {
            STAmountBox(currency: L("\(ShopMoney.symbol(currency).trimmingCharacters(in: .whitespaces)) \(currency) / 月",
                                    "\(ShopMoney.symbol(currency).trimmingCharacters(in: .whitespaces)) \(currency) / month"),
                        amount: none ? nil : LimitDraft.display(draft))
            STFilters(items: chipItems, selected: selectedSet) { tap($0) }
            if let error {
                STNote(error, color: ST.Color.orange)
            }
            STNumPad { key in
                none = false
                error = nil
                draft = LimitDraft.apply(key, to: draft, minorUnits: minor)
            }
        } buttons: {
            STButton(L("取消", "Cancel"), style: .paper, small: true, expand: true) { cancel() }
            confirmButton
        }
        .task { prepare() }
        .onDisappear { ShopMockupState.limitDraft = nil }
    }

    // MARK: - 芯片

    private var chipItems: [STFilterItem] {
        guard let info else { return [] }
        var items = info.chips.map {
            STFilterItem.chip(LimitChips.label($0, current: info.current, currency: currency), id: chipID($0))
        }
        if info.allowsNone { items.append(.danger(L("不要额度", "No limit"), id: "none")) }
        return items
    }

    private func chipID(_ amount: Double) -> String { "a:\(Int((amount * 100).rounded()))" }

    private var selectedSet: Set<String> {
        guard let id = selectedChip else { return [] }
        return [id]
    }

    private var selectedChip: String? {
        guard !none, let v = value, let info else { return nil }
        return info.chips.first { abs($0 - v) < 0.005 }.map(chipID)
    }

    private func tap(_ item: STFilterItem) {
        error = nil
        if item.id == "none" {
            none = true
            draft = ""
            return
        }
        guard let amount = info?.chips.first(where: { chipID($0) == item.id }) else { return }
        none = false
        draft = LimitDraft.text(for: amount, minorUnits: minor)
    }

    // MARK: - 确认 / 取消

    @ViewBuilder private var confirmButton: some View {
        if none {
            STButton(L("不要额度", "No limit"), icon: "x", style: .orange, small: true, expand: true) { commit(nil) }
        } else if let v = value {
            let t = ShopMoney.trimmed(v, currency)
            STButton(L("就 \(t) / 月", "Set \(t) / month"), icon: "check", style: .lime, small: true, expand: true) { commit(v) }
        } else {
            STButton(L("输个数", "Enter an amount"), icon: "check", style: .dim, small: true, expand: true) {}
        }
    }

    private func commit(_ amount: Double?) {
        switch purpose {
        case .shopLimit(let id):
            guard let shop = ShopsEngine.shop(id: id, context: context) else { router.dismissSheet(); return }
            do {
                try ShopsEngine.setLimit(shop, amount: amount, context: context)
            } catch ShopsEngine.ShopError.unchanged {
                // 和现在一样：什么都不写，关掉就行
            } catch ShopsEngine.ShopError.invalidLimit {
                error = L("这个数不行，换一个", "That amount won't work, try another")
                return
            } catch {
                self.error = LedgerWriteGate.failureLine(otherwise: L("出票口卡纸了，再来一次", "The printer jammed, try again"))
                return
            }
            router.dismissSheet()
        case .newShopLimit, .billAmount:
            onCommit?(amount)
        }
    }

    private func cancel() {
        switch purpose {
        case .shopLimit: router.dismissSheet()
        case .newShopLimit, .billAmount: onCancel?()
        }
    }

    // MARK: - 打开时取数

    private func prepare() {
        guard info == nil else { return }
        let cur = currency
        switch purpose {
        case .shopLimit(let id):
            guard let shop = ShopsEngine.shop(id: id, context: context) else { return }
            let current = shop.monthlyLimit.flatMap { $0 > 0 ? $0 : nil }
            let page = ShopPageModel.load(shopID: id, context: context)
            let tail = L("不定也一样记，只是招牌上少一行", "no limit works the same, the sign just loses a line")
            if let current {
                let left = PowerEngine.shopStatus(shop, context: context)?.left ?? current
                let leftText = left > 0 ? L("剩 \(ShopMoney.exact(left, cur))", "\(ShopMoney.exact(left, cur)) left")
                                        : L("见底了", "ran out")
                info = Info(title: L("\(ShopCopy.pu(shop)) · 每月额度", "\(ShopCopy.name(shop)) shop · monthly limit"),
                            sub: L("现在 \(ShopMoney.trimmed(current, cur)) · \(leftText) · \(tail)",
                                   "Now \(ShopMoney.trimmed(current, cur)) · \(leftText) · \(tail)"),
                            current: current,
                            chips: LimitChips.amounts(current: current),
                            allowsNone: purpose.allowsNone(hasCurrent: true))
            } else {
                let spent = page?.total ?? 0, visits = page?.visits ?? 0
                info = Info(title: L("给\(ShopCopy.pu(shop))定个额度", "Set a limit for \(ShopCopy.name(shop))"),
                            sub: L("本月已花 \(ShopMoney.trimmed(spent, cur)) · \(visits) 次 · \(tail)",
                                   "\(ShopMoney.trimmed(spent, cur)) spent this month · \(ShopCopy.visits(visits)) · \(tail)"),
                            current: nil,
                            chips: LimitChips.amounts(current: nil, hint: spent > 0 ? spent : nil),
                            allowsNone: false)
            }
        case .newShopLimit(let name, let current):
            let shown = name.trimmingCharacters(in: .whitespacesAndNewlines)
            info = Info(title: shown.isEmpty ? L("新店 · 每月额度", "New shop · monthly limit")
                                             : L("\(ShopCopy.pu(shown)) · 每月额度", "\(shown) shop · monthly limit"),
                        sub: L("可选 · 定了招牌上多一行「剩多少」，不定也一样记",
                               "Optional · adds a \"left\" line to the sign; logging is the same either way"),
                        current: current,
                        chips: LimitChips.amounts(current: current, fallback: 60),
                        allowsNone: purpose.allowsNone(hasCurrent: current != nil))
        case .billAmount(let name, let current, let title, let sub):
            let defaultSub = current.map {
                L("现在 \(ShopMoney.trimmed($0, cur)) · 改了从下一张起按新的打", "Now \(ShopMoney.trimmed($0, cur)) · applies from the next receipt")
            } ?? L("每月按这个数打一张小票", "One receipt a month for this amount")
            info = Info(title: title ?? L("\(name) · 每月金额", "\(name) · monthly amount"),
                        sub: sub ?? defaultSub,
                        current: current,
                        chips: LimitChips.amounts(current: current),
                        allowsNone: false)
        }
        if let preset = ShopMockupState.limitDraft {
            draft = preset
        } else if let current = info?.current {
            draft = LimitDraft.text(for: current, minorUnits: minor)
        }
    }
}
