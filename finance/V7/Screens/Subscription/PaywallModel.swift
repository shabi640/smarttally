//
//  PaywallModel.swift
//  finance · v7 第三轮 · 单元 S2a —— 订阅页（99 / 102 / 111）要画的字与数（纯数据、Equatable，单测直接比）
//
//  输入只有四样：订阅快照（`SubscriptionSnapshot`，契约 SUB-CONTRACT.md §2）、来路、钮上面那张纸条（页面当次记着的）、现在几点。
//  三种写法：
//  · `fresh`      还能用首月免费（`introEligible == true` 且商品上配着免费试用）—— 稿图 99：标「首月免费」、小票「首月怎么算」；
//  · `returning`  首月免费用过了（`introEligible == false`）—— 稿图 111：标「今天扣款」、小票「续上之后」；
//  · `plain`      还不知道（`introEligible == nil`）或商品上没配免费试用 —— 稿图没有：不许诺免费、不替苹果说今天扣多少，不画那张小票。
//  价钱没取到（`price == nil`）：大数画「—」、不写任何钱数；`catalog == .unreachable` 再出 OFFLINE 那张纸条、钮变「再试一次」。
//  日子全是按日历推的预告（`SubscriptionSnapshot.projection(now:)`），订上之后以苹果给的为准。
//  左上（S4 照新稿 146）：第一次打开（引导走完 / 跳过，99）是荧光黄的标「订阅」；别处进来的（146 / 111）是「‹ 来的那一页」。
//  钮那一栏（新稿 `btrow2`）：左「先不订，进街区」/「先不订」，右荧光黄的价钱钮 —— 三种写法都有出口。
//  R7B（2026-11-17，设计 §3.27 第 7、9 件）：小标签那一排下面多一段 `fact`（三种写法、有没有纸条都一样）。
//

import Foundation

/// 钮上面那张纸条是哪一种（稿图 §3.19「订阅页上的纸条」表）。
enum PaywallNotice: Hashable, Sendable {
    /// 没订成（NOT DONE；102 画的就是它）。
    case failed(SubscriptionPurchaseFailure.Reason)
    /// 等批准（WAITING）：钮变灰。
    case waiting
    /// 连不上 App Store（OFFLINE）：哪一步连不上。
    case offline(Step)
    /// 恢复购买没找到（NOT FOUND）。
    case notFound

    enum Step: String, Hashable, Sendable {
        /// 价钱没取到（快照的 `catalog == .unreachable`）。
        case catalog
        case purchase, restore, redeem
    }
}

struct PaywallPageModel: Equatable {

    enum Kind: String, Equatable { case fresh, returning, plain }

    /// 顶条左边：荧光黄的标「订阅」（第一次打开，99），或者一颗「‹ 来的那一页」的返回钮（146 / 111；按了同「先不订」）。
    enum Lead: Equatable {
        case tag(String)
        case back(String)
    }

    struct BlockTag: Equatable {
        var text: String
        var lime: Bool
    }

    struct Block: Equatable {
        var kicker: String
        var tag: BlockTag?
        var big: String
        var bigPlaceholder: Bool
        var side: String
        var capL: String?
        var capR: String?
    }

    struct Row: Equatable {
        var tm: String
        var name: String
        var sub: String
        var amount: String
        /// 灰的那一行（稿图 `.rc .row.soft`：「提醒你一次」）。
        var soft = false
    }

    struct Line: Equatable {
        var k: String
        var v: String
    }

    struct How: Equatable {
        var head: String
        var headR: String
        var rows: [Row]
        var lines: [Line]
        var totalLabel: String
        var totalValue: String
        var metaL: String?
        var metaR: String?
    }

    struct NoticeText: Equatable {
        var small: String
        var text: String
        var bold: [String]
    }

    struct Caption: Equatable {
        var text: String
        var bold: [String]
    }

    enum Action: Equatable { case purchase, refresh, none }

    struct CTA: Equatable {
        var title: String
        /// 灰的、按不动的（「等批准中」、价钱还在取）。
        var dim: Bool
        var action: Action
    }

    var kind: Kind
    var lead: Lead
    var title: String
    var restore: String
    var block: Block
    var how: How?
    var includedKicker: String
    var chips: [String]
    /// 小标签那一排下面、自动续说明上面的一段（R7B，2026-11-17）：联网时话和账发给谁、先问、有用量上限。三种写法、有没有纸条都一样（同一页）。
    var fact: Caption
    var note: String
    /// 自动续说明里界面上的名字（窄屏折行时一整块不拆；字本身是 `note` 的，一个没改）。
    var noteBlocks: [String] = []
    var haveCode: String
    var terms: String
    var privacy: String
    /// 钮那一栏左边那颗：「先不订，进街区」/「先不订」。
    var exit: String
    /// 钮上面那一行小字；有纸条、或价钱没取到时 = nil。
    var caption: Caption?
    var noticeKind: PaywallNotice?
    var notice: NoticeText?
    var cta: CTA

    // MARK: 拼

    /// - Parameters:
    ///   - notice: 页面当次记着的那张纸条（没订成 / 等批准 / 连不上 / 没找到）；nil 时价钱没取到自己出 OFFLINE。
    ///   - backLabel: 不是从引导来的时候左上那颗钮上的字（来的那一页的名字：「街区」「掌柜」「设置」）。
    static func make(snapshot s: SubscriptionSnapshot, source: PaywallSource, notice explicit: PaywallNotice? = nil,
                     backLabel: String, now: Date, lang: String,
                     calendar: Calendar = StreetClock.calendar) -> PaywallPageModel {
        let projection = s.projection(now: now, calendar: calendar)
        let kind: Kind
        if s.introEligible == true, projection?.usesIntro == true {
            kind = .fresh
        } else if s.introEligible == false {
            kind = .returning
        } else {
            kind = .plain
        }
        let price = s.price?.display
        let notice = explicit ?? (s.catalog == .unreachable ? .offline(.catalog) : nil)

        let lead: Lead = source == .onboarding ? .tag(PaywallCopy.tag(lang)) : .back(backLabel)
        let title: String
        switch kind {
        case .fresh: title = PaywallCopy.titleFresh(lang)
        case .returning: title = PaywallCopy.titleReturning(lang)
        case .plain: title = PaywallCopy.titlePlain(lang)
        }

        var block = Block(kicker: PaywallCopy.blockKicker(lang), tag: nil, big: price ?? "—", bigPlaceholder: price == nil,
                          side: PaywallCopy.blockSide(lang), capL: nil, capR: nil)
        var how: How?
        var caption: Caption?
        if let projection, let price {
            let first = projection.firstStandardCharge
            switch kind {
            case .fresh:
                block.tag = BlockTag(text: PaywallCopy.tagFree(lang), lime: true)
                block.capL = PaywallCopy.nothingToday(lang)
                block.capR = PaywallCopy.firstCharge(day: STDates.md(first, calendar: calendar), price: price, lang)
                how = freshHow(s, projection: projection, now: now, lang: lang, calendar: calendar)
                caption = Caption(PaywallCopy.captionFresh(today: projection.dueToday.display,
                                                           from: STDates.monthDay(first, lang: lang, calendar: calendar),
                                                           price: price, lang))
            case .returning:
                let next = calendar.date(byAdding: .month, value: 1, to: now) ?? now
                let day = calendar.component(.day, from: next)
                block.tag = BlockTag(text: PaywallCopy.tagChargedToday(lang), lime: false)
                block.capL = PaywallCopy.chargedToday(price: price, lang)
                block.capR = PaywallCopy.thenMonthly(dayOfMonth: day, lang)
                how = returningHow(projection: projection, now: now, next: next, lang: lang, calendar: calendar)
                caption = Caption(PaywallCopy.captionReturning(price: price, dayOfMonth: day, lang))
            case .plain:
                caption = Caption(PaywallCopy.captionPlain(price: price, lang))
            }
        }
        if notice != nil { caption = nil }

        let cta: CTA
        if price == nil {
            cta = s.catalog == .pending
                ? CTA(title: PaywallCopy.subscribe(price: nil, lang), dim: true, action: .none)
                : CTA(title: PaywallCopy.tryAgain(price: nil, lang), dim: false, action: .refresh)
        } else {
            switch notice {
            case .waiting?:
                cta = CTA(title: PaywallCopy.waitingButton(lang), dim: true, action: .none)
            case .failed?, .offline(.purchase)?:
                cta = CTA(title: PaywallCopy.tryAgain(price: price, lang), dim: false, action: .purchase)
            default:
                cta = CTA(title: kind == .returning ? PaywallCopy.resubscribe(price: price ?? "", lang)
                                                    : PaywallCopy.subscribe(price: price, lang),
                          dim: false, action: .purchase)
            }
        }

        return PaywallPageModel(
            kind: kind, lead: lead, title: title, restore: PaywallCopy.restore(lang), block: block, how: how,
            includedKicker: PaywallCopy.includedKicker(lang), chips: PaywallCopy.includedChips(lang),
            fact: Caption(PaywallCopy.fact(lang)),
            note: PaywallCopy.renewNote(price: price, lang), noteBlocks: PaywallCopy.renewNoteBlocks(lang),
            haveCode: PaywallCopy.haveCode(lang), terms: PaywallCopy.terms(lang), privacy: PaywallCopy.privacy(lang),
            exit: PaywallCopy.notNow(source, lang),
            caption: caption, noticeKind: notice,
            notice: notice.map { NoticeText(PaywallCopy.notice($0, lang)) },
            cta: cta)
    }

    /// 稿图 99「HOW · 首月怎么算」：今天 £0 → 提醒日 → 第一次扣款。
    private static func freshHow(_ s: SubscriptionSnapshot, projection p: SubscriptionProjection, now: Date,
                                 lang: String, calendar: Calendar) -> How {
        let first = p.firstStandardCharge
        var rows = [Row(tm: PaywallCopy.todayShort(lang), name: PaywallCopy.rowStart(lang),
                        sub: PaywallCopy.rowStartSub(md: STDates.md(now, calendar: calendar),
                                                     weekday: PaywallCopy.weekday(now, lang, calendar: calendar), lang),
                        amount: PaywallCopy.bare(p.dueToday))]
        if let remind = p.reminderDate {
            rows.append(Row(tm: STDates.md(remind, calendar: calendar), name: PaywallCopy.rowRemind(lang),
                            sub: PaywallCopy.rowRemindSub(days: SubscriptionReminder.leadDays, lang), amount: "—", soft: true))
        }
        if let price = s.price {
            rows.append(Row(tm: STDates.md(first, calendar: calendar), name: PaywallCopy.rowFirstCharge(lang),
                            sub: PaywallCopy.rowFirstChargeSub(dayOfMonth: calendar.component(.day, from: first), lang),
                            amount: PaywallCopy.bare(price)))
        }
        return How(head: PaywallCopy.howFreshHead(lang), headR: PaywallCopy.today(STDates.md(now, calendar: calendar), lang),
                   rows: rows, lines: [], totalLabel: PaywallCopy.dueToday(lang), totalValue: p.dueToday.display,
                   metaL: PaywallCopy.cancelAhead(free: p.dueToday.display, lang), metaR: PaywallCopy.keepsWorking(lang))
    }

    /// 稿图 111「HOW · 续上之后」：今天扣第一笔 → 下个月的今天。
    private static func returningHow(projection p: SubscriptionProjection, now: Date, next: Date,
                                     lang: String, calendar: Calendar) -> How {
        let amount = PaywallCopy.bare(p.dueToday)
        let rows = [Row(tm: PaywallCopy.todayShort(lang), name: PaywallCopy.rowChargeNow(lang),
                        sub: PaywallCopy.rowChargeNowSub(md: STDates.md(now, calendar: calendar),
                                                         weekday: PaywallCopy.weekday(now, lang, calendar: calendar), lang),
                        amount: amount),
                    Row(tm: STDates.md(next, calendar: calendar),
                        name: PaywallCopy.rowThenMonthly(dayOfMonth: calendar.component(.day, from: next), lang),
                        sub: PaywallCopy.rowThenMonthlySub(lang), amount: amount)]
        return How(head: PaywallCopy.howReturningHead(lang), headR: PaywallCopy.today(STDates.md(now, calendar: calendar), lang),
                   rows: rows, lines: PaywallCopy.returningLines(lang).map { Line(k: $0.0, v: $0.1) },
                   totalLabel: PaywallCopy.dueToday(lang), totalValue: p.dueToday.display, metaL: nil, metaR: nil)
    }
}

private extension PaywallPageModel.Caption {
    init(_ pair: (text: String, bold: [String])) { self.init(text: pair.text, bold: pair.bold) }
}

private extension PaywallPageModel.NoticeText {
    init(_ triple: (small: String, text: String, bold: [String])) {
        self.init(small: triple.small, text: triple.text, bold: triple.bold)
    }
}
