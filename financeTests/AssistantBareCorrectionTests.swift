import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
struct AssistantBareCorrectionTests {
    private let id = UUID()

    @Test func extraCorrectionHeadsResolveOnlyWithAnEntryReference() {
        for text in ["刚才那笔改为 65", "刚才那笔换成 65", "刚才那笔调成 65", "刚才那笔变成 65", "that entry, set it to 65"] {
            #expect(EntryEditRules.actionPrior(text) == .setAmount)
            #expect(EntryEditRules.correctedAmount(text) == 65)
        }
        for text in ["不对，是 65", "错了，是 65", "set it to 65", "wrong, it is 65"] {
            #expect(AssistantBareCorrectionRules.isBare(text))
            #expect(EntryEditRules.actionPrior(text) == nil)
            let request = AssistantBareCorrectionRules.request(text, receiptID: id, currentAmount: 55, currency: "GBP")
            #expect(request?.action == .setAmount)
            #expect(request?.ref == .justLogged(id))
            #expect(request?.newAmount == 65)
        }
    }

    @Test func onlyALiveLedgerReceiptCanOfferTheChoice() {
        #expect(AssistantBareCorrectionRules.usableReceipt(.card(.receipt(key: AssistantActionRecord.logEntryKey)), expired: false))
        #expect(AssistantBareCorrectionRules.usableReceipt(.card(.receipt(key: AssistantActionRecord.singleEntryKey)), expired: false))
        #expect(!AssistantBareCorrectionRules.usableReceipt(.card(.receipt(key: "budgetSet")), expired: false))
        #expect(!AssistantBareCorrectionRules.usableReceipt(.card(.receipt(key: AssistantActionRecord.logEntryKey)), expired: true))
        #expect(!AssistantBareCorrectionRules.usableReceipt(nil, expired: false))
        #expect(!AssistantBareCorrectionRules.shouldHandle(.card(.logDraft(LedgerSentenceDraft(currency: "GBP")))))
        #expect(!AssistantBareCorrectionRules.shouldHandle(.slot(capability: "budgetSet", field: "amount")))
    }

    @Test func fiveNegativeClassesProduceZeroAmountEditRequests() {
        let cases = [
            "错了，是日期 21", "改为人数 3", "换成次数 10", "set it to category 65",
            "不对，是 65%", "调成 3 人", "变成 4 天", "set it to 10 times",
            "不对，是 2026-10-03", "改为 2026/10/03", "换成 3 天前", "set it to 2 weeks",
            "不对，是 65 或 75", "改为 65 或 75", "set it to 65 or 75", "错了，是 55，不是 65",
            "不是 65", "星巴克 65", "今天买书 65", "make it cafe 65"
        ]
        let wrongEditCount = cases.filter {
            AssistantBareCorrectionRules.request($0, receiptID: id, currentAmount: 55, currency: "GBP") != nil
        }.count
        #expect(wrongEditCount == 0, "Wrong amount-edit request rate must be 0/20 on the five negative classes")
    }

    @Test func explicitOldAmountAndCurrencyRemainGuards() {
        #expect(AssistantBareCorrectionRules.request("不对，是 65 EUR", receiptID: id, currentAmount: 55, currency: "GBP") == nil)
        #expect(AssistantBareCorrectionRules.request("改成 65，不是 45", receiptID: id, currentAmount: 55, currency: "GBP") == nil)
        #expect(AssistantBareCorrectionRules.request("不对，是 0", receiptID: id, currentAmount: 55, currency: "GBP") == nil)
        #expect(AssistantBareCorrectionRules.request("刚才那笔改为 65", receiptID: id, currentAmount: 55, currency: "GBP") == nil)
    }

    @Test func bothChoicesAreReadOnlyUntilTheirExistingConfirmation() throws {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let manager = TransactionManager(context: ModelContext(container))
        let entry = try manager.save(amount: 55, currency: "GBP", merchant: "KTest", allowDuplicate: true).transaction
        let request = try #require(AssistantBareCorrectionRules.request("不对，是 65", receiptID: entry.id, currentAmount: entry.amount, currency: entry.currencyCode))
        let plan = manager.singleEntryPlan(request, utterance: "不对，是 65")
        guard case .ready(let preview) = plan else { Issue.record("Expected amount-change preview"); return }
        #expect(preview.newAmount == 65)
        let draft = try #require(AssistantBareCorrectionRules.newDraft(request, currency: entry.currencyCode))
        #expect(draft.amount == 65)
        #expect(draft.currency == "GBP")
        #expect(draft.merchant == nil)
        #expect(draft.category == nil)
        #expect(entry.amount == 55)
        #expect(try manager.context.fetchCount(FetchDescriptor<Transaction>()) == 1)
        #expect(!manager.context.hasChanges)
    }

    @Test func siriRefusesBareAndReferencedCorrections() {
        for text in ["不对，是 65", "错了，是 65", "刚才那笔改为 65", "set it to 65", "that entry, set it to 65"] {
            #expect(LogSentenceIntent.requiresAssistant(text))
        }
    }
}
