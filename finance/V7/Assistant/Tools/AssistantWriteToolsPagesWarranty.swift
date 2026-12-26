//
//  AssistantWriteToolsPagesWarranty.swift
//  finance · v7 AI 接口批 · propose_warranty：保修件的登记、改、收起、放回、删（单元 C3；规格 §5.4 `propose_warranty`）
//
//  全部带去 68 一件东西的保修弹层（保修柜页托着的那一张）办：
//  | 动作 | 开哪一档 | 弹层上那颗钮 → 写入 |
//  |---|---|---|
//  | add | 67 保修柜 + 一进来就弹空的 68，名字 / 买的日子 / 保到 / 价钱 / 序列号 / 提醒填好 | 「登记」→ `StickerEngine.addWarranty` |
//  | edit | 68 那一件，草稿改成新值 | 「保存」→ `updateWarranty` |
//  | archive / unarchive | 68 那一件 | 「过保了 · 收起来」/「放回保修柜」→ `archiveWarranty` / `unarchiveWarranty` |
//  | delete | 68 那一件，一进来就摆「删掉」的确认 | 「删掉」→ `deleteWarranty` |
//  给已有小票贴「保」不归这里，走 `propose_receipt_edit`。
//  保修期：`until` 与 `years`（1 / 2 / 3 / 5，契约 §2.2 的订正）只能给一个；都没给 = 界面的 1 年（RULINGS B、规格 §10 第 4 条），
//  就是 68 空表的默认（`WarrantyDraft.blank` → `StickerEngine.defaultWarrantyUntil`）。到期早于购买 → `invalid`。照片只能用户自己拍或选，这里不碰。
//  打开空的 68：保修柜页 `onAppear` 认 `StickerMockupState.openWarrantySheet`（U10 自己的「一进来就弹哪一张」口子，不是 DEBUG 才有），
//  这里放 `.new`；67 / `WarrantiesPage` 不在 C3 名下，没改它。
//

import Foundation
import SwiftData

@MainActor
struct ProposeWarrantyTool: AssistantTool {
    let name = AssistantToolName.proposeWarranty
    static let actions = ["add", "edit", "archive", "unarchive", "delete"]

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        do {
            let action = try AssistantPagesInput.action(input, allowed: Self.actions, lang: lang)
            let dry = try AssistantPagesInput.dryRun(input, lang: lang)
            if action == "add" { return try AssistantWarrantyPlans.add(input, dry: dry, ctx: ctx) }
            let item = try AssistantWarrantyPlans.item(input, ctx: ctx)
            switch action {
            case "edit": return try AssistantWarrantyPlans.edit(item, input, dry: dry, ctx: ctx)
            default: return try AssistantWarrantyPlans.simple(item, action: action, dry: dry, ctx: ctx)
            }
        } catch let error as AssistantToolError {
            return .failed(error)
        } catch {
            return .failed(AssistantToolError(.invalid, AssistantPreviewCopy.notWritten(lang)))
        }
    }
}

@MainActor
enum AssistantWarrantyPlans {
    typealias C = AssistantWriteToolsPagesCopy

    static func item(_ input: AssistantJSON, ctx: AssistantToolContext) throws -> WarrantyItem {
        let text = try AssistantPagesInput.required(input, "item", lang: ctx.lang)
        switch AssistantPageTargets.warranty(text, ctx: ctx) {
        case .failure(let error): throw error
        case .success(let hit):
            guard let item = StickerEngine.warranty(id: hit.id, context: ctx.modelContext) else {
                throw AssistantToolError(.notFound, AssistantPresentCopy.notFound(text, ctx.lang))
            }
            return item
        }
    }

    /// 返回给模型的那一件：`{id, name, until, days_left}`。
    static func json(_ item: WarrantyItem, now: Date) -> AssistantJSON {
        ["id": .string(AssistantShortID.short(item.id)), "name": .string(item.name), "until": .string(StreetClock.dayKey(item.until)),
         "days_left": .number(Double(StickerEngine.daysLeft(item, now: now)))]
    }

    /// 入参里的几格 → 预填（只放给了的格）。`base`：改一件时它现在的样子（算 `years` 用它的买的日子）。
    static func fields(_ input: AssistantJSON, base: WarrantyItem?, ctx: AssistantToolContext) throws -> AssistantPrefill.Warranty {
        let lang = ctx.lang
        var p = AssistantPrefill.Warranty()
        p.name = try AssistantReceiptInput.string(input, "name", max: 40, lang: lang).flatMap { $0.isEmpty ? nil : $0 }
        if let bought = try AssistantPagesInput.day(input, "bought_on", lang: lang) {
            guard bought < KeeperFacts.endOfToday(ctx.now) else { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.futureDate(lang)) }
            p.boughtOn = bought.addingTimeInterval(12 * 3600)      // 那天中午（同夹具与 68 日历选出来的口径，避开零点的时区边）
        }
        let until = try AssistantPagesInput.day(input, "until", lang: lang)
        let years: Int? = try {
            guard let value = input["years"] else { return nil }
            guard let n = value.intValue, [1, 2, 3, 5].contains(n), value.doubleValue == Double(n) else {
                throw AssistantReceiptInput.invalid(C.badYears(lang))
            }
            return n
        }()
        if until != nil, years != nil { throw AssistantReceiptInput.invalid(C.untilOrYears(lang)) }
        let bought = p.boughtOn ?? base?.boughtOn ?? ctx.now
        if let until { p.until = until.addingTimeInterval(12 * 3600) }
        if let years { p.until = StickerEngine.until(boughtOn: bought, years: years) }
        if let end = p.until, end < StreetClock.startOfDay(bought) { throw AssistantReceiptInput.invalid(StickerCopy.badDates(lang)) }
        if let price = input["price"] {
            guard base == nil else { throw AssistantReceiptInput.invalid(C.priceOnlyOnAdd(lang)) }
            guard let n = price.doubleValue, n.isFinite, n >= 0, n < 1e12 else { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.amountInvalid(lang)) }
            p.price = MoneyRounding.round(n, to: StreetSettings.homeCurrency)      // 按主币种取整（W3 · 清单 D2；0 照收 = 没填价钱）
        }
        p.serial = try AssistantReceiptInput.string(input, "serial", max: 40, lang: lang)
        p.remind = try AssistantReceiptInput.bool(input, "remind", lang: lang)
        return p
    }

    static func outcome(_ record: ChangeRecord, item: WarrantyItem?, edited: Bool, tap: String, stamp: String, lang: String) -> AssistantPreviewOutcome {
        var fields: [String: AssistantJSON] = ["record_id": .string(AssistantRecordRef.short(record.id))]
        if let item { fields["item"] = json(item, now: StreetClock.now()) }
        let stub = AssistantPreviewStub(stamp: stamp, title: AssistantPagesInput.title(record, lang: lang),
                                        sub: AssistantPagesInput.pageSub(record, place: C.placeWarranty(lang), tap: tap, fact: nil, lang: lang))
        return AssistantPreviewOutcome(edited ? .editedApplied : .applied, fields: fields, recordID: record.id, stub: stub)
    }

    // MARK: add

    static func add(_ input: AssistantJSON, dry: Bool, ctx: AssistantToolContext) throws -> AssistantToolResult {
        let lang = ctx.lang
        _ = try AssistantPagesInput.required(input, "name", max: 40, lang: lang)
        let p = try fields(input, base: nil, ctx: ctx)
        let name = p.name ?? ""
        let bought = p.boughtOn ?? ctx.now
        let until = p.until ?? StickerEngine.defaultWarrantyUntil(boughtOn: bought)
        let lines = [KeeperCardLine(C.itemLabel(lang), name),
                     KeeperCardLine(C.untilLabel(lang), C.untilValue(STDates.md(until), days: StickerEngine.daysLeft(until: until, now: ctx.now), lang))]
        if dry { return AssistantPagesInput.dryRunResult(lines) }
        let tap = StickerCopy.register(lang)
        let handoff = AssistantPageHandoff(
            tool: .proposeWarranty, target: ["action": "add"],
            changed: ["name": .string(name), "until": .string(StreetClock.dayKey(until))],
            destination: .route(.warranties, .keeper), title: C.newWarrantyTitle(name, lang), tap: tap, place: C.placeWarranty(lang),
            prefilled: true, expectation: AssistantPreviewExpectation(kinds: [.addWarranty]),
            matches: { _, _ in true },
            prefill: {
                AssistantPagePrefill.put(.warranty(itemID: nil, delete: false))
                AssistantPrefill.warranty = p
                StickerMockupState.openWarrantySheet = .new
            },
            report: { record, context, lang in
                let item = record.entityIDs.first.flatMap { StickerEngine.warranty(id: $0, context: context) }
                let edited = item.map { $0.name != name || StreetClock.dayKey($0.until) != StreetClock.dayKey(until) } ?? false
                return outcome(record, item: item, edited: edited, tap: tap, stamp: KeeperChatCopy.stampLogged(lang), lang: lang)
            },
            requiresPageTake: true)   // 新建类：只认交接条被那一页取走之后的回执（FX-B · R1-5）
        return handoff.run(ctx)
    }

    // MARK: edit

    static func edit(_ item: WarrantyItem, _ input: AssistantJSON, dry: Bool, ctx: AssistantToolContext) throws -> AssistantToolResult {
        let lang = ctx.lang
        let p = try fields(input, base: item, ctx: ctx)
        var lines: [KeeperCardLine] = []
        if let name = p.name, name != item.name { lines.append(KeeperCardLine(C.nameLabel(lang), "\(item.name) → \(name)", emphasis: name)) }
        if let bought = p.boughtOn, StreetClock.dayKey(bought) != StreetClock.dayKey(item.boughtOn) {
            lines.append(KeeperCardLine(C.boughtLabel(lang), "\(STDates.md(item.boughtOn)) → \(STDates.md(bought))"))
        }
        if let until = p.until, StreetClock.dayKey(until) != StreetClock.dayKey(item.until) {
            lines.append(KeeperCardLine(C.untilLabel(lang), "\(STDates.md(item.until)) → \(STDates.md(until))"))
        }
        if let serial = p.serial, serial != (item.serialNumber ?? "") { lines.append(KeeperCardLine(C.serialLabel(lang), serial)) }
        if let remind = p.remind, remind != (item.remindAt != nil) { lines.append(KeeperCardLine(C.remindLabel(lang), C.onOff(remind, lang))) }
        guard !lines.isEmpty else {
            let empty = p.name == nil && p.boughtOn == nil && p.until == nil && p.serial == nil && p.remind == nil
            throw AssistantReceiptInput.invalid(empty ? C.nothingToEdit(lang) : C.alreadySo(lang))
        }
        if dry { return AssistantPagesInput.dryRunResult(lines) }
        let itemID = item.id
        let tap = StickerCopy.save(lang)
        let handoff = AssistantPageHandoff(
            tool: .proposeWarranty, target: ["action": "edit", "item": .string(AssistantShortID.short(itemID))],
            changed: .compact([("name", p.name.map(AssistantJSON.string)), ("until", p.until.map { .string(StreetClock.dayKey($0)) })]),
            destination: .route(.warranty(itemID), .keeper), title: C.editWarrantyTitle(item.name, lang), tap: tap, place: C.placeWarranty(lang),
            prefilled: true, expectation: AssistantPreviewExpectation(kinds: [.editWarranty], entityID: itemID),
            matches: { _, _ in true },
            prefill: {
                AssistantPagePrefill.put(.warranty(itemID: itemID, delete: false))
                AssistantPrefill.warranty = p
            },
            report: { record, context, lang in
                let after = StickerEngine.warranty(id: itemID, context: context)
                let edited = after.map { a in
                    (p.name.map { $0 != a.name } ?? false) || (p.until.map { StreetClock.dayKey($0) != StreetClock.dayKey(a.until) } ?? false)
                } ?? false
                return outcome(record, item: after, edited: edited, tap: tap, stamp: KeeperChatCopy.stampEdited(lang), lang: lang)
            })
        return handoff.run(ctx)
    }

    // MARK: archive / unarchive / delete

    static func simple(_ item: WarrantyItem, action: String, dry: Bool, ctx: AssistantToolContext) throws -> AssistantToolResult {
        let lang = ctx.lang
        let tap: String
        let kind: ChangeKind
        let line: KeeperCardLine
        let delete = action == "delete"
        switch action {
        case "archive":
            guard item.archivedAt == nil else { throw AssistantReceiptInput.invalid(C.alreadyArchived(item.name, lang)) }
            tap = StickerCopy.putAway(lang)
            kind = .editWarranty
            line = KeeperCardLine(C.putAwayLabel(lang), C.putAwayValue(lang))
        case "unarchive":
            guard item.archivedAt != nil else { throw AssistantReceiptInput.invalid(C.notArchived(item.name, lang)) }
            guard item.until > ctx.now else { throw AssistantReceiptInput.invalid(C.expiredCantPutBack(STDates.md(item.until), lang)) }
            tap = StickerCopy.putBack(lang)
            kind = .editWarranty
            line = KeeperCardLine(C.putBackLabel(lang), C.untilValue(STDates.md(item.until), days: StickerEngine.daysLeft(item, now: ctx.now), lang))
        default:
            tap = StickerCopy.deleteConfirm(lang)
            kind = .deleteWarranty
            line = KeeperCardLine(C.deletesLabel(lang), C.warrantyGoes(linked: item.transactionID != nil, lang))
        }
        if dry { return AssistantPagesInput.dryRunResult([line]) }
        let itemID = item.id
        let itemName = item.name
        let handoff = AssistantPageHandoff(
            tool: .proposeWarranty, target: ["action": .string(action), "item": .string(AssistantShortID.short(itemID))],
            changed: .object([action: true]),
            destination: .route(.warranty(itemID), .keeper), title: "\(itemName) · \(tap)", tap: tap, place: C.placeWarranty(lang),
            prefilled: false, expectation: AssistantPreviewExpectation(kinds: [kind], entityID: itemID),
            matches: { _, context in
                // 收起 / 放回 / 在弹层上改都记 `editWarranty`：收起要等这一件真的进了「过保的」，放回要等它真的出来（改了别的格不算）。
                switch action {
                case "archive": return StickerEngine.warranty(id: itemID, context: context)?.archivedAt != nil
                case "unarchive": return StickerEngine.warranty(id: itemID, context: context)?.archivedAt == nil
                default: return true
                }
            },
            prefill: {
                if delete { AssistantPagePrefill.put(.warranty(itemID: itemID, delete: true)) } else { AssistantPagePrefill.clear() }
            },
            report: { record, context, lang in
                let after = StickerEngine.warranty(id: itemID, context: context)
                var out = outcome(record, item: after, edited: false, tap: tap,
                                  stamp: delete ? KeeperChatCopy.stampDeleted(lang) : KeeperChatCopy.stampEdited(lang), lang: lang)
                if delete { out.fields["item"] = ["id": .string(AssistantShortID.short(itemID)), "name": .string(itemName)] }
                return out
            })
        return handoff.run(ctx)
    }
}
