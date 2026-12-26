//
//  VaultEngine.swift
//  finance · v7 引擎（P1-E3，契约 §5.3）
//
//  金库（43 / 44 / 46）：存着的钱，不算花掉。
//  · 存 = `Transaction(amount: +x, entryKind: savingsDeposit, vaultGoalID:, category: "Bank", merchant: 目标名)`，取 = 负数；
//    存取各打一张小票、+1 章（E1 发）；取出来的钱回到街上花。
//  · 「存了多少」= 该目标存取行的净和（⛔ 不在 `VaultGoal` 里另存余额，C1 `VaultGoal` 文件头）。
//  · `progress`：have = 净和；left = target − have（不小于 0）；monthsToGo = 按最近三个月平均月净存额算（向上取整），
//    平均为 0（或负）则 nil；segmentsOn = round(20 × clamp(have / target))；存满 → `completedAt`（月结单「存到了」章由 E1 判）。
//  · 加 / 改 / 删目标都记回执、可撤销。
//

import Foundation
import SwiftData

enum VaultEngine {

    /// 金库不监听事件。
    static func install() {}

    enum Refusal: Error, Equatable {
        case noSuchGoal
        /// 取的比存着的多。
        case insufficientFunds
        /// 目标金额不是正数。
        case invalidTarget
    }

    // MARK: - 读

    /// 在用的目标（没归档），按 `sortOrder`、建的先后。
    static func goals(context: ModelContext) -> [VaultGoal] {
        let descriptor = FetchDescriptor<VaultGoal>(sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)])
        return ((try? context.fetch(descriptor)) ?? []).filter { $0.archivedAt == nil }
    }

    static func goal(id: UUID, context: ModelContext) -> VaultGoal? {
        var descriptor = FetchDescriptor<VaultGoal>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// 某个目标的存取行（旧 → 新）。
    static func deposits(goalID: UUID, context: ModelContext) -> [Transaction] {
        let raw: String? = LedgerEntryKind.savingsDeposit.rawValue
        let target: UUID? = goalID
        let descriptor = FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.entryKind == raw && $0.vaultGoalID == target },
            sortBy: [SortDescriptor(\.date)])
        return (try? context.fetch(descriptor)) ?? []
    }

    /// 全部存取行（旧 → 新），可按币种筛。
    static func allDeposits(currency: String? = nil, context: ModelContext) -> [Transaction] {
        let raw: String? = LedgerEntryKind.savingsDeposit.rawValue
        let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.entryKind == raw },
                                                      sortBy: [SortDescriptor(\.date)])
        let rows = (try? context.fetch(descriptor)) ?? []
        guard let currency else { return rows }
        let code = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return rows.filter { $0.currencyCode == code }
    }

    /// 这个目标存着多少（存取净和，目标币种）。
    static func have(_ goal: VaultGoal, context: ModelContext) -> Double {
        BankKit.sum(deposits(goalID: goal.id, context: context).map(\.amount), goal.currencyCode)
    }

    /// 43 屏黑块「£2,150」：这个币种金库里一共存着多少（全部存取行的净和；目标删掉了的钱也还在金库里）。
    static func total(currency: String, context: ModelContext) -> Double {
        let code = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return BankKit.sum(allDeposits(currency: code, context: context).map(\.amount), code)
    }

    /// 43 屏目标卡的四个数：存了多少 / 还差多少 / 按现在的速度几个月到 / 20 格亮几格。
    static func progress(_ goal: VaultGoal, context: ModelContext,
                         now: Date = StreetClock.now()) -> (have: Double, left: Double, monthsToGo: Int?, segmentsOn: Int) {
        let code = goal.currencyCode
        let have = VaultEngine.have(goal, context: context)
        let leftMinor = max(0, BankKit.minor(goal.target, code) - BankKit.minor(have, code))
        let left = BankKit.fromMinor(leftMinor, code)
        let months: Int? = leftMinor == 0 ? 0
            : monthsToGo(left: left, perMonth: monthlyPace(goal, context: context, now: now), code: code)
        let ratio = goal.target > 0 ? min(max(have / goal.target, 0), 1) : 0
        return (have, left, months, Int((20 * ratio).rounded()))
    }

    /// 「按每月 £300」：这个目标最近三个月（`now` 往前推三个月到 `now`）的净存额 ÷ 3。
    static func monthlyPace(_ goal: VaultGoal, context: ModelContext, now: Date = StreetClock.now()) -> Double {
        let code = goal.currencyCode
        let from = StreetClock.calendar.date(byAdding: .month, value: -3, to: now) ?? now
        let recent = deposits(goalID: goal.id, context: context).filter { $0.date > from && $0.date <= now }
        let netMinor = recent.reduce(0.0) { $0 + BankKit.minor($1.amount, code) }
        return BankKit.fromMinor((netMinor / 3).rounded(), code)
    }

    /// 还差 `left`、每月 `perMonth` ⇒ 几个月到（向上取整）。每月 ≤ 0 → nil（算不出来）；不差了 → 0。
    /// 46 屏新目标那句「按每月 £200，8 个月到」也用它（perMonth = 自动存的数）。
    static func monthsToGo(left: Double, perMonth: Double, code: String) -> Int? {
        let leftMinor = BankKit.minor(left, code)
        guard leftMinor > 0 else { return 0 }
        let paceMinor = BankKit.minor(perMonth, code)
        guard paceMinor > 0 else { return nil }
        return Int((leftMinor / paceMinor).rounded(.up))
    }

    /// 43 屏「想赶上再存 £400」：有截止日、按现在的安排赶不上时，到截止日前还得额外存多少。
    /// 现在的安排 = 截止日前还有几次发工资（在跑的工资模板，`now` 之后、截止日之前）× 自动存的数。
    /// 赶得上 / 不急（没截止日）/ 已经存满 → nil。
    static func catchUp(_ goal: VaultGoal, context: ModelContext, now: Date = StreetClock.now()) -> Double? {
        guard let deadline = goal.deadline, deadline > now else { return nil }
        let code = goal.currencyCode
        let leftMinor = BankKit.minor(goal.target, code) - BankKit.minor(have(goal, context: context), code)
        guard leftMinor > 0 else { return nil }
        let autoMinor = max(0, BankKit.minor(goal.autoSaveAmount ?? 0, code))
        var paydays = 0
        if autoMinor > 0 {
            for salary in IncomeEngine.fixedIncome(context: context)
            where salary.isActive && salary.categoryName == IncomeSource.salary.rawValue {
                var due = salary.nextDueDate
                var rounds = 0
                while due <= deadline && rounds < 60 {
                    if due > now { paydays += 1 }
                    let next = BillsEngine.advance(salary, from: due)
                    guard next > due else { break }
                    due = next
                    rounds += 1
                }
            }
        }
        let shortMinor = leftMinor - autoMinor * Double(paydays)
        return shortMinor > 0 ? BankKit.fromMinor(shortMinor, code) : nil
    }

    /// 43 屏「本月存了 £600 · 取 £150」：本期这个币种存进去多少、取出来多少（都是正数）。
    static func monthFlow(currency: String, context: ModelContext, now: Date = StreetClock.now(),
                          billingDay: Int = StreetSettings.billingDay) -> (saved: Double, withdrawn: Double) {
        flow(rows(currency: currency, in: BankKit.periodRange(containing: now, billingDay: billingDay),
                  context: context), currency)
    }

    /// 43 屏「上月存 £300 · 取 £150」。
    static func previousMonthFlow(currency: String, context: ModelContext, now: Date = StreetClock.now(),
                                  billingDay: Int = StreetSettings.billingDay) -> (saved: Double, withdrawn: Double) {
        let this = BankKit.periodRange(containing: now, billingDay: billingDay)
        let previous = BankKit.periodRange(containing: this.lowerBound.addingTimeInterval(-1), billingDay: billingDay)
        return flow(rows(currency: currency, in: previous, context: context), currency)
    }

    /// 43 屏「本月存取 · 3 张」：本期这个币种的存取小票，新 → 旧。
    static func rows(currency: String, context: ModelContext, now: Date = StreetClock.now(),
                     billingDay: Int = StreetSettings.billingDay) -> [Transaction] {
        rows(currency: currency, in: BankKit.periodRange(containing: now, billingDay: billingDay), context: context)
    }

    static func rows(currency: String, in range: Range<Date>, context: ModelContext) -> [Transaction] {
        allDeposits(currency: currency, context: context)
            .filter { range.contains($0.date) }
            .sorted { $0.date > $1.date }
    }

    /// 一个时段里这个币种存进去 / 取出来多少（都是正数）+ 那几张存取小票（新 → 旧）：`monthFlow` 的任意时段版
    /// （同一个 `flow` 算法；掌柜「这个月存了多少」「上个月呢」「10 月金库存了多少」）。
    static func flow(currency: String, in range: Range<Date>,
                     context: ModelContext) -> (saved: Double, withdrawn: Double, rows: [Transaction]) {
        let found = rows(currency: currency, in: range, context: context)
        let sums = flow(found, currency)
        return (sums.saved, sums.withdrawn, found)
    }

    /// 43 屏「发工资后自动存 £300」：在用、没存满的目标在这个币种的自动存之和。
    static func autoSaveTotal(currency: String, context: ModelContext) -> Double {
        let code = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let amounts = goals(context: context)
            .filter { $0.completedAt == nil && $0.currencyCode.uppercased() == code }
            .compactMap(\.autoSaveAmount)
            .filter { $0 > 0 }
        return BankKit.sum(amounts, code)
    }

    private static func flow(_ rows: [Transaction], _ currency: String) -> (saved: Double, withdrawn: Double) {
        let code = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return (BankKit.sum(rows.filter { $0.amount > 0 }.map(\.amount), code),
                BankKit.sum(rows.filter { $0.amount < 0 }.map { -$0.amount }, code))
    }

    // MARK: - 写

    /// 44 屏「就存 £200」：存一笔（金额输入正数）。存满了 → `completedAt = now`（撤销时一起退回）。
    @discardableResult
    static func save(goalID: UUID, amount: Double, note: String? = nil, context: ModelContext,
                     actor: ChangeActor = .me, now: Date = StreetClock.now()) throws -> ChangeRecord {
        guard let goal = goal(id: goalID, context: context) else { throw Refusal.noSuchGoal }
        guard amount.isFinite, amount != 0, abs(amount) < 1e12 else { throw LedgerIntentError.invalidAmount }
        let code = goal.currencyCode
        let before = VaultGoalSnapshot(goal)
        let haveBefore = have(goal, context: context)
        let row = try insertDeposit(goal: goal, amount: abs(amount), date: now,
                                    source: actor == .keeper ? ReceiptSource.keeper : ReceiptSource.manual,
                                    note: note, context: context, now: now)
        var undo: [UndoOp] = [.deleteTransaction(id: row.id)]
        let reached = goal.completedAt == nil
            && BankKit.minor(haveBefore, code) + BankKit.minor(abs(amount), code) >= BankKit.minor(goal.target, code)
        if reached {
            goal.completedAt = now
            undo.append(.patchVaultGoal(before: before))
        }
        let haveAfter = BankKit.sum([haveBefore, abs(amount)], code)
        let money = BankKit.money(amount, code)
        do {
            return try BankKit.commit(kind: .vaultSave, actor: actor,
                                      title: (zh: "往金库存 \(money) · \(goal.name)", en: "Saved \(money) · \(goal.name)"),
                                      detail: reached
                                          ? (zh: "存到了 · \(BankKit.money(goal.target, code))",
                                             en: "Goal reached · \(BankKit.money(goal.target, code))")
                                          : (zh: "\(BankKit.money(haveAfter, code)) / \(BankKit.money(goal.target, code))",
                                             en: "\(BankKit.money(haveAfter, code)) / \(BankKit.money(goal.target, code))"),
                                      written: [row], undo: undo, entityIDs: [goal.id], context: context)
        } catch {
            before.apply(to: goal)
            throw error
        }
    }

    /// 44 屏「取出来」：取一笔（金额输入正数，落库取负）；不能取得比存着的多。取了不撤「存到了」（那是已经达成的事）。
    @discardableResult
    static func withdraw(goalID: UUID, amount: Double, note: String? = nil, context: ModelContext,
                         actor: ChangeActor = .me, now: Date = StreetClock.now()) throws -> ChangeRecord {
        guard let goal = goal(id: goalID, context: context) else { throw Refusal.noSuchGoal }
        guard amount.isFinite, amount != 0, abs(amount) < 1e12 else { throw LedgerIntentError.invalidAmount }
        let code = goal.currencyCode
        let haveBefore = have(goal, context: context)
        guard BankKit.minor(abs(amount), code) <= BankKit.minor(haveBefore, code) else { throw Refusal.insufficientFunds }
        let row = try insertDeposit(goal: goal, amount: -abs(amount), date: now,
                                    source: actor == .keeper ? ReceiptSource.keeper : ReceiptSource.manual,
                                    note: note, context: context, now: now)
        let money = BankKit.money(amount, code)
        let haveAfter = BankKit.sum([haveBefore, -abs(amount)], code)
        return try BankKit.commit(kind: .vaultWithdraw, actor: actor,
                                  title: (zh: "从金库取 \(money) · \(goal.name)", en: "Took out \(money) · \(goal.name)"),
                                  detail: (zh: "取出来就回到街上花 · 还剩 \(BankKit.money(haveAfter, code))",
                                           en: "Back on the street to spend · \(BankKit.money(haveAfter, code)) left"),
                                  written: [row], undo: [.deleteTransaction(id: row.id)], entityIDs: [goal.id],
                                  context: context)
    }

    /// 46 屏「开始存」：新目标。排在最后；自动存 ≤ 0 当没设。
    @discardableResult
    static func addGoal(name: String, target: Double, currency: String = StreetSettings.homeCurrency,
                        deadline: Date? = nil, autoSaveAmount: Double? = nil, context: ModelContext,
                        actor: ChangeActor = .me, now: Date = StreetClock.now()) throws -> ChangeRecord {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { throw LedgerIntentError.emptyInput }
        guard target.isFinite, target > 0, target < 1e12 else { throw Refusal.invalidTarget }
        let code = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !code.isEmpty else { throw LedgerIntentError.emptyInput }
        let order = (((try? context.fetch(FetchDescriptor<VaultGoal>())) ?? []).map(\.sortOrder).max() ?? -1) + 1
        let goal = VaultGoal(name: cleanName, target: target, currencyCode: code, deadline: deadline,
                             autoSaveAmount: (autoSaveAmount ?? 0) > 0 ? autoSaveAmount : nil,
                             sortOrder: order, createdAt: now)
        context.insert(goal)
        let money = BankKit.money(target, code)
        do {
            return try BankKit.commitPlain(kind: .addGoal, actor: actor,
                                           title: (zh: "新目标 \(cleanName) \(money)", en: "New goal: \(cleanName) \(money)"),
                                           detail: goal.autoSaveAmount.map {
                                               (zh: "发工资后自动存 \(BankKit.money($0, code))",
                                                en: "Auto-save \(BankKit.money($0, code)) after payday")
                                           },
                                           undo: [.deleteVaultGoal(id: goal.id)], entityIDs: [goal.id], context: context)
        } catch {
            if goal.modelContext != nil { context.delete(goal) }
            throw error
        }
    }

    /// 改目标（整张表单一起交：名字、金额、截止日、自动存）。改了金额重判「存到了」：
    /// 存够了还没标 → 标上；金额调高到还没存够 → 摘掉（接着存）。
    @discardableResult
    static func editGoal(_ goal: VaultGoal, name: String, target: Double, deadline: Date?, autoSaveAmount: Double?,
                         context: ModelContext, actor: ChangeActor = .me,
                         now: Date = StreetClock.now()) throws -> ChangeRecord {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { throw LedgerIntentError.emptyInput }
        guard target.isFinite, target > 0, target < 1e12 else { throw Refusal.invalidTarget }
        let before = VaultGoalSnapshot(goal)
        let code = goal.currencyCode
        goal.name = cleanName
        goal.target = target
        goal.deadline = deadline
        goal.autoSaveAmount = (autoSaveAmount ?? 0) > 0 ? autoSaveAmount : nil
        let full = BankKit.minor(have(goal, context: context), code) >= BankKit.minor(target, code)
        if full, goal.completedAt == nil { goal.completedAt = now }
        if !full, goal.completedAt != nil { goal.completedAt = nil }
        do {
            return try BankKit.commitPlain(kind: .editGoal, actor: actor,
                                           title: (zh: "改目标 \(cleanName)", en: "Edited goal: \(cleanName)"),
                                           detail: (zh: "要 \(BankKit.money(target, code))", en: "target \(BankKit.money(target, code))"),
                                           undo: [.patchVaultGoal(before: before)], entityIDs: [goal.id], context: context)
        } catch {
            before.apply(to: goal)
            throw error
        }
    }

    /// 删目标：目标那一行删掉；存进去的钱（存取小票）**一张不动**，照样算在金库总数里（钱没走）。可撤销。
    @discardableResult
    static func deleteGoal(_ goal: VaultGoal, context: ModelContext, actor: ChangeActor = .me) throws -> ChangeRecord {
        let snapshot = VaultGoalSnapshot(goal)
        let have = VaultEngine.have(goal, context: context)
        context.delete(goal)
        return try BankKit.commitPlain(kind: .deleteGoal, actor: actor,
                                       title: (zh: "删目标 \(snapshot.name)", en: "Deleted goal: \(snapshot.name)"),
                                       detail: (zh: "存着的 \(BankKit.money(have, snapshot.currencyCode)) 留在金库",
                                                en: "\(BankKit.money(have, snapshot.currencyCode)) stays in the vault"),
                                       undo: [.restoreVaultGoal(snapshot)], entityIDs: [snapshot.id], context: context)
    }

    // MARK: - 内部

    /// 插一张存取小票（不 save）：`savingsDeposit`、`vaultGoalID`、店 = "Bank"、商户 = 目标名。
    static func insertDeposit(goal: VaultGoal, amount: Double, date: Date, source: String, note: String?,
                              context: ModelContext, now: Date) throws -> Transaction {
        try TransactionManager(context: context).insertBankRow(.init(amount: amount, currency: goal.currencyCode,
                                                                     merchant: goal.name, date: date,
                                                                     category: DefaultShops.bankCategoryName,
                                                                     note: note, entryKind: .savingsDeposit,
                                                                     vaultGoalID: goal.id, source: source),
                                                               now: now)
    }
}
