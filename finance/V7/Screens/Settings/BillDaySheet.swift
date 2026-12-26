//
//  BillDaySheet.swift
//  finance · v7 屏幕组 U7（35 改日期，`STSheet.billDay(billID:)`）
//
//  screens.html 35-day：sheet({ title: 房租 · 每月几号, sub: 现在 6 号 · 下一张 12.06 · 改了下个月生效,
//    body: daygrid(6) + note(选 29、30、31 的月份不够长时，那个月按月底算。), btns: 取消 · 就 6 号 })
//  确认 → `BillsEngine.update(bill, day:)`（E3：下一张已排在以后的月份就在那个月换成新日子，否则这一张照旧、下一期起按新日子 ——
//  「改了下个月生效」；回执 `editBill` 可撤销、发 `billsChanged`）。选的就是现在的日子 → 只关弹层。
//  在跑的**固定进账**改到「同来源、同一天已经有一条在跑的」那天（`BillsEngine.dayClash`；引擎也守着，会抛 `Refusal.duplicateFixedIncome`）：
//  选中那天时「就 N 号」变灰（`.dim`、不带勾图标，`commit()` 里兜一道、不写库）；「选 29、30、31…」那行下面多一句掌柜的话
//  （进账档撞上时那一句）+ 一行「去改那一条」（关弹层、推 28）；换一个不撞的日子一切照旧。账单（支出）、停着的进账一律不撞。
//

import SwiftUI
import SwiftData

struct BillDaySheet: View {
    let billID: UUID

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.stEnglish) private var en

    @State private var loaded = false
    @State private var name = ""
    @State private var current = 1
    @State private var nextDue: Date?
    @State private var selection = 1
    @State private var missing = false
    @State private var failed = false

    init(billID: UUID) { self.billID = billID }

    private var lang: String { en ? "en" : "zh-Hans" }

    /// 现在选中的日子撞上的那一条在跑的固定进账，拼成「去改那一条」那一行要的字；没撞上 = nil。
    private func clashRow() -> BillIncomeForm.Dup? {
        guard loaded, !missing, let bill = BillsEngine.bill(id: billID, context: context),
              let hit = BillsEngine.dayClash(bill, day: selection, context: context) else { return nil }
        return BillsModel.duplicateRow(hit, lang: lang)
    }

    var body: some View {
        let clash = clashRow()
        Group {
            if missing {
                STBottomSheet(title: L("这条账单找不到了", "This bill is gone", lang),
                              sub: L("可能刚被删掉 · 回执里能撤销", "It may have just been deleted · undo it from History", lang)) {
                    EmptyView()
                } buttons: {
                    STButton(L("好", "OK", lang), style: .paper, small: true, expand: true) { router.dismissSheet() }
                }
            } else {
                STBottomSheet(title: BillDayCopy.title(name: name, lang: lang),
                              sub: BillDayCopy.sub(day: current, nextDue: nextDue, lang: lang)) {
                    STDayGrid(selected: selection, endOfMonth: selection == StreetSettings.monthEndBillingDay) { choice in
                        failed = false
                        switch choice {
                        case .day(let d): selection = d
                        case .endOfMonth: selection = StreetSettings.monthEndBillingDay
                        }
                    }
                    STNote(L("选 29、30、31 的月份不够长时，那个月按月底算。",
                             "If a month is too short for the 29th, 30th or 31st, that month uses its last day.", lang))
                    if let clash { BillDayClashRows(dup: clash, lang: lang, onEdit: { openClash(clash.id) }) }
                    if failed {
                        STNote(L("没改成，再按一次试试", "Couldn't change it, try again", lang), color: ST.Color.orange)
                    }
                } buttons: {
                    STButton(L("取消", "Cancel", lang), style: .paper, small: true, expand: true) { router.dismissSheet() }
                    STButton(BillDayCopy.confirm(day: selection, lang: lang), icon: clash == nil ? "check" : nil,
                             style: clash == nil ? .lime : .dim, small: true, expand: true) { commit() }
                }
            }
        }
        .task {
            guard !loaded else { return }
            loaded = true
            guard let bill = BillsEngine.bill(id: billID, context: context) else { missing = true; return }
            name = bill.merchant
            current = bill.anchorDay > 0 ? bill.anchorDay : StreetClock.calendar.component(.day, from: bill.nextDueDate)
            nextDue = bill.isActive ? bill.nextDueDate : nil
            selection = current
            if let preset = BillDayMockupPresets.takeSelection() { selection = preset }   // 稿图屏（实拍夹具）放的选中日子；App 正常用永远是 nil
        }
    }

    /// 「去改那一条」：关掉这张弹层，再推 28 改那一条（同 45 / `LedgerHome` 的「关弹层再推页」）。
    private func openClash(_ id: UUID) {
        router.dismissSheet()
        router.push(.bill(id))
    }

    private func commit() {
        guard selection != current else { router.dismissSheet(); return }
        guard let bill = BillsEngine.bill(id: billID, context: context) else { missing = true; return }
        guard BillsEngine.dayClash(bill, day: selection, context: context) == nil else { return }   // 撞上：钮本来就灰，这里兜一道、不写库
        do {
            try BillsEngine.update(bill, day: selection, context: context)
            router.dismissSheet()
        } catch {
            failed = true
        }
    }
}

// MARK: - 撞上那一块

/// 35 撞上同来源同一天在跑的固定进账时多出来的两行：一句掌柜的话（进账档撞上时那一句，默认灰色、不是橙色）+ 一行「去改那一条」（同 28 进账档 195 的那一行）。
/// 单独一个具体类型（类型深度纪律：真机栈 1 MB），`BillDaySheet.body` 里只多一个 `if let`；body 是并列的两个子视图、不外包容器，
/// 弹层的竖排（`STFlow`）照常读它们各自的 `.stDefaultMargin` / `.stMargin`。字都用弹层自己的 `lang`（`stEnglish` 推出来的）。
private struct BillDayClashRows: View {
    let dup: BillIncomeForm.Dup
    let lang: String
    let onEdit: () -> Void

    var body: some View {
        STNote(BillCopy.incomeBubble(.duplicate, lang: lang).text)
        STList {
            STListRow(label: dup.label, small: dup.small, onTap: onEdit)
        }
        .stMargin(top: 10)
    }
}

/// `MockupScreensU7` 的 prepare 往这里放 35 弹层一打开就选中的日子（只给稿图屏 `35-day-income-dup` 用），弹层的 `.task` 里取一次就清。
/// App 正常用永远是 nil。
@MainActor
enum BillDayMockupPresets {
    static var selection: Int?

    static func takeSelection() -> Int? { defer { selection = nil }; return selection }
}

// MARK: - 文案（纯函数）

enum BillDayCopy {
    /// 「房租 · 每月几号」/ "Rent · which day of the month"
    static func title(name: String, lang: String) -> String {
        L("\(name) · 每月几号", "\(name) · which day of the month", lang)
    }

    /// 「现在 6 号 · 下一张 12.06 · 改了下个月生效」；停掉的账单没有「下一张」。
    static func sub(day: Int, nextDue: Date?, lang: String) -> String {
        let now = day >= StreetSettings.monthEndBillingDay
            ? L("现在月底", "Now month end", lang)
            : L("现在 \(day) 号", "Now the \(SettingsCopy.ordinal(day))", lang)
        guard let nextDue else {
            return now + L(" · 停着 · 改了再开时生效", " · paused · applies when resumed", lang)
        }
        let next = BillsEngine.dayText(nextDue)
        return now + L(" · 下一张 \(next) · 改了下个月生效", " · next \(next) · applies next month", lang)
    }

    /// 「就 6 号」/ "The 6th"；31 →「就月底」/ "Month end"
    static func confirm(day: Int, lang: String) -> String {
        day >= StreetSettings.monthEndBillingDay ? L("就月底", "Month end", lang)
            : L("就 \(day) 号", "The \(SettingsCopy.ordinal(day))", lang)
    }
}
