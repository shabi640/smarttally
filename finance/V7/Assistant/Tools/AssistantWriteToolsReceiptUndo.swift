//
//  AssistantWriteToolsReceiptUndo.swift
//  finance · v7 AI 接口批 · propose_undo：撤销一条改动（单元 C1；规格 §5.5 `propose_undo`、稿图 91）
//
//  撤销也是写入，同样要用户按「好」（规格「不许做的」第 1 条）：确认小票印要撤的那条回执的标题、会回到什么、店本月怎么变，
//  按了才 `HistoryEngine.undo(_:actor: .keeper)`。
//  · `target: last`（默认）= 这段对话里经预览做成的、最新一条还能撤的（预览存储的 `assistantRecordIDs`，倒着找）；
//    没有就取整本回执里最新一条可撤销的（规格原话「没有就取最新一条可撤销的」）。
//  · `target: <回执 id>`（`r_xxxxxxxx` / 8 位以上十六进制 / 完整 UUID，`AssistantRecordRef`）；`receipt: <小票 id>` = 最近一条动过这张小票、还能撤的。
//  · 撤不了的分开回：没有 `not_found`、本来就不能撤 `not_undoable`、撤过了 `already_undone`；
//    撞车（那条回执之后同一行又被改过 / 删了、要删的欠条收过钱）摆卡之前就问 `HistoryEngine.undoVerdict`（FX-C）→ `conflict` + 那句原因，
//    压过它的那条回执还能撤时放进 `candidates`（模型可以改提议先撤那一条）。摆卡之后才撞上的，按了「好」引擎抛 `.conflict` → `failed` + 同一句。
//  · 登记时拍下那条回执涉及的小票；按「好」时那条回执被撤过 / 小票又被改过 ⇒ `failed`，不撤（稿图 76「没撤成：那张小票刚才又被改过了」）。
//  · **整组**（FX-C，总控 11-11 补）：助手一次办成可能记好几条回执（草稿卡付款顺手学的规则、一次改几样）。指到其中任何一条
//    （`last` / `target` / `receipt`）都撤整组：后记的先撤、每一条都先过 `HistoryEngine.undoVerdict`（比它新的组员当作已撤），
//    任何一条撞车 ⇒ 整组不撤、回 `conflict`（不撤一半）；卡上第一行照旧是那一组第一条，其余几条各印一行「连同」。
//    组从哪来：`AssistantUndoPlan.groupIDs` = 预览存储的 `AssistantPreviewStore.undoGroup(containing:)`（FX-B 记下的那一组）。
//  · W4（第四轮 · Windows 审查清单 A5 / D1）：
//    ① 账单、店、目标、规则那几类的回执也过同一个判定（`HistoryUndoAudit` 认出它们动过哪一样，之后有人动过同一样 ⇒ `conflict`，话术同小票）；
//    ② 卡上列出会被带回去的那几格（`AssistantUndoFieldLines`，改前这几类只印「会回到 · 原样退回去」；排法照稿图 171：一格一行「金额回到 · £1,250 → £1,200」，
//      只带回一格时照 91「会回到」；标题下面那行灰字今天的印时刻、别的日子印日子，「我做的 / 掌柜做的 / 自动的」）；
//    ③ 定义之外的参数（清单 D1：带 `dry_run` 会被忽略、直接摆出真的撤销卡）照读取工具那道门拦下，回同一种 `invalid`
//      （门是 `AssistantReadGate`，这里只调它现成的 `check`；工具在哪个数组里、外面再包一层门都不影响）。
//    ④ 追加（RULINGS H3-88）：撤账单自动打出来的那一张 = 那一期记成跳过（执行器 `HistoryEngine+Undo.swift`）；卡照稿图 171 第二张：
//      标题「撤销 · 自动打的 <账单> <金额>」，四行「那张小票 · 收回 · 订阅铺本月 £15.99 → £0」「这一期 · 记成跳过 · 不再自动打」
//      「下一期 · 12.06 照常自动打」「这次撤销」（`AssistantUndoPlan.makeAutoPosted`）。
//  · 第五轮新稿 R5B（稿图 185 · UI-SPEC §3.24；docs/v7/ai/R5B-NOTES.md）：撤固定进账自动进的那一笔（工资）另是一种卡（`makeAutoLogged`）——
//    标题「撤销 · 自动进的 工资 £3,200」，「那笔进账 · 收回 · 本月进账 £3,404 → £204」「自动存的 · 一起收回 · 日本机票 £800 → £500」
//    「这一期 · 记成跳过 · 不再自动进」「下一期 · 12.20 照常自动进」「这次撤销」。改前它也走 171 第二张卡那一套（「自动打的 公司 +£3,200.00」「那张小票 · 收回」，
//    自动存的那一笔不印）。撤销本身没改：自动存的那几张本来就记在同一条回执里、一起退。
//  · 第六轮 R6D（稿图 203 · UI-SPEC §3.25 末段「撤自动进的固定进账 · 另外几种」）：「自动存的」那一格的两条新规矩（只改写法，撤销与回给模型的东西没动）——
//    ① 自动存进两个（或更多）目标时一个目标一行：值里用换行接着写，第二个目标起另起一行、仍在值那一格里右对齐
//      （连成一句放不下会折行，正好把「£800 → £500」拦腰折断；174 草稿卡那一行短，并成一句没事）：
//      「一起收回 · 日本机票 £800 → £500」⏎「应急 £1,450 → £1,350」（数字是夹具里应急也开自动存 £100 时算出来的；稿图 203 画的是 £1,350 → £1,250）；
//    ② 那个目标后来删了：那一段后面加半句「 · 目标已经删了」/ " · goal deleted"（「一起收回 · 日本机票 £300 · 目标已经删了」，说清这一行为什么没有「→」）；
//      两样同时（两个目标、其中一个删了）= 两条合起来：一个目标一行，删了的那一行带半句，没删的照样「现在存着多少 → 撤了之后」（稿图没画这种组合）。
//

import Foundation
import SwiftData

@MainActor
struct ProposeUndoTool: AssistantTool {
    let name = AssistantToolName.proposeUndo

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        if let error = AssistantReadGate.check(input, against: name, lang: ctx.lang) { return .failed(error) }
        let plan: AssistantUndoPlan
        do {
            guard input.objectValue != nil else { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.notObject(ctx.lang)) }
            let record = try AssistantUndoPlan.pick(input, ctx: ctx)
            let group = AssistantUndoPlan.group(of: record, ctx: ctx)
            try AssistantUndoPlan.requireClean(group, ctx: ctx)
            plan = AssistantUndoPlan.make(group, ctx: ctx)
        } catch let error as AssistantToolError {
            return .failed(error)
        } catch {
            return .failed(AssistantToolError(.invalid, AssistantPreviewCopy.notWritten(ctx.lang)))
        }
        let previews = ctx.services.previews
        let context = ctx.modelContext
        let lang = ctx.lang
        let utterance = ctx.utterance
        let fallbackNow = ctx.now
        let chat = ctx.services.presenter.chat
        let id = previews.register(tool: name, surface: .chat, target: ["record": .string(AssistantRecordRef.short(plan.recordID))],
                                   changed: ["undo": .string(plan.recordTitle)], now: ctx.now, turn: ctx.turn, lang: lang) { [weak previews] _ in
            try plan.apply(context: context, now: previews?.applyingAt ?? fallbackNow, lang: lang, utterance: utterance, chat: chat)
        }
        let card = KeeperConfirmCardModel(previewID: id, number: AssistantPreviewStore.number(id),
                                          title: AssistantWriteToolsReceiptCopy.undoTitle(plan.recordTitle, lang),
                                          said: plan.said, lines: plan.lines, tone: .normal,
                                          okTitle: KeeperChatCopy.okUndo(lang), okIcon: "undo")
        previews.attach(id, confirm: card)
        ctx.turn?.add(.confirm(card))
        let outcome = await previews.wait(id)
        return .ok(outcome.json(previewID: id))
    }
}

/// 一次合法的撤销：撤哪条（哪一组）、卡上印什么、按了「好」怎么撤。
@MainActor
struct AssistantUndoPlan {
    /// 那一组的第一条（卡的标题、返回里的 `undone`）。
    let recordID: UUID
    let recordTitle: String
    let said: String
    let lines: [KeeperCardLine]
    /// 登记时这一组回执涉及的小票（不在的 = nil）；按「好」时再拍一次，不一样就不撤。
    let snapshots: [UUID: TransactionSnapshot?]
    /// 整组要撤的回执，先记的在前（只有一条 = `[recordID]`）。按「好」时倒着撤。
    var groupIDs: [UUID] = []

    // MARK: 撤哪条

    static func pick(_ input: AssistantJSON, ctx: AssistantToolContext) throws -> ChangeRecord {
        let lang = ctx.lang
        let target = try AssistantReceiptInput.string(input, "target", lang: lang).flatMap { $0.isEmpty ? nil : $0 }
        let receipt = try AssistantReceiptInput.string(input, "receipt", lang: lang).flatMap { $0.isEmpty ? nil : $0 }
        let isLast = target == nil || target?.lowercased() == "last"
        if receipt != nil, !isLast { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.undoTargetBoth(lang)) }
        let context = ctx.modelContext

        if let receipt {
            // 动过这张小票的回执（小票删掉了也认：按回执里记的对象 id 前缀找，「把删掉的那笔找回来」）。
            var receiptID: UUID?
            switch AssistantShortID.receipt(receipt, ctx: ctx) {
            case .success(let tx): receiptID = tx.id
            case .failure(let error) where error.code == .ambiguous: throw error
            case .failure: receiptID = nil
            }
            let recent = HistoryEngine.recent(limit: 200, context: context).filter { $0.changeKind != .undo }
            let touching = recent.filter { record in
                if let receiptID { return record.entityIDs.contains(receiptID) }
                return record.entityIDs.contains { AssistantShortID.matches(receipt, $0) }
            }
            guard let latest = touching.first else {
                throw AssistantToolError(.notFound, receiptID == nil ? AssistantShortID.notFoundLine(lang)
                                                                     : AssistantWriteToolsReceiptCopy.receiptNothingToUndo(lang))
            }
            if let undoable = touching.first(where: HistoryEngine.canUndo) { return undoable }
            throw latest.undoneAt != nil ? AssistantToolError(.alreadyUndone, AssistantPreviewCopy.alreadyUndone(lang))
                                         : AssistantToolError(.notUndoable, AssistantPreviewCopy.notUndoable(lang))
        }

        if !isLast, let target {
            let record: ChangeRecord
            switch AssistantRecordRef.record(target, context: context, lang: lang) {
            case .success(let hit): record = hit
            case .failure(let error): throw error
            }
            if record.changeKind == .undo { throw AssistantToolError(.notUndoable, AssistantWriteToolsReceiptCopy.undoSelf(lang)) }
            if record.undoneAt != nil { throw AssistantToolError(.alreadyUndone, AssistantPreviewCopy.alreadyUndone(lang)) }
            guard HistoryEngine.canUndo(record) else { throw AssistantToolError(.notUndoable, AssistantPreviewCopy.notUndoable(lang)) }
            return record
        }

        // last：这段对话里经预览做成的、最新一条还能撤的；没有 → 整本回执里最新一条可撤销的。
        // 「还能撤」只看结构（撤过的、本来不能撤的、「撤销了 …」跳过）；判定拒绝的那条**不跳**，照样取它，由 `requireClean` 回 `conflict` + 原因
        // （⛔ 不悄悄换成更早一条不相干的改动；FX-E 核过）。
        for id in ctx.services.previews.assistantRecordIDs.reversed() {
            if let record = HistoryEngine.record(id: id, context: context), HistoryEngine.canUndo(record) { return record }
        }
        if let record = HistoryEngine.recent(limit: 200, context: context).first(where: HistoryEngine.canUndo) { return record }
        throw AssistantToolError(.notFound, AssistantWriteToolsReceiptCopy.undoNothing(lang))
    }

    // MARK: 整组

    /// 这条回执所在的那一组的 id（同一次办成记下的全部回执，先记的在前）。
    /// 组记在预览存储里（FX-B：`AssistantPreviewOutcome.recordIDs` → `undoGroup(containing:)`，只有一次记了两条以上才有组）；
    /// 不是经预览办成的、或只记了一条的 ⇒ 只回它自己。
    static func groupIDs(of id: UUID, ctx: AssistantToolContext) -> [UUID] {
        ctx.services.previews.undoGroup(containing: id)?.ids ?? [id]
    }

    /// 这条回执所在的那一组里还没撤的（先记的在前；库里已经没有的那条跳过）。
    static func group(of record: ChangeRecord, ctx: AssistantToolContext) -> [ChangeRecord] {
        let ids = groupIDs(of: record.id, ctx: ctx)
        let rows = ids.compactMap { HistoryEngine.record(id: $0, context: ctx.modelContext) }.filter { $0.undoneAt == nil }
        return rows.isEmpty ? [record] : rows
    }

    /// 整组每一条都撤得干净才摆卡：问第 i 条时把比它新的组员当作已撤（它们会先撤）。任何一条撤不了 ⇒ 抛（整组不撤）：
    /// 撞车的（之后又改过、欠条收过钱）回 `conflict` + 判定那句原因（与 52 屏、回执卡按下去说的是同一句），压过它的那条回执还能撤时放进 `candidates`；
    /// 组里别的某条本来就不能撤 / 载荷坏 → `not_undoable`。
    static func requireClean(_ group: [ChangeRecord], ctx: AssistantToolContext) throws {
        if let refusal = firstRefusal(group, context: ctx.modelContext) { throw toolError(refusal, ctx: ctx) }
    }

    /// 一条也一样（给只撤一条的调用方）。
    static func requireClean(_ record: ChangeRecord, ctx: AssistantToolContext) throws {
        try requireClean([record], ctx: ctx)
    }

    /// 整组里第一处撤不了的（先记的先问；能撤 = nil）。与回执卡「撤销」、08 / 19 撤付款同一个整组预问（`HistoryEngine.groupRefusal`，FX-E 收成一份）。
    static func firstRefusal(_ group: [ChangeRecord], context: ModelContext) -> HistoryEngine.UndoRefusal? {
        HistoryEngine.groupRefusal(group, context: context)
    }

    private static func toolError(_ refusal: HistoryEngine.UndoRefusal, ctx: AssistantToolContext) -> AssistantToolError {
        let context = ctx.modelContext
        switch refusal.reason {
        case .alreadyUndone: return AssistantToolError(.alreadyUndone, AssistantPreviewCopy.alreadyUndone(ctx.lang))
        case .notUndoable, .unreadablePayload, .unsupported: return AssistantToolError(.notUndoable, AssistantPreviewCopy.notUndoable(ctx.lang))
        case .changedLater, .goneLater, .debtRepaid, .stillReferenced: break
        }
        var candidates: [AssistantJSON] = []
        if let laterID = refusal.laterRecordID, let later = HistoryEngine.record(id: laterID, context: context),
           HistoryEngine.canUndo(later, context: context) {
            candidates.append(AssistantRecordRef.json(later, lang: ctx.lang))
        }
        return AssistantToolError(.conflict, refusal.text(ctx.lang), candidates: candidates)
    }

    // MARK: 卡

    /// 整组的卡：第一条照单条的样子印（会回到什么、店本月），其余几条各一行「连同 · 那条的标题」（印在「这次撤销」那行前）。
    static func make(_ group: [ChangeRecord], ctx: AssistantToolContext) -> AssistantUndoPlan {
        guard let first = group.first else { preconditionFailure("propose_undo：空的一组") }
        var plan = make(first, ctx: ctx)
        guard group.count > 1 else { return plan }
        let lang = ctx.lang
        var lines = plan.lines
        let also = group.dropFirst().map {
            KeeperCardLine(L("连同", "Also", lang), L(zh: $0.titleZh, en: $0.titleEn, lang))
        }
        lines.insert(contentsOf: also, at: max(0, lines.count - 1))
        var ids: [UUID] = []
        for r in group { for id in r.entityIDs where !ids.contains(id) { ids.append(id) } }
        plan = AssistantUndoPlan(recordID: first.id, recordTitle: plan.recordTitle, said: plan.said, lines: lines,
                                 snapshots: snapshot(ids, context: ctx.modelContext), groupIDs: group.map(\.id))
        return plan
    }

    static func make(_ record: ChangeRecord, ctx: AssistantToolContext) -> AssistantUndoPlan {
        let lang = ctx.lang
        let context = ctx.modelContext
        typealias C = AssistantWriteToolsReceiptCopy
        // 稿图 171：标题下面那行灰字 —— 今天的回执印时刻（91「14:05 那条回执」），别的日子印日子（「11.22 那条回执 · 我做的」）。
        let said = AssistantUndoFieldCopy.said(at: record.at, actor: record.changeActor, lang)
        if let auto = HistoryEngine.autoPostedPeriod(record) {
            return makeAutoPosted(record, auto, said: said, ctx: ctx)
        }
        var lines: [KeeperCardLine] = []
        let ops = record.undoPlan?.ops ?? []
        var goesBack: KeeperCardLine?
        for op in ops where goesBack == nil {
            switch op {
            case .patchTransaction(let before):
                guard let tx = ReceiptRules.transaction(before.id, context: context) else { continue }
                let code = tx.currencyCode
                if MoneyRounding.toMinorUnits(before.amount, code: code).rounded() != MoneyRounding.toMinorUnits(tx.amount, code: code).rounded() {
                    let to = STMoney.exact(abs(before.amount), code)
                    goesBack = KeeperCardLine(C.goesBackLabel(lang), to, emphasis: to)
                    if ReceiptRules.isShopReceipt(tx), AssistantReceiptEditPlan.inCurrentPeriod(tx.date, now: ctx.now) {
                        let month = KeeperFacts.shopMonth(shopName: tx.category, currency: code, now: ctx.now, context: context)
                        let after = month.total + before.amount - tx.amount
                        lines.append(KeeperCardLine(C.shopMonthLabel(tx.category, lang),
                                                    "\(STMoney.exact(month.total, code)) → \(STMoney.exact(after, code))"))
                    }
                } else if abs(before.date.timeIntervalSince(tx.date)) >= 60 {
                    let to = "\(STDates.md(before.date)) \(STDates.hm(before.date))"
                    goesBack = KeeperCardLine(C.goesBackLabel(lang), to, emphasis: to)
                } else if !ReceiptRules.sameShop(before.category, tx.category) {
                    let to = ShopNaming.displayName(canonical: before.category, lang: lang)
                    goesBack = KeeperCardLine(C.goesBackLabel(lang), to, emphasis: to)
                } else if TransactionManager.normalizedNote(before.note) != TransactionManager.normalizedNote(tx.note) {
                    let to = TransactionManager.normalizedNote(before.note).map { C.quoted($0, lang) } ?? C.emptyNote(lang)
                    goesBack = KeeperCardLine(C.goesBackLabel(lang), to, emphasis: to)
                }
            case .deleteTransaction(let id):
                guard let tx = ReceiptRules.transaction(id, context: context) else { continue }
                goesBack = KeeperCardLine(C.goesBackLabel(lang), C.goesBackDeleted("\(tx.merchant) \(ReceiptWriter.moneyText(tx))", lang))
            case .restoreTransaction(let snap):
                let money = STMoney.exact(abs(snap.amount), snap.currencyCode)
                goesBack = KeeperCardLine(C.goesBackLabel(lang), C.goesBackRestored("\(snap.merchant) \(money)", lang))
            default:
                continue
            }
        }
        // W4：账单、店、目标、规则那几类 —— 会被带回去的那几格（稿图 171：一格一行「金额回到 · £1,250 → £1,200」，只带回一格时照 91「会回到」）；
        // 撤销「新加 / 删了」那一样各一行「会回到」。小票的回执里没有这几类的 op，出来是空的（卡和改前逐字相同）。
        let fields = AssistantUndoFieldLines.make(ops, context: context, lang: lang, goesBackTaken: goesBack != nil, record: record)
        if goesBack == nil { goesBack = fields.goesBack }
        lines.append(contentsOf: fields.lines)
        if let goesBack {
            lines.insert(goesBack, at: 0)
        } else if fields.lines.isEmpty {
            lines.insert(KeeperCardLine(C.goesBackLabel(lang), C.goesBackAsItWas(lang)), at: 0)
        }
        lines.append(KeeperCardLine(C.thisUndoLabel(lang), C.thisUndoValue(lang)))
        return AssistantUndoPlan(recordID: record.id, recordTitle: L(zh: record.titleZh, en: record.titleEn, lang),
                                 said: said, lines: lines, snapshots: snapshot(record.entityIDs, context: context), groupIDs: [record.id])
    }

    /// 撤账单自动打出来的那一张（稿图 171 第二张卡 · RULINGS H3-88）：标题「撤销 · 自动打的 <账单> <金额>」，四行 ——
    /// 那张小票 · 收回（这一期里的店小票再带「<店>本月 X → Y」）／ 这一期 · 记成跳过 · 不再自动打 ／ 下一期 · <日子> 照常自动打 ／ 这次撤销。
    /// 「撤了之后的样子」与执行器同一个函数（`HistoryEngine.templateAfterUndo`：连着撤两期时下一张不往回拨，之后撤掉的几期也不带回来）。
    /// 固定进账自动进的那一笔（工资）另是一种卡（稿图 185 · 第五轮 R5B）：`makeAutoLogged`。
    static func makeAutoPosted(_ record: ChangeRecord, _ auto: HistoryEngine.AutoPostedPeriod, said: String,
                               ctx: AssistantToolContext) -> AssistantUndoPlan {
        let lang = ctx.lang
        let context = ctx.modelContext
        typealias C = AssistantWriteToolsReceiptCopy
        typealias F = AssistantUndoFieldCopy
        let ops = record.undoPlan?.ops ?? []
        var printed: Transaction?
        var template: TemplateSnapshot?
        var rest: [UndoOp] = []
        for op in ops {
            switch op {
            case .patchTemplate(let s) where s.id == auto.templateID:
                template = s
            case .deleteTransaction(let id):
                if printed == nil, let tx = ReceiptRules.transaction(id, context: context), tx.billID == auto.templateID { printed = tx } else { rest.append(op) }
            default:
                rest.append(op)
            }
        }
        let income = printed.map { $0.kind == .income } ?? (LedgerEntryKind(rawValue: template?.entryKind ?? "") == .income)
        if income {
            return makeAutoLogged(record, printed: printed, template: template, rest: rest, said: said, ctx: ctx)
        }
        let name = printed?.merchant ?? template?.merchant ?? ""
        let title = F.autoPostedTitle(name: name, money: printed.map(ReceiptWriter.moneyText) ?? "", lang)
        var receipt = F.receiptRemoved(lang)
        if let tx = printed, ReceiptRules.isShopReceipt(tx), AssistantReceiptEditPlan.inCurrentPeriod(tx.date, now: ctx.now) {
            let code = tx.currencyCode
            let month = KeeperFacts.shopMonth(shopName: tx.category, currency: code, now: ctx.now, context: context)
            receipt = F.receiptRemoved(shop: tx.category, from: STMoney.compact(month.total, code),
                                       to: STMoney.compact(month.total - tx.amount, code), lang)
        }
        var lines = [KeeperCardLine(F.thatReceiptLabel(lang), receipt),
                     KeeperCardLine(F.thisPeriodLabel(lang), F.periodSkipped(lang), emphasis: F.noAutoPrint(lang))]
        if let template {
            let after = HistoryEngine.templateAfterUndo(of: record, before: template, context: context)
            lines.append(KeeperCardLine(F.nextPeriodLabel(lang), F.nextPeriod(STDates.md(after.nextDueDate), lang)))
        }
        lines += AssistantUndoFieldLines.make(rest, context: context, lang: lang, goesBackTaken: true, record: record).lines
        lines.append(KeeperCardLine(C.thisUndoLabel(lang), C.thisUndoValue(lang)))
        return AssistantUndoPlan(recordID: record.id, recordTitle: title, said: said, lines: lines,
                                 snapshots: snapshot(record.entityIDs, context: context), groupIDs: [record.id])
    }

    /// 撤固定进账自动进的那一笔（稿图 185 · UI-SPEC §3.24 · 第五轮 R5B）。和 171 第二张卡同一套说法，「自动打」换成「自动进」；
    /// 那一期同样记成跳过（RULINGS H2「H3-88 落地时总控定的三处」①，执行器 `HistoryEngine+Undo.swift`）：
    /// 标题「撤销 · 自动进的 工资 £3,200」（进账来源名同 52 屏那条回执，钱 `STMoney.compact`），五行 ——
    /// 那笔进账 · 收回（这一期的再带「本月进账 £3,404 → £204」：同钱庄进账那一页的大数，取整）／
    /// 自动存的 · 一起收回 · 日本机票 £800 → £500（发工资时自动存进目标的那几张记在同一条回执里，撤它就一起退 —— 核过，见 `R5BUndoIncomeTests`；
    /// 没有自动存的没有这一行；存进两个目标时一个目标一行、目标删了的加半句，第六轮 R6D，见 `autoSavedLine`）／ 这一期 · 记成跳过 · 不再自动进 ／ 下一期 · 12.20 照常自动进 ／ 这次撤销。
    /// 同一条回执里自动存满了的目标（`.patchVaultGoal`）照 W4 的规矩列在「这次撤销」前（「目标回到 · 存到了 → 接着存」）。
    static func makeAutoLogged(_ record: ChangeRecord, printed: Transaction?, template: TemplateSnapshot?, rest: [UndoOp],
                               said: String, ctx: AssistantToolContext) -> AssistantUndoPlan {
        let lang = ctx.lang
        let context = ctx.modelContext
        typealias C = AssistantWriteToolsReceiptCopy
        typealias F = AssistantUndoFieldCopy
        let source = (printed?.category ?? template?.categoryName).flatMap(IncomeSource.init(rawValue:))
        let name = source?.displayName(lang: lang) ?? printed?.merchant ?? template?.merchant ?? ""
        let money = printed.map { STMoney.compact(abs($0.amount), $0.currencyCode) }
            ?? template.map { STMoney.compact(abs($0.amount), $0.currency) } ?? ""
        var income = F.receiptRemoved(lang)
        if let tx = printed, AssistantReceiptEditPlan.inBankPeriod(tx.date, now: ctx.now) {
            let code = tx.currencyCode
            let month = IncomeEngine.monthIncome(currency: code, context: context, now: ctx.now)
            income = F.incomeRemoved(from: STMoney.whole(month, code), to: STMoney.whole(month - abs(tx.amount), code), lang)
        }
        var lines = [KeeperCardLine(F.thatIncomeLabel(lang), income)]
        if let saved = autoSavedLine(rest, context: context, lang: lang) { lines.append(saved) }
        lines.append(KeeperCardLine(F.thisPeriodLabel(lang), F.periodSkippedIncome(lang), emphasis: F.noAutoLog(lang)))
        if let template {
            let after = HistoryEngine.templateAfterUndo(of: record, before: template, context: context)
            lines.append(KeeperCardLine(F.nextPeriodLabel(lang), F.nextPeriodIncome(STDates.md(after.nextDueDate), lang)))
        }
        lines += AssistantUndoFieldLines.make(rest, context: context, lang: lang, goesBackTaken: true, record: record).lines
        lines.append(KeeperCardLine(C.thisUndoLabel(lang), C.thisUndoValue(lang)))
        return AssistantUndoPlan(recordID: record.id, recordTitle: F.autoLoggedTitle(source: name, money: money, lang), said: said, lines: lines,
                                 snapshots: snapshot(record.entityIDs, context: context), groupIDs: [record.id])
    }

    /// 「自动存的 · 一起收回 · 日本机票 £800 → £500」：这条回执里发工资后自动存进目标的那几张（`IncomeEngine.applyPayday` 插的存取行，载荷里各一个「删掉这张」），
    /// 按目标合计，「那个目标现在存着多少 → 撤了之后」（同金库那几页取整）。几个目标一个目标一行、按存的先后（第六轮 R6D，稿图 203：值里用换行接着写，
    /// 连成一句会折行、把「→」拦腰折断）；目标之后删了的（存的钱还在金库里）只说收回多少，后面加半句「目标已经删了」（那一行没有「→」）。
    /// 一张都没有 = nil（没有这一行）。
    static func autoSavedLine(_ ops: [UndoOp], context: ModelContext, lang: String) -> KeeperCardLine? {
        typealias F = AssistantUndoFieldCopy
        var saved: [(goalID: UUID, name: String, code: String, amounts: [Double])] = []
        for op in ops {
            guard case .deleteTransaction(let id) = op, let row = ReceiptRules.transaction(id, context: context),
                  row.kind == .savingsDeposit, row.amount > 0, let goalID = row.vaultGoalID else { continue }
            if let i = saved.firstIndex(where: { $0.goalID == goalID }) {
                saved[i].amounts.append(row.amount)
            } else {
                saved.append((goalID, row.merchant, row.currencyCode, [row.amount]))
            }
        }
        guard !saved.isEmpty else { return nil }
        let parts = saved.map { s -> String in
            let back = BankKit.sum(s.amounts, s.code)
            guard let goal = VaultEngine.goal(id: s.goalID, context: context) else {
                return F.autoSavedGoalDeleted(s.name, amount: STMoney.whole(back, s.code), lang)
            }
            let have = VaultEngine.have(goal, context: context)
            return F.autoSavedGoal(goal.name, from: STMoney.whole(have, goal.currencyCode),
                                   to: STMoney.whole(BankKit.sum([have, -back], goal.currencyCode), goal.currencyCode))
        }
        return KeeperCardLine(F.autoSavedLabel(lang), F.autoSavedBack(parts, lang))
    }

    static func snapshot(_ ids: [UUID], context: ModelContext) -> [UUID: TransactionSnapshot?] {
        var out: [UUID: TransactionSnapshot?] = [:]
        for id in ids { out[id] = .some(ReceiptRules.transaction(id, context: context).map(TransactionSnapshot.init)) }
        return out
    }

    // MARK: 按了「好」

    /// `chat`：会话流（「已撤」那一行的标题先找上面那张原卡，第三轮 S5 收尾）；nil = 用回执页那条记录的标题。
    func apply(context: ModelContext, now: Date, lang: String, utterance: String, chat: KeeperChat? = nil) throws -> AssistantPreviewOutcome {
        guard let record = HistoryEngine.record(id: recordID, context: context) else {
            throw AssistantPreviewFailure(AssistantPreviewCopy.recordGone(lang), changedAfterPreview: true)
        }
        guard record.undoneAt == nil else { throw AssistantPreviewFailure(AssistantPreviewCopy.alreadyUndone(lang)) }
        guard AssistantUndoPlan.snapshot(Array(snapshots.keys), context: context) == snapshots else {
            throw AssistantPreviewFailure(AssistantPreviewCopy.changedAfterPreview(lang), changedAfterPreview: true)
        }
        // 整组：其余几条也都还在、都没撤过（摆卡之后在回执页先手撤了其中一条 ⇒ 不撤，同「预览之后变了」）。
        let ids = groupIDs.isEmpty ? [recordID] : groupIDs
        let others = ids.filter { $0 != recordID }.map { HistoryEngine.record(id: $0, context: context) }
        guard others.allSatisfy({ $0 != nil && $0?.undoneAt == nil }) else {
            throw AssistantPreviewFailure(AssistantPreviewCopy.changedAfterPreview(lang), changedAfterPreview: true)
        }
        let group = [record] + others.compactMap { $0 }
        let ordered = ids.compactMap { id in group.first { $0.id == id } }
        // 按下去那一刻整组再问一次：任何一条撤不了就一条都不撤（引擎那句原因 → `failed`）。
        if let refusal = AssistantUndoPlan.firstRefusal(ordered, context: context) { throw refusal.error }
        var undoRecords: [ChangeRecord] = []
        for r in ordered.reversed() {                                   // 后记的先撤
            undoRecords.append(try HistoryEngine.undo(r, actor: .keeper, context: context))
        }
        guard let undone = undoRecords.last else { throw AssistantPreviewFailure(AssistantPreviewCopy.notWritten(lang)) }
        AssistantReceiptEditPlan.markKeeper(Array(undoRecords.reversed()), utterance: utterance, context: context)
        // 收成的那一行 = 98 底下那条「已撤」（N4，RULINGS F3-14）：章「已 撤」、「撤回去了 · 星巴克回到 £32.00」、
        // 「撤的是 14:05「改金额」· 这条自己不能再撤」，点它去撤回来的那样东西；原来那张回执卡由视图按库画成灰纸。
        let stub = KeeperStubUndone.undidPreviewStub(record, chat: chat, lang: lang)
        // 「撤销了 …」那条本身撤不了 ⇒ `recordID` 不给（回执卡不画「撤销」，也不进 `assistantRecordIDs`）；返回里照样带它的 id。
        var fields: [String: AssistantJSON] = ["undone": AssistantRecordRef.json(record, lang: lang),
                                               "record_id": .string(AssistantRecordRef.short(undone.id))]
        if ordered.count > 1 {                                          // 整组：其余几条也告诉模型（只有一条时返回与改前一样）
            fields["undone_also"] = .array(ordered.dropFirst().map { AssistantRecordRef.json($0, lang: lang) })
        }
        return AssistantPreviewOutcome(.applied, fields: fields, recordID: nil, stub: stub)
    }
}

// MARK: - 会被带回去的那几格（W4 · 清单 A5；排法照稿图 171）

/// 撤销确认小票上，账单 / 店 / 目标 / 规则那几类「会被带回去的那几格」—— 改前这几类只印一行「会回到 · 原样退回去」，看不出会带回什么。
/// 排法照稿图 171（UI-SPEC §3.23「撤销确认小票的另外两种行」）：
/// · 带回去的格子一格一行：行名「<哪一格>回到」（金额回到 / 备注回到 / 日期回到 / 店回到…），右边「现在 → 撤了之后」，撤了之后那段荧光黄；
///   **只带回一格时还是 91 的「会回到 · <撤了之后>」**（卡上已经有一行「会回到」—— 小票那一类给的 —— 时照样一格一行，免得两行「会回到」）。
/// · 载荷里第一样有变化的是「主角」，它变了的每一格都列；后面别的几样按类各并成一行（「规则 · 3 条也退回去」）。
/// · 店的顺序（开新店挤开的、排过顺序的）只说一行「顺序 · 街上回到原来的顺序」，不逐家列。
/// · 改名撤销时，规则 / 账单跟着改回旧名的那几样不列（店名那一格已经说了）。
/// · 撤销「新加」= 那一样删掉、撤销「删了」= 放回来：给一行「会回到」（同小票的「这张删掉」「放回来」）；卡上已经有「会回到」时并进后面那几行。
/// · 撤账单自动打出来的那一张不走这里（`AssistantUndoPlan.makeAutoPosted`，171 第二张卡）。
/// 数字、日子、店名的写法照现成的：金额 `STMoney.compact`（同 92）、日子 `STDates.md`、每月几号 `STDates.dayOfMonth`、截止 `BankDates.monthEnd`、
/// 店名 `ShopNaming.displayName`（同小票撤销卡「会回到 · 咖啡」）。
@MainActor
enum AssistantUndoFieldLines {

    typealias Kind = AssistantUndoFieldCopy.Kind

    struct Output: Equatable {
        /// 「会回到 · 「视频会员」这条固定账单删掉」/「会回到 · 视频会员 £12.99 放回来」/ 只带回一格时的「会回到 · £1,200」（没有 = nil）。
        var goesBack: KeeperCardLine?
        var lines: [KeeperCardLine] = []
    }

    /// 带回去的一格：行名（「金额回到」）、现在、撤了之后；`freeText` = 名字 / 备注 / 店 / 商户这类自由文字（荧光黄看长短，见 `emphasized`）。
    struct Change: Equatable {
        let label: String
        let now: String
        let back: String
        var freeText = false
        /// 只带回这一格时「会回到」右边印什么（备注、商户照 91 带引号）；nil = 同 `back`。
        var alone: String? = nil
    }

    /// - Parameter goesBackTaken: 卡上已经有一行「会回到」（小票那一类给的，例：「打这张」的账单撤掉那张小票）—— 整个进出的那几样并进后面那几行，
    ///   带回去的格子也照样一格一行（不再变成第二行「会回到」）。
    /// - Parameter record: 这些 op 所在的那条回执。固定账单 / 进账的 `.patchTemplate` 撤了之后写回的样子由 `HistoryEngine.templateAfterUndo(of:before:context:)` 定
    ///   （之后撤掉的几期不带回来，下一张可能不是载荷里那一张），卡上拿**那个样子**去和现在比，不是拿载荷里的 `before` 本身；nil = 照旧拿载荷里的整份比。
    ///   `.restoreTemplate`（撤「删了」）不看它。
    static func make(_ ops: [UndoOp], context: ModelContext, lang: String, goesBackTaken: Bool = false,
                     record: ChangeRecord? = nil) -> Output {
        typealias C = AssistantUndoFieldCopy
        typealias R = AssistantWriteToolsReceiptCopy
        var out = Output()
        var changes: [Change] = []
        var primary = false
        var order = false
        var also: [(kind: Kind, count: Int)] = []
        func more(_ kind: Kind) {
            if let i = also.firstIndex(where: { $0.kind == kind }) { also[i].count += 1 } else { also.append((kind, 1)) }
        }
        /// 一样东西整个进出（撤「新加」/ 撤「删了」）：第一处给「会回到」，后面的并进那一类。
        func whole(_ kind: Kind, _ value: String) {
            if out.goesBack == nil, !goesBackTaken { out.goesBack = KeeperCardLine(R.goesBackLabel(lang), value) } else { more(kind) }
        }
        /// 一样东西的几格变了：主角逐格列，后面的并进那一类。
        func changed(_ kind: Kind, _ found: [Change]) {
            guard !found.isEmpty else { return }
            if primary { more(kind) } else { changes += found; primary = true }
        }
        let shops = ((try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []).filter { !$0.isDeleted }
        let rules = ((try? context.fetch(FetchDescriptor<CategoryRule>())) ?? []).filter { !$0.isDeleted }
        let renamed = renamedShop(ops, shops: shops)
        func shop(_ s: CategorySnapshot) -> TransactionCategory? {
            shops.first { $0.id == s.id } ?? shops.first { $0.name == s.name }
        }

        for op in ops {
            switch op {
            case .patchTemplate(let before), .restoreTemplate(let before):
                var back = before
                if case .patchTemplate = op, let record {
                    back = HistoryEngine.templateAfterUndo(of: record, before: before, context: context)
                }
                let kind: Kind = isIncome(back) ? .income : .bill
                if let row = BillsEngine.bill(id: back.id, context: context) {
                    var now = TemplateSnapshot(row)
                    if let renamed, followsRename(now.categoryName, back.categoryName, renamed) { now.categoryName = back.categoryName }
                    changed(kind, templateChanges(now, back, lang))
                } else if case .restoreTemplate = op {
                    whole(kind, R.goesBackRestored("\(back.merchant) \(STMoney.compact(abs(back.amount), back.currency))", lang))
                }
            case .deleteTemplate(let id):
                guard let row = BillsEngine.bill(id: id, context: context) else { continue }
                let kind: Kind = BillsEngine.isIncome(row) ? .income : .bill
                whole(kind, C.removed(kind, row.merchant, lang))

            case .patchVaultGoal(let back), .restoreVaultGoal(let back):
                if let row = VaultEngine.goal(id: back.id, context: context) {
                    changed(.goal, goalChanges(VaultGoalSnapshot(row), back, lang))
                } else if case .restoreVaultGoal = op {
                    whole(.goal, R.goesBackRestored("\(back.name) \(STMoney.compact(back.target, back.currencyCode))", lang))
                }
            case .deleteVaultGoal(let id):
                guard let row = VaultEngine.goal(id: id, context: context) else { continue }
                whole(.goal, C.removed(.goal, row.name, lang))

            case .patchRule(let back), .restoreRule(let back):
                if let row = rules.first(where: { $0.id == back.id }) {
                    var now = RuleSnapshot(row)
                    if let renamed, followsRename(now.category, back.category, renamed) { now.category = back.category }
                    changed(.rule, ruleChanges(now, back, lang))
                } else if case .restoreRule = op {
                    whole(.rule, R.goesBackRestored(C.ruleName(back.merchantKeyword, lang), lang))
                }
            case .deleteRule(let id):
                guard let row = rules.first(where: { $0.id == id }) else { continue }
                whole(.rule, C.removed(.rule, row.merchantKeyword, lang))

            case .patchCategory(let back), .restoreCategory(let back):
                if let row = shop(back) {
                    let now = CategorySnapshot(row)
                    if now.sortOrder != back.sortOrder { order = true }
                    changed(.shop, shopChanges(now, back, lang))
                } else if case .restoreCategory = op {
                    whole(.shop, R.goesBackRestored(R.quoted(ShopNaming.displayName(canonical: back.name, lang: lang), lang), lang))
                }
            case .deleteCategory(let name):
                // 改名撤销里的那一条（删的是新名字，同一家店按快照放回旧名）不是删店：店名那一格已经说了。
                guard renamed == nil else { continue }
                let key = TransactionManager.categoryFoldKey(name)
                guard let row = shops.first(where: { $0.name == name }) ?? shops.first(where: { TransactionManager.categoryFoldKey($0.name) == key })
                else { continue }
                whole(.shop, C.removed(.shop, ShopNaming.displayName(row, lang: lang), lang))

            default:
                continue
            }
        }
        // 只带回一格（卡上也还没有「会回到」）：照 91 印「会回到 · <撤了之后>」；不然一格一行「<哪一格>回到 · 现在 → 撤了之后」。
        if changes.count == 1, let only = changes.first, out.goesBack == nil, !goesBackTaken {
            let value = only.alone ?? only.back
            out.goesBack = KeeperCardLine(R.goesBackLabel(lang), value, emphasis: !only.freeText || width(value) <= 20 ? value : nil)
        } else {
            out.lines += changes.map(line)
        }
        if order { out.lines.append(KeeperCardLine(C.orderLabel(lang), C.orderBack(lang))) }
        for item in also { out.lines.append(KeeperCardLine(C.alsoLabel(item.kind, lang), C.alsoBack(item.kind, item.count, lang))) }
        return out
    }

    // MARK: 一格一行

    /// 「现在 → 撤了之后」，撤了之后那段荧光黄。
    /// · 「现在」那段以「」」收尾时箭头前不空格（稿图「「涨价了」→ 房东」）；
    /// · 「现在」那段里要是含着「撤了之后」那段（「16 号 → 6 号」），荧光黄会先落在前面那段上（`KeeperCardKVValue` 认第一次出现的那一处）：
    ///   垫一个不占宽的 U+2060，只认这一处（同 `BillCopy.boldMark`）。
    static func line(_ change: Change) -> KeeperCardLine {
        let arrow = change.now.hasSuffix("」") ? "→ " : " → "
        guard emphasized(change) else { return KeeperCardLine(change.label, "\(change.now)\(arrow)\(change.back)") }
        let mark = change.now.contains(change.back) ? "\u{2060}" : ""
        return KeeperCardLine(change.label, "\(change.now)\(arrow)\(mark)\(change.back)", emphasis: mark + change.back)
    }

    /// 这一格涂不涂荧光黄。稿图每一格都涂；但荧光黄那段（`KeeperCardEmphasisValue`）是 `.fixedSize()`、不折行，
    /// 自由文字长了会顶出卡外（W4 英文实拍撞到过：「Note "new landlord" → "landlord · auto pay"」）⇒ 自由文字只在短的时候涂。
    /// 长短按显示宽度算（中日韩字、全角标点算 2，别的算 1）：撤了之后那段 ≤ 14、整行两段加起来 ≤ 26。稿图的例子（「涨价了」→ 房东 14 / "price went up" → landlord 23）都涂。
    static func emphasized(_ change: Change) -> Bool {
        guard change.freeText else { return true }
        return width(change.back) <= 14 && width(change.now) + width(change.back) <= 26
    }

    static func width(_ text: String) -> Int {
        text.unicodeScalars.reduce(0) { sum, u in
            switch u.value {
            case 0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF00...0xFF60, 0xFFE0...0xFFE6: return sum + 2
            default: return sum + 1
            }
        }
    }

    // MARK: 一样东西的几格

    /// 固定账单 / 进账（28 屏那几格的次序：停开、名字、金额、每月几号、下一张、店、备注、到日子、电力）。
    /// 下一张只在撤了之后还在跑时才印（停着的账单屏上本来就不印下一张）；`lastPostedAt` / `skippedPeriodKey` 不印。
    static func templateChanges(_ now: TemplateSnapshot, _ back: TemplateSnapshot, _ lang: String) -> [Change] {
        typealias C = AssistantUndoFieldCopy
        let income = isIncome(back)
        var out: [Change] = []
        if now.isActive != back.isActive {
            out.append(Change(label: C.backLabel(income ? .income : .bill, lang), now: C.running(now.isActive, lang), back: C.running(back.isActive, lang)))
        }
        if now.merchant != back.merchant {
            out.append(Change(label: C.backLabel(.name, lang), now: now.merchant, back: back.merchant, freeText: true))
        }
        let nowMoney = STMoney.compact(abs(now.amount), now.currency), backMoney = STMoney.compact(abs(back.amount), back.currency)
        if nowMoney != backMoney { out.append(Change(label: C.backLabel(.amount, lang), now: nowMoney, back: backMoney)) }
        if now.anchorDay != back.anchorDay {
            out.append(Change(label: C.backLabel(.day, lang), now: STDates.dayOfMonth(now.anchorDay, lang: lang),
                              back: STDates.dayOfMonth(back.anchorDay, lang: lang)))
        }
        if back.isActive, STDates.md(now.nextDueDate) != STDates.md(back.nextDueDate) {
            out.append(Change(label: C.backLabel(.next, lang), now: STDates.md(now.nextDueDate), back: STDates.md(back.nextDueDate)))
        }
        if !income, C.shopName(now.categoryName, lang) != C.shopName(back.categoryName, lang) {
            out.append(Change(label: C.backLabel(.shop, lang), now: C.shopName(now.categoryName, lang),
                              back: C.shopName(back.categoryName, lang), freeText: true))
        }
        let nowNote = TransactionManager.normalizedNote(now.note), backNote = TransactionManager.normalizedNote(back.note)
        if nowNote != backNote {
            out.append(Change(label: C.backLabel(.note, lang), now: C.quotedNote(nowNote, lang), back: C.plainNote(backNote, lang), freeText: true,
                              alone: C.quotedNote(backNote, lang)))
        }
        if now.askFirst != back.askFirst {
            out.append(Change(label: C.backLabel(.askFirst, lang), now: C.askFirst(now.askFirst, lang), back: C.askFirst(back.askFirst, lang)))
        }
        if now.countsInPower != back.countsInPower {
            out.append(Change(label: C.backLabel(.power, lang), now: C.power(now.countsInPower, lang), back: C.power(back.countsInPower, lang)))
        }
        return out
    }

    /// 店（41 / 34 / 32 那几格：名字、招牌、额度；顺序另起一行，见上）。
    static func shopChanges(_ now: CategorySnapshot, _ back: CategorySnapshot, _ lang: String) -> [Change] {
        typealias C = AssistantUndoFieldCopy
        var out: [Change] = []
        let nowName = ShopNaming.displayName(canonical: now.name, lang: lang)
        let backName = ShopNaming.displayName(canonical: back.name, lang: lang)
        if nowName != backName { out.append(Change(label: C.backLabel(.name, lang), now: nowName, back: backName, freeText: true)) }
        if now.isClosed != back.isClosed {
            out.append(Change(label: C.backLabel(.sign, lang), now: C.sign(closed: now.isClosed, lang), back: C.sign(closed: back.isClosed, lang)))
        }
        let nowLimit = C.limit(now.monthlyLimit, lang), backLimit = C.limit(back.monthlyLimit, lang)
        if nowLimit != backLimit { out.append(Change(label: C.backLabel(.limit, lang), now: nowLimit, back: backLimit)) }
        return out
    }

    /// 金库目标（46 屏那几格：名字、要存、截止、自动存；外加存到了没有）。
    static func goalChanges(_ now: VaultGoalSnapshot, _ back: VaultGoalSnapshot, _ lang: String) -> [Change] {
        typealias C = AssistantUndoFieldCopy
        var out: [Change] = []
        if now.name != back.name { out.append(Change(label: C.backLabel(.name, lang), now: now.name, back: back.name, freeText: true)) }
        let nowTarget = STMoney.compact(now.target, now.currencyCode), backTarget = STMoney.compact(back.target, back.currencyCode)
        if nowTarget != backTarget { out.append(Change(label: C.backLabel(.target, lang), now: nowTarget, back: backTarget)) }
        let nowBy = C.deadline(now.deadline, lang), backBy = C.deadline(back.deadline, lang)
        if nowBy != backBy { out.append(Change(label: C.backLabel(.deadline, lang), now: nowBy, back: backBy)) }
        let nowAuto = C.autoSave(now.autoSaveAmount, now.currencyCode, lang)
        let backAuto = C.autoSave(back.autoSaveAmount, back.currencyCode, lang)
        if nowAuto != backAuto { out.append(Change(label: C.backLabel(.autoSave, lang), now: nowAuto, back: backAuto)) }
        if (now.completedAt != nil) != (back.completedAt != nil) {
            out.append(Change(label: C.backLabel(.goal, lang), now: C.reached(now.completedAt != nil, lang), back: C.reached(back.completedAt != nil, lang)))
        }
        return out
    }

    /// 规则（59 屏那几格：店、商户、你定的 / 掌柜学的）。用过几次（`hitCount`）不印。
    static func ruleChanges(_ now: RuleSnapshot, _ back: RuleSnapshot, _ lang: String) -> [Change] {
        typealias C = AssistantUndoFieldCopy
        typealias R = AssistantWriteToolsReceiptCopy
        var out: [Change] = []
        if C.shopName(now.category, lang) != C.shopName(back.category, lang) {
            out.append(Change(label: C.backLabel(.shop, lang), now: C.shopName(now.category, lang), back: C.shopName(back.category, lang), freeText: true))
        }
        if now.merchantKeyword != back.merchantKeyword {
            out.append(Change(label: C.backLabel(.merchant, lang), now: R.quoted(now.merchantKeyword, lang), back: back.merchantKeyword, freeText: true,
                              alone: R.quoted(back.merchantKeyword, lang)))
        }
        if now.isUserDefined != back.isUserDefined {
            out.append(Change(label: C.backLabel(.rule, lang), now: C.origin(userDefined: now.isUserDefined, lang),
                              back: C.origin(userDefined: back.isUserDefined, lang)))
        }
        return out
    }

    // MARK: 小工具

    private static func isIncome(_ s: TemplateSnapshot) -> Bool { LedgerEntryKind(rawValue: s.entryKind ?? "") == .income }

    /// 这份载荷是改名的撤销：`.restoreCategory` 带着的那家店现在还在、名字不一样 ⇒ (现在的名字, 撤了之后的名字)。
    private static func renamedShop(_ ops: [UndoOp], shops: [TransactionCategory]) -> (now: String, back: String)? {
        for op in ops {
            guard case .restoreCategory(let s) = op, let row = shops.first(where: { $0.id == s.id }),
                  TransactionManager.categoryFoldKey(row.name) != TransactionManager.categoryFoldKey(s.name) else { continue }
            return (row.name, s.name)
        }
        return nil
    }

    /// 这一格只是跟着店改名改回去（现在写着新名、撤了之后写回旧名）。
    private static func followsRename(_ now: String?, _ back: String?, _ renamed: (now: String, back: String)) -> Bool {
        guard let now, let back else { return false }
        return TransactionManager.categoryFoldKey(now) == TransactionManager.categoryFoldKey(renamed.now)
            && TransactionManager.categoryFoldKey(back) == TransactionManager.categoryFoldKey(renamed.back)
    }
}

/// 撤销确认小票上新添的那几行的字（W4；排法与 171 那几句照稿图 `screens.html` 171 与 `mockups/i18n-en-8.js`）。
/// 中文照各页面现成的说法（固定账单 28、店 41 / 34、金库 46、规则 59），英文一律直引号。
enum AssistantUndoFieldCopy {

    /// 哪一类（并成一行、撤「新加」时用）。
    enum Kind: Equatable { case bill, income, shop, goal, rule }

    /// 带回去的是哪一格（行名「<哪一格>回到」）。
    enum Field { case bill, income, name, amount, day, next, shop, note, askFirst, power, sign, limit, target, deadline, autoSave, goal, merchant, rule }

    /// 「金额回到」/ "Amount back to"（稿图 171 的两个：金额回到、备注回到；别的照同一个句式）。
    static func backLabel(_ field: Field, _ lang: String) -> String {
        switch field {
        case .bill: return L("账单回到", "Bill back to", lang)
        case .income: return L("进账回到", "Income back to", lang)
        case .name: return L("名字回到", "Name back to", lang)
        case .amount: return L("金额回到", "Amount back to", lang)
        case .day: return L("日期回到", "Date back to", lang)
        case .next: return L("下一张回到", "Next back to", lang)
        case .shop: return L("店回到", "Shop back to", lang)
        case .note: return L("备注回到", "Note back to", lang)
        case .askFirst: return L("到日子回到", "On the day back to", lang)
        case .power: return L("电力回到", "Power back to", lang)
        case .sign: return L("招牌回到", "Sign back to", lang)
        case .limit: return L("额度回到", "Limit back to", lang)
        case .target: return L("要存回到", "Target back to", lang)
        case .deadline: return L("截止回到", "Deadline back to", lang)
        case .autoSave: return L("自动存回到", "Auto-save back to", lang)
        case .goal: return L("目标回到", "Goal back to", lang)
        case .merchant: return L("商户回到", "Merchant back to", lang)
        case .rule: return L("规则回到", "Rule back to", lang)
        }
    }

    // 不是「一格」的那几行
    static func orderLabel(_ lang: String) -> String { L("顺序", "Order", lang) }
    static func ruleLabel(_ lang: String) -> String { L("规则", "Rule", lang) }

    // 值
    static func running(_ on: Bool, _ lang: String) -> String { on ? L("在跑", "running", lang) : L("停了", "paused", lang) }
    static func askFirst(_ ask: Bool, _ lang: String) -> String { ask ? L("先问我", "ask me", lang) : L("自动", "auto", lang) }
    static func power(_ counts: Bool, _ lang: String) -> String { counts ? L("算进", "counts", lang) : L("不算", "doesn't count", lang) }
    static func sign(closed: Bool, _ lang: String) -> String { closed ? L("收起来", "down", lang) : L("挂出来", "up", lang) }
    static func orderBack(_ lang: String) -> String { L("街上回到原来的顺序", "the street goes back to how it was", lang) }
    static func reached(_ yes: Bool, _ lang: String) -> String { yes ? L("存到了", "reached", lang) : L("接着存", "saving again", lang) }
    static func origin(userDefined: Bool, _ lang: String) -> String {
        userDefined ? L("你定的", "set by you", lang) : L("掌柜学的", "learned", lang)
    }

    static func shopName(_ canonical: String?, _ lang: String) -> String {
        guard let canonical, !canonical.trimmingCharacters(in: .whitespaces).isEmpty else { return L("没选", "none", lang) }
        return ShopNaming.displayName(canonical: canonical, lang: lang)
    }

    /// 备注「现在」那一段带引号（「涨价了」/ "price went up"），空的写「（空）」。
    static func quotedNote(_ note: String?, _ lang: String) -> String {
        guard let note else { return AssistantWriteToolsReceiptCopy.emptyNote(lang) }
        return AssistantWriteToolsReceiptCopy.quoted(note, lang)
    }

    /// 备注「撤了之后」那一段不带引号（稿图「「涨价了」→ 房东」—— 荧光黄那一块本身就把它框出来了）。
    static func plainNote(_ note: String?, _ lang: String) -> String {
        note ?? AssistantWriteToolsReceiptCopy.emptyNote(lang)
    }

    /// 店的额度（存的是主币种的数，同 41 屏 `E2Ledger.homeCurrency`）。
    static func limit(_ value: Double?, _ lang: String) -> String {
        guard let value else { return L("没有", "none", lang) }
        return STMoney.compact(value, StreetSettings.homeCurrency)
    }

    static func deadline(_ date: Date?, _ lang: String) -> String {
        guard let date else { return L("不填", "no date", lang) }
        return BankDates.monthEnd(date, lang: lang)
    }

    static func autoSave(_ amount: Double?, _ code: String, _ lang: String) -> String {
        guard let amount, amount > 0 else { return L("不存", "off", lang) }
        return STMoney.compact(amount, code)
    }

    static func ruleName(_ merchant: String, _ lang: String) -> String { L("规则「\(merchant)」", "the \"\(merchant)\" rule", lang) }

    /// 撤「新加」：那一样删掉。
    static func removed(_ kind: Kind, _ name: String, _ lang: String) -> String {
        switch kind {
        case .bill: return L("「\(name)」这条固定账单删掉", "the \"\(name)\" fixed bill is removed", lang)
        case .income: return L("「\(name)」这条固定进账删掉", "the \"\(name)\" fixed income is removed", lang)
        case .goal: return L("「\(name)」这个目标删掉", "the \"\(name)\" goal is removed", lang)
        case .rule: return L("「\(name)」这条规则删掉", "the \"\(name)\" rule is removed", lang)
        case .shop: return L("「\(name)」这家店删掉", "the \"\(name)\" shop is removed", lang)
        }
    }

    /// 后面几样并成一行时的标签：「固定账单」「固定进账」「店」「目标」「规则」。
    static func alsoLabel(_ kind: Kind, _ lang: String) -> String {
        switch kind {
        case .bill: return L("固定账单", "Fixed bills", lang)
        case .income: return L("固定进账", "Fixed income", lang)
        case .shop: return L("店", "Shops", lang)
        case .goal: return L("目标", "Goals", lang)
        case .rule: return L("规则", "Rules", lang)
        }
    }

    /// 「3 条也退回去」/「1 goes back too」。
    static func alsoBack(_ kind: Kind, _ n: Int, _ lang: String) -> String {
        let unit: String
        switch kind {
        case .bill, .income, .rule: unit = "条"
        case .shop: unit = "家"
        case .goal: unit = "个"
        }
        return L("\(n) \(unit)也退回去", n == 1 ? "1 goes back too" : "\(n) go back too", lang)
    }

    // MARK: 标题下面那行灰字（171）

    /// 「11.22 那条回执 · 我做的」/ "the 11.22 history item · by me"：今天的回执印时刻（91「14:05 那条回执」），别的日子印日子；
    /// 谁做的照 52 屏的叫法（我 / 掌柜 / 自动）。「今天」按给回执盖时刻的同一个钟（`StreetClock`，`HistoryEngine.record` 用它写 `at`）——
    /// ⛔ 别换成 `AssistantToolContext.now`：测试世界里工具的钟是稿图时刻、回执的 `at` 是真时间（AIC1World 的注释），两个钟一比就成了「不是今天」。
    static func said(at: Date, actor: ChangeActor?, now: Date = StreetClock.now(), _ lang: String) -> String {
        let when = StreetClock.calendar.isDate(at, inSameDayAs: now) ? STDates.hm(at) : STDates.md(at)
        let who: String
        switch actor {
        case .keeper?: who = L("掌柜做的", "by the Keeper", lang)
        case .auto?: who = L("自动的", "automatic", lang)
        default: who = L("我做的", "by me", lang)
        }
        return L("\(when) 那条回执 · \(who)", "the \(when) history item · \(who)", lang)
    }

    // MARK: 撤自动打出来的那一张（171 第二张卡 · H3-88）

    /// 卡的标题（前面接「撤销 · 」）：「自动打的 视频会员 £15.99」/ "auto-printed Streaming £15.99"。
    static func autoPostedTitle(name: String, money: String, _ lang: String) -> String {
        L("自动打的 \(name) \(money)", "auto-printed \(name) \(money)", lang)
    }
    static func thatReceiptLabel(_ lang: String) -> String { L("那张小票", "The receipt", lang) }
    /// 那张小票不在这一期的店里（上一期打的、进账）：只说「收回」。
    static func receiptRemoved(_ lang: String) -> String { L("收回", "removed", lang) }
    /// 「收回 · 订阅铺本月 £15.99 → £0」/ "removed · Subs £15.99 → £0"。
    static func receiptRemoved(shop: String, from: String, to: String, _ lang: String) -> String {
        L("收回 · \(ReceiptCopy.shopLabel(canonical: shop, lang: lang))本月 \(from) → \(to)",
          "removed · \(ShopNaming.displayName(canonical: shop, lang: lang)) \(from) → \(to)", lang)
    }
    static func thisPeriodLabel(_ lang: String) -> String { L("这一期", "This period", lang) }
    /// 「记成跳过 · 不再自动打」（「不再自动打」那段荧光黄）。
    static func periodSkipped(_ lang: String) -> String { L("记成跳过 · 不再自动打", "marked skipped · no auto-print", lang) }
    static func noAutoPrint(_ lang: String) -> String { L("不再自动打", "no auto-print", lang) }
    static func nextPeriodLabel(_ lang: String) -> String { L("下一期", "Next period", lang) }
    /// 「12.06 照常自动打」/ "12.06 · auto-prints as usual"。
    static func nextPeriod(_ day: String, _ lang: String) -> String { L("\(day) 照常自动打", "\(day) · auto-prints as usual", lang) }

    // MARK: 撤固定进账自动进的那一笔（185 · 第五轮 R5B；英文照 `mockups/i18n-en-9.js`，叫法「自动进 auto-log」）

    /// 卡的标题（前面接「撤销 · 」）：「自动进的 工资 £3,200」/ "auto-logged Salary £3,200"。
    static func autoLoggedTitle(source: String, money: String, _ lang: String) -> String {
        L("自动进的 \(source) \(money)", "auto-logged \(source) \(money)", lang)
    }
    static func thatIncomeLabel(_ lang: String) -> String { L("那笔进账", "The income", lang) }
    /// 「收回 · 本月进账 £3,404 → £204」/ "removed · income £3,404 → £204"（那一笔在这一期才带；不在这一期的只说「收回」= `receiptRemoved`）。
    static func incomeRemoved(from: String, to: String, _ lang: String) -> String {
        L("收回 · 本月进账 \(from) → \(to)", "removed · income \(from) → \(to)", lang)
    }
    static func autoSavedLabel(_ lang: String) -> String { L("自动存的", "Auto-saved", lang) }
    /// 一个目标：「日本机票 £800 → £500」（那个目标现在存着多少 → 撤了之后）。
    static func autoSavedGoal(_ goal: String, from: String, to: String) -> String { "\(goal) \(from) → \(to)" }
    /// 目标之后删了（存的钱还在金库里）：「日本机票 £300 · 目标已经删了」/ "Japan flights £300 · goal deleted"（收回多少；稿图 203）。
    static func autoSavedGoalDeleted(_ goal: String, amount: String, _ lang: String) -> String {
        L("\(goal) \(amount) · 目标已经删了", "\(goal) \(amount) · goal deleted", lang)
    }
    /// 「一起收回 · 日本机票 £800 → £500」/ "back too · Japan flights £800 → £500"；几个目标一个目标一行：第二个目标起用换行接着写（稿图 203，
    /// 仍在值那一格里右对齐，和第一行一样）。
    static func autoSavedBack(_ goals: [String], _ lang: String) -> String {
        L("一起收回 · \(goals.joined(separator: "\n"))", "back too · \(goals.joined(separator: "\n"))", lang)
    }
    /// 「记成跳过 · 不再自动进」（「不再自动进」那段荧光黄）。
    static func periodSkippedIncome(_ lang: String) -> String { L("记成跳过 · 不再自动进", "marked skipped · no auto-log", lang) }
    static func noAutoLog(_ lang: String) -> String { L("不再自动进", "no auto-log", lang) }
    /// 「12.20 照常自动进」/ "12.20 · auto-logs as usual"。
    static func nextPeriodIncome(_ day: String, _ lang: String) -> String { L("\(day) 照常自动进", "\(day) · auto-logs as usual", lang) }
}
