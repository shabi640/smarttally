//
//  AssistantTransport.swift
//  finance · v7 AI 接口批 · 云端传输的抽象（契约 docs/v7/ai/AI-CONTRACTS.md §2.15；归属：总控。真实现 `RelayTransport` 归 F2）
//
//  App 从不直接连 Anthropic，也不持有任何 key：所有模型调用经开发者自己的转发服务（RULINGS A2）。
//  这里只定 Swift 这一侧的形状；线上的字节格式（路径、鉴权头、错误体）写在仓库的 `relay/PROTOCOL.md`，由 `RelayTransport` 照着实现。
//
//  请求是 Messages API 的形状，**去掉被转发服务钉死的字段**：`model`、`max_tokens`、`output_config.effort`、`thinking`、
//  `betas`、`context_management`（默认 74,000 token 自动压缩，RULINGS H3-83）都由服务端按配置加，App 不带（RULINGS A5 / A6）。
//  App 只说走哪条路（`extract` 抽取 / `tools` 带工具），转发服务按路由选参数。
//
//  回来的东西**原样保留**：`content` 里的 `thinking` / `compaction` / `tool_use` 块一个字节不改地放回下一次请求的历史里
//  （Haiku 5.5：思考块原样回传、历史只追加不改写，RULINGS C）。
//
//  单测一律用 `ScriptedAssistantTransport`（按脚本回放）；这一批不跑真 Claude、不经手任何 key（RULINGS A8）。
//

import Foundation

/// 一次模型调用的请求。
struct AssistantCloudRequest: Hashable, Sendable {

    enum Route: String, Sendable {
        /// 掌柜的云端抽取（`ClaudeKeeperModel`）：一次调用、封闭结构的输出、不带工具。
        case extract
        /// 带工具的那条路（`AssistantToolLoop`）。
        case tools
    }

    var route: Route
    /// `system` 块数组（静态规则；末尾那一块带 `cache_control` 断点）。对所有用户逐字节相同。
    var system: [AssistantJSON]
    /// 工具定义数组（`AssistantToolCatalog.definitions` 原样）；抽取那条路 = nil。
    var tools: AssistantJSON?
    /// 历史：`[{role, content: [blocks…]}, …]`，只追加不改写。
    var messages: [AssistantJSON]
    /// 抽取那条路的输出结构（`output_config.format` 里的 JSON schema）；带工具那条路 = nil。
    var outputFormat: AssistantJSON?
    /// `tools` 路线一段对话一个（`[A-Za-z0-9_-]{1,64}`），新开一段就换；`extract` 不用。见 relay/PROTOCOL.md §8.1。
    /// 不进 `body`（那是给缓存算字节稳定用的）；`RelayTransport` 把它放在请求体顶层的 `conversation_id`。总控 11-11 加。
    var conversationId: String?

    init(route: Route, system: [AssistantJSON], tools: AssistantJSON? = nil, messages: [AssistantJSON], outputFormat: AssistantJSON? = nil,
         conversationId: String? = nil) {
        self.route = route
        self.system = system
        self.tools = tools
        self.messages = messages
        self.outputFormat = outputFormat
        self.conversationId = conversationId
    }

    /// 请求体里 App 负责的那一部分（规范写法，键序固定）。转发服务在它上面加钉死的字段。
    var body: AssistantJSON {
        .compact([("route", .string(route.rawValue)),
                  ("system", .array(system)),
                  ("tools", tools),
                  ("messages", .array(messages)),
                  ("output_format", outputFormat)])
    }
}

/// 一次模型调用的回复。
struct AssistantCloudResponse: Hashable, Sendable {

    enum StopReason: String, Sendable {
        case endTurn = "end_turn"
        case toolUse = "tool_use"
        /// 撞了单次回答的上限：记成一次失败去查原因，⛔ 不靠它压长度（规格 §7.6）。
        case maxTokens = "max_tokens"
        /// 安全分类器拒答：HTTP 200，`content` 可能是空的。Haiku 5.5 没有服务端 fallback，客户端自己接。
        case refusal
        /// 服务端要求把这一轮原样再发一次。
        case pauseTurn = "pause_turn"
        case stopSequence = "stop_sequence"
        case other
    }

    /// 回复的内容块，原样（`text` / `thinking` / `tool_use` / `compaction` …）。整个数组作为 assistant 消息放回历史。
    var content: [AssistantJSON]
    var stopReason: StopReason
    /// 这次调用的用量（含压缩那一步）。
    var usage: AssistantUsage
    /// 回包顶层的 `model`（实际答这一发的模型名）；回包里没有 = nil。评测要核「答的是不是要的那个模型」，
    /// 只给「从回话里取、不从配置里抄」这一用途（截图记账评测的 `results.jsonl` 里的 `model`）；别的调用点用不着、也不改行为。
    var model: String?

    init(content: [AssistantJSON], stopReason: StopReason, usage: AssistantUsage = AssistantUsage(), model: String? = nil) {
        self.content = content
        self.stopReason = stopReason
        self.usage = usage
        self.model = model
    }

    /// 所有 `text` 块连起来（最终答句）。
    var text: String {
        content.compactMap { block -> String? in
            guard block["type"]?.stringValue == "text" else { return nil }
            return block["text"]?.stringValue
        }.joined()
    }

    /// `tool_use` 块：`(id, name, input)`，按出现的先后。
    var toolUses: [(id: String, name: String, input: AssistantJSON)] {
        content.compactMap { block in
            guard block["type"]?.stringValue == "tool_use",
                  let id = block["id"]?.stringValue, let name = block["name"]?.stringValue else { return nil }
            return (id, name, block["input"] ?? .object([:]))
        }
    }
}

/// 传输层会出的错。每一种在会话流里怎么落，见契约 §2.16 的表。
enum AssistantTransportError: Error, Hashable, Sendable {
    /// 还没配转发服务的地址（开发期 / 用户还没部署）。
    case notConfigured
    /// 没网、连不上、超时。
    case offline
    /// 设备验证没过（App Attest / 会话令牌），重新握手也不行。
    case unauthorized
    /// 握手刚以 `unauthorized` 失败过，还在冷却期里（`RelayAuthenticator.handshakeCooldown`，5 分钟）：这一次没发请求。
    /// `until` = 冷却到点的时刻（到点之后再说一句就照常握手）。第四轮 W7b（稿图 173 第 3 句「刚才没连上，10:24 之后再试。」）；
    /// 原来报的是 `unauthorized`，和「设备不支持 / 被停用」分不开。不给「再试一次」。
    case handshakeCooldown(until: Date)
    /// 这台设备今天的额度用完了，或者全局日预算到了。`retryAfter`：多少秒之后再试（服务端给了才有）。
    case quotaExceeded(retryAfter: Int?)
    /// 转发服务的硬闸：这次请求的输入超过 100,000 token。⇒ 新开一段再发一次。
    case contextTooLarge
    /// 上游忙（429 / 529）。
    case busy(retryAfter: Int?)
    /// 转发服务或上游 5xx。
    case server(status: Int)
    /// 回来的东西解析不了。
    case malformed
    case cancelled
    /// 联网同意此刻不是「同意」：这一次一个字节都没发（FX-A · R1-1 / R3-01；`RelayTransport` 每次发之前现读同意）。
    /// 落点不是「连不上」：会话编排照实说「联网关掉了，没有再往外发」，不给「再试一次」。
    case consentWithdrawn

    // 第三轮 RS2（RULINGS F9-50 / 51 / 53）：订阅那三档各有一句专门的话，都不给「再试一次」（落点在 `KeeperConversationCopy.subscriptionLine`）。

    /// 转发服务（问过苹果）说这笔订阅没通过验证（凭据没过 / 到期 / 已撤销 / 沙盒被拒，协议 §9 的四个码），**而本机刷新之后仍认为订着**。
    /// 本机刷新之后也认为没订着的不走这一档：`RelayTransport` 报 `consentWithdrawn`，会话编排照「订阅停了」那一套落。
    case subscriptionRejected
    /// 同一笔订阅最近一天里已经在 `limit` 台设备上用过（`subscription_device_limit`；服务器按一天算，F9-52）。
    /// `limit` = 回包的 `error.limit`；没给 / 不是 1–100 的整数 = nil（那句话按 3 台印）。
    case subscriptionDeviceLimit(limit: Int?)
    /// 这笔订阅这一期（跟续费日走）的额度用完了（`subscription_period_quota_exceeded`）。
    /// `resetsAt` = 回包的 `error.resets_at`（下一次续费日）；没给 / 格式不对 = nil（那句话只说前半句）。
    case subscriptionPeriodQuotaExceeded(resetsAt: Date?)

    /// 下一版 · 中国内地：服务器换票说的这一区（`to`）与用户同意时那张卡写的一区对不上。**这一次一句话都没发**——只换了票，
    /// 换票只带设备签名和订阅凭据（没有用户说的话）。落点不是「连不上」：会话编排回到「没问过」、摆一张写着新一区的同意卡，
    /// 押着这一句，答了「好」就在同一轮上接着办（`KeeperConversation.landRegionChanged`）。不给「再试一次」。
    case consentRegionChanged(to: KeeperRegion)
}

/// 把一次请求送到转发服务再拿回回复。实现必须可以从任何隔离域调用。
protocol AssistantTransport: Sendable {
    func send(_ request: AssistantCloudRequest) async throws -> AssistantCloudResponse
}

/// 单测用：按脚本回放。每次 `send` 取脚本的下一步；请求都记下来给断言看。
final class ScriptedAssistantTransport: AssistantTransport, @unchecked Sendable {

    enum Step: Sendable {
        case reply(AssistantCloudResponse)
        case fail(AssistantTransportError)
    }

    private let lock = NSLock()
    private var steps: [Step]
    private var recorded: [AssistantCloudRequest] = []

    init(_ steps: [Step] = []) {
        self.steps = steps
    }

    /// 再排几步。
    func enqueue(_ more: Step...) {
        lock.lock(); defer { lock.unlock() }
        steps.append(contentsOf: more)
    }

    /// 到目前为止收到的请求，按先后。
    var requests: [AssistantCloudRequest] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    func send(_ request: AssistantCloudRequest) async throws -> AssistantCloudResponse {
        let step: Step? = {
            lock.lock(); defer { lock.unlock() }
            recorded.append(request)
            return steps.isEmpty ? nil : steps.removeFirst()
        }()
        switch step {
        case .reply(let response)?: return response
        case .fail(let error)?: throw error
        case nil: throw AssistantTransportError.malformed   // 脚本用完了还在发：测试写漏了一步
        }
    }

    // MARK: 造回复的小工具

    /// 一句话就答完。
    static func text(_ text: String, usage: AssistantUsage = AssistantUsage()) -> Step {
        .reply(AssistantCloudResponse(content: [["type": "text", "text": .string(text)]], stopReason: .endTurn, usage: usage))
    }

    /// 调几个工具（同一条 assistant 消息里并行）。
    static func toolUse(_ calls: [(id: String, name: String, input: AssistantJSON)], usage: AssistantUsage = AssistantUsage()) -> Step {
        .reply(AssistantCloudResponse(content: calls.map { ["type": "tool_use", "id": .string($0.id), "name": .string($0.name), "input": $0.input] },
                                      stopReason: .toolUse, usage: usage))
    }
}

/// 还没接转发服务时的占位：一律 `notConfigured`。
struct UnconfiguredAssistantTransport: AssistantTransport {
    func send(_ request: AssistantCloudRequest) async throws -> AssistantCloudResponse {
        throw AssistantTransportError.notConfigured
    }
}
