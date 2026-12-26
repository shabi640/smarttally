//
//  SearchEngine.swift
//  finance · v7 引擎 E5（契约 §5.5 `SearchEngine`；UI-SPEC §3.12「搜索和筛选（31）」、§8「搜索」）
//
//  31 屏：搜店名、备注、金额；筛店、月份、标记、金额范围；关掉的店的小票也搜得到；结果按日期新的在前，
//  条「找到几张 · 一共多少」（按币种分开，⛔ 不跨币种相加），按月分组。
//
//  口径：
//  · 文字（`text`）包 1.0 的 `SearchQuery`：空白切词、词之间 AND、每个词任一解释命中即可 ——
//    商家 / 备注（小票备注 `note` 与报税备注 `taxNote` 都算：R3 之前报税备注就写在 `note` 里、搜得到，拆成两格之后照样搜得到）/
//    店名（库里的名字 + 中英两种显示名，「咖啡」「Coffee」都认；31 屏说明「搜店名、备注、金额」）、
//    金额（`AmountSearch` 的宽松匹配：输 24.5 = [24.5, 24.6)、输 24 = [24, 25)，退款按绝对值）、月份名 / 年份。
//    ⚠️ 只比原币金额（不传汇率表）：v7 的小票只印原币，外币各自一条街，没有「≈ 折算」可对。
//  · 店（`shopIDs`）：`TransactionCategory.id` → 那家店的 `name`（含关掉的店），小票 `category` 按折叠键对；几家之间 OR。
//  · 月（`monthKeys`）：**日历月** "2026-11"（不跟结账日走：31 屏的「11 月」）；几个月之间 OR。
//  · 标记（`stickers`）：几张之间 OR（选了「补记」「AA」= 两种都列）；见 `Mark`。
//  · 币种（`currency`）：trim + 大写后相等。金额范围（`amountRange`）：按金额绝对值（退款 £35 落在 20…∞ 里）。
//  · 日期范围（`dateRange`，AI 接口批 B2）：左闭右开 `[lo, hi)`，与月份同时给时两个都生效（AND）。
//  · 资金类型（`kinds`，AI 接口批 B2）：九档之间 OR；一张小票恰好落在一档（`kind(of:)`，判定表见那个函数）。
//  · 商户（`merchant`，AI 接口批 B2 在契约之外补的一维）：忽略大小写的子串，口径照 1.0 的 `LedgerRowMatcher`（借贷行按词边界）。
//    为什么要它：接口的 `merchant` 参数要能原样带到搜索页，答案卡与搜索页的张数才是同一份判定（docs/v7/ai/B2-NOTES.md ③）。
//  · 不同维度之间 AND。所有维度都空 = 全部小票（含钱庄的行：进账、借还、存取也是一张张小票）。
//

import Foundation
import SwiftData

enum SearchEngine {

    /// 31 屏的标记。⚠️ 契约写的是 `Set<Sticker>`，但 `Sticker`（E7 的 KeeperTypes）只有六张贴纸、没有「补记」，
    /// 而且不在本分支：这里用自己的七档，rawValue 与 `Sticker` 的六个 case 一一相同（合流后 `Mark(rawValue: sticker.rawValue)`）。
    enum Mark: String, CaseIterable, Codable, Hashable, Sendable {
        /// 补记（`isLateEntry`）
        case late
        /// AA（`isAA`）
        case aa
        /// 线上（`isOnline`）
        case online
        /// 退款：店里的小票金额为负（进账、借还的回款也是负数，但不是退款）
        case refund
        /// 税（`isTax`）
        case tax
        /// 保：`warrantyUntil != nil`，或保修柜里有一件指着这张小票（`WarrantyItem.transactionID`，过保收起的也算）
        case warranty
        /// 报销（`isClaim`）
        case claim
    }

    /// 资金类型（AI 接口批：读取 / 展示 / 批量接口的 `kinds` 九档，规格 §4.4 `show_receipts`）。
    /// 一张小票恰好落在一档里；判定在 `kind(of:)`（契约 docs/v7/ai/AI-CONTRACTS.md §2.4 的表，B2 逐条对过源码）。
    enum Kind: String, CaseIterable, Codable, Hashable, Sendable {
        case spend, refund, income, lent, borrowed, repayment, claim, vault, bill
    }

    /// 一张小票是哪一档资金类型（先到先得；全 App 只在这里判一次 —— 搜索页、答案卡、接口返回的 `kind` 都读它）。
    ///
    /// | 档 | 判定 | 源码依据 |
    /// |---|---|---|
    /// | `income` | `entryKind == income` | `IncomeEngine.add`、`BillsEngine` 的进账模板（负数 = 钱进来） |
    /// | `lent` / `borrowed` | `entryKind == loanOut`，金额正 / 负 | `IOUEngine.addIOU`（借出正、借入负）、`IOUEngine.createAA`（欠条） |
    /// | `repayment` | `entryKind == loanRepay` | `IOUEngine.settle`（收回负、还人正） |
    /// | `claim` | `entryKind == reimbursable`（垫付正、到账的绿色回款负） | `IOUEngine` 的报销与 `claimPaid`（C 案回款同档） |
    /// | `vault` | `entryKind == savingsDeposit`（存正、取负）；**以及 `topUp`** | `VaultEngine.insertDeposit`；`topUp` 见下 |
    /// | `bill` | 店里的小票且固定账单打出来的（`source == "bill"` **或 `"bill-power"`**） | `BillsEngine` 打小票、`BankKit.isBillSource` |
    /// | `refund` | 店里的小票且金额为负 | 全仓「负数 = 回来的钱」 |
    /// | `spend` | 其余店里的小票 | — |
    ///
    /// 与契约表不一样的两处（写进 B2-NOTES ③）：① 「算进电力」的账单打出来的是 `"bill-power"`，也算 `bill`；
    /// ② `topUp`（储值卡充值，v7 不再产生，老库里还在）契约表没有：它和金库同一族（钱换了个格子、不算花掉），落 `vault`。
    /// 库里不认识的档位串（更新版本写的）：`LedgerEntryKind.counts` 把它算作花掉 ⇒ 这里同样当店里的小票。
    static func kind(of t: Transaction) -> Kind {
        if let raw = LedgerEntryKind.normalized(t.entryKind), let k = LedgerEntryKind(rawValue: raw) {
            switch k {
            case .income: return .income
            case .loanOut: return t.amount < 0 ? .borrowed : .lent
            case .loanRepay: return .repayment
            case .reimbursable: return .claim
            case .savingsDeposit, .topUp: return .vault
            }
        }
        if BankKit.isBillSource(t.source) { return .bill }
        return t.amount < 0 ? .refund : .spend
    }

    /// 契约 §5.5 的 `Query` + `amountRange`（简报补的，写进 E5-NOTES 偏差）。全部带默认值：`Query()` = 什么都不筛。
    struct Query: Equatable {
        var text: String = ""
        var shopIDs: Set<UUID> = []
        var monthKeys: Set<String> = []
        var stickers: Set<Mark> = []
        var currency: String? = nil
        var amountRange: ClosedRange<Double>? = nil
        // —— AI 接口批加的两维（AI-CONTRACTS §2.4；B2 实现，单测在 SearchEngineTests 与 AIB2*Tests）——
        /// 任意日期范围，左闭右开（接口的 `from` / `to` 两头都含，换算在 `AssistantFilter`）。
        var dateRange: Range<Date>? = nil
        /// 资金类型，几档之间 OR；空 = 全部。
        var kinds: Set<Kind> = []
        /// 商户：忽略大小写的子串（`LedgerRowMatcher` 同口径）；nil / 空 = 不筛。B2 在契约之外补的（见文件头）。
        var merchant: String? = nil
    }

    /// 31 屏结果里的一个月（「11 月 · 7 张 · SUBTOTAL」）。
    struct MonthGroup: Equatable {
        let monthKey: String
        let receipts: [Transaction]
        let totals: [CurrencyTotal]
        var count: Int { receipts.count }
    }

    // MARK: - 搜

    /// 按 `date` 新的在前（同一时刻按记账时刻新的在前）。
    static func run(_ q: Query, context: ModelContext) -> [Transaction] {
        var descriptor = FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse),
                                                               SortDescriptor(\.createdAt, order: .reverse)])
        // 谓词层只做一件事：选了月份 / 日期范围时先按外包区间收窄（精确判定在下面逐行做）。
        if let bounds = fetchBounds(months: monthBounds(q.monthKeys), range: q.dateRange) {
            let lo = bounds.lowerBound, hi = bounds.upperBound
            descriptor.predicate = #Predicate { $0.date >= lo && $0.date < hi }
        }
        let rows = (try? context.fetch(descriptor)) ?? []

        let text = SearchQuery.parse(raw: q.text, home: StreetSettings.homeCurrency, candidateCurrencies: [],
                                     table: nil, calendar: StreetClock.calendar)
        let wantedShops = shopKeys(for: q.shopIDs, context: context)
        let currency = q.currency.map(code).flatMap { $0.isEmpty ? nil : $0 }
        let warrantyIDs = q.stickers.contains(.warranty) ? warrantyTransactionIDs(context: context) : []
        let merchant = q.merchant.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        let merchantMatcher = merchant.map { LedgerRowMatcher(category: nil, currency: nil, merchant: $0) }
        var categoryText: [String: String] = [:]

        return rows.filter { t in
            if let range = q.dateRange, !range.contains(t.date) { return false }
            if !q.kinds.isEmpty, !q.kinds.contains(kind(of: t)) { return false }
            if let merchantMatcher, !merchantMatcher.matches(merchant: t.merchant, category: t.category, currency: t.currencyCode,
                                                             amount: t.amount, entryKind: t.entryKind) { return false }
            if let currency, code(t.currencyCode) != currency { return false }
            if let wantedShops, !wantedShops.contains(TransactionManager.categoryFoldKey(t.category)) { return false }
            if !q.monthKeys.isEmpty, !q.monthKeys.contains(monthKey(t.date)) { return false }
            if let range = q.amountRange, !range.contains(abs(t.amount)) { return false }
            if !q.stickers.isEmpty, !q.stickers.contains(where: { has($0, t, warrantyIDs: warrantyIDs) }) { return false }
            if let text {
                let shopText: String
                if let cached = categoryText[t.category] {
                    shopText = cached
                } else {
                    shopText = searchableShopText(t.category)
                    categoryText[t.category] = shopText
                }
                guard text.matches(merchant: t.merchant, category: shopText, amount: t.amount,
                                   currency: t.currencyCode, date: t.date, note: searchableNote(t)) else { return false }
            }
            return true
        }
    }

    /// 「找到几张 · 一共多少」：张数 + 按币种分开的合计（带符号：正 = 花出去，负 = 回来的钱；退款抵回）。
    /// 主币种在前，其余按币种码排；⛔ 不跨币种相加。
    static func summary(_ results: [Transaction]) -> (count: Int, totals: [CurrencyTotal]) {
        (results.count, totals(results))
    }

    /// 按日历月分组（新的月在前，组内保持 `run` 的顺序）。
    static func byMonth(_ results: [Transaction]) -> [MonthGroup] {
        var order: [String] = []
        var buckets: [String: [Transaction]] = [:]
        for t in results {
            let key = monthKey(t.date)
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(t)
        }
        return order.sorted(by: >).map { key in
            let rows = buckets[key] ?? []
            return MonthGroup(monthKey: key, receipts: rows, totals: totals(rows))
        }
    }

    /// 日历月键 "2026-11"（`StreetClock.calendar`）。
    static func monthKey(_ d: Date) -> String {
        let c = StreetClock.calendar.dateComponents([.year, .month], from: d)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    /// 这张小票有没有这个标记。
    static func has(_ mark: Mark, _ t: Transaction, warrantyIDs: Set<UUID> = []) -> Bool {
        switch mark {
        case .late: return t.isLateEntry
        case .aa: return t.isAA
        case .online: return t.isOnline
        case .refund: return t.isRefund && t.entryKind == nil
        case .tax: return t.isTax
        case .warranty: return t.warrantyUntil != nil || warrantyIDs.contains(t.id)
        case .claim: return t.isClaim
        }
    }

    // MARK: - 内部

    private static func code(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private static func totals(_ rows: [Transaction]) -> [CurrencyTotal] {
        var byCurrency: [String: [Double]] = [:]
        for t in rows { byCurrency[code(t.currencyCode), default: []].append(t.amount) }
        let home = code(StreetSettings.homeCurrency)
        let codes = byCurrency.keys.sorted { a, b in
            if (a == home) != (b == home) { return a == home }
            return a < b
        }
        return codes.map { CurrencyTotal(currency: $0, total: MoneyRounding.displaySum(byCurrency[$0] ?? [], times: 1, to: $0)) }
    }

    /// 选中的店 → 它们名字的折叠键（关掉的店也算）。没选 = nil（不筛）；选了但一家都认不出 = 空集（什么都不出）。
    private static func shopKeys(for ids: Set<UUID>, context: ModelContext) -> Set<String>? {
        guard !ids.isEmpty else { return nil }
        let rows = (try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []
        return Set(rows.filter { ids.contains($0.id) }.map { TransactionManager.categoryFoldKey($0.name) })
    }

    /// 保修柜里指着小票的那些 id（过保收起的也算：这张小票当初登记过保修）。接口的行也读它（`AssistantRow` 的 `tags`）。
    static func warrantyTransactionIDs(context: ModelContext) -> Set<UUID> {
        let rows = (try? context.fetch(FetchDescriptor<WarrantyItem>())) ?? []
        return Set(rows.compactMap(\.transactionID))
    }

    /// 文字搜店名用的串：库里的名字 + 中英两种显示名（默认店「Coffee 咖啡」、钱庄「Bank 钱庄」、进账来源「salary 工资 Salary」）。
    private static func searchableShopText(_ name: String) -> String {
        var parts = [name]
        if let shop = DefaultShops.shop(canonicalName: name) {
            parts.append(shop.zh)
        } else if name == DefaultShops.bankCategoryName {
            parts.append("钱庄")
        } else if let source = IncomeSource(rawValue: name) {
            parts += [source.zh, source.en]
        }
        return parts.joined(separator: " ")
    }

    /// 文字搜备注用的串：小票备注 + 报税备注（R3 拆开的两格）。用空格连：搜索词按空白切过，一个词跨不过这个空格，不会两格拼出假命中。
    /// 两格都没有 = nil（`SearchQuery.matches` 的 nil 那一支最便宜）。
    private static func searchableNote(_ t: Transaction) -> String? {
        switch (t.note, t.taxNote) {
        case let (note?, tax?): return note + " " + tax
        case let (note?, nil): return note
        case let (nil, tax?): return tax
        case (nil, nil): return nil
        }
    }

    /// 月份外包区间与日期范围的交（两个都给时 AND）；都没有 = nil；交是空的 = 一个空区间（什么都取不到）。
    private static func fetchBounds(months: Range<Date>?, range: Range<Date>?) -> Range<Date>? {
        switch (months, range) {
        case (nil, nil): return nil
        case let (m?, nil): return m
        case let (nil, r?): return r
        case let (m?, r?):
            let lo = max(m.lowerBound, r.lowerBound), hi = min(m.upperBound, r.upperBound)
            return lo < hi ? lo..<hi : lo..<lo
        }
    }

    /// 选中的这些月的外包区间 `[最早那个月的 1 号, 最晚那个月的下月 1 号)`；一个都解析不出 = nil。
    private static func monthBounds(_ keys: Set<String>) -> Range<Date>? {
        let cal = StreetClock.calendar
        var lo: Date?
        var hi: Date?
        for key in keys {
            let parts = key.split(separator: "-")
            guard parts.count == 2, let y = Int(parts[0]), let m = Int(parts[1]), (1...12).contains(m),
                  let start = cal.date(from: DateComponents(year: y, month: m, day: 1)),
                  let end = cal.date(byAdding: .month, value: 1, to: start) else { continue }
            lo = min(lo ?? start, start)
            hi = max(hi ?? end, end)
        }
        guard let lo, let hi, lo < hi else { return nil }
        return lo..<hi
    }
}
