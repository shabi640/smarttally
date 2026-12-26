import Foundation
import SwiftData
import Testing
@testable import finance

struct AssistantDraftEditChoiceTests {
    private var draft: LedgerSentenceDraft {
        LedgerSentenceDraft(merchant: "Lunch", amount: 55, amountToken: "55",
                            amountCandidateCount: 1, currency: "GBP")
    }

    @Test("单笔纠错在草稿和名单问句在场时选择目标，不越过它们")
    func freshSingleEditNeedsATarget() {
        let text = "刚才那笔记错了，是 65"
        for pending in [AssistantPending.card(.logDraft(draft)), .draftSlot(field: .splitNames, draft: draft)] {
            let follow = AssistantThreadRules.follow(pending: pending, utterance: text, categories: [])
            #expect(follow == .fresh)
            #expect(AssistantDraftEditChoiceRules.draftNeedingChoice(
                pending: pending, follow: follow, utterance: text) == draft)
        }
    }

    @Test("真正草稿补丁、普通新账和只有回执的会话不产生草稿目标选择")
    func unrelatedOrAlreadyUnderstoodFollowupsKeepTheirPaths() {
        let pending = AssistantPending.card(.logDraft(draft))
        let patch = AssistantThreadRules.follow(pending: pending, utterance: "改成 65", categories: [])
        #expect(patch.label == "draftPatch")
        #expect(AssistantDraftEditChoiceRules.draftNeedingChoice(
            pending: pending, follow: patch, utterance: "改成 65") == nil)
        #expect(AssistantDraftEditChoiceRules.draftNeedingChoice(
            pending: pending, follow: .fresh, utterance: "Tesco 12.50") == nil)
        #expect(AssistantDraftEditChoiceRules.draftNeedingChoice(
            pending: .card(.receipt(key: "logEntry")), follow: .fresh,
            utterance: "刚才那笔记错了，是 65") == nil)
    }

    @Test("明选回执固定 UUID，不把没回执降成 latest，也不把还款桶变成单笔")
    func explicitReceiptChoicePinsOnlyIdentity() {
        let id = UUID()
        let request = EntryEditRequest(action: .setAmount, ref: .latest(1), newAmount: 65)
        let chosen = AssistantDraftEditChoiceRules.pinnedToReceipt(request, receiptID: id)
        #expect(chosen?.ref == .justLogged(id))
        #expect(chosen?.newAmount == 65)
        #expect(AssistantDraftEditChoiceRules.pinnedToReceipt(request, receiptID: nil)?.ref == .justLogged(nil))
        #expect(AssistantDraftEditChoiceRules.pinnedToReceipt(
            EntryEditRequest(action: .settleWithRepayment, person: "Anna"), receiptID: id) == nil)
    }

    @Test("选草稿后只从共用更正头读取金额，旧值与币种仍校验")
    func chosenDraftAmountUsesSharedCorrectionGuards() {
        let patch = AssistantDraftEditChoiceRules.patchForChosenDraft(draft,
            utterance: "刚才那笔记错了，是 65", categories: [])
        #expect(patch.applied(to: draft).amount == 65)
        for text in ["刚才那笔不是 30，是 65", "刚才那笔改成 65 美元", "刚才那笔日期改成 65", "刚才那笔改成 65 或 75"] {
            #expect(AssistantDraftEditChoiceRules.patchForChosenDraft(draft,
                utterance: text, categories: []).amountToken == nil)
        }
    }

    @MainActor
    @Test("目标选择生成确认计划之前不写账；回执不存在或变旧仍拒绝")
    func choosingATargetCannotWriteOrSelectANewerReceipt() throws {
        let domain = "AssistantDraftEditChoiceTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let manager = TransactionManager(context: ModelContext(container), defaults: defaults)
        let receipt = try manager.save(amount: 55, currency: "GBP", merchant: "Lunch").transaction
        let raw = EntryEditRequest(action: .setAmount, ref: .latest(1), newAmount: 65)
        let chosen = try #require(AssistantDraftEditChoiceRules.pinnedToReceipt(raw, receiptID: receipt.id))
        guard case .ready(let plan) = manager.singleEntryPlan(chosen, utterance: "刚才那笔记错了，是 65") else {
            Issue.record("明确选中的回执没有生成安全预览")
            return
        }
        #expect(plan.entryID == receipt.id)
        #expect(manager.transaction(id: receipt.id)?.amount == 55)
        let newer = try manager.save(amount: 12.5, currency: "GBP", merchant: "Tesco").transaction
        guard case .refusedRef = manager.singleEntryPlan(chosen, utterance: "刚才那笔记错了，是 65") else {
            Issue.record("旧选择没有拒绝，可能指向更新的回执")
            return
        }
        #expect(manager.transaction(id: receipt.id)?.amount == 55)
        #expect(manager.transaction(id: newer.id)?.amount == 12.5)
    }
}
