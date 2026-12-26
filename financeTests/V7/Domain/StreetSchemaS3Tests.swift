//
//  StreetSchemaS3Tests.swift
//  financeTests · v7 数据层 —— 第三轮 S3（2026-11-12）：`Transaction` 直接在 `StreetSchemaV1` 里加了 `splitTotal` / `splitPeople`
//  （别人付的 AA 的一共 / 几个人），旧库要能开。
//
//  做法照 `StreetSchemaR3Tests`：按加这两格之前的模型（`PreS3StreetSchema`：`Transaction` 冻结成嵌套副本，少这两格；其余 12 张表就是今天的）
//  在临时目录建一份盘上的 street.store、写几行 → 关掉 → 用今天的 `StreetSchemaV1`（`SharedModelContainer.makeContainer`）打开同一个文件：
//  行都在、别的格原样、两格新字段是 nil；新字段写得进、存得住。版本号两边都是 1.0.0（库还没上架，总控裁定：直接加字段，不建 V2 / 迁移计划）。
//  挂在 `StreetDomainTests`（`.serialized, .v7Serial`）下面。跑法：`bash scripts/v7/test.sh financeTests/StreetDomainTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 加这两格之前（集成头 fba71736）的 v1 库形状：`Transaction` 少 `splitTotal` / `splitPeople`，其余 12 张表与今天相同。
enum PreS3StreetSchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] {
        [Transaction.self, TransactionCategory.self, CategoryRule.self, RecurringTemplate.self,
         Award.self, DayClose.self, MonthStatement.self, PowerPlan.self, BulletinTask.self,
         StreetItemState.self, ChangeRecord.self, VaultGoal.self, WarrantyItem.self]
    }

    /// 冻结副本：属性名、类型、默认值逐个照 fba71736 的 `finance/Transaction.swift`（R3 之后的那一版：含 `billID` / `taxNote`）。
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
        var billID: UUID? = nil
        var taxNote: String? = nil

        init(id: UUID, amount: Double, merchant: String, date: Date, category: String, note: String? = nil,
             entryKind: String? = nil, project: String? = nil, splitTag: String? = nil, splitSourceID: UUID? = nil,
             source: String? = nil, taxNote: String? = nil) {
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
            self.entryKind = entryKind
            self.settledAt = nil
            self.accountName = nil
            self.project = project
            self.quantity = nil
            self.unit = nil
            self.splitTag = splitTag
            self.taxTag = nil
            self.warrantyUntil = nil
            self.splitSourceID = splitSourceID
            self.isOnline = false
            self.photoFileName = nil
            self.serialNumber = nil
            self.vaultGoalID = nil
            self.source = source
            self.billID = nil
            self.taxNote = taxNote
        }
    }
}

extension StreetDomainTests {

@Suite("S3：Transaction 加 splitTotal / splitPeople，旧库照样开")
struct StreetSchemaS3Tests {

    @Test func preS3StoreOpensWithTodaysSchema() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("s3-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent(StreetStoreLocation.storeFileName)
        let mineID = UUID(), debtID = UUID(), plainID = UUID()
        let t0 = V7Test.date(2026, 11, 22, 19, 40), t1 = V7Test.date(2026, 11, 23, 12, 30)

        // ① 加这两格之前的模型建库：一张别人付的 AA（我的那份 + 一张我欠的欠条）、一张带报税备注和「项目」的普通小票。
        do {
            let container = try SharedModelContainer.makeContainer(schema: Schema(versionedSchema: PreS3StreetSchema.self),
                                                                   storeURL: url)
            let ctx = ModelContext(container)
            ctx.insert(PreS3StreetSchema.Transaction(id: mineID, amount: 24, merchant: "Nando's", date: t0, category: "Food",
                                                     note: "和同事", splitTag: "shared", source: "keeper"))
            ctx.insert(PreS3StreetSchema.Transaction(id: debtID, amount: -24, merchant: "小李", date: t0, category: "Bank",
                                                     note: "Nando's · 4 人 AA", entryKind: "loanOut", splitSourceID: mineID,
                                                     source: "keeper"))
            ctx.insert(PreS3StreetSchema.Transaction(id: plainID, amount: 12.5, merchant: "Pret", date: t1, category: "Food",
                                                     project: "东京之行", source: "manual", taxNote: "和客户吃饭"))
            try ctx.save()
        }
        #expect(FileManager.default.fileExists(atPath: url.path))

        // ② 今天的 V1 打开同一个文件（轻量迁移）：行都在、别的格原样、两格新字段是 nil；那张照「只知道我的那份」读；写得进去。
        do {
            let container = try SharedModelContainer.makeContainer(storeURL: url)
            let ctx = ModelContext(container)
            let rows = try ctx.fetch(FetchDescriptor<Transaction>())
            #expect(Set(rows.map(\.id)) == [mineID, debtID, plainID])
            #expect(rows.allSatisfy { $0.splitTotal == nil && $0.splitPeople == nil })
            let mine = try #require(rows.first { $0.id == mineID })
            let debt = try #require(rows.first { $0.id == debtID })
            let plain = try #require(rows.first { $0.id == plainID })
            #expect(mine.amount == 24)
            #expect(mine.note == "和同事")
            #expect(mine.splitTag == "shared")
            #expect(mine.createdAt == t0)
            #expect(debt.amount == -24)
            #expect(debt.entryKind == "loanOut")
            #expect(debt.splitSourceID == mineID)
            #expect(debt.note == "Nando's · 4 人 AA")
            #expect(plain.project == "东京之行")               // 「项目」那一格还是它自己的，没人借
            #expect(plain.taxNote == "和客户吃饭")
            #expect(plain.amount == 12.5)
            let share = try #require(IOUEngine.owedShare(of: mineID, context: ctx))
            #expect(share.payer == "小李")
            #expect(share.facts == nil)                       // 旧行没有一共 / 人数
            OwedShareFacts.write(OwedShareFacts(total: 96, people: 4), to: mine)
            try ctx.save()
        }

        // ③ 再开一次：新写的两格存住了，别的格还是原来的。
        do {
            let container = try SharedModelContainer.makeContainer(storeURL: url)
            let ctx = ModelContext(container)
            let rows = try ctx.fetch(FetchDescriptor<Transaction>())
            #expect(rows.count == 3)
            let mine = try #require(rows.first { $0.id == mineID })
            #expect(mine.splitTotal == 96)
            #expect(mine.splitPeople == 4)
            #expect(mine.note == "和同事")
            #expect(mine.project == nil)
            #expect(IOUEngine.owedShare(of: mineID, context: ctx)?.facts == OwedShareFacts(total: 96, people: 4))
            #expect(rows.first { $0.id == plainID }?.project == "东京之行")
            #expect(rows.filter { $0.id != mineID }.allSatisfy { $0.splitTotal == nil && $0.splitPeople == nil })
        }
    }
}

}
