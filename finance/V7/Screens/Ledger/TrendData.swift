//
//  TrendData.swift
//  finance · v7 屏幕组 U4（51 近 12 个月 + 占比；10 / 63 屏抽屉上的「平均」）
//
//  简报：「数据自己从 Transaction 按期聚合（写 TrendData 纯函数，可测）」。这里只吃值类型（`LedgerReceipt`、期的区间），不碰库。
//  · 一期 = 结账日切出来的一段（`PeriodEngine.range`）：结账日 1 号 = 自然月（「近 12 个月」），别的 = 「近 12 期」。
//    12 期 = 现在这一期 + 往前 11 期；往前一期 = 期首前一刻所在的那一期。
//  · 每期花了多少：主币种、算进花掉的小票（不含进账 · 不含金库 —— 51 屏黑块右上那个标签），退款抵回。
//  · 平均 / 最多 / 最少：只算**收完的整期**（不含现在这一期），且只算那期有小票的（新用户前几个月是空的，算进去会把平均拉低）。
//    夹具：2025-12 … 2026-10 十一期，平均 £2,205、最多 9 月 £2,490、最少 8 月 £1,870（51 屏）。
//  · 柱顶写数：最多、最少、最近三根（51 屏 8 / 9 / 10 / 11 月四根 = 最少 8 月 ∪ 最多 9 月 ∪ 最近 9 / 10 / 11）。
//  · 占比（51 屏下半）：一期里按店合计、按大小排；「房子」「订阅」（systemKey home / sub）并成一份「房子 · 订阅」；
//    「不算房子订阅」= 去掉那一份再算。百分比用最大余数法凑满 100（51 屏 57 / 18 / 11 / 4 / 4 / 4 / 2 = 100）。
//    颜色按店固定（简报「换月不换色」）：房子 · 订阅 黑（0）、吃饭 荧光黄（1）、日用 橙（2）、咖啡 / 出行 / 买买 / 玩乐 灰阶 3 / 4 / 5 / 6
//    （51 屏 10 月正好也是这个次序）；其他店（「其他」与自己开的店）按名字稳定地落在 3…6 的灰阶里。
//    下标对应 `ST.Color.shareFill / shareText`（kit.js SHARE_C / SHARE_T）。
//

import Foundation

enum TrendData {

    // MARK: - 期

    struct Period: Hashable, Sendable {
        var key: String
        var range: Range<Date>
        var isCurrent: Bool
    }

    /// 现在这一期 + 往前 `count − 1` 期，旧的在前。
    static func periods(now: Date, billingDay: Int, count: Int = 12,
                        calendar: Calendar = StreetClock.calendar) -> [Period] {
        guard count > 0 else { return [] }
        var out: [Period] = []
        var cursor = PeriodEngine.range(containing: now, billingDay: billingDay, calendar: calendar)
        for i in 0..<count {
            let key = PeriodEngine.key(for: cursor.lowerBound, billingDay: billingDay, calendar: calendar)
            out.append(Period(key: key, range: cursor, isCurrent: i == 0))
            cursor = PeriodEngine.range(containing: cursor.lowerBound.addingTimeInterval(-1),
                                        billingDay: billingDay, calendar: calendar)
        }
        return out.reversed()
    }

    // MARK: - 每期合计

    struct Bar: Hashable, Sendable {
        var period: Period
        var total: Double
        var count: Int
        /// 柱顶写不写数
        var labeled: Bool
    }

    /// 每期的合计与张数（`currency` 那一种、算进花掉的）。
    static func totals(_ receipts: [LedgerReceipt], periods: [Period], currency: String) -> [(total: Double, count: Int)] {
        let code = LedgerReceipt.code(currency)
        let rows = receipts.filter { $0.counts && $0.currency == code }
        return periods.map { p in
            let inside = rows.filter { p.range.contains($0.date) }
            return (MoneyRounding.displaySum(inside.map(\.amount), times: 1, to: code), inside.count)
        }
    }

    /// 平均 / 最多 / 最少（只看收完的整期里有小票的那些）。
    struct Summary: Equatable, Sendable {
        var average: Double?
        var maxIndex: Int?
        var minIndex: Int?
        /// 参与平均的第一期 / 最后一期（51 屏「去年 12 月到 10 月」）
        var firstIndex: Int?
        var lastIndex: Int?
    }

    static func summary(totals: [Double], counts: [Int], currentIndex: Int?) -> Summary {
        let idx = totals.indices.filter { $0 != currentIndex && counts[$0] > 0 }
        guard !idx.isEmpty else { return Summary() }
        let values = idx.map { totals[$0] }
        let avg = values.reduce(0, +) / Double(values.count)
        let maxI = idx.max { totals[$0] < totals[$1] }
        let minI = idx.min { totals[$0] < totals[$1] }
        return Summary(average: avg, maxIndex: maxI, minIndex: minI, firstIndex: idx.first, lastIndex: idx.last)
    }

    /// 柱顶写数的那几根：最多 ∪ 最少 ∪ 最近三根（有数的）。
    static func labeledIndices(totals: [Double], counts: [Int], summary: Summary) -> Set<Int> {
        var out = Set<Int>()
        if let m = summary.maxIndex { out.insert(m) }
        if let m = summary.minIndex { out.insert(m) }
        for i in totals.indices.suffix(3) where counts[i] > 0 { out.insert(i) }
        return out
    }

    static func bars(_ receipts: [LedgerReceipt], periods: [Period], currency: String) -> (bars: [Bar], summary: Summary) {
        let t = totals(receipts, periods: periods, currency: currency)
        let values = t.map(\.total), counts = t.map(\.count)
        let current = periods.firstIndex(where: \.isCurrent)
        let s = summary(totals: values, counts: counts, currentIndex: current)
        let labeled = labeledIndices(totals: values, counts: counts, summary: s)
        let bars = periods.indices.map { i in
            Bar(period: periods[i], total: values[i], count: counts[i], labeled: labeled.contains(i))
        }
        return (bars, s)
    }

    // MARK: - 占比

    /// 一家店（只要算占比要的几格）。
    struct ShopInfo: Hashable, Sendable {
        /// 库里的名字（`Transaction.category` 存的就是它；默认店 = 规范名）
        var name: String
        var systemKey: String?
        /// 屏上印的名字
        var displayName: String
    }

    /// 占比的一份。
    struct Share: Hashable, Sendable {
        /// 并成一份的那几家店的库里名字
        var shops: [String]
        var name: String
        var total: Double
        var pct: Int
        var colorIndex: Int
        var isFixed: Bool
    }

    /// 「房子」「订阅」两家并成的那一份（简报「颜色按店固定：房子 / 订阅黑」；51 屏「房子 · 订阅 £1,228 · 57%」）。
    static let fixedKeys: Set<String> = ["home", "sub"]

    /// 按店固定的颜色下标（见文件头）。
    static func colorIndex(systemKey: String?, name: String) -> Int {
        switch systemKey {
        case "home", "sub": return 0
        case "eat": return 1
        case "daily": return 2
        case "coffee": return 3
        case "go": return 4
        case "buy": return 5
        case "play": return 6
        default:
            // 「其他」与自己开的店：按名字稳定地落在灰阶 3…6（Swift 的 hashValue 每次启动都变，不能用）。
            let sum = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fff_ffff }
            return 3 + sum % 4
        }
    }

    /// 最大余数法：整数百分比、合计正好 100（全是 0 → 全 0）。
    static func percentages(_ values: [Double]) -> [Int] {
        let positive = values.map { max(0, $0) }
        let sum = positive.reduce(0, +)
        guard sum > 0 else { return values.map { _ in 0 } }
        let raw = positive.map { $0 / sum * 100 }
        var floors = raw.map { Int($0.rounded(.down)) }
        var left = 100 - floors.reduce(0, +)
        let order = raw.indices.sorted { a, b in
            let ra = raw[a] - Double(floors[a]), rb = raw[b] - Double(floors[b])
            return ra != rb ? ra > rb : a < b
        }
        var k = 0
        while left > 0 && k < order.count {
            floors[order[k]] += 1
            left -= 1
            k += 1
        }
        return floors
    }

    /// 一期（`range`）里按店的占比，按大小排。
    /// - Parameters:
    ///   - shops: 库里的店（找 systemKey 与显示名；小票上的店名在表里找不到时按规范名认、再不行原样印）
    ///   - excludeFixed: 「不算房子订阅」
    ///   - fixedName: 并成一份时的名字（「房子 · 订阅」/ "Home · Subs"）
    static func shares(_ receipts: [LedgerReceipt], in range: Range<Date>, currency: String,
                       shops: [ShopInfo], excludeFixed: Bool, fixedName: String) -> [Share] {
        let code = LedgerReceipt.code(currency)
        let rows = receipts.filter { $0.counts && $0.currency == code && range.contains($0.date) }
        let byKey = Dictionary(shops.map { (TransactionManager.categoryFoldKey($0.name), $0) },
                               uniquingKeysWith: { a, _ in a })
        struct Bucket { var shops: [String]; var name: String; var amounts: [Double]; var color: Int; var fixed: Bool }
        var buckets: [String: Bucket] = [:]
        var order: [String] = []
        for r in rows {
            let info = byKey[TransactionManager.categoryFoldKey(r.shop)]
            let systemKey = info?.systemKey ?? DefaultShops.shop(canonicalName: r.shop)?.systemKey
            let isFixed = systemKey.map { fixedKeys.contains($0) } ?? false
            if isFixed && excludeFixed { continue }
            let bucketKey = isFixed ? "#fixed" : TransactionManager.categoryFoldKey(r.shop)
            if buckets[bucketKey] == nil {
                let name = isFixed ? fixedName : (info?.displayName ?? r.shop)
                buckets[bucketKey] = Bucket(shops: [], name: name, amounts: [],
                                            color: colorIndex(systemKey: systemKey, name: r.shop), fixed: isFixed)
                order.append(bucketKey)
            }
            if !(buckets[bucketKey]?.shops.contains(r.shop) ?? true) { buckets[bucketKey]?.shops.append(r.shop) }
            buckets[bucketKey]?.amounts.append(r.amount)
        }
        var list = order.compactMap { buckets[$0] }.map { b in
            (b, MoneyRounding.displaySum(b.amounts, times: 1, to: code))
        }
        list = list.filter { $0.1 > 0 }
        list.sort { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.name < $1.0.name }
        let pcts = percentages(list.map(\.1))
        return list.indices.map { i in
            Share(shops: list[i].0.shops, name: list[i].0.name, total: list[i].1, pct: pcts[i],
                  colorIndex: list[i].0.color, isFixed: list[i].0.fixed)
        }
    }
}
