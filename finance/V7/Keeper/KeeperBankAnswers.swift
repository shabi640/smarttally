//
//  KeeperBankAnswers.swift
//  finance · v7 掌柜（R2 修轮：问账接钱庄读口；K1 收尾：按时段末答、读口换成 E3 的正式方法）
//
//  `KeeperBankRules` 认出来的钱庄问话 → 15 屏的答案卡（`KeeperOutcome.answer`：k + 大数 + 一句 + 几行小票 + 追问贴纸）。
//  数全部从 E3 的钱庄读口来，与钱庄那几屏（20 / 42 / 43）同一份口径：
//  · 欠条：`IOUEngine.owedToMe` / `iOwe` / `summary` / `receivedThisMonth`（20 屏三张单子与黑块）；点名问人、问一段时间收回 / 还出、
//    按时段末答读同一份账的 `IOUEngine.allRows(asOf:)` / `repayments(moneyIn:in:)`；
//  · 报销：`IOUEngine.owedToMe` 里 `kind == .claim` 的那几张（= 20 屏「公司〔报销〕」，⛔ 不另算一份）；按时段末 = `allRows(asOf:)` 里的报销；
//  · 金库：`VaultEngine.total` / `goals` / `progress` / `monthlyPace` / `catchUp` / `monthFlow` / `rows` / `flow(currency:in:)`（43 屏）；
//  · 进账：`IncomeEngine.monthIncome` / `previousMonthIncome` / `rows` / `total` / `fixedIncome`（42 屏）。
//  按时段问（K1）：欠条点名 / 合计、报销 = 那个时段**末**的状态（到那天为止的借出 − 还款、垫付了还没到账的）；
//  金库 / 进账 / 收回还出 = 那个时段里的流水。时段还没过完（本期、今年…）= 照现在答。
//  ⛔ 不碰 `LedgerQueryEngine`（它按 `countsTowardSpending` 过滤，往来族全是 false）；⛔ 不跨币种求和（主币种做大数，
//  别的币种另起一句）；⛔ 不写库。文案全在 `KeeperBankCopy`。
//

import Foundation
import SwiftData

enum KeeperBankAnswers {

    /// 答一句要的环境（掌柜那一句话的「现在 / 语言 / 主币种」；单测钉 MockupFixture.now）。
    struct Env {
        let context: ModelContext
        let now: Date
        let lang: String
        let home: String
        let billingDay: Int

        init(context: ModelContext, now: Date, lang: String, home: String, billingDay: Int = StreetSettings.billingDay) {
            self.context = context
            self.now = now
            self.lang = lang
            self.home = IOUEngine.code(home)
            self.billingDay = billingDay
        }
    }

    /// 按时段末答（K1）：那一段的结束（不含）、最后一天、标题上的时段名、问的是哪一段（换「这个月呢」贴纸用）。
    struct AsOf {
        let cutoff: Date
        let period: KeeperBankPeriod
        let label: String
        /// 那一段的最后一天（句首「到 10.31，」）。
        var lastDay: Date { cutoff.addingTimeInterval(-1) }
    }

    /// 判据要的库里的名字：欠条上的人（含结清了的）、等打款的报销是哪几家、金库目标。
    static func lexicon(context: ModelContext) -> KeeperBankLexicon {
        var seen = Set<String>()
        var claimMerchants: [String] = []
        for row in IOUEngine.owedToMe(context: context) where row.kind == .claim {
            let m = row.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !m.isEmpty, seen.insert(BankKit.personKey(m)).inserted else { continue }
            claimMerchants.append(m)
        }
        return KeeperBankLexicon(people: IOUEngine.people(context: context),
                                 claimMerchants: claimMerchants,
                                 goals: VaultEngine.goals(context: context).map(\.name))
    }

    /// 一句钱庄问话 → 掌柜的回法。点名的月份先落回相对时段（`resolved`），下面各答法只看到一种写法。
    static func reply(_ ask: KeeperBankAsk, _ env: Env) -> KeeperOutcome {
        switch ask {
        case .iouPerson(let name, let side, let period):
            return person(name, asked: side, asOf: asOf(period, env), env)
        case .iouUnknown(let name):
            return .say(KeeperCopy.noIOU(name, env.lang))
        case .iouTotals(let side, let period):
            return totals(side, asOf: asOf(period, env), env)
        case .iouFlow(let moneyIn, let period):
            return flow(moneyIn: moneyIn, period: resolved(period, env), env)
        case .claims(let merchant, let period):
            return claims(merchant: merchant, asOf: asOf(period, env), env)
        case .vault(let goal, let period, let left):
            return vault(goal: goal, period: period.map { resolved($0, env) }, wantsLeft: left, env)
        case .income(let source, let period):
            return income(source: source, period: resolved(period, env), env)
        case .nextPayday:
            return nextPayday(env)
        case .overview:
            return overview(env)
        }
    }

    // MARK: - 时段

    /// 点名的月份落回相对时段（K1）：结账日 1 号时「11 月」= 本期、「10 月」= 上期、「9 月」= 上上期 —— 区间、标题、
    /// 本期才说的「上月 £… · 下次工资」都同那一档；别的月份（或结账日不是 1 号）照自然月。
    static func resolved(_ period: KeeperBankPeriod, _ env: Env) -> KeeperBankPeriod {
        guard case .month(let m, let lastYear) = period, env.billingDay <= 1 else { return period }
        let cal = StreetClock.calendar
        let target = yearMonth(m, lastYear: lastYear, env)
        let back = (cal.component(.year, from: env.now) * 12 + cal.component(.month, from: env.now))
            - (target.year * 12 + target.month)
        switch back {
        case 0: return .thisPeriod
        case 1: return .lastPeriod
        case 2: return .relative(.monthBeforeLast)
        default: return period
        }
    }

    /// 点名的月份是哪一年：说了「去年」= 去年那个月；否则离现在最近、不在将来的那个（11 月问「12 月」= 去年 12 月）。
    static func yearMonth(_ month: Int, lastYear: Bool, _ env: Env) -> (year: Int, month: Int) {
        let cal = StreetClock.calendar
        let year = cal.component(.year, from: env.now)
        if lastYear { return (year - 1, month) }
        return (month <= cal.component(.month, from: env.now) ? year : year - 1, month)
    }

    /// 一个时段的区间：本期 / 上期用 E3 的账期（`BankKit.periodRange`，与 20 / 42 / 43 屏同口径），点名的月份 = 那个自然月，
    /// 别的时段走 1.0 `LedgerPeriodResolver`。
    static func range(_ period: KeeperBankPeriod, _ env: Env) -> Range<Date> {
        switch period {
        case .relative(.thisPeriod):
            return BankKit.periodRange(containing: env.now, billingDay: env.billingDay)
        case .relative(.lastPeriod):
            let this = BankKit.periodRange(containing: env.now, billingDay: env.billingDay)
            return BankKit.periodRange(containing: this.lowerBound.addingTimeInterval(-1), billingDay: env.billingDay)
        case .relative(let other):
            guard let r = LedgerPeriodResolver.range(other, now: env.now, calendar: StreetClock.calendar,
                                                     startDay: env.billingDay) else {
                return Date.distantPast..<Date.distantFuture
            }
            return r.start..<r.end
        case .month(let m, let lastYear):
            let cal = StreetClock.calendar
            let target = yearMonth(m, lastYear: lastYear, env)
            guard let start = cal.date(from: DateComponents(year: target.year, month: target.month, day: 1)),
                  let end = cal.date(byAdding: .month, value: 1, to: start) else {
                return Date.distantPast..<Date.distantFuture
            }
            return start..<end
        }
    }

    static func periodLabel(_ period: KeeperBankPeriod, _ env: Env) -> String {
        switch period {
        case .relative(let p):
            return KeeperCopy.periodLabel(p, now: env.now, billingDay: env.billingDay, env.lang)
        case .month(let m, let lastYear):
            let target = yearMonth(m, lastYear: lastYear, env)
            let sameYear = target.year == StreetClock.calendar.component(.year, from: env.now)
            if KeeperBankCopy.zh(env.lang) { return sameYear ? "\(m) 月" : "\(target.year) 年 \(m) 月" }
            let abbr = KeeperCopy.monthAbbr(m).uppercased()
            return sameYear ? abbr : "\(abbr) \(target.year)"
        }
    }

    /// 时段那张追问贴纸：问的是本期就给「上个月呢」，否则「这个月呢」（同 `KeeperEngine.answer`）。
    static func periodChip(_ period: KeeperBankPeriod, _ lang: String) -> String {
        period == .thisPeriod || period == .relative(.thisCalendarMonth)
            ? KeeperCopy.chipLastPeriod(lang) : KeeperCopy.chipThisPeriod(lang)
    }

    /// 按时段末答的那一刻（欠条 / 报销，K1）：没说时段、或时段还没过完（结束在现在之后：本期、今年、近三个月…）= nil，照现在答；
    /// 过完了 = 那一段的结束（不含），即「到那一段最后一天为止」。
    static func asOf(_ period: KeeperBankPeriod?, _ env: Env) -> AsOf? {
        guard let period else { return nil }
        let p = resolved(period, env)
        let end = range(p, env).upperBound
        guard end <= env.now else { return nil }
        return AsOf(cutoff: end, period: p, label: periodLabel(p, env))
    }

    // MARK: - 欠条 · 点名

    /// `asOf` 非 nil = 那个时段末的状态（K1）：只看那一刻之前的欠条与还款，那以后才结清的算还挂着。
    static func person(_ name: String, asked: KeeperBankAsk.Side?, asOf when: AsOf? = nil, _ env: Env) -> KeeperOutcome {
        let lang = env.lang
        let key = BankKit.personKey(name)
        func theirs(_ rows: [IOURow]) -> [IOURow] {
            rows.filter { $0.kind != .claim && BankKit.personKey($0.merchant) == key }
        }
        let everything = theirs(IOUEngine.allRows(context: env.context))
        guard let display = everything.first?.merchant else { return .say(KeeperCopy.noIOU(name, lang)) }
        let all = when.map { theirs(IOUEngine.allRows(asOf: $0.cutoff, context: env.context)) } ?? everything
        if let when, all.isEmpty {
            // 账上有这个人，可那时候还没有跟他的欠条（第一张在那以后才记）。
            return .answer(KeeperAnswer(k: KeeperBankCopy.personTitle(display, period: when.label, lang),
                                        big: KeeperMoney.exact(0, env.home),
                                        text: KeeperBankCopy.notYetText(name: display, asOf: when.lastDay,
                                                                        first: everything.map(\.date).min(), lang),
                                        receiptIDs: [],
                                        chips: [periodChip(when.period, lang), KeeperBankCopy.chipWhoOwesMe(lang)]))
        }
        let open = all.filter { $0.settledAt == nil && $0.amount > 0 }
        guard !open.isEmpty else { return settled(display, all, asOf: when, env) }

        let owed = open.filter { $0.direction == .owedToMe }
        let owe = open.filter { $0.direction == .iOwe }
        var side: IOURow.Direction
        switch asked {
        case .owedToMe?: side = .owedToMe
        case .iOwe?:     side = .iOwe
        case nil:        side = owed.isEmpty ? .iOwe : .owedToMe
        }
        // 问的那一边没有、另一边有（「小王欠我多少」而其实是我欠小王）：照实答另一边，句首说一句「小王不欠你的」。
        var notThatWay = false
        if (side == .owedToMe ? owed : owe).isEmpty {
            side = side == .owedToMe ? .iOwe : .owedToMe
            notThatWay = true
        }
        let split = mainCurrency(side == .owedToMe ? owed : owe, env)
        let code = split.code, rows = split.main
        let total = BankKit.sum(rows.map(\.amount), code)
        let other = (side == .owedToMe ? owe : owed).filter { $0.currency == code }
        let text = KeeperBankCopy.personText(name: display, side: side, kinds: rows.map(\.kind),
                                             oldest: rows.map(\.date).min() ?? env.now,
                                             original: BankKit.sum(rows.map(\.original), code),
                                             repaid: BankKit.sum(rows.map(\.repaid), code),
                                             otherSide: other.isEmpty ? nil : BankKit.sum(other.map(\.amount), code),
                                             notThatWay: notThatWay, code: code, asOf: when?.lastDay, lang)
            + KeeperBankCopy.othersClause(split.others, code: code, lang)
        var chips: [String] = []
        if let when {
            // 那时候的账：⛔ 不给「阿明还了我 24」这种动作贴纸（还的是现在的账），给一张回到现在的「这个月呢」。
            chips.append(periodChip(when.period, lang))
        } else if code == env.home, total > 0 {
            chips.append(side == .owedToMe ? KeeperBankCopy.chipGotBack(display, amount: total, code: code, lang)
                                           : KeeperBankCopy.chipRepay(display, amount: total, code: code, lang))
        }
        chips.append(side == .owedToMe ? KeeperBankCopy.chipWhoOwesMe(lang) : KeeperBankCopy.chipWhoDoIOwe(lang))
        // 卡（R5A · 187）：跟这个人别的币种的欠条排在主币种后面，大数下面单起一行「另有 ¥5,000 · 1 张 · 不和英镑相加」。
        let foreign = (side == .owedToMe ? owed : owe).filter { $0.currency != code }
        return .answer(KeeperAnswer(k: KeeperBankCopy.personTitle(display, period: when?.label, lang),
                                    big: KeeperMoney.exact(total, code),
                                    text: text, receiptIDs: receiptIDs(main: rows, others: foreign, repayments: true), chips: chips,
                                    others: iouOthers(foreign, main: code)))
    }

    /// 账上有这个人、欠条都结清了（「Sam 还欠我多少」）：大数 £0.00，说哪天还清的，下面列那几张（欠条 + 还款）。
    static func settled(_ display: String, _ all: [IOURow], asOf when: AsOf? = nil, _ env: Env) -> KeeperOutcome {
        let settledOn = all.compactMap(\.settledAt).max() ?? all.flatMap(\.repayments).map(\.date).max()
        var chips = [KeeperBankCopy.chipWhoOwesMe(env.lang)]
        if let when { chips.insert(periodChip(when.period, env.lang), at: 0) }
        return .answer(KeeperAnswer(k: KeeperBankCopy.personTitle(display, period: when?.label, env.lang),
                                    big: KeeperMoney.exact(0, env.home),
                                    text: KeeperBankCopy.settledText(name: display, settledOn: settledOn,
                                                                     asOf: when?.lastDay, env.lang),
                                    receiptIDs: receiptIDs(all, repayments: true), chips: chips))
    }

    // MARK: - 欠条 · 合计

    /// 欠条合计要的几样：现在 = 20 屏那一份（`owedToMe` / `iOwe` + 本期收回 / 还出）；按时段末（K1）= 那一刻的账
    /// （`allRows(asOf:)` 里还挂着的）+ 那一段里的收回 / 还出（`repayments(moneyIn:in:)`）。
    struct IOUBook {
        var owed: [IOURow]
        var owe: [IOURow]
        /// 收回 / 还出算哪一段。
        var flowRange: Range<Date>
    }

    static func book(asOf when: AsOf?, _ env: Env) -> IOUBook {
        guard let when else {
            return IOUBook(owed: IOUEngine.owedToMe(context: env.context), owe: IOUEngine.iOwe(context: env.context),
                           flowRange: BankKit.periodRange(containing: env.now, billingDay: env.billingDay))
        }
        let open = IOUEngine.allRows(asOf: when.cutoff, context: env.context).filter { $0.settledAt == nil && $0.amount > 0 }
        return IOUBook(owed: open.filter { $0.direction == .owedToMe }, owe: open.filter { $0.direction == .iOwe },
                       flowRange: range(when.period, env))
    }

    /// 那一段里收回来的 / 还出去的，这个币种的合计。
    static func flowTotal(moneyIn: Bool, _ book: IOUBook, code: String, _ env: Env) -> Double {
        let rows = IOUEngine.repayments(moneyIn: moneyIn, in: book.flowRange, context: env.context).filter { $0.currency == code }
        return BankKit.sum(rows.map(\.amount), code)
    }

    static func totals(_ side: KeeperBankAsk.Side?, asOf when: AsOf? = nil, _ env: Env) -> KeeperOutcome {
        let lang = env.lang
        let b = book(asOf: when, env)
        let owed = b.owed, owe = b.owe
        guard let side else {
            let code = env.home
            let o = owed.filter { $0.currency == code }, e = owe.filter { $0.currency == code }
            let owedTotal = BankKit.sum(o.map(\.amount), code)
            let text = KeeperBankCopy.bothText(owed: owedTotal, owedCount: o.count,
                                               owe: BankKit.sum(e.map(\.amount), code), oweCount: e.count,
                                               received: flowTotal(moneyIn: true, b, code: code, env),
                                               repaid: flowTotal(moneyIn: false, b, code: code, env),
                                               billingDay: env.billingDay, code: code, asOf: when?.lastDay, lang)
                + KeeperBankCopy.bothOthersClause(owed: otherTotals(owed, except: code), owe: otherTotals(owe, except: code),
                                                  code: code, lang)
            var chips = [KeeperBankCopy.chipWhoOwesMe(lang), KeeperBankCopy.chipWhoDoIOwe(lang)]
            if let when { chips.insert(periodChip(when.period, lang), at: 0) }
            return .answer(KeeperAnswer(k: KeeperBankCopy.totalsTitle(nil, period: when?.label, lang),
                                        big: KeeperMoney.exact(owedTotal, code),
                                        text: text, receiptIDs: receiptIDs(o + e, repayments: false), chips: chips))
        }
        let isOwed = side == .owedToMe
        let split = mainCurrency(isOwed ? owed : owe, env)
        let code = split.code, rows = split.main
        // 问的是「谁」：别的币种也点名（人名 + 那个币种的数），卡上的行也带上它们（W10 跟进）。
        let otherRows = (isOwed ? owed : owe).filter { $0.currency != code }
        let people = byPerson(rows, code: code, lang)
        let text = KeeperBankCopy.sideText(side: side, count: rows.count, people: people,
                                           flow: flowTotal(moneyIn: isOwed, b, code: code, env), billingDay: env.billingDay,
                                           code: code, asOf: when?.lastDay, lang)
            + KeeperBankCopy.othersByNameClause(otherNames(otherRows, lang), code: code, lang)
        var chips: [String] = []
        if let when { chips.append(periodChip(when.period, lang)) }
        if isOwed {
            chips.append(KeeperBankCopy.chipWhoDoIOwe(lang))
            if when == nil, rows.contains(where: { $0.kind == .claim }) { chips.append(KeeperBankCopy.chipClaims(lang)) }
        } else {
            if when == nil, people.count == 1, code == env.home, let only = people.first,
               !rows.contains(where: { $0.kind == .claim }) {
                chips.append(KeeperBankCopy.chipRepay(only.name, amount: only.total, code: code, lang))
            }
            chips.append(KeeperBankCopy.chipWhoOwesMe(lang))
        }
        // 卡（R5A · 187）：大数与张数只算主币种；别的币种在大数下面单起一行、行排在后面（`receiptIDs(main:others:)`）。
        return .answer(KeeperAnswer(k: KeeperBankCopy.totalsTitle(side, period: when?.label, lang),
                                    big: KeeperMoney.exact(BankKit.sum(rows.map(\.amount), code), code),
                                    text: text, receiptIDs: receiptIDs(main: rows, others: otherRows, repayments: !isOwed), chips: chips,
                                    others: iouOthers(otherRows, main: code)))
    }

    /// 一段时间里收回来 / 还出去的（「这个月收回多少」「这个月还了多少」「10 月收回多少」）。
    static func flow(moneyIn: Bool, period: KeeperBankPeriod, _ env: Env) -> KeeperOutcome {
        let rows = IOUEngine.repayments(moneyIn: moneyIn, in: range(period, env), context: env.context)
        let split = mainCurrency(rows, env)
        let code = split.code
        let items = split.main.map { (who: KeeperBankCopy.who($0, env.lang), amount: $0.amount, date: $0.date) }
        let text = KeeperBankCopy.flowText(moneyIn: moneyIn, items: items, code: code, env.lang)
            + KeeperBankCopy.othersClause(split.others, code: code, env.lang)
        // 卡（R5A · 187 / 188）：别的币种的那几笔排在主币种后面（按币种码），大数下面单起一行「另有 ¥5,000 · 1 笔 · 不和英镑相加」。
        let foreign = rows.filter { $0.currency != code }
        let groups = Dictionary(grouping: foreign, by: \.currency)
        let ids = split.main.map(\.id) + groups.keys.sorted().flatMap { (groups[$0] ?? []).map(\.id) }
        return .answer(KeeperAnswer(k: KeeperBankCopy.flowTitle(moneyIn: moneyIn, period: periodLabel(period, env), env.lang),
                                    big: KeeperMoney.exact(BankKit.sum(split.main.map(\.amount), code), code),
                                    text: text, receiptIDs: Array(ids.prefix(20)),
                                    chips: [periodChip(period, env.lang)],
                                    others: iouOthers(foreign, main: code, unit: .payments)))
    }

    // MARK: - 报销

    /// 等打款的报销。`asOf` 非 nil（K1「上个月还有多少没报」）= 那个时段末垫付了、那时候还没到账的；到账一句说那一段里到账的。
    static func claims(merchant: String?, asOf when: AsOf? = nil, _ env: Env) -> KeeperOutcome {
        var rows: [IOURow]
        let receivedRange: Range<Date>
        if let when {
            rows = IOUEngine.allRows(asOf: when.cutoff, context: env.context)
                .filter { $0.kind == .claim && $0.settledAt == nil && $0.amount > 0 }
            receivedRange = range(when.period, env)
        } else {
            rows = IOUEngine.owedToMe(context: env.context).filter { $0.kind == .claim }
            receivedRange = BankKit.periodRange(containing: env.now, billingDay: env.billingDay)
        }
        if let merchant { rows = rows.filter { BankKit.personKey($0.merchant) == BankKit.personKey(merchant) } }
        let split = mainCurrency(rows, env)
        let code = split.code
        let received = IOUEngine.repayments(moneyIn: true, in: receivedRange, context: env.context)
            .filter { $0.kind == .claim && $0.currency == code }
        // 问的是「哪几张」：别的币种的报销也点出是哪一家（垫付那家 + 那个币种的数），卡上的行也带上（W10 跟进）。
        let otherRows = rows.filter { $0.currency != code }
        let text = KeeperBankCopy.claimsText(items: split.main.map { (merchant: $0.merchant, amount: $0.amount, date: $0.date) },
                                             received: BankKit.sum(received.map(\.amount), code),
                                             billingDay: env.billingDay, code: code, asOf: when?.lastDay, env.lang)
            + KeeperBankCopy.othersByNameClause(otherNames(otherRows, env.lang, name: \.merchant), code: code,
                                                claims: true, env.lang)
        var chips = [KeeperBankCopy.chipWhoOwesMe(env.lang)]
        if let when { chips.insert(periodChip(when.period, env.lang), at: 0) }
        return .answer(KeeperAnswer(k: KeeperBankCopy.claimsTitle(period: when?.label, env.lang),
                                    big: KeeperMoney.exact(BankKit.sum(split.main.map(\.amount), code), code),
                                    text: text, receiptIDs: receiptIDs(main: split.main, others: otherRows, repayments: false), chips: chips,
                                    others: iouOthers(otherRows, main: code, unit: .claimSlips)))
    }

    // MARK: - 金库

    static func vault(goal: String?, period: KeeperBankPeriod?, wantsLeft: Bool, _ env: Env) -> KeeperOutcome {
        if let goal, let g = VaultEngine.goals(context: env.context)
            .first(where: { BankKit.personKey($0.name) == BankKit.personKey(goal) }) {
            return goalAnswer(g, wantsLeft: wantsLeft, env)
        }
        if let period { return vaultFlow(period, env) }
        return vaultBalance(env)
    }

    /// 43 屏黑块 + 目标卡：一共存了多少、几个目标各差多少、本期存取。
    static func vaultBalance(_ env: Env) -> KeeperOutcome {
        let code = env.home, lang = env.lang
        let total = VaultEngine.total(currency: code, context: env.context)
        let goals = VaultEngine.goals(context: env.context).filter { IOUEngine.code($0.currencyCode) == code }
        let lines = goals.map { g -> KeeperBankCopy.GoalLine in
            let p = VaultEngine.progress(g, context: env.context, now: env.now)
            return KeeperBankCopy.GoalLine(name: g.name, have: p.have, target: g.target, left: p.left,
                                           done: g.completedAt != nil || BankKit.minor(p.left, code) == 0)
        }
        let flow = VaultEngine.monthFlow(currency: code, context: env.context, now: env.now, billingDay: env.billingDay)
        let otherRows = VaultEngine.allDeposits(context: env.context).filter { IOUEngine.code($0.currencyCode) != code }
        let otherGroups = Dictionary(grouping: otherRows, by: { (row: Transaction) -> String in IOUEngine.code(row.currencyCode) })
        var others: [(code: String, total: Double)] = []
        for key in otherGroups.keys.sorted() {
            let sum = BankKit.sum((otherGroups[key] ?? []).map(\.amount), key)
            if BankKit.minor(sum, key) != 0 { others.append((code: key, total: sum)) }
        }
        let text = KeeperBankCopy.vaultText(total: total, goals: lines, saved: flow.saved, withdrawn: flow.withdrawn,
                                            billingDay: env.billingDay, code: code, lang)
            + KeeperBankCopy.othersClause(others, code: code, lang)
        var chips: [String] = []
        if let next = lines.first(where: { !$0.done }) { chips.append(KeeperBankCopy.chipGoalLeft(next.name, lang)) }
        chips.append(KeeperCopy.chipLastPeriod(lang))
        let ids = VaultEngine.rows(currency: code, context: env.context, now: env.now, billingDay: env.billingDay)
            .prefix(20).map(\.id)
        return .answer(KeeperAnswer(k: KeeperBankCopy.vaultTitle(lang), big: KeeperMoney.exact(total, code),
                                    text: text, receiptIDs: Array(ids), chips: chips))
    }

    /// 一个目标（43 屏目标卡）：存了多少 / 还差多少（问「还差」大数就是还差的）、按现在的速度几个月到、赶不上再存多少。
    static func goalAnswer(_ g: VaultGoal, wantsLeft: Bool, _ env: Env) -> KeeperOutcome {
        let code = IOUEngine.code(g.currencyCode)
        let p = VaultEngine.progress(g, context: env.context, now: env.now)
        let done = g.completedAt != nil || BankKit.minor(p.left, code) == 0
        let text = KeeperBankCopy.goalText(name: g.name, have: p.have, target: g.target, left: p.left, done: done,
                                           pace: VaultEngine.monthlyPace(g, context: env.context, now: env.now),
                                           months: p.monthsToGo,
                                           catchUp: VaultEngine.catchUp(g, context: env.context, now: env.now),
                                           deadline: g.deadline, code: code, env.lang)
        let ids = VaultEngine.deposits(goalID: g.id, context: env.context).sorted { $0.date > $1.date }.prefix(20).map(\.id)
        return .answer(KeeperAnswer(k: KeeperBankCopy.goalTitle(g.name, env.lang),
                                    big: KeeperMoney.exact(wantsLeft && !done ? p.left : p.have, code),
                                    text: text, receiptIDs: Array(ids), chips: [KeeperBankCopy.chipVault(env.lang)]))
    }

    /// 一段时间的存取（「这个月存了多少」「上个月呢」「10 月金库存了多少」）：大数 = 存进去的。
    static func vaultFlow(_ period: KeeperBankPeriod, _ env: Env) -> KeeperOutcome {
        let code = env.home
        let f = VaultEngine.flow(currency: code, in: range(period, env), context: env.context)
        let total = VaultEngine.total(currency: code, context: env.context)
        return .answer(KeeperAnswer(k: KeeperBankCopy.vaultFlowTitle(periodLabel(period, env)),
                                    big: KeeperMoney.exact(f.saved, code),
                                    text: KeeperBankCopy.vaultFlowText(count: f.rows.count, saved: f.saved, withdrawn: f.withdrawn,
                                                                       total: total, code: code, env.lang),
                                    receiptIDs: Array(f.rows.prefix(20).map(\.id)),
                                    chips: [periodChip(period, env.lang)]))
    }

    // MARK: - 进账

    static func income(source: IncomeSource?, period: KeeperBankPeriod, _ env: Env) -> KeeperOutcome {
        let code = env.home, lang = env.lang
        var rows = IncomeEngine.rows(currency: code, in: range(period, env), context: env.context)   // 新 → 旧
        if let source { rows = rows.filter { $0.category == source.rawValue } }
        // 不分来源的本期 / 上期就是 42 屏那两个数（引擎现成的）；别的组合按同一条算法（`IncomeEngine.total`）。
        let total: Double
        if source == nil, period == .thisPeriod {
            total = IncomeEngine.monthIncome(currency: code, context: env.context, now: env.now, billingDay: env.billingDay)
        } else if source == nil, period == .lastPeriod {
            total = IncomeEngine.previousMonthIncome(currency: code, context: env.context, now: env.now, billingDay: env.billingDay)
        } else {
            total = IncomeEngine.total(rows, currency: code)
        }
        // 按来源并起来，多的在前（42 屏「工资 1 · 转账 1 · 利息 1」那一排的顺序）。
        var order: [String] = []
        var groups: [String: [Transaction]] = [:]
        for row in rows {
            if groups[row.category] == nil { order.append(row.category) }
            groups[row.category, default: []].append(row)
        }
        var ranked: [Ranked] = []
        for (i, key) in order.enumerated() {
            let name = IncomeSource(rawValue: key)?.displayName(lang: lang) ?? key
            ranked.append(Ranked(index: i, name: name, total: IncomeEngine.total(groups[key] ?? [], currency: code)))
        }
        let bySource = Ranked.sorted(ranked, code: code).map { (name: $0.name, total: $0.total) }
        // 本期才比上期、才说下次工资（42 屏「上月 £3,204」「下一张 12.20」）。
        var previous: Double?
        var nextPayday: Date?
        if period == .thisPeriod {
            var prevRows = IncomeEngine.rows(currency: code, in: range(.lastPeriod, env), context: env.context)
            if let source { prevRows = prevRows.filter { $0.category == source.rawValue } }
            if !prevRows.isEmpty {
                previous = source == nil
                    ? IncomeEngine.previousMonthIncome(currency: code, context: env.context, now: env.now, billingDay: env.billingDay)
                    : IncomeEngine.total(prevRows, currency: code)
            }
            if source == nil || source == .salary {
                nextPayday = IncomeEngine.fixedIncome(context: env.context)
                    .first { $0.isActive && $0.categoryName == IncomeSource.salary.rawValue }?.nextDueDate
            }
        }
        let text = KeeperBankCopy.incomeText(source: source, count: rows.count, bySource: bySource,
                                             items: rows.map { (date: $0.date, merchant: $0.merchant, amount: -$0.amount) },
                                             previous: previous, nextPayday: nextPayday,
                                             billingDay: env.billingDay, code: code, lang)
        return .answer(KeeperAnswer(k: KeeperBankCopy.incomeTitle(source, period: periodLabel(period, env), lang),
                                    big: KeeperMoney.exact(total, code), text: text,
                                    receiptIDs: Array(rows.prefix(20).map(\.id)),
                                    chips: [periodChip(period, lang), KeeperBankCopy.chipVault(lang)]))
    }

    /// 下次工资：在跑的工资模板（没有工资就看别的固定进账，同 `IncomeEngine.nextPayday`）。大数 = 那张模板的金额。
    static func nextPayday(_ env: Env) -> KeeperOutcome {
        let fixed = IncomeEngine.fixedIncome(context: env.context).filter(\.isActive)
        guard let tpl = fixed.first(where: { $0.categoryName == IncomeSource.salary.rawValue }) ?? fixed.first else {
            return .say(KeeperBankCopy.noPayday(env.lang))
        }
        let code = IOUEngine.code(tpl.currency)
        let day = tpl.anchorDay > 0 ? tpl.anchorDay : StreetClock.calendar.component(.day, from: tpl.nextDueDate)
        let last = IncomeEngine.rows(currency: code, in: Date.distantPast..<KeeperFacts.endOfToday(env.now), context: env.context)
            .first { $0.category == tpl.categoryName }
        let text = KeeperBankCopy.paydayText(next: tpl.nextDueDate, merchant: tpl.merchant, day: day, askFirst: tpl.askFirst,
                                             last: last?.date, env.lang)
        return .answer(KeeperAnswer(k: KeeperBankCopy.paydayTitle(env.lang), big: KeeperMoney.exact(abs(tpl.amount), code),
                                    text: text, receiptIDs: last.map { [$0.id] } ?? [],
                                    chips: [KeeperBankCopy.chipIncome(env.lang)]))
    }

    // MARK: - 钱庄一句话

    static func overview(_ env: Env) -> KeeperOutcome {
        let code = env.home, lang = env.lang
        let s = IOUEngine.summary(currency: code, context: env.context, now: env.now, billingDay: env.billingDay)
        let text = KeeperBankCopy.overviewText(vault: VaultEngine.total(currency: code, context: env.context),
                                               income: IncomeEngine.monthIncome(currency: code, context: env.context,
                                                                                now: env.now, billingDay: env.billingDay),
                                               owed: s.owedToMe, owe: s.iOwe, billingDay: env.billingDay, code: code, lang)
        return .answer(KeeperAnswer(k: KeeperBankCopy.overviewTitle(lang), big: nil, text: text, receiptIDs: [],
                                    chips: [KeeperBankCopy.chipWhoOwesMe(lang), KeeperBankCopy.chipVault(lang),
                                            KeeperBankCopy.chipIncome(lang)]))
    }

    // MARK: - 小工具

    /// 排序用的一项（按金额多的在前、一样多按原来的先后）。⚠️ 写成具名类型、比较写成函数：
    /// 不标类型的元组闭包链会把类型检查器拖到超时（CLAUDE.md「unable to type-check」那一条）。
    struct Ranked {
        let index: Int
        let name: String
        let total: Double

        static func sorted(_ items: [Ranked], code: String) -> [Ranked] {
            items.sorted { (a: Ranked, b: Ranked) -> Bool in
                let ma = BankKit.minor(a.total, code), mb = BankKit.minor(b.total, code)
                return ma != mb ? ma > mb : a.index < b.index
            }
        }
    }

    /// 主币种那一组做大数（主币种没有就取张数最多的那个币种），别的币种各自合计、另起一句（⛔ 不相加）。
    static func mainCurrency(_ rows: [IOURow], _ env: Env) -> (code: String, main: [IOURow], others: [(code: String, total: Double)]) {
        let groups = Dictionary(grouping: rows, by: \.currency)
        var code = env.home
        if groups[env.home] == nil {
            var best: (code: String, count: Int)?
            for key in groups.keys.sorted() {
                let count = groups[key]?.count ?? 0
                if best == nil || count > (best?.count ?? 0) { best = (key, count) }
            }
            code = best?.code ?? env.home
        }
        return (code, groups[code] ?? [], otherTotals(rows, except: code))
    }

    /// 除了 `code` 以外每个币种的合计（币种码升序；合计为 0 的不提）。
    static func otherTotals(_ rows: [IOURow], except code: String) -> [(code: String, total: Double)] {
        let groups = Dictionary(grouping: rows.filter { $0.currency != code }, by: \.currency)
        var out: [(code: String, total: Double)] = []
        for key in groups.keys.sorted() {
            let total = BankKit.sum((groups[key] ?? []).map(\.amount), key)
            if BankKit.minor(total, key) != 0 { out.append((code: key, total: total)) }
        }
        return out
    }

    /// 别的币种（`rows` 已经去掉了主币种）按币种分组、组里按人并起来（同 `byPerson`）：币种码升序，合计为 0 的人不提。
    /// `name` 默认是欠条上的「谁」（报销 = 公司 / Work）；等打款那一问传 `\.merchant`（垫付那家，同 `claimsText`）。
    static func otherNames(_ rows: [IOURow], _ lang: String, name: ((IOURow) -> String)? = nil)
    -> [(code: String, names: [(name: String, total: Double)])] {
        let groups = Dictionary(grouping: rows, by: \.currency)
        return groups.keys.sorted().map { key in
            let people = byPerson(groups[key] ?? [], code: key, lang, name: name)
                .filter { BankKit.minor($0.total, key) != 0 }
            return (code: key, names: people)
        }.filter { !$0.names.isEmpty }
    }

    /// 按人并起来（20 屏一张一行 → 掌柜一句里一人一项），多的在前、一样多按单子上的先后。报销的「谁」= 公司 / Work（`name` 可换）。
    static func byPerson(_ rows: [IOURow], code: String, _ lang: String,
                         name: ((IOURow) -> String)? = nil) -> [(name: String, total: Double)] {
        var order: [String] = []
        var names: [String: String] = [:]
        var amounts: [String: [Double]] = [:]
        for row in rows {
            let who = name?(row) ?? KeeperBankCopy.who(row, lang)
            let key = BankKit.personKey(who)
            if names[key] == nil { order.append(key); names[key] = who }
            amounts[key, default: []].append(row.amount)
        }
        var ranked: [Ranked] = []
        for (i, key) in order.enumerated() {
            ranked.append(Ranked(index: i, name: names[key] ?? key, total: BankKit.sum(amounts[key] ?? [], code)))
        }
        return Ranked.sorted(ranked, code: code).map { (name: $0.name, total: $0.total) }
    }

    /// 答案下面印的小票：欠条那几张（`repayments` = 连同挂在上面的还款），新 → 旧，最多 20 张（屏上印前三张）。
    static func receiptIDs(_ rows: [IOURow], repayments: Bool) -> [UUID] {
        var items: [(id: UUID, date: Date, order: Int)] = []
        var seen = Set<UUID>()
        for row in rows {
            if seen.insert(row.iouID).inserted { items.append((row.iouID, row.date, items.count)) }
            guard repayments else { continue }
            for p in row.repayments where seen.insert(p.id).inserted { items.append((p.id, p.date, items.count)) }
        }
        return items.sorted { $0.date != $1.date ? $0.date > $1.date : $0.order < $1.order }.prefix(20).map(\.id)
    }

    // MARK: - 别的币种（第五轮 R5A · 稿图 187，UI-SPEC §3.24「钱庄答案卡上别的币种的欠条」）

    /// 卡上的行分两截：主币种的欠条（照旧新 → 旧）在前，别的币种按币种码排在后面、每个币种里也是新 → 旧；合起来最多 20 张。
    /// 改之前（W10 跟进）是几个币种照日期混着排：11.21 的一张 €40 会插在 11.20 小李前面，金额那一列读起来像能加在一起。
    static func receiptIDs(main: [IOURow], others: [IOURow], repayments: Bool) -> [UUID] {
        var ids = receiptIDs(main, repayments: repayments)
        let groups = Dictionary(grouping: others, by: \.currency)
        for code in groups.keys.sorted() { ids += receiptIDs(groups[code] ?? [], repayments: repayments) }
        return Array(ids.prefix(20))
    }

    /// 卡上大数下面那行「另有 €40 · 1 张 · 不和英镑相加」与小标题「EUR · 欧元 · 另算 ｜ 1 张欠条 · €40」的数：
    /// 每个别的币种几张欠条（行数）、一共还挂着多少（欠条行的 `amount` 是还剩多少；还款行是那一笔）。合计为 0 的币种不提（同 `otherTotals`）。
    /// `unit`：欠条 = 张 / IOU；收回 / 还出 = 笔 / payment；等打款的报销 = 张 / claim。没有别的币种 = nil。
    static func iouOthers(_ rows: [IOURow], main: String, unit: KeeperAnswerUnit = .ious) -> KeeperAnswerOthers? {
        let groups = Dictionary(grouping: rows.filter { $0.currency != main }, by: \.currency)
        var items: [KeeperAnswerOthers.Item] = []
        for code in groups.keys.sorted() {
            let list = groups[code] ?? []
            let total = BankKit.sum(list.map(\.amount), code)
            guard BankKit.minor(total, code) != 0 else { continue }
            items.append(.init(code: code, total: total, count: list.count))
        }
        return items.isEmpty ? nil : KeeperAnswerOthers(main: main, items: items, unit: unit)
    }
}
