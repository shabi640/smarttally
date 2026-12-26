//
//  S4FinalRoundTests.swift
//  financeTests · v7 第三轮 · 单元 S4 收尾 —— RULINGS「F10 续」与总控收尾那一轮的六件里能单测的：
//  · F10-74：聊天里点「让掌柜联网」—— 订着、自己在设置里关掉的 ⇒ 直接打开、押着的那一句在那一轮上接着办；没订的 ⇒ 同意记回去、出订阅页；
//    卡上答过「先不用」的 / 没点过同意的 ⇒ 照旧摆同意卡。判据就是设置里那颗开关那一处（`SettingsConsentToggle.flip`）。
//  · F10-75：设置里「再看一遍」—— 56 的钮写「看完了」、走完 / 跳过回设置；第一次走、别处开的照旧。
//  · 导入备份不算「用户删了月费那条账单」：开关不被关、账单认回 / 重建、导入带回来的旧小票不重打；用户自己删 / 停照旧 = 关开关。
//  · 135 右钮：从设置 › 订阅那一页订上的写「回设置 › 订阅」。
//  · 104「已经打了 N 张」：只订阅中、开着、> 0 张时印；数从账上来（夹具用快照代替）。
//  用到全局的（同意存储、「自己关掉的」那一笔、订阅记账的记号、事件监听、引导完成时刻）每一条用完都清回去。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct S4FinalRoundTests {

    typealias F = SubscriptionFixtures

    // MARK: - F10-74 聊天里「让掌柜联网」

    /// 订阅那一格 + 「该出订阅页了」的记录（同 S1GateTests 的写法）。
    @MainActor
    final class Paywall {
        var entitled: Bool
        /// 订阅页收起时回什么（true = 订上了）；nil = 一直开着。
        var answer: Bool?
        var requests: [SubscriptionPaywallOrigin] = []
        init(_ entitled: Bool, answer: Bool?) { self.entitled = entitled; self.answer = answer }
    }

    private func chatWorld(consent: AssistantConsent, entitled: Bool, answer: Bool? = false,
                           steps: [ScriptedAssistantTransport.Step] = []) throws -> (F5World, Paywall) {
        let w = try F5World(consent: consent, deviceReady: false, steps: steps)
        let p = Paywall(entitled, answer: answer)
        w.conversation.entitledReader = { p.entitled }
        w.conversation.paywall = { origin, completion in
            p.requests.append(origin)
            if p.entitled { completion(true); return }
            guard let answer = p.answer else { return }
            if answer { p.entitled = true }
            completion(answer)
        }
        return (w, p)
    }

    /// 设置里拨到关的那一下：真的同意存储记「不同意」+「自己关掉的」那一笔（同 `SettingsConsentToggle.handleFlip` 的 `.revoke`）。
    /// F5World 的会话读的是自己那一格（也是「不同意」），`SettingsConsentToggle.switchedOff` 读的是真的存储 —— 两边对得上。
    private func switchedOffInSettings(at t: Date) {
        AssistantConsentStore.set(.declined, now: t)
        AssistantConsentStore.defaults.set(t, forKey: SettingsConsentToggle.switchedOffKey)
    }

    @Test func switchedOffSubscriberGoesStraightOnlineFromTheChat() async throws {
        AssistantConsentStore.reset(); SettingsConsentToggle.reset()
        defer { AssistantConsentStore.reset(); SettingsConsentToggle.reset() }
        switchedOffInSettings(at: MockupFixture.date(2026, 11, 24, 9, 0))
        #expect(SettingsConsentToggle.switchedOff)
        let (w, p) = try chatWorld(consent: .declined, entitled: true, steps: [f5StarbucksPropose()])
        let turn = await w.say("星巴克 32")
        #expect(turn.needsCloudBlock != nil)                              // 没联网：「这句要联网才答得了」+「让掌柜联网」
        #expect(w.transport.requests.isEmpty)
        w.actions.perform(.consent)
        for _ in 0..<500 where turn.draftCard == nil { await Task.yield() }   // W14：卡由工具摆、停着等按，不 `settle`（会一直等）
        #expect(turn.consentCard == nil, "订着、自己关掉的：不再摆同意卡")
        #expect(w.consent.value == .granted, "直接打开（同设置里那颗开关的 .grant）")
        #expect(p.requests.isEmpty, "订着：不出订阅页")
        #expect(turn.needsCloudBlock == nil)
        #expect(turn.draftCard?.draft.amount == 32, "押着的那一句在那一轮上接着办（走云端）")
        #expect(w.transport.requests.map(\.route) == [.tools])
        #expect(w.chat.turns.count == 1, "不多出一轮")
    }

    @Test func switchedOffWithoutASubscriptionGrantsThenOpensThePaywall() async throws {
        AssistantConsentStore.reset(); SettingsConsentToggle.reset()
        defer { AssistantConsentStore.reset(); SettingsConsentToggle.reset() }
        switchedOffInSettings(at: MockupFixture.date(2026, 11, 24, 9, 0))
        let (w, p) = try chatWorld(consent: .declined, entitled: false, answer: true, steps: [f5StarbucksPropose()])
        let turn = await w.say("星巴克 32")
        w.actions.perform(.consent)
        for _ in 0..<500 where turn.draftCard == nil { await Task.yield() }   // W14：卡由工具摆、停着等按，不 `settle`（会一直等）
        #expect(turn.consentCard == nil, "同意过：不再摆卡")
        #expect(w.consent.value == .granted)
        #expect(p.requests == [.consentCard], "没订：同意记回去之后出订阅页（同设置里的 .grantAndPaywall）")
        #expect(turn.draftCard?.draft.amount == 32, "订上了：那一句在那一轮上接着办")
        #expect(w.transport.requests.map(\.route) == [.tools])
    }

    @Test func declinedOnTheCardOrNeverAskedStillGetTheCard() async throws {
        AssistantConsentStore.reset(); SettingsConsentToggle.reset()
        defer { AssistantConsentStore.reset(); SettingsConsentToggle.reset() }
        // 同意卡上答过「先不用」（不是设置里关掉的）：照旧摆卡。
        AssistantConsentStore.set(.declined, now: MockupFixture.date(2026, 11, 24, 9, 0))
        #expect(SettingsConsentToggle.switchedOff == false)
        let (w, p) = try chatWorld(consent: .declined, entitled: true)
        let turn = await w.say("星巴克 32")
        w.actions.perform(.consent)
        #expect(turn.consentCard != nil)
        #expect(w.consent.value == .declined)
        #expect(p.requests.isEmpty)
        #expect(w.transport.requests.isEmpty)
        // 设置里关掉之后又在卡上答过一次：「自己关掉的」那一笔失效，也照旧摆卡。
        switchedOffInSettings(at: MockupFixture.date(2026, 11, 24, 9, 5))
        AssistantConsentStore.set(.declined, now: MockupFixture.date(2026, 11, 24, 9, 6))
        #expect(SettingsConsentToggle.switchedOff == false)
        let (w2, _) = try chatWorld(consent: .declined, entitled: true)
        let turn2 = await w2.say("星巴克 32")
        w2.actions.perform(.consent)
        #expect(turn2.consentCard != nil)
        // 没点过同意：照旧摆卡（会话流里没有那颗钮时单开一轮）。
        AssistantConsentStore.reset(); SettingsConsentToggle.reset()
        let (w3, p3) = try chatWorld(consent: .undecided, entitled: true)
        w3.conversation.offerConsent(router: w3.router, context: w3.context)
        #expect(w3.chat.turns.last?.consentCard != nil)
        #expect(w3.consent.value == .undecided)
        #expect(p3.requests.isEmpty)
    }

    // MARK: - F10-75 设置里「再看一遍」

    private static let guideDone = MockupFixture.date(2026, 8, 1, 10, 5)

    private func center(_ fixture: SubscriptionFixture) -> SubscriptionCenter {
        SubscriptionCenter(service: ScriptedSubscriptionService(fixture), prefs: SubscriptionPrefs(defaults: nil))
    }

    @Test func replayFromSettingsSaysAllDoneAndComesBackToSettings() throws {
        MockupFixture.apply(settings: ())
        let router = AppRouter(channel: .keeper)
        router.push(.settings)
        router.startOnboarding(at: .start, returningTo: router.channel)   // 设置页那一行做的就是这一下
        #expect(router.channel == .street)
        #expect(router.onboardingReturnChannel == .keeper)
        // 走完过引导、没订阅：56 写「看完了」（不出订阅页）；英文是新写的。
        let never = center(.never)
        #expect(OnboardingProgress.powerButton(router: router, center: never, completedAt: Self.guideDone, lang: "zh-Hans") == "看完了")
        #expect(OnboardingProgress.powerButton(router: router, center: never, completedAt: Self.guideDone, lang: "en") == "All done")
        // 第一次走（还没走完过）照旧：没订阅出订阅页。
        #expect(OnboardingProgress.powerButton(router: router, center: never, completedAt: nil, lang: "zh-Hans") == "下一步 · 掌柜联网")
        router.finishOnboarding()
        #expect(router.onboarding == nil)
        #expect(router.channel == .keeper, "走完回到设置所在的频道")
        #expect(router.path == [.settings], "设置还在顶上")
        #expect(router.onboardingReturnChannel == nil)
    }

    @Test func skippingAReplayGoesBackToSettingsWithoutThePaywall() throws {
        MockupFixture.apply(settings: ())                                  // 走完过引导：08.01
        let container = try SharedModelContainer.makeInMemoryContainer()
        let ctx = ModelContext(container)
        let router = AppRouter(channel: .keeper)
        router.push(.settings)
        router.startOnboarding(at: .start, returningTo: .keeper)
        OnboardingProgress.leaveGuide(router: router, context: ctx, center: center(.never))   // 每一步右上的「跳过」
        #expect(router.onboarding == nil)
        #expect(router.channel == .keeper)
        #expect(router.path == [.settings])
        #expect(!STChannel.allCases.contains { router.path(for: $0).contains(where: \.isPaywall) }, "不出订阅页")
    }

    @Test func otherReplaysAndSettingsOnTheStreetStack() throws {
        MockupFixture.apply(settings: ())
        // 掌柜 / 帮助页里开的（不带回去的频道）：钮照旧「开始记 · 进街区」，走完照旧在街区。
        let fromKeeper = AppRouter(channel: .keeper)
        fromKeeper.startOnboarding(at: .start)
        #expect(fromKeeper.onboardingReturnChannel == nil)
        #expect(OnboardingProgress.powerButton(router: fromKeeper, center: center(.never), completedAt: Self.guideDone, lang: "zh-Hans")
                == "开始记 · 进街区")
        fromKeeper.finishOnboarding()
        #expect(fromKeeper.channel == .street)
        // 设置原来在街区频道的栈上（进引导时那一栈清掉了）：走完再推一页设置。
        let fromStreet = AppRouter(channel: .street)
        fromStreet.push(.settings)
        fromStreet.startOnboarding(at: .start, returningTo: .street)
        #expect(fromStreet.path(for: .street).isEmpty)
        fromStreet.finishOnboarding()
        #expect(fromStreet.channel == .street)
        #expect(fromStreet.path == [.settings])
    }

    // MARK: - 导入备份 ≠ 用户删了那条月费账单

    @MainActor
    struct Ledger {
        let container: ModelContainer
        let context: ModelContext
        let prefs = SubscriptionPrefs(defaults: nil)
        let state: SubscriptionLedgerState

        init(state: SubscriptionLedgerState) throws {
            MockupFixture.apply(settings: ())
            container = try SharedModelContainer.makeInMemoryContainer()
            context = ModelContext(container)
            try MockupFixture.seed(into: context, lang: "zh-Hans")
            self.state = state
        }

        @discardableResult
        func sync(_ snapshot: SubscriptionSnapshot, now: Date) -> [ChangeRecord] {
            SubscriptionLedger.sync(snapshot: snapshot, prefs: prefs, state: state, context: context, now: now, lang: "zh-Hans")
        }

        var feeReceipts: [Transaction] {
            ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).filter { $0.merchant == "Smart Tally 月付" }
        }
        var feeBills: [RecurringTemplate] { BillsEngine.all(context: context).filter { $0.merchant == "Smart Tally 月付" } }
    }

    /// 订上之后续了 `renewals` 期（每月 1 号扣 £2.99；同 S1LedgerReminderTests 的写法）。
    private func renewed(_ renewals: Int) -> SubscriptionSnapshot {
        var s = SubscriptionFixture.trial.snapshot
        let cal = StreetClock.calendar
        let first = F.day(2026, 12, 1)
        s.state = .active
        for n in 0..<renewals {
            let date = cal.date(byAdding: .month, value: n, to: first)!
            s.charges.insert(SubscriptionCharge(id: "tx-\(n + 2)", date: date, kind: .standard, amount: F.money("2.99")), at: 0)
        }
        let start = cal.date(byAdding: .month, value: renewals - 1, to: first)!
        let end = cal.date(byAdding: .month, value: renewals, to: first)!
        s.period = SubscriptionPeriod(start: start, end: end, kind: .standard, paid: s.charges[0].amount)
        s.nextCharge = SubscriptionUpcomingCharge(date: end, price: F.price)
        return s
    }

    /// 导入走的是 App 里那一份记号（`SubscriptionLedgerState.shared`，单测宿主里只在内存）；事件监听清掉，免得宿主那一份跟着跑。
    private func withSharedLedger(_ body: (SubscriptionLedgerState) throws -> Void) rethrows {
        let state = SubscriptionLedgerState.shared
        StreetEvents.reset(); state.reset()
        defer { StreetEvents.reset(); state.reset() }
        try body(state)
    }

    @Test func importingAnotherPhonesBackupKeepsTheSwitchAndAdoptsItsBill() throws {
        try withSharedLedger { state in
            // 旧手机：订上、续了一期 ⇒ 固定账单一条 + 月费小票一张；做一份备份。
            let old = try Ledger(state: SubscriptionLedgerState(defaults: nil))
            old.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
            old.sync(renewed(1), now: F.day(2026, 12, 1).addingTimeInterval(600))
            #expect(old.feeReceipts.count == 1)
            let backup = try ExportEngine.backupJSON(context: old.context)
            // 这台手机：也订着，自己也打了那一张；然后导入旧手机的备份（清空再导入）。
            let w = try Ledger(state: state)
            w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
            w.sync(renewed(1), now: F.day(2026, 12, 1).addingTimeInterval(600))
            let mine = try #require(state.billID)
            try ImportEngine.importBackup(backup, context: w.context)
            #expect(state.billID == nil, "导入之前忘掉了记着的那条")
            w.sync(renewed(1), now: F.day(2026, 12, 2))
            #expect(w.prefs.ledgerFeeOn, "导入换掉了那一条不算用户删了它：开关不关")
            #expect(w.feeBills.count == 1, "认回备份里那一条，不另建")
            #expect(state.billID == w.feeBills.first?.id)
            #expect(state.billID != mine)
            #expect(w.feeReceipts.count == 1, "导入带回来的那张旧月费小票不重打")
            // 下一期照常只打一张。
            w.sync(renewed(2), now: F.day(2027, 1, 1).addingTimeInterval(600))
            #expect(w.feeReceipts.count == 2)
            #expect(w.feeBills.count == 1)
            // 用户自己把它删了：照旧 = 关开关（F9-60）。
            w.context.delete(try #require(w.feeBills.first))
            try w.context.save()
            w.sync(renewed(2), now: F.day(2027, 1, 2))
            #expect(w.prefs.ledgerFeeOn == false)
            #expect(w.feeBills.isEmpty)
        }
    }

    @Test func importingAnOlderBackupWithoutTheBillRebuildsIt() throws {
        try withSharedLedger { state in
            let w = try Ledger(state: state)
            let before = try ExportEngine.backupJSON(context: w.context)        // 订阅之前做的备份：没有那条账单
            w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
            w.sync(renewed(1), now: F.day(2026, 12, 1).addingTimeInterval(600))
            #expect(w.feeBills.count == 1)
            #expect(w.feeReceipts.count == 1)
            try ImportEngine.importBackup(before, context: w.context)
            #expect(w.feeBills.isEmpty)
            w.sync(renewed(1), now: F.day(2026, 12, 2))
            #expect(w.prefs.ledgerFeeOn, "开关不关")
            #expect(w.feeBills.count == 1, "照开关重建那一条")
            #expect(w.feeBills.first?.nextDueDate == F.day(2027, 1, 1))
            // 备份比 12.01 那一笔早：那张小票导入之后就没了；看过的扣款留着 ⇒ 不补打（宁缺不重，S4-NOTES 记着）。
            #expect(w.feeReceipts.isEmpty)
            // 用户自己停了：照旧 = 关开关。
            let bill = try #require(w.feeBills.first)
            bill.isActive = false
            try w.context.save()
            w.sync(renewed(1), now: F.day(2026, 12, 3))
            #expect(w.prefs.ledgerFeeOn == false)
        }
    }

    @Test func aFailedImportStillFindsTheSameBillAgain() throws {
        try withSharedLedger { state in
            let w = try Ledger(state: state)
            w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
            let bill = try #require(state.billID)
            #expect(throws: ImportEngine.Failure.self) { try ImportEngine.importBackup(Data("not a backup".utf8), context: w.context) }
            #expect(state.billID == nil)
            w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 2))
            #expect(w.prefs.ledgerFeeOn)
            #expect(state.billID == bill, "按名字认回原来那一条")
            #expect(w.feeBills.count == 1)
        }
    }

    // MARK: - 135 右钮

    @Test func subscribingFromTheSubscriptionPageSaysBackToIt() throws {
        let router = AppRouter(channel: .keeper)
        router.path = [.settings, .subscription(.manage)]
        #expect(SubscribedPlace(router: router) == .subscription)
        router.path = [.settings]
        #expect(SubscribedPlace(router: router) == .settings)
        let now = MockupFixture.date(2026, 11, 1, 9, 41)
        let zh = SubscribedSlipModel.make(snapshot: SubscriptionFixture.trial.snapshot, place: .subscription, now: now, lang: "zh-Hans")
        let en = SubscribedSlipModel.make(snapshot: SubscriptionFixture.trial.snapshot, place: .subscription, now: now, lang: "en")
        #expect(zh.done == "回设置 › 订阅")
        #expect(en.done == "Back to Subscription")
        #expect(zh.manage == "看订阅")
        // 别的三种来路不变。
        #expect(SubscribedSlipModel.make(snapshot: SubscriptionFixture.trial.snapshot, place: .keeper, now: now, lang: "zh-Hans").done == "回掌柜")
    }

    // MARK: - 104「已经打了 N 张」

    private let now = MockupFixture.date(2026, 11, 24, 9, 41)

    private func feeSmall(_ fixture: SubscriptionFixture, lang: String = "zh-Hans", feeOn: Bool = true, printed: Int) -> String? {
        let m = SubscriptionManageModel.make(snapshot: fixture.snapshot, now: now, lang: lang, feeOn: feeOn, feeReceiptUndone: feeOn,
                                             feeReceipts: printed)
        for row in m.rows { if case .ledgerFee(let small) = row { return small } }
        return nil
    }

    @Test func activeFeeRowCountsThePrintedReceiptsLikeMockup104() {
        #expect(feeSmall(.active, printed: 3) == "开着 · 每月 1 号自动打一张 £2.99 · 已经打了 3 张")
        #expect(feeSmall(.active, lang: "en", printed: 3) == "On · £2.99 on the 1st · 3 printed")    // i18n-en-7
        #expect(feeSmall(.active, printed: 1) == "开着 · 每月 1 号自动打一张 £2.99 · 已经打了 1 张")
        #expect(feeSmall(.active, printed: 0) == "开着 · 每月 1 号自动打一张 £2.99", "0 张不印后半句")
        #expect(feeSmall(.active, feeOn: false, printed: 3) == "每月 1 号自动打一张 £2.99", "关着：稿图没画，不印")
        // 别的档照新稿不印：首月（103）、优惠中（125）；已取消 / 没扣成 / 到期 / 退款 / 没订过没有这一行。
        #expect(feeSmall(.trial, printed: 3) == "开着 · 12.01 起每月 1 号自动打一张 £2.99")
        #expect(feeSmall(.promo, printed: 3) == "开着 · 每月 1 号自动打一张 · 扣多少记多少")
        for fixture in [SubscriptionFixture.cancelled, .grace, .retry, .expired, .revoked, .never] {
            #expect(feeSmall(fixture, printed: 3) == nil)
        }
    }

    @Test func printedCountComesFromTheLedgerOrTheFixtureSnapshot() throws {
        // 夹具（稿图屏 / 实拍）：快照里扣过钱、没退的那几笔 = 稿图 104 的 3 张。
        let fixtureCtx = ModelContext(try SharedModelContainer.makeInMemoryContainer())
        #expect(SubscriptionLedger.printedCount(snapshot: SubscriptionFixture.active.snapshot, context: fixtureCtx, fixture: true) == 3)
        #expect(SubscriptionLedger.printedCount(snapshot: SubscriptionFixture.trial.snapshot, context: fixtureCtx, fixture: true) == 0)
        // 真的账：挂在那条月费账单名下、还在的那几张。
        let w = try Ledger(state: SubscriptionLedgerState(defaults: nil))
        #expect(SubscriptionLedger.printedCount(snapshot: renewed(2), context: w.context, fixture: false, state: w.state) == 0)
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
        w.sync(renewed(2), now: F.day(2027, 1, 1).addingTimeInterval(600))
        #expect(SubscriptionLedger.printedCount(snapshot: renewed(2), context: w.context, fixture: false, state: w.state) == 2)
        w.context.delete(try #require(w.feeReceipts.first))
        try w.context.save()
        #expect(SubscriptionLedger.printedCount(snapshot: renewed(2), context: w.context, fixture: false, state: w.state) == 1,
                "删了的不算")
    }
}
