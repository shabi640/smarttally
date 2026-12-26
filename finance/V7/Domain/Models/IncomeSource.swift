//
//  IncomeSource.swift
//  finance · v7 数据层（P0-C1）
//
//  进账行（`entryKind == income`）的「来源」：45 屏「来源 · 工资 / 转账 / 利息 / 卖东西 / 其他」。
//
//  落库口径（夹具按它种，IncomeEngine 可以照用；要换先改这里再改夹具）：
//  · `Transaction.category` = 下面的 rawValue（小写键，⛔ 与店的规范名不撞 —— 进账不是店，也不进 `resolve`）；
//  · `Transaction.merchant` = 谁给的（公司 / 妈妈 / Monzo · 活期）；
//  · `Transaction.note` = 那句话（「生日快乐」）；
//  · 金额为**负**（钱进来，全仓「负数 = 回来的钱」那条约定；屏上印绿色 +）。
//

import Foundation

enum IncomeSource: String, CaseIterable, Codable, Sendable {
    case salary
    case transfer
    case interest
    case sale
    case otherIncome

    var zh: String {
        switch self {
        case .salary: return "工资"
        case .transfer: return "转账"
        case .interest: return "利息"
        case .sale: return "卖东西"
        case .otherIncome: return "其他"
        }
    }

    var en: String {
        switch self {
        case .salary: return "Salary"
        case .transfer: return "Transfer"
        case .interest: return "Interest"
        case .sale: return "Sale"
        case .otherIncome: return "Other"
        }
    }

    func displayName(lang: String = AppLanguage.current) -> String {
        lang.hasPrefix("zh") ? zh : en
    }
}
