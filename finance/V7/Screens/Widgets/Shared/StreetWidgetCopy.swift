//
//  StreetWidgetCopy.swift
//  v7 W · 小组件上的每一句话、每一个数怎么印（69 / 70 / 71 屏 + 英文词典 i18n-en-3.js「69–71 小组件 / 锁屏」「69 / 71 本月已花」两段）
//
//  ⚠️ 同 StreetWidgetModel.swift：主 App 与小组件 target 都编它（只 import Foundation，用 L() 与 MoneyRounding）。
//  语言一律跟快照（`snap.lang`，App 写快照时的语言），不跟小组件进程自己的系统语言 —— 两边说同一种话。
//  口径（契约 §6）：金额不跨币种相加；店面、月总额、电力用整数（£2,098）；今天、小票用两位（£49.50）；⛔ 没有百分比、没有「超支」。
//

import Foundation

// MARK: - 金额（= 契约 §6 `STMoney` 的例子）
//
// 小组件自己留一份、不转调 STMoney：`V7/Design/STFormat.swift` 的日期那半用 `StreetClock.calendar`（App 侧的类型，不在小组件 target），
// 整个文件编不进小组件（总控 11-09 实测：加进例外表后 `STFormat.swift:116 cannot find 'StreetClock'`，那一行已撤回）。
// 和 STMoney 逐字相同由 `WidgetMoneyParityTests` 钉着（小组件印金额的每一处、中英两份快照）：
// symbol / exact / whole / signed = STMoney 同名；bare = STMoney.bare 前面加退款的「+」；plain = STMoney.grouped(四舍五入后的整数)。
// ⚠️ 改这里的任何一个写法，先跑那个套件；要改口径就两边一起改。

enum StreetWidgetMoney {
    /// 与设计层 `STMoney.symbol` 同表（这个 target 带不进 `STFormat.swift`，只能抄；`WidgetMoneyParityTests` 钉着两边逐字相同）。
    static func symbol(_ code: String) -> String {
        switch code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "GBP": return "£"
        case "USD": return "$"
        case "EUR": return "€"
        case "JPY", "CNY": return "¥"
        case "HKD": return "HK$"
        case "AUD": return "A$"
        case "CAD": return "C$"
        case "KRW": return "₩"
        case "INR": return "₹"
        case let c: return c + " "
        }
    }

    /// 印出来全是 0 的数不带正负号（同 `STMoney`：「£0」不印「−£0」「+£0」）。
    static func isZero(_ body: String) -> Bool { body.contains("0") && !body.contains { $0 >= "1" && $0 <= "9" } }

    static func number(_ value: Double, fractionDigits: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.groupingSeparator = ","
        f.groupingSize = 3
        f.decimalSeparator = "."
        f.minimumFractionDigits = fractionDigits
        f.maximumFractionDigits = fractionDigits
        f.roundingMode = .halfUp
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// `exact(49.5, "GBP") → "£49.50"`；负数前缀 −；(−½ 分, 0) 之间「£0.00」。
    static func exact(_ v: Double, _ code: String) -> String {
        let body = number(abs(v), fractionDigits: MoneyRounding.minorUnits(code))
        return (v < 0 && !isZero(body) ? "−" : "") + symbol(code) + body
    }

    /// `whole(2097.79, "GBP") → "£2,098"`；(−½, 0) 之间「£0」。
    static func whole(_ v: Double, _ code: String) -> String {
        let body = number(abs(v).rounded(), fractionDigits: 0)
        return (v < 0 && !isZero(body) ? "−" : "") + symbol(code) + body
    }

    /// 只要数：`plain(1200) → "1,200"`（电力的分母、固定账单的招牌）。
    static func plain(_ v: Double) -> String { number(abs(v).rounded(), fractionDigits: 0) }

    /// 带符号的整数：`signed(86, "GBP") → "+£86"`、`signed(-6, "GBP") → "−£6"`；零「£0」不带号。
    static func signed(_ v: Double, _ code: String) -> String {
        let body = whole(abs(v), code)
        return isZero(body) ? body : (v < 0 ? "−" : "+") + body
    }

    /// 一句话里的币种符号 / 代码去掉（位数多放不下时的退路，宽三）：「VND 1,464,000」→「1,464,000」、「−₩9」→「−9」。
    /// 符号表同 `symbol(_:)`；读屏念的永远是带符号的整句（调用方负责）。
    static func stripSymbol(_ s: String, _ code: String) -> String {
        s.replacingOccurrences(of: symbol(code), with: "")
    }

    /// 小票行右边那列：不带币种符号的两位数（70 屏「4.60」）；退款 / 退回来的钱前缀 +（契约 §6）。
    static func bare(_ v: Double, _ code: String) -> String {
        (v < 0 ? "+" : "") + number(abs(v), fractionDigits: MoneyRounding.minorUnits(code))
    }
}

// MARK: - 文案

enum StreetWidgetCopy {

    static func isEnglish(_ lang: String) -> Bool { !lang.hasPrefix("zh") }

    /// 英文复数（词典 P(n, "receipt")）。
    static func plural(_ n: Int, _ word: String) -> String { n == 1 ? "1 \(word)" : "\(n) \(word)s" }

    /// 「3 张」/ "3 receipts"。
    static func receipts(_ n: Int, _ lang: String) -> String { L("\(n) 张", plural(n, "receipt"), lang) }
    /// 「3 章」/ "3 stamps"。
    static func stamps(_ n: Int, _ lang: String) -> String { L("\(n) 章", plural(n, "stamp"), lang) }

    // MARK: 今天（小）· 锁屏

    /// 今天的大数：一张都没有就是「£0」（简报：今天 £0 → 「£0 · 还没开张」），否则两位。
    static func todayAmount(_ s: StreetWidgetSnapshot) -> String {
        s.today.count == 0 && s.today.total == 0
            ? StreetWidgetMoney.whole(0, s.today.currency)
            : StreetWidgetMoney.exact(s.today.total, s.today.currency)
    }

    /// 「还没开张」/ "not open yet"（词典「还没开张」"NOT OPEN YET"，小组件小写）。
    static func notOpenYet(_ lang: String) -> String { L("还没开张", "not open yet", lang) }

    /// 今天（小）的第二行：「3 张 · 3 章」；一张都没有 →「还没开张」。
    static func todayCounts(_ s: StreetWidgetSnapshot) -> String {
        guard s.today.count > 0 else { return notOpenYet(s.lang) }
        return receipts(s.today.count, s.lang) + " · " + stamps(s.today.stamps, s.lang)
    }

    /// 今天（小）的最后一行：收了 →「收摊了」；22:00–24:00 没收 →「还没收摊」（橙，UI-SPEC §3.8 晚上）；
    /// 白天（0:00–22:00）→「还没收摊 · 22:00 能收」/ "Not closed · from 22:00"（稿图 0a10f38d 的 69，词典 i18n-en-7.js「还没收摊 · # 能收」；
    /// 英文开头大写照那一条词典，别的几档仍是小写）。
    static func closeLine(_ s: StreetWidgetSnapshot) -> String {
        if s.today.closed { return L("收摊了", "closed", s.lang) }
        if s.isCloseTime { return L("还没收摊", "not closed", s.lang) }
        return L("还没收摊 · \(closeTime) 能收", "Not closed · from \(closeTime)", s.lang)
    }

    /// 还没收、而且已经到点了（橙色那一档）。
    static func isCloseDue(_ s: StreetWidgetSnapshot) -> Bool { !s.today.closed && s.isCloseTime }

    static let closeTime = String(format: "%02d:00", StreetWidgetClock.closeHour)

    /// 「TODAY · 11.24」（dayLabel 的前半：月.日）。
    static func todayHeader(_ s: StreetWidgetSnapshot) -> String {
        "TODAY · " + String(s.today.dayLabel.prefix(5))
    }

    // MARK: 记一笔（小）

    static func sayHeader(_ lang: String) -> String { L("SAY · 记一笔", "SAY · LOG", lang) }
    /// 掌柜头像：中文「掌」、英文「K」（契约 §6）。
    static func keeperAvatar(_ lang: String) -> String { L("掌", "K", lang) }
    static func sayButton(_ lang: String) -> String { L("说一句", "Say it", lang) }
    static func enterShop(_ lang: String) -> String { L("进店", "enter", lang) }

    // MARK: 街（中）

    static func streetHeader(_ lang: String) -> String { L("STREET · 街", "STREET", lang) }

    /// 左栏第一行：「3 张 · 本月 £2,098」；一张都没有 →「还没开张 · 本月 £2,098」。结账日不是 1 号 →「本期」。
    static func streetMonthLine(_ s: StreetWidgetSnapshot) -> String {
        let month = StreetWidgetMoney.whole(s.month.total, s.month.currency)
        let head = s.today.count > 0 ? receipts(s.today.count, s.lang) : notOpenYet(s.lang)
        let natural = s.month.billingDay == 1
        return head + " · " + (natural ? L("本月 \(month)", "month \(month)", s.lang) : L("本期 \(month)", "period \(month)", s.lang))
    }

    /// 左栏第二行：「比上月同期 +£86」/ "+£86 vs last month"；上期一张都没有（nil）→ 不印。
    static func streetDeltaLine(_ s: StreetWidgetSnapshot) -> String? {
        guard let d = s.month.deltaVsLast else { return nil }
        let v = StreetWidgetMoney.signed(d, s.month.currency)
        return s.month.billingDay == 1
            ? L("比上月同期 \(v)", "\(v) vs last month", s.lang)
            : L("比上期同期 \(v)", "\(v) vs last period", s.lang)
    }

    static func litHeader(_ lang: String) -> String { L("今天来过的亮灯", "LIT = VISITED TODAY", lang) }
    static func shopCount(_ n: Int, _ lang: String) -> String { L("\(n) 家", plural(n, "shop"), lang) }

    /// 小招牌下面那个数：固定账单那家印不带符号的整数（70 屏「房子 1,200」），其余 £ 整数。
    static func shopAmount(_ m: StreetWidgetSnapshot.ShopMini, currency: String) -> String {
        m.isFixed ? StreetWidgetMoney.plain(m.monthTotal) : StreetWidgetMoney.whole(m.monthTotal, currency)
    }

    static func shopName(_ m: StreetWidgetSnapshot.ShopMini, _ lang: String) -> String {
        isEnglish(lang) ? m.nameEn : m.nameZh
    }

    /// 电力条下面左右两句（69 屏「POWER · 剩 £318 / 1,200」「还有 6 天 · 每天 £53 · 节奏稳」；词典「POWER · 剩」
    /// 「还有 # 天 · 每天」「· 节奏稳」）。`bold` 是要提亮的那一段（.cap b）。用完了：「还有 6 天 · 用完了 · 多出 £62」。
    struct Cap: Equatable { var text: String; var bold: String? }

    static func powerLeft(_ p: StreetWidgetSnapshot.Power, currency: String, lang: String) -> Cap {
        let left = StreetWidgetMoney.whole(max(0, p.left), currency)
        let of = StreetWidgetMoney.plain(p.of)
        return Cap(text: L("POWER · 剩 \(left) / \(of)", "POWER · left \(left) / \(of)", lang), bold: left)
    }

    static func powerRight(_ p: StreetWidgetSnapshot.Power, currency: String, lang: String, withPace: Bool = true) -> Cap {
        let days = L("还有 \(p.daysLeft) 天", "\(p.daysLeft) \(p.daysLeft == 1 ? "day" : "days") to go", lang)
        if p.state == "out" {
            let over = StreetWidgetMoney.whole(max(0, -p.left), currency)
            let out = p.left < 0 ? L("用完了 · 多出 \(over)", "used up · \(over) over", lang) : L("用完了", "used up", lang)
            return Cap(text: days + " · " + out, bold: nil)
        }
        let per = StreetWidgetMoney.whole(p.perDay, currency)
        let base = days + " · " + L("每天 \(per)", "per day \(per)", lang)
        return Cap(text: withPace ? base + " · " + pace(p.state, lang) : base, bold: per)
    }

    /// 节奏三档（= PowerEngine.paceLabel 的中英，小组件里英文小写，同 69 屏「· steady」）。
    static func pace(_ state: String, _ lang: String) -> String {
        switch state {
        case "low": return L("有点快", "a bit fast", lang)
        case "out": return L("用完了", "used up", lang)
        default: return L("节奏稳", "steady", lang)
        }
    }

    // MARK: 街 + 小票（大）

    /// 「STREET · 11.24 TUE · 第 24 天」/ "STREET · 11.24 TUE · DAY 24"（词典）。
    static func largeHeader(_ s: StreetWidgetSnapshot) -> String {
        L("STREET · \(s.today.dayLabel) · 第 \(s.today.dayIndex) 天", "STREET · \(s.today.dayLabel) · DAY \(s.today.dayIndex)", s.lang)
    }

    static func totalStamps(_ s: StreetWidgetSnapshot) -> String {
        let n = StreetWidgetMoney.plain(Double(s.totalStamps))
        return L("\(n) 章", s.totalStamps == 1 ? "1 stamp" : "\(n) stamps", s.lang)
    }

    /// 这一摊现在是什么状态：收了 →「收摊了」；一张都没有 →「还没开张」；否则「营业中」/ "open"。
    static func statusWord(_ s: StreetWidgetSnapshot) -> String {
        if s.today.closed { return L("收摊了", "closed", s.lang) }
        if s.today.count == 0 { return notOpenYet(s.lang) }
        return L("营业中", "open", s.lang)
    }

    /// 大数右边那行：「3 张 · 3 章 · 营业中」；一张都没有就只说状态。
    static func largeSub(_ s: StreetWidgetSnapshot) -> String {
        guard s.today.count > 0 else { return statusWord(s) }
        return receipts(s.today.count, s.lang) + " · " + stamps(s.today.stamps, s.lang) + " · " + statusWord(s)
    }

    /// 大数右边那行的几档（从长到短）：整句 → 去掉后面的状态词 → 只剩前半句（宽三：大数占满、右边放不下时只写前半句）。
    static func largeSubCandidates(_ s: StreetWidgetSnapshot) -> [String] {
        let full = largeSub(s)
        let parts = full.components(separatedBy: " · ")
        var out = [full]
        if parts.count > 2 { out.append(parts.prefix(2).joined(separator: " · ")) }
        if parts.count > 1 { out.append(parts[0]) }
        return out
    }

    /// 小票行第二行：「咖啡 · 早上的拿铁」（店名 · 备注；没备注就只有店名）。
    static func receiptSub(_ r: StreetWidgetSnapshot.ReceiptMini, _ lang: String) -> String {
        let shop = isEnglish(lang) ? r.shopEn : r.shopZh
        guard let note = r.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else { return shop }
        return shop + " · " + note
    }

    static func time(_ d: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    static func noReceiptsYet(_ lang: String) -> String { L("今天还没有小票", "No receipts yet today", lang) }

    /// 底部收摊钮：收了 →「收摊了 · 明天见」；到点（22:00–24:00）→「收摊 · 打日结单」（亮）；
    /// 白天 →「22:00–24:00 能收摊 · 打日结单」/ "Close up 22:00–24:00 · day close"（灰；稿图 0a10f38d 的 70，词典 i18n-en-7.js）。
    static func closeButton(_ s: StreetWidgetSnapshot) -> String {
        if s.today.closed { return L("收摊了 · 明天见", "Closed · see you tomorrow", s.lang) }
        if s.isCloseTime { return L("收摊 · 打日结单", "Close up · print day close", s.lang) }
        return L("\(closeTime)–24:00 能收摊 · 打日结单", "Close up \(closeTime)–24:00 · day close", s.lang)
    }

    // MARK: 钱庄（中）

    static func bankHeader(_ lang: String) -> String { L("BANK · 钱庄", "BANK", lang) }

    /// 「下次工资 12.20」/ "NEXT PAYDAY 12.20"；不知道 → nil。
    static func payday(_ s: StreetWidgetSnapshot, _ cal: Calendar) -> String? {
        guard let d = s.bank.nextPayday else { return nil }
        let c = cal.dateComponents([.month, .day], from: d)
        let md = String(format: "%02d.%02d", c.month ?? 0, c.day ?? 0)
        return L("下次工资 \(md)", "NEXT PAYDAY \(md)", s.lang)
    }

    static func incomeLabel(_ s: StreetWidgetSnapshot) -> String {
        s.month.billingDay == 1 ? L("进账 · 本月", "INCOME · MONTH", s.lang) : L("进账 · 本期", "INCOME · PERIOD", s.lang)
    }
    static func owedLabel(_ lang: String) -> String { L("欠我", "OWED TO ME", lang) }
    static func iOweLabel(_ lang: String) -> String { L("我欠", "I OWE", lang) }
    static func vaultLabel(_ lang: String) -> String { L("金库", "VAULT", lang) }

    /// 进账来源（= IncomeSource 的中文；英文按 70 屏小写「pay · transfer · interest」）。
    /// 第五轮 R5A：工资的英文 `salary` → `pay`（稿图英文词典 i18n 第五轮改的 70 屏；只改小组件这一处，别的地方的 salary 不动）。
    static func incomeSourceName(_ key: String, _ lang: String) -> String {
        switch key {
        case "salary": return L("工资", "pay", lang)
        case "transfer": return L("转账", "transfer", lang)
        case "interest": return L("利息", "interest", lang)
        case "sale": return L("卖东西", "sale", lang)
        default: return L("其他", "other", lang)
        }
    }

    /// 进账柜台小字的候选（每一档是几行）：一行全部 → 前两个一行、其余一行 → 一个一行（最多三行）；一张都没有 →「还没有进账」。
    static func incomeSourceLines(_ s: StreetWidgetSnapshot) -> [[String]] {
        let names = s.bank.incomeSources.map { incomeSourceName($0, s.lang) }
        guard !names.isEmpty else { return [[L("还没有进账", "none yet", s.lang)]] }
        var out: [[String]] = [[names.joined(separator: " · ")]]
        if names.count > 2 { out.append([names.prefix(2).joined(separator: " · "), names.dropFirst(2).joined(separator: " · ")]) }
        if names.count > 1 { out.append(names.count > 3 ? Array(names.prefix(2)) + [names.dropFirst(2).joined(separator: " · ")] : names) }
        return out
    }

    /// 钱庄（中）中间那个柜台（70 屏「欠我 £286 · 4 张欠条 · 我欠 £300」）：照街尾招牌的三种状态（UI-SPEC §3.23，RULINGS H3-91）——
    /// 有人欠我 → 欠我 + 别人欠我的数，小字「N 张欠条 · 我欠 £x」；没人欠我、只有我欠别人 → 我欠 + 我欠的数，小字「N 张欠条」
    /// （稿图没画这一种，照招牌推的）；两样都没有 → 欠我 £0、「没有欠条」。数都是钱庄页黑块那一份（逐张、不相抵）。
    static func iouCounter(_ s: StreetWidgetSnapshot) -> (label: String, amount: String, lines: [[String]]) {
        let b = s.bank
        if b.owed <= 0, b.iOwe > 0 {
            let n = b.iOweCount
            return (iOweLabel(s.lang), StreetWidgetMoney.whole(b.iOwe, b.currency),
                    [[L("\(n) 张欠条", plural(n, "IOU"), s.lang)]])
        }
        return (owedLabel(s.lang), StreetWidgetMoney.whole(b.owed, b.currency), iouLines(s))
    }

    /// 柜台小字的候选后面再接一份去掉币种符号的（位数多、带符号放不下时才会走到，宽三）；没有符号可去就原样。
    static func withBareLines(_ lines: [[String]], _ code: String) -> [[String]] {
        let bare = lines.map { block in block.map { StreetWidgetMoney.stripSymbol($0, code) } }
        return bare == lines ? lines : lines + bare
    }

    /// 欠我柜台小字的候选：「4 张欠条 · 我欠 £300」一行 → 拆成两行。
    static func iouLines(_ s: StreetWidgetSnapshot) -> [[String]] {
        let b = s.bank
        let ious = b.owedCount > 0 ? L("\(b.owedCount) 张欠条", plural(b.owedCount, "IOU"), s.lang) : L("没有欠条", "no IOUs", s.lang)
        guard b.iOwe > 0 else { return [[ious]] }
        let owe = L("我欠 \(StreetWidgetMoney.whole(b.iOwe, b.currency))", "I owe \(StreetWidgetMoney.whole(b.iOwe, b.currency))", s.lang)
        return [[ious + " · " + owe], [ious, owe]]
    }

    /// 金库柜台小字的候选：「日本机票 £800 / 1,200」一行 → 名字一行、数一行；没有目标 → 空。
    static func vaultLines(_ s: StreetWidgetSnapshot) -> [[String]] {
        let b = s.bank
        guard let have = b.goalHave, let target = b.goalTarget else { return [[""]] }
        let nums = StreetWidgetMoney.whole(have, b.currency) + " / " + StreetWidgetMoney.plain(target)
        guard let name = b.goalName, !name.isEmpty else { return [[nums]] }
        return [[name + " " + nums], [name, nums]]
    }

    /// 金库柜台小字的候选 + 第三档（宽三）：数还是比柜台宽（「₩1,600,000 / 2,400,000」）就把「已有 /」和「目标」各占一行。放得下前两档时用不到。
    static func vaultLinesStacked(_ s: StreetWidgetSnapshot) -> [[String]] {
        let b = s.bank
        let base = vaultLines(s)
        guard let have = b.goalHave, let target = b.goalTarget, let name = b.goalName, !name.isEmpty else { return base }
        return base + [[name, StreetWidgetMoney.whole(have, b.currency) + " /", StreetWidgetMoney.plain(target)]]
    }

    /// 街（中）右栏的抬头候选：英文「LIT = VISITED TODAY」放不下（稿图英文版顶出了右边）就退成「LIT = TODAY」。
    static func litHeaderCandidates(_ lang: String) -> [String] {
        isEnglish(lang) ? ["LIT = VISITED TODAY", "LIT = TODAY"] : [litHeader(lang)]
    }

    // MARK: 锁屏

    /// 一行：「£81.50 · 4 张 · 还没收摊」/ "£81.50 · 4 receipts · not closed"；今天一张都没有 →「£0 · 还没开张」（收了 →「£0 · 收摊了」）。
    static func lockInline(_ s: StreetWidgetSnapshot) -> String {
        let amount = todayAmount(s)
        let status = s.today.closed ? L("收摊了", "closed", s.lang) : L("还没收摊", "not closed", s.lang)
        if s.today.count == 0 { return amount + " · " + (s.today.closed ? status : notOpenYet(s.lang)) }
        return amount + " · " + receipts(s.today.count, s.lang) + " · " + status
    }

    /// 长的那块（R1 起是本月已花，UI-SPEC §3.17「锁屏 · 长」）第三行：「比上月同期 +£118 · 电力剩 £286」/
    /// "+£118 vs last month · power £286 left"（词典「比上月同期 +# · 电力剩 #」）。头一行 = `monthHeader`、大数 = `monthAmount`。
    /// 没设电力只剩前半句；上期同期没数（nil）只剩后半句；两样都没有 →「24 天」（这一期的第几天，同本月已花第二行的开头）。
    /// 结账日不是 1 号 →「比上期同期」。电力用过头 →「电力多出 £62」/ "power £62 over"（同账本 LedgerWall 的说法，⛔ 不说超支）。
    static func lockRectLine(_ s: StreetWidgetSnapshot) -> String {
        let parts = lockRectParts(s)
        return parts.isEmpty ? monthDays(s) : parts.joined(separator: " · ")
    }

    /// 长条第三行的几档（从长到短）：整句 → 去掉币种符号 → 去符号后只留第一段（宽三，位数多时用）。
    static func lockRectLineCandidates(_ s: StreetWidgetSnapshot) -> [String] {
        let full = lockRectLine(s)
        let code = s.month.currency
        let bare = StreetWidgetMoney.stripSymbol(full, code)
        var out = [full]
        if bare != full { out.append(bare) }
        let parts = lockRectParts(s).map { StreetWidgetMoney.stripSymbol($0, code) }
        if parts.count > 1 { out.append(parts[0]) }
        return out
    }

    /// 长条第三行的几段（比上月同期、电力剩 / 电力多出；没有的那段不在）。锁屏一行 · 本月已花（K3）放不下时按段往回退。
    static func lockRectParts(_ s: StreetWidgetSnapshot) -> [String] {
        var parts: [String] = []
        if let delta = streetDeltaLine(s) { parts.append(delta) }
        if let p = s.power {
            if let over = powerOver(p, s.month.currency) {
                parts.append(L("电力多出 \(over)", "power \(over) over", s.lang))
            } else {
                let left = StreetWidgetMoney.whole(max(0, p.left), s.month.currency)
                parts.append(L("电力剩 \(left)", "power \(left) left", s.lang))
            }
        }
        return parts
    }

    static func lockStampsCaption(_ lang: String) -> String { L("章 · 今天", "stamps today", lang) }

    // MARK: 本月已花（小）· 锁屏长条（69 屏 `.wg.s.month`、71 屏 `.lw.rect`；词典 i18n-en-3.js「69 / 71 本月已花」）

    /// 「MONTH · 本月已花」/ "MONTH · SPENT"；结账日不是 1 号 →「PERIOD · 本期已花」/ "PERIOD · SPENT"
    /// （UI-SPEC §3.15「本月 → 本期」；同钱庄柜台「进账 · 本期」/ "INCOME · PERIOD" 的改法）。
    static func monthHeader(billingDay: Int, lang: String) -> String {
        billingDay == 1 ? L("MONTH · 本月已花", "MONTH · SPENT", lang) : L("PERIOD · 本期已花", "PERIOD · SPENT", lang)
    }

    static func monthHeader(_ s: StreetWidgetSnapshot) -> String { monthHeader(billingDay: s.month.billingDay, lang: s.lang) }

    /// 这一期到现在花了多少（契约 §6 月总额口径：整数）：69「£2,098」、71「£2,130」。
    static func monthAmount(_ s: StreetWidgetSnapshot) -> String {
        StreetWidgetMoney.whole(s.month.total, s.month.currency)
    }

    /// 这一期的第几天：「24 天」/ "24 days"（词典「# 天 · 比上月同期 +#」的前半）。
    static func monthDays(_ s: StreetWidgetSnapshot) -> String {
        let n = s.today.dayIndex
        return L("\(n) 天", n == 1 ? "1 day" : "\(n) days", s.lang)
    }

    /// 本月已花第二行（.s1）：「24 天 · 比上月同期 +£86」/ "24 days · +£86 vs last month"；上期同期没数（nil）→ 只「24 天」。
    static func monthSub(_ s: StreetWidgetSnapshot) -> String {
        guard let delta = streetDeltaLine(s) else { return monthDays(s) }
        return monthDays(s) + " · " + delta
    }

    /// 电力用过头了多少（整数；四舍五入后不到 1 = 没过头 → nil）。
    static func powerOver(_ p: StreetWidgetSnapshot.Power, _ code: String) -> String? {
        let over = (-p.left).rounded()
        return over >= 1 ? StreetWidgetMoney.whole(over, code) : nil
    }

    /// 本月已花电力条下左边那段（.pwrm .cap 第一个 span）：「电力剩 £318」（£318 提亮，`.cap b`）/ "Power left £318"
    /// （词典「电力剩」"Power left"）；用过头 →「电力多出 £62」/ "Power £62 over"。
    static func monthPowerLeft(_ p: StreetWidgetSnapshot.Power, currency: String, lang: String) -> Cap {
        if let over = powerOver(p, currency) {
            return Cap(text: L("电力多出 \(over)", "Power \(over) over", lang), bold: over)
        }
        let left = StreetWidgetMoney.whole(max(0, p.left), currency)
        return Cap(text: L("电力剩 \(left)", "Power left \(left)", lang), bold: left)
    }

    /// 右边那段：「还有 6 天」/ "6 days left"（词典「还有 # 天」"# days left"）。
    static func monthPowerRight(_ p: StreetWidgetSnapshot.Power, lang: String) -> Cap {
        let n = p.daysLeft
        return Cap(text: L("还有 \(n) 天", n == 1 ? "1 day left" : "\(n) days left", lang), bold: nil)
    }

    // MARK: 本月已花 · 兼容 1.0 补的两种锁屏（K3；稿图没有，1.0「Spent this month」有）

    /// 锁屏圆 · 本月已花的小字（圆的写法同 71「5 · 章 · 今天」：上面大数 = `monthAmount`，下面一句标签）：
    /// 「本月已花」/ "this month"；结账日不是 1 号 →「本期已花」/ "this period"。只是标签，不带新的数。
    static func monthCircleCaption(_ s: StreetWidgetSnapshot) -> String {
        s.month.billingDay == 1 ? L("本月已花", "this month", s.lang) : L("本期已花", "this period", s.lang)
    }

    /// 锁屏一行 · 本月已花：长条的数并成一行，写法同「今天」那一行（金额在前、后面 · 分段）——
    /// 「£2,130 · 比上月同期 +£118 · 电力剩 £286」/ "£2,130 · +£118 vs last month · power £286 left"；
    /// 两样都没有 →「£2,130 · 24 天」。一行多宽是系统给的（随机型），候选从长到短：从后往前去一段，最后只剩金额。
    static func monthInlineCandidates(_ s: StreetWidgetSnapshot) -> [String] {
        let amount = monthAmount(s)
        let parts = lockRectParts(s)
        let tail = parts.isEmpty ? [monthDays(s)] : parts
        var out: [String] = []
        for n in stride(from: tail.count, through: 1, by: -1) {
            out.append(([amount] + tail.prefix(n)).joined(separator: " · "))
        }
        out.append(amount)
        return out
    }

    // MARK: 没有快照（App 还没开过）

    static func emptyHint(_ lang: String) -> String { L("打开 Smart Tally 开街", "Open Smart Tally to start", lang) }
}
