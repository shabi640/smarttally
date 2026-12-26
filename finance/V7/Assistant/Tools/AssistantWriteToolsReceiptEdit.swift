//
//  AssistantWriteToolsReceiptEdit.swift
//  finance · v7 AI 接口批 · propose_receipt_edit：改或删一张小票（单元 C1；规格 §5.4 `propose_receipt_edit`、§6）
//
//  指认对象三选一（规格 §5.1）：`id` / `ref: last | on_screen`（B2 的 `AssistantTargets.receipt`）/ `match`（一组筛选条件，
//  必须恰好命中一张，否则 `ambiguous` + ≤ 3 个候选）。`match` 的查询是 B2 的 `AssistantFilter.parse` + `AssistantReceiptQuery.run`，
//  合流前那两个还是占位 —— 工具里留了可注入的 `matcher`，单测用自己的最小替身（契约 §1.2 的「先按签名写」）。
//
//  写入只走带校验的函数（契约 §2.12 的表）：`ReceiptWriter.editAmount / editTime / editNote / editShop / delete`、
//  `StickerEngine.set / remove / setTaxNote / updateWarranty`。⛔ 不走 `keeperApply`。
//  · 登记时拍下这张小票的整行（`TransactionSnapshot`）；按「好」时先比一遍，变了 / 不在了 ⇒ `failed`，一个字节都不写（规格 §6.3）。
//  · 一次改了几样 = 几条回执（每个写入函数各记一条，同手动界面）；中途哪一步失败，前面已经记下的按倒序撤回去，整趟不留半截。
//  · `ReceiptWriter` 那几个函数把回执记成「我做的」；这里落完再把操作者改成掌柜、小字补「掌柜 ·「你那句话」」（同 `KeeperEngine.annotate`）。
//  · FX-B（复审 R1）：钱庄的行一律回 `unsupported` 并指路（R1-2）；换店的目标店按「好」时已关 / 已删 ⇒ `failed`（R1-10）；
//    一次改几样的结果带全部回执 id，回执卡「撤销」一起撤（R1-3）。
//  · 第四轮 W11（RULINGS H3-92、H5-108）：钱庄放开三档 —— 进账、单条还款、金库存取（`AssistantWriteToolsReceiptEditBank.swift`）；
//    欠条本身、报销、1.0 的储值卡充值照旧 `unsupported`。R1-2 那个洞（这里的写入不懂欠条的规矩）由 `ReceiptWriter` 碰到这两档时
//    转给 `IOUEngine+RowEdit` / `VaultEngine+RowEdit` 补上，14 页和这里同一个函数。
//  · 第三轮 S5（RULINGS F9-64）：别人付的那种（`IOUEngine.owedShare` 认）改金额 = 店里那张和欠条一起改成同一个数（写入在
//    `ReceiptWriter.editAmount` → `IOUEngine.changeMine`）；卡上紧跟金额那一行多印欠条怎么变、不再印「欠条不重算」的橙线；
//    比已还的小 / 欠条已经结清 / 写了一共、比一共大 ⇒ `invalid`，不摆卡。入参一个字没改。
//

import Foundation
import SwiftData

/// `match` → 命中的小票（全部，已排序）。默认 = B2 的筛选与查询；单测换成替身。
typealias AssistantReceiptMatcher = @MainActor (_ match: AssistantJSON, _ ctx: AssistantToolContext) -> Result<[Transaction], AssistantToolError>

@MainActor
struct ProposeReceiptEditTool: AssistantTool {
    let name = AssistantToolName.proposeReceiptEdit
    var matcher: AssistantReceiptMatcher

    init(matcher: AssistantReceiptMatcher? = nil) {
        self.matcher = matcher ?? ProposeReceiptEditTool.standardMatcher
    }

    /// B2 的那一套：`AssistantFilter.parse`（含 `handle`、店名解析、日期校验）→ `AssistantReceiptQuery.run`。
    static let standardMatcher: AssistantReceiptMatcher = { match, ctx in
        switch AssistantFilter.parse(match, ctx: ctx) {
        case .failure(let error):
            return .failure(error)
        case .success(let filter):
            guard !filter.isEmpty else { return .failure(AssistantToolError(.invalid, AssistantWriteToolsReceiptCopy.matchEmpty(ctx.lang))) }
            return .success(AssistantReceiptQuery.run(filter, ctx: ctx).rows)
        }
    }

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let plan: AssistantReceiptEditPlan
        let dryRun: Bool
        do {
            guard input.objectValue != nil else { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.notObject(ctx.lang)) }
            dryRun = try AssistantReceiptInput.bool(input, "dry_run", lang: ctx.lang) ?? false
            let tx = try AssistantReceiptEditPlan.target(input, ctx: ctx, matcher: matcher)
            plan = try AssistantReceiptEditPlan.make(input, tx: tx, ctx: ctx)
        } catch let error as AssistantToolError {
            return .failed(error)
        } catch {
            return .failed(AssistantToolError(.invalid, AssistantPreviewCopy.notWritten(ctx.lang)))
        }
        if dryRun { return .ok(plan.dryRunJSON()) }

        let previews = ctx.services.previews
        let context = ctx.modelContext
        let lang = ctx.lang
        let utterance = ctx.utterance
        let fallbackNow = ctx.now
        let id = previews.register(tool: name, surface: .chat, target: ["receipt": .string(AssistantShortID.short(plan.receiptID))],
                                   changed: plan.changedJSON, now: ctx.now, turn: ctx.turn, lang: lang) { [weak previews] _ in
            try plan.apply(context: context, now: previews?.applyingAt ?? fallbackNow, lang: lang, utterance: utterance)
        }
        let card = KeeperConfirmCardModel(previewID: id, number: AssistantPreviewStore.number(id), title: plan.title,
                                          said: AssistantWriteToolsReceiptCopy.said(utterance, lang), rows: plan.rows,
                                          lines: plan.lines, warn: plan.warn, tone: plan.delete ? .destructive : .normal,
                                          okTitle: plan.delete ? KeeperChatCopy.okDelete(lang) : KeeperChatCopy.ok(lang),
                                          okIcon: plan.delete ? "x" : "check")
        previews.attach(id, confirm: card)
        ctx.turn?.add(.confirm(card))
        let outcome = await previews.wait(id)
        return .ok(outcome.json(previewID: id))
    }
}

/// 一次合法的「改 / 删这一张」：要做什么、卡上印什么、按了「好」怎么写。
@MainActor
struct AssistantReceiptEditPlan {
    let receiptID: UUID
    /// 登记时这一行的样子（按「好」时比对：变了就不写）。
    let snapshot: TransactionSnapshot
    let merchant: String
    let delete: Bool
    var amount: Double?
    var date: Date?
    /// `.some(nil)` = 清空。
    var note: String??
    var shop: TransactionCategory?
    /// 换去的那家店的 id（按「好」时按 id 重新取，店被删了也不去碰旧对象；R1-10）。
    var shopID: UUID?
    var rememberShop = false
    var addStickers: [Sticker] = []
    var removeStickers: [Sticker] = []
    var warrantyUntil: Date?
    var taxNote: String??
    /// 删 AA 小票时一起删 / 留着的欠条（X1；登记时拍下，按「好」时再算一遍，变了就不写）。
    var debts = SplitDebtCascade()
    /// 别人付的那种改金额（第三轮 S5 · RULINGS F9-64：欠条跟着改成同一个数）：登记时那张欠条的样子和已经还了多少。
    /// 按「好」时再比一遍 —— 摆着的时候有人还了一笔 / 换了付钱的人，卡上印的欠条那几行就不对了，不写。
    var owedDebt: (snapshot: TransactionSnapshot, repaid: Double)?
    /// W11：钱庄这三档的连带（欠条还剩、目标进度）；登记时算好、印在卡上，按「好」时重算比对。
    var bank = AssistantReceiptBankEffects()
    // 卡上的字
    var title = ""
    var rows: [STReceiptRowModel] = []
    var lines: [KeeperCardLine] = []
    var warn: String?
    /// 返回给模型的 `changed`：{字段: [旧, 新]}，只列真的变了的。
    var changed: [String: AssistantJSON] = [:]
    var kinds: [AssistantWriteToolsReceiptCopy.EditKind] = []

    var changedJSON: AssistantJSON { delete ? ["delete": true] : .object(changed) }

    // MARK: 指认对象

    static func target(_ input: AssistantJSON, ctx: AssistantToolContext, matcher: AssistantReceiptMatcher) throws -> Transaction {
        let lang = ctx.lang
        let given = ["id", "ref", "match"].filter { input[$0] != nil }
        guard !given.isEmpty else { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.noTarget(lang)) }
        guard given.count == 1 else { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.tooManyTargets(lang)) }
        if input["id"] != nil, input["id"]?.stringValue == nil {
            throw AssistantReceiptInput.invalid(L("id 要是一段字。", "id must be a string.", lang))
        }
        if let found = AssistantTargets.receipt(input, ctx: ctx) {
            switch found {
            case .success(let tx): return tx
            case .failure(let error): throw error
            }
        }
        guard let match = input["match"], let fields = match.objectValue, !fields.isEmpty else {
            throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.matchEmpty(lang))
        }
        switch matcher(match, ctx) {
        case .failure(let error):
            throw error
        case .success(let rows):
            switch rows.count {
            case 0: throw AssistantToolError(.notFound, AssistantWriteToolsReceiptCopy.matchNone(lang))
            case 1: return rows[0]
            default:
                throw AssistantToolError(.ambiguous, AssistantWriteToolsReceiptCopy.matchMany(rows.count, lang),
                                         candidates: AssistantRow.json(Array(rows.prefix(AssistantLimits.maxCandidates)), lang: lang))
            }
        }
    }

    // MARK: 校验 + 拼卡

    static func make(_ input: AssistantJSON, tx: Transaction, ctx: AssistantToolContext) throws -> AssistantReceiptEditPlan {
        let lang = ctx.lang
        // 钱庄的行（欠条、还款、报销、金库、进账）一律不在这里改删（FX-B · R1-2）：这里的写入是店里小票那一档（`ReceiptWriter`），
        // 不懂欠条的规矩（删欠条要连带还款行、结清了不能改、不能低于已还……那些在 `IOUEngine` / 各自的柜台里）。
        // 回 `unsupported` 并指路；⛔ 不摆卡、不写，`dry_run` 同样拒。店里的小票（含固定账单打的）照旧。
        // W11：进账、单条还款、金库存取三档放开（照 14 页能办的办）；欠条本身、报销、储值卡充值照旧拒。
        let isBank = !ReceiptRules.isShopReceipt(tx)
        guard !isBank || isEditableBankRow(tx) else { throw bankRowRefusal(tx, lang: lang) }
        let merchant = tx.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDelete = try AssistantReceiptInput.bool(input, "delete", lang: lang) ?? false
        let subject = isBank ? AssistantWriteToolsReceiptCopy.bankSubject(tx, goalName: goalName(tx, context: ctx.modelContext), lang)
                             : (merchant.isEmpty ? ShopNaming.displayName(canonical: tx.category, lang: lang) : merchant)
        var plan = AssistantReceiptEditPlan(receiptID: tx.id, snapshot: TransactionSnapshot(tx), merchant: subject, delete: isDelete)
        if isDelete {
            if isBank { plan.bank = try bankEffects(tx, amount: nil, date: nil, delete: true, context: ctx.modelContext, lang: lang) }
            plan.buildDelete(tx, ctx: ctx)
            return plan
        }

        // set
        var set = AssistantJSON.object([:])
        if let value = input["set"] {
            guard value.objectValue != nil else { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.notObject(lang)) }
            set = value
        }
        if set["currency"] != nil || input["currency"] != nil {
            throw AssistantToolError(.unsupported, AssistantWriteToolsReceiptCopy.currencyUnsupported(lang))
        }
        let code = tx.currencyCode
        if set["amount"] != nil {
            // 按这张小票的币种取整，取整后是 0 的拒（W3 · 清单 D2：原来 0.004 摆出「£6.70 → £0.00」）。
            let amount = try AssistantReceiptInput.amount(set["amount"], currency: code, lang: lang)
            if MoneyRounding.toMinorUnits(amount, code: code).rounded() != MoneyRounding.toMinorUnits(abs(tx.amount), code: code).rounded() {
                plan.amount = amount
            }
        }
        // S5 · F9-64：别人付的那种（店里我的那份 + 一张我欠付钱那人的欠条），欠条跟着改成同一个数。改不了的（比已还的小 /
        // 欠条已经结清 / 写了一共、比一共大）这里就拒、不摆卡（`dry_run` 同样拒）；判据是 `IOUEngine.mineChangeRefusal`，同小票页。
        if let amount = plan.amount, let share = IOUEngine.owedShare(of: tx, context: ctx.modelContext) {
            if let refusal = IOUEngine.mineChangeRefusal(share, to: amount) {
                throw AssistantToolError(.invalid, AssistantWriteToolsReceiptCopy.owedRefusal(refusal, amount: amount, currency: share.currency, lang))
            }
            plan.owedDebt = (TransactionSnapshot(share.debt), share.repaid)
        }
        if let moment = try AssistantReceiptInput.moment(day: try AssistantReceiptInput.string(set, "date", lang: lang),
                                                         time: try AssistantReceiptInput.string(set, "time", lang: lang),
                                                         base: tx.date, now: ctx.now, lang: lang),
           abs(moment.timeIntervalSince(tx.date)) >= 60 {
            plan.date = moment
        }
        if let text = try AssistantReceiptInput.string(set, "note", max: 80, lang: lang) {
            let clean = TransactionManager.normalizedNote(text)
            if clean != TransactionManager.normalizedNote(tx.note) { plan.note = .some(clean) }
        }
        if let name = try AssistantReceiptInput.string(set, "shop", lang: lang), !name.isEmpty {
            guard ReceiptRules.isShopReceipt(tx) else { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.shopForBank(lang)) }
            let shop = try AssistantReceiptInput.shop(name, ctx: ctx)
            if !ReceiptRules.sameShop(tx.category, shop.name) {
                plan.shop = shop
                plan.shopID = shop.id
            }
        }
        plan.rememberShop = try AssistantReceiptInput.bool(input, "remember_shop", lang: lang) ?? false

        // 贴纸
        let all = Set(Sticker.allCases)
        let adds = try AssistantReceiptInput.stickers(input, "add_tags", allowed: all, lang: lang)
        let removes = try AssistantReceiptInput.stickers(input, "remove_tags", allowed: all, lang: lang)
        if let both = adds.first(where: removes.contains) {
            throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.tagBothWays(both.label(lang: lang), lang))
        }
        for sticker in removes where StickerEngine.has(sticker, tx) || (sticker == .warranty && tx.warrantyUntil != nil) {
            if sticker == .claim, tx.settledAt != nil { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.claimSettled(lang)) }
            plan.removeStickers.append(sticker)
        }
        for sticker in adds where !StickerEngine.has(sticker, tx) {
            do {
                try StickerEngine.checkCanSet(sticker, tx)
            } catch let refusal as StickerEngine.Refusal {
                throw AssistantReceiptInput.invalid(AssistantPreviewCopy.stickerRefusal(refusal, lang))
            }
            plan.addStickers.append(sticker)
        }
        if plan.addStickers.contains(.claim), plan.addStickers.contains(.refund) || StickerEngine.has(.refund, tx) {
            throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.claimRefundConflict(lang))
        }

        // 保修
        let bought = plan.date ?? tx.date
        if input["warranty_until"] != nil, input["warranty_years"] != nil {
            throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.warrantyBoth(lang))
        }
        var until: Date?
        if let text = try AssistantReceiptInput.string(input, "warranty_until", lang: lang) {
            until = try AssistantReceiptInput.day(text, lang: lang)
        } else if let value = input["warranty_years"] {
            guard let years = value.intValue, (1...10).contains(years) else {
                throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.warrantyYears(lang))
            }
            until = StickerEngine.until(boughtOn: bought, years: years)
        } else if plan.addStickers.contains(.warranty) {
            until = StickerEngine.defaultWarrantyUntil(boughtOn: bought)      // 保修默认 1 年（RULINGS B）
        }
        if let until {
            guard until >= StreetClock.startOfDay(bought) else {
                throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.warrantyBeforePurchase(lang))
            }
            guard !plan.removeStickers.contains(.warranty) else {
                throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.warrantyRemoveConflict(lang))
            }
            let same = tx.warrantyUntil.map { StreetClock.dayKey($0) == StreetClock.dayKey(until) } ?? false
            if !same { plan.warrantyUntil = until }
            plan.addStickers.removeAll { $0 == .warranty }      // 保修那一下单独走（新贴 = `set(.warranty)`，改日子 = `updateWarranty`）
        }

        // 报税备注
        if let text = try AssistantReceiptInput.string(input, "tax_note", max: 80, lang: lang) {
            let hasTax = StickerEngine.has(.tax, tx) && !plan.removeStickers.contains(.tax)
            guard hasTax || plan.addStickers.contains(.tax) else {
                throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.taxNoteNeedsTax(lang))
            }
            let clean = TransactionManager.normalizedNote(text)
            if clean != tx.taxNote { plan.taxNote = .some(clean) }
        }

        guard plan.amount != nil || plan.date != nil || plan.note != nil || plan.shop != nil || !plan.addStickers.isEmpty
                || !plan.removeStickers.isEmpty || plan.warrantyUntil != nil || plan.taxNote != nil else {
            throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.nothingChanged(lang))
        }
        // W11：还款 / 存取改金额、改日子先过欠条 / 目标那一头的规矩（比欠的多、目标变负 ⇒ invalid，不摆卡）。
        if isBank { plan.bank = try bankEffects(tx, amount: plan.amount, date: plan.date, delete: false, context: ctx.modelContext, lang: lang) }
        plan.buildEdit(tx, ctx: ctx)
        return plan
    }

    /// 删：印出是哪一张 + 四行后果（稿图 75：店本月、账本那格、章、电力）+ AA 的欠条点名（X1，同 47 屏那两行）。
    private mutating func buildDelete(_ tx: Transaction, ctx: AssistantToolContext) {
        let lang = ctx.lang
        let cur = tx.currencyCode
        let isBank = !ReceiptRules.isShopReceipt(tx)
        title = isBank ? AssistantWriteToolsReceiptCopy.bankDeleteTitle(tx, lang) : AssistantWriteToolsReceiptCopy.deleteTitle(lang)
        rows = [isBank ? AssistantReceiptEditPlan.bankRow(tx, now: ctx.now, context: ctx.modelContext, lang: lang)
                       : AssistantReceiptInput.row(tx, now: ctx.now, lang: lang)]
        if isBank {
            lines += AssistantReceiptEditPlan.bankDeleteLines(tx, effects: bank, ctx: ctx)
            warn = AssistantReceiptEditPlan.bankWarn(tx, effects: bank, delete: true, amountChanged: false, context: ctx.modelContext, lang: lang)
        }
        if ReceiptRules.isShopReceipt(tx) {
            if AssistantReceiptEditPlan.inCurrentPeriod(tx.date, now: ctx.now) {
                let month = KeeperFacts.shopMonth(shopName: tx.category, currency: cur, now: ctx.now, context: ctx.modelContext)
                lines.append(KeeperCardLine(AssistantWriteToolsReceiptCopy.shopMonthLabel(tx.category, lang),
                                            AssistantWriteToolsReceiptCopy.totalVisits(STMoney.exact(month.total, cur),
                                                                                      STMoney.exact(month.total - tx.amount, cur),
                                                                                      visits: max(0, month.visits - (tx.amount > 0 ? 1 : 0)), lang)))
            }
            let day = AssistantReceiptEditPlan.dayTotal(tx.date, currency: cur, context: ctx.modelContext)
            lines.append(KeeperCardLine(AssistantWriteToolsReceiptCopy.ledgerLabel(lang),
                                        AssistantWriteToolsReceiptCopy.cellChange(STDates.md(tx.date), STMoney.exact(day, cur),
                                                                                 STMoney.exact(day - tx.amount, cur), lang)))
        }
        let stamps = StampEngine.awards(sourceID: tx.id, kinds: AwardKind.stampKinds, context: ctx.modelContext)
            .filter { $0.revokedAt == nil }.count
        let hadNote = !(tx.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        lines.append(KeeperCardLine(AssistantWriteToolsReceiptCopy.stampsLabel(lang),
                                    AssistantWriteToolsReceiptCopy.stampsBack(stamps, hadNote: hadNote, lang)))
        if AssistantReceiptEditPlan.countsInPower(tx, now: ctx.now), let power = KeeperFacts.power(now: ctx.now, context: ctx.modelContext) {
            lines.append(KeeperCardLine(AssistantWriteToolsReceiptCopy.powerLabel(lang),
                                        AssistantWriteToolsReceiptCopy.powerBack(STMoney.exact(tx.amount, cur),
                                                                                left: STMoney.exact(power.left + tx.amount, cur), lang)))
        }
        // AA：没还过钱的欠条一起删（点名谁、各多少钱），还过的留着（X1；用户 2026-10-01「支出没了欠账不能留」）。
        debts = IOUEngine.deleteCascade(of: tx.id, context: ctx.modelContext)
        lines += debts.lines(lang: lang).map { KeeperCardLine($0.k, $0.v) }
        changed = [:]
    }

    /// 改：每样一组后果行（稿图 74：金额 → 店本月 → 这家店额度 → 电力 → 章），标题按改了几样。
    private mutating func buildEdit(_ tx: Transaction, ctx: AssistantToolContext) {
        let lang = ctx.lang
        let cur = tx.currencyCode
        typealias C = AssistantWriteToolsReceiptCopy
        if let amount {
            kinds.append(.amount)
            let old = abs(tx.amount)
            let sign: Double = tx.amount < 0 ? -1 : 1
            let delta = sign * (amount - old)
            let plus = !ReceiptRules.isShopReceipt(tx) && tx.amount < 0 ? "+" : ""   // W11：钱进来的那几档带 +（照 42 / 20 那一行）
            let to = plus + STMoney.exact(amount, cur)
            lines.append(KeeperCardLine(C.amountLabel(lang), "\(plus)\(STMoney.exact(old, cur)) → \(to)", emphasis: to))
            if !ReceiptRules.isShopReceipt(tx) {
                lines += AssistantReceiptEditPlan.bankAmountLines(tx, effects: bank, newAmount: amount, ctx: ctx)
            }
            // S5 · F9-64：别人付的那种，欠条跟着改成同一个数 —— 紧跟着金额那一行照实印出来（还过一部分的再说还剩怎么变）。
            let owed = IOUEngine.owedShare(of: tx, context: ctx.modelContext)
            if let owed { lines += AssistantReceiptEditPlan.owedLines(owed, to: amount, lang: lang) }
            if ReceiptRules.isShopReceipt(tx), AssistantReceiptEditPlan.inCurrentPeriod(tx.date, now: ctx.now) {
                let month = KeeperFacts.shopMonth(shopName: tx.category, currency: cur, now: ctx.now, context: ctx.modelContext)
                lines.append(KeeperCardLine(C.shopMonthLabel(tx.category, lang),
                                            "\(STMoney.exact(month.total, cur)) → \(STMoney.exact(month.total + delta, cur))"))
                if let left = month.left, cur.uppercased() == StreetSettings.homeCurrency.uppercased() {
                    lines.append(KeeperCardLine(C.limitLabel(lang), C.leftChange(STMoney.exact(left, cur), STMoney.exact(left - delta, cur), lang)))
                }
            }
            if AssistantReceiptEditPlan.countsInPower(tx, now: ctx.now), let power = KeeperFacts.power(now: ctx.now, context: ctx.modelContext) {
                lines.append(KeeperCardLine(C.powerLabel(lang), C.leftChange(STMoney.exact(power.left, cur), STMoney.exact(power.left - delta, cur), lang)))
            }
            lines.append(KeeperCardLine(C.stampsLabel(lang), C.unchanged(lang)))
            changed["amount"] = [.number(old), .number(amount)]
            // 我付的 AA：欠条不重算，照旧印那条橙线；别人付的那种欠条跟着改了，不印（S5）。
            if owed == nil, tx.isAA || !IOUEngine.splitDebts(of: tx.id, context: ctx.modelContext).isEmpty { warn = C.aaAmountWarn(lang) }
        }
        if let date {
            kinds.append(.time)
            let from = "\(STDates.md(tx.date)) \(STDates.hm(tx.date))"
            let to = "\(STDates.md(date)) \(STDates.hm(date))"
            lines.append(KeeperCardLine(C.timeLabel(lang), "\(from) → \(to)", emphasis: to))
            if StreetClock.dayKey(date) != StreetClock.dayKey(tx.date) {
                lines.append(KeeperCardLine(C.ledgerLabel(lang), C.cellMove(STDates.md(tx.date), STDates.md(date), lang)))
                changed["date"] = [.string(StreetClock.dayKey(tx.date)), .string(StreetClock.dayKey(date))]
            }
            if STDates.hm(date) != STDates.hm(tx.date) { changed["time"] = [.string(STDates.hm(tx.date)), .string(STDates.hm(date))] }
        }
        if let note {
            kinds.append(.note)
            let old = TransactionManager.normalizedNote(tx.note)
            let to = note.map { C.quoted($0, lang) } ?? C.emptyNote(lang)
            lines.append(KeeperCardLine(C.noteLabel(lang), "\(old.map { C.quoted($0, lang) } ?? C.emptyNote(lang)) → \(to)", emphasis: to))
            changed["note"] = [old.map(AssistantJSON.string) ?? .null, note.map(AssistantJSON.string) ?? .null]
        }
        if let shop {
            kinds.append(.shop)
            let from = ShopNaming.displayName(canonical: tx.category, lang: lang)
            let to = ShopNaming.displayName(shop, lang: lang)
            lines.append(KeeperCardLine(C.shopLabel(lang), "\(from) → \(to)", emphasis: to))
            let hasMerchant = !TransactionManager.normalizeMerchant(tx.merchant).isEmpty
            lines.append(KeeperCardLine(C.ruleLabel(lang), rememberShop && hasMerchant
                                        ? C.ruleRemember(merchant: merchant, shop: ReceiptCopy.shopLabel(shop, lang: lang), lang)
                                        : C.ruleNotRemembered(lang)))
            changed["shop"] = [.string(from), .string(to)]
        }
        if !addStickers.isEmpty || !removeStickers.isEmpty {
            kinds.append(.stickers)
            let parts = [addStickers.isEmpty ? nil : C.stickerAdd(addStickers.map { $0.label(lang: lang) }, lang),
                         removeStickers.isEmpty ? nil : C.stickerRemove(removeStickers.map { $0.label(lang: lang) }, lang)].compactMap { $0 }
            lines.append(KeeperCardLine(C.stickersLabel(lang), parts.joined(separator: " · ")))
            if addStickers.contains(.claim) { warn = warn ?? C.claimWarn(lang) }
            if !addStickers.isEmpty { changed["add_tags"] = .array(addStickers.map { .string($0.rawValue) }) }
            if !removeStickers.isEmpty { changed["remove_tags"] = .array(removeStickers.map { .string($0.rawValue) }) }
        }
        if let warrantyUntil {
            kinds.append(.warranty)
            lines.append(KeeperCardLine(C.warrantyLabel(lang), C.warrantyUntil(StickerEngine.dotDate(warrantyUntil), lang)))
            changed["warranty_until"] = [tx.warrantyUntil.map { .string(StreetClock.dayKey($0)) } ?? .null,
                                         .string(StreetClock.dayKey(warrantyUntil))]
        }
        if let taxNote {
            kinds.append(.taxNote)
            lines.append(KeeperCardLine(C.taxNoteLabel(lang), taxNote.map { C.quoted($0, lang) } ?? C.emptyNote(lang)))
            changed["tax_note"] = [tx.taxNote.map(AssistantJSON.string) ?? .null, taxNote.map(AssistantJSON.string) ?? .null]
        }
        if kinds == [.stickers] { lines.append(KeeperCardLine(C.stickersLabel(lang), C.stampsStay(lang))) }
        title = C.editTitle(kinds, merchant: merchant, lang)
        if !ReceiptRules.isShopReceipt(tx) {
            // W11：几样一起改叫「改进账 / 改还款 / 改存取 · …」；改日子把还款换了一张欠条分的，也照实印欠条那几行。
            if kinds.count > 1 { title = C.bankEditTitle(tx, subject: merchant, lang) }
            if amount == nil, date != nil {
                lines += bank.repayment.prefix(3).map { KeeperCardLine(C.iouLabel(lang), C.iouLine($0, lang)) }
            }
            warn = AssistantReceiptEditPlan.bankWarn(tx, effects: bank, delete: false, amountChanged: amount != nil,
                                                     context: ctx.modelContext, lang: lang) ?? warn
        }
    }

    // MARK: dry_run

    func dryRunJSON() -> AssistantJSON {
        let effects = lines.prefix(4).map { AssistantJSON.string($0.label.isEmpty ? $0.value : "\($0.label) · \($0.value)") }
        return .compact([("dry_run", true),
                         ("changed", delete ? nil : .object(changed)),
                         ("deleted", delete ? true : nil),
                         ("debts_deleted", delete && !debts.isEmpty ? .number(Double(debts.removed.count)) : nil),
                         ("debts_kept", delete && !debts.isEmpty ? .number(Double(debts.kept.count)) : nil),
                         ("effects", .array(Array(effects))),
                         ("warn", warn.map(AssistantJSON.string))])
    }

    // MARK: 按了「好」

    /// 先比对（变了 / 不在了 ⇒ 抛，一个字节不写）→ 逐样写 → 回执改成掌柜做的 → 结果。
    func apply(context: ModelContext, now: Date, lang: String, utterance: String) throws -> AssistantPreviewOutcome {
        guard let tx = ReceiptRules.transaction(receiptID, context: context) else {
            throw AssistantPreviewFailure(AssistantPreviewCopy.receiptGone(lang), changedAfterPreview: true)
        }
        guard TransactionSnapshot(tx) == snapshot else {
            throw AssistantPreviewFailure(AssistantPreviewCopy.changedAfterPreview(lang), changedAfterPreview: true)
        }
        // 卡上点了名的欠条也要还是那个样子（摆着的时候有人还了一笔 ⇒ 卡上的「一起删」已经不对了，不硬删）。
        if delete, IOUEngine.deleteCascade(of: tx.id, context: context) != debts {
            throw AssistantPreviewFailure(AssistantPreviewCopy.changedAfterPreview(lang), changedAfterPreview: true)
        }
        // W11：钱庄三档卡上印的欠条 / 目标那几行要还对（摆着的时候欠条又还了一笔、目标被存取过 ⇒ 不写）；规矩被打破的同样不写。
        if !ReceiptRules.isShopReceipt(tx) {
            let fresh = try? AssistantReceiptEditPlan.bankEffects(tx, amount: amount, date: date, delete: delete, context: context, lang: lang)
            guard fresh == bank else { throw AssistantPreviewFailure(AssistantPreviewCopy.changedAfterPreview(lang), changedAfterPreview: true) }
        }
        // 别人付的那种改金额（S5）：卡上印的欠条那几行要还对 —— 欠条换了人 / 改了 / 摆着的时候还了一笔，就不写。
        if let owedDebt {
            guard let share = IOUEngine.owedShare(of: tx, context: context), TransactionSnapshot(share.debt) == owedDebt.snapshot,
                  BankKit.minor(share.repaid, share.currency) == BankKit.minor(owedDebt.repaid, share.currency) else {
                throw AssistantPreviewFailure(AssistantPreviewCopy.changedAfterPreview(lang), changedAfterPreview: true)
            }
        }
        // 换店：目标店摆着的时候被删了 / 关了 ⇒ 不搬（FX-B · R1-10；同草稿卡付款前「店还开着」那一下复核）。
        if let shopID {
            guard let current = ShopsEngine.shop(id: shopID, context: context) else {
                throw AssistantPreviewFailure(AssistantPreviewCopy.shopGone(lang), changedAfterPreview: true)
            }
            guard !current.isClosed else {
                throw AssistantPreviewFailure(AssistantPreviewCopy.shopClosed(ReceiptCopy.shopLabel(current, lang: lang), lang),
                                              changedAfterPreview: true)
            }
        }
        return delete ? try applyDelete(tx, context: context, now: now, lang: lang, utterance: utterance)
                      : try applyEdit(tx, context: context, now: now, lang: lang, utterance: utterance)
    }

    private func applyDelete(_ tx: Transaction, context: ModelContext, now: Date, lang: String, utterance: String) throws -> AssistantPreviewOutcome {
        let stamps = StampEngine.activeAwardIDs(sourceID: tx.id, context: context).count
        let back: Double? = AssistantReceiptEditPlan.countsInPower(tx, now: now) && KeeperFacts.power(now: now, context: context) != nil ? tx.amount : nil
        let code = tx.currencyCode
        let record = try ReceiptWriter.delete(tx, context: context)
        AssistantReceiptEditPlan.markKeeper([record], utterance: utterance, context: context)
        let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampDeleted(lang), title: L(zh: record.titleZh, en: record.titleEn, lang),
                                        sub: AssistantReceiptEditPlan.deletedSub(time: STDates.hm(now), stamps: stamps,
                                                                                 back: back.map { STMoney.exact($0, code) },
                                                                                 debts: debts.removed.count, lang))
        var fields: [String: AssistantJSON] = ["deleted": true, "record_id": .string(AssistantRecordRef.short(record.id))]
        if !debts.isEmpty {
            fields["debts_deleted"] = .number(Double(debts.removed.count))
            fields["debts_kept"] = .number(Double(debts.kept.count))
        }
        if let warn { fields["warn"] = .string(warn) }
        return AssistantPreviewOutcome(.applied, fields: fields, recordID: record.id, stub: stub)
    }

    private func applyEdit(_ tx: Transaction, context: ModelContext, now: Date, lang: String, utterance: String) throws -> AssistantPreviewOutcome {
        var records: [ChangeRecord] = []
        do {
            if let amount, let r = try ReceiptWriter.editAmount(tx, to: amount, context: context) { records.append(r) }
            if let date, let r = try ReceiptWriter.editTime(tx, to: date, context: context) { records.append(r) }
            if let note, let r = try ReceiptWriter.editNote(tx, to: note, context: context) { records.append(r) }
            if let shop { records += try ReceiptWriter.editShop(tx, to: shop, remember: rememberShop, context: context) }
            for sticker in removeStickers {
                records.append(try StickerEngine.remove(sticker, on: tx, actor: .keeper, context: context))
            }
            for sticker in addStickers {
                let note: String? = sticker == .tax ? (taxNote ?? nil) : nil
                records.append(try StickerEngine.set(sticker, on: tx, actor: .keeper, taxNote: note, context: context))
            }
            if let warrantyUntil {
                if tx.warrantyUntil == nil {
                    records.append(try StickerEngine.set(.warranty, on: tx, actor: .keeper, warrantyUntil: warrantyUntil, context: context))
                } else if let item = StickerEngine.warranty(forReceipt: tx.id, context: context) {
                    records.append(try StickerEngine.updateWarranty(item, until: .set(warrantyUntil), actor: .keeper, context: context))
                } else {
                    throw AssistantPreviewFailure(AssistantPreviewCopy.stickerRefusal(.notFound, lang))
                }
            }
            if let taxNote, !addStickers.contains(.tax) {
                records.append(try StickerEngine.setTaxNote(taxNote, on: tx, actor: .keeper, context: context))
            }
            AssistantReceiptEditPlan.markKeeper(records, utterance: utterance, context: context)
        } catch {
            // 中途失败：前面已经记下的倒序撤回去，整趟不留半截（撤回本身失败也照样报这一次的原因）。
            for record in records.reversed() where HistoryEngine.canUndo(record) {
                _ = try? HistoryEngine.undo(record, actor: .keeper, context: context)
            }
            throw error
        }
        guard let first = records.first else { throw AssistantPreviewFailure(AssistantWriteToolsReceiptCopy.nothingChanged(lang)) }
        var fields: [String: AssistantJSON] = ["changed": .object(changed), "record_id": .string(AssistantRecordRef.short(first.id))]
        if records.count > 1 { fields["record_ids"] = .array(records.map { .string(AssistantRecordRef.short($0.id)) }) }
        if let warn { fields["warn"] = .string(warn) }
        var sub = "\(STDates.hm(now)) · \(L("掌柜做的", "by the Keeper", lang))"
        if ReceiptRules.isShopReceipt(tx), AssistantReceiptEditPlan.inCurrentPeriod(tx.date, now: now) {
            let month = KeeperFacts.shopMonth(shopName: tx.category, currency: tx.currencyCode, now: now, context: context)
            sub += " · \(AssistantWriteToolsReceiptCopy.shopMonthLabel(tx.category, lang)) \(STMoney.exact(month.total, tx.currencyCode))"
        }
        let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampEdited(lang),
                                        title: records.count == 1 ? L(zh: first.titleZh, en: first.titleEn, lang) : title,
                                        sub: sub, receiptID: tx.id)
        // 回执卡的「撤销」撤这一次的每一条（R1-3）。
        return AssistantPreviewOutcome(.applied, fields: fields, recordID: first.id, recordIDs: records.map(\.id), stub: stub)
    }

    // MARK: 小工具

    /// 别人付的那种改金额，卡上多印的一两行（S5 · F9-64；句式照 121 的单子，金额写法同卡上别的行）：
    /// 「欠条 · 我欠小李 £24.00 → £23.00」；还过一部分的再一行「欠条还过 · 已经还过 £10.00 · 还剩 £14.00 → £13.00」/「… · 改完就还清了」。
    static func owedLines(_ share: OwedShare, to amount: Double, lang: String) -> [KeeperCardLine] {
        typealias C = AssistantWriteToolsReceiptCopy
        let c = share.currency
        let to = STMoney.exact(amount, c)
        var out = [KeeperCardLine(C.owedDebtLabel(lang), C.owedDebtChange(payer: share.payer, from: STMoney.exact(share.owed, c), to: to, lang),
                                  emphasis: to)]
        switch share.verdict(newMine: amount) {
        case .remaining(let before, let after):
            out.append(KeeperCardLine(C.owedRepaidLabel(lang), C.owedRepaidRemaining(repaid: STMoney.exact(share.repaid, c),
                                                                                     before: STMoney.exact(before, c),
                                                                                     after: STMoney.exact(after, c), lang)))
        case .settles:
            out.append(KeeperCardLine(C.owedRepaidLabel(lang), C.owedRepaidSettles(repaid: STMoney.exact(share.repaid, c), lang)))
        case .reopens(let after):
            out.append(KeeperCardLine(C.owedRepaidLabel(lang), C.owedRepaidReopens(repaid: STMoney.exact(share.repaid, c),
                                                                                   extra: STMoney.exact(after, c), lang)))
        case .unchanged, .free, .belowRepaid, .settled:
            break
        }
        return out
    }

    /// `ReceiptWriter` 的改 / 删把回执记成「我做的」：改成掌柜做的，小字没有的补「掌柜 ·「你那句话」」（52 屏；同 `KeeperEngine.annotate`）。
    static func markKeeper(_ records: [ChangeRecord], utterance: String, context: ModelContext) {
        var touched = false
        let detail = KeeperCopy.historyDetail(utterance: utterance)
        for record in records where record.actor != ChangeActor.keeper.rawValue || (record.detailZh == nil && record.detailEn == nil) {
            record.actor = ChangeActor.keeper.rawValue
            if record.detailZh == nil, record.detailEn == nil, !utterance.isEmpty {
                record.detailZh = detail.zh
                record.detailEn = detail.en
            }
            touched = true
        }
        if touched {
            try? context.save()
            StreetEvents.post(.historyChanged, context: context)
        }
    }

    /// 回执卡小字（稿图 76「14:06 · 章收回 2 个 · 电力退回 £4.60」；英文 "# · # stamps back · power +#"）。
    /// AA 连带删了欠条再接一段「欠条删 2 张」（X1；稿图 76 是普通小票，没有这一段）。
    static func deletedSub(time: String, stamps: Int, back: String?, debts: Int = 0, _ lang: String) -> String {
        var parts = [time]
        if stamps > 0 { parts.append(L("章收回 \(stamps) 个", stamps == 1 ? "1 stamp back" : "\(stamps) stamps back", lang)) }
        if let back { parts.append(L("电力退回 \(back)", "power +\(back)", lang)) }
        if debts > 0 { parts.append(L("欠条删 \(debts) 张", debts == 1 ? "1 IOU deleted" : "\(debts) IOUs deleted", lang)) }
        return parts.joined(separator: " · ")
    }

    /// 这一刻所在的结账期里（店本月、电力、额度都只看这一期，同 `KeeperFacts.shopMonth`：截到今天结束）。
    static func inCurrentPeriod(_ date: Date, now: Date) -> Bool {
        let period = KeeperFacts.period(containing: now)
        return date >= period.start && date < min(period.end, KeeperFacts.endOfToday(now))
    }

    /// 算不算进本期电力（口径同 `KeeperFacts.power`：店里的小票、不是固定账单打的、主币种、本期到今天）。
    static func countsInPower(_ tx: Transaction, now: Date) -> Bool {
        ReceiptRules.isShopReceipt(tx) && tx.source != ReceiptSource.bill
            && ReceiptRules.code(tx.currencyCode) == ReceiptRules.code(StreetSettings.homeCurrency)
            && inCurrentPeriod(tx.date, now: now)
    }

    /// 账本那一格（那一天、同币种、店里的小票）的合计。
    static func dayTotal(_ date: Date, currency: String, context: ModelContext) -> Double {
        let start = StreetClock.startOfDay(date)
        let end = StreetClock.calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let rows = ReceiptRules.receipts(from: start, to: end, context: context).filter {
            ReceiptRules.isShopReceipt($0) && ReceiptRules.code($0.currencyCode) == ReceiptRules.code(currency)
        }
        return ReceiptRules.sum(rows, currency: currency)
    }
}
