//
//  StreetChipFormsTests.swift
//  下一版 · 小屏（辰）：§4 胶囊：三种写法怎么给（`StreetCopy.streetChipForms`）、怎么挑（`STStreetChipPick`），常用 8 种只有一种。
//  跑法：bash scripts/v7/test.sh financeTests/StreetChipFormsTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("胶囊三种写法（550）", .v7Serial)
struct StreetChipFormsTests {

    // MARK: ③ 胶囊

    @Test func rareCurrencyGetsThreeFormsInOrder() {
        let zh = StreetCopy.streetChipForms(code: "AUD", isHome: false, since: "10.03", lang: "zh-Hans")
        #expect(zh.count == 3)
        #expect(zh[0] == StreetCopy.streetChip(code: "AUD", isHome: false, since: "10.03", lang: "zh-Hans"))
        #expect(zh[0].hasSuffix(" · 10.03 起"))
        #expect(zh[1] == zh[0].replacingOccurrences(of: " · 10.03 起", with: ""))
        #expect(zh[2] == "AUD街")
        let en = StreetCopy.streetChipForms(code: "AUD", isHome: false, since: "10.03", lang: "en")
        #expect(en.count == 3)
        #expect(en[0].hasSuffix(" · from 10.03"))
        #expect(en[1] == en[0].replacingOccurrences(of: " · from 10.03", with: ""))
        #expect(en[2].hasSuffix(" AUD") || en[2] == "AUD")
        #expect(!en[2].contains("street"))
    }

    @Test func symbolThatIsTheCodeIsWrittenOnce() {
        let en = StreetCopy.streetChipForms(code: "ARS", isHome: false, since: "10.03", lang: "en")
        #expect(en.last == "ARS")
        #expect(en.first == "ARS · from 10.03")
    }

    @Test func homeStreetAndStreetWithoutSinceSkipTheMiddleForm() {
        let forms = StreetCopy.streetChipForms(code: "AUD", isHome: true, since: nil, lang: "zh-Hans")
        #expect(forms.count == 2)
        #expect(forms[1] == "AUD街")
    }

    @Test func theEightCommonCurrenciesKeepOnlyTheCurrentForm() {
        for code in ["GBP", "JPY", "EUR", "USD", "CNY", "HKD", "CHF", "KRW"] {
            for lang in ["zh-Hans", "en"] {
                let forms = StreetCopy.streetChipForms(code: code, isHome: false, since: "10.03", lang: lang)
                #expect(forms == [StreetCopy.streetChip(code: code, isHome: false, since: "10.03", lang: lang)], "\(code) \(lang)")
            }
        }
    }

    @Test func chipPickTakesTheFirstFormThatFitsAndTheLastWhenNoneDoes() {
        // 每种写法的字宽 + 两边各 10：90 / 60 / 30 → 要 110 / 80 / 50
        let w: [CGFloat] = [90, 60, 30]
        #expect(STStreetChipPick.pick(widths: w, cell: 120) == 0)
        #expect(STStreetChipPick.pick(widths: w, cell: 110) == 0)
        #expect(STStreetChipPick.pick(widths: w, cell: 100) == 1)
        #expect(STStreetChipPick.pick(widths: w, cell: 80) == 1)
        #expect(STStreetChipPick.pick(widths: w, cell: 79) == 2)
        #expect(STStreetChipPick.pick(widths: w, cell: 40) == 2)
        #expect(STStreetChipPick.pick(widths: [90], cell: 40) == 0)
    }

    @Test func switcherItemKeepsTitleAsTheFirstForm() {
        let it = STStreetItem("A", id: "X", alt: ["B", "C"])
        #expect(it.forms == ["A", "B", "C"])
        #expect(STStreetItem("A").forms == ["A"])
    }

}
