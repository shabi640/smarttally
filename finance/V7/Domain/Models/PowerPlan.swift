//
//  PowerPlan.swift
//  finance · v7 数据层（P0-C1，契约 §1.3）
//
//  本月电力：一期一条，主币种。「不要电力」= 打 `removedAt`，⛔ 不物理删（撤销要能回来）。
//  没有这一期的行（或已打标）= 看看派。
//

import Foundation
import SwiftData

@Model
final class PowerPlan {
    var id: UUID
    /// `PeriodEngine.key(for:)` 的格式。
    var periodKey: String
    var currencyCode: String
    var amount: Double
    var setAt: Date
    /// "me" | "keeper"。
    var setBy: String
    var removedAt: Date?

    init(id: UUID = UUID(),
         periodKey: String,
         currencyCode: String,
         amount: Double,
         setAt: Date = StreetClock.now(),
         setBy: String = PowerPlan.setByMe,
         removedAt: Date? = nil) {
        self.id = id
        self.periodKey = periodKey
        self.currencyCode = currencyCode
        self.amount = amount
        self.setAt = setAt
        self.setBy = setBy
        self.removedAt = removedAt
    }
}

extension PowerPlan {
    static let setByMe = "me"
    static let setByKeeper = "keeper"
    var isActive: Bool { removedAt == nil }
}
