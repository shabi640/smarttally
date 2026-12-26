//
//  LegacyStorePurgeTests.swift
//  financeTests · v7 数据层（P0-C1）—— 旧库清除（临时目录，不碰真容器）
//

import Testing
import Foundation
@testable import finance

extension StreetDomainTests {

@Suite("LegacyStorePurge")
struct LegacyPurgeTests {

    private func makeDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "v7-purge-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func touch(_ url: URL) throws {
        try Data("x".utf8).write(to: url)
    }

    @Test func removesTheThreeFilesAndSupportDirOnly() throws {
        let group = try makeDir()
        let app = try makeDir()
        defer { try? FileManager.default.removeItem(at: group); try? FileManager.default.removeItem(at: app) }
        for name in ["default.store", "default.store-wal", "default.store-shm"] {
            try touch(group.appending(path: name))
            try touch(app.appending(path: name))
        }
        try FileManager.default.createDirectory(at: group.appending(path: ".default_SUPPORT/_EXTERNAL_DATA"),
                                                withIntermediateDirectories: true)
        try touch(group.appending(path: "street.store"))
        try touch(app.appending(path: "SmartTally-LatestBackup.json"))

        var marked: Date?
        let now = V7Test.date(2026, 11, 24, 9, 41)
        let report = LegacyStorePurge.runOnce(in: [group, app, group], now: now,
                                              isDone: { marked != nil }, markDone: { marked = $0 })
        #expect(!report.skipped)
        #expect(report.removed.count == 7)
        #expect(report.failed.isEmpty)
        #expect(report.markedDone)
        #expect(marked == now)
        let fm = FileManager.default
        for name in LegacyStorePurge.legacyFileNames {
            #expect(!fm.fileExists(atPath: group.appending(path: name).path))
            #expect(!fm.fileExists(atPath: app.appending(path: name).path))
        }
        #expect(fm.fileExists(atPath: group.appending(path: "street.store").path))
        #expect(fm.fileExists(atPath: app.appending(path: "SmartTally-LatestBackup.json").path))
    }

    /// 帮助要对用户说「从 Smart Tally 1.0 升级上来，账本原样留着」：1.0 和 1.1 的账本都叫 `street.store`，首启清旧库只许动 `default.store*`。
    /// App Group 目录和 App 自己的目录里各放真库的三个文件（`street.store` / `-wal` / `-shm`，每个文件内容各不相同）和要清的三个旧库文件，
    /// 清完旧库的三个文件没了、真库的三个文件还在而且一个字节没变。
    @Test func leavesTheLiveStreetStoreAndItsSidecarsUntouched() throws {
        let group = try makeDir()
        let app = try makeDir()
        defer { try? FileManager.default.removeItem(at: group); try? FileManager.default.removeItem(at: app) }
        let fm = FileManager.default
        let liveNames = ["street.store", "street.store-wal", "street.store-shm"]
        let oldNames = ["default.store", "default.store-wal", "default.store-shm"]
        var expected: [URL: Data] = [:]
        for (label, dir) in [("group", group), ("app", app)] {
            for name in liveNames {
                let url = dir.appending(path: name)
                let bytes = Data("live \(label) \(name) \u{0}\u{1}\u{2} 账本".utf8)
                try bytes.write(to: url)
                expected[url] = bytes
            }
            for name in oldNames { try touch(dir.appending(path: name)) }
        }
        var marked: Date?
        let report = LegacyStorePurge.runOnce(in: [group, app], now: V7Test.date(2026, 12, 6, 9, 41),
                                              isDone: { marked != nil }, markDone: { marked = $0 })
        #expect(report.removed.count == 6)
        #expect(report.failed.isEmpty)
        #expect(report.markedDone)
        for dir in [group, app] {
            for name in oldNames { #expect(!fm.fileExists(atPath: dir.appending(path: name).path)) }
        }
        #expect(expected.count == 6)
        for (url, bytes) in expected {
            #expect(fm.fileExists(atPath: url.path))
            #expect(try Data(contentsOf: url) == bytes)
        }
        let names = try fm.contentsOfDirectory(atPath: group.path).sorted()
        #expect(names == liveNames.sorted())
    }

    /// 真库的文件名（`StreetStoreLocation.storeURL()` 取的那个 URL 的最后一段）是 `street.store`，
    /// 它和 SQLite 的两个旁文件都不在旧库的名单里（名单里放进去哪一个，升级上来的账本就会被首启清掉）。
    @Test func theLiveStoreFileNameIsNotOnTheLegacyList() {
        let live = StreetStoreLocation.storeURL().lastPathComponent
        #expect(live == "street.store")
        #expect(StreetStoreLocation.storeFileName == "street.store")
        for suffix in ["", "-wal", "-shm"] {
            let name = live + suffix
            #expect(!LegacyStorePurge.legacyFileNames.contains(name))
        }
        for legacy in LegacyStorePurge.legacyFileNames {
            #expect(!legacy.hasPrefix(live))
        }
    }

    @Test func isIdempotent() throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try touch(dir.appending(path: "default.store"))
        var marked: Date?
        let first = LegacyStorePurge.runOnce(in: [dir], isDone: { marked != nil }, markDone: { marked = $0 })
        #expect(first.removed.count == 1)
        // 打过标：第二趟什么都不做。
        try touch(dir.appending(path: "default.store"))
        let second = LegacyStorePurge.runOnce(in: [dir], isDone: { marked != nil }, markDone: { marked = $0 })
        #expect(second.skipped)
        #expect(second.removed.isEmpty)
        #expect(FileManager.default.fileExists(atPath: dir.appending(path: "default.store").path))
        // 没打标但文件已经没了：照样成功、照样打标（删不存在的文件不算失败）。
        try FileManager.default.removeItem(at: dir.appending(path: "default.store"))
        var marked2: Date?
        let third = LegacyStorePurge.runOnce(in: [dir], isDone: { marked2 != nil }, markDone: { marked2 = $0 })
        #expect(!third.skipped)
        #expect(third.removed.isEmpty)
        #expect(third.markedDone)
        #expect(marked2 != nil)
    }

    @Test func legacyDirectoriesIncludeAppSupport() {
        let dirs = LegacyStorePurge.legacyDirectories()
        #expect(dirs.contains(URL.applicationSupportDirectory))
        #expect(LegacyStorePurge.legacyFileNames.contains("default.store"))
        #expect(LegacyStorePurge.legacyFileNames.contains("default.store-wal"))
        #expect(LegacyStorePurge.legacyFileNames.contains("default.store-shm"))
    }
}
}
