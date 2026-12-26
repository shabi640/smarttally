//
//  AssistantWriteToolsReceiptEditBank.swift
//  finance · v7 AI 接口批 · 第四轮 W11（RULINGS H3-92、H5-108）：`propose_receipt_edit` 放开钱庄三档 —— 进账、单条还款、金库存取
//
//  照 14 页能办的办（W11 设计页 §1）：金额 / 日子时间 / 备注 / 贴纸（税、保、线上 —— `StickerEngine.checkCanSet` 同一个判据）、删；
//  来源、谁、挂哪张欠条、存进哪个目标、店、币种都不改（14 页上也没有那几格）。欠条本身、报销、1.0 的储值卡充值照旧 `unsupported`。
//  写入照旧走 `ReceiptWriter.editAmount / editTime / editNote / delete`（14 页同一个函数）—— 欠条 / 目标那一头的规矩在
//  `IOUEngine+RowEdit` / `VaultEngine+RowEdit` 里，两条路一样：比欠的多、目标变负 ⇒ 这里先回 `invalid`（不摆卡）；
//  还清的欠条改小 / 删还款 ⇒ 重新挂回（② A）；改小 / 删存钱后不够数 ⇒ 摘「存到了」（③ A）；删工资只删工资（④ A，卡上橙线写明）。
//  卡上多印的那几行在登记时算好（`bankEffects`），按「好」时重算一遍、不一样就不写（摆着的时候欠条 / 目标被别处动过）。
//

import Foundation
import SwiftData

/// 钱庄这三档预演出来的连带（卡上印的那几行就是它；按「好」时重算比对）。
struct AssistantReceiptBankEffects: Equatable {
    var repayment: [IOUEngine.RowEffect] = []
    var vault: VaultEngine.RowEffect?
}

extension AssistantReceiptEditPlan {
    typealias BC = AssistantWriteToolsReceiptCopy

    /// `propose_receipt_edit` 收的钱庄行：进账、单条还款、金库存取。
    static func isEditableBankRow(_ tx: Transaction) -> Bool {
        switch tx.kind {
        case .income?, .loanRepay?, .savingsDeposit?: return true
        default: return false
        }
    }

    /// 收不了的钱庄行回什么：储值卡充值一句新的，其余（欠条本身、报销）照 FX-B 原话指路。
    static func bankRowRefusal(_ tx: Transaction, lang: String) -> AssistantToolError {
        if tx.kind == .topUp { return AssistantToolError(.unsupported, BC.topUpRowUnsupported(lang)) }
        return AssistantToolError(.unsupported, BC.bankRowUnsupported(SearchEngine.kind(of: tx), lang))
    }

    /// 存取行挂的那个目标的名字（目标删了 = nil）。
    static func goalName(_ tx: Transaction, context: ModelContext) -> String? {
        tx.vaultGoalID.flatMap { VaultEngine.goal(id: $0, context: context)?.name }
    }

    // MARK: 校验（登记前）

    /// 改 / 删这一行之后欠条 / 目标那一头会怎样；会弄坏账的 ⇒ `invalid`（同 14 页那一下的拒法），不摆卡。
    static func bankEffects(_ tx: Transaction, amount: Double?, date: Date?, delete: Bool,
                            context: ModelContext, lang: String) throws -> AssistantReceiptBankEffects {
        var out = AssistantReceiptBankEffects()
        let change: IOUEngine.RowChange? = delete ? .delete : (amount.map { .amount($0) } ?? date.map { .date($0) })
        if tx.kind == .loanRepay, let change {
            do {
                out.repayment = try IOUEngine.repaymentEffects(tx, change: change, context: context)
            } catch {
                let c = tx.currencyCode
                guard let most = IOUEngine.repaymentMax(tx, context: context), let amount else {
                    throw AssistantReceiptInput.invalid(BC.repaymentOverPlain(lang))
                }
                throw AssistantReceiptInput.invalid(BC.repaymentOver(who: tx.merchant, most: STMoney.exact(most, c),
                                                                     asked: STMoney.exact(amount, c), lang))
            }
        }
        if tx.kind == .savingsDeposit, delete || amount != nil {
            do {
                out.vault = try VaultEngine.rowEffect(tx, newAmount: delete ? nil : amount, context: context)
            } catch {
                let c = tx.currencyCode
                let rows = tx.vaultGoalID.map { VaultEngine.deposits(goalID: $0, context: context) } ?? []
                let afterMinor = rows.reduce(0.0) { $0 + BankKit.minor($1.amount, c) } - BankKit.minor(tx.amount, c)
                    + (delete ? 0 : (tx.amount < 0 ? -1 : 1) * BankKit.minor(amount ?? 0, c))
                let after = BankKit.fromMinor(afterMinor, c)
                throw AssistantReceiptInput.invalid(BC.vaultBelowZero(goal: goalName(tx, context: context) ?? tx.merchant,
                                                                      after: (after < 0 ? "−" : "") + STMoney.exact(abs(after), c), lang))
            }
        }
        return out
    }

    // MARK: 卡上的行

    /// 本期（账期，同钱庄柜台的口径）里吗。
    static func inBankPeriod(_ date: Date, now: Date) -> Bool {
        BankKit.periodRange(containing: now, billingDay: StreetSettings.billingDay).contains(date)
    }

    /// 改金额时紧跟金额那一行之后的钱庄行：欠条 / 目标 → 柜台的合计（这一笔在本期才印）。`delta` = 改完减改前（正数口径）。
    static func bankAmountLines(_ tx: Transaction, effects: AssistantReceiptBankEffects, newAmount: Double,
                                ctx: AssistantToolContext) -> [KeeperCardLine] {
        let lang = ctx.lang
        let c = tx.currencyCode
        let context = ctx.modelContext
        let delta = newAmount - abs(tx.amount)
        var out = effects.repayment.prefix(3).map { KeeperCardLine(BC.iouLabel(lang), BC.iouLine($0, lang)) }
        if let v = effects.vault { let g = BC.goalLine(v, lang); out.append(KeeperCardLine(g.k, g.v)) }
        let inPeriod = inBankPeriod(tx.date, now: ctx.now)
        switch tx.kind {
        case .income? where inPeriod:
            let month = IncomeEngine.monthIncome(currency: c, context: context, now: ctx.now)
            out.append(KeeperCardLine(BC.incomeMonthLabel(lang), BC.totalChange(STMoney.exact(month, c), STMoney.exact(month + delta, c),
                                                                                  count: nil, lang)))
        case .loanRepay? where inPeriod:
            let s = IOUEngine.summary(currency: c, context: context, now: ctx.now)
            let moneyIn = tx.amount < 0
            let now = moneyIn ? s.received : s.repaid
            out.append(KeeperCardLine(moneyIn ? BC.receivedMonthLabel(lang) : BC.repaidMonthLabel(lang),
                                      BC.totalChange(STMoney.exact(now, c), STMoney.exact(now + delta, c), count: nil, lang)))
        case .savingsDeposit?:
            let total = VaultEngine.total(currency: c, context: context)
            let signed = tx.amount < 0 ? -delta : delta
            out.append(KeeperCardLine(BC.vaultTotalLabel(lang), BC.totalChange(STMoney.whole(total, c), STMoney.whole(total + signed, c),
                                                                                 count: nil, lang)))
            if inPeriod {
                let flow = VaultEngine.monthFlow(currency: c, context: context, now: ctx.now)
                let now = tx.amount < 0 ? flow.withdrawn : flow.saved
                out.append(KeeperCardLine(tx.amount < 0 ? BC.takenMonthLabel(lang) : BC.savedMonthLabel(lang),
                                          BC.totalChange(STMoney.whole(now, c), STMoney.whole(now + delta, c), count: nil, lang)))
            }
        default:
            break
        }
        return out
    }

    /// 删的时候印在章那一行前面的钱庄行（同上，删 = 这一笔整笔拿掉）。
    static func bankDeleteLines(_ tx: Transaction, effects: AssistantReceiptBankEffects, ctx: AssistantToolContext) -> [KeeperCardLine] {
        let lang = ctx.lang
        let c = tx.currencyCode
        let context = ctx.modelContext
        let amount = abs(tx.amount)
        var out = effects.repayment.prefix(3).map { KeeperCardLine(BC.iouLabel(lang), BC.iouLine($0, lang)) }
        if let v = effects.vault { let g = BC.goalLine(v, lang); out.append(KeeperCardLine(g.k, g.v)) }
        let inPeriod = inBankPeriod(tx.date, now: ctx.now)
        switch tx.kind {
        case .income?:
            if inPeriod {
                let rows = IncomeEngine.rows(currency: c, context: context, now: ctx.now)
                let month = IncomeEngine.monthIncome(currency: c, context: context, now: ctx.now)
                out.append(KeeperCardLine(BC.incomeMonthLabel(lang), BC.totalChange(STMoney.exact(month, c), STMoney.exact(month - amount, c),
                                                                                      count: max(0, rows.count - 1), lang)))
            }
            if let next = fixedIncomeNext(tx, context: context) {
                out.append(KeeperCardLine(BC.fixedIncomeLabel(lang), BC.fixedIncomeStays(next: next, lang)))
            }
        case .loanRepay? where inPeriod:
            let s = IOUEngine.summary(currency: c, context: context, now: ctx.now)
            let moneyIn = tx.amount < 0
            let now = moneyIn ? s.received : s.repaid
            out.append(KeeperCardLine(moneyIn ? BC.receivedMonthLabel(lang) : BC.repaidMonthLabel(lang),
                                      BC.totalChange(STMoney.exact(now, c), STMoney.exact(max(0, now - amount), c), count: nil, lang)))
        case .savingsDeposit?:
            let total = VaultEngine.total(currency: c, context: context)
            out.append(KeeperCardLine(BC.vaultTotalLabel(lang), BC.totalChange(STMoney.whole(total, c), STMoney.whole(total - tx.amount, c),
                                                                                 count: nil, lang)))
            if inPeriod {
                let flow = VaultEngine.monthFlow(currency: c, context: context, now: ctx.now)
                let now = tx.amount < 0 ? flow.withdrawn : flow.saved
                out.append(KeeperCardLine(tx.amount < 0 ? BC.takenMonthLabel(lang) : BC.savedMonthLabel(lang),
                                          BC.totalChange(STMoney.whole(now, c), STMoney.whole(max(0, now - amount), c), count: nil, lang)))
            }
        default:
            break
        }
        return out
    }

    /// 橙线（一张卡只印一条，按要紧的先）：欠条重新挂回 → 目标摘「存到了」→ 工资的自动存 → 固定进账那一张 → 自动存的那一张 → 分在几张欠条上。
    static func bankWarn(_ tx: Transaction, effects: AssistantReceiptBankEffects, delete: Bool, amountChanged: Bool,
                         context: ModelContext, lang: String) -> String? {
        if let e = effects.repayment.first(where: \.reopens) { return BC.iouReopens(e, delete: delete, lang) }
        if let v = effects.vault, v.unmarks { return BC.goalUnmarked(v, lang) }
        if tx.kind == .income {
            let saves = autoSaves(of: tx, context: context)
            if !saves.isEmpty, delete || amountChanged {
                let c = tx.currencyCode
                let saved = STMoney.exact(BankKit.sum(saves.map(\.amount), c), c)
                let goals = saves.map { goalName($0, context: context) ?? $0.merchant }.joined(separator: L("、", ", ", lang))
                return delete ? BC.salaryDeleteKeepsAutoSave(saved, goals: goals, count: saves.count, lang) : BC.salaryEditKeepsAutoSave(saved, goals: goals, lang)
            }
            if !delete, amountChanged, tx.billID != nil { return BC.fixedIncomeOnlyThisOne(lang) }
        }
        if tx.kind == .savingsDeposit, !delete, amountChanged, tx.source == ReceiptSource.autoSave { return BC.autoSaveRowOnlyThisOne(lang) }
        if effects.repayment.count > 1 { return BC.iouSplitAcross(effects.repayment.count, lang) }
        return nil
    }

    /// 工资那一笔当时顺带自动存的那几张（`IncomeEngine.applyPayday` 记在工资之后一分钟、来源 `autoSave`、同币种）。
    static func autoSaves(of tx: Transaction, context: ModelContext) -> [Transaction] {
        guard IncomeEngine.isSalary(tx) else { return [] }
        let at = tx.date.addingTimeInterval(60)
        // 同一刻写下的几张，按目标在金库里的次序排（橙线里点名的次序固定，同 43 的目标卡）。
        let order = VaultEngine.goals(context: context).map(\.id)
        return VaultEngine.allDeposits(currency: tx.currencyCode, context: context).filter {
            $0.source == ReceiptSource.autoSave && abs($0.date.timeIntervalSince(at)) < 1 && $0.amount > 0
        }.sorted { a, b in
            (a.vaultGoalID.flatMap { order.firstIndex(of: $0) } ?? Int.max) < (b.vaultGoalID.flatMap { order.firstIndex(of: $0) } ?? Int.max)
        }
    }

    /// 固定进账打出来的那一张：那条固定进账的下一张（「12.20」）；不是 = nil。
    static func fixedIncomeNext(_ tx: Transaction, context: ModelContext) -> String? {
        guard let id = tx.billID, let bill = BillsEngine.bill(id: id, context: context), bill.isActive else { return nil }
        return BillsEngine.dayText(bill.nextDueDate)
    }

    /// 印出那一张（75 删除卡上那一行）：照钱庄页的画法 —— 进账 / 收回来的是绿 +，存是绿 +，取是「−」（43）。
    static func bankRow(_ tx: Transaction, now: Date, context: ModelContext, lang: String) -> STReceiptRowModel {
        let sameDay = StreetClock.dayKey(tx.date) == StreetClock.dayKey(now)
        let note = (tx.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let subject = BC.bankSubject(tx, goalName: goalName(tx, context: context), lang)
        let out = tx.kind == .savingsDeposit && tx.amount < 0
        let moneyIn = !out && (tx.amount < 0 || tx.kind == .savingsDeposit)
        let amount = (out ? "−" : "") + STMoney.bare(abs(tx.amount), tx.currencyCode)
        return STReceiptRowModel(id: tx.id.uuidString, tm: sameDay ? STDates.hm(tx.date) : STDates.md(tx.date), n: subject,
                                 s: note.isEmpty ? nil : BC.quoted(note, lang), amount: amount,
                                 kind: out ? .out : (moneyIn ? .income : .normal))
    }
}
