//
//  ShellMaintenanceTests.swift
//  financeTests · v7 导航壳（P1-N）
//
//  StreetMaintenance：步骤按顺序跑、一步失败不拦下一步、默认清单的顺序（契约 §5.0）、补章那一步从「上次补到的时刻」补到现在并写回。
//  ⚠️ 挂 `.v7Serial`：补章那条改 `StreetClock.now` 与 `StreetSettings.lastStampBackfillAt`（全局），用完复原。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct ShellMaintenanceTests {

    private struct Boom: Error {}

    @Test func stepsRunInOrderAndAFailureDoesNotStopTheRest() async throws {
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        var log: [String] = []
        let steps: [StreetMaintenance.Step] = [
            ("a", { _ in log.append("a") }),
            ("b", { _ in log.append("b"); throw Boom() }),
            ("c", { _ in log.append("c") }),
        ]
        let report = await StreetMaintenance.run(steps, context: context)
        #expect(log == ["a", "b", "c"])
        #expect(report.done == ["a", "c"])
        #expect(report.failed.map(\.name) == ["b"])
        #expect(report.finished != nil)
    }

    @Test func defaultStepsFollowTheContractOrder() {
        // 契约 §5.0：旧库清除 → 账单补打 → 电力续期 → 月结单补生成 → 补章 → 告示（+ AI 题）→ 换挂 / 里程碑 → 提醒 → 小组件 → 回执修剪 → 清没人用的照片（1.1，要在修剪之后）。
        #expect(StreetMaintenance.defaultSteps.map(\.name) ==
                ["legacyStorePurge", "bills", "powerRenew", "statements", "stampBackfill",
                 "bulletin", "bulletinAI", "itemsRollover", "milestones",
                 "warrantyArchive", "warrantyReminders", "dueBillReminders", "closeReminders", "widgetSnapshot", "historyTrim", "photoSweep"])
    }

    @Test func stampBackfillStepStampsReceiptsSinceTheLastRunAndWritesBack() async throws {
        let savedNow = StreetClock.now
        let savedMark = StreetSettings.lastStampBackfillAt
        defer {
            StreetClock.now = savedNow
            StreetSettings.lastStampBackfillAt = savedMark
        }
        var c = DateComponents()
        c.year = 2026; c.month = 11; c.day = 24; c.hour = 15; c.minute = 0
        let now = StreetClock.calendar.date(from: c)!
        StreetClock.now = { now }

        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        // 快捷指令直接写进来、没发事件的一张（半小时前）；和一张上次补章之前的旧票（不该补）。
        let fresh = Transaction(amount: 4.6, merchant: "Pret", date: now.addingTimeInterval(-1800), category: "Coffee",
                                createdAt: now.addingTimeInterval(-1800), source: ReceiptSource.shortcut)
        let old = Transaction(amount: 9, merchant: "Tesco", date: now.addingTimeInterval(-7200), category: "Groceries",
                              createdAt: now.addingTimeInterval(-7200), source: ReceiptSource.shortcut)
        context.insert(fresh)
        context.insert(old)
        try context.save()
        StreetSettings.lastStampBackfillAt = now.addingTimeInterval(-3600)

        let step = try #require(StreetMaintenance.defaultSteps.first { $0.name == "stampBackfill" })
        let report = await StreetMaintenance.run([step], context: context)
        #expect(report.failed.isEmpty)

        let awards = try context.fetch(FetchDescriptor<Award>())
        #expect(awards.contains { $0.sourceID == fresh.id })
        #expect(!awards.contains { $0.sourceID == old.id })
        #expect(StreetSettings.lastStampBackfillAt == now)
    }

    @Test func firstBackfillStartsFromNowAndStampsNothing() async throws {
        let savedNow = StreetClock.now
        let savedMark = StreetSettings.lastStampBackfillAt
        defer {
            StreetClock.now = savedNow
            StreetSettings.lastStampBackfillAt = savedMark
        }
        let now = Date(timeIntervalSince1970: 1_795_000_000)
        StreetClock.now = { now }
        StreetSettings.lastStampBackfillAt = nil

        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        context.insert(Transaction(amount: 3, merchant: "Pret", date: now.addingTimeInterval(-60), category: "Coffee",
                                   createdAt: now.addingTimeInterval(-60)))
        try context.save()

        let step = try #require(StreetMaintenance.defaultSteps.first { $0.name == "stampBackfill" })
        _ = await StreetMaintenance.run([step], context: context)
        #expect(try context.fetch(FetchDescriptor<Award>()).isEmpty)   // ⛔ 首跑不往前补
        #expect(StreetSettings.lastStampBackfillAt == now)
    }
}
