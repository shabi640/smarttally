//
//  IncomeEngine.swift
//  finance · v7 引擎（P1-E3，契约 §5.3）
//
//  进账（42 / 45）：钱进来的地方 —— 工资、转账、利息、卖东西、其他。一笔一张绿色小票（+），+1 章（E1 发）；
//  不算花掉、不进电力（`LedgerEntryKind.income.countsTowardSpending == false`）。
//
//  落库口径（C1 夹具已定，DATA-NOTES ⑥-8 / `IncomeSource` 文件头）：
//  `Transaction(amount: 负数, entryKind: income, category: IncomeSource 键, merchant: 谁给的, note: 那句话)`；
//  `source = "manual"`（掌柜记的 = "keeper"；固定进账到期自动打 = "bill"，那条路在 BillsEngine）。
//  屏上印的时候取绝对值加「+」（绿色）。
//
//  发工资（`paydayArrived`）：对每个设了「发工资后自动存」的金库目标存一笔（`source = "autoSave"`，actor `.auto`），
//  并在 `StreetSettings.lastPaydayAt` 记下那天（E3 加的键），UI 据此让掌柜提一句电力建议（42 屏那句）。
//  「发工资」= 来源是工资的进账：固定进账到期自动打的，或者手记一笔来源选了工资的。其他来源（利息、转账）不触发自动存。
//

import Foundation
import SwiftData

extension StreetSettings {
    /// 上一次发工资的日子（工资那张进账小票的日期，只往后挪）。UI 据此让掌柜提一句电力建议。
    /// ⚠️ E3 加的键（`v7.lastPaydayAt`，在 App Group suite）；没进 `StreetSettings.Key.all`（那是 C1 的文件，`resetAll` 清不到它）——写进 E3-NOTES。
    static var lastPaydayAt: Date? {
        get { defaults.object(forKey: lastPaydayAtKey) as? Date }
        set {
            if let newValue { defaults.set(newValue, forKey: lastPaydayAtKey) }
            else { defaults.removeObject(forKey: lastPaydayAtKey) }
        }
    }

    static let lastPaydayAtKey = "v7.lastPaydayAt"
}

enum IncomeEngine {

    /// 进账引擎不监听事件（掌柜「工资 3200」走 45 屏同一个 `add`）。
    static func install() {}

    /// 这张是工资进账（触发发工资后自动存）。
    static func isSalary(_ tx: Transaction) -> Bool {
        tx.kind == .income && tx.category == IncomeSource.salary.rawValue
    }

    // MARK: - 写

    /// 45 屏「记上 +£3,200」：记一张进账（金额输入正数，落库取负）；`repeatMonthly` = 「每月 N 号重复」，
    /// 同时加一条固定进账模板（N = `date` 的日号，第一张从明天起算，不当场补打）。来源是工资时顺带发工资后自动存。
    /// 一条回执 `addIncome`（撤销 = 删进账 + 删模板 + 删自动存那几张 + 收章）。
    @discardableResult
    static func add(source: IncomeSource, amount: Double, from: String, date: Date, repeatMonthly: Bool,
                    currency: String = StreetSettings.homeCurrency, note: String? = nil, isOnline: Bool = false,
                    context: ModelContext, actor: ChangeActor = .me,
                    now: Date = StreetClock.now()) throws -> ChangeRecord {
        guard amount.isFinite, amount != 0, abs(amount) < 1e12 else { throw LedgerIntentError.invalidAmount }
        let manager = TransactionManager(context: context)
        var inserted: [Transaction] = []
        var template: RecurringTemplate?
        var undo: [UndoOp] = []
        var payday = PaydayResult()
        let receipt: Transaction
        do {
            receipt = try manager.insertBankRow(.init(amount: -abs(amount), currency: currency, merchant: from,
                                                      date: date, category: source.rawValue, note: note,
                                                      entryKind: .income,
                                                      source: actor == .keeper ? ReceiptSource.keeper : ReceiptSource.manual,
                                                      isOnline: isOnline), now: now)
            inserted.append(receipt)
            undo.append(.deleteTransaction(id: receipt.id))
            if repeatMonthly {
                let day = StreetClock.calendar.component(.day, from: date)
                let tpl = try BillsEngine.makeTemplate(name: from, amount: amount, currency: receipt.currencyCode,
                                                       day: day, shop: nil, note: nil, askFirst: false, income: source,
                                                       firstDue: BankKit.firstDue(day: day, after: max(date, now)),
                                                       context: context)
                template = tpl
                undo.append(.deleteTemplate(id: tpl.id))
            }
            if source == .salary {
                payday = try applyPayday(receipt, context: context, now: now)
                inserted.append(contentsOf: payday.rows)
                undo.append(contentsOf: payday.undo)
            }
        } catch {
            for tx in inserted { context.delete(tx) }
            if let template { context.delete(template) }
            payday.restore()
            throw error
        }

        let money = BankKit.money(receipt.amount, receipt.currencyCode)
        let saved = payday.savedText(receipt.currencyCode)
        var detailZh = receipt.merchant
        var detailEn = receipt.merchant
        if let template {
            detailZh += " · 每月 \(template.anchorDay) 号自动进"
            detailEn += " · in automatically on the \(BankKit.ordinal(template.anchorDay))"
        }
        if !payday.goalNames.isEmpty {
            detailZh += " · 自动存到\(payday.goalNames.joined(separator: "、"))"
            detailEn += " · auto-saved to \(payday.goalNames.joined(separator: ", "))"
        }
        do {
            return try BankKit.commit(kind: .addIncome, actor: actor,
                                      title: (zh: "进账 \(source.zh) +\(money)" + (saved.map { " · 存 \($0)" } ?? ""),
                                              en: "Income: \(source.en) +\(money)" + (saved.map { " · saved \($0)" } ?? "")),
                                      detail: (zh: detailZh, en: detailEn),
                                      written: inserted, undo: undo, entityIDs: template.map { [$0.id] } ?? [],
                                      after: template == nil ? [] : [.billsChanged], context: context)
        } catch {
            payday.restore()
            throw error
        }
    }

    /// 发工资：对每个设了「发工资后自动存」的金库目标存一笔（金额 = 自动存的数，不超过还差的；存满了的、别的币种的跳过），
    /// 记 `StreetSettings.lastPaydayAt`。单独调用时自己记一条回执（`vaultSave`，actor `.auto`）；
    /// BillsEngine / `add` 内部走 `applyPayday`，把这几张并进同一条回执（夹具 52 屏那条「工资 +£3,200 · 存 £300」）。
    /// 返回存进去的那几张小票。
    @discardableResult
    static func paydayArrived(_ tx: Transaction, context: ModelContext, actor: ChangeActor = .auto,
                              now: Date = StreetClock.now()) throws -> [Transaction] {
        let payday = try applyPayday(tx, context: context, now: now)
        guard !payday.rows.isEmpty else { return [] }
        let saved = payday.savedText(tx.currencyCode) ?? ""
        do {
            try BankKit.commit(kind: .vaultSave, actor: actor,
                               title: (zh: "发工资后自动存 \(saved)", en: "Auto-saved \(saved) after payday"),
                               detail: (zh: "金库 · \(payday.goalNames.joined(separator: "、"))",
                                        en: "Vault · \(payday.goalNames.joined(separator: ", "))"),
                               written: payday.rows, undo: payday.undo, context: context)
        } catch {
            payday.restore()
            throw error
        }
        return payday.rows
    }

    /// 发工资后自动存的结果（内部：插了哪几张、撤销载荷、哪些目标因此存满）。
    struct PaydayResult {
        var rows: [Transaction] = []
        var undo: [UndoOp] = []
        var goalNames: [String] = []
        /// 失败时把存满标记复原用。
        var goalsBefore: [(VaultGoal, VaultGoalSnapshot)] = []

        /// 「£300.00」：这一趟一共存了多少（同一币种）；一张都没存为 nil。
        func savedText(_ code: String) -> String? {
            guard !rows.isEmpty else { return nil }
            return BankKit.money(BankKit.sum(rows.map(\.amount), code), code)
        }

        /// 出错时复原（插进去的小票由调用方删）。
        func restore() {
            for (goal, snapshot) in goalsBefore { snapshot.apply(to: goal) }
        }
    }

    /// 发工资后自动存（只插、不记回执）。记 `lastPaydayAt`（只往后挪）。
    static func applyPayday(_ tx: Transaction, context: ModelContext, now: Date) throws -> PaydayResult {
        var result = PaydayResult()
        let code = tx.currencyCode
        do {
            for goal in VaultEngine.goals(context: context)
            where goal.completedAt == nil && goal.currencyCode.uppercased() == code.uppercased() {
                guard let auto = goal.autoSaveAmount, BankKit.minor(auto, code) > 0 else { continue }
                let haveMinor = BankKit.minor(VaultEngine.have(goal, context: context), code)
                let leftMinor = BankKit.minor(goal.target, code) - haveMinor
                guard leftMinor > 0 else { continue }
                let saveMinor = min(BankKit.minor(auto, code), leftMinor)
                let snapshot = VaultGoalSnapshot(goal)
                // 时刻排在工资那张之后一分钟（夹具 08:00 工资 → 08:01 自动存），列表里先进后存。
                let row = try VaultEngine.insertDeposit(goal: goal, amount: BankKit.fromMinor(saveMinor, code),
                                                        date: tx.date.addingTimeInterval(60),
                                                        source: ReceiptSource.autoSave, note: nil,
                                                        context: context, now: now)
                result.rows.append(row)
                result.undo.append(.deleteTransaction(id: row.id))
                result.goalNames.append(goal.name)
                if saveMinor >= leftMinor {
                    result.goalsBefore.append((goal, snapshot))
                    goal.completedAt = now
                    result.undo.append(.patchVaultGoal(before: snapshot))
                }
            }
        } catch {
            for row in result.rows { context.delete(row) }
            result.restore()
            throw error
        }
        let last = StreetSettings.lastPaydayAt ?? .distantPast
        if tx.date > last { StreetSettings.lastPaydayAt = tx.date }
        return result
    }

    // MARK: - 读

    /// 42 屏「本月进账 £3,404」：本期（账期）这个币种的进账和（正数）。
    static func monthIncome(currency: String, context: ModelContext, now: Date = StreetClock.now(),
                            billingDay: Int = StreetSettings.billingDay) -> Double {
        total(rows(currency: currency, in: BankKit.periodRange(containing: now, billingDay: billingDay),
                   context: context), currency: currency)
    }

    /// 42 屏「上月 £3,204」：上一期的进账和（正数）。
    static func previousMonthIncome(currency: String, context: ModelContext, now: Date = StreetClock.now(),
                                    billingDay: Int = StreetSettings.billingDay) -> Double {
        let this = BankKit.periodRange(containing: now, billingDay: billingDay)
        let previous = BankKit.periodRange(containing: this.lowerBound.addingTimeInterval(-1), billingDay: billingDay)
        return total(rows(currency: currency, in: previous, context: context), currency: currency)
    }

    /// 42 屏「本月进账 · 3 张」：本期这个币种的进账小票，新 → 旧。
    static func rows(currency: String, context: ModelContext, now: Date = StreetClock.now(),
                     billingDay: Int = StreetSettings.billingDay) -> [Transaction] {
        rows(currency: currency, in: BankKit.periodRange(containing: now, billingDay: billingDay), context: context)
    }

    /// 某个区间里这个币种的进账小票，新 → 旧。
    static func rows(currency: String, in range: Range<Date>, context: ModelContext) -> [Transaction] {
        let raw: String? = LedgerEntryKind.income.rawValue
        let lower = range.lowerBound, upper = range.upperBound
        let descriptor = FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.entryKind == raw && $0.date >= lower && $0.date < upper },
            sortBy: [SortDescriptor(\.date, order: .reverse)])
        let code = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return ((try? context.fetch(descriptor)) ?? []).filter { $0.currencyCode == code }
    }

    /// 固定进账模板（27「固定进账」/ 42「工资 20 号 · 自动」），按下一张。
    static func fixedIncome(context: ModelContext) -> [RecurringTemplate] {
        BillsEngine.all(context: context).filter(BillsEngine.isIncome)
    }

    /// 同一来源、同一天（`anchorDay`）、在跑的那条固定进账（有就是「撞上」；停掉的不拦）。
    /// 掌柜加固定进账（W11，`AssistantFixedIncome.duplicate`）和 28「加一条」的进账档共用这一个判据 ——
    /// 再加一条就每月进两次、自动存两次。
    static func runningFixedIncome(source: IncomeSource, day: Int, context: ModelContext) -> RecurringTemplate? {
        fixedIncome(context: context).first {
            $0.isActive && $0.categoryName == source.rawValue && $0.anchorDay == day
        }
    }

    /// 下一次发工资（在跑的工资模板里最近那一张；没有工资模板就看任何在跑的固定进账）——42「下一张 12.20」、43「下次 12.20」。
    static func nextPayday(context: ModelContext) -> Date? {
        let fixed = fixedIncome(context: context).filter(\.isActive)
        return (fixed.first { $0.categoryName == IncomeSource.salary.rawValue } ?? fixed.first)?.nextDueDate
    }

    /// 一串进账行的合计（正数）：进账行是负数，取负后在最小单位上求和（万一有被改成正数的行，它会把合计往下拉，
    /// 而不是被 abs 吞掉）。42 屏「本月进账」「上月」就是它；掌柜按来源、按任意时段分开算也用它（行由 `rows(currency:in:)` 取）。
    /// ⚠️ 调用方保证 `rows` 都是 `currency` 这个币种（不跨币种求和）。
    static func total(_ rows: [Transaction], currency: String) -> Double {
        let code = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return BankKit.sum(rows.map { -$0.amount }, code)
    }
}
