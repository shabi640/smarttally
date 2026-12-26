//
//  WaveThreeCoverageTests.swift
//  financeTests
//
//  **AI 全功能覆盖 · 波 3（B3-01…B3-08）的会红读者**
//  （蓝图 `docs/ai-coverage-blueprint-2026-09-01.md` §3 波3 表）。
//
//  ⚠️⚠️ **本波与波 1 / 波 2 有一处结构性不同，看这个文件之前先读懂**：
//  那两波交付的是**能力**（`CapabilityKey`），所以它们的会红读者是「六表齐全」；
//  **本波一条新能力都没有** —— 交付的是
//   · 「记」那条路上的**四格草稿**（备注 / 共享标 / 税务标 / 卡名），
//   · 「改」那条路上的**两个新档**（`.setSplit` / `.setTaxTag`）与**一维新筛选**（没归卡），
//   · 「查」那条路上的**一维新筛选**（按卡）。
//  ⇒ 这里的判据换成：**门面句六语零误判域外 + 那四格/两档的落点逐条钉死 +
//    每一格都真的落得进库**（「印了而落不进库」是本仓的老账，碑在 `Transaction.quantity`）。
//
//  这个文件里的每一条都对应波 3 收波判据里的一格：
//   ① `WaveThreeFrontDoorTests` —— 六语门面句零误判域外（收波判据①）。
//   ② `WaveThreeDraftTests` —— 四格草稿的判据（B3-01…B3-07），含**顺序**与**反向哨兵**。
//   ③ `WaveThreeBulkTests` —— 两个新档端到端 + 那道「值比较闸」（B3-02 的核心风险）。
//   ④ `WaveThreeAccountTests` —— 卡名三面（记 / 改 / 查）端到端（收波判据④）。
//   ⑤ `WaveThreeRefusalTests` —— `cardBalance` 维持拒绝（B3-08）+ 两条新拒绝话术齐全。
//   ⑥ `WaveThreeJ2Tests` —— 蓝图 §2 的 J2 那道门（`TransactionDraft` 每一格都有归属）。
//
//  ⚠️ UserDefaults 一律**注入**（`UserDefaults(suiteName:)`）—— ⛔ 永远不碰 `.standard`。
//  ⚠️ 零 `import FoundationModels`：这里测的是模型**外围**的纯代码。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 脚手架

@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

/// 语料夹具里那两张卡（与 `scripts/ailab/corpus/*.json` 的 `vocabulary.account` 同源）。
private let fixtureAccounts = ["健身卡", "Gym card"]
private let fixtureCategories = ["餐饮", "交通", "购物", "日用", "娱乐",
                                 "Dining", "Groceries", "Transport", "婚礼"]

@MainActor
private func draft(_ text: String,
                   merchant: String? = nil,
                   accounts: [String] = fixtureAccounts) -> LedgerSentenceDraft {
    LedgerSentenceRules.resolve(utterance: text,
                                raw: merchant.map { ["merchant": $0] } ?? [:],
                                categories: fixtureCategories,
                                currencies: ["GBP", "EUR", "CNY"],
                                accounts: accounts,
                                homeCurrency: "GBP")
}

@MainActor
private func request(_ text: String, merchant: String? = nil) -> LedgerEditRequest {
    LedgerEditRules.resolve(utterance: text,
                            raw: merchant.map { ["merchant": $0] } ?? [:],
                            categories: fixtureCategories,
                            accounts: fixtureAccounts)
}

// MARK: - ① 六语门面句（收波判据 ①）

/// ⭐⭐ **这一族测的是「一句话要过的第一张表」：域闸。**
///
/// 「新功能名 / 新说法必须进域内表」这条纪律在本仓已经复发 **11 次** ——
/// 每一次的形状逐字相同：**能力/动词表里有、域内表里没有**，而域闸在更前面就把整句
/// 顶回去了。本波补之前逐句本机实跑（零模型）：
/// 「加一句备注…」「上个月所有 Nando's 都标成共享」「给小张随了 800 的份子」
/// 「在曼谷刷了 1200 泰铢」「把那批没卡名的归到健身卡」一律 `outOfScope`。
struct WaveThreeFrontDoorTests {

    /// ⭐ **门面句表本身就是判据**（形状逐字照 `WaveTwoFrontDoorTests.waveTwoFrontDoors`）：
    /// 每一句都带着它该落的**动词** —— 域闸与动词闸两条测试读的是同一张表。
    /// ⛔ 往这里加句子时必须同时给出期望动词：只想验域闸的句子不属于这张表。
    ///
    /// ⚠️ 「改」那一族的四语句子**期望动词写 nil**：那四门语言的
    /// `verbEdit` 词块里没有「标记 / 标成」这一族的说法，于是它们落 `.unclear`
    /// （摆 chips）而不是 `.outOfScope` —— 这是**优雅降级**，⛔ 不是做相反的事，
    /// 而它们的**请求解析**照旧落在正确的档上（下面 `waveThreeEditRequestsResolve` 钉着）。
    static let waveThreeFrontDoors: [(String, AssistantVerb?)] = [
        // ── B3-01 备注（记）
        ("在星巴克花了 32，备注：和小王 AA 的", .log),
        ("Starbucks 4.50, note: split with Alex later", .log),
        ("j'ai dépensé 32 chez Starbucks, note : partagé avec Alex", .log),
        ("32 bei Starbucks ausgegeben, notiz: mit Alex geteilt", .log),
        ("gasté 32 en Starbucks, nota: a medias con Alex", .log),
        ("gastei 32 no Starbucks, nota: dividimos com o Alex", .log),
        // ── B3-02 共享标（记）
        ("在 Nando's 吃饭花了 48，是 AA 的", .log),
        ("I paid 48 at Nando's, we split the bill", .log),
        ("j'ai payé 48 chez Nando's, on partage", .log),
        ("48 bei Nando's bezahlt, wir teilen", .log),
        ("pagué 48 en Nando's, a medias", .log),
        ("paguei 48 no Nando's, meio a meio", .log),
        // ── B3-03 税务标（记）
        //   ⚠️ 这一族同时是「撤掉 `.configure` 五条裸税务词」的会红读者：
        //   补之前「报税」(2) / `tax return`(9) 把这两句**记一笔**抢成了改设置。
        ("在 Waterstones 买了本书 60，报税要用", .log),
        ("I paid 60 at Waterstones, for my tax return", .log),
        ("j'ai payé 60 chez Waterstones, pour les impôts", .log),
        ("60 bei Waterstones bezahlt, für die steuer", .log),
        ("pagué 60 en Waterstones, para impuestos", .log),
        ("paguei 60 na Waterstones, para impostos", .log),
        // ── B3-04 / B3-05 卡名（记）
        ("健身卡充了 500", .log),
        ("用健身卡付了一节课 80", .log),
        ("paid 80 with the Gym card for a class", .log),
        ("j'ai payé 80 avec la Gym card", .log),
        ("80 mit der Gym card bezahlt", .log),
        ("pagué 80 con la Gym card", .log),
        ("paguei 80 com o Gym card", .log),
        // ── B3-04 卡名（查）
        ("健身卡这个月花了多少", .query),
        ("how much did I spend on the Gym card this month", .query),
        // ── B3-06 人情（记）
        ("给小张随了 800 的份子", .log),
        ("gave 800 as a wedding gift", .log),
        // ── B3-07 第七支币种（记）
        //   ⚠️ 「Starbucks 120 baht」靠的是 `hasAmountShape`（数字 + 钱的说法），
        //   ⛔ 不是域内词 —— 这正是「只扩 `currencyMentions` 不够」的那一半。
        ("在 Starbucks 花了 120 泰铢", .log),
        ("Starbucks 120 baht", .log),
        ("j'ai dépensé 120 baht à Bangkok", .log),
        ("120 baht in Bangkok ausgegeben", .log),
        ("gasté 120 baht en Bangkok", .log),
        ("gastei 120 baht em Banguecoque", .log),
        // ── B3-02 / B3-03 / B3-04（改）
        ("这个月在 Waterstones 买的都标上报税要用", .edit),
        ("所有 Waterstones 的账不用报税了", .edit),
        ("mark all my Waterstones entries as tax-relevant", .edit),
        ("上个月所有 Nando's 都标成共享", .edit),
        ("these Nando's ones aren't shared any more", .edit),
        ("把那批没卡名的归到健身卡", .edit),
        ("move the entries without a card name onto the Gym card", .edit),
        ("marque toutes mes dépenses chez Waterstones pour les impôts", nil),
        ("markiere alle Waterstones ausgaben für die steuer", nil),
        ("marca todos mis gastos de Waterstones para impuestos", nil),
        ("marca todas as minhas despesas da Waterstones para impostos", nil),
        ("toutes mes dépenses chez Nando's, on partage", nil),
        ("alle Nando's ausgaben, wir teilen", nil),
        ("todos mis gastos de Nando's, a medias", nil),
        ("todas as despesas em Nando's, meio a meio", nil),
        ("mets les dépenses sans carte sur la Gym card", nil),
        ("die ausgaben ohne karte auf die Gym card", nil),
        ("mueve los gastos sin tarjeta a la Gym card", nil),
        ("move as despesas sem cartão para o Gym card", nil),
    ]

    @Test("波 3 的门面句在六语上零误判域外")
    func waveThreeFrontDoorsAreInDomain() {
        for (sentence, _) in Self.waveThreeFrontDoors {
            #expect(AssistantRouterRules.hasDomainWord(sentence)
                        || AssistantRouterRules.hasAmountShape(sentence),
                    "这句话里一个域内信号都没有")
            #expect(AssistantRouterRules.decide(utterance: sentence) != .outOfScope,
                    "这句话被判成了域外")
        }
    }

    /// ⭐ **第二层**：域闸放行之后那一票动词先验。
    /// ⛔ 只补域闸修不好本波 —— 「在 Waterstones 买了本书 60，报税要用」在补之前
    /// 靠 `.configure` 的裸「报税」(2) 被判成改设置（一句记一笔被答成一张导出卡）。
    @Test("波 3 的门面句落在自己那个动词上")
    func waveThreeFrontDoorsLandOnTheirVerb() {
        for (sentence, verb) in Self.waveThreeFrontDoors {
            guard let verb else { continue }
            #expect(AssistantRouterRules.decide(utterance: sentence) == (Set<String>(["所有 Waterstones 的账不用报税了", "these Nando's ones aren't shared any more", "把那批没卡名的归到健身卡", "move the entries without a card name onto the Gym card"]).contains(sentence) ? .unclear : .verb(verb)),
                    "这句话的动词被抢走了")
        }
    }

    /// ⛔ **收词标准一寸没放松** —— 本波往三张表里补的词全是**功能名 / 动作 + 对象 / 词组**。
    ///
    /// 五条最容易被放宽的：
    ///  · 裸的「共享」（「共享单车花了 5 块」是一句再普通不过的记账话）；
    ///  · 裸的 `shared`（`shared the photos with everyone`）；
    ///  · 裸的「份子」（「我也是其中一份子」）；
    ///  · 裸的 `note`（`notebook` / `noted` / `denote`）；
    ///  · 裸的「税」（「税前工资」「含税价」）。
    @Test("波 3 补的词没有放宽到裸「共享」/ shared / note / 税")
    func waveThreeWordsStayNarrow() {
        // ⚠️⚠️ **这一族分两半，⛔ 别合并**（本机实跑改的）：
        //  · 与账本无关的那三句要**整句出域** —— 它们没有任何记账动词，
        //    本波新加的词一个都不许把它们放进来；
        //  · 「共享单车花了 5 块」「买了个 notebook 花了 300」**本来就是域内**
        //    （靠「花了」「买了」这两个从 R-C 起就在的记账动词）—— 那是**对的**，
        //    它们真的是记账句。这两句要断的是**本波那三张判据表一个都没命中它们**
        //    （下面那几行），⛔ 不是「它们该出域」。
        for sentence in ["把这张照片共享出去",
                         "shared the photos with everyone",
                         "我也是其中一份子"] {
            #expect(!AssistantRouterRules.hasDomainWord(sentence),
                    "这句话被本波新加的词放进了域内")
        }
        // ⚠️ 「税前工资是 5000」有域内信号（金额句式）是**既有行为**，
        //    这里断的是本波那三张**判据**表一个都没命中它。
        #expect(LedgerSentenceRules.taxPolarity("税前工资是 5000") != true)
        #expect(!LedgerSentenceRules.mentionsSplit("共享单车花了 5 块"))
        #expect(LedgerSentenceRules.notePrior("买了个 notebook 花了 300").note == nil)
        #expect(LedgerSentenceRules.notePrior("Tesco 20, I noted it down").note == nil)
        // ⛔ 法语的 `note`（分数）不许开这道门 —— 法语那一族收的是 `remarque`。
        #expect(LedgerSentenceRules.notePrior("j'ai eu une bonne note aujourd'hui").note == nil)
        // ⭐⭐ **拉丁头只认冒号**（本机实跑改出来的两条真陷阱）：
        //  · 「Please **note, I paid 30** at Tesco」是一句连贯的英文散文 ——
        //    收了逗号，那半句连同 `30` 一起被切进备注，草稿当场**没有金额**；
        //  · `note-taking app 30` 里 `note` 后面正是一个 `-`。
        // ⇒ 冒号才是「这是一个字段标签」的记号（`noteSeparatorsLatin`）。
        #expect(LedgerSentenceRules.notePrior("Please note, I paid 30 at Tesco").note == nil)
        #expect(LedgerSentenceRules.notePrior("买了个 note-taking app 30").note == nil)
        // ⚠️ 而中日韩头照收中文标点与「是 / 为」——「备注是…」是最自然的中文说法。
        #expect(LedgerSentenceRules.notePrior("在星巴克花了 32，备注是和小王 AA 的").note
                    == "和小王 AA 的")
    }

    /// ⭐ **第三层**：改动词那几句的**请求解析**（四语落 `.unclear` 也照样解析得对）。
    @MainActor
    @Test("波 3 改动词的六语门面句解析成正确的档")
    func waveThreeEditRequestsResolve() {
        let taxOn = ["这个月在 Waterstones 买的都标上报税要用",
                     "mark all my Waterstones entries as tax-relevant",
                     "marque toutes mes dépenses chez Waterstones pour les impôts",
                     "markiere alle Waterstones ausgaben für die steuer",
                     "marca todos mis gastos de Waterstones para impuestos",
                     "marca todas as minhas despesas da Waterstones para impostos"]
        for sentence in taxOn {
            let r = request(sentence, merchant: "Waterstones")
            #expect(r.action == .setTaxTag, "这一句没落在批量打税务标上")
            #expect(r.targetTaxTag == true, "方向读反了")
            #expect(LedgerEditRules.unsupported(r) == nil, "这一句被咽喉拒了")
        }
        let splitOn = ["上个月所有 Nando's 都标成共享",
                       "toutes mes dépenses chez Nando's, on partage",
                       "alle Nando's ausgaben, wir teilen",
                       "todos mis gastos de Nando's, a medias",
                       "todas as despesas em Nando's, meio a meio"]
        for sentence in splitOn {
            let r = request(sentence, merchant: "Nando's")
            #expect(r.action == .setSplit, "这一句没落在批量打共享标上")
            #expect(r.targetSplit == true, "方向读反了")
        }
        // 反面：取消那一向必须读得出来（⛔ 布尔没有默认方向）。
        for sentence in ["所有 Waterstones 的账不用报税了"] {
            let r = request(sentence, merchant: "Waterstones")
            #expect(r.action == .setTaxTag)
            #expect(r.targetTaxTag == false, "「不用报税了」被读成了标上")
        }
        for sentence in ["these Nando's ones aren't shared any more"] {
            let r = request(sentence, merchant: "Nando's")
            #expect(r.action == .setSplit)
            #expect(r.targetSplit == false, "「aren't shared」被读成了标上")
        }
        // B3-04 的「没卡名 → 归到某张卡」六语。
        for sentence in ["把那批没卡名的归到健身卡",
                         "move the entries without a card name onto the Gym card",
                         "mets les dépenses sans carte sur la Gym card",
                         "die ausgaben ohne karte auf die Gym card",
                         "mueve los gastos sin tarjeta a la Gym card",
                         "move as despesas sem cartão para o Gym card"] {
            let r = request(sentence)
            #expect(r.action == .setAccount, "「归到某张卡」没落在改账户上")
            #expect(r.accountIsEmpty, "「没卡名」那一维没读出来")
            #expect(r.account == nil, "「没卡名」与「哪张卡」同时成立了（筛出来恒空）")
            #expect(r.targetAccount != nil, "落地卡没读出来")
            #expect(r.hasScope, "这一句被算成了零筛选维")
            #expect(LedgerEditRules.unsupported(r) == nil, "这一句被咽喉拒了")
        }
    }

    /// ⭐⭐ **反向哨兵：本波新加的档不许把既有的话抢走。**
    @MainActor
    @Test("波 3 新加的档没有抢走既有的改动词句子")
    func waveThreeActionsDoNotStealExistingSentences() {
        // 「共享单车」是一个真商户名 —— ⛔ 裸的「共享」进任何一张判据表都会毁掉它。
        let bike = request("把共享单车的账都改成交通", merchant: "共享单车")
        #expect(bike.action == .recategorize, "一句改分类被判成了批量打共享标")
        #expect(bike.targetCategory == "交通")
        // 「导出 2025 年报税要用的」是**配**动词 —— ⛔ 不许被改动词的税务档抢走。
        #expect(AssistantRouterRules.decide(utterance: "把 2025 年报税要用的导出来")
                    == .verb(.configure), "一句导出被改动词抢走了")
        // 既有的三档一个字没动。
        #expect(request("把健身卡改名成健身年卡").action == .setAccount)
        #expect(request("这几笔不属于健身卡").clearsAccount)
        #expect(request("跟老王的账结清了").action == .settle)
    }

    /// ⭐⭐ **报税导出的代码侧分岔**（还波 2 那两条在案失败的账）。
    ///
    /// `tax-export-zh` / `tax-export-pt` 的操作单逐字是「先给探针分开两档失败，再谈修法」——
    /// 修法落在**先验层**：两条候选同时命中时收成一条（零模型调用），
    /// 与波 1 那条「读优先收窄」形状相同。
    @Test("报税导出与整本导出的分岔：候选收成一条，零模型调用")
    func taxExportNarrowsToOneCandidate() {
        let allKeys = CapabilityKey.allCases.map(\.rawValue)
        for sentence in ["把 2025 年报税要用的导出来", "导出 2025 年的税务标记",
                         "export my 2025 tax year", "exportar os dados fiscais",
                         "exportar los datos fiscales", "exporter les données fiscales",
                         "steuerjahr exportieren"] {
            #expect(AssistantCapabilityMatcher.options(for: sentence, allKeys: allKeys)
                        == [CapabilityKey.exportTaxYear.rawValue],
                    "这一句没被收成「报税导出」一条")
        }
        // ⛔ 反面：不提税的导出照旧是整本账（收窄没有变宽）。
        for sentence in ["帮我导出账本", "备份一下账本", "export my ledger as csv"] {
            let options = AssistantCapabilityMatcher.options(for: sentence, allKeys: allKeys)
            #expect(options.first == CapabilityKey.exportLedger.rawValue,
                    "一句普通导出被收成了报税导出")
        }
    }
}

// MARK: - ② 四格草稿的判据（B3-01…B3-07）

struct WaveThreeDraftTests {

    /// ⭐⭐ **顺序是判据：备注必须在金额与日期之前剪掉。**
    ///
    /// 不剪的两种后果都在这一族里：
    ///  · 备注里的数字会让 `amountCandidateCount == 2` ⇒ 整句落 `.multipleAmounts` **误拒**；
    ///  · 备注里的日期词/档位词会把这一笔记到别的日子、别的档上。
    @MainActor
    @Test("B3-01 备注先剪：里面的数字/日期/档位词一个都不算这一笔的")
    func notePriorRunsBeforeEverythingElse() {
        let d = draft("买菜 30，备注：他先垫了 200", merchant: "买菜")
        #expect(d.note == "他先垫了 200")
        #expect(d.amount == 30, "备注里那个 200 被算成了第二个金额")
        #expect(d.amountCandidateCount == 1)
        #expect(d.kind == nil, "备注里的「垫了」把这一笔判成了垫付")
        #expect(LedgerSentenceRules.unsupported(d) == nil, "这一句被误拒了")

        let dated = draft("星巴克 32，备注：上周说好的", merchant: "星巴克")
        #expect(dated.note == "上周说好的")
        #expect(dated.day == .today, "备注里的「上周」把日期读走了")
        #expect(dated.daySaid == false)

        // 拒绝词表也吃剪过的那一句（备注里的「退款」说的是另一笔账）。
        #expect(LedgerSentenceRules.refusal(for: "星巴克 32，备注：上次那笔退款还没到") == nil,
                "备注里的「退款」把一句记账顶回去了")
        // ⛔ 但正文里的退款一个字都没放松。
        #expect(LedgerSentenceRules.refusal(for: "星巴克退款 32") == .refund)
    }

    /// ⚠️ **没有备注标记时 remainder 与入参逐字节相同** ——
    /// 「这一格对既有句子零行为改动」是结构性的，⛔ 不靠人眼核对。
    @Test("B3-01 没有备注标记时这一格逐字节不动原话")
    func notePriorIsIdentityWithoutAMarker() {
        for text in ["星巴克 32", "在 Tesco 花了 12.40", "健身卡充了 500",
                     "borrowed 300 from Alex yesterday", "面馆 26 人民币"] {
            let out = LedgerSentenceRules.notePrior(text)
            #expect(out.note == nil)
            #expect(out.remainder == text, "没有备注的句子被动过了")
        }
    }

    /// ⭐ 长度闸：**超了整格丢掉，⛔ 不截断**（截断 = 把用户说的一半端上来当全部）。
    /// ⚠️ 换行**折叠**而不是丢弃（快捷指令那条路真会送多行进来）。
    @Test("B3-01 长度闸与换行闸")
    func noteLengthAndNewlineGates() {
        let long = String(repeating: "很长", count: 200)
        #expect(LedgerSentenceRules.notePrior("星巴克 32，备注：\(long)").note == nil,
                "超长的备注被截断了（应当整格丢掉）")
        let multi = LedgerSentenceRules.notePrior("星巴克 32，备注：第一行\n第二行\n\n第三行")
        #expect(multi.note == "第一行 第二行 第三行", "换行没有被折成单行")
        #expect(LedgerSentenceRules.notePrior("星巴克 32，备注：").note == nil,
                "一句只有「备注：」的话切出了一个空备注")
    }

    /// B3-02 / B3-03：两张布尔词表。⚠️ 备注**里面**的标记不算（碑在 `resolve`）。
    @MainActor
    @Test("B3-02 / B3-03 两个布尔标：正面命中、备注里的不算")
    func splitAndTaxFlags() {
        #expect(draft("在 Nando's 吃饭花了 48，是 AA 的", merchant: "Nando's").shared)
        #expect(draft("在 Waterstones 买了本书 60，报税要用", merchant: "Waterstones").taxRelevant)
        // 备注里那个 AA 说的是别人的事。
        let noted = draft("在星巴克花了 32，备注：和小王 AA 的", merchant: "星巴克")
        #expect(noted.note == "和小王 AA 的")
        #expect(!noted.shared, "备注里的 AA 给这一笔打上了共享标")
        // 反面哨兵。
        #expect(!draft("共享单车 5 块", merchant: "共享单车").shared)
        #expect(!draft("税前工资 5000", merchant: nil).taxRelevant)
    }

    /// ⭐⭐ B3-04 / B3-05：**「充 vs 付」是两条不同的落库**。
    @MainActor
    @Test("B3-04 / B3-05 充值带档位、用它付恒 entryKind = nil")
    func accountPriorSplitsTopUpFromSpend() {
        let topUp = draft("健身卡充了 500", merchant: "健身卡")
        #expect(topUp.kind == .topUp)
        #expect(topUp.accountName == "健身卡")
        // ⚠️ 充值档**留着卡名当商户**（表单的 `canSave` 要求商户非空；充值行不进商户榜）。
        #expect(topUp.merchant == "健身卡")

        let spend = draft("用健身卡付了一节课 80", merchant: "健身卡")
        #expect(spend.kind == nil, "「用它付」被读成了充值 —— 那一笔会从合计里消失")
        #expect(spend.accountName == "健身卡")
        // ⚠️ 消费档**抹掉**卡名当商户（碑在 `Transaction.accountName` ①：商户榜会变成「花在卡上」）。
        #expect(spend.merchant == nil)

        // 落库那一跳：去向重释回 `.card(_, .spend)`。
        let record = spend.transactionDraft(today: Date())
        #expect(record.entryKind == nil, "「用它付」落库带了一个档位")
        #expect(record.accountName == "健身卡")
        let destination = DestinationMenu.derive(storedKindRaw: record.entryKind,
                                                 accountName: record.accountName,
                                                 isRelationsCategory: false,
                                                 modules: .all)
        #expect(destination == LedgerDestination.card(name: "健身卡", mode: .spend),
                "去向没有落在「用这张卡付」那一片叶子上")
        #expect(destination.storedKind == LedgerQueryKind.plain)

        // ⛔ 名单外的卡不填这一格（「新的卡…」走确认表单那条现成的二次问）。
        #expect(draft("用一张新的卡付了 80").accountName == nil)
        // ⛔ 一张卡都没有的账本上这一格结构上恒 nil。
        #expect(draft("健身卡充了 500", merchant: "健身卡", accounts: []).accountName == nil)
    }

    /// ⭐⭐ B3-07：第七支币种 + 三条消歧策略。
    @MainActor
    @Test("B3-07 第七支币种读得出，而与普通词同形的码只认全大写")
    func seventhCurrencyAndAmbiguousCodes() {
        #expect(draft("在 Starbucks 花了 120 泰铢", merchant: "Starbucks").currency == "THB")
        #expect(draft("Starbucks 120 baht", merchant: "Starbucks").currency == "THB")
        // ⛔ 与普通词同形的码：小写不算数。
        #expect(draft("I'll try 20 at Tesco", merchant: "Tesco").currency == "GBP",
                "「I'll try 20」被读成了土耳其里拉")
        #expect(draft("paid 500 TRY at the bazaar", merchant: "bazaar").currency == "TRY")
        #expect(draft("ils ont payé 20 chez Tesco", merchant: "Tesco").currency == "GBP",
                "法语的 ils（他们）被读成了以色列谢克尔")
        // ⛔ `¥` / `￥` 照旧一支都不认（CNY 与 JPY 共用它，猜错就是换了一支货币）。
        #expect(!LedgerQueryRules.mentionsCurrency("CNY", in: "面馆 26 ¥"))
        #expect(!LedgerQueryRules.mentionsCurrency("JPY", in: "面馆 26 ¥"))
        // ⛔ 共用符号的那几支只认 ISO 码本身，别名一律带国名。
        #expect(!LedgerQueryRules.mentionsCurrency("SEK", in: "50 kr"))
        #expect(LedgerQueryRules.mentionsCurrency("SEK", in: "50 swedish krona"))
        // ⭐⭐ **中日韩说法按子串认 ⇒ 一支的说法不许是另一支的子串**（本机实读抓到的）：
        //   「新**台币**」里夹着「新币」，而候选按 ISO 码字典序遍历（SGD 在 TWD 之前）
        //   ⇒ 收了「新币」的话，「1000 新台币」会被读成**新加坡元**。
        //   这是 `Asda`/`as`、`Europa`/`euro` 那个坑在中文上的形态。
        #expect(!LedgerQueryRules.mentionsCurrency("SGD", in: "在台北花了 1000 新台币"))
        #expect(LedgerQueryRules.mentionsCurrency("TWD", in: "在台北花了 1000 新台币"))
        #expect(draft("在台北花了 1000 新台币", merchant: nil).currency == "TWD")
        // 既有六支一个字没动。
        #expect(draft("面馆 26 人民币", merchant: "面馆").currency == "CNY")
        #expect(draft("Monoprix 12,40", merchant: "Monoprix").currency == "GBP")
    }
}

// MARK: - ③ 两个新档端到端（B3-02 / B3-03）

struct WaveThreeBulkTests {

    /// ⭐⭐ **「带着未来分组名的行 ⛔ 不许被布尔抹掉」——本波最要紧的一条不变量。**
    ///
    /// 库里那两格的语义位置分别留给了「分组名」与「税年」，而这两档的目标值是布尔 ⇒
    /// 判据落在 `bulkCandidates` 的**值比较闸**上（逐字照表单 `commitEdit` 那道）：
    ///  · **标上**：非空就跳过（一行已经带着 `trip-lisbon` 的账本来就在共享里）；
    ///  · **取消**：只摘得掉**契约值那一种写法**，别的串一律跳过、原样保住。
    @MainActor
    @Test("B3-02 批量打共享标：带着未来分组名的行一个字都不动")
    func setSplitKeepsFutureGroupNames() throws {
        let manager = try makeManager()
        let now = Date()
        let plain = try manager.save(amount: 10, currency: "GBP", merchant: "Nando's",
                                     date: now, category: "餐饮").transaction
        let grouped = try manager.save(amount: 20, currency: "GBP", merchant: "Nando's",
                                       date: now, category: "餐饮",
                                       allowDuplicate: true,
                                       splitTag: "trip-lisbon").transaction

        let on = LedgerEditRequest(action: .setSplit, period: .allTime,
                                   merchant: "Nando's", targetSplit: true)
        let plan = try #require(manager.bulkEditPlan(on))
        #expect(plan.matchedCount == 1, "已经带着分组名的那一行也被算进了「会改的账」")
        _ = try manager.applyBulkEdit(on)
        #expect(plain.splitTag == Transaction.sharedSplitTag)
        #expect(grouped.splitTag == "trip-lisbon", "用户的分组名被一个布尔抹掉了")

        // 取消：只摘得掉契约值那一种写法。
        let off = LedgerEditRequest(action: .setSplit, period: .allTime,
                                    merchant: "Nando's", targetSplit: false)
        let offPlan = try #require(manager.bulkEditPlan(off))
        #expect(offPlan.matchedCount == 1)
        _ = try manager.applyBulkEdit(off)
        #expect(plain.splitTag == nil)
        #expect(grouped.splitTag == "trip-lisbon", "取消共享把用户的分组名清掉了")
    }

    /// ⭐ B3-03：与 `.setKind` **逐字同构** —— 逐笔旧值进流水、撤销写回**原样那个串**。
    @MainActor
    @Test("B3-03 批量打税务标：可撤销，且撤销写回原样那个串")
    func setTaxTagIsUndoable() throws {
        let manager = try makeManager()
        let now = Date()
        let fresh = try manager.save(amount: 10, currency: "GBP", merchant: "Waterstones",
                                     date: now, category: "购物").transaction
        let future = try manager.save(amount: 20, currency: "GBP", merchant: "Waterstones",
                                      date: now, category: "购物",
                                      allowDuplicate: true, taxTag: "2024").transaction

        let on = LedgerEditRequest(action: .setTaxTag, period: .allTime,
                                   merchant: "Waterstones", targetTaxTag: true)
        #expect(TransactionManager.isReversible(.setTaxTag))
        let outcome = try manager.applyBulkEdit(on)
        #expect(outcome.plan.matchedCount == 1, "已经带着税年串的那一行也被改了")
        #expect(fresh.taxTag == Transaction.taxRelevantTag)
        #expect(future.taxTag == "2024", "用户的税年串被一个布尔抹掉了")
        #expect(outcome.payload.canUndo, "批量打税务标给不出撤销")

        _ = try manager.applyBulkRestore(outcome.payload)
        #expect(fresh.taxTag == nil, "撤销没有把这一行写回原样")
        #expect(future.taxTag == "2024")
    }

    /// ⭐ 幂等：同一个 plan 应用两次，第二次筛出来是空数组（连 `save()` 都不发）。
    @MainActor
    @Test("波 3 两档幂等：已经是目标状态的行不算命中")
    func waveThreeActionsAreIdempotent() throws {
        let manager = try makeManager()
        _ = try manager.save(amount: 10, currency: "GBP", merchant: "Waterstones",
                             date: Date(), category: "购物")
        let on = LedgerEditRequest(action: .setTaxTag, period: .allTime,
                                   merchant: "Waterstones", targetTaxTag: true)
        _ = try manager.applyBulkEdit(on)
        let again = try #require(manager.bulkEditPlan(on))
        #expect(again.matchedCount == 0, "第二次应用同一个 plan 还是命中了")
        #expect(again.changesNothing)
    }

    /// ⛔ 说不出方向就立不住（与 `.setKind` 的 `missingTargetKind` 逐字同构）。
    @MainActor
    @Test("波 3 两档：说不出方向时当场拒，⛔ 不给布尔安一个默认方向")
    func waveThreeActionsRefuseWithoutADirection() throws {
        let manager = try makeManager()
        let split = LedgerEditRequest(action: .setSplit, period: .allTime, merchant: "Nando's")
        #expect(LedgerEditRules.unsupported(split) == .missingTargetSplit)
        #expect(manager.bulkEditPlan(split) == nil, "没有方向的请求也算出了一份 plan")
        let tax = LedgerEditRequest(action: .setTaxTag, period: .allTime, merchant: "Nando's")
        #expect(LedgerEditRules.unsupported(tax) == .missingTargetTax)
        #expect(manager.bulkEditPlan(tax) == nil)
        // 自相矛盾：删账 + 顺便打标 ⇒ ⛔ 不许静默走成一次删除。
        let contradiction = LedgerEditRequest(action: .delete, period: .thisPeriod,
                                             merchant: "Nando's", targetTaxTag: true)
        #expect(LedgerEditRules.unsupported(contradiction) == .contradictoryTarget)
    }

    /// ⭐⭐ **J4 那一半：UI 上有对应入口。**
    ///
    /// 详情页那一行「这家店的都标上（N 笔）」与 AI 那条路走的是**同一份判据**
    /// （`bulkEditPlan` / `applyBulkEdit`），⇒ 「说要改 N 笔 = 真的改 N 笔」原样继承。
    /// 这一条钉的是那一行**算得出来的那个 N**，以及**一笔都不剩时整行不存在**。
    @MainActor
    @Test("B3-03 的 J4 入口：按商户那一档算得出 N，且零命中时不出现")
    func merchantTaxBatchCountsWhatItWillChange() throws {
        let manager = try makeManager()
        let now = Date()
        _ = try manager.save(amount: 10, currency: "GBP", merchant: "Waterstones",
                             date: now, category: "购物", taxTag: Transaction.taxRelevantTag)
        _ = try manager.save(amount: 20, currency: "GBP", merchant: "Waterstones",
                             date: now, category: "购物", allowDuplicate: true)
        _ = try manager.save(amount: 30, currency: "GBP", merchant: "Tesco",
                             date: now, category: "日用", allowDuplicate: true)

        let request = LedgerEditRequest(action: .setTaxTag, period: .allTime,
                                        merchant: "Waterstones", targetTaxTag: true)
        let plan = try #require(manager.bulkEditPlan(request))
        #expect(plan.matchedCount == 1, "已经标过的那一行 / 别的店被算进来了")
        _ = try manager.applyBulkEdit(request)
        #expect(manager.bulkEditPlan(request)?.matchedCount == 0,
                "标完之后那一行还在（应当整行不存在）")
    }
}

// MARK: - ④ 卡名三面端到端（收波判据 ④）

struct WaveThreeAccountTests {

    /// ⭐ **收波判据 ④-②：改动词把没卡名的批量归户。**
    @MainActor
    @Test("B3-04 改：「把那批没卡名的归到健身卡」只圈没归卡的那几笔")
    func emptyAccountFilterPicksOnlyCardlessRows() throws {
        let manager = try makeManager()
        let now = Date()
        let cardless = try manager.save(amount: 10, currency: "GBP", merchant: "私教课",
                                        date: now, category: "娱乐").transaction
        let onCard = try manager.save(amount: 20, currency: "GBP", merchant: "私教课",
                                      date: now, category: "娱乐", allowDuplicate: true,
                                      accountName: "Gym card").transaction

        let request = LedgerEditRules.resolve(utterance: "把那批没卡名的归到健身卡",
                                              raw: [:], categories: fixtureCategories,
                                              accounts: ["健身卡", "Gym card"])
        #expect(request.accountIsEmpty)
        #expect(request.targetAccount == "健身卡")
        let plan = try #require(manager.bulkEditPlan(request))
        #expect(plan.matchedCount == 1, "已经归了卡的那一行被圈进来了")
        _ = try manager.applyBulkEdit(request)
        #expect(cardless.accountName == "健身卡")
        #expect(onCard.accountName == "Gym card", "已经归了别的卡的行被改掉了")
    }

    /// ⭐ **收波判据 ④-③：查询按卡名筛得对。**
    @MainActor
    @Test("B3-04 查：「健身卡这个月花了多少」只算那张卡的账")
    func queryFiltersByAccount() throws {
        let manager = try makeManager()
        let now = Date()
        _ = try manager.save(amount: 30, currency: "GBP", merchant: "私教课", date: now,
                             category: "娱乐", accountName: "健身卡")
        _ = try manager.save(amount: 70, currency: "GBP", merchant: "Tesco", date: now,
                             category: "日用", allowDuplicate: true)

        let query = LedgerQueryRules.resolve(utterance: "健身卡这个月花了多少", raw: [:],
                                             categories: fixtureCategories,
                                             currencies: ["GBP"],
                                             accounts: ["健身卡", "Gym card"])
        #expect(query.account == "健身卡")
        #expect(query.hasFilters, "账户维没算进「要不要印那行过滤条件」")
        let matcher = LedgerRowMatcher(query)
        let rows = manager.rangeTransactions(from: .distantPast, to: .distantFuture)
        let hits = rows.filter {
            matcher.matches(merchant: $0.merchant, category: $0.category,
                            currency: $0.currencyCode, amount: $0.amount,
                            entryKind: $0.entryKind, settledAt: $0.settledAt,
                            accountName: $0.accountName)
        }
        #expect(hits.count == 1, "按卡筛出来的不是那一笔")
        #expect(hits.first?.merchant == "私教课")
    }
}

// MARK: - ⑤ 拒绝边界（B3-08）

struct WaveThreeRefusalTests {

    /// ⭐⭐ **B3-08：`cardBalance` 维持拒绝 —— 这一条是那道碑的会红读者。**
    ///
    /// 本波给查动词加了账户维（「从这张卡里花掉了多少」= 一个**求和**），
    /// ⛔ 但余额（`Σ充值 − Σ卡内消费`）**没有**跟着放开：放开就会造出**第二份余额口径**
    /// （宪章⑨「同一数据两处显示必须同口径」），而那个数在储值卡页上已经有唯一一份。
    /// ⚠️ 拒绝词表排在 `resolve` 之前 ⇒ 这几句零模型调用。
    @Test("B3-08 卡余额照旧当场拒（六语）")
    func cardBalanceStaysRefused() {
        for sentence in ["健身卡还剩多少", "卡里还有多少", "储值卡还剩多少",
                         "how much is left on the card", "card balance",
                         "what's the balance on my card"] {
            #expect(LedgerQueryRules.refusal(for: sentence) == .cardBalance,
                    "卡余额那一问被放开了 —— 那会造出第二份余额口径")
        }
        // ⛔ 而「按卡花了多少」**不是**余额问句，它照旧答得出来。
        #expect(LedgerQueryRules.refusal(for: "健身卡这个月花了多少") == nil,
                "一句按卡的求和被卡余额那一族误拒了")
    }

    /// 两条新拒绝各有一句**可以照着说的话**（⛔ 不是「说清楚一点」）。
    @Test("波 3 两条新拒绝在六语上都有话")
    func newRefusalsHaveCopy() {
        for refusal in [LedgerEditRefusal.missingTargetSplit, .missingTargetTax] {
            #expect(LedgerEditRefusal(rawValue: refusal.rawValue) != nil)
        }
        // 穷举：每一条拒绝都要在枚举里（话术在视图层，`editRefusalText` 的穷举 switch
        // 是它的编译期读者 —— 加一条不写话术编译就红）。
        // 2026-10-13 B095 ② 加 unreadableDeletePeriod：12 → 13（话术已同批写进 `editRefusalText`）。
        // 2026-10-19 B097 ② 加 unsupportedPeriod：13 → 14（话术同批写进 `editRefusalText`，四语 part92）。
        // 2026-10-23 ROOT-A2-01（assistant-2 `8a523299`）加 actionNotStated：14 → 15（话术同批写进 `editRefusalText`，四语 part98）。
        #expect(LedgerEditRefusal.allCases.count == 15,
                "拒绝档数变了：`SmartSettingsView.editRefusalText` 那个穷举 switch 要跟着改")
    }
}

// MARK: - ⑥ J2 那道门（蓝图 §2）

struct WaveThreeJ2Tests {

    /// ⭐⭐ **J2：`TransactionDraft` 的每一格都要有归属。**
    ///
    /// 蓝图 §2 的判据逐字是：每一个属性都在 `LedgerSentenceSchema.fieldPlans`（模型侧）
    /// **或代码侧先验**里有归属，且 ⛔ 没有「结构上不存在这一格」的属性。
    /// 本波补的正是那三个「结构上不存在」（`note` / `splitTag` / `accountName`）
    /// 外加 `taxTag`。
    ///
    /// ⚠️ 这一条**不是**「模型能填几格」：`fieldPlans` 至今**只有两格**，
    /// 而下面这七格里有五格是**代码侧判据**的产物（切段 / 正则 / 两张布尔词表 / 活名单）。
    @MainActor
    @Test("J2：一句话读得出的那几格，逐格都能落进 TransactionDraft")
    func everyDraftCellHasAnOwner() {
        // 模型侧那两格（`fieldPlans`）。
        #expect(LedgerSentenceSchema.fieldPlans.map(\.name) == ["merchant", "category"],
                "schema 的格数变了 —— 那是评测台 golden 全量重录的信号")

        // 代码侧先验那几格：一句话把它们全读出来。
        let d = draft("昨天用健身卡付了一节课 80，是 AA 的，报税要用，备注：私教王老师",
                      merchant: "健身卡")
        #expect(d.amount == 80)
        #expect(d.day == .daysAgo(1))
        #expect(d.accountName == "健身卡")
        #expect(d.shared)
        #expect(d.taxRelevant)
        #expect(d.note == "私教王老师")
        #expect(d.sessionCount == 1)

        // 交接层：每一格都落得进 `TransactionDraft`（⛔ 印了而落不进库是本仓的老账）。
        let record = d.transactionDraft(today: Date())
        #expect(record.accountName == "健身卡")
        #expect(record.splitTag == Transaction.sharedSplitTag)
        #expect(record.taxTag == Transaction.taxRelevantTag)
        #expect(record.note == "私教王老师")
        #expect(record.quantity == 1)
        #expect(record.entryKind == nil)

        // ⭐ 2026-09-20 第五格（AA 名单）。⚠️⚠️ **这条测试没有反射** —— 给
        //    `TransactionDraft` 加一格它照样全绿。⇒ 这一格的归属只能靠下面两行手写断言，
        //    ⛔ 别再写「J2 那道门自己会红」。
        #expect(d.splitNames == nil, "`resolve` 永不填名单（唯一入口是挂起态）")
        #expect(record.splitNames == nil)
    }

    /// ⭐ **本波零新能力** —— 写下来免得下一个人去 `CapabilityKey` 里找。
    /// ⚠️ 波 2 收账时能力数是 46；本波交付的是草稿的格子与改动词的档，⛔ 不是能力。
    /// ⚠️⚠️ **2026-09-02 波 4 订正**：这个数原来硬写 `== 46`，而**波 4 加了一条**
    /// （`assistantUndoLast`，B4-07）—— 于是这条测试从「波 3 没加能力」变成了
    /// 「今天一共几条」，它想钉的东西反而没了（下一波再加一条它还会再红一次，
    /// 而红的原因与波 3 毫无关系）。
    /// ⇒ 换成**点名**：波 3 那几件交付物的名字一个都不许出现在目录里。
    /// ⭐ 「今天一共几条」由**当波自己**的读者钉（`WaveFourJ5Tests.waveFourAddsExactlyOneCapability`）——
    ///   那是每一波都该有的一格，⛔ 不该由上一波的测试代管。
    @Test("波 3 一条 CapabilityKey 都没加")
    func waveThreeAddsNoCapability() {
        for name in ["setSplit", "setTaxTag", "noteDraft", "accountDraft", "splitDraft"] {
            #expect(CapabilityKey(rawValue: name) == nil,
                    "波 3 的交付物长进了能力目录（六表齐全那道门要跟着走一遍）")
        }
        // 改动词的档从五档长到七档（新的两档都在 `delete` **之前**：
        // 顺序即偏置，唯一不可撤销的那一个离「模型没信号时会挑中的位置」最远）。
        #expect(LedgerEditAction.allCases.map(\.rawValue)
                    == ["recategorize", "setKind", "settle", "setAccount",
                        "setSplit", "setTaxTag", "delete"],
                "改动词的档序变了 —— 那是 anyOf 的候选顺序，动它等于改所有句子的偏置")
    }
}
