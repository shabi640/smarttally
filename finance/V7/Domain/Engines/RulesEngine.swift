//
//  RulesEngine.swift
//  finance · v7 引擎 E5（契约 §5.5 `RulesEngine`；UI-SPEC §3.14「掌柜的规则」57 → 59、58 换店的开关、§3.1 掌柜带路学规则）
//
//  掌柜的规则 = 商家 → 店（`CategoryRule`）。
//  · `merchantKeyword` 存商家的原样写法（trim 后：「Nando's」「星巴克」—— 57 屏照它印）；**同一个商家**按
//    `TransactionManager.normalizeMerchant` 判（大小写、撇号、门店号、标点都折掉）。upsert 认这个：同商家只留一条。
//    ⚠️ 不顺着 1.0 `upsertRule` 的模糊分支改到**另一条**规则上：「Pret A Manger」新建自己的一条，原来的「Pret」不动
//    （`match` 的精确 / 归一化两级排在包含级前面，新的那条对它自己的商家先命中）。
//  · `category` 存店在库里的名字（`TransactionCategory.name`：默认店是英文规范名，显示走 `ShopNaming`）。
//  · `isUserDefined`：你定的（57 ＋ / 59 改 / 58 开关由调用方定）/ 掌柜学的；`hitCount`：记账时规则替你定了店，就 +1（57 屏「用过 41 次」）。
//    数的地方只有三个「真落库」的写入口（`TransactionManager.save`、`ReceiptWriter.pay`、`BillsEngine.postPeriod`），判据见
//    `TransactionManager.ruleThatPlaced`；⛔ `guess` 这类猜店 / 预填的函数不数。撤销不减，规则的撤销也不把数倒回去（`RuleSnapshot.apply(to:keepingHitCount:)`）。
//  · 掌柜学的⛔ 不覆盖你定的（1.0 的铁律：猜的不压过用户的判断）：`set(userDefined: false)` 撞上你定的、指向别家的同商家规则
//    → `.userRuleExists`。你定的可以改掌柜学的（之后它就是你定的）。
//  · 搬历史（59「过去 9 张 Pret 也搬过去」）：这条规则从今往后会管到的店里的小票（判据见
//    `TransactionManager.ruleHistoryCandidates`），不在目标店里的改过去；撤销按原来的店分组 `.recategorize(目标 → 原店)`。
//  · 合并店时规则跟着搬是 E2 做的（`ShopsEngine.merge` 改 `CategoryRule.category`），这里不管。
//
//  回执：新规则 `.addRule`（undo `.deleteRule`）、改规则 `.editRule`（undo `.patchRule` + 收掉的重复行 `.restoreRule`）、
//  这一次搬了小票则整条记成 `.moveHistory`（undo 再加 `.recategorize`）、删 `.deleteRule`（undo `.restoreRule`）。
//  搬了小票另发 `shopsChanged`（店里的数变了）；只动规则不发事件（街上看不见规则）。
//

import Foundation
import SwiftData

enum RulesEngine {

    enum RuleError: Error, Equatable {
        /// 商家名是空的（或者归一化之后什么都不剩，例如全是数字的门店号）。
        case emptyMerchant
        /// 店名认不出（`ShopNaming.resolve` 找不到）。
        case unknownShop(String)
        /// 掌柜学的不覆盖你定的：同商家已有一条你定的、指向别家店的规则（参数：那条规则的商家、店）。
        case userRuleExists(merchant: String, shop: String)
        /// 什么都没变（同一家店、同一来源、没有要搬的小票）：不写回执。
        case unchanged
    }

    /// 契约约定的登记口（规则不需要监听任何事件，留空为对称）。
    static func install() {}

    // MARK: - 读

    /// 57 屏按店分的一组。
    struct RuleGroup {
        /// 规则里写的店名（库里的名字，默认店是规范名）。
        let shopName: String
        /// 那家店（关掉的也找得到；规则指向的店已经不在了 = nil）。
        let shop: TransactionCategory?
        /// 掌柜学的在前，你定的在后；各自用得多的在前（57 屏：星巴克 41 · Costa 6 · Pret 你定的 9）。
        let rules: [CategoryRule]

        var learnedCount: Int { rules.filter { !$0.isUserDefined }.count }
        var mineCount: Int { rules.filter(\.isUserDefined).count }
    }

    /// 掌柜学的 / 你定的两组，各按店分组排好（店的顺序见 `groups`）。
    static func rules(context: ModelContext) -> (learned: [CategoryRule], mine: [CategoryRule]) {
        let ordered = groups(context: context).flatMap(\.rules)
        return (ordered.filter { !$0.isUserDefined }, ordered.filter(\.isUserDefined))
    }

    /// 按店分组。店的顺序：默认店按默认的街（05 屏：咖啡 · 吃饭 · 日用 · 出行 · 买买 · 玩乐 · 房子 · 订阅 · 其他 ——
    /// 57 屏先列咖啡铺、再列吃饭铺就是这个顺序），自己开的店按街上的顺序排在后面，指向不存在的店的规则最后。
    static func groups(context: ModelContext) -> [RuleGroup] {
        let all = TransactionManager(context: context).allRules().filter { !$0.isDeleted }
        var buckets: [String: [CategoryRule]] = [:]
        var firstName: [String: String] = [:]
        for rule in all {
            let key = TransactionManager.categoryFoldKey(rule.category)
            buckets[key, default: []].append(rule)
            if firstName[key] == nil { firstName[key] = rule.category }
        }
        let groups = buckets.map { key, rules -> (rank: Int, group: RuleGroup) in
            let name = firstName[key] ?? key
            let shop = ShopNaming.resolve(name, context: context)
            let sorted = rules.sorted { a, b in
                if a.isUserDefined != b.isUserDefined { return !a.isUserDefined }
                if a.hitCount != b.hitCount { return a.hitCount > b.hitCount }
                return a.merchantKeyword.localizedStandardCompare(b.merchantKeyword) == .orderedAscending
            }
            return (rank(of: shop), RuleGroup(shopName: name, shop: shop, rules: sorted))
        }
        return groups.sorted { a, b in
            a.rank != b.rank ? a.rank < b.rank : a.group.shopName < b.group.shopName
        }.map(\.group)
    }

    /// 57 屏「搜商家」：商家名包含这段字（不分大小写 / 全半角），或归一化之后包含。空串 = 全部。
    static func search(_ text: String, context: ModelContext) -> [CategoryRule] {
        let all = groups(context: context).flatMap(\.rules)
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return all }
        let key = TransactionManager.normalizeMerchant(clean)
        return all.filter {
            $0.merchantKeyword.localizedStandardContains(clean)
                || (!key.isEmpty && TransactionManager.normalizeMerchant($0.merchantKeyword).contains(key))
        }
    }

    /// 这个商家的那条规则（同商家 = 归一化相等；不走包含级）。
    static func rule(forMerchant merchant: String, context: ModelContext) -> CategoryRule? {
        TransactionManager(context: context).rules(sameMerchantAs: merchant).first
    }

    /// 59 屏开关上的数：规则（这个商家的那条；没有就是一条只活在内存里的候选）指到 `shop` 之后，会搬过去几张、涉及哪些商家写法。
    static func historyPreview(merchant: String, to shop: TransactionCategory,
                               context: ModelContext) -> (count: Int, merchants: [String]) {
        let manager = TransactionManager(context: context)
        let clean = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !TransactionManager.normalizeMerchant(clean).isEmpty else { return (0, []) }
        let rule = manager.rules(sameMerchantAs: clean).first
            ?? CategoryRule(merchantKeyword: clean, category: shop.name)   // ⛔ 不 insert：只用来问 `match`
        let rows = manager.ruleHistoryCandidates(for: rule, target: shop.name)
        var seen = Set<String>()
        return (rows.count, rows.map(\.merchant).filter { seen.insert($0).inserted })
    }

    // MARK: - 写

    /// 定一条规则（58 换店的开关 / 59 改一条 / 57 加一条 / 掌柜带路学一条）。见文件头。
    /// - Parameters:
    ///   - userDefined: 你定的（true）/ 掌柜学的（false）。
    ///   - moveHistory: 把这条规则管到的过去的小票也搬过去（可撤销）。
    ///   - actor: 回执的操作者；默认 你定的 = `.me`、掌柜学的 = `.keeper`。
    @discardableResult
    static func set(merchant: String, shop: TransactionCategory, userDefined: Bool, moveHistory: Bool,
                    actor: ChangeActor? = nil, context: ModelContext) throws -> ChangeRecord {
        let clean = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !TransactionManager.normalizeMerchant(clean).isEmpty else { throw RuleError.emptyMerchant }
        let manager = TransactionManager(context: context)
        try manager.ensureRulesWritable()
        let target = shop.name
        let targetKey = TransactionManager.categoryFoldKey(target)

        // 先判：变不变、能不能改（一个对象都不动）。
        let same = manager.rules(sameMerchantAs: clean)
        if let existing = same.first {
            let pointsElsewhere = TransactionManager.categoryFoldKey(existing.category) != targetKey
            if existing.isUserDefined && !userDefined && pointsElsewhere {
                throw RuleError.userRuleExists(merchant: existing.merchantKeyword, shop: existing.category)
            }
            let ruleChanges = existing.category != target || (userDefined && !existing.isUserDefined) || same.count > 1
            if !ruleChanges {
                guard moveHistory, !manager.ruleHistoryCandidates(for: existing, target: target).isEmpty else {
                    throw RuleError.unchanged
                }
            }
        }

        // 再写（只改对象，最后 record 一次 save）。
        var ops: [UndoOp] = []
        let rule: CategoryRule
        let isNew: Bool
        if let existing = same.first {
            ops.append(.patchRule(before: RuleSnapshot(existing)))
            for dup in same.dropFirst() {
                ops.append(.restoreRule(RuleSnapshot(dup)))
                manager.removeRule(dup)
            }
            manager.pointRule(existing, to: target, userDefined: existing.isUserDefined || userDefined)
            rule = existing
            isNew = false
        } else {
            rule = manager.insertRule(merchant: clean, category: target, userDefined: userDefined,
                                      createdAt: StreetClock.now())
            ops.append(.deleteRule(id: rule.id))
            isNew = true
        }

        var movedIDs: [UUID] = []
        if moveHistory {
            let rows = manager.ruleHistoryCandidates(for: rule, target: target)
            for group in manager.moveReceipts(rows, to: target) {
                ops.append(.recategorize(fromShop: target, toShop: group.from, receiptIDs: group.ids))
                movedIDs += group.ids
            }
        }

        let name = rule.merchantKeyword
        let zhShop = RulesCopy.shopZh(shop), enShop = RulesCopy.shopEn(shop)
        let title: (zh: String, en: String) = isNew
            ? ("以后「\(name)」都记到\(zhShop)", "\(name) → \(enShop), always")
            : ("「\(name)」以后归\(zhShop)", "“\(name)” goes to \(enShop) from now on")
        let origin: (zh: String, en: String) = rule.isUserDefined ? ("你定的", "set by you") : ("掌柜学的", "learned")
        let detail: (zh: String, en: String) = movedIDs.isEmpty
            ? origin
            : ("\(origin.zh) · 过去 \(movedIDs.count) 张也搬过去", "\(origin.en) · \(movedIDs.count) past receipts moved too")
        let kind: ChangeKind = movedIDs.isEmpty ? (isNew ? .addRule : .editRule) : .moveHistory
        let record = try HistoryEngine.record(kind: kind, actor: actor ?? (userDefined ? .me : .keeper),
                                              title: title, detail: detail, undo: UndoPlan(ops: ops),
                                              entityIDs: [rule.id] + movedIDs, context: context)
        if !movedIDs.isEmpty { StreetEvents.post(.shopsChanged, context: context) }
        return record
    }

    /// 同上，店按名字给（掌柜的提案 `.rule(merchant:shop:)` 手里只有名字）：规范名 / 中文名 / 英文名 / 自己开的店名都认。
    @discardableResult
    static func set(merchant: String, shopName: String, userDefined: Bool, moveHistory: Bool,
                    actor: ChangeActor? = nil, context: ModelContext) throws -> ChangeRecord {
        guard let shop = ShopNaming.resolve(shopName, context: context) else { throw RuleError.unknownShop(shopName) }
        return try set(merchant: merchant, shop: shop, userDefined: userDefined, moveHistory: moveHistory,
                       actor: actor, context: context)
    }

    /// 删一条规则（59 屏底下「删这条规则 · 以后 Pret 掌柜重新猜」）。可撤销（`.restoreRule`，同 id、同用过几次）。
    @discardableResult
    static func delete(_ rule: CategoryRule, actor: ChangeActor = .me, context: ModelContext) throws -> ChangeRecord {
        let manager = TransactionManager(context: context)
        try manager.ensureRulesWritable()
        let snapshot = RuleSnapshot(rule)
        let name = rule.merchantKeyword
        manager.removeRule(rule)
        return try HistoryEngine.record(kind: .deleteRule, actor: actor,
                                        title: ("删了规则「\(name)」", "Deleted the “\(name)” rule"),
                                        detail: ("以后 \(name) 掌柜重新猜", "the Keeper guesses \(name) again"),
                                        undo: UndoPlan(.restoreRule(snapshot)), entityIDs: [snapshot.id],
                                        context: context)
    }

    // MARK: - 猜

    /// 这个商家该进哪家店（掌柜带路 07、进店页预填）。找不到返回 nil（UI 落「其他」）。
    /// ① 规则（1.0 的三级匹配：精确 → 归一化 → 包含）命中、且那家店开着 → 它；
    /// ② 按名字猜：这个商家以前的小票最常在哪家（开着的）店；
    /// ③ 商家名本身就是一家开着的店（「咖啡」「健身」）。
    /// 关掉的店不猜（招牌收起来了，小票不该再往里记）。
    /// ⚠️ 只看不算：这里**不**改规则的 `hitCount`（边打字边预览的地方会调好几次）。「用过 N 次」只在真落库的写入口里数
    /// （`TransactionManager.ruleThatPlaced` 文档）。
    static func guess(merchant: String, context: ModelContext) -> TransactionCategory? {
        let clean = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let manager = TransactionManager(context: context)
        let rules = manager.allRules().filter { !$0.isDeleted }
        if let rule = TransactionManager.match(clean, in: rules),
           let shop = openShop(named: rule.category, context: context) {
            return shop
        }
        if let name = manager.usualShop(forMerchant: clean),
           let shop = openShop(named: name, context: context) {
            return shop
        }
        return openShop(named: clean, context: context)
    }

    // MARK: - 内部

    /// 名字 → 开着的店（不是钱庄、不是进账来源键）。
    private static func openShop(named name: String, context: ModelContext) -> TransactionCategory? {
        guard let shop = ShopNaming.resolve(name, context: context), !shop.isClosed else { return nil }
        let key = TransactionManager.categoryFoldKey(shop.name)
        guard key != TransactionManager.categoryFoldKey(DefaultShops.bankCategoryName),
              IncomeSource(rawValue: shop.name) == nil, key != "uncategorized" else { return nil }
        return shop
    }

    /// 店在 57 屏的排位：默认店按默认的街，自己开的店按街上的顺序排后面，找不到的最后。
    private static func rank(of shop: TransactionCategory?) -> Int {
        guard let shop else { return 1_000_000 }
        if let key = shop.systemKey, let index = DefaultShops.all.firstIndex(where: { $0.systemKey == key }) {
            return index
        }
        return 1_000 + shop.sortOrder
    }
}

/// 规则回执里的店名写法（照夹具回执：「咖啡铺」/「Coffee」）。
enum RulesCopy {
    static func shopZh(_ shop: TransactionCategory) -> String { withPu(ShopNaming.displayName(shop, lang: "zh-Hans")) }

    static func shopEn(_ shop: TransactionCategory) -> String { ShopNaming.displayName(shop, lang: "en") }

    /// 名字后面接「铺」（已经以铺 / 店 / 馆这类字结尾的不再接；同 E2 回执的写法）。
    static func withPu(_ name: String) -> String {
        let suffixes: Set<Character> = ["铺", "店", "馆", "庄", "行", "坊", "屋", "厅", "吧", "所", "房"]
        guard let last = name.last else { return name }
        return suffixes.contains(last) ? name : name + "铺"
    }
}
