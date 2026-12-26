//
//  FixRepayHintDraftCurrencyTests.swift
//  financeTests · v7 AI 接口批 · 小修（接 `FixRepayHintDraftTests`）：草稿卡借入那一支方向条教的那句还款话，外币时数后面带币种名
//
//  背景：草稿卡借入那一支教「还小王 3000」，欠条是外币（主币种英镑、跟小王借了 ¥3,000）时照着说会被当成主币种。回执卡那边（R6B，`owedShareSub`）早就在数后面接币种名：
//  「还小王 3000 日元」/ `pay Wang back 3000 yen`。所有者点头：草稿卡也带上币种名，写法和回执卡一样（`AssistantPreviewCopy.repayCurrencyName`：中文名、
//  英文小写短名、短名表里没有的接码）。`loanDebt` / `debt` 多一个 `homeCurrency`，「是外币」的判法和卡上大数底下那行币种同一个口径
//  （`currencyTag(draft:home:lang:)`：码先归一再和主币种比；nil = 不比、不算外币）。带上币种名之后的那一句照旧先问 `KeeperIOUPhrases.needsTools`，认得才印。
//
//  钉的：
//  · 外币 + 认得出的名字：中文「还小王 3000 日元」、英文 `pay Wang back 3000 yen`，`cap` 整句逐字；名牌 / 方向 / 「我」那一头 / `bold` / 方向条大数不变；
//  · 短名表外的币种接码（英文 XOF）、中文 XOF 印系统中文名；有小数位的外币（EUR 12.5）数怎么写；
//  · 主币种（`"GBP"` / `" gbp "`）≡ 不传 `homeCurrency` ≡ 改前的旧句；不传 `homeCurrency` 的外币草稿也还是旧句（`FixRepayHintDraftTests` 那一批调用方都这样）；
//  · 外币 + 闸认不出的名字：退成没有后半句的写法，名牌照旧；
//  · 不变式：一大串名字 × 中英 × 外币 × 主币种 GBP：印 ⇔ `needsTools(带币种名的那一句)`，印的时候引号里那句逐字等于期望、再问也是 true、以币种名结尾；
//  · 带上币种名不改变闸认不认得（数后面的字闸不读）；
//  · 走 `face(draft:…)`：把自己的 `homeCurrency` 传下去；
//  · 回归：借出那一支、别人付的 AA、我付的 AA 的 `cap` 不看 `homeCurrency`。
//  纯函数，不碰库；时间一律 `MockupFixture.now`（11.24 周二 09:41）。币种名的期望值写字面量（`repayName` 那张小表），不用被测函数拼。
//  ⚠️ 中文 XOF 的名字（「西非法郎」）是 `CurrencyCatalog.nameZh` 退到系统中文名（`Locale(zh-Hans)`）的结果，不在 `zhShort` 表里 —— 跟着系统数据走，
//  哪天系统改了叫法这两处（`foreignCurrenciesOutsideTheShortTable` 与不变式）会红，到时候照新叫法改字面量。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct FixRepayHintDraftCurrencyTests {

    typealias Copy = KeeperDraftCardCopy

    let now = MockupFixture.now
    /// 两种外币：日元（有短名）、西非法郎（英文短名表里没有）；都是 0 位小数。
    let foreign: [(code: String, amount: Double)] = [("JPY", 3000), ("XOF", 3000)]

    // MARK: 小件

    func borrowed(_ who: String?, code: String, amount: Double) -> ReceiptDraft {
        ReceiptDraft(merchant: who, amount: amount, currencyCode: code, date: MockupFixture.date(2026, 11, 24, 19, 45), entry: .borrowed)
    }

    func loan(_ who: String?, code: String, amount: Double, home: String?, _ lang: String) -> KeeperDraftCardDebt {
        Copy.loanDebt(borrowed(who, code: code, amount: amount), amount: amount, now: now, lang: lang, homeCurrency: home)
    }

    func cardFace(_ d: ReceiptDraft, shop: KeeperDraftCardShop? = nil, home: String?, _ lang: String) -> KeeperDraftCardFace {
        Copy.face(draft: d, shop: shop, learnRule: nil, candidates: [], powerOn: true, now: now, lang: lang, homeCurrency: home)
    }

    func say(_ code: String, _ amount: Double) -> String { KeeperBankCopy.chipAmount(amount, code) }

    func iou(_ lang: String) -> String { lang == "en" ? "1 IOU" : "1 张欠条" }

    /// 数后面接的币种名（字面量小表）：中文名 / 英文小写短名，短名表里没有的英文接码。
    func repayName(_ code: String, _ lang: String) -> String {
        switch (code, lang) {
        case ("JPY", "en"): return "yen"
        case ("JPY", _): return "日元"
        case ("EUR", "en"): return "euro"
        case ("EUR", _): return "欧元"
        case ("XOF", "en"): return "XOF"
        case ("XOF", _): return "西非法郎"
        default: return code
        }
    }

    /// 要教的那一句（引号里的，一个字不差）：数后面接币种名。
    func sentence(_ who: String, code: String, amount: Double, _ lang: String) -> String {
        let said = "\(say(code, amount)) \(repayName(code, lang))"
        return lang == "en" ? "pay \(who) back \(said)" : "还\(who) \(said)"
    }

    /// 带币种名那一句的整句 `cap`。
    func capWithName(_ who: String, code: String, amount: Double, _ lang: String) -> String {
        let s = sentence(who, code: code, amount: amount, lang)
        return lang == "en"
            ? "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"\(s)\"."
            : "今天 19:45 · 1 张欠条挂在钱庄「我欠别人」，还的时候说「\(s)」。"
    }

    /// 没有后半句的 `cap`（同「没说对方是谁」那一种）。
    func bareCap(_ lang: String) -> String {
        lang == "en" ? "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"." : "今天 19:45 · 1 张欠条挂在钱庄「我欠别人」。"
    }

    /// `cap` 里「还的时候说「…」」/ `to repay, say "…"` 引号里的那一句；没有那半句回 nil。
    func quoted(_ cap: String, _ lang: String) -> String? {
        if lang == "en" {
            guard let open = cap.range(of: "to repay, say \""), let close = cap.lastIndex(of: "\""), close >= open.upperBound else { return nil }
            return String(cap[open.upperBound..<close])
        }
        guard let open = cap.range(of: "还的时候说「"), let close = cap.lastIndex(of: "」"), close >= open.upperBound else { return nil }
        return String(cap[open.upperBound..<close])
    }

    // MARK: 外币 + 认得出的名字：数后面带币种名

    @Test func chineseForeignBorrowTeachesTheCurrencyName() {
        let debt = loan("小王", code: "JPY", amount: 3000, home: "GBP", "zh-Hans")
        #expect(debt.cap == "今天 19:45 · 1 张欠条挂在钱庄「我欠别人」，还的时候说「还小王 3000 日元」。")
        #expect(debt.bold == ["1 张欠条"])
        #expect(debt.to.text == "小王")
        #expect(debt.dir == .iOwe)
        #expect(debt.from.count == 1)
        #expect(debt.from.first?.me == true)
        #expect(debt.from.first?.text == "我")
        // 方向条上的大数不变：和不传主币种时一样
        #expect(debt.amount == loan("小王", code: "JPY", amount: 3000, home: nil, "zh-Hans").amount)
    }

    @Test func englishForeignBorrowTeachesTheCurrencyName() {
        let debt = loan("Wang", code: "JPY", amount: 3000, home: "GBP", "en")
        #expect(debt.cap == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"pay Wang back 3000 yen\".")
        #expect(debt.bold == ["1 IOU"])
        #expect(debt.to.text == "Wang")
        #expect(debt.dir == .iOwe)
        #expect(debt.from.first?.me == true)
        #expect(debt.from.first?.text == "me")
        #expect(debt.amount == loan("Wang", code: "JPY", amount: 3000, home: nil, "en").amount)
    }

    @Test func foreignCurrenciesOutsideTheShortTable() {
        // 英文：短名表里没有的币种接码（同回执卡 `pay Li back 3000 XOF`）
        #expect(loan("Wang", code: "XOF", amount: 3000, home: "GBP", "en").cap
                == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"pay Wang back 3000 XOF\".")
        // 中文：`receiptName` 对中文就是 `draftCardName` = `nameZh`，不在 `zhShort` 的退到系统中文名（zh-Hans）：XOF → 「西非法郎」
        #expect(loan("小王", code: "XOF", amount: 3000, home: "GBP", "zh-Hans").cap
                == "今天 19:45 · 1 张欠条挂在钱庄「我欠别人」，还的时候说「还小王 3000 西非法郎」。")
        // 有小数位的外币：EUR 的数带到最小单位（12.50），名字英文 euro / 中文 欧元
        #expect(loan("Wang", code: "EUR", amount: 12.5, home: "GBP", "en").cap
                == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"pay Wang back 12.50 euro\".")
        #expect(loan("小王", code: "EUR", amount: 12.5, home: "GBP", "zh-Hans").cap
                == "今天 19:45 · 1 张欠条挂在钱庄「我欠别人」，还的时候说「还小王 12.50 欧元」。")
    }

    // MARK: 主币种 / 不传 homeCurrency：逐字同改前

    @Test func theHomeCurrencyDraftKeepsTheOldSentenceVerbatim() {
        for home in ["GBP", " gbp ", "gbp"] {
            let zh = loan("小王", code: "GBP", amount: 500, home: home, "zh-Hans")
            #expect(zh.cap == "今天 19:45 · 1 张欠条挂在钱庄「我欠别人」，还的时候说「还小王 500」。")
            #expect(zh.cap == loan("小王", code: "GBP", amount: 500, home: nil, "zh-Hans").cap)
            #expect(zh.to.text == "小王")
            #expect(zh.bold == ["1 张欠条"])
            let en = loan("Wang", code: "GBP", amount: 500, home: home, "en")
            #expect(en.cap == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"pay Wang back 500\".")
            #expect(en.cap == loan("Wang", code: "GBP", amount: 500, home: nil, "en").cap)
            #expect(en.to.text == "Wang")
            #expect(en.bold == ["1 IOU"])
        }
    }

    @Test func withoutAHomeCurrencyTheForeignDraftStillTeachesTheBareNumber() {
        // 不传 `homeCurrency` = 不比、不算外币：和 `FixRepayHintDraftTests` 里的调用方一样
        #expect(loan("小王", code: "JPY", amount: 3000, home: nil, "zh-Hans").cap
                == "今天 19:45 · 1 张欠条挂在钱庄「我欠别人」，还的时候说「还小王 3000」。")
        #expect(loan("Wang", code: "JPY", amount: 3000, home: nil, "en").cap
                == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"pay Wang back 3000\".")
        // 不带 `homeCurrency:` 这一格的调用（默认值）也一样
        let d = borrowed("Wang", code: "JPY", amount: 3000)
        #expect(Copy.loanDebt(d, amount: 3000, now: now, lang: "en").cap
                == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"pay Wang back 3000\".")
        #expect(Copy.debt(draft: d, aa: nil, shop: nil, powerOn: true, now: now, lang: "en")?.cap
                == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"pay Wang back 3000\".")
    }

    // MARK: 外币 + 闸认不出的名字：只剩前半句

    @Test func foreignDraftWithANameTheGateCannotReadGetsNoRepayHalf() {
        for (code, amount) in foreign {
            for who in ["Li Wei", "Mr Li"] {
                let debt = loan(who, code: code, amount: amount, home: "GBP", "en")
                #expect(debt.cap == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\".")
                #expect(debt.cap.contains("repay") == false)
                #expect(debt.cap == bareCap("en"))
                #expect(debt.dir == .iOwe)
                #expect(debt.from.first?.me == true)
                #expect(debt.to.text == who)
                #expect(debt.bold == ["1 IOU"])
            }
            for who in ["Li Wei", "José"] {
                let debt = loan(who, code: code, amount: amount, home: "GBP", "zh-Hans")
                #expect(debt.cap == "今天 19:45 · 1 张欠条挂在钱庄「我欠别人」。")
                #expect(debt.cap.contains("还的时候说") == false)
                #expect(debt.cap == bareCap("zh-Hans"))
                #expect(debt.dir == .iOwe)
                #expect(debt.to.text == who)
                #expect(debt.bold == ["1 张欠条"])
            }
        }
    }

    // MARK: 不变式：印 ⇔ 闸认得带币种名的那一句

    @Test func theRepayHalfIsPrintedIffTheOfflineGateRecognisesTheSentenceWithTheCurrencyName() {
        let names = ["小李", "阿杰", "老王", "Li", "Jay", "Mum", "Sam", "Li Wei", "Mr Li", "Aunt May", "O'Brien", "Mary-Jane", "Charlotte",
                     "José", "Zoë",
                     "李小龙", "王阿姨", "钱多多", "买买提", "Dr. Li", "Anna Maria", "Li-Wei", "O’Brien", "Me",
                     "小王", "Wang"]
        var printed = 0
        var dropped = 0
        for lang in ["zh-Hans", "en"] {
            for who in names {
                for (code, amount) in foreign {
                    let said = sentence(who, code: code, amount: amount, lang)
                    let gateKnows = KeeperIOUPhrases.needsTools(said)
                    let debt = loan(who, code: code, amount: amount, home: "GBP", lang)
                    let taught = quoted(debt.cap, lang)
                    #expect((taught != nil) == gateKnows)
                    #expect(debt.to.text == who)
                    #expect(debt.bold == [iou(lang)])
                    #expect(debt.dir == .iOwe)
                    if let taught {
                        printed += 1
                        #expect(taught == said)
                        #expect(KeeperIOUPhrases.needsTools(taught))      // 卡永远不教认不出的句子
                        #expect(taught.hasSuffix(repayName(code, lang)))
                        #expect(debt.cap == capWithName(who, code: code, amount: amount, lang))
                    } else {
                        dropped += 1
                        #expect(debt.cap == bareCap(lang))
                        #expect(debt.cap.contains("还的时候说") == false)
                        #expect(debt.cap.contains("repay") == false)
                    }
                }
            }
        }
        #expect(printed > 0)
        #expect(dropped > 0)
    }

    // MARK: 带上币种名不改变「认不认得」

    @Test func addingTheCurrencyNameDoesNotChangeWhatTheGateRecognises() {
        let names = ["小李", "阿杰", "老王", "Li", "Jay", "Mum", "Sam", "Li Wei", "Mr Li", "Aunt May", "O'Brien", "Mary-Jane", "Charlotte",
                     "José", "Zoë",
                     "李小龙", "王阿姨", "钱多多", "买买提", "Dr. Li", "Anna Maria", "Li-Wei", "O’Brien", "Me",
                     "小王", "Wang"]
        var recognised = 0
        var unrecognised = 0
        for who in names {
            let zhWith = KeeperIOUPhrases.needsTools("还\(who) 3000 日元")
            let zhWithout = KeeperIOUPhrases.needsTools("还\(who) 3000")
            #expect(zhWith == zhWithout)
            let enWith = KeeperIOUPhrases.needsTools("pay \(who) back 3000 yen")
            let enWithout = KeeperIOUPhrases.needsTools("pay \(who) back 3000")
            #expect(enWith == enWithout)
            // 短名表外的接码（英文）/ 系统中文名（中文）也一样
            #expect(KeeperIOUPhrases.needsTools("pay \(who) back 3000 XOF") == enWithout)
            #expect(KeeperIOUPhrases.needsTools("还\(who) 3000 西非法郎") == zhWithout)
            for known in [zhWith, enWith] { if known { recognised += 1 } else { unrecognised += 1 } }
        }
        #expect(recognised > 0)
        #expect(unrecognised > 0)
    }

    // MARK: 走 `face`：把自己的主币种传下去

    @Test func faceHandsItsHomeCurrencyDownToTheLoanSentence() {
        let jpy = borrowed("小王", code: "JPY", amount: 3000)
        let zh = cardFace(jpy, home: "GBP", "zh-Hans")
        #expect(zh.debt?.cap == "今天 19:45 · 1 张欠条挂在钱庄「我欠别人」，还的时候说「还小王 3000 日元」。")
        #expect(zh.currency?.code == "JPY")                  // 大数底下那行币种和这句话是同一个口径
        let zhBare = cardFace(jpy, home: nil, "zh-Hans")
        #expect(zhBare.debt?.cap == "今天 19:45 · 1 张欠条挂在钱庄「我欠别人」，还的时候说「还小王 3000」。")
        #expect(zhBare.currency == nil)

        let wang = borrowed("Wang", code: "JPY", amount: 3000)
        let en = cardFace(wang, home: "GBP", "en")
        #expect(en.debt?.cap == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"pay Wang back 3000 yen\".")
        #expect(en.currency?.code == "JPY")
        let enBare = cardFace(wang, home: nil, "en")
        #expect(enBare.debt?.cap == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"pay Wang back 3000\".")
        #expect(enBare.currency == nil)

        // 主币种的草稿：经 `face` 也不带币种名，大数底下也没有币种那一行
        let gbp = cardFace(borrowed("Wang", code: "GBP", amount: 500), home: "GBP", "en")
        #expect(gbp.debt?.cap == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"pay Wang back 500\".")
        #expect(gbp.currency == nil)
        // 认不出的名字：外币经 `face` 也只剩前半句
        let unknown = cardFace(borrowed("Mr Li", code: "JPY", amount: 3000), home: "GBP", "en")
        #expect(unknown.debt?.cap == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\".")
        #expect(unknown.debt?.to.text == "Mr Li")
    }

    // MARK: 回归：借出、别人付的 AA、我付的 AA 不看 homeCurrency

    @Test func lentIsUnchangedWhateverTheHomeCurrency() {
        func lent(_ who: String, _ lang: String, home: String?) -> KeeperDraftCardDebt {
            let d = ReceiptDraft(merchant: who, amount: 3000, currencyCode: "JPY", date: MockupFixture.date(2026, 11, 24, 19, 42), entry: .lent)
            return Copy.loanDebt(d, amount: 3000, now: now, lang: lang, homeCurrency: home)
        }
        for home in [nil, "GBP"] as [String?] {
            #expect(lent("小李", "zh-Hans", home: home).cap == "今天 19:42 · 1 张欠条进钱庄，还了说「小李还了」。")
            #expect(lent("Li", "en", home: home).cap == "Today 19:42 · 1 IOU goes to the Bank; when it's repaid, say \"Li paid back\".")
            #expect(lent("小李", "zh-Hans", home: home).dir == .owedToMe)
            #expect(lent("小李", "zh-Hans", home: home).bold == ["1 张欠条"])
        }
        #expect(lent("Li", "en", home: "GBP").amount == lent("Li", "en", home: nil).amount)
        // 经 `face`：借出的 JPY 草稿，传 / 不传主币种，方向条一个字不差
        let d = ReceiptDraft(merchant: "Li", amount: 3000, currencyCode: "JPY", date: MockupFixture.date(2026, 11, 24, 19, 42), entry: .lent)
        let withHome = cardFace(d, home: "GBP", "en").debt
        let withoutHome = cardFace(d, home: nil, "en").debt
        #expect(withHome == withoutHome)
        #expect(withHome?.cap == "Today 19:42 · 1 IOU goes to the Bank; when it's repaid, say \"Li paid back\".")
    }

    @Test func splitsAreUnchangedWhateverTheHomeCurrency() {
        let foodZh = KeeperDraftCardShop(id: UUID(), name: "吃饭", label: "吃饭铺", icon: "dining")
        let foodEn = KeeperDraftCardShop(id: UUID(), name: "Food", label: "Food shop", icon: "dining")
        func draft(_ shop: KeeperDraftCardShop, code: String, total: Double, aa: AASplitDraft) -> ReceiptDraft {
            ReceiptDraft(shopID: shop.id, merchant: "Nando's", amount: total, currencyCode: code,
                         date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa], aa: aa)
        }

        // 主币种（GBP）：字面量同 `FixRepayHintDraftTests`，传 / 不传主币种一样
        var paidByLi = AASplitDraft.even(total: 96, people: 4, currency: "GBP", payer: "小李")
        paidByLi.mine = 24
        let owedZhGBP = draft(foodZh, code: "GBP", total: 96, aa: paidByLi)
        #expect(cardFace(owedZhGBP, shop: foodZh, home: "GBP", "zh-Hans").debt?.cap
                == "小李先付了。£24 记进吃饭铺，电力只扣这个；1 张欠条挂在钱庄「我欠别人」。")
        #expect(cardFace(owedZhGBP, shop: foodZh, home: "GBP", "zh-Hans").debt?.cap == cardFace(owedZhGBP, shop: foodZh, home: nil, "zh-Hans").debt?.cap)
        let mineEn = AASplitDraft.even(total: 96, people: 4, currency: "GBP", names: ["Li Wei", "Mr Li", "Aunt May"])
        let splitEnGBP = draft(foodEn, code: "GBP", total: 96, aa: mineEn)
        #expect(cardFace(splitEnGBP, shop: foodEn, home: "GBP", "en").debt?.cap
                == "My share £24 goes to Food; power only takes this. 3 IOUs go to the Bank.")
        #expect(cardFace(splitEnGBP, shop: foodEn, home: "GBP", "en").debt?.cap == cardFace(splitEnGBP, shop: foodEn, home: nil, "en").debt?.cap)

        // 外币（JPY）：传 / 不传主币种，方向条整条相同，也不会冒出币种名
        var paidByLiJPY = AASplitDraft.even(total: 9600, people: 4, currency: "JPY", payer: "小李")
        paidByLiJPY.mine = 2400
        let owedZhJPY = draft(foodZh, code: "JPY", total: 9600, aa: paidByLiJPY)
        let owedWith = cardFace(owedZhJPY, shop: foodZh, home: "GBP", "zh-Hans").debt
        #expect(owedWith != nil)
        #expect(owedWith == cardFace(owedZhJPY, shop: foodZh, home: nil, "zh-Hans").debt)
        let owedCap = owedWith?.cap ?? ""
        #expect(owedCap.contains("日元") == false)

        let splitEnJPY = draft(foodEn, code: "JPY", total: 9600,
                               aa: .even(total: 9600, people: 4, currency: "JPY", names: ["Ming", "Zhou", "Sam"]))
        let splitWith = cardFace(splitEnJPY, shop: foodEn, home: "GBP", "en").debt
        #expect(splitWith != nil)
        #expect(splitWith == cardFace(splitEnJPY, shop: foodEn, home: nil, "en").debt)
        let splitCap = splitWith?.cap ?? ""
        #expect(splitCap.contains("yen") == false)
    }
}
