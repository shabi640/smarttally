//
//  LedgerWall.swift
//  finance · v7 屏幕组 U4（账本频道 · 10 / 63 屏的墙、条、大额）
//
//  这里全是纯函数（输入是值类型 `LedgerReceipt`，不碰库），单测直接喂数：
//  · `LedgerReceipt`：从 `Transaction` 抄出账本要的几格（取一次、到处用）。
//  · 格子状态映射（UI-SPEC §3.6 / kit.css `.day`）：
//      收摊了（`DayCloseEngine` 的 `.closed`）→ sealed（纸白 + 右下荧光黄封）；
//      今天没收 → today（荧光黄外框「今天」）；过去有小票没收 → open（黑底荧光边「未收摊」）；
//      过去一张都没有 → miss（虚线「没登记」，金额写「—」）；还没到 → future（静噪）；
//      开街（`firstOpenAt`）之前、没收过的日子 → 也画静噪（`.beforeOpen`），不写「没登记」、不算「漏」。
//      叠加：big（那天有单张 ≥ 大额阈值，橙边）、pay（那天进了工资，右上绿「+」）、m1（结账日制下跨进新的日历月那格，「12·1」）。
//      ⚠️ 今天已经收了摊 → 只给 sealed，不叠 today：设计层 `STDayCell` 的 today 底是黑的、sealed 的金额字也是黑的，叠起来夜街看不见金额。
//  · 格子里的金额：那天算进花掉的小票合计（`countsTowardSpending`），**主币种**；那天没有主币种、只有外币 → 印那个外币（一格一个币种，
//    ⛔ 不相加）；整数、half-down（`LedgerFormat.cell`）。
//  · 大额阈值（简报「口径你定」）：本期、这个币种、算进花掉的**单张正数**小票的中位数 × 3，且不低于一个下限
//    （小数币种 100、无小数币种 10,000 —— 日元的 100 只有几十便士）。夹具 11 月：中位数 × 3 < 100 ⇒ 阈值 100，只有 6 号（房租 £1,200）过线，
//    与 10 屏只有 6 号橙边一致。
//  · 条（strip，10 / 63 屏墙下面那一行）：「24 天 · £2,098 │ 收摊 21 · 漏 2 │ 电力剩 £318」；没设电力（看看派）第三段是「最大 £1,246」
//    （本期最大的一天，UI-SPEC §7 10 屏括注）。「漏」= 本期到昨天为止没收摊的天数（未收摊 + 没登记，10 屏 9 号 + 23 号 = 2）。
//

import Foundation

// MARK: - 一张小票（值类型）

struct LedgerReceipt: Hashable, Identifiable, Sendable {
    var id: UUID
    var date: Date
    var createdAt: Date
    var amount: Double
    /// trim + 大写的币种码
    var currency: String
    /// `Transaction.category`（默认店是英文规范名）
    var shop: String
    var merchant: String
    var note: String
    var source: String?
    var entryKind: String?
    /// 算进「花掉」（v7：只有普通小票 / 退款）
    var counts: Bool
    var isLate: Bool

    init(id: UUID = UUID(), date: Date, createdAt: Date? = nil, amount: Double, currency: String = "GBP",
         shop: String, merchant: String = "", note: String = "", source: String? = nil,
         entryKind: String? = nil, counts: Bool? = nil, isLate: Bool = false) {
        self.id = id; self.date = date; self.createdAt = createdAt ?? date; self.amount = amount
        self.currency = LedgerReceipt.code(currency); self.shop = shop; self.merchant = merchant; self.note = note
        self.source = source; self.entryKind = entryKind
        self.counts = counts ?? (entryKind == nil)
        self.isLate = isLate
    }

    init(_ t: Transaction) {
        self.init(id: t.id, date: t.date, createdAt: t.createdAt, amount: t.amount, currency: t.currencyCode,
                  shop: t.category, merchant: t.merchant, note: t.note ?? "", source: t.source,
                  entryKind: t.entryKind, counts: t.countsTowardSpending, isLate: t.isLateEntry)
    }

    static func code(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// 工资进账（10 / 63 屏 20 号那格的「+ 发薪」）：进账行、来源是工资。别的进账（转账、利息）不标。
    var isSalary: Bool {
        entryKind == LedgerEntryKind.income.rawValue && shop == IncomeSource.salary.rawValue
    }

    /// 固定账单自动打的（`source == "bill"`；电力不算它们）。
    var isBill: Bool { source == ReceiptSource.bill }

    /// 本地日历的 dayKey。
    var dayKey: String { StreetClock.dayKey(date) }
}

// MARK: - 格子

/// 账本里一天的状态（`DayStatus` 去掉关联的模型，纯值）。
enum LedgerDayState: Hashable, Sendable {
    case closed, open, missed, future
    /// 开街（`StreetSettings.firstOpenAt`）之前、也没收过摊的日子：画成静噪、不写「没登记」、不算「漏」
    /// （月中第一次打开的人，前半个月不该是一排虚线）。
    case beforeOpen

    init(_ s: DayStatus) {
        switch s {
        case .closed: self = .closed
        case .open: self = .open
        case .missed: self = .missed
        case .future: self = .future
        }
    }
}

enum LedgerWall {

    /// 一格的输入。
    struct DayInput: Hashable, Sendable {
        var date: Date
        var dayKey: String
        var state: LedgerDayState
        var isToday: Bool
        /// 那天要印的金额（nil = 不印）与它的币种
        var total: Double?
        var currency: String
        var isBig: Bool
        var isPayday: Bool
        /// 结账日制下跨进新的日历月那一格（「12·1」）
        var isMonthStart: Bool
    }

    /// 一格 → `STWallDay`（见文件头的映射）。
    static func cell(_ d: DayInput, calendar: Calendar = StreetClock.calendar) -> STWallDay {
        let c = calendar.dateComponents([.month, .day], from: d.date)
        let day = c.day ?? 0
        let label = d.isMonthStart ? "\(c.month ?? 0)·\(day)" : "\(day)"
        var state: Set<STDayState> = []
        if d.isMonthStart { state.insert(.m1) }
        var amount: String?
        switch d.state {
        case .future, .beforeOpen:
            state.insert(.future)
        case .missed:
            state.insert(.miss)
            amount = "—"
        case .open:
            state.insert(d.isToday ? .today : .open)
            amount = LedgerFormat.cell(d.total ?? 0, d.currency)
        case .closed:
            state.insert(.sealed)
            amount = LedgerFormat.cell(d.total ?? 0, d.currency)
        }
        if d.isBig && (d.state == .closed || d.state == .open) { state.insert(.big) }
        if d.isPayday && d.state != .future && d.state != .beforeOpen { state.insert(.pay) }
        return STWallDay(d: label, amount: amount, state: state)
    }

    /// 那天印哪个币种的数：有主币种的花销印主币种；只有外币就印外币里码最小的那个；什么都没有印主币种的 0。
    static func dayAmount(_ receipts: [LedgerReceipt], home: String) -> (total: Double, currency: String) {
        let spending = receipts.filter(\.counts)
        let homeCode = LedgerReceipt.code(home)
        let homeRows = spending.filter { $0.currency == homeCode }
        if !homeRows.isEmpty {
            return (MoneyRounding.displaySum(homeRows.map(\.amount), times: 1, to: homeCode), homeCode)
        }
        let others = Set(spending.map(\.currency)).sorted()
        if let code = others.first {
            let rows = spending.filter { $0.currency == code }
            return (MoneyRounding.displaySum(rows.map(\.amount), times: 1, to: code), code)
        }
        return (0, homeCode)
    }

    // MARK: 大额

    /// 中位数（偶数个取中间两个的平均）；空 = nil。
    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted()
        let mid = s.count / 2
        return s.count % 2 == 1 ? s[mid] : (s[mid - 1] + s[mid]) / 2
    }

    /// 阈值的下限：小数币种 100、无小数币种 10,000。
    static func bigFloor(_ currency: String) -> Double {
        MoneyRounding.minorUnits(currency) == 0 ? 10_000 : 100
    }

    /// 大额阈值 = max(本期单张正数小票的中位数 × 3, 下限)；本期一张都没有 = nil（不标大额）。
    static func bigThreshold(amounts: [Double], currency: String) -> Double? {
        guard let m = median(amounts.filter { $0 > 0 }) else { return nil }
        return max(m * 3, bigFloor(currency))
    }

    /// 本期每个币种的阈值（只看算进花掉的单张正数小票）。
    static func bigThresholds(_ receipts: [LedgerReceipt]) -> [String: Double] {
        let grouped = Dictionary(grouping: receipts.filter { $0.counts && $0.amount > 0 }, by: \.currency)
        var out: [String: Double] = [:]
        for (code, rows) in grouped {
            if let t = bigThreshold(amounts: rows.map(\.amount), currency: code) { out[code] = t }
        }
        return out
    }

    /// 那天有没有单张 ≥ 阈值的（只看印在格子里的那个币种）。
    static func hasBig(_ dayReceipts: [LedgerReceipt], currency: String, thresholds: [String: Double]) -> Bool {
        guard let t = thresholds[currency] else { return false }
        return dayReceipts.contains { $0.counts && $0.currency == currency && $0.amount >= t }
    }

    // MARK: 条（strip）

    /// 墙下面那一行的三段（10 / 63 屏）。
    /// - Parameters:
    ///   - natural: 结账日 1 号（自然月）；否则第一段写「本期 N 天」
    ///   - dayIndex: 今天是本期第几天（期首 = 1）
    ///   - total: 本期到现在的合计（主币种）
    ///   - closed / missed: 收摊几天 / 漏了几天
    ///   - powerLeft: 设了电力才有（剩多少；负数 = 多出）
    ///   - biggestDay: 本期最大的一天（没设电力时第三段用）
    static func stripParts(natural: Bool, dayIndex: Int, total: Double, currency: String,
                           closed: Int, missed: Int, powerLeft: Double?, biggestDay: Double?,
                           lang: String) -> [STStripPart] {
        let money = LedgerFormat.whole(total, currency)
        let first = natural
            ? STStripPart(L("\(dayIndex) 天 · \(money)", "\(dayIndex) days · \(money)", lang), bold: [money])
            : STStripPart(L("本期 \(dayIndex) 天 · \(money)", "\(dayIndex) days · \(money)", lang), bold: [money])
        let second = STStripPart(L("收摊 \(closed) · 漏 \(missed)", "Closed \(closed) · missed \(missed)", lang),
                                 bold: ["\(closed)", "\(missed)"])
        var parts = [first, second]
        if let left = powerLeft {
            let x = LedgerFormat.whole(abs(left), currency)
            parts.append(left >= 0
                         ? STStripPart(L("电力剩 \(x)", "Power left \(x)", lang), bold: [x])
                         : STStripPart(L("电力多出 \(x)", "Power \(x) over", lang), bold: [x]))
        } else if let big = biggestDay, big > 0 {
            let x = LedgerFormat.whole(big, currency)
            parts.append(STStripPart(L("最大 \(x)", "Biggest \(x)", lang), bold: [x]))
        }
        return parts
    }

    /// 「漏」：本期到昨天为止（`elapsed` 天里）没收摊的天数。
    static func missedCount(closed: Int, elapsed: Int) -> Int { max(0, elapsed - closed) }

    /// 「漏」按格子数：今天之前、未收摊或没登记的天（开街之前的不算）。夹具 = `missedCount(closed:elapsed:)`（9 号 + 23 号 = 2）。
    static func missedCount(_ days: [(dayKey: String, state: LedgerDayState)], todayKey: String) -> Int {
        days.filter { $0.dayKey < todayKey && ($0.state == .open || $0.state == .missed) }.count
    }

    /// 开街之前、没收过摊的「没登记」→ `.beforeOpen`；其余原样。
    static func adjusted(_ state: LedgerDayState, date: Date, firstOpenDay: Date?) -> LedgerDayState {
        guard state == .missed, let first = firstOpenDay, date < first else { return state }
        return .beforeOpen
    }

    // MARK: 页眉的副标题

    /// 10 屏「11 月 · 记到第 24 天 · 收摊 21 天 · 21 封」/ 63 屏「11.20 期 · 第 5 天 · 20 号起算 · 收摊 3 天 · 3 封」。
    static func headerSub(periodKey: String, natural: Bool, billingDay: Int, dayIndex: Int,
                          closed: Int, seals: Int, lang: String) -> String {
        headerSubVariants(periodKey: periodKey, natural: natural, billingDay: billingDay, dayIndex: dayIndex,
                          closed: closed, seals: seals, lang: lang)[0]
    }

    /// 副标题从全到简的几种写法（页面用 `ViewThatFits` 取第一种放得下的）。
    /// 为什么：`STChannelHeader` 的副标题不折行（kit.css `.chh .sub { white-space: nowrap }`），写长了会把右上的放大镜挤到竖栏底下 ——
    /// 63 屏稿图自己就是这样（放大镜只剩竖栏左边一道白边，点不到）。402pt 宽实测：63 中文全句宽于可用宽，退一档去掉「20 号起算」
    /// （期名「11.20 期」已经说了从 20 号起），英文再退一档去掉「· N seals」。10 屏中英全句都放得下。
    static func headerSubVariants(periodKey: String, natural: Bool, billingDay: Int, dayIndex: Int,
                                  closed: Int, seals: Int, lang: String) -> [String] {
        let label = PeriodEngine.label(periodKey, lang: lang)
        let closedEN = closed == 1 ? "closed 1 day" : "closed \(closed) days"
        let sealsEN = seals == 1 ? "1 seal" : "\(seals) seals"
        if natural {
            return [
                L("\(label) · 记到第 \(dayIndex) 天 · 收摊 \(closed) 天 · \(seals) 封",
                  "\(label) · Day \(dayIndex) · \(closedEN) · \(sealsEN)", lang),
                L("\(label) · 记到第 \(dayIndex) 天 · 收摊 \(closed) 天", "\(label) · Day \(dayIndex) · \(closedEN)", lang),
                L("\(label) · 第 \(dayIndex) 天", "\(label) · Day \(dayIndex)", lang),
            ]
        }
        let fromZH = billingDay >= 31 ? "月底起算" : "\(billingDay) 号起算"
        let fromEN = billingDay >= 31 ? "from month end" : "from the \(PeriodEngine.ordinal(billingDay))"
        return [
            L("\(label) · 第 \(dayIndex) 天 · \(fromZH) · 收摊 \(closed) 天 · \(seals) 封",
              "\(label) · Day \(dayIndex) · \(fromEN) · \(closedEN) · \(sealsEN)", lang),
            L("\(label) · 第 \(dayIndex) 天 · 收摊 \(closed) 天 · \(seals) 封",
              "\(label) · Day \(dayIndex) · \(closedEN) · \(sealsEN)", lang),
            L("\(label) · 第 \(dayIndex) 天 · 收摊 \(closed) 天", "\(label) · Day \(dayIndex) · \(closedEN)", lang),
            L("\(label) · 第 \(dayIndex) 天", "\(label) · Day \(dayIndex)", lang),
        ]
    }
}
