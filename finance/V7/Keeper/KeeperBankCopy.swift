//
//  KeeperBankCopy.swift
//  finance · v7 掌柜（R2 修轮：问账接钱庄读口）
//
//  掌柜答钱庄问话的每一句（模板拼接，用户决策 11：数字句全模板，模型只做解析）。数字全由 `KeeperBankAnswers` 从 E3 的读口算好传进来。
//  形状照 15 屏的答案块：k（「COFFEE · 11 月到今天」那一行）+ 大数 + 一句事实 + 几行小票 + 追问贴纸；
//  语气照 UI-SPEC §3.7：短句、事实、不说教，⛔ 没有百分比、⛔ 禁用词（超支 / 失败 / 又 / 才 / 省着点）。
//  叫法照 20 / 42 / 43 屏与 UI-SPEC §12.1：欠条 IOU、报销 Claim、金库 Vault、进账 Income、钱庄 Bank、公司 Work、AA = split。
//  金额：大数与欠条 / 进账逐笔用 `KeeperMoney.exact`（20 屏「OWED TO ME £286.00」、42 屏「TOTAL +£3,404.20」）；
//  金库目标那几个数用 `KeeperMoney.whole`（43 屏「£800 / £1,200 · 还差 £400」）。
//  每一句出门前过 `KeeperWords.tidy`（中文里夹拉丁名字时两边留的空格收一收），与引擎最后那道 `sanitize` 同一份收法。
//  按时段末答（K1：「上个月阿明欠我多少」「上个月还有多少没报」）：句首加「到 10.31，」/ "As of 31 Oct, "（那个时段的最后一天），
//  英文换过去时；标题后面接「· 10 月」/ "· OCT"；「本月收回 / 到账」换成「这段时间」/ "in that stretch"（k 上已经写了是哪一段）。
//  句子的开头（「阿明欠你 1 张欠条」「4 张欠条」「2 个目标」…）由 U6 `KeeperFormat.answerBold` 加粗，改这里的开头要一起改那边的式子。
//

import Foundation

enum KeeperBankCopy {

    static func zh(_ lang: String) -> Bool { lang.hasPrefix("zh") }

    // MARK: - 小工具

    /// 中文句子里贴着汉字的拉丁名字两边留一个空格（「你欠 Wang」「Sam 的欠条」）；中文名、英文句子原样。
    static func n(_ name: String, _ lang: String) -> String {
        guard zh(lang), let first = name.first, let last = name.last else { return name }
        func latin(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber) }
        return (latin(first) ? " " : "") + name + (latin(last) ? " " : "")
    }

    /// 日子：中文「11.02」（补零，同 20 屏的欠条行、U8 `BankDates.md`、U6 `KeeperFormat.monthDay`）= 设计层 `STDates.md`；
    /// 英文「2 Nov」（UI-SPEC §12.2，同 `KeeperCopy.shortDate` = `STDates.monthDay`）。
    /// ⚠️ E7 的 `KeeperCopy.shortDate` 中文不补零（「11.2」），这里不改它（别的句子在用）。
    static func day(_ date: Date, _ lang: String) -> String {
        zh(lang) ? STDates.md(date) : KeeperCopy.shortDate(date, lang)
    }

    /// "1 IOU" / "2 IOUs"、"1 entry" / "3 entries"。
    static func plural(_ count: Int, _ word: String) -> String {
        if count == 1 { return "1 \(word)" }
        if word.hasSuffix("y") { return "\(count) \(word.dropLast())ies" }
        return "\(count) \(word)s"
    }

    /// 「本月 / 本期」（结账日不是 1 号时说「期」，同 `KeeperCopy.answerText` 的「上月同期 / 上期同期」）。
    static func thisMonth(_ billingDay: Int, _ lang: String) -> String {
        billingDay <= 1 ? L("本月", "this month", lang) : L("本期", "this period", lang)
    }

    static func lastMonth(_ billingDay: Int, _ lang: String) -> String {
        billingDay <= 1 ? L("上月", "Last month", lang) : L("上期", "Last period", lang)
    }

    /// 别的币种另起一句，⛔ 不和主币种相加（契约 §6；与 `KeeperEngine.answer` 那一句同形）。
    /// 第五轮 R5A（UI-SPEC §3.24「钱庄答案卡上别的币种的欠条」第 5 条）：说主币种的名字「不和英镑相加」/ "kept apart from pounds"，
    /// 不说代号 GBP（`KeeperAnswerCurrencyCopy.keptApart`，卡上那行小字同一份）。
    static func othersClause(_ others: [(code: String, total: Double)], code: String, _ lang: String) -> String {
        guard !others.isEmpty else { return "" }
        let list = others.map { KeeperMoney.exact($0.total, $0.code) }.joined(separator: " · ")
        let apart = KeeperAnswerCurrencyCopy.keptApart(code, lang)
        return L("另有 \(list)，\(apart)。", " Plus \(list), \(apart).", lang)
    }

    /// 问「谁 / 哪几张」时别的币种按人点名（W10 跟进：对方评测 cat-0250 等，「另有 €40.00」点不出是谁）：
    /// 「另有 Lucas €40.00，不和英镑相加。」/ " Plus Lucas €40.00, kept apart from pounds."（R5A：说名字不说代号）；
    /// 每个币种一组（币种码升序），组里一人一项、多的在前，一组最多点 4 个（同 `sideText`），多的说「还有 N 位」/ "N more"
    /// （报销是「还有 N 张」/ "N more"）。⛔ 照旧不和主币种相加、不同币种之间也不相加。问「一共多少」的照旧用 `othersClause`。
    static func othersByNameClause(_ others: [(code: String, names: [(name: String, total: Double)])], code: String,
                                   claims: Bool = false, _ lang: String) -> String {
        let groups = others.filter { !$0.names.isEmpty }
        guard !groups.isEmpty else { return "" }
        let isZh = zh(lang)
        let parts = groups.map { g -> String in
            let shown = g.names.prefix(4).map { (isZh ? n($0.name, lang) : $0.name) + " " + KeeperMoney.exact($0.total, g.code) }
            let rest = g.names.count - 4
            let more = rest > 0 ? [isZh ? (claims ? "还有 \(rest) 张" : "还有 \(rest) 位") : "\(rest) more"] : []
            return (shown + more).joined(separator: " · ")
        }
        let list = parts.joined(separator: " · ")
        let apart = KeeperAnswerCurrencyCopy.keptApart(code, lang)
        if isZh { return KeeperWords.tidy("另有\(list)，\(apart)。") }
        return " Plus \(list), \(apart)."
    }

    /// 两边都要时别的币种：「另有别人欠你 ¥5,000、你欠别人 €20.00，不和英镑相加。」（两个方向各说各的，⛔ 不轧差；R5A：说名字不说代号）。
    static func bothOthersClause(owed: [(code: String, total: Double)], owe: [(code: String, total: Double)],
                                 code: String, _ lang: String) -> String {
        guard !owed.isEmpty || !owe.isEmpty else { return "" }
        let a = owed.map { KeeperMoney.exact($0.total, $0.code) }.joined(separator: " · ")
        let b = owe.map { KeeperMoney.exact($0.total, $0.code) }.joined(separator: " · ")
        let apart = KeeperAnswerCurrencyCopy.keptApart(code, lang)
        if zh(lang) {
            let parts = (a.isEmpty ? [] : ["别人欠你 \(a)"]) + (b.isEmpty ? [] : ["你欠别人 \(b)"])
            return "另有\(parts.joined(separator: "、"))，\(apart)。"
        }
        let parts = (a.isEmpty ? [] : ["owed to you \(a)"]) + (b.isEmpty ? [] : ["you owe \(b)"])
        return " Plus \(parts.joined(separator: ", ")), \(apart)."
    }

    /// 欠条的种类（20 屏的标：AA / 借出 / 借入 / 报销；英文照 §12.1 小写进句子）。
    static func kind(_ k: IOURow.Kind, _ lang: String) -> String {
        switch k {
        case .lent:     return L("借出", "lent", lang)
        case .borrowed: return L("借入", "borrowed", lang)
        case .split:    return L("AA", "split", lang)
        case .claim:    return L("报销", "claim", lang)
        }
    }

    /// 英文「both splits / all lent」那种复数。
    static func kindPlural(_ k: IOURow.Kind) -> String {
        switch k {
        case .split:    return "splits"
        case .claim:    return "claims"
        case .lent:     return "lent"
        case .borrowed: return "borrowed"
        }
    }

    /// 追问贴纸里「还了我 48」那个数：整数不带小数（「48」），有零头带到最小单位（「38.50」）—— 发回掌柜时 1.0 的金额读法认得这两种。
    static func chipAmount(_ value: Double, _ code: String) -> String {
        let digits = MoneyRounding.minorUnits(code)
        let minor = BankKit.minor(abs(value), code)
        let scale = pow(10.0, Double(digits))
        if digits == 0 || minor.truncatingRemainder(dividingBy: scale) == 0 {
            return String(Int((minor / scale).rounded()))
        }
        return String(format: "%.\(digits)f", minor / scale)
    }

    /// 屏上的「谁」，按**调用方给的语言**：报销 = 公司 / Work（20 屏「公司 · 报销」），其余 = 对方名字。
    /// ⚠️ 引擎的 `IOURow.who` 走 App 语言（`L` 不带 lang）；掌柜的语言是注入的（单测钉 zh / en），所以这里按 lang 另写一份同口径的。
    static func who(_ row: IOURow, _ lang: String) -> String {
        row.kind == .claim ? L("公司", "Work", lang) : row.merchant
    }

    // MARK: - 按时段末答（K1）

    /// 句首那半句：「到 10.31，」/ "As of 31 Oct, "（`last` = 那个时段的最后一天）。
    static func asOfLead(_ last: Date, _ lang: String) -> String {
        zh(lang) ? "到 \(day(last, lang))，" : "As of \(day(last, lang)), "
    }

    // MARK: - 标题（15 屏 ANS 块的 k）

    /// 带时段（K1，按时段末答）就在后面接「· 10 月」/ "· OCT"。
    static func withPeriod(_ title: String, _ period: String?) -> String {
        guard let period, !period.isEmpty else { return title }
        return "\(title) · \(period)"
    }

    static func personTitle(_ name: String, period: String? = nil, _ lang: String) -> String {
        withPeriod(zh(lang) ? "IOU · \(name)" : "IOU · \(name.uppercased())", period)
    }

    static func totalsTitle(_ side: KeeperBankAsk.Side?, period: String? = nil, _ lang: String) -> String {
        switch side {
        case .owedToMe?: return withPeriod(L("IOU · 别人欠我", "IOU · OWED TO ME", lang), period)
        case .iOwe?:     return withPeriod(L("IOU · 我欠别人", "IOU · I OWE", lang), period)
        case nil:        return withPeriod(L("IOU · 欠条", "IOUs", lang), period)
        }
    }

    static func flowTitle(moneyIn: Bool, period: String, _ lang: String) -> String {
        moneyIn ? L("IOU · 收回 · \(period)", "IOU · GOT BACK · \(period)", lang)
                : L("IOU · 还了 · \(period)", "IOU · REPAID · \(period)", lang)
    }

    static func claimsTitle(period: String? = nil, _ lang: String) -> String {
        withPeriod(L("CLAIM · 等打款", "CLAIMS · AWAITING PAYMENT", lang), period)
    }
    static func vaultTitle(_ lang: String) -> String { L("VAULT · 金库", "VAULT", lang) }

    static func goalTitle(_ name: String, _ lang: String) -> String {
        zh(lang) ? "VAULT · \(name)" : "VAULT · \(name.uppercased())"
    }

    static func vaultFlowTitle(_ period: String) -> String { "VAULT · \(period)" }

    static func incomeTitle(_ source: IncomeSource?, period: String, _ lang: String) -> String {
        guard let source else { return "INCOME · \(period)" }
        return zh(lang) ? "INCOME · \(source.zh) · \(period)" : "INCOME · \(source.en.uppercased()) · \(period)"
    }

    static func paydayTitle(_ lang: String) -> String { L("INCOME · 下次工资", "INCOME · NEXT PAYDAY", lang) }
    static func overviewTitle(_ lang: String) -> String { L("BANK · 钱庄", "BANK", lang) }

    // MARK: - 欠条 · 点名

    /// 「阿明欠你 2 张欠条，都是 AA，最早一张 11.22。」/ "Ming owes you: 2 IOUs, both splits, oldest from 22 Nov."
    /// `kinds` = 这一边每张欠条的种类（张数 = 个数）；`original` / `repaid` = 这几张的原额与已还（有还过才说）；
    /// `otherSide` = 反方向也挂着的（「你也欠阿明 £10.00，两边分开记」，⛔ 不轧差）；`notThatWay` = 问的是另一边、那一边没有。
    /// `asOf`（K1）= 按那个时段末答：句首「到 10.31，」/ "As of 31 Oct, "，英文换过去时（owed / didn't owe）。
    static func personText(name: String, side: IOURow.Direction, kinds: [IOURow.Kind], oldest: Date,
                           original: Double, repaid: Double, otherSide: Double?, notThatWay: Bool,
                           code: String, asOf: Date? = nil, _ lang: String) -> String {
        let count = kinds.count
        var groups: [(kind: IOURow.Kind, count: Int)] = []
        for k in kinds {
            if let i = groups.firstIndex(where: { $0.kind == k }) { groups[i].count += 1 } else { groups.append((k, 1)) }
        }
        let date = day(oldest, lang)
        if zh(lang) {
            let nm = n(name, lang)
            var s = notThatWay ? (side == .owedToMe ? "你不欠\(nm)的。" : "\(nm)不欠你的。") : ""
            s += side == .owedToMe ? "\(nm)欠你 \(count) 张欠条" : "你欠\(nm) \(count) 张欠条"
            if groups.count == 1 {
                s += count == 1 ? "（\(kind(groups[0].kind, lang))）" : "，都是 \(kind(groups[0].kind, lang))"
            } else {
                s += "：" + groups.map { "\(kind($0.kind, lang)) \($0.count) 张" }.joined(separator: "、")
            }
            s += count == 1 ? "，\(date) 记的。" : "，最早一张 \(date)。"
            if repaid > 0 {
                s += "原来 \(KeeperMoney.exact(original, code))，还了 \(KeeperMoney.exact(repaid, code))。"
            }
            if let otherSide {
                let x = KeeperMoney.exact(otherSide, code)
                s += side == .owedToMe ? "你也欠\(nm) \(x)，两边分开记。" : "\(nm)也欠你 \(x)，两边分开记。"
            }
            guard let asOf else { return KeeperWords.tidy(s) }
            return KeeperWords.tidy(asOfLead(asOf, lang) + KeeperWords.tidy(s))
        }
        // 英文按时段末答换过去时（owes → owed、doesn't → didn't）；现在照 R2 原样。
        let past = asOf != nil
        let owe = past ? "owed" : "owe", owes = past ? "owed" : "owes"
        var s = notThatWay ? (side == .owedToMe ? "You \(past ? "didn't" : "don't") owe \(name). "
                                                : "\(name) \(past ? "didn't" : "doesn't") owe you. ") : ""
        s += side == .owedToMe ? "\(name) \(owes) you: \(plural(count, "IOU"))" : "You \(owe) \(name): \(plural(count, "IOU"))"
        if groups.count == 1 {
            let k = groups[0].kind
            s += count == 1 ? " (\(kind(k, lang)))" : (count == 2 ? ", both \(kindPlural(k))" : ", all \(kindPlural(k))")
        } else {
            s += " (" + groups.map { "\($0.count) \(kind($0.kind, lang))" }.joined(separator: ", ") + ")"
        }
        s += count == 1 ? ", logged \(date)." : ", oldest from \(date)."
        if repaid > 0 {
            s += " Originally \(KeeperMoney.exact(original, code)), \(KeeperMoney.exact(repaid, code)) paid back."
        }
        if let otherSide {
            let x = KeeperMoney.exact(otherSide, code)
            s += side == .owedToMe ? " You also \(owe) \(name) \(x); kept separate." : " \(name) also \(owes) you \(x); kept separate."
        }
        guard let asOf else { return KeeperWords.tidy(s) }
        return KeeperWords.tidy(asOfLead(asOf, lang) + lowerLead(s))
    }

    /// 账上有这个人、欠条都结清了：「Sam 的欠条都结清了，11.23 还清的。」（`asOf`：「到 10.31，Sam 的欠条都结清了…」）
    static func settledText(name: String, settledOn: Date?, asOf: Date? = nil, _ lang: String) -> String {
        let body: String
        if let settledOn {
            let d = day(settledOn, lang)
            body = L("\(n(name, lang))的欠条都结清了，\(d) 还清的。", "All square with \(name): settled \(d).", lang)
        } else {
            body = L("\(n(name, lang))的欠条都结清了。", "All square with \(name).", lang)
        }
        guard let asOf else { return KeeperWords.tidy(body) }
        return KeeperWords.tidy(asOfLead(asOf, lang) + lowerLead(KeeperWords.tidy(body)))
    }

    /// 按时段末答、那时候还没有跟这个人的欠条（第一张在那以后才记，K1）：
    /// 「到 10.31，还没有跟阿明的欠条；第一张是 11.22 记的。」/ "As of 31 Oct, no IOU with Ming yet; the first was logged 22 Nov."
    static func notYetText(name: String, asOf: Date, first: Date?, _ lang: String) -> String {
        let firstDay = first.map { day($0, lang) }
        if zh(lang) {
            let tail = firstDay.map { "；第一张是 \($0) 记的。" } ?? "。"
            return KeeperWords.tidy(asOfLead(asOf, lang) + KeeperWords.tidy("还没有跟\(n(name, lang))的欠条") + tail)
        }
        let tail = firstDay.map { "; the first was logged \($0)." } ?? "."
        return KeeperWords.tidy(asOfLead(asOf, lang) + "no IOU with \(name) yet" + tail)
    }

    /// 英文接在「As of 31 Oct, 」后面：句首是这几个词时改小写（"you owed Wang…"「all square with Sam」），人名不动。
    static func lowerLead(_ s: String) -> String {
        let firstWord = s.prefix { $0.isLetter }
        guard ["You", "All", "Owed", "Nobody", "No"].contains(String(firstWord)), let first = s.first else { return s }
        return first.lowercased() + s.dropFirst()
    }

    // MARK: - 欠条 · 合计

    /// 一边的合计（20 屏「别人欠我 · 4 张」那张单子，按人并起来、多的在前）：
    /// 「4 张欠条：小李 £200.00 · 公司 £38.00 · 阿明 £24.00 · 小周 £24.00。本月收回 £24.00。」
    /// `asOf`（K1）：「到 10.31，2 张欠条：…。这段时间收回 £24.00。」（`flow` 是那一段里的收回 / 还出）。
    static func sideText(side: KeeperBankAsk.Side, count: Int, people: [(name: String, total: Double)], flow: Double,
                         billingDay: Int, code: String, asOf: Date? = nil, _ lang: String) -> String {
        let shown = people.prefix(4).map { "\($0.name) \(KeeperMoney.exact($0.total, code))" }.joined(separator: " · ")
        let owed = side == .owedToMe
        if zh(lang) {
            let more = people.count > 4 ? " · 还有 \(people.count - 4) 位" : ""
            if let asOf {
                var s = count == 0 ? (owed ? "没人欠你钱。" : "你不欠谁的钱。") : "\(count) 张欠条：\(shown)\(more)。"
                if flow > 0 { s += "这段时间\(owed ? "收回" : "还了") \(KeeperMoney.exact(flow, code))。" }
                return KeeperWords.tidy(asOfLead(asOf, lang) + s)
            }
            var s = count == 0 ? (owed ? "现在没人欠你钱。" : "你现在不欠谁的钱。") : "\(count) 张欠条：\(shown)\(more)。"
            if flow > 0 {
                s += "\(thisMonth(billingDay, lang))\(owed ? "收回" : "还了") \(KeeperMoney.exact(flow, code))。"
            }
            return KeeperWords.tidy(s)
        }
        let more = people.count > 4 ? " · \(people.count - 4) more" : ""
        if let asOf {
            var s = count == 0 ? (owed ? "nobody owed you anything." : "you didn't owe anyone.")
                               : "\(plural(count, "IOU")): \(shown)\(more)."
            if flow > 0 { s += " \(owed ? "Got back" : "Repaid") \(KeeperMoney.exact(flow, code)) in that stretch." }
            return KeeperWords.tidy(asOfLead(asOf, lang) + s)
        }
        var s = count == 0 ? (owed ? "Nobody owes you anything right now." : "You don't owe anyone right now.")
                           : "\(plural(count, "IOU")): \(shown)\(more)."
        if flow > 0 {
            s += " \(owed ? "Got back" : "Repaid") \(KeeperMoney.exact(flow, code)) \(thisMonth(billingDay, lang))."
        }
        return KeeperWords.tidy(s)
    }

    /// 两边都要（20 屏黑块）：「别人欠你 £286.00 · 4 张；你欠别人 £300.00 · 1 张。本月收回 £24.00 · 还了 £200.00。」
    /// `asOf`（K1）：「到 10.31，别人欠你 … ；你欠别人 …。这段时间收回 … · 还了 …。」
    static func bothText(owed: Double, owedCount: Int, owe: Double, oweCount: Int, received: Double, repaid: Double,
                         billingDay: Int, code: String, asOf: Date? = nil, _ lang: String) -> String {
        if zh(lang) {
            let a = owedCount > 0 ? "别人欠你 \(KeeperMoney.exact(owed, code)) · \(owedCount) 张" : "没人欠你钱"
            let b = oweCount > 0 ? "你欠别人 \(KeeperMoney.exact(owe, code)) · \(oweCount) 张" : "你不欠谁的"
            var s = "\(a)；\(b)。"
            if received > 0 || repaid > 0 {
                let when = asOf == nil ? thisMonth(billingDay, lang) : "这段时间"
                s += "\(when)收回 \(KeeperMoney.exact(received, code)) · 还了 \(KeeperMoney.exact(repaid, code))。"
            }
            guard let asOf else { return KeeperWords.tidy(s) }
            return KeeperWords.tidy(asOfLead(asOf, lang) + s)
        }
        let past = asOf != nil
        let a = owedCount > 0 ? "Owed to you \(KeeperMoney.exact(owed, code)) · \(plural(owedCount, "IOU"))"
                              : (past ? "Nobody owed you" : "Nobody owes you")
        let b = oweCount > 0 ? "you \(past ? "owed" : "owe") \(KeeperMoney.exact(owe, code)) · \(plural(oweCount, "IOU"))"
                             : (past ? "you didn't owe anyone" : "you don't owe anyone")
        var s = "\(a); \(b)."
        if received > 0 || repaid > 0 {
            let when = past ? "in that stretch" : thisMonth(billingDay, lang)
            s += " Got back \(KeeperMoney.exact(received, code)) · repaid \(KeeperMoney.exact(repaid, code)) \(when)."
        }
        guard let asOf else { return KeeperWords.tidy(s) }
        return KeeperWords.tidy(asOfLead(asOf, lang) + lowerLead(s))
    }

    /// 一段时间里收回来 / 还出去的（20 屏「收回来的 · 本月」）：「1 笔：Sam £24.00 · 11.23。」
    static func flowText(moneyIn: Bool, items: [(who: String, amount: Double, date: Date)], code: String, _ lang: String) -> String {
        let shown = items.prefix(3).map { "\($0.who) \(KeeperMoney.exact($0.amount, code)) · \(day($0.date, lang))" }
        if zh(lang) {
            guard !items.isEmpty else { return moneyIn ? "这段时间没人还你钱。" : "这段时间你没还过钱。" }
            let more = items.count > 3 ? "，还有 \(items.count - 3) 笔" : ""
            return KeeperWords.tidy("\(items.count) 笔：\(shown.joined(separator: "、"))\(more)。")
        }
        guard !items.isEmpty else {
            return moneyIn ? "Nobody paid you back in that stretch." : "You didn't pay anyone back in that stretch."
        }
        let more = items.count > 3 ? "; \(items.count - 3) more" : ""
        return KeeperWords.tidy("\(plural(items.count, "payment")): \(shown.joined(separator: "; "))\(more).")
    }

    // MARK: - 报销

    /// 等打款的报销（20 屏「公司〔报销〕Uber 出差 · 已提交，等打款」）：「1 张等公司打款：Uber £38.00，11.19 垫的。」
    /// `asOf`（K1「上个月还有多少没报」）：「到 10.31，1 张等公司打款：…。这段时间到账 £X。」（到账 = 那一段里到账的）。
    static func claimsText(items: [(merchant: String, amount: Double, date: Date)], received: Double,
                           billingDay: Int, code: String, asOf: Date? = nil, _ lang: String) -> String {
        let oldest = items.map(\.date).min().map { day($0, lang) } ?? ""
        let shown = items.prefix(3).map { "\($0.merchant) \(KeeperMoney.exact($0.amount, code))" }.joined(separator: " · ")
        if zh(lang) {
            var s: String
            if items.isEmpty { s = "没有等打款的报销。" }
            else if items.count == 1 { s = "1 张等公司打款：\(shown)，\(oldest) 垫的。" }
            else {
                let more = items.count > 3 ? " · 还有 \(items.count - 3) 张" : ""
                s = "\(items.count) 张等公司打款：\(shown)\(more)；最早一张 \(oldest) 垫的。"
            }
            if received > 0 {
                s += "\(asOf == nil ? thisMonth(billingDay, lang) : "这段时间")到账 \(KeeperMoney.exact(received, code))。"
            }
            guard let asOf else { return KeeperWords.tidy(s) }
            return KeeperWords.tidy(asOfLead(asOf, lang) + s)
        }
        var s: String
        if items.isEmpty { s = asOf == nil ? "No claims waiting to be paid." : "no claims were waiting to be paid." }
        else if items.count == 1 { s = "1 claim waiting on Work: \(shown), paid \(oldest)." }
        else {
            let more = items.count > 3 ? " · \(items.count - 3) more" : ""
            s = "\(plural(items.count, "claim")) waiting on Work: \(shown)\(more); the oldest paid \(oldest)."
        }
        if received > 0 {
            s += " \(KeeperMoney.exact(received, code)) paid back \(asOf == nil ? thisMonth(billingDay, lang) : "in that stretch")."
        }
        guard let asOf else { return KeeperWords.tidy(s) }
        return KeeperWords.tidy(asOfLead(asOf, lang) + s)
    }

    // MARK: - 金库

    /// 一个目标卡上的几个数（43 屏）。
    struct GoalLine: Equatable {
        var name: String
        var have: Double
        var target: Double
        var left: Double
        var done: Bool
    }

    /// 金库一共（43 屏黑块 + 目标卡）：「2 个目标：日本机票 £800 / £1,200 · 还差 £400；应急 £1,350 / £3,000 · 还差 £1,650。本月存了 £600 · 取 £150。」
    static func vaultText(total: Double, goals: [GoalLine], saved: Double, withdrawn: Double,
                          billingDay: Int, code: String, _ lang: String) -> String {
        func w(_ v: Double) -> String { KeeperMoney.whole(v, code) }
        if zh(lang) {
            var s: String
            if goals.isEmpty {
                s = total == 0 ? "金库还空着。在钱庄 · 金库里点「往金库存」。" : "没设目标，钱都在金库里。"
            } else {
                let briefs = goals.prefix(3).map { "\($0.name) \(w($0.have)) / \(w($0.target)) · " + ($0.done ? "存到了" : "还差 \(w($0.left))") }
                let more = goals.count > 3 ? "；还有 \(goals.count - 3) 个" : ""
                s = "\(goals.count) 个目标：\(briefs.joined(separator: "；"))\(more)。"
            }
            if saved > 0 || withdrawn > 0 { s += "\(thisMonth(billingDay, lang))存了 \(w(saved)) · 取 \(w(withdrawn))。" }
            return KeeperWords.tidy(s)
        }
        var s: String
        if goals.isEmpty {
            s = total == 0 ? "The vault is empty. Save from Bank · Vault." : "No goals set; it all sits in the vault."
        } else {
            let briefs = goals.prefix(3).map { "\($0.name) \(w($0.have)) / \(w($0.target)) · " + ($0.done ? "reached" : "\(w($0.left)) to go") }
            let more = goals.count > 3 ? "; \(goals.count - 3) more" : ""
            s = "\(plural(goals.count, "goal")): \(briefs.joined(separator: "; "))\(more)."
        }
        if saved > 0 || withdrawn > 0 { s += " Saved \(w(saved)) · took out \(w(withdrawn)) \(thisMonth(billingDay, lang))." }
        return KeeperWords.tidy(s)
    }

    /// 一个目标（43 屏目标卡那一行，口径同 U8 `BankCopy.goalPace`）：
    /// 「日本机票 £800 / £1,200 · 还差 £400，按每月 £267 · 2 个月到，12.15 前想赶上再存 £400。」
    static func goalText(name: String, have: Double, target: Double, left: Double, done: Bool,
                         pace: Double, months: Int?, catchUp: Double?, deadline: Date?, code: String, _ lang: String) -> String {
        func w(_ v: Double) -> String { KeeperMoney.whole(v, code) }
        let paced = months != nil && BankKit.minor(pace, code) > 0
        if zh(lang) {
            var s = "\(name) \(w(have)) / \(w(target))"
            if done {
                s += " · 存到了，月结单盖「存到了」章。"
            } else {
                s += " · 还差 \(w(left))"
                if paced, let months {
                    s += "，按每月 \(w(pace)) · \(months) 个月到"
                    if let catchUp, BankKit.minor(catchUp, code) > 0, let deadline {
                        s += "，\(day(deadline, lang)) 前想赶上再存 \(w(catchUp))"
                    }
                } else {
                    s += "，最近三个月没存进去"
                }
                s += "。"
            }
            return KeeperWords.tidy(s)
        }
        var s = "\(name) \(w(have)) / \(w(target))"
        if done {
            s += " · reached; SAVED goes on the statement."
        } else {
            s += " · \(w(left)) to go"
            if paced, let months {
                s += ", at \(w(pace)) a month · \(plural(months, "month"))"
                if let catchUp, BankKit.minor(catchUp, code) > 0, let deadline {
                    s += "; add \(w(catchUp)) to make it by \(day(deadline, lang))"
                }
            } else {
                s += ", nothing saved in the last 3 months"
            }
            s += "."
        }
        return KeeperWords.tidy(s)
    }

    /// 一段时间的存取（43 屏「本月存取 · 3 张 … 本月净存 +£450.00」）：
    /// 「3 张存取：存 £600.00 · 取 £150.00，净存 +£450.00。金库一共 £2,150.00。」（净存的「+」和「£」之间有一个 U+2060，不让折行）
    static func vaultFlowText(count: Int, saved: Double, withdrawn: Double, total: Double, code: String, _ lang: String) -> String {
        let s = KeeperMoney.exact(saved, code), w = KeeperMoney.exact(withdrawn, code)
        let net = KeeperMoney.signedInProse(saved - withdrawn, code, whole: false), t = KeeperMoney.exact(total, code)
        if zh(lang) {
            return KeeperWords.tidy(count == 0 ? "这段时间没存也没取。金库一共 \(t)。"
                                               : "\(count) 张存取：存 \(s) · 取 \(w)，净存 \(net)。金库一共 \(t)。")
        }
        return KeeperWords.tidy(count == 0 ? "Nothing in or out in that stretch. Vault total \(t)."
                                           : "\(plural(count, "entry")): saved \(s) · took out \(w), net \(net). Vault total \(t).")
    }

    // MARK: - 进账

    /// 一段时间的进账（42 屏）。不分来源：按来源并起来；问某一种：逐张列（最多三张）。
    /// 「3 张：工资 £3,200.00 · 转账 £200.00 · 利息 £4.20。上月 £3,204.00。下次工资 12.20。」
    static func incomeText(source: IncomeSource?, count: Int, bySource: [(name: String, total: Double)],
                           items: [(date: Date, merchant: String, amount: Double)], previous: Double?, nextPayday: Date?,
                           billingDay: Int, code: String, _ lang: String) -> String {
        if zh(lang) {
            var s: String
            if count == 0 {
                s = source.map { "这段时间没有\($0.zh)进账。" } ?? "这段时间没有进账。"
            } else if source == nil {
                s = "\(count) 张：" + bySource.map { "\($0.name) \(KeeperMoney.exact($0.total, code))" }.joined(separator: " · ") + "。"
            } else {
                let shown = items.prefix(3).map { "\(day($0.date, lang)) \($0.merchant) \(KeeperMoney.exact($0.amount, code))" }
                s = "\(count) 张：\(shown.joined(separator: "、"))" + (count > 3 ? "，还有 \(count - 3) 张" : "") + "。"
            }
            if let previous { s += "\(lastMonth(billingDay, lang)) \(KeeperMoney.exact(previous, code))。" }
            if let nextPayday { s += "下次工资 \(day(nextPayday, lang))。" }
            return KeeperWords.tidy(s)
        }
        var s: String
        if count == 0 {
            s = source.map { "No \($0.en.lowercased()) in that stretch." } ?? "No income in that stretch."
        } else if source == nil {
            s = "\(plural(count, "entry")): " + bySource.map { "\($0.name.lowercased()) \(KeeperMoney.exact($0.total, code))" }
                .joined(separator: " · ") + "."
        } else {
            let shown = items.prefix(3).map { "\(day($0.date, lang)) \($0.merchant) \(KeeperMoney.exact($0.amount, code))" }
            s = "\(plural(count, "entry")): \(shown.joined(separator: "; "))" + (count > 3 ? "; \(count - 3) more" : "") + "."
        }
        if let previous { s += " \(lastMonth(billingDay, lang)) \(KeeperMoney.exact(previous, code))." }
        if let nextPayday { s += " Next payday \(day(nextPayday, lang))." }
        return KeeperWords.tidy(s)
    }

    /// 下次工资（42 屏「工资 20 号 · 自动 · 下一张 12.20」）：「12.20 · 公司 · 每月 20 号自动进。上一笔 11.20 到的。」
    static func paydayText(next: Date, merchant: String, day anchor: Int, askFirst: Bool, last: Date?, _ lang: String) -> String {
        if zh(lang) {
            let how = askFirst ? "到日子先问你" : "自动进"
            let tail = last.map { "上一笔 \(day($0, lang)) 到的。" } ?? ""
            return KeeperWords.tidy("\(day(next, lang)) · \(merchant) · 每月 \(anchor) 号\(how)。\(tail)")
        }
        let how = askFirst ? "asks first" : "in automatically"
        let tail = last.map { " The last one came on \(day($0, lang))." } ?? ""
        return KeeperWords.tidy("\(day(next, lang)) · \(merchant) · \(how) on the \(BankKit.ordinal(anchor)).\(tail)")
    }

    static func noPayday(_ lang: String) -> String {
        L("没设固定工资。在钱庄 · 进账里记一笔工资、打开「每月重复」就有了。",
          "No fixed salary yet. Log one in Bank · Income with \"repeat monthly\" on.", lang)
    }

    // MARK: - 钱庄一句话

    /// 街尾那块招牌的几个数（UI-SPEC §3.9「金库 £2,150 · 进账 £3,404 · 欠我 £286」）+ 我欠的。
    static func overviewText(vault: Double, income: Double, owed: Double, owe: Double,
                             billingDay: Int, code: String, _ lang: String) -> String {
        let v = KeeperMoney.exact(vault, code), i = KeeperMoney.exact(income, code)
        let o = KeeperMoney.exact(owed, code), e = KeeperMoney.exact(owe, code)
        return KeeperWords.tidy(L("金库 \(v) · \(thisMonth(billingDay, lang))进账 \(i) · 别人欠你 \(o) · 你欠别人 \(e)。",
                                  "Vault \(v) · income \(thisMonth(billingDay, lang)) \(i) · owed to you \(o) · you owe \(e).", lang))
    }

    // MARK: - 追问贴纸（点一下 = 当作一句话发回掌柜；每一张都在单测里发回去验过落点）

    static func chipWhoOwesMe(_ lang: String) -> String { L("谁还欠我钱", "Who owes me?", lang) }
    static func chipWhoDoIOwe(_ lang: String) -> String { L("我欠谁", "Who do I owe?", lang) }
    static func chipClaims(_ lang: String) -> String { L("还有多少没报", "Claims outstanding?", lang) }
    static func chipVault(_ lang: String) -> String { L("金库有多少", "Vault total?", lang) }
    static func chipIncome(_ lang: String) -> String { L("这个月进账多少", "Income this month?", lang) }

    static func chipGoalLeft(_ goal: String, _ lang: String) -> String {
        L("\(goal)还差多少", "\(goal): how much left?", lang)
    }

    /// 「阿明还了我 48」：发回掌柜 = 一张「别人还我」的草稿（`KeeperRules.gotBackFrom`），⛔ 不落库，付款那一下才写。
    static func chipGotBack(_ name: String, amount: Double, code: String, _ lang: String) -> String {
        KeeperWords.tidy(L("\(n(name, lang))还了我 \(chipAmount(amount, code))", "\(name) paid me back \(chipAmount(amount, code))", lang))
    }

    /// 「还了小王 300」：发回掌柜 = 一张「我还别人」的草稿（`KeeperRules.repaidTo`）。
    static func chipRepay(_ name: String, amount: Double, code: String, _ lang: String) -> String {
        KeeperWords.tidy(L("还了\(n(name, lang)) \(chipAmount(amount, code))", "paid \(name) back \(chipAmount(amount, code))", lang))
    }
}
