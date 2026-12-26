//
//  AssistantReadToolsNumbers+Spending.swift
//  finance · v7 AI 接口批 · get_spending（单元 B3；规格 974–1041 行；第四轮 W8 补了现成的数）
//
//  花了多少：合计、笔数、按店 / 商户 / 月 / 天拆开、和别的一段比、最近一笔、日均。口径 `spend_net`：
//  只算店里的小票（`countsTowardSpending`：普通小票 + 退款 + 固定账单打的），退款抵减；进账、借还、报销、金库、充值都不算；**截到今天结束**
//  （同掌柜问账 `KeeperEngine.answer(for:)` 的 `date < endOfToday`）。
//
//  ⭐ 取行只有一条路：B2 的 `AssistantFilter.parse` → `AssistantReceiptQuery.run`（= 搜索页那一份判定），资金类型限定在店里的三档
//    （spend / refund / bill），再按 `countsTowardSpending` 与「到今天结束」收一道。所以：
//    · 答案卡「看全部 N 张」带去搜索页的就是这一份筛选（`handle` 也是它），张数必然相同；搜索页摆不出的筛选（几家店一起、除了某几家）
//      不给「看全部」（`AssistantFilter.searchPageExact`），卡上照样列前 20 张；
//    · 17 档时段 → `LedgerPeriodResolver.range`（1.0，只读）；任意起止日期 → 搜索页的日期范围（左闭右开），与 `PeriodEngine.spendingReceipts`
//      同一个区间写法（单测对拍）；
//    · 合计 `MoneyRounding.displaySum`（账本 / 首页 / 掌柜同一个写法），一币种一行，⛔ 不相加、不折算。
//  ⭐ 和别的一段比（`compare`）—— 比的那一段走同一份筛选（店、商户、搜的字、币种都一样），只换日期；差额只按一个币种算（`code`）：
//    · `previous`：上一期 = `LedgerPeriodResolver.previousRange`（紧邻的上一期，1.0 引擎 delta 的同一个参照系）；任意起止日期 = 紧挨在 `from`
//      前面、同样天数的一段。
//    · `year_ago`（第四轮 W8 · 审查清单 B3「比去年同期」）：同一档时段在一年前的那一刻算出来的那一段（`period.range(now: 一年前)`：
//      按结账日的账期 = 同一个账期键的去年那一期，月 / 季 / 周 / 天同理）；任意起止日期 = `from` 往前一年起、同样天数。
//    · `range`（任意第二段，审查清单 B3「和上上个月比」）：`compare_period`（一档时段）或 `compare_from` / `compare_to`（两头都含），照原样算。
//    `previous` / `year_ago` 在这一段还没过完（含今天）时只比**同样天数**（`KeeperFacts.previousSamePeriod` 的算法：那一段的期首 + 已过的整天，
//    今天算一整天）；`range` 不截。比的那一段过了今天的部分不算（花销口径截到今天结束）。
//    引擎答不了的照实回 `unsupported`：全部时间（没有上一期 / 去年同期）、只给了 `to` 的开头无界区间。
//  ⭐ 日均（第四轮 W8 · 审查清单 B3「这个月平均每天花多少」）：`totals[].per_day` = 那个币种的合计 ÷ `range.days`；`range.days` = 区间里
//    **已经过去的天数（含今天）**，过完了的区间就是全部天数。界面上没有同类的数（电力那句「每天还能 £53」是剩的钱 ÷ 今天之后的天数，
//    往后看的预算，不是花了多少的平均），所以分母取这一条，写进说明并列进 W8-NOTES「要问用户的事」。区间没有起点（全部时间）不给。
//    第五批 W19（RULINGS H5-110 ⑪）：区间起点早于「开始记账那天」时，分母从那天算（新用户问「今年日均」不被没记账的月份摊薄）。
//    「开始记账那天」= 第一次开街那天（`StreetSettings.firstOpenAt`）与库里最早一行（任何档位、任何来源）的日子，两者取早（导进来的旧账也算记过；
//    `recordsStartDay`）。从那天算时 `range.since` 写那一天、`range.days` 从那天数起；`range.from` 照旧是区间的起点（取数不变）。
//    区间整个在那天之前（那天晚于区间的最后一天）：照改前的写法，不出 `since`。
//  ⭐ 几家店一起（`shops`，2–5 家）：`totals` 是它们加起来（按币种），`by_shop` 是逐家（按给的顺序、`code` 那个币种，0 也列）；
//    除了几家（`exclude_shop`）；搜的字（`text`，与 `find_receipts.text` 同一个搜法）—— 判定都在 `AssistantFilter` / `AssistantReceiptQuery`。
//  ⭐ `limit_left`：按一家店问本期、主币种时，店页那一格（`PowerEngine.shopStatus`，电力口径：不含固定账单打的小票）。
//

import Foundation
import SwiftData

struct AssistantToolGetSpending: AssistantTool {
    let name = AssistantToolName.getSpending

    enum GroupBy: String { case none, shop, merchant, month, day }
    enum Compare: String { case none, previous, yearAgo = "year_ago", range }
    enum Metric: String { case total, count, last }

    nonisolated static let defaultTop = 3
    static let maxTop = 10
    /// 分组的键截到多少字（商户名可能很长；一组约 50 字符）。
    static let groupKeyLimit = 24
    /// 筛选只认这几个参数（`AssistantFilter.parse` 还认 kinds / tags / 金额区间，那几个不是这个接口的参数，⛔ 不让它们漏进来）。
    /// `text` / `shops` / `exclude_shop` 是第四轮 W8 加的（审查清单 B3、对方的 T2 / T4）。
    static let filterKeys = ["period", "from", "to", "shop", "shops", "exclude_shop", "merchant", "currency", "text"]
    /// 店里的小票那三档（`SearchEngine.kind(of:)`）—— `countsTowardSpending` 的同一批行。
    static let spendKinds: Set<SearchEngine.Kind> = [.spend, .refund, .bill]

    /// `show: true` 走哪个出口；nil = `ctx.services.presenter`（单测换替身）。
    var presenter: (any AssistantAnswerPresenting)? = nil

    struct Options {
        var groupBy = GroupBy.none
        var top = AssistantToolGetSpending.defaultTop
        var compare = Compare.none
        /// `compare: range` 的第二段：一档时段，或两头的日子（两头都含）。
        var comparePeriod: AssistantPeriod?
        var compareFrom: String?
        var compareTo: String?
        var metric = Metric.total
        var show = false
    }

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        if let bad = AssistantNumbers.requireObject(input, lang) { return bad }
        let options: Options
        switch Self.options(input, lang) {
        case .failure(let e): return .failed(e)
        case .success(let o): options = o
        }

        var sub: [String: AssistantJSON] = [:]
        for key in Self.filterKeys { if let v = input[key] { sub[key] = v } }
        var filter: AssistantFilter
        switch AssistantFilter.parse(.object(sub), ctx: ctx) {
        case .failure(let e): return .failed(e)
        case .success(let f): filter = f
        }
        if filter.period == nil, filter.from == nil, filter.to == nil { filter.period = .thisPeriod }
        filter.kinds = Self.spendKinds

        let unbounded = filter.period == .all || (filter.period == nil && filter.from == nil)
        if unbounded, options.compare == .previous {
            return .failed(AssistantToolError(.unsupported, L("这段时间没有「上一期」可比：全部时间、或者没有起点的区间都比不了。",
                                                              "There's no previous period to compare with for all time or a range with no start.", lang)))
        }
        if unbounded, options.compare == .yearAgo {
            return .failed(AssistantToolError(.unsupported, L("这段时间没有「去年同期」可比：全部时间、或者没有起点的区间都比不了。",
                                                              "There's no same stretch a year earlier for all time or a range with no start.", lang)))
        }

        let result = AssistantNumbers.reading(at: ctx.now) { Self.compute(filter, options, ctx: ctx) }
        var shown: Bool?
        if options.show {
            let out = presenter ?? ctx.services.presenter
            shown = AssistantNumbers.reading(at: ctx.now) { Self.present(result, filter: filter, options: options, out: out, ctx: ctx) }
        }
        let handle = ctx.services.handles.put(result.handleFilter, now: ctx.now)
        var shownGroups = min(options.top, result.groups.count)
        var lean = 0
        let value = AssistantNumbers.fit(name.maxResultChars, make: {
            Self.json(result, options: options, groupsShown: shownGroups, lean: lean, handle: handle, shown: shown, lang: lang)
        }, trim: {
            // 先少给分组（原来就这样）；分组给完了还放不下（几家店一起 + 分组 + 比 + 最近一笔都要），再依次瘦身（`lean`，见 `json`）
            if shownGroups > 0 { shownGroups -= 1; return true }
            guard lean < Self.maxLean else { return false }
            lean += 1
            return true
        })
        return .ok(value)
    }

    // MARK: 入参

    static func options(_ input: AssistantJSON, _ lang: String) -> Result<Options, AssistantToolError> {
        func bad(_ zh: String, _ en: String) -> Result<Options, AssistantToolError> {
            .failure(AssistantToolError(.invalid, L(zh: zh, en: en, lang)))
        }
        var o = Options()
        if let raw = input["group_by"] {
            guard let s = raw.stringValue, let g = GroupBy(rawValue: s) else { return bad("group_by 的取值不对。", "group_by isn't one of the allowed values.") }
            o.groupBy = g
        }
        if let raw = input["top"] {
            guard let n = raw.intValue, n >= 1 else { return bad("top 要是 1 到 10 的整数。", "top must be a whole number from 1 to 10.") }
            o.top = min(n, maxTop)
        }
        var compareGiven = false
        if let raw = input["compare"] {
            guard let s = raw.stringValue, let c = Compare(rawValue: s) else { return bad("compare 的取值不对。", "compare isn't one of the allowed values.") }
            o.compare = c
            compareGiven = true
        }
        // 任意第二段（compare: range）：一档时段，或两头的日子
        if let raw = input["compare_period"] {
            guard let s = raw.stringValue, let p = AssistantPeriod(rawValue: s), p != .all else {
                return bad("compare_period 的取值不对（全部时间比不了）。", "compare_period isn't one of the allowed values (all can't be compared).")
            }
            o.comparePeriod = p
        }
        for key in ["compare_from", "compare_to"] {
            guard let raw = input[key] else { continue }
            guard let s = raw.stringValue, StreetClock.date(fromDayKey: s) != nil else {
                return bad("日期要写成 2026-11-08 这样。", "Dates must look like 2026-11-08.")
            }
            if key == "compare_from" { o.compareFrom = s } else { o.compareTo = s }
        }
        let hasSecond = o.comparePeriod != nil || o.compareFrom != nil || o.compareTo != nil
        if hasSecond {
            if compareGiven, o.compare != .range {
                return bad("compare_period / compare_from / compare_to 只配 compare: range。",
                           "compare_period, compare_from and compare_to only go with compare range.")
            }
            o.compare = .range
            if o.comparePeriod != nil, o.compareFrom != nil || o.compareTo != nil {
                return bad("compare_period 和 compare_from / compare_to 只能给一种。", "Use either compare_period or compare_from/compare_to, not both.")
            }
            if o.comparePeriod == nil, o.compareFrom == nil || o.compareTo == nil {
                return bad("compare_from 和 compare_to 要一起给。", "Give both compare_from and compare_to.")
            }
            if let a = o.compareFrom, let b = o.compareTo, a > b {
                return bad("compare_from 晚于 compare_to 了。", "compare_from is later than compare_to.")
            }
        } else if o.compare == .range {
            return bad("compare: range 要给 compare_period，或者 compare_from 加 compare_to。",
                       "compare range needs compare_period, or compare_from and compare_to.")
        }
        if let raw = input["metric"] {
            guard let s = raw.stringValue, let m = Metric(rawValue: s) else { return bad("metric 的取值不对。", "metric isn't one of the allowed values.") }
            o.metric = m
        }
        guard let show = AssistantNumbers.showFlag(input) else { return bad("show 要是 true 或 false。", "show must be true or false.") }
        o.show = show
        return .success(o)
    }

    // MARK: 算

    struct Group {
        var key: String
        var total: Double
        var count: Int
    }

    struct Delta {
        var vs: Compare
        var cur: String
        /// nil = 比的那一段这个币种一张都没有（同首页 / 掌柜：不说多了多少）。
        var diff: Double?
        var previousTotal: Double
        var previousFrom: String
        var previousTo: String
    }

    struct Computed {
        /// spend_net 的行（全部币种），日期新的在前。
        var rows: [Transaction]
        var totals: [AssistantMoneyTotal]
        /// 分组、差额、卡上的大数用哪个币种（`currency` 给了用它；否则有主币种用主币种，再否则第一个）。
        var code: String
        var rangeFrom: String?
        var rangeTo: String?
        var rangeKind: String
        var toToday: Bool
        /// 区间里已经过去的天数（含今天）；区间没有起点 = nil，还没开始 = 0（日均的分母，见文件头）。
        /// 区间起点早于开始记账那天时从那天数起（W19）。
        var days: Int?
        /// 日均从哪天数起（W19）：只在区间起点早于开始记账那天、那天又不晚于区间最后一天时有值。
        var since: String? = nil
        /// 分组（全部，已排好）。
        var groups: [Group]
        /// `shops` 给了两家以上时逐家（按给的顺序，`code` 那个币种）。
        var byShop: [Group]
        var delta: Delta?
        var limit: PowerEngine.ShopLimitStatus?
        /// 给 `handle` / 「看全部」的那一份筛选（截到今天时把相对时段换成定死的两头日子，张数才对得上）。
        var handleFilter: AssistantFilter
    }

    /// 取数（调用方已经把全局时钟钉在 `ctx.now`）。
    @MainActor
    static func compute(_ filter: AssistantFilter, _ options: Options, ctx: AssistantToolContext) -> Computed {
        let now = ctx.now
        let home = E2Ledger.homeCurrency
        let todayKey = StreetClock.dayKey(now)
        let endOfToday = KeeperFacts.endOfToday(now)
        let hits = AssistantReceiptQuery.run(filter, ctx: ctx)
        let rows = hits.rows.filter { $0.countsTowardSpending && $0.date < endOfToday }
            .sorted { $0.date != $1.date ? $0.date > $1.date : $0.createdAt > $1.createdAt }

        // 区间：截到今天
        let bounds = filter.dayBounds(now: now)
        let full = filter.dateRange(now: now)
        let toToday = (full?.upperBound ?? .distantFuture) > endOfToday && (bounds.from ?? todayKey) <= todayKey
        let rangeTo = toToday ? todayKey : bounds.to
        var handleFilter = filter
        if hits.rows.contains(where: { $0.date >= endOfToday }) {
            handleFilter.period = nil
            handleFilter.from = bounds.from
            handleFilter.to = todayKey
        }

        var totals = AssistantNumbers.totals(rows, home: home)
        let code = filter.currency ?? (totals.contains { $0.cur == home } ? home : totals.first?.cur ?? home)
        if totals.isEmpty { totals = [AssistantMoneyTotal(cur: code, total: 0, count: 0)] }
        let codeRows = rows.filter { E2Ledger.code($0.currencyCode) == code }

        let since = countedSince(from: bounds.from, to: rangeTo, start: recordsStartDay(context: ctx.modelContext))
        var computed = Computed(rows: rows, totals: totals, code: code, rangeFrom: bounds.from, rangeTo: rangeTo,
                                rangeKind: filter.rangeKind ?? "all", toToday: toToday,
                                days: passedDays(from: since ?? bounds.from, to: rangeTo, today: todayKey),
                                groups: groups(codeRows, by: options.groupBy, code: code, lang: ctx.lang),
                                byShop: byShop(codeRows, filter: filter, code: code, lang: ctx.lang),
                                delta: nil, limit: nil, handleFilter: handleFilter)
        computed.since = since
        if options.compare != .none,
           let other = comparedRange(filter, options: options, from: bounds.from, to: rangeTo, toToday: toToday, full: full, now: now) {
            computed.delta = delta(filter, other: other, vs: options.compare, total: E2Ledger.sum(codeRows, currency: code), code: code, ctx: ctx)
        }
        if filter.period == .thisPeriod, code == home, let id = filter.shopID, let shop = ShopsEngine.shop(id: id, context: ctx.modelContext) {
            computed.limit = PowerEngine.shopStatus(shop, context: ctx.modelContext)
        }
        return computed
    }

    /// 开始记账那天（YYYY-MM-DD；W19，见文件头）：第一次开街那天与库里最早一行的日子取早；两样都没有 = nil。
    /// 最早一行按 `date` 升序取 1 行（`fetchLimit = 1`）。
    @MainActor
    static func recordsStartDay(context: ModelContext) -> String? {
        var descriptor = FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .forward)])
        descriptor.fetchLimit = 1
        let first = ((try? context.fetch(descriptor)) ?? []).first.map { StreetClock.dayKey($0.date) }
        let opened = StreetSettings.firstOpenAt.map(StreetClock.dayKey)
        return [first, opened].compactMap { $0 }.min()
    }

    /// 日均从哪天数起：区间起点早于 `start`、`start` 又不晚于区间最后一天（`to`，没有 = 不封顶）⇒ `start`；否则 nil（照区间起点数）。
    static func countedSince(from: String?, to: String?, start: String?) -> String? {
        guard let from, let start, from < start else { return nil }
        if let to, start > to { return nil }
        return start
    }

    /// 区间里已经过去的天数（含今天）：`from` 到 `min(to, 今天)` 两头都含；没有起点 = nil；还没开始 = 0。
    static func passedDays(from: String?, to: String?, today: String) -> Int? {
        guard let from, let start = StreetClock.date(fromDayKey: from) else { return nil }
        let lastKey = min(to ?? today, today)                       // YYYY-MM-DD 按字典序就是按日子
        guard from <= lastKey, let last = StreetClock.date(fromDayKey: lastKey) else { return 0 }
        return PeriodEngine.days(from: start, to: last) + 1
    }

    /// 分组：店 / 商户按钱数从多到少；月 / 天按日子先后，超过 `top` 时留最近的几段（其余合进 `other`，见 `json`）。
    @MainActor
    static func groups(_ rows: [Transaction], by groupBy: GroupBy, code: String, lang: String) -> [Group] {
        guard groupBy != .none else { return [] }
        var order: [String] = []
        var names: [String: String] = [:]
        var buckets: [String: [Transaction]] = [:]
        for t in rows.reversed() {      // 旧 → 新，名字留最早那张上的写法
            let shop = ShopNaming.displayName(canonical: t.category, lang: lang)
            let id: String, label: String
            switch groupBy {
            case .shop:
                id = E2Ledger.foldKey(t.category); label = shop
            case .merchant:
                let m = t.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
                id = m.isEmpty ? "\u{1}" + E2Ledger.foldKey(t.category) : ShopNaming.foldKey(m); label = m.isEmpty ? shop : m
            case .month:
                id = String(StreetClock.dayKey(t.date).prefix(7)); label = id
            case .day:
                id = StreetClock.dayKey(t.date); label = id
            case .none:
                continue
            }
            if buckets[id] == nil { order.append(id); names[id] = AssistantRow.clip(label, groupKeyLimit) }
            buckets[id, default: []].append(t)
        }
        let all = order.map { id -> Group in
            let group = buckets[id] ?? []
            return Group(key: names[id] ?? id, total: E2Ledger.sum(group, currency: code), count: group.count)
        }
        switch groupBy {
        case .month, .day:
            return all.sorted { $0.key > $1.key }           // 新的在前（切 top 时留最近的），出的时候再按先后排
        default:
            return all.sorted { a, b in
                if a.total != b.total { return a.total > b.total }
                if a.count != b.count { return a.count > b.count }
                return a.key < b.key
            }
        }
    }

    /// `shops` 给了两家以上时逐家：按给的顺序，`code` 那个币种，一张都没有的店也列（0）。认店同搜索引擎：店名的折叠键对小票的 `category`。
    @MainActor
    static func byShop(_ rows: [Transaction], filter: AssistantFilter, code: String, lang: String) -> [Group] {
        guard filter.shopIDs.count > 1 else { return [] }
        return filter.shopNames.map { name in
            let key = E2Ledger.foldKey(name)
            let mine = rows.filter { E2Ledger.foldKey($0.category) == key }
            return Group(key: AssistantRow.clip(ShopNaming.displayName(canonical: name, lang: lang), groupKeyLimit),
                         total: E2Ledger.sum(mine, currency: code), count: mine.count)
        }
    }

    /// 比的那一段（左闭右开，见文件头）。nil = 没有可比的。
    @MainActor
    static func comparedRange(_ filter: AssistantFilter, options: Options, from: String?, to: String?, toToday: Bool,
                              full: Range<Date>?, now: Date) -> Range<Date>? {
        let cal = StreetClock.calendar
        let startDay = PeriodEngine.normalizedBillingDay(StreetSettings.billingDay)
        /// 这一段还没过完时，比的那一段只取同样天数（那一段的期首 + 已过的整天，今天算一整天）。
        func sameDays(_ r: Range<Date>) -> Range<Date> {
            guard toToday, let start = full?.lowerBound else { return r }
            let elapsed = PeriodEngine.days(from: start, to: now) + 1
            let end = min(r.upperBound, cal.date(byAdding: .day, value: elapsed, to: cal.startOfDay(for: r.lowerBound)) ?? r.upperBound)
            return r.lowerBound..<end
        }
        /// 任意起止日期：`from` 到 `to` 有几天（两头都含）。
        func length() -> (start: Date, days: Int)? {
            guard let from, let to, let start = StreetClock.date(fromDayKey: from), let last = StreetClock.date(fromDayKey: to) else { return nil }
            return (start, max(PeriodEngine.days(from: start, to: last) + 1, 1))
        }
        switch options.compare {
        case .none:
            return nil
        case .previous:
            if let period = filter.period {
                guard let prev = LedgerPeriodResolver.previousRange(period.ledgerPeriod, now: now, calendar: cal, startDay: startDay) else { return nil }
                return sameDays(prev.start..<prev.end)
            }
            guard let span = length(), let prevStart = cal.date(byAdding: .day, value: -span.days, to: span.start) else { return nil }
            return prevStart..<span.start
        case .yearAgo:
            if let period = filter.period {
                guard let yearAgo = cal.date(byAdding: .year, value: -1, to: now), let r = period.range(now: yearAgo) else { return nil }
                return sameDays(r)
            }
            guard let span = length(), let start = cal.date(byAdding: .year, value: -1, to: span.start),
                  let end = cal.date(byAdding: .day, value: span.days, to: start) else { return nil }
            return start..<end
        case .range:
            if let p = options.comparePeriod { return p.range(now: now) }
            return SearchModel.dateRange(from: options.compareFrom, to: options.compareTo)
        }
    }

    /// 比的那一段的合计与差额（同一份筛选，只换日期；花销口径截到今天结束）。
    @MainActor
    static func delta(_ filter: AssistantFilter, other: Range<Date>, vs: Compare, total: Double, code: String,
                      ctx: AssistantToolContext) -> Delta? {
        guard other.lowerBound < other.upperBound else { return nil }
        let endOfToday = KeeperFacts.endOfToday(ctx.now)
        // 比的那一段伸到今天以后的部分没有可算的小票：日子也只报到今天（整段都在以后的照原样报，那时一张都没有）
        let upper = other.lowerBound < endOfToday ? min(other.upperBound, endOfToday) : other.upperBound
        var pf = filter
        pf.period = nil
        pf.from = StreetClock.dayKey(other.lowerBound)
        pf.to = StreetClock.dayKey(upper.addingTimeInterval(-1))
        let prevRows = AssistantReceiptQuery.run(pf, ctx: ctx).rows.filter {
            $0.countsTowardSpending && $0.date < endOfToday && E2Ledger.code($0.currencyCode) == code
        }
        let prevTotal = E2Ledger.sum(prevRows, currency: code)
        return Delta(vs: vs, cur: code, diff: prevRows.isEmpty ? nil : MoneyRounding.round(total - prevTotal, to: code),
                     previousTotal: prevTotal, previousFrom: pf.from ?? "", previousTo: pf.to ?? "")
    }

    // MARK: 返回

    /// 放不下时分组给完之后的三步瘦身：1 = `last` 只留 id / 日子 / 商户 / 金额 / 币种 / 方向；2 = `by_shop` 不带张数；3 = 不带 `other`。
    static let maxLean = 3

    @MainActor
    static func json(_ c: Computed, options: Options, groupsShown: Int, lean: Int = 0, handle: String, shown: Bool?,
                     lang: String) -> AssistantJSON {
        let code = c.code
        let days = (c.days ?? 0) > 0 ? c.days : nil
        let totals: [AssistantJSON] = c.totals.map { t in
            guard let days, case .object(var o) = t.json else { return t.json }
            o["per_day"] = AssistantNumbers.money(t.total / Double(days), t.cur)
            return .object(o)
        }
        var pairs: [(String, AssistantJSON?)] = [
            ("basis", .string(AssistantBasis.spendNet.rawValue)),
            ("range", .compact([("from", c.rangeFrom.map(AssistantJSON.string)), ("to", c.rangeTo.map(AssistantJSON.string)),
                                ("since", c.since.map(AssistantJSON.string)),
                                ("kind", .string(c.rangeKind)), ("to_today", c.toToday ? .bool(true) : nil),
                                ("days", days.map { AssistantJSON.number(Double($0)) })])),
            ("totals", .array(totals)),
        ]
        let groupJSON = { (g: Group) -> AssistantJSON in
            ["key": .string(g.key), "total": AssistantNumbers.money(g.total, code), "count": .number(Double(g.count))]
        }
        if c.totals.count > 1, options.groupBy != .none || !c.byShop.isEmpty { pairs.append(("group_cur", .string(code))) }
        if options.groupBy != .none {
            let n = min(options.top, groupsShown)
            var shownGroups = Array(c.groups.prefix(n))
            let rest = c.groups.dropFirst(n)
            if options.groupBy == .month || options.groupBy == .day { shownGroups.sort { $0.key < $1.key } }
            pairs.append(("groups", .array(shownGroups.map(groupJSON))))
            if !rest.isEmpty, lean < 3 {
                // W10 跟进三 ④：没列出来的组 = `groups` 组、合起来 `count` 张（和每组的 `count` 同一个意思）。
                // 原来那一格叫 `n`（组数），旁边每组的 `count` 是张数，模型把 `n: 3` 说成「3 张小票」（实际 3 个月、二十几张）。
                pairs.append(("other", ["groups": .number(Double(rest.count)),
                                        "count": .number(Double(rest.reduce(0) { $0 + $1.count })),
                                        "total": AssistantNumbers.money(E2Ledger.sum(rest.map(\.total), currency: code), code)]))
            }
        }
        if !c.byShop.isEmpty {
            pairs.append(("by_shop", .array(c.byShop.map { (g: Group) -> AssistantJSON in
                .compact([("shop", .string(g.key)), ("total", AssistantNumbers.money(g.total, code)),
                          ("count", lean < 2 ? .number(Double(g.count)) : nil)])
            })))
        }
        if let d = c.delta {
            pairs.append(("delta", .compact([("vs", d.vs == .previous ? nil : .string(d.vs.rawValue)),
                                             ("cur", .string(d.cur)),
                                             ("diff", d.diff.map { AssistantNumbers.money($0, d.cur) }),
                                             ("prev_total", AssistantNumbers.money(d.previousTotal, d.cur)),
                                             ("no_previous", d.diff == nil ? .bool(true) : nil),
                                             ("prev_range", ["from": .string(d.previousFrom), "to": .string(d.previousTo)])])))
        }
        if options.metric == .last, let t = c.rows.first {
            let id = AssistantShortID.unique([t.id], context: t.modelContext)[t.id]
            var row = AssistantRow.json(t, lang: lang, shortID: id)
            if lean >= 1, case .object(let fields) = row {
                row = .object(fields.filter { ["id", "date", "merchant", "amount", "cur", "dir"].contains($0.key) })
            }
            pairs.append(("last", row))
        }
        if let l = c.limit { pairs.append(("limit_left", AssistantNumbers.money(l.left, E2Ledger.code(l.currencyCode)))) }
        pairs.append(("handle", .string(handle)))
        if let shown { pairs.append(("shown", .bool(shown))) }
        return .compact(pairs)
    }

    // MARK: show: true

    /// 掌柜问账那张答案卡（15 屏的拼法：标题「COFFEE · 11 月到今天」、大数、「10 张 · 星巴克 7 张」、口径小字、命中的小票 ≤ 20、
    /// 卡底「看全部 N 张」或「去某某铺 ›」）。问张数（`count`）/ 上一次（`last`）那两种照旧是一句事实句。
    @MainActor
    static func present(_ c: Computed, filter: AssistantFilter, options: Options, out: any AssistantAnswerPresenting,
                        ctx: AssistantToolContext) -> Bool {
        let lang = ctx.lang
        let code = c.code
        let codeRows = c.rows.filter { E2Ledger.code($0.currencyCode) == code }
        let billingDay = StreetSettings.billingDay
        let periodLabel: String
        if let p = filter.period {
            periodLabel = KeeperCopy.periodLabel(p.ledgerPeriod, now: ctx.now, billingDay: billingDay, lang)
        } else {
            periodLabel = SearchModel.dateText(from: c.rangeFrom, to: c.rangeTo, lang: lang, now: ctx.now) ?? ""
        }
        let k = KeeperCopy.answerTitle(subject: cardSubject(filter, lang: lang), periodLabel: periodLabel)

        let big: String
        let text: String
        // 问合计（`.total`）时卡上的几样照掌柜引擎那条路的同一张卡摆（稿图 15；`KeeperChatMapper.answerParts`）：
        // 大数旁边「**10 张** · 星巴克 7 张」、口径小字、问的是一家开着的店时卡底「去咖啡铺 ›」。
        // 「比上月同期…」「额度还剩…」「日均…」不印在卡上：这些数在返回里（`delta` / `limit_left` / `per_day`），由模型那一句去说。
        var cardText: KeeperSay?
        var note: String?
        var shopLink: KeeperCardLink?
        var ids = codeRows.map(\.id)
        switch options.metric {
        case .total:
            let total = E2Ledger.sum(codeRows, currency: code)
            big = KeeperMoney.exact(total, code)
            let isCurrent = filter.period == .thisPeriod || filter.period == .thisMonth
            let top = topMerchant(codeRows, filter: filter)
            // 卡上那句「比上月同期多 £x」只说紧邻的上一期（去年同期 / 别的一段由模型那一句说）
            let previousDiff = c.delta?.vs == .previous ? c.delta?.diff : nil
            text = KeeperCopy.answerText(count: codeRows.count, top: top,
                                         delta: isCurrent ? previousDiff : nil, billingDay: billingDay,
                                         limit: c.limit?.limit, left: c.limit?.left, code: code, lang)
            let lead = KeeperChatMapper.answerCount(codeRows.count, lang: lang)
            let line = top.map { "\(lead) · \(KeeperChatMapper.answerTop(KeeperAnswerTop(name: $0.name, count: $0.count), lang: lang))" } ?? lead
            cardText = KeeperSay(line, bold: [lead])
            note = codeRows.isEmpty ? nil : KeeperCopy.spendNote(lang)
            if filter.merchant == nil, let id = filter.shopID, let row = ShopsEngine.shop(id: id, context: ctx.modelContext), !row.isClosed {
                shopLink = KeeperCardLink(KeeperChatMapper.shopLink(ShopNaming.displayName(row, lang: lang), lang: lang),
                                          .route(.shop(id), channel: .street))
            }
        case .count:
            big = "\(codeRows.count)"
            text = L("这段时间记了 \(codeRows.count) 张。", "\(KeeperCopy.receipts(codeRows.count, lang)) in that stretch.", lang)
        case .last:
            guard let t = c.rows.first else {
                big = KeeperMoney.exact(0, code)
                text = L("这段时间一张都没有。", "Nothing in that stretch.", lang)
                ids = []
                break
            }
            let cur = E2Ledger.code(t.currencyCode)
            big = KeeperMoney.exact(t.amount, cur)
            let when = KeeperCopy.relativeDay(t.date, now: ctx.now, lang)
            text = L("上次是\(when)，\(t.merchant) \(KeeperMoney.exact(t.amount, cur))。",
                     "Last one was \(when): \(t.merchant) \(KeeperMoney.exact(t.amount, cur)).", lang)
            ids = [t.id]
        }
        // 别的币种（第五轮 R5A · 稿图 187，UI-SPEC §3.24「对所有答案卡都一样」）：大数和张数只算主币种（`codeRows`）；
        // 别的币种不再接在那一句 / 口径小字后面，在大数下面单起一行「另有 ¥58,900 · 23 张 · 不和英镑相加」（稿图数据集问 10 月：日元街 ¥58,900 · 23 张，`MockupBuilder.buildYen`；`others`，画的时候拼），
        // 下面的行在主币种后面接上别的币种的（截前 20 行之前先排好，主币种的先占位）。
        var others: KeeperAnswerOthers?
        if options.metric != .last {
            let items = c.totals.filter { $0.cur != code && ($0.count ?? 0) > 0 }
                .map { KeeperAnswerOthers.Item(code: $0.cur, total: abs($0.total), count: $0.count ?? 0) }
            if !items.isEmpty {
                others = KeeperAnswerOthers(main: code, items: items, unit: .receipts)
                let foreign = AssistantAnswerCurrencies.mainFirst(c.rows.filter { E2Ledger.code($0.currencyCode) != code },
                                                                  main: code, currency: \.currencyCode)
                ids += foreign.map(\.id)
            }
        }

        // 「看全部 N 张」去搜索页：只在搜索页摆得出这份筛选时给（几家店一起、除了某几家它摆不出来，带过去的张数会对不上；卡上照样列前 20 张）
        var more: KeeperCardLink?
        if options.metric != .last, codeRows.count > AssistantLimits.readMaxRows, c.handleFilter.searchPageExact {
            var f = c.handleFilter
            if c.totals.count > 1 { f.currency = code }
            more = KeeperCardLink(KeeperChatCopy.seeAll(codeRows.count, lang), .route(.search(f.searchFilterState(now: ctx.now)), channel: .ledger))
        }
        var chips: [KeeperChip] = []
        switch filter.period {
        case .thisPeriod?, .thisMonth?: chips.append(KeeperChip(KeeperCopy.chipLastPeriod(lang)))
        case .lastPeriod?, .lastMonth?: chips.append(KeeperChip(KeeperCopy.chipThisPeriod(lang)))
        default: break
        }
        // 卡底右边只有一颗：超过 20 张给「看全部 N 张 ›」，否则问的是一家店就给「去某某铺 ›」。
        let card = KeeperAnswerCardModel(k: k, big: big, text: cardText ?? KeeperSay(text, bold: KeeperFormat.answerBold(text)),
                                         note: note,
                                         receiptIDs: Array(ids.prefix(AssistantLimits.readMaxRows)),
                                         total: options.metric == .last ? ids.count : codeRows.count,
                                         more: more ?? shopLink, chips: chips, others: others)
        return out.showAnswer(card, tool: .getSpending, view: "answer", filter: c.handleFilter.json,
                              count: c.rows.count, totals: c.totals, ctx: ctx)
    }

    /// 卡的小标题里「问的是什么」：商户 > 一家店 > 几家店（「COFFEE + FOOD」）> 除了几家 > 搜的字；都没有 = 只印时段。
    /// 店名照一家店那张卡的写法用库里的名字（标题整行大写）。
    static func cardSubject(_ filter: AssistantFilter, lang: String) -> String? {
        if let m = filter.merchant { return m }
        if let s = filter.shopName { return s }
        if !filter.shopNames.isEmpty { return filter.shopNames.joined(separator: " + ") }
        if !filter.excludeShopNames.isEmpty { return L("除了 ", "Excl. ", lang) + filter.excludeShopNames.joined(separator: " · ") }
        if let t = filter.text { return L("「\(t)」", "\"\(t)\"", lang) }
        return nil
    }

    /// 按店问时的「星巴克 7 张」（照 `KeeperEngine.answer(for:)` 的判法：正数小票按商户数张，至少两家、最多的那家 ≥ 2 张）。
    static func topMerchant(_ rows: [Transaction], filter: AssistantFilter) -> (name: String, count: Int)? {
        guard filter.shopID != nil, filter.merchant == nil else { return nil }
        let counts = Dictionary(grouping: rows.filter { $0.amount > 0 }, by: { $0.merchant }).mapValues(\.count)
        guard counts.count >= 2,
              let best = counts.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }),
              best.value >= 2 else { return nil }
        return (best.key, best.value)
    }
}
