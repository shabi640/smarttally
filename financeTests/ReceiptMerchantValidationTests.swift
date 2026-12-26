import Foundation
import SwiftData
import Testing
@testable import finance

struct ReceiptMerchantValidationTests {
    @MainActor
    @Test("四语夹商户只能拒绝不匹配回执，不能改选另一行", arguments: [
        "Supprime cette transaction de Solis que je viens d'enregistrer",
        "Lösche diese Buchung bei Solis die ich gerade erfasst habe",
        "Borra ese gasto de Solis que acabo de registrar",
        "Apaga essa despesa da Solis que acabei de registar",
    ])
    func fourLanguageMismatchNeverChoosesAnotherEntry(_ text: String) throws {
        let domain = "ReceiptMerchantValidationTests.fourLanguage." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let manager = TransactionManager(context: ModelContext(container), defaults: defaults)
        let named = try manager.save(amount: 8, currency: "GBP", merchant: "Solis").transaction
        let receipt = try manager.save(amount: 9, currency: "GBP", merchant: "Vera").transaction
        let request = EntryEditRequest(action: .deleteOne, ref: .justLogged(receipt.id))
        guard case .refusedRef(let reason) = manager.singleEntryPlan(request, utterance: text) else {
            Issue.record("四语商户不匹配回执未被拒：\(text)")
            return
        }
        #expect(reason.refusal == .receiptMerchantMismatch)
        #expect(manager.transaction(id: named.id) != nil)
        #expect(manager.transaction(id: receipt.id) != nil)
        #expect(manager.rangeTransactions(from: .distantPast, to: .distantFuture).count == 2)
    }

    @Test("英文夹商户的单笔说法，不能扩大到复数或全部账")
    func namedSingleEntryGrammar() {
        #expect(EntryEditRules.actionPrior("delete that Starbucks entry") == .deleteOne)
        #expect(EntryEditRules.namedMerchantForReceiptValidation("delete that Starbucks entry") == "Starbucks")
        #expect(EntryEditRules.namedMerchantForReceiptValidation("把刚才星巴克那笔删掉") == "星巴克")
        #expect(EntryEditRules.namedMerchantForReceiptValidation("delete the Starbucks entry I just logged") == "Starbucks")
        #expect(EntryEditRules.namedMerchantForReceiptValidation("把刚才那笔在星巴克的删掉") == "星巴克")
        #expect(EntryEditRules.namedMerchantForReceiptValidation("把刚才记的那笔删掉") == nil)
        #expect(EntryEditRules.actionPrior("delete those Starbucks entries") == nil)
        #expect(!EntryEditRules.pointsAtOneEntry("delete all the Starbucks entries"))
    }

    @MainActor
    @Test("商户校验只能拒绝回执；即使账本里另有星巴克，也不选中它")
    func mismatchCannotChooseAnotherEntry() throws {
        let domain = "ReceiptMerchantValidationTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let manager = TransactionManager(context: ModelContext(container), defaults: defaults)
        let other = try manager.save(amount: 4.5, currency: "GBP", merchant: "Starbucks").transaction
        let receipt = try manager.save(amount: 12.5, currency: "GBP", merchant: "Tesco").transaction
        let request = EntryEditRequest(action: .deleteOne, ref: .justLogged(receipt.id))
        let mismatch = manager.singleEntryPlan(request, utterance: "delete that Starbucks entry")
        guard case .refusedRef(let reason) = mismatch else {
            Issue.record("商户不匹配的回执未被拒绝")
            return
        }
        #expect(reason.refusal == .receiptMerchantMismatch)
        #expect(reason.ledgerCount == 2)
        #expect(manager.transaction(id: other.id) != nil)
        #expect(manager.transaction(id: receipt.id) != nil)
        for text in ["delete the Starbucks entry I just logged", "把刚才那笔在Starbucks的删掉"] {
            guard case .refusedRef(let reason) = manager.singleEntryPlan(request, utterance: text) else {
                Issue.record("后置商户未校验：\(text)")
                continue
            }
            #expect(reason.refusal == .receiptMerchantMismatch)
        }
        guard case .ready(let plan) = manager.singleEntryPlan(request, utterance: "delete that Tesco entry") else {
            Issue.record("商户匹配的回执被拒绝")
            return
        }
        #expect(plan.entryID == receipt.id)
        #expect(manager.rangeTransactions(from: .distantPast, to: .distantFuture).count == 2)
    }
}
