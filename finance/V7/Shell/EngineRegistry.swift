//
//  EngineRegistry.swift
//  finance · v7 导航壳（P1-N 建骨架，契约 §1.5）
//
//  ⚠️ **这份由总控维护**：每个引擎合流后，把它的 `install()` 加进 `installAll()`（引擎在 install 里 `StreetEvents.on { … }`
//     登记事件处理器；引擎之间不互相调用，只靠事件）。屏幕组⛔ 不改这份。
//
//  调度：壳在首帧之后调一次（financeApp 的 `.task` 里，等 300ms 之后；用户决策 17「打开的瞬间别卡」），
//  再紧接着 `StreetMaintenance.runIfNeeded`。`-v7Screen` 实拍时提前到跑 prepare 之前装（prepare 可能要靠事件发章）。
//  防重：T 对账后每个真登记处理器的引擎在自己的 `install()` 里包 `StreetEvents.installOnce("<名>.on")`（T-NOTES ⑤-1：原来这里外层
//  还套一圈同名的 `installOnce("<名>")`，StickerEngine 就因为里外同名在合流头上一次都没登记上过）。K2 起这里直接调各引擎的 `install()`，
//  不再套外层那圈（多余：重复调由各引擎里层那道 installOnce 挡住；空函数调几次都一样）。
//

import Foundation

@MainActor
enum EngineRegistry {

    /// 这一进程里调过没有（排查用；真正的防重在各引擎 `install()` 里那道 installOnce）。
    /// 现在调 18 个引擎的 `install()`：E1 ×4、E2 ×3、E3 ×4、E7 ×3、E4 ×2、E5 ×1、E6 ×1；其中真登记处理器的 8 个
    /// （Stamp、Statement、Keeper、Notification、StreetWidgetSnapshotWriter、Bulletin、Items、Sticker —— `EngineRegistryTests.liveHandlers`），
    /// 其余 10 个是空函数（DayClose、Period、Shops、Power、Street、Bills、Income、Vault、IOU、Rules），照调、清单完整。
    private(set) static var isInstalled = false

    static func installAll() {
        isInstalled = true

        // E1 · 章 / 封 / 结（E1-NOTES ⑤-3）：StampEngine 听 receiptWritten / receiptPatched / receiptDeleted 发收章；
        // StatementEngine 听 dayClosed（收了已结束那一期的最后一天时当场打月结单）。DayCloseEngine / PeriodEngine 是空函数。
        StampEngine.install()
        StatementEngine.install()
        DayCloseEngine.install()
        PeriodEngine.install()

        // E2 · 店、电力、街：三个都是空函数（ShopsEngine 的 reconcile / renamePair 按 E5 补充删了，改名撤销走 UndoOp.renameStatementLines）。
        ShopsEngine.install()
        PowerEngine.install()
        StreetEngine.install()

        // E3 · 账单、进账、金库、欠条：四个都是空函数。
        BillsEngine.install()
        IncomeEngine.install()
        VaultEngine.install()
        IOUEngine.install()

        // E7 · 掌柜（记住最近写下的小票：「刚才那笔改成 30」）、通知（改了账就重排 22:00 那条）、小组件快照（听一切、去抖 1 秒重写）。
        KeeperEngine.install()
        NotificationEngine.install()
        StreetWidgetSnapshotWriter.install()

        // E4 · 告示（听记账 / 收摊 / 回执 / 月结单事件重算本周三张的进度）、街上的东西（听章 / 记账 / 收摊算里程碑）。
        BulletinEngine.install()
        ItemsEngine.install()

        // E5 · 掌柜的规则（空函数）。HistoryEngine / SearchEngine 没有 install。
        RulesEngine.install()

        // E6 · 贴纸 / 保修柜（只写 warrantyUntil 的小票补建保修件；保修件变了 → 壳接到 NotificationEngine.scheduleWarranties）。
        StickerEngine.install()
    }
}
