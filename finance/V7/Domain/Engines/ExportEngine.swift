//
//  ExportEngine.swift
//  finance · v7 引擎（P1-E6：导出 / 备份 / 恢复）
//
//  16b「导出 / 备份 · CSV · JSON」、53「导入备份」、66 导出鞋盒。契约 §5.6。
//
//  · **CSV**（表格，给人看 / 拖进 Excel）：1.0 `LedgerCSV` 的 18 列一列不动（列契约在它的文件头：一律只在末尾追加），
//    末尾追加 v7 的 8 列：`isOnline` `photoFileName` `serialNumber` `vaultGoalID` `source` `stickers`（贴纸，分号连）`claimed`（报销过的单列）
//    `taxNote`（报税备注，R3 加在最后：R3 之前它借住在 `note` 列里，单拆出来之后不加这一列就导不出去了）。
//    转义 / 公式守卫 / BOM / CRLF 全走 `LedgerCSV`（同一个出口）。⛔ 照 1.0：不出 id、不出经纬度（位置只存在手机里）、不出折算列
//    ——所以 R3 的 `billID`（账单 id）也不进 CSV（简报：CSV 不用加列），只在 JSON 备份里。
//    S3 的 `splitTotal` / `splitPeople`（别人付的 AA 的一共 / 几个人）同样不进 CSV（总控裁定：列数不变），只在 JSON 备份里。
//  · **JSON 备份**：v7 自己的格式（`ExportEngine+Backup.swift`），13 张表全量 + 一小段设置。
//  · **恢复**：只认 v7 备份；先全部核一遍（格式、版本、id 不重复、唯一键不重复、金额有限），再「清空 + 导入」在**一次 save** 里做完，
//    存不下去整体 rollback —— 本机一行都不动。三张带唯一约束的表（店名、日结单的日子、东西的 itemID）按键就地覆盖，
//    不先删再插（SwiftData 的唯一约束是 upsert：同一次 save 里删一行又插同键的一行，结果不可靠）。
//    恢复成功后写回备份里的设置，发 `shopsChanged` / `billsChanged` / `powerChanged` / `awardsChanged` / `historyChanged`
//    （⛔ 不发 `receiptWritten`：章已经在备份里了，发了 E1 会再盖一遍；E3 也说过恢复别触发发工资）。
//
//  导出文件都写进 `tmp/`，返回 URL 交给系统分享（UIActivityViewController）。
//

import Foundation
import SwiftData

enum ExportEngine {

    /// 备份格式名（`restore` 只认它）。
    static let backupFormat = "smart-tally-v7"
    /// 备份格式版本：读得懂 ≤ 这个数的。
    static let backupVersion = 1

    enum Failure: Error, Equatable {
        /// 不是 JSON / 解不开（含 1.0 的备份、CSV、别的文件）。
        case unreadable
        /// 是 JSON 但不是 v7 的备份（`format` 不对；1.0 的备份没有这一格）。
        case notV7Backup
        /// 更新的版本写的（读不懂）。
        case newerVersion(Int)
        /// 备份里有坏行（id 重复、唯一键重复、金额不是有限数…）—— 整份拒，一行不进。
        case corrupted(String)
        /// 账本打不开（降级的内存库）：导进去也存不住。
        case databaseUnavailable
        /// PDF 文件建不出来（tmp 写不进去）。
        case pdfFailed
    }

    // MARK: - CSV（契约）

    /// v7 追加在 `LedgerCSV.header` 后面的列（机器读的标识符，不进 L()；只许往后加）。
    static let v7CSVColumns = ["isOnline", "photoFileName", "serialNumber", "vaultGoalID", "source", "stickers", "claimed",
                               "taxNote"]

    /// CSV 表头 = 1.0 的 18 列 + v7 的 8 列。
    static var csvHeader: [String] { LedgerCSV.header + v7CSVColumns }

    /// 一批小票 → CSV 字节（BOM + UTF-8，CRLF）。顺序原样（调用方决定）。
    static func csv(_ txs: [Transaction]) -> Data {
        Data((LedgerCSV.byteOrderMark + csvText(txs)).utf8)
    }

    /// CSV 正文（不带 BOM，单测吃这一层）。
    static func csvText(_ txs: [Transaction], timeZone: TimeZone = StreetClock.calendar.timeZone) -> String {
        var out = csvHeader.map(LedgerCSV.escape).joined(separator: ",") + LedgerCSV.recordSeparator
        for tx in txs {
            out += csvFields(tx, timeZone: timeZone).map(LedgerCSV.escape).joined(separator: ",") + LedgerCSV.recordSeparator
        }
        return out
    }

    /// 一张小票的 26 个字段（顺序同 `csvHeader`）。
    static func csvFields(_ tx: Transaction, timeZone: TimeZone = StreetClock.calendar.timeZone) -> [String] {
        let row = LedgerCSV.Row(date: tx.date, merchant: tx.merchant, amount: tx.amount, currencyCode: tx.currencyCode,
                                category: tx.category, cardName: tx.cardName, locationName: tx.locationName,
                                createdAt: tx.createdAt, note: tx.note, entryKind: tx.entryKind, settledAt: tx.settledAt,
                                accountName: tx.accountName, project: tx.project, quantity: tx.quantity, unit: tx.unit,
                                splitTag: tx.splitTag, taxTag: tx.taxTag, warrantyUntil: tx.warrantyUntil)
        let stickers = Sticker.allCases.filter { StickerEngine.has($0, tx) }.map(\.rawValue).joined(separator: ";")
        return LedgerCSV.fields(of: row, timeZone: timeZone) + [
            tx.isOnline ? "true" : "false",
            tx.photoFileName ?? "",
            tx.serialNumber ?? "",
            tx.vaultGoalID?.uuidString ?? "",
            tx.source ?? "",
            stickers,
            tx.isClaim ? "true" : "false",
            tx.taxNote ?? "",
        ]
    }

    /// 全部小票的 CSV（16b「CSV 表格 · 全部小票」）：按小票日期新 → 旧（同 1.0 导出）。
    static func allTransactionsCSV(context: ModelContext) -> Data {
        let rows = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        return csv(rows.sorted { RouteEngine.chronological($1, $0) })
    }

    /// `SmartTally-20261124.csv`（同 1.0 `LedgerCSV.fileName`）。
    static func csvFileName(now: Date = StreetClock.now()) -> String {
        LedgerCSV.fileName(exportedAt: now, timeZone: StreetClock.calendar.timeZone)
    }

    // MARK: - JSON 备份（契约）

    /// 整个账本 → v7 备份 JSON。
    static func backupJSON(context: ModelContext) throws -> Data {
        try encoder().encode(makeBackup(context: context))
    }

    /// 现在的整个账本（13 张表 + 设置）。每张表按固定的键排（同一刻再按 id）：行序不随取库的顺序漂。
    static func makeBackup(context: ModelContext, now: Date = StreetClock.now()) throws -> Backup {
        func all<T: PersistentModel>(_ type: T.Type) throws -> [T] { try context.fetch(FetchDescriptor<T>()) }
        func by<V: Comparable>(_ a: V, _ b: V, _ idA: UUID, _ idB: UUID) -> Bool {
            a != b ? a < b : idA.uuidString < idB.uuidString
        }
        return Backup(format: backupFormat, version: backupVersion, exportedAt: now,
                      settings: .current(),
                      transactions: try all(Transaction.self).sorted { RouteEngine.chronological($0, $1) }.map(TransactionSnapshot.init),
                      categories: try all(TransactionCategory.self).sorted { $0.sortOrder != $1.sortOrder ? $0.sortOrder < $1.sortOrder : $0.name < $1.name }.map(CategorySnapshot.init),
                      rules: try all(CategoryRule.self).sorted { by($0.createdAt, $1.createdAt, $0.id, $1.id) }.map(RuleSnapshot.init),
                      templates: try all(RecurringTemplate.self).sorted { by($0.nextDueDate, $1.nextDueDate, $0.id, $1.id) }.map(TemplateSnapshot.init),
                      awards: try all(Award.self).sorted { by($0.earnedAt, $1.earnedAt, $0.id, $1.id) }.map(AwardRow.init),
                      dayCloses: try all(DayClose.self).sorted { $0.dayKey < $1.dayKey }.map(DayCloseSnapshot.init),
                      statements: try all(MonthStatement.self).sorted { by($0.periodStart, $1.periodStart, $0.id, $1.id) }.map(StatementRow.init),
                      powerPlans: try all(PowerPlan.self).sorted { by($0.setAt, $1.setAt, $0.id, $1.id) }.map(PowerPlanSnapshot.init),
                      bulletinTasks: try all(BulletinTask.self).sorted { by($0.createdAt, $1.createdAt, $0.id, $1.id) }.map(BulletinRow.init),
                      itemStates: try all(StreetItemState.self).sorted { $0.itemID < $1.itemID }.map(ItemStateSnapshot.init),
                      changeRecords: try all(ChangeRecord.self).sorted { by($0.at, $1.at, $0.id, $1.id) }.map(ChangeRow.init),
                      vaultGoals: try all(VaultGoal.self).sorted { by($0.sortOrder, $1.sortOrder, $0.id, $1.id) }.map(VaultGoalSnapshot.init),
                      warranties: try all(WarrantyItem.self).sorted { by($0.until, $1.until, $0.id, $1.id) }.map(WarrantySnapshot.init))
    }

    /// `SmartTally-v7-2026-11-24.json`。
    static func backupFileName(now: Date = StreetClock.now()) -> String {
        "SmartTally-v7-\(StreetClock.dayKey(now)).json"
    }

    // MARK: - 恢复（契约）

    /// 读一份备份（不动库）：格式 / 版本 / 坏行都核过。53 屏导入前用它报「进来了什么」。
    static func decodeBackup(_ data: Data) throws -> Backup {
        let probe: Probe
        do {
            probe = try JSONDecoder().decode(Probe.self, from: data)
        } catch {
            throw Failure.unreadable
        }
        guard probe.format == backupFormat else { throw Failure.notV7Backup }
        if let v = probe.version, v > backupVersion { throw Failure.newerVersion(v) }
        let backup: Backup
        do {
            backup = try decoder().decode(Backup.self, from: data)
        } catch {
            throw Failure.corrupted(String(describing: type(of: error)))
        }
        try validate(backup)
        return backup
    }

    /// 只认 v7 自己的格式：**先清空再导入**，失败整体回滚（本机一行不动）。返回进来的各表行数。
    @discardableResult
    static func restore(from data: Data, context: ModelContext) throws -> BackupCounts {
        guard !SharedModelContainer.shared.isDegraded else { throw Failure.databaseUnavailable }
        let backup = try decodeBackup(data)
        return try restoreVerified(backup, context: context, postsEvents: true)
    }

    /// 「核过的备份 → **先记下换账本的时刻** → 清空再导入进这个 context → save（失败 rollback 再抛）→ 写回设置 → 成功之后再记一次 →（`postsEvents` 时）发那几条事件」。
    /// ⚠️ **不看降级**：`restore(from:context:)` 在它前面自己先看；它被拆出来是为了让「账本没打开时，在原路径新建一个库再把备份导进去」
    /// （`LedgerRestore.rebuild`，POST-1.0 4.1）复用同一套清空 + 导入 + 回滚，不另写第二份。
    /// 调用方负责：`backup` 是 `decodeBackup` 核过的；`context` 背后是一个能写的库。
    /// `postsEvents == false`（只有 `LedgerRestore.rebuild` 这么用）：写回设置、不发事件 —— 那个 context 属于一个马上就放掉的新库，
    /// 这一趟进程里的界面和引擎不会再用它，事件处理器拿它去读写没有意义；完全退出再打开之后，界面照新库重新算。
    /// **换账本的时刻记两次**（`rememberLedgerReplaced`，和题 520 同一轮做的保守做法，`docs/v7/ai/RULINGS.md` 第 185 条）：一进来、删旧行之前先记一次，成功之后照旧再记一次。
    /// 为什么先记：原来只在存盘成功、清三个记号、写回设置**之后**才记 —— 要是 `forgetRunMarkers()` 或 `backup.settings?.apply()` 那两步里出了事（比如一份手改坏的备份让 `apply` 崩），
    /// 账已经换了、时刻没记，下次启动的维护就把原账本独有的照片当场清掉。现在换失败回滚的那一次也留着记号（只是多等 30 天才清，是安全的方向）。
    /// 这是三条换账本的路（设置 › 从备份恢复「换掉」、新手引导第一步「导入备份」、账本打不开时的「重建」）**共同**经过的唯一一处，所以只在这里改。
    /// - Parameter save: 把改动存盘的那一步，默认 `context.save()`；单测换成会抛错的，钉住「存盘失败回滚之后记号还在」。
    @discardableResult
    static func restoreVerified(_ backup: Backup, context: ModelContext, postsEvents: Bool,
                                save: (ModelContext) throws -> Void = { try $0.save() }) throws -> BackupCounts {
        rememberLedgerReplaced()     // 动手之前先记一次：后面哪一步出事（含存盘失败回滚）都不会落到「账换了、时刻没记」
        do {
            try replaceAll(with: backup, context: context)
            try save(context)
        } catch {
            context.rollback()
            throw error
        }
        forgetRunMarkers()
        let changedKeys = backup.settings?.apply() ?? []
        rememberLedgerReplaced()     // 成功之后照旧再记一次（更准的一刻）；在 `apply()` 之后写：备份里的设置怎么写都盖不掉它
        guard postsEvents else { return backup.counts }
        for event in [StreetEvent.shopsChanged, .billsChanged, .powerChanged, .awardsChanged, .historyChanged] {
            StreetEvents.post(event, context: context)
        }
        for key in changedKeys { StreetEvents.post(.settingsChanged(key: key), context: context) }
        return backup.counts
    }

    // MARK: - 换了账本就忘掉「这一周 / 这一期已经跑过」、记下换账本的时刻

    /// 换了整本账（或重建出一本新账）之后，忘掉三个「已经跑过」的设备记号：`StreetSettings.lastBoardWeekKey`（告示这一周出过一批）、
    /// `PowerEngine.lastRenewCheckAt`（电力这一期查过续期）、`BulletinEngine.aiWeekDefaultsKey`（告示的 AI 题这一周出过）。
    /// 它们存在 UserDefaults 里、不在备份里，记的是**上一本账**的事：换进一本更旧的账之后，启动 / 回前台的维护照记号以为「这一周的告示出过了」
    /// 「这一期的电力查过了」就不补，新账里这一周没有告示、这一期没有电力，要拖到下一周 / 下一期才有。清掉之后维护再跑，各个引擎自己按**新账里有什么**决定：
    /// · 告示：这一周已经有一批就不再出（`BulletinEngine.refreshIfNeeded` 先看库里有没有这一周的题），没有才出；
    /// · 电力：这一期已经有计划（含撤掉的）就不续（`PowerEngine.renewIfNeeded`），最近一条没撤的是上一期的才续出本期，最近一条是撤掉的就不续；
    /// · AI 题：这一周的 AI 题已经在库里就原样返回（`BulletinEngine.aiTask` 先看库里，再看记号），记号只用来挡「出过又被撕」的那一周。
    /// `RestoreRunMarkersTests` 逐条钉着「清了不会多出东西」。
    /// 其余「上次跑到哪」的记号**不清**：`lastStampBackfillAt` 的本意就是不往前给导入的历史盖章（`StreetMaintenance` ④）；
    /// `lastBillsRunAt` / `lastStatementPeriodKey` 只写不挡（账单补打看模板的下一个到期日，月结单补生成看库里最后一张的期末）；
    /// `lastPaydayAt` 只往后挪。
    /// 在 `save` 成功之后调：存不下去回滚时，记号一个都不动。`postsEvents` 为 false 的重建那条路也走这里：重开 App 那一趟的启动维护就会按新账补。
    /// （另有一个记号 `StreetSettings.lastLedgerReplacedAt` 是「记」不是「清」，见 `rememberLedgerReplaced`，不在这三个里；它在动手之前就先记、存不下去回滚时也留着。）
    private static func forgetRunMarkers() {
        StreetSettings.lastBoardWeekKey = nil
        PowerEngine.lastRenewCheckAt = nil
        StreetSettings.defaults.removeObject(forKey: BulletinEngine.aiWeekDefaultsKey)
    }

    /// 换整本账（或重建出一本新账）时，**记下**这一刻：`StreetSettings.lastLedgerReplacedAt = Date()`。`PhotoSweep` 看它：离这一刻不满
    /// `PhotoSweep.quietDaysAfterLedgerReplaced` 天，一张照片都不清 —— 换进一份旧备份时，原来账本用到、备份里没有的照片（含 1.0 就有的保修发票照片）
    /// 当场清掉就找不回来了（照片不进备份），用户换回对的那份备份时小票还记着文件名、文件已经没了。
    /// **时机：动手换之前先记一次**（`restoreVerified` 一进来、删旧行之前；账本打不开时的「重建」在把坏库挪走之前也先记一次，见 `LedgerRestore.rebuild`），**成功之后照旧再记一次**。
    /// 和 `forgetRunMarkers` 的三个记号**不是**同一个时机：那三个要等 `save` 成功之后才清（存不下去回滚时一个都不动），这一个宁可多记：换失败回滚时它也留着，
    /// 代价只是多等 30 天才清照片，是安全的方向。三条路都经过这里：设置 › 从备份恢复「换掉」、新手引导第一步「导入备份」
    /// （都是 `ImportEngine.importBackup` → `restore(from:context:)` → `restoreVerified`），账本打不开时的「重建」（`LedgerRestore.rebuild` → `restoreVerified(postsEvents: false)`）。
    /// 这个记号是设备上的事、⛔ 不进备份（`BackupSettings` 里没有它），成功之后那一次在 `backup.settings?.apply()` **之后**写：就算以后备份的设置清单多了别的格，也盖不掉它。
    /// 写真实时钟 `Date()`，不用 `StreetClock`（`-v7Now` 钉死时它不走；这里量的是真实过了多少天）。
    static func rememberLedgerReplaced() {
        StreetSettings.lastLedgerReplacedAt = Date()
    }

    // MARK: - 内部

    /// 只看前两格的探针（分清「不是 JSON」「不是 v7」「版本太新」）。
    private struct Probe: Decodable {
        var format: String?
        var version: Int?
    }

    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .deferredToDate
        e.dataEncodingStrategy = .base64
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .deferredToDate
        d.dataDecodingStrategy = .base64
        return d
    }

    /// 坏行核查（任何一条不过 = 整份拒）。
    static func validate(_ b: Backup) throws {
        func unique<T: Hashable>(_ values: [T], _ what: String) throws {
            guard Set(values).count == values.count else { throw Failure.corrupted("duplicate \(what)") }
        }
        try unique(b.transactions.map(\.id), "transaction id")
        try unique(b.categories.map(\.name), "shop name")
        try unique(b.categories.map(\.id), "shop id")
        try unique(b.rules.map(\.id), "rule id")
        try unique(b.templates.map(\.id), "template id")
        try unique(b.awards.map(\.id), "award id")
        try unique(b.dayCloses.map(\.dayKey), "day close dayKey")
        try unique(b.statements.map(\.id), "statement id")
        try unique(b.powerPlans.map(\.id), "power plan id")
        try unique(b.bulletinTasks.map(\.id), "bulletin id")
        try unique(b.itemStates.map(\.itemID), "item id")
        try unique(b.changeRecords.map(\.id), "change record id")
        try unique(b.vaultGoals.map(\.id), "vault goal id")
        try unique(b.warranties.map(\.id), "warranty id")
        for t in b.transactions {
            guard t.amount.isFinite, t.amount != 0, abs(t.amount) < 1e12 else {
                throw Failure.corrupted("transaction amount")
            }
        }
        for t in b.templates where !t.amount.isFinite { throw Failure.corrupted("template amount") }
        for c in b.categories where c.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw Failure.corrupted("shop name")
        }
    }

    /// 把 13 张表换成备份里的（不 save；调用方存 / 回滚）。
    private static func replaceAll(with b: Backup, context: ModelContext) throws {
        func wipe<T: PersistentModel>(_ type: T.Type) throws {
            for row in try context.fetch(FetchDescriptor<T>()) { context.delete(row) }
        }
        // 没有唯一约束的十张：清空再插。
        try wipe(ChangeRecord.self); try wipe(Award.self); try wipe(MonthStatement.self); try wipe(PowerPlan.self)
        try wipe(BulletinTask.self); try wipe(VaultGoal.self); try wipe(WarrantyItem.self); try wipe(Transaction.self)
        try wipe(CategoryRule.self); try wipe(RecurringTemplate.self)
        for s in b.transactions {
            let tx = s.insert(into: context)
            // S3 两格（别人付的 AA 的一共 / 几个人）：像样就原样留着，缺一格 / 坏值两格都折 nil（不为这个拒掉整份备份）。
            OwedShareFacts.write(OwedShareFacts(total: s.splitTotal, people: s.splitPeople), to: tx)
        }
        for s in b.rules { s.insert(into: context) }
        for s in b.templates { s.insert(into: context) }
        for s in b.awards { context.insert(s.makeModel()) }
        for s in b.statements { context.insert(s.makeModel()) }
        for s in b.powerPlans { s.insert(into: context) }
        for s in b.bulletinTasks { context.insert(s.makeModel()) }
        for s in b.changeRecords { context.insert(s.makeModel()) }
        for s in b.vaultGoals { s.insert(into: context) }
        for s in b.warranties { s.insert(into: context) }

        // 带唯一约束的三张：按键就地覆盖、多的删、缺的插（见文件头）。
        let shops = try context.fetch(FetchDescriptor<TransactionCategory>())
        var shopByName: [String: TransactionCategory] = [:]
        for shop in shops { shopByName[shop.name] = shop }
        for s in b.categories {
            if let existing = shopByName.removeValue(forKey: s.name) { s.apply(to: existing) } else { s.insert(into: context) }
        }
        for leftover in shopByName.values { context.delete(leftover) }

        let closes = try context.fetch(FetchDescriptor<DayClose>())
        var closeByDay: [String: DayClose] = [:]
        for c in closes { closeByDay[c.dayKey] = c }
        for s in b.dayCloses {
            if let existing = closeByDay.removeValue(forKey: s.dayKey) { s.apply(to: existing) } else { s.insert(into: context) }
        }
        for leftover in closeByDay.values { context.delete(leftover) }

        let items = try context.fetch(FetchDescriptor<StreetItemState>())
        var itemByID: [String: StreetItemState] = [:]
        for i in items { itemByID[i.itemID] = i }
        for s in b.itemStates {
            if let existing = itemByID.removeValue(forKey: s.itemID) { s.apply(to: existing) } else { s.insert(into: context) }
        }
        for leftover in itemByID.values { context.delete(leftover) }
    }

    /// 把字节写进 `tmp/<name>`，返回 URL（分享用）。
    static func writeTemp(_ data: Data, name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }
}
