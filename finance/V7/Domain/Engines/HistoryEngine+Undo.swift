//
//  HistoryEngine+Undo.swift
//  finance · v7 引擎 E5（契约 §5.5 `undo` / `canUndo`；§1.5 `UndoOp` 全部 case）
//
//  回执的撤销执行器：把一条回执的 `UndoPlan` **原样退回去**（UI-SPEC §3.14「回执」：撤销 = 原样退回去，章跟着退；
//  撤销过的保留并标记，UI 划掉）。⛔ 不改 C1 的 `HistoryEngine.swift` 核心，这里只是 extension。
//
//  姿势（照 HistoryEngine.swift 文件头「先改库 → 再 record」）：
//  1. 先验，一条 op 都不执行：撤销过的 → `.alreadyUndone`；`undoable == false` / 没有载荷 / 本身是「撤销了 …」→
//     `.notUndoable`；载荷解不开 → `.unreadablePayload`；含 `.custom` → `.unsupported`；降级库 → 拒写（同 TransactionManager）。
//  2. **逆序**执行 `ops`（每个 op 的语义见 `UndoRun.execute`）；任何一步抛错 → `context.rollback()`，库一点不动。
//  3. `undoneAt = now`，再 `record(kind: .undo, actor:, title: 「撤销了 …」, undo: nil)` —— 这一次 save 把上面全部改动一起落库。
//  4. 落库之后才写设置（`.setBillingDay`），才补发事件（让街、小组件、别的引擎跟上）。
//
//  章往哪个方向走**只看 ops**（总控 11-09，E7 发现）：`.revokeAwards` 收、`.restoreAwards` 放回。
//  ⛔ 不按回执的 `awardIDs` 一律收章 —— 删小票的回执里章 id 同时在 `awardIDs` 和 `.restoreAwards` 里，撤销删除要把章放回来。
//  唯一的「跟着走」：撤销把章的来源**删掉**时（`.deleteTransaction` 删小票、`.deleteDayClose` 删日结单），挂在它上面
//  还算数的章 / 封一起收（来源都没了，章不能还算数；StampEngine 收到 `receiptDeleted` 也是这么做的）。
//  放回的方向不猜：放回小票时章由 ops 里的 `.restoreAwards` 带回，或由补发的 `receiptWritten` 让 StampEngine 翻回原来那一枚。
//
//  补发的事件（去重、按执行顺序；最后是 `awardsChanged`（动过章才发）和 `historyChanged`）：
//  · 小票：放回 → `receiptWritten`，写回字段 → `receiptPatched`，删 → `receiptDeleted`（删掉的那张不再发它的 written / patched）；
//  · 店（放回 / 写回 / 删 / 搬小票）→ `shopsChanged`；额度变了另发 `limitChanged(shopName:)`；
//    搬小票（`.recategorize`）只发一次 `shopsChanged`，不逐张发 `receiptPatched`（与 E2 合并 / 改名时的发法一致）；
//  · 日结单：放回 → `dayClosed`，删 → `dayReopened`；电力 → `powerChanged`；固定账单 / 自动进账 → `billsChanged`；
//  · 结账日 → `settingsChanged(key: "billingDay")`（键名同 E1 `PeriodEngine.settingsKey`；这里⛔ 不引用别的引擎的类型）；
//  · 规则、金库目标、保修、街上的东西、月结单的行没有专门的事件，只靠最后那条 `historyChanged`。
//
//  撞车（之后又改过，原样退不回去）→ `.conflict`，整趟回滚，回执不标撤销：
//  · 放回一家店，而别的店（不同 id）已经叫这个名字（店名唯一，硬插会把那家店覆盖掉）；
//  · 删一家店，而库里已经没有叫载荷里那个名字的店（之后又改过名 —— 先撤销后面那条）；
//  · 撤销开店，而店里已经记了小票（删了招牌小票就无处可去 —— 不想要这家店请关店）；
//  · 放回一张日结单，而那天已经又收过一次（同一天只能有一张）；
//  · 小票 / 欠条 / 还款那几行，以及固定账单 / 进账、金库目标、规则、店（W4 · 清单 A5）：执行之前先过 `HistoryUndoAudit`
//    （`HistoryEngine+UndoCheck.swift`，FX-C）—— 写回整样的那一样（`.patch*`、放回时那一样又在的 `.restore*`）在这条回执之后
//    又被动过（自动打的账单、自动存满的目标也算）/ 已经不在、要删的欠条收过钱、还有欠条指着要删的小票 → `.conflict`，一条 op 都不执行。
//    （改前：这四类拿整份快照写回去，之后别的改动被一起带回去 —— 撤旧的改价把下一张带回已经打过的那天、撤旧的设额度把关掉的店重新开张。）
//  执行器里「写回字段的 op 找不到那一样就跳过」只剩兜底（判定已经把这种情况拦在前面）。
//
//  撤一张**自动打出来**的固定账单 / 固定进账（RULINGS H3-88，W4 追加）：那一期记成跳过，下一趟维护不再打。
//  认法 `autoPostedPeriod`：actor `.auto` 的 `postBill` / `addIncome`，载荷里有 `.patchTemplate(打之前的模板)` 和 `.deleteTransaction(打出来的那张)`
//  —— 只有 `BillsEngine.runDue` 打的是这个样子（50「打这张」actor 是我；App 自己的月费那条载荷里没有模板）。
//  记法照 50「这月没有 · 跳过」（`BillsEngine.skipThisPeriod`）那两步：`skippedPeriodKey` = 那一期的账期键（`BankKit.periodKey`，`runDue` 比的就是它），
//  下一张前进一期（`TransactionManager.advanceDueDate`，`BillsEngine.advance` 包的就是它）。不另造字段，不另记一条回执 ——
//  「撤销了 …」那一条就是这次的记录；它本身撤不了（同所有「撤销了 …」）。
//  ⚠️ 这里调了 `BankKit`（E3 的共用小工具）算账期键：「跳过」的判据只在那里有一份，自己再写一份会和 `runDue` 对不上。
//  连着撤两期、先撤新的再撤旧的：撤旧的那一次**不把下一张和跳过记号往回拨**（`HistoryEngine.undoingAutoPost`）。撤新的时模板已经被写成「下一张往后走了一期、跳过 = 新的那一期」，
//  旧的那条载荷里的整份模板是「打旧的那一期之前」的样子，原样盖回去会把下一张拨回已经撤过的那一期、把跳过记号变回旧的那一期 ⇒ 下一趟维护把新的那一期又打出来（工资还连金库自动存再存一次）。
//  更早的几期不用也记跳过：`runDue` 只从模板的下一张往后打，下一张不往回拨，它们本来就不会再被打到。
//
//  撤一条**不是自动打的**固定账单 / 固定进账改动（改价 / 改名 / 改日子 / 停 / 再开 / 「这月没有 · 跳过」；载荷是 `.patchTemplate(改动之前的整份模板)`）：
//  所有者 2026-11-17 定（选 B）—— 撤销对账单的任何一次改动，都不许让已经撤掉（记成跳过）的那一期重新被记上。
//  病根同上：改动之前的整份模板里，下一张和跳过记号是**那次改动之前**的；改动之后自动打的那几期虽然撤了（各自往前走、记了跳过），整份写回去就全回去了
//  ⇒ 下一趟维护把撤掉的那一期又打一张（例：视频会员 10.20 改价，11.06 那期按新价自动打了、撤了；再撤改价 ⇒ 下一张回到 11.06、11 月的跳过没了 ⇒ 11.06 又被打一张）。
//  修法 `HistoryEngine.templateAfterUndo(of:before:context:)`（执行器与三张撤销确认小票共用）：整份写回的基础上只改下一张和跳过记号两格 ——
//  找出这条回执**之后**（回执按写入先后，同 `HistoryUndoAudit`）已经撤销了的、这条账单自动打出来的那几期，只留写回之后的下一张那一期或之后的：
//  · 没有这样的期 ⇒ 与整份写回逐字相同；
//  · 有 ⇒ 从写回之后的下一张起按日程数到最晚的那一期：这几张里没有「改动之前本来就没打、撤改动该带回来」的 ⇒ 下一张越过最晚那一期、跳过记号 = 最晚那一期
//    （改价 / 改名 / 撤自动打的那一期都是这一种）；有该带回来的（例：撤「这月没有 · 跳过」，那一期本来就没打过），而要挡住的只有一期 ⇒ 下一张不动、跳过记号 = 要挡的那一期。
//  ⚠️ 数据模型的限制：模板上只有一个 `skippedPeriodKey`，只记得下一期。该带回来的有、而要挡住的又不止一期（一个记号装不下）时，退成第一种：
//  撤掉的那几期一律不回来，代价是该带回来的那几期也不补了（宁可少补、不许把撤掉的重新打）。要补就得给模板加字段，所有者没要求。
//
//  改名的撤销（E2 的载荷 `[.restoreCategory(旧行), .deleteCategory(新名), .recategorize(新名 → 旧名), …patch]`）：
//  删新名那一行时认出它和同一份载荷里的 `.restoreCategory` 是同一家店（同 id、名字不同），就把**所有**还写着新名字的地方
//  （小票、规则、固定账单、保修、月结单的行）一起改回旧名 —— 改名之后才记在新名下的小票也跟回去（店是同一家）。
//  因此月结单的行不再依赖 E2 `ShopsEngine.install()` 里那个补救处理器（E5-NOTES ⑤ 请总控删）。
//

import Foundation
import SwiftData

extension HistoryEngine {

    /// 撤销失败的原因。`.conflict` 带两种语言的一句话，UI 可以原样给用户看。
    enum UndoError: Error, Equatable {
        /// 这条回执本来就不能撤销（`undoable == false`、没有载荷、或它本身就是一条「撤销了 …」）。
        case notUndoable
        /// 已经撤销过了（`undoneAt != nil`）——「撤销两次报错」。
        case alreadyUndone
        /// 载荷解不开（版本不认识的 op 之类）。
        case unreadablePayload
        /// `.custom` 或执行器不认识的写法（参数是 kind）。
        case unsupported(String)
        /// 之后又改过，原样退不回去（见文件头「撞车」）。
        case conflict(zh: String, en: String)
    }

    /// 结构上能不能撤：可撤销、还没撤销过、不是「撤销了 …」本身、载荷解得开且不含 `.custom`。
    /// ⚠️ 不看撞车（之后又改过、欠条收过钱）。给用户看「能不能点」一律用 `canUndo(_:context:)`（`HistoryEngine+UndoCheck.swift`）。
    static func canUndo(_ record: ChangeRecord) -> Bool {
        guard record.undoable, record.undoneAt == nil, record.changeKind != .undo,
              let plan = record.undoPlan else { return false }
        return !plan.ops.contains { if case .custom = $0 { return true } else { return false } }
    }

    /// 撤销一条回执（见文件头）。成功返回新记的那条「撤销了 …」回执（不可撤销）。
    /// - Parameter actor: 谁撤销的（52 屏点「撤销」= `.me`；掌柜替你撤 = `.keeper`）。
    @discardableResult
    static func undo(_ record: ChangeRecord, actor: ChangeActor = .me,
                     context: ModelContext) throws -> ChangeRecord {
        guard record.undoneAt == nil else { throw UndoError.alreadyUndone }
        guard record.undoable, record.changeKind != .undo, let payload = record.payload else {
            throw UndoError.notUndoable
        }
        guard let plan = try? JSONDecoder().decode(UndoPlan.self, from: payload) else {
            throw UndoError.unreadablePayload
        }
        for op in plan.ops {
            if case .custom(let kind, _) = op { throw UndoError.unsupported(kind) }
        }
        guard !SharedModelContainer.shared.isDegraded else { throw LedgerIntentError.databaseUnavailable }
        // 撤之前先看撤不撤得干净（FX-C，`HistoryEngine+UndoCheck.swift`）：之后又被动过的、欠条收过钱的 → `.conflict`，一行不写。
        let audit = HistoryUndoAudit(context: context).assess(record, ignoring: [])
        if let refusal = audit.verdict.refusal { throw refusal.error }

        let run = UndoRun(plan: plan, context: context, now: StreetClock.now(), record: record)
        let undoRecord: ChangeRecord
        do {
            for op in plan.ops.reversed() { try run.execute(op) }
            record.undoneAt = run.now
            // 后来只改了被删那一行格子 / 章的几条：行已经不在，它们随这次一起算撤销（与逐条倒着撤的结果一致）。
            for later in audit.absorbed { later.undoneAt = run.now }
            undoRecord = try HistoryEngine.record(
                kind: .undo, actor: actor,
                title: (zh: "撤销了 \(record.titleZh)", en: "Undone · \(record.titleEn)"),
                undo: nil, entityIDs: [record.id] + record.entityIDs, context: context)
        } catch {
            context.rollback()
            throw error
        }
        run.applySettings()
        run.postEvents()
        return undoRecord
    }

    /// 自动打出来的那一张：打的是哪条账单、哪一期（= 打之前模板的下一张）。见文件头 H3-88。
    struct AutoPostedPeriod: Equatable {
        let templateID: UUID
        let due: Date
    }

    /// 这条回执是不是账单到日子自动打出来的那一张（`BillsEngine.runDue`）；是 ⇒ 撤它时那一期记成跳过。别的回执 = nil。
    /// 撤销确认小票（`propose_undo`）用同一个认法摆稿图 171 的第二张卡（「这一期 · 记成跳过 · 不再自动打」那几行，`AssistantUndoPlan.makeAutoPosted`）。
    static func autoPostedPeriod(_ record: ChangeRecord) -> AutoPostedPeriod? {
        guard record.changeActor == .auto, record.changeKind == .postBill || record.changeKind == .addIncome,
              let ops = record.undoPlan?.ops else { return nil }
        var template: TemplateSnapshot?
        var printed = false
        for op in ops {
            switch op {
            case .patchTemplate(let s): if template == nil { template = s }
            case .deleteTransaction: printed = true
            default: continue
            }
        }
        guard let template, printed else { return nil }
        return AutoPostedPeriod(templateID: template.id, due: template.nextDueDate)
    }

    /// 打了一期之后撤它、「只退这一期」时这条账单的样子：打之前的模板，外加那一期记成跳过、下一张前进一期（同 `BillsEngine.skipThisPeriod` 的两步）。
    /// 不看这条账单现在的样子，所以连着撤两期时不能直接拿它写回 —— 撤自动打的那一期用 `undoingAutoPost(_:current:)`（它在这个函数上加了「不往回拨」）。
    static func skippingPeriod(_ before: TemplateSnapshot) -> TemplateSnapshot {
        var after = before
        after.skippedPeriodKey = BankKit.periodKey(for: before.nextDueDate)
        let next = TransactionManager.advanceDueDate(before.nextDueDate, period: before.period, anchorDay: before.anchorDay,
                                                     calendar: StreetClock.calendar)
        if next > before.nextDueDate { after.nextDueDate = next }
        return after
    }

    /// 撤了自动打（进）的那一期之后，这条账单写回的**底样** —— 只管「撤的是自动打的那一期」这一种，且只看这条账单现在的样子（`current`）；
    /// 撤销时真正写回的样子走 `templateAfterUndo(of:before:context:)`（它拿这个当底样，再处理「之后撤掉的几期」）。
    /// 规矩：先是 `skippingPeriod(before)`（打之前的模板 + 那一期记成跳过 + 下一张前进一期，别的格子照它）；
    /// **但**这条账单现在（`current`）的下一张已经比这个更晚（后面几期自动打的已经先撤掉，各自往前走过、记过跳过）⇒ 下一张和跳过记号照现在的，不往回拨、不盖掉。
    /// 现在的下一张不比它晚（只撤一期的正常情形：现在的下一张正是 `skippingPeriod(before)` 的下一张）⇒ 与 `skippingPeriod(before)` 逐字相同。
    /// `current` = nil（取不到这条账单）或不是同一条 ⇒ 同 `skippingPeriod(before)`。
    static func undoingAutoPost(_ before: TemplateSnapshot, current: TemplateSnapshot?) -> TemplateSnapshot {
        var after = skippingPeriod(before)
        if let current, current.id == before.id, current.nextDueDate > after.nextDueDate {
            after.nextDueDate = current.nextDueDate
            after.skippedPeriodKey = current.skippedPeriodKey
        }
        return after
    }

    /// 撤一条回执里的 `.patchTemplate(before)` 时，这条账单该写回的样子 —— 执行器（`UndoRun.execute` 的 `.patchTemplate`）与撤销确认小票
    /// （`AssistantUndoPlan.makeAutoPosted` / `makeAutoLogged` 的「下一期」、`AssistantUndoFieldLines.make` 的「下一张回到」等格）共用这一个函数。规矩见文件头。
    /// 1. 底样 `base`：这条回执是撤自动打的那一期（`autoPostedPeriod(record)` 指向这条账单）⇒ `undoingAutoPost(before, current: 库里这条账单现在的样子)`；别的回执 = `before` 整份。
    /// 2. 「之后撤掉的几期」P：这条回执之后（回执按写入先后，`persistentModelID` 的次序，同 `HistoryUndoAudit.timeline`；不按时刻）、已经撤销了（`undoneAt != nil`）、
    ///    并且是这条账单自动打出来的那一期的回执，各取那一期的账期键（`BankKit.periodKey(for: 那一期的到期日)`）；只留在 `base` 的下一张那一期**或之后**的
    ///    （按日子比 —— `BankKit.periodRange(containing:)` 的下界，不拿账期键的字符串比大小）。P 空 ⇒ 返回 `base`（与改前逐字相同）。
    /// 3. 从 `base` 的下一张起按写回之后的日程（`TransactionManager.advanceDueDate`，同 `BillsEngine.advance`）往后数，数到 P 里最晚那一期为止，记下这几张的日子 D
    ///    （最多数 `BillsEngine.maxCatchUp` 张，推不动就停 —— 同 `runDue`；停了 ⇒ 返回 `base`）；数完之后的第一张记作 d。
    /// 4. D 里「该补的」= 账期键不在 P 里、也不等于 `base.skippedPeriodKey` 的那几张（撤这次改动本来就该把它们带回来）。
    ///    · 没有该补的 ⇒ `nextDueDate = d`、`skippedPeriodKey` = P 里最晚那一期；
    ///    · 有该补的、而要挡住的只有一期（P 只有一期，且 `base.skippedPeriodKey` 不是 D 里要挡的另一期）⇒ 下一张不动，`skippedPeriodKey` = 那一期；
    ///    · 有该补的、要挡住的又不止一期（一个跳过记号装不下）⇒ 照第一种（下一张越过最晚那一期）：撤掉的几期一律不回来，该补的那几张也就不补了 ——
    ///      这是数据模型（跳过只记一期）的限制，见文件头。
    /// 5. 别的格子（金额、名字、日子、停开、备注、先问我、电力、`lastPostedAt` …）一律照 `base`。
    static func templateAfterUndo(of record: ChangeRecord, before: TemplateSnapshot, context: ModelContext) -> TemplateSnapshot {
        var base = before
        if autoPostedPeriod(record)?.templateID == before.id {
            base = undoingAutoPost(before, current: BillsEngine.bill(id: before.id, context: context).map(TemplateSnapshot.init))
        }
        // 之后撤掉的几期（P）。
        let timeline = ((try? context.fetch(FetchDescriptor<ChangeRecord>())) ?? [])
            .filter { !$0.isDeleted }
            .sorted { $0.persistentModelID < $1.persistentModelID }
        guard let position = timeline.firstIndex(where: { $0.id == record.id }) else { return base }
        let floorStart = BankKit.periodRange(containing: base.nextDueDate).lowerBound
        var undone: [(key: String, start: Date)] = []
        for later in timeline[(position + 1)...] where later.undoneAt != nil {
            guard let auto = autoPostedPeriod(later), auto.templateID == before.id else { continue }
            let start = BankKit.periodRange(containing: auto.due).lowerBound
            if start >= floorStart { undone.append((key: BankKit.periodKey(for: auto.due), start: start)) }
        }
        guard let last = undone.max(by: { $0.start < $1.start }) else { return base }

        // 从下一张起数到最晚那一期为止（D），d = 数完之后的第一张。
        var dues: [Date] = []
        var d = base.nextDueDate
        while BankKit.periodRange(containing: d).lowerBound <= last.start {
            guard dues.count < BillsEngine.maxCatchUp else { return base }
            dues.append(d)
            let next = TransactionManager.advanceDueDate(d, period: base.period, anchorDay: base.anchorDay, calendar: StreetClock.calendar)
            guard next > d else { return base }
            d = next
        }

        let blocked = Set(undone.map(\.key))
        let dueKeys = dues.map { BankKit.periodKey(for: $0) }
        let toRestore = dueKeys.contains { !blocked.contains($0) && $0 != base.skippedPeriodKey }
        var after = base
        after.skippedPeriodKey = last.key
        if !toRestore {
            after.nextDueDate = d
            return after
        }
        // 有该补的：一个跳过记号只装得下一期。要挡的 = 撤掉的几期，外加 `base` 自己记着、落在 D 里的那一期。
        var mustBlock = blocked
        if let kept = base.skippedPeriodKey, dueKeys.contains(kept) { mustBlock.insert(kept) }
        if mustBlock.count > 1 { after.nextDueDate = d }
        return after
    }
}

// MARK: - 执行现场

/// 一次撤销的执行现场（只活在 `HistoryEngine.undo` 里）：逆序执行 op、记下要补发的事件与要写的设置。
fileprivate final class UndoRun {
    let plan: UndoPlan
    let context: ModelContext
    let now: Date

    /// 这一趟删掉的行（删了还没 save 时 fetch 不一定看不见它们，自己记一份）。
    private var deletedIDs = Set<PersistentIdentifier>()
    /// 要补发的事件（键用来去重；删掉的小票 / 日结单把它前面的事件摘掉）。
    private var events: [(key: String, event: StreetEvent)] = []
    private var touchedAwards = false
    private var pendingBillingDay: Int?
    /// 正在撤的这条回执：写回固定账单 / 进账时 `HistoryEngine.templateAfterUndo` 要看它（撤的是不是自动打的那一期、哪几条回执在它之后）。
    private let record: ChangeRecord

    init(plan: UndoPlan, context: ModelContext, now: Date, record: ChangeRecord) {
        self.plan = plan
        self.context = context
        self.now = now
        self.record = record
    }

    // MARK: 一个 op

    func execute(_ op: UndoOp) throws {
        switch op {
        case .restoreTransaction(let s):
            if let row = transaction(s.id) {
                s.apply(to: row)                                   // 还在（没删成 / 已放回过）：字段写回
                note(.receiptPatched(row), key: "p:\(s.id)")
            } else {
                let row = s.insert(into: context)                  // 删掉的整行回来，同 id
                note(.receiptWritten(row), key: "w:\(s.id)")
            }
        case .deleteTransaction(let id):
            guard let row = transaction(id) else { return }        // 已经不在了：没有可删的
            revokeAwards(sourceID: id)
            remove(row)
            drop(keys: ["w:\(id)", "p:\(id)"])
            note(.receiptDeleted(id: id), key: "d:\(id)")
        case .patchTransaction(let s):
            guard let row = transaction(s.id) else { return }
            s.apply(to: row)
            note(.receiptPatched(row), key: "p:\(s.id)")

        case .restoreCategory(let s):
            try restoreCategory(s)
        case .patchCategory(let s):
            patchCategory(s)
        case .deleteCategory(let name):
            try deleteCategory(named: name)
        case .recategorize(let from, let to, let ids):
            recategorize(from: from, to: to, ids: ids)

        case .restoreDayClose(let s):
            try restoreDayClose(s)
        case .deleteDayClose(let key):
            deleteDayClose(key)
        case .revokeAwards(let ids):
            setAwards(ids, revoked: true)
        case .restoreAwards(let ids):
            setAwards(ids, revoked: false)

        case .restorePowerPlan(let s):
            restorePowerPlan(s)

        case .restoreRule(let s):
            let rows = all(CategoryRule.self)
            // 行还在：保留现在的「用过几次」；行已经没了：重建，用快照里的数（规则被删期间不存在，没有新用过）。
            if let row = rows.first(where: { $0.id == s.id }) { s.apply(to: row, keepingHitCount: true) } else { s.insert(into: context) }
        case .deleteRule(let id):
            for row in all(CategoryRule.self) where row.id == id { remove(row) }
        case .patchRule(let s):
            // 保留现在的「用过几次」：快照之后规则被记账用过的次数是真发生过的，撤销改动不倒回它。
            if let row = all(CategoryRule.self).first(where: { $0.id == s.id }) { s.apply(to: row, keepingHitCount: true) }

        case .restoreTemplate(let s):
            let rows = all(RecurringTemplate.self)
            if let row = rows.first(where: { $0.id == s.id }) { s.apply(to: row) } else { s.insert(into: context) }
            note(.billsChanged, key: "bills")
        case .deleteTemplate(let id):
            for row in all(RecurringTemplate.self) where row.id == id { remove(row) }
            note(.billsChanged, key: "bills")
        case .patchTemplate(let s):
            // 写回的样子由 `HistoryEngine.templateAfterUndo` 定：自动打出来的那一张（H3-88）= 打之前的样子 + 那一期记成跳过、下一张前进一期，
            // 后面几期已经先撤过的不往回拨；不是自动打的改动（改价 / 改日子 / 停 …）也不许把之后撤掉的那几期带回来（文件头「撤一条不是自动打的…」）。
            let back = HistoryEngine.templateAfterUndo(of: record, before: s, context: context)
            if let row = all(RecurringTemplate.self).first(where: { $0.id == s.id }) { back.apply(to: row) }
            note(.billsChanged, key: "bills")

        case .restoreVaultGoal(let s):
            let rows = all(VaultGoal.self)
            if let row = rows.first(where: { $0.id == s.id }) { s.apply(to: row) } else { s.insert(into: context) }
        case .deleteVaultGoal(let id):
            for row in all(VaultGoal.self) where row.id == id { remove(row) }
        case .patchVaultGoal(let s):
            if let row = all(VaultGoal.self).first(where: { $0.id == s.id }) { s.apply(to: row) }

        case .restoreWarranty(let s):
            let rows = all(WarrantyItem.self)
            if let row = rows.first(where: { $0.id == s.id }) { s.apply(to: row) } else { s.insert(into: context) }
        case .deleteWarranty(let id):
            for row in all(WarrantyItem.self) where row.id == id { remove(row) }
        case .patchWarranty(let s):
            if let row = all(WarrantyItem.self).first(where: { $0.id == s.id }) { s.apply(to: row) }
        case .patchWarrantyPhoto(let id, let after, let before):
            // 只退「当时补进去的那一张」：这一格之后被别处换过 / 去掉了（保修页又拍了一张…）就不动它，只退小票那一半。
            if let row = all(WarrantyItem.self).first(where: { $0.id == id }), row.photoFileName == after { row.photoFileName = before }

        case .restoreItemState(let s):
            // itemID 唯一：同 id 的行、或同一件东西的行，按快照写回；都没有才插（插同 itemID 会被唯一约束 upsert）。
            let rows = all(StreetItemState.self)
            if let row = rows.first(where: { $0.id == s.id }) ?? rows.first(where: { $0.itemID == s.itemID }) {
                s.apply(to: row)
            } else {
                s.insert(into: context)
            }

        case .setBillingDay(let day):
            guard StreetSettings.validBillingDays.contains(day) else {
                throw HistoryEngine.UndoError.unsupported("setBillingDay(\(day))")
            }
            pendingBillingDay = day                                // 落库成功之后才写（见 applySettings）
            note(.settingsChanged(key: "billingDay"), key: "settings:billingDay")

        case .renameStatementLines(let from, let to):
            renameStatementLines(from: from, to: to)

        case .custom(let kind, _):
            throw HistoryEngine.UndoError.unsupported(kind)
        }
    }

    // MARK: 收尾

    /// 落库之后写设置（设置不在 SwiftData 的事务里，回滚管不到它，所以放到最后）。
    func applySettings() {
        if let day = pendingBillingDay { StreetSettings.billingDay = day }
    }

    /// 补发事件（主线程上同步投递；后台线程调用时总线自己丢弃）。
    func postEvents() {
        for item in events { StreetEvents.post(item.event, context: context) }
        if touchedAwards { StreetEvents.post(.awardsChanged, context: context) }
        StreetEvents.post(.historyChanged, context: context)
    }

    // MARK: 店

    private func restoreCategory(_ s: CategorySnapshot) throws {
        let rows = all(TransactionCategory.self)
        let key = fold(s.name)
        if rows.contains(where: { $0.id != s.id && fold($0.name) == key }) {
            let zh = ShopNaming.displayName(canonical: s.name, lang: "zh-Hans")
            let en = ShopNaming.displayName(canonical: s.name, lang: "en")
            throw HistoryEngine.UndoError.conflict(zh: "已经有一家店叫「\(zh)」了，原样放不回去",
                                                    en: "There’s already a shop called “\(en)”")
        }
        if let row = rows.first(where: { $0.id == s.id }) {
            // 同一家店还在、只是名字不同：先把写着现在这个名字的地方改回去，免得小票掉到没有招牌的名字上。
            if fold(row.name) != key { renameReferences(from: row.name, to: s.name) }
            s.apply(to: row)
        } else {
            s.insert(into: context)
        }
        note(.shopsChanged, key: "shops")
    }

    /// 写回店的字段。按 id 找（快照带 id，契约 §1.2 起）；找不到再按 name（简报：`patchCategory` 按 name 找行）。
    /// 名字与身份不在这里改：改名只走 restore / delete + recategorize；按名字找到的若是另一家店，也不把它的 id 换掉。
    private func patchCategory(_ s: CategorySnapshot) {
        let rows = all(TransactionCategory.self)
        guard let row = rows.first(where: { $0.id == s.id }) ?? rows.first(where: { $0.name == s.name }) else { return }
        let keepID = row.id, keepName = row.name, oldLimit = row.monthlyLimit
        s.apply(to: row)
        if row.id != keepID { row.id = keepID }
        if row.name != keepName { row.name = keepName }
        note(.shopsChanged, key: "shops")
        if oldLimit != row.monthlyLimit { note(.limitChanged(shopName: row.name), key: "limit:\(row.name)") }
    }

    private func deleteCategory(named name: String) throws {
        let rows = all(TransactionCategory.self)
        var targets = rows.filter { $0.name == name }
        if targets.isEmpty { targets = rows.filter { fold($0.name) == fold(name) } }
        guard !targets.isEmpty else {
            let zh = ShopNaming.displayName(canonical: name, lang: "zh-Hans")
            let en = ShopNaming.displayName(canonical: name, lang: "en")
            throw HistoryEngine.UndoError.conflict(zh: "「\(zh)」之后又改过名，先撤销后面那条",
                                                    en: "“\(en)” was renamed again since; undo that one first")
        }
        for row in targets {
            if let oldName = renamedFrom(row) {
                renameReferences(from: row.name, to: oldName)      // 改名的撤销：写着新名字的地方全部改回旧名
            } else if hasReceipts(shopName: row.name) {
                let zh = ShopNaming.displayName(canonical: row.name, lang: "zh-Hans")
                let en = ShopNaming.displayName(canonical: row.name, lang: "en")
                throw HistoryEngine.UndoError.conflict(
                    zh: "「\(zh)」里已经记了小票，撤销不了开店；不想要这家店就关店",
                    en: "“\(en)” already has receipts; close the shop instead")
            }
            remove(row)
        }
        note(.shopsChanged, key: "shops")
    }

    /// 同一份载荷里有 `.restoreCategory` 带着这一行的 id、名字却不同 ⇒ 这是改名的撤销，返回旧名。
    private func renamedFrom(_ row: TransactionCategory) -> String? {
        for op in plan.ops {
            if case .restoreCategory(let s) = op, s.id == row.id, fold(s.name) != fold(row.name) { return s.name }
        }
        return nil
    }

    private func recategorize(from: String, to: String, ids: [UUID]) {
        guard !ids.isEmpty else { return }
        let key = fold(from)
        let wanted = ids
        let rows = alive((try? context.fetch(FetchDescriptor<Transaction>(
            predicate: #Predicate { wanted.contains($0.id) }))) ?? [])
        var moved = false
        // 只动现在还在 from 那家店里的（之后被你换到别家的，原样留着）。
        for t in rows where fold(t.category) == key {
            t.category = to
            moved = true
        }
        if moved { note(.shopsChanged, key: "shops") }
    }

    /// 写着 `from` 这个店名的地方全部改成 `to`：小票（进账行除外：它的 category 是进账来源键）、规则、固定账单、保修、月结单的行。
    private func renameReferences(from: String, to: String) {
        let key = fold(from)
        guard !key.isEmpty, from != to else { return }
        let income = LedgerEntryKind.income.rawValue
        for t in all(Transaction.self) where fold(t.category) == key && t.entryKind != income { t.category = to }
        for r in all(CategoryRule.self) where fold(r.category) == key { r.category = to }
        for t in all(RecurringTemplate.self) where t.entryKind != income && fold(t.categoryName ?? "") == key {
            t.categoryName = to
        }
        for w in all(WarrantyItem.self) where fold(w.shopName ?? "") == key { w.shopName = to }
        renameStatementLines(from: from, to: to)
        note(.shopsChanged, key: "shops")
    }

    private func hasReceipts(shopName: String) -> Bool {
        let key = fold(shopName)
        let income = LedgerEntryKind.income.rawValue
        return all(Transaction.self).contains { fold($0.category) == key && $0.entryKind != income }
    }

    /// 月结单的行：店名 `from` → `to`（折叠键比，同 E2 改名）；改完同名的行并成一行（张数、金额相加）。
    private func renameStatementLines(from: String, to: String) {
        let key = fold(from)
        guard !key.isEmpty, from != to else { return }
        for s in all(MonthStatement.self) where s.lines.contains(where: { fold($0.shop) == key }) {
            var merged: [MonthStatement.Line] = []
            for var line in s.lines {
                if fold(line.shop) == key { line.shop = to }
                if let i = merged.firstIndex(where: { fold($0.shop) == fold(line.shop) }) {
                    merged[i].count += line.count
                    merged[i].total = MoneyRounding.round(merged[i].total + line.total, to: s.currencyCode)
                } else {
                    merged.append(line)
                }
            }
            s.lines = merged
        }
    }

    // MARK: 日结单 / 章

    private func restoreDayClose(_ s: DayCloseSnapshot) throws {
        let rows = all(DayClose.self)
        if let row = rows.first(where: { $0.id == s.id }) {
            s.apply(to: row)                                       // 还在：字段写回，不算又收了一次
            return
        }
        if rows.contains(where: { $0.dayKey == s.dayKey }) {
            let day = StreetClock.date(fromDayKey: s.dayKey).map { monthDot($0) } ?? s.dayKey
            throw HistoryEngine.UndoError.conflict(zh: "\(day) 已经又收过一次摊了",
                                                    en: "\(day) has been closed up again since")
        }
        let row = s.insert(into: context)
        drop(keys: ["dr:\(s.dayKey)"])
        note(.dayClosed(row), key: "dc:\(s.dayKey)")
    }

    private func deleteDayClose(_ dayKey: String) {
        for row in all(DayClose.self) where row.dayKey == dayKey {
            revokeAwards(sourceID: row.id)                         // 它的封（来源没了，封不能还算数）
            if let seal = row.sealAwardID { setAwards([seal], revoked: true) }
            remove(row)
            drop(keys: ["dc:\(dayKey)"])
            note(.dayReopened(dayKey: dayKey), key: "dr:\(dayKey)")
        }
    }

    /// 直接改 `Award.revokedAt`（简报：不经 StampEngine）。只动状态真的要变的那几枚。
    private func setAwards(_ ids: [UUID], revoked: Bool) {
        guard !ids.isEmpty else { return }
        let wanted = ids
        let rows = (try? context.fetch(FetchDescriptor<Award>(predicate: #Predicate { wanted.contains($0.id) }))) ?? []
        for award in rows {
            if revoked, award.revokedAt == nil {
                award.revokedAt = now
                touchedAwards = true
            } else if !revoked, award.revokedAt != nil {
                award.revokedAt = nil
                touchedAwards = true
            }
        }
    }

    /// 挂在 `sourceID`（小票 / 日结单）上还算数的章 / 封全部收回。
    private func revokeAwards(sourceID: UUID) {
        let sid: UUID? = sourceID
        let rows = (try? context.fetch(FetchDescriptor<Award>(
            predicate: #Predicate { $0.sourceID == sid && $0.revokedAt == nil }))) ?? []
        for award in rows {
            award.revokedAt = now
            touchedAwards = true
        }
    }

    // MARK: 电力

    /// 有快照：同 id 的行写回；没有就写到同一期的那一行（一期一条，身份不换）；再没有才插。
    /// nil（当时没有）：**现在这一期**还在用的计划打 `removedAt`；往期的计划一条不碰。
    private func restorePowerPlan(_ s: PowerPlanSnapshot?) {
        let rows = all(PowerPlan.self)
        if let s {
            if let row = rows.first(where: { $0.id == s.id }) {
                s.apply(to: row)
            } else if let row = rows.first(where: { $0.periodKey == s.periodKey }) {
                let keep = row.id
                s.apply(to: row)
                row.id = keep
            } else {
                s.insert(into: context)
            }
        } else {
            let key = currentPeriodKey()
            for row in rows where row.periodKey == key && row.removedAt == nil { row.removedAt = now }
        }
        note(.powerChanged, key: "power")
    }

    /// 现在这一期的键（同 §5.1 `PeriodEngine.key(for:)` 的写法：1 号 = "2026-11"，其余 = 期首 "2026-11-20"）。
    /// 区间转调 `MonthPeriod.range`（E1 起认 29–31），⛔ 不调 E1 / E2 的类型。
    private func currentPeriodKey() -> String {
        let day = StreetSettings.billingDay
        let cal = StreetClock.calendar
        let start = MonthPeriod.range(of: now, calendar: cal, startDay: day).start
        let c = cal.dateComponents([.year, .month, .day], from: start)
        if day == MonthPeriod.natural {
            return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
        }
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: 小工具

    private func transaction(_ id: UUID) -> Transaction? {
        alive((try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.id == id }))) ?? []).first
    }

    private func all<T: PersistentModel>(_ type: T.Type) -> [T] {
        alive((try? context.fetch(FetchDescriptor<T>())) ?? [])
    }

    private func alive<T: PersistentModel>(_ rows: [T]) -> [T] {
        rows.filter { !$0.isDeleted && !deletedIDs.contains($0.persistentModelID) }
    }

    private func remove<T: PersistentModel>(_ row: T) {
        deletedIDs.insert(row.persistentModelID)
        context.delete(row)
    }

    private func note(_ event: StreetEvent, key: String) {
        guard !events.contains(where: { $0.key == key }) else { return }
        events.append((key, event))
    }

    private func drop(keys: Set<String>) {
        events.removeAll { keys.contains($0.key) }
    }

    private func fold(_ name: String) -> String { TransactionManager.categoryFoldKey(name) }

    private func monthDot(_ d: Date) -> String {
        let c = StreetClock.calendar.dateComponents([.month, .day], from: d)
        return "\(c.month ?? 0).\(c.day ?? 0)"
    }
}
