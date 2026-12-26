//
//  MonthPeriodTests.swift
//  financeTests
//
//  钉住 B10「月周期」的口径（Services/MonthPeriod.swift）。
//
//  这个文件唯一的任务是让**自然月档与改动之前逐字节相同**这件事可被证伪，
//  以及让自定义档的区间在「二月 / 闰年 / 跨年 / 夏令时」这四个老坑上不出错。
//
//  为什么值得一个 fuzz 而不是几条手写用例：`MonthPeriod` 现在是 `monthRange` 的**上游**
//  （那个方法已经变成一句委托），全 App 每一个月窗都从它出。这一层只要偏一秒，
//  概览卡、账单页、Widget 三处的数字会同时错，而且错法是「少算/多算月末那一笔」——
//  肉眼看不出来。所以自然月档在这里与一份**独立写死的**参照实现对拍
//  （`calendar.dateInterval(of: .month, for:)`，不是去调被测代码自己），
//  时区名单刻意包含历史上真的翻过车的那两个（America/Asuncion 2017-10、Asia/Amman 2016-04，
//  见 DataLayerV2Tests 的 `monthRangeNeverOverlapsTheNextMonth`）。
//
//  ⚠️ 全部用例都**显式传 `startDay:`**，不读 UserDefaults —— 只有 `storageSemantics`
//  那一条动真存储，进出都恢复原值（同 BudgetStoreTests 的纪律）。
//

import Testing
import Foundation
@testable import finance

/// ⚠️ `.serialized` 是 2026-08-24（R-AI 批二）挂的，**与 §7-78 给 `SavingsGoalStoreTests`
/// 挂的是同一味药、同一批**：`storageSemantics` 是全 `financeTests/` 里**唯一**一条
/// 往 `UserDefaults.standard` 写 `monthPeriodStartDay` 的测试（2026-08-24 逐条 grep 过：
/// 别处那两处 `MonthPeriod.set(15, …)`（`CapabilityRegistryTests` / `AssistantActionLogTests`）
/// 传的都是注入档），而 Swift Testing 默认并行 ——
/// 它写下去的那一格在别的测试眼里就是「这台机器的设置」。
///
/// ⭐ **说清它买到了什么、没买到什么**（⛔ 别把它读成密封）：
/// · 买到：本 suite 内部不再有测试与那段写/删窗口重叠。
/// · **没买到**：`.serialized` 只序列化**本 suite 自己的**测试，挡不住别的 suite 与它并行。
///   跨 suite 那一半是靠**读者侧**解决的 —— 凡是会读到这个键的公开口都必须能注入
///   `startDay`（碑在 `TransactionManager.upcomingRecurringAmounts`），
///   `SpendingBasisInventoryTests` 那三条已于同一批钉死自然月。
/// ⚠️ 探针实测（真 `MonthPeriod.current(_:)` 归一 + 真 `range`）：`storageSemantics`
/// 对这个键动了**五处**（`removeObject` / `set(28)` / `set(2)` / 越界循环 / 裸写 31），
/// 只有 `MonthPeriod.set(2)` 那一处落在会把别人打红的档 —— `set(28)` 读回 28、
/// 越界循环那六个值与裸写的 31 归一后一律是自然月，而 `removeObject` 更是在整条测试期间
/// 把键**摘掉**（对留着旧偏好的脏机反而是保护）。⇒ 这条 flake 的窗口本来就窄，
/// ⛔ 别因为它窄就把这条测试改走注入 suite：**它的全部主题就是「默认 `.standard` 读写口径」**
///（文件头 :18-19 已经把它单列），改走注入等于删掉 `MonthPeriod.current` / `set(_:)`
/// 两个零参重载在全仓仅有的读者。
/// ⭐ v7（T，2026-11-09）：这一格现在也是 `StreetSettings.billingDay`（同一个键），V7 的引擎 / 屏幕套件都读它 ⇒
///    整个 suite 挂上 `.v7Serial`（进程级的门，`financeTests/V7/Support/V7SerialTrait.swift`），与 V7 套件互斥；
///    写 / 删窗口仍然只在 `storageSemantics` 里，结尾原样放回。
@Suite(.serialized, .v7Serial)
struct MonthPeriodTests {

    // MARK: - 夹具

    /// 覆盖面：目标市场四个 + 历史上把「手算月初」坑过的两个 + 南半球夏令时 + 半小时偏移。
    private static let zones = [
        "Europe/London", "Europe/Berlin", "Europe/Zurich", "Europe/Lisbon",
        "America/Asuncion",     // 2017-10-01 / 2023-10-01 当地零点被跳过
        "Asia/Amman",           // 2016-04-01 同款
        "Australia/Lord_Howe",  // 30 分钟制夏令时
        "Pacific/Chatham",      // +12:45 / +13:45
        "Asia/Kathmandu",       // +05:45，无夏令时但偏移不是整点
        "America/Santiago",     // 南半球，9 月切换
    ]

    /// v7（E1，`MonthPeriod.customDays` 放到 2…31）：本月没有第 N 天就钳到本月最后一天（31 = 月底）
    /// ⇒ 一期的起点是「设置的日子」与「那个月的天数」取小。2…28 档钳不到，等于设置的日子本身。
    private func clampedDay(_ startDay: Int, inMonthOf date: Date, _ cal: Calendar) -> Int {
        min(startDay, cal.range(of: .day, in: .month, for: date)?.count ?? 31)
    }

    private func calendar(_ id: String) throws -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: id))
        return cal
    }

    /// **独立**的自然月参照实现。刻意不调 `MonthPeriod` / `TransactionManager` ——
    /// 拿被测代码当参照的对拍什么都证明不了。
    private func referenceMonth(_ date: Date, _ cal: Calendar) throws -> (start: Date, end: Date) {
        let interval = try #require(cal.dateInterval(of: .month, for: date))
        return (interval.start, interval.end)
    }

    /// 期望值那一侧的排字：locale + **这台 `cal` 的日历与时区**（§7-92）。
    /// ⚠️ 右侧要是还写成 `date.formatted(style.locale(…))`，它按的是**宿主**时区 ——
    ///    被测代码按 `cal` 排字之后，宿主一不在 `cal` 那个时区，错一天的就成了右侧。
    /// ⛔ 参照与被测各写各的（被测那一份是 `MonthPeriod.styled`，private，别为测试放开它）。
    private func fmt(_ date: Date, _ style: Date.FormatStyle,
                     _ lang: String, _ cal: Calendar) -> String {
        var s = style.locale(appLocale(lang))
        s.calendar = cal
        s.timeZone = cal.timeZone
        return date.formatted(s)
    }

    /// 可复现的伪随机（同一条种子永远同一批日期 —— 测试红了要能原样重跑）。
    private struct SplitMix64 {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func int(_ range: ClosedRange<Int>) -> Int {
            let span = UInt64(range.upperBound - range.lowerBound + 1)
            return range.lowerBound + Int(next() % span)
        }
    }

    // MARK: - 自然月档：与现行实现逐字节相同

    @Test("自然月档 fuzz：5000+ 个随机日期（含二月/闰年/月末/夏令时时区）与独立参照实现逐字节相同")
    func naturalRangeMatchesReferenceOnFuzz() throws {
        var rng = SplitMix64(state: 0xB10_0000_1)
        var checked = 0

        for id in Self.zones {
            let cal = try calendar(id)
            for _ in 0..<520 {
                // 年份跨 2015–2035（含 2016/2020/2024/2028/2032 五个闰年）。
                let year = rng.int(2015...2035)
                let month = rng.int(1...12)
                // 日号故意可以越过月末（28...31）—— `date(from:)` 会把 2 月 31 日
                // 归一到 3 月 3 日之类，那正好把「月末溢出」也扫进来。
                let day = rng.int(1...31)
                let hour = rng.int(0...23)
                let minute = rng.int(0...59)
                let second = rng.int(0...59)
                guard let date = cal.date(from: DateComponents(
                    year: year, month: month, day: day,
                    hour: hour, minute: minute, second: second)) else { continue }

                let reference = try referenceMonth(date, cal)
                let period = MonthPeriod.range(of: date, calendar: cal,
                                               startDay: MonthPeriod.natural)
                #expect(period.start == reference.start,
                        "\(id) \(year)-\(month)-\(day) 下界不一致")
                #expect(period.end == reference.end,
                        "\(id) \(year)-\(month)-\(day) 上界不一致")

                // 同一批日期上，`TransactionManager.monthRange`（现在是委托）也必须一致 ——
                // 它是全部「不跟随」调用点（日历/回顾/分析/SaveInsight/周期账到期）的入口。
                let legacy = TransactionManager.monthRange(of: date, calendar: cal)
                #expect(legacy.start == reference.start)
                #expect(legacy.end == reference.end)

                checked += 1
            }
        }
        #expect(checked >= 5000, "扫描量不足 5000，fuzz 的意义就没了（实际 \(checked)）")
    }

    @Test("自然月档：二月与闰年二月的上界就是三月一日，不多不少")
    func naturalFebruaryBoundaries() throws {
        let cal = try calendar("Europe/London")
        for (year, expectedDays) in [(2024, 29), (2025, 28), (2026, 28), (2028, 29)] {
            let anchor = try #require(cal.date(from: DateComponents(year: year, month: 2, day: 10)))
            let period = MonthPeriod.range(of: anchor, calendar: cal, startDay: MonthPeriod.natural)
            #expect(period.start == cal.date(from: DateComponents(year: year, month: 2, day: 1)))
            #expect(period.end == cal.date(from: DateComponents(year: year, month: 3, day: 1)))
            let days = cal.dateComponents([.day], from: period.start, to: period.end).day
            #expect(days == expectedDays)
        }
    }

    // MARK: - 自定义档：区间

    @Test("自定义档：区间首尾相接、不重叠、包含自己 —— 全部起始日 × 全部月份")
    func customPeriodsTileTheTimeline() throws {
        for id in ["Europe/London", "America/Asuncion", "Australia/Lord_Howe"] {
            let cal = try calendar(id)
            for startDay in MonthPeriod.customDays {
                var cursor = try #require(
                    cal.date(from: DateComponents(year: 2024, month: 1, day: 15, hour: 12)))
                var previousEnd: Date?
                // 连着走 36 期（跨 2024 闰年 + 两次跨年 + 各时区的两次夏令时切换）。
                for _ in 0..<36 {
                    let period = MonthPeriod.range(of: cursor, calendar: cal, startDay: startDay)
                    // ① 自己必须落在自己的区间里。
                    #expect(cursor >= period.start && cursor < period.end,
                            "\(id) startDay=\(startDay) 区间不含锚点")
                    // ② 与上一期严丝合缝（不重叠也不留缝）—— 一秒的缝就是一笔账凭空消失。
                    if let previousEnd {
                        #expect(period.start == previousEnd,
                                "\(id) startDay=\(startDay) 与上一期不相接")
                    }
                    // ③ 起始日就是设置的那一天（29–31 在短月钳到月底），且是那一天的**第一时刻**。
                    #expect(cal.component(.day, from: period.start)
                            == clampedDay(startDay, inMonthOf: period.start, cal))
                    #expect(period.start == cal.startOfDay(for: period.start))
                    // ④ 周期长度只可能是 28...31 天。
                    let days = try #require(
                        cal.dateComponents([.day], from: period.start, to: period.end).day)
                    #expect((28...31).contains(days),
                            "\(id) startDay=\(startDay) 周期长度 \(days) 天")

                    previousEnd = period.end
                    cursor = period.end.addingTimeInterval(3600)   // 落进下一期
                }
            }
        }
    }

    @Test("自定义档 fuzz：任意日期都落在自己那一期里，且相邻两期严丝合缝")
    func customRangeContainsAnyDate() throws {
        var rng = SplitMix64(state: 0xB10_0000_2)
        var checked = 0
        for id in Self.zones {
            let cal = try calendar(id)
            for _ in 0..<160 {
                let startDay = rng.int(MonthPeriod.customDays.lowerBound...MonthPeriod.customDays.upperBound)
                let year = rng.int(2015...2035)
                let month = rng.int(1...12)
                let day = rng.int(1...28)
                let hour = rng.int(0...23)
                guard let date = cal.date(from: DateComponents(
                    year: year, month: month, day: day, hour: hour)) else { continue }

                let period = MonthPeriod.range(of: date, calendar: cal, startDay: startDay)
                #expect(date >= period.start && date < period.end)
                #expect(cal.component(.day, from: period.start) == clampedDay(startDay, inMonthOf: period.start, cal))
                #expect(cal.component(.day, from: period.end) == clampedDay(startDay, inMonthOf: period.end, cal))

                // 上一期的上界 == 本期下界；下一期的下界 == 本期上界。
                let previous = MonthPeriod.previousStart(before: date, calendar: cal, startDay: startDay)
                #expect(MonthPeriod.range(of: previous, calendar: cal, startDay: startDay).end
                        == period.start)
                let next = MonthPeriod.nextStart(after: date, calendar: cal, startDay: startDay)
                #expect(next == period.end)
                checked += 1
            }
        }
        #expect(checked >= 1500)
    }

    @Test("自定义档：二月起始 28 —— 2 月 28 日起，平年 28 天、闰年 29 天，永不掉级到 27")
    func februaryStartDay28() throws {
        let cal = try calendar("Europe/London")
        for (year, expectedDays) in [(2025, 28), (2024, 29), (2026, 28)] {
            let anchor = try #require(
                cal.date(from: DateComponents(year: year, month: 2, day: 28, hour: 9)))
            let period = MonthPeriod.range(of: anchor, calendar: cal, startDay: 28)
            #expect(period.start == cal.date(from: DateComponents(year: year, month: 2, day: 28)))
            #expect(period.end == cal.date(from: DateComponents(year: year, month: 3, day: 28)))
            let days = cal.dateComponents([.day], from: period.start, to: period.end).day
            #expect(days == expectedDays)

            // 2 月 27 日属于**上一期**（1 月 28 日 – 2 月 28 日），一天都不许含糊。
            let dayBefore = try #require(
                cal.date(from: DateComponents(year: year, month: 2, day: 27, hour: 23)))
            let earlier = MonthPeriod.range(of: dayBefore, calendar: cal, startDay: 28)
            #expect(earlier.start == cal.date(from: DateComponents(year: year, month: 1, day: 28)))
            #expect(earlier.end == period.start)
        }
    }

    @Test("自定义档：跨年 —— 12 月 28 日那一期跨进一月，上/下一期都走得回来")
    func customPeriodCrossesTheYear() throws {
        let cal = try calendar("Europe/London")
        let anchor = try #require(cal.date(from: DateComponents(year: 2025, month: 12, day: 30)))
        let period = MonthPeriod.range(of: anchor, calendar: cal, startDay: 28)
        #expect(period.start == cal.date(from: DateComponents(year: 2025, month: 12, day: 28)))
        #expect(period.end == cal.date(from: DateComponents(year: 2026, month: 1, day: 28)))

        // 元旦落在这一期里（跨年的那笔账不该被算成「一月的账」）。
        let newYear = try #require(cal.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        #expect(newYear >= period.start && newYear < period.end)

        #expect(MonthPeriod.previousStart(before: anchor, calendar: cal, startDay: 28)
                == cal.date(from: DateComponents(year: 2025, month: 11, day: 28)))
        #expect(MonthPeriod.nextStart(after: anchor, calendar: cal, startDay: 28)
                == cal.date(from: DateComponents(year: 2026, month: 1, day: 28)))
    }

    @Test("offsetBy：走 N 期再走回来必须回到原点（两档都要）")
    func offsetRoundTrips() throws {
        let cal = try calendar("Europe/Berlin")
        let anchor = try #require(cal.date(from: DateComponents(year: 2026, month: 8, day: 14)))
        for startDay in [MonthPeriod.natural, 2, 15, 28] {
            let base = MonthPeriod.start(of: anchor, calendar: cal, startDay: startDay)
            for step in [1, 5, 12, 25] {
                let forward = MonthPeriod.start(of: base, offsetBy: step,
                                                calendar: cal, startDay: startDay)
                let back = MonthPeriod.start(of: forward, offsetBy: -step,
                                             calendar: cal, startDay: startDay)
                #expect(back == base, "startDay=\(startDay) 走 \(step) 期没走回来")
            }
            // 走 0 期 = 归位到本期开头。
            #expect(MonthPeriod.start(of: anchor, offsetBy: 0,
                                      calendar: cal, startDay: startDay) == base)
        }
    }

    // MARK: - 标签

    /// ⚠️ 这一条原来叫 `naturalLabelsAreUnchanged`，右侧钉的是**改动前的原表达式**
    /// `.year().month(.wide)`。2026-08-14 §7-14 的裁定把导航栏月标题全线换成缩写月份，
    /// 断言随之更新 —— **钉子本身没松**：自然月档的**区间**逐字节不变那一条在
    /// `naturalRangeMatchesReference` 系列里，与文案无关；这里钉的一直是文案。
    /// 改的理由：`.wide` 在 es/pt 下是「agosto de 2026」= 125.3pt，超过 iOS 26
    /// 给账单页导航标题的预算（402pt 机约 119pt），「＋ 记一笔」会被收进点不开的 `⋯`。
    @Test("自然月档的标签：缩写月名；今年不印年份、不是今年才补年份")
    func naturalLabelsUseAbbreviatedMonth() throws {
        let cal = try calendar("Europe/London")
        let now = try #require(cal.date(from: DateComponents(year: 2026, month: 8, day: 14)))
        for lang in AppLanguage.all {
            for month in 1...12 {
                let anchor = try #require(
                    cal.date(from: DateComponents(year: 2026, month: month, day: 17, hour: 8)))
                let start = try referenceMonth(anchor, cal).start
                // ① 今年（2026）：只有缩写月名，一个年份都不印。
                #expect(MonthPeriod.label(of: anchor, lang: lang, calendar: cal,
                                          startDay: MonthPeriod.natural, now: now)
                        == fmt(start, .dateTime.month(.abbreviated), lang, cal))
                // ② 去年同一个月：必须补年份（菜单里 12 行的年份歧义就是这条修的）。
                let lastYear = try #require(
                    cal.date(from: DateComponents(year: 2025, month: month, day: 17, hour: 8)))
                let lastYearStart = try referenceMonth(lastYear, cal).start
                #expect(MonthPeriod.label(of: lastYear, lang: lang, calendar: cal,
                                          startDay: MonthPeriod.natural, now: now)
                        == fmt(lastYearStart, .dateTime.year().month(.abbreviated), lang, cal))
                // ③ 短档一个字没动（Widget 顶行与「比上期」那半句共用的原表达式）。
                #expect(MonthPeriod.shortLabel(of: anchor, lang: lang, calendar: cal,
                                               startDay: MonthPeriod.natural)
                        == fmt(start, .dateTime.month(.abbreviated), lang, cal))
                // ④ 导航栏档：**与完整档同一条年份规则**（2026-08-15 轮 18 改，§7-40）。
                //    这一条原来钉的是「自然月两档年份都不印」—— 那条规则已被推翻：
                //    从标题菜单的「更早」跳到 2024 年 3 月时标题印「3月」，
                //    **与今年三月逐字节相同**，屏上没有任何东西区分它们。
                //    改得起是因为**预算变了**（撤 ‹ › 之后 375pt 机从 92pt 涨到约 204pt），
                //    而带年的缩写月名六语最宽只有 105.2pt（pt「mar. de 2024」）。
                #expect(MonthPeriod.navigationLabel(of: anchor, lang: lang, calendar: cal,
                                                    startDay: MonthPeriod.natural, now: now)
                        == fmt(start, .dateTime.month(.abbreviated), lang, cal))
                #expect(MonthPeriod.navigationLabel(of: lastYear, lang: lang, calendar: cal,
                                                    startDay: MonthPeriod.natural, now: now)
                        == fmt(lastYearStart, .dateTime.year().month(.abbreviated), lang, cal))

                // 「比上月」那半句同理：自然月档就是上一个月的缩写名。
                let previous = try #require(cal.date(byAdding: .month, value: -1, to: start))
                #expect(MonthPeriod.previousLabel(before: anchor, lang: lang, calendar: cal,
                                                  startDay: MonthPeriod.natural)
                        == fmt(previous, .dateTime.month(.abbreviated), lang, cal))
            }
        }
    }

    @Test("自定义档的标签是日期区间，⛔ 绝不是「8月」这种假月名")
    func customLabelIsAnIntervalNeverAFakeMonth() throws {
        let cal = try calendar("Europe/London")
        // 7/28 – 8/27：这一期横跨两个自然月，任何单月名都是假话。
        let anchor = try #require(cal.date(from: DateComponents(year: 2026, month: 8, day: 5)))
        let now = try #require(cal.date(from: DateComponents(year: 2026, month: 8, day: 14)))
        let period = MonthPeriod.range(of: anchor, calendar: cal, startDay: 28)

        for lang in AppLanguage.all {
            let label = MonthPeriod.label(of: anchor, lang: lang, calendar: cal,
                                          startDay: 28, now: now)
            let navigation = MonthPeriod.navigationLabel(of: anchor, lang: lang, calendar: cal,
                                                         startDay: 28, now: now)
            // ① 两档都不等于任何一端的自然月名（那正是「假标签」的形状）。
            for fake in [Date.FormatStyle.dateTime.year().month(.wide),
                         .dateTime.year().month(.abbreviated),
                         .dateTime.month(.wide),
                         .dateTime.month(.abbreviated)] {
                let julyName = fmt(period.start, fake, lang, cal)
                let augustName = fmt(anchor, fake, lang, cal)
                #expect(label != julyName)
                #expect(label != augustName)
                #expect(navigation != julyName)
                #expect(navigation != augustName)
            }
            // ② 两端的日号都在字面上出现（28 与 27）——「区间」这件事必须看得见。
            //    `27` 同时是「上界取最后一天而不是下一期开头」的证据：写错成 `end`
            //    时这一期会被说成「7月28日至8月28日」，27 一个字都不会出现。
            //    ⭐ 导航栏档同样要过这一条：它省的是**写法**（数字月、不印年），
            //    不是**口径**（仍然是两个真日期）。
            #expect(label.contains("28"))
            #expect(label.contains("27"))
            #expect(navigation.contains("28"))
            #expect(navigation.contains("27"))
            // ③ 短档在自定义月周期下与长档同一个串（⛔ 不许为了省地方退化成月名）。
            #expect(MonthPeriod.shortLabel(of: anchor, lang: lang, calendar: cal,
                                           startDay: 28, now: now) == label)
        }

        // 中英两个主力语言的成品串（本机 26.5 SDK 实测值，改格式化就会红）。
        #expect(MonthPeriod.label(of: anchor, lang: "zh-Hans", calendar: cal,
                                  startDay: 28, now: now) == "7月28日至8月27日")
        #expect(MonthPeriod.label(of: anchor, lang: "en", calendar: cal,
                                  startDay: 28, now: now).contains("28"))
        #expect(MonthPeriod.navigationLabel(of: anchor, lang: "zh-Hans", calendar: cal,
                                            startDay: 28, now: now) == "7/28\u{2013}8/27")
        // pt 的地区式样是补零的 `dd/MM`（「28/07–27/08」= 103.0pt，375pt 机上装不下）——
        // 去零之后 82.0pt。⚠️ 语序仍然是地区给的「日/月」，和中文的「月/日」相反。
        #expect(MonthPeriod.navigationLabel(of: anchor, lang: "pt", calendar: cal,
                                            startDay: 28, now: now) == "28/7\u{2013}27/8")
        #expect(MonthPeriod.navigationLabel(of: anchor, lang: "fr", calendar: cal,
                                            startDay: 28, now: now) == "28/7\u{2013}27/8")
    }

    /// §7-20-③ / V4 报的年份歧义：标题菜单那 12 行**同一列**里，
    /// 「2025年12月28日 – 2026年1月27日」带年、比它更早的「11月28日至12月27日」
    /// （其实也是 2025 年）反而不带 —— 判据不该是「这一行自己跨不跨年」，
    /// 而是「这一期在不在今年」。两档都钉。
    @Test("标题菜单 12 行：凡不属于今年的周期，标签必须带年份")
    func menuRowsCarryYearWhenNotThisYear() throws {
        let cal = try calendar("Europe/London")
        let now = try #require(cal.date(from: DateComponents(year: 2026, month: 8, day: 14)))
        for startDay in [MonthPeriod.natural, 15, 28] {
            for lang in AppLanguage.all {
                for back in 0..<12 {
                    let month = MonthPeriod.start(of: now, offsetBy: -back,
                                                  calendar: cal, startDay: startDay)
                    let period = MonthPeriod.range(of: month, calendar: cal, startDay: startDay)
                    let label = MonthPeriod.label(of: month, lang: lang, calendar: cal,
                                                  startDay: startDay, now: now)
                    let startYear = cal.component(.year, from: period.start)
                    let endYear = cal.component(.year, from: period.end.addingTimeInterval(-1))
                    let thisYear = startYear == 2026 && endYear == 2026
                    if thisYear {
                        // 今年的行不许印年份 —— 12 行里 10 行都是它，印了就是白占宽度。
                        #expect(!label.contains("2026"),
                                "\(lang)/\(startDay)/-\(back) 今年的行印了年份：\(label)")
                        #expect(!label.contains("2025"))
                    } else {
                        // 不是今年 → 每一个出现在标签里的年份都得看得见。
                        #expect(label.contains(String(startYear)),
                                "\(lang)/\(startDay)/-\(back) 缺起始年：\(label)")
                        #expect(label.contains(String(endYear)),
                                "\(lang)/\(startDay)/-\(back) 缺结束年：\(label)")
                    }
                }
            }
        }
    }

    /// 导航栏档存在的唯一理由是宽度预算，所以它的**不变量**是「永远不比完整档长」。
    ///
    /// ⚠️ 2026-08-15 轮 18（§7-40）：原来这里还钉着「**永不印年份**」，那一条已被推翻 ——
    /// 自然月档现在与完整档同一条年份规则。剩下**仍然永不印年份的只有自定义档**：
    /// 数字端点两端各补一个四位年是 185.3–190.6pt，对 375pt 机约 204pt 的**推导**预算
    /// 只剩 13pt 余量；系统 `IntervalFormatStyle` 那一档更是 208.5–314.7pt 当场出局。
    @Test("导航栏档：自定义档永不印年份、永不比完整档长（含跨年那一期）")
    func navigationLabelIsNeverLongerThanFullLabel() throws {
        let cal = try calendar("Europe/London")
        let now = try #require(cal.date(from: DateComponents(year: 2026, month: 8, day: 14)))
        for startDay in [MonthPeriod.natural, 2, 15, 28] {
            for lang in AppLanguage.all {
                for back in 0..<18 {
                    let month = MonthPeriod.start(of: now, offsetBy: -back,
                                                  calendar: cal, startDay: startDay)
                    let navigation = MonthPeriod.navigationLabel(of: month, lang: lang,
                                                                 calendar: cal,
                                                                 startDay: startDay, now: now)
                    let full = MonthPeriod.label(of: month, lang: lang, calendar: cal,
                                                 startDay: startDay, now: now)
                    if MonthPeriod.customDays.contains(startDay) {
                        #expect(!navigation.contains("2025") && !navigation.contains("2026"),
                                "\(lang)/\(startDay)/-\(back) 自定义档印了年份：\(navigation)")
                    }
                    #expect(navigation.count <= full.count,
                            "\(lang)/\(startDay)/-\(back) 导航栏档反而更长：\(navigation) > \(full)")
                    // 补零一个都不许留下 —— fr/pt 的两个零就是 375pt 机上溢出的全部差额。
                    let period = MonthPeriod.range(of: month, calendar: cal, startDay: startDay)
                    for probe in [period.start, period.end.addingTimeInterval(-1)] {
                        for field in [Calendar.Component.day, .month] {
                            let value = cal.component(field, from: probe)
                            guard value < 10 else { continue }
                            #expect(!navigation.contains("0\(value)"),
                                    "\(lang)/\(startDay)/-\(back) 还留着补零：\(navigation)")
                        }
                    }
                }
            }
        }
    }

    /// §7-40 的**复现器**：轮 17 撤掉 ‹ › 之后，「更早」成了往回走的主路，
    /// 而导航标题那一档当时永不印年份 —— 从「更早」跳到 2024 年 3 月，标题印「3月」，
    /// 与今年三月**逐字节相同**，屏幕上没有任何东西区分它们。
    /// ⭐ 这条测试**改动前必红**（两个串当时相等），是这条修复的钉子。
    @Test("§7-40：跨年的同一个月，导航标题不再与今年那个月逐字节相同")
    func navigationLabelDistinguishesTheSameMonthInAnotherYear() throws {
        let cal = try calendar("Europe/London")
        let now = try #require(cal.date(from: DateComponents(year: 2026, month: 8, day: 15)))
        for lang in AppLanguage.all {
            let thisYearMarch = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 9)))
            let oldMarch = try #require(cal.date(from: DateComponents(year: 2024, month: 3, day: 9)))
            let a = MonthPeriod.navigationLabel(of: thisYearMarch, lang: lang, calendar: cal,
                                                startDay: MonthPeriod.natural, now: now)
            let b = MonthPeriod.navigationLabel(of: oldMarch, lang: lang, calendar: cal,
                                                startDay: MonthPeriod.natural, now: now)
            #expect(a != b, "\(lang) 两个三月仍然逐字节相同：\(a)")
            #expect(!a.contains("2026"), "\(lang) 今年那一期不该印年份：\(a)")
            #expect(b.contains("2024"), "\(lang) 2024 年那一期缺年份：\(b)")
            // ⛔ 年份只许多出这一段，写法不许换档（仍是**缩写**月名，不是全称）——
            //    换成全称就是 §7-14 当场复发（es/pt 的「agosto de 2026」= 125.3pt）。
            #expect(b == fmt(MonthPeriod.range(of: oldMarch, calendar: cal,
                                               startDay: MonthPeriod.natural).start,
                             .dateTime.year().month(.abbreviated), lang, cal))
        }
    }

    /// §7-92 的**常驻读者**：日历钉在远离宿主的时区上，标签照样按**这台日历**排字。
    ///
    /// ⚠️ 为什么是两个时区：Auckland（UTC+12 / 夏令时 +13）与 Honolulu（UTC−10，无夏令时）
    ///   一东一西、相差将近一整天。周期端点都是**当地**零点 / 当地最后一刻 ——
    ///   宿主不管在哪个时区，至少有一台日历的端点落在宿主的另一天里，
    ///   按宿主时区排字就至少有一边错一天。⛔ 别删成一个：宿主恰好就在那个时区时这条会空转。
    /// ⚠️ 右侧**写死成品串**（⛔ 不调 `fmt`）：这一条要证的就是「与宿主时区无关」，
    ///   拿同一套排字去算右侧什么都证明不了。成品串与上面 `customLabelIsAnIntervalNeverAFakeMonth`
    ///   钉的是同一组（那一条的日历在伦敦）。
    /// ⛔ 不写死 en：`appLocale` 会给 en 拼上宿主地区（en_GB / en_US 写法不同）。
    @Test("§7-92：日历钉在 Auckland / Honolulu，标签按这台日历排字、不跟宿主时区走")
    func labelsFollowTheCalendarTimeZoneNotTheHost() throws {
        for zone in ["Pacific/Auckland", "Pacific/Honolulu"] {
            let cal = try calendar(zone)
            let anchor = try #require(cal.date(from: DateComponents(year: 2026, month: 8, day: 5)))
            let now = try #require(cal.date(from: DateComponents(year: 2026, month: 8, day: 14)))
            let lastYear = try #require(cal.date(from: DateComponents(year: 2025, month: 8, day: 5)))

            // 自定义档（每月 28 日起）：当地 7/28 零点 — 当地 8/27 最后一刻。
            #expect(MonthPeriod.label(of: anchor, lang: "zh-Hans", calendar: cal,
                                      startDay: 28, now: now) == "7月28日至8月27日",
                    "\(zone) 完整档的区间错了一天")
            #expect(MonthPeriod.shortLabel(of: anchor, lang: "zh-Hans", calendar: cal,
                                           startDay: 28, now: now) == "7月28日至8月27日",
                    "\(zone) 短档的区间错了一天")
            #expect(MonthPeriod.navigationLabel(of: anchor, lang: "zh-Hans", calendar: cal,
                                                startDay: 28, now: now) == "7/28\u{2013}8/27",
                    "\(zone) 导航栏档错了一天")
            for lang in ["fr", "pt"] {
                #expect(MonthPeriod.navigationLabel(of: anchor, lang: lang, calendar: cal,
                                                    startDay: 28, now: now) == "28/7\u{2013}27/8",
                        "\(zone)/\(lang) 导航栏档错了一天")
            }

            // 自然月档：当地 8/1 零点那一期就叫「8月」，上一期叫「7月」。
            #expect(MonthPeriod.label(of: anchor, lang: "zh-Hans", calendar: cal,
                                      startDay: MonthPeriod.natural, now: now) == "8月",
                    "\(zone) 自然月完整档错了一个月")
            #expect(MonthPeriod.shortLabel(of: anchor, lang: "zh-Hans", calendar: cal,
                                           startDay: MonthPeriod.natural, now: now) == "8月",
                    "\(zone) 自然月短档错了一个月")
            #expect(MonthPeriod.navigationLabel(of: anchor, lang: "zh-Hans", calendar: cal,
                                                startDay: MonthPeriod.natural, now: now) == "8月",
                    "\(zone) 自然月导航栏档错了一个月")
            #expect(MonthPeriod.previousLabel(before: anchor, lang: "zh-Hans", calendar: cal,
                                              startDay: MonthPeriod.natural) == "7月",
                    "\(zone) 「比上月」那半句错了一个月")
            // 不在今年的那一期：年份也按这台日历算。
            #expect(MonthPeriod.label(of: lastYear, lang: "zh-Hans", calendar: cal,
                                      startDay: MonthPeriod.natural, now: now) == "2025年8月",
                    "\(zone) 去年那一期的年月错了")
        }
    }

    @Test("自定义档的「比上期」是译得出来的词，不是月名")
    func customPreviousLabelIsALocalizedWord() throws {
        let cal = try calendar("Europe/London")
        let anchor = try #require(cal.date(from: DateComponents(year: 2026, month: 8, day: 5)))
        #expect(MonthPeriod.previousLabel(before: anchor, lang: "zh-Hans",
                                          calendar: cal, startDay: 28) == "上期")
        #expect(MonthPeriod.previousLabel(before: anchor, lang: "en",
                                          calendar: cal, startDay: 28) == "last period")
        // v7 只做中英（用户决策 6），四语表已删：非 zh 一律是英文那一句（1.0 这里断言的是四语都命中译文）。
        for lang in ["fr", "de", "es", "pt"] {
            #expect(MonthPeriod.previousLabel(before: anchor, lang: lang,
                                              calendar: cal, startDay: 28) == "last period")
        }
    }

    @Test("设置页值文案：自然月 / 每月 N 日起 / 月底（31）；中英两套，其余语言回英文")
    func settingsValueTextIsLocalized() {
        #expect(MonthPeriod.settingsValueText(MonthPeriod.natural, lang: "zh-Hans") == "自然月")
        #expect(MonthPeriod.settingsValueText(MonthPeriod.natural, lang: "en") == "Calendar month")
        #expect(MonthPeriod.settingsValueText(28, lang: "zh-Hans") == "每月 28 日起")
        #expect(MonthPeriod.settingsValueText(28, lang: "en") == "From day 28")
        // v7（E1）：29 / 30 照「每月 N 日起」；31 是「月底」那一档，⛔ 不说「每月 31 日起」（30 天的月里是假话）。
        #expect(MonthPeriod.settingsValueText(30, lang: "zh-Hans") == "每月 30 日起")
        #expect(MonthPeriod.settingsValueText(MonthPeriod.monthEnd, lang: "zh-Hans") == "每月最后一天起")
        #expect(MonthPeriod.settingsValueText(MonthPeriod.monthEnd, lang: "en") == "From the last day")
        // v7 只做中英：四语表已删，非 zh 一律回英文（1.0 这里断言的是四语都命中译文）。
        for lang in ["fr", "de", "es", "pt"] {
            #expect(MonthPeriod.settingsValueText(MonthPeriod.natural, lang: lang) == "Calendar month")
            #expect(MonthPeriod.settingsValueText(28, lang: lang) == "From day 28")
        }
    }

    // MARK: - 存储

    @Test("存取：不存在 = 自然月；2...31 可读回（31 = 月底）；越界/0/负数一律回到自然月")
    func storageSemantics() {
        let old = UserDefaults.standard.object(forKey: MonthPeriod.storageKey)
        UserDefaults.standard.removeObject(forKey: MonthPeriod.storageKey)
        defer {
            if let old {
                UserDefaults.standard.set(old, forKey: MonthPeriod.storageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: MonthPeriod.storageKey)
            }
        }

        #expect(MonthPeriod.current == MonthPeriod.natural)   // 键不存在 = 默认档
        #expect(MonthPeriod.isNatural)

        MonthPeriod.set(28)
        #expect(MonthPeriod.current == 28)
        #expect(!MonthPeriod.isNatural)

        MonthPeriod.set(2)
        #expect(MonthPeriod.current == 2)

        // v7（E1）：29 / 30 / 31 是合法档（短月钳到月底，31 = 月底），原样读回（1.0 这几个是越界）。
        for day in [29, 30, MonthPeriod.monthEnd] {
            MonthPeriod.set(day)
            #expect(MonthPeriod.current == day, "set(\(day)) 该原样读回")
        }

        // 越界一律等价于「回到自然月」——「无损可逆」的另一半：切回来什么都不剩。
        for bad in [0, 1, -3, 32, 999] {
            MonthPeriod.set(28)
            MonthPeriod.set(bad)
            #expect(MonthPeriod.current == MonthPeriod.natural, "set(\(bad)) 该回到自然月")
            #expect(UserDefaults.standard.object(forKey: MonthPeriod.storageKey) == nil,
                    "set(\(bad)) 该把键移掉，别留半状态")
        }

        // 脏值直写（老版本/别的进程）同样读成自然月，不崩不猜。
        UserDefaults.standard.set(32, forKey: MonthPeriod.storageKey)
        #expect(MonthPeriod.current == MonthPeriod.natural)
    }

    @Test("换档无损可逆：同一个日期来回切两次，自然月区间一秒没变")
    func switchingBackAndForthIsLossless() throws {
        let cal = try calendar("Europe/Lisbon")
        let anchor = try #require(cal.date(from: DateComponents(year: 2026, month: 8, day: 14)))
        let before = MonthPeriod.range(of: anchor, calendar: cal, startDay: MonthPeriod.natural)
        _ = MonthPeriod.range(of: anchor, calendar: cal, startDay: 28)
        let after = MonthPeriod.range(of: anchor, calendar: cal, startDay: MonthPeriod.natural)
        #expect(before.start == after.start)
        #expect(before.end == after.end)
        // 而且它就是 `TransactionManager.monthRange`（不跟随那一批调用点的入口）。
        let legacy = TransactionManager.monthRange(of: anchor, calendar: cal)
        #expect(after.start == legacy.start)
        #expect(after.end == legacy.end)
    }
}

// MARK: - 快照契约（B10 给它加了 periodLabel；R-S 给它加了模块状态两格；
//                  R-AK 没加字段、改了 `txCount` 的口径）

/// `OverviewWidgetSnapshot` 现在有**手写的** `init(from:)`。手写解码的代价是
/// 「漏一个 `decodeIfPresent` 就把一整代旧快照读成 nil」——
/// 而那个后果在开发机上完全看不见（本机的快照总是刚写的），只有升级上来的用户会撞：
/// 主屏 widget 一夜之间变成一个破折号。这几条就是那道警报。
struct OverviewWidgetSnapshotCodecTests {

    /// `JSONEncoder` 默认的日期策略是 `.deferredToDate`（2001 纪元的秒数，纯数字）。
    private func json(_ body: String) -> Data { Data(body.utf8) }

    @Test("v1 旧快照（没有 last7Days / monthlyBudget / periodLabel）今天依然解得出")
    func decodesV1Snapshot() throws {
        let data = json("""
        {"version":1,"monthStart":776000000,"monthEnd":778600000,"writtenAt":776100000,
         "language":"en","displayCurrency":"GBP","state":"single",
         "totals":[{"currency":"GBP","total":123.45}],"txCount":7,"ledgerTxCount":42}
        """)
        let s = try JSONDecoder().decode(OverviewWidgetSnapshot.self, from: data)
        #expect(s.version == 1)
        #expect(s.displayCurrency == "GBP")
        #expect(s.totals.first?.total == 123.45)
        #expect(s.txCount == 7)
        #expect(s.ledgerTxCount == 42)
        // v2/v3/v4 的字段一律 nil —— widget 那边自然退回
        // 「不画柱子 / 不画表盘 / 用月名 / 不印模块行」。
        #expect(s.last7Days == nil)
        #expect(s.previousSameSpanTotal == nil)
        #expect(s.monthlyBudget == nil)
        #expect(s.periodLabel == nil)
        #expect(s.savingsGoalLine == nil)
        #expect(s.outstandingClaimCount == nil)
    }

    @Test("v2 旧快照（有迷你柱与预算，没有 periodLabel）解出来只缺 periodLabel")
    func decodesV2Snapshot() throws {
        let data = json("""
        {"version":2,"monthStart":776000000,"monthEnd":778600000,"writtenAt":776100000,
         "language":"fr","displayCurrency":"EUR","state":"converted",
         "totals":[{"currency":"EUR","total":10},{"currency":"GBP","total":5}],
         "convertedTotal":15.8,"rateDay":"2026-08-11","txCount":3,"ledgerTxCount":9,
         "last7Days":[1,2,3,4,5,6,7],"previousSameSpanTotal":20,"monthlyBudget":2000}
        """)
        let s = try JSONDecoder().decode(OverviewWidgetSnapshot.self, from: data)
        #expect(s.last7Days?.count == 7)
        #expect(s.monthlyBudget == 2000)
        #expect(s.convertedTotal == 15.8)
        #expect(s.rateDay == "2026-08-11")
        #expect(s.periodLabel == nil)   // ← 自然月档的 widget 顶行照旧走 monthText
    }

    @Test("v3 旧快照（有 periodLabel，没有模块两格）解出来只缺模块两格")
    func decodesV3Snapshot() throws {
        let data = json("""
        {"version":3,"monthStart":776000000,"monthEnd":778600000,"writtenAt":776100000,
         "language":"zh-Hans","displayCurrency":"EUR","state":"single",
         "totals":[{"currency":"EUR","total":80}],"txCount":4,"ledgerTxCount":60,
         "monthlyBudget":900,"periodLabel":"7月28日至8月27日"}
        """)
        let s = try JSONDecoder().decode(OverviewWidgetSnapshot.self, from: data)
        #expect(s.periodLabel == "7月28日至8月27日")
        #expect(s.monthlyBudget == 900)
        // ⭐ R-S 的两格：老快照解出 nil = widget 不印模块行。
        //    ⚠️ 特别是 `outstandingClaimCount` —— 它**不许**退化成 0，
        //    「模块关着 / 这份快照根本没这一格」与「开着但零笔待回款」不是同一件事。
        #expect(s.savingsGoalLine == nil)
        #expect(s.outstandingClaimCount == nil)
    }

    /// ⭐ **v5 不加字段、只改一格的含义**（2026-08-25：`txCount` 从「这一期的全部行」
    /// 改成「这一期计入『已花』的行」，与概览卡拉齐）—— 所以这一档要钉的不是
    /// 「新字段解不解得出」，而是**升级上来的 v4 快照照样解得出**：那一格只是还带着
    /// 旧口径，等下一次 `WidgetSnapshotWriter.refresh` 才换成新的。
    /// ⛔ 别为了「口径不对」在解码路上把它折成 0 或 nil —— 那会让升级后、第一次回前台
    /// 之前的主屏 widget 少一行，而那一行本来是有数据的。
    @Test("v4 旧快照（txCount 还是「全部行」那个口径）依然解得出，一格不丢")
    func decodesV4SnapshotWrittenBeforeCountBasisChange() throws {
        let data = json("""
        {"version":4,"monthStart":776000000,"monthEnd":778600000,"writtenAt":776100000,
         "language":"zh-Hans","displayCurrency":"GBP","state":"single",
         "totals":[{"currency":"GBP","total":123.45}],"txCount":10,"ledgerTxCount":42,
         "outstandingClaimCount":3}
        """)
        let s = try JSONDecoder().decode(OverviewWidgetSnapshot.self, from: data)
        #expect(s.version == 4, "版本号在解码路上被改写了 —— 那就没法判断这一格是哪个口径")
        #expect(s.txCount == 10)
        #expect(s.ledgerTxCount == 42)
        #expect(s.outstandingClaimCount == 3)
    }

    @Test("当前版本往返：模块两格编得出也解得回，其余字段一个都没丢")
    func roundTripsCurrentVersion() throws {
        let original = OverviewWidgetSnapshot(
            monthStart: Date(timeIntervalSince1970: 1_753_660_800),
            monthEnd: Date(timeIntervalSince1970: 1_756_339_200),
            writtenAt: Date(timeIntervalSince1970: 1_755_000_000),
            language: "zh-Hans",
            displayCurrency: "EUR",
            state: .single,
            totals: [.init(currency: "EUR", total: 42.5)],
            convertedTotal: nil,
            rateDay: nil,
            txCount: 5,
            ledgerTxCount: 100,
            last7Days: nil,
            previousSameSpanTotal: nil,
            monthlyBudget: nil,
            periodLabel: "7月28日至8月27日",
            savingsGoalLine: "离存钱目标还差 €120,00",
            outstandingClaimCount: 3,
            // ⭐ v7（2026-09-02，widget 柱子粒度）：按月档那一格也要往返得回来。
            recentMonths: [10, 0, 30.5])
        let data = try JSONEncoder().encode(original)
        let back = try JSONDecoder().decode(OverviewWidgetSnapshot.self, from: data)
        #expect(back == original)
        #expect(back.periodLabel == "7月28日至8月27日")
        #expect(back.savingsGoalLine == "离存钱目标还差 €120,00")
        #expect(back.outstandingClaimCount == 3)
        #expect(back.recentMonths == [10, 0, 30.5])
        // ⚠️ ⛔ 别写死版本号：这一条钉的是「`version` 编得出也解得回」，
        // 而不是「今天是第几版」（写死的话每次升版都要来改一次，而它并不多说一件事 ——
        // 真漏了 `version` 这一格，`decodeIfPresent ?? 1` 会让这句照样红）。
        // 「今天是第几版、那一版什么意思」由 `OverviewWidgetSnapshot.version` 的碑说了算。
        #expect(back.version == original.version)
    }

    /// ⭐ **`0` 必须原样往返，⛔ 不许在编解码路上被折成 nil**：
    /// 「报销账开着、但一笔待回款都没有」是一个**真状态**，它与「模块关着」在
    /// 屏幕上结果相同、在契约上不是一回事（判据写在快照那一格的注释里）。
    /// 这一条钉的是「哪天有人顺手给它加个 `?? nil` 或者写成 `encodeIfPresent(非零)`」。
    @Test("待回款 0 笔（模块开着但没有）与 nil（模块关着）编解码后仍然分得开")
    func zeroClaimCountSurvivesRoundTrip() throws {
        func roundTrip(_ count: Int?) throws -> Int? {
            let s = OverviewWidgetSnapshot(
                monthStart: Date(timeIntervalSince1970: 1_753_660_800),
                monthEnd: Date(timeIntervalSince1970: 1_756_339_200),
                writtenAt: Date(timeIntervalSince1970: 1_755_000_000),
                language: "en", displayCurrency: "GBP", state: .single,
                totals: [.init(currency: "GBP", total: 10)],
                convertedTotal: nil, rateDay: nil, txCount: 1, ledgerTxCount: 1,
                last7Days: nil, previousSameSpanTotal: nil, monthlyBudget: nil,
                periodLabel: nil, savingsGoalLine: nil, outstandingClaimCount: count,
                recentMonths: nil)
            let data = try JSONEncoder().encode(s)
            return try JSONDecoder().decode(OverviewWidgetSnapshot.self, from: data)
                .outstandingClaimCount
        }
        #expect(try roundTrip(0) == 0)
        #expect(try roundTrip(nil) == nil)
    }

    @Test("必需字段缺失 = 解不出（widget 拿到 nil 显示占位，而不是半份假数据）")
    func missingRequiredFieldsFailToDecode() {
        let data = json("""
        {"version":3,"monthStart":776000000,"language":"en"}
        """)
        #expect(throws: (any Error).self) {
            _ = try JSONDecoder().decode(OverviewWidgetSnapshot.self, from: data)
        }
    }
}
