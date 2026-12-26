//
//  StreetSettings.swift
//  finance · v7 数据层（P0-C1，契约 §1.4）
//
//  v7 的全部设置。存储位置分两类（⚠️ 读这一段再加键）：
//
//  ① **App Group suite**（`UserDefaults(suiteName: "group.personal.finance")`，拿不到退 `.standard`）：
//     v7 自己的开关与时间戳，键名一律带 `v7.` 前缀（`StreetSettings.Key`）。小组件进程也读得到。
//  ② **与 1.0 保留服务共用的两份真相**，⛔ 不在 suite 里另存一份：
//     · `billingDay` = `MonthPeriod.storageKey`（"monthPeriodStartDay"）那一格 —— `MonthPeriod.current`
//       读的是 `UserDefaults.standard`，掌柜的查询（LedgerQueryEngine / EntryRef / BulkLedgerEdit…）
//       默认参数全读它；在 suite 里另存一份 = 街上按 20 号算、掌柜按 1 号算。
//     · `homeCurrency` = `HomeCurrency.storageKey`（"homeCurrency"）那一格，同理：Apple Pay 快捷指令、
//       一句话记账、截图记账的默认币种都读 `HomeCurrency.current`。
//     这两格的读写都转调 1.0 的单一入口所用的同一个 defaults（`sharedSourceDefaults` = `.standard`）。
//

import Foundation

enum StreetSettings {

    /// App Group ID —— 与 `WidgetSnapshotStore.appGroupID`、两份 .entitlements 逐字相同。
    static let appGroupID = WidgetSnapshotStore.appGroupID

    /// v7 自己的键住在这里（App Group suite；拿不到退 `.standard`）。
    static let defaults: UserDefaults = UserDefaults(suiteName: WidgetSnapshotStore.appGroupID) ?? .standard

    /// `billingDay` / `homeCurrency` 这两格的真相源 —— 1.0 的 `MonthPeriod` / `HomeCurrency` 读的那一个。
    static var sharedSourceDefaults: UserDefaults { .standard }

    /// 键名（全部 `v7.` 前缀，免得撞上 1.0 的键）。
    enum Key {
        static let closeReminderOn = "v7.closeReminderOn"
        static let boardWeeklyRefreshOn = "v7.boardWeeklyRefreshOn"
        static let locationOnReceipts = "v7.locationOnReceipts"
        static let lateEntryStamps = "v7.lateEntryStamps"
        static let firstOpenAt = "v7.firstOpenAt"
        static let onboardingCompletedAt = "v7.onboardingCompletedAt"
        static let legacyPurgedAt = "v7.legacyPurgedAt"
        static let lastBillsRunAt = "v7.lastBillsRunAt"
        static let lastBoardWeekKey = "v7.lastBoardWeekKey"
        static let lastStatementPeriodKey = "v7.lastStatementPeriodKey"
        static let lastStampBackfillAt = "v7.lastStampBackfillAt"      // StampEngine.backfill 上次补到哪（StreetMaintenance 写）
        static let lastLedgerReplacedAt = "v7.lastLedgerReplacedAt"    // 上次动手换整本账（恢复 / 重建 / 引导导入）的时刻：动手之前就记、失败回滚也留着（ExportEngine.rememberLedgerReplaced 写：restoreVerified 里动手前、成功后各一次；「重建」在 LedgerRestoreEngine.swift 的 LedgerRestore.rebuild 里挪坏库之前也调它；PhotoSweep 读）
        static let photoSweepFirstReachedAt = "v7.photoSweepFirstReachedAt"   // 这台手机第一次跑到「清没人用的照片」那一步的时刻（PhotoSweep.run 写并读；设备记号，不进备份）

        /// suite 里 v7 的全部键（`resetAll` 用）。
        static let all: [String] = [closeReminderOn, boardWeeklyRefreshOn, locationOnReceipts,
                                    lateEntryStamps, firstOpenAt, onboardingCompletedAt, legacyPurgedAt,
                                    lastBillsRunAt, lastBoardWeekKey, lastStatementPeriodKey, lastStampBackfillAt, lastLedgerReplacedAt, photoSweepFirstReachedAt,
                                    "v7.lastPaydayAt" /* E3 IncomeEngine */, "v7.powerRenewCheckedAt" /* E2 PowerEngine.renewCheckKey */,
                                    "v7.lastBoardAIWeekKey" /* E4 BulletinEngine.aiWeekDefaultsKey */,
                                    "v7.soundOn" /* 1.1 拿掉的音效开关，留在清单里让 resetAll 顺手清掉 */]
    }

    // MARK: - 与 1.0 共用真相的两格

    /// 主币种。默认 = 系统地区的币种（`Locale.current.currency`），拿不到 / 不认识就 "GBP"
    /// （`HomeCurrency.systemDefault`）。写入只收认识的三字母码（`HomeCurrency.set` 的校验），不认识的静默不写。
    static var homeCurrency: String {
        get { HomeCurrency.current(sharedSourceDefaults) }
        set { HomeCurrency.set(newValue, sharedSourceDefaults) }
    }

    /// 结账日（一个月从几号开始）。1 = 自然月（默认）；2…28 = 每月 N 号；29 / 30 / 31 = 短月按月底算，31 即「月底」。
    ///
    /// 存在 `MonthPeriod.storageKey` 那一格（`.standard`），与 `MonthPeriod.current` 同源：
    /// · 1 → 移除键（与 `MonthPeriod.set` 的「自然月 = 没设过」同一条约定）；
    /// · 2…28 → 与 `MonthPeriod.set` 写下的字节完全相同，`MonthPeriod.current` 读得到同一个数；
    /// · 29…31 → 原样存。⚠️ `MonthPeriod` 今天只认 2…28，读到 29…31 会当成自然月 ——
    ///   这一档要等 PeriodEngine（E1）/ MonthPeriod 学会月底才同源（P0-C1 报告里登记）。
    /// 越界值（0、32…）写入等于设回自然月。
    static var billingDay: Int {
        get {
            let raw = sharedSourceDefaults.integer(forKey: MonthPeriod.storageKey)
            return validBillingDays.contains(raw) ? raw : MonthPeriod.natural
        }
        set {
            if newValue != MonthPeriod.natural, validBillingDays.contains(newValue) {
                sharedSourceDefaults.set(newValue, forKey: MonthPeriod.storageKey)
            } else {
                sharedSourceDefaults.removeObject(forKey: MonthPeriod.storageKey)
            }
        }
    }

    /// 结账日的合法取值。
    static let validBillingDays: ClosedRange<Int> = 1...31
    /// 「月底」那一档的取值。
    static let monthEndBillingDay = 31

    // MARK: - 开关（默认全开）

    /// 22:00 收摊提醒。
    static var closeReminderOn: Bool {
        get { bool(Key.closeReminderOn, default: true) }
        set { defaults.set(newValue, forKey: Key.closeReminderOn) }
    }

    /// 周一换告示。
    static var boardWeeklyRefreshOn: Bool {
        get { bool(Key.boardWeeklyRefreshOn, default: true) }
        set { defaults.set(newValue, forKey: Key.boardWeeklyRefreshOn) }
    }

    /// 小票带位置（只影响 intent 传来的坐标存不存）。
    static var locationOnReceipts: Bool {
        get { bool(Key.locationOnReceipts, default: true) }
        set { defaults.set(newValue, forKey: Key.locationOnReceipts) }
    }

    /// 补记也盖章。
    static var lateEntryStamps: Bool {
        get { bool(Key.lateEntryStamps, default: true) }
        set { defaults.set(newValue, forKey: Key.lateEntryStamps) }
    }

    // MARK: - 时间戳与「上次跑到哪」

    /// SINCE：第一次开街的时刻。
    static var firstOpenAt: Date? {
        get { date(Key.firstOpenAt) }
        set { setDate(newValue, Key.firstOpenAt) }
    }

    static var onboardingCompletedAt: Date? {
        get { date(Key.onboardingCompletedAt) }
        set { setDate(newValue, Key.onboardingCompletedAt) }
    }

    /// 旧库（1.0 的 default.store）清掉的时刻；非 nil = `LegacyStorePurge.runOnce()` 不再跑。
    static var legacyPurgedAt: Date? {
        get { date(Key.legacyPurgedAt) }
        set { setDate(newValue, Key.legacyPurgedAt) }
    }

    static var lastBillsRunAt: Date? {
        get { date(Key.lastBillsRunAt) }
        set { setDate(newValue, Key.lastBillsRunAt) }
    }

    /// 快捷指令直接 `TransactionManager.save` 进来的小票没发事件，StreetMaintenance 用它从上次补到的时刻起补章。
    static var lastStampBackfillAt: Date? {
        get { date(Key.lastStampBackfillAt) }
        set { setDate(newValue, Key.lastStampBackfillAt) }
    }

    /// 这台手机上次**动手换整本账**的时刻（成功与否都记；设置 › 从备份恢复「换掉」、账本打不开时的「重建」、新手引导第一步「导入备份」，三条路都经过 `ExportEngine.restoreVerified`，
    /// 它**动手换之前先写一次、成功之后再写一次**（`ExportEngine.rememberLedgerReplaced`；换失败回滚时前一次也留着）；账本打不开时的「重建」（`LedgerRestoreEngine.swift` 里的 `LedgerRestore.rebuild`）在把坏库挪走之前还自己先调一次 `ExportEngine.rememberLedgerReplaced()`。
    /// `PhotoSweep` 靠它：换账本之后一段时间里不清照片（`PhotoSweep.quietDaysAfterLedgerReplaced`），免得换进一份旧备份的那一下
    /// 把原来账本用到、备份里没有的照片当场删掉（照片不进备份，删了找不回来）。
    /// 设备上的记号，⛔ 不进备份（`ExportEngine.BackupSettings` 里没有它）；写的是真实时钟（`Date()`），不是 `StreetClock`（`-v7Now` 钉死时 `StreetClock` 不走）。nil = 这台手机从没换过账本。
    static var lastLedgerReplacedAt: Date? {
        get { date(Key.lastLedgerReplacedAt) }
        set { setDate(newValue, Key.lastLedgerReplacedAt) }
    }

    /// 这台手机**第一次跑到「清没人用的照片」那一步**的时刻（`PhotoSweep.run`：没有这个记号 = 第一次跑到 ⇒ 当场记下 `now`、这一趟不清；之后一直留着）。
    /// `PhotoSweep` 拿它和 `lastLedgerReplacedAt` 比、取晚的那个起算 30 天（`PhotoSweep.quietDaysAfterLedgerReplaced`），不满整步不清照片：1.0 没有清照片这一步也没有换账本的记号，
    /// 谁在 1.0 里换过整本账、30 天内升到 1.1，第一次启动的维护不能把原账本独有的照片（保修发票照片）当场清掉。所有者已定（题 520 A，`docs/v7/ai/RULINGS.md` 第 185 条）。
    /// 设备上的记号，⛔ 不进备份（`ExportEngine.BackupSettings` 里没有它，`apply()` 也不写它）；写的是真实时钟（`Date()`），不是 `StreetClock`。nil = 这台手机还没跑到过那一步。
    static var photoSweepFirstReachedAt: Date? {
        get { date(Key.photoSweepFirstReachedAt) }
        set { setDate(newValue, Key.photoSweepFirstReachedAt) }
    }

    /// 上次出告示的 ISO 周（"2026-W48"）。
    static var lastBoardWeekKey: String? {
        get { defaults.string(forKey: Key.lastBoardWeekKey) }
        set { setString(newValue, Key.lastBoardWeekKey) }
    }

    /// 上次生成月结单的账期键。
    static var lastStatementPeriodKey: String? {
        get { defaults.string(forKey: Key.lastStatementPeriodKey) }
        set { setString(newValue, Key.lastStatementPeriodKey) }
    }

    // MARK: - 维护

    /// 清掉 suite 里 v7 的全部键（回到默认值）。⚠️ 不碰 `billingDay` / `homeCurrency` 那两格（1.0 共用）。
    static func resetAll() {
        for key in Key.all { defaults.removeObject(forKey: key) }
    }

    // MARK: - 内部

    private static func bool(_ key: String, default value: Bool) -> Bool {
        (defaults.object(forKey: key) as? Bool) ?? value
    }

    private static func date(_ key: String) -> Date? {
        defaults.object(forKey: key) as? Date
    }

    private static func setDate(_ value: Date?, _ key: String) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }

    private static func setString(_ value: String?, _ key: String) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
}
