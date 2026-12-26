//
//  SubscribeConsentGateTests.swift
//  financeTests · 下一版 · 订阅前先出同意卡（POST-1.0 第 1.8 条；RULINGS H5-150；待定单 102 / 103，所有者还没答，领班按建议先做）
//
//  没点过联网同意的人点「开始订阅」「有优惠码？」（订阅页）/「开始订阅」「兑换」（设置 › 订阅没订过那一页）：不开苹果的弹层，先摆同意卡，点了「好，可以」才办。
//  这里钉的是能单测的几层（界面那一层见 `S2APaywallUITests` / `S2BSubscriptionUITests`）：
//  ① 闸的决策表（`SubscribeConsentGate.decide`，判据就是设置里那颗开关的 `flip`）；② `PaywallController`：没同意 → 不调服务、调「去出卡」；自己关掉的 → 先记回同意再办；
//  已同意 / 订着 / 恢复购买 → 照旧；没接线的控制器读真的存储、也是关着的；③ 订阅页收起的新一档 `PaywallExit.askedConsent`；④ 同意卡上记的那一笔（`then`）；
//  ⑤ `KeeperConversation.answerConsent`：带 `then` 的卡点「好」设一次性纸条、订阅页回来后清掉，点「先不用」不设；⑥ 一次性纸条只取得到一次。
//  订阅用契约里的假实现（`ScriptedSubscriptionService`），联网同意用自己的一格（`ConsentBox`）；⛔ 不碰 StoreKit。只有 ② 里「没接线」那一条碰真的同意存储，用完清回去。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct SubscribeConsentGateTests {

    typealias Gate = SubscribeConsentGate

    // MARK: 世界

    /// 联网同意那一格（⛔ 不碰 `AssistantConsentStore`）；`recordConsent` = 把同意记回去，记一笔数。
    @MainActor
    final class ConsentBox {
        var value: AssistantConsent
        var switchedOff: Bool
        private(set) var recorded = 0

        init(_ value: AssistantConsent, switchedOff: Bool = false) {
            self.value = value
            self.switchedOff = switchedOff
        }

        var hooks: Gate.Hooks {
            Gate.Hooks(consent: { self.value }, switchedOff: { self.switchedOff },
                       recordConsent: { self.value = .granted; self.recorded += 1 })
        }
    }

    /// 订阅页的控制器 + 假订阅 + 自己的中心 + 收起时记一笔。
    @MainActor
    final class GateRig {
        let fake: ScriptedSubscriptionService
        let center: SubscriptionCenter
        let controller: PaywallController
        let box: ConsentBox
        var exits: [PaywallExit] = []

        init(_ consent: AssistantConsent, switchedOff: Bool = false, fixture: SubscriptionFixture = .never, source: PaywallSource = .onboarding) {
            box = ConsentBox(consent, switchedOff: switchedOff)
            fake = ScriptedSubscriptionService(fixture)
            fake.clock = { MockupFixture.date(2026, 11, 1, 9, 41) }
            center = SubscriptionCenter(service: fake)
            controller = PaywallController(center: center, source: source)
            controller.consentGate = box.hooks
            controller.onClose = { [unowned self] in self.exits.append($0) }
        }
    }

    // MARK: ① 决策表

    @Test func decisionTableFollowsTheSettingsSwitch() {
        // 没订阅：已同意 → 照旧办；点过同意、自己关掉的 → 先记回去再办；没答过 / 答过「先不用」→ 先出卡。
        #expect(Gate.decide(consent: .granted, entitled: false, switchedOff: false) == .proceed)
        #expect(Gate.decide(consent: .declined, entitled: false, switchedOff: true) == .recordConsentThenProceed)
        #expect(Gate.decide(consent: .undecided, entitled: false, switchedOff: false) == .askConsent)
        #expect(Gate.decide(consent: .declined, entitled: false, switchedOff: false) == .askConsent)
        // 订着的：不管同意是什么样，一律照旧（不是「开始订阅」那种事）。
        for consent in AssistantConsent.allCases {
            for off in [false, true] {
                #expect(Gate.decide(consent: consent, entitled: true, switchedOff: off) == .proceed)
            }
        }
    }

    @Test func clearToProceedRecordsConsentOnlyForTheSwitchedOffOne() {
        let ask = ConsentBox(.undecided)
        #expect(Gate.clearToProceed(entitled: false, hooks: ask.hooks) == false)
        #expect(ask.recorded == 0)
        #expect(ask.value == .undecided, "出卡之前什么都不记")

        let off = ConsentBox(.declined, switchedOff: true)
        #expect(Gate.clearToProceed(entitled: false, hooks: off.hooks))
        #expect(off.recorded == 1)
        #expect(off.value == .granted, "自己关掉的：同意先记回去")

        let yes = ConsentBox(.granted)
        #expect(Gate.clearToProceed(entitled: false, hooks: yes.hooks))
        #expect(yes.recorded == 0, "已同意：不用再记")
    }

    // MARK: ② 订阅页的控制器

    @Test func unconsentedPurchaseAsksForTheCardAndBuysNothing() async {
        for consent in [AssistantConsent.undecided, .declined] {
            let rig = GateRig(consent)
            await rig.controller.purchase()
            #expect(rig.fake.calls.isEmpty, "没点过同意：不开苹果的弹层、一个动作都不调")
            #expect(rig.exits == [.askedConsent(.purchase)])
            #expect(rig.controller.closed)
            #expect(rig.controller.busy == false)
            #expect(rig.controller.notice == nil)
            #expect(rig.center.snapshot.state == .never, "什么都没买")
            #expect(rig.box.value == consent, "出卡之前同意没被动过")
        }
    }

    @Test func unconsentedRedeemAsksForTheCardAndRedeemsNothing() async {
        let rig = GateRig(.undecided)
        await rig.controller.redeem()
        #expect(rig.fake.calls.isEmpty)
        #expect(rig.exits == [.askedConsent(.redeem)])
        #expect(rig.center.snapshot.state == .never)
    }

    @Test func switchedOffPersonGetsConsentRecordedThenBuysWithoutACard() async {
        let rig = GateRig(.declined, switchedOff: true)
        await rig.controller.purchase()
        #expect(rig.box.recorded == 1, "自己在设置里关掉的：先把同意记回去")
        #expect(rig.box.value == .granted)
        #expect(rig.fake.calls == [.purchase])
        #expect(rig.exits == [.subscribed], "不出卡，直接订上")

        let redeem = GateRig(.declined, switchedOff: true)
        await redeem.controller.redeem()
        #expect(redeem.box.recorded == 1)
        #expect(redeem.fake.calls == [.redeem])
        #expect(redeem.exits.isEmpty, "假实现默认「兑换的弹层关了」：什么都不说、不收起")
    }

    @Test func consentedPersonBuysAndRedeemsAsBefore() async {
        let rig = GateRig(.granted)
        await rig.controller.purchase()
        #expect(rig.box.recorded == 0)
        #expect(rig.fake.calls == [.purchase])
        #expect(rig.exits == [.subscribed])

        let redeem = GateRig(.granted)
        await redeem.controller.redeem()
        #expect(redeem.fake.calls == [.redeem])
        #expect(redeem.box.recorded == 0)
    }

    @Test func restoreAndPriceRefreshAreNeverGated() async {
        let rig = GateRig(.undecided)
        rig.fake.restoreResults = [.notFound]
        await rig.controller.restore()
        #expect(rig.fake.calls == [.restore], "恢复购买不收钱：没点过同意也照旧去恢复")
        #expect(rig.controller.notice == .notFound)
        #expect(rig.exits.isEmpty)
        rig.fake.refreshSnapshot = SubscriptionFixture.never.snapshot
        await rig.controller.refresh()
        #expect(rig.fake.calls == [.restore, .refresh])
        #expect(rig.exits.isEmpty)
    }

    @Test func aSubscriberIsNeverSentToTheCard() async {
        let buy = GateRig(.undecided, fixture: .active, source: .link)
        await buy.controller.purchase()
        #expect(buy.fake.calls == [.purchase], "订着的：照旧调服务，不去出卡")
        #expect(buy.exits.contains(.askedConsent(.purchase)) == false)

        let code = GateRig(.undecided, fixture: .active, source: .link)
        await code.controller.redeem()
        #expect(code.fake.calls == [.redeem])
        #expect(code.exits.isEmpty)
    }

    @Test func startPressesTheSameButtonAsATap() async {
        let consented = GateRig(.granted, source: .consentCard)
        await consented.controller.start(.purchase)
        #expect(consented.fake.calls == [.purchase])
        #expect(consented.exits == [.subscribed])

        let redeem = GateRig(.granted, source: .consentCard)
        await redeem.controller.start(.redeem)
        #expect(redeem.fake.calls == [.redeem])

        // 闸照旧在：还没同意就被「替他按」，也只是去出卡。
        let unconsented = GateRig(.undecided, source: .consentCard)
        await unconsented.controller.start(.redeem)
        #expect(unconsented.fake.calls.isEmpty)
        #expect(unconsented.exits == [.askedConsent(.redeem)])
    }

    @Test func afterAskingForConsentNothingElseRuns() async {
        let rig = GateRig(.undecided)
        await rig.controller.purchase()
        await rig.controller.purchase()
        await rig.controller.redeem()
        await rig.controller.restore()
        #expect(rig.fake.calls.isEmpty, "收起之后钮按了也不办事（同「先不订」）")
        #expect(rig.exits == [.askedConsent(.purchase)], "只收起一次")
    }

    /// 没接线的控制器（没人换 `consentGate`）读的是真的同意存储：没同意 = 关着，点过同意 = 放行。⛔ 用完把存储清回去。
    @Test func aControllerNobodyWiredReadsTheRealStoreAndFailsClosed() async {
        AssistantConsentStore.reset(); SettingsConsentToggle.reset()
        defer { AssistantConsentStore.reset(); SettingsConsentToggle.reset() }

        let fake = ScriptedSubscriptionService(.never)
        let center = SubscriptionCenter(service: fake)
        var exits: [PaywallExit] = []
        let beforeConsent = PaywallController(center: center, source: .link)
        beforeConsent.onClose = { exits.append($0) }
        await beforeConsent.purchase()
        #expect(fake.calls.isEmpty, "没人接线 + 没点过同意：不能漏过去")
        #expect(exits == [.askedConsent(.purchase)])

        AssistantConsentStore.set(.granted, now: MockupFixture.date(2026, 11, 24, 9, 41))
        let afterConsent = PaywallController(center: center, source: .link)
        await afterConsent.purchase()
        #expect(fake.calls == [.purchase], "点过同意之后照旧")
    }

    // MARK: 收起那一档（`PaywallExit.askedConsent`）

    @Test func askedConsentClosesLikeDeclinedThenOffersTheCard() throws {
        let saved = Gate.offerCard
        defer { Gate.offerCard = saved }
        var offered: [StoreAction] = []
        Gate.offerCard = { action, _ in offered.append(action) }

        let shell = try S2APaywallFlowTests.Shell()
        var answers: [Bool] = []
        shell.center.requestPaywall(.consentCard) { answers.append($0) }
        #expect(shell.router.path == [.paywall(.consentCard)])

        shell.close(.askedConsent(.purchase), source: .consentCard)
        #expect(shell.router.path.isEmpty, "订阅页从栈上拿掉")
        #expect(shell.router.overlay == nil, "不打小票")
        #expect(shell.center.paywallRequest == nil, "「该出订阅页了」那一次了结")
        #expect(answers == [false], "没订上")
        #expect(offered == [.purchase], "再摆同意卡，带着原本要做的那件事")
        #expect(shell.said.isEmpty)
    }

    @Test func askedConsentFromTheGuideStillFinishesTheGuideThenOffersTheCard() throws {
        let saved = Gate.offerCard
        defer { Gate.offerCard = saved }
        var offered: [StoreAction] = []
        Gate.offerCard = { action, _ in offered.append(action) }

        let world = try S2APaywallFlowTests.GuideWorld()
        defer { world.tearDown() }
        let center = SubscriptionCenter(service: ScriptedSubscriptionService(.never))
        OnboardingProgress.leaveGuide(router: world.router, context: world.ctx, center: center)
        #expect(world.router.path == [.paywall(.onboarding)])
        #expect(world.router.onboarding == .power, "订阅页收起才算走完")

        PaywallRouting.close(.askedConsent(.redeem), source: .onboarding, router: world.router, context: world.ctx, center: center)
        #expect(world.router.onboarding == nil, "引导照旧完成")
        #expect(world.router.path.isEmpty)
        #expect(StreetSettings.onboardingCompletedAt == S2APaywallFlowTests.nov1)
        #expect(center.paywallRequest == nil)
        #expect(offered == [.redeem])
    }

    // MARK: ④ 同意卡上记的那一笔

    @Test func theCardRemembersWhatToDoAfterwards() throws {
        let router = AppRouter(channel: .street)
        let chat = KeeperChat()
        SettingsConsentToggle.showCard(router: router, chat: chat, onDeviceReady: true, then: .purchase)
        #expect(router.channel == .keeper, "回掌柜频道")
        #expect(router.path.isEmpty, "根页")
        #expect(chat.turns.count == 1, "单开一轮")
        let card = try #require(chat.turns.last?.consentCard)
        #expect(card.then == .purchase)
        #expect(card.decision == nil)
        #expect(card.heldUtterance == nil)

        // 最后一轮已经摆着一张还没答的卡：不再摆第二张；这次带了 then ⇒ 记到那张旧卡上（后点的算数）。
        SettingsConsentToggle.showCard(router: router, chat: chat, onDeviceReady: true, then: .redeem)
        #expect(chat.turns.count == 1)
        #expect(card.then == .redeem)

        // 别处摆的卡一律没有这一笔。
        let other = KeeperChat()
        SettingsConsentToggle.showCard(router: router, chat: other, onDeviceReady: true)
        #expect(other.turns.last?.consentCard?.then == nil)
        #expect(KeeperConsentCardModel(onDeviceReady: true).then == nil)
        #expect(KeeperConsentCardModel(onDeviceReady: true, heldUtterance: "星巴克 32").then == nil)
    }

    /// 默认的 `offerCard` = 回掌柜根页、往 App 里那一份会话流（`KeeperChat.shared`）单开一轮摆同意卡，带着传进来的那件事。⛔ 用完把共享会话流清回去。
    @Test func theDefaultOfferCardPutsTheCardOnTheSharedChat() {
        KeeperChat.shared.reset()
        defer { KeeperChat.shared.reset() }
        let router = AppRouter(channel: .keeper)
        router.push(.settings)
        router.push(.subscription(.manage))
        Gate.offerCard(.redeem, router)
        #expect(router.channel == .keeper)
        #expect(router.path.isEmpty, "设置 › 订阅那一页从栈上拿掉，回到掌柜根页")
        #expect(KeeperChat.shared.turns.last?.consentCard?.then == .redeem)
        #expect(KeeperChat.shared.turns.last?.consentCard?.decision == nil)
    }

    // MARK: ④b 会话流最后一轮已经摆着一张没答的同意卡（用户刚点了「开始订阅」/ 兑码，意图明确）

    private func waitingCard(in chat: KeeperChat, then: StoreAction?, heldUtterance: String? = nil) -> KeeperConsentCardModel {
        let card = KeeperConsentCardModel(onDeviceReady: false, heldUtterance: heldUtterance, then: then)
        chat.begin(said: "", at: MockupFixture.now).add(.consent(card))
        return card
    }

    @Test func aWaitingCardWithoutAThenTakesTheNewOneAndNoSecondCardIsPut() {
        let router = AppRouter(channel: .street)
        let chat = KeeperChat()
        let old = waitingCard(in: chat, then: nil)
        SettingsConsentToggle.showCard(router: router, chat: chat, onDeviceReady: false, then: .purchase)
        #expect(chat.turns.count == 1, "不摆第二张")
        #expect(old.then == .purchase, "旧卡没有 then、这次带了 ⇒ 旧卡记下这次的")
        #expect(old.decision == nil)
        #expect(router.channel == .keeper)
        #expect(router.path.isEmpty)
    }

    @Test func aNilThenFromTheSettingsSwitchLeavesTheWaitingCardAlone() {
        let router = AppRouter(channel: .street)
        let chat = KeeperChat()
        let old = waitingCard(in: chat, then: .redeem)
        SettingsConsentToggle.showCard(router: router, chat: chat, onDeviceReady: false)
        #expect(chat.turns.count == 1)
        #expect(old.then == .redeem, "这次没带 then（设置里的开关那条路）⇒ 不动旧卡")
        let plain = KeeperChat()
        let plainOld = waitingCard(in: plain, then: nil)
        SettingsConsentToggle.showCard(router: router, chat: plain, onDeviceReady: false, then: nil)
        #expect(plain.turns.count == 1)
        #expect(plainOld.then == nil)
    }

    @Test func anAnsweredCardDoesNotTakeTheThenAndANewCardIsPut() {
        let router = AppRouter(channel: .street)
        let chat = KeeperChat()
        let answered = waitingCard(in: chat, then: nil)
        answered.decision = .declined
        SettingsConsentToggle.showCard(router: router, chat: chat, onDeviceReady: false, then: .purchase)
        #expect(chat.turns.count == 2, "答过的卡不算「没答的」：另摆一张新的")
        #expect(answered.then == nil)
        #expect(chat.turns.last?.consentCard?.then == .purchase)
    }

    // MARK: ⑤ 同意卡的两颗钮（`KeeperConversation.answerConsent`）

    /// 假的「订阅页」：记下被叫出来时的一次性纸条；`takes` = 模拟订阅页出现、取走了纸条。
    @MainActor
    final class PaywallSpy {
        var origins: [SubscriptionPaywallOrigin] = []
        var pendingWhenAsked: [StoreAction?] = []
        var takes = false
        var answer = false

        func install(on conversation: KeeperConversation) {
            conversation.paywall = { origin, completion in
                self.origins.append(origin)
                self.pendingWhenAsked.append(PaywallAutoStart.pending)
                if self.takes { _ = PaywallAutoStart.take(for: .consentCard) }
                completion(self.answer)
            }
        }
    }

    private func answerWorld(entitled: Bool = false) throws -> (F5World, PaywallSpy) {
        PaywallAutoStart.pending = nil
        let w = try F5World(consent: .undecided, deviceReady: false)
        w.conversation.entitledReader = { entitled }
        w.conversation.consentRegionWriter = { _ in }
        let spy = PaywallSpy()
        spy.install(on: w.conversation)
        return (w, spy)
    }

    private func putCard(_ w: F5World, then: StoreAction?) -> KeeperConsentCardModel {
        let card = KeeperConsentCardModel(onDeviceReady: false, then: then)
        w.chat.begin(said: "", at: MockupFixture.now).add(.consent(card))
        return card
    }

    @Test func yesOnACardWithAThenSetsTheOneShotMarkerAroundThePaywall() async throws {
        defer { PaywallAutoStart.pending = nil }
        for then in [StoreAction.purchase, .redeem] {
            let (w, spy) = try answerWorld()
            let card = putCard(w, then: then)
            await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
            #expect(w.consent.value == .granted)
            #expect(card.decision == .granted)
            #expect(spy.origins == [.consentCard])
            #expect(spy.pendingWhenAsked == [Optional(then)], "订阅页出来之前纸条已经设好")
            #expect(PaywallAutoStart.pending == nil, "订阅页回来之后（没取走也）清掉")
        }
    }

    @Test func aWaitingCardThatTookTheThenSetsTheMarkerWhenAnswered() async throws {
        defer { PaywallAutoStart.pending = nil }
        let (w, spy) = try answerWorld()
        let card = putCard(w, then: nil)                                   // 旧卡：先摆着、没带 then
        SettingsConsentToggle.showCard(router: w.router, chat: w.chat, onDeviceReady: false, then: .purchase)
        #expect(card.then == .purchase)
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        #expect(spy.pendingWhenAsked == [Optional(StoreAction.purchase)], "旧卡答「好，可以」：纸条照设")
        #expect(PaywallAutoStart.pending == nil)

        // 答「先不用」：旧卡上记着的 then 也不起作用。
        let (w2, spy2) = try answerWorld()
        let card2 = putCard(w2, then: nil)
        SettingsConsentToggle.showCard(router: w2.router, chat: w2.chat, onDeviceReady: false, then: .redeem)
        await w2.conversation.answerConsent(card2, granted: false, router: w2.router, context: w2.context)
        #expect(spy2.origins.isEmpty)
        #expect(PaywallAutoStart.pending == nil)
    }

    /// 旧卡押着一句话（第一次用掌柜时说的）：点「好，可以」之后顺序照旧 —— 先出订阅页、替他按；订上了，再接着办那一句（走云端，摆出草稿卡）。
    @Test func aWaitingCardHoldingASentenceStillRunsItAfterThePaywallSubscribes() async throws {
        PaywallAutoStart.pending = nil
        defer { PaywallAutoStart.pending = nil }
        let w = try F5World(consent: .undecided, deviceReady: false, steps: [f5StarbucksPropose()])
        var entitled = false
        w.conversation.entitledReader = { entitled }
        w.conversation.consentRegionWriter = { _ in }
        var pendingWhenAsked: [StoreAction?] = []
        w.conversation.paywall = { _, completion in
            pendingWhenAsked.append(PaywallAutoStart.pending)
            entitled = true                                                // 订阅页上自动订上了
            completion(true)
        }
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard, "前提：第一次用掌柜先摆同意卡、押着那一句")
        #expect(card.heldUtterance == "星巴克 32")
        #expect(card.then == nil)
        SettingsConsentToggle.showCard(router: w.router, chat: w.chat, onDeviceReady: false, then: .purchase)
        #expect(w.chat.turns.count == 1, "不摆第二张")
        #expect(card.then == .purchase)
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        #expect(pendingWhenAsked == [Optional(StoreAction.purchase)], "订阅页出来之前纸条已经设好")
        #expect(PaywallAutoStart.pending == nil)
        #expect(turn.draftCard?.draft.amount == 32, "订上了才接着办押着的那一句")
        #expect(w.chat.turns.count == 1, "还是那一轮")
    }

    @Test func theMarkerIsClearedAfterThePaywallComesBackWhoeverTookIt() async throws {
        defer { PaywallAutoStart.pending = nil }
        let (w, spy) = try answerWorld()
        spy.takes = true                                                  // 订阅页出来之后取走了
        let card = putCard(w, then: .purchase)
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        #expect(spy.pendingWhenAsked == [Optional(StoreAction.purchase)])
        #expect(PaywallAutoStart.pending == nil)

        // 订上了也一样清掉。
        let (w2, spy2) = try answerWorld()
        spy2.answer = true
        let card2 = putCard(w2, then: .redeem)
        await w2.conversation.answerConsent(card2, granted: true, router: w2.router, context: w2.context)
        #expect(spy2.pendingWhenAsked == [Optional(StoreAction.redeem)])
        #expect(PaywallAutoStart.pending == nil)
    }

    @Test func noThenMeansNoMarkerAndOldBehaviour() async throws {
        defer { PaywallAutoStart.pending = nil }
        let (w, spy) = try answerWorld()
        let card = putCard(w, then: nil)
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        #expect(spy.origins == [.consentCard], "没订阅：照旧出订阅页")
        #expect(spy.pendingWhenAsked == [nil], "没有 then 的卡：不设纸条（订阅页出来不替他按任何钮）")
        #expect(PaywallAutoStart.pending == nil)
        #expect(w.consent.value == .granted)
    }

    @Test func notNowSetsNothingAndPaysNothing() async throws {
        defer { PaywallAutoStart.pending = nil }
        let (w, spy) = try answerWorld()
        let card = putCard(w, then: .purchase)
        await w.conversation.answerConsent(card, granted: false, router: w.router, context: w.context)
        #expect(w.consent.value == .declined)
        #expect(card.decision == .declined)
        #expect(spy.origins.isEmpty, "「先不用」：不出订阅页")
        #expect(PaywallAutoStart.pending == nil, "什么都不设")
    }

    @Test func aSubscriberAnsweringYesDoesNotGetAMarker() async throws {
        defer { PaywallAutoStart.pending = nil }
        let (w, spy) = try answerWorld(entitled: true)
        let card = putCard(w, then: .purchase)
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        #expect(w.consent.value == .granted)
        #expect(spy.origins.isEmpty, "订着的：不出订阅页")
        #expect(PaywallAutoStart.pending == nil, "也就没有要替他按的钮")
    }

    // MARK: ⑥ 一次性纸条

    @Test func theMarkerCanBeTakenOnlyOnceAndOnlyByThePageFromTheConsentCard() {
        PaywallAutoStart.pending = .redeem
        defer { PaywallAutoStart.pending = nil }
        #expect(PaywallAutoStart.take(for: .link) == nil)
        #expect(PaywallAutoStart.take(for: .onboarding) == nil)
        #expect(PaywallAutoStart.take(for: .settingsToggle) == nil)
        #expect(PaywallAutoStart.pending == .redeem, "别的来路的订阅页取不走")
        #expect(PaywallAutoStart.take(for: .consentCard) == .redeem)
        #expect(PaywallAutoStart.take(for: .consentCard) == nil, "取了就清：同一张页的视图再建一次也取不到第二次")
        #expect(PaywallAutoStart.pending == nil)
    }

    // MARK: 整条路在单测里走一遍（没同意 → 出卡 → 好 → 订阅页替他按 → 订上）

    @Test func theWholeRoadWithoutTheCardChrome() async throws {
        defer { PaywallAutoStart.pending = nil }
        let saved = Gate.offerCard
        defer { Gate.offerCard = saved }
        var offered: [StoreAction] = []
        Gate.offerCard = { action, _ in offered.append(action) }

        // 1) 订阅页上点「开始订阅」：没点过同意 ⇒ 收起、去出卡。
        let first = GateRig(.undecided, source: .onboarding)
        let shell = try S2APaywallFlowTests.Shell()
        first.controller.onClose = { exit in
            shell.close(exit, source: .onboarding)
        }
        await first.controller.purchase()
        #expect(first.fake.calls.isEmpty)
        #expect(offered == [.purchase])

        // 2) 同意卡上点「好，可以」：设一次性纸条 → 出订阅页。
        let (w, spy) = try answerWorld()
        spy.takes = false
        let card = putCard(w, then: offered[0])
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        #expect(spy.pendingWhenAsked == [Optional(StoreAction.purchase)])
        #expect(w.consent.value == .granted)

        // 3) 订阅页（来路 = 同意卡）出现：取走纸条、替他按那颗钮；这时已同意 ⇒ 闸放行 ⇒ 订上了。
        PaywallAutoStart.pending = offered[0]
        let second = GateRig(.granted, source: .consentCard)
        let auto = PaywallAutoStart.take(for: .consentCard)
        #expect(auto == .purchase)
        let action = try #require(auto)
        await second.controller.start(action)
        #expect(second.fake.calls == [.purchase])
        #expect(second.exits == [.subscribed])
        #expect(second.center.snapshot.state == .trial)
    }

    // MARK: 启动参数（界面测试用）

    @Test func parsesTheConsentLaunchArgument() {
        let granted = V7LaunchOptions.parse(["x", "-v7Fixture", "mockup", "-v7Consent", "Granted"])
        #expect(granted.consent == "granted")
        #expect(V7LaunchOptions.parse(["x", "-v7Fixture", "mockup"]).consent == nil)
        #expect(V7LaunchOptions.parse(["x", "-v7Consent", "-v7Lang", "zh"]).consent == nil, "后面紧跟另一个 -v7 参数 = 没给值")
    }
}
