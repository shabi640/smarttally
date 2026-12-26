//
//  HistoryEngine.swift
//  finance · v7 基础件（P0-C1，契约 §1.5）
//
//  回执的核心：**只做记录与读取**。撤销的执行器由 E5 写在 `HistoryEngine+Undo.swift`（读 `UndoPlan`）。
//
//  用法（所有引擎同一个姿势）：先改库 → 再 `record`（record 会 save 一次，把你此前的改动和这条回执
//  一起落库；save 失败整趟 rollback，改动与回执同生共死）。
//  `undo == nil` ⇒ 这条回执不可撤销（`undoable = false`）。
//  降级（账本库没打开、退成了空的内存库）时 `record` 一律回滚并抛 `databaseUnavailable`（见 `LedgerWriteGate`）。
//

import Foundation
import SwiftData

/// 谁做的改动。rawValue 进库（`ChangeRecord.actor`）。
enum ChangeActor: String, Codable, CaseIterable, Sendable {
    case keeper, me, auto
}

/// 改了什么。rawValue 进库（`ChangeRecord.kind`）—— 改名等于改契约。
enum ChangeKind: String, Codable, CaseIterable, Sendable {
    case addReceipt, editAmount, editTime, editNote, editShop, deleteReceipt, addSticker, removeSticker
    /// 小票页 PHOTO 那一行加 / 换 / 去掉一张照片（`ReceiptWriter.editPhoto`，1.1）。1.0 读到会当不认识（`changeKind == nil`）。
    case editPhoto
    case closeDay, reopenDay, generateStatement
    case setPower, removePower, setLimit, removeLimit
    case addShop, renameShop, mergeShops, closeShop, reopenShop, reorderShops
    case addBill, editBill, stopBill, resumeBill, deleteBill, postBill, skipBill
    case addIncome, vaultSave, vaultWithdraw, addGoal, editGoal, deleteGoal
    case settleIOU, claimPaid, claimDropped, addIOU, editIOU, deleteIOU
    case addRule, editRule, deleteRule, moveHistory
    case addWarranty, editWarranty, deleteWarranty
    case hangItem, setBillingDay, undo
}

enum HistoryEngine {

    /// 记一条回执。`at = StreetClock.now()`；`payload = JSONEncoder(undo)`；`undo == nil` ⇒ 不可撤销。
    /// ⚠️ 会 `save` 一次（连同调用方此前未保存的改动）；失败时 rollback 后抛出。
    @discardableResult
    static func record(kind: ChangeKind, actor: ChangeActor,
                       title: (zh: String, en: String), detail: (zh: String, en: String)? = nil,
                       undo: UndoPlan?, entityIDs: [UUID] = [], awardIDs: [UUID] = [],
                       context: ModelContext) throws -> ChangeRecord {
        try LedgerWriteGate.ensureWritable(context)
        let payload = try undo.map { try JSONEncoder().encode($0) }
        let record = ChangeRecord(at: StreetClock.now(),
                                  actor: actor.rawValue,
                                  kind: kind.rawValue,
                                  titleZh: title.zh,
                                  titleEn: title.en,
                                  detailZh: detail?.zh,
                                  detailEn: detail?.en,
                                  payload: payload,
                                  entityIDs: entityIDs,
                                  awardIDs: awardIDs,
                                  undoable: undo != nil)
        context.insert(record)
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return record
    }

    /// 最近的回执，按 `at` 降序（同一时刻按 id 定序，免得列表跳）。含已撤销的（52 屏「已撤销」那一行）。
    static func recent(limit: Int = 20, context: ModelContext) -> [ChangeRecord] {
        var descriptor = FetchDescriptor<ChangeRecord>(sortBy: [SortDescriptor(\.at, order: .reverse)])
        if limit > 0 { descriptor.fetchLimit = limit }
        return (try? context.fetch(descriptor)) ?? []
    }

    /// 只留最新的 `keeping` 条，更老的**物理删**（屏上只看 20 条，留 200 条给撤销链与排查）。
    static func trim(keeping: Int = 200, context: ModelContext) throws {
        let all = (try? context.fetch(FetchDescriptor<ChangeRecord>(
            sortBy: [SortDescriptor(\.at, order: .reverse)]))) ?? []
        guard all.count > max(keeping, 0) else { return }
        try LedgerWriteGate.ensureWritable(context)
        for record in all.dropFirst(max(keeping, 0)) { context.delete(record) }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}

extension ChangeRecord {
    /// 认得的改动类型；库里有不认识的串时为 nil。
    var changeKind: ChangeKind? { ChangeKind(rawValue: kind) }
    /// 认得的操作者；不认识的串为 nil。
    var changeActor: ChangeActor? { ChangeActor(rawValue: actor) }
    /// 逆操作载荷（没有 / 解不开 = nil）。
    var undoPlan: UndoPlan? {
        guard let payload else { return nil }
        return try? JSONDecoder().decode(UndoPlan.self, from: payload)
    }
}
