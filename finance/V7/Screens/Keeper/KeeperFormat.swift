//
//  KeeperFormat.swift
//  finance · v7 屏幕组 U6（掌柜频道 15 · 回执 52 · 掌柜的规则 57 / 59 · 掌柜确认弹层）
//
//  这一组几页共用的写法（纯函数，单测直接调）：
//  · 日期：「11.24」（补零，57 屏「08.03」）、「14:06」；回执的时间列今天写几点、更早写几月几号（52 屏「14:03」「11.22」）。
//    = 设计层 `STDates.md` / `STDates.hm`（K1 起转调，输出一个字没变）。
//  · 金额：小票行右边那一列不带符号「32.00」（15 屏三张小票）；整数「£388」（59 屏选店的小字）。
//    = 契约 §6 的 `STMoney.bare` / `STMoney.whole`（K1 起转调，输出一个字没变）。
//  · 15 屏答案块的粗体：事实句开头的「10 张小票」（kit.css `.ans .s b`）；钱庄的答句（R2 / K1）开头那一截同样加粗。
//    句子是 E7 / R2 模板拼的，这里只挑哪一段加粗。
//  · 追问贴纸哪一张是荧光黄：会改东西的那一句（15 屏「额度改成 £150」lime，「上个月呢」「电力还剩多少」白）。
//  · 返回头的字：照栈里上一页写（52 从 15 进来「‹ 掌柜」、从设置进来「‹ 设置」；57 从设置进来「‹ 设置」）。
//  · AI 接口批（A3）：掌柜频道换成会话流（稿图 15、73–92）—— 原来页顶那段开场白和空状态的三条示例退掉，换成页眉的新副标题、
//    90 屏的招呼和六排例句（`headerSub` / `emptyGreeting` / `exampleRows`）。
//

import Foundation

enum KeeperFormat {

    // MARK: - 日期

    /// 「11.24」/「08.03」：两位补零（57 屏「掌柜学的 · 08.03」、15 屏小票行「11.24」）= `STDates.md`。
    static func monthDay(_ date: Date) -> String {
        STDates.md(date)
    }

    /// 「14:06」= `STDates.hm`。
    static func clock(_ date: Date) -> String {
        STDates.hm(date)
    }

    /// 回执时间列：今天的写几点，更早的写几月几号（52 屏：14:03 / 13:30 / 09:12 是今天，11.22 / 11.21 是之前）。
    static func logTime(_ date: Date, now: Date) -> String {
        StreetClock.calendar.isDate(date, inSameDayAs: now) ? clock(date) : monthDay(date)
    }

    // MARK: - 金额

    /// 小票行右边那一列：不带符号、带币种的小数位「32.00」「12,480」。负数（退款 / 钱进来）不带「−」，由行的 kind 上色加「+」。
    /// = `STMoney.bare`。
    static func plain(_ value: Double, _ code: String) -> String {
        STMoney.bare(value, code)
    }

    /// 整数金额「£388」（59 屏选店那一行的小字「12 次 · £388」）= `STMoney.whole`。
    static func whole(_ value: Double, _ code: String) -> String {
        STMoney.whole(value, code)
    }

    // MARK: - 15 屏答案块

    /// 事实句开头那一截加粗（kit.css `.ans .s b`）；别的句子（电力、上次是哪天、几家店的排名、空着的…）不加粗。
    /// · 花掉的答句：只认 E7 `KeeperCopy.receipts` 的写法 —— 数字 + 空格 + 张小票 / receipt(s)，而且必须在句首。
    /// · 钱庄的答句（R2 `KeeperBankCopy`，K1 补）：同样只认句首那一截（`bankLead`）。
    static func answerBold(_ text: String) -> [String] {
        let patterns = [#"^\d[\d,]* 张小票"#, #"^\d[\d,]* receipts?\b"#]
        for p in patterns {
            if let r = text.range(of: p, options: .regularExpression) { return [String(text[r])] }
        }
        return bankLead(text).map { [$0] } ?? []
    }

    /// 钱庄答句句首要加粗的那一截（K1）：照「10 张小票」的规矩 —— 人名 / 目标名 + 张数或金额、张数、金额、日子，必须在句首。
    /// 按时段末答的「到 10.31，」/「As of 31 Oct, 」跳过（不加粗）；问反了先说的「小王不欠你的。」跳过，加粗后面那一截。
    /// 每一条对着 `KeeperBankCopy` 的一个模板（改那边的开头要一起改这里）：
    static let bankLeadPatterns: [String] = {
        let zhAsOf = #"^(?:到 \d{2}\.\d{2}，)?"#
        let enAsOf = #"^(?:As of \d{1,2} [A-Z][a-z]{2}, )?"#
        // 金额：符号（£ ¥ HK$ … 或三字母码加空格）+ 千分位数字。
        let money = #"(?:[A-Z]{3} |[^\s\d·/:：，。；;]{1,3})\d[\d,]*(?:\.\d+)?"#
        let n = #"\d[\d,]*"#
        return [
            // 欠条 · 点名：「阿明欠你 1 张欠条」「你欠小王 1 张欠条」/ "Ming owes you: 1 IOU"、"you owed Wang: 1 IOU"
            zhAsOf + #"(?:[^。]{1,20}?不欠你的。|你不欠[^。]{1,20}?的。)?((?:你欠[^，。；：（]{1,20}?|[^，。；：（]{1,20}?欠你) "# + n + #" 张欠条)"#,
            enAsOf + #"(?:[^.]{1,40}? (?:doesn't|didn't) owe you\. |[Yy]ou (?:don't|didn't) owe [^.]{1,40}?\. )?((?:[Yy]ou owed? [^:.]{1,40}?|[^:.]{1,40}? owe[sd] you): "# + n + #" IOUs?)"#,
            // 欠条 · 都结清了：「Sam 的欠条都结清了」/ "All square with Sam"
            zhAsOf + #"([^，。；：]{1,20}?的欠条都结清了)"#,
            enAsOf + #"([Aa]ll square with [^:.]{1,40})"#,
            // 欠条 · 合计一边：「4 张欠条」/ "4 IOUs"
            zhAsOf + "(" + n + #" 张欠条)："#,
            enAsOf + "(" + n + #" IOUs?):"#,
            // 欠条 · 两边：「别人欠你 £286.00 · 4 张」/ "Owed to you £286.00 · 4 IOUs"（没人欠你时加粗你欠别人那一截）
            zhAsOf + #"(?:没人欠你钱；)?((?:别人欠你|你欠别人) "# + money + " · " + n + " 张)",
            enAsOf + #"(?:[Nn]obody owe[sd] you; )?((?:[Oo]wed to you|you owed?) "# + money + " · " + n + " IOUs?)",
            // 收回 / 还出：「1 笔」/ "1 payment"
            zhAsOf + "(" + n + #" 笔)："#,
            enAsOf + "(" + n + #" payments?):"#,
            // 报销：「1 张等公司打款」/ "1 claim waiting on Work"
            zhAsOf + "(" + n + #" 张等公司打款)："#,
            enAsOf + "(" + n + #" claims? waiting on Work):"#,
            // 金库：「2 个目标」/ "2 goals"；存取「3 张存取」；进账「3 张」；英文存取 / 进账都是 "3 entries"
            zhAsOf + "(" + n + #" 个目标)："#,
            enAsOf + "(" + n + #" goals?):"#,
            "^(" + n + #" 张存取)："#,
            "^(" + n + #" 张)："#,
            "^(" + n + #" entr(?:y|ies)):"#,
            // 一个目标：「日本机票 £800 / £1,200」/ "Japan flights £800 / £1,200"
            #"^([^：；。·:;]{1,30}? "# + money + " / " + money + ")",
            // 下次工资：「12.20」/ "20 Dec"
            #"^(\d{2}\.\d{2}) · "#,
            #"^(\d{1,2} [A-Z][a-z]{2}) · "#,
            // 钱庄一句话：「金库 £2,150.00」/ "Vault £2,150.00"
            "^((?:金库|Vault) " + money + ") · ",
        ]
    }()

    /// 第一条对得上的式子的第一个捕获组；都对不上 = nil。
    static func bankLead(_ text: String) -> String? {
        let whole = NSRange(text.startIndex..., in: text)
        for p in bankLeadPatterns {
            guard let regex = try? NSRegularExpression(pattern: p),
                  let m = regex.firstMatch(in: text, range: whole), m.numberOfRanges > 1,
                  let r = Range(m.range(at: 1), in: text) else { continue }
            return String(text[r])
        }
        return nil
    }

    /// 追问贴纸里会改东西的那一张（荧光黄）：E7 的「额度改成 £X」「这家店定个额度」（15 屏「额度改成 £150」lime，别的白）。
    static func isActionChip(_ chip: String, lang: String) -> Bool {
        if chip == KeeperCopy.chipSetLimit(lang) { return true }
        return chip.hasPrefix(L("额度改成", "Set limit to", lang))
    }

    // MARK: - 掌柜频道的固定几句（AI 接口批 A3：稿图 15、73–92 的 `chat()` 外壳与 90 空状态）

    /// 页眉的副标题（screens.html `chat()` 的默认 sub；英文照 i18n-en-4.js 第 5 行）。
    /// 稿图 76 / 78 / 88 / 91 / 92 传了 `sub: ''`（只是那几屏摆不下）—— App 里一律印，稿图屏用 `KeeperHomeChrome.hidesSubtitle` 去掉。
    /// - Parameter lapsed: 订阅到期之后（新稿 110 / 129 / 130：「现在用手机自带的 · 没联网」）。
    static func headerSub(lapsed: Bool = false, lang: String) -> String {
        lapsed ? L("现在用手机自带的 · 没联网", "On-device for now · offline", lang)
               : L("问账、记账、改设置都在这儿", "Ask, log, change settings", lang)
    }

    /// 90 屏：会话流是空的时候掌柜那一句（纸白气泡；英文照 i18n-en-4.js 221–222 行；两处加粗）。
    /// 2026-11-17 设计 §3.27 第 8 件：句子后面接「我是 AI，会说错；数以卡上和账本里的为准」（出处 UI-SPEC §3.27「第 8 件」那张表、
    /// i18n-en-11.js「90 掌柜的开场白多一句」）。会话流只在内存里，每次打开掌柜都是空的，所以每次都看得到这一句。
    static func emptyGreeting(lang: String) -> STStripPart {
        // N5 追加：英文照稿图 c50a46f3 改版后的 i18n-en-4.js 221–222 行（原来是「I only say … the rest sits on the card below; …
        // tap the button on the card」，长出一行，把下面六排例句整体往下推）。
        let bold1 = L("要写的，按了卡上的钮才算", "nothing is written until you tap its button", lang)
        let bold2 = L("数以卡上和账本里的为准", "for numbers, trust the cards and the ledger", lang)
        return STStripPart(L("问账、记账、改账、改设置，都是一句话。我只说一两句，东西摆在下面的卡上；\(bold1)。我是 AI，会说错；\(bold2)。",
                             "Ask, log, fix or change a setting in one sentence. I say a line or two; the rest is on the card; \(bold1). I'm an AI and can be wrong; \(bold2).",
                             lang),
                           bold: [bold1, bold2])
    }

    /// 90 屏「可以这样说」的一排：小标签 + 几句例句（点一颗 = 当作你说的一句）。
    struct ExampleRow: Hashable {
        var label: String
        var items: [String]
    }

    /// 90 屏的六排例句（记 / 问 / 看 / 改 / 办 / 为什么；英文标签照 UI-SPEC §12.1：Log / Ask / See / Fix / Do / Why，例句照 i18n-en-4.js）。
    /// N5（稿图 90 改版，c50a46f3）：记 +「AA，小李付的，我欠他 24」、问 +「我还欠谁钱」、办 +「先还小王 100」（英文照 i18n-en-5.js）。
    /// 第三轮（稿图 7b305159）：记 +「晚饭小李付的，我欠他 24」（→ 114，S3 留给合线）、看 +「订阅到哪天」（→ 112，S2b）；英文照 i18n-en-6.js 的 `egp::`。
    /// 英文照英文稿 90（i18n-en-4.js / i18n-en-5.js 的 `egp::` 那几条，c50a46f3 改短了五句）；每一句点下去走到哪，N5-NOTES「追加一轮」逐句列了。
    /// 例句里的数是例句，不是账上的数。中文那一侧照稿留「Nando’s」的弯撇号（中文稿本来就是全角的样子）；英文用直撇号
    /// （弯的在打包的 Noto Sans SC 里画成全角，实拍撑开一个字宽 —— 原来开场白那句踩过）。掌柜条收到句子会先统一成直引号。
    static func exampleRows(lang: String) -> [ExampleRow] {
        [ExampleRow(label: L("记", "Log", lang),
                    items: [L("星巴克 32", "Starbucks 32", lang), L("Nando’s 96 四个人 AA", "Nando's 96 split four ways", lang),
                            L("AA，小李付的，我欠他 24", "Split, Li paid, I owe 24", lang),     // N5：稿图 90 改版（i18n-en-5）
                            L("晚饭小李付的，我欠他 24", "I owe Li 24", lang)]),              // S3 留的、S4 合线时加：稿图 90 → 114（i18n-en-6 `egp::`）
         ExampleRow(label: L("问", "Ask", lang),
                    items: [L("这个月咖啡喝了多少", "How much coffee this month", lang),
                            L("今年的 Tesco 都列出来", "All of this year's Tesco", lang),
                            L("8 号那天买了什么", "What did I buy on the 8th", lang),
                            L("谁还欠我钱", "Who owes me", lang),
                            L("我还欠谁钱", "Who do I owe", lang)]),
         ExampleRow(label: L("看", "See", lang),
                    items: [L("上个月的月结单", "Last month's statement", lang), L("钱主要花在哪几类", "Where most money goes", lang),
                            L("订阅到哪天", "My subscription", lang)]),          // 第三轮 S2b：稿图 90 改版（i18n-en-6 `egp::订阅到哪天`）→ 112
         ExampleRow(label: L("改", "Fix", lang),
                    items: [L("把星巴克那笔删了", "Delete the Starbucks one", lang),
                            L("这个月 Tesco 都改成日用", "This month's Tesco → Grocery", lang),
                            L("撤销", "Undo", lang),
                            L("咖啡额度改成 150", "Set coffee limit to 150", lang)]),
         ExampleRow(label: L("办", "Do", lang),
                    items: [L("帮我收摊", "Close up for me", lang), L("开一家宠物店", "Open a pet shop", lang),
                            L("先还小王 100", "Pay Wang back 100", lang),
                            L("固定账单在哪改", "Where are fixed bills", lang)]),
         ExampleRow(label: L("为什么", "Why", lang),
                    items: [L("半夜 1 点记的账算哪天", "1 am receipt: which day", lang),   // 第三轮 S4：新稿 90（F1-5；i18n-en-7 `egp::`），原来「半夜记的账为什么算昨天」
                            L("这个月为什么比上月多", "Why is this month higher", lang)])]
    }

    /// 没有掌柜引擎时页顶的纸条（简报：「掌柜不在 · 点店面进店，手记一样算」）。AI 接口批起只在**没有引擎**时摆
    /// （掌柜条的判据改成「有引擎就亮」，规则先走，契约 docs/v7/ai/AI-CONTRACTS.md §0.2）。
    static func outNote(lang: String) -> String {
        L("掌柜不在 · 点店面进店，手记一样算", "The Keeper is out · tap a shop to enter, logging by hand counts the same", lang)
    }

    /// 问题卡的小字「YOU · 14:06」（两种语言都是 YOU，照 15 屏 / png-en）。
    static func youLine(_ date: Date) -> String { "YOU · \(clock(date))" }

    // MARK: - 返回头

    /// 返回头左边的字 = 栈里上一页的名字；栈底就写频道名（15 屏的「掌柜」）。
    /// `path` 是当前频道的栈（含这一页本身，在最后）。
    static func backLabel(path: [STRoute], channel: STChannel, lang: String) -> String {
        let previous = path.dropLast().last
        switch previous {
        case .settings?: return L("设置", "Settings", lang)
        case .history?: return L("回执", "History", lang)
        case .rules?: return L("掌柜的规则", "Keeper's rules", lang)
        case .newShop?: return L("开新店", "New shop", lang)
        case .receipt?: return L("小票", "Receipt", lang)
        case .shop?: return L("店", "Shop", lang)
        case .shops?: return L("店的管理", "Shops", lang)
        case .help?: return L("说明", "Help", lang)          // 89 帮助页点「相关」进下一节（A3）
        case nil: return channel.title(english: !lang.hasPrefix("zh"))
        default: return L("返回", "Back", lang)
        }
    }
}
