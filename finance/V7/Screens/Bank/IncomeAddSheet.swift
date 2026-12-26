//
//  IncomeAddSheet.swift
//  finance · v7 屏幕组 U8 钱庄 —— 45 记一笔进账（壳托管的弹层 `.incomeAdd`）
//
//  稿图 45：sheet({ title: '记一笔进账', sub: '不算花掉、不进电力 · +1 章 · 跟掌柜说「工资 3200」也一样',
//    body: filters([k:来源, 工资(on), 转账, 利息, 卖东西, 其他]) + amt2('£ GBP', 3,200)
//          + fields([FROM 公司 〔改〕, WHEN 11 月 20 日 〔改〕]) + list([每月 20 号重复 · 开关(开)]),
//    btns: 取消 / 记上 +£3,200 })
//  · 金额：稿里这一层没摆键盘（填好了的样子）；点金额框出 / 收数字键盘，金额还空着时一进来就摆着。
//  · FROM：系统键盘（简报）；换来源时没手改过的话，带出这个来源上回写的「谁给的」（工资 → 固定进账 / 上一张工资的商户）。
//  · WHEN：「改」→ 最近七天一排（STDateStrip，同 40 屏）；默认今天。
//  · 「每月 N 号重复」= `IncomeEngine.add(repeatMonthly: true)`（它顺带建固定进账模板，第一张从下一个 N 号起）；默认关。
//  · 确认 → `IncomeEngine.add` → 绿色小票覆盖层（`.printed`）。来源是工资时引擎顺带做发工资后自动存。
//  · 选的来源 + 选的那天的日号、已经有一条在跑的固定进账时（判据只有 `IncomeEngine.runningFixedIncome`，和掌柜、28 进账档共用；不看开关开没开）：
//    「每月 N 号重复」那一行变灰（`STListRow(off: true)`，开关显示成关着、点它和点整行都不起作用）；那一行下面一句掌柜的话（进账档撞上时那一句）
//    + 一行「去改那一条」（关弹层、推 28）。「记上」照旧亮：这一笔照常记，只是不重复（`repeatMonthly && clash == nil`）。
//    状态里的 `repeatMonthly` 本身不改写：掌柜带来的预填 / 稿图屏预置是开着的，撞上时只是显示成关着、记的时候不重复；换成不撞的日子又显示成开着。
//    引擎那头 `BillsEngine.makeTemplate` 也守着（`Refusal.duplicateFixedIncome`），这里是页面上的样子。
//

import SwiftUI
import SwiftData

struct IncomeAddSheet: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var source: IncomeSource = .salary
    @State private var amount = BankAmountText(currency: StreetSettings.homeCurrency)
    @State private var from = ""
    @State private var fromEdited = false
    @State private var date = StreetClock.now()
    @State private var repeatMonthly = false
    @State private var showPad = true
    @State private var showDates = false
    @State private var error: String?
    @State private var applied = false
    @FocusState private var fromFocused: Bool

    init() {}

    private var c: String { amount.currency }
    private var day: Int { StreetClock.calendar.component(.day, from: date) }

    var body: some View {
        let hit = clash
        STBottomSheet(title: L("记一笔进账", "Log income"),
                      sub: L("不算花掉、不进电力 · +1 章 · 跟掌柜说「工资 3200」也一样",
                             "Not spending, not power · +1 stamp · or tell the Keeper “salary 3200”")) {
            STFilters(items: [.label(L("来源", "From"))] + IncomeSource.allCases.map { STFilterItem.chip(BankCopy.sourceTitle($0), id: $0.rawValue) },
                      selected: [source.rawValue], onSelect: pickSource)
            Button { BankKeyboard.dismiss(); showPad.toggle() } label: {
                STAmountBox(currency: BankCopy.currencyLabel(c), amount: amount.display)
            }
            .buttonStyle(STPressStyle())
            .stMargin(top: 12)
            if showPad { STNumPad { amount.apply($0) } }
            STFields {
                STField(k: "FROM", text: fromBinding, placeholder: L("谁给的", "who paid")) {
                    Button { fromFocused = true } label: { STTag(L("改", "EDIT"), style: .ghost) }
                        .buttonStyle(STPressStyle())
                }
                .focused($fromFocused)
                STField(k: "WHEN", v: BankDates.longDay(date)) {
                    Button { showDates.toggle() } label: { STTag(L("改", "EDIT"), style: .ghost) }
                        .buttonStyle(STPressStyle())
                        .stTouchTarget()
                }
            }
            if showDates {
                STDateStrip(days: recentDays.map { STDateStripDay(day: String(StreetClock.calendar.component(.day, from: $0)),
                                                                  weekday: BankDates.weekdayShort($0)) },
                            selected: String(day)) { d in pickDay(d.day) }
            }
            STList {
                STListRow(label: L("每月 \(day) 号重复", "Repeat monthly on the \(BankDates.ordinal(day))"),
                          small: L("变成固定进账，到日子自动打；到了掌柜提一句电力建议",
                                   "Becomes fixed income, auto on the day; the Keeper suggests a power figure when it lands"),
                          toggle: hit == nil ? $repeatMonthly : Binding<Bool>.constant(false), off: hit != nil)
            }
            if let hit { IncomeRepeatClash(dup: BillsModel.duplicateRow(hit), onEdit: { openClash(hit.id) }) }
            if let error { STNote(error, color: ST.Color.orange) }
        } buttons: {
            STButton(L("取消", "Cancel"), style: .paper, small: true, expand: true) { router.dismissSheet() }
            STButton(confirmTitle, icon: "check", style: valid ? .lime : .dim, small: true, expand: true, action: save)
        }
        .onBankKeyboardWillShow { showPad = false }
        .onAppear(perform: setUp)
    }

    private var fromBinding: Binding<String> {
        Binding(get: { from }, set: { from = $0; fromEdited = true })
    }

    /// 最近七天（含今天），旧 → 新。
    private var recentDays: [Date] {
        let cal = StreetClock.calendar
        let today = cal.startOfDay(for: StreetClock.now())
        return (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
    }

    private var valid: Bool { (amount.value.map { BankKit.minor($0, c) > 0 }) ?? false }

    /// 撞上的那一条（现在选的来源 + 选的那天的日号已经有一条在跑的固定进账）；没撞上 = nil。
    private var clash: RecurringTemplate? {
        Self.repeatClash(source: source, date: date, context: context)
    }

    /// 「每月 N 号重复」会不会撞上：只看来源 + 选的那天的日号（开关开着关着都一样），判据只用 `IncomeEngine.runningFixedIncome`
    /// （停掉的不算、别的来源不算、别的日子不算）。
    static func repeatClash(source: IncomeSource, date: Date, context: ModelContext) -> RecurringTemplate? {
        let day = StreetClock.calendar.component(.day, from: date)
        return IncomeEngine.runningFixedIncome(source: source, day: day, context: context)
    }

    private var confirmTitle: String {
        guard let v = amount.value, BankKit.minor(v, c) > 0 else { return L("记上", "Log") }
        return L("记上 \(BankMoney.signedCompact(v, c))", "Log \(BankMoney.signedCompact(v, c))")
    }

    // MARK: - 动作

    private func setUp() {
        guard !applied else { return }
        applied = true
        // 掌柜带来的（`propose_receipt` 带 `repeat_monthly`，第四轮 W11 · RULINGS H5-108 ①）：来源 / 金额 / 谁给的 / 哪天填好，「每月重复」开着。
        if let p = AssistantPagePrefill.takeIncomeAdd() {
            source = p.source
            amount = BankAmountText(value: p.amount, currency: c)
            from = p.from ?? defaultFrom(p.source)
            fromEdited = p.from != nil
            date = p.date
            repeatMonthly = p.repeatMonthly
            showPad = false
        } else if let p = BankMockupPresets.takeIncomeAdd() {
            source = p.source
            amount = BankAmountText(p.amount, currency: c)
            from = p.from
            fromEdited = true
            date = p.date
            repeatMonthly = p.repeatMonthly
            showPad = false
        } else {
            from = defaultFrom(source)
        }
    }

    private func pickSource(_ item: STFilterItem) {
        guard let s = IncomeSource(rawValue: item.id) else { return }
        source = s
        if !fromEdited { from = defaultFrom(s) }
    }

    private func pickDay(_ dayText: String) {
        let cal = StreetClock.calendar
        if let d = recentDays.first(where: { String(cal.component(.day, from: $0)) == dayText }) { date = d }
    }

    /// 这个来源上回写的「谁给的」：工资先看固定进账，再看最近一张同来源的进账；都没有就空着。
    private func defaultFrom(_ s: IncomeSource) -> String {
        if s == .salary, let tpl = IncomeEngine.fixedIncome(context: context).first(where: { $0.categoryName == s.rawValue }) {
            return tpl.merchant
        }
        let key = s.rawValue
        let raw: String? = LedgerEntryKind.income.rawValue
        var d = FetchDescriptor<Transaction>(predicate: #Predicate { $0.entryKind == raw && $0.category == key },
                                             sortBy: [SortDescriptor(\.date, order: .reverse)])
        d.fetchLimit = 1
        return (try? context.fetch(d).first?.merchant) ?? ""
    }

    /// 「去改那一条」：关掉这张弹层，再推 28 改那一条（同 `LedgerHome` 的「关弹层再推页」）。
    private func openClash(_ id: UUID) {
        router.dismissSheet()
        router.push(.bill(id))
    }

    private func save() {
        guard let v = amount.value, BankKit.minor(v, c) > 0 else { return }
        let name = from.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = StreetClock.now()
        let cal = StreetClock.calendar
        // 记在选的那天、现在这个钟点（今天就是现在）。
        let parts = cal.dateComponents([.hour, .minute], from: now)
        let when = cal.isDate(date, inSameDayAs: now) ? now
            : (cal.date(bySettingHour: parts.hour ?? 12, minute: parts.minute ?? 0, second: 0, of: date) ?? date)
        do {
            let record = try IncomeEngine.add(source: source, amount: v, from: name.isEmpty ? BankCopy.sourceTitle(source) : name,
                                              date: when, repeatMonthly: repeatMonthly && clash == nil, currency: c, context: context)
            if let receipt = record.entityIDs.first { router.show(.printed(receiptID: receipt)) } else { router.dismissSheet() }
        } catch {
            self.error = BankErrors.text(error, currency: c, limit: nil)
        }
    }
}

// MARK: - 撞上那一块

/// 45 撞上同来源同一天在跑的固定进账时多出来的两行（「每月重复」那一行同时变灰，在 `IncomeAddSheet.body` 里）：一句掌柜的话 + 一行「去改那一条」（同 28 进账档 195 的那一行）。
/// 单独一个具体类型（类型深度纪律：真机栈 1 MB），`IncomeAddSheet.body` 里只剩一个 `if let`；body 是并列的两个子视图、不外包容器，
/// 弹层的竖排（`STFlow`）照常读它们各自的 `.stDefaultMargin` / `.stMargin`。
private struct IncomeRepeatClash: View {
    let dup: BillIncomeForm.Dup
    let onEdit: () -> Void

    var body: some View {
        STNote(BillCopy.incomeBubble(.duplicate).text)
        STList {
            STListRow(label: dup.label, small: dup.small, onTap: onEdit)
        }
        .stMargin(top: 10)
    }
}
