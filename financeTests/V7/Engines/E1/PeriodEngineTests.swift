//
//  PeriodEngineTests.swift
//  financeTests · v7 引擎 E1 —— 账期（结账日）：区间 / 键 / 标签 / 第几天 / 月底档 / 与 MonthPeriod 同源 / 62 屏单子 / 改结账日
//
//  跑法：`bash scripts/v7/test.sh financeTests/PeriodEngineTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite("PeriodEngine 账期", .v7Serial)
struct PeriodEngineTests {

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        E1Test.date(y, m, day, h, min)
    }

    // MARK: - 区间 / 键 / 标签

    @Test func naturalMonth() {
        let now = d(2026, 11, 24, 9, 41)
        let r = PeriodEngine.range(containing: now, billingDay: 1)
        #expect(r.lowerBound == d(2026, 11, 1, 0, 0))
        #expect(r.upperBound == d(2026, 12, 1, 0, 0))
        #expect(PeriodEngine.key(for: now, billingDay: 1) == "2026-11")
        #expect(PeriodEngine.label("2026-11", lang: "zh-Hans") == "11 月")
        #expect(PeriodEngine.label("2026-11", lang: "en") == "Nov")
        #expect(PeriodEngine.label("2026-09", lang: "en") == "Sep")
        #expect(PeriodEngine.dayIndex(now, billingDay: 1) == 24)              // 01 屏「第 24 天」
        #expect(PeriodEngine.daysRemaining(after: now, billingDay: 1) == 6)   // UI-SPEC §4「还有 6 天」
        #expect(PeriodEngine.daysInPeriod(containing: now, billingDay: 1) == 30)
        // 期首那一刻属于本期，前一秒属于上一期。
        #expect(PeriodEngine.key(for: d(2026, 11, 1, 0, 0), billingDay: 1) == "2026-11")
        #expect(PeriodEngine.key(for: d(2026, 11, 1, 0, 0).addingTimeInterval(-1), billingDay: 1) == "2026-10")
    }

    @Test func billingDay20() {
        let now = d(2026, 11, 24, 9, 41)
        let r = PeriodEngine.range(containing: now, billingDay: 20)
        #expect(r.lowerBound == d(2026, 11, 20, 0, 0))
        #expect(r.upperBound == d(2026, 12, 20, 0, 0))
        #expect(PeriodEngine.key(for: now, billingDay: 20) == "2026-11-20")
        #expect(PeriodEngine.label("2026-11-20", lang: "zh-Hans") == "11.20 期")   // 63 屏「11.20 期」
        #expect(PeriodEngine.label("2026-10-20", lang: "en") == "10.20 period")   // png-en/63「10.20 period」
        #expect(PeriodEngine.dayIndex(now, billingDay: 20) == 5)                  // 62 屏「今天第 5 天」
        #expect(PeriodEngine.daysRemaining(after: now, billingDay: 20) == 25)     // 11.25 … 12.19
        #expect(PeriodEngine.daysInPeriod(containing: now, billingDay: 20) == 30)
        // 19 号还在上一期（10.20 期 → 11.19）。
        #expect(PeriodEngine.key(for: d(2026, 11, 19, 23, 59), billingDay: 20) == "2026-10-20")
        #expect(PeriodEngine.key(for: d(2026, 11, 20, 0, 0), billingDay: 20) == "2026-11-20")
        #expect(PeriodEngine.dayIndex(d(2026, 12, 19, 12, 0), billingDay: 20) == 30)
        #expect(PeriodEngine.daysRemaining(after: d(2026, 12, 19, 12, 0), billingDay: 20) == 0)
    }

    @Test func monthEndClampsInShortMonths() {
        // 31 = 月底：每一期从「这个月最后一天」起。
        let feb = PeriodEngine.range(containing: d(2027, 2, 15), billingDay: 31)
        #expect(feb.lowerBound == d(2027, 1, 31, 0, 0))
        #expect(feb.upperBound == d(2027, 2, 28, 0, 0))
        #expect(PeriodEngine.dayCount(feb) == 28)                                  // 钳位后最短的一期
        let mar = PeriodEngine.range(containing: d(2027, 2, 28, 8, 0), billingDay: 31)
        #expect(mar.lowerBound == d(2027, 2, 28, 0, 0))
        #expect(mar.upperBound == d(2027, 3, 31, 0, 0))
        #expect(PeriodEngine.key(for: d(2027, 2, 28, 8, 0), billingDay: 31) == "2027-02-28")
        let nov = PeriodEngine.range(containing: d(2026, 11, 24), billingDay: 31)
        #expect(nov.lowerBound == d(2026, 10, 31, 0, 0))
        #expect(nov.upperBound == d(2026, 11, 30, 0, 0))
        #expect(PeriodEngine.range(containing: d(2026, 11, 30, 9, 0), billingDay: 31).upperBound == d(2026, 12, 31, 0, 0))
        // 29 / 30 在二月钳到月底（闰年 29 日）。
        #expect(PeriodEngine.range(containing: d(2027, 2, 10), billingDay: 29).lowerBound == d(2027, 1, 29, 0, 0))
        #expect(PeriodEngine.range(containing: d(2027, 2, 10), billingDay: 29).upperBound == d(2027, 2, 28, 0, 0))
        #expect(PeriodEngine.range(containing: d(2028, 2, 29, 9, 0), billingDay: 30).lowerBound == d(2028, 2, 29, 0, 0))
        #expect(PeriodEngine.range(containing: d(2028, 2, 29, 9, 0), billingDay: 30).upperBound == d(2028, 3, 30, 0, 0))
        // 越界的结账日按自然月。
        #expect(PeriodEngine.range(containing: d(2026, 11, 24), billingDay: 0) == PeriodEngine.range(containing: d(2026, 11, 24), billingDay: 1))
        #expect(PeriodEngine.range(containing: d(2026, 11, 24), billingDay: 32) == PeriodEngine.range(containing: d(2026, 11, 24), billingDay: 1))
    }

    /// 1…31 每一档、2026-01-01 → 2028-12-31 每天中午：区间含自身、相邻两期首尾相接、最短 28 天、期首日号 = min(结账日, 当月天数)。
    @Test func everyBillingDayTilesTheCalendar() {
        let cal = StreetClock.calendar
        var failures = 0
        for day in 1...31 {
            var previous: Range<Date>?
            var cursor = d(2026, 1, 1)
            let stop = d(2028, 12, 31)
            while cursor <= stop {
                let r = PeriodEngine.range(containing: cursor, billingDay: day)
                if !r.contains(cursor) { failures += 1 }
                if let p = previous, p != r {
                    if p.upperBound != r.lowerBound { failures += 1 }
                    if PeriodEngine.dayCount(p) < 28 { failures += 1 }
                }
                if day > 1 {
                    let start = r.lowerBound
                    let length = cal.range(of: .day, in: .month, for: start)?.count ?? 0
                    if cal.component(.day, from: start) != min(day, length) { failures += 1 }
                } else if cal.component(.day, from: r.lowerBound) != 1 {
                    failures += 1
                }
                previous = r
                cursor = cal.date(byAdding: .day, value: 1, to: cursor)!
            }
        }
        #expect(failures == 0)
    }

    /// 掌柜问账走的 `MonthPeriod.range` 与街上的 `PeriodEngine.range` 是同一个区间（含 29–31）。
    @Test func sameRangeAsMonthPeriod() {
        let dates = [d(2026, 11, 24, 9, 41), d(2026, 2, 28, 23, 0), d(2027, 2, 1), d(2028, 2, 29), d(2026, 12, 31, 23, 59)]
        for day in [1, 2, 20, 28, 29, 30, 31] {
            for date in dates {
                let mp = MonthPeriod.range(of: date, calendar: StreetClock.calendar, startDay: day)
                #expect(PeriodEngine.range(containing: date, billingDay: day) == mp.start..<mp.end)
            }
        }
        // 29–31 读得回来（StreetSettings.billingDay 与 MonthPeriod.current 共用的那一格；这里用一份私有 defaults，不碰 .standard）。
        let suite = "e1.monthperiod.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        for day in [29, 30, 31] {
            MonthPeriod.set(day, defaults)
            #expect(MonthPeriod.current(defaults) == day)
        }
        MonthPeriod.set(32, defaults)
        #expect(MonthPeriod.current(defaults) == MonthPeriod.natural)
        #expect(defaults.object(forKey: MonthPeriod.storageKey) == nil)
        #expect(MonthPeriod.settingsValueText(31, lang: "zh-Hans") == "每月最后一天起")
        #expect(MonthPeriod.settingsValueText(20, lang: "zh-Hans") == "每月 20 日起")
        #expect(MonthPeriod.settingsValueText(1, lang: "en") == "Calendar month")
    }

    @Test func keysParseBackToRanges() {
        #expect(PeriodEngine.parse("2026-10")?.naturalMonth == true)
        #expect(PeriodEngine.parse("2026-10-20")?.day == 20)
        #expect(PeriodEngine.parse("2026-13") == nil)
        #expect(PeriodEngine.parse("oops") == nil)
        #expect(PeriodEngine.label("oops", lang: "en") == "oops")
        #expect(PeriodEngine.range(forKey: "2026-10", billingDay: 20) == d(2026, 10, 1, 0, 0)..<d(2026, 11, 1, 0, 0))
        #expect(PeriodEngine.range(forKey: "2026-10-20", billingDay: 20) == d(2026, 10, 20, 0, 0)..<d(2026, 11, 20, 0, 0))
        #expect(PeriodEngine.range(forKey: "2026-11-30", billingDay: 31) == d(2026, 11, 30, 0, 0)..<d(2026, 12, 31, 0, 0))
        #expect(PeriodEngine.startDate(ofKey: "2026-02-30") == nil)
    }

    @Test func comparisonWording() {
        #expect(PeriodEngine.comparisonLabel(billingDay: 1, lang: "zh-Hans") == "比上月同期")
        #expect(PeriodEngine.comparisonLabel(billingDay: 20, lang: "zh-Hans") == "比上期同期")
        #expect(PeriodEngine.trendLabel(billingDay: 1, lang: "zh-Hans") == "近 12 个月")
        #expect(PeriodEngine.trendLabel(billingDay: 20, lang: "zh-Hans") == "近 12 期")
        #expect(PeriodEngine.trendLabel(billingDay: 20, lang: "en") == "Last 12 periods")   // png-en/63
    }

    // MARK: - 62 屏

    @Test func affectedRowsMatchScreen62() throws {
        let (container, ctx) = try E1Test.seededStore()
        _ = container
        try MockupFixture.seedPowerPlan(context: ctx)     // 62 屏背后是设了电力的设置页（16 屏「本月电力 £1,200」）
        let env = E1Test.mockupEnv()
        let zh = PeriodEngine.affectedRows(byChangingBillingDayTo: 20, lang: "zh-Hans", env: env, context: ctx)
        #expect(zh.count == 6)
        #expect(zh.map(\.key) == ["这期", "月结单", "电力", "账本", "不跟着变的", "改了"])
        #expect(zh[0].value == "11.20 → 12.19 · 今天第 5 天")
        #expect(zh[1].value == "12.19 收摊后打 · 叫「11.20 期」")
        // 稿图印 £996（截断的格子相加）；数据是 1,200 −（46 + 30 + 31 + 48.50 + 49.50）= 995（FIXTURE.md §8-12）。
        #expect(zh[2].value.hasPrefix("发薪日那天重新满 · 本期剩 "))
        #expect(zh[2].value.contains("995"))
        #expect(zh[3].value == "格子从 20 号排到下月 19 号 · 12·1 标出来")
        #expect(zh[4].value == "天上的应季装饰、告示的周题还按日历走")
        #expect(zh[5].value == "这期就按新日子算 · 打过的月结单不动")

        let en = PeriodEngine.affectedRows(byChangingBillingDayTo: 20, lang: "en", env: env, context: ctx)
        #expect(en.map(\.key) == ["This period", "Statement", "Power", "Ledger", "Unchanged", "Switching"])
        #expect(en[0].value == "11.20 → 12.19 · today is day 5")
        #expect(en[1].value == "prints after closing on 12.19 · called the \"11.20 period\"")
        #expect(en[2].value.hasPrefix("refills on payday · "))
        #expect(en[2].value.hasSuffix("995 left this period"))
        #expect(en[3].value == "cells run from the 20th to the 19th next month · 12·1 marked")

        // 其他档：1 号（自然月）、月底、不是发薪日的日子、没给 context（没有「本期剩」）。
        let natural = PeriodEngine.affectedRows(byChangingBillingDayTo: 1, lang: "zh-Hans", env: env, context: ctx)
        #expect(natural[0].value == "11.1 → 11.30 · 今天第 24 天")
        #expect(natural[1].value == "11.30 收摊后打 · 叫「11 月」")
        #expect(natural[3].value == "格子从 1 号排到月底")
        let monthEnd = PeriodEngine.affectedRows(byChangingBillingDayTo: 31, lang: "zh-Hans", env: env)
        #expect(monthEnd[0].value == "10.31 → 11.29 · 今天第 25 天")
        #expect(monthEnd[2].value == "每月最后一天重新满")
        #expect(monthEnd[3].value == "格子从 31 号排到下月 29 号 · 11·1 标出来")
        let day15 = PeriodEngine.affectedRows(byChangingBillingDayTo: 15, lang: "en", env: env)
        #expect(day15[2].value == "refills on the 15th")
        #expect(PeriodEngine.affected(byChangingBillingDayTo: 20, lang: "zh-Hans").count == 6)
    }

    // MARK: - 改结账日

    @Test func setBillingDayWritesRecordsAndIsUndoable() throws {
        let (container, ctx) = try E1Test.store()
        _ = container
        let writes = E1Test.Writes()
        let env = E1Test.env(now: d(2026, 11, 24, 9, 41), billingDay: 1, writes: writes)
        let record = try #require(try PeriodEngine.setBillingDay(20, env: env, context: ctx))
        #expect(writes.billingDays == [20])
        #expect(record.changeKind == .setBillingDay)
        #expect(record.changeActor == .me)
        #expect(record.undoable)
        #expect(record.titleZh == "结账日改成 20 号")
        #expect(record.titleEn == "Month starts on the 20th")
        #expect(record.detailZh == "这期 11.20 → 12.19")
        let ops = try #require(record.undoPlan?.ops)
        #expect(ops.count == 1)
        if case .setBillingDay(let old) = ops[0] { #expect(old == 1) } else { Issue.record("撤销载荷不是 setBillingDay") }
        // 选的就是现在这个日子：什么都不做。
        #expect(try PeriodEngine.setBillingDay(1, env: env, context: ctx) == nil)
        #expect(writes.billingDays == [20])
        // 越界抛错、不写。
        #expect(throws: PeriodEngine.PeriodError.invalidBillingDay(0)) { try PeriodEngine.setBillingDay(0, env: env, context: ctx) }
        #expect(throws: PeriodEngine.PeriodError.invalidBillingDay(32)) { try PeriodEngine.setBillingDay(32, env: env, context: ctx) }
        #expect(writes.billingDays == [20])
        // 月底那一档的说法。
        let monthEnd = try #require(try PeriodEngine.setBillingDay(31, env: env, context: ctx))
        #expect(monthEnd.titleZh == "结账日改成月底")
        #expect(E1Test.records(ctx).count == 2)
    }
}
