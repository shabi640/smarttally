//
//  KeeperModelPort.swift
//  finance · v7 掌柜（P1-E7）
//
//  掌柜里「要调端侧模型」的那几跳，收成一只可注入的协议：
//  · `LiveKeeperModel`（生产）—— 原样包 1.0 的执行体：`AssistantRouter.route`（三票合成）、
//    `LedgerSentenceExtractor.extract`（记）、`LedgerQueryExtractor.extract`（问）、`LedgerEditExtractor.extract`（改）、
//    `AssistantRouter.pickCapability`（配的第二跳）。⛔ 一个字没改它们（简报：包着用）。
//  · `RulesOnlyKeeperModel`（单测 / 评测）—— 只跑那几跳背后的**纯规则层**（`AssistantRouterRules.decide`、
//    `LedgerSentenceRules.resolve(raw: [:])`、`LedgerQueryRules.resolve(raw: [:])`、`LedgerEditRules.resolve(raw: [:])`、
//    `AssistantCapabilityMatcher.options`），等于「模型那一票弃权」—— 1.0 的代码侧先验原本就是按这个形状设计的
//    （模型挂了不等于整句失败）。用户决策 21：掌柜链路不在模拟器上验，单测只验规则层。
//

import Foundation
import SwiftData

@MainActor protocol KeeperModelPort {
    /// 第一跳：五动词之一 / 说不清 / 域外。
    func route(_ text: String, names: [String], runtime: AssistantRouterRules.RuntimeNames) async -> AssistantRoute
    /// 记：一句话 → 1.0 草稿（金额 / 币种 / 日子 / 档位 / 备注 / 共享 / 税务都是代码侧读的；商户 / 分类是模型那两格）。
    func sentence(_ text: String, manager: TransactionManager, homeCurrency: String) async throws -> LedgerSentenceDraft
    /// 问：一句话 → 查询参数。
    func query(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerQuery
    /// 改：一句话 → 批量改的请求（单笔那一层由 `EntryEditRules.resolve` 在它上面再裁）。
    func edit(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerEditRequest
    /// 配的第二跳：落在哪一条能力上（`CapabilityKey.rawValue`）；说不出 = nil。
    func capability(_ text: String, allKeys: [String], runtime: AssistantRouterRules.RuntimeNames) async -> String?
    /// 第四轮 W13：这一句云端抽取的整份结果（`route` 那一次记下的），只取、⛔ 不调模型。
    /// nil = 不是云端那只模型（端侧 / 只有规则 / 单测的假模型），或这一句没有记下的结果。
    /// 联网出草稿那一段（`KeeperEngine.logReply` / `makeDraft`，只在 `.cloud`）拿它看 `shape` 与模型原样给的商户 / 分类。
    func cloudExtraction(_ text: String) -> ClaudeExtractResult?
}

extension KeeperModelPort {
    /// 默认没有（`LiveKeeperModel` / `RulesOnlyKeeperModel` / 单测的假模型）：没联网那条路行为一个字不变。
    func cloudExtraction(_ text: String) -> ClaudeExtractResult? { nil }

    /// 第四轮 W13：抽取多答的那一格（类 + 动词那一票）。没有这一格 = nil —— 引擎这时不拦（`KeeperShapeGate`）。
    func extractShape(_ text: String) -> KeeperShapeVote? {
        guard let result = cloudExtraction(text), let shape = result.shape else { return nil }
        return KeeperShapeVote(shape: shape, verb: result.verb)
    }
}

/// 生产：包 1.0 的模型执行体。
struct LiveKeeperModel: KeeperModelPort {
    nonisolated init() {}

    func route(_ text: String, names: [String], runtime: AssistantRouterRules.RuntimeNames) async -> AssistantRoute {
        await AssistantRouter.route(text, taggingEnabled: AIReadiness.contentTagging.isReady,
                                    names: names, runtime: runtime).route
    }

    func sentence(_ text: String, manager: TransactionManager, homeCurrency: String) async throws -> LedgerSentenceDraft {
        try await LedgerSentenceExtractor.extract(utterance: text, manager: manager, homeCurrency: homeCurrency)
    }

    func query(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerQuery {
        try await LedgerQueryExtractor.extract(utterance: text, manager: manager, today: today)
    }

    func edit(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerEditRequest {
        try await LedgerEditExtractor.extract(utterance: text, manager: manager, today: today)
    }

    func capability(_ text: String, allKeys: [String], runtime: AssistantRouterRules.RuntimeNames) async -> String? {
        await AssistantRouter.pickCapability(text, allKeys: allKeys, runtime: runtime)
    }
}

/// 单测：只跑 1.0 的纯规则层（零模型调用）。
struct RulesOnlyKeeperModel: KeeperModelPort {
    nonisolated init() {}

    func route(_ text: String, names: [String], runtime: AssistantRouterRules.RuntimeNames) async -> AssistantRoute {
        AssistantRouterRules.decide(utterance: text, names: names, runtime: runtime)
    }

    func sentence(_ text: String, manager: TransactionManager, homeCurrency: String) async throws -> LedgerSentenceDraft {
        let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:],
                                                categories: manager.getAllCategoryNames(),
                                                currencies: manager.recentCurrencies(limit: 6),
                                                accounts: [], homeCurrency: homeCurrency)
        return LedgerSentenceExtractor.applyingCategoryRule(to: draft, manager: manager)
    }

    func query(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerQuery {
        LedgerQueryRules.resolve(utterance: text, raw: [:],
                                 categories: manager.getAllCategoryNames(),
                                 currencies: LedgerQueryExtractor.currencyCandidates(manager),
                                 accounts: [],
                                 merchants: LedgerQueryExtractor.merchantCandidates(manager))
    }

    func edit(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerEditRequest {
        LedgerEditRules.resolve(utterance: text, raw: [:],
                                categories: manager.getAllCategoryNames(),
                                accounts: [],
                                merchants: LedgerQueryExtractor.merchantCandidates(manager))
    }

    func capability(_ text: String, allKeys: [String], runtime: AssistantRouterRules.RuntimeNames) async -> String? {
        let options = AssistantCapabilityMatcher.options(for: text, allKeys: allKeys, runtime: runtime)
        return options.count == 1 ? options[0] : nil
    }
}
