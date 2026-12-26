//
//  PowerSheet.swift
//  finance · v7 屏幕组 U7（61 设本月电力，`STSheet.power`）
//
//  screens.html 61-power：sheet({ title: 本月电力 · 总额度, sub: 现在 £1,200 · 不含房租订阅 · …,
//    body: amt2(£ GBP / 月 · 1,200) + filters(£1,000 / £1,200 · 现在 / £1,500 / £1,622 · 掌柜算的 / 不要电力) + rc(lines 三行) + pad(),
//    btns: 取消 · 就 £1,200 · 通电 })
//  写入只在「就 £X · 通电」/「撤掉电力」之后（U-COMMON 做一屏的标准 4）：`PowerEngine.set(by: "me")` / `PowerEngine.remove`，
//  回执与 `powerChanged` 由引擎记 / 发。数和上次一样就只关弹层（不记一条「£1,200 → £1,200」）。
//  两颗钮永远并排、打数字时键盘不跳（题 619 A 第 20 处，`holdsRow`）：放不下时钮里的字在「 · 」后折两行。
//  放大显示的 320 上（题 619 A · T2）数字键盘钉在两颗钮上面（`STBottomSheet(pad:, padSlot: .tightOnly)`），「没存进去」那句挪到金额框上面（和打这张一样，
//  不然落在钉住的键盘后面看不见）；别的屏照旧。
//  「不要电力」芯片先选中（橙字芯片变荧光黄、确认钮换成黑底橙字「撤掉电力」），再按一次才撤 —— 撤是危险操作，稿里没画第二步，U7 补的。
//

import SwiftUI
import SwiftData

struct PowerSheet: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.stEnglish) private var en
    @Environment(\.stPane) private var pane
    @Environment(\.stTight) private var tight

    @State private var loaded = false
    @State private var current: Double?
    @State private var currency = StreetSettings.homeCurrency
    @State private var suggestion: PowerEngine.Suggestion?
    @State private var input = PowerAmountInput(fractionDigits: 2)
    @State private var off = false
    @State private var failed = false

    private var lang: String { en ? "en" : "zh-Hans" }

    var body: some View {
        let chips = PowerChips.make(current: current, suggestion: suggestion?.plainAmount, currency: currency, lang: lang)
        let slot = STNumPadFit.slotsPadInSheet(hasPad: true, pane: pane, only: .tightOnly, tight: tight)
        STBottomSheet(title: PowerCopy.title(lang: lang),
                      sub: PowerCopy.sub(current: current, example: suggestion?.plainAmount, currency: currency, lang: lang),
                      padSlot: .tightOnly, holdsRow: true) {
            if failed && slot { failureNote }
            STAmountBox(currency: PowerCopy.boxCurrency(currency, lang: lang), amount: off ? nil : input.display)
            if !chips.isEmpty {
                STFilters(items: chips.map { $0.kind == .off ? .danger($0.title, id: $0.id) : .chip($0.title, id: $0.id) },
                          selected: Set([selectedChipID(chips)].compactMap { $0 })) { item in
                    tapChip(item.id, chips: chips)
                }
            }
            STReceipt(lines: PowerCopy.lines(suggestion, lang: lang))
            if !slot { STNumPad { press($0) } }
            if failed && !slot { failureNote }
        } pad: {
            if slot { STNumPad { press($0) } }
        } buttons: {
            STButton(L("取消", "Cancel", lang), style: .paper, small: true, expand: true, wrap: .side) { router.dismissSheet() }
            confirmButton
        }
        .task {
            guard !loaded else { return }
            load()
        }
    }

    private func press(_ key: STNumPad.Key) {
        off = false
        failed = false
        input.apply(key)
    }

    private var failureNote: some View {
        STNote(LedgerWriteGate.failureLine(otherwise: L("没存进去，再按一次试试", "Couldn't save, try again", lang), lang: lang), color: ST.Color.orange)
    }

    @ViewBuilder private var confirmButton: some View {
        let title = PowerCopy.confirm(amount: input.value, off: off, currency: currency, lang: lang)
        if off {
            STButton(title, icon: "check", style: .danger, small: true, expand: true, wrap: .main) { commit() }
        } else if input.value == nil {
            STButton(title, icon: "check", style: .dim, small: true, expand: true, wrap: .main)
        } else {
            STButton(title, icon: "check", style: .lime, small: true, expand: true, wrap: .main) { commit() }
        }
    }

    // MARK: - 读

    private func load() {
        loaded = true
        let plan = PowerEngine.currentPlan(context: context)
        current = plan?.amount
        currency = plan?.currencyCode ?? StreetSettings.homeCurrency
        suggestion = PowerEngine.suggestionBreakdown(context: context)
        let digits = MoneyRounding.minorUnits(currency)
        if let amount = plan?.amount {
            input = PowerAmountInput(amount: amount, fractionDigits: digits)
        } else {
            input = PowerAmountInput(fractionDigits: digits)
        }
    }

    // MARK: - 芯片

    private func selectedChipID(_ chips: [PowerChip]) -> String? {
        if off { return chips.first { $0.kind == .off }?.id }
        guard let v = input.value else { return nil }
        return chips.first { chip in chip.amount.map { abs($0 - v) < 0.005 } ?? false }?.id
    }

    private func tapChip(_ id: String, chips: [PowerChip]) {
        guard let chip = chips.first(where: { $0.id == id }) else { return }
        failed = false
        if chip.kind == .off {
            off.toggle()
            return
        }
        off = false
        if let amount = chip.amount { input.set(amount: amount) }
    }

    // MARK: - 写

    private func commit() {
        do {
            if off {
                if PowerEngine.currentPlan(context: context) != nil {
                    try PowerEngine.remove(by: PowerPlan.setByMe, context: context)
                }
            } else if let v = input.value {
                let same = current.map { abs($0 - v) < 0.005 } ?? false
                if !same { try PowerEngine.set(amount: v, by: PowerPlan.setByMe, context: context) }
            } else {
                return
            }
            router.dismissSheet()
        } catch {
            failed = true
        }
    }
}
