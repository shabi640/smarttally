//
//  ScreenshotTextScrubberIdFamilyTests.swift
//  financeTests · v7 · 抹信息：证件号一族（标签补全、没标签但样子一看就是证件号的、字母数字混写的长串、括号区号电话、日文地址）
//
//  一套没见过的题量出来：电话漏得很少，漏的是证件号（8 个漏 4 个）。这里按「族」写：每一族多条正例、几条反例，
//  不拿某一个例子当唯一的例子。号码一律编的（教科书例子、官方示例段、随手编的校验位不对的串）。
//  全部走同步核心 `scrub(_:systemSpans:)`（纯规则）。
//

import Testing
import Foundation
@testable import finance

private typealias Scrub = ScreenshotTextScrubber

private func scrubbedText(_ text: String) -> String { Scrub.scrub(text, systemSpans: []).text }

/// 该抹：抹完 `secrets` 里的每一段都不能还在（去掉空格比），而且字不能原样不变。
private func expectGone(_ cases: [(String, [String])]) {
    for (input, secrets) in cases {
        let out = scrubbedText(input)
        let flat = out.replacingOccurrences(of: " ", with: "")
        if out == input { Issue.record("没抹：\(input.debugDescription)"); continue }
        for secret in secrets where flat.contains(secret.replacingOccurrences(of: " ", with: "")) {
            Issue.record("还留着 \(secret)：\(input.debugDescription) → \(out.debugDescription)")
        }
    }
}

private func expectUntouched(_ cases: [String]) {
    for input in cases {
        let out = scrubbedText(input)
        if out != input { Issue.record("不该抹的被抹了：\(input.debugDescription) → \(out.debugDescription)") }
    }
}

@Suite("ScreenshotTextScrubber：证件号一族")
struct ScreenshotTextScrubberIdFamilyTests {

    // MARK: ① 标签补全（按地区）

    @Test func labelsUkIreland() {
        expectGone([
            ("We hold your NI number QQ 123456 C on file", ["123456"]),
            ("National Insurance: AB 12 34 56 C", ["123456", "12 34 56"]),
            ("NHS number 943 476 5919", ["5919", "4765"]),
            ("UTR: 12345 67890", ["67890"]),
            ("Driving licence: MORGA657054SM9IJ", ["657054"]),
            ("Passport no 533401234", ["533401234"]),
            ("PPS number 1234567TA", ["1234567"]),
            ("PPS: 7654321 W", ["7654321"]),
        ])
    }

    @Test func labelsAustraliaNewZealandSingapore() {
        expectGone([
            ("TFN 123 456 782", ["456"]),
            ("Medicare number 2123 45670 1", ["45670"]),
            ("IRD number 49-091-850", ["091"]),
            ("Driver licence: 12345678", ["12345678"]),
            ("NRIC S1234567D", ["1234567"]),
            ("FIN: G1234567X", ["1234567"]),
            ("UEN 201912345K", ["201912345"]),
            ("Your NRIC no. T0312345Z is on file", ["0312345"]),
        ])
    }

    @Test func labelsTaiwanHongKongJapanEmirates() {
        expectGone([
            ("身分證字號 A123456789", ["123456789"]),
            ("身份證號碼：B223456780", ["223456780"]),
            ("統一編號 12345678", ["12345678"]),
            ("居留證 AB12345678", ["12345678"]),
            ("護照號碼 311234567", ["311234567"]),
            ("マイナンバー 1234 5678 9012", ["5678"]),
            ("口座番号 1234567", ["1234567"]),
            ("会員番号：A1234567", ["1234567"]),
            ("免許証番号 123456789012", ["123456789012"]),
            ("パスポート番号 TK1234567", ["1234567"]),
            ("保険証番号 12345678", ["12345678"]),
            ("Emirates ID 784-1985-1234567-1", ["1234567"]),
        ])
    }

    @Test func labelsGermanFrench() {
        expectGone([
            ("Versichertennummer A123456789", ["123456789"]),
            ("Krankenversichertennummer: A234567890", ["234567890"]),
            ("Steuer-ID 12 345 678 901", ["345"]),
            ("Steuernummer 21/815/08150", ["08150"]),
            ("Personalausweis L01X00T471", ["01X00T471"]),
            ("Ausweisnummer: T22000129", ["22000129"]),
            ("numéro de sécurité sociale 1 85 05 78 006 084 36", ["006 084"]),
            ("NIR 185057800608436", ["185057800608436"]),
            ("n° fiscal 12 34 567 890 123", ["567 890"]),
            ("CNI 880692310285", ["880692310285"]),
        ])
    }

    @Test func labelsIberiaItalyNetherlandsPoland() {
        expectGone([
            ("Seguridad Social 28/12345678/40", ["12345678"]),
            ("DNI 12345678Z", ["12345678"]),
            ("NIE X1234567L", ["1234567"]),
            ("NIPC 501234567", ["501234567"]),
            ("CC 12345678 9 ZZ1", ["12345678"]),
            ("codice fiscale RSSMRA85T10A562S", ["RSSMRA85T10A562S"]),
            ("CF: RSSMRA85T10A562S", ["RSSMRA85T10A562S"]),
            ("P. IVA 01234567890", ["01234567890"]),
            ("BSN 123456782", ["123456782"]),
            ("burgerservicenummer: 1234 56 782", ["56 782"]),
            ("PESEL 85010112345", ["85010112345"]),
            ("NIP 123-456-32-18", ["456"]),
        ])
    }

    @Test func labelsNordicBrazilNorthAmerica() {
        expectGone([
            ("personnummer 850101-1234", ["1234"]),
            ("CPR 010185-1234", ["1234"]),
            ("fødselsnummer 01018512345", ["01018512345"]),
            ("henkilötunnus 010185-123A", ["123A"]),
            ("kennitala 010185-1239", ["1239"]),
            ("CPF 123.456.789-09", ["456.789"]),
            ("CNPJ 12.345.678/0001-95", ["0001"]),
            ("SSN 123-45-6789", ["6789"]),
            ("SIN 123 456 789", ["456"]),
        ])
    }

    @Test func labelsNeedARealNumberAfterThem() {
        expectUntouched([
            "Passport control\tTotal 12.50",
            "Medicare levy\t£12.50",
            "FIN 12",
            "UTR\t£10.00",
            "Driving licence required for hire",
            "CPR training course x 2",
        ])
    }

    // MARK: ② 没标签、但样子一看就是证件号

    @Test func shapesWithoutLabels() {
        expectGone([
            ("QQ123456C", ["123456"]),
            ("AB 12 34 56 C", ["123456", "12 34 56"]),
            ("12.345.678-Z", ["345"]),
            ("Y-1234567-L", ["1234567"]),
            ("RSSMRA85T10A562S", ["RSSMRA85T10A562S"]),
            ("A123456(7)", ["123456"]),
            ("S1234567D", ["1234567"]),
            ("123.456.789-09", ["456.789"]),
            ("12.345.678/0001-95", ["0001"]),
            ("123-45-6789", ["6789"]),
            ("19850101-1234", ["1234"]),
            ("010185-1234", ["1234"]),
            ("010185-123A", ["123A"]),
        ])
    }

    @Test func shapesThatLookLikeIdsButAreNot() {
        expectUntouched([
            "2026-10-21",
            "10.12.2026",
            "12-34-5678",
            "SW1A 1AA",
            "EC1A 1BB",
            "ISO 9001",
            "COVID19 test",
            "£1,234.56",
            "Table 12 x 2",
        ])
    }

    // MARK: ③ 字母数字混写、数字 8 位以上

    @Test func mixedLettersAndDigitsWithEightOrMoreDigits() {
        expectGone([
            ("Order ORD20261021884412", ["20261021884412"]),
            ("Ref: A1B2C3D4E5F6G7H8", ["A1B2C3D4E5F6G7H8"]),
            ("TRK-1234-5678-9012-X", ["5678"]),
            ("sku88776655x", ["88776655"]),
            ("Txn 9X8Y7Z6W5V4U3T2S", ["9X8Y7Z6W5V4U3T2S"]),
            ("Booking K7481920365", ["7481920365"]),
        ])
    }

    @Test func mixedStringsThatStayAlone() {
        expectUntouched([
            "20261021T140533",
            "20261021T140533Z",
            "IDR2500000000",
            "1500000000VND",
            "MP3 128kbps",
            "ISO9001",
            "A4 paper x 12345",
            "Wi-Fi 6E",
        ])
    }

    // MARK: ④ 括号区号的电话

    @Test func parenthesisedAreaCodePhones() {
        expectGone([
            ("(11) 91234-0000", ["91234"]),
            ("(21) 2345-6789", ["2345"]),
            ("(31)99876-5432", ["99876"]),
            ("55 (11) 91234-0000", ["91234"]),
            ("(+34) 612 345 678", ["612"]),
            ("(0 20) 7946 0958", ["7946"]),
            ("0(11)91234-0000", ["91234"]),
        ])
    }

    @Test func parenthesesThatAreNotPhones() {
        expectUntouched([
            "Qty (12) 3 x 4",
            "Table (12) 5 guests",
            "(2) 1234",
            "(3) 12.50",
            "Burger (2) 7.80",
        ])
    }

    // MARK: ⑤ 日文地址

    @Test func japaneseAddressLines() {
        let cases: [(String, [String])] = [
            ("〒100-0001 東京都千代田区千代田1-1-1", ["100-0001", "千代田1-1-1"]),
            ("〒530-0001 大阪府大阪市北区梅田1-2-3 ビル5F", ["梅田", "1-2-3"]),
            ("東京都渋谷区神南1-2-3", ["神南", "1-2-3"]),
            ("神奈川県横浜市中区山下町100", ["山下町", "100"]),
            ("ご住所：〒150-0002 東京都渋谷区渋谷2-1-1", ["150-0002", "渋谷2"]),
            ("北海道札幌市中央区北1条西2丁目3番地", ["札幌", "2丁目"]),
        ]
        for (input, secrets) in cases {
            let out = scrubbedText(input)
            if !out.contains("[address]") { Issue.record("日文地址没抹成 [address]：\(input) → \(out)") }
            for secret in secrets where out.contains(secret) { Issue.record("还留着 \(secret)：\(input) → \(out)") }
        }
    }

    @Test func japaneseTextThatIsNotAnAddress() {
        expectUntouched([
            "東京ディズニーランド 入場券 ¥7,900",
            "合計\t¥1,280",
            "東京都内配送料 無料",
            "大阪店 2枚",
            "ご利用ありがとうございました",
        ])
    }

    // MARK: 第二套没见过的题量出来的几处（标签、三个字母打头、日文中点、聊天软件后面的手机号）

    @Test func threeLetterPrefixAfterAnIdLabel() {
        expectGone([
            ("Dowód osobisty XYZ 987654", ["987654"]),
            ("Nr dowodu CDE 246810", ["246810"]),
            ("Health fund no. KLM 4455 6677", ["4455", "6677"]),
            ("Fund number: QRS 1020 3040", ["1020", "3040"]),
        ])
        expectUntouched(["Konto EUR 1 234,50", "Rachunek PLN 45,00", "Account USD 1,250.00"])
    }

    @Test func labelsAddedAfterTheSecondBlindSet() {
        expectGone([
            ("買方統編 24681357", ["24681357"]),
            ("賣方統編：13572468", ["13572468"]),
            ("保険証 記号・番号 55-123・6789", ["6789"]),
            ("診療券番号 00048213", ["00048213"]),
            ("Patient no. 5501234", ["5501234"]),
            ("病历号 20013377", ["20013377"]),
        ])
    }

    @Test func numberAfterAChatAppNameIsAPhone() {
        expectGone([
            ("Questions? WhatsApp 9123 4567", ["9123 4567"]),
            ("WhatsApp: 6543 2100", ["6543 2100"]),
            ("Viber 8765 4321", ["8765 4321"]),
            ("微信 98765432", ["98765432"]),
        ])
        expectUntouched(["微信支付 ¥45.00", "WhatsApp Pay 12.50", "微信支付 1280"])
    }
}
