//
//  PhotoSweepAfterReplaceTests.swift
//  financeTests · v7 引擎：换了整本账之后 30 天内不清照片（`PhotoSweep` 的第六道门 + `ExportEngine.restoreVerified` 记下换账本的时刻）
//
//  毛病：换进一份旧备份的那一下，启动维护的最后一步 `photoSweep` 当场把「原来账本用到、备份里没有、又不是这一趟存的」照片全删了（含 1.0 就有的保修发票照片）；
//  照片不进备份、删了找不回来，用户随后换回对的那份备份，小票还记着文件名、文件已经没了。
//  修法：`StreetSettings.lastLedgerReplacedAt`（设备上的记号，不进备份）在 `restoreVerified` 里记下换账本的真实时刻；`PhotoSweep.run` 离那一刻不满
//  `quietDaysAfterLedgerReplaced` 天就整步不做（放在读库之前）。
//
//  钉住：
//  · 门：不满安静期（刚换 / 差一秒满 / 29 天 23 小时）一张不删、也不读库（读库会抛的读法照样返回 0）；满了（正好 / 多一秒 / 多一天 / 一年）照原来五条规矩删，
//    被指着的 / 回执里有的 / 这一趟存的照旧不删；手机时钟往回拨（记号比 now 还晚）不删；没有记号和改前一样。默认参数读的是真的记号、维护的那一步照旧用默认值。
//    天数是一处常量：写成相对安静期的偏移，不写死 30；只有一条钉着「现在是 30 天」（所有者改天数时连这一条一起改）。
//  · 记：三条路都会记 —— 换掉（`ExportEngine.restore` / `ImportEngine.importBackup`，恢复页的控制器走它）、引导导入（`OnboardingImport.replaceLedger`）、
//    重建（`LedgerRestore.rebuild` → `restoreVerified(postsEvents: false)`）。**时机是动手换之前先记一次、成功之后再记一次**（和题 520 同一轮做的保守做法，`docs/v7/ai/RULINGS.md` 第 185 条）：
//    还没动手就被拒的（读不出的备份、重建时备份没过核查、原来的库这回打得开）记号保持原值；动手之后失败的（重建新建库失败、`restoreVerified` 存盘失败回滚）记号**也在**。
//    钉住：重建挪坏库的第一下（注入的 `FileManager.moveItem`）轮到时记号已经在了；存盘那一步轮到时记号已经在了；成功之后再记一次；存盘失败回滚之后手机上的账原样、记号在、清照片整步不做；
//    换账本时维护正停在半路（前一步里换了账本，清照片那一步轮到时现读记号）不清。
//  · 不进备份：导出的备份里没有这个键（JSON 和 `BackupSettings` 的字段都没有）；备份的设置写回之后记号仍是这一次换账本的时刻，盖不掉。
//  · 一条从头到尾的：带照片的账本 → 导出 A → 换进不带这张照片的 B → 跑 `StreetMaintenance.runAfterLedgerReplaced`（只跑 photoSweep 那一步）→ 照片还在 → 换回 A → 照片读得到；
//    对照那一条：没有记号时同一套步骤把照片删了、换回 A 之后读不到（改前的样子）。
//  记号用真的那一份（`StreetSettings.lastLedgerReplacedAt`），每条测试进出都存下、清空、放回；照片目录换成临时目录（`PhotoStore.directoryOverride`）。
//  ⚠️ 第七道门（这台手机第一次跑到清照片这一步，`StreetSettings.photoSweepFirstReachedAt`，题 520 A，`docs/v7/ai/RULINGS.md` 第 185 条）加进来之后，这里「没有换账本的记号就该清」的那些测试，
//  「第一次跑到」的时刻一律明着是一个很早的时刻（`LedgerReplacedMarkerGuard.longAgo`）：直接调 `PhotoSweep.run` 的明着传，走默认参数 / 默认维护步骤的，在测试里把真的那一格写成它。
//  第一次跑到本身、两个记号谁晚听谁的，在 `PhotoSweepFirstReachTests.swift`。
//  跑法：`bash scripts/v7/test.sh financeTests/PhotoSweepAfterReplaceTests`
//

import Testing
import Foundation
import SwiftData
import UIKit
@testable import finance

/// 清照片那一步用的两个设备记号的存取（真的那两份）：建出来时各存下旧值，「上次换整本账」清空、「第一次跑到清照片这一步」写成 `longAgo`（这台手机早就跑到过），`putBack()` 放回。
/// 别的套件要隔离它们也用这一个。需要「没有记号」的第一次跑到，自己再把它写成 nil（`PhotoSweepFirstReachTests`）。
@MainActor
struct LedgerReplacedMarkerGuard {
    /// 「很早」：2020-01-01 00:00:00 UTC。比任何测试里钉的「现在」都早出一大截（最早的「现在」是 2026 年）。
    static let longAgo = Date(timeIntervalSince1970: 1_577_836_800)

    let saved = StreetSettings.lastLedgerReplacedAt
    let savedFirstReached = StreetSettings.photoSweepFirstReachedAt

    init() {
        StreetSettings.lastLedgerReplacedAt = nil
        StreetSettings.photoSweepFirstReachedAt = Self.longAgo
    }

    func putBack() {
        StreetSettings.lastLedgerReplacedAt = saved
        StreetSettings.photoSweepFirstReachedAt = savedFirstReached
    }
}

@Suite(.v7Serial)
@MainActor
struct PhotoSweepAfterReplaceTests {

    private struct Boom: Error {}

    // MARK: - 小工具

    private struct World {
        let dir: URL
        let container: ModelContainer
        let ctx: ModelContext
    }

    /// 临时照片目录 + 一份空的内存库；记号清空；跑完全部复原。
    private func withWorld<T>(_ body: (World) throws -> T) throws -> T {
        let marker = LedgerReplacedMarkerGuard()
        defer { marker.putBack() }
        let dir = E6Test.tempDirectory("photosweep-after-replace")
        PhotoStore.directoryOverride = dir
        defer { PhotoStore.directoryOverride = nil; try? FileManager.default.removeItem(at: dir) }
        let (container, ctx) = try E6Test.store()
        return try body(World(dir: dir, container: container, ctx: ctx))
    }

    /// 往照片目录里直接放一个 `<UUID>.jpg`（不走 `PhotoStore.save`，所以不算「这一趟存的」）。`real` = 放一张真的 JPEG（能被 `PhotoStore.load` 读出来）。
    @discardableResult
    private func plant(_ w: World, real: Bool = false) throws -> String {
        let name = UUID().uuidString + ".jpg"
        let bytes = real ? try #require(E6Test.solidImage(.orange).jpegData(compressionQuality: 0.8)) : Data("jpeg".utf8)
        try bytes.write(to: w.dir.appendingPathComponent(name))
        return name
    }

    private func exists(_ w: World, _ name: String) -> Bool {
        FileManager.default.fileExists(atPath: w.dir.appendingPathComponent(name).path)
    }

    /// 清一趟（强制「账本没降级」）。`now` / `replacedAt` 都显式传：不靠真时间；「第一次跑到」的时刻默认明着是很早的（这台手机早就跑到过这一步）。
    @discardableResult
    private func sweep(_ w: World, now: Date, replacedAt: Date?, read: PhotoSweep.Reader = PhotoSweep.liveRead,
                       firstReachedAt: Date? = LedgerReplacedMarkerGuard.longAgo) throws -> Int {
        try LedgerStoreHealth.$forcedDegraded.withValue(false) {
            try PhotoSweep.run(context: w.ctx, read: read, now: now, replacedAt: replacedAt, firstReachedAt: firstReachedAt)
        }
    }

    /// 钉住的「现在」：整数秒，加减整天 / 整秒在双精度里是精确的（边界那几条才能用 `<` / `==` 说话）。
    private let now = E6Test.date(2026, 12, 20, 12)
    private let day: TimeInterval = 86_400
    private var quiet: TimeInterval { PhotoSweep.quietSecondsAfterLedgerReplaced }

    // MARK: - 常量

    @Test("安静期是一处常量：现在是 30 天，换成秒是 天数 × 24 × 3600（所有者改天数时，这一条和常量一起改）")
    func theQuietPeriodIsOneConstantOfThirtyDays() {
        #expect(PhotoSweep.quietDaysAfterLedgerReplaced == 30)
        #expect(PhotoSweep.quietSecondsAfterLedgerReplaced == TimeInterval(PhotoSweep.quietDaysAfterLedgerReplaced) * 24 * 3600)
        #expect(PhotoSweep.quietSecondsAfterLedgerReplaced == 2_592_000)
    }

    @Test("`isQuietAfterLedgerReplaced`：没记号不拦；刚换 / 差一秒满 / 记号比 now 晚（时钟往回拨）拦；正好满 / 多一秒不拦")
    func theQuietPredicateAtItsEdges() {
        #expect(!PhotoSweep.isQuietAfterLedgerReplaced(now: now, replacedAt: nil))
        #expect(PhotoSweep.isQuietAfterLedgerReplaced(now: now, replacedAt: now))
        #expect(PhotoSweep.isQuietAfterLedgerReplaced(now: now, replacedAt: now.addingTimeInterval(-(quiet - 1))))
        #expect(!PhotoSweep.isQuietAfterLedgerReplaced(now: now, replacedAt: now.addingTimeInterval(-quiet)))
        #expect(!PhotoSweep.isQuietAfterLedgerReplaced(now: now, replacedAt: now.addingTimeInterval(-(quiet + 1))))
        #expect(PhotoSweep.isQuietAfterLedgerReplaced(now: now, replacedAt: now.addingTimeInterval(1)))
        #expect(PhotoSweep.isQuietAfterLedgerReplaced(now: now, replacedAt: now.addingTimeInterval(400 * day)))
    }

    // MARK: - 门：不满安静期一张不删

    @Test("不满安静期（刚换 / 1 小时前 / 差 1 小时满 / 差 1 秒满）：没人指着的照片也一张不删，返回 0；被指着的当然也在")
    func insideTheQuietPeriodNothingIsDeleted() throws {
        try withWorld { w in
            let kept = try plant(w), stray = try plant(w)
            let tx = try E6Test.receipt(w.ctx)
            tx.photoFileName = kept
            try w.ctx.save()
            let offsets: [TimeInterval] = [0, 3_600, quiet - 3_600, quiet - 1]
            for offset in offsets {
                #expect(try sweep(w, now: now, replacedAt: now.addingTimeInterval(-offset)) == 0, "offset \(offset)")
                #expect(exists(w, stray) && exists(w, kept), "offset \(offset)")
            }
        }
    }

    @Test("不满安静期连库都不读：读库会抛错的读法照样返回 0、不抛；满了同样的读法才抛（对照）")
    func theQuietGateComesBeforeReadingTheLedger() throws {
        try withWorld { w in
            let stray = try plant(w)
            _ = try E6Test.receipt(w.ctx)
            #expect(try sweep(w, now: now, replacedAt: now.addingTimeInterval(-3_600), read: { _ in throw Boom() }) == 0)
            #expect(exists(w, stray))
            #expect(throws: Boom.self) {
                try sweep(w, now: now, replacedAt: now.addingTimeInterval(-(quiet + day)), read: { _ in throw Boom() })
            }
            #expect(exists(w, stray))
        }
    }

    @Test("手机时钟往回拨（记号比 now 还晚）：不删")
    func aClockSetBackDeletesNothing() throws {
        try withWorld { w in
            let stray = try plant(w)
            _ = try E6Test.receipt(w.ctx)
            for ahead: TimeInterval in [1, 3_600, 400 * day] {
                #expect(try sweep(w, now: now, replacedAt: now.addingTimeInterval(ahead)) == 0, "ahead \(ahead)")
                #expect(exists(w, stray), "ahead \(ahead)")
            }
        }
    }

    // MARK: - 门：满了照原来五条规矩

    @Test("满了（正好 / 多 1 秒 / 多 1 天 / 一年前）：没人指着的删；被指着的 / 回执里有的 / 这一趟存的照旧不删")
    func afterTheQuietPeriodTheFiveRulesApplyAsBefore() throws {
        try withWorld { w in
            let fresh = try PhotoStore.save(E6Test.solidImage(.orange))         // 这一趟存的（第 ⑤ 条）
            let pointedAt = try plant(w), inRecord = try plant(w)
            let tx = try E6Test.receipt(w.ctx)
            tx.photoFileName = pointedAt
            try w.ctx.save()
            let other = try E6Test.receipt(w.ctx, merchant: "Other")
            try ReceiptWriter.editPhoto(other, to: inRecord, context: w.ctx)
            try ReceiptWriter.editPhoto(other, to: nil, context: w.ctx)         // 去掉：库里不再指着，回执载荷里还带着它（第 ④ 条）
            let offsets: [TimeInterval] = [quiet, quiet + 1, quiet + day, 365 * day]
            for offset in offsets {
                let stray = try plant(w)
                #expect(try sweep(w, now: now, replacedAt: now.addingTimeInterval(-offset)) == 1, "offset \(offset)")
                #expect(!exists(w, stray), "offset \(offset)")
                #expect(exists(w, pointedAt) && exists(w, inRecord) && exists(w, fresh), "offset \(offset)")
            }
        }
    }

    @Test("没有记号（从没换过账本）：和改前一样，照原来五条规矩删")
    func withoutAMarkerItBehavesAsBefore() throws {
        try withWorld { w in
            let stray = try plant(w), kept = try plant(w)
            let tx = try E6Test.receipt(w.ctx)
            tx.photoFileName = kept
            try w.ctx.save()
            #expect(try sweep(w, now: now, replacedAt: nil) == 1)
            #expect(!exists(w, stray) && exists(w, kept))
        }
    }

    // MARK: - 默认参数读真的记号；维护那一步照旧用默认值

    @Test("默认参数读真的记号：刚记下 ⇒ 不删；记在一个安静期之前 ⇒ 删；清掉记号 ⇒ 删")
    func theDefaultArgumentsReadTheRealMarker() throws {
        try withWorld { w in
            _ = try E6Test.receipt(w.ctx)
            StreetSettings.photoSweepFirstReachedAt = LedgerReplacedMarkerGuard.longAgo     // 默认参数读的是这一格：明着写成「早就跑到过」
            func runWithDefaults() throws -> Int {
                try LedgerStoreHealth.$forcedDegraded.withValue(false) { try PhotoSweep.run(context: w.ctx) }
            }
            let stray1 = try plant(w)
            StreetSettings.lastLedgerReplacedAt = Date()
            #expect(try runWithDefaults() == 0)
            #expect(exists(w, stray1))
            StreetSettings.lastLedgerReplacedAt = Date().addingTimeInterval(-(quiet + day))
            #expect(try runWithDefaults() == 1)
            #expect(!exists(w, stray1))
            let stray2 = try plant(w)
            StreetSettings.lastLedgerReplacedAt = Date()
            #expect(try runWithDefaults() == 0)
            StreetSettings.lastLedgerReplacedAt = nil
            #expect(try runWithDefaults() == 1)
            #expect(!exists(w, stray2))
        }
    }

    @Test("默认清单里的 photoSweep 那一步照旧用默认值：刚换完 ⇒ 这一步跑完没删东西、没报错；没有记号 ⇒ 删")
    func theDefaultMaintenanceStepUsesTheRealMarker() async throws {
        let marker = LedgerReplacedMarkerGuard()
        defer { marker.putBack() }
        let dir = E6Test.tempDirectory("photosweep-after-replace-step")
        PhotoStore.directoryOverride = dir
        defer { PhotoStore.directoryOverride = nil; try? FileManager.default.removeItem(at: dir) }
        let (container, ctx) = try E6Test.store()
        _ = container
        _ = try E6Test.receipt(ctx)
        let step = try #require(StreetMaintenance.defaultSteps.first { $0.name == "photoSweep" })
        let stray = UUID().uuidString + ".jpg"
        try Data("jpeg".utf8).write(to: dir.appendingPathComponent(stray))
        StreetSettings.photoSweepFirstReachedAt = LedgerReplacedMarkerGuard.longAgo        // 默认步骤读的是这一格：明着写成「早就跑到过」

        StreetSettings.lastLedgerReplacedAt = Date()
        let quietReport = await LedgerStoreHealth.$forcedDegraded.withValue(false) { await StreetMaintenance.run([step], context: ctx) }
        #expect(quietReport.done == ["photoSweep"] && quietReport.failed.isEmpty)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent(stray).path))

        StreetSettings.lastLedgerReplacedAt = nil
        let openReport = await LedgerStoreHealth.$forcedDegraded.withValue(false) { await StreetMaintenance.run([step], context: ctx) }
        #expect(openReport.done == ["photoSweep"] && openReport.failed.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent(stray).path))
    }
}

// MARK: - 记下换账本的时刻

/// 每次 `moveItem` 被叫到时，记下挪的是哪个文件（只记文件名）、那一刻 `StreetSettings.lastLedgerReplacedAt` 是什么，然后照常挪。
/// 给 `LedgerRestore.rebuild(fileManager:)` 用：重建里第一次 `moveItem` 就是 ③ 把坏库挪进隔离目录（那之前只有 `fileExists` / `createDirectory`），
/// 所以「第一次叫到时记号已经在了」= 「动手挪坏库之前就记了」。
private final class MarkerWatchingMoveFileManager: FileManager {
    private(set) var movedNames: [String] = []
    private(set) var markersAtMove: [Date?] = []

    override func moveItem(at srcURL: URL, to dstURL: URL) throws {
        movedNames.append(srcURL.lastPathComponent)
        markersAtMove.append(StreetSettings.lastLedgerReplacedAt)
        try super.moveItem(at: srcURL, to: dstURL)
    }
}

@Suite(.v7Serial)
@MainActor
struct LedgerReplacedMarkerTests {

    /// 这一组测试的进出：记号存下清空放回；设置写回（恢复会把备份里的设置写进真的 defaults）；事件总线清空（不让别的引擎的处理器掺进来）。
    @MainActor
    private struct Saved {
        let marker = LedgerReplacedMarkerGuard()
        let settings = ExportEngine.BackupSettings.current()

        init() { StreetEvents.reset() }

        func putBack() {
            marker.putBack()
            settings.apply()
            StreetEvents.reset()
        }
    }

    /// 夹具账本（稿图数据集）导出的一份好备份。
    private func goodBackup() throws -> Data {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        return try ExportEngine.backupJSON(context: ctx)
    }

    /// 手机上的账：一张别的小票（会被换掉）。
    private func phoneLedger() throws -> (ModelContainer, ModelContext) {
        let (container, ctx) = try E6Test.store()
        try E6Test.receipt(ctx, amount: 99, merchant: "Phone Only Café")
        return (container, ctx)
    }

    /// 记号落在 `[before, after]` 之间（真实时钟）。
    private func expectRecorded(between before: Date, and after: Date, sourceLocation: SourceLocation = #_sourceLocation) {
        guard let marker = StreetSettings.lastLedgerReplacedAt else {
            Issue.record("换了账本应该记下时刻，但记号是空的", sourceLocation: sourceLocation)
            return
        }
        #expect(marker >= before && marker <= after, sourceLocation: sourceLocation)
    }

    private func tempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ledger-replaced-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: 设置里的这一格

    @Test("设置里这一格：默认空；写进去读得回来；清掉回到空；在 `Key.all` 里（`resetAll` 清得到）")
    func theSettingRoundTrips() {
        let saved = LedgerReplacedMarkerGuard()
        defer { saved.putBack() }
        #expect(StreetSettings.lastLedgerReplacedAt == nil)
        let t = E6Test.date(2026, 12, 1, 9)
        StreetSettings.lastLedgerReplacedAt = t
        #expect(StreetSettings.lastLedgerReplacedAt == t)
        #expect(StreetSettings.defaults.object(forKey: "v7.lastLedgerReplacedAt") as? Date == t)
        #expect(StreetSettings.Key.all.contains(StreetSettings.Key.lastLedgerReplacedAt))
        StreetSettings.lastLedgerReplacedAt = nil
        #expect(StreetSettings.lastLedgerReplacedAt == nil)
        #expect(StreetSettings.defaults.object(forKey: "v7.lastLedgerReplacedAt") == nil)
    }

    // MARK: 三条路都记

    @Test("路 ①a 换掉（`ExportEngine.restore(from:context:)`）：成功之后记下这一刻（真实时钟）")
    func replaceViaExportEngineRecordsIt() throws {
        let saved = Saved(); defer { saved.putBack() }
        let data = try goodBackup()
        let (c, ctx) = try phoneLedger()
        _ = c
        #expect(StreetSettings.lastLedgerReplacedAt == nil)
        let before = Date()
        _ = try ExportEngine.restore(from: data, context: ctx)
        expectRecorded(between: before, and: Date())
    }

    @Test("路 ①b 换掉（`ImportEngine.importBackup`：恢复页和引导共用的那个）：成功之后记下这一刻")
    func replaceViaImportEngineRecordsIt() throws {
        let saved = Saved(); defer { saved.putBack() }
        let data = try goodBackup()
        let (c, ctx) = try phoneLedger()
        _ = c
        let before = Date()
        _ = try ImportEngine.importBackup(data, context: ctx)
        expectRecorded(between: before, and: Date())
    }

    @Test("路 ① 恢复页的控制器：选文件 → 确认「换掉」→ 默认的 `importBackup` 钩子真换了账本，记下这一刻")
    func theRestorePageReplaceRecordsIt() throws {
        let saved = Saved(); defer { saved.putBack() }
        let data = try goodBackup()
        let (c, ctx) = try phoneLedger()
        _ = c
        var hooks = RestoreBackupController.Hooks()
        hooks.isDegraded = { false }
        hooks.findAutoBackup = { nil }
        hooks.read = { _ in data }
        hooks.phoneReceipts = { _ in 1 }
        hooks.afterReplace = { _ in }                 // 不真跑维护（真的钩子会排通知、写小组件快照）
        hooks.needsFullQuit = { false }
        let controller = RestoreBackupController(hooks: hooks, usesMockupState: false)
        controller.chose(.success([URL(fileURLWithPath: "/tmp/ledger-replaced-marker-never-read.json")]), context: ctx)
        #expect(StreetSettings.lastLedgerReplacedAt == nil)           // 选了文件、还没点「换掉」：没记
        let before = Date()
        controller.confirm(context: ctx)
        guard case .imported = controller.sheet else {
            Issue.record("应该换成功、摆出「导进来了」")
            return
        }
        expectRecorded(between: before, and: Date())
    }

    @Test("路 ② 引导第一步「导入备份」（`OnboardingImport.replaceLedger`，默认的 `importBackup`）：成功之后记下这一刻")
    func theOnboardingImportRecordsIt() throws {
        let saved = Saved(); defer { saved.putBack() }
        let data = try goodBackup()
        let (c, ctx) = try phoneLedger()
        _ = c
        var afterReplaceCalls = 0
        var hooks = OnboardingImport.Hooks()
        hooks.afterReplace = { _ in afterReplaceCalls += 1 }           // 不真跑维护
        let before = Date()
        let result = OnboardingImport.replaceLedger(with: data, context: ctx, hooks: hooks)
        guard case .success = result else {
            Issue.record("好备份应该导得进去")
            return
        }
        #expect(afterReplaceCalls == 1)
        expectRecorded(between: before, and: Date())
    }

    @Test("路 ③ 重建（`restoreVerified(postsEvents: false)`）：记下这一刻")
    func restoreVerifiedWithoutEventsRecordsIt() throws {
        let saved = Saved(); defer { saved.putBack() }
        let data = try goodBackup()
        let (c, ctx) = try phoneLedger()
        _ = c
        let before = Date()
        _ = try ExportEngine.restoreVerified(try ExportEngine.decodeBackup(data), context: ctx, postsEvents: false)
        expectRecorded(between: before, and: Date())
    }

    @Test("路 ③ 重建（`LedgerRestore.rebuild`：账本没打开时在新路径建库再导入）：成功之后记下这一刻")
    func theRebuildPathRecordsIt() throws {
        let saved = Saved(); defer { saved.putBack() }
        let dir = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        LedgerRestore.testResetNeedsFullQuit()
        defer { LedgerRestore.testResetNeedsFullQuit() }
        let data = try goodBackup()
        let before = Date()
        let outcome = try LedgerRestore.rebuild(from: data, storeURL: dir.appendingPathComponent("street.store"),
                                                now: E6Test.date(2027, 1, 15, 8))
        guard case .rebuilt = outcome else {
            Issue.record("应该重建成功")
            return
        }
        expectRecorded(between: before, and: Date())
    }

    // MARK: 还没动手就被拒：不记

    @Test("还没动手就被拒（不是备份 / CSV / 版本太新 / 有坏行：核查在 `restoreVerified` 之前就拒了）：记号保持原值，手机上的账一行没动")
    func aReplaceRejectedBeforeAnythingIsTouchedLeavesTheMarkerAlone() throws {
        let saved = Saved(); defer { saved.putBack() }
        let (c, ctx) = try phoneLedger()
        _ = c
        let old = E6Test.date(2026, 6, 1, 8)
        StreetSettings.lastLedgerReplacedAt = old
        let broken = [Data("not a backup".utf8),
                      Data("Date,Merchant,Amount\n2026-11-24,Nando's,24.50\n".utf8),
                      Data(#"{"format":"smart-tally-v7","version":99}"#.utf8)]
        for data in broken {
            #expect(throws: ImportEngine.Failure.self) { _ = try ImportEngine.importBackup(data, context: ctx) }
            #expect(StreetSettings.lastLedgerReplacedAt == old)
        }
        // 有坏行（两张小票同一个 id）：核查不过，整份拒。
        let (c2, fixtureCtx) = try E6Test.fixture()
        _ = c2
        var backup = try ExportEngine.makeBackup(context: fixtureCtx)
        backup.transactions.append(backup.transactions[0])
        #expect(throws: ImportEngine.Failure.self) {
            _ = try ImportEngine.importBackup(try ExportEngine.encoder().encode(backup), context: ctx)
        }
        #expect(StreetSettings.lastLedgerReplacedAt == old)
        #expect(E6Test.transactions(ctx).map(\.merchant) == ["Phone Only Café"])      // 对照：手机上的账一行没动
    }

    @Test("重建：备份没通过核查 ⇒ 还没动手：记号保持原值")
    func aRebuildRejectedAtTheBackupCheckLeavesTheMarkerAlone() throws {
        let saved = Saved(); defer { saved.putBack() }
        let dir = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        LedgerRestore.testResetNeedsFullQuit()
        defer { LedgerRestore.testResetNeedsFullQuit() }
        let old = E6Test.date(2026, 6, 1, 8)
        StreetSettings.lastLedgerReplacedAt = old
        #expect(throws: ImportEngine.Failure.self) {
            _ = try LedgerRestore.rebuild(from: Data("not a backup".utf8), storeURL: dir.appendingPathComponent("street.store"),
                                          now: E6Test.date(2027, 1, 15, 8))
        }
        #expect(StreetSettings.lastLedgerReplacedAt == old)
    }

    @Test("重建：原来的库这回打得开 ⇒ 什么都不动：记号保持原值")
    func aRebuildThatFindsTheStoreOpenableLeavesTheMarkerAlone() throws {
        let saved = Saved(); defer { saved.putBack() }
        let dir = try tempDirectory()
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
        let old = E6Test.date(2026, 6, 1, 8)
        StreetSettings.lastLedgerReplacedAt = old
        let outcome = try LedgerRestore.rebuild(from: try goodBackup(), storeURL: store, now: E6Test.date(2027, 1, 15, 8))
        #expect(outcome == .storeOpensNow)
        #expect(StreetSettings.lastLedgerReplacedAt == old)
    }

    // MARK: 动手之后失败：也记

    @Test("重建动手之后没成（坏库已挪走、新建库失败、又原样挪回）：记号**也在**；挪坏库的第一下（`moveItem`）和新建库那一刻（`restoreVerified` 还没进去）记号就已经在了")
    func aRebuildThatFailsAfterTheMoveStillRecordsIt() throws {
        let saved = Saved(); defer { saved.putBack() }
        let dir = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        LedgerRestore.testResetNeedsFullQuit()
        defer { LedgerRestore.testResetNeedsFullQuit() }
        let old = E6Test.date(2026, 6, 1, 8)
        StreetSettings.lastLedgerReplacedAt = old
        // 一个打不开的「坏库」躺在原处：②「再试着打开一次」打不开 ⇒ ③ 把它挪进隔离目录；之后新建库失败 ⇒ 回滚，原样挪回。
        let store = dir.appendingPathComponent("street.store")
        let junk = Data("not a sqlite file".utf8)
        try junk.write(to: store)
        struct OpenFailure: Error {}
        var seenWhenOpening: Date?
        let failing: LedgerRestore.OpenContainer = { _ in
            seenWhenOpening = StreetSettings.lastLedgerReplacedAt        // 最后一次叫它是新建库（③ 挪完之后、`restoreVerified` 之前）
            throw OpenFailure()
        }
        let watcher = MarkerWatchingMoveFileManager()                   // 注入的 `fileManager`：每次 `moveItem` 叫到时看一眼记号
        let before = Date()
        #expect(throws: ImportEngine.Failure.saveFailed) {
            _ = try LedgerRestore.rebuild(from: try goodBackup(), storeURL: store, fileManager: watcher,
                                          now: E6Test.date(2027, 1, 15, 8), openContainer: failing)
        }
        #expect(watcher.movedNames == ["street.store", "street.store"])  // 挪走坏库一次、回滚挪回一次；第一次就是挪坏库那一下
        let markerAtFirstMove: Date? = try #require(watcher.markersAtMove.first)
        let atFirstMove = try #require(markerAtFirstMove)
        #expect(atFirstMove >= before && atFirstMove != old)            // 挪坏库之前就记了（不是等新建库、也不是靠 `restoreVerified`）
        let atOpen = try #require(seenWhenOpening)
        #expect(atOpen >= before && atOpen != old)                      // 新建库那一刻也在
        expectRecorded(between: before, and: Date())                    // 失败回滚之后记号还在，不是原值
        #expect(try Data(contentsOf: store) == junk)                    // 对照：坏库确实挪回了原处（本机一字节没变），记号却留着
    }

    @Test("`restoreVerified` 存盘失败、回滚之后：记号已经记下，手机上的账原样；这时候清照片整步不做、没人指着的照片还在（对照：没有记号就被清）")
    func aFailedSaveInRestoreVerifiedStillLeavesTheMarkerAndTheSweepWaits() throws {
        let saved = Saved(); defer { saved.putBack() }
        let dir = E6Test.tempDirectory("photosweep-save-failed")
        PhotoStore.directoryOverride = dir
        defer { PhotoStore.directoryOverride = nil; try? FileManager.default.removeItem(at: dir) }
        let strayURL = dir.appendingPathComponent(UUID().uuidString + ".jpg")
        try Data("jpeg".utf8).write(to: strayURL)
        let (c, ctx) = try phoneLedger()
        _ = c
        let backup = try ExportEngine.decodeBackup(try goodBackup())
        struct SaveFailure: Error {}
        #expect(StreetSettings.lastLedgerReplacedAt == nil)
        let before = Date()
        #expect(throws: SaveFailure.self) {
            _ = try ExportEngine.restoreVerified(backup, context: ctx, postsEvents: false, save: { _ in throw SaveFailure() })
        }
        expectRecorded(between: before, and: Date())
        #expect(E6Test.transactions(ctx).map(\.merchant) == ["Phone Only Café"])      // 回滚了：手机上的账原样
        func sweepWithDefaults() throws -> Int {
            try LedgerStoreHealth.$forcedDegraded.withValue(false) { try PhotoSweep.run(context: ctx) }
        }
        #expect(try sweepWithDefaults() == 0)                                         // 记号在：整步不做
        #expect(FileManager.default.fileExists(atPath: strayURL.path))
        StreetSettings.lastLedgerReplacedAt = nil                                     // 对照：没有记号，同一趟就把它清了
        #expect(try sweepWithDefaults() == 1)
        #expect(!FileManager.default.fileExists(atPath: strayURL.path))
    }

    @Test("先记再动手：`restoreVerified` 走到存盘那一步的时候，记号已经在了（旧行此时已经换成备份里的）；之后 forgetRunMarkers / apply 哪一步出事都不会落到「账换了、时刻没记」")
    func theMarkerIsAlreadyThereWhenTheSaveRuns() throws {
        let saved = Saved(); defer { saved.putBack() }
        let (c, ctx) = try phoneLedger()
        _ = c
        let backup = try ExportEngine.decodeBackup(try goodBackup())
        #expect(StreetSettings.lastLedgerReplacedAt == nil)
        var atSave: Date?
        var rowsAtSave: [String] = []
        let before = Date()
        _ = try ExportEngine.restoreVerified(backup, context: ctx, postsEvents: false, save: { target in
            atSave = StreetSettings.lastLedgerReplacedAt
            rowsAtSave = E6Test.transactions(target).map(\.merchant)
            try target.save()
        })
        let first = try #require(atSave)
        #expect(first >= before)
        #expect(!rowsAtSave.isEmpty && !rowsAtSave.contains("Phone Only Café"))      // 存盘那一刻旧行已经换掉了，记号早就在
        expectRecorded(between: first, and: Date())
    }

    @Test("成功之后照旧再记一次：存盘那一步里把记号抹掉，`restoreVerified` 返回时它又在了")
    func theMarkerIsRecordedAgainAfterASuccessfulReplace() throws {
        let saved = Saved(); defer { saved.putBack() }
        let (c, ctx) = try phoneLedger()
        _ = c
        let backup = try ExportEngine.decodeBackup(try goodBackup())
        let before = Date()
        _ = try ExportEngine.restoreVerified(backup, context: ctx, postsEvents: false, save: { target in
            try target.save()
            StreetSettings.lastLedgerReplacedAt = nil
        })
        expectRecorded(between: before, and: Date())
    }

    // MARK: 不进备份、备份盖不掉

    @Test("导出的备份里没有这个键：JSON 里找不到，`BackupSettings` 也没有这一格")
    func theBackupDoesNotCarryTheMarker() throws {
        let saved = Saved(); defer { saved.putBack() }
        StreetSettings.lastLedgerReplacedAt = E6Test.date(2026, 12, 1, 9)
        let data = try goodBackup()
        let json = String(decoding: data, as: UTF8.self)
        #expect(json.components(separatedBy: "\"settings\":{").count == 2)
        #expect(!json.contains("lastLedgerReplaced"))
        #expect(!json.contains("LedgerReplaced"))
        let labels = Mirror(reflecting: ExportEngine.BackupSettings.current()).children.compactMap(\.label)
        #expect(!labels.isEmpty)
        #expect(!labels.contains { $0.localizedCaseInsensitiveContains("replaced") })
    }

    @Test("带着旧设置的备份导进来：别的设置照常写回，记号仍是这一次的时刻（备份里就算有一格同名的旧值也盖不掉）")
    func aBackupCannotOverwriteTheMarker() throws {
        let saved = Saved(); defer { saved.putBack() }
        // 备份里的设置：结账日 15 号、提醒关；再硬塞一格同名的旧时刻进它的 settings。
        StreetSettings.billingDay = 15
        StreetSettings.closeReminderOn = false
        let clean = String(decoding: try goodBackup(), as: UTF8.self)
        let planted = Data(clean.replacingOccurrences(of: "\"settings\":{", with: "\"settings\":{\"lastLedgerReplacedAt\":0,").utf8)
        #expect(String(decoding: planted, as: UTF8.self).contains("\"lastLedgerReplacedAt\":0"))
        // 本机换成相反的，记号记着一个更早的时刻，再导入。
        StreetSettings.billingDay = 1
        StreetSettings.closeReminderOn = true
        StreetSettings.lastLedgerReplacedAt = E6Test.date(2026, 6, 1, 8)
        let (c, ctx) = try phoneLedger()
        _ = c
        let before = Date()
        _ = try ImportEngine.importBackup(planted, context: ctx)
        #expect(StreetSettings.billingDay == 15)                      // 备份里的设置确实写回了
        #expect(!StreetSettings.closeReminderOn)
        expectRecorded(between: before, and: Date())                  // 记号是这一次的时刻，不是 2001 年（塞进去的 0），也不是更早的那一个
    }
}

// MARK: - 从头到尾

@Suite(.v7Serial)
@MainActor
struct PhotoSweepReplaceScenarioTests {

    private struct Scenario {
        let dir: URL
        let ctx: ModelContext
        let container: ModelContainer
        /// 备份 A：带着那张小票和它的照片。
        let backupA: Data
        /// 备份 B：另一本账，不带这张照片。
        let backupB: Data
        let photo: String
        let txID: UUID
    }

    /// 所有要复原的东西一次存下、一次放回。
    @MainActor
    private struct Saved {
        let marker = LedgerReplacedMarkerGuard()
        let settings = ExportEngine.BackupSettings.current()
        let steps = StreetMaintenance.steps

        init() {
            StreetEvents.reset()
            StreetSettings.photoSweepFirstReachedAt = LedgerReplacedMarkerGuard.longAgo     // 维护那一步读的是真的这一格：明着写成「早就跑到过」
        }

        func putBack() {
            marker.putBack()
            settings.apply()
            StreetMaintenance.steps = steps
            PhotoStore.directoryOverride = nil
            StreetEvents.reset()
        }
    }

    /// 建一本带照片的账本：一张小票的 `photoFileName` 指着照片目录里一个真实的 JPEG（直接写进目录，不走 `PhotoStore.save`，所以不是「这一趟存的」），
    /// 导出当备份 A；另起一本不带这张照片的账本导出当备份 B。
    private func makeScenario() throws -> Scenario {
        let dir = E6Test.tempDirectory("photosweep-replace-scenario")
        PhotoStore.directoryOverride = dir
        let photo = UUID().uuidString + ".jpg"
        let jpeg = try #require(E6Test.solidImage(.orange).jpegData(compressionQuality: 0.8))
        try jpeg.write(to: dir.appendingPathComponent(photo))
        let (container, ctx) = try E6Test.store()
        let tx = try E6Test.receipt(ctx, merchant: "Kettle Co")
        tx.photoFileName = photo
        try ctx.save()
        let backupA = try ExportEngine.backupJSON(context: ctx)
        let (otherContainer, other) = try E6Test.store()
        _ = otherContainer
        try E6Test.receipt(other, amount: 3.2, merchant: "Pret")
        let backupB = try ExportEngine.backupJSON(context: other)
        return Scenario(dir: dir, ctx: ctx, container: container, backupA: backupA, backupB: backupB, photo: photo, txID: tx.id)
    }

    /// 跑一遍 `runAfterLedgerReplaced`：维护的清单换成「photoSweep 那一步 + 一个收尾探针」，等探针跑到。返回这一趟的报告。
    private func runMaintenanceAfterReplace(_ s: Scenario) async throws -> StreetMaintenance.Report {
        let sweepStep = try #require(StreetMaintenance.defaultSteps.first { $0.name == "photoSweep" })
        var finished = 0
        StreetMaintenance.steps = [sweepStep, ("probe-done", { _ in finished += 1 })]
        LedgerStoreHealth.$forcedDegraded.withValue(false) { StreetMaintenance.runAfterLedgerReplaced(context: s.ctx) }
        for _ in 0..<100 where finished == 0 { try await Task.sleep(for: .milliseconds(50)) }      // 最多等 5 秒
        #expect(finished == 1)
        return try #require(StreetMaintenance.lastReport)
    }

    @Test("从头到尾：带照片的账本 → 备份 A → 换进不带这张照片的 B → 换账本后的维护跑完，照片还在 → 换回 A，那张小票的照片读得到")
    func replacingWithAnOlderBackupKeepsThePhotoSoReplacingBackWorks() async throws {
        let saved = Saved(); defer { saved.putBack() }
        let s = try makeScenario()
        defer { try? FileManager.default.removeItem(at: s.dir) }
        #expect(PhotoStore.load(s.photo) != nil)                                     // 前提：照片是真的、读得出来

        // 换进 B：账本里不再有任何小票指着这张照片，回执也是 B 的（里面没提它）。
        _ = try ImportEngine.importBackup(s.backupB, context: s.ctx)
        #expect(E6Test.transactions(s.ctx).map(\.merchant) == ["Pret"])
        #expect(E6Test.transactions(s.ctx).allSatisfy { $0.photoFileName != s.photo })
        #expect(StreetSettings.lastLedgerReplacedAt != nil)

        // 换账本之后当场跑的那一遍维护：photoSweep 跑了、没报错、照片还在。
        let report = try await runMaintenanceAfterReplace(s)
        #expect(report.done == ["photoSweep", "probe-done"])
        #expect(report.failed.isEmpty)
        #expect(PhotoStore.exists(s.photo))

        // 换回 A：小票回来了，它记着的文件名对得上、照片读得到。
        _ = try ImportEngine.importBackup(s.backupA, context: s.ctx)
        let back = try #require(E6Test.transaction(s.txID, s.ctx))
        #expect(back.photoFileName == s.photo)
        #expect(PhotoStore.exists(s.photo))
        #expect(PhotoStore.load(s.photo) != nil)
    }

    @Test("对照（改前的样子）：没有记号时，同一套步骤在换进 B 之后把照片删了，换回 A 之后小票记着文件名、读不到")
    func withoutTheMarkerTheSameScenarioLosesThePhoto() async throws {
        let saved = Saved(); defer { saved.putBack() }
        let s = try makeScenario()
        defer { try? FileManager.default.removeItem(at: s.dir) }

        _ = try ImportEngine.importBackup(s.backupB, context: s.ctx)
        StreetSettings.lastLedgerReplacedAt = nil                                    // 假装记号不存在（改前就是这样）
        let report = try await runMaintenanceAfterReplace(s)
        #expect(report.failed.isEmpty)
        #expect(!PhotoStore.exists(s.photo))

        _ = try ImportEngine.importBackup(s.backupA, context: s.ctx)
        let back = try #require(E6Test.transaction(s.txID, s.ctx))
        #expect(back.photoFileName == s.photo)
        #expect(PhotoStore.load(s.photo) == nil)
    }

    @Test("满了安静期之后，换账本时没人指着的照片才被清（记号记在一个安静期之前）：新账本指着的留下")
    func onceTheQuietPeriodIsOverTheOldLedgersPhotosAreSwept() async throws {
        let saved = Saved(); defer { saved.putBack() }
        let s = try makeScenario()
        defer { try? FileManager.default.removeItem(at: s.dir) }
        _ = try ImportEngine.importBackup(s.backupB, context: s.ctx)
        let pinned = E6Test.date(2027, 3, 1, 12)
        let replacedAt = pinned.addingTimeInterval(-PhotoSweep.quietSecondsAfterLedgerReplaced)
        // 安静期最后一秒之前：留着；满了：清。
        let early = try LedgerStoreHealth.$forcedDegraded.withValue(false) {
            try PhotoSweep.run(context: s.ctx, now: pinned.addingTimeInterval(-1), replacedAt: replacedAt,
                               firstReachedAt: LedgerReplacedMarkerGuard.longAgo)
        }
        #expect(early == 0)
        #expect(PhotoStore.exists(s.photo))
        let late = try LedgerStoreHealth.$forcedDegraded.withValue(false) {
            try PhotoSweep.run(context: s.ctx, now: pinned, replacedAt: replacedAt, firstReachedAt: LedgerReplacedMarkerGuard.longAgo)
        }
        #expect(late == 1)
        #expect(!PhotoStore.exists(s.photo))
    }

    // MARK: 换账本时维护正停在半路

    /// 一趟维护：先一步「换账本」（`midway`，接在 `StreetMaintenance.run` 的步骤里，和真实里「用户在维护让出主线程的空档里点了换掉」一样落在清照片之前），再是默认清单里的 photoSweep 那一步。
    /// 清照片那一步用默认参数、**轮到它的时候**才读记号；起跑时两个记号都不在（换账本的没有、第一次跑到的是很早）。
    private func runMaintenanceWithAReplaceInTheMiddle(_ s: Scenario, midway: @escaping @MainActor (ModelContext) async throws -> Void) async throws -> StreetMaintenance.Report {
        let sweepStep = try #require(StreetMaintenance.defaultSteps.first { $0.name == "photoSweep" })
        #expect(StreetSettings.lastLedgerReplacedAt == nil)
        #expect(StreetSettings.photoSweepFirstReachedAt == LedgerReplacedMarkerGuard.longAgo)
        return await LedgerStoreHealth.$forcedDegraded.withValue(false) {
            await StreetMaintenance.run([("replace-midway", midway), sweepStep], context: s.ctx)
        }
    }

    @Test("换账本时维护正停在半路：前一步里换进 B，清照片那一步轮到时现读记号 ⇒ 不清，照片还在；换回 A，那张小票的照片读得到")
    func aReplaceInTheMiddleOfAMaintenanceRunIsSeenByTheSweepStep() async throws {
        let saved = Saved(); defer { saved.putBack() }
        let s = try makeScenario()
        defer { try? FileManager.default.removeItem(at: s.dir) }
        let report = try await runMaintenanceWithAReplaceInTheMiddle(s) { ctx in
            _ = try ImportEngine.importBackup(s.backupB, context: ctx)
        }
        #expect(report.done == ["replace-midway", "photoSweep"] && report.failed.isEmpty)
        #expect(E6Test.transactions(s.ctx).map(\.merchant) == ["Pret"])                 // 半路真的换了
        #expect(StreetSettings.lastLedgerReplacedAt != nil)
        #expect(PhotoStore.exists(s.photo))
        _ = try ImportEngine.importBackup(s.backupA, context: s.ctx)
        #expect(try #require(E6Test.transaction(s.txID, s.ctx)).photoFileName == s.photo)
        #expect(PhotoStore.load(s.photo) != nil)
    }

    @Test("对照：同一趟维护、半路也换进了 B，但换账本的记号被抹掉（改前「没记」的样子）⇒ 清照片那一步把照片删了，换回 A 之后读不到")
    func withoutTheMarkerTheSameMidwayReplaceLosesThePhoto() async throws {
        let saved = Saved(); defer { saved.putBack() }
        let s = try makeScenario()
        defer { try? FileManager.default.removeItem(at: s.dir) }
        let report = try await runMaintenanceWithAReplaceInTheMiddle(s) { ctx in
            _ = try ImportEngine.importBackup(s.backupB, context: ctx)
            StreetSettings.lastLedgerReplacedAt = nil
        }
        #expect(report.done == ["replace-midway", "photoSweep"] && report.failed.isEmpty)
        #expect(!PhotoStore.exists(s.photo))
        _ = try ImportEngine.importBackup(s.backupA, context: s.ctx)
        #expect(PhotoStore.load(s.photo) == nil)
    }
}
