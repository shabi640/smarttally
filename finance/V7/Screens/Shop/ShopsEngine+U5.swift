//
//  ShopsEngine+U5.swift
//  finance · v7 U5 店 —— 屏幕组补的两个引擎方法（U-COMMON：引擎缺方法就在自己目录写 extension，写进 NOTES）
//
//  ① `suggestedTarget(for:)`：30 合并开出来时默认「并进这家」、34 关店后规则改指向哪家。
//  ② `closeShop(_:voidLimit:redirectRulesTo:)`：34 关店 —— 稿图那张单子写的是「额度 £120 作废」「「星巴克」以后归吃饭铺（可改）」，
//     E2 的 `close` 只翻 isClosed（E2-NOTES ③-6 自己点了这处出入，留给总控）。为了单子上每一行都是真的，
//     这里多做两件：额度作废、指向它的规则改指向另一家；仍是**一条回执、一次撤销全回来**（载荷 = 店的整行快照 + 每条规则的快照）。
//     总控若把这两件收进 E2 的 `close`，这个方法可以删，34 改调 `close`。
//

import Foundation
import SwiftData

extension ShopsEngine {

    /// 默认的「另一家」：开着的店里（不含 `source` 自己），和 `source` **共有商家**的小票最多的那家
    /// （咖啡铺 → 吃饭铺：Pret 两家都去过；稿图 30 / 33 / 34 都是吃饭铺）；
    /// 一家都不共有 → 本期主币种金额最多的非固定账单店；再没有 → 街上第一家。没有别的店 → nil。
    static func suggestedTarget(for source: TransactionCategory, context: ModelContext) -> TransactionCategory? {
        let sourceKey = TransactionManager.categoryFoldKey(source.name)
        let candidates = openShops(context: context).filter {
            $0 !== source && TransactionManager.categoryFoldKey($0.name) != sourceKey
        }
        guard !candidates.isEmpty else { return nil }

        let rows = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).filter(\.countsTowardSpending)
        let merchantsOfSource = Set(rows.lazy
            .filter { TransactionManager.categoryFoldKey($0.category) == sourceKey }
            .map { TransactionManager.normalizeMerchant($0.merchant) }
            .filter { !$0.isEmpty })
        if !merchantsOfSource.isEmpty {
            var score: [String: Int] = [:]
            for t in rows where merchantsOfSource.contains(TransactionManager.normalizeMerchant(t.merchant)) {
                score[TransactionManager.categoryFoldKey(t.category), default: 0] += 1
            }
            // 同分取街上靠前的那家（candidates 已按街上的顺序）。
            var best: (shop: TransactionCategory, n: Int)?
            for c in candidates {
                let n = score[TransactionManager.categoryFoldKey(c.name)] ?? 0
                if n > 0, n > (best?.n ?? 0) { best = (c, n) }
            }
            if let best { return best.shop }
        }

        let tiles = StreetEngine.shops(currency: ShopMoney.home, context: context)
        var richest: (shop: TransactionCategory, total: Double)?
        for tile in tiles where !tile.isFixed && tile.monthTotal > 0 {
            guard candidates.contains(where: { $0 === tile.category }) else { continue }
            if tile.monthTotal > (richest?.total ?? 0) { richest = (tile.category, tile.monthTotal) }
        }
        return richest?.shop ?? candidates.first
    }

    /// 34 关店：招牌收起来（小票一张不删、搜得到）+ 额度作废 + 指向它的规则改指向 `target`（「可改」：57 掌柜的规则里能改回去）。
    /// 一条回执（kind `.closeShop`），撤销 = 店的整行（含 isClosed / closedAt / 额度）回来 + 每条规则回到原来的店。
    /// `target` 为 nil、关着、或就是它自己 ⇒ 规则不动（掌柜以后重新猜）。
    @discardableResult
    static func closeShop(_ shop: TransactionCategory, voidLimit: Bool = true,
                          redirectRulesTo target: TransactionCategory?, actor: ChangeActor = .me,
                          context: ModelContext) throws -> ChangeRecord {
        guard !shop.isClosed else { throw ShopError.alreadyClosed }
        guard !SharedModelContainer.shared.isDegraded else { throw LedgerIntentError.databaseUnavailable }

        let manager = TransactionManager(context: context)
        let shopKey = TransactionManager.categoryFoldKey(shop.name)
        var ops: [UndoOp] = [.patchCategory(before: CategorySnapshot(shop))]

        var redirected: [CategoryRule] = []
        if let target, target !== shop, !target.isClosed,
           TransactionManager.categoryFoldKey(target.name) != shopKey {
            for rule in manager.shopReferences(to: shop.name, includeStatements: false).rules {
                ops.append(.patchRule(before: RuleSnapshot(rule)))
                manager.pointRule(rule, to: target.name, userDefined: rule.isUserDefined)
                redirected.append(rule)
            }
        }
        let voided = voidLimit ? shop.monthlyLimit : nil
        manager.setShopClosed(shop, true, at: StreetClock.now())
        if voided != nil { manager.setShopLimit(shop, nil) }

        let cur = ShopMoney.home
        var detailZh = "招牌收起来 · 小票一张不删"
        var detailEn = "Sign down · every receipt stays"
        if let voided {
            let text = ShopMoney.trimmed(voided, cur)
            detailZh += " · 额度 \(text) 作废"
            detailEn += " · \(text) limit dropped"
        }
        if let target, !redirected.isEmpty {
            detailZh += " · 规则 \(redirected.count) 条改指向\(ShopCopy.pu(target, lang: "zh-Hans"))"
            detailEn += " · \(redirected.count) rule\(redirected.count == 1 ? "" : "s") now point to \(ShopCopy.name(target, lang: "en"))"
        }
        let record = try HistoryEngine.record(
            kind: .closeShop, actor: actor,
            title: ("关店 \(ShopCopy.pu(shop, lang: "zh-Hans"))", "Closed \(ShopCopy.name(shop, lang: "en"))"),
            detail: (detailZh, detailEn),
            undo: UndoPlan(ops: ops), entityIDs: [shop.id] + redirected.map(\.id), context: context)
        StreetEvents.post(.shopsChanged, context: context)
        if voided != nil { StreetEvents.post(.limitChanged(shopName: shop.name), context: context) }
        return record
    }
}
