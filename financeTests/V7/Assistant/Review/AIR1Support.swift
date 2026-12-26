//
//  AIR1Support.swift
//  financeTests · v7 AI 接口批 · 对抗复审 R1 的测试夹具（自己一份，⛔ 不引用别的单元的夹具）
//
//  内存库 + 稿图数据集（`MockupFixture.seed`）+ 自己一套服务（⛔ 不用 `.shared`）+ 一个不挂界面的 `AppRouter`。
//  预览存储的钟是可推的 `AIR1Clock`，定时器换成什么都不做（4 分钟 / 10 分钟靠推钟 + `expireDue(now:)`）。
//  ⛔ 不改全局的 `StreetClock.now`，⛔ 不碰 App Group 里用户的联网同意（同意读写的是夹具里的一格）。
//  这里的套件都是「现在会失败、修好后会通过」的红测试：每条对应 docs/v7/ai/R1-FINDINGS.md 的一条发现。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 可推的钟。
@MainActor
final class AIR1Clock {
    var now: Date
    init(_ now: Date) { self.now = now }
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

/// 夹具里联网同意那一格。
@MainActor
final class AIR1ConsentBox {
    var value: AssistantConsent
    init(_ value: AssistantConsent) { self.value = value }
}

/// 云端抽取那一跳的替身：第一跳一律判「域外」（⇒ 掌柜办不了 ⇒ 升级到带工具那条路），其余照规则模型；从不报连不上。
@MainActor
final class AIR1EscalatingModel: KeeperCloudModelPort {
    private let inner = RulesOnlyKeeperModel()

    func route(_ text: String, names: [String], runtime: AssistantRouterRules.RuntimeNames) async -> AssistantRoute { .outOfScope }

    func sentence(_ text: String, manager: TransactionManager, homeCurrency: String) async throws -> LedgerSentenceDraft {
        try await inner.sentence(text, manager: manager, homeCurrency: homeCurrency)
    }

    func query(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerQuery {
        try await inner.query(text, manager: manager, today: today)
    }

    func edit(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerEditRequest {
        try await inner.edit(text, manager: manager, today: today)
    }

    func capability(_ text: String, allKeys: [String], runtime: AssistantRouterRules.RuntimeNames) async -> String? {
        await inner.capability(text, allKeys: allKeys, runtime: runtime)
    }

    func takeFailure() -> AssistantTransportError? { nil }
}

@MainActor
struct AIR1World {
    let container: ModelContainer
    let context: ModelContext
    let services: AssistantServices
    let router: AppRouter
    let chat: KeeperChat
    let clock: AIR1Clock
    let lang = "zh-Hans"

    var previews: AssistantPreviewStore { services.previews }

    /// `realNow: true` = 钟从真「现在」起（带去页面办的用例：回执的 `at` 走全局的 `StreetClock.now`，存储只认登记之后的回执）；
    /// 否则 = 稿图那一刻（`MockupFixture.now`）。
    init(realNow: Bool = false) throws {
        MockupFixture.apply(settings: ())
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: "zh-Hans")
        services = AssistantServices(presenter: AssistantPresenter(), previews: AssistantPreviewStore(), handles: AssistantHandleStore(),
                                     help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        router = AppRouter(channel: .keeper)
        services.presenter.router = router
        chat = KeeperChat()
        services.presenter.chat = chat
        let clock = AIR1Clock(realNow ? StreetClock.now() : MockupFixture.now)
        self.clock = clock
        services.previews.clock = { clock.now }
        services.previews.timer = { _, _ in }
        // 进程级的几样交接状态：每个用例从干净的开始。
        AssistantPageWatch.shared.reset()
        AssistantPagePrefill.clear()
        AssistantPrefill.reset()
        AssistantSettingSheets.reset()
        StickerMockupState.openWarrantySheet = nil
    }

    func ctx(_ utterance: String = "", turn: KeeperChatTurn? = nil) -> AssistantToolContext {
        AssistantToolContext(modelContext: context, now: clock.now, lang: lang, utterance: utterance, turn: turn,
                             screen: services.presenter.screenState(), services: services)
    }

    /// 调一个工具并「像用户那样按好」：卡摆出来了就按「好 / 付款」，没摆（工具直接拒绝 / 立刻返回）就什么都不按。
    /// 回工具的结果、这一轮、按下去的那张预览的结果（没摆卡 = nil）。
    func callAndApprove(_ tool: any AssistantTool, _ input: AssistantJSON, said: String = "")
        async -> (result: AssistantToolResult, turn: KeeperChatTurn, approved: AssistantPreviewOutcome?) {
        let turn = chat.begin(said: said, at: clock.now, scrollsIntoView: false)
        let ctx = self.ctx(said, turn: turn)
        let before = Set(previews.pendingIDs)
        let task = Task { @MainActor in await tool.call(input, ctx) }
        for _ in 0..<500 where turn.blocks.isEmpty { await Task.yield() }
        var approved: AssistantPreviewOutcome?
        if let id = previews.pendingIDs.first(where: { !before.contains($0) }),
           previews.draftCard(id) != nil || previews.confirmCard(id) != nil {
            approved = previews.approve(id)
        }
        let result = await task.value
        return (result, turn, approved)
    }

    // MARK: 库

    func transactions() -> [Transaction] { (try? context.fetch(FetchDescriptor<Transaction>())) ?? [] }

    func transaction(_ id: UUID) -> Transaction? { transactions().first { $0.id == id } }

    func rules() -> [String] {
        ((try? context.fetch(FetchDescriptor<CategoryRule>())) ?? []).map { "\($0.merchantKeyword)|\($0.category)" }.sorted()
    }

    /// 测试里新记的一张店里的小票（咖啡铺、现在这一刻、手记的）。
    func freshReceipt(merchant: String, amount: Double) throws -> Transaction {
        let shop = try #require(ShopNaming.resolve("Coffee", context: context))
        let payment = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: merchant, amount: amount, currencyCode: "GBP",
                                                         date: clock.now, source: ReceiptSource.manual),
                                            shop: shop, learn: false, context: context, now: clock.now)
        return try #require(transaction(payment.receiptID))
    }

    /// 回执卡上那颗「撤销」做的事（`KeeperConversation.install` 接的 `actions.undo`：同 52 屏那一行，你按的）。
    /// FX-B 改：原来这里抄了一份 `actions.undo` 的旧函数体（只撤按的那一条）；`actions.undo` 改成调 `AssistantPreviewStore.undoStub`
    /// （R1-3：这次办成记下的全部回执倒序撤）之后，夹具直接调同一个入口，不再各写一份。断言一句没动。
    func tapStubUndo(_ recordID: UUID) {
        _ = previews.undoStub(recordID, context: context)
    }

    /// 这一轮里第一张草稿卡 / 确认小票。
    static func draftCard(_ turn: KeeperChatTurn) -> KeeperDraftCardModel? {
        for block in turn.blocks { if case .draft(let card) = block { return card } }
        return nil
    }

    static func confirmCard(_ turn: KeeperChatTurn) -> KeeperConfirmCardModel? {
        for block in turn.blocks { if case .confirm(let card) = block { return card } }
        return nil
    }

    /// 这一轮里的回执行（`stub`）。
    static func stubs(_ turn: KeeperChatTurn) -> [KeeperStubModel] {
        turn.blocks.compactMap { block in
            if case .stub(let model) = block { return model }
            return nil
        }
    }
}

extension AssistantToolResult {
    /// 成功时的对象（失败 = nil）。R1 自己的名字，免得和别的单元的同名扩展撞。
    var air1Value: AssistantJSON? {
        if case .ok(let v) = self { return v }
        return nil
    }
}
