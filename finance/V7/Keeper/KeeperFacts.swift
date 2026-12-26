//
//  KeeperFacts.swift
//  finance · v7 掌柜（P1-E7）
//
//  掌柜的事实句与小组件快照要的数，**直接从模型算**（Transaction / Award / DayClose / PowerPlan /
//  TransactionCategory / RecurringTemplate / VaultGoal）—— ⛔ 不 import 别的引擎（契约 §1.5）。
//  口径照 FIXTURE §0 与 CONTRACTS §1.2 注：
//  · 「店里的小票」= entryKind == nil（v7 口径：钱庄的进账 / 借还 / 金库 / 报销都不算花掉），按币种分开，⛔ 不跨币种求和；
//  · 「次数」= 正数小票张数（退款不算一次）；
//  · 本期 = `MonthPeriod.range(of:startDay: StreetSettings.billingDay)`（结账日 1 号 = 自然月），**算到今天结束**
//    （今天晚些时候的小票也算：夹具的「现在」是 09:41，而今天那三张到 13:30 —— FIXTURE §8 第 1 条；01 屏「3 张」含它们）；
//    上期同期 = 上一期开头 + 同样多的整天（到第 N 天结束；FIXTURE §1：10.24 当天没有小票，两种口径同数）；
//  · 电力花掉的 = 本期店里的小票 − 固定账单打的（source == "bill"）—— FIXTURE §2「电力剩 £288 = 1,200 −
//    （2,140 − 房子 1,200 − 订阅 28）」、UI-SPEC 50 屏「打这张 · 不算电力」；
//  · 章 = stamp + noteStamp 未撤销；今天的章按 `Award.dayKey`（挂在小票上的章 = 小票那天，DATA-NOTES ⑥-4）。
//  ⚠️ E1（PeriodEngine / StampEngine）、E2（PowerEngine / StreetEngine）、E3（IOUEngine / VaultEngine）落地后
//     口径以它们为准；合流时这几处可以改成转调（写在 E7-NOTES ⑤）。
//

import Foundation
import SwiftData

enum KeeperFacts {

    // MARK: - 账期

    struct Period: Equatable {
        let start: Date
        let end: Date
        /// PowerPlan / MonthStatement 用的键：结账日 1 号 "2026-11"，其余 "2026-11-20"（契约 §1.3）。
        let key: String
        /// 今天是这一期的第几天（1 起）。
        let dayIndex: Int
        /// 这一期一共几天。
        let days: Int
        /// 今天之后还剩几天（11.24 在 11 月这一期里 = 6）。
        let daysLeftAfterToday: Int
    }

    static func period(containing now: Date, billingDay: Int = StreetSettings.billingDay) -> Period {
        let cal = StreetClock.calendar
        let r = MonthPeriod.range(of: now, calendar: cal, startDay: billingDay)
        let todayStart = cal.startOfDay(for: now)
        let days = max(1, cal.dateComponents([.day], from: cal.startOfDay(for: r.start), to: cal.startOfDay(for: r.end)).day ?? 1)
        let index = (cal.dateComponents([.day], from: cal.startOfDay(for: r.start), to: todayStart).day ?? 0) + 1
        return Period(start: r.start, end: r.end, key: periodKey(start: r.start, billingDay: billingDay),
                      dayIndex: index, days: days, daysLeftAfterToday: max(0, days - index))
    }

    /// 今天结束的那一刻（「到今天」的右端）。
    static func endOfToday(_ now: Date) -> Date {
        let start = StreetClock.startOfDay(now)
        return StreetClock.calendar.date(byAdding: .day, value: 1, to: start) ?? now
    }

    /// 上一期同期：上一期开头 + 本期已经过的整天数（今天也算一整天），不越过上一期的结尾。
    static func previousSamePeriod(now: Date, billingDay: Int = StreetSettings.billingDay) -> (start: Date, end: Date) {
        let cal = StreetClock.calendar
        let current = MonthPeriod.range(of: now, calendar: cal, startDay: billingDay)
        let prev = MonthPeriod.range(of: current.start.addingTimeInterval(-1), calendar: cal, startDay: billingDay)
        let days = period(containing: now, billingDay: billingDay).dayIndex
        let end = cal.date(byAdding: .day, value: days, to: cal.startOfDay(for: prev.start)) ?? prev.end
        return (prev.start, min(prev.end, end))
    }

    /// 上一整期。
    static func previousPeriod(now: Date, billingDay: Int = StreetSettings.billingDay) -> (start: Date, end: Date) {
        let cal = StreetClock.calendar
        let current = MonthPeriod.range(of: now, calendar: cal, startDay: billingDay)
        let prev = MonthPeriod.range(of: current.start.addingTimeInterval(-1), calendar: cal, startDay: billingDay)
        return (prev.start, prev.end)
    }

    static func periodKey(start: Date, billingDay: Int) -> String {
        let c = StreetClock.calendar.dateComponents([.year, .month, .day], from: start)
        if billingDay <= 1 { return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0) }
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: - 小票

    /// [from, to) 里的全部小票（可选币种）。
    static func receipts(from: Date, to: Date, currency: String? = nil, context: ModelContext) -> [Transaction] {
        let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.date >= from && $0.date < to },
                                                      sortBy: [SortDescriptor(\.date)])
        let rows = (try? context.fetch(descriptor)) ?? []
        guard let currency else { return rows }
        let code = currency.uppercased()
        return rows.filter { $0.currencyCode.uppercased() == code }
    }

    /// 店里的小票（entryKind == nil），可选币种。
    static func shopReceipts(from: Date, to: Date, currency: String? = nil, context: ModelContext) -> [Transaction] {
        receipts(from: from, to: to, currency: currency, context: context).filter { $0.entryKind == nil }
    }

    /// 金额合计（按最小单位求和再换回，免得 Double 尾差）。
    static func sum(_ rows: [Transaction], currency: String) -> Double {
        let minor = rows.reduce(0.0) { $0 + MoneyRounding.toMinorUnits($1.amount, code: currency).rounded() }
        return MoneyRounding.fromMinorUnits(minor, code: currency)
    }

    /// 次数：正数小票张数（退款不算一次）。
    static func visits(_ rows: [Transaction]) -> Int { rows.filter { $0.amount > 0 }.count }

    // MARK: - 今天 / 本月

    struct Today: Equatable {
        var total: Double
        var count: Int
        var stamps: Int
        var closed: Bool
        var dayKey: String
    }

    static func today(currency: String, now: Date, context: ModelContext) -> Today {
        let start = StreetClock.startOfDay(now)
        let end = StreetClock.calendar.date(byAdding: .day, value: 1, to: start) ?? now
        let rows = shopReceipts(from: start, to: end, currency: currency, context: context)
        let key = StreetClock.dayKey(now)
        return Today(total: sum(rows, currency: currency), count: rows.count,
                     stamps: stamps(dayKey: key, context: context),
                     closed: isClosed(dayKey: key, context: context), dayKey: key)
    }

    struct Month: Equatable {
        var total: Double
        var count: Int
        /// 本期 − 上期同期（上期一张都没有时 nil）。
        var deltaVsLastSamePeriod: Double?
    }

    static func month(currency: String, now: Date, context: ModelContext) -> Month {
        let p = period(containing: now)
        let rows = shopReceipts(from: p.start, to: min(p.end, endOfToday(now)), currency: currency, context: context)
        let prev = previousSamePeriod(now: now)
        let prevRows = shopReceipts(from: prev.start, to: prev.end, currency: currency, context: context)
        let total = sum(rows, currency: currency)
        let delta: Double? = prevRows.isEmpty ? nil : MoneyRounding.round(total - sum(prevRows, currency: currency), to: currency)
        return Month(total: total, count: rows.count, deltaVsLastSamePeriod: delta)
    }

    // MARK: - 章 / 封 / 收摊

    static func stamps(dayKey: String, context: ModelContext) -> Int {
        let descriptor = FetchDescriptor<Award>(predicate: #Predicate { $0.dayKey == dayKey && $0.revokedAt == nil })
        return ((try? context.fetch(descriptor)) ?? []).filter(\.countsAsStamp).count
    }

    static func totalStamps(context: ModelContext) -> Int {
        let descriptor = FetchDescriptor<Award>(predicate: #Predicate { $0.revokedAt == nil })
        return ((try? context.fetch(descriptor)) ?? []).filter(\.countsAsStamp).count
    }

    /// 挂在一张小票上的章（删小票时收回几个）。
    static func stamps(onReceipt id: UUID, context: ModelContext) -> [Award] {
        let source: UUID? = id
        let descriptor = FetchDescriptor<Award>(predicate: #Predicate { $0.sourceID == source && $0.revokedAt == nil })
        return ((try? context.fetch(descriptor)) ?? []).filter(\.countsAsStamp)
    }

    /// 一张小票身上还算数的章 / 封（删小票前取，回执带着它们，撤销时一起回来）。
    static func activeAwardIDs(onReceipt id: UUID, context: ModelContext) -> [UUID] {
        let source: UUID? = id
        let descriptor = FetchDescriptor<Award>(predicate: #Predicate { $0.sourceID == source && $0.revokedAt == nil })
        return ((try? context.fetch(descriptor)) ?? []).map(\.id)
    }

    static func isClosed(dayKey: String, context: ModelContext) -> Bool {
        var descriptor = FetchDescriptor<DayClose>(predicate: #Predicate { $0.dayKey == dayKey })
        descriptor.fetchLimit = 1
        return ((try? context.fetch(descriptor)) ?? []).isEmpty == false
    }

    // MARK: - 店

    /// 街上的店（没关的，按 sortOrder）。
    static func openShops(context: ModelContext) -> [TransactionCategory] {
        let rows = (try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []
        return rows.filter { !$0.isClosed }.sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
    }

    /// 掌柜的判据层要的店名表（中英两种叫法 + 库里的名字）。关掉的店也在（关店不删小票，问账照样认得）。
    static func shopNames(context: ModelContext) -> [KeeperRules.ShopName] {
        let rows = (try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []
        return rows.map {
            KeeperRules.ShopName(canonical: $0.name,
                                 zh: ShopNaming.displayName($0, lang: "zh-Hans"),
                                 en: ShopNaming.displayName($0, lang: "en"))
        }
    }

    static func shop(named canonical: String, context: ModelContext) -> TransactionCategory? {
        var descriptor = FetchDescriptor<TransactionCategory>(predicate: #Predicate { $0.name == canonical })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    /// 店的 id（`TransactionCategory.id`，总控 11-09 补的那一列；契约里所有 `shopID` 都指它）。
    static func shopID(for shop: TransactionCategory) -> UUID { shop.id }

    static func shop(id: UUID, context: ModelContext) -> TransactionCategory? {
        var descriptor = FetchDescriptor<TransactionCategory>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    struct ShopMonth: Equatable {
        var total: Double
        var visits: Int
        var lastDate: Date?
        var lastMerchant: String?
        var limit: Double?
        /// 额度还剩多少（定了额度才有）。
        var left: Double? { limit.map { $0 - total } }
    }

    /// 一家店本期到现在：多少钱、几次、上次是哪天哪家。
    static func shopMonth(shopName: String, currency: String, now: Date, context: ModelContext) -> ShopMonth {
        let p = period(containing: now)
        let rows = shopReceipts(from: p.start, to: min(p.end, endOfToday(now)), currency: currency, context: context)
            .filter { $0.category == shopName }
        let all = shopReceipts(from: .distantPast, to: endOfToday(now), currency: currency, context: context)
            .filter { $0.category == shopName && $0.amount > 0 }
        let last = all.max { $0.date < $1.date }
        return ShopMonth(total: sum(rows, currency: currency), visits: visits(rows),
                         lastDate: last?.date, lastMerchant: last?.merchant,
                         limit: shop(named: shopName, context: context)?.monthlyLimit)
    }

    /// 这家店有没有固定账单（招牌标「固定」：有一条开着的支出模板落在这家店）。
    static func fixedShopNames(context: ModelContext) -> Set<String> {
        let templates = (try? context.fetch(FetchDescriptor<RecurringTemplate>())) ?? []
        return Set(templates.filter { $0.isActive && $0.entryKind == nil }.compactMap(\.categoryName))
    }

    // MARK: - 电力

    struct Power: Equatable {
        enum State: String, Codable, Sendable { case normal, low, out }
        var amount: Double
        var spent: Double
        var left: Double
        var perDayLeft: Double
        var daysLeft: Int
        /// 20 格里亮几格（四舍五入：稿图 69 屏 £318 / 1,200 = 5 格、03 屏 £286 / 1,200 也是 5 格、13 屏额度 £46.20 / 120 = 8 格）。
        var segmentsOn: Int
        var state: State
    }

    /// 本期电力（设了才有；主币种）。
    static func power(now: Date, context: ModelContext, currency: String = StreetSettings.homeCurrency) -> Power? {
        let p = period(containing: now)
        let key = p.key
        let descriptor = FetchDescriptor<PowerPlan>(predicate: #Predicate { $0.periodKey == key && $0.removedAt == nil },
                                                    sortBy: [SortDescriptor(\.setAt, order: .reverse)])
        guard let plan = (try? context.fetch(descriptor))?.first, plan.amount > 0 else { return nil }
        let code = plan.currencyCode
        let rows = shopReceipts(from: p.start, to: min(p.end, endOfToday(now)), currency: code, context: context)
            .filter { $0.source != ReceiptSource.bill }
        let spent = sum(rows, currency: code)
        let left = MoneyRounding.round(plan.amount - spent, to: code)
        let daysLeft = p.daysLeftAfterToday
        let perDay = left > 0 ? left / Double(max(daysLeft, 1)) : 0
        let segments = min(20, max(0, Int((max(0, left) / plan.amount * 20).rounded())))
        let state: Power.State
        if left <= 0 { state = .out }
        else if left / plan.amount < Double(daysLeft) / Double(max(p.days, 1)) { state = .low }
        else { state = .normal }
        return Power(amount: plan.amount, spent: spent, left: left, perDayLeft: perDay, daysLeft: daysLeft,
                     segmentsOn: segments, state: state)
    }

    /// 20 格里亮几格（额度、目标共用这一份取整）。
    static func segments(left: Double, of total: Double) -> Int {
        guard total > 0 else { return 0 }
        return min(20, max(0, Int((max(0, left) / total * 20).rounded())))
    }

    // MARK: - 钱庄

    struct Bank: Equatable {
        /// 本期进账（正数）。
        var income: Double
        /// 本期进账的来源键，按金额从大到小（「工资 · 转账 · 利息」）。
        var incomeSources: [String]
        /// 别人欠我（借出 / AA 那几份 / 等报销；逐张，钱庄页黑块同一个数）。
        var owedToMe: Double
        /// 欠条张数，两个方向相加（同 StreetEngine.bank；16b 屏「5 张欠条」）。
        var iouCount: Int
        /// 别人欠我那一侧的欠条张数（报销单一张算一张；70 屏「欠我 £286 · 4 张欠条」）。
        var owedCount: Int
        /// 我欠别人（逐张，不和别人欠我的相抵）。
        var iOwe: Double
        /// 金库一共存了多少。
        var vault: Double
        /// 排第一的金库目标：名字、存了多少、要多少。
        var topGoal: (name: String, have: Double, target: Double)?
        /// 下一次工资（固定进账模板的下一次日子）。
        var nextPayday: Date?

        static func == (a: Bank, b: Bank) -> Bool {
            a.income == b.income && a.incomeSources == b.incomeSources && a.owedToMe == b.owedToMe
                && a.iouCount == b.iouCount && a.owedCount == b.owedCount && a.iOwe == b.iOwe && a.vault == b.vault
                && a.topGoal?.name == b.topGoal?.name && a.topGoal?.have == b.topGoal?.have
                && a.topGoal?.target == b.topGoal?.target && a.nextPayday == b.nextPayday
        }
    }

    static func bank(currency: String, now: Date, context: ModelContext) -> Bank {
        let code = currency.uppercased()
        let p = period(containing: now)
        let all = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? [])
            .filter { $0.currencyCode.uppercased() == code && $0.entryKind != nil }

        // 进账：income 档、本期、金额为负 = 钱进来。
        let incomeRows = all.filter { $0.kind == .income && $0.date >= p.start && $0.date < min(p.end, endOfToday(now)) }
        let income = -sum(incomeRows, currency: code)
        var bySource: [String: Double] = [:]
        for row in incomeRows { bySource[row.category, default: 0] += -row.amount }
        let sources = bySource.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)

        // 借还 + 等报销：钱庄页黑块那一份（逐张、两个方向不相抵；RULINGS H3-91），和招牌 / 设置页 / get_overview 同一个函数。
        let ious = IOUEngine.summary(currency: code, context: context, now: now)

        // 金库：存取行（正存负取）。
        let vaultRows = all.filter { $0.kind == .savingsDeposit }
        let vault = sum(vaultRows, currency: code)
        let goals = ((try? context.fetch(FetchDescriptor<VaultGoal>())) ?? [])
            .filter { $0.archivedAt == nil && $0.completedAt == nil && $0.currencyCode.uppercased() == code }
            .sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        let topGoal = goals.first.map { goal -> (String, Double, Double) in
            let have = sum(vaultRows.filter { $0.vaultGoalID == goal.id }, currency: code)
            return (goal.name, have, goal.target)
        }

        // 下次工资：开着的工资进账模板里最近的下一次。
        let templates = (try? context.fetch(FetchDescriptor<RecurringTemplate>())) ?? []
        let payday = templates
            .filter { $0.isActive && $0.entryKind == LedgerEntryKind.income.rawValue && $0.categoryName == IncomeSource.salary.rawValue }
            .map(\.nextDueDate).min()

        return Bank(income: income, incomeSources: sources, owedToMe: ious.owedToMe,
                    iouCount: ious.owedCount + ious.iOweCount, owedCount: ious.owedCount,
                    iOwe: ious.iOwe, vault: vault,
                    topGoal: topGoal.map { (name: $0.0, have: $0.1, target: $0.2) }, nextPayday: payday)
    }

    /// 钱庄里挂着的欠条（一个方向），按「人 × 币种」一组 —— 逐张相加、两个方向永远不相抵（RULINGS H3-91）。
    /// 数出自 `IOUEngine.owedToMe` / `iOwe`（20 屏那两张单子同一份账，⛔ 不另算）；报销（「公司」那几张）不在里面 —— 那不是一个人。
    /// 掌柜规则层挑「还谁 / 谁还的」、回话里的「还剩」读它（`KeeperEngine.counterpartyDraft` / `keeperLine`）。
    /// 第四轮 W1b 追加（总控 11-14）：改前是 1.0 `IOULedger.buckets` 按人 × 币种轧净的旧分桶 —— 小明欠我 50、我欠小明 30 ⇒ 一桶 +20，
    /// 「还给小明 10」在「我欠」那一侧找不到小明（回话不说还剩）、「小明还了我 20」说「两清了」（他还欠 30）。
    struct OpenIOUs: Hashable {
        /// 屏上的写法（这个人最早那张欠条上的，同 `IOUEngine.people`）。
        let display: String
        let currency: String
        /// 这一组还剩多少（正数）= 逐张的「还剩」相加（`BankKit.sum`，同 20 屏黑块）。
        let remaining: Double
        /// 几张欠条。
        let count: Int
        /// 最近那张欠条的日子（排序：最近的在前）。
        let latest: Date
    }

    static func openIOUs(_ direction: IOURow.Direction, context: ModelContext) -> [OpenIOUs] {
        let rows = (direction == .owedToMe ? IOUEngine.owedToMe(context: context) : IOUEngine.iOwe(context: context))
            .filter { $0.kind != .claim }
        let groups = Dictionary(grouping: rows) { BankKit.personKey($0.who) + "\u{1F}" + $0.currency }
        return groups.values.compactMap { g -> OpenIOUs? in
            guard let oldest = g.min(by: { $0.date < $1.date }), let latest = g.map(\.date).max() else { return nil }
            return OpenIOUs(display: oldest.who, currency: oldest.currency,
                            remaining: BankKit.sum(g.map(\.remaining), oldest.currency), count: g.count, latest: latest)
        }
        .sorted { $0.latest != $1.latest ? $0.latest > $1.latest : $0.display < $1.display }
    }

    // MARK: - 商户

    /// 这家商户以前用的币种（「一兰 1180」→ JPY：日元街上记过一兰）。只认一模一样的商户名（折叠大小写）。
    static func historyCurrency(merchant: String, context: ModelContext) -> String? {
        let key = ShopNaming.foldKey(merchant)
        guard !key.isEmpty else { return nil }
        let rows = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        let hits = rows.filter { ShopNaming.foldKey($0.merchant) == key && $0.entryKind == nil }
        guard !hits.isEmpty else { return nil }
        let counts = Dictionary(grouping: hits, by: { $0.currencyCode.uppercased() }).mapValues(\.count)
        return counts.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key
    }

    /// 这家商户最近一次记在哪家店（没有规则时的兜底：「一兰」在日元街上记在吃饭铺）。只认一模一样的商户名（折叠大小写）。
    static func historyShop(merchant: String, context: ModelContext) -> String? {
        let key = ShopNaming.foldKey(merchant)
        guard !key.isEmpty else { return nil }
        let rows = (try? context.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        return rows.first { ShopNaming.foldKey($0.merchant) == key && $0.entryKind == nil }?.category
    }

    /// 账本里出现过的商户名（去重，给 1.0 的 `knownMerchantPrior` 与路由的名字闸用）。
    static func merchantNames(context: ModelContext) -> [String] {
        let rows = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        var seen = Set<String>()
        var out: [String] = []
        for row in rows where row.entryKind == nil {
            let name = row.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(ShopNaming.foldKey(name)).inserted else { continue }
            out.append(name)
        }
        return out
    }
}
