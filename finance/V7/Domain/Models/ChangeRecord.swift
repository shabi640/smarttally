//
//  ChangeRecord.swift
//  finance · v7 数据层（P0-C1，契约 §1.3）
//
//  回执：每一次改动一行（52 屏最近 20 条可见，全可撤销）。写入走 `HistoryEngine.record`（§1.5），
//  逆操作载荷 `payload` = `UndoPlan` 的 JSON。
//

import Foundation
import SwiftData

@Model
final class ChangeRecord {
    var id: UUID
    var at: Date
    /// `ChangeActor.rawValue`："keeper" | "me" | "auto"。
    var actor: String
    /// `ChangeKind.rawValue`。
    var kind: String
    var titleZh: String
    var titleEn: String
    var detailZh: String?
    var detailEn: String?
    /// 逆操作 JSON（`UndoPlan`）。nil = 不可撤销。
    var payload: Data?
    /// 涉及的 id 列表 `["UUID", …]`；读写走 `entityIDs`。
    var entityIDsJSON: String?
    /// 这次改动发出的章 / 封，撤销时一起 revoke；读写走 `awardIDs`。
    var awardIDsJSON: String?
    var undoable: Bool
    var undoneAt: Date?

    init(id: UUID = UUID(),
         at: Date = StreetClock.now(),
         actor: String,
         kind: String,
         titleZh: String,
         titleEn: String,
         detailZh: String? = nil,
         detailEn: String? = nil,
         payload: Data? = nil,
         entityIDs: [UUID] = [],
         awardIDs: [UUID] = [],
         undoable: Bool = false,
         undoneAt: Date? = nil) {
        self.id = id
        self.at = at
        self.actor = actor
        self.kind = kind
        self.titleZh = titleZh
        self.titleEn = titleEn
        self.detailZh = detailZh
        self.detailEn = detailEn
        self.payload = payload
        self.entityIDsJSON = entityIDs.isEmpty ? nil : V7JSON.encode(entityIDs)
        self.awardIDsJSON = awardIDs.isEmpty ? nil : V7JSON.encode(awardIDs)
        self.undoable = undoable
        self.undoneAt = undoneAt
    }
}

extension ChangeRecord {
    /// `entityIDsJSON` 的结构化读写；空数组存 nil。
    var entityIDs: [UUID] {
        get { V7JSON.decode([UUID].self, from: entityIDsJSON) ?? [] }
        set { entityIDsJSON = newValue.isEmpty ? nil : V7JSON.encode(newValue) }
    }

    /// `awardIDsJSON` 的结构化读写；空数组存 nil。
    var awardIDs: [UUID] {
        get { V7JSON.decode([UUID].self, from: awardIDsJSON) ?? [] }
        set { awardIDsJSON = newValue.isEmpty ? nil : V7JSON.encode(newValue) }
    }

    var isUndone: Bool { undoneAt != nil }
    // `changeKind` / `changeActor` / `undoPlan` 三个读口在 `Engines/HistoryEngine.swift`（枚举与载荷类型住在那边）。
}
