//
//  AssistantReadToolsMore+Street.swift
//  finance · v7 AI 接口批 · get_bills / get_shops / get_rules（单元 B4；规格 1314–1478 行）
//
//  · get_bills：固定账单页（27）—— `BillsEngine.groups` / `monthlyFixedTotal` / `nextBill` / `dueNotes` / `postedReceipts(for:)`。
//    `monthly_fixed`（每月固定支出合计）与 `next`（下一张账单）都只算支出那一侧：`status: income` 和点名看一条固定进账时不出
//    （第四轮 W2，审查清单 B10-1：原来照样带着，模型会当成固定进账的合计）。
//    ⛔ 不算年化（`RecurringAnnualized` v7 没有调用方，规格「不许做的」）：被问「一年要多少」只有每月合计，模型不许自己乘 12。
//  · get_shops：店的管理（29）—— `ShopsEngine.openShops` / `closedShops` + `StreetEngine.shops(currency:)` 的本期金额与次数、店的额度（`monthlyLimit`）。
//  · get_rules：规则页（57）—— `RulesEngine.groups`（页面的顺序）/ `search`。⛔ 不返回「用过 N 次」（`hitCount` 是记账时规则替你定了店的累计数，只在规则页上看；规格清单 `num.rule_hit_count` 要求这个接口不出它）。
//

import Foundation
import SwiftData

// MARK: - get_bills

struct AssistantToolGetBills: AssistantTool {
    static let toolName = AssistantToolName.getBills
    var name: AssistantToolName { Self.toolName }

    enum Status: String { case running, stopped, income, due, all }

    static let maxRows = 5
    static let defaultRows = 5
    static let maxDue = 3

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        if let bad = AssistantNumbers.requireObject(input, lang) { return bad }
        let status: Status
        switch AssistantMore.choice(input, "status", Status.self, lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let s): status = s ?? .running
        }
        let limit: Int
        switch AssistantMore.limit(input, defaultRows: Self.defaultRows, maxRows: Self.maxRows, lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let n): limit = n
        }
        let billText: String?
        switch AssistantMore.text(input, "bill", lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let t): billText = t
        }
        let built: Result<AssistantJSON, AssistantToolError> = AssistantNumbers.reading(at: ctx.now) {
            Self.build(status: status, limit: limit, billText: billText, ctx: ctx)
        }
        switch built {
        case .failure(let e): return .failed(e)
        case .success(let value): return .ok(value)
        }
    }

    // MARK: 取数

    @MainActor
    static func build(status: Status, limit: Int, billText: String?, ctx: AssistantToolContext) -> Result<AssistantJSON, AssistantToolError> {
        let context = ctx.modelContext
        let lang = ctx.lang
        let home = E2Ledger.homeCurrency
        let all = BillsEngine.all(context: context)
        let ids = AssistantShortID.short(all.map(\.id), among: all.map(\.id))
        let groups = BillsEngine.groups(context: context)

        // 固定账单页黑块「每月 £1,278」：在跑的月度支出模板，一币种一行（主币种一定给）。
        let codes = AssistantMore.orderedCurrencies(groups.running.map(\.currency) + [home], home: home)
        let monthly = codes.map { (cur: $0, total: BillsEngine.monthlyFixedTotal(currency: $0, context: context), n: Int?.none) }
        let next: AssistantJSON? = BillsEngine.nextBill(context: context).map { b in
            let code = E2Ledger.code(b.currency)
            return .compact([("name", .string(AssistantMore.clip(b.merchant))), ("date", AssistantMore.day(b.nextDueDate)),
                             ("amount", AssistantNumbers.money(abs(b.amount), code)), ("cur", .string(code))])
        }

        // 只看一条：名字或 id，带它打过的最近 3 张小票。
        if let billText {
            switch resolve(billText, in: all, lang: lang) {
            case .failure(let e): return .failure(e)
            case .success(let bill):
                let posted = BillsEngine.postedReceipts(for: bill, context: context)
                var shown = AssistantRow.json(Array(posted.prefix(3)), lang: lang)
                let row = rowJSON(bill, id: ids[bill.id] ?? AssistantShortID.short(bill.id), withShop: true, ctx: ctx)
                var withShop = true
                let spending = !BillsModel.isIncome(bill)
                let value = AssistantNumbers.fit(Self.toolName.maxResultChars, make: {
                    .compact([("count", 1), ("monthly_fixed", spending ? AssistantMore.totals(monthly) : nil),
                              ("rows", .array([withShop ? row : rowJSON(bill, id: ids[bill.id] ?? "", withShop: false, ctx: ctx)])),
                              ("posted_count", .number(Double(posted.count))), ("posted", .array(shown))])
                }, trim: {
                    if !shown.isEmpty { shown.removeLast(); return true }
                    if withShop { withShop = false; return true }
                    return false
                })
                return .success(value)
            }
        }

        let dueNotes = BillsEngine.dueNotes(context: context, now: ctx.now)
        let list: [RecurringTemplate]
        switch status {
        case .running: list = groups.running
        case .stopped: list = groups.stopped
        case .income: list = groups.income
        case .due: list = []
        case .all: list = groups.running + groups.stopped + groups.income
        }
        // 固定账单页一币种一张小票、主币种在前，组内按下一张：稳定排序，同币种保持引擎的顺序。
        let rank = Dictionary(uniqueKeysWithValues: codes.enumerated().map { ($1, $0) })
        let ordered = list.enumerated().sorted { a, b in
            let ra = rank[E2Ledger.code(a.element.currency)] ?? Int.max, rb = rank[E2Ledger.code(b.element.currency)] ?? Int.max
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map(\.element)
        let count = status == .due ? dueNotes.count : ordered.count

        let dueCap = status == .due ? max(limit, maxDue) : maxDue
        let dueJSON: [AssistantJSON] = dueNotes.prefix(dueCap).map { n in
            .compact([("id", .string(ids[n.bill.id] ?? AssistantShortID.short(n.bill.id))),
                      ("name", .string(AssistantMore.clip(n.bill.merchant))),
                      ("cur", .string(E2Ledger.code(n.bill.currency))),
                      ("last", AssistantNumbers.money(n.lastAmount, E2Ledger.code(n.bill.currency))),
                      ("avg", AssistantNumbers.money(n.average, E2Ledger.code(n.bill.currency)))])
        }
        var shownRows = ordered.prefix(limit).map { rowJSON($0, id: ids[$0.id] ?? AssistantShortID.short($0.id), withShop: true, ctx: ctx) }
        var shownDue = (status == .running || status == .due || status == .all) ? dueJSON : []
        var withShop = true
        let value = AssistantNumbers.fit(Self.toolName.maxResultChars, make: {
            let rows: [AssistantJSON] = withShop ? shownRows : ordered.prefix(shownRows.count).map {
                rowJSON($0, id: ids[$0.id] ?? AssistantShortID.short($0.id), withShop: false, ctx: ctx)
            }
            let shownCount = status == .due ? shownDue.count : rows.count
            let spending = status != .income
            return .compact([("count", .number(Double(count))), ("monthly_fixed", spending ? AssistantMore.totals(monthly) : nil),
                             ("next", spending ? next : nil),
                             ("rows", .array(rows)), ("due", .array(shownDue)),
                             ("more", count > shownCount ? .bool(true) : nil)])
        }, trim: {
            if withShop { withShop = false; return true }
            if !shownRows.isEmpty { shownRows.removeLast(); return true }
            if status == .due, !shownDue.isEmpty { shownDue.removeLast(); return true }
            return false
        })
        return .success(value)
    }

    /// 一条账单：`{id, name, amount, cur, day, mode, in_power?, next, shop?}`。固定进账的 `name` 是来源（「工资」，同 27 屏），`from` 是付款方；
    /// 停着的没有下一张（`off: true`）。金额照屏上写正数。
    @MainActor
    static func rowJSON(_ b: RecurringTemplate, id: String, withShop: Bool, ctx: AssistantToolContext) -> AssistantJSON {
        let code = E2Ledger.code(b.currency)
        let income = BillsModel.isIncome(b)
        let shop = income || !withShop ? nil : BillsModel.shopName(b.categoryName, context: ctx.modelContext, lang: ctx.lang)
        return .compact([("id", .string(id)),
                         ("name", .string(AssistantMore.clip(income ? BillsModel.incomeSource(b).displayName(lang: ctx.lang) : b.merchant))),
                         ("from", income ? .string(AssistantMore.clip(b.merchant)) : nil),
                         ("amount", AssistantNumbers.money(abs(b.amount), code)),
                         ("cur", .string(code)),
                         ("day", .number(Double(BillsModel.anchorDay(b)))),
                         ("mode", .string(b.askFirst ? "ask" : "auto")),
                         ("in_power", b.countsInPower && !income ? .bool(true) : nil),
                         ("next", b.isActive ? AssistantMore.day(b.nextDueDate) : nil),
                         ("off", b.isActive ? nil : .bool(true)),
                         ("shop", shop.map(AssistantJSON.string))])
    }

    /// 名字或 id → 一条账单。id（≥ 8 位十六进制前缀 / 完整 UUID）先认；名字认账单名、固定进账的来源名（中 / 英），先全等、再包含。
    @MainActor
    static func resolve(_ text: String, in all: [RecurringTemplate], lang: String) -> Result<RecurringTemplate, AssistantToolError> {
        let byID = all.filter { AssistantMore.matches(text, $0.id) }
        if byID.count == 1 { return .success(byID[0]) }
        let key = BankKit.personKey(text)
        func names(_ b: RecurringTemplate) -> [String] {
            var out = [BankKit.personKey(b.merchant)]
            if BillsModel.isIncome(b) {
                let s = BillsModel.incomeSource(b)
                out += [BankKit.personKey(s.displayName(lang: "zh-Hans")), BankKit.personKey(s.displayName(lang: "en"))]
            }
            return out
        }
        let exact = all.filter { names($0).contains(key) }
        let hits = !exact.isEmpty ? exact : all.filter { b in names(b).contains { !key.isEmpty && $0.contains(key) } }
        // 候选带 id（总控定的存疑项：同名账单只给名字，模型挑不了）：短 id 在全部账单里唯一，拿回来 `bill: <id>` 就认。
        func cands(_ list: [RecurringTemplate]) -> [AssistantJSON] {
            let picked = Array(list.prefix(AssistantLimits.maxCandidates))
            let ids = AssistantMore.shortIDs(picked.map(\.id), among: all.map(\.id))
            return picked.map { ["id": .string(ids[$0.id] ?? AssistantShortID.short($0.id)), "name": .string(AssistantMore.clip($0.merchant))] }
        }
        switch hits.count {
        case 0:
            return .failure(AssistantToolError(.notFound, L("没有叫「\(text)」的固定账单。", "There's no fixed bill called \"\(text)\".", lang),
                                               candidates: cands(all.filter { !BillsModel.isIncome($0) })))
        case 1:
            return .success(hits[0])
        default:
            return .failure(AssistantToolError(.ambiguous, L("「\(text)」对得上 \(hits.count) 条账单。", "\"\(text)\" matches \(hits.count) bills.", lang),
                                               candidates: cands(hits)))
        }
    }
}

// MARK: - get_shops

struct AssistantToolGetShops: AssistantTool {
    static let toolName = AssistantToolName.getShops
    var name: AssistantToolName { Self.toolName }

    enum With: String { case totals, limits }

    static let maxOpen = 30

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        if let bad = AssistantNumbers.requireObject(input, lang) { return bad }
        var includeClosed = false
        if let raw = input["include_closed"] {
            guard let b = raw.boolValue else {
                return AssistantMore.invalid("include_closed 要是 true 或 false。", "include_closed must be true or false.", lang)
            }
            includeClosed = b
        }
        var with: Set<With> = []
        if let raw = input["with"] {
            guard let list = raw.arrayValue else {
                return AssistantMore.invalid("with 要是一组取值。", "with must be an array.", lang)
            }
            for item in list {
                guard let s = item.stringValue, let w = With(rawValue: s) else {
                    return AssistantMore.invalid("with 里有不认识的取值。", "with has a value that isn't allowed.", lang)
                }
                with.insert(w)
            }
        }
        let value = AssistantNumbers.reading(at: ctx.now) { Self.build(includeClosed: includeClosed, with: with, ctx: ctx) }
        return .ok(value)
    }

    @MainActor
    static func build(includeClosed: Bool, with: Set<With>, ctx: AssistantToolContext) -> AssistantJSON {
        let context = ctx.modelContext
        let lang = ctx.lang
        let home = ShopMoney.home
        let open = ShopsEngine.openShops(context: context)
        let allIDs = ShopsEngine.allShops(context: context).map(\.shopID)
        let ids = AssistantShortID.short(open.map(\.shopID) + ShopsEngine.closedShops(context: context).map(\.shopID), among: allIDs)
        // 本期金额与次数：店的管理页（29）一格一格读的那份（主币种那条街）。
        let tiles = with.contains(.totals) ? Dictionary(uniqueKeysWithValues: StreetEngine.shops(currency: home, context: context).map { ($0.category.shopID, $0) }) : [:]

        func openRow(_ s: TransactionCategory, fields: Bool) -> AssistantJSON {
            let limit = s.monthlyLimit.flatMap { $0 > 0 && $0.isFinite ? $0 : nil }
            let tile = tiles[s.shopID]
            return .compact([("id", .string(ids[s.shopID] ?? AssistantShortID.short(s.shopID))),
                             ("name", .string(AssistantMore.clip(ShopNaming.displayName(s, lang: lang)))),
                             ("limit", fields && with.contains(.limits) ? limit.map { AssistantNumbers.money($0, home) } : nil),
                             ("total", fields ? tile.map { AssistantNumbers.money($0.monthTotal, home) } : nil),
                             ("visits", fields ? tile.map { .number(Double($0.visits)) } : nil)])
        }
        let closed: [AssistantJSON] = includeClosed ? ShopsEngine.closedShops(context: context).map { s in
            .compact([("id", .string(ids[s.shopID] ?? AssistantShortID.short(s.shopID))),
                      ("name", .string(AssistantMore.clip(ShopNaming.displayName(s, lang: lang)))),
                      ("closed_on", s.closedAt.map(AssistantMore.day))])
        } : []
        var shown = Array(open.prefix(maxOpen))
        var fields = true
        var shownClosed = closed
        return AssistantNumbers.fit(Self.toolName.maxResultChars, make: {
            .compact([("open", .array(shown.map { openRow($0, fields: fields) })),
                      ("more_open", open.count > shown.count ? .number(Double(open.count - shown.count)) : nil),
                      ("closed", .array(shownClosed)),
                      ("home_cur", .string(home))])
        }, trim: {
            if fields { fields = false; return true }
            if shown.count > 1, shown.count >= shownClosed.count { shown.removeLast(); return true }
            if !shownClosed.isEmpty { shownClosed.removeLast(); return true }
            if shown.count > 1 { shown.removeLast(); return true }
            return false
        })
    }
}

// MARK: - get_rules

struct AssistantToolGetRules: AssistantTool {
    static let toolName = AssistantToolName.getRules
    var name: AssistantToolName { Self.toolName }

    static let maxRows = 6
    static let defaultRows = 5

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        if let bad = AssistantNumbers.requireObject(input, lang) { return bad }
        let limit: Int
        switch AssistantMore.limit(input, defaultRows: Self.defaultRows, maxRows: Self.maxRows, lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let n): limit = n
        }
        let query: String?
        switch AssistantMore.text(input, "query", lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let t): query = t
        }
        let shop: TransactionCategory?
        switch AssistantNumbers.shop(input, ctx: ctx) {
        case .failure(let e): return .failed(e)
        case .success(let s): shop = s
        }
        let value = AssistantNumbers.reading(at: ctx.now) { Self.build(query: query, shop: shop, limit: limit, ctx: ctx) }
        return .ok(value)
    }

    @MainActor
    static func build(query: String?, shop: TransactionCategory?, limit: Int, ctx: AssistantToolContext) -> AssistantJSON {
        let context = ctx.modelContext
        let lang = ctx.lang
        // 规则页的顺序（按店分组：掌柜学的在前、你定的在后）与「搜商家」。
        var rules = RulesEngine.groups(context: context).flatMap(\.rules)
        if let query {
            let hit = Set(RulesEngine.search(query, context: context).map(\.id))
            rules = rules.filter { hit.contains($0.id) }
        }
        if let shop {
            let key = TransactionManager.categoryFoldKey(shop.name)
            rules = rules.filter { TransactionManager.categoryFoldKey($0.category) == key }
        }
        let ids = AssistantShortID.short(rules.map(\.id), among: RulesEngine.groups(context: context).flatMap(\.rules).map(\.id))
        let mine = rules.filter(\.isUserDefined).count
        func row(_ r: CategoryRule) -> AssistantJSON {
            let target = ShopNaming.resolve(r.category, context: context)
            return .compact([("id", .string(ids[r.id] ?? AssistantShortID.short(r.id))),
                             ("merchant", .string(AssistantMore.clip(r.merchantKeyword))),
                             ("shop", .string(AssistantMore.clip(target.map { ShopNaming.displayName($0, lang: lang) }
                                                                     ?? ShopNaming.displayName(canonical: r.category, lang: lang)))),
                             ("by", .string(r.isUserDefined ? "me" : "keeper"))])
        }
        var shown = Array(rules.prefix(limit))
        return AssistantNumbers.fit(Self.toolName.maxResultChars, make: {
            .compact([("count", .number(Double(rules.count))),
                      ("by_n", ["keeper": .number(Double(rules.count - mine)), "me": .number(Double(mine))]),
                      ("rows", .array(shown.map(row))),
                      ("more", rules.count > shown.count ? .bool(true) : nil)])
        }, trim: {
            guard !shown.isEmpty else { return false }
            shown.removeLast()
            return true
        })
    }
}
