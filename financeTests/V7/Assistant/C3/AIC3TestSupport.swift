//
//  AIC3TestSupport.swift
//  financeTests · v7 AI 接口批 · 单元 C3 的测试夹具
//
//  内存库 + 稿图数据集（`MockupFixture.seed`）+ 自己那一套服务（⛔ 不用 `.shared`，契约 §5.1）+ 一个不挂界面的 `AppRouter`。
//  时间：带去页面办的那几种，回执的 `at` 走全局的 `StreetClock.now`（真时间，契约 §5.1 不许改）、存储只认「登记之后」的回执 ⇒
//  这几条用例的钟从真「现在」起（`AIC3World(now: nil)`）；要用稿图那一刻（2026-11-24 09:41）判到期的用例传 `MockupFixture.now`。
//  定时器换成什么都不做，过期靠推钟 + `expireDue(now:)`。监听是全 App 一只（`AssistantPageWatch.shared`），每个 world 开始时清掉。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
final class AIC3Clock {
    var now: Date
    init(_ now: Date) { self.now = now }
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

@MainActor
struct AIC3World {
    let container: ModelContainer
    let context: ModelContext
    let services: AssistantServices
    let router: AppRouter
    let clock: AIC3Clock
    let chat: KeeperChat
    let lang: String

    var previews: AssistantPreviewStore { services.previews }

    /// `now == nil` = 真「现在」（带去页面办的用例）；`withRouter: false` = 无界面。
    init(lang: String = "zh-Hans", now: Date? = nil, withRouter: Bool = true) throws {
        MockupFixture.apply(settings: ())
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: lang)
        services = AssistantServices(presenter: AssistantPresenter(), previews: AssistantPreviewStore(), handles: AssistantHandleStore(),
                                     help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        router = AppRouter(channel: .keeper)
        if withRouter { services.presenter.router = router }
        let clock = AIC3Clock(now ?? StreetClock.now())
        self.clock = clock
        services.previews.clock = { clock.now }
        services.previews.timer = { _, _ in }
        chat = KeeperChat()
        self.lang = lang
        AssistantPageWatch.shared.reset()
        AssistantPagePrefill.clear()
        StickerMockupState.openWarrantySheet = nil
    }

    func ctx(_ utterance: String = "", turn: KeeperChatTurn? = nil) -> AssistantToolContext {
        AssistantToolContext(modelContext: context, now: clock.now, lang: lang, utterance: utterance, turn: turn,
                             screen: services.presenter.screenState(), services: services)
    }

    /// 调一个立刻返回的工具（带去页面办的、dry_run、出错的）。回结果和这一轮。
    func call(_ tool: any AssistantTool, _ input: AssistantJSON, said: String = "") async -> (result: AssistantToolResult, turn: KeeperChatTurn) {
        let turn = chat.begin(said: said, at: clock.now, scrollsIntoView: false)
        let result = await tool.call(input, ctx(said, turn: turn))
        return (result, turn)
    }

    /// 起一个会等用户按的工具（画在聊天里的确认小票），等卡摆进这一轮。
    func start(_ tool: any AssistantTool, _ input: AssistantJSON, said: String = "") async -> (task: Task<AssistantToolResult, Never>, turn: KeeperChatTurn) {
        let turn = chat.begin(said: said, at: clock.now, scrollsIntoView: false)
        let ctx = self.ctx(said, turn: turn)
        let task = Task { @MainActor in await tool.call(input, ctx) }
        for _ in 0..<500 where turn.blocks.isEmpty { await Task.yield() }
        return (task, turn)
    }

    /// 用户在页面上按完之后：监听查一遍。
    func pageDone() { AssistantPageWatch.shared.check() }

    // MARK: 库

    /// 整本账：小票、回执、固定账单、店、金库目标、保修件。「没按之前一个字节都没变」比它。
    func digest() -> String {
        let txs = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).map { String(describing: TransactionSnapshot($0)) }.sorted()
        let records = ((try? context.fetch(FetchDescriptor<ChangeRecord>())) ?? []).map {
            "\($0.id)|\($0.kind)|\($0.actor)|\(String(describing: $0.undoneAt))|\($0.titleZh)|\($0.entityIDs)"
        }.sorted()
        let bills = ((try? context.fetch(FetchDescriptor<RecurringTemplate>())) ?? []).map {
            "\($0.id)|\($0.merchant)|\($0.amount)|\($0.isActive)|\($0.nextDueDate)|\($0.anchorDay)|\($0.askFirst)|\($0.countsInPower)|\($0.note ?? "-")"
        }.sorted()
        let shops = ((try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []).map {
            "\($0.id)|\($0.name)|\($0.isClosed)|\(String(describing: $0.monthlyLimit))"
        }.sorted()
        let goals = ((try? context.fetch(FetchDescriptor<VaultGoal>())) ?? []).map {
            "\($0.id)|\($0.name)|\($0.target)|\(String(describing: $0.deadline))|\(String(describing: $0.autoSaveAmount))"
        }.sorted()
        let warranties = ((try? context.fetch(FetchDescriptor<WarrantyItem>())) ?? []).map {
            "\($0.id)|\($0.name)|\($0.until)|\(String(describing: $0.archivedAt))"
        }.sorted()
        return [txs, records, bills, shops, goals, warranties].map { $0.joined(separator: "\n") }.joined(separator: "\n====\n")
    }

    /// 返回里 `record_id` 指的那条回执（夹具回执是稿图时间、比真「现在」晚，别用「最新一条」去找）。
    func record(_ value: AssistantJSON?) -> ChangeRecord? {
        guard let text = value?["record_id"]?.stringValue,
              case .success(let hit) = AssistantRecordRef.record(text, context: context, lang: lang) else { return nil }
        return hit
    }

    var recordCount: Int { (try? context.fetchCount(FetchDescriptor<ChangeRecord>())) ?? -1 }

    func shop(_ name: String) throws -> TransactionCategory { try #require(ShopNaming.resolve(name, context: context)) }

    // MARK: 会话流里的块

    static func stubs(_ turn: KeeperChatTurn) -> [KeeperStubModel] {
        turn.blocks.compactMap { if case .stub(let s) = $0 { return s } else { return nil } }
    }

    static func gostrip(_ turn: KeeperChatTurn) -> KeeperGoStripModel? {
        for block in turn.blocks { if case .gostrip(let g) = block { return g } }
        return nil
    }

    static func confirmCard(_ turn: KeeperChatTurn) -> KeeperConfirmCardModel? {
        for block in turn.blocks { if case .confirm(let card) = block { return card } }
        return nil
    }

    static func settle(_ times: Int = 50) async {
        for _ in 0..<times { await Task.yield() }
    }
}

extension AssistantToolResult {
    /// 成功时的对象（失败 = nil）。
    var c3Value: AssistantJSON? {
        if case .ok(let v) = self { return v }
        return nil
    }

    var c3Code: AssistantToolErrorCode? { error?.code }
}

extension AssistantJSON {
    /// `status` 那一格（没有 = 空串，免得在 `#expect` 里写可选链 + `??`）。
    var c3Status: String { self["status"]?.stringValue ?? "" }
    var c3PreviewID: String { self["preview_id"]?.stringValue ?? "" }
}
