//
//  MonthStatement.swift
//  finance · v7 数据层（P0-C1，契约 §1.3）
//
//  月结单：一期 × 一个币种一张。打出来就不再动（改结账日、改小票都不回写已打的月结单 —— UI-SPEC §3.15）。
//

import Foundation
import SwiftData

@Model
final class MonthStatement {
    var id: UUID
    /// `PeriodEngine.key(for:)`：自然月 "2026-10"，结账日 20 号 "2026-10-20"。
    var periodKey: String
    var currencyCode: String
    var periodStart: Date
    /// 开区间右端。
    var periodEnd: Date
    var generatedAt: Date
    var total: Double
    var receiptCount: Int
    var closedDays: Int
    var daysInPeriod: Int
    /// `[{"count":9,"shop":"Coffee","total":42.0}]`，按金额降序；读写走 `lines`。`shop` 存店名（默认店 = 规范名）。
    var linesJSON: String
    var powerAmount: Double?
    /// 每一天都收摊了。
    var isFull: Bool
    /// 设了电力且守住。
    var isHeld: Bool
    /// 金库目标这期存到了。
    var isSaved: Bool
    /// 掌柜末尾一句（模型写，过禁用词）。
    var remark: String?

    init(id: UUID = UUID(),
         periodKey: String,
         currencyCode: String,
         periodStart: Date,
         periodEnd: Date,
         generatedAt: Date = StreetClock.now(),
         total: Double = 0,
         receiptCount: Int = 0,
         closedDays: Int = 0,
         daysInPeriod: Int = 0,
         lines: [MonthStatement.Line] = [],
         powerAmount: Double? = nil,
         isFull: Bool = false,
         isHeld: Bool = false,
         isSaved: Bool = false,
         remark: String? = nil) {
        self.id = id
        self.periodKey = periodKey
        self.currencyCode = currencyCode
        self.periodStart = periodStart
        self.periodEnd = periodEnd
        self.generatedAt = generatedAt
        self.total = total
        self.receiptCount = receiptCount
        self.closedDays = closedDays
        self.daysInPeriod = daysInPeriod
        self.linesJSON = V7JSON.encode(MonthStatement.Line.sorted(lines))
        self.powerAmount = powerAmount
        self.isFull = isFull
        self.isHeld = isHeld
        self.isSaved = isSaved
        self.remark = remark
    }
}

extension MonthStatement {
    /// 月结单上一家店的一行（`linesJSON` 的元素）。
    struct Line: Codable, Hashable, Sendable {
        /// 店名（`TransactionCategory.name`，默认店 = 英文规范名）。显示走 `ShopNaming.displayName(canonical:)`。
        var shop: String
        var count: Int
        var total: Double

        /// 契约口径：按金额降序；同额按店名升序（要一个确定的序）。
        static func sorted(_ lines: [Line]) -> [Line] {
            lines.sorted { $0.total != $1.total ? $0.total > $1.total : $0.shop < $1.shop }
        }
    }

    /// `linesJSON` 的结构化读写（写入时按契约排序）。解不开读成空数组。
    var lines: [Line] {
        get { V7JSON.decode([Line].self, from: linesJSON) ?? [] }
        set { linesJSON = V7JSON.encode(Line.sorted(newValue)) }
    }
}
