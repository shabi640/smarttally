//
//  StampEngine.swift
//  finance · v7 引擎 E1（契约 §5.1；UI-SPEC §3.1 第 3–4 点、§3.3、§8「记好 / 写了一句 / 补记 / 删了一张小票」）
//
//  章：每一张新小票落库 +1 章（`stamp`），写了非空的一句（首次）再 +1 章（`noteStamp`）；每张小票各最多一枚。
//  · 谁发：监听 `StreetEvent.receiptWritten`（手记、掌柜、快捷指令、账单自动打、进账、存取、收到了 / 还了 —— 契约 §1.5）。
//  · 不发：AA 的欠条伴行（`splitSourceID != nil` 且 `loanOut`）、报销差额回店的调整行（`source == "settlement-adjust"`）、
//    补记且「补记也盖章」关着（`StreetSettings.lateEntryStamps == false`）。这三条对 `noteStamp` 同样适用。
//  · 收：`receiptDeleted` → 那张小票的章全部打 `revokedAt`（不物理删）；撤销删除由回执的 `UndoPlan`（`.restoreAwards`）
//    带回来，或由补发的 `receiptWritten` 把同一枚章翻回来（不多发）。
//  · 改不扣：备注被清空不收章（UI-SPEC 16 屏「补记也盖章 · 不扣不加」、§3.14「改金额 … 章不动」）。
//  · 章挂在哪一天（`Award.dayKey`）：**小票那一天**（不是记账那一刻）—— 今天 09:12 补记昨天的 Nando's，那枚章算 11.23，
//    01 屏今天才是「3 张小票 · 3 个章」；改了小票日期（40 屏）章跟着挪。`earnedAt` 仍是发章那一刻。
//  · 计数：`stampCount` / `sealCount` 只数 `revokedAt == nil`；`todayStamps` = `dayKey == 今天` 的章。
//

import Foundation
import SwiftData

enum StampEngine {

    /// 报销差额回店那一行的 `source`（契约 §5.1；`ReceiptSource` 里没有这一档，口径以契约为准）。
    static let settlementAdjustSource = "settlement-adjust"

    // MARK: - 登记

    /// 登记事件处理器（壳启动时 `EngineRegistry.installAll()` 调；重复调只登记一次，`StreetEvents.reset()` 之后能再装）。
    /// ⚠️ 键是 "StampEngine.on" 而不是 "StampEngine"：`EngineRegistry` 外面已经包了一层同名的 installOnce，
    /// 里外同名的话里面那层永远不跑（T，2026-11-09）。
    static func install() {
        StreetEvents.installOnce("StampEngine.on") {
            StreetEvents.on { event, context in
                StampEngine.handle(event, context: context)
            }
        }
    }

    /// 事件 → 章。`install` 登记的就是它；单测直接调（不碰全局的处理器表）。
    /// 处理器不能抛：失败只在 DEBUG 打一行，账照记、章少一枚（`backfill` 下次补上）。
    static func handle(_ event: StreetEvent, env: PeriodEngine.Env = .current, context: ModelContext) {
        var changed = false
        do {
            switch event {
            case .receiptWritten(let tx):
                changed = try grant(.stamp, for: tx, env: env, context: context) != nil
                changed = try grant(.noteStamp, for: tx, env: env, context: context) != nil || changed
            case .receiptPatched(let tx):
                changed = try followReceiptDay(tx, context: context)
                changed = try grant(.noteStamp, for: tx, env: env, context: context) != nil || changed
            case .receiptDeleted(let id):
                let revoked = try revokeQuietly(sourceID: id, kinds: AwardKind.stampKinds, env: env, context: context)
                changed = !revoked.isEmpty
            default:
                break
            }
        } catch {
            #if DEBUG
            print("StampEngine.handle failed: \(error)")
            #endif
        }
        if changed { StreetEvents.post(.awardsChanged, context: context) }
    }

    // MARK: - 发章

    /// 一张新小票的章。不该发（例外 / 已经有一枚）返回 nil；同一张小票的章被收过又回来时，翻回原来那一枚（不多发）。
    @discardableResult
    static func awardStamp(for tx: Transaction, env: PeriodEngine.Env = .current,
                           context: ModelContext) throws -> Award? {
        let award = try grant(.stamp, for: tx, env: env, context: context)
        if award != nil { StreetEvents.post(.awardsChanged, context: context) }
        return award
    }

    /// 写了一句（备注 trim 后非空）再一枚。每张小票只发一次：清空再写不再发。
    @discardableResult
    static func awardNoteStamp(for tx: Transaction, env: PeriodEngine.Env = .current,
                               context: ModelContext) throws -> Award? {
        let award = try grant(.noteStamp, for: tx, env: env, context: context)
        if award != nil { StreetEvents.post(.awardsChanged, context: context) }
        return award
    }

    /// 这张小票能不能盖章（stamp 与 noteStamp 同一个判据）。
    static func isEligible(_ tx: Transaction, lateEntryStamps: Bool) -> Bool {
        if tx.splitSourceID != nil && tx.kind == .loanOut { return false }   // AA 欠条伴行：只有「我的那份」盖章
        if tx.source == settlementAdjustSource { return false }              // 报销差额回店：是挪账，不是新记一张
        if tx.isLateEntry && !lateEntryStamps { return false }
        return true
    }

    private static func grant(_ kind: AwardKind, for tx: Transaction, env: PeriodEngine.Env,
                              context: ModelContext) throws -> Award? {
        guard isEligible(tx, lateEntryStamps: env.lateEntryStamps) else { return nil }
        if kind == .noteStamp, TransactionManager.normalizedNote(tx.note) == nil { return nil }
        let existing = awards(sourceID: tx.id, kinds: [kind], context: context)
        if existing.contains(where: { $0.revokedAt == nil }) { return nil }
        let award: Award
        if let old = existing.first {
            old.revokedAt = nil
            old.dayKey = tx.dayKey
            award = old
        } else {
            award = Award(kind: kind, earnedAt: env.now, dayKey: tx.dayKey, sourceID: tx.id)
            context.insert(award)
        }
        try save(context)
        return award
    }

    /// 小票日期改了（40 屏）：它的章跟着挪到新的那一天。
    private static func followReceiptDay(_ tx: Transaction, context: ModelContext) throws -> Bool {
        let stale = awards(sourceID: tx.id, kinds: AwardKind.stampKinds, context: context)
            .filter { $0.revokedAt == nil && $0.dayKey != tx.dayKey }
        guard !stale.isEmpty else { return false }
        for award in stale { award.dayKey = tx.dayKey }
        try save(context)
        return true
    }

    // MARK: - 收章 / 恢复

    /// 把 `sourceID`（小票 / 日结单 / 月结单）名下这几种还没收的章收回（打 `revokedAt`），返回这次收的。
    @discardableResult
    static func revoke(sourceID: UUID, kinds: [AwardKind], env: PeriodEngine.Env = .current,
                       context: ModelContext) throws -> [Award] {
        let hits = try revokeQuietly(sourceID: sourceID, kinds: kinds, env: env, context: context)
        if !hits.isEmpty { StreetEvents.post(.awardsChanged, context: context) }
        return hits
    }

    private static func revokeQuietly(sourceID: UUID, kinds: [AwardKind], env: PeriodEngine.Env,
                                      context: ModelContext) throws -> [Award] {
        let hits = awards(sourceID: sourceID, kinds: kinds, context: context).filter { $0.revokedAt == nil }
        guard !hits.isEmpty else { return [] }
        for award in hits { award.revokedAt = env.now }
        try save(context)
        return hits
    }

    /// 把这几枚翻回来（`revokedAt = nil`）。撤销删除 / 撤销收摊用；没收过的原样。
    static func restore(awardIDs: [UUID], context: ModelContext) throws {
        guard !awardIDs.isEmpty else { return }
        let ids = awardIDs
        let descriptor = FetchDescriptor<Award>(predicate: #Predicate { ids.contains($0.id) })
        let rows = (try? context.fetch(descriptor)) ?? []
        var changed = false
        for award in rows where award.revokedAt != nil {
            award.revokedAt = nil
            changed = true
        }
        guard changed else { return }
        try save(context)
        StreetEvents.post(.awardsChanged, context: context)
    }

    // MARK: - 读

    /// `sourceID` 名下的章（含已收的）；`kinds` 给了就只要这几种。
    static func awards(sourceID: UUID, kinds: [AwardKind]? = nil, context: ModelContext) -> [Award] {
        let sid: UUID? = sourceID
        let descriptor = FetchDescriptor<Award>(predicate: #Predicate { $0.sourceID == sid },
                                                sortBy: [SortDescriptor(\.earnedAt)])
        let rows = (try? context.fetch(descriptor)) ?? []
        guard let kinds else { return rows }
        let raw = Set(kinds.map(\.rawValue))
        return rows.filter { raw.contains($0.kind) }
    }

    /// `sourceID` 名下还算数的章的 id（回执 `awardIDs` / 删小票弹层「这张的章收回」用）。
    static func activeAwardIDs(sourceID: UUID, context: ModelContext) -> [UUID] {
        awards(sourceID: sourceID, context: context).filter { $0.revokedAt == nil }.map(\.id)
    }

    /// 章的总数（stamp + noteStamp，未撤销）。
    static func stampCount(context: ModelContext) -> Int {
        let stamp = AwardKind.stamp.rawValue, note = AwardKind.noteStamp.rawValue
        let descriptor = FetchDescriptor<Award>(predicate: #Predicate {
            ($0.kind == stamp || $0.kind == note) && $0.revokedAt == nil
        })
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    /// 封的总数（未撤销）。
    static func sealCount(context: ModelContext) -> Int {
        let seal = AwardKind.seal.rawValue
        let descriptor = FetchDescriptor<Award>(predicate: #Predicate { $0.kind == seal && $0.revokedAt == nil })
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    /// 某一天（`Award.dayKey`）的章数。
    static func stampCount(dayKey: String, context: ModelContext) -> Int {
        let stamp = AwardKind.stamp.rawValue, note = AwardKind.noteStamp.rawValue
        let descriptor = FetchDescriptor<Award>(predicate: #Predicate {
            $0.dayKey == dayKey && ($0.kind == stamp || $0.kind == note) && $0.revokedAt == nil
        })
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    /// 今天的章（01 屏「3 个章」、04 屏贴纸「今天 5 章」）。
    static func todayStamps(env: PeriodEngine.Env = .current, context: ModelContext) -> Int {
        stampCount(dayKey: StreetClock.dayKey(env.now), context: context)
    }

    /// 一段日子里的封（10 屏页眉「22 封」= 本期）：封的 `dayKey`（收的是哪一天）落在 `[start, end)` 里。
    static func sealCount(in range: Range<Date>, context: ModelContext) -> Int {
        let seal = AwardKind.seal.rawValue
        let lo = StreetClock.dayKey(range.lowerBound)
        let hi = StreetClock.dayKey(range.upperBound.addingTimeInterval(-1))
        let descriptor = FetchDescriptor<Award>(predicate: #Predicate { $0.kind == seal && $0.revokedAt == nil })
        let rows = (try? context.fetch(descriptor)) ?? []
        return rows.filter { $0.dayKey >= lo && $0.dayKey <= hi }.count
    }

    // MARK: - 补发

    /// 安全网：`createdAt ∈ [since, env.now]`、一枚章都没有（连收过的都没有）的小票补发 stamp / noteStamp，返回补了几枚。
    ///
    /// 为什么要有：极速记账那几条 intent（Apple Pay 快捷指令、一句话记账、截图记账）直接走 `TransactionManager.save`，
    /// 不发 `receiptWritten`；后台启动时处理器也可能还没登记。由 `StreetMaintenance` 带上「上次补到哪」调一次。
    /// ⚠️ `since` 必须是上次补完的时刻（首次 = 开街那一刻）：往前补会把夹具 / 导入的历史一起盖章。
    @discardableResult
    static func backfill(since: Date, env: PeriodEngine.Env = .current, context: ModelContext) throws -> Int {
        let until = env.now
        guard since <= until else { return 0 }
        let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.createdAt >= since && $0.createdAt <= until })
        let rows = (try? context.fetch(descriptor)) ?? []
        var count = 0
        for tx in rows where awards(sourceID: tx.id, kinds: AwardKind.stampKinds, context: context).isEmpty {
            if try grant(.stamp, for: tx, env: env, context: context) != nil { count += 1 }
            if try grant(.noteStamp, for: tx, env: env, context: context) != nil { count += 1 }
        }
        if count > 0 { StreetEvents.post(.awardsChanged, context: context) }
        return count
    }

    // MARK: - 内部

    private static func save(_ context: ModelContext) throws {
        guard context.hasChanges else { return }
        try LedgerWriteGate.ensureWritable(context)
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
