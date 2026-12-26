//
//  DateGroundingTodayBehaviorTests.swift
//  financeTests
//
//  把「日期接地」今天的行为钉住（方案 §2.3a 第 5 条）。⚠️ 这里钉的全部是**现有行为、下一版再议**，
//  不是「应该这样」：`DraftAudit.printedDates` / `scanNamedMonths` / `isDateGrounded` 只认一部分写法，
//  认不出的日期，模型答对了也会因为「原文里没有」被丢掉、落成今天（手机模型那条路今天也一样；
//  掌柜 AI 那条路共用同一段落点，所以同样）。以后谁改了日期接地，这里会红，红了先看是不是有意的。
//
//  钉的几条：
//    ① 德语 `14. Januar 2026`（日后带点）、西语 `14 de marzo de 2026` 认不出；
//       月名表只有英文，非英文月名只有「前 3 个字母恰好等于英文缩写」的偶然认得出；
//    ② 不带年份的日期认不出；
//    ③ 两个数都不超过 12 的日期一律按日在前读，月在前的读法不出现；
//    ④ 比手机时钟晚超过一天的日期被丢掉 —— 丢它的是 `TransactionDraft.parseAIDate`
//       （`guard date <= Date().addingTimeInterval(86_400)`），`printedDates` 收日期时要过它；
//       时钟是 `Date()`、不可注入，所以用 2100-01-01 和「今天 + 3 天」；
//    ⑤ 只印「昨天 / Yesterday」的页：`printedDates` 不认相对说法，模型若算出了 yyyy-MM-dd 会被丢，
//       答 none 则落成今天（落今天的那一步在 `SmartLedgerImageIntent.land` 的 `groundedDate ?? Date()`，
//       本文件后半的 `DateGroundingThroughLandTests` 经 `land` 钉住；本机草稿那条路 `heuristicDraft`
//       同样落今天，钉在前半）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 离今天 `days` 天的那一天，写成 `yyyy-MM-dd`（和 `DraftAudit.dateCandidates` 同一种写法）。
private func isoDay(offsetFromToday days: Int) -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = .current
    let day = Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date()
    return formatter.string(from: day)
}

struct DateGroundingTodayBehaviorTests {

    // MARK: ① 非英文的写法

    @Test("现有行为、下一版再议：德语「14. Januar 2026」（日后带点）认不出，模型答对了也不接地")
    func germanDotAfterTheDayIsNotRecognised() {
        let text = "Datum: 14. Januar 2026"
        #expect(DraftAudit.printedDates(in: text).isEmpty)
        #expect(!DraftAudit.isDateGrounded("2026-01-14", in: text))
    }

    @Test("现有行为、下一版再议：西语「14 de marzo de 2026」认不出，模型答对了也不接地")
    func spanishDeFormIsNotRecognised() {
        let text = "Fecha: 14 de marzo de 2026"
        #expect(DraftAudit.printedDates(in: text).isEmpty)
        #expect(!DraftAudit.isDateGrounded("2026-03-14", in: text))
    }

    @Test("现有行为、下一版再议：英文写法认得（对照组）；非英文月名只有前 3 个字母碰巧对上英文缩写的才认得")
    func namedMonthsOnlyKnowEnglishAbbreviations() {
        // 对照组：英文两种写法。
        #expect(DraftAudit.printedDates(in: "14 Mar 2026") == ["2026-03-14"])
        #expect(DraftAudit.printedDates(in: "Mar 14, 2026") == ["2026-03-14"])
        // 碰巧认得：「Januar」取前 3 个字母 jan。
        #expect(DraftAudit.printedDates(in: "14 Januar 2026") == ["2026-01-14"])
        // 认不出：前 3 个字母对不上，或者带了 A–Z 以外的字母（März 的 ä）。
        #expect(DraftAudit.printedDates(in: "14 Oktober 2026").isEmpty)
        #expect(DraftAudit.printedDates(in: "14 Dezember 2026").isEmpty)
        #expect(DraftAudit.printedDates(in: "14 Mai 2026").isEmpty)
        #expect(DraftAudit.printedDates(in: "14 März 2026").isEmpty)
    }

    // MARK: ② 不带年份

    @Test("现有行为、下一版再议：不带年份的日期认不出（14 Mar / Mar 14 / 14/03）")
    func datesWithoutAYearAreNotRecognised() {
        for text in ["14 Mar", "Mar 14", "14/03", "Fecha: 14/03"] {
            #expect(DraftAudit.printedDates(in: text).isEmpty)
        }
        #expect(!DraftAudit.isDateGrounded("2026-03-14", in: "Card payment 14 Mar"))
    }

    // MARK: ③ 两个数都不超过 12

    @Test("现有行为、下一版再议：两个数都不超过 12 的日期一律按日在前读，月在前的读法不出现")
    func bothNumbersUpTo12AreReadDayFirstOnly() {
        // 03/04/2025 = 4 月 3 日。美式印的 3 月 4 日，模型答 2025-03-04 会因为「原文里没有」被丢掉。
        #expect(DraftAudit.printedDates(in: "03/04/2025") == ["2025-04-03"])
        #expect(DraftAudit.isDateGrounded("2025-04-03", in: "03/04/2025"))
        #expect(!DraftAudit.isDateGrounded("2025-03-04", in: "03/04/2025"))
        // 12/03/2025 = 3 月 12 日，不是 12 月 3 日。
        #expect(DraftAudit.printedDates(in: "12/03/2025") == ["2025-03-12"])
        #expect(!DraftAudit.isDateGrounded("2025-12-03", in: "12/03/2025"))
    }

    // MARK: ④ 比手机时钟晚超过一天

    @Test("现有行为、下一版再议：比手机时钟晚超过一天的日期被丢掉 —— 丢它的是 parseAIDate")
    func datesMoreThanADayAheadOfTheClockAreDroppedByParseAIDate() {
        let threeDaysAhead = isoDay(offsetFromToday: 3)
        #expect(TransactionDraft.parseAIDate(threeDaysAhead) == nil)
        #expect(TransactionDraft.parseAIDate("2100-01-01") == nil)
        // 对照：今天的日期没问题。
        let today = isoDay(offsetFromToday: 0)
        #expect(TransactionDraft.parseAIDate(today) != nil)
    }

    @Test("现有行为、下一版再议：印在页上的远期日期进不了 printedDates，模型答对了也不接地")
    func printedFutureDatesNeverReachPrintedDates() {
        let threeDaysAhead = isoDay(offsetFromToday: 3)
        let booking = "Check-in \(threeDaysAhead)\nTotal £120.00"
        #expect(DraftAudit.printedDates(in: booking).isEmpty)
        #expect(!DraftAudit.isDateGrounded(threeDaysAhead, in: booking))

        let farFuture = "Next payment 2100-01-01"
        #expect(DraftAudit.printedDates(in: farFuture).isEmpty)
        #expect(!DraftAudit.isDateGrounded("2100-01-01", in: farFuture))

        // 对照：印着今天的日期是认得的。
        let today = isoDay(offsetFromToday: 0)
        #expect(DraftAudit.printedDates(in: "Date \(today)") == [today])
        #expect(DraftAudit.isDateGrounded(today, in: "Date \(today)"))
    }

    @Test("现有行为、下一版再议：本机草稿那条路碰到远期日期也落成今天")
    func heuristicDraftFallsBackToTodayForAFutureDate() {
        let draft = DraftAudit.heuristicDraft(ocrText: "Check-in 2100-01-01\nTotal £4.85")
        #expect(Calendar.current.isDateInToday(draft.date))
    }

    // MARK: ⑤ 只印「昨天 / Yesterday」

    @Test("现有行为、下一版再议：只印「昨天 / Yesterday」的页认不出日期；模型算出的 yyyy-MM-dd 被当成编的丢掉，答 none 才不丢")
    func relativeWordsAreNotDates() {
        let yesterday = isoDay(offsetFromToday: -1)
        for text in ["Yesterday 14:32\nCard payment\n£4.85", "昨天 14:32\n消费\n¥38.00"] {
            #expect(DraftAudit.printedDates(in: text).isEmpty)
            #expect(!DraftAudit.isDateGrounded(yesterday, in: text))
            // 模型答 none：接地校验放行，下游 parseAIDate("none") 是 nil，落成今天。
            #expect(DraftAudit.isDateGrounded("none", in: text))
        }
        #expect(TransactionDraft.parseAIDate("none") == nil)
    }

    @Test("现有行为、下一版再议：本机草稿那条路碰到「Yesterday」也落成今天")
    func heuristicDraftFallsBackToTodayForYesterday() {
        let draft = DraftAudit.heuristicDraft(ocrText: "Yesterday 14:32\nCard payment\nTotal £4.85")
        #expect(Calendar.current.isDateInToday(draft.date))
    }
}

// MARK: - 经 `SmartLedgerImageIntent.land` 钉住「落成今天」

@MainActor
private func dgWorld() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(for: schema,
                                       configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    let ctx = ModelContext(container)
    try TransactionManager.seedDefaultCategoriesIfEmpty(context: ctx)
    try ctx.save()
    return TransactionManager(context: ctx)
}

@MainActor
private func dgLand(_ manager: TransactionManager, date: String, text: String) async -> ScreenshotLanding {
    let result = AITransactionResult(merchant: "Corner Bakery", amount: 4.5, currency: "GBP",
                                     category: "Grocery", date: date, cardName: "none")
    return await SmartLedgerImageIntent.land(aiResult: result, aiFailure: nil, readBy: .onDevice,
                                             text: text, rawText: text, superscriptRestored: false,
                                             glyphVote: nil, manager: manager, homeCurrency: "GBP")
}

@Suite(.v7Serial) @MainActor
struct DateGroundingThroughLandTests {

    @Test("现有行为、下一版再议：只印「Yesterday」的页，模型答 none 或者算出昨天的日期，草稿的日期都落成今天")
    func aPageThatOnlyPrintsYesterdayLandsOnToday() async throws {
        let manager = try dgWorld()
        let text = "Corner Bakery\nYesterday 14:32\nTotal\t£4.50"

        let none = await dgLand(manager, date: "none", text: text)
        #expect(Calendar.current.isDateInToday(none.draft.date))

        // 模型自己算出了昨天的 yyyy-MM-dd：原文里没印，当成编的丢掉。
        let computed = await dgLand(manager, date: isoDay(offsetFromToday: -1), text: text)
        #expect(Calendar.current.isDateInToday(computed.draft.date))
        #expect(!Calendar.current.isDateInYesterday(computed.draft.date))
    }

    @Test("现有行为、下一版再议：页上印着比手机时钟晚好几天的日期，模型答对了，草稿的日期也落成今天")
    func aPrintedFutureDateLandsOnToday() async throws {
        let manager = try dgWorld()
        let threeDaysAhead = isoDay(offsetFromToday: 3)
        let text = "Corner Bakery\nCheck-in \(threeDaysAhead)\nTotal\t£4.50"

        let landing = await dgLand(manager, date: threeDaysAhead, text: text)
        #expect(Calendar.current.isDateInToday(landing.draft.date))
    }

    @Test("现有行为、下一版再议：德语「14. Januar 2026」，模型答对了，草稿的日期也落成今天")
    func aGermanDateWithADotLandsOnToday() async throws {
        let manager = try dgWorld()
        let text = "Corner Bakery\nDatum: 14. Januar 2026\nTotal\t£4.50"

        let landing = await dgLand(manager, date: "2026-01-14", text: text)
        #expect(Calendar.current.isDateInToday(landing.draft.date))
    }
}
