import Testing
import Foundation
@testable import finance

/// v7（T，2026-11-09）：只做中英（用户决策 6），四语译文表已删 —— fr / de / es / pt 一律走英文那一句。
/// 1.0 这里逐字钉六语译文；v7 改成「中英逐字 + 其余四语 == 英文」。
private let v7NonChinese = ["fr", "de", "es", "pt"]

struct AssistantConfirmationCopyTests {
    @Test("Each independent counter selects its own plural, including zero")
    func mixedCounters() {
        let enFirst = "1 entry will be rewritten. 2 rules will be rewritten. 0 recurring bills will be rewritten."
        let enSecond = "2 entries will be rewritten. 1 rule will be rewritten. 1 recurring bill will be rewritten."
        let expected: [(String, String, String)] = [
            ("zh", "会改写 1 笔账。 会改写 2 条规则。 会改写 0 个周期账。", "会改写 2 笔账。 会改写 1 条规则。 会改写 1 个周期账。"),
            ("en", enFirst, enSecond),
        ] + v7NonChinese.map { ($0, enFirst, enSecond) }
        for (lang, first, second) in expected {
            #expect(AssistantConfirmationText.categoryRename(entries: 1, rules: 2, templates: 0, lang: lang) == first)
            #expect(AssistantConfirmationText.categoryRename(entries: 2, rules: 1, templates: 1, lang: lang) == second)
        }
        #expect(AssistantConfirmationText.partialRestore(recorded: 1, found: 0, lang: "en") == "1 entry was recorded. 0 entries can still be found. The rest were deleted or changed again since.")
        #expect(AssistantConfirmationText.partialRestore(recorded: 2, found: 1, lang: "fr") == AssistantConfirmationText.partialRestore(recorded: 2, found: 1, lang: "en"))
        #expect(AssistantConfirmationText.categoryDelete(entries: 1, rules: 2, lang: "pt") == AssistantConfirmationText.categoryDelete(entries: 1, rules: 2, lang: "en"))
        #expect(AssistantConfirmationText.categoryDelete(entries: 0, rules: 1, lang: "de") == AssistantConfirmationText.categoryDelete(entries: 0, rules: 1, lang: "en"))
    }

    /// B077 N-AA12-b（round2 · aa-remnants，2026-10-21）：批量卡「涉及」那一行的分隔符跟语言走 ——
    /// 中文顿号、其余语言「, 」；改前写死顿号，外语卡上印「U77Dinner、U77Ben」。逐字钉整句（含「还有 N 家」那一档）。
    /// v7（T）：四语译文已删，fr / de / es / pt 是英文那一句。
    @Test("批量卡「涉及」那一行：中文顿号、其余语言逗号（v7：四语跟英文），整句逐字")
    func bulkMerchantLineSeparatorFollowsLanguage() {
        let shops = ["U77Dinner", "U77Ben", "U77Ana"]
        let enPlain = "Shops: U77Dinner, U77Ben, U77Ana"
        let enOverflowing = "Shops: U77Dinner, U77Ben, U77Ana, and 2 more"
        let expected: [(String, String, String)] = [
            ("zh-Hans", "涉及：U77Dinner、U77Ben、U77Ana", "涉及：U77Dinner、U77Ben、U77Ana，还有 2 家"),
            ("en", enPlain, enOverflowing),
        ] + v7NonChinese.map { ($0, enPlain, enOverflowing) }
        for (lang, plain, overflowing) in expected {
            #expect(AssistantConfirmationText.bulkMerchants(shops, overflow: 0, lang: lang) == plain)
            #expect(AssistantConfirmationText.bulkMerchants(shops, overflow: 2, lang: lang) == overflowing)
            // 一家店时不印（上面那行已经点过名了）。
            #expect(AssistantConfirmationText.bulkMerchants(["U77Dinner"], overflow: 0, lang: lang) == nil)
            if lang != "zh-Hans",
               AssistantConfirmationText.bulkMerchants(shops, overflow: 0, lang: lang)?.contains("、") == true {
                Issue.record("\(lang) 的批量卡「涉及」那一行还印着中文顿号")
            }
        }
    }

    @Test("All seven bulk titles report completed actions; receipt does not add a second prefix")
    func completedBulkTitles() {
        let cases: [(LedgerEditAction, String?, String?, String?)] = [
            (.recategorize, nil, nil, nil), (.recategorize, "Household", nil, nil),
            (.setKind, nil, nil, nil), (.setKind, nil, LedgerEntryKind.reimbursable.rawValue, nil),
            (.settle, nil, nil, nil), (.setAccount, nil, nil, nil), (.setAccount, nil, nil, "Monzo")
        ]
        for (action, category, kind, account) in cases {
            for count in [1, 2] {
                let payload = BulkActionPayload(action: action.rawValue, matchedCount: count,
                                                target: category, restore: [], truncated: false,
                                                targetKind: kind, targetAccount: account)
                let record = AssistantActionRecord(key: AssistantActionRecord.bulkEditKey,
                                                   changes: [], bulk: payload)
                #expect(record.title("zh").hasPrefix("已把 \(count) 笔账"))
                // v7（T）：四语译文已删 —— fr / de 与英文同一句（1.0 这里钉的是法 / 德译文的开头）。
                #expect(record.title("fr") == record.title("en"))
                #expect(record.title("de") == record.title("en"))
                for lang in ["zh", "en", "fr", "de", "es", "pt"] {
                    #expect(record.receiptTitle(lang) == record.title(lang))
                    #expect(!record.title(lang).contains("%@"))
                }
            }
        }
        let settings = AssistantActionRecord(key: CapabilityKey.budgetSet.rawValue, changes: [])
        #expect(settings.receiptTitle("en").hasPrefix("Changed: "))
        let logged = AssistantActionRecord(key: AssistantActionRecord.logEntryKey, changes: [],
            entry: LoggedEntryPayload(transactionID: UUID().uuidString, merchant: "Tesco", amount: 12,
                                      currency: "GBP", category: "Groceries", date: Date()))
        #expect(logged.receiptTitle("en") == logged.title("en"))
    }
}
