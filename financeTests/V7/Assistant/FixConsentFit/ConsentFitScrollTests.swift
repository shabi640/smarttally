//
//  ConsentFitScrollTests.swift
//  financeTests · v7 AI 接口批 · 小修：同意卡第一次出来时会话流没滚到底，两颗钮压在掌柜条后面
//
//  背景：从街区频道起步、在掌柜条里说一句，`KeeperConversation.submit` 在同一步里切到掌柜频道、开新的一轮、摆上同意卡；
//  壳只在第一次去某个频道时才建那个频道的页面，`KeeperHome` 是在会话流里已经有了这一轮和这张卡之后才建出来的，而 `.onChange` 不管初始值，
//  页面停在页顶（界面测试 `AIChatSmokeUITests/testS1RuleConfirmWritesEn` 的失败原文：钮的下沿 785.3pt、掌柜条顶 777pt）。
//  改法：`KeeperHomeScroll` 多一格 `lastPendingConsent`、读出来一个 `scrollsOnAppear`；`KeeperHome` 的 `.onChange` 带 `initial: true`，
//  页面建出来那一次按同一个「滚到底」补一次，只限同意卡。
//
//  视图本身不在这里量（界面测试量钮在不在掌柜条上面）；这里钉的是那一格指纹：什么时候 `scrollsOnAppear` 是 true，以及它不改变「会话流长了」的判断。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct ConsentFitScrollTests {

    private func consent(_ decision: AssistantConsent? = nil) -> KeeperConsentCardModel {
        let card = KeeperConsentCardModel(onDeviceReady: true)
        card.decision = decision
        return card
    }

    // MARK: - 页面建出来那一刻滚不滚

    @Test func pendingConsentCardScrollsOnAppear() {
        let chat = KeeperChat()
        let turn = chat.begin(said: "星巴克 32", at: MockupFixture.now)        // `scrollsIntoView` 默认 true
        turn.add(.consent(consent()))
        let scroll = KeeperHomeScroll(chat)
        #expect(scroll.lastPendingConsent)
        #expect(scroll.lastScrollsIntoView)
        #expect(scroll.scrollsOnAppear)
    }

    @Test func answeredConsentCardDoesNotScrollOnAppear() {
        for decision in [AssistantConsent.granted, .declined] {
            let chat = KeeperChat()
            let turn = chat.begin(said: "星巴克 32", at: MockupFixture.now)
            turn.add(.consent(consent(decision)))
            let scroll = KeeperHomeScroll(chat)
            #expect(scroll.lastPendingConsent == false)
            #expect(scroll.scrollsOnAppear == false)
        }
    }

    @Test func mockupWaitScreenStaysAtTheTop() {
        KeeperChat.shared.reset()
        defer { KeeperChat.shared.reset() }
        MockupAIA3.prepareWait(lang: "zh-Hans")                                  // 稿图 88：一轮、一张没答的同意卡、`scrollsIntoView: false`
        let scroll = KeeperHomeScroll(KeeperChat.shared)
        #expect(scroll.lastPendingConsent)
        #expect(scroll.lastScrollsIntoView == false)
        #expect(scroll.scrollsOnAppear == false)                                 // 照稿从页顶看
    }

    @Test func lastTurnWithoutAConsentCardDoesNotScrollOnAppear() {
        let chat = KeeperChat()
        let turn = chat.begin(said: "这个月咖啡多少", at: MockupFixture.now)
        turn.say = KeeperSay("10 张小票")
        turn.add(.picks(KeeperPicksModel([KeeperChip("上个月呢")])))
        turn.add(.stub(KeeperStubModel(stamp: "已 记", title: "午饭 £15.00")))
        let scroll = KeeperHomeScroll(chat)
        #expect(scroll.lastPendingConsent == false)
        #expect(scroll.scrollsOnAppear == false)
    }

    @Test func onlyTheLastTurnCounts() {
        let chat = KeeperChat()
        let first = chat.begin(said: "星巴克 32", at: MockupFixture.now)
        first.add(.consent(consent()))                                           // 上一轮还挂着一张没答的
        let second = chat.begin(said: "这个月咖啡多少", at: MockupFixture.now)
        second.say = KeeperSay("10 张小票")
        #expect(KeeperHomeScroll(chat).scrollsOnAppear == false)                 // 指纹只看最后一轮
    }

    @Test func emptyChatDoesNotScrollOnAppear() {
        let scroll = KeeperHomeScroll(KeeperChat())
        #expect(scroll.lastPendingConsent == false)
        #expect(scroll.scrollsOnAppear == false)
    }

    // MARK: - 不改变「会话流长了」的判断

    @Test func answeringTheConsentCardIsNotGrowth() {
        let chat = KeeperChat()
        let turn = chat.begin(said: "星巴克 32", at: MockupFixture.now)
        let card = consent()
        turn.add(.consent(card))
        let before = KeeperHomeScroll(chat)
        card.decision = .granted                                                 // 只改答复、块数不变
        let after = KeeperHomeScroll(chat)
        #expect(after != before)                                                 // 指纹变了（多出来的那一格）
        #expect(before.lastPendingConsent)
        #expect(after.lastPendingConsent == false)
        #expect(after.isAfter(before) == false)                                  // 但不是「长了」：不会让①那一条多滚一次
        #expect(before.isAfter(after) == false)
    }

    @Test func addingTheConsentCardIsStillGrowth() {
        let chat = KeeperChat()
        let turn = chat.begin(said: "星巴克 32", at: MockupFixture.now)
        let before = KeeperHomeScroll(chat)
        turn.add(.consent(consent()))
        let after = KeeperHomeScroll(chat)
        #expect(after.isAfter(before))                                           // 页面已经在时多出一块 = 照旧滚
        #expect(after.scrollsOnAppear)
    }
}
