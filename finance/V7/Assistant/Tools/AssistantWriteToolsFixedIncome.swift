//
//  AssistantWriteToolsFixedIncome.swift
//  finance · v7 AI 接口批 · 第四轮 W11（RULINGS H3-92、H5-108 ① 选 B）：掌柜加固定进账的两条路
//
//  | 用户说的 | 入参 | 摆在哪 | 写入（用户按了才写） |
//  |---|---|---|---|
//  | 「工资 3200 到了，以后每月这天都一样」（这一笔也记） | `propose_receipt(entry: income, repeat_monthly: true)` | 带去 45「记一笔进账」，来源 / 金额 / 谁给的 / 哪天填好、「每月 N 号重复」开着 | 页上「记上」→ `IncomeEngine.add(repeatMonthly: true)` |
//  | 「我每月 20 号发工资 3200」（只设固定进账、这一笔先不记） | `propose_bill(add, income_source: salary, …)` | 聊天里的确认小票（照 92 那种设置类的排法） | 按「好」→ `BillsEngine.add(income:)`，第一张到日子才自动进 |
//  · A 只在 45 收得下的时候才带去：主币种、`date` 在最近 7 天里（45 的 WHEN 只给 7 天）、不带 `note` / `tags`（45 没有这两格）。
//  · B 比手动页面多一样（28「加一条」只能加支出；手动入口等设计补画，用户 H5-108 ① 知道）：先例是改目标、删目标也只有掌柜能办。
//  · 两条路都先拦「同一来源、同一天已经有一条在跑的固定进账」：再加一条就每月进两次、自动存两次。
//

import Foundation
import SwiftData

@MainActor
enum AssistantFixedIncome {
    typealias C = AssistantFixedIncomeCopy

    /// 同一来源、同一天在跑的那条固定进账（有就是撞了）。判据在 `IncomeEngine`，和 28「加一条」的进账档共用。
    static func duplicate(source: IncomeSource, day: Int, context: ModelContext) -> RecurringTemplate? {
        IncomeEngine.runningFixedIncome(source: source, day: day, context: context)
    }

    /// 撞上的那一条怎么说：「工资 · 公司 · 每月 20 号 · 自动」。
    static func describe(_ bill: RecurringTemplate, lang: String) -> String {
        let source = BankCopy.sourceTitle(BillsModel.incomeSource(bill), lang: lang)
        return "\(source) · \(bill.merchant) · \(AssistantWriteToolsPagesCopy.monthlyDay(bill.anchorDay, lang)) · "
            + (bill.askFirst ? L("先问我", "asks first", lang) : L("自动", "auto", lang))
    }

    // MARK: - A：propose_receipt 带 repeat_monthly → 45

    /// 45 收不收得下这一笔（不收 ⇒ `invalid`，说清为什么）。
    static func checkRepeat(entry: ReceiptEntry, currency: String, date: Date, note: String?, stickers: Set<Sticker>,
                            source: IncomeSource?, ctx: AssistantToolContext) throws {
        let lang = ctx.lang
        guard entry == .income else { throw AssistantReceiptInput.invalid(C.repeatNeedsIncome(lang)) }
        let cal = StreetClock.calendar
        let today = cal.startOfDay(for: ctx.now)
        let earliest = cal.date(byAdding: .day, value: -6, to: today) ?? today
        guard currency.uppercased() == StreetSettings.homeCurrency.uppercased(), date >= earliest, note == nil, stickers.isEmpty else {
            throw AssistantReceiptInput.invalid(C.repeatLimits(lang))
        }
        let day = cal.component(.day, from: date)
        if let hit = duplicate(source: source ?? .otherIncome, day: day, context: ctx.modelContext) {
            throw AssistantReceiptInput.invalid(C.alreadyFixedForReceipt(describe(hit, lang: lang), lang))
        }
    }

    /// `dry_run` 多两行：「每月 20 号 · 自动进 · 下一张 12.20」。
    static func repeatEffects(_ draft: ReceiptDraft, now: Date, lang: String) -> [String] {
        let day = StreetClock.calendar.component(.day, from: draft.date)
        let next = BillsEngine.dayText(BankKit.firstDue(day: day, after: max(draft.date, now)))
        return ["\(C.monthlyLabel(lang)) · \(C.monthlyAuto(day: day, first: next, lang))"]
    }

    /// 带去 45：放预填槽、跳过去、登记、立刻回 `awaiting_user`；页上按了「记上」⇒ `applied`（关了「每月重复」或改了数 ⇒ `edited_applied`）。
    static func handoff(_ plan: AssistantReceiptProposal, ctx: AssistantToolContext) -> AssistantToolResult {
        let lang = ctx.lang
        let draft = plan.draft
        let source = draft.incomeSource ?? .otherIncome
        let amount = draft.amount ?? 0
        let code = draft.currencyCode
        let day = StreetClock.calendar.component(.day, from: draft.date)
        let money = STMoney.compact(amount, code)
        let tap = L("记上", "Log", lang)
        let place = C.placeIncomeAdd(lang)
        let from = draft.merchant
        let date = draft.date
        let handoff = AssistantPageHandoff(
            tool: .proposeReceipt, target: ["entry": "income", "repeat_monthly": true],
            changed: .compact([("amount", .number(amount)), ("income_source", .string(source.rawValue)),
                               ("merchant", from.map(AssistantJSON.string)), ("date", .string(StreetClock.dayKey(date)))]),
            destination: .sheet(.incomeAdd), title: C.incomeAddTitle(BankCopy.sourceTitle(source, lang: lang), money: money, day: day, lang),
            tap: tap, place: place, prefilled: true,
            expectation: AssistantPreviewExpectation(kinds: [.addIncome]),
            // 只认用户在页上按的那一条（同一刻正好自动进了一笔工资，回执是 `.auto` 的，别认成这一笔）。
            matches: { record, _ in record.changeActor == .me },
            prefill: {
                AssistantPagePrefill.put(.incomeAdd)
                AssistantPrefill.incomeAdd = AssistantPrefill.IncomeAdd(source: source, amount: amount, from: from, date: date, repeatMonthly: true)
            },
            report: { record, context, lang in
                let rows = record.entityIDs.compactMap { ReceiptRules.transaction($0, context: context) }
                let income = rows.first { $0.kind == .income }
                let template = record.entityIDs.lazy.compactMap { BillsEngine.bill(id: $0, context: context) }.first
                var fields: [String: AssistantJSON] = ["record_id": .string(AssistantRecordRef.short(record.id))]
                if let income { fields["receipt"] = AssistantRow.json(income, lang: lang) }
                if let template { fields["fixed_income"] = AssistantBillPlans.json(template) }
                let auto = rows.filter { $0.source == ReceiptSource.autoSave && $0.vaultGoalID != nil }.map { tx -> AssistantJSON in
                    let goal = tx.vaultGoalID.flatMap { VaultEngine.goal(id: $0, context: context)?.name } ?? tx.merchant
                    return ["goal": .string(goal), "amount": .number(MoneyRounding.round(abs(tx.amount), to: tx.currencyCode))]
                }
                if !auto.isEmpty { fields["auto_saved"] = .array(auto) }
                let edited = template == nil || income.map { tx in
                    MoneyRounding.round(abs(tx.amount), to: tx.currencyCode) != MoneyRounding.round(amount, to: tx.currencyCode)
                        || tx.category != source.rawValue
                } ?? true
                let fact = template.map { C.monthlyAuto(day: $0.anchorDay, first: BillsEngine.dayText($0.nextDueDate), lang) }
                let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampLogged(lang), title: AssistantPagesInput.title(record, lang: lang),
                                                sub: AssistantPagesInput.pageSub(record, place: place, tap: tap, fact: fact, lang: lang),
                                                receiptID: income?.id)
                return AssistantPreviewOutcome(edited ? .editedApplied : .applied, fields: fields, recordID: record.id, stub: stub)
            },
            requiresPageTake: true)   // 新建类：只认交接条被 45 取走之后的回执（FX-B · R1-5）
        return handoff.run(ctx)
    }

    // MARK: - B：propose_bill(add, income_source) → 聊天里的确认小票

    static let sources: [String: IncomeSource] = ["salary": .salary, "transfer": .transfer, "interest": .interest,
                                                  "sale": .sale, "other": .otherIncome]

    struct Plan {
        let lines: [KeeperCardLine]
        let confirm: AssistantChatConfirm
    }

    /// 只设固定进账、这一笔先不记。`name` = 谁给的；`amount`、`day` 必给；`mode` 默认自动进（同 45）；店、电力不收（进账没有这两样）。
    static func addPlan(_ input: AssistantJSON, source raw: String, ctx: AssistantToolContext) throws -> Plan {
        let lang = ctx.lang
        let context = ctx.modelContext
        guard let source = sources[raw.lowercased()] else { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.unknownEntry(raw, lang)) }
        if let shop = try AssistantReceiptInput.string(input, "shop", lang: lang), !shop.isEmpty {
            throw AssistantReceiptInput.invalid(AssistantWriteToolsPagesCopy.incomeHasNoShop(lang))
        }
        if input["counts_in_power"] != nil { throw AssistantReceiptInput.invalid(AssistantWriteToolsPagesCopy.incomeHasNoPower(lang)) }
        let name = try AssistantPagesInput.required(input, "name", max: 40, lang: lang)
        let currency = try AssistantPagesInput.currency(input, lang: lang) ?? StreetSettings.homeCurrency.uppercased()
        guard let amount = try AssistantPagesInput.amount(input, currency: currency, lang: lang),
              let day = try AssistantPagesInput.monthDay(input, lang: lang) else {
            throw AssistantReceiptInput.invalid(C.fixedNeedsAmountAndDay(lang))
        }
        let auto = try AssistantBillPlans.mode(input, lang: lang) ?? true
        let note = try AssistantReceiptInput.string(input, "note", max: 80, lang: lang).flatMap { $0.isEmpty ? nil : $0 }
        if let hit = duplicate(source: source, day: day, context: context) {
            throw AssistantReceiptInput.invalid(C.alreadyFixed(describe(hit, lang: lang), lang))
        }
        let first = BankKit.firstDue(day: day, after: ctx.now)
        let firstText = BillsEngine.dayText(first)
        let text = "+" + STMoney.exact(amount, currency)
        var lines = [KeeperCardLine(AssistantWriteToolsPagesCopy.amountLabel(lang), "\(text) · \(C.perMonthWord(lang))", emphasis: text),
                     KeeperCardLine(C.monthlyLabel(lang), auto ? C.monthlyAuto(day: day, first: firstText, lang)
                                                              : C.monthlyAsk(day: day, first: firstText, lang))]
        if source == .salary {
            let saves = AssistantPaydayPreview.saves(currency: currency, context: context)
            if !saves.isEmpty {
                let list = saves.map { "\(STMoney.exact($0.amount, currency)) → \($0.goal)" }.joined(separator: L("、", ", ", lang))
                lines.append(KeeperCardLine(C.afterPaydayLabel(lang), C.afterPaydayValue(list, lang)))
            }
        }
        lines.append(KeeperCardLine(C.thisOneLabel(lang), C.thisOneValue(lang)))
        let cal = StreetClock.calendar
        let passed = cal.component(.month, from: first) != cal.component(.month, from: ctx.now)
            || cal.component(.year, from: first) != cal.component(.year, from: ctx.now)
        let warn = passed ? C.thisMonthPassed(day: day, first: firstText, sayExample: C.sayExample(source, amount: C.plainNumber(amount, currency), lang), lang)
                          : nil
        let sourceTitle = BankCopy.sourceTitle(source, lang: lang)
        let confirm = AssistantChatConfirm(
            tool: .proposeBill, target: ["action": "add", "income_source": .string(source.rawValue)],
            changed: .compact([("name", .string(name)), ("amount", .number(amount)), ("day", .number(Double(day))),
                               ("mode", .string(auto ? "auto" : "ask"))]),
            title: C.addFixedTitle(sourceTitle, name: name, lang), lines: lines, warn: warn, tone: .normal,
            okTitle: KeeperChatCopy.ok(lang), okIcon: "repeat",
            apply: { now in
                // 摆着的时候用户自己加了同一条 ⇒ 不再加。
                if duplicate(source: source, day: day, context: context) != nil {
                    throw AssistantPreviewFailure(AssistantPreviewCopy.changedAfterPreview(lang), changedAfterPreview: true)
                }
                let record = try BillsEngine.add(name: name, amount: amount, currency: currency, day: day, shop: nil, note: note,
                                                 askFirst: !auto, income: source, context: context, actor: .keeper, now: now)
                let bill = record.entityIDs.first.flatMap { BillsEngine.bill(id: $0, context: context) }
                var fields: [String: AssistantJSON] = ["record_id": .string(AssistantRecordRef.short(record.id))]
                if let bill { fields["bill"] = AssistantBillPlans.json(bill) }
                let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampLogged(lang), title: AssistantPagesInput.title(record, lang: lang),
                                                sub: AssistantPagesInput.keeperSub(now, lang: lang))
                return AssistantPreviewOutcome(.applied, fields: fields, recordID: record.id, stub: stub)
            })
        return Plan(lines: lines, confirm: confirm)
    }
}

/// W11 加固定进账的字（中文在前，英文直引号）。
enum AssistantFixedIncomeCopy {
    // 给模型的一句
    static func repeatNeedsIncome(_ lang: String) -> String {
        L("repeat_monthly 只配 entry: income。", "repeat_monthly only goes with entry: income.", lang)
    }
    static func repeatLimits(_ lang: String) -> String {
        L("每月重复要跟着最近 7 天里、主币种的这一笔一起设，同「记一笔进账」那页；那页没有备注和线上两格。",
          "Repeat monthly is set together with an entry in the home currency dated within the last 7 days, as on the Log income sheet; that sheet has no note or online field.", lang)
    }
    static func alreadyFixedForReceipt(_ existing: String, _ lang: String) -> String {
        L("已经有一条：\(existing)。这一笔只记不重复就去掉 repeat_monthly；要改那一条用 propose_bill(edit)。",
          "There's one already: \(existing). To log this one without repeating, drop repeat_monthly; to change that one, use propose_bill(edit).", lang)
    }
    static func alreadyFixed(_ existing: String, _ lang: String) -> String {
        L("已经有一条：\(existing)。要改那一条用 propose_bill(edit)。", "There's one already: \(existing). To change it, use propose_bill(edit).", lang)
    }
    static func fixedNeedsAmountAndDay(_ lang: String) -> String {
        L("加固定进账要给 amount 和 day。", "Adding fixed income needs amount and day.", lang)
    }
    static func incomeSourceOnlyAdd(_ lang: String) -> String {
        L("income_source 只配 add。", "income_source only goes with add.", lang)
    }

    // 去处条 / 回执卡
    static func placeIncomeAdd(_ lang: String) -> String { L("记一笔进账的弹层", "Log income sheet", lang) }
    /// 「记一笔进账 · 工资 £3,200 · 每月 20 号」。
    static func incomeAddTitle(_ source: String, money: String, day: Int, _ lang: String) -> String {
        L("记一笔进账 · \(source) \(money) · 每月 \(day) 号", "Log income · \(source) \(money) · monthly on the \(BankKit.ordinal(day))", lang)
    }

    // 确认小票（B）
    /// 「加固定进账 · 工资 · 公司」。
    static func addFixedTitle(_ source: String, name: String, _ lang: String) -> String {
        L("加固定进账 · \(source) · \(name)", "Add fixed income · \(source) · \(name)", lang)
    }
    static func perMonthWord(_ lang: String) -> String { L("每月", "monthly", lang) }
    static func monthlyLabel(_ lang: String) -> String { L("每月", "Monthly", lang) }
    /// 「20 号 · 自动进 · 第一张 11.20」。
    static func monthlyAuto(day: Int, first: String, _ lang: String) -> String {
        L("\(day) 号 · 自动进 · 第一张 \(first)", "the \(BankKit.ordinal(day)) · comes in automatically · first on \(first)", lang)
    }
    static func monthlyAsk(day: Int, first: String, _ lang: String) -> String {
        L("\(day) 号 · 到日子先问我 · 第一张 \(first)", "the \(BankKit.ordinal(day)) · asks me on the day · first on \(first)", lang)
    }
    static func afterPaydayLabel(_ lang: String) -> String { L("发工资后", "After payday", lang) }
    /// 「自动存 £300.00 → 日本机票（每月）」。
    static func afterPaydayValue(_ list: String, _ lang: String) -> String {
        L("自动存 \(list)（每月）", "auto-saves \(list) (monthly)", lang)
    }
    static func thisOneLabel(_ lang: String) -> String { L("这一笔", "This one", lang) }
    static func thisOneValue(_ lang: String) -> String {
        L("不当场记（第一张到日子自动进）", "not logged now (the first one comes in on its day)", lang)
    }
    /// 「这个月的 20 号已经过了，第一张是 12.20；这个月的工资要记，另说一句「工资 3200」。」
    static func thisMonthPassed(day: Int, first: String, sayExample: String, _ lang: String) -> String {
        L("这个月的 \(day) 号已经过了，第一张是 \(first)；这个月的要记，另说一句「\(sayExample)」。",
          "This month's \(BankKit.ordinal(day)) has passed, so the first one is on \(first); to log this month's, say \"\(sayExample)\".", lang)
    }
    /// 用户会怎么说这个数：「3200」「3200.5」（不带千分位、不带币种符号）。
    static func plainNumber(_ amount: Double, _ currency: String) -> String {
        let r = MoneyRounding.round(amount, to: currency)
        return r == r.rounded() ? String(Int(r)) : String(format: "%.2f", r)
    }
    static func sayExample(_ source: IncomeSource, amount: String, _ lang: String) -> String {
        "\(BankCopy.sourceTitle(source, lang: lang)) \(amount)"
    }
}
