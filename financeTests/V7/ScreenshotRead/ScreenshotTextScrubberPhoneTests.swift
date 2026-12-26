//
//  ScreenshotTextScrubberPhoneTests.swift
//  financeTests · v7 · 抹信息：电话的洞（独立审查 `1.1-材料/截图识别发Claude/第1轮/独立审查-联网闸.md` 的 P0-1、P0-5）
//
//  P0-1：电话长得像日期（`06-12-20-25-33`、`06.12.20.25.33`）不能因为「前半截读得出一个过去的日期」就整串放过；
//        电话标签补全（`Tél` `Tfno` `Ph` 和单字母 `T:` `P:`）；点分写法认成一整串。
//  P0-5：电话标签单独一行、号码在下一行（`Phone⏎07700 900417`）。
//
//  全部走同步核心 `scrub(_:systemSpans:)`（纯规则，Mac 上确定）。号码一律编的：英国电话用 Ofcom 留给影视的
//  `020 7946 0xxx` / `0113 496 0xxx` / `07700 900xxx` / `0161 496 0xxx`，法国用 `01 99 00 xx xx` 一类的示例段之外的编造值。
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

@Suite("ScreenshotTextScrubber：电话（长得像日期的、点分的、没收进标签表的、标签单独一行的）")
struct ScreenshotTextScrubberPhoneTests {

    // MARK: P0-1 ① 电话长得像日期

    @Test func aDashedPhoneWhoseFirstThreeGroupsReadAsADateIsScrubbed() {
        let out = scrubbed("Tel 06-12-20-25-33\nTotal\t12,50 €")
        #expect(firstLine(out.text) == "Tel [phone]")
        #expect(out.counts[.phone] == 1)
        #expect(!out.realAmountsChanged)
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text) == ["12.50"])
    }

    @Test func theSameThroughASystemPhoneHit() {
        let text = "Tel 06-12-20-25-33\nTotal\t12,50 €"
        let hit = Scrub.Hit(start: 4, end: 18, kind: .phone, always: false)
        let out = scrubbed(text, system: [hit])
        #expect(firstLine(out.text) == "Tel [phone]")
        #expect(out.counts[.phone] == 1)
        #expect(!out.realAmountsChanged)
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text) == ["12.50"])
    }

    @Test func aDottedFrenchPhoneIsOnePhoneEvenThoughItsFirstThreeGroupsReadAsADate() {
        let out = scrubbed("Tél. 06.12.20.25.33\nTotal\t12,50 €")
        #expect(firstLine(out.text) == "Tél. [phone]")
        #expect(out.counts[.phone] == 1)
        #expect(!out.realAmountsChanged)
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text) == ["12.50"])
    }

    @Test func aDottedInternationalPhoneIsOnePhone() {
        let out = scrubbed("+33 6.12.20.25.33\nTotal\t12,50 €")
        #expect(firstLine(out.text) == "[phone]")
        #expect(out.counts[.phone] == 1)
        #expect(!out.realAmountsChanged)
        let labelled = scrubbed("Contact\t+33 6.12.20.25.33\nTotal\t12,50 €")
        #expect(firstLine(labelled.text) == "Contact\t[phone]")
    }

    @Test func otherDottedShapesAreOnePhone() {
        // 比利时 `0475.12.34.56`、瑞士 `079.123.45.67`：组是 1–2 位的那几段曾经被当成「小数」截断。
        expectScrubbed("Tel 0475.12.34.56", to: "Tel [phone]")
        expectScrubbed("Tel 079.123.45.67", to: "Tel [phone]")
    }

    @Test func aDottedPhoneFollowedByAnAmountDoesNotEatTheAmount() {
        expectScrubbed("Tel 06.12.20.25.33 12.50", to: "Tel [phone] 12.50")
        expectScrubbed("Tel 0161 496 0732 12.50", to: "Tel [phone] 12.50")
    }

    @Test func aPhoneFollowedByATwoDigitYearDottedDateKeepsTheDateOutOfThePhone() {
        // 空格后面的 `12.06.20` 只有三组：是日期，不是点分电话（点分电话至少四组）。
        let out = scrubbed("Tel 0161 496 0732 12.06.20")
        #expect(out.text == "Tel [phone] 12.06.20")
    }

    @Test func aDateAlonePrintedAsDateIsKept() {
        expectUntouched("Date 06-12-20\nTotal\t12,50 €")
        expectUntouched("Le 06.12.20 à 14:05")
        expectUntouched("Date 06.12.20.")
    }

    @Test func aPhoneNextToAPrintedDateOnTheSameLineIsScrubbedAndTheDateStays() {
        let out = scrubbed("Tel 0161 496 0732 · 06-12-20")
        #expect(out.text == "Tel [phone] · 06-12-20")
        #expect(out.counts[.phone] == 1)
    }

    @Test func aPrintedDateRightAfterAFullPhoneIsNotEatenByThePhone() {
        // 号码已经收够位数之后，下一组要是一个印着的日期的开头，就停在它前面（日期照旧留着）。
        expectScrubbed("Tel 0161 496 0732 06-12-20", to: "Tel [phone] 06-12-20")
        expectScrubbed("Tél. 01 42 68 53 00 06.12.20", to: "Tél. [phone] 06.12.20")
        expectScrubbed("Tel 0161 496 0732 06-12-2020", to: "Tel [phone] 06-12-2020")
        expectScrubbed("Tel 0161 496 0732 2020-12-06", to: "Tel [phone] 2020-12-06")
        expectScrubbed("Phone\t07700 900417 06/12/20", to: "Phone\t[phone] 06/12/20")
        let out = scrubbed("Tel 0161 496 0732 06-12-20\nTotal\t12,50 €")
        #expect(out.counts[.phone] == 1)
        #expect(!out.realAmountsChanged)
        #expect(DraftAudit.printedDates(in: out.text) == DraftAudit.printedDates(in: "Tel 0161 496 0732 06-12-20"))
    }

    @Test func aPhoneWhoseFirstGroupsReadAsADateStillGoesWholeBecauseItIsNotLongEnoughYet() {
        // 号码开头的几组不受影响：这时还没收够位数。
        expectScrubbed("Tel 06-12-20-25-33", to: "Tel [phone]")
        expectScrubbed("Tél. 06.12.20.25.33", to: "Tél. [phone]")
        expectScrubbed("+33 6.12.20.25.33", to: "[phone]")
    }

    @Test func aPhoneHitThatIsTheWholePrintedDateIsLeftAlone() {
        // 位数不比日期多（`06-12-2020` 是 8 位、日期也是 8 位）：它就是印着的日期。
        expectUntouched("Tel 06-12-2020")
    }

    @Test func aPhoneHitCoveringOnlyPartOfAPrintedDateIsLeftAlone() {
        let text = "Paid\t2025-03-09"
        let range = (text as NSString).range(of: "2025-03-0")
        let hit = Scrub.Hit(start: range.location, end: range.location + range.length, kind: .phone, always: false)
        let out = scrubbed(text, system: [hit])
        #expect(out.text == text)
        #expect(out.counts[.phone] == 0)
    }

    // MARK: P0-1 ② 电话标签补全

    @Test func labelsOutsideTheOldTableNowScrubTheNumberAfterThem() {
        let cases: [(String, String)] = [
            ("T: 020 7946 0958", "T: [phone]"),
            ("T : 020 7946 0958", "T : [phone]"),
            ("T：020 7946 0958", "T：[phone]"),
            ("Tél : 01 42 68 53 00", "Tél : [phone]"),
            ("Tél. 01 42 68 53 00", "Tél. [phone]"),
            ("Tfno. 912 345 678", "Tfno. [phone]"),
            ("Ph 0161 496 0732", "Ph [phone]"),
            ("Ph. 0161 496 0732", "Ph. [phone]"),
            ("P: 0113 496 0123", "P: [phone]"),
            ("M: 07700 900417", "M: [phone]"),
            ("F: 020 7946 0958", "F: [phone]"),
        ]
        for (input, expected) in cases {
            let out = scrubbed(input + "\nTotal\t12,50 €")
            let first = firstLine(out.text)
            if first != expected { Issue.record("电话标签没认：\(input) → \(first)") }
            if out.realAmountsChanged { Issue.record("金额变了：\(input)") }
            if TransactionAIAnalyzer.amountChoices(in: out.text) != ["12.50"] { Issue.record("合计没保住：\(input)") }
        }
    }

    @Test func everyAddedPhoneLabelScrubsASevenToElevenDigitNumber() {
        // 九种语言里印在小票 / 付款页上的电话缩写与写法（出处写在 `ScrubLabels.phoneLatin` 的注释里）。
        let labels = [
            "Tel", "Tel.", "Tél", "Tél.", "Telefon", "Téléphone", "Telefono", "Teléfono", "Telefone", "Telefoon",
            "Tfno", "Tfno.", "Tlf", "Tlf.", "Tlfno.", "Telf.", "Tlm", "Tlm.", "Telef.",
            "Ph", "Ph.", "Mob", "Mob.", "Mobile", "Mobile no.", "Mobile number", "Cell", "Cell.", "Cel.", "Cell phone", "Cellphone",
            "Telephone number", "Tel no.", "Tel number",
            "Fon", "Funk", "Handy", "Mobil", "Rufnummer", "Telefonnr.", "Tel.-Nr.", "Telnr.", "Handynummer", "Mobilnummer",
            "Portable", "Port.", "Fixe", "N° de téléphone", "N° de tél.",
            "Cellulare", "Numero di telefono", "Móvil", "Celular", "Número de teléfono", "Telemóvel", "Número de telefone",
            "Mobiel", "Telefoonnummer", "Mobiel nummer", "Telnr",
            "Telefon komórkowy", "Kom.", "Komórka", "Tel. kom.", "Tel. kontaktowy", "Nr telefonu", "Numer telefonu",
            "GSM", "Fax", "Fax.",
        ]
        for label in labels {
            let input = label + " 07700 900417"
            let out = scrubbed(input)
            if out.text != label + " [phone]" { Issue.record("电话标签表漏了：\(label) → \(out.text)") }
        }
    }

    /// 这几条原来用 9–11 位的号码，现在「没有标签的 9–11 位电话形状」本来就抹（`ScreenshotTextScrubberBareNumberTests`），
    /// 用来验「标签没认上」就测不出来了；换成 8 位（标签那条要 ≥ 7 位才认、裸号码规矩要 ≥ 9 位才抹），验的还是标签认没认。
    @Test func singleLetterLabelsNeedAColonRightAfterThem() {
        expectUntouched("P 12")
        expectUntouched("T 4")
        expectUntouched("Pt 2")
        expectUntouched("P 0113 4960")
        expectUntouched("T 020 79460")
        expectUntouched("M 0770 9004")
        expectUntouched("Tot: 020 79460")
        expectScrubbed("T:020 7946 0958", to: "T:[phone]")
    }

    @Test func aShortNumberAfterALabelIsNotAPhone() {
        // 号码照旧要 7–17 位数字。
        expectUntouched("Tél : 12 34")
        expectUntouched("T: 14:05")
        expectUntouched("Ph 12")
    }

    @Test func aLetterLabelStuckInsideAWordIsNotALabel() {
        expectUntouched("Graph 0161 4960")
        expectUntouched("Smt: 0161 4960")
    }

    // MARK: P0-5 标签在上一行、号码在下一行

    @Test func aPhoneLabelAloneOnALineScrubsThePhoneOnTheNextLine() {
        expectScrubbed("Phone\n07700 900417", to: "Phone\n[phone]")
        expectScrubbed("电话\n13812345678", to: "电话\n[phone]")
        expectScrubbed("Tel.:\n+44 20 7946 0958", to: "Tel.:\n[phone]")
        expectScrubbed("Mobile\n07700 900417", to: "Mobile\n[phone]")
        expectScrubbed("T:\n020 7946 0958", to: "T:\n[phone]")
        expectScrubbed("Tél :\n01 42 68 53 00", to: "Tél :\n[phone]")
        expectScrubbed("手机号\n13812345678", to: "手机号\n[phone]")
        expectScrubbed("Telefon:\n030 1234567", to: "Telefon:\n[phone]")
    }

    @Test func aPhoneOnTheLineBelowItsLabelKeepsTheAmountsAndTheLineCount() {
        let text = "Phone\n07700 900417\nTotal\t£12.50"
        let out = scrubbed(text)
        #expect(out.text == "Phone\n[phone]\nTotal\t£12.50")
        #expect(out.counts[.phone] == 1)
        #expect(!out.realAmountsChanged)
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text) == ["12.50"])
    }

    @Test func aPhoneLabelAloneOnALineBeforeSomethingThatIsNotAPhoneIsLeftAlone() {
        expectUntouched("Mobile\nTop up\t£10.00")
        expectUntouched("Phone\n£12.50")
        expectUntouched("Phone\n12 Market Row")
        expectUntouched("Phone\n2026")
        expectUntouched("T\n020 79460")
        expectUntouched("电话\n无")
    }
}
