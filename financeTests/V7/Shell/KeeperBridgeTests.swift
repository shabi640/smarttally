//
//  KeeperBridgeTests.swift
//  financeTests · v7 导航壳（P1-N）
//
//  掌柜条的中转：没有引擎 = 置灰说「掌柜不在」；六种回法各自去哪（草稿 push 07、问答去 CH·04、改账开确认弹层、
//  一句话进条里、不可用只在条上说一句）；注入假引擎走一遍 submit；夹具模式只改外观。
//  AI 接口批 A3：可用性判据改成「有引擎（或会话编排）就亮」（契约 docs/v7/ai/AI-CONTRACTS.md §0.2）—— 原来 `unavailableGreysTheBar`
//  断言「回法 .unavailable 把条置灰、回前台再亮」，改写成 `unavailableNoLongerGreysTheBar`。老路的六种回法（没有 `conversation`）照旧；
//  有会话编排时整句转过去、新手引导里照旧走老路的那几条在 `financeTests/V7/Assistant/A3/AIA3BridgeTests.swift`。
//  老路说的每一句也记进会话流：这里每条测试给桥一段自己的 `KeeperChat`，⛔ 不碰 `KeeperChat.shared`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
private final class FakeKeeper: KeeperEngineProtocol {
    var reply: KeeperOutcome
    var isAvailable: Bool
    private(set) var heard: [String] = []

    init(reply: KeeperOutcome, isAvailable: Bool = true) {
        self.reply = reply
        self.isAvailable = isAvailable
    }

    func handle(_ text: String, context: ModelContext) async -> KeeperOutcome {
        heard.append(text)
        return reply
    }

    func apply(_ proposal: KeeperProposal, context: ModelContext) throws -> ChangeRecord {
        throw CancellationError()
    }
}

@Suite(.v7Serial) @MainActor
struct KeeperBridgeTests {

    private let shopID = UUID(uuidString: "00000000-0000-4000-8000-0000000000D4")!

    private func draft() -> ReceiptDraft {
        ReceiptDraft(shopID: shopID, merchant: "Starbucks", amount: 32, currencyCode: "GBP",
                     date: Date(timeIntervalSince1970: 1_795_000_000))
    }

    @Test func withoutAnEngineTheBarIsGreyedAndSaysTheKeeperIsOut() async throws {
        let bridge = KeeperBridge()
        #expect(!bridge.isAvailable)
        #expect(!bridge.showsAvailable)
        #expect(bridge.placeholder == KeeperBridge.outLine)

        let container = try SharedModelContainer.makeInMemoryContainer()
        let router = AppRouter()
        router.keeperText = "星巴克 32"
        await bridge.submit("星巴克 32", router: router, context: ModelContext(container))
        #expect(bridge.line == KeeperBridge.outLine)
        #expect(router.path.isEmpty)
        #expect(router.keeperText.isEmpty)
    }

    @Test func mockupModeOnlyChangesTheLook() {
        let bridge = KeeperBridge(presentsAsAvailable: true)
        #expect(bridge.showsAvailable)
        #expect(!bridge.isAvailable)
        #expect(bridge.placeholder == KeeperBridge.defaultPlaceholder)   // App 里 2026-12-16 起是「跟掌柜说一句：咖啡 32」，稿图仍是星巴克
        bridge.route(.unavailable, said: "星巴克 32", router: AppRouter())
        #expect(bridge.placeholder == KeeperBridge.outLine)              // 真按下去照实说
    }

    @Test func injectingAnAvailableEngineLightsTheBar() {
        let bridge = KeeperBridge(chat: KeeperChat())
        bridge.engine = FakeKeeper(reply: .say("hi"))
        #expect(bridge.isAvailable)
        #expect(bridge.placeholder == KeeperBridge.defaultPlaceholder)
        bridge.placeholderOverride = "跟掌柜说一句：一兰 1180"
        #expect(bridge.placeholder == "跟掌柜说一句：一兰 1180")
    }

    @Test func draftPushesTheKeeperLedShopPage() {
        let bridge = KeeperBridge(engine: FakeKeeper(reply: .say("")), chat: KeeperChat())
        let router = AppRouter()
        router.go(.board)
        router.keeperText = "星巴克 32"
        let d = draft()
        bridge.route(.draft(d, keeperLine: "星巴克 → 咖啡铺，32 块。付款就记"), said: "星巴克 32", router: router)
        #expect(router.channel == .board)                        // 就在当前频道上开
        #expect(router.path == [.shopPay(shopID: shopID, draft: d)])
        #expect(bridge.keeperLine(for: d) == "星巴克 → 咖啡铺，32 块。付款就记")
        #expect(router.keeperText.isEmpty)
    }

    @Test func answersAndFollowUpsGoToTheKeeperChannel() {
        let bridge = KeeperBridge(engine: FakeKeeper(reply: .say("")), chat: KeeperChat())
        let router = AppRouter()
        router.go(.keeper)
        router.push(.history)
        router.go(.street)
        let answer = KeeperAnswer(k: "本月 · 咖啡", big: "£42", text: "9 次", receiptIDs: [], chips: [])
        bridge.route(.answer(answer), said: "这个月咖啡喝了多少", router: router)
        #expect(router.channel == .keeper)
        #expect(router.path.isEmpty)
        #expect(bridge.lastExchange?.said == "这个月咖啡喝了多少")

        router.go(.ledger)
        bridge.route(.followUp(question: "记还是问？", chips: ["记", "问"]), said: "星巴克", router: router)
        #expect(router.channel == .keeper)
        #expect(bridge.lastExchange?.said == "星巴克")
    }

    @Test func proposalOpensTheConfirmSheet() {
        let bridge = KeeperBridge(engine: FakeKeeper(reply: .say("")), chat: KeeperChat())
        let router = AppRouter()
        let p = KeeperProposal(id: UUID(), summaryZh: "本月电力 £1,200", summaryEn: "Power £1,200",
                               consequences: [], kind: .setPower(1200))
        bridge.route(.proposal(p), said: "这个月电力 1200", router: router)
        #expect(router.sheet == .keeperConfirm(p))
    }

    @Test func sayPutsTheLineInTheBarUntilTheUserTypes() {
        let bridge = KeeperBridge(engine: FakeKeeper(reply: .say("")), chat: KeeperChat())
        let router = AppRouter()
        bridge.route(.say("我只管记账"), said: "讲个笑话", router: router)
        #expect(bridge.placeholder == "我只管记账")
        bridge.userIsTyping()
        #expect(bridge.line == nil)
        #expect(bridge.placeholder == KeeperBridge.defaultPlaceholder)
    }

    @Test func unavailableNoLongerGreysTheBar() {
        // 规则先走（fix10）：引擎说这一句要模型、模型没就绪 ⇒ 条上说一句，条照旧亮着（契约 §0.2）。
        let bridge = KeeperBridge(engine: FakeKeeper(reply: .say(""), isAvailable: false), chat: KeeperChat())
        #expect(bridge.isAvailable)                              // 引擎自己说不可用也亮：判据只看有没有引擎
        bridge.route(.unavailable, said: "星巴克 32", router: AppRouter())
        #expect(bridge.isAvailable)
        #expect(bridge.showsAvailable)
        #expect(bridge.placeholder == KeeperBridge.outLine)
        bridge.userIsTyping()                                    // 一打字那句就让位
        #expect(bridge.line == nil)
        #expect(bridge.placeholder == KeeperBridge.defaultPlaceholder)
    }

    @Test func submitAsksTheInjectedEngine() async throws {
        let fake = FakeKeeper(reply: .draft(draft(), keeperLine: "line"))
        let bridge = KeeperBridge(engine: fake, chat: KeeperChat())
        let router = AppRouter()
        let container = try SharedModelContainer.makeInMemoryContainer()
        await bridge.submit("  星巴克 32 ", router: router, context: ModelContext(container))
        #expect(fake.heard == ["星巴克 32"])
        #expect(router.path == [.shopPay(shopID: shopID, draft: draft())])
        await bridge.submit("   ", router: router, context: ModelContext(container))   // 空句不问
        #expect(fake.heard.count == 1)
    }
}
