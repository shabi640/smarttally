//
//  KeeperSubscriptionRules.swift
//  finance · v7 第三轮 · 订阅（单元 S1）· 掌柜规则层：问订阅的事（RULINGS F8-44；稿图 112 与 §3.19「优惠码」一节的「掌柜」那一条）
//
//  「怎么订阅」「订阅到哪天」「怎么取消订阅」「我有个优惠码」由 App 自己认、照订阅快照答一句 + 一条去处条，⛔ 不经过模型（联不联网都能答）。
//  「把 Netflix 的订阅取消」是别家的订阅：掌柜够不着，只在固定账单里找得到那一条时才接话，带去停那条固定账单。
//
//  三层：
//  · `KeeperSubscriptionRules.ask(_:bills:)` —— 认句子（纯函数，零模型、零库）；
//  · `KeeperSubscriptionCopy.reply(_:snapshot:lang:)` —— 照快照拼那一句（带加粗的那几段）和去处条上的字（纯函数；数只从快照来，给不出的不印）；
//  · `KeeperSubscriptionLinks.target(_:)` —— 去处条点了去哪：设置 › 订阅（S2b 的 `STRoute.subscription`）/ 同一页并开苹果的管理订阅弹层 /
//    订阅页（S2a 的 `STRoute.paywall(.link)`）/ 那条固定账单。
//  摆进会话流的那一下在 `SubscriptionChat.add(_:to:)`（`Screens/Subscription/SubscriptionChat.swift`）。
//
//  ⭐ S4 合线（2026-11-12）：S1（这里）与 S2b（`SubscriptionChat`）原来各有一套答句 + 去处条。现在八档状态 × 中英只有这一个出处：
//  真的对掌柜说「订阅到哪天」「怎么取消订阅」「把 Netflix 的订阅取消」与稿图屏 112 的 prepare 都走 `ask` → `reply` → `SubscriptionChat.add`。
//  两路写法不同的地方留了哪一句、为什么，逐条记在 docs/v7/ai/S4-NOTES.md 第 2 节（规矩：稿图原字还是实话的用原字；都改了的用 S2b 表里那句，
//  过不了掌柜的禁词表（`KeeperWords`）就用 S1 的；一路有、另一路没有的补齐）。
//
//  「订阅」这个词有两个意思（稿图 112 末行）：街上的订阅铺（Netflix 这些）和 App 自己的订阅。这里只认后一种：
//  带金额的、问花了多少的、说的是「订阅铺 / 订阅店 / 订阅的额度」的，一律不接（照原来的路走）。
//

import Foundation
import SwiftData

/// 认出来的那一问。
enum KeeperSubscriptionAsk: Hashable, Sendable {
    /// 怎么订阅 / 在哪订阅 / 我要订阅。
    case howTo
    /// 订阅到哪天 / 什么时候续 / 我订阅了吗。
    case status
    /// 怎么取消订阅 / 退订。
    case cancel
    /// 我有个优惠码。
    case promoCode
    /// 别家的订阅（固定账单里有这一条）：名字、那条账单。
    case otherService(name: String, bill: BillRef)

    /// 固定账单里的一条（引擎从库里读好传进来；规则层不碰库）。
    struct BillRef: Hashable, Sendable {
        var id: UUID
        var name: String
        var amount: Double
        var currency: String
        var day: Int
    }
}

/// 规则给会话编排的回法：一句话 + 至多一条去处条（`KeeperPresentRequest.subscription`）。
struct KeeperSubscriptionReply: Hashable, Sendable {
    enum Destination: Hashable, Sendable {
        /// 设置 › 订阅（稿图 103–107 / 125）。
        case subscription
        /// 设置 › 订阅上的「取消订阅」（开的是苹果的管理订阅弹层，稿图 105）。
        case cancel
        /// 订阅页（稿图 99 / 111）。
        case paywall
        /// 苹果的兑换优惠码弹层的入口（稿图 122 / 124：没订的人在订阅页上，订着的人在设置 › 订阅上）。
        case redeem(entitled: Bool)
        /// 改一条固定账单（稿图 28）。
        case bill(UUID)
    }

    struct Strip: Hashable, Sendable {
        var title: String
        var sub: String?
        var destination: Destination
    }

    var ask: KeeperSubscriptionAsk
    var say: String
    /// `say` 里加粗的那几段（稿图 112 的 `<b>`：「下次 12.01 扣 £2.99」「照样用到 12.01」「停掉这条固定账单」）。
    var bold: [String] = []
    var strip: Strip?
}

extension KeeperSubscriptionAsk.BillRef {
    /// 在跑的固定账单（支出），认「把 Netflix 的订阅取消」里的那一家用。掌柜引擎与稿图屏 112 共用这一处（S4）。
    @MainActor static func running(context: ModelContext) -> [KeeperSubscriptionAsk.BillRef] {
        BillsEngine.groups(context: context).running.map {
            KeeperSubscriptionAsk.BillRef(id: $0.id, name: $0.merchant, amount: $0.amount, currency: $0.currency,
                                          day: $0.anchorDay > 0 ? $0.anchorDay : StreetClock.calendar.component(.day, from: $0.nextDueDate))
        }
    }
}

// MARK: - 认句子

enum KeeperSubscriptionRules {

    /// 「订阅」后面跟着这些 = 说的是订阅铺（店、额度、花销），不是 App 的订阅。
    private static let shopTail = #"(?!\s*(?:铺|店|类|的?额度|的?预算|的?上限|的?电力|的?小票|的?账))"#
    private static let ourNames = #"smart\s*tally|掌柜|月付|\bapp\b"#
    /// 「订阅」后面到此为止（句末 / 标点 / 语气词 / 我们自己的名字）：「我要订阅爱奇艺」这种后面还跟着别家名字的不算。
    private static let ourTail = #"(?=\s*(?:$|[。！？!?，,；;]|了|吗|呢|啊|呀|smart\s*tally|掌柜|这个))"#

    /// - Parameter bills: 在跑的固定账单（支出）的名字，用来认「把 Netflix 的订阅取消」里的那一家。
    static func ask(_ text: String, bills: [KeeperSubscriptionAsk.BillRef] = []) -> KeeperSubscriptionAsk? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 60, KeeperRules.amounts(t).isEmpty else { return nil }
        let hit = { (pattern: String) in KeeperRules.hit(pattern, t) }

        // 优惠码：不带「订阅」两个字也认（稿图 §3.19：「我有个优惠码」）。
        if hit(#"优惠码|兑换码|促销码|折扣码|\bpromo\s*code\b|\boffer\s*code\b|\bcoupon\b|\bredeem\b.*\bcode\b"#) { return .promoCode }

        let mentions = hit("订阅" + shopTail) || hit(#"\bsubscri\w*|\bunsubscribe\b"#)
        guard mentions else { return nil }
        // 第四轮 W1b（RULINGS H4-100 09:5x 更正；对方 WIN-028 实测认错的两句）：说的是固定账单，不是掌柜自己的订阅 ——
        // 「停掉的订阅在哪？」（停掉的那几条账单在哪看，改前认成「取消订阅」）、"How do I stop a subscription from printing?"（不再自动打小票，改前也认成取消）。
        // 只认这两种说法明摆着的那一点：「停掉的 / 停了的 / 已停的 + 订阅」、说到打小票（from printing / 打小票 / 出小票）。认不成之后照别的条件走。
        if hit(#"(?:停掉|停了|已停)的\s*订阅"#) || hit(#"\bfrom printing\b|打小票|出小票"#) { return nil }
        // 问花销的（「订阅花了多少」「这个月订阅多少钱」）是问账，不接。
        if hit(#"花了|花掉|花多少|多少钱|一共|总共|合计|几张|几笔|\bspen[dt]\b|\bhow much\b|\btotal\b"#), !hit(#"月费|扣|\bcharge"#) { return nil }

        let named = namedBill(in: t, bills: bills)
        let ours = hit(ourNames)
        let cancels = hit(#"取消|退订|退掉|停掉|停了|关掉|不订了|不想订|不续|别续|\bcancel\w*|\bunsubscribe\b|\bstop\b|\bend my\b"#)
        if cancels {
            // 点了别家的名字（固定账单里有）= 别家的订阅；没点名、或点的是我们自己 = App 的订阅。
            if let named, !ours { return .otherService(name: named.name, bill: named) }
            // 点了一个固定账单里没有的名字（「把爱奇艺的订阅取消」「cancel my Spotify subscription」）：不接，照原来的路走。
            if !ours, namesSomethingElse(t) { return nil }
            return .cancel
        }
        if !ours, named != nil || namesSomethingElse(t) { return nil }   // 问的是别家那一条（「Netflix 订阅到哪天」）：不接

        if hit(#"(?:怎么|怎样|如何|在哪|哪里|哪儿|去哪).{0,6}订阅"# + ourTail) || hit(#"(?:我(?:要|想)|开通)\s*订阅"# + ourTail)
            || hit(#"订阅.{0,4}(?:怎么|怎样|如何|在哪|哪里|哪儿)(?:订|办|开|买)"#)
            || hit(#"\bhow (?:do|can) i subscribe\b|\bhow to subscribe\b|\bi want to subscribe\b|\bwhere (?:do|can) i subscribe\b"#) {
            return .howTo
        }
        if hit(#"到哪天|到几号|到什么时候|到期|过期|什么时候(?:扣|续|到|停)|哪天(?:扣|续|到|停)|几号(?:扣|续|到)|下次|下一次|续订|续费|还有几天|还剩几天|订阅了吗|订阅了没|订了吗|订了没|订着吗|订阅状态|我的订阅|订阅(?:还)?在吗|\bwhen does\b|\bwhen will\b|\bwhen is\b|\brenew\w*|\bexpire\w*|\bnext charge\b|\bam i subscribed\b|\bmy subscription\b|\bsubscription status\b"#) {
            return .status
        }
        return nil
    }

    /// 点了别家的名字 = 说的不是 App 的订阅：
    /// · 中文：第一个「订阅」前面除了虚词还有别的字（「爱奇艺订阅到哪天」「把爱奇艺的订阅取消」），或「订阅」后面紧跟一个拉丁名字（「订阅 Spotify」）；
    /// · 英文："my Spotify subscription" 这种夹在中间的名字。
    private static func namesSomethingElse(_ text: String) -> Bool {
        if let range = text.range(of: "订阅") {
            let filler = #"我们?的?|咱们?的?|你们的?|现在|目前|请问|那么?|这个|这份|自己的?|怎么样?|如何|怎样|在哪里?|哪里|哪儿|去哪|取消掉?|退掉|停掉|关掉|开通|有没有|是不是|帮我|给我|查一下|看一下|问一下|看看|可以|要|想|把|不|还|查|看|问|的|了|能|吗|[\s，,。.!！?？]"#
            let rest = String(text[..<range.lowerBound]).replacingOccurrences(of: filler, with: "", options: .regularExpression)
            if !rest.isEmpty { return true }
            if KeeperRules.hit(#"^\s*[A-Za-z]"#, String(text[range.upperBound...])) { return true }
        }
        if let name = KeeperRules.captures(#"\b(?:my|the|this|a)\s+((?:[a-z0-9+&']+\s+){0,2}[a-z0-9+&']+)\s+subscriptions?\b"#, text)?.first,
           !KeeperRules.hit(#"^(?:app|monthly|current|own|keeper|my|your|the)$"#, name) { return true }
        return false
    }

    /// 句子里点到的那一条固定账单（名字整个出现在句子里；长的名字先比）。
    private static func namedBill(in text: String, bills: [KeeperSubscriptionAsk.BillRef]) -> KeeperSubscriptionAsk.BillRef? {
        let folded = text.lowercased()
        return bills
            .filter { $0.name.count >= 2 && !KeeperRules.hit(ourNames, $0.name) }
            .sorted { $0.name.count > $1.name.count }
            .first { folded.contains($0.name.lowercased()) }
    }
}


// MARK: - 答句

/// 照快照拼那一句和去处条（八档 × 中英只有这一个出处，见文件头 ⭐）。
/// 掌柜说出口的话不许带禁词（`KeeperWords`：failed / again / 失败 / 又 / 才 …）—— 单测钉着 11 档 × 2 语 × 5 问的每一句（含去处条的两行）。
enum KeeperSubscriptionCopy {

    /// 句子里的日子：中文「12.01」（同小票和黑块），英文 "1 Dec"（稿图英文词典：整句话里写成 1 Dec）。
    static func day(_ date: Date, _ lang: String) -> String {
        lang.hasPrefix("zh") ? STDates.md(date) : STDates.monthDay(date, lang: lang)
    }

    /// 去处条的标题「订阅 · Smart Tally 月付」（稿图 112 第一条）。
    static func manageTitle(_ lang: String) -> String {
        L("订阅 · Smart Tally 月付", "Subscription · Smart Tally Monthly", lang)
    }

    static func reply(_ ask: KeeperSubscriptionAsk, snapshot s: SubscriptionSnapshot, lang: String) -> KeeperSubscriptionReply {
        switch ask {
        case .status:
            return status(s, lang)
        case .howTo:
            return howTo(s, lang)
        case .cancel:
            return cancel(s, lang)
        case .promoCode:
            // 稿图 §3.19：「码得在 Apple 那一层输，我带你过去」+ 一条去处条；它不收码，也不替你输。（只有 S1 写了这一问。）
            return KeeperSubscriptionReply(
                ask: ask,
                say: L("码得在 Apple 那一层输，我带你过去。", "The code goes into Apple's sheet; I'll take you there.", lang),
                strip: .init(title: L("订阅 · 优惠码", "Subscription · Offer code", lang),
                             sub: L("开的是 Apple 的弹层 · 我不收码，也不替你输", "Opens Apple's sheet · I don't take codes or type them for you", lang),
                             destination: .redeem(entitled: s.cloudEntitled)))
        case .otherService(let name, let bill):
            // 稿图 112 第三句（两路逐字相同；加粗照稿图）。
            let money = STMoney.exact(abs(bill.amount), bill.currency)
            let key = L("停掉这条固定账单", "pause this fixed bill", lang)
            return KeeperSubscriptionReply(
                ask: ask,
                say: L("\(name) 得去它自己那儿取消，我够不着。我能做的是\(key)，以后不再自动打小票。",
                       "\(name) has to be cancelled with \(name); I can't reach it. What I can do is \(key), so it stops printing receipts.", lang),
                bold: [key],
                strip: .init(title: L("固定账单 · \(bill.name) \(money)", "Fixed bill · \(bill.name) \(money)", lang),
                             sub: L("每月 \(bill.day) 号 · 在这页点「停掉」", "\(BankKit.ordinal(bill.day)) of each month · tap \"Pause\" on that page", lang),
                             destination: .bill(bill.id)))
        }
    }

    // MARK: 订阅到哪天

    /// 「订阅到哪天」那一问的一句话 + 去处条。订阅中那一档是新稿 112 第一句；别的几档新稿没画，照新稿状态表（§3.19）
    /// 与到期纸条（110 / 129 / 130）的说法写：讲「掌柜联网」到哪天、停了之后用手机自带的（S4 改字表 ②）。
    static func status(_ s: SubscriptionSnapshot, _ lang: String) -> KeeperSubscriptionReply {
        func reply(_ say: String, _ bold: [String], sub: String?, to destination: KeeperSubscriptionReply.Destination) -> KeeperSubscriptionReply {
            KeeperSubscriptionReply(ask: .status, say: say, bold: bold, strip: .init(title: manageTitle(lang), sub: sub, destination: destination))
        }
        let here = L("取消、恢复购买都在这页", "cancel and restore are here", lang)
        let keepOrRestore = L("继续订、恢复购买都在这页", "keep or restore here", lang)
        // S2b 那条去处条的小字是英文 "Payment failed · …"（failed 是掌柜的禁词）⇒ 没扣成的两档用 S1 那一句。
        let updatePayment = L("更新付款方式在这页", "update your payment method here", lang)
        let offline = L("掌柜联网停了", "the Keeper is offline", lang)
        switch s.state {
        case .trial, .active:
            let lead = s.state == .trial ? L("首月免费中，", "First month free. ", lang)
                : (s.offer != nil ? L("优惠中，", "Offer on. ", lang) : L("订阅中，", "Active. ", lang))
            guard let next = s.nextCharge, let price = next.price else {
                return reply(lead + L("会自动续。", "It renews automatically.", lang), [], sub: here, to: .subscription)
            }
            let md = STDates.md(next.date)
            let key = s.state == .trial
                ? L("\(md) 第一次扣 \(price.display)", "First charge \(day(next.date, lang)): \(price.display)", lang)
                : L("下次 \(md) 扣 \(price.display)", "Next charge \(day(next.date, lang)): \(price.display)", lang)
            let paid = s.totalPaid.map { L("；到现在一共付了 \($0.display)。", "; you've paid \($0.display) so far.", lang) } ?? L("。", ".", lang)
            return reply(lead + key + paid, [key], sub: L("下次 \(md) · \(price.display) · ", "Next \(md) · \(price.display) · ", lang) + here,
                         to: .subscription)
        case .cancelled:
            guard let end = s.period?.end else {
                return reply(L("已经取消了，之后不扣钱。", "Cancelled; no charge after.", lang), [], sub: keepOrRestore, to: .subscription)
            }
            let key = L("能联网到 \(day(end, lang))", "online until \(day(end, lang))", lang)
            return reply(L("已经取消了，\(key)，之后不扣钱。", "Cancelled: \(key), no charge after.", lang), [key],
                         sub: L("能联网到 \(STDates.md(end)) · ", "Online until \(STDates.md(end)) · ", lang) + keepOrRestore, to: .subscription)
        case .gracePeriod:
            guard let until = s.graceUntil else {
                return reply(L("这一期的月费没扣成，Apple 还在重试。", "This month's fee didn't go through; Apple is retrying.", lang), [],
                             sub: updatePayment, to: .subscription)
            }
            let key = L("还能联网到 \(day(until, lang))", "it stays online until \(day(until, lang))", lang)
            return reply(L("这一期的月费没扣成，\(key)；更新一下付款方式就好。", "This month's fee didn't go through; \(key). Update your payment method.", lang),
                         [key], sub: updatePayment, to: .subscription)
        case .billingRetry:
            let paused = L("掌柜联网先停了", "the Keeper is offline", lang)
            return reply(L("月费没扣成，\(paused)，现在用手机自带的；付款方式更新好、补扣成了，就接着联网。",
                           "The fee didn't go through, so \(paused) and on-device for now. Update your payment method and it's back online once the charge goes through.", lang),
                         [paused], sub: updatePayment, to: .subscription)
        case .expired, .revoked:
            // 没在订的人去订阅页（111 上就有「续上」和「恢复购买」）。
            let resubscribe = L("续上、恢复购买都在这页", "resubscribe and restore are here", lang)
            let usual = L("现在用手机自带的；记账、收摊、账本照常。", " It's on-device for now; logging and the ledger work as usual.", lang)
            let say: String
            if s.state == .revoked {
                let refunded = s.charges.first(where: \.refunded).map { day($0.date, lang) }
                say = refunded.map { L("Apple 把 \($0) 那笔月费退回去了，\(offline)，", "Apple refunded the \($0) fee, so \(offline).", lang) }
                    ?? L("订阅退款了，\(offline)，", "The subscription was refunded, so \(offline).", lang)
            } else if let lapse = s.lapse {
                say = L("订阅 \(day(lapse.date, lang)) 到期了，\(offline)，", "The subscription ended on \(day(lapse.date, lang)), so \(offline).", lang)
            } else {
                say = L("订阅到期了，\(offline)，", "The subscription ended, so \(offline).", lang)
            }
            return reply(say + usual, [offline], sub: resubscribe, to: .paywall)
        case .never:
            return notSubscribed(s, ask: .status, lang)
        }
    }

    /// 没订过的人（「订阅到哪天」「怎么订阅」）：说清订阅只管掌柜联网（F8-32；后半句同订阅页说明「不订也行：…」）；去处条带去订阅页，
    /// 小字是价钱（S1 那条）。价钱取 StoreKit 给的（F8-33，取不到不写数）；还能用首月免费才说。
    private static func notSubscribed(_ s: SubscriptionSnapshot, ask: KeeperSubscriptionAsk, _ lang: String) -> KeeperSubscriptionReply {
        let only = L("订阅只管掌柜联网", "The subscription only covers the Keeper online", lang)
        var say = L("\(only)；不订也行，记账、收摊、账本照常，掌柜用手机自带的。",
                    "\(only); without it, logging and the ledger work as usual and the Keeper stays on-device.", lang)
        if let price = s.price?.display {
            say += freeMonth(s)
                ? L("每月 \(price)，首月免费，随时能取消。", " It's \(price) a month, first month free, cancel any time.", lang)
                : L("每月 \(price)，随时能取消。", " It's \(price) a month, cancel any time.", lang)
        }
        return KeeperSubscriptionReply(ask: ask, say: say, bold: [only],
                                       strip: .init(title: manageTitle(lang), sub: offerLine(s, lang), destination: .paywall))
    }

    /// 没订的人那条去处条的小字（S1）：「£2.99 / 月 · 首月免费」；价钱没取到 = nil（不写数）。
    private static func offerLine(_ s: SubscriptionSnapshot, _ lang: String) -> String? {
        guard let price = s.price?.display else { return nil }
        let monthly = L("\(price) / 月", "\(price) / month", lang)
        return freeMonth(s) ? monthly + L(" · 首月免费", " · first month free", lang) : monthly
    }

    /// 这个人还能用首月免费（商品上配着免费试用、而且苹果说他用得上）。
    private static func freeMonth(_ s: SubscriptionSnapshot) -> Bool {
        s.introEligible == true && s.intro?.mode == .freeTrial
    }

    // MARK: 怎么订阅

    /// 订着的（含没扣成、苹果还在重试的）：照实说现在的状态、带去设置 › 订阅（S1 的分法 —— S2b 那一支把重试期当成没订，会带人去订阅页再买一次）。
    /// 没在订的：同「订阅到哪天」没订过的那一句。
    private static func howTo(_ s: SubscriptionSnapshot, _ lang: String) -> KeeperSubscriptionReply {
        if s.cloudEntitled || s.state == .billingRetry {
            var r = status(s, lang)
            r.ask = .howTo
            return r
        }
        return notSubscribed(s, ask: .howTo, lang)
    }

    // MARK: 怎么取消订阅

    /// 还会续的（首月免费中 / 订阅中 / 没扣成）：新稿 112 第二句带到苹果那一层的门口。家人共享的成员不另写话（RULINGS F9-58）。
    private static func cancel(_ s: SubscriptionSnapshot, _ lang: String) -> KeeperSubscriptionReply {
        if s.autoRenews, s.state != .never {
            var say = L("取消要在 Apple 那边按，我带你到门口，一步就到。", "You cancel on Apple's side; I'll take you to the door, one step.", lang)
            var bold: [String] = []
            if s.cloudEntitled, let end = s.period?.end {
                let key = L("照样联网到 \(day(end, lang))", "stay online until \(day(end, lang))", lang)
                say += L("取消了我\(key)；之后用手机自带的，记账照常。", " After that I \(key); then I go on-device, and logging works as usual.", lang)
                bold = [key]
            }
            return KeeperSubscriptionReply(ask: .cancel, say: say, bold: bold,
                                           strip: .init(title: L("订阅 › 取消订阅", "Subscription › Cancel", lang),
                                                        sub: L("开的是 Apple 的弹层 · 我替你按不了", "Opens Apple's sheet · I can't press it for you", lang),
                                                        destination: .cancel))
        }
        if s.state == .cancelled, let end = s.period?.end {
            let key = L("能联网到 \(day(end, lang))", "online until \(day(end, lang))", lang)
            return KeeperSubscriptionReply(ask: .cancel, say: L("已经取消了，\(key)，之后不扣钱。", "It's already cancelled: \(key), no charge after.", lang),
                                           bold: [key],
                                           strip: .init(title: manageTitle(lang),
                                                        sub: L("能联网到 \(STDates.md(end)) · 继续订、恢复购买都在这页", "Online until \(STDates.md(end)) · keep or restore here", lang),
                                                        destination: .subscription))
        }
        return KeeperSubscriptionReply(ask: .cancel,
                                       say: L("现在没有在续的订阅，不用取消，也不会扣钱。",
                                              "There's no renewing subscription right now, so nothing to cancel and nothing will be charged.", lang),
                                       strip: .init(title: manageTitle(lang), sub: L("订阅的状态、恢复购买都在这页", "status and restore are here", lang),
                                                    destination: .subscription))
    }
}

// MARK: - 去处条点了去哪

/// 真去处（S4 接线）。都是会话流现成的 `KeeperLinkTarget.route`（展示出口 `follow` 照推，掌柜频道的栈上多一页，返回钮写「掌柜」）。
enum KeeperSubscriptionLinks {

    static func target(_ destination: KeeperSubscriptionReply.Destination) -> KeeperLinkTarget {
        switch destination {
        case .subscription:
            return .route(.subscription(.manage), channel: .keeper)          // 设置 › 订阅（103–107 / 125）
        case .cancel:
            return .route(.subscription(.cancel), channel: .keeper)          // 同一页，进去就开苹果的管理订阅弹层（105 是苹果的，App 不仿画）
        case .paywall:
            return .route(.paywall(.link), channel: .keeper)                 // 订阅页（99 / 111）
        case .redeem(let entitled):
            // 苹果的兑换弹层的入口：没订的人在订阅页上（「有优惠码？」），订着的人在设置 › 订阅上（「兑换」）。
            return entitled ? .route(.subscription(.manage), channel: .keeper) : .route(.paywall(.link), channel: .keeper)
        case .bill(let id):
            return .route(.bill(id), channel: nil)                           // 那条固定账单（28）
        }
    }
}
