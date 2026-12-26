//
//  ShopsPageModel.swift
//  finance · v7 U5 店 —— 29 店的管理 / 33 选店 / 24 PLACE 要的店列表（纯查询）+ 36 拖着排的顺序算法（纯函数）
//

import Foundation
import SwiftData

struct ShopsPageModel {

    /// 开着的一家店（街上的顺序）。
    struct Row: Identifiable, Hashable {
        var id: UUID
        var name: String
        var icon: String
        /// 「9 次 · £42 · 额度 £120」这一行小字。
        var small: String
        var visits: Int
        var total: Double
        var limit: Double?
        var isFixed: Bool
        var isUserCreated: Bool
    }

    /// 关掉的一家店。
    struct ClosedRow: Identifiable, Hashable {
        var id: UUID
        var name: String
        /// 「9 月关的 · 3 张小票还在 · 搜得到」。
        var small: String
    }

    var open: [Row]
    var closed: [ClosedRow]
    var currency: String

    // MARK: - 取数

    @MainActor
    static func load(context: ModelContext, lang: String = AppLanguage.current) -> ShopsPageModel {
        let cur = ShopMoney.home
        let running = BillsEngine.groups(context: context).running
        let open = StreetEngine.shops(currency: cur, context: context).map { tile -> Row in
            let shop = tile.category
            let key = TransactionManager.categoryFoldKey(shop.name)
            var fixed: ShopCopy.FixedKind?
            if tile.isFixed {
                let mine = running.filter { TransactionManager.categoryFoldKey($0.categoryName ?? "") == key }
                fixed = mine.contains(where: { !$0.askFirst }) || mine.isEmpty ? .auto : .askFirst
            }
            let limit = shop.monthlyLimit.flatMap { $0 > 0 ? $0 : nil }
            return Row(id: shop.id, name: ShopCopy.name(shop, lang: lang), icon: shop.iconName,
                       small: ShopCopy.shopLine(visits: tile.visits, total: tile.monthTotal, limit: limit,
                                                userCreated: shop.isUserCreated, fixed: fixed, currency: cur, lang: lang),
                       visits: tile.visits, total: tile.monthTotal, limit: limit,
                       isFixed: tile.isFixed, isUserCreated: shop.isUserCreated)
        }
        let manager = TransactionManager(context: context)
        let closed = ShopsEngine.closedShops(context: context).map { shop -> ClosedRow in
            let n = manager.shopReferences(to: shop.name, includeStatements: false).receipts.count
            return ClosedRow(id: shop.id, name: ShopCopy.name(shop, lang: lang),
                             small: closedLine(closedAt: shop.closedAt, receipts: n, lang: lang))
        }
        return ShopsPageModel(open: open, closed: closed, currency: cur)
    }

    /// 「9 月关的 · 3 张小票还在 · 搜得到」/「closed Sep · 3 receipts kept · searchable」（词典 i18n-en-2 29）。
    static func closedLine(closedAt: Date?, receipts: Int, lang: String = AppLanguage.current) -> String {
        let kept = L("\(receipts) 张小票还在", receipts == 1 ? "1 receipt kept" : "\(receipts) receipts kept", lang)
        let tail = L("搜得到", "searchable", lang)
        guard let closedAt else { return "\(kept) · \(tail)" }
        let month = ShopCopy.monthName(closedAt, lang: lang)
        return L("\(month)关的 · \(kept) · \(tail)", "closed \(month) · \(kept) · \(tail)", lang)
    }
}

// MARK: - 36 拖着排

/// 拖着排的顺序算法（和视图无关，单测直接测）。
enum ShopReorder {

    /// 把 `id` 从原来的位置拿出来，插到「其余的店」里第 `index` 个位置（0 = 最前）。越界钳到两端。
    static func move(_ ids: [UUID], id: UUID, to index: Int) -> [UUID] {
        guard ids.contains(id) else { return ids }
        var rest = ids.filter { $0 != id }
        rest.insert(id, at: min(max(index, 0), rest.count))
        return rest
    }

    /// 拖动中：被拖的那一行的中心落在哪 ⇒ 插到「其余的店」里第几个。
    /// - Parameters:
    ///   - frames: 拖之前（原来的排法）每一行的竖向范围（minY, maxY），按街上的顺序；
    ///   - dragged: 被拖的是第几行；
    ///   - centerY: 被拖那一行现在的中心（原来的中心 + 手指挪的距离）。
    /// - Returns: 其余的行里，中心在 `centerY` 之上的有几行。
    static func targetIndex(frames: [(minY: CGFloat, maxY: CGFloat)], dragged: Int, centerY: CGFloat) -> Int {
        var n = 0
        for (i, f) in frames.enumerated() where i != dragged {
            if (f.minY + f.maxY) / 2 < centerY { n += 1 }
        }
        return n
    }
}
