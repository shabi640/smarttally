//
//  AssistantBudget.swift
//  finance · v7 AI 接口批 · 地基（契约 docs/v7/ai/AI-CONTRACTS.md §2.11 / §2.14；归属：总控）
//
//  这一批里所有「上限」的数，集中在一处；外加评测出口（规格 §8.1 的四条状态路径）。
//  ⚠️ 数字纪律：每个数后面写了出处。「契约定」= 这一批自己定的工程上限，不是量出来的。
//

import Foundation

enum AssistantLimits {
    // —— 用户裁定（docs/v7/ai/RULINGS.md A6）——
    /// 任何一次请求的输入不超过这么多 token（Haiku 5.5 的便宜档）。真正拦的是转发服务的硬闸；App 只用它判断要不要新开一段。
    static let maxPromptTokens = 100_000
    /// 到这条线服务端自动压缩（转发服务配的 `COMPACT_TRIGGER_TOKENS`；App 不带这个字段，这里只是对照，没有代码读它）。
    /// RULINGS H3-83：80,000 → 74,000（= 硬闸 95,000 − `maxStepTokens` − 1,000：压缩线下面最高的一轮加满一步也到不了硬闸）。
    static let compactTriggerTokens = 74_000
    /// 单步新增（一次回答的上限 + 一轮工具返回）压在这么多 token 以内。
    static let maxStepTokens = 20_000

    // —— 规格 ——
    /// 5 分钟没接话就新开一段对话（规格 §7.4「会话长度」；缓存的保质期也是 5 分钟）。
    static let segmentIdle: TimeInterval = 300
    /// 读取默认回几行 / 最多几行（规格 §5.1、§7.3 第 1 条）。
    static let readDefaultRows = 3
    static let readMaxRows = 20
    /// `handle`：内存里留最近 8 个、10 分钟有效（规格 §5.1）。
    static let handleCapacity = 8
    static let handleTTL: TimeInterval = 600
    /// 卡摆出来 4 分钟没按 → 工具先回 `awaiting_user`（规格 §6.2 第 3 步；为的是不让 5 分钟的缓存过期）。
    static let previewNudgeAfter: TimeInterval = 240
    /// 之后预览再留 10 分钟，过期作废（规格 §6.2 第 4 步）。
    static let previewExpiresAfterNudge: TimeInterval = 600
    /// 候选最多 3 个（规格 §5.1 错误那一条、§7.3 第 9 条）。
    static let maxCandidates = 3

    // —— 契约定（工程上限，没有量过；F4 接上假上游之后按实际的 token 数再核一次）——
    /// 一句话最多几轮模型调用（规格的目标是 2–3 轮；超过就停下说一句，不无限转）。
    static let maxRoundsPerTurn = 6
    /// 同一轮里所有工具返回加起来的字符上限。按最坏 1 个字符 2 个 token 估，5,000 字符 ≈ 10,000 token，
    /// 再加转发服务钉死的单次回答上限，守得住 `maxStepTokens`。超出的那几个返回换成一行 `busy`。
    // 总控 11-11：5,000 → 4,000。RULINGS A6 要单步新增 ≤ 20,000 token：转发服务的 `TOOLS_MAX_TOKENS` 默认 12,000，
    // 工具返回按最坏 1 字符 2 token 估，4,000 字符 = 8,000 token，合计 20,000（5,000 字符时是 22,000，F4 交付时算出来对不上）。
    static let maxToolResultCharsPerRound = 4_000
}

/// 一次模型调用花了多少（转发服务原样带回的 `usage`；压缩那一步的用量已经并进来）。
struct AssistantUsage: Hashable, Sendable {
    var inputTokens = 0
    var cacheReadTokens = 0
    var cacheWriteTokens = 0
    var outputTokens = 0

    /// 这次请求的提示长度（定价页的口径：全部输入，缓存读写都算）。
    var promptTokens: Int { inputTokens + cacheReadTokens + cacheWriteTokens }
    /// 下一次请求的提示至少这么长（这次的提示 + 这次的输出都会留在历史里）。
    var contextTokensAfter: Int { promptTokens + outputTokens }

    static func + (a: AssistantUsage, b: AssistantUsage) -> AssistantUsage {
        AssistantUsage(inputTokens: a.inputTokens + b.inputTokens, cacheReadTokens: a.cacheReadTokens + b.cacheReadTokens,
                       cacheWriteTokens: a.cacheWriteTokens + b.cacheWriteTokens, outputTokens: a.outputTokens + b.outputTokens)
    }
}

/// 评测出口（规格 §8.1）：只在内存里，App 自己用不上，评测和单测靠它做确定性检查。
/// 路径与规格逐字对应：`/assistant/presented[]`、`/assistant/previews[]`、`/assistant/tool_result_chars`、`/assistant/model_calls`。
/// 第四轮 W9（审查清单 F1「评测出口补全」）多两样：快照里带词元用量（`usage`，四项照上游 `usage` 的键名）；
/// 掌柜引擎那条路摆的展示类卡也能记进 `presented[]`（`recordEngineShown`，`tool` = `keeper_engine`）；
/// 无界面入口给 `presentedVia` 时每一条多记一格 `via`（`tools` / `engine`）。App 里不设 `presentedVia` = 记法与之前一样。
@MainActor
final class AssistantEvalState {

    /// 每次展示成功一条：`{tool, surface, view, filter?, count?, totals?, at}`（B1 的展示出口写）。
    private(set) var presented: [AssistantJSON] = []
    /// 每个预览一条：`{preview_id, tool, target, changed, status}`（C1 的预览存储写；状态变了改同一条）。
    private(set) var previews: [AssistantJSON] = []
    /// 这一段里所有工具返回的字符数之和（注册表写）。
    private(set) var toolResultChars = 0
    /// 模型调用次数（F3 的抽取、F4 的工具循环各自加）。
    private(set) var modelCalls = 0
    /// 累计用量（同上）。
    private(set) var usage = AssistantUsage()
    /// 每一次模型调用各自的用量，按先后（W9：评测要逐次看）。
    private(set) var callUsages: [AssistantUsage] = []
    /// 超过各自字符上限的返回（接口名 → 最大的那次字符数）；空 = 都守住了。
    private(set) var overBudget: [String: Int] = [:]
    /// 无界面入口（评测）设：展示日志每一条记下是哪条路摆的（回 nil = 不记这一格）。App 里不设。
    var presentedVia: (@MainActor () -> String?)?

    init() {}

    func recordPresented(_ entry: AssistantJSON) {
        guard let via = presentedVia?(), case .object(var object) = entry else {
            presented.append(entry)
            return
        }
        object["via"] = .string(via)
        presented.append(.object(object))
    }

    /// 掌柜引擎那条路（规则 / 抽取）经 `KeeperChatMapper` 摆出来的展示类卡：答案卡、追问贴纸（审查清单 F1：原来 `presented[]` 漏了这一路）。
    /// 一条：`{tool: "keeper_engine", surface: "chat", view: "answer" | "choice", title?, big?, count?, options?, at}`；别的块不记（回 false）。
    /// 草稿卡 / 确认小票走 `previews[]`，不在这里。
    @discardableResult
    func recordEngineShown(_ block: KeeperChatBlock, at: Date) -> Bool {
        let stamp = AssistantJSON.string(AssistantPresenter.stamp(at))
        switch block {
        case .answer(let card):
            recordPresented(.compact([("tool", "keeper_engine"), ("surface", "chat"), ("view", "answer"),
                                      ("title", .string(card.k)), ("big", card.big.map(AssistantJSON.string)),
                                      ("count", .number(Double(card.total))), ("at", stamp)]))
            return true
        case .picks(let picks):
            let options = picks.items.compactMap { chip -> AssistantJSON? in
                if case .say = chip.target { return .string(chip.title) }
                return nil
            }
            guard !options.isEmpty else { return false }
            recordPresented(.compact([("tool", "keeper_engine"), ("surface", "chat"), ("view", "choice"),
                                      ("options", .array(options)), ("at", stamp)]))
            return true
        default:
            return false
        }
    }

    /// 新预览追加；已有的（同一个 `preview_id`）整条换掉。
    func recordPreview(_ entry: AssistantJSON) {
        let id = entry["preview_id"]?.stringValue
        if let id, let index = previews.firstIndex(where: { $0["preview_id"]?.stringValue == id }) {
            previews[index] = entry
        } else {
            previews.append(entry)
        }
    }

    func addToolResult(tool: AssistantToolName, chars: Int) {
        toolResultChars += chars
        if chars > tool.maxResultChars { overBudget[tool.rawValue] = max(overBudget[tool.rawValue] ?? 0, chars) }
    }

    func addModelCall(_ used: AssistantUsage) {
        modelCalls += 1
        usage = usage + used
        callUsages.append(used)
    }

    /// 一个任务开头清一次（评测的无界面入口 F5 调）。
    func reset() {
        presented = []
        previews = []
        toolResultChars = 0
        modelCalls = 0
        usage = AssistantUsage()
        callUsages = []
        overBudget = [:]
    }

    /// `{"assistant": {"presented": […], "previews": […], "tool_result_chars": n, "model_calls": n, "usage": {…}}}`。
    /// `usage` 是 W9 加的（四项之和，键名照上游）；规格 §8.1 的四条路径一个字没动。
    func snapshot() -> AssistantJSON {
        ["assistant": ["presented": .array(presented),
                       "previews": .array(previews),
                       "tool_result_chars": .number(Double(toolResultChars)),
                       "model_calls": .number(Double(modelCalls)),
                       "usage": AssistantEvalState.usageJSON(usage)]]
    }

    /// 用量 → JSON，键名照上游 `usage`（`input_tokens` / `cache_read_input_tokens` / `cache_creation_input_tokens` / `output_tokens`）。
    /// ⚠️ 这是 `AssistantUsage` 的四项（`RelayWire.usage` 已把压缩那一步并进来），不是上游那一格的原样 JSON（`iterations` 等不在里面）。
    nonisolated static func usageJSON(_ u: AssistantUsage) -> AssistantJSON {
        ["input_tokens": .number(Double(u.inputTokens)), "cache_read_input_tokens": .number(Double(u.cacheReadTokens)),
         "cache_creation_input_tokens": .number(Double(u.cacheWriteTokens)), "output_tokens": .number(Double(u.outputTokens))]
    }
}
