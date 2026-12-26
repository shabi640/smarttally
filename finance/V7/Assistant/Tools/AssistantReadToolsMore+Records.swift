//
//  AssistantReadToolsMore+Records.swift
//  finance · v7 AI 接口批 · get_history / get_settings（单元 B4；规格 1479–1572 行）
//
//  · get_history：回执页（52）—— 不筛的时候 = `HistoryEngine.filter(actor: nil, limit: 20)`（页面只显示最近 20 条、不含「撤销了 …」那种）；
//    `HistoryEngine.canUndo`（每一行的「撤销」能不能点）。按小票（`receipt`）或按人（`actor`）看都在留着的最近 200 条里找（`visible(limit: 200)`），
//    先筛再截行（第四轮 W2，审查清单 B9：原来按人是在页面那 20 条里筛，掌柜改完之后手记了 20 多笔，再问就成了「掌柜没改过」）。
//    更早的查不到：列表满了（20 / 200 条）时多给一格 `window`，让模型照实说「只留最近 N 条」。
//    `limit` 的上限 = 平常长短的标题在 450 字符里放得下的行数（`maxRows`，量法见 W2-NOTES），说明里写的是同一个数。
//    快捷指令、Siri、Apple Pay 记的账不写回执，这里找不到它们（规格「不许做的」，写在工具说明里，不在返回里重复）。
//  · get_settings：设置页（16）上有的开关与币种 / 结账日 —— `StreetSettings`。⛔ 不返回 1.0 留下、v7 没有界面的键（App 锁、金额模糊、≈ 开关、行密度 …），
//    ⛔ 不返回联网同意以外的内部开关。掌柜现在联没联网（`keeper_online`：同意了联网且订阅着，第三轮 S1）如实给：用户问「掌柜联网了吗」要答得出；任何接口都改不了它（改它只在设置页）。
//

import Foundation
import SwiftData

// MARK: - get_history

struct AssistantToolGetHistory: AssistantTool {
    static let toolName = AssistantToolName.getHistory
    var name: AssistantToolName { Self.toolName }

    enum Actor: String { case keeper, me, auto }

    /// 回执页只显示这么多条；回执表本身留这么多条（`HistoryEngine.trim` 的默认值）。
    static let pageWindow = HistoryModel.limit
    static let keptWindow = 200
    static let maxRows = 3

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        if let bad = AssistantNumbers.requireObject(input, lang) { return bad }
        let actor: Actor?
        switch AssistantMore.choice(input, "actor", Actor.self, lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let a): actor = a
        }
        let limit: Int
        switch AssistantMore.limit(input, defaultRows: AssistantLimits.readDefaultRows, maxRows: Self.maxRows, lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let n): limit = n
        }
        let receipt: String?
        switch AssistantMore.text(input, "receipt", lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let t): receipt = t
        }
        var target: UUID?
        if let receipt {
            switch Self.resolveReceipt(receipt, ctx: ctx) {
            case .failure(let e): return .failed(e)
            case .success(let id): target = id
            }
        }
        let value = AssistantNumbers.reading(at: ctx.now) { Self.build(actor: actor, receipt: target, limit: limit, ctx: ctx) }
        return .ok(value)
    }

    /// 小票 id → 小票的 UUID。小票已经删了也能查它的回执（回执里留着它的 id）：库里找不到小票时，在最近 200 条回执涉及的 id 里认前缀。
    @MainActor
    static func resolveReceipt(_ text: String, ctx: AssistantToolContext) -> Result<UUID, AssistantToolError> {
        switch AssistantShortID.receipt(text, ctx: ctx) {
        case .success(let t): return .success(t.id)
        case .failure(let e):
            guard e.code == .notFound else { return .failure(e) }
            let touched = Set(HistoryEngine.visible(limit: keptWindow, context: ctx.modelContext).flatMap(\.entityIDs))
            let hits = touched.filter { AssistantShortID.matches(text, $0) }
            if hits.count == 1, let only = hits.first { return .success(only) }
            return .failure(e)
        }
    }

    @MainActor
    static func build(actor: Actor?, receipt: UUID?, limit: Int, ctx: AssistantToolContext) -> AssistantJSON {
        let context = ctx.modelContext
        let lang = ctx.lang
        let wide = receipt != nil || actor != nil
        let window = wide ? keptWindow : pageWindow
        let pool = wide
            ? HistoryEngine.visible(limit: keptWindow, context: context)
            : HistoryEngine.filter(actor: nil, limit: pageWindow, context: context)
        let windowFull = pool.count >= window
        var base = pool
        if let receipt { base = pool.filter { $0.entityIDs.contains(receipt) } }
        if let actor { base = base.filter { $0.actor == actor.rawValue } }
        func row(_ r: ChangeRecord) -> AssistantJSON {
            .compact([("record_id", .string(AssistantRecordRef.short(r.id))),
                      ("title", .string(AssistantMore.clip(L(zh: r.titleZh, en: r.titleEn, lang), 60))),
                      ("at", .string(AssistantPresenter.stamp(r.at))),
                      ("actor", .string(r.actor)),
                      ("undoable", .bool(HistoryEngine.canUndo(r, context: context))),
                      ("undone", r.undoneAt != nil ? .bool(true) : nil)])
        }
        var shown = Array(base.prefix(limit))
        return AssistantNumbers.fit(Self.toolName.maxResultChars, make: {
            .compact([("count", .number(Double(base.count))),
                      ("rows", .array(shown.map(row))),
                      ("more", base.count > shown.count ? .bool(true) : nil),
                      ("window", windowFull ? .number(Double(window)) : nil)])
        }, trim: {
            guard !shown.isEmpty else { return false }
            shown.removeLast()
            return true
        })
    }
}

// MARK: - get_settings

struct AssistantToolGetSettings: AssistantTool {
    static let toolName = AssistantToolName.getSettings
    var name: AssistantToolName { Self.toolName }

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        if let bad = AssistantNumbers.requireObject(input, ctx.lang) { return bad }
        return .ok(Self.json(ctx: ctx))
    }

    @MainActor
    static func json(ctx: AssistantToolContext) -> AssistantJSON {
        .compact([("home_cur", .string(E2Ledger.homeCurrency)),
                  ("billing_day", .number(Double(StreetSettings.billingDay))),
                  ("close_reminder", .bool(StreetSettings.closeReminderOn)),
                  ("sound", .bool(StreetSettings.soundOn)),
                  ("location_on_receipts", .bool(StreetSettings.locationOnReceipts)),
                  ("late_entry_stamps", .bool(StreetSettings.lateEntryStamps)),
                  ("board_weekly", .bool(StreetSettings.boardWeeklyRefreshOn)),
                  ("language", .string(ctx.lang.hasPrefix("zh") ? "zh" : "en")),
                  ("since", StreetSettings.firstOpenAt.map(AssistantMore.day)),
                  ("keeper_online", .bool(AssistantBrainPolicy.keeperOnline))])
    }
}
