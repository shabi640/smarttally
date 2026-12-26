//
//  RulesEngine+Keeper.swift
//  finance · v7 屏幕组 U6 —— 57 / 59 要的两个只读口（E5 的 `RulesEngine` 没有；照 U-COMMON「引擎缺一个方法 → 自己目录写 extension」）
//
//  · `rule(id:)`：`.rule(UUID)` 路由、52 屏点规则那几条回执，手里只有规则的 id。
//  · `receiptCount(merchant:inShop:)`：59 屏选店那一栏「现在这家 · 9 张 Pret」—— 现在这家店里有几张这个商家的小票
//    （同一个商家 = `TransactionManager.normalizeMerchant` 相等，同 E5 规则的判据；只数店里的小票：普通 + 报销，
//    进账 / 借还 / 金库的行不是店里的）。⛔ 纯读，不碰库。
//

import Foundation
import SwiftData

extension RulesEngine {

    /// 按 id 找一条规则（找不到 = 已经删了）。
    static func rule(id: UUID, context: ModelContext) -> CategoryRule? {
        let descriptor = FetchDescriptor<CategoryRule>(predicate: #Predicate { $0.id == id })
        return (try? context.fetch(descriptor))?.first
    }

    /// 这家店里有几张这个商家的小票（全部时间）。
    static func receiptCount(merchant: String, inShop shop: TransactionCategory, context: ModelContext) -> Int {
        let key = TransactionManager.normalizeMerchant(merchant)
        guard !key.isEmpty else { return 0 }
        let shopKey = TransactionManager.categoryFoldKey(shop.name)
        let reimbursable = LedgerEntryKind.reimbursable.rawValue
        let rows = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        var normalized: [String: String] = [:]
        return rows.filter { t in
            guard t.entryKind == nil || t.entryKind == reimbursable,
                  TransactionManager.categoryFoldKey(t.category) == shopKey else { return false }
            let n: String
            if let cached = normalized[t.merchant] { n = cached } else {
                n = TransactionManager.normalizeMerchant(t.merchant)
                normalized[t.merchant] = n
            }
            return n == key
        }.count
    }
}
