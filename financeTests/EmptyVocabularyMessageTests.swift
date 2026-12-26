//
//  EmptyVocabularyMessageTests.swift
//  financeTests
//
//  「这条能力需要的那张词表在这本账里是空的」——**该说哪句话**（W4，2026-08-19）。
//
//  ## 来历：它是验收剧本打出来的，不是读代码读出来的
//
//  W4 的模拟器验收对着一本**一条周期账都没到期**的账本说「记一下到期的那一期」，
//  屏幕上出现的是 **「找不到「记这一期」。」** —— 也就是拿**能力自己的名字**
//  当成了「你点名的那个东西」回给用户。
//
//  而 `CapabilityError.nothingDue` 那块碑（`CapabilityRegistry` 里 `case nothingDue`
//  的注释）逐字写着这两句话该说的下一步**完全不同**：
//    · 听完「找不到 X」，用户会**去改自己说的名字** —— 改一百遍也对不上，问题不在名字上；
//    · 听完「这会儿没有到期待确认的周期账」，他才知道**该等到期**。
//
//  ⭐⭐ **病因是「层」**：`.nothingDue` 那句实话一直都在，但它写在 **apply 那一层**
//  （`CapabilityRegistry.dueTemplate`），而**建 schema 这一层先短路了** ——
//  词表为空 ⇒ 那一格整个不进 schema（`DeltaFieldShape.runtime` 的既有语义）⇒
//  一格都不剩 ⇒ `AssistantDeltaSchema.schema(_:vocabulary:)` 返回 nil ⇒
//  抽取器一律落 `notFound(能力名)`。**一句写在正确地方、却在更早一层被短路掉的话。**
//
//  ⚠️⚠️ 它是 typecheck / 单测 / 四语门 / 六道机检**全都看不见**的那一族
//  （话说错了不是类型错误）—— 量具只有把话说给屏幕看。修完在模拟器上
//  **先红后绿实测过**：改前「找不到「记这一期」。」→ 改后「这会儿没有到期待确认的周期账。」
//
//  ⛔ 零 `import FoundationModels`：这几条全是纯函数读者，不起容器、不调模型、
//     不碰 `UserDefaults`（Swift Testing 默认并行跑）。
//

import Testing
import Foundation
@testable import finance

// MARK: - ④ 空词表说哪句话（W4 在模拟器上实拍出来的那条）

/// `AssistantDeltaExtractor.emptyVocabularyError` 的读者。
///
/// **来历**：W4 的验收剧本里对一本「一条周期账都没到期」的账本说
/// 「记一下到期的房租那一期」，屏幕上出现的是 **「找不到「记这一期」。」** ——
/// 拿能力自己的名字当成了「你点名的那个东西」。而 `CapabilityError.nothingDue`
/// 那块碑写着这两句该说的下一步完全不同（去改名字 vs 等到期）。
/// 病因是**层**：`.nothingDue` 写在 `apply` 那一层，而词表空掉时建 schema 这一层先短路。
///
/// ⚠️ 这几条是**纯函数**读者：不起容器、不调模型、不碰 `UserDefaults`。
@Suite("空词表 · 说哪句话由空掉的那张表定")
struct EmptyVocabularyMessageTests {

    private let title = "Log this one"

    private func plan(_ source: DeltaRuntimeVocabulary) -> DeltaFieldPlan {
        DeltaFieldPlan("merchant", "desc", .runtime(source))
    }

    /// ⭐ 会红读者：把 `.dueTemplate` 那一支改回 `.notFound`，这一条当场红。
    @Test("到期词表为空 ⇒ 「这会儿没有到期待确认的周期账」，⛔ 不是「找不到 X」")
    func emptyDueTemplateSaysNothingDue() {
        let error = AssistantDeltaExtractor.emptyVocabularyError(
            plans: [plan(.dueTemplate)], vocabulary: [:], capabilityTitle: title)
        #expect(error == .nothingDue)
        // 屏幕上那句话本身也钉住 —— 它才是用户唯一看得到的东西。
        #expect(error.message("zh-Hans") == "这会儿没有到期待确认的周期账。")
        #expect(!error.message("en").contains(title))
    }

    /// 反向：其余五档**仍然**落 `.notFound(能力名)`（在案的现状，⛔ 别顺手统一）。
    @Test("其余五档词表为空 ⇒ 照旧「找不到「能力名」」")
    func otherEmptyVocabulariesKeepNotFound() {
        for source in [DeltaRuntimeVocabulary.currency, .category, .rule, .template, .account] {
            let error = AssistantDeltaExtractor.emptyVocabularyError(
                plans: [plan(source)], vocabulary: [:], capabilityTitle: title)
            #expect(error == .notFound(title), "\(source.rawValue)")
        }
    }

    /// 词表非空的那一格**不算数**：判据是「空掉的第一张表」，⛔ 不是「第一张表」。
    @Test("前面有一格词表是满的 ⇒ 由后面那张空表说话")
    func firstEmptyVocabularyWins() {
        let error = AssistantDeltaExtractor.emptyVocabularyError(
            plans: [plan(.category), plan(.dueTemplate)],
            vocabulary: [.category: ["餐饮"]],
            capabilityTitle: title)
        #expect(error == .nothingDue)
    }

    /// 兜底：一张空表都没有（走不到的分支）也给一句实话，⛔ 不崩。
    @Test("没有空表可归咎 ⇒ 兜底仍是一句实话")
    func fallbackStillSpeaks() {
        let error = AssistantDeltaExtractor.emptyVocabularyError(
            plans: [DeltaFieldPlan("budgetAmount", "desc", .free)],
            vocabulary: [:], capabilityTitle: title)
        #expect(error == .notFound(title))
    }

    /// ⭐ 与真实那条能力的字段清单对拍：`recurringConfirmDue` 的那一格必须真的是
    /// `.runtime(.dueTemplate)`。⛔ 别让上面四条测一个与生产无关的假形状 ——
    /// 哪天那一格改成 `.free`，这条当场红。
    @Test("对拍生产：recurringConfirmDue 唯一那一格是 .runtime(.dueTemplate)")
    func productionPlanMatches() {
        let plans = AssistantDeltaSchema.fieldPlans(for: "recurringConfirmDue")
        #expect(plans.count == 1)
        #expect(plans.first?.shape == .runtime(.dueTemplate))
        let error = AssistantDeltaExtractor.emptyVocabularyError(
            plans: plans, vocabulary: [:], capabilityTitle: title)
        #expect(error == .nothingDue)
    }
}
