//
//  AmountSearchTests.swift
//  financeTests
//
//  金额搜索匹配核（Services/AmountSearch.swift）。
//  起因:2026-08-12 用户上报「账单页输金额不好使」—— 行上大号显示折算值 ≈€18,78,
//  谓词只认存储原币 16.06(GBP),照屏幕输 18 得到「没有匹配的账单」。
//  这里钉死双段口径:原币段 ∪ 折算显示段(与行上 displayValue 同一套 MoneyRounding)。
//

import Foundation
import Testing
@testable import finance

struct AmountSearchTests {

    /// £16.06 → EUR,汇率取一个会把折算值取整到 18.78 的真实形状。
    private let table = ExchangeRateTable(base: "EUR", day: "2026-08-11", quoteDate: nil,
                                          rates: ["EUR": 1.0, "GBP": 0.855])
    // 1 GBP = 1/0.855 ≈ 1.16959 EUR;16.06 × 1.16959 = 18.7836… → round 18.78

    private func search(_ query: String) -> AmountSearch? {
        AmountSearch(normalizedQuery: query, home: "EUR",
                     candidateCurrencies: ["GBP", "EUR"], table: table)
    }

    @Test("用户上报的原案:输 18 命中存储 16.06(GBP)、显示 ≈€18,78 的那笔")
    func integerQueryMatchesConvertedDisplayValue() {
        let s = try! #require(search("18"))
        #expect(s.matches(storedAmount: 16.06, currency: "GBP"))
        // 退款(负数)按绝对值同样命中
        #expect(s.matches(storedAmount: -16.06, currency: "GBP"))
    }

    @Test("输到分:18.78 精确命中,18.79 不命中(区间宽度随小数位收窄)")
    func decimalQueryMatchesRoundedDisplayExactly() {
        #expect(try! #require(search("18.78")).matches(storedAmount: 16.06, currency: "GBP"))
        #expect(!(try! #require(search("18.79")).matches(storedAmount: 16.06, currency: "GBP")))
    }

    @Test("原价照旧能搜:输 16.06 命中存储值本身(与折算段互不排斥)")
    func originalAmountStillMatches() {
        #expect(try! #require(search("16.06")).matches(storedAmount: 16.06, currency: "GBP"))
        #expect(try! #require(search("16")).matches(storedAmount: 16.06, currency: "GBP"))
    }

    @Test("主币种行只走原币段:€18,78 的 EUR 行输 18 命中,输 16 不命中")
    func homeCurrencyRowsUseStoredValue() {
        let s18 = try! #require(search("18"))
        #expect(s18.matches(storedAmount: 18.78, currency: "EUR"))
        let s16 = try! #require(search("16"))
        #expect(!s16.matches(storedAmount: 18.78, currency: "EUR"))
    }

    @Test("表缺席(汇率不可用)= 只匹配原币,与行上回退显示原币一致")
    func noTableFallsBackToStoredOnly() {
        let s = AmountSearch(normalizedQuery: "18", home: "EUR",
                             candidateCurrencies: ["GBP"], table: nil)
        let sut = try! #require(s)
        #expect(!sut.matches(storedAmount: 16.06, currency: "GBP"))
        #expect(sut.matches(storedAmount: 18.50, currency: "GBP"))   // 原币段照常
    }

    @Test("候选币种窗口外的币种不参与折算匹配(已写明的边界)")
    func currencyOutsideCandidatesOnlyMatchesStored() {
        let s = AmountSearch(normalizedQuery: "18", home: "EUR",
                             candidateCurrencies: ["EUR"], table: table)
        #expect(!(try! #require(s).matches(storedAmount: 16.06, currency: "GBP")))
    }

    @Test("并集宽区间盖住两段:fetch 区间左端 ≤ 16.06、右端 ≥ 19")
    func fetchBandCoversBothSegments() {
        let s = try! #require(search("18"))
        #expect(s.fetchLo <= 16.06)
        #expect(s.fetchHi >= 19)
        #expect(s.fetchLo >= 0)
    }

    @Test("非数字输入返回 nil(纯文字查询不进金额分支)")
    func nonNumericQueryIsNil() {
        #expect(search("Tesco") == nil)
        #expect(search("") == nil)
        #expect(search("-5") == nil)     // 负号不是用户口径(绝对值匹配)
    }

    @Test("取整补偿:折算值恰在查询区间下缘取整进档的行不被宽区间漏掉")
    func roundingCompensationKeepsEdgeRows() {
        // 构造:存储 15.375 × 1.16959 = 17.9829 → round 17.98;查询「17.98」
        let s = try! #require(search("17.98"))
        #expect(s.matches(storedAmount: 15.375, currency: "GBP"))
        // 宽区间必须包含 15.375(裸回算区间 [17.98/1.1696, …) ≈ [15.372…),含补偿更宽)
        #expect(s.fetchLo <= 15.375 && 15.375 < s.fetchHi)
    }
}
