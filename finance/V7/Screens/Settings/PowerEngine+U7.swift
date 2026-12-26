//
//  PowerEngine+U7.swift
//  finance · v7 屏幕组 U7（62 结账日之后的电力）
//
//  E1-NOTES ⑤-10：改结账日会换期键（"2026-11" → "2026-11-20"），`PowerEngine.currentPlan` 按新键找不到原来那条，
//  街上就掉回看看派 —— 可 62 屏的单子刚告诉用户「电力 发薪日那天重新满 · 本期剩 £995」。
//  这里在改完结账日之后把「改之前在用的那条」带到新的一期：新键下没有行就照抄一行（金额 / 币种 / 谁设的），
//  有行（含撤掉的）就把它写成同样的金额并去掉撤销标。
//  不另记回执：这是「改结账日」那一条的一部分（`PeriodEngine.setBillingDay` 已记、可撤销）。撤销结账日之后旧期键又是「现在」，
//  旧那条一直没动，街上回到原样；新键下抄出来的那行留着不碍事（再改回 20 号时会被这里重写成当时的金额）。
//  ⚠️ 引擎缺的方法补在屏幕组目录（U-COMMON），写进 U7-NOTES ⑤ 请总控考虑收编进 E2。
//

import Foundation
import SwiftData

extension PowerEngine {

    /// 改结账日之前在用的那条电力（值类型，换期键前先拍下来）。
    struct CarriedPlan: Equatable {
        var amount: Double
        var currencyCode: String
        var setBy: String

        init(amount: Double, currencyCode: String, setBy: String) {
            self.amount = amount; self.currencyCode = currencyCode; self.setBy = setBy
        }

        init(_ plan: PowerPlan) {
            self.init(amount: plan.amount, currencyCode: plan.currencyCode, setBy: plan.setBy)
        }
    }

    /// 改完结账日之后调：`before` = 改之前 `currentPlan` 拍下的那条（看看派传 nil，什么都不做）。
    /// 返回新的一期里在用的那条（没带 = nil）。存不下去就回滚、返回 nil（结账日本身已经改好，不受影响）。
    @MainActor @discardableResult
    static func carryOverAfterBillingDayChange(from before: CarriedPlan?, context: ModelContext,
                                               now: Date = StreetClock.now()) -> PowerPlan? {
        guard let before, before.amount.isFinite, before.amount > 0 else { return nil }
        let key = E2BillingPeriod.period(containing: now).key
        if let active = plan(periodKey: key, context: context),
           abs(active.amount - before.amount) < 0.005, active.currencyCode == before.currencyCode {
            return active                                  // 新的一期本来就有同样的一条
        }
        let row: PowerPlan
        if let existing = plans(periodKey: key, context: context).first {
            row = existing
            row.amount = before.amount
            row.currencyCode = before.currencyCode
            row.setBy = before.setBy
            row.setAt = now
            row.removedAt = nil
        } else {
            row = PowerPlan(periodKey: key, currencyCode: before.currencyCode, amount: before.amount,
                            setAt: now, setBy: before.setBy)
            context.insert(row)
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            return nil
        }
        StreetEvents.post(.powerChanged, context: context)
        return row
    }
}
