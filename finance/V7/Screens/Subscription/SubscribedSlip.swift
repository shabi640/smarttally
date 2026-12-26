//
//  SubscribedSlip.swift
//  finance · v7 第三轮 · 单元 S2a —— 订上了打的那张订阅小票（稿图 101 首月免费 / 123 用了优惠码 / 135 续上了）要印的字与数
//
//  **照实印**：全部读订上之后的快照（`period` / `nextCharge` / `reminder` / `offer` / `charges`，契约 SUB-CONTRACT.md §2、§4.5）。
//  给不出的不印（F8-40）：优惠码的码名、几期、哪天回到原价 StoreKit 不保证给，快照里是 nil 那一行就没有；今天扣了多少没给，合计那一行就没有。
//  三种：
//  · 首月免费中（`period.kind == .freeTrial`）—— 101：今天 · 开始 · 首月免费 / 提醒 / 第一次扣款 / 之后 / 取消；
//  · 当前这一期按优惠价扣（`offer.timing == .current`）—— 123：优惠码 / 今天扣第一笔 / 后面几次 / 哪天回到原价 / 提醒 / 取消；
//  · 今天就按标准价扣（首月免费用过的人续上）—— 135：「OPEN · 续上了 / 掌柜接着联网」；今天 · 扣第一笔 / 之后 / 首月免费 · 只有一次 · 用过了 / 取消。
//  小票下面那一行开关「把月费记进订阅铺」：订着才有（F8-37 默认开；值在 `SubscriptionPrefs`）；家人共享来的不显示（钱不是这个人付的）。
//  开着时小字前面加「开着 · 」（新稿 §3.19 改字对照）；关着就是不带前缀的那句（旧稿开关画成关时的写法）。
//  S4：字照新稿 383eaeea（英文照 i18n-en-7）。
//

import Foundation

struct SubscribedSlipModel: Equatable {

    struct Line: Equatable {
        var k: String
        var v: String
    }

    struct FeeRow: Equatable {
        var label: String
        var small: String
    }

    /// 顶上两行：「OPEN · 订上了」+ 粗字。
    var leadTop: String
    var leadBold: String
    var head: String
    var headR: String
    var lines: [Line]
    var totalLabel: String
    /// 今天付了多少；交易上没给 = nil（合计那一行不印）。
    var totalValue: String?
    var metaL: String
    var metaR: String
    var fee: FeeRow?
    var manage: String
    var done: String
    /// 右钮前面的图标（「进街区」带招牌）。
    var doneIcon: String?

    /// - Parameter feeOn: 「把月费记进订阅铺」现在开没开（小字前面加不加「开着 · 」）。
    static func make(snapshot s: SubscriptionSnapshot, place: SubscribedPlace, now: Date, lang: String, feeOn: Bool = true,
                     calendar: Calendar = StreetClock.calendar) -> SubscribedSlipModel {
        let zh = lang.hasPrefix("zh")
        func md(_ d: Date) -> String { STDates.md(d, calendar: calendar) }
        func dayOfMonth(_ d: Date) -> Int { calendar.component(.day, from: d) }
        func monthly(_ d: Date) -> String {
            zh ? "每月 \(dayOfMonth(d)) 号 · 自动续" : "\(STDates.ordinal(dayOfMonth(d))) of each month · auto-renews"
        }

        let period = s.period
        let start = period?.start ?? now
        let startKey = calendar.isDate(start, inSameDayAs: now) ? L("今天 \(md(start))", "Today \(md(start))", lang) : md(start)
        let next = s.nextCharge
        let offer = s.offer?.timing == .current ? s.offer : nil
        let reminder = s.reminder(calendar: calendar)

        var lines = [Line(k: L("Smart Tally 月付", "Smart Tally Monthly", lang), v: L("掌柜联网", "Keeper online", lang))]
        var leadTop = L("OPEN · 订上了", "OPEN · YOU'RE IN", lang)
        var leadBold = L("掌柜能联网了", "Keeper can go online", lang)
        var metaR = ""
        /// 首月免费用过了（扣款记录里有一笔「首月免费」、而这一期不是它）：续上的人（135）。
        let usedFreeMonth = period?.kind != .freeTrial && s.charges.contains { $0.kind == .freeTrial }

        if period?.kind == .freeTrial {
            // 101「掌柜能联网了」（不写「掌柜联网了」：还没点过同意的人这时还没真的联网 —— 新稿 §3.19「等你过目」第 2 条）。
            lines.append(Line(k: startKey, v: L("开始 · 首月免费", "Start · first month free", lang)))
            if let reminder, reminder.kind == .trialEnding {
                lines.append(Line(k: L("提醒", "Reminder", lang),
                                  v: L("\(md(reminder.fireDate)) · 还剩 \(SubscriptionReminder.leadDays) 天的时候",
                                       "\(md(reminder.fireDate)) · \(SubscriptionReminder.leadDays) days before", lang)))
                metaR = L("最晚 \(md(reminder.lastCancelDay(calendar: calendar))) 取消就不扣",
                          "Cancel by \(md(reminder.lastCancelDay(calendar: calendar))): no charge", lang)
            }
            if let next {
                lines.append(Line(k: L("第一次扣款", "First charge", lang),
                                  v: [md(next.date), next.price?.display].compactMap { $0 }.joined(separator: " · ")))
                lines.append(Line(k: L("之后", "Then", lang), v: monthly(next.date)))
            }
        } else if let offer {
            leadBold = L("优惠码用上了", "Code applied", lang)
            if let line = offerLine(offer, lang: lang) { lines.append(line) }
            lines.append(Line(k: startKey, v: paidToday(period?.paid, lang: lang)))
            let upcoming = offerCharges(offer, next: next, calendar: calendar)
            if !upcoming.isEmpty, let price = (next?.price ?? offer.price)?.display {
                lines.append(Line(k: upcoming.map(md).joined(separator: " · "),
                                  v: upcoming.count > 1 ? L("各扣 \(price)", "\(price) each", lang) : L("扣 \(price)", "\(price)", lang)))
            }
            if let end = offer.endsAt {
                lines.append(Line(k: L("\(md(end)) 起", "From \(md(end))", lang),
                                  v: s.price.map { L("回到每月 \($0.display) · 自动续", "back to \($0.display) a month", lang) }
                                      ?? L("回到原价 · 自动续", "back to full price", lang)))
            }
            if let reminder, reminder.kind == .offerEnding {
                lines.append(Line(k: L("提醒", "Reminder", lang),
                                  v: L("\(md(reminder.fireDate)) · 回到原价前 \(SubscriptionReminder.leadDays) 天",
                                       "\(md(reminder.fireDate)) · \(SubscriptionReminder.leadDays) days before full price", lang)))
            }
            if offer.source == .code, period?.kind == .offer, period?.paid?.isFree == false {
                metaR = L("用了码，这次不叠首月免费", "With a code: no free month", lang)
            }
        } else {
            if usedFreeMonth {
                leadTop = L("OPEN · 续上了", "OPEN · RESUBSCRIBED", lang)
                leadBold = L("掌柜接着联网", "Keeper back online", lang)
            }
            lines.append(Line(k: startKey, v: paidToday(period?.paid, lang: lang)))
            if let next {
                lines.append(Line(k: L("之后", "Then", lang), v: monthly(next.date)))
                // 135「最晚 01.02 取消就不扣下一笔」：下一次扣款的前一天。
                let last = SubscriptionReminder.dayBefore(next.date, calendar: calendar)
                metaR = L("最晚 \(md(last)) 取消就不扣下一笔", "Cancel by \(md(last)): no charge", lang)
            }
            if usedFreeMonth {
                lines.append(Line(k: L("首月免费", "First month free", lang), v: L("只有一次 · 用过了", "once only · already used", lang)))
            }
        }
        lines.append(Line(k: L("取消", "Cancel", lang), v: PaywallCopy.cancelWhere(lang)))

        let done: String
        var doneIcon: String?
        switch place {
        case .street: done = L("进街区", "Enter the street", lang); doneIcon = "store"
        case .keeper: done = L("回掌柜", "Back to Keeper", lang)
        case .settings: done = L("回设置", "Back to Settings", lang)
        // UI-SPEC 135「从设置来的回设置 › 订阅」（中文原字）；英文稿里没有这一句（i18n-en-6 / 7 都没有），S4 收尾新写的。
        case .subscription: done = L("回设置 › 订阅", "Back to Subscription", lang)
        case .elsewhere: done = L("好", "OK", lang)
        }

        return SubscribedSlipModel(
            leadTop: leadTop, leadBold: leadBold,
            head: L("SUBSCRIPTION · 订阅小票", "SUBSCRIPTION RECEIPT", lang),
            headR: String(format: "No.S-%04d", max(1, s.charges.count)),
            lines: lines,
            totalLabel: L("今天付了", "PAID TODAY", lang), totalValue: period?.paid?.display,
            metaL: L("Apple 会发一封收据邮件", "Apple emails a receipt", lang), metaR: metaR,
            fee: feeRow(s, offer: offer, start: start, feeOn: feeOn, lang: lang, calendar: calendar),
            manage: L("看订阅", "Manage", lang), done: done, doneIcon: doneIcon)
    }

    /// 「扣第一笔 · £1.49」；这一期没扣钱（优惠码给的是免费的一段）=「开始 · 这一期免费」；交易上没给钱数 = 只写「扣第一笔」。
    private static func paidToday(_ paid: SubscriptionPrice?, lang: String) -> String {
        guard let paid else { return L("扣第一笔", "first charge", lang) }
        return paid.isFree ? L("开始 · 这一期免费", "Start · this period free", lang)
                           : L("扣第一笔 · \(paid.display)", "first charge · \(paid.display)", lang)
    }

    /// 「优惠码 | STREET50 · 3 个月每月 £1.49」：码名、期数给得出才印；两样都给不出这一行就没有。
    private static func offerLine(_ offer: SubscriptionOffer, lang: String) -> Line? {
        var parts: [String] = []
        if let label = offer.label { parts.append(label) }
        if let total = offer.periodsTotal, let price = offer.price?.display {
            parts.append(L("\(total) 个月每月 \(price)", "\(total) months at \(price) each", lang))
        }
        guard !parts.isEmpty else { return nil }
        let key: String
        switch offer.source {
        case .code: key = L("优惠码", "Promo code", lang)
        case .promotional, .winBack: key = L("优惠", "Offer", lang)
        }
        return Line(k: key, v: parts.joined(separator: " · "))
    }

    /// 还要按优惠价扣的那几天：下一次的日子苹果给，后面几次按月推（契约 §4.5）；还剩几次给不出就只印下一次。
    private static func offerCharges(_ offer: SubscriptionOffer, next: SubscriptionUpcomingCharge?, calendar: Calendar) -> [Date] {
        guard let first = next?.date else { return [] }
        if let end = offer.endsAt, first >= end { return [] }
        let count = max(1, offer.periodsLeft ?? 1)
        return (0..<count).compactMap { (i: Int) -> Date? in calendar.date(byAdding: .month, value: i, to: first) }
    }

    /// 「把月费记进订阅铺」那一行的小字：哪天起、每月几号、多少（101「12.01 起每月 1 号打一张 £2.99」/ 123「今天起每月 1 号自动打一张 · 扣多少记多少」
    /// / 135「每月 3 号打一张 £2.99 · 能关」）；开着时前面加「开着 · 」。
    private static func feeRow(_ s: SubscriptionSnapshot, offer: SubscriptionOffer?, start: Date, feeOn: Bool, lang: String,
                               calendar: Calendar) -> FeeRow? {
        guard s.cloudEntitled, !s.isFamilyShared else { return nil }
        let label = L("把月费记进订阅铺", "Log the fee in the Subs shop", lang)
        func ordinal(_ d: Date) -> String { STDates.ordinal(calendar.component(.day, from: d)) }
        func day(_ d: Date) -> Int { calendar.component(.day, from: d) }
        func row(_ zh: String, _ enOn: String, _ enOff: String) -> FeeRow {
            FeeRow(label: label, small: feeOn ? L("开着 · \(zh)", "On · \(enOn)", lang) : L(zh: zh, en: enOff, lang))
        }
        if s.period?.kind == .freeTrial, let next = s.nextCharge {
            let md = STDates.md(next.date, calendar: calendar)
            guard let price = next.price?.display else {
                return row("\(md) 起每月 \(day(next.date)) 号打一张", "from \(md): on the \(ordinal(next.date))",
                           "From \(md): on the \(ordinal(next.date)), monthly")
            }
            return row("\(md) 起每月 \(day(next.date)) 号打一张 \(price)", "from \(md): \(price) on the \(ordinal(next.date))",
                       "From \(md): \(price) on the \(ordinal(next.date)), monthly")
        }
        let anchor = s.nextCharge?.date ?? start
        if offer != nil {
            return row("今天起每月 \(day(anchor)) 号自动打一张 · 扣多少记多少", "monthly on the \(ordinal(anchor)) · whatever is charged",
                       "Monthly on the \(ordinal(anchor)) · whatever is charged")
        }
        guard let price = (s.nextCharge?.price ?? s.price)?.display else {
            return row("每月 \(day(anchor)) 号打一张 · 能关", "on the \(ordinal(anchor)), monthly", "On the \(ordinal(anchor)), monthly")
        }
        return row("每月 \(day(anchor)) 号打一张 \(price) · 能关", "\(price) on the \(ordinal(anchor)), monthly",
                   "\(price) on the \(ordinal(anchor)), monthly")
    }
}
