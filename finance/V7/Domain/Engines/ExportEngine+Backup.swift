//
//  ExportEngine+Backup.swift
//  finance · v7 引擎（P1-E6：导出 / 备份）
//
//  v7 自己的 JSON 备份格式（用户决策 16：不兼容 1.0 的备份）。
//  · 顶上 `format = "smart-tally-v7"`、`version = 1`；认不出的格式 / 更新的版本一律拒（`restore` 只认这个）。
//  · 13 张表各一个数组（`StreetSchemaV1.models` 那 13 张）。九张有 §1.5 的快照（`TransactionSnapshot` …），直接用
//    （小票 R3 起多 `billID` / `taxNote` 两个键；这之前导出的备份没有这两个键，照样解得开、恢复成 nil；
//    S3 起再多 `splitTotal` / `splitPeople` 两个键，同理；恢复时这两格照 `OwedShareFacts.normalized` 归一，坏值折 nil）；
//    另外四张（章 / 月结单 / 告示 / 回执）契约没给快照，这里补四个同样口径的行类型（字段 = 模型全部存储字段，含 id），
//    嵌在 `ExportEngine` 里免得和别人撞名。
//  · 再带一小段设置（主币种、结账日、SINCE、引导完成时刻、四个开关）：换机恢复后「SINCE 08.01」「11.20 期」才对得上。
//  · 日期编码 `.deferredToDate`（参考时刻起的秒数，Double 原样往返）：ISO 8601 只到秒 / 毫秒，往返会把记账时刻削掉一截。
//

import Foundation
import SwiftData

extension ExportEngine {

    /// 一份完整备份。
    struct Backup: Codable {
        var format: String
        var version: Int
        var exportedAt: Date
        var settings: BackupSettings?
        var transactions: [TransactionSnapshot]
        var categories: [CategorySnapshot]
        var rules: [RuleSnapshot]
        var templates: [TemplateSnapshot]
        var awards: [AwardRow]
        var dayCloses: [DayCloseSnapshot]
        var statements: [StatementRow]
        var powerPlans: [PowerPlanSnapshot]
        var bulletinTasks: [BulletinRow]
        var itemStates: [ItemStateSnapshot]
        var changeRecords: [ChangeRow]
        var vaultGoals: [VaultGoalSnapshot]
        var warranties: [WarrantySnapshot]

        /// 13 张表各几行（53 屏导入前给用户看「进来了什么」、单测对数）。
        var counts: BackupCounts {
            BackupCounts(transactions: transactions.count, categories: categories.count, rules: rules.count,
                         templates: templates.count, awards: awards.count, dayCloses: dayCloses.count,
                         statements: statements.count, powerPlans: powerPlans.count,
                         bulletinTasks: bulletinTasks.count, itemStates: itemStates.count,
                         changeRecords: changeRecords.count, vaultGoals: vaultGoals.count,
                         warranties: warranties.count)
        }
    }

    /// 13 张表各几行。
    struct BackupCounts: Equatable, Sendable {
        var transactions = 0, categories = 0, rules = 0, templates = 0, awards = 0, dayCloses = 0
        var statements = 0, powerPlans = 0, bulletinTasks = 0, itemStates = 0, changeRecords = 0
        var vaultGoals = 0, warranties = 0

        var total: Int {
            transactions + categories + rules + templates + awards + dayCloses + statements + powerPlans
                + bulletinTasks + itemStates + changeRecords + vaultGoals + warranties
        }
    }

    /// 随备份走的设置（全部可选：缺了就不动本机那一格）。
    /// 1.1 拿掉了音效开关（`soundOn`）：这一格不再写、也不再读。1.0 导出的备份 `settings` 里带着的 `"soundOn"` 键
    /// 解码时被放过（`JSONDecoder` 不拒不认识的键，`decodeBackup` 没有别的严格检查），其余设置照常恢复；
    /// 1.1 导出的备份里没有这一格，1.0 读它时 `soundOn` 是可选的、缺了就是 nil（不改它自己那一格）——
    /// 格式号 `format` / `version` 没动。
    struct BackupSettings: Codable, Equatable {
        var homeCurrency: String?
        var billingDay: Int?
        var firstOpenAt: Date?
        var onboardingCompletedAt: Date?
        var closeReminderOn: Bool?
        var boardWeeklyRefreshOn: Bool?
        var locationOnReceipts: Bool?
        var lateEntryStamps: Bool?

        /// 现在的设置。
        static func current() -> BackupSettings {
            BackupSettings(homeCurrency: StreetSettings.homeCurrency,
                           billingDay: StreetSettings.billingDay,
                           firstOpenAt: StreetSettings.firstOpenAt,
                           onboardingCompletedAt: StreetSettings.onboardingCompletedAt,
                           closeReminderOn: StreetSettings.closeReminderOn,
                           boardWeeklyRefreshOn: StreetSettings.boardWeeklyRefreshOn,
                           locationOnReceipts: StreetSettings.locationOnReceipts,
                           lateEntryStamps: StreetSettings.lateEntryStamps)
        }

        /// 写回本机（只写备份里有的格）。返回改了的设置键（发 `settingsChanged` 用）。
        @discardableResult
        func apply() -> [String] {
            var changed: [String] = []
            if let homeCurrency, homeCurrency != StreetSettings.homeCurrency {
                StreetSettings.homeCurrency = homeCurrency
                changed.append("homeCurrency")
            }
            if let billingDay, StreetSettings.validBillingDays.contains(billingDay), billingDay != StreetSettings.billingDay {
                StreetSettings.billingDay = billingDay
                changed.append("billingDay")
            }
            if let firstOpenAt { StreetSettings.firstOpenAt = firstOpenAt }
            if let onboardingCompletedAt { StreetSettings.onboardingCompletedAt = onboardingCompletedAt }
            func toggle(_ value: Bool?, _ current: Bool, _ key: String, _ write: (Bool) -> Void) {
                guard let value, value != current else { return }
                write(value)
                changed.append(key)
            }
            toggle(closeReminderOn, StreetSettings.closeReminderOn, StreetSettings.Key.closeReminderOn) { StreetSettings.closeReminderOn = $0 }
            toggle(boardWeeklyRefreshOn, StreetSettings.boardWeeklyRefreshOn, StreetSettings.Key.boardWeeklyRefreshOn) { StreetSettings.boardWeeklyRefreshOn = $0 }
            toggle(locationOnReceipts, StreetSettings.locationOnReceipts, StreetSettings.Key.locationOnReceipts) { StreetSettings.locationOnReceipts = $0 }
            toggle(lateEntryStamps, StreetSettings.lateEntryStamps, StreetSettings.Key.lateEntryStamps) { StreetSettings.lateEntryStamps = $0 }
            return changed
        }
    }

    // MARK: - 契约没给快照的四张表

    /// 章 / 封 / 结（`Award`）。
    struct AwardRow: Codable, Hashable {
        var id: UUID
        var kind: String
        var earnedAt: Date
        var dayKey: String
        var periodKey: String?
        var sourceID: UUID?
        var revokedAt: Date?

        init(_ m: Award) {
            id = m.id; kind = m.kind; earnedAt = m.earnedAt; dayKey = m.dayKey
            periodKey = m.periodKey; sourceID = m.sourceID; revokedAt = m.revokedAt
        }

        func makeModel() -> Award {
            let m = Award(id: id, earnedAt: earnedAt, dayKey: dayKey, periodKey: periodKey,
                          sourceID: sourceID, revokedAt: revokedAt)
            m.kind = kind   // 原样保住（不认识的档位也不抹）
            return m
        }
    }

    /// 月结单（`MonthStatement`）。
    struct StatementRow: Codable, Hashable {
        var id: UUID
        var periodKey: String
        var currencyCode: String
        var periodStart: Date
        var periodEnd: Date
        var generatedAt: Date
        var total: Double
        var receiptCount: Int
        var closedDays: Int
        var daysInPeriod: Int
        var linesJSON: String
        var powerAmount: Double?
        var isFull: Bool
        var isHeld: Bool
        var isSaved: Bool
        var remark: String?

        init(_ m: MonthStatement) {
            id = m.id; periodKey = m.periodKey; currencyCode = m.currencyCode
            periodStart = m.periodStart; periodEnd = m.periodEnd; generatedAt = m.generatedAt
            total = m.total; receiptCount = m.receiptCount; closedDays = m.closedDays; daysInPeriod = m.daysInPeriod
            linesJSON = m.linesJSON; powerAmount = m.powerAmount
            isFull = m.isFull; isHeld = m.isHeld; isSaved = m.isSaved; remark = m.remark
        }

        func makeModel() -> MonthStatement {
            let m = MonthStatement(id: id, periodKey: periodKey, currencyCode: currencyCode,
                                   periodStart: periodStart, periodEnd: periodEnd, generatedAt: generatedAt,
                                   total: total, receiptCount: receiptCount, closedDays: closedDays,
                                   daysInPeriod: daysInPeriod, powerAmount: powerAmount,
                                   isFull: isFull, isHeld: isHeld, isSaved: isSaved, remark: remark)
            m.linesJSON = linesJSON   // 原样（不经 Line 重新排序编码）
            return m
        }
    }

    /// 告示（`BulletinTask`）。
    struct BulletinRow: Codable, Hashable {
        var id: UUID
        var weekKey: String
        var templateKey: String
        var titleZh: String
        var titleEn: String
        var detailZh: String
        var detailEn: String
        var goal: Int
        var progress: Int
        var doneAt: Date?
        var rewardItemID: String?
        var isAI: Bool
        var createdAt: Date

        init(_ m: BulletinTask) {
            id = m.id; weekKey = m.weekKey; templateKey = m.templateKey
            titleZh = m.titleZh; titleEn = m.titleEn; detailZh = m.detailZh; detailEn = m.detailEn
            goal = m.goal; progress = m.progress; doneAt = m.doneAt; rewardItemID = m.rewardItemID
            isAI = m.isAI; createdAt = m.createdAt
        }

        func makeModel() -> BulletinTask {
            BulletinTask(id: id, weekKey: weekKey, templateKey: templateKey, titleZh: titleZh, titleEn: titleEn,
                         detailZh: detailZh, detailEn: detailEn, goal: goal, progress: progress, doneAt: doneAt,
                         rewardItemID: rewardItemID, isAI: isAI, createdAt: createdAt)
        }
    }

    /// 回执（`ChangeRecord`），逆操作载荷原样带上（JSON 里是 base64）。
    struct ChangeRow: Codable, Hashable {
        var id: UUID
        var at: Date
        var actor: String
        var kind: String
        var titleZh: String
        var titleEn: String
        var detailZh: String?
        var detailEn: String?
        var payload: Data?
        var entityIDsJSON: String?
        var awardIDsJSON: String?
        var undoable: Bool
        var undoneAt: Date?

        init(_ m: ChangeRecord) {
            id = m.id; at = m.at; actor = m.actor; kind = m.kind
            titleZh = m.titleZh; titleEn = m.titleEn; detailZh = m.detailZh; detailEn = m.detailEn
            payload = m.payload; entityIDsJSON = m.entityIDsJSON; awardIDsJSON = m.awardIDsJSON
            undoable = m.undoable; undoneAt = m.undoneAt
        }

        func makeModel() -> ChangeRecord {
            let m = ChangeRecord(id: id, at: at, actor: actor, kind: kind, titleZh: titleZh, titleEn: titleEn,
                                 detailZh: detailZh, detailEn: detailEn, payload: payload,
                                 undoable: undoable, undoneAt: undoneAt)
            m.entityIDsJSON = entityIDsJSON
            m.awardIDsJSON = awardIDsJSON
            return m
        }
    }
}
