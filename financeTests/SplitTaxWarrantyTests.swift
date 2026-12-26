//
//  SplitTaxWarrantyTests.swift
//  financeTests
//
//  钉住 V7 三列（splitTag / taxTag / warrantyUntil，R-AA 2026-08-19）的写入归一
//  与导出契约。迁移链的读者在 `DataLayerV2Tests.SchemaMigrationTests`（V6→V7），
//  这里管的是「迁完之后这三格怎么写、怎么出文件」。
//
//  ⚠️ UserDefaults 不涉；零 `import FoundationModels`（模型永不填这三格：`splitTag` / `taxTag`
//  在 `TransactionDraft` 里有格（B3-02 / B3-03），但只由代码侧判据从用户原句读出、模型侧 schema 里没有；
//  `warrantyUntil` 草稿里根本没有这一格）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

@MainActor
struct SplitTaxWarrantyTests {

    @Test("save()：三格走同一条 trim + 空串折 nil 的归一")
    func saveNormalizesTheThreeColumns() throws {
        let m = try makeManager()
        let a = try m.save(amount: 60, currency: "GBP", merchant: "Pizza",
                           date: Date(), category: "餐饮",
                           splitTag: " shared ", taxTag: "  ").transaction
        #expect(a.splitTag == "shared", "trim 后原样保住")
        #expect(a.taxTag == nil, "空串必须折成 nil —— 「没标过」在库里只有一种表示")
        #expect(a.warrantyUntil == nil)

        // 什么都不传 = 三格全 nil（存量行为零变化）。
        let b = try m.save(amount: 4, currency: "GBP", merchant: "Costa",
                           date: Date(), category: "餐饮").transaction
        #expect(b.splitTag == nil && b.taxTag == nil && b.warrantyUntil == nil)
    }

    @Test("三个单点 setter：开、关、只动自己那一格")
    func settersToggleExactlyOneColumn() throws {
        let m = try makeManager()
        let tx = try m.save(amount: 899, currency: "GBP", merchant: "Currys",
                            date: Date(), category: "购物", note: "耳机").transaction

        try m.setSplitTag(true, for: tx)
        #expect(tx.splitTag == Transaction.sharedSplitTag)
        try m.setTaxTag(true, for: tx)
        #expect(tx.taxTag == Transaction.taxRelevantTag)
        let until = Date().addingTimeInterval(730 * 86_400)
        try m.setWarranty(until: until, for: tx)
        #expect(tx.warrantyUntil == until)

        // 其余格一个字节没动。
        #expect(tx.amount == 899 && tx.merchant == "Currys" && tx.note == "耳机")

        // 关回去：nil 是真值。
        try m.setSplitTag(false, for: tx)
        try m.setTaxTag(false, for: tx)
        try m.setWarranty(until: nil, for: tx)
        #expect(tx.splitTag == nil && tx.taxTag == nil && tx.warrantyUntil == nil)
    }

    @Test("导出→导入闭环：三格原样活过来；不认识的 splitTag 值也原样保住")
    func exportImportRoundTripCarriesTheThreeColumns() throws {
        let source = try makeManager()
        let until = Calendar.current.date(from: DateComponents(year: 2028, month: 3, day: 1))!
        let tx = try source.save(amount: 60, currency: "GBP", merchant: "Pizza Night",
                                 date: Date(), category: "餐饮",
                                 splitTag: "trip-lisbon",   // 未来的分组名：值域刻意不校验
                                 taxTag: Transaction.taxRelevantTag,
                                 warrantyUntil: until).transaction
        _ = tx

        let snapshot = try LedgerExport.snapshot(context: source.context)
        // JSON 一圈（编码 → 解码），走真实的 Codable 路径。
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(LedgerSnapshot.self, from: data)
        #expect(decoded.formatVersion == 10)
        let entry = try #require(decoded.transactions.first)
        #expect(entry.splitTag == "trip-lisbon")
        #expect(entry.taxTag == "tax")
        #expect(entry.warrantyUntil != nil)

        let target = try makeManager()
        _ = try target.importSnapshot(decoded)
        let imported = try #require(try target.context.fetch(
            FetchDescriptor<Transaction>()).first)
        #expect(imported.splitTag == "trip-lisbon", "不认识的值原样保住（别替未来的自己删数据）")
        #expect(imported.taxTag == "tax")
        #expect(imported.warrantyUntil != nil)
    }

    @Test("CSV：三列在末尾、保修日期落成 yyyy-MM-dd、空值是空格子")
    func csvRendersTheThreeColumnsAtTheTail() throws {
        let utc = TimeZone(identifier: "UTC")!
        var cal = Calendar(identifier: .gregorian); cal.timeZone = utc
        let until = cal.date(from: DateComponents(year: 2028, month: 3, day: 1, hour: 12))!
        let row = LedgerCSV.Row(date: until, merchant: "Currys", amount: 899,
                                currencyCode: "GBP", category: "购物",
                                createdAt: until,
                                splitTag: "shared", taxTag: "tax", warrantyUntil: until)
        let fields = LedgerCSV.fields(of: row, timeZone: utc)
        #expect(fields.count == 18)
        #expect(fields[15] == "shared")
        #expect(fields[16] == "tax")
        #expect(fields[17] == "2028-03-01")

        let empty = LedgerCSV.fields(of: LedgerCSV.Row(
            date: until, merchant: "Costa", amount: 4, currencyCode: "GBP",
            category: "餐饮", createdAt: until), timeZone: utc)
        #expect(empty[15] == "" && empty[16] == "" && empty[17] == "")
    }
}
