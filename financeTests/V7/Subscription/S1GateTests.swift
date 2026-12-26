//
//  S1GateTests.swift
//  financeTests · v7 第三轮 · 单元 S1 —— 门：同意了联网 **且** 订阅着才联网（RULINGS F8-32、35、36）
//
//  「对抗验伪要盯落点」：每一条都断言这一句最后去了哪（云端 / 端侧 / 只有规则）、有没有一个字节出设备、会话流里摆的是什么。
//  · 同意 × 订阅的四种组合各走哪条路；同意了但没订阅 = 与「没同意」同一套落点。
//  · 同意之后发现没订阅 ⇒ 发「该出订阅页了」，订阅页收起之后才接着办押着的那句（订上了走云端，「先不订」走端侧）。
//  · 已经同意过、只差订阅的人点「让掌柜联网」：不再摆同意卡，直接出订阅页。
//  · 订阅中途没了：正在办的那句当场停，落的那句话照实说是订阅停了；卡照样能按。
//  · 设置里的联网开关、`get_settings` 的 `keeper_online`、关于页那两句：判据都是「同意了且订阅着」。
//  ⛔ 不碰 App 里那一份订阅的状态之外的全局：要动 `SubscriptionCenter.shared` 的那几条用完都换回去。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct S1GateTests {

    /// 夹具里订阅那一格 + 「该出订阅页了」的记录。
    @MainActor
    final class Sub {
        var entitled: Bool
        /// 订阅页收起时回什么（true = 订上了）。nil = 订阅页一直开着（不回）。
        var paywallAnswer: Bool?
        var requests: [SubscriptionPaywallOrigin] = []
        var pending: [@MainActor (Bool) -> Void] = []
        init(_ entitled: Bool, paywallAnswer: Bool? = false) {
            self.entitled = entitled
            self.paywallAnswer = paywallAnswer
        }
    }

    private func world(consent: AssistantConsent, entitled: Bool, deviceReady: Bool = true, paywallAnswer: Bool? = false,
                       steps: [ScriptedAssistantTransport.Step] = [], cloud: (any KeeperCloudModelPort)? = nil) throws -> (F5World, Sub) {
        let w = try F5World(consent: consent, deviceReady: deviceReady, steps: steps, cloud: cloud)
        let sub = Sub(entitled, paywallAnswer: paywallAnswer)
        w.conversation.entitledReader = { sub.entitled }
        w.conversation.paywall = { origin, completion in
            sub.requests.append(origin)
            if sub.entitled { completion(true); return }
            guard let answer = sub.paywallAnswer else { sub.pending.append(completion); return }
            if answer { sub.entitled = true }
            completion(answer)
        }
        return (w, sub)
    }

    // MARK: - 四种组合

    @Test func brainTableConsentTimesSubscription() {
        typealias P = AssistantBrainPolicy
        // 同意 + 订着 ⇒ 云端；其余三种都不联网（有端侧用端侧，没有就只剩规则）。
        #expect(P.brain(consent: .granted, entitled: true, onDeviceReady: true) == .cloud)
        #expect(P.brain(consent: .granted, entitled: true, onDeviceReady: false) == .cloud)
        #expect(P.brain(consent: .granted, entitled: false, onDeviceReady: true) == .onDevice)
        #expect(P.brain(consent: .granted, entitled: false, onDeviceReady: false) == .rulesOnly)
        #expect(P.brain(consent: .declined, entitled: true, onDeviceReady: true) == .onDevice)
        #expect(P.brain(consent: .declined, entitled: true, onDeviceReady: false) == .rulesOnly)
        #expect(P.brain(consent: .declined, entitled: false, onDeviceReady: true) == .onDevice)
        #expect(P.brain(consent: .undecided, entitled: true, onDeviceReady: true) == .onDevice)
        #expect(P.cloudAllowed(consent: .granted, entitled: true))
        #expect(P.cloudAllowed(consent: .granted, entitled: false) == false)
        #expect(P.cloudAllowed(consent: .declined, entitled: true) == false)
        #expect(P.cloudAllowed(consent: .undecided, entitled: true) == false)
    }

    @Test func consentedAndSubscribedGoesToTheCloud() async throws {
        // 第四轮 W14（RULINGS H4-104）：联网时不再先发抽取、由引擎出草稿；第一发就是工具循环，卡由 `propose_receipt` 摆（停着等按，所以用 `submitOnly`）。
        let (w, _) = try world(consent: .granted, entitled: true, steps: [f5StarbucksPropose()])
        #expect(w.conversation.brain == .cloud)
        let turn = await w.submitOnly("星巴克 32")
        #expect(turn.draftCard?.draft.amount == 32)
        #expect(w.transport.requests.map(\.route) == [.tools])
        #expect(w.device.calls.isEmpty)
    }

    @Test func consentedButNotSubscribedStaysOnTheDevice() async throws {
        // 有端侧：端侧办成，一个请求都没发。
        let (w, sub) = try world(consent: .granted, entitled: false, steps: [f5StarbucksLog()])
        #expect(w.conversation.brain == .onDevice)
        let turn = await w.say("星巴克 32")
        #expect(turn.draftCard?.draft.amount == 32)
        #expect(w.transport.requests.isEmpty)
        #expect(w.device.calls.contains { $0.hasPrefix("route:") })
        #expect(sub.requests.isEmpty)                                     // 平常说一句话不弹订阅页
        // 没有端侧：只剩规则；规则办不了的 = 「这句要联网才答得了。」+「让掌柜联网」（与「没同意」同一套落点）。
        let (w2, _) = try world(consent: .granted, entitled: false, deviceReady: false, steps: [f5StarbucksLog()])
        #expect(w2.conversation.brain == .rulesOnly)
        let turn2 = await w2.say("星巴克 32")
        #expect(turn2.say?.text == AssistantConsentCopy.needsCloud("zh-Hans"))
        #expect(turn2.needsCloudBlock != nil)
        #expect(w2.transport.requests.isEmpty)
        // 对照：没同意时落点一模一样。
        let (w3, _) = try world(consent: .declined, entitled: false, deviceReady: false)
        let turn3 = await w3.say("星巴克 32")
        #expect(turn3.say?.text == turn2.say?.text)
        #expect(turn3.blockNames == turn2.blockNames)
    }

    @Test func subscribedButNotConsentedStaysOnTheDevice() async throws {
        let (w, sub) = try world(consent: .declined, entitled: true, steps: [f5StarbucksLog()])
        #expect(w.conversation.brain == .onDevice)
        let turn = await w.say("星巴克 32")
        #expect(turn.draftCard?.draft.amount == 32)
        #expect(w.transport.requests.isEmpty)
        #expect(sub.requests.isEmpty)
    }

    // MARK: - 同意卡的「好，可以」之后（F8-35）

    @Test func agreeingWithoutASubscriptionOpensThePaywallThenSubscribingGoesToTheCloud() async throws {
        let (w, sub) = try world(consent: .undecided, entitled: false, paywallAnswer: true, steps: [f5StarbucksPropose()])
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard)
        #expect(sub.requests.isEmpty)                                     // 先出同意卡，还没到订阅页
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)   // W14：卡由工具摆、停着等按，不 `settle`
        #expect(w.consent.value == .granted)
        #expect(sub.requests == [.consentCard])                           // 同意了、没订阅 ⇒ 该出订阅页了
        #expect(turn.draftCard?.draft.amount == 32)
        #expect(w.transport.requests.map(\.route) == [.tools])          // 两样都过才真的联网
        #expect(w.device.calls.isEmpty)
        #expect(w.chat.turns.count == 1)
    }

    @Test func agreeingThenNotSubscribingFinishesOnTheDevice() async throws {
        // 订阅页上按了「先不订」：押着的那句用手机自带的办；同意留着（不因为没订就撤掉）。
        let (w, sub) = try world(consent: .undecided, entitled: false, paywallAnswer: false, steps: [f5StarbucksLog()])
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard)
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        await w.settle()
        #expect(sub.requests == [.consentCard])
        #expect(w.consent.value == .granted)
        #expect(turn.draftCard?.draft.amount == 32)
        #expect(w.transport.requests.isEmpty)                             // 一个字节都没出设备
        #expect(w.device.calls.contains { $0.hasPrefix("route:") })
    }

    @Test func theHeldSentenceWaitsWhileThePaywallIsOpen() async throws {
        let (w, sub) = try world(consent: .undecided, entitled: false, paywallAnswer: nil, steps: [f5StarbucksPropose()])
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard)
        let answering = Task { @MainActor in
            await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        }
        for _ in 0..<20 where sub.pending.isEmpty { await Task.yield() }
        #expect(sub.pending.count == 1)                                   // 订阅页开着
        #expect(turn.draftCard == nil)                                    // 那句话还押着，没办
        #expect(w.transport.requests.isEmpty)
        #expect(w.device.calls.isEmpty)
        // 订上了，订阅页收起。
        sub.entitled = true
        sub.pending.removeFirst()(true)
        await answering.value                                            // W14：卡由工具摆、停着等按，不 `settle`
        #expect(turn.draftCard?.draft.amount == 32)
        #expect(w.transport.requests.map(\.route) == [.tools])
    }

    @Test func alreadySubscribedPeopleNeverSeeThePaywall() async throws {
        let (w, sub) = try world(consent: .undecided, entitled: true, steps: [f5StarbucksPropose()])
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard)
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)   // W14：卡由工具摆、停着等按，不 `settle`
        #expect(sub.requests.isEmpty)
        #expect(w.transport.requests.map(\.route) == [.tools])
        // 「先不用」也不出订阅页。
        let (w2, sub2) = try world(consent: .undecided, entitled: false)
        let turn2 = await w2.say("星巴克 32")
        await w2.conversation.answerConsent(try #require(turn2.consentCard), granted: false, router: w2.router, context: w2.context)
        await w2.settle()
        #expect(sub2.requests.isEmpty)
        #expect(w2.transport.requests.isEmpty)
    }

    // MARK: - 「让掌柜联网」

    @Test func letTheKeeperGoOnlineShowsTheCardFirstThenThePaywall() async throws {
        // 没同意、没订阅、没有端侧：先同意卡，同意了再订阅页，订上了那一句接着办成。
        let (w, sub) = try world(consent: .declined, entitled: false, deviceReady: false, paywallAnswer: true, steps: [f5StarbucksPropose()])
        let turn = await w.say("星巴克 32")
        #expect(turn.needsCloudBlock != nil)
        w.actions.perform(.consent)
        let card = try #require(turn.consentCard)
        #expect(sub.requests.isEmpty)
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)   // W14：卡由工具摆、停着等按，不 `settle`
        #expect(sub.requests == [.consentCard])
        #expect(turn.draftCard?.draft.amount == 32)
        #expect(w.transport.requests.map(\.route) == [.tools])
    }

    @Test func reofferedCardThenNoSubscriptionLeavesTheSentenceAsItWas() async throws {
        let (w, sub) = try world(consent: .declined, entitled: false, deviceReady: false, paywallAnswer: false, steps: [f5StarbucksLog()])
        let turn = await w.say("星巴克 32")
        w.actions.perform(.consent)
        let card = try #require(turn.consentCard)
        await w.conversation.answerConsent(card, granted: true, router: w.router, context: w.context)
        await w.settle()
        #expect(sub.requests == [.consentCard])
        #expect(turn.draftCard == nil)                                    // 没订上：照旧办不了，不重办
        #expect(w.transport.requests.isEmpty)
        #expect(w.device.calls.isEmpty)
    }

    @Test func alreadyConsentedGoesStraightToThePaywall() async throws {
        // 同意过、只差订阅：点「让掌柜联网」不再摆同意卡（同意只问一次），直接出订阅页；订上了那一句在同一轮上接着办。
        let (w, sub) = try world(consent: .granted, entitled: false, deviceReady: false, paywallAnswer: true, steps: [f5StarbucksPropose()])
        let turn = await w.say("星巴克 32")
        #expect(turn.needsCloudBlock != nil)
        w.actions.perform(.consent)
        for _ in 0..<500 where turn.draftCard == nil { await Task.yield() }   // W14：卡由工具摆、停着等按，不 `settle`（会一直等）
        #expect(sub.requests == [.consentCard])
        #expect(turn.consentCard == nil)                                  // 没有同意卡
        #expect(turn.needsCloudBlock == nil)
        #expect(turn.draftCard?.draft.amount == 32)
        #expect(w.transport.requests.map(\.route) == [.tools])
        #expect(w.chat.turns.count == 1)
        // 订阅页上没订：什么都不变，那颗钮还在。
        let (w2, sub2) = try world(consent: .granted, entitled: false, deviceReady: false, paywallAnswer: false)
        let turn2 = await w2.say("星巴克 32")
        w2.actions.perform(.consent)
        await w2.settle()
        #expect(sub2.requests == [.consentCard])
        #expect(turn2.needsCloudBlock != nil)
        #expect(turn2.consentCard == nil)
        #expect(w2.transport.requests.isEmpty)
        // 已经订着又同意了：那颗钮本来就不会出现；真按到了也不出订阅页。
        let (w3, sub3) = try world(consent: .granted, entitled: true)
        w3.conversation.offerConsent(router: w3.router, context: w3.context)
        #expect(sub3.requests.isEmpty)
        #expect(w3.chat.turns.isEmpty)
    }

    // MARK: - 订阅中途没了（F8-36；契约 §6 最后一行）

    @Test func lapsingWhileParkedStopsTheTurnAndSaysSo() async throws {
        let propose = ScriptedAssistantTransport.toolUse([(id: "p1", name: "propose_receipt",
                                                           input: ["amount": .number(4.6), "merchant": "Pret", "shop": "咖啡"])])
        let (w, sub) = try world(consent: .granted, entitled: true,
                                 steps: [propose, ScriptedAssistantTransport.text("不该发出去。")], cloud: F5SpyModel(route: .outOfScope))
        w.conversation.subscriptionChanged()                              // 记下「现在订着」
        let turn = await w.submitOnly("早上那杯拿铁 4.6 帮我记上")
        let card = try #require(turn.draftCard)
        sub.entitled = false                                              // 订阅到期了
        w.conversation.subscriptionChanged()
        await w.settle()
        #expect(w.transport.requests.count == 1, "订阅停了之后又发了请求")
        #expect(turn.say?.text == KeeperConversationCopy.lapsed(hasPendingCard: true, "zh-Hans"))
        #expect(turn.hasRetry == false)
        #expect(card.state == .pending)
        w.actions.approve(card.previewID)                                 // 卡照样能按（写库不需要联网）
        await w.settle()
        #expect(card.state == .applied)
        #expect(w.transport.requests.count == 1)
        // 下一句：不联网了。
        let next = await w.say("星巴克 32")
        #expect(next.draftCard?.draft.amount == 32)
        #expect(w.transport.requests.count == 1)
        // 没变就不动手；重新订上 ⇒ 工具循环新开一段。
        let segment = w.conversation.toolLoop.conversationID
        w.conversation.subscriptionChanged()
        #expect(w.conversation.toolLoop.conversationID == segment)
        sub.entitled = true
        w.conversation.subscriptionChanged()
        #expect(w.conversation.toolLoop.conversationID != segment)
    }

    @Test func lapsedCopyIsHonestAndStraightQuoted() {
        for lang in ["zh-Hans", "en"] {
            for pending in [false, true] {
                let line = KeeperConversationCopy.lapsed(hasPendingCard: pending, lang)
                #expect(line != KeeperConversationCopy.withdrawn(hasPendingCard: pending, lang))
                #expect(line == ST.straightQuotes(line))
            }
        }
        #expect(KeeperConversationCopy.lapsed(hasPendingCard: false, "zh-Hans") == "订阅停了，掌柜联网也停了；这一句停在这儿，没有再往外发。")
    }

    @Test func conversationFollowsTheSharedCenter() async throws {
        // 默认读 App 里那一份：换成没订的假实现，下一句就不联网；换回来又联网。
        let shared = SubscriptionCenter.shared
        let original = shared.service
        defer { shared.install(original) }
        let w = try F5World(consent: .granted, steps: [f5StarbucksLog(), f5StarbucksLog()])
        #expect(w.conversation.brain == .cloud)                           // 单测宿主默认「订阅中」
        shared.install(ScriptedSubscriptionService(.expired))
        #expect(SubscriptionGate.cloudEntitled == false)
        #expect(w.conversation.brain == .onDevice)
        shared.install(ScriptedSubscriptionService(.grace))               // 宽限期照常能用
        #expect(w.conversation.brain == .cloud)
        shared.install(ScriptedSubscriptionService(.retry))               // 过了宽限期：停
        #expect(w.conversation.brain == .onDevice)
        shared.install(ScriptedSubscriptionService(.cancelled))           // 已取消还没到期：能用
        #expect(w.conversation.brain == .cloud)
    }

    @Test func headlessEntryTakesTheSubscriptionAsAnArgument() async throws {
        // 不经界面的入口：订没订着是这一趟的参数（默认订着），不读 App 里那一份；没订 ⇒ 不联网。
        MockupFixture.apply(settings: ())
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: "zh-Hans")
        // W14（RULINGS H4-104）：联网时第一发就是工具循环，卡由 `propose_receipt` 摆；没按，收尾时那一发回 awaiting_user，模型再说一句。
        let online = ScriptedAssistantTransport([f5StarbucksPropose(), ScriptedAssistantTransport.text("摆好了。")])
        let a = await KeeperHeadless.run("星巴克 32", transport: online, deviceModel: RulesOnlyKeeperModel(),
                                         actions: SpyKeeperActions(), context: context, now: MockupFixture.now, lang: "zh-Hans")
        #expect(a.blocks == ["draft"])
        #expect(online.requests.isEmpty == false)
        #expect(online.requests.allSatisfy { $0.route == .tools })
        let offline = ScriptedAssistantTransport([f5StarbucksLog()])
        let b = await KeeperHeadless.run("星巴克 32", subscribed: false, onDeviceReady: false, transport: offline,
                                         deviceModel: RulesOnlyKeeperModel(), actions: SpyKeeperActions(),
                                         context: context, now: MockupFixture.now, lang: "zh-Hans")
        #expect(offline.requests.isEmpty)
        #expect(b.say == AssistantConsentCopy.needsCloud("zh-Hans"))
    }

    // MARK: - 设置里的联网开关、照实说话的两处

    /// RULINGS F8-35 / F9-61、新稿 145 的五种状态（S4）：拨开关之后做什么。
    @Test func settingsToggleFlipTable() {
        typealias T = SettingsConsentToggle
        // 没点过同意：先同意卡（没订的人卡上多一行价钱；订着的同意之后不再出订阅页）。
        #expect(T.flip(to: true, consent: .undecided, entitled: false) == .consentCard)
        #expect(T.flip(to: true, consent: .declined, entitled: false) == .consentCard)    // 卡上点过「先不用」不算同意过
        #expect(T.flip(to: true, consent: .undecided, entitled: true) == .consentCard)
        // 点过同意、没订：直接订阅页，不再问同意。
        #expect(T.flip(to: true, consent: .granted, entitled: false) == .paywall)
        #expect(T.flip(to: true, consent: .granted, entitled: true) == .none)
        // 订着 · 自己关掉的：直接打开，不再问同意；没订了、自己关掉过的：同意照旧算数，去订阅页。
        #expect(T.flip(to: true, consent: .declined, entitled: true, switchedOff: true) == .grant)
        #expect(T.flip(to: true, consent: .declined, entitled: false, switchedOff: true) == .grantAndPaywall)
        // 往关拨：只有真的在联网时有事做（撤回、记下是自己关掉的）。
        #expect(T.flip(to: false, consent: .granted, entitled: true) == .revoke)
        #expect(T.flip(to: false, consent: .granted, entitled: false) == .none)            // 显示成关的那一种：没有「撤回」
        #expect(T.flip(to: false, consent: .declined, entitled: true) == .none)
        #expect(T.flip(to: false, consent: .declined, entitled: true, switchedOff: true) == .none)
    }

    /// 「自己关掉的」只认设置页拨到关的那一下、而且之后答复没再变过（同意卡上点「先不用」不算）。
    @Test func settingsToggleRemembersItWasSwitchedOffByYou() throws {
        let container = try SharedModelContainer.makeInMemoryContainer()
        let ctx = ModelContext(container)
        let router = AppRouter(channel: .keeper)
        AssistantConsentStore.reset(); SettingsConsentToggle.reset(); StreetEvents.reset()
        let originalPaywall = SettingsConsentToggle.paywall, originalCard = SettingsConsentToggle.offerCard
        defer {
            AssistantConsentStore.reset(); SettingsConsentToggle.reset(); StreetEvents.reset()
            SettingsConsentToggle.paywall = originalPaywall; SettingsConsentToggle.offerCard = originalCard
        }
        var asked: [SubscriptionPaywallOrigin] = []
        var cards = 0
        SettingsConsentToggle.paywall = { asked.append($0) }
        SettingsConsentToggle.offerCard = { _ in cards += 1 }
        let t0 = MockupFixture.date(2026, 11, 24, 9, 0)
        AssistantConsentStore.set(.granted, now: t0)
        #expect(SettingsConsentToggle.switchedOff == false)
        // 开着 → 拨到关：撤回、记下是自己关掉的。
        #expect(SettingsConsentToggle.handleFlip(to: false, entitled: true, router: router, context: ctx,
                                                 now: MockupFixture.date(2026, 11, 24, 9, 5)) == .revoke)
        #expect(AssistantConsentStore.current == .declined)
        #expect(SettingsConsentToggle.switchedOff)
        #expect(SubscriptionConsentCopy.state(consent: .declined, switchedOff: SettingsConsentToggle.switchedOff, entitled: true) == .switchedOff)
        // 订着 · 自己关掉的 → 拨到开：直接打开，不摆同意卡、不出订阅页。
        #expect(SettingsConsentToggle.handleFlip(to: true, entitled: true, router: router, context: ctx,
                                                 now: MockupFixture.date(2026, 11, 24, 9, 10)) == .grant)
        #expect(AssistantConsentStore.current == .granted)
        #expect((cards, asked.count) == (0, 0))
        // 再关一次，然后没订了：拨到开 = 同意记回去 + 订阅页（不摆同意卡）。
        _ = SettingsConsentToggle.handleFlip(to: false, entitled: true, router: router, context: ctx, now: MockupFixture.date(2026, 11, 24, 9, 15))
        #expect(SettingsConsentToggle.handleFlip(to: true, entitled: false, router: router, context: ctx,
                                                 now: MockupFixture.date(2026, 11, 24, 9, 20)) == .grantAndPaywall)
        #expect(AssistantConsentStore.current == .granted)
        #expect(asked == [.settingsToggle])
        #expect(cards == 0)
        // 自己关掉之后又在同意卡上点了「先不用」：不算自己关掉的了（答复的时刻变了）。
        _ = SettingsConsentToggle.handleFlip(to: false, entitled: true, router: router, context: ctx, now: MockupFixture.date(2026, 11, 24, 9, 25))
        #expect(SettingsConsentToggle.switchedOff)
        AssistantConsentStore.set(.declined, now: MockupFixture.date(2026, 11, 24, 9, 30))
        #expect(SettingsConsentToggle.switchedOff == false)
        #expect(SettingsConsentToggle.handleFlip(to: true, entitled: true, router: router, context: ctx) == .consentCard)
        #expect(cards == 1)
    }

    @Test func settingsToggleOpensTheCardOrThePaywallAndOnlyRevokesWhenOnline() throws {
        let container = try SharedModelContainer.makeInMemoryContainer()
        let ctx = ModelContext(container)
        let router = AppRouter(channel: .keeper)
        AssistantConsentStore.reset()
        StreetEvents.reset()
        let originalPaywall = SettingsConsentToggle.paywall, originalCard = SettingsConsentToggle.offerCard
        defer {
            AssistantConsentStore.reset(); SettingsConsentToggle.reset(); StreetEvents.reset()
            SettingsConsentToggle.paywall = originalPaywall; SettingsConsentToggle.offerCard = originalCard
        }
        var asked: [SubscriptionPaywallOrigin] = []
        var cards = 0
        SettingsConsentToggle.paywall = { asked.append($0) }
        SettingsConsentToggle.offerCard = { _ in cards += 1 }
        // 没同意过往开拨：同意卡一次、订阅页零次（订阅页由同意卡的「好，可以」那一头再出），同意也还没记。
        #expect(SettingsConsentToggle.handleFlip(to: true, entitled: false, router: router, context: ctx) == .consentCard)
        #expect((cards, asked.count) == (1, 0))
        #expect(AssistantConsentStore.current == .undecided)
        // 同意过、没订阅（开关显示成关）：往开拨 / 点这一行 = 订阅页一次，不再摆同意卡。
        AssistantConsentStore.set(.granted, now: MockupFixture.now)
        #expect(SettingsConsentToggle.handleFlip(to: true, entitled: false, router: router, context: ctx) == .paywall)
        #expect(asked == [.settingsToggle])
        #expect(cards == 1)
        // 这时开关本来就显示成关：往关拨什么都不做（没有撤回同意的入口 —— S4-NOTES「存疑」）。
        #expect(SettingsConsentToggle.handleFlip(to: false, entitled: false, router: router, context: ctx) == .none)
        #expect(AssistantConsentStore.current == .granted)
        // 真的在联网时拨到关 = 撤回同意（现状）。
        #expect(SettingsConsentToggle.handleFlip(to: false, entitled: true, router: router, context: ctx) == .revoke)
        #expect(AssistantConsentStore.current == .declined)
        #expect(asked.count == 1)
    }

    @Test func settingsToggleCardLandsInTheKeeperChannelOnce() throws {
        // 默认的摆卡：回掌柜频道的根页、会话流里单开一轮（没有「你」那一条）摆一张同意卡；还没答就不摆第二张。
        let router = AppRouter(channel: .keeper)
        router.push(.settings)
        let chat = KeeperChat()
        SettingsConsentToggle.showCard(router: router, chat: chat, onDeviceReady: true)
        #expect(router.channel == .keeper)
        #expect(router.path.isEmpty)
        #expect(chat.turns.count == 1)
        #expect(chat.turns.first?.said == "")
        guard case .consent(let card)? = chat.turns.first?.blocks.first else {
            Issue.record("应摆一张同意卡")
            return
        }
        #expect(card.heldUtterance == nil)
        router.push(.settings)
        SettingsConsentToggle.showCard(router: router, chat: chat, onDeviceReady: true)
        #expect(chat.turns.count == 1)                                    // 那一张还没答：不再摆
        card.decision = .declined
        SettingsConsentToggle.showCard(router: router, chat: chat, onDeviceReady: true)
        #expect(chat.turns.count == 2)                                    // 答过了（先不用）：再拨一次再摆一张
    }

    @Test func settingsToggleShowsOnOnlyWhenReallyOnline() throws {
        let shared = SubscriptionCenter.shared
        let original = shared.service
        let hook = shared.onPaywallRequested                              // 单测宿主里 App 接着订阅页：这一条只看信号，不真推页
        shared.onPaywallRequested = nil
        AssistantConsentStore.reset()
        defer { AssistantConsentStore.reset(); shared.finishPaywall(); shared.install(original); shared.onPaywallRequested = hook }
        shared.install(ScriptedSubscriptionService(.never))
        AssistantConsentStore.set(.granted, now: MockupFixture.now)
        #expect(SettingsConsentToggle.isOn == false)                      // 同意了、没订阅：显示成关（F9-61）
        shared.install(ScriptedSubscriptionService(.active))
        #expect(SettingsConsentToggle.isOn)
        AssistantConsentStore.set(.declined, now: MockupFixture.now)
        #expect(SettingsConsentToggle.isOn == false)
        // 默认的「该出订阅页了」发给 App 里那一份中心：没订就记下一次，订着就不出页。
        AssistantConsentStore.set(.granted, now: MockupFixture.now)
        shared.install(ScriptedSubscriptionService(.never))
        let container = try SharedModelContainer.makeInMemoryContainer()
        SettingsConsentToggle.handleFlip(to: true, entitled: shared.snapshot.cloudEntitled, router: AppRouter(channel: .keeper),
                                         context: ModelContext(container))
        #expect(shared.paywallRequest?.origin == .settingsToggle)
    }

    @Test func onlineMeansConsentedAndSubscribedEverywhereItIsSaid() async throws {
        let shared = SubscriptionCenter.shared
        let original = shared.service
        AssistantConsentStore.reset()
        defer { AssistantConsentStore.reset(); shared.install(original) }
        let w = try F5World(consent: .granted)
        let ctx = AssistantToolContext(modelContext: w.context, now: MockupFixture.now, lang: "zh-Hans", services: w.services)
        func keeperOnline() -> AssistantJSON? { AssistantToolGetSettings.json(ctx: ctx)["keeper_online"] }

        // 判据（第三轮 S4：关于页按新稿把两种情况写在同一句里，不再按它二选一；`keeper_online` 照旧用它）。
        #expect(AssistantBrainPolicy.cloudAllowed(consent: .granted, entitled: true))
        #expect(AssistantBrainPolicy.cloudAllowed(consent: .granted, entitled: false) == false)
        #expect(AssistantBrainPolicy.cloudAllowed(consent: .declined, entitled: true) == false)
        #expect(AssistantBrainPolicy.cloudAllowed(consent: .undecided, entitled: true) == false)

        // 同意了 + 订着。
        shared.install(ScriptedSubscriptionService(.active))
        AssistantConsentStore.set(.granted, now: MockupFixture.now)
        #expect(AssistantBrainPolicy.keeperOnline)
        #expect(keeperOnline() == .bool(true))
        // 同意了 + 到期了：不算联网。
        shared.install(ScriptedSubscriptionService(.expired))
        #expect(AssistantBrainPolicy.keeperOnline == false)
        #expect(keeperOnline() == .bool(false))
        // 订着 + 没同意：不算。
        shared.install(ScriptedSubscriptionService(.active))
        AssistantConsentStore.set(.declined, now: MockupFixture.now)
        #expect(AssistantBrainPolicy.keeperOnline == false)
        #expect(keeperOnline() == .bool(false))
    }
}
