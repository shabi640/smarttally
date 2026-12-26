//
//  StreetClockTests.swift
//  financeTests · v7 数据层（P0-C1）—— 时钟、dayKey / weekKey、启动参数解析
//

import Testing
import Foundation
@testable import finance

extension StreetDomainTests {

@Suite("StreetClock 与启动参数")
struct ClockTests {

    @Test func dayKeyRoundTrip() throws {
        let d = V7Test.date(2026, 11, 24, 9, 41)
        #expect(StreetClock.dayKey(d) == "2026-11-24")
        let back = try #require(StreetClock.date(fromDayKey: "2026-11-24"))
        #expect(back == StreetClock.startOfDay(d))
        #expect(StreetClock.dayKey(back) == "2026-11-24")
        #expect(StreetClock.dayKey(V7Test.date(2026, 1, 5, 0, 0)) == "2026-01-05")
        #expect(StreetClock.date(fromDayKey: "2026-02-30") == nil)
        #expect(StreetClock.date(fromDayKey: "2026-2-03") == nil)
        #expect(StreetClock.date(fromDayKey: "abc") == nil)
        #expect(StreetClock.date(fromDayKey: "2028-02-29") != nil)
        #expect(StreetClock.startOfDay(d) == V7Test.date(2026, 11, 24, 0, 0))
    }

    @Test func weekKeyIsISOMondayFirst() {
        #expect(StreetClock.calendar.firstWeekday == 2)
        #expect(StreetClock.calendar.identifier == .gregorian)
        #expect(StreetClock.weekKey(V7Test.date(2026, 11, 24)) == "2026-W48")
        #expect(StreetClock.weekKey(V7Test.date(2026, 11, 23, 0, 30)) == "2026-W48")   // 周一
        #expect(StreetClock.weekKey(V7Test.date(2026, 11, 22, 23, 30)) == "2026-W47")  // 周日还是上一周
        // 跨年那周：ISO 年。
        #expect(StreetClock.weekKey(V7Test.date(2025, 12, 29)) == "2026-W01")
        #expect(StreetClock.weekKey(V7Test.date(2026, 12, 31)) == "2026-W53")
        #expect(StreetClock.weekKey(V7Test.date(2027, 1, 1)) == "2026-W53")
        #expect(StreetClock.weekKey(V7Test.date(2027, 1, 4)) == "2027-W01")
    }

    @Test func pinnedNowStaysPut() throws {
        let original = StreetClock.now
        defer { StreetClock.now = original }
        let pinned = try #require(V7LaunchOptions.parseDate("2026-11-24T22:10:00Z"))
        StreetClock.now = { pinned }
        let a = StreetClock.now()
        Thread.sleep(forTimeInterval: 0.01)
        let b = StreetClock.now()
        #expect(a == pinned)
        #expect(a == b)
        #expect(StreetClock.todayKey() == StreetClock.dayKey(pinned))
    }

    @Test func parsesLaunchArguments() {
        let p = V7LaunchOptions.parse(["smart tally", "-v7Fixture", "mockup", "-v7Screen", "04-close",
                                       "-v7Lang", "EN", "-v7Theme", "dark", "-v7Now", "2026-11-24T22:10:00Z"])
        #expect(p.isMockupFixture)
        #expect(p.fixture == "mockup")
        #expect(p.screen == "04-close")
        #expect(p.lang == "en")
        #expect(p.theme == "dark")
        #expect(p.nowArgument == "2026-11-24T22:10:00Z")
        #expect(V7LaunchOptions.appLanguage(for: "zh") == "zh-Hans")
        #expect(V7LaunchOptions.appLanguage(for: "en") == "en")
        #expect(V7LaunchOptions.appLanguage(for: "fr") == nil)

        let empty = V7LaunchOptions.parse(["smart tally"])
        #expect(empty == V7LaunchOptions.Parsed())
        #expect(!empty.isMockupFixture)
        // 参数后面紧跟另一个 -v7 参数 = 没给值。
        let dangling = V7LaunchOptions.parse(["x", "-v7Screen", "-v7Lang", "zh"])
        #expect(dangling.screen == nil)
        #expect(dangling.lang == "zh")
    }

    @Test func parsesNowFormats() throws {
        let utc = try #require(V7LaunchOptions.parseDate("2026-11-24T22:10:00Z"))
        let frac = try #require(V7LaunchOptions.parseDate("2026-11-24T22:10:00.000Z"))
        #expect(utc == frac)
        let london = try #require(TimeZone(identifier: "Europe/London"))
        let local = try #require(V7LaunchOptions.parseDate("2026-11-24T22:10", timeZone: london))
        #expect(local == utc)   // 11 月伦敦 = UTC
        let spaced = try #require(V7LaunchOptions.parseDate("2026-11-24 22:10", timeZone: london))
        #expect(spaced == utc)
        let dateOnly = try #require(V7LaunchOptions.parseDate("2026-11-24", timeZone: london))
        #expect(dateOnly == utc.addingTimeInterval(-(22 * 3600 + 600)))
        #expect(V7LaunchOptions.parseDate("tomorrow") == nil)
    }

    @Test func mockupNowIsTuesdayMorning() {
        let parts = StreetClock.calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday],
                                                        from: MockupFixture.now)
        #expect(parts.year == 2026)
        #expect(parts.month == 11)
        #expect(parts.day == 24)
        #expect(parts.hour == 9)
        #expect(parts.minute == 41)
        #expect(parts.weekday == 3)   // 公历 weekday：1 = 周日，3 = 周二
    }
}
}
