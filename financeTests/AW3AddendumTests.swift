//
//  AW3AddendumTests.swift
//  financeTests
//
//  **AW3 加派的八条（⑨–⑯）里七条的会红读者**（协调者 2026-10-31 逐条裁定；证据目录与 AW3 前八条同一份
//  `docs/validation/release-followup-2026-10-11/round2-2026-10-18/ai-waves/aw3-fixes-20261031/`）。
//
//  ⭐ 这个文件**只用 5dee23f0 上已经有的入口**（`AssistantRouterRules.decideWithEvidence` / `configDoubtSignal`、
//  `AssistantCapabilityMatcher.options`、`LedgerSentenceRules.resolve` / `kind(for:)` / `latinCurrencyMentionIsBound`、
//  `CurrencyMarks.scan`）—— 修前那棵树上它编得过、改了行为的每一条都红在断言上（红绿对照在证据 README）。
//  第 ⑯ 条（Siri 那一路的话术）要用本批新入口，在 `AW3AddendumNewAPITests.swift`。
//
//  ⑨ AW2.1-④ 西葡法改动词的代词粘连 / 敬称祈使（`AW3EditCliticTests`）
//  ⑩ AW2.2-① 四个字母的美元记号 AUS$ / CDN$ / CAN$（`AW3FourLetterDollarMarkTests`）
//  ⑪ AW2.2-④ 西葡单数 dólar / dolar（`AW3SingularDolarTests`）
//  ⑫ AW2.2-⑦ 国名 / 缩写打头的多词币种名不是店名（`AW3CountryCurrencyNameTests`）
//  ⑬ NF-v26-2 西语「más adelante」不是垫付（`AW3MasAdelanteTests`）
//  ⑭ S-52 余项「预算先撤了」（`AW3BudgetClearForNowTests`）
//  ⑮ S-74 余项 中文句末的问句尾巴（`AW3ZhQuestionTailTests`）
//  ⑰ 西法葡祈使改动词打头 + 限定词 + 物品 + 金额（`AW3RomanceImperativeEditTests`，协调者 2026-11-01 加派）
//  ⑱ AW4-F01 批量写入的商户维按整词（`AW3BulkMerchantWholeWordTests`）
//  ⑲ AW4-F02 已知商户紧跟范围词 / 紧挨「的账」也算过地点闸（`AW3KnownMerchantScopeTests`）
//  ⑳ AW4-F03 短句形状的计数名词拦截词收复数与四语写法（`AW3ShortLogCountNounTests`；同族旧读者改测整道闸）
//  ㉑ AW4-F04 报销意思上的「没报 / 还没报」开域闸（`AW3UnclaimedDomainTests`）
//  ㉒ ⑰ 的形状与闸推广到西法葡的取消动词（`AW3RomanceCancelTests`）
//  AW3.1 A 英文的取消动词「cancel + 限定词 + 带币种的金额 + 物品」（`AW3EnglishCancelTests`，协调者 2026-11-01 加派）
//  AW3.1 B 带闸的形状被闸挡下 ⛔ 不落记账（`AW3GatedCommandNeverLogsTests`）
//
//  ⚠️ 零 `import FoundationModels`、零模型：这里测的全是第一跳与记账句的代码判据。
//  ⚠️ `#expect` 第二参只收单个字面量（本仓碑）—— 要带上下文一律走 `Issue.record("…\(x)…")`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 配动词第二跳的候选全集（同 `SmartSettingsView.resolveConfigure`：⛔ featureGuide 不进这一跳）。
private let allCapabilityKeys = CapabilityKey.allCases.filter { $0 != .featureGuide }.map(\.rawValue)

// MARK: - ⑨ AW2.1-④：改动词的代词粘连 / 敬称祈使

struct AW3EditCliticTests {

    /// 病例「El café de 3 €, edítalo / actualízalo」修前是一张可确认的 3 € 草稿（`ecQuickStems` 配不上带重音的 edít / actualíz）；
    /// 同族零模型扫出来的：西语 tú「rectifícalo / edítala」、usted 档、葡语 modifica-o / modifique-o、法语 édite-le / mets-le à jour，
    /// 以及不带代词、宾语是「这笔账」的敬称祈使（Rectifique el gasto / Éditez la dépense / Mettez à jour la dépense / Modifique a despesa …）。
    @Test("AW2.1-④：代词粘连 / usted · você · vous 祈使的改动词 ⇒ 落改动词（修前是一张可确认的同额草稿）", arguments: [
        "El café de 3 €, edítalo", "El café de 3 €, actualízalo", "El café de 3 €, rectifícalo", "La cena de 30 €, edítala",
        "El café de 3 €, edítelo", "El café de 3 €, actualícelo", "El café de 3 €, modifíquelo", "El café de 3 €, cámbielo",
        "El café de 3 €, corríjalo", "El café de 3 €, muévalo a ocio",
        "O café de 3 €, modifica-o", "O café de 3 €, modifique-o",
        "Le café de 3 €, édite-le", "Le café de 3 €, éditez-le", "Le café de 3 €, mets-le à jour", "Le café de 3 €, mettez-le à jour",
        "Rectifique el gasto de 3 €", "Modifique el gasto de 3 €", "Actualice el gasto de 3 €", "Mueva el gasto de 3 € a ocio",
        "Éditez la dépense de 3 €", "Édite la dépense de 3 €", "Mettez à jour la dépense de 3 €", "Modifique a despesa de 3 €",
    ])
    func amendCommandsLandOnEdit(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.edit) {
            Issue.record("「\(text)」落 \(route)，应落改动词")
        }
    }

    /// 对照：修前就落改动词的同族（「cámbialo」是裁定里点名的对照句）。
    @Test("对照：cámbialo / modifícalo / corrígelo、葡 edita-o / altera-o、法 modifie-le、德 / 英照旧落改动词", arguments: [
        "El café de 3 €, cámbialo", "El café de 3 €, modifícalo", "El café de 3 €, corrígelo",
        "O café de 3 €, edita-o", "O café de 3 €, altera-o", "O café de 3 €, atualiza-o",
        "Le café de 3 €, modifie-le", "Le café de 3 €, corrige-le", "Le café de 3 €, change-le",
        "Den Kaffee für 3 €, ändere ihn", "Den Kaffee für 3 €, bearbeite ihn", "Den Kaffee für 3 €, aktualisiere ihn",
        "The £3 coffee, edit it", "The £3 coffee, update it", "Edit the £3 coffee",
    ])
    func peersStillLandOnEdit(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.edit) {
            Issue.record("「\(text)」落 \(route)，应落改动词")
        }
    }

    /// 反面：同一个词干长在名词 / 目的从句里（软件更新、限量版、出版社、「付钱让人换电池」）⇒ 照旧是一笔账。
    @Test("反面：名词与目的从句里的同一个词干照旧记账", arguments: [
        "Actualización del antivirus, 30 €", "Libro edición especial 25 €", "Editorial Planeta, libro 18 €", "Atualização do app 5 €",
        "Édition limitée du livre 20 €", "Mise à jour du logiciel 30 €", "Éditeur de texte, licence 15 €",
        "J'ai payé 30 € pour mettre à jour mon GPS", "Payé 15 € pour éditer mes photos",
        "Pagué 20 € para que me actualice el móvil", "Pagué 12 € para que me cambie la batería",
        "Pagué 50 € a la empresa para que mueva los muebles", "Software-Aktualisierung 20 €", "Special edition vinyl £25",
    ])
    func nounsAndPurposeClausesStillLog(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.log) {
            Issue.record("「\(text)」落 \(route)，应照旧记账")
        }
    }
}

// MARK: - ⑩ AW2.2-①：AUS$ / CDN$ / CAN$

struct AW3FourLetterDollarMarkTests {

    @Test("AUS$ / CDN$ / CAN$ ⇒ AUD / CAD（修前 AUS$ 被后缀 US$ 捞走判 USD，CDN$ / CAN$ 一个记号都不中）", arguments: [
        ("lunch AUS$20", "AUD"), ("taxi AUS$ 35.50", "AUD"), ("lunch CDN$20", "CAD"), ("lunch CAN$20", "CAD"),
        ("hotel 1.234,50 CAN$", "CAD"),
    ])
    func scanReadsTheFourLetterMarks(_ text: String, _ iso: String) {
        let got = CurrencyMarks.scan(text, table: CurrencyMarks.unambiguous)
        if got != [iso] {
            Issue.record("「\(text)」扫出 \(got)，应是 [\(iso)]")
        }
    }

    @Test("一句话记账：lunch AUS$20 / CDN$20 / CAN$20 ⇒ 那支币种 20（美元排第一的账本里也一样）")
    func sentenceReadsTheFourLetterMarks() {
        for (text, iso) in [("lunch AUS$20", "AUD"), ("lunch CDN$20", "CAD"), ("lunch CAN$20", "CAD")] {
            let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], currencies: ["USD", "GBP", "EUR"],
                                                    homeCurrency: "GBP")
            if draft.currency != iso || draft.amount != 20 {
                Issue.record("「\(text)」落成 \(draft.currency) \(draft.amount.map { "\($0)" } ?? "nil")，应是 \(iso) 20")
            }
        }
    }

    @Test("既有记号一条没动：US$ / CA$ / AU$ / A$ / C$ / HK$")
    func existingMarksUnchanged() {
        for (text, iso) in [("lunch US$20", "USD"), ("lunch CA$20", "CAD"), ("lunch AU$20", "AUD"), ("lunch A$20", "AUD"),
                            ("lunch C$20", "CAD"), ("dim sum HK$80", "HKD")] {
            let got = CurrencyMarks.scan(text, table: CurrencyMarks.unambiguous)
            if got != [iso] {
                Issue.record("「\(text)」扫出 \(got)，应是 [\(iso)]")
            }
        }
    }
}

// MARK: - ⑪ AW2.2-④：西葡单数 dólar / dolar

struct AW3SingularDolarTests {

    @Test("西葡单数 dólar / dolar ⇒ 美元（修前落主币种）", arguments: [
        "Pagué 1 dólar por el café", "Pagué 1 dolar por el café", "Paguei 1 dólar pelo café",
    ])
    func singularIsUSD(_ text: String) {
        let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], currencies: ["USD", "GBP", "EUR"],
                                                homeCurrency: "GBP")
        if draft.currency != "USD" || draft.amount != 1 {
            Issue.record("「\(text)」落成 \(draft.currency) \(draft.amount.map { "\($0)" } ?? "nil")，应是 USD 1")
        }
    }

    /// 带国名的长名照旧赢：单数进表之后，那些长名自动进 USD 的遮挡名单（`LedgerQueryRules.currencyShadowingSayings`）。
    @Test("带国名的单数长名照旧是那支币种（最长的说法赢）", arguments: [
        ("Pagué 1 dólar canadiense por el café", "CAD"), ("Paguei 1 dólar australiano pelo café", "AUD"),
        ("Pagué 1 dólar de Hong Kong por el té", "HKD"), ("Pagué 1 dólar neozelandés por el café", "NZD"),
        ("Pagué 1 dólar de Singapur por el café", "SGD"), ("Pagué 1 dólar taiwanés por el té", "TWD"),
        ("Paguei 1 dólar canadense pelo café", "CAD"),
    ])
    func longNamesStillWin(_ text: String, _ iso: String) {
        let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], currencies: ["USD", "GBP", "EUR"],
                                                homeCurrency: "GBP")
        if draft.currency != iso || draft.amount != 1 {
            Issue.record("「\(text)」落成 \(draft.currency) \(draft.amount.map { "\($0)" } ?? "nil")，应是 \(iso) 1")
        }
        #expect(!LedgerQueryRules.mentionsCurrency("USD", in: text))
    }
}

// MARK: - ⑫ AW2.2-⑦：国名 / 缩写打头的多词币种名不是店名

struct AW3CountryCurrencyNameTests {

    @Test("国名 / 缩写打头的多词币种名贴着数 ⇒ 那支币种（修前当成店名、落主币种）", arguments: [
        ("paid HK dollars 20 for dim sum", "HKD"), ("paid Hong Kong dollars 20 for dim sum", "HKD"),
        ("paid Australian dollars 20 for lunch", "AUD"), ("paid NZ dollars 20 for lunch", "NZD"),
        ("paid New Zealand dollars 20 for lunch", "NZD"), ("paid Aussie dollars 20 for lunch", "AUD"),
        ("paid Singapore dollars 20 for chicken rice", "SGD"),
    ])
    func countryNamedCurrencyIsMoney(_ text: String, _ iso: String) {
        let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], currencies: ["USD", "GBP", "EUR"],
                                                homeCurrency: "GBP")
        if draft.currency != iso || draft.amount != 20 {
            Issue.record("「\(text)」落成 \(draft.currency) \(draft.amount.map { "\($0)" } ?? "nil")，应是 \(iso) 20")
        }
    }

    /// 反例读者（裁定点名「Bar Euro 14」要留住）：单个词首大写的币种词照旧当店名的一部分 ⇒ 主币种。
    @Test("单个词首大写的币种词照旧是店名：Bar Euro 14 / Café Yen 6 / Dollar Shave Club 9 / Dollar Tree 5 ⇒ 主币种", arguments: [
        "Bar Euro 14", "lunch at Bar Euro 14", "Café Yen 6", "Dollar Shave Club 9", "Dollar Tree 5",
    ])
    func singleTitleCaseWordStaysAShopName(_ text: String) {
        let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], currencies: ["USD", "GBP", "EUR"],
                                                homeCurrency: "GBP")
        if draft.currency != "GBP" {
            Issue.record("「\(text)」落成 \(draft.currency)，应是主币种 GBP")
        }
    }

    @Test("判据那一格：多词说法贴着数就算；单个词首大写的不算；全大写的码照旧算")
    func boundJudgement() {
        #expect(LedgerSentenceRules.latinCurrencyMentionIsBound("hk dollars", in: "paid HK dollars 20 for dim sum"))
        #expect(LedgerSentenceRules.latinCurrencyMentionIsBound("hong kong dollars", in: "paid Hong Kong dollars 20 for dim sum"))
        #expect(LedgerSentenceRules.latinCurrencyMentionIsBound("australian dollars", in: "paid Australian dollars 20 for lunch"))
        #expect(!LedgerSentenceRules.latinCurrencyMentionIsBound("euro", in: "Bar Euro 14"))
        #expect(!LedgerSentenceRules.latinCurrencyMentionIsBound("yen", in: "Café Yen 6"))
        #expect(LedgerSentenceRules.latinCurrencyMentionIsBound("eur", in: "EUR 12 lunch"))
    }
}

// MARK: - ⑬ NF-v26-2：西语「más adelante」

struct AW3MasAdelanteTests {

    /// 病例「He pagado 500 € del alquiler, lo compartiré con mi pareja más adelante.」修前判成报销档（整词表里不带重音的 adelante）。
    /// 落点照法 / 葡 / 西「más tarde」同义句今天的样子：普通支出、500、可确认（⛔ 不新定政策：英文同义句另带共享标，是英文分摊词表的事）。
    @Test("NF-v26-2：「…más adelante」是「以后」⇒ 不是报销档；金额 500、可确认（同法 / 葡对照句）")
    func masAdelanteIsLater() {
        for text in ["He pagado 500 € del alquiler, lo compartiré con mi pareja más adelante.",
                     "He pagado 500 € del alquiler, lo compartiré con mi pareja mas adelante."] {
            if let kind = LedgerSentenceRules.kind(for: text) {
                Issue.record("「\(text)」档位是 \(kind)，应是 nil")
            }
            let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "EUR")
            if draft.kind != nil || draft.amount != 500 || !draft.canConfirm {
                Issue.record("「\(text)」草稿 kind=\(String(describing: draft.kind)) amount=\(String(describing: draft.amount)) canConfirm=\(draft.canConfirm)")
            }
        }
        // 对照：同义句今天就是这个落点（修前修后一样）。
        for text in ["He pagado 500 € del alquiler, lo compartiré con mi pareja más tarde.",
                     "J'ai payé 500 € de loyer, je le partagerai avec mon partenaire plus tard.",
                     "Paguei 500 € do aluguel, vou dividir com meu parceiro mais adiante."] {
            let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "EUR")
            if draft.kind != nil || draft.amount != 500 || !draft.canConfirm {
                Issue.record("对照句「\(text)」草稿 kind=\(String(describing: draft.kind)) amount=\(String(describing: draft.amount))")
            }
        }
    }

    @Test("「en adelante / más adelante」两种时间说法都不算；「adelanté / adelante 50 € a Ana」照旧是垫付")
    func onlyTheTimePhrasesAreMasked() {
        #expect(LedgerSentenceRules.kind(for: "De ahora en adelante el gimnasio cuesta 30 € al mes") == nil)
        #expect(LedgerSentenceRules.kind(for: "Pagué 40 € de la cena, Ana me lo devolverá más adelante") == nil)
        #expect(LedgerSentenceRules.kind(for: "Adelanté 500 € del alquiler por mi compañero") == .reimbursable)
        #expect(LedgerSentenceRules.kind(for: "Le adelante 50 € a Ana para el regalo") == .reimbursable)
        #expect(LedgerSentenceRules.kind(for: "Adelanté 84 € por las bicis, me lo devolverán más adelante") == .reimbursable)
    }

    /// 裁定 363：明说「先只记我的支出」⇒ 普通支出（这一条修前修后一样，钉住遮罩没碰它）。
    @Test("裁定 363 照旧：垫了钱、又明说只记我的支出 ⇒ 普通支出")
    func ruling363Holds() {
        let text = "Adelanté 84 € por las bicis, me lo devolverán más adelante; apunta solo mi gasto."
        #expect(LedgerSentenceRules.ownExpenseOnlyRequested(text))
        let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "EUR")
        #expect(draft.kind == nil)
        #expect(draft.amount == 84)
    }
}

// MARK: - ⑭ S-52 余项：「预算先撤了」

struct AW3BudgetClearForNowTests {

    @Test("S-52：「预算先撤了」⇒ 候选只剩关预算（修前 budgetSet 打头、交模型二选一）；「先 / 暂时」同族", arguments: [
        "预算先撤了", "预算先关了", "预算暂时撤了", "把预算先撤了", "先把预算撤了", "预算先撤掉", "预算先删了吧",
    ])
    func zhForNowClearsTheBudget(_ text: String) {
        let options = AssistantCapabilityMatcher.options(for: text, allKeys: allCapabilityKeys)
        if options != ["budgetClear"] {
            Issue.record("「\(text)」候选是 \(options)，应是 [budgetClear]")
        }
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.configure) {
            Issue.record("「\(text)」落 \(route)，应落配动词")
        }
    }

    @Test("五语的「暂时」尾巴同理", arguments: [
        "remove the budget for now", "turn off my budget for now", "cancel the budget for the time being",
        "supprime le budget pour l'instant", "lösch das Budget erst mal", "Budget vorerst löschen", "schalte das Budget vorerst aus",
        "desactiva el presupuesto por ahora", "desativa o orçamento por enquanto", "desativa o orçamento por agora",
    ])
    func foreignForNowClearsTheBudget(_ text: String) {
        let options = AssistantCapabilityMatcher.options(for: text, allKeys: allCapabilityKeys)
        if options != ["budgetClear"] {
            Issue.record("「\(text)」候选是 \(options)，应是 [budgetClear]")
        }
    }

    @Test("反面：不带「先」的「预算撤了」照旧两条都摆；设预算的句子带「先 / for now」照旧是设预算打头")
    func setAndReportStayAsTheyWere() {
        #expect(AssistantCapabilityMatcher.options(for: "预算撤了", allKeys: allCapabilityKeys) == ["budgetSet", "budgetClear"])
        #expect(AssistantCapabilityMatcher.options(for: "预算先设成 3000", allKeys: allCapabilityKeys).first == "budgetSet")
        #expect(AssistantCapabilityMatcher.options(for: "set the budget to 3000 for now", allKeys: allCapabilityKeys).first == "budgetSet")
    }
}

// MARK: - ⑮ S-74 余项：中文句末的问句尾巴

struct AW3ZhQuestionTailTests {

    /// 用户规矩：带问句信号的配置 / 改账句整句摆 chips。英文「Turn off the budget, ok?」靠问号早就摆 chips；
    /// 中文的「行吗 / 好吗 / 可以吗」不写问号也是在问 —— 修前被问句形状抢成查询（只读、拒成 mixedActions）。
    @Test("S-74：「把预算关了，行吗」⇒ 整句摆 chips（修前落查询）；同族尾巴", arguments: [
        "把预算关了，行吗", "把预算关了，好吗", "把预算关了可以吗",
    ])
    func zhTailAsks(_ text: String) {
        #expect(AssistantRouterRules.configDoubtSignal(text) == .question)
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .unclear {
            Issue.record("「\(text)」落 \(route)，应摆 chips")
        }
    }

    @Test("修前就摆 chips 的同族照旧（带问号 / 行不行 / 成吗 / 好不好，外语靠问号）", arguments: [
        "把预算关了，行吗？", "预算设成 3000，行不行", "把咖啡那笔删了，成吗", "把房租改成 900 好不好",
        "Turn off the budget, ok?", "Désactive le budget, d'accord ?", "Schalte das Budget aus, okay?",
        "Quita el presupuesto, ¿vale?", "Desativa o orçamento, pode ser?",
    ])
    func peersStillAsk(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .unclear {
            Issue.record("「\(text)」落 \(route)，应摆 chips")
        }
    }

    @Test("反面：记账句带尾巴照旧记账；句中的「还行」不算；不带尾巴的关预算照旧是配动词")
    func logSentencesAndPlainCommandsUnchanged() {
        #expect(AssistantRouterRules.decideWithEvidence(utterance: "午饭 45 块，记上行吗").route == .verb(.log))
        #expect(AssistantRouterRules.configDoubtSignal("这家店的咖啡还行吧 30") == nil)
        #expect(AssistantRouterRules.decideWithEvidence(utterance: "这家店的咖啡还行吧 30").route == .verb(.log))
        #expect(AssistantRouterRules.decideWithEvidence(utterance: "把预算关了").route == .verb(.configure))
        // 外语不带问号的「…, ok / …, vale」是应声，⛔ 不当问句（修前修后一样）。
        #expect(AssistantRouterRules.configDoubtSignal("Turn off the budget, ok") == nil)
    }
}

// MARK: - ⑰ 西法葡祈使改动词打头 + 限定词 + 物品 + 金额

struct AW3RomanceImperativeEditTests {

    /// 英文「Edit the £3 coffee」落改动词（金额贴着限定词，`ecObjAmount` 接住）；西法葡的语序是「物品 + de + 金额」，修前没有一条形状接得住 ——
    /// 一张可确认的同额草稿（「Cambia …」那几句落配动词、零候选）。
    @Test("⑰：西法葡祈使改动词 + 限定词 + 物品 + de + 金额 ⇒ 落改动词（修前是可确认的同额草稿 / 配动词零候选）", arguments: [
        "Edita el café de 3 €", "Modifica el café de 3 €", "Corrige el café de 3 €", "Cambia el taxi de 12 €", "Actualiza el café de 3 €",
        "Mueve el café de 3 € a ocio", "Marca la cena de 30 € como reembolsable", "Rectifica el taxi de 12 €",
        "Modifique el café de 3 €", "Corrija el café de 3 €", "Edite el café de 3 €", "Actualice el café de 3 €", "Mueva el café de 3 € a ocio",
        "Corrige mi café de 3 €", "Cambia ese taxi de 12 €", "Edita la cena del viernes de 30 €", "Por favor, edita el café de 3 €",
        "Modifie le café de 3 €", "Modifiez le café de 3 €", "Corrige le taxi de 12 €", "Corrigez le taxi de 12 €", "Édite le café de 3 €",
        "Éditez le café de 3 €", "Déplace le café de 3 € dans Loisirs", "Marque le dîner de 30 € comme remboursable", "Rectifie le taxi de 12 €",
        "Mets à jour le café de 3 €", "Mettez à jour le café de 3 €", "Modifie l'addition de 30 €", "Corrige mon café de 3 €",
        "Modifie ce taxi de 12 €", "Modifie le café à 3 €",
        "Corrige o café de 3 €", "Altera o café de 3 €", "Edita o café de 3 €", "Atualiza o café de 3 €", "Move o café de 3 € para Lazer",
        "Modifica o táxi de 12 €", "Altere o café de 3 €", "Corrija o café de 3 €", "Edite o café de 3 €", "Atualize o café de 3 €",
        "Mova o café de 3 € para Lazer", "Modifique o táxi de 12 €", "Corrige o meu café de 3 €", "Altera esse táxi de 12 €",
    ])
    func imperativeEditLandsOnEdit(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.edit) {
            Issue.record("「\(text)」落 \(route)，应落改动词")
        }
    }

    /// 否定式同英文「Don't edit the £3 coffee」⇒ 问一句（修前同样是可确认的同额草稿）。
    @Test("否定式 ⇒ 问一句（同英文 Don't edit …）", arguments: [
        "No edites el café de 3 €", "No actualices el café de 3 €", "No rectifiques el taxi de 12 €", "No cambies el taxi de 12 €",
        "No marques la cena de 30 € como reembolsable", "Não altere o café de 3 €", "Não alteres o café de 3 €", "Não atualizes o café de 3 €",
    ])
    func negatedImperativeAsks(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .unclear {
            Issue.record("「\(text)」落 \(route)，应问一句")
        }
    }

    /// 裁定：裸形同时是常见支出名词的动词不收 —— 法 change / changez（bureau de change、frais de change）、葡 muda / mude（a muda、mudança）。
    @Test("没收的动词照旧不落改动词：法 change / changez、葡 muda / mude", arguments: [
        "Change le café de 3 €", "Changez le café de 3 €", "Muda o café de 3 €", "Mude o café de 3 €",
    ])
    func droppedVerbsUnchanged(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route == .verb(.edit) {
            Issue.record("「\(text)」落了改动词（这个动词本批没收）")
        }
    }

    @Test("照旧记账：名词 / 过去时 / 叙述 / 不定冠词 / 没有限定词", arguments: [
        "Cambio de aceite 40 €", "Cambié el aceite, 40 €", "Cambié el aceite del coche por 40 €", "Modification du contrat 20 €",
        "Bureau de change 15 €", "Frais de change 3 €", "Change de devises à l'aéroport, 15 €", "J'ai changé les pneus, 300 €",
        "Mudança de casa 300 €", "Mudei o óleo, 40 €", "Paguei 40 € para mudar o óleo", "Marca blanca, el detergente de 3 €",
        "Marca própria, o detergente de 3 €", "Edita un café de 3 €", "Edita café de 3 €", "Mi hermano corrige el examen de 3 €",
    ])
    func nounsPastAndNarrativeStillLog(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.log) {
            Issue.record("「\(text)」落 \(route)，应照旧记账")
        }
    }

    /// 目的从句与「Cambia el aceite del coche, 40 €」修前就落配动词（cambiar / changer / muda 是配动词的标记，零候选），本条不碰。
    @Test("目的从句等修前就落配动词的句子：本条不碰（⛔ 不落改动词）", arguments: [
        "Pagué 40 € para cambiar el aceite", "Payé 30 € pour changer la batterie", "Muda de laranjeira 12 €", "Cambia el aceite del coche, 40 €",
    ])
    func purposeClausesNotEdit(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route == .verb(.edit) {
            Issue.record("「\(text)」落了改动词")
        }
    }

    /// 闸：宾语那一格比别的改账形状宽（限定词 + 任意词 + de + 金额），预算 / 存钱目标 / 周期账 / 规则的设值句也长这样 ⇒ 句里点了一条能力就不算。
    @Test("句里点了一条能力 ⇒ 不算，照旧走配动词（预算 / 存钱目标 / 周期账 / 规则）", arguments: [
        "Cambia el presupuesto a 3000 €", "Modifie le budget à 3000 €", "Cambia el presupuesto mensual a 3000 €", "Mets à jour le budget à 3000 €",
        "Cambia el objetivo de ahorro a 5000 €", "Modifie l'abonnement de 9,99 €", "Altera a assinatura de 9,99 €", "Cambia la regla de Uber de 12 €",
    ])
    func capabilitySentencesStayConfigure(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.configure) {
            Issue.record("「\(text)」落 \(route)，应照旧落配动词")
        }
    }
}

// MARK: - ⑱ AW4-F01：批量写入的商户维按整词

@MainActor
private func makeAddendumManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

private var addendumLondonCalendar: Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Europe/London")!
    return cal
}

private func addendumLondonDay(_ year: Int, _ month: Int, _ day: Int) -> Date {
    addendumLondonCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
}

@MainActor
struct AW3BulkMerchantWholeWordTests {

    /// 一份账本（都在 2026-10-30、分类 Shopping）+ 一句「把 <商户> 的账都改成 Books」的批量预览（预览与落库同一份 `bulkCandidates`）。
    private func plan(_ rows: [(merchant: String, amount: Double)], merchant: String) throws -> BulkEditPlan? {
        let manager = try makeAddendumManager()
        _ = try? manager.createCategory(named: "Shopping")
        _ = try? manager.createCategory(named: "Books")
        for row in rows {
            _ = try manager.save(amount: row.amount, currency: "GBP", merchant: row.merchant,
                                 date: addendumLondonDay(2026, 10, 30), category: "Shopping")
        }
        let request = LedgerEditRequest(action: .recategorize, period: .thisPeriod, merchant: merchant, targetCategory: "Books")
        return manager.bulkEditPlan(request, now: addendumLondonDay(2026, 10, 31), calendar: addendumLondonCalendar, startDay: 1)
    }

    @Test("AW4-F01：批量改「Waterstones」⛔ 再圈到「NotWaterstones」（修前 3 笔、卡上 Shops 两家）")
    func waterstonesDoesNotSweepNotWaterstones() throws {
        let preview = try #require(try plan([("Waterstones", 30), ("Waterstones", 31), ("NotWaterstones", 7)], merchant: "Waterstones"))
        #expect(preview.matchedCount == 2)
        #expect(!preview.merchants.contains("NotWaterstones"))
    }

    @Test("「Shell」⛔ 圈到「Shellfish Shack」；「Shell Garage」照旧圈到")
    func shellDoesNotSweepShellfishShack() throws {
        let preview = try #require(try plan([("Shell", 40), ("Shell Garage", 35), ("Shellfish Shack", 25)], merchant: "Shell"))
        #expect(preview.matchedCount == 2)
        #expect(!preview.merchants.contains("Shellfish Shack"))
    }

    @Test("整词照旧圈得到：Tesco ⊂ Tesco Express / TESCO STORE 3421，Sainsbury ⊂ Sainsbury's，Nando's == Nandos")
    func wholeWordKeepsTheUsualRecall() throws {
        let tesco = try #require(try plan([("Tesco", 10), ("Tesco Express", 5), ("TESCO STORE 3421", 7)], merchant: "Tesco"))
        #expect(tesco.matchedCount == 3)
        let sainsbury = try #require(try plan([("Sainsbury's", 20), ("Sainsbury’s Local", 6)], merchant: "Sainsbury"))
        #expect(sainsbury.matchedCount == 2)
        let nandos = try #require(try plan([("Nandos", 18), ("Nando's Leeds", 21)], merchant: "Nando's"))
        #expect(nandos.matchedCount == 2)
    }

    @Test("中日韩的店名照旧子串：「星巴克」照旧圈到「星巴克臻选」")
    func cjkStaysSubstring() throws {
        let preview = try #require(try plan([("星巴克", 5), ("星巴克臻选", 8)], merchant: "星巴克"))
        #expect(preview.matchedCount == 2)
    }

    @Test("查动词那一侧照旧子串：查「Waterstones」照旧算上 NotWaterstones；整词只在批量写入那一档")
    func queriesStaySubstring() {
        let query = LedgerRowMatcher(category: nil, currency: nil, merchant: "Waterstones")
        #expect(query.matches(merchant: "NotWaterstones", category: "Books", currency: "GBP", amount: 7))
        #expect(query.matches(merchant: "Waterstones", category: "Books", currency: "GBP", amount: 30))
    }
}

// MARK: - ⑲ AW4-F02：已知商户在范围词 / 「的账」位置上也算过闸 ④

struct AW3KnownMerchantScopeTests {

    private let ledgerMerchants = ["Nando's", "Tesco", "星巴克", "Waterstones"]

    /// 病例：「上个月所有 Nando's 的账」修前商户格被闸 ④（只认地点介词）丢掉 ⇒ 答的是 9 月**全部商户**的合计、卡上没有过滤行。
    @Test("AW4-F02：账本里有的店名紧跟范围词 / 紧挨「的账」⇒ 商户那一维定下来（六语各一句）", arguments: [
        ("上个月所有 Nando's 的账", "Nando's"), ("上个月所有星巴克的消费", "星巴克"), ("Tesco 的支出上个月有多少", "Tesco"),
        ("show all Nando's spending last month", "Nando's"), ("every Tesco purchase last month", "Tesco"),
        ("tous les Nando's du mois dernier", "Nando's"), ("alle Nando's Ausgaben im letzten Monat", "Nando's"),
        ("todos los Nando's del mes pasado", "Nando's"), ("todos os Nando's do mês passado", "Nando's"),
    ])
    func knownMerchantInScopePosition(_ text: String, _ expected: String) {
        let query = LedgerQueryRules.resolve(utterance: text, raw: [:], merchants: ledgerMerchants)
        if query.merchant != expected {
            Issue.record("「\(text)」商户是 \(query.merchant ?? "nil")，应是 \(expected)")
        }
    }

    @Test("没点店名的照旧；不在账本里的名字照旧丢掉（模型那一格不放宽）；地点介词那一路照旧")
    func unknownNamesStayDropped() {
        #expect(LedgerQueryRules.resolve(utterance: "上个月所有的账", raw: [:], merchants: ledgerMerchants).merchant == nil)
        #expect(LedgerQueryRules.resolve(utterance: "上个月所有 Foo 的账", raw: ["merchant": "Foo"], merchants: ledgerMerchants).merchant == nil)
        #expect(LedgerQueryRules.resolve(utterance: "how much at Tesco last month", raw: [:], merchants: ledgerMerchants).merchant == "Tesco")
        // 不在范围词 / 「的账」位置上的已知店名照旧不过闸 ④（在案代价：答更宽的数，卡上不印假的过滤行）。
        #expect(LedgerQueryRules.resolve(utterance: "上个月 Nando's 花了多少", raw: [:], merchants: ledgerMerchants).merchant == nil)
    }
}

// MARK: - ⑳ AW4-F03：短句形状的计数名词拦截词

struct AW3ShortLogCountNounTests {

    /// 病例「il lira 20 pages」修前过了短句形状 ⇒ 一张 £20、商户「il lira」的可确认草稿（拦截词只收了单数 page）。
    @Test("AW4-F03：数 + 计数名词的复数 / 四语写法 ⇒ 整道闸落域外（修前是一张可确认的草稿）", arguments: [
        "il lira 20 pages", "read 20 pages", "lu 20 pages", "20 Seiten gelesen", "leí 20 páginas", "li 20 páginas", "20 pagine",
        "Kapitel 3 heute", "capítulo 3 hoy", "Gleis 9 heute", "andén 3 hoy", "niveau 7 fini", "Folge 4 heute", "versão 2 hoje",
        "código 1234", "20 Schritte", "20 pasos hoy", "10 répétitions", "500 Kalorien", "5 millas hoy", "30 ans demain",
        "Ich bin 30 Jahre", "tengo 30 años", "tenho 30 anos", "faço 30 anos amanhã", "3 litros de leite", "200 gramos de queso",
    ])
    func countNounsAreOutOfScope(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .outOfScope {
            Issue.record("「\(text)」落 \(route)，应落域外")
        }
    }

    /// 复数 / 译文本身能是一笔花销的那几个**刻意没收**（单数挡的是编号读法，复数没有）；英文单数 step / degree / word 也没收；
    /// 葡语 anos 不进拦截词（欧葡「bolo / festa de anos」是生日），年龄句「tenho 30 anos」按形状挡（上一组）。
    @Test("真支出照旧记账：flights / lessons / seats / chambre 与 grad / step / degree 打头的短句、欧葡的生日（anos）、普通的店名 + 金额", arguments: [
        "flights 300", "lessons 60", "seats 80", "chambre 80 €", "grad dinner 30", "step class 8", "degree fees 9250", "bolo de anos 25",
        "festa de anos 50",
        "Uber 12", "Starbucks 4.50", "Pret 6.20", "taxi 15", "pizza 12 euros", "Lidl 23,40",
    ])
    func realExpensesStillLog(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.log) {
            Issue.record("「\(text)」落 \(route)，应照旧记账")
        }
    }
}

// MARK: - ㉑ AW4-F04：报销意思上的「没报 / 还没报」

struct AW3UnclaimedDomainTests {

    /// 端到端：域闸打开 ⇒ 查动词 ⇒ 查询落成 合计 × 报销 × 还没结清 × 全部时间（`LedgerKindDimensionTests` 早就这么期望，只是那条读者不过路由）。
    @Test("AW4-F04：「还有多少没报」开域闸、落查动词，查询是 合计 × 报销 × 还没结清 × 全部时间（修前整句域外）")
    func outstandingClaimsQuestionPassesTheGate() {
        let text = "还有多少没报"
        let voted = AssistantRouterRules.decideWithEvidence(utterance: text)
        #expect(voted.evidence.domainSignal)
        #expect(voted.route == .verb(.query))
        let query = LedgerQueryRules.resolve(utterance: text, raw: [:])
        #expect(query.aggregate == .total)
        #expect(query.kind == .reimbursable)
        #expect(query.settleState == .outstanding)
        #expect(query.period == .allTime)
    }

    @Test("「没报」在句末或后面跟 的 / 完 / 呢 / 吗 / 了 ⇒ 是域内词", arguments: [
        "还有多少没报", "还有多少没报的", "报销还没报完", "这笔还没报呢", "还有几笔没报吗",
    ])
    func claimsSenseOpensTheGate(_ text: String) {
        #expect(AssistantRouterRules.hasDomainWord(text))
    }

    @Test("反例照旧域外：报名 / 报警 / 报到 / 报道 / 报案 / 报告 / 报价", arguments: [
        "我还没报名", "还没报警", "没报到", "没报道", "没报案", "没报告", "没报价",
    ])
    func otherSensesStayOutOfScope(_ text: String) {
        #expect(!AssistantRouterRules.hasDomainWord(text))
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .outOfScope {
            Issue.record("「\(text)」落 \(route)，应照旧落域外")
        }
    }
}

// MARK: - ㉒ ⑰ 的形状推广到取消动词

struct AW3RomanceCancelTests {

    /// 取消那一族修前只认记录 / 账本名词宾语（v31 为「cancel the £9.99 subscription」留的口）⇒ 「Anula el café de 3 €」是一张可确认的同额草稿。
    @Test("㉒：取消动词祈使 + 限定词 + 物品 + de + 金额 ⇒ 落改动词（删那一笔；修前是可确认的同额草稿）", arguments: [
        "Anula el café de 3 €", "Cancela el taxi de 12 €", "Anula mi café de 3 €",
        "Annule le café de 3 €", "Annulez le café de 3 €", "Annule l'addition de 30 €",
        "Anula o café de 3 €", "Cancela o táxi de 12 €", "Anule o café de 3 €", "Cancele o café de 3 €",
        "El café de 3 €, cancélalo", "O café de 3 €, cancela-o", "O café de 3 €, cancele-o",
    ])
    func cancelImperativeLandsOnEdit(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.edit) {
            Issue.record("「\(text)」落 \(route)，应落改动词")
        }
    }

    @Test("对照：账本名词宾语与 anúlalo / annule-le 修前就落改动词", arguments: [
        "Anula el gasto de 35 €", "Annule la dépense de 12 €", "Cancela a despesa de 20 €", "Cancela el gasto de 35 €",
        "Anula a despesa de 20 €", "El café de 3 €, anúlalo", "Le café de 3 €, annule-le",
    ])
    func ledgerNounCancelStillEdits(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.edit) {
            Issue.record("「\(text)」落 \(route)，应落改动词")
        }
    }

    /// 西语 usted 的 anule / cancele 与漏了重音的过去式同形 ⇒ 问一句（同 ⑰ 的 cambie）；否定式问一句。
    @Test("西语 usted 的 anule / cancele 与否定式 ⇒ 问一句", arguments: [
        "Anule el café de 3 €", "Cancele el café de 3 €", "Cancele el gasto de 20 €", "Anule el gasto de 20 €",
        "No anules el café de 3 €", "No canceles el taxi de 12 €", "Não canceles o café de 3 €", "Não anule o café de 3 €",
    ])
    func ustedAndNegatedAsk(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .unclear {
            Issue.record("「\(text)」落 \(route)，应问一句")
        }
    }

    /// 闸：句里点了一条能力（订阅 / 预算）⇒ 不算，照旧落今天的落点。
    @Test("点了能力的句子照旧：订阅照旧落配动词；预算照旧", arguments: [
        ("Cancela la suscripción de Netflix de 12 €", AssistantRoute.verb(.configure)),
        ("Annule l'abonnement Netflix de 9,99 €", AssistantRoute.verb(.configure)),
        ("Cancela a assinatura de 9,99 €", AssistantRoute.verb(.configure)),
        ("Annule le budget de 3000 €", AssistantRoute.verb(.configure)),
    ])
    func capabilitySentencesStayPut(_ text: String, _ expected: AssistantRoute) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != expected {
            Issue.record("「\(text)」落 \(route)，应照旧落 \(expected)")
        }
    }

    @Test("名词 / 过去时的叙述照旧记账", arguments: [
        "Cancelé el viaje, me costó 40 €", "Annulation du vol 50 €", "Cancelamento do voo 50 €", "Cancelación del hotel 30 €",
        "J'ai annulé le dîner, 40 €",
    ])
    func nounsAndNarrativeStillLog(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.log) {
            Issue.record("「\(text)」落 \(route)，应照旧记账")
        }
    }
}

// MARK: - AW3.1 A 英文的取消动词：cancel + 限定词 + 带币种的金额 + 物品

struct AW3EnglishCancelTests {

    /// 取消那一族修前只认记录 / 账本名词宾语 ⇒「Cancel the £3 coffee」是一张可确认的同额草稿（同义的「Delete the £3 coffee」落改动词）。
    @Test("A：cancel + 限定词 + 带币种的金额 + 物品 ⇒ 落改动词（删那一笔，同 delete the £35 expense）", arguments: [
        "Cancel the £3 coffee", "cancel the 12 € taxi", "Cancel my £3 coffee", "Cancel the £3 flat white coffee",
        "Please cancel the £3 coffee", "Can you cancel the £3 coffee", "cancel the £3 coffee please", "Cancel the 12 pounds taxi",
    ])
    func englishCancelLandsOnEdit(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.edit) {
            Issue.record("「\(text)」落 \(route)，应落改动词")
        }
    }

    @Test("对照：delete 与账本名词宾语修前就落改动词", arguments: [
        "delete the £35 expense", "Delete the £3 coffee", "cancel the £35 expense", "Cancel the £3 one", "cancel the £12 payment",
    ])
    func deleteAndLedgerNounStillEdit(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.edit) {
            Issue.record("「\(text)」落 \(route)，应照旧落改动词")
        }
    }

    /// 带问号的请求同「Can you delete the £3 coffee?」问一句；「cancel that / this …」读作撤回（同修前的「Cancel that £35 expense」）问一句。
    @Test("否定 / 问句 / 句里另带否定 / 撤回说法 ⇒ 问一句（同 delete 那一族）", arguments: [
        "Don't cancel the £3 coffee", "Did I cancel the £3 coffee?", "Cancel the £3 coffee, not the tea",
        "Could you cancel the £3 coffee?", "Can you delete the £3 coffee?", "Cancel that £3 coffee", "Cancel that £35 expense",
    ])
    func negatedOrQuestionAsks(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .unclear {
            Issue.record("「\(text)」落 \(route)，应问一句")
        }
    }

    @Test("闸：点了能力的照旧落配动词（订阅 / 预算 / 规则）", arguments: [
        "Cancel my Netflix subscription £9.99", "Cancel the £9.99 Netflix subscription", "Cancel the £3000 budget", "Cancel the £12 Uber rule",
    ])
    func capabilitySentencesStayConfigure(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.configure) {
            Issue.record("「\(text)」落 \(route)，应照旧落配动词")
        }
    }

    @Test("照旧记账：过去时 / 叙述 / 名词 / 不定冠词", arguments: [
        "Cancelled the gym, £30 fee", "cancellation fee 20", "had to cancel the flight, lost £80",
        "Cancellation fee for the hotel £45", "Cancel a £3 coffee",
    ])
    func pastAndNarrativeStillLog(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.log) {
            Issue.record("「\(text)」落 \(route)，应照旧记账")
        }
    }

    @Test("不带币种的数不是钱：照旧", arguments: [
        ("Cancel the 3 o'clock meeting", AssistantRoute.outOfScope),
        ("Cancel the 3 day trip", AssistantRoute.outOfScope),
        ("Cancel the 2 tickets", AssistantRoute.unclear),
    ])
    func bareNumbersAreNotMoney(_ text: String, _ expected: AssistantRoute) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != expected {
            Issue.record("「\(text)」落 \(route)，应照旧落 \(expected)")
        }
    }
}

// MARK: - AW3.1 B 带闸的形状被闸挡下 ⛔ 不落记账

struct AW3GatedCommandNeverLogsTests {

    /// 修前：⑰ / ㉒ 的闸把句子从改动词那条路挡回来，金额形状（`<amount>`）兜底起了一张**可确认的同额草稿**；
    /// Siri 那一路（`LogSentenceIntent.requiresAssistant`）读到记账先验就自己起草稿。去掉金额那一句（「Cancela el presupuesto」…）零模型落 unclear。
    @Test("B：取消 / 改预算、存钱目标、规则 + 金额 ⇒ 同去掉金额那一句一样问一句；Siri 那一路交给助手", arguments: [
        "Cancela el presupuesto de 3000 €", "Cancela o orçamento de 3000 €", "Anula el presupuesto de 3000 €", "Modifica el presupuesto de 3000 €",
        "Anula la meta de ahorro de 500 €", "Annule l'objectif d'épargne de 500 €", "Cancela a meta de poupança de 500 €", "Anula la regla de Uber de 12 €",
    ])
    func gatedShapesAskLikeTheBareSentence(_ text: String) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .unclear {
            Issue.record("「\(text)」落 \(route)，应问一句（去掉金额那一句落 unclear）")
        }
        if let prior = AssistantRouterRules.prior(text), prior.verb == .log {
            Issue.record("「\(text)」先验仍是记账（\(prior.marker)）")
        }
        if !LogSentenceIntent.requiresAssistant(text) {
            Issue.record("「\(text)」Siri 那一路没交给助手（会自己起一张可确认的草稿）")
        }
    }

    /// 去掉金额那一句「Cancel the savings goal」零模型落配动词 ⇒ 整句落配动词，能力那一跳照旧读原句（候选里有清目标）。
    @Test("B：去掉金额那一句落配置的 ⇒ 整句落配置（英文存钱目标）")
    func bareConfigureSentenceKeepsConfigure() {
        let text = "Cancel the £500 savings goal"
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.configure) {
            Issue.record("「\(text)」落 \(route)，应落配动词")
        }
        let options = AssistantCapabilityMatcher.options(for: text, allKeys: allCapabilityKeys)
        if !options.contains("savingsGoalClear") {
            Issue.record("「\(text)」第二跳候选 \(options)，应含 savingsGoalClear")
        }
        if !LogSentenceIntent.requiresAssistant(text) {
            Issue.record("「\(text)」Siri 那一路没交给助手")
        }
    }

    @Test("修前就落配置的照旧：annule le budget / cambia el presupuesto a / 订阅", arguments: [
        ("Annule le budget de 3000 €", ["budgetClear", "budgetSet"]),
        ("Cambia el presupuesto a 3000 €", ["budgetSet"]),
        ("Anula la suscripción de Spotify de 9,99 €", ["recurringAdd", "recurringDelete"]),
    ])
    func configureSentencesStayPut(_ text: String, _ expected: [String]) {
        let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
        if route != .verb(.configure) {
            Issue.record("「\(text)」落 \(route)，应照旧落配动词")
        }
        let options = AssistantCapabilityMatcher.options(for: text, allKeys: allCapabilityKeys)
        if options != expected {
            Issue.record("「\(text)」第二跳候选 \(options)，应照旧 \(expected)")
        }
    }
}
