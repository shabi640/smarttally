//
//  NewGoalSheet.swift
//  finance · v7 屏幕组 U8 钱庄 —— 46 新目标（壳托管的弹层 `.newGoal`）
//
//  稿图 46：sheet({ title: '新目标', sub: '存到了月结单盖「存到了」章；不急的就不填日期',
//    body: fields([NAME 换电脑|, AMOUNT £1,500 〔改〕, BY 什么时候 · 可不填 〔选日期〕])
//          + list([发工资后自动存 · 每月 20 号 · £200 · 和日本机票的 £300 一起 · 开关(开)])
//          + note('按每月 £200，8 个月到。想快点就多存一点，或者先把日本机票存完再开。'),
//    btns: 取消 / 开始存 })
//  · NAME：系统键盘。AMOUNT「改」→ 41 同款金额层（简报）；自动存那一行点一下 → 同样的金额层定每月存多少，开关开着才算。
//  · BY「选日期」→ 一排月底（下个月底起六个 + 不填）—— 目标的截止日到月就够（43 屏「12.15 前」那种精确到天的日子由数据给）。
//  · 底下那句的月数 = `VaultEngine.monthsToGo(left: 要多少, perMonth: 自动存)`（43 屏同一个函数）。
//  · 确认 → `VaultEngine.addGoal`（记回执、可撤销）→ 关弹层（目标不是小票，不打印）。
//

import SwiftUI
import SwiftData

enum NewGoalLayer: Hashable {
    case form, target, autoSave
}

struct NewGoalSheet: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var layer: NewGoalLayer = .form
    @State private var name = ""
    @State private var target: Double?
    @State private var deadline: Date?
    @State private var autoOn = false
    @State private var autoAmount: Double?
    @State private var showDeadlines = false
    @State private var amount = BankAmountText(currency: StreetSettings.homeCurrency)
    @State private var error: String?
    @State private var applied = false

    init() {}

    private var c: String { amount.currency }

    var body: some View {
        Group {
            switch layer {
            case .form:
                NewGoalForm(name: $name, target: target, deadline: deadline, autoOn: $autoOn, autoAmount: autoAmount,
                            showDeadlines: $showDeadlines, currency: c, payday: paydayDay, other: otherAutoGoal,
                            error: error,
                            onTarget: { open(.target, prefill: target) },
                            onAutoSave: { open(.autoSave, prefill: autoAmount) },
                            onDeadline: { deadline = $0; showDeadlines = false },
                            onCancel: { router.dismissSheet() },
                            onConfirm: save)
            case .target:
                BankAmountLayer(title: L("新目标 · 要多少", "New goal · how much"),
                                sub: L("存到这个数，月结单盖「存到了」章", "Reach it and the statement gets a SAVED stamp"),
                                label: BankCopy.currencyLabel(c),
                                chips: [500, 1000, 1500, 2000, 3000].map { .init(id: "t\(Int($0))", title: BankMoney.whole($0, c), value: $0) },
                                amount: $amount,
                                confirmTitle: { v in v.map { L("就 \(BankMoney.compact($0, c))", "Set \(BankMoney.compact($0, c))") } ?? L("就这么多", "Set") },
                                onCancel: { layer = .form },
                                onConfirm: { v in target = v; layer = .form })
            case .autoSave:
                BankAmountLayer(title: L("发工资后自动存", "Auto-save after payday"),
                                sub: paydaySub,
                                label: BankCopy.currencyLabel(c) + L(" / 月", " / month"),
                                chips: [100, 200, 300, 500].map { .init(id: "a\(Int($0))", title: BankMoney.whole($0, c), value: $0) },
                                amount: $amount,
                                confirmTitle: { v in v.map { L("每月 \(BankMoney.compact($0, c))", "\(BankMoney.compact($0, c)) a month") } ?? L("就这么多", "Set") },
                                onCancel: { if autoAmount == nil { autoOn = false }; layer = .form },
                                onConfirm: { v in autoAmount = v; autoOn = true; layer = .form })
            }
        }
        .onAppear(perform: setUp)
        .onChange(of: autoOn) { _, on in
            if on && autoAmount == nil && layer == .form { open(.autoSave, prefill: nil) }
        }
    }

    /// 发工资是每月几号（在跑的工资模板的锚日；没有工资模板 = nil）。
    private var paydayDay: Int? {
        guard let next = IncomeEngine.nextPayday(context: context) else { return nil }
        let tpl = IncomeEngine.fixedIncome(context: context).first { $0.isActive && $0.nextDueDate == next }
        if let tpl, tpl.anchorDay > 0 { return tpl.anchorDay }
        return StreetClock.calendar.component(.day, from: next)
    }

    private var paydaySub: String {
        if let d = paydayDay {
            return L("每月 \(d) 号工资到了就存进去 · 每存一次打一张小票", "Saved on payday, the \(BankDates.ordinal(d)) · each one prints a receipt")
        }
        return L("工资到了就存进去 · 每存一次打一张小票", "Saved when salary lands · each one prints a receipt")
    }

    /// 另一个设了自动存、还没存满的目标（46 屏「和日本机票的 £300 一起」）。
    private var otherAutoGoal: (name: String, amount: Double)? {
        VaultEngine.goals(context: context)
            .first { $0.completedAt == nil && ($0.autoSaveAmount ?? 0) > 0 && $0.currencyCode.uppercased() == c }
            .map { ($0.name, $0.autoSaveAmount ?? 0) }
    }

    private func open(_ l: NewGoalLayer, prefill: Double?) {
        BankKeyboard.dismiss()
        amount = prefill.map { BankAmountText(value: $0, currency: c) } ?? BankAmountText(currency: c)
        layer = l
    }

    private func setUp() {
        guard !applied else { return }
        applied = true
        if let p = BankMockupPresets.takeNewGoal() {
            name = p.name
            target = p.target
            autoAmount = p.autoSave
            autoOn = p.autoSave != nil
        }
        // AI 接口批 C3：掌柜带来的预填（`propose_vault(add_goal)`，取走即清；按「开始存」才写）。
        if let g = AssistantPagePrefill.takeGoal() {
            if let n = g.name { name = n }
            target = g.target
            deadline = g.deadline
            autoAmount = g.autoSave
            autoOn = g.autoSave != nil
            if let cur = g.currency { amount = BankAmountText(currency: cur) }
        }
    }

    private func save() {
        guard let target, BankKit.minor(target, c) > 0 else { return }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        do {
            try VaultEngine.addGoal(name: clean, target: target, currency: c, deadline: deadline,
                                    autoSaveAmount: autoOn ? autoAmount : nil, context: context)
            router.dismissSheet()
        } catch {
            self.error = BankErrors.text(error, currency: c, limit: nil)
        }
    }
}

/// 46 的表单那一层。
private struct NewGoalForm: View {
    @Binding var name: String
    let target: Double?
    let deadline: Date?
    @Binding var autoOn: Bool
    let autoAmount: Double?
    @Binding var showDeadlines: Bool
    let currency: String
    let payday: Int?
    let other: (name: String, amount: Double)?
    var error: String?
    var onTarget: () -> Void
    var onAutoSave: () -> Void
    var onDeadline: (Date?) -> Void
    var onCancel: () -> Void
    var onConfirm: () -> Void

    private var c: String { currency }

    var body: some View {
        STBottomSheet(title: L("新目标", "New goal"),
                      sub: L("存到了月结单盖「存到了」章；不急的就不填日期", "Reaching it stamps SAVED on the statement; no rush? Leave the date blank")) {
            STFields {
                STField(k: "NAME", text: $name, placeholder: L("存来做什么", "what for")) { EmptyView() }
                STField(k: "AMOUNT", v: target.map { BankMoney.whole($0, c) }, placeholder: L("要多少", "how much")) {
                    tag(L("改", "EDIT"), action: onTarget)
                }
                STField(k: "BY", v: deadline.map { BankDates.monthEnd($0) }, placeholder: L("什么时候 · 可不填", "by when · optional")) {
                    tag(L("选日期", "pick a date")) { showDeadlines.toggle() }
                }
            }
            if showDeadlines {
                STFilters(items: deadlineItems, selected: Set([deadline.map(key) ?? "none"])) { item in
                    onDeadline(deadlineChoices.first { key($0) == item.id })
                }
            }
            STList {
                STListRow(label: L("发工资后自动存", "Auto-save after payday"), small: autoSmall, toggle: $autoOn, onTap: onAutoSave)
            }
            STNote(BankCopy.newGoalNote(target: target ?? 0, autoSave: autoOn ? autoAmount : nil, currency: c, other: other?.name))
            if let error { STNote(error, color: ST.Color.orange) }
        } buttons: {
            STButton(L("取消", "Cancel"), style: .paper, small: true, expand: true, action: onCancel)
            STButton(L("开始存", "Start saving"), icon: "check", style: valid ? .lime : .dim, small: true, expand: true, action: onConfirm)
        }
    }

    private func tag(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { STTag(title, style: .ghost) }
            .buttonStyle(STPressStyle())
            .stTouchTarget()
    }

    private var valid: Bool {
        guard let target, BankKit.minor(target, c) > 0 else { return false }
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 「每月 20 号 · £200 · 和日本机票的 £300 一起」。
    private var autoSmall: String {
        let when = payday.map { L("每月 \($0) 号", "Monthly on the \(BankDates.ordinal($0))") } ?? L("工资到了那天", "On payday")
        guard let auto = autoAmount, BankKit.minor(auto, c) > 0 else {
            return when + L(" · 点这一行定多少", " · tap to set how much")
        }
        var line = when + " · " + BankMoney.whole(auto, c)
        if let other {
            line += L(" · 和\(other.name)的 \(BankMoney.whole(other.amount, c)) 一起",
                      " · alongside the \(BankMoney.whole(other.amount, c)) for \(other.name)")
        }
        return line
    }

    /// 下个月底起六个月底。
    private var deadlineChoices: [Date] {
        let cal = StreetClock.calendar
        let now = StreetClock.now()
        return (1...6).compactMap { cal.date(byAdding: .month, value: $0, to: now) }.map(BankDates.endOfMonth(containing:))
    }

    private func key(_ d: Date) -> String { "d:" + StreetClock.dayKey(d) }

    private var deadlineItems: [STFilterItem] {
        deadlineChoices.map { STFilterItem.chip(BankDates.monthEnd($0), id: key($0)) } + [.chip(L("不填", "no date"), id: "none")]
    }
}
