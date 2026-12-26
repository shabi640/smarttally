//
//  NegativeZeroRootTests.swift
//  financeTests
//
//  N-W1 / N-W2（2026-10-18 第二轮 money 单元）：**退款恰好抵平时，屏幕上不许出现「负的零」**。
//
//  病根：`MoneyRounding` 唯一那句取整算式 `(v × scale).rounded(.toNearestOrAwayFromZero) / scale`
//  对 (−0.005, 0] 之间的值给出 **−0.0**。最常见的来路不是边角输入，是一个普通的月份：
//  `0.30 − 0.10 − 0.20` 在 IEEE 754 下是 −2.8e−17 ⇒ `displaySum` → −0.0（基线 cd017f03 上 iOS 27.0 模拟器与
//  macOS 27 宿主都实测符号位为负）。格式化器照印负号：
//   · widget 小号 / 中号 / 矩形 / 单行的 `money()`：`-£0,00`（en_PT）/ `-£0.00`（en_GB）；
//   · 设了预算的锁屏圆形表盘：`max(0, −0.0)` 仍是 −0.0（Swift `max` 相等时返回第二参）⇒ `-0%`；
//   · App 里改前还走裸 `.formatted(.currency)` 的出口（例：次数统计卡的分类净额）同样印 `-£0,00`。
//  2026-10-13 只在锁屏圆形无预算那一支就地归零（B048）。这一批在**根上**归零：`MoneyRounding.round(_:scale:)`
//  返回前把 ±0 收成 +0 —— 全 App 每一个走 `round(_:to:)` / `round(_:decimals:)` / `displaySum` 的数都跟着变。
//
//  App 一侧的读者在这个文件；widget 一侧（表盘那条除法）的读者在 `WidgetBudgetGaugeTests`。
//  ⚠️ 判据是**符号位**（`.sign`），⛔ 不是 `== 0`：`-0.0 == 0` 在 IEEE 754 下为真，拿 `==` 判永远绿。
//

import Testing
import Foundation
@testable import finance

struct NegativeZeroRootTests {

    /// 生产里最常见的那一种「恰好抵平」：一笔 £0.30 被两笔退款抵完。
    private static let cancellingRefunds = [0.30, -0.10, -0.20]

    @Test("取整的根：(−½ 最小单位, 0] 一律收成 +0（round(_:to:) / round(_:decimals:) / toMinorUnits）")
    func roundingNeverReturnsNegativeZero() {
        for code in ["GBP", "JPY", "KWD", "EUR"] {
            // 最小单位：GBP / EUR 0.01、JPY 1、KWD 0.001（`minorUnits` 实测；KWD 的 −0.004 是真负数，不在这一档）。
            let unit = pow(10.0, -Double(MoneyRounding.minorUnits(code)))
            for value in [-0.0, -1e-17, -0.4 * unit, -0.49 * unit] {
                let rounded = MoneyRounding.round(value, to: code)
                #expect(rounded == 0)
                #expect(rounded.sign == .plus)
                #expect(MoneyRounding.toMinorUnits(value, code: code).sign == .plus)
            }
        }
        // 圆形档那条路（`round(_:decimals:)`）：低于半个「显示位」的负数（−0.4 / −0.04 / −0.004）同样落在 +0。
        for decimals in [0, 1, 2] {
            let belowHalf = -0.4 / pow(10.0, Double(decimals))
            #expect(MoneyRounding.round(belowHalf, decimals: decimals).sign == .plus)
            #expect(MoneyRounding.round(-0.0, decimals: decimals).sign == .plus)
        }
        #expect(MoneyRounding.round(-0.04, decimals: 2) == -0.04)   // 正好落在格上的真负数一个比特不动
    }

    @Test("真负数一分不动：离零取整照旧（−12.125 → −12.13、−0.005 → −0.01）")
    func realNegativesAreUntouched() {
        #expect(MoneyRounding.round(-12.125, to: "GBP") == -12.13)
        #expect(MoneyRounding.round(-0.005, to: "GBP") == -0.01)
        #expect(MoneyRounding.round(-0.5, to: "JPY") == -1)
        #expect(MoneyRounding.round(-0.004, to: "KWD") == -0.004)   // 3 位币：−4 fils 是真负数
        #expect(MoneyRounding.displaySum([0.30, -0.10, -0.21], times: 1, to: "GBP") == -0.01)
    }

    @Test("显示基准求和：退款恰好抵平 ⇒ +0（单币直通与折算两条路）")
    func displaySumOfCancellingRefundsIsPositiveZero() {
        let direct = MoneyRounding.displaySum(Self.cancellingRefunds, times: 1, to: "GBP")
        #expect(direct == 0)
        #expect(direct.sign == .plus)
        // 折算那一支（`times: rate`）：逐笔折算取整后正好是 0.30 / −0.10 / −0.20，和同样抵到 −2.8e−17
        // （宿主探针：基线算式给 −0.0）。3 位币同一个相：KWD 0.3 − 0.1 − 0.2 → −0.0。
        let converted = MoneyRounding.displaySum([0.15, -0.05, -0.10], times: 2, to: "GBP")
        #expect(converted == 0)
        #expect(converted.sign == .plus)
        #expect(MoneyRounding.displaySum(Self.cancellingRefunds, times: 1, to: "KWD").sign == .plus)
    }

    @Test("概览卡与 widget 快照共用的那个合计（CurrencyAmounts.total）是 +0；快照 JSON 写成 0 不写 -0")
    func overviewTotalAndSnapshotJSON() throws {
        let total = CurrencyAmounts(currency: "GBP", amounts: Self.cancellingRefunds).total
        #expect(total.sign == .plus)
        let data = try JSONEncoder().encode(OverviewWidgetSnapshot.CurrencyTotal(currency: "GBP", total: total))
        let json = String(decoding: data, as: UTF8.self)
        #expect(json.contains("\"total\":0"))
        #expect(!json.contains("-0"))
    }

    @Test("widget 金额位读的那一份：旧快照里留着的 −0.0 也印成零（MoneyFormatter 第二道保险）")
    func widgetMoneyOutletPrintsLegacyNegativeZeroAsZero() {
        for code in ["GBP", "EUR", "JPY"] {
            for legacy in [-0.0, MoneyRounding.displaySum(Self.cancellingRefunds, times: 1, to: code)] {
                let printed = MoneyFormatter.string(legacy, code: code)
                #expect(printed == MoneyFormatter.string(0, code: code))
                #expect(!printed.unicodeScalars.contains { $0.value == 0x2212 || $0.value == 0x002D })
            }
        }
    }
}
