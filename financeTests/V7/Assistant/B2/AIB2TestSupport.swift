//
//  AIB2TestSupport.swift
//  financeTests · v7 AI 接口批 · 单元 B2（小票查询地基 + 3 个读取）共用的夹具
//
//  内存库 + 稿图数据集（MockupFixture）+ 一套新建的服务（⛔ 不用 `AssistantServices.shared`，会串）。
//  时间一律显式传 `MockupFixture.now`（2026-11-24 周二 09:41），⛔ 不改全局时钟；套件都挂 `.v7Serial`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
struct B2World {
    let container: ModelContainer
    let context: ModelContext
    let services: AssistantServices
    let lang: String

    var now: Date { MockupFixture.now }

    init(lang: String = "zh-Hans", seed: Bool = true) throws {
        MockupFixture.apply(settings: ())
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        if seed { try MockupFixture.seed(into: context, lang: lang) }
        services = AssistantServices(handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        self.lang = lang
    }

    func ctx(now: Date? = nil, lang: String? = nil, screen: AssistantScreenState = .idle) -> AssistantToolContext {
        AssistantToolContext(modelContext: context, now: now ?? self.now, lang: lang ?? self.lang, screen: screen, services: services)
    }

    /// 走注册表那个口子（数字符、记评测出口），和工具循环一样。
    func call(_ name: AssistantToolName, _ input: AssistantJSON, now: Date? = nil, lang: String? = nil,
              screen: AssistantScreenState = .idle) async -> AssistantToolResult {
        let registry = AssistantToolRegistry(tools: AssistantReadToolsLedger.tools)
        return await registry.call(name: name.rawValue, input: input, ctx: ctx(now: now, lang: lang, screen: screen))
    }

    func filter(_ input: AssistantJSON) throws -> AssistantFilter {
        switch AssistantFilter.parse(input, ctx: ctx()) {
        case .success(let f): return f
        case .failure(let e): throw B2Failure(message: "\(e.code.rawValue): \(e.message)")
        }
    }

    var transactions: [Transaction] { (try? context.fetch(FetchDescriptor<Transaction>())) ?? [] }

    func tx(_ id: UUID) -> Transaction? { transactions.first { $0.id == id } }

    func shop(_ systemKey: String) -> TransactionCategory? {
        ((try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []).first { $0.systemKey == systemKey }
    }

    /// 「库没变」的指纹：每张小票的关键格 + 回执 / 日结单 / 章的条数 + 有没有没存的改动。
    func fingerprint() -> String {
        let rows = transactions.map { t in
            "\(t.id)|\(t.amount)|\(t.date.timeIntervalSince1970)|\(t.category)|\(t.merchant)|\(t.note ?? "")|\(t.entryKind ?? "")|\(t.settledAt?.timeIntervalSince1970 ?? 0)"
        }.sorted()
        let records = (try? context.fetchCount(FetchDescriptor<ChangeRecord>())) ?? -1
        let closes = (try? context.fetchCount(FetchDescriptor<DayClose>())) ?? -1
        let awards = (try? context.fetchCount(FetchDescriptor<Award>())) ?? -1
        return rows.joined(separator: "\n") + "\nrecords=\(records) closes=\(closes) awards=\(awards) dirty=\(context.hasChanges)"
    }
}

struct B2Failure: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

extension AssistantToolResult {
    var b2Value: AssistantJSON? { if case .ok(let v) = self { return v }; return nil }
    var b2Code: String? { error?.code.rawValue }
}
