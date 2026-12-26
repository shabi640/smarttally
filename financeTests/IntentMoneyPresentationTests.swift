import AppIntents
import Foundation
import Testing
@testable import finance

@MainActor
struct IntentMoneyPresentationTests {
    private let date = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("截图确认/保存按钮/一句话确认/钱包回执共用地区口径，币种与金额原样传入",
          arguments: ["en_GB", "en_PT", "de_CH", "fr_FR", "ja_JP"],
                     ["zh-Hans", "en", "de", "fr", "es", "pt"])
    func localeAndLanguageAreIndependent(_ localeID: String, _ lang: String) throws {
        let locale = Locale(identifier: localeID)
        let values: [(String, Double)] = [("GBP", 1234.56), ("EUR", -19.9),
            ("USD", 1234.5), ("JPY", 1234), ("KWD", 12.345), ("GBP", 0), ("EUR", -0.0001)]
        for (code, amount) in values {
            let formatter = MoneyFormatter.makeFormatter(code: code, locale: locale)
            let expected = MoneyFormatter.string(amount, code: code, using: formatter)
            var seenAmounts: [Double] = []
            var seenCodes: [String] = []
            let money: (Double, String) -> String = { value, currency in
                seenAmounts.append(value)
                seenCodes.append(currency)
                return MoneyFormatter.string(value, code: currency, using: formatter)
            }
            let draft = TransactionDraft(amount: amount, currency: code, merchant: "Corner shop",
                                         categoryName: "Uncategorized", date: date)
            let image = SmartLedgerImageIntent.summaryText(draft, lang: lang, using: money)
            let receipt = LogWalletTransactionIntent.receiptBody(merchant: draft.merchant,
                currency: code, amount: amount, category: draft.categoryName, date: date,
                lang: lang, using: money)
            let sentence = LogSentenceIntent.summaryText(
                LedgerSentenceDraft(merchant: draft.merchant, amount: amount, currency: code,
                                    category: draft.categoryName), lang: lang, now: date, using: money)
            let store = DraftEditStore()
            let audit = DraftAudit(suspicions: [], candidates: [:], tier: .zero,
                                   focus: nil, blocksRuleLearning: false)
            let token = store.open(draft: draft, audit: audit)
            let session = try #require(store.session(token))
            let menu = ConfirmChoiceMenu.build(session, round: 1, maxRounds: 4,
                                               lang: lang, using: money)
            let save = try #require(menu.rows.first { $0.action == .save })
            #expect(String(localized: save.option.title)
                    == SmartLedgerImageIntent.saveAppearance(amountText: expected, stuck: nil,
                                                             hasOffer: false, lang: lang).title)
            for text in [image, receipt, sentence] {
                let amountLine = text.split(separator: "\n").first { $0.hasPrefix("💰 ") }
                #expect(amountLine.map(String.init) == "💰 " + expected)
            }
            #expect(image == receipt)
            #expect(seenAmounts == Array(repeating: amount, count: 4))
            #expect(seenCodes == Array(repeating: code, count: 4))
            #expect(formatter.currencyCode == code)
            #expect(store.session(token)?.draft.amount == amount)
            #expect(store.session(token)?.draft.currency == code)
        }
    }

    @Test("生产默认读口等于共享MoneyFormatter，退款保留真实减号")
    func defaultOutletsUseTheSharedFormatter() {
        let amount = -1234.56
        let code = "USD"
        let expected = "💰 " + MoneyFormatter.string(amount, code: code)
        let draft = TransactionDraft(amount: amount, currency: code, merchant: "Refund shop",
                                     categoryName: "Uncategorized", date: date)
        let image = SmartLedgerImageIntent.summaryText(draft, lang: "en")
        let receipt = LogWalletTransactionIntent.receiptBody(merchant: draft.merchant,
            currency: code, amount: amount, category: draft.categoryName, date: date, lang: "en")
        let sentence = LogSentenceIntent.summaryText(LedgerSentenceDraft(
            merchant: draft.merchant, amount: amount, currency: code), lang: "en", now: date)
        for text in [image, receipt, sentence] {
            #expect(text.contains(expected))
            #expect(text.contains(MoneyFormatter.minusSign))
        }
    }
}
