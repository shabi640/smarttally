//
//  SplitSummaryTests.swift
//  financeTests
//
//  钉住分摊结算小结的口径（`SplitSummary`，R-AB 2026-08-19）。
//  三条判据各有会红的读者：共享 = `splitTag != nil`（值不看）、
//  「花掉」接 `countsTowardSpending`（充值打了共享标也不进小结）、永不跨币种求和。
//

import Testing
import Foundation
@testable import finance

private func tx(_ amount: Double, _ currency: String = "GBP",
                split: String? = nil, kind: String? = nil) -> ReviewRow {
    let day = Date(timeIntervalSince1970: 1_755_000_000)
    return ReviewRow(amount: amount, currencyCode: currency, merchant: "M",
                     category: "餐饮", date: day, createdAt: day,
                     entryKind: kind, splitTag: split)
}

struct SplitSummaryTests {

    @Test("只有带共享标且计入合计的行进小结；未来的分组名一样算")
    func onlySharedSpendingRowsCount() {
        let rows = [
            tx(30, split: Transaction.sharedSplitTag),
            tx(20, split: "trip-lisbon"),          // 未来分组名：nil/非 nil 判据，值不看
            tx(50),                                 // 没打标 → 不进
            tx(100, split: Transaction.sharedSplitTag, kind: "topUp"),  // 充值 → 不进（花掉口径）
        ]
        let lines = SplitSummary.lines(in: rows)
        #expect(lines == [.init(currency: "GBP", total: 50, count: 2)])
    }

    @Test("永不跨币种求和：一币种一行、币种码升序、码归一")
    func currenciesStaySeparate() {
        let rows = [
            tx(30, "GBP", split: "shared"),
            tx(18, "EUR", split: "shared"),
            tx(12, "gbp ", split: "shared"),        // 归一后与 GBP 同行
        ]
        let lines = SplitSummary.lines(in: rows)
        #expect(lines.map(\.currency) == ["EUR", "GBP"])
        #expect(lines == [.init(currency: "EUR", total: 18, count: 1),
                          .init(currency: "GBP", total: 42, count: 2)])
    }

    @Test("共享行里的退款按负数轧进来（净共享支出）")
    func refundsNetOut() {
        let rows = [tx(60, split: "shared"), tx(-10, split: "shared")]
        #expect(SplitSummary.lines(in: rows) == [.init(currency: "GBP", total: 50, count: 2)])
    }

    @Test("没有共享行 → 空数组（整段不渲染的判据）")
    func emptyWhenNothingShared() {
        #expect(SplitSummary.lines(in: [tx(30), tx(20, kind: "topUp")]).isEmpty)
    }

    @Test("每人 ≈：整除给准数，除不尽按显示基准收口")
    func perPersonMath() {
        #expect(SplitSummary.perPerson(total: 120, people: 3, code: "GBP") == 40)
        // 100 ÷ 3 = 33.333… → 两位小数收口 33.33（GBP 最小单位）。
        #expect(SplitSummary.perPerson(total: 100, people: 3, code: "GBP") == 33.33)
        // 三位小数币种按自己的最小单位收口。
        #expect(SplitSummary.perPerson(total: 10, people: 3, code: "BHD") == 3.333)
    }
}
