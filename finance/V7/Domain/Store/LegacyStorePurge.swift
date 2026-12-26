//
//  LegacyStorePurge.swift
//  finance · v7 数据层（P0-C1，契约 §1.1）
//
//  首启删掉 1.0 的库（用户决策 #4：不带 1.0 数据，直接删）。
//
//  1.0 的库是 `SharedModelContainer` 里一句 `ModelConfiguration(schema:isStoredInMemoryOnly: false)`
//  —— 没给名字（⇒ 文件名 `default.store`）、没给 URL、`groupContainer` 默认 `.automatic`：
//  · 有 App Group 权限（签名构建）→ `<App Group>/Library/Application Support/default.store`；
//  · 没有（`CODE_SIGNING_ALLOWED=NO` 的构建）→ `<App 沙盒>/Library/Application Support/default.store`。
//  两处都清。连带 SQLite 的 `-wal` / `-shm`，以及 Core Data 外部存储目录 `.default_SUPPORT`（1.0 没有
//  外部存储属性，通常不存在；在就一起删）。1.0 全仓再没有第二个 `ModelConfiguration`（2026-11-09 grep 过）。
//  ⛔ 不碰：v7 的 `street.store*`、自动备份 `Documents/SmartTally-LatestBackup.json`（用户看得见的文件；
//  1.0 留下的那份是 1.0 格式，v7 第一次写它（2026-11-24 起含退后台那一次）就换成 v7 备份格式，见 `LedgerAutoBackup`）。
//
//  幂等：`StreetSettings.legacyPurgedAt` 有值就不再跑；有文件删不掉时不打标，下次启动再试。
//  调度：StreetMaintenance（契约 §5.0）首帧之后调用，⛔ 别在 App init 里同步做。
//

import Foundation

enum LegacyStorePurge {

    /// 1.0 可能留下的文件 / 目录名。
    static let legacyFileNames = ["default.store", "default.store-wal", "default.store-shm", ".default_SUPPORT"]

    struct Report: Equatable {
        /// 已经清过（`legacyPurgedAt` 有值），什么都没做。
        var skipped: Bool = false
        var removed: [URL] = []
        var failed: [URL] = []
        /// 这一趟打了「清完了」的标。
        var markedDone: Bool = false
    }

    /// 要扫的目录：App Group 的 `Library/Application Support`、App Group 根（防御）、App 自己的 Application Support。
    static func legacyDirectories(fileManager: FileManager = .default) -> [URL] {
        var dirs: [URL] = []
        if let groupSupport = StreetStoreLocation.groupApplicationSupportURL(fileManager: fileManager) {
            dirs.append(groupSupport)
        }
        if let groupRoot = StreetStoreLocation.groupContainerURL(fileManager: fileManager) {
            dirs.append(groupRoot)
        }
        dirs.append(StreetStoreLocation.appApplicationSupportURL)
        return dirs
    }

    /// 生产入口：扫真目录，标记记在 `StreetSettings.legacyPurgedAt`。
    @discardableResult
    static func runOnce() -> Report {
        runOnce(in: legacyDirectories(),
                isDone: { StreetSettings.legacyPurgedAt != nil },
                markDone: { StreetSettings.legacyPurgedAt = $0 })
    }

    /// 可注入版本（测试用临时目录 + 本地标记）。
    @discardableResult
    static func runOnce(in directories: [URL],
                        fileManager: FileManager = .default,
                        now: Date = StreetClock.now(),
                        isDone: () -> Bool,
                        markDone: (Date) -> Void) -> Report {
        guard !isDone() else { return Report(skipped: true) }
        var report = Report()
        var seen = Set<String>()
        for dir in directories where seen.insert(dir.standardizedFileURL.path).inserted {
            for name in legacyFileNames {
                let url = dir.appending(path: name)
                guard fileManager.fileExists(atPath: url.path) else { continue }
                do {
                    try fileManager.removeItem(at: url)
                    report.removed.append(url)
                } catch {
                    report.failed.append(url)
                }
            }
        }
        if report.failed.isEmpty {
            markDone(now)
            report.markedDone = true
        }
        return report
    }
}
