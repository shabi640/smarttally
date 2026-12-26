//
//  FixRepayHintTests.swift
//  financeTests · v7 AI 接口批 · 小修：回执卡教「怎么还钱」的那半句，只在没联网的掌柜认得出时才印
//
//  背景：别人付的 AA 付掉之后，回执卡小字会教一句还款话（「还了说「还小李 24」」/ `to repay say "pay Li back 24"`）。没联网的闸
//  （`KeeperIOUPhrases.needsTools`，`handleOnDevice` 的第一步）认不出几种名字的样子 —— 英文两个词以上的名字（"Li Wei" / "Mr Li"）、带重音的、
//  中文句子里带标点或超过 6 个字的拉丁名……用户照着说那一句，没联网的掌柜把它当一笔花销办、摆出花销草稿卡，按了就把还款记成花销。
//  闸上架前不动，所以由回执卡自己判：要教的那一句只读地交给 `needsTools`，回 true 才印；认不出就不印（主币种只剩「AA 4 人 · 小李付的」，
//  外币只剩第一行「AA 4 人 · 小李付的 · JPY 日元」，没有换行）。认得出时和原来逐字相同。
//
//  钉的：
//  · 认得出的（中文小李 / 阿杰 / 老王、英文 Li / Jay / Mum）× 主币种 / 外币：整句逐字等于旧格式，而且引号里那一句 `needsTools` 为 true；
//  · 认不出的（英文 Li Wei / Mr Li / Aunt May）：外币只有一行、主币种没有「to repay say」；开头「AA」/ split 的规矩照旧；
//  · 不变式：一大串名字 × 中英 × 主币种 / 外币 × 人数，小字里有没有那半句 ⇔ `needsTools(那一句)`，有的时候取出引号里那一句再问也是 true；
//  · 几种点名要实测的名字（拉丁两个词放在中文句里、带标点、较长的拉丁名、中文名放英文界面里、带重音）：印还是不印由闸决定，这里照实钉；
//    闸以后学会了某种写法，这里对应一行会红 —— 到时候照新行为改那一行，不是改闸去迁就它；
//  · 走真路（登记草稿 → `approve`）：英文 Li Wei 外币一行、Mr Li 主币种一行没有教还钱那半句、中文小李外币两行照旧；评测出口 `sub` 就是新的那一句、没有多出键。
//  主币种一律显式设成 GBP（结束时还原）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct FixRepayHintTests {

    typealias Copy = AssistantPreviewCopy

    let home = "GBP"
    /// 主币种（nil）与四种外币；金额是「我的那份」，同真路里 `KeeperBankCopy.chipAmount` 的入参。
    let cases: [(code: String?, amount: Double)] = [(nil, 24), ("JPY", 3000), ("CNY", 12.5), ("EUR", 12.5), ("USD", 20)]

    // MARK: 小件

    /// 照 `AssistantPreviewDraft` 里调用 `owedShareSub` 的那一处拼参数（同真路）。
    func sub(people: Int?, payer: String, code: String?, amount: Double, _ lang: String) -> String {
        let c = code ?? home
        let cur = code.flatMap { Copy.receiptCurrency($0, home: home, lang) }
        return Copy.owedShareSub(people: people, payer: payer, say: KeeperBankCopy.chipAmount(amount, c), currency: cur,
                                 repayName: cur == nil ? nil : Copy.repayCurrencyName(c, lang), lang)
    }

    /// 回执卡要教的那一句（引号里的，一个字不差），在测试里照旧格式单独写一遍。
    /// 英文那一支照 App 一样过一遍 `ST.straightQuotes`（`L()` 的英文那半一律换直引号，名单里的弯撇号 "O’Brien" 印出来是直撇号）；中文那一支不过，同 `L()`。
    func sentence(payer: String, code: String?, amount: Double, _ lang: String) -> String {
        let c = code ?? home
        let say = KeeperBankCopy.chipAmount(amount, c)
        let amountText = code.flatMap { Copy.receiptCurrency($0, home: home, lang) } == nil ? say : "\(say) \(Copy.repayCurrencyName(c, lang))"
        return lang == "en" ? ST.straightQuotes("pay \(payer) back \(amountText)") : "还\(payer) \(amountText)"
    }

    /// 改前的整句（没有判、永远印那半句）。
    func oldFormat(people: Int?, payer: String, code: String?, amount: Double, _ lang: String) -> String {
        let en = lang == "en"
        let kind: String
        if let people, people >= 2 { kind = en ? "split ×\(people)" : "AA \(people) 人" } else { kind = en ? "split" : "AA" }
        let said = sentence(payer: payer, code: code, amount: amount, lang)
        guard let code, let cur = Copy.receiptCurrency(code, home: home, lang) else {
            return en ? ST.straightQuotes("\(kind) · \(payer) paid · to repay say \"\(said)\"") : "\(kind) · \(payer)付的 · 还了说「\(said)」"
        }
        return en ? ST.straightQuotes("\(kind) · \(payer) paid · \(cur)\nto repay say \"\(said)\"") : "\(kind) · \(payer)付的 · \(cur)\n还了说「\(said)」"
    }

    /// 去掉那半句之后该剩下的（只剩第一行 / 主币种那一截）。
    func headOnly(people: Int?, payer: String, code: String?, _ lang: String) -> String {
        let en = lang == "en"
        let kind: String
        if let people, people >= 2 { kind = en ? "split ×\(people)" : "AA \(people) 人" } else { kind = en ? "split" : "AA" }
        let base = en ? ST.straightQuotes("\(kind) · \(payer) paid") : "\(kind) · \(payer)付的"
        guard let code, let cur = Copy.receiptCurrency(code, home: home, lang) else { return base }
        return "\(base) · \(cur)"
    }

    /// 小字里「还了说「…」」/ `to repay say "…"` 引号里的那一句；没有那半句回 nil。
    func quoted(_ sub: String, _ lang: String) -> String? {
        if lang == "en" {
            guard let open = sub.range(of: "to repay say \""), let close = sub.lastIndex(of: "\""), close >= open.upperBound else { return nil }
            return String(sub[open.upperBound..<close])
        }
        guard let open = sub.range(of: "还了说「"), let close = sub.lastIndex(of: "」"), close >= open.upperBound else { return nil }
        return String(sub[open.upperBound..<close])
    }

    // MARK: 认得出的：照印，逐字同改前

    @Test func recognisedNamesStillGetTheHalfSentenceWordForWord() {
        for (lang, names) in [("zh-Hans", ["小李", "阿杰", "老王"]), ("en", ["Li", "Jay", "Mum"])] {
            for payer in names {
                for people in [4, nil, 1] as [Int?] {
                    for (code, amount) in cases {
                        let got = sub(people: people, payer: payer, code: code, amount: amount, lang)
                        #expect(got == oldFormat(people: people, payer: payer, code: code, amount: amount, lang))
                        let said = quoted(got, lang)
                        #expect(said == sentence(payer: payer, code: code, amount: amount, lang))
                        #expect(KeeperIOUPhrases.needsTools(said ?? ""))
                        #expect(got.contains("\n") == (code != nil))
                    }
                }
            }
        }
    }

    @Test func recognisedNamesKeepTheLiteralTextsOfTheOldCard() {
        #expect(Copy.owedShareSub(people: 4, payer: "小李", say: "24", "zh-Hans") == "AA 4 人 · 小李付的 · 还了说「还小李 24」")
        #expect(Copy.owedShareSub(people: nil, payer: "老王", say: "24", "zh-Hans") == "AA · 老王付的 · 还了说「还老王 24」")
        #expect(Copy.owedShareSub(people: 4, payer: "Jay", say: "24", "en") == "split ×4 · Jay paid · to repay say \"pay Jay back 24\"")
        #expect(Copy.owedShareSub(people: 4, payer: "阿杰", say: "3000", currency: "JPY 日元", repayName: "日元", "zh-Hans")
                == "AA 4 人 · 阿杰付的 · JPY 日元\n还了说「还阿杰 3000 日元」")
        #expect(Copy.owedShareSub(people: 4, payer: "Mum", say: "3000", currency: "JPY yen", repayName: "yen", "en")
                == "split ×4 · Mum paid · JPY yen\nto repay say \"pay Mum back 3000 yen\"")
        #expect(Copy.owedShareSub(people: 1, payer: "Li", say: "12.50", currency: "CNY yuan", repayName: "yuan", "en")
                == "split · Li paid · CNY yuan\nto repay say \"pay Li back 12.50 yuan\"")
    }

    // MARK: 认不出的：不印那半句

    @Test func englishMultiWordNamesGetNoHalfSentence() {
        for payer in ["Li Wei", "Mr Li", "Aunt May"] {
            // 一个词的 `pay Li back` 闸认得，两个词以上的不认
            #expect(KeeperIOUPhrases.needsTools("pay \(payer) back 3000 yen") == false)
            for people in [4, nil, 1] as [Int?] {
                for (code, amount) in cases {
                    let got = sub(people: people, payer: payer, code: code, amount: amount, "en")
                    #expect(got == headOnly(people: people, payer: payer, code: code, "en"))
                    #expect(got.contains("\n") == false)
                    #expect(got.contains("repay") == false)
                    #expect(got.contains("pay \(payer) back") == false)
                }
            }
        }
    }

    @Test func theLiteralTextsWithoutTheHalfSentence() {
        // 外币：只剩第一行
        #expect(Copy.owedShareSub(people: 4, payer: "Li Wei", say: "3000", currency: "JPY yen", repayName: "yen", "en")
                == "split ×4 · Li Wei paid · JPY yen")
        #expect(Copy.owedShareSub(people: 4, payer: "Aunt May", say: "12.50", currency: "EUR euro", repayName: "euro", "en")
                == "split ×4 · Aunt May paid · EUR euro")
        // 主币种：把「 · to repay say …」那一截去掉
        #expect(Copy.owedShareSub(people: 4, payer: "Mr Li", say: "24", "en") == "split ×4 · Mr Li paid")
        #expect(Copy.owedShareSub(people: 4, payer: "Mr Li", say: "24", currency: nil, repayName: nil, "en") == "split ×4 · Mr Li paid")
        // 不知道几个人 / 只有一个人：开头照旧是 split
        #expect(Copy.owedShareSub(people: nil, payer: "Li Wei", say: "3000", currency: "JPY yen", repayName: "yen", "en") == "split · Li Wei paid · JPY yen")
        #expect(Copy.owedShareSub(people: 1, payer: "Mr Li", say: "24", "en") == "split · Mr Li paid")
        // 中文界面里的拉丁两个词：付的前面不加空格，同有那半句时的写法
        #expect(Copy.owedShareSub(people: 4, payer: "Li Wei", say: "3000", currency: "JPY 日元", repayName: "日元", "zh-Hans")
                == "AA 4 人 · Li Wei付的 · JPY 日元")
        #expect(Copy.owedShareSub(people: nil, payer: "Li Wei", say: "24", "zh-Hans") == "AA · Li Wei付的")
    }

    // MARK: 不变式：回执卡永远不教认不出的句子

    @Test func theHalfSentenceIsPrintedIffTheOfflineGateRecognisesIt() {
        let names = ["小李", "阿杰", "老王", "Li", "Jay", "Mum", "Sam", "Li Wei", "Mr Li", "Aunt May", "O'Brien", "Mary-Jane", "Charlotte",
                     "José", "Zoë",
                     // 再多几种：中文带姓氏的、以「钱」「买」开头的真名字（闸把「还钱…」「还买…」当成别的意思）、带点的称呼、弯撇号、「Me」
                     "李小龙", "王阿姨", "钱多多", "买买提", "Dr. Li", "Anna Maria", "Li-Wei", "O’Brien", "Me"]
        var printed = 0
        var dropped = 0
        for lang in ["zh-Hans", "en"] {
            for payer in names {
                for people in [4, nil, 1] as [Int?] {
                    for (code, amount) in cases {
                        let said = sentence(payer: payer, code: code, amount: amount, lang)
                        let gateKnows = KeeperIOUPhrases.needsTools(said)
                        let got = sub(people: people, payer: payer, code: code, amount: amount, lang)
                        let taught = quoted(got, lang)
                        #expect((taught != nil) == gateKnows)
                        if let taught {
                            printed += 1
                            #expect(taught == said)
                            #expect(KeeperIOUPhrases.needsTools(taught))      // 回执卡永远不教认不出的句子
                            #expect(got == oldFormat(people: people, payer: payer, code: code, amount: amount, lang))
                        } else {
                            dropped += 1
                            #expect(got == headOnly(people: people, payer: payer, code: code, lang))
                            #expect(got.contains("\n") == false)
                            #expect(got.contains("还了说") == false)
                            #expect(got.contains("repay") == false)
                        }
                    }
                }
            }
        }
        // 两边都要有，免得整个循环空转或全一边倒
        #expect(printed > 0)
        #expect(dropped > 0)
    }

    // MARK: 点名要实测的几种名字（照闸现在的行为钉；`prints` = 没联网的闸认得出那一句）

    @Test func namesThePlanCalledOutAreDecidedByTheGate() {
        // (界面语言, 付钱的人, 印不印)
        let table: [(lang: String, payer: String, prints: Bool)] = [
            // 中文句子里付钱的人是拉丁字母的两个词：`还Li Wei 3000 日元` —— 闸的名字是「一段连着的汉字 / 字母」（`namedRepay` 的 `[\p{Han}A-Za-z]{1,6}?`），中间有空格就认不出
            ("zh-Hans", "Li Wei", false),
            // 名字里带标点：中文句子里撇号 / 连字符不在上面那一段里；英文 `pay <名字> back` 的名字段是 `[A-Za-z'\-]+`，撇号和连字符都收
            ("zh-Hans", "O'Brien", false), ("zh-Hans", "Mary-Jane", false),
            ("en", "O'Brien", true), ("en", "Mary-Jane", true),
            // 较长的拉丁名：中文句子里名字段最多 6 个字符（Charlotte 9 个）；英文那一条不限长度
            ("zh-Hans", "Charlotte", false), ("en", "Charlotte", true),
            // 英文界面里的中文名：`pay 小李 back 24` 的名字段只收拉丁字母
            ("en", "小李", false),
            // 带重音的名字：两条名字段都只收 A–Z，é / ë 不在其中
            ("zh-Hans", "José", false), ("zh-Hans", "Zoë", false), ("en", "José", false), ("en", "Zoë", false),
            // 英文两个词以上
            ("en", "Li Wei", false), ("en", "Mr Li", false), ("en", "Aunt May", false),
            // 反过来：一个词的拉丁名 / 常见中文名两边都认
            ("zh-Hans", "Li", true), ("zh-Hans", "Jay", true), ("en", "Sam", true), ("zh-Hans", "小李", true),
            // 闸把「还钱…」「还买…」读成别的意思：以「钱」开头、以「买」这类动词开头的真名字认不出
            ("zh-Hans", "钱多多", false), ("zh-Hans", "买买提", false),
        ]
        for row in table {
            for (code, amount) in cases {
                let got = sub(people: 4, payer: row.payer, code: code, amount: amount, row.lang)
                let said = sentence(payer: row.payer, code: code, amount: amount, row.lang)
                #expect(KeeperIOUPhrases.needsTools(said) == row.prints)
                #expect((quoted(got, row.lang) != nil) == row.prints)
                #expect(got.contains("\n") == (row.prints && code != nil))
            }
        }
    }

    // MARK: 走真路：登记草稿 → 按「付款」→ 回执卡

    private func pay(_ w: AIC1World, _ draft: ReceiptDraft) -> (card: KeeperDraftCardModel, outcome: AssistantPreviewOutcome) {
        let turn = w.chat.begin(said: "", at: w.clock.now, scrollsIntoView: false)
        let card = w.previews.registerDraft(draft, learnRule: nil, utterance: "", context: w.context, now: w.clock.now, lang: w.lang,
                                            turn: turn)
        return (card, w.previews.approve(card.previewID))
    }

    private func elsePaid(_ w: AIC1World, code: String, total: Double, payer: String) throws -> ReceiptDraft {
        let food = try #require(ShopNaming.resolve("Food", context: w.context))
        var draft = ReceiptDraft(shopID: food.id, merchant: "Ramen", amount: total, currencyCode: code,
                                 date: MockupFixture.date(2026, 11, 24, 8, 30))
        draft.stickers = [.aa]
        draft.aa = AASplitDraft.even(total: total, people: 4, currency: code, payer: payer)
        return draft
    }

    @Test func englishLiWeiForeignSplitIsOneLineOnTheRealPath() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        let w = try AIC1World(lang: "en")
        StreetSettings.homeCurrency = home
        let (card, outcome) = pay(w, try elsePaid(w, code: "JPY", total: 12000, payer: "Li Wei"))
        #expect(outcome.status == .applied)
        let stub = try #require(card.outcome)
        #expect(stub.sub == "split ×4 · Li Wei paid · JPY yen")
        #expect(stub.subBold == ["JPY yen"])
        #expect(outcome.stub?.subBold == ["JPY yen"])
        #expect(outcome.fields["paid_by"]?.stringValue == "Li Wei")
    }

    @Test func englishMrLiHomeCurrencySplitHasNoRepayHalfOnTheRealPath() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        let w = try AIC1World(lang: "en")
        StreetSettings.homeCurrency = home
        let (card, outcome) = pay(w, try elsePaid(w, code: "GBP", total: 96, payer: "Mr Li"))
        #expect(outcome.status == .applied)
        let stub = try #require(card.outcome)
        #expect(stub.sub == "split ×4 · Mr Li paid")
        #expect(stub.subBold == [])
        #expect(outcome.stub?.subBold == [])
        #expect(outcome.fields["paid_by"]?.stringValue == "Mr Li")
    }

    @Test func recognisedNamesAreUnchangedOnTheRealPath() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        // 中文小李 JPY：两行，同改前（`AIC1World` 初始化会把设置套回稿图数据集，主币种要在它之后设）
        let zh = try AIC1World()
        StreetSettings.homeCurrency = home
        let (zhCard, zhOutcome) = pay(zh, try elsePaid(zh, code: "JPY", total: 12000, payer: "小李"))
        #expect(zhOutcome.status == .applied)
        let zhStub = try #require(zhCard.outcome)
        #expect(zhStub.sub == "AA 4 人 · 小李付的 · JPY 日元\n还了说「还小李 3000 日元」")
        #expect(zhStub.subBold == ["JPY 日元"])
        // 中文小李 主币种：一行，同改前
        let (zhHomeCard, _) = pay(zh, try elsePaid(zh, code: "GBP", total: 96, payer: "小李"))
        #expect(zhHomeCard.outcome?.sub == "AA 4 人 · 小李付的 · 还了说「还小李 24」")
        // 英文 Li：两行 / 一行，同改前
        let en = try AIC1World(lang: "en")
        StreetSettings.homeCurrency = home
        let (enCard, _) = pay(en, try elsePaid(en, code: "JPY", total: 12000, payer: "Li"))
        #expect(enCard.outcome?.sub == "split ×4 · Li paid · JPY yen\nto repay say \"pay Li back 3000 yen\"")
        let (enHomeCard, _) = pay(en, try elsePaid(en, code: "GBP", total: 96, payer: "Li"))
        #expect(enHomeCard.outcome?.sub == "split ×4 · Li paid · to repay say \"pay Li back 24\"")
    }

    @Test func theEvalExportCarriesTheNewSubAndNoNewKeys() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        let allowed: Set<String> = ["block", "stamp", "title", "sub", "gain", "style", "record_id", "undid"]
        let w = try AIC1World(lang: "en")
        StreetSettings.homeCurrency = home
        let (card, _) = pay(w, try elsePaid(w, code: "JPY", total: 12000, payer: "Li Wei"))
        let stub = try #require(card.outcome)
        let exported = try #require(KeeperHeadlessCards.stub(stub).objectValue)
        #expect(Set(exported.keys).isSubset(of: allowed))
        #expect(exported["sub"]?.stringValue == "split ×4 · Li Wei paid · JPY yen")
        #expect(exported["sub"]?.stringValue == stub.sub)

        // 认得出的 Li：那一半还在评测出口里
        let (liCard, _) = pay(w, try elsePaid(w, code: "JPY", total: 12000, payer: "Li"))
        let liStub = try #require(liCard.outcome)
        let liExported = try #require(KeeperHeadlessCards.stub(liStub).objectValue)
        #expect(Set(liExported.keys).isSubset(of: allowed))
        #expect(liExported["sub"]?.stringValue == "split ×4 · Li paid · JPY yen\nto repay say \"pay Li back 3000 yen\"")
    }
}
