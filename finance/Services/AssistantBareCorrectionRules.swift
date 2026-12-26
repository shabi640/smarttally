import Foundation

/// A bare amount correction has no entry identity. The app must ask before using a saved receipt.
enum AssistantBareCorrectionRules {
    static func isBare(_ utterance: String) -> Bool {
        guard !EntryEditRules.pointsAtOneEntry(utterance),
              !LedgerSentenceRules.amountTokens(in: utterance).isEmpty else { return false }
        let text = LedgerSentenceRules.spacedNormalize(utterance)
        return AssistantAmountCorrectionRules.heads.contains { head in
            LedgerSentenceRules.wordRanges(of: head, in: text).contains { $0.lowerBound == text.startIndex }
        }
    }

    static func shouldHandle(_ pending: AssistantPending?) -> Bool {
        switch pending {
        case nil, .card(.receipt), .card(.opaque): return true
        default: return false // An unfinished draft or configuration retains its existing follow-up rules.
        }
    }

    static func usableReceipt(_ pending: AssistantPending?, expired: Bool) -> Bool {
        guard !expired, case .card(.receipt(let key)) = pending else { return false }
        return key == AssistantActionRecord.logEntryKey || key == AssistantActionRecord.singleEntryKey
    }

    static func request(_ utterance: String, receiptID: UUID, currentAmount: Double,
                        currency: String) -> EntryEditRequest? {
        guard isBare(utterance),
              !AssistantAmountCorrectionRules.mentionsDifferentCurrency(utterance, current: currency),
              let amount = AssistantAmountCorrectionRules.correctedValue(utterance, current: currentAmount),
              amount.isFinite, amount > 0, amount != currentAmount else { return nil }
        return EntryEditRequest(action: .setAmount, ref: .justLogged(receiptID), newAmount: amount)
    }

    /// New-entry choice carries the same explicit amount and displayed currency, with no invented merchant.
    static func newDraft(_ request: EntryEditRequest, currency: String) -> LedgerSentenceDraft? {
        guard request.action == .setAmount, let amount = request.newAmount else { return nil }
        return LedgerSentenceDraft(amount: amount, amountToken: String(amount),
                                   amountCandidateCount: 1, currency: currency, day: .today, daySaid: false)
    }
}
