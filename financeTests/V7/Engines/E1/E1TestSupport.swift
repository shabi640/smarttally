//
//  E1TestSupport.swift
//  financeTests · v7 引擎 E1 的测试小工具
//
//  ⚠️ E1 的四套单测**不改任何进程级共享状态**：现在、结账日、主币种、开街时刻、补记开关一律经 `PeriodEngine.Env` 注入，
//  写回设置的两个口子换成记到本地；事件处理器直接调 `StampEngine.handle` / `StatementEngine.handle`，不往全局处理器表里登记。
//  于是这几套能和别的套件并行跑（Swift Testing 默认并行），互不相踩。
//

import Testing
import Foundation
import SwiftData
@testable import finance

enum E1Test {

    /// 一份全新的内存库（`StreetSchemaV1`）。⚠️ 调用方要把 container 拿住，别只留 context。
    static func store() throws -> (ModelContainer, ModelContext) {
        let container = try SharedModelContainer.makeInMemoryContainer()
        return (container, ModelContext(container))
    }

    /// 本地日历上的一个时刻（`StreetClock.calendar`；测试宿主钉在 Europe/London）。
    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        var c = DateComponents()
        c.year = y; c.month = m; c.day = d; c.hour = h; c.minute = min
        return StreetClock.calendar.date(from: c)!
    }

    /// 金额换成整数便士再比。
    static func cents(_ value: Double) -> Int { Int((value * 100).rounded()) }

    /// 引擎写回设置时记在这里（不碰真的 `StreetSettings`）。
    final class Writes {
        var billingDays: [Int] = []
        var statementKeys: [String] = []
    }

    /// 一份钉死的环境。
    static func env(now: Date, billingDay: Int = 1, home: String = "GBP", firstOpenAt: Date? = nil,
                    lateEntryStamps: Bool = true, writes: Writes = Writes()) -> PeriodEngine.Env {
        PeriodEngine.Env(now: now, billingDay: billingDay, homeCurrency: home, firstOpenAt: firstOpenAt,
                         lateEntryStamps: lateEntryStamps,
                         writeBillingDay: { writes.billingDays.append($0) },
                         writeLastStatementPeriodKey: { writes.statementKeys.append($0) })
    }

    /// 稿图那一刻（2026-11-24 周二 09:41）的环境：结账日 1 号、GBP、SINCE 08.01 —— 与 `MockupFixture.apply(settings:)` 同值。
    static func mockupEnv(now: Date? = nil, billingDay: Int = 1, writes: Writes = Writes()) -> PeriodEngine.Env {
        env(now: now ?? MockupFixture.now, billingDay: billingDay, home: MockupFixture.currency,
            firstOpenAt: MockupFixture.firstOpenAt, writes: writes)
    }

    /// 种一份稿图数据（中文稿）。
    static func seededStore(lang: String = "zh-Hans") throws -> (ModelContainer, ModelContext) {
        let (container, ctx) = try store()
        try MockupFixture.seed(into: ctx, lang: lang)
        return (container, ctx)
    }

    /// 插一张小票（不走 TransactionManager 的副作用）。`created` 不给 = 与 `date` 同一刻（不是补记）。
    @discardableResult
    static func receipt(_ ctx: ModelContext, _ date: Date, _ amount: Double, currency: String = "GBP",
                        shop: String = "Food", merchant: String = "Pret", note: String? = nil,
                        kind: LedgerEntryKind? = nil, source: String? = ReceiptSource.manual,
                        created: Date? = nil, splitSourceID: UUID? = nil, vaultGoalID: UUID? = nil) -> Transaction {
        let tx = Transaction(amount: amount, currencyCode: currency, merchant: merchant, date: date, category: shop,
                             createdAt: created ?? date, note: note, entryKind: kind?.rawValue,
                             splitSourceID: splitSourceID, vaultGoalID: vaultGoalID, source: source)
        ctx.insert(tx)
        return tx
    }

    static func awards(_ ctx: ModelContext) -> [Award] {
        (try? ctx.fetch(FetchDescriptor<Award>())) ?? []
    }

    static func statements(_ ctx: ModelContext) -> [MonthStatement] {
        (try? ctx.fetch(FetchDescriptor<MonthStatement>())) ?? []
    }

    static func records(_ ctx: ModelContext) -> [ChangeRecord] {
        (try? ctx.fetch(FetchDescriptor<ChangeRecord>(sortBy: [SortDescriptor(\.at)]))) ?? []
    }

    /// 某张小票名下还算数的章。
    static func activeAwards(_ ctx: ModelContext, of sourceID: UUID) -> [Award] {
        awards(ctx).filter { $0.sourceID == sourceID && $0.revokedAt == nil }
    }
}
