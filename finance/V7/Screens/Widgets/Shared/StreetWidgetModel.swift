//
//  StreetWidgetModel.swift
//  v7 W · 主屏小组件 / 锁屏 / App 内画廊（69 / 70 / 71）共用的「这一刻该画什么」
//
//  ⚠️ 这个文件同时编进主 App 与 PayLogWidgetExtension（小组件 target 的例外表，清单在 docs/v7/W-NOTES.md）：
//     只 import Foundation；只用 E7 的 `StreetWidgetSnapshot`（数据面）。
//
//  快照是 App 写的「上一次算好的数」（E7 `StreetWidgetSnapshotWriter`）。它的口径（E7-NOTES ②「快照」）：
//    · today 的金额 / 张数 / 章 / dayKey / dayLabel / closed 都按**日历日**（F1：一天 0:00–24:00，没有营业日）；
//    · isCloseTime = 22:00–24:00。
//  小组件的时间线要在 App 不开的时候自己翻页，所以每一条 entry 都把快照「推到那一刻」再画（`project`）：
//    · 日历日往后变了 ⇒ 今天归零（£0 · 还没开张）、closed = false（新的一摊还没收）、小票清空、店灯全灭、日期换成那一天；
//    · 账期变了 ⇒ 本期归零、比上期同期不知道（nil）、电力不知道（nil）、进账归零；
//    · 同一期里过了几天 ⇒ 电力的「还有几天 / 每天还能 / 节奏」按 E7 同一套公式重算（KeeperFacts.power）。
//

import Foundation

// MARK: - 时钟口径（与 App 侧逐条相同；小组件进程里没有 StreetClock / KeeperFacts，只能照抄）

enum StreetWidgetClock {
    /// 22:00 收摊（= E7 `NotificationEngine.closeHour`）。
    static let closeHour = 22

    /// = `StreetClock.calendar`：公历、系统时区与 locale、周一为一周开始、minimumDaysInFirstWeek = 4。
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone.current
        c.locale = Locale.current
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }

    /// "2026-11-24"（= `StreetClock.dayKey`）。
    static func dayKey(_ d: Date, _ cal: Calendar) -> String {
        let p = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    /// "2026-11-24" → 那一天的第一时刻；格式不对 / 日子不存在 → nil（= `StreetClock.date(fromDayKey:)`）。
    static func date(fromDayKey key: String, _ cal: Calendar) -> Date? {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        var comps = DateComponents()
        comps.year = y; comps.month = m; comps.day = d
        guard let date = cal.date(from: comps) else { return nil }
        let back = cal.dateComponents([.year, .month, .day], from: date)
        guard back.year == y, back.month == m, back.day == d else { return nil }
        return cal.startOfDay(for: date)
    }

    /// 收摊钮亮不亮（= 快照 `isCloseTime` 的算法）：22:00–24:00。
    static func isCloseTime(_ d: Date, _ cal: Calendar) -> Bool {
        cal.component(.hour, from: d) >= closeHour
    }

    /// 「11.24 TUE」（= E7 写 `dayLabel` 的格式：中英同形）。
    static func dayLabel(_ d: Date, _ cal: Calendar) -> String {
        let weekday = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"][max(0, min(6, cal.component(.weekday, from: d) - 1))]
        let c = cal.dateComponents([.month, .day], from: d)
        return String(format: "%02d.%02d %@", c.month ?? 0, c.day ?? 0, weekday)
    }

    // MARK: 账期（= `MonthPeriod.range`：1 = 自然月；2…31 = 每月 N 号起，短月钳到月底）

    struct Period: Equatable {
        let start: Date
        let end: Date
        /// 这一天是这一期的第几天（1 起）。
        let dayIndex: Int
        /// 这一期一共几天。
        let days: Int
        /// 这一天之后还剩几天（= `KeeperFacts.Period.daysLeftAfterToday`）。
        var daysLeftAfterToday: Int { max(0, days - dayIndex) }
    }

    static func period(containing d: Date, billingDay: Int, _ cal: Calendar) -> Period {
        let r = periodRange(of: d, billingDay: billingDay, cal)
        let start = cal.startOfDay(for: r.start)
        let days = max(1, cal.dateComponents([.day], from: start, to: cal.startOfDay(for: r.end)).day ?? 1)
        let index = (cal.dateComponents([.day], from: start, to: cal.startOfDay(for: d)).day ?? 0) + 1
        return Period(start: r.start, end: r.end, dayIndex: index, days: days)
    }

    static func periodRange(of d: Date, billingDay: Int, _ cal: Calendar) -> (start: Date, end: Date) {
        let this = naturalMonth(of: d, cal)
        guard (2...31).contains(billingDay) else { return this }
        let anchorThis = anchor(monthStart: this.start, day: billingDay, cal)
        if d >= anchorThis {
            let next = naturalMonth(of: this.end, cal)
            return (anchorThis, anchor(monthStart: next.start, day: billingDay, cal))
        }
        let previous = naturalMonth(of: this.start.addingTimeInterval(-1), cal)
        return (anchor(monthStart: previous.start, day: billingDay, cal), anchorThis)
    }

    private static func naturalMonth(of d: Date, _ cal: Calendar) -> (start: Date, end: Date) {
        if let i = cal.dateInterval(of: .month, for: d) { return (i.start, i.end) }
        let start = cal.date(from: cal.dateComponents([.year, .month], from: d)) ?? d
        return (start, cal.date(byAdding: .month, value: 1, to: start) ?? start)
    }

    private static func anchor(monthStart: Date, day: Int, _ cal: Calendar) -> Date {
        let length = cal.range(of: .day, in: .month, for: monthStart)?.count ?? 28
        let effective = max(1, min(day, length))
        guard let shifted = cal.date(byAdding: .day, value: effective - 1, to: monthStart) else { return monthStart }
        return cal.startOfDay(for: shifted)
    }
}

// MARK: - 时间线

enum StreetWidgetTimeline {

    /// entries 的时刻：现在 + 之后最近的一次 22:00（isCloseTime 翻成亮）、00:00（日历日翻页：今天归零、closed 归 false、
    /// 收摊钮灭）。只在这两个时刻翻页（F1-4）。时间线策略 `.atEnd`。
    static func entryDates(now: Date, calendar cal: Calendar) -> [Date] {
        var out = [now]
        for hour in [StreetWidgetClock.closeHour, 0] {
            if let next = cal.nextDate(after: now, matching: DateComponents(hour: hour, minute: 0, second: 0),
                                       matchingPolicy: .nextTime) {
                out.append(next)
            }
        }
        var seen = Set<Date>()
        return out.sorted().filter { seen.insert($0).inserted }
    }

    /// 把快照推到 `date` 那一刻（见文件头）。`date` 早于快照那一天就原样返回（时钟回拨）。
    static func project(_ snap: StreetWidgetSnapshot, to date: Date, calendar cal: Calendar) -> StreetWidgetSnapshot {
        var s = snap
        s.isCloseTime = StreetWidgetClock.isCloseTime(date, cal)

        // ① 日历日：今天的金额 / 张数 / 章 / 收摊了没 / 小票 / 店灯。
        let day = StreetWidgetClock.dayKey(date, cal)
        guard day > snap.today.dayKey else { return s }
        s.today.closed = false
        s.today.total = 0
        s.today.count = 0
        s.today.stamps = 0
        s.today.dayKey = day
        s.today.dayLabel = StreetWidgetClock.dayLabel(date, cal)
        s.receipts = []
        s.shops = s.shops.map { var m = $0; m.lit = false; return m }
        s.frequentShops = s.frequentShops.map { var m = $0; m.lit = false; return m }

        // ② 账期：第几天、换没换期。
        let billingDay = snap.month.billingDay
        let now = StreetWidgetClock.period(containing: date, billingDay: billingDay, cal)
        s.today.dayIndex = now.dayIndex
        let snapDay = StreetWidgetClock.date(fromDayKey: snap.today.dayKey, cal) ?? snap.generatedAt
        let then = StreetWidgetClock.period(containing: snapDay, billingDay: billingDay, cal)
        if now.start != then.start {
            // 新的一期：App 还没开过，只知道「从零开始」。额度还剩 = 额度本身（旧的 left + 旧的合计）。
            s.month.total = 0
            s.month.deltaVsLast = nil
            s.power = nil
            s.bank.income = 0
            s.bank.incomeSources = []
            let reset: (StreetWidgetSnapshot.ShopMini) -> StreetWidgetSnapshot.ShopMini = { m in
                var r = m
                r.left = m.left.map { $0 + m.monthTotal }
                r.monthTotal = 0
                r.visits = 0
                r.dim = true
                return r
            }
            s.shops = s.shops.map(reset)
            s.frequentShops = s.frequentShops.map(reset)
        } else if var p = s.power {
            // 同一期：电力按 E7 `KeeperFacts.power` 的公式重算（每天还能 = 剩 ÷ 今天之后的天数）。
            p.daysLeft = now.daysLeftAfterToday
            p.perDay = p.left > 0 ? p.left / Double(max(p.daysLeft, 1)) : 0
            p.state = powerState(left: p.left, of: p.of, daysLeft: p.daysLeft, days: now.days)
            s.power = p
        }
        return s
    }

    /// = `KeeperFacts.power` 的节奏判据：用完 → out；剩下的比例 < 剩下天数的比例 → low；否则 normal。
    static func powerState(left: Double, of amount: Double, daysLeft: Int, days: Int) -> String {
        if left <= 0 { return "out" }
        guard amount > 0 else { return "normal" }
        if left / amount < Double(daysLeft) / Double(max(days, 1)) { return "low" }
        return "normal"
    }

    /// 「记一笔」那两家：快照给的 `frequentShops`（E7：本期次数最多的两家，次数相同按街上的顺序）；
    /// 不够两家就按同一规则从街上补（老快照 / 一家都没有时）。
    static func frequentTwo(_ s: StreetWidgetSnapshot) -> [StreetWidgetSnapshot.ShopMini] {
        var out = Array(s.frequentShops.prefix(2))
        guard out.count < 2 else { return out }
        let ranked = s.shops.enumerated()
            .sorted { $0.element.visits != $1.element.visits ? $0.element.visits > $1.element.visits : $0.offset < $1.offset }
            .map(\.element)
        for shop in ranked where out.count < 2 && !out.contains(where: { $0.id == shop.id }) { out.append(shop) }
        return out
    }
}

// MARK: - 深链（契约 §3：paylog://…；URL scheme `paylog` 见 CLAUDE.md 名字纪律，⛔ 不改）

enum StreetWidgetLinks {
    static let street = URL(string: "paylog://street")!
    static let board = URL(string: "paylog://board")!
    /// 账本（R1：本月已花小号、锁屏长条整块 → 账本；壳 `STDeepLink` 已认 `ledger` → `.channel(.ledger)`）。
    static let ledger = URL(string: "paylog://ledger")!
    /// 深链 `close`：fix10 起只回街区根页、⛔ 不收（小组件的收摊钮改走 `CloseTodayFromWidgetIntent`，不再用这条）。
    static let close = URL(string: "paylog://close")!
    /// 掌柜开麦：`keeper?say=`（契约）+ `mic=1`（简报：开麦，总控接）。
    static let keeperMic = URL(string: "paylog://keeper?say=&mic=1")!

    static func shop(_ id: UUID) -> URL { URL(string: "paylog://shop/\(id.uuidString)")! }
    static func pay(_ id: UUID) -> URL { URL(string: "paylog://pay/\(id.uuidString)")! }
    static func receipt(_ id: UUID) -> URL { URL(string: "paylog://receipt/\(id.uuidString)")! }

    /// 钱庄三个柜台（= 契约 `BankCounter` 的 rawValue：ious income vault）。
    enum Counter: String { case ious, income, vault }
    static func bank(_ c: Counter) -> URL { URL(string: "paylog://bank/\(c.rawValue)")! }
}

// MARK: - kind（系统按它认主屏 / 锁屏上已经放着的那一张）

/// 六个小组件的 kind（小组件 target 的 `StreetWidgets.swift` 用它们；放在这里是为了 App 的单测也看得见）。
/// ⚠️ 已经放在主屏 / 锁屏上的小组件，系统按 kind 认：kind 一换、或者新 kind 不支持它那个大小，老用户那张就变「不可用」。
/// K3（用户 2026-11-09 拍板）：1.0 那张「Spent this month」的 kind 给**本月已花**（1.0 那张本来就是这个意思），
/// 街区（今天 / 街 / 街 + 小票）改用 v7 的新 kind。R1 的 `paylog.v7.month` 没发过版，不用兼容。
enum StreetWidgetKinds {
    /// 本月已花：1.0「Spent this month」的 kind（= 1.0 `WidgetSnapshotStore.widgetKind`；家族见 `StreetWidgetFamilies.month`）。
    static let month = "personal.finance.monthSpend"
    /// 街区：小 = 今天、中 = 街、大 = 街 + 小票（K3 之前它占着上面那个 1.0 kind）。
    static let street = "paylog.v7.street"
    static let say = "paylog.v7.say"
    static let bank = "paylog.v7.bank"
    static let lockToday = "paylog.v7.lock.today"
    static let lockStamps = "paylog.v7.lock.stamps"
    /// bundle 里的顺序（PayLogWidgetBundle）。
    static let all = [street, say, bank, month, lockToday, lockStamps]
}
