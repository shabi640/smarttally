//
//  AiAuditThreadTests.swift
//  financeTests
//
//  2026-09-05 AI 接口审计 · 多轮状态机修复（fix-thread）的读者。
//
//  ⛔ **零 `import FoundationModels`**：这里钉的是模型交活之前那道**纯代码**裁定
//     （`AssistantThreadRules.follow` / `draftPatch` / `matchesPhrase`），P10 的模型格在 `scripts/ailab`。
//  ⭐ 每条修法一条**会红的读者** + 一条**反向哨兵**（失败方向：宁可把跟进读成新话题，
//     ⛔ 不可把新话题读成跟进；⛔ 多写一个用户没说的数）。
//  清单来源：`docs/ai-audit-2026-09-06/multiturn.authoring.md` §3 ①–⑦（仓内副本：正文同 scratchpad 原件，
//  只多几处带日期的后加注 —— 文首 2026-10-02 一段、第 7 条末尾 2026-09-21 起的 TTL 例外一句、2026-10-12 三段；
//  其中一段写明 §3 那张失败清单是 2026-09-05 的改前快照，之后多数已修）。
//

import Testing
import Foundation
@testable import finance

// MARK: - 脚手架

private let auditCategories = ["餐饮", "日用", "咖啡", "购物", "Dining", "Groceries", "Entertainment"]

/// 草稿现值 32（③ 那条纠错要拿它比）。
private func auditDraft(amount: Double? = 32) -> LedgerSentenceDraft {
    LedgerSentenceDraft(merchant: "星巴克",
                        amount: amount,
                        amountToken: amount.map { String(Int($0)) },
                        amountCandidateCount: amount == nil ? 0 : 1,
                        currency: "GBP",
                        day: .today,
                        daySaid: false,
                        category: nil)
}

private func follow(_ pending: AssistantPending, _ utterance: String) -> String {
    AssistantThreadRules.follow(pending: pending, utterance: utterance, categories: auditCategories).canonical
}

private let budgetSlot = AssistantPending.slot(capability: "budgetSet", field: "budgetAmount")
private let periodSlot = AssistantPending.slot(capability: "monthPeriodSet", field: "monthPeriodDay")
private let budgetCard = AssistantPending.card(.config(capability: "budgetSet"))
private let periodCard = AssistantPending.card(.config(capability: "monthPeriodSet"))
private let languageCard = AssistantPending.card(.config(capability: "appLanguageSet"))
private let budgetReceipt = AssistantPending.card(.receipt(key: "budgetSet"))
private let draftCard = AssistantPending.card(.logDraft(auditDraft()))

// MARK: - ② 残余闸：位置性垫词（②b）

struct AiAuditThreadEdgeFillerTests {

    @Test("②b slot：「大概 35 吧 / about 1500 / 1500 a month」是填槽，不是域外")
    func hedgesFillTheSlot() {
        #expect(follow(budgetSlot, "大概 35 吧") == "slotValue(budgetAmount=35)")
        #expect(follow(budgetSlot, "那就 35 吧") == "slotValue(budgetAmount=35)")
        #expect(follow(budgetSlot, "about 1500") == "slotValue(budgetAmount=1500)")
        #expect(follow(budgetSlot, "let's say 1500") == "slotValue(budgetAmount=1500)")
        #expect(follow(budgetSlot, "1500 a month") == "slotValue(budgetAmount=1500)")
        #expect(follow(budgetSlot, "£1500 a month") == "slotValue(budgetAmount=1500)")
        #expect(follow(periodSlot, "from the 25th") == "slotValue(monthPeriodDay=25)")
        #expect(follow(periodSlot, "starting on the 25th") == "slotValue(monthPeriodDay=25)")
    }

    @Test("②b 哨兵：垫词只在句边上 —— 「星巴克 32」「300 a week」照旧是新话题")
    func edgeFillersNeverSwallowContent() {
        #expect(follow(budgetSlot, "星巴克 32") == "fresh")
        #expect(follow(budgetSlot, "Tesco 32") == "fresh")
        // 周 / 年单位刻意不剥：预算是月度的，剥了就是把一个周数静默写成月预算。
        #expect(follow(budgetSlot, "300 a week") == "fresh")
        #expect(follow(budgetSlot, "1500 a year") == "fresh")
        #expect(!AssistantThreadRules.edgeFillers.contains("a week"))
        #expect(!AssistantThreadRules.edgeFillers.contains("a year"))
        // 确认词与「叫 / call it」不进这张表（红线 12 / 在案裁定 ⑧）。
        #expect(!AssistantThreadRules.edgeFillers.contains("yes"))
        #expect(!AssistantThreadRules.edgeFillers.contains("叫"))
        #expect(!AssistantThreadRules.edgeFillers.contains("call it"))
    }

    @Test("②b card：「不对，是 4500」「no, 1900」「每月 15」改的是卡上那一格")
    func correctionToneOnCards() {
        #expect(follow(budgetCard, "不对，是 4500") == "cardValue(budgetSet.budgetAmount=4500)")
        #expect(follow(budgetCard, "no, 1900") == "cardValue(budgetSet.budgetAmount=1900)")
        #expect(follow(periodCard, "每月 15") == "cardValue(monthPeriodSet.monthPeriodDay=15)")
    }

    @Test("②b card 哨兵：「叫外卖 30」在预算卡上不是 cardValue(30)")
    func cardsStillRejectNewSentences() {
        #expect(follow(budgetCard, "叫外卖 30") == "fresh")
        #expect(follow(budgetCard, "星巴克 32") == "fresh")
    }

    @Test("②b draft：「sorry, 36」「算购物吧」「put it under Entertainment」「公司报销的」都是补丁")
    func draftFillersAndContext() {
        #expect(follow(draftCard, "sorry, 36") == "draftPatch(amount=36)")
        #expect(follow(draftCard, "算购物吧") == "draftPatch(category=购物)")
        #expect(follow(draftCard, "put it under Entertainment") == "draftPatch(category=Entertainment)")
        #expect(follow(draftCard, "公司报销的") == "draftPatch(kind=reimbursable)")
        #expect(follow(draftCard, "I can claim it back") == "draftPatch(kind=reimbursable)")
        #expect(follow(draftCard, "on Monday") == "draftPatch(day=recentWeekday:2)")
    }

    @Test("②b draft 哨兵：报销语境词只在档位在场时才算噪音 —— 「公司 32」是新账")
    func reimbursementContextIsScoped() {
        #expect(follow(draftCard, "公司 32") == "fresh")
        #expect(follow(draftCard, "公司楼下 32") == "fresh")
        #expect(follow(draftCard, "workshop 45 claim it back") == "fresh")
        #expect(follow(draftCard, "星巴克 32") == "fresh")
        #expect(follow(draftCard, "Tesco 12.40") == "fresh")
    }
}

// MARK: - ② amendVerb 短路（②a）与 2k 后缀（②c 窄版）

struct AiAuditThreadAmendShortcutTests {

    @Test("②a：草稿卡上「再改成 40」「that one should be 8.99」带动作词就不跑残余闸")
    func amendVerbShortCircuitsResidueGate() {
        #expect(follow(draftCard, "再改成 40") == "draftPatch(amount=40)")
        #expect(follow(draftCard, "that one should be 8.99") == "draftPatch(amount=8.99)")
    }

    @Test("②a 哨兵：句子自己带着查 / 改动词的真标记就不短路")
    func shortcutKeepsReadOnlyVerbsOut() {
        #expect(follow(draftCard, "改成 35，然后这个月花了多少") == "fresh")
        #expect(follow(draftCard, "make it 5 and how much have I spent this month") == "fresh")
        #expect(follow(draftCard, "把星巴克那笔改成 32") == "fresh")
    }

    /// ⚠️⚠️ **2026-09-06 主 session 改判**：本条原来断言「2k」在填槽里读不懂、要再问一次 ——
    /// 那是写它的时候 `amountTokens` 只切得出 `2`、`AmountFieldText.parse` 又不认 `k` 的产物。
    /// 同一轮里「记」那一路把 `2k` / `1,200` / `一百块` / `1万2` 收进了 `amountTokens`（一条 token），
    /// 于是填槽这一侧也该读出 **2000**：用户明说了 2k，再问一次是多余的一步。
    /// ⭐ 值在 `AssistantThreadRules.value(for:)` 里**按需**归一化（碑在那里）：原样串落地读得回同一个数
    /// 就原样递（`800.50`），读不回才换成数值串（`2k` → `2000`）—— 卡上印的与落库的始终是同一个数。
    /// ⛔ `hasBareMagnitudeSuffix` 判据本身没删：`amountValue` 读不出的后缀（`2x`）照旧再问一次。
    @Test("②c 窄版：「2k」= 2000（与记账链路同口径），⛔ 不再多问一次")
    func bareMagnitudeSuffixAsksAgain() {
        #expect(follow(budgetSlot, "2k") == "slotValue(budgetAmount=2000)")
        #expect(follow(budgetSlot, "£2k") == "slotValue(budgetAmount=2000)")
        #expect(AssistantThreadRules.hasBareMagnitudeSuffix("2k", token: "2"))
    }

    @Test("②c 哨兵：⛔ 不推广到「一个数 + 别的内容」")
    func magnitudeSuffixIsNarrow() {
        #expect(!AssistantThreadRules.hasBareMagnitudeSuffix("2kbps", token: "2"))
        #expect(!AssistantThreadRules.hasBareMagnitudeSuffix("星巴克 32", token: "32"))
        #expect(follow(budgetSlot, "星巴克 32") == "fresh")
    }
}

// MARK: - ③ 「不是 32 是 23」

struct AiAuditThreadCorrectionTests {

    @Test("③：新数由更正头确定，草稿现值只校验")
    func correctionReadsTheNewNumber() {
        #expect(follow(draftCard, "不是 32 是 23") == "draftPatch(amount=23)")
        #expect(follow(draftCard, "it's 23 not 32") == "draftPatch(amount=23)")
        #expect(AssistantThreadRules.correctedAmountToken(in: "不是 32 是 23", current: "32.00") == "23")
    }

    @Test("③ 哨兵：现值不在两个数里 / 两个数都等于现值 / 没有现值 ⇒ 一个都不取")
    func correctionNeverGuesses() {
        #expect(follow(draftCard, "不是 30 是 23") == "fresh")
        #expect(follow(draftCard, "32 或者 23") == "fresh")
        #expect(follow(draftCard, "32 or 23") == "fresh")
        #expect(AssistantThreadRules.correctedAmountToken(in: "不是 32 是 32", current: "32") == nil)
        #expect(AssistantThreadRules.correctedAmountToken(in: "不是 30 是 23", current: "32") == nil)
        let noAmount = AssistantPending.card(.logDraft(auditDraft(amount: nil)))
        #expect(follow(noAmount, "不是 32 是 23") == "fresh")
    }
}

// MARK: - ④ 短语表：标点 / 垫词 / 尾缀

struct AiAuditThreadPhraseTests {

    @Test("④：「算了。」「算了吧」「Never mind.」「nah, leave it」「不弄了」「cancel it」都是算了")
    func dismissVariants() {
        #expect(follow(budgetCard, "算了。") == "dismiss")
        #expect(follow(budgetCard, "算了吧") == "dismiss")
        #expect(follow(budgetCard, "Never mind.") == "dismiss")
        #expect(follow(budgetCard, "nah, leave it") == "dismiss")
        #expect(follow(budgetSlot, "不弄了") == "dismiss")
        #expect(follow(budgetSlot, "cancel it") == "dismiss")
    }

    @Test("④：「撤销一下」「undo that please」在回执面前是撤销")
    func undoVariants() {
        #expect(follow(budgetReceipt, "撤销一下") == "undo(budgetSet)")
        #expect(follow(budgetReceipt, "undo that please") == "undo(budgetSet)")
    }

    @Test("④ 哨兵：仍然不是 contains —— 「取消预算」「cancel the subscription」「skip it」不是算了")
    func phraseTableIsNotContains() {
        #expect(!AssistantThreadRules.matchesPhrase("取消预算", in: AssistantThreadRules.dismissPhrases))
        #expect(!AssistantThreadRules.matchesPhrase("cancel the subscription", in: AssistantThreadRules.dismissPhrases))
        #expect(!AssistantThreadRules.matchesPhrase("skip it", in: AssistantThreadRules.dismissPhrases))
        #expect(!AssistantThreadRules.matchesPhrase("不要预算了", in: AssistantThreadRules.dismissPhrases))
        #expect(follow(budgetReceipt, "撤销预算") == "fresh")
    }
}

// MARK: - ⑤ slot 态的两个出口

struct AiAuditThreadSlotExitTests {

    @Test("⑤：追问「改成多少」时答「不要预算了 / actually, no budget」⇒ 新话题（反方向能力）")
    func oppositeDirectionLeavesTheSlot() {
        #expect(follow(budgetSlot, "不要预算了") == "fresh")
        #expect(follow(budgetSlot, "actually, no budget") == "fresh")
    }

    @Test("⑤：数值格追问下来了一句账本名词句「这周的开销 / my spending this week」⇒ 交路由")
    func ledgerNounLeavesTheSlot() {
        #expect(follow(budgetSlot, "这周的开销") == "fresh")
        #expect(follow(budgetSlot, "my spending this week") == "fresh")
    }

    @Test("⑤ 哨兵：读不出数、也没点名别的事 ⇒ 照旧如实再问一次")
    func plainUnreadableStaysUnresolved() {
        #expect(follow(budgetSlot, "咖啡") == "unresolved(budgetAmount)")
        #expect(follow(budgetSlot, "我不知道") == "unresolved(budgetAmount)")
        #expect(follow(budgetSlot, "800 或者 1000") == "unresolved(budgetAmount)")
        #expect(follow(budgetSlot, "yes do it") == "unresolved(budgetAmount)")
    }
}

// MARK: - ⑥ 商户格标记 · ⑦ amendVerbs · ① 上周前缀同步

struct AiAuditThreadTableTests {

    @Test("⑥：「商家 / 店铺 / vendor / store name」是商户格标记")
    func merchantMarkers() {
        // 2026-10-31 v30：整句「店名 / 商户 / 商家 + 是 / 改成 + 名字」由代码直接切出店名（assistant-2 `82ba6462`（商户与金额复合跟进；读者 `AssistantThreadMerchantFollowUpEvidenceTests`）），
        //   照旧只动商户一格、照旧过 `sanitizedMerchant`；「店铺是 / vendor / store name」三句仍走单格窄 schema。
        #expect(follow(draftCard, "商家是麦当劳") == "draftPatch(merchant=麦当劳)")
        #expect(follow(draftCard, "店铺是麦当劳") == "draftPatch(merchant=<narrow>)")
        #expect(follow(draftCard, "the vendor is Pret") == "draftPatch(merchant=<narrow>)")
        #expect(follow(draftCard, "store name is Pret") == "draftPatch(merchant=<narrow>)")
    }

    @Test("⑥ 哨兵：拉丁标记走词边界 —— 「update」里的 date 不是日期标记；「make it Pret」已由代码切出店名")
    func latinMarkersNeedWordBoundary() {
        let dateMarkers = AssistantThreadRules.draftFieldMarkers.first { $0.field == .date }?.markers ?? []
        #expect(!AssistantThreadRules.hits("update 32", dateMarkers))
        #expect(!AssistantThreadRules.hits("set it today", AssistantThreadRules.amendVerbs))
        #expect(AssistantThreadRules.hits("set it to 5", AssistantThreadRules.amendVerbs))
        // 2026-10-31 v30：原来钉的缺口已由 assistant-2 `82ba6462`（商户与金额复合跟进；读者 `AssistantThreadMerchantFollowUpEvidenceTests`） 补上（A2 读者 `plainMerchantAmendmentIsSourceOnly`）：
        //   只改未保存草稿的商户一格，卡照旧要用户确认。
        #expect(follow(draftCard, "make it Pret") == "draftPatch(merchant=Pret)")
    }

    @Test("⑦：「switch it to French」「切换成法语」在语言卡上是改那一格")
    func switchIsAnAmendVerb() {
        #expect(follow(languageCard, "switch it to French") == "cardNarrow(appLanguageSet.appLanguage)")
        #expect(follow(languageCard, "切换成法语") == "cardNarrow(appLanguageSet.appLanguage)")
    }

    @Test("⑦ 哨兵：卡上一句裸的「French」没有动作词，照旧是新话题")
    func bareValueOnCardStaysFresh() {
        #expect(follow(languageCard, "French") == "fresh")
    }

    @Test("①-同步：「上周五的 / it was last friday」在草稿卡上读得出 lastWeekday")
    func lastWeekdayOnDraft() {
        #expect(follow(draftCard, "上周五的") == "draftPatch(day=lastWeekday:6)")
        #expect(follow(draftCard, "是上周三的") == "draftPatch(day=lastWeekday:4)")
        #expect(follow(draftCard, "it was last friday") == "draftPatch(day=lastWeekday:6)")
        #expect(follow(draftCard, "last friday") == "draftPatch(day=lastWeekday:6)")
    }

    @Test("①-同步哨兵：「上 / past」只在 lastWeekday 时进剪除表 —— 「pasta 32」是新账")
    func lastWeekPrefixIsScoped() {
        #expect(follow(draftCard, "pasta 32") == "fresh")
        #expect(follow(draftCard, "昨天在星巴克花了 32") == "fresh")
    }
}
