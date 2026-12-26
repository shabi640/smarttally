//
//  StreetEngine+Street.swift
//  finance · v7 屏幕组 U1（街区）—— 街区页要的几个读口（引擎缺的，按 U-COMMON「在自己目录写 extension」补；写进 U1-NOTES ⑤）
//
//  · `receipts(onDay:currency:)`：某一天（日历日）的店里小票 —— 街区页的「今天」跟收摊走同一个口径（F1：一天 0:00–24:00），
//    给一个日子键就能取（今天块、昨天那一节都用它）。
//  · `stamps(onDay:currency:)`：那一天这个币种的章（口径同 E2 `today` 里的私有 `todayStamps`：章挂在小票上，按来源小票的
//    币种分街；找不到来源小票的算主街）。
//  · `seals(onDays:)`：落在这些日子里的封（日元街牌子「23 张 · 5 封」）。
//  · `receiptOrdinal(upTo:)`：小票号「No.0411」= 到这一刻为止第几张店里的小票（FIXTURE §8-14「小票号 UI 现算」）。
//  只读，不写库。
//

import Foundation
import SwiftData

extension StreetEngine {

    /// 某一天（日子键 "2026-11-24"）这个币种店里的小票（含退款），按时间先后。
    static func receipts(onDay dayKey: String, currency: String, context: ModelContext) -> [Transaction] {
        guard let start = StreetClock.date(fromDayKey: dayKey) else { return [] }
        let end = DayCloseEngine.nextDay(after: start)
        return E2Ledger.shopReceipts(from: start, to: end, currency: currency, context: context)
    }

    /// 某一天这个币种的章（stamp + noteStamp，未撤销）。
    static func stamps(onDay dayKey: String, currency: String, context: ModelContext) -> Int {
        let cur = E2Ledger.code(currency)
        let predicate = #Predicate<Award> { $0.dayKey == dayKey && $0.revokedAt == nil }
        let awards = ((try? context.fetch(FetchDescriptor<Award>(predicate: predicate))) ?? []).filter(\.countsAsStamp)
        guard !awards.isEmpty else { return 0 }
        let ids = Array(Set(awards.compactMap(\.sourceID)))
        let txPredicate = #Predicate<Transaction> { ids.contains($0.id) }
        let sources = (try? context.fetch(FetchDescriptor<Transaction>(predicate: txPredicate))) ?? []
        var currencyOf: [UUID: String] = [:]
        for t in sources { currencyOf[t.id] = E2Ledger.code(t.currencyCode) }
        let home = E2Ledger.homeCurrency
        return awards.filter { award in
            if let id = award.sourceID, let c = currencyOf[id] { return c == cur }
            return cur == home
        }.count
    }

    /// 落在这些日子（dayKey）里的封（未撤销）。
    static func seals(onDays days: Set<String>, context: ModelContext) -> Int {
        guard !days.isEmpty else { return 0 }
        let seal = AwardKind.seal.rawValue
        let predicate = #Predicate<Award> { $0.kind == seal && $0.revokedAt == nil }
        let rows = (try? context.fetch(FetchDescriptor<Award>(predicate: predicate))) ?? []
        return rows.filter { days.contains($0.dayKey) }.count
    }

    /// 这个币种所有店里小票的日子（日元街牌子数封用）。
    static func receiptDays(currency: String, context: ModelContext) -> Set<String> {
        let cur = E2Ledger.code(currency)
        let rows = E2Ledger.allTransactions(context: context).filter {
            E2Ledger.isShopReceipt($0) && E2Ledger.code($0.currencyCode) == cur
        }
        return Set(rows.map { StreetClock.dayKey($0.date) })
    }

    /// 小票号：到 `date`（含）为止第几张店里的小票（全部币种，按时间）。
    static func receiptOrdinal(upTo date: Date, context: ModelContext) -> Int {
        let predicate = #Predicate<Transaction> { $0.entryKind == nil && $0.date <= date }
        return (try? context.fetchCount(FetchDescriptor<Transaction>(predicate: predicate))) ?? 0
    }

    /// 一共记过几张（街口牌子「1,318 张」—— UI-SPEC §3.10 第 5 点 / 22 屏「写着开张多少天、多少张小票、收摊多少天」）。
    /// 口径：全部小票（含钱庄的行；它们也盖章 —— CONTRACTS §5.1）。
    static func allReceiptCount(context: ModelContext) -> Int {
        (try? context.fetchCount(FetchDescriptor<Transaction>())) ?? 0
    }

    /// 最近一张店里小票的日子（这个日子键之前；「三天没开门了」用）。
    static func lastReceiptDay(before dayKey: String, context: ModelContext) -> String? {
        guard let start = StreetClock.date(fromDayKey: dayKey) else { return nil }
        var descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.entryKind == nil && $0.date < start },
                                                      sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 1
        return ((try? context.fetch(descriptor)) ?? []).first.map { StreetClock.dayKey($0.date) }
    }
}
