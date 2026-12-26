//
//  E5TestSupport.swift
//  financeTests · v7 引擎 E5（回执的撤销执行器 · 掌柜的规则 · 搜索）
//
//  三个套件（HistoryUndoTests / RulesEngineTests / SearchEngineTests）共用：
//  · `E5World`：一份全新的内存库 + 钉死的时钟 / 设置（稿图那一刻：2026-11-24 09:41、结账日 1 号、GBP、补记也盖章），用完复原；
//    事件总线清空后登记**真的** StampEngine 处理器（`StampEngine.handle`，不经 `install()`：那里有只登记一次的闩）
//    和一个事件记录器。套件都挂 `.v7Serial`（这些是进程级的全局状态）。
//  · 「照屏幕组的姿势」写几种回执（删小票、改金额、改备注…），用来产出 E1 / E2 之外的载荷。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
final class E5World {
    let container: ModelContainer
    let ctx: ModelContext
    let log = E5EventLog()

    private let savedNow: () -> Date
    private let savedBillingDay: Int
    private let savedHome: String
    private let savedFirstOpen: Date?
    private let savedLate: Bool

    /// - Parameters:
    ///   - fixture: true = 种稿图数据集（中文稿）；false = 空库。
    ///   - stamps: 登记 StampEngine 的处理器（发章 / 收章 / 翻回）。
    init(fixture: Bool = true, lang: String = "zh-Hans", billingDay: Int = 1, stamps: Bool = true) throws {
        container = try SharedModelContainer.makeInMemoryContainer()
        ctx = ModelContext(container)
        savedNow = StreetClock.now
        savedBillingDay = StreetSettings.billingDay
        savedHome = StreetSettings.homeCurrency
        savedFirstOpen = StreetSettings.firstOpenAt
        savedLate = StreetSettings.lateEntryStamps
        let pinned = MockupFixture.now
        StreetClock.now = { pinned }
        StreetSettings.billingDay = billingDay
        StreetSettings.homeCurrency = "GBP"
        StreetSettings.firstOpenAt = MockupFixture.firstOpenAt
        StreetSettings.lateEntryStamps = true
        StreetEvents.reset()
        if stamps {
            StreetEvents.on { event, context in StampEngine.handle(event, context: context) }
        }
        log.listen()
        if fixture { try MockupFixture.seed(into: ctx, lang: lang) }
    }

    func tearDown() {
        StreetClock.now = savedNow
        StreetSettings.billingDay = savedBillingDay
        StreetSettings.homeCurrency = savedHome
        StreetSettings.firstOpenAt = savedFirstOpen
        StreetSettings.lateEntryStamps = savedLate
        StreetEvents.reset()
    }

    // MARK: 读

    var transactions: [Transaction] { (try? ctx.fetch(FetchDescriptor<Transaction>())) ?? [] }
    var rules: [CategoryRule] { (try? ctx.fetch(FetchDescriptor<CategoryRule>())) ?? [] }
    var shops: [TransactionCategory] { (try? ctx.fetch(FetchDescriptor<TransactionCategory>())) ?? [] }
    var templates: [RecurringTemplate] { (try? ctx.fetch(FetchDescriptor<RecurringTemplate>())) ?? [] }
    var goals: [VaultGoal] { (try? ctx.fetch(FetchDescriptor<VaultGoal>())) ?? [] }
    var warranties: [WarrantyItem] { (try? ctx.fetch(FetchDescriptor<WarrantyItem>())) ?? [] }
    var items: [StreetItemState] { (try? ctx.fetch(FetchDescriptor<StreetItemState>())) ?? [] }
    var plans: [PowerPlan] { (try? ctx.fetch(FetchDescriptor<PowerPlan>())) ?? [] }
    var closes: [DayClose] { (try? ctx.fetch(FetchDescriptor<DayClose>())) ?? [] }
    var statements: [MonthStatement] { (try? ctx.fetch(FetchDescriptor<MonthStatement>())) ?? [] }
    var awards: [Award] { (try? ctx.fetch(FetchDescriptor<Award>())) ?? [] }
    var records: [ChangeRecord] { HistoryEngine.recent(limit: 0, context: ctx) }

    func tx(_ id: UUID) -> Transaction? { transactions.first { $0.id == id } }

    func shop(_ name: String) throws -> TransactionCategory {
        try #require(shops.first { $0.name == name })
    }

    func rule(_ merchant: String) throws -> CategoryRule {
        try #require(rules.first { $0.merchantKeyword == merchant })
    }

    func awards(of sourceID: UUID) -> [Award] { awards.filter { $0.sourceID == sourceID } }

    func dayClose(_ key: String) -> DayClose? { closes.first { $0.dayKey == key } }

    var stampCount: Int { StampEngine.stampCount(context: ctx) }
    var sealCount: Int { StampEngine.sealCount(context: ctx) }

    /// 最新一条某种回执（同一时刻按插入顺序取最后那条）。
    func latest(_ kind: ChangeKind) throws -> ChangeRecord {
        try #require(records.filter { $0.kind == kind.rawValue }.first)
    }

    /// 夹具里那条回执（按标题找；夹具的回执时间在 11.18–11.24，比钉死的「现在」还晚，别按位置找）。
    func fixtureRecord(_ titleZh: String) throws -> ChangeRecord {
        try #require(records.first { $0.titleZh == titleZh })
    }

    // MARK: 照屏幕组的姿势写回执（产出 E1 / E2 之外的载荷）

    /// 删一张小票（U2 · 47 屏，E1-NOTES ⑤-5 的姿势）：先取还算数的章 → 删 → `receiptDeleted`（StampEngine 收章）→
    /// 回执 undo `.restoreTransaction` + `.restoreAwards(ids)`，章 id 同时记进 `awardIDs`（总控 11-09：E7 的写法）。
    @discardableResult
    func deleteReceipt(_ t: Transaction) throws -> (record: ChangeRecord, awardIDs: [UUID]) {
        let id = t.id
        let ids = StampEngine.activeAwardIDs(sourceID: id, context: ctx)
        let snapshot = TransactionSnapshot(t)
        ctx.delete(t)
        StreetEvents.post(.receiptDeleted(id: id), context: ctx)
        let record = try HistoryEngine.record(kind: .deleteReceipt, actor: .me,
                                              title: ("删了 \(snapshot.merchant)", "Deleted \(snapshot.merchant)"),
                                              undo: UndoPlan(.restoreTransaction(snapshot), .restoreAwards(ids)),
                                              entityIDs: [id], awardIDs: ids, context: ctx)
        return (record, ids)
    }

    /// 新记一张（U2 · 08 屏）：落库 → `receiptWritten`（StampEngine 发章）→ 回执 undo `.deleteTransaction` + `.revokeAwards`。
    @discardableResult
    func addReceipt(_ amount: Double, shop: String, merchant: String, note: String? = nil,
                    date: Date? = nil) throws -> (tx: Transaction, record: ChangeRecord) {
        let at = date ?? StreetClock.now()
        let t = Transaction(amount: amount, currencyCode: "GBP", merchant: merchant, date: at, category: shop,
                            createdAt: StreetClock.now(), note: note, source: ReceiptSource.manual)
        ctx.insert(t)
        try ctx.save()
        StreetEvents.post(.receiptWritten(t), context: ctx)
        let ids = StampEngine.activeAwardIDs(sourceID: t.id, context: ctx)
        let record = try HistoryEngine.record(kind: .addReceipt, actor: .me,
                                              title: ("记了 \(merchant)", "Logged \(merchant)"),
                                              undo: UndoPlan(.deleteTransaction(id: t.id), .revokeAwards(ids)),
                                              entityIDs: [t.id], awardIDs: ids, context: ctx)
        return (t, record)
    }

    /// 改一张小票的字段（U2 · 60 改金额 / 39 改备注 / 40 改时间）：回执 undo `.patchTransaction(before)`。
    @discardableResult
    func patchReceipt(_ t: Transaction, kind: ChangeKind = .editAmount, awardIDs: [UUID] = [],
                      _ change: (Transaction) -> Void) throws -> ChangeRecord {
        let before = TransactionSnapshot(t)
        change(t)
        StreetEvents.post(.receiptPatched(t), context: ctx)
        return try HistoryEngine.record(kind: kind, actor: .me, title: ("改了 \(t.merchant)", "Edited \(t.merchant)"),
                                        undo: UndoPlan(.patchTransaction(before: before)),
                                        entityIDs: [t.id], awardIDs: awardIDs, context: ctx)
    }

    /// 只带一份手写载荷的回执（E3 / E4 / E6 的写法在本分支没有，载荷照契约手写）。
    @discardableResult
    func record(_ kind: ChangeKind, _ ops: UndoOp..., entityIDs: [UUID] = []) throws -> ChangeRecord {
        try HistoryEngine.record(kind: kind, actor: .me, title: ("\(kind.rawValue)", "\(kind.rawValue)"),
                                 undo: UndoPlan(ops: ops), entityIDs: entityIDs, context: ctx)
    }
}

/// 收事件用的盒子：按名字记下每一个事件（处理器是 escaping 的 @MainActor 闭包，捕获盒子比捕获 var 干净）。
@MainActor
final class E5EventLog {
    var names: [String] = []

    func listen() {
        StreetEvents.on { [weak self] event, _ in
            self?.names.append(E5EventLog.name(of: event))
        }
    }

    func clear() { names.removeAll() }

    static func name(of event: StreetEvent) -> String {
        switch event {
        case .receiptWritten(let t): return "written:\(t.id)"
        case .receiptPatched(let t): return "patched:\(t.id)"
        case .receiptDeleted(let id): return "deleted:\(id)"
        case .dayClosed(let d): return "dayClosed:\(d.dayKey)"
        case .dayReopened(let key): return "dayReopened:\(key)"
        case .statementGenerated: return "statement"
        case .powerChanged: return "power"
        case .limitChanged(let name): return "limit:\(name)"
        case .shopsChanged: return "shops"
        case .billsChanged: return "bills"
        case .awardsChanged: return "awards"
        case .historyChanged: return "history"
        case .settingsChanged(let key): return "settings:\(key)"
        }
    }
}

/// 稿图那一天的某个时刻。
func e5Date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
    MockupFixture.date(y, m, d, h, min)
}

/// 金额换成整数便士再比（Double 求和有尾差）。
func e5Cents(_ value: Double) -> Int { Int((value * 100).rounded()) }
