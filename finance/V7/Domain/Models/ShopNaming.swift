//
//  ShopNaming.swift
//  finance · v7 数据层（P0-C1）
//
//  店的名字：库里存什么、屏上印什么、用户说的话怎么找到店（契约 §1.2 命名 + §5.2 `ShopNaming`）。
//
//  口径：
//  · 默认店的 `TransactionCategory.name` **固定存英文规范名**（"Food" "Coffee" …），与 `systemKey` 一一对应；
//    `Transaction.category` / `CategoryRule.category` / `RecurringTemplate.categoryName` 存的也是它。
//  · 显示走 `displayName`：中文「吃饭 咖啡 日用 出行 买买 玩乐 房子 订阅 其他」，英文 = 规范名
//    （UI-SPEC §12.1：Food · Coffee · Grocery · Travel · Shopping · Fun · Home · Subs · Other）。
//  · 用户开的店 name = 用户写的，两种语言都原样印。
//  · 钱庄不是店（街尾固定一块，由 StreetEngine 画），不在这里。
//

import Foundation
import SwiftData

/// 一家默认店的全部身份。
struct DefaultShop: Hashable, Sendable {
    /// `TransactionCategory.systemKey`：eat coffee daily go buy play home sub other。
    let systemKey: String
    /// 库里存的英文规范名（= 英文显示名）。
    let canonicalName: String
    /// 中文显示名。
    let zh: String
    /// ST 图标目录里的名字（kit.js `CAT` 表）。
    let iconName: String
    /// 新用户街上的默认顺序。
    let sortOrder: Int
}

/// 九家默认店（全 App 唯一一份名单）。
///
/// ⚠️ 默认顺序照 05 屏「第一天」的街（kit 稿 `FRESH`）：咖啡 · 吃饭 · 日用 · 出行 · 买买 · 玩乐 · 房子 · 订阅，
/// 「其他」排最后 —— ⛔ 不是契约里列 systemKey 的书写顺序（eat 在前）。理由写在 DATA-NOTES §6。
enum DefaultShops {
    static let all: [DefaultShop] = [
        DefaultShop(systemKey: "coffee", canonicalName: "Coffee",   zh: "咖啡", iconName: "cup",           sortOrder: 0),
        DefaultShop(systemKey: "eat",    canonicalName: "Food",     zh: "吃饭", iconName: "dining",        sortOrder: 1),
        DefaultShop(systemKey: "daily",  canonicalName: "Grocery",  zh: "日用", iconName: "groceries",     sortOrder: 2),
        DefaultShop(systemKey: "go",     canonicalName: "Travel",   zh: "出行", iconName: "transport",     sortOrder: 3),
        DefaultShop(systemKey: "buy",    canonicalName: "Shopping", zh: "买买", iconName: "shopping",      sortOrder: 4),
        DefaultShop(systemKey: "play",   canonicalName: "Fun",      zh: "玩乐", iconName: "entertainment", sortOrder: 5),
        DefaultShop(systemKey: "home",   canonicalName: "Home",     zh: "房子", iconName: "bills",         sortOrder: 6),
        DefaultShop(systemKey: "sub",    canonicalName: "Subs",     zh: "订阅", iconName: "subscriptions", sortOrder: 7),
        DefaultShop(systemKey: "other",  canonicalName: "Other",    zh: "其他", iconName: "unfiled",       sortOrder: 8),
    ]

    /// 规范名，按默认顺序。
    static var canonicalNames: [String] { all.map(\.canonicalName) }

    static func shop(systemKey: String) -> DefaultShop? {
        all.first { $0.systemKey == systemKey }
    }

    static func shop(canonicalName: String) -> DefaultShop? {
        all.first { $0.canonicalName == canonicalName }
    }

    /// 「其他」：没有店可归时的落点（1.0 的 "Uncategorized" 在 v7 里也读成它，见 `ShopNaming.resolve`）。
    static let fallbackCanonicalName = "Other"

    /// 钱庄那几种行（进账 / 借还欠条 / 金库存取）的 `Transaction.category`。
    /// ⚠️ 钱庄**不是店**：没有 `TransactionCategory` 行、不上街、不进 `resolve`；判「是不是钱庄的行」请看
    /// `entryKind`（这一格只是让分类列有个确定的值）。报销例外：留在原来那家店（48 屏「从出行铺挪进了钱庄」）。
    static let bankCategoryName = "Bank"
}

enum ShopNaming {

    /// 屏上印的店名。默认店按语言给中文 / 英文规范名；用户开的店原样。
    static func displayName(_ c: TransactionCategory, lang: String = AppLanguage.current) -> String {
        // 默认店只有还叫规范名时才按语言翻；用户改过名（32 屏）就印改后的名字（E2 发现，总控 11-09 订正）
        if let key = c.systemKey, let shop = DefaultShops.shop(systemKey: key), c.name == shop.canonicalName {
            return isChinese(lang) ? shop.zh : shop.canonicalName
        }
        return displayName(canonical: c.name, lang: lang)
    }

    /// 只有名字时（`Transaction.category`、规则、月结单的行）印什么。
    /// 规范名 → 按语言翻；不认识的（用户开的店）原样。
    static func displayName(canonical: String, lang: String = AppLanguage.current) -> String {
        // 1.0 的哨兵 "Uncategorized" 在 v7 读成「其他」（同 `resolve`）：快捷指令 / 截图链路的回执还会印到它（T-NOTES ⑤-6，总控 11-09）
        let name = canonical == legacyUncategorized ? DefaultShops.fallbackCanonicalName : canonical
        if let shop = DefaultShops.shop(canonicalName: name) {
            return isChinese(lang) ? shop.zh : shop.canonicalName
        }
        if name == DefaultShops.bankCategoryName { return isChinese(lang) ? "钱庄" : "Bank" }
        return name
    }

    /// 1.0 的「未分类」哨兵名（`TransactionManager` 里不可改名不可删的那一行），v7 显示与归店都当「其他」。
    static let legacyUncategorized = "Uncategorized"

    /// 用户 / 掌柜说的一个店名 → 库里那家店。
    ///
    /// 接受：规范名（"Coffee"）、中文名（「咖啡」，也认「咖啡铺」这种带「铺」的叫法）、英文名、用户开的店名；
    /// 大小写与首尾空白不敏感，中间连续空白折成一个。关掉的店也找得到（关店不删小票）。
    /// 找不到返回 nil（⛔ 不猜、不新建）。
    static func resolve(_ text: String, context: ModelContext) -> TransactionCategory? {
        let key = foldKey(text)
        guard !key.isEmpty else { return nil }
        let rows = (try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []
        // ① 库里名字逐字（折叠后）命中：用户开的店、规范名都在这一步。
        if let hit = rows.first(where: { foldKey($0.name) == key }) { return hit }
        // ② 默认店的中文名 / 英文规范名 → systemKey → 那一行（不依赖库里的 name 没被改过）。
        let stripped = key.hasSuffix("铺") ? String(key.dropLast()) : key
        if let shop = DefaultShops.all.first(where: {
            foldKey($0.zh) == stripped || foldKey($0.canonicalName) == key || $0.systemKey == key
        }) {
            if let row = rows.first(where: { $0.systemKey == shop.systemKey }) { return row }
            return rows.first { foldKey($0.name) == foldKey(shop.canonicalName) }
        }
        // ③ 「铺」字后缀的用户店（「健身铺」→「健身」）。
        if stripped != key, let hit = rows.first(where: { foldKey($0.name) == stripped }) { return hit }
        // ④ 1.0 的「未分类」落到「其他」。
        if key == "uncategorized" || key == "未分类" {
            return rows.first { $0.systemKey == "other" }
        }
        return nil
    }

    // MARK: - 内部

    static func isChinese(_ lang: String) -> Bool { lang.hasPrefix("zh") }

    /// 折叠键：trim、小写、连续空白折成一个空格、弯引号折成直引号（Nando’s / Nando's）。
    static func foldKey(_ raw: String) -> String {
        let parts = raw.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .split(whereSeparator: { $0.isWhitespace })
        return parts.joined(separator: " ")
    }
}
