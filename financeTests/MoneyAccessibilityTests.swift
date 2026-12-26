import Testing
import Foundation
@testable import finance

@MainActor
struct MoneyAccessibilityTests {
    @Test("Negative single entries speak borrowed and received money, aggregates retain refund")
    func negativeDirections() {
        for lang in ["zh", "en", "fr", "de", "es", "pt"] {
            let amount = SignedAmountText.string(12.34, code: "GBP")
            #expect(SignedAmountText.spoken(-12.34, code: "GBP", lang: lang,
                                           entryKind: LedgerEntryKind.loanOut.rawValue)
                    == L("借入 \(amount)", "Borrowed \(amount)", lang))
            for kind in [LedgerEntryKind.loanRepay, .reimbursable] {
                #expect(SignedAmountText.spoken(-12.34, code: "GBP", lang: lang, entryKind: kind.rawValue)
                        == L("回款 \(amount)", "Money received \(amount)", lang))
            }
            #expect(SignedAmountText.spoken(-12.34, code: "GBP", lang: lang)
                    == L("退款 \(amount)", "Refund \(amount)", lang))
            #expect(SignedAmountText.spoken(12.34, code: "GBP", lang: lang,
                                           entryKind: LedgerEntryKind.loanOut.rawValue) == amount)
        }
    }

    private func snapshot(months: [Double]?, days: [Double]?, approx: Bool = false) throws -> OverviewWidgetSnapshot {
        let data = try JSONEncoder().encode(OverviewWidgetSnapshot.sample)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["writtenAt"] = Date(timeIntervalSince1970: 1_791_000_000).timeIntervalSinceReferenceDate
        object["language"] = "en"
        object["displayCurrency"] = "GBP"
        object["recentMonths"] = months.map { $0 as Any } ?? NSNull()
        object["last7Days"] = days.map { $0 as Any } ?? NSNull()
        object["barsApprox"] = approx
        return try JSONDecoder().decode(OverviewWidgetSnapshot.self,
                                        from: JSONSerialization.data(withJSONObject: object))
    }

    @Test("Trend summary uses the matching grain, dates, currency and approximation preference")
    func trendSummary() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let s = try snapshot(months: [5, 90, -12.34], days: [0, 4, 8, 3, 30, 2, -2], approx: true)
        let monthly = try #require(s.barsSpoken(for: .monthly, marksApprox: true, calendar: calendar))
        #expect(monthly.hasPrefix("Monthly trend:"))
        #expect(monthly.contains("Sep 2026"))
        #expect(monthly.contains("Oct 2026"))
        #expect(monthly.contains("≈ " + SignedAmountText.string(90, code: "GBP")))
        #expect(monthly.contains("Refund " + SignedAmountText.string(12.34, code: "GBP")))
        let hidden = try #require(s.barsSpoken(for: .monthly, marksApprox: false, calendar: calendar))
        #expect(!hidden.contains("≈"))
        let daily = try #require(s.barsSpoken(for: .daily, marksApprox: true, calendar: calendar))
        #expect(daily.hasPrefix("Last 7 days."))
        #expect(daily.contains(SignedAmountText.string(30, code: "GBP")))
        #expect(!daily.contains("≈"))
        let absent = try snapshot(months: nil, days: [1, 2])
        #expect(absent.barsSpoken(for: .monthly, marksApprox: true, calendar: calendar) == nil)
        #expect(absent.barsSpoken(for: .daily, marksApprox: true, calendar: calendar) == nil)
    }
}
