//
//  BankCopy.swift
//  finance · v7 屏幕组 U8 钱庄 —— 金额、日期、每一句话怎么印（纯函数，单测直接测）
//
//  口径：
//  · 金额照契约 §6 `STMoney`：店面 / 月总额 / 黑块大数用整数（£2,098）；小票、欠条用两位（£24.00）；
//    小票行右边那列不带币种符号（「24.00」，稿图 20 / 42 / 43）；钱进来前缀「+」（绿色由 STReceiptRow 的 .income 画）。
//    符号表与设计层 `STMoney.symbol` 同一张；K2 对拍后只有 `bare` 与日期转调了设计层，其余见 `BankMoney.symbol` 的注释。
//  · 句子里的钱（「借的 £500 · 11.15 还了 £200」「差的 £6」）用 `compact`：整数就不带小数，有零头才印两位。
//  · 文案逐句照 screens.html 的 20 / 37 / 42 / 43 / 44 / 45 / 46 / 48 段与英文词典 i18n-en-1 / 2 / 3.js（键 = 中文原文）。
//  · ⛔ 不跨币种求和；⛔ 没有百分比。
//

import Foundation

// MARK: - 金额

enum BankMoney {

    /// 币种符号 = `STMoney.symbol`（码两头的空格那一步 11-10 起也在设计层做）。
    static func symbol(_ code: String) -> String { STMoney.symbol(code) }

    /// 输入框那套（`BankInput`）：不分组的数 = `STMoney.bare(digits:)` 再由调用处去掉「,」；位数、整不整是输入框自己的判断。
    static func number(_ value: Double, fractionDigits: Int) -> String { STMoney.bare(value, digits: fractionDigits) }

    static func digits(_ code: String) -> Int { MoneyRounding.minorUnits(code) }

    /// `exact(24, "GBP") → "£24.00"`；负数前缀 −（U+2212，稿图 43「−150.00」同一个字）= `STMoney.exact`。
    static func exact(_ v: Double, _ code: String) -> String { STMoney.exact(v, code) }

    /// `whole(2150, "GBP") → "£2,150"` = `STMoney.whole`。
    static func whole(_ v: Double, _ code: String) -> String { STMoney.whole(v, code) }

    /// 句子里的钱：整数不带小数（「£500」），有零头印两位（「£31.50」）= `STMoney.compact`。
    static func compact(_ v: Double, _ code: String) -> String { STMoney.compact(v, code) }

    /// 只要数、不要符号的整数：`plain(3200) → "3,200"`（掌柜那句「工资 3,200 − 固定账单 1,278」）= `STMoney.bare(digits: 0)`。
    static func plain(_ v: Double) -> String { STMoney.bare(v, digits: 0) }

    /// 小票行右边那列：`bare(24, "GBP") → "24.00"`（不带币种符号、不带正负号；方向由行的 kind 定）= `STMoney.bare`。
    static func bare(_ v: Double, _ code: String) -> String { STMoney.bare(v, code) }

    /// 带正负号的两位：`signedExact(450, "GBP") → "+£450.00"`、`signedExact(-150, …) → "−£150.00"`；零「£0.00」不带号 = `STMoney.signed(whole: false)`。
    static func signedExact(_ v: Double, _ code: String) -> String { STMoney.signed(v, code, whole: false) }

    /// 带正负号的句子金额：`signedCompact(32, "GBP") → "+£32"` = `STMoney.signedCompact`。
    static func signedCompact(_ v: Double, _ code: String) -> String { STMoney.signedCompact(v, code) }

    /// 这个数在这个币种里没有零头（最小单位上是整数个主单位）—— 输入框判断要不要带小数。
    static func isWhole(_ v: Double, _ code: String) -> Bool {
        let minor = MoneyRounding.toMinorUnits(abs(v), code: code)
        let scale = pow(10.0, Double(digits(code)))
        return minor.truncatingRemainder(dividingBy: scale) == 0
    }
}

// MARK: - 日期

enum BankDates {

    /// 「11.22」（小票行的日子；与 E3 `BillsEngine.dayText` 同一个格式）。
    static func md(_ d: Date) -> String { STDates.md(d) }

    /// 从 `from` 那天到 `now` 那天隔了几天（按本地日历的自然日，今天 = 0；`from` 在以后也算 0）。
    static func daysBetween(_ from: Date, _ now: Date) -> Int {
        let cal = StreetClock.calendar
        let n = cal.dateComponents([.day], from: cal.startOfDay(for: from), to: cal.startOfDay(for: now)).day ?? 0
        return max(0, n)
    }

    /// 「11 天了」/ "11 days ago"；当天「今天」/ "today"。（37 屏副标题；欠条引擎不存这句，UI 现算 —— E3 回报）
    static func ago(_ days: Int, lang: String = AppLanguage.current) -> String {
        if days <= 0 { return L("今天", "today", lang) }
        return L("\(days) 天了", days == 1 ? "1 day ago" : "\(days) days ago", lang)
    }

    /// 「11 月 20 日」/ "20 Nov"（45 屏 WHEN）。
    static func longDay(_ d: Date, lang: String = AppLanguage.current) -> String { STDates.monthDay(d, lang: lang) }

    /// 「12 月底」/ "end of Dec"（46 屏「什么时候」的快捷项）。
    static func monthEnd(_ d: Date, lang: String = AppLanguage.current) -> String {
        let m = StreetClock.calendar.component(.month, from: d)
        return L("\(m) 月底", "end of \(PeriodEngine.englishMonths[max(1, min(12, m))])", lang)
    }

    /// 那个月最后一天的 23:59（目标的截止日）。
    static func endOfMonth(containing d: Date) -> Date {
        let cal = StreetClock.calendar
        guard let month = cal.dateInterval(of: .month, for: d) else { return d }
        let lastDay = cal.date(byAdding: .day, value: -1, to: month.end) ?? d
        return cal.date(bySettingHour: 23, minute: 59, second: 0, of: lastDay) ?? lastDay
    }

    /// 英文序数：20th / 1st / 22nd / 11th。
    static func ordinal(_ n: Int) -> String { STDates.ordinal(n) }

    /// 「三个字母」的星期（40 / 45 的日期条：中英都是 MON TUE …，稿图 40 屏同）。
    static func weekdayShort(_ d: Date) -> String { STDates.weekday3(d) }
}

// MARK: - 文案

enum BankCopy {

    static func zh(_ lang: String) -> Bool { lang.hasPrefix("zh") }

    /// 英文复数（词典 `P(n, w)`）：1 IOU / 4 IOUs。
    static func plural(_ n: Int, _ word: String, _ plural: String? = nil) -> String {
        "\(n) \(n == 1 ? word : (plural ?? word + "s"))"
    }

    // MARK: 页头

    static func back(_ lang: String = AppLanguage.current) -> String { L("街区", "Street", lang) }
    /// 返回钮上的字 = 按了真的会回到的地方（同 28 屏 `BillCopy.backLabel`，FX-F · Q3）：掌柜带来办欠条 / 报销 / 金库时，钱庄页压在掌柜频道的根上，
    /// 返回回到聊天 ⇒「掌柜」；从街区进来的照旧「街区」。退场那一拍栈里已经没有这一页：栈空了就是从根上退的。
    /// `revealed`（iPhone Duo · D5b）：掌柜栈退空之后露出来的频道 —— 页面传 `router.backLabelChannel`。一格时它在掌柜频道里就是 `.keeper`，
    /// 和原来写死的 `.keeper` 同一个值；两格时掌柜层退空露出右格的 `mainChannel`，字写那一格的名字（契约 §3.2 末条）。不给（旧调用、单测）= `.keeper`。
    static func backLabel(path: [STRoute], channel: STChannel, revealed: STChannel? = nil,
                          lang: String = AppLanguage.current) -> String {
        guard channel == .keeper else { return back(lang) }
        let keeper = (revealed ?? .keeper).title(english: !lang.hasPrefix("zh"))
        let index = path.lastIndex { if case .bank = $0 { return true } else { return false } }
        if let index { return index == 0 ? keeper : back(lang) }
        return path.isEmpty ? keeper : back(lang)
    }
    static func title(_ lang: String = AppLanguage.current) -> String { L("钱庄", "Bank", lang) }
    static func signSmall(_ lang: String = AppLanguage.current) -> String {
        L("SHOP · 进账 · 借还 · 金库", "BANK · INCOME · IOUs · VAULT", lang)
    }

    static func counterTitle(_ c: BankCounter, lang: String = AppLanguage.current) -> String {
        switch c {
        case .income: return L("进账", "Income", lang)
        case .ious: return L("借还 · 欠条", "IOUs", lang)
        case .vault: return L("金库", "Vault", lang)
        }
    }

    /// 三个胶囊的顺序（稿图：进账 · 借还 · 金库）。
    static let counterOrder: [BankCounter] = [.income, .ious, .vault]

    // MARK: 黑块（三个柜台各一块）

    /// 一块黑块的全部字。
    struct Block: Equatable {
        var k: String
        var right: String
        var big: String
        var bigPlaceholder: Bool
        var side: String
        var capL: String?
        var capR: String?
    }

    /// 20 屏：IOU · 欠条 · £286 · 别人欠我 / 4 张欠条 · 我欠别人 £300 · 1 张 · 本月收回 £24 · 还了 £200。
    static func iouBlock(_ s: IOUSummary, lang: String = AppLanguage.current) -> Block {
        let c = s.currency
        let iOweLine: String
        if s.iOweCount == 0 {
            iOweLine = L("我不欠别人", "I owe nobody", lang)
        } else {
            iOweLine = L("我欠别人 \(BankMoney.whole(s.iOwe, c)) · \(s.iOweCount) 张",
                         "I owe \(BankMoney.whole(s.iOwe, c)) · \(plural(s.iOweCount, "IOU"))", lang)
        }
        return Block(k: L("IOU · 欠条", "IOUs", lang),
                     right: L("不算花掉 · 不算电力", "NOT SPENDING · NOT POWER", lang),
                     big: BankMoney.whole(s.owedToMe, c),
                     bigPlaceholder: s.owedCount == 0,
                     side: L("别人欠我\n\(s.owedCount) 张欠条", "owed to me\n\(plural(s.owedCount, "IOU"))", lang),
                     capL: iOweLine,
                     capR: L("本月收回 \(BankMoney.whole(s.received, c)) · 还了 \(BankMoney.whole(s.repaid, c))",
                             "Got back \(BankMoney.whole(s.received, c)) · repaid \(BankMoney.whole(s.repaid, c)) this month",
                             lang))
    }

    /// 进账黑块要的数（引擎读出来的，纯数据，好测）。
    struct IncomeFacts: Equatable {
        var currency: String
        var total: Double
        var previousTotal: Double
        /// 本期每种来源几张（只放有的）。
        var countBySource: [IncomeSource: Int]
        /// 固定进账（在跑的那条）：来源、每月几号、自动还是先问我、下一张。
        var fixedSource: IncomeSource?
        var fixedDay: Int?
        var fixedAskFirst: Bool = false
        var fixedNext: Date?

        var count: Int { countBySource.values.reduce(0, +) }
    }

    /// 42 屏：INCOME · 本月进账 · £3,404 · 3 张 / 工资 1 · 转账 1 · 利息 1 · 工资 20 号 · 自动 · 下一张 12.20 · 上月 £3,204。
    static func incomeBlock(_ f: IncomeFacts, lang: String = AppLanguage.current) -> Block {
        let c = f.currency
        let side: String
        if f.count == 0 {
            side = L("这个月还没有进账", "no income yet this month", lang)
        } else {
            let parts = IncomeSource.allCases.compactMap { src -> String? in
                guard let n = f.countBySource[src], n > 0 else { return nil }
                return zh(lang) ? "\(src.zh) \(n)" : "\(src.en.lowercased()) \(n)"
            }
            side = L("\(f.count) 张", plural(f.count, "receipt"), lang) + "\n" + parts.joined(separator: " · ")
        }
        var capL: String?
        if let src = f.fixedSource, let day = f.fixedDay {
            let mode = f.fixedAskFirst ? L("先问我", "ask me", lang) : L("自动", "auto", lang)
            var line = zh(lang) ? "\(src.zh) \(day) 号 · \(mode)" : "\(src.en) on the \(BankDates.ordinal(day)) · \(mode)"
            if let next = f.fixedNext {
                line += L(" · 下一张 \(BankDates.md(next))", " · next \(BankDates.md(next))", lang)
            }
            capL = line
        }
        return Block(k: L("INCOME · 本月进账", "INCOME · THIS MONTH", lang),
                     right: L("不算花掉 · 不进电力", "NOT SPENDING · NOT POWER", lang),
                     big: BankMoney.whole(f.total, c),
                     bigPlaceholder: f.count == 0,
                     side: side,
                     capL: capL,
                     capR: L("上月 \(BankMoney.whole(f.previousTotal, c))", "last month \(BankMoney.whole(f.previousTotal, c))", lang))
    }

    /// 金库黑块要的数。
    struct VaultFacts: Equatable {
        var currency: String
        var total: Double
        var goalCount: Int
        var savedThisMonth: Double
        var autoSave: Double
        var nextPayday: Date?
        var previousSaved: Double
        var previousWithdrawn: Double
    }

    /// 43 屏：VAULT · 金库 · £2,150 · 2 个目标 / 本月存了 £600 · 发工资后自动存 £300 · 下次 12.20 · 上月存 £300 · 取 £150。
    static func vaultBlock(_ f: VaultFacts, lang: String = AppLanguage.current) -> Block {
        let c = f.currency
        var capL: String?
        if BankKit.minor(f.autoSave, c) > 0 {
            var line = L("发工资后自动存 \(BankMoney.whole(f.autoSave, c))", "Auto-save \(BankMoney.whole(f.autoSave, c)) after payday", lang)
            if let next = f.nextPayday {
                line += L(" · 下次 \(BankDates.md(next))", " · next \(BankDates.md(next))", lang)
            }
            capL = line
        }
        return Block(k: L("VAULT · 金库", "VAULT", lang),
                     right: L("存着的 · 不算花掉", "SAVED · NOT SPENDING", lang),
                     big: BankMoney.whole(f.total, c),
                     bigPlaceholder: BankKit.minor(f.total, c) == 0,
                     side: L("\(f.goalCount) 个目标\n本月存了 \(BankMoney.whole(f.savedThisMonth, c))",
                             "\(plural(f.goalCount, "goal"))\nsaved \(BankMoney.whole(f.savedThisMonth, c)) this month", lang),
                     capL: capL,
                     capR: L("上月存 \(BankMoney.whole(f.previousSaved, c)) · 取 \(BankMoney.whole(f.previousWithdrawn, c))",
                             "last month: saved \(BankMoney.whole(f.previousSaved, c)) · took out \(BankMoney.whole(f.previousWithdrawn, c))",
                             lang))
    }

    // MARK: 欠条

    /// 小票行名字后面那张标签：AA / 借出 / 借入 / 报销（英文 AA / LENT / BORROWED / CLAIM，STTag 自己转大写）。
    static func kindTag(_ k: IOURow.Kind, lang: String = AppLanguage.current) -> String {
        switch k {
        case .split: return "AA"
        case .lent: return L("借出", "LENT", lang)
        case .borrowed: return L("借入", "BORROWED", lang)
        case .claim: return L("报销", "CLAIM", lang)
        }
    }

    /// 37 屏副标题开头那个词：AA / 借出 / 借入 / 报销（英文 Split / Lent / Borrowed / Claim）。
    static func kindWord(_ k: IOURow.Kind, lang: String = AppLanguage.current) -> String {
        switch k {
        case .split: return L("AA", "Split", lang)
        case .lent: return L("借出", "Lent", lang)
        case .borrowed: return L("借入", "Borrowed", lang)
        case .claim: return L("报销", "Claim", lang)
        }
    }

    /// 一张欠条「为了什么」：报销 = 垫付那家 + 备注（「Uber 出差」）；别的 = 备注（「Nando's 晚饭 · 四人平分」），没写备注 = 空。
    static func what(_ row: IOURow, lang: String = AppLanguage.current) -> String? {
        let note = row.note?.trimmingCharacters(in: .whitespacesAndNewlines)
        if row.kind == .claim {
            guard let note, !note.isEmpty else { return row.merchant }
            return zh(lang) ? "\(row.merchant) \(note)" : "\(row.merchant) · \(note)"
        }
        guard let note, !note.isEmpty else { return nil }
        return note
    }

    /// 「收回来的」那一行的主语：备注的第一段（「Nando's 晚饭 · 四人平分」→「Nando's 晚饭」）；报销 = 垫付那家。
    static func subject(_ row: IOURow, lang: String = AppLanguage.current) -> String {
        if row.kind == .claim { return row.merchant }
        let note = row.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let first = note.components(separatedBy: " · ").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return first.isEmpty ? row.who : first
    }

    /// 20 屏「别人欠我 / 我欠别人」一行底下那句小字。
    /// · 报销：「Uber 出差 · 已提交，等打款 · 点开：到账了」；
    /// · 还了一部分：「借的 £500 · 11.15 还了 £200」（备注在前、没备注写原额）；
    /// · 其余：备注；没备注写「借出 £200」/「借的 £500」。
    static func openRowSub(_ row: IOURow, lang: String = AppLanguage.current) -> String {
        let c = row.currency
        if row.kind == .claim {
            let head = what(row, lang: lang) ?? row.merchant
            return head + L(" · 已提交，等打款 · 点开：到账了", " · submitted, awaiting payment · tap: it arrived", lang)
        }
        let original = BankMoney.compact(row.original, c)
        let principal = row.direction == .owedToMe
            ? L("借出 \(original)", "Lent \(original)", lang)
            : L("借的 \(original)", "Borrowed \(original)", lang)
        let head = what(row, lang: lang) ?? principal
        guard !row.repayments.isEmpty else { return head }
        let tail: String
        if row.repayments.count == 1, let r = row.repayments.first {
            tail = L("\(BankDates.md(r.date)) 还了 \(BankMoney.compact(r.amount, c))",
                     "repaid \(BankMoney.compact(r.amount, c)) on \(BankDates.md(r.date))", lang)
        } else {
            tail = L("还了 \(BankMoney.compact(row.repaid, c))（\(row.repayments.count) 次）",
                     "repaid \(BankMoney.compact(row.repaid, c)) in \(row.repayments.count) goes", lang)
        }
        return head + " · " + tail
    }

    /// 「收回来的」一行底下那句：「Nando's 晚饭 · 转账收到了」（主语 · 那笔还款的备注；没备注写「收到了」，报销写「报销到账」）。
    static func receivedRowSub(_ row: IOURow, lang: String = AppLanguage.current) -> String {
        let how: String
        if let note = row.repayments.first?.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            how = note
        } else {
            how = row.kind == .claim ? L("报销到账", "claim paid", lang) : L("收到了", "received", lang)
        }
        return subject(row, lang: lang) + " · " + how
    }

    /// 37 屏标题：「阿明 · 欠你 £24.00」；96 屏：「你欠小王 £300.00」。
    static func iouTitle(_ row: IOURow, lang: String = AppLanguage.current) -> String {
        let money = BankMoney.exact(row.amount > 0 ? row.amount : row.original, row.currency)
        if row.settledAt != nil || row.amount <= 0 {
            return L("\(row.who) · 结清了", "\(row.who) · settled", lang)
        }
        // 我欠别人的照稿图 96：「你欠小王 £300.00」/ "You owe Wang £300.00"（N3；原来是「小王 · 你欠 £300.00」）。
        return row.direction == .owedToMe
            ? L("\(row.who) · 欠你 \(money)", "\(row.who) · owes you \(money)", lang)
            : L("你欠\(row.who) \(money)", "You owe \(row.who) \(money)", lang)
    }

    /// 37 屏副标题：「AA · 11.22 Nando's 晚饭 · 四人平分 · 2 天了」。
    static func iouSub(_ row: IOURow, now: Date, lang: String = AppLanguage.current) -> String {
        var head = kindWord(row.kind, lang: lang) + " · " + BankDates.md(row.date)
        if let w = what(row, lang: lang) { head += " " + w }
        return head + " · " + BankDates.ago(BankDates.daysBetween(row.date, now), lang: lang)
    }

    /// 欠条编号：「No.IOU-0012」（全部欠条按日子排的第几张；UI 现算、不入库 —— E3 回报 / FIXTURE §8-14 同一个口径）。
    static func iouNumber(_ n: Int) -> String { String(format: "No.IOU-%04d", max(0, n)) }

    /// 欠条图（`STIOUCard`）的四个字段：谁 · 多少 · 哪顿 · 编号。
    struct CardFields: Equatable {
        var who: String
        var amount: String
        var what: String
        var no: String
    }

    /// 37 屏欠条图：`who` 阿明 · `amount` £24.00 · `what`「Nando's 晚饭 · 四人平分 · 11.22 · 还了点「还了」，我这边自动收」· `no` No.IOU-0004。
    static func cardFields(_ row: IOURow, number: Int, lang: String = AppLanguage.current) -> CardFields {
        let amount = BankMoney.exact(row.amount > 0 ? row.amount : row.original, row.currency)
        var parts: [String] = []
        if let w = what(row, lang: lang) { parts.append(w) }
        parts.append(BankDates.md(row.date))
        parts.append(L("还了点「还了」，我这边自动收", "tap “paid” when done and I’ll record it", lang))
        return CardFields(who: row.who, amount: amount, what: parts.joined(separator: " · "), no: iouNumber(number))
    }

    /// 37 屏「催一下」分享出去的那一句（图之外带的字）。
    static func nudgeText(_ row: IOURow, lang: String = AppLanguage.current) -> String {
        let money = BankMoney.exact(row.amount > 0 ? row.amount : row.original, row.currency)
        let w = what(row, lang: lang).map { " · \($0)" } ?? ""
        return L("\(row.who)，欠条在这：\(money)\(w)", "\(row.who), here’s the IOU: \(money)\(w)", lang)
    }

    /// 我欠别人的那张欠条（37 屏换成一张小票）：借的多少 / 哪天还了多少 / 还剩多少。
    static func oweLines(_ row: IOURow, lang: String = AppLanguage.current) -> [(String, String)] {
        let c = row.currency
        var out: [(String, String)] = [
            (L("借的", "Borrowed", lang), BankDates.md(row.date) + " · " + BankMoney.exact(row.original, c)),
        ]
        for r in row.repayments {
            out.append((L("还了", "Repaid", lang), BankDates.md(r.date) + " · " + BankMoney.exact(r.amount, c)))
        }
        out.append((L("还剩", "Left", lang), BankMoney.exact(row.amount, c)))
        return out
    }

    /// 删掉一张欠条前的单子（危险操作写清后果，同 34 / 38 / 47 的写法）。
    static func deleteLines(_ row: IOURow, lang: String = AppLanguage.current) -> [(String, String)] {
        var out: [(String, String)] = [
            (L("这张欠条", "This IOU", lang), L("从钱庄摘下 · 不打小票", "off the Bank · no receipt", lang)),
        ]
        if !row.repayments.isEmpty {
            out.append((L("还过的", "Repayments", lang),
                        L("\(row.repayments.count) 张一起删", "\(plural(row.repayments.count, "receipt")) go with it", lang)))
        }
        if row.kind == .split {
            out.append((L("AA 那顿", "The split", lang), L("你那份留在店里，不动", "your share stays in the shop", lang)))
        }
        out.append((L("后悔了", "Changed your mind?", lang), L("20 条回执里能撤销", "undo from the last 20 history items", lang)))
        return out
    }

    // MARK: 报销到账（48）

    /// 48 屏标题：「公司 · 报销 Uber £38.00」/ "Work · Uber claim £38.00"。
    static func claimTitle(_ row: IOURow, lang: String = AppLanguage.current) -> String {
        let money = BankMoney.exact(row.original, row.currency)
        return L("\(row.who) · 报销 \(row.merchant) \(money)", "\(row.who) · \(row.merchant) claim \(money)", lang)
    }

    /// 48 屏副标题：「11.19 垫的 · 出差 · 提交 5 天了 · 当时从出行铺挪进了钱庄」。
    static func claimSub(_ row: IOURow, shop: String, now: Date, lang: String = AppLanguage.current) -> String {
        let days = BankDates.daysBetween(row.date, now)
        var parts = [L("\(BankDates.md(row.date)) 垫的", "Paid \(BankDates.md(row.date))", lang)]
        if let note = row.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty { parts.append(note) }
        parts.append(days == 0 ? L("今天提交", "submitted today", lang)
                               : L("提交 \(days) 天了", days == 1 ? "submitted 1 day ago" : "submitted \(days) days ago", lang))
        parts.append(L("当时从\(shop)铺挪进了钱庄", "moved from \(shop) to the Bank", lang))
        return parts.joined(separator: " · ")
    }

    /// 48 屏的单子（报销差额）：
    /// · 全额 / 实收 = 垫付：到账 +£38 · 绿色小票 · +1 章 / 这张欠条 结清 · 从钱庄摘下；
    /// · 实收少：多一行「差的 £6 · 记回出行铺 · 算 11.19 那天 · 进电力」；
    /// · 实收 0：到账那行写「没到账 · 不打绿色小票」，差的 = 全额；
    /// · 实收比垫的多：只一行「比垫的多 · 收不了」（钮置灰，引擎 `ExpenseClaimLedger.settlement` 也拒）。
    static func claimLines(claimed: Double, received: Double?, currency c: String, shop: String, paidOn: Date,
                           lang: String = AppLanguage.current) -> [(String, String)] {
        let claimedMinor = BankKit.minor(claimed, c)
        let got = received ?? claimed
        let gotMinor = BankKit.minor(max(0, got), c)
        if gotMinor > claimedMinor {
            return [(L("到账", "Received", lang), L("比垫的多 · 收不了", "more than you paid · can’t take it", lang))]
        }
        var out: [(String, String)] = []
        if gotMinor > 0 {
            out.append((L("到账", "Received", lang),
                        L("\(BankMoney.signedCompact(got, c)) · 绿色小票 · +1 章", "\(BankMoney.signedCompact(got, c)) · green receipt · +1 stamp", lang)))
        } else {
            out.append((L("到账", "Received", lang), L("没到账 · 不打绿色小票", "nothing arrived · no green receipt", lang)))
        }
        let shortMinor = claimedMinor - gotMinor
        if shortMinor > 0 {
            let short = BankMoney.compact(BankKit.fromMinor(shortMinor, c), c)
            out.append((L("差的 \(short)", "Missing \(short)", lang),
                        L("记回\(shop)铺 · 算 \(BankDates.md(paidOn)) 那天 · 进电力",
                          "back to \(shop) · dated \(BankDates.md(paidOn)) · counts toward power", lang)))
        }
        out.append((L("这张欠条", "This IOU", lang), L("结清 · 从钱庄摘下", "settled · off the Bank", lang)))
        return out
    }

    /// 「不报了」之前的单子。
    static func claimDropLines(_ row: IOURow, shop: String, lang: String = AppLanguage.current) -> [(String, String)] {
        let money = BankMoney.compact(row.original, row.currency)
        return [
            (L("这张小票", "This receipt", lang), L("\(money) 全记回\(shop)铺 · 算 \(BankDates.md(row.date)) 那天",
                                                   "\(money) all back to \(shop) · dated \(BankDates.md(row.date))", lang)),
            (L("电力", "Power", lang), L("跟着算进去", "counts again", lang)),
            (L("这张欠条", "This IOU", lang), L("从钱庄摘下", "off the Bank", lang)),
            (L("后悔了", "Changed your mind?", lang), L("20 条回执里能撤销", "undo from the last 20 history items", lang)),
        ]
    }

    // MARK: 金库目标（43 / 46）

    /// 目标卡要的数（引擎读出来的）。
    struct GoalFacts: Equatable {
        var name: String
        var currency: String
        var target: Double
        var have: Double
        var left: Double
        var deadline: Date?
        var monthsToGo: Int?
        var monthlyPace: Double
        var catchUp: Double?
        var segmentsOn: Int
        var completed: Bool
    }

    /// 一张目标卡的字。
    struct GoalCard: Equatable {
        var name: String
        var by: String
        var have: String
        var want: String
        var on: Int
        var left: String
        var pace: String
        var done: Bool
    }

    /// 43 屏目标卡：「日本机票 · 12.15 前 · £800 / £1,200 · 还差 £400 · 按每月 £267 · 2 个月到 · 想赶上再存 £400」。
    /// 「按每月」= 引擎 `VaultEngine.monthlyPace`（最近三个月平均净存）；稿图写的 £300 / 应急 6 个月照不出来，照引擎的数（E3 回报，总控 11-09 定）。
    static func goalCard(_ g: GoalFacts, lang: String = AppLanguage.current) -> GoalCard {
        let c = g.currency
        let done = g.completed || BankKit.minor(g.left, c) == 0
        let by = g.deadline.map { L("\(BankDates.md($0)) 前", "by \(BankDates.md($0))", lang) } ?? L("不急", "no rush", lang)
        return GoalCard(name: g.name, by: by,
                        have: BankMoney.whole(g.have, c), want: BankMoney.whole(g.target, c),
                        on: max(0, min(20, g.segmentsOn)),
                        left: done ? L("存到了", "reached", lang) : L("还差 \(BankMoney.whole(g.left, c))", "\(BankMoney.whole(g.left, c)) to go", lang),
                        pace: goalPace(g, lang: lang),
                        done: done)
    }

    /// 目标卡右下那句「几个月到」。
    static func goalPace(_ g: GoalFacts, lang: String = AppLanguage.current) -> String {
        let c = g.currency
        if g.completed || BankKit.minor(g.left, c) == 0 {
            return L("月结单盖「存到了」章", "SAVED on the statement", lang)
        }
        guard let months = g.monthsToGo, BankKit.minor(g.monthlyPace, c) > 0 else {
            return L("最近三个月没存进去", "nothing saved in the last 3 months", lang)
        }
        var line = L("按每月 \(BankMoney.whole(g.monthlyPace, c)) · \(months) 个月到",
                     "at \(BankMoney.whole(g.monthlyPace, c)) a month · \(plural(months, "month"))", lang)
        if let extra = g.catchUp, BankKit.minor(extra, c) > 0 {
            line += L(" · 想赶上再存 \(BankMoney.whole(extra, c))", " · add \(BankMoney.whole(extra, c)) to make it", lang)
        }
        return line
    }

    /// 46 屏底下那句：「按每月 £200，8 个月到。想快点就多存一点，或者先把日本机票存完再开。」
    /// `other` = 另一个设了自动存的目标（有就提一句先把它存完）。
    static func newGoalNote(target: Double, autoSave: Double?, currency c: String, other: String?,
                            lang: String = AppLanguage.current) -> String {
        guard BankKit.minor(target, c) > 0 else {
            return L("先写要多少。存到了月结单盖「存到了」章。", "Set an amount first. Reaching it stamps SAVED on the statement.", lang)
        }
        guard let auto = autoSave, BankKit.minor(auto, c) > 0,
              let months = VaultEngine.monthsToGo(left: target, perMonth: auto, code: c) else {
            return L("不设自动存也行，想存的时候点「往金库存」。", "No auto-save is fine; tap “Save to vault” whenever.", lang)
        }
        let head = L("按每月 \(BankMoney.whole(auto, c))，\(months) 个月到。",
                     "At \(BankMoney.whole(auto, c)) a month, \(plural(months, "month")).", lang)
        if let other {
            return head + L("想快点就多存一点，或者先把\(other)存完再开。",
                            " Save more to get there sooner, or finish \(other) first.", lang)
        }
        return head + L("想快点就多存一点。", " Save more to get there sooner.", lang)
    }

    // MARK: 掌柜一句（42）

    /// 42 屏掌柜那句电力建议要的数（`PowerEngine.suggestionBreakdown` + 现在的电力）。
    struct SuggestionFacts: Equatable {
        var currency: String
        var amount: Double
        var income: Double
        var fixedBills: Double
        var autoSave: Double
        /// 算式第一项是不是工资（E2 `Suggestion.pay > 0` → 印「工资」+ 工资数；没有工资行 → 印「进账」+ 全部进账）。
        var incomeIsAllSalary: Bool
        /// 本期设了的电力（没设 = nil）。
        var plan: Double?
    }

    /// 「工资到了。这个月电力建议 £1,540：工资 3,200 − 固定账单 1,278 − 存 300 − 留点余地。你设了 £1,200。」
    /// 返回整句 + 要加粗的那段（建议的电力）。
    static func suggestionLine(_ s: SuggestionFacts, lang: String = AppLanguage.current) -> (text: String, bold: [String]) {
        let c = s.currency
        let amount = BankMoney.whole(s.amount, c)
        let incomeWord = s.incomeIsAllSalary ? L("工资", "salary", lang) : L("进账", "income", lang)
        var text = L("工资到了。这个月电力建议 \(amount)：\(incomeWord) \(BankMoney.plain(s.income)) − 固定账单 \(BankMoney.plain(s.fixedBills)) − 存 \(BankMoney.plain(s.autoSave)) − 留点余地。",
                     "Payday. Suggested power for this month: \(amount) = \(incomeWord) \(BankMoney.plain(s.income)) − fixed bills \(BankMoney.plain(s.fixedBills)) − savings \(BankMoney.plain(s.autoSave)) − a little slack.",
                     lang)
        if let plan = s.plan {
            let set = BankMoney.whole(plan, c)
            if BankMoney.plain(plan) == BankMoney.plain(s.amount) {
                text += L("你设了 \(set)，正好。", " You set \(set), spot on.", lang)
            } else {
                text += L("你设了 \(set)。", " You set \(set).", lang)
            }
        } else {
            text += L("不设也一样记。", " Logging works the same without it.", lang)
        }
        return (text, [amount])
    }

    // MARK: 进账小票行（42）

    /// 42 屏「本月进账」一行：名字 / 小字 / 标签。
    /// · 写了备注：「转账 · 妈妈」/「「生日快乐」」；
    /// · 没写：「工资」/「公司 · 每月 20 号 · 到了掌柜提了句电力建议」（固定进账自动打的带「每月 N 号」，工资且掌柜有建议的带最后一段）；
    /// · 固定进账自动打的（source "bill"）标「自动」。
    static func incomeRow(source: IncomeSource?, merchant: String, note: String?, auto: Bool, day: Int?,
                          suggested: Bool, lang: String = AppLanguage.current) -> (n: String, s: String, tag: String?) {
        let label = source?.displayName(lang: lang) ?? L("进账", "Income", lang)
        let tag = auto ? L("自动", "AUTO", lang) : nil
        if let note = note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            return ("\(label) · \(merchant)", zh(lang) ? "「\(note)」" : "“\(note)”", tag)
        }
        var s = merchant
        if auto, let day {
            s += L(" · 每月 \(day) 号", " · monthly on the \(BankDates.ordinal(day))", lang)
        }
        if suggested, source == .salary {
            s += L(" · 到了掌柜提了句电力建议", " · the Keeper suggested a power figure", lang)
        }
        return (label, s, tag)
    }

    /// 进账小票头：「INCOME · 11 月」（STReceipt 自己转大写 ⇒ 英文 "INCOME · NOV"）。
    static func incomeHead(periodKey: String, lang: String = AppLanguage.current) -> String {
        "INCOME · " + PeriodEngine.label(periodKey, lang: lang)
    }

    /// 进账小票号：「No.I-0007」（全部进账按日子排，本期最新那张是第几张；UI 现算、不入库）。
    static func incomeNumber(_ n: Int) -> String { String(format: "No.I-%04d", max(0, n)) }

    // MARK: 存取小票行（43）

    /// 43 屏「本月存取」一行：「存 · 日本机票」〔自动〕「发工资后 · 每月 £300」/「取 · 应急」「「修车」· 取出来就回到街上花」。
    static func vaultRow(goalName: String, amount: Double, note: String?, autoSave: Bool, autoSaveAmount: Double?,
                         currency c: String, lang: String = AppLanguage.current) -> (n: String, s: String?, tag: String?) {
        let withdraw = amount < 0
        let n = withdraw ? L("取 · \(goalName)", "Take out · \(goalName)", lang) : L("存 · \(goalName)", "Save · \(goalName)", lang)
        let tag = autoSave ? L("自动", "AUTO", lang) : nil
        if autoSave {
            let per = BankMoney.whole(autoSaveAmount ?? abs(amount), c)
            return (n, L("发工资后 · 每月 \(per)", "after payday · \(per) monthly", lang), tag)
        }
        let back = L("取出来就回到街上花", "taken out, back on the street to spend", lang)
        if let note = note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            let quoted = zh(lang) ? "「\(note)」" : "“\(note)”"
            return (n, withdraw ? quoted + L("· ", " · ", lang) + back : quoted, tag)
        }
        return (n, withdraw ? back : nil, tag)
    }

    // MARK: 进账来源（45）

    /// 45 屏来源一排（顺序照稿：工资 / 转账 / 利息 / 卖东西 / 其他）。英文照词典：Salary / Transfer / Interest / Sold something / Other。
    static func sourceTitle(_ s: IncomeSource, lang: String = AppLanguage.current) -> String {
        switch s {
        case .salary: return L("工资", "Salary", lang)
        case .transfer: return L("转账", "Transfer", lang)
        case .interest: return L("利息", "Interest", lang)
        case .sale: return L("卖东西", "Sold something", lang)
        case .otherIncome: return L("其他", "Other", lang)
        }
    }
}
