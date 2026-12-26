//
//  AssistantReadToolsNumbers+Overview.swift
//  finance · v7 AI 接口批 · get_overview（单元 B3；规格 918–973 行）
//
//  首页那一屏的数：今天、本期、电力、收摊、到期账单、钱庄，外加日期与账期的上下文。一次调用代替四五次。
//  每一块都照街区首页（`StreetHomeModel.load`）那一格的取数逐字调同一个引擎函数：
//  · `today`：今天（日历日，F1：一天 0:00–24:00）这个币种的店里小票 `StreetEngine.receipts(onDay:)`，
//    合计 `displaySum`、张数含退款与账单小票，章 `StreetEngine.stamps(onDay:)` —— 今天块；
//  · `period`：`StreetEngine.month` —— 今天块下面那一行「本月 £x · 比上月同期 ±£y」（整期合计，含固定账单打的小票；期内有今天以后的小票时 `to_today: false` 写明没截到今天）；
//    「本期」一律是**此刻的日历时间**落在的那一期（`context.period` / `period` / `power` 同一期，与首页、上下文头同一个时刻；
//    总控改判 (a)，FX-E 改回）；
//  · `power`：`PowerEngine.status` —— 电力条（只在电力那个币种的街上有，同首页）；
//  · `close`：`DayCloseEngine.closedDaysThisPeriod`（「收摊 21 / 23 天」）、`unclosedYesterday`（昨天没收摊那张纸条）、`closeStreak`；
//  · `bills`：`BillsEngine.dueNotes`（到日子的纸条，按币种筛同首页）、`BillsEngine.nextBill`（固定账单页黑块「下一张」）；
//  · `bank`：`StreetEngine.bank` —— 街尾钱庄招牌。第四轮 W10（RULINGS H3-91）起招牌和钱庄页同一个数（`IOUEngine.summary`）：
//    欠条逐张、两个方向不相抵、等报销的垫付算在别人欠我里，口径名和 `get_bank` 一样是 `per_iou`；
//    `open_ious` = 两个方向没结清的欠条张数相加（报销单一张算一张），就是设置页「N 张欠条」那个数。
//    （W2 时这一格还是按人 × 币种轧净的 `per_person`、计数叫 `open_balances`，W10 一并换掉。）
//  不同口径的数各自带 `basis`，⛔ 不返回任何行。
//

import Foundation
import SwiftData

struct AssistantToolGetOverview: AssistantTool {
    let name = AssistantToolName.getOverview

    enum Section: String, CaseIterable { case today, period, power, close, bills, bank }

    /// 钱庄那一块的口径名：和 `get_bank` 同一个 `per_iou`（W10 起招牌也逐张）。
    static let bankBasis = AssistantBasis.perIOU.rawValue

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        if let bad = AssistantNumbers.requireObject(input, lang) { return bad }
        let requested: String?
        switch AssistantNumbers.currency(input, lang) {
        case .failure(let e): return .failed(e)
        case .success(let c): requested = c
        }
        var sections = Set(Section.allCases)
        if let raw = input["sections"] {
            guard let list = raw.arrayValue else {
                return AssistantNumbers.invalid("sections 要是一组取值。", "sections must be an array.", lang)
            }
            var picked: Set<Section> = []
            for item in list {
                guard let s = item.stringValue, let section = Section(rawValue: s) else {
                    return AssistantNumbers.invalid("sections 里有不认识的取值。", "sections has a value that isn't allowed.", lang)
                }
                picked.insert(section)
            }
            if !picked.isEmpty { sections = picked }
        }
        let value = AssistantNumbers.reading(at: ctx.now) {
            Self.overview(currency: requested, sections: sections, context: ctx.modelContext, now: ctx.now)
        }
        return .ok(value)
    }

    /// 拼返回（调用方已经把全局时钟钉在 `now`）。
    @MainActor
    static func overview(currency requested: String?, sections: Set<Section>, context: ModelContext, now: Date) -> AssistantJSON {
        let home = E2Ledger.homeCurrency
        let cur = requested ?? home
        let todayKey = StreetClock.dayKey(now)
        let todayDate = StreetClock.date(fromDayKey: todayKey) ?? StreetClock.startOfDay(now)
        // 「本期」= 此刻的日历时间落在的那一期（R2-M6，总控改判 (a)）：`context.period`、`period.total`、`power` 都按它，
        // 后两个的引擎（`StreetEngine.month` / `PowerEngine.status`）就在调用方钉好的真实此刻读 —— 任何时刻都与首页逐字同数。
        let periodRange = PeriodEngine.range(containing: now)

        var pairs: [(String, AssistantJSON?)] = [("cur", .string(cur)),
                                                ("context", contextJSON(home: home, range: periodRange, now: now, context: context))]
        if sections.contains(.today) { pairs.append(("today", today(cur: cur, dayKey: todayKey, context: context))) }
        if sections.contains(.period) { pairs.append(("period", period(cur: cur, range: periodRange, now: now, context: context))) }
        if sections.contains(.power) { pairs.append(("power", power(cur: cur, context: context))) }
        if sections.contains(.close) { pairs.append(("close", close(todayKey: todayKey, todayDate: todayDate, now: now, context: context))) }
        if sections.contains(.bills) { pairs.append(("bills", bills(cur: cur, now: now, context: context))) }
        if sections.contains(.bank) { pairs.append(("bank", bank(cur: cur, context: context))) }
        return .compact(pairs)
    }

    // MARK: 各块

    /// `{today, tz, home_cur, billing_day, period:{key, from, to, day_index, days_left}, currencies?}`。
    /// 账期按此刻算（`range` = 此刻所在的那一期；`day_index` 同账本页眉「记到第 N 天」`PeriodEngine.dayIndex(now)`）；
    /// `currencies` 只在不止一条街时给。`tz` = App 算日子用的时区的 IANA 名（`StreetClock.calendar.timeZone`，同上下文头；
    /// RULINGS F2-10 让带上，R3-09 / FX-E 的「不带时区名」作废）；`business_day` 取消（F1-6：没有营业日）。
    @MainActor
    static func contextJSON(home: String, range: Range<Date>, now: Date, context: ModelContext) -> AssistantJSON {
        let codes = StreetEngine.currencies(context: context)
        let periodJSON: AssistantJSON = [
            "key": .string(PeriodEngine.key(for: now)),
            "from": AssistantNumbers.day(range.lowerBound),
            "to": AssistantNumbers.day(range.upperBound.addingTimeInterval(-1)),
            "day_index": .number(Double(PeriodEngine.dayIndex(now))),
            "days_left": .number(Double(PeriodEngine.daysRemaining(after: now))),
        ]
        return .compact([
            ("today", AssistantNumbers.day(now)),
            ("tz", .string(StreetClock.calendar.timeZone.identifier)),
            ("home_cur", .string(home)),
            ("billing_day", .number(Double(PeriodEngine.normalizedBillingDay(StreetSettings.billingDay)))),
            ("period", periodJSON),
            ("currencies", codes.count > 1 ? .array(codes.map(AssistantJSON.string)) : nil),
        ])
    }

    /// 今天块：`{total, count, stamps, basis}`。
    @MainActor
    static func today(cur: String, dayKey: String, context: ModelContext) -> AssistantJSON {
        let rows = StreetEngine.receipts(onDay: dayKey, currency: cur, context: context)
        let total = MoneyRounding.displaySum(rows.map(\.amount), times: 1, to: cur)
        return ["total": AssistantNumbers.money(total, cur),
                "count": .number(Double(rows.count)),
                "stamps": .number(Double(StreetEngine.stamps(onDay: dayKey, currency: cur, context: context))),
                "basis": .string(AssistantBasis.spendNet.rawValue)]
    }

    /// 本期：`{total, to_today?, delta_same_span?, basis}`（上一整期一张都没有时没有 `delta_same_span`，同首页那一行）。
    /// `to_today: false` 是 FX-D 加的一格（规格只有 `total` / `delta_same_span`）：`total` 是**整期**合计（`StreetEngine.month`，
    /// 范围 = 同一个返回里的 `context.period.from / to`，期内日子晚于今天的小票也算），而 `get_spending(this_period)` 同标 `spend_net`
    /// 却截到今天（它的 `range.to` = 今天、`to_today: true`）。**只在这一期真有今天以后的小票时给**（两个数这时才会不一样）：
    /// 用 `get_spending` 的同一个格名写明「这个合计没截到今天」，同一个口径名不再对着两个看不出的范围（总控定的存疑项）；
    /// 没有这一格 = 整期合计与截到今天的相同。不每次都给：B3 夹具上整份返回 787 字符（上限 800），每次加 `to_today` 实测 804、
    /// 再加 `to` 813 / 815，都超线（这三个数是 FX-D 量的、当时返回里带 `tz` 也带 `business_day`；11-11 晚起带 `tz`、不带 `business_day`，
    /// 余量见 N1-NOTES）。`now`：真实的现在。
    @MainActor
    static func period(cur: String, range: Range<Date>, now: Date, context: ModelContext) -> AssistantJSON {
        let m = StreetEngine.month(currency: cur, context: context)
        let endOfToday = KeeperFacts.endOfToday(now)
        let hasLater = endOfToday < range.upperBound
            && !E2Ledger.shopReceipts(from: endOfToday, to: range.upperBound, currency: cur, context: context).isEmpty
        return .compact([("total", AssistantNumbers.money(m.total, cur)),
                         ("to_today", hasLater ? .bool(false) : nil),
                         ("delta_same_span", m.deltaVsLastSamePeriod.map { AssistantNumbers.money($0, cur) }),
                         ("basis", .string(AssistantBasis.spendNet.rawValue))])
    }

    /// 电力：`{amount, spent, left, per_day, days_left, state, basis}`；这条街不是电力那个币种 / 没设电力 ⇒ `{none: true}`。
    @MainActor
    static func power(cur: String, context: ModelContext) -> AssistantJSON {
        guard let s = PowerEngine.status(context: context), E2Ledger.code(s.currencyCode) == cur else { return ["none": true] }
        return AssistantToolGetBudget.powerJSON(s, withBasis: true)
    }

    /// 收摊：`{closed, of, today_closed, yesterday_unclosed, streak}`。`streak` = 连续收摊几天：今天收了从今天往回数，没收从昨天往回数。
    @MainActor
    static func close(todayKey: String, todayDate: Date, now: Date, context: ModelContext) -> AssistantJSON {
        var env = PeriodEngine.Env.current
        env.now = now
        let days = DayCloseEngine.closedDaysThisPeriod(env: env, context: context)
        let todayClosed = DayCloseEngine.dayClose(dayKey: todayKey, context: context) != nil
        let yesterday = StreetClock.calendar.date(byAdding: .day, value: -1, to: todayDate) ?? todayDate
        let streakEnd = todayClosed ? todayKey : StreetClock.dayKey(yesterday)
        return ["closed": .number(Double(days.closed)),
                "of": .number(Double(days.elapsed)),
                "today_closed": .bool(todayClosed),
                "yesterday_unclosed": .bool(DayCloseEngine.unclosedYesterday(env: env, context: context) != nil),
                "streak": .number(Double(DayCloseEngine.closeStreak(endingAt: streakEnd, context: context)))]
    }

    /// 账单：`{due, next?:{name, date, amount, cur}}`。`due` = 这个币种「先问我」且到日子了的张数（首页纸条）。
    @MainActor
    static func bills(cur: String, now: Date, context: ModelContext) -> AssistantJSON {
        let due = BillsEngine.dueNotes(context: context, now: now).filter { E2Ledger.code($0.bill.currency) == cur }
        var next: AssistantJSON?
        if let bill = BillsEngine.nextBill(context: context) {
            let code = E2Ledger.code(bill.currency)
            next = .compact([("name", .string(AssistantRow.clip(bill.merchant, 24))),
                             ("date", AssistantNumbers.day(bill.nextDueDate)),
                             ("amount", AssistantNumbers.money(abs(bill.amount), code)),
                             ("cur", .string(code))])
        }
        return .compact([("due", .number(Double(due.count))), ("next", next)])
    }

    /// 钱庄招牌：`{income_period, vault_total, owed_to_me, i_owe, open_ious, basis: per_iou}`（见文件头）；
    /// 别的币种还有欠条时多一格 `other_currencies: {owed_to_me: [{cur, n, total}], i_owe: [...]}`（W10 跟进二，cat-1091：
    /// 主币种那几个数里看不出账上还有一张 €40）—— 写法同 `get_bank.summary` 的分币种合计，数出自同一个 `IOUEngine.summary`，⛔ 不和主币种相加。
    @MainActor
    static func bank(cur: String, context: ModelContext) -> AssistantJSON {
        let b = StreetEngine.bank(currency: cur, context: context)
        let open = IOUEngine.owedToMe(context: context) + IOUEngine.iOwe(context: context)
        let codes = AssistantMore.orderedCurrencies(open.map(\.currency), home: E2Ledger.homeCurrency)
            .filter { E2Ledger.code($0) != E2Ledger.code(cur) }
        var owed: [(cur: String, total: Double, n: Int?)] = []
        var owe: [(cur: String, total: Double, n: Int?)] = []
        for code in codes {
            let s = IOUEngine.summary(currency: code, context: context)
            if s.owedCount > 0 { owed.append((code, s.owedToMe, s.owedCount)) }
            if s.iOweCount > 0 { owe.append((code, s.iOwe, s.iOweCount)) }
        }
        let others: AssistantJSON? = owed.isEmpty && owe.isEmpty ? nil
            : .compact([("owed_to_me", owed.isEmpty ? nil : AssistantMore.totals(owed)),
                        ("i_owe", owe.isEmpty ? nil : AssistantMore.totals(owe))])
        return .compact([("income_period", AssistantNumbers.money(b.income, cur)),
                         ("vault_total", AssistantNumbers.money(b.vault, cur)),
                         ("owed_to_me", AssistantNumbers.money(b.owedToMe, cur)),
                         ("i_owe", AssistantNumbers.money(b.iOwe, cur)),
                         ("open_ious", .number(Double(b.iouCount))),
                         ("other_currencies", others),
                         ("basis", .string(bankBasis))])
    }
}
