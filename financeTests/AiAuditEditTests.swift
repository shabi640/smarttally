//
//  AiAuditEditTests.swift
//  financeTests
//
//  **AI 接口审计 · 2026-09-06 · 修复路「改」的会红读者**
//  （批量 = `LedgerEditSchema.swift`，单笔 = `EntryEditSchema.swift`；
//   报告 `docs/ai-audit-2026-09-06/fix-edit.md` —— 仓内副本，与 scratchpad 原件逐字相同、只多文首一段现状注）。
//
//  ⚠️ 每一条修法配**两条**测试：一条修前必红的读者 + 一条方向相反的哨兵
//     （「这条判据别顺手放宽」）。
//  ⚠️ 零 `import FoundationModels`：这里测的全是模型**外围**的纯代码判据。
//  ⚠️ `#expect` 的第二参是 `Comment?`，只收单个字面量 —— ⛔ 不许拼接（CLAUDE.md）。
//
//  ## ⭐ 为什么单笔那一层的读者只能长在这里
//  `scripts/ailab/trace` 编不进 `EntryRef` / `EntryEditSchema`（它们引用 `Transaction`
//  那棵 SwiftData 树，BRIEF §3.1 明写着）⇒ 那一层的每一条判据在 Mac 命令行上验不了，
//  **这个文件就是它唯一的机器读者**。
//

import Testing
import Foundation
@testable import finance

// MARK: - 脚手架（⚠️ 与 `WaveFourCoverageTests` 同形 —— 测的是同一条 `resolve`）

private let zhCategories = ["餐饮", "日用", "交通", "购物", "娱乐", "账单", "订阅", "医疗", "房租"]
private let enCategories = ["Dining", "Groceries", "Transport", "Shopping",
                            "Entertainment", "Bills", "Subscriptions", "Health", "Rent"]
private let zhAccounts = ["健身卡", "地铁卡"]
private let enAccounts = ["Gym card", "Oyster card"]

/// 「改」动词第二跳的产物。⚠️ `merchant` 是**模型那一格**（探针 `--no-model` 判不了它，
/// 所以这一族只能在这里喂）。
private func edit(_ text: String,
                  merchant: String? = nil,
                  categories: [String] = zhCategories,
                  accounts: [String] = []) -> LedgerEditRequest {
    LedgerEditRules.resolve(utterance: text,
                            raw: merchant.map { ["merchant": $0] } ?? [:],
                            categories: categories,
                            accounts: accounts)
}

// MARK: - ① 落地卡⛔ 不许同时当筛选维（报告 §2.1）

struct AiAuditEditAccountFilterTests {

    @Test("归到某张卡时，那张卡⛔ 不再当筛选维（修前 account=健身卡 ⇒ 幂等闸滤空 ⇒ 改 0 笔）")
    func landingCardIsNotAFilter() {
        let r = edit("把这个月所有 Keep 的账都归到健身卡", merchant: "Keep", accounts: zhAccounts)
        #expect(r.action == .setAccount)
        #expect(r.targetAccount == "健身卡")
        #expect(r.account == nil, "落地卡不许同时当筛选维")
        #expect(r.merchant == "Keep")
        #expect(LedgerEditRules.unsupported(r) == nil)
    }

    @Test("合并两张卡：源卡当筛选维、目标卡当落地卡", arguments: [
        ("把地铁卡合并到健身卡", "地铁卡", "健身卡", zhAccounts),
        ("merge the Oyster card into the Gym card", "Oyster card", "Gym card", enAccounts),
    ])
    func mergeKeepsBothCards(text: String, source: String, target: String, accounts: [String]) {
        let r = edit(text, categories: enCategories, accounts: accounts)
        #expect(r.action == .setAccount)
        #expect(r.account == source, "源卡是筛选维")
        #expect(r.targetAccount == target, "目标卡是落地卡")
        #expect(LedgerEditRules.unsupported(r) == nil)
    }

    @Test("⛔ 反向哨兵：没有落地卡时，卡名照旧是筛选维")
    func plainCardFilterSurvives() {
        let r = edit("把健身卡里的账都改成日用", accounts: zhAccounts)
        #expect(r.action == .recategorize)
        #expect(r.account == "健身卡")
        #expect(r.targetAccount == nil)
    }
}

// MARK: - ② 商户闸：后缀位 / 句首 / 指代短语 / 词边界（报告 §2.3–§2.5）

struct AiAuditEditMerchantGateTests {

    @Test("候选后面紧跟账本位置词 ⇒ 站的是店名位（中文领属结构）", arguments: [
        ("老王的都结清了", "老王的", "老王"),
        ("Waterstones 那笔只报回来 30", "Waterstones", "Waterstones"),
        ("上个月 Waterstones 的都标成报税要用", "Waterstones", "Waterstones"),
        ("Tesco 这个月的账都改成日用", "Tesco", "Tesco"),
    ])
    func trailingScopeCountsAsMerchantPosition(text: String, raw: String, expected: String) {
        #expect(edit(text, merchant: raw).merchant == expected)
    }

    @Test("「老王的都结清了」整句：结清 + 全部时间 + 零拒绝")
    func counterpartyAtSentenceStart() {
        let r = edit("老王的都结清了", merchant: "老王的")
        #expect(r.action == .settle)
        #expect(r.period == .allTime)
        #expect(LedgerEditRules.unsupported(r) == nil, "用户明明点了名，⛔ 不许 needsNarrowerScope")
    }

    @Test("⛔ 反向哨兵：`from` 只在句首那一支算范围词 —— everything 不是店名")
    func everythingIsNotAMerchant() {
        let r = edit("delete everything from last month",
                     merchant: "everything", categories: enCategories)
        #expect(r.merchant == nil)
        #expect(r.isExplicitlyEverything == false)
        #expect(LedgerEditRules.unsupported(r) == .needsNarrowerScope)
    }

    /// ⭐ 2026-09-07 订正断言（原写 `.needsNarrowerScope`）：同一批把「贵的 / 大额」这一族
    /// 收进了商户格停用词表，落点从「零筛选维」那条**通用**拒绝升成 `.amountSelection` 这条
    /// **点名的**拒绝 —— 那条枚举的碑逐字写着它留给「说不出一个数」的那一族。
    /// ⛔ 别改回去：改回去等于把点名拒绝换成通用拒绝。判据（商户格不许留住它）一个字没松。
    @Test("指代短语⛔ 不进商户格：说不出一个数的按金额挑账落回点名拒绝")
    func deicticPhraseIsNotAMerchant() {
        let r = edit("把贵的那几笔都删了", merchant: "贵的那几笔")
        #expect(r.merchant == nil)
        #expect(r.action == .delete)
        #expect(LedgerEditRules.unsupported(r) == .amountSelection)
    }

    @Test("⛔ 反向哨兵：真店名不受指代短语那道闸影响")
    func realMerchantSurvivesDeicticGate() {
        let r = edit("把这个月所有 Nando's 的账都删掉", merchant: "Nando's")
        #expect(r.merchant == "Nando's")
        #expect(LedgerEditRules.unsupported(r) == nil)
    }

    /// ⭐ 2026-09-07 订正断言（原写 `merchant == nil` + `.needsNarrowerScope`）：
    /// 这条测试钉的**原则**没变、代码也一个字没松 —— ⛔ 照抄模型那个 `Uber` 仍然不许发生。
    /// 变的是**否决之后的落点**：同一批加了「前缀吸附」，把候选换成**用户自己在原话里
    /// 打的那个整词** `ubereats` —— 比 `Uber` 更窄，也正是他点名的那家店。
    /// 碑与五条护栏在 `LedgerEditRules.snappedMerchant` 上。
    @Test("拉丁候选走词边界：`Uber` 夹在 `ubereats` 里 ⇒ 吸附成用户写的那个整词")
    func latinMerchantMustOccurAsWord() {
        let r = edit("delete all my ubereats entries this month",
                     merchant: "Uber", categories: enCategories)
        #expect(r.merchant == "ubereats", "⛔ 不许照抄模型那个 uber，要吸附成用户写的整词")
        #expect(LedgerEditRules.unsupported(r) == nil)
    }

    /// ⛔ 反向哨兵：**中缀 / 后缀**那一族照旧整格丢掉（吸附只接「词首」那一支）。
    @Test("⛔ 反向哨兵：中缀那一族照旧误拒", arguments: [
        ("my parent is visiting, delete all my rent entries", "ent"),
        ("delete all my Asda entries this month", "as"),
    ])
    func infixCandidatesStillFallThrough(text: String, raw: String) {
        #expect(edit(text, merchant: raw, categories: enCategories).merchant == nil)
    }

    @Test("⛔ 反向哨兵：真的独立成词 / 汉字包围 / 带撇号的店名一律照旧过", arguments: [
        ("delete all my Uber entries this month", "Uber", "Uber", enCategories),
        ("这个月所有 tesco 的账都改成日用", "tesco", "tesco", zhCategories),
        ("把上个月所有ubereats的账都删了", "ubereats", "ubereats", zhCategories),
        ("these Nando's ones aren't shared any more", "Nando's", "Nando's", enCategories),
    ])
    func wordBoundaryGateKeepsRealNames(text: String, raw: String,
                                        expected: String, categories: [String]) {
        #expect(edit(text, merchant: raw, categories: categories).merchant == expected)
    }
}

// MARK: - ③ 分类筛选维的词边界（报告 §2.8）

struct AiAuditEditCategoryWordTests {

    @Test("`Rent` 夹在 `uber entries` 里 ⇒ ⛔ 不许凭空多一个筛选维")
    func phantomCategoryFilterIsGone() {
        let r = edit("delete all my Uber entries this month",
                     merchant: "Uber", categories: enCategories)
        #expect(r.category == nil, "用户没说过 Rent")
        #expect(r.merchant == "Uber")
    }

    @Test("⛔ 反向哨兵：真的说出口的筛选分类照旧读得出", arguments: [
        ("把这个月餐饮的账都改成日用", "餐饮", zhCategories),
        ("move last month's Dining entries into Groceries", "Dining", enCategories),
    ])
    func realCategoryFilterSurvives(text: String, expected: String, categories: [String]) {
        #expect(edit(text, categories: categories).category == expected)
    }
}

// MARK: - ④ 改币种：英文半边由「两支不同币种」这条机制接住（报告 §2.7）

struct AiAuditEditCurrencyRefusalTests {

    @Test("一句话点了两支币种 ⇒ fieldEdit（英文半边此前一条标记都没有）")
    func twoCurrenciesMeanFieldEdit() {
        #expect(LedgerEditRules.refusal(for: "that entry should be in euros not pounds") == .fieldEdit)
        #expect(LedgerEditRules.mentionsCurrencyChange("that entry should be in euros not pounds"))
    }

    @Test("⛔ 反向哨兵：只有一支币种 / 一支都没有的批量句照旧不落 fieldEdit", arguments: [
        "delete all my Uber entries this month",
        "把上个月所有欧元的账都改成日用",
        "recategorise all my Tesco entries as Groceries",
    ])
    func oneCurrencyIsNotAFieldEdit(text: String) {
        #expect(LedgerEditRules.mentionsCurrencyChange(text) == false)
    }

    @Test("⛔ 反向哨兵：中文那半的标记一个字没动")
    func chineseCurrencyMarkerStillRefuses() {
        #expect(LedgerEditRules.refusal(for: "把那笔币种改成欧元") == .fieldEdit)
    }
}

// MARK: - ⑤ 上一轮遗留的四段判据（报告 §1）—— 补上会红的读者

struct AiAuditEditShadowedDeleteTests {

    @Test("摘标句里的裸 `remove` 被更长条目盖住 ⇒ ⛔ 不算一次删除", arguments: [
        ("remove the tax mark from all the Amazon entries", "Amazon"),
        ("remove the shared flag from all my Nando's entries", "Nando's"),
    ])
    func removeInsideALongerPhraseIsNotDelete(text: String, merchant: String) {
        let r = edit(text, merchant: merchant, categories: enCategories)
        #expect(r.action != .delete, "一句摘标被答成删除卡是不可撤销的错")
        #expect(LedgerEditRules.unsupported(r) == nil)
    }

    @Test("摘标句的方向读得出来")
    func removeMarkKeepsDirection() {
        #expect(edit("remove the tax mark from all the Amazon entries",
                     merchant: "Amazon", categories: enCategories).targetTaxTag == false)
        #expect(edit("remove the shared flag from all my Nando's entries",
                     merchant: "Nando's", categories: enCategories).targetSplit == false)
    }

    @Test("⛔ 反向哨兵：一句货真价实的删除照旧是删除")
    func plainRemoveIsStillDelete() {
        let r = edit("remove all my Uber entries from this month",
                     merchant: "Uber", categories: enCategories)
        #expect(r.action == .delete)
    }

    @Test("⛔ 反向哨兵：有一次出现没被盖住 ⇒ 照旧 delete ⇒ 照旧走自相矛盾那道闸")
    func oneUncoveredOccurrenceKeepsDelete() {
        let text = "remove the tax mark and remove the entries"
        #expect(LedgerEditRules.actionPrior(text) == .delete)
        #expect(LedgerEditRules.deleteMarkerIsShadowed("remove",
                                                       in: AssistantRouterRules.normalize(text)) == false)
    }
}

struct AiAuditEditTargetKindTests {

    @Test("「标成哪一档」的目标说法读得出来（查那张表里没有它们）", arguments: [
        ("mark them as a loan, all the Tom ones", "Tom", LedgerQueryKind.loan),
        ("mark them as savings, all the Monzo ones", "Monzo", LedgerQueryKind.savingsDeposit),
    ])
    func targetOnlyKindPhrases(text: String, merchant: String, kind: LedgerQueryKind) {
        let r = edit(text, merchant: merchant, categories: enCategories)
        #expect(r.action == .setKind)
        #expect(r.targetKind == kind)
        #expect(LedgerEditRules.unsupported(r) == nil)
    }

    @Test("每一处提及都被否定 ⇒ 目标档是普通（⛔ 别把「不再是报销」标成报销）")
    func allNegatedMentionsMeanPlain() {
        #expect(LedgerEditRules.targetKindPrior("the Uber ones aren't expense claims any more") == .plain)
        #expect(LedgerEditRules.kindMentionsAreAllNegated(
            .reimbursable, in: "the Uber ones aren't expense claims any more"))
    }

    @Test("⛔ 反向哨兵：有一处正面提及 ⇒ 照旧那一档", arguments: [
        "把没报销的都标成垫付",
        "这个月所有星巴克的账都标成垫付",
    ])
    func onePositiveMentionKeepsTheKind(text: String) {
        #expect(LedgerEditRules.kindMentionsAreAllNegated(.reimbursable, in: text) == false)
        #expect(LedgerEditRules.targetKindPrior(text) == .reimbursable)
    }
}

struct AiAuditEditSplitAndCardTests {

    @Test("`as split` 既选得中这一档、也判得出方向")
    func asSplitPicksAndPointsTheDirection() {
        let r = edit("flag all my Wagamama entries as split",
                     merchant: "Wagamama", categories: enCategories)
        #expect(r.action == .setSplit)
        #expect(r.targetSplit == true)
        #expect(LedgerEditRules.unsupported(r) == nil)
    }

    @Test("⛔ 反向哨兵：共享标的两个方向都判得出", arguments: [
        ("mark all my Nando's entries from last month as shared", true),
        ("these Nando's ones aren't shared any more", false),
    ])
    func splitDirectionBothWays(text: String, expected: Bool) {
        #expect(LedgerEditRules.targetSplitPrior(text) == expected)
    }

    @Test("「把卡名清掉」选中改卡档并判得出「清空」")
    func clearCardNamePicksAndClears() {
        let r = edit("把这个月所有 Keep 的账的卡名清掉", merchant: "Keep", accounts: zhAccounts)
        #expect(r.action == .setAccount)
        #expect(r.clearsAccount == true)
        #expect(r.targetAccount == nil)
        #expect(LedgerEditRules.unsupported(r) == nil)
    }

    @Test("⛔ 反向哨兵：改名不是清空")
    func renameIsNotAClear() {
        let r = edit("把健身卡改名成健身年卡", accounts: zhAccounts)
        #expect(r.action == .setAccount)
        #expect(r.clearsAccount == false)
        #expect(r.targetAccount == "健身年卡")
    }
}

// MARK: - ⑥ 单笔那一层（⚠️ Mac 探针编不到 —— 这里是它唯一的机器读者）

struct AiAuditSingleEntryEditTests {

    /// 「改」动词那一跳的产物，喂给单笔层。
    private func single(_ text: String, merchant: String? = nil,
                        receipt: UUID? = UUID()) -> EntryEditRequest? {
        EntryEditRules.resolve(utterance: text,
                               request: edit(text, merchant: merchant),
                               receiptID: receipt)
    }

    // MARK: 「刚才记错了，是 35」（报告 §2.9）

    @Test("「刚才记错」是一个单数指示语")
    func justLoggedItWrongIsSingular() {
        #expect(EntryEditRules.pointsAtOneEntry("刚才记错了，是 35"))
        #expect(EntryEditRules.actionPrior("刚才记错了，是 35") == .setAmount)
    }

    @Test("新值从原话里读出来（⛔ 模型见不到这一格）", arguments: [
        ("刚才记错了，是 35", 35.0),
        ("刚才记错了是 35", 35.0),
        ("I got that wrong, I meant 35", 35.0),
    ])
    func correctionReadsTheNumber(text: String, expected: Double) {
        #expect(EntryEditRules.correctedAmount(text) == expected)
    }

    @Test("整句落成一次单笔改额，指的是回执那一笔")
    func correctionLandsOnJustLogged() throws {
        let id = UUID()
        let request = try #require(single("刚才记错了，是 35", receipt: id))
        #expect(request.action == .setAmount)
        #expect(request.newAmount == 35)
        #expect(request.ref == .justLogged(id), "没有筛选维 ⇒ 回执那一笔")
    }

    @Test("⛔ 反向哨兵：批量句一个都不许掉进单笔层", arguments: [
        "把上个月的账都改成 50",
        "这些都记错了，是 35",
        "所有星巴克的账都改成 50",
    ])
    func batchSentencesNeverReachTheSingleLayer(text: String) {
        #expect(EntryEditRules.actionPrior(text) == nil)
    }

    // MARK: 「洗衣机保修三年」（报告 §2.10）

    @Test("读不出年限也接手 ⇒ 落一句点名的「保修到哪个月」")
    func chineseNumeralWarrantyStillLandsOnWarranty() throws {
        #expect(EntryEditRules.actionPrior("洗衣机保修三年") == .setWarranty)
        #expect(EntryEditRules.warrantyTerm("洗衣机保修三年") == nil, "汉字数字全 App 不认（在案）")
        let request = try #require(single("洗衣机保修三年"))
        #expect(request.action == .setWarranty)
        #expect(request.warranty == nil, "⇒ warrantyDateUnclear，⛔ 不替用户补一个月份")
    }

    @Test("⛔ 反向哨兵：带删除动词的保修句照旧是删除", arguments: [
        "把那笔保修 3 年的账删掉",
        "把那笔保修的账删掉",
    ])
    func warrantyWordNeverStealsADelete(text: String) {
        #expect(EntryEditRules.actionPrior(text) == .deleteOne)
    }

    @Test("⛔ 反向哨兵：没有时长单位的裸保修词照旧不接手")
    func bareWarrantyWordStillDeclines() {
        #expect(EntryEditRules.mentionsWarrantyDuration("这台冰箱有保修") == false)
        #expect(EntryEditRules.actionPrior("这台冰箱有保修") == nil)
    }

    @Test("能读出年限的照旧读得出（相对档 / 绝对档）")
    func readableWarrantyTermsUnchanged() {
        #expect(EntryEditRules.warrantyTerm("刚才那笔保修 3 年") == .relative(months: 36))
        #expect(EntryEditRules.warrantyTerm("这台冰箱保修到 2029 年 3 月") == .absolute(year: 2029, month: 3))
    }

    // MARK: 「撤销刚才那笔」（报告 §2.11）

    @Test("宾语是一笔账的「撤销 / undo」= 删掉那一笔", arguments: [
        "撤销刚才那笔",
        "undo that entry",
    ])
    func undoWithAnEntryObjectDeletesThatOne(text: String) {
        #expect(EntryEditRules.actionPrior(text) == .deleteOne)
    }

    @Test("⛔ 反向哨兵：宾语是助手自己的那一族⛔ 不许掉进单笔删除", arguments: [
        "撤销你刚才那步",
        "把你刚才改的撤了",
        "undo what you just did",
        "undo your last change",
    ])
    func undoAimedAtTheAssistantNeverDeletesAnEntry(text: String) {
        #expect(EntryEditRules.actionPrior(text) == nil, "那是 assistantUndoLast，⛔ 不是删一笔账")
    }

    @Test("⛔ 反向哨兵：裸的「撤销 / undo」没有宾语 ⇒ 这一层不接手", arguments: [
        "撤销",
        "undo",
    ])
    func bareUndoDeclines(text: String) {
        #expect(EntryEditRules.actionPrior(text) == nil)
    }
}

// MARK: - ⑨ 商户闸的前缀吸附与位置扩容（2026-09-07 第二跳参数批）

/// 六条修法各配「一条修前必红的读者 + 一条方向相反的哨兵」（文件头那条纪律）。
/// ⚠️ 三条护栏是**对抗验伪**打出来的，每一条都钉在这里：
///  · 多词店名⛔ 不许被吸成其中一个 token（`Everyman Cinema` → `Cinema`）；
///  · 句首谓语位⛔ 不许在句子已经有批量动作词时开口（`公司只报了 30，剩下的账都删掉`）；
///  · 形容词停用词的落点是**点名拒绝**，⛔ 不是把商户格抹掉（抹掉会让范围变宽）。
@Suite("商户闸 · 前缀吸附 / 句首谓语位 / 形容词停用词（2026-09-07）")
struct AiAuditMerchantGateSecondHopTests {

    // ── 前缀吸附 ──────────────────────────────────────────────────────────
    @Test("模型把店名截短 ⇒ 吸附回原话里那个整词", arguments: [
        ("mark all my Waterstons entries as tax relevant", "Waterston", "Waterstons", enCategories),
        ("delete all my ubereats entries this month", "Uber", "ubereats", enCategories),
        ("把上个月所有 Tescos 的账都改成日用", "Tesco", "Tescos", zhCategories),
    ])
    func snapsTruncatedMerchant(text: String, raw: String, expected: String, categories: [String]) {
        #expect(edit(text, merchant: raw, categories: categories).merchant == expected)
    }

    /// ⛔⛔ 这一条是吸附全部的安全性：多词专名被吸成一个 token 会比用户点名的店**更宽**。
    @Test("⛔ 反向哨兵：多词店名⛔ 不许被吸成其中一个 token", arguments: [
        ("delete all my Everyman Cinema entries", "cine"),
        ("unshare all the Pizza Express entries from this month", "expres"),
        ("delete all my Pizza Express entries", "pizz"),
    ])
    func doesNotSnapToOneTokenOfAMultiWordName(text: String, raw: String) {
        #expect(edit(text, merchant: raw, categories: enCategories).merchant == nil)
    }

    /// ⚠️ 这里刻意**不用** `Rent` 举例：它在 `enCategories` 里，会被闸 ③（分类名）丢掉，
    ///   与吸附无关 —— 一条测试同时踩两道闸，下次别人改闸 ③ 会在这里收到一条假红。
    @Test("⛔ 反向哨兵：本来就是整词的，吸附一个字都不碰", arguments: [
        ("delete all my Uber entries this month", "Uber", "Uber"),
        ("delete all my Costa entries this month", "Costa", "Costa"),
        ("这个月所有 tesco 的账都改成日用", "tesco", "tesco"),
    ])
    func snapLeavesWholeWordsAlone(text: String, raw: String, expected: String) {
        let cats = text.contains("的账") ? zhCategories : enCategories
        #expect(edit(text, merchant: raw, categories: cats).merchant == expected)
    }

    // ── 句首谓语位 ────────────────────────────────────────────────────────
    @Test("句首商户 + 报销差额谓语 ⇒ 留住商户", arguments: [
        ("Waterstones only reimbursed 30 of the 60", "Waterstones", "Waterstones", enCategories),
        ("星巴克只报回来 30", "星巴克", "星巴克", zhCategories),
    ])
    func leadingPredicateKeepsMerchant(text: String, raw: String, expected: String, categories: [String]) {
        #expect(edit(text, merchant: raw, categories: categories).merchant == expected)
    }

    /// ⛔⛔ 对抗验伪的反例：`X only reimbursed` 里的 X 是**报销方**不是店 ——
    /// 句子里已经有批量动作词时这一支必须闭嘴，否则一次明确的拒绝会变成真的删除卡。
    @Test("⛔ 反向哨兵：句里已有批量动作词 ⇒ 句首谓语位闭嘴", arguments: [
        ("公司只报了 30，剩下的账都删掉", "公司", zhCategories),
        ("星巴克只报回来 30，剩下的账都删掉", "星巴克", zhCategories),
    ])
    func leadingPredicateStaysShutWhenAnActionIsNamed(text: String, raw: String, categories: [String]) {
        let r = edit(text, merchant: raw, categories: categories)
        #expect(r.merchant == nil)
        #expect(LedgerEditRules.unsupported(r) == .needsNarrowerScope)
    }

    @Test("⛔ 反向哨兵：主语代词与回执指代照旧不进商户格", arguments: [
        ("they only paid back 30 of that claim", "they"),
        ("Waterstones only reimbursed 30, the one I just logged", "Waterstones"),
        ("Anna paid me back", "Anna"),
    ])
    func pronounsAndReceiptDeicticStayOut(text: String, raw: String) {
        #expect(edit(text, merchant: raw, categories: enCategories).merchant == nil)
    }

    // ── 形容词停用词 ──────────────────────────────────────────────────────
    /// ⭐ 落点是 `.amountSelection` 这条**点名的**拒绝，⛔ 不是把商户格抹掉。
    @Test("金额形容词进商户格 ⇒ 点名拒绝", arguments: [
        ("delete all my big entries from last month", "big", enCategories),
        ("delete all my entries with big amounts", "big", enCategories),
        ("把这个月餐饮里大额的都删了", "大额", zhCategories),
        ("把所有账里大额的都删了", "大额的", zhCategories),
        ("把贵的账都删了", "贵的", zhCategories),
    ])
    func amountAdjectiveIsANamedRefusal(text: String, raw: String, categories: [String]) {
        let r = edit(text, merchant: raw, categories: categories)
        #expect(r.merchant == nil)
        #expect(LedgerEditRules.unsupported(r) == .amountSelection)
    }

    /// ⛔⛔ 这一条钉的是「整串相等，⛔ 不是子串」：子串口径会当场毁掉一整族真店名。
    @Test("⛔ 反向哨兵：夹着停用词的真店名一个都不许掉", arguments: [
        ("delete all my Bigos entries", "Bigos", "Bigos", enCategories),
        ("delete all my Old Spitalfields entries", "Old Spitalfields", "Old Spitalfields", enCategories),
        ("delete all my Cheapside Coffee entries", "Cheapside Coffee", "Cheapside Coffee", enCategories),
        ("把便宜坊的账都删了", "便宜坊", "便宜坊", zhCategories),
        ("把大润发的账都删了", "大润发", "大润发", zhCategories),
    ])
    func realShopNamesContainingStopwordsSurvive(text: String, raw: String,
                                                 expected: String, categories: [String]) {
        #expect(edit(text, merchant: raw, categories: categories).merchant == expected)
    }

    // ── 第一人称并列剪枝 ──────────────────────────────────────────────────
    @Test("结清那一档：剪掉并列的自己，剩下的名字重走整条闸链")
    func settlePrunesFirstPersonPair() {
        #expect(edit("我和小李在帝豪饭店的账都结清了", merchant: "我和帝豪饭店").merchant == "帝豪饭店")
    }

    /// ⛔⛔ 对抗验伪的反例：剪枝只许在 `.settle` 一档重试 —— 别的动词上剪出一个名字
    /// 会把「这几笔」这种点名几行的话放宽成「所有那个人的账」。
    /// ⛔⛔ 钉的是「剪枝只在 `.settle` 一档重试」：别的动词上剪出一个人名，会把
    /// 「那几笔」这种点名几行的话放宽成「所有那个人的账」。
    /// ⚠️ 断言写的是「**没有**变成剪完的那个名字」，⛔ 不是「整格为空」——
    ///   `我和小李` 这个候选本身能不能过闸链是**另一条判据**（闸 ④ 的后缀位），
    ///   与剪枝无关；把两件事写进一条断言，下次别人改闸 ④ 会在这里收到一条假红。
    @Test("⛔ 反向哨兵：非结清档⛔ 不剪（范围不许被放宽）")
    func pruningIsSettleOnly() {
        #expect(LedgerEditRules.prunedFirstPersonPair("我和小李") == "小李")
        #expect(edit("把我和小李那几笔都改成餐饮", merchant: "我和小李").merchant != "小李")
        #expect(edit("我和小李在星巴克的账都结清了", merchant: "我和星巴克").merchant == "星巴克",
                "结清那一档照旧要剪")
    }

    @Test("⛔ 反向哨兵：剪完太短的一律回 nil（⛔ 别让两字母串进按子串判的商户维）")
    func prunedNameMustBeLongEnough() {
        #expect(LedgerEditRules.prunedFirstPersonPair("Me and Em") == nil)
        #expect(LedgerEditRules.prunedFirstPersonPair("我和王") == nil)
    }
}

// MARK: - ⑩ 裸全量整句（2026-09-07 第二跳参数批）

@Suite("裸全量整句 · == 不是 contains（2026-09-07）")
struct BareWipeSentenceTests {

    @Test("裸全量整句：中英各半 + 大小写 / 空白 / 句末标点变体一律命中", arguments: [
        "delete everything", "Delete Everything", "delete everything!", "  delete   everything  ",
        "remove everything", "wipe everything", "clear out everything", "get rid of everything",
        "全删了", "全删掉", "全部删了", "全部删掉", "全都删了", "全都删掉", "全删了。",
    ])
    func bareWipeHits(_ s: String) {
        #expect(AssistantRouterRules.isBareWipeSentence(s))
    }

    /// ⛔⛔ 这一条是整条改动全部的安全性：任何一天有人把 `==` 改成 `contains`，这里当场红。
    @Test("⛔ 反向哨兵：含子串而不整句的一条都不许命中", arguments: [
        "delete everything from last month", "delete everything over 200 this month",
        "remove everything I logged at Starbucks this month", "delete everything from Tesco",
        "file everything from Uber last month under Transport",
        "把上个月的娱乐全删掉", "帮我把微信里的聊天记录都删掉", "把对话清空",
    ])
    func bareWipeMisses(_ s: String) {
        #expect(!AssistantRouterRules.isBareWipeSentence(s))
    }

    @Test("落点：全表 + allTime，且那几句被修饰过的一条都没被放大", arguments: [
        ("delete everything", true, LedgerQueryPeriod.allTime),
        ("全删了", true, LedgerQueryPeriod.allTime),
        ("delete everything from last month", false, LedgerQueryPeriod.lastPeriod),
        ("把上个月的娱乐全删掉", false, LedgerQueryPeriod.lastPeriod),
    ])
    func bareWipeLandsOnTheWholeLedger(text: String, everything: Bool, period: LedgerQueryPeriod) {
        let r = edit(text)
        #expect(r.isExplicitlyEverything == everything)
        #expect(r.period == period)
    }
}

// MARK: - ⑪ recategorize 的目标分类：系动词形态 + 词边界（2026-09-07）

@Suite("目标分类 · 系动词形态与词边界（2026-09-07）")
struct TargetCategoryCopulaTests {

    @Test("「should all be」/「都该是」能判出目标分类（⛔ 不再掉进筛选维）", arguments: [
        ("Tesco entries from last month should all be Groceries", "Groceries", enCategories),
        ("上个月 Tesco 的账都该是日用", "日用", zhCategories),
        ("这个月所有星巴克的账都应该是餐饮", "餐饮", zhCategories),
    ])
    func copulaFillsTheTargetCategory(text: String, target: String, categories: [String]) {
        let r = edit(text, categories: categories)
        #expect(r.targetCategory == target)
        #expect(r.category == nil, "同一个分类名⛔ 不许同时当筛选维")
    }

    /// ⭐ 2026-09-02 给 `filterCategoryPrior` 补过词边界，目标那一支一直是裸子串。
    @Test("⛔ 反向哨兵：目标分类也要过词边界")
    func targetCategoryNeedsAWordBoundary() {
        #expect(LedgerEditRules.targetCategoryPrior("recategorise all Tesco as groceries",
                                                    categories: enCategories) == "Groceries")
        #expect(LedgerEditRules.targetCategoryPrior("delete all my Rentals entries",
                                                    categories: enCategories) == nil)
    }
}

// MARK: - ⑫ AFM 3 适配（2026-09-22）：无时段词 ⇒ 本期；已知商户先验；金额短语不进商户格

/// 病例是评测台在 AFM 3 上的实测（`scratchpad/afm3-2026-09-22/adapt/actual/P8.diff`）：
/// 十句没有任何时间词的话被填成 `lastPeriod`、三句点了名的商户整格留空（⇒ `needsNarrowerScope` 误拒）、
/// 两句的商户格被灌进「超过 100 的账」。修法全是**模型无关**的代码先验（碑在
/// `LedgerEditRules.resolve` 时段 / 商户那两格与 `sanitizedMerchant` ②d 上）。
@Suite("AI 审计 · 改 · ⑫ AFM 3 适配：时段默认由代码定 + 已知商户先验 + 金额短语")
struct AiAuditEditAfm3Tests {

    private let merchants = ["Tesco", "星巴克", "Starbucks", "Costa", "Asda", "Uber", "Waterstones", "Nando's"]

    private func bulk(_ text: String,
                      raw: [String: String] = [:],
                      categories: [String] = zhCategories,
                      merchants: [String] = []) -> LedgerEditRequest {
        LedgerEditRules.resolve(utterance: text, raw: raw, categories: categories,
                                accounts: [], merchants: merchants)
    }

    @Test("句里一个时段词都没有 ⇒ 所有档都不看模型那一格，落默认本期（P8 十句的形状）", arguments: [
        ("所有 Costa 改成餐饮", "Costa", zhCategories),
        ("Change all my Asda entries to Groceries", "Asda", enCategories),
        ("ordne alle Buchungen bei Tesco als Groceries ein", "Tesco", enCategories),
        ("所有 Waterstones 的账不用报税了", "Waterstones", zhCategories),
        ("markiere alle Waterstones ausgaben für die steuer", "Waterstones", enCategories),
        ("these Nando's ones aren't shared any more", "Nando's", enCategories),
    ])
    func wordlessBulkFallsToThisPeriod(text: String, merchant: String, categories: [String]) {
        #expect(LedgerQueryRules.mentionsPeriodWord(text) == false, "这句话里不该有任何时段词")
        let r = bulk(text, raw: ["period": "lastPeriod", "merchant": merchant], categories: categories)
        #expect(r.period == .thisPeriod, "无时段词的批量落在最小的那一段")
        #expect(LedgerEditRules.unsupported(r) == nil)
    }

    @Test("⛔ 反向哨兵：有时段词的照旧走先验；「所有账 / 有史以来」与结清照旧全部时间", arguments: [
        ("把上周所有 Tesco 改成日用", LedgerQueryPeriod.lastWeek),
        ("有史以来所有 Amazon 都归到购物", .allTime),
        ("把所有账都改成日用", .allTime),
        ("跟老王的账结清了", .allTime),
        ("把上上周所有 Tesco 改成日用", .thisPeriod),
    ])
    func periodWordsAndAllTimeRulesStillWin(text: String, expected: LedgerQueryPeriod) {
        let r = bulk(text, raw: ["period": "lastPeriod"])
        #expect(r.period == expected)
    }

    @Test("已知商户先验：模型整格留空时从账本名单里补回来，范围咽喉照旧放行（P8 三次误拒的形状）", arguments: [
        ("把这个月所有星巴克都标成垫付", "星巴克"),
        ("把这个月所有星巴克的账都不算垫付了", "星巴克"),
        ("remove everything I logged at Starbucks this month", "Starbucks"),
        ("remove everything I logged at starbucks this month", "Starbucks"),
        ("这个月在 Waterstones 买的都标上报税要用", "Waterstones"),
    ])
    func knownMerchantFillsTheGap(text: String, expected: String) {
        let r = bulk(text, merchants: merchants)
        #expect(r.merchant == expected, "回的是账本里的拼写")
        #expect(LedgerEditRules.unsupported(r) == nil, "用户点了名，⛔ 不许再落 needsNarrowerScope")
    }

    @Test("⛔ 反向哨兵：词边界 / 两家并存 ⇒ 商户照旧落空、照旧明确拒绝", arguments: [
        "delete all my ubereats entries this month",
        "delete all my Tesco and Costa entries this month",
    ])
    func knownMerchantStaysConservative(text: String) {
        let r = bulk(text, categories: enCategories, merchants: merchants)
        #expect(r.merchant == nil, "拿不准时的落点必须是拒绝")
        #expect(LedgerEditRules.unsupported(r) == .needsNarrowerScope)
    }

    @Test("⛔ 反向哨兵：说了「刚才」时商户照旧让给回执那一笔（波 4 的碑，先验走的是同一道闸）")
    func receiptDeicticStillDropsTheMerchant() {
        #expect(bulk("把刚才星巴克那笔删掉", merchants: merchants).merchant == nil)
    }

    @Test("名单为空时先验恒 nil；模型那一格非空时先验不参与")
    func priorIsInertWithoutAListAndYieldsToTheModel() {
        #expect(bulk("把这个月所有星巴克都标成垫付").merchant == nil, "既有调用点零行为改动")
        #expect(bulk("把这个月所有星巴克都标成垫付", raw: ["merchant": "星巴克"],
                     merchants: ["Costa"]).merchant == "星巴克")
    }

    @Test("弯撇号：账本里写 Nando's、句子里打的是 iOS 智能标点的 Nando’s ⇒ 照旧命中")
    func curlyApostropheStillMatches() {
        let r = bulk("these Nando’s ones aren’t shared any more", categories: enCategories,
                     merchants: ["Nando's"])
        #expect(r.merchant == "Nando's")
        #expect(r.action == .setSplit)
        #expect(r.targetSplit == false)
    }

    @Test("金额短语被灌进商户格 ⇒ 整格丢掉，金额维照旧读出、范围咽喉照旧放行（P8 `r-amount` / `e-amount-setkind`）", arguments: [
        ("把超过 100 的账都删掉", "超过 100 的账", ">100", LedgerEditAction.delete),
        ("把这个月超过 500 的都标成垫付", "超过 500", ">500", .setKind),
        ("delete everything over 200 this month", "over 200", ">200", .delete),
    ])
    func amountClauseNeverBecomesAShop(text: String, model: String, tag: String, action: LedgerEditAction) {
        let r = bulk(text, raw: ["merchant": model])
        #expect(r.merchant == nil, "金额短语不是店名")
        #expect(r.amountTag == tag, "金额维由代码另外读出，范围没有放宽")
        #expect(r.action == action)
        #expect(LedgerEditRules.unsupported(r) == nil)
    }

    @Test("⛔ 反向哨兵：带数字的真店名照旧进商户格")
    func shopsWithDigitsStillPass() {
        let r = bulk("delete all my 7-Eleven entries this month", raw: ["merchant": "7-Eleven"],
                     categories: enCategories)
        #expect(r.merchant == "7-Eleven")
    }

    @Test("单笔层：先验补回的商户成为 `.byFilter` 的筛选维；命中数 ≠ 1 仍由 `EntryRefRules` 当场拒（方向不变）")
    func singleEntryLayerKeepsTheOneHitGate() {
        let sentence = "把星巴克那笔删掉"
        let request = bulk(sentence, merchants: ["星巴克"])
        #expect(request.merchant == "星巴克")
        let hit = EntryEditRules.resolve(utterance: sentence, request: request, receiptID: nil)
        #expect(hit?.action == .deleteOne)
        guard case .byFilter(let scope)? = hit?.ref else {
            Issue.record("先验补回商户之后应当走 .byFilter，而不是退成回执那一笔")
            return
        }
        #expect(scope.merchant == "星巴克")
        // 同店两行 ⇒ tooMany；闸在 `EntryRefRules.resolveFilter`，本批一个字没动。
        let now = Date()
        func row(_ minutesAgo: Double) -> EntryCandidate {
            EntryCandidate(id: UUID(), date: now, createdAt: now.addingTimeInterval(-60 * minutesAgo),
                           merchant: "星巴克", category: "餐饮", currency: "GBP", amount: 4.5,
                           entryKind: nil, settledAt: nil, accountName: nil)
        }
        guard case .refused(let rejection) = EntryRefRules.resolve(.byFilter(scope), in: [row(1), row(2)]) else {
            Issue.record("两行同店命中时定位层应当拒")
            return
        }
        #expect(rejection.refusal == .tooMany)
        #expect(rejection.matchedCount == 2)
    }

    // MARK: 繁体时段词（2026-09-22 U1）—— 三支判据共用 `LedgerQueryRules.periodLookupText` 的折叠

    @Test("繁体时段词：改动词走同一处折叠 ——「把上週所有 Tesco 改成日用」与「上周」同落 lastWeek", arguments: [
        ("把上週所有 Tesco 改成日用", LedgerQueryPeriod.lastWeek),
        ("把上個月所有 Tesco 改成日用", .lastPeriod),
        ("把這個月所有 Tesco 改成日用", .thisPeriod),
        ("去年所有 Tesco 改成日用", .lastYear),                // 「去年」繁简同形
        ("把上上週所有 Tesco 改成日用", .thisPeriod),          // 繁体诱饵：整格不看模型（模型给的 lastPeriod 不许落地）
    ])
    func traditionalPeriodWordsInBulkEdits(text: String, expected: LedgerQueryPeriod) {
        let r = bulk(text, raw: ["period": "lastPeriod", "merchant": "Tesco"])
        #expect(r.period == expected)
        #expect(r.action == .recategorize)
        #expect(r.targetCategory == "日用")
    }

    @Test("折叠只喂查表，⛔ 不改写原话：繁体商户「誠品」原样进商户格")
    func foldNeverRewritesTheMerchant() {
        let r = bulk("把上個月所有誠品都改成购物", raw: ["merchant": "誠品"])
        #expect(r.period == .lastPeriod)
        #expect(r.merchant == "誠品")
        #expect(r.targetCategory == "购物")
    }
}
