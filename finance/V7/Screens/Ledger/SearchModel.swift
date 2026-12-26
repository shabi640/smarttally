//
//  SearchModel.swift
//  finance · v7 屏幕组 U4（31 搜索：筛选项、结果条、按月分组）
//
//  搜本身全在 E5 `SearchEngine`（`run` / `summary` / `byMonth`、七档 `Mark`）；这里只拼屏上的东西：
//  · 两排筛选（screens.html 31）：店（两家 + 全部）· 月（这个月 / 上个月 + 全部）/ 标记（补记 AA 线上 退款 税 保）· 金额（> £20）。
//    店那两家：先是这次搜到的小票所在的店（张数多的在前），不够两家再补这个月花得最多的店（不算房子 / 订阅这种固定的）——
//    31 屏搜「星巴克」：咖啡（搜到的）+ 吃饭（本月花得最多的非固定店）。选中的店总在里面。店和月都是单选（再点一下 = 全部）；标记多选（之间 OR）。
//    ⚠️ 简报的标记清单多一个「报销」：稿图 31 只有六个，照稿；引擎认 `claim`，要加只多一行 chip。
//  · 结果条：「找到 7 张 │ 一共 £41.80 │ 咖啡铺 · 11 月」—— 合计按币种分开写（`SearchEngine.summary`，⛔ 不跨币种相加）。
//  · 按月分组：最新那个月一张长小票（头「11 月 · 星巴克」），超过 4 行只列前 4 行、合计行写「SUBTOTAL · 还有 3 张」（点合计那一行展开）；
//    更早的月份是一条收起的标题「10 月 · 15 张 · £69.00 · 收起」，点开在下面展开那个月的小票。
//    ⚠️ 稿图 31 选了「11 月」却还列了一条「10 月」—— 月份筛选是硬条件，选了 11 月就只有 11 月；不选月份时才会有更早的月份。
//  · AI 接口批（B2，契约 docs/v7/ai/AI-CONTRACTS.md §2.9）：答案卡「看全部 N 张」带着筛选打开这一页。稿图里没有的五维
//    （自定日期范围、金额区间、币种、资金类型、商户）在两排筛选下面多一排只读芯片把条件印出来（`extraRow`），
//    样子照 31 屏现有的选中芯片（荧光黄），点一下 = 去掉这个条件；结果条第三段不重复它们（只有它们时写「按条件筛」）。
//    十二格状态 → 引擎查询只在 `query` 一处换算：接口那一侧（`AssistantReceiptQuery.run`）也走这一个函数，张数必然相同。
//

import Foundation
import SwiftData

/// 31 屏的筛选状态（页面里的 @State；mockup 的 prepare 用它预填）。
struct SearchFilterState: Hashable {
    var text: String = ""
    var shopID: UUID?
    var monthKey: String?
    var marks: Set<SearchEngine.Mark> = []
    var overAmount: Bool = false
    // —— AI 接口批加的四维（AI-CONTRACTS §2.9；答案卡「看全部 N 张」带过来）。⚠️ 骨架只加了字段：
    //    `SearchModel.query` 怎么换成引擎查询、页面上四颗只读芯片，由单元 B2 实现。——
    /// 自定日期范围：本地日历日 "2026-11-08"，两头都含。
    var dateFrom: String? = nil
    var dateTo: String? = nil
    /// 金额区间（比较绝对值，含端点）。
    var amountMin: Double? = nil
    var amountMax: Double? = nil
    /// 只看一个币种（ISO 4217）。
    var currency: String? = nil
    /// 资金类型（多选 OR）。
    var kinds: Set<SearchEngine.Kind> = []
    /// 商户（忽略大小写的子串）。B2 在契约的十一格之外补的一格：接口的 `merchant` 要原样带过来，张数才对得上。
    var merchant: String? = nil
}

enum SearchModel {

    /// 「> £20」的门槛：小数币种 20、无小数币种 2,000。
    static func amountFloor(_ currency: String) -> Double {
        MoneyRounding.minorUnits(currency) == 0 ? 2_000 : 20
    }

    /// 页面状态 → 引擎查询（⭐ 唯一的换算处：搜索页和接口的 `AssistantReceiptQuery.run` 都走这里）。
    static func query(_ f: SearchFilterState, home: String) -> SearchEngine.Query {
        var q = SearchEngine.Query()
        q.text = f.text
        if let id = f.shopID { q.shopIDs = [id] }
        if let m = f.monthKey { q.monthKeys = [m] }
        q.stickers = f.marks
        q.amountRange = amountRange(f, home: home)
        q.dateRange = dateRange(from: f.dateFrom, to: f.dateTo)
        q.currency = f.currency.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }.flatMap { $0.isEmpty ? nil : $0 }
        q.kinds = f.kinds
        q.merchant = f.merchant.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        return q
    }

    /// 「> £20」与金额区间（都比绝对值、含端点）取交；都没有 = nil。交是空的 ⇒ 一个绝对值永远够不着的区间（什么都不出），
    /// ⛔ 不造 `lo > hi` 的 `ClosedRange`（那会崩）。
    static func amountRange(_ f: SearchFilterState, home: String) -> ClosedRange<Double>? {
        var lo: Double?
        if f.overAmount { lo = amountFloor(home) }
        if let min = f.amountMin { lo = Swift.max(lo ?? min, min) }
        let hi = f.amountMax
        guard lo != nil || hi != nil else { return nil }
        let lower = lo ?? 0, upper = hi ?? Double.greatestFiniteMagnitude
        return lower <= upper ? lower...upper : -2 ... -1
    }

    /// 本地日历日（两头都含）→ 左闭右开的时刻区间：`[from 那天 00:00, to 的第二天 00:00)`。只给一头 = 另一头不设限；
    /// 两头都没有（或都认不出）= nil。日子的加法走 `StreetClock.calendar`（夏令时那天也是整一天）。
    static func dateRange(from: String?, to: String?) -> Range<Date>? {
        let lo = from.flatMap(StreetClock.date(fromDayKey:))
        let toStart = to.flatMap(StreetClock.date(fromDayKey:))
        let hi = toStart.flatMap { StreetClock.calendar.date(byAdding: .day, value: 1, to: $0) }
        guard lo != nil || hi != nil else { return nil }
        let lower = lo ?? .distantPast, upper = hi ?? .distantFuture
        return lower < upper ? lower..<upper : lower..<lower
    }

    /// 31 屏六个标记（照稿的顺序）。
    static let marks: [SearchEngine.Mark] = [.late, .aa, .online, .refund, .tax, .warranty]

    static func markTitle(_ m: SearchEngine.Mark, lang: String) -> String {
        switch m {
        case .late: return L("补记", "LATE", lang)
        case .aa: return "AA"
        case .online: return L("线上", "Online", lang)
        case .refund: return L("退款", "Refund", lang)
        case .tax: return L("税", "Tax", lang)
        case .warranty: return L("保", "Warranty", lang)
        case .claim: return L("报销", "Claim", lang)
        }
    }

    static let shopAllID = "shop:all", monthAllID = "month:all", overID = "amount:over"
    static func markID(_ m: SearchEngine.Mark) -> String { "mark:" + m.rawValue }
    static func shopChipID(_ id: UUID) -> String { "shop:" + id.uuidString }
    static func monthChipID(_ key: String) -> String { "month:" + key }

    /// 店那两家（见文件头）。`hits` = 只按文字搜到的小票；`monthReceipts` = 这个月的小票（找花得最多的店）。
    static func shopChoices(hits: [LedgerReceipt], monthReceipts: [LedgerReceipt], shops: [TransactionCategory],
                            selected: UUID?, home: String, limit: Int = 2) -> [TransactionCategory] {
        let open = shops.filter { !$0.isClosed || $0.id == selected }
        let byKey = Dictionary(shops.map { (TransactionManager.categoryFoldKey($0.name), $0) }, uniquingKeysWith: { a, _ in a })
        var out: [TransactionCategory] = []
        func add(_ c: TransactionCategory?) {
            guard let c, !out.contains(where: { $0.id == c.id }) else { return }
            out.append(c)
        }
        if let selected, let c = shops.first(where: { $0.id == selected }) { add(c) }
        // 搜到的店：张数多的在前
        let hitCounts = Dictionary(grouping: hits.filter { $0.entryKind == nil }) { TransactionManager.categoryFoldKey($0.shop) }
            .mapValues(\.count)
        for (key, _) in hitCounts.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }) {
            if out.count >= limit { break }
            add(byKey[key])
        }
        // 这个月花得最多的店（不算固定的房子 / 订阅）
        let code = LedgerReceipt.code(home)
        var spend: [String: Double] = [:]
        for r in monthReceipts where r.counts && r.currency == code { spend[TransactionManager.categoryFoldKey(r.shop), default: 0] += r.amount }
        let ranked = open.filter { !TrendData.fixedKeys.contains($0.systemKey ?? "") }
            .sorted { a, b in
                let sa = spend[TransactionManager.categoryFoldKey(a.name)] ?? 0, sb = spend[TransactionManager.categoryFoldKey(b.name)] ?? 0
                return sa != sb ? sa > sb : a.sortOrder < b.sortOrder
            }
        for c in ranked where out.count < limit { add(c) }
        return out
    }

    /// 第一排：店 · 月。
    static func firstRow(shops: [TransactionCategory], months: [String], lang: String) -> [STFilterItem] {
        var items: [STFilterItem] = [.label(L("店", "Shops", lang))]
        items += shops.map { .chip(ShopNaming.displayName($0, lang: lang), id: shopChipID($0.id)) }
        items.append(.chip(L("全部", "All", lang), id: shopAllID))
        items.append(.label(L("月", "Month", lang)))
        items += months.map { .chip(PeriodEngine.label($0, lang: lang), id: monthChipID($0)) }
        items.append(.chip(L("全部", "All", lang), id: monthAllID))
        return items
    }

    /// 第二排：标记 · 金额。
    static func secondRow(home: String, lang: String) -> [STFilterItem] {
        var items: [STFilterItem] = [.label(L("标记", "Tags", lang))]
        items += marks.map { .chip(markTitle($0, lang: lang), id: markID($0)) }
        items.append(.label(L("金额", "Amount", lang)))
        items.append(.chip("> " + LedgerFormat.whole(amountFloor(home), home), id: overID))
        return items
    }

    static func selection(_ f: SearchFilterState) -> Set<String> {
        var s: Set<String> = [f.shopID.map(shopChipID) ?? shopAllID, f.monthKey.map(monthChipID) ?? monthAllID]
        for m in f.marks { s.insert(markID(m)) }
        if f.overAmount { s.insert(overID) }
        // 只读那一排：印出来的就是生效的，全部画成选中
        for item in extraItems(f, home: "", lang: "en", now: .distantPast) { s.insert(item.id) }
        return s
    }

    /// 点了一项之后的筛选状态。
    static func apply(_ item: STFilterItem, to f: SearchFilterState) -> SearchFilterState {
        var f = f
        let id = item.id
        if id == shopAllID {
            f.shopID = nil
        } else if id.hasPrefix("shop:"), let uuid = UUID(uuidString: String(id.dropFirst(5))) {
            f.shopID = f.shopID == uuid ? nil : uuid
        } else if id == monthAllID {
            f.monthKey = nil
        } else if id.hasPrefix("month:") {
            let key = String(id.dropFirst(6))
            f.monthKey = f.monthKey == key ? nil : key
        } else if id.hasPrefix("mark:"), let m = SearchEngine.Mark(rawValue: String(id.dropFirst(5))) {
            if f.marks.contains(m) { f.marks.remove(m) } else { f.marks.insert(m) }
        } else if id == overID {
            f.overAmount.toggle()
        } else if id == dateID {
            f.dateFrom = nil; f.dateTo = nil
        } else if id == amountID {
            f.amountMin = nil; f.amountMax = nil
        } else if id == currencyID {
            f.currency = nil
        } else if id == kindsID {
            f.kinds = []
        } else if id == merchantID {
            f.merchant = nil
        }
        return f
    }

    // MARK: - 只读芯片（AI 接口批 B2：「看全部 N 张」带来的五维）

    static let dateID = "ro:date", amountID = "ro:amount", currencyID = "ro:currency", kindsID = "ro:kinds", merchantID = "ro:merchant"

    /// 第三排：前缀「条件」+ 生效的那几颗；一颗都没有 = 空数组（这一排不画）。
    static func extraRow(_ f: SearchFilterState, home: String, lang: String, now: Date) -> [STFilterItem] {
        let items = extraItems(f, home: home, lang: lang, now: now)
        return items.isEmpty ? [] : [.label(L("条件", "Filter", lang))] + items
    }

    /// 五颗里生效的那几颗（顺序：日期 · 金额 · 币种 · 资金类型 · 商户）。
    static func extraItems(_ f: SearchFilterState, home: String, lang: String, now: Date) -> [STFilterItem] {
        var items: [STFilterItem] = []
        if let t = dateText(from: f.dateFrom, to: f.dateTo, lang: lang, now: now) { items.append(.chip(t, id: dateID)) }
        if let t = amountText(min: f.amountMin, max: f.amountMax, currency: f.currency ?? home) { items.append(.chip(t, id: amountID)) }
        if let c = f.currency?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(), !c.isEmpty { items.append(.chip(c, id: currencyID)) }
        if !f.kinds.isEmpty {
            let names = SearchEngine.Kind.allCases.filter(f.kinds.contains).map { kindTitle($0, lang: lang) }
            items.append(.chip(names.joined(separator: " · "), id: kindsID))
        }
        if let m = f.merchant?.trimmingCharacters(in: .whitespacesAndNewlines), !m.isEmpty {
            items.append(.chip(L("商户「\(m)」", "Merchant \"\(m)\"", lang), id: merchantID))
        }
        return items
    }

    /// 资金类型九档的名字（英文照 UI-SPEC §12.1：LENT / BORROWED 这类在别处是大写章，这里是筛选芯片，用首字母大写）。
    static func kindTitle(_ k: SearchEngine.Kind, lang: String) -> String {
        switch k {
        case .spend: return L("消费", "Spending", lang)
        case .refund: return L("退款", "Refund", lang)
        case .income: return L("进账", "Income", lang)
        case .lent: return L("借出", "Lent", lang)
        case .borrowed: return L("借入", "Borrowed", lang)
        case .repayment: return L("还款", "Repayment", lang)
        case .claim: return L("报销", "Claim", lang)
        case .vault: return L("金库", "Vault", lang)
        case .bill: return L("固定账单", "Bills", lang)
        }
    }

    /// 「11.8 – 11.20」/ "8 Nov – 20 Nov"；只给一头「11.8 起」/「到 11.20」；不是今年的日子带年份。认不出 = nil。
    static func dateText(from: String?, to: String?, lang: String, now: Date) -> String? {
        let a = from.flatMap(StreetClock.date(fromDayKey:)).map { dayText($0, lang: lang, now: now) }
        let b = to.flatMap(StreetClock.date(fromDayKey:)).map { dayText($0, lang: lang, now: now) }
        switch (a, b) {
        case let (a?, b?): return a == b ? a : "\(a) – \(b)"
        case let (a?, nil): return L("\(a) 起", "From \(a)", lang)
        case let (nil, b?): return L("到 \(b)", "To \(b)", lang)
        case (nil, nil): return nil
        }
    }

    private static func dayText(_ d: Date, lang: String, now: Date) -> String {
        let cal = StreetClock.calendar
        let base = ShopNaming.isChinese(lang) ? PeriodEngine.monthDot(d) : PeriodEngine.dayMonthEN(d)
        let year = cal.component(.year, from: d)
        guard now != .distantPast, year != cal.component(.year, from: now) else { return base }
        return ShopNaming.isChinese(lang) ? "\(year).\(base)" : "\(base) \(year)"
    }

    /// 「£50 – £200」「≥ £50」「≤ £200」（整数印整数，带小数照币种的小数位）。两头都没有 = nil。
    static func amountText(min: Double?, max: Double?, currency: String) -> String? {
        func money(_ v: Double) -> String { v == v.rounded() ? STMoney.whole(v, currency) : STMoney.exact(v, currency) }
        switch (min, max) {
        case let (a?, b?): return a == b ? money(a) : "\(money(a)) – \(money(b))"
        case let (a?, nil): return "≥ " + money(a)
        case let (nil, b?): return "≤ " + money(b)
        case (nil, nil): return nil
        }
    }

    /// 结果条三段：「找到 7 张」「一共 £41.80」（按币种分开）「咖啡铺 · 11 月」。
    static func stripParts(count: Int, totals: [CurrencyTotal], scope: String, lang: String) -> [STStripPart] {
        let money = totals.isEmpty ? [LedgerFormat.exact(0, StreetSettings.homeCurrency)] : totals.map { LedgerFormat.exact($0.total, $0.currency) }
        return [
            STStripPart(L("找到 \(count) 张", count == 1 ? "Found 1 receipt" : "Found \(count) receipts", lang), bold: ["\(count)"]),
            STStripPart(L("一共 \(money.joined(separator: " · "))", "Total \(money.joined(separator: " · "))", lang), bold: money),
            STStripPart(scope),
        ]
    }

    /// 结果条第三段：选了什么（店「咖啡铺」/ "Coffee shop"、月、标记、金额）；什么都没选「全部小票」。
    static func scopeText(_ f: SearchFilterState, shopName: String?, home: String, lang: String, now: Date = StreetClock.now()) -> String {
        var parts: [String] = []
        if let name = shopName { parts.append(L("\(name)铺", "\(name) shop", lang)) }
        if let m = f.monthKey { parts.append(PeriodEngine.label(m, lang: lang)) }
        for m in marks where f.marks.contains(m) { parts.append(markTitle(m, lang: lang)) }
        if f.overAmount { parts.append("> " + LedgerFormat.whole(amountFloor(home), home)) }
        // 只读那一排的条件已经印在芯片上，这里不再重复（实拍：重复一遍会把「找到 N 张」挤成两行）；只有它们时说一句「按条件筛」
        if parts.isEmpty, !extraItems(f, home: home, lang: lang, now: now).isEmpty { return L("按条件筛", "Filtered", lang) }
        return parts.isEmpty ? L("全部小票", "All receipts", lang) : parts.joined(separator: " · ")
    }

    /// 一行：日期「11.24」· 商家（没有就印店名）· 店 · 备注 · 金额（退款 / 回来的钱绿「+」）。
    static func row(_ t: Transaction, lang: String) -> STReceiptRowModel {
        let shop = ShopNaming.displayName(canonical: t.category, lang: lang)
        let name = t.merchant.trimmingCharacters(in: .whitespaces).isEmpty ? shop : t.merchant
        let note = (t.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return STReceiptRowModel(id: t.id.uuidString, tm: PeriodEngine.monthDot(t.date), n: name,
                                 s: note.isEmpty ? shop : "\(shop) · \(note)",
                                 amount: LedgerFormat.plain(t.amount, t.currencyCode),
                                 kind: t.amount < 0 ? .income : .normal)
    }

    /// 合计金额（小票合计行 / 收起的标题）：按币种分开。
    static func totalsText(_ totals: [CurrencyTotal]) -> String {
        totals.isEmpty ? LedgerFormat.exact(0, StreetSettings.homeCurrency) : LedgerFormat.exactList(totals)
    }

    /// 收起 / 展开的月份标题右边：「15 张 · £69.00 · 收起」/ "15 receipts · £69.00 · collapsed"。
    static func groupRight(count: Int, totals: [CurrencyTotal], expanded: Bool, lang: String) -> String {
        let money = totalsText(totals)
        let receipts = count == 1 ? "1 receipt" : "\(count) receipts"
        return expanded ? L("\(count) 张 · \(money) · 展开", "\(receipts) · \(money) · expanded", lang)
                        : L("\(count) 张 · \(money) · 收起", "\(receipts) · \(money) · collapsed", lang)
    }

    /// 一个月的小票头「11 月 · 星巴克」；没搜字就只写月份。
    static func groupHead(monthKey: String, text: String, lang: String) -> String {
        let label = PeriodEngine.label(monthKey, lang: lang)
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? label : "\(label) · \(t)"
    }

    /// 合计行左边：超过 `visible` 行「SUBTOTAL · 还有 3 张」/ "SUBTOTAL · 3 more"；否则「SUBTOTAL」。
    static func subtotalLabel(hidden: Int, lang: String) -> String {
        hidden > 0 ? L("SUBTOTAL · 还有 \(hidden) 张", "SUBTOTAL · \(hidden) more", lang) : "SUBTOTAL"
    }

    /// 一个月的长小票先列几行。
    static let visibleRows = 4
}
