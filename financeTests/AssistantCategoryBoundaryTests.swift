import Foundation
import SwiftData
import Testing
@testable import finance

struct AssistantCategoryBoundaryTests {
    @Test("Siri 分类点名：整词与完整词组，不接受另一个词里的子串")
    func categoryMustBeNamedByTheUser() {
        let categories = ["Art", "Transport", "Food", "Food shopping", "咖啡", "咖啡外带"]
        #expect(AssistantThreadRules.longestCategory(in: "Starbucks 4.50", from: categories) == nil)
        #expect(AssistantThreadRules.longestCategory(in: "cart 4.50", from: categories) == nil)
        #expect(AssistantThreadRules.longestCategory(in: "transportation 4.50", from: categories) == nil)
        #expect(AssistantThreadRules.longestCategory(in: "foodie lunch 4.50", from: categories) == nil)
        #expect(AssistantThreadRules.longestCategory(in: "Art, 4.50", from: categories) == "Art")
        #expect(AssistantThreadRules.longestCategory(in: "FOOD SHOPPING 12.50", from: categories) == "Food shopping")
        #expect(AssistantThreadRules.longestCategory(in: "咖啡外带 32", from: categories) == "咖啡外带")
        #expect(AssistantThreadRules.longestCategory(in: "早餐 32", from: ["咖啡"]) == nil)
    }

    @Test("猜中短分类不等于用户点名；Siri 必须认全量分类里的最长名字")
    func guessedCategoryMustEqualTheNamedCategory() {
        let categories = ["Art", "Food", "Food shopping", "咖啡", "咖啡外带"]
        #expect(!AssistantThreadRules.categoryIsExplicit("Art", in: "Starbucks 4.50", categories: categories))
        #expect(!AssistantThreadRules.categoryIsExplicit("Food", in: "Food shopping 12.50", categories: categories))
        #expect(!AssistantThreadRules.categoryIsExplicit("咖啡", in: "咖啡外带 32", categories: categories))
        #expect(AssistantThreadRules.categoryIsExplicit("Food shopping", in: "FOOD SHOPPING 12.50", categories: categories))
        #expect(AssistantThreadRules.categoryIsExplicit("咖啡外带", in: "咖啡外带 32", categories: categories))
        #expect(!AssistantThreadRules.categoryIsExplicit(nil, in: "Art 4.50", categories: categories))
    }

    @Test("商户名里同词的分类不算点名；剩余原话另有分类时才明确")
    func merchantWordsCannotBecomeAnExplicitCategory() {
        #expect(!AssistantThreadRules.categoryIsExplicit("Art", in: "Art Café 4.50",
                    categories: ["Art"], merchant: "Art Café"))
        let bridged = NSString(string: "交通银行 32") as String
        #expect(!AssistantThreadRules.categoryIsExplicit("交通", in: bridged,
                    categories: ["交通", "银行"], merchant: "交通银行"))
        #expect(AssistantThreadRules.categoryIsExplicit("Art", in: "category Art at Art Café 4.50",
                    categories: ["Art"], merchant: "Art Café"))
        #expect(AssistantThreadRules.categoryIsExplicit("交通", in: "交通 交通银行 32",
                    categories: ["交通", "银行"], merchant: "交通银行"))
        #expect(!AssistantThreadRules.categoryIsExplicit("哈", in: NSString(string: "哈哈哈 32") as String,
                    categories: ["哈"], merchant: "哈哈"))
    }

    @MainActor
    @Test("60 秒内 Siri 重说：AI 猜测不改分类，用户点名才修改", arguments: [false, true])
    func repeatedSaveHonoursExplicitCategory(explicit: Bool) throws {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let domain = "AssistantCategoryBoundaryTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let manager = TransactionManager(context: context, defaults: defaults)
        let original = try manager.save(amount: 12.5, currency: "GBP", merchant: "Tesco",
                                        category: "Groceries").transaction
        context.insert(TransactionCategory(name: "Food shopping"))
        try context.save()
        let sentence = explicit ? "Food shopping Tesco 12.50" : "Tesco 12.50"
        let draft = TransactionDraft(amount: 12.5, currency: "GBP", merchant: "Tesco",
                                     categoryName: "Food shopping")
        let outcome = try TransactionSharedLogic.saveAndFinish(
            draft: draft, rule: .none, context: context, isAutoRecord: false,
            categoryIsExplicit: AssistantThreadRules.categoryIsExplicit(
                draft.categoryName, in: sentence, categories: manager.getAllCategoryNames(), merchant: draft.merchant))
        #expect(outcome.wasDuplicate)
        #expect(outcome.transaction.id == original.id)
        #expect(outcome.transaction.category == (explicit ? "Food shopping" : "Groceries"))
        #expect(try context.fetchCount(FetchDescriptor<Transaction>()) == 1)
    }
}
