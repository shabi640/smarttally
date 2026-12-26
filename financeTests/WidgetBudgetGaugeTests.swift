//
//  WidgetBudgetGaugeTests.swift
//  financeTests
//
//  N-W1 widget 一侧（2026-10-18 第二轮 money 单元）：**设了预算的锁屏圆形表盘不许印 `-0%`**。
//
//  被测件是共编的 `OverviewWidgetSnapshot.budgetFraction` / `budgetPercentText`（`finance/Services/WidgetSnapshotStore.swift`），
//  widget 侧 `MonthSpendWidgetView.budgetFraction` 只剩显示态那道闸、直接转发（同 B048 `circularAmountText` 的搬法）。
//
//  改前（基线 cd017f03，判据还在 widget 侧）：`max(0, spent / budget)`。Swift 的 `max` 两参相等时返回第二参，
//  于是 `spent == -0.0` ⇒ `max(0, -0.0)` = −0.0 ⇒ `(-0.0).formatted(.percent…)` = `-0%`
//  （iOS 27.0 / 26.1 模拟器实测，探针在单元证据 `probe/`）。−0.0 的来路：退款恰好抵平的月份（`displaySum` 曾给 −0.0，
//  根上已在 `MoneyRounding` 归零，读者 `NegativeZeroRootTests`）与旧版本写下、还没刷新的快照（JSON 里存着 `-0`）。
//  ⇒ 下面第一条拿字面量 −0.0 喂进去：根修之后它仍然在测「旧快照」那一支。
//
//  ⚠️ 先红：把 `budgetFraction` 末句改回 `max(0, ratio)` 跑这一组，`legacyNegativeZeroSnapshotPrintsZeroPercent`
//  必红（变异记录在单元证据 README）。
//

import Testing
import Foundation
@testable import finance

struct WidgetBudgetGaugeTests {

    private static func snapshot(_ state: OverviewWidgetSnapshot.DisplayState,
                                 totals: [OverviewWidgetSnapshot.CurrencyTotal] = [],
                                 converted: Double? = nil,
                                 budget: Double? = 500) -> OverviewWidgetSnapshot {
        let start = Date(timeIntervalSince1970: 1_790_812_800)   // 2026-10-01T00:00:00Z
        let end = Date(timeIntervalSince1970: 1_793_491_200)     // 2026-11-01T00:00:00Z
        return OverviewWidgetSnapshot(
            monthStart: start, monthEnd: end, writtenAt: start, language: "en",
            displayCurrency: "GBP", state: state, totals: totals, convertedTotal: converted,
            rateDay: converted == nil ? nil : "2026-10-01",
            txCount: totals.isEmpty ? 0 : 3, ledgerTxCount: 12, last7Days: nil,
            previousSameSpanTotal: nil, monthlyBudget: budget, periodLabel: nil,
            savingsGoalLine: nil, outstandingClaimCount: nil, recentMonths: nil)
    }

    private static func hasMinus(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.value == 0x2D || $0.value == 0x2212 }
    }

    /// 改前必红的那一条：快照里存着 −0.0（旧版本写下的 `-0`、或根修之前的 `displaySum`）。
    @Test("旧快照里的 −0.0：表盘分子是 +0、中间印「0%」不印「-0%」（单币 / 折算两档 × ≈ 开关）")
    func legacyNegativeZeroSnapshotPrintsZeroPercent() throws {
        let zero = OverviewWidgetSnapshot.budgetPercentText(0, approximate: false, marksApprox: true)
        let single = Self.snapshot(.single, totals: [.init(currency: "GBP", total: -0.0)])
        let converted = Self.snapshot(.converted,
                                      totals: [.init(currency: "GBP", total: 5), .init(currency: "EUR", total: -5.9)],
                                      converted: -0.0)
        let cases: [(state: OverviewWidgetSnapshot.DisplayState, snapshot: OverviewWidgetSnapshot)] =
            [(state: .single, snapshot: single), (state: .converted, snapshot: converted)]
        for (state, snapshot) in cases {
            let fraction = try #require(snapshot.budgetFraction)
            #expect(fraction == 0)
            #expect(fraction.sign == .plus)
            for marks in [true, false] {
                let text = OverviewWidgetSnapshot.budgetPercentText(fraction, approximate: state == .converted,
                                                                    marksApprox: marks)
                if Self.hasMinus(text) { Issue.record("表盘印出了负的零：\(state) ≈\(marks)「\(text)」") }
                #expect(text == ((state == .converted && marks) ? "≈" + zero : zero))
            }
        }
    }

    @Test("根修之后的真来路：退款恰好抵平的月份写进快照的就是 +0，表盘「0%」")
    func cancellingRefundsMonthPrintsZeroPercent() throws {
        let total = CurrencyAmounts(currency: "GBP", amounts: [0.30, -0.10, -0.20]).total
        let snapshot = Self.snapshot(.single, totals: [.init(currency: "GBP", total: total)])
        let fraction = try #require(snapshot.budgetFraction)
        #expect(fraction.sign == .plus)
        #expect(!Self.hasMinus(OverviewWidgetSnapshot.budgetPercentText(fraction, approximate: false, marksApprox: true)))
    }

    @Test("四档判据随搬家一字未变：空月 0、单币主币种相除、非主币种不比、多币无汇率不比、净退款夹 0、无预算 nil")
    func gaugeVerdictsUnchanged() {
        #expect(Self.snapshot(.empty).budgetFraction == 0)
        #expect(Self.snapshot(.single, totals: [.init(currency: "GBP", total: 125)]).budgetFraction == 0.25)
        #expect(Self.snapshot(.single, totals: [.init(currency: "EUR", total: 125)]).budgetFraction == nil)
        #expect(Self.snapshot(.converted, totals: [.init(currency: "GBP", total: 1), .init(currency: "EUR", total: 1)],
                              converted: 600).budgetFraction == 1.2)
        #expect(Self.snapshot(.converted, totals: [.init(currency: "GBP", total: 1)], converted: nil).budgetFraction == nil)
        #expect(Self.snapshot(.stacked, totals: [.init(currency: "GBP", total: 10), .init(currency: "EUR", total: 3)])
                    .budgetFraction == nil)
        let refund = Self.snapshot(.single, totals: [.init(currency: "GBP", total: -30)]).budgetFraction
        #expect(refund == 0)
        #expect(refund?.sign == .plus)
        #expect(Self.snapshot(.single, totals: [.init(currency: "GBP", total: 125)], budget: nil).budgetFraction == nil)
        #expect(Self.snapshot(.single, totals: [.init(currency: "GBP", total: 125)], budget: 0).budgetFraction == nil)
    }

    @Test("百分比串随搬家一字未变：折算档带 ≈、开关关掉只摘符号、非折算档不带")
    func percentTextUnchanged() {
        let plain = (0.62).formatted(.percent.precision(.fractionLength(0)))
        #expect(OverviewWidgetSnapshot.budgetPercentText(0.62, approximate: false, marksApprox: true) == plain)
        #expect(OverviewWidgetSnapshot.budgetPercentText(0.62, approximate: true, marksApprox: true) == "≈" + plain)
        #expect(OverviewWidgetSnapshot.budgetPercentText(0.62, approximate: true, marksApprox: false) == plain)
    }
}
