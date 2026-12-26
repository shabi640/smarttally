//
//  StreetSchemaTests.swift
//  financeTests · v7 数据层（P0-C1）—— 库、九张新表、四张表的新字段、LedgerEntryKind、默认店、ShopNaming
//

import Testing
import Foundation
import SwiftData
@testable import finance

extension StreetDomainTests {

@Suite("StreetSchemaV1 与模型")
struct SchemaTests {

    @Test func schemaHasThirteenEntities() throws {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let names = Set(schema.entities.map(\.name))
        let expected: Set<String> = ["Transaction", "TransactionCategory", "CategoryRule", "RecurringTemplate",
                                     "Award", "DayClose", "MonthStatement", "PowerPlan", "BulletinTask",
                                     "StreetItemState", "ChangeRecord", "VaultGoal", "WarrantyItem"]
        #expect(names == expected)
        #expect(StreetSchemaV1.versionIdentifier == Schema.Version(1, 0, 0))
        #expect(StreetStoreLocation.storeFileName == "street.store")
        #expect(StreetStoreLocation.storeURL().lastPathComponent == "street.store")
    }

    @Test func nineNewTablesInsertAndFetch() throws {
        let (container, ctx) = try V7Test.store()
        _ = container
        let now = V7Test.date(2026, 11, 24, 9, 41)
        ctx.insert(Award(kind: .noteStamp, earnedAt: now))
        ctx.insert(DayClose(dayKey: "2026-11-22", closedAt: now, receiptCount: 3,
                            totals: [CurrencyTotal(currency: "GBP", total: 31)]))
        ctx.insert(MonthStatement(periodKey: "2026-10", currencyCode: "GBP", periodStart: now, periodEnd: now))
        ctx.insert(PowerPlan(periodKey: "2026-11", currencyCode: "GBP", amount: 1200, setAt: now))
        ctx.insert(BulletinTask(weekKey: "2026-W48", templateKey: "noteReceipts", titleZh: "给 10 张小票写一句",
                                titleEn: "Add a note to 10 receipts", goal: 10, progress: 6, createdAt: now))
        ctx.insert(StreetItemState(itemID: "lights", litSegments: 2, slot: StreetSlot.sky.rawValue, updatedAt: now))
        ctx.insert(ChangeRecord(at: now, actor: ChangeActor.me.rawValue, kind: ChangeKind.closeDay.rawValue,
                                titleZh: "收摊", titleEn: "Closed up"))
        ctx.insert(VaultGoal(name: "应急", target: 3000, currencyCode: "GBP", createdAt: now))
        ctx.insert(WarrantyItem(name: "洗衣机", boughtOn: now, until: now, createdAt: now))
        try ctx.save()
        #expect(try ctx.fetchCount(FetchDescriptor<Award>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<DayClose>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<MonthStatement>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<PowerPlan>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<BulletinTask>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<StreetItemState>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<ChangeRecord>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<VaultGoal>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<WarrantyItem>()) == 1)
        let award = try #require(try ctx.fetch(FetchDescriptor<Award>()).first)
        #expect(award.awardKind == .noteStamp)
        #expect(award.dayKey == "2026-11-24")
        #expect(award.countsAsStamp)
        #expect(!award.countsAsSeal)
    }

    @Test func uniqueConstraintsUpsert() throws {
        let (container, ctx) = try V7Test.store()
        _ = container
        ctx.insert(DayClose(dayKey: "2026-11-22", receiptCount: 1))
        try ctx.save()
        ctx.insert(DayClose(dayKey: "2026-11-22", receiptCount: 3))
        try ctx.save()
        let closes = try ctx.fetch(FetchDescriptor<DayClose>())
        #expect(closes.count == 1)
        #expect(closes.first?.receiptCount == 3)

        ctx.insert(StreetItemState(itemID: "bench", litSegments: 0))
        try ctx.save()
        ctx.insert(StreetItemState(itemID: "bench", litSegments: 4))
        try ctx.save()
        let items = try ctx.fetch(FetchDescriptor<StreetItemState>())
        #expect(items.count == 1)
        #expect(items.first?.litSegments == 4)
    }

    @Test func jsonFieldsRoundTrip() throws {
        let close = DayClose(dayKey: "2026-11-24", totals: [CurrencyTotal(currency: "GBP", total: 49.5)])
        #expect(close.totalsJSON == #"[{"currency":"GBP","total":49.5}]"#)
        close.totals = [CurrencyTotal(currency: "JPY", total: 12480), CurrencyTotal(currency: "GBP", total: 4.6)]
        #expect(close.totals.count == 2)
        #expect(close.totals.first?.currency == "JPY")
        close.totalsJSON = "not json"
        #expect(close.totals.isEmpty)

        let s = MonthStatement(periodKey: "2026-10", currencyCode: "GBP", periodStart: .now, periodEnd: .now,
                               lines: [MonthStatement.Line(shop: "Coffee", count: 9, total: 42),
                                       MonthStatement.Line(shop: "Food", count: 12, total: 388)])
        #expect(s.lines.map(\.shop) == ["Food", "Coffee"])
        #expect(s.linesJSON.contains(#""shop":"Food""#))

        let ids = [UUID(), UUID()]
        let r = ChangeRecord(actor: "me", kind: "addReceipt", titleZh: "a", titleEn: "a", entityIDs: ids)
        #expect(r.entityIDs == ids)
        #expect(r.awardIDs.isEmpty)
        #expect(r.awardIDsJSON == nil)
        r.awardIDs = [ids[0]]
        #expect(r.awardIDs == [ids[0]])
    }

    @Test func transactionDerivedProperties() throws {
        let day = V7Test.date(2026, 11, 23, 12, 30)
        let late = Transaction(amount: 24.5, merchant: "Nando's", date: day, category: "Food",
                               createdAt: V7Test.date(2026, 11, 24, 9, 12),
                               entryKind: nil, splitTag: Transaction.sharedSplitTag, taxTag: Transaction.taxRelevantTag)
        #expect(late.isLateEntry)
        #expect(late.isAA)
        #expect(late.isTax)
        #expect(!late.isRefund)
        #expect(!late.isClaim)
        #expect(late.kind == nil)
        #expect(late.dayKey == "2026-11-23")
        #expect(!late.isOnline)
        #expect(late.source == nil)

        let sameDay = Transaction(amount: -35, merchant: "Zara", date: day, createdAt: V7Test.date(2026, 11, 23, 21, 2))
        #expect(!sameDay.isLateEntry)
        #expect(sameDay.isRefund)

        let claim = Transaction(amount: 38, merchant: "Uber", date: day, entryKind: LedgerEntryKind.reimbursable.rawValue)
        #expect(claim.isClaim)
        #expect(claim.kind == .reimbursable)
    }

    @Test func entryKindIncomeAndV7SpendingRule() {
        #expect(LedgerEntryKind(rawValue: "income") == .income)
        #expect(!LedgerEntryKind.income.countsTowardSpending)
        #expect(!LedgerEntryKind.counts("income"))
        // v7：钱庄里的都不算花掉；只有普通小票（nil）与不认识的串计入。
        for kind in LedgerEntryKind.allCases { #expect(!kind.countsTowardSpending) }
        #expect(LedgerEntryKind.counts(nil))
        #expect(LedgerEntryKind.counts("somethingNew"))
        #expect(LedgerEntryKind.normalized("  income ") == "income")
        #expect(RecurringTemplate.selectableKinds == [.income])
        #expect(LedgerQueryKind.fromStored("income") == nil)
    }

    @Test func seedDefaultShops() throws {
        let (container, ctx) = try V7Test.store()
        _ = container
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: ctx, language: "zh-Hans")
        let shops = try ctx.fetch(FetchDescriptor<TransactionCategory>(sortBy: [SortDescriptor(\.sortOrder)]))
        #expect(shops.count == 9)
        #expect(shops.map(\.name) == ["Coffee", "Food", "Grocery", "Travel", "Shopping", "Fun", "Home", "Subs", "Other"])
        #expect(shops.map { $0.systemKey ?? "" } == ["coffee", "eat", "daily", "go", "buy", "play", "home", "sub", "other"])
        #expect(shops.map(\.iconName) == ["cup", "dining", "groceries", "transport", "shopping",
                                          "entertainment", "bills", "subscriptions", "unfiled"])
        #expect(shops.map(\.sortOrder) == Array(0...8))
        #expect(shops.allSatisfy { !$0.isUserCreated && !$0.isClosed && $0.monthlyLimit == nil })
        #expect(TransactionManager.defaultCategoryNames(language: "fr") == DefaultShops.canonicalNames)
        // 不是空表就不再播种。
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: ctx, language: "en")
        #expect(try ctx.fetchCount(FetchDescriptor<TransactionCategory>()) == 9)
    }

    @Test func createCategoryMarksUserShopAtStreetEnd() throws {
        let (container, ctx) = try V7Test.store()
        _ = container
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: ctx)
        let manager = TransactionManager(context: ctx)
        let name = try manager.createCategory(named: "  健身 ")
        #expect(name == "健身")
        let rows = try ctx.fetch(FetchDescriptor<TransactionCategory>())
        let gym = try #require(rows.first { $0.name == "健身" })
        #expect(gym.isUserCreated)
        #expect(gym.systemKey == nil)
        #expect(gym.sortOrder == 9)
        #expect(try manager.createCategory(named: "健身") == nil)
    }

    @Test func shopNamingDisplayAndResolve() throws {
        let (container, ctx) = try V7Test.store()
        _ = container
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: ctx)
        ctx.insert(TransactionCategory(name: "健身", iconName: "gym", sortOrder: 9, isUserCreated: true))
        try ctx.save()
        let rows = try ctx.fetch(FetchDescriptor<TransactionCategory>())
        let coffee = try #require(rows.first { $0.systemKey == "coffee" })
        #expect(ShopNaming.displayName(coffee, lang: "zh-Hans") == "咖啡")
        #expect(ShopNaming.displayName(coffee, lang: "en") == "Coffee")
        #expect(ShopNaming.displayName(canonical: "Grocery", lang: "zh-Hans") == "日用")
        #expect(ShopNaming.displayName(canonical: "Grocery", lang: "en") == "Grocery")
        #expect(ShopNaming.displayName(canonical: "健身", lang: "en") == "健身")
        #expect(ShopNaming.displayName(canonical: DefaultShops.bankCategoryName, lang: "zh-Hans") == "钱庄")
        #expect(ShopNaming.resolve("咖啡", context: ctx)?.systemKey == "coffee")
        #expect(ShopNaming.resolve("咖啡铺", context: ctx)?.systemKey == "coffee")
        #expect(ShopNaming.resolve("  coffee ", context: ctx)?.systemKey == "coffee")
        #expect(ShopNaming.resolve("FOOD", context: ctx)?.systemKey == "eat")
        #expect(ShopNaming.resolve("买买", context: ctx)?.systemKey == "buy")
        #expect(ShopNaming.resolve("健身", context: ctx)?.name == "健身")
        #expect(ShopNaming.resolve("健身铺", context: ctx)?.name == "健身")
        #expect(ShopNaming.resolve("Uncategorized", context: ctx)?.systemKey == "other")
        #expect(ShopNaming.resolve("不存在的店", context: ctx) == nil)
        #expect(ShopNaming.resolve("   ", context: ctx) == nil)
        #expect(DefaultShops.all.count == 9)
        #expect(Set(DefaultShops.all.map(\.systemKey)).count == 9)
    }
}
}
