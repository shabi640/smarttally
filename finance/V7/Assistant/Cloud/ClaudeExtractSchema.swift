//
//  ClaudeExtractSchema.swift
//  finance · v7 AI 接口批 · 云端抽取的固定说明、输出结构、请求与解码（单元 F3；契约 docs/v7/ai/AI-CONTRACTS.md §2.17）
//  ⚠️ 第四轮 W14（RULINGS H4-104）起会话里联网时不再发抽取；输出结构、请求与转发服务那头的抽取路先留着不调用，以后另批清理。
//
//  掌柜要用模型的五跳（route / sentence / query / edit / capability）在云端并成一次调用，这里是那一次调用的三样东西：
//  · `ClaudeExtractPrompt`：给 Claude 的固定说明（`Resources/AssistantExtractRules.txt`）+ 输出结构（`output_config.format`）。
//    两样对所有用户逐字节相同（才能命中缓存）：日期、店名、这句话一律在 user 消息里（`ClaudeExtractInput`）。
//  · `ClaudeExtractInput`：一句话的 user 消息 = 一行上下文 JSON + 用户原话，两个 text 块。
//  · `ClaudeExtractResult`：把回来的 JSON 拆成 1.0 规则层要的那几格 —— 路由的两票（`modelVerb` / 标签）、
//    三张 `raw: [String: String]`（`LedgerSentenceRules` / `LedgerQueryRules` / `LedgerEditRules.resolve` 的入参）、能力那一挑。
//
//  输出结构**照 1.0 三张字段清单生成**（`LedgerSentenceSchema` / `LedgerQuerySchema` / `LedgerEditSchema.fieldPlans`，只读）：
//  每一格的名字与取值就是规则层读的那一格，⛔ 不发明规则层读不了的格。⛔ 端侧的 prompt / schema 一个字没动 ——
//  这里只**读**那三张表的名字与封闭取值，说明文字是另写的一份（在 `AssistantExtractRules.txt`）。
//
//  第四轮 W13：顶层多一格 `shape`（「钱上是哪一类」，八选一、必填）—— 这一格不是 1.0 规则层读的，是 v7 引擎联网出草稿前那一道
//  （`KeeperShapeGate`）读的。说明那一段与结构的写法照评测会话量过的那一版逐字落（docs/v7/ai/win/data/win-shape-wording-20261114.txt）。
//
//  JSON Schema 只用 claude-api 资料（shared/tool-use-concepts.md「JSON Schema Limitations」）列为支持的写法：
//  `type` object / string / array、`enum`、`properties`、`required`、`additionalProperties: false`（每个对象都要）、`items`。
//  不用 `anyOf` / `null` / `minItems` / `maxItems` / `description`：「没说」一律是空串 ""（`enum` 里也收 ""），
//  解码时空串当没有；「一到三个标签」写在说明里，解码时只取前三个。
//

import Foundation

// MARK: - 固定说明 + 输出结构

enum ClaudeExtractPrompt {

    static let rulesResourceName = "AssistantExtractRules"

    /// 固定说明全文。读不到 ⇒ nil（`ClaudeKeeperModel` 按「没接上」`notConfigured` 处理）。
    static let rules: String? = {
        guard let url = Bundle(for: AssistantServices.self).url(forResource: rulesResourceName, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty else { return nil }
        return text
    }()

    /// `system` 块：固定说明一块，末尾打缓存断点（转发服务只收 `{"type": "ephemeral"}`，relay/PROTOCOL.md §8.2）。
    static var system: [AssistantJSON]? {
        guard let rules else { return nil }
        return [["type": "text", "text": .string(rules), "cache_control": ["type": "ephemeral"]]]
    }

    /// 一格是不是不进输出结构，以及为什么。
    /// · `account`（`LedgerEditSchema` 的 `.runtime(.account)`）：掌柜喂规则层的卡名单恒为空
    ///   （`RulesOnlyKeeperModel` 与 `KeeperEngine.World.runtime` 都传 `accounts: []`），这一格模型给了规则层也读不了；
    /// · `.runtimeSet`：三张表里今天一格都没有（1.0 的 `WaveFiveCoverageTests.onlyTheConfigPathHasASetField` 钉着）。
    static func isLeftOut(_ plan: DeltaFieldPlan) -> Bool {
        switch plan.shape {
        case .runtime(.account), .runtimeSet: return true
        default: return false
        }
    }

    /// 三段 `raw`：键 = 输出结构里的段名，值 = 1.0 的那张字段清单（顺序即 `required` 的顺序）。
    static let sections: [(key: String, plans: [DeltaFieldPlan])] = [
        ("log", LedgerSentenceSchema.fieldPlans.filter { !isLeftOut($0) }),
        ("query", LedgerQuerySchema.fieldPlans.filter { !isLeftOut($0) }),
        ("edit", LedgerEditSchema.fieldPlans.filter { !isLeftOut($0) }),
    ]

    /// 路由那一票的五个动词（与端侧 `AssistantRouter.pickVerb` 同一份候选，同样没有逃生门）。
    static let verbOptions: [String] = AssistantVerb.allCases.map(\.rawValue)

    /// 第四轮 W13：`shape` 的八个取值（`ClaudeExtractShape` 的顺序）。
    static let shapeOptions: [String] = ClaudeExtractShape.allCases.map(\.rawValue)

    /// 一格的结构：自由串 / 运行时名单（名单在 user 消息里，校验在规则层）⇒ string；封闭取值 ⇒ enum + ""。
    static func fieldSchema(_ plan: DeltaFieldPlan) -> AssistantJSON {
        switch plan.shape {
        case .fixed(let options):
            return ["type": "string", "enum": .array((options + [""]).map { .string($0) })]
        case .free, .runtime, .runtimeSet:
            return ["type": "string"]
        }
    }

    /// 对象：所有格都 required、`additionalProperties: false`（结构化输出要求每个对象都这样）。
    static func object(_ fields: [(String, AssistantJSON)]) -> AssistantJSON {
        var properties: [String: AssistantJSON] = [:]
        for (name, schema) in fields { properties[name] = schema }
        return ["type": "object",
                "properties": .object(properties),
                "required": .array(fields.map { .string($0.0) }),
                "additionalProperties": false]
    }

    /// 整份输出结构（JSON Schema）。
    static let schema: AssistantJSON = {
        var fields: [(String, AssistantJSON)] = [
            ("verb", ["type": "string", "enum": .array(verbOptions.map { .string($0) })]),
            // 第四轮 W13：「钱上是哪一类」，必填、八选一（⛔ 不收 ""：评测会话量的就是这个写法）。
            // 位置照量过的那一版：`required` 是 verb, shape, topics, log, query, edit, capability；properties 渲染时按字母排。
            ("shape", ["type": "string", "enum": .array(shapeOptions.map { .string($0) })]),
            ("topics", ["type": "array", "items": ["type": "string"]]),
        ]
        for section in sections {
            fields.append((section.key, object(section.plans.map { ($0.name, fieldSchema($0)) })))
        }
        fields.append(("capability", ["type": "string"]))
        return object(fields)
    }()

    /// `output_config.format` 的值（Messages API 的形状：`{"type": "json_schema", "schema": {…}}`）。
    /// ⚠️ 放进 `AssistantCloudRequest.outputFormat` 的是**整个 format 对象**，`RelayTransport`（F2）原样放到 `request.output_config.format`。
    static let outputFormat: AssistantJSON = ["type": "json_schema", "schema": schema]
}

// MARK: - 一句话的请求

struct ClaudeExtractInput: Hashable, Sendable {
    /// 用户原话（掌柜传进来的那一句）。
    var utterance: String
    /// "yyyy-MM-dd"（`StreetClock.dayKey`）。
    var today: String
    /// 店（分类）名单：规范名与中文名都可能在里面（`KeeperEngine.World.runtime.categories`）；模型挑中文名时由 `ClaudeKeeperModel` 折回规范名。
    var categories: [String]
    /// 「配」的候选能力（`AssistantCapabilityMatcher.options`）；只有多于一条时才带，否则空（不进上下文）。
    var capabilityOptions: [String]

    /// 第一个 text 块：一行上下文 JSON（规范写法，键序固定）。
    var contextLine: String {
        var context: [String: AssistantJSON] = ["today": .string(today),
                                                "categories": .array(categories.map { .string($0) })]
        if !capabilityOptions.isEmpty { context["capability_options"] = .array(capabilityOptions.map { .string($0) }) }
        return AssistantJSON.object(context).rendered()
    }

    /// 这一句的 user 消息：上下文一块 + 原话一块（只用 text 块：转发服务的 extract 路线只收文字类，relay/PROTOCOL.md §8.1）。
    var message: AssistantJSON {
        ["role": "user",
         "content": [["type": "text", "text": .string(contextLine)],
                     ["type": "text", "text": .string(utterance)]]]
    }

    /// 发给转发服务的请求：`extract` 路线、单发、不带历史、不带工具。
    /// ⛔ 模型名、effort、`max_tokens`、thinking 一个都不带（服务器钉死，relay/PROTOCOL.md §8.2）。
    func request(system: [AssistantJSON]) -> AssistantCloudRequest {
        AssistantCloudRequest(route: .extract, system: system, tools: nil, messages: [message],
                              outputFormat: ClaudeExtractPrompt.outputFormat)
    }
}

// MARK: - 「钱上是哪一类」（第四轮 W13）

/// 抽取多答的那一格 `shape`：模型从整句判这句话在钱上是哪一类（说明在 `AssistantExtractRules.txt` 的 `shape:` 那一段）。
/// 封闭取值，顺序就是输出结构里 `enum` 的顺序（评测会话量过的那一版，docs/v7/ai/win/data/win-shape-wording-20261114.txt ③）。
/// 引擎怎么用它见 `KeeperShapeGate`。
enum ClaudeExtractShape: String, CaseIterable, Hashable, Sendable {
    /// 自己花自己的钱买的 / 付的，句里的金额就是付的总数。
    case purchase
    /// 自己付的、跟没点名的人平分（「四个人 AA」）。
    case splitEven = "split_even"
    /// 总数要算或要问（单价、按量、几个数）。
    case needsSum = "needs_sum"
    /// 钱进来（工资、收入、退款、卖东西、收到的钱）。
    case moneyIn = "money_in"
    /// 和别人之间的钱（借、还、欠、别人付的、点了名的分摊、垫了要拿回来的）。
    case people
    /// 存进 / 取出存钱目标、罐子、基金。
    case savings
    /// 改 App 里已有的东西（一笔账、固定账单、预算、规则、设置）。
    case change
    /// 别的（问句也在这里）。
    case other
}

// MARK: - 解码

struct ClaudeExtractResult: Hashable, Sendable {
    /// 路由的模型那一票（端侧 `pickVerb` 的位置）。
    var verb: AssistantVerb?
    /// 第四轮 W13：模型判的「钱上是哪一类」。认不得的值 / 回话里没有这一格 = nil（线上结构化输出必填，nil 只出现在测试与回放里）。
    var shape: ClaudeExtractShape?
    /// 路由的标签那一票（端侧 contentTagging 的位置）；最多三个。
    var topics: [String]
    /// `LedgerSentenceRules.resolve` 的 `raw`。
    var log: [String: String]
    /// `LedgerQueryRules.resolve` 的 `raw`。
    var query: [String: String]
    /// `LedgerEditRules.resolve` 的 `raw`。
    var edit: [String: String]
    /// 「配」那一挑（在 `capability` 方法里再对一遍候选）。
    var capability: String?

    /// 模型那几票全部弃权（拒答、撞上限、回来的不是 JSON）：等于 `RulesOnlyKeeperModel` 的喂法。
    static let abstained = ClaudeExtractResult(verb: nil, topics: [], log: [:], query: [:], edit: [:], capability: nil)

    /// 从一次回复里读。只认 `end_turn` 且 text 块拼起来是一个 JSON 对象；否则 nil（调用方当弃权）。
    /// `thinking` 块不读（`AssistantCloudResponse.text` 只拼 text 块）。
    init?(response: AssistantCloudResponse) {
        guard response.stopReason == .endTurn,
              let json = try? AssistantJSON.parse(response.text),
              json.objectValue != nil else { return nil }
        self.init(json: json)
    }

    init(verb: AssistantVerb?, shape: ClaudeExtractShape? = nil, topics: [String], log: [String: String], query: [String: String],
         edit: [String: String], capability: String?) {
        self.verb = verb
        self.shape = shape
        self.topics = topics
        self.log = log
        self.query = query
        self.edit = edit
        self.capability = capability
    }

    /// 逐格取串，⛔ 不 parse、不映射（那是规则层的活，照 1.0 `LedgerSentenceSchema.decode` 的姿势）：
    /// 空串 / 不是串 / 结构里没有的键 = 没有。
    init(json: AssistantJSON) {
        func text(_ value: AssistantJSON?) -> String? {
            guard let s = value?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
            return s
        }
        func section(_ key: String) -> [String: String] {
            guard let plans = ClaudeExtractPrompt.sections.first(where: { $0.key == key })?.plans else { return [:] }
            var out: [String: String] = [:]
            for plan in plans {
                if let value = text(json[key]?[plan.name]) { out[plan.name] = value }
            }
            return out
        }
        verb = text(json["verb"]).flatMap(AssistantVerb.init(rawValue:))
        shape = text(json["shape"]).flatMap(ClaudeExtractShape.init(rawValue:))
        topics = Array((json["topics"]?.arrayValue ?? []).compactMap { text($0) }.prefix(3))
        log = section("log")
        query = section("query")
        edit = section("edit")
        capability = text(json["capability"])
    }
}
