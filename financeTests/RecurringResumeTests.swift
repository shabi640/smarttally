import Foundation
import SwiftData
import Testing
@testable import finance

@MainActor
struct RecurringResumeTests {
    private let cal = Calendar.current
    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9) throws -> Date {
        try #require(cal.date(from: DateComponents(year: y, month: m, day: d, hour: h)))
    }

    @Test("暂停恢复跳过旧周期和今天，月末锚日保留")
    func futureCadenceAndAnchor() throws {
        let january = try date(2026, 1, 31)
        let october = try TransactionManager.nextFutureDueDate(january, period: "monthly",
            anchorDay: 31, asOf: date(2026, 10, 2), calendar: cal)
        #expect(october == (try date(2026, 10, 31)))
        let november = try TransactionManager.nextFutureDueDate(october, period: "monthly",
            anchorDay: 31, asOf: date(2026, 10, 31, 8), calendar: cal)
        #expect(november == (try date(2026, 11, 30)))
        let weekly = try TransactionManager.nextFutureDueDate(date(2026, 9, 4), period: "weekly",
            anchorDay: 4, asOf: date(2026, 10, 2), calendar: cal)
        #expect(weekly == (try date(2026, 10, 9)))
        let yearly = try TransactionManager.nextFutureDueDate(date(2024, 2, 29), period: "yearly",
            anchorDay: 29, asOf: date(2027, 3, 1), calendar: cal)
        #expect(yearly == (try date(2028, 2, 29)))
    }

    @Test("未来日期原样保留，坏日期和周期拒绝")
    func futureAndInvalidInput() throws {
        let future = try date(2026, 12, 31)
        #expect(try TransactionManager.nextFutureDueDate(future, period: "monthly", anchorDay: 31,
            asOf: date(2026, 10, 2), calendar: cal) == future)
        #expect(throws: LedgerIntentError.self) {
            try TransactionManager.nextFutureDueDate(future, period: "daily", anchorDay: 31,
                asOf: date(2026, 10, 2), calendar: cal)
        }
        #expect(throws: LedgerIntentError.self) {
            try TransactionManager.nextFutureDueDate(Date(timeIntervalSinceReferenceDate: .nan),
                period: "monthly", anchorDay: 31, asOf: future, calendar: cal)
        }
    }

    @Test("只在暂停转启用时推进，落库后没有补记旧账")
    func managerTransitionOnlyAndNoCatchupWrites() throws {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let manager = TransactionManager(context: ModelContext(container))
        let past = try date(2026, 1, 31)
        let template = try manager.addTemplate(merchant: "Rent", amount: 800, currency: "GBP",
            categoryName: nil, period: "monthly", nextDueDate: past)
        func update(active: Bool) throws {
            try manager.updateTemplate(template, merchant: template.merchant, amount: template.amount,
                currency: template.currency, categoryName: nil, period: template.period,
                nextDueDate: template.nextDueDate, isActive: active, asOf: date(2026, 10, 2))
        }
        try update(active: true)
        #expect(template.nextDueDate == past)
        try update(active: false)
        #expect(template.nextDueDate == past)
        try update(active: true)
        let stored = ModelContext(container)
        let restored = try #require(stored.fetch(FetchDescriptor<RecurringTemplate>()).first)
        #expect(restored.isActive)
        #expect(restored.anchorDay == 31)
        #expect(restored.nextDueDate == (try date(2026, 10, 31)))
        #expect(try stored.fetchCount(FetchDescriptor<Transaction>()) == 0)
    }
}
