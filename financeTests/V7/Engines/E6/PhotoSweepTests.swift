//
//  PhotoSweepTests.swift
//  financeTests · v7 引擎：照片文件清理（`PhotoSweep`，题 365 B）
//
//  钉住：有小票指着的不删（含钱庄 / AA 之类任何种类的小票）、只有保修件指着的不删（含收起的）、只在剩下的回执载荷里出现的不删（删小票之后 / 去掉照片之后各一条）、
//  `trim` 之后不在任何回执里的才删、这一趟新存的不删、名字不是 `<UUID>.jpg` 的 / 子文件夹不碰、账本降级 / 读库抛错 / 账本里什么都没有时一个都不删、
//  清理抛错不拖累后面的维护步骤、默认清单里它排在回执修剪之后、导入备份换掉账本之后：当场不清（换账本之后 30 天内整步不做），过了安静期才清旧账本的照片、新账本指着的留下。
//  换账本之后安静期那一道门本身、记号的写入、三条路、从头到尾的那条在 `PhotoSweepAfterReplaceTests.swift`。
//  照片目录换成临时目录（`PhotoStore.directoryOverride`）；「老的、没人用的」文件直接写进目录（不走 `PhotoStore.save`：`save` 存的会被当成这一趟新存的）。
//  ⚠️ 「上次换账本」那个记号是真的设置（进程级、落盘），每条测试进出都存下、清空、放回（`LedgerReplacedMarkerGuard`）：别的套件的恢复测试会把它写成「刚换过」，
//  不清的话这里「没人指着就删」的断言会因为残留的记号变红。
//  ⚠️ 「第一次跑到清照片这一步」那个记号（`PhotoSweep` 第七道门，题 520 A，`docs/v7/ai/RULINGS.md` 第 185 条）同理：没有它第一趟只记不清。这里「没人指着就删」的那些测试都明着传一个很早的时刻
//  （`LedgerReplacedMarkerGuard.longAgo`），表示「这台手机早就跑到过这一步」；第一次跑到本身的测试在 `PhotoSweepFirstReachTests.swift`。
//

import Testing
import Foundation
import SwiftData
import UIKit
@testable import finance

@Suite(.v7Serial)
@MainActor
struct PhotoSweepTests {

    private struct Boom: Error {}

    // MARK: - 小工具

    private struct World {
        let dir: URL
        let container: ModelContainer
        let ctx: ModelContext
    }

    /// 临时照片目录 + 一份空的内存库；跑完复原。
    private func withWorld<T>(_ body: (World) throws -> T) throws -> T {
        let marker = LedgerReplacedMarkerGuard()           // 记号清空（别的套件残留的「刚换过账本」会让整步不做），跑完放回
        defer { marker.putBack() }
        let dir = E6Test.tempDirectory("photosweep")
        PhotoStore.directoryOverride = dir
        defer { PhotoStore.directoryOverride = nil; try? FileManager.default.removeItem(at: dir) }
        let (container, ctx) = try E6Test.store()
        return try body(World(dir: dir, container: container, ctx: ctx))
    }

    /// 往照片目录里直接放一个 `<UUID>.jpg`（内容随便；不经 `PhotoStore.save`，所以不算「这一趟存的」）。
    @discardableResult
    private func plant(_ w: World, name: String = UUID().uuidString + ".jpg") throws -> String {
        try Data("jpeg".utf8).write(to: w.dir.appendingPathComponent(name))
        return name
    }

    private func exists(_ w: World, _ name: String) -> Bool {
        FileManager.default.fileExists(atPath: w.dir.appendingPathComponent(name).path)
    }

    /// 清一趟（强制「账本没降级」，免得宿主 App 的真库状态影响结果）。`now` 默认真实现在；要看「过了安静期」就传一个更晚的。
    /// 「第一次跑到」的时刻明着传一个很早的（这台手机早就跑到过这一步）：不然没有记号的第一趟只记不清。
    @discardableResult
    private func sweep(_ w: World, read: PhotoSweep.Reader = PhotoSweep.liveRead, now: Date = Date()) throws -> Int {
        try LedgerStoreHealth.$forcedDegraded.withValue(false) {
            try PhotoSweep.run(context: w.ctx, read: read, now: now, firstReachedAt: LedgerReplacedMarkerGuard.longAgo)
        }
    }

    // MARK: - 谁指着就不删

    @Test func aReceiptThatPointsAtItKeepsIt() throws {
        try withWorld { w in
            let kept = try plant(w), stray = try plant(w)
            let tx = try E6Test.receipt(w.ctx)
            tx.photoFileName = kept
            try w.ctx.save()
            #expect(try sweep(w) == 1)
            #expect(exists(w, kept))
            #expect(!exists(w, stray))
        }
    }

    @Test func receiptsOfAnyKindKeepTheirPhoto() throws {
        try withWorld { w in
            // 钱庄 / AA / 补记：只要是库里的一行小票、指着它，就留着
            let vault = try plant(w), aa = try plant(w), backfill = try plant(w)
            let a = try E6Test.receipt(w.ctx, merchant: "Vault", kind: .topUp)
            a.photoFileName = vault
            let b = try E6Test.receipt(w.ctx, merchant: "AA dinner", kind: .loanOut)
            b.photoFileName = aa
            let c = try E6Test.receipt(w.ctx, merchant: "From a screenshot")
            c.photoFileName = backfill
            c.source = ReceiptSource.ocr
            try w.ctx.save()
            #expect(try sweep(w) == 0)
            #expect(exists(w, vault) && exists(w, aa) && exists(w, backfill))
        }
    }

    @Test func aWarrantyItemThatPointsAtItKeepsItIncludingArchivedOnes() throws {
        try withWorld { w in
            let active = try plant(w), archived = try plant(w), stray = try plant(w)
            let now = E6Test.date(2026, 11, 24)
            w.ctx.insert(WarrantyItem(name: "Kettle", boughtOn: now, until: now.addingTimeInterval(86_400 * 365), photoFileName: active))
            w.ctx.insert(WarrantyItem(name: "Old toaster", boughtOn: now.addingTimeInterval(-86_400 * 800),
                                      until: now.addingTimeInterval(-86_400 * 30), photoFileName: archived,
                                      archivedAt: now.addingTimeInterval(-86_400 * 30)))
            try w.ctx.save()
            #expect(try sweep(w) == 1)          // 库里一张小票也没有，但有保修件 ⇒ 照做
            #expect(exists(w, active) && exists(w, archived))
            #expect(!exists(w, stray))
        }
    }

    @Test func aRemainingReceiptPayloadKeepsItAfterThePhotoWasRemoved() throws {
        try withWorld { w in
            let photo = try plant(w), stray = try plant(w)
            let tx = try E6Test.receipt(w.ctx)
            try ReceiptWriter.editPhoto(tx, to: photo, context: w.ctx)
            try ReceiptWriter.editPhoto(tx, to: nil, context: w.ctx)           // 去掉：库里不再指着，「去掉」那条回执的载荷里带着它
            #expect(tx.photoFileName == nil)
            #expect(try sweep(w) == 1)
            #expect(exists(w, photo))                                          // 还能撤销 ⇒ 不能删
            #expect(!exists(w, stray))
        }
    }

    @Test func aRemainingReceiptPayloadKeepsItAfterTheReceiptWasDeleted() throws {
        try withWorld { w in
            let photo = try plant(w), stray = try plant(w)
            let tx = try E6Test.receipt(w.ctx)
            try ReceiptWriter.editPhoto(tx, to: photo, context: w.ctx)
            // 把「加照片」那条回执删掉，只剩「删小票」那条：载荷里的小票快照带着照片名
            for record in try w.ctx.fetch(FetchDescriptor<ChangeRecord>()) { w.ctx.delete(record) }
            try w.ctx.save()
            try ReceiptWriter.delete(tx, context: w.ctx)
            #expect(try w.ctx.fetch(FetchDescriptor<Transaction>()).isEmpty)
            let other = try E6Test.receipt(w.ctx, merchant: "Another")         // 库里还得有别的小票，免得被当成「账本是空的」
            _ = other
            #expect(try sweep(w) == 1)
            #expect(exists(w, photo))
            #expect(!exists(w, stray))
        }
    }

    // MARK: - 谁也不指着才删

    @Test func afterTrimDropsEveryRecordThatMentionedIt_theFileIsRemoved() throws {
        try withWorld { w in
            let photo = try plant(w)
            let tx = try E6Test.receipt(w.ctx)
            try ReceiptWriter.editPhoto(tx, to: photo, context: w.ctx)
            try ReceiptWriter.editPhoto(tx, to: nil, context: w.ctx)
            #expect(try sweep(w) == 0)                                         // 回执还在 ⇒ 留着
            try HistoryEngine.trim(keeping: 0, context: w.ctx)                 // 回执只留 0 条 ⇒ 谁也不记得它了
            #expect(try w.ctx.fetch(FetchDescriptor<ChangeRecord>()).isEmpty)
            #expect(try sweep(w) == 1)
            #expect(!exists(w, photo))
        }
    }

    @Test func aPhotoNobodyMentionsIsRemovedAndTheLedgerIsUntouched() throws {
        try withWorld { w in
            let keep = try plant(w), stray1 = try plant(w), stray2 = try plant(w)
            let tx = try E6Test.receipt(w.ctx)
            tx.photoFileName = keep
            try w.ctx.save()
            let before = try ExportEngine.makeBackup(context: w.ctx).counts
            #expect(try sweep(w) == 2)
            #expect(exists(w, keep) && !exists(w, stray1) && !exists(w, stray2))
            #expect(try ExportEngine.makeBackup(context: w.ctx).counts == before)
            #expect(tx.photoFileName == keep)
        }
    }

    // MARK: - 不碰的

    @Test func aPhotoSavedThisLaunchIsKept() throws {
        try withWorld { w in
            let fresh = try PhotoStore.save(E6Test.solidImage(.orange))        // 这一趟存的：C9 / A6 可能还没来得及写进库
            #expect(PhotoStore.wasSavedThisLaunch(fresh))
            let stray = try plant(w)
            _ = try E6Test.receipt(w.ctx)
            #expect(try sweep(w) == 1)
            #expect(exists(w, fresh))
            #expect(!exists(w, stray))
        }
    }

    @Test func onlyFilesNamedLikeOurOwnAreEverTouched() throws {
        try withWorld { w in
            let uuid = UUID()
            let foreign = [
                "IMG_0001.jpg", "notes.txt", "photo.jpeg",
                uuid.uuidString.lowercased() + ".jpg",                         // 我们存的是大写 UUID
                uuid.uuidString + ".png", uuid.uuidString + ".jpg.bak", ".hidden.jpg",
                "X" + UUID().uuidString + ".jpg",
            ]
            for name in foreign { try plant(w, name: name) }
            // 子文件夹：叫得像我们的文件名，里面还放着一个 `<UUID>.jpg`
            let folder = UUID().uuidString + ".jpg"
            let folderURL = w.dir.appendingPathComponent(folder, isDirectory: true)
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
            let inner = UUID().uuidString + ".jpg"
            try Data("jpeg".utf8).write(to: folderURL.appendingPathComponent(inner))
            let sub = w.dir.appendingPathComponent("Sub", isDirectory: true)
            try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
            let nested = UUID().uuidString + ".jpg"
            try Data("jpeg".utf8).write(to: sub.appendingPathComponent(nested))

            let stray = try plant(w)
            _ = try E6Test.receipt(w.ctx)
            #expect(try sweep(w) == 1)
            #expect(!exists(w, stray))
            for name in foreign { #expect(exists(w, name), "foreign file survives") }
            #expect(exists(w, folder))
            #expect(FileManager.default.fileExists(atPath: folderURL.appendingPathComponent(inner).path))
            #expect(FileManager.default.fileExists(atPath: sub.appendingPathComponent(nested).path))
            #expect(PhotoStore.isOwnFileName(stray))
            #expect(!PhotoStore.isOwnFileName(uuid.uuidString.lowercased() + ".jpg"))
            #expect(!PhotoStore.isOwnFileName("../" + stray))
        }
    }

    // MARK: - 账本不健康就不做

    @Test func aDegradedLedgerDeletesNothing() throws {
        try withWorld { w in
            let stray = try plant(w)
            _ = try E6Test.receipt(w.ctx)
            let n = try LedgerStoreHealth.$forcedDegraded.withValue(true) {
                try PhotoSweep.run(context: w.ctx, firstReachedAt: LedgerReplacedMarkerGuard.longAgo)
            }
            #expect(n == 0)
            #expect(exists(w, stray))
        }
    }

    @Test func aFailedReadDeletesNothingAndThrows() throws {
        try withWorld { w in
            let stray = try plant(w)
            _ = try E6Test.receipt(w.ctx)
            #expect(throws: Boom.self) { try sweep(w, read: { _ in throw Boom() }) }
            #expect(exists(w, stray))
        }
    }

    @Test func anEmptyLedgerDeletesNothing() throws {
        try withWorld { w in
            let stray = try plant(w)
            #expect(try sweep(w) == 0)
            #expect(exists(w, stray))
            // 有回执、没有小票和保修件，也算「账本不对劲」
            try ReceiptWriter.editPhoto(try E6Test.receipt(w.ctx), to: try plant(w), context: w.ctx)
            for tx in try w.ctx.fetch(FetchDescriptor<Transaction>()) { w.ctx.delete(tx) }
            try w.ctx.save()
            #expect(try sweep(w) == 0)
            #expect(exists(w, stray))
        }
    }

    // MARK: - 挂在维护里

    @Test func aFailingSweepDoesNotStopTheStepsAfterIt() async throws {
        let marker = LedgerReplacedMarkerGuard()           // 记号清空：不然（别的套件刚换过账本）整步不做、读库那一下根本不会抛（第一次跑到的那个记号也明着传了很早的时刻，见下面那一步）
        defer { marker.putBack() }
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        var log: [String] = []
        let steps: [StreetMaintenance.Step] = [
            ("historyTrim", { _ in log.append("historyTrim") }),
            ("photoSweep", { context in
                _ = try PhotoSweep.run(context: context, read: { _ in throw Boom() }, firstReachedAt: LedgerReplacedMarkerGuard.longAgo)
            }),
            ("after", { _ in log.append("after") }),
        ]
        let report = await StreetMaintenance.run(steps, context: context)
        #expect(log == ["historyTrim", "after"])
        #expect(report.failed.map(\.name) == ["photoSweep"])
        #expect(report.done == ["historyTrim", "after"])
    }

    @Test func theDefaultListRunsTheSweepRightAfterTheHistoryTrim() {
        let names = StreetMaintenance.defaultSteps.map(\.name)
        #expect(names.last == "photoSweep")
        #expect(names.dropLast().last == "historyTrim")
        #expect(names.filter { $0 == "photoSweep" }.count == 1)
    }

    // MARK: - 导入备份换掉账本之后

    @Test func photosOfTheOldLedgerSurviveAFreshReplaceAndAreSweptOnceTheQuietPeriodIsOver() throws {
        let marker = LedgerReplacedMarkerGuard()
        defer { marker.putBack() }
        let savedSettings = ExportEngine.BackupSettings.current()      // 导入会把备份里的设置写回本机：跑完放回去
        defer { savedSettings.apply() }
        let dir = E6Test.tempDirectory("photosweep-restore")
        PhotoStore.directoryOverride = dir
        defer { PhotoStore.directoryOverride = nil; try? FileManager.default.removeItem(at: dir) }
        let (container, ctx) = try E6Test.fixture()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        let w = World(dir: dir, container: container, ctx: ctx)
        let rows = E6Test.transactions(ctx)
        let newLedgerPhoto = try plant(w), oldLedgerPhoto = try plant(w)

        // 备份里：第一张小票指着 newLedgerPhoto
        rows[0].photoFileName = newLedgerPhoto
        try ctx.save()
        let data = try ExportEngine.backupJSON(context: ctx)

        // 之后（换掉之前的这本账）：第二张小票又指着 oldLedgerPhoto，并留一条提到它的回执
        rows[1].photoFileName = oldLedgerPhoto
        try ctx.save()
        try ReceiptWriter.editPhoto(rows[1], to: nil, context: ctx)
        try ReceiptWriter.editPhoto(rows[1], to: oldLedgerPhoto, context: ctx)
        #expect(try sweep(w) == 0)                                             // 换账本之前：新旧都有人指着

        try ExportEngine.restore(from: data, context: ctx)                     // 换掉整本账：回执也跟着换成备份里的，记下换账本的时刻
        // 换账本之后当场（和 `runAfterLedgerReplaced` 跑的那一遍一样）：不满安静期，一张都不清 —— 旧账本的照片还在，用户换回对的备份还找得到
        #expect(try sweep(w) == 0)
        #expect(exists(w, newLedgerPhoto) && exists(w, oldLedgerPhoto))
        // 过了安静期（安静期后一天）：照原来五条规矩
        #expect(try sweep(w, now: Date().addingTimeInterval(PhotoSweep.quietSecondsAfterLedgerReplaced + 86_400)) == 1)
        #expect(exists(w, newLedgerPhoto))                                     // 新账本指着的留下
        #expect(!exists(w, oldLedgerPhoto))                                    // 旧账本的被清
    }
}
