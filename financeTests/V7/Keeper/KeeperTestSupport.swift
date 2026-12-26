//
//  KeeperTestSupport.swift
//  financeTests · v7 掌柜（P1-E7）
//
//  掌柜几组单测共用的夹具：内存库 + 稿图数据集（MockupFixture）+ 只跑规则层的掌柜（零模型）。
//  时间一律显式传 `MockupFixture.now`（2026-11-24 周二 09:41），不改全局的 `StreetClock.now`；
//  套件都挂 `.v7Serial`（进程级的门，COMMON：StreetSettings / StreetEvents 是全局状态）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 记下掌柜调过哪些「别的引擎」的写入（代替总控合流后注入的真实现）。
@MainActor
final class SpyKeeperActions: KeeperActions {
    var calls: [String] = []
    var lastPower: Double?
    var lastLimit: (shop: String, amount: Double?)?
    var lastBill: (name: String, amount: Double)?

    private func record(_ kind: ChangeKind, _ title: String, _ context: ModelContext) throws -> ChangeRecord {
        try HistoryEngine.record(kind: kind, actor: .keeper, title: (title, title), undo: nil, context: context)
    }

    func setPower(_ amount: Double, context: ModelContext) throws -> ChangeRecord {
        calls.append("setPower"); lastPower = amount
        return try record(.setPower, "setPower \(amount)", context)
    }
    func removePower(context: ModelContext) throws -> ChangeRecord {
        calls.append("removePower")
        return try record(.removePower, "removePower", context)
    }
    func setLimit(shop: String, amount: Double?, context: ModelContext) throws -> ChangeRecord {
        calls.append("setLimit"); lastLimit = (shop, amount)
        return try record(.setLimit, "setLimit \(shop)", context)
    }
    func postDueBill(name: String, amount: Double, context: ModelContext) throws -> ChangeRecord {
        calls.append("postDueBill"); lastBill = (name, amount)
        return try record(.postBill, "postDueBill \(name)", context)
    }
    func activeAwardIDs(for receiptID: UUID, context: ModelContext) -> [UUID] {
        calls.append("activeAwardIDs")
        return KeeperFacts.activeAwardIDs(onReceipt: receiptID, context: context)
    }
}

/// 一份种好稿图数据集的内存库 + 一个掌柜。
@MainActor
struct KeeperWorld {
    let container: ModelContainer
    let context: ModelContext
    let engine: KeeperEngine
    let spy: SpyKeeperActions
    let lang: String

    static var now: Date { MockupFixture.now }

    init(lang: String = "zh-Hans", available: Bool = true) throws {
        MockupFixture.apply(settings: ())
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: lang)
        let spy = SpyKeeperActions()
        self.spy = spy
        self.lang = lang
        engine = KeeperEngine(model: RulesOnlyKeeperModel(), actions: spy, readiness: { available },
                              clock: { MockupFixture.now }, lang: { lang })
    }

    func say(_ text: String) async -> KeeperOutcome {
        await engine.handle(text, context: context)
    }

    func transaction(_ id: UUID) -> Transaction? {
        (try? context.fetch(FetchDescriptor<Transaction>()))?.first { $0.id == id }
    }

    func cents(_ value: Double) -> Int { Int((value * 100).rounded()) }
}

// MARK: - 读回法的小工具

extension KeeperOutcome {
    var draft: ReceiptDraft? { if case .draft(let d, _) = self { return d }; return nil }
    var keeperLine: String? { if case .draft(_, let l) = self { return l }; return nil }
    var answer: KeeperAnswer? { if case .answer(let a) = self { return a }; return nil }
    var proposal: KeeperProposal? { if case .proposal(let p) = self { return p }; return nil }
    var sayText: String? { if case .say(let s) = self { return s }; return nil }
    var followUpQuestion: String? { if case .followUp(let q, _) = self { return q }; return nil }
    var followUpChips: [String] { if case .followUp(_, let c) = self { return c }; return [] }
    var isUnavailable: Bool { if case .unavailable = self { return true }; return false }

    /// 调试时印出来看（失败信息里带上）。
    var shape: String {
        switch self {
        case .draft(let d, let l): return "draft(\(d.merchant ?? "-") \(d.amount ?? -1) \(d.currencyCode) \(d.entry) shop=\(d.shopName ?? "-")) «\(l)»"
        case .answer(let a): return "answer(\(a.k) | \(a.big ?? "-") | \(a.text))"
        case .proposal(let p): return "proposal(\(p.kind) | \(p.summaryZh))"
        case .followUp(let q, let c): return "followUp(\(q) \(c))"
        case .say(let s): return "say(\(s))"
        case .unavailable: return "unavailable"
        case .present(let r): return "present(\(r))"
        }
    }
}
