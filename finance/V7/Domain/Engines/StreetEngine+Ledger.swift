//
//  StreetEngine+Ledger.swift
//  finance · v7 引擎 E2（电力 · 街 · 店）
//
//  E2 三个引擎共用的取数与口径（⛔ 屏幕组别直接用，走 PowerEngine / StreetEngine / ShopsEngine）。
//
//  口径（全部只在这里写一次）：
//  · **店里的小票** = `countsTowardSpending`（契约 §1.2 v7 口径：只有 `entryKind == nil` 的普通小票算花掉；
//    借出 / 还款 / 报销 / 存取 / 进账都在钱庄）。退款是负数，照样在场、求和时抵回。
//  · **次数** = 正数小票张数（退款不算一次 —— FIXTURE.md §0「买买 3 次 + 1 张 Zara 退款」）。
//  · **币种**一律 trim + 大写再比；⛔ 永不跨币种求和（契约 §6）。
//  · **店名对小票**按 `TransactionManager.categoryFoldKey`（trim + lowercased，1.0 的唯一判据）对。
//  · 求和走 `MoneyRounding.displaySum`（逐笔按币种最小单位取整再加，免得 Double 尾差）。
//

import Foundation
import SwiftData

enum E2Ledger {

    // MARK: - 归一

    static func code(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    static func foldKey(_ name: String) -> String {
        TransactionManager.categoryFoldKey(name)
    }

    /// 主币种（归一后）。
    static var homeCurrency: String { code(StreetSettings.homeCurrency) }

    // MARK: - 小票

    /// 店里的小票（见文件头口径）。
    static func isShopReceipt(_ t: Transaction) -> Bool { t.countsTowardSpending }

    /// 电力 / 按店额度的口径：店里的小票里再去掉固定账单打出来的（`source == "bill"`）——
    /// UI-SPEC §3.4「电力 = 月预算减掉固定账单，房租订阅先缴」、50 屏「打这张 · 不算电力」。
    static func countsTowardPower(_ t: Transaction) -> Bool {
        isShopReceipt(t) && t.source != ReceiptSource.bill
    }

    /// `[start, end)` 内的全部行（任何档位、任何币种），按日期升序。
    static func transactions(from start: Date, to end: Date, context: ModelContext) -> [Transaction] {
        let predicate = #Predicate<Transaction> { $0.date >= start && $0.date < end }
        let descriptor = FetchDescriptor<Transaction>(predicate: predicate,
                                                      sortBy: [SortDescriptor(\.date), SortDescriptor(\.createdAt)])
        return (try? context.fetch(descriptor)) ?? []
    }

    /// 全部行，按日期升序。
    static func allTransactions(context: ModelContext) -> [Transaction] {
        let descriptor = FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date), SortDescriptor(\.createdAt)])
        return (try? context.fetch(descriptor)) ?? []
    }

    /// `[start, end)` 内某个币种的店里的小票。
    static func shopReceipts(from start: Date, to end: Date, currency: String,
                             context: ModelContext) -> [Transaction] {
        let cur = code(currency)
        return transactions(from: start, to: end, context: context)
            .filter { isShopReceipt($0) && code($0.currencyCode) == cur }
    }

    /// 同币种求和（调用方保证同币种）。
    static func sum(_ rows: [Transaction], currency: String) -> Double {
        MoneyRounding.displaySum(rows.map(\.amount), times: 1, to: code(currency))
    }

    static func sum(_ values: [Double], currency: String) -> Double {
        MoneyRounding.displaySum(values, times: 1, to: code(currency))
    }

    /// 次数：正数张数。
    static func visits(_ rows: [Transaction]) -> Int { rows.filter { $0.amount > 0 }.count }

    // MARK: - 天

    /// 包含 `d` 的那一天 `[00:00, 次日 00:00)`。
    static func dayRange(_ d: Date) -> (start: Date, end: Date) {
        let cal = StreetClock.calendar
        let start = cal.startOfDay(for: d)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return (start, end)
    }

    // MARK: - 固定账单

    static func templates(context: ModelContext) -> [RecurringTemplate] {
        (try? context.fetch(FetchDescriptor<RecurringTemplate>())) ?? []
    }

    /// 进账模板（工资 20 号自动进）：`categoryName` 是进账来源键，不是店。
    static func isIncomeTemplate(_ t: RecurringTemplate) -> Bool {
        LedgerEntryKind(rawValue: t.entryKind ?? "") == .income
    }

    /// 在跑的月度固定账单（支出那一侧）：`isActive`、monthly、不是进账、金额为正。
    static func isActiveFixedBill(_ t: RecurringTemplate) -> Bool {
        t.isActive && t.period == RecurringTemplate.periodMonthly && !isIncomeTemplate(t) && t.amount > 0
    }

    /// 「先问我」的账单今天到日子了、还没答（49 屏的纸条 + 招牌「到日子了」）。
    /// 判据同 E3 简报的 `dueNotes`：`isActive && askFirst && nextDueDate ≤ now`；
    /// 另外跳过「这一期已标跳过」的（`skippedPeriodKey` == 到期日所在那一期的键），免得 E3 跳过时没前进日期也挂着。
    static func isDueAskFirst(_ t: RecurringTemplate, now: Date) -> Bool {
        guard t.isActive, t.askFirst, !isIncomeTemplate(t), t.nextDueDate <= now else { return false }
        if let skipped = t.skippedPeriodKey,
           skipped == E2BillingPeriod.period(containing: t.nextDueDate).key { return false }
        return true
    }

    // MARK: - 写入闸门

    /// 降级容器（磁盘库打不开、退到内存库）里⛔ 不写：写了一退出就没了（同 `TransactionManager` 的写入口）。
    static func ensureWritable() throws {
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }
    }
}
