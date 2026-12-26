//
//  LedgerRestoreTests.swift
//  financeTests · v7 引擎：「从备份恢复」的数据层（POST-1.0 4.1，`LedgerRestore`，文件头在 `LedgerRestoreEngine.swift`）
//
//  钉的是：
//  · 找自动备份：写成 v7 格式的找得到（文件名 / 导出时刻 / 各表行数）；旧格式（1.0 的 `LedgerSnapshot`）/ 没有 / 坏的 / 版本太新 / 内容有坏行 ⇒ nil。
//  · 重建（账本没打开）：乱字节的坏库 + 一份好备份 ⇒ 坏文件（含 `-wal` / `-shm`）逐字节原样躺进隔离目录、原路径新库打得开且行数对、
//    进程内「要完全退出再打开」标记置上；没有库文件 ⇒ 直接建；原库其实打得开 ⇒ 什么都不动；坏备份 ⇒ 抛错且磁盘上什么都没碰；
//    新建库失败 / 挪到一半失败 ⇒ 挪走的原样挪回、新建的删干净；连挪回去也失败 ⇒ 抛 `rollbackIncomplete`；同一秒的隔离目录重名 ⇒ 加后缀。
//  · `ExportEngine.restoreVerified(postsEvents:)`：拆出来的内部函数，`false` 不发事件、`true` 照旧发（原来的 `restore(from:context:)` 现有测试一条没改）。
//
//  ⚠️ 一律在自己的临时目录里做（`FileManager.temporaryDirectory/ledger-restore-<UUID>`，用完只删它）；每条都显式传 `storeURL`，
//  ⛔ 绝不走 `rebuild` 默认的 `SharedModelContainer.shared.storeURL` —— 真的 App Group / Documents / 真库一个字节都摸不到。
//  ⚠️ 哪几条碰真的 SwiftData：「新库建出来、打开能读」那几步都用真的（`rebuildQuarantines…` / `rebuildWithoutAnyStoreFile` / `collidingQuarantineName…`
//     的建库一步；`rebuildLeavesAStoreThatOpensNow` 先真建一个盘上库再让 `rebuild` 去探它）。**只有 `rebuildOnARealUnreadableStore…` 那一条**靠
//     「真的 SwiftData 打不开一份乱字节的库文件」这个事实（SQLite 头不对 ⇒ 抛错）—— 它开头先单独断言了这个前提；
//     别的「打不开」都是注入的 `openContainer`、「挪不动」都是 `FileManager` 子类造的，不依赖 SwiftData 的脾气。
//  挂 `.v7Serial`（`restoreVerified` 会写 `StreetSettings` 与事件处理器表这类进程级状态）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 小工具

/// 注入的 `openContainer` 用来表示「打不开 / 建不出来」。
private struct TestOpenFailure: Error {}

/// 失败那一档要的 `moveItem`：按调用次序（从 1 数）让指定的几次抛错，其余照常。
private final class FlakyMoveFileManager: FileManager {
    var failingMoves: Set<Int> = []
    private(set) var moveCalls = 0

    override func moveItem(at srcURL: URL, to dstURL: URL) throws {
        moveCalls += 1
        if failingMoves.contains(moveCalls) { throw CocoaError(.fileWriteUnknown) }
        try super.moveItem(at: srcURL, to: dstURL)
    }
}

private final class EventTally {
    var count = 0
}

/// 一份新的临时目录（用完由调用方 defer 删掉）。
private func makeTempDirectory() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("ledger-restore-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

/// 一份「不是 SQLite」的乱字节（约 9 KB；每个 tag 内容不同，用来分辨哪个文件是哪个）。
private func junk(_ tag: String) -> Data {
    Data(String(repeating: "this is not a SQLite database -- \(tag) -- ", count: 200).utf8)
}

private func listing(_ dir: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
}

/// 夹具账本（稿图数据集）导出的一份好备份 + 它的各表行数。
private func goodBackup() throws -> (data: Data, counts: ExportEngine.BackupCounts) {
    let (container, ctx) = try E6Test.fixture()
    _ = container
    let data = try ExportEngine.backupJSON(context: ctx)
    return (data, try ExportEngine.makeBackup(context: ctx).counts)
}

/// 同一份夹具账本导出的 1.0 格式文件（`LedgerSnapshot`，没有 `format` 那一格）。
private func legacySnapshotBytes() throws -> Data {
    let (container, ctx) = try E6Test.fixture()
    _ = container
    return try LedgerExport.makeEncoder().encode(try LedgerExport.snapshot(context: ctx))
}

private let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)     // 2027-01-15 08:00:00 UTC
private let fixedFolderName = "20270115-080000"

// MARK: - 套件

@Suite(.v7Serial)
@MainActor
struct LedgerRestoreTests {

    // MARK: 找自动备份

    @Test("找自动备份：v7 格式的找得到，文件名、导出时刻、各表行数都对")
    func findsAV7AutoBackup() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let good = try goodBackup()
        try good.data.write(to: dir.appendingPathComponent("SmartTally-LatestBackup.json"))

        let found = try #require(LedgerRestore.findAutoBackup(directory: dir))
        #expect(found.fileName == "SmartTally-LatestBackup.json")
        #expect(found.counts == good.counts)
        #expect(found.counts.transactions > 0)
        #expect(found.exportedAt == (try ExportEngine.decodeBackup(good.data)).exportedAt)
        #expect(found.exportedDayKey == StreetClock.dayKey(found.exportedAt))
        #expect(found.url.lastPathComponent == LedgerAutoBackup.fileName)
    }

    @Test("找自动备份：`LedgerAutoBackup.write` 真写出来的文件找得到，行数与手动导出的备份一致")
    func findsWhatLedgerAutoBackupWrites() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        let dir = try makeTempDirectory()
        LedgerAutoBackup.testTargetDirectory = dir
        defer {
            LedgerAutoBackup.testTargetDirectory = nil
            try? FileManager.default.removeItem(at: dir)
        }

        LedgerAutoBackup.write(context: ctx)
        LedgerAutoBackup.flush()

        let found = try #require(LedgerRestore.findAutoBackup(directory: dir))
        #expect(found.fileName == "SmartTally-LatestBackup.json")      // 字面量（⛔ 不插值，理由同 `LedgerBackupFileNameTests`）
        #expect(found.counts == (try ExportEngine.makeBackup(context: ctx)).counts)
        #expect(found.counts.transactions > 0)
    }

    @Test("找自动备份：没有 / 1.0 的旧格式 / 乱字节 / CSV / 版本太新 / 有坏行 ⇒ 一律 nil")
    func findReturnsNilForAnythingButAGoodV7Backup() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("SmartTally-LatestBackup.json")

        // 没有这个文件。
        #expect(LedgerRestore.findAutoBackup(directory: dir) == nil)
        // 目录里只有别的名字（⛔ 不做旧文件名回落）。
        try goodBackup().data.write(to: dir.appendingPathComponent("PayLog-LatestBackup.json"))
        #expect(LedgerRestore.findAutoBackup(directory: dir) == nil)

        // 1.0 的格式（真的 `LedgerSnapshot`：改版前自动备份写的就是它）。
        let legacy = try legacySnapshotBytes()
        #expect(String(decoding: legacy, as: UTF8.self).contains("\"format\"") == false)
        try legacy.write(to: file)
        #expect(LedgerRestore.findAutoBackup(directory: dir) == nil)

        // 乱字节、CSV、更新的版本。
        try junk("auto").write(to: file)
        #expect(LedgerRestore.findAutoBackup(directory: dir) == nil)
        try Data("\u{FEFF}date,merchant,amount\r\n2026-11-24,Pret,3.20\r\n".utf8).write(to: file)
        #expect(LedgerRestore.findAutoBackup(directory: dir) == nil)
        try Data(#"{"format":"smart-tally-v7","version":99}"#.utf8).write(to: file)
        #expect(LedgerRestore.findAutoBackup(directory: dir) == nil)

        // 是 v7 的格式但内容有坏行（两张小票同一个 id）：整份不认。
        let (container, ctx) = try E6Test.fixture()
        _ = container
        var backup = try ExportEngine.makeBackup(context: ctx)
        backup.transactions.append(backup.transactions[0])
        try ExportEngine.encoder().encode(backup).write(to: file)
        #expect(LedgerRestore.findAutoBackup(directory: dir) == nil)

        // 对照：换回好的就找得到（上面这些 nil 不是目录 / 文件名写错了）。
        try goodBackup().data.write(to: file)
        #expect(LedgerRestore.findAutoBackup(directory: dir) != nil)
    }

    // MARK: 重建 · 成功

    @Test("重建：坏库（含 -wal / -shm）逐字节原样挪进隔离目录，原路径新库打得开、行数对，要完全退出再打开的标记置上")
    func rebuildQuarantinesTheBrokenStoreAndImportsTheBackup() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        LedgerRestore.testResetNeedsFullQuit()
        defer { LedgerRestore.testResetNeedsFullQuit() }

        let store = dir.appendingPathComponent("street.store")
        let sidecars = ["street.store": junk("main"), "street.store-wal": junk("wal"), "street.store-shm": junk("shm")]
        for (name, bytes) in sidecars { try bytes.write(to: dir.appendingPathComponent(name)) }
        let good = try goodBackup()
        #expect(LedgerRestore.needsFullQuit == false)
        // 第一次打开（「再试着打开原来的库」）注入成「打不开」，之后（在原路径新建）用真的 SwiftData ——
        // 这一条因此不依赖 SwiftData 怎么对待乱字节；那件事单独由下一条钉。
        var calls = 0
        let opener: LedgerRestore.OpenContainer = { url in
            calls += 1
            if calls == 1 { throw TestOpenFailure() }
            return try LedgerRestore.openProductionContainer(at: url)
        }

        let outcome = try LedgerRestore.rebuild(from: good.data, storeURL: store, now: fixedNow, openContainer: opener)

        #expect(outcome == .rebuilt(good.counts))
        #expect(calls == 2)
        #expect(LedgerRestore.needsFullQuit)

        // 坏文件：三个都在隔离目录里、逐字节相同。
        let quarantine = dir.appendingPathComponent("StoreQuarantine", isDirectory: true)
            .appendingPathComponent(fixedFolderName, isDirectory: true)
        #expect(listing(quarantine) == ["street.store", "street.store-shm", "street.store-wal"])
        for (name, bytes) in sidecars {
            #expect(try Data(contentsOf: quarantine.appendingPathComponent(name)) == bytes)
        }
        #expect(listing(dir.appendingPathComponent("StoreQuarantine", isDirectory: true)) == [fixedFolderName])

        // 原路径上是一个新的、真能打开的库，行数与备份一致；它不是那份乱字节。
        #expect(try Data(contentsOf: store) != sidecars["street.store"])
        let container = try SharedModelContainer.makeContainer(storeURL: store)
        #expect(try ExportEngine.makeBackup(context: ModelContext(container)).counts == good.counts)
    }

    @Test("重建：真的 SwiftData 打不开一份乱字节的库文件 ⇒ 默认的打开函数走「打不开」那一支，照样重建成功（坏文件原样在隔离目录里）")
    func rebuildOnARealUnreadableStoreWithTheDefaultOpener() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        LedgerRestore.testResetNeedsFullQuit()
        defer { LedgerRestore.testResetNeedsFullQuit() }

        let store = dir.appendingPathComponent("street.store")
        try junk("main").write(to: store)
        // 前提：真的 SwiftData 对这份乱字节抛错（SQLite 头不对）。这一句红了，说明前提变了、下面那些全不用看。
        #expect(throws: (any Error).self) { _ = try SharedModelContainer.makeContainer(storeURL: store) }
        #expect(try Data(contentsOf: store) == junk("main"))

        let good = try goodBackup()
        let outcome = try LedgerRestore.rebuild(from: good.data, storeURL: store, now: fixedNow)

        #expect(outcome == .rebuilt(good.counts))
        let quarantined = dir.appendingPathComponent("StoreQuarantine", isDirectory: true)
            .appendingPathComponent(fixedFolderName, isDirectory: true).appendingPathComponent("street.store")
        #expect(try Data(contentsOf: quarantined) == junk("main"))
        let container = try SharedModelContainer.makeContainer(storeURL: store)
        #expect(try ExportEngine.makeBackup(context: ModelContext(container)).counts == good.counts)
    }

    @Test("重建：库文件根本不在 ⇒ 没有东西要挪、不建隔离目录，直接建库导入")
    func rebuildWithoutAnyStoreFile() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        LedgerRestore.testResetNeedsFullQuit()
        defer { LedgerRestore.testResetNeedsFullQuit() }

        let store = dir.appendingPathComponent("street.store")
        let good = try goodBackup()
        var openCalls = 0
        let counting: LedgerRestore.OpenContainer = { url in
            openCalls += 1
            return try LedgerRestore.openProductionContainer(at: url)
        }

        let outcome = try LedgerRestore.rebuild(from: good.data, storeURL: store, now: fixedNow, openContainer: counting)

        #expect(outcome == .rebuilt(good.counts))
        #expect(openCalls == 1)                    // 只开了建库那一次：没有「试打开一个不存在的库」那一步（它会当场新建一个空库）
        #expect(!listing(dir).contains("StoreQuarantine"))
        #expect(LedgerRestore.needsFullQuit)
        let container = try SharedModelContainer.makeContainer(storeURL: store)
        #expect(try ExportEngine.makeBackup(context: ModelContext(container)).counts == good.counts)
    }

    @Test("重建：同一秒的隔离目录已经有了 ⇒ 换一个带后缀的名字，已有的那份原样不动")
    func collidingQuarantineNameGetsASuffix() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        LedgerRestore.testResetNeedsFullQuit()
        defer { LedgerRestore.testResetNeedsFullQuit() }

        let store = dir.appendingPathComponent("street.store")
        try junk("second").write(to: store)
        var calls = 0
        let opener: LedgerRestore.OpenContainer = { url in
            calls += 1
            if calls == 1 { throw TestOpenFailure() }           // 探一下：打不开
            return try LedgerRestore.openProductionContainer(at: url)
        }
        let root = dir.appendingPathComponent("StoreQuarantine", isDirectory: true)
        let earlier = root.appendingPathComponent(fixedFolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: earlier, withIntermediateDirectories: true)
        try junk("first").write(to: earlier.appendingPathComponent("street.store"))

        try LedgerRestore.rebuild(from: try goodBackup().data, storeURL: store, now: fixedNow, openContainer: opener)

        #expect(listing(root) == [fixedFolderName, fixedFolderName + "-2"])
        #expect(try Data(contentsOf: earlier.appendingPathComponent("street.store")) == junk("first"))
        #expect(try Data(contentsOf: root.appendingPathComponent(fixedFolderName + "-2").appendingPathComponent("street.store")) == junk("second"))
    }

    // MARK: 重建 · 什么都不动

    @Test("重建：原来的库这回打得开 ⇒ 返回「现在能打开了」，什么都不动、不挪、不导、不置标记")
    func rebuildLeavesAStoreThatOpensNow() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        LedgerRestore.testResetNeedsFullQuit()
        defer { LedgerRestore.testResetNeedsFullQuit() }

        let store = dir.appendingPathComponent("street.store")
        do {
            let container = try SharedModelContainer.makeContainer(storeURL: store)
            let ctx = ModelContext(container)
            ctx.insert(Transaction(amount: 3.20, merchant: "Mine", date: Date()))
            try ctx.save()
        }
        let good = try goodBackup()
        #expect(good.counts.transactions > 1)

        let outcome = try LedgerRestore.rebuild(from: good.data, storeURL: store, now: fixedNow)

        #expect(outcome == .storeOpensNow)
        #expect(LedgerRestore.needsFullQuit == false)
        #expect(!listing(dir).contains("StoreQuarantine"))
        // 库里还是原来那一行，备份里的行没有被导进来。
        let container = try SharedModelContainer.makeContainer(storeURL: store)
        let rows = try ModelContext(container).fetch(FetchDescriptor<Transaction>())
        #expect(rows.map(\.merchant) == ["Mine"])
    }

    @Test("重建：备份没通过核查 ⇒ 抛现成的几档，坏库原地不动、没有隔离目录、连「打开库」都没试过")
    func rebuildRejectsABadBackupWithoutTouchingTheDisk() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        LedgerRestore.testResetNeedsFullQuit()
        defer { LedgerRestore.testResetNeedsFullQuit() }

        let store = dir.appendingPathComponent("street.store")
        let originals = ["street.store": junk("main"), "street.store-wal": junk("wal")]
        for (name, bytes) in originals { try bytes.write(to: dir.appendingPathComponent(name)) }
        var openCalls = 0
        let opener: LedgerRestore.OpenContainer = { _ in
            openCalls += 1
            throw TestOpenFailure()
        }

        func attempt(_ data: Data, expecting failure: ImportEngine.Failure) throws {
            #expect(throws: failure) {
                try LedgerRestore.rebuild(from: data, storeURL: store, now: fixedNow, openContainer: opener)
            }
        }
        try attempt(Data("hello".utf8), expecting: .notV7Backup)
        try attempt(try legacySnapshotBytes(), expecting: .notV7Backup)                                  // 1.0 的备份
        try attempt(Data("\u{FEFF}date,merchant,amount\r\n".utf8), expecting: .csvNotSupported)
        try attempt(Data(#"{"format":"smart-tally-v7","version":99}"#.utf8), expecting: .newerVersion)
        var duplicated = try { () throws -> ExportEngine.Backup in
            let (container, ctx) = try E6Test.fixture()
            _ = container
            return try ExportEngine.makeBackup(context: ctx)
        }()
        duplicated.transactions.append(duplicated.transactions[0])
        try attempt(try ExportEngine.encoder().encode(duplicated), expecting: .corrupted)

        #expect(openCalls == 0)
        #expect(listing(dir) == ["street.store", "street.store-wal"])
        for (name, bytes) in originals { #expect(try Data(contentsOf: dir.appendingPathComponent(name)) == bytes) }
        #expect(LedgerRestore.needsFullQuit == false)
    }

    // MARK: 重建 · 失败回滚

    @Test("重建：新建库失败（留下半截文件）⇒ 抛 saveFailed，坏库挪回原处、半截文件删干净、隔离目录也不留")
    func failedCreateRestoresTheBrokenStoreAndRemovesTheNewFiles() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        LedgerRestore.testResetNeedsFullQuit()
        defer { LedgerRestore.testResetNeedsFullQuit() }

        let store = dir.appendingPathComponent("street.store")
        let originals = ["street.store": junk("main"), "street.store-wal": junk("wal"), "street.store-shm": junk("shm")]
        for (name, bytes) in originals { try bytes.write(to: dir.appendingPathComponent(name)) }
        var calls = 0
        let opener: LedgerRestore.OpenContainer = { url in
            calls += 1
            if calls == 1 { throw TestOpenFailure() }           // 第一次是「再试着打开原来的库」：还是打不开
            // 第二次是「在原路径新建」：建到一半留下几个文件，然后失败。
            try Data("partial".utf8).write(to: url)
            try Data("partial-wal".utf8).write(to: URL(fileURLWithPath: url.path + "-wal"))
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent().appendingPathComponent(".street_SUPPORT"),
                                                    withIntermediateDirectories: true)
            throw TestOpenFailure()
        }

        #expect(throws: ImportEngine.Failure.saveFailed) {
            try LedgerRestore.rebuild(from: try goodBackup().data, storeURL: store, now: fixedNow, openContainer: opener)
        }

        #expect(calls == 2)
        #expect(listing(dir) == ["street.store", "street.store-shm", "street.store-wal"])      // 没有半截文件、没有 .street_SUPPORT、没有 StoreQuarantine
        for (name, bytes) in originals { #expect(try Data(contentsOf: dir.appendingPathComponent(name)) == bytes) }
        #expect(LedgerRestore.needsFullQuit == false)
    }

    @Test("重建：挪到一半失败 ⇒ 抛 saveFailed，已经挪走的那一个挪回原处，本机一字节没变")
    func failedSetAsideHalfwayMovesEverythingBack() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        LedgerRestore.testResetNeedsFullQuit()
        defer { LedgerRestore.testResetNeedsFullQuit() }

        let store = dir.appendingPathComponent("street.store")
        let originals = ["street.store": junk("main"), "street.store-wal": junk("wal"), "street.store-shm": junk("shm")]
        for (name, bytes) in originals { try bytes.write(to: dir.appendingPathComponent(name)) }
        let flaky = FlakyMoveFileManager()
        flaky.failingMoves = [2]                                  // 第一个（库文件）挪成了，第二个（-wal）失败
        let neverOpens: LedgerRestore.OpenContainer = { _ in throw TestOpenFailure() }

        #expect(throws: ImportEngine.Failure.saveFailed) {
            try LedgerRestore.rebuild(from: try goodBackup().data, storeURL: store, fileManager: flaky, now: fixedNow,
                                      openContainer: neverOpens)
        }

        #expect(flaky.moveCalls == 3)                             // 挪 -> 挪（失败）-> 把第一个挪回来
        #expect(listing(dir) == ["street.store", "street.store-shm", "street.store-wal"])
        for (name, bytes) in originals { #expect(try Data(contentsOf: dir.appendingPathComponent(name)) == bytes) }
        #expect(LedgerRestore.needsFullQuit == false)
    }

    @Test("重建：挪到一半失败、连挪回去也失败 ⇒ 抛 rollbackIncomplete，说清隔离目录在哪、哪个文件没放回去")
    func failedSetAsideAndFailedRollbackSaysSo() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        LedgerRestore.testResetNeedsFullQuit()
        defer { LedgerRestore.testResetNeedsFullQuit() }

        let store = dir.appendingPathComponent("street.store")
        let originals = ["street.store": junk("main"), "street.store-wal": junk("wal")]
        for (name, bytes) in originals { try bytes.write(to: dir.appendingPathComponent(name)) }
        let flaky = FlakyMoveFileManager()
        flaky.failingMoves = [2, 3]                               // -wal 挪不动，回滚时把库文件挪回来也失败
        let neverOpens: LedgerRestore.OpenContainer = { _ in throw TestOpenFailure() }

        var caught: LedgerRestore.Failure?
        do {
            try LedgerRestore.rebuild(from: try goodBackup().data, storeURL: store, fileManager: flaky, now: fixedNow,
                                      openContainer: neverOpens)
            Issue.record("本来应该抛 rollbackIncomplete")
        } catch let failure as LedgerRestore.Failure {
            caught = failure
        } catch {
            Issue.record("抛的不是 LedgerRestore.Failure：\(error)")
        }

        guard case .rollbackIncomplete(let quarantine, let unrestored)? = caught else {
            Issue.record("没有拿到 rollbackIncomplete")
            return
        }
        #expect(quarantine?.lastPathComponent == fixedFolderName)
        #expect(unrestored == ["street.store"])
        // 没放回去的那个还躺在隔离目录里（原样），没挪的 -wal 还在原处；隔离目录因为不空所以留着。
        let folder = try #require(quarantine)
        #expect(listing(folder) == ["street.store"])
        #expect(try Data(contentsOf: folder.appendingPathComponent("street.store")) == originals["street.store"])
        #expect(try Data(contentsOf: dir.appendingPathComponent("street.store-wal")) == originals["street.store-wal"])
        #expect(!FileManager.default.fileExists(atPath: store.path))
        #expect(LedgerRestore.needsFullQuit == false)
    }

    // MARK: 零碎

    @Test("隔离目录名：UTC、公历、POSIX（任何系统设置下同一刻同一个名字）；坏库的旁系文件名一个不漏")
    func namesAreStable() {
        #expect(LedgerRestore.quarantineFolderName(Date(timeIntervalSince1970: 0)) == "19700101-000000")
        #expect(LedgerRestore.quarantineFolderName(fixedNow) == fixedFolderName)
        #expect(LedgerRestore.storeFileNames(for: URL(fileURLWithPath: "/x/street.store"))
                == ["street.store", "street.store-wal", "street.store-shm", "street.store-journal", ".street_SUPPORT"])
        #expect(LedgerRestore.quarantineDirectoryName == "StoreQuarantine")
    }

    @Test("拆出来的 restoreVerified：postsEvents 为 false 不发事件，true 照旧发（原来的 restore 走的就是 true）")
    func restoreVerifiedPostsEventsOnlyWhenAsked() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        let backup = try ExportEngine.decodeBackup(try ExportEngine.backupJSON(context: ctx))
        let tally = EventTally()
        StreetEvents.on { _, _ in tally.count += 1 }

        let quiet = try ExportEngine.restoreVerified(backup, context: ctx, postsEvents: false)
        #expect(tally.count == 0)
        #expect(quiet == backup.counts)

        let loud = try ExportEngine.restoreVerified(backup, context: ctx, postsEvents: true)
        #expect(tally.count >= 5)               // shopsChanged / billsChanged / powerChanged / awardsChanged / historyChanged（设置键变了才多）
        #expect(loud == backup.counts)
    }
}
