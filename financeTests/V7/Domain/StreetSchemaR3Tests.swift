//
//  StreetSchemaR3Tests.swift
//  financeTests · v7 数据层 —— R3（2026-11-09 修轮）：`Transaction` 直接在 `StreetSchemaV1` 里加了 `billID` / `taxNote`，
//  旧库要能开。
//
//  做法：按 R3 之前的模型（`PreR3StreetSchema`：`Transaction` 冻结成嵌套副本，少这两格；其余 12 张表就是今天的）
//  在临时目录建一份盘上的 street.store、写几行 → 关掉 → 用今天的 `StreetSchemaV1`（`SharedModelContainer.makeContainer`）
//  打开同一个文件：行都在、字段原样、两格新字段是 nil；新字段写得进、存得住。版本号两边都是 1.0.0（库还没上架，
//  总控简报：直接加字段，不建 V2 / 迁移计划）。挂在 `StreetDomainTests`（`.serialized, .v7Serial`）下面。
//  跑法：`bash scripts/v7/test.sh financeTests/StreetDomainTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// R3 之前（集成头 60efa5f8）的 v1 库形状：`Transaction` 少 `billID` / `taxNote` 两格，其余 12 张表与今天相同。
enum PreR3StreetSchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] {
        [Transaction.self, TransactionCategory.self, CategoryRule.self, RecurringTemplate.self,
         Award.self, DayClose.self, MonthStatement.self, PowerPlan.self, BulletinTask.self,
         StreetItemState.self, ChangeRecord.self, VaultGoal.self, WarrantyItem.self]
    }

    /// 冻结副本：属性名、类型、默认值逐个照 60efa5f8 的 `finance/Transaction.swift`（27 个存储属性；
    /// 模拟器上 R3 之前那份 street.store 的 ZTRANSACTION 也正是这 27 列，见 R3-NOTES）。
    @Model final class Transaction {
        var id: UUID
        var amount: Double
        var currencyCode: String
        var merchant: String
        var date: Date
        var category: String
        var createdAt: Date = Date.distantPast
        var latitude: Double?
        var longitude: Double?
        var locationName: String?
        var cardName: String?
        var note: String?
        var entryKind: String?
        var settledAt: Date?
        var accountName: String?
        var project: String?
        var quantity: Double?
        var unit: String?
        var splitTag: String?
        var taxTag: String?
        var warrantyUntil: Date?
        var splitSourceID: UUID?
        var isOnline: Bool = false
        var photoFileName: String? = nil
        var serialNumber: String? = nil
        var vaultGoalID: UUID? = nil
        var source: String? = nil

        init(id: UUID, amount: Double, merchant: String, date: Date, category: String,
             note: String? = nil, taxTag: String? = nil, source: String? = nil) {
            self.id = id
            self.amount = amount
            self.currencyCode = "GBP"
            self.merchant = merchant
            self.date = date
            self.category = category
            self.createdAt = date
            self.latitude = nil
            self.longitude = nil
            self.locationName = nil
            self.cardName = nil
            self.note = note
            self.entryKind = nil
            self.settledAt = nil
            self.accountName = nil
            self.project = nil
            self.quantity = nil
            self.unit = nil
            self.splitTag = nil
            self.taxTag = taxTag
            self.warrantyUntil = nil
            self.splitSourceID = nil
            self.isOnline = false
            self.photoFileName = nil
            self.serialNumber = nil
            self.vaultGoalID = nil
            self.source = source
        }
    }
}

extension StreetDomainTests {

@Suite("R3：Transaction 加 billID / taxNote，旧库照样开")
struct StreetSchemaR3Tests {

    @Test func preR3StoreOpensWithTodaysSchema() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("r3-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent(StreetStoreLocation.storeFileName)
        let rentID = UUID(), nandosID = UUID()
        let t0 = V7Test.date(2026, 11, 6, 6, 0), t1 = V7Test.date(2026, 11, 23, 12, 30)
        var templateID: UUID?

        // ① R3 之前的模型建库：一张账单打的小票、一张贴了税写了备注的、一条模板。
        do {
            let container = try SharedModelContainer.makeContainer(schema: Schema(versionedSchema: PreR3StreetSchema.self),
                                                                   storeURL: url)
            let ctx = ModelContext(container)
            ctx.insert(PreR3StreetSchema.Transaction(id: rentID, amount: 1200, merchant: "房租", date: t0,
                                                     category: "Home", source: "bill"))
            ctx.insert(PreR3StreetSchema.Transaction(id: nandosID, amount: 24.5, merchant: "Nando's", date: t1,
                                                     category: "Food", note: "和同事", taxTag: "tax", source: "keeper"))
            let template = RecurringTemplate(merchant: "房租", amount: 1200, currency: "GBP", period: "monthly", nextDueDate: t0)
            ctx.insert(template)
            templateID = template.id
            try ctx.save()
        }
        #expect(FileManager.default.fileExists(atPath: url.path))

        // ② 今天的 V1 打开同一个文件（轻量迁移）：行都在、字段原样、两格新字段是 nil；写得进去。
        do {
            let container = try SharedModelContainer.makeContainer(storeURL: url)
            let ctx = ModelContext(container)
            let rows = try ctx.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date)]))
            #expect(rows.map(\.id) == [rentID, nandosID])
            #expect(rows.allSatisfy { $0.billID == nil && $0.taxNote == nil })
            let rent = try #require(rows.first)
            let nandos = try #require(rows.last)
            #expect(rent.source == "bill")
            #expect(rent.amount == 1200)
            #expect(nandos.note == "和同事")
            #expect(nandos.taxTag == "tax")
            #expect(nandos.createdAt == t1)
            #expect(try ctx.fetch(FetchDescriptor<RecurringTemplate>()).map(\.id) == [templateID].compactMap { $0 })
            rent.billID = templateID
            nandos.taxNote = "和客户吃饭"
            try ctx.save()
        }

        // ③ 再开一次：新写的两格存住了，小票备注还是原来那句。
        do {
            let container = try SharedModelContainer.makeContainer(storeURL: url)
            let ctx = ModelContext(container)
            let rows = try ctx.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date)]))
            #expect(rows.count == 2)
            #expect(rows.first?.billID == templateID)
            #expect(rows.last?.taxNote == "和客户吃饭")
            #expect(rows.last?.note == "和同事")
        }
    }

    /// 跑单测的宿主就是 App 本身（`test.sh` 不带 `-v7Fixture`）：一启动就用今天的 V1 打开模拟器上那份盘上的 street.store
    /// —— 共享模拟器上那份是 R3 之前的构建建的。打开失败会退内存库、`isDegraded` = true（写入口全拒），这里就红。
    @Test func hostAppOpenedItsOnDiskStore() {
        #expect(!SharedModelContainer.shared.isMockupFixture)
        #expect(SharedModelContainer.shared.storeURL != nil)
        #expect(!SharedModelContainer.shared.isDegraded)
    }
}

}
