//
//  AIB1Support.swift
//  financeTests · v7 AI 接口批 · B1（展示出口 + 9 个展示接口）的夹具
//
//  内存库 + 稿图数据集（MockupFixture，时间钉 2026-11-24 周二 09:41）+ 各建各的服务（⛔ 不用 `.shared`）+ 一个不挂界面的路由
//  + 一段自己的会话流。卡上的数从哪来用假的（`AssistantPresentSource`）：A2 的三张卡的数、B2 的小票查询合流前还是占位，
//  这里用最小替身顶上（契约 §5.1）；合流后总控联调真的那一份。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
final class B1World {
    let container: ModelContainer
    let context: ModelContext
    let lang: String
    let router: AppRouter
    let chat: KeeperChat
    let presenter: AssistantPresenter
    let services: AssistantServices
    let registry: AssistantToolRegistry
    /// 这一轮（卡摆在这儿）。
    let turn: KeeperChatTurn

    static var now: Date { MockupFixture.now }

    init(lang: String = "zh-Hans", withRouter: Bool = true) throws {
        MockupFixture.apply(settings: ())
        AssistantPrefill.reset()
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: lang)
        self.lang = lang
        router = AppRouter(channel: .keeper)
        router.sheetSwapDelay = .zero
        chat = KeeperChat()
        presenter = AssistantPresenter()
        if withRouter { presenter.router = router }
        presenter.chat = chat
        services = AssistantServices(presenter: presenter, help: AssistantHelpIndex(sections: [B1World.billingDaySection]))
        registry = AssistantToolRegistry(tools: AssistantShowTools.tools)
        turn = chat.begin(said: "测试", at: B1World.now, scrollsIntoView: false)
        presenter.source = B1World.fakeSource(rows: { [context] in B1World.allReceipts(context) })
    }

    /// `headless`：没有这一轮（无界面入口）。
    func ctx(headless: Bool = false) -> AssistantToolContext {
        AssistantToolContext(modelContext: context, now: B1World.now, lang: lang, utterance: "测试", turn: headless ? nil : turn,
                             screen: presenter.screenState(), services: services)
    }

    /// 经注册表调（数返回字符、记评测出口，和工具循环走同一个口子）。
    func call(_ name: AssistantToolName, _ input: AssistantJSON, headless: Bool = false) async -> AssistantToolResult {
        await registry.call(name: name.rawValue, input: input, ctx: ctx(headless: headless))
    }

    // MARK: 假的数

    /// 卡上的数的最小替身：小票查询 = 给定的那一组（新的在上）；三张卡的数由各测试自己换。
    static func fakeSource(rows: @escaping @MainActor () -> [Transaction]) -> AssistantPresentSource {
        var source = AssistantPresentSource.live
        source.receipts = { _, _ in
            let hits = rows()
            return AssistantReceiptHits(rows: hits, totals: AssistantMoneyTotal.totals(hits, home: "GBP"))
        }
        source.statement = { _, _, _ in nil }
        source.trend = { _, _, _, _ in nil }
        source.day = { _, _ in nil }
        return source
    }

    static func allReceipts(_ context: ModelContext) -> [Transaction] {
        (try? context.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
    }

    static let billingDaySection = AssistantHelpSection(
        id: "period.set_billing_day", area: "settings", title: AssistantHelpText(zh: "结账日", en: "Billing day"),
        paras: [.init(label: nil, body: AssistantHelpText(zh: "一个月从几号开始算。", en: "Which day a month starts on."))],
        page: "sheet_billing_day", removed: false, keysZh: ["结账日"], keysEn: ["billing day"], related: [])

    // MARK: 库没变

    /// 13 张表的行数 + 每张小票的关键格；展示前后必须逐字相同，且内存里没有没存的改动。
    func fingerprint() -> String {
        func n<T: PersistentModel>(_ type: T.Type) -> Int { (try? context.fetchCount(FetchDescriptor<T>())) ?? -1 }
        let counts = [n(Transaction.self), n(TransactionCategory.self), n(CategoryRule.self), n(RecurringTemplate.self),
                      n(StreetItemState.self), n(DayClose.self), n(ChangeRecord.self), n(Award.self), n(PowerPlan.self),
                      n(MonthStatement.self), n(WarrantyItem.self), n(VaultGoal.self), n(BulletinTask.self)]
        let rows = B1World.allReceipts(context).map {
            "\($0.id)|\($0.amount)|\($0.date.timeIntervalSince1970)|\($0.category)|\($0.merchant)|\($0.note ?? "")|\($0.currencyCode)"
        }.sorted()
        return counts.map(String.init).joined(separator: ",") + "#" + rows.joined(separator: ";")
    }

    var blocks: [KeeperChatBlock] { turn.blocks }
}

/// 名字带 b1 前缀：测试 target 里各单元的扩展合在一起编，同名会撞。
extension AssistantToolResult {
    var b1OK: AssistantJSON? { if case .ok(let v) = self { return v }; return nil }
    var b1Code: AssistantToolErrorCode? { error?.code }
}
