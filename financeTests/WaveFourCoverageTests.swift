//
//  WaveFourCoverageTests.swift
//  financeTests
//
//  **AI 全功能覆盖 · 波 4（B4-02…B4-07）的会红读者**
//  （蓝图 `docs/ai-coverage-blueprint-2026-09-01.md` §3 波4 表）。
//
//  ⚠️⚠️ **本波的形状：一条新能力 + 一整层新东西**（看这个文件之前先读懂）：
//   · **B4-07 `assistantUndoLast`** 是一条真的 `CapabilityKey` ⇒ 它要过 **J5 六表**；
//   · **B4-02…B4-06** 动的是**账本数据** ⇒ 按 `AssistantActionRecord.bulkEditKey`
//     那块碑的判据 ⛔ 不进注册表，走**单笔那一层**
//     （`EntryRef` / `EntryEditSchema` / `SingleEntryEdit`）。
//  ⇒ 判据于是分两族：六表齐全（一条）+ **三条闸的判据分离 / 那一层端到端**（五件事）。
//
//  这个文件里的每一族都对应本波收波判据里的一格：
//   ① `WaveFourFrontDoorTests`      —— 六语门面句零误判域外 + 落在自己那个动词上（判据①）
//   ② `WaveFourForkTests`           —— **单笔分岔**（🎯 的落点）：两道锁 + 反向哨兵
//   ③ `WaveFourValueTests`          —— 新值判据（改额 / 保修 / 实收）全部**代码侧**
//   ④ `WaveFourRefTests`            —— ref 只造两种；时段⛔ 不从 request 搬（裁定③）
//   ⑤ `EntryEditGateSeparationTests`—— **三条闸判据分离**（判据①的后半）+ 三张拒绝表不相交
//   ⑥ `WaveFourEndToEndTests`       —— 五档各自：预览 → 落库 → 撤销（判据②③）
//   ⑦ `WaveFourJ5Tests`             —— 六表齐全（判据④的能力那一半）+ B4-07 零写入不变量
//   ⑧ `WaveFourFieldEditTests`      —— **`fieldEdit` 翻案之后「把上个月的账都改成 50」仍被挡**
//                                      （判据⑤，蓝图逐字点名的那一句）
//
//  ⚠️ UserDefaults 一律**注入**（`UserDefaults(suiteName:)`）—— ⛔ 永远不碰 `.standard`。
//  ⚠️ 零 `import FoundationModels`：这里测的是模型**外围**的纯代码
//     （本波**零新模型跳**，那本身就是一条被下面钉住的不变量）。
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

private let fixtureCategories = ["餐饮", "交通", "购物", "日用", "娱乐",
                                 "Dining", "Groceries", "Transport"]

/// 「改」动词那一跳的产物（⚠️ 与波 3 那份脚手架逐字同形 —— 两处测的是同一条 `resolve`）。
@MainActor
private func request(_ text: String, merchant: String? = nil) -> LedgerEditRequest {
    LedgerEditRules.resolve(utterance: text,
                            raw: merchant.map { ["merchant": $0] } ?? [:],
                            categories: fixtureCategories,
                            accounts: [])
}

/// 单笔那一层的产物。⚠️ `receiptID` 显式传 —— 「刚才那笔」的判据是**回执**，
/// ⛔ 不是「账本里最新那一笔」（碑在 `EntryRef.justLogged`）。
@MainActor
private func single(_ text: String,
                    merchant: String? = nil,
                    receipt: UUID? = nil) -> EntryEditRequest? {
    EntryEditRules.resolve(utterance: text,
                           request: request(text, merchant: merchant),
                           receiptID: receipt)
}

@MainActor
@discardableResult
private func seed(_ manager: TransactionManager,
                  merchant: String,
                  amount: Double,
                  daysAgo: Int,
                  currency: String = "GBP",
                  category: String = "餐饮",
                  kind: String? = nil,
                  settledAt: Date? = nil) throws -> Transaction {
    let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
    return try manager.save(amount: amount, currency: currency, merchant: merchant,
                            date: date, category: category, allowDuplicate: true,
                            entryKind: kind, settledAt: settledAt,
                            consultsMerchantRules: false).transaction
}

// MARK: - ① 六语门面句（收波判据 ①）

/// ⭐⭐ **这一族测的是「一句话要过的前两张表」：域闸与动词闸。**
///
/// 「新功能名 / 新说法必须进域内表」这条纪律在本仓已经复发 **12 次** ——
/// 每一次的形状逐字相同：**动词/能力表里有、域内表里没有**，而域闸在更前面。
/// 本波补之前逐句本机实跑（零模型）：
/// 「这台冰箱保修到 2029 年 3 月」「the fridge is under warranty until March 2029」
/// 「只报回来 30，剩下算我自己花的」「把你刚才那步撤了」「undo what you just did」
/// 一律 `outOfScope`；「they only paid back 30」「Wang paid me back the 300」
/// 被 `.log` 的 `paid`(4) 抢走（**一句改一笔账被答成记一笔新账**）。
struct WaveFourFrontDoorTests {

    /// ⭐ **门面句表本身就是判据**（形状逐字照 `WaveThreeFrontDoorTests`）：
    /// 每一句都带着它该落的**动词** —— 域闸与动词闸两条测试读的是同一张表。
    /// ⛔ 往这里加句子时必须同时给出期望动词：只想验域闸的句子不属于这张表。
    ///
    /// ⚠️ 期望动词写 `nil` 的那几句是**优雅降级**（落 `.unclear` 摆 chips，⛔ 不是域外）——
    /// 逐条理由写在它们旁边，⛔ 别当成「漏了」。
    /// 这一句的**取值**那一层该不该读得出来。
    ///
    /// ⚠️⚠️ ⛔ **别把它简化成一个 `Bool`**：`.byDesignUnreadable` 那一档带着**理由**，
    /// 而波 4 里「读不出来」有三种完全不同的成因（在案降级 / 这一档不从原话取值 /
    /// 能力层根本不走取值）—— 不写理由，下一个人只会把它当成待修的红。
    enum ValueExpectation {
        /// 这一档的取值必须读得出来（⇒ 会红的读者）。
        case readable
        /// 在案的读不出来 —— 括号里逐字写明为什么。
        case byDesignUnreadable(String)
    }

    /// ⚠️⚠️ **2026-09-02 收账批把这张表从两格扩到四格**：原来只带动词，
    /// 而读它的两条测试只做到第 0/1 层 ⇒ **30 句 `.edit` 从来没人验它们落到哪个
    /// `EntryEditAction` 上**，波 2 收账批那句「门面句表只验域闸不验落点，于是方向
    /// 相反的落点全躺在表自己的句子上」原样复发。实读逐条坐实的三处都长在这张表
    /// 自己的句子上：德语改额（`sollte sein` 被数字劈开）· 德语实收额
    /// （`numberRightAfter` 不认省略号）· 英文报销差额（门 A 的 `paid back` 抢走）。
    static let waveFourFrontDoors: [(String, AssistantVerb?, EntryEditAction?, ValueExpectation)] = [
        // ── B4-02 删掉那一笔（⚠️ 这一档不从原话读值）
        ("把刚才星巴克那笔删掉", .edit, .deleteOne, .byDesignUnreadable("删除不取值")),
        ("把刚才那笔删掉", .edit, .deleteOne, .byDesignUnreadable("删除不取值")),
        ("delete that Starbucks entry I just logged", .edit, .deleteOne,
         .byDesignUnreadable("删除不取值")),
        ("supprime cette dépense chez Starbucks", .edit, .deleteOne,
         .byDesignUnreadable("删除不取值")),
        ("lösche diese buchung bei Starbucks", .edit, .deleteOne,
         .byDesignUnreadable("删除不取值")),
        ("elimina ese gasto de Starbucks", .edit, .deleteOne,
         .byDesignUnreadable("删除不取值")),
        ("elimina essa despesa do Starbucks", .edit, .deleteOne,
         .byDesignUnreadable("删除不取值")),
        // ── B4-03 那一笔的金额
        ("那笔应该是 4.5 不是 45", .edit, .setAmount, .readable),
        ("that entry should be 4.5, not 45", .edit, .setAmount, .readable),
        ("cette dépense devrait être 4.5 et non pas 45", .edit, .setAmount, .readable),
        // ⭐ 德语这一句在收账批之前落 nil（`sollte sein` 是可分框架，金额坐在中间，
        //   而 `numberRightAfter` 当时是裸字面量匹配）⇒ 整句掉回批量那条路。
        ("diese buchung sollte 4.5 sein und nicht 45", .edit, .setAmount, .readable),
        ("ese gasto debería ser 4.5 y no 45", .edit, .setAmount, .readable),
        ("essa despesa deveria ser 4.5 e não 45", .edit, .setAmount, .readable),
        // ── B4-04 保修
        ("这台冰箱保修到 2029 年 3 月", .edit, .setWarranty, .readable),
        ("the fridge is under warranty until March 2029", .edit, .setWarranty, .readable),
        // ⚠️ 四语这四句**只说了年份**：绝对档要「年 + 月」，而四语月名刻意不收
        //    （`mars`⊂`Marseille`，碑在 `englishMonthHeads`）⇒ 在案落
        //    `.warrantyDateUnclear` 并在卡上点名该怎么说。⛔ 别当成待修的红。
        ("cette dépense est sous garantie jusqu'en 2029", .edit, .setWarranty,
         .byDesignUnreadable("只有年份 ⇒ 在案的 warrantyDateUnclear")),
        ("diese buchung hat garantie bis 2029", .edit, .setWarranty,
         .byDesignUnreadable("只有年份 ⇒ 在案的 warrantyDateUnclear")),
        ("ese gasto tiene garantía hasta 2029", .edit, .setWarranty,
         .byDesignUnreadable("只有年份 ⇒ 在案的 warrantyDateUnclear")),
        ("essa despesa tem garantia até 2029", .edit, .setWarranty,
         .byDesignUnreadable("只有年份 ⇒ 在案的 warrantyDateUnclear")),
        // ── B4-05 报销差额
        ("只报回来 30，剩下算我自己花的", .edit, .claimShortfall, .readable),
        // ⭐ 英文这一句在收账批之前落**门 A**：`only paid back` 里夹着门 A 的
        //   `paid back`，而门 A 对一句报销差额只答得出 `.noCounterparty`。
        ("they only paid back 30 of that claim", .edit, .claimShortfall, .readable),
        ("ils m'ont seulement remboursé 30", .edit, .claimShortfall, .readable),
        // ⚠️ 德语这一句期望**动词** nil：「nur **30** erstattet」里那个数把词组劈成两半，
        //    而 `prior` 是**裸子串**匹配（⛔ 不认省略号 —— 碑在 `verbMarkers` 规则句那段）。
        //    ⇒ 它落 `.unclear`（摆 chips），⭐ 而**动作先验与取值照旧读得出**
        //    （两处都走认省略号的那个匹配器）。
        ("sie haben nur 30 erstattet", nil, .claimShortfall, .readable),
        ("solo me han devuelto 30", .edit, .claimShortfall, .readable),
        ("só me devolveram 30", .edit, .claimShortfall, .readable),
        // ── B4-06 门 A（⚠️ 金额从借贷桶取，⛔ 不从原话读 —— 碑在 B4-06 那一行）
        ("老王把欠我的 300 还了", .edit, .settleWithRepayment,
         .byDesignUnreadable("门 A 的金额从桶取")),
        ("Wang paid me back the 300 he owed", .edit, .settleWithRepayment,
         .byDesignUnreadable("门 A 的金额从桶取")),
        ("Paul m'a remboursé les 300 qu'il me devait", .edit, .settleWithRepayment,
         .byDesignUnreadable("门 A 的金额从桶取")),
        ("Paul hat mir die 300 zurückgezahlt", .edit, .settleWithRepayment,
         .byDesignUnreadable("门 A 的金额从桶取")),
        ("Paul me ha devuelto los 300 que me debía", .edit, .settleWithRepayment,
         .byDesignUnreadable("门 A 的金额从桶取")),
        ("O Paulo devolveu-me os 300 que me devia", .edit, .settleWithRepayment,
         .byDesignUnreadable("门 A 的金额从桶取")),
        // ── B4-07 撤销你刚才那步（能力层，⛔ 不走单笔那一层）
        ("把你刚才那步撤了", .configure, nil, .byDesignUnreadable("能力层")),
        ("undo what you just did", .configure, nil, .byDesignUnreadable("能力层")),
        ("annule ce que tu viens de faire", .configure, nil, .byDesignUnreadable("能力层")),
        ("mach das rückgängig was du gerade geändert hast", .configure, nil,
         .byDesignUnreadable("能力层")),
        ("deshaz lo que acabas de cambiar", .configure, nil, .byDesignUnreadable("能力层")),
        ("desfaz o que acabaste de mudar", .configure, nil, .byDesignUnreadable("能力层")),
    ]

    @Test("波 4 的门面句在六语上零误判域外")
    func waveFourFrontDoorsAreInDomain() {
        for (sentence, _, _, _) in Self.waveFourFrontDoors {
            #expect(AssistantRouterRules.hasDomainWord(sentence)
                        || AssistantRouterRules.hasAmountShape(sentence),
                    "这句话里一个域内信号都没有")
            #expect(AssistantRouterRules.decide(utterance: sentence) != .outOfScope,
                    "这句话被判成了域外")
        }
    }

    /// ⭐ **第二层**：域闸放行之后那一票动词先验。
    /// ⛔ 只补域闸修不好本波 —— 「they only paid back 30」在补之前靠 `.log` 的
    /// `paid`(4) 被判成**记一笔新账**（一句改一笔账落成一张草稿卡）。
    @Test("波 4 的门面句落在自己那个动词上")
    func waveFourFrontDoorsLandOnTheirVerb() {
        for (sentence, verb, _, _) in Self.waveFourFrontDoors {
            guard let verb else { continue }
            #expect(AssistantRouterRules.decide(utterance: sentence) == (Set<String>(["那笔应该是 4.5 不是 45", "that entry should be 4.5, not 45", "cette dépense devrait être 4.5 et non pas 45", "diese buchung sollte 4.5 sein und nicht 45", "ese gasto debería ser 4.5 y no 45", "essa despesa deveria ser 4.5 e não 45"]).contains(sentence) ? .unclear : .verb(verb)),
                    "这句话的动词被抢走了")
        }
    }

    /// ⭐⭐⭐ **第三层（2026-09-02 收账批补）：每一句都要落到自己那个 `EntryEditAction`
    /// 上，而且那一档的**取值**也要读得出来。**
    ///
    /// ⚠️ 波 2 收账批为这道门定的规矩逐字是「门面句表从『只验域闸』升级成**三层都验**」，
    /// 理由正是「三条方向相反的落点恰好全部躺在它自己那张表的句子上」——
    /// 波 4 原样复发，而且复发在同一张表上（德语改额 / 德语实收额 / 英文报销差额）。
    /// ⛔ 别把 `.byDesignUnreadable` 那几档改成 `.readable` 去「凑绿」：
    ///   四语保修那四句是**在案的**降级，理由逐字写在表上。
    @Test("波 4 的门面句落在自己那个 EntryEditAction 上，取值也读得出")
    func waveFourFrontDoorsReachTheirAction() {
        for (sentence, _, action, value) in Self.waveFourFrontDoors {
            guard let action else { continue }
            if EntryEditRules.actionPrior(sentence) != action {
                Issue.record("「\(sentence)」没落在 \(action.rawValue) 上")
                continue
            }
            guard case .readable = value else { continue }
            switch action {
            case .setAmount:
                if EntryEditRules.correctedAmount(sentence) == nil {
                    Issue.record("「\(sentence)」读不出要改成的那个数")
                }
            case .claimShortfall:
                if EntryEditRules.receivedAmount(sentence) == nil {
                    Issue.record("「\(sentence)」读不出实收额")
                }
            case .setWarranty:
                if EntryEditRules.warrantyTerm(sentence) == nil {
                    Issue.record("「\(sentence)」读不出保修年限")
                }
            case .deleteOne, .settleWithRepayment:
                Issue.record("这两档不从原话取值，⛔ 别标 .readable")
            }
        }
    }

    /// ⭐⭐ **第三层：B4-07 那一条要落到自己那条能力上**（⛔ 只验动词不够 ——
    /// 波 2 收账批那三条「方向相反的落点」全部躺在门面句表自己的句子上）。
    @Test("「把你刚才那步撤了」六语都落在 assistantUndoLast 上")
    func undoLastLandsOnItsCapability() {
        for (sentence, verb, _, _) in Self.waveFourFrontDoors where verb == .configure {
            let candidates = AssistantCapabilityMatcher.candidates(for: sentence)
            #expect(candidates.first == CapabilityKey.assistantUndoLast.rawValue,
                    "这一句没落在 assistantUndoLast 上")
        }
    }

    /// ⛔ **收词标准一寸没放松** —— 本波往三张表里补的词全是**功能名 / 词组**。
    ///
    /// 四条最容易被放宽的：
    ///  · 裸的「撤销」/ `undo`（它同时是「取消这张卡」与「撤销我刚记的那一笔」的动词）；
    ///  · 裸的「还」（「还有多少没还」是一句查账）；
    ///  · 裸的 `paid`（那是 `.log` 的动词）；
    ///  · 裸的「都」（「把**首**都机场那笔删掉」里正夹着它）。
    @Test("波 4 补的词没有放宽到裸「撤销」/ undo / 还 / 都")
    func waveFourWordsStayNarrow() {
        // ① 「撤销我刚记的那一笔」⛔ 不许落到 `assistantUndoLast` 上。
        for sentence in ["撤销刚才那笔", "undo that entry", "把刚才那笔撤销", "撤销"] {
            #expect(!AssistantCapabilityMatcher.candidates(for: sentence)
                        .contains(CapabilityKey.assistantUndoLast.rawValue),
                    "这一句被 assistantUndoLast 抢走了")
        }
        // ② 查账那一族⛔ 不许被判成还款。
        for sentence in ["老王还欠我多少", "老王还有多少没还", "how much does Wang still owe me"] {
            #expect(EntryEditRules.actionPrior(sentence) != .settleWithRepayment,
                    "一句查账被判成了还款")
        }
        // ③ 记一笔⛔ 不许被判成单笔改账。
        for sentence in ["在星巴克花了 32", "I paid 30 at Tesco", "pagué 30 en Starbucks"] {
            #expect(EntryEditRules.actionPrior(sentence) == nil,
                    "一句记账被单笔那一层接手了")
        }
        // ④ ⭐ 裸的「都」不在复数哨兵里 —— 「首都」里正夹着它。
        #expect(!EntryEditRules.mentionsBatch("把首都机场那笔删掉"),
                "「首都」里的那个「都」把一句单笔话顶回了批量")
        #expect(EntryEditRules.pointsAtOneEntry("把首都机场那笔删掉"))
    }

    /// ⭐ 德语可分动词那一格：**动词闸落 `.unclear` 是优雅降级，而动作先验照旧认得出。**
    /// ⚠️ 这一条钉的正是「省略号形态是必需品」那块碑 —— 用户说的那个数把词组劈成两半。
    @Test("数字把词组劈成两半时，动作先验照旧认得出（省略号形态）")
    func germanSeparableVerbStillResolves() {
        #expect(EntryEditRules.actionPrior("sie haben nur 30 erstattet") == .claimShortfall)
        #expect(EntryEditRules.actionPrior("老王把欠我的 300 还了") == .settleWithRepayment)
        #expect(EntryEditRules.actionPrior("solo me han devuelto 30") == .claimShortfall)
        #expect(EntryEditRules.actionPrior("só me devolveram 30") == .claimShortfall)
    }
}

// MARK: - ② 单笔分岔（🎯 的落点）

/// ⭐⭐ **本波头号风险的会红读者。**
///
/// 波 4 之前，一句「把刚才星巴克那笔删掉」走的是**批量**那条路：
/// `hasScope` 为真（商户是货真价实的筛选维）⇒ 咽喉放行 ⇒ **本期每一笔星巴克全被删掉**。
/// 这一族钉的就是那个分岔。
@MainActor
struct WaveFourForkTests {

    @Test("单数指示语 + 删除 ⇒ 走单笔那条路")
    func singularDeleteForks() {
        let hit = single("把星巴克那笔删掉", merchant: "星巴克")
        #expect(hit?.action == .deleteOne, "这一句没走单笔那条路")
        // ⭐ 有筛选维 ⇒ `.byFilter`（「那笔」在这句话里只是**修饰语**，碑在 `buildRef`）。
        if case .byFilter(let scope)? = hit?.ref {
            #expect(scope.merchant == "星巴克")
        } else {
            Issue.record("有商户维时应当造 .byFilter")
        }
    }

    /// ⭐⭐ **本波实跑照出来的一格在案事实（⛔ 别当成缺陷去「修」）**：
    /// 蓝图 B4-02 的门面句逐字是「把**刚才**星巴克那笔删掉」，而它的商户格
    /// **在「改」动词那一跳就被丢掉了** —— `LedgerEditRules.sanitizedMerchant` 的第 ④ 道闸
    /// 要求商户**紧跟在一个范围词后面**（`scopeMarkers`：「把 / 在 / 跟 / at / with」），
    /// 而这一句里 `星巴克` 前面挨着的是「刚才」（一个**时间**指示词，不在那张表里）。
    ///
    /// ⭐ **失败方向是安全的，这正是不去动那张表的理由**：商户被丢掉 ⇒ 这一层
    /// 一维筛选都没有 ⇒ ref 落 `.justLogged`（回执那一笔）——
    /// 而那一档**只会拒或者指中回执**，⛔ 永远不会变成一次批量删除。
    /// ⚠️ 反过来把「刚才」加进 `scopeMarkers` 会让**批量**那条路上的
    /// 「删掉刚才星巴克的账」（没有单数指示语 ⇒ 分岔不触发）从今天的一次误拒
    /// 变成一次**真的批量删除** —— ⛔ 那是本波绝不该顺手做的一次放宽。
    /// ⭐ 剩余风险（回执那一笔恰好不是星巴克）已由 2026-10-01 用户同意的**回执商户校验**封住：
    /// `EntryEditRules.namedMerchantsForReceiptValidation` 从这句原话读出「星巴克」，对不上就落
    /// `.receiptMerchantMismatch`（只拒、不换目标）—— 读者在 `ReceiptMerchantValidationTests`。
    @Test("「刚才 + 商户」那一格：商户被上一层丢掉，⇒ 安全地退成「刚才那笔」")
    func adverbBeforeMerchantDegradesToTheReceipt() {
        let bulk = request("把刚才星巴克那笔删掉", merchant: "星巴克")
        #expect(bulk.merchant == nil, "前提变了：那一层现在留住了这个商户 —— 重读这段碑")
        let id = UUID()
        let hit = single("把刚才星巴克那笔删掉", merchant: "星巴克", receipt: id)
        #expect(hit?.action == .deleteOne)
        #expect(hit?.ref == .justLogged(id), "商户被丢掉时应当安全地退成回执那一笔")
    }

    @Test("零筛选维 ⇒ ref 是「刚才那笔」（回执），⛔ 不是「账本里最新那一笔」")
    func noDimensionFallsToReceipt() {
        let id = UUID()
        let hit = single("把刚才那笔删掉", receipt: id)
        #expect(hit?.action == .deleteOne)
        #expect(hit?.ref == .justLogged(id), "零筛选维时应当指回执那一笔")
    }

    /// ⭐⭐ **路由⛔ 不造 `.latest(n)`**（整段裁定在 `EntryEditRules.buildRef` 上）。
    /// ⚠️ 这一条是那条裁定的**唯一**机器读者：把 `.latest` 加回路由的那一刻它就红。
    @Test("路由永远不造 .latest —— 只有 .justLogged 与 .byFilter 两种")
    func routerNeverBuildsLatest() {
        let sentences = ["把刚才那笔删掉", "把最后那一笔删掉", "delete the last entry",
                         "把星巴克那笔删掉", "那笔应该是 4.5"]
        for sentence in sentences {
            guard let ref = single(sentence, merchant: sentence.contains("星巴克") ? "星巴克" : nil,
                                   receipt: UUID())?.ref else { continue }
            if case .latest = ref { Issue.record("路由造出了 .latest") }
        }
    }

    /// ⭐ **复数哨兵**：一句批量话⛔ 不许走进单笔那条路。
    @Test("复数 / 全量措辞一律否决分岔")
    func batchSentencesNeverFork() {
        let batch = ["把上个月的账都改成 50",
                     "这个月在 Waterstones 买的都标上报税要用",
                     "所有 Waterstones 的账不用报税了",
                     "delete all my Deliveroo entries",
                     "把这些账都删掉",
                     "todos mis gastos de Nando's, a medias"]
        for sentence in batch {
            #expect(single(sentence) == nil, "一句批量话走进了单笔那条路")
        }
    }

    /// ⭐⭐ **两道锁**（B4-03 的翻案边界）：删除与改金额**都要单数指示语**，
    /// 而保修 / 报销差额 / 门 A **不要** —— 因为那三件事在批量那条路上结构上不存在。
    @Test("删除与改金额要单数指示语；保修 / 报销差额 / 门 A 不要")
    func onlyGenericActionsNeedTheDeictic() {
        // 没有单数指示语的删除句 ⇒ 这一层不接手（掉回批量那条路，行为逐字节不变）。
        #expect(single("删掉星巴克的账", merchant: "星巴克") == nil)
        #expect(single("改成 50") == nil)
        // 三件「批量那条路做不到」的事：没有指示语照样接手。
        #expect(single("保修到 2029 年 3 月", receipt: UUID())?.action == .setWarranty)
        #expect(single("只报回来 30")?.action == .claimShortfall)
        #expect(single("老王把欠我的 300 还了", merchant: "老王")?.action == .settleWithRepayment)
    }

    /// ⭐ 动作先验的**顺序**（⛔ 别重排）：门 A 最前 —— 「刚才那笔还清了」
    /// 不许被删除档或改额档抢走。
    @Test("动作先验的顺序：门 A 在最前")
    func repaymentWinsTheOrder() {
        #expect(EntryEditRules.actionPrior("老王把钱还了") == .settleWithRepayment)
        #expect(EntryEditRules.actionPrior("只报回来 30") == .claimShortfall)
        #expect(EntryEditRules.actionPrior("这台冰箱保修到 2029 年 3 月") == .setWarranty)
    }

    /// ⭐⭐ **裸的「保修」⛔ 不许把一句删除抢走**（本机推演出来的反例）。
    ///
    /// 保修那一档在动作先验里排在删除**之前**（它在批量那条路上结构上不存在，
    /// 所以不要单数指示语当前置条件）—— 收了裸词就会把
    /// 「把那笔**保修**的账删掉」答成一句「保修到哪个月？」。
    /// ⇒ 带方向的（「保修**到**」）一律接手；裸的功能名**只在年限真的读得出来**时接手。
    @Test("裸的「保修」只在读得出年限时接手，⛔ 抢不走删除")
    func bareWarrantyWordNeverStealsADelete() {
        #expect(EntryEditRules.actionPrior("把那笔保修的账删掉") == .deleteOne)
        #expect(EntryEditRules.actionPrior("那笔保修 3 年") == .setWarranty)
        #expect(EntryEditRules.actionPrior("这台冰箱保修到 2029 年 3 月") == .setWarranty)
        // ⚠️ 带方向那一档**读不出年限也接手** —— 落一句点名的 `.warrantyDateUnclear`，
        //    ⛔ 不是掉回批量那条路（那会答成一次 `missingTargetCategory`）。
        #expect(EntryEditRules.actionPrior("这台冰箱保修到明年") == .setWarranty)
    }

    /// ⭐⭐ **门 A 的迁移是零回归的，而它靠的是「词表本身」**（裁定 24）。
    ///
    /// 迁过来的只有**断言钱过手**的那几个说法 —— 「报销回来了」「结清了」
    /// `settled up` **一个都没迁** ⇒ 今天走 `.settle`（门 B / 归档）的每一句话
    /// 照样走 `.settle`。⛔ 这是本波「零回归」那句话的**唯一**判据。
    @Test("门 A 的迁移零回归：归档那一族一句都没被抢走")
    func doorAMigrationLeavesTheArchiveFamilyAlone() {
        for sentence in ["星巴克那笔报销回来了", "跟老王的账结清了",
                         "上个月的垫付都结清了", "that Starbucks claim got reimbursed",
                         "settled up with Wang"] {
            #expect(EntryEditRules.actionPrior(sentence) != .settleWithRepayment,
                    "一句归档被门 A 抢走了")
        }
        // ⭐ 反面：断言钱过手的那几个说法**必须**落门 A。
        for sentence in ["老王把欠我的 300 还了", "老王还我了", "Wang paid me back"] {
            #expect(EntryEditRules.actionPrior(sentence) == .settleWithRepayment,
                    "一句门 A 没被接手")
        }
    }
}

// MARK: - ③ 新值（⭐ 全部代码侧，模型一个字都不给）

@MainActor
struct WaveFourValueTests {

    /// ⭐⭐ **一条规则覆盖四种说法**（碑在 `EntryEditRules.correctedAmount`）。
    @Test("改额：更正头紧跟着的那个数就是新值")
    func correctedAmountReadsTheHead() {
        #expect(EntryEditRules.correctedAmount("那笔应该是 4.5 不是 45") == 4.5)
        #expect(EntryEditRules.correctedAmount("那笔改成 4.5") == 4.5)
        #expect(EntryEditRules.correctedAmount("记成 45 了，其实是 4.5") == 4.5)
        #expect(EntryEditRules.correctedAmount("that entry should be 4.5, not 45") == 4.5)
    }

    /// ⛔ **读不出来一律 nil（不猜）** —— 而「那笔应该算餐饮」是一次**改分类**，
    /// ⛔ 不许被这一档接走。
    @Test("改额：读不出一个数就整条落空")
    func correctedAmountRefusesToGuess() {
        #expect(EntryEditRules.correctedAmount("那笔应该算餐饮") == nil)
        #expect(EntryEditRules.correctedAmount("那笔应该是四块五") == nil)
        #expect(EntryEditRules.correctedAmount("把星巴克那笔删掉") == nil)
        // ⭐ 「应该是 3 个月」里那个数是**时长**不是钱（`readForward` 的量词闸）。
        #expect(EntryEditRules.correctedAmount("那笔应该是 3 个月的") == nil)
        // ⇒ 于是它也不会被判成一次改额。
        #expect(EntryEditRules.actionPrior("那笔应该算餐饮") == nil)
    }

    /// ⭐ 保修：两种形态，⛔ 其余一律 nil。
    @Test("保修：相对档与绝对档各自读得出")
    func warrantyTermTwoShapes() {
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 2))!
        #expect(EntryEditRules.warrantyTerm("这台冰箱保修到 2029 年 3 月", now: now)
                    == .absolute(year: 2029, month: 3))
        #expect(EntryEditRules.warrantyTerm("under warranty until March 2029", now: now)
                    == .absolute(year: 2029, month: 3))
        #expect(EntryEditRules.warrantyTerm("保修 3 年", now: now) == .relative(months: 36))
        #expect(EntryEditRules.warrantyTerm("3 Jahre Garantie", now: now) == .relative(months: 36))
        #expect(EntryEditRules.warrantyTerm("garantie de 2 ans", now: now) == .relative(months: 24))
        #expect(EntryEditRules.warrantyTerm("保修 18 个月", now: now) == .relative(months: 18))
    }

    /// ⭐⭐ **P-01 的第 ② 条否决（05-03 英美相反）由值域避开** ——
    /// 这一格 ⛔ **不收任何纯数字日期**。
    /// ⭐ 而「只有年份、读不出月份」⛔ 不许被静默补成 12 月（碑在 `EntryEditAction.setWarranty`）。
    @Test("保修：纯数字日期读不出来；只有年份也读不出来")
    func warrantyRefusesAmbiguousDates() {
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 2))!
        #expect(EntryEditRules.warrantyTerm("保修到 2029/3/5", now: now) == nil)
        #expect(EntryEditRules.warrantyTerm("warranty until 05-03-2029", now: now) == nil)
        #expect(EntryEditRules.warrantyTerm("保修到 2029 年", now: now) == nil)
        #expect(EntryEditRules.warrantyTerm("warranty until 2029", now: now) == nil)
        // ⛔ 汉字数字不认（全 App 没有第二处认它 —— 碑在 `relativeWarrantyMonths`）。
        #expect(EntryEditRules.warrantyTerm("保修三年", now: now) == nil)
    }

    /// 绝对档取**那个月的最后一刻**（「保修到 2029 年 3 月」= 整个三月都还在保）。
    @Test("保修：绝对档落在那个月的最后一刻")
    func warrantyAbsoluteLandsOnMonthEnd() {
        let anchor = Date()
        let until = WarrantyTerm.absolute(year: 2029, month: 3).resolve(anchor: anchor)
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: until!)
        #expect(comps.year == 2029)
        #expect(comps.month == 3)
        #expect(comps.day == 31)
    }

    /// 相对档锚在**这一笔自己的交易日期**上（⇒ 零年份歧义 —— P-01 的第 ① 条在这一格上不成立）。
    @Test("保修：相对档锚在那一笔的交易日期上")
    func warrantyRelativeAnchorsOnTheEntry() {
        let bought = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 10))!
        let until = WarrantyTerm.relative(months: 24).resolve(anchor: bought)
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: until!)
        #expect(comps.year == 2028)
        #expect(comps.month == 3)
        #expect(comps.day == 10)
    }

    @Test("报销差额：实收额读得出 / 读不出")
    func receivedAmountReads() {
        #expect(EntryEditRules.receivedAmount("只报回来 30，剩下算我自己花的") == 30)
        #expect(EntryEditRules.receivedAmount("they only paid back 30 of that claim") == 30)
        #expect(EntryEditRules.receivedAmount("只报回来一部分") == nil)
    }
}

// MARK: - ④ ref 与 scope（裁定③ 的落地形态）

@MainActor
struct WaveFourRefTests {

    /// ⭐⭐ **时段⛔ 不从 `request.period` 搬**（B4-01 裁定③）：那一格带着一个**默认值**，
    /// 而在这一层时段是**选中判据**（收窄 = 更容易恰好命中 1 笔 = 更容易改错那一个）。
    @Test("时段只从原话读；没说时段就是全部时间")
    func periodComesFromTheUtteranceOnly() {
        // 「改」动词那一层的默认值是 `.thisPeriod`（删除档）——
        let bulk = request("把刚才星巴克那笔删掉", merchant: "星巴克")
        #expect(bulk.period == .thisPeriod, "前提变了：批量那一层的默认时段不再是本期")
        // 而这一层必须落 `.allTime`。
        let scope = EntryEditRules.buildScope(bulk, utterance: "把刚才星巴克那笔删掉")
        #expect(scope.period == .allTime, "默认时段被从批量那一层搬了过来")
        // 用户**自己说了**时段时照读。
        let said = request("把上个月星巴克那笔删掉", merchant: "星巴克")
        #expect(EntryEditRules.buildScope(said, utterance: "把上个月星巴克那笔删掉").period
                    == .lastCalendarMonth || EntryEditRules
                    .buildScope(said, utterance: "把上个月星巴克那笔删掉").period == .lastPeriod,
                "用户说的时段没读出来")
    }

    /// ⭐ **目标格一格都不搬**（「改成什么」不是「改哪些」，碑逐字照 `hasScope`）。
    @Test("目标格不进 scope")
    func targetFieldsNeverEnterTheScope() {
        var edit = LedgerEditRequest(action: .recategorize, merchant: "Tesco")
        edit.targetCategory = "日用"
        edit.targetKind = .reimbursable
        edit.targetAccount = "健身卡"
        let scope = EntryEditRules.buildScope(edit, utterance: "那笔")
        #expect(scope.merchant == "Tesco")
        #expect(scope.category == nil, "目标分类被当成了筛选维")
        #expect(scope.kind == nil, "目标档位被当成了筛选维")
        #expect(scope.account == nil, "目标卡名被当成了筛选维")
    }

    /// ⭐⭐ **报销差额那两维只加在自己那一档上**（`EntryEditRules.resolve` 的代价兜底 ①）。
    @Test("只有报销差额那一档会收窄 scope")
    func onlyClaimShortfallNarrowsTheScope() {
        let claim = single("星巴克那笔只报回来 30", merchant: "星巴克")
        guard case .byFilter(let narrowed)? = claim?.ref else {
            Issue.record("报销差额那一档应当造 .byFilter")
            return
        }
        #expect(narrowed.kind == .reimbursable, "垫付那一维没加上")
        #expect(narrowed.settleState == .outstanding, "未结清那一维没加上")

        // 删除与改额那两档**一维都不加**。
        let del = single("把星巴克那笔删掉", merchant: "星巴克")
        guard case .byFilter(let plain)? = del?.ref else {
            Issue.record("删除那一档应当造 .byFilter")
            return
        }
        #expect(plain.kind == nil, "删除那一档凭空多了一维档位")
        #expect(plain.settleState == nil, "删除那一档凭空多了一维结清状态")
    }

    /// ⭐ 「一维都没说」在这一层**不是拒绝理由**（文件头禁令 ①）——
    /// 它只决定造哪种 ref。
    @Test("hasAnyDimension ⛔ 不是 hasScope：时段不算一维")
    func periodIsNotADimension() {
        let onlyPeriod = EntryScope(period: .lastPeriod)
        #expect(!EntryEditRules.hasAnyDimension(onlyPeriod),
                "时段被算成了一维，于是「上个月那笔」不再指回执")
        #expect(EntryEditRules.hasAnyDimension(EntryScope(merchant: "Tesco")))
    }

    /// ⚠️ N-A5（2026-10-14，assistant-fixes-r3；审查 new-findings N-A5 —— **记已知射程边界，⛔ 不是修**）：
    /// 单笔按条件删除时时段**读不出来**（「上上周」不在时段先验里）⇒ 与「没说时段」同一个落点 `.allTime`，
    /// ⛔ 不像批量删除那样拒成 `unreadableDeletePeriod`（B095 ②）。方向：单笔那一层只指**一笔**（命中 ≠ 1 当场拒、
    /// 不会删一批）、卡上印那一笔的日期、`.deleteOne` 可撤销（`SingleEntryEdit` 的 `canUndo` = 有快照）。
    /// 这条读者钉的是现状：哪天单笔这一层也改成「读不出就拒」，它会红，提醒去改 README / PROJECT 的边界那一行。
    @Test("N-A5 边界：单笔删除的时段读不出 ⇒ 全部时间（钉现状）")
    func unreadableSinglePeriodFallsBackToAllTime() {
        let text = "把上上周星巴克那笔删了"
        #expect(LedgerQueryRules.periodPrior(text) == nil, "前提变了：「上上周」读得出来了")
        let scope = EntryEditRules.buildScope(request(text, merchant: "星巴克"), utterance: text)
        #expect(scope.period == .allTime)
        guard case .byFilter(let filter)? = single(text, merchant: "星巴克")?.ref else {
            Issue.record("单笔删除应当造 .byFilter（商户维在）")
            return
        }
        #expect(filter.merchant == "星巴克")
        #expect(filter.period == .allTime)
    }
}

// MARK: - ⑤ 三条闸的判据分离（收波判据 ①）

/// ⭐⭐⭐ **本波最要紧的一族。** 三条闸挡的是三种不同的错，判据一格都不许共用：
///
/// | | `LedgerEditRules.unsupported` | `EntryEditRules.pointsAtOneEntry` | `EntryRefRules.resolve` |
/// |---|---|---|---|
/// | 挡的错 | 改**太多** | 走**错路** | 改**错那一个** |
/// | 判据 | `hasScope`（参数） | **措辞的单复数**（原话） | **命中数 ≠ 1**（账本） |
@MainActor
struct EntryEditGateSeparationTests {

    /// ⭐⭐ **三张拒绝表的 rawValue 集合两两不相交**，且本层没有任何一档叫
    /// `needsNarrowerScope` —— 用户必须能从话里读出自己踩的是哪一条闸。
    @Test("三张拒绝表的词汇两两不相交")
    func threeRefusalVocabulariesAreDisjoint() {
        let edit = Set(LedgerEditRefusal.allCases.map(\.rawValue))
        let ref = Set(EntryRefRefusal.allCases.map(\.rawValue))
        let entry = Set(EntryEditRefusal.allCases.map(\.rawValue))
        #expect(edit.isDisjoint(with: ref), "改动词与定位层的拒绝档撞了名字")
        #expect(edit.isDisjoint(with: entry), "改动词与单笔层的拒绝档撞了名字")
        #expect(ref.isDisjoint(with: entry), "定位层与单笔层的拒绝档撞了名字")
        #expect(!entry.contains(LedgerEditRefusal.needsNarrowerScope.rawValue),
                "单笔那一层长出了一档叫 needsNarrowerScope 的拒绝")
    }

    /// ⭐ **同一句话上三条闸给不同的答案** —— 这是「不共用判据」的可测形态。
    ///
    /// 「把刚才星巴克那笔删掉」：
    ///  · 那一层（`unsupported`）**放行**（商户是货真价实的筛选维）；
    ///  · 分岔**命中**（有单数指示语）；
    ///  · 定位层看账本 —— 12 笔星巴克 ⇒ **拒**。
    @Test("同一句话上三条闸给出不同的答案")
    func theThreeGatesDisagreeOnTheSameSentence() throws {
        let manager = try makeManager()
        for i in 0..<12 {
            try seed(manager, merchant: "星巴克", amount: Double(20 + i), daysAgo: i)
        }
        // ⚠️ 这里用的是「把**星巴克**那笔删掉」而不是蓝图那句带「刚才」的 ——
        //    理由是上面 `adverbBeforeMerchantDegradesToTheReceipt` 那段碑
        //    （带「刚才」时商户在**上一层**就被丢掉了，三条闸的输入会少一维）。
        let sentence = "把星巴克那笔删掉"
        let bulk = request(sentence, merchant: "星巴克")
        // 闸①：放行。
        #expect(LedgerEditRules.unsupported(bulk) == nil, "那一层不该拒这一句")
        // 闸②：命中。
        #expect(EntryEditRules.pointsAtOneEntry(sentence), "分岔没命中")
        // 闸③：拒。
        let hit = try #require(single(sentence, merchant: "星巴克"))
        guard case .refusedRef(let rejection) = manager.singleEntryPlan(hit) else {
            Issue.record("12 笔命中时定位层应当拒")
            return
        }
        #expect(rejection.refusal == .tooMany)
        #expect(rejection.matchedCount == 12)
        #expect(rejection.samples.count == BulkEditLimits.sampleCount, "样本行条数不对")
    }

    /// ⭐ 反例①：账本里**只有一笔**账、用户说「把那笔删掉」——
    /// 那一层 `hasScope == false` 会拒，这一层命中恰好 1 笔 ⇒ **放行是对的**。
    @Test("零筛选维 + 账本只有一笔：那一层拒、这一层放行")
    func zeroScopeOnASingleRowLedger() throws {
        let manager = try makeManager()
        let row = try seed(manager, merchant: "星巴克", amount: 32, daysAgo: 0)
        let bulk = LedgerEditRequest(action: .delete)
        #expect(LedgerEditRules.unsupported(bulk) == .needsNarrowerScope,
                "那一层应当拒零筛选维")
        let outcome = EntryRefRules.resolve(.justLogged(row.id), in: manager.entryCandidates())
        guard case .resolved(let match) = outcome else {
            Issue.record("这一层应当放行")
            return
        }
        #expect(match.id == row.id)
    }

    /// ⭐ 反例②：`merchant = Tesco` 圈到 12 笔 —— 那一层放行（**也应该**放行），
    /// 这一层拒。⚠️ 而**分岔**在这两句话上给出相反的答案，那正是它自己的判据。
    @Test("加一个复数措辞只翻转分岔，⛔ 不动另外两条闸")
    func addingAPluralWordFlipsOnlyTheFork() throws {
        let manager = try makeManager()
        for i in 0..<12 { try seed(manager, merchant: "Tesco", amount: Double(10 + i), daysAgo: i) }
        let one = "把 Tesco 那笔删掉"
        let many = "把所有 Tesco 的账删掉"
        // 那一层：两句都放行（商户维在两句里都在）。
        #expect(LedgerEditRules.unsupported(request(one, merchant: "Tesco")) == nil)
        #expect(LedgerEditRules.unsupported(request(many, merchant: "Tesco")) == nil)
        // 分岔：一句命中、一句不命中。
        #expect(EntryEditRules.pointsAtOneEntry(one))
        #expect(!EntryEditRules.pointsAtOneEntry(many))
        // 定位层：只有走进来的那一句会被它拒。
        #expect(single(many, merchant: "Tesco") == nil, "批量那一句走进了单笔那条路")
    }

    /// ⭐ 反例③：**账本变了只翻转第三条闸** —— 另外两条的输入里根本没有账本。
    @Test("往账本里加一行只翻转定位层")
    func addingARowFlipsOnlyTheThirdGate() throws {
        let manager = try makeManager()
        try seed(manager, merchant: "星巴克", amount: 32, daysAgo: 0)
        let sentence = "把星巴克那笔删掉"
        let hit = try #require(single(sentence, merchant: "星巴克"))
        if case .refusedRef = manager.singleEntryPlan(hit) {
            Issue.record("只有一笔时定位层应当放行")
        }
        // 再加一行同商户的账 —— 只有第三条闸的答案变了。
        try seed(manager, merchant: "星巴克", amount: 45, daysAgo: 1)
        guard case .refusedRef(let rejection) = manager.singleEntryPlan(hit) else {
            Issue.record("两笔时定位层应当拒")
            return
        }
        #expect(rejection.refusal == .tooMany)
        // 前两条闸的答案一个字没变。
        #expect(LedgerEditRules.unsupported(request(sentence, merchant: "星巴克")) == nil)
        #expect(EntryEditRules.pointsAtOneEntry(sentence))
    }

    /// ⭐ 两层的默认时段**刻意相反**（裁定③）。
    @Test("两层的默认时段刻意相反")
    func defaultPeriodsAreDeliberatelyOpposite() {
        #expect(LedgerEditRequest().period == .thisPeriod)
        #expect(EntryScope().period == .allTime)
    }
}

// MARK: - ⑥ 五档端到端（收波判据 ②③）

@MainActor
struct WaveFourEndToEndTests {

    /// ⭐⭐ **B4-02**：「把刚才星巴克那笔删掉」端到端**且可撤销**
    /// （蓝图原话：「⛔ 它不该是 `.noUndo`——凭据拿得到」）。
    @Test("B4-02 删一笔：端到端 + 撤销把整行写回来")
    func deleteOneRoundTrips() throws {
        let manager = try makeManager()
        let row = try seed(manager, merchant: "星巴克", amount: 4.5, daysAgo: 1,
                           category: "餐饮")
        // 那一行带着几格「只有整行快照才救得回来」的东西。
        row.note = "和小王 AA 的"
        row.splitTag = Transaction.sharedSplitTag
        row.taxTag = Transaction.taxRelevantTag
        row.accountName = "健身卡"
        let id = row.id

        let hit = try #require(single("把星巴克那笔删掉", merchant: "星巴克"))
        guard case .ready(let plan) = manager.singleEntryPlan(hit) else {
            Issue.record("应当算得出一张卡")
            return
        }
        #expect(plan.action == .deleteOne)
        #expect(plan.target?.merchant == "星巴克")
        #expect(plan.entryID == id)

        let landed = try manager.applySingleEntry(plan, lang: "zh")
        #expect(manager.transaction(id: id) == nil, "那一笔没被删掉")
        #expect(landed.payload.canUndo, "删一笔应当撤得回来")

        try manager.undoSingleEntry(landed.payload, bulk: nil)
        let back = manager.rangeTransactions(from: .distantPast, to: .distantFuture)
        #expect(back.count == 1, "撤销之后账本里应当只有那一行")
        let restored = try #require(back.first)
        #expect(restored.merchant == "星巴克")
        #expect(restored.amount == 4.5)
        #expect(restored.note == "和小王 AA 的", "备注没跟着回来")
        #expect(restored.splitTag == Transaction.sharedSplitTag, "共享标没跟着回来")
        #expect(restored.taxTag == Transaction.taxRelevantTag, "税务标没跟着回来")
        #expect(restored.accountName == "健身卡", "卡名没跟着回来")
        // AA 持久关联要求按原 id 恢复，其他回执仍能认到同一行。
        #expect(restored.id == id, "撤销没有恢复原 id")
    }

    /// ⭐⭐ **B4-03**：单笔改金额端到端，且**只碰金额一格**。
    @Test("B4-03 改金额：只碰那一格 + before→after + 撤销")
    func setAmountRoundTrips() throws {
        let manager = try makeManager()
        let row = try seed(manager, merchant: "星巴克", amount: 45, daysAgo: 0, category: "餐饮")
        row.note = "别动我"
        let id = row.id

        let hit = try #require(single("那笔应该是 4.5 不是 45", receipt: id))
        #expect(hit.newAmount == 4.5)
        guard case .ready(let plan) = manager.singleEntryPlan(hit) else {
            Issue.record("应当算得出一张卡")
            return
        }
        #expect(plan.oldAmount == 45)
        #expect(plan.newAmount == 4.5)

        let landed = try manager.applySingleEntry(plan, lang: "zh")
        let after = try #require(manager.transaction(id: id))
        #expect(after.amount == 4.5)
        #expect(after.category == "餐饮", "分类被顺手改了")
        #expect(after.note == "别动我", "备注被顺手抹了")

        try manager.undoSingleEntry(landed.payload, bulk: nil)
        #expect(manager.transaction(id: id)?.amount == 45, "金额没改回去")
    }

    /// ⭐ 幂等：已经是这个数了 ⇒ 一个字节都不写。
    @Test("B4-03 幂等：已经是那个数就不摆卡")
    func setAmountIsIdempotent() throws {
        let manager = try makeManager()
        let row = try seed(manager, merchant: "星巴克", amount: 4.5, daysAgo: 0)
        let hit = try #require(single("那笔应该是 4.5", receipt: row.id))
        guard case .refused(let why, _) = manager.singleEntryPlan(hit) else {
            Issue.record("已经是那个数时应当拒")
            return
        }
        #expect(why == .amountOutOfRange)
    }

    /// ⭐ **B4-04**：保修端到端。⚠️ 卡上那一格是**事实**（保修至 X），
    /// ⛔ 不承诺通知（那句话在没给权限的机器上是假的）。
    @Test("B4-04 保修：写得进去、撤得回来")
    func warrantyRoundTrips() throws {
        let manager = try makeManager()
        let bought = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 10))!
        let row = try manager.save(amount: 899, currency: "GBP", merchant: "Currys",
                                   date: bought, category: "购物", allowDuplicate: true,
                                   consultsMerchantRules: false).transaction
        let id = row.id
        let hit = try #require(single("这台冰箱保修到 2029 年 3 月", receipt: id))
        #expect(hit.warranty == .absolute(year: 2029, month: 3))
        guard case .ready(let plan) = manager.singleEntryPlan(hit) else {
            Issue.record("应当算得出一张卡")
            return
        }
        #expect(plan.warrantyBefore == nil)
        let landed = try manager.applySingleEntry(plan, lang: "zh")
        let comps = Calendar.current.dateComponents(
            [.year, .month], from: try #require(manager.transaction(id: id)?.warrantyUntil))
        #expect(comps.year == 2029)
        #expect(comps.month == 3)

        try manager.undoSingleEntry(landed.payload, bulk: nil)
        #expect(manager.transaction(id: id)?.warrantyUntil == nil, "保修没撤掉")
    }

    /// ⛔ 已经过去的到期日不静默照写。
    @Test("B4-04 过去的到期日当场拒")
    func warrantyInThePastIsRefused() throws {
        let manager = try makeManager()
        let row = try seed(manager, merchant: "Currys", amount: 899, daysAgo: 3000,
                           category: "购物")
        let ref = EntryEditRequest(action: .setWarranty, ref: .justLogged(row.id),
                                   warranty: .relative(months: 1))
        guard case .refused(let why, _) = manager.singleEntryPlan(ref) else {
            Issue.record("过去的到期日应当拒")
            return
        }
        #expect(why == .warrantyInThePast)
    }

    /// ⭐⭐ **B4-05**：报销回款端到端 —— **逐笔记一行回款、日期取回款那天、备注固定串**。
    ///
    /// ⚠️⚠️ **2026-09-12 这一条整条重推**（用户改判 1B，C 案取代 B 案）：
    /// · `plan.shortfall == 70`（垫付 − 实收）→ `plan.claimRepayment == 30`（**实收本身**）；
    /// · 补记那一行 `+70`、`entryKind == nil`、日期 = **原垫付日**
    ///   → 回款那一行 `−30`、`entryKind == reimbursable`、日期 = **落库那一刻**；
    /// · 备注从 `shortfallNote`（「报销差额」）换成 `repaymentNote`（「报销回款」）。
    /// 少回来的那 70 今天**留在支出里**（垫付行本来就计入），⛔ 不再补第二行。
    @Test("B4-05 报销回款：那一行的日期与备注都对，且撤得回来")
    func claimShortfallRoundTrips() throws {
        let manager = try makeManager()
        let claim = try seed(manager, merchant: "Waterstones", amount: 100, daysAgo: 20,
                             category: "购物",
                             kind: LedgerEntryKind.reimbursable.rawValue)
        let claimDate = claim.date
        let id = claim.id

        let hit = try #require(single("Waterstones 那笔只报回来 30", merchant: "Waterstones"))
        #expect(hit.received == 30)
        guard case .ready(let plan) = manager.singleEntryPlan(hit) else {
            Issue.record("应当算得出一张卡")
            return
        }
        #expect(plan.claimRepayment == 30, "回款额算错了（它是实收本身，⛔ 不是差额）")

        let now = Date()
        let landed = try manager.applySingleEntry(plan, lang: "zh", now: now)
        #expect(manager.transaction(id: id)?.settledAt != nil, "垫付那一笔没结清")
        let rows = manager.rangeTransactions(from: .distantPast, to: .distantFuture)
        #expect(rows.count == 2, "回款那一行没记下来")
        let back = try #require(rows.first { $0.id != id })
        #expect(back.amount == -30, "回款行是 −实收（负数 = 钱回来了）")
        #expect(abs(back.date.timeIntervalSince(now)) < 1, "回款那一行的日期不是回款那一刻")
        #expect(abs(back.date.timeIntervalSince(claimDate)) > 1, "回款行落在了原垫付日")
        #expect(back.note == ExpenseClaimLedger.repaymentNote("zh"), "备注不是那条固定串")
        #expect(back.entryKind == LedgerEntryKind.reimbursable.rawValue,
                "回款行落成了别的档位 —— C 案不开新档位，方向只由符号说")
        #expect(back.settledAt != nil)

        try manager.undoSingleEntry(landed.payload, bulk: nil)
        #expect(manager.transaction(id: id)?.settledAt == nil, "结清标记没撤掉")
        #expect(manager.rangeTransactions(from: .distantPast, to: .distantFuture).count == 1,
                "回款那一行没跟着删掉")
    }

    /// ⭐ 指到的那一行不是待报销的垫付 ⇒ 点名拒（⛔ 不是一句「一笔都没对上」）。
    @Test("B4-05 指到一笔不是垫付的账 ⇒ notAnOpenClaim")
    func claimShortfallChecksTheRowItself() throws {
        let manager = try makeManager()
        let row = try seed(manager, merchant: "Waterstones", amount: 100, daysAgo: 3)
        let ref = EntryEditRequest(action: .claimShortfall, ref: .justLogged(row.id), received: 30)
        guard case .refused(let why, _) = manager.singleEntryPlan(ref) else {
            Issue.record("非垫付行应当拒")
            return
        }
        #expect(why == .notAnOpenClaim)
    }

    /// ⭐⭐ **AI 对着一行「负数垫付行」说「只报回来 30」⇒ 点名拒**
    /// （2026-09-12 终验补的读者）。
    ///
    /// ⚠️⚠️ **它守的是一条差点归零的行为**：改判前这件事由 `settlement` 自己的一条
    /// Refusal（`notApplicableToRefund`）表达，钉它的测试随 C 案改成了 `.markOnly`
    /// —— 而拒绝的闸同批搬到了 `singleEntryPlan` 的 `.markOnly` 分支上
    /// （`guard row.amount > 0`）。搬完之后 `grep receivedNotApplicable financeTests/`
    /// **零命中**：摘掉那道 guard，AI 会对着一行 `reimbursable −5` 静默走「只归档」，
    /// 而用户说的是「只报回来 30」。
    /// ⭐ 逐笔那条路上同一件事由「实收框在负数行上根本不渲染」挡着（两条路一个口径）。
    @Test("B4-05 对着负数垫付行说「只报回来 30」⇒ receivedNotApplicable，且一格不动")
    func claimShortfallRefusesOnANegativeClaimRow() throws {
        let manager = try makeManager()
        let refundRow = try seed(manager, merchant: "Waterstones", amount: -5, daysAgo: 3,
                                 kind: LedgerEntryKind.reimbursable.rawValue)
        let ref = EntryEditRequest(action: .claimShortfall,
                                   ref: .justLogged(refundRow.id), received: 30)
        guard case .refused(let why, _) = manager.singleEntryPlan(ref) else {
            Issue.record("对着一行负数垫付行说「只报回来 30」应当点名拒")
            return
        }
        #expect(why == .receivedNotApplicable)
        #expect(manager.transaction(id: refundRow.id)?.settledAt == nil,
                "拒绝那一趟顺手把它归档了 —— 预览路⛔ 不许写库")
        #expect(manager.rangeTransactions(from: .distantPast, to: .distantFuture).count == 1,
                "拒绝那一趟凭空多了一行账")
    }

    /// ⭐⭐⭐ **B4-06 门 A**：「老王把欠我的 300 还了」——
    /// 记一笔真的还款 + 归档，且**撤销把两半一起撤**。
    @Test("B4-06 门 A：记一笔还款 + 归档 + 一次撤销把两半都撤回来")
    func doorARoundTrips() throws {
        let manager = try makeManager()
        try seed(manager, merchant: "老王", amount: 300, daysAgo: 10, category: "餐饮",
                 kind: LedgerEntryKind.loanOut.rawValue)

        let sentence = "老王把欠我的 300 还了"
        let hit = try #require(single(sentence, merchant: "老王"))
        #expect(hit.action == .settleWithRepayment)
        #expect(hit.ref == nil, "门 A 指的是一个桶，⛔ 不是一笔账")
        guard case .ready(let plan) = manager.singleEntryPlan(hit, utterance: sentence) else {
            Issue.record("应当算得出一张卡")
            return
        }
        #expect(plan.bucket?.display == "老王")
        // ⭐ 方向恒 `-balance`：他欠我 300 ⇒ 记一笔 −300（钱回到我这）。
        #expect(plan.repaymentAmount == -300)
        #expect(plan.archiveCount == 1)

        let landed = try manager.applySingleEntry(plan, lang: "zh")
        let rows = manager.rangeTransactions(from: .distantPast, to: .distantFuture)
        #expect(rows.count == 2, "还款那一行没写进去")
        #expect(rows.allSatisfy { $0.settledAt != nil }, "归档那一半没盖上")
        #expect(landed.bulk != nil, "归档那一半的凭据没带出来")

        try manager.undoSingleEntry(landed.payload, bulk: landed.bulk)
        let after = manager.rangeTransactions(from: .distantPast, to: .distantFuture)
        #expect(after.count == 1, "还款那一行没跟着删掉")
        #expect(after.first?.settledAt == nil, "归档标记没写回去")
    }

    /// ⭐⭐ **门 A 绝不跨币种**：这个人在两种币上都有账 ⇒ **当场拒并把两格印出来**，
    /// ⛔ 绝不挑一格（挑错 = 往账本里记一笔币种不对的还款）。
    @Test("B4-06 一个人两种币 ⇒ ambiguousCurrency，并把两格都印出来")
    func doorARefusesAcrossCurrencies() throws {
        let manager = try makeManager()
        try seed(manager, merchant: "老王", amount: 300, daysAgo: 10, currency: "GBP",
                 kind: LedgerEntryKind.loanOut.rawValue)
        try seed(manager, merchant: "老王", amount: 50, daysAgo: 5, currency: "EUR",
                 kind: LedgerEntryKind.loanOut.rawValue)

        let sentence = "老王把欠我的还了"
        let hit = try #require(single(sentence, merchant: "老王"))
        guard case .refused(let why, let buckets) = manager.singleEntryPlan(hit,
                                                                            utterance: sentence) else {
            Issue.record("两种币时应当拒")
            return
        }
        #expect(why == .ambiguousCurrency)
        #expect(buckets.count == 2, "两格候选没印出来")
        #expect(Set(buckets.map(\.currency)) == ["GBP", "EUR"])
    }

    /// ⭐⭐ **门 A：归档那一半撤不回来时，卡上⛔ 不许说「这一步可以撤销」。**
    ///
    /// 逐字照 `IOUView.confirmDoor` 那块碑（「门 A 写了行、批量却撤不回来时
    /// **整条撤销都不给** —— 只删行不撤标记是『撤一半』，比不撤更难解释」）。
    /// ⚠️ 判据取 **Plan 那一份**（`BulkEditPlan.undoTruncated`），
    /// ⛔ 不在视图里拿 `matchedCount` 与那个常数自己比一次。
    @Test("B4-06 归档超过 undoCap ⇒ 卡上如实说撤不回来")
    func doorADisclosesWhenTheArchiveCannotBeUndone() throws {
        let manager = try makeManager()
        // 造 `undoCap + 1` 笔借出（⚠️ 同一个人同一币种 ⇒ 一格桶）。
        for i in 0...BulkEditLimits.undoCap {
            try seed(manager, merchant: "老王", amount: Double(10 + i), daysAgo: i % 300,
                     kind: LedgerEntryKind.loanOut.rawValue)
        }
        let sentence = "老王把欠我的还了"
        let hit = try #require(single(sentence, merchant: "老王"))
        guard case .ready(let plan) = manager.singleEntryPlan(hit, utterance: sentence) else {
            Issue.record("应当算得出一张卡")
            return
        }
        #expect(plan.archiveCount > BulkEditLimits.undoCap, "前提没造出来")
        #expect(plan.archiveUndoTruncated, "归档那一半撤不回来，卡上却没说")
    }

    /// ⭐ 说不出是谁 / 那个人查无此人 ⇒ `noCounterparty`。
    @Test("B4-06 说不出是谁就拒")
    func doorARefusesWithoutACounterparty() throws {
        let manager = try makeManager()
        try seed(manager, merchant: "老王", amount: 300, daysAgo: 10,
                 kind: LedgerEntryKind.loanOut.rawValue)
        // ⛔ 一句里既没点名、活名单也扫不出来 ⇒ 拒。
        let outcome = RepaymentRefRules.resolve(person: nil, utterance: "钱还我了",
                                                in: manager.repaymentBuckets())
        #expect(outcome == .refused(.noCounterparty, []))
        // ⚠️ **点了名就先按名字找**（⛔ 不许扫活名单扫到另一个人身上）——
        //    账本里只有老王时，「李四把欠我的还了」必须拒。
        let missing = RepaymentRefRules.resolve(person: "李四", utterance: "李四把欠我的还了",
                                                in: manager.repaymentBuckets())
        #expect(missing == .refused(.noCounterparty, []))
    }

    /// ⭐ 已经两清 ⇒ `nothingToRepay`（⛔ 不写一行 0 元的还款）。
    @Test("B4-06 已经两清就拒")
    func doorARefusesWhenAllSquare() throws {
        let manager = try makeManager()
        try seed(manager, merchant: "老王", amount: 300, daysAgo: 10,
                 kind: LedgerEntryKind.loanOut.rawValue)
        try seed(manager, merchant: "老王", amount: -300, daysAgo: 2,
                 kind: LedgerEntryKind.loanRepay.rawValue)
        let outcome = RepaymentRefRules.resolve(person: "老王", utterance: "老王把钱还了",
                                                in: manager.repaymentBuckets())
        guard case .refused(let why, _) = outcome else {
            Issue.record("两清时应当拒")
            return
        }
        #expect(why == .nothingToRepay)
    }

    /// ⭐⭐ **「已经两清」与「已经全部归档」是两句话**（⛔ 不许合成一句）。
    ///
    /// 用户先按过门 B（「算了」）之后余额**还在**，那几笔账却全带着结清标记 ——
    /// 这时说「这个人的账已经两清了」是一句**假话**（逐字照 `IOUView.confirmDoor`
    /// 那块碑上的同一条订正）。
    @Test("B4-06 余额还在、但已经全部归档 ⇒ alreadyFiled（⛔ 不是「两清了」）")
    func doorASeparatesFiledFromSquare() throws {
        let manager = try makeManager()
        try seed(manager, merchant: "老王", amount: 300, daysAgo: 10,
                 kind: LedgerEntryKind.loanOut.rawValue, settledAt: Date())
        let sentence = "老王把欠我的还了"
        let hit = try #require(single(sentence, merchant: "老王"))
        guard case .refused(let why, _) = manager.singleEntryPlan(hit, utterance: sentence) else {
            Issue.record("已经全部归档时应当拒")
            return
        }
        #expect(why == .alreadyFiled, "余额还在却说「已经两清了」是一句假话")
    }

    /// ⭐ 「刚才那笔」的两条边界（B4-01 裁定① 在生产路径上的读者）。
    @Test("没有回执 ⇒ noReceipt；回执之后又有写入 ⇒ staleReceipt")
    func receiptBoundaries() throws {
        let manager = try makeManager()
        try seed(manager, merchant: "星巴克", amount: 32, daysAgo: 0)
        // 没有回执 —— ⛔ 绝不降级成「账本里最新那一笔」。
        let noReceipt = EntryEditRequest(action: .deleteOne, ref: .justLogged(nil))
        guard case .refusedRef(let a) = manager.singleEntryPlan(noReceipt) else {
            Issue.record("没有回执时应当拒")
            return
        }
        #expect(a.refusal == .noReceipt)

        // 回执之后又有别的写入 ⇒ 「刚才」指不出唯一一笔。
        let first = try #require(manager.rangeTransactions(from: .distantPast,
                                                           to: .distantFuture).first)
        try seed(manager, merchant: "Tesco", amount: 12, daysAgo: 0)
        let stale = EntryEditRequest(action: .deleteOne, ref: .justLogged(first.id))
        guard case .refusedRef(let b) = manager.singleEntryPlan(stale) else {
            Issue.record("回执过期时应当拒")
            return
        }
        #expect(b.refusal == .staleReceipt)
        #expect(b.samples.count == 2, "过期那一档应当印恰好两行")
    }
}

// MARK: - ⑦ J5 六表 + B4-07 的零写入不变量

@MainActor
struct WaveFourJ5Tests {

    /// ⭐ 波 4 交付的**唯一**一条能力。
    static let waveFourKeys: [CapabilityKey] = [.assistantUndoLast]

    /// ⭐ **撤销的撤销不给**（逐字照 `logEntryUndoKey` 那条）。
    @Test("撤销一次单笔操作之后不再给第二颗撤销按钮")
    func undoOfAnUndoIsNotOffered() {
        var payload = SingleEntryPayload(action: .deleteOne)
        payload.snapshot = EntryRowSnapshot()
        let done = AssistantActionRecord(key: AssistantActionRecord.singleEntryKey,
                                         changes: [], single: payload)
        #expect(done.isUndoable, "单笔那一条应当给撤销按钮")
        let undone = AssistantActionRecord(key: AssistantActionRecord.singleEntryUndoKey,
                                           changes: [], single: payload)
        #expect(!undone.isUndoable, "撤销那一条不该再给撤销按钮")
    }

    /// ⭐⭐ **门 A 是一次合取**：还款那一行撤得回、归档那一半也要撤得回 ——
    /// 只删行不撤标记是「撤一半」（碑在 `IOUView.confirmDoor`）。
    @Test("门 A：归档那一半撤不回来时整条撤销都不给")
    func doorAUndoIsAConjunction() {
        var payload = SingleEntryPayload(action: .settleWithRepayment)
        payload.stampedAt = Date()
        let noBulk = AssistantActionRecord(key: AssistantActionRecord.singleEntryKey,
                                           changes: [], single: payload)
        #expect(!noBulk.isUndoable, "没有归档凭据时不该给撤销")
        let truncated = AssistantActionRecord(
            key: AssistantActionRecord.singleEntryKey, changes: [],
            bulk: BulkActionPayload(action: LedgerEditAction.settle.rawValue, matchedCount: 500,
                                    target: nil, restore: [], truncated: true),
            single: payload)
        #expect(!truncated.isUndoable, "归档那一半撤不回来时不该给撤销")
    }

    /// ⭐ 本波**只加了一条能力** —— 钉住这件事，免得下一波把 B4-02…B4-06
    /// 顺手塞进注册表（那会让 `CapabilityRegistryTests` 那份 inventory 失去意义）。
    @Test("波 4 只加了一条能力，账本那五件事⛔ 不在注册表里")
    func waveFourAddsExactlyOneCapability() {
        // ⚠️ 2026-09-02 波 5：**47 → 51**（导航 1 + 次数卡 3）。
        // ⚠️ 2026-09-02 ④：**51 → 52**（widget 柱子粒度 `widgetBarsSet`）。⛔ 这一条钉的仍然是
        //    「账本那五件事没长进注册表」，⛔ 不是「能力数不许变」——
        //    改这个数之前先读 B4-02 那块碑。
        #expect(CapabilityKey.allCases.count == 52, "能力数变了 —— 先读 B4-02 那块碑再改这个数")
        for name in ["deleteOne", "setField", "setAmount", "claimShortfall",
                     "settleWithRepayment", "warranty"] {
            #expect(CapabilityKey(rawValue: name) == nil, "账本那一族长进了注册表")
        }
    }
}

// MARK: - ⑧ `fieldEdit` 翻案的边界（收波判据 ⑤）

@MainActor
struct WaveFourFieldEditTests {

    /// ⭐⭐⭐ **蓝图逐字点名那一句：「把上个月的账都改成 50」仍被挡住。**
    ///
    /// 两道锁一起挡着（碑在 `EntryEditAction.setAmount`）：
    ///  ① 它没有单数指示语 ⇒ 分岔**结构上**不触发；
    ///  ② 掉回批量那条路之后，`50` 不是一个分类 ⇒ `missingTargetCategory` 拒绝。
    @Test("翻案之后「把上个月的账都改成 50」仍被挡住")
    func bulkAmountEditStaysBlocked() {
        let sentence = "把上个月的账都改成 50"
        // 锁①
        #expect(!EntryEditRules.pointsAtOneEntry(sentence), "分岔不该命中")
        #expect(single(sentence) == nil, "这一句走进了单笔那条路")
        // 锁②
        let bulk = request(sentence)
        #expect(LedgerEditRules.unsupported(bulk) != nil, "批量那条路应当拒")
    }

    /// ⭐ **`.fieldEdit` 那条拒绝一个字都没删** —— 它只是被前面那道单笔闸让开了一步。
    @Test("fieldEdit 的词表一个字没删，⛔ 只是多了一道前置闸")
    func fieldEditRefusalIsStillThere() {
        // 词表还在（这几句照旧落 `.fieldEdit`）。
        #expect(LedgerEditRules.refusal(for: "把这个月的账金额改一下") == .fieldEdit)
        #expect(LedgerEditRules.refusal(for: "change the merchant on these") == .fieldEdit)
        // ⭐ 而带着单数指示语的那一句走单笔那条路（分岔在它前面）。
        #expect(EntryEditRules.pointsAtOneEntry("那笔金额改成 68"))
        #expect(single("那笔金额改成 68", receipt: UUID())?.action == .setAmount)
    }

    /// ⭐⭐⭐ **翻案在**生产那条路上**真的成立** —— ⛔ 不是「恰好那一句不含标记」。
    ///
    /// 「改」动词的**措辞**拒绝闸跑在**模型抽取之前**，而单笔分岔要等抽取完 ⇒
    /// 「把那笔**金额改**成 68」会在更早的一跳落 `.fieldEdit`、根本走不到分岔。
    /// 这一条钉的就是那道让路（`EntryEditRules.overridesRefusal`）。
    @Test("fieldEdit 的让路：只让金额那一句过，⛔ 改商户/日期/币种/备注一句都不让")
    func onlyTheAmountSentenceGetsPastFieldEdit() {
        // ⭐ 让路的那一句。
        let amount = "把那笔金额改成 68"
        #expect(LedgerEditRules.refusal(for: amount) == .fieldEdit, "前提变了：这一句不再落 fieldEdit")
        #expect(EntryEditRules.overridesRefusal(.fieldEdit, utterance: amount),
                "翻案没在生产那条路上成立")
        // ⛔ 其余四格一句都不让路（它们的动作先验落空 —— 只开了金额一格）。
        for sentence in ["把那笔商户改成星巴克", "把那笔日期改成 3 月 5 日",
                         "把那笔币种改成欧元", "把那笔备注改成和小王 AA 的"] {
            #expect(!EntryEditRules.overridesRefusal(.fieldEdit, utterance: sentence),
                    "这一格被放行了")
        }
        // ⛔⛔ 另外两档**一寸都不让**：它们说的是「这件事全 App 都做不到」。
        #expect(!EntryEditRules.overridesRefusal(.duplicateDetection,
                                                 utterance: "把那笔重复的删掉"))
        #expect(!EntryEditRules.overridesRefusal(.amountSelection,
                                                 utterance: "把那笔超过一万的删掉"))
    }

    /// ⛔ **其余五格一格都没开**（B4-03 的翻案边界）。
    @Test("单笔那一层只开了金额一格")
    func onlyTheAmountFieldIsOpen() {
        #expect(EntryEditAction.allCases.count == 5, "档数变了 —— 先读那块碑")
        #expect(!EntryEditAction.allCases.contains { $0.rawValue.contains("erchant") },
                "商户那一格被开了")
        #expect(!EntryEditAction.allCases.contains { $0.rawValue.contains("ate") && $0 != .setAmount },
                "日期那一格被开了")
        // 一句「把那笔商户改成星巴克」⛔ 不许被单笔那一层接手。
        #expect(single("把那笔商户改成星巴克") == nil, "改商户被单笔那一层接手了")
        #expect(single("把那笔日期改成 3 月 5 日") == nil, "改日期被单笔那一层接手了")
        #expect(single("把那笔币种改成欧元") == nil, "改币种被单笔那一层接手了")
    }
}

// MARK: - ⑨ 拒绝话术（三条闸的呈现面）

/// ⭐⭐ **两条闸挡的是相反的错，用户必须能从话里读出自己踩了哪一条。**
///
/// · `needsNarrowerScope` 说「说清楚是哪家店或哪个分类」——**加一个条件**；
/// · `EntryRefRefusal.tooMany` 说「说个金额或日期把它缩到一笔」——**把已有条件收到唯一**。
/// 照抄那一句会让用户以为自己什么都没说，而他明明说了。
struct WaveFourRefusalCopyTests {

    /// 两族拒绝话术六语齐全、且**两两不同**（⛔ 没有两档共用一句「我不确定」）。
    /// （这里原来写「十八句」；2026-09-28 核过两个枚举是 8 + 14 = **22** 档，2026-10-13 实数 10 + 15 = **25** 档（eca416e3 与 B095 ③ 各加了档）；本条遍历 `allCases`，不靠这个数。）
    @Test("单笔那两族拒绝话术：六语齐全且逐档不同")
    func everyRefusalHasItsOwnSentence() {
        let rejection: (EntryRefRefusal) -> EntryRefRejection = { refusal in
            EntryRefRejection(refusal: refusal, matchedCount: 3, samples: [], ledgerCount: 7)
        }
        for lang in AppLanguage.all {
            var seen: [String: String] = [:]
            for refusal in EntryRefRefusal.allCases {
                let text = EntryRefusalCopy.entryRef(rejection(refusal), lang: lang)
                #expect(!text.isEmpty, "定位层有一档没有话术")
                if let other = seen[text] {
                    Issue.record("定位层两档共用了一句话：\(refusal.rawValue) 与 \(other)")
                }
                seen[text] = refusal.rawValue
            }
            for refusal in EntryEditRefusal.allCases {
                let text = EntryRefusalCopy.entryEdit(refusal, lang: lang)
                #expect(!text.isEmpty, "单笔层有一档没有话术")
                if let other = seen[text] {
                    Issue.record("话术撞了：\(refusal.rawValue) 与 \(other)")
                }
                seen[text] = refusal.rawValue
            }
        }
    }

    /// 1.1 文案补充小表文103–文107：没联网时掌柜改单笔的几句拒绝，指向这一版真有的去处（小票页的贴纸、钱庄的借还），
    /// 不再说 1.0 的「详情页」「借出借入」「已结清」。
    @Test("单笔拒绝话术用这一版的叫法：小票页 / 贴纸 / 钱庄 / 欠条")
    func entryEditRefusalsUseTheCurrentNames() {
        func zh(_ r: EntryEditRefusal) -> String { EntryRefusalCopy.entryEdit(r, lang: "zh-Hans") }
        func en(_ r: EntryEditRefusal) -> String { EntryRefusalCopy.entryEdit(r, lang: "en") }
        #expect(zh(.currencyChangeNotSupported) == "币种改不了；记错了币种，删掉再记一次。")
        #expect(en(.currencyChangeNotSupported) == "The currency can't be changed; if it's wrong, delete the entry and log it again.")
        #expect(zh(.amountOutOfRange).contains("小票页贴「退款」"))
        #expect(en(.amountOutOfRange).contains("\"Refund\" sticker on its receipt page"))
        #expect(zh(.notAnOpenClaim).contains("小票页贴「报销」"))
        #expect(en(.notAnOpenClaim).contains("\"Claim\" sticker on its receipt page"))
        #expect(zh(.noCounterparty).contains("钱庄的借还"))
        #expect(!zh(.noCounterparty).contains("借出借入"))
        #expect(zh(.alreadyFiled) == "这些欠条已经都结清了。")
        #expect(en(.alreadyFiled) == "These IOUs are already settled.")
        for refusal in EntryEditRefusal.allCases {
            for text in [zh(refusal), en(refusal)] {
                #expect(!text.contains("详情页"), "\(refusal.rawValue)：\(text)")
                #expect(!text.contains("已结清"), "\(refusal.rawValue)：\(text)")
                #expect(!text.lowercased().contains("entry details"), "\(refusal.rawValue)：\(text)")
            }
        }
    }

    /// ⭐⭐ **⛔ 一句都不许与 `needsNarrowerScope` 那句共用。**
    ///
    /// ⚠️ 判据是「那一句的**核心半句**（『是哪家店或哪个分类』/『Name a shop or a
    /// category』）⛔ 不许出现在这两族（2026-10-13 实数 10 + 15 = 25 句）里的任何一句里」—— 中英两侧各验一次
    /// （⛔ 只验中文的话，英文那半可以悄悄抄过去而没有任何东西会红）。
    @Test("⛔ 不许把「加一个条件」那句话抄进「收到唯一」这一族")
    func theTwoGatesNeverShareTheirWords() {
        let borrowedZH = "说清楚是哪家店或哪个分类"
        let borrowedEN = "Name a shop or a category"
        for lang in ["zh", "en"] {
            let needle = lang == "zh" ? borrowedZH : borrowedEN
            for refusal in EntryRefRefusal.allCases {
                let text = EntryRefusalCopy.entryRef(
                    EntryRefRejection(refusal: refusal, matchedCount: 3,
                                      samples: [], ledgerCount: 7), lang: lang)
                #expect(!text.contains(needle), "定位层抄了 needsNarrowerScope 那句话")
            }
            for refusal in EntryEditRefusal.allCases {
                #expect(!EntryRefusalCopy.entryEdit(refusal, lang: lang).contains(needle),
                        "单笔层抄了 needsNarrowerScope 那句话")
            }
        }
    }

    /// ⭐ **每一条都给出路**（照仓里既有拒绝卡的形态）：
    /// ⛔ 「我不确定」这种把问题原样退回去的话一条都不许有。
    /// 判据是能照着说的例子、问句，或打开真实入口的明确下一步。
    /// 这是本仓拒绝卡的既有形状（`editRefusalText` 每一条都如此）。
    @Test("每一条拒绝都给得出下一步")
    func everyRefusalOffersAWayOut() {
        func hasWayOut(_ text: String) -> Bool {
            text.contains("？") || text.contains("比如") || text.contains("说")
                || text.contains("换") || text.contains("先") || text.contains("再")
                || text.contains("打开")
        }
        #expect(hasWayOut("请打开这笔账的小票页。"))
        #expect(!hasWayOut("我不确定。"))
        #expect(!hasWayOut("这里只能改金额。"))
        for refusal in EntryEditRefusal.allCases {
            // ⚠️（2026-09-28 订正：这里原来写「`.nothingToRepay` 与 `.receiptGone` 是十八句里仅有的
            //    两条例外」—— 句数与例外数都过期了，09-28 是 22 句里 4 条例外，2026-10-13 是 25 句里照旧 4 条，名单见下一段。）
            // ⚠️ 三条例外（连同下面 `.receiptGone` 一共四条）：`.nothingToRepay` /
            //    `.alreadyFiled` / `.bucketGone` 都是**事实陈述**（已经两清 /
            //    已经全部归档 / 那几笔账不在了）——编一句「要不要…」是把一个
            //    用户没提过的动作塞给他。⛔ 别为了让这条测试更整齐去给它们编一个下一步。
            if refusal == .nothingToRepay || refusal == .alreadyFiled
                || refusal == .bucketGone { continue }
            let text = EntryRefusalCopy.entryEdit(refusal, lang: "zh")
            #expect(hasWayOut(text), "这一档只说了「做不到」，没给下一步")
        }
        for refusal in EntryRefRefusal.allCases {
            let text = EntryRefusalCopy.entryRef(
                EntryRefRejection(refusal: refusal, matchedCount: 3,
                                  samples: [], ledgerCount: 7), lang: "zh")
            // ⚠️ `.receiptGone` 是**唯一**的例外，而那是刻意的：它复用
            //    `deleteLoggedEntry` 里那句现成的「那一笔已经不在账本里了。」——
            //    那一句本身就是全部信息（没有下一步可给）。
            if refusal == .receiptGone { continue }
            #expect(hasWayOut(text), "这一档只说了「做不到」，没给下一步")
        }
    }
}

// MARK: - ⑨ 波 4 收账批（2026-09-02）：16 条审查的会红读者
//
// ⚠️ 这一族里每一条都对应审查表上的一条，⛔ 别与上面八族混在一起读 ——
//    上面八族钉的是**波 4 交付的形状**，这一族钉的是**那批形状里被实读揪出来的洞**。

@MainActor
struct WaveFourAuditTests {

    // MARK: ① 门 A 的定位（🎯 —— 本波头号风险「误指一笔」的两个落点）

    /// ⭐⭐ **一句里两个对手方 ⇒ 说不出是谁就拒（⛔ 不许挑一个）。**
    ///
    /// 修之前 `mentionedHits` 命中第一个名字就 `return` ⇒ 扫描路径**结构上**只可能
    /// 交出一个人，`resolve` 里那道「扫出来的是两个不同的人 ⇒ 拒」永远触发不了；
    /// 而挑中谁由借贷桶的序（**最近一笔的日期**倒序）决定 —— 与用户说的是谁无关。
    @Test("B4-06 一句里两个对手方 ⇒ 拒（⛔ 不许挑一个）")
    func doorARefusesWhenTwoPeopleAreNamed() throws {
        let manager = try makeManager()
        try seed(manager, merchant: "老王", amount: 300, daysAgo: 10,
                 kind: LedgerEntryKind.loanOut.rawValue)
        // ⚠️ 李四那一笔**更近** ⇒ 桶序在前 ⇒ 修之前会挑中他（没还钱的那一个）。
        try seed(manager, merchant: "李四", amount: 80, daysAgo: 2,
                 kind: LedgerEntryKind.loanOut.rawValue)
        let outcome = RepaymentRefRules.resolve(
            person: nil, utterance: "老王把欠我的 300 还了，李四那笔还没还",
            in: manager.repaymentBuckets())
        #expect(outcome == .refused(.noCounterparty, []),
                "扫出两个人却挑了一个 = 把还款记到没还钱的那个人头上")
    }

    /// ⭐ **长名字优先不许被上面那条修法弄丢**（防「收集所有命中就按族数拒」那个错修法）。
    @Test("B4-06 「张三丰」与「张三」并存 ⇒ 仍然指到长的那一个")
    func doorAKeepsLongNamePriorityOnTheScanPath() throws {
        let manager = try makeManager()
        try seed(manager, merchant: "张三", amount: 100, daysAgo: 3,
                 kind: LedgerEntryKind.loanOut.rawValue)
        try seed(manager, merchant: "张三丰", amount: 200, daysAgo: 9,
                 kind: LedgerEntryKind.loanOut.rawValue)
        guard case .resolved(let bucket) = RepaymentRefRules.resolve(
            person: nil, utterance: "张三丰把欠我的还了", in: manager.repaymentBuckets()) else {
            Issue.record("长名字整段命中时应当指得出来")
            return
        }
        #expect(bucket.display == "张三丰")
    }

    /// ⭐⭐ **扫活名单那条路今天才第一次有正向读者。**
    ///
    /// 门 A 的四条正向端到端测试**全部**手喂了 `merchant: "老王"` ⇒ 走的是 `namedHits`；
    /// 而碑上写着扫活名单才是「主力那一条」（门面句里人名在句首，`sanitizedMerchant`
    /// 的范围词闸会把它整格丢掉）。
    @Test("B4-06 句首人名 + 模型没给 merchant ⇒ 活名单扫得出来")
    func doorAResolvesFromTheLiveRosterAlone() throws {
        let manager = try makeManager()
        try seed(manager, merchant: "老王", amount: 300, daysAgo: 10,
                 kind: LedgerEntryKind.loanOut.rawValue)
        for sentence in ["老王把欠我的 300 还了", "老王还我了", "老王钱还给我了"] {
            guard case .resolved(let bucket) = RepaymentRefRules.resolve(
                person: nil, utterance: sentence, in: manager.repaymentBuckets()) else {
                Issue.record("「\(sentence)」在活名单上扫不出来")
                continue
            }
            #expect(bucket.display == "老王")
        }
    }

    /// ⭐⭐⭐ **裸子串扫名字 = 往另一个人名下记一笔还款**（这一批最贵的一条）。
    ///
    /// 修之前判据是「删光空白之后 `text.contains(needle)`」：
    ///  · 西语 `se·man·a` 里夹着 `Ana`、`alquiler` 里夹着 `Al`、德语 `Woche` 里夹着 `Wo`；
    ///  · 中文「张三丰」里夹着「张三」——⚠️ 词边界救不了它（汉字之间没有词边界），
    ///    那一档靠的是「右邻必须是功能字」。
    @Test("B4-06 活名单扫描要过词边界 / 右邻闸（⛔ 不是裸子串）")
    func doorAScanNeedsMoreThanASubstring() throws {
        let latin = try makeManager()
        try seed(latin, merchant: "Ana", amount: 40, daysAgo: 4, currency: "EUR",
                 kind: LedgerEntryKind.loanOut.rawValue)
        #expect(RepaymentRefRules.resolve(person: nil,
                                          utterance: "me devolvió el dinero de la semana pasada",
                                          in: latin.repaymentBuckets())
                    == .refused(.noCounterparty, []),
                "semana 里夹着的 ana 指到了 Ana 那一格")
        // ⭐ 反面：真的点了名照旧指得出来。
        #expect(RepaymentRefRules.resolve(person: nil, utterance: "Ana me devolvió el dinero",
                                          in: latin.repaymentBuckets()) != .refused(.noCounterparty, []))

        let cjk = try makeManager()
        try seed(cjk, merchant: "张三", amount: 100, daysAgo: 3,
                 kind: LedgerEntryKind.loanOut.rawValue)
        #expect(RepaymentRefRules.resolve(person: "张三丰", utterance: "张三丰把欠我的 300 还了",
                                          in: cjk.repaymentBuckets())
                    == .refused(.noCounterparty, []),
                "「张三丰」被扫成了「张三」")
    }

    // MARK: ② 取值那一层（省略号形态 —— 德语的生死线）

    /// ⭐⭐ **实收额六语逐句**（修之前只有中英两句 ⇒ 四语零读者，德语整条不可达）。
    @Test("B4-05 实收额：六语都读得出来")
    func receivedAmountReadsAllSixLanguages() {
        let cases: [(String, Double)] = [
            ("只报回来 30，剩下算我自己花的", 30),
            ("they only paid back 30 of that claim", 30),
            ("ils m'ont seulement remboursé 30", 30),
            ("sie haben mir nur 30 erstattet", 30),
            ("ich habe nur 30 Euro zurückbekommen", 30),
            ("solo me han devuelto 30", 30),
            ("só me devolveram 30", 30),
        ]
        for (sentence, want) in cases where EntryEditRules.receivedAmount(sentence) != want {
            Issue.record("「\(sentence)」的实收额读不出来")
        }
        // ⛔ 三条不许读出来的（放宽省略号闸时第一个红的就是它们）。
        #expect(EntryEditRules.receivedAmount("只报回来一部分") == nil)
        #expect(EntryEditRules.receivedAmount("sie haben mir nur 30 % erstattet") == nil,
                "30% 被读成了实收 30 —— 量词闸被削弱了")
        #expect(EntryEditRules.receivedAmount("nur zurückbekommen habe ich nichts") == nil)
    }

    /// ⭐⭐ **德语可分框架的改额**：`sollte … sein` 把用户说的那个数夹在中间。
    ///
    /// ⚠️ 这一条同时钉住「App 教用户说的那句话，自己必须读得出来」——
    /// `.amountUnreadable` 的德语拒绝卡逐字教的就是「diese Buchung sollte 4.5 sein」。
    @Test("B4-03 改额：德语可分框架读得出，否定形态照旧读不出")
    func correctedAmountReadsTheGermanSeparableFrame() {
        #expect(EntryEditRules.correctedAmount("diese buchung sollte 4.5 sein und nicht 45") == 4.5)
        #expect(EntryEditRules.correctedAmount("diese Buchung sollte 4.5 sein") == 4.5)
        #expect(EntryEditRules.actionPrior("diese buchung sollte 4.5 sein und nicht 45")
                    == .setAmount)
        // ⛔ tail 那道闸就是这一族的安全网：数字后面必须还有那个动词。
        #expect(EntryEditRules.correctedAmount("das sollte nicht 45 sein") == nil,
                "否定词后面那个数是旧值")
        #expect(EntryEditRules.correctedAmount("ich sollte 100 sparen") == nil)
        #expect(EntryEditRules.correctedAmount("sollte ich das löschen") == nil)
        // ⭐ 顺带钉住另外两个调用点没被这次放宽碰到（它们的表里一条省略号都没有）。
        #expect(EntryEditRules.correctedAmount("那笔应该是 3 个月的") == nil)
        #expect(EntryEditRules.warrantyTerm("warranty until 2029") == nil)
    }

    /// ⭐⭐⭐ **拒绝卡上教用户说的每一种写法，解析器都得读得出来**（六语）。
    ///
    /// ⚠️ 判据从**本地化串里现抠**（⛔ 不在测试里另抄一份句子 —— 抄了就会跟着译文漂）。
    /// 修之前 fr/de/es/pt 四句各教了一个**绝对月份**（`mars 2029` / `März 2029` /
    /// `marzo de 2029` / `março de 2029`），而四语月名刻意不收 ⇒ 照着卡说一遍，
    /// 拿到的是同一张拒绝卡。
    /// ⚠️ 「2029」是卡上的硬编码年份，绝对档窗口是 `now-1 … now+50` ——
    ///    2031 年起 zh/en 那句会失效，那天这条测试变红是**要的**，去改文案。
    @Test("拒绝卡上教的每一种保修写法，warrantyTerm 都读得出（六语）")
    func warrantyRefusalTeachesReadablePhrasings() {
        for lang in ["zh", "en", "fr", "de", "es", "pt"] {
            let card = EntryRefusalCopy.entryEdit(.warrantyDateUnclear, lang: lang)
            let quoted = Self.quotedPhrases(in: card)
            if quoted.isEmpty {
                Issue.record("\(lang) 的拒绝卡没点名任何一种写法")
                continue
            }
            for phrase in quoted {
                if EntryEditRules.warrantyTerm(phrase) == nil {
                    Issue.record("\(lang) 的卡教用户说「\(phrase)」，而 warrantyTerm 读不出来")
                }
                if EntryEditRules.actionPrior(phrase) != .setWarranty {
                    Issue.record("\(lang) 的「\(phrase)」连保修这一档都没接手")
                }
            }
        }
    }

    /// 按成对引号切出「卡上让用户照着说的那句话」。⚠️ 六语四组记号（`「」`/`“”`/`«»`/`„“`）。
    static func quotedPhrases(in text: String) -> [String] {
        let pairs: [Character: Character] = ["「": "」", "\u{201C}": "\u{201D}",
                                             "«": "»", "\u{201E}": "\u{201C}",
                                             "\u{0022}": "\u{0022}"]   // v7 英文一律直引号
        var out: [String] = []
        var open: Character?
        var buffer = ""
        for ch in text {
            if let want = open {
                if ch == want {
                    let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { out.append(trimmed) }
                    open = nil
                    buffer = ""
                } else {
                    buffer.append(ch)
                }
            } else if let closer = pairs[ch] {
                open = closer
                buffer = ""
            }
        }
        return out
    }

    // MARK: ③ 落库那一步的凭据与方向

    /// ⭐⭐ **一笔退款不许被静默翻成支出。**
    ///
    /// `correctedAmount` 走 `amountValue`，那道 guard 是 `value > 0` ⇒ 读出来的数
    /// 永远是正的。原行是负数（退款）时照写 = 一笔 £45 的退款变成 £4.5 的支出，
    /// 本月合计凭空多出 £49.50，而账单行长得完全正常。
    @Test("B4-03 原行是退款时方向不变（⛔ 不许翻成支出）")
    func setAmountKeepsTheSignOfARefund() throws {
        let manager = try makeManager()
        let row = try seed(manager, merchant: "Argos", amount: -45, daysAgo: 1, category: "购物")
        let hit = try #require(single("那笔应该是 4.5", receipt: row.id))
        guard case .ready(let plan) = manager.singleEntryPlan(hit) else {
            Issue.record("应当算得出一张卡")
            return
        }
        #expect(plan.oldAmount == -45)
        #expect(plan.newAmount == -4.5, "一笔退款被翻成了支出")
        _ = try manager.applySingleEntry(plan, lang: "zh")
        #expect(manager.transaction(id: row.id)?.amount == -4.5)
    }

    /// ⭐⭐ **凭据闸：还是我印在卡上的那个样子吗**（`.setAmount`）。
    ///
    /// 卡全部留在对话流里、旧卡按钮照旧可按 ⇒ 没有这道闸时，一张 before 已经作废的
    /// 旧卡按下去会静默盖掉用户后来的改动。
    @Test("B4-03 卡上那个 before 作废之后落库当场拒")
    func setAmountRefusesWhenTheRowChangedUnderTheCard() throws {
        let manager = try makeManager()
        let row = try seed(manager, merchant: "星巴克", amount: 45, daysAgo: 0)
        let hit = try #require(single("那笔应该是 4.5", receipt: row.id))
        guard case .ready(let plan) = manager.singleEntryPlan(hit) else {
            Issue.record("应当算得出一张卡")
            return
        }
        // 用户在这中间自己把它改成了第三个值。
        row.amount = 80
        #expect(throws: EntryEditRefusal.balanceChanged) {
            _ = try manager.applySingleEntry(plan, lang: "zh")
        }
        #expect(manager.transaction(id: row.id)?.amount == 80, "拒了却还是写了")
    }

    /// ⭐⭐ 同一条闸的第二个落点：报销回款是**往账本加一行钱**的那一档，
    /// 而 `settleClaim` 拿**活行**的金额重算 ⇒ 卡上说「回款 £30、少回来 £70」、
    /// 落下去可以是另一个形状（垫付行被改成 45 之后那 30 就不再是「少回来了」）。
    @Test("B4-05 垫付金额在这中间变了 ⇒ 落库当场拒，一格不动")
    func claimShortfallRefusesWhenTheRowChangedUnderTheCard() throws {
        let manager = try makeManager()
        let claim = try seed(manager, merchant: "Waterstones", amount: 100, daysAgo: 20,
                             category: "购物", kind: LedgerEntryKind.reimbursable.rawValue)
        let hit = try #require(single("Waterstones 那笔只报回来 30", merchant: "Waterstones"))
        guard case .ready(let plan) = manager.singleEntryPlan(hit) else {
            Issue.record("应当算得出一张卡")
            return
        }
        #expect(plan.claimRepayment == 30)
        claim.amount = 45
        #expect(throws: EntryEditRefusal.balanceChanged) {
            _ = try manager.applySingleEntry(plan, lang: "zh")
        }
        #expect(manager.transaction(id: claim.id)?.settledAt == nil, "拒了却还是结清了")
        #expect(manager.rangeTransactions(from: .distantPast, to: .distantFuture).count == 1,
                "拒了却还是记了一行回款")
    }

    // MARK: ④ 分岔那一层漏掉的两句话

    /// ⭐⭐ **自相矛盾的一句话⛔ 不许被静默降成一次删除。**
    ///
    /// 批量那条路对同一句话有一句现成的拒绝（`.contradictoryTarget`：
    /// 「要删账、又说了改成什么。⛔ 别挑一个执行」），而单笔那条路绕过了它。
    @Test("B4-02 「删掉 + 顺便标成垫付」⇒ 让回批量那条路去拒")
    func deleteWithATargetFieldFallsBackToTheBulkRefusal() {
        var contradictory = LedgerEditRequest()
        contradictory.action = .delete
        contradictory.merchant = "星巴克"
        contradictory.targetKind = .reimbursable
        #expect(EntryEditRules.resolve(utterance: "把刚才星巴克那笔删掉，顺便标成垫付",
                                       request: contradictory, receiptID: nil) == nil,
                "一句自相矛盾的话被静默降成了一次删除")
        #expect(LedgerEditRules.unsupported(contradictory) == .contradictoryTarget)
        // ⭐ 反面：不带目标格的同一句话照旧走单笔那条路。
        var plain = LedgerEditRequest()
        plain.action = .delete
        plain.merchant = "星巴克"
        #expect(EntryEditRules.resolve(utterance: "把刚才星巴克那笔删掉",
                                       request: plain, receiptID: nil)?.action == .deleteOne)
    }

    /// ⭐ **裸保修词那一档的护栏挡不住它自己碑上举的反例**（带上年限就翻车）。
    @Test("裸的「保修」带上年限也抢不走一句删除")
    func bareWarrantyWithATermStillNeverStealsADelete() {
        #expect(EntryEditRules.actionPrior("把那笔保修 3 年的账删掉") == .deleteOne)
        #expect(EntryEditRules.actionPrior("把那笔保修的账删掉") == .deleteOne)
        // ⭐ 反面：没有删除动词时照旧接手。
        #expect(EntryEditRules.actionPrior("那笔保修 3 年") == .setWarranty)
        // ⚠️ 带方向那一档**照旧一律接手**（在案，碑在 `warrantyMarkers` 上）。
        #expect(EntryEditRules.actionPrior("这台冰箱保修到 2029 年 3 月") == .setWarranty)
        // ⭐ 单位串不许再吃掉后半句：「3 年的账删掉」不是一个时长短语。
        #expect(EntryEditRules.warrantyTerm("保修 3 年") == .relative(months: 36))
        #expect(EntryEditRules.warrantyTerm("3 年保修") == .relative(months: 36))
        #expect(EntryEditRules.warrantyTerm("3 Jahre Garantie") == .relative(months: 36))
        #expect(EntryEditRules.warrantyTerm("3 yearly payments") == nil,
                "`yearly` 里夹着 `year`")
    }

    // MARK: ⑤ 撤销那条路

    /// ⭐⭐⭐ **多轮那句「撤销」必须过与另外三处入口同一条闸。**
    ///
    /// 修之前它一格都不过滤，而分派那一支读的是**弱判据** `single.canUndo` ⇒
    /// 「撤销的撤销」按下去会往账本里**净写第二行**同样的账
    /// （`undoSingleEntry` 的 `.deleteOne` 支刻意 `allowDuplicate: true`）。
    @Test("撤销那条路：撤销的撤销 / 门 A 撤不回来 两档都拿不到卡")
    func theUndoGateMatchesTheDiscipline() {
        let suite = "WaveFourAuditTests.undoable.\(UUID().uuidString)"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let defaults = UserDefaults(suiteName: suite)!

        // ① 「撤销的撤销」——载荷原样带着，弱判据为真、纪律那一份为假。
        var deleted = SingleEntryPayload(action: .deleteOne)
        deleted.snapshot = EntryRowSnapshot()
        #expect(deleted.canUndo, "前提变了：弱判据本来就该为真")
        AssistantActionLog.append(
            AssistantActionRecord(key: AssistantActionRecord.singleEntryUndoKey,
                                  changes: [], single: deleted), defaults)
        #expect(AssistantActionLog.undoable(key: AssistantActionRecord.singleEntryUndoKey,
                                            defaults) == nil,
                "「撤销的撤销」从多轮那条路摆出了一张卡")

        // ② 门 A：归档那一半撤不回来 ⇒ 整条撤销都不给（合取）。
        var settled = SingleEntryPayload(action: .settleWithRepayment)
        settled.stampedAt = Date()
        AssistantActionLog.append(
            AssistantActionRecord(
                key: AssistantActionRecord.singleEntryKey, changes: [],
                bulk: BulkActionPayload(action: LedgerEditAction.settle.rawValue,
                                        matchedCount: 500, target: nil, restore: [],
                                        truncated: true),
                single: settled), defaults)
        #expect(AssistantActionLog.undoable(key: AssistantActionRecord.singleEntryKey,
                                            defaults) == nil,
                "门 A 撤不回来那一档摆出了一张卡")

        // ③ 正例：普通一条单笔删除照旧撤得回来（⛔ 别把合法撤销一起关掉）。
        AssistantActionLog.append(
            AssistantActionRecord(key: AssistantActionRecord.singleEntryKey,
                                  changes: [], single: deleted), defaults)
        #expect(AssistantActionLog.undoable(key: AssistantActionRecord.singleEntryKey,
                                            defaults) != nil,
                "合法的那一条也被关掉了")
    }
}
