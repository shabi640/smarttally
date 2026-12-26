//
//  StreetClock.swift
//  finance · v7 数据层（P0-C1，契约 §1.4）
//
//  v7 唯一的「现在」与「日历」。⛔ v7 代码不直接 `Date()` / `Calendar.current`。
//
//  · `now`：默认 `Date.init`。**静态存储属性的初始化是懒的、只跑一次**（swift_once），
//    所以第一次有人读 `StreetClock.now` 时才去看启动参数 —— `-v7Now` / `-v7Fixture mockup`
//    一定在任何一次 `now()` 之前生效。测试可以直接赋值钉死，用完复原。
//  · `calendar`：公历（dayKey / periodKey 都是公历串，和历 / 佛历会把年份变成 8 / 2569），
//    时区与 locale 跟系统，**周一为一周开始**、`minimumDaysInFirstWeek = 4`（与 ISO 8601 周同口径，
//    于是 `calendar.component(.weekOfYear)` 和 `weekKey` 不打架）。
//

import Foundation

enum StreetClock {

    /// 现在。默认系统时间；`-v7Now <ISO8601>` 钉死；`-v7Fixture mockup` 没给 `-v7Now` 时钉在 `MockupFixture.now`。
    static var now: () -> Date = StreetClock.launchNow()

    private static func launchNow() -> () -> Date {
        if let pinned = V7LaunchOptions.pinnedNow { return { pinned } }
        return Date.init
    }

    /// 当前日历：公历、系统时区与 locale、周一为一周开始。
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone.current
        c.locale = Locale.current
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }

    /// 本地的「那一天」："2026-11-24"。
    static func dayKey(_ d: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// "2026-11-24" → 那一天本地的第一时刻。格式不对 / 日期不存在（"2026-02-30"）返回 nil。
    static func date(fromDayKey key: String) -> Date? {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        let cal = calendar
        var comps = DateComponents()
        comps.year = y; comps.month = m; comps.day = d
        guard let date = cal.date(from: comps) else { return nil }
        // 反查一次：DateComponents 会把 2 月 30 日滚成 3 月 2 日，那不是这个键说的那一天。
        let back = cal.dateComponents([.year, .month, .day], from: date)
        guard back.year == y, back.month == m, back.day == d else { return nil }
        return cal.startOfDay(for: date)
    }

    /// ISO 8601 周："2026-W48"（周一起；跨年那周归 ISO 年，例如 2027-01-01 → "2026-W53"）。
    static func weekKey(_ d: Date) -> String {
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = calendar.timeZone
        let year = iso.component(.yearForWeekOfYear, from: d)
        let week = iso.component(.weekOfYear, from: d)
        return String(format: "%04d-W%02d", year, week)
    }

    /// 那一天本地的第一时刻。
    static func startOfDay(_ d: Date) -> Date {
        calendar.startOfDay(for: d)
    }

    /// 今天的 dayKey（便捷：`dayKey(now())`）。
    static func todayKey() -> String { dayKey(now()) }
}
