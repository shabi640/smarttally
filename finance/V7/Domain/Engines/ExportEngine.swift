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
        do {
            try replaceAll(with: backup, context: context)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        let changedKeys = backup.settings?.apply() ?? []
        for event in [StreetEvent.shopsChanged, .billsChanged, .powerChanged, .awardsChanged, .historyChanged] {
            StreetEvents.post(event, context: context)
        }
        for key in changedKeys { StreetEvents.post(.settingsChanged(key: key), context: context) }
        return backup.counts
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
