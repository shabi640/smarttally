//
//  StreetSettingsTests.swift
//  financeTests · v7 数据层（P0-C1）—— 设置的默认值、读写、billingDay / homeCurrency 与 1.0 同源
//
//  ⚠️ 动的是真存储（App Group suite + .standard），每条测试进出都存档 / 复原。
//

import Testing
import Foundation
@testable import finance

extension StreetDomainTests {

@Suite("StreetSettings")
struct SettingsTests {

    /// 存档 → 跑 → 复原（suite 里 v7 的键 + .standard 里的两格）。
    private func withCleanSettings(_ body: () throws -> Void) rethrows {
        let suite = StreetSettings.defaults
        let standard = StreetSettings.sharedSourceDefaults
        let savedSuite = StreetSettings.Key.all.map { ($0, suite.object(forKey: $0)) }
        let savedPeriod = standard.object(forKey: MonthPeriod.storageKey)
        let savedCurrency = standard.object(forKey: HomeCurrency.storageKey)
        defer {
            for (key, value) in savedSuite {
                if let value { suite.set(value, forKey: key) } else { suite.removeObject(forKey: key) }
            }
            if let savedPeriod { standard.set(savedPeriod, forKey: MonthPeriod.storageKey) }
            else { standard.removeObject(forKey: MonthPeriod.storageKey) }
            if let savedCurrency { standard.set(savedCurrency, forKey: HomeCurrency.storageKey) }
            else { standard.removeObject(forKey: HomeCurrency.storageKey) }
        }
        StreetSettings.resetAll()
        standard.removeObject(forKey: MonthPeriod.storageKey)
        standard.removeObject(forKey: HomeCurrency.storageKey)
        try body()
    }

    @Test func defaults() {
        withCleanSettings {
            #expect(StreetSettings.billingDay == 1)
            #expect(StreetSettings.closeReminderOn)
            #expect(StreetSettings.boardWeeklyRefreshOn)
            #expect(StreetSettings.locationOnReceipts)
            #expect(StreetSettings.lateEntryStamps)
            #expect(StreetSettings.firstOpenAt == nil)
            #expect(StreetSettings.onboardingCompletedAt == nil)
            #expect(StreetSettings.legacyPurgedAt == nil)
            #expect(StreetSettings.lastBillsRunAt == nil)
            #expect(StreetSettings.lastBoardWeekKey == nil)
            #expect(StreetSettings.lastStatementPeriodKey == nil)
            #expect(StreetSettings.lastLedgerReplacedAt == nil)
            #expect(StreetSettings.photoSweepFirstReachedAt == nil)
            let home = StreetSettings.homeCurrency
            #expect(home.count == 3)
            #expect(home == home.uppercased())
            #expect(home == HomeCurrency.systemDefault)
            #expect(StreetSettings.appGroupID == "group.personal.finance")
            #expect(StreetSettings.appGroupID == WidgetSnapshotStore.appGroupID)
        }
    }

    @Test func readWriteRoundTrip() {
        withCleanSettings {
            let t = V7Test.date(2026, 8, 1, 10, 0)
            StreetSettings.closeReminderOn = false
            StreetSettings.locationOnReceipts = false
            StreetSettings.firstOpenAt = t
            StreetSettings.lastBoardWeekKey = "2026-W48"
            StreetSettings.lastStatementPeriodKey = "2026-10"
            #expect(!StreetSettings.closeReminderOn)
            #expect(!StreetSettings.locationOnReceipts)
            #expect(StreetSettings.boardWeeklyRefreshOn)
            #expect(StreetSettings.firstOpenAt == t)
            #expect(StreetSettings.lastBoardWeekKey == "2026-W48")
            #expect(StreetSettings.defaults.string(forKey: StreetSettings.Key.lastStatementPeriodKey) == "2026-10")
            StreetSettings.firstOpenAt = nil
            #expect(StreetSettings.firstOpenAt == nil)
            StreetSettings.resetAll()
            #expect(StreetSettings.closeReminderOn)
            #expect(StreetSettings.lastBoardWeekKey == nil)
        }
    }

    /// 1.1 拿掉了音效开关；升级上来的手机 suite 里还留着 `v7.soundOn`，`resetAll` 要顺手把它清掉。
    @Test func resetAllAlsoClearsTheRetiredSoundKey() {
        withCleanSettings {
            let legacyKey = "v7.soundOn"
            StreetSettings.defaults.set(false, forKey: legacyKey)
            #expect(StreetSettings.defaults.object(forKey: legacyKey) != nil)
            StreetSettings.resetAll()
            #expect(StreetSettings.defaults.object(forKey: legacyKey) == nil)
        }
    }

    @Test func billingDaySharesMonthPeriodStorage() {
        withCleanSettings {
            let standard = StreetSettings.sharedSourceDefaults
            StreetSettings.billingDay = 20
            #expect(MonthPeriod.current == 20)
            #expect(MonthPeriod.current(standard) == 20)
            #expect(standard.integer(forKey: MonthPeriod.storageKey) == 20)
            MonthPeriod.set(15, standard)
            #expect(StreetSettings.billingDay == 15)
            StreetSettings.billingDay = 1
            #expect(standard.object(forKey: MonthPeriod.storageKey) == nil)
            #expect(MonthPeriod.current == MonthPeriod.natural)
            // 月底档：E1 让 MonthPeriod 认到 31（短月钳到月底），两边读出来都是 31。
            StreetSettings.billingDay = 31
            #expect(StreetSettings.billingDay == 31)
            #expect(MonthPeriod.current == 31)
            StreetSettings.billingDay = 40
            #expect(StreetSettings.billingDay == 1)
            #expect(standard.object(forKey: MonthPeriod.storageKey) == nil)
        }
    }

    @Test func homeCurrencySharesHomeCurrencyStorage() {
        withCleanSettings {
            StreetSettings.homeCurrency = "jpy"
            #expect(StreetSettings.homeCurrency == "JPY")
            #expect(HomeCurrency.current == "JPY")
            HomeCurrency.set("EUR")
            #expect(StreetSettings.homeCurrency == "EUR")
            StreetSettings.homeCurrency = "not a code"
            #expect(StreetSettings.homeCurrency == "EUR")
        }
    }

    @Test func fixtureAppliesMockupSettings() {
        withCleanSettings {
            StreetSettings.locationOnReceipts = false
            StreetSettings.billingDay = 20
            MockupFixture.apply(settings: ())
            #expect(StreetSettings.billingDay == 1)
            #expect(StreetSettings.homeCurrency == "GBP")
            #expect(StreetSettings.locationOnReceipts)
            #expect(StreetSettings.firstOpenAt == MockupFixture.firstOpenAt)
            #expect(StreetSettings.lastBoardWeekKey == "2026-W48")
        }
    }
}
}
