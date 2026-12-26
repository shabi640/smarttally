//
//  ScreenshotTextScrubberFullWidthTests.swift
//  financeTests · v7 · 截图记账抹信息补洞（审查 P0-6）：全角的数字、字母、`＠`、标点
//
//  审查输入：`電話 ０３－１２３４－５６７８`、`カード番号 ４１１１ １１１１ １１１１ １１１１`、`anna＠example.com`，纯规则一个都不认，
//  同一张截图里只要还有一个半角金额，候选不为空，就会发出去。
//  做法：抹之前先把全角转成半角，一对一（一个 UTF-16 单元换一个），位置不变；发出去的就是转过的那一份。
//  复核（R，P0-A / P2-F）之后收窄：只有三类一律转（全角数字 U+FF10–19、全角字母 U+FF21–3A / U+FF41–5A、`＠` U+FF20）；
//  标点和全角空格只在数字里转（`，` 只在千分位、`－` 两边是数字、`＋` 后面是数字、`（…）` 里面是数字、U+3000 两边是数字；`．` 两边是数字，或两边是字母 / 数字——邮箱的点）；
//  `：`（U+FF1A）、`／`（U+FF0F）和别的全角标点不转：`合计：63.5` 的冒号转成半角会被当成时刻、真合计从候选里消失（dev-form-zh-01 就是这个形状）。
//  `￥`（U+FFE5）、`￡`（U+FFE1）不在 U+FF01–5E 里，也不转。
//
//  全部调用同步核心 `scrub(_:systemSpans:)`（不依赖模拟器上系统的数据识别）。示例文字都是编的。
//

import Testing
import Foundation
@testable import finance

private typealias Scrub = ScreenshotTextScrubber

private func scrubbed(_ text: String) -> Scrub.Outcome {
    Scrub.scrub(text, systemSpans: [])
}

private func lines(_ outcome: Scrub.Outcome) -> [String] {
    outcome.text.components(separatedBy: .newlines)
}

@Suite("ScreenshotTextScrubber：全角（审查 P0-6）")
struct ScreenshotTextScrubberFullWidthTests {

    // MARK: 审查点名的三种输入（都混一个半角金额：以前候选不为空，会发）

    @Test func aFullWidthPhoneIsScrubbed() {
        let out = scrubbed("電話 ０３－１２３４－５６７８\nTotal\t£4.50")
        let rows = lines(out)
        #expect(rows[0] == "電話 [phone]")
        #expect(rows[1] == "Total\t£4.50")
        #expect(out.counts[.phone] == 1)
        #expect(!out.realAmountsChanged)
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text).contains("4.50"))
    }

    @Test func aFullWidthCardNumberIsScrubbedWithPlainAndIdeographicSpaces() {
        let plain = scrubbed("カード番号 ４１１１ １１１１ １１１１ １１１１\nTotal\t¥1,280")
        #expect(lines(plain)[0] == "カード番号 [number]")
        #expect(lines(plain)[1] == "Total\t¥1,280")
        #expect(!plain.realAmountsChanged)

        // 数字之间是全角空格 U+3000
        let ideographic = scrubbed("カード番号 ４１１１\u{3000}１１１１\u{3000}１１１１\u{3000}１１１１\nTotal\t¥1,280")
        #expect(lines(ideographic)[0] == "カード番号 [number]")
        #expect(lines(ideographic)[1] == "Total\t¥1,280")
        #expect(!ideographic.realAmountsChanged)
    }

    @Test func aFullWidthAtSignEmailIsScrubbed() {
        let out = scrubbed("Contact anna＠example.com\nTotal\t£4.50")
        #expect(lines(out)[0] == "Contact [email]")
        #expect(out.counts[.email] == 1)
        #expect(!out.realAmountsChanged)
    }

    @Test func anEmailWrittenInFullWidthLettersIsScrubbed() {
        let out = scrubbed("ａｎｎａ＠ｅｘａｍｐｌｅ.ｃｏｍ\nTotal\t£4.50")
        #expect(lines(out)[0] == "[email]")
        #expect(out.counts[.email] == 1)
    }

    /// 全角的句点夹在两个字母 / 数字之间要转（折过之后看）：纯全角的邮箱纯规则就认得（复核第二轮第 6 条；原来这里钉的是「不转」，
    /// 期望 `anna@example．com`，纯规则认不出，靠系统识别）。汉字旁边的 `．`（`合计．`）照旧不转。
    @Test func aFullWidthDotBetweenLettersIsFoldedSoTheEmailIsRecognised() {
        #expect(Scrub.normalized("ａｎｎａ＠ｅｘａｍｐｌｅ．ｃｏｍ") == "anna@example.com")
        let out = scrubbed("ａｎｎａ＠ｅｘａｍｐｌｅ．ｃｏｍ\nTotal\t£4.50")
        #expect(lines(out)[0] == "[email]")
        #expect(out.counts[.email] == 1)
        #expect(Scrub.normalized("合计．") == "合计．")
        #expect(Scrub.normalized("合计．５") == "合计．5")
        #expect(Scrub.normalized("第１．章") == "第1．章")
    }

    // MARK: 金额：标点一起转，不然合计变成两个数

    @Test func aFullWidthTotalWithAThousandsCommaStaysOneAmount() {
        let out = scrubbed("合計 ￥１，２８０")
        // `￥` 不转；数字、逗号转成半角 ⇒ `￥1,280`
        #expect(out.text == "合計 ￥1,280")
        let choices = TransactionAIAnalyzer.amountChoices(in: out.text)
        #expect(choices.contains("1280.00"))
        #expect(!choices.contains("1.00"), "全角逗号没转的话，`１，２８０` 会被读成 1 和 280 两个数")
        #expect(!choices.contains("280.00"))
        #expect(!out.realAmountsChanged)
    }

    @Test func punctuationIsConvertedOnlyInsideDigits() {
        // `．` 两边是数字才转；`（税込）` 里不是数字不转；`：` 不转；全角空格两边不是数字不转
        let out = scrubbed("合計　￥４２．５０（税込）：")
        #expect(out.text == "合計　￥42.50（税込）：")
    }

    @Test func eachDigitContextPunctuationIsConvertedOnlyWhenItsDigitsAreThere() {
        // 千分位逗号：前一格是数字、后面恰好 3 位数字再接非数字
        #expect(Scrub.normalized("１，２８０") == "1,280")
        #expect(Scrub.normalized("１，２３４，５６７") == "1,234,567")
        #expect(Scrub.normalized("1，280元") == "1,280元")
        #expect(Scrub.normalized("１，２３４５") == "1，2345", "后面是 4 位：不是千分位")
        #expect(Scrub.normalized("１２，０５") == "12，05", "后面是 2 位：不是千分位")
        #expect(Scrub.normalized("订单，２８０") == "订单，280", "前一格不是数字：逗号不转（数字照转）")
        // `．` `－`：两边都是数字
        #expect(Scrub.normalized("２０２６－１２－１０") == "2026-12-10")
        #expect(Scrub.normalized("ＡＢ－ＣＤ") == "AB－CD", "两边是字母：不转")
        #expect(Scrub.normalized("１２．５") == "12.5")
        #expect(Scrub.normalized("第１．章") == "第1．章")
        // `＋`：后面紧跟数字
        #expect(Scrub.normalized("＋４４ ２０") == "+44 20")
        #expect(Scrub.normalized("＋ ４４") == "＋ 44")
        // `（` `）`：里面是数字
        #expect(Scrub.normalized("＋４４（０２１）１２３４５６７８") == "+44(021)12345678")
        #expect(Scrub.normalized("（税込）") == "（税込）")
        #expect(Scrub.normalized("（０２１") == "（021", "没有收尾的 `）`：括号不转")
        #expect(Scrub.normalized("０２１）") == "021）")
        // U+3000：两边都是数字
        #expect(Scrub.normalized("４１１１\u{3000}１１１１") == "4111 1111")
        #expect(Scrub.normalized("合計\u{3000}１２") == "合計\u{3000}12")
    }

    /// 冒号和斜杠不转：转成半角会被当成时刻 / 日期边界，真合计就从候选里消失。
    @Test func theFullWidthColonAndSlashAreNeverConverted() {
        #expect(Scrub.normalized("合计：６３．５") == "合计：63.5")
        #expect(Scrub.normalized("１２．５／ｋｇ") == "12.5／kg")
        #expect(Scrub.normalized("Ｔ：０２０ ７９４６ ０９５８") == "T：020 7946 0958")
    }

    /// 复核 P0-A：`合计：63.5` 的冒号后紧跟数字，折成半角冒号会被 `moneyMentions` 当时刻跳过。
    @Test func theTotalAfterAFullWidthColonStaysAnAmountCandidate() {
        let page = "合计：63.5\n收款：100.0\n找零：36.5\n赣南脐橙\t2.5kg\t24.5"
        let out = scrubbed(page)
        #expect(out.text == page, "半角数字、全角冒号：一个字都不改")
        let choices = TransactionAIAnalyzer.amountChoices(in: out.text)
        #expect(choices.contains("63.50"), "真合计在候选里")
        #expect(choices.contains("100.00"))
        #expect(!out.realAmountsChanged)
    }

    @Test func aFullWidthTotalAfterAFullWidthColonIsAnAmountCandidateToo() {
        let out = scrubbed("合計：１，２８０")
        #expect(out.text == "合計：1,280")
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text).contains("1280.00"))
    }

    /// 复核 P2-F：`第1，2项` 的全角逗号后面不是 3 位数字，不是千分位，折成半角逗号会多出假候选 1.20。
    @Test func aFullWidthCommaThatIsNotAThousandsSeparatorDoesNotMakeAFakeAmount() {
        let out = scrubbed("第1，2项\n合计\t£4.50")
        #expect(lines(out)[0] == "第1，2项")
        let choices = TransactionAIAnalyzer.amountChoices(in: out.text)
        #expect(!choices.contains("1.20"))
        #expect(choices.contains("4.50"))
    }

    @Test func aSlashAfterAWeightKeepsTheAmountBeside() {
        let out = scrubbed("橙子 12.5／kg\t¥24.50")
        #expect(lines(out)[0] == "橙子 12.5／kg\t¥24.50")
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text).contains("24.50"))
    }

    // MARK: 位置不变

    @Test func theConversionIsOneToOneAndKeepsLengthsAndLineBreaks() {
        let text = "電話 ０３－１２３４－５６７８\n\n合計　￥１，２８０\nａｎｎａ＠ｅｘａｍｐｌｅ．ｃｏｍ\u{2028}Ｔｏｔａｌ：（税込）（０２１）　＋４４／"
        let converted = Scrub.normalized(text)
        #expect(converted.utf16.count == text.utf16.count)
        #expect(converted.components(separatedBy: .newlines).count == text.components(separatedBy: .newlines).count)
        // 逐个单元：没变的原样；变了的只能是「全角 ASCII 段减 0xFEE0」或「U+3000 → 0x20」
        let before = Array(text.utf16)
        let after = Array(converted.utf16)
        var illegal = 0
        var changed = 0
        for index in before.indices where after[index] != before[index] {
            changed += 1
            let a = before[index]
            let ok = (a >= 0xFF01 && a <= 0xFF5E && after[index] == a - 0xFEE0) || (a == 0x3000 && after[index] == 0x20)
            if !ok { illegal += 1 }
        }
        #expect(illegal == 0)
        #expect(changed > 10, "确实转了一批")
    }

    @Test func scrubbedTextHasTheSameLineCountAsTheFullWidthOriginal() {
        let text = "電話 ０３－１２３４－５６７８\nＴｏｔａｌ\t£4.50\n住所　東京都"
        let out = scrubbed(text)
        #expect(out.text.components(separatedBy: .newlines).count == text.components(separatedBy: .newlines).count)
    }

    // MARK: 不在那一段里的不转

    @Test func theFullWidthYenAndPoundSignsAreNotConverted() {
        // ￥ = U+FFE5、￡ = U+FFE1：不在 U+FF01–U+FF5E 里
        let text = "￥１２ ￡３４"
        #expect(Scrub.normalized(text) == "￥12 ￡34")
    }

    @Test func halfWidthTextIsLeftExactlyAsItWas() {
        let text = "Total\t£4.50\nBeispiel Café Müller – 14 Market Row\n電話 03-1234-5678"
        #expect(Scrub.normalized(text) == text)
    }

    @Test func halfWidthKatakanaAndKanjiAreNotTouched() {
        // 半角片假名在 U+FF61–U+FF9F（也不在转换段里）；汉字、假名本来就不动
        let text = "ｶｰﾄﾞ番号 ありがとう"
        #expect(Scrub.normalized(text) == text)
    }
}
