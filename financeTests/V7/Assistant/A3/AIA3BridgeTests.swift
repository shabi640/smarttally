//
//  AIA3BridgeTests.swift
//  financeTests · v7 AI 接口批 · 单元 A3 —— `KeeperBridge` 的两条路
//
//  · 有会话编排（`conversation`）：整句转过去，⛔ 不问桥自己的引擎、不走老路的 push / 弹层；新手引导里（54）照旧走老路、不记会话流。
//  · 没有会话编排：老路照旧（`KeeperBridgeTests` 那几条），另外每一句记进会话流（草稿留掌柜带路那句、一句话、不可用、追问），
//    会话流里的钮接到老路（贴纸 → 再说一句、卡底 → push / 切频道 / 弹层、那天 → 账本、撤销 → `HistoryEngine.undo`）。
//  · 可用性：有引擎或会话编排就亮（契约 §0.2）。
//  每条测试一段自己的 `KeeperChat` 和自己的 `KeeperChatActions`，⛔ 不碰 `.shared`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
private final class EchoKeeper: KeeperEngineProtocol {
    var reply: KeeperOutcome
    private(set) var heard: [String] = []
    init(_ reply: KeeperOutcome) { self.reply = reply }
    func handle(_ text: String, context: ModelContext) async -> KeeperOutcome {
        heard.append(text)
        return reply
    }
    func apply(_ proposal: KeeperProposal, context: ModelContext) throws -> ChangeRecord { throw CancellationError() }
    var isAvailable: Bool { false }
}

@Suite(.v7Serial) @MainActor
struct AIA3BridgeTests {

    private func context() throws -> ModelContext { ModelContext(try SharedModelContainer.makeInMemoryContainer()) }
    private func conversation(_ chat: KeeperChat) -> KeeperConversation {
        KeeperConversation(chat: chat, services: AssistantServices(help: AssistantHelpIndex(sections: [])),
                           transport: ScriptedAssistantTransport([]))
    }
    private let draft = ReceiptDraft(merchant: "星巴克", amount: 32, currencyCode: "GBP", date: MockupFixture.now)

    // MARK: - 有会话编排

    @Test func withAConversationTheWholeSentenceGoesThere() async throws {
        let chat = KeeperChat()
        let engine = EchoKeeper(.draft(draft, keeperLine: "line"))
        let bridge = KeeperBridge(engine: engine, chat: chat)
        bridge.conversation = conversation(chat)
        let router = AppRouter()
        router.go(.board)
        router.keeperText = "星巴克 32"
        await bridge.submit("  星巴克 32 ", router: router, context: try context())
        #expect(engine.heard.isEmpty)                       // 桥自己的引擎不问（会话编排有自己的引擎）
        #expect(router.path.isEmpty)                        // 老路的「草稿 → 07」不走
        #expect(router.sheet == nil)
        #expect(router.keeperText.isEmpty)
        #expect(!bridge.isBusy)
        #expect(bridge.forwardsToConversation(router: router))
    }

    @Test func onboardingStepTwoKeepsTheOldRoadAndStaysOutOfTheChat() async throws {
        let chat = KeeperChat()
        let engine = EchoKeeper(.draft(draft, keeperLine: "line"))
        let bridge = KeeperBridge(engine: engine, chat: chat)
        bridge.conversation = conversation(chat)
        let router = AppRouter(onboarding: .say)
        #expect(!bridge.forwardsToConversation(router: router))
        await bridge.submit("星巴克 4.6", router: router, context: try context())
        #expect(engine.heard == ["星巴克 4.6"])              // RULINGS E4：54 的掌柜条不改道
        #expect(router.path == [.shopPay(shopID: nil, draft: draft)])
        #expect(chat.isEmpty)                               // 不进会话流
    }

    @Test func aConversationAloneLightsTheBar() {
        let chat = KeeperChat()
        let bridge = KeeperBridge(chat: chat)
        #expect(!bridge.isAvailable)
        bridge.conversation = conversation(chat)
        #expect(bridge.isAvailable)
        bridge.conversation = nil
        #expect(!bridge.isAvailable)
    }

    @Test func legacyActionsAreNotInstalledWhenAConversationExists() throws {
        let chat = KeeperChat()
        let bridge = KeeperBridge(engine: EchoKeeper(.say("")), chat: chat)
        bridge.conversation = conversation(chat)
        let actions = KeeperChatActions()
        var performed: [KeeperLinkTarget] = []
        actions.perform = { performed.append($0) }            // 当作 F5 接上的
        bridge.installLegacyChatActions(router: AppRouter(), context: try context(), actions: actions)
        actions.perform(.channel(.ledger))
        #expect(performed == [.channel(.ledger)])            // 还是 F5 那一份，没被老路换掉
    }

    // MARK: - 老路：记进会话流

    @Test func oldRoadRecordsEachSentence() async throws {
        let ctx = try context()
        let chat = KeeperChat()
        let engine = EchoKeeper(.draft(draft, keeperLine: "带你去咖啡铺"))
        let bridge = KeeperBridge(engine: engine, chat: chat)
        let router = AppRouter()
        await bridge.submit("星巴克 32", router: router, context: ctx)
        #expect(router.path == [.shopPay(shopID: nil, draft: draft)])   // 老路：草稿照旧去 07
        #expect(chat.turns.last?.said == "星巴克 32")
        #expect(chat.turns.last?.say?.text == "带你去咖啡铺")
        #expect(chat.turns.last?.blocks.isEmpty == true)                // 老路不摆草稿卡（卡上的钮要 F5 / C1 接）
        #expect(chat.turns.last?.isThinking == false)

        engine.reply = .say("我只管这本账")
        await bridge.submit("讲个笑话", router: router, context: ctx)
        #expect(chat.turns.last?.say?.text == "我只管这本账")
        #expect(bridge.placeholder == "我只管这本账")

        engine.reply = .unavailable
        await bridge.submit("这个月咖啡多少", router: router, context: ctx)
        #expect(chat.turns.last?.say?.text == KeeperBridge.outLine)
        #expect(bridge.isAvailable)                                     // 不再置灰

        engine.reply = .followUp(question: "记还是问？", chips: ["记", "问"])
        await bridge.submit("星巴克", router: router, context: ctx)
        #expect(router.channel == .keeper)
        guard case .picks(let picks)? = chat.turns.last?.blocks.first else {
            Issue.record("追问没有贴纸")
            return
        }
        #expect(picks.items.map(\.title) == ["记", "问"])
        #expect(chat.turns.map(\.said) == ["星巴克 32", "讲个笑话", "这个月咖啡多少", "星巴克"])
    }

    @Test func noEngineRecordsNothing() async throws {
        let chat = KeeperChat()
        let bridge = KeeperBridge(chat: chat)
        await bridge.submit("星巴克 32", router: AppRouter(), context: try context())
        #expect(chat.isEmpty)
        #expect(bridge.line == KeeperBridge.outLine)
    }

    // MARK: - 老路：会话流里的钮

    @Test func legacyPerformUsesGoPushPresentNeverDeepLinks() throws {
        let ctx = try context()
        let bridge = KeeperBridge(engine: EchoKeeper(.say("")), chat: KeeperChat())
        let router = AppRouter()
        router.go(.keeper)
        router.push(.history)
        bridge.performLegacy(.route(.bills, channel: nil), router: router, context: ctx)
        #expect(router.channel == .keeper)
        #expect(router.path == [.history, .bills])          // 不清栈（深链会清）
        bridge.performLegacy(.route(.bank(.ious), channel: .ledger), router: router, context: ctx)
        #expect(router.channel == .ledger)
        #expect(router.path.last == .bank(.ious))
        bridge.performLegacy(.channel(.street), router: router, context: ctx)
        #expect(router.channel == .street)
        bridge.performLegacy(.sheet(.power), router: router, context: ctx)
        #expect(router.sheet == .power)
        router.dismissSheet()
        let saved = AssistantPrefill.ledgerOpenDay
        defer { AssistantPrefill.ledgerOpenDay = saved }
        bridge.performLegacy(.ledgerDay(dayKey: "2026-11-08"), router: router, context: ctx)
        #expect(router.channel == .ledger)
        #expect(AssistantPrefill.ledgerOpenDay == "2026-11-08")
    }

    @Test func legacyUndoUndoesTheRecord() async throws {
        let w = try KeeperWorld()
        try MockupFixture.seedAfterKeeperEntry(context: w.context, lang: "zh-Hans")
        let record = try #require(HistoryEngine.visible(limit: 20, context: w.context).first { $0.undoable && $0.undoneAt == nil })
        let actions = KeeperChatActions()
        let bridge = KeeperBridge(engine: w.engine, chat: KeeperChat())
        bridge.installLegacyChatActions(router: AppRouter(), context: w.context, actions: actions)
        actions.undo(record.id)
        #expect(HistoryEngine.record(id: record.id, context: w.context)?.undoneAt != nil)
    }

    @Test func legacyStubsForTheThreeEndings() {
        let p = KeeperProposal(id: UUID(), summaryZh: "删掉这张小票", summaryEn: "Delete this receipt", consequences: [],
                               kind: .delete(receiptID: UUID()))
        let id = UUID()
        let done = KeeperBridge.legacyStub(p, state: .applied(recordID: id), record: nil, context: nil, lang: "zh-Hans")
        #expect(done?.stamp == KeeperChatCopy.stampDeleted("zh-Hans"))
        #expect(done?.recordID == id)
        #expect(done?.style == .done)
        let off = KeeperBridge.legacyStub(p, state: .cancelled, record: nil, context: nil, lang: "zh-Hans")
        #expect(off?.stamp == KeeperChatCopy.stampNotDone("zh-Hans"))
        #expect(off?.sub == KeeperChatCopy.youTappedCancel("zh-Hans"))
        #expect(off?.recordID == nil)
        let fail = KeeperBridge.legacyStub(p, state: .failed("没改成"), record: nil, context: nil, lang: "zh-Hans")
        #expect(fail?.style == .fail)
        #expect(fail?.sub == "没改成")
        #expect(KeeperBridge.legacyStub(p, state: .pending, record: nil, context: nil, lang: "zh-Hans") == nil)
    }
}
