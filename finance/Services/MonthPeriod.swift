// 文件名: MonthPeriod.swift
//
// 「一个月」从哪天开始 —— 全 App **唯一**的月周期口径来源（B10）。
//
// **纯 Foundation**：零 SwiftUI、零 SwiftData（对齐 BudgetStore / CurrencyConversion /
// SaveInsight 的可单测约定）。存储模式照 `HomeCurrency`：`storageKey` + `current`，
// 值是一个 Int，别处不许再存第二份。
//
// 两档，用户随时可切、**零数据变更**：
// · **自然月**（默认，`natural == 1`）：区间与标签**逐字节**沿用现行实现 ——
//   `naturalRange` 就是原来 `TransactionManager.monthRange` 的算法本体
//   （那个方法现在委托到这里，注释与全部自然月调用点一个字没动）。
// · **每月 N 日开始**（`N ∈ 2...31`）：区间是 `[本期 N 日 00:00, 下期 N 日 00:00)`。
//   ⭐ v7（2026-11-09，E1）：上界从 28 放到 31 —— v7 的结账日（`StreetSettings.billingDay`，
//   UI-SPEC §3.15 / 62 屏）给 1–31 和「月底」，而它和这里**共用同一格存储**，掌柜问账走这里的
//   `range`、街上走 `PeriodEngine.range`，两边必须是同一个区间。
//   原来卡在 28 的理由（29/30/31 在短月不存在，落到「本月没有这一天」时要么掉级要么外溢）
//   今天由**钳位**解决：本月没有第 N 天就取本月最后一天（`anchor(inMonthStartingAt:day:calendar:)`），
//   与 `RecurringTemplate.anchorDay`（31 = 每月最后一天）同一条口径 ⇒ 31 就是「月底」。
//   钳位后最短的一期仍是 28 天（例：31 号档的 1/31 → 2/28），`previousStart` 那句「减 1 秒必落在上一期」照旧成立。
//
// ⛔ **自定义档不许输出「8月」这种标签**：一个横跨 7/28–8/27 的区间叫「8月」是假话。
//   自定义档的标签一律是**日期区间**，本机实测各语言输出见 `label(of:lang:)` 的注释。
//
// 标签有**两档写法、一套口径**（2026-08-14 §7-14 修复引入）：
// · `label` —— 完整档，给标题菜单 / 明细 sheet / 钻取页 / Widget 用；年份按
//   「这一期整段在不在今年」决定印不印（菜单 12 行的年份歧义就是这么修的，§7-20-③）。
// · `navigationLabel` —— 导航栏档，**全 App 唯一一个宽度有硬预算的文字槽**
//   （撤 ‹ › 前预算 ≈ 屏宽 − 283pt，撤后 ≈ 屏宽 − 171pt；超了 iOS 26 就把
//   「＋ 记一笔」收进一颗点不开的 `⋯`）。⚠️ 那组数是**账单页那条栏**的；2026-09-20 裁定 279 起
//   分析页标题（`AnalysisView.navigationMonthTitle`）也借这一档，但它右上是另一组钮
//   （‹ › 一组 + 日历一颗）、只走自然月档，⛔ 别把账单页的预算数搬过去。它比完整档省的是**写法**不是**口径**：
//   自然月档用缩写月名、自定义档端点用数字月且**仍然不印年份**（宽度实测，见函数注释）；
//   自定义档在这一档里仍然是两个真日期，不许退化成月名。
//   ⚠️ 2026-08-15 轮 18（§7-40）：自然月档**改成「不在今年才印年」**，与 `label` 同一个判据。
//
// 谁跟随、谁不跟随（B10 拍板，改之前先读）：
// · **跟随**：账单页月窗与标题、概览卡（已花/待付/迷你线/预算行/比上期）、
//   周期账页「待付」合计（与概览卡是同一个数，必须同窗）、Widget 快照。
// · **不跟随**：日历页（它画的就是自然月网格）、月/年回顾与提醒（`ReviewDigest` /
//   `ReviewReminders`，「7 月回顾」说的是七月）、周期账**到期**逻辑
//   （`advanceDueDate` / `dueTemplates` / `logDueTemplate`，那是真实扣款日）、
//   `SaveInsight`（「本月第 11 次」的月是自然月）、分析页（12 根月柱是自然月刻度）。
//   这些调用点的**月窗**继续走 `TransactionManager.monthRange`。
//   ⚠️ 「不跟随」说的是**口径**，不是「不许碰这个 enum」：分析页的导航栏标题
//     （`AnalysisView.navigationMonthTitle`，2026-09-20 裁定 279）借的是 `navigationLabel` 的**格式化**，
//     靠显式写死 `startDay: MonthPeriod.natural` 来不跟随 —— ⛔ 别把那一行当违规删掉。

import Foundation

enum MonthPeriod {

    /// UserDefaults / @AppStorage 共用键。**Int；1 = 自然月（默认），2...31 = 每月 N 日开始（短月钳到月底，31 = 月底）。**
    /// ⚠️ v7 的 `StreetSettings.billingDay` 读写的就是这一格（不另存一份）。
    /// 键只许有这一处定义（同 `BudgetStore.amountKey` / `HomeCurrency.storageKey` 的纪律）。
    static let storageKey = "monthPeriodStartDay"

    /// 自然月档的取值。`integer(forKey:)` 对不存在的键返回 0 —— 由 `current` 归一成它。
    static let natural = 1

    /// 自定义起始日的合法区间。**上界 31**（v7 起；29–31 在短月钳到月底），理由见文件头。
    static let customDays: ClosedRange<Int> = 2...31

    /// 「月底」那一档的取值（31：每个月都钳到最后一天）。
    static let monthEnd = 31

    /// 当前设置。任何非法值（0 / 越界 / 老版本写进来的脏值）一律读成自然月 ——
    /// 这个设置是纯派生口径，读不懂时退回默认档是零代价的。
    static var current: Int { current(.standard) }

    /// 带 defaults 注入的读口。**测试一律走它**（碑：新 UserDefaults 型 store 必须带
    /// `(defaults:)` 注入参数；同 `AppLockGrace.current(_:)`）。语义与上面逐字相同。
    static func current(_ defaults: UserDefaults = .standard) -> Int {
        let saved = defaults.integer(forKey: storageKey)
        return customDays.contains(saved) ? saved : natural
    }

    /// 写入。自然月 / 非法值一律移除键，回到「没设过」——
    /// 读出口和写入口必须是同一条约定，不然会出现「读是自然月、键还在」的半状态。
    static func set(_ day: Int, _ defaults: UserDefaults = .standard) {
        if customDays.contains(day) {
            defaults.set(day, forKey: storageKey)
        } else {
            defaults.removeObject(forKey: storageKey)
        }
    }

    static var isNatural: Bool { current == natural }

    // MARK: - 区间

    /// 某个**自然月**的 `[月初, 下月初)`。
    ///
    /// ⚠️ 这是原 `TransactionManager.monthRange` 的算法本体，**一个字符都没改**
    /// （那个方法现在只是一句委托，它上面那段「111,636 组合实测」的碑文仍然在原处）。
    /// 搬过来只为一件事：自然月档必须与自定义档共用同一份月边界算法，
    /// 否则「切一次设置再切回来」有可能不是原样。
    ///
    /// 主路径走 `Calendar.dateInterval(of:for:)`；手算那两行是兜底（`dateInterval`
    /// 返回 optional，而这是概览卡/分析页/周期账共用的地基，不能有「算不出来就崩」的路径）。
    static func naturalRange(of date: Date,
                             calendar: Calendar = .current) -> (start: Date, end: Date) {
        if let interval = calendar.dateInterval(of: .month, for: date) {
            return (interval.start, interval.end)
        }
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
        let end = calendar.date(byAdding: .month, value: 1, to: start) ?? start
        return (start, end)
    }

    /// 某个**自然年**的 `[1 月 1 日 00:00, 次年 1 月 1 日 00:00)`。
    ///
    /// ⚠️ 2026-08-18（R-D）：算法本体从 `ReviewView.yearBounds` **上提**到这里
    /// （一个字符没改），理由与 `naturalRange` 当年从 `TransactionManager.monthRange`
    /// 搬进来时逐字相同 —— 查动词的「今年 / 去年」与回顾页的年区间必须是同一份边界算法，
    /// 两处各算各的迟早在闰年/时区上分家。`ReviewView.yearBounds` 现在只剩一句委托。
    ///
    /// 主路径 `dateInterval`、手算兜底 —— 姿势照 `naturalRange`
    ///（那边有 111,636 组合的时区扫描论证，`dateInterval` 是唯一零翻车的算法）。
    static func yearRange(of date: Date,
                          calendar: Calendar = .current) -> (start: Date, end: Date) {
        if let interval = calendar.dateInterval(of: .year, for: date) {
            return (interval.start, interval.end)
        }
        let start = calendar.date(from: calendar.dateComponents([.year], from: date)) ?? date
        let end = calendar.date(byAdding: .year, value: 1, to: start) ?? start
        return (start, end)
    }

    /// 某个**自然日**的 `[当天第一时刻, 次日第一时刻)`。
    ///
    /// ⚠️ 走 `dateInterval(of: .day,)` 而不是 `startOfDay` + 加 86400 秒：夏令时切换那天
    /// 只有 23 或 25 小时，加固定秒数会把上界推进前一天/后一天里去。姿势照 `naturalRange`
    ///（主路径 `dateInterval`、手算兜底）—— ⛔ 本仓所有日期边界只许有这一套算法。
    static func dayRange(of date: Date,
                         calendar: Calendar = .current) -> (start: Date, end: Date) {
        if let interval = calendar.dateInterval(of: .day, for: date) {
            return (interval.start, interval.end)
        }
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return (start, end)
    }

    /// 某个**自然周**的 `[本周第一天第一时刻, 下周第一天第一时刻)`。
    ///
    /// ⭐⭐ **周从星期几开始跟随 `calendar.firstWeekday`（= 系统地区），⛔ 不钉 ISO-8601 周一。**
    /// 三条理由（2026-08-19 W3 裁定）：
    ///  ① 用户嘴里的「这周」就是他手机日历上那一行。**本机实测**（macOS 26.5，
    ///     `Calendar(identifier:.gregorian)` + `locale`）：en_GB / de_DE / fr_FR / es_ES 的
    ///     `firstWeekday == 2`（周一），en_US / zh_CN / pt_PT 是 `1`（周日）。钉死周一
    ///     会让中区 / 美区 / 葡区用户问「这周花了多少」拿到一个跟他眼里的这周差一天的数，
    ///     而**屏幕上没有任何东西能提示他差在哪**（宪章⑨：同一数据两处显示必须同口径）。
    ///  ② 本仓所有日期边界都走 `Calendar.dateInterval`（`naturalRange` 那段 111,636 组合
    ///     实测的结论），另造一套 ISO 周算术等于开第二份边界口径 —— 那正是 `monthRange`
    ///     当年扫出 3 处月重叠的病因。
    ///  ③ 结果卡上印的是**真实起止日期**（`SmartSettingsView.periodText` 走
    ///     `.interval.month().day()`），周从哪天起在屏幕上看得见 —— 口径不靠一行说明、靠两个日期。
    ///
    /// ⭐ **本机实测**（2026-08-19，12 个时区 × `firstWeekday ∈ {1,2}` × 2024–2026 每 6 小时
    /// × 日/周/季三个单位 = **315,648 组合**）：`dateInterval` **零 nil、区间恒含自身、
    /// 相邻两段严丝合缝（`previous.end == current.start`）0 例外**。所以主路径放心走它。
    static func weekRange(of date: Date,
                          calendar: Calendar = .current) -> (start: Date, end: Date) {
        if let interval = calendar.dateInterval(of: .weekOfYear, for: date) {
            return (interval.start, interval.end)
        }
        // 兜底：从当天往回退到 `firstWeekday` 那一天（最多 6 步）。
        var cursor = calendar.startOfDay(for: date)
        for _ in 0..<7 {
            if calendar.component(.weekday, from: cursor) == calendar.firstWeekday { break }
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor)
                .map { calendar.startOfDay(for: $0) } ?? cursor
        }
        let end = calendar.date(byAdding: .day, value: 7, to: cursor)
            .map { calendar.startOfDay(for: $0) } ?? cursor
        return (cursor, end)
    }

    /// 某个**自然季度**的 `[季初, 下季初)`（1–3 / 4–6 / 7–9 / 10–12 月）。
    ///
    /// ⚠️ **是自然季度，不是财年季度**：本仓没有财年设置，而 `MonthPeriod` 那个自定义起始日
    /// 说的是「发薪日」不是「财年起点」—— 拿它去推季度会造出一个用户从没设过的口径。
    /// ⭐ 本机实测（同 `weekRange` 那 315,648 组合）：`dateInterval(of: .quarter)` 零 nil、
    /// 区间恒含自身、相邻严丝合缝，且抽查六个月份的边界都落在 1/1 · 4/1 · 7/1 · 10/1。
    /// ⚠️ 兜底那一支才是月步进（月的加减一律走 `naturalRange`，理由见 `range(of:)` 那段碑）。
    static func quarterRange(of date: Date,
                             calendar: Calendar = .current) -> (start: Date, end: Date) {
        if let interval = calendar.dateInterval(of: .quarter, for: date) {
            return (interval.start, interval.end)
        }
        let year = yearRange(of: date, calendar: calendar)
        let month = naturalRange(of: date, calendar: calendar)
        var monthsIn = 0
        var cursor = year.start
        while cursor < month.start, monthsIn < 24 {
            cursor = naturalRange(of: cursor, calendar: calendar).end
            monthsIn += 1
        }
        var start = year.start
        for _ in 0..<((monthsIn / 3) * 3) { start = naturalRange(of: start, calendar: calendar).end }
        var end = start
        for _ in 0..<3 { end = naturalRange(of: end, calendar: calendar).end }
        return (start, end)
    }

    /// `date` 所在**周期**的 `[start, end)`。
    ///
    /// 自然月档直接返回 `naturalRange`（逐字节相同）。自定义档的算法：
    /// 取 `date` 自然月里的第 N 天当锚点，`date` 在锚点之后就是本期开头，
    /// 否则本期开头在上一个自然月的第 N 天。
    ///
    /// ⚠️ **月的加减一律走 `naturalRange`，不用 `date(byAdding: .month)`**：
    /// 后者会把「01:00 的月初」（月初 00:00 不存在的时区）原样搬到下个月，
    /// 于是相邻两期差一小时 —— 那正是 `monthRange` 当年扫出 3 处月重叠的同一个坑。
    /// ⚠️ 第 N 天用 `startOfDay(月初 + (N-1) 天)` 取，不用 `DateComponents(day: N)` 反解：
    /// 前者对任何历法都成立，也自动处理夏令时缺口日（那一天的第一时刻是 01:00，`startOfDay` 给的就是它）。
    /// ⚠️ v7 起 N 可以到 31：本月没有第 N 天时先钳到本月的天数（见 `anchor`），所以「月初 + (N-1) 天」
    /// 永远落在本月里 —— 相邻两期的边界都由同一个 `anchor` 算出，区间照旧首尾相接、不重不漏。
    static func range(of date: Date,
                      calendar: Calendar = .current,
                      startDay: Int = MonthPeriod.current) -> (start: Date, end: Date) {
        let thisMonth = naturalRange(of: date, calendar: calendar)
        guard customDays.contains(startDay) else { return thisMonth }

        let anchorThis = anchor(inMonthStartingAt: thisMonth.start, day: startDay, calendar: calendar)
        if date >= anchorThis {
            let nextMonth = naturalRange(of: thisMonth.end, calendar: calendar)
            return (anchorThis,
                    anchor(inMonthStartingAt: nextMonth.start, day: startDay, calendar: calendar))
        }
        // `thisMonth.start - 1 秒` 必然落在上一个自然月里（无论月长、无论夏令时）。
        let previousMonth = naturalRange(of: thisMonth.start.addingTimeInterval(-1), calendar: calendar)
        return (anchor(inMonthStartingAt: previousMonth.start, day: startDay, calendar: calendar),
                anchorThis)
    }

    /// 某个自然月里第 `day` 天的第一时刻；本月没有这一天（29–31 遇上短月）就取本月最后一天。
    ///
    /// ⚠️ 钳位是 v7 加的（文件头）：不钳的话「11 月 + 30 天」会外溢成 12 月 1 日，
    /// 31 号档在 11 月的那一期就会和 12 月那一期重叠。天数取自 `calendar.range(of: .day, in: .month)`，
    /// 拿不到时退回「下月初 − 月初」的天数差（同 `naturalRange` 的兜底姿势）。
    private static func anchor(inMonthStartingAt monthStart: Date,
                               day: Int,
                               calendar: Calendar) -> Date {
        let length = calendar.range(of: .day, in: .month, for: monthStart)?.count
            ?? calendar.dateComponents([.day], from: monthStart,
                                       to: naturalRange(of: monthStart, calendar: calendar).end).day
            ?? 28
        let effective = max(1, min(day, length))
        guard let shifted = calendar.date(byAdding: .day, value: effective - 1, to: monthStart)
        else { return monthStart }
        return calendar.startOfDay(for: shifted)
    }

    /// `date` 所在周期的开头。
    static func start(of date: Date,
                      calendar: Calendar = .current,
                      startDay: Int = MonthPeriod.current) -> Date {
        range(of: date, calendar: calendar, startDay: startDay).start
    }

    /// 下一个周期的开头。
    static func nextStart(after date: Date,
                          calendar: Calendar = .current,
                          startDay: Int = MonthPeriod.current) -> Date {
        range(of: date, calendar: calendar, startDay: startDay).end
    }

    /// 上一个周期的开头。区间下界减 1 秒必然落在上一期内（周期最短 28 天）。
    static func previousStart(before date: Date,
                              calendar: Calendar = .current,
                              startDay: Int = MonthPeriod.current) -> Date {
        let current = range(of: date, calendar: calendar, startDay: startDay)
        return range(of: current.start.addingTimeInterval(-1),
                     calendar: calendar, startDay: startDay).start
    }

    /// 从 `date` 所在周期起数 `periods` 个周期（负数往前）的开头。
    /// 只有账单页标题菜单走它（那 12 个周期与「更早」子菜单，`TransactionListView` 里三处调用）
    /// —— 要往回数周期的新调用点也走它，别在调用点自己 `byAdding: .month`。
    /// ⚠️ 账单页自己的 `‹ ›` 已于 2026-08-15 轮 17 撤掉（§7-14 残留，见 `docs/entry-map.md` §14）。
    static func start(of date: Date,
                      offsetBy periods: Int,
                      calendar: Calendar = .current,
                      startDay: Int = MonthPeriod.current) -> Date {
        var cursor = start(of: date, calendar: calendar, startDay: startDay)
        guard periods != 0 else { return cursor }
        for _ in 0..<abs(periods) {
            cursor = periods > 0
                ? nextStart(after: cursor, calendar: calendar, startDay: startDay)
                : previousStart(before: cursor, calendar: calendar, startDay: startDay)
        }
        return cursor
    }

    // MARK: - 标签

    /// 这一期是不是**整段**落在 `now` 那一年里。
    ///
    /// 年份只在**需要**的时候印，而「需要」的判据只有这一条，标题与标题菜单共用它 ——
    /// 于是菜单那 12 行的年份不再自相矛盾。旧行为是把「印不印年」全权交给
    /// `Date.IntervalFormatStyle`：它只在**一行自己跨年**时补年份，于是同一列里
    /// 「2025年12月28日 – 2026年1月27日」带年、比它更早的「11月28日至12月27日」
    /// （其实也是 2025 年）反而不带，读下来分不清哪行是哪年（§7-20-③）。
    ///
    /// ⚠️ 上界取 `end - 1 秒`：`end` 是**下一期的开头**，12 月 28 日起的那一期
    /// 拿 `end` 去判会把 1 月 28 日算进来，于是「跨不跨年」在 11 月那期就提前为真。
    private static func isEntirelyWithinYear(of now: Date,
                                             _ period: (start: Date, end: Date),
                                             calendar: Calendar) -> Bool {
        let year = calendar.component(.year, from: now)
        return calendar.component(.year, from: period.start) == year
            && calendar.component(.year, from: period.end.addingTimeInterval(-1)) == year
    }

    /// 周期的**完整**标签（标题菜单的 12 行、明细 sheet 标题、钻取页副标题、Widget 顶行）。
    ///
    /// · 自然月档：缩写月名 `「8月」/「Aug」/「ago.」`，**不在今年才补年份**
    ///   （`「2025年10月」/「Oct 2025」`）。⚠️ 2026-08-14 从 `.month(.wide)` 改成
    ///   `.month(.abbreviated)`：`.wide` 在 es/pt 下是「agosto de 2026」= 125.3pt，
    ///   而 iOS 26 给账单页导航标题的预算只有约 119pt（402pt 机、当时栏上五控件），
    ///   超了就把栏上的按钮收进一颗**点不开**的 `⋯`（§7-14，P1）。
    /// · 自定义档：日期区间，走系统 `Date.IntervalFormatStyle`。**不自己拼 `"–"`** ——
    ///   分隔符与语序是地区惯例（宪章②）。本机实测（2026-08-14，iOS 26.5）：
    ///     zh-Hans 「7月28日至8月27日」 · en_GB 「28 Jul – 27 Aug」 · fr 「28 juil. – 27 août」
    ///     de 「28. Juli – 27. Aug.」 · es 「28 jul – 27 ago」 · pt 「28 de jul. – 27 de ago.」
    ///   要年份时交给它自己排（同年一次「28 nov – 27 dic 2025」/跨年两次
    ///   「28 dic 2025 – 27 ene 2026」），不手写「跨年才带年」的分支。
    ///
    /// ⛔ **自定义档永远是日期区间**：一段 7/28–8/27 的区间叫「8月」是假话（B10 / 宪章⑨）。
    /// 放不下是显示约束，见 `navigationLabel`——那里换的是**写法**，不是**口径**。
    ///
    /// ⚠️ 上界用 `end - 1 秒`（周期最后一天的最后一刻）而不是 `end`：
    /// `end` 是**下一期的开头**，直接拿去格式化会写成「7月28日至8月28日」——多一天。
    static func label(of date: Date,
                      lang: String = AppLanguage.current,
                      calendar: Calendar = .current,
                      startDay: Int = MonthPeriod.current,
                      now: Date = Date()) -> String {
        let period = range(of: date, calendar: calendar, startDay: startDay)
        let thisYear = isEntirelyWithinYear(of: now, period, calendar: calendar)
        guard customDays.contains(startDay) else {
            let style: Date.FormatStyle = thisYear
                ? .dateTime.month(.abbreviated)
                : .dateTime.year().month(.abbreviated)
            return period.start.formatted(styled(style, appLocale(lang), calendar))
        }
        return intervalText(period, lang: lang, calendar: calendar, withYear: !thisYear)
    }

    /// **导航栏专用**的周期标签 —— 全 App 唯一一个「宽度有硬预算」的文字槽。
    ///
    /// 预算是实测出来的，不是估的（2026-08-14，iOS 26.5，账本非空所以工具栏上有
    /// 系统那颗 Search）：**标题一超预算，iOS 26 就把栏上的按钮收进一颗
    /// `OverflowBarButtonItem`**，而那颗 `⋯` 按下去什么都不弹（§7-14）。
    ///   · 402pt 机（iPhone 17）：118.7pt 五控件全在栏上，125.3pt 就溢出；
    ///   · 375pt 机（iPhone SE 3）：92.0pt 在栏上，93.5pt 就溢出。
    ///   → 预算 ≈ 屏宽 − 283pt，**与语言无关、与月周期档无关**，只看标题实测宽度。
    ///   ⚠️ 判据里还藏着一颗系统按钮：账本非空时 `.searchToolbarBehavior(.minimize)`
    ///   会在栏上多放一颗 Search —— **空账本上这条 bug 复现不出来**（工具栏少一颗，
    ///   预算多 56pt）。每颗按钮值 56pt，这也是「少一颗按钮」为什么是最后一根杠杆。
    ///
    /// ⭐ **2026-08-15 轮 17：那根杠杆已经拉了** —— 账单页的 ‹ › 两颗撤掉（§7-14 残留裁定），
    /// 栏上只剩 ＋ 与系统 Search，预算 +112pt。375pt 机**六语 × 两档 × 12 期 = 144 格
    /// 逐格实跑全绿**（非空账本、`plus` 在栏且 hittable、`OverflowBarButtonItem` 不存在），
    /// 402pt 抽查 24 格同样全绿。实测最宽标题：de 自定义档「28.11.–27.12.」**101.5pt**
    /// （375pt 机）/ 102.0pt（402pt 机），远在新预算之内。
    /// ⛔ **别据此认为预算没了**：它只是宽了一档。往这一栏加任何一颗按钮 = 回到 56pt 一档的老账，
    ///    加之前先把那张 144 格矩阵重跑一遍（⚠️ 必须用**非空账本**，否则整张矩阵假绿）。
    ///
    /// 所以这一档比 `label` 再省两样，且**只省写法、不省口径**：
    /// · **自然月档：不在今年才印年份**（2026-08-15 轮 18 改，修 §7-40）。
    ///   ⚠️ 这一条**推翻了本档原来那句「永不印年份」**。原因不是想法变了，是**预算变了**：
    ///   撤掉 ‹ › 之后 375pt 机的预算从 92pt 涨到约 204pt，而带年的缩写月名六语最宽只有
    ///   **105.2pt**（pt「mar. de 2024」；zh「2024年10月」99.6pt / de「Sept. 2024」88.5pt）——
    ///   当年那句「pt 的『ago. de 2026』105pt 装不下」是**对旧预算**说的，今天它装得下。
    ///   不印年的代价是实的：从标题菜单的「更早」跳到 2024 年 3 月，标题印「3月」，
    ///   **与今年三月逐字节相同**，屏幕上没有任何东西能区分它们（§7-40）。
    ///   ⛔ 判据必须与 `label` 共用 `isEntirelyWithinYear`，别在这里另写一个
    ///   「这一行跨不跨年」——那正是 §7-20-③ 修掉的那个判据。
    /// · **自定义档仍然不印年份**（⚠️ 刻意不对称，理由是量出来的）：数字端点两端各补一个
    ///   四位年之后六语实测 **185.3–190.6pt**（zh「2024/10/28–2024/11/27」190.6pt），
    ///   对 375pt 机约 204pt 的预算只剩 13pt 余量，而那个预算本身是**推导值**
    ///   （屏宽 − 3×56 − 3）不是实测值；系统 `IntervalFormatStyle` 带年那一档更是
    ///   208.5–314.7pt（pt「28 de dez. de 2023 – 27 de jan. de 2024」）当场出局。
    ///   ⛔ 别为了对称把它一起补上 —— 换来的是「＋ 记一笔」再次被收进点不开的 `⋯`（P1）
    ///   去修一条 P3 歧义。这一档的年份仍然交给标题菜单（`label` 那一档带得起）。
    ///   量具与逐格数据见本批记录（SF Pro 17pt semibold，8 个 XCUITest 锚点总误差 1.0pt）。
    /// · 自定义档的两个端点用**数字月**（`.month(.defaultDigits)`）而不是缩写月名：
    ///   缩写月名区间最窄的一格（es「28 ago – 27 sept」）也要 128pt，六语全部超 402pt 的预算。
    ///
    /// 实测结果（六语 × 两档 × **往回走 12 期** = 144 格，AX frame 逐格量）：
    /// · **402pt 机：144/144 全在栏上**，最宽 101.7pt（de「28.11.–27.12.」）。
    /// · 375pt 机：验收矩阵（当期那 12 格）全在栏上，最宽 86.5pt；往回走满 12 期时
    ///   **仍有 14 格溢出** —— 两个端点月号都是两位数的那几期（zh/en/fr/es/pt 各 2 期，
    ///   95.5~96.5pt；de 因为多两个点是 4 期，93.5~101.5pt）。
    ///   ⛔ 这 14 格**不是再改格式化能修的**：预算 92pt，而「两个真日期」最省的写法
    ///   已经在这里了；再缩只剩「把区间说成一个日期」，那会破 B10。
    ///   下一根杠杆是**少一颗工具栏按钮**（值 56pt，§7-14 的裁定②），那是产品决定。
    ///
    /// ⚠️ 这里**是**手拼的 `–`，和 `label` 那条「不自己拼」的纪律相反，理由记在这里：
    /// 系统 `IntervalFormatStyle` 有两件事这一档要不起 —— ① 它在两端之间放的是
    /// 细空格 + `–` + 细空格（多 ~2pt），② **跨年时它强行补两个年份**
    /// （「2025/12/28 – 2026/1/27」= 181pt），于是 12 月那一期每年必然溢出一次。
    /// 已逐条核实过（`.interval.month(.defaultDigits).day()` 的六语输出）：**数字端点这一档**
    /// 的区间分隔符六种语言**都**是 `–`（U+2013），中文也是「7/28 – 8/27」而不是「至」——
    /// 「至」只出现在**缩写月名**那一档（「7月28日至8月27日」），那是 `label` 的事。
    /// 语序与 `/`·`.` 分隔符仍然由 `.day().month(.defaultDigits)` 按地区给：
    /// zh/en_US「8/28」· en_GB/fr/pt「28/08」· es「28/8」· de「28.8.」——手拼的只有中间那一个字符。
    ///
    /// ⚠️ 端点还要再去一次**补零**（见 `withoutZeroPadding`）：fr/pt 的地区式样是
    /// `dd/MM`，「28/07–27/08」= 103.0pt，恰好卡在 375pt 机的预算之上。
    static func navigationLabel(of date: Date,
                                lang: String = AppLanguage.current,
                                calendar: Calendar = .current,
                                startDay: Int = MonthPeriod.current,
                                now: Date = Date()) -> String {
        let period = range(of: date, calendar: calendar, startDay: startDay)
        let locale = appLocale(lang)
        guard customDays.contains(startDay) else {
            let style: Date.FormatStyle = isEntirelyWithinYear(of: now, period, calendar: calendar)
                ? .dateTime.month(.abbreviated)
                : .dateTime.year().month(.abbreviated)
            return period.start.formatted(styled(style, locale, calendar))
        }
        let endpoint = styled(.dateTime.day().month(.defaultDigits), locale, calendar)
        let last = period.end.addingTimeInterval(-1)
        return withoutZeroPadding(period.start.formatted(endpoint), period.start, calendar)
            + "\u{2013}"
            + withoutZeroPadding(last.formatted(endpoint), last, calendar)
    }

    /// 把数字日期里的**补零**去掉：「28/07」→「28/7」、「02.03.」→「2.3.」。
    ///
    /// 为什么需要这一步（实测，2026-08-14，iPhone SE 3 / 375pt / iOS 26.5）：
    /// fr / pt / en_GB 的「日/月」地区式样是补零的 `dd/MM`（zh、es、de 本来就不补），
    /// 成品「28/07–27/08」= **103.0pt**，
    /// 而 375pt 机的标题预算只有 92~96pt —— **就差这两个零**，「＋ 记一笔」又被收进 `⋯`。
    /// 去零之后是「28/7–27/8」= 82.0pt，六语 × 两档 × 402/375 两种屏宽全部在栏上。
    ///
    /// ⚠️ 换掉的是**同一个数**，不是同一个格式：分隔符（`/` 还是 `.`）与语序
    /// （zh/en_US 是「月/日」，fr/de/pt/es/en_GB 是「日/月」）仍然全部由地区给。
    /// 实现刻意**不用通用正则**，只拿这一天真实的日号/月号做定点替换 ——
    /// 少于 10 的那个数才可能被补零，替换的目标串是「0X」而 X 就是它自己。
    /// 遇到非 ASCII 数字的地区（阿拉伯-印度数字等）`range(of:)` 直接不命中，原样返回。
    /// ⛔ 只给 `navigationLabel` 用：完整档没有宽度预算，那里一个字符都不该动。
    private static func withoutZeroPadding(_ text: String,
                                           _ date: Date,
                                           _ calendar: Calendar) -> String {
        var out = text
        for value in [calendar.component(.day, from: date),
                      calendar.component(.month, from: date)] where value < 10 {
            guard let found = out.range(of: "0\(value)") else { continue }
            out.replaceSubrange(found, with: "\(value)")
        }
        return out
    }

    /// 周期的**短**标签（「比上期」那半句的邻居；Widget 顶行走的是 `label`）。
    ///
    /// · 自然月档：`「8月」/「Aug」` —— 与现行 `.dateTime.month(.abbreviated)` 逐字节相同。
    /// · 自定义档：与 `label` 相同的日期区间。⛔ 这里**不许**退化成月名去省地方：
    ///   短标签的位置窄不是把区间说成「8月」的理由（宪章⑨：数据不说谎），
    ///   放不下时由调用点截断/换行，那是显示约束，不是假话。
    static func shortLabel(of date: Date,
                           lang: String = AppLanguage.current,
                           calendar: Calendar = .current,
                           startDay: Int = MonthPeriod.current,
                           now: Date = Date()) -> String {
        let period = range(of: date, calendar: calendar, startDay: startDay)
        guard customDays.contains(startDay) else {
            return period.start.formatted(
                styled(.dateTime.month(.abbreviated), appLocale(lang), calendar))
        }
        return intervalText(period, lang: lang, calendar: calendar,
                            withYear: !isEntirelyWithinYear(of: now, period, calendar: calendar))
    }

    /// 「比 7月 +€120」里那半句参照物的名字。
    ///
    /// · 自然月档：上一个自然月的缩写月名（**一字不变**）。
    /// · 自定义档：`「上期」/「last period」` —— 自定义周期的上一期没有月名可叫，
    ///   而把整条区间塞进「比 7月28日至8月27日 +€120」会让那行小字比 hero 还长。
    ///   ⚠️ 中英两侧共用**同一个表达式**（`L()` 的实参对称，check-translations 第 6 条），
    ///   所以法语用户拿到的是 fr 译文，不是汉字。
    static func previousLabel(before date: Date,
                              lang: String = AppLanguage.current,
                              calendar: Calendar = .current,
                              startDay: Int = MonthPeriod.current) -> String {
        guard customDays.contains(startDay) else {
            let previous = previousStart(before: date, calendar: calendar, startDay: startDay)
            return previous.formatted(styled(.dateTime.month(.abbreviated), appLocale(lang), calendar))
        }
        return L("上期", "last period", lang)
    }

    /// 设置页那行的当前值 / 那颗 Picker 的选项名：「自然月」/「每月 28 日起」。
    ///
    /// ⚠️ 键刻意**不**复用已有的「每月 %@ 日」—— 那条是周期账的重复周期描述
    /// （「Mensuel le 28」= 每月 28 号扣一次），语义是「什么时候扣钱」而不是
    /// 「一个月从哪天算起」。共用一条 key 等于把两个功能的译文焊死在一起：
    /// 哪天有人为周期账重译它，这一行会跟着变，而且没有任何东西会报警。
    static func settingsValueText(_ startDay: Int, lang: String = AppLanguage.current) -> String {
        guard customDays.contains(startDay) else {
            return L("自然月", "Calendar month", lang)
        }
        // v7：31 是「月底」那一档（每个月都钳到最后一天），说成「每月 31 日起」在 30 天的月里是假话。
        if startDay == monthEnd {
            return L("每月最后一天起", "From the last day", lang)
        }
        return L("每月 \(startDay) 日起", "From day \(startDay)", lang)
    }

    /// `withYear` 只决定**要不要问系统要年份**；同年印一次、跨年印两次由系统自己排。
    private static func intervalText(_ period: (start: Date, end: Date),
                                     lang: String,
                                     calendar: Calendar,
                                     withYear: Bool) -> String {
        let locale = appLocale(lang)
        let lastMoment = period.end.addingTimeInterval(-1)
        guard period.start < lastMoment else {
            let single: Date.FormatStyle = withYear
                ? .dateTime.year().month().day()
                : .dateTime.month().day()
            return period.start.formatted(styled(single, locale, calendar))
        }
        let style: Date.IntervalFormatStyle = withYear
            ? .interval.year().month().day()
            : .interval.month().day()
        return (period.start..<lastMoment).formatted(styled(style, locale, calendar))
    }

    // MARK: - 排字用的日历与时区（§7-92）

    /// 给一份日期样式钉上 `locale`，**并按传入的 `calendar`（连同它的时区）排字**。
    ///
    /// ⚠️ 为什么要钉（§7-92）：周期的边界由 `range(of:calendar:startDay:)` 按传入的 `calendar`
    ///   算，而 `Date.FormatStyle` / `Date.IntervalFormatStyle` 默认按**宿主**的日历与时区排字。
    ///   两者一不同，一段从某地零点起的周期在另一个时区里会被印成前一天 / 后一天 ——
    ///   标签与它自己的区间对不上（单测在别的时区的宿主上因此转红过）。
    /// ⭐ 生产调用点传的都是 `.current`（或走默认实参），它的时区就是 `TimeZone.current` ——
    ///   设备上屏幕一个字不变；差别只出现在调用方显式传了别的 `calendar` 的时候。
    /// ⛔ 别改用 `.timeZone(...)` 修饰符：那一支是往**输出**里加一段时区名（「GMT+1」），
    ///   不是换排字用的时区。这里写的是样式的 `timeZone` / `calendar` 两个属性。
    private static func styled(_ base: Date.FormatStyle,
                               _ locale: Locale,
                               _ calendar: Calendar) -> Date.FormatStyle {
        var style = base.locale(locale)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return style
    }

    /// 同上，区间那一档（`intervalText`）。
    private static func styled(_ base: Date.IntervalFormatStyle,
                               _ locale: Locale,
                               _ calendar: Calendar) -> Date.IntervalFormatStyle {
        var style = base.locale(locale)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return style
    }
}
