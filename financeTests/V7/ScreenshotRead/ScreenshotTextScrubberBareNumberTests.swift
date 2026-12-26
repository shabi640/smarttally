//
//  ScreenshotTextScrubberBareNumberTests.swift
//  financeTests · v7 · 抹信息：没有标签、没有加号的 9–11 位裸号码（电话）
//
//  真模型那一遍里，单独一行、没有标签、没有空格加号的 11 位手机号原样发出去了。
//  规矩：裸的一串 9–11 位数字（两边不连字母数字）默认抹：像电话的记 `[phone]`，别的记 `[number]`；
//  例外照旧不抹：金额（挨着币种记号 / 三字码、带小数或千分位）、日期时间（紧凑日期、紧凑时间戳）。
//  分隔写法（点分 / 短横 / 空格 / `(0)` / 括号 / 全角 / 一行两个 / 折成两行）也认。
//  全部走同步核心 `scrub(_:systemSpans:)`（纯规则）。号码一律编的（Ofcom 影视段、`555` 段、教科书例子一类）。
//

import Testing
import Foundation
@testable import finance

private typealias Scrub = ScreenshotTextScrubber

private func scrubbedText(_ text: String) -> String {
    Scrub.scrub(text, systemSpans: []).text
}

/// 每一条：输入 → 抹完应当恰好是这个。
private func expectAll(_ cases: [(String, String)]) {
    for (input, expected) in cases {
        let got = scrubbedText(input)
        if got != expected { Issue.record("没按预期抹：\(input.debugDescription) → \(got.debugDescription)（要 \(expected.debugDescription)）") }
    }
}

/// 不该抹：一个字不变。
private func expectAllUntouched(_ cases: [String]) {
    for input in cases {
        let got = scrubbedText(input)
        if got != input { Issue.record("不该抹的被抹了：\(input.debugDescription) → \(got.debugDescription)") }
    }
}

@Suite("ScreenshotTextScrubber：裸的 9–11 位号码（电话各国写法、非电话的长串、金额和日期例外）")
struct ScreenshotTextScrubberBareNumberTests {

    // MARK: 各国裸写法（不带空格、不带加号）

    @Test func chinaMobileOnItsOwnLine() {
        expectAll([
            ("13812345678\n合计 ¥58.00", "[phone]\n合计 ¥58.00"),
            ("联系 13912345678", "联系 [phone]"),
            ("138-1234-5678", "[phone]"),
            ("138 1234 5678", "[phone]"),
            ("010-12345678", "[phone]"),
            ("0755-1234567", "[phone]"),
        ])
    }

    @Test func ukUsSpainPortugal() {
        expectAll([
            ("07700900417", "[phone]"),
            ("020 7946 0958", "[phone]"),
            ("2125551234", "[phone]"),
            ("212-555-1234", "[phone]"),
            ("(212) 555-1234", "[phone]"),
            ("1-800-555-1234", "[phone]"),
            ("612345678", "[phone]"),
            ("612 345 678", "[phone]"),
            ("912 34 56 78", "[phone]"),
            ("912345678", "[phone]"),
        ])
    }

    @Test func franceItalyNetherlandsGermany() {
        expectAll([
            ("0612345678", "[phone]"),
            ("06 12 34 56 78", "[phone]"),
            ("06-12-34-56-78", "[phone]"),
            ("3331234567", "[phone]"),
            ("333 123 4567", "[phone]"),
            ("06-12345678", "[phone]"),
            ("01711234567", "[phone]"),
            ("0171 1234567", "[phone]"),
            ("030 12345678", "[phone]"),
        ])
    }

    @Test func japanTaiwan() {
        expectAll([
            ("09012345678", "[phone]"),
            ("090-1234-5678", "[phone]"),
            ("03-1234-5678", "[phone]"),
            ("0912345678", "[phone]"),
            ("0912-345-678", "[phone]"),
            ("0912 345 678", "[phone]"),
        ])
    }

    // MARK: 同一族里的分隔写法

    @Test func dottedAndParenthesisedWritings() {
        expectAll([
            ("06.12.34.56.78", "[phone]"),
            ("0475.12.34.56", "[phone]"),
            ("079.123.45.67", "[phone]"),
            ("0161.496.0732", "[phone]"),
            ("0044 (0)20 7946 0958", "[phone]"),
            ("Tel 020 (0) 7946 0958", "Tel [phone]"),
            ("(021)12345678", "[phone]"),
        ])
    }

    @Test func fullWidthDigits() {
        expectAll([
            ("１３８００１３８０００", "[phone]"),
            ("０３－１２３４－５６７８", "[phone]"),
        ])
    }

    @Test func twoNumbersOnOneLine() {
        expectAll([
            ("Tel 0612345678 Mob 0698765432", "Tel [phone] Mob [phone]"),
            ("0612345678, 0698765432", "[phone], [phone]"),
        ])
        // 两个号码只隔一个斜杠 / 空格时，已有的 12 位以上长串规矩把它们并成一段（总共 20 位）：不要求记号怎么分，要求一个数字都不剩。
        for input in ["0612345678 / 0698765432", "06 12 34 56 78 / 07 12 34 56 78"] {
            let got = scrubbedText(input)
            if got.contains(where: { (c: Character) -> Bool in c.isNumber }) || !got.contains("[") {
                Issue.record("一行两个号码没抹干净：\(input.debugDescription) → \(got.debugDescription)")
            }
        }
    }

    @Test func aNumberBrokenOverTwoLines() {
        expectAll([
            ("06 12 34\n56 78", "[phone]\n[phone]"),
            ("0612 345\n678", "[phone]\n[phone]"),
            ("Tel 020 7946\n0958\nTotal\t£12.50", "Tel [phone]\n[phone]\nTotal\t£12.50"),
        ])
    }

    @Test func theShopsOwnPhoneIsScrubbedToo() {
        expectAll([
            ("GOLDEN WOK\n12 High Street\n02079460958\nTOTAL £22.80", "GOLDEN WOK\n12 High Street\n[phone]\nTOTAL £22.80"),
        ])
    }

    // MARK: 不像电话的长串记 [number]

    @Test func plainLongDigitStringsBecomeNumber() {
        expectAll([
            ("1234567890", "[number]"),
            ("123456789", "[number]"),
            ("12345678901", "[number]"),
        ])
    }

    @Test func anOrderNumberBesideTheTotalIsScrubbedButTheAmountSurvives() {
        let out = Scrub.scrub("Order 1234567890\nTotal £22.80", systemSpans: [])
        #expect(out.text == "Order [number]\nTotal £22.80")
        #expect(!out.realAmountsChanged)
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text) == ["22.80"])
    }

    // MARK: 反例：金额、日期时间、短号码、连着字母的都不动

    @Test func bigIntegerAmountsNextToACurrencyAreNotTouched() {
        expectAllUntouched([
            "Rp 1234567890",
            "Total IDR 2500000000",
            "1500000000 VND",
            "¥1234567890",
            "₩1234567890",
            "1234567890 JPY",
            "$1234567890",
        ])
    }

    @Test func totalWordWithABigIntegerKeepsTheAmount() {
        let out = Scrub.scrub("Total\t1500000000\nCash", systemSpans: [])
        #expect(!out.realAmountsChanged)
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text) == TransactionAIAnalyzer.amountChoices(in: "Total\t1500000000\nCash"))
    }

    @Test func decimalAndThousandsAmountsAreNotTouched() {
        expectAllUntouched([
            "1234567.89",
            "12345678901.50",
            "1,234,567,890",
            "1.234.567.890",
            "1 234 567 890",
            "Total 12345678,90",
        ])
    }

    @Test func compactDatesAndTimestampsAreNotTouched() {
        expectAllUntouched([
            "20261112",
            "2026-11-12 19:05",
            "05/12/2026 19:05",
            "2611121905",
            "1760000000",
        ])
    }

    @Test func shortOrderNumbersLettersAndAddressesAreNotTouched() {
        expectAllUntouched([
            "Order 4471 £22.80",
            "Order 12345678 £22.80",
            "ABC1234567",     // 字母数字混写、数字 ≥ 8 位的现在一律抹（`ScreenshotTextScrubberIdFamilyTests`）；这里只留 7 位的
            "1234567ABC",
            "192.168.1.100",
            "12.50 0.50 3 x 2.00",
        ])
    }
}
