//
//  StreetCopy.swift
//  finance · v7 屏幕组 U1（街区）—— 01 / 02 / 03 / 05 / 25 / 49 · 04 · 26 的文案拼接（纯函数，单测钉中英）
//
//  中文照 screens.html（`home()` / 04 / 05 / 25 / 26 / 49 那几段），英文照 mockups/i18n-en-1/2/3.js 的词典
//  （键是中文原文、数字归一成 #）；词典里没有的几句（「已收摊」标签、三天没开门、保修纸条、邮筒到了、几条账单同一天到）
//  是我补的，标在各函数上。英文一律直引号（UI-SPEC §12.1：中日文字体里的弯引号是全角，排出来有空隙）。
//  数字全部是调用方从引擎拿来的；这里只管拼。
//

import Foundation

enum StreetCopy {

    // MARK: - 页眉

    /// 「11.24 TUE · 第 24 天」/「11.24 TUE · Day 24」（01）。
    static func headerDay(_ mdWeekday: String, dayIndex: Int, lang: String = AppLanguage.current) -> String {
        L("\(mdWeekday) · 第 \(dayIndex) 天", "\(mdWeekday) · Day \(dayIndex)", lang)
    }

    /// 「11.24 TUE · 22:10 · 收摊时间」/「… · CLOSING TIME」（03）= 最全那句。
    static func headerNight(_ mdWeekday: String, time: String, lang: String = AppLanguage.current) -> String {
        headerNightVariants(mdWeekday, time: time, lang: lang)[0]
    }

    /// 03 页眉从全到简（页面用 `ViewThatFits` 取第一种放得下的，同账本页眉 `LedgerWall.headerSubVariants` 的做法）。
    /// 为什么：中文整句 + 「1,323 章」在 402pt 上只多出稿图那 7.5（`STChannelHeader` 照 Chrome 让它伸进空当），英文
    /// 「CLOSING TIME」+「1,323 stamps」要多出 60 多（K2 量的 69），稿图 png-en/03 自己就是章计数撞到竖栏、「stamps」被切掉的样子
    /// ⇒ 英文退成「CLOSING」、再退成只有时间，⛔ 不截「…」。中文只有一种。
    static func headerNightVariants(_ mdWeekday: String, time: String, lang: String = AppLanguage.current) -> [String] {
        lang.hasPrefix("zh") ? ["\(mdWeekday) · \(time) · 收摊时间"]
                             : ["\(mdWeekday) · \(time) · CLOSING TIME", "\(mdWeekday) · \(time) · CLOSING", "\(mdWeekday) · \(time)"]
    }

    // MARK: - 今天块

    /// 「3 张小票」/「3 receipts」；0 张 =「还没有小票」/「no receipts yet」（05）。
    static func receiptsLine(_ n: Int, lang: String = AppLanguage.current) -> String {
        n == 0 ? L("还没有小票", "no receipts yet", lang)
               : L("\(n) 张小票", StreetDates.plural(n, "receipt"), lang)
    }

    /// 「3 个章」/「3 stamps」。
    static func stampsLine(_ n: Int, lang: String = AppLanguage.current) -> String {
        L("\(n) 个章", StreetDates.plural(n, "stamp"), lang)
    }

    /// 今天块右上的标签。
    enum TodayTag: Equatable {
        case open           // 营业中（lime）
        case notClosed      // 22:00–24:00 还没收（橙）
        case closed         // 今天收过了（paper）—— 稿图没画这一态，我补的
        case notOpenYet     // 第一天（paper）

        func text(lang: String = AppLanguage.current) -> String {
            switch self {
            case .open: return L("营业中", "OPEN", lang)
            case .notClosed: return L("还没收摊", "NOT CLOSED", lang)
            case .closed: return L("已收摊", "CLOSED", lang)
            case .notOpenYet: return L("还没开张", "NOT OPEN YET", lang)
            }
        }
    }

    /// 标签怎么定（UI-SPEC §3.2 / §3.8）：第一天 → 还没开张；今天收过 → 已收摊；22:00–24:00 没收 → 还没收摊；其余 营业中。
    static func todayTag(isFirstDay: Bool, todayClosed: Bool, isCloseTime: Bool) -> TodayTag {
        if isFirstDay && !todayClosed { return .notOpenYet }
        if todayClosed { return .closed }
        return isCloseTime ? .notClosed : .open
    }

    /// 大钮该不该出现：22:00–24:00、今天还没收（第一天也给 —— 没花钱也收摊）。过了 0 点昨天那摊走「昨天忘了收摊」纸条（F1-2）。
    static func showsCloseButton(todayClosed: Bool, isCloseTime: Bool) -> Bool {
        isCloseTime && !todayClosed
    }

    /// 大钮的字：「收摊 · 打日结单」（大钮只收今天，F1-2）。
    static func closeButton(lang: String = AppLanguage.current) -> String {
        L("收摊 · 打日结单", "Close up · print day close", lang)
    }

    /// 「本月 £2,098 · 比上月同期 +£86」/「This month £2,098 · +£86 vs last month」；
    /// 结账日不是 1 号：「本期 … · 比上期同期 …」（UI-SPEC §3.15）；上一整期没小票（delta == nil）只写前半句。
    static func monthLine(total: String, delta: String?, naturalMonth: Bool, lang: String = AppLanguage.current) -> String {
        let head = naturalMonth ? L("本月 \(total)", "This month \(total)", lang)
                                : L("本期 \(total)", "This period \(total)", lang)
        guard let delta else { return head }
        let cmp = naturalMonth ? L("比上月同期", "vs last month", lang) : L("比上期同期", "vs last period", lang)
        return L("\(head) · \(cmp) \(delta)", "\(head) · \(delta) \(cmp)", lang)
    }

    /// 「收摊 21 / 23 天」/「Closed 21 / 23 days」。
    static func closedDaysLine(closed: Int, elapsed: Int, lang: String = AppLanguage.current) -> String {
        L("收摊 \(closed) / \(elapsed) 天", "Closed \(closed) / \(elapsed) days", lang)
    }

    /// 第一天今天块底下一句（05；右边那句「想设以后去掌柜那儿」文案过一遍时删了，右下留空）。
    static func firstDayCap(lang: String = AppLanguage.current) -> String {
        L("不用设任何东西", "Nothing to set up", lang)
    }

    /// 另一条街（25）：「这条街 5 天 · ¥58,900 · 23 张」/「This street: 5 days · ¥58,900 · 23 receipts」。
    static func streetLine(days: Int, total: String, count: Int, lang: String = AppLanguage.current) -> String {
        L("这条街 \(days) 天 · \(total) · \(count) 张",
          "This street: \(StreetDates.plural(days, "day")) · \(total) · \(StreetDates.plural(count, "receipt"))", lang)
    }

    /// 「≈ £310」（25；文案过一遍时去掉了后面的「只是参考」/ "for reference only"，所以直接是传进来的那一串）。
    static func approxLine(_ approx: String, lang: String = AppLanguage.current) -> String {
        approx
    }

    // MARK: - 电力条

    /// 「剩 £318 / 1,200」/「Left £318 / 1,200」（02；英文照 png-en/02「Left £318 / 1,200」）。
    static func powerLeft(left: String, of: String, lang: String = AppLanguage.current) -> String {
        L("剩 \(left) / \(of)", "Left \(left) / \(of)", lang)
    }

    /// 「还有 6 天 · 每天还能 £53」/「6 days to go · per day £53」。
    static func powerDays(days: Int, perDay: String, lang: String = AppLanguage.current) -> String {
        L("还有 \(days) 天 · 每天还能 \(perDay)", "\(StreetDates.plural(days, "day")) to go · per day \(perDay)", lang)
    }

    // MARK: - 街

    /// 店面那行小字（「9 次」「还没来过」「6 号 · 自动」「电费 · 今天到日子」「2 次 · 自己开的」）。
    enum ShopTimes: Equatable {
        case visits(Int, userShop: Bool)
        case notYet                     // 本月还没来过
        case setIfYouLike               // 第一天的房子 / 订阅：「想设再设」
        case fixedAuto(day: Int)        // 「6 号 · 自动」
        case fixedAskMe(day: Int)       // 「24 号 · 先问我」（我补的：只有先问我账单的店）
        case dueToday(bill: String)     // 「电费 · 今天到日子」（49）

        func text(lang: String = AppLanguage.current) -> String {
            switch self {
            case .visits(let n, let mine):
                return mine ? L("\(n) 次 · 自己开的", "\(StreetDates.plural(n, "visit")) · yours", lang)
                            : L("\(n) 次", StreetDates.plural(n, "visit"), lang)
            case .notYet: return L("还没来过", "not yet", lang)
            case .setIfYouLike: return L("想设再设", "set if you like", lang)
            case .fixedAuto(let d): return L("\(d) 号 · 自动", "\(StreetDates.ordinal(d)) · Auto", lang)
            case .fixedAskMe(let d): return L("\(d) 号 · 先问我", "\(StreetDates.ordinal(d)) · Ask me", lang)
            case .dueToday(let bill): return L("\(bill) · 今天到日子", "\(bill) · due today", lang)
            }
        }

        /// 比牌子宽时改写的后半句（只有「到日子」这一种有：「今天到日子」/「due today」）；别的写法没有。
        func shortText(lang: String = AppLanguage.current) -> String? {
            if case .dueToday = self { return L("今天到日子", "due today", lang) }
            return nil
        }
    }

    /// 定了额度的店：「剩 £78」/「£78 left」（02；见底写 £0，不写负数）。
    static func shopLeft(_ left: String, lang: String = AppLanguage.current) -> String {
        L("剩 \(left)", "\(left) left", lang)
    }

    static func flagDue(lang: String = AppLanguage.current) -> String { L("到日子了", "DUE", lang) }
    static func flagFixed(lang: String = AppLanguage.current) -> String { L("固定", "FIXED", lang) }

    /// 钱庄招牌（01：「£2,150 · 金库 · 进账 £3,404 · 欠我 £286」，标「进账 · 借还 · 金库」；没东西：「£0 · 没有欠条」）。
    static func bankName(lang: String = AppLanguage.current) -> String { L("钱庄", "Bank", lang) }
    static func bankTimes(income: String, lang: String = AppLanguage.current) -> String {
        L("金库 · 进账 \(income)", "Vault · Income \(income)", lang)
    }
    static func bankOwed(_ owed: String, lang: String = AppLanguage.current) -> String { L("欠我 \(owed)", "Owed \(owed)", lang) }
    static func bankIOwe(_ owe: String, lang: String = AppLanguage.current) -> String { L("我欠 \(owe)", "I owe \(owe)", lang) }
    /// 招牌左下那一行（UI-SPEC §3.23「钱庄的数逐张算」，RULINGS H3-91）：有人欠我 →「欠我 £286」（我欠的不减）；
    /// 没人欠我、只有我欠别人 →「我欠 £300」；两样都没有 →「没有欠条」。两个数都是钱庄页黑块那一份（逐张）。
    static func bankLeft(owed: Double, iOwe: Double, currency cur: String, lang: String = AppLanguage.current) -> String {
        if owed > 0 { return bankOwed(StreetMoney.whole(owed, cur), lang: lang) }
        if iOwe > 0 { return bankIOwe(StreetMoney.whole(iOwe, cur), lang: lang) }
        return bankEmpty(lang: lang)
    }
    static func bankFlag(lang: String = AppLanguage.current) -> String { L("进账 · 借还 · 金库", "INCOME · IOUs · VAULT", lang) }
    static func bankEmpty(lang: String = AppLanguage.current) -> String { L("没有欠条", "no IOUs", lang) }

    /// 天上那串的标签：「11 月 · 灯串 2 / 4」/「Nov · Lights 2 / 4」；挂的是别的月份那件（亮满了的）：「8 月 · 彩旗」。
    static func skyLabel(month: Int, name: String, lit: Int?, lang: String = AppLanguage.current) -> String {
        let m = StreetDates.monthLabel(month, lang: lang)
        if let lit { return "\(m) · \(name) \(lit) / 4" }
        return "\(m) · \(name)"
    }

    /// 街口的牌子（主街）：「SINCE 08.01 · 116 天」「1,318 张 · 86 封」「东西 11 / 32」；第一天「SINCE 11.01 · 第 1 天」。
    static func plaque(since: String, days: Int, firstDay: Bool, receipts: Int, seals: Int, have: Int, total: Int,
                       lang: String = AppLanguage.current) -> [String] {
        let head = firstDay ? L("SINCE \(since) · 第 \(days) 天", "SINCE \(since) · Day \(days)", lang)
                            : L("SINCE \(since) · \(days) 天", "SINCE \(since) · \(StreetDates.plural(days, "day"))", lang)
        let counts = L("\(StreetMoney.grouped(receipts)) 张 · \(StreetMoney.grouped(seals)) 封",
                       "\(StreetDates.plural(receipts, "receipt")) · \(StreetDates.plural(seals, "seal"))", lang)
        let items = L("东西 \(have) / \(total)", "Items \(have) / \(total)", lang)
        return [head, counts, items]
    }

    /// 另一条街的牌子（25）：「¥ 日元街 · SINCE 10.03 · 5 天」「23 张 · 5 封」「英镑街照常」。
    /// 342：名字读设置那一套（`CurrencyCatalog`）；英文名字就是符号（都是三字母码）时只印一次：「ARS STREET · SINCE …」。
    static func plaqueForeign(symbol: String, name: CurrencyName, since: String, days: Int, receipts: Int, seals: Int,
                              homeSymbol: String, homeName: CurrencyName, lang: String = AppLanguage.current) -> [String] {
        let enHead = symbol.caseInsensitiveCompare(name.en) == .orderedSame ? symbol : "\(symbol) \(name.en.uppercased())"
        return [L("\(symbol) \(name.zh)街 · SINCE \(since) · \(days) 天",
           "\(enHead) STREET · SINCE \(since) · \(StreetDates.plural(days, "day"))", lang),
         L("\(StreetMoney.grouped(receipts)) 张 · \(StreetMoney.grouped(seals)) 封",
           "\(StreetDates.plural(receipts, "receipt")) · \(StreetDates.plural(seals, "seal"))", lang),
         L("\(homeName.zh)街照常", "\(homeSymbol) street as usual", lang)]
    }

    // MARK: - 几条街

    struct CurrencyName: Equatable {
        var zh: String
        var en: String
    }

    /// 币种的街名（「英镑街」/「Pound street」，词典 25）。1.1 · 342：读设置那一套 `CurrencyCatalog`（中 `nameZh`；英 `shortNameEn` 首字母大写），
    /// 全 App 同一条街同一个叫法；常用 8 种（英镑 / 日元 / 欧元 / 美元 / 人民币 / 港币 / 瑞郎 / 韩元，Pound / Yen / Euro / Dollar / Yuan / HK dollar / Franc / Won）一个字不变。
    /// 没有短名的：中文退系统中文名，英文退三字母码。
    static func currencyName(_ code: String) -> CurrencyName {
        let c = StreetMoney.normalized(code)
        let en = CurrencyCatalog.shortNameEn(c)
        return CurrencyName(zh: CurrencyCatalog.nameZh(c), en: en.prefix(1).uppercased() + en.dropFirst())
    }

    /// 胶囊：主街「£ 英镑街」/「£ Pound street」；别的街「¥ 日元街 · 10.03 起」/「¥ Yen · from 10.03」。
    static func streetChip(code: String, isHome: Bool, since: String?, lang: String = AppLanguage.current) -> String {
        let sym = StreetMoney.symbol(code).trimmingCharacters(in: .whitespaces)
        let name = currencyName(code)
        // 英文名字就是符号（都是三字母码）时只印一次：「ARS street」「ARS · from 10.03」。
        let en = sym.caseInsensitiveCompare(name.en) == .orderedSame ? sym : "\(sym) \(name.en)"
        if isHome || since == nil {
            return L("\(sym) \(name.zh)街", "\(en) street", lang)
        }
        return L("\(sym) \(name.zh)街 · \(since ?? "") 起", "\(en) · from \(since ?? "")", lang)
    }

    /// 常用 8 种币种（英镑 / 日元 / 欧元 / 美元 / 人民币 / 港币 / 瑞郎 / 韩元）：胶囊只有一种写法，一个像素不变。
    static let commonChipCodes: Set<String> = ["GBP", "JPY", "EUR", "USD", "CNY", "HKD", "CHF", "KRW"]

    /// 胶囊的写法，从长到短（550）：① 现在的 `streetChip` ② 去掉「· 10.03 起」/「· from 10.03」③ 只写代码（「AUD街」/「A$ AUD」；
    /// 符号就是代码时只写一次，同 `streetChip` 的「ARS street」那条）。别的街（带「起」）三种都有；主街 / 没有起始日的，② 就是 ① 自己，跳过。
    /// 视图按顺序取第一种放得下的（`STStreetSwitcher`），仍放不下照旧从右边裁。常用 8 种只有 ①。
    static func streetChipForms(code: String, isHome: Bool, since: String?, lang: String = AppLanguage.current) -> [String] {
        let first = streetChip(code: code, isHome: isHome, since: since, lang: lang)
        let norm = StreetMoney.normalized(code)
        guard !commonChipCodes.contains(norm) else { return [first] }
        let sym = StreetMoney.symbol(code).trimmingCharacters(in: .whitespaces)
        let name = currencyName(code)
        let en = sym.caseInsensitiveCompare(name.en) == .orderedSame ? sym : "\(sym) \(name.en)"
        var forms = [first]
        if !(isHome || since == nil) { forms.append(L("\(sym) \(name.zh)街", en, lang)) }
        forms.append(L("\(norm)街", sym.caseInsensitiveCompare(norm) == .orderedSame ? norm : "\(sym) \(norm)", lang))
        var seen = Set<String>()
        return forms.filter { seen.insert($0).inserted }
    }

    // MARK: - 纸条

    /// 昨天没收摊（01）：small「11.23 · 昨天没收摊」；正文「3 张小票 **£48.50** 都在，补一下就行，**补的也算一个封**。」
    /// 0 张（契约：0 张也返回、文案由 UI 定）：「昨天一张小票都没有，收一下就行，**没花钱也算一个封**。」（我补的）。
    static func yesterdayNote(day: String, count: Int, totals: String,
                              lang: String = AppLanguage.current) -> (small: String, text: STStripPart, button: String) {
        let small = L("\(day) · 昨天没收摊", "\(day) · YESTERDAY NOT CLOSED", lang)
        let button = L("收摊 \(day)", "Close up \(day)", lang)
        if count == 0 {
            let b = L("没花钱也算一个封", "a no-spend day still earns a seal", lang)
            return (small, STStripPart(L("昨天一张小票都没有，收一下就行，\(b)。",
                                         "No receipts yesterday; close it up anyway, \(b).", lang), bold: [b]), button)
        }
        let b2 = L("补的也算一个封", "a late close still earns a seal", lang)
        let text = L("\(count) 张小票 \(totals) 都在，补一下就行，\(b2)。",
                     "\(StreetDates.plural(count, "receipt")) \(totals) are all here, just close it up; \(b2).", lang)
        return (small, STStripPart(text, bold: [totals, b2]), button)
    }

    /// 先问我账单到日子（49）：small「FIXED · 到日子了 · 每月 24 号 · 先问我」；
    /// 正文「**Octopus Energy 电费** 上回 £62，这回多少？说一句「电费 62」也行；没有就跳过。」；钮「打这张」。
    /// ⚠️ 稿图例句写「电费 68」—— 68 不是哪条数据算出来的（FIXTURE §8-8：上回 = 模板金额 £62），这里填上回的整数。
    static func dueNote(merchant: String, billName: String?, day: Int, last: String, sayAmount: String,
                        lang: String = AppLanguage.current) -> (small: String, text: STStripPart, button: String) {
        let small = L("FIXED · 到日子了 · 每月 \(day) 号 · 先问我",
                      "FIXED · DUE TODAY · MONTHLY ON THE \(StreetDates.ordinal(day).uppercased()) · ASK ME", lang)
        let bill = (billName?.isEmpty == false) ? billName : nil
        let name = [merchant, bill].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        let say = bill ?? merchant
        let text = L("\(name) 上回 \(last)，这回多少？说一句「\(say) \(sayAmount)」也行；没有就跳过。",
                     "\(name) Last time \(last). How much this time? Just saying \"\(say) \(sayAmount)\" works too; nothing this month? Skip it.",
                     lang)
        return (small, STStripPart(text, bold: [name]), L("打这张", "Print it", lang))
    }

    /// 几条同一天到（UI-SPEC §3.14「几条同一天到就一张纸条「2 条到日子了」，弹层一张接一张」）—— 正文是我补的。
    static func dueNoteMany(names: [String], lang: String = AppLanguage.current) -> (small: String, text: STStripPart, button: String) {
        let n = names.count
        let list = names.joined(separator: L("、", ", ", lang))
        let small = L("FIXED · \(n) 条到日子了 · 先问我", "FIXED · \(n) DUE TODAY · ASK ME", lang)
        let text = L("\(list) 到日子了，一张一张打；这月没有的就跳过。",
                     "\(list) are due. Print them one by one; skip any that didn't come this month.", lang)
        return (small, STStripPart(text, bold: [list]), L("打这张", "Print it", lang))
    }

    /// 保修快到期（UI-SPEC §8「到期前一个月街上一张纸条「洗衣机 · 还有 30 天过保」」）；small 与钮是我补的。
    static func warrantyNote(name: String, daysLeft: Int, lang: String = AppLanguage.current) -> (small: String, text: STStripPart, button: String) {
        let small = L("WARRANTY · 保修快到期", "WARRANTY · ENDING SOON", lang)
        let text = L("\(name) · 还有 \(daysLeft) 天过保", "\(name) · warranty ends in \(StreetDates.plural(daysLeft, "day"))", lang)
        return (small, STStripPart(text, bold: [name]), L("看看", "Look", lang))
    }

    /// 东西到了（UI-SPEC §8「目录里那件变成「有了」，掌柜一句「邮筒到了，挂上？」」）；英文是我补的。
    static func arrivalNote(name: String, lang: String = AppLanguage.current) -> (small: String, text: STStripPart, button: String) {
        let small = L("ITEMS · 街上的东西", "STREET ITEMS", lang)
        let text = L("\(name)到了，挂上？", "\(name) is here. Hang it up?", lang)
        return (small, STStripPart(text, bold: [name]), L("挂上", "Hang it", lang))
    }

    /// 掌柜条：第三天起没记小票（UI-SPEC §8「掌柜条第三天起「三天没开门了，今天记一张？」」）。n = 今天 − 最后一张那天。
    static func idleHint(days: Int, lang: String = AppLanguage.current) -> String? {
        guard days >= 3 else { return nil }
        let zhNum = days == 3 ? "三" : "\(days) "
        return L("\(zhNum)天没开门了，今天记一张？", "Shut for \(days) days. Log one today?", lang)
    }

    /// 第一天（05）：掌柜那句与「怎么玩」四条。
    static func firstDayBubble(lang: String = AppLanguage.current) -> String {
        L("这是你的街。点一块招牌进店，或者跟我说一句「咖啡 32」。记一张小票，那家店的灯就亮；晚上收摊，整条街都亮。",
          "This is your street. Tap a sign to enter a shop, or just tell me \"Coffee 32\". One receipt lights that shop; closing up at night lights the whole street.",
          lang)
    }

    static func firstDayHow(spots: Int = 6, lang: String = AppLanguage.current) -> (small: String, items: [String]) {
        (L("HOW · 怎么玩", "HOW IT WORKS", lang),
         [L("记一张小票 = 盖一个章；写一句再加一个", "One receipt = one stamp; a note adds one", lang),
          L("晚上收摊 = 一个封，没花钱也收摊", "Close up at night = one seal, even on a no-spend day", lang),
          L("街上 \(spots) 个位置：每月一件装饰分四周点亮，章和封开目录里的东西",
            "\(spots) spots on the street; stamps and seals unlock the catalog", lang),
          L("想规划？说「这个月电力 1200」就通电", "Want to plan? Say \"power 1200 this month\"", lang)])
    }

    // MARK: - 今天的小票 / 昨天

    static func todaySectionTitle(lang: String = AppLanguage.current) -> String { L("今天的小票", "Today's receipts", lang) }
    static func yesterdaySectionTitle(lang: String = AppLanguage.current) -> String { L("昨天", "Yesterday", lang) }

    /// 「3 张 · 路线 ›」/「3 receipts · Route ›」；另一条街「6 张 · ¥」/「6 receipts · ¥」（25）。
    static func todaySectionRight(count: Int, symbol: String?, lang: String = AppLanguage.current) -> String {
        if let symbol { return L("\(count) 张 · \(symbol)", "\(StreetDates.plural(count, "receipt")) · \(symbol)", lang) }
        return L("\(count) 张 · 路线 ›", "\(StreetDates.plural(count, "receipt")) · Route ›", lang)
    }

    /// 「3 张」/「3 张 · 已收摊」（02 / 03）。
    static func yesterdaySectionRight(count: Int, closed: Bool, lang: String = AppLanguage.current) -> String {
        closed ? L("\(count) 张 · 已收摊", "\(StreetDates.plural(count, "receipt")) · closed", lang)
               : L("\(count) 张", StreetDates.plural(count, "receipt"), lang)
    }

    /// 小票行下面那行小字：「咖啡 · 早上的拿铁」；大额补「大额」、退款补「退款回来」（01 昨天那张：「买买 · 大额」「买买 · 退款回来」）；
    /// 另一条街补「≈ £2.6」（25）。
    static func rowSubtitle(shop: String, note: String?, big: Bool, refund: Bool, approx: String?,
                            lang: String = AppLanguage.current) -> String {
        var parts = [shop]
        if let note = note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty { parts.append(note) }
        else if refund { parts.append(L("退款回来", "refund", lang)) }
        else if big { parts.append(L("大额", "big one", lang)) }
        if let approx { parts.append(approx) }
        return parts.joined(separator: " · ")
    }

    static func lateTag(lang: String = AppLanguage.current) -> String { L("补记", "LATE", lang) }
    static func sealedStamp(lang: String = AppLanguage.current) -> String { L("已 封", "SEALED", lang) }

    /// 「RECEIPT · 11.24」；另一条街「RECEIPT · 10.07 · JPY」（25）。
    static func receiptHead(day: String, currency: String?) -> String {
        currency.map { "RECEIPT · \(day) · \($0)" } ?? "RECEIPT · \(day)"
    }

    /// 「No.0411」
    static func receiptNumber(_ n: Int) -> String { String(format: "No.%04d", max(0, n)) }

    // MARK: - 大额

    /// 大额（UI-SPEC §8「大额 | 小票金额橙色、标「大额」」；契约 §6「规则由 U2 定」—— U2 的规则合进来之前街区先用这一条）：
    /// 只看主币种、不看固定账单打的；单张 ≥ max(50, 本期店里正数小票的中位数 × 3)，本期不到 5 张不判。
    static func isBig(amount: Double, isHomeCurrency: Bool, isBill: Bool, periodAmounts: [Double]) -> Bool {
        guard isHomeCurrency, !isBill, amount > 0 else { return false }
        let positives = periodAmounts.filter { $0 > 0 }.sorted()
        guard positives.count >= 5 else { return false }
        let mid = positives.count / 2
        let median = positives.count % 2 == 0 ? (positives[mid - 1] + positives[mid]) / 2 : positives[mid]
        return amount >= max(50, median * 3)
    }
}
