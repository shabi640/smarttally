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
