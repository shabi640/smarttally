//
//  R7CKeeperGreetingTests.swift
//  financeTests · v7 R7C —— 掌柜频道刚打开的那一句（稿图 90）多了「我是 AI，会说错；数以卡上和账本里的为准」
//
//  出处：UI-SPEC §3.27 第 8 件那张表、i18n-en-11.js「90 掌柜的开场白多一句」。纯函数，不碰库、不碰全局状态。
//  钉四件事：中英整句逐字；两处加粗都在句子里、按先后；英文里没有弯引号 / 弯撇号（弯的在打包的 Noto Sans SC 里画成全角）；
//  英文例句里「这个月为什么比上月多」那一颗仍是 "Why is this month higher"（设计的英文稿把它写成 "…higher than last"，
//  App 不跟：那颗点下去就是一句发给掌柜的话，闸上架前不动，UNITS.md R7C 第 3 条）。
//

import Testing
import Foundation
@testable import finance

@Suite struct R7CKeeperGreetingTests {

    private static let zhSentence =
        "问账、记账、改账、改设置，都是一句话。我只说一两句，东西摆在下面的卡上；要写的，按了卡上的钮才算。我是 AI，会说错；数以卡上和账本里的为准。"
    private static let enSentence =
        "Ask, log, fix or change a setting in one sentence. I say a line or two; the rest is on the card; nothing is written until you tap its button. I'm an AI and can be wrong; for numbers, trust the cards and the ledger."

    @Test func chineseGreetingIsTheNewSentenceVerbatim() {
        let g = KeeperFormat.emptyGreeting(lang: "zh-Hans")
        #expect(g.text == Self.zhSentence)
        #expect(g.bold == ["要写的，按了卡上的钮才算", "数以卡上和账本里的为准"])
    }

    @Test func englishGreetingIsTheNewSentenceVerbatim() {
        let g = KeeperFormat.emptyGreeting(lang: "en")
        #expect(g.text == Self.enSentence)
        #expect(g.bold == ["nothing is written until you tap its button", "for numbers, trust the cards and the ledger"])
    }

    @Test func bothBoldRunsAreInTheSentenceInOrder() throws {
        for lang in ["zh-Hans", "en"] {
            let g = KeeperFormat.emptyGreeting(lang: lang)
            #expect(g.bold.count == 2)
            var from = g.text.startIndex
            for run in g.bold {
                let hit = try #require(g.text.range(of: run, range: from..<g.text.endIndex), "\(lang)：加粗「\(run)」要在句子里、且在前一处加粗之后")
                from = hit.upperBound
            }
        }
    }

    @Test func englishGreetingHasNoCurlyQuotesOrApostrophes() {
        let en = KeeperFormat.emptyGreeting(lang: "en").text
        for curly in ["\u{2019}", "\u{2018}", "\u{201C}", "\u{201D}"] {
            #expect(en.contains(curly) == false, "英文开场白里不能有弯引号 / 弯撇号 U+\(String(curly.unicodeScalars.first!.value, radix: 16, uppercase: true))")
        }
        #expect(en.contains("I'm an AI"))
    }

    @Test func englishWhyChipStaysAsIs() {
        let why = KeeperFormat.exampleRows(lang: "en").first { $0.label == "Why" }
        #expect(why != nil)
        let items = why?.items ?? []
        #expect(items.contains("Why is this month higher"))
        #expect(items.contains { $0.contains("than last") } == false)
        // 中文那一颗也没动。
        let zhWhy = KeeperFormat.exampleRows(lang: "zh-Hans").first { $0.label == "为什么" }
        #expect((zhWhy?.items ?? []).contains("这个月为什么比上月多"))
    }
}
