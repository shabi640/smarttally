//
//  LedgerQueryEngine.swift
//  finance
//
//  「查」动词的执行体：**一组受约束的查询参数 → 一份可直接渲染的结果**。
//
//  ⭐⭐ **模型不参与这个文件里的任何一步。** 它在 `LedgerQuerySchema` 那一跳就已经
//     交完活了（挑了两个枚举值、最多三个过滤维度）。这里做的全是算术：解析区间、
//     取数、按既有口径聚合。⛔ 别在这里加任何一次 `session.respond` ——
//     一个由模型说出来的数字，没有人会去核对。
//
//  三条结构性纪律（与概览卡 / 回顾页同源，⛔ 别在这里打破）：
//  · **永不跨币种求和**：所有合计一律 `[CurrencyAmounts]` 分列；折算是**显示层**的事
//    （`CurrencyConversion` 是全 App 唯一的求和合并点，且折算值必带「≈」）。
//    ⚠️ 2026-08-24（修 §7-80）多了一格 `conversion`（一张表 + 主币种）——
//    它**只参与商户榜的排序与截断**，一个折算值都不进结果（`LedgerQueryAnswer` 里
//    没有任何折算字段，结果卡的商户行仍印原币、不带「≈」）。⛔ 别把它扩成显示口径：
//    那一步要连带整套「≈ + 汇率日期脚注」，而那是 `upgradeRates` 那条异步路的事。
//  · **聚合口径一律复用既有的那一份**：分类桶走 `ReviewDigest.categoryNetTotals`、
//    商户桶走 `ReviewDigest.topMerchants`、分组定序走 `TransactionManager.sortedByAmounts`。
//    ⛔ 这里一个新口径都不许发明 —— 「回顾页 Top3 ≠ 智能设置 Top3」是用户可见的漂移。
//  · **两档「一个月」都要说清楚**（kickoff §9-Q1）：`thisPeriod` 跟随 `MonthPeriod`
//    （= 账单页/概览卡看到的数），`thisCalendarMonth` 是自然月（= 分析页/回顾的数）。
//    发薪日档下这两个数**真的不一样**，所以结果卡必须标口径（宪章⑨）。
//
//  ⚠️ **不许在 `body` 里调 `run`**：`allTime` 会把整个账本读进内存（20k 笔 ≈305ms 实测）。
//     调用方一律 `Task { }` + 首帧不等结果（`SmartSettingsView.resolveQuery` 就是范式）。
//

import Foundation
import SwiftData
import FoundationModels

// MARK: - 1. 区间与口径

/// 一段闭开区间 `[start, end)`。
///
/// ⚠️ 写成 struct 而不是 `(start: Date, end: Date)` 元组：元组不自带 `==`，
/// 而结果要能被 `Equatable` 的答案类型带着走（测试要逐位对拍）。
struct LedgerDateRange: Equatable, Sendable {
    let start: Date
    let end: Date
}

/// 这个区间是按什么口径划的。
/// ⚠️ 2026-09-28 UI 简化第三轮：原来写着「结果卡上必须印出来的那一行」—— 结果卡上那半句
///   「· 按账单周期算」这类口径话同一轮删了（`SmartSettingsView.basisText` 随之删除）：口径是时段的
///   一一函数（`LedgerPeriodResolver.basis`），时段标签里已经带着它（碑在 `SmartSettingsView.periodLabel`）。
///   ⇒ `LedgerQueryAnswer.basis` 今天**没有产品读者**，只剩单测在读；枚举本身仍是区间解析的口径标签。
enum LedgerQueryBasis: String, Equatable, Sendable {
    /// 跟随 `MonthPeriod` 的账单周期（账单页 / 概览卡 / Widget 的口径）。
    case budgetingPeriod
    /// 自然月（分析页 / 回顾 / 日历的口径）。
    case calendarMonth
    /// 自然年。
    case calendarYear
    /// 滚动的 N 个自然月。
    case rollingMonths
    /// 整个账本。
    case allTime
    // —— W3 三档（审计缺口⑥）。（原来这里写「每一档都要在结果卡的 `basisText` 里有一句话」——
    //    `basisText` 2026-09-28 删了，碑在本枚举头上。）
    /// 自然日。
    case calendarDay
    /// 自然周。⚠️ 周起始日跟随系统地区（碑在 `MonthPeriod.weekRange`）。
    case calendarWeek
    /// 自然季度（1–3 / 4–6 / 7–9 / 10–12 月）。
    case calendarQuarter
}

/// 时段词表 → 真实区间。**纯函数，零 SwiftData** —— 每一个枚举值的边界都被单测钉着。
///
/// ⚠️⚠️ 月的加减一律走 `MonthPeriod.naturalRange` / `MonthPeriod.range`，
/// ⛔ 不用 `calendar.date(byAdding: .month)`：后者会把「01:00 的月初」（月初 00:00
/// 不存在的时区）原样搬到下个月，相邻两期差一小时 —— 那正是 `monthRange` 当年扫出
/// 3 处月重叠的同一个坑（碑在 `MonthPeriod.range` 上）。
///
/// ⚠️ ⛔ **别照 `MonthPeriod.swift` 里 `start(of:offsetBy:)` 去接**：那一支只有账单页标题菜单在用
///（kickoff 订正⑩；它旧注释里「分析页与日历页那两套 ‹ › 都走它」已随 §7-92 那一批改正）。
/// 这里往回数月份用的是「上一期/上一个自然月的开头」逐步推进，判据自明。
enum LedgerPeriodResolver {

    /// - Returns: nil = 无界（`allTime`）。
    static func range(_ period: LedgerQueryPeriod,
                      now: Date = Date(),
                      calendar: Calendar = StreetClock.calendar,
                      startDay: Int = MonthPeriod.current) -> LedgerDateRange? {
        switch period {
        case .thisPeriod:
            return boxed(MonthPeriod.range(of: now, calendar: calendar, startDay: startDay))

        case .lastPeriod:
            let previousStart = MonthPeriod.previousStart(before: now, calendar: calendar,
                                                          startDay: startDay)
            return boxed(MonthPeriod.range(of: previousStart, calendar: calendar,
                                           startDay: startDay))

        case .thisCalendarMonth:
            return boxed(MonthPeriod.naturalRange(of: now, calendar: calendar))

        case .lastCalendarMonth:
            return boxed(MonthPeriod.naturalRange(of: previousMonthAnchor(now, calendar), calendar: calendar))

        case .last3Months:
            return rollingMonths(3, now: now, calendar: calendar)

        case .last6Months:
            return rollingMonths(6, now: now, calendar: calendar)

        case .last12Months:
            return rollingMonths(12, now: now, calendar: calendar)

        case .thisYear:
            return boxed(MonthPeriod.yearRange(of: now, calendar: calendar))

        case .lastYear:
            let thisYear = MonthPeriod.yearRange(of: now, calendar: calendar)
            return boxed(MonthPeriod.yearRange(of: thisYear.start.addingTimeInterval(-1),
                                               calendar: calendar))

        case .allTime:
            return nil

        // —— W3 七档。⚠️ 「往前一段」一律走 `区间下界 − 1 秒`：那一刻**必然**落在
        //    上一段里，无论月长、无论周起点、无论夏令时（同 `previousMonthAnchor` 的判据）。
        case .monthBeforeLast:
            let lastStart = MonthPeriod.previousStart(before: now, calendar: calendar,
                                                      startDay: startDay)
            let beforeLastStart = MonthPeriod.previousStart(before: lastStart, calendar: calendar,
                                                            startDay: startDay)
            return boxed(MonthPeriod.range(of: beforeLastStart, calendar: calendar,
                                           startDay: startDay))

        case .thisWeek:
            return boxed(MonthPeriod.weekRange(of: now, calendar: calendar))

        case .lastWeek:
            let thisWeek = MonthPeriod.weekRange(of: now, calendar: calendar)
            return boxed(MonthPeriod.weekRange(of: thisWeek.start.addingTimeInterval(-1),
                                               calendar: calendar))

        case .today:
            return boxed(MonthPeriod.dayRange(of: now, calendar: calendar))

        case .yesterday:
            let today = MonthPeriod.dayRange(of: now, calendar: calendar)
            return boxed(MonthPeriod.dayRange(of: today.start.addingTimeInterval(-1),
                                              calendar: calendar))

        case .thisQuarter:
            return boxed(MonthPeriod.quarterRange(of: now, calendar: calendar))

        case .lastQuarter:
            let thisQuarter = MonthPeriod.quarterRange(of: now, calendar: calendar)
            return boxed(MonthPeriod.quarterRange(of: thisQuarter.start.addingTimeInterval(-1),
                                                  calendar: calendar))
        }
    }

    /// **紧邻的上一段同长区间**（delta 的参照系）。nil = 这一档没有上一期。
    ///
    /// ⛔ 「相邻」是硬约束：非相邻期对比（「比去年这个月」）今天做不到，
    /// 由 `LedgerQueryRules.refusalMarkers` 的 `.nonAdjacentComparison` 当场拒绝。
    static func previousRange(_ period: LedgerQueryPeriod,
                              now: Date = Date(),
                              calendar: Calendar = StreetClock.calendar,
                              startDay: Int = MonthPeriod.current) -> LedgerDateRange? {
        switch period {
        case .thisPeriod:
            return range(.lastPeriod, now: now, calendar: calendar, startDay: startDay)

        case .lastPeriod:
            guard let last = range(.lastPeriod, now: now, calendar: calendar, startDay: startDay)
            else { return nil }
            return boxed(MonthPeriod.range(of: last.start.addingTimeInterval(-1),
                                           calendar: calendar, startDay: startDay))

        case .thisCalendarMonth:
            return range(.lastCalendarMonth, now: now, calendar: calendar, startDay: startDay)

        case .lastCalendarMonth:
            guard let last = range(.lastCalendarMonth, now: now, calendar: calendar, startDay: startDay)
            else { return nil }
            return boxed(MonthPeriod.naturalRange(of: last.start.addingTimeInterval(-1),
                                                  calendar: calendar))

        case .last3Months, .last6Months, .last12Months:
            guard let current = range(period, now: now, calendar: calendar, startDay: startDay)
            else { return nil }
            let months = period == .last3Months ? 3 : (period == .last6Months ? 6 : 12)
            // 上一段同长窗口 = 从当前窗口下界往回再数 N 个自然月。
            var cursor = current.start
            for _ in 0..<months {
                cursor = MonthPeriod.naturalRange(of: cursor.addingTimeInterval(-1),
                                                  calendar: calendar).start
            }
            return LedgerDateRange(start: cursor, end: current.start)

        case .thisYear:
            return range(.lastYear, now: now, calendar: calendar, startDay: startDay)

        case .lastYear:
            guard let last = range(.lastYear, now: now, calendar: calendar, startDay: startDay)
            else { return nil }
            return boxed(MonthPeriod.yearRange(of: last.start.addingTimeInterval(-1),
                                               calendar: calendar))

        case .allTime:
            // 「全部」没有上一期。⛔ 别退化成「本期 vs 上期」—— 那是答非所问。
            return nil

        // —— W3 七档。⭐ **每一档都答得出上一期**，这不是顺手补的：
        //    类型头纪律②说的就是它 —— 一个 delta 答不出来的时段档只补了一半。
        case .monthBeforeLast:
            guard let current = range(period, now: now, calendar: calendar, startDay: startDay)
            else { return nil }
            return boxed(MonthPeriod.range(of: current.start.addingTimeInterval(-1),
                                           calendar: calendar, startDay: startDay))

        case .thisWeek:
            return range(.lastWeek, now: now, calendar: calendar, startDay: startDay)

        case .lastWeek:
            guard let last = range(.lastWeek, now: now, calendar: calendar, startDay: startDay)
            else { return nil }
            return boxed(MonthPeriod.weekRange(of: last.start.addingTimeInterval(-1),
                                               calendar: calendar))

        case .today:
            return range(.yesterday, now: now, calendar: calendar, startDay: startDay)

        case .yesterday:
            guard let last = range(.yesterday, now: now, calendar: calendar, startDay: startDay)
            else { return nil }
            return boxed(MonthPeriod.dayRange(of: last.start.addingTimeInterval(-1),
                                              calendar: calendar))

        case .thisQuarter:
            return range(.lastQuarter, now: now, calendar: calendar, startDay: startDay)

        case .lastQuarter:
            guard let last = range(.lastQuarter, now: now, calendar: calendar, startDay: startDay)
            else { return nil }
            return boxed(MonthPeriod.quarterRange(of: last.start.addingTimeInterval(-1),
                                                  calendar: calendar))
        }
    }

    /// 口径标注。
    static func basis(_ period: LedgerQueryPeriod) -> LedgerQueryBasis {
        switch period {
        case .thisPeriod, .lastPeriod, .monthBeforeLast: return .budgetingPeriod
        case .thisCalendarMonth, .lastCalendarMonth:     return .calendarMonth
        case .last3Months, .last6Months, .last12Months:  return .rollingMonths
        case .thisYear, .lastYear:                       return .calendarYear
        case .allTime:                                   return .allTime
        case .today, .yesterday:                         return .calendarDay
        case .thisWeek, .lastWeek:                       return .calendarWeek
        case .thisQuarter, .lastQuarter:                 return .calendarQuarter
        }
    }

    /// 含本月在内的近 `months` 个自然月。
    private static func rollingMonths(_ months: Int,
                                      now: Date,
                                      calendar: Calendar) -> LedgerDateRange {
        let thisMonth = MonthPeriod.naturalRange(of: now, calendar: calendar)
        var cursor = thisMonth.start
        for _ in 0..<max(0, months - 1) {
            cursor = MonthPeriod.naturalRange(of: cursor.addingTimeInterval(-1),
                                              calendar: calendar).start
        }
        return LedgerDateRange(start: cursor, end: thisMonth.end)
    }

    /// 「上一个自然月里的某一刻」。月初减 1 秒必然落在上一个自然月内（无论月长、无论夏令时）。
    private static func previousMonthAnchor(_ now: Date, _ calendar: Calendar) -> Date {
        MonthPeriod.naturalRange(of: now, calendar: calendar).start.addingTimeInterval(-1)
    }

    private static func boxed(_ pair: (start: Date, end: Date)) -> LedgerDateRange {
        LedgerDateRange(start: pair.start, end: pair.end)
    }
}

// MARK: - 2. 结果

/// 一笔账的值快照（「上一笔」那张卡要印的东西）。
///
/// ⚠️ 值类型而不是 `Transaction`：`@Model` 进了结果就把 SwiftData 拖进渲染层，
/// 而且卡片挂在对话流里时原对象完全可能已经被删掉（同 `ReviewRow` 的理由）。
struct LedgerQueryEntry: Equatable, Sendable {
    let date: Date
    let merchant: String
    let category: String
    let currency: String
    let amount: Double
}

/// 与上一期的差额（本期 − 上期），按币种。
struct LedgerQueryDelta: Equatable, Sendable {
    let currency: String
    let delta: Double
}

/// 走势上的一个点。
struct LedgerQueryTrendPoint: Equatable, Sendable {
    let monthStart: Date
    let total: Double
}

/// 一次查询的答案。⭐ **它自带周期与口径** —— 结果卡上那两行不是视图现编的，
/// 是引擎交出来的事实（宪章⑨：同一数据两处显示必须同口径）。
struct LedgerQueryAnswer: Equatable, Sendable {

    enum Content: Equatable, Sendable {
        /// 按币种分列的合计。⛔ 永不求和。
        case totals([CurrencyAmounts])
        /// 分类桶（含净额 ≤ 0 的桶 —— 那也是真事实，由视图决定印几行）。
        /// ⚠️ **全量、不截断**：这一支的行数上限是版式决定的，截断连同「还有几项」
        /// 一起在展示侧由 `TransactionListView.truncateBuckets` 那一份判据切（§7-52）。
        case categories([ReviewDigest.CategoryBucket])
        /// 商户桶（只吃正支出，契约同 `ReviewDigest.topMerchants`）+ **被截掉的桶数**。
        ///
        /// ⚠️ 是**桶数**不是店家数（2026-08-25 订正）：桶键是 `"币种|商户"`，同一家店跨两个
        /// 币种就是两个桶 —— 榜尾那句话因此只能用单位中性的量词（碑在
        /// `TransactionListView.hiddenCountEN`），⛔ 别照这个字段名写成「还有 N 家」。
        /// ⭐ `hidden` 不是视图算得出来的（榜已经在引擎里截过了，`buckets.count` 恒 ≤ 5）——
        /// 「印了几行」与「还有几项」必须由**同一次截断**给出，判据在 `merchantRanking`。
        /// 0 = 没截断，那一档屏幕上一个像素都不该多出来。
        case merchants([ReviewDigest.MerchantBucket], hidden: Int)
        /// 与上一期的差额 + 上一期的区间（卡上要说清楚跟谁比）。
        case deltas([LedgerQueryDelta], previous: LedgerDateRange)
        /// 逐月走势（单一币种，自然月刻度）。
        case trend(currency: String, points: [LedgerQueryTrendPoint])
        /// 笔数。
        case count(Int)
        /// 最近的那一笔（nil = 这段时间里一笔都没有）。
        case lastOccurrence(LedgerQueryEntry?)
    }

    let query: LedgerQuery
    /// 实际算的区间。nil = 全账本（`allTime`）。
    let range: LedgerDateRange?
    let basis: LedgerQueryBasis
    let content: Content
    /// 这段区间里（过滤之后）总共有几笔 —— 空态判定与 caption 都用它。
    let matchedCount: Int

    var isEmpty: Bool { matchedCount == 0 }
}

/// 引擎的出口只有两种：一个答案，或者一次**说得出理由**的拒绝。
enum LedgerQueryOutcome: Equatable, Sendable {
    case answer(LedgerQueryAnswer)
    case refused(LedgerQueryRefusal)
}

// MARK: - 2b. 三维过滤的唯一判据（⭐ 查与改共用）

/// 「这一笔账落在这次筛选里吗」——**全 App 唯一一份**分类/币种/商户三维判据。
///
/// ⭐⭐ **为什么它必须是共用的一份**（2026-08-18 R-E 抽出来的理由，⛔ 别再分家）：
/// 「上个月在 Tesco 花了多少」（查）与「上个月所有 Tesco 改成日用」（改）问的是
/// **同一批账**。两条路各写一份过滤，用户就会看到「查出来 12 笔、改的时候说 9 笔」——
/// 而剩下那 3 笔的去向他永远看不到。这与 `historyRecategorizeCandidates` 那块
/// 「判据一分家就是说改 12 笔实际改 9 笔」的碑是同一条，只是横跨两个动词。
///
/// 匹配口径：
/// · 分类 —— **逐字相等**（词表来自库里真实分类名，`picked` 已经验过一次）；
/// · 币种 —— 大写后相等；
/// · 商户 —— **按行的档位分岔**（R-X，2026-08-19 结清 R-M-1）：
///   **普通/报销/储值行照旧子串**（原样 lowercase 包含，再退一步 `normalizeMerchant` 归一化后包含）——
///   「用户打的这几个字在不在店名里」，`Tesco Store 3421 ⊂ Tesco` 的召回一寸不退；
///   **借贷行（loanOut/loanRepay）改词边界**（归一化后相等 / 词边界前缀，双向）——
///   merchant 在借贷档里装的是**人**，「张三」按子串会把「张三丰」的借贷行一起圈进
///   结清 Plan（同姓互圈）。⭐ 词边界那一半与 `merchantBuckets`（IOU 分桶）同构，
///   所以「结清王小明」仍然圈得到桶里被前缀合并进来的「王小明 备注」。
///   ⚠️⚠️ **只同构到词边界那一半**：`merchantBuckets` 另有一道「桶代表 `count >= 3`」
///   的守卫，这里**刻意不设** —— AI 那句「把张三的账都结清」（两字人名）要这条召回，
///   `LedgerKindDimensionTests` 逐字钉着它。⇒ 归一化后短于 3 字的名字上，
///   **两处作用域会分叉**：「张三」与「张三 老家」在 IOU 页是两个桶、在这里是一个 needle。
///   借出借入那一侧靠确认卡上那句披露兜住（`IOUView.reachesBeyondBucket`），
///   ⛔ 别为了「两处一致」来收紧这里。
///   ⛔ 两档判据都不走 `TransactionManager.match` 的三级规则匹配（那是「哪条规则管这笔账」）。
///   ⭐ **AW3 ⑱（2026-11-01，AW4-F01）：批量写入那一侧另开一档整词（`merchantWholeWord`）**——
///   「these Waterstones ones aren’t for tax any more」按子串把「NotWaterstones」也摘了税务标（卡上「Shops」那一行印出来了，可用户除了取消没法排除）。
///   ⇒ **只在批量写入**（`bulkCandidates`）传 `merchantWholeWord: true`：拉丁字母的店名按整词认（折叠大小写 / 变音 / 全半角，同今天；
///   撇号、空格、标点都算边界 ⇒「Tesco」照旧圈到「Tesco Express」、「Sainsbury」圈到「Sainsbury's」，「Waterstones」⛔ 圈不到「NotWaterstones」、
///   「Shell」⛔ 圈不到「Shellfish Shack」）；**中日韩等不按空格分词的店名照旧子串**（「星巴克」照旧圈到「星巴克臻选」）。
///   ⛔ 查动词那一侧照旧子串（`init(_ query:)` 不传这一格）—— 查是只读的，召回优先的理由在查那一侧仍然成立。
/// ⭐ **R-M0 补的三维**（档位 / 结清状态 / 储值账户）走的是同一条判据 ——
/// 「还有多少没报」（查）与「把那些垫付都结清」（改）必须是同一批账。
/// ⚠️ 档位那一维的翻译在 `LedgerKindBridge`（一档对两档 + 不认识的串谁都不是），
/// ⛔ 别在这里写字符串比较。
///
/// ⭐⭐ **金额两维（W3，审计缺口⑧）的语义拍板：阈值比的是 `abs(金额)`，⛔ 不是净额。**
/// 三条理由，⛔ 别按「净额更直觉」改回去：
///  ① **退款在本仓是负数**（全仓统一语义）。一笔 −150 的退款在用户眼里是「一笔大的」，
///     「找出超过 100 的」应当找得到它；按净额判 `−150 > 100` 为假，那一笔被**静默漏掉**。
///  ② 反方向更贵：「少于 20 的」按净额会命中**每一笔退款**（负数恒小于 20）——
///     在改动词上那是把整个退款群体扫进一次批量，而确认卡上只印前几笔样本，
///     用户看不出那批账是怎么被圈进来的。
///  ③ 用户在屏幕上读到的就是「一串数的大小」，符号是**另一个维度**
///     （账单行上退款有颜色 + 符号双编码，宪章⑨）—— 把两件事绑在一个阈值上，
///     等于让一个问「大额」的人顺便表达了一个他从没想过的正负筛选。
/// ⇒ 要筛退款走别的维度（`kind` / 账单页搜索框），⛔ 不是把金额阈值改成有符号的。
struct LedgerRowMatcher: Equatable, Sendable {
    let category: String?
    let currency: String?
    let merchant: String?
    let kind: LedgerQueryKind?
    let settleState: LedgerQuerySettleState?
    /// 储值账户名。⚠️ 判据是**折叠键相等**（`Gym` == `gym `），⛔ 不是子串
    /// —— 商户那一维是子串（用户打几个字找一家店），账户是一个**具体的容器**，
    /// 子串会把「健身卡」与「健身年卡」算成同一张卡，而那两张卡的余额是两回事。
    let account: String?
    /// **一张卡都没归**（2026-09-02 波 3 · B3-04）。
    ///
    /// ⭐ 它与 `account` **不是同一格的两种取值**：`account == nil` 是「这一维没说」，
    /// 这一格是「用户说出口的条件」。⇒ 两者同时非空/为真时筛出来恒空，
    /// 而调用方（`LedgerEditRules.resolve`）已经把它们做成互斥。
    /// ⚠️ 它算进 `isUnfiltered` —— 改动词的范围咽喉读的就是那一格。
    let accountIsEmpty: Bool
    /// 金额下界 / 上界（W3）。⚠️ 口径是 `abs(金额)` —— 碑在类型头。
    let amountAbove: LedgerAmountBound?
    let amountBelow: LedgerAmountBound?
    /// 预算好的几把尺（每一行都要用，⛔ 别在循环里重算）。
    ///
    /// ⚠️ 金额两维**刻意没有预算件**：它们已经是两个 `Double` + 两个 `Bool`，
    /// 「预算」出来的东西不会比原件更便宜 —— 这条纪律说的是「别在循环里重算」，
    /// ⛔ 不是「每一维都必须有一个私有字段」。
    private let merchantNeedle: String?
    private let merchantNormalized: String?
    private let accountKey: String?
    /// ⭐ AW3 ⑱：批量写入的商户整词档（碑在类型头）。`merchantFolded` 只折叠大小写 / 变音 / 全半角，撇号与标点留着当边界。
    let merchantWholeWord: Bool
    private let merchantFolded: String?

    init(category: String?,
         currency: String?,
         merchant: String?,
         kind: LedgerQueryKind? = nil,
         settleState: LedgerQuerySettleState? = nil,
         account: String? = nil,
         accountIsEmpty: Bool = false,
         amountAbove: LedgerAmountBound? = nil,
         amountBelow: LedgerAmountBound? = nil,
         merchantWholeWord: Bool = false) {
        self.category = category
        self.currency = currency
        self.merchant = merchant
        self.kind = kind
        self.settleState = settleState
        self.account = account
        self.accountIsEmpty = accountIsEmpty
        self.amountAbove = amountAbove
        self.amountBelow = amountBelow
        self.merchantNeedle = merchant?.lowercased()
        self.merchantNormalized = merchant.map { TransactionManager.normalizeMerchant($0) }
        self.accountKey = account.map { LedgerKindFootprint.foldKey($0) }
        // 拉丁字母的名字才走整词（碑在类型头）；别的书写系统（中日韩 …）照旧子串。
        self.merchantWholeWord = merchantWholeWord && (merchant.map(LedgerRowMatcher.isLatinScriptName) ?? false)
        self.merchantFolded = merchant.map(LedgerRowMatcher.foldedForWholeWord)
    }

    /// ⭐ AW3 ⑱：整词比较前的折叠（大小写 / 变音 / 全半角，同 `TransactionManager.normalizeMerchant` 的第一步；⛔ 不删撇号、不删标点 —— 它们是边界）。
    static func foldedForWholeWord(_ raw: String) -> String {
        raw.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 名字里的字母全是拉丁字母（数字、空格、标点不算）。中日韩 / 泰文这类不按空格分词的写法 ⇒ false（照旧子串）。
    static func isLatinScriptName(_ raw: String) -> Bool {
        let letters = raw.unicodeScalars.filter { $0.properties.isAlphabetic }
        guard !letters.isEmpty else { return false }
        return raw.icuRange(of: #"^[^\p{L}]*(?:\p{Script=Latin}[^\p{L}]*)+$"#, options: .regularExpression) != nil
    }

    /// `needle` 在 `haystack` 里以整词出现：前后都不是字母 / 数字（撇号、空格、标点、串首尾都算边界）。
    static func containsWholeWord(_ needle: String, in haystack: String) -> Bool {
        guard !needle.isEmpty else { return false }
        func isWordCharacter(_ c: Character) -> Bool { c.isLetter || c.isNumber }
        var lower = haystack.startIndex
        while lower < haystack.endIndex, let hit = haystack.range(of: needle, range: lower..<haystack.endIndex) {
            let beforeOK = hit.lowerBound == haystack.startIndex || !isWordCharacter(haystack[haystack.index(before: hit.lowerBound)])
            let afterOK = hit.upperBound == haystack.endIndex || !isWordCharacter(haystack[hit.upperBound])
            if beforeOK && afterOK { return true }
            lower = haystack.index(after: hit.lowerBound)
        }
        return false
    }

    init(_ query: LedgerQuery) {
        self.init(category: query.category,
                  currency: query.currency?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
                  merchant: query.merchant,
                  kind: query.kind,
                  settleState: query.settleState,
                  // ⭐ B3-04：查动词那一侧的账户维（代码先验，schema 里没有这一格）。
                  account: query.account,
                  amountAbove: query.amountAbove,
                  amountBelow: query.amountBelow)
    }

    /// 一维过滤都没有 —— 调用方据此判断「这次筛选到底有没有把范围收窄」。
    ///
    /// ⚠️⚠️ **金额两维必须算进来**（W3）：改动词的范围咽喉
    /// （`LedgerEditRules.unsupported` → `needsNarrowerScope`）读的就是这一族判据，
    /// 而「把超过 500 的都标成报销」是一句**说清楚了要改哪些账**的话。
    /// 漏算它 = 一次明确的误拒；而反过来把它算进去之后，那一维的可靠性由
    /// 「用户自己打的阿拉伯数字 + 紧跟在比较词后面」两条硬闸撑着（比商户那一格强）。
    var isUnfiltered: Bool {
        category == nil && currency == nil && (merchantNeedle?.isEmpty ?? true)
            && kind == nil && settleState == nil && account == nil && !accountIsEmpty
            && amountAbove == nil && amountBelow == nil
    }

    /// - Parameters:
    ///   - entryKind: `Transaction.entryKind` **原样那一格**（⛔ 别先折成枚举）。
    ///   - settledAt: `Transaction.settledAt` 原样那一格。
    ///   - accountName: `Transaction.accountName` 原样那一格。
    ///   - amount: `Transaction.amount` 原样那一格（**带符号**，退款是负数）。
    ///     ⚠️ 这一格**刻意没有默认值**（W3）：给它一个默认 0 之后，任何一个忘了传的
    ///     调用点都会在带金额条件的筛选下**静默筛掉每一行**，而那种错在屏幕上
    ///     只表现为「一笔都没有」—— 编译期红一次远比线上静默空集便宜。
    func matches(merchant name: String,
                 category rowCategory: String,
                 currency code: String,
                 amount: Double,
                 entryKind: String? = nil,
                 settledAt: Date? = nil,
                 accountName: String? = nil) -> Bool {
        if let category, rowCategory != category { return false }
        if let currency, code.uppercased() != currency { return false }
        if let merchantNeedle, !merchantNeedle.isEmpty {
            if LedgerQueryKind.loan.matches(stored: entryKind) {
                // 借贷行：词边界（碑在类型头「按行的档位分岔」那段）。⚠️ 按**行**的档位判、
                // 不按查询的 kind —— 「上个月所有张三改日用」这种不带 kind 的批量话，
                // 同样不该把「张三丰」的借贷行圈进来。
                let rowNorm = TransactionManager.normalizeMerchant(name)
                let hit: Bool
                if let needle = merchantNormalized, !needle.isEmpty, !rowNorm.isEmpty {
                    hit = rowNorm == needle
                        || rowNorm.hasPrefix(needle + " ")
                        // 反向：needle 可能是桶的**显示名**（最常拼写，可能比行长）。
                        || needle.hasPrefix(rowNorm + " ")
                } else {
                    // 归一化归空的退化名（纯符号/纯数字）：退回原样折叠相等 ——
                    // 子串在这种名字上毫无意义，相等至少可预期。
                    hit = name.lowercased() == merchantNeedle
                }
                if !hit { return false }
            } else if merchantWholeWord, let folded = merchantFolded, !folded.isEmpty {
                // ⭐ AW3 ⑱：批量写入 + 拉丁字母名 ⇒ 整词（碑在类型头）。两种写法各比一次：
                //   折叠后原样（撇号是边界：Sainsbury ⊂ Sainsbury's）/ 归一化后（撇号删掉：Nando's == Nandos）。
                let hit = Self.containsWholeWord(folded, in: Self.foldedForWholeWord(name))
                    || (merchantNormalized.map { !$0.isEmpty
                        && Self.containsWholeWord($0, in: TransactionManager.normalizeMerchant(name)) } ?? false)
                if !hit { return false }
            } else {
                let lowered = name.lowercased()
                let hit = lowered.contains(merchantNeedle)
                    || (merchantNormalized.map { !$0.isEmpty
                        && TransactionManager.normalizeMerchant(name).contains($0) } ?? false)
                if !hit { return false }
            }
        }
        if let kind, !kind.matches(stored: entryKind) { return false }
        if let settleState, !settleState.matches(settledAt: settledAt) { return false }
        if let accountKey {
            guard let raw = accountName,
                  LedgerKindFootprint.foldKey(raw) == accountKey else { return false }
        }
        // ⭐ B3-04：「一张卡都没归」。⚠️ 判据是**归一化之后为空**（trim + 空串折 nil
        //   那条唯一归一已经在写入侧执行过，这里再问一次是为了让一行退化的空白名
        //   也算「没归卡」—— 屏幕上它与真的没归卡长得一模一样）。
        if accountIsEmpty {
            let raw = accountName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard raw.isEmpty else { return false }
        }
        // ⭐ 金额两维（W3）。⚠️ `abs` 是判据不是写法 —— 碑在类型头。
        if amountAbove != nil || amountBelow != nil {
            let size = abs(amount)
            if let bound = amountAbove,
               !(bound.isInclusive ? size >= bound.value : size > bound.value) { return false }
            if let bound = amountBelow,
               !(bound.isInclusive ? size <= bound.value : size < bound.value) { return false }
        }
        return true
    }
}

// MARK: - 3. 引擎

struct LedgerQueryEngine {

    /// 折算上下文 = **调用方那一刻手里的表 + 主币种**（2026-08-24 修 §7-80）。
    ///
    /// ⭐ 唯一的消费点是商户榜的**排序与截断**（`rankedMerchants`）——
    /// ⛔ 它不进任何一个上屏的数，展示侧仍是原币。
    /// ⚠️ 表以**值**的形式进来（调用方已经取好了）：引擎是同步纯算术，
    /// ⛔ 不许在这里发网络 / 读单例去补一张表（文件头第一条纪律的同一条理由）。
    struct ConversionContext: Equatable {
        /// 折算到哪一支（= 设置里的主要币种，`HomeCurrency.current`）。
        let target: String
        /// 那一刻手里的汇率表。
        let table: ExchangeRateTable
    }

    let manager: TransactionManager
    /// ⚠️ v7（2026-11-09，总控授权 E7 改默认值）：默认日历从 `.current` 换成 `StreetClock.calendar`（公历、周一起）——
    ///    系统日历非公历（和历 / 佛历）的用户，掌柜答的月界要和街上、账本一样。本文件里 `calendar:` 参数的默认值同改。
    var calendar: Calendar = StreetClock.calendar
    /// 月周期设置。⚠️ 注入而不是每次读 `MonthPeriod.current` —— 纯函数测试要能把
    /// 「自然月档」与「发薪日档」两格分开钉死（那正是 Q1 拍板要保住的东西）。
    var startDay: Int = MonthPeriod.current
    /// 折算上下文。**nil = 无表档**（默认）⇒ 七档聚合与 2026-08-24 之前逐字相同。
    /// 读它的只有 `rankedMerchants` 一处。
    var conversion: ConversionContext?

    init(manager: TransactionManager,
         calendar: Calendar = StreetClock.calendar,
         startDay: Int = MonthPeriod.current,
         conversion: ConversionContext? = nil) {
        self.manager = manager
        self.calendar = calendar
        self.startDay = startDay
        self.conversion = conversion
    }

    /// ⚠️ **在 `Task` 里调**（见文件头）。
    func run(_ query: LedgerQuery, now: Date = Date()) -> LedgerQueryOutcome {
        // ⭐ 能力边界只有这一个咽喉。⛔ 别在调用点另判一次。
        if let refusal = LedgerQueryRules.unsupported(query) { return .refused(refusal) }

        let range = LedgerPeriodResolver.range(query.period, now: now,
                                               calendar: calendar, startDay: startDay)
        let basis = LedgerPeriodResolver.basis(query.period)
        let rows = matchingRows(in: range, query)

        func answer(_ content: LedgerQueryAnswer.Content) -> LedgerQueryOutcome {
            .answer(LedgerQueryAnswer(query: query, range: range, basis: basis,
                                      content: content, matchedCount: rows.count))
        }

        // ⚠️ 穷举 `switch`：加一个 `LedgerQueryAggregate` 取值而不给实现，这里编译期就红
        //    （`LedgerQueryEngineTests` 的 inventory 对拍是第二道读者）。
        //
        // ⭐⭐ **D-F（R-L）：七档逐档的裁定，⛔ 别照「全都排除」的直觉一刀切**
        //（每一档的理由都写在它自己的实现上）：
        // · `.total` / `.delta` —— 排除（走 `groupedTotals` 那道咽喉，= 概览卡的数）；
        // · `.byCategory` / `.topMerchants` —— 排除（`ReviewDigest` 两个纯函数自己筛）；
        // · `.trend` —— 排除（与 `monthlyNetTotals` 同口径，见 `monthlyPoints`）；
        // · `.count` —— **含全部行**：「这个月记了几笔」数的是记账动作，与
        //   `milestoneFact` / `ReviewDigest.count` 同一条裁定；
        // · `.lastOccurrence` —— **含全部行**：「上次是什么时候」问的是**发生**，
        //   一笔充值确确实实发生过；把它藏起来会让「上次给卡充值是啥时候」永远答不出来。
        // ⚠️ `matchedCount`（空态判定与 caption 的分母）同样含全部行 —— 它说的是
        //   「这段时间里有几笔账落在这次筛选里」，不是「花了多少」。
        switch query.aggregate {
        case .total:
            return answer(.totals(groupedTotals(rows)))

        case .count:
            return answer(.count(rows.count))

        case .byCategory:
            let bucketRows = rows.map { (category: $0.category,
                                         currency: $0.currencyCode,
                                         amount: $0.amount,
                                         entryKind: $0.entryKind) }
            return answer(.categories(ReviewDigest.categoryNetTotals(rows: bucketRows)))

        case .topMerchants:
            let ranking = merchantRanking(rows)
            return answer(.merchants(ranking.shown, hidden: ranking.hidden))

        case .lastOccurrence:
            // ⚠️ 内存里取最大：过滤维度（分类/商户/币种）拼不进 `#Predicate`，
            //    而区间已经把行数压住了。`allTime` 那一格的代价见文件头。
            let latest = rows.max { a, b in
                a.date != b.date ? a.date < b.date : a.createdAt < b.createdAt
            }
            return answer(.lastOccurrence(latest.map {
                LedgerQueryEntry(date: $0.date, merchant: $0.merchant, category: $0.category,
                                 currency: $0.currencyCode, amount: $0.amount)
            }))

        case .delta:
            // `unsupported` 已经挡掉 `allTime`，走到这里必有上一期。
            guard let previous = LedgerPeriodResolver.previousRange(query.period, now: now,
                                                                    calendar: calendar,
                                                                    startDay: startDay) else {
                return .refused(.deltaNeedsBoundedPeriod)
            }
            let previousRows = matchingRows(in: previous, query)
            return answer(.deltas(deltas(current: rows, previous: previousRows),
                                  previous: previous))

        case .trend:
            let code = trendCurrency(rows: rows, query: query)
            let anchor = range?.end.addingTimeInterval(-1) ?? now
            return answer(.trend(currency: code,
                                 points: monthlyPoints(endingIn: anchor, currency: code, query: query)))
        }
    }

    // MARK: 取数与过滤

    /// 区间取行 → 三维过滤 → 值快照。
    ///
    /// ⚠️ 过滤在内存里做（理由见 `TransactionManager.rangeTransactions` 的注释）。
    /// ⭐ 判据本体在 `LedgerRowMatcher`（**查与改共用的那一份**，碑写在那里）——
    ///   ⛔ 别在这里重写任何一维。
    private func matchingRows(in range: LedgerDateRange?, _ query: LedgerQuery) -> [ReviewRow] {
        let start = range?.start ?? .distantPast
        let end = range?.end ?? .distantFuture
        let raw = manager.rangeTransactions(from: start, to: end)
        let matcher = LedgerRowMatcher(query)

        var out: [ReviewRow] = []
        out.reserveCapacity(raw.count)
        for txn in raw where matcher.matches(merchant: txn.merchant,
                                             category: txn.category,
                                             currency: txn.currencyCode,
                                             // ⭐ W3：金额原样带符号递进去（abs 在 matcher 里判）。
                                             amount: txn.amount,
                                             // ⭐ R-M0 三格原样递进去（判据在 matcher 里）。
                                             entryKind: txn.entryKind,
                                             settledAt: txn.settledAt,
                                             accountName: txn.accountName) {
            // ⚠️ `entryKind` 原样带上（D-F，R-L）：这一层**不筛** ——
            // 「有哪些账」与「花了多少」是两个问题，逐个聚合各自回答（见 `run` 的 switch）。
            out.append(ReviewRow(amount: txn.amount, currencyCode: txn.currencyCode,
                                 merchant: txn.merchant, category: txn.category,
                                 date: txn.date, createdAt: txn.createdAt,
                                 entryKind: txn.entryKind, splitTag: txn.splitTag))
        }
        return out
    }

    /// 按币种分组的每一笔。⭐ 分组定序转调 `TransactionManager.sortedByAmounts` ——
    /// 全 App 只许有一份「净额降序、并列币种码升序」。
    ///
    /// ⭐⭐ **D-F（R-L）：这是查动词这一侧的咽喉** —— `.total` 与 `.delta` 两档都落到它，
    /// 判据与 `TransactionManager.amounts(in:)` 逐字相同。用户问「这个月花了多少」时，
    /// 结果卡上那个数必须与概览卡上那个数**一模一样**（宪章⑨），而概览卡走的是那道咽喉。
    private func groupedTotals(_ rows: [ReviewRow]) -> [CurrencyAmounts] {
        var groups: [String: [Double]] = [:]
        for row in rows where row.countsTowardSpending {
            groups[row.currencyCode, default: []].append(row.amount)
        }
        return TransactionManager.sortedByAmounts(groups)
    }

    /// 结果卡商户榜的行数上限（2026-08-18 建这一支时定的，本次未改）。
    ///
    /// ⭐ **唯一那个 5**（同 `TransactionListView.chipLimit` 的碑，§7-52）：它同时是
    /// 「印几行」和「还有几项没印」两个答案的分母 —— 两处各写一个 5，屏幕上迟早出现
    /// 「5 行 + 说还有 4 项」而库里其实是 8 桶。
    private static let merchantLimit = 5

    /// 商户榜**上屏的那几行 + 被截掉的桶数**。口径整条委托 `ReviewDigest.topMerchants`
    ///（文件头第二条纪律：这里一个新口径都不许发明），本函数只决定**把哪一档形参交给它**、
    /// 以及在哪一刀切开。
    ///
    /// ⭐⭐ **两档（2026-08-24 修 §7-80）**：
    /// · 手里有表 **且** 这批账的**桶**跨 ≥2 个币种 → 折算档三形参：排序与截断按**折算到
    ///   主币种**的值。⛔ 展示侧一个字不改（结果卡的商户行仍是原币、不带「≈」）—— 口径不打架，
    ///   这一支要修的只有「裸截断」那一半。不修的后果本机探针实测：5 个 JPY 桶
    ///   （¥9,000 / ¥8,800 / ¥8,600 / ¥8,400 / ¥8,200，按 1 GBP = 300 JPY 折算依次是
    ///   £30.00 / £29.33 / £28.67 / £28.00 / £27.33）把一家 £300.00 的店整个挤出 limit 5 ——
    ///   真第一名是榜首的 **10 倍**（£300.00 : £30.00）。
    /// · 其余一律默认实参（无表档）⇒ 与 2026-08-24 之前逐字相同（本机探针对拍两档同一份数组）。
    ///
    /// ⭐ **截断与「还有几项」由同一次切分给出**（§7-52，2026-08-25；判据同
    /// `TransactionListView.truncateBuckets` 那块碑）：先拿**全量**排名（`limit: .max`），
    /// 再切一刀得到两个答案。⛔ 排序必须在截断之前跑完全量 —— 先截后折就是 §7-80 本身。
    ///
    /// ⚠️⚠️ **币种数那道闸不是顺手加的，⛔ 别删**：它是 `ReviewDigest.compose` 那次
    /// `OverviewConversion.resolve` 第①道守卫（`guard let table, needsRates(spent:)`）
    /// 在这条**没有 `resolve`** 的路上的等价物 —— 判据函数就是同一个，
    /// ⛔ 别在引擎里再 `resolve` 一遍（「一次裁定」的碑在 `ReviewDigest.compose`）。
    /// 少了它，单币种账本会被**无谓**推进折算档：折算要取整到目标币的最小单位，
    /// 本机探针实测 ¥6,000（六笔 ¥1,000 逐笔取整）折出 £19.98、¥5,996 一笔折出 £19.99 ——
    /// **逐笔取整能把同一支币里的名次翻过来**，这道闸挡的就是这一族（撞平那一族
    /// 2026-08-25 批十已在 `ReviewDigest` 比较器里兜住：同币种撞平先退回原币金额）。
    /// ⚠️ `resolve` 余下两道守卫（「全有或全无」）**已经在 `displayValues` 里重跑**
    /// （任一桶折不出来 → 整组退回原币序），所以这里只补这一道。
    ///
    /// ⚠️⚠️ **闸门数的必须是 `topMerchants` 自己交出来的那批桶**（2026-08-25 修）：
    /// 这道闸 2026-08-24 落地时数的是 `groupedTotals`（全部 `countsTowardSpending` 的行，
    /// **不筛正负、不筛商户**），而真正被排序截断的只有 `amount > 0` 且商户归一化后非空
    /// 的那一半（`ReviewDigest.topMerchants` 里那两道过滤）—— 两个行集是**严格包含**，
    /// 于是闸只会**多开**：本机探针实测，在「¥9,000 Lawson + ¥8,999 FamilyMart」这本
    /// 单币种账上加一笔 **−£5 的 GBP 退款**（既不进桶、也不改任何一行的原币金额），
    /// 就把整张单币种榜推进折算档 —— 2026-08-25 批十之前，撞平后屏幕上会出现
    /// **¥8,999 排到 ¥9,000 上面**（现由比较器的原币二级键兜住，但逐笔取整那一族
    /// 仍只有这道闸在挡，读者是 `singleCurrencyLedgerStaysOnTheOriginalTierUnderRoundingSplit`）；
    /// 换成一笔**空商户 / 纯符号商户**的 GBP 行同样把闸推开。
    /// ⛔ 别改成在这里 `rows.filter { $0.amount > 0 && … }`：那是把入桶判据抄第二份
    /// （文件头第二条纪律），下次 `topMerchants` 那边一改就漂 —— **读它的产物**才不会分家。
    private func merchantRanking(_ rows: [ReviewRow])
        -> (shown: [ReviewDigest.MerchantBucket], hidden: Int) {
        let ranked = rankedMerchants(rows)
        let keep = Self.merchantLimit
        return (shown: Array(ranked.prefix(keep)), hidden: max(0, ranked.count - keep))
    }

    /// 全量商户桶（**未截断**），已经按该走的那一档排好序。
    ///
    /// ⚠️ 无表档只跑一次 `topMerchants`；有表档跑两次（第一次只为拿到「桶跨几个币种」
    /// 这个闸门判据，第二次才是折算档的排名）。这一次多算换来的是「闸门与入桶集合
    /// 结构上不可能分家」——⛔ 别为了省它去引擎里另写一份入桶过滤。
    private func rankedMerchants(_ rows: [ReviewRow]) -> [ReviewDigest.MerchantBucket] {
        let plain = ReviewDigest.topMerchants(rows: rows, limit: .max)
        guard let conversion,
              OverviewConversion.needsRates(currencies: plain.map(\.currency)) else {
            return plain
        }
        return ReviewDigest.topMerchants(rows: rows, limit: .max, resolvedTier: true,
                                         target: conversion.target, table: conversion.table)
    }

    /// 本期 − 上期，按币种。
    ///
    /// ⚠️ 口径**逐条照抄** `TransactionManager.periodOverPeriodDelta`：币种取两期**并集**
    /// （只在其中一期出现过的币种也是真信息）、差额为 0 **照样返回**（「和上期持平」是有效答案，
    /// 由视图决定要不要显示）、按差额绝对值降序并列币种码升序。
    /// ⛔ 别在这里加「上期没有这个币种就不报」那道过滤 —— 那是概览卡**堆叠档小字**的
    /// 假基线护栏（`ReviewDigest.stackedDeltas`），不是 delta 本身的口径。
    private func deltas(current: [ReviewRow], previous: [ReviewRow]) -> [LedgerQueryDelta] {
        var thisPeriod: [String: Double] = [:]
        for entry in groupedTotals(current) { thisPeriod[entry.currency] = entry.total }
        var lastPeriod: [String: Double] = [:]
        for entry in groupedTotals(previous) { lastPeriod[entry.currency] = entry.total }

        var out: [LedgerQueryDelta] = []
        for code in Set(thisPeriod.keys).union(lastPeriod.keys) {
            out.append(LedgerQueryDelta(currency: code,
                                        delta: (thisPeriod[code] ?? 0) - (lastPeriod[code] ?? 0)))
        }
        out.sort { a, b in
            abs(a.delta) != abs(b.delta) ? abs(a.delta) > abs(b.delta) : a.currency < b.currency
        }
        return out
    }

    /// 走势要画哪一支币种。
    ///
    /// ⭐ **币种必须落定，不能「全币种」**：`monthlyNetTotals` 的币种是必填参数，
    /// 而那不是 API 洁癖 —— 一张跨币种走势图要先回答「用哪天的汇率」，那是另一件事。
    /// 落定顺序：用户点名 → 这段区间只有一种币 → 主币种在场 → 花得最多的那一支。
    /// ⛔ 不拒绝：卡上印着币种码，用户看得见答的是哪一支。
    private func trendCurrency(rows: [ReviewRow], query: LedgerQuery) -> String {
        if let picked = query.currency, !picked.isEmpty { return picked.uppercased() }
        let totals = groupedTotals(rows)
        if totals.count == 1, let only = totals.first { return only.currency }
        let home = HomeCurrency.current
        if totals.contains(where: { $0.currency == home }) { return home }
        return totals.first?.currency ?? home
    }

    /// 近 12 个自然月的逐月净额，**旧 → 新**，没有账的月给 0。
    ///
    /// ⚠️ **刻意不直接转调 `TransactionManager.monthlyNetTotals`**，理由写在这里：
    /// 那个方法把币种压进了 `#Predicate`，但没有分类/商户维 —— 而「餐饮这一年的走势」
    /// 是查动词最自然的问法之一。两条实现（有过滤走这里、无过滤转调）会长成两个口径，
    /// 所以只留一条，再用一条**会红的读者**把它钉在 `monthlyNetTotals` 上：
    /// `LedgerQueryEngineTests.trendMatchesManagerWhenUnfiltered` 在内存容器上逐点对拍。
    /// ⛔ 别把那条测试删掉 —— 它是这份实现存在的全部理由。
    private func monthlyPoints(endingIn month: Date,
                               currency: String,
                               query: LedgerQuery) -> [LedgerQueryTrendPoint] {
        let months = 12
        let lastMonth = MonthPeriod.naturalRange(of: month, calendar: calendar)
        var anchors: [Date] = [lastMonth.start]
        var cursor = lastMonth.start
        for _ in 0..<(months - 1) {
            cursor = MonthPeriod.naturalRange(of: cursor.addingTimeInterval(-1),
                                              calendar: calendar).start
            anchors.append(cursor)
        }
        anchors.reverse()
        guard let windowStart = anchors.first else { return [] }

        // 一趟 fetch（区间 = [窗口首月初, 末月末)），逐行归到自然月桶里 ——
        // 与 `monthlyNetTotals` 逐条同构（它也刻意不逐月发 N 趟）。
        var scoped = query
        scoped.currency = currency
        let rows = matchingRows(in: LedgerDateRange(start: windowStart, end: lastMonth.end), scoped)

        // 桶里存**每一笔**、出口走唯一合法的聚合口径 `MoneyRounding.displaySum`
        //（2026-08-24 R-AI 批二）。原来这里是裸 `+= row.amount`：一笔 £12.125 在走势行上
        // 按 Foundation 默认的**半偶**印成 £12.12，而同一屏的「本期合计」卡走
        // `CurrencyAmounts`（= `displaySum`）印 £12.13 —— 两张结果卡能同时出现在
        // `SmartSettingsView` 那条可滚动的多轮流水里。§7-42 宣布「全 App 零显示前不取整出口」
        // 时的凭据命令是 `grep "reduce(0, *+)"`，而这个文件 2026-08-18 才建、用的是 `+=` 形态。
        // ⚠️ ⛔ 别改成 `+= MoneyRounding.round(...)`：那样 `check-spending-basis.py` 的
        // `PLUS_EQ_AMOUNT` 记号认不出这条求和语句（实测全仓 35 → 33 条），`displaySum` 认得。
        // ⚠️ 空月份 `displaySum([]) == 0`：「没有账的月份必须出现」那条契约一个字没变。
        var buckets: [Date: [Double]] = [:]
        for anchor in anchors { buckets[anchor] = [] }
        // ⭐ D-F（R-L）：与 `TransactionManager.monthlyNetTotals` 逐字同判据 ——
        // 那条 `trendMatchesManagerWhenUnfiltered` 的逐点对拍测试要求两条实现同进同出。
        // ⚠️ 那条对拍用的是**精确 `==`**，所以取整口径两边必须同一形态、同一 commit：
        // 命令行探针实测（3000 组随机干净输入，每组 1…40 笔、值域 −500…2000 的分数）
        // `Σround(aᵢ)`（无收尾取整）与 `displaySum`（有收尾取整）**1586 组精确不等** ——
        // 印出来相同、`==` 为假。⇒ ⛔ 别一边 `+= round` 一边 `displaySum`。
        // ⭐ 顺带：`displaySum` 换求和顺序 **0/3000** 组不等，而旧的裸 `reduce(0,+)`
        // 有 **1681/3000** 组不等 —— 两条实现的遍历顺序本来就不同，这一改让那条对拍更稳。
        for row in rows where row.countsTowardSpending {
            let key = MonthPeriod.naturalRange(of: row.date, calendar: calendar).start
            buckets[key, default: []].append(row.amount)
        }
        return anchors.map {
            LedgerQueryTrendPoint(
                monthStart: $0,
                total: MoneyRounding.displaySum(buckets[$0] ?? [], times: 1, to: currency))
        }
    }
}

// MARK: - 3½. 抽取前读库的那一段（查 / 改 / 记三条抽取共用；2026-10-14 N-C1）

/// 抽取那一跳要从账本里读的几份名单（纯值，`Sendable`）。
///
/// ⭐⭐ **为什么单独一个类型、而且只在主 actor 上读**（2026-10-14，N-C1）：
/// 三条抽取（`LedgerQueryExtractor.extract` / `LedgerEditExtractor.extract` / `LedgerSentenceExtractor.extract`，
/// 外加 `LedgerSentenceExtractor.followUpMerchant`）都是**非隔离 async** —— 工程是 Swift 5、没有默认 actor 隔离，
/// 按 SE-0338 一进去就离开调用方的 actor、落到全局执行器上；而生产调用点传进来的 manager 绑的是
/// **视图的 `mainContext`**（`SmartSettingsView` 的 `@Environment(\.modelContext)` 来自 financeApp 的
/// `.modelContainer(sharedModelContainer)`；`LogSentenceIntent` 直接拿 `SharedModelContainer.shared.container.mainContext`）。
/// 改前读库那几行就在全局执行器上碰 mainContext —— 而 SwiftData 把 `ModelContext` 声明成
/// `@available(*, unavailable) Sendable`（「contexts cannot be shared across concurrency contexts」），
/// `mainContext` 本身是 `@MainActor` 的。
/// 2026-10-14 临时探针实测（自建 iOS 27.0 / 26.1 模拟器；调用方在主 actor、manager 绑 mainContext，与生产同形）：
/// 改前打在读库处的探针点，27.0 上模型可用的那一趟 9 个、26.1 上 8 个（模型那一跳抛错时补店名那条走不到读库）全部
/// `onMain=false`、读的就是 mainContext；SwiftUI `.modelContainer(c)` 之下 `@Environment(\.modelContext) === c.mainContext`
/// （证据 docs/validation/release-followup-2026-10-11/checks-and-tests-r2/n-c1-verify/）。
///
/// ⇒ 读库这一段**跳回主 actor**（`read` 是 `@MainActor`），读出纯值；其余 —— 商户名单的去重 / 归一化 / 排序、
///   模型那一跳、`resolve` —— 照旧在全局执行器上算。主线程只多付「取数」那一段（B056 量具实测，见
///   `financeTests/MerchantCandidatesCostTests.swift` 文件头）。这与全仓「取数都在主 actor 上」的既有姿势同一条
///   （`SmartSettingsView.resolveQuery` 上那块碑；`AssistantDeltaExtractor.extract` 整个是 `@MainActor`）。
/// ⭐ 三条抽取都拆成两层：带 `manager:` 的入口只做「主 actor 上读一次 → 交给带 `ledger:` 的那一层」，
///   后者签名里**没有** manager —— 全局执行器上那一段结构上碰不到 `ModelContext`。
///   ⛔ 加新的「抽取前要读库的名单」就加进 `read`，⛔ 别在带 `ledger:` 的那一层里另传一个 manager 进去。
/// ⛔ 别改成 `ModelContext(container)` 另开一个后台 context 来读：那一份看不见 mainContext 里还没存的改动，
///    而读完之后的那一步（`bulkEditPlan` / `singleEntryPlan` / 查询引擎）跑在 mainContext 上 —— 两份名单可能对不上。
/// ⛔ 也别把整个 extract 标成 `@MainActor`：`resolve` 在 3 万字输入上要秒级（B056 长输入实测），那会全压在主线程上。
struct LedgerExtractionVocabulary: Sendable {

    /// 哪一条抽取在读（决定读哪几份；也是线程读者对账用的标签）。
    enum Site: String, Sendable, CaseIterable {
        case query, edit, sentence, sentenceFollowUp
    }

    var categories: [String] = []
    var currencies: [String] = []
    var accounts: [String] = []
    /// 全表每一行的商户原串（取数序、未去重）。去重 / 归一化 / 排序是纯计算，由调用方回到全局执行器上做
    /// （`LedgerQueryExtractor.merchantCandidates(fromNames:)`）。
    var merchantNames: [String] = []

    #if DEBUG
    /// 线程读者（`financeTests/LedgerExtractionIsolationTests.swift`）的落点：每读一次库报一次
    /// 「哪条路、在不在主线程、读的是哪一份 context」。⛔ Release 里没有这一格；生产代码不许读它。
    @MainActor static var debugObserver: (@MainActor (_ site: Site, _ onMainThread: Bool, _ context: ObjectIdentifier) -> Void)?
    #endif

    /// ⭐ 抽取那一跳**唯一**的读库处（主 actor）。各条路读哪几份、按什么顺序读，与改前逐行同口径（只是挪了线程）：
    ///  · 查：分类 → 币种候选（主币种 + 最近 4 种）→ 活卡名单（储值模块开着才走全表）→ 商户原串；
    ///  · 改：分类 → 活卡名单（不看模块，碑在 `LedgerEditExtractor.extract`）→ 商户原串；
    ///  · 记：分类 → 最近 6 种币种 → 活卡名单（储值模块开着才走全表）；
    ///  · 记 · 补店名：分类（模型那一跳**之后**读，与改前同序）。
    @MainActor
    static func read(_ manager: TransactionManager, for site: Site) -> LedgerExtractionVocabulary {
        #if DEBUG
        debugObserver?(site, pthread_main_np() != 0, ObjectIdentifier(manager.context))
        #endif
        var out = LedgerExtractionVocabulary()
        out.categories = manager.getAllCategoryNames()
        switch site {
        case .query:
            out.currencies = LedgerQueryExtractor.currencyCandidates(manager)
            out.accounts = ModuleToggle.sessionCountRowVisible(manager.defaults)
                ? LedgerKindFootprint.accountNames(in: manager) : []
            out.merchantNames = LedgerQueryExtractor.merchantNames(manager)
        case .edit:
            out.accounts = LedgerKindFootprint.accountNames(in: manager)
            out.merchantNames = LedgerQueryExtractor.merchantNames(manager)
        case .sentence:
            out.currencies = manager.recentCurrencies(limit: 6)
            out.accounts = ModuleToggle.sessionCountRowVisible(manager.defaults)
                ? LedgerKindFootprint.accountNames(in: manager) : []
        case .sentenceFollowUp:
            break
        }
        return out
    }
}

// MARK: - 4. 抽参数那一跳（唯一一次模型调用）

/// 一句话 → `LedgerQuery`。
///
/// ⭐ 它做的事只有一件：把 `LedgerQuerySchema` 的 schema 挂上运行时词表、跑一次
/// **全新 session**、把原样串交给 `LedgerQueryRules.resolve` 裁定。
/// ⛔ 任何一格的 parse / 兜底 / 默认档都不在这里 —— 那些全在 `LedgerQueryRules`
/// （零 App 依赖、可被 Mac 评测台直接编译、可穷举测试）。
enum LedgerQueryExtractor {

    /// - Parameter today: `yyyy-MM-dd`。⚠️ 由调用方传（评测台要能钉死日期）。
    static func extract(utterance: String,
                        manager: TransactionManager,
                        today: String? = nil) async throws -> LedgerQuery {
        // ⭐ N-C1（2026-10-14）：读库那一段跳回主 actor（碑在 `LedgerExtractionVocabulary`）；
        //   下面那一层的签名里没有 manager —— 全局执行器上结构上碰不到 ModelContext。
        let ledger = await LedgerExtractionVocabulary.read(manager, for: .query)
        return try await extract(utterance: utterance, ledger: ledger, today: today)
    }

    /// 读完库之后的那一段（全局执行器上跑；⛔ 这里拿不到 manager，要读库就加进 `LedgerExtractionVocabulary.read`）。
    private static func extract(utterance: String,
                                ledger: LedgerExtractionVocabulary,
                                today: String?) async throws -> LedgerQuery {
        let categories = ledger.categories
        let currencies = ledger.currencies
        // ⭐ 波 3 · B3-04：活卡名单。⚠️ **储值卡模块关着就一次全表都不走**
        //   （判据与 `LedgerSentenceExtractor` / 两张表单那三处逐字同源；读在 `LedgerExtractionVocabulary.read`）。
        //   ⛔ 它**不进 `vocabulary`**：这一维只有代码先验这一条路，schema 里没有这一格
        //   （碑在 `LedgerQuery.account`）。
        let accounts = ledger.accounts
        // ⭐ 2026-09-22（AFM 3 适配批）：账本里真实存在的店名，给 `LedgerQueryRules.knownMerchantPrior`
        //   用（碑在 `LedgerQueryRules.resolve` 商户那一格上）。⛔ 它**不进 `vocabulary`**：
        //   `merchant` 那一格是自由串（`.free`），schema 与 prompt 一个字不动 —— 改一格 = golden 全量重录。
        //   ⭐ 取数在主 actor 上（`read`），去重 / 归一化 / 排序在这里（全局执行器）算。
        let merchants = merchantCandidates(fromNames: ledger.merchantNames)

        var vocabulary: [DeltaRuntimeVocabulary: [String]] = [:]
        if !categories.isEmpty { vocabulary[.category] = categories }
        if !currencies.isEmpty { vocabulary[.currency] = currencies }

        var raw: [String: String] = [:]
        // schema 为 nil 结构上不可能（两格封闭词表恒非空），但真到了那一步就
        // **只走代码先验** —— 拒绝一次模型调用好过发一个空 schema。
        if let schema = try LedgerQuerySchema.schema(vocabulary: vocabulary) {
            do {
                let session = LanguageModelSession()
                let response = try await session.respond(
                    to: LedgerQuerySchema.prompt(utterance: utterance, today: today),
                    schema: schema,
                    options: AssistantModelOptions.standard)
                raw = LedgerQuerySchema.decode(response.content)
            } catch {
                // ⚠️ 模型这一跳失败**不等于整句失败**：代码先验（`aggregatePrior` /
                //    `periodPrior`）完全可能已经认出「这个月花了多少」。
                //    所以只有**先验也一无所获**时才把错误抛上去。
                let hasPrior = LedgerQueryRules.aggregatePrior(utterance) != nil
                    || LedgerQueryRules.periodPrior(utterance) != nil
                if !hasPrior { throw FMErrorMapping.map(error) }
            }
        }
        return LedgerQueryRules.resolve(utterance: utterance, raw: raw,
                                        categories: categories, currencies: currencies,
                                        accounts: accounts, merchants: merchants)
    }

    /// 账本里出现过的商户名（去重、保留第一次见到的拼写、按归一化键排序）。
    ///
    /// ⭐ 查 / 改两条路的**同一份**名单（`LedgerEditExtractor` 也走这里），⛔ 别在那边另抄一遍。
    /// ⭐ 2026-10-14 拆成两半（N-C1）：`merchantNames`（读库，在 manager 那份 context 的隔离域里调 ——
    ///    抽取那一跳经 `LedgerExtractionVocabulary.read` 在主 actor 上调）+ `merchantCandidates(fromNames:)`
    ///    （纯计算，抽取那一跳在全局执行器上调）。这个一步到位的版本留给同一隔离域里的调用方（量具与契约读者）。
    /// ⚠️ 与 `LedgerKindFootprint.accountNames` 同一个姿势（全表一遍，`.distantPast ... .distantFuture`）：
    ///    `rangeTransactions` 那块碑上的实测数是 20k 笔 ≈ 305 ms。两次全表扫描（卡名 + 店名）是接受的代价，
    ///    ⛔ 别为了省这一遍把两份名单合成一个函数 —— 卡名单还带着储值模块的开关。
    /// ⚠️ 去重键用 `TransactionManager.normalizeMerchant`（全 App 唯一那份商户归一化），
    ///    ⛔ 别用 `merchantBuckets`：那一份会把 `Tesco Express` 并进 `Tesco` 的桶，而这里两家都要
    ///    留着（`knownMerchantPrior` 的「长名吃短名」要靠两家都在名单里才判得出）。
    static func merchantCandidates(_ manager: TransactionManager) -> [String] {
        merchantCandidates(fromNames: merchantNames(manager))
    }

    /// 全表每一行的商户原串（`rangeTransactions` 的返回序、未去重）。
    /// ⚠️ 读库：在 manager 那份 context 所在的隔离域里调（mainContext ⇒ 主 actor）。
    static func merchantNames(_ manager: TransactionManager) -> [String] {
        manager.rangeTransactions(from: .distantPast, to: .distantFuture).map(\.merchant)
    }

    /// `merchantCandidates` 的纯计算那一半：零读库、任何执行器上都能跑。
    static func merchantCandidates(fromNames names: [String]) -> [String] {
        var seen = Set<String>()
        var keyed: [(key: String, name: String)] = []
        for raw in names {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let key = TransactionManager.normalizeMerchant(name)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            keyed.append((key, name))
        }
        // ⭐ 带键排序（2026-10-14 N-C2）：键就是上面那一遍已经算好的归一化串。改前的比较器每比一次
        //   重算两遍 `normalizeMerchant`（每遍 4 次正则）—— 20 000 行 / 2 000 家的账本上光排序就 624–814 ms
        //   （2026-10-13 B056 量具，Debug / 模拟器）。去重之后每个名字的键两两不同 ⇒ 按键排序是全序，
        //   输出与旧比较器逐项相同（`MerchantCandidatesCostTests` 每一档都拿旧比较器重放对拍）。
        keyed.sort { $0.key < $1.key }
        return keyed.map(\.name)
    }

    /// 币种候选：主币种 + 最近用过的（去重、保序）。
    /// ⚠️ 主币种排第一 —— anyOf 有位置偏置（P2），把最可能的那一支放在偏置的方向上。
    static func currencyCandidates(_ manager: TransactionManager) -> [String] {
        var out: [String] = [HomeCurrency.current]
        for code in manager.recentCurrencies(limit: 4) where !out.contains(code) {
            out.append(code)
        }
        return out
    }
}
