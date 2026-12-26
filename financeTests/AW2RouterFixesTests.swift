//
//  AW2RouterFixesTests.swift
//  financeTests
//
//  **AI 验收 part 2（2026-10-31）路由那一批的会红读者**：AW2-F03 / F04 / F05（`new-findings.md`）+ 协调者追加的
//  F08 / F09（删除那一族，v31 实现者交来）与 F10（v31 的币种回归）。
//
//   ① **F03 四语账单那一面**（`AW2LedgerFaceRoutingTests`）—— 「montre-moi les transactions」那四句修前一票先验都没有
//      （法语落查账卡、德西葡落动词 chips），导航卡根本出不来。三层都验（域闸 / 动词 / 能力）+ 面名 + 期次。
//   ② **F04「打开记账表单」**（`AW2EntryFormRoutingTests`）—— 修前路由落 chips、「问怎么用」落「目录里没找到」。
//   ③ **F05「打开那个月的账单」**（`AW2DeicticMonthTests`）—— 能力那一跳一条候选都没有；「那个月」要指这段对话里
//      上一次落定的那一期，指不到就追问，⛔ 绝不让模型挑一个不相干的月。
//   ④ **F08 单笔层的跨词删词**（`AW2EntryDeleteTests`）—— 「Ana ya me **ha pagado** su parte」里夹着葡语删词 `apaga`。
//   ⑤ **F09 德语短祈使「lösch」**（同上）—— 修前批量层落改分类卡。
//   ⑥ **F10 加元硬币名与扫表**（`AW2CurrencyWordTests`）—— v31「店名里的币种词不定币种」把「a toonie」也吞了；
//      币种词表逐词一行（每个词「贴着数」时都必须认得出它那支币种）。
//
//  ⚠️ 句子全部是本文件自己写的（⛔ 没有一句来自封存的 held-out / 验证集）。
//  ⚠️ 零 `import FoundationModels`：路由 / 先验 / 闸门都是纯代码，⛔ 不调端侧模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

private func makeDefaults(_ label: String = #function) -> UserDefaults {
    let suite = "AW2RouterFixesTests.\(label).\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    return UserDefaults(suiteName: suite)!
}

private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
    Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

// MARK: - ① F03：四语账单那一面

struct AW2LedgerFaceRoutingTests {

    /// 四语（+ 英文同批）「给我看 / 打开 + 账单那一面的屏幕名」。⚠️ 面名逐字取自屏幕（`NavigationFace.title` 的六语：
    /// Transactions / Buchungen / Movimientos / Transações）。
    static let ledgerSentences: [String] = [
        "montre-moi les transactions", "montre moi les transactions", "ouvre les transactions",
        "zeig mir die buchungen", "öffne die buchungen", "oeffne die buchungen",
        "muéstrame los movimientos", "muestrame los movimientos", "abre los movimientos",
        "mostra-me as transações", "mostra me as transacoes", "abre as transações",
        "show me the transactions", "open the transactions",
    ]

    @Test("三层都过：域闸 / 动词落配 / 能力首位 navigateTo，面名读成账单、不带期次", arguments: ledgerSentences)
    func ledgerSentencesReachTheNavigationCard(_ sentence: String) {
        #expect(AssistantRouterRules.hasDomainWord(sentence), "被判成了域外")
        #expect(AssistantRouterRules.decide(utterance: sentence) == .verb(.configure), "动词没落到配")
        #expect(AssistantCapabilityMatcher.candidates(for: sentence).first == CapabilityKey.navigateTo.rawValue,
                "能力首位不是 navigateTo")
        #expect(AssistantDeltaSchema.navigationFacePrior(sentence) == NavigationFace.ledger.rawValue)
        #expect(AssistantDeltaSchema.navigationPeriodPrior(sentence, today: "2026-10-31") == .noneSaid)
    }

    /// 带相对月份的那一档：期次由代码折（B097 ⑤ 那一支），⛔ 不交模型。
    @Test("带相对月份：期次由代码折成上个月")
    func relativeMonthIsFoldedByCode() {
        for sentence in ["montre-moi les transactions du mois dernier", "zeig mir die buchungen vom letzten monat",
                         "muéstrame los movimientos del mes pasado", "mostra-me as transações do mês passado"] {
            #expect(AssistantRouterRules.decide(utterance: sentence) == .verb(.configure), "「\(sentence)」没落到配")
            #expect(AssistantDeltaSchema.navigationFacePrior(sentence) == NavigationFace.ledger.rawValue)
            #expect(AssistantDeltaSchema.navigationPeriodPrior(sentence, today: "2026-10-31") == .month("2026-09"),
                    "「\(sentence)」的期次没折成上个月")
        }
    }

    /// ⭐ **反面哨兵**：四语查账句与分析那一面的既有门面句照旧（⛔ 不许被新加的账单词组抢走）。
    @Test("四语查账句照旧落查、分析那一面照旧落分析")
    func existingSentencesAreNotStolen() {
        for sentence in ["combien j'ai dépensé ce mois-ci", "wie viel habe ich diesen Monat ausgegeben",
                         "cuánto he gastado este mes", "quanto gastei este mês"] {
            #expect(AssistantRouterRules.decide(utterance: sentence) == .verb(.query), "「\(sentence)」被抢走了")
        }
        #expect(AssistantDeltaSchema.navigationFacePrior("montre-moi l'analyse du mois dernier") == NavigationFace.analysis.rawValue)
        #expect(AssistantCapabilityMatcher.candidates(for: "montre-moi l'analyse du mois dernier").first
                == CapabilityKey.navigateTo.rawValue)
        // ⛔ 裸的面名照旧不收（话题词）：一句与导航无关的话不许命中 navigateTo。
        #expect(!AssistantCapabilityMatcher.candidates(for: "transactions bancaires").contains(CapabilityKey.navigateTo.rawValue))
    }
}

// MARK: - ② F04：「打开记账表单」

struct AW2EntryFormRoutingTests {

    static let formSentences: [String] = [
        "打开记账表单", "调出记账表单", "open the entry form", "bring up the entry form",
        "ouvre le formulaire de saisie", "öffne das erfassungsformular", "abre el formulario de registro",
        "abre o formulário de registo",
    ]

    /// ⭐ 反面：带着表单名的**改设置**句照旧不是「教」（只收「打开 / 调出 + 表单名」，⛔ 不收裸表单名）。
    @Test("反面：表单名出现在别的句子里不抢「教」")
    func otherSentencesAreUntouched() {
        #expect(AssistantRouterRules.decide(utterance: "记账表单的默认币种改成欧元") != .verb(.teach))
        #expect(AssistantRouterRules.decide(utterance: "记一笔 午饭 30") == .verb(.log))
    }
}

// MARK: - ③ F05：「打开那个月的账单」

@MainActor
struct AW2DeicticMonthTests {

    @Test("路由：动词落配、能力首位 navigateTo、面名账单")
    func routing() {
        let sentence = "打开那个月的账单"
        #expect(AssistantRouterRules.decide(utterance: sentence) == .verb(.configure))
        #expect(AssistantCapabilityMatcher.candidates(for: sentence).first == CapabilityKey.navigateTo.rawValue)
        #expect(AssistantDeltaSchema.navigationFacePrior(sentence) == NavigationFace.ledger.rawValue)
        // 账单那一面与分析 / 回顾两面对齐（「打开.*的账单」），⛔ 裸的「账单」照旧不收。
        #expect(AssistantCapabilityMatcher.candidates(for: "打开上个月的账单").first == CapabilityKey.navigateTo.rawValue)
    }

    @Test("「那个月」六语都认得，「这个月 / 上个月」不算指代")
    func deicticTable() {
        for sentence in ["打开那个月的账单", "给我看那一个月的分析", "open the analysis for that month",
                         "montre-moi les transactions de ce mois-là", "zeig mir die buchungen aus jenem monat",
                         "muéstrame los movimientos de ese mes", "mostra-me as transações desse mês",
                         "abre a análise daquele mês"] {
            #expect(AssistantDeltaSchema.mentionsDeicticMonth(sentence), "「\(sentence)」的指代没认出来")
        }
        for sentence in ["打开这个月的账单", "给我看上个月的分析", "show me the analysis for this month",
                         "montre-moi les transactions du mois dernier", "abre el resumen de este mes"] {
            #expect(!AssistantDeltaSchema.mentionsDeicticMonth(sentence), "「\(sentence)」被当成了指代")
        }
    }

    /// ⭐⭐ 指代取得到、且在活词表里 ⇒ 就是它；取不到 / 不在词表里 ⇒ 待补期次（追问），⛔ 绝不交给模型。
    @Test("指代：取第一个在活词表里的候选；取不到就追问")
    func referentLandsOrAsks() {
        let sentence = "打开那个月的账单"
        let vocabulary: [DeltaRuntimeVocabulary: [String]] = [.dataMonth: ["2026-10", "2026-08"]]
        func period(_ referents: [String], model: String? = "2026-10") -> String? {
            var raw: [String: String] = ["navigationFace": "analysis"]
            if let model { raw["navigationPeriod"] = model }
            return AssistantDeltaSchema.codePriors(raw, utterance: sentence, capability: "navigateTo",
                                                   vocabulary: vocabulary, today: "2026-10-31",
                                                   referentMonths: referents)["navigationPeriod"]
        }
        // 自定义账期 [8/25, 9/25) 的两个候选：8 月在词表里 ⇒ 8 月（账单页再按 `ledgerLanding` 落回那一期）。
        #expect(period(["2026-08", "2026-09"]) == "2026-08")
        // 一期都指不到 ⇒ 追问（⛔ 不留模型给的 2026-10：那是一个不相干的月）。
        #expect(period([]) == AssistantDeltaSchema.unresolvedNavigationPeriod)
        #expect(period(["2026-09"]) == AssistantDeltaSchema.unresolvedNavigationPeriod)
        #expect(period([], model: nil) == AssistantDeltaSchema.unresolvedNavigationPeriod)
        // 面名照旧由代码读（账单）。
        let out = AssistantDeltaSchema.codePriors(["navigationFace": "analysis"], utterance: sentence,
                                                  capability: "navigateTo", vocabulary: vocabulary,
                                                  today: "2026-10-31", referentMonths: ["2026-08"])
        #expect(out["navigationFace"] == "ledger")
    }

}

// MARK: - ④⑤ F08 / F09：删除那一族

struct AW2EntryDeleteTests {

    /// 「X 已经把他那份还我了」六语：⛔ 永远不是删除；单笔层落门 A（结清），批量层不读成删除。
    static let paidMeTheirShare: [String] = [
        "那笔 20 镑的支出，小王已经把他那份还我了",
        "that £20 expense, Tom already paid me his part",
        "cette dépense de 20 €, Tom m'a déjà payé sa part",
        "die Ausgabe von 20 €, Tom hat mir seinen Anteil schon gezahlt",
        "ese gasto de 20 €, Ana ya me ha pagado su parte",
        "este gasto de 12 €, me lo ha pagado mi hermano",
        "ese gasto de 30 €, Lucía ya me había pagado su parte",
        "essa despesa de 20 €, a Ana já me pagou a parte dela",
        "essa despesa de 15 €, o Rui já me tinha pagado a parte dele",
    ]

    @Test("「X 把他那份还我了」⛔ 永远不读成删除（单笔层 + 批量层）", arguments: paidMeTheirShare)
    func repaymentIsNeverADelete(_ sentence: String) {
        #expect(EntryEditRules.actionPrior(sentence) != .deleteOne, "单笔层读成了删除")
        #expect(LedgerEditRules.actionPrior(sentence) != .delete, "批量层读成了删除")
    }

    /// ⭐ 病例那一句落门 A（结清）—— 与路由那一跳读同一份门 A 判据（`AssistantRouterRules.doorARepaymentShape`）。
    @Test("病例那一句落门 A（结清），⛔ 不是删除也不是改分类")
    func reportedSentenceLandsOnTheRepaymentDoor() {
        let sentence = "ese gasto de 20 €, Ana ya me ha pagado su parte"
        #expect(AssistantRouterRules.doorARepaymentShape(sentence))
        #expect(EntryEditRules.actionPrior(sentence) == .settleWithRepayment)
        #expect(EntryEditRules.actionPrior("that £20 expense, Tom already paid me his part") == .settleWithRepayment)
    }

    /// ⭐ 正向对照：真的单笔删除照旧是删除（六语 + 补进来的祈使）。
    @Test("真的删除照旧：六语 + 德语短祈使 + 葡语 você 档")
    func realDeletesStillDelete() {
        for sentence in ["borra ese gasto de 20 €", "apaga essa despesa de 20 €", "delete that £20 expense",
                         "supprime cette dépense de 20 €", "lösche die Ausgabe von 20 €", "删掉那笔 20 镑的支出"] {
            #expect(EntryEditRules.actionPrior(sentence) == .deleteOne, "「\(sentence)」不再是单笔删除")
        }
        // F09：批量层认得出「lösch / streich」与 você 档「apague / elimine」。
        for sentence in ["Lösch den Kaffee für 3 €", "Streich die 4,50 vom Bäcker", "lösch alle Netflix-Buchungen",
                         "Apague a despesa de 20 € do café", "Elimine o café de 3 €"] {
            #expect(LedgerEditRules.actionPrior(sentence) == .delete, "「\(sentence)」没读成删除")
        }
    }

    /// 词头 / 整词判据：夹在别的词里、或只是别的词的词头，都不算删词。
    @Test("删词要是词头；德语短祈使还要整词")
    func deleteMarkersMustStartAWord() {
        // 跨词拼出来的（v31 那一族）与夹在词中间的。
        #expect(LedgerEditRules.deleteMarkerNeverStartsAWord("apaga", in: "Ana ya me ha pagado su parte"))
        #expect(LedgerEditRules.deleteMarkerNeverStartsAWord("lösch", in: "die Buchung wurde gelöscht"))
        // 整词：「Löschung」「Streichholz」的词头不算。
        #expect(LedgerEditRules.deleteMarkerNeverStartsAWord("lösch", in: "mach die Löschung von 3 € rückgängig"))
        #expect(LedgerEditRules.deleteMarkerNeverStartsAWord("streich", in: "Streichhölzer für 2 €"))
        // 正向：词头 / 整词就算；中文与多词词组不归这条管（照旧按子串）。
        #expect(!LedgerEditRules.deleteMarkerNeverStartsAWord("lösch", in: "Lösch den Kaffee für 3 €"))
        #expect(!LedgerEditRules.deleteMarkerNeverStartsAWord("apaga", in: "apaga essa despesa"))
        #expect(!LedgerEditRules.deleteMarkerNeverStartsAWord("supprime", in: "l'supprime ça"))
        #expect(!LedgerEditRules.deleteMarkerNeverStartsAWord("删掉", in: "把它删掉"))
        #expect(!LedgerEditRules.deleteMarkerNeverStartsAWord("get rid of", in: "get rid of it"))
        // 回执用的那一句「撤销删除」不是删除。
        #expect(LedgerEditRules.actionPrior("mach die Löschung von 3 € rückgängig") != .delete)
    }
}

// MARK: - ⑥ F10：币种词（加元硬币名 + 扫表）

struct AW2CurrencyWordTests {

    private let candidates = LedgerSentenceRules.detectableCurrencies([])

    private func currency(_ sentence: String) -> String? {
        LedgerSentenceRules.currencyPrior(sentence, from: candidates)
    }

    /// ⭐⭐ 病例那一族：自带面值的加元硬币名本身就是这一笔的数（冠词 = 一枚、裸单数 = 一枚、件数 × 面值）。
    @Test("加元硬币名：冠词 / 裸单数 / 件数都定 CAD；店名不定")
    func canadianCoinSlangSetsCAD() {
        for sentence in ["spent a toonie at the coffee shop", "a loonie for the shopping cart", "toonie for parking",
                         "Loonie for the cart deposit", "two toonies for the parking meter", "3 loonies at the laundromat",
                         "paid in toonies at the car wash"] {
            #expect(currency(sentence) == "CAD", "「\(sentence)」没认出加元")
        }
        // ⛔ 店名：词首大写、后面紧跟另一个词首大写的词。
        #expect(currency("Loonie Bin snacks 6") == nil)
        #expect(currency("Toonie Tavern burger 12") == nil)
    }

    /// 走完整条记账判据：主币种是欧元时，一枚 toonie 是 2 加元（修前是 2 欧）。
    @Test("整条记账：主币种 EUR，「a toonie」= 2 CAD，「a ten-pound bunch」= 10 GBP")
    func fullResolveUsesTheCoinCurrency() {
        let toonie = LedgerSentenceRules.resolve(utterance: "spent a toonie at the coffee shop", raw: [:],
                                                 homeCurrency: "EUR")
        #expect(toonie.amount == 2)
        #expect(toonie.currency == "CAD")
        let loonie = LedgerSentenceRules.resolve(utterance: "a loonie for the shopping cart", raw: [:], homeCurrency: "GBP")
        #expect(loonie.currency == "CAD")
        // 扫表顺带补的连字符：金额读者认「ten-pound」，币种这一格修前只认空白。
        let flowers = LedgerSentenceRules.resolve(utterance: "bought a ten-pound bunch of flowers", raw: [:],
                                                  homeCurrency: "EUR")
        #expect(flowers.amount == 10)
        #expect(flowers.currency == "GBP")
    }

    /// ⭐⭐ **扫表**：币种词表里的每一个词（码 / 名 / 符号，六语，含 v31 之后的拉丁说法）贴着数时都认得出它那支币种。
    /// ⚠️ 表是现读的（`LedgerQueryRules.currencyMentions`）—— 往表里加一个词，这一条就多验一行；读不出来的那一行逐个点名。
    @Test("币种词表逐词：贴着数时认得出那支币种")
    func everyCurrencyWordBoundToANumberIsRead() {
        for (code, aliases) in LedgerQueryRules.currencyMentions.sorted(by: { $0.key < $1.key }) {
            // 码本身（与普通词同形的四个只认全大写 —— 本来就写成大写）。
            for sentence in ["paid 20 \(code) for lunch", "lunch \(code) 20"] where currency(sentence) != code {
                Issue.record("码 \(code)：「\(sentence)」读成了 \(currency(sentence) ?? "nil")")
            }
            for alias in aliases {
                let latin = alias.contains { $0.isASCII && $0.isLetter }
                let symbol = alias.count == 1 && !alias.first!.isLetter
                let sentences: [String]
                if symbol {
                    sentences = ["paid \(alias)20 for lunch"]
                } else if latin {
                    sentences = ["paid 20 \(alias) for lunch", "lunch, twenty \(alias)"]
                } else {
                    sentences = ["午饭花了 20 \(alias)"]
                }
                for sentence in sentences where currency(sentence) != code {
                    Issue.record("\(code) 的「\(alias)」：「\(sentence)」读成了 \(currency(sentence) ?? "nil")")
                }
            }
        }
    }

    /// v31 的本意照旧：店名里的币种词 ⛔ 定币种。
    @Test("店名里的币种词照旧不定币种（v31 本意）")
    func brandNamesStillDoNotSetTheCurrency() {
        for sentence in ["Golden Yen takeaway 18", "Euro Car Parks 6.50", "spent 5 at Dollar Tree", "paid 30 at Yen Sushi"] {
            #expect(currency(sentence) == nil, "「\(sentence)」的店名定了币种")
        }
    }
}
