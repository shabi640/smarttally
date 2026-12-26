//
//  AssistantAnswerCurrencies.swift
//  finance · v7 AI 接口批 · 第五轮新稿 R5A：答案卡上别的币种（稿图 187 / 188；UI-SPEC §3.24「钱庄答案卡上别的币种的欠条」1–5，
//  设计写明「这几条对所有答案卡都一样」）
//
//  1. 大数和张数只算主币种；别的币种在大数下面单起一行小字「另有 €40 · 1 张 · 不和英镑相加」（`KeeperAnswerCurrencyCopy.alsoLine`）。
//     分栏的卡（174 / 188）写在那一栏下面、另起一行「另有 ¥5,000 · 1 笔」，笔数各算各的（`columnAlso`）。
//  2. 下面的行分两截：主币种的在前（照旧新的在上），别的币种排在后面，每个币种前面一道小标题
//     （虚线 + 左「EUR · 欧元 · 另算」右「1 张欠条 · €40」，`head`）；不按日期混着排。
//  3. 别的币种的行，金额带自己的符号（€40.00）；主币种的行照旧不带（画的时候加，`KeeperAnswerSections`）。
//  4. 收起时照旧先印 3 行，按上面的先后（主币种的先印）；「另有…」那行一直在。
//  5. 掌柜那一句点名说币种的名字（「不和英镑相加」/ "kept apart from pounds"，`keptApart`），不说代号 GBP。
//  这一份只管「别的币种是哪几样、各几张、各多少」和那几句字；行怎么排、小标题插在哪由出卡的一方（`mainFirst`）和视图（`KeeperAnswerSections`）办。
//  ⛔ 不跨币种相加；⛔ 同一个币种里钱的方向不止一个时不印合计（只印张数，见 `others(of:main:unit:)`）。
//

import Foundation
import SwiftData

/// 卡上「几张」怎么说。中文：小票、欠条论「张」，进账、还款、金库论「笔」（稿图 189「3 张」「1 笔」、174「1 笔」、190「4 张」）；
/// 英文照各屏的词（174 payment、189 receipt / entry、190 IOU）。报销稿图没画：分栏的卡里照 W12 原来的「笔」（任务书：报销那几行不动），
/// 「还有多少没报」那张钱庄的卡照掌柜那一句「1 张等公司打款」论「张」（`claimSlips`）。
enum KeeperAnswerUnit: Hashable, Sendable {
    /// 店里的小票（189「花出去 £48.20 · 3 张」/ "3 receipts"）。
    case receipts
    /// 退款（稿图没画；也是一张小票，论「张」）。
    case refunds
    /// 欠条（190「4 张 · 借出 1 · AA 3」/ "4 IOUs"；小标题里写全「1 张欠条」，187）。
    case ious
    /// 还款（174「1 笔 · 我欠的」/ "1 payment"）。
    case payments
    /// 进账、金库存取、几类混着的（189「1 笔」/ "1 entry"）。
    case entries
    /// 报销那两栏（垫出去 / 报销到账；稿图没画，照 W12 原来的「笔」/ claim）。
    case claims
    /// 「还有多少没报」那张钱庄的卡（等打款的那几张；照掌柜那一句「1 张等公司打款」/ "1 claim"）。
    case claimSlips

    /// 「3 张」「1 笔」/ "3 receipts" "1 entry"。
    func count(_ n: Int, _ lang: String) -> String {
        switch self {
        case .receipts: return L("\(n) 张", KeeperBankCopy.plural(n, "receipt"), lang)
        case .refunds:  return L("\(n) 张", KeeperBankCopy.plural(n, "refund"), lang)
        case .ious:     return L("\(n) 张", KeeperBankCopy.plural(n, "IOU"), lang)
        case .payments: return L("\(n) 笔", KeeperBankCopy.plural(n, "payment"), lang)
        case .entries:  return L("\(n) 笔", KeeperBankCopy.plural(n, "entry"), lang)
        case .claims:   return L("\(n) 笔", KeeperBankCopy.plural(n, "claim"), lang)
        case .claimSlips: return L("\(n) 张", KeeperBankCopy.plural(n, "claim"), lang)
        }
    }

    /// 小标题右边那一截：欠条写全「1 张欠条」（187）；别的同 `count`（188「1 笔」）。
    func headCount(_ n: Int, _ lang: String) -> String {
        self == .ious ? L("\(n) 张欠条", KeeperBankCopy.plural(n, "IOU"), lang) : count(n, lang)
    }
}

/// 一张答案卡上别的币种（主币种以外的）：大数下面那行「另有…」、小票里那几道小标题都从这一份来。
struct KeeperAnswerOthers: Hashable, Sendable {
    struct Item: Hashable, Sendable {
        /// 币种码（大写）。
        var code: String
        /// 这个币种的合计（正数）；nil = 这个币种里钱的方向不止一个，⛔ 不印合计（只印张数）。
        var total: Double?
        /// 几张 / 几笔。
        var count: Int
        /// 这个币种的张数怎么说（分栏的卡里一个币种可能是另一类钱）；nil = 照整张卡的 `unit`。
        var unit: KeeperAnswerUnit? = nil
    }

    /// 卡的主币种（大数与张数的那一个；大写）。
    var main: String
    /// 别的币种，币种码升序（同掌柜那一句「另有…」的先后）。
    var items: [Item]
    var unit: KeeperAnswerUnit

    func unit(of item: Item) -> KeeperAnswerUnit { item.unit ?? unit }
}

/// 别的币种那几句字（中文照稿图 187 / 188，英文照 `i18n-en-9.js`）。
enum KeeperAnswerCurrencyCopy {

    static func zh(_ lang: String) -> Bool { lang.hasPrefix("zh") }

    /// 币种的英文叫法（复数，进句子用：「kept apart from pounds」、小标题「EUROS」）。不在表里的用三字母码。
    private static let enPlural: [String: String] = [
        "GBP": "pounds", "EUR": "euros", "USD": "dollars", "JPY": "yen", "CNY": "yuan", "HKD": "HK dollars",
        "TWD": "NT dollars", "MOP": "patacas", "KRW": "won", "AUD": "Australian dollars", "NZD": "NZ dollars",
        "CAD": "Canadian dollars", "CHF": "francs", "SGD": "Singapore dollars", "THB": "baht", "MYR": "ringgit",
        "IDR": "rupiah", "VND": "dong", "PHP": "pesos", "INR": "rupees", "AED": "dirhams", "TRY": "lira",
        "SEK": "kronor", "NOK": "kroner", "DKK": "kroner", "PLN": "zloty", "CZK": "koruna", "HUF": "forints",
        "ISK": "krónur", "MXN": "pesos", "BRL": "reais", "ZAR": "rand", "ILS": "shekels",
    ]

    /// 币种的名字：中文「英镑」「欧元」（`CurrencyCatalog.nameZh`，主币种弹层同一张表）；英文复数「pounds」「euros」「yen」。
    static func name(_ code: String, _ lang: String) -> String {
        let c = CurrencyCatalog.normalized(code)
        return zh(lang) ? CurrencyCatalog.nameZh(c) : (enPlural[c] ?? c)
    }

    /// 「不和英镑相加」/ "kept apart from pounds"（掌柜那一句、卡上那行小字共用；187 第 5 条：说名字，不说代号 GBP）。
    /// 中文名字是拉丁字母的（表里没有、系统也给不出中文名，只剩三字母码）两边留一个空格：「不和 XYZ 相加」。
    static func keptApart(_ main: String, _ lang: String) -> String {
        let n = name(main, lang)
        guard zh(lang) else { return "kept apart from \(n)" }
        return "不和" + KeeperBankCopy.n(n, lang) + "相加"
    }

    /// 一个币种的钱：「€40」「¥5,000」（整数不带小数，同大数旁边那些数）。
    static func money(_ total: Double, _ code: String) -> String { STMoney.compact(total, code) }

    /// 一个币种那一截：「€40 · 1 张」/ "€40 · 1 IOU"；不印合计的只有「JPY · 2 笔」。
    static func amountAndCount(_ item: KeeperAnswerOthers.Item, unit: KeeperAnswerUnit, _ lang: String) -> String {
        let head = item.total.map { money($0, item.code) } ?? item.code
        return head + " · " + unit.count(item.count, lang)
    }

    /// 大数下面那一行（187）：「另有 €40 · 1 张 · 不和英镑相加」/ "plus €40 · 1 IOU · kept apart from pounds"。
    /// 几个币种（稿图没画）：一个币种一截，中文「、」英文「, 」隔开，末尾说一次不和主币种相加。没有别的币种 = nil。
    static func alsoLine(_ others: KeeperAnswerOthers?, _ lang: String) -> String? {
        guard let others, !others.items.isEmpty else { return nil }
        let parts = others.items.map { amountAndCount($0, unit: others.unit(of: $0), lang) }
        let list = parts.joined(separator: L("、", ", ", lang))
        return L("另有 \(list) · \(keptApart(others.main, lang))", "plus \(list) · \(keptApart(others.main, lang))", lang)
    }

    /// 分栏的卡里一栏下面另起的那一行（188）：「另有 ¥5,000 · 1 笔」/ "plus ¥5,000 · 1 payment"。
    static func columnAlso(_ money: String, count: Int, unit: KeeperAnswerUnit, _ lang: String) -> String {
        L("另有 \(money) · \(unit.count(count, lang))", "plus \(money) · \(unit.count(count, lang))", lang)
    }

    /// 小票里那道小标题（187 / 188）：左「EUR · 欧元 · 另算」/ "EUR · EUROS · KEPT APART"，
    /// 右「1 张欠条 · €40」/ "1 IOU · €40"；不印合计的右边只有张数。
    static func head(_ item: KeeperAnswerOthers.Item, unit: KeeperAnswerUnit, _ lang: String) -> (left: String, right: String) {
        let code = CurrencyCatalog.normalized(item.code)
        let left = zh(lang) ? "\(code) · \(name(code, lang)) · 另算" : "\(code) · \(name(code, lang).uppercased()) · KEPT APART"
        let count = unit.headCount(item.count, lang)
        return (left, item.total.map { "\(count) · \(money($0, code))" } ?? count)
    }
}

/// 出卡的一方用的两样：行排成「主币种在前、别的币种按币种码排在后面」，数出别的币种各几张、各多少。
enum AssistantAnswerCurrencies {

    static func code(_ c: String) -> String { CurrencyCatalog.normalized(c) }

    /// 主币种的在前（保持原来的先后：新的在上 / 大的在上），别的币种按币种码升序排在后面、每个币种里也保持原来的先后。
    static func mainFirst<T>(_ items: [T], main: String, currency: (T) -> String) -> [T] {
        let m = code(main)
        let mains = items.filter { code(currency($0)) == m }
        let rest = items.filter { code(currency($0)) != m }
        let codes = Set(rest.map { code(currency($0)) }).sorted()
        return mains + codes.flatMap { c in rest.filter { code(currency($0)) == c } }
    }

    /// 一组小票里主币种以外的那几个币种：张数 + 合计（带符号相加取绝对值，同 `by_dir` 的求和 `SearchEngine.summary`，逐笔取整再相加）。
    /// 一个币种里钱的方向不止一个（`AssistantDir.flow`）⇒ 合计给 nil、只印张数：「不相加也不相抵」。没有别的币种 = nil。
    /// `unitOf`：分栏的卡里每个币种照它那几张是哪一类钱定张数怎么说（nil = 整张卡的 `unit`）。
    static func others(of rows: [Transaction], main: String, unit: KeeperAnswerUnit,
                       unitOf: (([Transaction]) -> KeeperAnswerUnit?)? = nil) -> KeeperAnswerOthers? {
        let m = code(main)
        let groups = Dictionary(grouping: rows.filter { code($0.currencyCode) != m }, by: { code($0.currencyCode) })
        guard !groups.isEmpty else { return nil }
        let items = groups.keys.sorted().map { c -> KeeperAnswerOthers.Item in
            let mine = groups[c] ?? []
            let dirs = Set(mine.compactMap { AssistantDir.flow(of: $0) })
            let total = dirs.count <= 1
                ? SearchEngine.summary(mine).totals.first.map { MoneyRounding.round(abs($0.total), to: c) }
                : nil
            return KeeperAnswerOthers.Item(code: c, total: total, count: mine.count, unit: unitOf?(mine))
        }
        return KeeperAnswerOthers(main: m, items: items, unit: unit)
    }

    /// `show_receipts` 那张卡上和币种有关的几样（展示出口与稿图屏 188 共用这一份）：
    /// 主币种 = `totals` 的第一个（主币种在前，同搜索页那一份合计）；`rows` 主币种在前；`mainCount` = 主币种的张数（卡上那一句的「N 张」）；
    /// 别的币种：不分栏的卡论「张」（同那一句的「N 张」），分栏的卡照每个币种那几张是哪一类钱说（`AssistantAnswerFamily.unit`）。
    static func receiptsCard(rows: [Transaction], totals: [AssistantMoneyTotal], split: Bool)
    -> (main: String, rows: [Transaction], mainCount: Int, others: KeeperAnswerOthers?) {
        let main = code(totals.first?.cur ?? StreetSettings.homeCurrency)
        let ordered = mainFirst(rows, main: main, currency: \.currencyCode)
        let mainCount = rows.filter { code($0.currencyCode) == main }.count
        let rest = split
            ? Self.others(of: rows, main: main, unit: .entries, unitOf: { group in
                let families = Set(group.map { AssistantAnswerFamily.of($0) })
                return families.count == 1 ? (families.first ?? nil)?.unit : nil
            })
            : Self.others(of: rows, main: main, unit: .receipts)
        return (main, ordered, mainCount, rest)
    }
}
