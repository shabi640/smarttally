//
//  BulletinTask.swift
//  finance · v7 数据层（P0-C1，契约 §1.3）
//
//  告示：一周一批（周一起，`weekKey` = ISO 周 "2026-W48"）。题库与结算在 BulletinEngine（E4）。
//

import Foundation
import SwiftData

@Model
final class BulletinTask {
    var id: UUID
    /// ISO 8601 周："2026-W48"（`StreetClock.weekKey`）。
    var weekKey: String
    /// BulletinEngine 题库键；AI 题为 "ai"。
    var templateKey: String
    var titleZh: String
    var titleEn: String
    var detailZh: String
    var detailEn: String
    var goal: Int
    var progress: Int
    var doneAt: Date?
    /// 街上的东西目录 id（ItemsEngine.catalog）。
    var rewardItemID: String?
    var isAI: Bool
    var createdAt: Date

    init(id: UUID = UUID(),
         weekKey: String,
         templateKey: String,
         titleZh: String,
         titleEn: String,
         detailZh: String = "",
         detailEn: String = "",
         goal: Int = 1,
         progress: Int = 0,
         doneAt: Date? = nil,
         rewardItemID: String? = nil,
         isAI: Bool = false,
         createdAt: Date = StreetClock.now()) {
        self.id = id
        self.weekKey = weekKey
        self.templateKey = templateKey
        self.titleZh = titleZh
        self.titleEn = titleEn
        self.detailZh = detailZh
        self.detailEn = detailEn
        self.goal = goal
        self.progress = progress
        self.doneAt = doneAt
        self.rewardItemID = rewardItemID
        self.isAI = isAI
        self.createdAt = createdAt
    }
}

extension BulletinTask {
    static let aiTemplateKey = "ai"
    var isDone: Bool { doneAt != nil }
}
