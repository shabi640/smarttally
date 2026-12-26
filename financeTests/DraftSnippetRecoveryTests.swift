import AppIntents
import Foundation
import SwiftData
import Testing
@testable import finance

@MainActor
@Suite("片段会话丢失 · 中性回落与保存边界", .serialized)
struct DraftSnippetRecoveryTests {
    private let epoch = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let audit = DraftAudit(suspicions: [], candidates: [:], tier: .zero,
                                   focus: nil, blocksRuleLearning: false)

    private func draft() -> TransactionDraft {
        TransactionDraft(amount: 1234.56, currency: "GBP", merchant: "Recovery reader",
                         categoryName: "Uncategorized", date: epoch)
    }

    @Test("待确认和已保存的会话都在600秒边界失效；不扩大保存窗", arguments: [false, true])
    func lifetimeIsUnchanged(_ saved: Bool) throws {
        var instant = epoch
        let store = DraftEditStore(now: { instant })
        let token = store.open(draft: draft(), audit: audit)
        if saved {
            store.markSaved(token, summary: SavedSummary(id: UUID(), merchant: "Recovery reader",
                amount: 1234.56, currencyCode: "GBP", category: "Uncategorized"))
        }
        instant = epoch.addingTimeInterval(599.999)
        let live = try #require(store.session(token))
        #expect((live.saved != nil) == saved)
        instant = epoch.addingTimeInterval(600)
        #expect(store.session(token) == nil)
        #expect(!store.apply(token, field: .amount, rawValue: "1"))
        store.markSaved(token, summary: SavedSummary(id: UUID(), merchant: "Must not revive",
            amount: 1, currencyCode: "GBP", category: "Uncategorized"))
        #expect(store.session(token) == nil)
    }

    @Test("真实保存0→1后重画与丢失token都不重记；错误和打开App动作也不写入")
    func savedReceiptAndMissingTokenAreReadOnly() async throws {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let manager = TransactionManager(context: context)
        func ids() -> [UUID] {
            manager.rangeTransactions(from: .distantPast, to: .distantFuture).map(\.id)
        }
        #expect(ids().isEmpty)
        let source = draft()
        let outcome = try TransactionSharedLogic.saveAndFinish(draft: source, rule: .none,
            context: context, presetEntryID: UUID())
        #expect(!outcome.wasDuplicate)
        let saved = SavedSummary(outcome.transaction)
        #expect(ids() == [saved.id])

        let store = DraftEditStore.shared
        let token = store.open(draft: source, audit: audit)
        defer { store.close(token) }
        store.markSaved(token, summary: saved)
        let expectedJSON = try #require(source.toJson())
        let expectedPayload = try #require(
            JSONSerialization.jsonObject(with: Data(expectedJSON.utf8)) as? NSDictionary)
        for _ in 0..<2 {
            let response = try await ConfirmDraftSnippetIntent(session: token).perform()
            let actualJSON = try #require(response.value)
            let actualPayload = try #require(
                JSONSerialization.jsonObject(with: Data(actualJSON.utf8)) as? NSDictionary)
            #expect(actualPayload == expectedPayload)
            #expect(ids() == [saved.id])
        }
        // This models missing in-memory state. It is not an actual OS process-death test.
        store.close(token)
        let missing = try await ConfirmDraftSnippetIntent(session: token).perform()
        #expect(missing.value == "")
        do {
            _ = try await SaveDraftIntent(session: token).perform()
            Issue.record("Missing state must not save or claim a successful save")
        } catch LedgerIntentError.draftSessionExpired {
            #expect(LedgerIntentError.draftSessionExpired.localizedMessage
                    == DraftSnippetFallbackText.message())
        }
        let draftSlot = DraftHandoffRouter.shared.slot
        let editSlot = DraftHandoffRouter.shared.editTransactionSlot
        _ = try await OpenAppForReceiptIntent().perform()
        #expect(DraftHandoffRouter.shared.slot == draftSlot)
        #expect(DraftHandoffRouter.shared.editTransactionSlot == editSlot)
        #expect(ids() == [saved.id])
    }

    @Test("真实保存后的TTL失效只丢内存回执，不改账单或复活会话")
    func savedTTLDoesNotWriteAnotherTransaction() throws {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let manager = TransactionManager(context: context)
        let outcome = try TransactionSharedLogic.saveAndFinish(draft: draft(), rule: .none,
            context: context, presetEntryID: UUID())
        var instant = epoch
        let store = DraftEditStore(now: { instant })
        let token = store.open(draft: draft(), audit: audit)
        store.markSaved(token, summary: SavedSummary(outcome.transaction))
        instant = epoch.addingTimeInterval(601)
        #expect(store.session(token) == nil)
        #expect(store.handedOffTokens().isEmpty)
        let rows = manager.rangeTransactions(from: .distantPast, to: .distantFuture)
        #expect(rows.count == 1)
        #expect(rows.first?.id == outcome.transaction.id)
        #expect(rows.first?.amount == 1234.56)
        #expect(rows.first?.currencyCode == "GBP")
    }

    @Test("容量仍为3，第四份只淘汰最老会话，不重建丢失token")
    func capacityIsUnchanged() {
        var instant = epoch
        let store = DraftEditStore(now: { instant })
        var tokens: [String] = []
        for index in 0..<4 {
            instant = epoch.addingTimeInterval(Double(index))
            tokens.append(store.open(draft: draft(), audit: audit))
        }
        #expect(store.session(tokens[0]) == nil)
        for token in tokens.dropFirst() { #expect(store.session(token) != nil) }
        #expect(DraftEditStore().session(tokens[3]) == nil)
    }

    /// v7（T）：只做中英（用户决策 6），四语表已删 —— de / fr / es / pt 一律是英文那一句（1.0 这里钉的是四语各自的译文）。
    @Test("回落文案明确只指向打开App，不声称保存状态（中英；其余语言跟英文）", arguments: ["zh-Hans", "en", "de", "fr", "es", "pt"])
    func neutralCopy(_ lang: String) {
        let zh = "这张卡片暂时无法显示。请打开 Smart Tally 查看。"
        let en = "This card is unavailable. Open Smart Tally to check."
        #expect(DraftSnippetFallbackText.message(lang: lang) == (lang.hasPrefix("zh") ? zh : en))
    }
}
