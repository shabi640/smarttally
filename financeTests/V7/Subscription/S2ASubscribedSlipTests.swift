//
//  S2ASubscribedSlipTests.swift
//  financeTests · v7 第三轮 · 单元 S2a —— 订上了打的那张订阅小票（稿图 101 / 123 / 135）：照实印、给不出的不印
//  S4（2026-11-12）：字照新稿 383eaeea（101「掌柜能联网了」、135「续上了 / 掌柜接着联网」、月费开关开着时小字前面「开着 · 」）。
//
//  纯数据：喂 S0 的现成快照（101 = `trial`，123 = `promo-new`）和假实现「订上了」之后的快照，逐行比（中英）。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
@MainActor
struct S2ASubscribedSlipTests {

    nonisolated static var nov1: Date { MockupFixture.date(2026, 11, 1, 9, 41) }
    nonisolated static var dec3: Date { MockupFixture.date(2026, 12, 3, 9, 41) }

    private func slip(_ snapshot: SubscriptionSnapshot, place: SubscribedPlace = .street, now: Date = nov1,
                      lang: String = "zh-Hans", feeOn: Bool = true) -> SubscribedSlipModel {
        SubscribedSlipModel.make(snapshot: snapshot, place: place, now: now, lang: lang, feeOn: feeOn)
    }

    private func pairs(_ m: SubscribedSlipModel) -> [[String]] { m.lines.map { [$0.k, $0.v] } }

    // MARK: 101 首月免费

    @Test func trialSlipInChinese() {
        let m = slip(SubscriptionFixture.trial.snapshot)
        #expect(m.leadTop == "OPEN · 订上了")
        #expect(m.leadBold == "掌柜能联网了")
        #expect(m.head == "SUBSCRIPTION · 订阅小票")
        #expect(m.headR == "No.S-0001")
        #expect(pairs(m) == [
            ["Smart Tally 月付", "掌柜联网"],
            ["今天 11.01", "开始 · 首月免费"],
            ["提醒", "11.28 · 还剩 3 天的时候"],
            ["第一次扣款", "12.01 · £2.99"],
            ["之后", "每月 1 号 · 自动续"],
            ["取消", "账本设置 › 订阅 · 随时"],
        ])
        #expect(m.totalLabel == "今天付了")
        #expect(m.totalValue == "£0.00")
        #expect(m.metaL == "Apple 会发一封收据邮件")
        #expect(m.metaR == "最晚 11.30 取消就不扣")
        #expect(m.fee == .init(label: "把月费记进订阅铺", small: "开着 · 12.01 起每月 1 号打一张 £2.99"))
        #expect(m.manage == "看订阅")
        #expect(m.done == "进街区")
        #expect(m.doneIcon == "store")
    }

    @Test func trialSlipInEnglish() {
        let m = slip(SubscriptionFixture.trial.snapshot, lang: "en")
        #expect(m.leadTop == "OPEN · YOU'RE IN")
        #expect(m.leadBold == "Keeper can go online")
        #expect(m.head == "SUBSCRIPTION RECEIPT")
        #expect(pairs(m) == [
            ["Smart Tally Monthly", "Keeper online"],
            ["Today 11.01", "Start · first month free"],
            ["Reminder", "11.28 · 3 days before"],
            ["First charge", "12.01 · £2.99"],
            ["Then", "1st of each month · auto-renews"],
            ["Cancel", "Settings › Subscription · any time"],
        ])
        #expect(m.totalLabel == "PAID TODAY")
        #expect(m.metaL == "Apple emails a receipt")
        #expect(m.metaR == "Cancel by 11.30: no charge")
        #expect(m.fee?.label == "Log the fee in the Subs shop")
        #expect(m.fee?.small == "On · from 12.01: £2.99 on the 1st")
        #expect(m.manage == "Manage")
        #expect(m.done == "Enter the street")
    }

    // MARK: 123 用了优惠码

    @Test func promoSlipInChinese() {
        let m = slip(SubscriptionFixture.promoNew.snapshot)
        #expect(m.leadBold == "优惠码用上了")
        #expect(pairs(m) == [
            ["Smart Tally 月付", "掌柜联网"],
            ["优惠码", "STREET50 · 3 个月每月 £1.49"],
            ["今天 11.01", "扣第一笔 · £1.49"],
            ["12.01 · 01.01", "各扣 £1.49"],
            ["02.01 起", "回到每月 £2.99 · 自动续"],
            ["提醒", "01.29 · 回到原价前 3 天"],
            ["取消", "账本设置 › 订阅 · 随时"],
        ])
        #expect(m.totalValue == "£1.49")
        #expect(m.metaR == "用了码，这次不叠首月免费")
        #expect(m.fee?.small == "开着 · 今天起每月 1 号自动打一张 · 扣多少记多少")
    }

    @Test func promoSlipInEnglish() {
        let m = slip(SubscriptionFixture.promoNew.snapshot, lang: "en")
        #expect(m.leadBold == "Code applied")
        #expect(pairs(m) == [
            ["Smart Tally Monthly", "Keeper online"],
            ["Promo code", "STREET50 · 3 months at £1.49 each"],
            ["Today 11.01", "first charge · £1.49"],
            ["12.01 · 01.01", "£1.49 each"],
            ["From 02.01", "back to £2.99 a month"],
            ["Reminder", "01.29 · 3 days before full price"],
            ["Cancel", "Settings › Subscription · any time"],
        ])
        #expect(m.metaR == "With a code: no free month")
        #expect(m.fee?.small == "On · monthly on the 1st · whatever is charged")
    }

    /// StoreKit 给不出码名、期数、哪天回到原价（契约 §4.5）：那几行就没有，只印这一期扣了多少、下次哪天扣多少。
    @Test func promoSlipPrintsOnlyWhatAppleGives() {
        var s = SubscriptionFixture.promoNew.snapshot
        s.offer?.label = nil
        s.offer?.periodsTotal = nil
        s.offer?.periodsLeft = nil
        s.offer?.endsAt = nil
        let m = slip(s)
        #expect(pairs(m) == [
            ["Smart Tally 月付", "掌柜联网"],
            ["今天 11.01", "扣第一笔 · £1.49"],
            ["12.01", "扣 £1.49"],
            ["取消", "账本设置 › 订阅 · 随时"],
        ])
        #expect(m.leadBold == "优惠码用上了")
        #expect(m.totalValue == "£1.49")
        let text = pairs(m).flatMap { $0 }.joined(separator: "\n")
        #expect(text.contains("STREET50") == false)
        #expect(text.contains("3 个月") == false)
        #expect(text.contains("回到") == false)

        // 码名给得出、期数给不出：只印码名。
        var named = s
        named.offer?.label = "STREET50"
        #expect(pairs(slip(named))[1] == ["优惠码", "STREET50"])
    }

    @Test func amountNotGivenPrintsNoTotal() {
        var s = SubscriptionFixture.trial.snapshot
        s.period?.paid = nil
        #expect(slip(s).totalValue == nil)
        var next = SubscriptionFixture.trial.snapshot
        next.nextCharge?.price = nil
        #expect(pairs(slip(next))[3] == ["第一次扣款", "12.01"], "下一次扣多少没给：只印哪天")
        #expect(slip(next).fee?.small == "开着 · 12.01 起每月 1 号打一张")
    }

    // MARK: 135 首月免费用过的人续上

    @Test func returningSubscriberSlip() {
        let s = SubscriptionFixtures.subscribed(from: SubscriptionFixture.expired.snapshot, now: Self.dec3)
        let m = slip(s, place: .keeper, now: Self.dec3)
        #expect(m.leadTop == "OPEN · 续上了")
        #expect(m.leadBold == "掌柜接着联网")
        #expect(m.headR == "No.S-0005", "之前有四笔（含首月 £0 那一笔），这是第五笔")
        #expect(pairs(m) == [
            ["Smart Tally 月付", "掌柜联网"],
            ["今天 12.03", "扣第一笔 · £2.99"],
            ["之后", "每月 3 号 · 自动续"],
            ["首月免费", "只有一次 · 用过了"],
            ["取消", "账本设置 › 订阅 · 随时"],
        ])
        #expect(m.totalValue == "£2.99")
        #expect(m.metaR == "最晚 01.02 取消就不扣下一笔")
        #expect(m.fee?.small == "开着 · 每月 3 号打一张 £2.99 · 能关")
        #expect(m.done == "回掌柜")
        #expect(m.doneIcon == nil)

        let en = slip(s, place: .keeper, now: Self.dec3, lang: "en")
        #expect(en.leadTop == "OPEN · RESUBSCRIBED")
        #expect(en.leadBold == "Keeper back online")
        #expect(pairs(en)[3] == ["First month free", "once only · already used"])
        #expect(en.metaR == "Cancel by 01.02: no charge")
        #expect(en.fee?.small == "On · £2.99 on the 3rd, monthly")
        #expect(en.done == "Back to Keeper")
    }

    /// 月费开关关着：小字不带「开着 · 」（旧稿开关画成关时的那句）。
    @Test func feeSmallFollowsTheSwitch() {
        #expect(slip(SubscriptionFixture.trial.snapshot, feeOn: false).fee?.small == "12.01 起每月 1 号打一张 £2.99")
        #expect(slip(SubscriptionFixture.trial.snapshot, lang: "en", feeOn: false).fee?.small == "From 12.01: £2.99 on the 1st, monthly")
    }

    // MARK: 右钮的字、月费那一行的显隐

    @Test func doneButtonNamesThePlace() {
        let s = SubscriptionFixture.trial.snapshot
        #expect(slip(s, place: .street).done == "进街区")
        #expect(slip(s, place: .keeper).done == "回掌柜")
        #expect(slip(s, place: .settings).done == "回设置")
        #expect(slip(s, place: .elsewhere).done == "好")
        #expect(slip(s, place: .keeper, lang: "en").done == "Back to Keeper")
        #expect(slip(s, place: .settings, lang: "en").done == "Back to Settings")
        #expect(slip(s, place: .elsewhere, lang: "en").done == "OK")
    }

    @Test func feeRowOnlyForYourOwnLiveSubscription() {
        #expect(slip(SubscriptionFixture.trial.snapshot).fee != nil)
        var shared = SubscriptionFixture.active.snapshot
        shared.isFamilyShared = true
        #expect(slip(shared).fee == nil, "家人共享来的：钱不是这个人付的")
        #expect(slip(SubscriptionFixture.expired.snapshot).fee == nil, "没订阅不显示（F8-37）")
        #expect(slip(SubscriptionFixture.never.snapshot).fee == nil)
    }

    /// 开关的值在契约的偏好里：默认开（F8-37），关了记得住。
    @Test func feeSwitchDefaultsOnAndCanBeTurnedOff() {
        let center = SubscriptionCenter(service: ScriptedSubscriptionService(.trial))
        #expect(center.prefs.ledgerFeeOn)
        center.prefs.setLedgerFee(false)
        #expect(center.prefs.ledgerFeeOn == false)
    }
}
