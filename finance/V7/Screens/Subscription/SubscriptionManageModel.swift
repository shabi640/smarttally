//
//  SubscriptionManageModel.swift
//  finance · v7 第三轮 · 单元 S2b —— 设置 › 订阅那一页的页模型（稿图 103 / 104 / 106 / 107 / 125 / 131 / 132 / 133 / 134，九种）
//
//  纯函数：`SubscriptionManageModel.make(snapshot:now:lang:feeOn:feeReceiptUndone:feeReceipts:)`。全部从 `SubscriptionSnapshot` 现拼
//  （契约 docs/v7/ai/SUB-CONTRACT.md §2；⛔ 不碰 StoreKit）。稿图 screens.html（383eaeea）`SUBS` / `subPage(st)`：
//  黑块（标、大数、两行字、一行左右小字）→（没扣成那两档的橙边纸条）→ 扣款记录小票 →（已取消 / 到期的掌柜那句）→ 列表 →（小字）→（底部大钮）。
//
//  **字照新稿**（S4，2026-11-12：新稿已经按 F8-32 把字改成讲「掌柜联网」的；英文照 i18n-en-7，没有的照 i18n-en-6）。
//  **给不出的不印**（F8-40、契约 §4.5 / §4.6）：价钱没取到大数画「—」；哪天取消的、优惠的期数 / 码名 / 回到原价那天，
//  快照里没有就整段不印，⛔ 不编（新稿 106 / 132 的「11.20 取消的」因此不印，见 S4-NOTES 改字表 ①）。
//  104 的「已经打了 3 张」不是快照里的数：页面从账上数（`SubscriptionLedger.printedCount`）交进来，0 张不印（S4 收尾）。
//  数的写法：大数、合计、句子里的钱一律印 `SubscriptionPrice.display`（StoreKit 给的本地化写法）；小票行右边那一列照全 App 小票的
//  写法只印数、不带符号（`STMoney.bare`，稿图「2.99」「0.00」）。
//  R7B（2026-11-17）：没订过（134）这一档多一段 `fact`（订阅页上那一段的同一处字），摆在小票后面、掌柜那句前面；别的八档没有。
//

import Foundation

// MARK: - 这一族共用的写法

enum SubFormat {

    /// 「12.01」（小票、黑块；中英一样，稿图 i18n-en-6 文件头：小票和黑块里照旧写 12.01）。
    static func md(_ date: Date) -> String { STDates.md(date) }

    /// 整句话里的日子：「12 月 1 日」/「1 Dec」（英文稿整句里写 1 Dec，免得被读成 1 月 12 日）。
    static func spoken(_ date: Date, lang: String) -> String { STDates.monthDay(date, lang: lang) }

    /// 小票行右边那一列：只印数（「2.99」「0.00」）。
    static func bare(_ price: SubscriptionPrice) -> String {
        STMoney.bare(NSDecimalNumber(decimal: price.amount).doubleValue, price.currencyCode)
    }

    /// 「£2.99 / 月」/「£2.99 / month」。
    static func perMonth(_ price: SubscriptionPrice, lang: String) -> String {
        L("\(price.display) / 月", "\(price.display) / month", lang)
    }

    /// 从今天到那一天还有几天（按日历日数；过了 = 0）。
    static func daysLeft(until date: Date, now: Date, calendar: Calendar = StreetClock.calendar) -> Int {
        let from = calendar.startOfDay(for: now), to = calendar.startOfDay(for: date)
        return max(0, calendar.dateComponents([.day], from: from, to: to).day ?? 0)
    }

    /// 「第 4 个月」：从 `since` 那个月算第 1 个月（稿图 104：08.01 开始、现在 11.24 ⇒ 第 4 个月）。
    static func monthNumber(since: Date, now: Date, calendar: Calendar = StreetClock.calendar) -> Int {
        max(1, (calendar.dateComponents([.month], from: since, to: now).month ?? 0) + 1)
    }

    /// 那一天是几号。
    static func dayOfMonth(_ date: Date, calendar: Calendar = StreetClock.calendar) -> Int {
        calendar.component(.day, from: date)
    }

    /// 黑块左上那一行（英文稿只有 "SMART TALLY MONTHLY"）。
    static func productLine(lang: String) -> String {
        L("SMART TALLY 月付 · 掌柜联网", "SMART TALLY MONTHLY", lang)
    }

    /// 商品名（设置第一行、去处条）。
    static func productName(lang: String) -> String { L("Smart Tally 月付", "Smart Tally Monthly", lang) }
}

// MARK: - 页模型

struct SubscriptionManageModel: Equatable {

    /// 黑块。
    struct Block: Equatable {
        var k: String
        var tag: String
        var tagStyle: STTag.Style
        /// 大数：要扣的钱数（优惠中 = 下一次要扣的那个数）；价钱没取到 = 「—」（`bigPlaceholder`）。
        var big: String
        var bigPlaceholder: Bool
        var side: String
        var capL: String?
        var capR: String?
    }

    /// 橙边纸条（没扣成那两档）。
    struct Warn: Equatable {
        var small: String
        var text: String
        var bold: [String]
    }

    /// 扣款记录的一行。
    struct Row: Equatable, Identifiable {
        enum Style: Equatable {
            /// 已经扣了的。
            case normal
            /// 还没发生的（灰，稿图 `.row.soft`）。
            case soft
            /// 没扣成的那一笔（金额橙色）。
            case alert
            /// 退了的（划掉）。
            case refunded
            /// 退回来的那一笔（绿「+」，稿图 133 `kind: 'in'`）。
            case refund
        }
        var id: String
        var tm: String
        var n: String
        var s: String?
        var amount: String
        var style: Style = .normal
        /// 点了看那条通知长什么样（稿图 103「提醒你一次」→ 109）。
        var opensNotice = false
    }

    struct Receipt: Equatable {
        var head: String
        var headR: String
        var rows: [Row]
        /// 合计行（「一共付了 £8.97」）；`SubscriptionSnapshot.totalPaid` 给不出就没有这一行。
        var totalLabel: String?
        var totalValue: String?
    }

    /// 列表里的一行（哪几行、什么顺序照稿图 `SUBS[st].list`）。
    enum ListRow: Equatable {
        /// 取消订阅 · Apple ›（开苹果的管理订阅弹层）。
        case cancel(small: String)
        /// 把月费记进订阅铺（开关）。
        case ledgerFee(small: String)
        /// 优惠码 · 恢复购买〔兑换〕〔恢复〕。
        case codes(small: String)
        /// 使用条款 · 隐私政策 · 关于 ›。
        case legal
    }

    /// 底部大钮按下去做什么。
    enum DockAction: Equatable {
        /// 开苹果的管理订阅弹层（继续订 / 去更新付款方式）。
        case appleSheet
        /// 去订阅页（续上 → 稿图 111）。
        case paywall
        /// 直接开苹果的确认订阅弹层（没订过 → 134「开始订阅」：这一页已经写清了价钱和首月怎么算，新稿 §3.19）。
        case purchase
    }

    struct Dock: Equatable {
        var caption: String
        var captionBold: [String]
        var title: String
        var action: DockAction
    }

    var block: Block
    var warn: Warn?
    /// 没订过的人没有扣款记录 ⇒ nil（不摆空小票）。
    var receipt: Receipt?
    /// 掌柜（纸白气泡）那一句：已取消、到期、退款才有。
    var keeperLine: String?
    var keeperBold: [String] = []
    /// 订阅页上那一段「联网时话和账发给谁、先问、有用量上限」（R7B，2026-11-17，设计 §3.27「134 也加了」）：
    /// **只有没订过（134）有**，不管能不能用首月免费、价钱取没取到 —— 这一页的「开始订阅」直接开 Apple 的弹层、不经过订阅页。
    /// 别的八档（103 / 104 / 106 / 107 / 125 / 131 / 132 / 133）都是 nil；106「继续订」是订着的人接着订，不加。字同订阅页（`PaywallCopy.fact`）。
    var fact: PaywallPageModel.Caption?
    var rows: [ListRow]
    var note: String?
    var dock: Dock?

    // MARK: 拼

    /// - Parameters:
    ///   - feeOn: 「把月费记进订阅铺」现在开没开（小字前面加不加「开着 · 」）。
    ///   - feeReceiptUndone: 退款那一档的小字要不要说「订阅铺那张月费小票也撤了」（F9-59 自动撤的那一张；
    ///     页面传「月费开关开着」—— 开着才打过那一张。近似：那一笔扣款时开关是不是开着没记，见 S4-NOTES「存疑」）。
    ///   - feeReceipts: 订阅铺里已经打了几张月费小票（挂在那条月费账单名下、还在的；页面从账上数，夹具 / 稿图屏见 `SubscriptionManagePage`）。
    ///     只有 104 那一种小字带「已经打了 N 张」（新稿各档原字：订阅中、开着；0 张不印），别的档不印。
    static func make(snapshot s: SubscriptionSnapshot, now: Date, lang: String, feeOn: Bool = true, feeReceiptUndone: Bool = true,
                     feeReceipts: Int = 0, calendar: Calendar = StreetClock.calendar) -> SubscriptionManageModel {
        let std = s.price
        let next = s.nextCharge
        let end = s.period?.end
        /// 列表里「取消订阅」：自己的订阅、而且还会续（家人共享来的不是这个人的订阅，不显示 —— 总控补充）。
        let canCancel = s.autoRenews && !s.isFamilyShared && s.state != .never
        /// 「把月费记进订阅铺」：订着、还会再扣钱、钱是自己付的才显示（F8-37「没订阅不显示」；已取消的不会再扣，照稿图 106 不摆；
        /// 没扣成的两档稿图没画这一行 —— 新稿 §3.19：补扣成了回到「订阅中」再出现）。
        let showsFee = s.cloudEntitled && s.autoRenews && !s.isFamilyShared && s.state != .gracePeriod

        var rows: [ListRow] = []
        func cancelRow(_ small: String) { if canCancel { rows.append(.cancel(small: small)) } }
        func feeRow(from date: Date?) {
            guard showsFee else { return }
            rows.append(.ledgerFee(small: feeSmall(next: next, standard: std, from: date, onOffer: s.isOnOffer, feeOn: feeOn,
                                                   printed: feeReceipts, lang: lang, calendar: calendar)))
        }
        func codesRow() { rows.append(.codes(small: L("有码点「兑换」· 换了手机、重装点「恢复」", "Redeem a code · or restore", lang))) }
        /// 新稿：没扣成的两档列表里只有「取消订阅」「优惠码 · 恢复购买」两行（没有「使用条款 · 隐私政策」）。
        func tail(legal: Bool = true) {
            codesRow()
            if legal { rows.append(.legal) }
        }

        let renewSide = L("每月 · 自动续\n随时能取消", "a month · auto-renews\ncancel any time", lang)
        let bigStd = std?.display ?? "—"
        var block = Block(k: SubFormat.productLine(lang: lang), tag: "", tagStyle: .lime, big: bigStd, bigPlaceholder: std == nil,
                          side: renewSide, capL: nil, capR: nil)
        var model = SubscriptionManageModel(block: block, rows: [])
        var receiptRows: [Row] = []
        var head = L("BILLING · 扣款记录", "BILLING · CHARGES", lang)
        var headR = L("Apple 代收", "Billed by Apple", lang)
        var totalLabel = L("一共付了", "PAID IN TOTAL", lang)
        var printsCharges = true
        let usualBold = L("记账、收摊、账本照常", "logging and the ledger work as usual", lang)

        switch s.state {

        case .trial:
            block.tag = L("首月免费", "First month free", lang)
            if let end { block.capL = L("免费到 \(SubFormat.md(end))", "Free until \(SubFormat.md(end))", lang) }
            if let next, let p = next.price {
                block.capR = L("\(SubFormat.md(next.date)) 第一次扣 \(p.display)", "First charge \(SubFormat.md(next.date)) · \(p.display)", lang)
            }
            head = L("TIMELINE · 首月", "TIMELINE · FIRST MONTH", lang)
            headR = block.capL ?? ""
            totalLabel = L("到今天付了", "PAID SO FAR", lang)
            // 小票照时间往下：开始（那一笔 £0）→ 提醒 → 第一次扣款。
            if let start = s.period?.start {
                let paid = s.period?.paid
                receiptRows.append(Row(id: "start", tm: SubFormat.md(start), n: PaywallCopy.rowStart(lang),
                                       s: L("首月免费", "first month free", lang), amount: paid.map(SubFormat.bare) ?? "—"))
            }
            if let r = s.reminder(calendar: calendar) {
                let days = SubscriptionReminder.leadDays
                receiptRows.append(Row(id: "reminder", tm: SubFormat.md(r.fireDate), n: L("提醒你一次", "One reminder", lang),
                                       s: L("还剩 \(days) 天的时候 · 通知 + 街上一张纸条", "\(days) days before · alert + street note", lang),
                                       amount: "—", style: .soft, opensNotice: true))
            }
            if let next {
                let day = SubFormat.dayOfMonth(next.date, calendar: calendar)
                receiptRows.append(Row(id: "first", tm: SubFormat.md(next.date), n: L("第一次扣款", "First charge", lang),
                                       s: L("之后每月 \(day) 号 · 自动续", "then the \(STDates.ordinal(day)) monthly · auto-renews", lang),
                                       amount: next.price.map(SubFormat.bare) ?? "—"))
            }
            if let end {
                cancelRow(L("现在取消：掌柜照样免费联网到 \(SubFormat.md(end))，之后不扣钱",
                            "Cancel now: online free until \(SubFormat.md(end)), then no charge", lang))
            }
            feeRow(from: next?.date)
            tail()
            model.note = cancelNote(lang: lang)
            printsCharges = false

        case .active:
            let offer = s.offer
            if let offer {
                // 125 优惠码用着：大数换成下一次要扣的那个数，旁边写还有几次、之后多少。
                block.tag = L("优惠中", "Offer on", lang)
                let offerPrice = next?.price ?? offer.price
                block.big = offerPrice?.display ?? bigStd
                block.bigPlaceholder = offerPrice == nil && std == nil
                var side: [String] = []
                if let left = offer.periodsLeft, left > 0 {
                    side.append(L("每月 · 接下来 \(left) 次", "a month · next \(left) charges", lang))
                } else {
                    side.append(L("每月 · 自动续", "a month · auto-renews", lang))
                }
                if let std { side.append(L("之后 \(SubFormat.perMonth(std, lang: lang))", "then \(SubFormat.perMonth(std, lang: lang))", lang)) }
                block.side = side.joined(separator: "\n")
                if let next, let p = next.price {
                    block.capL = L("下次扣款 \(SubFormat.md(next.date)) · \(p.display)", "Next \(SubFormat.md(next.date)) · \(p.display)", lang)
                }
                if let back = offer.endsAt, let std {
                    block.capR = L("\(SubFormat.md(back)) 回到 \(std.display)", "\(SubFormat.md(back)) back to \(std.display)", lang)
                }
                receiptRows += offerRows(offer: offer, snapshot: s, lang: lang, calendar: calendar)
            } else {
                block.tag = L("订阅中", "Active", lang)
                if let next {
                    let days = SubFormat.daysLeft(until: next.date, now: now, calendar: calendar)
                    block.capL = L("下次扣款 \(SubFormat.md(next.date)) · 还有 \(days) 天", "Next \(SubFormat.md(next.date)) · in \(days) days", lang)
                    let last = SubscriptionReminder.dayBefore(next.date, calendar: calendar)
                    receiptRows.append(Row(id: "next", tm: SubFormat.md(next.date), n: L("下一次", "Next", lang),
                                           s: L("自动续 · 最晚 \(SubFormat.md(last)) 取消就不扣", "Auto-renews · cancel by \(SubFormat.md(last)): no charge", lang),
                                           amount: next.price.map(SubFormat.bare) ?? "—", style: .soft))
                }
                if let since = s.since {
                    let n = SubFormat.monthNumber(since: since, now: now, calendar: calendar)
                    block.capR = L("\(SubFormat.md(since)) 开始 · 第 \(n) 个月", "Since \(SubFormat.md(since)) · month \(n)", lang)
                }
            }
            if let end {
                cancelRow(offer != nil
                    ? L("取消了优惠也跟着停；掌柜还能联网到 \(SubFormat.md(end))", "Cancelling ends the offer too; online until \(SubFormat.md(end))", lang)
                    : L("取消了掌柜还能联网到 \(SubFormat.md(end))；之后用手机自带的", "Online until \(SubFormat.md(end)); on-device after", lang))
            }
            feeRow(from: nil)
            tail()
            model.note = offer != nil ? offerNote(snapshot: s, lang: lang, calendar: calendar) : cancelNote(lang: lang)

        case .cancelled:
            block.tag = L("已取消", "Cancelled", lang)
            block.tagStyle = .paper
            block.side = L("每月\n不再自动续", "a month\nwon't renew", lang)
            if let end {
                let days = SubFormat.daysLeft(until: end, now: now, calendar: calendar)
                block.capL = L("能联网到 \(SubFormat.md(end)) · 还有 \(days) 天", "Online until \(SubFormat.md(end)) · \(days) days left", lang)
                block.capR = L("之后不扣钱", "no charge after", lang)
                // 稿图这一行的小字「11.20 取消的」给不出（契约 §4.6 第 1 条：续订信息里没有哪天关的自动续）⇒ 不印。
                receiptRows.append(Row(id: "end", tm: SubFormat.md(end), n: L("到期 · 不再扣款", "Ends · no more charges", lang),
                                       s: nil, amount: "—", style: .soft))
                let spoken = SubFormat.spoken(end, lang: lang)
                model.keeperLine = L("\(SubFormat.md(end)) 之后我不再联网，改用手机自带的，能办的少一些；\(usualBold)。想接着联网，\(SubFormat.md(end)) 前点「继续订」，中间一天不断。",
                                     "After \(spoken) I go offline and on-device, which does less; \(usualBold). To stay online, tap \"Keep subscription\" before \(spoken).",
                                     lang)
                model.keeperBold = [usualBold]
            }
            tail()
            if let std {
                let caption: String
                if let end {
                    caption = L("\(SubFormat.md(end)) 照常扣 \(std.display) · 在 Apple 的弹层里按",
                                "\(SubFormat.md(end)) as usual: \(std.display) · on Apple's sheet", lang)
                } else {
                    caption = L("在 Apple 的弹层里按", "on Apple's sheet", lang)
                }
                model.dock = Dock(caption: caption, captionBold: [std.display],
                                  title: L("继续订 · \(SubFormat.perMonth(std, lang: lang))", "Keep subscription · \(SubFormat.perMonth(std, lang: lang))", lang),
                                  action: .appleSheet)
            } else {
                model.dock = Dock(caption: L("在 Apple 的弹层里按", "on Apple's sheet", lang), captionBold: [],
                                  title: L("继续订", "Keep subscription", lang), action: .appleSheet)
            }

        case .gracePeriod:
            // 107 没扣成 · 宽限期里：掌柜照常联网。
            block.tag = L("没扣成", "Payment failed", lang)
            block.tagStyle = .orange
            block.side = L("每月 · 自动续\nApple 在重试", "a month · auto-renews\nApple is retrying", lang)
            if let next {
                block.capL = L("\(SubFormat.md(next.date)) 的月费没扣成", "The \(SubFormat.md(next.date)) fee didn't go through", lang)
                // 新稿这一行写「卡过期或余额不够 · Apple 还会再试」：常见的两种原因，不是苹果给的那一种（苹果不给原因，契约 §4.6 第 2 条）。
                receiptRows.append(Row(id: "failed", tm: SubFormat.md(next.date), n: L("没扣成", "Payment failed", lang),
                                       s: L("卡过期或余额不够 · Apple 还会再试", "Expired card or low funds", lang),
                                       amount: next.price.map(SubFormat.bare) ?? "—", style: .alert))
            }
            if let until = s.graceUntil {
                block.capR = L("还能联网到 \(SubFormat.md(until))", "online until \(SubFormat.md(until))", lang)
                let by = L("\(SubFormat.md(until)) 前", "By \(SubFormat.spoken(until, lang: lang))", lang)
                model.warn = Warn(small: L("BILLING · 付款方式有问题", "BILLING · PAYMENT METHOD PROBLEM", lang),
                                  text: L("Apple 还会再试几次。\(by)更新一下付款方式，中间一天不断；过了那天掌柜先不联网，记账照常。",
                                          "Apple will retry. \(by) update your payment method and nothing breaks. After that the Keeper goes offline; logging works as usual.",
                                          lang),
                                  bold: [by])
            }
            cancelRow(L("不想续了就取消，Apple 不再重试", "Cancel and Apple stops retrying", lang))
            tail(legal: false)
            model.dock = Dock(caption: L("Apple 账户 › 付款与配送 · 更新了自动补扣", "Apple Account › Payment & Shipping", lang), captionBold: [],
                              title: L("去更新付款方式", "Update payment method", lang), action: .appleSheet)

        case .billingRetry:
            // 131 没扣成 · 过了宽限期：掌柜联网停了，Apple 还在重试；补扣成了自动接上。
            block.tag = L("联网停了", "Offline", lang)
            block.tagStyle = .orange
            block.side = L("每月 · 自动续\nApple 还在重试", "a month · auto-renews\nApple still retrying", lang)
            let lapseDay = s.lapse.map { SubFormat.md($0.date) }
            if let next {
                block.capL = L("\(SubFormat.md(next.date)) 的月费没扣成", "The \(SubFormat.md(next.date)) fee didn't go through", lang)
                receiptRows.append(Row(id: "failed", tm: SubFormat.md(next.date), n: L("没扣成", "Payment failed", lang),
                                       s: lapseDay.map { L("Apple 还在重试 · 宽限到 \($0)", "Apple still retrying · grace ended \($0)", lang) }
                                           ?? L("Apple 还在重试", "Apple still retrying", lang),
                                       amount: next.price.map(SubFormat.bare) ?? "—", style: .alert))
            }
            if let lapseDay { block.capR = L("\(lapseDay) 起掌柜不联网", "Keeper offline since \(lapseDay)", lang) }
            model.warn = Warn(small: L("BILLING · 宽限期过了", "BILLING · GRACE PERIOD OVER", lang),
                              text: L("掌柜联网先停了，现在用手机自带的；记账照常。付款方式更新好、补扣成了，就接着联网。",
                                      "The Keeper is offline and on-device for now; logging works as usual. Update your payment method and it's back online once the charge goes through.",
                                      lang),
                              bold: [])
            cancelRow(L("不想续了就取消，Apple 不再重试", "Cancel and Apple stops retrying", lang))
            tail(legal: false)
            model.dock = Dock(caption: L("开的是 Apple 的订阅管理 · 补扣成了自动接上", "Opens Apple's subscription page", lang), captionBold: [],
                              title: L("去更新付款方式", "Update payment method", lang), action: .appleSheet)

        case .expired:
            // 132 到期了。
            block.tag = L("已到期", "Ended", lang)
            block.tagStyle = .paper
            block.side = L("每月\n现在没订", "a month\nnot subscribed", lang)
            block.capR = L("掌柜用手机自带的", "Keeper on-device", lang)
            if let lapse = s.lapse {
                let day = SubFormat.md(lapse.date)
                block.capL = L("\(day) 到期了", "Ended \(day)", lang)
                // 稿图这一行的小字「11.20 取消的」给不出 ⇒ 不印（同 106）。
                receiptRows.append(Row(id: "end", tm: day, n: L("到期 · 没再扣款", "Ended · no further charge", lang),
                                       s: nil, amount: "—", style: .soft))
            }
            model.keeperLine = L("我现在不联网，用的是手机自带的，能办的少一些；\(usualBold)。想接着联网，点「续上」。",
                                 "I'm offline and on-device for now, which does less; \(usualBold). To go back online, tap Resubscribe.", lang)
            model.keeperBold = [usualBold]
            tail()
            model.dock = resubscribeDock(snapshot: s, now: now, lang: lang, calendar: calendar)

        case .revoked:
            // 133 退款了：多一行绿色的退款（哪天退的 = 联网停的那天），退的那一笔划掉；一共付了多少跟着减（快照里的数）。
            block.tag = L("已退款", "Refunded", lang)
            block.tagStyle = .paper
            block.side = L("每月\n现在没订", "a month\nnot subscribed", lang)
            block.capR = L("掌柜用手机自带的", "Keeper on-device", lang)
            let refunded = s.charges.first { $0.refunded }
            if let refunded {
                let md = SubFormat.md(refunded.date)
                block.capL = L("\(md) 那笔退回去了", "The \(md) fee was refunded", lang)
                if let lapse = s.lapse {
                    let sub = feeReceiptUndone
                        ? L("Apple 退了 \(md) 那笔 · 订阅铺那张月费小票也撤了", "Apple refunded \(md) · fee receipt in Subs removed", lang)
                        : L("Apple 退了 \(md) 那笔", "Apple refunded \(md)", lang)
                    receiptRows.append(Row(id: "refund", tm: SubFormat.md(lapse.date), n: L("退款", "Refund", lang), s: sub,
                                           amount: refunded.amount.map(SubFormat.bare) ?? "—", style: .refund))
                }
            } else if let lapse = s.lapse {
                block.capL = L("\(SubFormat.md(lapse.date)) 退款了", "Refunded \(SubFormat.md(lapse.date))", lang)
            }
            tail()
            model.dock = resubscribeDock(snapshot: s, now: now, lang: lang, calendar: calendar)

        case .never:
            // 134 没订过：写清首月怎么算；不订也行。主钮直接开苹果的确认订阅弹层。
            let fact = PaywallCopy.fact(lang)
            model.fact = PaywallPageModel.Caption(text: fact.text, bold: fact.bold)
            let free = s.introEligible == true && s.intro?.mode == .freeTrial
            block.tag = L("没订", "Not subscribed", lang)
            block.tagStyle = .paper
            block.side = free ? L("每月 · 自动续\n首月免费", "a month · auto-renews\nfirst month free", lang)
                              : L("每月 · 自动续", "a month · auto-renews", lang)
            block.capL = L("没订 · 掌柜用手机自带的", "Keeper on-device", lang)
            block.capR = L("订了掌柜才联网", "subscribe to go online", lang)
            if free, let std {
                // 还没订，小票上不写具体的日子：第 1 天 / 到期前 / 满 1 月（新稿 134）。
                head = L("HOW · 首月怎么算", "HOW THE FREE MONTH WORKS", lang)
                headR = L("还没订", "Not yet", lang)
                totalLabel = L("今天要付", "DUE TODAY", lang)
                let days = SubscriptionReminder.leadDays
                let intro = s.intro?.price
                receiptRows = [
                    Row(id: "day1", tm: L("第 1 天", "Day 1", lang), n: PaywallCopy.rowStart(lang), s: L("首月免费", "first month free", lang),
                        amount: intro.map(SubFormat.bare) ?? "—"),
                    Row(id: "remind", tm: L("到期前", "Before", lang), n: L("提醒你一次", "One reminder", lang),
                        s: L("还剩 \(days) 天的时候 · 通知 + 街上一张纸条", "\(days) days before · alert + street note", lang),
                        amount: "—", style: .soft),
                    Row(id: "month1", tm: L("满 1 月", "Mo. 1", lang), n: L("第一次扣款", "First charge", lang),
                        s: L("之后每月同一天 · 自动续", "then the same day monthly · auto-renews", lang), amount: SubFormat.bare(std)),
                ]
                model.receipt = Receipt(head: head, headR: headR, rows: receiptRows, totalLabel: totalLabel, totalValue: intro?.display)
            }
            printsCharges = false
            tail()
            if let std {
                let title = L("开始订阅 · \(SubFormat.perMonth(std, lang: lang))", "Subscribe · \(SubFormat.perMonth(std, lang: lang))", lang)
                if free, let today = s.intro?.price.display {
                    model.dock = Dock(caption: L("首月免费 · 今天 \(today) · 不订也行，记账照常", "1st month free · today \(today) · optional", lang),
                                      captionBold: [today], title: title, action: .purchase)
                } else {
                    let caption = PaywallCopy.captionPlain(price: std.display, lang)
                    model.dock = Dock(caption: caption.text, captionBold: caption.bold, title: title, action: .purchase)
                }
            } else {
                model.dock = Dock(caption: L("价钱要从 Apple 那儿取，取到之前不写数。", "The price comes from Apple; no number is shown until it arrives.", lang),
                                  captionBold: [], title: L("开始订阅", "Subscribe", lang), action: .purchase)
            }
        }

        // 已经扣过的每一笔（新的在前；首月免费中、没订过那两档上面已经印过各自的时间线）。
        if printsCharges {
            receiptRows += s.charges.map { chargeRow($0, lang: lang) }
        }
        model.block = block
        model.rows = rows
        if model.receipt == nil, !receiptRows.isEmpty {
            model.receipt = Receipt(head: head, headR: headR, rows: receiptRows,
                                    totalLabel: s.totalPaid == nil ? nil : totalLabel, totalValue: s.totalPaid?.display)
        }
        return model
    }

    // MARK: 零件

    /// 已经发生的一笔：月付 · 已扣 / 首月免费 / 优惠价 · 已扣；退了的划掉。
    static func chargeRow(_ c: SubscriptionCharge, lang: String) -> Row {
        let name: String
        switch c.kind {
        case .freeTrial: name = L("首月免费", "First month free", lang)
        case .standard: name = c.refunded ? L("月付 · 已退", "Monthly · refunded", lang) : L("月付 · 已扣", "Monthly · charged", lang)
        case .offer: name = c.refunded ? L("优惠价 · 已退", "Offer price · refunded", lang) : L("优惠价 · 已扣", "Offer price · charged", lang)
        }
        return Row(id: "charge-\(c.id)", tm: SubFormat.md(c.date), n: name, s: nil,
                   amount: c.amount.map(SubFormat.bare) ?? "—", style: c.refunded ? .refunded : .normal)
    }

    /// 125 小票最上面两行（都还没发生）：哪天回到原价、接下来几次按优惠价扣。给不出的那一行不印。
    static func offerRows(offer: SubscriptionOffer, snapshot s: SubscriptionSnapshot, lang: String, calendar: Calendar) -> [Row] {
        var rows: [Row] = []
        if let back = offer.endsAt, let std = s.price {
            var sub = L("自动续", "auto-renews", lang)
            if let r = s.reminder(calendar: calendar), r.kind == .offerEnding {
                sub = L("\(SubFormat.md(r.fireDate)) 提醒你一次 · 自动续", "one reminder \(SubFormat.md(r.fireDate)) · auto-renews", lang)
            }
            rows.append(Row(id: "offer-end", tm: SubFormat.md(back), n: L("回到原价", "Back to full price", lang), s: sub,
                            amount: SubFormat.bare(std), style: .soft))
        }
        if let next = s.nextCharge, let price = next.price ?? offer.price {
            var name = L("优惠价", "Offer price", lang)
            var parts: [String] = []
            if let left = offer.periodsLeft, left > 0 {
                name = L("优惠价 × \(left)", "Offer price × \(left)", lang)
                // 只有下一次的日子是苹果给的；后面几次是按月推的（契约 §4.5）。
                let days = (0..<left).compactMap { calendar.date(byAdding: .month, value: $0, to: next.date) }.map(SubFormat.md)
                parts.append(L("\(days.joined(separator: " · ")) 各扣一次", days.joined(separator: " · "), lang))
            }
            if let label = offer.label { parts.append(label) }
            rows.append(Row(id: "offer-next", tm: SubFormat.md(next.date), n: name, s: parts.isEmpty ? nil : parts.joined(separator: " · "),
                            amount: SubFormat.bare(price), style: .soft))
        }
        return rows
    }

    /// 「把月费记进订阅铺」那一行的小字；开着时前面加「开着 · 」（新稿 §3.19 改字对照：订了默认开，开关画成开）。
    /// 稿图 104 后半句「已经打了 3 张」（S4 收尾）：`printed` = 订阅铺里已经打了几张；只在订阅中（不是首月、不在优惠价上）、开着、> 0 张时接上，
    /// 中文照稿图 104，英文照 i18n-en-7「On · £2.99 on the 1st · 3 printed」。首月（103，那时还一张没打）、优惠中（125 稿图没写）、
    /// 关着（稿图没画）不印。
    static func feeSmall(next: SubscriptionUpcomingCharge?, standard: SubscriptionPrice?, from: Date?, onOffer: Bool, feeOn: Bool = true,
                         printed: Int = 0, lang: String, calendar: Calendar) -> String {
        var base: (zh: String, en: String)
        if let next {
            let day = SubFormat.dayOfMonth(next.date, calendar: calendar)
            if onOffer {
                // 优惠价期间每次扣的数会变：照稿图 125 的写法「扣多少记多少」。
                base = ("每月 \(day) 号自动打一张 · 扣多少记多少", "monthly on the \(STDates.ordinal(day)) · as charged")
            } else if let price = next.price ?? standard {
                base = from.map { ("\(SubFormat.md($0)) 起每月 \(day) 号自动打一张 \(price.display)",
                                   "from \(SubFormat.md($0)): \(price.display) on the \(STDates.ordinal(day))") }
                    ?? ("每月 \(day) 号自动打一张 \(price.display)", "\(price.display) on the \(STDates.ordinal(day))")
                if from == nil, feeOn, printed > 0 {
                    base = (base.zh + " · 已经打了 \(printed) 张", base.en + " · \(printed) printed")
                }
            } else {
                base = ("每月 \(day) 号自动打一张", "on the \(STDates.ordinal(day)), monthly")
            }
        } else {
            base = ("每次扣款那天自动打一张", "a receipt on each charge day")
        }
        return feeOn ? L("开着 · \(base.zh)", "On · \(base.en)", lang) : L(zh: base.zh, en: base.en.prefix(1).uppercased() + base.en.dropFirst(), lang)
    }

    /// 页底那段小字（103 / 104）。
    static func cancelNote(lang: String) -> String {
        L("取消是在 Apple 的弹层里按，一步到位；我们不拦、不问为什么。不订了，记账、收摊、账本照常，掌柜改用手机自带的。",
          "You cancel on Apple's sheet, in one step; we don't block you or ask why. Without it, logging and the ledger work as usual; the Keeper goes on-device.",
          lang)
    }

    /// 125 页底那段小字：后半句（提醒、回到原价）要有那一次提醒才印。
    static func offerNote(snapshot s: SubscriptionSnapshot, lang: String, calendar: Calendar) -> String {
        var text = L("优惠码是在 Apple 的弹层里兑的，价钱以 Apple 的收据为准。",
                     "Codes are redeemed on Apple's sheet; Apple's receipt is the price that counts.", lang)
        if let r = s.reminder(calendar: calendar), r.kind == .offerEnding, let std = s.price {
            let days = SubscriptionReminder.leadDays
            text += L("优惠到期前 \(days) 天提醒你一次，之后回到每月 \(std.display)。",
                      " One reminder \(days) days before the offer ends, then back to \(std.display) a month.", lang)
        }
        return text
    }

    /// 到期 / 退款之后的「续上」：去订阅页（111）。小字照新稿 132 / 133「今天扣 £2.99 · 首月免费只有一次，用过了」，只印给得出的。
    static func resubscribeDock(snapshot s: SubscriptionSnapshot, now: Date, lang: String, calendar: Calendar) -> Dock {
        guard let std = s.price else {
            return Dock(caption: L("随时能取消", "cancel any time", lang), captionBold: [],
                        title: L("续上", "Resubscribe", lang), action: .paywall)
        }
        let title = L("续上 · \(SubFormat.perMonth(std, lang: lang))", "Resubscribe · \(SubFormat.perMonth(std, lang: lang))", lang)
        if let p = s.projection(now: now, calendar: calendar), !p.usesIntro {
            return Dock(caption: L("今天扣 \(p.dueToday.display) · 首月免费只有一次，用过了", "Today: \(p.dueToday.display) · free month already used", lang),
                        captionBold: [p.dueToday.display], title: title, action: .paywall)
        }
        return Dock(caption: L("随时能取消", "cancel any time", lang), captionBold: [], title: title, action: .paywall)
    }
}
