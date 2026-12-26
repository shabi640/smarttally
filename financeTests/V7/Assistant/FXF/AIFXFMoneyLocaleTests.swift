//
//  AIFXFMoneyLocaleTests.swift
//  financeTests · v7 AI 接口批 FX-F —— SD1：回执 / 界面里的金额不跟设备地区走
//
//  SMOKE2 在 en_PT 的模拟器上看到回执标题印成「£35,00」（`BankKit.money` 转调 1.0 的 `MoneyFormatter`，跟设备地区走）。
//  v7 的金额写法只有一份（`STMoney`，数字一律 en_US_POSIX）。这里直接断言字符串：
//  跑测试的那台模拟器（`scripts/v7/sim.env`）的地区就是 en_PT，所以只要哪一处又走回设备地区，这里就红。
//
//  跑法：bash scripts/v7/test.sh financeTests/AIFXFMoneyLocaleTests
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
@Suite(.serialized, .v7Serial)
struct AIFXFMoneyLocaleTests {

    // MARK: - 回执标题（存进库的）

    @Test func bankKitMoneyIsTheSameWritingAsSTMoney() {
        #expect(BankKit.money(35, "GBP") == "£35.00")
        #expect(BankKit.money(1200, "GBP") == "£1,200.00")
        #expect(BankKit.money(-35, "GBP") == "£35.00")          // 绝对值：正负由回执标题自己写
        #expect(BankKit.money(0, "GBP") == "£0.00")
        #expect(BankKit.money(1180, "JPY") == "¥1,180")
        #expect(BankKit.money(1234.5, "EUR") == "€1,234.50")
    }

    @Test func fixedBillReceiptTitlePrintsAPoint() throws {
        let (container, ctx) = try E3Test.storeWithShops()
        _ = container
        defer { StreetEvents.reset() }
        let record = try BillsEngine.add(name: "健身房", amount: 35, currency: "GBP", day: 5, shop: nil,
                                         context: ctx, now: E3Test.date(2026, 11, 24, 9, 41))
        #expect(record.titleZh == "加了固定账单 健身房 £35.00 · 5 号")
        #expect(record.titleEn == "Added fixed bill 健身房 £35.00 · 5th")
    }

    @Test func stickerReceiptMoneyPrintsAPoint() {
        let tx = Transaction(amount: 1234.5, currencyCode: "GBP", merchant: "Pret", date: E3Test.date(2026, 11, 24),
                             category: "Coffee", createdAt: E3Test.date(2026, 11, 24), source: ReceiptSource.manual)
        #expect(StickerEngine.moneyText(tx) == "£1,234.50")
        let refund = Transaction(amount: -35, currencyCode: "GBP", merchant: "Zara", date: E3Test.date(2026, 11, 24),
                                 category: "Shopping", createdAt: E3Test.date(2026, 11, 24), source: ReceiptSource.manual)
        #expect(StickerEngine.moneyText(refund) == "+£35.00")
    }

    // MARK: - 店 / 电力（E2 回执与状态标签）

    @Test func shopsCopyMoneyPrintsAPoint() {
        #expect(E2Copy.money(1200, "GBP") == "£1,200")
        #expect(E2Copy.money(46.2, "GBP") == "£46.20")
        #expect(E2Copy.money(-12.5, "GBP") == "−£12.50")
        #expect(E2Copy.wholeMoney(1318.4, "GBP") == "£1,318")
    }

    // MARK: - 账期 / 月结单 / 收摊（界面与回执）

    @Test func periodMoneyPrintsAPoint() {
        #expect(PeriodEngine.exactMoney(31, "GBP") == "£31.00")
        #expect(PeriodEngine.exactMoney(1234.5, "GBP") == "£1,234.50")
        #expect(PeriodEngine.exactMoney(-6.7, "GBP") == "−£6.70")
        #expect(PeriodEngine.wholeMoney(2140.4, "GBP") == "£2,140")
        #expect(PeriodEngine.totalsText([CurrencyTotal(currency: "GBP", total: 4.6), CurrencyTotal(currency: "JPY", total: 12480)],
                                        fallbackCurrency: "GBP") == "£4.60 · ¥12,480")
    }

    // MARK: - 告示（电力那张告示的「剩 £… / 多出 £…」）

    @Test func bulletinMoneyPrintsAPoint() {
        #expect(BulletinEngine.wholeMoney(1318.2, "GBP") == "£1,318")
        #expect(BulletinEngine.wholeMoney(-40, "GBP") == "−£40")
    }
}
