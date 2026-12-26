//
//  E3TestSupport.swift
//  financeTests · v7 引擎 E3（固定账单 · 进账 · 金库 · 欠条）—— 测试小工具
//
//  · 四个套件都标 `@MainActor`：事件总线只在主线程投递（`StreetEvents` 文件头），而且同步的 MainActor 测试
//    彼此不会交错 —— `StreetClock` / `StreetEvents` / `StreetSettings` 这些进程级状态因此不会被同批的另外三个套件踩。
//  · `FakeStamps`：替 E1 的 StampEngine 站岗 —— `receiptWritten` 发一枚 stamp（AA 伴行、"settlement-adjust" 例外，
//    照 E1 简报的规则），`receiptDeleted` 收章。用来验「处理器发出的章进了回执的 awardIDs / 撤销载荷」。
//  · `FakeUndo`：替 E5 的撤销执行器站岗 —— 照契约「逆序执行 ops」把 E3 用到的几种 op 退回去，
//    用来验「撤销载荷是完整的：退回去之后库和原来一样」。真执行器在 E5 的 `HistoryEngine+Undo.swift`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

enum E3Test {

    /// 一份全新的内存库（`StreetSchemaV1`）。⚠️ 调用方要把 container 拿住。
    static func store() throws -> (ModelContainer, ModelContext) {
        let container = try SharedModelContainer.makeInMemoryContainer()
        return (container, ModelContext(container))
    }

    /// 内存库 + 九家默认店。
    static func storeWithShops() throws -> (ModelContainer, ModelContext) {
        let (container, ctx) = try store()
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: ctx)
        return (container, ctx)
    }

    /// 内存库 + 稿图数据集（中文稿）。
    static func fixture() throws -> (ModelContainer, ModelContext) {
        let (container, ctx) = try store()
        try MockupFixture.seed(into: ctx, lang: "zh-Hans")
        return (container, ctx)
    }

    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        MockupFixture.date(y, m, d, h, min)
    }

    /// 金额换成整数便士再比。
    static func cents(_ value: Double) -> Int { Int((value * 100).rounded()) }

    static func transactions(_ ctx: ModelContext) -> [Transaction] {
        (try? ctx.fetch(FetchDescriptor<Transaction>())) ?? []
    }

    static func transaction(_ id: UUID, _ ctx: ModelContext) -> Transaction? {
        transactions(ctx).first { $0.id == id }
    }

    static func templates(_ ctx: ModelContext) -> [RecurringTemplate] {
        (try? ctx.fetch(FetchDescriptor<RecurringTemplate>())) ?? []
    }

    static func awards(_ ctx: ModelContext) -> [Award] {
        (try? ctx.fetch(FetchDescriptor<Award>())) ?? []
    }

    static func shopCount(_ ctx: ModelContext) -> Int {
        (try? ctx.fetchCount(FetchDescriptor<TransactionCategory>())) ?? 0
    }

    /// 回执载荷里有哪几种 op（按名字）。
    static func opNames(_ record: ChangeRecord) -> [String] {
        (record.undoPlan?.ops ?? []).map { op in
            switch op {
            case .deleteTransaction: return "deleteTransaction"
            case .restoreTransaction: return "restoreTransaction"
            case .patchTransaction: return "patchTransaction"
            case .patchTemplate: return "patchTemplate"
            case .deleteTemplate: return "deleteTemplate"
            case .restoreTemplate: return "restoreTemplate"
            case .patchVaultGoal: return "patchVaultGoal"
            case .deleteVaultGoal: return "deleteVaultGoal"
            case .restoreVaultGoal: return "restoreVaultGoal"
            case .revokeAwards: return "revokeAwards"
            case .restoreAwards: return "restoreAwards"
            default: return "other"
            }
        }
    }

    /// 一个时刻：一个月里的某天，用来把 `StreetSettings.billingDay` 钉在 1（自然月）后复原。
    static func withNaturalMonth(_ body: () throws -> Void) rethrows {
        let saved = StreetSettings.billingDay
        StreetSettings.billingDay = 1
        defer { StreetSettings.billingDay = saved }
        try body()
    }
}

/// 替 E1 站岗的章（见文件头）。
@MainActor
final class FakeStamps {
    private(set) var written: [UUID] = []
    private(set) var patched: [UUID] = []
    private(set) var deleted: [UUID] = []
    private(set) var billsChanged = 0

    /// 清掉别的处理器、登记自己（处理器强引用 self：登记着就活着）。⚠️ 测试结尾 `defer { StreetEvents.reset() }`，
    /// 别把假章留给后面别的套件。
    init() {
        StreetEvents.reset()
        StreetEvents.on { event, ctx in self.handle(event, ctx) }
    }

    private func handle(_ event: StreetEvent, _ ctx: ModelContext) {
        switch event {
        case .receiptWritten(let tx):
            written.append(tx.id)
            guard eligible(tx) else { return }
            ctx.insert(Award(kind: .stamp, earnedAt: tx.createdAt, sourceID: tx.id))
            grantNoteStamp(tx, ctx)
        case .receiptPatched(let tx):
            patched.append(tx.id)
            if eligible(tx) { grantNoteStamp(tx, ctx) }
        case .receiptDeleted(let id):
            deleted.append(id)
            let target: UUID? = id
            let rows = (try? ctx.fetch(FetchDescriptor<Award>(predicate: #Predicate { $0.sourceID == target }))) ?? []
            for award in rows where award.revokedAt == nil { award.revokedAt = StreetClock.now() }
        case .billsChanged:
            billsChanged += 1
        default:
            break
        }
    }

    /// E1 的判据：AA 欠条伴行、报销差额回店不盖章。
    private func eligible(_ tx: Transaction) -> Bool {
        !(tx.splitSourceID != nil && tx.kind == .loanOut) && tx.source != "settlement-adjust"
    }

    /// 写了一句（备注非空）且还没有「写了一句」那一枚 ⇒ 补一枚（E1 在 receiptWritten / receiptPatched 都这么做）。
    private func grantNoteStamp(_ tx: Transaction, _ ctx: ModelContext) {
        guard TransactionManager.normalizedNote(tx.note) != nil else { return }
        let target: UUID? = tx.id
        let noteKind = AwardKind.noteStamp.rawValue
        let existing = (try? ctx.fetch(FetchDescriptor<Award>(
            predicate: #Predicate { $0.sourceID == target && $0.kind == noteKind }))) ?? []
        guard !existing.contains(where: { $0.revokedAt == nil }) else { return }
        ctx.insert(Award(kind: .noteStamp, earnedAt: tx.createdAt, sourceID: tx.id))
    }
}

/// 替 E5 站岗的撤销执行器（只认 E3 用到的 op；见文件头）。
enum FakeUndo {

    struct Unsupported: Error {}

    static func apply(_ record: ChangeRecord, context: ModelContext) throws {
        guard let plan = record.undoPlan else { throw Unsupported() }
        for op in plan.ops.reversed() {
            switch op {
            case .deleteTransaction(let id):
                if let tx = E3Test.transaction(id, context) { context.delete(tx) }
            case .restoreTransaction(let snapshot):
                snapshot.insert(into: context)
            case .patchTransaction(let before):
                if let tx = E3Test.transaction(before.id, context) { before.apply(to: tx) }
            case .patchTemplate(let before):
                if let row = E3Test.templates(context).first(where: { $0.id == before.id }) { before.apply(to: row) }
            case .deleteTemplate(let id):
                if let row = E3Test.templates(context).first(where: { $0.id == id }) { context.delete(row) }
            case .restoreTemplate(let snapshot):
                snapshot.insert(into: context)
            case .patchVaultGoal(let before):
                if let goal = VaultEngine.goal(id: before.id, context: context) { before.apply(to: goal) }
            case .deleteVaultGoal(let id):
                if let goal = VaultEngine.goal(id: id, context: context) { context.delete(goal) }
            case .restoreVaultGoal(let snapshot):
                snapshot.insert(into: context)
            case .revokeAwards(let ids):
                for award in E3Test.awards(context) where ids.contains(award.id) { award.revokedAt = StreetClock.now() }
            case .restoreAwards(let ids):
                for award in E3Test.awards(context) where ids.contains(award.id) { award.revokedAt = nil }
            default:
                throw Unsupported()
            }
        }
        try context.save()
    }
}
