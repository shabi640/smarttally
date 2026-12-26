//
//  AW21FixesTests.swift
//  financeTests
//
//  **AW2.1（2026-10-31）两条路由 / 币种修复的会红读者**（AW2 修复批交来的两条尾巴，协调者派工）：
//
//   ① **币种：最长的说法赢**（`AW21CurrencyLongestSayingTests`）—— 账本用过美元时「20 australian dollars」记成 USD：
//      候选按序先命中者赢，而 USD 的 `dollars` 先于 AUD 的 `australian dollars` 命中。表里每一个多词说法一行（现读币种表），
//      每一行都把「长名里夹着的那几支」与 USD 排在候选最前面。
//   ② **葡语 você 档 / 西语 usted 档的删账祈使**（`AW21PoliteDeleteRoutingTests`）—— 「Elimine o café de 3 €」在路由那一跳
//      被读成西语过去式（问一句），改动词那一跳却读成删除；同族的「Suprima el gasto de 3 €」「Descarte o café de 3 €」
//      「El café de 3 €, bórrelo」修前是一张**可确认的同额支出草稿**（要删的那一笔被递成「再记一笔」）。
//
//  ⚠️ 句子全部是本文件自己写的（⛔ 没有一句来自封存的 held-out / 验证集）。
//  ⚠️ 零 `import FoundationModels`：路由 / 先验 / 闸门都是纯代码，⛔ 不调端侧模型。
//

import Testing
import Foundation
@testable import finance

// MARK: - ① 币种：最长的说法赢

struct AW21CurrencyLongestSayingTests {

    struct Saying: Sendable, CustomTestStringConvertible {
        let code: String
        let saying: String
        var testDescription: String { "\(code)「\(saying)」" }
    }

    /// 表里每一个多词说法（带空格）一行 —— 现读 `LedgerQueryRules.currencyMentions`：往表里加一个长名，这里自动多一行。
    /// ⚠️ 显式循环 + 闭包标返回类型：链式 `flatMap { … }.sorted { 三元 }` 那一版本机 `swiftc` 当场「unable to type-check … in reasonable time」
    ///   （CLAUDE.md 那条「认症状」的纪律）。
    static let multiWordSayings: [Saying] = {
        var rows: [Saying] = []
        for (code, aliases) in LedgerQueryRules.currencyMentions {
            for saying in aliases where saying.contains(" ") { rows.append(Saying(code: code, saying: saying)) }
        }
        return rows.sorted { (a: Saying, b: Saying) -> Bool in a.code != b.code ? a.code < b.code : a.saying < b.saying }
    }()

    /// 这个长名里还夹着哪几支币种的说法（`australian dollars` 里的 `dollars` ⇒ USD）。
    /// ⚠️ 读者自己算，⛔ 不读生产那张遮挡表（`currencyShadowingSayings`）—— 否则只是在复述实现。
    static func competitors(of row: Saying) -> [String] {
        LedgerQueryRules.currencyMentions.keys.sorted().filter { code in
            code != row.code && ([code] + (LedgerQueryRules.currencyMentions[code] ?? [])).contains {
                !$0.isEmpty && LedgerSentenceRules.occursAsWord($0, in: row.saying, boundary: .latinLetters)
            }
        }
    }

    @Test("表里每个多词说法：美元（以及长名里夹着的那几支）排在候选最前面，照样认那支长名", arguments: multiWordSayings)
    func multiWordSayingWinsOverItsSuffix(_ row: Saying) {
        let orders: [[String]] = [[], ["USD"], Self.competitors(of: row) + ["USD", "GBP", "EUR", "CHF"]]
        for recent in orders {
            let candidates = LedgerSentenceRules.detectableCurrencies(recent)
            for sentence in ["paid 20 \(row.saying) for lunch", "lunch, twenty \(row.saying)", "lunch 20, paid in \(row.saying)"] {
                let got = LedgerSentenceRules.currencyPrior(sentence, from: candidates)
                if got != row.code {
                    Issue.record("账本顺序 \(recent)：「\(sentence)」读成了 \(got ?? "nil")")
                }
            }
        }
    }

    /// ⭐⭐ 病例那一族走完整条记账：账本用过美元（主币种 GBP / USD 两档）、带国名的五种「元」× 单复数 × 大小写。
    @Test("病例：账本用过美元时「20 australian dollars」这一族记成那支长名，金额照旧 20")
    func reportedDollarFamiliesResolveToTheirOwnCurrency() {
        let families: [(name: String, code: String)] = [
            ("australian dollar", "AUD"), ("canadian dollar", "CAD"), ("new zealand dollar", "NZD"),
            ("hong kong dollar", "HKD"), ("singapore dollar", "SGD"),
        ]
        for family in families {
            for said in ["20 \(family.name)s", "20 \(family.name.capitalized)s", "lunch 20 \(family.name)s", "20 \(family.name) for lunch"] {
                for (currencies, home) in [(["USD"], "GBP"), (["USD", "GBP"], "USD"), (["GBP", "USD"], "GBP")] {
                    let draft = LedgerSentenceRules.resolve(utterance: said, raw: [:], currencies: currencies, homeCurrency: home)
                    if draft.currency != family.code || draft.amount != 20 {
                        Issue.record("账本 \(currencies) / 主币种 \(home)：「\(said)」落成 \(draft.currency) \(draft.amount.map { "\($0)" } ?? "nil")")
                    }
                }
            }
        }
    }

    /// 中文的长名与四语 CHF 词组：长短两档同属一支 —— 美元排最前面也不受影响（守着，免得以后的遮挡伤到它们）。
    @Test("中文名与四语 CHF 词组：美元排最前照样认得")
    func cjkAndChfNamesAreUnaffected() {
        let candidates = LedgerSentenceRules.detectableCurrencies(["USD", "CHF", "GBP", "EUR"])
        let cases: [(String, String)] = [
            ("午饭花了 20 澳元", "AUD"), ("午饭花了 20 加元", "CAD"), ("午饭花了 20 新西兰元", "NZD"),
            ("午饭花了 20 新加坡元", "SGD"), ("午饭花了 20 港币", "HKD"), ("午饭花了 20 瑞士法郎", "CHF"),
            ("50 swiss francs for the train", "CHF"), ("50 francs suisses pour le train", "CHF"),
            ("50 schweizer franken für den zug", "CHF"), ("50 francos suizos para el tren", "CHF"),
            ("50 francos suíços para o comboio", "CHF"),
        ]
        for (sentence, code) in cases {
            let got = LedgerSentenceRules.currencyPrior(sentence, from: candidates)
            if got != code { Issue.record("「\(sentence)」读成了 \(got ?? "nil")") }
        }
    }

    /// ⚠️ 钉住遮挡表今天的样子（`currencyShadowingSayings` 的碑写着「只有一组跨币种包含」）：往币种表里加长名时这一条会红 ——
    /// 那时按新表改碑、改这一条，⛔ 别只改这一条。
    /// ⭐ AW2.2（2026-10-31）按新表改过一次：碑与这一条同批改；补进来的每个名字另有一行读者（`AW22CurrencyAliasTests.rows`）。
    /// ⭐ AW3 ⑪（2026-10-31）再改一次：美元补了西葡单数 `dólar / dolar`（协调者裁定），西葡单数的长名随之进遮挡名单（下面 `aw3` 那 22 条，
    ///    表里早就有、AW2.2 收的）；碑（`LedgerQueryRules.currencyShadowingSayings`）同批改。
    @Test("遮挡表今天只有一组：USD 的美元词 ⊂ 美元一族六支的长名（AW2.1 的五种英文名 + AW2.2 补的六语写法 + AW3 西葡单数）")
    func shadowTableIsTheDollarFamilies() {
        #expect(LedgerQueryRules.currencyShadowingSayings.keys.sorted() == ["USD"])
        // AW2.1：五种带国名的元，英文单复数。
        let aw21 = ["australian dollar", "australian dollars", "canadian dollar", "canadian dollars",
                    "hong kong dollar", "hong kong dollars", "new zealand dollar", "new zealand dollars",
                    "singapore dollar", "singapore dollars"]
        // AW2.2：夹着 dollar / dollars / bucks / dólares / dolares 的新名字。（AW2.2 时西葡单数 dólar 还不是美元的说法，
        //   单数长名在下面 `aw3` 那一组。）
        let aw22: [String] = [
            // AUD
            "aussie dollar", "aussie dollars", "aussie bucks", "australian bucks", "dollar australien", "dollars australiens",
            "australische dollar", "australischen dollar", "australischer dollar", "australische dollars", "australischen dollars",
            "dólares australianos", "dolares australianos",
            // CAD
            "canadian bucks", "dollar canadien", "dollars canadiens", "kanadische dollar", "kanadischen dollar", "kanadischer dollar",
            "kanadische dollars", "kanadischen dollars", "kanada-dollar", "kanada dollar", "dólares canadienses", "dolares canadienses",
            "dólares canadenses", "dolares canadenses", "dólares canadianos", "dolares canadianos",
            // NZD
            "nz dollar", "nz dollars", "kiwi dollar", "kiwi dollars", "kiwi bucks", "dollar néo-zélandais", "dollars néo-zélandais",
            "dollar neo-zelandais", "dollars neo-zelandais", "neuseeländische dollar", "neuseeländischen dollar",
            "neuseeländischer dollar", "neuseeländische dollars", "neuseeländischen dollars", "neuseeland-dollar", "neuseeland dollar",
            "dólares neozelandeses", "dolares neozelandeses",
            // HKD
            "hongkong dollar", "hongkong dollars", "hk dollar", "hk dollars", "h.k. dollar", "h.k. dollars", "dollar de hong kong",
            "dollars de hong kong", "dollar hongkongais", "dollars hongkongais", "hongkong-dollar", "hongkonger dollar",
            "dólares de hong kong", "dolares de hong kong",
            // SGD
            "singaporean dollar", "singaporean dollars", "sing dollar", "sing dollars", "dollar de singapour", "dollars de singapour",
            "dollar singapourien", "dollars singapouriens", "singapur-dollar", "singapur dollar", "dólares de singapur",
            "dolares de singapur", "dólares singapurenses", "dolares singapurenses", "dólares de singapura", "dolares de singapura",
            // TWD
            "taiwan dollar", "taiwan dollars", "taiwanese dollar", "taiwanese dollars", "nt dollar", "nt dollars", "dollar taïwanais",
            "dollars taïwanais", "dollar taiwanais", "dollars taiwanais", "dollar de taïwan", "dollars de taïwan", "dollar de taiwan",
            "dollars de taiwan", "taiwan-dollar", "dólares taiwaneses", "dolares taiwaneses",
        ]
        // AW3 ⑪：美元补了西葡单数 dólar / dolar ⇒ 夹着它的西葡单数长名（AW2.2 就收在表里）进遮挡名单。
        let aw3: [String] = [
            "dólar australiano", "dolar australiano",
            "dólar canadiense", "dolar canadiense", "dólar canadense", "dolar canadense", "dólar canadiano", "dolar canadiano",
            "dólar neozelandés", "dolar neozelandes", "dólar neozelandês",
            "dólar de hong kong", "dolar de hong kong",
            "dólar de singapur", "dolar de singapur", "dólar singapurense", "dolar singapurense", "dólar de singapura", "dolar de singapura",
            "dólar taiwanés", "dolar taiwanes", "dólar taiwanês",
        ]
        let expected = (aw21 + aw22 + aw3).sorted()
        #expect((LedgerQueryRules.currencyShadowingSayings["USD"] ?? []).sorted() == expected)
        // 遮的就是那一段、等长：其余字一个不动。
        #expect(LedgerQueryRules.maskingShadowedSayings(of: "USD", in: "20 Australian Dollars, 5 USD")
                == "20 ··················, 5 USD")
        #expect(LedgerQueryRules.maskingShadowedSayings(of: "AUD", in: "20 australian dollars") == "20 australian dollars")
    }

    /// 账本顺序只在**同样具体**的说法之间断胜负；长名只遮它自己那一段。
    @Test("同样具体的两种说法照旧按账本顺序；没有长名时 dollars 照旧是美元")
    func recencyOnlyBreaksTiesBetweenEquallySpecificSayings() {
        func prior(_ text: String, _ recent: [String]) -> String? {
            LedgerSentenceRules.currencyPrior(text, from: LedgerSentenceRules.detectableCurrencies(recent))
        }
        // 两支各自独立说出来（两笔钱）：按候选顺序，与修前同一个落点。
        #expect(prior("20 australian dollars and 5 US dollars", ["USD"]) == "USD")
        #expect(prior("20 australian dollars and 5 US dollars", ["AUD", "USD"]) == "AUD")
        // 店名里的美元词让美元「说了」，贴着数的那个 dollars 却在长名里 ⇒ 仍是 AUD。
        #expect(prior("20 australian dollars at the Dollar Shop", ["USD"]) == "AUD")
        // 没有长名：AUD 排在前面也认 USD。
        #expect(prior("lunch 20 dollars", ["AUD", "USD"]) == "USD")
        #expect(prior("lunch 20 US dollars", ["AUD", "USD"]) == "USD")
        #expect(prior("lunch $20", ["AUD", "USD"]) == "USD")
    }

    /// 查询那一格同病：两支都算「说了」时「恰好一支」不成立，币种维落回模型那一格。
    @Test("查询：「australian dollars」只算 AUD 说了；更正金额那道换币种闸同口径")
    func queryAndCorrectionReadTheLongName() {
        let question = "how much did I spend in australian dollars this month"
        #expect(!LedgerQueryRules.mentionsCurrency("USD", in: question))
        #expect(LedgerQueryRules.mentionsCurrency("AUD", in: question))
        #expect(LedgerQueryRules.mentionsCurrency("USD", in: "how many dollars did I spend this year"))
        #expect(LedgerQueryRules.resolve(utterance: question, raw: [:], currencies: ["GBP", "USD", "AUD"]).currency == "AUD")
        #expect(LedgerQueryRules.resolve(utterance: question, raw: ["currency": "USD"], currencies: ["GBP", "USD", "AUD"]).currency == "AUD")
        // 账本里没有 AUD：模型挑的 USD 也不算「说了」⇒ 不按美元筛。
        #expect(LedgerQueryRules.resolve(utterance: question, raw: ["currency": "USD"], currencies: ["GBP", "USD"]).currency == nil)
        // 原行是 AUD 时「改成 25 australian dollars」不是换币种；原行是 USD 时照旧是。
        #expect(!AssistantAmountCorrectionRules.mentionsDifferentCurrency("make it 25 australian dollars", current: "AUD"))
        #expect(AssistantAmountCorrectionRules.mentionsDifferentCurrency("make it 25 australian dollars", current: "USD"))
    }
}

// MARK: - ② 葡语 você 档 / 西语 usted 档的删账祈使

struct AW21PoliteDeleteRoutingTests {

    /// 葡语 você 档（含宾语在前回指、「从清单里拿掉」、句末请求）。
    static let ptCommands: [String] = [
        "Elimine o café de 3 €", "Elimine a despesa de 12 €", "Por favor, elimine o café de 3 €", "Elimine 3 €",
        "Anule a despesa de 3 €", "Apague o café de 3 €", "Suprima o café de 3 €", "Descarte o café de 3 €",
        "O café de 3 €, elimine isso", "o café de 3 €, elimine por favor", "Elimine-o, o café de 3 €",
        "Apague da lista o café de 3 €", "Elimine da lista o café de 3 €", "Remova da lista o café de 3 €",
        "Tire da lista o café de 3 €",
    ]
    /// 西语 usted 档（动词表原来只有 tú 档）。
    static let esCommands: [String] = [
        "Suprima el gasto de 3 €", "Descarte el gasto de 3 €", "Tache el gasto de 3 €", "Borre 3 €", "Suprima 3 €",
        "El café de 3 €, bórrelo", "El café de 3 €, elimínelo", "Elimínelo, el gasto de 3 €", "Bórrelo, el café de 3 €",
        "El café de 3 €, suprímalo", "El café de 3 €, descártelo", "El café de 3 €, táchelo",
        "Borre de la lista el café de 3 €", "Elimine de la lista el café de 3 €", "Tache de la lista el café de 3 €",
        // 带重音的 tú 档代词粘连：词表早就收着，修前被子串预检挡掉（`ecQuickStems`）。
        "El café de 3 €, descártalo", "El café de 3 €, táchalo",
    ]

    @Test("路由落改动词（⛔ 不问一句、⛔ 不起草稿），单笔层读成删一笔", arguments: ptCommands + esCommands)
    func politeDeleteRoutesToEdit(_ sentence: String) {
        #expect(AssistantRouterRules.decide(utterance: sentence) == .verb(.edit), "路由没落改动词")
        let command = AssistantRouterRules.entryCommand(sentence)
        #expect(command?.kind == .delete, "不是删账指令")
        #expect(command?.vetoed == false, "被否决了（会问一句）")
        #expect(EntryEditRules.actionPrior(sentence) == .deleteOne, "单笔层没读成删一笔")
    }

    /// ⭐ 病例那一句：路由、单笔层、批量层三处读成同一件事（修前路由问一句、批量层读删除）。
    @Test("病例「Elimine o café de 3 €」：路由 / 单笔层 / 批量层一致")
    func reportedSentenceAgreesAcrossLayers() {
        for sentence in ["Elimine o café de 3 €", "Apague o café de 3 €"] {
            #expect(AssistantRouterRules.decide(utterance: sentence) == .verb(.edit), "「\(sentence)」路由没落改动词")
            #expect(EntryEditRules.actionPrior(sentence) == .deleteOne, "「\(sentence)」单笔层没读成删一笔")
            #expect(LedgerEditRules.actionPrior(sentence) == .delete, "「\(sentence)」批量层没读成删除")
        }
    }

    /// 西语不带重音的 Elimine / Borre / Anule / Quite + 西语宾语：与过去式（eliminé / borré … 漏了重音）分不开 ⇒ 照旧问一句；
    /// 真的过去式 / 否定 / 撤回 / 又记一笔也照旧问一句。
    @Test("照旧问一句：西语不带重音 + 西语宾语、过去式、否定、撤回、又记一笔")
    func ambiguousAndVetoedStillAsk() {
        for sentence in ["Elimine el gasto de 3 €", "Borre el café de 3 €", "Anule el gasto de 3 €", "Quite el café de 3 €",
                         "Ya eliminé el gasto de 3 €", "Ya elimine el gasto de 3 €", "Eliminei o café de 3 €",
                         "Não elimine o café de 3 €", "No elimine el café de 3 €", "Elimine o gasto de 3 € e regista 4 €",
                         "Elimine o café de 3 €? Não, deixa"] {
            #expect(AssistantRouterRules.decide(utterance: sentence) == .unclear, "「\(sentence)」不再问一句")
        }
    }

    /// 新收的词作名词出现时照旧是一笔账（葡语 descarte =「处理费」、法语 tache =「污渍」）。
    @Test("新收的词作名词出现：照旧记一笔")
    func nounsStillLog() {
        for sentence in ["Taxa de descarte de móveis 25 €", "Nettoyage d'une tache sur la veste 12 €", "Tache de vin, pressing 12 €"] {
            #expect(AssistantRouterRules.entryCommand(sentence) == nil, "「\(sentence)」被读成了删改指令")
            #expect(AssistantRouterRules.decide(utterance: sentence) == .verb(.log), "「\(sentence)」不再落记账")
            #expect(LedgerSentenceRules.resolve(utterance: sentence, raw: [:], homeCurrency: "EUR").canConfirm,
                    "「\(sentence)」不再是可确认的草稿")
        }
    }
}
