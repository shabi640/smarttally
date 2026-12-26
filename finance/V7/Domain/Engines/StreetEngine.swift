//
//  StreetEngine.swift
//  finance · v7 引擎 E2（契约 §5.2）
//
//  街的组成：一个币种一条街（UI-SPEC §3.11），每条街上的店面、今天块、本月、街口牌子、钱庄招牌的数。
//
//  口径（简报 + UI-SPEC §3.4 / §3.8）：
//  · 店面状态（`ShopTile.State`）：今天有小票 → `.lit`；本期有 → `.normal`；本期没有 → `.dim`；
//    这家店额度见底 → `.out`（招牌熄灭，不是失败）；本月电力用完 → 这条街**所有**店 `.out`（「整条街的招牌熄灭」）。
//    电力和额度都是主币种的：只影响电力那个币种的街 / 主币种的街。关掉的店不出现（`.closed` 留给店的管理页）。
//  · 店里的小票、次数、求和口径见 `E2Ledger` 文件头（只有普通小票算花掉；次数不数退款；不跨币种）。
//  · 店面金额含固定账单打的小票（房子 1,200 · 订阅 £16 都印在招牌上）；只有电力 / 额度不算它们。
//  · 「今天」「本月」只数店里的小票；进账 / 欠条 / 金库在钱庄那一块（`bankSummary`）。
//

import Foundation
import SwiftData

enum StreetEngine {

    // MARK: - 形状

    struct ShopTile: Identifiable {
        var category: TransactionCategory
        /// 本期这个币种的金额（含退款抵回、含固定账单打的小票）。
        var monthTotal: Double
        /// 本期正数小票张数。
        var visits: Int
        var state: State
        /// 定了额度才有：额度 − 本期支出（电力口径，可为负）。只在主币种的街上有。
        var left: Double?
        /// 默认的招牌标：到日子了 > 固定 > 无。UI 可以按 `dueBillCount` / `isFixed` 自己组合。
        var flag: String?
        /// 有在跑的月度固定账单（这个币种）指向这家店。
        var isFixed: Bool
        enum State: String, Sendable { case lit, normal, dim, out, closed }

        // E2 补充（有默认值，契约那几格的成员初始化照样能用）
        var currencyCode: String = ""
        /// 这家店的额度（主币种街上才给）。
        var limit: Double? = nil
        /// 额度三态：.low = 快见底（02 屏买买「剩 £12」变橙），.out = 见底。没定额度 = nil。
        var limitState: PowerEngine.PowerStatus.State? = nil
        /// 「先问我」的账单今天到日子了、还没答的条数（招牌挂「到日子了」）。
        var dueBillCount: Int = 0
        /// 今天的小票张数（含退款）。
        var todayCount: Int = 0

        var id: UUID { category.shopID }
    }

    /// 钱庄招牌与钱庄页头的数（`bankSummary` 的全量版）。
    struct BankSummary: Equatable, Sendable {
        var currencyCode: String
        /// 本期进账（正数；进账行在库里是负数）。
        var income: Double
        var incomeCount: Int
        /// 金库：全部存取净和（正存负取）。
        var vault: Double
        /// 别人欠我：没结清的欠条逐张的还剩（借出、AA 别人那几份、等报销的垫付），和钱庄页黑块同一个数（`IOUEngine.summary`）。
        var owedToMe: Double
        /// 别人欠我那一侧的欠条张数（报销单一张算一张；70 屏「4 张欠条」）。
        var owedToMeCount: Int
        /// 我欠别人（正数；逐张，不和别人欠我的相抵）。
        var iOwe: Double
        var iOweCount: Int
        /// 没结清的欠条一共几张（两个方向相加；16b 屏「5 张欠条」）。
        var iouCount: Int { owedToMeCount + iOweCount }
    }

    /// 契约约定的登记口（街是现算的，不监听事件）。
    static func install() {}

    // MARK: - 币种

    /// 主币种在前，其余按各自第一张店里小票的日期排；只有一条时 UI 不显示切换。
    static func currencies(context: ModelContext) -> [String] {
        let home = E2Ledger.homeCurrency
        var first: [String: Date] = [:]
        for t in E2Ledger.allTransactions(context: context) where E2Ledger.isShopReceipt(t) {
            let c = E2Ledger.code(t.currencyCode)
            guard !c.isEmpty, c != home, first[c] == nil else { continue }
            first[c] = t.date
        }
        let others = first.keys.sorted { a, b in
            let (da, db) = (first[a] ?? .distantFuture, first[b] ?? .distantFuture)
            return da != db ? da < db : a < b
        }
        return [home] + others
    }

    /// 一条街从哪天起、记过几天、一共多少、几张（25 屏「¥ 日元街 · 10.03 起」「这条街 5 天 · ¥58,900 · 23 张」）。
    /// 全部时间、只算店里的小票；没有小票 = (nil, 0, 0, 0)。
    static func streetTotals(currency: String, context: ModelContext)
    -> (since: Date?, days: Int, total: Double, count: Int) {
        let cur = E2Ledger.code(currency)
        let rows = E2Ledger.allTransactions(context: context).filter {
            E2Ledger.isShopReceipt($0) && E2Ledger.code($0.currencyCode) == cur
        }
        let days = Set(rows.map { StreetClock.dayKey($0.date) }).count
        return (rows.first?.date, days, E2Ledger.sum(rows, currency: cur), rows.count)
    }

    // MARK: - 店面

    /// 这条街上的店（按 `sortOrder`；关掉的店不出现；钱庄不在里面，UI 在街尾画）。
    static func shops(currency: String, context: ModelContext) -> [ShopTile] {
        let cur = E2Ledger.code(currency)
        let now = StreetClock.now()
        let period = E2BillingPeriod.period(containing: now)
        let today = E2Ledger.dayRange(now)
        let home = E2Ledger.homeCurrency
        let periodRows = E2Ledger.transactions(from: period.start, to: period.end, context: context)
        let receipts = periodRows.filter { E2Ledger.isShopReceipt($0) && E2Ledger.code($0.currencyCode) == cur }
        let byShop = Dictionary(grouping: receipts) { E2Ledger.foldKey($0.category) }
        let templates = E2Ledger.templates(context: context).filter { E2Ledger.code($0.currency) == cur }

        // 电力用完 → 这条街（电力那个币种）全部熄灭。
        var powerOut = false
        if let plan = PowerEngine.plan(periodKey: period.key, context: context),
           E2Ledger.code(plan.currencyCode) == cur {
            powerOut = PowerEngine.status(plan: plan, rows: periodRows, period: period, now: now).state == .out
        }

        return ShopsEngine.openShops(context: context).map { shop in
            let key = E2Ledger.foldKey(shop.name)
            let mine = byShop[key] ?? []
            let todayCount = mine.filter { $0.date >= today.start && $0.date < today.end }.count
            let isFixed = templates.contains {
                E2Ledger.isActiveFixedBill($0) && E2Ledger.foldKey($0.categoryName ?? "") == key
            }
            let due = templates.filter {
                E2Ledger.isDueAskFirst($0, now: now) && E2Ledger.foldKey($0.categoryName ?? "") == key
            }.count

            var limit: Double?
            var limitStatus: PowerEngine.ShopLimitStatus?
            if cur == home, let l = shop.monthlyLimit, l.isFinite, l > 0 {
                limit = l
                limitStatus = PowerEngine.shopStatus(shop: shop, limit: l, rows: mine, currency: cur,
                                                     period: period, now: now)
            }

            let state: ShopTile.State
            if powerOut || limitStatus?.state == .out {
                state = .out
            } else if todayCount > 0 {
                state = .lit
            } else if !mine.isEmpty {
                state = .normal
            } else {
                state = .dim
            }

            let flag: String?
            if due > 0 {
                flag = L("到日子了", "DUE")
            } else if isFixed {
                flag = L("固定", "FIXED")
            } else {
                flag = nil
            }

            return ShopTile(category: shop,
                            monthTotal: E2Ledger.sum(mine, currency: cur),
                            visits: E2Ledger.visits(mine),
                            state: state,
                            left: limitStatus?.left,
                            flag: flag,
                            isFixed: isFixed,
                            currencyCode: cur,
                            limit: limit,
                            limitState: limitStatus?.state,
                            dueBillCount: due,
                            todayCount: todayCount)
        }
    }

    // MARK: - 今天块

    /// 今天这个币种：店里的小票合计、张数（含退款）、今天的章（章挂在小票上：只数来源小票是这个币种的；
    /// 找不到来源小票的章算主街的）。
    static func today(currency: String, context: ModelContext) -> (total: Double, count: Int, stamps: Int) {
        let cur = E2Ledger.code(currency)
        let now = StreetClock.now()
        let rows = todayReceipts(currency: cur, context: context)
        return (E2Ledger.sum(rows, currency: cur), rows.count, todayStamps(currency: cur, now: now, context: context))
    }

    /// 今天这个币种的店里的小票，按时间先后。
    static func todayReceipts(currency: String, context: ModelContext) -> [Transaction] {
        let day = E2Ledger.dayRange(StreetClock.now())
        return E2Ledger.shopReceipts(from: day.start, to: day.end, currency: currency, context: context)
    }

    /// 本期这个币种的合计 + 与上期同期的差（上期期首到同一个第 N 天的整天为止；上一整期没有一张小票 = nil）。
    static func month(currency: String, context: ModelContext) -> (total: Double, deltaVsLastSamePeriod: Double?) {
        let cur = E2Ledger.code(currency)
        let now = StreetClock.now()
        let period = E2BillingPeriod.period(containing: now)
        let previous = E2BillingPeriod.previous(of: period)
        let rows = E2Ledger.shopReceipts(from: previous.start, to: period.end, currency: cur, context: context)
        let total = E2Ledger.sum(rows.filter { period.contains($0.date) }, currency: cur)
        let previousRows = rows.filter { previous.contains($0.date) }
        guard !previousRows.isEmpty else { return (total, nil) }
        let index = E2BillingPeriod.dayIndex(of: now, in: period)
        let cal = StreetClock.calendar
        let cutoff = min(cal.date(byAdding: .day, value: index, to: previous.start) ?? previous.end, previous.end)
        let same = E2Ledger.sum(previousRows.filter { $0.date < cutoff }, currency: cur)
        return (total, MoneyRounding.round(total - same, to: cur))
    }

    // MARK: - 街口的牌子

    /// SINCE：`StreetSettings.firstOpenAt`（没有就用最早一张小票，再没有就今天）；天数含首尾两天（08.01 → 11.24 = 116）。
    static func since(context: ModelContext) -> (date: Date, days: Int) {
        let now = StreetClock.now()
        let first = StreetSettings.firstOpenAt
            ?? E2Ledger.allTransactions(context: context).first?.date
            ?? now
        let days = E2BillingPeriod.days(from: first, to: now, calendar: StreetClock.calendar) + 1
        return (first, max(days, 1))
    }

    // MARK: - 钱庄

    /// 钱庄招牌的四个数（契约形状）：本期进账、金库、别人欠我、没结清的欠条张数。
    static func bankSummary(currency: String, context: ModelContext)
    -> (income: Double, vault: Double, owedToMe: Double, iouCount: Int) {
        let b = bank(currency: currency, context: context)
        return (b.income, b.vault, b.owedToMe, b.iouCount)
    }

    /// 钱庄的全量数。欠条两边（别人欠我 / 我欠别人与各自张数）一律取钱庄页黑块那一份 `IOUEngine.summary`：
    /// 逐张、两个方向不相抵、等报销的垫付算在别人欠我里（RULINGS H3-91；W10 之前这里按 1.0 的 `IOULedger.buckets` 按人 × 币种轧净）。
    /// 街尾招牌、设置页「N 张欠条」、`get_overview.bank` 都读这里；掌柜事实 `KeeperFacts.bank`（小组件快照）读同一个 `IOUEngine.summary`。
    static func bank(currency: String, context: ModelContext) -> BankSummary {
        let cur = E2Ledger.code(currency)
        let all = E2Ledger.allTransactions(context: context)
        let period = E2BillingPeriod.current()

        let incomeRows = all.filter {
            $0.kind == .income && E2Ledger.code($0.currencyCode) == cur && period.contains($0.date)
        }
        let income = -E2Ledger.sum(incomeRows, currency: cur)

        let vaultRows = all.filter { $0.kind == .savingsDeposit && E2Ledger.code($0.currencyCode) == cur }

        let ious = IOUEngine.summary(currency: cur, context: context)
        return BankSummary(currencyCode: cur,
                           income: income == 0 ? 0 : income,
                           incomeCount: incomeRows.count,
                           vault: E2Ledger.sum(vaultRows, currency: cur),
                           owedToMe: ious.owedToMe,
                           owedToMeCount: ious.owedCount,
                           iOwe: ious.iOwe,
                           iOweCount: ious.iOweCount)
    }

    // MARK: - 内部

    private static func todayStamps(currency cur: String, now: Date, context: ModelContext) -> Int {
        let key = StreetClock.dayKey(now)
        let predicate = #Predicate<Award> { $0.dayKey == key && $0.revokedAt == nil }
        let awards = ((try? context.fetch(FetchDescriptor<Award>(predicate: predicate))) ?? []).filter(\.countsAsStamp)
        guard !awards.isEmpty else { return 0 }
        let ids = Array(Set(awards.compactMap(\.sourceID)))
        let txPredicate = #Predicate<Transaction> { ids.contains($0.id) }
        let sources = (try? context.fetch(FetchDescriptor<Transaction>(predicate: txPredicate))) ?? []
        var currencyOf: [UUID: String] = [:]
        for t in sources { currencyOf[t.id] = E2Ledger.code(t.currencyCode) }
        let home = E2Ledger.homeCurrency
        return awards.filter { award in
            if let id = award.sourceID, let c = currencyOf[id] { return c == cur }
            return cur == home
        }.count
    }
}
