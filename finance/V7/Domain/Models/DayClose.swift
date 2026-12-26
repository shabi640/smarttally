//
//  DayClose.swift
//  finance · v7 数据层（P0-C1，契约 §1.3）
//
//  日结单：一天一行（`dayKey` 唯一）。没花钱也收摊（receiptCount 0、totals 空数组）。
//

import Foundation
import SwiftData

/// 一个币种的一格合计（`DayClose.totalsJSON` 的元素）。⚠️ 永不跨币种求和，所以是数组不是一个数。
struct CurrencyTotal: Codable, Hashable, Sendable {
    var currency: String
    var total: Double
}

@Model
final class DayClose {
    var id: UUID
    /// "yyyy-MM-dd"（本地）。唯一：同一天再收一次是 upsert（SwiftData 的唯一约束语义），⛔ 不会多出一行。
    @Attribute(.unique) var dayKey: String
    var closedAt: Date
    /// 第二天才补收（01 屏「11.23 · 昨天没收摊」那条补的）。
    var isLate: Bool
    var receiptCount: Int
    /// `[{"currency":"GBP","total":49.5}]`，读写走 `totals`。
    var totalsJSON: String
    /// 收摊时电力剩多少（设了电力才有）。
    var powerLeft: Double?
    var sealAwardID: UUID?

    init(id: UUID = UUID(),
         dayKey: String,
         closedAt: Date = StreetClock.now(),
         isLate: Bool = false,
         receiptCount: Int = 0,
         totals: [CurrencyTotal] = [],
         powerLeft: Double? = nil,
         sealAwardID: UUID? = nil) {
        self.id = id
        self.dayKey = dayKey
        self.closedAt = closedAt
        self.isLate = isLate
        self.receiptCount = receiptCount
        self.totalsJSON = V7JSON.encode(totals)
        self.powerLeft = powerLeft
        self.sealAwardID = sealAwardID
    }
}

extension DayClose {
    /// `totalsJSON` 的结构化读写。解不开读成空数组。
    var totals: [CurrencyTotal] {
        get { V7JSON.decode([CurrencyTotal].self, from: totalsJSON) ?? [] }
        set { totalsJSON = V7JSON.encode(newValue) }
    }
}
