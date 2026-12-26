//
//  R8AConsentUSTests.swift
//  financeTests · v7 R8A（2026-11-17 第七轮，UI-SPEC §3.28 第 3、4 件）：同意卡（稿图 88）写明数据出境
//
//  钉住：标题下那行写明「发到美国」；多一行「发到哪」（左右排、在「不会发」和「留多久」中间）；「隐私政策」那一行右边改成
//  「同意之前请看：」+ 链接字「到了美国怎么保护」+「›」，点了去隐私政策网页第 11 节（按界面语言挑锚点，主机和路径只在 `AboutInfo.privacyURL` 写一处）；
//  稿图屏夹具 88 只剩同意卡（`said` 空串）。「发到哪」的值不照稿图 88，照所有者定的说法（Cloudflare 在离你最近的机房转发）。
//  ⛔ 不点那一行、不连网验网址（网页还没上线）；同意的行为由现有套件钉着（见 `R7AConsentCardTests` 头注释）。
//  2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名 —— 标题下那行写「掌柜 AI（第三方服务）」，
//  「发到哪」写「美国的掌柜 AI，路上经过一家美国网络公司」，不再点名 Anthropic / Cloudflare（守卫见 `HVVendorNameTests`）。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct R8AConsentUSTests {

    // MARK: - 字

    @Test func theLineUnderTheTitleSaysTheUS() {
        #expect(AssistantConsentCopy.said("zh-Hans") == "你说的话会发到美国，给掌柜 AI（第三方服务）去读")
        #expect(AssistantConsentCopy.said("en") == "What you say goes to the US, for Keeper AI (a third-party service) to read")
    }

    @Test func sentToRowWords() {
        let zh = AssistantConsentCopy.sentTo("zh-Hans")
        let en = AssistantConsentCopy.sentTo("en")
        #expect(zh.label == "发到哪")
        #expect(zh.value == "美国的掌柜 AI，路上经过一家美国网络公司，在离你最近的机房转发")
        #expect(en.label == "Sent to")
        #expect(en.value == "Keeper AI in the US, via a US network firm at its data centre nearest you")
    }

    @Test func privacyRowWords() {
        let zh = AssistantConsentCopy.privacyPolicy("zh-Hans")
        let en = AssistantConsentCopy.privacyPolicy("en")
        #expect(zh.label == "隐私政策")
        #expect(zh.lead == "同意之前请看：")
        #expect(zh.link == "到了美国怎么保护")
        #expect(en.label == "Privacy policy")
        #expect(en.lead == "Read first: ")
        #expect(en.link == "safeguards in the US")
        #expect(AssistantConsentCopy.privacyArrow == "›")
    }

    /// 卡上看到的右边整句：前缀（正文字）+ 链接字（加粗 + 下划线）+ 空格 + ›。
    @Test func theRightSideOfThePrivacyRowReadsAsOneSentence() {
        let card = KeeperConsentCardModel(onDeviceReady: true)
        for (lang, sentence) in [("zh-Hans", "同意之前请看：到了美国怎么保护 ›"), ("en", "Read first: safeguards in the US ›")] {
            let rows = KeeperConsentCardText.lines(card, lang: lang)
            guard let row = rows.first(where: { $0.kind == .link }) else {
                Issue.record("没有链接行")
                continue
            }
            let parts = row.linkParts
            #expect(row.lines.count == 2)
            #expect("\(parts.lead)\(parts.link) \(AssistantConsentCopy.privacyArrow)" == sentence)
        }
    }

    @Test func englishHasNoCurlyQuotes() {
        let lang = "en"
        let strings: [String] = [AssistantConsentCopy.said(lang),
                                 AssistantConsentCopy.sentTo(lang).label, AssistantConsentCopy.sentTo(lang).value,
                                 AssistantConsentCopy.privacyPolicy(lang).label, AssistantConsentCopy.privacyPolicy(lang).lead,
                                 AssistantConsentCopy.privacyPolicy(lang).link]
        for s in strings where s != ST.straightQuotes(s) {
            Issue.record("英文里有弯引号：\(s)")
        }
        #expect(AssistantConsentCopy.said(lang).contains("(a third-party service)"))
    }

    // MARK: - 网址

    @Test func theAnchorsFollowTheLanguage() {
        #expect(AssistantConsentCopy.privacyURL("zh-Hans").absoluteString == "https://smarttally.bid/privacy#us-transfer-zh")
        #expect(AssistantConsentCopy.privacyURL("en").absoluteString == "https://smarttally.bid/privacy#us-transfer")
        #expect(AboutInfo.privacyUSTransferURL(lang: "zh-Hans").absoluteString == "https://smarttally.bid/privacy#us-transfer-zh")
        #expect(AboutInfo.privacyUSTransferURL(lang: "en").absoluteString == "https://smarttally.bid/privacy#us-transfer")
        #expect(AboutInfo.usTransferAnchor == "us-transfer")
        #expect(AboutInfo.usTransferAnchorZH == "us-transfer-zh")
    }

    /// 两个网址除了 fragment 都和 `AboutInfo.privacyURL` 一样；`privacyURL` 本身不动（`SettingsScreensTests` 也钉着）。
    @Test func theTwoURLsDifferOnlyByFragment() {
        #expect(AboutInfo.privacyURL.absoluteString == "https://smarttally.bid/privacy")
        #expect(AboutInfo.privacyURL.fragment == nil)
        for lang in ["zh-Hans", "en"] {
            let url = AboutInfo.privacyUSTransferURL(lang: lang)
            #expect(url.scheme == AboutInfo.privacyURL.scheme)
            #expect(url.host == AboutInfo.privacyURL.host)
            #expect(url.path == AboutInfo.privacyURL.path)
            #expect(url.query == AboutInfo.privacyURL.query)
            #expect(url.fragment != nil)
        }
        #expect(AboutInfo.privacyUSTransferURL(lang: "zh-Hans").fragment != AboutInfo.privacyUSTransferURL(lang: "en").fragment)
    }

    /// 只做中英：非 zh 开头的一律走英文那一节；zh 开头的（含 zh-Hant）走中文那一节。
    @Test func onlyChineseAndEnglish() {
        #expect(AboutInfo.privacyUSTransferURL(lang: "zh").fragment == "us-transfer-zh")
        #expect(AboutInfo.privacyUSTransferURL(lang: "zh-Hant").fragment == "us-transfer-zh")
        #expect(AboutInfo.privacyUSTransferURL(lang: "fr").fragment == "us-transfer")
    }

    /// 卡上的取法和 `AboutInfo` 那个函数给的是同一个。
    @Test func theCopyJustHandsOverTheAboutInfoURL() {
        for lang in ["zh-Hans", "en"] {
            #expect(AssistantConsentCopy.privacyURL(lang) == AboutInfo.privacyUSTransferURL(lang: lang))
        }
    }

    // MARK: - 行的先后与排法

    private func labels(_ rows: [KeeperConsentRow]) -> [String] { rows.map(\.label) }

    @Test func eightRowsWithoutASubscriptionAndAnUnansweredCard() {
        let card = KeeperConsentCardModel(onDeviceReady: true)
        let zh = KeeperConsentPriceLine.lines(card, lang: "zh-Hans", snapshot: SubscriptionFixture.never.snapshot)
        #expect(labels(zh) == ["会发出去", "不会发", "发到哪", "留多久", "AI 会出错", "隐私政策", "联网要订阅", "先不用"])
        #expect(zh.count == 8)
        #expect(zh[2].kind == .run, "「发到哪」行名打头接着排（2026-11-18 第八轮，原来左右排）")
        #expect(zh[2].lines == [AssistantConsentCopy.sentTo("zh-Hans").value])
        #expect(zh[5].kind == .link)

        let en = KeeperConsentPriceLine.lines(card, lang: "en", snapshot: SubscriptionFixture.never.snapshot)
        #expect(labels(en) == ["Sent", "Never sent", "Sent to", "Kept for", "AI can be wrong", "Privacy policy", "Online needs", "Not now"])
        #expect(en[2].kind == .run)
        #expect(en[2].lines == [AssistantConsentCopy.sentTo("en").value])
        // 「不会发」英文：RULINGS H5-109 的 "the whole ledger · backups · photos"，美国那张卡再带上 "the screenshot itself"（下一版 · 截图记账，方案 §5.0 的定稿）
        #expect(en[1].value == "the whole ledger · backups · photos · the screenshot itself")
    }

    @Test func sevenRowsWhenSubscribedOrAnswered() {
        let card = KeeperConsentCardModel(onDeviceReady: true)
        let subscribed = KeeperConsentPriceLine.lines(card, lang: "zh-Hans", snapshot: SubscriptionFixture.active.snapshot)
        #expect(subscribed.count == 7)
        #expect(labels(subscribed) == ["会发出去", "不会发", "发到哪", "留多久", "AI 会出错", "隐私政策", "先不用"])

        for decision in [AssistantConsent.granted, .declined] {
            let answered = KeeperConsentCardModel(onDeviceReady: true)
            answered.decision = decision
            let rows = KeeperConsentPriceLine.lines(answered, lang: "en", snapshot: SubscriptionFixture.never.snapshot)
            #expect(rows.count == 7)
            #expect(labels(rows) == ["Sent", "Never sent", "Sent to", "Kept for", "AI can be wrong", "Privacy policy", "Not now"])
        }
    }

    // MARK: - 稿图屏夹具 88

    @Test(arguments: ["zh-Hans", "en"])
    func mockup88IsOnlyTheConsentCard(_ lang: String) {
        KeeperChat.shared.reset()
        defer { KeeperChat.shared.reset() }
        MockupAIA3.prepareWait(lang: lang)
        let turns = KeeperChat.shared.turns
        #expect(turns.count == 1)
        guard let turn = turns.first else { return }
        #expect(turn.said == "")
        #expect(KeeperFormat.clock(turn.at) == "14:36")
        #expect(turn.say == nil)
        #expect(turn.blocks.count == 1)
        guard case .consent(let card)? = turn.blocks.first else {
            Issue.record("88 的块应该是一张同意卡")
            return
        }
        #expect(card.onDeviceReady == true)
        #expect(card.decision == nil)
        #expect(card.heldUtterance == nil)
        let order = KeeperChatTurnOrder(turn.blocks)
        #expect(order.lead.count == 1, "同意卡在前段")
        #expect(order.rest.isEmpty)
    }
}
