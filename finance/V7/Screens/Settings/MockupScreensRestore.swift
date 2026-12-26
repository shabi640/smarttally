//
//  MockupScreensRestore.swift
//  finance · v7 设置 › 从备份恢复（1.1 设计第 21 件，稿图 213–223）—— `-v7Screen <id>` / `paylog://mock/<id>` 的十二屏
//
//  只在夹具 / 调试构建里跑（`MockupScreenRegistry.isAllowedHere`）；正式行为一个像素都不变：恢复页的控制器只在 `RestoreMockupState.pending` 有值时才摆稿图的样子，
//  而那一格只有下面这些 prepare 会写。⛔ 不新写任何给用户看的字：恢复页上的字都是 `RestoreBackupModel.swift` 里原来的；222 掌柜页上那一小段对话是
//  `AssistantPreviewCopy.databaseUnavailable`（「账本现在打不开，什么都没写。」）+ 稿图里掌柜的那句「星巴克 32」（同 73 屏等用的夹具话）。
//
//  prepare 时壳已经装好引擎、库里是稿图数据集，router 停在街区根页：
//  · 213 恢复页 · 有能用的自动备份（两行：「用自动备份」小字 2026-11-23 · 1,315 张小票、10 家店 +「选一个备份文件」）
//  · 214 同上，手机里没有能用的自动备份（只剩「选一个备份文件」）
//  · 215 换掉确认（橙边）· 215b 导进来了 · 216 重建确认 · 217 重建好了（后面那一页已是 217b 的样子）· 217b 重建好了之后这一趟的恢复页（两行灰着）
//  · 218 这回账本打得开了 · 219 没重建成（橙边）· 220 没导进来（CSV，橙边 +「换一个文件」「好」）
//    这几屏都从设置进来（返回钮写「‹ 设置」，稿图画的就是这条路）；页面和账本好好的时候一样，弹层 / 锁住由 `RestoreMockupState` 直接摆好，不真去换账、不真去重建。
//  · 222 掌柜页 / 223 街区页：账本没打开时钉在掌柜条上面的去处条。⚠️ 这两屏要**真的降级**才是稿图的样子：启动参数 `-v7ForceDegraded 1`
//    （`SharedModelContainer` 文件头，只在调试构建里有；压过夹具，库是空的内存库并记成降级）。prepare 只负责切到那一页、摆那一小段对话；
//    不带那个参数拍出来是一页好好的掌柜 / 街区（没有去处条），所以整趟实拍（`shoot-all.sh` 不带它）会拍错 —— `not-built.tsv` 里这两行留着，页面地图用配方 `pm-…` 拍。
//  · 221 是设计画的对照板（七种原因摆在一块），不是 App 的页，不注册。
//

import Foundation
import SwiftData

// MARK: - 摆位

/// 恢复页稿图摆位：下一个建出来的 `RestoreBackupController` 读这一格（`init` 里读、`appeared()` 里清）。**没设 = 行为和没有这个类型时逐字节一样。**
/// 只有 `MockupScreensRestore` 的 prepare 和单测会写。
@MainActor
enum RestoreMockupState {

    struct Setup {
        /// 「用自动备份」那一行：nil = 手机里没有能用的自动备份（214）。**设了这一格之后控制器不再去读真的 Documents。**
        var autoBackup: LedgerRestore.AutoBackup?
        /// 一进来就摆着的弹层。
        var sheet: RestoreBackupController.Sheet?
        /// 重建成功之后的那一趟：两行灰着、页上留着纸条（217 / 217b）。
        var locked = false
    }

    static var pending: Setup?

    static func reset() { pending = nil }
}

/// 稿图的样例数（不受主线程限制：单测里的 `@Sendable` 钩子也要用）。213 的小字、215 / 216 的弹层、215b 的「导进来了」都是这一组：
/// 手机上 1,318 张（今天 3 张），自动备份是昨天的 1,315 张、10 家店。
enum RestoreMockupSample {
    static let phoneReceipts = 1_318
    static let backupReceipts = 1_315
    static let backupShops = 10

    /// 假的那份自动备份（稿图 2026-11-23）。文件根本不存在：这几屏上没人去点它。
    static func fakeAutoBackup() -> LedgerRestore.AutoBackup {
        LedgerRestore.AutoBackup(url: URL(fileURLWithPath: "/tmp/\(LedgerAutoBackup.fileName)"),
                                 exportedAt: MockupFixture.date(2026, 11, 23, 12, 0),
                                 counts: backupCounts)
    }

    static var backupCounts: ExportEngine.BackupCounts {
        ExportEngine.BackupCounts(transactions: backupReceipts, categories: backupShops)
    }
}

// MARK: - 屏

enum MockupScreensRestore {

    static let ids = ["213-restore", "214-restore-pick-only", "215-restore-replace", "215b-restore-replaced", "216-restore-rebuild",
                      "217-restore-rebuilt", "217b-restore-locked", "218-restore-opens-now", "219-restore-not-rebuilt",
                      "220-restore-failed", "222-ledger-down-keeper", "223-ledger-down-street"]

    static let screens: [MockupScreen] = [
        MockupScreen(id: "213-restore") { router, _ in
            open(router, auto: true)
        },
        MockupScreen(id: "214-restore-pick-only") { router, _ in
            open(router, auto: false)
        },
        MockupScreen(id: "215-restore-replace") { router, _ in
            open(router, sheet: .confirmReplace(phone: RestoreMockupSample.phoneReceipts,
                                                receipts: RestoreMockupSample.backupReceipts, shops: RestoreMockupSample.backupShops))
        },
        MockupScreen(id: "215b-restore-replaced") { router, _ in
            open(router, sheet: .imported(RestoreMockupSample.backupCounts))
        },
        MockupScreen(id: "216-restore-rebuild") { router, _ in
            open(router, sheet: .confirmRebuild(receipts: RestoreMockupSample.backupReceipts, shops: RestoreMockupSample.backupShops))
        },
        MockupScreen(id: "217-restore-rebuilt") { router, _ in
            open(router, sheet: .rebuilt, locked: true)
        },
        MockupScreen(id: "217b-restore-locked") { router, _ in
            open(router, locked: true)
        },
        MockupScreen(id: "218-restore-opens-now") { router, _ in
            open(router, sheet: .storeOpensNow)
        },
        MockupScreen(id: "219-restore-not-rebuilt") { router, _ in
            open(router, sheet: .rollbackIncomplete)
        },
        MockupScreen(id: "220-restore-failed") { router, _ in
            open(router, sheet: .failed(.csvNotSupported))
        },
        // 222：掌柜页（要带 `-v7ForceDegraded 1`）。稿图：一句「星巴克 32」+ 掌柜那句「账本现在打不开，什么都没写。」。
        MockupScreen(id: "222-ledger-down-keeper") { router, _ in
            let lang = MockupFixture.defaultLang
            router.go(.keeper)
            router.popToRoot()
            let turn = KeeperChat.shared.begin(said: L("星巴克 32", "Starbucks 32", lang),
                                               at: MockupFixture.date(2026, 11, 24, 14, 3), scrollsIntoView: false)
            turn.say = KeeperSay(AssistantPreviewCopy.databaseUnavailable(lang))
        },
        // 223：街区页（告示、账本的根页一样；要带 `-v7ForceDegraded 1`，这时 App 看着是一本空账）。
        MockupScreen(id: "223-ledger-down-street") { router, _ in
            router.go(.street)
            router.popToRoot()
        },
    ]

    /// 设置 › 从备份恢复（返回钮「‹ 设置」）：先摆好恢复页的稿图状态，再 push（页面一建出来控制器就读到）。
    @MainActor
    private static func open(_ router: AppRouter, auto: Bool = true, sheet: RestoreBackupController.Sheet? = nil, locked: Bool = false) {
        RestoreMockupState.pending = .init(autoBackup: auto ? RestoreMockupSample.fakeAutoBackup() : nil, sheet: sheet, locked: locked)
        router.go(.keeper)
        router.popToRoot()
        router.push(.settings)
        router.push(.restoreBackup)
    }
}
