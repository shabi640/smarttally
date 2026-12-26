//
//  StreetItemState.swift
//  finance · v7 数据层（P0-C1，契约 §1.3）
//
//  街上的东西：32 件目录是静态的（ItemsEngine.catalog，E4），这里只存每件的状态（`itemID` 唯一）。
//

import Foundation
import SwiftData

@Model
final class StreetItemState {
    var id: UUID
    @Attribute(.unique) var itemID: String
    /// 拿到的时刻；nil = 还没有。
    var ownedAt: Date?
    /// 应季件所属月 "2026-11"。
    var monthKey: String?
    /// 0…4（天上那件分四周点亮）。
    var litSegments: Int
    /// 挂在哪：sky lamp groundLeft groundRight window plaque；nil = 没挂。
    var slot: String?
    var updatedAt: Date

    init(id: UUID = UUID(),
         itemID: String,
         ownedAt: Date? = nil,
         monthKey: String? = nil,
         litSegments: Int = 0,
         slot: String? = nil,
         updatedAt: Date = StreetClock.now()) {
        self.id = id
        self.itemID = itemID
        self.ownedAt = ownedAt
        self.monthKey = monthKey
        self.litSegments = litSegments
        self.slot = slot
        self.updatedAt = updatedAt
    }
}

/// 六个位置（`StreetItemState.slot` 的合法值）。
enum StreetSlot: String, Codable, CaseIterable, Sendable {
    case sky, lamp, groundLeft, groundRight, window, plaque
}
