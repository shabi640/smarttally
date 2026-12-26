import Foundation
import SwiftData
import Testing
@testable import finance

@MainActor
struct AssistantReceiptUndoTests {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func logged(_ id: UUID, date: Date) -> AssistantActionRecord {
        AssistantActionRecord(date: date, key: AssistantActionRecord.logEntryKey, changes: [],
            entry: LoggedEntryPayload(transactionID: id.uuidString, merchant: "Tesco", amount: 55,
                                      currency: "GBP", category: "Groceries", date: date))
    }

    @Test("Amount correction undo selects the existing restore channel and preserves the entry")
    func restoreAmountInsteadOfDeleting() throws {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let manager = TransactionManager(context: ModelContext(container))
        let row = try manager.save(amount: 55, currency: "GBP", merchant: "Tesco").transaction
        let change = EntryEditRequest(action: .setAmount, ref: .justLogged(row.id), newAmount: 65)
        guard case .ready(let plan) = manager.singleEntryPlan(change) else { Issue.record("Missing preview"); return }
        let landed = try manager.applySingleEntry(plan, lang: "en")
        let record = AssistantActionRecord(date: start.addingTimeInterval(2),
            key: AssistantActionRecord.singleEntryKey, changes: [], single: landed.payload)
        let request = EntryEditRequest(action: .deleteOne, ref: .justLogged(row.id))
        let decision = AssistantReceiptUndoRules.decision(utterance: "撤销刚才那笔", request: request,
            records: [record, logged(row.id, date: start.addingTimeInterval(1))], sessionStartedAt: start)
        guard case .restore(let selected) = decision else { Issue.record("Undo did not select restore"); return }
        #expect(row.amount == 65) // Selecting a card must not write.
        try manager.undoSingleEntry(try #require(selected.single), bulk: selected.bulk)
        #expect(manager.transaction(id: row.id)?.amount == 55)
        #expect(manager.rangeTransactions(from: .distantPast, to: .distantFuture).count == 1)
    }

    @Test("Undo never skips a newer unrelated, nonundoable or previous-conversation receipt")
    func refusesUnsafeReceiptHistory() {
        let id = UUID()
        let request = EntryEditRequest(action: .deleteOne, ref: .justLogged(id))
        let current = logged(id, date: start.addingTimeInterval(1))
        #expect(AssistantReceiptUndoRules.decision(utterance: "undo that entry", request: request,
            records: [current], sessionStartedAt: start) == .deleteLoggedEntry)
        var single = SingleEntryPayload(action: .setWarranty)
        single.entryID = UUID().uuidString
        let other = AssistantActionRecord(date: start.addingTimeInterval(2),
            key: AssistantActionRecord.singleEntryKey, changes: [], single: single)
        let alreadyUndone = AssistantActionRecord(date: start.addingTimeInterval(3),
            key: AssistantActionRecord.singleEntryUndoKey, changes: [], single: single)
        for latest in [other, alreadyUndone,
                       AssistantActionRecord(date: start.addingTimeInterval(2), key: CapabilityKey.budgetSet.rawValue, changes: [])] {
            #expect(AssistantReceiptUndoRules.decision(utterance: "撤销刚才那笔", request: request,
                records: [latest, current], sessionStartedAt: start) == .refuse)
        }
        #expect(AssistantReceiptUndoRules.decision(utterance: "撤销刚才那笔", request: request,
            records: [logged(id, date: start.addingTimeInterval(-1))], sessionStartedAt: start) == .refuse)
        #expect(AssistantReceiptUndoRules.decision(utterance: "删掉刚才那笔", request: request,
            records: [other, current], sessionStartedAt: start) == nil)
        #expect(AssistantReceiptUndoRules.decision(utterance: "undo the Tesco entry",
            request: EntryEditRequest(action: .deleteOne, ref: .latest(1)),
            records: [other, current], sessionStartedAt: start) == nil)
    }
}
