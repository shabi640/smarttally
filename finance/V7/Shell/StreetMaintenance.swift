//
//  StreetMaintenance.swift
//  finance · v7 导航壳（P1-N，契约 §5.0）
//
//  所有引擎的「重活」排成一列，在首帧之后、主线程上一步一步跑（契约 §5.0 已改成主线程：`StreetEvents` 只在主线程投递，
//  账单 / 工资 / 自动存的章全靠 `receiptWritten`，后台发的事件会被丢）。
//  · 每步独立 try：一步失败只记下来，不影响下一步；步与步之间 `await Task.yield()`，让出主线程给 UI。
//  · 顺序（简报 N-shell「E1 / E2 合流后：接线清单」+「E7 回报」+ 总纲 7d′ / 7d″）：旧库清除 → 账单补打 → 电力续期 → 月结单补生成
//    → 补章 backfill → 告示刷新 → 告示 AI 题 → 应季换挂 → 里程碑 → 提醒重排（保修 / 先问我账单 / 22:00）→ 小组件快照 → 回执只留 200 条。
//  · 什么时候跑：启动（`EngineRegistry.installAll()` 之后）一次；之后每次回到前台再跑，两次之间至少隔 `minInterval`。
//  · 不跑的情况：夹具（`-v7Fixture mockup` 只呈现稿图状态 —— 补章会给夹具的小票盖章、把 1,318 改掉）、
//    库降级（内存库，写了也白写；写入口本来就拒写）。
//  `steps` 是可注入的闭包数组（单测换成自己的；合流时总控往默认清单里加）。
//

import Foundation
import SwiftData

@MainActor
enum StreetMaintenance {

    typealias Step = (name: String, run: @MainActor (ModelContext) async throws -> Void)

    /// 一趟跑下来的结果（排查用；最近一趟留在 `lastReport`）。
    struct Report {
        var started: Date
        var finished: Date?
        var done: [String] = []
        var failed: [(name: String, error: String)] = []
        var skippedReason: String?
    }

    /// 默认的步骤清单（契约 §5.0 的顺序）。
    static var steps: [Step] = defaultSteps

    /// 两趟之间至少隔多久（回前台连着切几次不重复跑）。壳补的数：60 秒。
    static var minInterval: TimeInterval = 60

    private(set) static var isRunning = false
    /// 上一趟跑完（或决定跳过）时的开机时长。节流量的是真实流逝的时间，⛔ 不用 StreetClock（`-v7Now` 钉死时它不走）。
    private(set) static var lastRunUptime: TimeInterval?
    private(set) static var lastReport: Report?
    /// 启动那一趟跑完没有（回前台的那几趟要等它跑完才开始，免得抢在 `installAll` 前面）。
    static var hasCompletedFirstRun: Bool { lastRunUptime != nil }

    /// 首帧后调度；`force` = 不看 `minInterval`（启动那一趟）。
    static func runIfNeeded(context: ModelContext, force: Bool = false) async {
        guard !isRunning else { return }
        let uptime = ProcessInfo.processInfo.systemUptime
        if V7LaunchOptions.isMockupFixture {
            lastReport = Report(started: StreetClock.now(), skippedReason: "mockup fixture")
            lastRunUptime = uptime
            return
        }
        if SharedModelContainer.shared.isDegraded {
            lastReport = Report(started: StreetClock.now(), skippedReason: "degraded store")
            lastRunUptime = uptime
            return
        }
        if !force, let last = lastRunUptime, uptime - last < minInterval { return }
        isRunning = true
        defer { isRunning = false }
        let report = await run(steps, context: context)
        lastReport = report
        lastRunUptime = ProcessInfo.processInfo.systemUptime
        #if DEBUG
        if !report.failed.isEmpty {
            print("StreetMaintenance：\(report.failed.count) 步失败 \(report.failed.map(\.name))")
        }
        #endif
    }

    /// 按顺序跑一列步骤：每步独立 try，步间让出主线程。单测直接调它（不碰 `steps` 全局）。
    static func run(_ steps: [Step], context: ModelContext) async -> Report {
        var report = Report(started: StreetClock.now())
        for step in steps {
            do {
                try await step.run(context)
                report.done.append(step.name)
            } catch {
                report.failed.append((step.name, String(describing: error)))
            }
            await Task.yield()
        }
        report.finished = StreetClock.now()
        return report
    }

    // MARK: - 默认清单

    static let defaultSteps: [Step] = [
        // ① 旧库清除（契约 §1.1）：首启删 1.0 的 default.store*；幂等（legacyPurgedAt 有值就跳过）。
        ("legacyStorePurge", { _ in _ = LegacyStorePurge.runOnce() }),

        // ② 账单补打（E3）：自动的按到期日补打小票（发 receiptWritten → 章），先问我的由纸条现算；跑完它自己记 lastBillsRunAt。
        ("bills", { context in _ = try BillsEngine.runDue(context: context, now: StreetClock.now()) }),

        // ③ 电力续期（E2）：上一期有没撤的电力、这一期还没有 ⇒ 同额新建（夹具模式它自己不续）。
        ("powerRenew", { context in _ = try PowerEngine.renewIfNeeded(context: context) }),

        // ④ 月结单补生成（E1）：到期没打的期补齐（发 statementGenerated / 结满守的章）。
        ("statements", { context in _ = try StatementEngine.generateIfDue(context: context) }),

        // ⑤ 补章（E1 ⑤-4）：快捷指令直接 TransactionManager.save 进来、没发事件的小票补章；
        //    从「上次补到的时刻」补到现在（首跑 = 现在，⛔ 不往前补：会给导入 / 夹具的历史盖章），跑完写回。
        ("stampBackfill", { context in
            let now = StreetClock.now()
            _ = try StampEngine.backfill(since: StreetSettings.lastStampBackfillAt ?? now, context: context)
            StreetSettings.lastStampBackfillAt = now
        }),

        // ⑥ 告示刷新（E4）：这一周还没出就出三张（开关关着时首次出一批）；里面会先做一次「天上」的月度换挂。
        ("bulletin", { context in try BulletinEngine.refreshIfNeeded(context: context, now: StreetClock.now()) }),
        //    这一周的 AI 题（模型不可用 / 上周没有只有金额的小票 / 这周出过被撕了 → 什么都不做；等模型时让出主线程）。
        ("bulletinAI", { context in _ = await BulletinEngine.aiTask(context: context) }),

        // ⑦ 街上的东西（E4）：月度应季件换挂（幂等）→ 章 / 封 / 满月攒到数的里程碑 ownedAt。
        ("itemsRollover", { context in _ = try ItemsEngine.rolloverIfNeeded(context: context, now: StreetClock.now()) }),
        ("milestones", { context in _ = try ItemsEngine.checkMilestones(context: context, now: StreetClock.now()) }),

        // ⑧ 提醒重排（E7）：保修（到期前一个月 09:00）、先问我的账单（到日子 09:00）、22:00 收摊那往后 7 天（一天一条）。
        //    后台触发靠下次打开补（用户决策 17）：7 天不开 App，22:00 那条就排空了（总纲 7d，接受）。
        //    保修先归档过保的（E6：到期日过了 → archivedAt = 到期日），再排提醒。
        ("warrantyArchive", { context in _ = try StickerEngine.archiveExpired(context: context, now: StreetClock.now()) }),
        ("warrantyReminders", { context in NotificationEngine.scheduleWarranties(context: context) }),
        ("dueBillReminders", { context in NotificationEngine.scheduleDueBills(context: context) }),
        ("closeReminders", { context in NotificationEngine.schedule22(context: context) }),

        // ⑨ 小组件快照（E7）：重写 App Group 里的快照 + 刷新时间线（快捷指令写进来的小票，小组件靠这一步跟上）。
        ("widgetSnapshot", { context in StreetWidgetSnapshotWriter.write(context: context) }),

        // ⑩ 回执只留最近 200 条（契约 §1.5 `trim(keeping: 200)`：更老的物理删；壳补的一步，没人调它就会一直涨）。
        ("historyTrim", { context in try HistoryEngine.trim(keeping: 200, context: context) }),
    ]
}
