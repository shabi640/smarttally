//
//  StatementLogic.swift
//  finance · v7 屏幕组 U4（月结单：10 / 63 屏架上的卡片、11 屏的黑块 · 长小票 · 掌柜一句）
//
//  全是纯函数（吃值，不碰库），单测直接喂数。口径：
//  · 电力剩多少（卡片的「电力剩 £288 · 守住了」、11 屏黑块的「电力 £1,200 · 剩 £288 · 守住了」）：
//    月结单只存了 `total` / `powerAmount` / `isHeld`，没存「电力口径的花销」。这里按 E1 同一条口径反推：
//    电力口径 = 月结单的总额 − 这期里固定账单自动打的小票（`source == "bill"`）⇒ 剩 = 电力额 − 电力口径。
//    夹具 10 月 2,140 − 1,228 = 912 → 剩 £288；9 月 2,490 − 1,228 = 1,262 → 多出 £62；8 月 → 剩 £558（UI-SPEC §4 三个数都对上）。
//    用月结单存的总额（不重算小票）：打出来就不再动，总额和那一行字始终是同一份数。
//  · 卡片的那一句（STStatementCard 的 note）：
//      自然月（10 屏）：[掌柜一句（短的才放）] · 电力剩 £X · 守住了 / 电力多出 £X · [那个月的应季装饰：亮满 / 亮了几段]
//      结账日制（63 屏）：[掌柜一句（短的才放）] · 守住了 · 剩 £X / 剩 £X / 多出 £X（63 屏不印装饰：装饰按日历月走，和期对不齐）
//    「短的」= 去掉句末标点后没有别的句读、中文 ≤ 10 字 / 英文 ≤ 24 字（夹具 9 月「搬家那个月。」→「搬家那个月」上卡片；
//    10 月那段长评语只在 11 屏的掌柜气泡里）。
//  · 11 屏长小票（按店）：
//      房子 · 订阅（systemKey home / sub）并成一行、放最后；那几家的小票全是固定账单打的才写「固定 · 自动打的小票 · 不算电力」。
//      其余按金额降序（月结单存的顺序）。⚠️ 稿图 11 屏把咖啡 96 排在日用 226 前面 —— 这个次序没有规则可循，照金额排。
//      每行一句（事实，没有评价；稿里三种都出现过）：
//        最大的那一行（不含固定）：「最常去 Nando's · 比 9 月 −£120」（比上一张月结单同一家店）；
//        这期最大一张小票所在的那一行：「最大一张 Amazon £59 · 10.14」；
//        定了额度的店：「星巴克 15 张 · 额度 £120 剩 £24」（最常去的商家 + 张数；剩 = 现在的额度 − 这一行的钱数）。
//      一行只写一句；先到先得：固定 > 最大的那一行 > 最大一张 > 额度（这个次序正好排出 11 屏：吃饭「最常去」、买买「最大一张」、
//      咖啡「额度」—— 买买也定了额度 £150，但那一行先被「最大一张」占了）。
//

import Foundation

enum StatementLogic {

    // MARK: - 电力

    /// 剩多少（负数 = 多出）；没设电力 = nil。
    static func powerLeft(total: Double, billTotal: Double, powerAmount: Double?, currency: String) -> Double? {
        guard let amount = powerAmount else { return nil }
        return MoneyRounding.round(amount - (total - billTotal), to: currency)
    }

    // MARK: - 卡片（10 / 63 屏）

    /// 掌柜那句够不够短、能不能上卡片（见文件头）。能 → 去掉句末标点的那一段；不能 → nil。
    static func shortRemark(_ remark: String?, lang: String) -> String? {
        guard var s = remark?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        let enders: Set<Character> = ["。", ".", "！", "!", "？", "?", "…"]
        while let last = s.last, enders.contains(last) { s.removeLast() }
        let inner: Set<Character> = ["，", ",", "。", ".", "；", ";", "！", "!", "？", "?", "：", ":"]
        guard !s.isEmpty, !s.contains(where: { inner.contains($0) }) else { return nil }
        let limit = lang.hasPrefix("zh") ? 10 : 24
        return s.count <= limit ? s : nil
    }

    /// 应季装饰那一段：亮满「煤气灯亮满」/ "gas lamp lit"；亮了几段「黑板牌 3 / 4」/ "A-board 3 / 4"；0 段 = nil。
    static func itemPhrase(nameZh: String, nameEn: String, lit: Int, lang: String) -> String? {
        guard lit > 0 else { return nil }
        if lit >= ItemsEngine.segmentsPerItem {
            return L("\(nameZh)亮满", "\(lowerFirst(nameEn)) lit", lang)
        }
        return L("\(nameZh) \(lit) / \(ItemsEngine.segmentsPerItem)", "\(nameEn) \(lit) / \(ItemsEngine.segmentsPerItem)", lang)
    }

    /// "Gas lamp" → "gas lamp"；"A-board" 这种第二个字不是小写字母的保持原样。
    static func lowerFirst(_ s: String) -> String {
        guard let first = s.first, s.count > 1 else { return s.lowercased() }
        let second = s[s.index(after: s.startIndex)]
        guard second.isLowercase else { return s }
        return first.lowercased() + s.dropFirst()
    }

    /// 卡片副标题。自然月「31 天 · 86 张 · 收摊 31 / 31 · 满」；结账日制「→ 11.19 · 31 天 · 88 张 · 收摊 29」。
    static func cardSub(natural: Bool, days: Int, count: Int, closed: Int, isFull: Bool,
                        lastDay: String, lang: String) -> String {
        let receipts = PeriodEngine.plural(count, "receipt")
        if natural {
            let base = L("\(days) 天 · \(count) 张 · 收摊 \(closed) / \(days)",
                         "\(days) days · \(receipts) · closed \(closed) / \(days)", lang)
            return isFull ? base + L(" · 满", " · FULL", lang) : base
        }
        return L("→ \(lastDay) · \(days) 天 · \(count) 张 · 收摊 \(closed)",
                 "→ \(lastDay) · \(days) days · \(receipts) · closed \(closed)", lang)
    }

    /// 卡片那一句（见文件头）。
    static func cardNote(natural: Bool, remark: String?, powerLeft: Double?, isHeld: Bool,
                         item: (zh: String, en: String, lit: Int)?, currency: String, lang: String) -> String {
        var parts: [String] = []
        if let r = shortRemark(remark, lang: lang) { parts.append(r) }
        if let left = powerLeft {
            let x = LedgerFormat.whole(abs(left), currency)
            if natural {
                if left >= 0 {
                    parts.append(isHeld ? L("电力剩 \(x) · 守住了", "Power \(x) left · held", lang)
                                        : L("电力剩 \(x)", "Power \(x) left", lang))
                } else {
                    parts.append(L("电力多出 \(x)", "\(x) over power", lang))
                }
            } else {
                if left >= 0 {
                    parts.append(isHeld ? L("守住了 · 剩 \(x)", "held · \(x) left", lang)
                                        : L("剩 \(x)", "\(x) left", lang))
                } else {
                    parts.append(L("多出 \(x)", "\(x) over", lang))
                }
            }
        }
        if natural, let item, let phrase = itemPhrase(nameZh: item.zh, nameEn: item.en, lit: item.lit, lang: lang) {
            parts.append(phrase)
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - 11 屏黑块

    /// 「CLOSE · 10 月」/ "CLOSE · OCT"；进行中的一期「到今天 · 11 月」/ "TO DATE · NOV"。
    static func blockKey(label: String, live: Bool, lang: String) -> String {
        live ? L("到今天 · \(label)", "TO DATE · \(label.uppercased())", lang)
             : L("CLOSE · \(label)", "CLOSE · \(label.uppercased())", lang)
    }

    /// 右上荧光黄标签「31 封 · 满」/ "31 seals · FULL"（STTag 自己转大写）。
    static func sealTag(closed: Int, isFull: Bool, lang: String) -> String {
        let base = L("\(closed) 封", closed == 1 ? "1 seal" : "\(closed) seals", lang)
        return isFull ? base + L(" · 满", " · FULL", lang) : base
    }

    /// 右上纸白标签：亮满「煤气灯 ✓」、亮了几段「灯串 2 / 4」、0 段 = nil。
    static func itemTag(nameZh: String, nameEn: String, lit: Int, lang: String) -> String? {
        guard lit > 0 else { return nil }
        if lit >= ItemsEngine.segmentsPerItem { return L("\(nameZh) ✓", "\(nameEn) ✓", lang) }
        return L("\(nameZh) \(lit) / \(ItemsEngine.segmentsPerItem)", "\(nameEn) \(lit) / \(ItemsEngine.segmentsPerItem)", lang)
    }

    /// 大数右边两行：「31 天 · 86 张 · 收摊 31 / 31」+「进账 £3,204 · 存进金库 £300」（第二行两样都没有就不写）。
    static func blockSide(live: Bool, days: Int, dayIndex: Int, count: Int, closed: Int,
                          income: Double, vaultIn: Double, currency: String, lang: String) -> String {
        let receipts = PeriodEngine.plural(count, "receipt")
        let first = live
            ? L("到今天 \(dayIndex) 天 · \(count) 张 · 收摊 \(closed)", "\(dayIndex) days so far · \(receipts) · closed \(closed)", lang)
            : L("\(days) 天 · \(count) 张 · 收摊 \(closed) / \(days)", "\(days) days · \(receipts) · closed \(closed) / \(days)", lang)
        var second: [String] = []
        if income > 0 {
            let x = LedgerFormat.whole(income, currency)
            second.append(L("进账 \(x)", "Income \(x)", lang))
        }
        if vaultIn > 0 {
            let x = LedgerFormat.whole(vaultIn, currency)
            second.append(L("存进金库 \(x)", "to vault \(x)", lang))
        }
        return second.isEmpty ? first : first + "\n" + second.joined(separator: " · ")
    }

    /// 黑块左下：设了电力「电力 £1,200 · 剩 £288 · 守住了」/「电力 £1,200 · 多出 £62」；没设电力、有补记的「补记 3 张」；都没有 nil。
    static func blockCapLeft(powerAmount: Double?, powerLeft: Double?, isHeld: Bool, late: Int,
                             currency: String, lang: String) -> String? {
        if let amount = powerAmount, let left = powerLeft {
            let a = LedgerFormat.whole(amount, currency)
            let x = LedgerFormat.whole(abs(left), currency)
            if left < 0 { return L("电力 \(a) · 多出 \(x)", "Power \(a) · \(x) over", lang) }
            return isHeld ? L("电力 \(a) · 剩 \(x) · 守住了", "Power \(a) · \(x) left · held", lang)
                          : L("电力 \(a) · 剩 \(x)", "Power \(a) · \(x) left", lang)
        }
        if late > 0 { return L("补记 \(late) 张", late == 1 ? "1 late entry" : "\(late) late entries", lang) }
        return nil
    }

    /// 黑块右下「比 9 月 −£350」/ "−£350 vs Sep"。
    static func versus(label: String, delta: Double, currency: String, lang: String) -> String {
        let d = LedgerFormat.signedWhole(delta, currency)
        return L("比 \(label) \(d)", "\(d) vs \(label)", lang)
    }

    // MARK: - 11 屏长小票

    struct RowsInput {
        var lines: [MonthStatement.Line]
        /// 这一期、这个币种、算进花掉的小票
        var receipts: [LedgerReceipt]
        var previousLines: [MonthStatement.Line]?
        var previousLabel: String?
        var shops: [TrendData.ShopInfo]
        /// 店名折叠键 → 额度（只有主币种那张月结单才看额度）
        var limits: [String: Double]
        var currency: String
        var lang: String
    }

    struct Row: Hashable {
        /// 这一行包含的店（库里的名字）
        var shops: [String]
        var name: String
        var count: Int
        var total: Double
        var sub: String?
        var isFixed: Bool
    }

    static func rows(_ input: RowsInput) -> [Row] {
        let lang = input.lang
        let code = input.currency
        let shopByKey = Dictionary(input.shops.map { (TransactionManager.categoryFoldKey($0.name), $0) },
                                   uniquingKeysWith: { a, _ in a })
        func info(_ name: String) -> TrendData.ShopInfo? { shopByKey[TransactionManager.categoryFoldKey(name)] }
        func systemKey(_ name: String) -> String? { info(name)?.systemKey ?? DefaultShops.shop(canonicalName: name)?.systemKey }
        func display(_ name: String) -> String { info(name)?.displayName ?? ShopNaming.displayName(canonical: name, lang: lang) }
        func receipts(of names: [String]) -> [LedgerReceipt] {
            let keys = Set(names.map(TransactionManager.categoryFoldKey))
            return input.receipts.filter { keys.contains(TransactionManager.categoryFoldKey($0.shop)) }
        }

        let fixedOrder = ["home", "sub"]
        let fixedLines = input.lines.filter { systemKey($0.shop).map(TrendData.fixedKeys.contains) ?? false }
            .sorted { (fixedOrder.firstIndex(of: systemKey($0.shop) ?? "") ?? 9) < (fixedOrder.firstIndex(of: systemKey($1.shop) ?? "") ?? 9) }
        let otherLines = input.lines.filter { !(systemKey($0.shop).map(TrendData.fixedKeys.contains) ?? false) }
            .sorted { $0.total != $1.total ? $0.total > $1.total : $0.shop < $1.shop }

        var rows: [Row] = otherLines.map {
            Row(shops: [$0.shop], name: display($0.shop), count: $0.count, total: $0.total, sub: nil, isFixed: false)
        }
        // 最大的那一行
        if let first = rows.indices.first, rows[first].sub == nil {
            var parts: [String] = []
            if let top = topMerchant(receipts(of: rows[first].shops)) {
                parts.append(L("最常去 \(top.name)", "Mostly \(top.name)", lang))
            }
            if let prev = input.previousLines, let label = input.previousLabel,
               let old = prev.first(where: { TransactionManager.categoryFoldKey($0.shop) == TransactionManager.categoryFoldKey(rows[first].shops[0]) }) {
                parts.append(versus(label: label, delta: rows[first].total - old.total, currency: code, lang: lang))
            }
            if !parts.isEmpty { rows[first].sub = parts.joined(separator: " · ") }
        }
        // 最大一张
        let otherKeys = Set(otherLines.map { TransactionManager.categoryFoldKey($0.shop) })
        let candidates = input.receipts.filter { $0.amount > 0 && otherKeys.contains(TransactionManager.categoryFoldKey($0.shop)) }
        if let big = candidates.max(by: { $0.amount != $1.amount ? $0.amount < $1.amount : $0.date > $1.date }),
           let i = rows.firstIndex(where: { TransactionManager.categoryFoldKey($0.shops[0]) == TransactionManager.categoryFoldKey(big.shop) }),
           rows[i].sub == nil {
            let who = big.merchant.isEmpty ? rows[i].name : big.merchant
            let amt = compactMoney(big.amount, code)
            let day = PeriodEngine.monthDot(big.date)
            rows[i].sub = L("最大一张 \(who) \(amt) · \(day)", "Biggest: \(who) \(amt) · \(day)", lang)
        }
        // 额度（还没被前两条占的行）
        for i in rows.indices where rows[i].sub == nil {
            guard let limit = input.limits[TransactionManager.categoryFoldKey(rows[i].shops[0])] else { continue }
            let mine = receipts(of: rows[i].shops)
            let left = MoneyRounding.round(limit - rows[i].total, to: code)
            let l = LedgerFormat.whole(limit, code), x = LedgerFormat.whole(abs(left), code)
            var head = ""
            if let top = topMerchant(mine) {
                head = L("\(top.name) \(top.count) 张 · ", "\(top.name) ×\(top.count) · ", lang)
            }
            rows[i].sub = left >= 0
                ? head + L("额度 \(l) 剩 \(x)", "limit \(l), \(x) left", lang)
                : head + L("额度 \(l) 多出 \(x)", "limit \(l), \(x) over", lang)
        }
        // 固定
        if !fixedLines.isEmpty {
            let names = fixedLines.map(\.shop)
            let mine = receipts(of: names)
            let allBills = !mine.isEmpty && mine.allSatisfy(\.isBill)
            rows.append(Row(shops: names, name: names.map(display).joined(separator: " · "),
                            count: fixedLines.reduce(0) { $0 + $1.count },
                            total: MoneyRounding.displaySum(fixedLines.map(\.total), times: 1, to: code),
                            sub: allBills ? L("固定 · 自动打的小票 · 不算电力", "Fixed · auto receipts · not in power", lang) : nil,
                            isFixed: true))
        }
        return rows
    }

    /// 张数最多的商家（同张数按钱数、再按名字）；没有商家名 = nil。
    static func topMerchant(_ receipts: [LedgerReceipt]) -> (name: String, count: Int)? {
        let named = receipts.filter { !$0.merchant.trimmingCharacters(in: .whitespaces).isEmpty && $0.amount > 0 }
        guard !named.isEmpty else { return nil }
        let grouped = Dictionary(grouping: named) { $0.merchant.trimmingCharacters(in: .whitespaces) }
        let best = grouped.max { a, b in
            if a.value.count != b.value.count { return a.value.count < b.value.count }
            let sa = a.value.reduce(0) { $0 + $1.amount }, sb = b.value.reduce(0) { $0 + $1.amount }
            if sa != sb { return sa < sb }
            return a.key > b.key
        }
        return best.map { ($0.key, $0.value.count) }
    }

    /// 整数金额去掉「.00」：£59 / £59.50。
    static func compactMoney(_ value: Double, _ code: String) -> String {
        let exact = LedgerFormat.exact(value, code)
        let minor = MoneyRounding.minorUnits(code)
        guard minor > 0 else { return exact }
        let zeros = "." + String(repeating: "0", count: minor)
        return exact.hasSuffix(zeros) ? String(exact.dropLast(zeros.count)) : exact
    }

    /// 长小票左边那一列「28 张」/ "×28"。
    static func countText(_ n: Int, lang: String) -> String { L("\(n) 张", "×\(n)", lang) }

    // MARK: - 掌柜一句（没有 remark 时的模板事实句）

    static func keeperLine(live: Bool, label: String, total: Double, count: Int, days: Int, dayIndex: Int,
                           closed: Int, powerLeft: Double?, isHeld: Bool, currency: String, lang: String) -> String {
        let t = LedgerFormat.whole(total, currency)
        let receipts = PeriodEngine.plural(count, "receipt")
        var zh: String
        var en: String
        if live {
            zh = "\(label)到今天一共 \(t)，\(count) 张，收了 \(closed) 天的摊。"
            en = "\(label) so far: \(t) across \(receipts); closed up \(closed) days."
        } else {
            zh = "\(label)一共 \(t)，\(count) 张，\(days) 天里收了 \(closed) 天的摊。"
            en = "\(label): \(t) across \(receipts); closed up \(closed) of \(days) days."
        }
        if let left = powerLeft {
            let x = LedgerFormat.whole(abs(left), currency)
            if left < 0 {
                zh += "电力多出 \(x)。"
                en += " \(x) over power."
            } else if isHeld {
                zh += "电力守住了，剩 \(x)。"
                en += " Power held with \(x) left."
            } else {
                zh += "电力还剩 \(x)。"
                en += " \(x) of power left."
            }
        }
        if live {
            zh += "这一期还没过完，月结单到期末收了摊再打。"
            en += " Not over yet: the statement prints after the last day is closed."
        }
        return L(zh: zh, en: en, lang)
    }
}
