//
//  KeeperCopy.swift
//  finance · v7 掌柜（P1-E7）
//
//  掌柜说的每一句话（模板拼接，用户决策 11：数字句全模板，模型只做解析）。中文原文照 screens.html，
//  英文照 i18n-en-*.js 的词典与 UI-SPEC §12.1 的叫法（Street / Keeper / receipt / stamp / power / limit / Bank /
//  IOU / Vault / Shoebox / Warranties / Split / Claim）。数字一律从库里算好传进来，这里只负责摆。
//  风格：短句、事实、不说教（UI-SPEC §3.7）；⛔ 没有百分比。
//
//  金额格式 `KeeperMoney` 是契约 §6 `STMoney`（设计层 `finance/V7/Design/STFormat.swift`）的薄转调（K1 起；E7-NOTES ⑤、
//  D2-NOTES ⑤-8）。⚠️ 只许这边转调那边，⛔ 反过来（`STFormat.swift` 文件头）。
//

import Foundation

// MARK: - 金额（= 设计层 `STMoney`，输出一个字没变：`STFormatTests` 钉着二者逐字相同，K1 的 `KeeperWordsTests` 对拍原实现）

enum KeeperMoney {

    /// 币种符号（稿里出现过的几种 + 常见几种；其余印三字母码加空格）= `STMoney.symbol`。
    static func symbol(_ code: String) -> String { STMoney.symbol(code) }

    /// `exact(49.5, "GBP") → "£49.50"`；`exact(1180, "JPY") → "¥1,180"` = `STMoney.exact`。
    static func exact(_ value: Double, _ code: String) -> String { STMoney.exact(value, code) }

    /// `whole(2097.79, "GBP") → "£2,098"`（店面、月总额、电力用整数）= `STMoney.whole`。
    static func whole(_ value: Double, _ code: String) -> String { STMoney.whole(value, code) }

    /// 只要数不要符号：`plain(1200) → "1,200"`（取绝对值、四舍五入到整数，千分位 = `STMoney.grouped`）。
    /// `grouped` 收 Int；万一不是有限数或超出 Int（`Int(exactly:)` 给 nil），交给 `STMoney.bare` 按 0 位小数印
    /// （日元的位数是 0，同一个格式器），⛔ 不崩 —— 两支的输出都与转调前逐字相同（`KeeperWordsTests` 连 NaN、1e19 一起对拍）。
    static func plain(_ value: Double) -> String {
        let rounded = abs(value).rounded()
        if let n = Int(exactly: rounded) { return STMoney.grouped(n) }
        return STMoney.bare(rounded, "JPY")
    }

    /// `signed(86, "GBP") → "+£86"`；负数 `−£6` = `STMoney.signed`。
    static func signed(_ value: Double, _ code: String, whole useWhole: Bool = true) -> String {
        STMoney.signed(value, code, whole: useWhole)
    }

    /// 句子里带正负号的钱（43 屏那句「净存 +£450.00」）：正负号和货币符号中间垫一个词连接符（U+2060，不占宽）。
    /// 「+」「−」「£」按 UAX #14 都是 PR，两者之间是合法断点 —— K1 在 402pt 实拍里见过「净存 +」「£150.00」被拆成两行。
    /// 大数字（`KeeperAnswer.big`）单独一行、不折行，照旧用 `signed`。
    static func signedInProse(_ value: Double, _ code: String, whole useWhole: Bool = true) -> String {
        let s = signed(value, code, whole: useWhole)
        return String(s.prefix(1)) + "\u{2060}" + String(s.dropFirst())
    }
}

// MARK: - 文案

enum KeeperCopy {

    static func zh(_ lang: String) -> Bool { lang.hasPrefix("zh") }

    // MARK: 固定的几句

    static func emptyPrompt(_ lang: String) -> String {
        L("说一句试试，比如「咖啡 32」。", "Say something, like \"Coffee 32\".", lang)
    }

    /// UI-SPEC §8「出错」。
    static func paperJam(_ lang: String) -> String {
        L("出票口卡纸了，再来一次", "Paper jam, try again", lang)
    }

    /// UI-SPEC §3.1 第 5 点：模型不可用时掌柜条的灰字（UI 用；`.unavailable` 本身不带字）。
    static func unavailableBar(_ lang: String) -> String {
        L("掌柜不在，点店面进店", "Keeper's out. Tap a shop to enter", lang)
    }

    static func outOfScope(_ lang: String) -> String {
        L("这个我管不了。记一笔、问账、改账都行。", "Not one for me. I can log, look up and fix receipts.", lang)
    }

    /// 题 529 A（所有者 2026-12-18「都按推荐」，原文一个字不改）：没联网时「别人替你付」的句子（「小王帮我垫了 24」）答这一句，不再说「这句要联网才答得了」。
    static func paidByOther(_ lang: String) -> String {
        L("别人替你付的，在钱庄 · 借还记一张欠条，选「AA 一顿饭」，谁付的选「别人付的」。",
          "Log what someone paid for you in Bank · IOUs: start a New IOU, pick Split a meal, then set Paid by to someone else.",
          lang)
    }

    static func teach(_ lang: String) -> String {
        L("说「咖啡 32」就记一笔；问「这个月咖啡多少」我算给你看；我改过的都在回执里，能撤销。",
          "Say \"Coffee 32\" to log one; ask \"how much coffee this month\" and I'll add it up. Everything I change is in History and can be undone.",
          lang)
    }

    static func languageSwitch(_ lang: String) -> String {
        L("语言跟着系统走，只有中文和英文。", "Language follows your phone: Chinese or English.", lang)
    }

    /// 1.0 有、v7 砍掉的设置（简报补充 1：「这个 v7 没有」风格，⛔ 不说教、⛔ 不把内部代号说出口）。
    static func cutFeature(_ lang: String) -> String {
        L("这个现在没有了。", "That one isn't here any more.", lang)
    }

    static func elsewhere(_ place: KeeperRules.Elsewhere, _ lang: String) -> String {
        switch place {
        case .vault:        return L("存钱目标在钱庄 · 金库里设。", "Savings goals live in Bank · Vault.", lang)
        case .billingDay:   return L("结账日在设置 · 结账日里改。", "Change it under Settings · Month starts on.", lang)
        case .homeCurrency: return L("主币种在设置里改。", "Change your main currency in Settings.", lang)
        case .shops:        return L("开店、改名、合并、关店在设置 · 店的管理里。", "Open, rename, merge or close shops under Settings · Shops.", lang)
        case .rules:        return L("规则在设置 · 掌柜的规则里改。", "Edit rules under Settings · Keeper's rules.", lang)
        case .bills:        return L("固定账单在设置 · 固定账单里加和改。", "Add or change fixed bills under Settings · Fixed bills.", lang)
        case .export:       return L("导出在设置 · 导出 / 备份；报税的小票在账本 · 鞋盒。", "Export is under Settings · Export / backup; tax receipts are in Ledger · Shoebox.", lang)
        case .restore:      return L("恢复备份在设置 · 从备份恢复。", "Restore a backup in Settings · Restore from backup.", lang)
        case .history:      return L("我改过的都在回执里，每条都能撤销。", "Everything I changed is in History; each one can be undone.", lang)
        case .settings:     return L("设置在掌柜页右上角的齿轮里。", "Settings are behind the gear on the Keeper page.", lang)
        }
    }

    static func futureDate(_ lang: String) -> String {
        L("还没发生的先不记，到那天再说一声。", "Not happened yet. Tell me on the day.", lang)
    }

    static func draftDropped(_ lang: String) -> String {
        L("好，这张不记了。", "OK, dropped that one.", lang)
    }

    /// 掌柜刚问了一句（还给谁的？/ 多少钱？/ 几个人分？/ 哪家店？/ 记还是问？），你说「算了」（第四轮 W1b）：那一问作废，什么都没记。
    static func askDropped(_ lang: String) -> String {
        L("好，那就算了。", "OK, never mind.", lang)
    }

    /// 草稿卡已经付过了，用户接着说「算了」（FX-A · R1-13）：⛔ 不说「不记了」（那是假话），照实说记上了、怎么撤。
    static func alreadyLogged(_ lang: String) -> String {
        L("那一张已经记上了；要撤回就说「撤销」。", "That one's already logged; say \"undo\" to take it back.", lang)
    }

    static func unwired(_ lang: String) -> String {
        L("这件事在设置里改。", "Change that one in Settings.", lang)
    }

    static func noPower(_ lang: String) -> String {
        L("这个月没设电力，只看花了多少。说「这个月电力 1200」就通电。",
          "No monthly power set, just watching. Say \"power 1200 this month\" to switch it on.", lang)
    }

    /// 「刚才那笔」指不到时（第五批 W16 · RULINGS H5-109 第一样）：「刚才那笔」只认今天记下、还在账上的主小票（`KeeperLastReceipt`，H5-110 ⑧），
    /// 改前「还没记过哪一张」—— 一本记了几十张的账也这么说，字面不属实。
    static func noLastReceipt(_ lang: String) -> String {
        L("今天还没记过。你说的是哪家店的那张？", "Nothing logged today yet. Which shop was it?", lang)
    }

    /// 没联网时一句话里两笔、点了其中一颗贴纸（第五批 W16 · RULINGS H5-110 ②）：草稿卡那句话后面接这一句，请用户把另一笔再说一次。
    /// 英文不用 "again"：掌柜的话过 `KeeperWords.sanitize`，"again" 会被删掉（「Say the other one again」实测出来是「Say the other one」）。
    static func sayTheOtherAgain(_ lang: String) -> String {
        L("另一笔再说一次，我再记。", "Tell me the other one too and I'll log it.", lang)
    }

    /// 没联网时只写了 ¥（第五批 W16 · RULINGS H5-110 ③）：照稿图 85「1180 是日元还是英镑？」那一问的写法问日元还是人民币，两颗贴纸照 85 的「¥ 日元」。
    /// `amount` = 句里那个数照原样印（85 印的是「1180」，不带符号）；读不出就不带数。
    static func yenOrYuan(amount: String?, _ lang: String) -> (question: String, chips: [String]) {
        let q = amount.map { L("\($0) 是日元还是人民币？", "Is \($0) yen or yuan?", lang) } ?? L("是日元还是人民币？", "Yen or yuan?", lang)
        return (q, [L("¥ 日元", "¥ Yen", lang), L("¥ 人民币", "¥ Yuan", lang)])
    }

    static func noSuchShop(_ lang: String) -> String {
        L("没认出是哪家店。说店名，比如「咖啡额度 120」。", "Couldn't tell which shop. Name it, like \"Coffee limit 120\".", lang)
    }

    static func noIOU(_ who: String?, _ lang: String) -> String {
        if let who, !who.isEmpty {
            return L("钱庄里没有跟\(who)的欠条。要记一张新的，说「借给\(who) 200」。",
                     "No IOU with \(who) in the Bank. To log a new one, say \"lent \(who) 200\".", lang)
        }
        return L("钱庄里没有没还完的欠条。", "No open IOUs in the Bank.", lang)
    }

    // MARK: 追问

    static func unclear(_ lang: String) -> (question: String, chips: [String]) {
        (L("记一笔，还是问一下？", "Log it, or look it up?", lang),
         [L("记一笔", "Log it", lang), L("问一下", "Look it up", lang), L("改一张", "Fix one", lang)])
    }

    static func howMuch(_ lang: String) -> String { L("多少钱？", "How much?", lang) }

    static func whichDay(_ lang: String) -> (question: String, chips: [String]) {
        (L("哪一天的？", "Which day?", lang), [L("今天", "Today", lang), L("昨天", "Yesterday", lang)])
    }

    static func multipleAmounts(_ values: [Double], code: String, _ lang: String) -> (question: String, chips: [String]) {
        (L("一句里有好几个数，这一张是多少？", "A few numbers there. Which one is this receipt?", lang),
         values.prefix(4).map { KeeperMoney.exact($0, code) })
    }

    static func howManyPeople(_ lang: String) -> (question: String, chips: [String]) {
        (L("几个人分？", "Split between how many?", lang),
         [L("2 个人", "2 people", lang), L("3 个人", "3 people", lang), L("4 个人", "4 people", lang)])
    }

    static func repaidWho(_ names: [String], _ lang: String) -> (question: String, chips: [String]) {
        (L("还给谁的？", "Paid back to whom?", lang), Array(names.prefix(4)))
    }

    static func gotBackWho(_ names: [String], _ lang: String) -> (question: String, chips: [String]) {
        (L("谁还的？", "Who paid you back?", lang), Array(names.prefix(4)))
    }

    static func whichShop(_ names: [String], _ lang: String) -> (question: String, chips: [String]) {
        (L("哪家店？", "Which shop?", lang), Array(names.prefix(5)))
    }

    // MARK: 店名与日子

    /// 「咖啡铺」/ "Coffee"（UI-SPEC：中文店名带「铺」；英文是店名本身）。
    static func shopLabel(_ display: String, _ lang: String) -> String {
        zh(lang) ? (display.hasSuffix("铺") ? display : display + "铺") : display
    }

    /// 「11.23」/ "23 Nov"。英文 = `STDates.monthDay`（K1 起转调）；中文不补零（「11.2」），设计层没有这一种，照旧自己拼。
    static func shortDate(_ date: Date, _ lang: String) -> String {
        guard zh(lang) else { return STDates.monthDay(date, lang: lang) }
        let c = StreetClock.calendar.dateComponents([.month, .day], from: date)
        return "\(c.month ?? 0).\(c.day ?? 0)"
    }

    /// 「2027.01.14」/ "14 Jan 2027"。
    static func fullDate(_ date: Date, _ lang: String) -> String {
        let c = StreetClock.calendar.dateComponents([.year, .month, .day], from: date)
        if zh(lang) { return String(format: "%04d.%02d.%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0) }
        return "\(c.day ?? 0) \(monthAbbr(c.month ?? 1)) \(c.year ?? 0)"
    }

    /// "Nov" = `STDates.month(_:lang:)` 的英文那支（K1 起转调）。
    static func monthAbbr(_ m: Int) -> String {
        STDates.month(m, lang: "en")
    }

    /// 「今天 / 昨天 / 前天 / 11.20」。
    static func relativeDay(_ date: Date, now: Date, _ lang: String) -> String {
        let cal = StreetClock.calendar
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: now)).day ?? 99
        switch days {
        case 0: return L("今天", "today", lang)
        case 1: return L("昨天", "yesterday", lang)
        case 2: return L("前天", "two days ago", lang)
        default: return shortDate(date, lang)
        }
    }

    static func zhNumeral(_ n: Int) -> String {
        let t = ["零", "一", "两", "三", "四", "五", "六", "七", "八", "九", "十"]
        return (0...10).contains(n) ? t[n] : String(n)
    }

    static func enNumeral(_ n: Int) -> String {
        let t = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        return (0...10).contains(n) ? t[n] : String(n)
    }

    static func receipts(_ n: Int, _ lang: String) -> String {
        zh(lang) ? "\(n) 张小票" : (n == 1 ? "1 receipt" : "\(n) receipts")
    }

    static func visits(_ n: Int, _ lang: String) -> String {
        zh(lang) ? "\(n) 次" : (n == 1 ? "1 visit" : "\(n) visits")
    }

    // MARK: 07 掌柜带路（草稿那一句）

    /// 店认出来了：「「星巴克 32」—— 带你去咖啡铺，店名和时间我填好了，看一眼就付。咖啡铺本月 £42 · 9 次，上次是今天。」
    static func draftLine(utterance: String, shop: String?, facts: KeeperFacts.ShopMonth?, code: String,
                          now: Date, _ lang: String) -> String {
        guard let shop else {
            // 07 屏的状态：没认出店 → 「金额我填了，店你选」。
            return L("金额我填了，店你选。", "Amount's in; you pick the shop.", lang)
        }
        let label = shopLabel(shop, lang)
        var line = L("「\(utterance)」—— 带你去\(label)，店名和时间我填好了，看一眼就付。",
                     "\"\(utterance)\": taking you to the \(shop) shop. Name and time are filled in; check and pay.", lang)
        if let facts, facts.visits > 0 {
            let last = facts.lastDate.map { relativeDay($0, now: now, lang) }
            line += zh(lang)
                ? "\(label)本月 \(KeeperMoney.whole(facts.total, code)) · \(facts.visits) 次" + (last.map { "，上次是\($0)" } ?? "") + "。"
                : " \(shop) this month \(KeeperMoney.whole(facts.total, code)) · \(visits(facts.visits, lang))" + (last.map { ", last one \($0)" } ?? "") + "."
        }
        return line
    }

    /// 18 屏：「「Nando's 96，四个人 AA」—— 一共 £96，你的那份 £24 记进吃饭铺，电力也只扣 £24；另外三份记成 3 张欠条放进钱庄，谁还了点一下。」
    static func aaLine(utterance: String, aa: AASplitDraft, shop: String?, code: String, powerOn: Bool, _ lang: String) -> String {
        let total = KeeperMoney.exact(aa.total, code), mine = KeeperMoney.exact(aa.mine, code)
        let others = aa.iouCount
        if zh(lang) {
            let into = shop.map { "记进\(shopLabel($0, lang))" } ?? "记进店里"
            let power = powerOn ? "，电力也只扣 \(mine)" : ""
            return "「\(utterance)」—— 一共 \(total)，你的那份 \(mine) \(into)\(power)；另外\(zhNumeral(others))份记成 \(others) 张欠条放进钱庄，谁还了点一下。"
        }
        let into = shop.map { "goes to \($0)" } ?? "goes to the shop"
        let power = powerOn ? " and power only takes \(mine)" : ""
        let iou = others == 1 ? "1 IOU" : "\(others) IOUs"
        return "\"\(utterance)\": total \(total), your share \(mine) \(into)\(power); the other \(enNumeral(others)) become \(iou) in the Bank. Tap when someone pays you back."
    }

    static func incomeLine(source: IncomeSource, amount: Double, code: String, monthIncome: Double, monthCount: Int, _ lang: String) -> String {
        let a = KeeperMoney.exact(amount, code)
        let name = source.displayName(lang: lang)
        if zh(lang) {
            return "\(name) \(a) —— 记进钱庄 · 进账，绿色 +，不算花掉。进账本月 \(KeeperMoney.exact(monthIncome, code)) · \(monthCount) 张。"
        }
        let entries = monthCount == 1 ? "1 entry" : "\(monthCount) entries"
        return "\(name) \(a): into Bank · Income, green +, not spending. Income this month \(KeeperMoney.exact(monthIncome, code)) · \(entries)."
    }

    static func lentLine(who: String, amount: Double, code: String, _ lang: String) -> String {
        let a = KeeperMoney.exact(amount, code)
        return L("借给\(who) \(a) —— 钱庄里一张欠条，\(who)欠你 \(a)。不算花掉、不进电力。",
                 "Lent \(who) \(a): an IOU in the Bank, \(who) owes you \(a). Not spending, not power.", lang)
    }

    static func borrowedLine(who: String, amount: Double, code: String, _ lang: String) -> String {
        let a = KeeperMoney.exact(amount, code)
        let name = who.isEmpty ? L("别人", "someone", lang) : who
        return L("问\(name)借了 \(a) —— 钱庄里一张欠条，你欠\(name) \(a)。不算花掉。",
                 "Borrowed \(a) from \(name): an IOU in the Bank, you owe \(name) \(a). Not spending.", lang)
    }

    /// 我还别人：`remaining` = 还完这一笔之后还欠多少（nil = 账上没这个人）。
    static func repaidLine(who: String, amount: Double, remaining: Double?, code: String, _ lang: String) -> String {
        let a = KeeperMoney.exact(amount, code)
        let tail: String
        if let remaining, remaining <= 0.000_1 {
            tail = L("两清了。", "all square.", lang)
        } else if let remaining {
            tail = L("还欠 \(KeeperMoney.exact(remaining, code))。", "\(KeeperMoney.exact(remaining, code)) still owed.", lang)
        } else {
            tail = L("钱庄里记一笔。", "noted in the Bank.", lang)
        }
        return L("还\(who) \(a) —— 欠条上记一笔，\(tail)", "Paid \(who) back \(a): noted on the IOU, \(tail)", lang)
    }

    /// 别人还我：`remaining` = 这一笔之后对方还欠我多少。
    static func gotBackLine(who: String, amount: Double, remaining: Double?, code: String, _ lang: String) -> String {
        let a = KeeperMoney.exact(amount, code)
        let tail: String
        if let remaining, remaining <= 0.000_1 {
            tail = L("两清了。", "all square.", lang)
        } else if let remaining {
            tail = L("还欠你 \(KeeperMoney.exact(remaining, code))。", "still owes you \(KeeperMoney.exact(remaining, code)).", lang)
        } else {
            tail = L("钱庄里记一笔。", "noted in the Bank.", lang)
        }
        return L("\(who)还了 \(a) —— 绿色小票一张，\(tail)", "\(who) paid back \(a): a green receipt, \(tail)", lang)
    }

    /// 贴纸 / 外币 / 补记日子这些附带说明（接在草稿那一句后面）。
    /// `lateEntryStamps`：设置里「补记也盖章」开没开（调用点显式传 `StreetSettings.lateEntryStamps`）；
    /// 关着时 `StampEngine.isEligible` 不给补记发章，补记日子那一句就只说「记在哪一天」、不再说盖章。
    static func draftExtras(stickers: Set<Sticker>, warrantyUntil: Date?, foreign: String?,
                            day: Date?, now: Date, lateEntryStamps: Bool, _ lang: String) -> String {
        var parts: [String] = []
        if let foreign {
            parts.append(L("记在\(currencyStreet(foreign, lang))。", "Goes on the \(CurrencyCatalog.shortNameEn(foreign)) street.", lang))
        }
        if let day, !StreetClock.calendar.isDate(day, inSameDayAs: now) {
            let dated = relativeDay(day, now: now, lang)
            parts.append(lateEntryStamps
                         ? L("记在\(dated)，补记也盖章。", "Dated \(dated); late entries still get a stamp.", lang)
                         : L("记在\(dated)。", "Dated \(dated).", lang))
        }
        if stickers.contains(.tax) { parts.append(L("贴了「税」，进鞋盒。", "Tax sticker on: it goes in the Shoebox.", lang)) }
        if stickers.contains(.warranty) {
            if let warrantyUntil {
                parts.append(L("贴了「保」，保到 \(fullDate(warrantyUntil, lang))，进保修柜。",
                               "Warranty sticker on, covered until \(fullDate(warrantyUntil, lang)): it goes in Warranties.", lang))
            } else {
                parts.append(L("贴了「保」，进保修柜。", "Warranty sticker on: it goes in Warranties.", lang))
            }
        }
        if stickers.contains(.claim) { parts.append(L("标「报销」，挪进钱庄等打款，电力加回来。", "Marked Claim: it waits in the Bank until paid back; power gets it back.", lang)) }
        if stickers.contains(.online) { parts.append(L("标「线上」，不上地图。", "Marked Online: stays off the map.", lang)) }
        if stickers.contains(.refund) { parts.append(L("退款，绿色 +，店里加回去。", "Refund: green +, back into the shop.", lang)) }
        return parts.joined(separator: zh(lang) ? "" : " ")
    }

    /// 1.1 · 342：街名读设置那一套（`CurrencyCatalog`）：中「日元街」「港币街」；英文照 `draftExtras`（「the yen street」）。
    static func currencyStreet(_ code: String, _ lang: String) -> String {
        zh(lang) ? CurrencyCatalog.streetZh(code) : "\(CurrencyCatalog.shortNameEn(code)) street"
    }

    // MARK: 15 问答块

    /// 时段那半个标题：「11 月到今天」/ "NOV TO DATE"、「10 月」/ "OCT"、「今天」/ "TODAY"…
    static func periodLabel(_ period: LedgerQueryPeriod, now: Date, billingDay: Int, _ lang: String) -> String {
        let cal = StreetClock.calendar
        func monthOf(_ d: Date) -> Int { cal.component(.month, from: d) }
        let current = KeeperFacts.period(containing: now, billingDay: billingDay)
        let previous = KeeperFacts.previousPeriod(now: now, billingDay: billingDay)
        func periodName(_ start: Date) -> String {
            if billingDay <= 1 { return zh(lang) ? "\(monthOf(start)) 月" : monthAbbr(monthOf(start)).uppercased() }
            return zh(lang) ? "\(shortDate(start, lang)) 期" : "\(shortDate(start, lang).uppercased()) PERIOD"
        }
        switch period {
        case .thisPeriod, .thisCalendarMonth:
            return zh(lang) ? "\(periodName(current.start))到今天" : "\(periodName(current.start)) TO DATE"
        case .lastPeriod, .lastCalendarMonth:
            return periodName(previous.start)
        case .monthBeforeLast:
            let before = KeeperFacts.previousPeriod(now: previous.start, billingDay: billingDay)
            return periodName(before.start)
        case .today:        return L("今天", "TODAY", lang)
        case .yesterday:    return L("昨天", "YESTERDAY", lang)
        case .thisWeek:     return L("本周", "THIS WEEK", lang)
        case .lastWeek:     return L("上周", "LAST WEEK", lang)
        case .thisQuarter:  return L("本季度", "THIS QUARTER", lang)
        case .lastQuarter:  return L("上季度", "LAST QUARTER", lang)
        case .last3Months:  return L("近 3 个月", "LAST 3 MONTHS", lang)
        case .last6Months:  return L("近 6 个月", "LAST 6 MONTHS", lang)
        case .last12Months: return L("近 12 个月", "LAST 12 MONTHS", lang)
        case .thisYear:     return L("今年", "THIS YEAR", lang)
        case .lastYear:     return L("去年", "LAST YEAR", lang)
        case .allTime:      return L("全部", "ALL TIME", lang)
        }
    }

    /// ANS 块标题：「COFFEE · 11 月到今天」（15 屏原样：店名大写英文在前）。
    static func answerTitle(subject: String?, periodLabel: String) -> String {
        guard let subject, !subject.isEmpty else { return periodLabel }
        return "\(subject.uppercased()) · \(periodLabel)"
    }

    /// 15 屏的事实句：「10 张小票，星巴克 7 张。比上月同期多 £6。这家店额度 £120 还剩 £46.20。」
    static func answerText(count: Int, top: (name: String, count: Int)?, delta: Double?, billingDay: Int,
                           limit: Double?, left: Double?, code: String, _ lang: String) -> String {
        var s = receipts(count, lang)
        if let top {
            s += zh(lang) ? "，\(top.name) \(top.count) 张。" : ", \(top.count) of them \(top.name)."
        } else {
            s += zh(lang) ? "。" : "."
        }
        if let delta {
            let same = billingDay <= 1 ? L("上月同期", "the same time last month", lang) : L("上期同期", "the same point last period", lang)
            let amount = KeeperMoney.whole(abs(delta), code)
            if delta.rounded() == 0 {
                s += zh(lang) ? "和\(same)差不多。" : " About the same as \(same)."
            } else if delta > 0 {
                s += zh(lang) ? "比\(same)多 \(amount)。" : " \(amount) more than \(same)."
            } else {
                s += zh(lang) ? "比\(same)少 \(amount)。" : " \(amount) less than \(same)."
            }
        }
        if let limit, let left {
            let l = KeeperMoney.whole(limit, code)
            if left > 0 {
                s += zh(lang) ? "这家店额度 \(l) 还剩 \(KeeperMoney.exact(left, code))。" : " Limit on this shop is \(l), \(KeeperMoney.exact(left, code)) left."
            } else {
                s += zh(lang) ? "这家店额度 \(l) 见底了。" : " Limit on this shop is \(l); it's run out."
            }
        }
        return s
    }

    // MARK: 15 屏 · 问花掉多少：掌柜那一句与口径小字（V2A）

    /// 掌柜那一句（稿图 15 原句，中文 screens.html、英文 i18n-en-4.js）：
    ///   「这个月咖啡 £73.80，10 次，比上月同期多 £6；额度还剩 £46.20。」
    ///   "Coffee this month is £73.80, 10 visits, £6 more than this time last month; £46.20 of the limit left."
    /// 每一段有才说：`delta` 为 nil（没有上期可比 / 不是本期）不说比上期；`limit` 为 nil（这家店没定额度 / 不是问店 / 不是本期）不说额度；
    /// 一张都没有时头一段换成「这个月咖啡一张都没有」/ "Nothing for Coffee this month"、不说次数。
    /// `subject` = 屏上的店名 / 商户名；nil = 不分店（「这个月一共 £2,098，86 张」/ "Spending this month is £2,098, 86 receipts"）。
    /// 问店、问商户数「次」/ visits（稿图 15），不分店数「张」/ receipts（稿图 81 的说法）。
    /// 金额：合计与额度剩多少到分（= 卡上大数），比上期取整（= 稿图「多 £6」）。别的币种那一句由调用方接在后面。
    static func answerSay(subject: String?, period: LedgerQueryPeriod, total: Double, count: Int, delta: Double?,
                          billingDay: Int, limit: Double?, left: Double?, code: String, _ lang: String) -> String {
        let monthly = billingDay <= 1
        if zh(lang) {
            let name = subject.map { KeeperBankCopy.n($0, lang) } ?? ""
            var head: String
            if period == .allTime {
                head = count == 0 ? "\(name)还一张都没有" : (subject == nil ? "到现在一共 " : "\(name)到现在一共 ") + KeeperMoney.exact(total, code)
            } else {
                let p = sayPeriod(period, billingDay: billingDay, lang)
                head = count == 0 ? "\(p)\(name)一张都没有"
                                  : (subject == nil ? "\(p)一共 " : "\(p)\(name) ") + KeeperMoney.exact(total, code)
            }
            var parts = [head]
            if count > 0 { parts.append(subject == nil ? "\(count) 张" : "\(count) 次") }
            if let delta {
                let same = monthly ? "上月同期" : "上期同期"
                let x = KeeperMoney.whole(abs(delta), code)
                parts.append(delta.rounded() == 0 ? "和\(same)差不多" : (delta > 0 ? "比\(same)多 \(x)" : "比\(same)少 \(x)"))
            }
            var s = parts.joined(separator: "，")
            if let limit, let left {
                if left > 0 {
                    s += "；额度还剩 \(KeeperMoney.exact(left, code))"
                } else {
                    s += "；额度 \(KeeperMoney.whole(limit, code)) 用完了" + (left < 0 ? "，多出 \(KeeperMoney.exact(-left, code))" : "")
                }
            }
            return KeeperWords.tidy(s + "。")
        }
        var head: String
        if period == .allTime {
            head = count == 0 ? (subject.map { "Nothing for \($0) yet" } ?? "Nothing yet")
                              : "\(subject ?? "Spending") so far is \(KeeperMoney.exact(total, code))"
        } else {
            let p = sayPeriod(period, billingDay: billingDay, lang)
            head = count == 0 ? (subject.map { "Nothing for \($0) \(p)" } ?? "Nothing \(p)")
                              : "\(subject ?? "Spending") \(p) \(sayIsPast(period) ? "was" : "is") \(KeeperMoney.exact(total, code))"
        }
        var parts = [head]
        if count > 0 { parts.append(subject == nil ? receipts(count, lang) : visits(count, lang)) }
        if let delta {
            let same = monthly ? "this time last month" : "this time last period"
            let x = KeeperMoney.whole(abs(delta), code)
            parts.append(delta.rounded() == 0 ? "about the same as \(same)" : (delta > 0 ? "\(x) more than \(same)" : "\(x) less than \(same)"))
        }
        var s = parts.joined(separator: ", ")
        if let limit, let left {
            if left > 0 {
                s += "; \(KeeperMoney.exact(left, code)) of the limit left"
            } else {
                s += "; the \(KeeperMoney.whole(limit, code)) limit is used up" + (left < 0 ? ", \(KeeperMoney.exact(-left, code)) over" : "")
            }
        }
        return KeeperWords.tidy(s + ".")
    }

    /// 掌柜那一句里的时段（不是卡上标题那种「11 月到今天」）：「这个月」/ "this month"；结账日不是 1 号时按期说「这一期」/ "this period"。
    /// `allTime` 不走这里（`answerSay` 另说「到现在一共」/ "so far"）。
    static func sayPeriod(_ period: LedgerQueryPeriod, billingDay: Int, _ lang: String) -> String {
        let monthly = billingDay <= 1
        switch period {
        case .thisPeriod:         return monthly ? L("这个月", "this month", lang) : L("这一期", "this period", lang)
        case .thisCalendarMonth:  return L("这个月", "this month", lang)
        case .lastPeriod:         return monthly ? L("上个月", "last month", lang) : L("上一期", "last period", lang)
        case .lastCalendarMonth:  return L("上个月", "last month", lang)
        case .monthBeforeLast:    return monthly ? L("上上个月", "the month before last", lang) : L("上上期", "the period before last", lang)
        case .today:              return L("今天", "today", lang)
        case .yesterday:          return L("昨天", "yesterday", lang)
        case .thisWeek:           return L("这周", "this week", lang)
        case .lastWeek:           return L("上周", "last week", lang)
        case .thisQuarter:        return L("这个季度", "this quarter", lang)
        case .lastQuarter:        return L("上个季度", "last quarter", lang)
        case .last3Months:        return L("近 3 个月", "over the last 3 months", lang)
        case .last6Months:        return L("近 6 个月", "over the last 6 months", lang)
        case .last12Months:       return L("近 12 个月", "over the last 12 months", lang)
        case .thisYear:           return L("今年", "this year", lang)
        case .lastYear:           return L("去年", "last year", lang)
        case .allTime:            return L("到现在", "so far", lang)
        }
    }

    /// 英文那一句用过去时（"Coffee last month was £96.00"）的几档：已经过完的时段。
    static func sayIsPast(_ period: LedgerQueryPeriod) -> Bool {
        switch period {
        case .lastPeriod, .lastCalendarMonth, .monthBeforeLast, .yesterday, .lastWeek, .lastQuarter, .lastYear: return true
        default: return false
        }
    }

    /// 答案卡上的口径小字（稿图 15）：问花掉多少的合计只算店里的小票（欠条、存取、进账不算），退款按负数抵减。
    static func spendNote(_ lang: String) -> String {
        L("只算店里的小票，退款抵减", "Shop receipts only; refunds reduce it", lang)
    }

    /// 电力的答案：「1,200 里还剩 £318，还有 6 天，每天 £53 · 节奏稳。」
    static func powerText(_ p: KeeperFacts.Power, code: String, _ lang: String) -> String {
        let pace: String
        switch p.state {
        case .normal: pace = L("节奏稳", "steady", lang)
        case .low:    pace = L("有点快", "a bit fast", lang)
        case .out:    pace = L("用完了", "run out", lang)
        }
        if p.state == .out {
            return L("\(KeeperMoney.plain(p.amount)) 用完了 · 多出 \(KeeperMoney.whole(-p.left, code))，还有 \(p.daysLeft) 天。章和封照给。",
                     "\(KeeperMoney.plain(p.amount)) has run out · \(KeeperMoney.whole(-p.left, code)) over, \(p.daysLeft) days to go. Stamps and seals as usual.", lang)
        }
        return L("\(KeeperMoney.plain(p.amount)) 里还剩 \(KeeperMoney.whole(p.left, code))，还有 \(p.daysLeft) 天，每天 \(KeeperMoney.whole(p.perDayLeft, code)) · \(pace)。",
                 "\(KeeperMoney.whole(p.left, code)) left of \(KeeperMoney.plain(p.amount)) · \(p.daysLeft) days to go · \(KeeperMoney.whole(p.perDayLeft, code)) a day · \(pace).", lang)
    }

    static func powerTitle(_ lang: String) -> String { L("POWER · 本月", "POWER · THIS MONTH", lang) }

    static func chipLastPeriod(_ lang: String) -> String { L("上个月呢", "And last month?", lang) }
    static func chipThisPeriod(_ lang: String) -> String { L("这个月呢", "And this month?", lang) }
    static func chipOnly(_ name: String, _ lang: String) -> String { L("只看\(name)", "Only \(name)", lang) }
    static func chipPowerLeft(_ lang: String) -> String { L("电力还剩多少", "Power left?", lang) }
    static func chipSetLimit(_ lang: String) -> String { L("这家店定个额度", "Set a limit here", lang) }
    static func chipChangeLimit(_ amount: Double, code: String, _ lang: String) -> String {
        L("额度改成 \(KeeperMoney.whole(amount, code))", "Set limit to \(KeeperMoney.whole(amount, code))", lang)
    }

    /// 问账那一支的拒绝（1.0 `LedgerQueryRefusal`；那一族话术原来在已删的 SmartSettingsView 里，这里按 v7 重写成一句）。
    static func queryRefusal(_ r: LedgerQueryRefusal, _ lang: String) -> String {
        switch r {
        case .averageOrForecast:
            return L("平均和预测我不算，只说花了多少、几张。", "I don't do averages or forecasts, just totals and counts.", lang)
        case .nonAdjacentComparison:
            return L("只能跟上一期比，比如「上个月呢」。", "I can only compare with the period before, like \"and last month?\".", lang)
        case .budgetRemaining:
            return L("问「电力还剩多少」就行。", "Ask \"power left?\".", lang)
        case .cardBalance, .otherDimension, .merchantNetRanking:
            return L("这个维度我算不了。按店、按商户、按时段都行。", "Can't slice it that way. By shop, by place or by period works.", lang)
        case .taxDimension:
            return L("报税的小票在账本 · 鞋盒里。", "Tax receipts are in Ledger · Shoebox.", lang)
        case .fixedCosts:
            return elsewhere(.bills, lang)
        case .amountFilter:
            return L("没读出金额条件，用数字说，比如「超过 50 的」。", "Couldn't read the amount; use digits, like \"over 50\".", lang)
        case .unsupportedPeriod, .deltaNeedsBoundedPeriod:
            return L("这一段时间我算不了。说「这个月」「上周」「今年」都行。", "Can't do that stretch of time. Try \"this month\", \"last week\" or \"this year\".", lang)
        case .mixedActions:
            return L("一次问一件事。", "One question at a time.", lang)
        }
    }

    /// 批量改那一支的拒绝（1.0 `LedgerEditRefusal`）。
    static func editRefusal(_ lang: String) -> String {
        L("这一批我没看懂。说具体一点，比如「上个月所有超市改成日用」。",
          "Didn't catch which ones. Be specific, like \"all supermarkets last month to Grocery\".", lang)
    }

    // MARK: 确认小票

    static func powerProposal(amount: Double, current: KeeperFacts.Power?, spent: Double, daysLeft: Int, previousAmount: Double?,
                              code: String, _ lang: String) -> (zh: String, en: String, lines: [KeeperLine]) {
        let left = amount - spent
        var lines: [KeeperLine] = []
        if let previousAmount {
            lines.append(KeeperLine(label: L("现在", "Now", lang), value: KeeperMoney.whole(previousAmount, code)))
        }
        lines.append(KeeperLine(label: L("本月花了", "Spent", lang),
                                value: L("\(KeeperMoney.exact(spent, code)) · 不含房租订阅", "\(KeeperMoney.exact(spent, code)) · rent and subs excluded", lang)))
        let perDay = left > 0 ? left / Double(max(daysLeft, 1)) : 0
        lines.append(KeeperLine(label: L("剩", "Left", lang),
                                value: left > 0
                                    ? L("\(KeeperMoney.exact(left, code)) · 还有 \(daysLeft) 天 · 每天 \(KeeperMoney.whole(perDay, code))",
                                        "\(KeeperMoney.exact(left, code)) · \(daysLeft) days to go · \(KeeperMoney.whole(perDay, code)) a day", lang)
                                    : L("已经用完 · 多出 \(KeeperMoney.exact(-left, code))", "already run out · \(KeeperMoney.exact(-left, code)) over", lang)))
        lines.append(KeeperLine(label: L("守住了", "Held it", lang), value: L("月结单盖「守」章 · 街上什么都不变", "the statement gets a HELD seal · the street stays the same", lang)))
        lines.append(KeeperLine(label: L("没守住", "Missed it", lang), value: L("什么都不扣 · 街只是暗一下", "nothing taken · the street just dims", lang)))
        let w = KeeperMoney.whole(amount, code)
        return ("设本月电力 \(w)", "Set monthly power to \(w)", lines)
    }

    static func removePowerProposal(current: KeeperFacts.Power?, code: String, _ lang: String) -> (zh: String, en: String, lines: [KeeperLine]) {
        var lines: [KeeperLine] = []
        if let current {
            lines.append(KeeperLine(label: L("现在", "Now", lang), value: L("\(KeeperMoney.whole(current.amount, code)) · 剩 \(KeeperMoney.whole(current.left, code))", "\(KeeperMoney.whole(current.amount, code)) · \(KeeperMoney.whole(current.left, code)) left", lang)))
        }
        lines.append(KeeperLine(label: L("街上", "Street", lang), value: L("电力条收起，招牌回到金额 + 次数", "the power bar goes; signs go back to amount and visits", lang)))
        lines.append(KeeperLine(label: L("记录", "Records", lang), value: L("一点不动", "nothing changes", lang)))
        return ("不要本月电力了", "Turn off monthly power", lines)
    }

    static func limitProposal(shop: String, amount: Double, facts: KeeperFacts.ShopMonth, code: String, _ lang: String) -> (zh: String, en: String, lines: [KeeperLine]) {
        let w = KeeperMoney.whole(amount, code)
        let left = amount - facts.total
        var lines: [KeeperLine] = []
        if let current = facts.limit {
            lines.append(KeeperLine(label: L("现在", "Now", lang), value: KeeperMoney.whole(current, code)))
        }
        lines.append(KeeperLine(label: L("本月", "This month", lang),
                                value: L("\(KeeperMoney.exact(facts.total, code)) · \(facts.visits) 次 · 剩 \(KeeperMoney.exact(max(0, left), code))",
                                         "\(KeeperMoney.exact(facts.total, code)) · \(visits(facts.visits, lang)) · \(KeeperMoney.exact(max(0, left), code)) left", lang)))
        lines.append(KeeperLine(label: L("见底了", "Runs out", lang), value: L("招牌变暗，没有红字", "the sign dims, no red ink", lang)))
        let zhShop = shopLabel(ShopNaming.displayName(canonical: shop, lang: "zh-Hans"), "zh-Hans")
        let enShop = ShopNaming.displayName(canonical: shop, lang: "en")
        return ("\(zhShop)额度定成 \(w) / 月", "Set the \(enShop) limit to \(w) / month", lines)
    }

    static func removeLimitProposal(shop: String, facts: KeeperFacts.ShopMonth, code: String, _ lang: String) -> (zh: String, en: String, lines: [KeeperLine]) {
        var lines: [KeeperLine] = []
        if let current = facts.limit {
            lines.append(KeeperLine(label: L("现在", "Now", lang), value: KeeperMoney.whole(current, code)))
        }
        lines.append(KeeperLine(label: L("招牌", "Sign", lang), value: L("少一行「剩多少」，不定也一样记", "loses the \"left\" line; logging works the same", lang)))
        let zhShop = shopLabel(ShopNaming.displayName(canonical: shop, lang: "zh-Hans"), "zh-Hans")
        let enShop = ShopNaming.displayName(canonical: shop, lang: "en")
        return ("\(zhShop)不定额度了", "Remove the \(enShop) limit", lines)
    }

    /// 47 屏：删掉这张小票的后果。
    static func deleteProposal(merchant: String, amount: Double, date: Date, shop: String?, shopAfter: (total: Double, visits: Int)?,
                               dayAfter: Double?, stamps: Int, powerBack: Double?, powerLeftAfter: Double?,
                               debts: SplitDebtCascade = SplitDebtCascade(),
                               code: String, now: Date, _ lang: String) -> (zh: String, en: String, lines: [KeeperLine]) {
        var lines: [KeeperLine] = []
        if let shop, let shopAfter {
            lines.append(KeeperLine(label: shopLabel(ShopNaming.displayName(canonical: shop, lang: lang), lang),
                                    value: L("本月变成 \(KeeperMoney.exact(shopAfter.total, code)) · \(shopAfter.visits) 次",
                                             "this month becomes \(KeeperMoney.exact(shopAfter.total, code)) · \(visits(shopAfter.visits, lang))", lang)))
        }
        if let dayAfter {
            lines.append(KeeperLine(label: L("账本", "Ledger", lang),
                                    value: L("\(shortDate(date, lang)) 那格变成 \(KeeperMoney.exact(dayAfter, code)) · 封不动",
                                             "the \(shortDate(date, lang)) cell becomes \(KeeperMoney.exact(dayAfter, code)) · seal stays", lang)))
        }
        lines.append(KeeperLine(label: L("章", "Stamps", lang),
                                value: L("这张的 \(stamps) 个收回", "\(stamps == 1 ? "1 stamp" : "\(stamps) stamps") taken back", lang)))
        if let powerBack, let powerLeftAfter {
            lines.append(KeeperLine(label: L("电力", "Power", lang),
                                    value: L("退回 \(KeeperMoney.exact(powerBack, code)) · 剩 \(KeeperMoney.exact(powerLeftAfter, code))",
                                             "\(KeeperMoney.exact(powerBack, code)) returned · \(KeeperMoney.exact(powerLeftAfter, code)) left", lang)))
        }
        // AA：一起删的欠条点名、还过钱的留着（X1，同 47 屏那两行）。
        lines += debts.lines(lang: lang).map { KeeperLine(label: $0.k, value: $0.v) }
        lines.append(KeeperLine(label: L("后悔了", "Changed your mind", lang),
                                value: L("20 条回执里能撤销 · 原样回来", "undo from the last 20 history items · comes back as it was", lang)))
        let a = KeeperMoney.exact(amount, code)
        return ("删掉这张：\(merchant) \(a) · \(shortDate(date, "zh-Hans"))",
                "Delete this receipt: \(merchant) \(a) · \(shortDate(date, "en"))", lines)
    }

    /// 60 屏：改金额。
    static func amountProposal(merchant: String, from: Double, to: Double, date: Date, shop: String?, code: String, _ lang: String) -> (zh: String, en: String, lines: [KeeperLine]) {
        let shopZh = shop.map { shopLabel(ShopNaming.displayName(canonical: $0, lang: "zh-Hans"), "zh-Hans") } ?? "店里"
        let shopEn = shop.map { ShopNaming.displayName(canonical: $0, lang: "en") } ?? "The shop"
        let lines = [
            KeeperLine(label: L("现在", "Now", lang), value: "\(KeeperMoney.exact(from, code)) · \(shortDate(date, lang))"),
            KeeperLine(label: L("跟着变", "Updates", lang),
                       value: L("\(shopZh)本月、账本 \(shortDate(date, lang)) 那格、电力 · 章不动",
                                "\(shopEn) this month, the \(shortDate(date, lang)) cell, power · stamps stay", lang)),
            KeeperLine(label: L("后悔了", "Changed your mind", lang), value: L("回执里能撤销", "undo it in History", lang)),
        ]
        return ("改金额：\(merchant) \(KeeperMoney.exact(from, code)) → \(KeeperMoney.exact(to, code))",
                "Change amount: \(merchant) \(KeeperMoney.exact(from, code)) → \(KeeperMoney.exact(to, code))", lines)
    }

    static func stickerProposal(merchant: String, amount: Double, date: Date, sticker: Sticker, warrantyUntil: Date?, code: String, _ lang: String) -> (zh: String, en: String, lines: [KeeperLine]) {
        var lines: [KeeperLine] = []
        switch sticker {
        case .tax: lines.append(KeeperLine(label: L("鞋盒", "Shoebox", lang), value: L("多一张 · 按英国税年分盒", "one more · boxed by UK tax year", lang)))
        case .warranty:
            let until = warrantyUntil.map { fullDate($0, lang) } ?? L("自己填", "set it yourself", lang)
            lines.append(KeeperLine(label: L("保修柜", "Warranties", lang), value: L("保到 \(until) · 到期前一个月提一句", "covered until \(until) · a note a month before it ends", lang)))
        case .claim: lines.append(KeeperLine(label: L("钱庄", "Bank", lang), value: L("挪进去等打款 · 电力加回来", "waits there until paid back · power gets it back", lang)))
        case .online: lines.append(KeeperLine(label: L("地图", "Map", lang), value: L("不上图", "stays off the map", lang)))
        case .refund: lines.append(KeeperLine(label: L("退款", "Refund", lang), value: L("绿色 +，店里加回去", "green +, back into the shop", lang)))
        case .aa: lines.append(KeeperLine(label: L("AA", "Split", lang), value: L("记成共享的一张", "marked as shared", lang)))
        }
        lines.append(KeeperLine(label: L("贴纸", "Stickers", lang), value: L("是记号，不改金额不改章", "just a mark; amount and stamps stay", lang)))
        let a = KeeperMoney.exact(amount, code)
        return ("给这张贴「\(sticker.label(lang: "zh-Hans"))」：\(merchant) \(a) · \(shortDate(date, "zh-Hans"))",
                "Add \(sticker.label(lang: "en")) sticker: \(merchant) \(a) · \(shortDate(date, "en"))", lines)
    }

    static func ruleProposal(merchant: String, shop: String, _ lang: String) -> (zh: String, en: String, lines: [KeeperLine]) {
        let zhShop = shopLabel(ShopNaming.displayName(canonical: shop, lang: "zh-Hans"), "zh-Hans")
        let enShop = ShopNaming.displayName(canonical: shop, lang: "en")
        let lines = [
            KeeperLine(label: L("规则", "Rule", lang),
                       value: L("成一条规则 · 掌柜下次直接带你去 · 设置 → 掌柜的规则里能改",
                                "becomes a rule · the Keeper takes you straight there next time · edit under Settings → Keeper's rules", lang)),
            KeeperLine(label: L("以前的", "Past receipts", lang), value: L("不搬 · 要搬去规则里点「把过去的也搬过去」", "stay put · to move them, use the rule's \"move past receipts\"", lang)),
        ]
        return ("以后「\(merchant)」都记到\(zhShop)", "\"\(merchant)\" → \(enShop), always", lines)
    }

    /// 50 屏：打这张（先问我账单）。
    static func dueBillProposal(name: String, label: String?, amount: Double, last: Double, shop: String?, next: Date?, code: String, _ lang: String) -> (zh: String, en: String, lines: [KeeperLine]) {
        let shopZh = shop.map { shopLabel(ShopNaming.displayName(canonical: $0, lang: "zh-Hans"), "zh-Hans") } ?? "店里"
        let shopEn = shop.map { ShopNaming.displayName(canonical: $0, lang: "en") } ?? "the shop"
        var lines = [
            KeeperLine(label: L("上回", "Last time", lang), value: KeeperMoney.exact(last, code)),
            KeeperLine(label: L("小票", "Receipt", lang), value: L("记在今天 · \(shopZh) · 标「固定」· +1 章", "logged today · \(shopEn) · marked FIXED · +1 stamp", lang)),
            KeeperLine(label: L("电力", "Power", lang), value: L("不算（固定账单）", "not counted (fixed bill)", lang)),
        ]
        if let next {
            lines.append(KeeperLine(label: L("下一张", "Next", lang), value: L("\(shortDate(next, lang)) 再问", "asks again on \(shortDate(next, lang))", lang)))
        }
        let zhName = [name, label].compactMap { $0 }.joined(separator: " · ")
        return ("打这张：\(zhName) \(KeeperMoney.exact(amount, code))", "Print this one: \(name) \(KeeperMoney.exact(amount, code))", lines)
    }

    static func batchProposal(count: Int, summaryZh: String, summaryEn: String, samples: [String], _ lang: String) -> (zh: String, en: String, lines: [KeeperLine]) {
        var lines = samples.prefix(3).map { KeeperLine(label: "", value: $0) }
        if count > 3 { lines.append(KeeperLine(label: "", value: L("还有 \(count - 3) 张", "\(count - 3) more", lang))) }
        lines.append(KeeperLine(label: L("后悔了", "Changed your mind", lang), value: L("回执里能撤销 · 原样回来", "undo it in History · comes back as it was", lang)))
        return (summaryZh, summaryEn, lines)
    }

    // MARK: 回执标题（52 屏：掌柜做的带「你当时那句话」）

    static func historyDetail(utterance: String) -> (zh: String, en: String) {
        ("掌柜 ·「\(utterance)」", "Keeper · \"\(utterance)\"")
    }

    // MARK: - AI 接口批 F5：掌柜补的提案（撤销、收摊、改日子 / 备注 / 换店）
    // 确认小票上的每个字由这里拼（UI-SPEC §3.18 规矩 2：后果行不经模型）；版式照稿图 74 / 91（标题 + 后果行 + 「后悔了」）。

    static func nothingToUndo(_ lang: String) -> String {
        L("回执里没有能撤的。", "Nothing in History can be undone.", lang)
    }

    /// 稿图 91 第一张：撤销那条回执。`at` = 那条回执记下的时刻；`actor` = 谁做的，叫法同 171 的撤销确认小票与 52 屏：
    /// 掌柜做的 / 我做的 / 自动的（by the Keeper / by me / automatic）。
    static func undoProposal(title: (zh: String, en: String), at: Date, actor: ChangeActor?, now: Date, _ lang: String) -> (zh: String, en: String, lines: [KeeperLine]) {
        let when = StreetClock.dayKey(at) == StreetClock.dayKey(now) ? STDates.hm(at) : "\(shortDate(at, lang)) \(STDates.hm(at))"
        let who: String
        switch actor {
        case .keeper?: who = L("掌柜做的", "by the Keeper", lang)
        case .auto?: who = L("自动的", "automatic", lang)
        default: who = L("我做的", "by me", lang)
        }
        let lines = [
            KeeperLine(label: L("那条回执", "That entry", lang), value: "\(when) · \(who)"),
            KeeperLine(label: L("会怎样", "What happens", lang), value: L("原样退回去", "goes back to how it was", lang)),
            KeeperLine(label: L("这次撤销", "This undo", lang),
                       value: L("也记一条回执 · 它自己不能再撤", "logged too · can't be undone", lang)),   // 英文照稿图 91 / 171（i18n-en-4.js），同云端那张卡
        ]
        return ("撤销 · \(title.zh)", "Undo · \(title.en)", lines)
    }

    static func alreadyClosed(_ day: Date, _ lang: String) -> String {
        L("\(shortDate(day, lang)) 已经收过摊了，日结单在账本那一天。", "Already closed up for \(shortDate(day, lang)); the slip is on that day in the ledger.", lang)
    }

    static func cannotClose(_ lang: String) -> String {
        L("那一天收不了：还没到。", "Can't close that day: it hasn't come yet.", lang)
    }

    /// 稿图 91 第二张：收摊 / 补收摊。`count` / `money` = 那天店里的小票张数与合计（`PeriodEngine` 同一份口径，同日结单）。
    static func closeDayProposal(day: Date, late: Bool, count: Int, money: String, _ lang: String) -> (zh: String, en: String, lines: [KeeperLine]) {
        let zhDay = PeriodEngine.monthDot(day), enDay = PeriodEngine.dayMonthEN(day)
        let lines = [
            KeeperLine(label: L("小票", "Receipts", lang), value: L("\(count) 张 · \(money)", "\(count == 1 ? "1 receipt" : "\(count) receipts") · \(money)", lang)),
            KeeperLine(label: L("日结单", "Day slip", lang), value: L("打一张 · 封 +1", "prints one · +1 seal", lang)),
            KeeperLine(label: L("后悔了", "Changed your mind", lang), value: L("回执里能撤销", "undo it in History", lang)),
        ]
        return late ? ("补收摊 · \(zhDay)", "Close up \(enDay) (late)", lines)
                    : ("收摊 · \(zhDay)", "Close up · \(enDay)", lines)
    }

    static func sameDay(_ lang: String) -> String {
        L("那张本来就是那天的，没动。", "That one is already on that day; nothing changed.", lang)
    }

    static func sameNote(_ lang: String) -> String {
        L("备注本来就是这样，没动。", "The note already says that; nothing changed.", lang)
    }

    static func sameShop(_ shop: String, _ lang: String) -> String {
        L("那张本来就在\(shopLabel(ShopNaming.displayName(canonical: shop, lang: lang), lang))，没动。",
          "That one is already in \(ShopNaming.displayName(canonical: shop, lang: lang)); nothing changed.", lang)
    }

    static func bankRowStaysInBank(_ lang: String) -> String {
        L("钱庄的那几种不进店，换不了店。", "Bank entries don't go into shops, so there's no shop to change.", lang)
    }

    static func shopClosed(_ shop: String, _ lang: String) -> String {
        L("\(shopLabel(ShopNaming.displayName(canonical: shop, lang: lang), lang))关着，先去设置 · 店的管理里重开。",
          "\(ShopNaming.displayName(canonical: shop, lang: lang)) is closed; reopen it under Settings · Shops first.", lang)
    }

    /// 改日子（时分照旧，只换那一天）。
    static func dateProposal(merchant: String, amount: Double, code: String, from: Date, to: Date, _ lang: String) -> (zh: String, en: String, lines: [KeeperLine]) {
        let a = KeeperMoney.exact(amount, code)
        let lines = [
            KeeperLine(label: L("日子", "Date", lang),
                       value: "\(shortDate(from, lang)) \(STDates.hm(from)) → \(shortDate(to, lang)) \(STDates.hm(to))"),
            KeeperLine(label: L("跟着变", "Updates", lang),
                       value: L("账本里两天的格子 · 店本月按新日子算 · 章不动", "both days in the ledger · the shop's month follows the new date · stamps stay", lang)),
            KeeperLine(label: L("后悔了", "Changed your mind", lang), value: L("回执里能撤销", "undo it in History", lang)),
        ]
        return ("改日子：\(merchant) \(a) · \(shortDate(from, "zh-Hans")) → \(shortDate(to, "zh-Hans"))",
                "Change date: \(merchant) \(a) · \(shortDate(from, "en")) → \(shortDate(to, "en"))", lines)
    }

    /// 改备注（`to` 为空 = 清空）。
    static func noteProposal(merchant: String, amount: Double, code: String, from: String?, to: String?, _ lang: String) -> (zh: String, en: String, lines: [KeeperLine]) {
        let a = KeeperMoney.exact(amount, code)
        func shown(_ s: String?) -> String { s.map { L("「\($0)」", "\"\($0)\"", lang) } ?? L("（空）", "(empty)", lang) }
        let lines = [
            KeeperLine(label: L("备注", "Note", lang), value: "\(shown(from)) → \(shown(to))"),
            KeeperLine(label: L("后悔了", "Changed your mind", lang), value: L("回执里能撤销", "undo it in History", lang)),
        ]
        return ("改备注：\(merchant) \(a)", "Change note: \(merchant) \(a)", lines)
    }

    /// 换店（只换这一张，不记成规则）。
    static func shopProposal(merchant: String, amount: Double, code: String, from: String, to: String, _ lang: String) -> (zh: String, en: String, lines: [KeeperLine]) {
        let a = KeeperMoney.exact(amount, code)
        let fromZh = shopLabel(ShopNaming.displayName(canonical: from, lang: "zh-Hans"), "zh-Hans")
        let toZh = shopLabel(ShopNaming.displayName(canonical: to, lang: "zh-Hans"), "zh-Hans")
        let fromEn = ShopNaming.displayName(canonical: from, lang: "en"), toEn = ShopNaming.displayName(canonical: to, lang: "en")
        let lines = [
            KeeperLine(label: L("店", "Shop", lang),
                       value: "\(ShopNaming.displayName(canonical: from, lang: lang)) → \(ShopNaming.displayName(canonical: to, lang: lang))"),
            KeeperLine(label: L("规则", "Rule", lang), value: L("只换这一张 · 不记成规则", "just this one · no rule is made", lang)),
            KeeperLine(label: L("后悔了", "Changed your mind", lang), value: L("回执里能撤销", "undo it in History", lang)),
        ]
        return ("换店：\(merchant) \(a) · \(fromZh) → \(toZh)", "Move shop: \(merchant) \(a) · \(fromEn) → \(toEn)", lines)
    }
}
