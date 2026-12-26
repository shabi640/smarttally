//
//  ShopsEngine+Copy.swift
//  finance · v7 引擎 E2（电力 · 街 · 店）
//
//  E2 写进回执（ChangeRecord 的标题 / 细节，中英两份都存）和状态标签的文案小工具。
//  写法照夹具回执（MockupBuilder.buildHistory）：「改额度 咖啡铺 £100 → £120」/「Limit: Coffee £100 → £120」、
//  「合并 宠物铺 → 日用铺」/「Merged Pets → Grocery」。
//  金额走设计层的 `STMoney`（FX-F · SD1 换掉了原来临时用的 1.0 `MoneyFormatter`：那个跟设备地区走，
//  en_PT 上印「£1 200」「£35,00」；英国地区两边逐字相同，对照见 docs/v7/ai/FXF-NOTES.md）。
//

import Foundation

enum E2Copy {

    // MARK: - 金额

    /// 整数金额印整数（£1,200），否则印到最小单位（£46.20）—— 就是 `STMoney.compact`（先按币种位数取整再判）。
    static func money(_ value: Double, _ code: String) -> String {
        STMoney.compact(value, E2Ledger.code(code))
    }

    /// 只印整数（店面、月总额、电力那一档的写法：「多出 £62」）。
    static func wholeMoney(_ value: Double, _ code: String) -> String {
        money(value.rounded(), code)
    }

    // MARK: - 店名

    /// 店在某种语言里叫什么：默认店**没改过名**时按语言给「咖啡 / Coffee」，改过名（name ≠ 规范名）就印 name；
    /// 用户开的店原样。（简报：「默认店改名后 systemKey 保留，显示仍按 name」——
    /// ⚠️ `ShopNaming.displayName(_:)` 今天只看 systemKey，改过名的默认店仍印默认名，已报给总控。）
    static func shopName(_ c: TransactionCategory, lang: String) -> String {
        if let key = c.systemKey, let shop = DefaultShops.shop(systemKey: key), shop.canonicalName == c.name {
            return lang.hasPrefix("zh") ? shop.zh : shop.canonicalName
        }
        return ShopNaming.displayName(canonical: c.name, lang: lang)
    }

    /// 中文「咖啡铺」：名字后面接「铺」（已经以铺 / 店 / 馆这类字结尾的不再接）。
    static func shopZh(_ c: TransactionCategory) -> String { withPu(shopName(c, lang: "zh-Hans")) }

    static func shopEn(_ c: TransactionCategory) -> String { shopName(c, lang: "en") }

    /// 只有名字（改名后的新名字、快照里的旧名字）时的中文写法。
    static func nameZh(_ raw: String) -> String {
        withPu(ShopNaming.displayName(canonical: raw, lang: "zh-Hans"))
    }

    static func nameEn(_ raw: String) -> String {
        ShopNaming.displayName(canonical: raw, lang: "en")
    }

    private static let shopSuffixes: Set<Character> = ["铺", "店", "馆", "庄", "行", "坊", "屋", "厅", "吧", "所", "房"]

    static func withPu(_ name: String) -> String {
        guard let last = name.last else { return name }
        return shopSuffixes.contains(last) ? name : name + "铺"
    }
}
