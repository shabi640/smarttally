import Foundation

/// Only the current conversation's latest receipt can reinterpret an explicit
/// "undo that entry" as restoring a change. Ordinary deletion keeps its meaning.
enum AssistantReceiptUndoRules {
    enum Decision: Equatable {
        case restore(AssistantActionRecord)
        case deleteLoggedEntry
        case refuse
    }

    static func decision(utterance: String, request: EntryEditRequest,
                         records: [AssistantActionRecord], sessionStartedAt: Date) -> Decision? {
        guard request.action == .deleteOne,
              case .justLogged(let receiptID) = request.ref,
              let receiptID,
              EntryEditRules.undoEntryMarkers.contains(where: {
                  LedgerSentenceRules.occursAsWord($0, in: utterance, boundary: .latinLetters)
              }) else { return nil }
        guard let latest = records.first(where: { $0.date >= sessionStartedAt }) else { return .refuse }
        if latest.key == AssistantActionRecord.singleEntryKey,
           latest.single?.entryUUID == receiptID, latest.isUndoable {
            return .restore(latest)
        }
        if latest.key == AssistantActionRecord.logEntryKey, latest.entry?.id == receiptID {
            return .deleteLoggedEntry
        }
        return .refuse
    }
}
