//
//  AssistantWriteToolsChatBulk.swift
//  finance · v7 AI 接口批 · propose_bulk_edit：批量改或删（单元 C2；规格 §5.4 `propose_bulk_edit`、§6.4；稿图 77）
//
//  · 命中哪几张 = B2 的 `AssistantFilter.parse` + `AssistantReceiptQuery.run`（与 `show_receipts` / 搜索页「看全部」同一个函数，契约 §2.4）。
//    ⛔ 不走 1.0 的 `bulkEditPlan`：它的筛选是 `LedgerEditRequest`，表达不了 text / tags / kinds / from–to 这几格（见 C2-NOTES ③）。
//  · 没有筛选又没有 `all: true` 一律拒绝（`AssistantFilter.isEmpty`）；给了条件但一张都筛不掉的（`period: all`、`amount_min: 0`、
//    `kinds` 全选……，`narrows`）同样要 `all: true`（第四轮 W3 · 清单 D6；原来 `period: all` 算一个条件）。
//  · 只开放五种动作；「会变的」那几张按动作筛（已经是这样的、这种小票不能这么改的不算），卡上印张数、3 行样例、会连带的后果。
//  · 贴纸：税、AA，外加用户裁定 RULINGS H3-90 开放的报销、线上（`tags`）。贴 = `StickerEngine.checkCanSet` 过得去的（报销只给店里的
//    普通正数小票），撕 = 贴着的、报销还没到账的；不合条件的照税和 AA 那样跳过、卡上印「不用动」，不整批拒。
//  · 整批一条回执、一次撤销全部回来（稿图 77「一次撤销能全部搬回去」）：每张拍 `TransactionSnapshot`，载荷 `patchTransaction(before:)` /
//    `restoreTransaction`（同 `ReceiptWriter` / `StickerEngine` 的收尾姿势）。
//  · 删除：只删店里的小票（钱庄的行各有自己的柜台，不在批量里删）；AA 小票连带没还过钱的欠条，判据只问 `IOUEngine.deleteCascade`
//    （X1，用户 10-01 裁定），卡上用 `SplitDebtCascade.lines` 点名。
//  · 按「好」时重跑一遍查询：命中的那批（id 集合、每张的整行、删除的欠条名单）跟预览时不一样 ⇒ `failed`，一个字节都不写。
//

import Foundation
import SwiftData

/// 五种动作（规格只开放这五种；1.0 的「改档位」「改卡」不开放）。
enum AssistantBulkAction: String, CaseIterable, Sendable {
    case moveShop = "move_shop"
    case addTag = "add_tag"
    case removeTag = "remove_tag"
    case settle
    case delete
}

@MainActor
struct ProposeBulkEditTool: AssistantTool {
    let name = AssistantToolName.proposeBulkEdit

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let plan: AssistantBulkEditPlan
        let dryRun: Bool
        do {
            guard input.objectValue != nil else { throw AssistantReceiptInput.invalid(AssistantWriteToolsChatCopy.notObject(ctx.lang)) }
            dryRun = try AssistantWriteToolsChat.dryRun(input, lang: ctx.lang)
            plan = try AssistantBulkEditPlan.make(input, ctx: ctx)
        } catch let error as AssistantToolError {
            return .failed(error)
        } catch {
            return .failed(AssistantToolError(.invalid, AssistantPreviewCopy.notWritten(ctx.lang)))
        }
        if dryRun { return .ok(plan.dryRunJSON(lang: ctx.lang)) }

        let lang = ctx.lang
        let utterance = ctx.utterance
        let context = ctx.modelContext
        return await AssistantWriteToolsChat.confirm(name, ctx: ctx, target: plan.filter.json, changed: plan.changedJSON, card: { id in
            KeeperConfirmCardModel(previewID: id, number: AssistantPreviewStore.number(id), title: plan.title,
                                   said: AssistantWriteToolsReceiptCopy.said(utterance, lang), rows: plan.rows, lines: plan.lines,
                                   warn: plan.warn, tone: plan.action == .delete ? .destructive : .normal,
                                   okTitle: AssistantWriteToolsChatCopy.bulkOK(plan.action, plan.ids.count, lang),
                                   okIcon: plan.action == .delete ? "x" : "check")
        }) { _, now in
            try plan.apply(ctx: ctx, context: context, now: now, lang: lang, utterance: utterance)
        }
    }
}

/// 一次合法的批量：命中哪几张、会变哪几张、卡上印什么、按了「好」怎么写。
@MainActor
struct AssistantBulkEditPlan {
    let action: AssistantBulkAction
    let filter: AssistantFilter
    /// `move_shop` 的目标店（库里那一行的名字 / id）。
    var targetName: String?
    var targetID: UUID?
    /// `add_tag` / `remove_tag` 的那一张（`tags` 里的一种）。
    var tag: Sticker?
    /// 批量能贴撕的贴纸：规格只有税和 AA，用户裁定 RULINGS H3-90 开放了报销和线上；保修（要日子）、退款（翻金额符号）仍只能一张张来。
    static let tags: Set<Sticker> = [.tax, .aa, .claim, .online]
    /// 查询命中的张数。
    var hitCount = 0
    /// 会变的那几张（查询的顺序：日期新的在前）。删除时 = 命中里要删的（不含连带的欠条）。
    var ids: [UUID] = []
    /// 登记时这几张（删除时再加上连带的欠条）的整行：按「好」时比对。
    var snapshots: [TransactionSnapshot] = []
    /// 删除：连带一起删的欠条（不在 `ids` 里的）与合并后的点名单子。
    var debtIDs: [UUID] = []
    var debts = SplitDebtCascade()
    /// 卡上的字。
    var title = ""
    var rows: [STReceiptRowModel] = []
    var lines: [KeeperCardLine] = []
    var warn: String?
    /// 超过 500 张（`BulkEditLimits.safetyCap`）。
    var large = false
    var samples: [AssistantJSON] = []

    var changedJSON: AssistantJSON {
        .compact([("action", .string(action.rawValue)), ("count", .number(Double(ids.count))),
                  ("to_shop", targetName.map(AssistantJSON.string)), ("tag", tag.map { .string($0.rawValue) })])
    }

    // MARK: 校验 + 算哪几张

    static func make(_ input: AssistantJSON, ctx: AssistantToolContext) throws -> AssistantBulkEditPlan {
        let lang = ctx.lang
        typealias C = AssistantWriteToolsChatCopy
        let action: AssistantBulkAction = try AssistantWriteToolsChat.enumValue(input, "action", lang: lang)
        let all = try AssistantReceiptInput.bool(input, "all", lang: lang) ?? false

        var target: TransactionCategory?
        var tag: Sticker?
        switch action {
        case .moveShop:
            guard let name = try AssistantReceiptInput.string(input, "to_shop", lang: lang), !name.isEmpty else {
                throw AssistantReceiptInput.invalid(C.bulkNeedsShop(lang))
            }
            target = try AssistantReceiptInput.shop(name, ctx: ctx)
        case .addTag, .removeTag:
            guard input["tag"] != nil else { throw AssistantReceiptInput.invalid(C.bulkNeedsTag(lang)) }
            guard let raw = input["tag"]?.stringValue, let t = Sticker(rawValue: raw), AssistantBulkEditPlan.tags.contains(t) else {
                throw AssistantReceiptInput.invalid(C.badEnum("tag", lang))
            }
            tag = t
        case .settle, .delete:
            break
        }

        let filter: AssistantFilter
        switch AssistantFilter.parse(input, ctx: ctx) {
        case .failure(let error): throw error
        case .success(let f): filter = f
        }
        // 没有筛选又没有 all: true —— 一律拒绝（规格 §6.4「不带条件的批量改删」）。
        guard !filter.isEmpty || all else { throw AssistantReceiptInput.invalid(C.bulkNoFilter(lang)) }
        // 给了条件、但一张都筛不掉的（`period: all`、`amount_min: 0`……）同样要 all: true（W3 · 清单 D6：原来 `period: all` 一句
        // 就摆出整本账全贴税的确认小票 —— 稿图夹具上是 507 张，W3 红测实数 —— 用户没说过「全部」）。
        guard AssistantBulkEditPlan.narrows(filter) || all else { throw AssistantReceiptInput.invalid(C.bulkFilterNarrowsNothing(lang)) }

        let hits = AssistantReceiptQuery.run(filter, ctx: ctx).rows
        guard !hits.isEmpty else { throw AssistantToolError(.notFound, C.bulkNoneMatched(lang)) }

        var plan = AssistantBulkEditPlan(action: action, filter: filter)
        plan.targetName = target?.name
        plan.targetID = target?.id
        plan.tag = tag
        plan.hitCount = hits.count
        let affected = plan.affected(hits, context: ctx.modelContext)
        guard !affected.rows.isEmpty else { throw AssistantReceiptInput.invalid(C.bulkNothingToChange(hits.count, lang)) }
        plan.ids = affected.rows.map(\.id)
        plan.debtIDs = affected.debts.map(\.id)
        plan.debts = affected.cascade
        plan.snapshots = (affected.rows + affected.debts).map(TransactionSnapshot.init)
        plan.large = affected.rows.count > BulkEditLimits.safetyCap
        plan.build(affected.rows, target: target, ctx: ctx)
        return plan
    }

    /// 这组条件筛不筛得掉东西（W3 · 清单 D6）。一张都筛不掉的几样当没给：`period: all`（全部时间）、`amount_min` ≤ 0（比的是绝对值）、
    /// `amount_max` ≥ 1e12（写入一律 < 1e12，`TransactionManager.insertBankRow`）、`kinds` 九档全选（`SearchEngine.kind(of:)` 把每张归进其中一档）。
    /// 去掉这几样还剩条件 = 真筛得掉。`AssistantFilter.isEmpty` 不动（`period: all` 在读取那边是一个正经的时段）。
    static func narrows(_ filter: AssistantFilter) -> Bool {
        var f = filter
        if f.period == .all { f.period = nil }
        if let lo = f.amountMin, lo <= 0 { f.amountMin = nil }
        if let hi = f.amountMax, hi >= 1e12 { f.amountMax = nil }
        if f.kinds == Set(SearchEngine.Kind.allCases) { f.kinds = [] }
        return !f.isEmpty
    }

    /// 命中里会变的那几张（按动作；判据各一处）+ 删除时连带的欠条。
    func affected(_ hits: [Transaction], context: ModelContext) -> (rows: [Transaction], debts: [Transaction], cascade: SplitDebtCascade) {
        switch action {
        case .moveShop:
            guard let targetName else { return ([], [], SplitDebtCascade()) }
            return (hits.filter { ReceiptRules.isShopReceipt($0) && !ReceiptRules.sameShop($0.category, targetName) }, [], SplitDebtCascade())
        case .addTag:
            guard let tag else { return ([], [], SplitDebtCascade()) }
            return (hits.filter { !StickerEngine.has(tag, $0) && (try? StickerEngine.checkCanSet(tag, $0)) != nil }, [], SplitDebtCascade())
        case .removeTag:
            guard let tag else { return ([], [], SplitDebtCascade()) }
            // 报销已经到账的撕不掉（同 `StickerEngine.remove` 的 alreadySettled、单张 `propose_receipt_edit` 的 claimSettled；
            // 到账那张绿色回款行也是 settledAt 有值的报销档）：跳过，算「不用动」。
            return (hits.filter { StickerEngine.has(tag, $0) && !(tag == .claim && $0.settledAt != nil) }, [], SplitDebtCascade())
        case .settle:
            // 只有欠条（借出 / 借入）能结清；资金类型只问 `SearchEngine.kind(of:)`（B2 的单一判据）。
            let owing: Set<SearchEngine.Kind> = [.lent, .borrowed]
            return (hits.filter { owing.contains(SearchEngine.kind(of: $0)) && $0.settledAt == nil }, [], SplitDebtCascade())
        case .delete:
            // 只删店里的小票（47 屏那一档，`ReceiptWriter.delete` 的地盘）；钱庄的行（欠条、还款、报销、进账、金库）各有自己的柜台
            // （`IOUEngine.deleteIOU` 会连带只挂在它上面的还款），批量里不碰，算「不用动」。
            // 每张的连带名单只问 X1 的 `IOUEngine.deleteCascade`（判据一处定义）。
            let rows = hits.filter { ReceiptRules.isShopReceipt($0) }
            var merged = SplitDebtCascade()
            var debts: [Transaction] = []
            var seen = Set(rows.map(\.id))
            for tx in rows {
                let c = IOUEngine.deleteCascade(of: tx.id, context: context)
                merged.removed += c.removed
                merged.kept += c.kept
                for d in c.removed where seen.insert(d.id).inserted {
                    if let row = ReceiptRules.transaction(d.id, context: context) { debts.append(row) }
                }
            }
            return (rows, debts, merged)
        }
    }

    // MARK: 拼卡

    private mutating func build(_ rows: [Transaction], target: TransactionCategory?, ctx: AssistantToolContext) {
        let lang = ctx.lang
        typealias C = AssistantWriteToolsChatCopy
        let n = rows.count
        let home = StreetSettings.homeCurrency
        let targetZh = target.map { ShopNaming.displayName($0, lang: lang) }
        title = C.bulkTitle(action, count: n, merchant: filter.merchant, shop: targetZh, tag: tag, lang)

        // 3 行样例（稿图 77：日子 · 商户 · 「买买 → 日用」· 金额）
        let sampleRows = Array(rows.prefix(3))
        self.rows = sampleRows.map { tx in
            var row = AssistantReceiptInput.row(tx, now: ctx.now, lang: lang)
            row.tm = STDates.md(tx.date)
            row.s = sampleSub(tx, targetName: targetZh, lang: lang) ?? row.s
            return row
        }
        samples = AssistantRow.json(sampleRows, lang: lang)

        // 命中 · 跨度 · 各币种合计
        let dates = rows.map(\.date)
        let from = dates.min().map { STDates.md($0) } ?? ""
        let to = dates.max().map { STDates.md($0) } ?? ""
        let money = AssistantWriteToolsChat.totalsText(AssistantMoneyTotal.totals(rows, home: home), home: home)
        lines.append(KeeperCardLine(C.matchedLabel(lang), C.matched(n, from: from, to: to, money: money, lang)))

        switch action {
        case .moveShop:
            guard let target, let targetZh else { break }
            var counts: [String: Int] = [:]
            var order: [String] = []
            for tx in rows {
                let name = ShopNaming.displayName(canonical: tx.category, lang: lang)
                if counts[name] == nil { order.append(name) }
                counts[name, default: 0] += 1
            }
            let groups = order.map { (name: $0, count: counts[$0] ?? 0) }.sorted { $0.count > $1.count }
            lines.append(KeeperCardLine(C.becomesLabel(lang), C.becomesMove(groups, to: targetZh, lang)))
            // 目标店本期（主币种、本期到今天的那几张搬进来）
            let delta = rows.filter { AssistantReceiptEditPlan.inCurrentPeriod($0.date, now: ctx.now) && ReceiptRules.code($0.currencyCode) == ReceiptRules.code(home) }
                .reduce(0) { $0 + $1.amount }
            if abs(delta) >= 0.005 {
                let month = KeeperFacts.shopMonth(shopName: target.name, currency: home, now: ctx.now, context: ctx.modelContext)
                let to = AssistantWriteToolsChat.money(month.total + delta, home)
                lines.append(KeeperCardLine(AssistantWriteToolsReceiptCopy.shopMonthLabel(target.name, lang),
                                            "\(AssistantWriteToolsChat.money(month.total, home)) → \(to)"))
            }
            if let merchant = filter.merchant {
                lines.append(KeeperCardLine(C.ruleLabel(lang), C.ruleNotSaved(merchant: merchant, shop: targetZh, lang)))
            }
            if n > 3 { warn = C.samplesWarn(n - 3, undo: C.undoAllMove(lang), lang) }
        case .addTag, .removeTag:
            if let tag {
                let line = C.becomesTag(tag, add: action == .addTag, lang)
                lines.append(KeeperCardLine(line.k, line.v))
            }
            if n > 3 { warn = C.samplesWarn(n - 3, undo: C.undoAll(lang), lang) }
        case .settle:
            warn = C.bulkSettleWarn(lang)
        case .delete:
            lines += debts.lines(lang: lang).map { KeeperCardLine($0.k, $0.v) }
            let stamps = (rows.map(\.id) + debtIDs).reduce(0) { $0 + StampEngine.activeAwardIDs(sourceID: $1, context: ctx.modelContext).count }
            if stamps > 0 { lines.append(KeeperCardLine(C.stampsLabel(lang), C.stampsBack(stamps, lang))) }
            if n > 3 { warn = C.samplesWarn(n - 3, undo: C.undoAll(lang), lang) }
        }
        if hitCount > n { lines.append(KeeperCardLine(C.skippedLabel(lang), C.skipped(hitCount - n, lang))) }
        if large { lines.insert(KeeperCardLine(C.noteLabel(lang), C.bulkLarge(n, lang)), at: 0) }
    }

    /// 样例那一行的小字：换店「买买 → 日用」；贴 / 撕「咖啡 · +税」；结清「借出 · 结清」；删除照原样。
    private func sampleSub(_ tx: Transaction, targetName: String?, lang: String) -> String? {
        let shop = ReceiptRules.isShopReceipt(tx) ? ShopNaming.displayName(canonical: tx.category, lang: lang) : nil
        switch action {
        case .moveShop:
            guard let shop, let targetName else { return nil }
            return "\(shop) → \(targetName)"
        case .addTag, .removeTag:
            guard let tag else { return nil }
            let mark = (action == .addTag ? "+" : "−") + tag.label(lang: lang)
            return [shop, mark].compactMap { $0 }.joined(separator: " · ")
        case .settle:
            return L("结清", "settled", lang)
        case .delete:
            return nil
        }
    }

    // MARK: dry_run

    /// 样例行带备注 / 贴纸时 3 行会超过规格的 400 字符：从后往前少给几行（至少 1 行），张数照给。
    func dryRunJSON(lang: String) -> AssistantJSON {
        var shown = samples
        var out = dryRunJSON(samples: shown)
        while out.renderedCount > AssistantToolName.proposeBulkEdit.maxResultChars, shown.count > 1 {
            shown.removeLast()
            out = dryRunJSON(samples: shown)
        }
        return out
    }

    private func dryRunJSON(samples: [AssistantJSON]) -> AssistantJSON {
        .compact([("dry_run", true),
                  ("count", .number(Double(ids.count))),
                  ("samples", .array(samples)),
                  ("debts_deleted", action == .delete && !debts.removed.isEmpty ? .number(Double(debts.removed.count)) : nil),
                  ("debts_kept", action == .delete && !debts.kept.isEmpty ? .number(Double(debts.kept.count)) : nil),
                  ("warn_large", large ? true : nil),
                  ("warn", action == .settle ? warn.map(AssistantJSON.string) : nil)])
    }

    // MARK: 按了「好」

    func apply(ctx: AssistantToolContext, context: ModelContext, now: Date, lang: String, utterance: String) throws -> AssistantPreviewOutcome {
        try AssistantWriteToolsChat.ensureWritable()
        // 命中的那批变了（多了、少了、哪一张被改过、欠条名单变了）⇒ 不硬写。
        let hits = AssistantReceiptQuery.run(filter, ctx: ctx).rows
        let again = affected(hits, context: context)
        let changedAfter = AssistantPreviewFailure(AssistantPreviewCopy.changedAfterPreview(lang), changedAfterPreview: true)
        guard again.rows.map(\.id) == ids, again.debts.map(\.id) == debtIDs, again.cascade == debts else { throw changedAfter }
        let all = again.rows + again.debts
        guard all.map(TransactionSnapshot.init) == snapshots else { throw changedAfter }

        let target = targetID.flatMap { ShopsEngine.shop(id: $0, context: context) }
        // 换店：目标店摆着的时候被删了 / 关了 ⇒ 一张都不搬（FX-B · R1-10；同草稿卡付款前「店还开着」那一下复核）。
        if action == .moveShop {
            guard let target else { throw AssistantPreviewFailure(AssistantPreviewCopy.shopGone(lang), changedAfterPreview: true) }
            guard !target.isClosed else {
                throw AssistantPreviewFailure(AssistantPreviewCopy.shopClosed(ReceiptCopy.shopLabel(target, lang: lang), lang),
                                              changedAfterPreview: true)
            }
        }
        let recordTitle = AssistantWriteToolsChatCopy.bulkRecordTitle(
            action, count: ids.count,
            shopZh: target.map { RulesCopy.shopZh($0) }, shopEn: target.map { RulesCopy.shopEn($0) }, tag: tag)
        let detail = KeeperCopy.historyDetail(utterance: utterance.trimmingCharacters(in: .whitespacesAndNewlines))
        let record: ChangeRecord
        if action == .delete {
            record = try applyDelete(all, title: recordTitle, detail: detail, context: context)
        } else {
            record = try applyPatch(again.rows, target: target, now: now, title: recordTitle, detail: detail, context: context)
        }
        var fields: [String: AssistantJSON] = ["count": .number(Double(ids.count)), "record_id": .string(AssistantShortID.record(record.id))]
        if action == .delete, !debts.removed.isEmpty { fields["debts_deleted"] = .number(Double(debts.removed.count)) }
        if action == .settle, let warn { fields["warn"] = .string(warn) }
        let stub = AssistantPreviewStub(stamp: action == .delete ? KeeperChatCopy.stampDeleted(lang) : KeeperChatCopy.stampEdited(lang),
                                        title: L(zh: record.titleZh, en: record.titleEn, lang),
                                        sub: AssistantWriteToolsChatCopy.bulkStubSub(time: STDates.hm(now), lang))
        return AssistantPreviewOutcome(.applied, fields: fields, recordID: record.id, stub: stub)
    }

    /// 换店 / 贴撕 / 结清：逐张改字段（只改那一格），发 `receiptPatched`、收这一下新发的章，整批记一条回执。
    private func applyPatch(_ rows: [Transaction], target: TransactionCategory?, now: Date,
                            title: (zh: String, en: String), detail: (zh: String, en: String),
                            context: ModelContext) throws -> ChangeRecord {
        let manager = TransactionManager(context: context)
        let before = rows.map(TransactionSnapshot.init)
        let had = Set(rows.flatMap { StampEngine.activeAwardIDs(sourceID: $0.id, context: context) })
        func restore() {
            context.rollback()
            for snap in before { if let row = ReceiptRules.transaction(snap.id, context: context) { snap.apply(to: row) } }
            try? context.save()
        }
        do {
            for tx in rows {
                switch action {
                case .moveShop:
                    guard let target else { throw AssistantPreviewFailure(AssistantPreviewCopy.notWritten(AppLanguage.current)) }
                    try manager.patchReceipt(tx, category: target.name)
                case .addTag:
                    if let tag { try manager.applySticker(tag, on: true, to: tx) }
                case .removeTag:
                    if let tag { try manager.applySticker(tag, on: false, to: tx) }
                case .settle:
                    tx.settledAt = now
                case .delete:
                    break
                }
            }
        } catch {
            restore()
            throw error
        }
        do {
            for tx in rows { StreetEvents.post(.receiptPatched(tx), context: context) }
            let issued = rows.flatMap { StampEngine.activeAwardIDs(sourceID: $0.id, context: context) }.filter { !had.contains($0) }
            var ops: [UndoOp] = before.map { .patchTransaction(before: $0) }
            if !issued.isEmpty { ops.append(.revokeAwards(issued)) }
            let kind: ChangeKind
            switch action {
            case .moveShop: kind = .editShop
            case .addTag: kind = .addSticker
            case .removeTag: kind = .removeSticker
            case .settle: kind = .settleIOU
            case .delete: kind = .deleteReceipt
            }
            let record = try HistoryEngine.record(kind: kind, actor: .keeper, title: title, detail: detail,
                                                  undo: UndoPlan(ops: ops), entityIDs: rows.map(\.id), awardIDs: issued,
                                                  context: context)
            if action == .moveShop { StreetEvents.post(.shopsChanged, context: context) }
            StreetEvents.post(.historyChanged, context: context)
            return record
        } catch {
            restore()
            for tx in rows { StreetEvents.post(.receiptPatched(tx), context: context) }
            throw error
        }
    }

    /// 删除：命中的 + 连带的欠条 + 它们的章，进同一条回执（同 `ReceiptWriter.delete` 的收尾：先删、发 `receiptDeleted`、记回执；
    /// 回执没记上就把小票、欠条和章放回去）。
    private func applyDelete(_ rows: [Transaction], title: (zh: String, en: String), detail: (zh: String, en: String),
                             context: ModelContext) throws -> ChangeRecord {
        let manager = TransactionManager(context: context)
        let snaps = rows.map(TransactionSnapshot.init)
        let ids = rows.map(\.id)
        let awardIDs = ids.flatMap { StampEngine.activeAwardIDs(sourceID: $0, context: context) }
        do {
            for tx in rows { try manager.removeReceipt(tx) }
        } catch {
            context.rollback()
            throw error
        }
        do {
            for id in ids { StreetEvents.post(.receiptDeleted(id: id), context: context) }
            var ops: [UndoOp] = snaps.map { .restoreTransaction($0) }
            if !awardIDs.isEmpty { ops.append(.restoreAwards(awardIDs)) }
            let suffix = debts.recordSuffix
            let record = try HistoryEngine.record(kind: .deleteReceipt, actor: .keeper, title: title,
                                                  detail: (zh: detail.zh + (suffix?.zh ?? ""), en: detail.en + (suffix?.en ?? "")),
                                                  undo: UndoPlan(ops: ops), entityIDs: ids, awardIDs: awardIDs, context: context)
            StreetEvents.post(.historyChanged, context: context)
            return record
        } catch {
            context.rollback()
            for s in snaps where ReceiptRules.transaction(s.id, context: context) == nil { s.insert(into: context) }
            try? StampEngine.restore(awardIDs: awardIDs, context: context)
            try? context.save()
            throw error
        }
    }
}
