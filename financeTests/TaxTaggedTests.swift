//
//  TaxTaggedTests.swift
//  financeTests
//
//  钉住税务标记整理页（`TaxTaggedView`，2026-08-31 真机轮改判）的三件事：
//  ① **筛选谓词**只取 `taxTag != nil`（⛔ 不许顺手接上「算不算进花了多少」那道判据）；
//  ② **页头合计按币种分行、绝不相加**（宪章⑨）；
//  ③ **年度切分**走 `LedgerExport.taxYear(of:)` 这一个函数 —— 屏幕上那一年与
//     它自己导出的那份 CSV 必须是**同一批行**（跨年边界逐秒钉）。
//
//  ⚠️ 这一页的 `@State`/`@Query` 那半边测不了；判据全部抽成 `TaxTagged` 的静态纯函数
//     （同 `ExpenseClaimView.completionText` / `ExpenseClaimOverviewRow.line` 的先例），
//     本文件吃的就是那一层。
//  ⚠️ UserDefaults 不涉；零 `import FoundationModels`（模型永远不填 `taxTag`：
//     `TransactionDraft.taxTag`（B3-03）只由代码侧判据从用户原句读出，模型侧 schema 里没有这一格）。
//  ⚠️ 日历一律**显式传 UTC 的公历**：跨年边界那几条若吃 `Calendar.current`，
//     判定就跟着跑测试那台机器的时区走（本仓 §7 在案的那一族环境污染）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 判据用的日历：公历 + UTC，⛔ 别换成 `.current`（见文件头）。
private let utcCalendar: Calendar = {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    return cal
}()

private func at(_ year: Int, _ month: Int, _ day: Int,
                _ hour: Int = 12, _ minute: Int = 0, _ second: Int = 0) -> Date {
    utcCalendar.date(from: DateComponents(year: year, month: month, day: day,
                                          hour: hour, minute: minute, second: second))!
}

/// 一行账。`tax` = 打不打税务标；`kind` 用来造「不计入合计」的行（**口袋族**：充值 / 存入
/// —— ⚠️ 2026-09-12 之前这句还列着「垫付」，那一档已经改判为计入，⛔ 别再拿它造这种行）。
private func row(_ amount: Double, _ merchant: String, _ date: Date,
                 currency: String = "GBP", tax: Bool = true,
                 kind: String? = nil, category: String = "餐饮") -> Transaction {
    Transaction(amount: amount, currencyCode: currency, merchant: merchant,
                date: date, category: category, entryKind: kind,
                taxTag: tax ? Transaction.taxRelevantTag : nil)
}

@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

struct TaxTaggedTests {

    // MARK: - ① 筛选谓词

    @Test("只取打了税务标的行，其余一条都不进来")
    func rowsTakeOnlyTaggedEntries() {
        let rows = [
            row(12, "Pret", at(2026, 3, 1)),
            row(40, "Tesco", at(2026, 3, 2), tax: false),
            row(9, "Costa", at(2026, 3, 3)),
        ]
        let kept = TaxTagged.rows(rows)
        #expect(kept.map(\.merchant) == ["Costa", "Pret"], "日期倒序，且没标的那一笔不许进来")
    }

    /// ⭐ 这一条钉的是 `TaxTagged.buckets` 那句 `// spending-basis:` 登记的裁定本身。
    ///
    /// 一笔**标过税**的充值行（`entryKind = topUp` ⇒ `countsTowardSpending == false`）
    /// 必须照样出现在这一页、也照样进页头合计 —— 因为那份 CSV 只按 `taxTag` 筛
    /// （`LedgerExport.writeTaxCSVFile`）。屏幕上少一行、文件里多一行，就是两个答案。
    @Test("⛔ 不接『算不算进花了多少』那道判据：标过税的充值行照样在")
    func doesNotApplySpendingBasis() {
        let topUp = row(100, "健身卡", at(2026, 5, 1), kind: LedgerEntryKind.topUp.rawValue)
        #expect(topUp.countsTowardSpending == false, "前提变了：这一笔本来就该是『不计入合计』的")

        let rows = [topUp, row(20, "Pret", at(2026, 5, 2))]
        #expect(TaxTagged.rows(rows).count == 2)
        let buckets = TaxTagged.buckets(rows)
        #expect(buckets.count == 1)
        #expect(buckets.first?.total == 120, "充值行被静默滤掉了 —— 页头与导出的 CSV 会对不上")
    }

    // MARK: - ② 页头合计（按币种分行，绝不相加）

    @Test("页头按币种分桶：桶与桶之间不相加，币种码升序")
    func bucketsNeverSumAcrossCurrencies() {
        let rows = [
            row(10, "Pret", at(2026, 2, 1), currency: "GBP"),
            row(20, "Monoprix", at(2026, 2, 2), currency: "EUR"),
            row(5, "Costa", at(2026, 2, 3), currency: "GBP"),
            row(7, "Migros", at(2026, 2, 4), currency: "CHF"),
            row(30, "Tesco", at(2026, 2, 5), currency: "GBP", tax: false),
        ]
        let buckets = TaxTagged.buckets(rows)
        #expect(buckets.map(\.currency) == ["CHF", "EUR", "GBP"], "顺序必须确定（币种码升序）")
        #expect(buckets.map(\.total) == [7, 20, 15])
        #expect(buckets.map(\.count) == [1, 1, 2], "没标的那一笔 Tesco 不许被数进来")
    }

    @Test("币种码归一：gbp / “ GBP ” 与 GBP 是同一桶")
    func bucketsNormalizeCurrencyCodes() {
        let rows = [
            row(10, "A", at(2026, 2, 1), currency: "gbp"),
            row(5, "B", at(2026, 2, 2), currency: " GBP "),
        ]
        let buckets = TaxTagged.buckets(rows)
        #expect(buckets.count == 1, "同一个币种被拆成了两行 —— 页头会印两遍 GBP")
        #expect(buckets.first?.currency == "GBP")
        #expect(buckets.first?.total == 15)
    }

    @Test("退款（负数）直接参与求和 —— 净额，⛔ 不取绝对值")
    func refundsCountAsNegative() {
        let rows = [
            row(50, "Currys", at(2026, 2, 1)),
            row(-20, "Currys 退款", at(2026, 2, 2)),
        ]
        #expect(TaxTagged.buckets(rows).first?.total == 30)
    }

    // MARK: - ③ 年度切分

    @Test("年份表：按税年降序，同一年只出现一次")
    func yearsAreDescendingAndUnique() {
        let rows = [
            row(1, "A", at(2024, 6, 1)),
            row(2, "B", at(2026, 1, 2)),
            row(3, "C", at(2026, 11, 3)),
            row(4, "D", at(2025, 7, 4)),
            row(5, "E", at(2027, 3, 5), tax: false),   // 没标 → 不该带出一个 2027
        ]
        #expect(TaxTagged.years(rows, calendar: utcCalendar) == [2026, 2025, 2024])
    }

    /// ⭐ 跨年边界逐秒：12-31 23:59:59 属上一年、01-01 00:00:00 属下一年。
    /// 这一条同时钉住「税年 = 自然年」这条裁定本身（⛔ 不是英国的 4 月 6 日）。
    @Test("跨年边界：12-31 23:59:59 与 01-01 00:00:00 分属两年")
    func yearBoundaryIsNewYearsMidnight() {
        let lastSecond = at(2025, 12, 31, 23, 59, 59)
        let firstSecond = at(2026, 1, 1, 0, 0, 0)
        #expect(LedgerExport.taxYear(of: lastSecond, calendar: utcCalendar) == 2025)
        #expect(LedgerExport.taxYear(of: firstSecond, calendar: utcCalendar) == 2026)

        // ⛔ 英国税年（4 月 6 日–次年 4 月 5 日）**没有**被写进来：4 月 5 日与 4 月 6 日同年。
        #expect(LedgerExport.taxYear(of: at(2026, 4, 5), calendar: utcCalendar) == 2026)
        #expect(LedgerExport.taxYear(of: at(2026, 4, 6), calendar: utcCalendar) == 2026)

        let rows = [row(1, "跨年前", lastSecond), row(2, "跨年后", firstSecond)]
        #expect(TaxTagged.years(rows, calendar: utcCalendar) == [2026, 2025])
        #expect(TaxTagged.rows(rows, year: 2025, calendar: utcCalendar).map(\.merchant) == ["跨年前"])
        #expect(TaxTagged.rows(rows, year: 2026, calendar: utcCalendar).map(\.merchant) == ["跨年后"])
    }

    /// ⭐⭐ 选中的年份被清空之后**必须落回最近的一年**，⛔ 不许停在一个空年份上
    /// （那时屏幕上什么都没有，而年份菜单还印着那一年 —— 看起来就是账丢了）。
    @Test("选中的年份不在表里 → 落回最近的一年；表空 → nil")
    func activeYearFallsBackToTheNewestYear() {
        #expect(TaxTagged.activeYear(2025, in: [2026, 2025, 2024]) == 2025, "选中的年份还在，就用它")
        #expect(TaxTagged.activeYear(2023, in: [2026, 2025]) == 2026, "那一年被清空了 → 落回最近的一年")
        #expect(TaxTagged.activeYear(nil, in: [2026, 2025]) == 2026, "还没选过 → 最近的一年")
        #expect(TaxTagged.activeYear(2026, in: []) == nil, "一条标记都没有 → 没有年份可停")
    }

    // MARK: - 按日分节

    @Test("按日分节：同一天并成一段，段间日期倒序、段内也倒序")
    func daysGroupByCalendarDay() {
        let rows = [
            row(1, "早", at(2026, 3, 2, 9), tax: true),
            row(2, "晚", at(2026, 3, 2, 21), tax: true),
            row(3, "前一天", at(2026, 3, 1, 12), tax: true),
            row(4, "没标", at(2026, 3, 3, 12), tax: false),
        ]
        let groups = TaxTagged.days(rows, calendar: utcCalendar)
        #expect(groups.count == 2, "没标的那一笔不许自己长出一段")
        #expect(groups.map { $0.items.map(\.merchant) } == [["晚", "早"], ["前一天"]])
    }

    // MARK: - ④ 屏幕与导出同一批行

    /// ⭐⭐ 这一条是本文件最值钱的一条：**页面上那一年**与 `writeTaxCSVFile(year:)`
    /// 导出的那份文件必须逐笔同集合 —— 两处都只认「`taxTag != nil` 且
    /// `LedgerExport.taxYear(of:) == year`」。任何一侧自己另写一遍归年，这里就红。
    ///
    /// ⚠️ 年份取 2031/2032（⛔ 不用 2026）：`writeTaxCSVFile` 写的是
    /// `临时目录/SmartTally-Tax-<年>.csv` 这个**固定文件名**，而 `LedgerAutoBackupTests`
    /// 里那条已经在用 2026 —— swift-testing 默认并行跑，撞年就是撞文件。
    @MainActor
    @Test("导出的那一年与屏幕上那一年是同一批行")
    func exportedYearMatchesWhatThePageShows() throws {
        let manager = try makeManager()
        let inYear = at(2031, 7, 4)
        let lastSecond = at(2031, 12, 31, 23, 59, 59)
        let nextYear = at(2032, 1, 1, 0, 0, 0)

        _ = try manager.save(amount: 12, currency: "GBP", merchant: "TaxInYear",
                             date: inYear, category: "餐饮",
                             taxTag: Transaction.taxRelevantTag)
        _ = try manager.save(amount: 34, currency: "GBP", merchant: "TaxLastSecond",
                             date: lastSecond, category: "餐饮",
                             taxTag: Transaction.taxRelevantTag)
        _ = try manager.save(amount: 56, currency: "GBP", merchant: "TaxNextYear",
                             date: nextYear, category: "餐饮",
                             taxTag: Transaction.taxRelevantTag)
        _ = try manager.save(amount: 78, currency: "GBP", merchant: "Untagged",
                             date: inYear, category: "餐饮")

        let all = try manager.context.fetch(FetchDescriptor<Transaction>())
        let onScreen = TaxTagged.rows(all, year: 2031, calendar: utcCalendar)
        #expect(Set(onScreen.map(\.merchant)) == ["TaxInYear", "TaxLastSecond"])

        let url = try LedgerExport.writeTaxCSVFile(year: 2031, context: manager.context,
                                                   calendar: utcCalendar)
        defer { try? FileManager.default.removeItem(at: url) }
        let csv = try String(contentsOf: url, encoding: .utf8)
        for merchant in onScreen.map(\.merchant) {
            #expect(csv.contains(merchant), "屏幕上有这一笔，导出的 CSV 里却没有")
        }
        #expect(!csv.contains("TaxNextYear"), "跨年那一笔漏进了这一年的文件")
        #expect(!csv.contains("Untagged"), "没打标的行漏进了税务导出")
    }

    /// 设置页那一行的显隐判据：**有标记才出现**（入口出现即有内容）。
    @MainActor
    @Test("hasTaxTaggedRows：一条都没标是 false，打一个标就是 true")
    func hasTaxTaggedRowsFollowsTheFirstTag() throws {
        let manager = try makeManager()
        #expect(LedgerExport.hasTaxTaggedRows(context: manager.context) == false)

        let tx = try manager.save(amount: 9, currency: "GBP", merchant: "Greggs",
                                  date: at(2026, 8, 1), category: "餐饮").transaction
        #expect(LedgerExport.hasTaxTaggedRows(context: manager.context) == false,
                "没打标就不该让设置页长出那一行")

        try manager.setTaxTag(true, for: tx)
        #expect(LedgerExport.hasTaxTaggedRows(context: manager.context) == true)

        try manager.setTaxTag(false, for: tx)
        #expect(LedgerExport.hasTaxTaggedRows(context: manager.context) == false,
                "标记取消掉之后那一行要跟着消失")
    }
}
