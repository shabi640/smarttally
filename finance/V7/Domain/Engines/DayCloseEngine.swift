//
//  DayCloseEngine.swift
//  finance · v7 引擎 E1（契约 §5.1；UI-SPEC §3.2、§3.6、§8「该收摊了 / 收摊 / 没花钱的一天收摊 / 昨天忘了收摊 / 一天没记」）
//
//  收摊 = 打日结单 +1 封。
//  · `close(dayKey:)`：那天 ≤ 今天、还没收过；0 张也能收、封一样一个（不多给）；写 `DayClose`（按币种分别合计，只算
//    `countsTowardSpending` 的小票）+ `seal` + 回执（`closeDay`，撤销 = `.deleteDayClose` + `.revokeAwards`）+ `dayClosed`。
//  · 一天 = 日历日 0:00–24:00（用户 11-11 裁定 F1，没有「营业日」）：22:00–24:00 是「该收摊了」；过了 0 点就是新的一天，
//    昨天那摊没收就成了「补收」（`isLate` = 收的那天早于今天；仍可补，补的也算一个封，连续天数不断）。
//  · 「今天 / 昨天 / 哪天是未来」一律按日历（`currentDayKey` = `StreetClock.dayKey(now)`）。
//  · `status`：收了 → `.closed`；今天没收 → `.open(receipts:)`；过去的日子有任何一张小票（含钱庄的行）
//    没收 → `.open`（账本「未收摊」）；过去的日子一张都没有、也没收 → `.missed`（账本「没登记」，没有惩罚）；还没到 → `.future`。
//    `receipts:` 数的是算进花掉的小票（和日结单的「小票 N 张」同一口径：01 屏昨天 Sam 还的那 £24 不算一张）。
//

import Foundation
import SwiftData

/// 账本里一天那一格的状态（契约 §5.1）。
enum DayStatus: Equatable {
    /// 收摊了（纸白 + 封）。
    case closed(DayClose)
    /// 今天，或过去有小票但没收摊（黑底荧光边「未收摊」）。`receipts` = 算进花掉的小票张数。
    case open(receipts: Int)
    /// 过去，没小票也没收摊（虚线「没登记」）。
    case missed
    /// 还没到（静噪）。
    case future
}

enum DayCloseError: Error, Equatable {
    case invalidDayKey(String)
    /// 还没到的日子收不了。
    case future(String)
    /// 收过了（再收一次是重复）。
    case alreadyClosed(String)
    /// 没收过，谈不上重开。
    case notClosed(String)
}

enum DayCloseEngine {

    /// 22:00 起「该收摊了」（到 24:00 为止）。
    static let closeHour = 22

    /// 契约 §1.5 的统一入口。收摊只由用户动作（街区大钮 / 纸条 / 22:00 通知的「收摊」）触发，不监听任何事件。
    static func install() {}

    // MARK: - 今天

    /// 今天（日历日）："2026-11-24"。与 `StreetClock.dayKey(now)` 同一个值；名字留着是为了少改调用方。
    static func currentDayKey(at now: Date = StreetClock.now()) -> String {
        StreetClock.dayKey(now)
    }

    /// 22:00（含）到 24:00 算「该收摊了」（本地时间）；过了 0 点是新的一天，昨天那摊走补收。
    static func isCloseTime(_ now: Date) -> Bool {
        StreetClock.calendar.component(.hour, from: now) >= closeHour
    }

    /// 不点名日子说「收摊」（掌柜的「帮我收摊」、`propose_day_close` 不给 `date`）收哪一天（F1-3）：
    /// 22:00–24:00 = 今天（同街区大钮）；0:00–22:00 昨天还没收、而且有「昨天」（同街区「昨天忘了收摊」纸条的判据
    /// `unclosedYesterday`）= 昨天，算补收；昨天收过了 = 今天。
    static func defaultCloseDayKey(env: PeriodEngine.Env = .current, context: ModelContext) -> String {
        if !isCloseTime(env.now), let yesterday = unclosedYesterday(env: env, context: context) { return yesterday.dayKey }
        return StreetClock.dayKey(env.now)
    }

    // MARK: - 收摊

    /// 能不能收这一天：那天 ≤ 今天（日历）且还没收。
    static func canClose(dayKey: String, env: PeriodEngine.Env = .current, context: ModelContext) -> Bool {
        guard StreetClock.date(fromDayKey: dayKey) != nil else { return false }
        guard dayKey <= StreetClock.dayKey(env.now) else { return false }
        return dayClose(dayKey: dayKey, context: context) == nil
    }

    /// 收摊：写日结单 + 一个封 + 回执，发 `dayClosed`。0 张也收；收的那天早于今天（日历）= 补收（`isLate`）。
    @discardableResult
    static func close(dayKey: String, actor: ChangeActor = .me, env: PeriodEngine.Env = .current,
                      context: ModelContext) throws -> (DayClose, Award) {
        guard let dayStart = StreetClock.date(fromDayKey: dayKey) else { throw DayCloseError.invalidDayKey(dayKey) }
        guard dayKey <= StreetClock.dayKey(env.now) else { throw DayCloseError.future(dayKey) }
        guard dayClose(dayKey: dayKey, context: context) == nil else { throw DayCloseError.alreadyClosed(dayKey) }

        let dayEnd = nextDay(after: dayStart)
        let rows = PeriodEngine.spendingReceipts(from: dayStart, to: dayEnd, context: context)
        let totals = PeriodEngine.totalsByCurrency(rows, first: env.homeCurrency)
        let isLate = dayKey < currentDayKey(at: env.now)
        let left = powerLeft(dayStart: dayStart, dayEnd: dayEnd, env: env, context: context)

        let closeID = UUID()
        let seal = Award(kind: .seal, earnedAt: env.now, dayKey: dayKey, sourceID: closeID)
        let slip = DayClose(id: closeID, dayKey: dayKey, closedAt: env.now, isLate: isLate,
                            receiptCount: rows.count, totals: totals, powerLeft: left, sealAwardID: seal.id)
        context.insert(slip)
        context.insert(seal)

        let money = PeriodEngine.totalsText(totals, fallbackCurrency: env.homeCurrency)
        let zhDay = PeriodEngine.monthDot(dayStart), enDay = PeriodEngine.dayMonthEN(dayStart)
        let title: (zh: String, en: String) = isLate
            ? ("补收摊 \(zhDay) · \(rows.count) 张 · \(money)",
               "Closed up \(enDay) (late) · \(PeriodEngine.plural(rows.count, "receipt")) · \(money)")
            : ("收摊 \(zhDay) · \(rows.count) 张 · \(money)",
               "Closed up \(enDay) · \(PeriodEngine.plural(rows.count, "receipt")) · \(money)")
        try HistoryEngine.record(kind: .closeDay, actor: actor, title: title,
                                 undo: UndoPlan(.deleteDayClose(dayKey: dayKey), .revokeAwards([seal.id])),
                                 entityIDs: [slip.id], awardIDs: [seal.id], context: context)
        StreetEvents.post(.dayClosed(slip), context: context)
        StreetEvents.post(.awardsChanged, context: context)
        return (slip, seal)
    }

    /// 重开（收摊的逆向）：删日结单、收回它的封、记一条可撤销的回执（撤销 = 原样收回来），发 `dayReopened`。
    /// ⚠️ 回执撤销（E5 的执行器）直接执行 `UndoOp`，不经过这里 —— 这里给的是「用户自己点重开」那条路。
    static func reopen(dayKey: String, actor: ChangeActor = .me, env: PeriodEngine.Env = .current,
                       context: ModelContext) throws {
        guard let slip = dayClose(dayKey: dayKey, context: context) else { throw DayCloseError.notClosed(dayKey) }
        let snapshot = DayCloseSnapshot(slip)
        let sid: UUID? = slip.id
        let seal = AwardKind.seal.rawValue
        let seals = ((try? context.fetch(FetchDescriptor<Award>(predicate: #Predicate {
            $0.sourceID == sid && $0.kind == seal && $0.revokedAt == nil
        }))) ?? [])
        for award in seals { award.revokedAt = env.now }
        context.delete(slip)
        let day = StreetClock.date(fromDayKey: dayKey) ?? env.now
        try HistoryEngine.record(kind: .reopenDay, actor: actor,
                                 title: (zh: "重开 \(PeriodEngine.monthDot(day))", en: "Reopened \(PeriodEngine.dayMonthEN(day))"),
                                 undo: UndoPlan(.restoreDayClose(snapshot), .restoreAwards(seals.map(\.id))),
                                 entityIDs: [snapshot.id], awardIDs: seals.map(\.id), context: context)
        StreetEvents.post(.dayReopened(dayKey: dayKey), context: context)
        StreetEvents.post(.awardsChanged, context: context)
    }

    // MARK: - 读

    /// 这一天的日结单（没收 = nil）。
    static func dayClose(dayKey: String, context: ModelContext) -> DayClose? {
        let descriptor = FetchDescriptor<DayClose>(predicate: #Predicate { $0.dayKey == dayKey })
        return (try? context.fetch(descriptor))?.first
    }

    /// `[start, end)` 里的日结单（按 dayKey 升序）。
    static func closes(from start: Date, to end: Date, context: ModelContext) -> [DayClose] {
        guard start < end else { return [] }
        let lo = StreetClock.dayKey(start), hi = StreetClock.dayKey(end.addingTimeInterval(-1))
        let rows = (try? context.fetch(FetchDescriptor<DayClose>(sortBy: [SortDescriptor(\.dayKey)]))) ?? []
        return rows.filter { $0.dayKey >= lo && $0.dayKey <= hi }
    }

    /// 一天的小票张数（算进花掉的）与按币种合计 —— 日结单 / 「昨天没收摊」纸条 / 账本格子都读它。
    static func daySummary(dayKey: String, env: PeriodEngine.Env = .current,
                           context: ModelContext) -> (count: Int, totals: [CurrencyTotal]) {
        guard let start = StreetClock.date(fromDayKey: dayKey) else { return (0, []) }
        let rows = PeriodEngine.spendingReceipts(from: start, to: nextDay(after: start), context: context)
        return (rows.count, PeriodEngine.totalsByCurrency(rows, first: env.homeCurrency))
    }

    /// 账本格子那一天的状态（见文件头）。
    static func status(dayKey: String, env: PeriodEngine.Env = .current, context: ModelContext) -> DayStatus {
        guard let start = StreetClock.date(fromDayKey: dayKey) else { return .future }
        if dayKey > StreetClock.dayKey(env.now) { return .future }
        if let dc = dayClose(dayKey: dayKey, context: context) { return .closed(dc) }
        let all = PeriodEngine.allReceipts(from: start, to: nextDay(after: start), context: context)
        return openOrMissed(dayKey: dayKey, receipts: all, env: env)
    }

    /// 一段日子逐天的状态（账本 10 / 63 屏一次取一整期：两次查询，不逐格查库）。
    static func statuses(in range: Range<Date>, env: PeriodEngine.Env = .current,
                         context: ModelContext) -> [(dayKey: String, status: DayStatus)] {
        let cal = StreetClock.calendar
        let today = StreetClock.dayKey(env.now)
        let byDay = Dictionary(grouping: PeriodEngine.allReceipts(from: range.lowerBound, to: range.upperBound, context: context),
                               by: \.dayKey)
        let closed = Dictionary(closes(from: range.lowerBound, to: range.upperBound, context: context).map { ($0.dayKey, $0) },
                                uniquingKeysWith: { a, _ in a })
        var out: [(dayKey: String, status: DayStatus)] = []
        var cursor = cal.startOfDay(for: range.lowerBound)
        while cursor < range.upperBound, out.count < 400 {
            let key = StreetClock.dayKey(cursor)
            if key > today {
                out.append((key, .future))
            } else if let dc = closed[key] {
                out.append((key, .closed(dc)))
            } else {
                out.append((key, openOrMissed(dayKey: key, receipts: byDay[key] ?? [], env: env)))
            }
            cursor = nextDay(after: cursor)
        }
        return out
    }

    private static func openOrMissed(dayKey: String, receipts: [Transaction], env: PeriodEngine.Env) -> DayStatus {
        let spending = receipts.filter(\.countsTowardSpending).count
        if dayKey >= currentDayKey(at: env.now) { return .open(receipts: spending) }
        return receipts.isEmpty ? .missed : .open(receipts: spending)
    }

    /// 01 屏那张纸条：昨天（日历）没收摊 → 那天的张数与主币种合计；0 张也返回（文案由 UI 定）。
    /// 收过了 / 昨天在开街之前（第一天打开没有「昨天」）→ nil。
    /// ⚠️ `count` 数全部币种的小票（收摊是一天一收、各币种一起收），`total` 只合主币种（契约形状只有一个数；
    /// 多币种那天要逐币种显示请读 `daySummary(dayKey:)` 的 `totals`）。
    static func unclosedYesterday(env: PeriodEngine.Env = .current,
                                  context: ModelContext) -> (dayKey: String, count: Int, total: Double)? {
        guard let today = StreetClock.date(fromDayKey: currentDayKey(at: env.now)),
              let yesterday = StreetClock.calendar.date(byAdding: .day, value: -1, to: today) else { return nil }
        let key = StreetClock.dayKey(yesterday)
        if let first = env.firstOpenAt, key < StreetClock.dayKey(first) { return nil }
        guard dayClose(dayKey: key, context: context) == nil else { return nil }
        let rows = PeriodEngine.spendingReceipts(from: StreetClock.startOfDay(yesterday), to: today, context: context)
        let home = rows.filter { $0.currencyCode == env.homeCurrency }.map(\.amount)
        return (key, rows.count, MoneyRounding.displaySum(home, times: 1, to: env.homeCurrency))
    }

    /// 连续收摊几天（04 屏日结单底下「连续收摊 N 天」）：从 `dayKey` 那天往回数，数到第一天没有日结单为止；
    /// 那天自己没收 → 0。补收的也算（「补的也算一个封」）。
    static func closeStreak(endingAt dayKey: String, context: ModelContext) -> Int {
        guard var cursor = StreetClock.date(fromDayKey: dayKey) else { return 0 }
        let closed = Set(((try? context.fetch(FetchDescriptor<DayClose>())) ?? []).map(\.dayKey))
        var count = 0
        while count < 3660, closed.contains(StreetClock.dayKey(cursor)),
              let previous = StreetClock.calendar.date(byAdding: .day, value: -1, to: cursor) {
            count += 1
            cursor = StreetClock.startOfDay(previous)
        }
        return count
    }

    /// 本期收了几天 / 过了几天（01 屏「收摊 21 / 23 天」）：
    /// `closed` = 期首到今天的日结单数；`elapsed` = 期首到昨天的天数，今天收了再 +1。
    static func closedDaysThisPeriod(env: PeriodEngine.Env = .current,
                                     context: ModelContext) -> (closed: Int, elapsed: Int) {
        let todayKey = currentDayKey(at: env.now)
        guard let today = StreetClock.date(fromDayKey: todayKey) else { return (0, 0) }
        let period = PeriodEngine.range(containing: today, billingDay: env.billingDay)
        let rows = closes(from: period.lowerBound, to: nextDay(after: today), context: context)
        let closedToday = rows.contains { $0.dayKey == todayKey }
        let before = PeriodEngine.days(from: period.lowerBound, to: today)
        return (rows.count, before + (closedToday ? 1 : 0))
    }

    // MARK: - 内部

    /// 收摊时电力剩多少（设了才有）：那天所在一期的计划额 − 期首到那天结束的花销（电力口径）。
    private static func powerLeft(dayStart: Date, dayEnd: Date, env: PeriodEngine.Env,
                                  context: ModelContext) -> Double? {
        let period = PeriodEngine.range(containing: dayStart, billingDay: env.billingDay)
        let key = PeriodEngine.key(for: dayStart, billingDay: env.billingDay)
        guard let plan = PeriodEngine.activePowerPlan(start: period.lowerBound, end: period.upperBound, key: key,
                                                      currency: env.homeCurrency, context: context) else { return nil }
        let rows = PeriodEngine.spendingReceipts(from: period.lowerBound, to: dayEnd, currency: plan.currencyCode,
                                                 context: context)
        return MoneyRounding.round(plan.amount - PeriodEngine.powerSpent(rows, currency: plan.currencyCode),
                                   to: plan.currencyCode)
    }

    /// 下一天的第一时刻（按日历加一天，夏令时那天照样是「一天」）。
    static func nextDay(after dayStart: Date) -> Date {
        let cal = StreetClock.calendar
        let start = cal.startOfDay(for: dayStart)
        return cal.date(byAdding: .day, value: 1, to: start).map { cal.startOfDay(for: $0) }
            ?? start.addingTimeInterval(86_400)
    }
}
