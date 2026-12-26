//
//  AIC1TestSupport.swift
//  financeTests · v7 AI 接口批 · 单元 C1 的测试夹具
//
//  内存库 + 稿图数据集（`MockupFixture.seed`）+ 自己那一套服务（⛔ 不用 `.shared`，契约 §5.1）。
//  时间：工具调用的 `now` 一律 `MockupFixture.now`（2026-11-24 周二 09:41）；预览存储的钟换成可推的 `AIC1Clock`、定时器换成什么都不做，
//  4 分钟 / 10 分钟靠推钟 + `expireDue(now:)` 测，不真等（UNITS C1 的验收要求）。⛔ 不改全局的 `StreetClock.now`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 可推的钟。
@MainActor
final class AIC1Clock {
    var now: Date
    init(_ now: Date) { self.now = now }
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

@MainActor
struct AIC1World {
    let container: ModelContainer
    let context: ModelContext
    let services: AssistantServices
    let clock: AIC1Clock
    let chat: KeeperChat
    let lang: String

    var previews: AssistantPreviewStore { services.previews }

    init(lang: String = "zh-Hans") throws {
        MockupFixture.apply(settings: ())
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: lang)
        services = AssistantServices(presenter: AssistantPresenter(), previews: AssistantPreviewStore(), handles: AssistantHandleStore(),
                                     help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        let clock = AIC1Clock(MockupFixture.now)
        self.clock = clock
        services.previews.clock = { clock.now }
        services.previews.timer = { _, _ in }
        chat = KeeperChat()
        self.lang = lang
    }

    func ctx(_ utterance: String = "", turn: KeeperChatTurn? = nil, screen: AssistantScreenState = .idle) -> AssistantToolContext {
        AssistantToolContext(modelContext: context, now: clock.now, lang: lang, utterance: utterance, turn: turn, screen: screen,
                             services: services)
    }

    // MARK: 库

    /// 整本账的样子：每张小票的整行、每条回执（种类 / 操作者 / 撤没撤 / 小字 / 标题）、章、保修件、规则、店、电力。
    /// 「没按之前库逐字节没变」「按了算了没变」「拒绝在落点上一行都没写」都比它。
    func ledgerDigest() -> String {
        let txs = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).map { String(describing: TransactionSnapshot($0)) }.sorted()
        let records = ((try? context.fetch(FetchDescriptor<ChangeRecord>())) ?? []).map {
            "\($0.id)|\($0.kind)|\($0.actor)|\(String(describing: $0.undoneAt))|\($0.titleZh)|\($0.detailZh ?? "-")|\($0.entityIDs)"
        }.sorted()
        let awards = ((try? context.fetch(FetchDescriptor<Award>())) ?? []).map { "\($0.id)|\($0.kind)|\(String(describing: $0.revokedAt))" }.sorted()
        let warranties = ((try? context.fetch(FetchDescriptor<WarrantyItem>())) ?? []).map {
            "\($0.id)|\($0.until)|\(String(describing: $0.archivedAt))|\(String(describing: $0.transactionID))"
        }.sorted()
        let rules = ((try? context.fetch(FetchDescriptor<CategoryRule>())) ?? []).map { "\($0.merchantKeyword)|\($0.category)" }.sorted()
        let shops = ((try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []).map {
            "\($0.name)|\($0.isClosed)|\(String(describing: $0.monthlyLimit))"
        }.sorted()
        let power = ((try? context.fetch(FetchDescriptor<PowerPlan>())) ?? []).map { "\($0.periodKey)|\($0.amount)" }.sorted()
        return [txs, records, awards, warranties, rules, shops, power].map { $0.joined(separator: "\n") }.joined(separator: "\n====\n")
    }

    func transaction(_ id: UUID) -> Transaction? { ReceiptRules.transaction(id, context: context) }

    var transactionCount: Int { (try? context.fetchCount(FetchDescriptor<Transaction>())) ?? -1 }
    var recordCount: Int { (try? context.fetchCount(FetchDescriptor<ChangeRecord>())) ?? -1 }

    /// 夹具里一张本期、店里、正数、没贴 AA / 报销 / 保修、有商户的小票（改 / 删 / 撤销的对象）。
    func plainReceipt() throws -> Transaction {
        let period = KeeperFacts.period(containing: clock.now)
        let rows = (try? context.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        let hit = rows.first {
            ReceiptRules.isShopReceipt($0) && $0.amount > 1 && !$0.isAA && !$0.isClaim && $0.warrantyUntil == nil && !$0.isTax
                && $0.source != ReceiptSource.bill && $0.date >= period.start && $0.date < KeeperFacts.endOfToday(clock.now)
                && !$0.merchant.isEmpty && IOUEngine.splitDebts(of: $0.id, context: context).isEmpty
        }
        return try #require(hit)
    }

    /// 测试里新记的一张（咖啡铺、今天）。⚠️ 回执的 `at` 走全局的 `StreetClock.now`（真时间，契约 §5.1 不许改），夹具回执是
    /// 稿图时间：要比「哪条回执最新」的用例，对象都用这里新记的，回执先后才对得上。
    func freshReceipt(merchant: String = "C1 Fresh Cafe", amount: Double = 6.5) throws -> Transaction {
        let shop = try #require(ShopNaming.resolve("Coffee", context: context))
        let payment = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: merchant, amount: amount, currencyCode: "GBP",
                                                         date: clock.now, source: ReceiptSource.manual),
                                            shop: shop, learn: false, context: context, now: clock.now)
        return try #require(transaction(payment.receiptID))
    }

    // MARK: 跑一个会等用户按的工具

    /// 起一个任务调工具，等卡摆进这一轮（最多让出 500 次）。回任务和这一轮。
    func start(_ tool: any AssistantTool, _ input: AssistantJSON, said: String = "") async -> (task: Task<AssistantToolResult, Never>, turn: KeeperChatTurn) {
        let turn = chat.begin(said: said, at: clock.now, scrollsIntoView: false)
        let ctx = self.ctx(said, turn: turn)
        let task = Task { @MainActor in await tool.call(input, ctx) }
        for _ in 0..<500 where turn.blocks.isEmpty { await Task.yield() }
        return (task, turn)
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

    /// 让出几次，给等着的任务机会跑完。
    static func settle(_ times: Int = 50) async {
        for _ in 0..<times { await Task.yield() }
    }
}

extension AssistantToolResult {
    /// 成功时的对象（失败 = nil）。
    var value: AssistantJSON? {
        if case .ok(let v) = self { return v }
        return nil
    }
}
