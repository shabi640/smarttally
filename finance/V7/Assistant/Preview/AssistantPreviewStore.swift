//
//  AssistantPreviewStore.swift
//  finance · v7 AI 接口批 · 预览与确认（契约 docs/v7/ai/AI-CONTRACTS.md §2.12；骨架由总控建，实现归单元 C1）
//
//  规格 §6：模型只能**提议**，写入发生在用户在 App 自己的确认界面上按下去的那一刻，由 App 自己落库。
//  这里就是那一刻的落点 —— 规格里的 `app.resolve_preview`（§6.3），它不是工具，模型调不到。
//
//  一个预览的一生：
//    1. `propose_*`（或掌柜引擎的草稿 / 提案）校验通过 → `register`：存下「按了好要做什么」（一个闭包）、发一个不透明的
//       一次性 id（`p_81`，只在内存里），把草稿卡 / 确认小票摆进会话流（`attach` 把卡挂上来）；
//    2. 画在聊天里的那几种：工具调用 `wait` 等用户按（最多 4 分钟）；
//       用手动页面办的那几种（开店、加改账单、存取金库、结账日、保修、单张欠条）：不等，立刻回 `awaiting_user`；
//    3. 用户按了 → `resolve`：`approve` 跑那个闭包、`decline` 什么都不做、`expire` 作废；同一个 id 只生效一次；
//       卡的 `state` / `outcome` 跟着变（视图把这一轮收成回执卡 / 没办 / 没办成 / 过期）；
//    4. 4 分钟没按：`wait` 回 `awaiting_user`，掌柜说「摆好了，你看一眼再按。」；预览再留 10 分钟，后来按了照常落库，
//       结果作为一行事件（`{"event": "preview_resolved", …}`）在**下一次**请求里带给模型（`drainEvents`）；到点没按 → `expired`。
//  每个预览在评测出口 `/assistant/previews[]` 里有一条（规格 §8.1）。
//
//  靠结构保证、不靠提示词的三条（规格 §6.4，C1 的单测逐条守）：
//  · `propose_*` 没有 `confirmed: true` 这类参数；用户在聊天里打「好的确认」不算数；
//  · 预览生成之后对象又被改过（金额、存在与否）⇒ 拒绝落库，回 `failed` + 原因，不自动重试（`apply` 自己比对后抛 `AssistantPreviewFailure`）；
//  · 没按之前一个字节都不写（`register` 只存闭包，`resolve(.approve)` 才跑它）。
//
//  C1 在契约签名之外加的（都是带默认值的加法，契约里的调用照样编得过；细节见 docs/v7/ai/C1-NOTES.md ③）：
//  · `register` 多三个可选参数 `turn` / `lang` / `say`：掌柜引擎那条路（没有模型来写答句）由登记方给一个「了结之后掌柜说什么」的回调，
//    存储在每次状态变化（含 4 分钟那一声提醒）时把这一轮的 `say` 换掉；带工具那条路不给（答句是模型拿到 `status` 之后写的）；
//  · `AssistantPreviewOutcome.stub`：办成之后回执卡上那一行的字（不进返回给模型的 JSON）；
//  · 时钟与定时器可注入（`clock` / `timer`），4 分钟 / 10 分钟都在 `expireDue(now:)` 里按时间判，单测推时钟、不真等；
//  · `approve` / `decline` / `editRoute` / `pagePaid`：草稿卡与确认小票的钮、「改一下」去进店页再付款的回报（`AssistantPreviewDraft.swift`）；
//  · `expect` / `pagePreviews(matching:)`：给 C3「在手动页面办成 → 回到聊天」留的口子；`assistantRecordIDs`：`propose_undo` 的 `last`。
//
//  FX-B（复审 R1 的修复）加的：`AssistantPreviewOutcome.recordIDs` + `undoGroup(containing:)`（回执卡「撤销」一次撤这次记下的全部回执，R1-3，
//  执行在 `AssistantPreviewUndo.swift`）；`onSettle`（了结时收拾预填槽，R1-7）；`settlePaidOnPage`（卡过期之后在进店页上付了款照实了结，R1-8）。
//  第四轮 W3（审查清单 D8 ③）：登记的那一刻 = `max(调用方给的 now, clock())` —— 4 分钟 / 10 分钟从卡摆出来算，不从这一句话开头算。
//  第五批 W18（RULINGS H5-112）：一步里几张卡一次全摆出来 —— 工具循环执行工具时开 `deferringWaits`，工具里的 `wait` 先不等、回占位；
//  一步摆完了工具循环调 `waitAll` 几张一起等（各按各的、先后随意，几张都有了结果才回）。不经过工具循环的 `wait` 一个字没变。
//

import Foundation

/// 预览的去向（规格 §6.2 第 3 步的表 + `invalid` / `expired`）。rawValue = 返回给模型的 `status`。
enum AssistantPreviewStatus: String, Sendable {
    /// 用户按了「好 / 付款 / 保存」，写成了。
    case applied
    /// 用户点「改一下」到页上改了再保存：返回里是**最终值**。
    case editedApplied = "edited_applied"
    /// 用户按了「算了」或返回。
    case declined
    /// 4 分钟没动，或者这种预览本来就是带去手动页面办的。
    case awaitingUser = "awaiting_user"
    /// 提议本身不合法（金额为 0、指到两张、日期在未来）：什么都没摆。
    case invalid
    /// 按了，但落库失败（对象已被改、撞车）。
    case failed
    /// 摆了太久作废。
    case expired

    /// 办成了（含页上改过再存）。
    var isApplied: Bool { self == .applied || self == .editedApplied }
}

/// 用户在确认界面上的那一下（规格 §6.3 `app.resolve_preview` 的 `decision`）。
enum AssistantPreviewDecision: String, Sendable {
    case approve, decline, expire
}

/// 办成之后回执卡上那一行（稿图 74–76 的 `stub`）。字由登记方在 `apply` 里拼好；视图只画。
struct AssistantPreviewStub: Hashable, Sendable {
    /// 章上的字（`KeeperChatCopy.stampLogged` …）。
    var stamp: String
    var title: String
    var sub: String?
    /// 右边的「+1 章」（有才贴）。
    var gain: String?
    /// 点这一行去哪张小票；nil = 去回执页（有回执时）。
    var receiptID: UUID?
    /// 「已撤」那一行（稿图 98，N4）：撤回去的是哪条回执 —— 进 `KeeperStubModel.undid`，点它去那条回执改的那样东西。
    var undid: UUID?
    /// 标题里夹的方向标（牵涉欠条的回执，N5）；有它时 `title` 是整句的纯字。
    var titleTag: KeeperStubTitleTag?
    /// 小字里要加粗的那几段（第六轮 R6B：不是主币种的回执，时刻后面那截「JPY 日元」）；空 = 一整句灰字。
    var subBold: [String]

    init(stamp: String, title: String, sub: String? = nil, gain: String? = nil, receiptID: UUID? = nil, undid: UUID? = nil,
         titleTag: KeeperStubTitleTag? = nil, subBold: [String] = []) {
        self.stamp = stamp
        self.title = title
        self.titleTag = titleTag
        self.subBold = subBold
        self.sub = sub
        self.gain = gain
        self.receiptID = receiptID
        self.undid = undid
    }
}

/// 一次了结的结果。`fields` 并进返回给模型的对象里（`changed` / `receipt` / `record_id` / `count` …，各接口自己定）。
struct AssistantPreviewOutcome: Hashable, Sendable {
    var status: AssistantPreviewStatus
    var fields: [String: AssistantJSON]
    /// 写成时那条回执（回执卡上的「撤销」用）；不进回执的（开关、主币种）和本身撤不了的（「撤销了 …」）= nil。
    var recordID: UUID?
    /// 这一次办成记下的**全部**回执，先记的在前（`recordID` 是第一条）。草稿卡付款时顺手学的规则、一次改几样的后几样、
    /// AA 草稿上的税 / 保都在这里；回执卡上的「撤销」按倒序把它们一起撤（FX-B · R1-3，口径同 08 屏 `ReceiptWriter.undoPayment`）。
    /// 不给 = 只有 `recordID` 那一条（或没有）。不进 `json`。
    var recordIDs: [UUID]
    /// `failed` 时给用户和模型看的一句原因。
    var error: String?
    /// 办成之后回执卡上那一行（C1 加的；不进 `json`）。nil = 存储拿卡的标题拼一行。
    var stub: AssistantPreviewStub?

    init(_ status: AssistantPreviewStatus, fields: [String: AssistantJSON] = [:], recordID: UUID? = nil, recordIDs: [UUID]? = nil,
         error: String? = nil, stub: AssistantPreviewStub? = nil) {
        self.status = status
        self.fields = fields
        self.recordID = recordID
        self.recordIDs = recordIDs ?? recordID.map { [$0] } ?? []
        self.error = error
        self.stub = stub
    }

    /// 返回给模型的那一个对象：`{"preview_id": …, "status": …, …fields, "error"?: …}`。
    func json(previewID: String) -> AssistantJSON {
        var out = fields
        out["preview_id"] = .string(previewID)
        out["status"] = .string(status.rawValue)
        if let error { out["error"] = .string(error) }
        return .object(out)
    }
}

/// `apply` 里不肯落库时抛它：一句给用户和模型的原因。
/// `changedAfterPreview` = 对象在预览之后被改过 / 不在了（回执卡小字印「小票在预览之后变了 · 没有自动重试」）。
struct AssistantPreviewFailure: Error, Equatable {
    var message: String
    var changedAfterPreview: Bool

    init(_ message: String, changedAfterPreview: Bool = false) {
        self.message = message
        self.changedAfterPreview = changedAfterPreview
    }
}

/// 用手动页面办的预览在等哪一类回执（C3 的监听用；契约 §2.12 末段）。
struct AssistantPreviewExpectation: Hashable, Sendable {
    /// 对得上的回执种类。
    var kinds: Set<ChangeKind>
    /// 对象 id（改一样已有的东西）；nil = 新建类，只按种类 + 登记之后认。
    var entityID: UUID?

    init(kinds: Set<ChangeKind>, entityID: UUID? = nil) {
        self.kinds = kinds
        self.entityID = entityID
    }
}

@MainActor
final class AssistantPreviewStore {

    /// 按了「好」要做的事。`final` = 用户点「改一下」在页上改过的最终值（进店页、账单页；没改过 = nil）。
    /// 抛错 = 没写成（存储把它变成 `failed` + 一句原因；⛔ 不重试）。按下去那一刻的时间读 `applyingAt`。
    typealias Apply = @MainActor (_ final: AssistantJSON?) throws -> AssistantPreviewOutcome
    /// 掌柜引擎那条路：了结（或 4 分钟提醒）之后这一轮掌柜说什么；回 nil = 那句不换。带工具那条路不给（答句由模型写）。
    typealias Say = @MainActor (_ outcome: AssistantPreviewOutcome) -> KeeperSay?
    /// 定时器：过 `delay` 秒在主线程上调一次 `fire`。
    typealias Timer = @MainActor (_ delay: TimeInterval, _ fire: @escaping @MainActor () -> Void) -> Void

    /// 预览摆在哪。
    enum Surface: Sendable {
        /// 会话流里的草稿卡 / 确认小票：工具调用等用户按。
        case chat
        /// 手动页面或弹层（预填好）：工具调用立刻回 `awaiting_user`。
        case page
    }

    /// 评测出口（`AssistantServices` 建的时候接上）。
    var eval: AssistantEvalState?
    /// 现在几点（定时器到点、钮按下去时用；单测换成可推的钟）。
    var clock: () -> Date = { StreetClock.now() }
    /// 4 分钟 / 10 分钟的定时器。默认真睡，到点调 `expireDue(now: clock())`；单测换成什么都不做，自己推钟调 `expireDue`。
    var timer: Timer = AssistantPreviewStore.sleepingTimer
    /// 正在跑的那个 `apply` 是哪一刻按下去的（`resolve` 的 `now`）；`apply` 外面 = nil。
    private(set) var applyingAt: Date?

    private var counter = 80
    private var entries: [String: Entry] = [:]
    private var order: [String] = []
    private var events: [AssistantJSON] = []
    /// 这段对话里经预览做成的回执（先后顺序，新的在后）：`propose_undo` 的 `last`。
    private(set) var assistantRecordIDs: [UUID] = []
    /// 草稿卡点了「改一下」、还在进店页上没付的：(预览 id, 带过去的那份草稿)。
    /// 卡在页上那段时间过期的那一项**留着**（FX-B · R1-8）：之后在页上付了款，`settlePaidOnPage` 照实把卡改成「在页上办成了」。
    var editing: [(previewID: String, draft: ReceiptDraft)] = []
    /// 一次办成记了好几条回执的：第一条回执 id → (全部回执, 哪个预览)。回执卡上的「撤销」按它一起撤（FX-B · R1-3）。
    private var undoGroups: [UUID: (ids: [UUID], previewID: String)] = [:]
    /// 预览了结（办成 / 算了 / 过期 / 没办成）时要顺手收拾的（例：`propose_setting` 放的预填槽，FX-B · R1-7）。
    private var settleHooks: [String: [@MainActor () -> Void]] = [:]

    init() {}

    // MARK: - 一个预览

    private final class Entry {
        let id: String
        let tool: AssistantToolName
        let surface: Surface
        let target: AssistantJSON
        let changed: AssistantJSON
        let registeredAt: Date
        let apply: Apply
        let lang: String
        let turn: KeeperChatTurn?
        let say: Say?
        var draftCard: KeeperDraftCardModel?
        var confirmCard: KeeperConfirmCardModel?
        var expectation: AssistantPreviewExpectation?
        /// nil = 还摆着。
        var outcome: AssistantPreviewOutcome?
        /// 了结的那一刻。
        var resolvedAt: Date?
        /// 4 分钟那一声已经提醒过了。
        var nudged = false
        /// 模型已经拿到过 `awaiting_user`：之后了结的进 `drainEvents`。
        var toldAwaiting = false
        /// 正在跑 `apply`（防同一下按出两次）。
        var applying = false
        var waiters: [Waiter] = []

        var nudgeAt: Date { surface == .page ? registeredAt : registeredAt.addingTimeInterval(AssistantLimits.previewNudgeAfter) }
        var expiresAt: Date {
            surface == .page ? registeredAt.addingTimeInterval(AssistantLimits.previewExpiresAfterNudge)
                             : nudgeAt.addingTimeInterval(AssistantLimits.previewExpiresAfterNudge)
        }

        init(id: String, tool: AssistantToolName, surface: Surface, target: AssistantJSON, changed: AssistantJSON,
             registeredAt: Date, apply: @escaping Apply, lang: String, turn: KeeperChatTurn?, say: Say?) {
            self.id = id
            self.tool = tool
            self.surface = surface
            self.target = target
            self.changed = changed
            self.registeredAt = registeredAt
            self.apply = apply
            self.lang = lang
            self.turn = turn
            self.say = say
        }
    }

    /// 一个在等的人。W18 起不直接存 continuation、存「拿到结果之后做什么」：`wait` 是一张卡一个 continuation，
    /// `waitAll`（一步里几张卡一起等）是几张卡共用一个 continuation，每张卡上各挂一个 `resume`、同一个 `token`。
    private struct Waiter {
        let token: UUID
        let deadline: Date
        let resume: @MainActor (AssistantPreviewOutcome) -> Void
    }

    /// 一步里几张卡一起等（W18 · RULINGS H5-112）：工具循环执行一个工具时开着（`deferringWaits`），那个工具里的 `wait` 不等，
    /// 只记下预览 id、立刻回一个占位的 `awaiting_user`；这一步的卡都摆出来之后，工具循环拿这些 id 调 `waitAll` 一起等。
    final class DeferredWaits {
        /// 这个工具里调过 `wait` 的预览（先后）。
        private(set) var ids: [String] = []
        func add(_ id: String) { ids.append(id) }
    }

    /// 开着 = 正在执行的那个工具里的 `wait` 先不等（见 `DeferredWaits`）。只有工具循环开、关；别处恒为 nil，`wait` 照旧。
    var deferringWaits: DeferredWaits?

    /// `waitAll` 的那一个 continuation：几张卡各自回来时往里放，放齐了才放行。
    private final class GroupWait {
        var results: [String: AssistantPreviewOutcome]
        var remaining: Set<String>
        var continuation: CheckedContinuation<[String: AssistantPreviewOutcome], Never>?

        init(results: [String: AssistantPreviewOutcome], remaining: Set<String>) {
            self.results = results
            self.remaining = remaining
        }

        func put(_ id: String, _ outcome: AssistantPreviewOutcome) {
            guard remaining.remove(id) != nil else { return }
            results[id] = outcome
            if remaining.isEmpty {
                let c = continuation
                continuation = nil
                c?.resume(returning: results)
            }
        }
    }

    // MARK: - 登记

    /// 登记一个预览，回它的 id。`target` / `changed` 进评测出口（对象是谁、要改什么）。
    /// - Parameters:
    ///   - turn: 这一轮（掌柜引擎那条路换 `say`、手动页面办成后往这一轮追加回执行用）；nil = 无界面。
    ///   - lang: 卡上的字用哪种语言（没给 = 现在的语言）。
    ///   - say: 掌柜引擎那条路才给（见 `Say`）；常用写法 `AssistantPreviewStore.keeperSay(applied:lang:)`。
    func register(tool: AssistantToolName, surface: Surface, target: AssistantJSON, changed: AssistantJSON,
                  now: Date, turn: KeeperChatTurn? = nil, lang: String? = nil, say: Say? = nil,
                  apply: @escaping Apply) -> String {
        counter += 1
        let id = "p_\(counter)"
        // 4 分钟 / 10 分钟从卡摆出来那一刻算（第四轮 W3 · 审查清单 D8 ③）。调用方传的 `now` 是这一句话开头的那一刻（`ctx.now`）：
        // 这一句前面花了几分钟（模型在想、前一张卡等人按）时，后摆出来的卡没摆几秒就被当成「4 分钟没动」、期限也跟着短了。
        // 取 `now` 与存储自己的钟（`clock`，按钮 / 定时器用的同一个）里晚的那个；单测钉住钟时两者相同，结果不变。
        let at = max(now, clock())
        let entry = Entry(id: id, tool: tool, surface: surface, target: target, changed: changed, registeredAt: at,
                          apply: apply, lang: lang ?? AppLanguage.current, turn: turn, say: say)
        if surface == .page {
            // 带去手动页面办的：工具立刻回 `awaiting_user`（契约 §2.12 第 4 步），之后办成的走事件。
            entry.nudged = true
            entry.toldAwaiting = say == nil
        }
        entries[id] = entry
        order.append(id)
        recordEval(entry, status: .awaitingUser)
        schedule(after: entry.nudgeAt.timeIntervalSince(at))
        schedule(after: entry.expiresAt.timeIntervalSince(at))
        return id
    }

    /// 把会话流里那张卡挂到预览上（了结时存储去改卡的 `state` / `outcome`）。
    func attach(_ previewID: String, draft: KeeperDraftCardModel) {
        guard let entry = entries[previewID] else { return }
        entry.draftCard = draft
        if let outcome = entry.outcome { paint(entry, outcome) }
    }

    func attach(_ previewID: String, confirm: KeeperConfirmCardModel) {
        guard let entry = entries[previewID] else { return }
        entry.confirmCard = confirm
        if let outcome = entry.outcome { paint(entry, outcome) }
    }

    /// 用手动页面办的预览：说明它在等哪一类回执（C3 的监听按它认）。
    func expect(_ previewID: String, _ expectation: AssistantPreviewExpectation) {
        entries[previewID]?.expectation = expectation
    }

    // MARK: - 了结（`app.resolve_preview`）

    /// 用户按了「好 / 付款 / 保存」「算了 / 返回」，或预览过期。同一个 id 只生效一次（再按回第一次的结果，不再跑 `apply`）。
    /// 认不出的 id（从没有过 / 已经清掉）= `expired`。过了期限再按 = `expired`，⛔ 不落库。
    @discardableResult
    func resolve(_ previewID: String, _ decision: AssistantPreviewDecision, final: AssistantJSON? = nil, now: Date) -> AssistantPreviewOutcome {
        guard let entry = entries[previewID] else {
            return AssistantPreviewOutcome(.expired, error: AssistantPreviewCopy.unknownPreview(AppLanguage.current))
        }
        if let outcome = entry.outcome { return outcome }
        if entry.applying { return AssistantPreviewOutcome(.failed, error: AssistantPreviewCopy.stillApplying(entry.lang)) }
        if decision != .expire, now >= entry.expiresAt {
            let expired = AssistantPreviewOutcome(.expired)
            finish(entry, expired, now: now)
            return expired
        }
        let outcome: AssistantPreviewOutcome
        switch decision {
        case .approve:
            outcome = runApply(entry, final: final, now: now)
        case .decline:
            outcome = AssistantPreviewOutcome(.declined)
        case .expire:
            outcome = AssistantPreviewOutcome(.expired)
        }
        finish(entry, outcome, now: now)
        return outcome
    }

    /// 跑登记时存下的 `apply`（`final` 不为 nil 且办成 ⇒ `edited_applied`；抛错 ⇒ `failed` + 一句原因）。
    private func runApply(_ entry: Entry, final: AssistantJSON?, now: Date) -> AssistantPreviewOutcome {
        entry.applying = true
        applyingAt = now
        var result: AssistantPreviewOutcome
        do {
            result = try entry.apply(final)
            if final != nil, result.status == .applied { result.status = .editedApplied }
            if result.status == .failed, result.error == nil { result.error = AssistantPreviewCopy.notWritten(entry.lang) }
        } catch {
            result = AssistantPreviewOutcome(.failed, error: AssistantPreviewStore.failureLine(error, lang: entry.lang))
            result.stub = AssistantPreviewStore.failureStub(error, lang: entry.lang)
        }
        applyingAt = nil
        entry.applying = false
        return result
    }

    /// 草稿卡「改一下」去了进店页、用户**在页上已经付了款**（`pagePaid` 调；库已经写了，这里 ⛔ 不再写）：
    /// 照实了结成「在页上办成了」。与 `resolve(.approve)` 的两处不同（FX-B · R1-8）：
    /// · 过了期限也照办：钱是用户自己在页上付的，事实是写了，卡上不能印「过期」；
    /// · 卡在页上那段时间已经被定时器标成 `expired` 的，改判一次 —— 卡收成回执卡，回给模型（若它等过）一行 `edited_applied` 的事件。
    /// 已经办成 / 没办 / 没办成的不动（回原来的结果）。认不出的 id = nil。
    @discardableResult
    func settlePaidOnPage(_ previewID: String, final: AssistantJSON, now: Date) -> AssistantPreviewOutcome? {
        guard let entry = entries[previewID] else { return nil }
        if let outcome = entry.outcome, outcome.status != .expired { return outcome }
        if entry.applying { return AssistantPreviewOutcome(.failed, error: AssistantPreviewCopy.stillApplying(entry.lang)) }
        // 改判一张已经标了过期的：模型拿到过的是 `expired`（直接等到的或事件里的），这一次的结果一定要作为事件再带给它一次。
        if entry.outcome?.status == .expired { entry.toldAwaiting = true }
        let outcome = runApply(entry, final: final, now: now)
        finish(entry, outcome, now: now)
        return outcome
    }

    /// 预览了结时顺手做的收拾（已经了结的当场做）。同一个预览可以挂几件，了结时按挂的先后各做一次。
    func onSettle(_ previewID: String, _ hook: @escaping @MainActor () -> Void) {
        guard let entry = entries[previewID] else { return }
        if entry.outcome != nil {
            hook()
            return
        }
        settleHooks[previewID, default: []].append(hook)
    }

    // MARK: - 回执卡上的「撤销」要撤哪几条（FX-B · R1-3）

    /// 这条回执所在的那一组（同一次办成记下的全部回执，先记的在前）与它的预览；不是经预览办成的、或只记了一条 = nil。
    func undoGroup(containing recordID: UUID) -> (ids: [UUID], previewID: String)? {
        if let group = undoGroups[recordID] { return group }
        return undoGroups.values.first { $0.ids.contains(recordID) }
    }

    /// 那个预览摆在哪一轮、卡上的字用哪种语言（回执卡「撤销」没撤完时往那一轮追加一行照实说）。
    func turn(of previewID: String) -> KeeperChatTurn? { entries[previewID]?.turn }
    func lang(of previewID: String) -> String { entries[previewID]?.lang ?? AppLanguage.current }
    /// 那个预览登记时说的「动的是哪个对象」（认不出 = nil）。会话编排拿它判「同一对象的新提议顶掉旧卡」
    /// （R1-13；总控合流 FX-A 时从「同一个接口」细到「同一个接口 + 同一个对象」）。
    func target(of previewID: String) -> AssistantJSON? { entries[previewID]?.target }
    /// 那个预览是哪个接口登记的（W18：一步里几张卡一起等时，会话编排判「同一个接口」不能再读工具循环的 `currentCall`）。
    func tool(of previewID: String) -> AssistantToolName? { entries[previewID]?.tool }
    /// `a` 是不是比 `b` 先登记的（W18：一步里几张卡摆完才逐张通知，「新的顶旧的」只许往前顶）。认不出的一律 false。
    func registered(_ a: String, before b: String) -> Bool {
        guard let i = order.firstIndex(of: a), let j = order.firstIndex(of: b) else { return false }
        return i < j
    }

    /// 卡上的「好 / 付款」（`KeeperChatActions.approve` 接这里）。
    /// 缺店的草稿卡（稿图 85：大钮灰着写「先选一家店」）按下去不算数：回一句、⛔ 不了结（卡还摆着，选了店再付）。
    @discardableResult
    func approve(_ previewID: String) -> AssistantPreviewOutcome {
        if let card = draftCard(previewID), card.state.isPending, card.draft.entry == .spend, card.draft.shopID == nil {
            return AssistantPreviewOutcome(.awaitingUser, error: AssistantPreviewCopy.pickShopFirst(entries[previewID]?.lang ?? AppLanguage.current))
        }
        return resolve(previewID, .approve, now: clock())
    }

    /// 卡上的「算了」（`KeeperChatActions.decline` 接这里）。
    @discardableResult
    func decline(_ previewID: String) -> AssistantPreviewOutcome { resolve(previewID, .decline, now: clock()) }

    // MARK: - 等

    /// 等用户按（画在聊天里的那几种）。按了回结果；`nudgeAfter` 到了（且不晚于登记后 4 分钟）还没按回 `awaiting_user`，
    /// 之后再了结的结果进 `drainEvents`。调用方的任务被取消也回 `awaiting_user`（卡还在，用户照样能按）。
    func wait(_ previewID: String, nudgeAfter: TimeInterval = AssistantLimits.previewNudgeAfter) async -> AssistantPreviewOutcome {
        guard let entry = entries[previewID] else {
            return AssistantPreviewOutcome(.expired, error: AssistantPreviewCopy.unknownPreview(AppLanguage.current))
        }
        // W18：工具循环正在一步里一张张摆卡 ⇒ 先不等，记下来回占位；这一步摆完了由工具循环 `waitAll` 一起等（结果那时再换成真的）。
        if let batch = deferringWaits, entry.outcome == nil {
            batch.add(previewID)
            return AssistantPreviewOutcome(.awaitingUser)
        }
        if let outcome = entry.outcome { return outcome }
        if entry.nudged {
            entry.toldAwaiting = true
            return AssistantPreviewOutcome(.awaitingUser)
        }
        let now = clock()
        let deadline = min(entry.nudgeAt, now.addingTimeInterval(max(0, nudgeAfter)))
        let token = UUID()
        if deadline <= now {
            entry.toldAwaiting = true
            return AssistantPreviewOutcome(.awaitingUser)
        }
        schedule(after: deadline.timeIntervalSince(now))
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<AssistantPreviewOutcome, Never>) in
                entry.waiters.append(Waiter(token: token, deadline: deadline) { continuation.resume(returning: $0) })
                onWait?(previewID)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.releaseWaiter(previewID, token: token) }
        }
    }

    /// 几张卡一起等（W18 · RULINGS H5-112「一句话提了几张草稿：一次全摆出来」）：几张都有了结果（按了 / 到点 / 让路）才回来，
    /// 回 预览 id → 结果。每一张的规矩与 `wait` 逐条相同 —— 已经了结的回结果；已经提醒过的、期限已到的回 `awaiting_user`；
    /// 其余的各按自己的期限（登记后 4 分钟，或 `nudgeAfter`，取早的）挂一个等的人，`onWait` 按给的先后各调一次（会话编排据此顶掉旧卡、开门）。
    /// 用户先按哪一张都行：按了的那张先收成回执，别的照样摆着；`yieldWaiting` / 到点 / 任务被取消 ⇒ 还没了结的一律回 `awaiting_user`。
    func waitAll(_ ids: [String], nudgeAfter: TimeInterval = AssistantLimits.previewNudgeAfter) async -> [String: AssistantPreviewOutcome] {
        var results: [String: AssistantPreviewOutcome] = [:]
        var waiting: [(entry: Entry, deadline: Date)] = []
        let now = clock()
        for id in ids where results[id] == nil && !waiting.contains(where: { $0.entry.id == id }) {
            guard let entry = entries[id] else {
                results[id] = AssistantPreviewOutcome(.expired, error: AssistantPreviewCopy.unknownPreview(AppLanguage.current))
                continue
            }
            if let outcome = entry.outcome {
                results[id] = outcome
                continue
            }
            let deadline = min(entry.nudgeAt, now.addingTimeInterval(max(0, nudgeAfter)))
            if entry.nudged || deadline <= now {
                entry.toldAwaiting = true
                results[id] = AssistantPreviewOutcome(.awaitingUser)
                continue
            }
            waiting.append((entry, deadline))
        }
        guard !waiting.isEmpty else { return results }
        for item in waiting { schedule(after: item.deadline.timeIntervalSince(now)) }
        let token = UUID()
        let group = GroupWait(results: results, remaining: Set(waiting.map(\.entry.id)))
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<[String: AssistantPreviewOutcome], Never>) in
                group.continuation = continuation
                for item in waiting {
                    let id = item.entry.id
                    item.entry.waiters.append(Waiter(token: token, deadline: item.deadline) { group.put(id, $0) })
                }
                // 先全部挂上再逐张通知：通知里可能顶掉 / 让路（`yieldWaiting`），那时每张卡都已经有人在等，结果不会漏。
                for item in waiting where item.entry.outcome == nil { onWait?(item.entry.id) }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                for item in waiting { self?.releaseWaiter(item.entry.id, token: token) }
            }
        }
    }

    // MARK: - F5 加的：等着的那一步让路（规格 §6.2「4 分钟没动，或切走了」；F4-NOTES ⑦ 留给 F5 / C1 商量的那一条）

    /// 有工具调用开始等用户按时调（参数 = 那个预览 id）。会话编排靠它知道「这一句停在卡上了」：掌柜条可以收下一句了。
    var onWait: (@MainActor (String) -> Void)?

    /// 现在所有在等的工具调用立刻回 `awaiting_user`（卡留着，用户照样能按；之后了结的进下一次请求的事件，同 4 分钟到点）。
    /// 会话编排在新的一句进来时调：上一句的工具循环不再卡在卡上，办完让出循环，新的一句接着办（工具循环一次只办一句）。
    func yieldWaiting() {
        for id in order {
            guard let entry = entries[id], !entry.waiters.isEmpty else { continue }
            let waiters = entry.waiters
            entry.waiters = []
            entry.toldAwaiting = true
            for waiter in waiters { waiter.resume(AssistantPreviewOutcome(.awaitingUser)) }
        }
    }

    private func releaseWaiter(_ previewID: String, token: UUID) {
        guard let entry = entries[previewID], let i = entry.waiters.firstIndex(where: { $0.token == token }) else { return }
        let waiter = entry.waiters.remove(at: i)
        entry.toldAwaiting = true
        waiter.resume(AssistantPreviewOutcome(.awaitingUser))
    }

    // MARK: - 到点

    /// 到点的都处理：等的人到了期限回 `awaiting_user`；登记满 4 分钟提醒一声（掌柜引擎那条路换成提醒那句）；
    /// 满期限（聊天里的 4 + 10 分钟、手动页面的 10 分钟）没按的标成 `expired`（卡变成「过期」那一行）。
    /// 会话编排在每次提交前调一次；定时器到点也调。
    func expireDue(now: Date) {
        for id in order {
            guard let entry = entries[id], entry.outcome == nil, !entry.applying else { continue }
            if now >= entry.expiresAt {
                finish(entry, AssistantPreviewOutcome(.expired), now: now)
                continue
            }
            if now >= entry.nudgeAt, !entry.nudged {
                entry.nudged = true
                let awaiting = AssistantPreviewOutcome(.awaitingUser)
                if let say = entry.say, let turn = entry.turn, let line = say(awaiting) { turn.say = line }
            }
            let due = entry.waiters.filter { $0.deadline <= now || entry.nudged }
            guard !due.isEmpty else { continue }
            entry.waiters.removeAll { w in due.contains { $0.token == w.token } }
            entry.toldAwaiting = true
            for waiter in due { waiter.resume(AssistantPreviewOutcome(.awaitingUser)) }
        }
    }

    // MARK: - 事件、查询

    /// 上次请求之后才了结的预览，各一行事件：`{"event": "preview_resolved", "preview_id": …, "status": …, …}`。取走即清。
    /// 只有模型已经拿到过 `awaiting_user` 的预览才进（模型直接等到结果的、掌柜引擎那条路的都不进）。
    func drainEvents() -> [AssistantJSON] {
        defer { events = [] }
        return events
    }

    /// 还摆着没按的预览 id（登记先后；新开一段对话时不清：卡还在屏上，用户随时能按）。
    var pendingIDs: [String] { order.filter { entries[$0]?.outcome == nil } }

    /// 这个预览现在的结果；nil = 还摆着（或不认识）。
    func outcome(_ previewID: String) -> AssistantPreviewOutcome? { entries[previewID]?.outcome }

    /// 挂在这个预览上的草稿卡 / 确认小票（没有 = nil）。
    func draftCard(_ previewID: String) -> KeeperDraftCardModel? { entries[previewID]?.draftCard }
    func confirmCard(_ previewID: String) -> KeeperConfirmCardModel? { entries[previewID]?.confirmCard }

    /// 给这个预览的卡（草稿卡、确认小票哪种在就给哪种）打上「工具循环同一步」的记号（第六轮 R6C）。找不到卡什么都不做。
    func markStep(_ previewID: String, _ step: UUID) {
        guard let entry = entries[previewID] else { return }
        entry.draftCard?.stepID = step
        entry.confirmCard?.stepID = step
    }

    /// 还在等的、用手动页面办的预览里，对得上这条回执的（C3 的 `historyChanged` 监听用：对上了就 `resolve(id, .approve, final:)`）。
    /// 对得上 = 种类在 `kinds` 里、（有对象 id 时）回执涉及它、回执记在登记之后。
    func pagePreviews(matching record: ChangeRecord) -> [String] {
        guard let kind = record.changeKind else { return [] }
        return order.filter { id in
            guard let entry = entries[id], entry.outcome == nil, entry.surface == .page,
                  let expectation = entry.expectation, expectation.kinds.contains(kind),
                  record.at >= entry.registeredAt else { return false }
            if let target = expectation.entityID { return record.entityIDs.contains(target) }
            return true
        }
    }

    /// 清掉全部预览（单测）。还在等的一律回 `awaiting_user`。
    func reset() {
        for entry in entries.values {
            for waiter in entry.waiters { waiter.resume(AssistantPreviewOutcome(.awaitingUser)) }
            entry.waiters = []
        }
        counter = 80
        entries = [:]
        order = []
        events = []
        assistantRecordIDs = []
        editing = []
        undoGroups = [:]
        settleHooks = [:]
    }

    /// 确认小票页眉上的号：`p_82` → `P-82`。
    static func number(_ previewID: String) -> String {
        previewID.uppercased().replacingOccurrences(of: "_", with: "-")
    }

    // MARK: - 收尾

    private func finish(_ entry: Entry, _ outcome: AssistantPreviewOutcome, now: Date) {
        entry.outcome = outcome
        entry.resolvedAt = now
        paint(entry, outcome)
        recordEval(entry, status: outcome.status)
        if outcome.status.isApplied, let id = outcome.recordID {
            assistantRecordIDs.append(id)
            if outcome.recordIDs.count > 1 { undoGroups[id] = (outcome.recordIDs, entry.id) }
        }
        let waiters = entry.waiters
        entry.waiters = []
        for waiter in waiters { waiter.resume(outcome) }
        if entry.toldAwaiting {
            var event = outcome.json(previewID: entry.id).objectValue ?? [:]
            event["event"] = "preview_resolved"
            events.append(.object(event))
        }
        if let say = entry.say, let turn = entry.turn, let line = say(outcome) { turn.say = line }
        if entry.draftCard == nil, entry.confirmCard == nil, outcome.status.isApplied, let turn = entry.turn {
            // 用手动页面办成的：这一轮追加一行回执（稿图 87「已收 · 在欠条的弹层上按的『收到了』」）。
            turn.add(.stub(stubModel(entry, outcome)))
        }
        // 卡在进店页上那段时间过期的：这一项留着，之后在页上付了款还认得出是这张卡（`settlePaidOnPage`，R1-8）。
        if outcome.status != .expired { editing.removeAll { $0.previewID == entry.id } }
        let hooks = settleHooks.removeValue(forKey: entry.id) ?? []
        for hook in hooks { hook() }
    }

    /// 卡跟着变：状态 + 收成的那一行。
    private func paint(_ entry: Entry, _ outcome: AssistantPreviewOutcome) {
        let state = AssistantPreviewStore.cardState(outcome.status)
        guard entry.draftCard != nil || entry.confirmCard != nil else { return }
        let stub = stubModel(entry, outcome)
        if let card = entry.draftCard {
            card.outcome = stub
            card.state = state
        }
        if let card = entry.confirmCard {
            card.outcome = stub
            card.state = state
        }
    }

    static func cardState(_ status: AssistantPreviewStatus) -> KeeperCardState {
        switch status {
        case .applied, .editedApplied: return .applied
        case .declined: return .declined
        case .expired: return .expired
        case .failed, .invalid: return .failed
        case .awaitingUser: return .pending
        }
    }

    /// 回执卡那一行：办成的用 `apply` 给的字；没办 / 没办成 / 过期的用卡的标题 + 一行小字（稿图 76）。
    private func stubModel(_ entry: Entry, _ outcome: AssistantPreviewOutcome) -> KeeperStubModel {
        let lang = entry.lang
        let title = cardTitle(entry)
        switch outcome.status {
        case .applied, .editedApplied:
            let stub = outcome.stub ?? AssistantPreviewStub(stamp: KeeperChatCopy.stampEdited(lang), title: title)
            let link: KeeperLinkTarget? = stub.receiptID.map { .route(.receipt($0), channel: nil) }
                ?? (outcome.recordID != nil ? .route(.history, channel: nil) : nil)
            return KeeperStubModel(stamp: stub.stamp, title: stub.title, sub: stub.sub, gain: stub.gain,
                                   recordID: outcome.recordID, style: .done, link: stub.undid == nil ? link : nil, undid: stub.undid,
                                   titleTag: stub.titleTag, subBold: stub.subBold)
        case .declined:
            return KeeperStubModel(stamp: KeeperChatCopy.stampNotDone(lang), title: title,
                                   sub: KeeperChatCopy.youTappedCancel(lang), style: .off)
        case .expired:
            // 「摆了 N 分钟没按」：从摆出来到作废的整分钟（定时器到点作废 = 4 + 10 = 14 分钟；隔了很久才处理的照实印）。
            let end = entry.resolvedAt ?? entry.expiresAt
            let minutes = max(1, Int((end.timeIntervalSince(entry.registeredAt) / 60).rounded(.down)))
            return KeeperStubModel(stamp: KeeperChatCopy.stampExpired(lang), title: title,
                                   sub: KeeperChatCopy.satUntouched(minutes: minutes, lang), style: .off)
        case .failed, .invalid, .awaitingUser:
            let sub = outcome.stub?.sub ?? outcome.error ?? KeeperChatCopy.changedAfterPreview(lang)
            return KeeperStubModel(stamp: KeeperChatCopy.stampFailed(lang), title: title, sub: sub, style: .fail)
        }
    }

    private func cardTitle(_ entry: Entry) -> String {
        if let card = entry.confirmCard { return card.title }
        if let card = entry.draftCard { return AssistantPreviewCopy.draftTitle(card.draft, lang: entry.lang) }
        return entry.tool.rawValue
    }

    private func recordEval(_ entry: Entry, status: AssistantPreviewStatus) {
        eval?.recordPreview(["preview_id": .string(entry.id), "tool": .string(entry.tool.rawValue), "target": entry.target,
                             "changed": entry.changed, "status": .string(status.rawValue)])
    }

    private func schedule(after delay: TimeInterval) {
        guard delay > 0 else { return }
        timer(delay) { [weak self] in
            guard let self else { return }
            self.expireDue(now: self.clock())
        }
    }

    /// 默认的定时器：真睡（主线程上的一个任务，睡醒调一次）。
    static let sleepingTimer: Timer = { delay, fire in
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(0, delay) * 1_000_000_000))
            fire()
        }
    }

    // MARK: - 错误 → 一句话

    /// 落库失败的原因（用户和模型都看这一句）。
    static func failureLine(_ error: Error, lang: String) -> String {
        if let failure = error as? AssistantPreviewFailure { return failure.message }
        if let undo = error as? HistoryEngine.UndoError {
            switch undo {
            case .conflict(let zh, let en): return L(zh: zh, en: en, lang)
            case .alreadyUndone: return AssistantPreviewCopy.alreadyUndone(lang)
            case .notUndoable, .unreadablePayload, .unsupported: return AssistantPreviewCopy.notUndoable(lang)
            }
        }
        if let refusal = error as? StickerEngine.Refusal { return AssistantPreviewCopy.stickerRefusal(refusal, lang) }
        if let write = error as? ReceiptWriter.WriteError {
            switch write {
            case .noAmount: return AssistantPreviewCopy.amountInvalid(lang)
            case .noShop: return AssistantPreviewCopy.pickShopFirst(lang)
            case .notFound: return AssistantPreviewCopy.receiptGone(lang)
            }
        }
        if case LedgerIntentError.databaseUnavailable = error { return AssistantPreviewCopy.databaseUnavailable(lang) }
        return AssistantPreviewCopy.notWritten(lang)
    }

    /// 没办成那一行的小字：对象在预览之后变了 → 稿图 76 那句；其余照原因。
    static func failureStub(_ error: Error, lang: String) -> AssistantPreviewStub? {
        let changed = (error as? AssistantPreviewFailure)?.changedAfterPreview == true
        let sub = changed ? KeeperChatCopy.changedAfterPreview(lang) : failureLine(error, lang: lang)
        return AssistantPreviewStub(stamp: KeeperChatCopy.stampFailed(lang), title: "", sub: sub)
    }

    /// 掌柜引擎那条路的标准答法：办成 → `applied` 给的那句；算了 → 「好，没动。」；4 分钟 → 「摆好了，你看一眼再按。」；
    /// 没办成 → 一句原因；过期 → 「那张确认小票过期了…」（契约 §2.12 的状态表最后一列）。
    static func keeperSay(applied: @escaping @MainActor (AssistantPreviewOutcome) -> String?, lang: String) -> Say {
        return { outcome in
            switch outcome.status {
            case .applied, .editedApplied: return applied(outcome).map { KeeperSay($0) }
            case .declined: return KeeperSay(KeeperChatCopy.declined(lang))
            case .awaitingUser: return KeeperSay(KeeperChatCopy.nudge(lang))
            case .failed, .invalid: return KeeperSay(AssistantPreviewCopy.failedSay(outcome.error, lang))
            case .expired: return KeeperSay(KeeperChatCopy.expired(lang))
            }
        }
    }
}
