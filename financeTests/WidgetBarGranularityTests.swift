//
//  WidgetBarGranularityTests.swift
//  financeTests
//
//  钉住 2026-09-02 那一批「widget 柱子按月 + 设置里可切按天」的四件事：
//
//   ① ⭐⭐ **月度合计只有一份算术**（`TransactionManager.monthlyNetTotals`）——
//      两个读者（分析页 hero 卡那排 12 月柱 / widget 快照写入侧）**喂同一份数据
//      必须得同一个结果**。这一条是宪章⑨「同一数据两处显示必须同口径」在这一批上的
//      会红读者：谁哪天在写入侧自己写一遍「按月分桶再求和」，它当场变红。
//      ⚠️ 分析页那一侧是 `AnalysisView.reloadMonthlyBars` 里的**一行**：
//      `manager.monthlyNetTotals(endingIn: month, currency: currency, months: 12, ...)`，
//      而 `MonthBar` 是那个 View 的 `private struct`（测试够不着）——
//      ⇒ 这里断的是「写入侧那一趟 == 分析页那一行**逐字同参**的调用」，
//         而不是再去构造一个 View。
//
//   ② **两档渲染分支**（`OverviewWidgetSnapshot.bars(for:)`）—— 两档各读各的那一格、
//      长度校验两档不同、⛔ 缺格时不许互相回落。
//
//   ③ **多币种降级**（裁定 (b)）：窗内混着第二种币 ⇒ 按月档整排不画，
//      widget 侧落到既有那句「多币种」兜底。⛔ 不拿今天这一张汇率表折 12 个月。
//      ⭐ 同批还钉住**窗沿那一对**（左闭右开）与**守卫窗 == 数据窗**
//        （2026-09-02 审查轮 P3：那段窗口加减法全仓只许有一份，见 `TransactionManager.monthWindow`）。
//
//   ④ **设置键**：默认值（存量用户第一次升级读到什么）、脏值退回、唯一写入点、
//      能力那条路（preview/apply/撤销/值域/副作用）。
//
//   ⑤ ⭐⭐⭐ **兜底那句话印不印**（2026-09-02 审查轮 P1）：判据从「读 `state`」
//      （**当期**口径）换成「读写入侧给出的理由」（**整窗**口径）。
//      两个口径中间那片空档 —— **窗内有外币、当期却是单币种** —— 改动前既不画柱子
//      也不印字，中号卡右半张一个像素都没有，而那是默认档翻成按月之后最常见的形态。
//      判据住 `OverviewWidgetSnapshot.showsMultiCurrencyNote(for:)`（两 target 共编）。
//
//  ⚠️ UserDefaults 一律**注入**（`UserDefaults(suiteName:)`）—— ⛔ 永远不碰 `.standard`。
//     唯一的例外是那条「默认读口读的是 App Group suite」的断言，它只读不写。
//  ⚠️ 零 `import FoundationModels`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 脚手架

private func makeDefaults(_ label: String = #function) -> UserDefaults {
    let suite = "WidgetBarGranularityTests.\(label).\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    return UserDefaults(suiteName: suite)!
}

@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

/// 固定「今天」——⛔ 不用 `Date()`：12 个月的窗口跨年，跑在 12 月 31 日的机器上
/// 与跑在 1 月 1 日的机器上会是两组锚点。
private let today = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 2))!

@MainActor
private func addEntry(_ manager: TransactionManager,
                      _ amount: Double,
                      _ code: String,
                      monthsAgo: Int,
                      day: Int = 15,
                      kind: LedgerEntryKind? = nil) throws {
    let calendar = Calendar.current
    let anchor = calendar.date(byAdding: .month, value: -monthsAgo, to: today)!
    var comps = calendar.dateComponents([.year, .month], from: anchor)
    comps.day = day
    comps.hour = 12
    let date = calendar.date(from: comps)!
    let tx = Transaction(amount: amount, currencyCode: code, merchant: "Fixture",
                         date: date, category: "日用")
    tx.entryKind = kind?.rawValue
    manager.context.insert(tx)
    try manager.context.save()
}

/// 落在**某个精确时刻**的一笔（窗沿那两格用它 —— `addEntry` 的日期是「某月 15 日 12:00」，
/// 卡不到 `[窗沿, 窗沿−1 秒]` 这一对）。
@MainActor
private func addEntry(_ manager: TransactionManager,
                      _ amount: Double,
                      _ code: String,
                      at date: Date) throws {
    let tx = Transaction(amount: amount, currencyCode: code, merchant: "Fixture",
                         date: date, category: "日用")
    manager.context.insert(tx)
    try manager.context.save()
}

/// 只要柱子那一半（画不出来 ⇒ nil）。
///
/// ⚠️ 2026-09-02 审查轮 P1 起 `recentMonthlySpan` 返回的是「柱子**或画不出来的理由**」
/// （`WidgetSnapshotWriter.MonthlySpan`）—— 理由要跟着进快照，widget 侧才知道该不该印
/// 那句「多币种」。既有那批断言问的仍然是「画不画」，用这个小投影压回旧形状；
/// 「理由是哪一档」由 `WidgetMonthlySpanCurrencyGuardTests` 里那两条新断言单独钉。
private func barsOf(_ span: WidgetSnapshotWriter.MonthlySpan) -> [Double]? {
    if case .bars(let values, _) = span { return values }
    return nil
}

/// 只要「这排柱子是折出来的吗」那一格（画不出来 ⇒ nil）。
/// ⚠️ 2026-09-09 起 `.bars` 带了 `approx:`（折算月柱那一批）；上面那个投影刻意把它丢掉，
/// 好让既有那批「画不画」的断言**一个字不改**，新行为由这一个投影单独钉。
private func approxOf(_ span: WidgetSnapshotWriter.MonthlySpan) -> Bool? {
    if case .bars(_, let approx) = span { return approx }
    return nil
}

// MARK: - ① 月度合计的单点（两个读者，同一份数据 ⇒ 同一个结果）

@MainActor
struct MonthlyTotalsSinglePointTests {

    /// ⭐⭐ **本批最要紧的一条**：widget 写入侧那趟月柱与分析页那排 12 月柱**同源**。
    ///
    /// 判据不是「数字看着一样」，而是「**同一个函数、同一组参数**」：
    /// 下面那句 `manager.monthlyNetTotals(endingIn:currency:months:12,calendar:)`
    /// 与 `AnalysisView.reloadMonthlyBars` 里的那一行逐字同参
    /// （那一行只是把结果 `.map` 成了 `MonthBar`，`total` 一个字节没动）。
    /// ⇒ 写入侧若哪天自己长出第二份月度合计，这条断言当场红。
    @Test("写入侧的月柱 == 分析页那一行逐字同参的 monthlyNetTotals（喂同一份数据）")
    func widgetMonthlySpanMatchesAnalysisPageArithmetic() throws {
        let manager = try makeManager()
        // 12 个月里挑 5 个月放账（其余月份必须**出现且为 0** —— 那是那个函数自己的契约）。
        try addEntry(manager, 62.40, "GBP", monthsAgo: 11)
        try addEntry(manager, 71.35, "GBP", monthsAgo: 8)
        try addEntry(manager, 10.99, "GBP", monthsAgo: 8, day: 20)
        try addEntry(manager, 128.00, "GBP", monthsAgo: 4)
        try addEntry(manager, -34.99, "GBP", monthsAgo: 1)   // 净退款月：⛔ 不许被 abs() 抹平
        try addEntry(manager, 88.00, "GBP", monthsAgo: 0)

        let mine = try #require(barsOf(WidgetSnapshotWriter.recentMonthlySpan(
            context: manager.context, manager: manager, now: today, target: "GBP")))
        // 分析页那一行（`AnalysisView.reloadMonthlyBars`）逐字同参。
        let analysis = manager.monthlyNetTotals(endingIn: today, currency: "GBP",
                                                months: 12, calendar: .current)
            .map(\.total)

        #expect(mine == analysis, "两个读者拿到了不同的月度合计：\(mine) vs \(analysis)")
        #expect(mine.count == WidgetSnapshotWriter.spanMonths)
        // 逐格核对：没有账的月份必须是 0（缺月的柱图会把「那个月没花钱」画成「那个月不存在」）。
        #expect(mine == [62.40, 0, 0, 82.34, 0, 0, 0, 128.00, 0, 0, -34.99, 88.00])
    }

    /// ⭐ **最右那根柱子就是左列那个数** —— 这正是「按月柱与『已花 · 9月』同屏不打架」
    /// 的判据（整段裁定在 `WidgetBarGranularity` 上）。
    /// 两边同一个自然月窗、同一道 `countsTowardSpending`、同一个 `displaySum` 出口。
    @Test("按月档最后一根 == 概览卡「已花」那个数（自然月 + 单币种）")
    func lastBarEqualsThisMonthTotal() throws {
        let manager = try makeManager()
        try addEntry(manager, 40.00, "GBP", monthsAgo: 0, day: 1)
        try addEntry(manager, 12.125, "GBP", monthsAgo: 0, day: 2)
        try addEntry(manager, 12.125, "GBP", monthsAgo: 0, day: 3)
        try addEntry(manager, 300.00, "GBP", monthsAgo: 0, day: 4, kind: .topUp)  // ⛔ 不计入

        let bars = try #require(barsOf(WidgetSnapshotWriter.recentMonthlySpan(
            context: manager.context, manager: manager, now: today, target: "GBP")))
        // 概览卡「已花」那一侧：`periodAmounts` → `asTotals`（同一道咽喉、同一个出口）。
        // ⚠️ 显式传自然月（`MonthPeriod.natural`）：⛔ 测试不读 `UserDefaults.standard`。
        let totals = TransactionManager.asTotals(
            manager.periodAmounts(containing: today, startDay: MonthPeriod.natural))
        let spent = try #require(totals.first { $0.currency == "GBP" }?.total)

        #expect(bars.last == spent, "最右那根柱子与「已花」对不上：\(String(describing: bars.last)) vs \(spent)")
        // 顺带钉住那一步显示基准取整（`Σ round(aᵢ)`）：12.125 两笔各自进位 ⇒ 64.26，⛔ 不是 64.25。
        #expect(bars.last == 64.26)
    }

    /// 充值这类**不计入「已花」**的行不进柱子（D-F 判据，`monthlyNetTotals` 手接的那一道）。
    /// ⚠️ 这句原来写的是「充值/借出这类」—— **2026-09-09 用户改判**之后借贷两档已经计入
    /// （碑在 `LedgerEntryKind` 文件头），借出行今天**会**进柱子。测试本体只喂 `topUp`，⛔ 不用动。
    @Test("不计入合计的行不进月柱")
    func spendingBasisIsHonoured() throws {
        let manager = try makeManager()
        try addEntry(manager, 500.00, "GBP", monthsAgo: 3, kind: .topUp)
        let bars = try #require(barsOf(WidgetSnapshotWriter.recentMonthlySpan(
            context: manager.context, manager: manager, now: today, target: "GBP")))
        #expect(bars.allSatisfy { $0 == 0 }, "充值月被画进柱子了：\(bars)")
    }
}

// MARK: - ③ 多币种降级（裁定 (b)）

@MainActor
struct WidgetMonthlySpanCurrencyGuardTests {

    /// ⭐⭐ **原来这是「裁定 (b)」的会红读者**：窗内出现第二种币 ⇒ 按月档整排不画。
    ///
    /// ⚠️⚠️ **2026-09-09 起它钉的是「没递表那条路」，⛔ 别照旧句子读它。**
    /// 那一天用户拍板推翻了「多币种窗不画」这个结论（逐字：「显示转换成主币种后的表」）——
    /// `recentMonthlySpan` 多了一个 `convertingWith:` 形参，**递了表就折算画柱**。
    /// 这条断言**一个字没改**，因为它没递表：⇒ 它今天钉的是
    /// 「**表没递进来时行为逐字节不变**」这条零回归保证，⛔ 不再是「多币种一律不画」。
    /// 新那条路由 `WidgetMonthlyConvertedSpanTests` 整个 suite 钉。
    @Test("窗内混着第二种币、且没递汇率表 ⇒ 按月档不画（⛔ 不静默少算）")
    func foreignCurrencyInWindowSuppressesBars() throws {
        let manager = try makeManager()
        try addEntry(manager, 62.40, "GBP", monthsAgo: 0)
        #expect(barsOf(WidgetSnapshotWriter.recentMonthlySpan(
            context: manager.context, manager: manager, now: today, target: "GBP")) != nil)

        // 11 个月前来一笔欧元 —— 当月仍是单币种，但**窗**不是了。
        try addEntry(manager, 39.90, "EUR", monthsAgo: 11)
        #expect(WidgetSnapshotWriter.recentMonthlySpan(
            context: manager.context, manager: manager, now: today, target: "GBP")
                == .suppressed(.multiCurrency),
                "窗里混着第二种币还在画柱子 —— 那是一排「只算了其中一种钱」的柱子")
    }

    /// 窗**外**的外币一笔都不影响（谓词的两端是窗口，⛔ 不是全表）。
    @Test("窗外的外币不影响按月档")
    func foreignCurrencyOutsideWindowIsIrrelevant() throws {
        let manager = try makeManager()
        try addEntry(manager, 62.40, "GBP", monthsAgo: 0)
        try addEntry(manager, 39.90, "EUR", monthsAgo: 14)   // 12 个月窗之外
        #expect(barsOf(WidgetSnapshotWriter.recentMonthlySpan(
            context: manager.context, manager: manager, now: today, target: "GBP")) != nil)
    }

    /// 空账本 = 单币种（一排 0）—— 与「本月还没记显示 €0」同一条约定：0 是真数据。
    @Test("空账本给一排 0，⛔ 不给 nil")
    func emptyLedgerStillDrawsZeroes() throws {
        let manager = try makeManager()
        let bars = try #require(barsOf(WidgetSnapshotWriter.recentMonthlySpan(
            context: manager.context, manager: manager, now: today, target: "GBP")))
        #expect(bars.count == WidgetSnapshotWriter.spanMonths)
        #expect(bars.allSatisfy { $0 == 0 })
    }

    /// 单币种但**不是主币种**同样不画（与按天档那道 `currencies == [target]` 逐字同判据）。
    @Test("整窗只有一种币、但不是主币种 ⇒ 不画")
    func singleNonHomeCurrencyIsStillSuppressed() throws {
        let manager = try makeManager()
        try addEntry(manager, 39.90, "EUR", monthsAgo: 0)
        // ⭐ 理由是 `.foreignOnly` 而**不是** `.multiCurrency`：窗里一笔本币都没有，
        //   而这一档最常见的形态（整窗全是 EUR）其实**只有一种钱** —— 印「多币种」是假话
        //   （widget 侧据此**不印任何字**，判据碑在 `OverviewWidgetSnapshot.BarSuppression`）。
        #expect(WidgetSnapshotWriter.recentMonthlySpan(
            context: manager.context, manager: manager, now: today, target: "GBP")
                == .suppressed(.foreignOnly))
    }

    /// ⭐⭐ **守卫窗与数据窗是同一个窗**（2026-09-02 审查轮 P3 的会红读者）。
    ///
    /// 在此之前这两个窗口端点是**两份各自算的**逐字同形拷贝：守卫那份在
    /// `recentMonthlySpan` 里、数据那份在 `monthlyNetTotals` 里。两份漂开的那一天，
    /// 守卫窗会比数据窗短 ⇒ 守卫放行、柱子里却混着第二种钱 —— 而那正是这道守卫
    /// 存在的唯一目的。今天两边都读 `TransactionManager.monthWindow`，这条钉住它。
    /// ⚠️ 断的是**端点逐秒相同**，不是「看着差不多」：数据窗的两端由
    /// `monthlyNetTotals` 返回的首/末月锚点反推（那是它真正下谓词用的那对）。
    @Test("守卫窗 == 数据窗（端点逐秒相同，⛔ 不许有第二份窗口算术）")
    func guardWindowMatchesDataWindow() throws {
        let manager = try makeManager()
        let months = WidgetSnapshotWriter.spanMonths
        let window = TransactionManager.monthWindow(endingIn: today, months: months)
        let anchors = manager.monthlyNetTotals(endingIn: today, currency: "GBP",
                                               months: months, calendar: .current)
            .map(\.monthStart)

        #expect(anchors.count == months)
        let first = try #require(anchors.first)
        let last = try #require(anchors.last)
        #expect(window.start == first, "守卫窗的左端比数据窗的首月锚点晚/早了")
        #expect(window.end == TransactionManager.monthRange(of: last).end,
                "守卫窗的右端与数据窗的末月末不是同一秒")
    }

    /// ⭐ **窗沿那一对**（`[lower, upper)` 是左闭右开，所以首日 00:00 在窗内）。
    /// 既有那两条边界断言一条用 `monthsAgo: 11`（窗内深处）、一条用 `monthsAgo: 14`
    /// （离窗沿 3 个月），窗沿本身一格没人踩过。
    @Test("外币恰好落在窗沿首日 00:00 ⇒ 在窗内，不画；再往前 1 秒 ⇒ 在窗外，照画")
    func windowEdgeIsHalfOpen() throws {
        let manager = try makeManager()
        try addEntry(manager, 62.40, "GBP", monthsAgo: 0)
        let window = TransactionManager.monthWindow(endingIn: today,
                                                    months: WidgetSnapshotWriter.spanMonths)

        // 窗沿前 1 秒：窗外，一笔外币也不影响。
        try addEntry(manager, 39.90, "EUR", at: window.start.addingTimeInterval(-1))
        #expect(barsOf(WidgetSnapshotWriter.recentMonthlySpan(
            context: manager.context, manager: manager, now: today, target: "GBP")) != nil,
                "窗沿前 1 秒的外币把柱子挡掉了 —— 那一笔在窗外")

        // 窗沿那一刻：窗内（`$0.date >= lower`），整排不画。
        try addEntry(manager, 39.90, "EUR", at: window.start)
        #expect(WidgetSnapshotWriter.recentMonthlySpan(
            context: manager.context, manager: manager, now: today, target: "GBP")
                == .suppressed(.multiCurrency),
                "窗沿首日 00:00 那一笔外币被漏掉了 —— 那道谓词是左闭的")
    }

    /// 空账本不是「被守卫挡住」，是**真的画得出来**（一排 0）——
    /// ⛔ 别让那两趟 count 把「没有账」也说成一个理由。
    @Test("空账本给柱子（不是 suppressed），⛔ 理由那一格留空")
    func emptyLedgerIsNotSuppressed() throws {
        let manager = try makeManager()
        let span = WidgetSnapshotWriter.recentMonthlySpan(
            context: manager.context, manager: manager, now: today, target: "GBP")
        #expect(barsOf(span)?.count == WidgetSnapshotWriter.spanMonths)
        if case .suppressed = span { Issue.record("空账本被当成了「画不出来」") }
    }
}

// MARK: - ③′ 折算月柱（2026-09-09 用户拍板：「显示转换成主币种后的表」）

/// ⭐⭐⭐ **这个 suite 钉的是一条推翻了旧裁定的新裁定，⛔ 别把它删回去。**
///
/// 旧裁定（2026-09-02）：多币种窗按月档整排不画，widget 右列落到「多币种」三个字，
/// 理由是「这台设备上没有历史汇率，拿今天这一张表折 12 个月 = 每根柱静默混着汇率漂移」。
/// **用户 2026-09-09 亲手推翻了那个结论** —— 他指着实拍的那一格（左列 `≈ €166,87`、
/// 右半张卡整片空白只剩「Multi-currency」）说：这个要修，**显示转换成主币种后的表**。
///
/// ⚠️ 被推翻的**只有「不画」这个结论**，旧裁定列的两条事实一个字没变：
/// ① 仓里没有历史汇率（`ExchangeRateService` 只缓存一张表、一个 day）；
/// ② 这条写入路径绝不打网。
/// ⇒ 于是这排柱子确实是**恒定汇率**折出来的。改的是「静默」二字：屏幕上那排柱子按宪章⑨
///   带一枚 `≈`（判据 `OverviewWidgetSnapshot.barsNeedApproxMark`，下面 ④′ 那个 suite 钉）。
///
/// 本 suite 逐条钉的东西（每一条都对应一种真会撒谎的坏法）：
/// · 递了表就折 / 没递表逐字节退回原判（零回归的结构性保证）；
/// · **全有或全无** —— 任一计入行折不动 ⇒ 整排作废（静默少算钱比不画糟得多）；
/// · 不计入合计的行在**折算之前**跳过（一笔折不动的外币充值不该拖没整排）；
/// · **没有账的月份仍然出现**（0，⛔ 不是缺月）；
/// · 折算路与单币种路**共用同一份分桶**（喂同一批单币种行 ⇒ 逐格相同）。
@MainActor
struct WidgetMonthlyConvertedSpanTests {

    /// 1 GBP = 2 EUR ⇒ 1 EUR = 0.5 GBP（`ExchangeRateTable.rate` 的交叉三角）。
    /// ⚠️ 走 `sanitized`（建表唯一入口，⛔ 不用 memberwise 绕过脏码筛选），
    /// 与 `WidgetConvertedSpanTests` 那份夹具逐字同款 —— 两条折算路本来就该同口径。
    private let table = ExchangeRateTable.sanitized(base: "GBP",
                                                    day: "2026-09-09",
                                                    quoteDate: nil,
                                                    rawRates: ["EUR": 2.0])

    private func span(_ manager: TransactionManager,
                      _ rateTable: ExchangeRateTable?) -> WidgetSnapshotWriter.MonthlySpan {
        WidgetSnapshotWriter.recentMonthlySpan(context: manager.context, manager: manager,
                                               now: today, target: "GBP",
                                               convertingWith: rateTable)
    }

    /// ⭐⭐ **本 suite 最要紧的一条**：用户指着的那一格从「三个字」变成「一排柱子」。
    @Test("窗内混着外币 + 递了表 ⇒ 画折算柱，且自陈 approx")
    func mixedWindowDrawsConvertedBars() throws {
        let manager = try makeManager()
        try addEntry(manager, 62.40, "GBP", monthsAgo: 0)
        try addEntry(manager, 39.90, "EUR", monthsAgo: 11)

        let bars = try #require(barsOf(span(manager, table)), "递了表还在退回「多币种」")
        #expect(bars.count == WidgetSnapshotWriter.spanMonths)
        // 39.90 EUR × 0.5 = 19.95 GBP（最早那一格）；本月那一格是原币直通的 62.40。
        #expect(bars.first == 19.95)
        #expect(bars.last == 62.40)
        // 中间十个月一笔账都没有 ⇒ **必须出现**，而且是 0（⛔ 不是缺月）。
        #expect(bars.dropFirst().dropLast().allSatisfy { $0 == 0 })
        #expect(approxOf(span(manager, table)) == true)
    }

    /// ⭐ **零回归的结构性保证**：不递表 = 2026-09-09 之前逐字节相同。
    @Test("同一批数据不递表 ⇒ 逐字退回改动前（.suppressed(.multiCurrency)）")
    func withoutTableBehaviourIsUnchanged() throws {
        let manager = try makeManager()
        try addEntry(manager, 62.40, "GBP", monthsAgo: 0)
        try addEntry(manager, 39.90, "EUR", monthsAgo: 11)
        #expect(span(manager, nil) == .suppressed(.multiCurrency))
    }

    /// ⭐⭐ **全有或全无**：表里查不到那一对 ⇒ 整排作废，⛔ 不许少算那一笔。
    @Test("任一计入行折不动 ⇒ 整排不画，退回既有那句「多币种」")
    func missingRateKillsTheWholeSpan() throws {
        let manager = try makeManager()
        try addEntry(manager, 62.40, "GBP", monthsAgo: 0)
        try addEntry(manager, 39.90, "EUR", monthsAgo: 11)
        try addEntry(manager, 1200, "JPY", monthsAgo: 5)   // 表里只有 EUR 一对
        #expect(span(manager, table) == .suppressed(.multiCurrency),
                "有一笔折不动，柱子却画出来了 —— 那是一排静默少算了钱的柱子")
    }

    /// 不计入合计的行在**折算之前**就跳过（顺序在这里是语义）——
    /// 一笔折不动的外币充值不该把整排柱子拖没（与按天档那条碑逐字同款）。
    @Test("折不动的外币充值不拖没整排（判据在折算之前手接）")
    func nonCountingRowsAreSkippedBeforeConversion() throws {
        let manager = try makeManager()
        try addEntry(manager, 62.40, "GBP", monthsAgo: 0)
        try addEntry(manager, 39.90, "EUR", monthsAgo: 11)
        try addEntry(manager, 5000, "JPY", monthsAgo: 3, kind: .topUp)   // 折不动、但不计入

        let bars = try #require(barsOf(span(manager, table)),
                                "一笔不计入合计的行把整排柱子拖没了")
        #expect(bars.first == 19.95)
        #expect(bars.last == 62.40)
        // 那笔充值既没进桶、也没作废整排。
        #expect(bars.filter { $0 != 0 }.count == 2)
    }

    /// ⭐ D-F（R-L）：**计入**合计的外币行照旧进桶（上一条的阴性对照 ——
    /// ⛔ 别把「跳过不计入行」实现成「跳过所有外币行」）。
    @Test("计入合计的外币行照旧折算进桶")
    func countingForeignRowsStillLand() throws {
        let manager = try makeManager()
        try addEntry(manager, 10, "EUR", monthsAgo: 0)     // → 5.00 GBP
        try addEntry(manager, 3, "GBP", monthsAgo: 0)      // 原币直通
        let bars = try #require(barsOf(span(manager, table)))
        #expect(bars.last == 8)
    }

    /// 单币种窗**递了表也走原路**：零折算、零取整，`approx` 自陈 false。
    /// ⇒ 「单币种窗与改动前逐字节相同」这条是**结构性**的，不靠调用方不递表。
    @Test("单币种窗递了表也走原路（approx == false）")
    func singleCurrencyWindowIgnoresTheTable() throws {
        let manager = try makeManager()
        try addEntry(manager, 62.40, "GBP", monthsAgo: 0)
        try addEntry(manager, 82.34, "GBP", monthsAgo: 3)
        #expect(approxOf(span(manager, table)) == false)
        #expect(barsOf(span(manager, table)) == barsOf(span(manager, nil)))
    }

    /// ⭐⭐ **两条路共用同一份分桶算术**（`TransactionManager.monthlyBuckets`）：
    /// 喂一批**全是主币种**的行，折算路与单币种路必须逐格相同 ——
    /// 谁哪天在折算那一侧另写一遍「按月分桶再求和」，这条当场红。
    @Test("折算路 == 单币种路（喂同一批主币种行，逐格相同）")
    func bothPathsShareTheSameBucketArithmetic() throws {
        let manager = try makeManager()
        try addEntry(manager, 12.125, "GBP", monthsAgo: 0)
        try addEntry(manager, 12.125, "GBP", monthsAgo: 0)
        try addEntry(manager, -34.99, "GBP", monthsAgo: 1)
        try addEntry(manager, 128.00, "GBP", monthsAgo: 4)

        let plain = manager.monthlyNetTotals(endingIn: today, currency: "GBP",
                                             months: WidgetSnapshotWriter.spanMonths).map(\.total)
        let converted = try #require(manager.monthlyConvertedTotals(
            endingIn: today, target: "GBP", table: table,
            months: WidgetSnapshotWriter.spanMonths))
            .bars.map(\.total)
        #expect(plain == converted)
        // 顺带钉住那条「逐笔取整再求和」的出口：12.125 × 2 = 24.26，⛔ 不是 24.25。
        #expect(converted.last == 24.26)
    }

    /// 折算落地那一步与账单页日头**同源**：同一个 `TransactionRowView.rowValue` +
    /// 逐笔取整 —— 于是同一批行喂给按天档那条路，当天那一格的数必须对得上。
    @Test("折算落地口径 == 按天档那条路（同一批行、同一天）")
    func landingMatchesTheDailyPath() throws {
        let manager = try makeManager()
        try addEntry(manager, 10, "EUR", monthsAgo: 0)
        try addEntry(manager, 3, "GBP", monthsAgo: 0)
        let month = try #require(barsOf(span(manager, table))).last

        let rows = try manager.context.fetch(FetchDescriptor<Transaction>())
            .map { (row: Transaction) -> (date: Date, amount: Double,
                                          currency: String, counts: Bool) in
                (date: row.date, amount: row.amount,
                 currency: row.currencyCode, counts: row.countsTowardSpending)
            }
        // 按天档那条路的窗是**滚动 7 天**，而夹具那两笔都落在「本月 15 日」——
        // 拿那一天当「现在」，两条路看的就是同一批行。
        let daily = try #require(WidgetSnapshotWriter.convertedDailySpan(
            rows: rows, target: "GBP", table: table, now: rows[0].date))
        #expect(month == daily.days.reduce(0, +))
    }

    /// 窗**外**的外币在折算路上同样不相干（谓词两端仍是那个窗）。
    @Test("窗外的外币不进折算路")
    func foreignOutsideWindowIsStillIrrelevant() throws {
        let manager = try makeManager()
        try addEntry(manager, 62.40, "GBP", monthsAgo: 0)
        try addEntry(manager, 39.90, "EUR", monthsAgo: 14)
        // 窗内只有 GBP ⇒ 连折算路都不该走（approx == false）。
        #expect(approxOf(span(manager, table)) == false)
        #expect(barsOf(span(manager, table))?.last == 62.40)
    }

    /// 整窗一笔本币都没有、但折得动 ⇒ 函数本身照样折。
    /// ⚠️⚠️ **这一档在真机上看不看得见柱子，取决于当期有没有账**（2026-09-09 审查轮订正 ——
    /// 这里原来写的是无条件的「仍然看不见」，那句话对下面那一半是假的）：
    /// · 当期有账（`.single`，左列印 €……）⇒ 闸门 `heroPrintsHomeCurrency` 在调用点把表拦下 ⇒ 看不见；
    /// · 当期没账（`.empty`，左列印 `£0` = 主币种）⇒ 闸门开着 ⇒ **看得见**（12 根柱 + 一枚 ≈）。
    /// 这条断言钉的仍然是「函数与闸门是两件事」，闸门那两半由
    /// `WidgetConvertedBarsApproxTests.heroCurrencyGateMatchesPrimaryTextBranches` 钉。
    @Test("整窗全外币 + 递表 ⇒ 函数折得动（闸门另在调用点）")
    func foreignOnlyWindowConvertsWhenHandedATable() throws {
        let manager = try makeManager()
        try addEntry(manager, 39.90, "EUR", monthsAgo: 0)
        #expect(barsOf(span(manager, table))?.last == 19.95)
        // 不递表时它照旧是 `.foreignOnly`（widget 侧不印任何字）。
        #expect(span(manager, nil) == .suppressed(.foreignOnly))
    }

    /// ⭐⭐ **窗内唯一的外币是「不计入」行 ⇒ 柱子一分钱都没折过，`approx` 必须是 false**
    /// （2026-09-09 审查轮打出来的真行为项）。
    ///
    /// 病灶的形状：守卫那趟 `fetchCount` 数的是**全部行**（刻意的 —— 一笔外币充值同样让
    /// 「一种钱」这句话不成立），而折算那一趟按 `countsTowardSpending` 筛，于是这一档
    /// **走进了折算路、却一笔都没折**。改动前那一版把 `approx` 写死成 `true` ⇒
    /// 屏幕上会给一排**原币精确值**盖一枚 `≈`，那是撤回一个从没做出的承诺（宪章⑨）。
    @Test("窗内唯一的外币是不计入行 ⇒ 柱子精确，⛔ 不许盖 ≈")
    func untouchedWindowIsNotMarkedApproximate() throws {
        let manager = try makeManager()
        try addEntry(manager, 62.40, "GBP", monthsAgo: 0)
        try addEntry(manager, 82.34, "GBP", monthsAgo: 3)
        // 唯一那笔外币是储值卡充值 —— 它让守卫命中（窗内有外币），却不进桶。
        try addEntry(manager, 5000, "JPY", monthsAgo: 5, kind: .topUp)

        let s = span(manager, table)
        let bars = try #require(barsOf(s), "走进折算路却没画出柱子")
        #expect(approxOf(s) == false, "一笔都没折过，却自陈近似 —— 屏幕上会多一枚假 ≈")
        // 与单币种路逐格相同（那笔充值两条路都不进桶）。
        #expect(bars == manager.monthlyNetTotals(endingIn: today, currency: "GBP",
                                                 months: WidgetSnapshotWriter.spanMonths)
                                .map(\.total))
    }

    /// ⭐ 阴性对照：同一个窗里**再加一笔计入的外币** ⇒ 真的折了 ⇒ `approx` 翻回 true。
    /// ⛔ 少了这一条，上面那条可以被「把 `approx` 写死成 false」空转过去。
    @Test("同一窗里补一笔计入的外币 ⇒ approx 翻回 true")
    func countingForeignRowFlipsApproxBack() throws {
        let manager = try makeManager()
        try addEntry(manager, 62.40, "GBP", monthsAgo: 0)
        try addEntry(manager, 5000, "JPY", monthsAgo: 5, kind: .topUp)
        #expect(approxOf(span(manager, table)) == false)

        try addEntry(manager, 39.90, "EUR", monthsAgo: 7)   // 计入、且真要折
        #expect(approxOf(span(manager, table)) == true)
    }

    /// ⭐⭐ **折算路的「计入」判据是**转调** `countsTowardSpending`，⛔ 不是写死的档位表**
    /// （2026-09-09 补，起因是同日**另一个并行批**把 `loanOut`/`loanRepay` 从「不计入」
    /// 改判成「计入」—— 那一批之后不计入的从 5 档变 3 档）。
    /// ⚠️ **今天只剩 2 档**（`topUp` / `savingsDeposit`）：2026-09-12 用户又把
    /// `reimbursable` 一起翻了过来（`LedgerEntryKind` 文件头）。上面那个「3 档」
    /// 是 2026-09-09 那一批的存量数，⛔ 别 grep 到它就以为今天还有三档。
    ///
    /// ⚠️⚠️ **这条断言刻意对改判方向中立**：它**不写死**借出今天计不计入，而是**现问那个唯一判据**
    /// （`LedgerEntryKind.loanOut.countsTowardSpending`）再算期望值。⇒ 用户哪天再把它改回去，
    /// 这条照样绿；而谁哪天在折算路上写死一张档位表（`entryKind != "topUp"` 那种），它当场红。
    /// ⛔ **别把它改成写死 `== 67.40` 的形状** —— 那就退化成了「今天这一档的快照」，
    /// 下一次改判它会假红，而假红的下场是被人顺手删掉。
    @Test("折算路的计入判据转调 countsTowardSpending（⛔ 不是写死的档位表）")
    func convertedPathDelegatesSpendingBasis() throws {
        let manager = try makeManager()
        try addEntry(manager, 62.40, "GBP", monthsAgo: 0)
        // 借出那一档是「会随用户改判翻面」的那一档 —— 正因为会翻面，它才是这条断言的载体。
        try addEntry(manager, 10, "EUR", monthsAgo: 3, kind: .loanOut)   // 折算后 = 5.00 GBP

        let span = try #require(manager.monthlyConvertedTotals(
            endingIn: today, target: "GBP", table: table,
            months: WidgetSnapshotWriter.spanMonths))
        let landed = span.bars.map(\.total).reduce(0, +)
        // ⛔ 现问判据，不写死答案。
        let expected = 62.40 + (LedgerEntryKind.loanOut.countsTowardSpending ? 5.0 : 0)
        #expect(abs(landed - expected) < 0.001)
        // 那一笔是外币 ⇒ 计入时它真的折过；不计入时窗里就没有外币可折。
        #expect(span.converted == LedgerEntryKind.loanOut.countsTowardSpending)
    }

    /// 窗**外**的行不进折算桶（`monthlyConvertedTotals` 自己那道窗谓词的读者 ——
    /// 2026-09-09 审查轮指出它此前零读者：既有那条「窗外外币不相干」根本没走到折算路）。
    @Test("折算路自己的窗谓词：窗外的行一分钱都不进桶")
    func convertedPathHonoursItsOwnWindow() throws {
        let manager = try makeManager()
        try addEntry(manager, 10, "EUR", monthsAgo: 0)      // → 5.00 GBP
        try addEntry(manager, 999, "EUR", monthsAgo: 14)    // 12 个月窗之外

        let span = try #require(manager.monthlyConvertedTotals(
            endingIn: today, target: "GBP", table: table,
            months: WidgetSnapshotWriter.spanMonths))
        #expect(span.bars.count == WidgetSnapshotWriter.spanMonths)
        #expect(span.bars.last?.total == 5)
        // 窗外那笔 999 EUR（= 499.50 GBP）一分钱都没漏进来。
        #expect(span.bars.map(\.total).reduce(0, +) == 5)
    }
}

// MARK: - ② 两档渲染分支（`bars(for:)`）

struct WidgetBarSelectionTests {

    private func snapshot(last7Days: [Double]?,
                          recentMonths: [Double]?,
                          state: OverviewWidgetSnapshot.DisplayState = .single,
                          barSuppression: OverviewWidgetSnapshot.BarSuppression? = nil)
    -> OverviewWidgetSnapshot {
        OverviewWidgetSnapshot(
            monthStart: Date(timeIntervalSince1970: 1_756_684_800),
            monthEnd: Date(timeIntervalSince1970: 1_759_276_800),
            writtenAt: Date(timeIntervalSince1970: 1_756_800_000),
            language: "zh-Hans", displayCurrency: "GBP", state: state,
            totals: [.init(currency: "GBP", total: 80)],
            convertedTotal: nil, rateDay: nil, txCount: 3, ledgerTxCount: 19,
            last7Days: last7Days, previousSameSpanTotal: nil, monthlyBudget: nil,
            periodLabel: nil, savingsGoalLine: nil, outstandingClaimCount: nil,
            recentMonths: recentMonths, barSuppression: barSuppression)
    }

    private let sevenDays: [Double] = [1, 2, 3, 4, 5, 6, 7]
    private let twelveMonths: [Double] = (1...12).map(Double.init)

    @Test("两档各读各的那一格")
    func eachGranularityReadsItsOwnField() {
        let s = snapshot(last7Days: sevenDays, recentMonths: twelveMonths)
        #expect(s.bars(for: .monthly) == twelveMonths)
        #expect(s.bars(for: .daily) == sevenDays)
    }

    /// ⭐⭐ **⛔ 不许互相回落** —— 拿另一个口径的形状冒充这一档，屏幕上一个字都看不出来（宪章⑨）。
    /// 这一条同时就是「存量用户第一次升级」那一格：老快照（v≤6）没有 `recentMonths`，
    /// 默认档（按月）下右列**先空着**，等下一次 `WidgetSnapshotWriter.refresh` 才长出来。
    @Test("缺自己那一格时不画，⛔ 不回落到另一档")
    func missingFieldNeverFallsBack() {
        let onlyDays = snapshot(last7Days: sevenDays, recentMonths: nil)      // = 升级前的老快照
        #expect(onlyDays.bars(for: .monthly) == nil)
        #expect(onlyDays.bars(for: .daily) == sevenDays)

        let onlyMonths = snapshot(last7Days: nil, recentMonths: twelveMonths)
        #expect(onlyMonths.bars(for: .daily) == nil)
        #expect(onlyMonths.bars(for: .monthly) == twelveMonths)
    }

    /// ⭐ 长度校验**两档不同，这是判据不是疏忽**：
    /// 按天档那个 7 是**口径的一部分**（「近 7 天」），按月档的 N 是一个**版式常量**
    /// （按中号卡宽实测定的）—— 拿新常量去卡老快照等于让一次纯版式调整把柱子清空。
    @Test("按天档卡死 7 根；按月档只要非空")
    func lengthRulesDifferPerGranularity() {
        #expect(snapshot(last7Days: [1, 2, 3], recentMonths: nil).bars(for: .daily) == nil)
        #expect(snapshot(last7Days: sevenDays, recentMonths: nil).bars(for: .daily) != nil)

        #expect(snapshot(last7Days: nil, recentMonths: []).bars(for: .monthly) == nil)
        // 根数与今天的 `spanMonths` 不同也照画（老快照）。
        #expect(snapshot(last7Days: nil, recentMonths: [1, 2, 3]).bars(for: .monthly) == [1, 2, 3])
    }

    /// 老快照（v6 的 JSON，压根没有 `recentMonths` 这个键）解得出来，且那一格是 nil。
    @Test("v6 老快照解得出，recentMonths = nil")
    func legacySnapshotDecodes() throws {
        let data = Data("""
        {"version":6,"monthStart":757382400,"monthEnd":760060800,"writtenAt":757382400,
         "language":"zh-Hans","displayCurrency":"GBP","state":"single",
         "totals":[{"currency":"GBP","total":80}],"txCount":3,"ledgerTxCount":19,
         "last7Days":[1,2,3,4,5,6,7]}
        """.utf8)
        let s = try JSONDecoder().decode(OverviewWidgetSnapshot.self, from: data)
        #expect(s.recentMonths == nil)
        #expect(s.bars(for: .monthly) == nil)
        #expect(s.bars(for: .daily) == [1, 2, 3, 4, 5, 6, 7])
    }

    /// 画廊那份样例**两格都填**（它的读者是「用户还没见过那颗设置」的画廊）。
    /// ⚠️ 并且最后一根月柱 == `totals` 里那个数（样例自己也要守「最右那根 = 左列那个数」）。
    @Test("画廊样例两档都画得出来，且最后一根 == 样例的本月合计")
    func sampleCoversBothGranularities() {
        let sample = OverviewWidgetSnapshot.sample
        #expect(sample.bars(for: .monthly)?.count == WidgetSnapshotWriter.spanMonths)
        #expect(sample.bars(for: .daily)?.count == 7)
        #expect(sample.recentMonths?.last == sample.totals.first?.total)
    }

    // MARK: - ⑤ 兜底那句话印不印（2026-09-02 审查轮 P1 的会红读者）

    /// ⭐⭐⭐ **P1 本体**：窗内有外币、**当期却是单币种**（`state == .single`）。
    ///
    /// 改动前这一格既画不出柱子、也印不出那句话 —— 中号卡右半张一个像素都没有，
    /// 而按月档成为默认档之后它是最常见的形态（主币种 GBP、10 个月前一笔 EUR、
    /// 此后全是 GBP，最长持续到那笔外币滑出 12 个月窗）。
    /// 判据从「读 `state`（当期口径）」换成「读写入侧给的理由（整窗口径）」。
    @Test("窗内多币种 + 当期单币种 ⇒ 印那句「多币种」（P1：改动前这里整块空白）")
    func windowMultiCurrencyWithSinglePeriodStillPrintsTheNote() {
        let s = snapshot(last7Days: nil, recentMonths: nil,
                         state: .single, barSuppression: .multiCurrency)
        #expect(s.bars(for: .monthly) == nil)
        #expect(s.showsMultiCurrencyNote(for: .monthly))
    }

    /// ⭐ **整窗只有一种非主币种 ⇒ 什么都不印**（⛔ 别把它也说成「多币种」：
    /// 那个窗里只有一种钱，印出来是假话 —— 宪章⑨）。如实记：这一档右列**空着**，
    /// 与改动前逐字节相同，是**已知**状态不是漏。
    @Test("整窗单一外币 ⇒ 不画也不印字（⛔ 不许说成「多币种」）")
    func foreignOnlyPrintsNothing() {
        let s = snapshot(last7Days: nil, recentMonths: nil,
                         state: .single, barSuppression: .foreignOnly)
        #expect(s.bars(for: .monthly) == nil)
        #expect(!s.showsMultiCurrencyNote(for: .monthly))
    }

    /// ⭐ **升级空窗那一档刻意不印字**：老快照（v≤7）没有理由那一格，
    /// 单币种账本 `state == .single` ⇒ 右列空着，等下一次 refresh 长出柱子。
    /// ⚠️ 同一格里 `.stacked` / `.converted` 仍然印 —— 那是**改动前那条老判据**，
    /// 这条断言钉的就是「老快照的行为一个字没变」。
    @Test("老快照没有理由那一格 ⇒ 逐字退回改动前那条 state 判据")
    func legacySnapshotFallsBackToStateRule() {
        #expect(!snapshot(last7Days: nil, recentMonths: nil, state: .single)
            .showsMultiCurrencyNote(for: .monthly))
        #expect(snapshot(last7Days: nil, recentMonths: nil, state: .stacked)
            .showsMultiCurrencyNote(for: .monthly))
        #expect(snapshot(last7Days: nil, recentMonths: nil, state: .converted)
            .showsMultiCurrencyNote(for: .monthly))
        #expect(!snapshot(last7Days: nil, recentMonths: nil, state: .empty)
            .showsMultiCurrencyNote(for: .monthly))
    }

    /// 兜底就是兜底：**柱子画得出来时那句话一个字都不印**（⛔ 不与柱子同框）。
    @Test("画得出柱子时不印兜底句（哪怕理由那一格被填过）")
    func noteNeverSharesTheColumnWithBars() {
        let s = snapshot(last7Days: sevenDays, recentMonths: twelveMonths,
                         state: .stacked, barSuppression: .multiCurrency)
        #expect(!s.showsMultiCurrencyNote(for: .monthly))
        #expect(!s.showsMultiCurrencyNote(for: .daily))
    }

    /// ⭐⭐ **按月那趟的理由⛔ 不许回答按天档的问题**：`barSuppression` 描述的是
    /// 近 12 个自然月那个窗，而按天档问的是滚动 14 天 —— 一年里混着两种钱
    /// 不等于最近两周也混着（过度声称同样是说谎）。
    /// ⇒ 按天档在这里**逐字走改动前那条老判据**（本批对它一个字没动）。
    @Test("按天档不吃按月档的理由（窗口不同，⛔ 别过度声称）")
    func dailyGranularityIgnoresMonthlyReason() {
        // 理由说「那一年里混着两种钱」，但当期是单币种 ⇒ 按天档照旧不印。
        #expect(!snapshot(last7Days: nil, recentMonths: nil,
                          state: .single, barSuppression: .multiCurrency)
            .showsMultiCurrencyNote(for: .daily))
        // 当期就是多币种 ⇒ 按天档照旧印（老判据）。
        #expect(snapshot(last7Days: nil, recentMonths: nil,
                         state: .stacked, barSuppression: .multiCurrency)
            .showsMultiCurrencyNote(for: .daily))
    }

    /// 理由那一格要编得出也解得回（v8）；⛔ 认不出的脏值解成 nil，
    /// **别把整份快照抛掉** —— 那会让 widget 退回占位态，而这一格只决定印不印一句话。
    @Test("v8 理由那一格往返；脏值解成 nil 而不是让整份快照作废")
    func suppressionRoundTripsAndToleratesDirtyValues() throws {
        for reason in [OverviewWidgetSnapshot.BarSuppression.multiCurrency, .foreignOnly] {
            let s = snapshot(last7Days: nil, recentMonths: nil, barSuppression: reason)
            let back = try JSONDecoder().decode(OverviewWidgetSnapshot.self,
                                                from: try JSONEncoder().encode(s))
            #expect(back.barSuppression == reason)
        }
        let dirty = Data("""
        {"version":8,"monthStart":757382400,"monthEnd":760060800,"writtenAt":757382400,
         "language":"zh-Hans","displayCurrency":"GBP","state":"stacked",
         "totals":[{"currency":"GBP","total":80}],"txCount":3,"ledgerTxCount":19,
         "barSuppression":"someFutureReason"}
        """.utf8)
        let decoded = try JSONDecoder().decode(OverviewWidgetSnapshot.self, from: dirty)
        #expect(decoded.barSuppression == nil)
        // 脏值 ⇒ 退回老判据（这份是 `.stacked`，所以照印）。
        #expect(decoded.showsMultiCurrencyNote(for: .monthly))
    }
}

// MARK: - ④′ 折算柱那枚 ≈ 与它的闸门（2026-09-09）

/// ⭐⭐⭐ **这个 suite 钉的是宪章⑨在 widget 上唯一的落点，⛔ 别把它删掉。**
///
/// 宪章⑨「折算值默认必带 ≈」在 App 内还有第二个载体（那句「按 X 日汇率折算」的口径句），
/// **在 widget 上没有** —— `rateDay` 那一格进了快照，但 widget 侧一个渲染点都没读它。
/// ⇒ 一排折算出来的柱子若不带记号，「这是折出来的」这件事在那张卡上一个像素都没有。
/// 判据因此必须住在**两 target 共编**的这一侧（widget 那个 `private var` 单测够不着）。
struct WidgetConvertedBarsApproxTests {

    private func snapshot(state: OverviewWidgetSnapshot.DisplayState = .single,
                          totals: [OverviewWidgetSnapshot.CurrencyTotal]
                              = [.init(currency: "GBP", total: 80)],
                          recentMonths: [Double]? = [1, 2, 3],
                          last7Days: [Double]? = nil,
                          barsApprox: Bool? = nil) -> OverviewWidgetSnapshot {
        OverviewWidgetSnapshot(
            monthStart: Date(timeIntervalSince1970: 1_756_684_800),
            monthEnd: Date(timeIntervalSince1970: 1_759_276_800),
            writtenAt: Date(timeIntervalSince1970: 1_756_800_000),
            language: "zh-Hans", displayCurrency: "GBP", state: state,
            totals: totals,
            convertedTotal: nil, rateDay: nil, txCount: 3, ledgerTxCount: 19,
            last7Days: last7Days, previousSameSpanTotal: nil, monthlyBudget: nil,
            periodLabel: nil, savingsGoalLine: nil, outstandingClaimCount: nil,
            recentMonths: recentMonths, barSuppression: nil, barsApprox: barsApprox)
    }

    /// 折出来的柱子 + 左列没有 ≈ ⇒ 右列自己带一枚。
    @Test("折算柱 + 左列没 ≈ ⇒ 右列印 ≈")
    func convertedBarsCarryTheirOwnMark() {
        #expect(snapshot(state: .single, barsApprox: true).barsNeedApproxMark(for: .monthly))
        #expect(snapshot(state: .empty, barsApprox: true).barsNeedApproxMark(for: .monthly))
    }

    /// ⭐ **`.converted` 档不印** —— 左列已经是「≈ 合计」，同屏第二枚是把一句话说两遍。
    /// 这一档的右列与 2026-09-09 之前逐字节相同。
    @Test("折算档（左列已印 ≈）⇒ 右列不重复印")
    func convertedStateDoesNotDoubleMark() {
        #expect(!snapshot(state: .converted, barsApprox: true).barsNeedApproxMark(for: .monthly))
    }

    /// 精确柱（单币种路）与**老快照**（v≤8，那一格 nil = 不知道）都不印。
    @Test("精确柱 / 老快照 ⇒ 不印 ≈")
    func exactAndLegacyBarsCarryNoMark() {
        #expect(!snapshot(barsApprox: false).barsNeedApproxMark(for: .monthly))
        #expect(!snapshot(barsApprox: nil).barsNeedApproxMark(for: .monthly))
    }

    /// 柱子压根画不出来时不印（记号是柱子的属性，不是卡的属性）。
    @Test("没有柱子 ⇒ 不印 ≈")
    func noBarsNoMark() {
        #expect(!snapshot(recentMonths: nil, barsApprox: true).barsNeedApproxMark(for: .monthly))
    }

    /// ⭐⭐ **按天档恒不印**：`barsApprox` 描述的是按月档那一趟折没折过，
    /// 按天档是另一个窗、另一条路（它的 ≈ 由左列承载）—— 拿前者答后者是过度声称。
    @Test("按天档恒不印 ≈（两个窗、两条路，⛔ 别串档）")
    func dailyGranularityNeverMarks() {
        let s = snapshot(last7Days: [1, 2, 3, 4, 5, 6, 7], barsApprox: true)
        #expect(s.bars(for: .daily) != nil)
        #expect(!s.barsNeedApproxMark(for: .daily))
    }

    /// v9 往返 + 脏值不抛（脏值 ⇒ 那一格 nil ⇒ 不印，⛔ 不让整份快照作废）。
    @Test("barsApprox 往返；脏值解成 nil 而不抛")
    func approxRoundTripsAndToleratesDirtyValues() throws {
        for value in [true, false] {
            let back = try JSONDecoder().decode(
                OverviewWidgetSnapshot.self,
                from: try JSONEncoder().encode(snapshot(barsApprox: value)))
            #expect(back.barsApprox == value)
        }
        let dirty = Data("""
        {"version":9,"monthStart":757382400,"monthEnd":760060800,"writtenAt":757382400,
         "language":"zh-Hans","displayCurrency":"GBP","state":"single",
         "totals":[{"currency":"GBP","total":80}],"txCount":3,"ledgerTxCount":19,
         "recentMonths":[1,2,3],"barsApprox":"yes"}
        """.utf8)
        let decoded = try JSONDecoder().decode(OverviewWidgetSnapshot.self, from: dirty)
        #expect(decoded.barsApprox == nil)
        #expect(!decoded.barsNeedApproxMark(for: .monthly))
    }

    // MARK: 闸门：左列印的那枚币 == 主币种吗

    /// ⭐⭐ **四档必须与 widget 侧 `primaryText` 逐档对齐** —— 那边是 widget target 的
    /// `private var`，financeTests 一个断言都够不着，所以只有这一份测得到。
    /// 闸门存在的理由一句话：**同屏两个数必须是同一种钱**。
    @Test("闸门四档：empty / converted 恒开；single / stacked 看那一枚是不是主币种")
    func heroCurrencyGateMatchesPrimaryTextBranches() {
        let home = [OverviewWidgetSnapshot.CurrencyTotal(currency: "GBP", total: 80)]
        let away = [OverviewWidgetSnapshot.CurrencyTotal(currency: "EUR", total: 80)]
        let gate = OverviewWidgetSnapshot.heroPrintsHomeCurrency

        // `.empty` 印 `zeroMoney(displayCurrency)`、`.converted` 印 `≈ money(…, displayCurrency)`
        // —— 两档印的都是主币种，与 totals 里有什么无关。
        #expect(gate(.empty, [], "GBP"))
        #expect(gate(.converted, away, "GBP"))
        // `.single` / `.stacked` 印的是 `totals.first`。
        #expect(gate(.single, home, "GBP"))
        #expect(!gate(.single, away, "GBP"))
        #expect(gate(.stacked, home, "GBP"))
        #expect(!gate(.stacked, away, "GBP"))
        // totals 空（理论上不该发生）⇒ widget 那边回落到 displayCurrency ⇒ 闸开。
        #expect(gate(.single, [], "GBP"))
    }

    /// ⭐⭐ **`.empty` 档闸门是开的，而这不是漏 —— 是 `.foreignOnly` 那一档的另一半**
    /// （2026-09-09 审查轮打出来的：三处碑当时都写着「那一档右列仍然空着」，那句话对这一半是假的）。
    ///
    /// 形态：主币种 GBP、整窗 12 个月全是 EUR、**当期一笔计入行都没有** ⇒ `state == .empty`
    /// ⇒ 左列印的是 `£0`（**主币种**）⇒ 闸门必须开（否则「同屏两个数是同一种钱」这条
    /// 立法理由自己就不成立了）⇒ 右列画折算柱 + 一枚 ≈。
    /// ⚠️ 当期记下第一笔 EUR 的那一刻 `state` 翻成 `.single`/EUR ⇒ 闸门关 ⇒ 整排消失。
    /// **那个跳变是已知的**（碑在 `WidgetSnapshotWriter.recentMonthlySpan`），
    /// ⛔ 谁哪天想消掉它，动的是 `.single`/外币 那一档，不是这里。
    @Test("`.empty` 档闸门恒开 —— `.foreignOnly` 那一档的另一半（⛔ 不是漏）")
    func emptyPeriodOpensTheGateEvenInAForeignOnlyWindow() {
        let away = [OverviewWidgetSnapshot.CurrencyTotal(currency: "EUR", total: 80)]
        // 当期没账 ⇒ totals 是空的，但就算带着外币 totals 也一样开（左列印的是 displayCurrency）。
        #expect(OverviewWidgetSnapshot.heroPrintsHomeCurrency(state: .empty, totals: [], target: "GBP"))
        #expect(OverviewWidgetSnapshot.heroPrintsHomeCurrency(state: .empty, totals: away, target: "GBP"))
        // 而当期一有那笔外币，闸门当场关 —— 这就是那个跳变的两端。
        #expect(!OverviewWidgetSnapshot.heroPrintsHomeCurrency(state: .single, totals: away, target: "GBP"))
    }
}

// MARK: - ④ 设置键：默认值 / 迁移 / 唯一写入点

struct WidgetBarGranularityStorageTests {

    /// ⭐ **存量用户第一次升级读到什么** —— 键不存在 ⇒ 默认档 `.monthly`（用户拍板）。
    /// ⚠️ 这不是「与改动前一致」：它是一次**有意的行为变化**（老用户的右列会从日柱换成月柱），
    /// 判据写在 `WidgetBarGranularity.defaultGranularity` 上。
    @Test("存取：键不存在 = 按月（默认档）；写进去读得回来")
    func storageSemantics() {
        let defaults = makeDefaults()
        defer { defaults.removeObject(forKey: WidgetBarGranularity.storageKey) }

        #expect(defaults.object(forKey: WidgetBarGranularity.storageKey) == nil)
        #expect(WidgetBarGranularity.current(defaults) == .monthly)
        #expect(WidgetBarGranularity.defaultGranularity == .monthly)

        WidgetBarGranularity.set(.daily, defaults)
        #expect(WidgetBarGranularity.current(defaults) == .daily)
        WidgetBarGranularity.set(.monthly, defaults)
        #expect(WidgetBarGranularity.current(defaults) == .monthly)
    }

    /// 名单外的脏值（老版本写过、或手改过 plist）一律退回默认档，同 `RowDensity.current`。
    @Test("脏值退回默认档")
    func dirtyValueFallsBackToDefault() {
        let defaults = makeDefaults()
        defer { defaults.removeObject(forKey: WidgetBarGranularity.storageKey) }
        for bad in ["weekly", "MONTHLY", "按月", "", "1"] {
            defaults.set(bad, forKey: WidgetBarGranularity.storageKey)
            #expect(WidgetBarGranularity.current(defaults) == .monthly, "脏值 \(bad) 没退回默认档")
        }
    }

    /// 键名是契约（`scripts/check-capability-registry.py` 与 @AppStorage 都按它认）。
    /// ⭐ 家在 **App Group**：widget 是另一个进程，读不到主 App 的 `.standard`。
    @Test("键名稳定，且默认读口就是 App Group suite")
    func storageKeyAndSuiteAreStable() {
        #expect(WidgetBarGranularity.storageKey == "widgetBarGranularity")
        // ⭐ 契约是「**不住 `.standard`**」（widget 是另一个进程，读不到主 App 的 standard）。
        // ⚠️ ⛔ 别断成 `=== ApproxSymbol.suite`：`UserDefaults(suiteName:)` 每次调用
        //    返回的是**不同的对象**（同一个后端），本轮实测当场红过一次。
        // ⚠️ ⛔ 也别往这个 suite 里写值来验 —— 那是 App Group 的**真** store（测试不许污染它）。
        #expect(WidgetBarGranularity.suite !== UserDefaults.standard,
                "这个键该住 App Group suite，⛔ 不是 UserDefaults.standard")
    }

    /// 两档在设置页那一行右边印的字（⛔ 别在别处另写一遍「按月/按天」）。
    @Test("两档的设置页文案六语都印得出来")
    func settingsValueTextIsPresent() {
        for lang in AppLanguage.all {
            #expect(!WidgetBarGranularity.monthly.settingsValueText(lang).isEmpty)
            #expect(!WidgetBarGranularity.daily.settingsValueText(lang).isEmpty)
            #expect(WidgetBarGranularity.monthly.settingsValueText(lang)
                    != WidgetBarGranularity.daily.settingsValueText(lang),
                    "\(lang) 下两档印出了同一个词")
        }
    }

    /// 声明顺序 = anyOf 的排列（P2 枚举偏置）：**默认档在前**。
    @Test("allCases 的顺序是「默认档在前」，与 schema 那份词表逐位相同")
    func declarationOrderMatchesSchema() {
        #expect(WidgetBarGranularity.allCases.map(\.rawValue) == ["monthly", "daily"])
        #expect(AssistantDeltaSchema.widgetBarGranularities
                == WidgetBarGranularity.allCases.map(\.rawValue))
    }
}

// MARK: - ④ 能力那条路

// MARK: - ④ 六语门面句（三层都验，形状逐字照 `WaveFiveFrontDoorTests`）

/// ⭐⭐ **门面句表本身就是判据**：三层（域闸 / 动词 / 能力）读同一张表。
/// ⚠️ 这条规矩是四次复发换来的（波 1→4），每一次「方向相反的落点」都恰好躺在
/// 门面句表自己的句子上，而当时那张表只验到第 1 层。
struct WidgetBarsFrontDoorTests {

    /// ⚠️ 六语的**行名逐字取自屏幕**（设置页那一行：Widget bars / Barres du widget /
    /// Widget-Balken / Barras del widget / Barras do widget）——
    /// ⛔ 别写「读着像」的词，用户照着屏幕说的是前者。
    static let frontDoors: [String] = [
        "小组件柱子改成按天",
        "widget 柱子按月",
        "小组件上那排柱子按天看",
        "主屏柱子换成按月",
        "show the widget bars by month",
        "switch the widget bars to daily",
        "montre les barres du widget par mois",
        "mets les barres du widget par jour",
        "zeig die widget-balken monatlich",
        "stelle die widget-balken auf täglich",
        "muestra las barras del widget por mes",
        "pon las barras del widget por día",
        "mostra as barras do widget por mês",
        "põe as barras do widget por dia",
    ]

    @Test("门面句六语零误判域外")
    func frontDoorsAreInDomain() {
        for sentence in Self.frontDoors {
            #expect(AssistantRouterRules.hasDomainWord(sentence), "「\(sentence)」被判成了域外")
            #expect(AssistantRouterRules.decide(utterance: sentence) != .outOfScope,
                    "「\(sentence)」整句被顶回去了")
        }
    }

    @Test("门面句都落在配动词上（⛔ 不被记/查/改/教抢走）")
    func frontDoorsLandOnConfigure() {
        for sentence in Self.frontDoors {
            #expect(AssistantRouterRules.decide(utterance: sentence) == .verb(.configure),
                    "「\(sentence)」被别的动词抢走了")
        }
    }

    @Test("门面句逐句落到 widgetBarsSet")
    func frontDoorsReachTheCapability() {
        for sentence in Self.frontDoors {
            let candidates = AssistantCapabilityMatcher.candidates(for: sentence)
            #expect(candidates.first == CapabilityKey.widgetBarsSet.rawValue,
                    "「\(sentence)」的候选首位不是 widgetBarsSet：\(candidates)")
        }
    }

    /// ⭐ **反面哨兵**：本批新加的那几行 ⛔ 不许抢走既有的句子。
    ///
    /// 三条各有各的失败方向，逐条实跑核过：
    ///  · 「按月统计一下」是一句**查账** —— ⛔ 裸的「按月」不许把它拉过来；
    ///  · 「这几根柱子哪根最高」是一句看图的话 —— ⛔ 裸的「柱子」不收；
    ///  · 「紧凑排列」仍归行密度（同段的邻居，⛔ 不许被新行抢走）。
    @Test("新加的行没有抢走既有的句子")
    func newRowsDoNotStealExistingSentences() {
        let cases: [(String, CapabilityKey?)] = [
            ("这个月按月统计一下花了多少", nil),
            ("这几根柱子哪根最高", nil),
            ("把账单行排紧凑一点", .rowDensitySet),
            ("把金额糊掉", .amountBlurEnable),
            ("去掉 ≈", .approxSymbolDisable),
        ]
        for (sentence, key) in cases {
            let candidates = AssistantCapabilityMatcher.candidates(for: sentence)
            if let key {
                #expect(candidates.first == key.rawValue,
                        "「\(sentence)」的候选首位被抢走了：\(candidates)")
            } else {
                #expect(!candidates.contains(CapabilityKey.widgetBarsSet.rawValue),
                        "「\(sentence)」命中了 widgetBarsSet：\(candidates)")
            }
        }
    }

    /// ⭐ **动词层的反面哨兵**（⛔ 别把这几句加进上面那张表 —— 那是个 no-op：
    /// 裸词是在**动词闸**上抢的，抢走之后 `candidates` 恒 `[]`，能力层一条都不会红）。
    @Test("新加的词没有在动词闸上抢走查账句")
    func newVerbMarkersDoNotStealQuerySentences() {
        // ⚠️ 三句都**自带域内词**（花了 / 多少）—— ⛔ 别用「这个月按天算一下」那种
        //    一个域内词都没有的句子：它在**域闸**上就被顶回去了（`.outOfScope`），
        //    这条断言会变成一个 no-op（本轮实测当场红过一次）。
        for sentence in ["按月看看我花了多少", "这个月按天算一下花了多少", "统计一下每天花了多少"] {
            #expect(AssistantRouterRules.decide(utterance: sentence) == .verb(.query),
                    "「\(sentence)」在动词闸上被抢走了")
        }
    }
}

// MARK: - ④ J5 六表齐全（本批那一条）

struct WidgetBarsSixTableTests {

    /// 四语词块**四门语言都非空**：缺任何一门 ⇒ 那门语言下这条能力的门面句
    /// 一个标记都不命中，`candidates` 返回空数组、全部能力一起送进模型选一个。
    @Test("四语词块四门语言都非空")
    func blockCoversAllFourLanguages() throws {
        let blocks = Dictionary(uniqueKeysWithValues:
            AssistantLexiconL10n.allBlocks.map { ($0.name, $0.block) })
        let block = try #require(blocks["capWidgetBarsSet"])
        for lang in AssistantLexiconLanguage.allCases {
            #expect(!block.words(lang).isEmpty, "capWidgetBarsSet 在 \(lang) 下是空的")
        }
    }

    /// ⭐ schema 那一格是**封闭两档**（`.fixed`），⛔ 不是自由文本。
    @Test("schema 那一格是封闭两档")
    func schemaFieldIsFixedTwoWay() {
        let plans = AssistantDeltaSchema.fieldPlans(for: "widgetBarsSet")
        #expect(plans.count == 1)
        #expect(plans.first?.name == "widgetBars")
        #expect(plans.first?.shape == .fixed(["monthly", "daily"]))
    }

    /// 多轮话题：与设置页「显示」段那几行同一个话题（跟进句在它们之间本来就不必分辨）。
    @Test("多轮话题归 display")
    func threadTopicIsDisplay() {
        #expect(AssistantThreadRules.topic(forCapability: "widgetBarsSet") == "display")
        #expect(AssistantThreadRules.topic(forCapability: "widgetBarsSet")
                == AssistantThreadRules.topic(forCapability: "rowDensitySet"))
    }
}
