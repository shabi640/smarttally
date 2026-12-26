//
//  AssistantWriteToolsChatDayClose.swift
//  finance · v7 AI 接口批 · propose_day_close：收摊（单元 C2；规格 §5.4 `propose_day_close` 2392–2444；稿图 91 第二张）
//
//  · 按日历日算（F1：一天 0:00–24:00，没有营业日；`business_today` 不再认，给了 = `invalid`）：
//    不给 `date`（默认）= `DayCloseEngine.defaultCloseDayKey`（22:00–24:00 今天；0:00–22:00 昨天还没收就先摆补收昨天，收过了才是今天，
//    同掌柜的「帮我收摊」）；`today` = 今天；`yesterday` = 昨天；或者给一个 `YYYY-MM-DD`。确认小票的标题印日期（「收摊 · 11.24 周二」）。
//  · 未来的日子、已经收过的 → `invalid`（规格「出错时回」）。⛔ 不像 `paylog://close` 那样打开即写：按「好」才收。
//  · 只收手动页面收得了的那几天（用户裁定 RULINGS H3-89）：今天、昨天、这一期里过去的日子；别的 → `invalid`，话里指去账本（`notClosableByHand`）。
//  · 按「好」= `DayCloseEngine.close`（同 `StreetActions.closeDay` 的那一下，操作者记成掌柜），再出日结单覆盖层（04，`STOverlay.dayClosed`）。
//    震动由卡的视图放（A1-NOTES ⑦；1.1 起没有声音了），这里不再放（所以不直接调 `StreetActions.closeDay`，它会再震一次）。
//  · 摆着的时候那天又多了 / 少了小票（张数、各币种合计变了）⇒ `failed`，不硬收。
//

import Foundation
import SwiftData

@MainActor
struct ProposeDayCloseTool: AssistantTool {
    let name = AssistantToolName.proposeDayClose

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        typealias C = AssistantWriteToolsChatCopy
        let dayKey: String
        let dryRun: Bool
        do {
            guard input.objectValue != nil else { throw AssistantReceiptInput.invalid(C.notObject(lang)) }
            dryRun = try AssistantWriteToolsChat.dryRun(input, lang: lang)
            dayKey = try ProposeDayCloseTool.dayKey(input, now: ctx.now, lang: lang, context: ctx.modelContext)
        } catch let error as AssistantToolError {
            return .failed(error)
        } catch {
            return .failed(AssistantToolError(.invalid, AssistantPreviewCopy.notWritten(lang)))
        }
        guard let day = StreetClock.date(fromDayKey: dayKey) else { return .failed(AssistantToolError(.invalid, C.dayCloseBadDate(lang))) }
        guard dayKey <= StreetClock.dayKey(ctx.now) else { return .failed(AssistantToolError(.invalid, C.dayCloseFuture(lang))) }
        let env = ProposeDayCloseTool.env(now: ctx.now)
        guard DayCloseEngine.canClose(dayKey: dayKey, env: env, context: ctx.modelContext) else {
            return .failed(AssistantToolError(.invalid, C.dayCloseAlready(C.dayLabel(day, lang), lang)))
        }
        if let refusal = ProposeDayCloseTool.notClosableByHand(dayKey, env: env, context: ctx.modelContext, lang: lang) {
            return .failed(AssistantToolError(.invalid, refusal))
        }

        let summary = DayCloseEngine.daySummary(dayKey: dayKey, env: env, context: ctx.modelContext)
        let late = dayKey < StreetClock.dayKey(ctx.now)
        let totals = summary.totals.map { AssistantMoneyTotal(cur: $0.currency, total: $0.total) }
        let label = C.dayLabel(day, lang)
        let title = C.dayCloseTitle(label, late: late, lang)
        var lines = [KeeperCardLine(C.receiptsLabel(lang),
                                    C.dayCount(summary.count, money: PeriodEngine.totalsText(summary.totals, fallbackCurrency: env.homeCurrency), lang))]
        let shops = ProposeDayCloseTool.shops(dayKey: dayKey, context: ctx.modelContext, lang: lang)
        if !shops.isEmpty { lines.append(KeeperCardLine(C.wentLabel(lang), shops.joined(separator: " · "))) }
        lines.append(KeeperCardLine(C.thenLabel(lang), C.dayThen(late: late, lang)))

        let base: [(String, AssistantJSON?)] = [("date", .string(dayKey)), ("count", .number(Double(summary.count))),
                                                ("totals", .array(totals.map(\.json))), ("late", late ? true : nil)]
        if dryRun {
            return .ok(.compact([("dry_run", AssistantJSON.bool(true))] + base))
        }
        let utterance = ctx.utterance
        let context = ctx.modelContext
        let router = ctx.services.presenter.router
        return await AssistantWriteToolsChat.confirm(name, ctx: ctx, target: ["date": .string(dayKey)], changed: ["close": true], card: { id in
            KeeperConfirmCardModel(previewID: id, number: AssistantPreviewStore.number(id), title: title,
                                   said: AssistantWriteToolsReceiptCopy.said(utterance, lang), lines: lines,
                                   okTitle: KeeperChatCopy.okClose(lang), okIcon: "moon")
        }) { _, now in
            try AssistantWriteToolsChat.ensureWritable()
            let env = ProposeDayCloseTool.env(now: now)
            guard DayCloseEngine.canClose(dayKey: dayKey, env: env, context: context) else {
                throw AssistantPreviewFailure(C.dayCloseAlready(label, lang), changedAfterPreview: true)
            }
            // 摆着的时候过了 0 点：昨天成了前天（跨了期就收不了了），同样不硬收。
            if let refusal = ProposeDayCloseTool.notClosableByHand(dayKey, env: env, context: context, lang: lang) {
                throw AssistantPreviewFailure(refusal, changedAfterPreview: true)
            }
            let again = DayCloseEngine.daySummary(dayKey: dayKey, env: env, context: context)
            guard again.count == summary.count, again.totals == summary.totals else {
                throw AssistantPreviewFailure(C.dayChanged(lang), changedAfterPreview: true)
            }
            let (slip, _) = try DayCloseEngine.close(dayKey: dayKey, actor: .keeper, env: env, context: context)
            let record = AssistantSettingSheets.records(kind: .closeDay, context: context).first { $0.entityIDs.contains(slip.id) }
            if let record { AssistantWriteToolsChat.markKeeper(record, utterance: utterance, context: context) }
            // 出日结单（04）：同 `StreetActions.closeDay` 的那一下；震动由卡的视图放。
            router?.show(.dayClosed(dayKey: dayKey))
            var fields: [String: AssistantJSON] = AssistantJSON.compact(base).objectValue ?? [:]
            if let record { fields["record_id"] = .string(AssistantShortID.record(record.id)) }
            let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampEdited(lang),
                                            title: record.map { L(zh: $0.titleZh, en: $0.titleEn, lang) } ?? title,
                                            sub: "\(STDates.hm(now)) · \(C.byKeeper(lang))")
            return AssistantPreviewOutcome(.applied, fields: fields, recordID: record?.id, stub: stub)
        }
    }

    /// `date` → 日历日的 dayKey（不给 / 空 = `DayCloseEngine.defaultCloseDayKey`，见文件头）。
    static func dayKey(_ input: AssistantJSON, now: Date, lang: String, context: ModelContext) throws -> String {
        let today = StreetClock.dayKey(now)
        guard let raw = input["date"] else { return DayCloseEngine.defaultCloseDayKey(env: env(now: now), context: context) }
        guard let text = raw.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            throw AssistantReceiptInput.invalid(AssistantWriteToolsChatCopy.dayCloseBadDate(lang))
        }
        switch text {
        case "":
            return DayCloseEngine.defaultCloseDayKey(env: env(now: now), context: context)
        case "today":
            return today
        case "yesterday":
            guard let day = StreetClock.date(fromDayKey: today),
                  let before = StreetClock.calendar.date(byAdding: .day, value: -1, to: day) else { return today }
            return StreetClock.dayKey(before)
        default:
            guard StreetClock.date(fromDayKey: text) != nil else {
                throw AssistantReceiptInput.invalid(AssistantWriteToolsChatCopy.dayCloseBadDate(lang))
            }
            return text
        }
    }

    /// 手动页面收不收得了这一天（用户裁定 RULINGS H3-89：掌柜只收手动页面收得了的那几天；取代 W3 · 清单 D3 那条「开街之前没小票的不收」）。
    /// 收得了 ⇒ nil；收不了 ⇒ 回给模型的那句话（`invalid`）。三处手动入口各照它自己的判据，不另写一份：
    /// · 今天 —— 街区今天块的「收摊 · 打日结单」；
    /// · 昨天 —— 街区「昨天忘了收摊」那张纸条（`DayCloseEngine.unclosedYesterday`：开街那天之前的「昨天」没有纸条；跨了期照样有）；
    /// · 这一期里过去的日子 —— 账本墙上那一格的「收摊」（墙只摆 `PeriodEngine.range(containing: now)` 这一期；点得开 =
    ///   `LedgerHomeModel.day` 不是 nil，同 `LedgerHome.tap`：还没到的、开街之前又没小票的静噪格点不开）。
    /// 收过的不归这里（调用方先用 `canClose` 拦，回「已经收过」）。按「好」时再判一次：摆着的时候过了 0 点，昨天就成了前天。
    static func notClosableByHand(_ dayKey: String, env: PeriodEngine.Env, context: ModelContext, lang: String) -> String? {
        if dayKey == StreetClock.dayKey(env.now) { return nil }
        if DayCloseEngine.unclosedYesterday(env: env, context: context)?.dayKey == dayKey { return nil }
        let period = PeriodEngine.range(containing: env.now, billingDay: env.billingDay)
        if let date = StreetClock.date(fromDayKey: dayKey), period.contains(date),
           LedgerHomeModel.day(dayKey, context: context, now: env.now, billingDay: env.billingDay, home: env.homeCurrency) != nil {
            return nil
        }
        // 开街之前的日子单说开街是哪天（这一期里开街之前的静噪格也走这句：说「只收这一期」反倒对不上）。
        if let opened = env.firstOpenAt.map({ StreetClock.dayKey($0) }), dayKey < opened {
            return AssistantWriteToolsChatCopy.dayCloseBeforeOpening(opened, lang)
        }
        return AssistantWriteToolsChatCopy.dayCloseNotByHand(dayKey, periodFrom: StreetClock.dayKey(period.lowerBound), lang)
    }

    /// 收摊引擎读的环境，「现在」换成调用现场的那一刻（单测 / 无界面入口钉得住；生产就是现在）。
    static func env(now: Date) -> PeriodEngine.Env {
        var env = PeriodEngine.Env.current
        env.now = now
        return env
    }

    /// 那天去了哪几家店（店里的小票，按先后去重；稿图 91「去了 咖啡 · 日用 · 出行」）。
    static func shops(dayKey: String, context: ModelContext, lang: String) -> [String] {
        guard let start = StreetClock.date(fromDayKey: dayKey) else { return [] }
        let rows = PeriodEngine.spendingReceipts(from: start, to: DayCloseEngine.nextDay(after: start), context: context)
        var seen = Set<String>()
        var out: [String] = []
        for tx in rows.sorted(by: { $0.date < $1.date }) where ReceiptRules.isShopReceipt(tx) {
            let name = ShopNaming.displayName(canonical: tx.category, lang: lang)
            if seen.insert(name).inserted { out.append(name) }
        }
        return out
    }
}
