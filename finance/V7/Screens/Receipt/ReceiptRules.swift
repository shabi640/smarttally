//
//  ReceiptRules.swift
//  finance · v7 屏幕组 U2（进店与小票）
//
//  这一组里不碰视图的判据（单测直接测它们）：
//  · `AmountInput`：数字键盘的输入状态（06 / 07 / 18 进店页、60 改金额）；
//  · `AmountSuggestions`：60 屏三个常见错误（现在 / 少了小数点？/ 多了个 0？）；
//  · `AAMath`：18 屏的分摊（平分 / 自定我的那份 / 别人付的），算术转调 E3 的 `IOUEngine.aaShares`（全 App 一份）；
//  · `TimeSheetDays`：40 屏最近七天那一排的标签；
//  · `ReceiptConsequences.forDelete`：47 屏那张后果单；
//  · `ReceiptRules`：小票号、本月第几次、大额、常写的备注、店的口径。
//

import Foundation
import SwiftData

// MARK: - 数字键盘

/// 数字键盘的输入（kit.js `pad()`：1–9 · . · 0 · 退格）。
/// · 预填（掌柜带来的 32、改金额的 24.50）是「未动过」的：按第一个数字 / 小数点就整个换掉，按退格就清空；
/// · 小数位不超过币种的最小单位（GBP 2 位、JPY 0 位：日元没有小数点）；整数部分最多 9 位（< 1e9，写入口的上限是 1e12）；
/// · 没有前导 0（「05」→「5」），「.」打头补成「0.」。
struct AmountInput: Equatable {
    private(set) var text: String
    let fractionDigits: Int
    /// 还是预填的样子（没按过键）。
    private(set) var pristine: Bool

    static let maxIntegerDigits = 9

    init(currency: String, prefill: Double? = nil) {
        fractionDigits = MoneyRounding.minorUnits(currency)
        if let d = MockupLongSum.prefillDigits {   // 调试口子（长数）
            text = d
            pristine = false
        } else if let prefill, prefill.isFinite, prefill != 0 {
            text = ReceiptFormat.editable(prefill, currency)
            pristine = true
        } else {
            text = ""
            pristine = false
        }
    }

    /// 现在的数（没输入 / 只有「0.」= nil 或 0）。
    var value: Double? {
        guard !text.isEmpty else { return nil }
        return Double(text)
    }

    /// 能不能付款 / 确认：数 > 0。
    var isPositive: Bool { (value ?? 0) > 0 }

    /// 金额框里印的字（空 = 占位「0」）。
    var display: String? { text.isEmpty ? nil : text }

    mutating func press(_ key: STNumPad.Key) {
        switch key {
        case .delete:
            if pristine { text = ""; pristine = false; return }
            if !text.isEmpty { text.removeLast() }
        case .dot:
            if pristine { text = ""; pristine = false }
            guard fractionDigits > 0, !text.contains(".") else { return }
            text = text.isEmpty ? "0." : text + "."
        case .digit(let d):
            guard (0...9).contains(d) else { return }
            if pristine { text = ""; pristine = false }
            if let dot = text.firstIndex(of: ".") {
                let decimals = text.distance(from: dot, to: text.endIndex) - 1
                guard decimals < fractionDigits else { return }
                text.append(String(d))
            } else if text == "0" {
                text = String(d)
            } else {
                guard text.count < Self.maxIntegerDigits else { return }
                text.append(String(d))
            }
        }
    }

    /// 直接设一个数（60 屏点了一个常见错误的选项）。
    mutating func set(_ value: Double, currency: String) {
        text = ReceiptFormat.editable(value, currency)
        pristine = true
    }
}

// MARK: - 60 改金额的三个选项

enum AmountSuggestions {

    enum Kind: Hashable { case current, missingDot, extraZero }

    struct Option: Hashable {
        let kind: Kind
        let value: Double
    }

    /// 24.5 → [24.50 现在, 2.45 少了小数点？, 245.00 多了个 0？]。按币种最小单位取整；取整后是 0 或和前面重复的不给。
    static func options(for amount: Double, currency: String) -> [Option] {
        let base = abs(amount)
        guard base.isFinite, base > 0 else { return [] }
        func round(_ v: Double) -> Double {
            MoneyRounding.fromMinorUnits(MoneyRounding.toMinorUnits(v, code: currency).rounded(), code: currency)
        }
        var out: [Option] = [Option(kind: .current, value: round(base))]
        for (kind, v) in [(Kind.missingDot, base / 10), (Kind.extraZero, base * 10)] {
            let r = round(v)
            guard r > 0, r < 1e12, !out.contains(where: { $0.value == r }) else { continue }
            out.append(Option(kind: kind, value: r))
        }
        return out
    }

    /// 选项上的字：「£24.50 · 现在」「£2.45 · 少了小数点？」「£245.00 · 多了个 0？」。
    static func label(_ o: Option, currency: String, lang: String = AppLanguage.current) -> String {
        let money = ReceiptFormat.exact(o.value, currency)
        switch o.kind {
        case .current: return L("\(money) · 现在", "\(money) · now", lang)
        case .missingDot: return L("\(money) · 少了小数点？", "\(money) · missing a decimal?", lang)
        case .extraZero: return L("\(money) · 多了个 0？", "\(money) · an extra 0?", lang)
        }
    }
}

// MARK: - 18 AA 的分摊

enum AAMath {

    struct Split: Equatable {
        /// 我的那份。
        let mine: Double
        /// 其他每个人的那份（我付的时 people − 1 份；别人付的时为空 —— 我欠付钱的那个人我的那份）。
        let others: [Double]
        /// 别人一共欠我多少（我付的时）。
        var owedToMe: Double { others.reduce(0, +) }
    }

    /// 分摊（平分：零头归我；自定我的那份：剩下的平分，零头一分一分给排前面的人；别人付的：我的 = 自定或基数）。
    /// 算术就是 E3 `IOUEngine.aaShares`（写入走的也是它）—— 屏上印的数和落库的数逐分相同。
    static func split(total: Double, people: Int, mine: Double? = nil, payerIsMe: Bool = true,
                      currency: String) -> Split? {
        let input = AASplitInput(total: total, currencyCode: currency, people: people, mine: mine,
                                 payerIsMe: payerIsMe, payerName: payerIsMe ? nil : "-",
                                 shopName: DefaultShops.fallbackCanonicalName, merchant: "-", date: StreetClock.now())
        guard let shares = try? IOUEngine.aaShares(input) else { return nil }
        return Split(mine: shares.mine, others: shares.others)
    }

    /// 名单里去掉「我」自己（1.0 的名单口径是「名单长度 = 一共几个人、含我」，⛔ App 不猜谁是我 ——
    /// 只去掉用户明明白白写成「我 / me」的那一项），剩下的按顺序当欠条的名字。
    static func otherNames(_ names: [String]) -> [String] {
        let me: Set<String> = ["我", "me", "i", "myself", "我自己"]
        return names
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !me.contains($0.lowercased()) }
    }
}

// MARK: - 40 改时间：最近七天

enum TimeSheetDays {

    struct Day: Hashable {
        let date: Date
        let strip: STDateStripDay
    }

    /// 今天和前六天（旧 → 新），标签「18 · WED」（稿里中英两版都印英文三个字母）。
    static func lastSeven(endingAt now: Date) -> [Day] {
        let cal = StreetClock.calendar
        let today = cal.startOfDay(for: now)
        return (0..<7).reversed().compactMap { (offset: Int) -> Day? in
            guard let d = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let day = String(cal.component(.day, from: d))
            return Day(date: d, strip: STDateStripDay(day: day, weekday: ReceiptFormat.weekday3(d)))
        }
    }

    /// 「刚才」：现在（抹掉秒）。
    static func justNow(_ now: Date) -> Date {
        let cal = StreetClock.calendar
        return cal.date(from: cal.dateComponents([.year, .month, .day, .hour, .minute], from: now)) ?? now
    }

    /// 「昨晚」：昨天 20:00（自己定的：稿里只写了「昨晚」两个字）。
    static func lastNight(_ now: Date) -> Date {
        let cal = StreetClock.calendar
        let yesterday = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now)) ?? now
        return cal.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday) ?? yesterday
    }

    /// 某一天 + 时 / 分。
    static func combine(day: Date, hour: Int, minute: Int) -> Date {
        let cal = StreetClock.calendar
        return cal.date(bySettingHour: max(0, min(23, hour)), minute: max(0, min(59, minute)), second: 0,
                        of: cal.startOfDay(for: day)) ?? day
    }
}

// MARK: - 店的口径（U2 读的几样数，全部从模型现算）

enum ReceiptRules {

    /// 店里的小票（算花掉的那种：`entryKind == nil`）。
    static func isShopReceipt(_ tx: Transaction) -> Bool {
        LedgerEntryKind.normalized(tx.entryKind) == nil
    }

    /// 欠条本身（借出 / 借入 / AA 的那一份欠条：`loanOut`）。14 页上它的「改金额 / 删除」不走普通小票那一档，
    /// 打开欠条自己的那一页（37 / 96，`IOUEngine.editIOU / deleteIOU`）—— 用户裁定 RULINGS H5-108 ⑤ A（W11 设计页 §1.5-d）。
    static func opensIOUSheet(_ tx: Transaction) -> Bool {
        tx.kind == .loanOut
    }

    /// 60 改金额 / 47 删除被欠条、目标那一头的规矩拦下时，弹层上那一句（W11 · RULINGS H5-108 ② ③）；别的错照旧「卡纸了」。
    @MainActor
    static func bankEditFailure(_ error: Error, tx: Transaction, context: ModelContext, lang: String = AppLanguage.current) -> String {
        let cur = code(tx.currencyCode)
        switch error {
        case IOUEngine.Refusal.overpaid:
            if let most = IOUEngine.repaymentMax(tx, context: context) {
                return L("比欠条欠的多了：这一笔最多 \(ReceiptFormat.exact(most, cur))。",
                         "That's more than the IOU is owed: at most \(ReceiptFormat.exact(most, cur)).", lang)
            }
            return L("比欠条欠的多了。", "That's more than the IOU is owed.", lang)
        case VaultEngine.Refusal.insufficientFunds:
            return L("这样目标里的钱就成负数了：取出来的比存进去的多。", "That would leave the goal below zero: more out than in.", lang)
        default:
            return ReceiptCopy.paperJam
        }
    }

    /// 固定账单打出来的（两种来源：E2 的电力只排除 "bill"，"bill-power" 算电力）。
    static func isBillSource(_ tx: Transaction) -> Bool {
        tx.source == ReceiptSource.bill || tx.source == "bill-power"
    }

    /// 这张算不算进本月电力（口径同 E2 `PowerEngine`：本期、电力那个币种、店里的小票、去掉 source == "bill"）。
    static func countsInPower(_ tx: Transaction, status: PowerEngine.PowerStatus?, now: Date = StreetClock.now()) -> Bool {
        guard let status, isShopReceipt(tx), tx.source != ReceiptSource.bill else { return false }
        guard code(tx.currencyCode) == code(status.currencyCode) else { return false }
        return PeriodEngine.range(containing: now).contains(tx.date)
    }

    static func code(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// 同一家店（按 `Transaction.category` 的折叠键）。
    static func sameShop(_ a: String, _ b: String) -> Bool {
        TransactionManager.categoryFoldKey(a) == TransactionManager.categoryFoldKey(b)
    }

    /// [from, to) 里的全部小票，按时间先后（同刻按记账时刻、再按 id）。
    static func receipts(from: Date, to: Date, context: ModelContext) -> [Transaction] {
        let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.date >= from && $0.date < to })
        return ((try? context.fetch(descriptor)) ?? []).sorted(by: RouteEngine.chronological)
    }

    /// 金额合计（按最小单位求和，不出浮点尾巴）。⚠️ 调用方保证同一币种。
    static func sum(_ rows: [Transaction], currency: String) -> Double {
        let minor = rows.reduce(0.0) { $0 + MoneyRounding.toMinorUnits($1.amount, code: currency).rounded() }
        return MoneyRounding.fromMinorUnits(minor, code: currency)
    }

    /// 一张小票那一期里、同一家店、同一币种的店里小票。
    static func shopRows(like tx: Transaction, context: ModelContext) -> [Transaction] {
        let period = PeriodEngine.range(containing: tx.date)
        let cur = code(tx.currencyCode)
        return receipts(from: period.lowerBound, to: period.upperBound, context: context).filter {
            isShopReceipt($0) && code($0.currencyCode) == cur && sameShop($0.category, tx.category)
        }
    }

    /// 14 屏「本月第 12 次来吃饭铺」：这张是它那一期这家店的第几次（正数张数；退款不算一次 → nil）。
    static func visitIndex(of tx: Transaction, context: ModelContext) -> Int? {
        guard isShopReceipt(tx), tx.amount > 0 else { return nil }
        let rows = shopRows(like: tx, context: context).filter { $0.amount > 0 }
        guard let i = rows.firstIndex(where: { $0.id == tx.id }) else { return nil }
        return i + 1
    }

    /// 小票号（FIXTURE §8-14「小票号是 UI 现算的，不入库」）：这张小票在整本账里按时间排第几张（全部档位都算，
    /// 同刻按记账时刻、再按 id）。U1 / U4 印小票号请用同一个口径。
    static func receiptNumber(of tx: Transaction, context: ModelContext) -> Int {
        let date = tx.date
        let all = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.date <= date }))) ?? []
        return all.filter { !RouteEngine.chronological(tx, $0) }.count
    }

    // MARK: 大额

    /// 大额（契约 §6「单张 ≥ 本月中位数 ×3 之类的规则由 U2 定并写明」）：
    /// 这张金额 ≥ 它那一期、同币种、店里的正数小票（去掉固定账单打的）金额**中位数 × 3**，且那一期至少有 5 张可比的小票；
    /// 固定账单打的、退款、钱庄的行都不算大额。夹具 11 月：47 张的中位数 £17.00 → 门槛 £51 ⇒ Amazon £59、Uniqlo £59、
    /// Wagamama £59.40、Muji £55 是大额（01 屏昨天那张 Amazon 标「大额」），Nando's £50.20 不是。
    static let bigMultiplier: Double = 3
    static let bigMinimumSample = 5

    static func bigThreshold(currency: String, periodContaining d: Date, context: ModelContext) -> Double? {
        let period = PeriodEngine.range(containing: d)
        let cur = code(currency)
        let amounts = receipts(from: period.lowerBound, to: period.upperBound, context: context)
            .filter { isShopReceipt($0) && !isBillSource($0) && $0.amount > 0 && code($0.currencyCode) == cur }
            .map(\.amount)
            .sorted()
        guard amounts.count >= bigMinimumSample else { return nil }
        let mid = amounts.count / 2
        let median = amounts.count % 2 == 1 ? amounts[mid] : (amounts[mid - 1] + amounts[mid]) / 2
        return median * bigMultiplier
    }

    static func isBig(_ tx: Transaction, context: ModelContext) -> Bool {
        guard isShopReceipt(tx), !isBillSource(tx), tx.amount > 0,
              let threshold = bigThreshold(currency: tx.currencyCode, periodContaining: tx.date, context: context)
        else { return false }
        return tx.amount >= threshold
    }

    // MARK: 39 常写

    /// 39 屏「常写」：历史备注里最常写的四句（一样多的按最近）；没有就用稿里那四个。
    static func frequentNotes(context: ModelContext, limit: Int = 4, lang: String = AppLanguage.current) -> [String] {
        let rows = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.note != nil }))) ?? []
        var counts: [String: (n: Int, last: Date)] = [:]
        for tx in rows {
            guard let note = TransactionManager.normalizedNote(tx.note), note.count <= 12 else { continue }
            let prev = counts[note] ?? (0, .distantPast)
            counts[note] = (prev.n + 1, max(prev.last, tx.date))
        }
        let top = counts.filter { $0.value.n >= 2 }
            .sorted { a, b in a.value.n != b.value.n ? a.value.n > b.value.n : a.value.last > b.value.last }
            .prefix(limit)
            .map(\.key)
        if top.count >= limit { return Array(top) }
        var out = Array(top)
        for d in defaultNotes(lang: lang) where out.count < limit && !out.contains(d) { out.append(d) }
        return out
    }

    static func defaultNotes(lang: String = AppLanguage.current) -> [String] {
        [L("和同事", "with colleagues", lang), L("和朋友", "with friends", lang),
         L("加班", "overtime", lang), L("出差", "work trip", lang)]
    }
}

// MARK: - 47 删掉这张小票：后果单

struct ReceiptConsequences: Equatable {

    struct Line: Equatable {
        let k: String
        let v: String
    }

    /// 单子上的行（STReceipt 的 lines）。
    let lines: [Line]
    // —— 算出来的数（单测读）——
    /// 店这一期删完之后的合计 / 次数（店里的小票才有）。
    let shopTotalAfter: Double?
    let visitsAfter: Int?
    /// 账本那一格（那一天、同币种、店里的小票）删完之后。
    let dayTotalAfter: Double?
    /// 这张收回几个章（stamp + noteStamp，还算数的）。
    let stampsTaken: Int
    /// 电力退回多少、退回之后剩多少（设了电力且这张算电力才有）。
    let powerReturned: Double?
    let powerLeftAfter: Double?
    /// AA 小票：一起删 / 留着的欠条（X1；不是 AA = 空，单子上不多行）。
    var debts = SplitDebtCascade()

    /// 47 屏的单子（UI-SPEC §3.14：店本月变成多少 · 账本那格变成多少（封不动）· 章收回 · 电力退回 · 后悔了去回执）。
    /// 钱庄的行（借还 / 进账 / 存取）不算花掉：没有店、账本、电力三行。
    @MainActor
    static func forDelete(_ tx: Transaction, context: ModelContext, now: Date = StreetClock.now(),
                          lang: String = AppLanguage.current) -> ReceiptConsequences {
        let cur = ReceiptRules.code(tx.currencyCode)
        var lines: [Line] = []
        var shopTotalAfter: Double?
        var visitsAfter: Int?
        var dayTotalAfter: Double?
        var powerReturned: Double?
        var powerLeftAfter: Double?

        if ReceiptRules.isShopReceipt(tx) {
            // ① 店：它那一期这家店删完之后（本期 = 到今天为止；往期 = 整期）。
            let rows = ReceiptRules.shopRows(like: tx, context: context).filter { $0.id != tx.id }
            let total = ReceiptRules.sum(rows, currency: cur)
            let visits = rows.filter { $0.amount > 0 }.count
            shopTotalAfter = total
            visitsAfter = visits
            let current = PeriodEngine.range(containing: now).contains(tx.date)
            let shopName = ReceiptCopy.shopLabel(canonical: tx.category, lang: lang)
            let when = current ? L("本月", "this month", lang) : PeriodEngine.label(PeriodEngine.key(for: tx.date), lang: lang)
            let money = ReceiptFormat.exact(total, cur)
            lines.append(Line(k: shopName,
                              v: lang.hasPrefix("zh") ? "\(when)变成 \(money) · \(visits) 次"
                                                      : "\(when) becomes \(money) · \(ReceiptCopy.visits(visits, lang: lang))"))

            // ② 账本那一格：那一天、同币种、店里的小票。
            let cal = StreetClock.calendar
            let dayStart = cal.startOfDay(for: tx.date)
            let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
            let dayRows = ReceiptRules.receipts(from: dayStart, to: dayEnd, context: context).filter {
                $0.id != tx.id && ReceiptRules.isShopReceipt($0) && ReceiptRules.code($0.currencyCode) == cur
            }
            let dayTotal = ReceiptRules.sum(dayRows, currency: cur)
            dayTotalAfter = dayTotal
            let dot = ReceiptFormat.dot(tx.date)
            lines.append(Line(k: L("账本", "Ledger", lang),
                              v: L("\(dot) 那格变成 \(ReceiptFormat.exact(dayTotal, cur)) · 封不动",
                                   "the \(dot) cell becomes \(ReceiptFormat.exact(dayTotal, cur)) · seal stays", lang)))
        }

        // ③ 章：这张还算数的章（stamp + noteStamp）。
        let stamps = StampEngine.awards(sourceID: tx.id, kinds: AwardKind.stampKinds, context: context)
            .filter { $0.revokedAt == nil }.count
        let stampLine: String
        switch stamps {
        case 0: stampLine = L("这张没有章，不收", "no stamps on this one", lang)
        case 1: stampLine = L("这张的 1 个收回（写了一句的收 2 个）", "1 stamp taken back (2 if it had a note)", lang)
        default: stampLine = L("这张的 \(stamps) 个收回（写了一句的）", "\(stamps) stamps taken back (it had a note)", lang)
        }
        lines.append(Line(k: L("章", "Stamps", lang), v: stampLine))

        // ④ 电力：设了电力、这张算电力。
        if let status = PowerEngine.status(context: context), ReceiptRules.countsInPower(tx, status: status, now: now) {
            let back = tx.amount
            let left = status.left + back
            powerReturned = back
            powerLeftAfter = left
            let money = ReceiptFormat.exact(abs(back), status.currencyCode)
            let leftMoney = ReceiptFormat.exact(left, status.currencyCode)
            lines.append(Line(k: L("电力", "Power", lang),
                              v: back >= 0 ? L("退回 \(money) · 剩 \(leftMoney)", "\(money) returned · \(leftMoney) left", lang)
                                           : L("少了 \(money) · 剩 \(leftMoney)", "\(money) less · \(leftMoney) left", lang)))
        }

        // ④¼ W11（RULINGS H5-108 ② ③）：还款删掉之后它分到的欠条还剩多少（原来还清的写明重新挂回）、存取删掉之后目标存着多少。
        //     和掌柜那张确认小票（`AssistantWriteToolsReceiptCopy.iouLine / goalLine`）同一句话。
        lines += bankRowLines(tx, context: context, lang: lang).map { Line(k: $0.k, v: $0.v) }

        // ④½ AA 的欠条（X1）：一起删的点名（谁、各多少钱）、还过钱留着的说一句为什么留。没有欠条不多行。
        let debts = IOUEngine.deleteCascade(of: tx.id, context: context)
        lines += debts.lines(lang: lang).map { Line(k: $0.k, v: $0.v) }

        // ⑤ 后悔了。
        lines.append(Line(k: L("后悔了", "Changed your mind?", lang),
                          v: L("20 条回执里能撤销 · 原样回来", "undo from the last 20 history items · comes back as it was", lang)))

        return ReceiptConsequences(lines: lines, shopTotalAfter: shopTotalAfter, visitsAfter: visitsAfter,
                                   dayTotalAfter: dayTotalAfter, stampsTaken: stamps,
                                   powerReturned: powerReturned, powerLeftAfter: powerLeftAfter, debts: debts)
    }

    /// W11：删掉一笔还款 / 存取时，欠条 / 目标那一两行（删不了的 —— 目标会变负 —— 不印：删除钮那一下会照实拒）。
    @MainActor
    static func bankRowLines(_ tx: Transaction, context: ModelContext, lang: String) -> [(k: String, v: String)] {
        if tx.kind == .loanRepay, let effects = try? IOUEngine.repaymentEffects(tx, change: .delete, context: context) {
            return effects.prefix(3).map { (k: L("欠条", "IOU", lang), v: AssistantWriteToolsReceiptCopy.iouLine($0, lang)) }
        }
        if tx.kind == .savingsDeposit, let effect = try? VaultEngine.rowEffect(tx, newAmount: nil, context: context) {
            return [AssistantWriteToolsReceiptCopy.goalLine(effect, lang)]
        }
        return []
    }
}
