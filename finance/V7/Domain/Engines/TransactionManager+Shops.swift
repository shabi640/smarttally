//
//  TransactionManager+Shops.swift
//  finance · v7 引擎 E2（店的管理）
//
//  店（`TransactionCategory`）的写入口。契约 §0：写库只走 `TransactionManager`（扩它，不绕它）——
//  `TransactionManager.swift` 本体不动，E2 要的写法都在这个 extension 里。
//
//  ⚠️ 这里的方法**只改对象、不 save**：调用方（`ShopsEngine`）改完再 `HistoryEngine.record`，
//  record 那一次 save 把改动和回执一起落库，失败整趟 rollback（契约 §1.5 的姿势）。
//
//  店名被抄在库里的地方（改名 / 合并必须一起动，同 1.0 `renameCategory` 那块碑，v7 多了两处）：
//    ① `TransactionCategory.name`  ② `Transaction.category`  ③ `CategoryRule.category`
//    ④ `RecurringTemplate.categoryName`  ⑤ `MonthStatement.linesJSON` 的 shop（只改名跟，合并不改：已打的月结单不动）
//    ⑥ `WarrantyItem.shopName`（保修柜那一行写着在哪家买的）
//  ⛔ 进账行 / 进账模板不算：它们的 category 是进账来源键（`IncomeSource`），不是店，哪怕撞了名也不动。
//

import Foundation
import SwiftData

extension TransactionManager {

    /// 一家店的名字在库里被抄的全部地方（⛔ 纯查询）。
    struct ShopReferences {
        var receipts: [Transaction] = []
        var rules: [CategoryRule] = []
        var templates: [RecurringTemplate] = []
        var statements: [MonthStatement] = []
        var warranties: [WarrantyItem] = []
    }

    /// 按 `categoryFoldKey`（trim + lowercased）找全指向 `name` 的行。`includeStatements == false` 时不取月结单。
    func shopReferences(to name: String, includeStatements: Bool = true) -> ShopReferences {
        let key = Self.categoryFoldKey(name)
        guard !key.isEmpty else { return ShopReferences() }
        var refs = ShopReferences()
        refs.receipts = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).filter {
            Self.categoryFoldKey($0.category) == key && LedgerEntryKind(rawValue: $0.entryKind ?? "") != .income
        }
        refs.rules = ((try? context.fetch(FetchDescriptor<CategoryRule>())) ?? []).filter {
            Self.categoryFoldKey($0.category) == key
        }
        refs.templates = ((try? context.fetch(FetchDescriptor<RecurringTemplate>())) ?? []).filter {
            guard let n = $0.categoryName else { return false }
            return Self.categoryFoldKey(n) == key && LedgerEntryKind(rawValue: $0.entryKind ?? "") != .income
        }
        if includeStatements {
            refs.statements = ((try? context.fetch(FetchDescriptor<MonthStatement>())) ?? []).filter {
                $0.lines.contains { Self.categoryFoldKey($0.shop) == key }
            }
        }
        refs.warranties = ((try? context.fetch(FetchDescriptor<WarrantyItem>())) ?? []).filter {
            guard let n = $0.shopName else { return false }
            return Self.categoryFoldKey(n) == key
        }
        return refs
    }

    /// 改名：①–⑥ 一起换成 `newName`（不 save）。
    func applyShopRename(_ shop: TransactionCategory, to newName: String, references refs: ShopReferences) {
        let oldKey = Self.categoryFoldKey(shop.name)
        for t in refs.receipts { t.category = newName }
        for r in refs.rules { r.category = newName }
        for t in refs.templates { t.categoryName = newName }
        for w in refs.warranties { w.shopName = newName }
        for s in refs.statements {
            s.lines = s.lines.map { line in
                guard Self.categoryFoldKey(line.shop) == oldKey else { return line }
                return MonthStatement.Line(shop: newName, count: line.count, total: line.total)
            }
        }
        shop.name = newName
    }

    /// 合并：小票 / 规则 / 模板 / 保修改指向 `target`；源店关门、额度作废（不 save）。已打的月结单不动。
    func applyShopMerge(source: TransactionCategory, into target: TransactionCategory,
                        references refs: ShopReferences, at now: Date) {
        for t in refs.receipts { t.category = target.name }
        for r in refs.rules { r.category = target.name }
        for t in refs.templates { t.categoryName = target.name }
        for w in refs.warranties { w.shopName = target.name }
        if !source.isClosed { source.closedAt = now }
        source.isClosed = true
        source.monthlyLimit = nil
    }

    /// 关店 / 再开（不 save）：只翻 `isClosed` 与 `closedAt`，小票、额度、顺序都不动。
    func setShopClosed(_ shop: TransactionCategory, _ closed: Bool, at now: Date) {
        shop.isClosed = closed
        shop.closedAt = closed ? now : nil
    }

    /// 按店额度（不 save）。nil = 不要额度。
    func setShopLimit(_ shop: TransactionCategory, _ amount: Double?) {
        shop.monthlyLimit = amount
    }

    /// 街上的顺序（不 save）。
    func setShopSortOrder(_ shop: TransactionCategory, _ order: Int) {
        shop.sortOrder = order
    }

    /// 新开的店补上 `createCategory(named:)` 不管的几格（不 save）：图标、额度、身份去重。
    func configureNewShop(_ shop: TransactionCategory, iconName: String, limit: Double?,
                          others: [TransactionCategory]) {
        shop.iconName = iconName
        shop.monthlyLimit = limit
        shop.isUserCreated = true
        ShopsEngine.makeIdentityUnique(shop, among: others)
    }
}
