//
//  R7BPaywallFactTests.swift
//  financeTests · v7 R7B —— 订阅页多一段（稿图 99 · 102 · 111 · 146，另加设置 › 订阅没订过的 134）
//
//  出处：UI-SPEC §3.27「第 7、9 件」那张两行的表、screens.html `PW_FACT`、i18n-en-11.js 末尾七条。
//  钉：中英整句逐字；三处加粗都在句子里、按先后；句子里没有数字（上限是多少不写）；英文没有弯引号 / 弯撇号；
//  `PaywallPageModel` 三种写法（fresh / returning / plain）× 有 / 没有纸条都带同一段；
//  `SubscriptionManageModel` 九档里只有 `.never`（没订过）有、而且能用首月免费 / 不能用 / 价钱没取到三种都有，字和订阅页逐字相同；
//  111 的小票只剩两行（去掉了中间「记账、收摊、账本 | 照常，不看订阅」）。
//  造快照照 `S2APaywallModelTests` / `S2BSubscriptionManageTests` 的写法（夹具 `SubscriptionFixture`，日子与数照稿图）。
//  2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名。 订阅页这一段的收方改写「掌柜 AI」（不点名 Anthropic / Claude），中文「发给」后面不再有空格。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct R7BPaywallFactTests {

    private static let zhSentence = "联网时，你说的话和查到的账会发给掌柜 AI；发之前先问你，同意了才发。联网每天、每月有用量上限，到了会告诉你。"
    private static let enSentence = "What you say and what the Keeper looks up go to Keeper AI; it asks first and sends only if you agree. Daily and monthly usage limits apply; it tells you when you hit one."
    private static let zhBold = ["掌柜 AI", "发之前先问你，同意了才发", "每天、每月有用量上限"]
    private static let enBold = ["Keeper AI", "it asks first and sends only if you agree", "Daily and monthly usage limits"]

    private let nov1 = MockupFixture.date(2026, 11, 1, 9, 41)
    private let dec3 = MockupFixture.date(2026, 12, 3, 9, 41)
    private let nov24 = MockupFixture.date(2026, 11, 24, 9, 41)

    private func paywall(_ snapshot: SubscriptionSnapshot, notice: PaywallNotice? = nil, source: PaywallSource = .onboarding,
                         now: Date? = nil, lang: String) -> PaywallPageModel {
        PaywallPageModel.make(snapshot: snapshot, source: source, notice: notice, backLabel: "街区", now: now ?? nov1, lang: lang)
    }

    private func manage(_ snapshot: SubscriptionSnapshot, lang: String) -> SubscriptionManageModel {
        SubscriptionManageModel.make(snapshot: snapshot, now: nov24, lang: lang)
    }

    // MARK: 字

    @Test func factIsTheSentenceVerbatimInBothLanguages() {
        let zh = PaywallCopy.fact("zh-Hans")
        #expect(zh.text == Self.zhSentence)
        #expect(zh.bold == Self.zhBold)
        let en = PaywallCopy.fact("en")
        #expect(en.text == Self.enSentence)
        #expect(en.bold == Self.enBold)
    }

    @Test func boldRunsAreInTheSentenceInOrder() throws {
        for lang in ["zh-Hans", "en"] {
            let fact = PaywallCopy.fact(lang)
            #expect(fact.bold.count == 3)
            var from = fact.text.startIndex
            for run in fact.bold {
                let hit = try #require(fact.text.range(of: run, range: from..<fact.text.endIndex),
                                       "\(lang)：加粗「\(run)」要在句子里、且在前一处加粗之后")
                from = hit.upperBound
            }
        }
    }

    /// 不写任何数（上限是多少不写）：句子里没有阿拉伯数字。
    @Test func factWritesNoNumber() {
        for lang in ["zh-Hans", "en"] {
            let text = PaywallCopy.fact(lang).text
            #expect(text.rangeOfCharacter(from: .decimalDigits) == nil, "\(lang)：句子里不许有数字")
        }
    }

    @Test func englishFactHasNoCurlyQuotesOrApostrophes() {
        let en = PaywallCopy.fact("en").text
        for curly in ["\u{2019}", "\u{2018}", "\u{201C}", "\u{201D}"] {
            #expect(en.contains(curly) == false)
        }
        #expect(en.contains("go to Keeper AI; it asks"))
    }

    // MARK: 订阅页：三种写法 × 有 / 没有纸条

    @Test func everyPaywallKindCarriesTheSameFact() {
        let fresh = SubscriptionFixture.never.snapshot
        let returning = SubscriptionFixture.expired.snapshot
        var plain = SubscriptionFixture.never.snapshot
        plain.introEligible = nil
        let cases: [(String, SubscriptionSnapshot, PaywallPageModel.Kind, Date)] =
            [("fresh", fresh, .fresh, nov1), ("returning", returning, .returning, dec3), ("plain", plain, .plain, nov1)]
        let notices: [PaywallNotice?] = [nil, .failed(.unknown), .waiting, .offline(.purchase), .notFound]
        for (name, snapshot, kind, now) in cases {
            for notice in notices {
                let zh = paywall(snapshot, notice: notice, now: now, lang: "zh-Hans")
                let en = paywall(snapshot, notice: notice, now: now, lang: "en")
                #expect(zh.kind == kind, "\(name)")
                #expect(zh.fact == .init(text: Self.zhSentence, bold: Self.zhBold), "\(name) / \(String(describing: notice)) 中文")
                #expect(en.fact == .init(text: Self.enSentence, bold: Self.enBold), "\(name) / \(String(describing: notice)) English")
            }
        }
    }

    /// 价钱没取到的那一页（99 的 OFFLINE 纸条）也有同一段；其余的字（价钱、自动续说明、钮）这一批没动。
    @Test func priceNotLoadedPaywallStillHasTheFact() {
        let m = paywall(SubscriptionFixture.offline.snapshot, lang: "zh-Hans")
        #expect(m.fact == .init(text: Self.zhSentence, bold: Self.zhBold))
        #expect(m.block.bigPlaceholder)
        #expect(m.note.hasPrefix("订阅会自动续，直到你取消。"))
    }

    /// 111 的小票只剩两行：中间那一行「记账、收摊、账本 | 照常，不看订阅」去掉了（底下那段自动续的说明里本来就有这句）。
    @Test func returningReceiptHasOnlyTwoLines() {
        let zh = paywall(SubscriptionFixture.expired.snapshot, source: .link, now: dec3, lang: "zh-Hans")
        #expect(zh.how?.lines == [.init(k: "掌柜", v: "续上之前不联网"), .init(k: "取消", v: "设置 › 订阅 · 随时")])
        let en = paywall(SubscriptionFixture.expired.snapshot, source: .link, now: dec3, lang: "en")
        #expect(en.how?.lines == [.init(k: "Keeper", v: "offline until you resubscribe"), .init(k: "Cancel", v: "Settings › Subscription")])
        let zhText = (zh.how?.lines ?? []).flatMap { [$0.k, $0.v] }.joined(separator: "\n")
        let enText = (en.how?.lines ?? []).flatMap { [$0.k, $0.v] }.joined(separator: "\n")
        #expect(zhText.contains("照常，不看订阅") == false)
        #expect(enText.contains("as usual, no subscription") == false)
        // 那句话还在底下的自动续说明里（信息没丢）。
        #expect(zh.note.contains("记账、收摊、账本照常"))
        #expect(en.note.contains("logging and the ledger work without it"))
    }

    /// 订阅页上别的东西这一批不动：钮、先不订出口、恢复购买、优惠码 / 条款 / 隐私、自动续的说明。
    @Test func theRestOfThePaywallIsUntouched() {
        let m = paywall(SubscriptionFixture.never.snapshot, lang: "zh-Hans")
        #expect(m.cta == .init(title: "开始订阅 · £2.99 / 月", dim: false, action: .purchase))
        #expect(m.exit == "先不订，进街区")
        #expect(m.restore == "恢复购买")
        #expect([m.haveCode, m.terms, m.privacy] == ["有优惠码？", "使用条款", "隐私政策"])
        #expect(m.note == "订阅会自动续：每月 £2.99，直到你取消。在 iPhone「设置 › Apple 账户 › 订阅」里随时能取消。"
                + "不订也行：记账、收摊、账本照常，掌柜用手机自带的。")
    }

    // MARK: 设置 › 订阅：九档里只有没订过有

    @Test func onlyTheNeverSubscribedPageHasTheFact() {
        for fixture in SubscriptionFixture.allCases {
            let zh = manage(fixture.snapshot, lang: "zh-Hans")
            let en = manage(fixture.snapshot, lang: "en")
            switch fixture {
            case .never, .offline:
                #expect(zh.fact == .init(text: Self.zhSentence, bold: Self.zhBold), "\(fixture.rawValue)")
                #expect(en.fact == .init(text: Self.enSentence, bold: Self.enBold), "\(fixture.rawValue)")
            default:
                #expect(zh.fact == nil, "\(fixture.rawValue) 不该有那一段")
                #expect(en.fact == nil, "\(fixture.rawValue) 不该有那一段")
            }
        }
    }

    /// 没订过那一档：能用首月免费 / 不能用 / 价钱没取到，三种都有；字和订阅页逐字相同。
    @Test func neverSubscribedPageHasItWhetherOrNotTheFreeMonthOrPrice() {
        let free = SubscriptionFixture.never.snapshot
        var notEligible = SubscriptionFixture.never.snapshot
        notEligible.introEligible = false
        let noPrice = SubscriptionFixture.offline.snapshot
        for (name, snapshot) in [("free month", free), ("no free month", notEligible), ("price missing", noPrice)] {
            for lang in ["zh-Hans", "en"] {
                let page = manage(snapshot, lang: lang)
                let pay = paywall(snapshot, lang: lang)
                #expect(page.fact != nil, "\(name) / \(lang)")
                #expect(page.fact == pay.fact, "\(name) / \(lang)：134 的字要和订阅页逐字相同")
            }
        }
        // 能用首月免费那一档有小票；不能用 / 价钱没取到没有小票 —— 那一段仍在（同一个位置：黑块和纸条后面）。
        #expect(manage(free, lang: "zh-Hans").receipt != nil)
        #expect(manage(notEligible, lang: "zh-Hans").receipt == nil)
        #expect(manage(noPrice, lang: "zh-Hans").receipt == nil)
    }

    /// 134 上别的东西这一批不动：「开始订阅」直接开 Apple 的弹层、列表两行。
    @Test func neverSubscribedPageKeepsItsButtonAndList() {
        let m = manage(SubscriptionFixture.never.snapshot, lang: "zh-Hans")
        #expect(m.dock?.action == .purchase)
        #expect(m.dock?.title == "开始订阅 · £2.99 / 月")
        #expect(m.rows == [.codes(small: "有码点「兑换」· 换了手机、重装点「恢复」"), .legal])
    }
}
