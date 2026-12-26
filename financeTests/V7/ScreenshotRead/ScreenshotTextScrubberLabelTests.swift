//
//  ScreenshotTextScrubberLabelTests.swift
//  financeTests · v7 · 抹信息：题 500「号码前面写着账号 / 分行号 / 税号 / 身份号这类标签的，不管几位都抹」
//  （所有者 2026-12-07 答「加，按标签抹」，RULINGS 第 201 条；标签表在 `ScreenshotTextScrubber+Labels.swift`）
//
//  九种语言（中、英、德、法、意、西、葡、荷、波兰）每种至少一正一反；三种摆法各一例；
//  方案 §2.3a 第 1 条末尾列的全部标签逐个钉一遍（每个标签 + 一个 8 位的号码 = 该抹）。
//  反例都是「标签后面跟的不是号码」：真金额、日期、没有号码、遮住的卡号。
//
//  全部走同步核心 `scrub(_:systemSpans:)`（纯规则，Mac 上确定）。号码、人名一律编的。
//

import Testing
import Foundation
@testable import finance

private typealias Scrub = ScreenshotTextScrubber

private func scrubbed(_ text: String) -> Scrub.Outcome {
    Scrub.scrub(text, systemSpans: [])
}

/// 该抹：整段文字抹完恰好是 `expected`。
private func expectScrubbed(_ input: String, to expected: String) {
    let out = scrubbed(input)
    if out.text != expected { Issue.record("标签没按预期抹：\(input) → \(out.text)") }
}

/// 不该抹：一个字不变。
private func expectUntouched(_ input: String) {
    let out = scrubbed(input)
    if out.text != input { Issue.record("不该抹的被抹了：\(input) → \(out.text)") }
}

@Suite("ScreenshotTextScrubber：按标签抹短号码（题 500）")
struct ScreenshotTextScrubberLabelTests {

    // MARK: 九种语言，每种一正一反（正例多给几种写法）

    @Test func chineseLabels() {
        expectScrubbed("税号:9131000012", to: "税号:[number]")
        expectScrubbed("稅號\t12345678", to: "稅號\t[number]")
        expectScrubbed("账号\t12345678", to: "账号\t[number]")
        expectScrubbed("证件号 E1234567", to: "证件号 [number]")
        expectScrubbed("身份证号\t11010119900307884X", to: "身份证号\t[number]")
        expectUntouched("税号\t无")
        expectUntouched("账号\t¥128.00")
        expectUntouched("账号\t12.50")
        expectUntouched("卡号 **** 4821")
    }

    @Test func englishLabels() {
        expectScrubbed("Sort code\t20-45-17", to: "Sort code\t[number]")
        expectScrubbed("Account no.\t73016482", to: "Account no.\t[number]")
        expectScrubbed("BSB: 062-000", to: "BSB: [number]")
        expectScrubbed("Routing number 021000021", to: "Routing number [number]")
        expectScrubbed("VAT No. 123 4567 89", to: "VAT No. [number]")
        expectUntouched("Account no.\t£12.50")
        expectUntouched("Sort code\t2026-11-06")
        expectUntouched("Card ending 4402")
        expectUntouched("Card no. **** 4821")
        expectUntouched("VAT 20%\t1.67")
    }

    @Test func germanLabels() {
        expectScrubbed("BLZ 370 400 44", to: "BLZ [number]")
        expectScrubbed("Steuernummer: 12/345/67890", to: "Steuernummer: [number]")
        expectScrubbed("Konto\t1234567890", to: "Konto\t[number]")
        expectScrubbed("Kundennummer\t1000 4567 8912", to: "Kundennummer\t[number]")
        expectUntouched("Konto\t12,50 €")
        expectUntouched("Steuernummer: folgt")
    }

    @Test func frenchLabels() {
        expectScrubbed("N° de compte 12345678901", to: "N° de compte [number]")
        expectScrubbed("SIREN 812 345 678", to: "SIREN [number]")
        expectScrubbed("numéro fiscal 1234567890", to: "numéro fiscal [number]")
        expectUntouched("N° de compte\t12,50 €")
    }

    @Test func italianLabels() {
        expectScrubbed("Codice fiscale RSSMRA85T10A562S", to: "Codice fiscale [number]")
        expectScrubbed("P.IVA 01234567890", to: "P.IVA [number]")
        expectScrubbed("Conto 12345678", to: "Conto [number]")
        expectUntouched("Conto\t45,00")
        expectUntouched("P.IVA")
    }

    @Test func spanishLabels() {
        expectScrubbed("NIE X1234567L", to: "NIE [number]")
        expectScrubbed("DNI\t47920163K", to: "DNI\t[number]")
        expectScrubbed("Número de cuenta 12345678", to: "Número de cuenta [number]")
        expectUntouched("DNI\tpendiente")
        expectUntouched("NIF 12,50")
    }

    @Test func portugueseLabels() {
        expectScrubbed("NIF\t219 846 053", to: "NIF\t[number]")
        expectScrubbed("CPF 123.456.789-09", to: "CPF [number]")
        expectScrubbed("Conta 12345678", to: "Conta [number]")
        expectUntouched("Conta\t45,00 €")
        expectUntouched("NIF\t2026-10-24")
        expectUntouched("Pagamento\tCartão •••• 4590")
    }

    @Test func dutchLabels() {
        expectScrubbed("BSN 123456782", to: "BSN [number]")
        expectScrubbed("BTW-nummer NL123456789B01", to: "BTW-nummer [number]")
        expectScrubbed("Rekeningnummer 123456789", to: "Rekeningnummer [number]")
        expectUntouched("BTW 9%\t1,21")
        expectUntouched("BSN\tonbekend")
    }

    @Test func polishLabels() {
        expectScrubbed("PESEL\t85021411237", to: "PESEL\t[number]")
        expectScrubbed("NIP 1234567890", to: "NIP [number]")
        expectScrubbed("Nr konta 12345678", to: "Nr konta [number]")
        expectScrubbed("Nr rachunku 1234567890", to: "Nr rachunku [number]")
        expectUntouched("NIP\tbrak")
        expectUntouched("Nr konta\t12,50 zł")
    }

    // MARK: 方案 §2.3a 第 1 条末尾列的全部标签，逐个钉一遍

    @Test func everyLabelNamedInTheSpecScrubsAnEightDigitNumber() {
        let labels = [
            // 方案列出的
            "Sort code", "BSB", "BLZ", "RIB", "SIREN", "SIRET", "C.F.", "P.IVA", "NIF", "NIE", "DNI", "CIF", "CPF", "CNPJ",
            "BSN", "BTW-nummer", "PESEL", "NIP", "REGON", "Nr konta", "Nr rachunku", "身份证", "证件号", "税号", "纳税人识别号",
            // 方案各语言行里的写法
            "Routing number", "Account number", "Account no", "Acc no", "Acc. no.", "银行账号", "账号", "卡号", "身份证号",
            "Kontonummer", "Konto", "Steuernummer", "Steuer-ID", "N° de compte", "numéro fiscal", "Codice fiscale",
            "Partita IVA", "Conto", "Número de cuenta", "Conta", "Rekeningnummer",
        ]
        for label in labels {
            let input = label + " 12345678"
            let out = scrubbed(input)
            if out.text != label + " [number]" { Issue.record("标签表漏了：\(label) → \(out.text)") }
        }
    }

    // MARK: 三种摆法

    @Test func sameLineRightAfterTheLabel() {
        expectScrubbed("Sort code 20-45-17", to: "Sort code [number]")
    }

    @Test func onTheNextTextBlockAfterOneTab() {
        expectScrubbed("Sort code\t20-45-17", to: "Sort code\t[number]")
    }

    @Test func labelAloneOnALineNumberOnTheNext() {
        expectScrubbed("Sort code\n20-45-17", to: "Sort code\n[number]")
        expectScrubbed("Account number:\n73016482", to: "Account number:\n[number]")
        expectScrubbed("NIF\n500000000", to: "NIF\n[number]")
        expectScrubbed("税号\n9131000012", to: "税号\n[number]")
        expectUntouched("Sort code\nPaid by card")
    }

    @Test func twoLabelsOnOneLine() {
        expectScrubbed("Account no.: 73016482 Sort code: 20-45-17", to: "Account no.: [number] Sort code: [number]")
    }

    // MARK: 数

    @Test func labelledShortNumbersAreCountedSeparately() {
        let out = scrubbed("Account no.\t73016482\nSort code\t20-45-17")
        #expect(out.text == "Account no.\t[number]\nSort code\t[number]")
        #expect(out.counts[.number] == 2)
        #expect(out.labeledShortNumbers == 2)
    }

    @Test func aLongNumberWithALabelCountsAsALongNumberNotAShortOne() {
        let out = scrubbed("Kundennummer\t1000 4567 8912")
        #expect(out.counts[.number] == 1)
        #expect(out.labeledShortNumbers == 0)
    }

    // MARK: 号码怎么界定

    @Test func aTokenNeedsFiveCharactersAndFourDigits() {
        expectUntouched("Konto 2026")
        expectUntouched("Account no. 12")
        expectScrubbed("Konto 12345", to: "Konto [number]")
    }

    @Test func aLabelledTokenStopsBeforeAFollowingAmount() {
        expectScrubbed("NIF 500000000 12.50", to: "NIF [number] 12.50")
    }

    @Test func aTwoDigitYearSortCodeIsStillAnAccountNumberBecauseTheLabelSaysSo() {
        // 07-01-16 读得出一个日期（2016-01-07），但标签说它是分行号：标签说了算。
        expectScrubbed("Sort code\t07-01-16", to: "Sort code\t[number]")
    }

    @Test func aFourDigitYearDateAfterALabelIsNotScrubbed() {
        expectUntouched("Account no.\t06.11.2026")
    }

    @Test func aLabelledNumberNeverEatsAFollowingWordOrAmountOnASeparateBlock() {
        expectScrubbed("Konto\t12345678\tEUR\t12,50", to: "Konto\t[number]\tEUR\t12,50")
    }
}
