//
//  ScreenshotTextScrubberIbanShapeTests.swift
//  financeTests · v7 · 抹信息：IBAN、长号码变了形状（小写 / 少一个空格 / 多一个空格 / 窄屏折行 / TAB 拆开 / 识字把一位认成字母）也要抹
//  （独立审查 `1.1-材料/截图识别发Claude/第1轮/独立审查-联网闸.md` 的 P0-3）
//
//  通用断言 `ibanLikeTokensFollowedByRawDigits(in:)`：抹完的字里，「两字母 + 两数字」（大写或小写）后面，不许跟着原样的 ≥ 8 位数字
//  （中间隔空格 / TAB / 换行 / 字母都算「跟着」，遇到 `[` 记号为止）。写成文件级的函数，别的套件里造出来的页也能用。
//
//  全部走同步核心 `scrub(_:systemSpans:)`（`systemSpans: []`）。号码一律编的（校验位不保证成立）。
//

import Testing
import Foundation
@testable import finance

private typealias Scrub = ScreenshotTextScrubber

private func scrubbed(_ text: String) -> Scrub.Outcome {
    Scrub.scrub(text, systemSpans: [])
}

/// 抹完的字里，每一个「两字母 + 两数字」后面（到下一个 `[` 为止）还剩多少位原样数字 ≥ 8 的，返回那一段（空数组 = 没有）。
func ibanLikeTokensFollowedByRawDigits(in text: String) -> [String] {
    guard let re = try? NSRegularExpression(pattern: #"[A-Za-z]{2}[0-9]{2}"#) else { return ["（正则编不出来）"] }
    let ns = text as NSString
    var out: [String] = []
    for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
        let from = m.range.location + m.range.length
        var tail = ns.substring(from: from)
        if let bracket = tail.firstIndex(of: "[") { tail = String(tail[tail.startIndex..<bracket]) }
        let digits = tail.unicodeScalars.filter { (s: Unicode.Scalar) -> Bool in s.value >= 0x30 && s.value <= 0x39 }.count
        if digits >= 8 { out.append(ns.substring(with: m.range) + tail) }
    }
    return out
}

@Suite("ScreenshotTextScrubber：IBAN / 长号码变了形状也抹")
struct ScreenshotTextScrubberIbanShapeTests {

    /// 一页：号码那几行 + 一行合计。号码抹掉、合计在、金额候选不变。
    private func expectPageScrubbed(_ numberLines: String, firstLines: [String]) {
        let text = numberLines + "\nTotal\t12,50 €"
        let out = scrubbed(text)
        let lines = out.text.components(separatedBy: "\n")
        let originalCount = text.components(separatedBy: "\n").count
        if lines.count != originalCount { Issue.record("行数变了：\(numberLines)") }
        let expected = firstLines + ["Total\t12,50 €"]
        if lines != expected { Issue.record("没按预期抹：\(numberLines) → \(out.text)") }
        if !ibanLikeTokensFollowedByRawDigits(in: out.text).isEmpty { Issue.record("IBAN 后面还跟着原样数字：\(out.text)") }
        if out.realAmountsChanged { Issue.record("金额变了：\(numberLines)") }
        if TransactionAIAnalyzer.amountChoices(in: out.text) != ["12.50"] { Issue.record("合计没保住：\(numberLines)") }
    }

    // MARK: 小写、少一个空格、多一个空格

    @Test func aLowercaseIbanIsScrubbed() {
        expectPageScrubbed("IBAN: nl91 abna 0417 1643 00", firstLines: ["IBAN: [number]"])
        expectPageScrubbed("iban gb29 nwbk 6016 1331 9268 19", firstLines: ["iban [number]"])
    }

    @Test func anIbanWithOneSpaceFewerIsScrubbed() {
        expectPageScrubbed("NL91ABNA 0417 1643 00", firstLines: ["[number]"])
        expectPageScrubbed("DE89 37040044 0532 0130 00", firstLines: ["[number]"])
    }

    @Test func anIbanWithAnExtraSpaceIsScrubbed() {
        expectPageScrubbed("NL91  ABNA 0417 1643 00", firstLines: ["[number]"])
        expectPageScrubbed("Refund to\tNL91 ABNA  0417  1643  00", firstLines: ["Refund to\t[number]"])
    }

    @Test func aKnownCountryIbanStopsWhereTheRegistryLengthEndsEvenWithLooseSpacing() {
        // 已知国家按注册表长度收满即止：后面的金额、币种、词都留着。
        let out = scrubbed("IBAN DE89 3704 0044 0532 0130 00 12,50 €")
        #expect(out.text == "IBAN [number] 12,50 €")
        #expect(!out.realAmountsChanged)
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text) == ["12.50"])

        let loose = scrubbed("NL91  ABNA 0417 1643 00  12,50")
        #expect(loose.text == "[number]  12,50")
        #expect(!loose.realAmountsChanged)
    }

    // MARK: 窄屏折行

    @Test func anIbanWrappedOntoTheNextLineIsScrubbedOnBothLines() {
        expectPageScrubbed("IBAN GB29 NWBK 6016 1331\n9268 19", firstLines: ["IBAN [number]", "[number]"])
        expectPageScrubbed("FR76 3000 6000 0112\n3456 7890 189", firstLines: ["[number]", "[number]"])
        expectPageScrubbed("IBAN: DE89 3704 0044\n0532 0130 00", firstLines: ["IBAN: [number]", "[number]"])
    }

    @Test func aCompleteIbanDoesNotPullInTheNextLine() {
        expectPageScrubbed("IBAN GB29 NWBK 6016 1331 9268 19\n1234 5678", firstLines: ["IBAN [number]", "1234 5678"])
    }

    @Test func aShortFirstLineWithNoUsableContinuationIsNotFoldedOntoAnUnrelatedLine() {
        // 第二行开头的字母组（`2 x Flat White`）、带小数的金额都不是 IBAN 的续行。
        let text = "IBAN GB29 NWBK 6016 1331\n2 x Flat White\t£6.80\nTotal\t£6.80"
        let out = scrubbed(text)
        let lines = out.text.components(separatedBy: "\n")
        #expect(lines.count == 3)
        #expect(lines[1] == "2 x Flat White\t£6.80")
        #expect(lines[2] == "Total\t£6.80")
        #expect(!out.realAmountsChanged)

        let amount = scrubbed("IBAN GB29 NWBK 6016 1331\n1234.50\nTotal\t£6.80")
        #expect(amount.text.components(separatedBy: "\n")[1] == "1234.50")
    }

    // MARK: TAB 拆开的卡号

    @Test func aCardNumberSplitByATabIntoTwoBlocksOfEightDigitsIsScrubbed() {
        expectPageScrubbed("4111 1111\t1111 1111", firstLines: ["[number]"])
        expectPageScrubbed("Card\t4111 1111\t1111 1111", firstLines: ["Card\t[number]"])
    }

    @Test func aTabInsideAShortOrOddRunStillBreaksIt() {
        // （原来这里还有 `4111⇥1111⇥1111⇥1111`：它是过 Luhn 的 16 位卡号，复核 P0-C 之后识字拆成四块也抹，改成不过 Luhn 的 `1234⇥5678⇥9012⇥3456`。）
        for text in ["1234\t5678", "1234\t5678\t9012\t3456", "Qty 2\t1111 2222\t£3.40", "Ref 123\t4567 8901\t£3.40"] {
            let out = scrubbed(text)
            if out.text != text { Issue.record("TAB 不该接上：\(text) → \(out.text)") }
        }
        let item = scrubbed("Qty 2\t1111 2222\t£3.40")
        #expect(TransactionAIAnalyzer.amountChoices(in: item.text) == ["3.40"])
    }

    // MARK: 识字把一位认成字母

    @Test func aDigitReadAsALookAlikeLetterInsideAGroupOfDigitsIsStillScrubbed() {
        for text in [
            "4111 l111 1111 1111",
            "4111 I111 1111 1111",
            "4111 1111 O111 1111",
            "4111 1111 1111 111o",
            "Card\t4111 1111 1111 111l",
        ] {
            expectPageScrubbed(text, firstLines: [text.hasPrefix("Card") ? "Card\t[number]" : "[number]"])
        }
    }

    @Test func aLetterInsideAShortWordIsNotReadAsADigit() {
        for text in ["Total 1O items", "Water 10l 12 packs", "Order\tIll 4111 2222"] {
            let out = scrubbed(text)
            if out.text != text { Issue.record("不该抹的被抹了：\(text) → \(out.text)") }
        }
    }

    // MARK: 词不是 IBAN（宽松收法要求字母数字里数字至少 10 个）

    @Test func wordsThatStartLikeACountryCodeWithTwoDigitsAreNotAnIban() {
        for text in ["GB12 FREE ITEMS WITH YOUR ORDER", "at10 am the shop opens daily", "de12 rue de la paix paris"] {
            let page = text + "\nTotal\t12,50 €"
            let out = scrubbed(page)
            if out.text != page { Issue.record("词被当成 IBAN 抹了：\(text) → \(out.text)") }
            if out.counts[.number] != 0 { Issue.record("不该有命中：\(text)") }
        }
    }

    @Test func aWrappedLineOfWordsIsNotAnIbanEither() {
        // 折行也一样：两行合起来凑够了字母数字的个数（17 + 5 = 22），但数字只有 7 个。
        let page = "GB12 FREE ITEMS WITH\n1234 5\nTotal\t12,50 €"
        let out = scrubbed(page)
        #expect(out.text == page)
        #expect(out.counts[.number] == 0)
    }

    // MARK: 上一轮已有的保护不能退

    @Test func theEarlierGuardsStillHold() {
        let withAmount = scrubbed("IBAN DE89 3704 0044 0532 0130 00 12,50 €")
        #expect(withAmount.text == "IBAN [number] 12,50 €")
        #expect(scrubbed("2025-03-09 4471 1234 5678").text == "2025-03-09 [number]")
        #expect(scrubbed("17.05 12.19 18.24").text == "17.05 12.19 18.24")
        #expect(scrubbed("1234\t5678").text == "1234\t5678")
        #expect(scrubbed("Total 1O items").text == "Total 1O items")
        let qty = scrubbed("Qty 2\t1111 2222\t£3.40")
        #expect(qty.text == "Qty 2\t1111 2222\t£3.40")
        #expect(TransactionAIAnalyzer.amountChoices(in: qty.text) == ["3.40"])
    }

    @Test func theHelperItselfSeesALeftoverIban() {
        #expect(!ibanLikeTokensFollowedByRawDigits(in: "NL91 ABNA 0417 1643 00").isEmpty)
        #expect(!ibanLikeTokensFollowedByRawDigits(in: "iban nl91\nabna 0417 1643 00").isEmpty)
        #expect(ibanLikeTokensFollowedByRawDigits(in: "NL[number]").isEmpty)
        #expect(ibanLikeTokensFollowedByRawDigits(in: "Ref AB12 [number] 12345678").isEmpty)
    }
}
