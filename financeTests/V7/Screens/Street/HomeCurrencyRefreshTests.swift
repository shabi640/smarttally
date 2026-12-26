//
//  HomeCurrencyRefreshTests.swift
//  financeTests · 换了主币种之后街区当场跟着变（领班 2026-12-06 · W21）
//
//  毛病：设置里换主币种（E5）之后，街区首页（A1 / A29）的币种和数还是旧的，最久约一分钟、或下一次存库才对上
//  （`SettingsActions.setHomeCurrency` 只发 `settingsChanged`、不存库；`StreetHome` 只在出现时、`ModelContext.didSave`、每 30 秒看钟时重读）。
//  修法：`StreetHome` 用 `@AppStorage` 盯存储本身（`StreetHomeWatch`：主币种那一格的键 + store），不盯某一个写入口。
//  视图盯着变这一截没法在单测里托起来，由界面测试 `RulingsQ300UITests.testHomeCurrencyChangeShowsOnTheStreetRightAway` 钉；
//  这里钉能单测的三截：
//  ① 视图盯的键 + store 和 `StreetSettings.homeCurrency` 真正写的是同一格，且每个写入口（设置 E5 / 备份恢复 / 新手引导）写的都是它
//     —— 以后谁挪了存储位置、或另开一份存储，这条会红；
//  ② 写完那一格、不存库，`StreetHomeModel.load` 当场给出新币种的数（视图重读时调的就是它）；
//  ③ 小组件：快照读的是同一格；`settingsChanged` 事件会让快照写手去抖后重写（事件那一半原来没有单测钉着）；
//  ④ 22:00 收摊通知：今晚那条标题里的金额按现在的主币种算；换主币种发的 `settingsChanged` 会让通知引擎重排（原来只认提醒开关）。
//     真的通知中心不碰（同 `NotificationEngineTests`）：测「哪些键要重排」`reschedulesClose` 和「排成什么样」`currentClosePlan`（`schedule22` 排的就是它）。
//  跑法：`bash scripts/v7/test.sh financeTests/HomeCurrencyRefreshTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.serialized, .v7Serial)
@MainActor
struct HomeCurrencyRefreshTests {

    // MARK: - ① 盯的是同一格

    @Test func theViewWatchesTheCellStreetSettingsReadsAndWrites() {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }

        #expect(StreetHomeWatch.homeCurrencyKey == HomeCurrency.storageKey)
        #expect(StreetHomeWatch.homeCurrencyKey == "homeCurrency")
        #expect(StreetHomeWatch.homeCurrencyStore === StreetSettings.sharedSourceDefaults)
        #expect(StreetHomeWatch.homeCurrencyStore === UserDefaults.standard)       // 1.0 的 `HomeCurrency.current` 读的也是它

        StreetSettings.homeCurrency = "HKD"
        #expect(StreetHomeWatch.homeCurrencyStore.string(forKey: StreetHomeWatch.homeCurrencyKey) == "HKD")
        #expect(HomeCurrency.current == "HKD")
        StreetSettings.homeCurrency = "JPY"
        #expect(StreetHomeWatch.homeCurrencyStore.string(forKey: StreetHomeWatch.homeCurrencyKey) == "JPY")
    }

    @Test func everyWriteEntranceMovesTheWatchedCell() throws {
        let w = try StreetWorld(fixture: false)
        defer { w.tearDown() }
        func watched() -> String? {
            StreetHomeWatch.homeCurrencyStore.string(forKey: StreetHomeWatch.homeCurrencyKey)
        }

        // 设置 E5「就 …」
        #expect(SettingsActions.setHomeCurrency("HKD", context: w.ctx))
        #expect(watched() == "HKD")
        #expect(StreetSettings.homeCurrency == "HKD")

        // 备份恢复（`BackupSettings.apply`）：先存库、后写这一格 —— 所以只盯 `didSave` 会漏
        let changed = ExportEngine.BackupSettings(homeCurrency: "EUR").apply()
        #expect(changed == ["homeCurrency"])
        #expect(watched() == "EUR")
        #expect(StreetSettings.homeCurrency == "EUR")

        // 新手引导 53「开街」
        OnboardingProgress.openStreet(currency: "usd", router: AppRouter(onboarding: .start), context: w.ctx)
        #expect(watched() == "USD")
        #expect(StreetSettings.homeCurrency == "USD")
    }

    // MARK: - ② 不存库，重读就是新币种

    @Test func theStreetModelShowsTheNewCurrencyRightAfterTheWriteWithoutAnySave() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        try w.ctx.save()
        let before = w.home()
        #expect(before.currency == "GBP")
        #expect(before.isHome)
        #expect(before.today.big == StreetMoney.exact(49.5, "GBP"))                  // 稿图 01：今天三张、£49.50

        #expect(SettingsActions.setHomeCurrency("HKD", context: w.ctx))
        #expect(w.ctx.hasChanges == false)                                           // 没有任何存库：靠的就是「盯存储」

        let after = w.home()
        #expect(after.currency == "HKD")
        #expect(after.isHome)
        #expect(after.today.placeholder)                                             // 夹具的小票都是英镑，港币街今天没有
        #expect(after.today.big == StreetMoney.whole(0, "HKD"))
        #expect(!after.today.big.contains("£"))
    }

    /// A29：看着日元街的时候主币种换成日元 ⇒ 这条街变成主街（`isHome`），「≈」那一行不再有；
    /// 换成别的币种 ⇒ 汇率要重取（视图在 `StreetHome` 里清掉旧汇率、重跑 `.task(id:)`），这里钉的是模型对 `rate` 的处理。
    @Test func theOtherStreetFollowsTheNewHomeCurrency() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        let before = w.home(currency: "JPY", rate: 0.0053)
        #expect(!before.isHome)
        #expect(before.today.capR != nil)                                            // 「≈ £…」

        #expect(SettingsActions.setHomeCurrency("JPY", context: w.ctx))
        let after = w.home(currency: "JPY", rate: nil)
        #expect(after.isHome)
        #expect(after.currency == "JPY")
        #expect(after.today.capR != before.today.capR)                               // 主街的右半句是「收摊 N / M 天」，不再是「≈」

        #expect(SettingsActions.setHomeCurrency("EUR", context: w.ctx))
        let third = w.home(currency: "JPY", rate: nil)
        #expect(!third.isHome)
        #expect(third.today.capR == nil)                                             // 没有汇率就不写「≈」，不拿旧的 JPY→GBP 汇率硬算
    }

    // MARK: - ③ 小组件

    @Test func theWidgetSnapshotReadsTheSameCell() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        let before = StreetWidgetSnapshotWriter.snapshot(context: w.ctx)
        #expect(before.today.currency == "GBP")
        #expect(before.month.currency == "GBP")
        #expect(before.bank.currency == "GBP")

        #expect(SettingsActions.setHomeCurrency("HKD", context: w.ctx))
        let after = StreetWidgetSnapshotWriter.snapshot(context: w.ctx)
        #expect(after.today.currency == "HKD")
        #expect(after.month.currency == "HKD")
        #expect(after.bank.currency == "HKD")
    }

    /// `StreetWidgetSnapshotWriter.install()` 听全部事件（不看是哪一种）：换主币种发的 `settingsChanged(key: "homeCurrency")` 也触发
    /// 去抖（1 秒）后重写快照。读写的是 App Group 里真的那个文件（默认路径）—— 先存下原来的内容，测完放回去。
    @Test func aSettingsChangedEventRewritesTheWidgetSnapshotAfterTheDebounce() async throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        let url = try #require(StreetWidgetSnapshot.defaultURL())
        let original = try? Data(contentsOf: url)
        defer {
            if let original { try? original.write(to: url, options: [.atomic]) } else { try? FileManager.default.removeItem(at: url) }
        }
        try? FileManager.default.removeItem(at: url)
        StreetWidgetSnapshotWriter.install()
        #expect(StreetWidgetSnapshot.read(from: url) == nil)

        #expect(SettingsActions.setHomeCurrency("HKD", context: w.ctx))          // 里面发了 settingsChanged
        var written: StreetWidgetSnapshot?
        for _ in 0..<24 {                                                        // 去抖 1 秒 + 后台写文件；最多等 6 秒
            try await Task.sleep(nanoseconds: 250_000_000)
            written = StreetWidgetSnapshot.read(from: url)
            if written != nil { break }
        }
        let snap = try #require(written, "settingsChanged 之后快照文件应当被重写")
        #expect(snap.today.currency == "HKD")
        #expect(snap.month.currency == "HKD")
    }

    // MARK: - ④ 22:00 收摊通知

    /// 换主币种的三个写入口发的 `settingsChanged` 键，通知引擎都认（键 = 数据层的 `HomeCurrency.storageKey`）；
    /// 屏幕层那份常量 `SettingsActions.homeCurrencyKey` 和它是同一个字符串（引擎层不引用屏幕层，这条测试替它们对表）。
    @Test func theCloseNoticeReschedulesOnEveryHomeCurrencyWriteEntrance() throws {
        let w = try StreetWorld(fixture: false)
        defer { w.tearDown() }
        #expect(SettingsActions.homeCurrencyKey == HomeCurrency.storageKey)
        let log = U7EventLog()
        StreetEvents.on { e, _ in if case .settingsChanged(let key) = e { log.keys.append(key) } }

        #expect(SettingsActions.setHomeCurrency("HKD", context: w.ctx))                 // 设置 E5
        OnboardingProgress.openStreet(currency: "usd", router: AppRouter(onboarding: .start), context: w.ctx)   // 新手引导 53
        let backupKeys = ExportEngine.BackupSettings(homeCurrency: "EUR").apply()       // 备份恢复（恢复完把这些键逐个发出去）
        #expect(log.keys == ["homeCurrency", "homeCurrency"])
        #expect(backupKeys == ["homeCurrency"])
        for key in log.keys + backupKeys {
            #expect(NotificationEngine.reschedulesClose(forSettingsKey: key))
        }
    }

    /// 原来就认的提醒开关两种写法照旧；别的设置（结账日、联网答复）不触发重排。
    @Test func theCloseNoticeStillReschedulesOnTheSwitchAndIgnoresOtherSettings() {
        #expect(NotificationEngine.reschedulesClose(forSettingsKey: StreetSettings.Key.closeReminderOn))
        #expect(NotificationEngine.reschedulesClose(forSettingsKey: "closeReminderOn"))
        #expect(NotificationEngine.reschedulesClose(forSettingsKey: HomeCurrency.storageKey))
        #expect(!NotificationEngine.reschedulesClose(forSettingsKey: "billingDay"))
        #expect(!NotificationEngine.reschedulesClose(forSettingsKey: StreetSettings.Key.locationOnReceipts))
        #expect(!NotificationEngine.reschedulesClose(forSettingsKey: AssistantConsentStore.consentKey))
    }

    /// 换主币种之后，`schedule22` 排的今晚那条标题里的金额是新主币种的数；提醒关着照旧一条都不排。
    @Test func tonightsCloseNoticeTitleFollowsTheNewHomeCurrency() throws {
        let w = try StreetWorld()
        let savedReminder = StreetSettings.closeReminderOn
        defer { w.tearDown(); StreetSettings.closeReminderOn = savedReminder }
        StreetSettings.closeReminderOn = true

        let before = try #require(NotificationEngine.currentClosePlan(context: w.ctx, now: MockupFixture.now, lang: "zh-Hans").first)
        #expect(before.dayKey == "2026-11-24")
        #expect(before.title == NotificationEngine.closeTitle(count: 3, total: "£49.50", lang: "zh-Hans"))   // 稿图 01：今天三张、£49.50

        #expect(SettingsActions.setHomeCurrency("HKD", context: w.ctx))
        let plan = NotificationEngine.currentClosePlan(context: w.ctx, now: MockupFixture.now, lang: "zh-Hans")
        let after = try #require(plan.first)
        let total = NotificationEngine.todayTotalText(context: w.ctx, now: MockupFixture.now, home: "HKD")
        #expect(after.dayKey == "2026-11-24")
        #expect(after.title == NotificationEngine.closeTitle(count: total.count, total: total.text, lang: "zh-Hans"))
        #expect(after.title.hasPrefix("该收摊了 · 今天 3 张 · HK$"))                   // 主币种在前；夹具的小票是英镑，接在后面（不相加）
        #expect(after.title != before.title)
        #expect(plan.dropFirst().allSatisfy { $0.title == "该收摊了" })                 // 以后几天本来就不带数

        StreetSettings.closeReminderOn = false                                           // 提醒关着：照现有逻辑不排
        #expect(NotificationEngine.currentClosePlan(context: w.ctx, now: MockupFixture.now, lang: "zh-Hans").isEmpty)
    }
}
