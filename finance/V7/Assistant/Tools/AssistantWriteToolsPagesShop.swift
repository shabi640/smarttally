//
//  AssistantWriteToolsPagesShop.swift
//  finance · v7 AI 接口批 · propose_shop：店的开、改名、合并、关、再开（单元 C3；规格 §5.4 `propose_shop`，稿图 87 第一轮）
//
//  | 动作 | 摆在哪 | 写入（用户按了才写） |
//  |---|---|---|
//  | create | 24 开新店，名字（和额度）填好 | 页上「开张」→ `ShopsEngine.create` |
//  | rename | 32 改名，新名字填好 | 弹层上「改好」→ `ShopsEngine.rename` |
//  | merge | 30 合并页，「并进这家」先选好 `into`（第四轮 W3 · 清单 A4 加的读槽 `AssistantPagePrefill.takeMerge`；用户在页上还能换） | 页上「合并」→ `ShopsEngine.merge` |
//  | close | 34 关店弹层（落库 `ShopsEngine.closeShop`：额度作废、规则改指 App 推荐的那家，dry_run 照它说） | 弹层上「关店」→ `ShopsEngine.closeShop` |
//  | reopen | 聊天里的确认小票（v7 没有专门的再开确认面） | 按「好」→ `ShopsEngine.reopen`（actor `.keeper`） |
//  不许做的：v7 不能删店，只能关或合并 ⇒ `delete` 回 `unsupported` 并说这两条路；钱庄不是一家店（不能改名 / 合并 / 关）；
//  合并搬的是全部时段、全部币种的小票，源店额度作废（`dry_run` 的 `preview` 里照实给）。
//  名字的规矩照页面：≤ 12 个字（规格）、不能叫「钱庄 / Bank」、不能和街上已有的店同名（`ShopNaming.resolve` 认得的都算）。
//

import Foundation
import SwiftData

@MainActor
struct ProposeShopTool: AssistantTool {
    let name = AssistantToolName.proposeShop
    static let actions = ["create", "rename", "merge", "close", "reopen"]

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        typealias C = AssistantWriteToolsPagesCopy
        let lang = ctx.lang
        do {
            if let raw = input["action"]?.stringValue?.lowercased(), ["delete", "remove", "drop"].contains(raw) {
                throw AssistantToolError(.unsupported, C.cannotDeleteShop(lang))
            }
            let action = try AssistantPagesInput.action(input, allowed: Self.actions, lang: lang)
            let dry = try AssistantPagesInput.dryRun(input, lang: lang)
            if action == "create" { return try AssistantShopPlans.create(input, dry: dry, ctx: ctx) }
            let shop = try AssistantShopPlans.streetShop(try AssistantPagesInput.required(input, "shop", lang: lang), ctx: ctx)
            switch action {
            case "rename": return try AssistantShopPlans.rename(shop, input, dry: dry, ctx: ctx)
            case "merge": return try AssistantShopPlans.merge(shop, input, dry: dry, ctx: ctx)
            case "close": return try AssistantShopPlans.close(shop, dry: dry, ctx: ctx)
            default:
                guard let confirm = try AssistantShopPlans.reopen(shop, dry: dry, ctx: ctx) else {
                    return AssistantPagesInput.dryRunResult(AssistantShopPlans.reopenLines(shop, ctx: ctx))
                }
                return await confirm.run(ctx)
            }
        } catch let error as AssistantToolError {
            return .failed(error)
        } catch {
            return .failed(AssistantToolError(.invalid, AssistantPreviewCopy.notWritten(lang)))
        }
    }
}

@MainActor
enum AssistantShopPlans {
    typealias C = AssistantWriteToolsPagesCopy

    /// 规格：店名 ≤ 12 个字。
    static let maxName = 12

    /// 街上的一家店（开着的、关着的都算；钱庄不算）。
    static func streetShop(_ name: String, ctx: AssistantToolContext) throws -> TransactionCategory {
        let shop = try AssistantPagesInput.shop(name, ctx: ctx)
        guard ShopsEngine.isStreetShop(shop) else { throw AssistantReceiptInput.invalid(C.bankIsNotAShop(ctx.lang)) }
        return shop
    }

    static func json(_ shop: TransactionCategory, lang: String) -> AssistantJSON {
        ["id": .string(AssistantShortID.short(shop.id)), "name": .string(ShopNaming.displayName(shop, lang: lang))]
    }

    /// 新名字能不能用（同 24 / 32 页上的判据）：不空、≤ 12、不是保留名、不和别的店撞。`except` = 改名时它自己。
    static func checkName(_ input: AssistantJSON, except: TransactionCategory?, ctx: AssistantToolContext) throws -> String {
        let lang = ctx.lang
        let name = try AssistantPagesInput.required(input, "name", max: maxName, lang: lang)
        guard !ShopsEngine.isReservedName(name) else { throw AssistantReceiptInput.invalid(C.reservedShopName(lang)) }
        if let hit = ShopNaming.resolve(name, context: ctx.modelContext), hit.id != except?.id {
            throw AssistantReceiptInput.invalid(hit.isClosed ? C.duplicateClosedShop(ShopCopy.name(hit), lang) : C.duplicateShop(ShopCopy.name(hit), lang))
        }
        return name
    }

    static func shopOutcome(_ record: ChangeRecord, shop: TransactionCategory?, edited: Bool, place: String, tap: String,
                            stamp: String, lang: String) -> AssistantPreviewOutcome {
        var fields: [String: AssistantJSON] = ["record_id": .string(AssistantRecordRef.short(record.id))]
        if let shop { fields["shop"] = json(shop, lang: lang) }
        let stub = AssistantPreviewStub(stamp: stamp, title: AssistantPagesInput.title(record, lang: lang),
                                        sub: AssistantPagesInput.pageSub(record, place: place, tap: tap, fact: nil, lang: lang))
        return AssistantPreviewOutcome(edited ? .editedApplied : .applied, fields: fields, recordID: record.id, stub: stub)
    }

    // MARK: create

    static func create(_ input: AssistantJSON, dry: Bool, ctx: AssistantToolContext) throws -> AssistantToolResult {
        let lang = ctx.lang
        let name = try checkName(input, except: nil, ctx: ctx)
        let home = StreetSettings.homeCurrency
        let limit = try AssistantPagesInput.amount(input, "limit", currency: home, lang: lang)
        var lines = [KeeperCardLine(C.newShopLabel(lang), name)]
        lines.append(KeeperCardLine(C.limitLabel(lang), limit.map { C.perMonth(STMoney.compact($0, home), lang) } ?? C.noLimit(lang)))
        if dry { return AssistantPagesInput.dryRunResult(lines, extra: [("shop", ["name": .string(name)])]) }
        let tap = L("开张", "Open", lang)
        let handoff = AssistantPageHandoff(
            tool: .proposeShop, target: ["action": "create"],
            changed: .compact([("name", .string(name)), ("limit", limit.map(AssistantJSON.number))]),
            destination: .route(.newShop, .keeper), title: C.newShopTitle(name, lang), tap: tap, place: C.placeNewShop(lang),
            prefilled: true, expectation: AssistantPreviewExpectation(kinds: [.addShop]),
            matches: { _, _ in true },
            prefill: {
                AssistantPagePrefill.put(.newShop)
                AssistantPrefill.newShop = AssistantPrefill.NewShop(name: name, limit: limit)
            },
            report: { record, context, lang in
                let shop = record.entityIDs.first.flatMap { ShopsEngine.shop(id: $0, context: context) }
                let edited = shop.map { ShopNaming.foldKey($0.name) != ShopNaming.foldKey(name) || $0.monthlyLimit != limit } ?? false
                return shopOutcome(record, shop: shop, edited: edited, place: C.placeNewShop(lang), tap: tap,
                                   stamp: KeeperChatCopy.stampLogged(lang), lang: lang)
            },
            requiresPageTake: true)   // 新建类：只认交接条被那一页取走之后的回执（FX-B · R1-5）
        return handoff.run(ctx)
    }

    // MARK: rename

    static func rename(_ shop: TransactionCategory, _ input: AssistantJSON, dry: Bool, ctx: AssistantToolContext) throws -> AssistantToolResult {
        let lang = ctx.lang
        let name = try checkName(input, except: shop, ctx: ctx)
        guard RenameSheet.storedName(for: name, shop: shop) != shop.name else { throw AssistantReceiptInput.invalid(C.alreadySo(lang)) }
        let old = ShopCopy.name(shop)
        let lines = [KeeperCardLine(C.nameLabel(lang), "\(old) → \(name)", emphasis: name),
                     KeeperCardLine(C.followsLabel(lang), C.renameFollows(lang))]
        if dry { return AssistantPagesInput.dryRunResult(lines) }
        let shopID = shop.id
        let tap = L("改好", "Done", lang)
        let handoff = AssistantPageHandoff(
            tool: .proposeShop, target: ["action": "rename", "shop": .string(AssistantShortID.short(shopID))], changed: ["name": .string(name)],
            destination: .sheet(.rename(shopID: shopID)), title: C.renameTitle(old, name, lang), tap: tap, place: C.placeRename(lang),
            prefilled: true, expectation: AssistantPreviewExpectation(kinds: [.renameShop], entityID: shopID),
            matches: { _, _ in true },
            prefill: {
                AssistantPagePrefill.put(.rename(shopID: shopID))
                AssistantPrefill.renameShop = name
            },
            report: { record, context, lang in
                let after = ShopsEngine.shop(id: shopID, context: context)
                let edited = after.map { $0.name != RenameSheet.storedName(for: name, shop: $0) } ?? false
                return shopOutcome(record, shop: after, edited: edited, place: C.placeRename(lang), tap: tap,
                                   stamp: KeeperChatCopy.stampEdited(lang), lang: lang)
            })
        return handoff.run(ctx)
    }

    // MARK: merge

    static func merge(_ shop: TransactionCategory, _ input: AssistantJSON, dry: Bool, ctx: AssistantToolContext) throws -> AssistantToolResult {
        let lang = ctx.lang
        let into = try streetShop(try AssistantPagesInput.required(input, "into", lang: lang), ctx: ctx)
        guard into.id != shop.id else { throw AssistantReceiptInput.invalid(C.mergeSameShop(lang)) }
        guard !into.isClosed else { throw AssistantReceiptInput.invalid(C.mergeIntoClosed(ShopCopy.name(into), lang)) }
        let p = ShopsEngine.mergePreview(shop, into: into, context: ctx.modelContext)
        let home = StreetSettings.homeCurrency
        var lines = [KeeperCardLine(C.movesLabel(lang), C.movesAll(p.receiptCount, into: ShopCopy.name(into), lang))]
        if let void = p.voidedLimit { lines.append(KeeperCardLine(C.limitLabel(lang), C.limitVoid(STMoney.compact(void, home), lang))) }
        if !p.redirectedMerchants.isEmpty {
            lines.append(KeeperCardLine(C.rulesLabel(lang), C.rulesFollow(p.redirectedMerchants.count, into: ShopCopy.name(into), lang)))
        }
        let preview: AssistantJSON = .compact([("moved", .number(Double(p.receiptCount))),
                                               ("rules", .number(Double(p.redirectedMerchants.count))),
                                               ("limit_void", p.voidedLimit.map(AssistantJSON.number))])
        if dry { return AssistantPagesInput.dryRunResult(lines, extra: [("preview", preview)]) }
        let sourceID = shop.id
        let intoID = into.id
        let tap = L("合并", "Merge", lang)
        let handoff = AssistantPageHandoff(
            tool: .proposeShop, target: ["action": "merge", "shop": .string(AssistantShortID.short(sourceID))],
            changed: ["into": .string(AssistantShortID.short(intoID))],
            destination: .route(.merge(sourceID), .keeper), title: C.mergeTitle(ShopCopy.name(shop), ShopCopy.name(into), lang), tap: tap,
            place: C.placeMerge(lang), prefilled: true,
            expectation: AssistantPreviewExpectation(kinds: [.mergeShops], entityID: sourceID),
            matches: { _, _ in true },
            prefill: {
                // 「并进这家」先选好模型说的那一家（第四轮 W3 · 清单 A4：原来只开页，页上预选的是 App 推荐的店，去处条和页面各说各的）。
                AssistantPagePrefill.put(.merge(sourceShopID: sourceID))
                AssistantPrefill.mergeInto = intoID
            },
            report: { record, context, lang in
                // 合并的回执 entityIDs = [目标, 源, …小票]：用户在页上换了目标 ⇒ edited_applied。
                let target = record.entityIDs.first.flatMap { ShopsEngine.shop(id: $0, context: context) }
                return shopOutcome(record, shop: target, edited: target.map { $0.id != intoID } ?? false, place: C.placeMerge(lang), tap: tap,
                                   stamp: KeeperChatCopy.stampEdited(lang), lang: lang)
            })
        return handoff.run(ctx)
    }

    // MARK: close

    static func close(_ shop: TransactionCategory, dry: Bool, ctx: AssistantToolContext) throws -> AssistantToolResult {
        let lang = ctx.lang
        guard !shop.isClosed else { throw AssistantReceiptInput.invalid(C.shopAlreadyClosed(ShopCopy.name(shop), lang)) }
        let p = ShopsEngine.closePreview(shop, context: ctx.modelContext)
        // 关店真正落库的是关店弹层（34）：`ShopsEngine.closeShop(voidLimit: true, redirectRulesTo: suggestedTarget)` —— 额度作废、
        // 指着它的规则改指 App 推荐的那一家（弹层那张单子，稿图 34 原字：「「星巴克」以后归吃饭铺（可改）」）。dry_run 照它说（W3 · 清单 D8 ①：
        // 原来说「N 条还指着它」，按下去却改指了别家）；没有别的店可指时规则不动、掌柜以后重新猜（同弹层）。
        let target = ShopsEngine.suggestedTarget(for: shop, context: ctx.modelContext)
        let home = StreetSettings.homeCurrency
        var lines = [KeeperCardLine(C.receiptsLabel(lang), C.receiptsKept(p.receiptCount, lang))]
        if let limit = p.limit { lines.append(KeeperCardLine(C.limitLabel(lang), C.limitVoid(STMoney.compact(limit, home), lang))) }
        if !p.ruleMerchants.isEmpty {
            let n = p.ruleMerchants.count
            lines.append(KeeperCardLine(C.rulesLabel(lang), target.map { C.rulesFollow(n, into: ShopCopy.name($0, lang: lang), lang) }
                                                            ?? C.rulesGuessedAfresh(n, lang)))
        }
        if p.templateCount > 0 { lines.append(KeeperCardLine(C.billsLabel(lang), C.billsStay(p.templateCount, lang))) }
        let rulesTo: AssistantJSON? = p.ruleMerchants.isEmpty ? nil : target.map { .string(ShopNaming.displayName($0, lang: lang)) }
        let preview: AssistantJSON = .compact([("moved", 0), ("rules", .number(Double(p.ruleMerchants.count))), ("rules_to", rulesTo),
                                               ("limit_void", p.limit.map(AssistantJSON.number)),
                                               ("bills", p.templateCount > 0 ? .number(Double(p.templateCount)) : nil)])
        if dry { return AssistantPagesInput.dryRunResult(lines, extra: [("preview", preview)]) }
        let shopID = shop.id
        let tap = L("关店", "Close shop", lang)
        let handoff = AssistantPageHandoff(
            tool: .proposeShop, target: ["action": "close", "shop": .string(AssistantShortID.short(shopID))], changed: ["closed": true],
            destination: .sheet(.closeShop(shopID: shopID)), title: C.closeTitle(ShopCopy.name(shop), lang), tap: tap,
            place: C.placeClose(lang), prefilled: false,
            expectation: AssistantPreviewExpectation(kinds: [.closeShop], entityID: shopID),
            matches: { _, _ in true },
            prefill: { AssistantPagePrefill.clear() },
            report: { record, context, lang in
                shopOutcome(record, shop: ShopsEngine.shop(id: shopID, context: context), edited: false, place: C.placeClose(lang), tap: tap,
                            stamp: KeeperChatCopy.stampEdited(lang), lang: lang)
            })
        return handoff.run(ctx)
    }

    // MARK: reopen（聊天里的确认小票）

    static func reopenLines(_ shop: TransactionCategory, ctx: AssistantToolContext) -> [KeeperCardLine] {
        let lang = ctx.lang
        let p = ShopsEngine.closePreview(shop, context: ctx.modelContext)
        let home = StreetSettings.homeCurrency
        return [KeeperCardLine(C.receiptsLabel(lang), C.receiptsAllThere(p.receiptCount, lang)),
                KeeperCardLine(C.limitLabel(lang), shop.monthlyLimit.map { C.perMonth(STMoney.compact($0, home), lang) } ?? C.noLimit(lang)),
                KeeperCardLine(C.signLabel(lang), C.signBack(lang))]
    }

    static func reopen(_ shop: TransactionCategory, dry: Bool, ctx: AssistantToolContext) throws -> AssistantChatConfirm? {
        let lang = ctx.lang
        guard shop.isClosed else { throw AssistantReceiptInput.invalid(C.shopNotClosed(ShopCopy.name(shop), lang)) }
        if dry { return nil }
        let shopID = shop.id
        let context = ctx.modelContext
        return AssistantChatConfirm(
            tool: .proposeShop, target: ["action": "reopen", "shop": .string(AssistantShortID.short(shopID))], changed: ["closed": false],
            title: C.reopenTitle(ShopCopy.name(shop), lang), lines: reopenLines(shop, ctx: ctx), warn: nil, tone: .normal,
            okTitle: KeeperChatCopy.ok(lang), okIcon: "store",
            apply: { now in
                guard let shop = ShopsEngine.shop(id: shopID, context: context), shop.isClosed else {
                    throw AssistantPreviewFailure(C.shopChanged(lang), changedAfterPreview: true)
                }
                let record = try ShopsEngine.reopen(shop, actor: .keeper, context: context)
                let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampEdited(lang), title: AssistantPagesInput.title(record, lang: lang),
                                                sub: AssistantPagesInput.keeperSub(now, lang: lang))
                return AssistantPreviewOutcome(.applied, fields: ["shop": json(shop, lang: lang), "record_id": .string(AssistantRecordRef.short(record.id))],
                                               recordID: record.id, stub: stub)
            })
    }
}
