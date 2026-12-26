//
//  ClaudeKeeperModel.swift
//  finance · v7 AI 接口批 · 掌柜的云端抽取（单元 F3；契约 docs/v7/ai/AI-CONTRACTS.md §2.17；规格 §2.1 的接法 A、§9 第 4 步）
//  ⚠️ 第四轮 W14（RULINGS H4-104「只砍抽取快路」）起会话里联网时不再调它（引擎 `.cloud` 一次模型都不问）；只剩单测 / 评测旁路 / 对拍样本还在直接调。这一批不删。
//
//  `KeeperModelPort` 的云端实现：掌柜里要用模型的五跳（route / sentence / query / edit / capability）并成**一次**调用。
//  代码照旧算数、拼句、摆卡片 —— 模型在这里只做「读懂这句话」，输出被约束成封闭结构，它看不到账本的行，也不写答句。
//
//  怎么并（RULINGS A1 / A5，契约 §2.17）：
//  · `route` 发一次 `extract` 请求（`ClaudeExtractInput` / `ClaudeExtractPrompt`），整份结果按原话记下；
//    `sentence` / `query` / `edit` / `capability` 直接取，不再调模型。
//  · 模型只顶替 1.0 规则层里「模型那一票」：名单与端侧同一次读（`LedgerExtractionVocabulary.read`），同样的 `resolve`，只把 `raw` 换成模型给的：
//    路由 = `AssistantRouterRules.decide(tags:modelVerb:)`（标签票 + 动词票，端侧 `AssistantRouter.route` 的两票）；
//    记 / 问 / 改 = 三张 `raw`；配 = 在 `AssistantCapabilityMatcher.options` 的候选里挑一条（不在候选里 = 没挑）。
//    记那一跳另过端侧同一套模块闸（`moduleGated`：照 `LedgerSentenceExtractor` 私有那一层的条件，用 `ModuleToggle` 的公开函数），
//    同意联网的用户不会比端侧多出一张充值 / 计次的草稿。
//    代码侧的先验、校验、拒答一个字不动（商户五道闸、币种 / 账户闸、分类 `picked` …全在规则层）。
//  · 失败的分法：
//    - 传输出错（连不上、没配、额度、硬闸…）= 「连不上」：错记下来（`takeFailure()`），`route` 回 `.unclear`，⛔ 不抛；
//      会话编排（F5）每次 `handle` 之后取它，有错就摆「现在连不上」（契约 §2.16 的表），不走掌柜的回法、⛔ 不退回端侧。
//    - 模型回了但读不出（`refusal` / `max_tokens` / 不是 JSON）= 这一次「模型那几票弃权」，与端侧模型那一跳出错时 1.0 的落法同形
//      （`AssistantRouter.pickOne` 回 `.failed`、抽取器吞错只走代码先验）：规则层照常裁定，不算连不上。
//  · 每次拿到回复 `eval?.addModelCall(usage)`。
//  · ⛔ 不碰端侧那几个抽取器的提示词 / schema（`finance/Services/`），这里只读它们的字段清单与规则函数。
//

import Foundation
import SwiftData

@MainActor
final class ClaudeKeeperModel: KeeperModelPort {

    let transport: any AssistantTransport
    /// 评测出口（模型调用次数 / 用量）。
    var eval: AssistantEvalState?

    private let clock: () -> Date
    private var failure: AssistantTransportError?
    /// 最近几句的抽取结果（按原话；新的在后）。
    private var remembered: [(key: String, result: ClaudeExtractResult)] = []
    /// 上一次连不上的那一句（同一句后面几跳不再发第二次，直接按弃权走）。成功一次就清。
    private var failedKeys: Set<String> = []

    /// 记几句。本单元定的工程数：同一次 `handle` 只用到这一句；「记还是问」的贴纸点完之后（`KeeperEngine.followUpReply` 的
    /// `.chooseVerb`）要用上一句；留 4 句是余量。
    static let rememberedCapacity = 4

    /// - Parameter clock: 只用来写上下文里的「今天」；默认 `StreetClock.now()`（⛔ 不直接 `Date()`）。
    init(transport: any AssistantTransport, clock: (() -> Date)? = nil) {
        self.transport = transport
        self.clock = clock ?? { StreetClock.now() }
    }

    /// 上一次调用有没有连不上。取走即清。
    func takeFailure() -> AssistantTransportError? {
        defer { failure = nil }
        return failure
    }

    // MARK: KeeperModelPort

    func route(_ text: String, names: [String], runtime: AssistantRouterRules.RuntimeNames) async -> AssistantRoute {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // 与端侧 `AssistantRouter.route` 同：空话不调模型。
        guard !trimmed.isEmpty else { return .outOfScope }
        let options = AssistantCapabilityMatcher.options(for: trimmed, allKeys: CapabilityKey.allCases.map(\.rawValue), runtime: runtime)
        let input = ClaudeExtractInput(utterance: trimmed,
                                       today: StreetClock.dayKey(clock()),
                                       categories: Self.deduplicated(runtime.categories),
                                       capabilityOptions: options.count > 1 ? options : [])
        // ⭐ 「记」那一跳在 AA 句上读的是剪掉人数的那一句（`KeeperEngine.logReply` → `KeeperRules.strippingPeopleCount`），
        //   同一份结果也按那一句登记 —— 不然「Nando's 96 四个人 AA」会多发一次。
        guard let result = await extract(input, keys: [text, trimmed, KeeperRules.strippingPeopleCount(trimmed)]) else {
            return .unclear
        }
        return AssistantRouterRules.decide(utterance: trimmed, tags: result.topics, modelVerb: result.verb,
                                           names: names, runtime: runtime)
    }

    func sentence(_ text: String, manager: TransactionManager, homeCurrency: String) async throws -> LedgerSentenceDraft {
        // 名单与端侧同一次读（`LedgerExtractionVocabulary.read`，`.sentence`：分类、最近 6 种币种、卡名单按储值模块挡）。
        let ledger = LedgerExtractionVocabulary.read(manager, for: .sentence)
        let categories = ledger.categories
        let result = await result(for: text, today: StreetClock.dayKey(clock()), categories: categories)
        let raw = Self.folded(result.log, keys: ["category"], categories: categories, manager: manager)
        let draft = LedgerSentenceRules.resolve(utterance: text, raw: raw,
                                                categories: categories,
                                                currencies: ledger.currencies,
                                                accounts: ledger.accounts, homeCurrency: homeCurrency)
        // 次序照端侧：模块闸在 `resolve` 之后、分类规则之前（分类规则要看档位：借贷档不套店规则）。
        return LedgerSentenceExtractor.applyingCategoryRule(to: Self.moduleGated(draft, defaults: manager.defaults),
                                                            manager: manager)
    }

    func query(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerQuery {
        // `.query`：分类、币种候选（主币种 + 最近 4 种）、卡名单（按储值模块挡）、商户原串。
        let ledger = LedgerExtractionVocabulary.read(manager, for: .query)
        let categories = ledger.categories
        let result = await result(for: text, today: today, categories: categories)
        let raw = Self.folded(result.query, keys: ["category"], categories: categories, manager: manager)
        return LedgerQueryRules.resolve(utterance: text, raw: raw,
                                        categories: categories,
                                        currencies: ledger.currencies,
                                        accounts: ledger.accounts,
                                        merchants: LedgerQueryExtractor.merchantCandidates(fromNames: ledger.merchantNames))
    }

    func edit(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerEditRequest {
        // `.edit`：分类、卡名单（不看模块，端侧同）、商户原串。
        let ledger = LedgerExtractionVocabulary.read(manager, for: .edit)
        let categories = ledger.categories
        let result = await result(for: text, today: today, categories: categories)
        let raw = Self.folded(result.edit, keys: ["category", "targetCategory"], categories: categories, manager: manager)
        return LedgerEditRules.resolve(utterance: text, raw: raw,
                                       categories: categories,
                                       accounts: ledger.accounts,
                                       merchants: LedgerQueryExtractor.merchantCandidates(fromNames: ledger.merchantNames))
    }

    func capability(_ text: String, allKeys: [String], runtime: AssistantRouterRules.RuntimeNames) async -> String? {
        let options = AssistantCapabilityMatcher.options(for: text, allKeys: allKeys, runtime: runtime)
        // 与端侧 `AssistantRouter.pickCapabilityOutcome` 同：候选不多于一条就不问模型。
        guard options.count > 1 else { return options.first }
        let result = await result(for: text, today: StreetClock.dayKey(clock()),
                                  categories: Self.deduplicated(runtime.categories), capabilityOptions: options)
        // 代码侧再对一遍候选（端侧 `pickOne` 同一道：只认候选里的串）。
        guard let pick = result.capability, options.contains(pick) else { return nil }
        return pick
    }

    /// 第四轮 W13：这一句记下的抽取结果（`route` 那一次按原话 / 去空白 / 剪人数登记的），⛔ 不发请求。
    /// 连不上的那一句、没发过的句子 = nil；弃权 = `.abstained`（`shape` 为 nil）。
    func cloudExtraction(_ text: String) -> ClaudeExtractResult? {
        recalled(text) ?? recalled(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: 一次调用

    /// 这一句的结果：记着就取；这一句刚连不上就弃权（同一句不发第二次）；都不是才发一次
    /// （今天的 `KeeperEngine` 只会在 `route` 之后、或「记还是问」贴纸点完之后来取，那两处都记着；这一支是兜底）。
    private func result(for text: String, today: String, categories: [String],
                        capabilityOptions: [String] = []) async -> ClaudeExtractResult {
        if let hit = recalled(text) { return hit }
        if failedKeys.contains(text) { return .abstained }
        let input = ClaudeExtractInput(utterance: text, today: today, categories: categories, capabilityOptions: capabilityOptions)
        return await extract(input, keys: [text]) ?? .abstained
    }

    /// 发一次。连不上 ⇒ 记错、回 nil；回了但读不出 ⇒ 弃权（`.abstained`，也记下，后面几跳不再发）。
    private func extract(_ input: ClaudeExtractInput, keys: [String]) async -> ClaudeExtractResult? {
        guard let system = ClaudeExtractPrompt.system else {
            fail(.notConfigured, keys: keys)
            return nil
        }
        let response: AssistantCloudResponse
        do {
            response = try await transport.send(input.request(system: system))
        } catch let error as AssistantTransportError {
            fail(error, keys: keys)
            return nil
        } catch is CancellationError {
            fail(.cancelled, keys: keys)
            return nil
        } catch {
            fail(.malformed, keys: keys)
            return nil
        }
        eval?.addModelCall(response.usage)
        let result = ClaudeExtractResult(response: response) ?? .abstained
        failedKeys = []
        remember(result, keys: keys)
        return result
    }

    private func fail(_ error: AssistantTransportError, keys: [String]) {
        failure = error
        failedKeys = Set(keys)
    }

    private func recalled(_ text: String) -> ClaudeExtractResult? {
        remembered.last { $0.key == text }?.result
    }

    private func remember(_ result: ClaudeExtractResult, keys: [String]) {
        for key in Self.deduplicated(keys) {
            remembered.removeAll { $0.key == key }
            remembered.append((key, result))
        }
        // 一句话最多登记三个键（原话 / 去空白 / 剪人数），按「句」留 `rememberedCapacity` 句。
        let overflow = remembered.count - Self.rememberedCapacity * 3
        if overflow > 0 { remembered.removeFirst(overflow) }
    }

    // MARK: 模块闸（与端侧一致）

    /// 端侧 `LedgerSentenceExtractor` 私有那一层（`extract(utterance:ledger:defaults:homeCurrency:)`）在 `resolve` 之后摘的三格，
    /// 这里用 `ModuleToggle` 的同几个公开函数、同样的条件逐条照做（只读那段判据，没搬它的私有函数）：
    /// ① 档位：档位那一行不显示（`ledgerKindRowVisible` 为假），或这一档此刻选不出来（不在 `selectableKinds` 里）⇒ 摘掉；
    /// ② 共享标：AA 模块关着（`isOn(.aaSplit)` 为假）⇒ 摘掉；
    /// ③ 次数：次数那一行不显示（`sessionCountRowVisible` 为假）⇒ 摘掉。
    /// v7 里 `ModuleToggle` 是常数（`Services/Kept/ModuleShim.swift`：储值卡、计次两件砍掉的一律关，其余一律开），
    /// 所以今天实际摘的是充值档（`topUp`）与次数；共享标与其余档位原样留着。
    /// 卡名单那一维端侧在读库时就按 `sessionCountRowVisible` 挡了（`LedgerExtractionVocabulary.read` 的 `.sentence`），这里一直传空。
    static func moduleGated(_ draft: LedgerSentenceDraft, defaults: UserDefaults) -> LedgerSentenceDraft {
        var out = draft
        if let kind = out.kind {
            let selectable = ModuleToggle.selectableKinds(defaults)
            if !ModuleToggle.ledgerKindRowVisible(defaults) || !selectable.contains(kind) {
                out.kind = nil
            }
        }
        if out.shared, !ModuleToggle.isOn(.aaSplit, defaults) {
            out.shared = false
        }
        if out.sessionCount != nil, !ModuleToggle.sessionCountRowVisible(defaults) {
            out.sessionCount = nil
        }
        return out
    }

    // MARK: 小工具

    static func deduplicated(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// 上下文里给的店名单里有中文名（「咖啡」）；规则层的 `picked` 只认库里的规范名（「Coffee」）。
    /// 模型挑了中文名 ⇒ 用 `ShopNaming.resolve` 折回那家店的规范名；折不回就原样（交给 `picked` 去拒）。
    static func folded(_ raw: [String: String], keys: [String], categories: [String], manager: TransactionManager) -> [String: String] {
        var out = raw
        for key in keys {
            guard let value = out[key], !categories.contains(value),
                  let shop = ShopNaming.resolve(value, context: manager.context) else { continue }
            out[key] = shop.name
        }
        return out
    }
}
