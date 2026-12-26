//
//  CircularAmountTextTests.swift
//  financeTests
//
//  B048（2026-10-13）：锁屏圆形档（无预算支）**同一个圆只有一种写零**。
//  被测件是共编的 `OverviewWidgetSnapshot.circularAmountText`（`finance/Services/WidgetSnapshotStore.swift`），
//  widget 侧 `circularText` 只剩显示态那道闸、直接调它。
//
//  改前：空月（`.empty`）的小数候选走 widget 侧 `zeroMoney`，印 `£0`；同一个圆里「有账但净额正好 0」
//  （`.single`）走 `compactPrintMarked`，印 `£0.0`（iOS 27.0 模拟器、地区钉 en_GB 实测；de_DE `0 £` / `0,0 £`、
//  fr_FR `0 £GB` / `0,0 £GB`、KWD `KWD 0` / `KWD 0.0`、EUR `€0` / `€0.0` 是 macOS 27 宿主探针实测；0 位币两边同串）。
//  ⇒ 下面第一条断言拿旧映射跑必红（对照串与图在 docs/validation/release-followup-2026-10-11/widgets/b048-circles/）。
//  第三种零：退款恰好抵平时 `displaySum` 给 `-0.0`（iOS 27.0 模拟器实测符号位为负），格式化器照印负号。
//  （2026-10-18 N-W1：`MoneyRounding` 在根上把 −0 收成 +0，`displaySum` 从此给 +0；下面负零那条测试靠字面量 −0.0
//   继续测「旧快照里存着的 `-0`」那一支。）
//
//  ⚠️ 地区一律显式传（生产调用点不传，跟设备地区；`check-money-locale.py` 规则②）。
//

import Testing
import Foundation
@testable import finance

struct CircularAmountTextTests {

    private static func snapshot(_ state: OverviewWidgetSnapshot.DisplayState, currency: String,
                                 totals: [OverviewWidgetSnapshot.CurrencyTotal] = [],
                                 converted: Double? = nil) -> OverviewWidgetSnapshot {
        let start = Date(timeIntervalSince1970: 1_790_812_800)   // 2026-10-01T00:00:00Z
        let end = Date(timeIntervalSince1970: 1_793_491_200)     // 2026-11-01T00:00:00Z
        return OverviewWidgetSnapshot(
            monthStart: start, monthEnd: end, writtenAt: start, language: "en",
            displayCurrency: currency, state: state, totals: totals, convertedTotal: converted,
            rateDay: converted == nil ? nil : "2026-10-01",
            txCount: totals.isEmpty ? 0 : 1, ledgerTxCount: 12, last7Days: nil,
            previousSameSpanTotal: nil, monthlyBudget: nil, periodLabel: nil,
            savingsGoalLine: nil, outstandingClaimCount: nil, recentMonths: nil)
    }

    private static let currencies = ["GBP", "KWD", "JPY", "IDR", "VND"]
    private static let locales = ["en_GB", "de_DE", "zh_Hans_CN", "fr_FR"]

    /// 只留 ASCII 数字（币种符号 / 分位号 / 小数点 / 字母都不算）。
    private static func digits(_ text: String) -> String {
        String(text.filter { $0.isASCII && $0.isNumber })
    }

    @Test("空月与「有账但净额 0」在圆里同印：两个候选 × ≈ 开关 × 币种 × 地区")
    func emptyMonthPrintsLikeZeroNet() {
        for code in Self.currencies {
            for id in Self.locales {
                let locale = Locale(identifier: id)
                for marks in [true, false] {
                    for fraction in [nil, 0] as [Int?] {
                        let empty = Self.snapshot(.empty, currency: code)
                            .circularAmountText(fractionDigits: fraction, marksApprox: marks, locale: locale)
                        let zero = Self.snapshot(.single, currency: code, totals: [.init(currency: code, total: 0)])
                            .circularAmountText(fractionDigits: fraction, marksApprox: marks, locale: locale)
                        if empty != zero {
                            Issue.record("同一个圆两种写零：\(code) \(id) ≈\(marks) 位数 \(String(describing: fraction))：空月「\(empty)」vs 净额 0「\(zero)」")
                        }
                        // 小数候选按币种默认位数（2/3 位币一位、0 位币零位）；整数候选恒为一个 0。
                        let expected = fraction == nil && MoneyRounding.compactFractionDigits(code) == 1 ? "00" : "0"
                        if Self.digits(empty) != expected {
                            Issue.record("零的数位不对：\(code) \(id) 位数 \(String(describing: fraction)) 印「\(empty)」，数位应为 \(expected)")
                        }
                        #expect(!empty.contains("≈"))
                    }
                }
            }
        }
    }

    @Test("空月小数候选就是一位小数档：en_GB 印 £0.0、整数候选 £0；JPY 两候选同为一个 0")
    func emptyMonthPinnedStrings() {
        let gb = Locale(identifier: "en_GB")
        let gbp = Self.snapshot(.empty, currency: "GBP")
        #expect(gbp.circularAmountText(fractionDigits: nil, marksApprox: true, locale: gb)
                == MoneyRounding.compactPrint(0, code: "GBP", locale: gb))
        #expect(gbp.circularAmountText(fractionDigits: nil, marksApprox: true, locale: gb).hasSuffix("0.0"))
        #expect(gbp.circularAmountText(fractionDigits: 0, marksApprox: true, locale: gb)
                == MoneyRounding.compactPrint(0, code: "GBP", locale: gb, fractionDigits: 0))
        let jpy = Self.snapshot(.empty, currency: "JPY")
        #expect(jpy.circularAmountText(fractionDigits: nil, marksApprox: true, locale: gb)
                == jpy.circularAmountText(fractionDigits: 0, marksApprox: true, locale: gb))
    }

    @Test("退款恰好抵平给出的 -0.0：圆里不印负号，与 0 同印（单币 / 折算 / 多币三档）",
          arguments: [-0.0, MoneyRounding.displaySum([0.30, -0.10, -0.20], times: 1, to: "GBP")])
    func negativeZeroPrintsLikeZero(negativeZero: Double) {
        // 第二个入参是生产里的真来路（2cc6bc70 / cd017f03 上它就是 -0.0，iOS 27 模拟器实测；2026-10-18
        // `MoneyRounding` 在根上归零之后它是 +0）；第一个是字面量，保证根修之后这条测试照样在测负零那一支。
        #expect(negativeZero == 0)
        for id in Self.locales {
            let locale = Locale(identifier: id)
            for marks in [true, false] {
                for fraction in [nil, 0] as [Int?] {
                    let zero = Self.snapshot(.single, currency: "GBP", totals: [.init(currency: "GBP", total: 0)])
                        .circularAmountText(fractionDigits: fraction, marksApprox: marks, locale: locale)
                    let single = Self.snapshot(.single, currency: "GBP", totals: [.init(currency: "GBP", total: negativeZero)])
                        .circularAmountText(fractionDigits: fraction, marksApprox: marks, locale: locale)
                    #expect(single == zero)
                    let converted = Self.snapshot(.converted, currency: "GBP",
                                                  totals: [.init(currency: "GBP", total: 5), .init(currency: "EUR", total: -5.9)],
                                                  converted: negativeZero)
                        .circularAmountText(fractionDigits: fraction, marksApprox: marks, locale: locale)
                    let stacked = Self.snapshot(.stacked, currency: "GBP",
                                                totals: [.init(currency: "GBP", total: negativeZero), .init(currency: "EUR", total: 3)])
                        .circularAmountText(fractionDigits: fraction, marksApprox: marks, locale: locale)
                    #expect(stacked == zero + "+")
                    for text in [single, converted, stacked] where text.contains("-") || text.contains("\u{2212}") {
                        Issue.record("负零印出了负号：\(id) ≈\(marks) 位数 \(String(describing: fraction))「\(text)」")
                    }
                }
            }
        }
    }

    @Test("非零档一个字没变：与 MoneyRounding 的成品串逐字相同（≈ 判据、+ 尾缀、折算档恒带 ≈）")
    func nonZeroStringsUnchanged() {
        let gb = Locale(identifier: "en_GB")
        for (code, value) in [("GBP", 292.94), ("GBP", 999.0), ("JPY", 85_000.0), ("IDR", 4_250_000.0),
                              ("VND", 12_500_000.0), ("KWD", 2_500.0), ("GBP", -12.5)] {
            for marks in [true, false] {
                for fraction in [nil, 0] as [Int?] {
                    let reference = marks
                        ? MoneyRounding.compactPrintMarked(value, code: code, locale: gb, fractionDigits: fraction)
                        : MoneyRounding.compactPrint(value, code: code, locale: gb, fractionDigits: fraction)
                    let single = Self.snapshot(.single, currency: code, totals: [.init(currency: code, total: value)])
                    #expect(single.circularAmountText(fractionDigits: fraction, marksApprox: marks, locale: gb) == reference)
                    let stacked = Self.snapshot(.stacked, currency: code,
                                                totals: [.init(currency: code, total: value), .init(currency: "CHF", total: 1)])
                    #expect(stacked.circularAmountText(fractionDigits: fraction, marksApprox: marks, locale: gb) == reference + "+")
                    let converted = Self.snapshot(.converted, currency: code,
                                                  totals: [.init(currency: code, total: 1), .init(currency: "CHF", total: 1)],
                                                  converted: value)
                    #expect(converted.circularAmountText(fractionDigits: fraction, marksApprox: marks, locale: gb)
                            == (marks ? "≈" : "") + MoneyRounding.compactPrint(value, code: code, locale: gb, fractionDigits: fraction))
                }
            }
        }
    }
}
