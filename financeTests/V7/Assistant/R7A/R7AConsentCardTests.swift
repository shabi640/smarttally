//
//  R7AConsentCardTests.swift
//  financeTests · v7 R7A（2026-11-17 上架审核，UI-SPEC §3.27 第 6、8 件；RULINGS H5-124 第 8 小点）：同意卡（稿图 88）改字改排法
//
//  钉住：每一句中英原文（标题下那行去掉「读完就回来」、「会发出去」四小行、留多久、AI 会出错、隐私政策）、隐私政策那一行点了去的网址
//  主机和路径就是 `AboutInfo.privacyURL`、行的先后与排法（价钱那一行在「隐私政策」后面）、稿图屏夹具 88（一轮：只有同意卡）与 137（五轮：多了最前面
//  「连不上 + 再试一次」）。R8A（第七轮，2026-11-17）：标题下那行换字、多「发到哪」一行、隐私政策那一行右边改两截并带锚点、88 不画你的一句 ——
//  这些新字与新行的原文由 `R8AConsentUSTests` 钉，这里只跟着改旧断言。
//  2026-11-18 第八轮，设计 UI-SPEC §3.29 第 8 件，总控准（三件事加的字把英文卡撑出一屏）：行的排法里「发到哪 / 留多久 / AI 会出错 / 先不用」改成行名打头接着排（`.run`），排法与留白的守卫见 `HVConsentLayoutTests`。
//  ⛔ 不点那一行、不连网验网址（网页还没上线）；同意的行为（不发数据 / 只问一次 / 能撤回）由现有套件钉着
//  （`AIF5BrainTests` · `AIF5FlowTests` · `AIF1ConsentSettingsTests` · `W7ChoiceAndConsentTests` · `S1GateTests` · `S4FinalRoundTests`）。
//  2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名 —— 标题下那行、「留多久」换字；
//  「会发出去」第 5 小行（刷卡定店）是同一天所有者点过头的字（所以下面是五小行）。不点名的守卫见 `HVVendorNameTests`。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct R7AConsentCardTests {

    // MARK: - 字

    @Test func theLineUnderTheTitleOnlyKeepsTheFirstHalf() {
        #expect(AssistantConsentCopy.said("zh-Hans") == "你说的话会发到美国，给掌柜 AI（第三方服务）去读")
        #expect(AssistantConsentCopy.said("en") == "What you say goes to the US, for Keeper AI (a third-party service) to read")
        #expect(AssistantConsentCopy.said("zh-Hans").contains("读完就回来") == false)
        #expect(AssistantConsentCopy.said("en").contains("comes straight back") == false)
    }

    @Test func theSentLineIsFiveSmallLines() {
        #expect(AssistantConsentCopy.sentLines("zh-Hans") == [
            "你说的话：这一句，连同这段对话前面几轮（你说的和掌柜答的）",
            "掌柜查到的账：小票（商家、金额、日期、备注、地点名、付款卡名）、欠条和上面的人名、固定账单、进账、存钱目标、保修的物品、规则、改动记录、设置；用到的几个数",
            "每句带一行背景：日期、时刻和时区，语言，主币种，结账日和这一期，店名，你在看哪一页，最近一张小票的编号，摆着没按的草稿卡",
            "订阅：状态和续费日（取消了的是到期日）",
            "刷卡记的账：没有规则的商家名和你的店名，给掌柜 AI 定店",
        ])
        #expect(AssistantConsentCopy.sentLines("en") == [
            "What you say: this message and this chat's earlier turns",
            "What the Keeper looks up: receipts (merchant, amount, date, note, place, card), IOUs and the names on them, fixed bills, income, savings goals, warranty items, rules, change history, settings; the few numbers used",
            "Context each time: date, time and time zone, language, home currency, period start and dates, shop names, current page, latest receipt number, unconfirmed drafts",
            "Subscription: status and renewal or expiry date",
            "Card payments with no rule: merchant name and your shop names, for Keeper AI to pick a shop",
        ])
        for lang in ["zh-Hans", "en"] {
            let sent = AssistantConsentCopy.sent(lang)
            #expect(sent.value == AssistantConsentCopy.sentLines(lang).joined(separator: "\n"))
        }
        #expect(AssistantConsentCopy.sent("zh-Hans").label == "会发出去")
        #expect(AssistantConsentCopy.sent("en").label == "Sent")
    }

    @Test func keptForCanBeWrongAndThePrivacyRow() {
        let keptZh = AssistantConsentCopy.keptFor("zh-Hans")
        let keptEn = AssistantConsentCopy.keptFor("en")
        #expect(keptZh.label == "留多久")
        #expect(keptEn.label == "Kept for")
        #expect(keptZh.value == "我们的服务器只转手，不留这些内容。掌柜 AI 那边默认 30 天内删掉；被它的自动审查判成违规的，最长留 2 年；法律要求时会更久。不拿去训练模型。")
        #expect(keptEn.value == "Our server keeps none of it. Keeper AI deletes it within 30 days by default; up to 2 years if flagged for a policy violation; longer if required by law. Never used for training.")

        let wrongZh = AssistantConsentCopy.canBeWrong("zh-Hans")
        let wrongEn = AssistantConsentCopy.canBeWrong("en")
        #expect(wrongZh.label == "AI 会出错")
        #expect(wrongEn.label == "AI can be wrong")
        #expect(wrongZh.value == "掌柜的话是 AI 写的，会说错；数以卡上和账本里的为准")
        #expect(wrongEn.value == "AI-written words can be wrong; for numbers, trust the cards and the ledger")

        let privacyZh = AssistantConsentCopy.privacyPolicy("zh-Hans")
        let privacyEn = AssistantConsentCopy.privacyPolicy("en")
        #expect(privacyZh.label == "隐私政策")
        #expect(privacyEn.label == "Privacy policy")
        #expect(privacyZh.lead == "同意之前请看：")
        #expect(privacyEn.lead == "Read first: ")
        #expect(privacyZh.link == "到了美国怎么保护")
        #expect(privacyEn.link == "safeguards in the US")
        // 卡上看到的是「前缀 + 链接字 + 空格 + ›」（链接字加粗 + 下划线，另外两截不加粗不画线）
        #expect("\(privacyZh.lead)\(privacyZh.link) \(AssistantConsentCopy.privacyArrow)" == "同意之前请看：到了美国怎么保护 ›")
        #expect("\(privacyEn.lead)\(privacyEn.link) \(AssistantConsentCopy.privacyArrow)" == "Read first: safeguards in the US ›")
    }

    /// 「不会发」中英照旧：RULINGS H5-109 用户裁定英文不换，压过稿图的 "Full ledger · backups · receipt photos"。
    @Test func neverSentIsUnchanged() {
        #expect(AssistantConsentCopy.notSent("zh-Hans").label == "不会发")
        #expect(AssistantConsentCopy.notSent("zh-Hans").value == "整本账 · 备份 · 小票照片")
        #expect(AssistantConsentCopy.notSent("en").label == "Never sent")
        #expect(AssistantConsentCopy.notSent("en").value == "the whole ledger · backups · photos")
    }

    @Test func englishHasNoCurlyQuotes() {
        let lang = "en"
        let strings: [String] = [AssistantConsentCopy.said(lang)] + AssistantConsentCopy.sentLines(lang)
            + [AssistantConsentCopy.sent(lang).value, AssistantConsentCopy.keptFor(lang).label, AssistantConsentCopy.keptFor(lang).value,
               AssistantConsentCopy.canBeWrong(lang).label, AssistantConsentCopy.canBeWrong(lang).value,
               AssistantConsentCopy.privacyPolicy(lang).label, AssistantConsentCopy.privacyPolicy(lang).lead,
               AssistantConsentCopy.privacyPolicy(lang).link]
        for s in strings where s != ST.straightQuotes(s) {
            Issue.record("英文里有弯引号：\(s)")
        }
    }

    // MARK: - 网址

    /// 隐私政策网页的主机和路径和订阅页底下、关于页那两条是同一处：卡上只转手、不另写一份（R8A 起点了去第 11 节，锚点见 `R8AConsentUSTests`）。
    @Test func thePrivacyLinkSharesHostAndPathWithTheSharedURL() {
        #expect(AboutInfo.privacyURL.absoluteString == "https://smarttally.bid/privacy")
        for lang in ["zh-Hans", "en"] {
            let url = AssistantConsentCopy.privacyURL(lang)
            #expect(url.scheme == AboutInfo.privacyURL.scheme)
            #expect(url.host == AboutInfo.privacyURL.host)
            #expect(url.path == AboutInfo.privacyURL.path)
        }
    }

    // MARK: - 行的先后与排法

    private func labels(_ rows: [KeeperConsentRow]) -> [String] { rows.map(\.label) }
    private func kinds(_ rows: [KeeperConsentRow]) -> [KeeperConsentRow.Kind] { rows.map(\.kind) }

    @Test func rowsWithoutASubscriptionAndAnUnansweredCard() {
        let card = KeeperConsentCardModel(onDeviceReady: true)
        let zh = KeeperConsentPriceLine.lines(card, lang: "zh-Hans", snapshot: SubscriptionFixture.never.snapshot)
        #expect(labels(zh) == ["会发出去", "不会发", "发到哪", "留多久", "AI 会出错", "隐私政策", "联网要订阅", "先不用"])
        // 2026-11-18 第八轮，设计 UI-SPEC §3.29 第 8 件，总控准（三件事加的字把英文卡撑出一屏）：值超过一行的四行（发到哪 / 留多久 / AI 会出错 / 先不用）是行名打头接着排（`.run`）；
        // 不会发、联网要订阅仍左右排，会发出去仍上下排，隐私政策仍是链接行。
        #expect(kinds(zh) == [.stacked, .sideBySide, .run, .run, .run, .link, .sideBySide, .run])
        // 下一版 · 截图记账：美国那张卡的「会发出去」多第 6 小行（`sentLines(.us, _)`）；不带区的 `sentLines(_:)` 仍是五小行（内地那张卡用的）。
        #expect(zh[0].lines == AssistantConsentCopy.sentLines(.us, "zh-Hans"))
        #expect(zh[3].lines == [AssistantConsentCopy.keptFor("zh-Hans").value])
        #expect(zh[4].lines == [AssistantConsentCopy.canBeWrong("zh-Hans").value])
        #expect(zh[5].lines == ["同意之前请看：", "到了美国怎么保护"])
        #expect(zh[6].lines == ["£2.99 / 月 · 首月免费"])
        #expect(zh[7].lines == [AssistantConsentCopy.declineMeans(onDeviceReady: true, "zh-Hans").value])

        let en = KeeperConsentPriceLine.lines(card, lang: "en", snapshot: SubscriptionFixture.never.snapshot)
        #expect(labels(en) == ["Sent", "Never sent", "Sent to", "Kept for", "AI can be wrong", "Privacy policy", "Online needs", "Not now"])
        #expect(kinds(en) == kinds(zh))
        #expect(en[5].lines == ["Read first: ", "safeguards in the US"])
    }

    @Test func rowsWhenSubscribedHaveNoPriceRow() {
        let card = KeeperConsentCardModel(onDeviceReady: true)
        let rows = KeeperConsentPriceLine.lines(card, lang: "zh-Hans", snapshot: SubscriptionFixture.active.snapshot)
        #expect(labels(rows) == ["会发出去", "不会发", "发到哪", "留多久", "AI 会出错", "隐私政策", "先不用"])
        #expect(kinds(rows) == [.stacked, .sideBySide, .run, .run, .run, .link, .run])
    }

    @Test func rowsOnceTheCardIsAnsweredHaveNoPriceRow() {
        for decision in [AssistantConsent.granted, .declined] {
            let card = KeeperConsentCardModel(onDeviceReady: true)
            card.decision = decision
            let rows = KeeperConsentPriceLine.lines(card, lang: "zh-Hans", snapshot: SubscriptionFixture.never.snapshot)
            #expect(labels(rows) == ["会发出去", "不会发", "发到哪", "留多久", "AI 会出错", "隐私政策", "先不用"], "答过（\(decision.rawValue)）的卡不带价钱那一行")
        }
    }

    @Test func theDeclineRowFollowsTheDevice() {
        let none = KeeperConsentCardModel(onDeviceReady: false)
        let rows = KeeperConsentPriceLine.lines(none, lang: "zh-Hans", snapshot: SubscriptionFixture.never.snapshot)
        #expect(rows.last?.label == "先不用")
        #expect(rows.last?.value == "掌柜先歇着；点招牌手记、搜索、账本照常")
        let some = KeeperConsentCardModel(onDeviceReady: true)
        let withAI = KeeperConsentPriceLine.lines(some, lang: "zh-Hans", snapshot: SubscriptionFixture.never.snapshot)
        #expect(withAI.last?.value == "先用手机自带的 Apple 智能，能办的少一些；点招牌手记、搜索、账本照常")
    }

    // MARK: - 稿图屏夹具

    @Test(arguments: ["zh-Hans", "en"])
    func mockup88IsOneTurnWithJustTheConsentCard(_ lang: String) {   // R8A：你的一句也不画了，`said` 是空串
        KeeperChat.shared.reset()
        defer { KeeperChat.shared.reset() }
        MockupAIA3.prepareWait(lang: lang)
        let turns = KeeperChat.shared.turns
        #expect(turns.count == 1)
        guard let turn = turns.first else { return }
        #expect(turn.said.isEmpty)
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
        #expect(order.lead.count == 1, "同意卡在前段（你那句之后、话之前）")
        #expect(order.rest.isEmpty)
    }

    @Test(arguments: ["zh-Hans", "en"])
    func mockup137HasFiveTurnsAndTheFirstOneRetries(_ lang: String) {
        let chat = KeeperChat()
        MockupSUBB.prepareCloudLimits(lang: lang, chat: chat)
        let turns = chat.turns
        #expect(turns.count == 5)
        guard let first = turns.first else { return }
        let said = lang == "en" ? "Do I lose stamps if I delete" : "删了章会少吗"
        #expect(first.said == said)
        #expect(KeeperFormat.clock(first.at) == "09:58")
        #expect(first.say?.text == AssistantConsentCopy.offline(lang))
        guard case .picks(let picks)? = first.blocks.first, first.blocks.count == 1 else {
            Issue.record("137 第一轮应该是一排贴纸")
            return
        }
        #expect(picks.items.map(\.title) == [AssistantConsentCopy.retry(lang)])
        #expect(picks.items.first?.target == .retry(utterance: said))
        #expect(turns.dropFirst().count == 4)
        #expect(turns.dropFirst().allSatisfy { $0.blocks.isEmpty }, "后四轮没有块")
        #expect(turns.dropFirst().allSatisfy { $0.say != nil })
    }
}
