//
//  FixRepayHintDraftTests.swift
//  financeTests · v7 AI 接口批 · 小修（接 `FixRepayHintTests`）：草稿卡借入那一支方向条，教「怎么还钱」的那半句只在没联网的掌柜认得出时才印
//
//  背景同回执卡那一次：`KeeperDraftCardCopy.loanDebt` 借入那一支的小字「今天 19:45 · 1 张欠条挂在钱庄「我欠别人」，还的时候说「还小王 500」。」
//  / `Today 19:45 · 1 IOU is kept in the Bank under "I owe"; to repay, say "pay Wang back 500".`，教的那一句没联网的闸
//  （`KeeperIOUPhrases.needsTools`）认不出几种名字的样子（英文两个词以上的「Li Wei」「Mr Li」、带重音的、中文句子里带标点或超过 6 个字的拉丁名……），
//  用户照着说就被记成一笔花销。闸上架前不动，所以由卡自己判：要教的那一句拼出来只读地交给 `needsTools`，回 true 才印；
//  认不出就照「没说对方是谁」那一种写法（「时刻 · 1 张欠条挂在钱庄「我欠别人」。」/ `Today 19:45 · 1 IOU is kept in the Bank under "I owe".`），
//  名牌照旧写那个名字、`bold` 照旧。
//
//  钉的：
//  · 认得出的名字 × 主币种 / 外币 × 中英：`cap` 逐字等于旧写法、引号里那一句 `needsTools` 为 true；
//  · 认不出的（英文 Li Wei / Mr Li / Aunt May）：`cap` 逐字等于上面那种没有后半句的写法；名牌（`to.text`）、`bold`、方向、「我」那一头都不变；
//  · 不变式：一大串名字 × 中英 × 主币种 / 外币：印 ⇔ `needsTools(那一句)`，印的时候引号里那一句再问也是 true；
//  · 几种点名要实测的名字照闸现在的行为钉（闸以后学会了哪一种，对应一行会红 —— 到时候照新行为改那一行，不是改闸去迁就它）；
//  · 回归：借出那一支、别人付的 AA、我付的 AA 的 `cap` 和改前逐字相同。
//  纯函数，不碰库；时间一律 `MockupFixture.now`（11.24 周二 09:41）。英文这里是直接拼的字符串、没过 `L()`，期望值照 App 实际怎么拼就怎么写。
//  ⚠️ 这个文件的测试都不传 `homeCurrency`（= 不比主币种、不带币种名），所以外币（JPY 3000）借入那一句教的仍是「还小王 3000」，期望值照旧；
//  传了主币种的外币写法（数后面接「日元」/ yen，同回执卡 `owedShareSub`）见 `FixRepayHintDraftCurrencyTests`。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct FixRepayHintDraftTests {

    typealias Copy = KeeperDraftCardCopy

    let now = MockupFixture.now
    /// 主币种（GBP 500）与一种外币（JPY 3000）；`loanDebt` 不看主币种设置，币种只影响「还 X <数>」里的数怎么写。
    let cases: [(code: String, amount: Double)] = [("GBP", 500), ("JPY", 3000)]

    // MARK: 小件

    func borrowed(_ who: String?, code: String, amount: Double) -> ReceiptDraft {
        ReceiptDraft(merchant: who, amount: amount, currencyCode: code, date: MockupFixture.date(2026, 11, 24, 19, 45), entry: .borrowed)
    }

    func loan(_ who: String?, code: String, amount: Double, _ lang: String) -> KeeperDraftCardDebt {
        Copy.loanDebt(borrowed(who, code: code, amount: amount), amount: amount, now: now, lang: lang)
    }

    func say(_ code: String, _ amount: Double) -> String { KeeperBankCopy.chipAmount(amount, code) }

    func iou(_ lang: String) -> String { lang == "en" ? "1 IOU" : "1 张欠条" }

    /// 要教的那一句（引号里的，一个字不差）。
    func sentence(_ who: String, code: String, amount: Double, _ lang: String) -> String {
        lang == "en" ? "pay \(who) back \(say(code, amount))" : "还\(who) \(say(code, amount))"
    }

    /// 改前的整句 `cap`。
    func oldCap(_ who: String, code: String, amount: Double, _ lang: String) -> String {
        lang == "en"
            ? "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"pay \(who) back \(say(code, amount))\"."
            : "今天 19:45 · 1 张欠条挂在钱庄「我欠别人」，还的时候说「还\(who) \(say(code, amount))」。"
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

    // MARK: 认得出的：照印，逐字同改前

    @Test func recognisedNamesKeepTheRepayHalfWordForWord() {
        for (lang, names) in [("zh-Hans", ["小王", "小李", "阿杰", "Wang", "Li", "Jay"]), ("en", ["Wang", "Li", "Jay"])] {
            for who in names {
                for (code, amount) in cases {
                    let debt = loan(who, code: code, amount: amount, lang)
                    #expect(debt.cap == oldCap(who, code: code, amount: amount, lang))
                    let said = quoted(debt.cap, lang)
                    #expect(said == sentence(who, code: code, amount: amount, lang))
                    #expect(KeeperIOUPhrases.needsTools(said ?? ""))
                    #expect(debt.dir == .iOwe)
                    #expect(debt.from.first?.me == true)
                    #expect(debt.to.text == who)
                    #expect(debt.bold == [iou(lang)])
                }
            }
        }
    }

    @Test func recognisedNamesKeepTheLiteralTextsOfTheOldCard() {
        #expect(loan("小王", code: "GBP", amount: 500, "zh-Hans").cap == "今天 19:45 · 1 张欠条挂在钱庄「我欠别人」，还的时候说「还小王 500」。")
        #expect(loan("Wang", code: "GBP", amount: 500, "en").cap
                == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"pay Wang back 500\".")
        #expect(loan("Jay", code: "JPY", amount: 3000, "en").cap
                == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"pay Jay back 3000\".")
    }

    // MARK: 认不出的：只剩前半句

    @Test func englishMultiWordNamesGetNoRepayHalf() {
        for who in ["Li Wei", "Mr Li", "Aunt May"] {
            #expect(KeeperIOUPhrases.needsTools("pay \(who) back 500") == false)
            for (code, amount) in cases {
                let debt = loan(who, code: code, amount: amount, "en")
                #expect(debt.cap == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\".")
                #expect(debt.cap.contains("repay") == false)
                #expect(debt.dir == .iOwe)
                #expect(debt.from.first?.me == true)
                #expect(debt.to.text == who)                       // 名牌照旧写那个名字
                #expect(debt.bold == ["1 IOU"])
                #expect(debt.amount == STMoney.compact(amount, code))
            }
        }
        // 中文界面里的拉丁两个词
        let zh = loan("Li Wei", code: "GBP", amount: 500, "zh-Hans")
        #expect(zh.cap == "今天 19:45 · 1 张欠条挂在钱庄「我欠别人」。")
        #expect(zh.to.text == "Li Wei")
        #expect(zh.bold == ["1 张欠条"])
    }

    @Test func theBareFormIsTheSameAsWhenNoNameWasSaid() {
        for lang in ["zh-Hans", "en"] {
            let anon = loan(nil, code: "GBP", amount: 500, lang)
            #expect(anon.cap == bareCap(lang))
            #expect(anon.to.text == (lang == "en" ? "them" : "对方"))
            // 没说是谁和说了却认不出的，小字一个字相同；只有名牌不同
            let unknown = loan("Mr Li", code: "GBP", amount: 500, lang)
            #expect(unknown.cap == anon.cap)
            #expect(unknown.to.text == "Mr Li")
        }
        // 名字是空白：同没说
        #expect(loan("   ", code: "GBP", amount: 500, "en").cap == bareCap("en"))
    }

    // MARK: 不变式：草稿卡永远不教认不出的句子

    @Test func theRepayHalfIsPrintedIffTheOfflineGateRecognisesIt() {
        let names = ["小李", "阿杰", "老王", "Li", "Jay", "Mum", "Sam", "Li Wei", "Mr Li", "Aunt May", "O'Brien", "Mary-Jane", "Charlotte",
                     "José", "Zoë",
                     "李小龙", "王阿姨", "钱多多", "买买提", "Dr. Li", "Anna Maria", "Li-Wei", "O’Brien", "Me"]
        var printed = 0
        var dropped = 0
        for lang in ["zh-Hans", "en"] {
            for who in names {
                for (code, amount) in cases {
                    let said = sentence(who, code: code, amount: amount, lang)
                    let gateKnows = KeeperIOUPhrases.needsTools(said)
                    let debt = loan(who, code: code, amount: amount, lang)
                    let taught = quoted(debt.cap, lang)
                    #expect((taught != nil) == gateKnows)
                    #expect(debt.to.text == who)
                    #expect(debt.bold == [iou(lang)])
                    #expect(debt.dir == .iOwe)
                    if let taught {
                        printed += 1
                        #expect(taught == said)
                        #expect(KeeperIOUPhrases.needsTools(taught))      // 卡永远不教认不出的句子
                        #expect(debt.cap == oldCap(who, code: code, amount: amount, lang))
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

    // MARK: 点名要实测的几种名字（照闸现在的行为钉；`prints` = 没联网的闸认得出那一句）

    @Test func namesThePlanCalledOutAreDecidedByTheGate() {
        let table: [(lang: String, who: String, prints: Bool)] = [
            // 中文句子里付钱的人是拉丁字母的两个词：名字段是一段连着的汉字 / 字母（`namedRepay` 的 `[\p{Han}A-Za-z]{1,6}?`），中间有空格接不上数
            ("zh-Hans", "Li Wei", false),
            // 带标点：中文句子里撇号 / 连字符不在那一段里；英文 `pay <名字> back` 的名字段是 `[A-Za-z'\-]+`，撇号和连字符都收
            ("zh-Hans", "O'Brien", false), ("zh-Hans", "Mary-Jane", false),
            ("en", "O'Brien", true), ("en", "Mary-Jane", true),
            // 较长的拉丁名：中文句子里名字段最多 6 个字符（Charlotte 9 个）；英文那一条不限长度
            ("zh-Hans", "Charlotte", false), ("en", "Charlotte", true),
            // 英文界面里的中文名：英文名字段只收拉丁字母
            ("en", "小李", false),
            // 带重音：两条名字段都只收 A–Z
            ("zh-Hans", "José", false), ("zh-Hans", "Zoë", false), ("en", "José", false), ("en", "Zoë", false),
            // 英文两个词以上
            ("en", "Li Wei", false), ("en", "Mr Li", false), ("en", "Aunt May", false),
            // 一个词的拉丁名 / 常见中文名两边都认
            ("zh-Hans", "Li", true), ("zh-Hans", "Jay", true), ("en", "Sam", true), ("zh-Hans", "小李", true),
            // 闸把「还钱…」「还买…」读成别的意思：以「钱」开头、以「买」这类动词开头的真名字认不出
            ("zh-Hans", "钱多多", false), ("zh-Hans", "买买提", false),
        ]
        for row in table {
            for (code, amount) in cases {
                let debt = loan(row.who, code: code, amount: amount, row.lang)
                #expect(KeeperIOUPhrases.needsTools(sentence(row.who, code: code, amount: amount, row.lang)) == row.prints)
                #expect((quoted(debt.cap, row.lang) != nil) == row.prints)
                #expect(debt.cap == (row.prints ? oldCap(row.who, code: code, amount: amount, row.lang) : bareCap(row.lang)))
                #expect(debt.to.text == row.who)
            }
        }
    }

    // MARK: 回归：借出、别人付的 AA、我付的 AA 一个字不动

    @Test func lentIsUnchanged() {
        func lent(_ who: String, _ lang: String) -> KeeperDraftCardDebt {
            let d = ReceiptDraft(merchant: who, amount: 200, currencyCode: "GBP", date: MockupFixture.date(2026, 11, 24, 19, 42), entry: .lent)
            return Copy.loanDebt(d, amount: 200, now: now, lang: lang)
        }
        #expect(lent("小李", "zh-Hans").cap == "今天 19:42 · 1 张欠条进钱庄，还了说「小李还了」。")
        #expect(lent("Li", "en").cap == "Today 19:42 · 1 IOU goes to the Bank; when it's repaid, say \"Li paid back\".")
        // 借入那一支认不出的名字，借出这一支照旧印（那一句是「X 还了」，是记一笔已经还了的，走规则，不在闸那一条里）
        #expect(lent("Li Wei", "en").cap == "Today 19:42 · 1 IOU goes to the Bank; when it's repaid, say \"Li Wei paid back\".")
        #expect(lent("Li Wei", "zh-Hans").cap == "今天 19:42 · 1 张欠条进钱庄，还了说「Li Wei还了」。")
        #expect(lent("小李", "zh-Hans").dir == .owedToMe)
    }

    @Test func splitSomeoneElsePaidIsUnchanged() {
        let foodZh = KeeperDraftCardShop(id: UUID(), name: "吃饭", label: "吃饭铺", icon: "dining")
        let foodEn = KeeperDraftCardShop(id: UUID(), name: "Food", label: "Food shop", icon: "dining")
        func draft(_ shop: KeeperDraftCardShop, aa: AASplitDraft) -> ReceiptDraft {
            ReceiptDraft(shopID: shop.id, merchant: "Nando's", amount: 96, currencyCode: "GBP",
                         date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa], aa: aa)
        }
        var zhAA = AASplitDraft.even(total: 96, people: 4, currency: "GBP", payer: "小李")
        zhAA.mine = 24
        let zh = Copy.face(draft: draft(foodZh, aa: zhAA), shop: foodZh, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "zh-Hans")
        #expect(zh.debt?.cap == "小李先付了。£24 记进吃饭铺，电力只扣这个；1 张欠条挂在钱庄「我欠别人」。")

        // 认不出的名字照旧：这一支本来就没有教还钱的那半句
        var enAA = AASplitDraft.even(total: 96, people: 4, currency: "GBP", payer: "Li Wei")
        enAA.mine = 24
        let en = Copy.face(draft: draft(foodEn, aa: enAA), shop: foodEn, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "en")
        #expect(en.debt?.cap == "Li Wei paid first. £24 goes to Food; power only takes this. 1 IOU is kept in the Bank under \"I owe\".")
        #expect(en.debt?.to.text == "Li Wei")
    }

    @Test func splitIPaidIsUnchanged() {
        let foodZh = KeeperDraftCardShop(id: UUID(), name: "吃饭", label: "吃饭铺", icon: "dining")
        let foodEn = KeeperDraftCardShop(id: UUID(), name: "Food", label: "Food shop", icon: "dining")
        func draft(_ shop: KeeperDraftCardShop, aa: AASplitDraft) -> ReceiptDraft {
            ReceiptDraft(shopID: shop.id, merchant: "Nando's", amount: 96, currencyCode: "GBP",
                         date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa], aa: aa)
        }
        let zh = Copy.face(draft: draft(foodZh, aa: .even(total: 96, people: 4, currency: "GBP", names: ["阿明", "小周", "Sam"])),
                           shop: foodZh, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "zh-Hans")
        #expect(zh.debt?.cap == "我的那份 £24 记进吃饭铺，电力只扣这个；3 张欠条进钱庄。")
        let en = Copy.face(draft: draft(foodEn, aa: .even(total: 96, people: 4, currency: "GBP", names: ["Li Wei", "Mr Li", "Aunt May"])),
                           shop: foodEn, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "en")
        #expect(en.debt?.cap == "My share £24 goes to Food; power only takes this. 3 IOUs go to the Bank.")
        #expect(en.debt?.from.map(\.text) == ["Li Wei", "Mr Li", "Aunt May"])
    }

    // MARK: 走 `face`：整张卡里方向条那一行

    @Test func faceCarriesTheSameCap() {
        // 认不出的：经 `face` 出来的方向条也只剩前半句，名牌是那个名字
        let d = borrowed("Mr Li", code: "GBP", amount: 500)
        let face = Copy.face(draft: d, shop: nil, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "en")
        #expect(face.headRight == "Borrowed · not income · not power")
        #expect(face.debt?.cap == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\".")
        #expect(face.debt?.to.text == "Mr Li")
        #expect(face.payTitle == "Log £500")
        // 认得出的：照旧
        let wang = Copy.face(draft: borrowed("Wang", code: "GBP", amount: 500), shop: nil, learnRule: nil, candidates: [], powerOn: true,
                             now: now, lang: "en")
        #expect(wang.debt?.cap == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"pay Wang back 500\".")
    }
}
