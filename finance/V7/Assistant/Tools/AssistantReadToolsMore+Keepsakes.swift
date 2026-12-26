//
//  AssistantReadToolsMore+Keepsakes.swift
//  finance · v7 AI 接口批 · get_tax_box / get_warranties / get_rewards（单元 B4；规格 1573–1689 行）
//
//  · get_tax_box：鞋盒（65）—— `StickerEngine.shoebox(taxYear:)` / `totals` / `shopSubtotals` / `shoeboxSummary`（「还有 N 个月」）。
//    ⭐ 税年是英国口径（4 月 6 日起到次年 4 月 5 日，不可改）：`tax_year` = 起始那一年（2026 = 2026/27），默认现在这个税年；⛔ 不按自然年回答。
//  · get_warranties：保修柜（67）—— `StickerEngine.warranties` / `archivedWarranties` / `warrantyTotals` / `isDueSoon` / `daysLeft`。
//    价钱合计叫 `active_value`：它是在保物品的全部（保修柜页眉那一个数），不管列的是哪一档（第四轮 W2，审查清单 B10-2：原来叫 `value`，
//    跟在「过保的」「快到期的」列表旁边，读起来像是那几件的合计）。
//  · get_rewards：章、封、告示、街上的东西 —— `StampEngine` / `ItemsEngine` / `BulletinEngine.posters`（告示页 09 的整块板）。
//    「今天的章」按日历日数（`StreetClock.dayKey`，F1：一天 0:00–24:00），同街区首页「今天」那一格。
//

import Foundation
import SwiftData

// MARK: - get_tax_box

struct AssistantToolGetTaxBox: AssistantTool {
    static let toolName = AssistantToolName.getTaxBox
    var name: AssistantToolName { Self.toolName }

    enum Only: String { case claim, online }

    static let maxRows = 3
    static let maxShops = 3

    /// 起始年的合理范围（防模型写 26 / 202）。
    static let validYears = 2000...2100

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        if let bad = AssistantNumbers.requireObject(input, lang) { return bad }
        let only: Only?
        switch AssistantMore.choice(input, "only", Only.self, lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let o): only = o
        }
        let limit: Int
        switch AssistantMore.limit(input, defaultRows: AssistantLimits.readDefaultRows, maxRows: Self.maxRows, lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let n): limit = n
        }
        var year: Int?
        if let raw = input["tax_year"] {
            guard let y = raw.intValue, Self.validYears.contains(y) else {
                return AssistantMore.invalid("tax_year 要是税年的起始年，比如 2026 就是 2026/27。",
                                             "tax_year must be the start year of the tax year, e.g. 2026 for 2026/27.", lang)
            }
            year = y
        }
        // 要得多（给的 `limit` 比默认 3 行大）= 要的是小票：放不下时先裁按店前三与报税备注。看的是**给的**数、不是钳过的数
        // （W2 把上限钳到 3 行之后，钳过的 `limit > 3` 永远不成立了；给 3 或不给照旧先保按店前三）。
        let rowsFirst = (input["limit"]?.intValue ?? AssistantLimits.readDefaultRows) > AssistantLimits.readDefaultRows
        let value = AssistantNumbers.reading(at: ctx.now) { Self.build(year: year, only: only, limit: limit, rowsFirst: rowsFirst, ctx: ctx) }
        return .ok(value)
    }

    /// 鞋盒里每一张都贴着「税」：行里的 `tags` 不再重复写它（别的标记照写；只剩它就整格不出）。
    /// 第四轮 W2（审查清单 B9 的行数上限）：每行省 15 个字符（`,"tags":["tax"]`），平常长短的行 500 字符里放得下 3 行（`AIW2ReadFixTests` 量的）。
    static func withoutTaxTag(_ row: AssistantJSON) -> AssistantJSON {
        guard case .object(var o) = row, let tags = o["tags"]?.arrayValue else { return row }
        let rest = tags.filter { $0.stringValue != SearchEngine.Mark.tax.rawValue }
        o["tags"] = rest.isEmpty ? nil : .array(rest)
        return .object(o)
    }

    /// 「2026/27」（规格的写法；鞋盒页印的是「2026 / 27」）。
    static func label(_ year: Int) -> String { String(format: "%d/%02d", year, (year + 1) % 100) }

    @MainActor
    static func build(year askedYear: Int?, only: Only?, limit: Int, rowsFirst: Bool = false, ctx: AssistantToolContext) -> AssistantJSON {
        let context = ctx.modelContext
        let lang = ctx.lang
        let home = E2Ledger.homeCurrency
        let year = askedYear ?? StickerEngine.currentTaxYear(now: ctx.now)
        let summary = StickerEngine.shoeboxSummary(taxYear: year, context: context, now: ctx.now)
        // 筛完的小票（鞋盒页「只看 · 报销过 / 线上」同一个判据）。
        let all = StickerEngine.shoebox(taxYear: year, context: context)
        let rows = all.filter { tx in
            switch only {
            case .claim?: return tx.isClaim
            case .online?: return tx.isOnline
            case nil: return true
            }
        }
        var totals = StickerEngine.totals(rows).map { (cur: $0.currency, total: $0.total, n: Int?.none) }
        if totals.isEmpty { totals = [(home, 0, nil)] }
        let shops: [AssistantJSON] = StickerEngine.shopSubtotals(rows).prefix(maxShops).map { s in
            ["shop": .string(AssistantMore.clip(ShopNaming.displayName(canonical: s.shop, lang: lang))),
             "cur": .string(s.currency), "total": AssistantNumbers.money(s.total, s.currency), "count": .number(Double(s.count))]
        }
        let range = StickerEngine.taxYearRange(year)
        let ids = AssistantShortID.unique(rows.prefix(limit).map(\.id), context: context)
        let rowJSON: [AssistantJSON] = rows.prefix(limit).map { tx in
            var json = Self.withoutTaxTag(AssistantRow.json(tx, lang: lang, shortID: ids[tx.id]))
            if case .object(var o) = json, let note = tx.taxNote.map({ AssistantRow.clip($0, AssistantRow.noteListLimit) }), !note.isEmpty {
                o["tax_note"] = .string(note)
                json = .object(o)
            }
            return json
        }
        let monthsLeft: AssistantJSON? = ctx.now < range.upperBound ? .number(Double(summary.monthsLeft)) : nil
        // 要得多（limit > 默认）时小票比「按店前三」要紧：先裁按店、报税备注，最后才少给小票。
        var shownRows = rowJSON, shownShops = shops, withNotes = true
        let bare: [AssistantJSON] = rows.prefix(limit).map { Self.withoutTaxTag(AssistantRow.json($0, lang: lang, shortID: ids[$0.id])) }
        return AssistantNumbers.fit(Self.toolName.maxResultChars, make: {
            .compact([("tax_year", .string(label(year))),
                      ("range", ["from": AssistantMore.day(range.lowerBound), "to": AssistantMore.day(range.upperBound.addingTimeInterval(-1))]),
                      ("count", .number(Double(rows.count))),
                      ("totals", AssistantMore.totals(totals)),
                      ("by_shop", .array(shownShops)), ("rows", .array(withNotes ? shownRows : Array(bare.prefix(shownRows.count)))),
                      ("more", rows.count > shownRows.count ? .bool(true) : nil),
                      ("months_left", monthsLeft)])
        }, trim: {
            if rowsFirst {
                if !shownShops.isEmpty { shownShops.removeLast(); return true }
                if withNotes { withNotes = false; return true }
            }
            if !shownRows.isEmpty { shownRows.removeLast(); return true }
            if !shownShops.isEmpty { shownShops.removeLast(); return true }
            return false
        })
    }
}

// MARK: - get_warranties

struct AssistantToolGetWarranties: AssistantTool {
    static let toolName = AssistantToolName.getWarranties
    var name: AssistantToolName { Self.toolName }

    enum Status: String { case active, dueSoon = "due_soon", archived }

    static let maxRows = 3

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        if let bad = AssistantNumbers.requireObject(input, lang) { return bad }
        let status: Status
        switch AssistantMore.choice(input, "status", Status.self, lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let s): status = s ?? .active
        }
        let limit: Int
        switch AssistantMore.limit(input, defaultRows: AssistantLimits.readDefaultRows, maxRows: Self.maxRows, lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let n): limit = n
        }
        let value = AssistantNumbers.reading(at: ctx.now) { Self.build(status: status, limit: limit, ctx: ctx) }
        return .ok(value)
    }

    @MainActor
    static func build(status: Status, limit: Int, ctx: AssistantToolContext) -> AssistantJSON {
        let context = ctx.modelContext
        let now = ctx.now
        let active = StickerEngine.warranties(context: context)
        let archived = StickerEngine.archivedWarranties(context: context)
        let dueSoon = active.filter { StickerEngine.isDueSoon($0, now: now) }
        let value = StickerEngine.warrantyTotals(context: context).map { (cur: $0.currency, total: $0.total, n: Int?.none) }
        let list: [WarrantyItem]
        switch status {
        case .active: list = active
        case .dueSoon: list = dueSoon
        case .archived: list = archived
        }
        let allIDs = (active + archived).map(\.id)
        let ids = AssistantShortID.short(list.prefix(limit).map(\.id), among: allIDs)
        let txIDs = AssistantShortID.unique(list.prefix(limit).compactMap(\.transactionID), context: context)
        func row(_ w: WarrantyItem) -> AssistantJSON {
            .compact([("id", .string(ids[w.id] ?? AssistantShortID.short(w.id))),
                      ("name", .string(AssistantMore.clip(w.name))),
                      ("until", AssistantMore.day(w.until)),
                      ("days_left", status == .archived ? nil : .number(Double(StickerEngine.daysLeft(w, now: now)))),
                      ("receipt_id", w.transactionID.map { .string(txIDs[$0] ?? AssistantShortID.short($0)) })])
        }
        var shown = Array(list.prefix(limit))
        return AssistantNumbers.fit(Self.toolName.maxResultChars, make: {
            .compact([("active", .number(Double(active.count))), ("due_soon", .number(Double(dueSoon.count))),
                      ("archived", .number(Double(archived.count))),
                      ("active_value", AssistantMore.totals(value)),
                      ("rows", .array(shown.map(row))),
                      ("more", list.count > shown.count ? .bool(true) : nil)])
        }, trim: {
            guard !shown.isEmpty else { return false }
            shown.removeLast()
            return true
        })
    }
}

// MARK: - get_rewards

struct AssistantToolGetRewards: AssistantTool {
    static let toolName = AssistantToolName.getRewards
    var name: AssistantToolName { Self.toolName }

    enum Section: String { case all, stamps, board, items }

    static let maxBoard = 6

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        if let bad = AssistantNumbers.requireObject(input, lang) { return bad }
        let section: Section
        switch AssistantMore.choice(input, "section", Section.self, lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let s): section = s ?? .all
        }
        let value = AssistantNumbers.reading(at: ctx.now) { Self.build(section: section, ctx: ctx) }
        return .ok(value)
    }

    @MainActor
    static func build(section: Section, ctx: AssistantToolContext) -> AssistantJSON {
        let context = ctx.modelContext
        let lang = ctx.lang
        let wantsStamps = section == .all || section == .stamps
        let wantsBoard = section == .all || section == .board
        let wantsItems = section == .all || section == .items

        var pairs: [(String, AssistantJSON?)] = []
        if wantsStamps {
            pairs.append(("stamps", .number(Double(StampEngine.stampCount(context: context)))))
            pairs.append(("seals", .number(Double(StampEngine.sealCount(context: context)))))
            pairs.append(("today_stamps", .number(Double(StampEngine.stampCount(dayKey: StreetClock.dayKey(ctx.now), context: context)))))
        }
        // 下一件：章的里程碑（街上的东西页页眉「下一件 唱片 1,600 章 · 还差 282」）。
        if wantsStamps || wantsItems, let next = ItemsEngine.nextMilestone(context: context, kind: .stamps) {
            pairs.append(("next", ["item": .string(next.item.name(lang: lang)), "kind": .string("stamps"),
                                   "remaining": .number(Double(next.remaining))]))
        }
        var posters: [BulletinPoster] = []
        if wantsBoard {
            posters = Array(BulletinEngine.posters(context: context, env: BulletinEngine.Env.current.at(ctx.now)).prefix(maxBoard))
        }
        if wantsItems {
            let c = ItemsEngine.collected(context: context, now: ctx.now)
            pairs.append(("items", ["have": .number(Double(c.have)), "total": .number(Double(c.total))]))
        }
        func board(_ n: Int) -> AssistantJSON {
            .array(posters.prefix(n).map { p in
                AssistantJSON.compact([("title", .string(AssistantMore.clip(p.title(lang: lang), 40))), ("progress", .number(Double(p.progress))),
                 ("target", .number(Double(p.goal))), ("done", p.isDone ? .bool(true) : nil)])
            })
        }
        var shown = posters.count
        return AssistantNumbers.fit(Self.toolName.maxResultChars, make: {
            var all = pairs
            all.append(("board", board(shown)))
            return .compact(all)
        }, trim: {
            guard shown > 0 else { return false }
            shown -= 1
            return true
        })
    }
}
