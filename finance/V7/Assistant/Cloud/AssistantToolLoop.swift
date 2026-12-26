//
//  AssistantToolLoop.swift
//  finance · v7 AI 接口批 · 带工具的那条路（单元 F4；契约 docs/v7/ai/AI-CONTRACTS.md §2.16；规格 §6、§7.4–7.7、§9 第 7 步）
//
//  一句话 → 若干轮「模型 → 工具 → 模型」→ 掌柜的一句。工具由 `AssistantToolRegistry.call` 执行（卡在工具里就摆出去了），
//  这里只管循环本身。规矩（F4 的单测 `AIF4ToolLoopTests` 逐条守，全部用 `ScriptedAssistantTransport`）：
//
//  · 提示词的摆法（规格 §7.4）：`tools` = `AssistantToolCatalog.definitions` 原样；`system` = 静态规则一块、末尾打缓存断点；
//    会变的东西（上下文头、这句话、工具结果）全在 `messages` 里。前缀对所有用户逐字节相同。
//  · 历史只追加（relay/PROTOCOL.md §8.4）：模型回来的 `content` 整个数组原样作为 assistant 消息放回去（`thinking` /
//    `compaction` 块一个字节不动，压缩之后也不裁）；同一条 assistant 消息里的几个 `tool_use`，结果放在**一条** user
//    消息里回全；工具出错回 `is_error: true`，不丢。这一轮没办完时只丢掉没人回的那条尾巴（见 `AssistantSegment` 文件头）。
//  · 每句话的 user 消息 = [上一轮留下的 `tool_result`] + 上下文头（一行 JSON）+ 还没送到的预览事件（各一行）+ 用户这句话。
//  · 分段：上一次回复之后超过 5 分钟 ⇒ 新开一段（规格 §7.4）；转发服务回 `contextTooLarge` ⇒ 新开一段把这句再发一次（只一次）；
//    拒答 ⇒ 这一段作废（拒答的内容留在历史里，下一句多半还会被拒）。丢掉一段时，模型还没看到的写入结果换成事件带到新的一段。
//  · 预算：一句话最多 `maxRoundsPerTurn` 次模型调用；同一步工具返回合计超过 `maxToolResultCharsPerRound` 的换成一行 `busy`
//    （有副作用的展示 / 写入在调用**之前**按它的字符上限判，不会摆了卡再告诉模型没摆）；每次拿到回复记 `eval.addModelCall`。
//  · 同一步的几个工具按 `tool_use` 的先后**依次**执行：摆卡的顺序就是模型给的顺序。
//    第五批 W18（RULINGS H5-112「一句话提了几张草稿：一次全摆出来」）起：要等用户按的卡（草稿卡、确认小票）**一次全摆出来**，
//    不再前一张了结了才摆后一张 —— 工具里的 `wait` 先回占位（`AssistantPreviewStore.deferringWaits`），这一步摆完了几张一起等（`waitAll`），
//    几张都有了结果（按了 / 到点 / 让路 / 叫停）再把结果按原顺序一起回给模型。跳页 / 预填页面、`ask_choice`、展示类照现状排在前面的卡了结之后
//    （`presentsAlongsideCards`）。
//  · 落点（契约 §2.16 的表）：`end_turn` → `.said`；`ask_choice` 摆成了 → `.asked`（问话和贴纸就是回复，这一步的结果
//    留到下一句话再交给模型）；`refusal` → `.refused`；`max_tokens` / 认不得的停因 → `.truncated`；`pause_turn` → 原样再发；
//    传输出错 → `.offline(error)`；轮数用完 → `.exhausted`。
//  · 一次只办一句：上一句还在办（比如卡摆着等用户按），下一句排在后面，办完再接着办 —— 历史不会被两句话交叉写坏。
//
//  第四轮 W7（审查清单 B6、B12 第一条）：
//  · 回答 `ask_choice` 的那一轮没得到回应（开场那一发就断了 / 回来的卡纸了）：那个问题照旧挂着（`pendingChoice` 放回去）——
//    「再试一次」、再点一次那颗贴纸，都还是回答它，⛔ 不当成全新的一句先过规则和抽取。
//  · 同一步里几个工具依次执行：每执行一个之前都现读一次 `mayContinue`（联网被关了，后面的一个都不再执行）；
//    被叫停了（`isHalted`）的，后面的一个都不再执行，回一行「叫停了」（之后的请求由会话编排那一层的传输拒掉）。
//    （W18 起几张卡是一起摆出来的，「第一张卡摆着时关了联网、第二张不再摆」只剩卡后面排着跳页 / 展示类工具的那一种。）
//
//  第五轮新稿 R5B（UI-SPEC §3.24「172 没说到的两种」）：`ask_choice` 那一排问题过了 5 分钟、不再挂着时到点自己灰掉（`scheduleChoiceExpiry`；
//  改前要点一下才灰）；照着贴纸上的字打出来照旧算回答、那一颗打勾（`answersPendingChoice` / `markAnswered`，没改）。
//

import Foundation
import SwiftData

/// 一句话走完工具那条路之后的落点。会话编排（F5）按契约 §2.16 的表把它换成会话流里的东西。
enum AssistantLoopOutcome: Hashable, Sendable {
    /// 掌柜的一句（最终答句，已去掉首尾空白）。⚠️ 可能是空串：这一轮摆了卡、模型没再写字 —— 那就不设 `turn.say`。
    case said(String)
    /// 调了 `ask_choice`：问话和贴纸已经摆出去了，这一轮没有答句。
    case asked
    /// 连不上 / 额度用完 / 没配置 …（会话流里摆「现在连不上」+「再试一次」；额度用完不给「再试一次」）。
    case offline(AssistantTransportError)
    /// 安全分类器拒答。
    case refused
    /// 撞了单次回答的上限，或者回来的东西不能当答案用（空回复、认不得的停因）。
    case truncated
    /// 轮数用完还没答完。
    case exhausted
    /// 联网同意在这一句办到一半时不再是「同意」（FX-A · R1-1 / R3-01）：就地停下，没有再发请求；这一段整个作废、什么都不带到下一段。
    case withdrawn
}

@MainActor
final class AssistantToolLoop {

    let transport: any AssistantTransport
    let registry: AssistantToolRegistry
    /// 判断「5 分钟没接话」用的钟。默认 `StreetClock.now`；单测注入。
    var clock: () -> Date = { StreetClock.now() }
    /// 还许不许往外发（FX-A · R1-1 / R3-01）：每一次 `transport.send` 之前、每一次拿到回复要执行工具之前现读；
    /// false ⇒ 这一句就地停下（`.withdrawn`）。会话编排接成「联网同意此刻是不是同意」。默认总是许（单测 / 无界面入口）。
    var mayContinue: () -> Bool = { true }
    /// 这一句被从外面叫停了（第四轮 W7 · B7；会话编排接成「它那一层的传输记下了叫停」）：同一步里还没执行的工具不再执行，
    /// 各回一行「叫停了」。默认没叫停。
    var isHalted: () -> Bool = { false }
    /// 上下文头里「引擎挂着、还没付的草稿卡」那一格（第四轮 W7b；会话编排接上，nil / 回 nil = 不出这一格）。
    var engineDraft: ((AssistantToolContext) -> AssistantJSON?)?
    /// 上下文头里 App 自己的订阅那两格（第四轮 W15 · RULINGS H4-105；会话编排接成 App 里那一份订阅快照，nil / 回 nil = 不出）。
    /// ⛔ 拼头的函数自己不去问 StoreKit：快照由这里给（单测注入假的）。
    var subscription: (() -> SubscriptionSnapshot?)?
    /// 正在执行的这一步（模型一次回来的那几个工具）；不在执行工具 = nil。卡停着等用户按时会话编排读它。
    private(set) var currentStep: AssistantToolStep?

    /// 现在这一段。
    private(set) var segment = AssistantSegment()
    /// 这一段的 `conversation_id`（relay/PROTOCOL.md §8.1）。
    var conversationID: String { segment.id }
    /// 有一句正在办。
    private(set) var isRunning = false
    /// 正在执行的那个工具（会话编排在预览存储的 `onWait` 里读它：新摆出来的那张卡是哪个接口的，FX-A · R1-13）。
    private(set) var currentCall: AssistantToolName?

    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var resetRequested = false
    private var withdrawRequested = false
    /// 转发服务以 4xx 拒收过这一段的请求（R3-04）：下一句 / 「再试一次」开头先换一段（同一份历史再发一次结果一样）。
    private var segmentRejected = false

    /// `ask_choice` 摆成之后在等的那个回答（FX-A · R3-03）：它的 `tool_result` 在 `segment.carry` 里挂着。
    /// 第四轮 W7（稿图 172）：不再挂着（换了一个问题、清掉、整段作废）⇒ 它那一排贴纸灰掉（答过了的另由 `markAnswered` 打勾）。
    private(set) var pendingChoice: PendingChoice? {
        didSet {
            guard let old = oldValue, old.toolUseID != pendingChoice?.toolUseID else { return }
            choicePicks[old.toolUseID]?.markPast()
        }
    }
    /// 每个 `ask_choice` 摆出来的那一排贴纸（按 tool_use id；W7 · 稿图 172）。
    private var choicePicks: [String: KeeperPicksModel] = [:]
    /// 上一句没办完（连不上）、而模型已经看到过这句话：「再试一次」接着发尾巴上的 `tool_result`，不把这句话再说一遍（FX-A · R3-07）。
    private var resumableUtterance: String?
    /// 联网撤回之前就有的预览：它们之后了结的事件不再交给模型（换了同意之后那是另一段对话；FX-A · R1-1）。
    private var ignoredPreviewIDs: Set<String> = []
    /// App 收掉的预览（被新的一张顶替 / 用户说了算了）：它们的 `preview_resolved` 事件多带一格 `withdrawn`（FX-A · R1-13）。
    private var withdrawnReasons: [String: String] = [:]
    /// 新摆出来的那张预览顶掉了哪几张：工具结果多带一格 `replaced`（FX-A · R1-13）。
    private var replacedBy: [String: [String]] = [:]

    /// `ask_choice` 等的那个回答。
    struct PendingChoice: Hashable {
        let toolUseID: String
        /// 贴纸上的字（与会话流里那排贴纸同一串，`ST.straightQuotes` 过）。
        let options: [String]

        func matches(_ said: String) -> Bool { options.contains(said) }
    }

    init(transport: any AssistantTransport, registry: AssistantToolRegistry) {
        self.transport = transport
        self.registry = registry
    }

    /// 办一句话。`ctx.turn` 是这一轮（工具往里摆卡）；答句由调用方放进 `turn.say`。
    func run(_ utterance: String, ctx: AssistantToolContext) async -> AssistantLoopOutcome {
        await acquire()
        defer { release() }
        return await runTurn(utterance, ctx: ctx, resume: false)
    }

    /// 「再试一次」（FX-A · R3-07）：上一句停在一条没人回的 `tool_result` 上、模型已经看到过这句话 ⇒ 只把尾巴上的结果（+ 事件）发回去续上，
    /// ⛔ 不把这句话接在已经办成的结果后面再说一遍（模型会当成第二个请求再提一次）。接不上（换过段、不是这句、没有尾巴）⇒ nil。
    func resume(_ utterance: String, ctx: AssistantToolContext) async -> AssistantLoopOutcome? {
        await acquire()
        defer { release() }
        guard canResume(utterance) else { return nil }
        return await runTurn(utterance, ctx: ctx, resume: true)
    }

    /// 这一句能不能原地续上（见 `resume`）。
    func canResume(_ utterance: String) -> Bool {
        resumableUtterance == utterance && !segmentRejected && !segment.carry.isEmpty && !segment.isIdle(at: clock())
    }

    /// 这句话是不是在回答还挂着的 `ask_choice`（点了那排贴纸里的一颗）：是 ⇒ 会话编排把它直接交给这里，不先过掌柜引擎（FX-A · R3-03）。
    func answersPendingChoice(_ said: String) -> Bool {
        guard let choice = pendingChoice, choice.matches(said), choiceIsOpen(choice.toolUseID) else { return false }
        return true
    }

    /// 这个 `ask_choice` 还能答吗：还挂着、这一段没闲过 5 分钟、它的结果还在 `carry` 里。贴纸点之前现问这一句（W7 · 稿图 172）。
    func choiceIsOpen(_ toolUseID: String) -> Bool {
        guard pendingChoice?.toolUseID == toolUseID, !segment.isIdle(at: clock()) else { return false }
        return segment.carry.contains { $0["tool_use_id"]?.stringValue == toolUseID }
    }

    /// 用户说了一句不是在回答挂着的那个问题的话（换了话题，W7 · 稿图 172）：那一排贴纸灰掉。
    /// 问题本身照旧挂到下一次交给这里（那时那条结果补 `answered: false`，R3-03）；所以照着打那颗贴纸上的字，在那之前照样算回答。
    func noteSaid(_ said: String) {
        guard let choice = pendingChoice, !choice.matches(said) else { return }
        choicePicks[choice.toolUseID]?.markPast()
    }

    /// 新开一段（换了账本之后、同意从「不」改成「好」）。正在办的那一句办完再换。
    func resetSegment() {
        if isRunning { resetRequested = true } else { startNewSegment() }
    }

    /// 联网同意撤回了（FX-A · R1-1）：这一段整个作废，⛔ 什么都不带到下一段（历史、尾巴上的结果、没送到的事件、还摆着的卡都不带）；
    /// 撤回之前就有的预览，之后了结的事件也不再交给模型。正在办的那一句：它自己在下一次发请求之前就会停（`mayContinue`），办完再清。
    func withdraw() {
        if isRunning { withdrawRequested = true } else { dropForWithdrawal() }
    }

    /// 会话编排收掉了几张预览（FX-A · R1-13）：`reason` 进事件的 `withdrawn` 格；`by` = 顶替它们的那张新预览（工具结果里点名）。
    func noteRetired(_ ids: [String], reason: String, by newID: String? = nil) {
        guard !ids.isEmpty else { return }
        for id in ids { withdrawnReasons[id] = reason }
        if let newID { replacedBy[newID, default: []] += ids }
    }

    /// 这一段里同一个接口摆过的预览 id（会话编排判「同类的新提议顶掉旧卡」用）。
    func segmentPreviewIDs(tool: AssistantToolName) -> [String] {
        (segment.carriedPending + segment.previews).filter { $0.tool == tool.rawValue }.map(\.id)
    }

    // MARK: - 一次只办一句

    private func acquire() async {
        if isRunning {
            await withCheckedContinuation { waiters.append($0) }   // 轮到时 isRunning 原样交接，仍为 true
            return
        }
        isRunning = true
    }

    private func release() {
        if withdrawRequested {
            withdrawRequested = false
            resetRequested = false
            dropForWithdrawal()
        } else if resetRequested {
            resetRequested = false
            startNewSegment()
        }
        if waiters.isEmpty { isRunning = false } else { waiters.removeFirst().resume() }
    }

    /// 换一段：旧段里模型还没看到的写入结果、没送到的事件、还摆着的卡交给新段。
    private func startNewSegment() {
        let carried = segment.eventsToCarryOver()
        let pending = segment.pendingToCarryOver()
        segment = AssistantSegment()
        segment.undeliveredEvents = carried
        segment.carriedPending = pending
        pendingChoice = nil
        resumableUtterance = nil
        segmentRejected = false
    }

    /// 联网撤回：整段作废，一样都不带。
    private func dropForWithdrawal() {
        ignoredPreviewIDs.formUnion(segment.previewIDs)
        segment = AssistantSegment()
        pendingChoice = nil
        resumableUtterance = nil
        segmentRejected = false
    }

    // MARK: - 一句话

    /// 这一轮走到哪儿了。`inFlight` = 这一轮发出去、还没进历史的消息，第一条永远是开场的 user 消息（续上的那一轮是尾巴上的结果）。
    private struct Turn {
        let header: String
        let utterance: String
        /// 开场消息里带的预览事件。
        var events: [AssistantJSON]
        var inFlight: [AssistantJSON] = []
        /// 这一轮交给模型的 `tool_result`（含开场时带上的上一轮结果）：一段被丢掉时从这里挑写入结果换成事件。
        var results: [AssistantJSON] = []
        var rounds = 0
        var restarted = false
        /// 这一轮是「再试一次」续上的（模型已经看到过这句话）。
        var resumed = false
        /// 这一轮有没有摆出过东西（展示 / 写入预览成功）：没摆东西又没写字 = 卡纸。
        var presented = false
        /// 这句话在回答挂着的那个 `ask_choice`（点了它的贴纸）：这一轮要是没得到回应，问题照旧挂着（W7 · B6）。
        var answering: PendingChoice?
        /// 最近一步里被拒的那个 `ask_choice` 的问句（选项太长 / 不合规；第五批 W18 总控追加）。下一步没再出现被拒的 ask_choice 就清掉。
        var rejectedAsk: String?

        func opening(carry: [AssistantJSON]) -> AssistantJSON {
            AssistantSegment.userMessage(carry
                                         + [AssistantSegment.textBlock(header)]
                                         + events.map { AssistantSegment.textBlock($0.rendered()) }
                                         + [AssistantSegment.textBlock(utterance)])
        }

        /// 续上的那一条：尾巴上的 `tool_result` 打头（上游要求它们排最前），后面是这期间了结的事件；⛔ 不再带这句话。
        func continuation(carry: [AssistantJSON]) -> AssistantJSON {
            AssistantSegment.userMessage(carry + events.map { AssistantSegment.textBlock($0.rendered()) })
        }
    }

    /// 开场要带的事件：上一段交过来的、预览存储里上次之后才了结的（撤回之前的不带；App 收掉的多带 `withdrawn`），
    /// 再加上一段交过来、现在还摆着的卡（`preview_pending`）。
    private func openingEvents(_ previews: AssistantPreviewStore) -> [AssistantJSON] {
        let drained = previews.drainEvents().compactMap { event -> AssistantJSON? in
            guard let id = event["preview_id"]?.stringValue else { return event }
            if ignoredPreviewIDs.contains(id) { return nil }
            guard let reason = withdrawnReasons[id], var object = event.objectValue else { return event }
            object["withdrawn"] = .string(reason)
            return .object(object)
        }
        let pending = segment.carriedPending.filter { previews.outcome($0.id) == nil }.map(\.pendingEvent)
        segment.carriedPending = []
        let out = segment.undeliveredEvents + drained + pending
        segment.undeliveredEvents = []
        return out
    }

    private func runTurn(_ utterance: String, ctx: AssistantToolContext, resume: Bool) async -> AssistantLoopOutcome {
        guard let system = AssistantPrompt.system, let tools = AssistantToolCatalog.definitions else {
            return .offline(.notConfigured)
        }
        if segment.isIdle(at: clock()) || segmentRejected { startNewSegment() }
        resumableUtterance = nil

        var turn = Turn(header: AssistantContextHeader.make(ctx: ctx, engineDraft: engineDraft?(ctx),
                                                                 subscription: subscription?()).rendered(),
                        utterance: utterance, events: [])
        if resume {
            turn.events = openingEvents(ctx.services.previews)
            turn.resumed = true
            turn.results = segment.carry
            turn.inFlight = [turn.continuation(carry: segment.carry)]
        } else {
            // 挂着的 `ask_choice` 没被这句话回答（用户另说了一句）：那条结果照实补一格，模型才不会把这句当成对那个问题的回答（R3-03）。
            if let choice = pendingChoice, !choice.matches(utterance) {
                segment.carry = segment.carry.map { block in
                    block["tool_use_id"]?.stringValue == choice.toolUseID ? AssistantSegment.unansweredChoice(block) : block
                }
            } else if let choice = pendingChoice {
                turn.answering = choice                     // 回答它（W7 · B6：没得到回应就放回去，见 `endUnfinished`）
            }
            turn.events = openingEvents(ctx.services.previews)
            turn.results = segment.carry
            turn.inFlight = [turn.opening(carry: segment.carry)]
        }
        pendingChoice = nil
        segment.carry = []

        while true {
            if Task.isCancelled { return endUnfinished(turn, .offline(.cancelled)) }
            guard turn.rounds < AssistantLimits.maxRoundsPerTurn else {
                // 第五批 W18（总控追加）：次数用完、而最后一步是 `ask_choice` 被拒（多半是选项太长、模型连着改都没改进去），这一轮又什么都没摆出来
                // ⇒ 不落通用的「卡纸了」，把它的问句当掌柜普通的一句话问出去（不带贴纸，用户打字回答；那条被拒的结果照旧留在尾巴上，下一句带给模型）。
                let outcome = endUnfinished(turn, .exhausted)
                if let question = turn.rejectedAsk, !turn.presented { return .said(question) }
                return outcome
            }
            // 联网同意闸（R1-1 / R3-01）：每一发之前现读 —— 撤回可能发生在卡摆着的那几分钟里、或者上一个工具执行的时候。
            guard mayContinue() else { return endWithdrawn() }

            // `conversation_id`：一段对话一个（`segment.id`），新开一段就换（relay/PROTOCOL.md §8.1；总控 11-11 接线）。
            let request = AssistantCloudRequest(route: .tools, system: system, tools: tools, messages: segment.messages + turn.inFlight,
                                                conversationId: segment.id)
            let response: AssistantCloudResponse
            do {
                response = try await transport.send(request)
            } catch let error as AssistantTransportError {
                if error == .consentWithdrawn { return endWithdrawn() }
                if error == .contextTooLarge, !turn.restarted {
                    restartInNewSegment(&turn, previews: ctx.services.previews)
                    continue
                }
                let outcome = endUnfinished(turn, .offline(error))
                if case .server(let status) = error, (400..<500).contains(status) {
                    // 转发服务说「这份请求我不收」（field_not_allowed / block_not_allowed / invalid_request …，R3-04）：
                    // 同一份历史再发一次结果一样 ⇒ 与 `upstream_invalid_request` 同档，这一段不再用：下一句 / 「再试一次」开头先换一段
                    // （办成的写入换成事件、还摆着的卡换成 `preview_pending` 带过去），新的 `conversation_id`。
                    segmentRejected = true
                    resumableUtterance = nil
                }
                return outcome
            } catch {
                return endUnfinished(turn, .offline(Task.isCancelled ? .cancelled : .malformed))
            }
            turn.rounds += 1
            ctx.services.eval.addModelCall(response.usage)
            segment.lastResponseAt = clock()
            // 回复是在撤回之后才到的：⛔ 不再照它执行任何工具（不摆卡、不读账），就地停下。
            guard mayContinue() else { return endWithdrawn() }

            switch response.stopReason {
            case .refusal:
                return endRefused(turn)
            case .maxTokens, .other:
                // 半句话 / 半截的 tool_use：不进历史、不执行（规格 §7.6：记成一次失败去查，不靠它压长度）。
                return endUnfinished(turn, .truncated)
            case .pauseTurn:
                guard !response.content.isEmpty else { return endUnfinished(turn, .truncated) }
                turn.inFlight.append(AssistantSegment.assistantMessage(response.content))
                markAnswered(turn)
                continue
            case .toolUse, .endTurn, .stopSequence:
                break
            }

            let uses = response.toolUses
            if uses.isEmpty {
                // 空的 content 不能进历史（上游拒收空的 assistant 消息）。
                guard !response.content.isEmpty else { return endUnfinished(turn, .truncated) }
                turn.inFlight.append(AssistantSegment.assistantMessage(response.content))
                segment.append(turn.inFlight)
                markAnswered(turn)
                let text = response.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty && !turn.presented { return .truncated }
                return .said(text)
            }

            // 模型对这个回答有了回应（接着调工具）：这时就打勾 —— 工具可能摆一张卡停着等你按，勾不等这一句办完（W7 · 稿图 172）。
            markAnswered(turn)
            let blocks: [AssistantJSON]
            let asked: PendingChoice?
            switch await execute(uses, ctx: ctx, turn: &turn) {
            case .overBudget:
                // 一步的结果连 `busy` 那几行一起也放不进上限（几百个并行调用）：这一步不执行、不进历史，按卡纸落（L4）。
                return endUnfinished(turn, .truncated)
            case .withdrawn:
                // 这一步执行到一半联网被撤回了（W7 · B12 第一条）：后面的工具一个都没执行，就地停（这一段整个作废，同上面那两处）。
                return endWithdrawn()
            case .done(let results, let choice):
                blocks = results
                asked = choice
            }
            turn.inFlight.append(AssistantSegment.assistantMessage(response.content))
            turn.inFlight.append(AssistantSegment.userMessage(blocks))
            turn.results.append(contentsOf: blocks)
            if let asked {
                pendingChoice = asked
                return endUnfinished(turn, .asked)
            }
        }
    }

    /// 这一轮停在一条没人回的 user 消息上（或者 `pause_turn` 之后的 assistant 消息上）：有回应的进历史；
    /// 尾巴上的 `tool_result` 留给下一句话；开场消息都没人回 ⇒ 它带的事件还给下一句话。
    /// 连不上、而模型已经看到过这句话（这一轮有回应的部分不空，或者本来就是续上的）⇒ 记下「再试一次」可以原地续上（R3-07）。
    private func endUnfinished(_ turn: Turn, _ outcome: AssistantLoopOutcome) -> AssistantLoopOutcome {
        var answered = turn.inFlight
        if let last = answered.last, last["role"]?.stringValue == "user" {
            answered.removeLast()
            segment.carry = AssistantSegment.toolResults(in: last)
            if answered.isEmpty { segment.undeliveredEvents = turn.events + segment.undeliveredEvents }
        }
        segment.append(answered)
        if case .offline = outcome, !segment.carry.isEmpty, !answered.isEmpty || turn.resumed {
            resumableUtterance = turn.utterance
        }
        // W7 · B6：这一轮在回答挂着的 `ask_choice`，可模型没看到这一轮（开场那一发就断了 / 回来的卡纸了没进历史）——
        // 那条结果原样回到了 `carry`，问题照旧挂着：「再试一次」/ 照着贴纸上的字再说一遍都还是回答它，不当成全新的一句
        // （贴纸本身点过就灰了、点不动，稿图 172；这里放回问题不会让它变回能点）。
        if pendingChoice == nil, let choice = turn.answering,
           segment.carry.contains(where: { $0["tool_use_id"]?.stringValue == choice.toolUseID }) {
            pendingChoice = choice
        }
        return outcome
    }

    /// 拒答：这一段作废；这一轮带去的事件和已经办成的写入结果、还摆着的卡交给下一段。
    private func endRefused(_ turn: Turn) -> AssistantLoopOutcome {
        let carried = turn.events + AssistantSegment.previewEvents(fromToolResults: turn.results)
        let pending = segment.pendingToCarryOver()
        segment = AssistantSegment()
        segment.undeliveredEvents = carried
        segment.carriedPending = pending
        return .refused
    }

    /// 联网撤回（R1-1 / R3-01）：就地停下，这一段整个作废（见 `withdraw`）。
    private func endWithdrawn() -> AssistantLoopOutcome {
        dropForWithdrawal()
        return .withdrawn
    }

    /// 转发服务说这段太长（`context_too_large` / 请求体超限）：新开一段，把这句话连同这一轮已经办成的写入结果、还摆着的卡重新发一次。
    private func restartInNewSegment(_ turn: inout Turn, previews: AssistantPreviewStore) {
        var events = turn.events + AssistantSegment.previewEvents(fromToolResults: turn.results)
        events += segment.pendingToCarryOver().filter { previews.outcome($0.id) == nil }.map(\.pendingEvent)
        segment = AssistantSegment()
        turn.events = events
        turn.results = []
        turn.inFlight = [turn.opening(carry: [])]
        turn.restarted = true
        turn.resumed = false
    }

    // MARK: - 一步里的几个工具

    /// 有副作用（在会话流里摆东西 / 跳页面 / 摆预览）的几类：调了就不能当没调。
    private static func hasEffect(_ name: AssistantToolName) -> Bool {
        switch name.kind {
        case .present, .preview, .undo: return true
        case .read, .help: return false
        }
    }

    static func overBudgetError(_ lang: String) -> AssistantToolError {
        AssistantToolError(.busy, L("这一步要返回的东西太多，这一项没放进来；分开来问。",
                                    "Too much came back in this step, so this one was left out; ask for it separately.", lang))
    }

    /// 放不下那一句说明时的最短写法（一步里并行调用多到连每个都写一句 `busy` 都超上限时用；L4）。
    static let bareBusy: AssistantJSON = ["error": "busy"]

    /// 这一句被叫停之后，同一步里还没执行的那几个工具回的那一行（W7 · B7；只给模型看，「再试一次」续上时模型据此重提）。
    static func haltedError(_ lang: String) -> AssistantToolError {
        AssistantToolError(.busy, L("这一句被叫停了，这一项没办。", "This turn was stopped, so this one wasn't done.", lang))
    }

    /// 一步执行完的结果。
    private enum StepOutcome {
        /// 结果块按原顺序回全；`asked` = `ask_choice` 摆成了的话它在等的回答。
        case done(blocks: [AssistantJSON], asked: PendingChoice?)
        /// 连 `busy` 那几行都放不进上限：这一步不执行（L4）。
        case overBudget
        /// 执行到一半联网被撤回（W7 · B12 第一条）：后面的一个都没执行。
        case withdrawn
    }

    /// 依次执行一步里的全部 `tool_use`，结果按原顺序回全（一个都不丢）。
    /// 合计上限（`maxToolResultCharsPerRound`）是硬的（L4）：换成 `busy` 的那几行也算在里面 —— 每放进一个结果之前，
    /// 先给后面还没执行的每一个各留出一行 `busy` 的位置；连 `busy` 都放不下全部 ⇒ `.overBudget`（这一步不执行）。
    /// 每执行一个之前现读一次联网的闸（W7 · B12 第一条：第一张卡摆着等用户按的时候用户关了联网，不再摆第二张）和叫停的记号（W7 · B7）。
    private func execute(_ uses: [(id: String, name: String, input: AssistantJSON)], ctx sentenceCtx: AssistantToolContext,
                         turn: inout Turn) async -> StepOutcome {
        // 这一步（模型一次回来的那几个工具）共用的一张草稿纸（第四轮 W7b；W5 留的那一条：同一步里并行两次 help_search 不重复同一节）。
        var ctx = sentenceCtx
        let step = AssistantToolStep()
        ctx.step = step
        currentStep = step                                       // 会话编排判「同一步里并排的几张草稿」用（`retireSuperseded`）
        defer { currentStep = nil }
        let cap = AssistantLimits.maxToolResultCharsPerRound
        let fullBusy = AssistantToolResult.failed(Self.overBudgetError(ctx.lang))
        let busyResult: AssistantToolResult
        if uses.count * fullBusy.json.renderedCount <= cap {
            busyResult = fullBusy
        } else if uses.count * Self.bareBusy.renderedCount <= cap {
            busyResult = .failed(AssistantToolError(.busy, ""))
        } else {
            return .overBudget
        }
        let busyChars = busyResult.json.renderedCount
        let haltedFull = AssistantToolResult.failed(Self.haltedError(ctx.lang))
        let haltedResult = haltedFull.json.renderedCount <= busyChars ? haltedFull : busyResult   // 不比 busy 长：上限照样守得住
        var used = 0
        var asked: PendingChoice?
        var results: [AssistantToolResult] = []
        var parked: [ParkedCard] = []
        // 第六轮 R6C：同一批一起摆、一起等的卡共用一个记号（视图据此在这一批最后一张底下只印一句，不按「挨着的卡」凑组）。
        // 一批 = 从上一次 `settleParked`（前面的卡等完了）到下一次；等完之后再摆的是新的一批，换一个新的。
        var stepID = UUID()
        turn.rejectedAsk = nil
        for (index, use) in uses.enumerated() {
            let name = AssistantToolName(rawValue: use.name)
            // W18：前面摆着、还在等用户按的卡，遇到会跳页 / 往会话流里摆别的东西的工具 ⇒ 先把前面的等完再执行它（照现状：
            // 跳页那几种一次只开一页，卡摆着时不把人带走；`ask_choice` / 展示类照旧排在卡了结之后）。
            if !parked.isEmpty, !Self.presentsAlongsideCards(name, input: use.input) {
                await settleParked(&parked, results: &results, used: &used, ctx: ctx)
                stepID = UUID()                                  // R6C：前面那一批了结了，后面再摆的是新的一批
            }
            guard mayContinue() else { return .withdrawn }
            let reserve = (uses.count - index - 1) * busyChars        // 后面每一个都可能只剩一行 busy
            let room = cap - used - reserve
            let effect = name.map(Self.hasEffect) ?? false
            var result: AssistantToolResult
            if isHalted() {
                result = haltedResult                                // 叫停了：不再执行（不再摆卡、不再读账）
            } else if let name, effect, name.maxResultChars > room {
                result = busyResult                                  // 摆之前就判：不摆，免得卡在屏上、模型却以为没摆
            } else if !effect, room <= busyChars {
                result = busyResult
            } else {
                currentCall = name
                // W18（RULINGS H5-112）：这个工具里摆出来、要等用户按的卡先不等 —— 占位回来，接着摆这一步的下一张。
                let deferred = AssistantPreviewStore.DeferredWaits()
                ctx.services.previews.deferringWaits = deferred
                result = await registry.call(name: use.name, input: use.input, ctx: ctx)
                ctx.services.previews.deferringWaits = nil
                currentCall = nil
                if let id = deferred.ids.first, deferred.ids.count == 1, let name, case .ok(let value) = result,
                   value["preview_id"]?.stringValue == id {
                    // 卡摆出来了、等用户按：先记 `awaiting_user` 占位，预算按这个接口的上限先扣住（了结后的真结果不会超过它，超了照旧压短）。
                    parked.append(ParkedCard(index: index, previewID: id, reserved: name.maxResultChars, placeholder: value,
                                             tool: name, input: use.input))
                    ctx.services.previews.markStep(id, stepID)   // R6C：停进这一批的这一刻打记号（卡此刻已在会话流里）
                    used += name.maxResultChars
                    turn.presented = true
                    recordPreview(result, tool: use.name, input: use.input)
                    results.append(result)
                    continue
                }
                if !deferred.ids.isEmpty {
                    // R6C：一个工具里摆了两张以上，这几张是同一步里一起摆、一起等的 ⇒ 先给它们打同一个新记号再等（不并进上面那一批）。
                    if deferred.ids.count >= 2 {
                        let group = UUID()
                        for id in deferred.ids { ctx.services.previews.markStep(id, group) }
                    }
                    // 认不出是哪张卡的占位（一个工具里等了两张、或者没把它原样交回来）：就地等完，结果照这个工具自己交回来的。
                    _ = await ctx.services.previews.waitAll(deferred.ids)
                }
                result = annotateReplaced(result)
                if result.json.renderedCount > room {
                    // 读取：换成一行 busy。有副作用的（卡已经摆了，不能说没摆）：只留 `preview_id` / `status` / `shown` 这几格。
                    result = effect ? Self.compacted(result, room: room) : busyResult
                }
            }
            used += result.json.renderedCount
            if effect, !result.isError { turn.presented = true }
            recordPreview(result, tool: use.name, input: use.input)
            if name == .askChoice, result.isError,
               let question = use.input["question"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               !question.isEmpty, question.count <= AskChoiceTool.maxQuestion {
                turn.rejectedAsk = ST.straightQuotes(question)
            }
            if name == .askChoice, !result.isError {
                let options = (use.input["options"]?.arrayValue ?? []).compactMap { $0.stringValue }
                    .map { ST.straightQuotes($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
                asked = PendingChoice(toolUseID: use.id, options: options)
                linkPicks(use.id, ctx: ctx)
            }
            results.append(result)
        }
        // 这一步摆出来的卡一起等：几张都有了结果（按了 / 到点 / 让路 / 叫停）再把结果一起回给模型（W18）。
        if !parked.isEmpty {
            await settleParked(&parked, results: &results, used: &used, ctx: ctx)
        }
        let blocks = zip(uses, results).map { use, result in AssistantSegment.toolResultBlock(id: use.id, result: result) }
        return .done(blocks: blocks, asked: asked)
    }

    /// 一步里摆出来、还在等用户按的一张卡（W18）。
    private struct ParkedCard {
        /// 是这一步的第几个工具（结果放回原位）。
        let index: Int
        let previewID: String
        /// 预算里先扣住的字符数（这个接口的上限）。
        let reserved: Int
        /// 工具交回来的占位（`preview_id` + `status: awaiting_user`，接口自己多给的格照留）。
        let placeholder: AssistantJSON
        /// 哪个接口、模型给的入参（真结果出来之后接口还要补的格：`propose_receipt` 的 `shop_changed`，W18 跟进二）。
        let tool: AssistantToolName
        let input: AssistantJSON
    }

    /// 占位换成真结果之后，接口自己还要补的格（只在这里一处）：`propose_receipt` 照真结果判 `shop_changed`（按了 ⇒ 比 `receipt.shop`；
    /// 还摆着 ⇒ 比卡上那家）。W18 第一版漏了这一步：工具循环里一起等的草稿卡，按了之后的结果也没有 `shop_changed`（占位那一次还没有 `receipt`）。
    private static func finishParked(_ result: AssistantJSON, card: ParkedCard, ctx: AssistantToolContext) -> AssistantJSON {
        switch card.tool {
        case .proposeReceipt: return ProposeReceiptTool.markShopChanged(result, input: card.input, ctx: ctx)
        default: return result
        }
    }

    /// 在等用户按的卡旁边接着执行、不用先等它们了结的工具（W18）：只在会话流里摆确认小票 / 草稿卡的那几个，和读取、帮助（不摆东西）。
    /// 别的（跳页 / 预填页面的、`ask_choice`、展示类、聊天和页面两条路都有的 `propose_bill` / `shop` / `vault` / `setting` / `iou` / `warranty`）
    /// 照现状：等前面的卡了结了再执行。认不得的工具名回错误、什么都不摆，也不用等。
    /// 按动作细分只写在这里（W18 跟进）：`propose_bill` 的 `add` 带了 `income_source`（只设固定进账、这一笔先不记 —— 第四轮 W11 加的那一档，
    /// 只在聊天里摆确认小票，`AssistantWriteToolsFixedIncome`）⇒ 和卡一起摆；`propose_bill` 别的动作（带去账单页、或聊天里的打这张 / 停 / 再开）照旧排在卡后面。
    static func presentsAlongsideCards(_ name: AssistantToolName?, input: AssistantJSON) -> Bool {
        guard let name else { return true }
        switch name {
        case .proposeReceipt, .proposeReceiptEdit, .proposeBulkEdit, .proposeBudget, .proposeRule, .proposeDayClose, .proposeUndo:
            return true
        case .proposeBill:
            let action = input["action"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let source = input["income_source"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return action == "add" && !source.isEmpty
        default:
            return name.kind == .read || name.kind == .help
        }
    }

    /// 等这一步摆着的那几张卡（`waitAll`），把占位换成真结果放回原位（点名顶掉了哪几张、超了预算照旧压短），清空 `parked`。
    private func settleParked(_ parked: inout [ParkedCard], results: inout [AssistantToolResult], used: inout Int,
                              ctx: AssistantToolContext) async {
        let previews = ctx.services.previews
        let cards = parked
        parked = []
        let outcomes = await previews.waitAll(cards.map(\.previewID))
        for card in cards {
            var object = card.placeholder.objectValue ?? [:]
            let outcome = outcomes[card.previewID] ?? AssistantPreviewOutcome(.awaitingUser)
            for (key, value) in outcome.json(previewID: card.previewID).objectValue ?? [:] { object[key] = value }
            var result = annotateReplaced(.ok(Self.finishParked(.object(object), card: card, ctx: ctx)))
            if result.json.renderedCount > card.reserved { result = Self.compacted(result, room: card.reserved) }
            used += result.json.renderedCount - card.reserved
            // 占位那一次已经把这张记进了这一段（带着入参）；这里只更新它还等不等。
            recordPreview(result, tool: previews.tool(of: card.previewID)?.rawValue ?? "", input: .null)
            if card.index < results.count { results[card.index] = result }
        }
    }

    /// `ask_choice` 刚摆出来的那一排贴纸（展示出口加在这一轮最后的那一块）记下来，接上「还能不能答」（W7 · 稿图 172）；
    /// 第五轮 R5B（UI-SPEC §3.24「172 没说到的两种」第一条，设计定的）：再排一个到点的计时 —— 问题过了 5 分钟、不再挂着的那一刻，那一排自己灰掉。
    private func linkPicks(_ toolUseID: String, ctx: AssistantToolContext) {
        guard case .picks(let picks)? = ctx.turn?.blocks.last else { return }
        choicePicks[toolUseID] = picks
        picks.isAnswerable = { [weak self] in self?.choiceIsOpen(toolUseID) ?? false }
        scheduleChoiceExpiry(toolUseID, timer: ctx.services.previews.timer)
    }

    /// 问题过了 5 分钟、不再挂着时，那一排到点自己灰掉（和别的「过去了」一个样：不带勾、什么都不发）。改前要点一下才灰（这一下不发）。
    /// · 到点 = 这一段最后一次回复之后 `AssistantLimits.segmentIdle`：和 `choiceIsOpen` 同一个判据（`AssistantSegment.isIdle` 是严格大于，所以多等 1 秒）。
    /// · 计时借预览存储那一个（`AssistantPreviewStore.timer`：App 里真睡；单测、评测入口都换成了不睡的，到点由它们自己推钟、自己触发）。
    /// · 到点时那一排已经灰了（答过了 / 换了话题 / 新开了一段）⇒ 什么都不动；问题不再挂着 ⇒ 灰掉；
    ///   还挂着（早醒了：钟还没走到）⇒ 钟走过了才再等剩下的那一截，钟没走（稿图夹具钉住的钟）就不再排 —— 点一下那条路照旧兜底（`KeeperPicksModel.tap` 先问 `isAnswerable`）。
    private func scheduleChoiceExpiry(_ toolUseID: String, timer: @escaping AssistantPreviewStore.Timer) {
        guard let last = segment.lastResponseAt else { return }
        let armedAt = clock()
        let wait = last.addingTimeInterval(AssistantLimits.segmentIdle).timeIntervalSince(armedAt) + 1
        timer(max(1, wait)) { [weak self] in
            guard let self, let picks = self.choicePicks[toolUseID], !picks.isPast else { return }
            if !self.choiceIsOpen(toolUseID) {
                picks.markPast()
            } else if self.clock() > armedAt {
                self.scheduleChoiceExpiry(toolUseID, timer: timer)
            }
        }
    }

    /// 这一轮在回答那个问题，模型对它有了回应（回了话、接着调了工具、或者 `pause_turn` 交回了半截）⇒ 答到了：那一排里点的那一颗打勾（W7 · 稿图 172）。
    /// 回应被收下的那一刻就打（`runTurn` 三处），不等这一句办完；连不上 / 卡纸 / 拒答的那一发不算回应。重复调无妨。
    private func markAnswered(_ turn: Turn) {
        guard let choice = turn.answering, let picks = choicePicks[choice.toolUseID] else { return }
        let title = picks.items.first { chip in
            ST.straightQuotes(chip.title.trimmingCharacters(in: .whitespacesAndNewlines)) == turn.utterance
        }?.title ?? turn.utterance
        picks.markTook(title)
    }

    /// 摆出来的预览记进这一段（换段时还摆着的要带过去，R3-07；同类顶替要认这一段摆过哪些，R1-13）。
    private func recordPreview(_ result: AssistantToolResult, tool: String, input: AssistantJSON) {
        guard case .ok(let value) = result, let id = value["preview_id"]?.stringValue,
              let status = value["status"]?.stringValue else { return }
        let awaiting = status == AssistantPreviewStatus.awaitingUser.rawValue
        if let i = segment.previews.firstIndex(where: { $0.id == id }) {
            segment.previews[i].awaiting = awaiting
        } else {
            segment.previews.append(AssistantSegment.Preview(id: id, tool: tool, input: input, awaiting: awaiting))
        }
    }

    /// 这张新预览顶掉了旧卡：结果里点名（`"replaced": ["p_81"]`），模型就知道旧的那张不用再提、也不会再出现。
    private func annotateReplaced(_ result: AssistantToolResult) -> AssistantToolResult {
        guard case .ok(let value) = result, let id = value["preview_id"]?.stringValue,
              let old = replacedBy.removeValue(forKey: id), var object = value.objectValue else { return result }
        object["replaced"] = .array(old.map(AssistantJSON.string))
        return .ok(.object(object))
    }

    /// 有副作用的接口超了这一步剩下的预算（调之前按它的 `maxResultChars` 判过，按理不会）：卡已经摆了，不能换成 busy，
    /// 只留模型接着办必须知道的几格；还放不下就只说摆了（L4：合计上限是硬的）。
    static func compacted(_ result: AssistantToolResult, room: Int) -> AssistantToolResult {
        guard case .ok(let value) = result, let object = value.objectValue else { return result }
        let kept = AssistantJSON.object(object.filter { ["preview_id", "status", "shown", "replaced"].contains($0.key) })
        if kept.renderedCount <= room { return .ok(kept) }
        return .ok(["shown": true])
    }
}

// MARK: - 上下文头

/// 每句话带的上下文头（规格 §7.4，由 App 拼；顶替评测台的「观察」，并省掉几次读取）：
/// `{"now", "tz", "weekday", "lang", "home_cur", "yuan_cur", "billing_day", "period": [from, to], "shops": […], "screen", "last_receipt"?}`。
/// 日期、店名、屏幕状态只出现在这里，⛔ 不进 `system`（不然每个用户一份缓存、每天作废一次）。
/// `weekday` 是规格之外加的一格：「上周三」「周五那笔」这类说法要它，模型自己从日期推星期几容易错（F4-NOTES ③）。
/// 用户 11-11 晚的裁定改的两处（RULINGS F1-6 / F2-10）：
/// · 带时区名 `tz`（IANA 名，`StreetClock.calendar.timeZone`，App 算日子用的那个时区，如 `Europe/London`）；R3-09 / FX-E「不带时区名」作废。
/// · 不带 `business_day`：一天就是日历日 0:00–24:00，`now` 的日期就是今天。
/// FX-A 定的（照旧）：
/// · `period` = **此刻的日历时间落在的那一期**（R2 · M6；总控改判 (a)，FX-E 改回）：与首页 `StreetEngine.month`、`PowerEngine`、
///   `get_spending(this_period)`、`get_budget`、`get_bank`、月结单、`get_overview` 同一个时刻（12.01 01:00 记的小票算 12 月那一期）。
/// · `last_receipt` 用整本账里唯一的短 id（R2 · L6，`AssistantShortID.unique`，多数是 8 位，撞号才加长），模型拿回来指认时不会指错。
@MainActor
enum AssistantContextHeader {

    static func make(ctx: AssistantToolContext, engineDraft: AssistantJSON? = nil, subscription: SubscriptionSnapshot? = nil) -> AssistantJSON {
        make(ctx: ctx, lastReceiptID: AssistantTargets.lastWrittenReceiptID(), engineDraft: engineDraft, subscription: subscription)
    }

    /// 同上，「最近记的那张」显式给（单测）。那张已经不在库里了就不出这一格。
    /// 第四轮 W7b 加了两格（对方实测要的）：
    /// · `shops_en`：界面是中文时，`shops` 里每一家店的英文名（同一个次序；内置店是 Coffee / Grocery…，自己开的店原样）——
    ///   英文句子里说「Grocery」，模型才对得上「日用」。界面是英文时 `shops` 本来就是英文名，不出这一格。
    /// · `engine_draft`：掌柜引擎那边挂着、还没付的草稿卡（`preview_id` + 卡上那几格，键名同 `propose_receipt` 的入参）——
    ///   「这个贴税」这类话交给工具循环时，模型才知道指哪一张。没有就不出这一格。
    /// 第四轮 W15 加了 App 自己的订阅（RULINGS H4-105「上下文头里加两格：订没订、到哪天」；键名与取值见 `AssistantSubscriptionHeader`）。
    /// `subscription` = nil（拿不到快照）或不能联网的那几档 ⇒ 不出。
    /// 第五批 W19 加了 `yuan_cur`（RULINGS H5-111「元」的记忆）：没点名币种的「元」算哪一种（CNY / HKD / TWD / MOP 之一），
    /// 与没联网的引擎同一处判据 `KeeperYuanMemory.current`；每句都出，提示词第 3 条叫模型照这一格给币种。
    static func make(ctx: AssistantToolContext, lastReceiptID: UUID?, engineDraft: AssistantJSON? = nil,
                     subscription: SubscriptionSnapshot? = nil) -> AssistantJSON {
        let cal = StreetClock.calendar
        let now = ctx.now
        let period = PeriodEngine.range(containing: now)
        let lastDay = cal.date(byAdding: .day, value: -1, to: period.upperBound) ?? period.lowerBound
        let open = ShopsEngine.openShops(context: ctx.modelContext)
        let shops = open.map { ShopNaming.displayName($0, lang: ctx.lang) }
        let english = open.map { ShopNaming.displayName($0, lang: "en") }
        let shopsEn: AssistantJSON? = ctx.lang.hasPrefix("zh") && english != shops ? .array(english.map(AssistantJSON.string)) : nil
        var last: AssistantJSON?
        if let id = lastReceiptID {
            var descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            if ((try? ctx.modelContext.fetch(descriptor)) ?? []).isEmpty == false {
                last = AssistantShortID.unique([id], context: ctx.modelContext)[id].map(AssistantJSON.string)
            }
        }
        let pairs: [(String, AssistantJSON?)] = [
            ("now", .string(minuteStamp(now, cal))),
            ("tz", .string(cal.timeZone.identifier)),
            ("weekday", .string(weekdayNames[(cal.component(.weekday, from: now) + 6) % 7])),
            ("lang", .string(ctx.lang.hasPrefix("zh") ? "zh" : "en")),
            ("home_cur", .string(StreetSettings.homeCurrency)),
            ("yuan_cur", .string(KeeperYuanMemory.current(context: ctx.modelContext, home: StreetSettings.homeCurrency))),
            ("billing_day", .number(Double(StreetSettings.billingDay))),
            ("period", [.string(StreetClock.dayKey(period.lowerBound)), .string(StreetClock.dayKey(lastDay))]),
            ("shops", .array(shops.map(AssistantJSON.string))),
            ("shops_en", shopsEn),
            ("screen", .string(ctx.screen.screen)),
            ("last_receipt", last),
            ("engine_draft", engineDraft),
        ]
        return .compact(pairs + AssistantSubscriptionHeader.fields(subscription, cal))
    }

    /// `Calendar.component(.weekday)` 是 1 = 周日 … 7 = 周六；挪一位后从周日起。
    private static let weekdayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    /// 本地的分钟：`2026-11-24T09:41`。
    static func minuteStamp(_ d: Date, _ cal: Calendar) -> String {
        let p = cal.dateComponents([.year, .month, .day, .hour, .minute], from: d)
        return String(format: "%04d-%02d-%02dT%02d:%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0, p.hour ?? 0, p.minute ?? 0)
    }
}

/// 上下文头里 App 自己的订阅（第四轮 W15 · RULINGS H4-105）。**键名和取值都只写在这里**：外面的评测方量过之后可能改名，改这一处就行。
///
/// 云端模型被调到时订阅只可能是能联网的四档（`SubscriptionState.cloudEntitled`；走云端要「联网同意 + 订阅权益」两样都过）：
///
/// | 状态 | `app_sub` | 第二格 | 日子取哪个字段（与订阅规则回话、设置页那一行同一个） |
/// |---|---|---|---|
/// | `trial` | `free_trial` | `app_sub_renews` | `nextCharge.date`（没给用 `period.end`） |
/// | `active` | `active` | `app_sub_renews` | `nextCharge.date`（没给用 `period.end`） |
/// | `cancelled` | `cancelled` | `app_sub_ends` | `period.end` |
/// | `gracePeriod` | `payment_failed` | `app_sub_ends` | `graceUntil` |
///
/// 第二格的键名跟着意思走：会续的写 `renews`、到那天为止的写 `ends`。日子按 `StreetClock.calendar` 写成 `YYYY-MM-DD`（与 `period` 同口径）。
/// 别的四档、拿不到快照 ⇒ 两格都不出；日子拿不到 ⇒ 只出第一格。⛔ 提示词里不加解释（评测方量过：不加也读得对）。
enum AssistantSubscriptionHeader {

    static let stateKey = "app_sub"
    static let renewsKey = "app_sub_renews"
    static let endsKey = "app_sub_ends"

    /// 各档在 `app_sub` 里的取值；nil = 这一档不出。
    static func value(_ state: SubscriptionState) -> String? {
        switch state {
        case .trial: return "free_trial"
        case .active: return "active"
        case .cancelled: return "cancelled"
        case .gracePeriod: return "payment_failed"
        case .never, .billingRetry, .expired, .revoked: return nil
        }
    }

    /// 头里多出来的那几格（交给 `AssistantJSON.compact`，nil 的格不出）。
    static func fields(_ snapshot: SubscriptionSnapshot?, _ cal: Calendar) -> [(String, AssistantJSON?)] {
        guard let s = snapshot, let value = value(s.state) else { return [] }
        func day(_ d: Date?) -> AssistantJSON? { d.map { .string(dayKey($0, cal)) } }
        switch s.state {
        case .trial, .active:
            return [(stateKey, .string(value)), (renewsKey, day(s.nextCharge?.date ?? s.period?.end))]
        case .cancelled:
            return [(stateKey, .string(value)), (endsKey, day(s.period?.end))]
        case .gracePeriod:
            return [(stateKey, .string(value)), (endsKey, day(s.graceUntil))]
        case .never, .billingRetry, .expired, .revoked:
            return []
        }
    }

    /// 本地的那一天：`2026-12-01`（用头里同一个日历）。
    static func dayKey(_ d: Date, _ cal: Calendar) -> String {
        let p = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }
}

// MARK: - 静态规则

/// 静态规则（`Resources/AssistantRules.txt`，十条，对所有用户逐字节相同；规格 §7.4「静态规则写什么」、§7.5 答句预算）。
enum AssistantPrompt {

    static let rulesResourceName = "AssistantRules"

    /// 读不到 ⇒ nil（云端那条路按「没接上」处理）。首尾空白去掉，文件末尾有没有换行都是同一串字节。
    static let rules: String? = {
        guard let url = Bundle(for: AssistantServices.self).url(forResource: rulesResourceName, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }()

    /// `system` 块：静态规则一块，带缓存断点（工具定义排在 `system` 前面，这一个断点把两样一起缓存；规格 §7.4）。
    static var system: [AssistantJSON]? {
        guard let rules else { return nil }
        return [["type": "text", "text": .string(rules), "cache_control": ["type": "ephemeral"]]]
    }
}
