//
//  AssistantWriteToolsPagesIOU.swift
//  finance · v7 AI 接口批 · propose_iou：一张欠条或报销单（单元 C3；规格 §5.4 `propose_iou`，稿图 87 第二轮）
//
//  对象是已有的一张欠条（借出 / 借入 / AA 的一份）或一张报销单；新借出 / 借入、不指定欠条的还款走 `propose_receipt`。
//  全部带去现有的弹层办（规格「App 显示什么」：37 一张欠条 / 48 报销到账，金额预填；用户按页上的钮）：
//  | 动作 | 开哪一档 | 页上那颗钮 → 写入 |
//  |---|---|---|
//  | settle（不给金额 / 给的就是剩下的）| 37 主样子 | 「收到了 £24」/「还了 £300」→ `IOUEngine.settle` 全额 |
//  | settle（给了少于剩下的数）| 37「收了一部分 / 还了一部分」，金额填好 | 「就收 £10」→ `settle(amount)` |
//  | edit_amount | 37「改金额」，金额填好 | 「改成 £30」→ `editIOU` |
//  | delete | 37「删掉这张欠条？」那一档 | 「删掉」→ `deleteIOU` |
//  | claim_paid | 48，实收不一样时「实收不一样」那一档填好 | 「就收 £32」→ `claimPaid` |
//  | claim_dropped | 48「不报了？」那一档 | 「不报了」→ `claimDropped` |
//  N5（稿图 95，RULINGS F3-13）：还**我欠别人**的（借入 / 别人付的 AA），一次还清也开 96 那一层、金额填好，按「还了」才记；
//  去处条「欠条 · 我欠小王 £300」+「填好了 £100 · 点这儿回到那张弹层」（一次还清：「填好了 £24 · 按「还了」才记」，稿图 0a10f38d 的 95，M3 追加），
//  办成之后的回执章「已 还」、标题夹「我欠」
//  （「还了 小王 £100〔我欠〕还剩 £200」/ 还清「还了 小李 £24 · 结清」）。别人欠我的（37）照旧。
//  不许做的：还款超过剩下的 → `invalid`；结清了的不能再还 / 改；已到账的报销不能再「不报了」；报销实收少于垫付时差额回原店、记在原日期 ——
//  结果里给 `back_to_shop`（规格要助手说）。
//  欠条与报销的判据、剩多少、按人先借先还，一律读 `IOUEngine` 的账（`allRows` / `row`），⛔ 不另算一套。
//

import Foundation
import SwiftData

@MainActor
struct ProposeIOUTool: AssistantTool {
    let name = AssistantToolName.proposeIOU
    static let actions = ["settle", "edit_amount", "delete", "claim_paid", "claim_dropped"]

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        do {
            let action = try AssistantPagesInput.action(input, allowed: Self.actions, lang: lang)
            let dry = try AssistantPagesInput.dryRun(input, lang: lang)
            let claim = action.hasPrefix("claim_")
            let row = try AssistantIOUPlans.row(input, claim: claim, ctx: ctx)
            let amount = try AssistantPagesInput.amount(input, currency: row.currency, lang: lang)
            let plan = try AssistantIOUPlans.plan(action, row: row, amount: amount, ctx: ctx)
            if dry { return AssistantPagesInput.dryRunResult(plan.lines, extra: plan.dryExtra) }
            return plan.handoff.run(ctx)
        } catch let error as AssistantToolError {
            return .failed(error)
        } catch {
            return .failed(AssistantToolError(.invalid, AssistantPreviewCopy.notWritten(lang)))
        }
    }
}

@MainActor
enum AssistantIOUPlans {
    typealias C = AssistantWriteToolsPagesCopy

    /// `id`，或 `person`（+ `currency`）恰好一张。欠条那几档只认欠条，报销那两档只认报销。
    /// 名字对上好几张时只剩一张还挂着的就取它（同 `show_page(iou)` 的口径）。
    static func row(_ input: AssistantJSON, claim: Bool, ctx: AssistantToolContext) throws -> IOURow {
        let lang = ctx.lang
        let id = try AssistantReceiptInput.string(input, "id", lang: lang).flatMap { $0.isEmpty ? nil : $0 }
        let person = try AssistantReceiptInput.string(input, "person", lang: lang).flatMap { $0.isEmpty ? nil : $0 }
        let currency = try AssistantPagesInput.currency(input, lang: lang)
        guard let text = id ?? person else { throw AssistantReceiptInput.invalid(C.needsIOU(lang)) }
        let rows = IOUEngine.allRows(context: ctx.modelContext)
            .filter { ($0.kind == .claim) == claim && (currency == nil || $0.currency == currency) }
        let items = rows.map { r in
            AssistantNamedItem(id: r.iouID, names: claim ? [r.merchant, r.who] : [r.who, r.merchant],
                               title: claim ? r.merchant : r.who, isOpen: r.remaining > 0 && r.settledAt == nil)
        }
        switch AssistantNamedItem.pick(text, from: items, lang: lang) {
        case .failure(let error): throw error
        case .success(let item):
            guard let row = IOUEngine.row(item.id, context: ctx.modelContext) else {
                throw AssistantToolError(.notFound, AssistantPresentCopy.notFound(text, lang))
            }
            return row
        }
    }

    struct Plan {
        let lines: [KeeperCardLine]
        let dryExtra: [(String, AssistantJSON?)]
        let handoff: AssistantPageHandoff
    }

    static func plan(_ action: String, row: IOURow, amount: Double?, ctx: AssistantToolContext) throws -> Plan {
        let lang = ctx.lang
        let c = row.currency
        let owed = row.direction == .owedToMe
        let settled = row.settledAt != nil || MoneyRounding.toMinorUnits(row.remaining, code: c).rounded() <= 0
        let iouID = row.iouID
        var lines: [KeeperCardLine] = []
        var extra: [(String, AssistantJSON?)] = []
        let mode: AssistantPagePrefill.Slot
        let tap: String
        let verb: String
        let kind: ChangeKind
        var proposed: Double?

        switch action {
        case "settle":
            guard !settled else { throw AssistantReceiptInput.invalid(C.alreadySettled(lang)) }
            let pay = amount ?? row.remaining
            guard minor(pay, c) <= minor(row.remaining, c) else {
                throw AssistantReceiptInput.invalid(C.overpaid(STMoney.compact(row.remaining, c), lang))
            }
            let full = minor(pay, c) == minor(row.remaining, c)
            proposed = pay
            mode = .iou(id: iouID, mode: full ? .main : .partial)
            let money = STMoney.compact(pay, c)
            if owed {
                tap = full ? L("收到了 \(money)", "Received \(money)", lang) : L("就收 \(money)", "Receive \(money)", lang)
                verb = full ? L("收到了", "Received", lang) : tap
            } else {
                // 96 那一层的钮一部分、全部都是「✓ 还了 £100」（N3，i18n-en-5「还了 #」= "Paid back #"）；回执小字照 95 只写「还了」。
                tap = L("还了 \(money)", "Paid back \(money)", lang)
                verb = L("还了", "Paid back", lang)
            }
            kind = .settleIOU
            let left = BankKit.fromMinor(minor(row.remaining, c) - minor(pay, c), c)
            lines.append(KeeperCardLine(C.leftLabel(lang), full ? C.settledValue(lang) : STMoney.exact(left, c)))
            extra.append(("left", .number(left)))
        case "edit_amount":
            guard !settled else { throw AssistantReceiptInput.invalid(C.alreadySettled(lang)) }
            guard let amount else { throw AssistantReceiptInput.invalid(C.needs("amount", lang)) }
            guard minor(amount, c) != minor(row.original, c) else { throw AssistantReceiptInput.invalid(C.alreadySo(lang)) }
            guard minor(amount, c) >= minor(row.repaid, c) else {
                throw AssistantReceiptInput.invalid(C.belowRepaid(STMoney.compact(row.repaid, c), lang))
            }
            proposed = amount
            mode = .iou(id: iouID, mode: .edit)
            tap = L("改成 \(STMoney.compact(amount, c))", "Set \(STMoney.compact(amount, c))", lang)
            verb = tap
            kind = .editIOU
            lines.append(KeeperCardLine(C.originalLabel(lang), "\(STMoney.exact(row.original, c)) → \(STMoney.exact(amount, c))"))
            extra.append(("left", .number(BankKit.fromMinor(minor(amount, c) - minor(row.repaid, c), c))))
        case "delete":
            mode = .iou(id: iouID, mode: .delete)
            tap = L("删掉", "Delete", lang)
            verb = tap
            kind = .deleteIOU
            lines.append(KeeperCardLine(C.deletesLabel(lang), C.iouGoes(row.who, STMoney.exact(row.original, c), repayments: row.repayments.count, lang)))
        case "claim_paid":
            guard !settled else { throw AssistantReceiptInput.invalid(C.claimAlreadyPaid(lang)) }
            let got = amount ?? row.original
            guard minor(got, c) <= minor(row.original, c) else {
                throw AssistantReceiptInput.invalid(C.claimOverpaid(STMoney.compact(row.original, c), lang))
            }
            let full = minor(got, c) == minor(row.original, c)
            proposed = got
            mode = .claim(id: iouID, drop: false)
            tap = L("就收 \(STMoney.compact(got, c))", "Receive \(STMoney.compact(got, c))", lang)
            verb = L("就收", "Receive", lang)
            kind = .claimPaid
            lines.append(KeeperCardLine(C.receivedLabel(lang), STMoney.exact(got, c)))
            if !full {
                let short = BankKit.fromMinor(minor(row.original, c) - minor(got, c), c)
                let shop = ShopNaming.displayName(canonical: row.shopName, lang: lang)
                lines.append(KeeperCardLine(C.shortLabel(lang), C.backToShop(STMoney.exact(short, c), shop: shop, day: STDates.md(row.date), lang)))
                extra.append(("back_to_shop", .number(short)))
            }
            extra.append(("left", 0))
        default:   // claim_dropped
            guard !settled else { throw AssistantReceiptInput.invalid(C.claimAlreadyPaidCantDrop(lang)) }
            mode = .claim(id: iouID, drop: true)
            tap = L("不报了", "Drop it", lang)
            verb = tap
            kind = .claimDropped
            let shop = ShopNaming.displayName(canonical: row.shopName, lang: lang)
            lines.append(KeeperCardLine(C.dropLabel(lang), C.allBackToShop(STMoney.exact(row.original, c), shop: shop, lang)))
        }

        let claim = row.kind == .claim
        let place = claim ? C.placeClaim(lang) : C.placeIOU(lang)
        let route: STRoute = claim ? .claim(iouID) : .iou(iouID)
        let who = claim ? row.merchant : row.who
        let amountSlot = proposed
        let fillsAmount: Bool = { if case .iou(_, let m) = mode { return m == .partial || m == .edit }; return false }()
        let claimDiff = kind == .claimPaid && amountSlot.map { minor($0, c) != minor(row.original, c) } == true
        let repayingMine = kind == .settleIOU && !owed
        var handoff = AssistantPageHandoff(
            tool: .proposeIOU, target: ["action": .string(action), "id": .string(AssistantShortID.short(iouID))],
            changed: .compact([("amount", amountSlot.map(AssistantJSON.number))]),
            destination: .route(route, .keeper),
            title: repayingMine ? C.oweStripTitle(who, STMoney.compact(row.remaining, c), lang) : "\(who) · \(tap)", tap: tap, place: place,
            prefilled: fillsAmount || claimDiff || repayingMine,
            expectation: AssistantPreviewExpectation(kinds: [kind], entityID: kind == .settleIOU ? nil : iouID),
            matches: { record, context in
                // 还清那一下欠条本身在回执里；部分还款的回执里只有那张还款行，它挂在这张欠条上（`splitSourceID`）。
                record.entityIDs.contains(iouID)
                    || record.entityIDs.contains { ReceiptRules.transaction($0, context: context)?.splitSourceID == iouID }
            },
            prefill: {
                AssistantPagePrefill.put(mode)
                if fillsAmount { AssistantPrefill.iouAmount = amountSlot }
                if claimDiff { AssistantPrefill.claimAmount = amountSlot }
            },
            report: { record, context, lang in
                outcome(record, iouID: iouID, owed: owed, who: who, currency: c, kind: kind, proposed: amountSlot,
                        place: place, verb: verb, context: context, lang: lang)
            })
        if repayingMine, let pay = amountSlot {
            // 一次还清（给的就是剩下的全部）用稿图 95 第二条去处条那句「按「还了」才记」；还一部分照旧「点这儿回到那张弹层」（M3 追加）。
            let full = minor(pay, c) == minor(row.remaining, c)
            handoff.stripSub = full ? C.oweStripSubFull(STMoney.compact(pay, c), lang) : C.oweStripSub(STMoney.compact(pay, c), lang)
            handoff.stripIcon = "swap"
        }
        return Plan(lines: lines, dryExtra: extra, handoff: handoff)
    }

    static func minor(_ value: Double, _ code: String) -> Double { MoneyRounding.toMinorUnits(value, code: code).rounded() }

    /// 在弹层上办成之后：`{left, record_id, back_to_shop?}` + 回执卡那一行（稿图 87：〔已收〕阿明 还了 £24.00 · 14:32 · 在欠条的弹层上按的「收到了」· 钱庄欠我 £262）。
    static func outcome(_ record: ChangeRecord, iouID: UUID, owed: Bool, who: String, currency c: String, kind: ChangeKind,
                        proposed: Double?, place: String, verb: String, context: ModelContext, lang: String) -> AssistantPreviewOutcome {
        let after = IOUEngine.row(iouID, context: context)
        var fields: [String: AssistantJSON] = ["record_id": .string(AssistantRecordRef.short(record.id)),
                                               "left": .number(after.map { MoneyRounding.round($0.remaining, to: c) } ?? 0)]
        let written = record.entityIDs.compactMap { ReceiptRules.transaction($0, context: context) }
        var title = AssistantPagesInput.title(record, lang: lang)
        var stamp = KeeperChatCopy.stampEdited(lang)
        var fact: String?
        var actual: Double?
        switch kind {
        case .settleIOU where !owed:
            // 还我欠的（稿图 95）：章「已 还」；还了一部分 =「还了 小王 £100〔我欠〕还剩 £200」，还清 =「还了 小李 £24 · 结清」。
            let pay = written.first { $0.kind == .loanRepay && $0.splitSourceID == iouID }.map { abs($0.amount) }
            actual = pay
            let left = after.map { $0.settledAt != nil ? 0 : $0.remaining } ?? 0
            let repaid = C.repaidStub(who: who, paid: STMoney.compact(pay ?? 0, c), left: minor(left, c) > 0 ? STMoney.compact(left, c) : nil,
                                      lang)
            // 那顿 AA 的商户：我那份小票的商户（`splitSourceID`）；找不到就用欠条备注的第一段（同钱庄页「收回来的」那一行的主语）。
            let merchant = after?.splitSourceID.flatMap { ReceiptRules.transaction($0, context: context)?.merchant }
                ?? after.map { BankCopy.subject($0, lang: lang) } ?? who
            let sub = C.repaidSub(time: STDates.hm(record.at), splitSettled: after?.kind == .split && minor(left, c) == 0,
                                  merchant: merchant, place: place, verb: verb, lang)
            let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampRepaid(lang), title: repaid.title, sub: sub, titleTag: repaid.tag)
            let edited = proposed.flatMap { p in pay.map { minor($0, c) != minor(p, c) } } ?? false
            return AssistantPreviewOutcome(edited ? .editedApplied : .applied, fields: fields, recordID: record.id, stub: stub)
        case .settleIOU:
            let pay = written.first { $0.kind == .loanRepay && $0.splitSourceID == iouID }.map { abs($0.amount) }
            actual = pay
            if let pay {
                let money = STMoney.exact(pay, c)
                title = owed ? L("\(who) 还了 \(money)", "\(who) paid back \(money)", lang) : L("还了 \(who) \(money)", "Paid \(who) back \(money)", lang)
            }
            stamp = owed ? KeeperChatCopy.stampReceived(lang) : KeeperChatCopy.stampLogged(lang)
            let summary = IOUEngine.summary(currency: c, context: context)
            fact = owed ? C.bankOwesMe(STMoney.whole(summary.owedToMe, c), lang) : C.iStillOwe(STMoney.whole(summary.iOwe, c), lang)
        case .editIOU:
            actual = after?.original
        case .deleteIOU:
            stamp = KeeperChatCopy.stampDeleted(lang)
        case .claimPaid:
            stamp = KeeperChatCopy.stampReceived(lang)
            let green = written.first { $0.amount < 0 }.map { abs($0.amount) } ?? 0
            actual = green
            if let adjust = written.first(where: { $0.source == BankKit.settlementAdjust }) {
                fields["back_to_shop"] = .number(MoneyRounding.round(adjust.amount, to: c))
            }
        default:
            break
        }
        let edited = proposed.flatMap { p in actual.map { minor($0, c) != minor(p, c) } } ?? false
        let stub = AssistantPreviewStub(stamp: stamp, title: title,
                                        sub: AssistantPagesInput.pageSub(record, place: place, tap: verb, fact: fact, lang: lang))
        return AssistantPreviewOutcome(edited ? .editedApplied : .applied, fields: fields, recordID: record.id, stub: stub)
    }
}
