//
//  AssistantFixesB095Tests.swift
//  financeTests
//
//  2026-10-13 · B095 ②③ 的会红读者（release-followup assistant-fixes 单元）。
//  ② 批量删除点了一段读不出来的时段 ⇒ `.unreadableDeletePeriod`（修前落默认 thisPeriod，删除卡把「上上周」换成「本期」）；
//  ③ 「刚才那笔」原话点的时段与回执日期对不上（或读不出）⇒ `.receiptPeriodMismatch`（修前照删 / 照改回执那一笔）。
//  证据：`docs/validation/release-followup-2026-10-11/assistant-fixes/`。
//

import Foundation
import SwiftData
import Testing
@testable import finance

// MARK: - ② 批量删除 · 时段读不出就拒

struct BulkDeleteUnreadablePeriodTests {

    @Test("批量删除点了一段读不出来的时段 ⇒ unreadableDeletePeriod（⛔ 不再落默认本期）", arguments: [
        "把上上周所有 Tesco 的账都删掉",
        "前天所有滴滴的账都删掉",
        "delete all my Tesco entries from the week before last",
        "把 3 月所有星巴克的账都删掉",
        "删掉最近 7 天所有 Uber 的账",
        "上上週所有星巴克的账都删掉",   // 繁体时段词走折叠那一路（B069 cc-07 同一份判据）
    ])
    func unreadablePeriodRefusesTheDelete(_ text: String) {
        let request = LedgerEditRules.resolve(utterance: text, raw: [:], merchants: ["Tesco", "滴滴", "星巴克", "Uber"])
        #expect(request.action == .delete, "前提变了：不再读成删除")
        #expect(request.hasUnreadablePeriod)
        #expect(LedgerEditRules.unsupported(request) == .unreadableDeletePeriod)
    }

    /// 话术点名的八个说法（第二稿，`editRefusalText(.unreadableDeletePeriod)` 六语逐字引着它们）**真的读得出**：
    /// 时段先验给出那一档、且不算「读不出的时段」。⛔ 话术里加一个说法之前先让它在这里绿。
    /// 中文 / 英文取自 `SmartSettingsView` 的那一句，四语取自 `translations/*.part89.json` 的那一句（小写、逐字）。
    static let namedPeriods: [(phrase: String, period: LedgerQueryPeriod)] = [
        ("今天", .today), ("昨天", .yesterday), ("本周", .thisWeek), ("上周", .lastWeek),
        ("本月", .thisPeriod), ("上个月", .lastPeriod), ("今年", .thisYear), ("去年", .lastYear),
        ("today", .today), ("yesterday", .yesterday), ("this week", .thisWeek), ("last week", .lastWeek),
        ("this month", .thisPeriod), ("last month", .lastPeriod), ("this year", .thisYear), ("last year", .lastYear),
        ("aujourd’hui", .today), ("hier", .yesterday), ("cette semaine", .thisWeek), ("la semaine dernière", .lastWeek),
        ("ce mois-ci", .thisPeriod), ("le mois dernier", .lastPeriod), ("cette année", .thisYear), ("l’année dernière", .lastYear),
        ("heute", .today), ("gestern", .yesterday), ("diese woche", .thisWeek), ("letzte woche", .lastWeek),
        ("diesen monat", .thisPeriod), ("letzten monat", .lastPeriod), ("dieses jahr", .thisYear), ("letztes jahr", .lastYear),
        ("hoy", .today), ("ayer", .yesterday), ("esta semana", .thisWeek), ("la semana pasada", .lastWeek),
        ("este mes", .thisPeriod), ("el mes pasado", .lastPeriod), ("este año", .thisYear), ("el año pasado", .lastYear),
        ("hoje", .today), ("ontem", .yesterday), ("esta semana", .thisWeek), ("a semana passada", .lastWeek),
        ("este mês", .thisPeriod), ("o mês passado", .lastPeriod), ("este ano", .thisYear), ("o ano passado", .lastYear),
    ]

    @Test("话术点名的八个说法六语都读得出（第二稿：⛔ 不再教「按整天、整周或整月说」）")
    func namedPeriodsAreReadable() {
        #expect(Self.namedPeriods.count == 48)
        for (phrase, period) in Self.namedPeriods {
            let read = LedgerQueryRules.periodPrior(phrase)
            if read != period {
                Issue.record("「\(phrase)」读成 \(String(describing: read))，话术说它是 \(period)")
            }
            if LedgerQueryRules.mentionsUnsupportedPeriod(phrase) {
                Issue.record("「\(phrase)」被当成读不出的时段 —— 话术点名了一个照着说也被拒的说法")
            }
        }
    }

    /// 中英两语整句照旧：点名的八个说法放进同一句批量删除里，读成那一档、零拒绝（⛔ 不是 `.unreadableDeletePeriod`）。
    @Test("中英整句：八个说法放进批量删除照旧读得出、零拒绝", arguments: [
        ("把今天所有星巴克的账都删掉", LedgerQueryPeriod.today), ("把昨天所有星巴克的账都删掉", .yesterday),
        ("把本周所有星巴克的账都删掉", .thisWeek), ("上周所有星巴克的账都删掉", .lastWeek),
        ("把本月所有星巴克的账都删掉", .thisPeriod), ("把上个月所有星巴克的账都删掉", .lastPeriod),
        ("把今年所有星巴克的账都删掉", .thisYear), ("把去年所有星巴克的账都删掉", .lastYear),
        ("delete all my Starbucks entries from today", .today),
        ("delete all my Starbucks entries from yesterday", .yesterday),
        ("delete all my Starbucks entries from this week", .thisWeek),
        ("delete all my Starbucks entries from last week", .lastWeek),
        ("delete all my Starbucks entries from this month", .thisPeriod),
        ("delete all my Starbucks entries from last month", .lastPeriod),
        ("delete all my Starbucks entries from this year", .thisYear),
        ("delete all my Starbucks entries from last year", .lastYear),
    ])
    func namedPeriodsWorkInABulkDelete(_ text: String, _ period: LedgerQueryPeriod) {
        let request = LedgerEditRules.resolve(utterance: text, raw: [:], merchants: ["Starbucks", "星巴克"])
        #expect(request.action == .delete)
        #expect(request.period == period)
        #expect(request.merchant != nil)
        #expect(!request.hasUnreadablePeriod)
        #expect(LedgerEditRules.unsupported(request) == nil)
    }

    /// ⭐ 2026-10-19 B097 ② 改判（原碑：「⛔ 只管删除：改分类 / 打标记这些可撤销的档维持现状（落本期、卡上印着时段 —— 已裁定的边界）」）：
    ///    可撤销的档同一条判据、另一格拒绝 —— `hasUnreadablePeriod` 仍只给删除（B095 ② 的话术逐字不变），
    ///    删除以外的动作记在 `hasUnsupportedPeriod`、读成 `.unsupportedPeriod`（读者 `EditUnsupportedPeriodTests`）。
    @Test("可撤销的档：诱饵改分类不再落本期，落 unsupportedPeriod（删除那一格照旧只给删除）")
    func reversibleActionsKeepTheDefault() {
        let request = LedgerEditRules.resolve(utterance: "把上上周所有 Tesco 改成日用", raw: [:],
                                              categories: ["日用"], merchants: ["Tesco"])
        #expect(request.action == .recategorize)
        #expect(!request.hasUnreadablePeriod)
        #expect(request.hasUnsupportedPeriod)
        #expect(request.period == .thisPeriod)
        #expect(LedgerEditRules.unsupported(request) == .unsupportedPeriod)
    }

    /// 两个新档的 rawValue 与别的拒绝表不重名（话术各张 switch 各管各的）。
    @Test("新档的 rawValue 不与别的拒绝表重名")
    func rawValueIsUnique() {
        let edit = LedgerEditRefusal.unreadableDeletePeriod.rawValue
        let ref = EntryRefRefusal.receiptPeriodMismatch.rawValue
        #expect(!LedgerQueryRefusal.allCases.map(\.rawValue).contains(edit))
        #expect(!EntryRefRefusal.allCases.map(\.rawValue).contains(edit))
        #expect(!LedgerEditRefusal.allCases.map(\.rawValue).contains(ref))
        #expect(!LedgerQueryRefusal.allCases.map(\.rawValue).contains(ref))
    }
}

// MARK: - ③ 「刚才那笔」· 时段否决

/// 时间钉死：2026-10-14（周三）12:00，伦敦时区、周一为一周之首、账单周期从 1 号起。
/// 上周 = 10-05（周一）… 10-12（周一，不含）。
private enum FixedClock {
    static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/London")!
        cal.firstWeekday = 2
        return cal
    }
    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }
    static var now: Date { date(2026, 10, 14) }
}

struct ReceiptPeriodVetoRuleTests {

    private func vetoes(_ text: String, action: EntryEditAction = .deleteOne, receipt: Date) -> Bool {
        EntryEditRules.receiptPeriodVetoes(text, action: action, receiptDate: receipt,
                                           now: FixedClock.now, calendar: FixedClock.calendar, startDay: 1)
    }

    @Test("说了时段：回执日期在那一段里才放行")
    func periodMustContainTheReceipt() {
        let today = FixedClock.date(2026, 10, 14)
        let lastWeek = FixedClock.date(2026, 10, 7)
        #expect(vetoes("把上周那笔删了", receipt: today), "回执是今天，「上周那笔」应当拒")
        #expect(!vetoes("把上周那笔删了", receipt: lastWeek))
        #expect(!vetoes("把今天那笔删了", receipt: today))
        #expect(vetoes("把昨天那笔改成 65", action: .setAmount, receipt: today))
        #expect(!vetoes("这个月那笔应该是 4.5", action: .setAmount, receipt: today))
    }

    @Test("说了一段读不出来的时段 ⇒ 拒（诱饵 / 滚动天窗 / 具体日期）", arguments: [
        "把上上周那笔删了", "把前天那笔删了", "delete the entry from the week before last", "把 3 月那笔删了",
    ])
    func unreadablePeriodVetoes(_ text: String) {
        #expect(vetoes(text, receipt: FixedClock.date(2026, 10, 14)))
    }

    /// ⚠️ **已知边界**（第二稿写进证据 README）：「今天记的那笔」里的「今天」若指的是**记账那一刻**、而回执那一行的
    /// **交易日期**是更早的一天（今天补记了一笔上周的账），时段闸按交易日期判 ⇒ 拒。方向安全：只拒、不删错 ——
    /// 用户换一句「把刚才那笔删了」（不说时段）照旧落到回执那一笔。⚠️ 这道闸刻意只读交易日期 `date`：
    /// 改成也认记账时刻（`Transaction.createdAt`，旧行迁移时回填成 `date`）是另一个裁定，本单元不做。
    @Test("已知边界：今天补记的上周那笔，说「今天记的那笔」会被时段闸拒（方向安全）")
    func loggedTodayButDatedEarlierIsRefused() {
        let receiptDatedLastWeek = FixedClock.date(2026, 10, 7)
        #expect(vetoes("把今天记的那笔删了", receipt: receiptDatedLastWeek))
        #expect(!vetoes("把刚才那笔删了", receipt: receiptDatedLastWeek))
    }

    @Test("没说时段 ⇒ 不否决（⛔ 时段不是一维，这道闸只管说了的那一种）", arguments: [
        "把刚才那笔删了", "那笔应该是 4.5 不是 45", "delete that entry",
    ])
    func noPeriodNoVeto(_ text: String) {
        #expect(!vetoes(text, receipt: FixedClock.date(2026, 10, 1)))
    }

    /// ⛔ 保修那一档不过这道闸：「保修到 2029 年 3 月」里的年月是期限，不是那一笔的日期。
    @Test("⛔ 保修句零误拒：同一句话换成删除才会被否决")
    func warrantyIsExempt() {
        let receipt = FixedClock.date(2026, 10, 14)
        for text in ["这台冰箱保修到 2029 年 3 月", "warranty until March 2029"] {
            #expect(!vetoes(text, action: .setWarranty, receipt: receipt), "「\(text)」：保修句被时段闸拒了")
            #expect(vetoes(text, action: .deleteOne, receipt: receipt), "前提：这句话的年月对删除档是一段读不出的时段")
        }
    }
}

@MainActor
struct ReceiptPeriodVetoPlanTests {

    private func makeManager() throws -> (TransactionManager, () -> Void) {
        let domain = "ReceiptPeriodVetoPlanTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        return (TransactionManager(context: ModelContext(container), defaults: defaults),
                { defaults.removePersistentDomain(forName: domain) })
    }

    @Test("回执日期不在原话的时段里 ⇒ refusedRef(.receiptPeriodMismatch)，⛔ 不改选同时段的另一笔")
    func mismatchRefusesWithoutChoosingAnother() throws {
        let (manager, cleanup) = try makeManager()
        defer { cleanup() }
        let lastWeekRow = try manager.save(amount: 9, currency: "GBP", merchant: "Pret",
                                           date: FixedClock.date(2026, 10, 7)).transaction
        let receipt = try manager.save(amount: 12.5, currency: "GBP", merchant: "Tesco",
                                       date: FixedClock.date(2026, 10, 14)).transaction
        let request = EntryEditRequest(action: .deleteOne, ref: .justLogged(receipt.id))
        let outcome = manager.singleEntryPlan(request, utterance: "把上周那笔删了", now: FixedClock.now,
                                             calendar: FixedClock.calendar, startDay: 1)
        guard case .refusedRef(let reason) = outcome else {
            Issue.record("时段对不上的回执没被拒：\(outcome)")
            return
        }
        #expect(reason.refusal == .receiptPeriodMismatch)
        #expect(manager.transaction(id: lastWeekRow.id) != nil)
        #expect(manager.transaction(id: receipt.id) != nil)
        // 时段对得上 / 没说时段：照旧递上回执那一笔。
        for text in ["把今天那笔删了", "把刚才那笔删了"] {
            guard case .ready(let plan) = manager.singleEntryPlan(request, utterance: text, now: FixedClock.now,
                                                                  calendar: FixedClock.calendar, startDay: 1) else {
                Issue.record("「\(text)」：时段对得上 / 没说时段却被拒了")
                continue
            }
            #expect(plan.entryID == receipt.id)
        }
        // 读不出的时段：同样拒。
        guard case .refusedRef(let unreadable) = manager.singleEntryPlan(request, utterance: "把上上周那笔删了",
                                                                         now: FixedClock.now,
                                                                         calendar: FixedClock.calendar,
                                                                         startDay: 1) else {
            Issue.record("读不出的时段没被拒")
            return
        }
        #expect(unreadable.refusal == .receiptPeriodMismatch)
    }
}
