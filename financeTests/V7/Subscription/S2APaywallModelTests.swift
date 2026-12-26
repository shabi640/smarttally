//
//  S2APaywallModelTests.swift
//  financeTests · v7 第三轮 · 单元 S2a —— 订阅页（99 / 102 / 111）的页模型：各状态、各纸条下的字（中英）与钮
//
//  纯数据：喂 S0 的现成快照（`SubscriptionFixture`，日子与数照稿图）+ 稿图的「现在」，逐字比。
//  S4（2026-11-12）：字照新稿 383eaeea（已按 F8-32 改成讲「掌柜联网」的）；英文照 i18n-en-7。
//  另钉：「先不订」的三种来路、同意卡那一行价钱的显隐（F8-43）、53 底下那一行价钱、价钱没取到时一个钱数都不写（F8-33）。
//  2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名。 订阅页那一段的收方改写「掌柜 AI」。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
@MainActor
struct S2APaywallModelTests {

    /// 稿图 99 / 101 的「现在」：2026-11-01（周日）09:41；111 的：2026-12-03（周四）09:41。
    nonisolated static var nov1: Date { MockupFixture.date(2026, 11, 1, 9, 41) }
    nonisolated static var dec3: Date { MockupFixture.date(2026, 12, 3, 9, 41) }

    /// R7B 那一段（UI-SPEC §3.27 第 7、9 件 / screens.html `PW_FACT`；整句与加粗的完整钉法在 `R7BPaywallFactTests`）。
    static let factZh = "联网时，你说的话和查到的账会发给掌柜 AI；发之前先问你，同意了才发。联网每天、每月有用量上限，到了会告诉你。"
    static let factBoldZh = ["掌柜 AI", "发之前先问你，同意了才发", "每天、每月有用量上限"]
    static let factEn = "What you say and what the Keeper looks up go to Keeper AI; it asks first and sends only if you agree. Daily and monthly usage limits apply; it tells you when you hit one."
    static let factBoldEn = ["Keeper AI", "it asks first and sends only if you agree", "Daily and monthly usage limits"]

    private func model(_ fixture: SubscriptionFixture, source: PaywallSource = .onboarding, notice: PaywallNotice? = nil,
                       back: String = "街区", now: Date = nov1, lang: String = "zh-Hans") -> PaywallPageModel {
        PaywallPageModel.make(snapshot: fixture.snapshot, source: source, notice: notice, backLabel: back, now: now, lang: lang)
    }

    /// 页上所有会印出来的字拼成一串（查「有没有哪里写了钱数」用）。
    private func allText(_ m: PaywallPageModel) -> String {
        var parts = [m.title, m.restore, m.block.kicker, m.block.big, m.block.side, m.block.capL ?? "", m.block.capR ?? "",
                     m.block.tag?.text ?? "", m.includedKicker, m.note, m.haveCode, m.terms, m.privacy, m.exit,
                     m.caption?.text ?? "", m.notice?.small ?? "", m.notice?.text ?? "", m.cta.title, m.fact.text]
        parts += m.chips
        if let how = m.how {
            parts += [how.head, how.headR, how.totalLabel, how.totalValue, how.metaL ?? "", how.metaR ?? ""]
            parts += how.rows.flatMap { [$0.tm, $0.name, $0.sub, $0.amount] }
            parts += how.lines.flatMap { [$0.k, $0.v] }
        }
        return parts.joined(separator: "\n")
    }

    // MARK: 99 新来的人

    @Test func freshPaywallInChinese() {
        let m = model(.never)
        #expect(m.kind == .fresh)
        #expect(m.lead == .tag("订阅"))
        #expect(m.title == "让掌柜联网，先用一个月")
        #expect(m.restore == "恢复购买")
        #expect(m.block == PaywallPageModel.Block(kicker: "SMART TALLY 月付 · 掌柜联网",
                                                  tag: .init(text: "首月免费", lime: true), big: "£2.99", bigPlaceholder: false,
                                                  side: "每月 · 自动续\n随时能取消", capL: "今天不扣钱", capR: "12.01 第一次扣 £2.99"))
        let how = m.how
        #expect(how?.head == "HOW · 首月怎么算")
        #expect(how?.headR == "今天 11.01")
        #expect(how?.rows == [
            .init(tm: "今天", name: "掌柜开始联网", sub: "11.01 周日 · 首月免费", amount: "0.00"),   // 新稿：同 103 那一句
            .init(tm: "11.28", name: "提醒你一次", sub: "还剩 3 天的时候 · 通知 + 街上一张纸条", amount: "—", soft: true),
            .init(tm: "12.01", name: "第一次扣款", sub: "之后每月 1 号 · 自动续", amount: "2.99"),
        ])
        #expect(how?.lines.isEmpty == true)
        #expect(how?.totalLabel == "今天要付")
        #expect(how?.totalValue == "£0.00")
        #expect(how?.metaL == "最晚提前一天取消，就不扣")
        #expect(how?.metaR == "取消了也能联网到当期结束")
        #expect(m.includedKicker == "ONLINE · 联网掌柜能办的")              // RULINGS F9-55、新稿
        #expect(m.chips == ["记 AA、借还", "翻账本答问", "月结单、趋势", "批量改账", "带你去办事", "答为什么"])   // F9-68
        // R7B（2026-11-17，设计 §3.27 第 7、9 件）：小标签那一排下面多一段，三处加粗，不写数。
        #expect(m.fact == .init(text: Self.factZh, bold: Self.factBoldZh))
        #expect(m.note == "订阅会自动续：每月 £2.99，直到你取消。在 iPhone「设置 › Apple 账户 › 订阅」里随时能取消。"
                + "不订也行：记账、收摊、账本照常，掌柜用手机自带的。")
        #expect([m.haveCode, m.terms, m.privacy] == ["有优惠码？", "使用条款", "隐私政策"])
        #expect(m.exit == "先不订，进街区")
        #expect(m.caption == .init(text: "首月免费 · 今天 £0.00 · 12 月 1 日起 £2.99 / 月", bold: ["£0.00", "£2.99 / 月"]))
        #expect(m.notice == nil)
        #expect(m.cta == .init(title: "开始订阅 · £2.99 / 月", dim: false, action: .purchase))
    }

    @Test func freshPaywallInEnglish() {
        let m = model(.never, lang: "en")
        #expect(m.lead == .tag("SUBSCRIPTION"))
        #expect(m.title == "Try the Keeper online")
        #expect(m.restore == "Restore")
        #expect(m.block.kicker == "SMART TALLY MONTHLY")
        #expect(m.block.tag == .init(text: "First month free", lime: true))
        #expect(m.block.side == "a month · auto-renews\ncancel any time")
        #expect(m.block.capL == "Nothing to pay today")
        #expect(m.block.capR == "First charge 12.01 · £2.99")
        #expect(m.how?.head == "HOW THE FREE MONTH WORKS")
        #expect(m.how?.headR == "TODAY 11.01")
        #expect(m.how?.rows == [
            .init(tm: "today", name: "Keeper goes online", sub: "Sun 11.01 · first month free", amount: "0.00"),
            .init(tm: "11.28", name: "One reminder", sub: "3 days before · alert + street note", amount: "—", soft: true),
            .init(tm: "12.01", name: "First charge", sub: "then the 1st monthly · auto-renews", amount: "2.99"),
        ])
        #expect(m.how?.totalLabel == "DUE TODAY")
        #expect(m.how?.metaL == "Cancel a day ahead: £0.00")
        #expect(m.how?.metaR == "Stays online to period end")
        #expect(m.includedKicker == "ONLINE · WHAT THE KEEPER CAN DO")      // RULINGS F9-55、i18n-en-7
        #expect(m.chips == ["Splits & IOUs", "Ledger answers", "Statements, trends", "Bulk edits", "Guided tasks", "Explains why"])
        #expect(m.fact == .init(text: Self.factEn, bold: Self.factBoldEn))
        #expect(m.note == "Renews at £2.99 a month until you cancel (Settings › Apple Account › Subscriptions). "
                + "Optional: logging and the ledger work without it; the Keeper stays on-device.")
        #expect([m.haveCode, m.terms, m.privacy] == ["Have a code?", "Terms of use", "Privacy policy"])
        #expect(m.exit == "Not now")
        #expect(m.caption == .init(text: "1st month free · today £0.00 · from 1 Dec £2.99 / month", bold: ["£0.00", "£2.99 / month"]))
        #expect(m.cta.title == "Subscribe · £2.99 / month")
    }

    // MARK: 111 回来的人

    @Test func returningPaywallInChinese() {
        let m = model(.expired, source: .link, now: Self.dec3)
        #expect(m.kind == .returning)
        #expect(m.lead == .back("街区"))
        #expect(m.title == "续上，掌柜接着联网")
        #expect(m.block.tag == .init(text: "今天扣款", lime: false))
        #expect(m.block.capL == "今天扣 £2.99")
        #expect(m.block.capR == "之后每月 3 号")
        #expect(m.how?.head == "HOW · 续上之后")
        #expect(m.how?.headR == "今天 12.03")
        #expect(m.how?.rows == [
            .init(tm: "今天", name: "扣第一笔 · 掌柜马上联网", sub: "12.03 周四 · 首月免费只有一次，用过了", amount: "2.99"),
            .init(tm: "01.03", name: "之后每月 3 号", sub: "自动续 · 最晚提前一天取消就不扣", amount: "2.99"),
        ])
        // R7B（2026-11-17，设计 §3.27）：去掉了中间那一行「记账、收摊、账本 | 照常，不看订阅」，只剩两行。
        #expect(m.how?.lines == [
            .init(k: "掌柜", v: "续上之前不联网"),
            .init(k: "取消", v: "设置 › 订阅 · 随时"),
        ])
        #expect(m.fact == .init(text: Self.factZh, bold: Self.factBoldZh), "111 也有那一段（同一页）")
        #expect(m.how?.totalValue == "£2.99")
        #expect(m.how?.metaL == nil)
        #expect(m.exit == "先不订", "新稿 111：左上「‹」之外，钮那一栏左边照样有「先不订」")
        #expect(m.caption == .init(text: "今天扣 £2.99 · 之后每月 3 号 · 随时能取消", bold: ["£2.99"]))
        #expect(m.cta == .init(title: "续上 · £2.99 / 月", dim: false, action: .purchase))
    }

    @Test func returningPaywallInEnglish() {
        let m = model(.expired, source: .link, back: "Settings", now: Self.dec3, lang: "en")
        #expect(m.lead == .back("Settings"))
        #expect(m.title == "Back online")
        #expect(m.block.tag?.text == "Charged today")
        #expect(m.block.capL == "£2.99 today")
        #expect(m.block.capR == "Then the 3rd, monthly")
        #expect(m.how?.head == "WHEN YOU COME BACK")
        #expect(m.how?.rows == [
            .init(tm: "today", name: "First charge · online at once", sub: "Thu 12.03 · free month already used", amount: "2.99"),
            .init(tm: "01.03", name: "Then the 3rd, monthly", sub: "Auto-renews · cancel a day ahead", amount: "2.99"),
        ])
        #expect(m.how?.lines == [
            .init(k: "Keeper", v: "offline until you resubscribe"),
            .init(k: "Cancel", v: "Settings › Subscription"),
        ])
        #expect(m.fact == .init(text: Self.factEn, bold: Self.factBoldEn))
        #expect(m.caption?.text == "Today: £2.99 · then the 3rd monthly · cancel any time")
        #expect(m.cta.title == "Resubscribe · £2.99 / month")
    }

    /// 回来的人按的那颗「‹」后面写来的那一页；退款、过了宽限期的人也是「回来的人」。
    @Test func everyLapsedStateIsTheReturningPaywall() {
        for fixture in [SubscriptionFixture.expired, .retry, .revoked] {
            let m = model(fixture, source: .link, back: "掌柜", now: Self.dec3)
            #expect(m.kind == .returning)
            #expect(m.lead == .back("掌柜"))
            #expect(m.cta.title == "续上 · £2.99 / 月")
        }
    }

    // MARK: 还不知道 / 价钱没取到

    @Test func unknownEligibilityPromisesNothing() {
        var s = SubscriptionFixture.never.snapshot
        s.introEligible = nil
        let m = PaywallPageModel.make(snapshot: s, source: .onboarding, backLabel: "街区", now: Self.nov1, lang: "zh-Hans")
        #expect(m.kind == .plain)
        #expect(m.title == "订阅 · 让掌柜联网")
        #expect(m.block.tag == nil)
        #expect(m.block.capL == nil)
        #expect(m.block.capR == nil)
        #expect(m.how == nil)
        #expect(m.caption?.text == "£2.99 / 月 · 今天要付多少，Apple 的确认弹层上写着")
        #expect(m.cta == .init(title: "开始订阅 · £2.99 / 月", dim: false, action: .purchase))
        #expect(m.exit == "先不订，进街区")
        #expect(allText(m).contains("首月免费") == false, "不知道能不能用首月免费就别许诺")
    }

    @Test func priceNotLoadedWritesNoNumber() {
        for lang in ["zh-Hans", "en"] {
            let m = model(.offline, lang: lang)
            #expect(m.block.big == "—")
            #expect(m.block.bigPlaceholder)
            #expect(m.how == nil)
            #expect(m.caption == nil)
            #expect(m.noticeKind == .offline(.catalog))
            #expect(m.cta.action == .refresh)
            #expect(m.cta.dim == false)
            let text = allText(m)
            #expect(text.contains("£") == false, "价钱没取到，哪儿都不写数")
            #expect(text.contains("2.99") == false)
        }
        let zh = model(.offline)
        #expect(zh.notice == .init(small: "OFFLINE · 连不上 App Store", text: "价钱要从 Apple 那儿取，取到之前不写数。", bold: []))
        #expect(zh.cta.title == "再试一次")
        #expect(zh.note.hasPrefix("订阅会自动续，直到你取消。"))
        #expect(zh.exit == "先不订，进街区", "连不上也出得去")
    }

    @Test func catalogStillLoadingShowsADimButtonAndNoNotice() {
        let m = PaywallPageModel.make(snapshot: .notLoaded, source: .onboarding, backLabel: "街区", now: Self.nov1, lang: "zh-Hans")
        #expect(m.block.big == "—")
        #expect(m.notice == nil, "还在取价钱：别急着出「连不上」")
        #expect(m.cta == .init(title: "开始订阅", dim: true, action: .none))
    }

    // MARK: 钮上面那张纸条

    @Test func failedPurchaseNotice() {
        let m = model(.never, notice: .failed(.unknown))
        #expect(m.notice == .init(small: "NOT DONE · 没订成 · 这次没扣钱",
                                  text: "掌柜先用手机自带的。想联网，再试一次；不想订，点「先不订」。", bold: []))
        #expect(m.caption == nil, "纸条顶替钮上面那一行小字")
        #expect(m.cta == .init(title: "再试一次 · £2.99 / 月", dim: false, action: .purchase))
        #expect(m.exit == "先不订，进街区")
        // 新稿 102：纸条上不带 Apple 给的那句原因（苹果也不把拒付的原因回给 App，契约 §4.6）。
        #expect(m.notice?.text.contains("Apple 说") == false)
        #expect(m.notice?.text.contains("卡过期") == false)

        let en = model(.never, notice: .failed(.unknown), lang: "en")
        #expect(en.notice == .init(small: "NOT DONE · NOTHING WAS CHARGED",
                                   text: "The Keeper stays on-device for now. Try again to go online, or tap Not now.", bold: []))
        #expect(en.cta.title == "Try again · £2.99 / month")
    }

    /// 几种没过的原因同一张纸条（新稿 §3.19「订阅页上的纸条」只有一种 NOT DONE）。
    @Test func everyFailureReasonGetsTheSameNotice() {
        let all: [SubscriptionPurchaseFailure.Reason] = [.notAllowed, .notAvailableInStorefront, .productUnavailable,
                                                         .ineligibleForOffer, .unverified, .unknown]
        for lang in ["zh-Hans", "en"] {
            let first = model(.never, notice: .failed(.unknown), lang: lang).notice
            for reason in all {
                #expect(model(.never, notice: .failed(reason), lang: lang).notice == first)
            }
        }
    }

    @Test func waitingNoticeGreysTheButton() {
        let m = model(.never, notice: .waiting)
        #expect(m.notice == .init(small: "WAITING · 等批准 · 还没扣钱", text: "批了自动订上，不用再点；今天之内没消息就再试一次。", bold: []))
        #expect(m.cta == .init(title: "等批准中", dim: true, action: .none))
        #expect(model(.never, notice: .waiting, lang: "en").cta.title == "Waiting for approval")
    }

    @Test func notFoundNoticeKeepsTheSubscribeButton() {
        let m = model(.never, notice: .notFound)
        #expect(m.notice == .init(small: "NOT FOUND · 这个 Apple 账户下没有订阅", text: "换一个 Apple 账户试试，或者直接订。", bold: []))
        #expect(m.cta == .init(title: "开始订阅 · £2.99 / 月", dim: false, action: .purchase))
    }

    @Test func offlineNoticesByStep() {
        let purchase = model(.never, notice: .offline(.purchase))
        #expect(purchase.notice?.small == "OFFLINE · 连不上 App Store")
        #expect(purchase.notice?.text == "这次没订成，也没扣钱。连上网再试一次。")
        #expect(purchase.cta == .init(title: "再试一次 · £2.99 / 月", dim: false, action: .purchase))
        #expect(purchase.block.big == "£2.99", "价钱取到了就照印")

        let restore = model(.never, notice: .offline(.restore))
        #expect(restore.notice?.text == "这次没查成。连上网再点「恢复购买」。")
        #expect(restore.cta.title == "开始订阅 · £2.99 / 月")

        let redeem = model(.never, notice: .offline(.redeem))
        #expect(redeem.notice?.text == "兑换的弹层没开成。连上网再试一次。")
        #expect(redeem.cta.title == "开始订阅 · £2.99 / 月")
    }

    // MARK: 「先不订」的三种来路

    @Test func notNowWordsFollowWhereYouCameFrom() {
        #expect(model(.never, source: .onboarding).exit == "先不订，进街区")
        #expect(model(.never, source: .consentCard).exit == "先不订")
        #expect(model(.never, source: .settingsToggle).exit == "先不订")
        #expect(model(.never, source: .link).exit == "先不订")
        #expect(model(.never, source: .onboarding, lang: "en").exit == "Not now")
        #expect(model(.never, source: .consentCard, lang: "en").exit == "Not now")
        #expect(PaywallSource(.consentCard) == .consentCard)
        #expect(PaywallSource(.settingsToggle) == .settingsToggle)
    }

    // MARK: 同意卡那一行价钱（F8-43）

    @Test func consentCardPriceLine() {
        func line(_ f: SubscriptionFixture, _ lang: String = "zh-Hans") -> String? {
            PaywallCopy.consentPriceLine(f.snapshot, lang: lang).map { "\($0.label) | \($0.value)" }
        }
        // 新稿 88：卡上第三行 kv「联网要订阅 | £2.99 / 月 · 首月免费」（英文 i18n-en-7「Online needs | £2.99 / month · 1st month free」）。
        #expect(line(.never) == "联网要订阅 | £2.99 / 月 · 首月免费")
        #expect(line(.never, "en") == "Online needs | £2.99 / month · 1st month free")
        #expect(line(.expired) == "联网要订阅 | £2.99 / 月", "首月免费用过了就不写")
        #expect(line(.retry) == "联网要订阅 | £2.99 / 月")
        #expect(line(.offline) == "联网要订阅 | —", "价钱没取到不写数")
        for entitled in [SubscriptionFixture.trial, .active, .cancelled, .grace, .promo, .promoNew] {
            #expect(line(entitled) == nil, "已经订着的不显示")
        }
    }

    // MARK: 53 底下那一行价钱

    @Test func onboardingPriceLine() {
        let fresh = PaywallCopy.onboardingPriceLine(SubscriptionFixture.never.snapshot, lang: "zh-Hans")
        #expect(fresh?.price == "£2.99")
        #expect(fresh?.text == "每月 · 只管掌柜联网 · 首月免费 · 记账不收钱")
        #expect(PaywallCopy.onboardingPriceLine(SubscriptionFixture.never.snapshot, lang: "en")?.text
                == "a month · Keeper online only · logging is free")
        #expect(PaywallCopy.onboardingPriceLine(SubscriptionFixture.expired.snapshot, lang: "zh-Hans")?.text
                == "每月 · 只管掌柜联网 · 记账不收钱")
        #expect(PaywallCopy.onboardingPriceLine(SubscriptionFixture.offline.snapshot, lang: "zh-Hans") == nil)
        #expect(PaywallCopy.onboardingPriceLine(SubscriptionFixture.active.snapshot, lang: "zh-Hans") == nil)
    }

    // MARK: 稿图屏

    @Test func mockupScreensCoverTheFamily() {
        #expect(MockupScreensSUBA.screens.map(\.id) == ["99-paywall", "101-pay-done", "102-pay-fail", "111-paywall-back", "123-promo-done",
                                                       "135-pay-done-back", "146-paywall-from-keeper"])   // 后两屏：新稿 383eaeea（S4）
        let all = MockupScreenRegistry.all().map(\.id)
        for id in MockupScreensSUBA.screens.map(\.id) { #expect(all.filter { $0 == id }.count == 1) }
    }
}
