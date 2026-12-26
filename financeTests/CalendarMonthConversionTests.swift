import Testing
@testable import finance

struct CalendarMonthConversionTests {
    private let table = ExchangeRateTable.sanitized(base: "GBP", day: "2026-10-02",
                                                  quoteDate: "2026-10-02", rawRates: ["EUR": 1.2])

    @Test func singleCurrencyStaysOriginalEvenWithRates() {
        #expect(CalendarMonthConversion.resolve(currencies: ["EUR"], target: "GBP", table: table) == nil)
    }

    @Test func missingTableStaysOriginal() {
        #expect(CalendarMonthConversion.resolve(currencies: ["GBP", "EUR"], target: "GBP", table: nil) == nil)
    }

    @Test func oneMissingRateRejectsTheWholeMonth() {
        #expect(CalendarMonthConversion.resolve(currencies: ["GBP", "EUR", "CHF"], target: "GBP", table: table) == nil)
    }

    @Test func completeMonthUsesTheSameTableAndTarget() throws {
        let resolved = try #require(CalendarMonthConversion.resolve(currencies: ["GBP", "EUR"], target: "GBP", table: table))
        #expect(resolved.target == "GBP")
        #expect(resolved.table == table)
    }
}
