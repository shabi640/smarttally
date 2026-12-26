//
//  ShopCopy.swift
//  finance · v7 U5 店（12 / 13 / 24 / 29 / 30 / 32 / 33 / 34 / 36 / 41）
//
//  这一组屏共用的写法：金额、店名、次数 / 张数、日期。文案中文原文照 screens.html，英文照 i18n-en-1/2.js 的同句
//  （UI-SPEC §12.1：英文一律直引号，不用全角 “ ” ’）。
//
//  金额：K2 起一行转调设计层的 `STMoney`（`finance/V7/Design/STFormat.swift`；`exact(49.5) → £49.50`、
//  `whole(2098) → £2,098`，不跟设备地区走），输出逐字不变（`STFormatParityTests` 钉着）；`average` 是这一组自己的写法。
//

import Foundation
import SwiftData

// MARK: - 金额

enum ShopMoney {

    /// 主币种（归一成大写三字母）。店页、店的管理、额度都只算主币种（电力 / 额度是主币种的，契约 §5.2）。
    static var home: String { code(StreetSettings.homeCurrency) }

    static func code(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// 「£46.20」。
    static func exact(_ value: Double, _ code: String) -> String { STMoney.exact(value, code) }

    /// 「£2,098」（店面、月总额、电力那一档用整数）。
    static func whole(_ value: Double, _ code: String) -> String { STMoney.whole(value, code) }

    /// 整数就印整数、有零头就印到分：12 屏大字「£388」、13 屏「£73.80」、额度「£120」。
    static func trimmed(_ value: Double, _ code: String) -> String { STMoney.compact(value, code) }

    /// 平均一次：10 以上印整数（12 屏「£32」= 388 / 12），10 以下印一位小数（13 屏「£7.4」= 73.80 / 10）；
    /// 没有小数位的币种（日元）一律整数。
    static func average(_ value: Double, _ code: String) -> String {
        guard MoneyRounding.minorUnits(code) > 0, abs(value) < 10 else { return whole(value, code) }
        let one = (value * 10).rounded() / 10
        if one == one.rounded() { return whole(one, code) }
        return symbol(code) + String(format: "%.1f", one)
    }

    /// 小票行右边那一格的数（不带符号）：「24.50」「1,180」。
    static func number(_ value: Double, _ code: String) -> String { STMoney.bare(value, code) }

    /// 币种符号（「£」）。
    static func symbol(_ code: String) -> String { STMoney.symbol(code) }
}

// MARK: - 文案

enum ShopCopy {

    static var en: Bool { !AppLanguage.current.hasPrefix("zh") }

    // MARK: 店名

    /// 屏上印的店名（默认店按语言；改过名的、自己开的原样）。
    static func name(_ shop: TransactionCategory, lang: String = AppLanguage.current) -> String {
        ShopNaming.displayName(shop, lang: lang)
    }

    /// 中文「咖啡铺」：名字后面接「铺」（已经以铺 / 店 / 馆这类字结尾的不再接）。英文原样（「Coffee」）。
    static func pu(_ name: String, lang: String = AppLanguage.current) -> String {
        guard lang.hasPrefix("zh"), let last = name.last else { return name }
        return suffixes.contains(last) ? name : name + "铺"
    }

    static func pu(_ shop: TransactionCategory, lang: String = AppLanguage.current) -> String {
        pu(name(shop, lang: lang), lang: lang)
    }

    /// 标题里的店：中文「咖啡铺」/ 英文「Coffee shop」（41「Coffee shop · monthly limit」、34「Close the Coffee shop?」）。
    static func shopTitle(_ shop: TransactionCategory, lang: String = AppLanguage.current) -> String {
        lang.hasPrefix("zh") ? pu(shop, lang: lang) : name(shop, lang: lang) + " shop"
    }

    private static let suffixes: Set<Character> = ["铺", "店", "馆", "庄", "行", "坊", "屋", "厅", "吧", "所", "房"]

    // MARK: 次数 / 张数

    /// 「12 次」/「12 visits」（词典 `P(n, "visit")`）。
    static func visits(_ n: Int, lang: String = AppLanguage.current) -> String {
        L("\(n) 次", n == 1 ? "1 visit" : "\(n) visits", lang)
    }

    /// 「12 张」/「12 receipts」。
    static func receipts(_ n: Int, lang: String = AppLanguage.current) -> String {
        L("\(n) 张", n == 1 ? "1 receipt" : "\(n) receipts", lang)
    }

    /// 店的一行小字（29 店的管理 / 33 选店 / 24 PLACE 共用）：
    /// 「9 次 · £42 · 额度 £120」「本月还没来过」「2 次 · £60 · 自己开的」「固定账单 · 自动」（词典 i18n-en-2 29 那几句）。
    static func shopLine(visits: Int, total: Double, limit: Double?, userCreated: Bool,
                         fixed: FixedKind?, currency: String, lang: String = AppLanguage.current) -> String {
        if let fixed {
            return fixed == .auto ? L("固定账单 · 自动", "fixed bills · auto", lang)
                                  : L("固定账单 · 先问我", "fixed bills · ask me", lang)
        }
        var parts: [String] = []
        if visits > 0 {
            parts.append(Self.visits(visits, lang: lang))
            parts.append(ShopMoney.whole(total, currency))
        } else {
            parts.append(L("本月还没来过", "not yet this month", lang))
        }
        if let limit { parts.append(L("额度 \(ShopMoney.whole(limit, currency))", "limit \(ShopMoney.whole(limit, currency))", lang)) }
        if userCreated { parts.append(L("自己开的", "yours", lang)) }
        return parts.joined(separator: " · ")
    }

    /// 店上挂的固定账单是哪一种（有一条自动的就是「自动」）。
    enum FixedKind: Hashable { case auto, askFirst }

    // MARK: 日期

    /// 「11.23」（小票行的 tm 格）。
    static func monthDot(_ d: Date) -> String { PeriodEngine.monthDot(d) }

    /// 「9 月」/「Sep」。
    static func monthName(_ d: Date, lang: String = AppLanguage.current) -> String {
        let m = StreetClock.calendar.component(.month, from: d)
        return L("\(m) 月", PeriodEngine.englishMonths[min(max(m, 0), 12)], lang)
    }

    // MARK: 引号

    /// 中文「星巴克」/ 英文 "Starbucks"（直引号，UI-SPEC §12.1）。
    static func quoted(_ s: String, lang: String = AppLanguage.current) -> String {
        lang.hasPrefix("zh") ? "「\(s)」" : "\"\(s)\""
    }
}
