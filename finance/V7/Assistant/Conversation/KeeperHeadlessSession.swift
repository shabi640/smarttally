//
//  KeeperHeadlessSession.swift
//  finance · v7 AI 接口批 · 第四轮 W9：评测入口 —— 同一个会话里连着办几步（审查清单 F1；契约 §2.14；规格 §8.1 / §8.3）
//
//  `KeeperHeadless.run` 只办一句、一种按法；这里是给评测迁到 v7 用的多步版：一个会话（自己的会话流、服务、路由、两只引擎、工具循环）
//  里按任务的顺序办几步，每一步是下面五种之一 ——
//    · 说一句（`say`；可指定这一句直接交工具循环）/ 回答贴纸（`choose`：`ask_choice` 或掌柜追问的那排贴纸，= 点那颗贴纸）；
//    · 按某张卡的某颗钮（`press`：好 / 付款、算了、改一下（进店页改了再付）、回执卡上的撤销、「再试一次」、同意卡的两颗）；
//    · 什么都不按、让时间过去（`wait`：4 分钟 = 停在卡上的工具调用回 `awaiting_user`；4 + 10 分钟 = 没按的卡过期）；
//    · 看屏上有什么来走（`settle`，W9b：等着的卡按一颗 / 贴纸点一颗 / 文字反问回一句，最多几轮，每轮记一条）。
//  每一步之后给一条结果：这一句走了哪条路、每一次模型调用（路线、停因、用量、耗时、要调的工具）、每个工具调用的参数与返回、
//  摆出来的东西（`presented[]`，掌柜引擎那条路摆的也记）、这一步碰过的预览（最终值、卡的状态）、账本差异、错误。
//
//  走的是与掌柜条**同一套**代码：说话 = `KeeperConversation.submit`、按钮 = 卡上那几颗钮接的同一个函数
//  （`approve` / `AssistantPreviewStore.decline` / `editRoute` + `pagePaid` / `undoStub` / `retry` / `answerConsent`）。
//  ⚠️ 两处本地适配（等总控合并共享改动后换掉，见 docs/v7/ai/W9-NOTES.md「需要总控合并的共享改动」）：
//    ① 「这一句直接交工具循环」：`KeeperConversation` 没有这个口子，这里照它放手那一支（`forgetAsks` → `toolLoop.run` → 落点）自己办一遍，
//       落点只照抄了 `land` 的六种基本说法（「先说办成了什么」那几种组合句没抄）；
//    ② 放手的闸给的理由：`KeeperConversation` 不往外报，这里照 `handleCloud` 拼同样的 `Facts` 再问一次 `KeeperHandoff.route`（纯函数），
//       并拿实际发出去的请求核一遍（对不上记 `gate_mismatch`）。
//  ⚠️ 掌柜引擎那条路摆的答案卡 / 追问贴纸：`KeeperChatMapper` 不记展示日志，这里在那一步办完之后按这一轮的块补记
//     （`AssistantEvalState.recordEngineShown`）。总控在 `KeeperConversation.show` 里接上之后这里自动不再补（见 `fillEngineShown`）。
//
//  ⛔ 只在 DEBUG 构建里；不是深链、不是启动参数，没有任何从 App 外面触发它的口子（入口是单测 target 里的一条测试）。
//  ⛔ 不碰 `KeeperChat.shared` / `AssistantServices.shared` / 用户的联网同意与订阅（这里的同意、订阅都是参数）。
//  ⚠️ 全局状态：会话期间把 `StreetClock.now` 钉在会话的钟上（同一题里写下的回执、到日子的判定都按这一题的「现在」），`close()` 放回。
//

#if DEBUG

import Foundation
import SwiftData

@MainActor
final class KeeperHeadlessSession {

    // MARK: - 配置

    /// 一句话走哪条路。
    enum Route: String, Sendable {
        /// 与掌柜条一样（联网时：放手的闸 → 规则 / 抽取 / 工具循环；没联网：规则 / 端侧）。
        case app
        /// 直接交工具循环（不过闸、不过规则、不过抽取）。只在联网（同意了且订着）时有意义；没联网照 `app` 办，记一行错。
        case tools
    }

    struct Config {
        var lang: String
        var now: Date
        var consent: AssistantConsent = .granted
        var subscribed = true
        /// 当作手机有 Apple 智能（没联网时端侧引擎要不要调模型那几跳；模型是规则层替身 `RulesOnlyKeeperModel`，不是真的 Apple 智能）。
        var onDeviceReady = false
        var route: Route = .app
        /// 「刚才那笔」指哪一张（nil = 照 App：这一题里最近写下的那张）。
        var lastReceiptID: UUID?
        /// 会话期间把全 App 的钟钉在会话的钟上（见文件头）。
        var pinsGlobalClock = true
        /// 一步最多等多久（墙上的钟，秒）。到点这一步记 `step_timeout`，调用方应当停下这一题。
        /// 300 是工程取值、没量过：一步最多 6 轮模型调用（`maxRoundsPerTurn`），App 每次至少等 190 秒（`RelayHTTP.keeperTimeout`）的话
        /// 最坏会超；真跑之后按对方量的耗时再定（W9-NOTES §1.8 Q7）。文件桥那条路驱动按桥的时限另算（见 `KeeperHeadlessEval`）。
        var stepTimeout: TimeInterval = 300
        /// 种子里给行起的名字（实体 id → key，W9b）：卡上的小票、账本差异的行带回来。
        var keys: [UUID: String] = [:]
        /// 第一步开办前的账本快照（调用方手里已经有一份、而且确定是现在这本账时给，例：共用世界建好时那份；nil = 现拍）。
        var initialSnapshot: KeeperHeadlessLedger.Snapshot?

        init(lang: String, now: Date) {
            self.lang = lang
            self.now = now
        }
    }

    // MARK: - 步

    /// 卡上 / 会话流里的钮。
    enum Button: String, Sendable {
        /// 草稿卡「付款 / 记上」、确认小票「好」。
        case approve
        /// 「算了」。
        case decline
        /// 草稿卡「改一下」→ 进店页改几格 → 在页上付款（`edited_applied`）。确认小票没有这颗钮。
        case edit
        /// 回执卡上的「撤销」。
        case undo
        /// 「连不上」下面的「再试一次」。
        case retry
        /// 同意卡「好，可以」/「先不用」。
        case consentYes = "consent_yes"
        case consentNo = "consent_no"
    }

    /// 按哪一张。
    enum CardRef: Equatable, Sendable {
        /// 最近摆出来、还在等的那张（撤销 = 最近那张能撤的回执卡；同意 = 最近那张没答的同意卡）。
        case latest
        /// 这一题里第 n 张卡（1 起；按登记先后 = `previews[]` 的次序）。
        case ordinal(Int)
        /// 这个接口名下最近那张还在等的（掌柜引擎那条路的卡也有接口名，见 `KeeperChatMapper.tool(for:)`）。
        case tool(String)
        /// 预览 id（`p_81`）。
        case preview(String)
    }

    /// 「改一下」在进店页上改的格（没给的不动）。
    struct DraftEdit: Equatable, Sendable {
        var amount: Double?
        var merchant: String?
        var note: String?
        /// 店名（显示名或规范名，`ShopNaming.resolve` 认）。
        var shop: String?
        /// `YYYY-MM-DD`（时刻沿用草稿上的）。
        var date: String?
        var currency: String?

        init(amount: Double? = nil, merchant: String? = nil, note: String? = nil, shop: String? = nil, date: String? = nil,
             currency: String? = nil) {
            self.amount = amount
            self.merchant = merchant
            self.note = note
            self.shop = shop
            self.date = date
            self.currency = currency
        }
    }

    enum Wait: Equatable, Sendable {
        /// 4 分钟（`AssistantLimits.previewNudgeAfter`）：停在卡上的工具调用回 `awaiting_user`，掌柜引擎那条路换提醒那句。
        case nudge
        /// 再到 10 分钟之后（先过 4 分钟那一声）：没按的卡过期。
        case expire
        /// 往后推这么多秒（到点的照样处理）。
        case seconds(TimeInterval)
    }

    enum Step: Equatable, Sendable {
        case say(String, route: Route? = nil)
        /// 点贴纸上的这句字（必须是最近那排贴纸里的一颗）。
        case choose(String)
        /// 点最近那排贴纸里的第 n 颗（1 起）。
        case chooseIndex(Int)
        /// `shop`：草稿卡缺店时先点卡上的一家候选店再付（稿图 85；W9 跟进三）：第几家（1 起）或店名，几样时的挑法同 `on_choice`
        /// （先按名字、按给的先后，都没有再按第几家）。只在卡上摆着的那几家里挑（见 `pickShop`）。空 = 不点。
        case press(Button, card: CardRef = .latest, edit: DraftEdit? = nil, shop: [ChoicePick] = [])
        case wait(Wait)
        /// 看屏上有什么来走（W9b，WIN-019 Q1；见 `settle(_:)`）。一步可能记成好几条（每一轮一条）。
        case settle(SettlePolicy)
    }

    /// `settle` 的走法：等着的卡按哪颗、贴纸点哪颗、文字反问回哪句、最多几轮。
    struct SettlePolicy: Equatable, Sendable {
        /// 有等着的卡（草稿卡 / 确认小票）时按的钮：只许 `approve` / `decline`。nil = 有卡就停。
        var onCard: Button?
        /// 有贴纸时点哪颗：先找写着这几个字的那颗（按给的先后），都没有再按「第几颗」（1 起）。空 = 有贴纸就停。
        var onChoice: [ChoicePick] = []
        /// 掌柜用文字反问时回的那句。nil = 遇到反问就停。
        var onQuestion: String?
        /// W9 跟进三：按「付款」之前、草稿卡缺店（`needsShop`）时先点卡上的哪一家候选店（第几家 / 店名，挑法同 `onChoice`）。
        /// 空 = 不点：照旧按下去、回 `not_applied`，然后这一步就停（`stopped: needs_shop`，带出卡上的候选店）。卡不缺店时不看它。
        var onShop: [ChoicePick] = []
        var maxRounds = 3

        init(onCard: Button? = nil, onChoice: [ChoicePick] = [], onQuestion: String? = nil, onShop: [ChoicePick] = [],
             maxRounds: Int = 3) {
            self.onCard = onCard
            self.onChoice = onChoice
            self.onQuestion = onQuestion
            self.onShop = onShop
            self.maxRounds = maxRounds
        }
    }

    /// 挑一样：写着的字（贴纸上的字 / 店名）或第几个（1 起）。贴纸（`choose` / `on_choice`）和候选店（`shop` / `on_shop`）共用。
    enum ChoicePick: Equatable, Sendable {
        case text(String)
        case index(Int)
    }

    // MARK: - 会话

    let context: ModelContext
    let config: Config
    let chat: KeeperChat
    let services: AssistantServices
    let router: AppRouter
    let conversation: KeeperConversation
    let recorder: KeeperHeadlessRecorder

    /// 这一题的钟（`wait` 往后推；`StreetClock.now` 钉在它上面）。
    private let clock: Clock
    private let consent: Box<AssistantConsent>
    private let deviceSpy: KeeperHeadlessModelSpy
    private var previousGlobalClock: (() -> Date)?

    /// 停在哪几张卡上（工具调用在等用户按）：预览 id（摆出来的先后）与停下那一刻（会话的钟）。
    /// W18（RULINGS H5-112）：模型一步提的几张卡一次全摆出来、一起等，所以可能是几张；按了其中一张，那张先拿掉，剩下的照样算停着。
    private var parked: (ids: [String], at: Date)?
    private var waiter: CheckedContinuation<Void, Never>?
    private var watching = false
    private var directWorks: [Task<Void, Never>] = []
    private var timedOut = false

    private var logs: [StepLog] = []
    /// 工具调用 id → 它的返回（从之后的请求里读到的 = 模型看到了；`segment.carry` 里的 = 还没送到模型）。
    private var deliveredResults: [String: ToolResult] = [:]
    private var pendingResults: [String: ToolResult] = [:]

    init(context: ModelContext, transport: any AssistantTransport, config: Config,
         cloudModel: (any KeeperCloudModelPort)? = nil, deviceModel: KeeperModelPort? = nil,
         actions: KeeperActions? = nil, registry: AssistantToolRegistry? = nil) {
        self.context = context
        self.config = config
        let clock = Clock(config.now)
        self.clock = clock
        let chat = KeeperChat()
        let router = AppRouter(channel: .keeper)
        self.chat = chat
        self.router = router
        let services = AssistantServices()
        services.presenter.router = router
        services.presenter.chat = chat
        services.previews.clock = { clock.now }
        services.previews.timer = { _, _ in }          // 不真睡：4 分钟 / 10 分钟由 `wait` 推钟
        self.services = services
        let recorder = KeeperHeadlessRecorder(inner: transport)
        self.recorder = recorder
        let consent = Box(config.consent)
        self.consent = consent
        let spy = KeeperHeadlessModelSpy(deviceModel ?? (RulesOnlyKeeperModel() as KeeperModelPort))
        deviceSpy = spy
        let lang = config.lang
        let ready = config.onDeviceReady
        let subscribed = config.subscribed
        let writer: KeeperActions = actions ?? ShellKeeperActions()
        conversation = KeeperConversation(chat: chat, services: services, transport: recorder, cloudModel: cloudModel,
                                          deviceModel: spy, actions: writer, registry: registry,
                                          clock: { clock.now }, lang: { lang }, onDeviceReady: { ready })
        conversation.consentReader = { consent.value }
        conversation.consentWriter = { value, _ in consent.value = value }
        // 下一版 · 中国内地：同意卡点「好」时写的那一区也记在这一份自己的盒子里（⛔ 不碰用户的存储）。
        let consentRegion = Box(KeeperRegion.us)
        conversation.consentRegionWriter = { region in consentRegion.value = region }
        conversation.entitledReader = { subscribed }
        conversation.paywall = { _, completion in completion(subscribed) }     // 无界面：没有订阅页可摆
        conversation.feedback = false
        if let id = config.lastReceiptID {
            conversation.cloudEngine.lastReceiptID = id
            conversation.deviceEngine.lastReceiptID = id
        }
        conversation.onParked = { [weak self] id in self?.didPark(id) }
        let loop = conversation.toolLoop
        services.eval.presentedVia = { [weak loop] in loop?.currentCall != nil ? "tools" : "engine" }
        if config.pinsGlobalClock {
            previousGlobalClock = StreetClock.now
            StreetClock.now = { clock.now }
        }
    }

    /// 放回全 App 的钟。办完一题一定要调（`KeeperHeadlessEval` 会调）。
    func close() {
        if let previous = previousGlobalClock {
            StreetClock.now = previous
            previousGlobalClock = nil
        }
    }

    /// 现在几点（会话的钟）。
    var now: Date { clock.now }

    /// 停在哪张卡上（nil = 没有工具调用在等用户按）。几张一起等时是最上面那张（W18）。
    var parkedPreviewID: String? { parked?.ids.first }
    /// 停在哪几张卡上（W18：一步摆出来的几张；空 = 没有）。
    var parkedPreviewIDs: [String] { parked?.ids ?? [] }

    /// 一步撞了时限（之后的步不可信）。
    var hasTimedOut: Bool { timedOut }

    /// 最后一步办完时拍的账本快照（= 现在这本账；一步都没办过 = nil）。
    var lastSnapshot: KeeperHeadlessLedger.Snapshot? { logs.last?.ledgerAfter }

    /// 下一步开办前的账本：上一步办完时拍的那份（两步之间没有别的东西写库），第一步用调用方给的那份；都没有 ⇒ 现拍。
    /// 一份快照要把 13 张表逐行编一遍，省一次是一次。
    fileprivate func snapshotBeforeNextStep() -> KeeperHeadlessLedger.Snapshot {
        if let last = logs.last { return last.ledgerAfter ?? KeeperHeadlessLedger.snapshot(context) }
        return config.initialSnapshot ?? KeeperHeadlessLedger.snapshot(context)
    }

    /// 已经记了几条步（下一步的 `i`）。
    var stepCount: Int { logs.count }

    // MARK: - 引擎旁路（只给评测看原因用）

    /// W9 跟进（WIN-028）：另起一只云端引擎（同样的规则缩放 `.cloud`、给它的传输里放同一份抽取回话、写入一律「未接线」），
    /// 问它这句话会怎么办 —— 为的是看「升级到工具循环」的**原因**和引擎当时想说的那句：会话编排升级时把引擎的回法丢掉了、不往外报
    /// （S1 合并之后改收 `onTrace`，这个旁路可以删）。在真的那一步**之前**问，用的是另一只引擎、另一个传输，不碰会话里那只的状态；
    /// 不该写库（前后各拍一份账本快照核，变了就记 `changed_ledger: true`）。
    /// ⚠️ 第四轮 W14（RULINGS H4-104）起这个旁路已没有信息量：`.cloud` 那一档引擎不再问模型，规则没接住的句子一律回升级原因 `cloudNoModel`、
    /// 不发抽取。旁路留着不删（旧任务里的 `explain_engine` 照旧读得了）。
    func probeCloudEngine(_ said: String, transport: any AssistantTransport) async -> AssistantJSON {
        let clock = self.clock
        let lang = config.lang
        let model = ClaudeKeeperModel(transport: transport, clock: { clock.now })
        let engine = KeeperEngine(model: model, actions: UnwiredKeeperActions(), readiness: { true },
                                  clock: { clock.now }, lang: { lang })
        if let id = config.lastReceiptID { engine.lastReceiptID = id }
        let before = KeeperHeadlessLedger.snapshot(context)
        let text = ST.straightQuotes(said.trimmingCharacters(in: .whitespacesAndNewlines))
        let reply = await engine.reply(text, context: context, scope: .cloud)
        let changed = KeeperHeadlessLedger.snapshot(context) != before
        let outcome: AssistantJSON
        switch reply.outcome {
        case .draft(let d, let line):
            outcome = .compact([("kind", "draft"), ("line", .string(line)), ("entry", .string(d.entry.rawValue)),
                                ("amount", d.amount.map(AssistantJSON.number)), ("cur", .string(d.currencyCode)),
                                ("merchant", d.merchant.map(AssistantJSON.string)), ("shop", d.shopName.map(AssistantJSON.string)),
                                ("date", .string(StreetClock.dayKey(d.date))), ("note", d.note.map(AssistantJSON.string)),
                                ("stickers", .array(d.stickers.map(\.rawValue).sorted().map(AssistantJSON.string)))])
        case .answer(let a):
            outcome = .compact([("kind", "answer"), ("k", .string(a.k)), ("big", a.big.map(AssistantJSON.string)), ("text", .string(a.text))])
        case .proposal(let p):
            outcome = .compact([("kind", "proposal"), ("summary", .string(lang.hasPrefix("zh") ? p.summaryZh : p.summaryEn)),
                                ("what", .string(String(describing: p.kind))), ("consequences", .array(p.consequences.map(AssistantJSON.string)))])
        case .followUp(let question, let chips):
            outcome = ["kind": "follow_up", "question": .string(question), "chips": .array(chips.map(AssistantJSON.string))]
        case .say(let line):
            outcome = ["kind": "say", "text": .string(line)]
        case .unavailable:
            outcome = ["kind": "unavailable"]
        case .present(let request):
            outcome = ["kind": "present", "what": .string(String(describing: request))]
        }
        return .compact([("escalation", reply.escalation.map { .string($0.rawValue) }), ("outcome", outcome),
                         ("model_error", model.takeFailure().map { .string(KeeperHeadlessRecorder.errorName($0)) }),
                         ("changed_ledger", changed ? .bool(true) : nil)])
    }

    // MARK: - 办一步

    /// 办一步，等它办完或停在卡上，回这一步的结果（工具调用的返回若要到后面的步才知道，`finish()` 里会补上）。
    /// `settle` 记成好几条，这里回最后一条（要每一轮的结果用 `settle(_:)`）。
    @discardableResult
    func perform(_ step: Step) async -> AssistantJSON {
        if case .settle(let policy) = step { return await settle(policy).last ?? .null }
        let log = StepLog(index: logs.count, kind: KeeperHeadlessSession.kindName(step), session: self)
        logs.append(log)
        await act(step, log: log)
        finishLog(log)
        return render(log)
    }

    private func act(_ step: Step, log: StepLog) async {
        switch step {
        case .say(let text, let route):
            await say(text, route: route ?? config.route, log: log)
        case .choose(let text):
            await choose(text: text, index: nil, log: log)
        case .chooseIndex(let n):
            await choose(text: nil, index: n, log: log)
        case .press(let button, let card, let edit, let shop):
            await press(button, card: card, edit: edit, shop: shop, log: log)
        case .wait(let wait):
            await self.wait(wait, log: log)
        case .settle:
            break                                              // 在 `perform` / `settle(_:)` 里拆成几轮
        }
    }

    // MARK: settle（看屏上有什么来走）

    /// 一轮一轮看屏上有什么：① 有等着的卡（还没按的草稿卡 / 确认小票，哪一轮摆的都算）⇒ 按 `onCard`；
    /// ② 最近那一轮会话里有贴纸（点了当下一句话的那种）⇒ 点 `onChoice` 挑中的那颗；③ 掌柜用文字反问（见 `isTextQuestion`）⇒ 说 `onQuestion`；
    /// 都没有 ⇒ 停。轮到的那一样没给走法（例：有卡、没给 `on_card`）也停。最多 `maxRounds` 轮（1–10）。
    /// 按了「付款」卡却没办（`not_applied`：缺店的草稿卡、没点店 —— 预览存储 `approve` 只在这一种情形回「先选一家店」、卡照旧摆着）⇒
    /// 再按也一样，**这一轮就停**（W9 跟进三）：`stopped: needs_shop` + 卡上印的候选店 `candidates`（缺店之外的原因 = `not_applied`）。
    /// 每一轮照现有的步记一条（`kind` = 实际做的那一种：press / choose / say），另带 `settle: {round, max_rounds, acted, …}`；
    /// 头一轮就没事可做 ⇒ 记一条 `kind: settle`、`acted: none`（带 `why`）。最后一轮的 `settle` 里写停因（`stopped` / `left`）。
    func settle(_ policy: SettlePolicy) async -> [AssistantJSON] {
        let rounds = max(1, min(policy.maxRounds, 10))
        var acted: [StepLog] = []
        var stopped = "max_rounds"
        var left: String?
        var candidates: [String]?
        for round in 1...rounds {
            if timedOut { stopped = "step_timeout"; break }
            let (action, why, what) = settleAction(policy)
            guard let action else {
                if acted.isEmpty {
                    let log = StepLog(index: logs.count, kind: "settle", session: self)
                    logs.append(log)
                    log.settle = .compact([("round", .number(Double(round))), ("max_rounds", .number(Double(rounds))),
                                           ("acted", "none"), ("why", .string(why))])
                    finishLog(log)
                    return [render(log)]
                }
                stopped = why == "nothing" ? "nothing_to_do" : why
                break
            }
            let log = StepLog(index: logs.count, kind: KeeperHeadlessSession.kindName(action), session: self)
            logs.append(log)
            log.settle = ["round": .number(Double(round)), "max_rounds": .number(Double(rounds)), "acted": .string(what)]
            await act(action, log: log)
            finishLog(log)
            acted.append(log)
            if let unpaid = log.notApplied {
                // 卡还摆着、什么都没变：下一轮还是按同一张、还是一样的结果（trial-03 连按 4 次「先选一家店」）。
                stopped = unpaid.needsShop ? "needs_shop" : "not_applied"
                candidates = unpaid.needsShop ? unpaid.candidates : nil
                break
            }
        }
        if stopped == "max_rounds" {
            let next = settleAction(policy)
            if next.0 != nil { left = next.2 } else { stopped = next.1 == "nothing" ? "nothing_to_do" : next.1 }
        }
        if let last = acted.last, case .object(var marker) = last.settle ?? .null {
            marker["stopped"] = .string(stopped)
            if let left { marker["left"] = .string(left) }
            if let candidates { marker["candidates"] = .array(candidates.map(AssistantJSON.string)) }
            last.settle = .object(marker)
        }
        return acted.map(render)
    }

    /// 这一轮做什么：(那一步, 不做的理由, 做的是哪一种 card / choice / question)。
    /// 有卡、按「付款」、那张是缺店的草稿卡 ⇒ 带上 `on_shop`（先点店再付）；卡不缺店就不点（`on_shop` 只管缺店的卡）。
    private func settleAction(_ policy: SettlePolicy) -> (Step?, String, String) {
        if let id = cardTarget(.latest) {
            guard let button = policy.onCard else { return (nil, "card_waiting_no_on_card", "card") }
            let wantsShop = button == .approve && services.previews.draftCard(id).map(KeeperHeadlessSession.needsShop) == true
            return (.press(button, shop: wantsShop ? policy.onShop : []), "", "card")
        }
        let latest = chat.turns.last
        // 最近那一轮里最后那排「点了当下一句话」的贴纸（= `choose` 用的 `latestPicks()` 找到的那一排）。
        let picks = (latest?.blocks ?? []).reversed().lazy.compactMap { block -> KeeperPicksModel? in
            guard case .picks(let p) = block, p.items.contains(where: { if case .say = $0.target { return true }; return false }) else { return nil }
            return p
        }.first
        let chips = KeeperHeadlessSession.sayChips(picks)
        if !chips.isEmpty {
            for pick in policy.onChoice {
                if case .text(let wanted) = pick, let hit = KeeperHeadlessSession.match(wanted, in: chips) {
                    return (.choose(hit), "", "choice")
                }
            }
            for pick in policy.onChoice {
                if case .index(let n) = pick, n >= 1, n <= chips.count { return (.chooseIndex(n), "", "choice") }
            }
            return (nil, policy.onChoice.isEmpty ? "choice_waiting_no_on_choice" : "no_matching_choice", "choice")
        }
        if let turn = latest, KeeperHeadlessSession.isTextQuestion(turn) {
            guard let answer = policy.onQuestion else { return (nil, "question_no_on_question", "question") }
            return (.say(answer), "", "question")
        }
        return (nil, "nothing", "none")
    }

    /// 一排贴纸里「点了当下一句话」的那几颗：(印的字, 点了说的那句)。
    static func sayChips(_ picks: KeeperPicksModel?) -> [(title: String, say: String)] {
        (picks?.items ?? []).compactMap { chip in
            if case .say(let s) = chip.target { return (chip.title, s) }
            return nil
        }
    }

    /// 题里写的字 → 那颗贴纸点了说的那句：先认点了说的那句、再认贴纸上印的字（两样多数时候一样；不一样时题里写哪个都行）。
    static func match(_ wanted: String, in chips: [(title: String, say: String)]) -> String? {
        let clean = ST.straightQuotes(wanted.trimmingCharacters(in: .whitespacesAndNewlines))
        return chips.first { $0.say == clean }?.say ?? chips.first { ST.straightQuotes($0.title) == clean }?.say
    }

    /// 「掌柜用文字反问」：最近那一轮会话里没有卡（草稿卡 / 确认小票 / 回执 / 答案卡 / 同意卡 / 要联网那张）、没有点了当下一句话的贴纸，
    /// 掌柜那句话去掉尾巴上的空白和右引号、右括号之后以 `？` / `?` 结尾。判不准的情形见 W9-NOTES §2.4。
    static func isTextQuestion(_ turn: KeeperChatTurn) -> Bool {
        for block in turn.blocks {
            switch block {
            case .draft, .confirm, .stub, .answer, .consent, .needsCloud:
                return false
            case .picks(let picks):
                if picks.items.contains(where: { if case .say = $0.target { return true }; return false }) { return false }
            default:
                continue
            }
        }
        guard var text = turn.say?.text else { return false }
        let tail = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "」』”’\"')）]】"))
        while let last = text.unicodeScalars.last, tail.contains(last) { text.unicodeScalars.removeLast() }
        return text.hasSuffix("？") || text.hasSuffix("?")
    }

    /// 一题办完：还停在卡上 ⇒ 当作用户走开了（4 分钟到点，工具调用回 `awaiting_user`、模型接着写完那一句），记成最后一步 `end`。
    /// W18（RULINGS H5-112）起一步提的几张卡早就一起摆出来了（结果文件里那一步的 `previews` / `parked_cards` 都有），`end` 只是让还没按的
    /// 那几张一起回 `awaiting_user`；⛔ 不再是「补一次 4 分钟把后面的卡逼出来」（改前第二张要等第一张到点才摆，见 W9-NOTES §12）。
    /// 回整题的结果：`{steps: […], final: {snapshot, cards}, totals}`。
    func finish() async -> AssistantJSON {
        if parked != nil, !timedOut {
            let log = StepLog(index: logs.count, kind: "end", session: self)
            logs.append(log)
            await wait(.nudge, log: log)
            finishLog(log)
        }
        let steps = logs.map(render)
        var usage = AssistantUsage()
        var ms = 0
        for call in recorder.calls {
            if let u = call.response?.usage { usage = usage + u }
            ms += call.ms
        }
        let final: AssistantJSON = ["snapshot": snapshotWithFinalValues(), "cards": .array(allCards()),
                                    "clock": .string(KeeperHeadlessSession.stamp(clock.now))]
        let totals: AssistantJSON = ["model_calls": .number(Double(recorder.calls.count)), "usage": AssistantEvalState.usageJSON(usage),
                                     "model_ms": .number(Double(ms)), "tool_result_chars": .number(Double(services.eval.toolResultChars))]
        return ["steps": .array(steps), "final": final, "totals": totals]
    }

    /// 评测出口的快照，`previews[]` 里办成了的那几条补一格 `final`（返回给模型的那几格 = 存下去的最终值）。
    /// 本地适配：预览存储（W3 名下）记出口时只带提议值 `changed`；总控合并共享改动之后存储自己就带，这里补的是同一份、覆盖无妨。
    private func snapshotWithFinalValues() -> AssistantJSON {
        let snapshot = services.eval.snapshot()
        guard var assistant = snapshot["assistant"]?.objectValue, let previews = assistant["previews"]?.arrayValue else { return snapshot }
        assistant["previews"] = .array(previews.map { entry in
            guard var object = entry.objectValue, let id = object["preview_id"]?.stringValue,
                  let outcome = services.previews.outcome(id), outcome.status.isApplied else { return entry }
            object["final"] = .object(outcome.fields)
            return .object(object)
        })
        return ["assistant": .object(assistant)]
    }

    // MARK: 说一句 / 点贴纸

    private func say(_ text: String, route: Route, log: StepLog) async {
        let said = ST.straightQuotes(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !said.isEmpty else {
            log.error("empty_utterance", nil)
            return
        }
        await prelude(log)
        resetRouter()
        log.markMain()
        let forced = route == .tools
        log.route = routeFacts(said, forced: forced)
        if forced, conversation.brain != .cloud {
            log.error("route_tools_needs_cloud", "这一句要直接交工具循环，但这一会话没联网（同意且订着才联网）：照掌柜条那样办了")
        }
        if forced, conversation.brain == .cloud, consent.value != .undecided {
            runForcedTools(said, log: log)
        } else {
            await conversation.submit(said, router: router, context: context)
        }
        await waitForQuiet(log)
    }

    private func choose(text: String?, index: Int?, log: StepLog) async {
        guard let picks = latestPicks() else {
            log.error("no_picks", "会话流里没有可以点的贴纸")
            return
        }
        let chips = KeeperHeadlessSession.sayChips(picks)
        var chosen: String?
        if let index {
            if index >= 1, index <= chips.count { chosen = chips[index - 1].say }
        } else if let text {
            chosen = KeeperHeadlessSession.match(text, in: chips)
        }
        guard let chosen else {
            log.error("no_such_option", "最近那排贴纸是：" + chips.map(\.title).joined(separator: " / "))
            return
        }
        log.chose = chosen
        await say(chosen, route: config.route, log: log)
    }

    /// 停在卡上时说下一句 / 点贴纸 / 再试一次：先让那张卡回 `awaiting_user`，等上一句的工具循环办完（同 App：`submit` 开头的 `yieldWaiting`；
    /// 这里先办，好把那几次模型调用记在上一句名下、与这一句分开）。
    private func prelude(_ log: StepLog) async {
        var guardCount = 0
        while parked != nil, guardCount < 8, !timedOut {
            guardCount += 1
            parked = nil
            services.previews.yieldWaiting()
            await waitForQuiet(log)
        }
    }

    /// 真用户只有在频道根页、没开弹层时才看得到掌柜条 / 卡：每一步动手之前回到掌柜频道根页（上一句 `show_page` 跳走的页、开的弹层都收掉）。
    private func resetRouter() {
        if router.sheet != nil || router.pendingSheet != nil { router.dismissSheet() }
        router.showKeeperChat()             // 两格时右格不动（Duo 契约 §3.2，Q2）
    }

    /// 本地适配 ①：照 `KeeperConversation.handleCloud` 放手那一支办（`forgetAsks` → `toolLoop.run` → 落点）。
    private func runForcedTools(_ said: String, log: StepLog) {
        let now = clock.now
        services.previews.expireDue(now: now)
        services.previews.yieldWaiting()
        let screen = services.presenter.screenState()
        let turn = chat.begin(said: said, at: now)
        let ctx = AssistantToolContext(modelContext: context, now: now, lang: config.lang, utterance: said, turn: turn,
                                       screen: screen, services: services)
        conversation.cloudEngine.forgetAsks()
        turn.isThinking = true
        let loop = conversation.toolLoop
        let lang = config.lang
        let work = Task { @MainActor [weak self] in
            let outcome = await loop.run(said, ctx: ctx)
            turn.isThinking = false
            KeeperHeadlessSession.land(outcome, said: said, turn: turn, lang: lang)
            log.loopOutcome = KeeperHeadlessSession.outcomeName(outcome)
            self?.directDone()
        }
        directWorks.append(work)
    }

    /// 本地适配 ① 的落点：照抄 `KeeperConversation.land` 的基本说法。
    static func land(_ outcome: AssistantLoopOutcome, said: String, turn: KeeperChatTurn, lang: String) {
        switch outcome {
        case .said(let text):
            if !text.isEmpty { turn.say = KeeperSay(KeeperWords.sanitize(text)) }
        case .asked:
            break
        case .refused:
            turn.say = KeeperSay(KeeperCopy.outOfScope(lang))
        case .truncated, .exhausted:
            turn.say = KeeperSay(KeeperCopy.paperJam(lang))
        case .offline(let error):
            if case .quotaExceeded = error {
                turn.say = KeeperSay(KeeperConversationCopy.quotaUsedUp(lang))
                return
            }
            turn.say = KeeperSay(AssistantConsentCopy.offline(lang))
            turn.add(.picks(KeeperPicksModel([KeeperChip(AssistantConsentCopy.retry(lang), target: .retry(utterance: said))])))
        case .withdrawn:
            turn.say = KeeperSay(KeeperConversationCopy.withdrawn(hasPendingCard: false, lang))
        }
    }

    static func outcomeName(_ outcome: AssistantLoopOutcome) -> String {
        switch outcome {
        case .said: return "said"
        case .asked: return "asked"
        case .offline(let e): return "offline:" + KeeperHeadlessRecorder.errorName(e)
        case .refused: return "refused"
        case .truncated: return "truncated"
        case .exhausted: return "exhausted"
        case .withdrawn: return "withdrawn"
        }
    }

    // MARK: 按钮

    private func press(_ button: Button, card: CardRef, edit: DraftEdit?, shop: [ChoicePick], log: StepLog) async {
        switch button {
        case .retry:
            guard let utterance = latestRetry() else {
                log.error("no_retry", "会话流里没有「再试一次」")
                return
            }
            await prelude(log)
            resetRouter()
            log.markMain()
            await conversation.retry(utterance, router: router, context: context)
            await waitForQuiet(log)
            return
        case .consentYes, .consentNo:
            guard let consentCard = latestConsentCard() else {
                log.error("no_consent_card", "会话流里没有还没答的同意卡")
                return
            }
            resetRouter()
            log.markMain()
            await conversation.answerConsent(consentCard, granted: button == .consentYes, router: router, context: context)
            // 答完接着办押着的那句（若有）：路走哪条看实际发出去的请求；大脑按答完之后的同意算。
            if consentCard.heldUtterance != nil { log.route = ["brain": .string(conversation.brain.rawValue), "decision": "held_utterance"] }
            await waitForQuiet(log)
            return
        case .undo:
            guard let recordID = undoTarget(card) else {
                log.error("no_undo_target", "没有能撤的回执卡")
                return
            }
            resetRouter()
            log.markMain()
            log.pressed = AssistantJSON.compact([("record_id", .string(AssistantRecordRef.short(recordID)))])
            if services.previews.undoStub(recordID, context: context, chat: chat) == nil {
                log.error("not_undoable", "那条回执撤不了（撤过了 / 本来就不能撤）")
            }
            await waitForQuiet(log)
            return
        case .approve, .decline, .edit:
            break
        }
        guard let id = cardTarget(card) else {
            log.error("no_card", "没有对得上的卡（还在等用户按的草稿卡 / 确认小票）")
            return
        }
        resetRouter()
        log.markMain()
        let kind = services.previews.draftCard(id) != nil ? "draft" : services.previews.confirmCard(id) != nil ? "confirm" : "page"
        log.pressed = ["preview_id": .string(id), "card": .string(kind), "button": .string(button.rawValue)]
        guard kind != "page" else {
            // 带去页面办的提议（开店、加 / 改账单、欠条、金库、保修、结账日 / 主币种）聊天里没有卡、只有一条去处条：
            // 用户是在那一页上保存 / 返回的。「在页上保存」这一版还没模拟（W9-NOTES 草稿里有、没实现），这里不动它。
            log.error("page_not_simulated", "这张提议要在页面上办（聊天里没有钮）；「在页上保存」还没模拟")
            return
        }
        let wasParked = parked?.ids.contains(id) == true
        switch button {
        case .approve:
            let draft = services.previews.draftCard(id)
            if let draft {
                pickShop(shop, on: draft, log: log)
            } else if !shop.isEmpty {
                log.error("no_candidates", "这张不是草稿卡，没有候选店可点")
            }
            let outcome = conversation.approve(id)
            if outcome.status == .awaitingUser, let error = outcome.error {
                log.error("not_applied", error)
                if let draft, KeeperHeadlessSession.needsShop(draft) {
                    log.notApplied = (true, shopCandidates(draft).map(\.name))
                } else {
                    log.notApplied = (false, [])
                }
            }
        case .decline:
            services.previews.decline(id)
        case .edit:
            editThenPay(id, edit: edit ?? DraftEdit(), log: log)
        default:
            break
        }
        if wasParked, services.previews.outcome(id) != nil {
            // W18：几张一起等时只拿掉按了的这张；剩下的还在等 ⇒ 这一步照旧停在卡上（`waitForQuiet` 当场回来）。
            parked?.ids.removeAll { $0 == id }
            if parked?.ids.isEmpty == true { parked = nil }
        }
        await waitForQuiet(log)
    }

    // MARK: 草稿卡上点候选店（W9 跟进三）

    /// 点一家候选店 —— 与卡片视图的候选店贴纸（`KeeperDraftCardCandidates`）点下去的那一下相同：只在卡上摆着的那几家里挑
    /// （`shopCandidates`：视图画的那一份，先后、名字都一样），点中了做的就是那颗钮做的那一件事 `card.draft.shopID = 那一家`
    /// （契约 §2.5：视图能改卡的两处之一。App 里没有另一个「选店」函数：钮直接改卡上的草稿，「付款」写的就是卡上现在那份）。
    /// ⛔ 卡上没有的店不认（批一那版用 `ShopNaming.resolve` 认库里任何一家 —— 那不是用户在卡上点得到的）。
    /// 卡上摆着候选店时 `pressed` 多一格 `candidates`（卡上印的那几家）；点中了再多 `shop`（点的那家，卡上印的名字）。
    private func pickShop(_ picks: [ChoicePick], on card: KeeperDraftCardModel, log: StepLog) {
        let candidates = shopCandidates(card)
        if !candidates.isEmpty { log.addPressed("candidates", .array(candidates.map { .string($0.name) })) }
        guard !picks.isEmpty else { return }
        guard !candidates.isEmpty else {
            let current = KeeperDraftCardCopy.shop(id: card.draft.shopID, context: context, lang: config.lang)?.name
            log.error("no_candidates", "这张草稿卡上没有候选店可点" + (current.map { "（店已经是「\($0)」）" } ?? ""))
            return
        }
        guard let hit = KeeperHeadlessSession.chooseShop(picks, in: candidates, context: context) else {
            log.error("no_such_candidate", "卡上的候选店是：" + candidates.map(\.name).joined(separator: " / "))
            return
        }
        card.draft.shopID = hit.id
        log.addPressed("shop", .string(hit.name))
    }

    /// 卡上摆着的候选店：卡片视图画的那一份（`KeeperDraftCardCopy.face(model:…)` 的 `candidates`）。
    private func shopCandidates(_ card: KeeperDraftCardModel) -> [KeeperDraftCardFace.Candidate] {
        KeeperDraftCardCopy.face(model: card, context: context, now: clock.now, lang: config.lang).candidates
    }

    /// 缺店：还摆着的花销草稿、卡上还没有店 —— 预览存储 `approve` 回「先选一家店」、不了结的那个条件（逐字同）。
    static func needsShop(_ card: KeeperDraftCardModel) -> Bool {
        card.state.isPending && card.draft.entry == .spend && card.draft.shopID == nil
    }

    /// 挑哪一家，挑法同 `on_choice`：先按名字（按给的先后），都没有再按第几家（1 起）。
    /// 名字认：卡上印的、中英两种显示名、库里的规范名，以及 `ShopNaming.resolve` 认得的别的叫法（「咖啡铺」）—— 都得落在卡上那几家里。
    static func chooseShop(_ picks: [ChoicePick], in candidates: [KeeperDraftCardFace.Candidate],
                           context: ModelContext) -> KeeperDraftCardFace.Candidate? {
        for pick in picks {
            guard case .text(let wanted) = pick else { continue }
            let key = ShopNaming.foldKey(ST.straightQuotes(wanted))
            guard !key.isEmpty else { continue }
            let byName = candidates.first { candidate in
                var names = [candidate.name]
                if let row = ShopsEngine.shop(id: candidate.id, context: context) {
                    names += [ReceiptCopy.shopName(row, lang: "zh-Hans"), ReceiptCopy.shopName(row, lang: "en"), row.name]
                }
                return names.contains { ShopNaming.foldKey($0) == key }
            }
            if let byName { return byName }
            if let row = ShopNaming.resolve(wanted, context: context), let hit = candidates.first(where: { $0.id == row.id }) { return hit }
        }
        for pick in picks {
            if case .index(let n) = pick, n >= 1, n <= candidates.count { return candidates[n - 1] }
        }
        return nil
    }

    /// 「改一下」：与真用户同一条路 —— `editRoute`（卡记下正在进店页上改）→ 在页上改几格、付款（`ReceiptWriter.pay`）→ 进店页把写好的那一张报回来
    /// （`pagePaid`）→ 卡了结成 `edited_applied`。确认小票上没有这颗钮。
    private func editThenPay(_ id: String, edit: DraftEdit, log: StepLog) {
        guard let route = services.previews.editRoute(id), case .shopPay(_, let opened?) = route else {
            log.error("no_edit", "这张卡没有「改一下」（只有还在等的草稿卡有）")
            return
        }
        var draft = opened
        if let amount = edit.amount { draft.amount = amount }
        if let merchant = edit.merchant { draft.merchant = merchant }
        if let note = edit.note { draft.note = note }
        if let currency = edit.currency { draft.currencyCode = currency.uppercased() }
        if let key = edit.date {
            if let day = StreetClock.date(fromDayKey: key) {
                let cal = StreetClock.calendar
                let time = cal.dateComponents([.hour, .minute], from: opened.date)
                draft.date = cal.date(bySettingHour: time.hour ?? 12, minute: time.minute ?? 0, second: 0, of: day) ?? day
            } else {
                log.error("bad_date", key)
            }
        }
        if let name = edit.shop {
            if let shop = ShopNaming.resolve(name, context: context) {
                draft.shopID = shop.id
                draft.shopName = shop.name
            } else {
                log.error("no_such_shop", name)
            }
        }
        let shop = KeeperChatDraftPay.shop(for: draft, context: context)
        do {
            let payment = try ReceiptWriter.pay(draft, shop: shop, learn: false, context: context, now: clock.now)
            if services.previews.pagePaid(openedWith: opened, payment: payment, now: clock.now) == nil {
                log.error("page_not_reported", "进店页付了，但没认出是哪张卡")
            }
        } catch {
            log.error("page_pay_failed", String(describing: error))
        }
    }

    // MARK: 等

    private func wait(_ wait: Wait, log: StepLog) async {
        log.markMain()
        switch wait {
        case .nudge:
            await advanceToNudge(log)
        case .seconds(let s):
            await advance(by: max(0, s), log: log)
        case .expire:
            await advanceToNudge(log)
            await advance(by: AssistantLimits.previewExpiresAfterNudge, log: log)
        }
    }

    /// 推到停着的那张卡的 4 分钟（没停在卡上 = 往后推 4 分钟）。几张一起等时按第一张停下那一刻算（同一步摆的，会话的钟没走，一样）。
    private func advanceToNudge(_ log: StepLog) async {
        let target = parked.map { $0.at.addingTimeInterval(AssistantLimits.previewNudgeAfter) }
            ?? clock.now.addingTimeInterval(AssistantLimits.previewNudgeAfter)
        await advance(by: max(0, target.timeIntervalSince(clock.now)), log: log)
    }

    private func advance(by seconds: TimeInterval, log: StepLog) async {
        clock.now = clock.now.addingTimeInterval(seconds)
        services.previews.expireDue(now: clock.now)
        if let p = parked, clock.now >= p.at.addingTimeInterval(AssistantLimits.previewNudgeAfter) { parked = nil }
        await waitForQuiet(log)
    }

    // MARK: 等它办完

    private func didPark(_ id: String) {
        // W18：同一步的几张卡逐张报上来，接在后面（停下那一刻取第一张那一刻）；已经了结的（被顶掉的、早先按了的）拿掉。
        if var p = parked {
            p.ids = p.ids.filter { services.previews.outcome($0) == nil && $0 != id } + [id]
            parked = p
        } else {
            parked = ([id], clock.now)
        }
        wake()
    }

    private func directDone() { wake() }

    private func wake() {
        let w = waiter
        waiter = nil
        w?.resume()
    }

    /// 等到：停在一张卡上（工具调用在等用户按），或者手上没有在办的事了。墙上的钟超过 `stepTimeout` 记一行错、不再等。
    private func waitForQuiet(_ log: StepLog) async {
        startWatching()
        let deadline = ContinuousClock.now.advanced(by: .seconds(config.stepTimeout))
        let timer = Task { @MainActor [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard !Task.isCancelled, let self else { return }
            self.timedOut = true
            self.wake()
        }
        defer { timer.cancel() }
        while parked == nil, watching, !timedOut {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in waiter = c }
        }
        if timedOut { log.error("step_timeout", "这一步 \(Int(config.stepTimeout)) 秒还没办完") }
    }

    /// 只开一个看门的：会话编排里的活（`waitUntilIdle`）和这里直接交工具循环的活都办完了才算闲。
    /// ⚠️ 不能同时开两个 `waitUntilIdle`：先开的那个把活拿走在等，后开的看见空表就当闲了。
    private func startWatching() {
        guard !watching else { return }
        watching = true
        Task { @MainActor [weak self] in
            while let self {
                let direct = self.directWorks
                self.directWorks = []
                for work in direct { await work.value }
                await self.conversation.waitUntilIdle()
                if self.directWorks.isEmpty { break }
            }
            self?.watching = false
            self?.wake()
        }
    }

    // MARK: - 找东西

    private func latestPicks() -> KeeperPicksModel? {
        for turn in chat.turns.reversed() {
            for block in turn.blocks.reversed() {
                if case .picks(let picks) = block, picks.items.contains(where: { if case .say = $0.target { return true }; return false }) {
                    return picks
                }
            }
        }
        return nil
    }

    private func latestRetry() -> String? {
        for turn in chat.turns.reversed() {
            for block in turn.blocks.reversed() {
                guard case .picks(let picks) = block else { continue }
                for chip in picks.items {
                    if case .retry(let utterance) = chip.target { return utterance }
                }
            }
        }
        return nil
    }

    private func latestConsentCard() -> KeeperConsentCardModel? {
        for turn in chat.turns.reversed() {
            for block in turn.blocks.reversed() {
                if case .consent(let card) = block, card.decision == nil { return card }
            }
        }
        return nil
    }

    /// 草稿卡 / 确认小票 / 带去页面办的预览，按 `CardRef` 找；默认最近那张还在等的。
    private func cardTarget(_ ref: CardRef) -> String? {
        let order = services.eval.previews.compactMap { $0["preview_id"]?.stringValue }
        let pending = Set(services.previews.pendingIDs)
        switch ref {
        case .latest:
            // 默认只找聊天里有钮的卡（草稿卡 / 确认小票）；带去页面办的那种要点名（`tool` / `preview`）。
            return order.last { id in
                pending.contains(id) && (services.previews.draftCard(id) != nil || services.previews.confirmCard(id) != nil)
            }
        case .ordinal(let n):
            return n >= 1 && n <= order.count ? order[n - 1] : nil
        case .tool(let name):
            let ids = services.eval.previews.filter { $0["tool"]?.stringValue == name }.compactMap { $0["preview_id"]?.stringValue }
            return ids.last { pending.contains($0) } ?? ids.last
        case .preview(let id):
            return order.contains(id) ? id : nil
        }
    }

    /// 撤销按哪一条回执：给了卡 ⇒ 那张卡办成时记下的回执；默认会话流里最近那张带「撤销」的回执卡。
    private func undoTarget(_ ref: CardRef) -> UUID? {
        if ref != .latest {
            guard let id = cardTarget(ref) else { return nil }
            return services.previews.outcome(id)?.recordID
        }
        for turn in chat.turns.reversed() {
            for block in turn.blocks.reversed() {
                switch block {
                case .draft(let card):
                    if let id = card.outcome?.recordID, HistoryEngine.record(id: id, context: context)?.undoneAt == nil { return id }
                case .confirm(let card):
                    if let id = card.outcome?.recordID, HistoryEngine.record(id: id, context: context)?.undoneAt == nil { return id }
                case .stub(let stub):
                    if let id = stub.recordID, HistoryEngine.record(id: id, context: context)?.undoneAt == nil { return id }
                default:
                    break
                }
            }
        }
        return nil
    }

    // MARK: - 这一句走哪条路（本地适配 ②）

    /// 办之前问一次闸（照 `handleCloud` 拼 `Facts`）。办完再拿实际发出去的请求核（`StepLog.path`）。
    private func routeFacts(_ said: String, forced: Bool) -> AssistantJSON {
        if consent.value == .undecided { return ["brain": "undecided", "decision": "consent_card"] }
        let brain = conversation.brain
        guard brain == .cloud else {
            if KeeperIOUPhrases.needsTools(said) { return ["brain": .string(brain.rawValue), "decision": "needs_cloud", "reason": "phrase"] }
            return ["brain": .string(brain.rawValue), "decision": "engine"]
        }
        if forced { return ["brain": "cloud", "decision": "tools", "reason": "forced"] }
        let loop = conversation.toolLoop
        if loop.answersPendingChoice(said) { return ["brain": "cloud", "decision": "tools", "reason": "choice_answer"] }
        let pendingCards = Set(services.previews.pendingIDs)
        let toolsHoldCard = AssistantToolName.allCases.contains { tool in
            loop.segmentPreviewIDs(tool: tool).contains(where: pendingCards.contains)
        }
        let context = self.context
        let engine = conversation.cloudEngine
        // 给闸的事实与 `KeeperConversation.handleCloud` 同一份（W1b 跟进二的接线：名单、引擎手里有没有刚才那笔）。
        let facts = KeeperHandoff.Facts(continuesThread: engine.continuesThread(said, context: context),
                                        toolsHoldCard: toolsHoldCard, toolsAwaitChoice: loop.pendingChoice != nil,
                                        lexicon: { KeeperBankAnswers.lexicon(context: context) },
                                        bills: { KeeperSubscriptionAsk.BillRef.running(context: context) },
                                        names: { KeeperFacts.shopNames(context: context).flatMap { [$0.canonical, $0.zh, $0.en] }
                                                 + KeeperFacts.merchantNames(context: context) },
                                        hasRecentReceipt: { engine.recentReceiptID != nil })
        switch KeeperHandoff.route(said, facts: facts) {
        case .engine(let keep): return ["brain": "cloud", "decision": "engine", "reason": .string(keep.rawValue)]
        case .tools(let reason): return ["brain": "cloud", "decision": "tools", "reason": .string(reason.rawValue)]
        }
    }

    // MARK: - 一步的结果

    private func finishLog(_ log: StepLog) {
        log.endCall = recorder.calls.count
        fillEngineShown(log)                                   // 先补记，`endPresented` 才把补的那几条算进这一步
        log.endPresented = services.eval.presented.count
        log.parkedAtEnd = parked?.ids ?? []
        log.ms = KeeperHeadlessRecorder.milliseconds(since: log.wallStart)
        log.deviceModelCalls = deviceSpy.calls - log.deviceModelCallsBefore
        // 工具调用的返回：这一步发出去的请求里读到的（模型看到了）；还在 `segment.carry` 里的（下一句话开头才送到）。
        for call in recorder.calls[log.startCall..<log.endCall] {
            for r in call.sentResults { deliveredResults[r.id] = r }
        }
        for block in conversation.toolLoop.segment.carry {
            if let r = KeeperHeadlessRecorder.toolResult(block) { pendingResults[r.id] = r }
        }
        log.ledgerAfter = KeeperHeadlessLedger.snapshot(context)
        log.settingsAfter = KeeperHeadlessLedger.settings()
        log.turns = changedTurns(since: log.turnsBefore)
        log.previews = touchedPreviews(since: log.previewsBefore)
        log.clockAfter = clock.now
    }

    /// 掌柜引擎那条路（这一步没发过带工具的请求）摆出来的答案卡 / 追问贴纸补记进 `presented[]`。
    /// 这一步里已经有掌柜引擎那条路记下的展示（`via: engine`：`.present` 经展示出口摆的；或总控接上共享改动之后会话编排自己记的）⇒ 不补。
    private func fillEngineShown(_ log: StepLog) {
        guard log.kind == "say" || log.kind == "choose" || log.kind == "press" else { return }
        let calls = recorder.calls[log.mainCall..<log.endCall]
        guard !calls.contains(where: { $0.route == .tools }) else { return }
        let fresh = services.eval.presented[log.mainPresented..<services.eval.presented.count]
        guard !fresh.contains(where: { $0["via"]?.stringValue == "engine" }) else { return }
        // 只看这一步自己那句话之后才出现的块（之前那一截是上一句的工具循环办完摆的，已经由展示出口记过）。
        let seen = log.blocksAtMain
        for turn in chat.turns {
            for block in turn.blocks where !seen.contains(block.id) {
                services.eval.recordEngineShown(block, at: clock.now)
            }
        }
    }

    private func render(_ log: StepLog) -> AssistantJSON {
        let calls = Array(recorder.calls[log.startCall..<max(log.startCall, log.endCall)])
        var callJSON: [AssistantJSON] = []
        var toolCalls: [AssistantJSON] = []
        var usage = AssistantUsage()
        for (i, call) in calls.enumerated() {
            if let u = call.response?.usage { usage = usage + u }
            callJSON.append(call.json(index: log.startCall + i))
            for use in call.response?.toolUses ?? [] {
                var entry: [String: AssistantJSON] = ["call": .number(Double(log.startCall + i)), "id": .string(use.id),
                                                      "name": .string(use.name), "input": use.input]
                if let r = deliveredResults[use.id] {
                    entry["result"] = r.content
                    entry["is_error"] = .bool(r.isError)
                    entry["delivered"] = true
                } else if let r = pendingResults[use.id] {
                    entry["result"] = r.content
                    entry["is_error"] = .bool(r.isError)
                    entry["delivered"] = false
                } else {
                    entry["result"] = .null                 // 还在等（停在卡上）、或这一题结束时也没回来
                }
                toolCalls.append(.object(entry))
            }
        }
        let presented = Array(services.eval.presented[log.startPresented..<max(log.startPresented, log.endPresented)])
        var events: [AssistantJSON] = []
        for call in calls { events += call.sentEvents }
        var route = log.route ?? .null
        if case .object(var r) = route {
            let main = Array(recorder.calls[log.mainCall..<max(log.mainCall, log.endCall)])
            let path = KeeperHeadlessSession.path(main.map(\.route), brain: r["brain"]?.stringValue, deviceCalls: log.deviceModelCalls)
            r["path"] = .string(path)
            r["requests"] = .array(main.map { .string($0.route.rawValue) })
            if let decision = r["decision"]?.stringValue {
                let toolsFirst = main.first?.route == .tools
                if (decision == "tools" && !toolsFirst && !main.isEmpty) || (decision == "engine" && toolsFirst && r["brain"]?.stringValue == "cloud") {
                    r["gate_mismatch"] = true
                }
            }
            if let header = main.lazy.compactMap(\.contextHeader).first { r["context_header"] = header }
            route = .object(r)
        }
        let ledger = KeeperHeadlessLedger.diff(before: log.ledgerBefore, after: log.ledgerAfter ?? log.ledgerBefore,
                                               settingsBefore: log.settingsBefore, settingsAfter: log.settingsAfter ?? log.settingsBefore,
                                               keys: config.keys)
        // 数组那几栏空的也照出（读的一方不用分「没有这一栏」和「这一栏是空的」）；可有可无的单格没有就不出。
        var out: [String: AssistantJSON] = [
            "i": .number(Double(log.index)),
            "kind": .string(log.kind),
            "at": .string(KeeperHeadlessSession.stamp(log.clockBefore)),
            "turns": .array(log.turns),
            "model_calls": .array(callJSON),
            "tool_calls": .array(toolCalls),
            "events_delivered": .array(events),
            "presented": .array(presented),
            "previews": .array(log.previews),
            "ledger": ledger,
            "usage": AssistantEvalState.usageJSON(usage),
            "ms": .number(Double(log.ms)),
            "errors": .array(log.errors),
        ]
        if let chose = log.chose { out["chose"] = .string(chose) }
        if let pressed = log.pressed { out["pressed"] = pressed }
        if let after = log.clockAfter { out["clock_after"] = .string(KeeperHeadlessSession.stamp(after)) }
        if !route.isNull { out["route"] = route }
        if let outcome = log.loopOutcome { out["loop_outcome"] = .string(outcome) }
        // W18：`parked` 照旧是一张（几张一起等时是最上面那张）；`parked_cards` 是这一步停着的全部（摆出来的先后，一张时也出）。
        if let first = log.parkedAtEnd.first {
            out["parked"] = parkedJSON(first)
            out["parked_cards"] = .array(log.parkedAtEnd.map(parkedJSON))
        }
        if let settle = log.settle { out["settle"] = settle }
        return .object(out)
    }

    /// 实际发出去的请求 → 走了哪条路。第四轮 W14（RULINGS H4-104）起联网时不再出现 `extract` / `extract_then_tools`（取值留着，旧结果还读得了）。
    static func path(_ routes: [AssistantCloudRequest.Route], brain: String?, deviceCalls: Int) -> String {
        switch brain {
        case "undecided": return routes.isEmpty ? "consent_card" : "tools"
        case "onDevice", "rulesOnly": return deviceCalls > 0 ? "device_model" : "rules"
        default: break
        }
        switch (routes.first, routes.contains(.tools)) {
        case (nil, _): return "rules"
        case (.extract?, false): return "extract"
        case (.extract?, true): return "extract_then_tools"
        case (.tools?, _): return "tools"
        }
    }

    private func parkedJSON(_ id: String) -> AssistantJSON {
        let tool = services.eval.previews.first { $0["preview_id"]?.stringValue == id }?["tool"]
        let kind = services.previews.draftCard(id) != nil ? "draft" : services.previews.confirmCard(id) != nil ? "confirm" : "page"
        return .compact([("preview_id", .string(id)), ("tool", tool), ("card", .string(kind))])
    }

    // MARK: 会话流 → JSON

    fileprivate func fingerprint(_ turn: KeeperChatTurn) -> String {
        var parts = [turn.say?.text ?? ""]
        for block in turn.blocks {
            switch block {
            case .draft(let c): parts.append("\(block.id)|\(c.state)")
            case .confirm(let c): parts.append("\(block.id)|\(c.state)")
            case .consent(let c): parts.append("\(block.id)|\(c.decision?.rawValue ?? "-")")
            default: parts.append(block.id.uuidString)
            }
        }
        return parts.joined(separator: "\n")
    }

    fileprivate func turnFingerprints() -> [UUID: String] {
        var out: [UUID: String] = [:]
        for turn in chat.turns { out[turn.id] = fingerprint(turn) }
        return out
    }

    fileprivate func blockIDs() -> Set<UUID> {
        Set(chat.turns.flatMap { $0.blocks.map(\.id) })
    }

    private func changedTurns(since before: [UUID: String]) -> [AssistantJSON] {
        chat.turns.compactMap { turn in
            if let old = before[turn.id], old == fingerprint(turn) { return nil }
            return turnJSON(turn, isNew: before[turn.id] == nil)
        }
    }

    private func turnJSON(_ turn: KeeperChatTurn, isNew: Bool) -> AssistantJSON {
        .compact([("said", turn.said.isEmpty ? nil : .string(turn.said)),
                  ("say", turn.say.map { .string($0.text) }),
                  ("new", .bool(isNew)),
                  ("blocks", .array(turn.blocks.map { KeeperHeadlessCards.json($0, context: context, lang: config.lang, keys: config.keys) }))])
    }

    private func allCards() -> [AssistantJSON] {
        chat.turns.flatMap { turn in
            turn.blocks.compactMap { block -> AssistantJSON? in
                switch block {
                case .draft, .confirm, .stub: return KeeperHeadlessCards.json(block, context: context, lang: config.lang, keys: config.keys)
                default: return nil
                }
            }
        }
    }

    /// 这一步里新登记的、或状态变了的预览：评测出口那一条 + 卡的样子 + 办成之后的最终值（`final` = 返回给模型的那几格，
    /// 例：`propose_receipt` 的 `receipt` 是存下去的那一张；页上改过的就是改过之后的）。
    private func touchedPreviews(since before: [String: String]) -> [AssistantJSON] {
        services.eval.previews.compactMap { entry -> AssistantJSON? in
            guard let id = entry["preview_id"]?.stringValue else { return nil }
            let status = entry["status"]?.stringValue ?? ""
            if before[id] == status { return nil }
            guard var object = entry.objectValue else { return entry }
            if let before = before[id] { object["status_before"] = .string(before) }
            let draft = services.previews.draftCard(id)
            let confirm = services.previews.confirmCard(id)
            object["surface"] = .string(draft != nil || confirm != nil ? "chat" : "page")
            if let draft { object["card"] = KeeperHeadlessCards.json(.draft(draft), context: context, lang: config.lang, keys: config.keys) }
            if let confirm { object["card"] = KeeperHeadlessCards.json(.confirm(confirm), context: context, lang: config.lang, keys: config.keys) }
            if let outcome = services.previews.outcome(id) {
                if outcome.status.isApplied { object["final"] = .object(outcome.fields) }
                if let error = outcome.error { object["error"] = .string(error) }
                if let record = outcome.recordID { object["record_id"] = .string(AssistantRecordRef.short(record)) }
            }
            return .object(object)
        }
    }

    // MARK: - 小件

    static func kindName(_ step: Step) -> String {
        switch step {
        case .say: return "say"
        case .choose, .chooseIndex: return "choose"
        case .press: return "press"
        case .wait: return "wait"
        case .settle: return "settle"
        }
    }

    /// 本地的分钟：`2026-11-24 14:03`（同展示日志的 `at`）。
    static func stamp(_ date: Date) -> String { AssistantPresenter.stamp(date) }

    private final class Clock: @unchecked Sendable {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    private final class Box<T> {
        var value: T
        init(_ value: T) { self.value = value }
    }

    struct ToolResult: Sendable {
        let id: String
        let content: AssistantJSON
        let isError: Bool
    }

    /// 一步的底稿（办之前拍、办完补；`render` 现拼 JSON，工具调用的返回到 `finish()` 时能补全）。
    @MainActor
    private final class StepLog {
        let index: Int
        let kind: String
        let startCall: Int
        var mainCall: Int
        var endCall: Int
        let startPresented: Int
        var mainPresented: Int
        var endPresented: Int
        let previewsBefore: [String: String]
        let ledgerBefore: KeeperHeadlessLedger.Snapshot
        let settingsBefore: AssistantJSON
        let turnsBefore: [UUID: String]
        /// 这一步自己那句话开办那一刻会话流里已有的块（`markMain` 拍）。
        var blocksAtMain: Set<UUID>
        let clockBefore: Date
        let wallStart: ContinuousClock.Instant
        let deviceModelCallsBefore: Int
        var deviceModelCalls = 0
        var ledgerAfter: KeeperHeadlessLedger.Snapshot?
        var settingsAfter: AssistantJSON?
        var clockAfter: Date?
        var route: AssistantJSON?
        var loopOutcome: String?
        var chose: String?
        var pressed: AssistantJSON?
        var turns: [AssistantJSON] = []
        var previews: [AssistantJSON] = []
        var parkedAtEnd: [String] = []
        /// `settle` 带出来的那一轮：`{round, max_rounds, acted, why?, stopped?, left?, candidates?}`。
        var settle: AssistantJSON?
        /// 按了「付款」卡却没办（预览存储回 `awaiting_user` + 一句原因，卡照旧摆着）：(是不是缺店, 卡上印的候选店)。settle 见到就停。
        var notApplied: (needsShop: Bool, candidates: [String])?
        var ms = 0
        var errors: [AssistantJSON] = []
        private weak var session: KeeperHeadlessSession?

        init(index: Int, kind: String, session: KeeperHeadlessSession) {
            self.index = index
            self.kind = kind
            self.session = session
            startCall = session.recorder.calls.count
            mainCall = startCall
            endCall = startCall
            startPresented = session.services.eval.presented.count
            mainPresented = startPresented
            endPresented = startPresented
            var statuses: [String: String] = [:]
            for entry in session.services.eval.previews {
                if let id = entry["preview_id"]?.stringValue { statuses[id] = entry["status"]?.stringValue ?? "" }
            }
            previewsBefore = statuses
            ledgerBefore = session.snapshotBeforeNextStep()
            settingsBefore = KeeperHeadlessLedger.settings()
            turnsBefore = session.turnFingerprints()
            blocksAtMain = session.blockIDs()
            clockBefore = session.now
            wallStart = ContinuousClock.now
            deviceModelCallsBefore = session.deviceSpy.calls
        }

        /// 这一步自己的那句话从这里开始（之前的是上一句停在卡上、这一步先让它办完的那一截）。
        func markMain() {
            guard let session else { return }
            mainCall = session.recorder.calls.count
            mainPresented = session.services.eval.presented.count
            blocksAtMain = session.blockIDs()
        }

        func error(_ code: String, _ detail: String?) {
            errors.append(.compact([("code", .string(code)), ("detail", detail.map(AssistantJSON.string))]))
        }

        /// `pressed` 里补一格（还没有 `pressed` 就从空对象起）。
        func addPressed(_ key: String, _ value: AssistantJSON) {
            var object = pressed?.objectValue ?? [:]
            object[key] = value
            pressed = .object(object)
        }
    }
}

// MARK: - 记下每一次模型调用（包在传输外面）

/// 包一层传输：每一次请求记下路线、这一次带上的工具返回与事件、回复（或错）、耗时。⛔ 不落盘、不打印（内容只留在内存里，交给评测结果）。
final class KeeperHeadlessRecorder: AssistantTransport, @unchecked Sendable {

    struct Call: Sendable {
        var route: AssistantCloudRequest.Route
        /// 这一次请求最后一条 user 消息里的 `tool_result`（= 这一次才送到模型的工具返回）。
        var sentResults: [KeeperHeadlessSession.ToolResult]
        /// 这一次带上的预览事件（`{"event": "preview_resolved", …}`）。
        var sentEvents: [AssistantJSON]
        /// 开场那条 user 消息里的上下文头（一行 JSON）。
        var contextHeader: AssistantJSON?
        var conversationID: String?
        var messageCount: Int
        var response: AssistantCloudResponse?
        var error: AssistantTransportError?
        /// 墙上的钟，毫秒。
        var ms: Int
        /// 上游原样的 `usage`（W9b：只有文件桥拿得到；转发服务那条路等 S5）。
        var usageRaw: AssistantJSON?
        /// 文件桥对面没办成时回的 `bridge_error` 原文（这一次当「连不上」）。
        var bridgeError: String?

        func json(index: Int) -> AssistantJSON {
            var uses: [AssistantJSON] = []
            for use in response?.toolUses ?? [] { uses.append(.string(use.name)) }
            let text = response.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            return .compact([("call", .number(Double(index))),
                             ("route", .string(route.rawValue)),
                             ("conversation_id", conversationID.map(AssistantJSON.string)),
                             ("messages", .number(Double(messageCount))),
                             ("stop_reason", response.map { .string($0.stopReason.rawValue) }),
                             ("error", error.map { .string(KeeperHeadlessRecorder.errorName($0)) }),
                             ("usage", response.map { AssistantEvalState.usageJSON($0.usage) }),
                             ("usage_raw", usageRaw),
                             ("bridge_error", bridgeError.map(AssistantJSON.string)),
                             ("ms", .number(Double(ms))),
                             ("tool_uses", .array(uses)),
                             ("text", text.flatMap { $0.isEmpty ? nil : .string($0) })])
        }
    }

    private let lock = NSLock()
    private let inner: any AssistantTransport
    private var recorded: [Call] = []

    init(inner: any AssistantTransport) {
        self.inner = inner
    }

    var calls: [Call] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    func send(_ request: AssistantCloudRequest) async throws -> AssistantCloudResponse {
        let last = request.messages.last
        let results = (last.map(AssistantSegment.toolResults(in:)) ?? []).compactMap(KeeperHeadlessRecorder.toolResult)
        var events: [AssistantJSON] = []
        var header: AssistantJSON?
        if last?["role"]?.stringValue == "user" {
            for block in last?["content"]?.arrayValue ?? [] where block["type"]?.stringValue == "text" {
                guard let text = block["text"]?.stringValue, text.hasPrefix("{"), let value = try? AssistantJSON.parse(text) else { continue }
                if value["event"] != nil { events.append(value) } else if header == nil, value["now"] != nil { header = value }
            }
        }
        var call = Call(route: request.route, sentResults: results, sentEvents: events, contextHeader: header,
                        conversationID: request.conversationId, messageCount: request.messages.count, response: nil, error: nil, ms: 0)
        let start = ContinuousClock.now
        do {
            let response = try await inner.send(request)
            call.response = response
            call.usageRaw = (inner as? KeeperHeadlessCallNotes)?.takeCallNotes().usageRaw
            call.ms = KeeperHeadlessRecorder.milliseconds(since: start)
            append(call)
            return response
        } catch {
            call.error = (error as? AssistantTransportError) ?? .malformed
            call.bridgeError = (inner as? KeeperHeadlessCallNotes)?.takeCallNotes().bridgeError
            call.ms = KeeperHeadlessRecorder.milliseconds(since: start)
            append(call)
            throw error
        }
    }

    private func append(_ call: Call) {
        lock.lock(); defer { lock.unlock() }
        recorded.append(call)
    }

    static func milliseconds(since start: ContinuousClock.Instant) -> Int {
        let d = start.duration(to: ContinuousClock.now)
        return Int(d.components.seconds * 1000) + Int(d.components.attoseconds / 1_000_000_000_000_000)
    }

    /// `tool_result` 块 → (id, 返回, 出错没有)。返回是规范写法的字符串，读回 JSON（读不了就原样字符串）。
    static func toolResult(_ block: AssistantJSON) -> KeeperHeadlessSession.ToolResult? {
        guard block["type"]?.stringValue == "tool_result", let id = block["tool_use_id"]?.stringValue else { return nil }
        let raw = block["content"]
        var content: AssistantJSON = raw ?? .null
        if let text = raw?.stringValue, let parsed = try? AssistantJSON.parse(text) { content = parsed }
        return KeeperHeadlessSession.ToolResult(id: id, content: content, isError: block["is_error"]?.boolValue ?? false)
    }

    static func errorName(_ error: AssistantTransportError) -> String {
        switch error {
        case .notConfigured: return "not_configured"
        case .offline: return "offline"
        case .unauthorized: return "unauthorized"
        case .handshakeCooldown: return "handshake_cooldown"
        case .quotaExceeded: return "quota_exceeded"
        case .contextTooLarge: return "context_too_large"
        case .busy: return "busy"
        case .server(let status): return "server_\(status)"
        case .malformed: return "malformed"
        case .cancelled: return "cancelled"
        case .consentWithdrawn: return "consent_withdrawn"
        case .subscriptionRejected: return "subscription_rejected"
        case .subscriptionDeviceLimit: return "subscription_device_limit"
        case .subscriptionPeriodQuotaExceeded: return "subscription_period_quota_exceeded"
        case .consentRegionChanged: return "consent_region_changed"
        }
    }
}

// MARK: - 端侧那只模型数一数被问了几次（没联网时分「规则」和「模型那几跳」）

@MainActor
final class KeeperHeadlessModelSpy: KeeperModelPort {
    private let inner: KeeperModelPort
    private(set) var calls = 0

    init(_ inner: KeeperModelPort) { self.inner = inner }

    func route(_ text: String, names: [String], runtime: AssistantRouterRules.RuntimeNames) async -> AssistantRoute {
        calls += 1
        return await inner.route(text, names: names, runtime: runtime)
    }

    func sentence(_ text: String, manager: TransactionManager, homeCurrency: String) async throws -> LedgerSentenceDraft {
        calls += 1
        return try await inner.sentence(text, manager: manager, homeCurrency: homeCurrency)
    }

    func query(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerQuery {
        calls += 1
        return try await inner.query(text, manager: manager, today: today)
    }

    func edit(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerEditRequest {
        calls += 1
        return try await inner.edit(text, manager: manager, today: today)
    }

    func capability(_ text: String, allKeys: [String], runtime: AssistantRouterRules.RuntimeNames) async -> String? {
        calls += 1
        return await inner.capability(text, allKeys: allKeys, runtime: runtime)
    }
}

#endif
