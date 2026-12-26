//
//  PeriodSheet.swift
//  finance · v7 屏幕组 U7（62 结账日，`STSheet.period`）
//
//  screens.html 62-period：sheet({ title: 结账日 · 一个月从几号开始, sub: 现在 1 号 · 自然月 · 发薪日 20 号的人常改成 20 号,
//    body: filters(1 号 · 自然月 / 20 号 · 发薪日(on) / 月底 / 自己选 ↓) + daygrid(20) + rc(lines 六行),
//    btns: 取消 · 就 20 号 · 发薪日 })
//  ⚠️ 简报写「四张 STChoiceCard」，稿图是一排 `.filters` 芯片 —— 照稿图（总纲 §0：稿图是唯一设计依据）。
//  单子 = `PeriodEngine.affectedRows(byChangingBillingDayTo:context:)`（E1，六行照稿，「本期剩」按电力口径现算）。
//  确认 → `PeriodEngine.setBillingDay`（写设置 + 可撤销回执 + `settingsChanged(key: "billingDay")`），
//  再 `PowerEngine.carryOverAfterBillingDayChange`（E1-NOTES ⑤-10：换了期键，现在的电力带到新的一期，街上不掉回看看派）。
//  打开时选中哪一天：现在是自然月、又有发薪日 → 先选好发薪日（稿图 62 就是这个样子，副标题也在劝「常改成 20 号」）；否则选现在的日子。
//

import SwiftUI
import SwiftData

struct PeriodSheet: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.stEnglish) private var en

    @State private var loaded = false
    @State private var current = 1
    @State private var payday: Int?
    @State private var selection = 1
    @State private var customMode = false
    @State private var failed = false

    private var lang: String { en ? "en" : "zh-Hans" }

    var body: some View {
        let chips = PeriodCopy.chips(payday: payday, lang: lang)
        let rows = loaded ? PeriodEngine.affectedRows(byChangingBillingDayTo: selection, lang: lang, context: context) : []
        STBottomSheet(title: L("结账日 · 一个月从几号开始", "Month starts on", lang),
                      sub: PeriodCopy.sub(current: current, payday: payday, lang: lang)) {
            STFilters(items: chips, selected: [PeriodCopy.selectedChip(selection: selection, payday: payday, custom: customMode)]) { item in
                tapChip(item.id)
            }
            STDayGrid(selected: selection, endOfMonth: selection == StreetSettings.monthEndBillingDay) { choice in
                failed = false
                customMode = false
                switch choice {
                case .day(let d): selection = d
                case .endOfMonth: selection = StreetSettings.monthEndBillingDay
                }
            }
            STReceipt(lines: rows.map { ($0.key, $0.value) })
            if failed {
                STNote(LedgerWriteGate.failureLine(otherwise: L("没改成，再按一次试试", "Couldn't change it, try again", lang), lang: lang), color: ST.Color.orange)
            }
        } buttons: {
            STButton(L("取消", "Cancel", lang), style: .paper, small: true, expand: true) { router.dismissSheet() }
            STButton(PeriodCopy.confirm(selection: selection, payday: payday, lang: lang), icon: "check",
                     style: .lime, small: true, expand: true) { commit() }
        }
        .task {
            guard !loaded else { return }
            current = StreetSettings.billingDay
            payday = PeriodEngine.paydayAnchorDay(context: context)
            selection = PeriodCopy.initialSelection(current: current, payday: payday)
            // 掌柜预选的日子（`propose_setting(billing_day)`，C2）：取走即清；只是先选好，按「就 N 号」才写。
            if let day = AssistantPrefill.billingDay {
                AssistantPrefill.billingDay = nil
                if StreetSettings.validBillingDays.contains(day) { selection = day }
            }
            loaded = true
        }
    }

    private func tapChip(_ id: String) {
        failed = false
        switch id {
        case PeriodCopy.naturalID: customMode = false; selection = MonthPeriod.natural
        case PeriodCopy.paydayID: customMode = false; if let p = payday { selection = p }
        case PeriodCopy.monthEndID: customMode = false; selection = StreetSettings.monthEndBillingDay
        default: customMode = true                       // 「自己选 ↓」：芯片亮，日子在下面的格子里点
        }
    }

    private func commit() {
        guard selection != current else { router.dismissSheet(); return }
        let before = PowerEngine.currentPlan(context: context).map(PowerEngine.CarriedPlan.init)
        do {
            let record = try PeriodEngine.setBillingDay(selection, context: context)
            PowerEngine.carryOverAfterBillingDayChange(from: before, context: context)
            AssistantSettingSheets.billingDaySaved(selection, record: record)   // 掌柜摆着的那个预览了结（C2；没有就什么都不做）
            router.dismissSheet()
        } catch {
            failed = true
        }
    }
}

// MARK: - 文案（纯函数）

enum PeriodCopy {
    static let naturalID = "natural", paydayID = "payday", monthEndID = "eom", customID = "custom"

    /// 打开时先选哪一天（见文件头）。
    static func initialSelection(current: Int, payday: Int?) -> Int {
        if current == MonthPeriod.natural, let p = payday, p != MonthPeriod.natural { return p }
        return current
    }

    /// 「1 号 · 自然月 / 20 号 · 发薪日 / 月底 / 自己选 ↓」；没有发薪日（没有固定进账）就没有第二枚。
    static func chips(payday: Int?, lang: String) -> [STFilterItem] {
        var items: [STFilterItem] = [.chip(L("1 号 · 自然月", "1st · calendar", lang), id: naturalID)]
        if let p = payday, p != MonthPeriod.natural, p < StreetSettings.monthEndBillingDay {
            items.append(.chip(L("\(p) 号 · 发薪日", "\(SettingsCopy.ordinal(p)) · payday", lang), id: paydayID))
        }
        items.append(.chip(L("月底", "Month end", lang), id: monthEndID))
        items.append(.chip(L("自己选 ↓", "pick ↓", lang), id: customID))
        return items
    }

    static func selectedChip(selection: Int, payday: Int?, custom: Bool) -> String {
        if custom { return customID }
        if selection == MonthPeriod.natural { return naturalID }
        if selection >= StreetSettings.monthEndBillingDay { return monthEndID }
        if let p = payday, selection == p { return paydayID }
        return customID
    }

    /// 「现在 1 号 · 自然月 · 发薪日 20 号的人常改成 20 号」
    static func sub(current: Int, payday: Int?, lang: String) -> String {
        if current == MonthPeriod.natural {
            if let p = payday, p != MonthPeriod.natural, p < StreetSettings.monthEndBillingDay {
                let o = SettingsCopy.ordinal(p)
                return L("现在 1 号 · 自然月 · 发薪日 \(p) 号的人常改成 \(p) 号",
                         "Now the 1st · calendar month · people paid on the \(o) often pick the \(o)", lang)
            }
            return L("现在 1 号 · 自然月", "Now the 1st · calendar month", lang)
        }
        if current >= StreetSettings.monthEndBillingDay {
            return L("现在月底 · 每月最后一天", "Now month end · the last day of each month", lang)
        }
        if current == payday {
            return L("现在 \(current) 号 · 发薪日", "Now the \(SettingsCopy.ordinal(current)) · payday", lang)
        }
        return L("现在 \(current) 号", "Now the \(SettingsCopy.ordinal(current))", lang)
    }

    /// 「就 20 号 · 发薪日」/「就 1 号 · 自然月」/「就月底」/「就 15 号」
    static func confirm(selection: Int, payday: Int?, lang: String) -> String {
        if selection == MonthPeriod.natural { return L("就 1 号 · 自然月", "The 1st · calendar", lang) }
        if selection >= StreetSettings.monthEndBillingDay { return L("就月底", "Month end", lang) }
        let o = SettingsCopy.ordinal(selection)
        if selection == payday { return L("就 \(selection) 号 · 发薪日", "The \(o) · payday", lang) }
        return L("就 \(selection) 号", "The \(o)", lang)
    }
}
