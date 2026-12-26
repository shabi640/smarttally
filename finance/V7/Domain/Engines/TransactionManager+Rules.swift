//
//  TransactionManager+Rules.swift
//  finance · v7 引擎 E5（掌柜的规则）
//
//  规则（`CategoryRule`）的写入口与查询。契约 §0：写库只走 `TransactionManager`（扩它，不绕它）——
//  `TransactionManager.swift` 本体基本不动，v7 要的写法都在这个 extension 里（1.1 的两处例外：`suggestCategory` 关店那句、
//  `save` 里新小票落库时给规则记「用过一次」的那几行，判据在下面的 `ruleThatPlaced`）。
//
//  ⚠️ 写方法**只改对象、不 save**（同 E2 `TransactionManager+Shops`）：调用方（`RulesEngine`）改完再 `HistoryEngine.record`，
//  record 那一次 save 把改动和回执一起落库，失败整趟 rollback（契约 §1.5 的姿势）。
//  ⚠️ 不用 1.0 的 `upsertRule` / `learnRuleIfAbsent` / `recategorizeMerchantHistory`：它们自己 save、写 1.0 的自动备份，
//  而且 upsert 会顺着模糊匹配改到**另一条**规则上（v7「同商家只一条」按归一化商家名认，见 `RulesEngine` 文件头）。
//  判据照旧共用 1.0 的那一份：同一个商家 = `normalizeMerchant` 相等；谁管一笔账 = `match`（三级：精确 → 归一化 → 包含）。
//

import Foundation
import SwiftData

extension TransactionManager {

    /// 降级库（打不开、退了内存库）不写：内存里改的规则一退出就没了，而回执会说「改好了」。
    func ensureRulesWritable() throws {
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }
    }

    // MARK: - 查询（⛔ 纯读）

    /// 同一个商家（`normalizeMerchant` 相等）的全部规则，最早建的在前（upsert 留第一条，其余是重复行）。
    func rules(sameMerchantAs merchant: String) -> [CategoryRule] {
        let key = Self.normalizeMerchant(merchant)
        guard !key.isEmpty else { return [] }
        return allRules()
            .filter { !$0.isDeleted && Self.normalizeMerchant($0.merchantKeyword) == key }
            .sorted { $0.createdAt != $1.createdAt ? $0.createdAt < $1.createdAt : $0.merchantKeyword < $1.merchantKeyword }
    }

    /// 搬历史的候选：`rule` 从今往后会管到的、现在不在 `target` 店里的店里的小票。
    ///
    /// · 谁管一笔账 = 全表竞争（`match(商家, 全部规则)` 的赢家就是这一条），与 1.0 `historyRecategorizeCandidates`
    ///   跟随规则那一档同一个判据（理由在那里：单看一条规则会把归另一条管的账改走）。`rule` 可以是还没进库的候选。
    /// · 只动店里的小票：普通小票与报销（报销行留在原来那家店，48 屏）；进账 / 借还 / 金库的行不是店里的。
    func ruleHistoryCandidates(for rule: CategoryRule, target: String) -> [Transaction] {
        var rules = allRules().filter { !$0.isDeleted && $0.id != rule.id }
        let at = rules.firstIndex { $0.merchantKeyword > rule.merchantKeyword } ?? rules.count
        rules.insert(rule, at: at)
        let targetKey = Self.categoryFoldKey(target)
        let reimbursable = LedgerEntryKind.reimbursable.rawValue
        let rows = (try? context.fetch(FetchDescriptor<Transaction>(
            sortBy: [SortDescriptor(\.date), SortDescriptor(\.createdAt)]))) ?? []
        var verdict: [String: Bool] = [:]       // 同一个商家写法只判一次（normalizeMerchant 是几次正则替换）
        return rows.filter { t in
            guard !t.isDeleted, t.entryKind == nil || t.entryKind == reimbursable else { return false }
            guard Self.categoryFoldKey(t.category) != targetKey else { return false }
            let merchant = t.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !merchant.isEmpty else { return false }
            if let hit = verdict[merchant] { return hit }
            let hit = Self.match(merchant, in: [rule]) != nil && Self.match(merchant, in: rules)?.id == rule.id
            verdict[merchant] = hit
            return hit
        }
    }

    /// 这个商家以前的小票最常在哪家店（店里的小票；同一个归一化商家名；张数多的赢，平手看最近一张）。
    /// 掌柜「按名字猜」的依据（57 屏：没规则的商家掌柜按名字猜）。没有 → nil。
    func usualShop(forMerchant merchant: String) -> String? {
        let key = Self.normalizeMerchant(merchant)
        guard !key.isEmpty else { return nil }
        let rows = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.entryKind == nil }))) ?? []
        var normalized: [String: String] = [:]
        var tally: [String: (count: Int, last: Date, name: String)] = [:]
        for t in rows {
            let raw = t.merchant
            let n: String
            if let cached = normalized[raw] { n = cached } else { n = Self.normalizeMerchant(raw); normalized[raw] = n }
            guard n == key, Self.isMeaningfulCategory(t.category) else { continue }
            let shopKey = Self.categoryFoldKey(t.category)
            let old = tally[shopKey]
            tally[shopKey] = ((old?.count ?? 0) + 1, max(old?.last ?? .distantPast, t.date), old?.name ?? t.category)
        }
        return tally.values.max { ($0.count, $0.last) < ($1.count, $1.last) }?.name
    }

    // MARK: - 写（⛔ 不 save）

    /// 新建一条规则。
    @discardableResult
    func insertRule(merchant: String, category: String, userDefined: Bool, createdAt: Date) -> CategoryRule {
        let rule = CategoryRule(merchantKeyword: merchant, category: category,
                                isUserDefined: userDefined, createdAt: createdAt, hitCount: 0)
        context.insert(rule)
        return rule
    }

    /// 改指向（店）与来源（掌柜学的 / 你定的）。
    func pointRule(_ rule: CategoryRule, to category: String, userDefined: Bool) {
        if rule.category != category { rule.category = category }
        if rule.isUserDefined != userDefined { rule.isUserDefined = userDefined }
    }

    /// 删一条规则（物理删；撤销靠回执里的 `.restoreRule` 快照）。
    func removeRule(_ rule: CategoryRule) {
        context.delete(rule)
    }

    /// 用过一次（57 屏「用过 41 次」）。只改对象、不 save。
    /// ⚠️ 只在「真落库」的写入口里调（`TransactionManager.save` 的新小票那一刻；`ReceiptWriter.pay` / `BillsEngine.postPeriod`
    /// 写成功之后走 `countRuleUse`），⛔ 预填 / 预览 / 猜店（`RulesEngine.guess`、`applyingCategoryRule`、`KeeperEngine.makeDraft`）不许调：
    /// 那些函数一笔账里会调好几次，调几次数几次。撤销不减（`HistoryEngine+UndoCheck` 文件头：不写回执、撤销不比）。
    func bumpRuleHit(_ rule: CategoryRule) {
        rule.hitCount += 1
    }

    /// 一张刚落库（或正要落库）的店里小票，它的店是不是「规则替你定的」：商家名非空、此刻命中一条指向开着的店的规则
    /// （`openShopRule`：三级匹配），而且小票最后存下的店 `shop` 就是这条规则指向的那家（折叠键相等，或两边解析到同一家店）
    /// ⇒ 返回那条规则（该算它用过一次）；否则 nil。纯读。
    /// · 用户确认前把店改成别家 ⇒ 店对不上 ⇒ nil。
    /// · 规则存的是哨兵「Uncategorized」（历史数据）按没有规则；指向关着的店的规则 `openShopRule` 已经当没命中。
    func ruleThatPlaced(merchant: String, in shop: String) -> CategoryRule? {
        let clean = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, Self.isMeaningfulCategory(shop),
              let rule = openShopRule(for: clean), Self.isMeaningfulCategory(rule.category) else { return nil }
        if Self.categoryFoldKey(rule.category) == Self.categoryFoldKey(shop) { return rule }
        if let a = ShopNaming.resolve(rule.category, context: context), let b = ShopNaming.resolve(shop, context: context),
           a.id == b.id {
            return rule
        }
        return nil
    }

    /// 小票已经落库之后补算一次：+1 并 save；存不下去就 rollback、什么都不说（账已经写成了，丢一次计数不值得吓用户）。
    /// 给「小票的写入不是 `TransactionManager.save`」的两处用（`ReceiptWriter.pay`、`BillsEngine.postPeriod`）：
    /// 它们的写入走 `HistoryEngine.record`，回执失败会删掉小票，所以计数必须等写成功之后再算（⛔ 别夹在 insert 和 commit 中间）。
    func countRuleUse(_ rule: CategoryRule) {
        guard (try? ensureRulesWritable()) != nil, !rule.isDeleted else { return }
        bumpRuleHit(rule)
        do {
            try context.save()
        } catch {
            context.rollback()
        }
    }

    /// 把这些小票搬进 `target` 店，返回按原来的店分组的 id（撤销用：`.recategorize(target → 原店)`），组按店名排。
    func moveReceipts(_ rows: [Transaction], to target: String) -> [(from: String, ids: [UUID])] {
        var groups: [String: [UUID]] = [:]
        for t in rows where t.category != target {
            groups[t.category, default: []].append(t.id)
            t.category = target
        }
        return groups.keys.sorted().map { (from: $0, ids: groups[$0] ?? []) }
    }
}
