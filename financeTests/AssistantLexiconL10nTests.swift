//
//  AssistantLexiconL10nTests.swift
//  financeTests
//
//  **六语对称**（2026-08-19 轮 R-Q）。
//
//  ⭐⭐ 这份测试是 `AssistantLexiconL10n` 存在的全部理由。
//  「中英对称」那条纪律在本仓已经翻过**七次**车（R-C/R-D/R-F/R-H/R-K/R-M/R-O），
//  而它每次都能被抓住，靠的是一条会红的测试（`topicsAreBilingual`）——
//  那条测试的判据是「中文有 CJK 码点、英文全是 ASCII」这个**巧合**。
//  四语没有这个巧合（`budget` 是 fr 也是 en，`gasto` 是 es 也是 pt），
//  所以四语的词必须**声明式**登记，判据才存在。
//
//  ⚠️ 这里测的全部是**纯函数与表的形状**，⛔ 零模型调用（三处碑文：financeTests 零
//  `import FoundationModels`）。四语的**行为**由 `scripts/ailab` 的 P5…P10 分语言报数。
//

import Testing
import Foundation
@testable import finance

// MARK: - 1. 六语对称

struct AssistantLexiconSymmetryTests {

    /// ⭐ **每一个词块，四门语言都要有词。**
    /// 缺一门 = 那门语言在这张表上是空的，而空表的表现是「静默落到别的分支」——
    /// 与「中英不对称」那七次复发逐字同构。
    @Test("每个词块 fr/de/es/pt 四半都非空")
    func everyBlockHasAllFourLanguages() {
        for (name, block) in AssistantLexiconL10n.allBlocks {
            for lang in AssistantLexiconLanguage.allCases {
                #expect(!block.words(lang).isEmpty, "词块 \(name) 缺 \(lang.rawValue) 那半")
            }
        }
    }

    /// 块要全部登记在 `allBlocks` 里（那张表是手写的，Swift 没有反射能替代它）。
    @Test("词块登记表的条数被钉住")
    func blockRegistryIsPinned() {
        #expect(AssistantLexiconL10n.allBlocks.count == AssistantLexiconL10n.blockCount,
                "加了词块就要登记进 allBlocks 并改 blockCount")
        let names = AssistantLexiconL10n.allBlocks.map(\.name)
        #expect(Set(names).count == names.count, "allBlocks 里有重名")
    }

    /// 词块里不许有空串 / 首尾空白。
    @Test("词块里没有空串、没有首尾空白")
    func blocksAreWellFormed() {
        for (name, block) in AssistantLexiconL10n.allBlocks {
            for lang in AssistantLexiconLanguage.allCases {
                for word in block.words(lang) {
                    #expect(!word.isEmpty, "\(name).\(lang.rawValue) 有空串")
                    #expect(word == word.trimmingCharacters(in: .whitespacesAndNewlines),
                            "\(name).\(lang.rawValue) 的「\(word)」带首尾空白")
                }
            }
        }
    }

    /// **同一门语言里**不许重复（那是抄了两遍，改一处漏一处）。
    /// ⚠️ 跨语言重复是**允许**的：es 与 pt 共用大量词，而「pt 收没收 gasto」
    ///    与「es 收没收 gasto」是两个问题（碑在 `LexiconBlock.all`）。
    @Test("同一门语言里没有重复词")
    func noDuplicatesWithinOneLanguage() {
        for (name, block) in AssistantLexiconL10n.allBlocks {
            for lang in AssistantLexiconLanguage.allCases {
                let keys = block.words(lang).map(AssistantRouterRules.normalize)
                #expect(Set(keys).count == keys.count, "\(name).\(lang.rawValue) 有重复词")
            }
        }
    }

    /// ⭐⭐ **拉丁短词闸**：子串匹配的表里，四语标记归一化后必须 ≥4 个字符。
    ///
    /// 病例（本仓已经栽过三次）：`Asda` 夹着 `as`、`Everyman` 夹着 `ever`、
    /// `laptop upgrade` 夹着 `top up`。法/西/葡的功能词（le / la / de / en / em）
    /// 短到几乎嵌在每一个词里，收一个就等于把那张表废掉。
    /// ⚠️ 豁免名单 `shortMarkerBlocks` 里的块按 `hasPrefix` / `hasSuffix` / 整句相等判，
    ///    结构上误伤不了别的词 —— 每一块的理由写在那张名单上。
    @Test("子串匹配的表里没有短于 4 字符的四语词")
    func latinMarkersAreLongEnough() {
        for (name, block) in AssistantLexiconL10n.allBlocks
        where !AssistantLexiconL10n.shortMarkerBlocks.contains(name) {
            for lang in AssistantLexiconLanguage.allCases {
                for word in block.words(lang) {
                    let key = AssistantRouterRules.normalize(word)
                    let why = "\(name).\(lang.rawValue) 的「\(word)」只有 \(key.count) 个字符 "
                        + "—— 子串匹配的表里这是 Asda/as 那个坑"
                    #expect(key.count >= 4, "\(why)")
                }
            }
        }
    }

    /// ⭐⭐ **一门语言的格子里不许躺着另一门语言独有的账本单位词**（2026-09-02 补）。
    ///
    /// 病例：`eSingularEntry.fr` 的末尾原来是 `"ce lançamento"` —— 法语指示词 +
    /// **葡语**名词，一条**结构上永不命中**的死词（法语句子不会写 `lançamento`，
    /// 葡语句子不会写 `ce`）。三条现有读者一条都拦不住它：长度闸只数字符、
    /// 同语言去重只查重复、`merge` 不做语言校验。
    /// ⚠️ 危害方向与这张表的碑一致但方向不利：单数指示语**少命中才危险**
    /// （一句真的单笔话掉回批量那条路 ⇒ 删掉一整批账）。
    /// ⛔ 判据只收**独有**的那几个（`gasto` 在 es/pt 同形、`garantia` 在 pt/es 同形，
    ///    这一类跨语言重复是**允许**的，碑在 `LexiconBlock.all` 上）。
    @Test("四语格子里没有另一门语言独有的账本单位词")
    func noCrossLanguageLedgerNouns() {
        // 每一条都只可能属于那一门语言（本机逐条核过：⛔ 不收 es/pt 共用的那几个）。
        let exclusive: [AssistantLexiconLanguage: [String]] = [
            .fr: ["dépense", "depense", "écriture", "ecriture"],
            .de: ["buchung", "eintrag", "ausgabe"],
            .es: ["apunte", "movimiento"],
            .pt: ["lançamento", "lancamento", "despesa"],
        ]
        for (name, block) in AssistantLexiconL10n.allBlocks {
            for lang in AssistantLexiconLanguage.allCases {
                let words = block.words(lang).map { $0.lowercased() }
                for (owner, nouns) in exclusive where owner != lang {
                    for noun in nouns where words.contains(where: { $0.contains(noun) }) {
                        Issue.record("\(name).\(lang.rawValue) 里躺着 \(owner.rawValue) 的「\(noun)」")
                    }
                }
            }
        }
    }

    /// 豁免名单里的块必须真的存在（改名了就红，⛔ 别让豁免指着一个不存在的块）。
    @Test("短词豁免名单指着的块都在")
    func shortMarkerExemptionsExist() {
        let names = Set(AssistantLexiconL10n.allBlocks.map(\.name))
        for exempt in AssistantLexiconL10n.shortMarkerBlocks {
            #expect(names.contains(exempt), "豁免名单里的 \(exempt) 不是一个真的词块")
        }
    }

    /// `merge` 的两条性质：**基表原样在前**、**保序去重**。
    /// ⭐ 这是「中英两半零行为改动」的结构性证据 —— ⛔ 不是靠人眼核对出来的。
    @Test("merge：基表原样在前，四语追加在后且去重")
    func mergeKeepsBaseFirstAndDedupes() {
        let base = ["budget", "预算"]
        let block = LexiconBlock(fr: ["budget", "devise"], de: ["budget", "währung"],
                                 es: ["presupuesto"], pt: ["orçamento"])
        let merged = AssistantLexiconL10n.merge(base: base, block)
        #expect(Array(merged.prefix(2)) == base)
        #expect(merged == ["budget", "预算", "devise", "währung", "presupuesto", "orçamento"])
    }
}

// MARK: - 2. 生产表真的接上了四语

struct AssistantLexiconWiringTests {

    /// 域内词表：四门语言各至少有一个词真的落进了 `domainLexicon`。
    @Test("域内词表接上了四语半边")
    func domainLexiconCarriesAllFour() {
        let table = Set(AssistantRouterRules.domainLexicon.map(AssistantRouterRules.normalize))
        for lang in AssistantLexiconLanguage.allCases {
            let words = AssistantLexiconL10n.domain.words(lang)
                .map(AssistantRouterRules.normalize)
            #expect(words.allSatisfy { table.contains($0) },
                    "domainLexicon 漏了 \(lang.rawValue) 的词")
        }
        // 基表原样在前（⛔ 中英两半一个字都没动）。
        #expect(Array(AssistantRouterRules.domainLexicon
            .prefix(AssistantRouterRules.domainLexiconBase.count))
            == AssistantRouterRules.domainLexiconBase)
    }

    /// 五个动词各自的四语半边都接上了。
    @Test("五动词的标记表各接上了四语半边")
    func verbMarkersCarryAllFour() {
        let blocks: [(AssistantVerb, LexiconBlock)] = [
            (.teach, AssistantLexiconL10n.verbTeach),
            (.edit, AssistantLexiconL10n.verbEdit),
            (.query, AssistantLexiconL10n.verbQuery),
            (.configure, AssistantLexiconL10n.verbConfigure),
            (.log, AssistantLexiconL10n.verbLog),
        ]
        for (verb, block) in blocks {
            let markers = Set(AssistantRouterRules.verbMarkers
                .first { $0.verb == verb }!.markers
                .map(AssistantRouterRules.normalize))
            for lang in AssistantLexiconLanguage.allCases {
                for word in block.words(lang) {
                    #expect(markers.contains(AssistantRouterRules.normalize(word)),
                            "\(verb.rawValue) 漏了 \(lang.rawValue) 的「\(word)」")
                }
            }
        }
    }

    /// 每个多轮话题四语都有词（⭐ 与 `topicsAreBilingual` 是同一条纪律的六语版）。
    @Test("每个多轮话题都是六语的")
    func everyTopicIsSixLingual() {
        let byTopic: [String: LexiconBlock] = [
            "budget": AssistantLexiconL10n.tTopicBudget,
            "savingsGoal": AssistantLexiconL10n.tTopicSavingsGoal,
            "monthPeriod": AssistantLexiconL10n.tTopicMonthPeriod,
            "homeCurrency": AssistantLexiconL10n.tTopicHomeCurrency,
            "appLanguage": AssistantLexiconL10n.tTopicAppLanguage,
            "category": AssistantLexiconL10n.tTopicCategory,
            "rule": AssistantLexiconL10n.tTopicRule,
            "recurring": AssistantLexiconL10n.tTopicRecurring,
            "appLock": AssistantLexiconL10n.tTopicAppLock,
            "module": AssistantLexiconL10n.tTopicModule,
            "display": AssistantLexiconL10n.tTopicDisplay,
            // ⭐ W2 新话题（AI 配动词能力审计 B7）。
            "export": AssistantLexiconL10n.tTopicExport,
            // ⭐ 2026-08-31 新话题：刷卡记账回执（⛔ 刻意不并进 "display"）。
            "walletReceipt": AssistantLexiconL10n.tTopicWalletReceipt,
            // ⭐ 2026-09-01 波 1 三个新话题。⚠️ `reviewRemark` 必须排在 `review` 之前
            //    （宽的那条在前会把「回顾里别写短评了」整句判成「在说回顾」）——
            //    顺序写在 `AssistantThreadRules.topics` 表上。
            "reviewRemark": AssistantLexiconL10n.tTopicReviewRemark,
            "review": AssistantLexiconL10n.tTopicReview,
            "smartLedgerSetup": AssistantLexiconL10n.tTopicSmartLedgerSetup,
            // ⭐ 2026-09-01 波 2 两个新话题。⚠️ `conceptCard` 必须排在 `module` 之后、
            //    `import` 必须排在 `export` 之前 —— 顺序写在 `AssistantThreadRules.topics` 表上。
            "conceptCard": AssistantLexiconL10n.tTopicConceptCard,
            "import": AssistantLexiconL10n.tTopicImport,
            // ⭐ 2026-09-02 波 5 一个新话题（B5-05）。⚠️ ⛔ 别并进 `module`：
            //    那个话题说的是「把次数统计这块界面打开/关掉」，这一条说的是
            //    「那张卡数哪几个分类」—— 跟进句在两者之间会乱指。
            "tallyCounter": AssistantLexiconL10n.tTopicTally,
        ]
        for entry in AssistantThreadRules.topics {
            guard let block = byTopic[entry.topic] else {
                Issue.record("话题 \(entry.topic) 没有登记四语词块")
                continue
            }
            let markers = Set(entry.markers.map(AssistantRouterRules.normalize))
            for lang in AssistantLexiconLanguage.allCases {
                let words = block.words(lang).map(AssistantRouterRules.normalize)
                #expect(!words.isEmpty, "话题 \(entry.topic) 缺 \(lang.rawValue)")
                #expect(words.allSatisfy { markers.contains($0) },
                        "话题 \(entry.topic) 的 \(lang.rawValue) 半边没接进 topics")
            }
        }
        // 反向：`byTopic` 不许指着一个不存在的话题。
        let declared = Set(AssistantThreadRules.topics.map(\.topic))
        for key in byTopic.keys { #expect(declared.contains(key), "\(key) 不是一个真话题") }
    }

    /// 能力先验表：**39 条**能力各自的四语半边都接上了
    /// （W2 起 24 → 27；2026-08-31 ② 的 ≈ 两条 → 29；同日回执两条 → 31；
    /// 2026-09-01 波 1 八条 → 39）。
    @Test("能力先验表接上了四语半边")
    func capabilityMatcherCarriesAllFour() {
        let byKey: [String: LexiconBlock] = [
            "budgetClear": AssistantLexiconL10n.capBudgetClear,
            "budgetSet": AssistantLexiconL10n.capBudgetSet,
            "savingsGoalClear": AssistantLexiconL10n.capSavingsGoalClear,
            "savingsGoalSet": AssistantLexiconL10n.capSavingsGoalSet,
            "moduleDisable": AssistantLexiconL10n.capModuleDisable,
            "moduleEnable": AssistantLexiconL10n.capModuleEnable,
            "recurringDelete": AssistantLexiconL10n.capRecurringDelete,
            "recurringSetActive": AssistantLexiconL10n.capRecurringSetActive,
            "recurringUpdate": AssistantLexiconL10n.capRecurringUpdate,
            "recurringConfirmDue": AssistantLexiconL10n.capRecurringConfirmDue,
            "recurringAdd": AssistantLexiconL10n.capRecurringAdd,
            "monthPeriodSet": AssistantLexiconL10n.capMonthPeriodSet,
            "homeCurrencySet": AssistantLexiconL10n.capHomeCurrencySet,
            "appLanguageSet": AssistantLexiconL10n.capAppLanguageSet,
            "categoryDelete": AssistantLexiconL10n.capCategoryDelete,
            "categoryRename": AssistantLexiconL10n.capCategoryRename,
            "categoryCreate": AssistantLexiconL10n.capCategoryCreate,
            "ruleDelete": AssistantLexiconL10n.capRuleDelete,
            "ruleUpsertWithHistory": AssistantLexiconL10n.capRuleUpsertWithHistory,
            "ruleUpsert": AssistantLexiconL10n.capRuleUpsert,
            "amountBlurDisable": AssistantLexiconL10n.capAmountBlurDisable,
            "amountBlurEnable": AssistantLexiconL10n.capAmountBlurEnable,
            "approxSymbolDisable": AssistantLexiconL10n.capApproxSymbolDisable,
            "approxSymbolEnable": AssistantLexiconL10n.capApproxSymbolEnable,
            "walletReceiptDisable": AssistantLexiconL10n.capWalletReceiptDisable,
            "walletReceiptEnable": AssistantLexiconL10n.capWalletReceiptEnable,
            "rowDensitySet": AssistantLexiconL10n.capRowDensitySet,
            // ⭐ 2026-09-02 ④：widget 柱子粒度。
            "widgetBarsSet": AssistantLexiconL10n.capWidgetBarsSet,
            "appLockDisable": AssistantLexiconL10n.capAppLockDisable,
            "appLockGrace": AssistantLexiconL10n.capAppLockGrace,
            "appLockEnable": AssistantLexiconL10n.capAppLockEnable,
            "exportLedger": AssistantLexiconL10n.capExportLedger,
            // ⭐ 2026-09-01 波 1 的八条。
            "settingsRead": AssistantLexiconL10n.capSettingsRead,
            "capabilityIndex": AssistantLexiconL10n.capCapabilityIndex,
            "assistantLogRead": AssistantLexiconL10n.capAssistantLogRead,
            "reviewRemarkDisable": AssistantLexiconL10n.capReviewRemarkDisable,
            "reviewRemarkEnable": AssistantLexiconL10n.capReviewRemarkEnable,
            "reviewSeenReset": AssistantLexiconL10n.capReviewSeenReset,
            "shortcutLinkReset": AssistantLexiconL10n.capShortcutLinkReset,
            "diagnosticsClear": AssistantLexiconL10n.capDiagnosticsClear,
            // ⭐ 2026-09-01 波 2 的六条。
            "conceptCardDisable": AssistantLexiconL10n.capConceptCardDisable,
            "conceptCardEnable": AssistantLexiconL10n.capConceptCardEnable,
            "recurringSkipDue": AssistantLexiconL10n.capRecurringSkipDue,
            "recurringConfirmDueWithAmount":
                AssistantLexiconL10n.capRecurringConfirmDueWithAmount,
            "importLedger": AssistantLexiconL10n.capImportLedger,
            "exportTaxYear": AssistantLexiconL10n.capExportTaxYear,
            // ⭐ 2026-09-02 波 4 的一条。
            "assistantUndoLast": AssistantLexiconL10n.capAssistantUndoLast,
            // ⭐ 2026-09-02 波 5 的四条。
            "navigateTo": AssistantLexiconL10n.capNavigateTo,
            "tallyCountedSet": AssistantLexiconL10n.capTallyCountedSet,
            "tallyCountedAdd": AssistantLexiconL10n.capTallyCountedAdd,
            "tallyCountedRemove": AssistantLexiconL10n.capTallyCountedRemove,
        ]
        for entry in AssistantCapabilityMatcher.table {
            guard let block = byKey[entry.key] else {
                Issue.record("能力 \(entry.key) 没有登记四语词块")
                continue
            }
            let markers = Set(entry.markers.map(AssistantRouterRules.normalize))
            for lang in AssistantLexiconLanguage.allCases {
                let words = block.words(lang).map(AssistantRouterRules.normalize)
                #expect(!words.isEmpty, "能力 \(entry.key) 缺 \(lang.rawValue)")
                #expect(words.allSatisfy { markers.contains($0) },
                        "能力 \(entry.key) 的 \(lang.rawValue) 半边没接进 table")
            }
        }
        #expect(byKey.count == AssistantCapabilityMatcher.table.count,
                "能力先验表新增了一条却没补四语（那是「中英不对称」的六语形态）")
    }

    /// 比较词那道数字闸必须认得四语的四条（⛔ 少了就把正常问句判成金额区间）。
    @Test("四语的比较词也进了 amountComparators")
    func fourLanguageComparatorsAreGuarded() {
        for word in AssistantLexiconL10n.qRefusalAmountFilter.all {
            #expect(LedgerQueryRules.amountComparators.contains(word),
                    "「\(word)」在拒绝表里却没进数字闸")
        }
    }

    /// 四语星期词真的接进了 `weekdayWords`，且**只有全名**。
    @Test("四语星期词接上了，且没有三字母缩写")
    func weekdayWordsCarryAllFour() {
        let table = Dictionary(uniqueKeysWithValues:
            LedgerSentenceRules.weekdayWords.map { (AssistantRouterRules.normalize($0.word), $0.weekday) })
        for (word, weekday) in AssistantLexiconL10n.weekdayPairs {
            let key = AssistantRouterRules.normalize(word)
            #expect(table[key] == weekday, "星期词「\(word)」没接进 weekdayWords")
            #expect(key.count >= 5, "「\(word)」太短 —— 三字母缩写是 Monzo/mon 那个坑")
        }
    }
}

// MARK: - 3. 两条 §7 缺陷的会红读者

struct AssistantLexiconRegressionTests {

    /// ⭐ **§7-工程-19**：英文半边缺「billing period」一族 —— 一句普通英文被判域外。
    /// ⚠️ 用**新语料**验（R-O 那段 held-out 一个字都没碰）。
    @Test("§7-工程-19：英文的 billing period 一族不再被判域外")
    func englishBillingPeriodIsInDomain() {
        for sentence in ["change my billing period",
                         "my billing period starts on the 25th",
                         "when does my billing cycle start",
                         "set my pay cycle to the 28th"] {
            #expect(AssistantRouterRules.hasDomainWord(sentence),
                    "「\(sentence)」里一个域内词都没有")
            #expect(AssistantRouterRules.decide(utterance: sentence) != .outOfScope)
        }
        // 能力那一跳照旧落在月周期上（⛔ 别把域闸的修法读成「能力表也变了」）。
        #expect(AssistantCapabilityMatcher.candidates(for: "change my billing period")
            == ["monthPeriodSet"])
    }

    /// ⛔ `cycle` 这个裸词**没有**被收进来（`bicycle` / `motorcycle` 会开闸）。
    /// ⚠️ 句子里刻意不放 `bought` / `paid` —— 那两个词本来就在域内表里（R-D 收的），
    ///    带上它们这条测试就变成了在测别的东西。
    @Test("§7-工程-19 的收词没有放宽到裸 cycle")
    func bareCycleStaysOut() {
        #expect(!AssistantRouterRules.hasDomainWord("a bicycle is faster than walking"))
        #expect(!AssistantRouterRules.hasDomainWord("the motorcycle race was great"))
    }

    /// ⭐⭐ **§7-工程-19 那条纪律的第 8 次复发**（2026-08-31 修）：≈ 符号与刷卡记账回执
    /// 两颗开关只往 `AssistantCapabilityMatcher` 加了标记，`domainLexicon` 一个词没加 ——
    /// 而域闸在动词裁定**之前**，于是这两颗开关**自己的门面句**在中/英/de/es/pt 上
    /// 一律得到「这句话不在记账这件事里」。⛔ 别拿「能力表里有啊」当反证。
    @Test("刷卡记账回执与 ≈ 两颗开关的门面句在六语上都进域内")
    func walletReceiptAndApproxFrontDoorIsInDomain() {
        for sentence in ["关掉回执", "不要回执了", "刷完卡别提醒我了",
                         "turn off the card-tap confirmation",
                         "no confirmation after I tap",
                         "stop the confirmation when I pay by card",
                         "把约等号去掉", "不显示约等于", "hide the ≈",
                         "ohne Bestätigung nach dem Bezahlen",
                         "keine Bestätigung mehr bitte",
                         "sin confirmación al pagar",
                         "sem confirmação ao pagar",
                         "plus de confirmation quand je paie"] {
            #expect(AssistantRouterRules.hasDomainWord(sentence),
                    "「\(sentence)」里一个域内词都没有")
            #expect(AssistantRouterRules.decide(utterance: sentence) != .outOfScope,
                    "「\(sentence)」被判成域外")
        }
    }

    /// ⛔ **裸的 `confirmation` 一族没有被收进来**（同 `bareCycleStaysOut` 的形状）：
    /// 收了它，「send me a confirmation email for the hotel」会当场进域内 ——
    /// 而收词标准是「这个词单独出现时，句子几乎不可能与这个 App 无关」。
    /// ⇒ 域内表里收的是**词组**（`payment confirmation` / `sans confirmation` …）。
    @Test("回执那批的收词没有放宽到裸 confirmation")
    func bareConfirmationStaysOut() {
        for sentence in ["send me a confirmation email for the hotel",
                         "did you get the confirmation for my flight",
                         "quelle est la confirmation de mon vol",
                         "ich brauche eine Bestätigung für meinen Flug",
                         "necesito una confirmación de mi vuelo",
                         "preciso de uma confirmação do meu voo"] {
            #expect(!AssistantRouterRules.hasDomainWord(sentence),
                    "「\(sentence)」被放进了域内")
        }
    }

    /// ⭐ **B068 / §7-63 的助手半边**（2026-10-13）：「课时卡 / 课时包 / class pass」补词前整句被域闸判
    /// outOfScope（零模型实测 @ 2cc6bc70，证据 `docs/validation/release-followup-2026-10-11/assistant-fixes/`）。
    /// 课时卡做在储值卡那一页（R-T），功能目录那半 U12 早收了 —— 这里钉**域闸、动词、开关候选**三格。
    /// ⚠️ 英文句用 track / add：`log a` 在功能目录里与 manual-log 同分（目录序 manual-log 在前），那是目录的事。
    @Test("B068：课时卡 / class pass 的门面句进域内，问路落 teach、开关落模块那一对")
    func classPassFrontDoorIsInDomain() {
        for sentence in ["课时卡怎么记", "课时卡怎么用", "课时包怎么记", "怎么记课时卡", "课时卡在哪",
                         "how do I track a class pass", "where do I add a class pass"] {
            #expect(AssistantRouterRules.hasDomainWord(sentence), "「\(sentence)」里一个域内词都没有")
            #expect(AssistantRouterRules.decide(utterance: sentence) == .verb(.teach),
                    "「\(sentence)」没落问路")
        }
        #expect(AssistantRouterRules.decide(utterance: "打开课时卡") == .verb(.configure))
        #expect(AssistantCapabilityMatcher.candidates(for: "打开课时卡") == ["moduleEnable"])
        #expect(AssistantCapabilityMatcher.candidates(for: "把课时卡关掉").contains("moduleDisable"))
        #expect(AssistantCapabilityMatcher.candidates(for: "turn off the class pass").contains("moduleDisable"))
        // 四语半边（App 自己的四语界面名）：补词前一律 outOfScope。
        for sentence in ["comment enregistrer une carte de séances", "wo finde ich die Mehrfachkarte",
                         "cómo registro un bono de sesiones", "onde está o cartão de sessões"] {
            #expect(AssistantRouterRules.hasDomainWord(sentence), "「\(sentence)」里一个域内词都没有")
            #expect(AssistantRouterRules.decide(utterance: sentence) == .verb(.teach),
                    "「\(sentence)」没落问路")
        }
        #expect(AssistantCapabilityMatcher.candidates(for: "désactiver la carte de séances").contains("moduleDisable"))
        #expect(AssistantCapabilityMatcher.candidates(for: "activa el bono de sesiones") == ["moduleEnable"])
    }

    /// ⛔ 收词没有放宽到裸「课时」「节课」/ séance / Sitzung / sesiones / sessões，英文词组按词边界认
    /// （同 `bareCycleStaysOut` 的形状）—— 这八句补词前后零模型实测都是 outOfScope。
    @Test("B068 的收词没有放宽：裸「课时」「节课」、class passed、first class passengers、四语裸「场次」仍在域外")
    func classPassNeighboursStayOut() {
        for sentence in ["上课时迟到了怎么办", "这节课讲得怎么样",
                         "my class passed the exam", "how many first class passengers fit on a plane",
                         "j'ai une séance de sport demain", "ich habe heute eine Sitzung",
                         "tengo sesiones de terapia", "tenho sessões de fisioterapia"] {
            #expect(!AssistantRouterRules.hasDomainWord(sentence), "「\(sentence)」被放进了域内")
            #expect(AssistantRouterRules.decide(utterance: sentence) == .outOfScope,
                    "「\(sentence)」没被拦在域外")
        }
    }

    /// ⭐⭐ **B068 第二稿：开关句的模块那一格由代码钉成 `storedValue`**（`AssistantDeltaSchema.codePriors` 的
    /// moduleEnable / moduleDisable 支，碑在那里）。病例是本机 AFM 3（宿主 Core Advanced 档）`trace` 带模型实跑：
    /// 第一稿接通开关之后，模型在 18 句开关句上只挑对 2 次（下面每句右边那个就是它当时给的键 ——
    /// `docs/validation/release-followup-2026-10-11/assistant-fixes-r2/ai/b068-switch/*.r1m.txt`）。
    /// ⛔ 不吃模型：直接把模型给错的值注入 raw，钉「代码改得回来」这一半。
    @Test("B068 第二稿：点名课时卡的开关句，模块那一格改回 storedValue（不管模型给了哪个键）", arguments: [
        ("打开课时卡", "moduleEnable", "expenseClaims"), ("关掉课时卡", "moduleDisable", "tallyCounter"),
        ("把课时卡关掉", "moduleDisable", "tallyCounter"), ("开启课时卡", "moduleEnable", "expenseClaims"),
        ("关闭课时卡", "moduleDisable", "tallyCounter"),
        ("turn on class pass", "moduleEnable", "subscriptionOverview"),
        ("turn on the class pass", "moduleEnable", "expenseClaims"),
        ("turn off class pass", "moduleDisable", "expenseClaims"),
        ("turn off the class pass", "moduleDisable", "expenseClaims"),
        ("activer la carte de séances", "moduleEnable", "relationsLedger"),
        ("active la carte de séances", "moduleEnable", "tallyCounter"),
        ("désactive la carte de séances", "moduleDisable", "relationsLedger"),
        ("activa el bono de sesiones", "moduleEnable", "relationsLedger"),
        ("desactiva el bono de sesiones", "moduleDisable", "subscriptionOverview"),
        ("aktiviere die Mehrfachkarte", "moduleEnable", "storedValue"),
        ("deaktiviere die Mehrfachkarte", "moduleDisable", "subscriptionOverview"),
        ("ativa o cartão de sessões", "moduleEnable", "storedValue"),
        ("desativa o cartão de sessões", "moduleDisable", "subscriptionOverview"),
    ])
    func classPassSwitchPinsStoredValue(_ sentence: String, _ capability: String, _ modelPick: String) {
        let out = AssistantDeltaSchema.codePriors(["moduleKey": modelPick], utterance: sentence,
                                                  capability: capability, vocabulary: [:])
        #expect(out["moduleKey"] == "storedValue")
        // 只动模块那一格：别的格原样（这一支没有别的格，钉的是「没有多填」）。
        #expect(out.keys.sorted() == ["moduleKey"])
    }

    /// ⛔ 锚词只认课时卡：别的模块照旧信模型、别的能力一格不动、「my class passed」不算点名。
    @Test("B068 第二稿：锚词射程只有课时卡（别的模块 / 别的能力 / 撞词句一格不动）")
    func classPassAnchorStaysNarrow() {
        let untouched: [(String, String, String)] = [
            ("打开 AA 计算器", "moduleEnable", "aaSplit"),
            ("把次数统计关掉", "moduleDisable", "tallyCounter"),
            ("turn on gift cards", "moduleEnable", "storedValue"),
            ("turn off the expense claims", "moduleDisable", "expenseClaims"),
            ("my class passed the exam, turn on the counter", "moduleEnable", "tallyCounter"),
        ]
        for (sentence, capability, pick) in untouched {
            let out = AssistantDeltaSchema.codePriors(["moduleKey": pick], utterance: sentence,
                                                      capability: capability, vocabulary: [:])
            if out["moduleKey"] != pick {
                Issue.record("「\(sentence)」：模块那一格被改成了 \(out["moduleKey"] ?? "nil")（应保留模型的 \(pick)）")
            }
        }
        // 别的能力：句子里点了课时卡也不往别的能力里塞 moduleKey。
        let other = AssistantDeltaSchema.codePriors(["budgetAmount": "300"], utterance: "课时卡预算设成 300",
                                                    capability: "budgetSet", vocabulary: [:])
        #expect(other["moduleKey"] == nil)
        #expect(AssistantDeltaSchema.classPassModulePrior("my class passed the exam") == nil)
        #expect(AssistantDeltaSchema.classPassModulePrior("how many first class passengers fit on a plane") == nil)
    }

    /// 锚词表与域内表是同一批名字、两个问题 —— 这里钉着「锚词表里每个名字也开得了域闸」，两边不许漂。
    @Test("B068 第二稿：模块锚词表的每个名字都开得了域闸")
    func classPassAnchorNamesAreInTheDomainGate() {
        #expect(AssistantDeltaSchema.classPassModuleNames.count == 17)
        for name in AssistantDeltaSchema.classPassModuleNames {
            #expect(AssistantRouterRules.hasDomainWord(name), "「\(name)」在锚词表里却开不了域闸")
            #expect(AssistantDeltaSchema.classPassModulePrior(name) == "storedValue", "「\(name)」读不回 storedValue")
        }
    }

    /// ⭐ **§7-工程-20**：残余闸不认英文序数后缀 —— 「the 5th」被判成一句新话。
    @Test("§7-工程-20：序数后缀不再让残余闸判成新话题")
    func ordinalSuffixesAreNotResidue() {
        // 六语的序数写法：剪掉值之后不该剩下内容。
        for (text, value) in [("the 5th", "5"), ("the 3rd", "3"), ("the 1st", "1"),
                              ("the 22nd", "22"), ("le 5", "5"), ("am 5.", "5"),
                              ("el 5º", "5")] {
            #expect(!AssistantThreadRules.hasContentBeyondTokens(text, removing: [value]),
                    "「\(text)」被判成还有别的内容")
        }
        // ⚠️ 带字段名的答法（「o dia 5」/「le jour 5」）走的是**另一条**闸
        //    （`hasAmendShape`，字段标记在场即算跟进）—— ⛔ 别指望残余闸接住它们，
        //    那会逼着把「dia / jour / tag」这类名词加进 fillerWords（名词一个不收）。
        for text in ["o dia 5", "le jour 5", "der tag 5", "el día 5"] {
            #expect(AssistantThreadRules.isFollowUpShape(text, value: "5"),
                    "「\(text)」没被认成跟进")
        }
    }

    /// ⭐⭐ **「裸整数 + 档位动词」在六种语言下一律落域外 —— 这是设计，不是四语的洞。**
    ///
    /// 这条测试存在的唯一理由是**支撑一个产品裁定**：R-Q 的评测台上 fr/es/pt 各有
    /// 一条域内句被误拒（`*-log-claim`：「j'ai avancé 80 pour le bureau」），
    /// 而派工给的过线判据是「域内误拒 0」。解锁那三门语言的理由是
    /// **同样形状的英文句子被拒得一模一样** —— 也就是说那一格量到的不是
    /// 「四语半边缺了什么」，而是两条刻意的设计交汇处：
    ///   ① `hasAmountShape`：**裸整数不算钱**（碑在 `currencyMarkers`）——
    ///      收了它，「3 加 5 等于几」会一起进域内；
    ///   ② 档位动词（avancé / adelanté / adiantei / fronted）**不满足域内表的收词标准**
    ///      （「le projet a avancé」「I fronted the argument」都与账本无关）。
    /// ⛔ 谁哪天想「顺手把这三个词加进域内表」，先让这条测试红给他看代价。
    @Test("裸整数 + 档位动词：六语一律落域外（⛔ 不是四语的洞）")
    func bareIntegerKindVerbIsLanguageNeutral() {
        for sentence in ["fronted 80 for the office",          // en —— 英文半边同样被拒
                         "j'ai avancé 80 pour le bureau",      // fr
                         "adelanté 80 para la oficina",        // es
                         "adiantei 80 para o escritório"] {    // pt
            #expect(!AssistantRouterRules.hasDomainWord(sentence), "「\(sentence)」")
            #expect(!AssistantRouterRules.hasAmountShape(sentence), "「\(sentence)」")
        }
        // ⭐ 反向对照：同一句话**带上一个钱的说法**就进域内（六语一致）。
        for sentence in ["fronted 80 pounds for the office",
                         "j'ai avancé 80 euros pour le bureau",
                         "80 Euro fürs Büro ausgelegt",
                         "adelanté 80 euros para la oficina",
                         "adiantei 80 euros para o escritório"] {
            #expect(AssistantRouterRules.hasAmountShape(sentence), "「\(sentence)」")
        }
    }

    /// ⭐ 字母型钱记号的**词边界**（R-Q 补）：`Europa` 里的 `euro` / `liquid` 里的 `quid`
    /// 不许开域内闸，而 `80 Euro` / `3 quid` 照旧算钱。
    /// ⭐ AW3 ⑳（AW4-F03）：同形那两句另断**整道闸**落域外（短句形状自己就能开闸，只断 `hasAmountShape` 看不见它）。
    @Test("字母型钱记号要过词边界（Europa 里的 euro 不算钱；整道闸落域外）")
    func currencyMarkersNeedWordBoundary() {
        #expect(!AssistantRouterRules.hasAmountShape("wie viele Länder hat Europa 2024"))
        #expect(!AssistantRouterRules.hasAmountShape("3 liquid ounces of water"))
        #expect(AssistantRouterRules.decideWithEvidence(utterance: "wie viele Länder hat Europa 2024").route == .outOfScope)
        #expect(AssistantRouterRules.decideWithEvidence(utterance: "3 liquid ounces of water").route == .outOfScope)
        #expect(AssistantRouterRules.hasAmountShape("80 Euro fürs Büro"))
        #expect(AssistantRouterRules.hasAmountShape("3 quid for a coffee"))
        // 符号照旧按子串（要词边界会把 `32$` / `£20` 整条否掉）。
        #expect(AssistantRouterRules.hasAmountShape("Pret £6.20"))
        #expect(AssistantRouterRules.hasAmountShape("32$"))
    }

    /// ⭐⭐ **修法刻意不是把 `th` 加进 `fillerWords`** —— 那张表是全局剪刀。
    /// 这条钉住「一句真正的新话仍然被判成新话题」（本文件的失败方向）。
    @Test("§7-工程-20 的修法没有把残余闸整体放松")
    func residueGateStaysStrict() {
        #expect(AssistantThreadRules.hasContentBeyondTokens("starbucks 32", removing: ["32"]))
        #expect(AssistantThreadRules.hasContentBeyondTokens("the north shop 32", removing: ["32"]))
        // `th` 没有变成一个全局 filler：`month` 不许被剪成 `mon`。
        #expect(!AssistantThreadRules.fillerWords
            .map(AssistantRouterRules.normalize).contains("th"))
        // 序数变体只对**纯数字** token 生成。
        #expect(AssistantThreadRules.ordinalVariants(of: "餐饮").isEmpty)
        #expect(AssistantThreadRules.ordinalVariants(of: "5").contains("5th"))
    }
}

// MARK: - 4. 波 1 八条能力的门面句（2026-09-01 收尾修）

/// ⭐⭐ **这一族测的是「一句话要过三张表」的第一张**：域闸。
///
/// 波 1 那一批交付了八条能力，却**没有给自己写一条门面句测试** ——
/// 仓里现成的读者只有 `walletReceiptAndApproxFrontDoorIsInDomain`（第 8 次复发那条），
/// 而同一个洞在波 1 上又开了两个：
///   · `settingsRead` 的「无话题词」那一档（六语门面句 13 条标记全部 `outOfScope`）；
///   · `reviewSeenReset` 的**英文半边**（中文有「回顾」、四语有各自的词，英文一个都没有）。
/// 两个都是本机实跑（零模型）打出来的，⛔ 不是纸面推理。
///
/// ⚠️ 判据要**两层一起断**：域闸放行只是第一层，门后还得有一票先验 ——
/// 「查一下设置」在只补域闸时会被 `.query` 的「查一下」(3) 抢走
/// （§7-工程-19 那段碑的原话：「域闸放行之后还得有一票先验」）。
struct WaveOneFrontDoorTests {

    /// 八条能力各自的门面句：**六语**都要进域内，且都不许落 `outOfScope`。
    @Test("波 1 八条能力的门面句在六语上零误判域外")
    func waveOneFrontDoorsAreInDomain() {
        let frontDoors: [String] = [
            // B1-02 读设置 —— 带话题词那一半
            "我预算多少", "币种是什么", "what is my budget", "what's my main currency",
            "quel est mon budget", "wie hoch ist mein budget",
            "cuál es mi presupuesto", "qual é o meu orçamento",
            // B1-02 读设置 —— **无话题词**那一半（本轮补的洞）
            "我的设置是什么", "查一下设置", "看一下设置", "看看设置", "设的是多少",
            "现在设的是多少", "what are my settings", "show me my settings",
            "quels sont mes réglages", "wie sind meine einstellungen",
            "cuáles son mis ajustes", "quais são as minhas definições",
            // B1-03 你能做什么
            "你能做什么", "what can you do", "que pouvez-vous faire",
            "was kannst du", "qué puedes hacer", "o que você pode fazer",
            // B1-07 流水读
            "你刚才都替我改了什么", "what did you change", "qu'avez-vous changé",
            "was hast du geändert", "qué has cambiado", "o que você mudou",
            // B1-06 回顾 AI 短评一对
            "回顾里别写 AI 短评了", "关掉短评", "turn off the ai remark",
            "plus de mot de fin", "ohne schlusswort",
            "quita la nota final", "tira a nota final", "não escreva a nota final",
            // B1-08 再弹一次回顾（英文半边是本轮补的洞）
            "把八月的回顾再弹一次", "show me the review again", "mark the review as unread",
            "bring back the monthly review", "unread review",
            "revoir la rétrospective", "rückblick nochmal zeigen",
            "volver a ver el resumen", "rever a retrospetiva",
            // B1-09 恢复官方快捷指令链接
            // ⚠️ fr 那句写全「du raccourci」：`raccourci` 才是域内词，
            //    裸的「lien officiel」在这个 App 的法语界面上不是任何东西的名字。
            "把快捷指令链接恢复成官方的", "restore the official shortcut link",
            "rétablir le lien officiel du raccourci",
            "offiziellen kurzbefehl-link wiederherstellen",
            "restaurar el atajo oficial", "restaurar o atalho oficial",
            // B1-10 清诊断
            "把诊断记录清了", "clear the diagnostics", "effacer les diagnostics",
            "diagnose löschen", "borrar el diagnóstico", "limpar o diagnóstico",
        ]
        for sentence in frontDoors {
            #expect(AssistantRouterRules.hasDomainWord(sentence),
                    "这句话里一个域内词都没有")
            #expect(AssistantRouterRules.decide(utterance: sentence) != .outOfScope,
                    "这句话被判成了域外")
        }
    }

    /// ⭐ **第二层**：域闸放行之后那一票先验。⛔ 只补域闸修不好这两族 ——
    /// 「查一下设置」会被 `.query` 的「查一下」(3) 抢走，
    /// 「币种是什么」会被 `.teach` 的「是什么」**命中即定案**抢走。
    @Test("读设置那一族：动词落 configure，能力收成 settingsRead 一条")
    func settingsReadLandsOnConfigureAndReadsOnly() {
        let allKeys = CapabilityKey.allCases.map(\.rawValue)
        for sentence in ["我预算多少", "币种是什么", "主币种是什么", "语言是什么",
                         "我的设置是什么", "查一下设置", "看一下设置", "看看设置",
                         "设的是多少", "现在设的是多少", "预算现在是多少",
                         "what is my budget", "what are my settings", "show me my settings",
                         "quels sont mes réglages", "wie sind meine einstellungen",
                         "cuáles son mis ajustes", "quais são as minhas definições"] {
            #expect(AssistantRouterRules.decide(utterance: sentence) == .verb(.configure),
                    "这句问设置的话没落在配动词上")
            #expect(AssistantCapabilityMatcher.options(for: sentence, allKeys: allKeys)
                        == [AssistantCapabilityMatcher.readKey],
                    "读优先没把候选收成 settingsRead 一条")
        }
    }

    /// ⛔ **收词标准一寸没放松**：裸的「设置」/`settings`/`review` 一个都没进域内表。
    /// ⚠️ `it set to` 那一对刻意也没进（「is it set to rain tomorrow」正含着它）——
    /// 那两句是**回指句**，本来就该走 `AssistantThread` 的跟进面。
    @Test("波 1 收尾修的收词没有放宽到裸「设置」/ settings / review")
    func waveOneDomainWordsStayNarrow() {
        for sentence in ["帮我设置一个闹钟", "设置一下手机字体", "把电视设置成静音",
                         "change the settings on my camera", "is it set to rain tomorrow",
                         "did you see the review of that restaurant",
                         "my code review is at 3pm", "leave a review on the app store"] {
            #expect(!AssistantRouterRules.hasDomainWord(sentence),
                    "这句话被放进了域内")
        }
    }
}
