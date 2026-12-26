//
//  AIB4TestSupport.swift
//  financeTests · v7 AI 接口批 · 单元 B4（其余九个读取）共用的夹具
//
//  内存库 + 稿图数据集（MockupFixture，「现在」= 2026-11-24 周二 09:41）+ 一套新建的服务（⛔ 不用 `AssistantServices.shared`）。
//  拿来对拍的页面模型 / 引擎读口（只认全局时钟的）用 `AssistantNumbers.reading(at:)` 钉在同一刻。套件都挂 `.v7Serial`。
//  展示出口用 B3 的替身 `B3FakePresenter`（B1 的真出口另有它自己的单测）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
final class B4World {
    let container: ModelContainer
    let context: ModelContext
    let services: AssistantServices
    let lang: String
    let presenter = B3FakePresenter()

    var now: Date { MockupFixture.now }

    private let savedBillingDay: Int
    private let savedHome: String
    private let savedFirstOpen: Date?
    private let savedConsent: AssistantConsent

    init(lang: String = "zh-Hans") throws {
        savedBillingDay = StreetSettings.billingDay
        savedHome = StreetSettings.homeCurrency
        savedFirstOpen = StreetSettings.firstOpenAt
        savedConsent = AssistantConsentStore.current
        MockupFixture.apply(settings: ())
        StreetEvents.reset()
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: lang)
        services = AssistantServices(handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        self.lang = lang
    }

    func tearDown() {
        StreetSettings.billingDay = savedBillingDay
        StreetSettings.homeCurrency = savedHome
        StreetSettings.firstOpenAt = savedFirstOpen
        AssistantConsentStore.set(savedConsent, now: now)
        StreetEvents.reset()
    }

    func ctx(now: Date? = nil, lang: String? = nil) -> AssistantToolContext {
        AssistantToolContext(modelContext: context, now: now ?? self.now, lang: lang ?? self.lang, services: services)
    }

    /// 走注册表那个口子（数字符、记评测出口），和工具循环一样。`fake: true` = `show` 走替身。
    func call(_ name: AssistantToolName, _ input: AssistantJSON, fake: Bool = true, now: Date? = nil,
              lang: String? = nil) async -> AssistantToolResult {
        var tools = AssistantReadToolsMore.tools
        if fake {
            tools = tools.filter { $0.name != .getBank } + [AssistantToolGetBank(presenter: presenter)]
        }
        let registry = AssistantToolRegistry(tools: tools)
        return await registry.call(name: name.rawValue, input: input, ctx: ctx(now: now, lang: lang))
    }

    /// 只认全局时钟的界面模型 / 引擎读口：在 `now` 这一刻读。
    func at<T>(_ now: Date? = nil, _ body: () -> T) -> T {
        AssistantNumbers.reading(at: now ?? self.now, body)
    }

    /// 一只只跑规则层的掌柜（零模型），时钟钉在 `now`。
    func keeper(now: Date? = nil) -> KeeperEngine {
        let pinned = now ?? self.now
        let lang = self.lang
        return KeeperEngine(model: RulesOnlyKeeperModel(), actions: SpyKeeperActions(), readiness: { true },
                            clock: { pinned }, lang: { lang })
    }

    /// 问掌柜一句，回它的答案卡（不是答案 ⇒ nil）。问的这一会儿全局时钟也钉在同一刻、问完放回。
    func ask(_ text: String, now: Date? = nil) async -> KeeperAnswer? {
        let pinned = now ?? self.now
        let saved = StreetClock.now
        StreetClock.now = { pinned }
        defer { StreetClock.now = saved }
        return await keeper(now: pinned).handle(text, context: context).answer
    }

    var transactions: [Transaction] { (try? context.fetch(FetchDescriptor<Transaction>())) ?? [] }

    /// 「库没变」的指纹：每张小票的关键格 + 回执 / 日结单 / 章 / 钱庄 / 账单 / 保修 / 规则 / 店的条数 + 有没有没存的改动。
    func fingerprint() -> String {
        let rows = transactions.map { t in
            "\(t.id)|\(t.amount)|\(t.date.timeIntervalSince1970)|\(t.category)|\(t.merchant)|\(t.note ?? "")|\(t.entryKind ?? "")|\(t.settledAt?.timeIntervalSince1970 ?? 0)|\(t.taxTag ?? "")"
        }.sorted()
        func n<T: PersistentModel>(_ type: T.Type) -> Int { (try? context.fetchCount(FetchDescriptor<T>())) ?? -1 }
        let bills = ((try? context.fetch(FetchDescriptor<RecurringTemplate>())) ?? [])
            .map { "\($0.id)|\($0.nextDueDate.timeIntervalSince1970)|\($0.isActive)" }.sorted()
        let shops = ((try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? [])
            .map { "\($0.name)|\($0.sortOrder)|\($0.monthlyLimit ?? 0)|\($0.closedAt?.timeIntervalSince1970 ?? 0)" }.sorted()
        let tasks = ((try? context.fetch(FetchDescriptor<BulletinTask>())) ?? []).map { "\($0.id)|\($0.progress)|\($0.doneAt?.timeIntervalSince1970 ?? 0)" }.sorted()
        return rows.joined(separator: "\n") + "\n" + bills.joined(separator: ",") + "\n" + shops.joined(separator: ",") + "\n" + tasks.joined(separator: ",")
            + "\nrecords=\(n(ChangeRecord.self)) closes=\(n(DayClose.self)) awards=\(n(Award.self)) goals=\(n(VaultGoal.self)) "
            + "warranties=\(n(WarrantyItem.self)) rules=\(n(CategoryRule.self)) states=\(n(StreetItemState.self)) dirty=\(context.hasChanges)"
    }
}

extension AssistantToolResult {
    var b4Value: AssistantJSON? { if case .ok(let v) = self { return v }; return nil }
    var b4Code: String? { error?.code.rawValue }
}

extension AssistantJSON {
    var b4Number: Double { doubleValue ?? .nan }

    /// 数组里 `cur` 等于 `code` 的那一项（`[{cur, total, n}]` 这种）。
    func b4Entry(_ code: String) -> AssistantJSON? {
        arrayValue?.first { $0["cur"]?.stringValue == code }
    }
}
