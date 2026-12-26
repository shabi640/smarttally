//
//  StatementEngine.swift
//  finance · v7 引擎 E1（契约 §5.1；UI-SPEC §3.3、§3.6、§3.9「存到了」、§3.15、§8「月底 / 月底守住了电力 / 结账日那天」）
//
//  月结单：一期 × 一个币种一张，打出来就不再动（改小票、改结账日都不回写 —— UI-SPEC §3.15）。
//
//  · 什么时候打（RULINGS F6-25，改写 F1-4 的月结单那半句）：一期结束（期末那天的 24:00 = 次日 0 点）之后，
//    最后一天有了日结单就打（期内就收了的 0 点一到就打；过了 0 点补收的，补收那一下就打 —— 每天都收了就是「满」）；
//    最后一天一直没收，等到新一期第一天 22:00 再打（照实是「没收满」）。打出来就不再动，之后再补收不回写。
//  · 谁来触发：① 收摊那一下 —— `DayCloseEngine.close` 同步发 `dayClosed`，`handle` 当场调 `generateIfDue`（补收最后一天之后不用等下次进 App）；
//    ② `StreetMaintenance` 的「月结单补生成」一步 —— 启动一次、之后每次回前台（两趟至少隔 60 秒）跑：0 点之后打期内就收了的、22:00 之后打没收的。
//  · 补哪几期：从 `StreetSettings.firstOpenAt` 所在那一期起，接着**架上最后一张月结单的期末**往后排，到上一期为止。
//    改过结账日时，新日子切出来的那一期如果和已打的月结单重叠，就从已打的期末截起（过渡期，键 = 截起那天 "2026-11-01"），
//    ⛔ 不重打、不重叠、不重复发「结」。
//  · 每一期：在这期有小票（算进花掉的）或有电力的币种各一张；主币种那张只要这期有任何动静（任何币种、任何档位的小票 /
//    收摊 / 电力）也打 —— 「满 / 守 / 存到了」只盖在主币种这张上，全月在国外只记了日元的那个月照样能「满」。
//  · 主币种那张：`isFull` = 这期每一天都有日结单；`isHeld` = 这期有电力计划（未撤）且电力口径的花销 ≤ 计划额
//    （不含固定账单：10 月 £2,140 −房子 · 订阅 £1,228 = £912 ≤ £1,200 → 守住、剩 £288）；
//    `isSaved` = 任一金库目标的累计存入（按 `vaultGoalID` 求和、正存负取）在这期里**跨过**目标额（之前没到、期末到了）。
//  · 按店：`Transaction.category`（规范名）分组，张数含退款那一张，金额降序；`total` / `receiptCount` 只算花掉的小票。
//  · 章：每期一枚「结」（`monthClose`）+ 满 / 守 / 存到了，全挂在主币种那张上（`sourceID`），`periodKey` = 这期的键。
//  · 回执：每期一条 `generateStatement`（actor `auto`，不可撤销）；每张发一次 `statementGenerated`。
//  · `remark`（掌柜末尾一句）先留 nil（E7 以后填）。
//

import Foundation
import SwiftData

/// 月结单上一家店的一行（11 屏长小票的一行；显示名已按语言翻好）。
struct StatementLine: Hashable {
    /// 店名（库里的规范名 / 用户开的店名）。
    var shop: String
    /// 屏上印的店名（「吃饭」/ "Food"）。
    var displayName: String
    /// 几张（含退款那一张）。
    var count: Int
    var total: Double
}

enum StatementEngine {

    /// 一次最多补几期（防止时钟乱跳时转圈；20 年）。
    static let maxPeriodsPerRun = 240

    // MARK: - 登记

    /// 登记：收了（含补收）已经结束的那一期里的某一天时，当场把到期还没打的月结单补齐 —— 补收最后一天之后立刻打出来；
    /// 别的时候由 `StreetMaintenance`（启动 / 回前台）调 `generateIfDue`。
    /// 重复调只登记一次，`StreetEvents.reset()` 之后能再装（键与 `EngineRegistry` 外层不同名，见 `StampEngine.install`）。
    static func install() {
        StreetEvents.installOnce("StatementEngine.on") {
            StreetEvents.on { event, context in
                StatementEngine.handle(event, context: context)
            }
        }
    }

    /// 事件处理（单测直接调）。
    static func handle(_ event: StreetEvent, env: PeriodEngine.Env = .current, context: ModelContext) {
        guard case .dayClosed(let slip) = event,
              let day = StreetClock.date(fromDayKey: slip.dayKey) else { return }
        let period = PeriodEngine.range(containing: day, billingDay: env.billingDay)
        guard period.upperBound <= env.now else { return }
        do {
            try generateIfDue(env: env, context: context)
        } catch {
            #if DEBUG
            print("StatementEngine.handle failed: \(error)")
            #endif
        }
    }

    // MARK: - 生成

    /// 把到期还没打的月结单补齐（见文件头），返回这次打的（按期、主币种在前）。
    @discardableResult
    static func generateIfDue(env: PeriodEngine.Env = .current, context: ModelContext) throws -> [MonthStatement] {
        guard let firstOpen = env.firstOpenAt else { return [] }
        let natural = PeriodEngine.isNaturalMonth(env.billingDay)
        var cursor = PeriodEngine.range(containing: firstOpen, billingDay: env.billingDay).lowerBound
        let shelf = (try? context.fetch(FetchDescriptor<MonthStatement>())) ?? []
        if let lastEnd = shelf.map(\.periodEnd).max(), lastEnd > cursor { cursor = lastEnd }

        var made: [MonthStatement] = []
        var lastKey: String?
        for _ in 0..<maxPeriodsPerRun {
            let regular = PeriodEngine.range(containing: cursor, billingDay: env.billingDay)
            let start = cursor, end = regular.upperBound
            guard start < end, isDue(periodEnd: end, env: env, context: context) else { break }
            let key = PeriodEngine.key(periodStart: start, naturalMonth: natural && start == regular.lowerBound)
            let batch = try generatePeriod(key: key, start: start, end: end, env: env, context: context)
            if !batch.isEmpty {
                made += batch
                lastKey = key
            }
            cursor = end
        }
        if let lastKey { env.writeLastStatementPeriodKey(lastKey) }
        if !made.isEmpty { StreetEvents.post(.awardsChanged, context: context) }
        return made
    }

    /// 这一期（期末 = `end`，即最后一天之后的 0 点）到没到打月结单的时候（F6-25）：期已结束，并且
    /// 最后一天有日结单（含补收），或者现在已经到了新一期第一天的 22:00（`DayCloseEngine.closeHour`）。
    static func isDue(periodEnd end: Date, env: PeriodEngine.Env = .current, context: ModelContext) -> Bool {
        guard end <= env.now else { return false }
        let lastDay = StreetClock.dayKey(end.addingTimeInterval(-1))
        if DayCloseEngine.dayClose(dayKey: lastDay, context: context) != nil { return true }
        let cal = StreetClock.calendar
        let deadline = cal.date(bySettingHour: DayCloseEngine.closeHour, minute: 0, second: 0, of: cal.startOfDay(for: end))
            ?? end.addingTimeInterval(Double(DayCloseEngine.closeHour) * 3600)
        return env.now >= deadline
    }

    private static func generatePeriod(key: String, start: Date, end: Date, env: PeriodEngine.Env,
                                       context: ModelContext) throws -> [MonthStatement] {
        let everything = PeriodEngine.allReceipts(from: start, to: end, context: context)
        let receipts = everything.filter(\.countsTowardSpending)
        let closes = DayCloseEngine.closes(from: start, to: end, context: context)
        let plans = PeriodEngine.activePowerPlans(start: start, end: end, key: key, context: context)
        var codes = Set(receipts.map(\.currencyCode))
        for plan in plans { codes.insert(plan.currencyCode) }
        // 主币种那张：这期有任何动静就打（钱庄的行也算 —— 只存了钱、存到了目标的那个月也该有「存到了」）。
        if !everything.isEmpty || !closes.isEmpty || !plans.isEmpty { codes.insert(env.homeCurrency) }
        guard !codes.isEmpty else { return [] }

        let home = env.homeCurrency
        let ordered = codes.sorted { a, b in a == home ? b != home : (b == home ? false : a < b) }
        let saved = goalReached(from: start, to: end, context: context)
        var statements: [MonthStatement] = []
        for code in ordered {
            let s = makeStatement(key: key, currency: code, start: start, end: end,
                                  receipts: receipts.filter { $0.currencyCode == code }, closedDays: closes.count,
                                  plan: plans.filter { $0.currencyCode == code }.max { $0.setAt < $1.setAt },
                                  isHome: code == home, saved: saved, now: env.now)
            context.insert(s)
            statements.append(s)
        }
        guard let main = statements.first(where: { $0.currencyCode == home }) ?? statements.first else { return [] }

        var kinds: [AwardKind] = [.monthClose]
        if main.isFull { kinds.append(.monthFull) }
        if main.isHeld { kinds.append(.monthHeld) }
        if main.isSaved { kinds.append(.monthSaved) }
        let awards = kinds.map { Award(kind: $0, earnedAt: env.now, periodKey: key, sourceID: main.id) }
        for award in awards { context.insert(award) }

        try HistoryEngine.record(kind: .generateStatement, actor: .auto,
                                 title: (zh: "打了 \(PeriodEngine.label(key, lang: "zh-Hans"))的月结单",
                                         en: "Printed the \(PeriodEngine.label(key, lang: "en")) statement"),
                                 detail: detail(statements),
                                 undo: nil, entityIDs: statements.map(\.id), awardIDs: awards.map(\.id), context: context)
        for s in statements { StreetEvents.post(.statementGenerated(s), context: context) }
        return statements
    }

    /// 回执那一行的小字：主币种「£2,140 · 86 张 · 收摊 31 / 31 · 满 · 守住了」，其他币种接在后面。
    private static func detail(_ statements: [MonthStatement]) -> (zh: String, en: String) {
        guard let main = statements.first else { return ("", "") }
        var zh = "\(PeriodEngine.wholeMoney(main.total, main.currencyCode)) · \(main.receiptCount) 张 · 收摊 \(main.closedDays) / \(main.daysInPeriod)"
        var en = "\(PeriodEngine.wholeMoney(main.total, main.currencyCode)) · \(PeriodEngine.plural(main.receiptCount, "receipt")) · closed \(main.closedDays) / \(main.daysInPeriod)"
        if main.isFull { zh += " · 满"; en += " · FULL" }
        if main.isHeld { zh += " · 守住了"; en += " · held" }
        if main.isSaved { zh += " · 存到了"; en += " · saved" }
        for other in statements.dropFirst() {
            let money = PeriodEngine.wholeMoney(other.total, other.currencyCode)
            zh += " · \(money)"
            en += " · \(money)"
        }
        return (zh, en)
    }

    /// 按库里的数据算一张（不落库）。`generateIfDue` 与 `preview` 共用。
    private static func makeStatement(key: String, currency: String, start: Date, end: Date,
                                      receipts: [Transaction], closedDays: Int, plan: PowerPlan?,
                                      isHome: Bool, saved: Bool, now: Date) -> MonthStatement {
        let grouped = Dictionary(grouping: receipts, by: \.category)
        let lines = grouped.map { shop, rows in
            MonthStatement.Line(shop: shop, count: rows.count,
                                total: MoneyRounding.displaySum(rows.map(\.amount), times: 1, to: currency))
        }
        let total = MoneyRounding.displaySum(receipts.map(\.amount), times: 1, to: currency)
        let days = PeriodEngine.dayCount(start..<end)
        var held = false
        if isHome, let plan {
            let spent = PeriodEngine.powerSpent(receipts, currency: currency)
            held = MoneyRounding.toMinorUnits(spent, code: currency) <= MoneyRounding.toMinorUnits(plan.amount, code: currency)
        }
        return MonthStatement(periodKey: key, currencyCode: currency, periodStart: start, periodEnd: end,
                              generatedAt: now, total: total, receiptCount: receipts.count,
                              closedDays: closedDays, daysInPeriod: days, lines: lines,
                              powerAmount: plan?.amount,
                              isFull: isHome && days > 0 && closedDays >= days,
                              isHeld: held, isSaved: isHome && saved, remark: nil)
    }

    /// 任一金库目标的累计存入在 `[start, end)` 里跨过了目标额（期首前没到、期末到了）。
    static func goalReached(from start: Date, to end: Date, context: ModelContext) -> Bool {
        let goals = (try? context.fetch(FetchDescriptor<VaultGoal>())) ?? []
        guard !goals.isEmpty else { return false }
        let deposit = LedgerEntryKind.savingsDeposit.rawValue
        let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate {
            $0.entryKind == deposit && $0.vaultGoalID != nil && $0.date < end
        })
        let rows = (try? context.fetch(descriptor)) ?? []
        for goal in goals {
            let mine = rows.filter { $0.vaultGoalID == goal.id && $0.currencyCode == goal.currencyCode }
            let before = MoneyRounding.displaySum(mine.filter { $0.date < start }.map(\.amount), times: 1, to: goal.currencyCode)
            let after = MoneyRounding.displaySum(mine.map(\.amount), times: 1, to: goal.currencyCode)
            let target = MoneyRounding.round(goal.target, to: goal.currencyCode)
            if before < target && after >= target { return true }
        }
        return false
    }

    // MARK: - 读

    /// 已打的那一张（没有 = nil）。
    static func statement(periodKey: String, currency: String, context: ModelContext) -> MonthStatement? {
        let descriptor = FetchDescriptor<MonthStatement>(predicate: #Predicate {
            $0.periodKey == periodKey && $0.currencyCode == currency
        })
        return (try? context.fetch(descriptor))?.first
    }

    /// 架上的月结单（10 屏「架上 10 张」）：某个币种的，新的在前。
    static func statements(currency: String, context: ModelContext) -> [MonthStatement] {
        let descriptor = FetchDescriptor<MonthStatement>(predicate: #Predicate { $0.currencyCode == currency },
                                                         sortBy: [SortDescriptor(\.periodStart, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }

    /// 进行中的本期「活」月结单（不落库、不发章）：小票、收摊天数、守没守住都算到现在为止；
    /// `isFull` 要等每一天都收了才会真（进行中的一期通常是 false）。键认不出时按现在所在的这一期算。
    static func preview(periodKey: String, currency: String, env: PeriodEngine.Env = .current,
                        context: ModelContext) -> MonthStatement {
        let r = PeriodEngine.range(forKey: periodKey, billingDay: env.billingDay)
            ?? PeriodEngine.range(containing: env.now, billingDay: env.billingDay)
        let receipts = PeriodEngine.spendingReceipts(from: r.lowerBound, to: r.upperBound, currency: currency, context: context)
        let closes = DayCloseEngine.closes(from: r.lowerBound, to: r.upperBound, context: context)
        let plan = PeriodEngine.activePowerPlan(start: r.lowerBound, end: r.upperBound, key: periodKey,
                                                currency: currency, context: context)
        let isHome = currency == env.homeCurrency
        let saved = isHome && goalReached(from: r.lowerBound, to: min(r.upperBound, max(env.now, r.lowerBound)), context: context)
        return makeStatement(key: periodKey, currency: currency, start: r.lowerBound, end: r.upperBound,
                             receipts: receipts, closedDays: closes.count, plan: plan,
                             isHome: isHome, saved: saved, now: env.now)
    }

    /// 长小票上的行（显示名按语言翻好；顺序 = 存的顺序：金额降序、同额按店名）。
    static func lines(_ s: MonthStatement, lang: String = AppLanguage.current) -> [StatementLine] {
        s.lines.map {
            StatementLine(shop: $0.shop, displayName: ShopNaming.displayName(canonical: $0.shop, lang: lang),
                          count: $0.count, total: $0.total)
        }
    }
}
