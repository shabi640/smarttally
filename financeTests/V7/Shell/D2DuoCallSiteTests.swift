//
//  D2DuoCallSiteTests.swift
//  financeTests · v7 导航壳 · iPhone Duo 适配（单元 D2：调用点）
//
//  `AppRouterDuoTests` 管路由本身；这里管「谁调路由」：D2 改过的 11 个调用点（`showKeeperChat` / `pushCarried` / `keeperChannelInFront` /
//  `keeperChatVisible`）在两格下的落点，再加不用改、但靠「预约到这一拍结束」接住的那几处各一条（展示出口跳页、`AssistantPageHandoff.go`、
//  `propose_setting` 的弹层交接、`SubscriptionNav.openManage` 两支、`PaywallRouting.open / close`）。
//  每条两格测试顺手对一下同一个动作在一格下的结果没变（一格逐字照旧的完整证据是 `AppRouterDuoTests` 的种子对拍）。
//  夹具照现有的 `AIF5Support`（`F5World`）、`AIB1Support`（`B1World`）用，⛔ 不改它们、⛔ 不碰 `KeeperChat.shared`。
//  ⚠️ 挂 `.v7Serial`：碰 `AssistantPrefill` / `AssistantSettingSheets.pending` 这几份全局槽，用完复原。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
private final class D2Engine: KeeperEngineProtocol {
    var reply: KeeperOutcome
    var isAvailable = true
    /// `apply` 要交出去的回执（nil = 抛错）。
    var record: ChangeRecord?

    init(reply: KeeperOutcome = .say("")) { self.reply = reply }

    func handle(_ text: String, context: ModelContext) async -> KeeperOutcome { reply }

    func apply(_ proposal: KeeperProposal, context: ModelContext) throws -> ChangeRecord {
        guard let record else { throw CancellationError() }
        return record
    }
}

@Suite(.v7Serial) @MainActor
struct D2DuoCallSiteTests {

    private let idA = UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!

    private func context() throws -> ModelContext { ModelContext(try SharedModelContainer.makeInMemoryContainer()) }

    /// 切到两格（计时器不抢先）。
    @discardableResult
    private func toDual(_ r: AppRouter) -> AppRouter {
        r.sheetSwapDelay = .seconds(3600)
        r.setArrangement(.dual)
        return r
    }

    private func draft() -> ReceiptDraft {
        ReceiptDraft(merchant: "咖啡", amount: 32, currencyCode: "GBP", date: MockupFixture.now)
    }

    private func proposal() -> KeeperProposal {
        KeeperProposal(id: UUID(), summaryZh: "本月电力 £1,200", summaryEn: "Power £1,200", consequences: [], kind: .setPower(1200))
    }

    // MARK: ─── 调用点 1：KeeperConversation.submit（会话编排说一句）───

    @Test func conversationSubmitInDualLeavesTheKeeperLayerAlone() async throws {
        let w = try F5World(consent: .undecided)           // 第一次说话：这一轮先摆联网同意卡，不用脚本化传输
        toDual(w.router)
        w.router.go(.ledger)
        w.router.push(.trend)
        w.router.pushCarried(.bills)                       // 右格是掌柜带去的固定账单
        w.router.noteTouched(.main)
        await w.conversation.submit("咖啡 32", router: w.router, context: w.context)
        #expect(w.router.path(for: .keeper) == [.bills])   // Q2 = A：右格那一页原地不动
        #expect(w.router.keeperLayerShown)
        #expect(w.router.path(for: .ledger) == [.trend])
        #expect(w.router.lastTouched == .keeper)           // 只记最后碰的是掌柜格
        #expect(w.chat.turns.count == 1)                   // 左格对话里出新的一轮
        #expect(w.chat.turns.last?.said == "咖啡 32")
        #expect(w.chat.turns.last?.consentCard != nil)
    }

    @Test func conversationSubmitInSingleStillPopsToTheKeeperRoot() async throws {
        let w = try F5World(consent: .undecided)
        w.router.go(.keeper)
        w.router.push(.history)
        w.router.go(.board)
        w.router.push(.items)
        await w.conversation.submit("咖啡 32", router: w.router, context: w.context)
        #expect(w.router.channel == .keeper)               // 一格：回掌柜频道根页（逐字同改前）
        #expect(w.router.path.isEmpty)
        #expect(w.router.path(for: .board) == [.items])
        #expect(w.router.lastTouched == .main)
    }

    // MARK: ─── 调用点 2：KeeperHeadlessSession.resetRouter（无界面评测入口）───

    /// `resetRouter` 是私有的，经它的几条入口走到：先说一句（摆出联网同意卡），再按「先不用」（走 `resetRouter` 之后直接 `answerConsent`，
    /// 不经 `conversation.submit`，所以这一步里掌柜栈不被动，只能是 `resetRouter` 这一处没有动它）。
    @Test func headlessResetRouterInDualDoesNotCloseTheKeeperLayer() async throws {
        let ctx = try context()
        var config = KeeperHeadlessSession.Config(lang: "zh-Hans", now: MockupFixture.now)
        config.consent = .undecided
        config.pinsGlobalClock = false
        let session = KeeperHeadlessSession(context: ctx, transport: ScriptedAssistantTransport([]), config: config)
        defer { session.close() }
        toDual(session.router)
        session.router.pushCarried(.bills)
        await session.perform(.say("咖啡 32"))
        #expect(session.router.path(for: .keeper) == [.bills])
        await session.perform(.press(.consentNo))
        #expect(session.router.path(for: .keeper) == [.bills])    // 两格：掌柜层原样（改前 `go(.keeper); popToRoot()` 会把它清掉）
        #expect(session.router.keeperLayerShown)
    }

    @Test func headlessResetRouterInSingleStillGoesToTheKeeperRoot() async throws {
        let ctx = try context()
        var config = KeeperHeadlessSession.Config(lang: "zh-Hans", now: MockupFixture.now)
        config.consent = .undecided
        config.pinsGlobalClock = false
        let session = KeeperHeadlessSession(context: ctx, transport: ScriptedAssistantTransport([]), config: config)
        defer { session.close() }
        session.router.go(.ledger)
        session.router.push(.trend)
        await session.perform(.say("咖啡 32"))
        #expect(session.router.channel == .keeper)
        #expect(session.router.path.isEmpty)
        session.router.push(.history)
        await session.perform(.press(.consentNo))
        #expect(session.router.channel == .keeper)
        #expect(session.router.path.isEmpty)               // 一格：`resetRouter` 还是回掌柜频道根页
    }

    // MARK: ─── 调用点 3：SettingsData.showCard（设置里让掌柜联网）───

    @Test func settingsShowCardInDualKeepsSettingsAndAddsACardToTheChat() {
        let chat = KeeperChat()
        let r = toDual(AppRouter(channel: .street))
        r.pushCarried(.settings)                           // 设置在掌柜层（右格）
        SettingsConsentToggle.showCard(router: r, chat: chat, onDeviceReady: false)
        #expect(r.path(for: .keeper) == [.settings])       // 设置还在
        #expect(r.keeperLayerShown)
        #expect(chat.turns.count == 1)                     // 会话流（左格）多一张同意卡
        #expect(chat.turns.last?.consentCard != nil)
        SettingsConsentToggle.showCard(router: r, chat: chat, onDeviceReady: false)
        #expect(chat.turns.count == 1)                     // 已经摆着一张没答的，不摆第二张（原逻辑）
    }

    @Test func settingsShowCardInSingleStillGoesToTheKeeperRoot() {
        let chat = KeeperChat()
        let r = AppRouter(channel: .street)
        r.go(.keeper)
        r.push(.settings)
        SettingsConsentToggle.showCard(router: r, chat: chat, onDeviceReady: false)
        #expect(r.channel == .keeper)
        #expect(r.path.isEmpty)                            // 一格：回对话（逐字同改前）
        #expect(chat.turns.count == 1)
    }

    // MARK: ─── 调用点 4、5、6：KeeperBridge（老路）───

    @Test func legacyAnswerInDualMovesNothingOnTheRight() {
        let bridge = KeeperBridge(engine: D2Engine(), chat: KeeperChat())
        let r = toDual(AppRouter(channel: .ledger))
        r.push(.trend)
        r.pushCarried(.bills)
        r.noteTouched(.main)
        let answer = KeeperAnswer(k: "本月 · 咖啡", big: "£42", text: "9 次", receiptIDs: [], chips: [])
        bridge.route(.answer(answer), said: "这个月咖啡喝了多少", router: r)
        #expect(r.path(for: .keeper) == [.bills])          // 右格不动
        #expect(r.path(for: .ledger) == [.trend])
        #expect(r.lastTouched == .keeper)
        #expect(bridge.lastExchange?.said == "这个月咖啡喝了多少")
        bridge.route(.followUp(question: "记还是问？", chips: ["记", "问"]), said: "咖啡", router: r)
        #expect(r.path(for: .keeper) == [.bills])
        #expect(bridge.lastExchange?.said == "咖啡")
    }

    @Test func legacyAnswerInSingleStillGoesToTheKeeperRoot() {
        let bridge = KeeperBridge(engine: D2Engine(), chat: KeeperChat())
        let r = AppRouter(channel: .street)
        r.go(.keeper)
        r.push(.history)
        r.go(.ledger)
        bridge.route(.answer(KeeperAnswer(k: "k", big: nil, text: "t", receiptIDs: [], chips: [])), said: "问", router: r)
        #expect(r.channel == .keeper)
        #expect(r.path.isEmpty)
    }

    @Test func legacyDraftInDualPushesOntoTheKeeperLayer() {
        let bridge = KeeperBridge(engine: D2Engine(), chat: KeeperChat())
        let r = toDual(AppRouter(channel: .ledger))
        r.push(.trend)
        r.keeperText = "咖啡 32"
        let d = draft()
        bridge.route(.draft(d, keeperLine: "咖啡 → 咖啡铺，32 块。付款就记"), said: "咖啡 32", router: r)
        #expect(r.path(for: .keeper) == [.shopPay(shopID: d.shopID, draft: d)])   // 掌柜栈、开在 App 格
        #expect(r.keeperLayerShown)
        #expect(r.channel == .keeper)
        #expect(r.path(for: .ledger) == [.trend])                                 // 账本栈没碰
        #expect(r.mainChannel == .ledger)
        #expect(r.keeperText.isEmpty)
    }

    @Test func legacyDraftInSingleStillPushesOntoTheCurrentChannel() {
        let bridge = KeeperBridge(engine: D2Engine(), chat: KeeperChat())
        let r = AppRouter(channel: .board)
        let d = draft()
        bridge.route(.draft(d, keeperLine: "line"), said: "咖啡 32", router: r)
        #expect(r.channel == .board)
        #expect(r.path == [.shopPay(shopID: d.shopID, draft: d)])
        #expect(r.path(for: .keeper).isEmpty)
    }

    @Test func legacyApplyDoesNotSayDoneInDualAndSaysItInSingleOffTheKeeperChannel() throws {
        let ctx = try context()
        let engine = D2Engine()
        engine.record = ChangeRecord(actor: "keeper", kind: ChangeKind.editNote.rawValue, titleZh: "改了备注", titleEn: "Edited a note")
        let bridge = KeeperBridge(engine: engine, chat: KeeperChat())

        let two = toDual(AppRouter(channel: .ledger))
        _ = try bridge.apply(proposal(), router: two, context: ctx)
        #expect(bridge.line == nil)                        // 两格：掌柜对话常驻，不用在条上说「改好了」

        let off = AppRouter(channel: .street)              // 一格、不在掌柜频道：照旧说
        _ = try bridge.apply(proposal(), router: off, context: ctx)
        #expect(bridge.line == L("改好了，在回执里能撤销", "Done. You can undo it in History"))

        bridge.userIsTyping()
        let inKeeper = AppRouter(channel: .keeper)         // 一格、在掌柜频道：不说
        _ = try bridge.apply(proposal(), router: inKeeper, context: ctx)
        #expect(bridge.line == nil)

        let underPage = AppRouter(channel: .keeper)        // 一格、掌柜栈上压着页：仍算在掌柜频道，不说（`!keeperChatVisible` 会多说，所以换的是 InFront）
        underPage.push(.history)
        _ = try bridge.apply(proposal(), router: underPage, context: ctx)
        #expect(bridge.line == nil)
    }

    // MARK: ─── 调用点 7：KeeperBridge.performLegacy 的 .route ───

    @Test func performLegacyRouteWithoutAChannelGoesToTheKeeperLayerInDual() throws {
        let ctx = try context()
        let bridge = KeeperBridge(engine: D2Engine(), chat: KeeperChat())
        let r = toDual(AppRouter(channel: .ledger))
        r.push(.trend)
        bridge.performLegacy(.route(.bills, channel: nil), router: r, context: ctx)
        #expect(r.path(for: .keeper) == [.bills])
        #expect(r.keeperLayerShown)
        #expect(r.path(for: .ledger) == [.trend])
        bridge.performLegacy(.route(.history, channel: nil), router: r, context: ctx)
        #expect(r.path(for: .keeper) == [.bills, .history])
    }

    @Test func performLegacyRouteWithAChannelFollowsThatChannelInDual() throws {
        let ctx = try context()
        let bridge = KeeperBridge(engine: D2Engine(), chat: KeeperChat())
        let r = toDual(AppRouter(channel: .street))
        r.pushCarried(.bills)                              // 掌柜层开着
        bridge.performLegacy(.route(.bank(.ious), channel: .ledger), router: r, context: ctx)
        #expect(r.path(for: .ledger) == [.bank(.ious)])    // 账本栈
        #expect(r.path(for: .keeper).isEmpty)              // 掌柜栈清空（Q1）
        #expect(r.mainChannel == .ledger)
        #expect(r.channel == .ledger)

        bridge.performLegacy(.route(.history, channel: .keeper), router: r, context: ctx)
        #expect(r.path(for: .keeper) == [.history])        // `.route(r, .keeper)` ⇒ 掌柜栈
        #expect(r.keeperLayerShown)
        #expect(r.path(for: .ledger) == [.bank(.ious)])
    }

    @Test func performLegacyRouteInSingleIsUnchanged() throws {
        let ctx = try context()
        let bridge = KeeperBridge(engine: D2Engine(), chat: KeeperChat())
        let r = AppRouter(channel: .street)
        r.go(.keeper)
        r.push(.history)
        bridge.performLegacy(.route(.bills, channel: nil), router: r, context: ctx)
        #expect(r.channel == .keeper)
        #expect(r.path == [.history, .bills])              // 一格：压在当前频道的栈上，不清栈
        bridge.performLegacy(.route(.bank(.ious), channel: .ledger), router: r, context: ctx)
        #expect(r.channel == .ledger)
        #expect(r.path == [.bank(.ious)])
        #expect(r.path(for: .keeper) == [.history, .bills])   // 一格不清掌柜栈
    }

    // MARK: ─── 不用改的：KeeperBridge.performLegacy 的 .channel / .sheet / .ledgerDay ───

    @Test func performLegacyChannelSheetAndLedgerDayInDual() throws {
        let ctx = try context()
        let saved = AssistantPrefill.ledgerOpenDay
        defer { AssistantPrefill.ledgerOpenDay = saved }
        let bridge = KeeperBridge(engine: D2Engine(), chat: KeeperChat())
        let r = toDual(AppRouter(channel: .street))
        r.pushCarried(.bills)
        bridge.performLegacy(.channel(.board), router: r, context: ctx)
        #expect(r.channel == .board)
        #expect(r.mainChannel == .board)
        #expect(r.path(for: .keeper).isEmpty)              // 点别的频道 ⇒ 掌柜带去的页关掉（Q1）
        bridge.performLegacy(.sheet(.power), router: r, context: ctx)
        #expect(r.sheet == .power)
        #expect(r.sheetPane == .main)
        r.dismissSheet()
        bridge.performLegacy(.sheet(.keeperConfirm(proposal())), router: r, context: ctx)
        #expect(r.sheetPane == .keeper)
        r.dismissSheet()
        r.pushCarried(.history)
        bridge.performLegacy(.ledgerDay(dayKey: "2026-11-08"), router: r, context: ctx)
        #expect(r.channel == .ledger)
        #expect(r.mainChannel == .ledger)
        #expect(r.path(for: .keeper).isEmpty)
        #expect(AssistantPrefill.ledgerOpenDay == "2026-11-08")
    }

    // MARK: ─── 调用点 11 与不用改的 AssistantPresenter（follow / go）───

    @Test func presenterFollowInDual() throws {
        let w = try B1World()
        toDual(w.router)
        w.router.go(.ledger)
        w.router.push(.trend)
        #expect(w.presenter.follow(.route(.bills, channel: nil)))
        #expect(w.router.path(for: .keeper) == [.bills])   // 没点名频道 ⇒ 掌柜栈（掌柜带去的页）
        #expect(w.router.keeperLayerShown)
        #expect(w.router.path(for: .ledger) == [.trend])

        #expect(w.presenter.follow(.route(.settings, channel: .keeper)))
        #expect(w.router.path(for: .keeper) == [.bills, .settings])    // `.route(r, .keeper)` ⇒ 掌柜栈

        #expect(w.presenter.follow(.route(.rules, channel: .board)))
        #expect(w.router.path(for: .board) == [.rules])    // `.route(r, .board)` ⇒ 告示栈、掌柜栈清空
        #expect(w.router.path(for: .keeper).isEmpty)
        #expect(w.router.channel == .board)

        #expect(w.presenter.follow(.channel(.street)))
        #expect(w.router.channel == .street)
    }

    @Test func presenterFollowInSingleIsUnchanged() throws {
        let w = try B1World()
        w.router.go(.ledger)
        #expect(w.presenter.follow(.route(.bills, channel: nil)))
        #expect(w.router.path == [.bills])                 // 一格：压在当前频道
        #expect(w.presenter.follow(.route(.settings, channel: .keeper)))
        #expect(w.router.channel == .keeper)
        #expect(w.router.path == [.settings])
    }

    @Test func showPageToolInDualLandsOnTheKeeperLayerAndSwitchesTheMainChannel() async throws {
        let w = try B1World()
        toDual(w.router)
        w.router.go(.board)
        w.router.push(.items)
        let shown = try #require(await w.call(.showPage, ["page": "bills"]).b1OK)
        #expect(shown["shown"]?.boolValue == true)
        #expect(w.router.path(for: .keeper) == [.bills])   // `.route(.bills, .keeper)` ⇒ 掌柜层（稿图 160、G1-3）
        #expect(w.router.channel == .keeper)
        #expect(w.router.path(for: .board) == [.items])

        let again = try #require(await w.call(.showPage, ["page": "ledger"]).b1OK)
        #expect(again["shown"]?.boolValue == true)
        #expect(w.router.channel == .ledger)
        #expect(w.router.mainChannel == .ledger)
        #expect(w.router.path(for: .keeper).isEmpty)       // 去别的频道 ⇒ 掌柜带去的页关掉
        #expect(w.router.path(for: .board) == [.items])
    }

    // MARK: ─── 调用点 10：actions.edit（「改一下」开进店页）───

    @Test func editActionInDualOpensTheShopPagePageOnTheKeeperLayer() throws {
        let w = try F5World()
        toDual(w.router)
        w.router.go(.ledger)
        w.router.push(.trend)
        let card = w.services.previews.registerDraft(draft(), learnRule: nil, utterance: "咖啡 32", context: w.context,
                                                      now: MockupFixture.now, lang: "zh-Hans", turn: nil)
        w.actions.edit(card.previewID)
        #expect(w.router.path(for: .keeper) == [.shopPay(shopID: card.draft.shopID, draft: card.draft)])
        #expect(w.router.keeperLayerShown)
        #expect(w.router.path(for: .ledger) == [.trend])
    }

    @Test func editActionInSingleStillPushesOntoTheCurrentChannel() throws {
        let w = try F5World()
        w.router.go(.ledger)
        let card = w.services.previews.registerDraft(draft(), learnRule: nil, utterance: "咖啡 32", context: w.context,
                                                      now: MockupFixture.now, lang: "zh-Hans", turn: nil)
        w.actions.edit(card.previewID)
        #expect(w.router.channel == .ledger)
        #expect(w.router.path == [.shopPay(shopID: card.draft.shopID, draft: card.draft)])
        #expect(w.router.path(for: .keeper).isEmpty)
    }

    // MARK: ─── 不用改的：AssistantWriteToolsPages.go（`AssistantPageHandoff.go`）───

    @Test func pageHandoffGoInDual() {
        let r = toDual(AppRouter(channel: .ledger))
        r.push(.trend)
        AssistantPageHandoff.go(.route(.bills, .keeper), router: r)
        #expect(r.path(for: .keeper) == [.bills])          // 掌柜层
        #expect(r.keeperLayerShown)
        #expect(r.path(for: .ledger) == [.trend])
        AssistantPageHandoff.go(.route(.rules, .board), router: r)
        #expect(r.path(for: .board) == [.rules])           // 别的频道的页：落那一栈、掌柜栈清空
        #expect(r.path(for: .keeper).isEmpty)
        AssistantPageHandoff.go(.sheet(.keeperConfirm(proposal())), router: r)
        #expect(r.sheetPane == .keeper)
        AssistantPageHandoff.go(.onboarding, router: r)
        #expect(r.onboarding == .start)
        #expect(r.channel == .street)
    }

    // MARK: ─── 不用改的：AssistantWriteToolsChatSetting.open 里的跳转 ───

    @Test func settingSheetsOpenInDualPutsSettingsOnTheKeeperLayerOnce() throws {
        let w = try B1World()
        toDual(w.router)
        AssistantSettingSheets.reset()
        defer { AssistantSettingSheets.reset(); AssistantPrefill.reset() }
        func open() -> AssistantToolResult {
            AssistantSettingSheets.open(.homeCurrency, tool: .proposeSetting, prefilled: .string("EUR"), changed: .object([:]),
                                        title: "主币种改成 EUR", destination: .route(.settings, channel: .keeper), ctx: w.ctx(),
                                        beforeGo: {}) { _, _ in AssistantPreviewOutcome(.applied) }
        }
        _ = open()
        #expect(w.router.path(for: .keeper) == [.settings])          // 设置在掌柜层
        #expect(w.router.keeperLayerShown)
        _ = open()                                                   // 设置已经在顶上（掌柜层显示着）：不重复压
        #expect(w.router.path(for: .keeper) == [.settings])
    }

    // MARK: ─── 不用改的：SubscriptionNav.openManage 两支 ───

    @Test func openManageFromTheSettingsPageOnTheKeeperLayerPushesOnePage() {
        let r = toDual(AppRouter(channel: .ledger))
        r.push(.trend)
        r.pushCarried(.settings)                           // 设置在掌柜层顶上
        SubscriptionNav.openManage(r)
        #expect(r.path(for: .keeper) == [.settings, .subscription(.manage)])   // 只压一页订阅
        #expect(r.path(for: .ledger) == [.trend])
    }

    @Test func openManageFromElsewhereBuildsSettingsThenSubscriptionOnTheKeeperStack() {
        let r = toDual(AppRouter(channel: .ledger))
        r.push(.trend)
        SubscriptionNav.openManage(r)
        #expect(r.path(for: .keeper) == [.settings, .subscription(.manage)])  // 别处来：掌柜栈 = 设置 → 订阅
        #expect(r.keeperLayerShown)
        #expect(r.channel == .keeper)
        #expect(r.path(for: .ledger) == [.trend])          // 账本栈没碰
        #expect(r.mainChannel == .ledger)

        let single = AppRouter(channel: .ledger)           // 一格：同改前
        SubscriptionNav.openManage(single)
        #expect(single.channel == .keeper)
        #expect(single.path == [.settings, .subscription(.manage)])
    }

    // MARK: ─── 不用改的：PaywallRouting.open / close ───

    @Test func paywallOpenThenCloseRestoresTheStackInDual() throws {
        let ctx = try context()
        let center = SubscriptionCenter(service: ScriptedSubscriptionService(.never))

        // 订阅页压在 App 格那一栈上，收起之后栈复原
        let r = toDual(AppRouter(channel: .ledger))
        r.push(.trend)
        PaywallRouting.open(.link, router: r)
        #expect(r.path(for: .ledger) == [.trend, .paywall(.link)])
        #expect(PaywallRouting.isOpen(r))
        PaywallRouting.open(.link, router: r)              // 已经在订阅页上：不再推第二张
        #expect(r.path(for: .ledger) == [.trend, .paywall(.link)])
        PaywallRouting.close(.declined, source: .link, router: r, context: ctx, center: center)
        #expect(r.path(for: .ledger) == [.trend])
        #expect(!PaywallRouting.isOpen(r))

        // 掌柜层显示着时（设置 › 订阅 › 续上）：订阅页压在掌柜栈上，收起之后回到设置，不串到别的栈
        let k = toDual(AppRouter(channel: .ledger))
        k.push(.trend)
        k.pushCarried(.settings)
        PaywallRouting.open(.link, router: k)
        #expect(k.path(for: .keeper) == [.settings, .paywall(.link)])
        #expect(k.path(for: .ledger) == [.trend])
        PaywallRouting.close(.declined, source: .link, router: k, context: ctx, center: center)
        #expect(k.path(for: .keeper) == [.settings])
        #expect(k.path(for: .ledger) == [.trend])
    }
}
