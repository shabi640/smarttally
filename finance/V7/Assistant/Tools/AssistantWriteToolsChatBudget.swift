//
//  AssistantWriteToolsChatBudget.swift
//  finance · v7 AI 接口批 · propose_budget（设或撤电力、按店额度）与 propose_rule（定或删一条商家 → 店的规则）
//  （单元 C2；规格 §5.4 `propose_budget` 1916–1971、`propose_rule` 1972–2027；稿图 92 第一张）
//
//  · 写入走带校验的函数（契约 §2.12）：`PowerEngine.set / remove`、`ShopsEngine.setLimit`、`RulesEngine.set / delete`。
//  · 额度和电力都按主币种（规格「不许做的」）。撤掉电力之后下一期不会自动续（`PowerEngine.renewIfNeeded` 第 4 条：最近一条是撤掉的就不续）：卡上印。
//  · 规则：同一条「你定的」规则原样再定一次 `RulesEngine.set` 会抛 `.unchanged`（FIX10 第 7 条）⇒ 预览时就回 `invalid`，不摆一张按了必失败的卡。
//    搬历史是全部时间、全部币种：卡上印张数（`RulesEngine.historyPreview`）。
//  · 按「好」时先比对登记时的值（电力 / 额度 / 规则的样子、要搬的那几张），变了 ⇒ `failed`。
//

import Foundation
import SwiftData

// MARK: - propose_budget

@MainActor
struct ProposeBudgetTool: AssistantTool {
    let name = AssistantToolName.proposeBudget

    enum Scope: String { case power, shopLimit = "shop_limit" }

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        typealias C = AssistantWriteToolsChatCopy
        let scope: Scope
        let amount: Double?
        let dryRun: Bool
        var shop: TransactionCategory?
        do {
            guard let fields = input.objectValue else { throw AssistantReceiptInput.invalid(C.notObject(lang)) }
            dryRun = try AssistantWriteToolsChat.dryRun(input, lang: lang)
            scope = try AssistantWriteToolsChat.enumValue(input, "scope", lang: lang)
            // amount 必填：显式的 null = 撤掉（`input["amount"]` 把 null 当没有，这里直接看原始的格）。
            guard let raw = fields["amount"] else { throw AssistantReceiptInput.invalid(C.budgetAmountMissing(lang)) }
            if raw == .null {
                amount = nil
            } else {
                guard let n = raw.doubleValue, n.isFinite, n > 0, n < 1e12 else { throw AssistantReceiptInput.invalid(C.budgetAmountInvalid(lang)) }
                // 取整后是 0 的拒（W3 · 清单 D2：原来 0.004 取整成 0，摆出「电力 £1,200 → £0」）。
                amount = try AssistantReceiptInput.rounded(n, currency: StreetSettings.homeCurrency, lang: lang)
            }
            if scope == .shopLimit {
                guard let name = try AssistantReceiptInput.string(input, "shop", lang: lang), !name.isEmpty else {
                    throw AssistantReceiptInput.invalid(C.budgetNeedsShop(lang))
                }
                guard let hit = ShopNaming.resolve(name, context: ctx.modelContext), ShopsEngine.isStreetShop(hit) else {
                    let names = AssistantReceiptInput.suggestedShops(ctx: ctx).map { AssistantJSON.string(ShopNaming.displayName($0, lang: lang)) }
                    throw AssistantToolError(.notFound, AssistantWriteToolsReceiptCopy.shopNotFound(name, lang), candidates: names)
                }
                shop = hit
            }
        } catch let error as AssistantToolError {
            return .failed(error)
        } catch {
            return .failed(AssistantToolError(.invalid, AssistantPreviewCopy.notWritten(lang)))
        }

        let plan: AssistantBudgetPlan
        switch AssistantBudgetPlan.make(scope: scope, shop: shop, amount: amount, ctx: ctx) {
        case .failure(let error): return .failed(error)
        case .success(let p): plan = p
        }
        if dryRun {
            return .ok(.compact([("dry_run", true), ("changed", plan.changed),
                                 ("effects", .array(plan.lines.prefix(4).map { .string("\($0.label) · \($0.value)") }))]))
        }
        let utterance = ctx.utterance
        let context = ctx.modelContext
        return await AssistantWriteToolsChat.confirm(name, ctx: ctx, target: plan.target, changed: plan.changed, card: { id in
            KeeperConfirmCardModel(previewID: id, number: AssistantPreviewStore.number(id), title: plan.title,
                                   said: AssistantWriteToolsReceiptCopy.said(utterance, lang), lines: plan.lines, warn: plan.warn,
                                   okTitle: KeeperChatCopy.ok(lang), okIcon: "check")
        }) { _, now in
            try plan.apply(context: context, now: now, lang: lang, utterance: utterance)
        }
    }
}

@MainActor
struct AssistantBudgetPlan {
    let scope: ProposeBudgetTool.Scope
    let shopID: UUID?
    let shopName: String?
    /// 现在 / 要变成的数（nil = 没有 / 撤掉）。
    let old: Double?
    let new: Double?
    let code: String
    var title = ""
    var lines: [KeeperCardLine] = []
    var warn: String?

    /// 返回给模型的 `changed`：`{power|limit: [旧, 新]}`（没有 = null）。
    var changed: AssistantJSON {
        [scope == .power ? "power" : "limit": [old.map(AssistantJSON.number) ?? .null, new.map(AssistantJSON.number) ?? .null]]
    }
    var target: AssistantJSON {
        .compact([("scope", .string(scope.rawValue)), ("shop", shopName.map(AssistantJSON.string))])
    }

    static func make(scope: ProposeBudgetTool.Scope, shop: TransactionCategory?, amount: Double?,
                     ctx: AssistantToolContext) -> Result<AssistantBudgetPlan, AssistantToolError> {
        let lang = ctx.lang
        typealias C = AssistantWriteToolsChatCopy
        let code = StreetSettings.homeCurrency
        let m = { (v: Double) in AssistantWriteToolsChat.money(v, code) }
        let same = { (a: Double, b: Double) in MoneyRounding.toMinorUnits(a, code: code).rounded() == MoneyRounding.toMinorUnits(b, code: code).rounded() }

        switch scope {
        case .power:
            let power = KeeperFacts.power(now: ctx.now, context: ctx.modelContext, currency: code)
            let old = power?.amount
            if let amount, let old, same(amount, old) { return .failure(AssistantToolError(.invalid, C.budgetSame(m(old), lang))) }
            if amount == nil, old == nil { return .failure(AssistantToolError(.notFound, C.noPowerToRemove(lang))) }
            var plan = AssistantBudgetPlan(scope: .power, shopID: nil, shopName: nil, old: old, new: amount, code: code)
            plan.title = C.powerTitle(old: old.map(m), new: amount.map(m), lang)
            let p = KeeperFacts.period(containing: ctx.now)
            let spent = power?.spent ?? KeeperFacts.sum(
                KeeperFacts.shopReceipts(from: p.start, to: min(p.end, KeeperFacts.endOfToday(ctx.now)), currency: code, context: ctx.modelContext)
                    .filter { $0.source != ReceiptSource.bill }, currency: code)
            let days = p.daysLeftAfterToday
            if let amount {
                let newText = m(amount)
                plan.lines.append(KeeperCardLine(C.powerLabel(lang), old.map { "\(m($0)) → \(newText)" } ?? newText, emphasis: newText))
                let newLeft = MoneyRounding.round(amount - spent, to: code)
                plan.lines.append(KeeperCardLine(C.leftLabel(lang), power.map { "\(m($0.left)) → \(m(newLeft))" } ?? m(newLeft)))
                let perDay = newLeft > 0 ? newLeft / Double(max(days, 1)) : 0
                let perDayText = STMoney.whole(perDay, code)
                plan.lines.append(KeeperCardLine(C.perDayLabel(lang),
                                                 C.perDay(power.map { "\(STMoney.whole($0.perDayLeft, code)) → \(perDayText)" } ?? perDayText, days: days, lang)))
                plan.lines.append(KeeperCardLine(C.nextPeriodLabel(lang), C.refillsSame(lang)))
            } else if let power {
                plan.lines.append(KeeperCardLine(C.nowLabel(lang), C.nowLeft(m(power.amount), left: m(power.left), lang)))
                plan.lines.append(KeeperCardLine(C.streetLabel(lang), C.powerOffStreet(lang)))
                plan.warn = C.powerOffWarn(lang)
            }
            return .success(plan)

        case .shopLimit:
            guard let shop else { return .failure(AssistantToolError(.invalid, C.budgetNeedsShop(lang))) }
            let label = ReceiptCopy.shopLabel(shop, lang: lang)
            let old = shop.monthlyLimit.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            if let amount, let old, same(amount, old) { return .failure(AssistantToolError(.invalid, C.budgetSame(m(old), lang))) }
            if amount == nil, old == nil { return .failure(AssistantToolError(.notFound, C.noLimitToRemove(label, lang))) }
            var plan = AssistantBudgetPlan(scope: .shopLimit, shopID: shop.id, shopName: shop.name, old: old, new: amount, code: code)
            // 标题里店的写法照稿图 92：「咖啡铺额度 · …」/ "Coffee limit · …"（第五轮 R5B 跟进：原来英文印 "Coffee shop limit"，`KeeperStubCopy.shopInTitle`）。
            plan.title = C.limitTitle(shop: KeeperStubCopy.shopInTitle(shop, lang: lang), old: old.map(m), new: amount.map(m), lang)
            let month = KeeperFacts.shopMonth(shopName: shop.name, currency: code, now: ctx.now, context: ctx.modelContext)
            if let amount {
                let newText = m(amount)
                plan.lines.append(KeeperCardLine(C.monthlyLimitLabel(lang), old.map { "\(m($0)) → \(newText)" } ?? newText, emphasis: newText))
                let newLeft = amount - month.total
                plan.lines.append(KeeperCardLine(C.leftLabel(lang), old.map { "\(m($0 - month.total)) → \(m(newLeft))" } ?? m(newLeft)))
                plan.lines.append(KeeperCardLine(C.signLabel(lang), old == nil ? C.signNew(lang) : C.signStill(lang)))
            } else if let old {
                plan.lines.append(KeeperCardLine(C.nowLabel(lang), C.nowLeft(m(old), left: m(old - month.total), lang)))
                plan.lines.append(KeeperCardLine(C.signLabel(lang), C.signGone(lang)))
            }
            return .success(plan)
        }
    }

    func apply(context: ModelContext, now: Date, lang: String, utterance: String) throws -> AssistantPreviewOutcome {
        let changedAfter = AssistantPreviewFailure(AssistantPreviewCopy.changedAfterPreview(lang), changedAfterPreview: true)
        let record: ChangeRecord
        switch scope {
        case .power:
            let current = KeeperFacts.power(now: now, context: context, currency: code)?.amount
            guard current == old else { throw changedAfter }
            if let new {
                record = try PowerEngine.set(amount: new, by: PowerPlan.setByKeeper, context: context)
            } else {
                record = try PowerEngine.remove(by: PowerPlan.setByKeeper, context: context)
            }
        case .shopLimit:
            guard let shopID, let shop = ShopsEngine.shop(id: shopID, context: context) else { throw changedAfter }
            let current = shop.monthlyLimit.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            guard current == old else { throw changedAfter }
            record = try ShopsEngine.setLimit(shop, amount: new, actor: .keeper, context: context)
        }
        AssistantWriteToolsChat.markKeeper(record, utterance: utterance, context: context)
        let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampEdited(lang), title: L(zh: record.titleZh, en: record.titleEn, lang),
                                        sub: "\(STDates.hm(now)) · \(AssistantWriteToolsChatCopy.byKeeper(lang))")
        return AssistantPreviewOutcome(.applied, fields: ["changed": changed, "record_id": .string(AssistantShortID.record(record.id))],
                                       recordID: record.id, stub: stub)
    }
}

// MARK: - propose_rule

@MainActor
struct ProposeRuleTool: AssistantTool {
    let name = AssistantToolName.proposeRule

    enum Action: String { case set, delete }

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        typealias C = AssistantWriteToolsChatCopy
        let plan: AssistantRulePlan
        let dryRun: Bool
        do {
            guard input.objectValue != nil else { throw AssistantReceiptInput.invalid(C.notObject(lang)) }
            dryRun = try AssistantWriteToolsChat.dryRun(input, lang: lang)
            let action: Action = try AssistantWriteToolsChat.enumValue(input, "action", lang: lang)
            guard let merchant = try AssistantReceiptInput.string(input, "merchant", max: 40, lang: lang) else {
                throw AssistantReceiptInput.invalid(C.missing("merchant", lang))
            }
            guard !TransactionManager.normalizeMerchant(merchant).isEmpty else { throw AssistantReceiptInput.invalid(C.ruleMerchantEmpty(lang)) }
            let move = try AssistantReceiptInput.bool(input, "move_history", lang: lang) ?? false
            switch action {
            case .set:
                guard let name = try AssistantReceiptInput.string(input, "shop", lang: lang), !name.isEmpty else {
                    throw AssistantReceiptInput.invalid(C.ruleNeedsShop(lang))
                }
                let shop = try AssistantReceiptInput.shop(name, ctx: ctx)
                plan = try AssistantRulePlan.set(merchant: merchant, shop: shop, move: move, ctx: ctx)
            case .delete:
                plan = try AssistantRulePlan.delete(merchant: merchant, ctx: ctx)
            }
        } catch let error as AssistantToolError {
            return .failed(error)
        } catch {
            return .failed(AssistantToolError(.invalid, AssistantPreviewCopy.notWritten(lang)))
        }
        if dryRun {
            return .ok(.compact([("dry_run", true), ("would_move", plan.isDelete ? nil : .number(Double(plan.wouldMove))),
                                 ("effects", .array(plan.lines.prefix(4).map { .string("\($0.label) · \($0.value)") }))]))
        }
        let utterance = ctx.utterance
        let context = ctx.modelContext
        let moving = plan.move && plan.wouldMove > 0
        return await AssistantWriteToolsChat.confirm(name, ctx: ctx, target: ["merchant": .string(plan.merchant)], changed: plan.changed, card: { id in
            KeeperConfirmCardModel(previewID: id, number: AssistantPreviewStore.number(id), title: plan.title,
                                   said: AssistantWriteToolsReceiptCopy.said(utterance, lang), lines: plan.lines,
                                   tone: plan.isDelete ? .destructive : .normal,
                                   okTitle: plan.isDelete ? KeeperChatCopy.okDelete(lang) : (moving ? KeeperChatCopy.okMove(plan.wouldMove, lang) : KeeperChatCopy.ok(lang)),
                                   okIcon: plan.isDelete ? "x" : "check")
        }) { _, now in
            try plan.apply(context: context, now: now, lang: lang, utterance: utterance)
        }
    }
}

@MainActor
struct AssistantRulePlan {
    let merchant: String
    let isDelete: Bool
    var shopID: UUID?
    var move = false
    var wouldMove = 0
    /// 登记时规则的样子（同商家那几行：id · 店 · 你定的没有）与要搬的那几张（按「好」时比对）。
    var ruleState: [String] = []
    var moveIDs: [UUID] = []
    var title = ""
    var lines: [KeeperCardLine] = []

    var changed: AssistantJSON {
        .compact([("action", .string(isDelete ? "delete" : "set")), ("move_history", move ? true : nil)])
    }

    static func state(_ merchant: String, context: ModelContext) -> [String] {
        TransactionManager(context: context).rules(sameMerchantAs: merchant).map { "\($0.id)|\($0.category)|\($0.isUserDefined)" }
    }

    static func candidates(_ merchant: String, shop: TransactionCategory, context: ModelContext) -> [UUID] {
        let manager = TransactionManager(context: context)
        let rule = manager.rules(sameMerchantAs: merchant).first ?? CategoryRule(merchantKeyword: merchant, category: shop.name)
        return manager.ruleHistoryCandidates(for: rule, target: shop.name).map(\.id)
    }

    static func set(merchant: String, shop: TransactionCategory, move: Bool, ctx: AssistantToolContext) throws -> AssistantRulePlan {
        let lang = ctx.lang
        typealias C = AssistantWriteToolsChatCopy
        let context = ctx.modelContext
        let same = TransactionManager(context: context).rules(sameMerchantAs: merchant)
        let preview = RulesEngine.historyPreview(merchant: merchant, to: shop, context: context)
        // 同 `RulesEngine.set` 的「变不变」判据（你定的）：规则没变、又没有要搬的 ⇒ 它会抛 `.unchanged`。
        if let existing = same.first {
            let ruleChanges = existing.category != shop.name || !existing.isUserDefined || same.count > 1
            if !ruleChanges, !(move && preview.count > 0) { throw AssistantReceiptInput.invalid(C.ruleUnchanged(lang)) }
        }
        var plan = AssistantRulePlan(merchant: merchant, isDelete: false)
        plan.shopID = shop.id
        plan.move = move
        plan.wouldMove = preview.count
        plan.ruleState = state(merchant, context: context)
        plan.moveIDs = move ? candidates(merchant, shop: shop, context: context) : []
        plan.title = C.ruleTitle(merchant: merchant, shopZhPu: RulesCopy.shopZh(shop), shopEn: RulesCopy.shopEn(shop), lang)
        plan.lines.append(KeeperCardLine(C.ruleLabel(lang), C.ruleBecomes(lang)))
        if let existing = same.first, !ReceiptRules.sameShop(existing.category, shop.name) {
            plan.lines.append(KeeperCardLine(C.nowLabel(lang), C.ruleNow(ReceiptCopy.shopLabel(canonical: existing.category, lang: lang), lang)))
        }
        plan.lines.append(KeeperCardLine(C.pastLabel(lang), move && preview.count > 0 ? C.pastMove(preview.count, lang) : C.pastStay(preview.count, lang)))
        return plan
    }

    static func delete(merchant: String, ctx: AssistantToolContext) throws -> AssistantRulePlan {
        let lang = ctx.lang
        typealias C = AssistantWriteToolsChatCopy
        guard let rule = RulesEngine.rule(forMerchant: merchant, context: ctx.modelContext) else {
            let near = RulesEngine.search(merchant, context: ctx.modelContext).prefix(AssistantLimits.maxCandidates)
                .map { AssistantJSON.string($0.merchantKeyword) }
            throw AssistantToolError(.notFound, C.ruleNotFound(merchant, lang), candidates: Array(near))
        }
        var plan = AssistantRulePlan(merchant: rule.merchantKeyword, isDelete: true)
        plan.ruleState = state(merchant, context: ctx.modelContext)
        let zhShop = RulesCopy.withPu(ShopNaming.displayName(canonical: rule.category, lang: "zh-Hans"))
        plan.title = C.ruleDeleteTitle(merchant: rule.merchantKeyword, shopZhPu: zhShop,
                                       shopEn: ShopNaming.displayName(canonical: rule.category, lang: "en"), lang)
        plan.lines.append(KeeperCardLine(C.fromNowLabel(lang), C.ruleGuessAgain(rule.merchantKeyword, lang)))
        plan.lines.append(KeeperCardLine(C.pastLabel(lang), C.pastUntouched(lang)))
        return plan
    }

    func apply(context: ModelContext, now: Date, lang: String, utterance: String) throws -> AssistantPreviewOutcome {
        let changedAfter = AssistantPreviewFailure(AssistantPreviewCopy.changedAfterPreview(lang), changedAfterPreview: true)
        guard AssistantRulePlan.state(merchant, context: context) == ruleState else { throw changedAfter }
        let record: ChangeRecord
        var fields: [String: AssistantJSON] = [:]
        if isDelete {
            guard let rule = RulesEngine.rule(forMerchant: merchant, context: context) else { throw changedAfter }
            record = try RulesEngine.delete(rule, actor: .keeper, context: context)
        } else {
            guard let shopID, let shop = ShopsEngine.shop(id: shopID, context: context) else { throw changedAfter }
            // 规则指去的店摆着的时候关了 ⇒ 不定这条规则、也不搬旧小票（FX-B · R1-10）。
            guard !shop.isClosed else {
                throw AssistantPreviewFailure(AssistantPreviewCopy.shopClosed(ReceiptCopy.shopLabel(shop, lang: lang), lang),
                                              changedAfterPreview: true)
            }
            if move { guard AssistantRulePlan.candidates(merchant, shop: shop, context: context) == moveIDs else { throw changedAfter } }
            record = try RulesEngine.set(merchant: merchant, shop: shop, userDefined: true, moveHistory: move, actor: .keeper, context: context)
            fields["moved"] = .number(Double(record.changeKind == .moveHistory ? max(0, record.entityIDs.count - 1) : 0))
        }
        AssistantWriteToolsChat.markKeeper(record, utterance: utterance, context: context)
        fields["record_id"] = .string(AssistantShortID.record(record.id))
        let stub = AssistantPreviewStub(stamp: isDelete ? KeeperChatCopy.stampDeleted(lang) : KeeperChatCopy.stampEdited(lang),
                                        title: L(zh: record.titleZh, en: record.titleEn, lang),
                                        sub: "\(STDates.hm(now)) · \(AssistantWriteToolsChatCopy.byKeeper(lang))")
        return AssistantPreviewOutcome(.applied, fields: fields, recordID: record.id, stub: stub)
    }
}
