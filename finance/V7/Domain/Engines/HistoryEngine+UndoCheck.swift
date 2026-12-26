//
//  HistoryEngine+UndoCheck.swift
//  finance · v7 AI 接口批 · 修复单元 FX-C：撤销与后来的改动撞车（复审 R1-6；X1-NOTES ⑥-4）
//
//  一条回执现在还撤不撤得干净 —— **纯读**的判定，一处定义，四处共用：
//  · `HistoryEngine.undo` 执行前先问它，撤不了就抛 `.conflict(zh:en:)`，一行不写；
//  · 52 屏每一行的「撤销」、接口 `get_history` 的 `undoable` 用同一个函数（`canUndo(_:context:)` / `undoVerdicts`），
//    不会「显示能撤、一按说不能」；
//  · `propose_undo` 摆卡之前问一次，撤不了直接回 `conflict` + 原因；
//  · 聊天里回执卡的「撤销」画不画、按下去先问（一组的整组预问 `groupRefusal`），撤不了给那一句话；
//    14 小票页的钮、08 / 19 撤付款、掌柜引擎说「撤销」、`get_receipt` 的 `last_change.undoable` 同一个判定（FX-E 收的接线）。
//
//  判据（对象 = 这条回执的载荷要动的那几样东西：小票 `Transaction`（`.restoreTransaction` / `.deleteTransaction` / `.patchTransaction` 的 id），
//  以及 W4（第四轮 · Windows 审查清单 A5）补上的四类 —— 固定账单 / 固定进账 `RecurringTemplate`（`*Template`）、金库目标 `VaultGoal`
//  （`*VaultGoal`）、规则 `CategoryRule`（`*Rule`）、店 `TransactionCategory`（`.restoreCategory` / `.patchCategory` 按快照的 id，
//  `.deleteCategory(name:)` 按名字认出现在叫这个名字的那家店）。五类同一条线，「动过」看的都是**回执载荷**里写着的对象）：
//  1. **写回整样的**（`.patch*`，以及要放回、而那一样现在又在的 `.restore*`）：这条回执**之后**有别的改动动过同一样
//     —— 改了格子（任何一格：撤销是拿整份快照写回去的，后来改的别的格子也会被一起带回去）、删了它、搬了店（`.recategorize`）、
//     给这张欠条记了还款（钱庄账上分到它的还款行）、或撤销了一条更早的改动 —— 就撤不了。
//     自动做的也算：账单到日子自动打的那条（`postBill`，actor `.auto`）载荷里写回模板（`.patchTemplate`），发工资自动存满一个目标的那条
//     写回目标（`.patchVaultGoal`）—— 清单 A5 的例子 ①（改过价的账单自动出账之后再撤改价，下一张被带回去、再打一张）就是这一种。
//     原因说到是哪一样、后来那条回执、改了哪几格（后来那条的 before 快照与这一样现在的样子逐格比；`Field` 里账单只对得上金额 / 备注 / 店、
//     目标只对得上金额、规则对得上商户 / 店、店一格都对不上 —— 对不上的就说「之后又被改过」+ 后来那条回执的标题）。要写回的那一样已经不在 → 撤不了。
//  2. **删掉的**（`.delete*`，撤销「新记 / 新加」）：删掉之后这一样原样不在了，后来改它的格子与「逐条倒着撤」结果相同，不拦；
//     但小票若是欠条 / 报销，而钱庄账上有不在这条回执里的还款分到它（挂着的、按人先借先还分过来的都算，判据同 X1 `deleteCascade`）
//     → 撤不了（用户 2026-10-01 裁定：结清过的欠账不删，否则还款行落单）；还有不在这条回执里的欠条指着它（`splitSourceID`）→ 撤不了。
//     后来那几条**只改了这几样的格子**（外加这几行上的章）的回执，随这次撤销一起记成已撤销（与逐条倒着撤的结果一致，见交付说明）。
//  3. `.recategorize`（合并 / 改名 / 搬历史的逆向）本来就只搬「现在还在原来那家店里」的小票，按格子精确，不在这里拦。
//     日结单、电力、保修、街上的东西、结账日不在这条线里：照 `HistoryEngine+Undo.swift` 文件头那几条原有的撞车规则（店的那几条也照旧在执行器里）。
//     （小票后加照片顺手补给保修件的那一格，`.patchWarrantyPhoto`，也不在这条线里：它自己带着「当时写进去的值」，执行时这一格对不上就只退小票那一半，不用在这里拦。）
//  4. **存进目标里的钱，之后被取过**（所有者 2026-11-17 选乙，原话「取过钱的就不让撤，要先撤那次取钱」；手动「存一笔」同样拦，总控 2026-11-17 定：手动存和自动存是同一件事）：
//     这条回执要删的小票里有存进目标的钱（库里还在、金额为正、挂着目标的存取行 —— 发工资顺带自动存的、手动「存一笔」（`VaultEngine.save`）的、掌柜替你存的都算；
//     `VaultEngine.insertDeposit` 是写这种行的唯一入口，只有存钱、取钱、发工资自动存三处调它），
//     而这条回执之后（没撤的）有别的回执取过同一个目标的钱 —— 它的载荷里删了一张挂着这个目标、金额为负的存取行（`VaultEngine.withdraw` 记的就是这个样子）——
//     ⇒ 撤不了（撤了会把存进去的那笔一起退掉，目标里的钱变成负数），要先撤那次取钱。话照 ② 的句式说「这个目标之后又被改过（「<取钱那条的标题>」），先撤那一条。」，点名那次取钱（`laterRecordID`）；
//     几条都取过时新的先看，报第一条撞上的。
//     目标之后改名 / 删了、取钱发生在这笔存之前、之后只是又存钱的，都不拦。
//  5. **撤销造出「同来源、同一天、两条都在跑」的固定进账**（所有者定：不许出现两条同来源、同一天、都在跑的固定进账；新建 / 再开 / 改日子三个入口在引擎里已经拦了，
//     判据是 `IncomeEngine.runningFixedIncome`，这里是撤销这一侧 —— 撤「停掉」、撤「删了」、撤「改日子」，恢复回来的那一条可能和后来新加的同一条同时在跑）：
//     这条回执的载荷里每一个要恢复 / 写回的固定进账 —— `.patchTemplate(before)` 取撤完之后真会写回的样子（`HistoryEngine.templateAfterUndo`），`.restoreTemplate(s)` 取 `s` ——
//     是进账（`entryKind == income`）、在跑、来源认得出，而 `runningFixedIncome(source:day:)` 找到另一条（id 不同）⇒ 撤不了、一行不写。
//     只挡「撤销造出来的」：这一条**现在**就已经是同来源、同一天、在跑的 ⇒ 不挡（那不是这次撤销造的，例：撤它的一次改价）。
//     话：从新到旧找这条回执之后、没撤的、让另一条在跑的那条回执（载荷里 `.deleteTemplate(另一条)` = 后来新加了它；或 `.patchTemplate` / `.restoreTemplate` 写着另一条、
//     且那时它停着 / 日子或来源不一样 = 后来把它再开了 / 改到这一天 / 改成这个来源），用 ② 的句式点名它（「这条固定进账之后又被改过（「…」），先撤那一条。」，`laterRecordID` = 那条）；
//     那条恰好是一组里后记的、会先撤的（`ignoring`）⇒ 不算撞（它一撤，另一条就没了）；
//     找不到（另一条在这条回执之前就在跑，或让它在跑的那条回执已经不在 200 条里）⇒ 退一步说 28 进账档撞上时那一句，原文照抄自 `BillCopy.incomeBubble(.duplicate)`
//     （那是 Screens 层的文案，Domain 层不去调它，所以抄一份；`laterRecordID` = nil）。固定账单（支出）没有「不许两条」的规矩（判据只认进账），不拦。
//
//  「之后」= 回执写进库的先后（`persistentModelID` 的次序：生产里与时刻同序；夹具 / 测试钉着钟、时刻会相同甚至倒挂，次序仍是写入先后）。
//  后来那条自己已经撤销过了（连同它那条「撤销了 …」）= 两相抵消，不算。
//  ⚠️ 只认回执里记下来的改动：不写回执的写入（快捷指令新记的账等）看不见；它们只会新增行，不改已有的行（AI 接口批 B4 文件头）。
//     那四类里也有不写回执的小改动，同样看不见：记账时规则替你定了店 `hitCount + 1`、`runDue` 跳过「这期说过跳过」那一期时只把下一张往后挪、
//     App 自己的月费那条账单打小票时只记 `lastPostedAt`（`SubscriptionLedger`）。
//
//  ⚠️ 这里读了钱庄的账（`IOUEngine.ledger`）—— 「还款分到哪张欠条」的判据只在那里有一份，不另写；交付说明里请总控裁定这条跨引擎的读。
//

import Foundation
import SwiftData

extension HistoryEngine {

    /// 撤不了的原因：哪一类、撞上的是哪一行、压过它的是哪条回执、后来改了哪几格；外加给人看的一句（中英各一）。
    struct UndoRefusal: Equatable {
        enum Reason: Equatable {
            /// 本来就不能撤（`undoable == false`、没有载荷、或它本身是「撤销了 …」）。
            case notUndoable
            case alreadyUndone
            case unreadablePayload
            /// 载荷里有执行器不认识的写法（`.custom`）。
            case unsupported
            /// 这条回执之后，同一行（同一条账单 / 同一家店 / 同一个目标 / 同一条规则）又被别的改动动过。
            case changedLater
            /// 要写回的那一样已经不在了（之后被删了）。
            case goneLater
            /// 要删的欠条 / 报销已经收过 / 还过钱（删了还款行就落单）。
            case debtRepaid
            /// 还有不在这条回执里的欠条指着要删的那一行。
            case stillReferenced
        }

        /// 后来改了哪几格（按快照的格子归成用户认得的几样；账单 / 目标 / 规则只归得进金额、备注、店、商户这几样，别的都是 `.other`）。
        enum Field: String, CaseIterable, Equatable {
            case amount, time, note, shop, merchant, stickers, settled, photo, location, other

            var zh: String {
                switch self {
                case .amount: return "金额"
                case .time: return "时间"
                case .note: return "备注"
                case .shop: return "店"
                case .merchant: return "商户"
                case .stickers: return "贴纸"
                case .settled: return "结清"
                case .photo: return "照片"
                case .location: return "位置"
                case .other: return "别的"
                }
            }

            var en: String {
                switch self {
                case .amount: return "amount"
                case .time: return "time"
                case .note: return "note"
                case .shop: return "shop"
                case .merchant: return "merchant"
                case .stickers: return "stickers"
                case .settled: return "settled state"
                case .photo: return "photo"
                case .location: return "location"
                case .other: return "other details"
                }
            }
        }

        let reason: Reason
        /// 撞上的那一样（小票 / 欠条 / 还款 / 账单 / 店 / 目标 / 规则的 id）。结构上的原因 = nil。
        var objectID: UUID? = nil
        /// 压过它的那条回执（知道是哪条时）。
        var laterRecordID: UUID? = nil
        /// `.changedLater` 时后来改了哪几格（看不出 = 空）。
        var fields: [Field] = []
        /// `.unsupported` 时那个写法的名字。
        var unsupportedKind: String? = nil
        let zh: String
        let en: String

        func text(_ lang: String = AppLanguage.current) -> String { L(zh: zh, en: en, lang) }

        /// 同 `HistoryEngine.undo` 抛的错：结构上的四种照旧，撞车的一律 `.conflict`（带这两句）。
        var error: UndoError {
            switch reason {
            case .notUndoable: return .notUndoable
            case .alreadyUndone: return .alreadyUndone
            case .unreadablePayload: return .unreadablePayload
            case .unsupported: return .unsupported(unsupportedKind ?? "")
            case .changedLater, .goneLater, .debtRepaid, .stillReferenced: return .conflict(zh: zh, en: en)
            }
        }

        /// 是不是「撞车」（之后又改过）—— 不是结构上撤不了的那四种。
        var isConflict: Bool {
            switch reason {
            case .changedLater, .goneLater, .debtRepaid, .stillReferenced: return true
            case .notUndoable, .alreadyUndone, .unreadablePayload, .unsupported: return false
            }
        }
    }

    /// 一条回执现在能不能干净地撤。
    enum UndoVerdict: Equatable {
        case clean
        case refused(UndoRefusal)

        var isClean: Bool { if case .clean = self { return true } else { return false } }
        var refusal: UndoRefusal? { if case .refused(let r) = self { return r } else { return nil } }
    }

    /// 这条回执现在撤不撤得干净（纯读）。
    /// - Parameter ignoring: 当作「已经撤销了」的回执 id —— 一次要倒着撤一组回执（同一次付款 / 同一次改几样）时，
    ///   先拿整组问一遍：问老的那条时把同组里比它新的放进来（它们会先被撤）。
    static func undoVerdict(_ record: ChangeRecord, ignoring: Set<UUID> = [], context: ModelContext) -> UndoVerdict {
        HistoryUndoAudit(context: context).assess(record, ignoring: ignoring).verdict
    }

    /// 52 屏「撤销」那一列、`get_history` 的 `undoable`：与 `undo` 执行前的判定是同一个函数。
    static func canUndo(_ record: ChangeRecord, context: ModelContext) -> Bool {
        undoVerdict(record, context: context).isClean
    }

    /// 撤不了时的原因（能撤 = nil）。
    static func undoRefusal(_ record: ChangeRecord, context: ModelContext) -> UndoRefusal? {
        undoVerdict(record, context: context).refusal
    }

    /// 一组回执要倒着一起撤之前的整组预问（同一次付款顺手学的规则、一次改几样 …；`group` 先记的在前，已经撤过的别放进来）：
    /// 问第 i 条时把比它新的组员当作已撤（它们会先撤）。任何一条撤不了 ⇒ 回那一条的原因（整组一条都不该撤）；全都干净 = nil。
    /// 回执卡的「撤销」（画不画、按下去）、`propose_undo`、08 / 19 撤付款都用这一个（FX-E），口径与 `undo` 执行前的判定是同一个函数。
    static func groupRefusal(_ group: [ChangeRecord], context: ModelContext) -> UndoRefusal? {
        for (i, record) in group.enumerated() {
            let newer = Set(group[(i + 1)...].map(\.id))
            if let refusal = undoVerdict(record, ignoring: newer, context: context).refusal { return refusal }
        }
        return nil
    }

    /// 一页的回执一起判（共用一份回执次序和钱庄账，52 屏一次画 20 行用它）。
    static func undoVerdicts(_ records: [ChangeRecord], context: ModelContext) -> [UUID: UndoVerdict] {
        let audit = HistoryUndoAudit(context: context)
        var out: [UUID: UndoVerdict] = [:]
        for record in records { out[record.id] = audit.assess(record, ignoring: []).verdict }
        return out
    }

    /// 撤销没成时给手动入口（14 / 08 / 19）的那一句：撞车的原话；别的原因 = nil（由入口照旧出它自己的字）。
    static func undoConflictLine(_ error: Error, lang: String = AppLanguage.current) -> String? {
        guard let e = error as? UndoError, case .conflict(let zh, let en) = e else { return nil }
        return L(zh: zh, en: en, lang)
    }
}

// MARK: - 判定现场

/// 一次判定（或一页判定）的现场：回执按写入先后排好、载荷解一次、钱庄账用到才算。只读，不改库。
final class HistoryUndoAudit {

    struct Result {
        let verdict: HistoryEngine.UndoVerdict
        /// 撤这条时一起记成已撤销的后来那几条（只改了被删那几样的格子 / 章的）。
        let absorbed: [ChangeRecord]
    }

    typealias Refusal = HistoryEngine.UndoRefusal

    /// 载荷动到的一样东西：哪一类、哪一个（FX-C 只认小票；W4 补上账单、目标、规则、店，见文件头）。
    struct Object: Hashable {
        enum Kind: CaseIterable { case transaction, template, goal, rule, shop }
        let kind: Kind
        let id: UUID
    }

    private let context: ModelContext

    init(context: ModelContext) { self.context = context }

    /// 全部回执，按写入先后（旧 → 新）。
    private lazy var timeline: [ChangeRecord] = {
        let rows = (try? context.fetch(FetchDescriptor<ChangeRecord>())) ?? []
        return rows.filter { !$0.isDeleted }.sorted { $0.persistentModelID < $1.persistentModelID }
    }()

    private lazy var position: [UUID: Int] = {
        var out: [UUID: Int] = [:]
        for (i, r) in timeline.enumerated() { out[r.id] = i }
        return out
    }()

    private var plans: [UUID: UndoPlan?] = [:]
    private lazy var book: IOUEngine.Ledger = IOUEngine.ledger(context: context)
    /// 店表（`.deleteCategory(name:)` 按名字认店、店在不在）。
    private lazy var shops: [TransactionCategory] = alive((try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? [])

    private func plan(_ r: ChangeRecord) -> UndoPlan? {
        if let cached = plans[r.id] { return cached }
        let decoded = r.undoPlan
        plans[r.id] = .some(decoded)
        return decoded
    }

    // MARK: 一条

    private enum Mode { case restore, delete, patch }

    /// 载荷里写着的那一样的样子（比「之后改了哪几格」、一句话里叫它什么）。
    private enum Snapshot {
        case transaction(TransactionSnapshot)
        case template(TemplateSnapshot)
        case goal(VaultGoalSnapshot)
        case rule(RuleSnapshot)
        case shop(CategorySnapshot)
    }

    private struct Target {
        let object: Object
        let mode: Mode
        let snapshot: Snapshot?

        var id: UUID { object.id }
        var isReceipt: Bool { object.kind == .transaction }
        /// 小票那一类的快照（别的类 = nil）。
        var receipt: TransactionSnapshot? {
            if case .transaction(let s)? = snapshot { return s }
            return nil
        }
    }

    /// 后来那条回执对某一样做了什么。
    private enum Touch {
        case patched(Snapshot)              // 写过格子（带它的 before）；放回一样现在还在的东西（改名撤销的 `.restoreCategory`）也算这一种
        case deleted                        // 删了它（它的载荷里是 `.restore*`，而那一样现在不在）
        case created                        // 新记 / 新加了它（载荷里是 `.delete*`）
        case moved                          // 搬了店（`.recategorize`）
        case repaid                         // 给这张欠条记了还款（钱庄账上分到它）
        case other                          // 撤销了一条更早的改动，动过这一样
    }

    func assess(_ record: ChangeRecord, ignoring: Set<UUID>) -> Result {
        // 结构上的（与 `HistoryEngine.undo` 开头那几道验同一次序、同一种原因）。
        if record.undoneAt != nil {
            return refused(Refusal(reason: .alreadyUndone, zh: "这条已经撤销过了。", en: "That one is already undone."))
        }
        guard record.undoable, record.changeKind != .undo, record.payload != nil else {
            return refused(Refusal(reason: .notUndoable, zh: "这条不能撤销。", en: "That one can't be undone."))
        }
        guard let plan = plan(record) else {
            return refused(Refusal(reason: .unreadablePayload, zh: "这条撤不回去了。", en: "That one can't be rolled back."))
        }
        for op in plan.ops {
            if case .custom(let kind, _) = op {
                return refused(Refusal(reason: .unsupported, unsupportedKind: kind,
                                       zh: "这条撤不回去了。", en: "That one can't be rolled back."))
            }
        }

        let targets = targets(of: plan)
        guard !targets.isEmpty else { return Result(verdict: .clean, absorbed: []) }
        let deleting = Set(targets.filter { $0.mode == .delete }.map(\.object))
        let deletingRows = Set(deleting.filter { $0.kind == .transaction }.map(\.id))

        // ① 要删的欠条已经收过 / 还过钱；还有别的欠条指着要删的那一行（只有小票那一类有）。
        if let refusal = debtRefusal(targets: targets, deleting: deletingRows) { return refused(refusal) }
        if let refusal = referenceRefusal(deleting: deletingRows) { return refused(refusal) }

        // ② 之后的回执动过同一样。
        var absorbed: [ChangeRecord] = []
        if let pos = position[record.id] {
            let later = Array(timeline[(pos + 1)...])
            let laterIDs = Set(later.map(\.id))
            let neutral = ignoring.union(later.filter { $0.undoneAt != nil }.map(\.id))
            let expand = targets.contains { $0.isReceipt && $0.mode != .delete && isDebtLike(rowOrSnapshot($0)) }
            for l in later.reversed() where !neutral.contains(l.id) {
                guard let (touched, pure) = touches(of: l, laterIDs: laterIDs, ignoring: ignoring, expand: expand),
                      !touched.isEmpty else { continue }
                let hits = targets.filter { touched[$0.object] != nil }
                guard !hits.isEmpty else { continue }
                if let blocking = hits.first(where: { $0.mode != .delete }), let touch = touched[blocking.object] {
                    return refused(changedRefusal(target: blocking, later: l, touch: touch))
                }
                // 碰到的全是这条要删的那几样：删掉之后与逐条倒着撤一样。只改了这几样格子 / 章的那条随这次一起记成撤销。
                if pure, touched.keys.allSatisfy({ deleting.contains($0) }),
                   touched.values.allSatisfy({ if case .patched = $0 { return true } else { return false } }),
                   awardsOnly(of: l, sourcedAt: deletingRows) {
                    absorbed.append(l)
                }
            }
            // ②b 存进目标里的钱（自动存的、手动存的），之后被取过 ⇒ 撤不了（撤了目标会变负数），先撤那次取钱（文件头第 4 条）。
            if let refusal = withdrawnRefusal(payload: plan, later: later, neutral: neutral) { return refused(refusal) }
        }

        // ②c 撤销造出「同来源、同一天、两条都在跑」的固定进账 ⇒ 撤不了（文件头第 5 条）。
        if let refusal = duplicateIncomeRefusal(record: record, payload: plan, ignoring: ignoring) { return refused(refusal) }

        // ③ 要写回的那一样已经不在（之后被删了，又没有留下回执可以点名）。
        for t in targets where t.mode == .patch && !exists(t) {
            let noun = noun(t.object.kind, t.snapshot)
            return refused(Refusal(reason: .goneLater, objectID: t.id,
                                   zh: "\(noun.zh)已经不在了，撤不了。",
                                   en: "\(noun.enCap) is gone, so this can't be undone."))
        }
        return Result(verdict: .clean, absorbed: absorbed)
    }

    private func refused(_ r: Refusal) -> Result { Result(verdict: .refused(r), absorbed: []) }

    // MARK: 对象

    /// 载荷要动的那几样（同一样只记第一次出现的那一种动法；写回整样优先于删 —— 改名撤销的 `.restoreCategory` 压过同一家店的 `.deleteCategory`）。
    private func targets(of plan: UndoPlan) -> [Target] {
        var out: [Target] = []
        func add(_ kind: Object.Kind, _ id: UUID, _ mode: Mode, _ snap: Snapshot?) {
            let object = Object(kind: kind, id: id)
            if let i = out.firstIndex(where: { $0.object == object }) {
                if out[i].mode == .delete, mode != .delete { out[i] = Target(object: object, mode: mode, snapshot: snap) }
                return
            }
            out.append(Target(object: object, mode: mode, snapshot: snap))
        }
        for op in plan.ops {
            switch op {
            case .restoreTransaction(let s): add(.transaction, s.id, .restore, .transaction(s))
            case .deleteTransaction(let id): add(.transaction, id, .delete, nil)
            case .patchTransaction(let s): add(.transaction, s.id, .patch, .transaction(s))
            case .restoreTemplate(let s): add(.template, s.id, .restore, .template(s))
            case .deleteTemplate(let id): add(.template, id, .delete, nil)
            case .patchTemplate(let s): add(.template, s.id, .patch, .template(s))
            case .restoreVaultGoal(let s): add(.goal, s.id, .restore, .goal(s))
            case .deleteVaultGoal(let id): add(.goal, id, .delete, nil)
            case .patchVaultGoal(let s): add(.goal, s.id, .patch, .goal(s))
            case .restoreRule(let s): add(.rule, s.id, .restore, .rule(s))
            case .deleteRule(let id): add(.rule, id, .delete, nil)
            case .patchRule(let s): add(.rule, s.id, .patch, .rule(s))
            case .restoreCategory(let s): add(.shop, s.id, .restore, .shop(s))
            case .patchCategory(let s): add(.shop, s.id, .patch, .shop(s))
            case .deleteCategory(let name):
                if let id = shopID(named: name) { add(.shop, id, .delete, nil) }
            default: continue
            }
        }
        return out
    }

    /// 后来那条回执动过哪几样、怎么动的；`pure` = 它的载荷只有写格子 / 放回 / 删、外加章（能随删除一起记成撤销的前提之一）。
    /// 返回 nil = 它没有载荷（不改东西的那几种：月结单、街上的东西；或什么都没改的掌柜回执）。
    private func touches(of l: ChangeRecord, laterIDs: Set<UUID>, ignoring: Set<UUID>,
                         expand: Bool) -> ([Object: Touch], Bool)? {
        var touched: [Object: Touch] = [:]
        var pure = true
        func mark(_ kind: Object.Kind, _ id: UUID, _ touch: Touch, overwrite: Bool = false) {
            let object = Object(kind: kind, id: id)
            if overwrite || touched[object] == nil { touched[object] = touch }
        }
        /// 后来那条要「放回」的那一样：现在还在 = 它改过这一样（改名撤销放回旧名那一家店）；不在 = 它删了它。
        func restored(_ kind: Object.Kind, _ snapshot: Snapshot) {
            let object = Object(kind: kind, id: Self.id(of: snapshot))
            touched[object] = exists(object, snapshot: snapshot) ? .patched(snapshot) : .deleted
        }
        if l.changeKind == .undo {
            // 「撤销了 …」：它撤的那条若也在这条之后（或这次当作已撤）= 两相抵消；撤的是更早的一条 = 它把那条动过的东西改回去了。
            let target = l.entityIDs.first
            if let target, laterIDs.contains(target) || ignoring.contains(target) { return nil }
            if let target, let t = position[target].map({ timeline[$0] }), let p = plan(t) {
                for object in targets(of: p).map(\.object) { touched[object] = .other }
            } else {
                // 撤的那条已经不在回执里了（只留 200 条）：只剩 id，五类都按这个 id 算（id 是 UUID，不会串到别的东西上）。
                for id in l.entityIDs.dropFirst() {
                    for kind in Object.Kind.allCases { touched[Object(kind: kind, id: id)] = .other }
                }
            }
            pure = false
        } else {
            guard let p = plan(l) else { return nil }
            for op in p.ops {
                switch op {
                case .patchTransaction(let s): mark(.transaction, s.id, .patched(.transaction(s)))
                case .restoreTransaction(let s): mark(.transaction, s.id, .deleted, overwrite: true)
                case .deleteTransaction(let id): mark(.transaction, id, .created)
                case .recategorize(_, _, let ids):
                    for id in ids { mark(.transaction, id, .moved) }
                    pure = false
                case .revokeAwards, .restoreAwards:
                    continue
                case .patchTemplate(let s): mark(.template, s.id, .patched(.template(s)))
                case .restoreTemplate(let s): restored(.template, .template(s))
                case .deleteTemplate(let id): mark(.template, id, .created)
                case .patchVaultGoal(let s): mark(.goal, s.id, .patched(.goal(s)))
                case .restoreVaultGoal(let s): restored(.goal, .goal(s))
                case .deleteVaultGoal(let id): mark(.goal, id, .created)
                case .patchRule(let s): mark(.rule, s.id, .patched(.rule(s)))
                case .restoreRule(let s): restored(.rule, .rule(s))
                case .deleteRule(let id): mark(.rule, id, .created)
                case .patchCategory(let s): mark(.shop, s.id, .patched(.shop(s)))
                case .restoreCategory(let s): restored(.shop, .shop(s))
                case .deleteCategory(let name):
                    if let id = shopID(named: name) { mark(.shop, id, .created) }
                default:
                    pure = false
                }
            }
        }
        if expand {
            // 动过一笔还款 = 动过它分到的那几张欠条（挂着的、按人先借先还分过来的都算）。
            for object in Array(touched.keys) where object.kind == .transaction {
                for origin in book.originsOf[object.id] ?? [] {
                    mark(.transaction, origin, .repaid)
                }
            }
        }
        return (touched, pure)
    }

    /// 后来那条的章 op 只动挂在这几行上的章。
    private func awardsOnly(of l: ChangeRecord, sourcedAt ids: Set<UUID>) -> Bool {
        guard let p = plan(l) else { return false }
        var awardIDs: [UUID] = []
        for op in p.ops {
            switch op {
            case .revokeAwards(let a), .restoreAwards(let a): awardIDs += a
            default: continue
            }
        }
        guard !awardIDs.isEmpty else { return true }
        let wanted = awardIDs
        let rows = (try? context.fetch(FetchDescriptor<Award>(predicate: #Predicate { wanted.contains($0.id) }))) ?? []
        return rows.allSatisfy { award in award.sourceID.map { ids.contains($0) } ?? false }
    }

    // MARK: ① 欠条

    private func debtRefusal(targets: [Target], deleting: Set<UUID>) -> Refusal? {
        let debts = targets.filter { $0.isReceipt && $0.mode == .delete && isDebtLike(row($0.id).map(TransactionSnapshot.init)) }
        guard !debts.isEmpty else { return nil }
        var hit: [(entry: IOUEngine.Entry, minor: Double)] = []
        for t in debts {
            guard let entry = book.entry(t.id) else { continue }
            let foreign = entry.allocations.filter { !deleting.contains($0.row.id) }
            guard !foreign.isEmpty else { continue }
            hit.append((entry, min(foreign.reduce(0) { $0 + $1.minor }, entry.originalMinor)))
        }
        guard let first = hit.first else { return nil }
        let e = first.entry
        let money = STMoney.exact(BankKit.fromMinor(first.minor, e.code), e.code)
        let who = e.origin.merchant
        var zh: String
        var en: String
        if e.kind == .claim {
            zh = "「\(who)」的报销已经收回 \(money)"
            en = "The \"\(who)\" claim already got \(money) back"
        } else if e.direction == .owedToMe {
            zh = "\(who)的欠条已经收过 \(money)"
            en = "\(who) has already paid back \(money) on that IOU"
        } else {
            zh = "欠\(who)的那张已经还过 \(money)"
            en = "You've already paid \(who) back \(money) on that IOU"
        }
        let more = hit.count - 1
        if more > 0 {
            zh += "（另有 \(more) 张也收过 / 还过钱）"
            en += more == 1 ? " (1 more has payments too)" : " (\(more) more have payments too)"
        }
        return Refusal(reason: .debtRepaid, objectID: e.origin.id,
                       zh: zh + "，撤不了；去钱庄处理。",
                       en: en + ", so this can't be undone. Sort it out in the Bank.")
    }

    /// 还有不在这条回执里的欠条（`splitSourceID` 指着它）—— 删了它，那张欠条就指着一张不在的小票。还款行归 ① 管。
    private func referenceRefusal(deleting: Set<UUID>) -> Refusal? {
        guard !deleting.isEmpty else { return nil }
        let wanted = Array(deleting)
        let rows = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { row in
            row.splitSourceID != nil
        }))) ?? []
        let refs = rows.filter { r in
            guard !r.isDeleted, let src = r.splitSourceID, wanted.contains(src), !deleting.contains(r.id) else { return false }
            return r.kind != .loanRepay
        }
        guard let first = refs.first else { return nil }
        let names = refs.prefix(3).map(\.merchant).joined(separator: "、")
        let namesEn = refs.prefix(3).map(\.merchant).joined(separator: ", ")
        return Refusal(reason: .stillReferenced, objectID: first.splitSourceID,
                       zh: "还有欠条连着这张小票（\(names)），撤不了；去钱庄处理。",
                       en: "IOUs still point at this receipt (\(namesEn)), so this can't be undone. Sort them out in the Bank.")
    }

    // MARK: ②b 存进目标的钱之后被取过

    /// 这条回执要删的小票里，库里还在的存进目标的那几行（金额为正、挂着目标；自动存的、手动「存一笔」的、掌柜替你存的都算，不看来源）存进了哪几个目标（G）；
    /// 之后（`later` 新 → 旧，已撤的 / `ignoring` 里的 `neutral` 不算）某条回执的载荷里删了 G 里某个目标的取钱行（库里还在、挂着同一个目标、金额为负）⇒ 撤不了，
    /// 原因照 `changedRefusal` 的句式（那个目标 `.other`：「这个目标之后又被改过（「…」），先撤那一条。」）、点名那条取钱的回执。
    /// 没有存进目标的行 / 之后没人取过 ⇒ nil（文件头第 4 条）。
    private func withdrawnRefusal(payload: UndoPlan, later: [ChangeRecord], neutral: Set<UUID>) -> Refusal? {
        var goals = Set<UUID>()
        for op in payload.ops {
            guard case .deleteTransaction(let id) = op, let tx = row(id), tx.amount > 0, let goalID = tx.vaultGoalID else { continue }
            goals.insert(goalID)
        }
        guard !goals.isEmpty else { return nil }
        for l in later.reversed() where !neutral.contains(l.id) {
            guard let p = plan(l) else { continue }
            for op in p.ops {
                guard case .deleteTransaction(let id) = op, let tx = row(id), tx.amount < 0,
                      let goalID = tx.vaultGoalID, goals.contains(goalID) else { continue }
                let snapshot = goal(goalID).map { Snapshot.goal(VaultGoalSnapshot($0)) }
                let target = Target(object: Object(kind: .goal, id: goalID), mode: .patch, snapshot: snapshot)
                return changedRefusal(target: target, later: l, touch: .other)
            }
        }
        return nil
    }

    // MARK: ②c 撤销造出两条同来源、同一天、都在跑的固定进账

    /// 28 进账档撞上时那一句（`BillCopy.incomeBubble(.duplicate)` 的原文，逐字照抄：那是 Screens 层的文案，Domain 层不去调它）。那边改字时这里要跟着改。
    private static let duplicateIncomeZh = "已经有一条一样的在跑了：同一个来源、同一天只留一条。要改金额、日子，去改下面那一条。"
    private static let duplicateIncomeEn = "One like this is already running: same source, same day, only one is kept. To change the amount or day, edit the one below."

    /// 这条回执要恢复 / 写回的固定进账里，有没有哪一条撤完会和另一条「同来源、同一天、都在跑」（判据 `IncomeEngine.runningFixedIncome`）。只管固定进账，固定账单（支出）不管。
    /// 撤销造出来的才挡：这一条现在就已经和别的同来源同一天在跑 ⇒ 不挡。话见文件头第 5 条。
    private func duplicateIncomeRefusal(record: ChangeRecord, payload: UndoPlan, ignoring: Set<UUID>) -> Refusal? {
        for op in payload.ops {
            let before: TemplateSnapshot
            switch op {
            case .patchTemplate(let s), .restoreTemplate(let s): before = s
            default: continue
            }
            // 进账、在跑才可能撞（写回的样子只改下一张和跳过记号，这两格与此无关，先在载荷上筛，免得每条回执都去算一遍）。
            guard LedgerEntryKind(rawValue: before.entryKind ?? "") == .income, before.isActive else { continue }
            var back = before
            if case .patchTemplate = op { back = HistoryEngine.templateAfterUndo(of: record, before: before, context: context) }
            guard let source = back.categoryName.flatMap({ IncomeSource(rawValue: $0) }) else { continue }
            let current = template(back.id)
            if current == nil, case .patchTemplate = op { continue }                      // 要写回的那一条已经不在：③ 管
            if let current, current.isActive, current.anchorDay == back.anchorDay, current.categoryName == source.rawValue { continue }
            guard let other = IncomeEngine.runningFixedIncome(source: source, day: back.anchorDay, context: context),
                  other.id != back.id else { continue }

            // 让另一条在跑的那条回执：这条回执之后、没撤的，新 → 旧找第一条。
            var cause: ChangeRecord?
            if let pos = position[record.id] {
                for l in timeline[(pos + 1)...].reversed() where l.undoneAt == nil {
                    guard let p = plan(l),
                          p.ops.contains(where: { Self.keepsRunning($0, other: other.id, source: source, day: back.anchorDay) }) else { continue }
                    cause = l
                    break
                }
            }
            if let cause {
                if ignoring.contains(cause.id) { continue }                                // 一组里后记的、会先撤：撤完另一条就没了
                let target = Target(object: Object(kind: .template, id: back.id), mode: .patch,
                                    snapshot: Snapshot.template(current.map(TemplateSnapshot.init) ?? before))
                return changedRefusal(target: target, later: cause, touch: .other)
            }
            return Refusal(reason: .changedLater, objectID: back.id, zh: Self.duplicateIncomeZh, en: Self.duplicateIncomeEn)
        }
        return nil
    }

    /// 这个 op 让 `other` 这条固定进账成了「在跑的、这个来源、这一天」：新加了它（撤销它的那条载荷里是 `.deleteTemplate`），或它被再开了 / 改到这一天 / 改成这个来源
    /// （那条回执写回的是它改之前的样子：停着、别的日子、别的来源）。
    private static func keepsRunning(_ op: UndoOp, other: UUID, source: IncomeSource, day: Int) -> Bool {
        switch op {
        case .deleteTemplate(let id):
            return id == other
        case .patchTemplate(let s), .restoreTemplate(let s):
            return s.id == other && (!s.isActive || s.anchorDay != day || s.categoryName != source.rawValue)
        default:
            return false
        }
    }

    // MARK: ② 之后又改过

    private func changedRefusal(target: Target, later l: ChangeRecord, touch: Touch) -> Refusal {
        let current = currentSnapshot(target.object, like: target.snapshot)
        let noun = noun(target.object.kind, current ?? target.snapshot)
        let title = (zh: Self.clip(l.titleZh), en: Self.clip(l.titleEn))
        let canFirst = HistoryEngine.canUndo(l)
        let tailZh = canFirst ? "先撤那一条。" : "原样退不回去了。"
        let tailEn = canFirst ? "Undo that one first." : "It can't go back as it was."
        func make(_ reason: Refusal.Reason, _ fields: [Refusal.Field], zh: String, en: String) -> Refusal {
            Refusal(reason: reason, objectID: target.id, laterRecordID: l.id, fields: fields,
                    zh: "\(zh)（「\(title.zh)」），\(tailZh)", en: "\(en) (\"\(title.en)\"). \(tailEn)")
        }
        switch touch {
        case .deleted:
            return make(.goneLater, [], zh: "\(noun.zh)之后被删了", en: "\(noun.enCap) was deleted since")
        case .repaid:
            return make(.changedLater, [], zh: "\(noun.zh)之后又有还款", en: "\(noun.enCap) has had a repayment since")
        case .moved:
            return make(.changedLater, [.shop], zh: "\(noun.zh)之后又改过店", en: "\(noun.enCap) had its shop changed since")
        case .patched(let before):
            guard let current else {
                return make(.goneLater, [], zh: "\(noun.zh)之后被删了", en: "\(noun.enCap) was deleted since")
            }
            let fields = Self.diff(before, current)
            let named = fields.filter { $0 != .other }
            guard !named.isEmpty else {
                return make(.changedLater, fields, zh: "\(noun.zh)之后又被改过", en: "\(noun.enCap) was changed since")
            }
            return make(.changedLater, named,
                        zh: "\(noun.zh)之后又改过\(named.map(\.zh).joined(separator: "、"))",
                        en: "\(noun.enCap) had its \(named.map(\.en).joined(separator: ", ")) changed since")
        case .created, .other:
            return make(.changedLater, [], zh: "\(noun.zh)之后又被改过", en: "\(noun.enCap) was changed since")
        }
    }

    /// 两份同一类快照差在哪几格（归成用户认得的几样，按 `Field` 的次序）；不是同一类 = 看不出（空）。
    private static func diff(_ a: Snapshot, _ b: Snapshot) -> [Refusal.Field] {
        switch (a, b) {
        case let (.transaction(x), .transaction(y)): return diff(x, y)
        case let (.template(x), .template(y)): return diff(x, y)
        case let (.goal(x), .goal(y)): return diff(x, y)
        case let (.rule(x), .rule(y)): return diff(x, y)
        case let (.shop(x), .shop(y)): return diff(x, y)
        default: return []
        }
    }

    /// 两份快照差在哪几格（归成用户认得的几样，按 `Field` 的次序）。
    static func diff(_ a: TransactionSnapshot, _ b: TransactionSnapshot) -> [Refusal.Field] {
        var out = Set<Refusal.Field>()
        // S3：别人付的 AA 的一共 / 几个人（`splitTotal` / `splitPeople`）是「这笔钱怎么分」的那句交代，归在金额这一样里。
        if a.amount != b.amount || a.currencyCode != b.currencyCode
            || a.splitTotal != b.splitTotal || a.splitPeople != b.splitPeople { out.insert(.amount) }
        if a.date != b.date { out.insert(.time) }
        if a.note != b.note { out.insert(.note) }
        if a.category != b.category { out.insert(.shop) }
        if a.merchant != b.merchant { out.insert(.merchant) }
        if a.splitTag != b.splitTag || a.taxTag != b.taxTag || a.taxNote != b.taxNote
            || a.warrantyUntil != b.warrantyUntil || a.serialNumber != b.serialNumber || a.entryKind != b.entryKind {
            out.insert(.stickers)
        }
        if a.settledAt != b.settledAt { out.insert(.settled) }
        if a.photoFileName != b.photoFileName { out.insert(.photo) }
        if a.latitude != b.latitude || a.longitude != b.longitude || a.locationName != b.locationName || a.isOnline != b.isOnline {
            out.insert(.location)
        }
        if a.cardName != b.cardName || a.accountName != b.accountName || a.project != b.project || a.quantity != b.quantity
            || a.unit != b.unit || a.splitSourceID != b.splitSourceID || a.vaultGoalID != b.vaultGoalID || a.source != b.source
            || a.billID != b.billID || a.createdAt != b.createdAt {
            out.insert(.other)
        }
        return Refusal.Field.allCases.filter { out.contains($0) }
    }

    /// 固定账单 / 进账：金额、备注、店归得进 `Field`；名字、日子、下一张、停开、先问我、算不算电力都归「别的」。
    static func diff(_ a: TemplateSnapshot, _ b: TemplateSnapshot) -> [Refusal.Field] {
        var out = Set<Refusal.Field>()
        if a.amount != b.amount || a.currency != b.currency { out.insert(.amount) }
        if a.note != b.note { out.insert(.note) }
        if a.categoryName != b.categoryName { out.insert(.shop) }
        if a.merchant != b.merchant || a.period != b.period || a.nextDueDate != b.nextDueDate || a.isActive != b.isActive
            || a.anchorDay != b.anchorDay || a.entryKind != b.entryKind || a.accountName != b.accountName
            || a.askFirst != b.askFirst || a.lastPostedAt != b.lastPostedAt || a.skippedPeriodKey != b.skippedPeriodKey
            || a.countsInPower != b.countsInPower {
            out.insert(.other)
        }
        return Refusal.Field.allCases.filter { out.contains($0) }
    }

    /// 金库目标：目标金额归进金额；名字、截止、自动存、存到了、排序都归「别的」。
    static func diff(_ a: VaultGoalSnapshot, _ b: VaultGoalSnapshot) -> [Refusal.Field] {
        var out = Set<Refusal.Field>()
        if a.target != b.target || a.currencyCode != b.currencyCode { out.insert(.amount) }
        if a.name != b.name || a.deadline != b.deadline || a.autoSaveAmount != b.autoSaveAmount || a.sortOrder != b.sortOrder
            || a.createdAt != b.createdAt || a.completedAt != b.completedAt || a.archivedAt != b.archivedAt {
            out.insert(.other)
        }
        return Refusal.Field.allCases.filter { out.contains($0) }
    }

    /// 规则：商户、店归得进 `Field`；你定的 / 掌柜学的归「别的」。⚠️ `hitCount` 不比（规则替你定一次店就 +1、不写回执，见文件头；
    /// 撤销写回规则时也不倒回它，`RuleSnapshot.apply(to:keepingHitCount:)`）。
    static func diff(_ a: RuleSnapshot, _ b: RuleSnapshot) -> [Refusal.Field] {
        var out = Set<Refusal.Field>()
        if a.merchantKeyword != b.merchantKeyword { out.insert(.merchant) }
        if a.category != b.category { out.insert(.shop) }
        if a.isUserDefined != b.isUserDefined || a.createdAt != b.createdAt { out.insert(.other) }
        return Refusal.Field.allCases.filter { out.contains($0) }
    }

    /// 店：名字、额度、开关门、顺序、招牌图标都归「别的」（`Field` 里没有对得上的那一样，话说「之后又被改过」+ 后来那条的标题）。
    static func diff(_ a: CategorySnapshot, _ b: CategorySnapshot) -> [Refusal.Field] {
        a == b ? [] : [.other]
    }

    // MARK: 小工具

    private func row(_ id: UUID) -> Transaction? {
        ((try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.id == id }))) ?? [])
            .first { !$0.isDeleted }
    }

    private func rowOrSnapshot(_ t: Target) -> TransactionSnapshot? {
        row(t.id).map(TransactionSnapshot.init) ?? t.receipt
    }

    private func alive<T: PersistentModel>(_ rows: [T]) -> [T] { rows.filter { !$0.isDeleted } }

    /// 现在叫这个名字的那家店（先比原样、再比折叠键 —— 同执行器 `deleteCategory(named:)`）。
    private func shopID(named name: String) -> UUID? {
        if let hit = shops.first(where: { $0.name == name }) { return hit.id }
        let key = TransactionManager.categoryFoldKey(name)
        return shops.first { TransactionManager.categoryFoldKey($0.name) == key }?.id
    }

    /// 店按 id 找；找不到再按快照里的名字（同执行器 `patchCategory`）。
    private func shop(_ id: UUID, name: String?) -> TransactionCategory? {
        shops.first { $0.id == id } ?? name.flatMap { n in shops.first { $0.name == n } }
    }

    private func template(_ id: UUID) -> RecurringTemplate? {
        alive((try? context.fetch(FetchDescriptor<RecurringTemplate>(predicate: #Predicate { $0.id == id }))) ?? []).first
    }

    private func goal(_ id: UUID) -> VaultGoal? {
        alive((try? context.fetch(FetchDescriptor<VaultGoal>(predicate: #Predicate { $0.id == id }))) ?? []).first
    }

    private func rule(_ id: UUID) -> CategoryRule? {
        alive((try? context.fetch(FetchDescriptor<CategoryRule>())) ?? []).first { $0.id == id }
    }

    /// 这一样现在还在不在。
    private func exists(_ t: Target) -> Bool { exists(t.object, snapshot: t.snapshot) }

    private func exists(_ object: Object, snapshot: Snapshot?) -> Bool {
        currentSnapshot(object, like: snapshot) != nil
    }

    /// 这一样现在的样子（不在 = nil）。店按 id、再按快照里的名字找。
    private func currentSnapshot(_ object: Object, like snapshot: Snapshot?) -> Snapshot? {
        switch object.kind {
        case .transaction: return row(object.id).map { .transaction(TransactionSnapshot($0)) }
        case .template: return template(object.id).map { .template(TemplateSnapshot($0)) }
        case .goal: return goal(object.id).map { .goal(VaultGoalSnapshot($0)) }
        case .rule: return rule(object.id).map { .rule(RuleSnapshot($0)) }
        case .shop:
            var name: String?
            if case .shop(let s)? = snapshot { name = s.name }
            return shop(object.id, name: name).map { .shop(CategorySnapshot($0)) }
        }
    }

    private static func id(of snapshot: Snapshot) -> UUID {
        switch snapshot {
        case .transaction(let s): return s.id
        case .template(let s): return s.id
        case .goal(let s): return s.id
        case .rule(let s): return s.id
        case .shop(let s): return s.id
        }
    }

    /// 欠条 / 报销那一档（钱庄账上会有还款分到它的）。
    private func isDebtLike(_ s: TransactionSnapshot?) -> Bool {
        switch Self.kind(s) {
        case .loanOut?, .reimbursable?: return true
        default: return false
        }
    }

    /// 这一样叫什么：店里的小票 / 欠条 / 还款 / 报销 / 别的钱庄行；固定账单 / 固定进账；店；目标；规则。
    private func noun(_ kind: Object.Kind, _ s: Snapshot?) -> (zh: String, enCap: String) {
        switch kind {
        case .transaction:
            var receipt: TransactionSnapshot?
            if case .transaction(let t)? = s { receipt = t }
            return Self.noun(receipt)
        case .template:
            if case .template(let t)? = s, LedgerEntryKind(rawValue: t.entryKind ?? "") == .income {
                return ("这条固定进账", "That fixed income")
            }
            return ("这条固定账单", "That fixed bill")
        case .goal: return ("这个目标", "That goal")
        case .rule: return ("这条规则", "That rule")
        case .shop: return ("这家店", "That shop")
        }
    }

    private static func noun(_ s: TransactionSnapshot?) -> (zh: String, enCap: String) {
        guard s?.entryKind != nil else { return ("这张小票", "That receipt") }
        switch kind(s) {
        case .loanOut?: return ("这张欠条", "That IOU")
        case .loanRepay?: return ("这笔还款", "That repayment")
        case .reimbursable?: return ("这张报销", "That claim")
        default: return ("这一笔", "That entry")
        }
    }

    /// 快照的资金档位（同 `Transaction.kind`：没写 = nil，不认识的串 = nil）。
    private static func kind(_ s: TransactionSnapshot?) -> LedgerEntryKind? {
        guard let raw = s?.entryKind else { return nil }
        return LedgerEntryKind(rawValue: raw)
    }

    /// 回执标题放进一句话里时截短（中英都按字符数，超出用「…」）。
    private static func clip(_ s: String, _ n: Int = 24) -> String {
        s.count <= n ? s : String(s.prefix(n - 1)) + "…"
    }
}
