//
//  VaultEngine+RowEdit.swift
//  finance · v7 · 第四轮 W11（RULINGS H3-92、H5-108 ③）：改 / 删一笔金库存取时目标那一头的规矩
//
//  小票页（14）的 60 改金额 / 47 删除、掌柜的 `propose_receipt_edit`、掌柜引擎「刚才那笔改成 X / 删了」都走
//  `ReceiptWriter.editAmount / delete`；碰到存取行（`savingsDeposit`）先问这里、写完再让这里把「存到了」对上。两条路一个函数。
//  · 不许写出「目标里的钱是负数」：改完这个目标的存取净和 < 0 ⇒ `Refusal.insufficientFunds`（同 44 取钱的拒法），一个字节不写。
//  · 用户裁定 ③ A：改小 / 删掉一笔**存钱**之后不够数了 ⇒ 摘掉「存到了」（`completedAt = nil`），接着存，发工资后的自动存也跟着恢复
//    （`IncomeEngine.applyPayday` 只跳过存到了的目标）。取钱那一档照 44 的口径：取了不摘（`VaultEngine.withdraw`）。
//    改完够数了、原来没盖 ⇒ 盖上（同 `save` / `editGoal` 的「存满 → completedAt」）。已经打出来的月结单上的章不动（月结单打出来就不回写）。
//  · 目标删掉了的存取行（`vaultGoalID` 对不上在用的目标）：照样不许让那个目标 id 的净和变负；没有「存到了」可对。
//

import Foundation
import SwiftData

extension VaultEngine {

    /// 一笔存取改 / 删之后，它的目标变成什么样（卡上「日本机票 £800 → £700 / £1,200」那一行用）。
    struct RowEffect: Equatable {
        let goalID: UUID
        /// 目标还在 = 它的名字；删掉了 = nil。
        let goalName: String?
        let currency: String
        let target: Double?
        let haveBefore: Double
        let haveAfter: Double
        let completedBefore: Bool
        let completedAfter: Bool

        /// ③ A：原来存到了、改完不够了 ⇒ 摘掉「存到了」。
        var unmarks: Bool { completedBefore && !completedAfter }
        var marks: Bool { !completedBefore && completedAfter }
    }

    /// 预演：这一笔存取改成 `amount`（正数，符号跟原来的走）/ 删掉（`amount == nil`）之后，它的目标怎么变。目标里的钱变负 ⇒ 抛。
    /// 不是存取行 / 没挂目标 ⇒ nil。纯读。
    @MainActor
    static func rowEffect(_ tx: Transaction, newAmount: Double?, context: ModelContext) throws -> RowEffect? {
        guard tx.kind == .savingsDeposit, let goalID = tx.vaultGoalID else { return nil }
        let goal = goal(id: goalID, context: context)
        let code = goal?.currencyCode ?? IOUEngine.code(tx.currencyCode)
        let rows = deposits(goalID: goalID, context: context)
        let beforeMinor = rows.reduce(0.0) { $0 + BankKit.minor($1.amount, code) }
        let oldMinor = BankKit.minor(tx.amount, code)
        let newMinor: Double = newAmount.map { (tx.amount < 0 ? -1 : 1) * abs(BankKit.minor($0, code)) } ?? 0
        let afterMinor = beforeMinor - oldMinor + newMinor
        guard afterMinor >= 0 else { throw Refusal.insufficientFunds }
        let targetMinor = goal.map { BankKit.minor($0.target, code) }
        let completedBefore = goal?.completedAt != nil
        var completedAfter = completedBefore
        if let targetMinor {
            let reducesSaving = tx.amount > 0 && newMinor < oldMinor      // 改小 / 删掉的是一笔存钱
            if completedBefore, reducesSaving, afterMinor < targetMinor { completedAfter = false }
            if !completedBefore, afterMinor >= targetMinor { completedAfter = true }
        }
        return RowEffect(goalID: goalID, goalName: goal?.name, currency: code, target: goal?.target,
                         haveBefore: BankKit.fromMinor(beforeMinor, code), haveAfter: BankKit.fromMinor(afterMinor, code),
                         completedBefore: completedBefore, completedAfter: completedAfter)
    }

    /// 写完之后调（还没 save）：照预演的结论盖 / 摘「存到了」。改了 ⇒ 返回目标和改之前的样子（调用方记进同一条回执的撤销载荷）。
    @MainActor
    static func realign(_ effect: RowEffect?, context: ModelContext, now: Date) -> (goal: VaultGoal, before: VaultGoalSnapshot)? {
        guard let effect, effect.completedBefore != effect.completedAfter,
              let goal = goal(id: effect.goalID, context: context) else { return nil }
        let before = VaultGoalSnapshot(goal)
        goal.completedAt = effect.completedAfter ? now : nil
        return (goal, before)
    }
}
