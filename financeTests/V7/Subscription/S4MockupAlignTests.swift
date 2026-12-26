//
//  S4MockupAlignTests.swift
//  financeTests · v7 第三轮 · 单元 S4 —— 照新稿 383eaeea 补的几样：144 / 145 对照板、110 / 129 / 130 / 137 稿图屏的会话流、
//  掌柜页到期之后的副标题、同意卡第三行价钱、146 左上的返回钮。
//  对照板的字全部来自 App 那两行真的字（`SubscriptionSettingsRow` / `SubscriptionConsentCopy`），这里钉「九档 / 五种各一行、次序照稿图」。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct S4MockupAlignTests {

    // MARK: 144 / 145 对照板

    @Test func settingsBoardHasTheNineStatesInMockupOrder() {
        #expect(SubscriptionSettingsBoard.states.map { $0.fixture } == [.trial, .active, .promo, .cancelled, .grace, .retry, .expired, .revoked, .never])
        #expect(SubscriptionSettingsBoard.states.map { $0.zh } == ["首月免费中", "订阅中", "优惠码用着", "取消了，还没到期", "没扣成，宽限期里",
                                                              "没扣成，过了宽限期", "到期了", "退款了", "没订过"])
        // 九行的小字照新稿 144（就是设置第一行在那一档的字）；没扣成两档右边是橙字。
        let rows = SubscriptionSettingsBoard.states.map { SubscriptionSettingsRow.make(snapshot: $0.fixture.snapshot, lang: "zh-Hans") }
        #expect(rows.map(\.small) == ["掌柜联网 · 首月免费到 12.01 · 之后每月 £2.99", "掌柜联网 · 订阅中 · 下次 12.01",
                                      "掌柜联网 · 优惠中 · 下次 12.01 扣 £1.49", "已取消 · 掌柜还能联网到 12.01 · 之后不扣钱",
                                      "12.01 的月费没扣成 · 还能联网到 12.17", "月费没扣成 · 掌柜联网停了 · 更新付款方式就接上",
                                      "12.01 到期了 · 掌柜用手机自带的", "11.01 那笔退回去了 · 掌柜用手机自带的",
                                      "没订 · 掌柜用手机自带的 · 订了掌柜才联网"])
        #expect(rows.map(\.value) == ["首月免费", "£2.99 / 月", "£1.49 / 月", "已取消", "没扣成", "联网停了", "已到期", "已退款", "£2.99 / 月"])
        #expect(rows.map(\.warn) == [false, false, false, false, true, true, false, false, false])
    }

    @Test func onlineBoardHasTheFiveStates() {
        let states = SubscriptionOnlineBoard.states
        #expect(states.map { $0.state } == [.online, .switchedOff, .notAsked, .needsSubscription, .needsSubscription])
        #expect(states.map { $0.on } == [true, false, false, false, false], "只在真的联网时显示成开")
        #expect(states.map { $0.zh } == ["订着 · 点过同意 · 开着", "订着 · 自己关掉的", "订着 · 还没点过同意", "没订 · 点过同意", "没订 · 也没点过同意"])
        for state in states {
            #expect(state.tapZh.hasPrefix("点了："))
            #expect(state.tapEn.hasPrefix("Tap:"))
            #expect(!state.tapEn.contains("’"))
        }
    }

    @Test func boardsAreRoutesOnlyMockupScreensPush() {
        #expect(STRoute.subscription(.boardSettings) != STRoute.subscription(.boardOnline))
        let ids = MockupScreensSUBB.screens.map(\.id)
        #expect(ids.contains("144-settings-sub-states"))
        #expect(ids.contains("145-settings-online-states"))
    }

    /// 给实拍对照工具认的那张表（`MockupScreensSUBB.ids`）：每一个都真的注册了，稿图里那几屏一个不漏（自检屏 `sub-…` 不算）。
    @Test func idsListMatchesTheHelperRegisteredScreens() {
        let registered = MockupScreensSUBB.screens.map(\.id)
        #expect(Set(MockupScreensSUBB.ids).isSubset(of: Set(registered)))
        #expect(MockupScreensSUBB.ids.count == Set(MockupScreensSUBB.ids).count)
        // 不是字面写的那几屏 = 注册了的里面去掉字面写的（108 / 109 / 112 / 137 / 144 / 145 / 146 …）与自检屏
        let literal: Set<String> = ["108-trial-remind", "109-trial-notify", "112-chat-sub", "137-chat-cloud-limits",
                                    "144-settings-sub-states", "145-settings-online-states"]
        let mockupOnes = registered.filter { !$0.hasPrefix("sub-") && !literal.contains($0) }
        #expect(Set(mockupOnes) == Set(MockupScreensSUBB.ids))
    }

    // MARK: 110 / 129 / 130 · 137 的会话流

    @Test func lapseChatLikeMockup110() throws {
        let world = try U7World()
        let chat = KeeperChat()
        MockupSUBB.prepareLapse(context: world.ctx, lang: "zh-Hans", chat: chat)
        #expect(chat.turns.map(\.said) == ["这个月 Tesco 都改成日用", "星巴克 4.6"])
        #expect(chat.turns.map { KeeperFormat.clock($0.at) } == ["09:12", "09:14"])
        // 第一轮：手机自带的办不了 ⇒「这句要联网才答得了。」+「让掌柜联网」（同 App 里落这一种时的那一段）。
        #expect(chat.turns[0].say?.text == AssistantConsentCopy.needsCloud("zh-Hans"))
        guard case .needsCloud? = chat.turns[0].blocks.first, case .draft(let card)? = chat.turns[1].blocks.first else {
            Issue.record("第一轮该是「让掌柜联网」、第二轮该是草稿卡")
            return
        }
        #expect(card.draft.amount == 4.6)
        #expect(chat.turns[1].say == nil, "稿图那一轮只有草稿卡")
    }

    @Test func cloudLimitsChatLikeMockup137() {
        let chat = KeeperChat()
        MockupSUBB.prepareCloudLimits(lang: "zh-Hans", chat: chat)
        // R7A（2026-11-17）：五轮 —— 第一轮是从 88 搬来的「连不上 + 再试一次」（放在最前面），后四轮照旧。
        #expect(chat.turns.map(\.said) == ["删了章会少吗", "今年的 Tesco 都列出来", "8 号那天买了什么", "钱主要花在哪几类", "咖啡额度改成 150"])
        #expect(chat.turns.map { KeeperFormat.clock($0.at) } == ["09:58", "10:02", "10:05", "10:09", "10:12"])
        #expect(chat.turns.map { $0.say?.text ?? "" } == [AssistantConsentCopy.offline("zh-Hans"),
                                                         "订阅没通过验证，这一句没发出去。", "这个订阅今天已经在 3 台设备上用过了，明天再来。",
                                                         "这个月联网的次数用完了，12 月 1 日恢复。", "今天掌柜联网的次数用完了，明天再来；手记照常。"])
        guard case .picks(let retry)? = chat.turns[0].blocks.first, chat.turns[0].blocks.count == 1 else {
            Issue.record("137 第一轮该是一排只有「再试一次」的贴纸")
            return
        }
        #expect(retry.items.map(\.title) == [AssistantConsentCopy.retry("zh-Hans")])
        #expect(retry.items.first?.target == .retry(utterance: "删了章会少吗"))        // 原地重试同一句（RULINGS E3）
        #expect(chat.turns.dropFirst().allSatisfy { $0.blocks.isEmpty }, "后四句都不带「再试一次」")
        // 字就是 App 里落这四种情况时说的那四句（`KeeperConversationCopy`，归 RS2；英文由 RS2 对新稿 —— 这里不钉英文原字）。
        let en = KeeperChat()
        MockupSUBB.prepareCloudLimits(lang: "en", chat: en)
        #expect(en.turns.map { $0.say?.text ?? "" } == [AssistantConsentCopy.offline("en"),
                                                       KeeperConversationCopy.subscriptionRejected("en"),
                                                       KeeperConversationCopy.deviceLimitReached(nil, "en"),
                                                       KeeperConversationCopy.periodUsedUp(resetsAt: MockupFixture.date(2026, 12, 1, 9, 41), "en"),
                                                       KeeperConversationCopy.quotaUsedUp("en")])
    }

    // MARK: 掌柜页到期之后的副标题

    @Test func keeperSubtitleAfterTheSubscriptionLapsed() {
        #expect(KeeperFormat.headerSub(lapsed: true, lang: "zh-Hans") == "现在用手机自带的 · 没联网")
        #expect(KeeperFormat.headerSub(lapsed: true, lang: "en") == "On-device for now · offline")
        #expect(KeeperFormat.headerSub(lang: "zh-Hans") == "问账、记账、改设置都在这儿")
        // 哪几档算「到期之后」：快照里有 `lapse` 的（到期 / 扣款没成过了宽限期 / 退款）。
        let lapsed = SubscriptionFixture.allCases.filter { $0.snapshot.lapse != nil }
        #expect(Set(lapsed) == [.retry, .expired, .revoked])
    }

    // MARK: 同意卡上的价钱那一行（新稿 88）

    /// R7A（2026-11-17）：价钱那一行从「不会发」后面的第三行挪到了「隐私政策」后面、「先不用」前面（倒数第二）；
    /// 这条原来叫 `consentCardPriceIsTheThirdKVRow`。R8A（第七轮）：「不会发」后面多了「发到哪」，价钱那行的下标从 5 变 6。
    @Test func consentCardPriceIsTheRowBeforeNotNow() {
        let card = KeeperConsentCardModel(onDeviceReady: true)
        let never = KeeperConsentPriceLine.lines(card, lang: "zh-Hans", snapshot: SubscriptionFixture.never.snapshot)
        #expect(never.map(\.label) == ["会发出去", "不会发", "发到哪", "留多久", "AI 会出错", "隐私政策", "联网要订阅", "先不用"])
        #expect(never[6].value == "£2.99 / 月 · 首月免费")
        #expect(never[6].kind == .sideBySide)
        let active = KeeperConsentPriceLine.lines(card, lang: "zh-Hans", snapshot: SubscriptionFixture.active.snapshot)
        #expect(active.map(\.label) == ["会发出去", "不会发", "发到哪", "留多久", "AI 会出错", "隐私政策", "先不用"], "订着的人：不带价钱那一行")
        let en = KeeperConsentPriceLine.lines(card, lang: "en", snapshot: SubscriptionFixture.never.snapshot)
        #expect(en[6].label == "Online needs")
        #expect(en[6].value == "£2.99 / month · 1st month free")
    }

    // MARK: 90 改了字的那一颗例句：点了落在哪（和原来那一颗比）

    /// 「为什么」那一排第一颗从「半夜记的账为什么算昨天」换成新稿的「半夜 1 点记的账算哪天」（英文 "Why is 1 am yesterday" → "1 am receipt: which day"）。
    /// 例句点了 = 把这几个字发给掌柜：没联网（规则 + 端侧替身）摆什么、联网走哪几跳，新旧两颗逐样比（`AIN5PhraseGateTests.landing`）。
    /// 16:07 那一趟量到的：联网两颗一样（抽取 → 工具循环）；没联网时新那颗句子里有「1 点」/ "1 am"，规则先问「记一笔，还是问一下？」。
    /// 第三轮 S5 收尾（总控照 F7-28 / F9-48 / F10-76 同类推、授权改这一条）：问日子归属的说法规则放手（`KeeperIOUPhrases.asksWhichDay`）——
    /// 没联网时新那颗和旧那颗落在同一处（「这句要联网才答得了。」+「让掌柜联网」）；联网时新那颗不过掌柜引擎、直接到工具循环（旧那颗照旧先抽取）。
    @Test(arguments: [("zh-Hans", "半夜 1 点记的账算哪天", "半夜记的账为什么算昨天"),
                      ("en", "1 am receipt: which day", "Why is 1 am yesterday")])
    func newWhyExampleLanding(_ lang: String, _ new: String, _ old: String) async throws {
        #expect(KeeperFormat.exampleRows(lang: lang)[5].items.first == new)
        let now = try await AIN5PhraseGateTests.landing(new, lang: lang)
        let before = try await AIN5PhraseGateTests.landing(old, lang: lang)
        #expect(before.offline == ["needsCloud", AssistantConsentCopy.needsCloud(lang)])
        #expect(now.offline == before.offline, "新那颗没联网时和旧那颗落在同一处")
        #expect(now.online == [.tools], "新那颗联网时直接到工具循环（规则放手）")
    }

    // MARK: 146：从掌柜、设置进来的订阅页

    @Test func paywallFromKeeperHasABackButtonAndNotNow() {
        let m = PaywallPageModel.make(snapshot: SubscriptionFixture.never.snapshot, source: .consentCard, backLabel: "掌柜",
                                      now: MockupFixture.date(2026, 11, 1, 9, 41), lang: "zh-Hans")
        #expect(m.kind == .fresh)
        #expect(m.lead == .back("掌柜"))
        #expect(m.title == "让掌柜联网，先用一个月")
        #expect(m.exit == "先不订")
        #expect(m.cta.title == "开始订阅 · £2.99 / 月")
        let settings = PaywallPageModel.make(snapshot: SubscriptionFixture.never.snapshot, source: .settingsToggle, backLabel: "设置",
                                             now: MockupFixture.date(2026, 11, 1, 9, 41), lang: "zh-Hans")
        #expect(settings.lead == .back("设置"))
        // 第一次打开（引导来的）才是荧光黄的标「订阅」。
        let first = PaywallPageModel.make(snapshot: SubscriptionFixture.never.snapshot, source: .onboarding, backLabel: "街区",
                                          now: MockupFixture.date(2026, 11, 1, 9, 41), lang: "zh-Hans")
        #expect(first.lead == .tag("订阅"))
        #expect(first.exit == "先不订，进街区")
    }
}
