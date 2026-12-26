import Foundation
import SwiftData
import Testing
@testable import finance

struct AssistantAmountSafetyTests {
    @Test("日期、店名、分类、人数、次数、折扣等数字不变成单笔金额或草稿金额")
    func nonAmountFieldsStayOutOfTheAmount() {
        let sentences = [
            "那笔日期改成 25", "那笔店名改成 7-11", "那笔分类改成 3", "人数改成 5",
            "次数改成 8", "数量改成 6", "期数改成 12", "备注改成 123", "币种改成 2",
            "那笔改成 8 折", "that entry should be 20 percent", "那笔应该是 3 天前",
            "la date devrait être 25", "das Datum sollte 25 sein", "la fecha debería ser 25",
            "a data deveria ser 25", "that entry's shop name should be 7-11",
        ]
        for text in sentences {
            #expect(AssistantAmountCorrectionRules.hasNonAmountMeaning(text), "\(text)")
            #expect(EntryEditRules.correctedAmount(text) == nil, "\(text)")
            let patch = AssistantThreadRules.draftPatch(utterance: text, categories: [],
                                                       currentAmountToken: "55", currentCurrency: "GBP")
            #expect(patch.amountToken == nil, "\(text)")
        }
        #expect(EntryEditRules.correctedAmount("把那笔金额改成 68") == 68)
        #expect(EntryEditRules.correctedAmount("that entry should be 4.5, not 45") == 4.5)
    }

    @Test("新值来自正面更正，现值不能把已经正确的 65 改回被否定的 55")
    func currentValueOnlyValidatesTheCorrection() {
        for current in ["55", "65", "65.00"] {
            #expect(AssistantThreadRules.correctedAmountToken(in: "不是 55，是 65", current: current) == "65")
            #expect(AssistantThreadRules.correctedAmountToken(in: "it's 65 not 55", current: current) == "65")
        }
        #expect(AssistantThreadRules.correctedAmountToken(in: "不是 55，是 65", current: "75") == nil)
        #expect(AssistantThreadRules.correctedAmountToken(in: "55 或者 65", current: "55") == nil)
        #expect(AssistantThreadRules.correctedAmountToken(in: "不是 55，是 65", current: nil) == nil)
        #expect(AssistantThreadRules.draftPatch(utterance: "不是 55，是 65", categories: [],
                                              currentAmountToken: "65", currentCurrency: "GBP").amountToken == "65")
        #expect(AssistantThreadRules.draftPatch(utterance: "should be 65 EUR", categories: [],
                                              currentAmountToken: "55", currentCurrency: "GBP").amountToken == nil)
    }

    @MainActor
    @Test("单笔预览拒绝另一币种和不匹配的旧值；没有任何落库副作用")
    func singleEntryChecksTheLocatedRow() throws {
        let domain = "AssistantAmountSafetyTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let manager = TransactionManager(context: ModelContext(container), defaults: defaults)
        let saved = try manager.save(amount: 55, currency: "GBP", merchant: "Starbucks")
        let row = try #require(manager.transaction(id: saved.transaction.id))
        let request = EntryEditRequest(action: .setAmount, ref: .justLogged(row.id), newAmount: 65)

        let foreign = manager.singleEntryPlan(request, utterance: "that entry should be 65 EUR")
        guard case .refused(let currencyReason, _) = foreign else {
            Issue.record("另一币种未被拒绝")
            return
        }
        #expect(currencyReason == .currencyChangeNotSupported)
        let mismatch = manager.singleEntryPlan(request, utterance: "that entry should be 65 not 70")
        guard case .refused(let anchorReason, _) = mismatch else {
            Issue.record("旧金额与定位到的行不匹配却生成了预览")
            return
        }
        #expect(anchorReason == .amountUnreadable)
        guard case .ready = manager.singleEntryPlan(request, utterance: "that entry should be 65 GBP not 55") else {
            Issue.record("同币种且旧值匹配的更正被拒绝")
            return
        }
        #expect(row.amount == 55)
        #expect(row.currencyCode == "GBP")
        #expect(manager.rangeTransactions(from: .distantPast, to: .distantFuture).count == 1)
    }
}
