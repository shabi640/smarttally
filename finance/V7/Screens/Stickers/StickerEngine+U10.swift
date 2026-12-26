//
//  StickerEngine+U10.swift
//  finance · v7 屏幕组 U10 —— 保修柜缺的一个写入口：「放回保修柜」（把收进「过保的」那一件拿回来）
//
//  E6 给了 `addWarranty / updateWarranty / archiveWarranty / deleteWarranty / archiveExpired`，没有反向的「拿回来」。
//  68 屏打开一件过保收着的东西时，底下给「放回保修柜」（按错了「过保了 · 收起来」、或者保修延了）：`archivedAt = nil`，
//  记一条可撤销的回执（`.patchWarranty(before:)`，同 `archiveWarranty` 的姿势），改完调 `warrantiesChanged`（重排提醒）。
//  ⚠️ 到期日已经过了的放回来，下次维护任务（`archiveExpired`）又会收进去 —— 所以只在「保到的日子还没过」时给这个口子（UI 判）。
//

import Foundation
import SwiftData

extension StickerEngine {

    /// 放回保修柜（`archivedAt = nil`）。
    @discardableResult
    static func unarchiveWarranty(_ item: WarrantyItem, actor: ChangeActor = .me,
                                  context: ModelContext) throws -> ChangeRecord {
        guard !SharedModelContainer.shared.isDegraded else { throw LedgerIntentError.databaseUnavailable }
        guard item.archivedAt != nil else { throw Refusal.unchanged }
        let before = WarrantySnapshot(item)
        item.archivedAt = nil
        do {
            let record = try HistoryEngine.record(
                kind: .editWarranty, actor: actor,
                title: (zh: "放回保修柜 · \(item.name)", en: "Back to Warranties · \(item.name)"),
                undo: UndoPlan(.patchWarranty(before: before)), entityIDs: [item.id], context: context)
            if Thread.isMainThread {
                MainActor.assumeIsolated { warrantiesChanged?(context) }
            }
            return record
        } catch {
            before.apply(to: item)
            throw error
        }
    }

    /// 能不能放回去：收着的、而且保到的日子还没过（过了的放回来也会被维护任务再收进去）。
    static func canUnarchive(_ item: WarrantyItem, now: Date = StreetClock.now()) -> Bool {
        item.archivedAt != nil && item.until > now
    }
}
