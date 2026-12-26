//
//  ShopsEngine.swift
//  finance · v7 引擎 E2（契约 §5.2）
//
//  店的管理（UI-SPEC §3.11「自己开店」、§3.12「店的管理」、弹层 32 / 33 / 34 / 36 / 41）：
//  开 / 改名 / 合并 / 关 / 再开 / 排序 / 定额度，**全部可撤销**（写回执 + 撤销载荷），全部 `post(.shopsChanged)`
//  （定额度另发 `.limitChanged`）。钱庄不是店，这里不管它。
//
//  撤销载荷（执行器在 E5，逆序执行 ops；这里只用「按 name 找得到行」的写法，免得执行器去猜）：
//  · 开新店：`[.deleteCategory(name: 新店), …被挤开的店 .patchCategory]`
//  · 改名：`[.restoreCategory(旧行), .deleteCategory(name: 新名), .recategorize(新名 → 旧名, 小票), …规则 / 账单 / 保修 .patch*]`
//    —— 逆序执行 = 先把规则 / 账单 / 保修 / 小票改回旧名，再删掉新名那一行、按快照放回旧名那一行。
//    ⚠️ 没用契约注释里的 `.patchCategory(before:)`：它按 name 找行，而改名后库里已经没有旧名那一行了。
//    ⚠️ 月结单的行没有 UndoOp 可写：改名撤销之后由 `install()` 登记的处理器把行里的新名字换回旧名字（见 E2-NOTES）。
//  · 合并：`[.recategorize(目标 → 源, 小票), .patchCategory(源店的旧样子), …规则 / 账单 / 保修 .patch*]`
//  · 关店 / 再开 / 定额度：`[.patchCategory(before)]`；排序：每家动了顺序的店一条 `.patchCategory(before)`。
//

import Foundation
import SwiftData

enum ShopsEngine {

    enum ShopError: Error, Equatable {
        case emptyName
        /// 「Bank / 钱庄」留给钱庄（钱庄的行 `category == "Bank"`）。
        case reservedName(String)
        /// 这个名字已经是一家店（`ShopNaming.resolve` 认得：规范名、中文名、英文名、带「铺」的叫法、大小写）。
        case duplicateName(String)
        case sameShop
        /// 不能并进一家关掉的店。
        case targetClosed
        case alreadyClosed
        case notClosed
        case invalidLimit
        case invalidOrder
        /// 什么都没变（同名改名、同样的额度、顺序没动）：不写回执。
        case unchanged
    }

    /// 契约约定的登记口。现在是空的：改名被撤销后月结单行里的名字由 E5 的撤销执行器一起改回
    /// （`HistoryEngine+Undo` 文件头「改名的撤销」；原来这里登记的补救处理器 T 于 2026-11-09 按 E5-NOTES ⑤-1 删掉）。
    static func install() {}

    // MARK: - 读

    /// 店表里的全部行（含关掉的），按街上的顺序（`sortOrder`，同序按名字）。
    static func allShops(context: ModelContext) -> [TransactionCategory] {
        let rows = (try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []
        return rows.sorted { $0.sortOrder != $1.sortOrder ? $0.sortOrder < $1.sortOrder : $0.name < $1.name }
    }

    /// 街上开着的店（按顺序）。
    static func openShops(context: ModelContext) -> [TransactionCategory] {
        allShops(context: context).filter { isStreetShop($0) && !$0.isClosed }
    }

    /// 关掉的店（29 屏「关掉的店」，按关店时间倒序）。
    static func closedShops(context: ModelContext) -> [TransactionCategory] {
        allShops(context: context).filter { isStreetShop($0) && $0.isClosed }
            .sorted { ($0.closedAt ?? .distantPast) > ($1.closedAt ?? .distantPast) }
    }

    /// 这一行是不是街上的一家店。⛔ 不是：钱庄（"Bank"）、进账来源键（salary…——1.0 的 `save` 会给任何 category 补一行店表，
    /// 进账 / 欠条行走 `save` 时会留下这种行）、1.0 的「未分类」哨兵。
    static func isStreetShop(_ c: TransactionCategory) -> Bool {
        let key = E2Ledger.foldKey(c.name)
        guard !key.isEmpty, key != "uncategorized" else { return false }
        if key == E2Ledger.foldKey(DefaultShops.bankCategoryName) { return false }
        if IncomeSource(rawValue: c.name) != nil { return false }
        return true
    }

    /// 默认九家（05 屏的顺序）。`name` = 库里存的英文规范名；`zh` / `en` = 两种语言的显示名。
    /// `lang` 只为契约签名保留（两种语言给的是同一份）。
    static func defaultShops(lang: String = AppLanguage.current)
    -> [(name: String, systemKey: String, iconName: String, zh: String, en: String)] {
        DefaultShops.all.sorted { $0.sortOrder < $1.sortOrder }
            .map { (name: $0.canonicalName, systemKey: $0.systemKey, iconName: $0.iconName, zh: $0.zh, en: $0.canonicalName) }
    }

    // MARK: - 写

    /// 新用户第一次打开：店表为空时种下默认九家（`TransactionManager.seedDefaultCategoriesIfEmpty`）。
    static func seedIfEmpty(context: ModelContext) throws {
        let before = (try? context.fetchCount(FetchDescriptor<TransactionCategory>())) ?? 0
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: context)
        if before == 0 { StreetEvents.post(.shopsChanged, context: context) }
    }

    /// 开新店（24 屏）：走 `TransactionManager.createCategory(named:)`，再补图标 / 额度；默认排在街尾，
    /// 给了 `placeAfter` 就插在那家后面（24 屏「放在玩乐旁边」）。重名 → `.duplicateName`。
    @discardableResult
    static func create(name: String, iconName: String, limit: Double?,
                       placeAfter: TransactionCategory? = nil, actor: ChangeActor = .me,
                       context: ModelContext) throws -> (TransactionCategory, ChangeRecord) {
        let clean = ST.straightQuotes(name.trimmingCharacters(in: .whitespacesAndNewlines))   // 店名里的弯引号也统一成直的（总控 11-09）
        guard !clean.isEmpty else { throw ShopError.emptyName }
        guard !isReservedName(clean) else { throw ShopError.reservedName(clean) }
        if let limit { guard limit.isFinite, limit > 0, limit < 1e12 else { throw ShopError.invalidLimit } }
        guard ShopNaming.resolve(clean, context: context) == nil else { throw ShopError.duplicateName(clean) }

        let manager = TransactionManager(context: context)
        guard let landed = try manager.createCategory(named: clean),
              let shop = allShops(context: context).first(where: { $0.name == landed }) else {
            throw ShopError.duplicateName(clean)
        }
        let others = allShops(context: context).filter { $0 !== shop }
        manager.configureNewShop(shop, iconName: iconName.isEmpty ? "unfiled" : iconName,
                                 limit: limit, others: others)

        var ops: [UndoOp] = [.deleteCategory(name: shop.name)]
        if let anchor = placeAfter, anchor !== shop {
            let slot = anchor.sortOrder + 1
            for other in others where other.sortOrder >= slot {
                ops.append(.patchCategory(before: CategorySnapshot(other)))
                manager.setShopSortOrder(other, other.sortOrder + 1)
            }
            manager.setShopSortOrder(shop, slot)
        }

        let detail: (zh: String, en: String)? = limit.map {
            let text = E2Copy.money($0, E2Ledger.homeCurrency)
            return ("额度 \(text) / 月", "Limit \(text) / month")
        }
        let record = try HistoryEngine.record(kind: .addShop, actor: actor,
                                              title: ("开新店 \(E2Copy.shopZh(shop))", "Opened \(E2Copy.shopEn(shop))"),
                                              detail: detail, undo: UndoPlan(ops: ops),
                                              entityIDs: [shop.shopID], context: context)
        StreetEvents.post(.shopsChanged, context: context)
        return (shop, record)
    }

    /// 改名（32 屏）：店名、小票、规则（掌柜的猜词）、固定账单、月结单的行、保修柜一起换；默认店改名后 `systemKey` 保留。
    /// 新名字已经是别的店 → `.duplicateName`；和现在一样 → `.unchanged`。
    @discardableResult
    static func rename(_ shop: TransactionCategory, to newName: String, actor: ChangeActor = .me,
                       context: ModelContext) throws -> ChangeRecord {
        let clean = ST.straightQuotes(newName.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !clean.isEmpty else { throw ShopError.emptyName }
        guard clean != shop.name else { throw ShopError.unchanged }
        guard !isReservedName(clean) else { throw ShopError.reservedName(clean) }
        if let hit = ShopNaming.resolve(clean, context: context), hit !== shop {
            throw ShopError.duplicateName(clean)
        }
        let cleanKey = E2Ledger.foldKey(clean)
        if allShops(context: context).contains(where: { $0 !== shop && E2Ledger.foldKey($0.name) == cleanKey }) {
            throw ShopError.duplicateName(clean)
        }
        try E2Ledger.ensureWritable()

        let manager = TransactionManager(context: context)
        let oldName = shop.name
        let oldZh = E2Copy.shopZh(shop), oldEn = E2Copy.shopEn(shop)
        let before = CategorySnapshot(shop)
        let refs = manager.shopReferences(to: oldName)
        let receiptIDs = refs.receipts.map(\.id)
        var ops: [UndoOp] = [.restoreCategory(before),
                             .deleteCategory(name: clean),
                             .recategorize(fromShop: clean, toShop: oldName, receiptIDs: receiptIDs)]
        ops += refs.rules.map { .patchRule(before: RuleSnapshot($0)) }
        ops += refs.templates.map { .patchTemplate(before: TemplateSnapshot($0)) }
        ops += refs.warranties.map { .patchWarranty(before: WarrantySnapshot($0)) }

        manager.applyShopRename(shop, to: clean, references: refs)

        let n = refs.receipts.count, r = refs.rules.count, b = refs.templates.count, s = refs.statements.count
        let record = try HistoryEngine.record(
            kind: .renameShop, actor: actor,
            title: ("改名 \(oldZh) → \(E2Copy.nameZh(clean))", "Renamed \(oldEn) → \(E2Copy.nameEn(clean))"),
            detail: ("小票 \(n) 张 · 规则 \(r) 条 · 账单 \(b) 条 · 月结单 \(s) 张跟着换",
                     "\(n) receipts · \(r) rules · \(b) bills · \(s) statements follow"),
            undo: UndoPlan(ops: ops), entityIDs: [shop.shopID] + receiptIDs, context: context)
        StreetEvents.post(.shopsChanged, context: context)
        return record
    }

    /// 合并（30 屏）：源店的小票全部搬进目标店（一张不丢）、规则 / 固定账单 / 保修改指向目标、
    /// 源店关门（`isClosed`）并作废额度；已打的月结单不动；章和目录不动。可撤销。
    @discardableResult
    static func merge(_ source: TransactionCategory, into target: TransactionCategory, actor: ChangeActor = .me,
                      context: ModelContext) throws -> ChangeRecord {
        guard source !== target, E2Ledger.foldKey(source.name) != E2Ledger.foldKey(target.name) else {
            throw ShopError.sameShop
        }
        guard !target.isClosed else { throw ShopError.targetClosed }
        try E2Ledger.ensureWritable()

        let manager = TransactionManager(context: context)
        let refs = manager.shopReferences(to: source.name, includeStatements: false)
        let receiptIDs = refs.receipts.map(\.id)
        let voidedLimit = source.monthlyLimit
        var ops: [UndoOp] = [.recategorize(fromShop: target.name, toShop: source.name, receiptIDs: receiptIDs),
                             .patchCategory(before: CategorySnapshot(source))]
        ops += refs.rules.map { .patchRule(before: RuleSnapshot($0)) }
        ops += refs.templates.map { .patchTemplate(before: TemplateSnapshot($0)) }
        ops += refs.warranties.map { .patchWarranty(before: WarrantySnapshot($0)) }

        let srcZh = E2Copy.shopZh(source), srcEn = E2Copy.shopEn(source)
        manager.applyShopMerge(source: source, into: target, references: refs, at: StreetClock.now())

        var detailZh = "\(receiptIDs.count) 张搬过去"
        var detailEn = "\(receiptIDs.count) moved"
        if let voided = voidedLimit {
            let text = E2Copy.money(voided, E2Ledger.homeCurrency)
            detailZh += " · 额度 \(text) 作废"
            detailEn += " · \(text) limit dropped"
        }
        if !refs.rules.isEmpty {
            detailZh += " · 规则 \(refs.rules.count) 条改指向"
            detailEn += " · \(refs.rules.count) rules redirected"
        }
        let record = try HistoryEngine.record(
            kind: .mergeShops, actor: actor,
            title: ("合并 \(srcZh) → \(E2Copy.shopZh(target))", "Merged \(srcEn) → \(E2Copy.shopEn(target))"),
            detail: (detailZh, detailEn),
            undo: UndoPlan(ops: ops), entityIDs: [target.shopID, source.shopID] + receiptIDs, context: context)
        StreetEvents.post(.shopsChanged, context: context)
        if voidedLimit != nil { StreetEvents.post(.limitChanged(shopName: source.name), context: context) }
        return record
    }

    /// 关店（34 屏）：只翻 `isClosed`（招牌收起来）；小票一张不删、搜得到；额度与顺序原样留着（再开时回来）。
    @discardableResult
    static func close(_ shop: TransactionCategory, actor: ChangeActor = .me,
                      context: ModelContext) throws -> ChangeRecord {
        guard !shop.isClosed else { throw ShopError.alreadyClosed }
        try E2Ledger.ensureWritable()
        let before = CategorySnapshot(shop)
        TransactionManager(context: context).setShopClosed(shop, true, at: StreetClock.now())
        let record = try HistoryEngine.record(
            kind: .closeShop, actor: actor,
            title: ("关店 \(E2Copy.shopZh(shop))", "Closed \(E2Copy.shopEn(shop))"),
            detail: ("招牌收起来 · 小票一张不删", "Sign down · every receipt stays"),
            undo: UndoPlan(.patchCategory(before: before)), entityIDs: [shop.shopID], context: context)
        StreetEvents.post(.shopsChanged, context: context)
        return record
    }

    /// 再开（29 屏「关掉的店 · 再开」）：只翻 `isClosed`，回到原来的位置。
    @discardableResult
    static func reopen(_ shop: TransactionCategory, actor: ChangeActor = .me,
                       context: ModelContext) throws -> ChangeRecord {
        guard shop.isClosed else { throw ShopError.notClosed }
        try E2Ledger.ensureWritable()
        let before = CategorySnapshot(shop)
        TransactionManager(context: context).setShopClosed(shop, false, at: StreetClock.now())
        let record = try HistoryEngine.record(
            kind: .reopenShop, actor: actor,
            title: ("再开 \(E2Copy.shopZh(shop))", "Reopened \(E2Copy.shopEn(shop))"),
            detail: nil,
            undo: UndoPlan(.patchCategory(before: before)), entityIDs: [shop.shopID], context: context)
        StreetEvents.post(.shopsChanged, context: context)
        return record
    }

    /// 排序（36 屏拖着排）：`ids` = 新顺序（传开着的店的完整列表）；没列到的店（关掉的…）按原相对顺序接在后面。
    @discardableResult
    static func reorder(_ ids: [UUID], actor: ChangeActor = .me, context: ModelContext) throws -> ChangeRecord {
        guard !ids.isEmpty, Set(ids).count == ids.count else { throw ShopError.invalidOrder }
        let all = allShops(context: context)
        var ordered: [TransactionCategory] = []
        for id in ids {
            guard let shop = all.first(where: { $0.shopID == id }) else { throw ShopError.invalidOrder }
            ordered.append(shop)
        }
        let rest = all.filter { shop in !ordered.contains { $0 === shop } }
        try E2Ledger.ensureWritable()

        let manager = TransactionManager(context: context)
        var ops: [UndoOp] = []
        for (index, shop) in (ordered + rest).enumerated() where shop.sortOrder != index {
            ops.append(.patchCategory(before: CategorySnapshot(shop)))
            manager.setShopSortOrder(shop, index)
        }
        guard !ops.isEmpty else { throw ShopError.unchanged }
        let record = try HistoryEngine.record(
            kind: .reorderShops, actor: actor,
            title: ("排了街上的顺序", "Reordered the street"),
            detail: nil,
            undo: UndoPlan(ops: ops), entityIDs: ordered.map(\.shopID), context: context)
        StreetEvents.post(.shopsChanged, context: context)
        return record
    }

    /// 定额度（41 屏）：`amount == nil` = 不要额度（回执 `.removeLimit`）。可撤销，`post(.limitChanged)`。
    @discardableResult
    static func setLimit(_ shop: TransactionCategory, amount: Double?, actor: ChangeActor = .me,
                         context: ModelContext) throws -> ChangeRecord {
        if let amount { guard amount.isFinite, amount > 0, amount < 1e12 else { throw ShopError.invalidLimit } }
        guard amount != shop.monthlyLimit else { throw ShopError.unchanged }
        try E2Ledger.ensureWritable()
        let before = CategorySnapshot(shop)
        let old = shop.monthlyLimit
        TransactionManager(context: context).setShopLimit(shop, amount)

        let cur = E2Ledger.homeCurrency
        let zh = E2Copy.shopZh(shop), en = E2Copy.shopEn(shop)
        let title: (zh: String, en: String)
        switch (old, amount) {
        case let (old?, new?):
            let (o, n) = (E2Copy.money(old, cur), E2Copy.money(new, cur))
            title = ("改额度 \(zh) \(o) → \(n)", "Limit: \(en) \(o) → \(n)")
        case let (nil, new?):
            let n = E2Copy.money(new, cur)
            title = ("定额度 \(zh) \(n)", "Limit: \(en) \(n)")
        default:
            title = ("不要额度 \(zh)", "Limit off: \(en)")
        }
        let record = try HistoryEngine.record(
            kind: amount == nil ? .removeLimit : .setLimit, actor: actor,
            title: title, detail: nil,
            undo: UndoPlan(.patchCategory(before: before)), entityIDs: [shop.shopID], context: context)
        StreetEvents.post(.limitChanged(shopName: shop.name), context: context)
        return record
    }

    // MARK: - 内部

    static func isReservedName(_ name: String) -> Bool {
        let key = E2Ledger.foldKey(name)
        return key == E2Ledger.foldKey(DefaultShops.bankCategoryName) || key == "钱庄"
    }
}
