//
//  OnboardingCopy.swift
//  finance · v7 屏幕组 U11（新手引导 53 / 54 / 55 / 56）—— 全部文案（纯函数，单测钉中英）
//
//  中文照 screens.html 的 `53-ob-start` / `54-ob-say` / `55-ob-close` / `56-ob-power` 四段，英文照 mockups/i18n-en-3.js
//  「53–56 新手引导」那一节（键是中文原文、数字归一成 #）。英文一律直引号（UI-SPEC §12.1：中日文字体里的弯引号是全角）。
//  词典里没有的几句（55「刚记的 · …亮了」、55 底部「下一步」、SAMPLE、币种弹层、导入备份的两张弹层）是我补的，标在各函数上。
//  「22:00」一律从 `DayCloseEngine.closeHour` 拼（收摊时刻只有一个真相）；「星巴克 32」「电力 1200」「星巴克 4.6」是稿里的例句，不是数据。
//

import Foundation

enum OnboardingCopy {

    // MARK: - 共用

    /// 「22:00」（收摊提醒的时刻，`DayCloseEngine.closeHour`）。
    static var closeTime: String { String(format: "%02d:00", DayCloseEngine.closeHour) }

    /// 每一步顶上那条的标题（稿：guide(1, 4, '开街') …；英文 i18n-en-3「开街 / 记第一笔 / 晚上收摊 / 要不要通电」）。
    static func guideTitle(_ step: OnboardingStep, lang: String = AppLanguage.current) -> String {
        switch step {
        case .start: return L("开街", "Open your street", lang)
        case .say: return L("记第一笔", "First receipt", lang)
        case .close: return L("晚上收摊", "Closing up", lang)
        case .power: return L("要不要通电", "Power on?", lang)
        }
    }

    // MARK: - 53 开街

    /// 大标题（`\n` = 稿里的 `<br>`）+ 荧光黄的那个字。
    static func startTitle(lang: String = AppLanguage.current) -> (text: String, bold: [String]) {
        (L("你的钱\n是一条街", "Your money\nis a street", lang), [L("街", "street", lang)])
    }

    static func startLead(lang: String = AppLanguage.current) -> String {
        L("记一笔就是进店付款，打一张小票。今天来过的店亮灯，晚上收摊整条街亮。不用设预算、不用建分类，先记就行。",
          "Logging a receipt is paying in a shop. Shops you visited today light up; close up at night and the whole street lights. No budget to set, no categories to build. Just log.",
          lang)
    }

    /// 三条「怎么玩」：图标 · 粗体 · 小字（稿 `.steps`）。
    static func startSteps(lang: String = AppLanguage.current) -> [(icon: String, title: String, sub: String)] {
        let t = closeTime
        return [
            ("store", L("记一笔 = 进店打小票", "Log = pay in a shop", lang),
             L("点招牌，或者跟掌柜说一句「星巴克 32」· +1 章", "Tap a sign, or tell the Keeper \"Starbucks 32\" · +1 stamp", lang)),
            ("moon", L("晚上收摊 = 打日结单", "Close up at night = day close", lang),
             L("\(t) 提醒 · 没花钱也收摊 · +1 封", "\(t) reminder · even on a no-spend day · +1 seal", lang)),
            ("bolt", L("想规划再通电", "Power on when you want to plan", lang),
             L("说一句「这个月电力 1200」· 不说就只看花了多少", "Say \"power 1200 this month\" · or don't, and just watch", lang)),
        ]
    }

    static func currencyKicker(lang: String = AppLanguage.current) -> String {
        L("CURRENCY · 主街的币种", "CURRENCY · MAIN STREET", lang)
    }

    static func moreChip(lang: String = AppLanguage.current) -> String { L("更多", "more", lang) }

    static func currencyNote(lang: String = AppLanguage.current) -> String {
        L("以后出国再加别的币种，各自一条街，永远不相加。语言跟系统走，设置里能改。",
          "Add other currencies when you travel; each gets its own street, never summed. Language follows the system; change it in Settings.",
          lang)
    }

    /// 「换过手机？导入备份 · CSV / JSON」三段（中间那段可点）。
    static func importLink(lang: String = AppLanguage.current) -> (prefix: String, link: String, suffix: String) {
        (L("换过手机？", "New phone? ", lang), L("导入备份", "Import a backup", lang), " · CSV / JSON")
    }

    /// 底部大钮「开街 · 英镑街」/「Open · £ street」。
    static func openButton(_ code: String, lang: String = AppLanguage.current) -> String {
        L("开街 · \(currencyName(code, lang: "zh-Hans"))街", "Open · \(symbol(code)) street", lang)
    }

    // MARK: - 币种的叫法

    /// 符号（去掉 `StreetMoney.symbol` 给 CHF 留的尾空格）。
    static func symbol(_ code: String) -> String {
        StreetMoney.symbol(code).trimmingCharacters(in: .whitespaces)
    }

    /// 币种的名字：U1 的街名表（英镑 / Pound、日元 / Yen …，与胶囊、牌子同一份）；表外的用系统的币种名（「瑞典克朗」/ "Swedish Krona"）。
    static func currencyName(_ code: String, lang: String = AppLanguage.current) -> String {
        let c = StreetMoney.normalized(code)
        let known = StreetCopy.currencyName(c)
        if known.zh != c { return L(zh: known.zh, en: known.en, lang) }
        let locale = Locale(identifier: lang.hasPrefix("zh") ? "zh_Hans" : "en_GB")
        return locale.localizedString(forCurrencyCode: c) ?? c
    }

    /// 一枚币种芯片：「£ GBP · 英镑」（选中的带名字）/「€ EUR」；符号本身就是几个字母的（HK$、CHF）只写符号（稿：「HK$」）。
    static func chipTitle(_ code: String, selected: Bool, lang: String = AppLanguage.current) -> String {
        let sym = symbol(code)
        let c = StreetMoney.normalized(code)
        let head = sym.count <= 1 ? "\(sym) \(c)" : sym
        return selected ? "\(head) · \(currencyName(c, lang: lang))" : head
    }

    // MARK: - 54 记第一笔

    /// 今天块底下两句（稿：capL「记一张小票，那家店的灯就亮」/ capR「不用设任何东西」）。
    static func sayCaps(lang: String = AppLanguage.current) -> (String, String) {
        (L("记一张小票，那家店的灯就亮", "Log a receipt and that shop lights up", lang),
         L("不用设任何东西", "nothing to set up", lang))
    }

    /// 气泡 ①（指着街）。
    static func sayBubbleShop(lang: String = AppLanguage.current) -> (text: String, bold: [String]) {
        (L("点一块招牌进店，自己填金额。房子、订阅这两家想设再设。",
           "Tap a sign to enter the shop and type the amount yourself. Home and Subs can wait.", lang),
         [L("招牌", "sign", lang)])
    }

    /// 气泡 ②（指着掌柜条）。
    static func sayBubbleKeeper(lang: String = AppLanguage.current) -> (text: String, bold: [String]) {
        (L("或者在这儿跟掌柜说一句「星巴克 4.6」——店和时间它填，你看一眼就付。",
           "Or tell the Keeper \"Starbucks 4.6\" here: it fills in shop and time, you check and pay.", lang),
         [L("跟掌柜说一句", "tell the Keeper", lang)])
    }

    /// 第 2 步替你打在掌柜条里的那句（稿 54：`aibar({ text: '星巴克 4.6' })`）。
    static func sayExample(lang: String = AppLanguage.current) -> String {
        L("星巴克 4.6", "Starbucks 4.6", lang)
    }

    // MARK: - 55 收摊

    /// 今天块左下：第一张「第一张 · 咖啡铺亮了」（稿）；今天不止一张（再看一遍的人）「刚记的 · 咖啡铺亮了」（我补的）；
    /// 今天一张都没有（点气泡跳过来的）就还是第 2 步那句。`shop` 是那张小票的店（规范名）。
    static func closeCapLeft(count: Int, shop: String?, lang: String = AppLanguage.current) -> String {
        guard count > 0, let shop else { return sayCaps(lang: lang).0 }
        let zhName = ReceiptCopy.shopLabel(canonical: shop, lang: "zh-Hans")
        let enName = ShopNaming.displayName(canonical: shop, lang: "en")
        if count == 1 { return L(zh: "第一张 · \(zhName)亮了", en: "First receipt · \(enName) lit up", lang) }
        return L(zh: "刚记的 · \(zhName)亮了", en: "Just logged · \(enName) lit up", lang)
    }

    /// 今天块右下「22:00–24:00 这儿多一个大钮」（收摊大钮只在 22:00–24:00 亮，RULINGS F1-2；字照稿图 0a10f38d 的 55、英文 i18n-en-7.js）。
    static func closeCapRight(lang: String = AppLanguage.current) -> String {
        L("\(closeTime)–24:00 这儿多一个大钮", "\(closeTime)–24:00: a big button shows here", lang)
    }

    /// 气泡 ③（文档流里，指着大钮）。加粗的词按出现顺序给（`STRich.runs` 顺着找）。
    static func closeBubble(lang: String = AppLanguage.current) -> (text: String, bold: [String]) {
        let t = closeTime
        return (L("每晚 \(t) 我提醒你收摊：打一张日结单，整条街亮，+1 封。没花钱也收摊，封一样多；忘了第二天补也算。",
                  "Every night at \(t) I remind you to Close up: print a day close, the whole street lights up, +1 seal. Close up even if you spent nothing, same seal; forgot? Close it the next day, it still counts.",
                  lang),
                lang.hasPrefix("zh") ? [t, "收摊", "没花钱也收摊"] : [t, "Close up", "Close up even if you spent nothing"])
    }

    /// 开关那一行（稿：`li({ lab: '22:00 收摊提醒', small: '每天一条 · 当天收过就不发 · 设置里能改时间', sw: true })`）。
    static func reminderRow(lang: String = AppLanguage.current) -> (label: String, small: String) {
        (L("\(closeTime) 收摊提醒", "\(closeTime) closing reminder", lang),
         L("每天一条 · 当天收过就不发 · 设置里能改时间", "One a day · skipped once you've closed · change the time in Settings", lang))
    }

    /// 底部「下一步」（简报；稿里底下是掌柜条，所以它排在页尾、要往下滚一点。我补的英文）。
    static func next(lang: String = AppLanguage.current) -> String { L("下一步", "Next", lang) }

    /// 示例日结单上的灰字（简报「灰字 SAMPLE」；中英都写英文，同 DAILY CLOSE / SEALED 的口径）。
    /// 接在单子底下那行灰字（#555 的 meta）左边那句后面：不另起一行 —— 稿 55 的单子下面紧跟着开关，多一行就把开关挤到掌柜条底下了（实拍）。
    static let sampleMark = "SAMPLE"

    /// 示例日结单的几行（口径同 U1 `DayCloseSlip`：小票 / 去了 / 写了一句的 / 补记的；稿 55 没有「走了」「最大一张」「电力」）。
    static func sampleLines(count: Int, money: String, went: [String], noted: Int, noteStamps: Int, late: Int,
                            lang: String = AppLanguage.current) -> [(String, String)] {
        var out: [(String, String)] = [(L("小票", "Receipts", lang), L("\(count) 张 · \(money)", "\(count) · \(money)", lang))]
        if !went.isEmpty { out.append((L("去了", "Went to", lang), went.joined(separator: " · "))) }
        out.append((L("写了一句的", "With a note", lang),
                    noteStamps > 0
                        ? L("\(noted) 张 · 多盖 \(noteStamps) 个章",
                            "\(StreetDates.plural(noted, "receipt")) · +\(StreetDates.plural(noteStamps, "stamp"))", lang)
                        : L("\(noted) 张", StreetDates.plural(noted, "receipt"), lang)))
        out.append((L("补记的", "Logged late", lang), L("\(late) 张", StreetDates.plural(late, "receipt"), lang)))
        return out
    }

    /// 「第 1 封」/「Seal no. 1」；「明天 22:00 再来」（示例 = 今晚收摊之后的样子）。示例的那张左边接「 · SAMPLE」。
    static func sampleMeta(sealNo: Int, isSample: Bool = false, lang: String = AppLanguage.current) -> (String, String) {
        let seal = L("第 \(sealNo) 封", "Seal no. \(sealNo)", lang)
        return (isSample ? "\(seal) · \(sampleMark)" : seal,
                L("明天 \(closeTime) 再来", "See you tomorrow at \(closeTime)", lang))
    }

    // MARK: - 56 要不要通电

    static func powerTitle(lang: String = AppLanguage.current) -> (text: String, bold: [String]) {
        (L("想规划着花？\n可选", "Want to plan?\nOptional", lang), [L("可选", "Optional", lang)])
    }

    static func powerLead(lang: String = AppLanguage.current) -> String {
        L("两种人同一条街。设了本月电力，街上就通电：多一条电力、招牌上写剩多少，都是钱数。不设就只看今天几张、本月多少。记账、收摊、章封两边一模一样。",
          "Same street for both kinds of people. Set monthly power and the street powers on: a power bar, and \"left\" on each sign, all in money. Don't, and you just see today's receipts and this month's total. Logging, closing up, stamps and seals are identical.",
          lang)
    }

    static func watchChoice(lang: String = AppLanguage.current) -> (title: String, sub: String) {
        (L("先看看 · 什么都不设", "Just watch · set nothing", lang),
         L("今天几张 · 本月多少 · 比上月同期多多少 · 想设随时说一句", "Today's receipts · this month · vs last month · say the word any time", lang))
    }

    static func powerChoice(lang: String = AppLanguage.current) -> (title: String, sub: String) {
        (L("设本月电力", "Set monthly power", lang),
         L("给这个月定一个数（不含房租订阅）· 月底守住了月结单盖「守」章 · 没守住什么都不扣",
           "Pick a figure for the month (rent and subs excluded) · hold it and the statement gets a HELD seal · miss it and nothing is taken", lang))
    }

    static func powerNote(lang: String = AppLanguage.current) -> String {
        L("掌柜永远不替你定「少花钱」的目标；电力用完街只是暗一下，章一个不扣。",
          "The Keeper never sets a \"spend less\" goal for you; when power runs out the street just dims, no stamps lost.", lang)
    }

    static func previewKicker(lang: String = AppLanguage.current) -> String {
        L("PREVIEW · 通电之后街上多这一条", "PREVIEW · WHAT THE STREET GETS", lang)
    }

    /// 示例电力条的标签（稿：「刚通电」）。
    static func justOn(lang: String = AppLanguage.current) -> String { L("刚通电", "Just on", lang) }

    static func moneyNote(lang: String = AppLanguage.current) -> String {
        L("全是钱数：剩多少、还有几天、每天还能花多少。没有百分比，没有「超支」。",
          "All in money: what's left, days to go, per day. No percentages, no \"overspent\".", lang)
    }

    static func finishButton(lang: String = AppLanguage.current) -> String {
        L("开始记 · 进街区", "Start logging · to the street", lang)
    }

    /// 56 的钮（第一次打开、没订阅的人）：四步走完到订阅页（99）。新稿 383eaeea「下一步 · 掌柜联网」（原来「下一步 · 订阅」）。
    static func subscribeNextButton(lang: String = AppLanguage.current) -> String {
        L("下一步 · 掌柜联网", "Next · Keeper online", lang)
    }

    /// 56 的钮（设置里「再看一遍」开的那一趟，RULINGS F10-75）：走完回设置。中文是 UI-SPEC 56 的原字（稿图没画这一种）；
    /// 英文稿里没有这一句（i18n-en-6 / 7 都没有），是 S4 新写的。
    static func replayDoneButton(lang: String = AppLanguage.current) -> String {
        L("看完了", "All done", lang)
    }

    // MARK: - 53 的两张弹层（我补的：U7 的主币种弹层没合进来，简报「没合进来就自己做一个最小的」；导入备份的出错 / 确认）

    static func currencySheet(lang: String = AppLanguage.current) -> (title: String, sub: String, search: String, cancel: String, empty: String) {
        (L("主街的币种", "Main street currency", lang),
         L("别的币种以后各自一条街，永远不相加", "Other currencies get their own streets later, never summed", lang),
         L("搜币种：代码或名字", "Search: code or name", lang),
         L("算了", "Cancel", lang),
         L("没找到这个币种", "No currency matches", lang))
    }

    static func importFailed(lang: String = AppLanguage.current) -> (title: String, retry: String, ok: String) {
        (L("没导进来", "Not imported", lang), L("换一个文件", "Pick another file", lang), L("好", "OK", lang))
    }

    /// 手机上已经有账时导入要先问（恢复 = 清空再导入，回不去）。
    static func importReplace(phoneReceipts: Int, backupReceipts: Int, backupShops: Int,
                              lang: String = AppLanguage.current) -> (title: String, sub: String, cancel: String, replace: String) {
        (L("用这份备份换掉手机上的账？", "Replace the books on this phone?", lang),
         L("手机上现在有 \(phoneReceipts) 张小票；导入后换成备份里的 \(backupReceipts) 张小票、\(backupShops) 家店。换了就回不去。",
           "This phone has \(StreetDates.plural(phoneReceipts, "receipt")) now. Importing replaces them with the backup's \(StreetDates.plural(backupReceipts, "receipt")) and \(StreetDates.plural(backupShops, "shop")). This can't be undone.",
           lang),
         L("算了", "Cancel", lang),
         L("换掉", "Replace", lang))
    }
}
