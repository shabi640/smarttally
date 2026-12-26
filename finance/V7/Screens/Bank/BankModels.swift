//
//  BankModels.swift
//  finance · v7 屏幕组 U8 钱庄 —— 从引擎读数、拼成每个柜台要画的东西（只读，不写库）
//
//  数据全部来自 E3 的引擎（`IOUEngine` / `IncomeEngine` / `VaultEngine` / `BillsEngine`）与 E2 的 `PowerEngine`
//  （契约 §5.2 / §5.3）；文案交给 `BankCopy`。⛔ 不跨币种求和：主币种一块黑块；单子按币种各打一张（主币种在前）。
//

import Foundation
import SwiftData

/// 点一行去哪：37 一张欠条 / 48 报销到账（本页弹层）、14 一张小票、28 改一条固定账单。
enum BankRowTarget: Hashable {
    case iou(UUID)
    case claim(UUID)
    case receipt(UUID)
    case bill(UUID)
}

/// 一张小票（同一币种的一组行 + 合计）。
struct BankReceiptGroup: Identifiable {
    var id: String
    var head: String?
    var headR: String?
    var rows: [STReceiptRowModel]
    var total: (String, String)
    var stamp: String?
    /// 行 id → 点了去哪。
    var targets: [String: BankRowTarget]
}

// MARK: - 20 借还

struct BankIOUsModel {
    var block: BankCopy.Block
    var owed: [BankReceiptGroup]
    var owe: [BankReceiptGroup]
    var received: [BankReceiptGroup]
    var owedCount: Int
    var oweCount: Int
    var receivedCount: Int

    @MainActor
    static func make(context: ModelContext, now: Date = StreetClock.now(),
                     home: String = StreetSettings.homeCurrency, lang: String = AppLanguage.current) -> BankIOUsModel {
        let owedRows = IOUEngine.owedToMe(context: context)
        let oweRows = IOUEngine.iOwe(context: context)
        let receivedRows = IOUEngine.receivedThisMonth(context: context, now: now)
        let summary = IOUEngine.summary(currency: home, context: context, now: now)
        return BankIOUsModel(
            block: BankCopy.iouBlock(summary, lang: lang),
            owed: groups(owedRows, home: home, totalLabel: "OWED TO ME", signed: false, stamp: nil,
                         row: { openRow($0, lang: lang) }),
            owe: groups(oweRows, home: home, totalLabel: "I OWE", signed: false, stamp: nil,
                        row: { openRow($0, lang: lang) }),
            received: groups(receivedRows, home: home, totalLabel: "RECEIVED", signed: true,
                             stamp: L("已 记", "LOGGED", lang),
                             row: { receivedRow($0, lang: lang) }),
            owedCount: owedRows.count, oweCount: oweRows.count, receivedCount: receivedRows.count)
    }

    /// 别人欠我 / 我欠别人的一行：金额 = 还剩多少；点了 → 37（报销 → 48）。
    static func openRow(_ r: IOURow, lang: String) -> (STReceiptRowModel, BankRowTarget) {
        let model = STReceiptRowModel(id: r.id.uuidString, tm: BankDates.md(r.date), n: r.who,
                                      s: BankCopy.openRowSub(r, lang: lang),
                                      amount: BankMoney.bare(r.amount, r.currency),
                                      tag: BankCopy.kindTag(r.kind, lang: lang))
        return (model, r.kind == .claim ? .claim(r.iouID) : .iou(r.iouID))
    }

    /// 收回来的一行（还款那张小票）：绿色 +；点了 → 14 那张小票。
    static func receivedRow(_ r: IOURow, lang: String) -> (STReceiptRowModel, BankRowTarget) {
        let date = r.repayments.first?.date ?? r.date
        let model = STReceiptRowModel(id: r.id.uuidString, tm: BankDates.md(date), n: r.who,
                                      s: BankCopy.receivedRowSub(r, lang: lang),
                                      amount: BankMoney.bare(r.amount, r.currency), kind: .income,
                                      tag: BankCopy.kindTag(r.kind, lang: lang))
        return (model, .receipt(r.id))
    }

    /// 按币种分张（主币种在前，其余按代码排），每张一个合计。
    static func groups(_ rows: [IOURow], home: String, totalLabel: String, signed: Bool, stamp: String?,
                       row: (IOURow) -> (STReceiptRowModel, BankRowTarget)) -> [BankReceiptGroup] {
        let homeCode = IOUEngine.code(home)
        let codes = Array(Set(rows.map(\.currency))).sorted { a, b in
            if a == homeCode { return true }
            if b == homeCode { return false }
            return a < b
        }
        return codes.map { code in
            let mine = rows.filter { $0.currency == code }
            var targets: [String: BankRowTarget] = [:]
            let models = mine.map { r -> STReceiptRowModel in
                let (m, t) = row(r)
                targets[m.id] = t
                return m
            }
            let sum = BankKit.sum(mine.map(\.amount), code)
            return BankReceiptGroup(id: code, head: nil, headR: nil, rows: models,
                                    total: (totalLabel, signed ? BankMoney.signedExact(sum, code) : BankMoney.exact(sum, code)),
                                    stamp: stamp, targets: targets)
        }
    }

    /// 37 屏欠条编号：全部欠条按日子排（旧 → 新）的第几张；找不到 = 0。
    @MainActor
    static func number(of iouID: UUID, context: ModelContext) -> Int {
        let entries = IOUEngine.ledger(context: context).entries
        return (entries.firstIndex { $0.origin.id == iouID } ?? -1) + 1
    }
}

// MARK: - 42 进账

struct BankIncomeModel {
    var block: BankCopy.Block
    var receipt: BankReceiptGroup?
    var count: Int
    /// 掌柜那句（发工资那天才说：本期有工资进账、且掌柜算得出建议）。
    var keeper: (text: String, bold: [String])?

    @MainActor
    static func make(context: ModelContext, now: Date = StreetClock.now(),
                     home: String = StreetSettings.homeCurrency, lang: String = AppLanguage.current) -> BankIncomeModel {
        let rows = IncomeEngine.rows(currency: home, context: context, now: now)
        var bySource: [IncomeSource: Int] = [:]
        for r in rows { bySource[IncomeSource(rawValue: r.category) ?? .otherIncome, default: 0] += 1 }

        let fixed = IncomeEngine.fixedIncome(context: context).filter(\.isActive)
        let salaryTemplate = fixed.first { $0.categoryName == IncomeSource.salary.rawValue } ?? fixed.first
        let facts = BankCopy.IncomeFacts(
            currency: home,
            total: IncomeEngine.monthIncome(currency: home, context: context, now: now),
            previousTotal: IncomeEngine.previousMonthIncome(currency: home, context: context, now: now),
            countBySource: bySource,
            fixedSource: salaryTemplate.flatMap { $0.categoryName.flatMap(IncomeSource.init(rawValue:)) },
            fixedDay: salaryTemplate.map(anchorDay),
            fixedAskFirst: salaryTemplate?.askFirst ?? false,
            fixedNext: salaryTemplate?.nextDueDate)

        let paydayThisPeriod = rows.contains(where: IncomeEngine.isSalary)
        let keeper: (text: String, bold: [String])? = paydayThisPeriod
            ? suggestion(context: context, now: now, home: home).map { BankCopy.suggestionLine($0, lang: lang) }
            : nil

        var receipt: BankReceiptGroup?
        if !rows.isEmpty {
            var targets: [String: BankRowTarget] = [:]
            let models = rows.map { tx -> STReceiptRowModel in
                let source = IncomeSource(rawValue: tx.category)
                let auto = BankKit.isBillSource(tx.source)
                let template = auto ? fixed.first(where: { matches($0, tx) }) ?? IncomeEngine.fixedIncome(context: context).first(where: { matches($0, tx) }) : nil
                let day = template.map(anchorDay) ?? (auto ? StreetClock.calendar.component(.day, from: tx.date) : nil)
                let copy = BankCopy.incomeRow(source: source, merchant: tx.merchant, note: tx.note, auto: auto, day: day,
                                              suggested: keeper != nil, lang: lang)
                let id = tx.id.uuidString
                targets[id] = template.map { .bill($0.id) } ?? .receipt(tx.id)
                return STReceiptRowModel(id: id, tm: BankDates.md(tx.date), n: copy.n, s: copy.s,
                                         amount: BankMoney.bare(tx.amount, tx.currencyCode), kind: .income, tag: copy.tag)
            }
            receipt = BankReceiptGroup(id: home,
                                       head: BankCopy.incomeHead(periodKey: BankKit.periodKey(for: now), lang: lang),
                                       headR: BankCopy.incomeNumber(incomeOrdinal(of: rows.first, context: context)),
                                       rows: models,
                                       total: ("TOTAL", BankMoney.signedExact(facts.total, home)),
                                       stamp: L("已 记", "LOGGED", lang), targets: targets)
        }
        return BankIncomeModel(block: BankCopy.incomeBlock(facts, lang: lang), receipt: receipt, count: rows.count, keeper: keeper)
    }

    /// 每月几号：存了锚日用锚日（31 = 月底那种也照印 31），没存（0）用下一张的日号。
    static func anchorDay(_ tpl: RecurringTemplate) -> Int {
        tpl.anchorDay > 0 ? tpl.anchorDay : StreetClock.calendar.component(.day, from: tpl.nextDueDate)
    }

    /// 这张进账是不是这条固定进账打出来的（同来源键、同商户）。
    static func matches(_ tpl: RecurringTemplate, _ tx: Transaction) -> Bool {
        tpl.categoryName == tx.category && BankKit.personKey(tpl.merchant) == BankKit.personKey(tx.merchant)
    }

    /// 掌柜那句要的数：`PowerEngine.suggestionBreakdown`（算式工资优先：`basis` / `pay`）+ 本期设没设电力。
    /// E2 有工资行就按工资算、没有才用全部进账 —— 那句话印的数和词跟着它：稿图 42 / 48「工资 3,200 − 固定账单 1,278 − 存 300 − 留点余地」
    /// （10 月的利息 £4 不进算式）；总控 11-09 按门的对照改（原来印全部进账 3,204）。
    @MainActor
    static func suggestion(context: ModelContext, now: Date, home: String) -> BankCopy.SuggestionFacts? {
        guard let s = PowerEngine.suggestionBreakdown(context: context) else { return nil }
        return BankCopy.SuggestionFacts(currency: s.currencyCode, amount: s.amount, income: s.basis,
                                        fixedBills: s.fixedBills, autoSave: s.autoSave, incomeIsAllSalary: s.pay > 0,
                                        plan: PowerEngine.currentPlan(context: context)?.amount)
    }

    /// 进账小票号：全部进账按日子排，`tx` 是第几张。
    @MainActor
    static func incomeOrdinal(of tx: Transaction?, context: ModelContext) -> Int {
        guard let tx else { return 0 }
        let raw: String? = LedgerEntryKind.income.rawValue
        let date = tx.date
        let n = (try? context.fetchCount(FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.entryKind == raw && $0.date <= date }))) ?? 0
        return n
    }
}

// MARK: - 43 金库

struct BankVaultModel {
    var block: BankCopy.Block
    var goals: [(id: UUID, card: BankCopy.GoalCard)]
    var receipt: BankReceiptGroup?
    var rowCount: Int

    @MainActor
    static func make(context: ModelContext, now: Date = StreetClock.now(),
                     home: String = StreetSettings.homeCurrency, lang: String = AppLanguage.current) -> BankVaultModel {
        let goals = VaultEngine.goals(context: context)
        let flow = VaultEngine.monthFlow(currency: home, context: context, now: now)
        let previous = VaultEngine.previousMonthFlow(currency: home, context: context, now: now)
        let facts = BankCopy.VaultFacts(currency: home,
                                        total: VaultEngine.total(currency: home, context: context),
                                        goalCount: goals.count,
                                        savedThisMonth: flow.saved,
                                        autoSave: VaultEngine.autoSaveTotal(currency: home, context: context),
                                        nextPayday: IncomeEngine.nextPayday(context: context),
                                        previousSaved: previous.saved,
                                        previousWithdrawn: previous.withdrawn)
        let cards = goals.map { g in (id: g.id, card: BankCopy.goalCard(goalFacts(g, context: context, now: now), lang: lang)) }

        let rows = VaultEngine.rows(currency: home, context: context, now: now)
        var receipt: BankReceiptGroup?
        if !rows.isEmpty {
            var targets: [String: BankRowTarget] = [:]
            let models = rows.map { tx -> STReceiptRowModel in
                let goal = tx.vaultGoalID.flatMap { id in goals.first { $0.id == id } ?? VaultEngine.goal(id: id, context: context) }
                let copy = BankCopy.vaultRow(goalName: goal?.name ?? tx.merchant, amount: tx.amount, note: tx.note,
                                             autoSave: tx.source == ReceiptSource.autoSave,
                                             autoSaveAmount: goal?.autoSaveAmount, currency: tx.currencyCode, lang: lang)
                let id = tx.id.uuidString
                targets[id] = .receipt(tx.id)
                let amount = (tx.amount < 0 ? "−" : "") + BankMoney.bare(tx.amount, tx.currencyCode)
                return STReceiptRowModel(id: id, tm: BankDates.md(tx.date), n: copy.n, s: copy.s,
                                         amount: amount, kind: tx.amount < 0 ? .out : .income, tag: copy.tag)
            }
            let net = BankKit.sum(rows.map(\.amount), home)
            receipt = BankReceiptGroup(id: home, head: nil, headR: nil, rows: models,
                                       total: (L("本月净存", "NET SAVED", lang), BankMoney.signedExact(net, home)),
                                       stamp: nil, targets: targets)
        }
        return BankVaultModel(block: BankCopy.vaultBlock(facts, lang: lang), goals: cards, receipt: receipt, rowCount: rows.count)
    }

    @MainActor
    static func goalFacts(_ g: VaultGoal, context: ModelContext, now: Date) -> BankCopy.GoalFacts {
        let p = VaultEngine.progress(g, context: context, now: now)
        return BankCopy.GoalFacts(name: g.name, currency: g.currencyCode, target: g.target, have: p.have, left: p.left,
                                  deadline: g.deadline, monthsToGo: p.monthsToGo,
                                  monthlyPace: VaultEngine.monthlyPace(g, context: context, now: now),
                                  catchUp: VaultEngine.catchUp(g, context: context, now: now),
                                  segmentsOn: p.segmentsOn, completed: g.completedAt != nil)
    }
}
