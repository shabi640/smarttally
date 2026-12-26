//
//  ExportEngineTests.swift
//  financeTests · v7 引擎 E6：CSV 列头与一行、备份 JSON 往返（导出 → 清空 → 导入 → 行数相同）、只认 v7 格式、坏备份整体不进、
//  鞋盒 CSV / PDF、照片存取、导入的错误分档。
//

import Testing
import Foundation
import SwiftData
import PDFKit
import UIKit
@testable import finance

@Suite(.v7Serial)
@MainActor
struct ExportEngineTests {

    // MARK: - CSV

    @Test func csvHeaderAppendsV7ColumnsAfterTheLedgerContract() throws {
        let header = ExportEngine.csvHeader
        #expect(header.count == 26)
        #expect(Array(header.prefix(18)) == LedgerCSV.header)
        #expect(Array(header.suffix(8)) == ["isOnline", "photoFileName", "serialNumber", "vaultGoalID", "source", "stickers", "claimed",
                                            "taxNote"])
        #expect(!header.contains("billID"))             // R3：账单 id 不进 CSV（简报），只在 JSON 备份里
    }

    @Test func csvRowCarriesStickersAndClaimed() throws {
        let (container, ctx) = try E6Test.store()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        let tx = try E6Test.receipt(ctx, amount: 52.99, merchant: "Adobe", date: E6Test.date(2026, 11, 12, 9, 0),
                                    shop: "Subs", note: "软件, 年费")
        try StickerEngine.set(.tax, on: tx, taxNote: "年度订阅", context: ctx)
        try StickerEngine.set(.online, on: tx, context: ctx)
        tx.source = ReceiptSource.manual
        let text = ExportEngine.csvText([tx])
        let lines = text.components(separatedBy: "\r\n")
        #expect(lines.count == 3)                       // 表头 + 一行 + 末尾的空串
        #expect(lines[0] == ExportEngine.csvHeader.joined(separator: ","))
        let fields = ExportEngine.csvFields(tx)
        #expect(fields.count == 26)
        #expect(fields[25] == "年度订阅")                // taxNote（R3：报税备注单独一列，备注列照旧是小票备注）
        #expect(fields[0] == "2026-11-12")
        #expect(fields[1] == "Adobe")
        #expect(fields[2] == "52.99")
        #expect(fields[3] == "GBP")
        #expect(fields[4] == "Subs")
        #expect(fields[8] == "软件, 年费")
        #expect(fields[16] == "tax")
        #expect(fields[18] == "true")                   // isOnline
        #expect(fields[22] == "manual")                 // source
        #expect(fields[23] == "tax;online")             // stickers
        #expect(fields[24] == "false")                  // claimed
        #expect(lines[1].contains("\"软件, 年费\""))       // 逗号字段包引号（LedgerCSV.escape）
        let data = ExportEngine.csv([tx])
        #expect(data.starts(with: Array(LedgerCSV.byteOrderMark.utf8)))
    }

    // MARK: - 备份往返

    @Test func backupRoundTripRestoresEveryTable() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        try MockupFixture.seedAfterKeeperEntry(context: ctx, lang: "zh-Hans")
        let before = try ExportEngine.makeBackup(context: ctx)
        let data = try ExportEngine.backupJSON(context: ctx)
        let decoded = try ExportEngine.decodeBackup(data)
        #expect(decoded.format == "smart-tally-v7")
        #expect(decoded.counts == before.counts)
        #expect(before.counts.transactions > 0)
        #expect(before.counts.changeRecords == 21)     // 夹具 20 条 + 记了星巴克 1 条
        #expect(before.counts.warranties == 8)

        // 清空 → 导入 → 每张表行数相同、逐行相等
        try MockupFixture.clearAll(ctx)
        #expect(try ExportEngine.makeBackup(context: ctx).counts.total == 0)
        let counts = try ExportEngine.restore(from: data, context: ctx)
        #expect(counts == before.counts)
        let after = try ExportEngine.makeBackup(context: ctx)
        #expect(after.counts == before.counts)
        #expect(after.transactions == before.transactions)
        #expect(after.categories == before.categories)
        #expect(after.awards == before.awards)
        #expect(after.dayCloses == before.dayCloses)
        #expect(after.statements == before.statements)
        #expect(after.changeRecords == before.changeRecords)
        #expect(after.warranties == before.warranties)
        #expect(after.itemStates == before.itemStates)
        // 回执的撤销载荷原样回来
        let record = try #require((try ctx.fetch(FetchDescriptor<ChangeRecord>())).first { $0.titleZh == "记了 星巴克 £32.00" })
        #expect(record.undoPlan?.ops.count == 2)
    }

    @Test func backupCarriesBillIDAndTaxNoteAndOldBackupsStillRestore() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        // 夹具的小票都没有这两格（R3 之前的样子）：给一张房租小票挂上账单、给 Nando's 写报税备注。
        let rentReceipt = try #require(E6Test.transactions(ctx).first { $0.source == ReceiptSource.bill && $0.category == "Home" })
        rentReceipt.billID = MockupFixture.IDs.billRent
        let nandos = try #require(E6Test.transaction(MockupFixture.IDs.yesterdayNandos, ctx))
        nandos.taxNote = "和客户吃饭"
        try ctx.save()
        let data = try ExportEngine.backupJSON(context: ctx)
        let before = try ExportEngine.makeBackup(context: ctx)

        // 导出 → 清空 → 恢复：两格原样回来（逐行快照相等也覆盖到它们）。
        try MockupFixture.clearAll(ctx)
        try ExportEngine.restore(from: data, context: ctx)
        #expect(try ExportEngine.makeBackup(context: ctx).transactions == before.transactions)
        #expect(E6Test.transaction(rentReceipt.id, ctx)?.billID == MockupFixture.IDs.billRent)
        let back = try #require(E6Test.transaction(MockupFixture.IDs.yesterdayNandos, ctx))
        #expect(back.taxNote == "和客户吃饭")
        #expect(back.note == "和同事")                    // 小票备注是另一格，原样

        // R3 之前导出的备份（小票上没有这两个键）照样核得过、恢复得进：行数一样，两格是 nil。
        let old = try v7StrippingJSONKeys(["billID", "taxNote"], from: data)
        #expect(String(decoding: old, as: UTF8.self).contains("\"billID\"") == false)
        let counts = try ExportEngine.restore(from: old, context: ctx)
        #expect(counts == before.counts)
        #expect(E6Test.transactions(ctx).allSatisfy { $0.billID == nil && $0.taxNote == nil })
        #expect(E6Test.transaction(MockupFixture.IDs.yesterdayNandos, ctx)?.note == "和同事")
    }

    @Test func restoreOverAFullStoreReplacesInsteadOfDuplicating() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        let data = try ExportEngine.backupJSON(context: ctx)
        let before = try ExportEngine.makeBackup(context: ctx).counts
        // 本机先多一张小票、一家店、一张日结单（同键的唯一约束表也在）
        try E6Test.receipt(ctx, merchant: "Extra")
        ctx.insert(TransactionCategory(name: "Pets2"))
        ctx.insert(DayClose(dayKey: "2026-11-09"))
        try ctx.save()
        try ExportEngine.restore(from: data, context: ctx)
        let after = try ExportEngine.makeBackup(context: ctx).counts
        #expect(after == before)
        #expect(E6Test.transactions(ctx).allSatisfy { $0.merchant != "Extra" })
        // 再导一次：幂等
        try ExportEngine.restore(from: data, context: ctx)
        #expect(try ExportEngine.makeBackup(context: ctx).counts == before)
    }

    @Test func restoreAcceptsOnlyV7Backups() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        let before = try ExportEngine.makeBackup(context: ctx).counts

        // 1.0 的备份（LedgerSnapshot 形状：没有 format 那一格）
        let legacy = Data(#"{"exportedAt":"2026-08-01T10:00:00Z","transactions":[],"categories":[],"rules":[],"templates":[]}"#.utf8)
        #expect(throws: ExportEngine.Failure.notV7Backup) { try ExportEngine.restore(from: legacy, context: ctx) }
        // 不是 JSON（CSV）
        let csv = ExportEngine.csv(E6Test.transactions(ctx).prefix(2).map { $0 })
        #expect(throws: ExportEngine.Failure.unreadable) { try ExportEngine.restore(from: csv, context: ctx) }
        // 更新的版本
        let newer = Data(#"{"format":"smart-tally-v7","version":99}"#.utf8)
        #expect(throws: ExportEngine.Failure.newerVersion(99)) { try ExportEngine.restore(from: newer, context: ctx) }

        #expect(try ExportEngine.makeBackup(context: ctx).counts == before)
    }

    @Test func corruptedBackupIsRejectedWholeAndTheStoreStaysPut() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        var backup = try ExportEngine.makeBackup(context: ctx)
        let before = backup.counts
        // 两张小票同一个 id
        backup.transactions.append(backup.transactions[0])
        let duplicated = try ExportEngine.encoder().encode(backup)
        #expect(throws: ExportEngine.Failure.self) { try ExportEngine.restore(from: duplicated, context: ctx) }
        // 金额坏了
        var zero = try ExportEngine.makeBackup(context: ctx)
        zero.transactions[0].amount = 0
        #expect(throws: ExportEngine.Failure.corrupted("transaction amount")) {
            try ExportEngine.restore(from: try ExportEngine.encoder().encode(zero), context: ctx)
        }
        #expect(try ExportEngine.makeBackup(context: ctx).counts == before)
    }

    // MARK: - 1.1 拿掉音效开关之后的备份兼容

    /// 1.0（和 1.1 之前）导出的备份，`settings` 里带着 `"soundOn": false`：1.1 照常核过、恢复得进，别的设置照常写回，
    /// 旧键 `v7.soundOn` 不被碰。（`decodeBackup` 用的 `JSONDecoder` 不拒不认识的键，这条测试把它钉住。）
    @Test func backupWithTheRetiredSoundOnKeyStillRestores() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        StreetEvents.reset()
        let suite = StreetSettings.defaults
        let legacyKey = "v7.soundOn"
        let savedLegacy = suite.object(forKey: legacyKey)
        let savedSettings = ExportEngine.BackupSettings.current()
        defer {
            StreetEvents.reset()
            savedSettings.apply()
            if let savedLegacy { suite.set(savedLegacy, forKey: legacyKey) } else { suite.removeObject(forKey: legacyKey) }
        }

        // 备份里写的是：提醒关、补记不盖章、结账日 15 号。
        StreetSettings.closeReminderOn = false
        StreetSettings.lateEntryStamps = false
        StreetSettings.billingDay = 15
        let data = try ExportEngine.backupJSON(context: ctx)
        let json = String(decoding: data, as: UTF8.self)
        #expect(json.components(separatedBy: "\"settings\":{").count == 2)
        #expect(!json.contains("soundOn"))                 // 1.1 自己导出的备份里已经没有这一格
        let old = Data(json.replacingOccurrences(of: "\"settings\":{", with: "\"settings\":{\"soundOn\":false,").utf8)
        #expect(String(decoding: old, as: UTF8.self).contains("\"soundOn\":false"))

        // 本机换成相反的，再恢复：旧备份核得过、进得来，别的设置写回，旧键不动。
        StreetSettings.closeReminderOn = true
        StreetSettings.lateEntryStamps = true
        StreetSettings.billingDay = 1
        suite.set(true, forKey: legacyKey)
        let previewed = try ExportEngine.decodeBackup(old)
        #expect(previewed.counts.transactions > 0)
        let counts = try ExportEngine.restore(from: old, context: ctx)
        #expect(counts == previewed.counts)
        #expect(!StreetSettings.closeReminderOn)
        #expect(!StreetSettings.lateEntryStamps)
        #expect(StreetSettings.billingDay == 15)
        #expect(suite.object(forKey: legacyKey) as? Bool == true)
    }

    /// `BackupSettings` 本身解码：带不认识的旧键 `soundOn` 不报错，认识的格照常读出来。
    @Test func backupSettingsDecodeIgnoresTheRetiredSoundOnKey() throws {
        let raw = Data(#"{"soundOn":false,"locationOnReceipts":false,"closeReminderOn":true}"#.utf8)
        let settings = try ExportEngine.decoder().decode(ExportEngine.BackupSettings.self, from: raw)
        #expect(settings.locationOnReceipts == false)
        #expect(settings.closeReminderOn == true)
        #expect(settings.homeCurrency == nil && settings.billingDay == nil && settings.lateEntryStamps == nil)
    }

    /// 1.1 导出的备份，1.0 读得进：`format` / `version` 没动，`settings` 里没有 `soundOn`，
    /// 而 1.0 那份 `BackupSettings` 的 `soundOn` 是可选的 —— 用一个照抄 1.0 的同形结构体解码，成功、`soundOn` 是 nil。
    @Test func backupExportedNowStillDecodesWithTheShapeOfVersion10() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        let data = try ExportEngine.backupJSON(context: ctx)
        #expect(ExportEngine.backupFormat == "smart-tally-v7")
        #expect(ExportEngine.backupVersion == 1)

        let header = try ExportEngine.decoder().decode(Backup10Header.self, from: data)   // 1.0 的 `decoder()` 同样是 `.deferredToDate`
        #expect(header.format == "smart-tally-v7")
        #expect(header.version == 1)
        let settings = try #require(header.settings)
        #expect(settings.soundOn == nil)
        #expect(settings.closeReminderOn == StreetSettings.closeReminderOn)
        #expect(settings.boardWeeklyRefreshOn == StreetSettings.boardWeeklyRefreshOn)
        #expect(settings.locationOnReceipts == StreetSettings.locationOnReceipts)
        #expect(settings.lateEntryStamps == StreetSettings.lateEntryStamps)
        #expect(settings.homeCurrency == StreetSettings.homeCurrency)
        #expect(settings.billingDay == StreetSettings.billingDay)

        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let settingsObject = try #require(object["settings"] as? [String: Any])
        #expect(settingsObject["soundOn"] == nil)
    }

    // MARK: - 鞋盒导出

    @Test func shoeboxCSVHasRowsSubtotalsAndTotal() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        // 「报税备注」列读 taxNote（R3）。夹具的税小票都还没有 taxNote（它们的那句话在小票备注 note 里）⇒ 这一列空着；
        // 给 Nando's 写一句报税备注，它那一行就有，小票备注「和同事」不进会计的表。
        let nandos = try #require(E6Test.transaction(MockupFixture.IDs.yesterdayNandos, ctx))
        nandos.taxNote = "和客户吃饭"
        try ctx.save()
        let text = String(decoding: ExportEngine.shoeboxCSV(taxYear: 2026, context: ctx, lang: "zh-Hans").dropFirst(3), as: UTF8.self)
        let lines = text.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        #expect(lines.first == "日期,商家,店,金额,币种,报税备注,报销了没")
        #expect(lines.count == 1 + 23 + 4 + 1)
        #expect(lines[1] == "2026-04-10,Dishoom,吃饭,98.00,GBP,和客户吃饭,")       // 旧 → 新；夹具把报税备注种进了 taxNote
        #expect(lines.contains("2026-11-19,Uber,出行,38.00,GBP,出差,报销了"))
        #expect(lines.contains("2026-11-23,Nando's,吃饭,24.50,GBP,和客户吃饭,"))
        #expect(!text.contains("和同事"))
        #expect(lines[24] == "小计,,吃饭,612.00,GBP,7 张,")
        #expect(lines.last == "合计,,,1842.00,GBP,23 张,")
        let en = String(decoding: ExportEngine.shoeboxCSV(taxYear: 2026, context: ctx, lang: "en").dropFirst(3), as: UTF8.self)
        #expect(en.hasPrefix("Date,Place,Shop,Amount,Currency,Tax note,Claimed\r\n"))

        // PDF 每页小票的小字同样读 taxNote。
        let page = ShoeboxReceiptModel(nandos, index: 23, of: 23, taxYear: 2026, lang: "zh-Hans")
        #expect(page.sub == "吃饭 · 和客户吃饭")
        let dishoom = try #require(E6Test.transactions(ctx).first { $0.merchant == "Dishoom" && $0.isTax })
        #expect(ShoeboxReceiptModel(dishoom, index: 1, of: 23, taxYear: 2026, lang: "zh-Hans").sub == "吃饭 · 和客户吃饭")   // 夹具种了报税备注
    }

    /// 小票页上方那一格金额：千分位、位数跟币种（和同一份 PDF 里的合计同一种写法）；不到一千的英镑一个字符不变。
    @Test func shoeboxReceiptPageAmountHasThousandsSeparators() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        let nandos = try #require(E6Test.transaction(MockupFixture.IDs.yesterdayNandos, ctx))
        let model = { (amount: Double, code: String) -> ShoeboxReceiptModel in
            nandos.amount = amount
            nandos.currencyCode = code
            return ShoeboxReceiptModel(nandos, index: 1, of: 1, taxYear: 2026, lang: "en")
        }
        #expect(model(24.5, "GBP").amount == "24.50")
        #expect(model(999.99, "GBP").amount == "999.99")
        #expect(model(1234.5, "GBP").amount == "1,234.50")
        #expect(model(3_430_000, "GBP").amount == "3,430,000.00")
        #expect(model(3_430_000, "KRW").amount == "3,430,000")
        #expect(model(85_000_000, "VND").amount == "85,000,000")
        #expect(model(1180, "JPY").amount == "1,180")
        #expect(model(-1234.5, "GBP").amount == "+1,234.50")
        #expect(model(3_430_000, "GBP").total.1 == "£3,430,000.00", "合计本来就带千分位，两处同一种")
    }

    @Test func shoeboxPDFHasACoverAndOnePagePerReceipt() async throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        let url = try await ExportEngine.shoeboxPDF(taxYear: 2026, withPhotos: false, context: ctx)
        #expect(url.lastPathComponent == "2026-shoebox.pdf")
        let doc = try #require(PDFDocument(url: url))
        #expect(doc.pageCount == 1 + 23)

        // 附照片：有照片的那张照样一页
        let dir = E6Test.tempDirectory("photos")
        PhotoStore.directoryOverride = dir
        defer { PhotoStore.directoryOverride = nil; try? FileManager.default.removeItem(at: dir) }
        let nandos = try #require(E6Test.transaction(MockupFixture.IDs.yesterdayNandos, ctx))
        nandos.photoFileName = try PhotoStore.save(E6Test.solidImage(.orange, size: CGSize(width: 300, height: 400)))
        try ctx.save()
        let withPhotos = try await ExportEngine.shoeboxPDF(taxYear: 2026, withPhotos: true, context: ctx)
        #expect(PDFDocument(url: withPhotos)?.pageCount == 1 + 23)
        let size = (try? FileManager.default.attributesOfItem(atPath: withPhotos.path)[.size] as? Int) ?? 0
        #expect(size > 0)
    }

    // MARK: - 照片 / 导入

    @Test func photoStoreRoundTripAndRejectsPaths() throws {
        let dir = E6Test.tempDirectory("photostore")
        PhotoStore.directoryOverride = dir
        defer { PhotoStore.directoryOverride = nil; try? FileManager.default.removeItem(at: dir) }
        let name = try PhotoStore.save(E6Test.solidImage(.red))
        #expect(name.hasSuffix(".jpg"))
        #expect(PhotoStore.exists(name))
        #expect(PhotoStore.load(name) != nil)
        #expect(PhotoStore.load("../\(name)") == nil)
        #expect(PhotoStore.url(for: "a/b.jpg") == nil)
        #expect(PhotoStore.load("missing.jpg") == nil)
        PhotoStore.delete(name)
        #expect(!PhotoStore.exists(name))
        #expect(throws: PhotoStore.Failure.notEncodable) { try PhotoStore.save(UIImage()) }
    }

    @Test func importEngineSortsFailuresIntoPlainWords() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        let csv = ExportEngine.csv(Array(E6Test.transactions(ctx).prefix(1)))
        #expect(throws: ImportEngine.Failure.csvNotSupported) { try ImportEngine.preview(csv) }
        #expect(throws: ImportEngine.Failure.notV7Backup) { try ImportEngine.preview(Data("hello".utf8)) }
        #expect(ImportEngine.canRetryPick(.csvNotSupported))
        #expect(!ImportEngine.canRetryPick(.saveFailed))
        #expect(ImportEngine.message(for: .notV7Backup, lang: "zh-Hans") == "这不是 Smart Tally 的备份。")     // 题 430-A：不再带「1.0 的备份导不进来」
        #expect(ImportEngine.message(for: .notV7Backup, lang: "en") == "That isn't a Smart Tally backup.")

        // 走文件：写进 tmp 再读回来恢复
        let data = try ExportEngine.backupJSON(context: ctx)
        let url = try ExportEngine.writeTemp(data, name: ExportEngine.backupFileName())
        #expect(url.lastPathComponent.hasPrefix("SmartTally-v7-"))
        let counts = try ImportEngine.importBackup(from: url, context: ctx)
        #expect(counts.transactions == E6Test.transactions(ctx).count)
        #expect(ImportEngine.successMessage(counts, lang: "en").hasPrefix("Imported " + StreetDates.plural(counts.transactions, "receipt") + " and "))   // 183-A：千分位 + 单复数
    }
}

// MARK: - 照抄 1.0 的备份头（只看 `format` / `version` / `exportedAt` / `settings` 这几格）

/// 照抄自 1.0 的 `smart-tally-1.0/finance/V7/Domain/Engines/ExportEngine+Backup.swift` 里 `ExportEngine.BackupSettings`：
/// 九格全是可选，`soundOn` 还在。（2026-12-05 对着 1.0 的树核过：字段、可选性、`Codable, Equatable` 都一样。）
private struct Backup10Settings: Codable, Equatable {
    var homeCurrency: String?
    var billingDay: Int?
    var firstOpenAt: Date?
    var onboardingCompletedAt: Date?
    var closeReminderOn: Bool?
    var boardWeeklyRefreshOn: Bool?
    var soundOn: Bool?
    var locationOnReceipts: Bool?
    var lateEntryStamps: Bool?
}

/// 1.0 的 `ExportEngine.Backup` 顶上和设置有关的四格（同一个文件）；表数组 1.1 没动，这里不抄。
private struct Backup10Header: Decodable {
    var format: String
    var version: Int
    var exportedAt: Date
    var settings: Backup10Settings?
}
