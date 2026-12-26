//
//  OnboardingRestoreTests.swift
//  financeTests · v7 新手引导第一步「导入备份」在**账本没打开**时走恢复页那一套（所有者 2026-12-06 答题 431 = A；`OnboardingStartPage`）
//
//  页面是这样接的（单测钉的是它用到的控制器这一半，页面本身由界面测试 / 实拍钉）：
//  · 选好文件那一刻 `hooks.isDegraded()` 为真 ⇒ 交给 `RestoreBackupController.chose`：摆「用这份备份重建账本？」→ 确认 ⇒ 重建钩子叫一次 ⇒ 三种结局
//    （重建好了 / 这回账本打得开了 / 没重建成）；坏文件 / CSV ⇒ 「没导进来」（字和钮同引导原来的 G6）。
//  · 重建成功之后锁住：再点「导入备份」⇒ `presentRebuiltAgainIfLocked()`：再摆一次「重建好了」、不读文件、不再重建；进程级的标记也认（引导页被重新建出来）。
//  · 账本好好的 ⇒ 这条路不碰控制器：`presentRebuiltAgainIfLocked()` 什么都不动、返回 false（页面照原样开文件选择器）。
//  · 引导里那只控制器不吃稿图摆位（`usesMockupState: false`），恢复页的那只照旧吃。
//  · 账本好好的、引导里导入成功之后，当场把启动 / 回前台那一串维护跑一遍（`OnboardingImport.replaceLedger` → 共用的 `StreetMaintenance.runAfterLedgerReplaced`，
//    和设置 › 从备份恢复「换掉」成功之后同一个调用；总控定的毛病修补，不是所有者的裁定）：成功叫一次、拿到的是那个上下文；失败 / 没动的不叫。
//  期望的字面量在这里再抄一遍（不引用产品里的函数自己比自己）。
//  跑法：`bash scripts/v7/test.sh financeTests/OnboardingRestoreTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 钩子被叫了几次、拿到了什么。
@MainActor
private final class OnboardingRestoreLog {
    var read: [URL] = []
    var imported: [Data] = []
    var rebuilt: [Data] = []
    var afterReplace: [ModelContext] = []
}

private let pickedFile = URL(fileURLWithPath: "/tmp/onboarding-restore-test-never-read.json")

/// 夹具账本导出的一份好备份 + 各表行数。
private func goodBackupFile() throws -> (data: Data, counts: ExportEngine.BackupCounts) {
    let (container, ctx) = try E6Test.fixture()
    _ = container
    return (try ExportEngine.backupJSON(context: ctx), try ExportEngine.makeBackup(context: ctx).counts)
}

@Suite(.v7Serial)
@MainActor
struct OnboardingRestoreTests {

    /// 引导里的那只控制器：`read` 直接给 `data`（不碰磁盘），降级 / 进程级标记钉死，不吃稿图摆位。
    private func makeOnboardingController(
        data: Data?, degraded: Bool = true, fullQuit: Bool = false,
        rebuildResult: Result<LedgerRestore.Outcome, Error> = .success(.rebuilt(ExportEngine.BackupCounts(transactions: 3)))
    ) -> (RestoreBackupController, OnboardingRestoreLog) {
        let log = OnboardingRestoreLog()
        var hooks = RestoreBackupController.Hooks()
        hooks.isDegraded = { degraded }
        hooks.findAutoBackup = { nil }
        hooks.read = { url in
            log.read.append(url)
            guard let data else { throw ImportEngine.Failure.unreadable }
            return data
        }
        hooks.phoneReceipts = { _ in 7 }
        hooks.importBackup = { data, _ in
            log.imported.append(data)
            return ExportEngine.BackupCounts(transactions: 3)
        }
        hooks.rebuild = { data in
            log.rebuilt.append(data)
            return try rebuildResult.get()
        }
        hooks.needsFullQuit = { fullQuit }
        hooks.afterReplace = { context in log.afterReplace.append(context) }
        return (RestoreBackupController(hooks: hooks, usesMockupState: false), log)
    }

    private func face(_ c: RestoreBackupController, _ lang: String = "zh-Hans") throws -> RestoreBackupController.Face {
        try #require(c.sheet).face(lang: lang)
    }

    // MARK: 选好文件 → 确认重建

    @Test("账本没打开：引导里选好一份好备份 ⇒ 摆「用这份备份重建账本？」（数是备份里的）；钮 算了 / 重建；读了一次、什么都没写")
    func pickingWhileDegradedAsksToRebuild() throws {
        let good = try goodBackupFile()
        let (c, log) = makeOnboardingController(data: good.data)
        let (container, ctx) = try E6Test.store()
        _ = container
        c.chose(.success([pickedFile]), context: ctx)
        #expect(c.sheet == .confirmRebuild(receipts: good.counts.transactions, shops: good.counts.categories))
        #expect(log.read == [pickedFile])
        #expect(log.rebuilt.isEmpty && log.imported.isEmpty && log.afterReplace.isEmpty)
        let zh = RestoreBackupController.Sheet.confirmRebuild(receipts: 1315, shops: 10).face(lang: "zh-Hans")
        #expect(zh.title == "用这份备份重建账本？")
        #expect(zh.note == "账本这次没打开。会用备份里的 1,315 张小票、10 家店重建账本；原来那份挪到一边，不删。")
        #expect(zh.buttons.map(\.title) == ["算了", "重建"])
        #expect(zh.buttons.map(\.role) == [.dismiss, .confirm])
        let en = RestoreBackupController.Sheet.confirmRebuild(receipts: 1315, shops: 10).face(lang: "en")
        #expect(en.title == "Rebuild the ledger from this backup?")
        #expect(en.buttons.map(\.title) == ["Cancel", "Rebuild"])
        // 「算了」：什么都不做，之后再确认也补不出重建。
        c.close()
        #expect(c.sheet == nil)
        c.confirm(context: ctx)
        #expect(log.rebuilt.isEmpty && log.imported.isEmpty)
    }

    // MARK: 三种结局

    @Test("账本没打开：确认重建 + 重建好了 ⇒ 重建钩子叫一次（拿到的是读出来的那份）、不碰换整本账；摆「重建好了」（E28）；这一趟锁住")
    func rebuiltLocksTheOnboardingToo() throws {
        let good = try goodBackupFile()
        let (c, log) = makeOnboardingController(data: good.data, rebuildResult: .success(.rebuilt(good.counts)))
        let (container, ctx) = try E6Test.store()
        _ = container
        c.chose(.success([pickedFile]), context: ctx)
        c.confirm(context: ctx)
        #expect(log.rebuilt == [good.data])
        #expect(log.imported.isEmpty && log.afterReplace.isEmpty)
        #expect(c.sheet == .rebuilt)
        #expect(c.isLocked)
        #expect(try face(c).title == "重建好了。")
        #expect(try face(c).note == "请完全退出 App 再打开。")
        #expect(try face(c, "en").title == "Rebuilt.")
        #expect(try face(c, "en").note == "Quit the app completely, then open it again.")
        #expect(try face(c).buttons.map(\.title) == ["好"])
        #expect(try !face(c).warn)
    }

    @Test("账本没打开：确认重建 + 这回原来的账本打得开了 ⇒ 摆「这回账本打得开了，什么都没动。」（E29）；不锁")
    func storeOpensNowDoesNotLock() throws {
        let good = try goodBackupFile()
        let (c, log) = makeOnboardingController(data: good.data, rebuildResult: .success(.storeOpensNow))
        let (container, ctx) = try E6Test.store()
        _ = container
        c.chose(.success([pickedFile]), context: ctx)
        c.confirm(context: ctx)
        #expect(log.rebuilt.count == 1)
        #expect(c.sheet == .storeOpensNow)
        #expect(!c.isLocked)
        #expect(try face(c).title == "这回账本打得开了，什么都没动。")
        #expect(try face(c).note == "请完全退出 App 再打开。")
        #expect(try face(c, "en").title == "The ledger opened this time, so nothing was changed.")
        #expect(try !face(c).warn)
        // 没锁 ⇒ 再点「导入备份」照常开选择器（presentRebuiltAgain 什么都不动）。
        c.close()
        #expect(!c.presentRebuiltAgainIfLocked())
        #expect(c.sheet == nil)
    }

    @Test("账本没打开：确认重建 + 挪回去没挪全 ⇒ 摆「没重建成」（E30，橙边）；没成但存不进去 ⇒ 现成的「没导进来」；都不锁")
    func rebuildFailuresDoNotLock() throws {
        let good = try goodBackupFile()
        let (container, ctx) = try E6Test.store()
        _ = container

        let (a, _) = makeOnboardingController(
            data: good.data,
            rebuildResult: .failure(LedgerRestore.Failure.rollbackIncomplete(quarantine: nil, unrestored: ["street.store"])))
        a.chose(.success([pickedFile]), context: ctx)
        a.confirm(context: ctx)
        #expect(a.sheet == .rollbackIncomplete)
        #expect(!a.isLocked)
        #expect(try face(a).title == "没重建成。")
        #expect(try face(a).note == "原来的账本文件挪到了一边，没能全部放回原处。先别删 App。")
        #expect(try face(a, "en").title == "Rebuild failed.")
        #expect(try face(a).warn)
        #expect(try face(a).buttons.map(\.title) == ["好"])

        let (b, _) = makeOnboardingController(data: good.data, rebuildResult: .failure(ImportEngine.Failure.saveFailed))
        b.chose(.success([pickedFile]), context: ctx)
        b.confirm(context: ctx)
        #expect(b.sheet == .failed(.saveFailed))
        #expect(try face(b).note == "没能存进去，本机一张没动。先看看手机存储。")
        #expect(!b.isLocked)
    }

    // MARK: 重建成功之后再点「导入备份」

    @Test("重建成功之后：再点「导入备份」⇒ 再摆一次「重建好了」；不读文件、不再重建；选择器那一头来的结果也被锁挡住")
    func tappingImportAgainAfterARebuildShowsRebuiltAgain() throws {
        let good = try goodBackupFile()
        let (c, log) = makeOnboardingController(data: good.data, rebuildResult: .success(.rebuilt(good.counts)))
        let (container, ctx) = try E6Test.store()
        _ = container
        c.chose(.success([pickedFile]), context: ctx)
        c.confirm(context: ctx)
        c.close()                                                  // 点「好」
        #expect(c.sheet == nil)
        #expect(c.isLocked)

        #expect(c.presentRebuiltAgainIfLocked())                   // 再点「导入备份」
        #expect(c.sheet == .rebuilt)
        #expect(try face(c).title == "重建好了。")
        #expect(log.read == [pickedFile])                          // 没再读文件
        #expect(log.rebuilt.count == 1)                            // 没再建一次
        // 弹层上没有会再重建的钮：确认一次什么都不做。
        c.confirm(context: ctx)
        #expect(log.rebuilt.count == 1 && log.imported.isEmpty)
        #expect(c.sheet == .rebuilt)
        // 万一选择器那头还有结果回来（锁住了）：忽略。
        c.close()
        c.chose(.success([pickedFile]), context: ctx)
        #expect(c.sheet == nil)
        #expect(log.read == [pickedFile])
        // 再点还是同一张。
        #expect(c.presentRebuiltAgainIfLocked())
        #expect(c.sheet == .rebuilt)
    }

    @Test("引导页被重新建出来（进程级标记 `needsFullQuit` 已置）：新的控制器一出来就是锁着的；再点「导入备份」⇒ 摆「重建好了」、不读文件")
    func aFreshOnboardingPageKnowsTheProcessWideLock() throws {
        let good = try goodBackupFile()
        let (c, log) = makeOnboardingController(data: good.data, fullQuit: true)
        let (container, ctx) = try E6Test.store()
        _ = container
        #expect(c.isLocked)
        #expect(c.sheet == nil)
        #expect(c.presentRebuiltAgainIfLocked())
        #expect(c.sheet == .rebuilt)
        c.close()
        c.chose(.success([pickedFile]), context: ctx)
        #expect(c.sheet == nil)
        #expect(log.read.isEmpty && log.rebuilt.isEmpty)
    }

    @Test("账本好好的：控制器闲着 ⇒ `presentRebuiltAgainIfLocked()` 返回 false、什么都不摆（页面照原样开文件选择器）")
    func aHealthyLedgerNeverShowsRebuiltAgain() throws {
        let (c, log) = makeOnboardingController(data: nil, degraded: false)
        #expect(!c.isLocked)
        #expect(!c.presentRebuiltAgainIfLocked())
        #expect(c.sheet == nil)
        #expect(log.read.isEmpty && log.rebuilt.isEmpty && log.imported.isEmpty)
        // 页面里「选好文件那一刻」看的就是这一个钩子。
        #expect(!c.hooks.isDegraded())
        let (d, _) = makeOnboardingController(data: nil, degraded: true)
        #expect(d.hooks.isDegraded())
    }

    // MARK: 坏文件 / 取消

    @Test("账本没打开：选到 CSV ⇒ 恢复页那张「没导进来」，字和钮同引导原来的 G6（标题 / 钮用的是同一份 `OnboardingCopy.importFailed`）；不会摆「重建」")
    func badFilesSpeakLikeG6() throws {
        let (c, log) = makeOnboardingController(data: Data("date,amount,merchant\n2026-11-01,3.2,Pret\n".utf8))
        let (container, ctx) = try E6Test.store()
        _ = container
        c.chose(.success([pickedFile]), context: ctx)
        #expect(c.sheet == .failed(.csvNotSupported))
        c.confirm(context: ctx)
        #expect(log.rebuilt.isEmpty && log.imported.isEmpty)
        for lang in ["zh-Hans", "en"] {
            let f = try face(c, lang)
            let g6 = OnboardingCopy.importFailed(lang: lang)
            #expect(f.title == g6.title)
            #expect(f.buttons.map(\.title) == [g6.retry, g6.ok])
            #expect(f.note == ImportEngine.message(for: .csvNotSupported, lang: lang))
            #expect(f.warn)
        }
        #expect(try face(c).buttons.map(\.role) == [.retryPick, .dismiss])
        #expect(try face(c).title == "没导进来")
        #expect(try face(c).note == "CSV 是导出看的表格，导入要选 JSON 备份。")
    }

    @Test("账本没打开：读不出 ⇒ 「读不出这个文件，换一个试试」；选择器点取消 / 没选 ⇒ 什么都没发生")
    func unreadableAndCancel() throws {
        let (c, log) = makeOnboardingController(data: nil)
        let (container, ctx) = try E6Test.store()
        _ = container
        c.chose(.failure(CocoaError(.userCancelled)), context: ctx)
        #expect(c.sheet == nil)
        c.chose(.success([]), context: ctx)
        #expect(c.sheet == nil)
        #expect(log.read.isEmpty)
        c.chose(.success([pickedFile]), context: ctx)
        #expect(c.sheet == .failed(.unreadable))
        #expect(try face(c).note == "读不出这个文件，换一个试试。")
        #expect(try face(c).buttons.map(\.title) == ["换一个文件", "好"])
        #expect(log.rebuilt.isEmpty)
    }

    // MARK: 账本好好的：引导里导入成功之后跑维护

    @Test("账本好好的：引导里导入成功 ⇒ `afterReplace` 叫一次（拿到的就是传进去的上下文）；`importBackup` 收到的是传进去的那份字节；交回备份里的行数")
    func guideImportRunsMaintenanceOnceOnSuccess() throws {
        let good = try goodBackupFile()
        let (container, ctx) = try E6Test.store()
        _ = container
        let log = OnboardingRestoreLog()
        var hooks = OnboardingImport.Hooks()
        hooks.importBackup = { data, _ in
            log.imported.append(data)
            return good.counts
        }
        hooks.afterReplace = { context in log.afterReplace.append(context) }
        let result = OnboardingImport.replaceLedger(with: good.data, context: ctx, hooks: hooks)
        guard case .success(let counts) = result else {
            Issue.record("导入应该成功")
            return
        }
        #expect(counts == good.counts)
        #expect(log.imported == [good.data])
        #expect(log.afterReplace.count == 1)
        #expect(log.afterReplace.first === ctx)
    }

    @Test("账本好好的：引导里导入没成（各档 `ImportEngine.Failure`、系统别的错）⇒ 不叫 `afterReplace`；交回的是 E6 的那一档（别的错当「存不进去」）")
    func guideImportFailureDoesNotRunMaintenance() throws {
        let (container, ctx) = try E6Test.store()
        _ = container
        let cases: [(error: Error, expected: ImportEngine.Failure)] = [
            (ImportEngine.Failure.corrupted, .corrupted), (ImportEngine.Failure.saveFailed, .saveFailed),
            (ImportEngine.Failure.databaseUnavailable, .databaseUnavailable), (ImportEngine.Failure.notV7Backup, .notV7Backup),
            (CocoaError(.fileWriteOutOfSpace), .saveFailed),
        ]
        for item in cases {
            let log = OnboardingRestoreLog()
            var hooks = OnboardingImport.Hooks()
            hooks.importBackup = { _, _ in throw item.error }
            hooks.afterReplace = { context in log.afterReplace.append(context) }
            let result = OnboardingImport.replaceLedger(with: Data("x".utf8), context: ctx, hooks: hooks)
            guard case .failure(let failure) = result else {
                Issue.record("导入应该失败")
                continue
            }
            #expect(failure == item.expected)
            #expect(log.afterReplace.isEmpty)
        }
    }

    @Test("账本好好的：默认的 `importBackup` = 真的 `ImportEngine.importBackup`：手机上原来那张小票换成备份里的，成功叫一次；坏文件一张不动、不叫")
    func guideImportDefaultReallyReplacesTheBook() throws {
        let saved = ExportEngine.BackupSettings.current()      // 导入会把备份里的设置写回本机：跑完放回去
        defer { saved.apply() }
        StreetEvents.reset()
        defer { StreetEvents.reset() }

        let good = try goodBackupFile()
        let (container, ctx) = try E6Test.store()
        _ = container
        try E6Test.receipt(ctx, amount: 99.0, merchant: "Phone Only Café")
        #expect(E6Test.transactions(ctx).count == 1)

        let log = OnboardingRestoreLog()
        var hooks = OnboardingImport.Hooks()
        hooks.afterReplace = { context in log.afterReplace.append(context) }      // 不真跑维护（真的默认钩子会排通知、写小组件快照）

        // 坏文件：一张不动、不叫。
        let bad = OnboardingImport.replaceLedger(with: Data("this is not a backup at all".utf8), context: ctx, hooks: hooks)
        guard case .failure(let failure) = bad else {
            Issue.record("坏文件应该导不进去")
            return
        }
        #expect(failure == .notV7Backup)
        #expect(log.afterReplace.isEmpty)
        #expect(E6Test.transactions(ctx).count == 1)

        // 好备份：换成备份里的。
        let ok = OnboardingImport.replaceLedger(with: good.data, context: ctx, hooks: hooks)
        guard case .success(let counts) = ok else {
            Issue.record("好备份应该导得进去")
            return
        }
        #expect(counts == good.counts)
        #expect(log.afterReplace.count == 1)
        #expect(log.afterReplace.first === ctx)
        #expect(E6Test.transactions(ctx).count == good.counts.transactions)
        #expect(!E6Test.transactions(ctx).contains { $0.merchant == "Phone Only Café" })
    }

    @Test("共用的那个调用 `StreetMaintenance.runAfterLedgerReplaced`：当场把维护的步骤清单跑一遍（不看 minInterval）")
    func theSharedCallRunsTheMaintenanceSteps() async throws {
        let savedSteps = StreetMaintenance.steps
        defer { StreetMaintenance.steps = savedSteps }
        var ran = 0
        StreetMaintenance.steps = [("w3-probe", { _ in ran += 1 })]
        let (container, ctx) = try E6Test.store()
        _ = container
        StreetMaintenance.runAfterLedgerReplaced(context: ctx)
        for _ in 0..<100 where ran == 0 { try await Task.sleep(for: .milliseconds(50)) }      // 最多等 5 秒
        #expect(ran == 1)
        // 紧接着再叫一次（两趟之间不到 minInterval）也照样跑：`force`。
        StreetMaintenance.runAfterLedgerReplaced(context: ctx)
        for _ in 0..<100 where ran == 1 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(ran == 2)
    }

    // MARK: 稿图摆位

    @Test("引导里的控制器不吃恢复页的稿图摆位、也不碰那一格；恢复页的控制器照旧吃")
    func onboardingControllerLeavesTheMockupStateAlone() {
        let fake = RestoreMockupSample.fakeAutoBackup()
        RestoreMockupState.pending = RestoreMockupState.Setup(autoBackup: fake, sheet: .rebuilt, locked: true)
        defer { RestoreMockupState.reset() }

        let (onboarding, _) = makeOnboardingController(data: nil, degraded: true, fullQuit: false)
        #expect(onboarding.sheet == nil)
        #expect(!onboarding.isLocked)
        #expect(RestoreMockupState.pending != nil)                 // 没被吃掉：留给后面建出来的恢复页

        var hooks = RestoreBackupController.Hooks()
        hooks.needsFullQuit = { false }
        let page = RestoreBackupController(hooks: hooks)           // 恢复页建的那只：默认吃
        #expect(page.sheet == .rebuilt)
        #expect(page.isLocked)
    }
}
