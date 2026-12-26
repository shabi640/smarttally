//
//  AssistantSegment.swift
//  finance · v7 AI 接口批 · 带工具那条路的「一段对话」（单元 F4；契约 docs/v7/ai/AI-CONTRACTS.md §2.16；relay/PROTOCOL.md §8.4）
//
//  一段对话 = 一个 `conversation_id` + 一份只追加的 `messages`。每次请求把整份发出去（之前回复里的 `thinking` /
//  `compaction` 块原样带着，压缩之后也不裁），转发服务与上游靠它续上缓存和推理。
//
//  这里只放「段」本身的状态和几块消息的拼法；什么时候新开一段、一轮怎么走，在 `AssistantToolLoop`。
//
//  三个容易弄错的地方：
//  · `messages` 只收「已经有回应」的消息：一条 user 消息只有在模型对它回过话之后才进来。这一轮没办完（连不上、拒答、
//    卡纸）时，最后那条没人回的 user 消息不进历史 —— 去掉的只是历史的**尾巴**，前面发出去、答过的一个字节不动
//    （Haiku 5.5 的历史编辑检查只看思考块之前的内容，删尾巴不碰它；模型迁移指南 Breaking change 5）。
//  · 那条没人回的消息里若有 `tool_result`（它回答的是历史里最后一条 assistant 的 `tool_use`），这些块挪进 `carry`，
//    下一句话的 user 消息开头先放它们，后面才是上下文头和用户的话 —— 不然历史里那个 `tool_use` 没有结果，下一次请求就是 400。
//    `ask_choice` 之后停下也是这一条路：它的结果放进 `carry`，用户点的那颗贴纸作为下一句话跟在后面。
//  · 一段丢掉的时候（5 分钟没接话、转发服务说太长、拒答），里面「模型还不知道的写入结果」不能跟着丢：
//    `propose_*` 的结果里带 `preview_id` + `status` 的，换成一行 `preview_resolved` 事件，下一句话带给新的一段
//    （规格 §6.2 第 4 步的同一种事件），免得模型把已经记好的再提一遍。
//  · （FX-A · R3-07）丢掉一段时**还在等用户按的卡**也不能没了痕迹：这一段里工具回过 `awaiting_user` 的预览记在 `previews`，
//    换段时交给新的一段（`carriedPending`），下一句话开场时还摆着的各出一行 `{"event": "preview_pending", "preview_id", "tool", "input"}`
//    （`input` 是模型当时写的入参，原样），免得模型照原话再提一张一样的卡。之后了结的照旧走 `preview_resolved`。
//

import Foundation

/// 带工具那条路的一段对话。值类型，由 `AssistantToolLoop` 独占。
struct AssistantSegment {

    /// 发给转发服务的 `conversation_id`（relay/PROTOCOL.md §8.1：1–64 个 `[A-Za-z0-9_-]`）。新开一段就换一个。
    let id: String
    /// 已经有回应的历史：`[{role, content: [块…]}, …]`，只追加。
    private(set) var messages: [AssistantJSON] = []
    /// 下一条 user 消息开头要先放的 `tool_result` 块（回答历史里最后那条 assistant 的 `tool_use`）。
    var carry: [AssistantJSON] = []
    /// 还没送到模型手里的预览事件（`preview_resolved`），下一句话带上。
    var undeliveredEvents: [AssistantJSON] = []
    /// 这一段最近一次请求拿到回复的时刻（判断「5 分钟没接话」）；还没发过 = nil。
    var lastResponseAt: Date?
    /// 这一段里工具摆出来的预览（按先后）：`awaiting` = 工具回给模型的是 `awaiting_user`（卡还摆着）。FX-A · R3-07 / R1-13。
    var previews: [Preview] = []
    /// 上一段（几段）交过来的、当时还摆着的预览：下一句话开场时还没了结的各出一行 `preview_pending`。
    var carriedPending: [Preview] = []

    /// 工具摆出来的一张预览（预览 id、哪个接口、模型写的入参原样）。
    struct Preview: Hashable {
        let id: String
        let tool: String
        let input: AssistantJSON
        var awaiting: Bool

        /// 新的一段开场时那一行：`{"event": "preview_pending", "preview_id", "tool", "input"}`。
        var pendingEvent: AssistantJSON {
            ["event": "preview_pending", "preview_id": .string(id), "tool": .string(tool), "input": input]
        }
    }

    init(id: String = AssistantSegment.newID()) {
        self.id = id
    }

    /// 一段新的号：`c_` + 32 位小写十六进制。
    static func newID() -> String {
        "c_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    /// 历史里最后一次回复之后超过 `AssistantLimits.segmentIdle`（5 分钟）没接话 ⇒ 该新开一段（规格 §7.4；缓存也过期了）。
    func isIdle(at now: Date) -> Bool {
        guard let lastResponseAt else { return false }
        return now.timeIntervalSince(lastResponseAt) > AssistantLimits.segmentIdle
    }

    /// 把这一轮里已经有回应的消息接到历史后面。
    mutating func append(_ more: [AssistantJSON]) {
        messages.append(contentsOf: more)
    }

    /// 这一段要丢了：`carry` 里模型还没看到的写入结果换成事件，连同没送到的事件一起交给下一段。
    func eventsToCarryOver() -> [AssistantJSON] {
        undeliveredEvents + AssistantSegment.previewEvents(fromToolResults: carry)
    }

    /// 这一段要丢了：当时还摆着的预览（连同上一段交过来、还没送出去的）交给下一段（FX-A · R3-07）。
    func pendingToCarryOver() -> [Preview] {
        var seen = Set<String>()
        return (carriedPending + previews.filter(\.awaiting)).filter { seen.insert($0.id).inserted }
    }

    /// 这一段（含交过来的）认得的全部预览 id。
    var previewIDs: Set<String> { Set(previews.map(\.id) + carriedPending.map(\.id)) }

    // MARK: - 消息的拼法（规范写法由 `AssistantJSON.rendered()` 负责；这里只定形状）

    static func userMessage(_ blocks: [AssistantJSON]) -> AssistantJSON {
        ["role": "user", "content": .array(blocks)]
    }

    /// 模型的回复整个数组原样放回去（`thinking` / `compaction` / `tool_use` / `text` 一个都不挑、不改）。
    static func assistantMessage(_ content: [AssistantJSON]) -> AssistantJSON {
        ["role": "assistant", "content": .array(content)]
    }

    static func textBlock(_ text: String) -> AssistantJSON {
        ["type": "text", "text": .string(text)]
    }

    /// 一个工具的结果块：`content` 是结果的规范写法（字符串）；出错的带 `is_error: true`。
    static func toolResultBlock(id: String, result: AssistantToolResult) -> AssistantJSON {
        var block: [String: AssistantJSON] = ["type": "tool_result", "tool_use_id": .string(id), "content": .string(result.json.rendered())]
        if result.isError { block["is_error"] = true }
        return .object(block)
    }

    /// `ask_choice` 的结果块补一格 `"answered": false`（用户没点贴纸、另说了一句；FX-A · R3-03）。块还没发出去过（在 `carry` 里），
    /// 改它不是改历史。读不出来就原样。
    static func unansweredChoice(_ block: AssistantJSON) -> AssistantJSON {
        guard var object = block.objectValue, let text = object["content"]?.stringValue,
              var result = (try? AssistantJSON.parse(text))?.objectValue else { return block }
        result["answered"] = false
        object["content"] = .string(AssistantJSON.object(result).rendered())
        return .object(object)
    }

    /// 一条消息里的 `tool_result` 块。
    static func toolResults(in message: AssistantJSON) -> [AssistantJSON] {
        (message["content"]?.arrayValue ?? []).filter { $0["type"]?.stringValue == "tool_result" }
    }

    // MARK: - 写入结果 → 事件

    /// 这几种状态值得在新的一段里告诉模型（模型据此不再重提）；`awaiting_user` 之后真按了，预览存储自己会再出事件，
    /// `invalid` 什么都没摆。
    static let carriedStatuses: Set<String> = ["applied", "edited_applied", "declined", "failed", "expired"]

    /// 从一组 `tool_result` 块里挑出预览的结果（`{"preview_id", "status", …}`），换成
    /// `{"event": "preview_resolved", "preview_id": …, "status": …, …}`（规格 §6.2 第 4 步那一行事件的形状）。
    static func previewEvents(fromToolResults blocks: [AssistantJSON]) -> [AssistantJSON] {
        blocks.compactMap { block -> AssistantJSON? in
            guard block["type"]?.stringValue == "tool_result",
                  let text = block["content"]?.stringValue,
                  let value = try? AssistantJSON.parse(text),
                  var object = value.objectValue,
                  object["preview_id"]?.stringValue != nil,
                  let status = object["status"]?.stringValue, carriedStatuses.contains(status) else { return nil }
            object["event"] = "preview_resolved"
            return .object(object)
        }
    }
}
