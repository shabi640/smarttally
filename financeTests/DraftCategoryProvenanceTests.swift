import Foundation
import Testing
@testable import finance

@MainActor
struct DraftCategoryProvenanceTests {
    @Test("Sentence model suggestions remain replaceable, explicit categories survive later amount patches")
    func sentenceProvenance() {
        let categories = ["Groceries", "Dining"]
        let ai = LedgerSentenceRules.resolve(utterance: "Tesco 55 GBP",
            raw: ["merchant": "Tesco", "category": "Groceries"], categories: categories, homeCurrency: "GBP")
        #expect(!ai.transactionDraft(today: Date()).categoryProtectsUserChoice)
        let named = LedgerSentenceRules.resolve(utterance: "category Groceries at Tesco 55 GBP",
            raw: ["merchant": "Tesco", "category": "Groceries"], categories: categories, homeCurrency: "GBP")
        #expect(named.transactionDraft(today: Date()).categoryProtectsUserChoice)
        var patch = AssistantDraftPatch()
        patch.category = "Dining"
        let chosen = patch.applied(to: ai)
        var amount = AssistantDraftPatch()
        amount.amountToken = "65"
        let revised = amount.applied(to: chosen).transactionDraft(today: Date())
        #expect(revised.categoryName == "Dining")
        #expect(revised.categoryProtectsUserChoice)
        #expect(revised.amount == 65)
    }

    @Test("Photo live and disk handoffs retain touch provenance; old JSON stays conservative")
    func photoAndLegacyHandoffs() throws {
        let initial = TransactionDraft(amount: 55, currency: "GBP", merchant: "Tesco", categoryName: "Groceries")
        let store = DraftEditStore.shared
        let token = store.open(draft: initial, audit: DraftAudit.audit(draft: initial, ocrText: "Tesco £55"))
        defer { store.close(token) }
        let untouched = try #require(store.session(token)).handoffDraft
        #expect(!untouched.categoryProtectsUserChoice)
        #expect(store.apply(token, field: .category, rawValue: "Dining"))
        let chosen = try #require(store.session(token)).handoffDraft
        #expect(chosen.categoryProtectsUserChoice)
        let chosenJSON = try #require(chosen.toJson())
        let restored = try #require(TransactionDraft.fromJson(chosenJSON))
        #expect(restored.categoryWasUserSelected == true)
        #expect(restored.categoryProtectsUserChoice)
        let untouchedJSON = try #require(untouched.toJson())
        let aiDisk = try #require(TransactionDraft.fromJson(untouchedJSON))
        #expect(aiDisk.categoryWasUserSelected == false)
        #expect(!aiDisk.categoryProtectsUserChoice)
        #expect(initial.categoryWasUserSelected == nil)
        #expect(initial.categoryProtectsUserChoice)
        var empty = initial
        empty.categoryName = "Uncategorized"
        empty.categoryWasUserSelected = true
        #expect(!empty.categoryProtectsUserChoice)
    }
}
