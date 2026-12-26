//
//  AssistantFilter.swift
//  finance · v7 AI 接口批 · 地基（契约 docs/v7/ai/AI-CONTRACTS.md §2.4；骨架由总控建，单元 B2 实现）
//
//  读取、展示、批量三类接口共用的筛选条件（规格 §4.4 `show_receipts` 的参数表；`find_receipts`、`propose_bulk_edit`、
//  `propose_receipt_edit.match` 是同一组），以及 `handle`（规格 §5.1：带筛选的读取回一个短句柄，App 在内存里留最近 8 个、
//  10 分钟有效，`show_receipts` / `propose_bulk_edit` 接受它，筛选条件不用重写）。
//
//  ⭐ 一份判定：`AssistantReceiptQuery.run` = `searchFilterState(now:)` → `SearchModel.query` → `SearchEngine.run`。
//    答案卡「看全部 N 张」带去搜索页的正是同一份 `SearchFilterState`，搜索页也走 `SearchModel.query` → `SearchEngine.run`，
//    所以两边的张数必然相同（契约 §2.4 末段）。相对时段在这里就换算成两头都含的日历日（`dateFrom` / `dateTo`），
//    搜索页拿到的是定死的日子，晚几分钟打开也不会漂。
//  · 时段 17 档 → `LedgerQueryPeriod` → `LedgerPeriodResolver.range`（1.0 端侧那一套，只读、⛔ 不另写日期算术）；
//    结账日用 v7 的 `StreetSettings.billingDay`（`PeriodEngine.normalizedBillingDay`，与账本 / 月结单同一个数）。
//  · `handle` 给了就以它为底，其余给了的参数**覆盖**那一格（同一格只有一个值；`period` 与 `from` / `to` 互相顶掉）。
//  · 第四轮 W8 加的三样（审查清单 B3、对方第一步审计的 T2 / T5）：几家店一起（`shops`）、除了几家店（`exclude_shop`）、
//    标记「都要有」（`tags_all`）。引擎本来就认几家店（`SearchEngine.Query.shopIDs`，之间 OR）；除了几家、都要有是在引擎的结果上再收一道
//    （`AssistantReceiptQuery.narrowed`，认店、判标记都用引擎那一份）。搜索页（31 屏）只摆得出一家店、标记是「任一」，
//    所以这三样它摆不出来：`searchPageExact` 为假时调用方不给「看全部」（张数会对不上），handle 里照样存完整的这一份。
//    哪个接口收这几个参数看工具定义（读取的门拦定义之外的键）：`get_spending` 收 `shops` / `exclude_shop`，`find_receipts` 与
//    `show_receipts`（WIN-029 起）收 `tags_all`。
//

import Foundation
import SwiftData

/// 相对时段，17 档（规格 §4.4；与 `Services/LedgerQuerySchema.swift` 的 `LedgerQueryPeriod` 一一对应，`ledgerPeriod`）。
/// `this_period` / `last_period` / `period_before_last` 按结账日；`*_month`、周、季、年按日历。
enum AssistantPeriod: String, CaseIterable, Sendable {
    case thisPeriod = "this_period", lastPeriod = "last_period", periodBeforeLast = "period_before_last"
    case thisMonth = "this_month", lastMonth = "last_month"
    case thisWeek = "this_week", lastWeek = "last_week"
    case today, yesterday
    case thisQuarter = "this_quarter", lastQuarter = "last_quarter"
    case last3Months = "last_3_months", last6Months = "last_6_months", last12Months = "last_12_months"
    case thisYear = "this_year", lastYear = "last_year"
    case all
}

extension AssistantPeriod {

    /// 端侧那一套的同一档（`LedgerPeriodResolver` 吃它）。
    var ledgerPeriod: LedgerQueryPeriod {
        switch self {
        case .thisPeriod: return .thisPeriod
        case .lastPeriod: return .lastPeriod
        case .periodBeforeLast: return .monthBeforeLast
        case .thisMonth: return .thisCalendarMonth
        case .lastMonth: return .lastCalendarMonth
        case .thisWeek: return .thisWeek
        case .lastWeek: return .lastWeek
        case .today: return .today
        case .yesterday: return .yesterday
        case .thisQuarter: return .thisQuarter
        case .lastQuarter: return .lastQuarter
        case .last3Months: return .last3Months
        case .last6Months: return .last6Months
        case .last12Months: return .last12Months
        case .thisYear: return .thisYear
        case .lastYear: return .lastYear
        case .all: return .allTime
        }
    }

    /// 按结账日的三档。
    var followsBillingDay: Bool { self == .thisPeriod || self == .lastPeriod || self == .periodBeforeLast }

    /// 返回里 `range.kind` 的取值：`billing` | `calendar`（任意起止日期是 `custom`，见 `AssistantFilter.rangeKind`）。
    var rangeKind: String { followsBillingDay ? "billing" : "calendar" }

    /// 左闭右开的区间；`all` = nil（无界）。
    func range(now: Date) -> Range<Date>? {
        let startDay = PeriodEngine.normalizedBillingDay(StreetSettings.billingDay)
        guard let r = LedgerPeriodResolver.range(ledgerPeriod, now: now, calendar: StreetClock.calendar, startDay: startDay) else { return nil }
        return r.start..<r.end
    }
}

struct AssistantFilter: Hashable, Sendable {

    /// `date_asc`（日子早的在前）是第四轮加的：「最早那条回执是哪天的？」原来查不出来（对方第一步审计 T3）。只开给 `find_receipts`；
    /// `show_receipts` 的定义里没有它 —— 答案卡上那句「新的在上」和「看全部」去的搜索页都只按日子新的在前，要开得先定卡上怎么说（W2-NOTES）。
    enum Sort: String, Sendable {
        case dateDesc = "date_desc", dateAsc = "date_asc", amountDesc = "amount_desc", createdDesc = "created_desc"
    }

    /// 文字搜索：商户、备注、报税备注、店名（`SearchEngine.Query.text`）。
    var text: String?
    /// 店：已经解析成库里那一行的 id（入参给的是名字，`ShopNaming.resolve`；解析不到在 `parse` 里就回 `not_found` + 候选）。
    var shopID: UUID?
    /// 那家店库里的名字（`TransactionCategory.name`）：`json` / `title` 用（它们不碰库）。B2 在契约之外加的一格。
    var shopName: String?
    /// 几家店一起（`shops`，第四轮 W8）：库里那几行的 id 与名字，按给的顺序。只给了一家时并进 `shopID` / `shopName`，这里留空 ——
    /// 所以这两格非空就是两家以上。
    var shopIDs: [UUID] = []
    var shopNames: [String] = []
    /// 除了这几家店（`exclude_shop`，第四轮 W8）：库里那几行的 id 与名字。
    var excludeShopIDs: [UUID] = []
    var excludeShopNames: [String] = []
    /// 商户：忽略大小写的子串（与 `LedgerRowMatcher` 同口径）。
    var merchant: String?
    /// 相对时段；与 `from` / `to` 二选一。
    var period: AssistantPeriod?
    /// 任意起止日期：本地日历日，两头都含。
    var from: String?
    var to: String?
    var kinds: Set<SearchEngine.Kind> = []
    /// 标记，几张之间 OR（「任一」）。
    var tags: Set<SearchEngine.Mark> = []
    /// 标记，这几张都要有（`tags_all`，第四轮 W8 · 对方的 T5「只看报销过的报税小票」）；和 `tags` 同时给 = 两样都满足。
    var tagsAll: Set<SearchEngine.Mark> = []
    var currency: String?
    /// 金额区间：比较绝对值，含端点。
    var amountMin: Double?
    var amountMax: Double?
    var sort: Sort = .dateDesc

    /// 一个条件都没有（`propose_bulk_edit` 没有筛选又没有 `all: true` 要拒绝）。⚠️ `period: all` 也算一个条件（用户说了「全部时间」）。
    var isEmpty: Bool {
        text == nil && shopID == nil && shopIDs.isEmpty && excludeShopIDs.isEmpty && merchant == nil && period == nil && from == nil && to == nil
            && kinds.isEmpty && tags.isEmpty && tagsAll.isEmpty && currency == nil && amountMin == nil && amountMax == nil
    }

    /// 搜索页（31 屏）能不能原样摆出这份筛选。几家店一起、除了某几家、标记「都要有」它摆不出来（`SearchFilterState` 只有一家店、
    /// 标记之间是「任一」；只要一个标记、又没有「任一」的那种例外，等价于选那一个标记）。为假时「看全部 N 张」不给：带过去的张数会和卡上的对不上。
    var searchPageExact: Bool {
        shopIDs.isEmpty && excludeShopIDs.isEmpty && (tagsAll.isEmpty || (tagsAll.count == 1 && tags.isEmpty))
    }
}

// MARK: - 入参 → 筛选

extension AssistantFilter {

    /// 入参里的长度上限（规格 `show_receipts` 的参数表）。
    static let textLimit = 80
    static let merchantLimit = 40
    /// `shops` / `exclude_shop` 最多几家（第四轮 W8：逐家的 `by_shop` 要放进 `get_spending` 的字符上限里（原来 700，W10 跟进三起 720））。
    static let maxShops = 5

    /// 入参 → 筛选。`handle` 给了就以它为底、其余参数覆盖那一格；`period` 与 `from` / `to` 同时给、日期非法、`from` 晚于 `to`、
    /// 取值不在枚举里、类型不对 → `invalid`；店名解析不到 → `not_found` + ≤3 个候选店；`handle` 过期 → `expired`。
    /// 店这一格有三种说法（`shop` 一家 / `shops` 几家一起 / `exclude_shop` 除了几家）：同一次只能给一种（`shop` 与 `shops` 互斥，
    /// `exclude_shop` 不和另两样一起），给了哪一种就顶掉 handle 里的整格。
    /// 多出来的未知参数忽略（`limit` / `fields` / `cursor` / `show` 这些各接口自己读）。
    @MainActor
    static func parse(_ input: AssistantJSON, ctx: AssistantToolContext) -> Result<AssistantFilter, AssistantToolError> {
        let lang = ctx.lang
        func bad(_ zh: String, _ en: String) -> Result<AssistantFilter, AssistantToolError> {
            .failure(AssistantToolError(.invalid, L(zh: zh, en: en, lang)))
        }

        var f = AssistantFilter()
        if let raw = input["handle"] {
            guard let handle = raw.stringValue else { return bad("handle 要是一串字。", "handle must be a string.") }
            guard let base = ctx.services.handles.get(handle, now: ctx.now) else {
                return .failure(AssistantToolError(.expired, L("那次查询过期了，条件再说一遍。", "That lookup has expired; give the filter again.", lang)))
            }
            f = base
        }

        // 文字两格
        if let raw = input["text"] {
            guard let s = raw.stringValue else { return bad("text 要是一串字。", "text must be a string.") }
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard t.count <= textLimit else { return bad("text 最多 80 个字。", "text is limited to 80 characters.") }
            if !t.isEmpty { f.text = t }
        }
        if let raw = input["merchant"] {
            guard let s = raw.stringValue else { return bad("merchant 要是一串字。", "merchant must be a string.") }
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard t.count <= merchantLimit else { return bad("merchant 最多 40 个字。", "merchant is limited to 40 characters.") }
            if !t.isEmpty { f.merchant = t }
        }

        // 店：一家 / 几家一起 / 除了几家（同一格的三种说法）
        let hasShop = input["shop"] != nil, hasShops = input["shops"] != nil, hasExclude = input["exclude_shop"] != nil
        if hasShop && hasShops { return bad("shop 和 shops 只能给一种。", "Use either shop or shops, not both.") }
        if hasExclude && (hasShop || hasShops) {
            return bad("exclude_shop 不能和 shop / shops 一起给。", "exclude_shop can't be combined with shop or shops.")
        }
        if let raw = input["shop"] {
            guard let s = raw.stringValue else { return bad("shop 要是一串字。", "shop must be a string.") }
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty {
                guard let hit = ShopNaming.resolve(t, context: ctx.modelContext) else {
                    return .failure(AssistantToolError(.notFound, L("没有叫「\(t)」的店。", "There's no shop called \"\(t)\".", lang),
                                                       candidates: shopCandidates(t, ctx: ctx)))
                }
                f.setShops([hit])
            }
        }
        if let raw = input["shops"] {
            switch shopList(raw, key: "shops", ctx: ctx) {
            case .failure(let e): return .failure(e)
            case .success(let hits): if !hits.isEmpty { f.setShops(hits) }
            }
        }
        if let raw = input["exclude_shop"] {
            switch shopList(raw, key: "exclude_shop", ctx: ctx) {
            case .failure(let e): return .failure(e)
            case .success(let hits):
                if !hits.isEmpty {
                    f.setShops([])
                    f.excludeShopIDs = hits.map(\.id)
                    f.excludeShopNames = hits.map(\.name)
                }
            }
        }

        // 日期
        let hasPeriod = input["period"] != nil
        let hasRange = input["from"] != nil || input["to"] != nil
        if hasPeriod && hasRange {
            return bad("period 和 from / to 只能给一种。", "Use either period or from/to, not both.")
        }
        if let raw = input["period"] {
            guard let s = raw.stringValue, let p = AssistantPeriod(rawValue: s) else {
                return bad("period 的取值不对。", "period isn't one of the allowed values.")
            }
            f.period = p
            f.from = nil
            f.to = nil
        }
        if hasRange {
            for key in ["from", "to"] {
                guard let raw = input[key] else { continue }
                guard let s = raw.stringValue, StreetClock.date(fromDayKey: s) != nil else {
                    return bad("日期要写成 2026-11-08 这样。", "Dates must look like 2026-11-08.")
                }
                if key == "from" { f.from = s } else { f.to = s }
            }
            f.period = nil
        }
        if let a = f.from, let b = f.to, a > b {
            return bad("from 晚于 to 了。", "from is later than to.")
        }

        // 资金类型 · 标记
        if let raw = input["kinds"] {
            guard let list = raw.arrayValue else { return bad("kinds 要是一组取值。", "kinds must be an array.") }
            var set: Set<SearchEngine.Kind> = []
            for item in list {
                guard let s = item.stringValue, let k = SearchEngine.Kind(rawValue: s) else {
                    return bad("kinds 里有不认识的取值。", "kinds has a value that isn't allowed.")
                }
                set.insert(k)
            }
            if !set.isEmpty { f.kinds = set }
        }
        for key in ["tags", "tags_all"] {
            guard let raw = input[key] else { continue }
            guard let list = raw.arrayValue else { return bad("\(key) 要是一组取值。", "\(key) must be an array.") }
            var set: Set<SearchEngine.Mark> = []
            for item in list {
                guard let s = item.stringValue, let m = SearchEngine.Mark(rawValue: s) else {
                    return bad("\(key) 里有不认识的取值。", "\(key) has a value that isn't allowed.")
                }
                set.insert(m)
            }
            if !set.isEmpty {
                if key == "tags" { f.tags = set } else { f.tagsAll = set }
            }
        }

        // 币种 · 金额
        if let raw = input["currency"] {
            guard let s = raw.stringValue else { return bad("currency 要是三个字母的币种码。", "currency must be a 3-letter code.") }
            let code = s.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard code.count == 3, code.allSatisfy({ $0.isASCII && $0.isLetter }) else {
                return bad("currency 要是三个字母的币种码。", "currency must be a 3-letter code.")
            }
            f.currency = code
        }
        for key in ["amount_min", "amount_max"] {
            guard let raw = input[key] else { continue }
            guard let v = raw.doubleValue, v.isFinite, v >= 0 else {
                return bad("金额上下界要是不小于 0 的数。", "Amount bounds must be numbers of 0 or more.")
            }
            if key == "amount_min" { f.amountMin = v } else { f.amountMax = v }
        }
        if let lo = f.amountMin, let hi = f.amountMax, lo > hi {
            return bad("amount_min 比 amount_max 还大。", "amount_min is larger than amount_max.")
        }

        // 排序
        if let raw = input["sort"] {
            guard let s = raw.stringValue, let sort = Sort(rawValue: s) else {
                return bad("sort 的取值不对。", "sort isn't one of the allowed values.")
            }
            f.sort = sort
        }
        return .success(f)
    }

    /// 店这一格换成这几家（空 = 整格清掉）：一家并进 `shopID` / `shopName`，两家以上进 `shopIDs` / `shopNames`；除了的那几家一并清掉。
    @MainActor
    mutating func setShops(_ shops: [TransactionCategory]) {
        shopID = nil
        shopName = nil
        shopIDs = []
        shopNames = []
        excludeShopIDs = []
        excludeShopNames = []
        if shops.count == 1, let only = shops.first {
            shopID = only.id
            shopName = only.name
        } else if shops.count > 1 {
            shopIDs = shops.map(\.id)
            shopNames = shops.map(\.name)
        }
    }

    /// `shops` / `exclude_shop` 的值 → 库里那几家（按给的顺序、去重）。一串字当一家；空的跳过；超过 `maxShops` 家 → `invalid`；
    /// 认不出的店 → `not_found` + ≤ 3 个候选店（同 `shop`）。
    @MainActor
    static func shopList(_ raw: AssistantJSON, key: String, ctx: AssistantToolContext) -> Result<[TransactionCategory], AssistantToolError> {
        let lang = ctx.lang
        let items: [AssistantJSON]
        if raw.stringValue != nil {
            items = [raw]
        } else if let list = raw.arrayValue {
            items = list
        } else {
            return .failure(AssistantToolError(.invalid, L("\(key) 要是一组店名。", "\(key) must be a list of shop names.", lang)))
        }
        var names: [String] = []
        for item in items {
            guard let s = item.stringValue else {
                return .failure(AssistantToolError(.invalid, L("\(key) 要是一组店名。", "\(key) must be a list of shop names.", lang)))
            }
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { names.append(t) }
        }
        guard names.count <= maxShops else {
            return .failure(AssistantToolError(.invalid, L("\(key) 最多 \(maxShops) 家。", "\(key) takes at most \(maxShops) shops.", lang)))
        }
        var out: [TransactionCategory] = []
        for name in names {
            guard let hit = ShopNaming.resolve(name, context: ctx.modelContext) else {
                return .failure(AssistantToolError(.notFound, L("没有叫「\(name)」的店。", "There's no shop called \"\(name)\".", lang),
                                                   candidates: shopCandidates(name, ctx: ctx)))
            }
            if !out.contains(where: { $0.id == hit.id }) { out.append(hit) }
        }
        return .success(out)
    }

    /// 店名解析不到时的候选（≤3）：名字互相包含的店优先，其余照街上的顺序补；关掉的店排在开着的后面。
    @MainActor
    static func shopCandidates(_ text: String, ctx: AssistantToolContext) -> [AssistantJSON] {
        let key = ShopNaming.foldKey(text)
        let shops = ((try? ctx.modelContext.fetch(FetchDescriptor<TransactionCategory>())) ?? [])
            .sorted { a, b in a.isClosed != b.isClosed ? !a.isClosed : a.sortOrder < b.sortOrder }
        func names(_ c: TransactionCategory) -> [String] {
            [ShopNaming.foldKey(ShopNaming.displayName(c, lang: "zh-Hans")), ShopNaming.foldKey(ShopNaming.displayName(c, lang: "en"))]
        }
        let close = shops.filter { c in names(c).contains { !key.isEmpty && ($0.contains(key) || key.contains($0)) } }
        let picked = (close + shops.filter { c in !close.contains { $0.id == c.id } }).prefix(AssistantLimits.maxCandidates)
        return picked.map { .object(["shop": .string(ShopNaming.displayName($0, lang: ctx.lang))]) }
    }
}

// MARK: - 筛选 → 搜索页 / 摘要 / 日志

extension AssistantFilter {

    /// 这份筛选落在哪段日子上（左闭右开）；没有日期条件 / `all` = nil。
    @MainActor
    func dateRange(now: Date) -> Range<Date>? {
        if let period { return period.range(now: now) }
        return SearchModel.dateRange(from: from, to: to)
    }

    /// 返回里 `range.kind`：`billing` | `calendar` | `custom`；没有日期条件 = nil。
    var rangeKind: String? {
        if let period { return period == .all ? nil : period.rangeKind }
        return from != nil || to != nil ? "custom" : nil
    }

    /// 两头都含的日历日 `(from, to)`（任一头可能没有）。相对时段在这里按 `now` 换算定死。
    @MainActor
    func dayBounds(now: Date) -> (from: String?, to: String?) {
        guard let period else { return (from, to) }
        guard let r = period.range(now: now) else { return (nil, nil) }
        return (StreetClock.dayKey(r.lowerBound), StreetClock.dayKey(r.upperBound.addingTimeInterval(-1)))
    }

    /// 给读取接口返回的 `range`：`{from, to, kind}`（有日期条件才有）。
    @MainActor
    func rangeJSON(now: Date) -> AssistantJSON? {
        guard let kind = rangeKind else { return nil }
        let b = dayBounds(now: now)
        return .compact([("from", b.from.map(AssistantJSON.string)), ("to", b.to.map(AssistantJSON.string)), ("kind", .string(kind))])
    }

    /// 给「看全部 N 张」带去搜索页的状态（规格 `show_receipts`「要补的」③④）。相对时段换成定死的两头日子；排序不带（搜索页只按日期）。
    /// ⚠️ 搜索页摆不出的那几样（几家店一起、除了某几家、标记「都要有」）不在这份状态里：先看 `searchPageExact`。
    @MainActor
    func searchFilterState(now: Date) -> SearchFilterState {
        var state = SearchFilterState()
        state.text = text ?? ""
        state.shopID = shopID
        state.marks = tags.isEmpty && tagsAll.count == 1 ? tagsAll : tags
        let bounds = dayBounds(now: now)
        state.dateFrom = bounds.from
        state.dateTo = bounds.to
        state.amountMin = amountMin
        state.amountMax = amountMax
        state.currency = currency
        state.kinds = kinds
        state.merchant = merchant
        return state
    }

    /// 筛选摘要（答案卡的小标题、展示回执的 `title`，≤40 字，例：「10 月 · ≥ £50」）。
    /// 顺序：时段 · 店（一家 / 几家「咖啡 + 吃饭」/ 除了几家）· 商户 · 文字 · 资金类型 · 标记（任一「税、报销」/ 都要有「税 + 报销」）· 币种 · 金额；
    /// 什么都没有「全部小票」。
    @MainActor
    func title(lang: String, now: Date) -> String {
        var parts: [String] = []
        if let p = periodTitle(lang: lang, now: now) { parts.append(p) }
        if let shopName { parts.append(ShopNaming.displayName(canonical: shopName, lang: lang)) }
        if !shopNames.isEmpty { parts.append(shopNames.map { ShopNaming.displayName(canonical: $0, lang: lang) }.joined(separator: " + ")) }
        if !excludeShopNames.isEmpty {
            let names = excludeShopNames.map { ShopNaming.displayName(canonical: $0, lang: lang) }
            parts.append(L("除了\(names.joined(separator: "、"))", "excl. \(names.joined(separator: ", "))", lang))
        }
        if let merchant { parts.append(merchant) }
        if let text { parts.append(L("「\(text)」", "\"\(text)\"", lang)) }
        if !kinds.isEmpty {
            parts.append(SearchEngine.Kind.allCases.filter(kinds.contains).map { SearchModel.kindTitle($0, lang: lang) }.joined(separator: L("、", ", ", lang)))
        }
        if !tags.isEmpty {
            parts.append(SearchEngine.Mark.allCases.filter(tags.contains).map { SearchModel.markTitle($0, lang: lang) }.joined(separator: L("、", ", ", lang)))
        }
        if !tagsAll.isEmpty {
            parts.append(SearchEngine.Mark.allCases.filter(tagsAll.contains).map { SearchModel.markTitle($0, lang: lang) }.joined(separator: " + "))
        }
        if let currency, amountMin == nil, amountMax == nil { parts.append(currency) }
        if let money = SearchModel.amountText(min: amountMin, max: amountMax, currency: currency ?? StreetSettings.homeCurrency) {
            parts.append(money)
        }
        let line = parts.isEmpty ? L("全部小票", "All receipts", lang) : parts.joined(separator: " · ")
        return AssistantRow.clip(line, 40)
    }

    /// 时段那一段：账期 / 日历月印「10 月」/ "Oct"（结账日不是 1 号印「10.20 期」）；其余照档说；任意起止印「11.8 – 11.20」。
    @MainActor
    private func periodTitle(lang: String, now: Date) -> String? {
        guard let period else { return SearchModel.dateText(from: from, to: to, lang: lang, now: now) }
        let start = period.range(now: now)?.lowerBound
        switch period {
        case .thisPeriod, .lastPeriod, .periodBeforeLast:
            return start.map { PeriodEngine.label(PeriodEngine.key(for: $0), lang: lang) }
        case .thisMonth, .lastMonth:
            return start.map { PeriodEngine.label(SearchEngine.monthKey($0), lang: lang) }
        case .thisWeek: return L("本周", "This week", lang)
        case .lastWeek: return L("上周", "Last week", lang)
        case .today: return L("今天", "Today", lang)
        case .yesterday: return L("昨天", "Yesterday", lang)
        case .thisQuarter: return L("本季度", "This quarter", lang)
        case .lastQuarter: return L("上季度", "Last quarter", lang)
        case .last3Months: return L("近 3 个月", "Last 3 months", lang)
        case .last6Months: return L("近 6 个月", "Last 6 months", lang)
        case .last12Months: return L("近 12 个月", "Last 12 months", lang)
        case .thisYear, .lastYear:
            return start.map { L("\(StreetClock.calendar.component(.year, from: $0)) 年", "\(StreetClock.calendar.component(.year, from: $0))", lang) }
        case .all: return L("全部时间", "All time", lang)
        }
    }

    /// 展示日志里的 `filter`（归一化成稳定的一个对象，评测拿它和期望比，规格 §8.1）：只出给了的格；集合按取值排序；
    /// 店出库里的名字（不出 id；几家店按给的顺序）；默认排序不出。相对时段原样出档名（不换算日子）。
    var json: AssistantJSON {
        func number(_ v: Double?) -> AssistantJSON? { v.map(AssistantJSON.number) }
        return .compact([
            ("text", text.map(AssistantJSON.string)),
            ("shop", shopName.map(AssistantJSON.string)),
            ("shops", .array(shopNames.map(AssistantJSON.string))),
            ("exclude_shop", .array(excludeShopNames.map(AssistantJSON.string))),
            ("merchant", merchant.map(AssistantJSON.string)),
            ("period", period.map { .string($0.rawValue) }),
            ("from", from.map(AssistantJSON.string)),
            ("to", to.map(AssistantJSON.string)),
            ("kinds", .array(kinds.map(\.rawValue).sorted().map(AssistantJSON.string))),
            ("tags", .array(tags.map(\.rawValue).sorted().map(AssistantJSON.string))),
            ("tags_all", .array(tagsAll.map(\.rawValue).sorted().map(AssistantJSON.string))),
            ("currency", currency.map(AssistantJSON.string)),
            ("amount_min", number(amountMin)),
            ("amount_max", number(amountMax)),
            ("sort", sort == .dateDesc ? nil : .string(sort.rawValue)),
        ])
    }
}

/// 一次查询的结果（B2 的 `AssistantReceiptQuery.run` 出；B1 的答案卡、C2 的批量预览都用它）。
struct AssistantReceiptHits {
    /// 命中的全部行（按 `sort`）；调用方自己切前 3 / 20 行。
    var rows: [Transaction]
    /// 搜索页结果条那一份合计（`search_net`：命中的行带符号相加，按币种分开，主币种在前）。
    var totals: [AssistantMoneyTotal]
    var count: Int { rows.count }

    /// 命中的全部行按钱的方向拆开（`by_dir`，第四轮 W2 / 审查清单 A6）：命中里两个方向都有时才有，否则空。
    /// 例：本期的还款 = 我还小王 £200（out）+ Sam 还我 £24（in），`totals` 照旧是净额 £176，这里给 200 与 24 两格。
    var byDir: [AssistantDirTotal] { AssistantDirTotal.split(rows) }

    /// 返回里的 `by_dir` 那一格（空 = 不出）：`{"GBP": {"in": 24, "out": 200}}` —— 按币种、再按方向（`AssistantDirTotal.object`）。
    var byDirJSON: AssistantJSON? { AssistantDirTotal.object(byDir) }
}

@MainActor
enum AssistantReceiptQuery {

    /// 真的去库里筛：`searchFilterState` → `SearchModel.query` → `SearchEngine.run`（与搜索页逐字同一条路），再按 `sort` 排。
    /// 几家店一起交给引擎（`Query.shopIDs` 本来就是几家之间 OR）；除了几家、标记都要有在引擎的结果上再收一道（`narrowed`）。
    static func run(_ filter: AssistantFilter, ctx: AssistantToolContext) -> AssistantReceiptHits {
        let state = filter.searchFilterState(now: ctx.now)
        var query = SearchModel.query(state, home: StreetSettings.homeCurrency)
        if !filter.shopIDs.isEmpty { query.shopIDs = Set(filter.shopIDs) }
        let found = narrowed(SearchEngine.run(query, context: ctx.modelContext), by: filter, context: ctx.modelContext)
        return AssistantReceiptHits(rows: sorted(found, by: filter.sort),
                                    totals: AssistantMoneyTotal.from(SearchEngine.summary(found).totals))
    }

    /// 引擎之外的两道（第四轮 W8）：除了这几家店 —— 认店同引擎（店名的折叠键对小票的 `category`，关掉的店也算）；
    /// 标记都要有 —— 判标记同引擎（`SearchEngine.has`，「保」要看保修柜）。两样都没有 = 原样。
    static func narrowed(_ rows: [Transaction], by filter: AssistantFilter, context: ModelContext) -> [Transaction] {
        guard !filter.excludeShopIDs.isEmpty || !filter.tagsAll.isEmpty else { return rows }
        var excluded: Set<String> = []
        if !filter.excludeShopIDs.isEmpty {
            let ids = Set(filter.excludeShopIDs)
            let shops = (try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []
            excluded = Set(shops.filter { ids.contains($0.id) }.map { TransactionManager.categoryFoldKey($0.name) })
        }
        let warranty = filter.tagsAll.contains(.warranty) ? SearchEngine.warrantyTransactionIDs(context: context) : []
        return rows.filter { t in
            guard !excluded.contains(TransactionManager.categoryFoldKey(t.category)) else { return false }
            return filter.tagsAll.allSatisfy { SearchEngine.has($0, t, warrantyIDs: warranty) }
        }
    }

    /// `date_desc` = 引擎的顺序（日期新的在前，同一刻记账晚的在前）；`date_asc` = 倒过来；`amount_desc` = 按币种成段（主币种在前，其余按币种码），
    /// 每段里金额绝对值大的在前 —— 不同币种不比大小（第四轮 W2，审查清单 B10-6：原来 ¥5,800 排在 £1,200 前面）；
    /// `created_desc` = 记账时刻新的在前（「最后记的那笔」）。并列时保持引擎的顺序。
    static func sorted(_ rows: [Transaction], by sort: AssistantFilter.Sort, home: String = StreetSettings.homeCurrency) -> [Transaction] {
        let indexed = Array(rows.enumerated())
        switch sort {
        case .dateDesc:
            return rows
        case .dateAsc:
            return rows.reversed()                  // 引擎是日子新的在前、同一刻记账晚的在前；倒过来 = 日子早的在前、同一刻记账早的在前
        case .amountDesc:
            let homeCode = home.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            func code(_ t: Transaction) -> String { t.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
            return indexed.sorted { a, b in
                let ca = code(a.element), cb = code(b.element)
                if ca != cb {
                    if (ca == homeCode) != (cb == homeCode) { return ca == homeCode }
                    return ca < cb
                }
                return abs(a.element.amount) != abs(b.element.amount) ? abs(a.element.amount) > abs(b.element.amount) : a.offset < b.offset
            }.map(\.element)
        case .createdDesc:
            return indexed.sorted { a, b in
                a.element.createdAt != b.element.createdAt ? a.element.createdAt > b.element.createdAt : a.offset < b.offset
            }.map(\.element)
        }
    }
}

// MARK: - handle

/// 最近 8 个筛选、10 分钟有效（照 `KeeperEngine.plans` 的写法：只在内存里）。
@MainActor
final class AssistantHandleStore {

    private var entries: [(handle: String, filter: AssistantFilter, at: Date)] = []
    private var counter = 0

    init() {}

    /// 存一份筛选，回它的句柄（`h_` + 三位 36 进制，这一段对话里不重复）。
    func put(_ filter: AssistantFilter, now: Date) -> String {
        counter += 1
        let handle = "h_" + AssistantHandleStore.base36(counter)
        entries.append((handle, filter, now))
        if entries.count > AssistantLimits.handleCapacity { entries.removeFirst(entries.count - AssistantLimits.handleCapacity) }
        return handle
    }

    /// 取回；不认识或过了 10 分钟 ⇒ nil（工具回 `expired`）。
    func get(_ handle: String, now: Date) -> AssistantFilter? {
        entries.removeAll { now.timeIntervalSince($0.at) > AssistantLimits.handleTTL }
        return entries.first { $0.handle == handle }?.filter
    }

    func reset() {
        entries = []
        counter = 0
    }

    /// 1 → "001"，36 → "010"，46655 → "zzz"（再大就自然变长）。
    static func base36(_ n: Int) -> String {
        let text = String(n, radix: 36)
        return String(repeating: "0", count: max(0, 3 - text.count)) + text
    }
}
