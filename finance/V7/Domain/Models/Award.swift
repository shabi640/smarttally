//
//  Award.swift
//  finance · v7 数据层（P0-C1，契约 §1.3）
//
//  章 / 封 / 结 / 满 / 守 / 存到了。一行一个。撤销 / 删小票时打 `revokedAt`，⛔ 不物理删
//  （回执撤销要能原样 restore）。
//  口径：章 = stamp + noteStamp（未撤销）；封 = seal；一张小票最多一个 stamp、一个 noteStamp（StampEngine 守）。
//

import Foundation
import SwiftData

enum AwardKind: String, Codable, CaseIterable, Sendable {
    /// 记一张小票 +1 章。
    case stamp
    /// 写一句（备注）再 +1 章。
    case noteStamp
    /// 收摊 +1 封。
    case seal
    /// 月结 +1 结。
    case monthClose
    /// 满：这一期每一天都收摊了。
    case monthFull
    /// 守：设了电力且守住。
    case monthHeld
    /// 存到了：金库目标这期存到了。
    case monthSaved

    /// 算进「章」的两种。
    static let stampKinds: [AwardKind] = [.stamp, .noteStamp]
}

@Model
final class Award {
    var id: UUID
    /// `AwardKind.rawValue`。
    var kind: String
    var earnedAt: Date
    /// "yyyy-MM-dd"（本地，`StreetClock.dayKey`）。
    var dayKey: String
    /// 月结类（monthClose / monthFull / monthHeld / monthSaved）才有：`PeriodEngine.key(for:)` 的格式。
    var periodKey: String?
    /// 小票 / DayClose / MonthStatement 的 id。
    var sourceID: UUID?
    /// 撤销 / 删小票时打标，不物理删。
    var revokedAt: Date?

    init(id: UUID = UUID(),
         kind: AwardKind = .stamp,
         earnedAt: Date = StreetClock.now(),
         dayKey: String? = nil,
         periodKey: String? = nil,
         sourceID: UUID? = nil,
         revokedAt: Date? = nil) {
        self.id = id
        self.kind = kind.rawValue
        self.earnedAt = earnedAt
        self.dayKey = dayKey ?? StreetClock.dayKey(earnedAt)
        self.periodKey = periodKey
        self.sourceID = sourceID
        self.revokedAt = revokedAt
    }
}

extension Award {
    /// 认得的档位；库里有不认识的串时为 nil（那一行不算进任何计数）。
    var awardKind: AwardKind? { AwardKind(rawValue: kind) }
    var isRevoked: Bool { revokedAt != nil }
    /// 算进「章」吗（stamp / noteStamp 且未撤销）。
    var countsAsStamp: Bool {
        guard revokedAt == nil, let k = awardKind else { return false }
        return AwardKind.stampKinds.contains(k)
    }
    /// 算进「封」吗（seal 且未撤销）。
    var countsAsSeal: Bool { revokedAt == nil && awardKind == .seal }
}
