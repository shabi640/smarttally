//
//  ShopsEngine+Preview.swift
//  finance · v7 引擎 E2（店的管理）
//
//  合并（30 屏）与关店（34 屏）确认页上那张单子的数。⛔ 纯查询，不写库。
//  判据与真正落库共用 `TransactionManager.shopReferences`（弹层说的和真做的是同一件事）。
//

import Foundation
import SwiftData

extension ShopsEngine {

    /// 30 屏「合并之后」：小票搬几张、这个月目标店变成多少、额度、掌柜以后怎么猜。
    struct MergePreview: Equatable {
        /// 会搬过去的小票（全部时间、全部币种，一张不丢）。
        var receiptCount: Int
        /// 其中本期主币种的店里的小票张数（正数，30 屏「10 张」那种口径）。
        var periodVisits: Int
        /// 合并后目标店本期（主币种）的金额与次数（30 屏「吃饭铺变成 £461.80 · 22 次」）。
        var targetPeriodTotal: Double
        var targetPeriodVisits: Int
        /// 源店作废的额度；目标店自己的额度（没定 = nil）。
        var voidedLimit: Double?
        var targetLimit: Double?
        /// 规则改指向的商家（「以后『星巴克』『Pret』归吃饭铺」），按用过的次数排。
        var redirectedMerchants: [String]
        var templateCount: Int
    }

    static func mergePreview(_ source: TransactionCategory, into target: TransactionCategory,
                             context: ModelContext) -> MergePreview {
        let refs = TransactionManager(context: context).shopReferences(to: source.name, includeStatements: false)
        let cur = E2Ledger.homeCurrency
        let period = E2BillingPeriod.current()
        let inPeriod: (Transaction) -> Bool = {
            period.contains($0.date) && E2Ledger.isShopReceipt($0) && E2Ledger.code($0.currencyCode) == cur
        }
        let sourceRows = refs.receipts.filter(inPeriod)
        let targetKey = E2Ledger.foldKey(target.name)
        let targetRows = E2Ledger.transactions(from: period.start, to: period.end, context: context)
            .filter { inPeriod($0) && E2Ledger.foldKey($0.category) == targetKey }
        let combined = targetRows + sourceRows
        return MergePreview(receiptCount: refs.receipts.count,
                            periodVisits: E2Ledger.visits(sourceRows),
                            targetPeriodTotal: E2Ledger.sum(combined, currency: cur),
                            targetPeriodVisits: E2Ledger.visits(combined),
                            voidedLimit: source.monthlyLimit,
                            targetLimit: target.monthlyLimit,
                            redirectedMerchants: refs.rules.sorted { $0.hitCount > $1.hitCount }.map(\.merchantKeyword),
                            templateCount: refs.templates.count)
    }

    /// 34 屏「关掉咖啡铺？」：小票几张留着、额度、掌柜的规则。
    struct ClosePreview: Equatable {
        var receiptCount: Int
        var limit: Double?
        /// 指向这家店的规则商家（关店不改规则；UI 提醒「可改」）。
        var ruleMerchants: [String]
        var templateCount: Int
    }

    static func closePreview(_ shop: TransactionCategory, context: ModelContext) -> ClosePreview {
        let refs = TransactionManager(context: context).shopReferences(to: shop.name, includeStatements: false)
        return ClosePreview(receiptCount: refs.receipts.count,
                            limit: shop.monthlyLimit,
                            ruleMerchants: refs.rules.sorted { $0.hitCount > $1.hitCount }.map(\.merchantKeyword),
                            templateCount: refs.templates.count)
    }
}
