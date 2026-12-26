//
//  ScreenshotTextScrubberTests.swift
//  financeTests · v7 · 截图记账交给掌柜 AI 读：抹信息（`ScreenshotTextScrubber`；方案 §2.3、§2.3a、所有者裁定 RULINGS 第 190 条）
//
//  这一份钉：邮箱 / 长串数字 / IBAN / 电话（纯规则那几类，Mac 上是确定的）、不抹什么、截字、抹两遍 = 抹一遍。
//  同一个目录下：`ScreenshotTextScrubberLabelTests`（题 500 的标签表，九种语言一正一反 + 三种摆法）、
//  `ScreenshotTextScrubberAmountGuardTests`（号码压过金额、真金额不许被抹掉、地址 / 单元、造出来的付款页、依赖系统识别的几条）。
//
//  ⚠️ 全部调用的是同步核心 `scrub(_:systemSpans:)`（不依赖模拟器上系统的 DataDetection）；依赖系统的那几条在 AmountGuard 那份里，
//  写成「这一类该抹」的断言。商家、人名、地址一律编的（Example / Beispiel 这类），不用真的。
//

import Testing
import Foundation
@testable import finance

private typealias Scrub = ScreenshotTextScrubber

/// 没有系统命中的核心。
private func scrubbed(_ text: String) -> Scrub.Outcome {
    Scrub.scrub(text, systemSpans: [])
}

@Suite("ScreenshotTextScrubber：抹四类、不抹金额日期、截字")
struct ScreenshotTextScrubberTests {

    // MARK: 截字

    @Test func theTruncationNumbersArePinned() {
        #expect(Scrub.truncateThreshold == 12_000)
        #expect(Scrub.keepHead == 8_000)
        #expect(Scrub.keepTail == 4_000)
    }

    @Test func twelveThousandCharactersAreLeftAlone() {
        let text = String(repeating: "a", count: 12_000)
        let result = Scrub.truncate(text)
        #expect(result.text == text)
        #expect(result.omitted == nil)
    }

    @Test func oneCharacterOverKeepsHeadAndTailAndSaysOne() {
        let text = String(repeating: "a", count: 8_000) + "m" + String(repeating: "z", count: 4_000)
        let result = Scrub.truncate(text)
        #expect(result.omitted == 1)
        #expect(result.text == String(repeating: "a", count: 8_000) + "\n[\u{2026} 省略了 1 字 \u{2026}]\n" + String(repeating: "z", count: 4_000))
    }

    @Test func theMarkerCarriesThePlainDigitCountOfTheOmittedMiddle() {
        let head = String(repeating: "a", count: 8_000)
        let tail = String(repeating: "z", count: 4_000)
        let result = Scrub.truncate(head + String(repeating: "m", count: 1_500) + tail)
        #expect(result.omitted == 1_500)
        #expect(result.text == head + "\n[\u{2026} 省略了 1500 字 \u{2026}]\n" + tail)
        #expect(!result.text.contains("1,500"), "N 不带千分位，带了会被当成金额候选")
    }

    @Test func truncationCountsCharactersNotUTF16Units() {
        // 每个「😀」是 1 个 Character、2 个 UTF-16 单元：12,000 个 Character 不截，哪怕 UTF-16 长度是 24,000。
        let text = String(repeating: "😀", count: 12_000)
        #expect(text.count == 12_000)
        #expect(Scrub.truncate(text).omitted == nil)
    }

    @Test func theMarkerNumberNeverBecomesAnAmountCandidate() {
        let filler = String(repeating: "Thank you for shopping with us\n", count: 450)
        let text = "TOTAL\t£12.50\n" + filler
        let out = scrubbed(text)
        #expect(out.omittedCharacters != nil, "13,963 字，该截")
        #expect(out.text.contains("省略了"))
        #expect(TransactionAIAnalyzer.amountChoices(in: text) == ["12.50"])
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text) == ["12.50"], "记号里的 N 不进金额候选")
    }

    @Test func truncationHappensAfterScrubbing() {
        // 邮箱在头 8,000 字里：先抹成 [email]，再截；截完的字里没有邮箱原文。
        let filler = String(repeating: "Thank you for shopping with us\n", count: 450)
        let out = scrubbed("Receipt sent to sam.ortega22@example.com\n" + filler)
        #expect(out.omittedCharacters != nil)
        #expect(out.text.contains("[email]"))
        #expect(!out.text.contains("ortega22"))
        #expect(out.counts[.email] == 1)
    }

    // MARK: 邮箱

    @Test func plainBrokenAndUppercaseEmailsAreScrubbed() {
        let broken = scrubbed("Email\tanna.k @example.com")
        #expect(broken.text == "Email\t[email]", "识字把 @ 读断（前面多一个空格）的写法也抹")
        #expect(broken.counts[.email] == 1)

        let trailingDot = scrubbed("Receipt sent to sam.ortega22@example.com.")
        #expect(trailingDot.text == "Receipt sent to [email].", "句末的点留着")

        let upper = scrubbed("TOM+RECEIPTS@EXAMPLE.ORG")
        #expect(upper.text == "[email]")
    }

    @Test func aQuantityAtAUnitPriceIsNotAnEmail() {
        let text = "3 @ 1.50\t4.50"
        let out = scrubbed(text)
        #expect(out.text == text, "域名最后一段必须是字母：`3 @ 1.50` 是三件、单价 1.50")
        #expect(out.counts[.email] == 0)
    }

    // MARK: 长串数字

    @Test func spacedDottedAndDashedLongNumbersAreScrubbed() {
        let member = scrubbed("Member no.\t7700 0123 4519 88")
        #expect(member.text == "Member no.\t[number]")
        #expect(member.counts[.number] == 1)
        #expect(member.labeledShortNumbers == 0, "12 位以上的归「长号码」，不算按标签抹的短号码")

        #expect(scrubbed("Ref 4111.1111.1111.1111").text == "Ref [number]")
        #expect(scrubbed("交易流水号\t8841 0390 2217 6605 3").text == "交易流水号\t[number]")
        #expect(scrubbed("订单号\t4120561839270015").text == "订单号\t[number]", "连写的 16 位")
    }

    @Test func aDateStuckToALongNumberIsCutOutAndKept() {
        let out = scrubbed("2025-03-09 4471 1234 5678")
        #expect(out.text == "2025-03-09 [number]", "日期不抹：把日期剪出去，剩下的 12 位照抹")
    }

    @Test func maskedCardsAmountsDatesAndShortNumbersStayUntouched() {
        let untouched = [
            "Card\tVisa •••• 4821",
            "6222 **** **** 3307",
            "TOTAL\t£1 234,56",
            "Total EUR 12 345 678.90",
            "17.05 12.19 18.24",
            "2026-11-06 12:30",
            "12/10/2026 19:05",
            "Order 20261106",
            "Gutschrift\t+2.450,00 €",
            "VAT 20%\t1.67",
        ]
        for text in untouched {
            let out = scrubbed(text)
            if out.text != text { Issue.record("不该抹的被抹了：\(text) → \(out.text)") }
            if out.counts.values.reduce(0, +) != 0 { Issue.record("不该有命中：\(text)") }
        }
    }

    @Test func threeAmountsOnOneLineAreNotAnAccountNumber() {
        // 17.05 + 12.19 + 18.24 加起来正好 12 位数字，但每一组后面都跟着「点 + 两位」：是三个金额。
        let text = "Base 17.05 12.19 18.24"
        #expect(scrubbed(text).text == text)
    }

    @Test func groupsMayBeSeparatedByOneToThreeSpaceDashDotOrSlashCharacters() {
        // 出题说明 §5.5 判漏时，数字之间最多隔 3 个空格 / 短横 / 点 / 斜杠。
        #expect(scrubbed("Card\t4111  1111  1111  1111").text == "Card\t[number]", "组间两个空格")
        #expect(scrubbed("Ref 1234 - 5678 - 9012").text == "Ref [number]", "组间 空格 短横 空格")
        #expect(scrubbed("Ref 4111/1111/1111/1111").text == "Ref [number]", "组间斜杠")
        #expect(scrubbed("Ref 4111 . 1111 . 1111 . 1111").text == "Ref [number]", "组间 空格 点 空格")
    }

    @Test func aTabOrFourOrMoreSeparatorCharactersBreakTheRun() {
        // 复核 P0-C 之后：`4111⇥1111⇥1111⇥1111` 是过 Luhn 的 16 位卡号（4111111111111111），识字把它拆成四块也要抹（卡号兜底 `cardChainHits`）；
        // 这条原来要保护的是「TAB 是识字块与块的分隔，表格里一排数不能被当成号码」，换成不过 Luhn 的一排数另钉。
        let tabbed = "1234\t5678\t9012\t3456"
        #expect(scrubbed(tabbed).text == tabbed, "TAB 是识字块与块的分隔，每块只有 4 位；这一排不过 Luhn，不是卡号")
        #expect(scrubbed("4111\t1111\t1111\t1111").text == "[number]", "过 Luhn 的 16 位卡号，识字拆成四块也抹（复核 P0-C）")
        let wide = "4111    1111    1111    1111"
        #expect(scrubbed(wide).text == wide, "组间隔 4 个空格不连")
    }

    @Test func datesAndAmountsOnTheSameLineAreNeverAnAccountNumber() {
        let lines = [
            "10/12/2026 12.50",
            "2026-12-10 14:30",
            "12.03.2026 / 45.90",
            "03/04/2026 - 1,234.50",
            "03/04/2025 - 04/05/2025",
            "10/12/2025 - 1 234 567.50",
            "TOTAL\t12.03.2026 / 45.90 EUR",
        ]
        for line in lines {
            let out = scrubbed(line)
            if out.text != line { Issue.record("日期或金额被并进了长号码：\(line) → \(out.text)") }
            if out.counts.values.reduce(0, +) != 0 { Issue.record("不该有命中：\(line)") }
        }
    }

    // MARK: IBAN

    @Test func anIbanOnAMoneyLineIsScrubbedAndTheAmountsAreUnchanged() {
        let out = scrubbed("Überweisung EUR\tan DE89 3704 0044 0532 0130 00")
        #expect(out.text == "Überweisung EUR\tan [number]", "带币种代码的行会把账号的几段当成金额候选；号码压过金额")
        #expect(ibanLikeTokensFollowedByRawDigits(in: out.text).isEmpty, "通用断言（P0-3）：「两字母 + 两数字」后面不跟原样的 ≥ 8 位数字")
        #expect(out.counts[.number] == 1)
        #expect(!out.realAmountsChanged, "掉的几段都是账号里的数字，不是真金额")
    }

    @Test func ibanShapesAreScrubbedSpacedOrSolid() {
        #expect(scrubbed("GB82 WEST 1234 5698 7654 32").text == "[number]")
        #expect(scrubbed("DE89370400440532013000").text == "[number]")
        #expect(scrubbed("Refund to\tNL91 ABNA 0417 1643 00").text == "Refund to\t[number]")
        for text in ["GB82 WEST 1234 5698 7654 32", "DE89370400440532013000", "Refund to\tNL91 ABNA 0417 1643 00"] {
            #expect(ibanLikeTokensFollowedByRawDigits(in: scrubbed(text).text).isEmpty, "通用断言（P0-3）：「两字母 + 两数字」后面不跟原样的 ≥ 8 位数字")
        }
    }

    @Test func anAmountRightAfterAnIbanIsNotSwallowed() {
        let out = scrubbed("NL91 ABNA 0417 1643 00 12,50")
        #expect(out.text == "[number] 12,50", "已知国家按注册表长度收满即止，后面的金额留着")
        #expect(!out.realAmountsChanged)
    }

    // MARK: 电话（纯规则的兜底：带 + 的国际写法、标着「电话」的）

    @Test func internationalAndLabelledPhonesAreScrubbed() {
        #expect(scrubbed("Tel: 07700 900417").text == "Tel: [phone]")
        #expect(scrubbed("Phone\t(212) 555-0147").text == "Phone\t[phone]")
        #expect(scrubbed("电话:199 0000 7316").text == "电话:[phone]")
        #expect(scrubbed("Contact\t+353 85 000 1234").text == "Contact\t[phone]")
        #expect(scrubbed("Tel 0161 496 0732 12.50").text == "Tel [phone] 12.50", "电话后面紧跟的金额不被吃进去")
    }

    @Test func aPhoneOnACurrencyCodeLineWithoutADecimalAmountIsScrubbed() {
        // 带 EUR 的行会把电话的几段整数当成金额候选；它们不带小数、不紧挨币种、左边没有总额字样：不是真金额，该抹。
        let out = scrubbed("Rechnung EUR\tTel +49 30 0000 447")
        #expect(out.text == "Rechnung EUR\tTel [phone]")
        #expect(out.counts[.phone] == 1)
        #expect(!out.realAmountsChanged)
    }

    // MARK: 数

    @Test func countsHaveAllFourKindsAndAddUpPerKind() {
        let out = scrubbed("""
            Email\tanna.k @example.com
            Phone\t+44 20 7946 0123
            Ref\t4000 1234 5678 9012
            Paid\t£4.50
            """)
        #expect(out.counts[.email] == 1)
        #expect(out.counts[.phone] == 1)
        #expect(out.counts[.number] == 1)
        #expect(out.counts[.address] == 0)
        #expect(Set(out.counts.keys) == Set(Scrub.Kind.allCases))
        #expect(out.text.contains("£4.50"))
    }

    // MARK: 抹两遍 = 抹一遍

    @Test func scrubbingTwiceEqualsScrubbingOnce() {
        let text = """
            Receipt sent to anna.k @example.com
            Überweisung EUR\tan DE89 3704 0044 0532 0130 00
            Account no.\t73016482
            Sort code
            20-45-17
            Phone\t+44 20 7946 0123
            Member no.\t7700 0123 4519 88
            TOTAL\t£22.80
            12/10/2026 19:05
            Card\tVisa •••• 4821
            """
        let once = scrubbed(text)
        let twice = scrubbed(once.text)
        #expect(once.text == twice.text)
        #expect(twice.counts.values.reduce(0, +) == 0, "第二遍什么都没有可抹")
        #expect(!once.realAmountsChanged)
    }

    @Test func scrubbingKeepsTheLineCount() {
        let text = "a\nEmail\tanna.k @example.com\n\nRef\t4000 1234 5678 9012\nz"
        let out = scrubbed(text)
        #expect(out.text.components(separatedBy: "\n").count == text.components(separatedBy: "\n").count)
    }
}
