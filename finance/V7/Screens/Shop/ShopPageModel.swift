//
//  ShopPageModel.swift
//  finance · v7 U5 店 —— 12 / 13 一家店那一页要的数（纯查询，⛔ 不写库）
//
//  口径（与 E2 街上的招牌同一套，FIXTURE §0）：
//  · 「本月」= 现在这一期（`PeriodEngine.range`，结账日 1 号就是自然月）；只算主币种、店里的小票（`countsTowardSpending`：
//    钱庄的行不算）；退款是负数，照样在场、求和抵回；店按 `TransactionManager.categoryFoldKey` 对名字。
//  · 次数 = 正数张数（退款不算一次）；本月小票张数 = 行数（退款也是一张小票）。
//  · 平均一次 = 本月合计 ÷ 次数。
//  · 上月同期 = 上一期期首到「同一个第 N 天」整天为止（11.24 ⇒ 10.01–10.24 整天，同 `StreetEngine.month`）；
//    上一整期这家店一张都没有 ⇒ 不印这一句。
//  · 常去 = 本月按商家数次数（正数张数），多的在前；一样多看最近一次谁更近（12 屏「楼下面馆 2 · Deliveroo 2」：11.20 比 11.14 近）。
//  · 额度 / 电力：`PowerEngine.shopStatus` / `PowerEngine.status`（电力口径：不含固定账单打的小票）。
//

import Foundation
import SwiftData

struct ShopPageModel {

    /// 本月一张小票（小票行要的几格）。
    struct Receipt: Identifiable, Hashable {
        var id: UUID
        var date: Date
        var merchant: String
        var note: String?
        var amount: Double
        var isLate: Bool
    }

    /// 定了额度才有。
    struct Limit: Hashable {
        var amount: Double
        var left: Double
        var daysLeft: Int
        var segmentsOn: Int
        var state: PowerEngine.PowerStatus.State
    }

    var shopID: UUID
    var name: String
    var icon: String
    var isClosed: Bool
    var isUserCreated: Bool
    var currency: String
    /// 「11 月」/「Nov」（结账日 20 号：「11.20 期」）。
    var periodLabel: String
    var naturalMonth: Bool
    var total: Double
    var visits: Int
    var average: Double?
    var lastSamePeriod: Double?
    var limit: Limit?
    /// 本月电力剩多少（没设电力 = nil）。
    var powerLeft: Double?
    var regulars: [STChip]
    /// 本月的小票，新的在前。
    var receipts: [Receipt]

    // MARK: - 取数

    @MainActor
    static func load(shopID: UUID, context: ModelContext, now: Date = StreetClock.now(),
                     lang: String = AppLanguage.current) -> ShopPageModel? {
        guard let shop = ShopsEngine.shop(id: shopID, context: context) else { return nil }
        let cur = ShopMoney.home
        let key = TransactionManager.categoryFoldKey(shop.name)
        let period = PeriodEngine.range(containing: now)
        let previous = PeriodEngine.range(containing: period.lowerBound.addingTimeInterval(-1))
        let rows = shopReceipts(from: previous.lowerBound, to: period.upperBound, shopKey: key, currency: cur,
                                context: context)
        let mine = rows.filter { period.contains($0.date) }
        let last = rows.filter { previous.contains($0.date) }

        let total = MoneyRounding.displaySum(mine.map(\.amount), times: 1, to: cur)
        let visits = mine.filter { $0.amount > 0 }.count

        var lastSame: Double?
        if !last.isEmpty {
            let index = PeriodEngine.dayIndex(now)
            let cutoff = min(StreetClock.calendar.date(byAdding: .day, value: index, to: previous.lowerBound)
                             ?? previous.upperBound, previous.upperBound)
            lastSame = MoneyRounding.displaySum(last.filter { $0.date < cutoff }.map(\.amount), times: 1, to: cur)
        }

        var limit: Limit?
        if let s = PowerEngine.shopStatus(shop, context: context) {
            limit = Limit(amount: s.limit, left: s.left, daysLeft: s.daysLeft, segmentsOn: s.segmentsOn, state: s.state)
        }

        let natural = PeriodEngine.isNaturalMonth(StreetSettings.billingDay)
        let periodKey = PeriodEngine.key(periodStart: period.lowerBound, naturalMonth: natural)

        return ShopPageModel(
            shopID: shop.id,
            name: ShopCopy.name(shop, lang: lang),
            icon: shop.iconName,
            isClosed: shop.isClosed,
            isUserCreated: shop.isUserCreated,
            currency: cur,
            periodLabel: PeriodEngine.label(periodKey, lang: lang),
            naturalMonth: natural,
            total: total,
            visits: visits,
            average: visits > 0 ? total / Double(visits) : nil,
            lastSamePeriod: lastSame,
            limit: limit,
            powerLeft: PowerEngine.status(context: context)?.left,
            regulars: regulars(mine),
            receipts: mine.sorted { $0.date != $1.date ? $0.date > $1.date : $0.createdAt > $1.createdAt }.map {
                Receipt(id: $0.id, date: $0.date, merchant: $0.merchant, note: $0.note, amount: $0.amount,
                        isLate: $0.isLateEntry)
            })
    }

    /// `[from, to)` 里这家店、这个币种的店里的小票（按日期升序）。
    static func shopReceipts(from: Date, to: Date, shopKey: String, currency: String,
                             context: ModelContext) -> [Transaction] {
        guard from < to else { return [] }
        let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.date >= from && $0.date < to },
                                                      sortBy: [SortDescriptor(\.date)])
        let rows = (try? context.fetch(descriptor)) ?? []
        return rows.filter {
            $0.countsTowardSpending
                && ShopMoney.code($0.currencyCode) == currency
                && TransactionManager.categoryFoldKey($0.category) == shopKey
        }
    }

    /// 常去：按商家数正数张数，多的在前；一样多看最近一次；再一样按名字。最多 8 个。
    static func regulars(_ rows: [Transaction], limit: Int = 8) -> [STChip] {
        var count: [String: Int] = [:]
        var latest: [String: Date] = [:]
        var display: [String: String] = [:]
        for t in rows where t.amount > 0 {
            let name = t.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            let k = TransactionManager.normalizeMerchant(name)
            guard !k.isEmpty else { continue }
            count[k, default: 0] += 1
            if t.date >= (latest[k] ?? .distantPast) { latest[k] = t.date; display[k] = name }
        }
        return count.keys.sorted { a, b in
            if count[a] != count[b] { return (count[a] ?? 0) > (count[b] ?? 0) }
            if latest[a] != latest[b] { return (latest[a] ?? .distantPast) > (latest[b] ?? .distantPast) }
            return a < b
        }
        .prefix(limit)
        .map { STChip(name: display[$0] ?? $0, count: count[$0] ?? 0) }
    }
}
