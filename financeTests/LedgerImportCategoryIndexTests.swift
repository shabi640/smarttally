//
//  LedgerImportCategoryIndexTests.swift
//  financeTests
//
//  钉住导入 O(N) 化（2026-08，20k 实测轮）之后**必须原样保住**的分类折叠语义。
//
//  importSnapshot 原来每行交易走 canonicalCategoryName（全表 fetch）+
//  ensureCategoryExists（再 fetch + fetchCount）—— 在带上万 pending inserts 的
//  context 上每行两三趟 fetch，是 20k 恢复 8.7 分钟的 O(N²) 根。现在分类索引在
//  循环外一次建成、循环内查字典。这些用例钉的是字典必须承接的两个旧不变量：
//
//  · 同一份文件里的大小写变体只建**一行**分类 —— 原来靠「fetch 看得见
//    pending inserts」保证，现在靠「新建分类立即回写进索引」。
//  · categories 词表 / 交易 / 规则 / 模板四路共用同一个折叠口径，
//    先来的拼写赢（与 canonicalCategoryName 的 first(where:) 同语义）。
//
//  （与既有 LedgerImportTests 互补：那边钉「对**库里已有**分类折叠」，
//   这边钉「对**本次导入刚建**的分类折叠」—— 后者正是字典化最容易弄丢的一半。）
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 内存容器 + 当前 schema。每次调用都是一个全新的「空库」。
@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

private func entry(_ merchant: String, category: String,
                   amount: Double = 5.00) -> LedgerSnapshot.Entry {
    .init(id: UUID(), amount: amount, currencyCode: "GBP", merchant: merchant,
          date: Date(), category: category, createdAt: Date(),
          latitude: nil, longitude: nil, locationName: nil, cardName: nil)
}

@MainActor
struct LedgerImportCategoryIndexTests {

    @Test("同一份文件里的 food/Food/FOOD 只建一行分类，先来的拼写赢，规则也折到同一行")
    func caseVariantsInsideOneFileInsertOnlyOneCategoryRow() throws {
        let target = try makeManager()
        let snapshot = LedgerSnapshot(
            exportedAt: Date(),
            transactions: [
                entry("A", category: "food"),   // 第一笔建行，拼写就此钉死
                entry("B", category: "Food"),   // 变体必须折回 "food"，不再建行
                entry("C", category: "FOOD"),
            ],
            categories: [],
            rules: [.init(merchantKeyword: "Greggs", category: "fOOd")],
            templates: [])

        let result = try target.importSnapshot(snapshot)
        #expect(result.transactionsAdded == 3)
        #expect(result.rulesAdded == 1)

        // 只有一行分类，拼写是先来的 "food"。
        #expect(target.getAllCategoryNames() == ["food"])
        let restored = try target.context.fetch(FetchDescriptor<Transaction>())
        #expect(Set(restored.map(\.category)) == ["food"])
        // 规则的分类同样折进那一行。
        #expect(target.allRules().first?.category == "food")
    }

    @Test("categories 词表先播种 —— 后面的交易变体折回词表拼写，不建第二行")
    func categoriesListSeedsTheSpellingBeforeRows() throws {
        let target = try makeManager()
        let snapshot = LedgerSnapshot(
            exportedAt: Date(),
            transactions: [entry("A", category: "FOOD")],
            categories: ["Food"],   // 词表先行（importSnapshot 的第 0 步）
            rules: [], templates: [])

        _ = try target.importSnapshot(snapshot)

        #expect(target.getAllCategoryNames() == ["Food"])
        let restored = try #require(try target.context.fetch(FetchDescriptor<Transaction>()).first)
        #expect(restored.category == "Food")
    }

    @Test("模板的分类只折叠不建行 —— 折到本机已有拼写，分类表一行不多")
    func templateCategoriesFoldWithoutCreatingRows() throws {
        let target = try makeManager()
        // 本机先有 "订阅"（经正常记账路径建行）。
        _ = try target.save(amount: 9.99, currency: "GBP", merchant: "Netflix", category: "订阅")

        let snapshot = LedgerSnapshot(
            exportedAt: Date(), transactions: [], categories: [],
            rules: [],
            templates: [.init(id: UUID(), merchant: "Spotify", amount: 5.99, currency: "GBP",
                              categoryName: " 订阅 ",   // 带空白的变体：折叠含 trim
                              period: RecurringTemplate.periodMonthly,
                              nextDueDate: Date(), isActive: true)])
        let result = try target.importSnapshot(snapshot)
        #expect(result.templatesAdded == 1)

        // 折到已有拼写；分类表没有为模板多建任何行（既有 round-trip 测试同款口径）。
        #expect(try #require(target.allTemplates().first).categoryName == "订阅")
        #expect(target.getAllCategoryNames() == ["订阅"])
    }
}
