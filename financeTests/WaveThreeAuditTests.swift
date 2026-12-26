//
//  WaveThreeAuditTests.swift
//  financeTests
//
//  **AI 全功能覆盖 · 波 3 收账批（2026-09-02，15 条审查逐条落地）的会红读者。**
//
//  ⚠️⚠️ **这一批的主战场是「一个布尔的方向」**，先读懂这条再看下面任何一行：
//  `.setSplit` / `.setTaxTag` 的目标值是布尔，而**猜反一个布尔就是把一批账的状态
//  整体翻过来**（碑在 `LedgerEditSchema` 的 `.setSplit` 那一档）。审查实跑照出
//  **六语里有五语的方向是坏的** —— 而且坏在同一个形状上：反面 = 否定词 + 同一个正面词，
//  却靠一张手写的「反面词表」去接，接不住的那些落回正面表，方向当场翻过来。
//
//  ⭐⭐ **本文件最要紧的那条读者是 `refusalCopyRoundTrips`**：它把 App 自己在拒绝卡上
//  **印给用户照着说的每一句例句**取出来（⛔ 从译文表里现读，不在测试里另抄一份 ——
//  抄了就会跟着译文漂），原样喂回解析器，断言它落在承诺的那个方向上。
//  这条不变量一句话就说得完：**卡上让用户照着说的话，App 自己必须认得出、且不许读反。**
//  收账批之前它在 **24 句里红 11 句**（6 语 × 正反 × 共享/税务；本机零模型实跑逐句在案：
//  共享那张卡 7 句红、税务那张卡 4 句红 —— zh 那 4 句是绿的，⚠️ 但中文「取消分摊」
//  「税务标去掉」那一族另有两条方向反转，它们不在拒绝卡上、由下面 `WaveThreePolarityTests` 钉着）。
//
//  ⚠️ UserDefaults 一律**注入** —— ⛔ 永远不碰 `.standard`。
//  ⚠️ 零 `import FoundationModels`：这里测的是模型**外围**的纯代码。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 脚手架

@MainActor
private func auditManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

/// 从一句译文里把**引号里的那几段**取出来。
///
/// ⚠️ 六语各用各的引号（zh 「」/ en “” / fr «» / de „“ / es «» / pt «»）——
/// 这里一次收全，⛔ 别按语言写六个分支：那等于在测试里复刻一份「哪门语言用什么引号」的表。
private func quotedSpans(_ text: String) -> [String] {
    let openers: [Character: Character] = ["\u{300C}": "\u{300D}",   // 「」
                                           "\u{201C}": "\u{201D}",   // “”
                                           "\u{00AB}": "\u{00BB}",   // «»
                                           "\u{201E}": "\u{201C}",   // „“
                                           "\u{0022}": "\u{0022}"]   // "" —— v7 英文一律直引号（L() 走 ST.straightQuotes）
    var out: [String] = []
    var buffer = ""
    var closer: Character?
    for char in text {
        if let want = closer {
            if char == want {
                out.append(buffer.trimmingCharacters(in: .whitespaces))
                buffer = ""
                closer = nil
            } else {
                buffer.append(char)
            }
        } else if let want = openers[char] {
            closer = want
            buffer = ""
        }
    }
    return out.filter { !$0.isEmpty }
}

// MARK: - ① 拒绝卡的例句必须往返（本批最要紧的一条）

@Suite("波 3 收账批 · 拒绝卡例句往返")
struct WaveThreeRefusalCopyTests {

    /// ⭐⭐ **App 教用户说的那句话，说完必须落成它承诺的那个方向。**
    ///
    /// 取数方式：`missingTargetSplit` / `missingTargetTax` 两张卡的**六语原文**，
    /// 取每句里**最后两段**引号内容 = （正面例句, 反面例句）。
    /// ⚠️ 「最后两段」是判据不是巧合：六语都是「要标上「X」还是去掉？说一句「正」或者「反」。」
    ///    这个形状，头一段引号是**那个标自己的名字**（「共享」/ « Partagé »）。
    ///
    /// 收账批之前这条会红的那 11 句（本机实跑，逐句在案）：
    ///  · en 反面两句（`aren’t shared` / `aren’t for tax`）—— 智能标点的弯撇号与词表里的
    ///    直撇号对不上；税那句更糟：反面表漏接之后正面表的 `for tax` 逐字命中 ⇒ **方向翻了**；
    ///  · fr / de / es / pt 的**正面**四句 —— 方向判据当时是函数体里一个硬写的中英数组，
    ///    `eActionSetSplit` 那张表只进了动作表、没进方向表 ⇒ 恒落 `missingTargetSplit`
    ///    （用户照着卡说一遍，拿到一模一样的拒绝）；
    ///  · es / pt 的**反面**两句 —— 反面表写的是无系动词的形态（`ya no compartido`），
    ///    而人话是 «estos ya no **son** compartido**s**»；
    ///  · pt 的税务两句 —— 屏幕上那颗开关的葡语标签是「Para **os** impostos」，
    ///    而判据表收的是不带冠词的 `para impostos`（归一化只删空白、不动冠词）；
    ///  · es 反面的税务句 —— «estos ya no son para la declaración» 落成 **true**（打上标）。
    @MainActor
    @Test("六语拒绝卡里的每一句例句都落回它承诺的方向")
    func refusalCopyRoundTrips() {
        let splitKey = "要标上「共享」还是把它去掉？说一句「都标成共享」或者「这几笔不算共享了」。"
        let splitEN = "Should they be marked Shared, or should that come off? Say “mark them as shared”, or “these aren’t shared any more”."
        let taxKey = "要标上「报税时要用」还是把它去掉？说一句「都标上报税要用」或者「这几笔不用报税了」。"
        let taxEN = "Should they be marked Tax-relevant, or should that come off? Say “mark them for tax”, or “these aren’t for tax any more”."

        for lang in AppLanguage.all {
            let splitCopy = L(zh: splitKey, en: splitEN, lang)
            let splitSpans = quotedSpans(splitCopy)
            if splitSpans.count < 2 {
                Issue.record("\(lang)：共享那张拒绝卡里取不出两句例句 —— \(splitCopy)")
                continue
            }
            let splitOn = splitSpans[splitSpans.count - 2]
            let splitOff = splitSpans[splitSpans.count - 1]
            if LedgerEditRules.targetSplitPrior(splitOn) != true {
                Issue.record("\(lang)：卡上教的正面例句「\(splitOn)」没落成「标上共享」")
            }
            if LedgerEditRules.targetSplitPrior(splitOff) != false {
                Issue.record("\(lang)：卡上教的反面例句「\(splitOff)」没落成「去掉共享」")
            }

            let taxCopy = L(zh: taxKey, en: taxEN, lang)
            let taxSpans = quotedSpans(taxCopy)
            if taxSpans.count < 2 {
                Issue.record("\(lang)：税务那张拒绝卡里取不出两句例句 —— \(taxCopy)")
                continue
            }
            let taxOn = taxSpans[taxSpans.count - 2]
            let taxOff = taxSpans[taxSpans.count - 1]
            if LedgerEditRules.targetTaxPrior(taxOn) != true {
                Issue.record("\(lang)：卡上教的正面例句「\(taxOn)」没落成「标上报税」")
            }
            if LedgerEditRules.targetTaxPrior(taxOff) != false {
                Issue.record("\(lang)：卡上教的反面例句「\(taxOff)」没落成「去掉报税」")
            }
        }
    }

    /// ⭐ **判据词必须逐字盖住屏幕上那个标签**（四语横切）。
    ///
    /// key 与详情页那两颗开关同一条 —— 用户照着屏幕上的名字说话，⛔ 一门语言都不许落空。
    /// 收账批之前 pt 这一档是红的：标签「Para os impostos」⊅ 判据词 `para impostos`。
    @MainActor
    @Test("四语屏幕标签逐字进得了判据表")
    func markersCoverOnScreenLabels() {
        for lang in AppLanguage.all {
            let taxLabel = L("报税时要用", "Tax-relevant", lang)
            if LedgerSentenceRules.taxPolarity(taxLabel) != true {
                Issue.record("\(lang)：税务判据表盖不住屏幕上的「\(taxLabel)」")
            }
        }
        // ⚠️⚠️ **共享那一侧刻意不做同款断言，理由必须写下来免得下一个人「顺手补齐」**：
        //    那颗开关的标签是一个**裸词**（「共享」/ Shared / Partagé / Geteilt /
        //    Compartido / Partilhado），而 `splitMarkers` 明令**一个裸词都不收** ——
        //    「共享单车花了 5 块」逐字含着「共享」、`split the difference` 含着 `split`、
        //    德语的 `mitgeteilt` 含着 `geteilt`（三条病例都写在那张表的碑上）。
        //    ⇒ 这一族只收词组，标签本身进不了判据表**是判据，不是缺口**。
        //    ⛔ 别为了让一条断言全绿去放宽词表。税务那半之所以断得了，是因为它的标签
        //    本来就是词组（「报税时要用」/ „Für die Steuer“ / «Para os impostos»）。
        #expect(!LedgerSentenceRules.mentionsSplit("共享"), "裸的「共享」进了判据表")
        #expect(!LedgerSentenceRules.mentionsSplit("共享单车花了 5 块"))
    }
}

// MARK: - ② 方向：结构性的那一半

@Suite("波 3 收账批 · 布尔方向")
struct WaveThreePolarityTests {

    /// 正面词**紧邻**着否定词 ⇒ 反面。⚠️ 前后两个窗口都要管用。
    @Test("否定词在正面词前后都翻得动方向")
    func polarityFlipsOnAdjacentNegation() {
        // 中文「分摊 / 均摊 / 平摊」一族 —— 反面词表的中文半边只有「共享 / aa」两族，
        // 收账批之前这四句全部落成 **true**（标上共享）。
        for sentence in ["这几笔取消分摊", "这几笔不算分摊了",
                         "上个月的都取消均摊", "上个月那些不算平摊了"] {
            #expect(LedgerEditRules.targetSplitPrior(sentence) == false,
                    "中文「取消分摊」一族被读成了「标上共享」")
        }
        // ⭐ 否定词长在**后面**的那一族（德语），以及带系动词的西/葡。
        #expect(LedgerEditRules.targetSplitPrior("wir teilen das nicht mehr") == false)
        #expect(LedgerEditRules.targetSplitPrior("ya no lo dividimos") == false)
        #expect(LedgerEditRules.targetSplitPrior("já não dividimos isso") == false)
        // 税务：「税务标去掉」的否定词同样在后面；「不抵税 / 不是报税要用的」在前面。
        for sentence in ["把这些的税务标去掉", "取消税务标",
                         "这几笔以后不抵税了", "这几笔不是报税要用的"] {
            #expect(LedgerEditRules.targetTaxPrior(sentence) == false,
                    "「去掉税务标」一族被读成了「标上报税」")
        }
        // 正面那一向一个都不许被压反。
        #expect(LedgerEditRules.targetSplitPrior("都算分摊") == true)
        #expect(LedgerEditRules.targetSplitPrior("都标成共享") == true)
        #expect(LedgerEditRules.targetTaxPrior("都标上报税要用") == true)
        #expect(LedgerEditRules.targetTaxPrior("markiere alle für die steuer") == true)
    }

    /// ⚠️⚠️ **窗口是「紧邻」不是「整句」** —— 这条是上面那条的反向护栏。
    /// 退化成「句子里有没有否定词」时，下面每一句都会被判反。
    @Test("否定窗口不许扩成整句")
    func negationWindowStaysTight() {
        // 中文：否定词与分摊之间隔了一整个从句。
        #expect(LedgerEditRules.targetSplitPrior("这不是餐饮，都算分摊") == true)
        #expect(LedgerEditRules.targetTaxPrior("这不是餐饮，都标上报税要用") == true)
        // ⭐ 法语 `repas`（一顿饭）里夹着否定词 `pas` —— 判据过**词边界**才躲得开。
        //   ⛔ 这正是「否定词不许在删掉空白的串上扫」的理由（`spacedNormalize` 的碑）。
        #expect(LedgerSentenceRules.splitPolarity("un repas partagé à deux") == true)
        // 西语 `abono`、英语 `another` / `nothing` 里同样夹着裸的否定词。
        #expect(LedgerSentenceRules.taxPolarity("abono para la declaración") == true)
        #expect(LedgerSentenceRules.splitPolarity("another one, shared with Tom") == true)
    }

    /// ⭐ 记账那条路走的是**带方向**的那一份（`mentionsSplit` 是方向盲的）。
    /// ⚠️ 方向读不出来（nil）时**不打标** —— 假否只是表单上少预填一个开关（一点就有），
    ///    假真是给账打上用户明说不要的标。
    @MainActor
    @Test("「这顿不分摊」不给这一笔打共享标")
    func loggingPathHonoursDirection() {
        func d(_ text: String) -> LedgerSentenceDraft {
            LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: [],
                                        currencies: ["GBP"], accounts: ["健身卡"],
                                        homeCurrency: "GBP")
        }
        #expect(!d("这顿不分摊，星巴克 32").shared, "「不分摊」给这一笔打上了共享标")
        #expect(!d("跟他们没分摊，Tesco 20").shared)
        #expect(d("在 Nando's 吃饭花了 48，是 AA 的").shared, "「是 AA 的」这一格丢了")
        #expect(d("买书 60 报税要用").taxRelevant)
        #expect(!d("买书 60，这次不用报税").taxRelevant)
        // 反向哨兵：本波两张判据表一个都不许命中它们（既有绿必须原样绿）。
        #expect(!d("共享单车花了 5 块").shared)
        #expect(!d("taxi 25").taxRelevant)
        #expect(!d("税前工资是 5000").taxRelevant)
    }

    /// ⭐ **能把句子选中这一档的词，必须同时能判方向**（`splitOnMarkers` / `taxOnMarkers`
    /// 与 `actionMarkers` 读同一份 l10n 块）。⛔ 别再把方向表写成函数体里的中英数组。
    ///
    /// 判据：遍历那两张动作块的每一条词，拼一句带范围的话，断言
    /// ① 落在对应的 action 上、② 方向**非 nil**（⛔ 不许再有「选得中、判不出方向」的词）。
    @MainActor
    @Test("四语动作词块的每一条都判得出方向")
    func everyActionMarkerCarriesADirection() {
        for marker in AssistantLexiconL10n.eActionSetSplit.all {
            let sentence = "\(marker) Nando's"
            let request = LedgerEditRules.resolve(utterance: sentence, raw: [:],
                                                  categories: ["餐饮"], accounts: [])
            if request.action != .setSplit {
                Issue.record("「\(marker)」没把句子选中 .setSplit：落在 \(request.action.rawValue)")
                continue
            }
            if request.targetSplit == nil {
                Issue.record("「\(marker)」选得中 .setSplit 却判不出方向（恒落 missingTargetSplit）")
            }
        }
        for marker in AssistantLexiconL10n.eActionSetTaxTag.all {
            let sentence = "\(marker) Waterstones"
            let request = LedgerEditRules.resolve(utterance: sentence, raw: [:],
                                                  categories: ["餐饮"], accounts: [])
            if request.action != .setTaxTag {
                Issue.record("「\(marker)」没把句子选中 .setTaxTag：落在 \(request.action.rawValue)")
                continue
            }
            if request.targetTaxTag == nil {
                Issue.record("「\(marker)」选得中 .setTaxTag 却判不出方向（恒落 missingTargetTax）")
            }
        }
        // 反面那两张表同样要判得出方向（它们**先判**，一条都不许落空）。
        for marker in AssistantLexiconL10n.eSplitOff.all {
            #expect(LedgerEditRules.targetSplitPrior(marker) == false,
                    "反面表里有一条判不出「去掉共享」")
        }
        for marker in AssistantLexiconL10n.eTaxOff.all {
            #expect(LedgerEditRules.targetTaxPrior(marker) == false,
                    "反面表里有一条判不出「去掉报税」")
        }
    }
}

// MARK: - ③ 切段：跨串索引那一族

@Suite("波 3 收账批 · 备注切段")
struct WaveThreeNotePriorTests {

    /// ⚠️⚠️ `lowercased()` **不保证长度不变**（`ẞ`→`ß` 3 字节变 2、`İ`→`i̇` 2 变 3）。
    /// 拿它的 `String.Index` 去切**原串**，句子里一出现这类字符切点就整体错位 ——
    /// 收账批之前 `GROẞE STRAẞE 20 note:x` 的 remainder 是 `GROẞE STRAẞE 2`
    /// （**金额被从数字中间切断**，草稿卡上印 £2.00），而中文那句的备注头上多出半个
    /// UTF-8 序列（乱码）。
    @Test("变长小写字符不许挪动切点")
    func notePriorSurvivesLengthChangingLowercase() {
        let cases: [(String, String?, String)] = [
            ("GROẞE STRAẞE 20 note:x", "x", "GROẞE STRAẞE 20 "),
            ("MAẞE UND GEWICHTE STRAẞE 20 note:x", "x", "MAẞE UND GEWICHTE STRAẞE 20 "),
            ("İ note:x", "x", "İ "),
            ("Tesco 20 note:x", "x", "Tesco 20 "),
            ("在 STRAẞE 买了 20 备注：给小王的", "给小王的", "在 STRAẞE 买了 20 "),
        ]
        for (input, note, remainder) in cases {
            let result = LedgerSentenceRules.notePrior(input)
            if result.note != note {
                Issue.record("备注切错了：[\(input)] → [\(result.note ?? "nil")]")
            }
            if result.remainder != remainder {
                Issue.record("剩下那句切错了：[\(input)] → [\(result.remainder)]")
            }
        }
        // 金额那一格是这条缺陷真正的代价 —— 直接断到底。
        let tokens = LedgerSentenceRules.amountTokens(
            in: LedgerSentenceRules.notePrior("GROẞE STRAẞE 20 note:x").remainder)
        #expect(tokens == ["20"], "德语全大写句子上的金额被切短了")
        // 没有备注标记时 remainder 与入参**逐字节相同**（那条纪律是结构性的）。
        #expect(LedgerSentenceRules.notePrior("GROẞE STRAẞE 20").remainder == "GROẞE STRAẞE 20")
    }
}

// MARK: - ④ 卡名：筛选维与成对闸

@Suite("波 3 收账批 · 卡名")
struct WaveThreeAccountAuditTests {

    /// ⚠️ **长名字优先**：`accountNames()` 按 `foldKey` 升序返回，短名字是长名字的前缀时
    /// 短的必然先命中 —— 而那两张卡的余额是两回事。
    /// 收账批之前「把 Gym Annual 合并到 Gym」筛出来的是 **Gym 自己**，命中 0 笔。
    @Test("账户筛选维取长名字")
    func accountFilterPrefersTheLongerName() {
        let accounts = ["Gym", "Gym Annual"]
        for sentence in ["把 Gym Annual 合并到 Gym", "merge Gym Annual into Gym"] {
            let request = LedgerEditRules.resolve(utterance: sentence, raw: [:],
                                                  categories: [], accounts: accounts)
            #expect(request.account == "Gym Annual", "筛选维取到了短名字")
        }
        // 记 / 查 那两面本来就写了长名优先 —— 三面必须给同一个答案。
        #expect(LedgerSentenceRules.accountPrior("Gym Annual 充了 300", accounts: accounts)
                    == "Gym Annual")
    }

    /// ⭐ **「（卡名）+ 充」的判据里必须真有那张卡。**
    ///
    /// 波 3 那条「卡充」按归一化子串认 ⇒「刷**卡充**电 80」「读**卡充**电器 30」全部命中，
    /// 落进去就是**孤儿充值**：这笔钱退出月合计（`countsTowardSpending` 为假），
    /// 又不进任何一张卡的余额 —— 一笔普通消费从账本上消失，而列表里长得完全正常。
    /// ⇒ 收账批把它从 `kindMarkers` 撤掉，换成 `cardTopUpPrior`（活名单 × 紧跟的「充」）。
    /// ⚠️ 「充了 / 充值」那一族**不受影响**（词表里说得明白的先赢）—— 下面同批钉着。
    @MainActor
    @Test("「卡充」那个形态要认得出卡名才算充值")
    func topUpNeedsACardName() {
        func d(_ text: String) -> LedgerSentenceDraft {
            LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: [],
                                        currencies: ["GBP"], accounts: ["健身卡", "Gym card"],
                                        homeCurrency: "GBP")
        }
        for sentence in ["刷卡充电 80", "买了个读卡充电器 30", "给饭卡充 50"] {
            let draft = d(sentence)
            #expect(draft.kind != .topUp, "一句普通消费被判成了充值")
            #expect(draft.accountName == nil)
        }
        // ⭐ 那条通用词条真的撤干净了（⛔ 别只验 resolve —— 词表还在的话，
        //   任何一个不传 accounts 的调用点照旧中招）。
        #expect(LedgerSentenceRules.kind(for: "刷卡充电 80") == nil)
        #expect(LedgerSentenceRules.kind(for: "买了个读卡充电器 30") == nil)
        // 真正的充值一个都不许丢。
        #expect(d("健身卡充了 300").kind == .topUp)
        #expect(d("健身卡充了 300").accountName == "健身卡")
        #expect(d("每月给健身卡充 300").kind == .topUp, "「（卡名）+ 充」这个形态丢了")
        #expect(d("每月给健身卡充 300").accountName == "健身卡")
        #expect(d("Gym card top up 50").kind == .topUp)
        // ⚠️ 一张卡都没有的账本上，「充了」照旧读得出档位（⛔ 别把这条也掐掉：
        //    名单外的卡由确认表单「去向」里那条「新的卡…」承担，碑在裁定⑯）。
        #expect(LedgerSentenceRules.resolve(utterance: "健身卡充了 500", raw: [:],
                                            homeCurrency: "GBP").kind == .topUp)
    }
}

// MARK: - ⑤ 币种别名：与普通词同形的那几支

@Suite("波 3 收账批 · 币种别名")
struct WaveThreeCurrencyAliasTests {

    /// ⚠️ `extraCurrencyMentions` 自己的收词标准是「要么有货币符号、要么有一个**只可能
    /// 指它**的名字」（`kr` / `$` / `peso` 都因此只收带国名的词组）。
    /// 收账批之前 `rupees` / `dirham` / `rand` 三条违反了它自己那条标准。
    @Test("有歧义的币种别名一律带国名")
    func currencyAliasesAreCountryQualified() {
        // 巴基斯坦/斯里兰卡的卢比不该被记成印度卢比（量级差约 3 倍）。
        #expect(!LedgerQueryRules.mentionsCurrency("INR", in: "dinner 2500 rupees"))
        #expect(LedgerQueryRules.mentionsCurrency("INR", in: "dinner 2500 indian rupees"))
        // 摩洛哥迪拉姆同名。
        #expect(!LedgerQueryRules.mentionsCurrency("AED", in: "50 dirhams"))
        #expect(LedgerQueryRules.mentionsCurrency("AED", in: "50 uae dirham"))
        // 德语的 Rand = 边缘。
        #expect(!LedgerQueryRules.mentionsCurrency("ZAR", in: "der Rand war 20 cm"))
        #expect(LedgerQueryRules.mentionsCurrency("ZAR", in: "200 south african rand"))
        // 既有的那几支一个都不许退步。
        #expect(LedgerQueryRules.mentionsCurrency("THB", in: "在曼谷刷了 1200 泰铢"))
        #expect(LedgerQueryRules.mentionsCurrency("SEK", in: "300 swedish krona"))
    }

    /// ⚠️ 域闸那张 `currencyMarkers` 是**另一张表**（`ambiguousCurrencyCodes` 管不到它 ——
    /// 那张表判的是全大写的 ISO 码，明写着别名不受它约束）。
    /// 收账批之前裸的 `lira`（法语 lire 的简单将来时）与 `rand`（德语的边缘）
    /// 让一句与账本无关的话拿到「有数字 + 有钱的说法」这个域内信号。
    /// ⭐ AW3 ⑳（2026-11-01，AW4-F03）：只断 `!hasAmountShape` 不够 —— 后来的**短句形状**（`hasShortLogShape`）自己就能开闸，
    ///   「il lira 20 pages」修前是一张 £20、商户「il lira」的可确认草稿（拦截词只收了单数 page）。⇒ 同形那两句改断**整道闸**落域外。
    ///   「the brand cost 20」「random 20 things」是 rand 的词边界哨兵（只断 `hasAmountShape`）—— 前一句本来就是一句花销。
    @Test("域闸不收与普通词同形的裸币名（整道闸落域外）")
    func domainGateDropsHomographCurrencyWords() {
        #expect(!AssistantRouterRules.hasAmountShape("il lira 20 pages"))
        #expect(!AssistantRouterRules.hasAmountShape("der Rand war 20 cm"))
        #expect(AssistantRouterRules.decideWithEvidence(utterance: "il lira 20 pages").route == .outOfScope)
        #expect(AssistantRouterRules.decideWithEvidence(utterance: "der Rand war 20 cm").route == .outOfScope)
        // 带国名的写法照旧是钱的形状。
        #expect(AssistantRouterRules.hasAmountShape("200 turkish lira"))
        #expect(AssistantRouterRules.hasAmountShape("200 south african rand"))
        // 既有的符号一族不许退步。
        #expect(AssistantRouterRules.hasAmountShape("Starbucks £4.50"))
        #expect(AssistantRouterRules.hasAmountShape("在曼谷刷了 1200 泰铢"))
        // 反向哨兵（R-Q 那一族的词边界仍在）。
        #expect(!AssistantRouterRules.hasAmountShape("the brand cost 20"))
        #expect(!AssistantRouterRules.hasAmountShape("random 20 things"))
    }
}

// MARK: - ⑥ 详情页那颗批量按钮：撤销凭据

@Suite("波 3 收账批 · 详情页批量打标")
struct WaveThreeMerchantTaxTests {

    /// ⚠️ 那颗按钮上方的碑写着「判据 = AI 那条路的同一份（⛔ 没有第二份）」——
    /// 收账批之前继承的**只有筛选与幂等**，`applyBulkEdit` 的返回值被 `_ =` 丢掉了
    /// ⇒ 一次改掉全时段同商户的 N 笔账，**没有任何撤销入口**。
    /// 这条断的是「那份 payload 拿得到、且它撑得起一条可撤销的流水」。
    @MainActor
    @Test("按商户批量打税务标带得出逐笔撤销凭据")
    func merchantTaxBatchIsUndoable() throws {
        let manager = try auditManager()
        let now = Date()
        var rows: [Transaction] = []
        for index in 0..<3 {
            rows.append(try manager.save(amount: Double(10 + index), currency: "GBP",
                                         merchant: "Waterstones", date: now,
                                         category: "购物",
                                         allowDuplicate: true).transaction)
        }
        // 与 `TransactionDetailView.merchantTaxRequest` 逐字同一份请求。
        let request = LedgerEditRequest(action: .setTaxTag, period: .allTime,
                                        merchant: "Waterstones", targetTaxTag: true)
        let plan = try #require(manager.bulkEditPlan(request))
        #expect(plan.matchedCount == 3)
        let landed = try manager.applyBulkEdit(request)
        #expect(landed.payload.matchedCount == 3)
        #expect(landed.payload.canUndo, "这一次批量打标给不出撤销")
        #expect(landed.payload.restore.count == 3, "逐笔旧值没收进凭据")
        // 流水那一行读的就是这份 payload（`AssistantActionLogView` 靠它渲染撤销按钮）。
        let record = AssistantActionRecord(key: AssistantActionRecord.bulkEditKey,
                                           changes: [], undo: nil, bulk: landed.payload)
        #expect(record.isUndoable, "流水上那一条撤不了")
        #expect(rows.allSatisfy { $0.taxTag == Transaction.taxRelevantTag })
        // 写回去之后那三笔的税务标真的没了（撤销这条路走得通）。
        _ = try manager.applyBulkRestore(landed.payload)
        #expect(rows.allSatisfy { $0.taxTag == nil }, "撤销没把税务标摘干净")
    }
}

// MARK: - ⑦ 结果卡：过滤条件一个都不许省

@Suite("波 3 收账批 · 过滤条件可见")
struct WaveThreeFilterVisibilityTests {

    /// ⭐ `hasFilters` 与结果卡之间此前**没有任何结构联系**（前者全仓只有测试在读），
    /// 于是「加一维就要加一行」全靠人记住 —— `kind` / `settleState` 就是这么漏印了一整轮。
    /// 现在两者共用 `LedgerQueryFilter`，`SmartSettingsView.filterLine` 是对它的穷举 switch
    /// ⇒ **加一个 case 视图当场编译红**。这条只负责钉住「那张枚举确实覆盖了每一维」。
    @Test("每一维过滤都在结果卡的维度清单里")
    func everyFilterDimensionIsListed() {
        #expect(LedgerQueryFilter.allCases.count == 7,
                "过滤维度变了 —— filterLine 那个穷举 switch 要跟着走一遍")
        let full = LedgerQuery(aggregate: .total, period: .thisPeriod,
                               category: "餐饮", currency: "GBP", merchant: "Tesco",
                               kind: .reimbursable, settleState: .outstanding,
                               account: "健身卡",
                               amountAbove: LedgerAmountBound(20, inclusive: false),
                               amountBelow: nil)
        #expect(full.activeFilters == LedgerQueryFilter.allCases,
                "有一维填了却没进清单 —— 它在结果卡上就是看不见的")
        #expect(full.hasFilters)
        let clean = LedgerQuery(aggregate: .total, period: .thisPeriod)
        #expect(clean.activeFilters.isEmpty)
        #expect(!clean.hasFilters)
        // 逐维单独验一次（⛔ 别只验全填那一次：那样漏一维照样绿）。
        #expect(LedgerQuery(aggregate: .total, period: .thisPeriod, kind: .reimbursable)
                    .activeFilters == [.kind])
        #expect(LedgerQuery(aggregate: .total, period: .thisPeriod,
                            settleState: .outstanding).activeFilters == [.settleState])
        #expect(LedgerQuery(aggregate: .total, period: .thisPeriod,
                            amountBelow: LedgerAmountBound(50, inclusive: true))
                    .activeFilters == [.amount])
    }
}
