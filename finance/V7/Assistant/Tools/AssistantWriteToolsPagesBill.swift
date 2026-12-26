//
//  AssistantWriteToolsPagesBill.swift
//  finance · v7 AI 接口批 · propose_bill：固定账单的七种动作（单元 C3；规格 §5.4 `propose_bill`、§10 第 5 条，契约 §2.12）
//
//  | 动作 | 摆在哪 | 写入（用户按了才写） |
//  |---|---|---|
//  | add | 28 加一条，预填好（名字 / 金额 / 币种 / 几号 / 店 / 自动 / 电力 / 备注）| 页上「加上」→ `BillsEngine.add` |
//  | edit | 28 改一条：NAME / AMOUNT / NOTE 那张小弹层一进来就弹出、填好新值；几号 / 店 / 自动 / 电力 只开页（那几格本来就是点一下就写）| 页上「改好」等 → `BillsEngine.update` |
//  | skip | 50 到期弹层 | 页上「这月没有 · 跳过」→ `skipThisPeriod` |
//  | delete | 38 删除确认 | 页上「删除」→ `BillsEngine.delete`（删日程，已打的小票留着） |
//  | post / stop / resume | 聊天里的确认小票 | 按「好」→ `BillsEngine.post / stop / resume`（actor `.keeper`） |
//
//  `post`（§10 第 5 条）：⛔ 不走 `ShellKeeperActions.postDueBill`（那是掌柜老路的口子，fix10 之后只认今天到期的「先问我」账单、
//  找不到就抛）。这里自己先判：在跑、「先问我」、今天到了日子 = 平常的打这张；别的（还没到日子、自动打的那种）照样摆卡，
//  但卡上橙线写明「还没到日子 · 提前打了这一期就算打过了」，用户按了「好」才算明说要提前打，结果标 `early: true`（规格「不许做的」第 1 条）。
//  停着的账单不能打（先再开）。v7 只有每月一次：模型给了别的频率 → `unsupported`。
//  一次只改一样（`edit`）：28 改一条是逐格即写的（每张小弹层「改好」= 一条回执），一次改几样没有一个能一起确认的地方。
//

import Foundation
import SwiftData

@MainActor
struct ProposeBillTool: AssistantTool {
    let name = AssistantToolName.proposeBill
    static let actions = ["add", "edit", "stop", "resume", "delete", "post", "skip"]

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        typealias C = AssistantWriteToolsPagesCopy
        let lang = ctx.lang
        do {
            let action = try AssistantPagesInput.action(input, allowed: Self.actions, lang: lang)
            for key in ["frequency", "period", "every", "interval", "repeat"] where input[key] != nil {
                throw AssistantToolError(.unsupported, C.monthlyOnly(lang))
            }
            let dry = try AssistantPagesInput.dryRun(input, lang: lang)
            // 第四轮 W11（RULINGS H5-108 ① B）：add 带 income_source = 只设固定进账、这一笔先不记 —— 聊天里摆确认小票（28 只加得了支出）。
            if let source = try AssistantReceiptInput.string(input, "income_source", lang: lang), !source.isEmpty {
                guard action == "add" else { throw AssistantReceiptInput.invalid(AssistantFixedIncomeCopy.incomeSourceOnlyAdd(lang)) }
                let plan = try AssistantFixedIncome.addPlan(input, source: source, ctx: ctx)
                if dry { return AssistantPagesInput.dryRunResult(plan.lines) }
                return await plan.confirm.run(ctx)
            }
            if action == "add" { return try AssistantBillPlans.add(input, dry: dry, ctx: ctx) }
            let bill = try AssistantBillPlans.bill(input, ctx: ctx)
            switch action {
            case "edit": return try AssistantBillPlans.edit(bill, input, dry: dry, ctx: ctx)
            case "delete": return try AssistantBillPlans.delete(bill, dry: dry, ctx: ctx)
            case "skip": return try AssistantBillPlans.skip(bill, dry: dry, ctx: ctx)
            case "stop", "resume":
                guard let confirm = try AssistantBillPlans.toggle(bill, stop: action == "stop", dry: dry, ctx: ctx) else {
                    return AssistantPagesInput.dryRunResult(AssistantBillPlans.toggleLines(bill, stop: action == "stop", ctx: ctx))
                }
                return await confirm.run(ctx)
            default:   // post
                let plan = try AssistantBillPlans.post(bill, input, ctx: ctx)
                if dry { return AssistantPagesInput.dryRunResult(plan.lines, extra: [("early", plan.early ? true : nil)]) }
                return await plan.confirm.run(ctx)
            }
        } catch let error as AssistantToolError {
            return .failed(error)
        } catch {
            return .failed(AssistantToolError(.invalid, AssistantPreviewCopy.notWritten(lang)))
        }
    }
}

@MainActor
enum AssistantBillPlans {
    typealias C = AssistantWriteToolsPagesCopy

    // MARK: 对象

    /// `bill`（名字或 id，含停掉的、含固定进账）→ 那一条。
    /// 认法与读取那一路一致（B4 `get_bills` 的 resolve、B1 `AssistantPageTargets.bill`）：id = `AssistantShortID.matches`（≥ 8 位前缀 / 完整 UUID）；
    /// 名字 = 商户名，固定进账另认来源的中英文名（「工资」/ "Salary"）—— 读到的 id 和名字一定能拿来写。
    static func bill(_ input: AssistantJSON, ctx: AssistantToolContext) throws -> RecurringTemplate {
        let text = try AssistantPagesInput.required(input, "bill", lang: ctx.lang)
        let items = BillsEngine.all(context: ctx.modelContext).map { b -> AssistantNamedItem in
            var names = [b.merchant]
            if BillsEngine.isIncome(b) {
                let source = BillsModel.incomeSource(b)
                names += [source.displayName(lang: "zh-Hans"), source.displayName(lang: "en")]
            }
            return AssistantNamedItem(id: b.id, names: names, title: b.merchant)
        }
        switch AssistantNamedItem.pick(text, from: items, lang: ctx.lang) {
        case .failure(let error): throw error
        case .success(let item):
            guard let bill = BillsEngine.bill(id: item.id, context: ctx.modelContext) else {
                throw AssistantToolError(.notFound, AssistantPresentCopy.notFound(text, ctx.lang))
            }
            return bill
        }
    }

    /// 返回给模型的那一条：`{id, name, amount, cur, day, mode, next}`。
    static func json(_ bill: RecurringTemplate) -> AssistantJSON {
        ["id": .string(AssistantShortID.short(bill.id)), "name": .string(bill.merchant),
         "amount": .number(MoneyRounding.round(abs(bill.amount), to: bill.currency)), "cur": .string(bill.currency.uppercased()),
         "day": .number(Double(bill.anchorDay)), "mode": .string(bill.askFirst ? "ask" : "auto"),
         "next": .string(StreetClock.dayKey(bill.nextDueDate))]
    }

    static func money(_ bill: RecurringTemplate) -> String { STMoney.exact(abs(bill.amount), bill.currency.uppercased()) }

    /// 账单还是不是预览时那个样子（在不在、停没停、下一张、金额）；变了 ⇒ 不写。
    struct Snapshot: Equatable {
        let isActive: Bool, nextDue: Date, amount: Double, anchorDay: Int
        init(_ b: RecurringTemplate) { isActive = b.isActive; nextDue = b.nextDueDate; amount = b.amount; anchorDay = b.anchorDay }
    }

    static func current(_ id: UUID, matches snap: Snapshot, context: ModelContext, lang: String) throws -> RecurringTemplate {
        guard let bill = BillsEngine.bill(id: id, context: context), Snapshot(bill) == snap else {
            throw AssistantPreviewFailure(C.billChanged(lang), changedAfterPreview: true)
        }
        return bill
    }

    // MARK: add

    static func add(_ input: AssistantJSON, dry: Bool, ctx: AssistantToolContext) throws -> AssistantToolResult {
        let lang = ctx.lang
        let name = try AssistantPagesInput.required(input, "name", max: 40, lang: lang)
        let currency = try AssistantPagesInput.currency(input, lang: lang)
        let amount = try AssistantPagesInput.amount(input, currency: currency ?? StreetSettings.homeCurrency, lang: lang)
        let day = try AssistantPagesInput.monthDay(input, lang: lang)
        let shop = try AssistantReceiptInput.string(input, "shop", lang: lang).flatMap { $0.isEmpty ? nil : $0 }
            .map { try openShop($0, ctx: ctx) }
        let auto = try mode(input, lang: lang)
        let power = try AssistantReceiptInput.bool(input, "counts_in_power", lang: lang)
        let note = try AssistantReceiptInput.string(input, "note", max: 80, lang: lang)
        let code = currency ?? StreetSettings.homeCurrency
        var lines: [KeeperCardLine] = []
        if let amount { lines.append(KeeperCardLine(C.amountLabel(lang), STMoney.exact(amount, code))) }
        if let day {
            lines.append(KeeperCardLine(C.dayLabel(lang), C.monthlyOn(day, next: BillsEngine.dayText(BankKit.firstDue(day: day, after: ctx.now)), lang)))
        }
        lines.append(KeeperCardLine(C.powerLabel(lang), C.countsInPower(power ?? false, lang)))
        if dry { return AssistantPagesInput.dryRunResult(lines) }

        let title = C.newBillTitle(name, lang)
        let handoff = AssistantPageHandoff(
            tool: .proposeBill, target: ["action": "add"],
            changed: .compact([("name", .string(name)), ("amount", amount.map(AssistantJSON.number)), ("day", day.map { .number(Double($0)) })]),
            destination: .route(.bill(BillPage.newID), .keeper), title: title, tap: BillCopy.add(lang), place: C.placeBillPage(lang),
            prefilled: true, expectation: AssistantPreviewExpectation(kinds: [.addBill]),
            matches: { _, _ in true },
            prefill: {
                AssistantPagePrefill.put(.newBill(shopName: shop?.name))
                AssistantPrefill.bill = AssistantPrefill.Bill(name: name, amount: amount, currency: currency, day: day, shopID: shop?.id,
                                                              auto: auto, countsInPower: power, note: note)
            },
            report: { record, context, lang in
                guard let id = record.entityIDs.first, let bill = BillsEngine.bill(id: id, context: context) else {
                    return pageOutcome(record, bill: nil, edited: false, place: C.placeBillPage(lang), tap: BillCopy.add(lang), lang: lang)
                }
                let edited = ShopNaming.foldKey(bill.merchant) != ShopNaming.foldKey(name)
                    || amount.map { MoneyRounding.round($0, to: bill.currency) != MoneyRounding.round(abs(bill.amount), to: bill.currency) } ?? false
                    || day.map { $0 != bill.anchorDay } ?? false
                return pageOutcome(record, bill: bill, edited: edited, place: C.placeBillPage(lang), tap: BillCopy.add(lang), lang: lang)
            },
            requiresPageTake: true)   // 新建类：只认交接条被那一页取走之后的回执（FX-B · R1-5）
        return handoff.run(ctx)
    }

    /// `mode`：auto → true（自动打）、ask → false（先问我）；没给 nil。
    static func mode(_ input: AssistantJSON, lang: String) throws -> Bool? {
        guard let raw = try AssistantReceiptInput.string(input, "mode", lang: lang), !raw.isEmpty else { return nil }
        switch raw.lowercased() {
        case "auto": return true
        case "ask": return false
        default: throw AssistantReceiptInput.invalid(C.badMode(raw, lang))
        }
    }

    /// 账单的店：街上开着的一家。
    static func openShop(_ name: String, ctx: AssistantToolContext) throws -> TransactionCategory {
        let shop = try AssistantPagesInput.shop(name, ctx: ctx)
        guard !shop.isClosed else { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.shopClosed(ReceiptCopy.shopLabel(shop, lang: ctx.lang), ctx.lang)) }
        return shop
    }

    // MARK: edit

    static func edit(_ bill: RecurringTemplate, _ input: AssistantJSON, dry: Bool, ctx: AssistantToolContext) throws -> AssistantToolResult {
        let lang = ctx.lang
        if input["currency"] != nil { throw AssistantReceiptInput.invalid(C.currencyOnlyOnAdd(lang)) }
        let income = BillsEngine.isIncome(bill)
        let code = bill.currency.uppercased()
        var changes: [(key: String, line: KeeperCardLine, edit: AssistantPagePrefill.BillEdit?, tap: String, value: AssistantJSON)] = []
        if let name = try AssistantReceiptInput.string(input, "name", max: 40, lang: lang), !name.isEmpty {
            guard ShopNaming.foldKey(name) != ShopNaming.foldKey(bill.merchant) else { throw AssistantReceiptInput.invalid(C.alreadySo(lang)) }
            changes.append(("name", KeeperCardLine(C.nameLabel(lang), "\(bill.merchant) → \(name)", emphasis: name),
                            AssistantPagePrefill.BillEdit(sheet: .name, name: name), BillCopy.done(lang), .string(name)))
        }
        if let amount = try AssistantPagesInput.amount(input, currency: code, lang: lang) {
            guard MoneyRounding.round(amount, to: code) != MoneyRounding.round(abs(bill.amount), to: code) else {
                throw AssistantReceiptInput.invalid(C.alreadySo(lang))
            }
            let to = STMoney.exact(amount, code)
            changes.append(("amount", KeeperCardLine(C.amountLabel(lang), "\(money(bill)) → \(to) · \(C.futureOnly(lang))", emphasis: to),
                            AssistantPagePrefill.BillEdit(sheet: .amount, amount: amount),
                            BillCopy.amountConfirm(STMoney.compact(amount, code), lang: lang), .number(amount)))
        }
        if let note = try AssistantReceiptInput.string(input, "note", max: 80, lang: lang) {
            guard TransactionManager.normalizedNote(note) != TransactionManager.normalizedNote(bill.note) else {
                throw AssistantReceiptInput.invalid(C.alreadySo(lang))
            }
            changes.append(("note", KeeperCardLine(C.noteLabel(lang), note.isEmpty ? C.emptyNote(lang) : note),
                            AssistantPagePrefill.BillEdit(sheet: .note, note: note), BillCopy.done(lang), .string(note)))
        }
        if let day = try AssistantPagesInput.monthDay(input, lang: lang) {
            guard day != bill.anchorDay else { throw AssistantReceiptInput.invalid(C.alreadySo(lang)) }
            changes.append(("day", KeeperCardLine(C.dayLabel(lang), C.dayChange(bill.anchorDay, day, lang)), nil, BillCopy.dayTag(lang),
                            .number(Double(day))))
        }
        if let shopName = try AssistantReceiptInput.string(input, "shop", lang: lang), !shopName.isEmpty {
            guard !income else { throw AssistantReceiptInput.invalid(C.incomeHasNoShop(lang)) }
            let shop = try openShop(shopName, ctx: ctx)
            guard !ReceiptRules.sameShop(shop.name, bill.categoryName ?? "") else { throw AssistantReceiptInput.invalid(C.alreadySo(lang)) }
            changes.append(("shop", KeeperCardLine(C.shopLabel(lang), ReceiptCopy.shopLabel(shop, lang: lang)), nil, BillCopy.moveTag(lang),
                            .string(shop.name)))
        }
        if let auto = try mode(input, lang: lang) {
            guard auto == bill.askFirst else { throw AssistantReceiptInput.invalid(C.alreadySo(lang)) }
            changes.append(("mode", KeeperCardLine(C.modeLabel(lang), C.modeValue(auto: auto, lang)), nil, BillCopy.autoLabel(lang),
                            .string(auto ? "auto" : "ask")))
        }
        if let power = try AssistantReceiptInput.bool(input, "counts_in_power", lang: lang) {
            guard !income else { throw AssistantReceiptInput.invalid(C.incomeHasNoPower(lang)) }
            guard power != bill.countsInPower else { throw AssistantReceiptInput.invalid(C.alreadySo(lang)) }
            changes.append(("counts_in_power", KeeperCardLine(C.powerLabel(lang), C.countsInPower(power, lang)), nil,
                            BillCopy.powerLabel(lang), .bool(power)))
        }
        guard let change = changes.first else { throw AssistantReceiptInput.invalid(C.nothingToEdit(lang)) }
        guard changes.count == 1 else { throw AssistantReceiptInput.invalid(C.oneAtATime(lang)) }
        if dry { return AssistantPagesInput.dryRunResult([change.line]) }

        let billID = bill.id
        let key = change.key
        let proposed = change.value
        let handoff = AssistantPageHandoff(
            tool: .proposeBill, target: ["action": "edit", "bill": .string(AssistantShortID.short(billID))],
            changed: .object([key: proposed]),
            destination: .route(.bill(billID), .keeper), title: C.editBillTitle(bill.merchant, lang), tap: change.tap,
            place: C.placeBillPage(lang), prefilled: change.edit != nil,
            expectation: AssistantPreviewExpectation(kinds: [.editBill], entityID: billID),
            matches: { _, _ in true },
            prefill: { AssistantPagePrefill.put(.editBill(billID: billID, edit: change.edit)) },
            report: { record, context, lang in
                let after = BillsEngine.bill(id: billID, context: context)
                return pageOutcome(record, bill: after, edited: after.map { !holds(key, proposed, $0) } ?? false,
                                   place: C.placeBillPage(lang), tap: change.tap, lang: lang)
            })
        return handoff.run(ctx)
    }

    /// 改完之后那一格是不是就是提议的值（不是 = 用户在页上改成了别的 → `edited_applied`）。
    static func holds(_ key: String, _ value: AssistantJSON, _ bill: RecurringTemplate) -> Bool {
        switch key {
        case "name": return ShopNaming.foldKey(bill.merchant) == ShopNaming.foldKey(value.stringValue ?? "")
        case "amount":
            return MoneyRounding.round(abs(bill.amount), to: bill.currency) == MoneyRounding.round(value.doubleValue ?? 0, to: bill.currency)
        case "note": return TransactionManager.normalizedNote(bill.note) == TransactionManager.normalizedNote(value.stringValue)
        case "day": return bill.anchorDay == value.intValue
        case "shop": return ReceiptRules.sameShop(bill.categoryName ?? "", value.stringValue ?? "")
        case "mode": return (bill.askFirst ? "ask" : "auto") == value.stringValue
        case "counts_in_power": return bill.countsInPower == value.boolValue
        default: return true
        }
    }

    // MARK: delete / skip（只开弹层：确认面就是那张弹层）

    static func delete(_ bill: RecurringTemplate, dry: Bool, ctx: AssistantToolContext) throws -> AssistantToolResult {
        let lang = ctx.lang
        let kept = BillsEngine.postedReceipts(for: bill, context: ctx.modelContext).count
        let lines = [KeeperCardLine(C.printedLabel(lang), C.receiptsStay(kept, lang)),
                     KeeperCardLine(C.laterLabel(lang), C.noMorePrints(bill.anchorDay, lang))]
        if dry { return AssistantPagesInput.dryRunResult(lines, extra: [("kept_receipts", .number(Double(kept)))]) }
        let billID = bill.id
        let billName = bill.merchant
        let handoff = AssistantPageHandoff(
            tool: .proposeBill, target: ["action": "delete", "bill": .string(AssistantShortID.short(billID))], changed: ["delete": true],
            destination: .sheet(.deleteBill(billID)), title: C.deleteBillTitle(billName, lang), tap: BillCopy.deleteButton(lang),
            place: C.placeDeleteBill(lang), prefilled: false,
            expectation: AssistantPreviewExpectation(kinds: [.deleteBill], entityID: billID),
            matches: { _, _ in true },
            prefill: { AssistantPagePrefill.clear() },
            report: { record, _, lang in
                var outcome = pageOutcome(record, bill: nil, edited: false, place: C.placeDeleteBill(lang), tap: BillCopy.deleteButton(lang),
                                          lang: lang, stamp: KeeperChatCopy.stampDeleted(lang))
                outcome.fields["bill"] = ["id": .string(AssistantShortID.short(billID)), "name": .string(billName)]
                outcome.fields["kept_receipts"] = .number(Double(kept))
                return outcome
            })
        return handoff.run(ctx)
    }

    static func skip(_ bill: RecurringTemplate, dry: Bool, ctx: AssistantToolContext) throws -> AssistantToolResult {
        let lang = ctx.lang
        guard bill.isActive else { throw AssistantReceiptInput.invalid(C.billStopped(bill.merchant, lang)) }
        let next = BillsEngine.advance(bill, from: bill.nextDueDate)
        let lines = [KeeperCardLine(C.skipLabel(lang), C.skipValue(BillsEngine.dayText(bill.nextDueDate), lang)),
                     KeeperCardLine(C.nextLabel(lang), BillsEngine.dayText(next))]
        if dry { return AssistantPagesInput.dryRunResult(lines) }
        let billID = bill.id
        let handoff = AssistantPageHandoff(
            tool: .proposeBill, target: ["action": "skip", "bill": .string(AssistantShortID.short(billID))], changed: ["skip": true],
            destination: .sheet(.dueBill(billID)), title: C.skipBillTitle(bill.merchant, lang), tap: BillCopy.skipButton(lang),
            place: C.placeDueBill(lang), prefilled: false,
            expectation: AssistantPreviewExpectation(kinds: [.skipBill], entityID: billID),
            matches: { _, _ in true },
            prefill: { AssistantPagePrefill.clear() },
            report: { record, context, lang in
                pageOutcome(record, bill: BillsEngine.bill(id: billID, context: context), edited: false, place: C.placeDueBill(lang),
                            tap: BillCopy.skipButton(lang), lang: lang)
            })
        return handoff.run(ctx)
    }

    /// 在页面上办成的结果：`{bill?, record_id}` + 回执卡那一行。
    static func pageOutcome(_ record: ChangeRecord, bill: RecurringTemplate?, edited: Bool, place: String, tap: String, lang: String,
                            stamp: String? = nil) -> AssistantPreviewOutcome {
        var fields: [String: AssistantJSON] = ["record_id": .string(AssistantRecordRef.short(record.id))]
        if let bill { fields["bill"] = json(bill) }
        let stub = AssistantPreviewStub(stamp: stamp ?? (record.changeKind == .addBill ? KeeperChatCopy.stampLogged(lang) : KeeperChatCopy.stampEdited(lang)),
                                        title: AssistantPagesInput.title(record, lang: lang),
                                        sub: AssistantPagesInput.pageSub(record, place: place, tap: tap, fact: nil, lang: lang))
        return AssistantPreviewOutcome(edited ? .editedApplied : .applied, fields: fields, recordID: record.id, stub: stub)
    }

    // MARK: stop / resume（聊天里的确认小票）

    static func toggleLines(_ bill: RecurringTemplate, stop: Bool, ctx: AssistantToolContext) -> [KeeperCardLine] {
        let lang = ctx.lang
        var lines = [KeeperCardLine(C.amountLabel(lang), "\(money(bill)) · \(C.monthlyDay(bill.anchorDay, lang))")]
        if stop {
            lines.append(KeeperCardLine(C.printedLabel(lang), C.printedStay(lang)))
            lines.append(KeeperCardLine(C.laterLabel(lang), C.noMorePrints(bill.anchorDay, lang)))
        } else {
            let next = (try? TransactionManager.nextFutureDueDate(bill.nextDueDate, period: bill.period, anchorDay: bill.anchorDay,
                                                                   asOf: ctx.now, calendar: StreetClock.calendar)) ?? bill.nextDueDate
            lines.append(KeeperCardLine(C.nextLabel(lang), BillsEngine.dayText(next)))
            lines.append(KeeperCardLine(C.missedLabel(lang), C.missedNotBackfilled(lang)))
        }
        return lines
    }

    /// 停 / 再开：校验，`dry_run` 回 nil（调用方回 `effects`），否则回一张确认小票。
    static func toggle(_ bill: RecurringTemplate, stop: Bool, dry: Bool, ctx: AssistantToolContext) throws -> AssistantChatConfirm? {
        let lang = ctx.lang
        if stop, !bill.isActive { throw AssistantReceiptInput.invalid(C.alreadyStopped(bill.merchant, lang)) }
        if !stop, bill.isActive { throw AssistantReceiptInput.invalid(C.alreadyRunning(bill.merchant, lang)) }
        // 再开一条停着的固定进账，而同来源、同一天已经有一条在跑的 ⇒ 再开就每月进两次：用掌柜加固定进账撞上时现成的那一句。
        if !stop, let hit = BillsEngine.resumeClash(bill, context: ctx.modelContext) {
            throw AssistantReceiptInput.invalid(AssistantFixedIncomeCopy.alreadyFixed(AssistantFixedIncome.describe(hit, lang: lang), lang))
        }
        if dry { return nil }
        let snap = Snapshot(bill)
        let billID = bill.id
        let context = ctx.modelContext
        return AssistantChatConfirm(
            tool: .proposeBill, target: ["action": .string(stop ? "stop" : "resume"), "bill": .string(AssistantShortID.short(billID))],
            changed: ["active": .bool(!stop)], title: stop ? C.stopTitle(bill.merchant, lang) : C.resumeTitle(bill.merchant, lang),
            lines: toggleLines(bill, stop: stop, ctx: ctx), warn: nil, tone: .normal, okTitle: KeeperChatCopy.ok(lang),
            okIcon: stop ? "x" : "repeat",
            apply: { now in
                let bill = try current(billID, matches: snap, context: context, lang: lang)
                let record = stop ? try BillsEngine.stop(bill, context: context, actor: .keeper, now: now)
                                  : try BillsEngine.resume(bill, context: context, actor: .keeper, now: now)
                let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampEdited(lang), title: AssistantPagesInput.title(record, lang: lang),
                                                sub: AssistantPagesInput.keeperSub(now, lang: lang))
                return AssistantPreviewOutcome(.applied, fields: ["bill": json(bill), "record_id": .string(AssistantRecordRef.short(record.id))],
                                               recordID: record.id, stub: stub)
            })
    }

    // MARK: post（聊天里的确认小票）

    struct PostPlan {
        let lines: [KeeperCardLine]
        let early: Bool
        let confirm: AssistantChatConfirm
    }

    static func post(_ bill: RecurringTemplate, _ input: AssistantJSON, ctx: AssistantToolContext) throws -> PostPlan {
        let lang = ctx.lang
        guard bill.isActive else { throw AssistantReceiptInput.invalid(C.billStopped(bill.merchant, lang)) }
        let code = bill.currency.uppercased()
        let amount = try AssistantPagesInput.amount(input, currency: code, lang: lang) ?? abs(bill.amount)
        let due = bill.askFirst && BillsEngine.isDue(bill, now: ctx.now)
        let early = !due
        let text = STMoney.exact(amount, code)
        var lines = [KeeperCardLine(C.amountLabel(lang), text, emphasis: text),
                     KeeperCardLine(C.datedLabel(lang), C.today(STDates.md(ctx.now), lang))]
        if !BillsEngine.isIncome(bill), let shop = bill.categoryName {
            lines.append(KeeperCardLine(C.shopLabel(lang), ShopNaming.displayName(canonical: shop, lang: lang)))
        }
        let next = BillsEngine.advance(bill, from: bill.nextDueDate)
        lines.append(KeeperCardLine(C.nextLabel(lang), BillsEngine.dayText(max(next, bill.nextDueDate))))
        let warn: String? = early ? (bill.askFirst ? C.earlyWarn(BillsEngine.dayText(bill.nextDueDate), lang)
                                                   : C.earlyAutoWarn(BillsEngine.dayText(bill.nextDueDate), lang)) : nil
        let snap = Snapshot(bill)
        let billID = bill.id
        let context = ctx.modelContext
        let confirm = AssistantChatConfirm(
            tool: .proposeBill, target: ["action": "post", "bill": .string(AssistantShortID.short(billID))],
            changed: .compact([("amount", .number(amount)), ("early", early ? true : nil)]),
            title: C.postTitle(bill.merchant, lang), lines: lines, warn: warn, tone: .normal,
            okTitle: KeeperChatCopy.ok(lang), okIcon: "check",
            apply: { now in
                let bill = try current(billID, matches: snap, context: context, lang: lang)
                let record = try BillsEngine.post(bill, amount: amount, context: context, actor: .keeper, now: now)
                let receipt = record.entityIDs.lazy.compactMap { ReceiptRules.transaction($0, context: context) }.first
                let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampLogged(lang), title: AssistantPagesInput.title(record, lang: lang),
                                                sub: AssistantPagesInput.keeperSub(now, lang: lang), receiptID: receipt?.id)
                let fields: [(String, AssistantJSON?)] = [("receipt", receipt.map { AssistantRow.json($0, lang: lang) }),
                                                         ("record_id", .string(AssistantRecordRef.short(record.id))),
                                                         ("early", early ? true : nil)]
                return AssistantPreviewOutcome(.applied, fields: AssistantJSON.compact(fields).objectValue ?? [:], recordID: record.id, stub: stub)
            })
        return PostPlan(lines: lines, early: early, confirm: confirm)
    }
}
