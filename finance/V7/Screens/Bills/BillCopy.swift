//
//  BillCopy.swift
//  finance · v7 屏幕组 U9（固定账单）—— 27 / 28 / 38 / 49 / 50 上的字（纯函数，中英）
//
//  中文照 screens.html 的 27-bills / BILL_PAGE（28）/ 38-del-bill / 49-due / 50-due-sheet 那几段，
//  英文照 i18n-en-2.js「27 固定账单」「28 改一条」两节与 i18n-en-3.js「49 / 50 到日子」一节（键是中文原文，数字归一成 #）。
//  词典里没有的句子（新建态、停着的那条、几条同一天到…）是我补的，NOTES ③ 列了。
//  英文一律直引号：Noto Sans SC 把弯引号画成全角（U2 实拍「Nando’ s」），英文版也用它画。
//  数字全部由调用方从引擎算好传进来，这里只负责摆；`lang` 默认跟 App，单测钉死传。
//

import Foundation

// MARK: - 金额与日子

/// 金额 / 日期的写法（契约 §6 的口径：小票两位小数、总额整数、没有百分比、不跨币种求和）。
/// K2 起一行转调设计层的 `STMoney` / `STDates`（"£1,200.00"、"£1,278"，分组固定「,」、不跟设备地区漂），
/// 输出逐字不变（`STFormatParityTests` 钉着）；`code` / `bareWhole` / `year` 是这一组自己的。
enum BillFormat {

    /// 币种码规整（模板里存的码可能带空格 / 小写）。
    static func code(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// 「£1,200.00」（负数「−£35.00」）。
    static func exact(_ value: Double, _ code: String) -> String { STMoney.exact(value, code) }

    /// 「£1,278」（黑块大数、进账合计）。
    static func whole(_ value: Double, _ code: String) -> String { STMoney.whole(value, code) }

    /// 整数就不带小数（「£62」），否则照实（「£61.37」）：50 屏的几个数、49 纸条的「上回」。
    static func compact(_ value: Double, _ code: String) -> String { STMoney.compact(value, code) }

    /// 小票行里的数（不带币种符号、不带正负号）：「1,200.00」「15.99」「1,180」（日元没有小数）。
    static func plain(_ value: Double, _ code: String) -> String { STMoney.bare(value, code) }

    /// 只要整数的数（49 纸条例句「电费 62」）。
    static func bareWhole(_ value: Double) -> String {
        STMoney.bare(value, digits: 0)
    }

    /// 金额框左下那行：「£ GBP」；没有符号的币种只印三字母码。
    static func boxCurrency(_ code: String) -> String {
        let c = Self.code(code)
        let symbol = STMoney.symbol(c).trimmingCharacters(in: .whitespaces)
        return symbol == c ? c : "\(symbol) \(c)"
    }

    /// 「12.06」：两位月.两位日（下一张、停的那天、打过的第一张）。
    static func dot(_ d: Date) -> String { STDates.md(d) }

    /// 「2026」（小票头右边）。
    static func year(_ d: Date) -> String {
        String(StreetClock.calendar.component(.year, from: d))
    }

    /// 英文序数：6th / 21st / 22nd / 23rd / 11th（同 E3 回执里的写法）。
    static func ordinal(_ n: Int) -> String { STDates.ordinal(n) }

    /// 小票行左边那一格：「6 号」/「6th」。
    static func day(_ n: Int, lang: String = AppLanguage.current) -> String { STDates.dayOfMonth(n, lang: lang) }

    /// 「10 月」/「Oct」（50 屏「£58 · 10 月」）。
    static func month(_ d: Date, lang: String = AppLanguage.current) -> String {
        STDates.month(StreetClock.calendar.component(.month, from: d), lang: lang)
    }

}

// MARK: - 文案

enum BillCopy {

    /// 加粗的数前面垫一个不占宽的 U+2060（WORD JOINER）：`STRich.runs` 按「第一次出现」找加粗的字，
    /// 「从 08.14 起打过 4 张」里裸的「4」会先撞上日子里的那个 4。垫了这个就只认得这一处。
    static let boldMark = "\u{2060}"

    /// 「房东 · 自动缴」→「房东」：27 屏小票行与 50 屏标题只印备注的第一段（稿图 27「房子铺 · 房东 · 下一张 12.06」，
    /// 28 的 NOTE 是整句「房东 · 自动缴」）。空 = nil。
    static func shortNote(_ note: String?) -> String? {
        guard let note else { return nil }
        let first = note.components(separatedBy: "·").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return first.isEmpty ? nil : first
    }

    // MARK: 共用的字

    static func cancel(_ lang: String = AppLanguage.current) -> String { L("取消", "Cancel", lang) }
    static func done(_ lang: String = AppLanguage.current) -> String { L("改好", "Done", lang) }
    /// 泛泛的「卡纸了」。降级（账本库没打开）时账单页上的写入全部被拒，原因只可能是账本打不开 ——
    /// 所以这里直接换成现成的那句；28 页、账单的几个弹层都读它，调用点不用动。
    static func paperJam(_ lang: String = AppLanguage.current) -> String {
        LedgerWriteGate.failureLine(otherwise: L("出票口卡纸了，再来一次", "Paper jam, try again", lang), lang: lang)
    }
    static func goneLine(_ lang: String = AppLanguage.current) -> String {
        L("这条账单已经不在了（删了或撤销了），回执里能找回来。", "This bill is gone (deleted or undone). History can bring it back.", lang)
    }
    static func autoTag(_ lang: String = AppLanguage.current) -> String { L("自动", "AUTO", lang) }
    static func askTag(_ lang: String = AppLanguage.current) -> String { L("先问我", "ASK ME", lang) }
    static func stoppedTag(_ lang: String = AppLanguage.current) -> String { L("停", "PAUSED", lang) }
    static func bank(_ lang: String = AppLanguage.current) -> String { L("钱庄", "Bank", lang) }

    // MARK: 27 固定账单

    static func pageTitle(_ lang: String = AppLanguage.current) -> String { L("固定账单", "Fixed bills", lang) }
    static func backToSettings(_ lang: String = AppLanguage.current) -> String { L("设置", "Settings", lang) }

    /// 黑块左上「FIXED · 每月」。
    static func blockK(_ lang: String = AppLanguage.current) -> String { L("FIXED · 每月", "FIXED · MONTHLY", lang) }

    /// 黑块右上的灰标签「出 3 条 · 进 1 条 · 停 1 条」。
    static func blockTag(out: Int, income: Int, paused: Int, lang: String = AppLanguage.current) -> String {
        L("出 \(out) 条 · 进 \(income) 条 · 停 \(paused) 条", "\(out) OUT · \(income) IN · \(paused) PAUSED", lang)
    }

    /// 大数右边两行「每月出 3 条 / 进 £3,200 · 1 条」；没有固定进账只印第一行。
    static func blockSide(out: Int, incomeTotal: String, incomeCount: Int, lang: String = AppLanguage.current) -> String {
        let first = L("每月出 \(out) 条", "\(out) out each month", lang)
        guard incomeCount > 0 else { return first }
        return first + "\n" + L("进 \(incomeTotal) · \(incomeCount) 条", "in \(incomeTotal) · \(incomeCount)", lang)
    }

    /// 黑块左下「下一张 12.06 · 房租 £1,200 · 自动」；一条在跑的都没有就说没有。
    static func blockNext(date: String?, name: String, amount: String, auto: Bool,
                          lang: String = AppLanguage.current) -> String {
        guard let date else { return L("还没有在跑的账单", "No bills running", lang) }
        let mode = auto ? L("自动", "auto", lang) : L("先问我", "ask me", lang)
        return L("下一张 \(date) · \(name) \(amount) · \(mode)", "Next \(date) · \(name) \(amount) · \(mode)", lang)
    }

    /// 黑块右下「自动打 2 · 先问我 1」。
    static func blockModes(auto: Int, ask: Int, lang: String = AppLanguage.current) -> String {
        L("自动打 \(auto) · 先问我 \(ask)", "auto \(auto) · ask me \(ask)", lang)
    }

    static func runningTitle(_ lang: String = AppLanguage.current) -> String { L("在跑的", "Running", lang) }
    static func runningRight(_ n: Int, lang: String = AppLanguage.current) -> String {
        L("\(n) 条 · 点一行改", "\(n) · tap a row to edit", lang)
    }
    static func incomeTitle(_ lang: String = AppLanguage.current) -> String { L("固定进账", "Fixed income", lang) }
    static func incomeRight(_ n: Int, lang: String = AppLanguage.current) -> String {
        L("\(n) 条 · 进钱庄，不算花掉", "\(n) · goes to the Bank, not spending", lang)
    }
    static func stoppedTitle(_ lang: String = AppLanguage.current) -> String { L("停掉的", "Paused", lang) }
    static func stoppedRight(_ n: Int, lang: String = AppLanguage.current) -> String {
        L("\(n) 条 · 随时再开", "\(n) · resume any time", lang)
    }

    /// 小票头「BILLS · 每月」；别的币种那一张在后面带上币种码。
    static func receiptHead(currency: String? = nil, lang: String = AppLanguage.current) -> String {
        let head = L("BILLS · 每月", "BILLS · MONTHLY", lang)
        guard let currency else { return head }
        return head + " · " + currency
    }
    static func totalLabel(_ lang: String = AppLanguage.current) -> String { L("每月", "MONTHLY", lang) }
    static func stoppedTM(_ lang: String = AppLanguage.current) -> String { L("停了", "paused", lang) }

    /// 在跑的账单一行的小字：店 · 备注第一段 ·（先问我）为什么问 ·（开了算进电力）· 下一张。
    static func runningSub(shop: String, note: String?, askFirst: Bool, countsInPower: Bool, next: String,
                           lang: String = AppLanguage.current) -> String {
        var parts = [shop]
        if let note = shortNote(note) { parts.append(note) }
        if askFirst {
            parts.append(L("金额会变，到日子掌柜贴纸条问一句再打", "varies, so the Keeper asks on the day", lang))
        }
        if countsInPower { parts.append(L("算进电力", "counts toward power", lang)) }
        parts.append(L("下一张 \(next)", "next \(next)", lang))
        return parts.joined(separator: " · ")
    }

    /// 固定进账一行的小字：「钱庄 · 公司 · 下一张 12.20 · 到了掌柜提一句电力建议」（最后一句只有工资才有）；停着的写「停了」。
    static func incomeSub(from: String, next: String?, salary: Bool, lang: String = AppLanguage.current) -> String {
        var parts = [bank(lang)]
        let who = from.trimmingCharacters(in: .whitespacesAndNewlines)
        if !who.isEmpty { parts.append(who) }
        if let next {
            parts.append(L("下一张 \(next)", "next \(next)", lang))
            if salary {
                parts.append(L("到了掌柜提一句电力建议", "the Keeper suggests a power figure when it lands", lang))
            }
        } else {
            parts.append(L("停了", "paused", lang))
        }
        return parts.joined(separator: " · ")
    }

    /// 停掉的一行：「订阅铺 · 10.01 停的 · 之前打过 2 张」（停的那天不知道就不印）。
    static func stoppedSub(shop: String, stoppedOn: String?, printed: Int, lang: String = AppLanguage.current) -> String {
        var parts = [shop]
        if let stoppedOn { parts.append(L("\(stoppedOn) 停的", "paused \(stoppedOn)", lang)) }
        parts.append(printed > 0 ? L("之前打过 \(printed) 张", "\(printed) printed before", lang)
                                 : L("还没打过", "none printed", lang))
        return parts.joined(separator: " · ")
    }

    /// 页底那段说明（27 稿图原句）。
    static func footNote(_ lang: String = AppLanguage.current) -> String {
        L("到日子自动打一张小票，盖章照盖；不算电力（电力 = 预算减固定账单）。金额会变的选「先问我」。停掉的留着，随时再开。",
          "On the day a receipt prints itself, stamp included; not in power (power = budget minus fixed bills). Pick \"ask me\" for amounts that vary. Paused ones stay here, resume any time.",
          lang)
    }

    /// 一条都没有时「在跑的」下面那句（我补的）。
    static func emptyRunning(_ lang: String = AppLanguage.current) -> String {
        L("还没有固定账单。房租、订阅这类每月都有的，点「加一条」。", "No fixed bills yet. Rent, subscriptions, anything monthly: tap Add one.", lang)
    }

    static func addOne(_ lang: String = AppLanguage.current) -> String { L("加一条", "Add one", lang) }

    // MARK: 28 改一条

    static func backToBills(_ lang: String = AppLanguage.current) -> String { L("固定账单", "Fixed bills", lang) }

    /// 28 返回钮上的字 = 按了真的会回到的地方（FX-F · Q3）。
    /// 掌柜带去页面办（`AssistantPageHandoff.go`：`go(.keeper)` + `push(.bill)`）时这一页压在掌柜频道的根上，返回回到聊天 ⇒「掌柜」；
    /// 别的入口（设置 → 固定账单 → 这一条，稿图 27 → 28）照旧「固定账单」。退场那一拍栈里已经没有这一页：栈空了就是从根上退的。
    /// 进账档撞上了已有的一条、点那一行进去改它（`.bill(那一条)` 压在 `.bill(newID)` 上）：返回回到的是「加一条」（草稿还在），
    /// 这条判断在下面按频道的判断之前。退场那一拍栈里已经没有这一页：栈顶就是加一条的页，也写「加一条」。
    /// `revealed`（iPhone Duo · D5b）：掌柜栈退空之后露出来的频道 —— 页面传 `router.backLabelChannel`。一格时它在掌柜频道里就是 `.keeper`，
    /// 和原来写死的 `.keeper` 同一个值；两格时掌柜层退空露出右格的 `mainChannel`，字写那一格的名字（契约 §3.2 末条）。不给（旧调用、单测）= `.keeper`。
    static func backLabel(path: [STRoute], channel: STChannel, billID: UUID, revealed: STChannel? = nil,
                          lang: String = AppLanguage.current) -> String {
        if billID != BillPage.newID {
            if let index = path.lastIndex(of: .bill(billID)) {
                if index > 0, path[index - 1] == .bill(BillPage.newID) { return addOne(lang) }
            } else if path.last == .bill(BillPage.newID) {
                return addOne(lang)
            }
        }
        let keeper = (revealed ?? .keeper).title(english: !lang.hasPrefix("zh"))
        guard channel == .keeper else { return backToBills(lang) }
        if let index = path.lastIndex(of: .bill(billID)) { return index == 0 ? keeper : backToBills(lang) }
        return path.isEmpty ? keeper : backToBills(lang)
    }
    /// 新建页标题（两档都叫这个）。英文原来叫 New bill，有了进账档就不对了，改成 Add one（和 27 那颗钮同一个字）。
    static func newTitle(_ lang: String = AppLanguage.current) -> String { L("加一条", "Add one", lang) }

    /// 店招上那行小字：「BILL · 固定账单」；固定进账「IN · 固定进账」；新建态「BILL · 加一条」。
    static func signSmall(income: Bool, isNew: Bool = false, lang: String = AppLanguage.current) -> String {
        if isNew { return L("BILL · 加一条", "BILL · NEW", lang) }
        return income ? L("IN · 固定进账", "IN · FIXED INCOME", lang) : L("BILL · 固定账单", "BILL · FIXED", lang)
    }
    static func signNoShop(_ lang: String = AppLanguage.current) -> String { L("哪家店？", "Which shop?", lang) }

    static func editTag(_ lang: String = AppLanguage.current) -> String { L("改", "edit", lang) }
    static func dayTag(_ lang: String = AppLanguage.current) -> String { L("改日期", "change day", lang) }
    static func moveTag(_ lang: String = AppLanguage.current) -> String { L("换店", "move", lang) }

    /// DAY 一行「每月 6 号 · 下一张 12.06」/「6th monthly · next 12.06」。新建态只有几号：「每月 6 号」。
    static func dayValue(day: Int, next: String?, lang: String = AppLanguage.current) -> String {
        guard let next else { return L("每月 \(day) 号", "\(BillFormat.ordinal(day)) monthly", lang) }
        return L("每月 \(day) 号 · 下一张 \(next)", "\(BillFormat.ordinal(day)) monthly · next \(next)", lang)
    }

    static func namePlaceholder(_ lang: String = AppLanguage.current) -> String { L("比如 房租", "e.g. Rent", lang) }
    static func amountPlaceholder(_ lang: String = AppLanguage.current) -> String { L("每月多少", "How much a month", lang) }
    static func dayPlaceholder(_ lang: String = AppLanguage.current) -> String { L("每月几号", "Which day each month", lang) }
    static func shopPlaceholder(_ lang: String = AppLanguage.current) -> String { L("不选就按名字猜", "Pick one, or I'll guess", lang) }
    static func notePlaceholder(_ lang: String = AppLanguage.current) -> String { L("写一句（可不写）", "Add a note (optional)", lang) }

    static func autoLabel(_ lang: String = AppLanguage.current) -> String { L("到日子自动打小票", "Print the receipt automatically", lang) }
    static func autoSmall(_ lang: String = AppLanguage.current) -> String {
        L("关掉就变成到日子先问我一句，确认了再打", "Off = the Keeper asks on the day and prints once you confirm", lang)
    }
    static func powerLabel(_ lang: String = AppLanguage.current) -> String { L("算进电力", "Count toward power", lang) }
    static func powerSmall(_ lang: String = AppLanguage.current) -> String {
        L("默认不算：电力 = 预算减固定账单", "Off by default: power = budget minus fixed bills", lang)
    }

    static func pause(_ lang: String = AppLanguage.current) -> String { L("停掉", "Pause", lang) }
    static func resume(_ lang: String = AppLanguage.current) -> String { L("再开", "Resume", lang) }
    static func save(_ lang: String = AppLanguage.current) -> String { L("保存", "Save", lang) }
    static func add(_ lang: String = AppLanguage.current) -> String { L("加上", "Add", lang) }
    static func deleteLink(_ lang: String = AppLanguage.current) -> String {
        L("删除这条（已打的小票不删）", "Delete this bill (printed receipts stay)", lang)
    }

    /// 28 掌柜那一句要的事实。
    struct BubbleFacts: Equatable {
        /// 打过几张（`BillsEngine.postedReceipts`）。
        var printed: Int
        /// 打过的第一张那天「08.06」（打过才有）。
        var since: String?
        /// 打过的小票都在哪家店（都在一家才有：「房子铺」/「钱庄」）。
        var oneShop: String?
        /// 分在几家店（不止一家时）。
        var shopCount: Int = 1
        /// 下一张「12.06」。
        var next: String
        var askFirst: Bool
        var isActive: Bool
    }

    /// 28 掌柜那一句。打过：「从 08.06 起打过 **4** 张，都在房子铺里。改了日期下个月生效；停掉只是不再自动打，已打的小票一张不动。」（稿图原句）；
    /// 先问我的「停掉就不再到日子问你」；停着的、还没打过的、新建态的句子是我补的。
    static func bubble(_ f: BubbleFacts, lang: String = AppLanguage.current) -> STStripPart {
        let n = boldMark + "\(f.printed)"
        if !f.isActive {
            let text = f.printed > 0
                ? L("停着：不自动打、也不问。之前打过 \(n) 张，一张不动；「再开」从下一个日子接着打，停着的那几期不补。",
                    "Paused: no auto receipts, no asking. The \(n) printed before stay as they are; Resume picks up from the next day, paused months aren't back-filled.", lang)
                : L("停着：不自动打、也不问。「再开」从下一个日子接着打，停着的那几期不补。",
                    "Paused: no auto receipts, no asking. Resume picks up from the next day, paused months aren't back-filled.", lang)
            return STStripPart(text, bold: f.printed > 0 ? [n] : [])
        }
        let tail = f.askFirst
            ? L("改了日期下个月生效；停掉就不再到日子问你，已打的小票一张不动。",
                "A new day applies next month; pausing stops the asking, nothing already printed changes.", lang)
            : L("改了日期下个月生效；停掉只是不再自动打，已打的小票一张不动。",
                "A new day applies next month; pausing only stops the auto receipts, nothing already printed changes.", lang)
        guard f.printed > 0, let since = f.since else {
            return STStripPart(L("还没打过小票，第一张 \(f.next)。", "Nothing printed yet; the first one is \(f.next). ", lang) + tail)
        }
        let whereZh: String
        let whereEn: String
        if let shop = f.oneShop {
            whereZh = f.printed == 1 ? "在\(shop)里" : "都在\(shop)里"
            whereEn = f.printed == 1 ? "in the \(shop)" : "all in the \(shop)"
        } else {
            whereZh = "分在 \(f.shopCount) 家店里"
            whereEn = "across \(f.shopCount) shops"
        }
        let noun = f.printed == 1 ? "receipt" : "receipts"
        let head = L("从 \(since) 起打过 \(n) 张，\(whereZh)。", "Printed since \(since): \(n) \(noun), \(whereEn). ", lang)
        return STStripPart(head + tail, bold: [n])
    }

    /// 新建态那一句（我补的）。
    static func newBubble(_ lang: String = AppLanguage.current) -> STStripPart {
        STStripPart(L("加上之后，第一张在下一个那天打（今天正好是那天就排到下个月）。金额会变的，关掉「到日子自动打小票」，到日子我先问你。",
                      "Once added, the first one prints on the next such day (if that's today, next month). For amounts that vary, turn off auto print and I'll ask you on the day.",
                      lang))
    }

    // MARK: 28 的四个弹层（NAME 32 同款 / AMOUNT 41 同款 / NOTE 39 同款 / 新建态的 DAY 35 同款）

    static func nameSheetTitle(name: String?, lang: String = AppLanguage.current) -> String {
        guard let name else { return L("名字", "Name", lang) }
        return L("改名 · \(name)", "Rename · \(name)", lang)
    }
    static func nameSheetSub(isNew: Bool, lang: String = AppLanguage.current) -> String {
        isNew ? L("打出来的小票，商家就写这个名字", "Receipts will show this name", lang)
              : L("以后打的小票用新名字；已打的小票不改", "New receipts use the new name; printed ones keep theirs", lang)
    }
    /// NAME 一行右边的灰标签「打过 4 张」（32 屏那里是「9 次 · £42」：提醒改的是谁）。
    static func printedGhost(_ n: Int, lang: String = AppLanguage.current) -> String? {
        n > 0 ? L("打过 \(n) 张", "\(n) printed", lang) : nil
    }

    static func amountSheetTitle(name: String?, lang: String = AppLanguage.current) -> String {
        guard let name else { return L("每月金额", "Monthly amount", lang) }
        return L("\(name) · 每月金额", "\(name) · monthly amount", lang)
    }
    static func amountSheetSub(current: String?, lang: String = AppLanguage.current) -> String {
        guard let current else { return L("先问我的账单，到日子还能改这一回的数", "Ask-me bills can still change on the day", lang) }
        return L("现在 \(current) · 下一张起按新的打", "Now \(current) · applies from the next one", lang)
    }
    /// 金额框左下「£ GBP / 月」（41 屏「£ GBP / 月」）。
    static func perMonthBox(_ box: String, lang: String = AppLanguage.current) -> String {
        L("\(box) / 月", "\(box) / MONTH", lang)
    }
    static func nowChip(_ money: String, lang: String = AppLanguage.current) -> String { L("\(money) · 现在", "\(money) · now", lang) }
    static func monthChip(_ money: String, month: String) -> String { "\(money) · \(month)" }
    static func amountConfirm(_ money: String, lang: String = AppLanguage.current) -> String {
        L("就 \(money) / 月", "\(money) / month", lang)
    }

    static func noteSheetTitle(name: String?, lang: String = AppLanguage.current) -> String {
        guard let name else { return L("备注", "Note", lang) }
        return L("改备注 · \(name)", "Edit note · \(name)", lang)
    }
    static func noteSheetSub(_ lang: String = AppLanguage.current) -> String {
        L("只记在账单上，打出来的小票不带", "Kept on the bill; printed receipts don't carry it", lang)
    }
    static func oftenLabel(_ lang: String = AppLanguage.current) -> String { L("常写", "Often", lang) }

    static func daySheetTitle(_ lang: String = AppLanguage.current) -> String { L("每月几号", "Which day of the month", lang) }
    static func daySheetSub(_ lang: String = AppLanguage.current) -> String {
        L("第一张从下一个那天起打 · 今天不打", "The first one prints on the next such day, not today", lang)
    }
    /// 35 稿图原句。
    static func dayShortMonthNote(_ lang: String = AppLanguage.current) -> String {
        L("选 29、30、31 的月份不够长时，那个月按月底算。",
          "If a month is too short for the 29th, 30th or 31st, that month uses its last day.", lang)
    }
    static func dayConfirm(_ day: Int?, lang: String = AppLanguage.current) -> String {
        guard let day else { return L("选一天", "Pick a day", lang) }
        if day == 31 { return L("就月底", "Month end", lang) }
        return L("就 \(day) 号", "The \(BillFormat.ordinal(day))", lang)
    }

    // MARK: 28 加一条 · 进账档（稿图 192–196；英文照 i18n-en-10.js）

    /// 店招下面那排两档开关。
    static func modeBill(_ lang: String = AppLanguage.current) -> String { L("账单 · 每月付的", "BILL · OUT EACH MONTH", lang) }
    static func modeIncome(_ lang: String = AppLanguage.current) -> String { L("进账 · 每月进的", "INCOME · IN EACH MONTH", lang) }
    /// 进账档店招上那行小字（店名是「钱庄」，不能点）。
    static func incomeSignSmall(_ lang: String = AppLanguage.current) -> String { L("IN · 加一条", "IN · NEW", lang) }
    /// 来源那排的前缀（同 45）。
    static func incomeFromLabel(_ lang: String = AppLanguage.current) -> String { L("来源", "From", lang) }
    static func incomeFromPlaceholder(_ lang: String = AppLanguage.current) -> String { L("谁给的（可不写）", "Who it's from (optional)", lang) }
    /// DAY 一行「每月 1 号 · 第一张 12.01」/「1st monthly · first 12.01」。
    static func incomeDayValue(day: Int, first: String, lang: String = AppLanguage.current) -> String {
        L("每月 \(day) 号 · 第一张 \(first)", "\(BillFormat.ordinal(day)) monthly · first \(first)", lang)
    }
    static func incomeAutoLabel(_ lang: String = AppLanguage.current) -> String { L("到日子自动进", "Auto-log on the day", lang) }
    static func incomeAutoSmall(_ lang: String = AppLanguage.current) -> String {
        L("关掉就变成到日子先问我一句，确认了再进", "Off = the Keeper asks on the day and logs it once you confirm", lang)
    }

    /// 进账档掌柜那一句（UI-SPEC §3.26 第 1、2 件那张四句的表；英文照 i18n-en-10.js）。
    /// 填齐了、没撞上 = 一种情况一句、都成立就都说，先后不变，句与句之间中文不加空格、英文一个空格：
    /// ① 开头，看开关 ② 来源是工资、金库设了自动存才有（开关开着关着都有）③「现在不记账。」（都有）④ 这个月那天已经过了或就是今天才有。
    /// 加粗是按「第一次出现」找的（`STRich.runs`，按给的先后顺序往后找），所以 bold 数组的顺序 = 在句子里出现的顺序：
    /// ① 里的日子、② 里每个「金额 → 目标」各自加粗（分隔符不加粗）、③ 整句；④ 不加粗。
    static func incomeBubble(_ say: BillIncomeSay, lang: String = AppLanguage.current) -> STStripPart {
        switch say {
        case .empty:
            let text = L("这里只设日程，现在不记账，第一张到日子才进。今天这一笔也要记，去钱庄「记一笔进账」，把「每月重复」打开。",
                         "This only sets the schedule; nothing is logged now. The first one comes in on its day. To log today's too, use Log income in the Bank and turn on Repeat monthly.",
                         lang)
            return STStripPart(text, bold: [L("现在不记账", "nothing is logged now", lang)])
        case .duplicate:
            return STStripPart(L("已经有一条一样的在跑了：同一个来源、同一天只留一条。要改金额、日子，去改下面那一条。",
                                 "One like this is already running: same source, same day, only one is kept. To change the amount or day, edit the one below.",
                                 lang))
        case .compose(let first, let auto, let saves, let passed):
            let join = L("", " ", lang)
            var sentences: [String] = []
            var bold: [String] = [first]
            // ① 开头：看开关
            sentences.append(auto
                ? L("加上之后，第一张 \(first) 自动进钱庄，不算花掉、不进电力。",
                    "Once added, the first one auto-logs on \(first) into the Bank; not spending, not power.", lang)
                : L("加上之后，\(first) 那天我贴一张纸条问你，填了这一回的数再进。",
                    "Once added, on \(first) I'll ask with a note; it logs once you fill in the amount.", lang))
            // ② 来源是工资、金库设了自动存才有
            if !saves.isEmpty {
                let list = saves.joined(separator: L("、", ", ", lang))
                sentences.append(L("工资一到，照金库设的自动存 \(list)。", "On payday the Vault auto-saves \(list).", lang))
                bold += saves
            }
            // ③ 都有
            let none = L("现在不记账。", "Nothing is logged now.", lang)
            sentences.append(none)
            bold.append(none)
            // ④ 第一张不落在这个月才有
            if passed {
                sentences.append(L("这个月那一笔要记，去钱庄「记一笔进账」。", "To log this month's, use Log income in the Bank.", lang))
            }
            return STStripPart(sentences.joined(separator: join), bold: bold)
        }
    }

    /// 撞上那一行的粗字「工资 · 公司 · 每月 20 号」：谁给的是空的、或和来源名一样就不印那一段。
    static func incomeDupLabel(source: String, from: String, day: Int, lang: String = AppLanguage.current) -> String {
        let who = from.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts = [source]
        if !who.isEmpty, who != source { parts.append(who) }
        parts.append(L("每月 \(day) 号", "\(BillFormat.ordinal(day)) monthly", lang))
        return parts.joined(separator: " · ")
    }
    /// 小字「自动进 · 下一张 12.20 · 点这儿去改这一条」。
    static func incomeDupSmall(askFirst: Bool, next: String, lang: String = AppLanguage.current) -> String {
        let mode = askFirst ? L("先问我", "ask me", lang) : L("自动进", "auto-log", lang)
        return L("\(mode) · 下一张 \(next) · 点这儿去改这一条", "\(mode) · next \(next) · tap to edit this one", lang)
    }

    /// 进账档的三张小弹层（FROM / AMOUNT / DAY 的字；NOTE 和账单档同一张）。
    static func fromSheetTitle(_ lang: String = AppLanguage.current) -> String { L("谁给的", "Who it's from", lang) }
    static func fromSheetSub(_ lang: String = AppLanguage.current) -> String {
        L("进账那一行上写这个名字", "The income row shows this name", lang)
    }
    static func incomeAmountSheetSub(_ lang: String = AppLanguage.current) -> String {
        L("先问我的进账，到日子还能改这一回的数", "Ask-me income can still change on the day", lang)
    }
    static func incomeDaySheetSub(_ lang: String = AppLanguage.current) -> String {
        L("第一张从下一个那天起进 · 今天不进", "The first one comes in on the next such day, not today", lang)
    }

    // MARK: 38 删一条

    static func deleteTitle(name: String, lang: String = AppLanguage.current) -> String {
        L("删除「\(name)」这条？", "Delete the \"\(name)\" bill?", lang)
    }
    static func deleteSub(_ lang: String = AppLanguage.current) -> String {
        L("删的是日程，不是小票", "This deletes the schedule, not the receipts", lang)
    }
    static func deleteButton(_ lang: String = AppLanguage.current) -> String { L("删除", "Delete", lang) }

    /// 38 的单子：已打的小票 / 以后 / 电力 / 后悔了（稿图四行；开了「算进电力」、固定进账、一张没打过的那几句是我补的）。
    static func deleteLines(printed: Int, shop: String, day: Int, countsInPower: Bool, income: Bool,
                            lang: String = AppLanguage.current) -> [(String, String)] {
        let kept = printed > 0
            ? L("\(printed) 张留着，\(shop)里照样有", "\(printed) kept, still in the \(shop)", lang)
            : L("一张都还没打", "none printed yet", lang)
        let power: String
        if income {
            power = L("不变（进账本来就不算）", "unchanged (income never counts)", lang)
        } else if countsInPower {
            power = L("不变（已打的照算）", "unchanged (printed ones still count)", lang)
        } else {
            power = L("不变（本来就不算）", "unchanged (never counted)", lang)
        }
        return [
            (L("已打的小票", "Printed receipts", lang), kept),
            (L("以后", "From now on", lang),
             L("\(day) 号不再自动打，也不问", "nothing on the \(BillFormat.ordinal(day)), no asking either", lang)),
            (L("电力", "Power", lang), power),
            // 「20 条」= 回执页（52）列的最近 20 条（UI-SPEC §3.14「所有『能撤销』说的就是这 20 条」）。
            (L("后悔了", "Changed your mind?", lang), L("20 条回执里能撤销", "undo from the last 20 history items", lang)),
        ]
    }

    // MARK: 50 打这张

    /// 标题「Octopus Energy · 电费」（备注取第一段；没写备注只印名字）。
    static func dueTitle(merchant: String, note: String?) -> String {
        guard let n = shortNote(note) else { return merchant }
        return "\(merchant) · \(n)"
    }

    /// 副标题「每月 24 号 · 先问我 · 房子铺 · 上回 £62.00」。
    static func dueSub(day: Int, askFirst: Bool, shop: String, last: String, lang: String = AppLanguage.current) -> String {
        let mode = askFirst ? L("先问我", "ask me", lang) : L("自动", "auto", lang)
        return L("每月 \(day) 号 · \(mode) · \(shop) · 上回 \(last)",
                 "Monthly on the \(BillFormat.ordinal(day)) · \(mode) · \(shop) · last time \(last)", lang)
    }

    /// 金额框左下「£ GBP · 这回」。
    static func thisTimeBox(_ box: String, lang: String = AppLanguage.current) -> String {
        L("\(box) · 这回", "\(box) · THIS TIME", lang)
    }
    static func lastChip(_ money: String, lang: String = AppLanguage.current) -> String { L("\(money) · 上回", "\(money) · last time", lang) }
    static func averageChip(_ money: String, lang: String = AppLanguage.current) -> String { L("平均 \(money)", "avg \(money)", lang) }

    /// 50 的单子：小票 / 电力 / 下一张。
    static func dueLines(shop: String, countsInPower: Bool, income: Bool, askFirst: Bool, next: String,
                         lang: String = AppLanguage.current) -> [(String, String)] {
        let power: String
        if income {
            power = L("不算（进账）", "not counted (income)", lang)
        } else if countsInPower {
            power = L("算进去（这条开着「算进电力」）", "counted (this bill counts toward power)", lang)
        } else {
            power = L("不算（固定账单）", "not counted (fixed bill)", lang)
        }
        let nextLine = askFirst
            ? L("\(next) 再问 · 想改成自动去固定账单", "asks again \(next) · switch to auto under Fixed bills", lang)
            : L("\(next) 自动打", "prints itself \(next)", lang)
        return [
            (L("小票", "Receipts", lang),
             L("记在今天 · \(shop) · 标「固定」· +1 章", "dated today · \(shop) · marked FIXED · +1 stamp", lang)),
            (L("电力", "Power", lang), power),
            (L("下一张", "Next", lang), nextLine),
        ]
    }

    static func skipButton(_ lang: String = AppLanguage.current) -> String { L("这月没有 · 跳过", "None this month · skip", lang) }
    static func printButton(_ money: String, lang: String = AppLanguage.current) -> String {
        L("就 \(money) · 打小票", "\(money) · print", lang)
    }

    // MARK: 49 到日子了（街区的纸条，U1 调）

    /// 49 纸条（U1 的 `StreetHomeModel` 调）：small「FIXED · 到日子了 · 每月 24 号 · 先问我」；
    /// 正文「**Octopus Energy 电费** 上回 £62，这回多少？说一句「电费 62」也行；没有就跳过。」；钮「打这张」。
    /// 例句的数 = 上回的整数（稿图写「电费 68」，68 不来自任何数据 —— FIXTURE §8-8：上回 = 模板金额 £62，同 U1 的判定）。
    static func dueNoteText(_ note: DueNote, lang: String = AppLanguage.current) -> (small: String, text: STStripPart, button: String) {
        let bill = note.bill
        let code = BillFormat.code(bill.currency)
        return dueNoteText(merchant: bill.merchant, note: bill.note, day: BillsModel.anchorDay(bill),
                           last: BillFormat.compact(note.lastAmount, code),
                           sayAmount: BillFormat.bareWhole(note.lastAmount), lang: lang)
    }

    /// 同上，参数是摊开的事实（单测用）。
    static func dueNoteText(merchant: String, note: String?, day: Int, last: String, sayAmount: String,
                            lang: String = AppLanguage.current) -> (small: String, text: STStripPart, button: String) {
        let small = L("FIXED · 到日子了 · 每月 \(day) 号 · 先问我",
                      "FIXED · DUE TODAY · MONTHLY ON THE \(BillFormat.ordinal(day).uppercased()) · ASK ME", lang)
        let short = shortNote(note)
        let name = [merchant, short ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
        let say = short ?? merchant
        let text = L("\(name) 上回 \(last)，这回多少？说一句「\(say) \(sayAmount)」也行；没有就跳过。",
                     "\(name) Last time \(last). How much this time? Just saying \"\(say) \(sayAmount)\" works too; nothing this month? Skip it.",
                     lang)
        return (small, STStripPart(text, bold: [name]), L("打这张", "Print it", lang))
    }

    /// 几条同一天到：合成一张（UI-SPEC §3.14「几条同一天到就一张纸条「2 条到日子了」，弹层一张接一张」）。
    /// 一条 = `dueNoteText`；没有 = nil。钮开第一条，50 打完 / 跳过自动接下一条（`DueBillSheet`）。
    static func dueNotesText(_ notes: [DueNote], lang: String = AppLanguage.current) -> (small: String, text: STStripPart, button: String)? {
        guard let first = notes.first else { return nil }
        if notes.count == 1 { return dueNoteText(first, lang: lang) }
        let names = notes.map { d in [d.bill.merchant, shortNote(d.bill.note) ?? ""].filter { !$0.isEmpty }.joined(separator: " ") }
        return dueManyText(names: names, lang: lang)
    }

    static func dueManyText(names: [String], lang: String = AppLanguage.current) -> (small: String, text: STStripPart, button: String) {
        let list = names.joined(separator: L("、", ", ", lang))
        let small = L("FIXED · \(names.count) 条到日子了 · 先问我", "FIXED · \(names.count) DUE TODAY · ASK ME", lang)
        let text = L("\(list) 到日子了，一张一张打；这月没有的就跳过。",
                     "\(list) are due. Print them one by one; skip any that didn't come this month.", lang)
        return (small, STStripPart(text, bold: [list]), L("打这张", "Print it", lang))
    }
}
