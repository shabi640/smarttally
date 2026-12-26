//
//  RestoreMockupScreensTests.swift
//  financeTests · v7 设置 › 从备份恢复 · 稿图屏（213–220、222、223；`MockupScreensRestore.swift`）
//
//  钉的是：
//  · 十二屏都登记进了稿图屏注册表（`-v7Screen <id>` 开得到），id 不重复；221（对照板）不在里面。
//  · 213–220 的 prepare 把「设置 › 从备份恢复」摆成稿图那样（返回钮是「‹ 设置」）：假的自动备份（214 没有）、一进来就摆着的弹层、锁住（217 / 217b）。
//  · 没设摆位（`RestoreMockupState.pending == nil`）时，控制器和原来逐项一样：不摆弹层、不锁、自动备份照钩子找。
//  · 设了摆位：第一次 `appeared()` 之后摆位清掉（下一个控制器不再读到）；摆位里的自动备份压过钩子（不去读模拟器里真的 Documents）。
//  · 222 / 223 的 prepare 只切频道、摆那一小段对话（掌柜那句 = `AssistantPreviewCopy.databaseUnavailable`），降级靠启动参数 `-v7ForceDegraded 1`，不在 prepare 里做。
//  跑法：`bash scripts/v7/test.sh financeTests/RestoreMockupScreensTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct RestoreMockupScreensTests {

    /// 内存库要一直拿着（`ModelContext` 不持有容器）。
    private static var stores: [ModelContainer] = []

    private func prepared(_ id: String) throws -> AppRouter {
        let (container, context) = try E6Test.store()
        Self.stores.append(container)
        let router = AppRouter()
        RestoreMockupState.reset()
        #expect(MockupScreenRegistry.run(id: id, router: router, context: context, screens: MockupScreenRegistry.all(), allowed: true))
        return router
    }

    @Test("十二屏都登记了、id 不重复；221 对照板不在里面")
    func theTwelveScreensAreRegistered() {
        let all = MockupScreenRegistry.all().map(\.id)
        let want = ["213-restore", "214-restore-pick-only", "215-restore-replace", "215b-restore-replaced", "216-restore-rebuild",
                    "217-restore-rebuilt", "217b-restore-locked", "218-restore-opens-now", "219-restore-not-rebuilt",
                    "220-restore-failed", "222-ledger-down-keeper", "223-ledger-down-street"]
        #expect(MockupScreensRestore.ids == want)
        #expect(MockupScreensRestore.screens.map(\.id) == want)
        for id in want { #expect(all.contains(id)) }
        #expect(Set(all).count == all.count, "稿图屏的 id 有重复")
        #expect(!all.contains("221-restore-failed-states"))
    }

    @Test("213 / 214：从设置进来，返回钮是「‹ 设置」；213 有假的自动备份，214 没有")
    func theTwoPagesComeFromSettings() throws {
        defer { RestoreMockupState.reset() }
        for (id, hasAuto) in [("213-restore", true), ("214-restore-pick-only", false)] {
            let router = try prepared(id)
            #expect(router.channel == .keeper)
            #expect(router.path == [.settings, .restoreBackup])
            #expect(RestoreBackupCopy.backLabel(path: router.path, channel: router.channel, lang: "zh-Hans") == "设置")
            let setup = try #require(RestoreMockupState.pending)
            #expect((setup.autoBackup != nil) == hasAuto)
            #expect(setup.sheet == nil)
            #expect(!setup.locked)
        }
    }

    @Test("215–220 摆的弹层、217 / 217b 的锁")
    func theSheetsAndTheLock() throws {
        defer { RestoreMockupState.reset() }
        let counts = ExportEngine.BackupCounts(transactions: 1_315, categories: 10)
        let cases: [(String, RestoreBackupController.Sheet?, Bool)] = [
            ("215-restore-replace", .confirmReplace(phone: 1_318, receipts: 1_315, shops: 10), false),
            ("215b-restore-replaced", .imported(counts), false),
            ("216-restore-rebuild", .confirmRebuild(receipts: 1_315, shops: 10), false),
            ("217-restore-rebuilt", .rebuilt, true),
            ("217b-restore-locked", nil, true),
            ("218-restore-opens-now", .storeOpensNow, false),
            ("219-restore-not-rebuilt", .rollbackIncomplete, false),
            ("220-restore-failed", .failed(.csvNotSupported), false),
        ]
        for (id, sheet, locked) in cases {
            let router = try prepared(id)
            #expect(router.path == [.settings, .restoreBackup], "\(id) 的来路")
            let setup = try #require(RestoreMockupState.pending, "\(id) 没摆位")
            #expect(setup.sheet == sheet, "\(id) 的弹层")
            #expect(setup.locked == locked, "\(id) 的锁")
            #expect(setup.autoBackup != nil, "\(id) 页上两行")
        }
    }

    @Test("假的自动备份：稿图那一份（2026-11-23 · 1,315 张小票、10 家店）")
    func theFakeAutoBackupIsTheMockupsNumbers() {
        let fake = RestoreMockupSample.fakeAutoBackup()
        #expect(fake.counts.transactions == 1_315)
        #expect(fake.counts.categories == 10)
        #expect(RestoreBackupCopy.autoSmall(fake, "zh-Hans") == "\(fake.exportedDayKey) · 1,315 张小票、10 家店")
        #expect(RestoreBackupCopy.autoSmall(fake, "en") == "\(fake.exportedDayKey) · 1,315 receipts, 10 shops")
        #expect(fake.fileName == LedgerAutoBackup.fileName)
    }

    @Test("没设摆位：控制器和原来一样（不摆弹层、不锁、自动备份照钩子找）")
    func withoutTheStateNothingChanges() async {
        RestoreMockupState.reset()
        var hooks = RestoreBackupController.Hooks()
        hooks.needsFullQuit = { false }
        let hookBackup = LedgerRestore.AutoBackup(url: URL(fileURLWithPath: "/tmp/hook.json"), exportedAt: Date(timeIntervalSince1970: 1_795_521_600),
                                                  counts: ExportEngine.BackupCounts(transactions: 3, categories: 1))
        hooks.findAutoBackup = { hookBackup }
        let c = RestoreBackupController(hooks: hooks)
        #expect(c.sheet == nil)
        #expect(!c.isLocked)
        await c.appeared()
        #expect(c.autoBackup == hookBackup)
        #expect(c.rows("zh-Hans").map(\.isEnabled) == [true, true])
    }

    @Test("设了摆位：弹层 / 锁 / 假备份都来自摆位（压过钩子）；第一次 appeared 之后摆位清掉")
    func theStateIsReadOnInitAndClearedWhenShown() async {
        defer { RestoreMockupState.reset() }
        var hooks = RestoreBackupController.Hooks()
        hooks.needsFullQuit = { false }
        hooks.findAutoBackup = { nil }   // 钩子说没有；摆位说有 ⇒ 听摆位的
        RestoreMockupState.pending = .init(autoBackup: RestoreMockupSample.fakeAutoBackup(), sheet: .rebuilt, locked: true)
        let c = RestoreBackupController(hooks: hooks)
        #expect(c.sheet == .rebuilt)
        #expect(c.isLocked)
        #expect(RestoreMockupState.pending != nil, "页面上屏之前建出来又扔掉的控制器也要读得到")
        await c.appeared()
        #expect(c.autoBackup == RestoreMockupSample.fakeAutoBackup())
        #expect(c.rows("zh-Hans").map(\.isEnabled) == [false, false])
        #expect(c.pageNote("zh-Hans")?.text == "重建好了。请完全退出 App 再打开。")
        #expect(RestoreMockupState.pending == nil)
        // 下一个控制器不再读到
        let next = RestoreBackupController(hooks: hooks)
        #expect(next.sheet == nil)
        #expect(!next.isLocked)
    }

    @Test("214：摆位里「没有自动备份」压过钩子（不去读真的 Documents）")
    func noAutoBackupInTheStateBeatsTheHook() async {
        defer { RestoreMockupState.reset() }
        var hooks = RestoreBackupController.Hooks()
        hooks.needsFullQuit = { false }
        hooks.findAutoBackup = { RestoreMockupSample.fakeAutoBackup() }   // 钩子说有
        RestoreMockupState.pending = .init(autoBackup: nil, sheet: nil, locked: false)
        let c = RestoreBackupController(hooks: hooks)
        await c.appeared()
        #expect(c.autoBackup == nil)
        #expect(c.rows("zh-Hans").map(\.kind) == [.pickFile])
    }

    @Test("222 / 223：只切频道、摆对话；222 掌柜那句是现成的「账本现在打不开，什么都没写。」")
    func theLedgerDownScreensOnlySwitchChannels() throws {
        let chat = KeeperChat.shared
        chat.reset()
        defer { chat.reset() }

        let keeper = try prepared("222-ledger-down-keeper")
        #expect(keeper.channel == .keeper)
        #expect(keeper.path.isEmpty)
        #expect(RestoreMockupState.pending == nil, "222 不摆恢复页的位")
        let turn = try #require(chat.turns.last)
        #expect(chat.turns.count == 1)
        #expect(!turn.said.isEmpty)
        #expect(turn.say?.text == AssistantPreviewCopy.databaseUnavailable(MockupFixture.defaultLang))
        #expect(AssistantPreviewCopy.databaseUnavailable("zh-Hans") == "账本现在打不开，什么都没写。")

        chat.reset()
        let street = try prepared("223-ledger-down-street")
        #expect(street.channel == .street)
        #expect(street.path.isEmpty)
        #expect(chat.turns.isEmpty, "223 街区页不摆对话")
        #expect(RestoreMockupState.pending == nil)
    }
}
