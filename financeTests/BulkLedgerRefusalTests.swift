import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
struct BulkLedgerRefusalTests {
    @Test func invalidRequestsAndRestoreRecordsUseLedgerRefusalsWithoutWriting() throws {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let manager = TransactionManager(context: ModelContext(container))
        let request = LedgerEditRequest(action: .recategorize, period: .thisPeriod, merchant: "Tesco")
        #expect(throws: BulkLedgerRefusal.invalidRequest) { try manager.applyBulkEdit(request) }
        let bad = BulkActionPayload(action: "unknown", matchedCount: 1, target: nil, restore: [], truncated: false)
        #expect(throws: BulkLedgerRefusal.cannotRestore) { try manager.applyBulkRestore(bad) }
        #expect(try manager.context.fetchCount(FetchDescriptor<Transaction>()) == 0)
        #expect(!manager.context.hasChanges)
    }

    @Test func refusalCopyNamesTheChangeInsteadOfOCR() {
        for lang in ["zh-Hans", "en", "fr", "de", "es", "pt"] {
            for refusal in [BulkLedgerRefusal.invalidRequest, .cannotRestore] {
                #expect(BulkLedgerRefusal.text(refusal, lang: lang) != LedgerIntentError.emptyInput.localizedMessage)
                #expect(!BulkLedgerRefusal.text(refusal, lang: lang).isEmpty)
            }
        }
    }
}
