//
//  ScreenshotTextScrubberAccountTests.swift
//  financeTests · v7 · 抹信息：只写「Account」的账号、两栏排法（独立审查 `1.1-材料/截图识别发Claude/第1轮/独立审查-联网闸.md` 的 P0-2）
//
//  ① 单独的「账户」词就是「账号」（英 `account` / `acct` / `acc`、法 `compte`、西 `cuenta`、荷 `rekening`；意 / 德 / 葡 / 波 / 中本来就有）；
//     位数门槛不变（至少 5 个字母数字、其中至少 4 个数字；这是在等所有者答的题 545，这一轮不动）。
//  ② 两栏排法：一行全是标签（TAB 隔开）、下一行按 TAB 对着是值 ⇒ 只抹号码标签那几栏对着的格，别的栏一个字不动；格数对不上不抹。
//
//  全部走同步核心 `scrub(_:systemSpans:)`。号码、金额一律编的。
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
    if out.text != expected { Issue.record("没按预期抹：\(input) → \(out.text)") }
}

/// 不该抹：一个字不变。
private func expectUntouched(_ input: String) {
    let out = scrubbed(input)
    if out.text != input { Issue.record("不该抹的被抹了：\(input) → \(out.text)") }
}

@Suite("ScreenshotTextScrubber：只写「Account」的账号、标签一行值一行的两栏排法")
struct ScreenshotTextScrubberAccountTests {

    // MARK: ① 单独的「账户」词

    @Test func aBareAccountWordBeforeAnEightDigitNumberIsScrubbed() {
        let out = scrubbed("Sort code 20-00-00\nAccount 12345678\nAmount\t£25.00")
        let lines = out.text.components(separatedBy: "\n")
        #expect(lines.count == 3)
        #expect(lines[0] == "Sort code [number]")
        #expect(lines[1] == "Account [number]")
        #expect(lines[2] == "Amount\t£25.00")
        #expect(out.counts[.number] == 2)
        #expect(!out.realAmountsChanged)
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text) == ["25.00"])
    }

    @Test func accountWordsInTheNineLanguagesScrubTheNumberAfterThem() {
        let cases: [(String, String)] = [
            ("Acct: 12345678", "Acct: [number]"),
            ("Acct. 12345678", "Acct. [number]"),
            ("Acc 12345678", "Acc [number]"),
            ("Acc. 12345678", "Acc. [number]"),
            ("ACCOUNT\t12345678", "ACCOUNT\t[number]"),
            ("Compte : 12345678901", "Compte : [number]"),
            ("Cuenta 12345678", "Cuenta [number]"),
            ("Rekening 12345678", "Rekening [number]"),
            ("Conto 12345678", "Conto [number]"),
            ("Konto 12345678", "Konto [number]"),
            ("Conta 12345678", "Conta [number]"),
            ("Rachunek 12345678", "Rachunek [number]"),
            ("账户 12345678", "账户 [number]"),
            ("賬戶\t12345678", "賬戶\t[number]"),
        ]
        for (input, expected) in cases {
            let out = scrubbed(input)
            if out.text != expected { Issue.record("账户标签没认：\(input) → \(out.text)") }
        }
    }

    @Test func aLongerLabelStillWinsOverTheBareWord() {
        expectScrubbed("Account number 12345678", to: "Account number [number]")
        expectScrubbed("Account no. 12345678", to: "Account no. [number]")
        expectScrubbed("N° de compte 12345678901", to: "N° de compte [number]")
        expectScrubbed("Número de cuenta 12345678", to: "Número de cuenta [number]")
    }

    @Test func aBareAccountWordAloneOnALineScrubsTheNumberOnTheNextLine() {
        expectScrubbed("Account\n12345678", to: "Account\n[number]")
        expectScrubbed("Cuenta:\n12345678", to: "Cuenta:\n[number]")
    }

    @Test func aBareAccountWordBeforeSomethingThatIsNotANumberIsLeftAlone() {
        expectUntouched("Account 2026")
        expectUntouched("Account balance\t£25.00")
        expectUntouched("Account ending 4402")
        expectUntouched("Compte courant 25,00 €")
        expectUntouched("Cuenta 12,50 €")
        expectUntouched("Rekening\t€ 25,00")
        expectUntouched("Account\t12.50")
        expectUntouched("Account\t06.11.2026")
    }

    // MARK: ② 两栏排法：一行标签、一行值

    @Test func twoColumnsWithTwoLabelsScrubBothValues() {
        let out = scrubbed("Sort code\tAccount number\n20-00-00\t12345678\nAmount\t£25.00")
        let lines = out.text.components(separatedBy: "\n")
        #expect(lines.count == 3)
        #expect(lines[0] == "Sort code\tAccount number")
        #expect(lines[1] == "[number]\t[number]")
        #expect(lines[2] == "Amount\t£25.00")
        #expect(out.counts[.number] == 2)
        #expect(out.labeledShortNumbers == 2)
        #expect(!out.realAmountsChanged)
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text) == ["25.00"])
    }

    @Test func onlyTheColumnsUnderANumberLabelAreScrubbed() {
        expectScrubbed("Sort code\tAmount\n20-00-00\t£25.00", to: "Sort code\tAmount\n[number]\t£25.00")
        expectScrubbed("Amount\tSort code\n£25.00\t20-00-00", to: "Amount\tSort code\n£25.00\t[number]")
        expectScrubbed("Date\tAccount\tAmount\n10 Dec 2026\t12345678\t£25.00",
                       to: "Date\tAccount\tAmount\n10 Dec 2026\t[number]\t£25.00")
    }

    @Test func labelsWithColonsAndBareAccountWordsMakeAColumnToo() {
        expectScrubbed("Sort code:\tAccount\n20-00-00\t12345678", to: "Sort code:\tAccount\n[number]\t[number]")
        expectScrubbed("账号\t户名\n12345678\t小王", to: "账号\t户名\n[number]\t小王")
    }

    @Test func aTableWithNoNumberLabelIsLeftAlone() {
        expectUntouched("Item\tQty\tPrice\nFlat White\t2\t3.40")
        expectUntouched("Date\tAmount\n10 Dec 2026\t£25.00")
    }

    @Test func aRowWithADifferentNumberOfCellsIsLeftAlone() {
        // 格数对不上：认不准哪一栏对着哪一栏，宁可不抹也别抹错栏。
        expectUntouched("Sort code\tAccount number\n20-00-00")
        expectUntouched("Sort code\tAccount number\n20-00-00\t12345678\t£25.00")
    }

    @Test func aHeaderRowWithDigitsOrLongTextIsNotAColumnHeader() {
        // 标签行的格不带数字、不长；带数字的行不是表头。
        expectUntouched("Sort code\tOrder 2026\n20-00-00\t12345678")
        expectUntouched("Sort code\tThis cell holds a rather long sentence about something else entirely\n20-00-00\t12345678")
    }

    @Test func aColumnValueThatIsARealAmountIsStillGuarded() {
        // 和金额重叠照旧不抹（`always: false`）：`250000 GBP` 里的 250000 紧挨币种代码，是金额（北欧 / 匈牙利的整数写法）。
        // 这一行不能再带小数金额：同行有小数金额时，裸整数不当金额候选（`DraftAudit.moneyMentions`），那样守卫就看不见它了。
        let text = "Account\tAmount\n250000 GBP\tdue"
        let out = scrubbed(text)
        #expect(out.text == text)
        #expect(out.counts[.number] == 0)
        #expect(!out.realAmountsChanged)
    }
}
