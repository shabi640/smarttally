//
//  PhotoSweepFirstReachTests.swift
//  financeTests · v7 引擎：这台手机第一次跑到清照片这一步时不清（`PhotoSweep` 第七道门，`StreetSettings.photoSweepFirstReachedAt`）
//
//  毛病：1.0 没有清照片这一步，也没有「上次换账本」的记号；而 1.0 的设置里能重走引导 → 导入备份 → 换掉整本账。谁在 1.0 里这样换过、30 天内升到 1.1，
//  第一次启动的维护就照五条规矩把原账本独有的照片（保修发票照片）当场清掉，第六道门（换账本之后 30 天）因为没有记号拦不住它。
//  修法（所有者已定，题 520 A，`docs/v7/ai/RULINGS.md` 第 185 条）：这台手机第一次跑到清照片这一步时记下时刻（设备记号、不进备份、进 `Key.all`），那一次不清；
//  从那一刻起不满 30 天整步不做；和换账本的记号取晚的那个起算；天数是同一个常量 `quietDaysAfterLedgerReplaced`。
//
//  钉住：
//  · 设置里这一格：默认空、读写、键名、在 `Key.all` 里（`resetAll` 清得到）；`quietPeriodStart` 取晚的那个。
//  · 从 1.0 升上来（账本里有小票、照片目录里有没人指着的照片、两个记号都没有）：第一趟不清、不读库、记下传进去的 `now`；之后不满 30 天不清（差 1 秒满也不清）；正好满 30 天照原五条规矩清。
//  · 默认参数（生产里的路）：第一趟记下真实时钟、第二趟不改它；默认清单里的 `photoSweep` 那一步同样。
//  · 不满 30 天不清（刚记 / 1 小时前 / 差 1 小时满 / 差 1 秒满），连库都不读；满了（正好 / 多 1 秒 / 多 1 天 / 一年）照原五条规矩清；时钟往回拨（记号比 now 晚）不清、也不改记号。
//  · 和换账本的记号谁晚听谁的，两个方向各一条（含各自的边界）。
//  · 账本降级时照旧最前面返回、不记。（夹具那一半是同一道 `guard`、写记号在它后面；夹具开关是进程启动参数，单测拨不动，没有单独测。）
//  · 备份盖不掉它：备份的设置里硬塞同名的键，导进来之后这一格仍是原值；导出的备份里没有这个键。
//  · 一条从头到尾的：1.0 里换进 B（没有 1.1 的记号）→ 升到 1.1 的第一次维护 → 照片还在 → 换回 A，照片读得到。
//  记号用真的那两份，每条测试进出都存下、放回（`LedgerReplacedMarkerGuard`），这一组再把「第一次跑到」写成 nil；照片目录换成临时目录（`PhotoStore.directoryOverride`）。
//  跑法：`bash scripts/v7/test.sh financeTests/PhotoSweepFirstReachTests`
//

import Testing
import Foundation
import SwiftData
import UIKit
@testable import finance

@Suite(.v7Serial)
@MainActor
struct PhotoSweepFirstReachTests {

    private struct Boom: Error {}

    // MARK: - 小工具

    private struct World {
        let dir: URL
        let container: ModelContainer
        let ctx: ModelContext
    }

    /// 临时照片目录 + 一份空的内存库；两个设备记号都清空（= 从 1.0 升上来的样子），跑完复原。
    private func withWorld<T>(_ body: (World) throws -> T) throws -> T {
        let marker = LedgerReplacedMarkerGuard()
        defer { marker.putBack() }
        StreetSettings.photoSweepFirstReachedAt = nil                     // 守卫默认写成「很早」；这一组测的就是没有记号
        let dir = E6Test.tempDirectory("photosweep-first-reach")
        PhotoStore.directoryOverride = dir
        defer { PhotoStore.directoryOverride = nil; try? FileManager.default.removeItem(at: dir) }
        let (container, ctx) = try E6Test.store()
        return try body(World(dir: dir, container: container, ctx: ctx))
    }

    /// 往照片目录里直接放一个 `<UUID>.jpg`（不走 `PhotoStore.save`，所以不算「这一趟存的」）。
    @discardableResult
    private func plant(_ w: World) throws -> String {
        let name = UUID().uuidString + ".jpg"
        try Data("jpeg".utf8).write(to: w.dir.appendingPathComponent(name))
        return name
    }

    private func exists(_ w: World, _ name: String) -> Bool {
        FileManager.default.fileExists(atPath: w.dir.appendingPathComponent(name).path)
    }

    /// 清一趟（强制「账本没降级」）。两个记号都明着传：不靠真设置、不靠真时间。
    @discardableResult
    private func sweep(_ w: World, now: Date, replacedAt: Date?, firstReachedAt: Date?,
                       read: PhotoSweep.Reader = PhotoSweep.liveRead) throws -> Int {
        try LedgerStoreHealth.$forcedDegraded.withValue(false) {
            try PhotoSweep.run(context: w.ctx, read: read, now: now, replacedAt: replacedAt, firstReachedAt: firstReachedAt)
        }
    }

    /// 钉住的「现在」：整数秒，加减整天 / 整秒在双精度里是精确的。
    private let now = E6Test.date(2026, 12, 20, 12)
    private let day: TimeInterval = 86_400
    private var quiet: TimeInterval { PhotoSweep.quietSecondsAfterLedgerReplaced }

    // MARK: - 设置里的这一格 · 起算时刻

    @Test("设置里这一格：默认空；写进去读得回来；键名是 v7.photoSweepFirstReachedAt；清掉回到空；在 `Key.all` 里，`resetAll` 清得到")
    func theSettingRoundTripsAndResetAllClearsIt() {
        let saved = LedgerReplacedMarkerGuard()
        defer { saved.putBack() }
        let suite = StreetSettings.defaults
        let others = StreetSettings.Key.all.filter { $0 != StreetSettings.Key.photoSweepFirstReachedAt }.map { ($0, suite.object(forKey: $0)) }
        defer { for (key, value) in others { if let value { suite.set(value, forKey: key) } else { suite.removeObject(forKey: key) } } }
        StreetSettings.photoSweepFirstReachedAt = nil
        #expect(StreetSettings.photoSweepFirstReachedAt == nil)
        #expect(StreetSettings.Key.photoSweepFirstReachedAt == "v7.photoSweepFirstReachedAt")
        #expect(StreetSettings.Key.all.contains(StreetSettings.Key.photoSweepFirstReachedAt))
        let t = E6Test.date(2026, 12, 1, 9)
        StreetSettings.photoSweepFirstReachedAt = t
        #expect(StreetSettings.photoSweepFirstReachedAt == t)
        #expect(suite.object(forKey: "v7.photoSweepFirstReachedAt") as? Date == t)
        StreetSettings.resetAll()
        #expect(StreetSettings.photoSweepFirstReachedAt == nil)
        #expect(suite.object(forKey: "v7.photoSweepFirstReachedAt") == nil)
        StreetSettings.photoSweepFirstReachedAt = t
        StreetSettings.photoSweepFirstReachedAt = nil
        #expect(suite.object(forKey: "v7.photoSweepFirstReachedAt") == nil)
    }

    @Test("`quietPeriodStart` 取晚的那个：都没有 ⇒ nil；只有一个 ⇒ 它；两个都有 ⇒ 晚的（两个方向）；`isInQuietPeriod` 跟着它")
    func theQuietPeriodStartsAtTheLaterOfTheTwo() {
        let early = now.addingTimeInterval(-100 * day), late = now.addingTimeInterval(-10 * day)
        #expect(PhotoSweep.quietPeriodStart(replacedAt: nil, firstReachedAt: nil) == nil)
        #expect(PhotoSweep.quietPeriodStart(replacedAt: early, firstReachedAt: nil) == early)
        #expect(PhotoSweep.quietPeriodStart(replacedAt: nil, firstReachedAt: late) == late)
        #expect(PhotoSweep.quietPeriodStart(replacedAt: early, firstReachedAt: late) == late)
        #expect(PhotoSweep.quietPeriodStart(replacedAt: late, firstReachedAt: early) == late)
        #expect(!PhotoSweep.isInQuietPeriod(now: now, replacedAt: nil, firstReachedAt: nil))
        #expect(PhotoSweep.isInQuietPeriod(now: now, replacedAt: early, firstReachedAt: late))
        #expect(PhotoSweep.isInQuietPeriod(now: now, replacedAt: late, firstReachedAt: early))
        #expect(!PhotoSweep.isInQuietPeriod(now: now, replacedAt: early, firstReachedAt: early))
    }

    // MARK: - 第一次跑到：不清、记下

    @Test("从 1.0 升上来（有小票、有没人指着的照片、没有任何记号）：第一趟不清、连库都不读，记下传进去的 now；被指着的当然也在")
    func theFirstRunOfAnUpgradedPhoneSweepsNothingAndRemembersTheMoment() throws {
        try withWorld { w in
            let kept = try plant(w), stray = try plant(w)
            let tx = try E6Test.receipt(w.ctx)
            tx.photoFileName = kept
            try w.ctx.save()
            #expect(StreetSettings.photoSweepFirstReachedAt == nil && StreetSettings.lastLedgerReplacedAt == nil)
            // 读库会抛的读法照样返回 0、不抛：第一趟根本没读库。
            #expect(try sweep(w, now: now, replacedAt: nil, firstReachedAt: nil, read: { _ in throw Boom() }) == 0)
            #expect(exists(w, stray) && exists(w, kept))
            #expect(StreetSettings.photoSweepFirstReachedAt == now)
        }
    }

    @Test("记下之后：1 天后 / 差 1 秒满 30 天都不清，不改记号；正好满 30 天照原五条规矩清（没人指着的删、被指着的留）")
    func afterTheFirstRunTheSweepWaitsThirtyDays() throws {
        try withWorld { w in
            let kept = try plant(w), stray = try plant(w)
            let tx = try E6Test.receipt(w.ctx)
            tx.photoFileName = kept
            try w.ctx.save()
            #expect(try sweep(w, now: now, replacedAt: nil, firstReachedAt: nil) == 0)
            let recorded = try #require(StreetSettings.photoSweepFirstReachedAt)
            for offset in [day, quiet - 1] {
                #expect(try sweep(w, now: now.addingTimeInterval(offset), replacedAt: nil, firstReachedAt: recorded) == 0, "offset \(offset)")
                #expect(exists(w, stray) && exists(w, kept), "offset \(offset)")
                #expect(StreetSettings.photoSweepFirstReachedAt == recorded, "offset \(offset)")
            }
            #expect(try sweep(w, now: now.addingTimeInterval(quiet), replacedAt: nil, firstReachedAt: recorded) == 1)
            #expect(!exists(w, stray) && exists(w, kept))
        }
    }

    @Test("默认参数（生产里的路）：没有记号 ⇒ 第一趟记下真实时钟、不清；第二趟不改它、也不清")
    func theDefaultArgumentsRecordTheRealClockOnTheFirstRun() throws {
        try withWorld { w in
            let stray = try plant(w)
            _ = try E6Test.receipt(w.ctx)
            func runWithDefaults() throws -> Int {
                try LedgerStoreHealth.$forcedDegraded.withValue(false) { try PhotoSweep.run(context: w.ctx) }
            }
            let before = Date()
            #expect(try runWithDefaults() == 0)
            let after = Date()
            let first = try #require(StreetSettings.photoSweepFirstReachedAt)
            #expect(first >= before && first <= after)
            #expect(exists(w, stray))
            #expect(try runWithDefaults() == 0)
            #expect(StreetSettings.photoSweepFirstReachedAt == first)
            #expect(exists(w, stray))
        }
    }

    @Test("默认清单里的 photoSweep 那一步：没有记号 ⇒ 第一趟没报错、没删东西、记下时刻；再跑一趟照旧不删；记号改到 30 天之前 ⇒ 删")
    func theDefaultMaintenanceStepRemembersTheFirstReach() async throws {
        let marker = LedgerReplacedMarkerGuard()
        defer { marker.putBack() }
        StreetSettings.photoSweepFirstReachedAt = nil
        let dir = E6Test.tempDirectory("photosweep-first-reach-step")
        PhotoStore.directoryOverride = dir
        defer { PhotoStore.directoryOverride = nil; try? FileManager.default.removeItem(at: dir) }
        let (container, ctx) = try E6Test.store()
        _ = container
        _ = try E6Test.receipt(ctx)
        let step = try #require(StreetMaintenance.defaultSteps.first { $0.name == "photoSweep" })
        let stray = UUID().uuidString + ".jpg"
        let strayURL = dir.appendingPathComponent(stray)
        try Data("jpeg".utf8).write(to: strayURL)

        let before = Date()
        let first = await LedgerStoreHealth.$forcedDegraded.withValue(false) { await StreetMaintenance.run([step], context: ctx) }
        #expect(first.done == ["photoSweep"] && first.failed.isEmpty)
        #expect(FileManager.default.fileExists(atPath: strayURL.path))
        let recorded = try #require(StreetSettings.photoSweepFirstReachedAt)
        #expect(recorded >= before && recorded <= Date())

        let second = await LedgerStoreHealth.$forcedDegraded.withValue(false) { await StreetMaintenance.run([step], context: ctx) }
        #expect(second.done == ["photoSweep"] && second.failed.isEmpty)
        #expect(FileManager.default.fileExists(atPath: strayURL.path))
        #expect(StreetSettings.photoSweepFirstReachedAt == recorded)

        StreetSettings.photoSweepFirstReachedAt = Date().addingTimeInterval(-(PhotoSweep.quietSecondsAfterLedgerReplaced + 86_400))
        let third = await LedgerStoreHealth.$forcedDegraded.withValue(false) { await StreetMaintenance.run([step], context: ctx) }
        #expect(third.done == ["photoSweep"] && third.failed.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: strayURL.path))
    }

    @Test("账本降级：照旧最前面返回、不记（记号还是空）")
    func aDegradedLedgerDoesNotRecordTheFirstReach() throws {
        try withWorld { w in
            let stray = try plant(w)
            _ = try E6Test.receipt(w.ctx)
            let n = try LedgerStoreHealth.$forcedDegraded.withValue(true) {
                try PhotoSweep.run(context: w.ctx, now: now, replacedAt: nil, firstReachedAt: nil)
            }
            #expect(n == 0)
            #expect(StreetSettings.photoSweepFirstReachedAt == nil)
            #expect(exists(w, stray))
        }
    }

    // MARK: - 门：不满 30 天不清 · 满了照五条规矩

    @Test("记着第一次跑到的时刻、不满 30 天（刚记 / 1 小时前 / 差 1 小时满 / 差 1 秒满）：不清、连库都不读、不改记号；时钟往回拨（记号比 now 晚）同样不清")
    func insideThirtyDaysOfTheFirstReachNothingIsDeleted() throws {
        try withWorld { w in
            let kept = try plant(w), stray = try plant(w)
            let tx = try E6Test.receipt(w.ctx)
            tx.photoFileName = kept
            try w.ctx.save()
            let offsets: [TimeInterval] = [0, 3_600, quiet - 3_600, quiet - 1]
            for offset in offsets {
                let reached = now.addingTimeInterval(-offset)
                #expect(try sweep(w, now: now, replacedAt: nil, firstReachedAt: reached, read: { _ in throw Boom() }) == 0, "offset \(offset)")
                #expect(exists(w, stray) && exists(w, kept), "offset \(offset)")
            }
            for ahead: TimeInterval in [1, 3_600, 400 * day] {
                #expect(try sweep(w, now: now, replacedAt: nil, firstReachedAt: now.addingTimeInterval(ahead)) == 0, "ahead \(ahead)")
                #expect(exists(w, stray), "ahead \(ahead)")
            }
            #expect(StreetSettings.photoSweepFirstReachedAt == nil)         // 传进去的不是真设置，真设置一直没被写
        }
    }

    @Test("满了（正好 / 多 1 秒 / 多 1 天 / 一年前）：没人指着的删；被指着的 / 回执里有的 / 这一趟存的照旧不删")
    func afterThirtyDaysOfTheFirstReachTheFiveRulesApplyAsBefore() throws {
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
                #expect(try sweep(w, now: now, replacedAt: nil, firstReachedAt: now.addingTimeInterval(-offset)) == 1, "offset \(offset)")
                #expect(!exists(w, stray), "offset \(offset)")
                #expect(exists(w, pointedAt) && exists(w, inRecord) && exists(w, fresh), "offset \(offset)")
            }
        }
    }

    // MARK: - 和换账本的记号：谁晚听谁的

    @Test("换账本的记号更晚：第一次跑到早就满了、换账本才 10 天 ⇒ 不清；换账本满 30 天（第一次跑到更早）⇒ 清；差 1 秒满不清")
    func theReplacedMarkerIsLaterSoItDecides() throws {
        try withWorld { w in
            let stray = try plant(w)
            _ = try E6Test.receipt(w.ctx)
            let longAgo = now.addingTimeInterval(-400 * day)
            #expect(try sweep(w, now: now, replacedAt: now.addingTimeInterval(-10 * day), firstReachedAt: longAgo) == 0)
            #expect(try sweep(w, now: now, replacedAt: now.addingTimeInterval(-(quiet - 1)), firstReachedAt: longAgo) == 0)
            #expect(exists(w, stray))
            #expect(try sweep(w, now: now, replacedAt: now.addingTimeInterval(-quiet), firstReachedAt: longAgo) == 1)
            #expect(!exists(w, stray))
        }
    }

    @Test("第一次跑到的记号更晚：换账本早就满了、第一次跑到才 10 天 ⇒ 不清；第一次跑到满 30 天（换账本更早）⇒ 清；差 1 秒满不清")
    func theFirstReachMarkerIsLaterSoItDecides() throws {
        try withWorld { w in
            let stray = try plant(w)
            _ = try E6Test.receipt(w.ctx)
            let longAgo = now.addingTimeInterval(-400 * day)
            #expect(try sweep(w, now: now, replacedAt: longAgo, firstReachedAt: now.addingTimeInterval(-10 * day)) == 0)
            #expect(try sweep(w, now: now, replacedAt: longAgo, firstReachedAt: now.addingTimeInterval(-(quiet - 1))) == 0)
            #expect(exists(w, stray))
            #expect(try sweep(w, now: now, replacedAt: longAgo, firstReachedAt: now.addingTimeInterval(-quiet)) == 1)
            #expect(!exists(w, stray))
        }
    }

    // MARK: - 备份盖不掉它

    /// 这一组测试的进出：两个记号存下放回；设置写回（导入会把备份里的设置写进真的 defaults）；事件总线清空。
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

    private func goodBackup() throws -> Data {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        return try ExportEngine.backupJSON(context: ctx)
    }

    @Test("备份盖不掉它：备份的设置里硬塞同名的键（短名和带 v7. 前缀的两种），导进来之后这一格仍是原值；导出的备份里也没有它")
    func aBackupCannotOverwriteTheFirstReachMarker() throws {
        let saved = Saved(); defer { saved.putBack() }
        let reached = E6Test.date(2026, 11, 20, 8)
        StreetSettings.photoSweepFirstReachedAt = reached
        StreetSettings.billingDay = 15
        let clean = String(decoding: try goodBackup(), as: UTF8.self)
        #expect(clean.components(separatedBy: "\"settings\":{").count == 2)
        #expect(!clean.contains("photoSweepFirstReached") && !clean.contains("FirstReached"))
        let labels = Mirror(reflecting: ExportEngine.BackupSettings.current()).children.compactMap(\.label)
        #expect(!labels.isEmpty)
        #expect(!labels.contains { $0.localizedCaseInsensitiveContains("reached") || $0.localizedCaseInsensitiveContains("sweep") })
        let planted = Data(clean.replacingOccurrences(
            of: "\"settings\":{",
            with: "\"settings\":{\"photoSweepFirstReachedAt\":0,\"v7.photoSweepFirstReachedAt\":0,").utf8)
        #expect(String(decoding: planted, as: UTF8.self).contains("\"v7.photoSweepFirstReachedAt\":0"))
        StreetSettings.billingDay = 1                                  // 本机换成相反的，导入之后应该是备份里的 15
        let (c, ctx) = try E6Test.store()
        _ = c
        try E6Test.receipt(ctx, amount: 99, merchant: "Phone Only Café")
        _ = try ImportEngine.importBackup(planted, context: ctx)
        #expect(StreetSettings.billingDay == 15)                        // 备份里的设置确实写回了
        #expect(StreetSettings.photoSweepFirstReachedAt == reached)     // 这一格没被动
        #expect(StreetSettings.defaults.object(forKey: "v7.photoSweepFirstReachedAt") as? Date == reached)
    }

    // MARK: - 从头到尾

    @Test("从头到尾（1.0 里换进 B、没有 1.1 的记号 → 升到 1.1 的第一次维护 → 照片还在 → 换回 A，照片读得到）")
    func anUpgradeRightAfterAReplaceIn10KeepsThePhotoSoReplacingBackWorks() async throws {
        let saved = Saved()
        let steps = StreetMaintenance.steps
        defer { saved.putBack(); StreetMaintenance.steps = steps; PhotoStore.directoryOverride = nil }
        let dir = E6Test.tempDirectory("photosweep-first-reach-scenario")
        PhotoStore.directoryOverride = dir
        defer { try? FileManager.default.removeItem(at: dir) }
        // 账本 A：一张小票指着照片目录里一个真实的 JPEG；账本 B：另一本，不带这张照片。
        let photo = UUID().uuidString + ".jpg"
        try #require(E6Test.solidImage(.orange).jpegData(compressionQuality: 0.8)).write(to: dir.appendingPathComponent(photo))
        let (cA, ctx) = try E6Test.store()
        _ = cA
        let tx = try E6Test.receipt(ctx, merchant: "Kettle Co")
        tx.photoFileName = photo
        try ctx.save()
        let txID = tx.id
        let backupA = try ExportEngine.backupJSON(context: ctx)
        let (cB, other) = try E6Test.store()
        _ = cB
        try E6Test.receipt(other, amount: 3.2, merchant: "Pret")
        let backupB = try ExportEngine.backupJSON(context: other)
        #expect(PhotoStore.load(photo) != nil)

        // 「在 1.0 里」换进 B：1.0 没有换账本的记号、也没有第一次跑到的记号 ⇒ 两个都清掉。
        _ = try ImportEngine.importBackup(backupB, context: ctx)
        StreetSettings.lastLedgerReplacedAt = nil
        StreetSettings.photoSweepFirstReachedAt = nil
        #expect(E6Test.transactions(ctx).allSatisfy { $0.photoFileName != photo })

        // 升到 1.1 的第一次启动维护（只跑 photoSweep 那一步，读真的记号）：照片还在，记下了第一次跑到。
        let step = try #require(StreetMaintenance.defaultSteps.first { $0.name == "photoSweep" })
        let report = await LedgerStoreHealth.$forcedDegraded.withValue(false) { await StreetMaintenance.run([step], context: ctx) }
        #expect(report.done == ["photoSweep"] && report.failed.isEmpty)
        #expect(PhotoStore.exists(photo))
        #expect(StreetSettings.photoSweepFirstReachedAt != nil)

        // 换回 A：小票回来了，文件名对得上、照片读得到。
        _ = try ImportEngine.importBackup(backupA, context: ctx)
        let back = try #require(E6Test.transaction(txID, ctx))
        #expect(back.photoFileName == photo)
        #expect(PhotoStore.load(photo) != nil)
    }
}
