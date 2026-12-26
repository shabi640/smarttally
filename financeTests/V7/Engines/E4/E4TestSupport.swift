//
//  E4TestSupport.swift
//  financeTests · v7 引擎 E4（告示 · 街上的东西）的测试小工具
//
//  ⚠️ 不改进程级共享状态：现在、结账日、开关、两个「上次出到哪一周」的标记都经 `BulletinEngine.Env` 注入，
//  标记写进本地的 `Keys`；ItemsEngine 的每个调用显式传 `now:`；事件处理器直接调 `handle`，⛔ 不调 `install()`
//  （那会把处理器挂进进程级的表，别的套件 post 事件时会改到它们的库）。
//  套件仍挂 `.v7Serial`（`ItemsEngine.consumeArrivals` 是进程级的内存队列）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

enum E4Test {

    /// 一份全新的内存库。⚠️ 调用方要把 container 拿住，别只留 context。
    static func store() throws -> (ModelContainer, ModelContext) {
        let container = try SharedModelContainer.makeInMemoryContainer()
        return (container, ModelContext(container))
    }

    /// 稿图数据集（今天 2026-11-24 周二 09:41）。
    static func seeded(lang: String = "zh-Hans") throws -> (ModelContainer, ModelContext) {
        let (container, ctx) = try store()
        try MockupFixture.seed(into: ctx, lang: lang)
        return (container, ctx)
    }

    /// 本地日历上的一个时刻（测试宿主钉在 Europe/London）。
    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        var c = DateComponents()
        c.year = y; c.month = m; c.day = d; c.hour = h; c.minute = min
        return StreetClock.calendar.date(from: c)!
    }

    /// 两个「上次出到哪一周」的标记 + 模型调用记录（代替 `StreetSettings`）。
    final class Keys {
        var lastWeek: String?
        var aiWeek: String?
        var phraseCalls = 0
        init(lastWeek: String? = nil, aiWeek: String? = nil) {
            self.lastWeek = lastWeek
            self.aiWeek = aiWeek
        }
    }

    static func env(now: Date, keys: Keys, billingDay: Int = 1, weeklyRefreshOn: Bool = true,
                    lang: String = "zh-Hans", model: Bool = false, phrase: String? = nil) -> BulletinEngine.Env {
        BulletinEngine.Env(now: now, billingDay: billingDay, weeklyRefreshOn: weeklyRefreshOn, lang: lang,
                           readLastWeekKey: { keys.lastWeek },
                           writeLastWeekKey: { keys.lastWeek = $0 },
                           readAIWeekKey: { keys.aiWeek },
                           writeAIWeekKey: { keys.aiWeek = $0 },
                           modelAvailable: { model },
                           phrase: { _, _ in
                               keys.phraseCalls += 1
                               return phrase
                           })
    }

    /// 插一张小票（不走 TransactionManager 的副作用、不发事件）。
    @discardableResult
    static func receipt(_ ctx: ModelContext, _ date: Date, _ amount: Double = 5, merchant: String = "Pret",
                        note: String? = nil, shop: String = "Food", kind: LedgerEntryKind? = nil,
                        source: String? = ReceiptSource.manual, currency: String = "GBP",
                        splitSourceID: UUID? = nil) -> Transaction {
        let tx = Transaction(amount: amount, currencyCode: currency, merchant: merchant, date: date, category: shop,
                             createdAt: date, note: note, entryKind: kind?.rawValue, splitSourceID: splitSourceID,
                             source: source)
        ctx.insert(tx)
        return tx
    }

    /// 一张日结单（收的是 `dayKey` 那一天）。
    @discardableResult
    static func close(_ ctx: ModelContext, _ dayKey: String, at: Date? = nil, late: Bool = false) -> DayClose {
        let when = at ?? StreetClock.date(fromDayKey: dayKey)!.addingTimeInterval(22 * 3600 + 300)
        let row = DayClose(dayKey: dayKey, closedAt: when, isLate: late)
        ctx.insert(row)
        return row
    }

    /// 一批章 / 封 / 满月。
    static func awards(_ ctx: ModelContext, _ kind: AwardKind, _ count: Int, at: Date, revoked: Bool = false) {
        for _ in 0..<count {
            ctx.insert(Award(kind: kind, earnedAt: at, revokedAt: revoked ? at : nil))
        }
    }

    static func states(_ ctx: ModelContext) -> [String: StreetItemState] {
        ItemsEngine.states(context: ctx)
    }

    static func records(_ ctx: ModelContext) -> [ChangeRecord] {
        ((try? ctx.fetch(FetchDescriptor<ChangeRecord>())) ?? []).sorted { $0.at < $1.at }
    }

    /// 回执的 id 集合 —— 找「这一步新写的回执」用：回执的 `at` 走真钟（今天 11-09），排在夹具那 20 条（11.18–11.24）
    /// 前面，按时间取「最后一条」会拿到夹具的（E1-NOTES ④ 栽过）。
    static func recordIDs(_ ctx: ModelContext) -> Set<UUID> { Set(records(ctx).map(\.id)) }

    static func newRecords(_ ctx: ModelContext, since ids: Set<UUID>) -> [ChangeRecord] {
        records(ctx).filter { !ids.contains($0.id) }
    }

    static func tasks(_ ctx: ModelContext) -> [BulletinTask] {
        (try? ctx.fetch(FetchDescriptor<BulletinTask>())) ?? []
    }

    /// 回执载荷里 `restoreItemState` 的回放（按 E5 简报的语义：逆序执行；按 id 找行 apply，找不到 insert）。
    static func replay(_ plan: UndoPlan, _ ctx: ModelContext) throws {
        let rows = (try? ctx.fetch(FetchDescriptor<StreetItemState>())) ?? []
        for op in plan.ops.reversed() {
            guard case .restoreItemState(let snap) = op else { continue }
            if let row = rows.first(where: { $0.id == snap.id }) {
                snap.apply(to: row)
            } else {
                snap.insert(into: ctx)
            }
        }
        try ctx.save()
    }

    /// 插一行状态（夹具之外自己搭场景用）。
    @discardableResult
    static func state(_ ctx: ModelContext, _ id: String, owned: Date? = nil, month: String? = nil, lit: Int = 0,
                      slot: StreetSlot? = nil, updated: Date) -> StreetItemState {
        let row = StreetItemState(itemID: id, ownedAt: owned, monthKey: month, litSegments: lit,
                                  slot: slot?.rawValue, updatedAt: updated)
        ctx.insert(row)
        return row
    }
}
