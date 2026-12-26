//
//  S2BSubscriptionManageTests.swift
//  financeTests · v7 第三轮 · 单元 S2b —— 设置 › 订阅那一页的页模型（稿图 103 / 104 / 106 / 107 / 125 / 131 / 132 / 133 / 134）
//  S4（2026-11-12）：字照新稿 383eaeea（九种状态各一页；英文照 i18n-en-7）。
//
//  每一档：黑块的标 / 大数 / 两行字、扣款记录的行与合计、列表有哪几行、底部的钮；中英各钉原句。
//  另钉：月费开关的显隐与默认（F8-37）、家人共享不显示「取消订阅」和月费开关、优惠给不出的不印（F8-40）、
//  价钱没取到不写数（F8-33）、全部状态里没有一句旧前提的字（F8-32：歇业 / 全部功能 / 不能记新的）。
//  数据用契约里的现成快照（`SubscriptionFixture`，日子与数照稿图）；「现在」= 稿图的 2026-11-24 09:41。
//  2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名。 没订过那一档（134）的那一段，收方改写「掌柜 AI」。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct S2BSubscriptionManageTests {

    private let now = MockupFixture.date(2026, 11, 24, 9, 41)

    private func page(_ fixture: SubscriptionFixture, lang: String = "zh-Hans", at: Date? = nil, feeOn: Bool = true) -> SubscriptionManageModel {
        SubscriptionManageModel.make(snapshot: fixture.snapshot, now: at ?? now, lang: lang, feeOn: feeOn, feeReceiptUndone: feeOn)
    }

    /// 一页上所有印出来的字（查旧前提的字用）。
    private func allText(_ m: SubscriptionManageModel) -> String {
        var parts: [String] = [m.block.k, m.block.tag, m.block.big, m.block.side, m.block.capL ?? "", m.block.capR ?? "",
                               m.warn?.small ?? "", m.warn?.text ?? "", m.keeperLine ?? "", m.note ?? "",
                               m.dock?.caption ?? "", m.dock?.title ?? "", m.receipt?.head ?? "", m.receipt?.headR ?? "", m.fact?.text ?? ""]
        for row in m.receipt?.rows ?? [] { parts += [row.n, row.s ?? ""] }
        for row in m.rows {
            switch row {
            case .cancel(let small), .ledgerFee(let small), .codes(let small): parts.append(small)
            case .legal: break
            }
        }
        return parts.joined(separator: "\n")
    }

    private func kinds(_ m: SubscriptionManageModel) -> [String] {
        m.rows.map {
            switch $0 {
            case .cancel: return "cancel"
            case .ledgerFee: return "fee"
            case .codes: return "codes"
            case .legal: return "legal"
            }
        }
    }

    // MARK: - 103 首月免费中

    @Test func trialPageLikeMockup103() {
        let m = page(.trial)
        #expect(m.block.k == "SMART TALLY 月付 · 掌柜联网")
        #expect(m.block.tag == "首月免费")
        #expect(m.block.tagStyle == .lime)
        #expect(m.block.big == "£2.99")
        #expect(m.block.side == "每月 · 自动续\n随时能取消")
        #expect(m.block.capL == "免费到 12.01")
        #expect(m.block.capR == "12.01 第一次扣 £2.99")
        let rc = m.receipt
        #expect(rc?.head == "TIMELINE · 首月")
        #expect(rc?.headR == "免费到 12.01")
        #expect(rc?.rows.map(\.tm) == ["11.01", "11.28", "12.01"])
        #expect(rc?.rows.map(\.n) == ["掌柜开始联网", "提醒你一次", "第一次扣款"])
        #expect(rc?.rows.map(\.s) == ["首月免费", "还剩 3 天的时候 · 通知 + 街上一张纸条", "之后每月 1 号 · 自动续"])
        #expect(rc?.rows.map(\.amount) == ["0.00", "—", "2.99"])
        #expect(rc?.rows.map(\.style) == [.normal, .soft, .normal])
        #expect(rc?.rows.map(\.opensNotice) == [false, true, false])
        #expect(rc?.totalLabel == "到今天付了")
        #expect(rc?.totalValue == "£0.00")
        #expect(m.rows == [.cancel(small: "现在取消：掌柜照样免费联网到 12.01，之后不扣钱"),
                           .ledgerFee(small: "开着 · 12.01 起每月 1 号自动打一张 £2.99"),
                           .codes(small: "有码点「兑换」· 换了手机、重装点「恢复」"),
                           .legal])
        #expect(m.note == "取消是在 Apple 的弹层里按，一步到位；我们不拦、不问为什么。不订了，记账、收摊、账本照常，掌柜改用手机自带的。")
        #expect(m.warn == nil)
        #expect(m.keeperLine == nil)
        #expect(m.dock == nil)
    }

    @Test func trialPageInEnglish() {
        let m = page(.trial, lang: "en")
        #expect(m.block.k == "SMART TALLY MONTHLY")
        #expect(m.block.tag == "First month free")
        #expect(m.block.side == "a month · auto-renews\ncancel any time")
        #expect(m.block.capL == "Free until 12.01")
        #expect(m.block.capR == "First charge 12.01 · £2.99")
        #expect(m.receipt?.head == "TIMELINE · FIRST MONTH")
        #expect(m.receipt?.rows.map(\.n) == ["Keeper goes online", "One reminder", "First charge"])
        #expect(m.receipt?.totalLabel == "PAID SO FAR")
        #expect(m.rows.first == .cancel(small: "Cancel now: online free until 12.01, then no charge"))
        #expect(m.rows[1] == .ledgerFee(small: "On · from 12.01: £2.99 on the 1st"))
        #expect(m.note == "You cancel on Apple's sheet, in one step; we don't block you or ask why. Without it, logging and the ledger work as usual; the Keeper goes on-device.")
    }

    /// 月费开关关着：小字不带「开着 · 」。
    @Test func feeSmallFollowsTheSwitch() {
        #expect(page(.trial, feeOn: false).rows[1] == .ledgerFee(small: "12.01 起每月 1 号自动打一张 £2.99"))
        #expect(page(.active, lang: "en", feeOn: false).rows[1] == .ledgerFee(small: "£2.99 on the 1st"))
    }

    // MARK: - 104 订阅中

    @Test func activePageLikeMockup104() {
        let m = page(.active)
        #expect(m.block.tag == "订阅中")
        #expect(m.block.capL == "下次扣款 12.01 · 还有 7 天")
        #expect(m.block.capR == "08.01 开始 · 第 4 个月")
        let rc = m.receipt
        #expect(rc?.head == "BILLING · 扣款记录")
        #expect(rc?.headR == "Apple 代收")
        #expect(rc?.rows.map(\.tm) == ["12.01", "11.01", "10.01", "09.01", "08.01"])
        #expect(rc?.rows.map(\.n) == ["下一次", "月付 · 已扣", "月付 · 已扣", "月付 · 已扣", "首月免费"])
        #expect(rc?.rows.first?.s == "自动续 · 最晚 11.30 取消就不扣")
        #expect(rc?.rows.map(\.amount) == ["2.99", "2.99", "2.99", "2.99", "0.00"])
        #expect(rc?.rows.map(\.style) == [.soft, .normal, .normal, .normal, .normal])
        #expect(rc?.totalLabel == "一共付了")
        #expect(rc?.totalValue == "£8.97")
        // 新稿小字后半句「已经打了 3 张」：这里没传张数（= 0 张）⇒ 不印；有张数时怎么印见 `S4FinalRoundTests`（S4 收尾）。
        #expect(m.rows == [.cancel(small: "取消了掌柜还能联网到 12.01；之后用手机自带的"),
                           .ledgerFee(small: "开着 · 每月 1 号自动打一张 £2.99"),
                           .codes(small: "有码点「兑换」· 换了手机、重装点「恢复」"),
                           .legal])
        #expect(m.dock == nil)
    }

    @Test func activePageInEnglish() {
        let m = page(.active, lang: "en")
        #expect(m.block.tag == "Active")
        #expect(m.block.capL == "Next 12.01 · in 7 days")
        #expect(m.block.capR == "Since 08.01 · month 4")
        #expect(m.receipt?.head == "BILLING · CHARGES")
        #expect(m.receipt?.headR == "Billed by Apple")
        #expect(m.receipt?.rows.map(\.n) == ["Next", "Monthly · charged", "Monthly · charged", "Monthly · charged", "First month free"])
        #expect(m.receipt?.rows.first?.s == "Auto-renews · cancel by 11.30: no charge")
        #expect(m.receipt?.totalLabel == "PAID IN TOTAL")
        #expect(m.rows.first == .cancel(small: "Online until 12.01; on-device after"))
        #expect(m.rows[1] == .ledgerFee(small: "On · £2.99 on the 1st"))
    }

    /// 「还有几天」「第几个月」跟着钟走。
    @Test func daysLeftAndMonthNumberFollowTheClock() {
        let m = page(.active, at: MockupFixture.date(2026, 11, 30, 23, 0))
        #expect(m.block.capL == "下次扣款 12.01 · 还有 1 天")
        #expect(SubFormat.monthNumber(since: MockupFixture.date(2026, 8, 1, 9, 41), now: MockupFixture.date(2026, 8, 20)) == 1)
        #expect(SubFormat.monthNumber(since: MockupFixture.date(2026, 8, 1, 9, 41), now: MockupFixture.date(2026, 12, 1, 12, 0)) == 5)
        #expect(SubFormat.daysLeft(until: MockupFixture.date(2026, 12, 1), now: MockupFixture.date(2026, 12, 5)) == 0)
    }

    // MARK: - 106 已取消

    @Test func cancelledPageLikeMockup106() {
        let m = page(.cancelled)
        #expect(m.block.tag == "已取消")
        #expect(m.block.tagStyle == .paper)
        #expect(m.block.side == "每月\n不再自动续")
        #expect(m.block.capL == "能联网到 12.01 · 还有 7 天")
        #expect(m.block.capR == "之后不扣钱")
        // 稿图这一行的小字「11.20 取消的」苹果给不出 ⇒ 不印。
        #expect(m.receipt?.rows.first == SubscriptionManageModel.Row(id: "end", tm: "12.01", n: "到期 · 不再扣款", s: nil, amount: "—", style: .soft))
        #expect(m.receipt?.rows.count == 5)
        #expect(m.receipt?.totalValue == "£8.97")
        #expect(m.keeperLine == "12.01 之后我不再联网，改用手机自带的，能办的少一些；记账、收摊、账本照常。想接着联网，12.01 前点「继续订」，中间一天不断。")
        #expect(m.keeperBold == ["记账、收摊、账本照常"])
        // 已取消的不会再扣钱：没有「取消订阅」，也不摆月费开关（照稿图 106）。
        #expect(kinds(m) == ["codes", "legal"])
        #expect(m.note == nil)
        #expect(m.dock == SubscriptionManageModel.Dock(caption: "12.01 照常扣 £2.99 · 在 Apple 的弹层里按", captionBold: ["£2.99"],
                                                       title: "继续订 · £2.99 / 月", action: .appleSheet))
        let en = page(.cancelled, lang: "en")
        #expect(en.block.tag == "Cancelled")
        #expect(en.block.side == "a month\nwon't renew")
        #expect(en.block.capL == "Online until 12.01 · 7 days left")
        #expect(en.dock?.title == "Keep subscription · £2.99 / month")
        #expect(en.dock?.caption == "12.01 as usual: £2.99 · on Apple's sheet")
        #expect(en.keeperLine == "After 1 Dec I go offline and on-device, which does less; logging and the ledger work as usual. To stay online, tap \"Keep subscription\" before 1 Dec.")
    }

    // MARK: - 107 没扣成 · 宽限期里

    @Test func gracePageLikeMockup107() {
        let m = page(.grace)
        #expect(m.block.tag == "没扣成")
        #expect(m.block.tagStyle == .orange)
        #expect(m.block.side == "每月 · 自动续\nApple 在重试")
        #expect(m.block.capL == "12.01 的月费没扣成")
        #expect(m.block.capR == "还能联网到 12.17")
        #expect(m.warn?.small == "BILLING · 付款方式有问题")
        #expect(m.warn?.text == "Apple 还会再试几次。12.17 前更新一下付款方式，中间一天不断；过了那天掌柜先不联网，记账照常。")
        #expect(m.warn?.bold == ["12.17 前"])
        #expect(m.receipt?.rows.first == SubscriptionManageModel.Row(id: "failed", tm: "12.01", n: "没扣成", s: "卡过期或余额不够 · Apple 还会再试",
                                                                     amount: "2.99", style: .alert))
        // 新稿：没扣成那两档的列表只有「取消订阅」「优惠码 · 恢复购买」（没有月费开关、没有条款那一行）。
        #expect(kinds(m) == ["cancel", "codes"])
        #expect(m.rows.first == .cancel(small: "不想续了就取消，Apple 不再重试"))
        #expect(m.dock == SubscriptionManageModel.Dock(caption: "Apple 账户 › 付款与配送 · 更新了自动补扣", captionBold: [],
                                                       title: "去更新付款方式", action: .appleSheet))
        let en = page(.grace, lang: "en")
        #expect(en.block.tag == "Payment failed")
        #expect(en.block.capL == "The 12.01 fee didn't go through")
        #expect(en.block.capR == "online until 12.17")
        #expect(en.warn?.text == "Apple will retry. By 17 Dec update your payment method and nothing breaks. After that the Keeper goes offline; logging works as usual.")
        #expect(en.warn?.bold == ["By 17 Dec"])
        #expect(en.dock?.title == "Update payment method")
    }

    // MARK: - 131 没扣成 · 过了宽限期

    @Test func billingRetryPageLikeMockup131() {
        let m = page(.retry)
        #expect(m.block.tag == "联网停了")
        #expect(m.block.tagStyle == .orange)
        #expect(m.block.side == "每月 · 自动续\nApple 还在重试")
        #expect(m.block.capL == "12.01 的月费没扣成")
        #expect(m.block.capR == "12.17 起掌柜不联网")
        #expect(m.warn?.small == "BILLING · 宽限期过了")
        #expect(m.warn?.text == "掌柜联网先停了，现在用手机自带的；记账照常。付款方式更新好、补扣成了，就接着联网。")
        #expect(m.receipt?.rows.first == SubscriptionManageModel.Row(id: "failed", tm: "12.01", n: "没扣成", s: "Apple 还在重试 · 宽限到 12.17",
                                                                     amount: "2.99", style: .alert))
        // 联网停了 = 没订阅那一半：不摆月费开关（F8-37）；新稿也没有条款那一行。
        #expect(kinds(m) == ["cancel", "codes"])
        #expect(m.dock == SubscriptionManageModel.Dock(caption: "开的是 Apple 的订阅管理 · 补扣成了自动接上", captionBold: [],
                                                       title: "去更新付款方式", action: .appleSheet))
        let en = page(.retry, lang: "en")
        #expect(en.block.tag == "Offline")
        #expect(en.block.capR == "Keeper offline since 12.17")
        #expect(en.warn?.small == "BILLING · GRACE PERIOD OVER")
        #expect(en.dock?.caption == "Opens Apple's subscription page")
    }

    // MARK: - 132 到期了

    @Test func expiredPageLikeMockup132() {
        let m = page(.expired, at: MockupFixture.date(2026, 12, 3, 9, 41))
        #expect(m.block.tag == "已到期")
        #expect(m.block.tagStyle == .paper)
        #expect(m.block.side == "每月\n现在没订")
        #expect(m.block.capL == "12.01 到期了")
        #expect(m.block.capR == "掌柜用手机自带的")
        #expect(m.receipt?.rows.first == SubscriptionManageModel.Row(id: "end", tm: "12.01", n: "到期 · 没再扣款", s: nil, amount: "—", style: .soft))
        #expect(m.receipt?.rows.count == 5)
        #expect(m.keeperLine == "我现在不联网，用的是手机自带的，能办的少一些；记账、收摊、账本照常。想接着联网，点「续上」。")
        #expect(m.keeperBold == ["记账、收摊、账本照常"])
        #expect(kinds(m) == ["codes", "legal"])
        #expect(m.dock == SubscriptionManageModel.Dock(caption: "今天扣 £2.99 · 首月免费只有一次，用过了", captionBold: ["£2.99"],
                                                       title: "续上 · £2.99 / 月", action: .paywall))
        let en = page(.expired, lang: "en", at: MockupFixture.date(2026, 12, 3, 9, 41))
        #expect(en.block.tag == "Ended")
        #expect(en.block.capL == "Ended 12.01")
        #expect(en.block.capR == "Keeper on-device")
        #expect(en.dock?.caption == "Today: £2.99 · free month already used")
        #expect(en.dock?.title == "Resubscribe · £2.99 / month")
    }

    // MARK: - 133 退款了

    @Test func revokedPageLikeMockup133() {
        let m = page(.revoked)
        #expect(m.block.tag == "已退款")
        #expect(m.block.side == "每月\n现在没订")
        #expect(m.block.capL == "11.01 那笔退回去了")
        #expect(m.block.capR == "掌柜用手机自带的")
        // 多一行绿色的退款（11.05 = 退的那天），退的那一笔划掉；一共付了多少跟着减。
        #expect(m.receipt?.rows.first == SubscriptionManageModel.Row(id: "refund", tm: "11.05", n: "退款",
                                                                     s: "Apple 退了 11.01 那笔 · 订阅铺那张月费小票也撤了",
                                                                     amount: "2.99", style: .refund))
        #expect(m.receipt?.rows[1] == SubscriptionManageModel.Row(id: "charge-2000000000000004", tm: "11.01", n: "月付 · 已退", s: nil,
                                                                  amount: "2.99", style: .refunded))
        #expect(m.receipt?.totalValue == "£5.98")
        #expect(m.keeperLine == nil, "新稿 133 没有掌柜那一句")
        #expect(kinds(m) == ["codes", "legal"])
        #expect(m.dock?.action == .paywall)
        // 月费开关关着（那张月费小票没打过）：不说「也撤了」。
        #expect(page(.revoked, feeOn: false).receipt?.rows.first?.s == "Apple 退了 11.01 那笔")
        let en = page(.revoked, lang: "en")
        #expect(en.block.capL == "The 11.01 fee was refunded")
        #expect(en.receipt?.rows.first?.s == "Apple refunded 11.01 · fee receipt in Subs removed")
        #expect(en.receipt?.rows[1].n == "Monthly · refunded")
    }

    // MARK: - 134 没订过

    @Test func neverSubscribedPageLikeMockup134() {
        let m = page(.never)
        #expect(m.block.tag == "没订")
        #expect(m.block.tagStyle == .paper)
        #expect(m.block.big == "£2.99")
        #expect(m.block.side == "每月 · 自动续\n首月免费")
        #expect(m.block.capL == "没订 · 掌柜用手机自带的")
        #expect(m.block.capR == "订了掌柜才联网")
        // 还没订，小票上不写具体的日子：第 1 天 / 到期前 / 满 1 月。
        let rc = m.receipt
        #expect(rc?.head == "HOW · 首月怎么算")
        #expect(rc?.headR == "还没订")
        #expect(rc?.rows.map(\.tm) == ["第 1 天", "到期前", "满 1 月"])
        #expect(rc?.rows.map(\.n) == ["掌柜开始联网", "提醒你一次", "第一次扣款"])
        #expect(rc?.rows.map(\.s) == ["首月免费", "还剩 3 天的时候 · 通知 + 街上一张纸条", "之后每月同一天 · 自动续"])
        #expect(rc?.rows.map(\.amount) == ["0.00", "—", "2.99"])
        #expect(rc?.rows.map(\.style) == [.normal, .soft, .normal])
        #expect(rc?.totalLabel == "今天要付")
        #expect(rc?.totalValue == "£0.00")
        // 没有月费开关，也没有「取消订阅」那一行。
        #expect(kinds(m) == ["codes", "legal"])
        // R7B（2026-11-17，设计 §3.27「134 也加了」）：这一页的「开始订阅」直接开 Apple 的弹层、不经过订阅页，所以订阅页那一段也在这儿（同一处字）。
        #expect(m.fact == PaywallPageModel.Caption(text: "联网时，你说的话和查到的账会发给掌柜 AI；发之前先问你，同意了才发。联网每天、每月有用量上限，到了会告诉你。",
                                                   bold: ["掌柜 AI", "发之前先问你，同意了才发", "每天、每月有用量上限"]))
        // 主钮直接开苹果的确认订阅弹层（新稿 §3.19）。
        #expect(m.dock == SubscriptionManageModel.Dock(caption: "首月免费 · 今天 £0.00 · 不订也行，记账照常", captionBold: ["£0.00"],
                                                       title: "开始订阅 · £2.99 / 月", action: .purchase))
        let en = page(.never, lang: "en")
        #expect(en.block.tag == "Not subscribed")
        #expect(en.block.capL == "Keeper on-device")
        #expect(en.block.capR == "subscribe to go online")
        #expect(en.receipt?.rows.map(\.tm) == ["Day 1", "Before", "Mo. 1"])
        #expect(en.dock?.caption == "1st month free · today £0.00 · optional")
        #expect(en.dock?.title == "Subscribe · £2.99 / month")
        #expect(en.fact?.text == "What you say and what the Keeper looks up go to Keeper AI; it asks first and sends only if you agree. Daily and monthly usage limits apply; it tells you when you hit one.")
        // 价钱没取到：不写数（F8-33），钮照样能按（去苹果那儿取）。
        let offline = page(.offline)
        #expect(offline.block.big == "—")
        #expect(offline.block.bigPlaceholder)
        #expect(offline.receipt == nil)
        #expect(offline.fact != nil, "价钱没取到也有那一段（没有小票时摆在黑块和纸条后面）")
        #expect(offline.dock?.title == "开始订阅")
        #expect(offline.dock?.action == .purchase)
    }

    // MARK: - 125 优惠码用着

    @Test func promoPageLikeMockup125() {
        let m = page(.promo)
        #expect(m.block.tag == "优惠中")
        #expect(m.block.big == "£1.49")
        #expect(m.block.side == "每月 · 接下来 3 次\n之后 £2.99 / 月")
        #expect(m.block.capL == "下次扣款 12.01 · £1.49")
        #expect(m.block.capR == "03.01 回到 £2.99")
        let rows = m.receipt?.rows ?? []
        #expect(rows.count == 6)
        #expect(rows[0] == SubscriptionManageModel.Row(id: "offer-end", tm: "03.01", n: "回到原价", s: "02.26 提醒你一次 · 自动续", amount: "2.99", style: .soft))
        #expect(rows[1] == SubscriptionManageModel.Row(id: "offer-next", tm: "12.01", n: "优惠价 × 3", s: "12.01 · 01.01 · 02.01 各扣一次 · STREET50",
                                                       amount: "1.49", style: .soft))
        #expect(m.receipt?.totalValue == "£8.97")
        #expect(m.rows.first == .cancel(small: "取消了优惠也跟着停；掌柜还能联网到 12.01"))
        #expect(m.rows[1] == .ledgerFee(small: "开着 · 每月 1 号自动打一张 · 扣多少记多少"))
        #expect(m.note == "优惠码是在 Apple 的弹层里兑的，价钱以 Apple 的收据为准。优惠到期前 3 天提醒你一次，之后回到每月 £2.99。")
        let en = page(.promo, lang: "en")
        #expect(en.block.tag == "Offer on")
        #expect(en.block.side == "a month · next 3 charges\nthen £2.99 / month")
        #expect(en.block.capR == "03.01 back to £2.99")
        #expect(en.receipt?.rows[0].n == "Back to full price")
        #expect(en.receipt?.rows[0].s == "one reminder 02.26 · auto-renews")
        #expect(en.receipt?.rows[1].n == "Offer price × 3")
        #expect(en.receipt?.rows[1].s == "12.01 · 01.01 · 02.01 · STREET50")
        #expect(en.rows.first == .cancel(small: "Cancelling ends the offer too; online until 12.01"))
        #expect(en.rows[1] == .ledgerFee(small: "On · monthly on the 1st · as charged"))
    }

    /// 码名、期数、哪天回到原价苹果给不出时：只印给得出的（下次扣多少），不编（F8-40）。
    @Test func promoPagePrintsOnlyWhatAppleGives() {
        var s = SubscriptionFixture.promo.snapshot
        s.offer?.label = nil
        s.offer?.periodsTotal = nil
        s.offer?.periodsLeft = nil
        s.offer?.endsAt = nil
        let m = SubscriptionManageModel.make(snapshot: s, now: now, lang: "zh-Hans")
        #expect(m.block.tag == "优惠中")
        #expect(m.block.big == "£1.49")
        #expect(m.block.side == "每月 · 自动续\n之后 £2.99 / 月")
        #expect(m.block.capL == "下次扣款 12.01 · £1.49")
        #expect(m.block.capR == nil)
        let rows = m.receipt?.rows ?? []
        #expect(rows.count == 5)
        #expect(rows[0] == SubscriptionManageModel.Row(id: "offer-next", tm: "12.01", n: "优惠价", s: nil, amount: "1.49", style: .soft))
        #expect(m.note == "优惠码是在 Apple 的弹层里兑的，价钱以 Apple 的收据为准。")
        #expect(!allText(m).contains("STREET50"))
    }

    @Test func newPromoSubscriberShowsWhatIsLeft() {
        let m = page(.promoNew, at: MockupFixture.date(2026, 11, 1, 9, 41))
        #expect(m.block.tag == "优惠中")
        #expect(m.block.side == "每月 · 接下来 2 次\n之后 £2.99 / 月")
        #expect(m.block.capR == "02.01 回到 £2.99")
        #expect(m.receipt?.rows.map(\.n) == ["回到原价", "优惠价 × 2", "优惠价 · 已扣"])
        #expect(m.receipt?.rows[1].s == "12.01 · 01.01 各扣一次 · STREET50")
        #expect(m.receipt?.totalValue == "£1.49")
    }

    // MARK: - 月费开关、家人共享

    /// F8-37：订阅了默认开、能关；没订阅不显示。已取消的不会再扣钱，照稿图 106 不摆；没扣成的两档新稿没画这一行。
    @Test func ledgerFeeRowVisibilityAndDefault() {
        let shown: Set<SubscriptionFixture> = [.trial, .active, .promo, .promoNew]
        for fixture in SubscriptionFixture.allCases {
            #expect(kinds(page(fixture)).contains("fee") == shown.contains(fixture), "\(fixture.rawValue)")
        }
        let prefs = SubscriptionPrefs(defaults: nil)
        #expect(prefs.ledgerFeeOn)
        prefs.setLedgerFee(false)
        #expect(!prefs.ledgerFeeOn)
    }

    /// 家人共享得来的订阅：不是这个人自己的订阅、钱也不是他付的 ⇒ 不显示「取消订阅」和月费开关，别的照常。
    @Test func familySharedHidesCancelAndFee() {
        var s = SubscriptionFixture.active.snapshot
        s.isFamilyShared = true
        let m = SubscriptionManageModel.make(snapshot: s, now: now, lang: "zh-Hans")
        #expect(kinds(m) == ["codes", "legal"])
        #expect(m.block.tag == "订阅中")
        #expect(m.receipt?.rows.count == 5)
    }

    // MARK: - 旧前提的字一个不剩

    /// F8-32：订阅只管掌柜联网。稿图上按「整个 App 收费、到期只读」写的那些字不许出现在任何一档。
    @Test func noOldPremiseCopyInAnyState() {
        let banned = ["歇业", "全部功能", "不能记新的", "账本还能看", "账本能看", "shut", "everything included", "can't add receipts", "ledger still opens"]
        for fixture in SubscriptionFixture.allCases {
            for lang in ["zh-Hans", "en"] {
                let text = allText(page(fixture, lang: lang))
                for word in banned {
                    #expect(!text.contains(word), "\(fixture.rawValue) \(lang) 里还有「\(word)」")
                }
                // 英文一律直引号。
                if lang == "en" { #expect(!text.contains("’") && !text.contains("“"), "\(fixture.rawValue)") }
            }
        }
    }

    @Test func noticesForActionsThatDidNotWork() {
        #expect(SubscriptionManageNotice.notFound.small(lang: "zh-Hans") == "NOT FOUND · 这个 Apple 账户下没有订阅")
        #expect(SubscriptionManageNotice.offline.small(lang: "zh-Hans") == "OFFLINE · 连不上 App Store")
        // 134「开始订阅」直接开苹果的确认订阅弹层：没订成 / 等批准各一张（小字同订阅页那两张）。
        #expect(SubscriptionManageNotice.notDone.small(lang: "zh-Hans") == "NOT DONE · 没订成 · 这次没扣钱")
        #expect(SubscriptionManageNotice.notDone.text(lang: "zh-Hans") == "掌柜先用手机自带的。想联网，再点一次「开始订阅」。")
        #expect(SubscriptionManageNotice.waiting.small(lang: "zh-Hans") == "WAITING · 等批准 · 还没扣钱")
        for notice in [SubscriptionManageNotice.notFound, .offline, .notDone, .waiting] {
            #expect(!notice.text(lang: "en").isEmpty)
            #expect(!notice.text(lang: "en").contains("’"))
        }
    }
}
