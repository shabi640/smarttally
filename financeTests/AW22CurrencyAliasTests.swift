//
//  AW22CurrencyAliasTests.swift
//  financeTests
//
//  **AW2.2（2026-10-31）币种表补名的会红读者**（AW2.1 交给协调者的第 2 条，协调者派工）：
//
//   修前「20 HK dollars」「20 aussie dollars」「20 taiwan dollars」「50 kanadische Dollar」「20 dollars canadiens」落成 **USD** 的
//   可确认草稿（错币种的写入方向）。英德那几句是数与 dollar 之间夹着国名形容词闭集（`LedgerSentenceRules.currencyNationalityPattern`）
//   里的 HK / aussie / taiwan / kanadische，法西葡那几句是 dollars / dólares 直接贴着数、国名跟在后面 —— 两种都是币种表里没有那支币种的
//   这个说法，AW2.1 的「最长说法赢」（`LedgerQueryRules.currencyShadowingSayings`）无从下手。
//   本批只往表里补名字（碑在 `LedgerQueryRules.extraCurrencyMentions` 策略③的例外）：
//
//   ① **每个新名字一行**（`rows`）—— 账本最近用的币种里**美元排第一**，照样读成那支长名，金额照旧；查询那道「说了哪支」的闸同口径
//      （美元不算说了）。表里新增的名字与这张表逐条对账，多一条少一条都红。
//   ② **裸 dollar(s) 照旧是美元**（六语）—— 哪怕账本里美元一族六支全排在美元前面。
//   ③ **有歧义的写法刻意不收**（裸 kiwi / aussie、法语 au dollar、「新币」「新元」、piastre / piasse、单独的 HK / NT / CDN、SFr）。
//
//  ⚠️ 句子全部是本文件自己写的（⛔ 没有一句来自封存的 held-out / 验证集）。
//  ⚠️ 零 `import FoundationModels`：先验 / 闸门都是纯代码，⛔ 不调端侧模型。
//

import Testing
import Foundation
@testable import finance

struct AW22CurrencyAliasTests {

    struct Row: Sendable, CustomTestStringConvertible {
        let code: String
        let alias: String
        let lang: String
        let sentence: String
        let amount: Double
        init(_ code: String, _ alias: String, _ lang: String, _ sentence: String, _ amount: Double) {
            self.code = code
            self.alias = alias
            self.lang = lang
            self.sentence = sentence
            self.amount = amount
        }
        var testDescription: String { "\(code)「\(alias)」\(lang)" }
    }

    /// 本批新增的每个名字一行。西葡同形的那几条（`dólares australianos` …）另写一句葡语，所以行数比名字多。
    static let rows: [Row] = [
        // AUD · 澳元
        Row("AUD", "aussie dollar", "en", "1 aussie dollar for the trolley", 1),
        Row("AUD", "aussie dollars", "en", "flat white 5 aussie dollars", 5),
        Row("AUD", "aussie bucks", "en", "paid 12 aussie bucks for parking", 12),
        Row("AUD", "australian bucks", "en", "paid 30 australian bucks for the ferry", 30),
        Row("AUD", "澳大利亚元", "zh", "在悉尼吃早午餐花了 45 澳大利亚元", 45),
        Row("AUD", "dollar australien", "fr", "1 dollar australien pour le chariot", 1),
        Row("AUD", "dollars australiens", "fr", "J'ai payé 25 dollars australiens pour le ferry", 25),
        Row("AUD", "australische dollar", "de", "50 australische Dollar für die Fähre", 50),
        Row("AUD", "australischen dollar", "de", "Mit 30 australischen Dollar das Abendessen bezahlt", 30),
        Row("AUD", "australischer dollar", "de", "1 australischer Dollar für den Einkaufswagen", 1),
        Row("AUD", "australische dollars", "de", "Taxi zum Hotel 40 australische Dollars", 40),
        Row("AUD", "australischen dollars", "de", "Mit 20 australischen Dollars den Kaffee bezahlt", 20),
        Row("AUD", "dólar australiano", "es", "Pagué 1 dólar australiano por el carrito", 1),
        Row("AUD", "dólares australianos", "es", "Pagué 30 dólares australianos por el ferry", 30),
        Row("AUD", "dolar australiano", "es", "pague 1 dolar australiano por la bolsa", 1),
        Row("AUD", "dolares australianos", "es", "gaste 25 dolares australianos en la cena", 25),
        Row("AUD", "dólar australiano", "pt", "Paguei 1 dólar australiano pelo carrinho", 1),
        Row("AUD", "dólares australianos", "pt", "Paguei 30 dólares australianos pela balsa", 30),
        Row("AUD", "dolar australiano", "pt", "paguei 1 dolar australiano pelo saco", 1),
        Row("AUD", "dolares australianos", "pt", "gastei 25 dolares australianos no jantar", 25),
        // CAD · 加元
        Row("CAD", "canadian bucks", "en", "spent 15 canadian bucks at Tim Hortons", 15),
        Row("CAD", "加拿大元", "zh", "在多伦多吃晚饭花了 30 加拿大元", 30),
        Row("CAD", "dollar canadien", "fr", "1 dollar canadien pour le parcmètre", 1),
        Row("CAD", "dollars canadiens", "fr", "J'ai payé 20 dollars canadiens pour le taxi", 20),
        Row("CAD", "kanadische dollar", "de", "50 kanadische Dollar für das Taxi", 50),
        Row("CAD", "kanadischen dollar", "de", "Mit 35 kanadischen Dollar das Frühstück bezahlt", 35),
        Row("CAD", "kanadischer dollar", "de", "1 kanadischer Dollar für den Parkautomaten", 1),
        Row("CAD", "kanadische dollars", "de", "Ahornsirup 12 kanadische Dollars", 12),
        Row("CAD", "kanadischen dollars", "de", "Mit 18 kanadischen Dollars das Mittagessen bezahlt", 18),
        Row("CAD", "kanada-dollar", "de", "Eishockeyticket 80 Kanada-Dollar", 80),
        Row("CAD", "kanada dollar", "de", "Fähre nach Victoria 60 Kanada Dollar", 60),
        Row("CAD", "dólar canadiense", "es", "Pagué 1 dólar canadiense por el parquímetro", 1),
        Row("CAD", "dólares canadienses", "es", "Pagué 20 dólares canadienses por el taxi", 20),
        Row("CAD", "dolar canadiense", "es", "pague 1 dolar canadiense por el parquimetro", 1),
        Row("CAD", "dolares canadienses", "es", "pague 25 dolares canadienses por la cena", 25),
        Row("CAD", "dólar canadense", "pt", "Paguei 1 dólar canadense pelo parquímetro", 1),
        Row("CAD", "dólares canadenses", "pt", "Paguei 20 dólares canadenses pelo táxi", 20),
        Row("CAD", "dolar canadense", "pt", "paguei 1 dolar canadense pelo parquimetro", 1),
        Row("CAD", "dolares canadenses", "pt", "paguei 25 dolares canadenses pelo jantar", 25),
        Row("CAD", "dólar canadiano", "pt", "Paguei 1 dólar canadiano pelo café", 1),
        Row("CAD", "dólares canadianos", "pt", "Gastei 30 dólares canadianos no táxi", 30),
        Row("CAD", "dolar canadiano", "pt", "paguei 1 dolar canadiano pelo cafe", 1),
        Row("CAD", "dolares canadianos", "pt", "gastei 40 dolares canadianos no hotel", 40),
        // NZD · 新西兰元
        Row("NZD", "纽元", "zh", "在奥克兰吃晚饭花了 80 纽元", 80),
        Row("NZD", "纽西兰元", "zh", "在皇后镇吃饭 60 纽西兰元", 60),
        Row("NZD", "nz dollar", "en", "1 NZ dollar for the trolley", 1),
        Row("NZD", "nz dollars", "en", "40 NZ dollars for the bungy photos", 40),
        Row("NZD", "kiwi dollar", "en", "1 kiwi dollar for parking", 1),
        Row("NZD", "kiwi dollars", "en", "fish and chips 25 kiwi dollars", 25),
        Row("NZD", "kiwi bucks", "en", "a pie for 8 kiwi bucks", 8),
        Row("NZD", "dollar néo-zélandais", "fr", "1 dollar néo-zélandais pour le parking", 1),
        Row("NZD", "dollars néo-zélandais", "fr", "J'ai payé 45 dollars néo-zélandais pour le kayak", 45),
        Row("NZD", "dollar neo-zelandais", "fr", "1 dollar neo-zelandais pour le caddie", 1),
        Row("NZD", "dollars neo-zelandais", "fr", "30 dollars neo-zelandais pour le diner", 30),
        Row("NZD", "neuseeländische dollar", "de", "200 neuseeländische Dollar für den Bungeesprung", 200),
        Row("NZD", "neuseeländischen dollar", "de", "Mit 60 neuseeländischen Dollar das Abendessen bezahlt", 60),
        Row("NZD", "neuseeländischer dollar", "de", "1 neuseeländischer Dollar fürs Parken", 1),
        Row("NZD", "neuseeländische dollars", "de", "Fish and Chips 25 neuseeländische Dollars", 25),
        Row("NZD", "neuseeländischen dollars", "de", "Mit 45 neuseeländischen Dollars die Kajaktour bezahlt", 45),
        Row("NZD", "neuseeland-dollar", "de", "Fähre 70 Neuseeland-Dollar", 70),
        Row("NZD", "neuseeland dollar", "de", "Abendessen 55 Neuseeland Dollar", 55),
        Row("NZD", "dólar neozelandés", "es", "Pagué 1 dólar neozelandés por el aparcamiento", 1),
        Row("NZD", "dólares neozelandeses", "es", "Pagué 45 dólares neozelandeses por el kayak", 45),
        Row("NZD", "dolar neozelandes", "es", "pague 1 dolar neozelandes por el carrito", 1),
        Row("NZD", "dolares neozelandeses", "es", "gaste 30 dolares neozelandeses en la cena", 30),
        Row("NZD", "dólar neozelandês", "pt", "Paguei 1 dólar neozelandês pelo estacionamento", 1),
        Row("NZD", "dólares neozelandeses", "pt", "Paguei 45 dólares neozelandeses pelo caiaque", 45),
        Row("NZD", "dolar neozelandes", "pt", "paguei 1 dolar neozelandes pelo carrinho", 1),
        Row("NZD", "dolares neozelandeses", "pt", "gastei 30 dolares neozelandeses no jantar", 30),
        // HKD · 港币
        Row("HKD", "hongkong dollar", "en", "1 Hongkong dollar for the tram", 1),
        Row("HKD", "hongkong dollars", "en", "300 Hongkong dollars at the night market", 300),
        Row("HKD", "hk dollar", "en", "1 HK dollar for the Star Ferry", 1),
        Row("HKD", "hk dollars", "en", "dim sum 38 HK dollars", 38),
        Row("HKD", "h.k. dollar", "en", "1 H.K. dollar for a newspaper", 1),
        Row("HKD", "h.k. dollars", "en", "120 H.K. dollars for the Peak Tram", 120),
        Row("HKD", "dollar de hong kong", "fr", "1 dollar de Hong Kong pour le ferry", 1),
        Row("HKD", "dollars de hong kong", "fr", "J'ai payé 88 dollars de Hong Kong pour les dim sum", 88),
        Row("HKD", "dollar hongkongais", "fr", "1 dollar hongkongais pour le tram", 1),
        Row("HKD", "dollars hongkongais", "fr", "200 dollars hongkongais au marché de nuit", 200),
        Row("HKD", "hongkong-dollar", "de", "Dim Sum 90 Hongkong-Dollar", 90),
        Row("HKD", "hongkonger dollar", "de", "Fähre 5 Hongkonger Dollar", 5),
        Row("HKD", "dólar de hong kong", "es", "Pagué 1 dólar de Hong Kong por el ferry", 1),
        Row("HKD", "dólares de hong kong", "es", "Pagué 88 dólares de Hong Kong por el dim sum", 88),
        Row("HKD", "dolar de hong kong", "es", "pague 1 dolar de hong kong por el tranvia", 1),
        Row("HKD", "dolares de hong kong", "es", "gaste 150 dolares de hong kong en el mercado", 150),
        Row("HKD", "dólar de hong kong", "pt", "Paguei 1 dólar de Hong Kong pela balsa", 1),
        Row("HKD", "dólares de hong kong", "pt", "Paguei 88 dólares de Hong Kong pelo dim sum", 88),
        Row("HKD", "dolar de hong kong", "pt", "paguei 1 dolar de hong kong pelo bonde", 1),
        Row("HKD", "dolares de hong kong", "pt", "gastei 150 dolares de hong kong no mercado", 150),
        // SGD · 新加坡元
        Row("SGD", "新加坡币", "zh", "在新加坡吃海南鸡饭花了 6 新加坡币", 6),
        Row("SGD", "singaporean dollar", "en", "1 singaporean dollar for kopi", 1),
        Row("SGD", "singaporean dollars", "en", "chilli crab 45 singaporean dollars", 45),
        Row("SGD", "sing dollar", "en", "1 Sing dollar for tissue packets", 1),
        Row("SGD", "sing dollars", "en", "chicken rice 6 Sing dollars at the hawker centre", 6),
        Row("SGD", "dollar de singapour", "fr", "1 dollar de Singapour pour un café", 1),
        Row("SGD", "dollars de singapour", "fr", "J'ai payé 15 dollars de Singapour pour le poulet au riz", 15),
        Row("SGD", "dollar singapourien", "fr", "1 dollar singapourien pour un thé", 1),
        Row("SGD", "dollars singapouriens", "fr", "12 dollars singapouriens au hawker centre", 12),
        Row("SGD", "singapur-dollar", "de", "Hawker-Essen 8 Singapur-Dollar", 8),
        Row("SGD", "singapur dollar", "de", "Taxi 25 Singapur Dollar", 25),
        Row("SGD", "dólar de singapur", "es", "Pagué 1 dólar de Singapur por un café", 1),
        Row("SGD", "dólares de singapur", "es", "Pagué 15 dólares de Singapur por el arroz con pollo", 15),
        Row("SGD", "dolar de singapur", "es", "pague 1 dolar de singapur por un te", 1),
        Row("SGD", "dolares de singapur", "es", "gaste 20 dolares de singapur en la cena", 20),
        Row("SGD", "dólar singapurense", "es", "Pagué 1 dólar singapurense por el agua", 1),
        Row("SGD", "dólares singapurenses", "es", "Pagué 12 dólares singapurenses por la comida", 12),
        Row("SGD", "dolar singapurense", "es", "pague 1 dolar singapurense por el agua", 1),
        Row("SGD", "dolares singapurenses", "es", "gaste 30 dolares singapurenses en el taxi", 30),
        Row("SGD", "dólar de singapura", "pt", "Paguei 1 dólar de Singapura por um café", 1),
        Row("SGD", "dólares de singapura", "pt", "Paguei 15 dólares de Singapura pelo frango com arroz", 15),
        Row("SGD", "dolar de singapura", "pt", "paguei 1 dolar de singapura pela agua", 1),
        Row("SGD", "dolares de singapura", "pt", "gastei 20 dolares de singapura no jantar", 20),
        // TWD · 新台币
        Row("TWD", "taiwan dollar", "en", "1 Taiwan dollar for a plastic bag", 1),
        Row("TWD", "taiwan dollars", "en", "bubble tea 60 taiwan dollars", 60),
        Row("TWD", "taiwanese dollar", "en", "1 taiwanese dollar for a bag", 1),
        Row("TWD", "taiwanese dollars", "en", "night market snacks 150 taiwanese dollars", 150),
        Row("TWD", "nt dollar", "en", "1 NT dollar for a bag", 1),
        Row("TWD", "nt dollars", "en", "beef noodles 180 NT dollars", 180),
        Row("TWD", "ntd", "en", "scooter rental 400 NTD", 400),
        Row("TWD", "dollar taïwanais", "fr", "1 dollar taïwanais pour un sac", 1),
        Row("TWD", "dollars taïwanais", "fr", "J'ai payé 60 dollars taïwanais pour un thé aux perles", 60),
        Row("TWD", "dollar taiwanais", "fr", "1 dollar taiwanais pour un sac", 1),
        Row("TWD", "dollars taiwanais", "fr", "150 dollars taiwanais au marché de nuit", 150),
        Row("TWD", "dollar de taïwan", "fr", "1 dollar de Taïwan pour un sachet", 1),
        Row("TWD", "dollars de taïwan", "fr", "300 dollars de Taïwan pour le train", 300),
        Row("TWD", "dollar de taiwan", "fr", "1 dollar de Taiwan pour un sachet", 1),
        Row("TWD", "dollars de taiwan", "fr", "90 dollars de Taiwan pour le métro", 90),
        Row("TWD", "taiwan-dollar", "de", "Bubble Tea 70 Taiwan-Dollar", 70),
        Row("TWD", "dólar taiwanés", "es", "Pagué 1 dólar taiwanés por la bolsa", 1),
        Row("TWD", "dólares taiwaneses", "es", "Pagué 60 dólares taiwaneses por el té de burbujas", 60),
        Row("TWD", "dolar taiwanes", "es", "pague 1 dolar taiwanes por la bolsa", 1),
        Row("TWD", "dolares taiwaneses", "es", "gaste 180 dolares taiwaneses en fideos", 180),
        Row("TWD", "dólar taiwanês", "pt", "Paguei 1 dólar taiwanês pela sacola", 1),
        Row("TWD", "dólares taiwaneses", "pt", "Paguei 60 dólares taiwaneses pelo chá de bolhas", 60),
        Row("TWD", "dolar taiwanes", "pt", "paguei 1 dolar taiwanes pela sacola", 1),
        Row("TWD", "dolares taiwaneses", "pt", "gastei 180 dolares taiwaneses em macarrao", 180),
        // CHF · 瑞郎（西葡单数）
        Row("CHF", "franco suizo", "es", "Pagué 1 franco suizo por la bolsa", 1),
        Row("CHF", "franco suíço", "pt", "Paguei 1 franco suíço pelo saco", 1),
        Row("CHF", "franco suico", "pt", "paguei 1 franco suico pelo saco", 1),
    ]

    /// 本批之前这七支在表里的样子（逐字照 `cc6ae4ad` 的币种表）：现表减掉这些 = 本批新增的名字，必须逐条等于 `rows` 里的名字。
    static let namesBeforeAW22: [String: [String]] = [
        "AUD": ["澳元", "澳币", "australian dollar", "australian dollars"],
        "CAD": ["加元", "加币", "toonie", "toonies", "loonie", "loonies", "canadian dollar", "canadian dollars"],
        "NZD": ["纽币", "新西兰元", "new zealand dollar", "new zealand dollars"],
        "HKD": ["港币", "港元", "港纸", "hong kong dollar", "hong kong dollars"],
        "SGD": ["新加坡元", "singapore dollar", "singapore dollars"],
        "TWD": ["新台币", "台币"],
        "CHF": ["瑞郎", "瑞士法郎", "法郎", "francs", "franc", "francs suisses", "franken", "schweizer franken",
                "francos suizos", "francos suíços", "francos suicos"],
    ]

    @Test("表里新增的名字与读者逐条对账：每个新名字至少一行，每一行的名字都真在表里、句子里真写着它")
    func newNamesAreExactlyTheRows() {
        for (code, before) in Self.namesBeforeAW22 {
            let now = Set(LedgerQueryRules.currencyMentions[code] ?? [])
            #expect(Set(before).isSubset(of: now), "\(code) 掉了本批之前就在的名字")
            let added = now.subtracting(before)
            let read = Set(Self.rows.filter { $0.code == code }.map(\.alias))
            if added != read {
                Issue.record("\(code)：表里新增却没有读者 \(added.subtracting(read).sorted())；读者有、表里却没有 \(read.subtracting(added).sorted())")
            }
        }
        for row in Self.rows where row.sentence.lowercased().range(of: row.alias) == nil {
            Issue.record("「\(row.sentence)」里没有写着「\(row.alias)」")
        }
    }

    @Test("每个新名字：账本里美元排第一，照样读成那支币种、金额照旧；查询那道闸只算那一支", arguments: rows)
    func newNameReadsItsCurrencyWithUSDFirst(_ row: Row) {
        let ledgers: [(currencies: [String], home: String)] = [
            (["USD", "GBP", "EUR"], "GBP"), (["USD"], "EUR"), (["USD", "CNY"], "CNY"),
        ]
        for ledger in ledgers {
            let draft = LedgerSentenceRules.resolve(utterance: row.sentence, raw: [:], currencies: ledger.currencies,
                                                    homeCurrency: ledger.home)
            if draft.currency != row.code || draft.amount != row.amount {
                Issue.record("账本 \(ledger.currencies) / 主币种 \(ledger.home)：「\(row.sentence)」落成 \(draft.currency) \(draft.amount.map { "\($0)" } ?? "nil")")
            }
        }
        // 查询那道闸：说的是这支；长名里夹着的 dollar / dólares / bucks 被遮掉，美元⛔ 算说了。
        #expect(LedgerQueryRules.mentionsCurrency(row.code, in: row.sentence))
        #expect(!LedgerQueryRules.mentionsCurrency("USD", in: row.sentence))
    }

    /// 长名只遮它自己那一段：裸的美元词照旧是美元，账本里美元一族六支全排在美元前面也一样。
    @Test("裸 dollar(s) / Dollar / dólares / bucks / 美元：美元一族排在前面也照旧是美元")
    func bareDollarWordsStayUSD() {
        let familyFirst = ["AUD", "CAD", "NZD", "HKD", "SGD", "TWD", "USD", "GBP"]
        let cases: [(sentence: String, amount: Double)] = [
            ("lunch 20 dollars", 20), ("20 bucks for lunch", 20), ("lunch 20 US dollars", 20),
            ("J'ai payé 20 dollars pour le taxi", 20), ("Taxi 50 Dollar", 50),
            ("Pagué 20 dólares por el taxi", 20), ("Paguei 20 dólares pelo táxi", 20), ("午饭 20 美元", 20),
        ]
        for item in cases {
            let draft = LedgerSentenceRules.resolve(utterance: item.sentence, raw: [:], currencies: familyFirst,
                                                    homeCurrency: "GBP")
            if draft.currency != "USD" || draft.amount != item.amount {
                Issue.record("「\(item.sentence)」落成 \(draft.currency) \(draft.amount.map { "\($0)" } ?? "nil")")
            }
            #expect(LedgerQueryRules.mentionsCurrency("USD", in: item.sentence))
        }
    }

    /// ⛔ 刻意不收的写法（理由在 `LedgerQueryRules.extraCurrencyMentions` 策略③的例外与 `AssistantLexiconL10n.qCurrencyAUD` 的碑）。
    @Test("有歧义的写法没进表：裸 kiwi / aussie、au dollar、新币 / 新元、piastre / piasse、单独的 HK / NT / CDN、SFr")
    func ambiguousNamesStayOut() {
        let everyName = Set(LedgerQueryRules.currencyMentions.values.flatMap { $0 }.map { $0.lowercased() })
        for word in ["kiwi", "kiwis", "aussie", "aussies", "au dollar", "au dollars", "新币", "新元",
                     "piastre", "piastres", "piasse", "piasses", "hk", "nt", "cdn", "sfr"] {
            #expect(!everyName.contains(word), "「\(word)」不该进币种表")
        }
        let cases: [(sentence: String, notCode: String)] = [
            ("kiwis 3 at the market", "NZD"), ("the aussie guy at the bar charged 20", "AUD"),
            ("Abonnement indexé au dollar, 20 dollars ce mois-ci", "AUD"), ("换了 1000 新币", "SGD"),
            ("买了全新元器件 200", "SGD"), ("20 piastres pour le café", "CAD"), ("20 piasses au dépanneur", "CAD"),
            ("HK 20 dim sum", "HKD"), ("NT 20 bubble tea", "TWD"), ("Cloudflare CDN 20", "CAD"),
        ]
        for item in cases {
            #expect(!LedgerQueryRules.mentionsCurrency(item.notCode, in: item.sentence), "「\(item.sentence)」被读成说了 \(item.notCode)")
            let got = LedgerSentenceRules.currencyPrior(item.sentence,
                                                        from: LedgerSentenceRules.detectableCurrencies([item.notCode, "USD"]))
            #expect(got != item.notCode, "「\(item.sentence)」读成了 \(item.notCode)")
        }
    }

    /// 查询（「说了哪支」）与更正金额那道换币种闸读的是同一张表、同一道遮挡（AW2.1 的碑）：新名字进表，两处自动跟上。
    @Test("查询与更正金额的换币种闸：说新名字只算那一支，美元不算")
    func queryAndCorrectionReadTheNewNames() {
        let questions: [(question: String, code: String)] = [
            ("how much did I spend in HK dollars this month", "HKD"),
            ("Combien j'ai dépensé en dollars australiens ce mois-ci", "AUD"),
            ("Wie viel habe ich diesen Monat in kanadischen Dollar ausgegeben", "CAD"),
            ("¿Cuánto gasté en dólares neozelandeses este mes?", "NZD"),
            ("Quanto gastei em dólares de Singapura este mês", "SGD"),
            ("这个月花了多少纽元", "NZD"),
            ("how much did I spend in taiwan dollars last month", "TWD"),
        ]
        for item in questions {
            #expect(!LedgerQueryRules.mentionsCurrency("USD", in: item.question), "「\(item.question)」算成说了美元")
            #expect(LedgerQueryRules.mentionsCurrency(item.code, in: item.question), "「\(item.question)」没认出 \(item.code)")
            let currencies = ["GBP", "USD", item.code]
            #expect(LedgerQueryRules.resolve(utterance: item.question, raw: [:], currencies: currencies).currency == item.code)
            #expect(LedgerQueryRules.resolve(utterance: item.question, raw: ["currency": "USD"], currencies: currencies).currency
                    == item.code)
        }
        #expect(!AssistantAmountCorrectionRules.mentionsDifferentCurrency("make it 25 HK dollars", current: "HKD"))
        #expect(AssistantAmountCorrectionRules.mentionsDifferentCurrency("make it 25 HK dollars", current: "USD"))
        #expect(!AssistantAmountCorrectionRules.mentionsDifferentCurrency("mach 25 kanadische Dollar daraus", current: "CAD"))
        #expect(AssistantAmountCorrectionRules.mentionsDifferentCurrency("mach 25 kanadische Dollar daraus", current: "USD"))
    }
}
