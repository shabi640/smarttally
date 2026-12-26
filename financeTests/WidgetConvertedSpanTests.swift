//
//  WidgetConvertedSpanTests.swift
//  financeTests
//
//  ①（2026-08-31 用户拍板「多币种月也要柱子」）：中号 widget 迷你柱在**折算档的
//  多币种月**改画「近 7 天逐日折算到主币种的净额」—— 口径与账单页日头那串折算合计
//  同源（同一个 `TransactionRowView.rowValue` 逐笔折算 + **逐笔再取一次整** + 桶合计
//  再取整），判据碑在 `WidgetSnapshotWriter.convertedDailySpan`。
//  ⚠️ 「逐笔再取一次整」那一步是桥自己补的：`rowValue` 只对真折算过的行取整，
//     同 target 币的行原样直通 —— 少这一步就与日头差一分（`…LikeDayHeaders` 钉住）。
//
//  这里钉的是那块碑上的三句话，每一句都对应一种真会撒谎的坏法：
//   ① **逐笔先折算取整再进桶**（显示基准）—— 对未取整原值求和的话，
//      柱子的日合计与账单页日头那个数会差一分；
//   ② **全有或全无**：任一笔**计入合计**的行折不动（表里没那一对）⇒ 整排 nil ——
//      静默少算钱比不画糟得多（`CurrencyConversion.breakdown` 裁定③ 同一条）；
//   ③ **不计入合计的行在折算前就跳过** —— 一笔折不动的外币充值不该把整排柱子拖没
//      （日头合计本来就不看它们）。
//
//  ⚠️ 全部是**纯函数**测试（`convertedDailySpan` 吃元组 + 表 + now），零 SwiftData。
//

import Testing
import Foundation
@testable import finance

// MARK: - 脚手架

/// 1 GBP = 2 EUR ⇒ 1 EUR = 0.5 GBP（`ExchangeRateTable.rate` 的交叉三角）。
/// ⚠️ 走 `sanitized`（建表唯一入口，⛔ 不用 memberwise 绕过脏码筛选）。
private let table = ExchangeRateTable.sanitized(base: "GBP",
                                                day: "2026-08-31",
                                                quoteDate: nil,
                                                rawRates: ["EUR": 2.0])

/// 固定「现在」：2026-08-17 20:53:20 UTC（具体是哪一刻无所谓 —— 口径按自然日，
/// 测试全部用「几天前」的相对写法）。
private let now = Date(timeIntervalSince1970: 1_787_000_000)

private func daysAgo(_ n: Int) -> Date {
    let calendar = Calendar.current
    let todayStart = calendar.startOfDay(for: now)
    // 中午而不是零点：柱子按自然日装桶，时刻不该影响落哪个桶。
    return calendar.date(byAdding: .hour, value: 12,
                         to: calendar.date(byAdding: .day, value: -n, to: todayStart)!)!
}

private func span(_ rows: [(date: Date, amount: Double, currency: String, counts: Bool)])
    -> (days: [Double], previousTotal: Double)? {
    WidgetSnapshotWriter.convertedDailySpan(rows: rows, target: "GBP",
                                            table: table, now: now)
}

// MARK: - 折算柱的口径

struct WidgetConvertedSpanTests {

    @Test("逐笔折算取整再装桶：EUR 混 GBP 的窗折成一排主币种净额")
    func mixedWindowConverts() throws {
        let result = try #require(span([
            (date: daysAgo(0), amount: 10, currency: "EUR", counts: true),   // → 5.00
            (date: daysAgo(0), amount: 3, currency: "GBP", counts: true),    // 原币直通
            (date: daysAgo(3), amount: 21, currency: "EUR", counts: true),   // → 10.50
        ]))
        #expect(result.days.count == 7)
        #expect(result.days[6] == 8)
        #expect(result.days[3] == 10.5)
        #expect(result.days[0] == 0)
        #expect(result.previousTotal == 0)
    }

    @Test("窗前的行进 previousTotal（同样逐笔折算）")
    func previousWindowConverts() throws {
        let result = try #require(span([
            (date: daysAgo(0), amount: 4, currency: "GBP", counts: true),
            (date: daysAgo(8), amount: 10, currency: "EUR", counts: true),   // 窗前 → 5.00
        ]))
        #expect(result.days[6] == 4)
        #expect(result.previousTotal == 5)
    }

    @Test("退款（负数）如实抵消：柱子是净额不是毛额")
    func refundsNetOut() throws {
        let result = try #require(span([
            (date: daysAgo(1), amount: 10, currency: "EUR", counts: true),   // → 5.00
            (date: daysAgo(1), amount: -4, currency: "EUR", counts: true),   // → −2.00
        ]))
        #expect(result.days[5] == 3)
    }

    @Test("全有或全无：任一笔计入行缺汇率 ⇒ 整排 nil（静默少算是红线）")
    func missingRateKillsTheSpan() {
        let result = span([
            (date: daysAgo(0), amount: 10, currency: "EUR", counts: true),
            (date: daysAgo(2), amount: 7, currency: "KWD", counts: true),    // 表里没有
        ])
        #expect(result == nil)
    }

    @Test("不计入合计的行在折算前就跳过：折不动的充值拖不垮整排")
    func nonCountingRowsAreSkippedBeforeConversion() throws {
        let result = try #require(span([
            (date: daysAgo(0), amount: 10, currency: "EUR", counts: true),   // → 5.00
            (date: daysAgo(2), amount: 100, currency: "KWD", counts: false), // 充值，缺汇率
        ]))
        #expect(result.days[6] == 5)
        #expect(result.days[4] == 0)
    }

    /// ⭐ **同 target 币的行也要逐笔取整**（2026-08-31 审查修复轮）。
    ///
    /// `TransactionRowView.rowValue` 只在**真的发生折算**时取整（`currency == displayCurrency`
    /// 的行整条早退、原样直通），而日头那份 `dayTotals` 对**每一行**无条件
    /// `MoneyRounding.round` 再求和。折算档的多币种窗里必然混着 target 币种的行 ——
    /// 少这一步，柱子与日头就差一分：同一天两笔 £12.125，
    /// 日头 = 12,13 + 12,13 = **£24,26**，不取整的柱子会是 round(24.25) = **£24,25**。
    /// （£12.125 是本仓在案的真实形状，碑在 `TransactionManager`。）
    @Test("同 target 币的行也逐笔取整：两笔 £12.125 的日合计是 24.26，⛔ 不是 24.25")
    func targetCurrencyRowsAreRoundedPerRowLikeDayHeaders() throws {
        let result = try #require(span([
            (date: daysAgo(1), amount: 12.125, currency: "GBP", counts: true),
            (date: daysAgo(1), amount: 12.125, currency: "GBP", counts: true),
            // 窗里得真有第二种币，否则走的是单币种直通那条路（这里是纯函数，闸门在调用点）。
            (date: daysAgo(4), amount: 2, currency: "EUR", counts: true),     // → 1.00
        ]))
        #expect(result.days[5] == 24.26)
        #expect(result.days[2] == 1)
    }
}
