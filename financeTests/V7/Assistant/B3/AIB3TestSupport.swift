//
//  AIB3TestSupport.swift
//  financeTests · v7 AI 接口批 · 单元 B3（get_overview · get_spending · get_budget）共用的夹具
//
//  内存库 + 稿图数据集（MockupFixture，「现在」= 2026-11-24 周二 09:41）+ 一套新建的服务（⛔ 不用 `AssistantServices.shared`）。
//  接口一律显式拿 `ctx.now`；拿来对拍的界面模型（`StreetHomeModel.load` 这类只认全局时钟的）用 `AssistantNumbers.reading(at:)`
//  临时钉在同一刻、读完放回 —— 和接口自己用的是同一个钉法。改过的几项 `StreetSettings` 在 `tearDown` 里放回。套件都挂 `.v7Serial`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// show: true 的替身（B1 的展示出口合流前是骨架、恒回 false）：只记下被要求摆了什么，回「摆成了」。
@MainActor
final class B3FakePresenter: AssistantAnswerPresenting {
    struct Answer {
        let card: KeeperAnswerCardModel
        let tool: AssistantToolName
        let view: String
        let filter: AssistantJSON?
        let count: Int?
        let totals: [AssistantMoneyTotal]
    }
    var answers: [Answer] = []
    var powers: [(currency: String, tool: AssistantToolName)] = []

    func showAnswer(_ card: KeeperAnswerCardModel, tool: AssistantToolName, view: String, filter: AssistantJSON?,
                    count: Int?, totals: [AssistantMoneyTotal], ctx: AssistantToolContext) -> Bool {
        answers.append(Answer(card: card, tool: tool, view: view, filter: filter, count: count, totals: totals))
        return true
    }

    func showPower(currency: String, tool: AssistantToolName, ctx: AssistantToolContext) -> Bool {
        powers.append((currency, tool))
        return true
    }
}

@MainActor
final class B3World {
    let container: ModelContainer
    let context: ModelContext
    let services: AssistantServices
    let lang: String
    let presenter = B3FakePresenter()

    var now: Date { MockupFixture.now }

    private let savedBillingDay: Int
    private let savedHome: String
    private let savedFirstOpen: Date?
    private let savedLate: Bool

    /// - Parameters:
    ///   - power: 02 屏变体（本期电力 £1,200）。
    ///   - afterEntry: 掌柜记了「星巴克 32」之后（15 屏：咖啡 £73.80 · 10 张）。
    init(lang: String = "zh-Hans", power: Bool = false, afterEntry: Bool = false) throws {
        savedBillingDay = StreetSettings.billingDay
        savedHome = StreetSettings.homeCurrency
        savedFirstOpen = StreetSettings.firstOpenAt
        savedLate = StreetSettings.lateEntryStamps
        MockupFixture.apply(settings: ())
        StreetEvents.reset()
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: lang)
        if power { try MockupFixture.seedPowerPlan(context: context) }
        if afterEntry { try MockupFixture.seedAfterKeeperEntry(context: context, lang: lang) }
        services = AssistantServices(handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        self.lang = lang
    }

    func tearDown() {
        StreetSettings.billingDay = savedBillingDay
        StreetSettings.homeCurrency = savedHome
        StreetSettings.firstOpenAt = savedFirstOpen
        StreetSettings.lateEntryStamps = savedLate
        StreetEvents.reset()
    }

    func ctx(now: Date? = nil, lang: String? = nil) -> AssistantToolContext {
        AssistantToolContext(modelContext: context, now: now ?? self.now, lang: lang ?? self.lang, services: services)
    }

    /// 走注册表那个口子（数字符、记评测出口），和工具循环一样。`fake: true` = show 走替身。
    func call(_ name: AssistantToolName, _ input: AssistantJSON, fake: Bool = true, now: Date? = nil,
              lang: String? = nil) async -> AssistantToolResult {
        let tools: [any AssistantTool] = fake
            ? [AssistantToolGetOverview(), AssistantToolGetSpending(presenter: presenter), AssistantToolGetBudget(presenter: presenter)]
            : AssistantReadToolsNumbers.tools
        let registry = AssistantToolRegistry(tools: tools + AssistantReadToolsLedger.tools)
        return await registry.call(name: name.rawValue, input: input, ctx: ctx(now: now, lang: lang))
    }

    /// 只认全局时钟的界面模型 / 引擎读口：在 `now` 这一刻读。
    func at<T>(_ now: Date? = nil, _ body: () -> T) -> T {
        AssistantNumbers.reading(at: now ?? self.now, body)
    }

    func home(currency: String? = nil, now: Date? = nil, lang: String? = nil) -> StreetHomeModel {
        at(now) { StreetHomeModel.load(currency: currency, context: context, lang: lang ?? self.lang) }
    }

    /// 一只只跑规则层的掌柜（零模型），时钟钉在 `now`。
    func keeper(now: Date? = nil) -> KeeperEngine {
        let pinned = now ?? self.now
        let lang = self.lang
        return KeeperEngine(model: RulesOnlyKeeperModel(), actions: SpyKeeperActions(), readiness: { true },
                            clock: { pinned }, lang: { lang })
    }

    /// 问掌柜一句，回它的答案卡（不是答案 ⇒ nil）。掌柜自己的时钟钉在 `now`；问的这一会儿全局时钟也钉在同一刻、问完放回。
    func ask(_ text: String, now: Date? = nil) async -> KeeperAnswer? {
        let pinned = now ?? self.now
        let saved = StreetClock.now
        StreetClock.now = { pinned }
        defer { StreetClock.now = saved }
        return await keeper(now: pinned).handle(text, context: context).answer
    }

    var transactions: [Transaction] { (try? context.fetch(FetchDescriptor<Transaction>())) ?? [] }

    func shop(_ systemKey: String) -> TransactionCategory? {
        ((try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []).first { $0.systemKey == systemKey }
    }

    /// 「库没变」的指纹：每张小票的关键格 + 回执 / 日结单 / 章 / 电力 / 月结单的条数 + 有没有没存的改动。
    func fingerprint() -> String {
        let rows = transactions.map { t in
            "\(t.id)|\(t.amount)|\(t.date.timeIntervalSince1970)|\(t.category)|\(t.merchant)|\(t.note ?? "")|\(t.entryKind ?? "")|\(t.settledAt?.timeIntervalSince1970 ?? 0)"
        }.sorted()
        let records = (try? context.fetchCount(FetchDescriptor<ChangeRecord>())) ?? -1
        let closes = (try? context.fetchCount(FetchDescriptor<DayClose>())) ?? -1
        let awards = (try? context.fetchCount(FetchDescriptor<Award>())) ?? -1
        let plans = (try? context.fetchCount(FetchDescriptor<PowerPlan>())) ?? -1
        let statements = (try? context.fetchCount(FetchDescriptor<MonthStatement>())) ?? -1
        return rows.joined(separator: "\n")
            + "\nrecords=\(records) closes=\(closes) awards=\(awards) plans=\(plans) statements=\(statements) dirty=\(context.hasChanges)"
    }
}

struct B3Failure: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

extension AssistantToolResult {
    var b3Value: AssistantJSON? { if case .ok(let v) = self { return v }; return nil }
    var b3Code: String? { error?.code.rawValue }
}

extension AssistantJSON {
    /// 数字格（测试里比金额用）。
    var b3Number: Double { doubleValue ?? .nan }
}
