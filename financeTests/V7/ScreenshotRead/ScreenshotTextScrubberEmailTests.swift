//
//  ScreenshotTextScrubberEmailTests.swift
//  financeTests · v7 · 截图记账抹信息补洞（审查 P2 第 8 条）：很长的邮箱用户名不许漏开头几个字
//
//  审查：邮箱正则的用户名部分最多 64 个字，超过的那几个字留在 `[email]` 前面。
//  改成：匹配到之后往左把还连着的用户名字符（`[\p{L}\p{N}._%+\-]`）一起收进来（线性，不回溯成平方级）。
//  同步核心 `scrub(_:systemSpans:)`；示例文字都是编的。
//

import Testing
import Foundation
@testable import finance

private typealias Scrub = ScreenshotTextScrubber

private func scrubbed(_ text: String) -> Scrub.Outcome {
    Scrub.scrub(text, systemSpans: [])
}

@Suite("ScreenshotTextScrubber：很长的邮箱用户名（审查 P2-8）")
struct ScreenshotTextScrubberEmailTests {

    @Test func aEightyCharacterUserNameIsErasedCompletely() {
        let user = String(repeating: "a", count: 80)
        let out = scrubbed("Contact \(user)@example.com\nTotal\t£4.50")
        #expect(out.text == "Contact [email]\nTotal\t£4.50", "整个换成 [email]，前面一个字都不剩")
        #expect(out.counts[.email] == 1)
        #expect(!out.realAmountsChanged)
    }

    @Test func theCutOffIsTheSameForSixtyFourSixtyFiveAndTwoHundredCharacters() {
        for count in [63, 64, 65, 66, 127, 200] {
            let user = String(repeating: "b", count: count)
            #expect(scrubbed("\(user)@example.com").text == "[email]", "用户名 \(count) 个字")
        }
    }

    @Test func dotsUnderscoresPlusAndHyphensInALongUserNameAreTakenToo() {
        let user = String(repeating: "first.last_name+tag-", count: 6)        // 120 个字，开头是字母、结尾是 `-`
        let out = scrubbed("Mail me: \(user)x@example.co.uk please")
        #expect(out.text == "Mail me: [email] please")
    }

    @Test func aLongUserNameOfNonAsciiLettersAndDigitsIsTakenToo() {
        let user = String(repeating: "é9", count: 50)
        #expect(scrubbed("Courriel \(user)@exemple.fr").text == "Courriel [email]")
        let han = String(repeating: "王", count: 80)
        #expect(scrubbed("邮箱 \(han)@example.com").text == "邮箱 [email]")
    }

    @Test func whatIsNotAUserNameCharacterStopsTheWalkToTheLeft() {
        let user = String(repeating: "c", count: 90)
        #expect(scrubbed("<\(user)@example.com>").text == "<[email]>")
        #expect(scrubbed("To:(\(user)@example.com)").text == "To:([email])")
        #expect(scrubbed("a/b \(user)@example.com").text == "a/b [email]")
    }

    @Test func twoLongAddressesOnOneLineAreErasedSeparately() {
        let one = String(repeating: "d", count: 70)
        let two = String(repeating: "e", count: 75)
        #expect(scrubbed("\(one)@example.com, \(two)@example.org").text == "[email], [email]")
    }

    @Test func aShortAddressIsUnchangedByTheWalk() {
        #expect(scrubbed("Email: anna.k@example.com").text == "Email: [email]")
        #expect(scrubbed("anna.k @example.com").text == "[email]")
    }

    /// 很长一串用户名字符：线性，不是平方级（5 万个字符的一整行也在两秒内）。
    @Test func aVeryLongRunOfUserNameCharactersIsLinear() {
        let user = String(repeating: "f", count: 50_000)
        let clock = ContinuousClock()
        let started = clock.now
        let out = scrubbed("\(user)@example.com")
        let elapsed = started.duration(to: clock.now)
        #expect(out.text == "[email]")
        #expect(elapsed < .seconds(2))
    }
}
