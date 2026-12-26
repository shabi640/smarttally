//
//  RestoreBackupTests.swift
//  financeTests · v7 设置 › 账本 › 「从备份恢复」（POST-1.0 4.1 的过渡版界面逻辑；`RestoreBackupModel.swift`）
//
//  钉的是：
//  · 列表：有 / 没有自动备份两种（有就先摆它，写哪天的、几张小票几家店；没有就只剩「选一个备份文件」）；真的自动备份文件（`LedgerRestore.findAutoBackup(directory:)`）也认得出来。
//  · 账本好好的：选好文件 → 确认「换掉」（现在几张、备份里几张）→ 走 `ImportEngine.importBackup`（假的钩子记账 + 一条真的）→ 当场出「导进来了」弹层，
//    点「好」/ 点暗幕收起时才把进来的行数交给页面（回上一页）；成功那一句拆成两级、拼回去逐字节等于 `successMessage`；换不成 → 「没导进来」。算了 / 点暗幕 = 一行不动。
//  · 账本没打开：选好文件 → 确认「重建」→ 走 `LedgerRestore.rebuild`；三种结局各一句（重建好了 / 这回打得开了 / 挪回去没挪全），
//    `ImportEngine.Failure` 照 `ImportEngine.message`；重建成功之后这一趟锁住（两行不响应、再选文件无效；页上留纸条，重新进页直接是它、不再弹）；不碰 `importBackup`。
//  · 返回钮：下面压着设置写「设置」，从去处条进来（栈里只有这一页）写所在频道的名字。
//  · 坏文件分档：CSV / 乱字节 / 1.0 的旧格式 / 版本太新 / 读不出 / 选择器自己出错；换文件救得了的给「换一个文件」；用户点取消 = 什么都没发生。
//  · 去处条：字逐字（中英）、左边图标是 `import`、点了去恢复页；会话流里说一句不再挂条（钉在掌柜条上面，摆在哪 / 出不出由 `RestoreDockTests` 钉）。
//  · 弹层骨架（设计 §21）：标题 + 纸条 + 钮；回不去的 / 没办成的纸条带橙边（215 / 219 / 220），别的普通；「重建」带 ✓、「换掉」不带；
//    217–219 三句结局从第一个句号拆成两级（标题 / 纸条），拼回去逐字等于原句。
//  期望的字面量在这里**再抄一遍**（不引用产品里的函数自己比自己）。
//  ⚠️ 真的 `LedgerRestore.rebuild` 的磁盘动作（挪坏库 / 回滚）由 `LedgerRestoreTests` 钉；这里的重建一律用假钩子。
//  跑法：`bash scripts/v7/test.sh financeTests/RestoreBackupTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 小工具

/// 钩子被叫了几次、拿到了什么。
@MainActor
private final class RestoreHookLog {
    var read: [URL] = []
    var imported: [Data] = []
    var rebuilt: [Data] = []
    /// `afterReplace` 被叫了几次、拿到的是哪个上下文（换整本账成功之后才会叫）。
    var afterReplace: [ModelContext] = []
}

private let fakeFile = URL(fileURLWithPath: "/tmp/restore-backup-test-never-read.json")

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

/// 把一份好备份的 `version` 改成 999（比这一版新）。
private func newerVersionBytes(from good: Data) throws -> Data {
    var object = try #require(try JSONSerialization.jsonObject(with: good) as? [String: Any])
    object["version"] = 999
    return try JSONSerialization.data(withJSONObject: object)
}

private func makeTempDirectory() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("restore-backup-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

/// 2026-11-24 12:00 UTC（本地的「那一天」在 UTC−11 … UTC+11 之间都是 11-24）。
private let sampleExportedAt = Date(timeIntervalSince1970: 1_795_521_600)

@Suite(.v7Serial)
@MainActor
struct RestoreBackupTests {

    /// 一只控制器 + 它的记账本：`read` 一律直接给 `data`（不碰磁盘），`isDegraded` 钉死。
    private func make(data: Data? = nil, degraded: Bool, phoneReceipts: Int = 7,
                      auto: LedgerRestore.AutoBackup? = nil, fullQuit: Bool = false,
                      importResult: Result<ExportEngine.BackupCounts, Error> = .success(ExportEngine.BackupCounts(transactions: 3)),
                      rebuildResult: Result<LedgerRestore.Outcome, Error> = .success(.rebuilt(ExportEngine.BackupCounts(transactions: 3)))
    ) -> (RestoreBackupController, RestoreHookLog) {
        let recorder = RestoreHookLog()
        var hooks = RestoreBackupController.Hooks()
        hooks.isDegraded = { degraded }
        hooks.findAutoBackup = { auto }
        hooks.read = { url in
            recorder.read.append(url)
            guard let data else { throw ImportEngine.Failure.unreadable }
            return data
        }
        hooks.phoneReceipts = { _ in phoneReceipts }
        hooks.importBackup = { data, _ in
            recorder.imported.append(data)
            return try importResult.get()
        }
        hooks.rebuild = { data in
            recorder.rebuilt.append(data)
            return try rebuildResult.get()
        }
        hooks.needsFullQuit = { fullQuit }
        hooks.afterReplace = { context in recorder.afterReplace.append(context) }   // 不真跑维护
        return (RestoreBackupController(hooks: hooks), recorder)
    }

    private func emptyContext() throws -> (ModelContainer, ModelContext) { try E6Test.store() }

    /// 现在摆着那张弹层的脸（没摆弹层就是测试失败）。
    private func face(_ c: RestoreBackupController, _ lang: String = "zh-Hans") throws -> RestoreBackupController.Face {
        try #require(c.sheet).face(lang: lang)
    }

    private func autoBackup(day: Date = sampleExportedAt, receipts: Int = 12, shops: Int = 3) -> LedgerRestore.AutoBackup {
        LedgerRestore.AutoBackup(url: URL(fileURLWithPath: "/tmp/SmartTally-LatestBackup.json"), exportedAt: day,
                                 counts: ExportEngine.BackupCounts(transactions: receipts, categories: shops))
    }

    // MARK: 1. 列表

    @Test("列表：没有自动备份 ⇒ 只有「选一个备份文件」一行（中英）")
    func noAutoBackupMeansOnlyThePickRow() async {
        let (c, rec) = make(degraded: false)
        await c.appeared()
        for (lang, label) in [("zh-Hans", "选一个备份文件"), ("en", "Pick a backup file")] {
            let rows = c.rows(lang)
            #expect(rows.count == 1)
            #expect(rows.first?.kind == .pickFile)
            #expect(rows.first?.label == label)
            #expect(rows.first?.value == "JSON")
            #expect(rows.first?.small == nil)
            #expect(rows.first?.isEnabled == true)
        }
        #expect(c.autoBackup == nil)
        #expect(rec.read.isEmpty)
    }

    @Test("列表：有自动备份 ⇒ 先摆它（哪天的、几张小票几家店），再是「选一个备份文件」（中英）")
    func anAutoBackupComesFirst() async {
        let (c, _) = make(degraded: false, auto: autoBackup())
        await c.appeared()
        let zh = c.rows("zh-Hans")
        #expect(zh.map(\.kind) == [.autoBackup, .pickFile])
        #expect(zh[0].label == "用自动备份")
        #expect(zh[0].small == "2026-11-24 · 12 张小票、3 家店")
        #expect(zh[0].value == nil)
        let en = c.rows("en")
        #expect(en[0].label == "Use the automatic backup")
        #expect(en[0].small == "2026-11-24 · 12 receipts, 3 shops")
        #expect(en[1].label == "Pick a backup file")
    }

    @Test("列表：英文单数（1 receipt, 1 shop）")
    func englishSingulars() async {
        let (c, _) = make(degraded: false, auto: autoBackup(receipts: 1, shops: 1))
        await c.appeared()
        #expect(c.rows("en")[0].small == "2026-11-24 · 1 receipt, 1 shop")
    }

    @Test("恢复页别处的张数也带千分位（所有者答题 200，同 183-A）：「用自动备份」小字、重建确认的纸条、换掉确认的纸条；中文 ≥ 1000 钉整句，英文 1 和 ≥ 1000 各钉一条（单复数 + 千分位）")
    func otherCountsOnThePageAreGroupedToo() async {
        // 「用自动备份」那一行的小字。
        let (big, _) = make(degraded: false, auto: autoBackup(receipts: 1315, shops: 1060))
        await big.appeared()
        #expect(big.rows("zh-Hans")[0].small == "2026-11-24 · 1,315 张小票、1,060 家店")
        #expect(big.rows("en")[0].small == "2026-11-24 · 1,315 receipts, 1,060 shops")
        let (one, _) = make(degraded: false, auto: autoBackup(receipts: 1, shops: 1))
        await one.appeared()
        #expect(one.rows("zh-Hans")[0].small == "2026-11-24 · 1 张小票、1 家店")
        #expect(one.rows("en")[0].small == "2026-11-24 · 1 receipt, 1 shop")

        // 重建确认（216）的纸条。
        let rebuildBig = RestoreBackupController.Sheet.confirmRebuild(receipts: 1315, shops: 1060)
        #expect(rebuildBig.face(lang: "zh-Hans").note == "账本这次没打开。会用备份里的 1,315 张小票、1,060 家店重建账本；原来那份挪到一边，不删。")
        #expect(rebuildBig.face(lang: "en").note == "The ledger didn't open. This rebuilds it from the backup's 1,315 receipts and 1,060 shops. The old file is moved aside, not deleted.")
        let rebuildOne = RestoreBackupController.Sheet.confirmRebuild(receipts: 1, shops: 1)
        #expect(rebuildOne.face(lang: "zh-Hans").note == "账本这次没打开。会用备份里的 1 张小票、1 家店重建账本；原来那份挪到一边，不删。")
        #expect(rebuildOne.face(lang: "en").note == "The ledger didn't open. This rebuilds it from the backup's 1 receipt and 1 shop. The old file is moved aside, not deleted.")

        // 换掉确认（215）的纸条（新手引导那一张的现成句子，三个数）。
        let replaceBig = RestoreBackupController.Sheet.confirmReplace(phone: 1060, receipts: 1315, shops: 1200)
        #expect(replaceBig.face(lang: "zh-Hans").note == "手机上现在有 1,060 张小票；导入后换成备份里的 1,315 张小票、1,200 家店。换了就回不去。")
        #expect(replaceBig.face(lang: "en").note == "This phone has 1,060 receipts now. Importing replaces them with the backup's 1,315 receipts and 1,200 shops. This can't be undone.")
        let replaceOne = RestoreBackupController.Sheet.confirmReplace(phone: 1, receipts: 1, shops: 1)
        #expect(replaceOne.face(lang: "zh-Hans").note == "手机上现在有 1 张小票；导入后换成备份里的 1 张小票、1 家店。换了就回不去。")
        #expect(replaceOne.face(lang: "en").note == "This phone has 1 receipt now. Importing replaces them with the backup's 1 receipt and 1 shop. This can't be undone.")
    }

    @Test("列表：真的自动备份文件（`LedgerAutoBackup` 写的格式）认得出来，行数与备份一致；没文件就没有那一行")
    func aRealAutoBackupFileIsFound() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let good = try goodBackup()
        try good.data.write(to: dir.appendingPathComponent("SmartTally-LatestBackup.json"))

        var hooks = RestoreBackupController.Hooks()
        hooks.findAutoBackup = { LedgerRestore.findAutoBackup(directory: dir) }
        hooks.needsFullQuit = { false }
        let c = RestoreBackupController(hooks: hooks)
        await c.appeared()
        let found = try #require(c.autoBackup)
        #expect(found.counts == good.counts)
        #expect(c.rows("zh-Hans").map(\.kind) == [.autoBackup, .pickFile])

        // 没有文件：只剩选文件那一行。
        var empty = RestoreBackupController.Hooks()
        empty.findAutoBackup = { LedgerRestore.findAutoBackup(directory: dir.appendingPathComponent("nowhere")) }
        empty.needsFullQuit = { false }
        let none = RestoreBackupController(hooks: empty)
        await none.appeared()
        #expect(none.autoBackup == nil)
        #expect(none.rows("zh-Hans").map(\.kind) == [.pickFile])
    }

    // MARK: 2. 账本好好的

    @Test("好好的：选好一份好备份 ⇒ 先问「换掉」（现在 7 张、备份里几张几家店），字逐字；钮 算了 / 换掉；还没动任何东西")
    func pickingAGoodFileAsksBeforeReplacing() throws {
        let good = try goodBackup()
        let (c, rec) = make(data: good.data, degraded: false, phoneReceipts: 7)
        let (container, ctx) = try emptyContext()
        _ = container
        c.chose(.success([fakeFile]), context: ctx)
        #expect(c.sheet == .confirmReplace(phone: 7, receipts: good.counts.transactions, shops: good.counts.categories))
        #expect(rec.read == [fakeFile])
        #expect(rec.imported.isEmpty && rec.rebuilt.isEmpty)

        // 字：用的是新手引导那一张的现成句子。
        let zh = RestoreBackupController.Sheet.confirmReplace(phone: 3, receipts: 527, shops: 10).face(lang: "zh-Hans")
        #expect(zh.title == "用这份备份换掉手机上的账？")
        #expect(zh.note == "手机上现在有 3 张小票；导入后换成备份里的 527 张小票、10 家店。换了就回不去。")
        #expect(zh.buttons.map(\.title) == ["算了", "换掉"])
        #expect(zh.buttons.map(\.role) == [.dismiss, .confirm])
        #expect(zh.warn)                                                       // 215：回不去 ⇒ 橙边
        #expect(zh.buttons.map(\.style) == [.paper, .orange])                  // 算了纸白、换掉橙
        #expect(zh.buttons.map(\.icon) == [nil, nil])                          // 「换掉」不带图标（橙钮在这套稿图里配的是 ✕）
        let en = RestoreBackupController.Sheet.confirmReplace(phone: 1, receipts: 527, shops: 10).face(lang: "en")
        #expect(en.title == "Replace the books on this phone?")
        #expect(en.note == "This phone has 1 receipt now. Importing replaces them with the backup's 527 receipts and 10 shops. This can't be undone.")
        #expect(en.buttons.map(\.title) == ["Cancel", "Replace"])
    }

    @Test("好好的：点「换掉」⇒ 走 `importBackup`（收到的就是读出来的那份字节）、不碰 rebuild；摆出「导进来了」，点「好」/ 点暗幕收起时才把进来的行数交给页面")
    func confirmingRunsImportBackupAndHandsTheCountsToThePage() throws {
        let good = try goodBackup()
        let counts = ExportEngine.BackupCounts(transactions: 12, categories: 3)
        let (c, rec) = make(data: good.data, degraded: false, importResult: .success(counts))
        let (container, ctx) = try emptyContext()
        _ = container
        var received: [ExportEngine.BackupCounts] = []
        c.onImported = { received.append($0) }
        c.chose(.success([fakeFile]), context: ctx)
        c.confirm(context: ctx)
        #expect(rec.imported == [good.data])
        #expect(rec.rebuilt.isEmpty)
        #expect(c.sheet == .imported(counts))                   // 当场说一句「导进来了」，页面还没回上一页
        #expect(received.isEmpty)
        #expect(!c.isLocked)
        let imported = try face(c)
        #expect(imported.title == "导进来了")
        #expect(imported.note == "12 张小票、3 家店。")
        #expect(!imported.warn)                                 // 215b：普通
        #expect(imported.buttons.map(\.title) == ["好"])
        #expect(imported.buttons.map(\.style) == [.lime])
        c.close()                                               // 「好」/ 点暗幕
        #expect(c.sheet == nil)
        #expect(received == [counts])
    }

    @Test("好好的：「导进来了」点暗幕收起也算办完（回上一页）；只收一次，不重复交")
    func dismissingTheImportedSheetAlsoFinishes() throws {
        let good = try goodBackup()
        let counts = ExportEngine.BackupCounts(transactions: 4, categories: 2)
        let (c, _) = make(data: good.data, degraded: false, importResult: .success(counts))
        let (container, ctx) = try emptyContext()
        _ = container
        var received: [ExportEngine.BackupCounts] = []
        c.onImported = { received.append($0) }
        c.chose(.success([fakeFile]), context: ctx)
        c.confirm(context: ctx)
        c.close()
        c.close()
        #expect(received == [counts])
    }

    @Test("导进来了：成功那一句拆成两级（标题 + 纸条），拼回去逐字节等于原句（`successMessage`，引导里也用它）；数字带千分位、英文分单复数（所有者答题 183-A）；中英 × 1 / 2 / 1315")
    func theSuccessSentenceSplitsWithGroupingAndPlurals() {
        struct Case { var receipts: Int; var shops: Int; var zh: String; var zhNote: String; var en: String; var enNote: String }
        let cases = [
            Case(receipts: 1, shops: 1, zh: "导进来了：1 张小票、1 家店。", zhNote: "1 张小票、1 家店。",
                 en: "Imported 1 receipt and 1 shop.", enNote: "1 receipt and 1 shop."),
            Case(receipts: 2, shops: 3, zh: "导进来了：2 张小票、3 家店。", zhNote: "2 张小票、3 家店。",
                 en: "Imported 2 receipts and 3 shops.", enNote: "2 receipts and 3 shops."),
            Case(receipts: 1315, shops: 10, zh: "导进来了：1,315 张小票、10 家店。", zhNote: "1,315 张小票、10 家店。",
                 en: "Imported 1,315 receipts and 10 shops.", enNote: "1,315 receipts and 10 shops."),
        ]
        for item in cases {
            let counts = ExportEngine.BackupCounts(transactions: item.receipts, categories: item.shops)
            #expect(ImportEngine.successMessage(counts, lang: "zh-Hans") == item.zh)
            #expect(ImportEngine.successMessage(counts, lang: "en") == item.en)
            let zh = ImportEngine.successParts(counts, lang: "zh-Hans")
            #expect(zh.title == "导进来了")
            #expect(zh.note == item.zhNote)
            #expect(zh.title + "：" + zh.note == item.zh)                                   // 中文：标题 + 全角冒号 + 纸条
            let en = ImportEngine.successParts(counts, lang: "en")
            #expect(en.title == "Imported")
            #expect(en.note == item.enNote)
            #expect(en.title + " " + en.note == item.en)                                   // 英文：标题 + 一个空格 + 纸条（原句本来没有冒号）
        }
    }

    @Test("好好的：「算了」/ 点暗幕（close）⇒ 什么都不做；之后再按「换掉」也不会补做")
    func cancelWritesNothing() throws {
        let good = try goodBackup()
        let (c, rec) = make(data: good.data, degraded: false)
        let (container, ctx) = try emptyContext()
        _ = container
        c.chose(.success([fakeFile]), context: ctx)
        c.close()
        #expect(c.sheet == nil)
        c.confirm(context: ctx)                      // 弹层已收：没有等确认的东西
        #expect(rec.imported.isEmpty && rec.rebuilt.isEmpty)
    }

    @Test("好好的：导入没成（存不进去）⇒ 「没导进来」+ 那一档的话；存不进去不给「换一个文件」")
    func aFailedImportShowsTheFailureSheet() throws {
        let good = try goodBackup()
        let (c, _) = make(data: good.data, degraded: false, importResult: .failure(ImportEngine.Failure.saveFailed))
        let (container, ctx) = try emptyContext()
        _ = container
        var received = 0
        c.onImported = { _ in received += 1 }
        c.chose(.success([fakeFile]), context: ctx)
        c.confirm(context: ctx)
        #expect(c.sheet == .failed(.saveFailed))
        #expect(received == 0)
        let saveFailed = try face(c)
        #expect(saveFailed.title == "没导进来")
        #expect(saveFailed.warn)                                // 220：没办成 ⇒ 橙边
        #expect(saveFailed.note == "没能存进去，本机一张没动。先看看手机存储。")
        #expect(saveFailed.buttons.map(\.title) == ["好"])
    }

    @Test("好好的：默认钩子 = 真的 `ImportEngine.importBackup`：点「换掉」之后这本账换成了备份里的（清空再导入）")
    func theDefaultHookReallyReplacesTheBook() throws {
        let saved = ExportEngine.BackupSettings.current()      // 导入会把备份里的设置写回本机：跑完放回去
        defer { saved.apply() }
        StreetEvents.reset()
        defer { StreetEvents.reset() }

        let good = try goodBackup()
        // 手机上先有一张别的小票，导入之后应该只剩备份里的。
        let (container, ctx) = try E6Test.store()
        _ = container
        try E6Test.receipt(ctx, amount: 99.0, merchant: "Phone Only Café")
        #expect(E6Test.transactions(ctx).count == 1)

        var hooks = RestoreBackupController.Hooks()
        hooks.isDegraded = { false }
        hooks.read = { _ in good.data }
        hooks.needsFullQuit = { false }
        var afterReplaceCalls = 0
        hooks.afterReplace = { _ in afterReplaceCalls += 1 }      // 不真跑维护（真的默认钩子会排通知、写小组件快照）
        let c = RestoreBackupController(hooks: hooks)
        var received: ExportEngine.BackupCounts?
        c.onImported = { received = $0 }
        c.chose(.success([fakeFile]), context: ctx)
        #expect(c.sheet == .confirmReplace(phone: 1, receipts: good.counts.transactions, shops: good.counts.categories))
        c.confirm(context: ctx)
        #expect(c.sheet == .imported(good.counts))
        #expect(afterReplaceCalls == 1)                         // 换成功 ⇒ 当场叫一次「跑一遍维护」的钩子
        #expect(received == nil)                                // 弹层收起才回上一页
        c.close()
        #expect(c.sheet == nil)
        #expect(afterReplaceCalls == 1)                         // 收弹层不再叫
        #expect(received == good.counts)
        #expect(E6Test.transactions(ctx).count == good.counts.transactions)
        #expect(!E6Test.transactions(ctx).contains { $0.merchant == "Phone Only Café" })
    }

    @Test("好好的：换成功 ⇒ 叫一次 `afterReplace`（拿到页面的上下文）；之后收弹层、再点别的都不再叫")
    func afterReplaceRunsOnceWhenTheReplaceSucceeds() throws {
        let good = try goodBackup()
        let (c, rec) = make(data: good.data, degraded: false)
        let (container, ctx) = try emptyContext()
        _ = container
        c.chose(.success([fakeFile]), context: ctx)
        #expect(rec.afterReplace.isEmpty)                       // 只是选好文件、问了一句：还没换
        c.confirm(context: ctx)
        #expect(rec.imported.count == 1)
        #expect(rec.afterReplace.count == 1)
        #expect(rec.afterReplace.first === ctx)
        c.confirm(context: ctx)                                 // 弹层上已经是「导进来了」，再确认没有任何效果
        c.close()
        c.close()
        #expect(rec.afterReplace.count == 1)
    }

    @Test("好好的：`importBackup` 抛错（存不进去 / 没打开）⇒ 不叫 `afterReplace`")
    func afterReplaceIsNotCalledWhenImportFails() throws {
        let good = try goodBackup()
        for failure in [ImportEngine.Failure.saveFailed, .databaseUnavailable, .corrupted] {
            let (c, rec) = make(data: good.data, degraded: false, importResult: .failure(failure))
            let (container, ctx) = try emptyContext()
            _ = container
            c.chose(.success([fakeFile]), context: ctx)
            c.confirm(context: ctx)
            #expect(c.sheet == .failed(failure))
            #expect(rec.imported.count == 1)
            #expect(rec.afterReplace.isEmpty)
        }
    }

    @Test("好好的：点「算了」/ 点暗幕 / 选文件取消 / 坏文件 ⇒ 不叫 `afterReplace`")
    func afterReplaceIsNotCalledWhenNothingWasReplaced() throws {
        let good = try goodBackup()
        let (container, ctx) = try emptyContext()
        _ = container
        // 算了
        let (a, recA) = make(data: good.data, degraded: false)
        a.chose(.success([fakeFile]), context: ctx)
        a.close()
        a.confirm(context: ctx)
        #expect(recA.imported.isEmpty)
        #expect(recA.afterReplace.isEmpty)
        // 选文件取消
        let (b, recB) = make(data: good.data, degraded: false)
        b.chose(.failure(CocoaError(.userCancelled)), context: ctx)
        #expect(recB.afterReplace.isEmpty)
        // 坏文件（读不出）
        let (d, recD) = make(data: nil, degraded: false)
        d.chose(.success([fakeFile]), context: ctx)
        #expect(d.sheet == .failed(.unreadable))
        #expect(recD.afterReplace.isEmpty)
    }

    // MARK: 3. 账本没打开

    @Test("没打开：选好一份好备份 ⇒ 问「用这份备份重建」，字逐字（中英）；钮 算了 / 重建；不问手机上有几张；还没动任何东西")
    func pickingWhileDegradedAsksToRebuild() throws {
        let good = try goodBackup()
        let (c, rec) = make(data: good.data, degraded: true)
        let (container, ctx) = try emptyContext()
        _ = container
        c.chose(.success([fakeFile]), context: ctx)
        #expect(c.sheet == .confirmRebuild(receipts: good.counts.transactions, shops: good.counts.categories))
        #expect(rec.imported.isEmpty && rec.rebuilt.isEmpty)

        let zh = RestoreBackupController.Sheet.confirmRebuild(receipts: 20, shops: 4).face(lang: "zh-Hans")
        #expect(zh.title == "用这份备份重建账本？")
        #expect(zh.note == "账本这次没打开。会用备份里的 20 张小票、4 家店重建账本；原来那份挪到一边，不删。")
        #expect(zh.buttons.map(\.title) == ["算了", "重建"])
        #expect(zh.buttons.map(\.role) == [.dismiss, .confirm])
        #expect(!zh.warn)                                                       // 216：普通
        #expect(zh.buttons.map(\.style) == [.paper, .lime])                    // 算了纸白、重建荧光黄
        #expect(zh.buttons.map(\.icon) == [nil, "check"])                      // 「重建」照别的确认钮带 ✓
        let en = RestoreBackupController.Sheet.confirmRebuild(receipts: 20, shops: 1).face(lang: "en")
        #expect(en.title == "Rebuild the ledger from this backup?")
        #expect(en.note == "The ledger didn't open. This rebuilds it from the backup's 20 receipts and 1 shop. The old file is moved aside, not deleted.")
        #expect(en.buttons.map(\.title) == ["Cancel", "Rebuild"])
    }

    @Test("没打开：点「重建」+ 重建好了 ⇒ 走 `rebuild`（不碰 importBackup）、说「重建好了…」、这一趟锁住")
    func rebuiltSaysQuitAndLocks() throws {
        let good = try goodBackup()
        let (c, rec) = make(data: good.data, degraded: true, rebuildResult: .success(.rebuilt(good.counts)))
        let (container, ctx) = try emptyContext()
        _ = container
        var imported = 0
        c.onImported = { _ in imported += 1 }
        c.chose(.success([fakeFile]), context: ctx)
        c.confirm(context: ctx)
        #expect(rec.rebuilt == [good.data])
        #expect(rec.imported.isEmpty)
        #expect(imported == 0)                                  // 重建不走「回上一页 + 掌柜说导进来了」那条
        #expect(c.sheet == .rebuilt)
        #expect(c.isLocked)
        // 第 8 句从第一个句号拆成两级：前半句当标题、后半句是纸条；拼回去逐字等于原句（中文直接接、英文空一格）。
        #expect(try face(c).title == "重建好了。")
        #expect(try face(c).note == "请完全退出 App 再打开。")
        #expect(try face(c, "en").title == "Rebuilt.")
        #expect(try face(c, "en").note == "Quit the app completely, then open it again.")
        #expect(try face(c).buttons.map(\.title) == ["好"])
        #expect(try face(c).buttons.map(\.style) == [.lime])
        #expect(try !face(c).warn)                                              // 217：普通
        #expect(RestoreBackupCopy.rebuilt("zh-Hans") == "重建好了。请完全退出 App 再打开。")
        #expect(RestoreBackupCopy.rebuilt("en") == "Rebuilt. Quit the app completely, then open it again.")
        let zhParts = RestoreBackupCopy.rebuiltParts("zh-Hans")
        #expect(zhParts.title + zhParts.note == "重建好了。请完全退出 App 再打开。")
        let enParts = RestoreBackupCopy.rebuiltParts("en")
        #expect(enParts.title + " " + enParts.note == "Rebuilt. Quit the app completely, then open it again.")
        // 页上留着的那张纸条（217b）：整句 + 加粗的前半句。
        let zhNote = try #require(c.pageNote("zh-Hans"))
        #expect(zhNote.text == "重建好了。请完全退出 App 再打开。")
        #expect(zhNote.bold == "重建好了。")
        let enNote = try #require(c.pageNote("en"))
        #expect(enNote.text == "Rebuilt. Quit the app completely, then open it again.")
        #expect(enNote.bold == "Rebuilt.")
    }

    @Test("没打开：这回原来的账本打得开了 ⇒ 说「什么都没动，请完全退出再打开」；不锁")
    func storeOpensNowChangesNothing() throws {
        let good = try goodBackup()
        let (c, _) = make(data: good.data, degraded: true, rebuildResult: .success(.storeOpensNow))
        let (container, ctx) = try emptyContext()
        _ = container
        c.chose(.success([fakeFile]), context: ctx)
        c.confirm(context: ctx)
        #expect(c.sheet == .storeOpensNow)
        #expect(!c.isLocked)
        // 第 9 句从第一个句号拆成两级：前半句当标题、后半句是纸条；拼回去逐字等于原句。
        #expect(try face(c).title == "这回账本打得开了，什么都没动。")
        #expect(try face(c).note == "请完全退出 App 再打开。")
        #expect(try face(c, "en").title == "The ledger opened this time, so nothing was changed.")
        #expect(try face(c, "en").note == "Quit the app completely, then open it again.")
        #expect(try !face(c).warn)                                              // 218：普通
        #expect(try face(c).buttons.map(\.title) == ["好"])
        #expect(RestoreBackupCopy.storeOpensNow("zh-Hans") == "这回账本打得开了，什么都没动。请完全退出 App 再打开。")
        #expect(RestoreBackupCopy.storeOpensNow("en") == "The ledger opened this time, so nothing was changed. Quit the app completely, then open it again.")
    }

    @Test("没打开：没重建成 ⇒ 分两档：`ImportEngine.Failure` 照现成那句；挪回去没挪全（rollbackIncomplete）另一句，说清坏文件挪到了一边")
    func rebuildFailuresSpeakPerTier() throws {
        let good = try goodBackup()
        let (container, ctx) = try emptyContext()
        _ = container

        // 存不进去（挪回去了、本机一字节没变）⇒ 现成的「没导进来」+「没能存进去…本机一张没动」。
        let (a, _) = make(data: good.data, degraded: true, rebuildResult: .failure(ImportEngine.Failure.saveFailed))
        a.chose(.success([fakeFile]), context: ctx)
        a.confirm(context: ctx)
        #expect(a.sheet == .failed(.saveFailed))
        #expect(try face(a).note == "没能存进去，本机一张没动。先看看手机存储。")
        #expect(!a.isLocked)

        // 连挪回去也没挪全 ⇒ 另一句。
        let (b, _) = make(data: good.data, degraded: true,
                          rebuildResult: .failure(LedgerRestore.Failure.rollbackIncomplete(quarantine: nil, unrestored: ["street.store"])))
        b.chose(.success([fakeFile]), context: ctx)
        b.confirm(context: ctx)
        #expect(b.sheet == .rollbackIncomplete)
        #expect(!b.isLocked)
        // 第 10 句（连同加的「先别删 App。」）从第一个句号拆成两级：前半句当标题、后半句是纸条；拼回去逐字等于整句。
        #expect(try face(b).title == "没重建成。")
        #expect(try face(b).note == "原来的账本文件挪到了一边，没能全部放回原处。先别删 App。")
        #expect(try face(b, "en").title == "Rebuild failed.")
        #expect(try face(b, "en").note == "The old ledger files were moved aside and couldn't all be put back. Don't delete the app.")
        #expect(try face(b).warn)                                               // 219：没办成 ⇒ 橙边
        #expect(RestoreBackupCopy.rollbackIncomplete("zh-Hans") == "没重建成。原来的账本文件挪到了一边，没能全部放回原处。先别删 App。")
        #expect(RestoreBackupCopy.rollbackIncomplete("en") == "Rebuild failed. The old ledger files were moved aside and couldn't all be put back. Don't delete the app.")
        #expect(try face(b).buttons.map(\.title) == ["好"])
    }

    @Test("没打开：重建成功之后锁住 ⇒ 两行都灰、再选文件 / 用自动备份无效、不再找自动备份")
    func afterARebuildNothingElseRuns() async throws {
        let good = try goodBackup()
        let (c, rec) = make(data: good.data, degraded: true, auto: autoBackup(), rebuildResult: .success(.rebuilt(good.counts)))
        let (container, ctx) = try emptyContext()
        _ = container
        await c.appeared()
        let rowsEnabled = c.rows("zh-Hans").allSatisfy(\.isEnabled)   // 先取局部变量：键路径直接写进 #expect 里，宏展开会把它当成会抛的参数（Xcode 27.2 编译错）
        #expect(rowsEnabled)
        c.chose(.success([fakeFile]), context: ctx)
        c.confirm(context: ctx)
        c.close()
        #expect(c.isLocked)
        #expect(c.rows("zh-Hans").map(\.isEnabled) == [false, false])

        let reads = rec.read.count
        c.chose(.success([fakeFile]), context: ctx)
        c.useAutoBackup(context: ctx)
        #expect(rec.read.count == reads)
        #expect(c.sheet == nil)
        #expect(rec.rebuilt.count == 1)
    }

    @Test("没打开：这一趟已经重建成功过（进程内标记）⇒ 重新进这一页直接是 217b：纸条留在页上、不再弹弹层，两行（含自动备份那一行）灰着")
    func reenteringAfterARebuildShowsTheLockedPage() async throws {
        let (c, rec) = make(degraded: true, auto: autoBackup(), fullQuit: true)
        let (container, ctx) = try emptyContext()
        _ = container
        #expect(c.isLocked)
        #expect(c.sheet == nil)                                  // 不再弹
        #expect(c.pageNote("zh-Hans")?.text == "重建好了。请完全退出 App 再打开。")
        await c.appeared()
        #expect(c.sheet == nil)
        #expect(c.autoBackup != nil)                             // 只读地找；两行都在，和 217b 一个样子
        #expect(c.rows("zh-Hans").map(\.kind) == [.autoBackup, .pickFile])
        #expect(c.rows("zh-Hans").map(\.isEnabled) == [false, false])
        c.useAutoBackup(context: ctx)                            // 灰着的行点了没反应
        #expect(rec.read.isEmpty)
        #expect(c.sheet == nil)
    }

    @Test("没打开 / 好好的：没重建过 ⇒ 页上没有那张纸条")
    func noPageNoteBeforeARebuild() {
        let (c, _) = make(degraded: true)
        #expect(c.pageNote("zh-Hans") == nil)
        #expect(c.pageNote("en") == nil)
    }

    @Test("没打开：确认重建（重建好了 / 这回打得开了 / 没重建成 / 挪回去没挪全）⇒ 都不叫 `afterReplace`（降级里维护本来就跳过）")
    func afterReplaceIsNeverCalledOnTheRebuildPath() throws {
        let good = try goodBackup()
        let outcomes: [Result<LedgerRestore.Outcome, Error>] = [
            .success(.rebuilt(ExportEngine.BackupCounts(transactions: 3))),
            .success(.storeOpensNow),
            .failure(ImportEngine.Failure.saveFailed),
            .failure(LedgerRestore.Failure.rollbackIncomplete(quarantine: nil, unrestored: ["street.store"])),
        ]
        for outcome in outcomes {
            let (c, rec) = make(data: good.data, degraded: true, rebuildResult: outcome)
            let (container, ctx) = try emptyContext()
            _ = container
            c.chose(.success([fakeFile]), context: ctx)
            c.confirm(context: ctx)
            #expect(rec.rebuilt.count == 1)
            #expect(rec.imported.isEmpty)
            #expect(rec.afterReplace.isEmpty)
        }
    }

    // MARK: 4. 自动备份那一行

    @Test("自动备份那一行：点了读的是它那个文件；账本好好的 ⇒ 问换掉，没打开 ⇒ 问重建")
    func theAutoBackupRowReadsItsOwnFile() async throws {
        let good = try goodBackup()
        let auto = autoBackup()
        let (container, ctx) = try emptyContext()
        _ = container

        let (healthy, hr) = make(data: good.data, degraded: false, phoneReceipts: 2, auto: auto)
        await healthy.appeared()
        healthy.useAutoBackup(context: ctx)
        #expect(hr.read == [auto.url])
        #expect(healthy.sheet == .confirmReplace(phone: 2, receipts: good.counts.transactions, shops: good.counts.categories))

        let (broken, br) = make(data: good.data, degraded: true, auto: auto)
        await broken.appeared()
        broken.useAutoBackup(context: ctx)
        #expect(br.read == [auto.url])
        #expect(broken.sheet == .confirmRebuild(receipts: good.counts.transactions, shops: good.counts.categories))
    }

    @Test("自动备份那一行：没有自动备份时点不出东西（什么都不读）")
    func noAutoBackupMeansNothingToUse() throws {
        let (c, rec) = make(degraded: false)
        let (container, ctx) = try emptyContext()
        _ = container
        c.useAutoBackup(context: ctx)
        #expect(rec.read.isEmpty)
        #expect(c.sheet == nil)
    }

    // MARK: 5. 坏文件分档

    private func pick(_ data: Data?, degraded: Bool = false) throws -> RestoreBackupController {
        let (c, rec) = make(data: data, degraded: degraded)
        let (container, ctx) = try emptyContext()
        _ = container
        c.chose(.success([fakeFile]), context: ctx)
        #expect(rec.imported.isEmpty && rec.rebuilt.isEmpty)       // 坏文件到不了任何写的一步
        c.confirm(context: ctx)
        #expect(rec.imported.isEmpty && rec.rebuilt.isEmpty)
        return c
    }

    @Test("坏文件：CSV ⇒ 「CSV 是导出看的表格…」，给「换一个文件」")
    func csvIsRefusedWithARetry() throws {
        let c = try pick(Data("date,amount,merchant\n2026-11-01,3.2,Pret\n".utf8))
        #expect(c.sheet == .failed(.csvNotSupported))
        let zh = try face(c)
        #expect(zh.title == "没导进来")
        #expect(zh.note == "CSV 是导出看的表格，导入要选 JSON 备份。")
        #expect(zh.buttons.map(\.title) == ["换一个文件", "好"])
        #expect(zh.buttons.map(\.role) == [.retryPick, .dismiss])
        #expect(zh.buttons.map(\.style) == [.paper, .lime])                    // 换一个文件纸白、好荧光黄
        #expect(zh.warn)                                                       // 220：没办成 ⇒ 橙边
        let en = try face(c, "en")
        #expect(en.title == "Not imported")
        #expect(en.note == "CSV is for reading. To import, pick a JSON backup.")
        #expect(en.buttons.map(\.title) == ["Pick another file", "OK"])
    }

    @Test("坏文件：乱字节 / 1.0 的旧格式 ⇒ 「这不是 Smart Tally 的备份」，给「换一个文件」")
    func notABackupIsRefusedWithARetry() throws {
        let garbage = try pick(Data("this is not a backup at all".utf8))
        #expect(garbage.sheet == .failed(.notV7Backup))
        #expect(try face(garbage).note == "这不是 Smart Tally 的备份。")
        #expect(try face(garbage).buttons.map(\.title) == ["换一个文件", "好"])

        let legacy = try pick(try legacySnapshotBytes())
        #expect(legacy.sheet == .failed(.notV7Backup))
        #expect(try face(legacy, "en").note == "That isn't a Smart Tally backup.")
    }

    @Test("坏文件：版本太新 ⇒ 「先把 App 更新一下」，换文件救不了所以不给「换一个文件」")
    func newerVersionIsRefusedWithoutARetry() throws {
        let c = try pick(try newerVersionBytes(from: try goodBackup().data))
        #expect(c.sheet == .failed(.newerVersion))
        let newer = try face(c)
        #expect(newer.note == "这份备份来自更新的版本，先把 App 更新一下。")
        #expect(newer.buttons.map(\.title) == ["好"])
    }

    @Test("坏文件：读不出来 ⇒ 「读不出这个文件，换一个试试」，给「换一个文件」；降级时也一样（不会摆「重建」）")
    func unreadableIsRefusedWithARetry() throws {
        for degraded in [false, true] {
            let c = try pick(nil, degraded: degraded)             // `read` 抛 `.unreadable`
            #expect(c.sheet == .failed(.unreadable))
            #expect(try face(c).note == "读不出这个文件，换一个试试。")
            #expect(try face(c).buttons.map(\.title) == ["换一个文件", "好"])
        }
    }

    @Test("坏文件：真的读文件那一步（`ImportEngine.read`）读一个不存在的路径 ⇒ 读不出")
    func theRealReadFailsOnAMissingFile() throws {
        var hooks = RestoreBackupController.Hooks()
        hooks.needsFullQuit = { false }
        hooks.isDegraded = { false }
        let c = RestoreBackupController(hooks: hooks)
        let (container, ctx) = try emptyContext()
        _ = container
        c.chose(.success([URL(fileURLWithPath: "/tmp/restore-backup-no-such-file-\(UUID().uuidString).json")]), context: ctx)
        #expect(c.sheet == .failed(.unreadable))
    }

    @Test("选择器：用户点取消 / 没选任何文件 ⇒ 什么都没发生；选择器自己出错 ⇒ 读不出")
    func pickerOutcomes() throws {
        let (c, rec) = make(degraded: false)
        let (container, ctx) = try emptyContext()
        _ = container
        c.chose(.failure(CocoaError(.userCancelled)), context: ctx)
        #expect(c.sheet == nil)
        c.chose(.success([]), context: ctx)
        #expect(c.sheet == nil)
        #expect(rec.read.isEmpty)
        c.chose(.failure(CocoaError(.fileReadNoPermission)), context: ctx)
        #expect(c.sheet == .failed(.unreadable))
    }

    // MARK: 5b. 返回钮

    @Test("返回钮：下面压着设置 ⇒「设置」；从去处条进来（栈里只有这一页）⇒ 所在频道的名字；栈里没有这一页 ⇒ 老的「设置」（中英）")
    func theBackLabelFollowsWhatIsBelow() {
        for (lang, settings) in [("zh-Hans", "设置"), ("en", "Settings")] {
            #expect(RestoreBackupCopy.backLabel(path: [.settings, .restoreBackup], channel: .ledger, lang: lang) == settings)
            #expect(RestoreBackupCopy.backLabel(path: [], channel: .keeper, lang: lang) == settings)
            #expect(RestoreBackupCopy.back(lang) == settings)
        }
        #expect(RestoreBackupCopy.backLabel(path: [.restoreBackup], channel: .keeper, lang: "zh-Hans") == "掌柜")
        #expect(RestoreBackupCopy.backLabel(path: [.restoreBackup], channel: .keeper, lang: "en") == "Keeper")
        #expect(RestoreBackupCopy.backLabel(path: [.restoreBackup], channel: .street, lang: "zh-Hans") == "街区")
        #expect(RestoreBackupCopy.backLabel(path: [.restoreBackup], channel: .board, lang: "en") == "Board")
        #expect(RestoreBackupCopy.backLabel(path: [.history, .restoreBackup], channel: .ledger, lang: "zh-Hans") == "账本")
    }

    // MARK: 6. 账本没打开时的去处条

    private func strips(in turn: KeeperChatTurn) -> [KeeperGoStripModel] {
        turn.blocks.compactMap { (block: KeeperChatBlock) -> KeeperGoStripModel? in
            if case .gostrip(let strip) = block { return strip }
            return nil
        }
    }

    @Test("去处条：字逐字（中英；小字是第 12 句的短版）、左边图标是 import、点了去 设置 › 从备份恢复（压在掌柜频道上）")
    func theStripReadsRightAndPointsAtTheRestorePage() {
        let zh = RestoreBackupStrip.model(lang: "zh-Hans")
        #expect(zh.title == "设置 › 从备份恢复")
        #expect(zh.sub == "用备份把账本建回来")
        #expect(zh.icon == "import")
        #expect(zh.target == .route(.restoreBackup, channel: .keeper))
        let en = RestoreBackupStrip.model(lang: "en")
        #expect(en.title == "Settings › Restore from backup")
        #expect(en.sub == "Rebuild the ledger from a backup")
        #expect(en.icon == "import")
        #expect(RestoreBackupStrip.target == .route(.restoreBackup, channel: .keeper))
        #expect(STRoute.restoreBackup.debugName == "RB · restoreBackup")
    }

    @Test("去处条：会话流里说一句不再每一轮挂一条（降级时也没有）；钉着的那条用的去处照旧经展示出口到恢复页")
    func aSpokenSentenceNoLongerGetsAStripButTheTargetStillWorks() async throws {
        let w = try F5World(consent: .declined, deviceReady: true, steps: [])

        let calm = await w.say("星巴克 32")
        #expect(strips(in: calm).isEmpty)

        let hurt = await LedgerStoreHealth.$forcedDegraded.withValue(true) { await w.say("星巴克 32") }
        #expect(strips(in: hurt).isEmpty)

        // 钉在掌柜条上面的条点了走的就是 `RestoreBackupStrip.target`：去掌柜频道、压上恢复页（会话编排接的是展示出口 `follow`）。
        w.actions.perform(RestoreBackupStrip.target)
        #expect(w.router.channel == .keeper)
        #expect(w.router.path.last == .restoreBackup)
    }
}
