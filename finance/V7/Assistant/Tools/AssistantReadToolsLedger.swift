//
//  AssistantReadToolsLedger.swift
//  finance · v7 AI 接口批 · 读取：小票这一侧 3 个（单元 B2；规格 §5.3）
//
//  find_receipts · get_receipt（P0）/ get_day（P2）
//  B2 同时拥有小票查询的地基：`Core/AssistantRows.swift`、`Core/AssistantFilter.swift`、`SearchEngine` 的日期范围与资金类型两维、
//  搜索页带筛选打开（`SearchModel` / `SearchPage`）。
//  三个接口都只读：⛔ 不写库、不发事件、不调收摊 / 补打账单 / `generateIfDue` 这类会写的函数。
//

import Foundation
import SwiftData

@MainActor
enum AssistantReadToolsLedger {
    static var tools: [any AssistantTool] {
        AssistantHarmlessExtras.wrap(AssistantReadGate.wrap([AssistantToolFindReceipts(), AssistantToolGetReceipt(), AssistantToolGetDay()]))
    }
}

// MARK: - 无害的多余写法

/// 定义外、但意思明确又无害的两种写法，先拿掉再过门、照常办（第四轮 W2，对方第一步审计 T6：3,095 次工具调用里 10 次被门回 `invalid`、
/// 白走一轮，几乎都是这两种）：
/// · `find_receipts.fields` 里点名一行本来就总有的格（`id` / `date` / `merchant` / `amount` / `cur` / `shop`，`AssistantRow.json` 的默认行）；
/// · `show_receipts` 带 `limit`（答案卡本来就是 3 行、就地展开到 20，没有这一格）。
/// 只拿掉这两种；别的定义外的键、枚举外的取值（含 `fields` 里真不认识的）照旧由 `AssistantReadGate` 回 `invalid`。
@MainActor
struct AssistantHarmlessExtras: AssistantTool {
    let inner: any AssistantTool
    var name: AssistantToolName { inner.name }

    /// 一行本来就总有的格。
    static let alwaysPresentFields: Set<String> = ["id", "date", "merchant", "amount", "cur", "shop"]

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        await inner.call(Self.clean(input, for: name), ctx)
    }

    /// 拿掉那两种写法；没有就原样（同一个值）。
    static func clean(_ input: AssistantJSON, for name: AssistantToolName) -> AssistantJSON {
        guard case .object(var fields) = input else { return input }
        switch name {
        case .findReceipts:
            guard let list = fields["fields"]?.arrayValue else { return input }
            let kept = list.filter { item in !(item.stringValue.map { alwaysPresentFields.contains($0) } ?? false) }
            guard kept.count != list.count else { return input }
            fields["fields"] = kept.isEmpty ? nil : .array(kept)
        case .showReceipts:
            guard fields["limit"] != nil else { return input }
            fields["limit"] = nil
        default:
            return input
        }
        return .object(fields)
    }

    /// 只套 `find_receipts` 与 `show_receipts` 两个，套在门外面（先拿掉、再过门）。
    static func wrap(_ tools: [any AssistantTool]) -> [any AssistantTool] {
        tools.map { tool in
            switch tool.name {
            case .findReceipts, .showReceipts: return AssistantHarmlessExtras(inner: tool)
            default: return tool
            }
        }
    }
}

// MARK: - find_receipts

/// 找小票：给模型看的，默认 3 行（规格 1042–1109 行）。
/// · 筛选参数照 `AssistantFilter.parse`；`limit` 0–20（默认 3，超过按 20，0 = 只要张数和合计）；`fields` 点名附加格；`sort` 三种。
/// · `tags_all`（第四轮 W8 · 对方第一步审计 T5「只看报销过的报税小票」）：这几个标记都要有（`tags` 是任一）；判定在 `AssistantReceiptQuery.narrowed`，
///   cursor / handle 里存的是同一份筛选（交给 `show_receipts` 的 handle 列出来的也是「都要有」的那几张）。
/// · `cursor` = `<handle>:<已经给过的行数>`（例 `h_003:3`）：给了就沿用那次的筛选与排序，别的筛选参数不看；handle 过期回 `expired`。
/// · 返回守字符上限：`limit ≤ 3` 时 500、否则 2,000（规格「默认 500；limit=20 时约 2,000」）；超了从末尾少给几行，`more` / `cursor` 跟着变。
struct AssistantToolFindReceipts: AssistantTool {
    let name = AssistantToolName.findReceipts

    /// 默认那一档（`limit ≤ 3`）的上限。
    static let defaultCharLimit = 500

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        guard input.objectValue != nil else { return .failed(AssistantToolError(.invalid, L("入参要是一个对象。", "Input must be an object.", ctx.lang))) }

        // 一页几行 · 附加格
        var limit = AssistantLimits.readDefaultRows
        if let raw = input["limit"] {
            guard let n = raw.intValue, n >= 0 else {
                return .failed(AssistantToolError(.invalid, L("limit 要是 0 到 20 的整数。", "limit must be a whole number from 0 to 20.", ctx.lang)))
            }
            limit = min(n, AssistantLimits.readMaxRows)
        }
        var fields: Set<AssistantRow.Field> = []
        if let raw = input["fields"] {
            guard let list = raw.arrayValue else {
                return .failed(AssistantToolError(.invalid, L("fields 要是一组取值。", "fields must be an array.", ctx.lang)))
            }
            for item in list {
                guard let s = item.stringValue, let f = AssistantRow.Field(rawValue: s) else {
                    return .failed(AssistantToolError(.invalid, L("fields 里有不认识的取值。", "fields has a value that isn't allowed.", ctx.lang)))
                }
                fields.insert(f)
            }
        }

        // 筛选：翻页沿用那次的，否则现解析一份
        let filter: AssistantFilter
        let handle: String
        var offset = 0
        if let raw = input["cursor"] {
            guard let page = Self.parseCursor(raw.stringValue) else {
                return .failed(AssistantToolError(.invalid, L("cursor 不认识，用上一页返回的那个。", "Unknown cursor; pass the one from the previous page.", ctx.lang)))
            }
            guard let base = ctx.services.handles.get(page.handle, now: ctx.now) else {
                return .failed(AssistantToolError(.expired, L("那次查询过期了，条件再说一遍。", "That lookup has expired; give the filter again.", ctx.lang)))
            }
            filter = base
            handle = page.handle
            offset = page.offset
        } else {
            switch AssistantFilter.parse(input, ctx: ctx) {
            case .failure(let e): return .failed(e)
            case .success(let f):
                filter = f
                handle = ctx.services.handles.put(f, now: ctx.now)
            }
        }

        let hits = AssistantReceiptQuery.run(filter, ctx: ctx)
        let page = Array(hits.rows.dropFirst(offset).prefix(limit))
        var rows = AssistantRow.json(page, lang: ctx.lang, fields: fields)
        let cap = limit <= AssistantLimits.readDefaultRows ? Self.defaultCharLimit : name.maxResultChars
        var split = hits.byDirJSON
        var result = Self.result(hits: hits, rows: rows, offset: offset, handle: handle, byDir: split)
        // 超了先从末尾少给行；剩到前 3 行（默认那一档）还放不下时先去掉 `by_dir`（张数和净额永远在），再接着少给行。
        let keep = min(rows.count, AssistantLimits.readDefaultRows)
        while result.renderedCount > cap {
            if rows.count > keep { rows.removeLast() } else if split != nil { split = nil } else if !rows.isEmpty { rows.removeLast() } else { break }
            result = Self.result(hits: hits, rows: rows, offset: offset, handle: handle, byDir: split)
        }
        return .ok(result)
    }

    /// `by_dir`：命中的全部行（不只这一页）两个方向都有时，按方向拆开的合计（A6；`AssistantReceiptHits.byDir`）。
    static func result(hits: AssistantReceiptHits, rows: [AssistantJSON], offset: Int, handle: String,
                       byDir: AssistantJSON? = nil) -> AssistantJSON {
        let shown = offset + rows.count
        let more = shown < hits.count
        return .compact([
            ("count", .number(Double(hits.count))),
            ("totals", .array(hits.totals.map(\.json))),
            ("by_dir", byDir),
            ("basis", .string(AssistantBasis.searchNet.rawValue)),
            ("rows", .array(rows)),
            ("more", .bool(more)),
            ("cursor", more ? .string("\(handle):\(shown)") : nil),
            ("handle", .string(handle)),
        ])
    }

    /// `h_003:3` → (h_003, 3)。
    static func parseCursor(_ text: String?) -> (handle: String, offset: Int)? {
        guard let text else { return nil }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].hasPrefix("h_"), let n = Int(parts[1]), n >= 0 else { return nil }
        return (String(parts[0]), n)
    }
}

// MARK: - get_receipt

/// 一张小票的全部非空字段（规格 1162–1210 行）：`receipt` = 行 + time / source / late / warranty_until / tax_note / place / card；
/// AA 的那张带 `aa{paid_by, dir, people?, total?, debts[{who, amount, left, repaid?, settled?}]}`（第四轮 W2 补了谁付的、方向、还剩多少，
/// W8 补了已还多少，见 `aa(_:ctx:)`）；
/// 碰过它的最近一条回执 `last_change{record_id, title, undoable}`。
/// · 指认：`id`（短 id / 完整 UUID）或 `ref: last | on_screen`；都没给 `invalid`。
/// · 上限 500 字符：放不下时依次把备注截短、去掉欠条明细只留人数、去掉地点 / 卡 / 报税备注。
struct AssistantToolGetReceipt: AssistantTool {
    let name = AssistantToolName.getReceipt

    /// 欠条最多列几张（多的看 `people`）。
    static let debtsShown = 3

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        guard let target = AssistantTargets.receipt(input, ctx: ctx) else {
            return .failed(AssistantToolError(.invalid, L("要给 id 或 ref（last / on_screen）。", "Give id or ref (last / on_screen).", ctx.lang)))
        }
        let t: Transaction
        switch target {
        case .failure(let e): return .failed(e)
        case .success(let hit): t = hit
        }
        let shortID = AssistantShortID.unique([t.id], context: ctx.modelContext)[t.id] ?? AssistantShortID.short(t.id)
        let aa = Self.aa(t, ctx: ctx)
        let lastChange = Self.lastChange(t, ctx: ctx)
        for level in 0...3 {
            let value = AssistantJSON.compact([
                ("receipt", Self.receipt(t, shortID: shortID, ctx: ctx, level: level)),
                ("aa", level >= 2 ? aa.map(Self.peopleOnly) : aa),
                ("last_change", lastChange),
            ])
            if value.renderedCount <= name.maxResultChars || level == 3 { return .ok(value) }
        }
        return .failed(AssistantToolError(.unavailable, AssistantShortID.notFoundLine(ctx.lang)))
    }

    /// `level`：0 = 全的；1 = 备注截到列表那一档；2 = 同上（欠条只留人数）；3 = 再去掉地点 / 卡 / 报税备注。
    /// 地点名（`place`）、付款卡名（`card`）有就给、空的不出（RULINGS F2-7；截法同 `AssistantRow`）；经纬度不出。
    @MainActor
    static func receipt(_ t: Transaction, shortID: String, ctx: AssistantToolContext, level: Int) -> AssistantJSON {
        var fields: Set<AssistantRow.Field> = level == 0 ? [.note, .time, .source] : [.time, .source]
        if level < 3 { fields.formUnion([.place, .card]) }
        var obj = AssistantRow.json(t, lang: ctx.lang, shortID: shortID, fields: fields).objectValue ?? [:]
        if t.isLateEntry { obj["late"] = .bool(true) }
        if let until = t.warrantyUntil { obj["warranty_until"] = .string(StreetClock.dayKey(until)) }
        if level < 3 {
            let tax = AssistantRow.clip(t.taxNote, 60)
            if !tax.isEmpty { obj["tax_note"] = .string(tax) }
        }
        return .object(obj)
    }

    /// AA：我的那份上挂着的欠条（`IOUEngine.splitDebts`），第四轮 W2（审查清单 A6-2）起写清谁欠谁、还剩多少：
    /// `{paid_by, dir, people?, total?, debts[{who, amount, left, settled?}], more_debts?}`。
    /// · `paid_by`：`"me"`（我付的，欠条都是别人欠我）或付钱那人的名字（别人付的：一张我欠他的欠条）—— 与 `propose_receipt.aa.paid_by` 同一个写法；
    /// · `dir`：这些欠条谁欠谁，`owed_to_me` / `i_owe`（看欠条的符号）。一张 AA 的欠条只会是同一个方向（我付的全是别人欠我，
    ///   别人付的只有一张我欠他的），写在 AA 这一层省得每张重复；万一两个方向都有，就逐张写在欠条上；
    /// · `people`：我付的 = 欠条数 + 1；别人付的只在说过人数时有（`OwedShareFacts`，存在我那张上），`total` 同理（一共多少）；
    /// · 每张欠条：`amount` = 原额（正数），`left` = 还剩多少（钱庄页那一套：`IOUEngine.allRows` 的剩余，结清 = 0），
    ///   `repaid` = 已经还了多少（第四轮 W8，总控追加：`IOURow.repaid` = 原额 − 还剩，欠条弹层那句「还了 £10」同一个数；一分没还的不出 ——
    ///   对方实测模型会自己拿 24 − 14 减出「已还 £10」），结清了才出 `settled: true`。与 `get_bank` 的行同一个键。
    /// 原来只给带符号的 `amount`（别人付的是 −24）、没有方向和还剩多少。
    @MainActor
    static func aa(_ t: Transaction, ctx: AssistantToolContext) -> AssistantJSON? {
        guard t.isAA else { return nil }
        let debts = IOUEngine.splitDebts(of: t.id, context: ctx.modelContext)
        guard !debts.isEmpty else { return nil }
        let payerIsMe = debts.allSatisfy { $0.amount > 0 }
        let payer = payerIsMe ? nil : debts.first { $0.amount < 0 }?.merchant
        let dirs = Set(debts.map { $0.amount > 0 ? "owed_to_me" : "i_owe" })
        let sharedDir = dirs.count == 1 ? dirs.first : nil
        let book = Dictionary(IOUEngine.allRows(context: ctx.modelContext).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let facts = payerIsMe ? nil : IOUEngine.owedShare(of: t, context: ctx.modelContext)?.facts
        let rows: [AssistantJSON] = debts.prefix(debtsShown).map { d in
            let cur = d.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let row = book[d.id]
            let settled = row.map { $0.settledAt != nil } ?? (d.settledAt != nil)
            return .compact([("who", .string(AssistantRow.clip(d.merchant, 16))),
                             ("dir", sharedDir == nil ? .string(d.amount > 0 ? "owed_to_me" : "i_owe") : nil),
                             ("amount", .number(MoneyRounding.round(row?.original ?? abs(d.amount), to: cur))),
                             ("left", .number(MoneyRounding.round(row?.amount ?? (settled ? 0 : abs(d.amount)), to: cur))),
                             ("repaid", row.flatMap(AssistantToolGetBank.repaidJSON)),
                             ("settled", settled ? .bool(true) : nil)])
        }
        let cur = t.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return .compact([("paid_by", .string(payerIsMe ? "me" : AssistantRow.clip(payer, 16))),
                         ("dir", sharedDir.map(AssistantJSON.string)),
                         ("people", payerIsMe ? .number(Double(debts.count + 1)) : facts.map { .number(Double($0.people)) }),
                         ("total", facts.map { .number(MoneyRounding.round($0.total, to: cur)) }),
                         ("debts", .array(rows)),
                         ("more_debts", debts.count > debtsShown ? .number(Double(debts.count - debtsShown)) : nil)])
    }

    /// 放不下时 AA 只留谁付的、方向、人数和欠条张数。
    static func peopleOnly(_ aa: AssistantJSON) -> AssistantJSON {
        let n = (aa["debts"]?.arrayValue?.count ?? 0) + (aa["more_debts"]?.intValue ?? 0)
        return .compact([("paid_by", aa["paid_by"]), ("dir", aa["dir"]), ("people", aa["people"]), ("debts_count", .number(Double(n)))])
    }

    /// 碰过这张小票的最近一条回执（含撤不了的、已撤销的）；`undoable` = `HistoryEngine.canUndo(_:context:)` ——
    /// 与 `get_history` 的 `undoable`、52 屏那一列、按下去时的判定同一个函数（FX-E；原来只看结构，撞了车也说能撤）。
    @MainActor
    static func lastChange(_ t: Transaction, ctx: AssistantToolContext) -> AssistantJSON? {
        guard let record = HistoryEngine.recent(limit: 200, context: ctx.modelContext).first(where: { $0.entityIDs.contains(t.id) }) else { return nil }
        return .compact([("record_id", .string(AssistantShortID.record(record.id))),
                         ("title", .string(AssistantRow.clip(L(zh: record.titleZh, en: record.titleEn, ctx.lang), 40))),
                         ("undoable", .bool(HistoryEngine.canUndo(record, context: ctx.modelContext)))])
    }
}

// MARK: - get_day

/// 某一天的状态（规格 1110–1161 行）：收没收摊、张数与合计、章、路线；`missed: true` 改为返回本期漏收的日子（≤10 个）。
/// · `date`：`YYYY-MM-DD` | `today` | `yesterday`（一律按日历日，F1；`business_today` 不再认，给了 = `invalid`）。返回的 `basis` 恒为 `calendar`。
/// · 那一天的数全部出自 A2 的 `KeeperCardDataBuilder.day`（与「某一天的卡」同一份，⛔ 不另算）。
/// · `missed`：本期（按结账日）从期首（晚于第一次开街就从开街那天）到昨天（日历）为止，没收摊的日子（有小票没收 / 没登记都算），最近的 10 个，按日子先后。
struct AssistantToolGetDay: AssistantTool {
    let name = AssistantToolName.getDay

    static let missedLimit = 10

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        var missed = false
        if let raw = input["missed"] {
            guard let b = raw.boolValue else {
                return .failed(AssistantToolError(.invalid, L("missed 要是 true 或 false。", "missed must be true or false.", ctx.lang)))
            }
            missed = b
        }
        if missed { return .ok(Self.missedDays(ctx: ctx)) }

        guard let raw = input["date"]?.stringValue, let day = Self.resolve(raw, now: ctx.now) else {
            return .failed(AssistantToolError(.invalid, L("date 要写成 2026-11-08，或 today / yesterday。",
                                                          "date must be like 2026-11-08, or today / yesterday.", ctx.lang)))
        }
        guard let data = KeeperCardDataBuilder.day(dayKey: day.key, context: ctx.modelContext, now: ctx.now, lang: ctx.lang) else {
            return .failed(AssistantToolError(.unavailable, L("那天的数现在取不到。", "That day can't be read right now.", ctx.lang)))
        }
        return .ok(Self.encode(data, basis: day.basis))
    }

    /// `date` 的三种写法 → 本地日历日 + 口径（恒为 `calendar`）。认不出 = nil。
    static func resolve(_ raw: String, now: Date) -> (key: String, basis: String)? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch text {
        case "today": return (StreetClock.dayKey(now), "calendar")
        case "yesterday":
            guard let y = StreetClock.calendar.date(byAdding: .day, value: -1, to: StreetClock.startOfDay(now)) else { return nil }
            return (StreetClock.dayKey(y), "calendar")
        default:
            guard StreetClock.date(fromDayKey: text) != nil else { return nil }
            return (text, "calendar")
        }
    }

    /// 卡的数 → 返回给模型的形状：`{date, basis, status, late_close?, count, totals, stamps?, route?{stops, km, online}}`。
    /// 没有就不出：补收才出 `late_close`、有章才出 `stamps`、有路线才出 `route`（⛔ 不编）。
    static func encode(_ d: KeeperDayCardData, basis: String) -> AssistantJSON {
        let route: AssistantJSON? = d.routeStops.map { stops in
            .compact([("stops", .number(Double(stops))),
                      ("km", d.routeKm.map { .number(($0 * 10).rounded() / 10) }),
                      ("online", d.routeOnline.flatMap { $0 > 0 ? .number(Double($0)) : nil })])
        }
        return .compact([
            ("date", .string(d.dayKey)),
            ("basis", .string(basis)),
            ("status", .string(d.status.rawValue)),
            ("late_close", d.lateClose ? .bool(true) : nil),
            ("count", .number(Double(d.count))),
            ("totals", .array(d.totals.map(\.json))),
            ("stamps", d.stamps > 0 ? .number(Double(d.stamps)) : nil),
            ("route", route),
        ])
    }

    /// 本期漏收的日子（只读 `DayCloseEngine.statuses`）。
    @MainActor
    static func missedDays(ctx: AssistantToolContext) -> AssistantJSON {
        var env = PeriodEngine.Env.current
        env.now = ctx.now
        let period = PeriodEngine.range(containing: ctx.now)
        var lower = period.lowerBound
        if let first = env.firstOpenAt { lower = max(lower, StreetClock.startOfDay(first)) }
        let upper = StreetClock.startOfDay(ctx.now)
        guard lower < upper else { return .compact([("missed", .array([])), ("count", .number(0))]) }
        let days = DayCloseEngine.statuses(in: lower..<upper, env: env, context: ctx.modelContext).compactMap { entry -> String? in
            switch entry.status {
            case .open, .missed: return entry.dayKey
            case .closed, .future: return nil
            }
        }
        return .compact([("missed", .array(days.suffix(missedLimit).map(AssistantJSON.string))),
                         ("count", .number(Double(days.count)))])
    }
}
