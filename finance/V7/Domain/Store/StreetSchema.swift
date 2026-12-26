//
//  StreetSchema.swift
//  finance · v7 数据层（P0-C1，契约 §1.1）
//
//  v7 全新的库：保留的四张表（已按契约 §1.2 扩字段）+ 九张新表。**没有迁移计划**（用户决策 #4：
//  不带 1.0 数据，直接删 —— 旧库由 `LegacyStorePurge` 清掉）。
//
//  ⚠️ 以后要改模型：先把 V1 冻结成嵌套副本（实体名与顶层同名），再新建 `StreetSchemaV2` + 迁移计划。
//     今天 V1 直接指向顶层活定义，是因为磁盘上还没有任何一份 V1 的库需要被迁移。
//  · R3（2026-11-09 修轮）例外一次：`Transaction` 直接在 V1 里加了两个可选格 `billID` / `taxNote`（库还没上架，总控简报定的）。
//    同一个版本号下加可选属性，SwiftData 打开旧库时做轻量迁移（加两列、旧行这两格是 nil）；旧库能开的实测与单测
//    （`StreetSchemaR3Tests`：按 R3 之前的模型建盘上库 → 用今天的 V1 打开）记在 docs/v7/R3-NOTES.md。上架之后不许再这样改。
//  · S3（2026-11-12 第三轮）同样例外一次（总控裁定）：`Transaction` 再加两个可选格 `splitTotal` / `splitPeople`
//    （别人付的 AA 的一共 / 几个人，只写在那张我的那份上；读写走 `OwedShareFacts`）。旧库能开的单测是 `StreetSchemaS3Tests`
//    （按加这两格之前的模型建盘上库 → 用今天的 V1 打开：旧行这两格是 nil、别的格不变、写得进存得住），记在 docs/v7/ai/S3-NOTES.md。
//

import Foundation
import SwiftData

enum StreetSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [Transaction.self, TransactionCategory.self, CategoryRule.self, RecurringTemplate.self,
         Award.self, DayClose.self, MonthStatement.self, PowerPlan.self, BulletinTask.self,
         StreetItemState.self, ChangeRecord.self, VaultGoal.self, WarrantyItem.self]
    }
}

/// v7 的库放在哪。
enum StreetStoreLocation {
    /// 文件名（契约 §1.1）。
    static let storeFileName = "street.store"

    /// App Group 容器的根（`group.personal.finance`）；没有 App Group 权限（未签名构建）时为 nil。
    static func groupContainerURL(fileManager: FileManager = .default) -> URL? {
        fileManager.containerURL(forSecurityApplicationGroupIdentifier: StreetSettings.appGroupID)
    }

    /// App Group 容器里的 `Library/Application Support` —— 与 SwiftData 默认（`groupContainer: .automatic`）
    /// 放 1.0 `default.store` 的那个目录是同一个。
    static func groupApplicationSupportURL(fileManager: FileManager = .default) -> URL? {
        groupContainerURL(fileManager: fileManager)?
            .appending(path: "Library/Application Support", directoryHint: .isDirectory)
    }

    /// App 自己沙盒里的 `Library/Application Support`（拿不到 App Group 时的退路，也是 1.0 未签名构建放库的地方）。
    static var appApplicationSupportURL: URL { URL.applicationSupportDirectory }

    /// `street.store` 的完整路径：App Group 优先，拿不到退 App 自己的 Application Support。
    static func storeURL(fileManager: FileManager = .default) -> URL {
        let dir = groupApplicationSupportURL(fileManager: fileManager) ?? appApplicationSupportURL
        return dir.appending(path: storeFileName, directoryHint: .notDirectory)
    }
}
