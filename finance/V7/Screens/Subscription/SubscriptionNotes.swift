//
//  SubscriptionNotes.swift
//  finance · v7 第三轮 · 单元 S2b —— 订阅散在别的页上的那几处的字（都是纯函数，单测直接比字）
//
//  · 设置第一行（稿图 16「订阅 SUBSCRIPTION」一节；九种状态并排画在 144）：`SubscriptionSettingsRow`；
//  · 设置里「掌柜联网」那个开关的五种状态（16b；并排画在 145）：`SubscriptionConsentCopy`；
//  · 快到日子的那一次提醒（稿图 108 街上的纸条 / 109 通知；同一句话）：`SubscriptionReminderCopy`；
//  · 到期后掌柜页上那张纸条（稿图 110 / 129 / 130）：`SubscriptionLapseCopy`。
//  S4（2026-11-12）：字照新稿 383eaeea（UI-SPEC §3.19 的状态表、`SUBS`、i18n-en-7）；还和新稿不一样的在 S4-NOTES 改字表 ①。
//

import Foundation

// MARK: - 设置第一行（16 / 144）

/// 设置最上面那一行「Smart Tally 月付」：九种状态各一句（新稿 §3.19 状态表最后一列）；右边是价钱或者状态，没扣成的两档右边是橙字。
/// 点了一律去 设置 › 订阅 的那一档（新稿：「点了去设置 › 订阅对应的那一档」；S2b 原来没订过 / 到期 / 退款去订阅页，随新稿改了）。
struct SubscriptionSettingsRow: Equatable {

    var label: String
    var small: String
    /// 右边的字；价钱没取到又该写价钱时 = nil（不写数，F8-33）。
    var value: String?
    /// 右边是橙字（没扣成 · 宽限期里 / 过了宽限期）。
    var warn = false

    static func make(snapshot s: SubscriptionSnapshot, lang: String) -> SubscriptionSettingsRow {
        let label = SubFormat.productName(lang: lang)
        let next = s.nextCharge
        /// 右边写价钱的那几档：下一次要扣的（优惠中是优惠价，稿图 §3.19「最大的数是下一次要扣的钱数」）；不会再扣的写标准价。
        let price = (next?.price ?? s.price).map { SubFormat.perMonth($0, lang: lang) }
        func row(_ small: String, _ value: String?, warn: Bool = false) -> SubscriptionSettingsRow {
            SubscriptionSettingsRow(label: label, small: small, value: value, warn: warn)
        }
        switch s.state {
        case .never:
            return row(L("没订 · 掌柜用手机自带的 · 订了掌柜才联网", "On-device · subscribe to go online", lang), price)
        case .trial:
            let free = L("首月免费", "First month free", lang)
            guard let end = s.period?.end ?? next?.date else { return row(L("掌柜联网 · 首月免费", "Online · first month free", lang), free) }
            let md = SubFormat.md(end)
            guard let p = (next?.price ?? s.price)?.display else {
                return row(L("掌柜联网 · 首月免费到 \(md)", "Online · free to \(md)", lang), free)
            }
            return row(L("掌柜联网 · 首月免费到 \(md) · 之后每月 \(p)", "Online · free to \(md), then \(p)", lang), free)
        case .active:
            guard let next else { return row(L("掌柜联网 · 订阅中", "Keeper online · active", lang), price) }
            let md = SubFormat.md(next.date)
            if s.offer != nil, let p = next.price {
                return row(L("掌柜联网 · 优惠中 · 下次 \(md) 扣 \(p.display)", "Online · offer · next \(md): \(p.display)", lang), price)
            }
            return row(L("掌柜联网 · 订阅中 · 下次 \(md)", "Keeper online · active · next \(md)", lang), price)
        case .cancelled:
            let value = L("已取消", "Cancelled", lang)
            guard let end = s.period?.end else { return row(L("已取消 · 之后不扣钱", "Cancelled · no charge after", lang), value) }
            return row(L("已取消 · 掌柜还能联网到 \(SubFormat.md(end)) · 之后不扣钱", "Cancelled · online until \(SubFormat.md(end))", lang), value)
        case .gracePeriod:
            let value = L("没扣成", "Payment failed", lang)
            guard let next, let until = s.graceUntil else {
                return row(L("月费没扣成 · 去更新付款方式", "Fee failed · update payment", lang), value, warn: true)
            }
            return row(L("\(SubFormat.md(next.date)) 的月费没扣成 · 还能联网到 \(SubFormat.md(until))",
                         "Fee failed \(SubFormat.md(next.date)) · online to \(SubFormat.md(until))", lang), value, warn: true)
        case .billingRetry:
            return row(L("月费没扣成 · 掌柜联网停了 · 更新付款方式就接上", "Fee failed · offline · update payment", lang),
                       L("联网停了", "Offline", lang), warn: true)
        case .expired:
            let value = L("已到期", "Ended", lang)
            guard let lapse = s.lapse else { return row(L("到期了 · 掌柜用手机自带的", "Ended · Keeper on-device", lang), value) }
            return row(L("\(SubFormat.md(lapse.date)) 到期了 · 掌柜用手机自带的", "Ended \(SubFormat.md(lapse.date)) · Keeper on-device", lang), value)
        case .revoked:
            let value = L("已退款", "Refunded", lang)
            guard let refunded = s.charges.first(where: \.refunded) else {
                return row(L("订阅退款了 · 掌柜用手机自带的", "Refunded · Keeper on-device", lang), value)
            }
            let md = SubFormat.md(refunded.date)
            return row(L("\(md) 那笔退回去了 · 掌柜用手机自带的", "\(md) fee refunded · Keeper on-device", lang), value)
        }
    }
}

// MARK: - 设置里「掌柜联网」那个开关（16b / 145）

/// 开关**只在真的联网时显示成开**（订着、点过同意、自己没关，三样都在 —— RULINGS F9-61、新稿 §3.19「设置里的两行」）。五种状态各一句小字。
/// 「自己关掉的」怎么认：设置页拨到关时把那一次答复的时刻记一笔（`SettingsConsentToggle.switchedOffKey`）；之后答复没再变过
/// （`AssistantConsentStore.decidedAt` 还是那一刻）才算 —— 同意卡上点了「先不用」、或者以后又答过，就不算了。
enum SubscriptionConsentCopy {

    enum State: Equatable {
        /// 订着 · 点过同意 · 开着。
        case online
        /// 订着 · 自己关掉的：点了直接打开，不再问同意。
        case switchedOff
        /// 订着 · 还没点过同意：点了出同意卡（不带价钱那一行），点「好，可以」才开。
        case notAsked
        /// 没订（点没点过同意都一样的小字）：点过同意的直接去订阅页；没点过的先出同意卡（带价钱那一行）。
        case needsSubscription
    }

    static func state(consent: AssistantConsent, switchedOff: Bool, entitled: Bool) -> State {
        guard entitled else { return .needsSubscription }
        if consent == .granted { return .online }
        return switchedOff ? .switchedOff : .notAsked
    }

    static func small(_ state: State, snapshot s: SubscriptionSnapshot, lang: String) -> String {
        switch state {
        case .online:
            // 第四轮 W7（总控照 RULINGS H3-85 推的同类，待用户过目）：发出去的不止小票 ⇒「查到的小票」改「查到的账」，
            // 英文同同意卡「会发出去」那一行（records）。设计补稿 9e7dab59 已把稿图 16b / 145 改成同一句（中英逐字相同）。
            // 2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名。
            return L("开着 · 你说的话和查到的账发给掌柜 AI · 随时能关",
                     "On · what you say and the records it looks up go to Keeper AI · off any time", lang)
        case .switchedOff:
            return L("关着 · 掌柜用手机自带的 · 打开就联网", "Off · on-device · turn on to go online", lang)
        case .notAsked:
            return L("关着 · 打开的时候先问一次：能不能把你说的话发出去", "Off · turning on asks once if words may be sent", lang)
        case .needsSubscription:
            // 价钱取快照里 StoreKit 给的写法，没取到就不带数（F8-33）。
            guard let price = s.price else { return L("联网要订阅", "Needs a subscription", lang) }
            return L("联网要订阅 \(SubFormat.perMonth(price, lang: lang))", "Needs a subscription · \(SubFormat.perMonth(price, lang: lang))", lang)
        }
    }
}

// MARK: - 快到日子的那一次提醒（108 纸条 / 109 通知）

/// 街上的纸条与通知是同一句话（稿图 §3.19 屏表 108 / 109）。三种：首月免费快结束、优惠价快结束、已取消的快到期（只挂纸条、不发通知）。
struct SubscriptionReminderCopy: Equatable {

    /// 纸条的小字（「SUBSCRIPTION · 首月免费还剩 3 天」）。
    var noteSmall: String
    /// 纸条的正文与里面加粗的两段。
    var noteText: String
    var noteBold: [String]
    /// 纸条右边那颗钮（「看订阅」→ 设置 › 订阅）。
    var noteButton: String
    /// 纸条正文里不许拆开的日子（窄屏折行用，W3：英文「1 Dec」「30 Nov」两截不拆开；中文正文写「12.01」「11.30」是一整块，本来就不会拆，这里是空）。
    var noteBlocks: [String] = []
    /// 通知的标题与正文（整句里的日子写成「12 月 1 日」/ "1 Dec"）。
    var title: String
    var body: String

    /// 通知上的两颗钮，一样大（稿图 109）。「管理订阅」→ `SubscriptionNav.openFromNotification`；「知道了」只收起通知。
    static func manageAction(lang: String) -> String { L("管理订阅", "Manage", lang) }
    static func okAction(lang: String) -> String { L("知道了", "Got it", lang) }

    /// 正文里真出现的那几个日子（按出现顺序；没出现的 = 这一种语言不这么写，去掉）。
    private static func blocks(in text: String, _ days: [String]) -> [String] { days.filter { text.contains($0) } }

    /// `now` 只用来数「还剩几天」（纸条挂着的三天里 3 → 2 → 1）；通知在提醒的那一刻发，恒为 3（`SubscriptionReminder.leadDays`）。
    static func make(_ r: SubscriptionReminder, now: Date, lang: String, calendar: Calendar = StreetClock.calendar) -> SubscriptionReminderCopy {
        let left = max(1, SubFormat.daysLeft(until: r.eventDate, now: now, calendar: calendar))
        let lead = SubscriptionReminder.leadDays
        let day = SubFormat.md(r.eventDate)
        let last = r.lastCancelDay(calendar: calendar)
        let dayLong = SubFormat.spoken(r.eventDate, lang: lang)
        let lastLong = SubFormat.spoken(last, lang: lang)
        let button = L("看订阅", "Manage", lang)
        let price = r.price?.display
        switch r.kind {
        case .trialEnding:
            // 新稿 108 / 109（英文照 i18n-en-7：纸条 "Do nothing to stay online"、通知 "Do nothing to stay online"）。
            let head = price.map { L("\(day) 起每月 \($0)", "From \(dayLong) it's \($0) a month", lang) }
                ?? L("\(day) 起开始扣款", "Charges start \(dayLong)", lang)
            let cancel = L("最晚 \(SubFormat.md(last)) 取消", "cancel by \(lastLong)", lang)
            let text = L("\(head)，自动续。什么都不做就接着联网；不想续，\(cancel)，一分钱不扣。",
                         "\(head), auto-renewing. Do nothing to stay online; to stop, \(cancel) and pay nothing.", lang)
            let bodyHead = price.map { L("\(dayLong)起每月 \($0)", "From \(dayLong) it's \($0) a month", lang) }
                ?? L("\(dayLong)起开始扣款", "Charges start \(dayLong)", lang)
            return SubscriptionReminderCopy(
                noteSmall: L("SUBSCRIPTION · 掌柜联网 · 首月免费还剩 \(left) 天", "KEEPER ONLINE · FREE MONTH · \(left) DAYS LEFT", lang),
                noteText: text, noteBold: [head, cancel], noteButton: button, noteBlocks: blocks(in: text, [dayLong, lastLong]),
                title: L("掌柜联网 · 首月免费还剩 \(lead) 天", "Keeper online: \(lead) days of your free month left", lang),
                body: L("\(bodyHead)，自动续。什么都不做就接着联网；不想续，最晚 \(lastLong)取消，一分钱不扣。",
                        "\(bodyHead), renewing automatically. Do nothing to stay online; to stop, cancel by \(lastLong) and pay nothing.", lang))
        case .offerEnding:
            let head = price.map { L("\(day) 起回到每月 \($0)", "From \(dayLong) it's back to \($0) a month", lang) }
                ?? L("\(day) 起回到原价", "Back to full price from \(dayLong)", lang)
            let cancel = L("最晚 \(SubFormat.md(last)) 取消", "cancel by \(lastLong)", lang)
            let bodyHead = price.map { L("\(dayLong)起回到每月 \($0)", "From \(dayLong) it's back to \($0) a month", lang) }
                ?? L("\(dayLong)起回到原价", "Back to full price from \(dayLong)", lang)
            let noteText = L("\(head)，自动续。不想续，\(cancel)。", "\(head), auto-renewing. To stop, \(cancel).", lang)
            return SubscriptionReminderCopy(
                noteSmall: L("SUBSCRIPTION · 优惠价还剩 \(left) 天", "OFFER PRICE · \(left) DAYS LEFT", lang),
                noteText: noteText, noteBold: [head, cancel], noteButton: button, noteBlocks: blocks(in: noteText, [dayLong, lastLong]),
                title: L("优惠价还剩 \(lead) 天", "\(lead) days of your offer price left", lang),
                body: L("\(bodyHead)，自动续。不想续，最晚 \(lastLong)取消。",
                        "\(bodyHead), renewing automatically. To stop, cancel by \(lastLong).", lang))
        case .accessEnding:
            // 已取消的最后 3 天（稿图状态表「一张纸条『12.01 到期』」；新稿没画这张纸条的字，照 106 掌柜那句写）：不扣钱，到期只停掌柜联网。
            // 只挂纸条、不发通知 —— `title` / `body` 留着同一句，万一哪天要发也有字可用。
            let head = L("\(day) 到期", "Ends \(dayLong)", lang)
            let text = L("\(head)，之后掌柜不再联网，改用手机自带的；记账、收摊、账本照常，不再扣钱。想接着联网，到期前点「继续订」。",
                         "\(head). After that the Keeper goes offline and on-device; logging and the ledger work as usual, and nothing more is charged. To stay online, tap \"Keep subscription\" before then.", lang)
            return SubscriptionReminderCopy(
                noteSmall: L("SUBSCRIPTION · 订阅还剩 \(left) 天", "SUBSCRIPTION · \(left) DAYS LEFT", lang),
                noteText: text, noteBold: [head], noteButton: button, noteBlocks: blocks(in: text, [dayLong]),
                title: L("订阅还剩 \(lead) 天", "\(lead) days of your subscription left", lang),
                body: L("\(dayLong)到期，之后掌柜不再联网，改用手机自带的；记账照常，不再扣钱。",
                        "Ends \(dayLong). After that the Keeper goes offline and on-device; logging works as usual.", lang))
        }
    }
}

// MARK: - 到期后掌柜页上的纸条（110 / 129 / 130）

/// 新稿 §3.19「到期之后」：掌柜页顶上一张白纸条，一行等宽小字（哪件事、哪天）+ 一两句正文 + 一颗纸白钮 + 右上一颗叉。
/// 只出一次、能叉掉（F8-45；该不该出看 `SubscriptionCenter.lapseNote`）；只出在掌柜页，街上不挂。
/// 钮（RULINGS F9-62）：到期 / 退款 =「续上」→ 订阅页（111）；扣款没成、过了宽限期 =「去更新付款方式」→ 直接开苹果的订阅管理。
struct SubscriptionLapseCopy: Equatable {

    enum Destination: Equatable {
        /// 订阅页（111，S2a）。
        case paywall
        /// 苹果的管理订阅弹层（`SubscriptionService.showManageSubscriptions()`；更新付款方式在那一层）。
        case appleSheet
    }

    var small: String
    var text: String
    var button: String
    var destination: Destination
    /// 叉掉那颗钮给读屏念的名字。
    var dismissLabel: String

    /// - Parameters:
    ///   - refundedCharge: 退款那一种：苹果退的是哪天那一笔（快照的扣款记录里第一笔划掉的）；给不出 = nil，那半句不说日子。
    ///   - feeReceiptUndone: 退款那一种要不要说「订阅铺里那张月费小票也撤了」（页面传「月费开关开着」，同设置 › 订阅 133 那一行）。
    static func make(_ lapse: SubscriptionLapse, refundedCharge: Date? = nil, feeReceiptUndone: Bool = true,
                     lang: String) -> SubscriptionLapseCopy {
        let dismiss = L("不再提醒", "Don't remind me again", lang)
        switch lapse.reason {
        case .billing:
            // 小字的日子 = 没扣成的那一笔（当期结束、该续费的那天）；正文的日子 = 宽限期截止、联网停的那天。
            let until = SubFormat.md(lapse.date)
            let untilLong = SubFormat.spoken(lapse.date, lang: lang)
            return SubscriptionLapseCopy(
                small: L("\(SubFormat.md(lapse.periodEnd)) 的月费没扣成", "The \(SubFormat.md(lapse.periodEnd)) fee didn't go through", lang),
                text: L("宽限到 \(until) 也过了，掌柜联网先停，现在用手机自带的。付款方式更新好、补扣成了，就接着联网。",
                        "The grace period to \(untilLong) has passed, so the Keeper is offline and on-device. Update your payment method; once the charge goes through it's back online.", lang),
                button: L("去更新付款方式", "Update payment method", lang), destination: .appleSheet, dismissLabel: dismiss)
        case .refunded:
            var text: String
            if let refundedCharge {
                text = L("Apple 把 \(SubFormat.md(refundedCharge)) 那笔月费退回去了，掌柜联网停了，现在用手机自带的。",
                         "Apple refunded the \(SubFormat.spoken(refundedCharge, lang: lang)) fee, so the Keeper is offline and on-device.", lang)
            } else {
                text = L("Apple 把月费退回去了，掌柜联网停了，现在用手机自带的。", "Apple refunded the fee, so the Keeper is offline and on-device.", lang)
            }
            if feeReceiptUndone {
                text += L("订阅铺里那张月费小票也撤了。", " That fee receipt in the Subs shop was removed too.", lang)
            }
            return SubscriptionLapseCopy(small: L("订阅退款了", "Subscription refunded", lang), text: text,
                                         button: L("续上", "Resubscribe", lang), destination: .paywall, dismissLabel: dismiss)
        case .cancelled, .other:
            return SubscriptionLapseCopy(
                small: L("订阅 \(SubFormat.md(lapse.date)) 到期了", "Subscription ended \(SubFormat.spoken(lapse.date, lang: lang))", lang),
                text: L("掌柜联网停了，现在用手机自带的，能办的少一些。记账、收摊、账本照常。",
                        "The Keeper is offline and on-device, so it does less. Logging and the ledger work as usual.", lang),
                button: L("续上", "Resubscribe", lang), destination: .paywall, dismissLabel: dismiss)
        }
    }
}
