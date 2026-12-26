//
//  KeeperBridge.swift
//  finance · v7 导航壳（P1-N，简报 N-shell 6；契约 §4 的消费侧）；AI 接口批 A3 改（契约 docs/v7/ai/AI-CONTRACTS.md §0）
//
//  掌柜条 ↔ 掌柜的中转。壳只认协议：引擎（`any KeeperEngineProtocol`）和听写（`any KeeperDictating`）都是**可注入**的，
//  启动时 `RootComposition.wire` 注入 `KeeperEngine.shared` 与 `SpeechDictation()`（单测注入假的）。
//
//  一句话怎么走（`submit`）：
//  · **有会话编排（`conversation`，F5）、又不在新手引导里** → 整句转给 `KeeperConversation.submit`（切到掌柜频道、同意卡、选大脑、
//    回法 → 会话流里的块，都在那边）。这是 AI 接口批之后的正路。
//  · **没有会话编排（F5 接线之前、单测），或者在新手引导里（`router.onboarding != nil`，RULINGS E4：54 的掌柜条不改道、
//    不进会话流）** → 老路：问引擎、按回法走（`route`）：
//    · `.draft(d, keeperLine)` → 当前频道 push `.shopPay(shopID: d.shopID, draft: d)`（07 掌柜带路）；掌柜那句记在
//      `keeperLine(for: d)`，07 屏的 STKeeperBubble 读它。⛔ 不落库，付款那一下 U2 才写。
//    · `.answer` / `.followUp` → 去 CH·04 掌柜频道根页，这一问一答留在 `lastExchange`。
//    · `.proposal(p)` → `present(.keeperConfirm(p))`（改账 / 设电力的确认弹层），按「好」走 `apply`、按「算了」走 `cancel`。
//    · `.say(s)` → 掌柜在条上说这一句（占位字的位置），用户一打字就清掉。
//    · `.unavailable` → 条上说「掌柜不在，点店面进店」（**不再置灰**：见下）。
//    老路说的每一句也记进会话流（`KeeperChat`，掌柜频道画它；引导里不记）：答案 / 追问 / 一句话照 `KeeperChatMapper` 的写法，
//    草稿留掌柜带路那句，提案留一句 +「看一眼确认小票」，按了之后换成回执行 / 没办 / 没办成。
//    老路第一次说话时把会话流里的钮（贴纸、卡底、回执上的「撤销」）接到老路上（`installLegacyChatActions`）——
//    有会话编排时⛔ 不接（那是 F5 的事）。
//  可用性（契约 §0.2，A3 改的判据）：规则先走（fix10），端侧模型没就绪也能答规则句 ⇒ **有引擎或会话编排就亮**，
//  只有两样都没有时置灰。`KeeperEngineProtocol.isAvailable` 不再拿来置灰掌柜条。
//  夹具模式（`-v7Fixture mockup`）条照稿图摆成可用的样子（稿里的条全是亮的），真按下去照引擎的回法走。
//

import Foundation
import Observation
import SwiftData

/// 掌柜条麦克风的听写（E7 的 `SpeechDictation` 形状；`EngineWiring.swift` 里一行 `extension SpeechDictation: KeeperDictating {}` 接上）。
@MainActor protocol KeeperDictating: AnyObject {
    var transcript: String { get }
    var isListening: Bool { get }
    func start() async throws
    func stop()
}

/// 一问一答（老路的 `.answer` / `.followUp`）。
struct KeeperExchange {
    let id = UUID()
    let said: String
    let outcome: KeeperOutcome
    let at: Date
}

@Observable @MainActor
final class KeeperBridge {

    // MARK: - 注入点

    /// 掌柜引擎（E7）。换了就重新看一次可不可用。
    @ObservationIgnored var engine: (any KeeperEngineProtocol)? {
        didSet { refreshAvailability() }
    }
    /// 会话编排（F5；`RootComposition.wire` 注入）。有它就整句转过去（新手引导里除外）；没有 = 老路。
    @ObservationIgnored var conversation: KeeperConversation? {
        didSet { refreshAvailability() }
    }
    /// 听写（E7 的 SpeechDictation）。没有 = 麦克风钮不响应。
    @ObservationIgnored var dictation: (any KeeperDictating)?
    /// 老路往哪段会话流里记（App 里是 `KeeperChat.shared`；单测注入自己的一段）。
    @ObservationIgnored let chat: KeeperChat

    // MARK: - 状态（壳和屏幕组读）

    /// 掌柜条可不可用（不可用 = 置灰、不能输入）。有引擎或会话编排就可用。
    private(set) var isAvailable = false
    /// 正在等掌柜回话。
    private(set) var isBusy = false
    /// 正在听写。
    private(set) var isListening = false
    /// 掌柜在条上说的一句（`.say` / `.unavailable` / 听写开不了）；nil = 显示平常的占位字。
    private(set) var line: String?
    /// 某一页要换占位字（25 日元街「跟掌柜说一句：一兰 1180」）：那一页 onAppear 设、onDisappear 清。
    var placeholderOverride: String?
    /// 最近一问一答（老路的 `.answer` / `.followUp` 时设）。
    private(set) var lastExchange: KeeperExchange?

    /// 稿图模式：没有引擎也摆成可用的样子（只影响外观）。
    @ObservationIgnored let presentsAsAvailable: Bool
    @ObservationIgnored private var draftLines: [ReceiptDraft: String] = [:]
    @ObservationIgnored private var listenTask: Task<Void, Never>?
    /// 老路摆过的确认小票：去向 + 它在会话流里的那一轮（按了之后把「看一眼确认小票」换成结果）。
    @ObservationIgnored private var proposals: [UUID: LegacyProposal] = [:]

    init(engine: (any KeeperEngineProtocol)? = nil, presentsAsAvailable: Bool = false, chat: KeeperChat? = nil) {
        self.engine = engine
        self.presentsAsAvailable = presentsAsAvailable
        self.chat = chat ?? .shared
        refreshAvailability()
    }

    // MARK: - 文案

    /// 没有掌柜时条上那一句（简报 N-shell 6）。
    static var outLine: String { L("掌柜不在，点店面进店", "The Keeper is out, tap a shop to enter") }
    /// 账本库这次没打开（降级）时条上那一句：这一趟记的东西都存不住，叫他完全退出再开一次（所有者定的字）。
    static var degradedLine: String {
        L("账本这次没打开，现在记的东西存不住。完全退出 App 再打开试试。",
          "Ledger didn't open. Entries won't save. Quit and reopen the app.")
    }
    /// 平常的占位字（kit.js aibar 的默认 ph；英文照 i18n-en-1.js「跟掌柜说一句：星巴克 #」；2026-12-16 起 App 里的例句换成「咖啡 32」，稿图不改（RULINGS 第 225 条））。
    static var defaultPlaceholder: String { L("跟掌柜说一句：咖啡 32", "Tell the Keeper: Coffee 32") }
    /// 掌柜在想时的占位字（稿图 167，UI-SPEC §3.23；英文照 i18n-en-8.js）。
    static var thinkingPlaceholder: String { L("掌柜在想 · 点右边的方块停下", "Tap the square to stop") }

    /// 掌柜在想（第四轮 W7b · 稿图 167–170）：会话流里有一轮在「在想」—— 从这一句发出去，到这一轮有了结果（卡、回执、一句话）为止。
    /// 这时掌柜条右边那一格是「停」，条里照样能打字，只是这一句没完之前发不出去（168）。读的是会话流（贴纸、「再试一次」发出去的也算）。
    var isThinking: Bool { chat.turns.contains { $0.isThinking } }

    /// 条上现在该摆的字（稿图模式没引擎也摆平常的占位字，同稿图）。
    /// 顺序：在想 → 掌柜那一句 → 账本库没打开（降级，`degradedLine`）→ 掌柜不在 → 页面换的 / 平常的。
    /// 降级那一档和「麦克风没开，打字也行」是同一个槽：用户一打字就被输入框盖住，清空后又回来。
    var placeholder: String {
        if isThinking { return Self.thinkingPlaceholder }
        if let line { return line }
        if LedgerStoreHealth.isDegraded { return Self.degradedLine }
        guard showsAvailable else { return Self.outLine }
        return placeholderOverride ?? Self.defaultPlaceholder
    }

    /// 条上此刻摆的是不是降级那一句（`degradedLine`）：**当且仅当** `placeholder` 返回的就是它 ——
    /// 不在想、没有掌柜那一句（`line == nil`）、并且降级。别的档（在想 / 掌柜那一句 / 页面换的 / 平常 / 掌柜不在）一律为假。
    /// 壳把它交给 `STKeeperBar.placeholderWraps`：只有这一句允许折行（最多三行）；别的提示照旧一行、放不下就裁。
    var placeholderWraps: Bool { showsDegradedLine }

    /// 条上此刻摆的是不是降级那一句 —— 警告档（所有者答题 184-A · 稿图 208）：壳把它交给 `STKeeperBar.isWarning`，
    /// 占位字换黑字、条的硬影换橙色。判据同 `placeholderWraps`（当且仅当摆的就是降级那一句）；两个分开写是因为稿图里折行（`.note`）和警告（`.warn`）是两件事，
    /// 以后别的提示要折行时不该顺带变黑、变橙。不降级时恒为假 ⇒ 条一个像素不动。
    var placeholderIsWarning: Bool { showsDegradedLine }

    /// `placeholder` 此刻返回的就是降级那一句：不在想、没有掌柜那一句、并且降级（`placeholder` 的前三档的反面）。
    private var showsDegradedLine: Bool { !isThinking && line == nil && LedgerStoreHealth.isDegraded }

    /// 掌柜条显示成可用（亮）还是置灰。
    var showsAvailable: Bool { isAvailable || presentsAsAvailable }

    /// 可用性的判据（契约 §0.2）：有引擎或会话编排就亮 —— 规则先走，端侧模型没就绪也能答规则句（fix10），
    /// 要模型的那几句由回法自己说（老路「掌柜不在」/ 新路「这句要联网才答得了」）。回前台、换引擎时重新看一次。
    func refreshAvailability() {
        isAvailable = engine != nil || conversation != nil
        if isAvailable, line == Self.outLine { line = nil }
    }

    /// 用户开始打字：掌柜那一句让位。
    func userIsTyping() {
        if line != nil { line = nil }
    }

    /// 掌柜在条上说一句（壳以外的人也能用，例：交接过期的那一句）。
    func say(_ text: String) {
        line = text
    }

    /// 07 屏读：这份草稿是掌柜带来的话，掌柜那句是什么。
    func keeperLine(for draft: ReceiptDraft) -> String? {
        draftLines[draft]
    }

    // MARK: - 说一句

    /// 这一句走不走会话编排（新路）：有 `conversation`、又不在新手引导里（RULINGS E4）。
    func forwardsToConversation(router: AppRouter) -> Bool {
        conversation != nil && router.onboarding == nil
    }

    /// 掌柜条回车 / → 钮、90 屏的例句、深链 `keeper?say=`。
    /// 掌柜在想的时候发不出去（第四轮 W7b · 稿图 168）：字原样留在条里（`router.keeperText` 不清），不排队、不自动发；
    /// 这一句完了（或者点了停）右边变回箭头，自己点发送。
    func submit(_ text: String, router: AppRouter, context: ModelContext) async {
        let said = ST.straightQuotes(text.trimmingCharacters(in: .whitespacesAndNewlines))   // 听写 / 智能标点打出的弯引号先统一成直的，规则认「Nando's」才稳
        guard !said.isEmpty, !isBusy, !isThinking else { return }
        if isListening { stopListening(router: router) }
        if let conversation, forwardsToConversation(router: router) {
            line = nil
            router.keeperText = ""
            isBusy = true
            await conversation.submit(said, router: router, context: context)
            isBusy = false
            return
        }
        guard let engine else {
            route(.unavailable, said: said, router: router)
            return
        }
        if conversation == nil { installLegacyChatActions(router: router, context: context) }
        let turn = recordsTurns(router) ? chat.begin(said: said) : nil
        turn?.isThinking = true
        isBusy = true
        let outcome = await engine.handle(said, context: context)
        isBusy = false
        turn?.isThinking = false
        route(outcome, said: said, router: router, turn: turn)
    }

    /// 掌柜的回法 → 壳的动作（老路；单测直接调）。
    func route(_ outcome: KeeperOutcome, said: String, router: AppRouter) {
        let turn = (engine != nil && recordsTurns(router)) ? chat.begin(said: said) : nil
        route(outcome, said: said, router: router, turn: turn)
    }

    /// 老路记不记会话流：新手引导里不记（RULINGS E4：54 不进会话流）。
    private func recordsTurns(_ router: AppRouter) -> Bool { router.onboarding == nil }

    private func route(_ outcome: KeeperOutcome, said: String, router: AppRouter, turn: KeeperChatTurn?) {
        let lang = AppLanguage.current
        switch outcome {
        case .draft(let draft, let keeperLine):
            draftLines[draft] = keeperLine
            turn?.say = KeeperSay(keeperLine)
            line = nil
            router.keeperText = ""
            router.pushCarried(.shopPay(shopID: draft.shopID, draft: draft))   // 两格时压进掌柜栈、开在 App 格（Duo 契约 §3.2，G1-3）
        case .answer(let answer):
            if let turn { KeeperChatMapper.answer(answer, to: turn, lang: lang) }
            showExchange(outcome, said: said, router: router)
        case .followUp(let question, let chips):
            if let turn { KeeperChatMapper.followUp(question, chips: chips, to: turn, lang: lang) }
            showExchange(outcome, said: said, router: router)
        case .proposal(let proposal):
            if let turn { pendProposal(proposal, in: turn, lang: lang) }
            line = nil
            router.keeperText = ""
            router.present(.keeperConfirm(proposal))
        case .say(let text):
            if let turn { KeeperChatMapper.say(text, to: turn) }
            line = text
            router.keeperText = ""
        case .unavailable:
            turn?.say = KeeperSay(Self.outLine)
            line = Self.outLine
            router.keeperText = ""
        case .present:
            // 摆卡 / 去某页（F5 加的一档）只有 `KeeperEngine.reply`（新路）给；老路走 `handle`，到不了这里。
            router.keeperText = ""
        }
    }

    private func showExchange(_ outcome: KeeperOutcome, said: String, router: AppRouter) {
        lastExchange = KeeperExchange(said: said, outcome: outcome, at: StreetClock.now())
        line = nil
        router.keeperText = ""
        router.showKeeperChat()             // 两格时右格不动（Duo 契约 §3.2，Q2）
    }

    // MARK: - 老路的确认弹层（`KeeperConfirmSheet` 调）

    /// 一张确认小票（老路）后来怎么样了。
    enum ProposalState: Equatable {
        /// 摆出来了，还没答。
        case pending
        /// 按了「好」，写成了：那条回执的 id（会话流里换成回执行，带「撤销」）。
        case applied(recordID: UUID)
        /// 按了「算了」。
        case cancelled
        /// 按了「好」但没写成：给用户看的一句。
        case failed(String)
    }

    private struct LegacyProposal {
        var state: ProposalState
        weak var turn: KeeperChatTurn?
        var picksID: UUID?
    }

    func state(of proposal: KeeperProposal) -> ProposalState {
        proposals[proposal.id]?.state ?? .pending
    }

    /// 老路摆了确认弹层：会话流里留一句 +「看一眼确认小票」（点了再弹一次）。
    private func pendProposal(_ proposal: KeeperProposal, in turn: KeeperChatTurn, lang: String) {
        let summary = proposal.summary(lang: lang)
        turn.say = KeeperSay(L("\(summary)。确认小票摆好了，看一眼再按「好」。",
                               "\(summary). The confirm slip is ready; check it, then tap OK.", lang),
                             bold: [summary])
        let picks = KeeperPicksModel([KeeperChip(L("看一眼确认小票", "See the confirm slip", lang),
                                                 target: .sheet(.keeperConfirm(proposal)))])
        turn.add(.picks(picks))
        proposals[proposal.id] = LegacyProposal(state: .pending, turn: turn, picksID: picks.id)
    }

    /// 确认弹层按「好」：交给掌柜引擎写（E7 `apply`），写成了会话流里那一轮换成回执行，返回那条回执。
    /// 不在 CH·04 时掌柜在条上说一句写成了（别的频道看不见会话流）。
    @discardableResult
    func apply(_ proposal: KeeperProposal, router: AppRouter, context: ModelContext) throws -> ChangeRecord {
        guard let engine else {
            resolve(proposal, .failed(Self.outLine))
            throw KeeperNotWiredError()
        }
        do {
            let record = try engine.apply(proposal, context: context)
            resolve(proposal, .applied(recordID: record.id), record: record, context: context)
            if !router.keeperChannelInFront {       // 两格时掌柜对话常驻，不用说（Duo 契约 §3.2；一格时判据逐字不变）
                say(L("改好了，在回执里能撤销", "Done. You can undo it in History"))
            }
            return record
        } catch {
            resolve(proposal, .failed(KeeperConfirmModel.failureLine(error)))
            throw error
        }
    }

    /// 确认弹层按「算了」：什么都不写，会话流里那一轮换成「没办」。已经写成的那张不会被改回去。
    func cancel(_ proposal: KeeperProposal) {
        if case .applied? = proposals[proposal.id]?.state { return }
        resolve(proposal, .cancelled)
    }

    private func resolve(_ proposal: KeeperProposal, _ state: ProposalState, record: ChangeRecord? = nil,
                         context: ModelContext? = nil) {
        var entry = proposals[proposal.id] ?? LegacyProposal(state: .pending, turn: nil, picksID: nil)
        entry.state = state
        proposals[proposal.id] = entry
        guard let turn = entry.turn else { return }
        let lang = AppLanguage.current
        let stub = Self.legacyStub(proposal, state: state, record: record, context: context, lang: lang)
        if case .cancelled = state { turn.say = KeeperSay(KeeperChatCopy.declined(lang)) }
        if case .failed(let line) = state { turn.say = KeeperSay(line) }
        if case .applied = state { turn.say = nil }
        if let stub {
            if let picksID = entry.picksID { turn.replace(picksID, with: .stub(stub)) } else { turn.add(.stub(stub)) }
            entry.picksID = stub.id
            proposals[proposal.id] = entry
        }
    }

    /// 老路的确认小票了结之后那一行（稿图 74–76 的回执卡 / 没办 / 没办成）。
    static func legacyStub(_ p: KeeperProposal, state: ProposalState, record: ChangeRecord?, context: ModelContext?,
                           lang: String) -> KeeperStubModel? {
        let summary = p.summary(lang: lang)
        switch state {
        case .pending:
            return nil
        case .applied(let recordID):
            let title = record.map { L(zh: $0.titleZh, en: $0.titleEn, lang) } ?? summary
            let at = record.map { KeeperFormat.clock($0.at) }
            let sub = at.map { L("\($0) · 掌柜做的", "\($0) · by the Keeper", lang) }
            var link: KeeperLinkTarget?
            if let record, let context {
                switch HistoryModel.destination(for: record, context: context) {
                case .route(let r)?: link = .route(r, channel: nil)
                case .channel(let c)?: link = .channel(c)
                case nil: link = .route(.history, channel: nil)
                }
            }
            let stamp: String
            if case .delete = p.kind { stamp = KeeperChatCopy.stampDeleted(lang) } else { stamp = KeeperChatCopy.stampEdited(lang) }
            return KeeperStubModel(stamp: stamp, title: title, sub: sub, recordID: recordID, style: .done, link: link)
        case .cancelled:
            return KeeperStubModel(stamp: KeeperChatCopy.stampNotDone(lang), title: summary,
                                   sub: KeeperChatCopy.youTappedCancel(lang), style: .off)
        case .failed(let line):
            return KeeperStubModel(stamp: KeeperChatCopy.stampFailed(lang), title: summary, sub: line, style: .fail)
        }
    }

    // MARK: - 老路：会话流里的钮

    /// 老路第一次说话时把会话流的钮接到老路上：贴纸 / 例句 →「再说一句」（`submit`）、卡底 / 去处条 / 回执行 → push / 切频道 / 开弹层、
    /// 回执行的「撤销」→ `HistoryEngine.undo`。草稿卡 / 确认小票 / 同意卡的钮老路不摆，不接。
    /// ⛔ 有会话编排时不接（`KeeperChatActions` 的闭包归 F5，契约 §2.18）。
    func installLegacyChatActions(router: AppRouter, context: ModelContext, actions: KeeperChatActions? = nil) {
        guard conversation == nil else { return }
        let actions = actions ?? .shared
        actions.perform = { [weak self, weak router] target in
            guard let self, let router else { return }
            self.performLegacy(target, router: router, context: context)
        }
        actions.undo = { [weak self] recordID in
            // 桥不在了（单测里的桥用完就放）就什么都不做，同「没接」；那条结构上就撤不了（撤过 / 不可撤）同样不动（视图本来就不画钮）。
            guard let self, let record = HistoryEngine.record(id: recordID, context: context), HistoryEngine.canUndo(record) else { return }
            // FX-E：先问判定（之后又改过、欠条收过钱 ⇒ 一行不写），撤不了、或撤的时候出了别的错（存不下去），都往那张回执卡所在的一轮
            // （找不到 = 最后一轮）追加一行〔没办成〕「撤销 · 那条回执」+ 原因 —— 原来 `try?` 吞掉，按了没反应。
            let lang = AppLanguage.current
            let reason: String
            if let refusal = HistoryEngine.undoRefusal(record, context: context) {
                reason = refusal.text(lang)
            } else {
                do {
                    _ = try HistoryEngine.undo(record, context: context)
                    return
                } catch {
                    reason = AssistantPreviewStore.failureLine(error, lang: lang)
                }
            }
            let turn = self.chat.stubLocation(recordID: recordID)?.turn ?? self.chat.turns.last
            turn?.add(.stub(KeeperStubCopy.undoRefused(recordTitle: L(zh: record.titleZh, en: record.titleEn, lang), reason: reason, lang: lang)))
        }
    }

    /// 老路执行一个去处（`KeeperChatActions.perform`）。⛔ 不走深链（会清栈、收弹层）：只用 `go` / `push` / `present`。
    func performLegacy(_ target: KeeperLinkTarget, router: AppRouter, context: ModelContext) {
        switch target {
        case .route(let route, let channel):
            if let channel {
                router.go(channel)
                router.push(route)
            } else {
                router.pushCarried(route)           // 没点名频道 = 会话流里掌柜带去的页：两格时压进掌柜栈、开在 App 格（Duo 契约 §3.2，G1-3）
            }
        case .channel(let channel):
            router.go(channel)
        case .sheet(let sheet):
            router.present(sheet)
        case .ledgerDay(let dayKey):
            AssistantPrefill.ledgerOpenDay = dayKey
            router.go(.ledger)
        case .say(let text), .retry(let text):
            router.keeperText = text
            Task { await self.submit(text, router: router, context: context) }
        case .consent:
            break
        }
    }

    // MARK: - 停（第四轮 W7b · 稿图 167–170）

    /// 掌柜条上的「停」：叫停正在办的那一句（`KeeperConversation.stopCurrentTurn`）。条里的字不动。
    /// 没有会话编排（老路 / 新手引导）= 什么都不做（老路那一跳是端侧引擎，停不下来）。
    func stop() {
        _ = conversation?.stopCurrentTurn()
    }

    // MARK: - 麦克风

    /// 听写开不了时掌柜条上说的那句。这台手机不支持本机听写（`SpeechDictation.DictationError.onDeviceUnavailable`）⇒ 专门一句；
    /// 其余（没给权限、识别器不可用、音频引擎起不来、别的错）⇒ 原来那句「麦克风没开」。
    /// 「不支持在本机听写」这句是暂定的，待设计过目（稿图里没有这一档）。
    static func dictationFailureLine(_ error: Error, lang: String = AppLanguage.current) -> String {
        if let failure = error as? SpeechDictation.DictationError, failure == .onDeviceUnavailable {
            return L("这台手机不支持在本机听写，打字也行", "This phone can't dictate on-device, typing works too", lang)
        }
        return L("麦克风没开，打字也行", "Mic is off, typing works too", lang)
    }

    /// mic 钮：没在听 → 开始听写（字边说边进掌柜条）；在听 → 停，字留在条里等你按 →。
    func toggleListening(router: AppRouter) {
        guard let dictation else { return }
        if dictation.isListening || isListening {
            stopListening(router: router)
            return
        }
        listenTask?.cancel()
        listenTask = Task { @MainActor [weak self] in
            do {
                try await dictation.start()
            } catch {
                self?.line = KeeperBridge.dictationFailureLine(error)
                return
            }
            guard let self else { return }
            self.line = nil
            self.isListening = true
            // 听写对象是 ObservableObject（E7），这里不订阅它：听写期间每 0.1 秒把字抄进掌柜条，停了就收。
            while dictation.isListening, !Task.isCancelled {
                router.keeperText = dictation.transcript
                try? await Task.sleep(for: .milliseconds(100))
            }
            router.keeperText = dictation.transcript
            self.isListening = false
        }
    }

    private func stopListening(router: AppRouter) {
        guard let dictation else { isListening = false; return }
        dictation.stop()
        listenTask?.cancel()
        listenTask = nil
        router.keeperText = dictation.transcript
        isListening = false
    }
}
