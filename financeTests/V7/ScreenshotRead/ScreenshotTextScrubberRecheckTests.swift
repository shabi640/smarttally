//
//  ScreenshotTextScrubberRecheckTests.swift
//  financeTests · v7 · 抹信息：独立复核员 R 在第 1.5 轮之后挑出的号码 / 电话的边（复核 P0-B、P0-C、P1-A、P1-B、P1-D，加全角邮箱里的点）
//
//  全部走同步核心 `scrub(_:systemSpans:)`（纯规则，Mac 上确定）。号码、金额一律编的。
//

import Testing
import Foundation
@testable import finance

private typealias Scrub = ScreenshotTextScrubber

private func scrubbed(_ text: String, system: [Scrub.Hit] = []) -> Scrub.Outcome {
    Scrub.scrub(text, systemSpans: system)
}

private func firstLine(_ text: String) -> String {
    text.components(separatedBy: "\n").first ?? ""
}

/// 该抹：整段文字抹完恰好是 `expected`。
private func expectScrubbed(_ input: String, to expected: String) {
    let out = scrubbed(input)
    if out.text != expected { Issue.record("没按预期抹：\(input) → \(out.text)") }
}

/// 不该抹：一个字不变。
private func expectUntouched(_ input: String) {
    let out = scrubbed(input)
    if out.text != input { Issue.record("不该抹的被抹了：\(input) → \(out.text)") }
}

@Suite("ScreenshotTextScrubber：复核挑出的号码 / 电话边")
struct ScreenshotTextScrubberRecheckTests {

    // MARK: P0-B 三组点分的电话 / 身份号不是「真金额」

    @Test func threeGroupDottedPhonesAndIdNumbersAreScrubbed() {
        let cases: [(String, String)] = [
            ("Tfno. 912.345.678", "Tfno. [phone]"),
            ("Tel 030.123.456", "Tel [phone]"),
            ("DNI 12.345.678-Z", "DNI [number]"),
        ]
        for (input, expected) in cases {
            let out = scrubbed(input + "\nTotal 12,50 €")
            if firstLine(out.text) != expected { Issue.record("没抹：\(input) → \(out.text)") }
            if out.realAmountsChanged { Issue.record("金额变了：\(input)") }
            if TransactionAIAnalyzer.amountChoices(in: out.text) != ["12.50"] { Issue.record("合计没保住：\(input)") }
        }
    }

    @Test func thousandsSeparatedAmountsStayRealAmounts() {
        expectUntouched("Cuenta: 45.800")
        expectUntouched("Total 1.234.567")
        expectUntouched("€ 12.345.678")
        // 带千分位、没有小数、数字 ≥ 8 位的：要挨着币种或左边有总额字样才算真金额（电话命中碰上它就放过）。
        let total = "TOTAL\t12.345.678"
        let range = (total as NSString).range(of: "12.345.678")
        let hit = Scrub.Hit(start: range.location, end: range.location + range.length, kind: .phone, always: false)
        #expect(scrubbed(total, system: [hit]).text == total)
        let currency = "Amount EUR 12.345.678"
        let range2 = (currency as NSString).range(of: "12.345.678")
        let hit2 = Scrub.Hit(start: range2.location, end: range2.location + range2.length, kind: .phone, always: false)
        #expect(scrubbed(currency, system: [hit2]).text == currency)
    }

    // MARK: P1-A 单字母标签 + 「日期 时刻」不是电话

    @Test func aSingleLetterLabelBeforeADateAndATimeIsNotAPhone() {
        for input in ["F: 06/12/26 14:05", "F: 10/12/2026 14:05", "T: 06/12/26 14:05"] {
            let page = input + "\nTotal 12,50 €"
            let out = scrubbed(page)
            if out.text != page { Issue.record("日期被当成电话抹了：\(input) → \(out.text)") }
            if out.counts[.phone] != 0 { Issue.record("不该有电话命中：\(input)") }
            if TransactionAIAnalyzer.amountChoices(in: out.text) != ["12.50"] { Issue.record("合计没保住：\(input)") }
        }
    }

    @Test func aDateInsideAPhoneStillFollowsTheSameSeparator() {
        // 日期后面接着的是和日期里同一种分隔符再接数字（电话的组都用同一种分隔符）⇒ 日期是电话自己的前半截。
        expectScrubbed("Tel 06-12-20-25-33", to: "Tel [phone]")
        expectScrubbed("Tél. 06.12.20.25.33", to: "Tél. [phone]")
        expectScrubbed("+33 6.12.20.25.33", to: "[phone]")
        expectScrubbed("Tel 06/12/20/25/33", to: "Tel [phone]")
    }

    // MARK: P1-B 「账单」字后面的日期不是号码

    @Test func aDateAfterABillWordIsNotAnAccountNumber() {
        let inputs = [
            "CUENTA\n10/12/2026 14:05", "Cuenta: 10/12/26", "REKENING\n10-12-2026 14:05", "CONTO\n10/12/2026 14:05",
            "RACHUNEK\n10.12.2026 14:05", "Cuenta\tMesa\n10/12/26\t4",
        ]
        for input in inputs {
            let page = input + "\nTotal 12,50 €"
            let out = scrubbed(page)
            if out.text != page { Issue.record("日期被当成号码抹了：\(input) → \(out.text)") }
            if out.counts[.number] != 0 { Issue.record("不该有号码命中：\(input)") }
        }
    }

    @Test func aSortCodeShapedLikeADateIsStillAccountNumberBecauseTheLabelSaysSo() {
        expectScrubbed("Sort code 07-01-16", to: "Sort code [number]")
        expectScrubbed("Sort code\n07-01-16", to: "Sort code\n[number]")
        expectScrubbed("Sort code\tAmount\n07-01-16\t£25.00", to: "Sort code\tAmount\n[number]\t£25.00")
        expectScrubbed("Sort code\t07-01-16", to: "Sort code\t[number]")
    }

    // MARK: P0-C 折行 / TAB 的卡号和 IBAN

    /// 复核的断言：抹完的字里，跨 TAB / 换行 / 空格相连的数字（每段数字至少 3 位）合起来 ≥ 12 位的，不许原样留着。
    private func leftoverDigitRuns(in text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: #"\d{3,}(?:[ \t\n]{1,6}\d{3,})*"#) else { return ["（正则编不出来）"] }
        let ns = text as NSString
        var out: [String] = []
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let run = ns.substring(with: m.range)
            let digits = run.unicodeScalars.filter { (s: Unicode.Scalar) -> Bool in s.value >= 0x30 && s.value <= 0x39 }.count
            if digits >= 12 { out.append(run) }
        }
        return out
    }

    @Test func foldedIbansAndTabOrLineSplitCardNumbersAreScrubbed() {
        let cases: [(String, [String])] = [
            ("IBAN GB29 NWBK\n6016 1331\n9268 19", ["IBAN [number]", "[number]", "[number]"]),
            ("NL91\nABNA 0417 1643 00", ["[number]", "[number]"]),
            ("4111\t1111\t1111\t1111", ["[number]"]),
            ("4111 1111\t1111\t1111", ["[number]"]),
            ("3782 822463\t10005", ["[number]"]),
            ("4111 1111\n1111 1111", ["[number]", "[number]"]),
            ("Card\t5555\t5555\t5555\t4444", ["Card\t[number]"]),
        ]
        for (input, expectedLines) in cases {
            let page = input + "\nTotal 12,50 €"
            let out = scrubbed(page)
            let lines = out.text.components(separatedBy: "\n")
            if lines != expectedLines + ["Total 12,50 €"] { Issue.record("没按预期抹：\(input) → \(out.text)") }
            if !leftoverDigitRuns(in: out.text).isEmpty { Issue.record("还留着相连的数字：\(input) → \(out.text)") }
            if !ibanLikeTokensFollowedByRawDigits(in: out.text).isEmpty { Issue.record("IBAN 后面还跟着原样数字：\(input)") }
            if out.realAmountsChanged { Issue.record("金额变了：\(input)") }
            if TransactionAIAnalyzer.amountChoices(in: out.text) != ["12.50"] { Issue.record("合计没保住：\(input)") }
        }
    }

    @Test func aRowOfNumbersThatIsNotACardNumberIsLeftAlone() {
        // 不过 Luhn 的一排数、年份表头、带小数的金额：隔着 TAB 排开也不是卡号。
        for input in ["1200\t1350\t1100\t1475", "1234\t5678\t9012\t3456", "2023\t2024\t2025\t2026", "Qty 2\t4.50\t9.00",
                      "1200\n1350\n1100\n1475"] {
            expectUntouched(input)
        }
        let luhn = "2023202420252026"
        // 年份表头恰好过 Luhn（所以才要另加「四位、1900–2100」那一条）；真卡号不受影响。
        var sum = 0
        for (offset, ch) in luhn.reversed().enumerated() {
            var digit = Int(String(ch)) ?? 0
            if offset % 2 == 1 {
                digit *= 2
                if digit > 9 { digit -= 9 }
            }
            sum += digit
        }
        #expect(sum % 10 == 0, "2023202420252026 过 Luhn：年份表头靠 isYearRow 挡")
    }

    @Test func aThreeLineIbanNeedsEnoughDigitsAndAFoldedLetterLineNeedsThemToo() {
        // 数字至少 10 个那道照旧：三行的词不是 IBAN。
        let page = "GB12 FREE ITEMS\nWITH 1 2\nOTHER 3 4\nTotal 12,50 €"
        expectUntouched(page)
    }

    // MARK: P1-D 括号和几种短横的电话

    @Test func bracketedAndUnicodeDashPhonesAreScrubbed() {
        let cases: [(String, String)] = [
            ("Tel: +44 (0)20 7946 0958", "Tel: [phone]"),
            ("+44(0)20 7946 0958", "[phone]"),
            ("电话：(021)12345678", "电话：[phone]"),
            ("TEL 03(1234)5678", "TEL [phone]"),
            ("電話 03\u{30FC}1234\u{30FC}5678", "電話 [phone]"),
            ("Tel 020\u{2010}7946\u{2010}0958", "Tel [phone]"),
            ("Tel 020\u{2011}7946\u{2011}0958", "Tel [phone]"),
            ("Tel 020\u{2012}7946\u{2012}0958", "Tel [phone]"),
            ("Tel 020\u{2013}7946\u{2013}0958", "Tel [phone]"),
            ("Tel 020\u{2212}7946\u{2212}0958", "Tel [phone]"),
        ]
        for (input, expected) in cases {
            let out = scrubbed(input + "\nTotal 12,50 €")
            if firstLine(out.text) != expected { Issue.record("没认出这种电话：\(input) → \(out.text)") }
            if out.realAmountsChanged { Issue.record("金额变了：\(input)") }
            if TransactionAIAnalyzer.amountChoices(in: out.text) != ["12.50"] { Issue.record("合计没保住：\(input)") }
        }
    }

    @Test func shortRangesAndParenthesisedCountsAreNotPhones() {
        expectUntouched("Tel 10\u{2013}12 Uhr")
        let page = "(2) Flat White\t6.80\nTotal 12,50 €"
        let out = scrubbed(page)
        #expect(out.text == page)
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text).contains("6.80"))
    }

    // MARK: P0-C 收窄：只认卡号的印法

    @Test func aColumnOfPricesThatHappensToPassLuhnIsNotACardNumber() {
        // 一列每行一个整数价格（日元 / 韩元 / 台币常见，没有币种记号，不算真金额）。下面每一排都**过 Luhn**，是因为首位或组长被挡下的：
        //  · 首位是 1（卡号的发卡行首位只有 2–6）：`1280 1500 2400 1010`、`1500 2400 3600 1050`、`1980 1500 2400 1070`；
        //  · 首位 2、但组长不是卡号的印法（4-4-3-4、5-4-3-4）：`2400 2400 800 3600`、`24000 1200 500 3600`。
        let columns = [
            "1280\n1500\n2400\n1010", "1500\t2400\t3600\t1050", "1980\n1500\n2400\n1070",
            "2400\n2400\n800\n3600", "24000\t1200\t500\t3600",
            "1280\n1500\n2400\n3600", "1500\t2400\t3600\t4800",
        ]
        for column in columns {
            let out = scrubbed(column)
            if out.text != column { Issue.record("价格被当成卡号抹了：\(column) → \(out.text)") }
            if out.counts[.number] != 0 { Issue.record("不该有号码命中：\(column)") }
            if out.realAmountsChanged { Issue.record("金额变了：\(column)") }
        }
    }

    @Test func theCardPrintingShapesStillScrub() {
        // 整 4 位的四组（首位 2–6）、Amex 的 4-6-5、Diners 的 4-6-4；每一道缝是 TAB 或换行。
        let cases: [(String, [String])] = [
            ("4111\t1111\t1111\t1111", ["[number]"]),
            ("4111 1111\n1111 1111", ["[number]", "[number]"]),
            ("3782 822463\t10005", ["[number]"]),
            ("3056 930902\t5904", ["[number]"]),
            ("6011\t1111\t1111\t1117", ["[number]"]),
            ("2223\n0031\n2200\n3222", ["[number]", "[number]", "[number]", "[number]"]),
        ]
        for (input, expectedLines) in cases {
            let out = scrubbed(input + "\nTotal 12,50 €")
            let lines = out.text.components(separatedBy: "\n")
            if lines != expectedLines + ["Total 12,50 €"] { Issue.record("卡号没抹：\(input) → \(out.text)") }
        }
    }
}
