//
//  AIC2SettingDayCloseTests.swift
//  financeTests · v7 AI 接口批 · 单元 C2：propose_setting 与 propose_day_close（规格 §5.4、§6.4；稿图 91 第二张、92 第二张）
//
//  开关：确认小票 `tone: .irreversible` + 橙线「开关不进回执，撤销不了…」→ 好 → `SettingsToggle.set`，不记回执；
//  ⛔ 联网同意绝不能经由这个接口改（各种叫法一律 unsupported；六项全按一遍「好」之后同意原样）；
//  结账日 / 主币种：预选好放槽、开现有弹层、立刻回 awaiting_user，弹层保存后预览了结（改了值 = edited_applied）、进 drainEvents；手上有活回 busy；
//  收摊：按日历日（F1：没有营业日；不给 date = 22:00 前昨天没收先补收昨天）、卡上印日期、按「好」才收并出日结单覆盖层；未来 / 已收过 → invalid；摆着的时候那天变了 → failed。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIC2SettingDayCloseTests {

    private let setting = ProposeSettingTool()
    private let close = ProposeDayCloseTool()

    // MARK: 开关

    @Test func closeReminderOffIsAnIrreversibleSlipAndWritesOnlyOnOK() async throws {
        try await AIC2Settings.keep {
            StreetSettings.closeReminderOn = true
            let w = try AIC1World()
            StreetSettings.closeReminderOn = true
            let records = w.recordCount
            let before = w.fullDigest()
            let (task, turn) = await w.start(setting, ["key": "close_reminder", "value": false], said: "关掉收摊提醒")
            let card = try #require(AIC1World.confirmCard(turn))
            #expect(card.tone == .irreversible)
            #expect(card.title == "关掉 22:00 收摊提醒")
            #expect(card.said == "你说：「关掉收摊提醒」")
            #expect(card.lines.map(\.label) == ["以后", "收摊"])
            #expect(card.lines.map(\.value) == ["晚上不再提醒", "照样能收 · 忘了第二天补也算"])
            #expect(card.warn == "开关不进回执，撤销不了。想开回来，再说一句「打开收摊提醒」。")
            #expect(card.okTitle == "好 · 关掉")
            #expect(StreetSettings.closeReminderOn == true)
            #expect(w.fullDigest() == before)
            let outcome = w.previews.approve(card.previewID)
            #expect(outcome.status == .applied)
            #expect(outcome.recordID == nil)                                // 不进回执、撤销不了
            let json = try #require(await task.value.value)
            #expect(json["changed"]?["close_reminder"] == [true, false])
            #expect(json["record_id"] == nil)
            #expect(json.renderedCount <= AssistantToolName.proposeSetting.maxResultChars)
            #expect(StreetSettings.closeReminderOn == false)
            #expect(w.recordCount == records)
            #expect(card.outcome?.recordID == nil)
        }
    }

    @Test func toggleDeclineAndRefusalsLeaveEverything() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            StreetSettings.locationOnReceipts = true
            let before = w.fullDigest()
            let (task, turn) = await w.start(setting, ["key": "location_on_receipts", "value": false])
            let card = try #require(AIC1World.confirmCard(turn))
            w.previews.decline(card.previewID)
            #expect(try #require(await task.value.value)["status"]?.stringValue == "declined")
            let cases: [(AssistantJSON, AssistantToolErrorCode)] = [
                (["key": "location_on_receipts", "value": true], .invalid),  // 已经开着
                (["key": "location_on_receipts", "value": "yes"], .invalid),
                (["key": "location_on_receipts"], .invalid),
                (["key": "sound", "value": false], .invalid),                // 1.1 拿掉的开关：和拼错的 key 同一路
                (["key": "sound", "value": true], .invalid),
                (["key": "billing_day", "value": 0], .invalid),
                (["key": "billing_day", "value": 32], .invalid),
                (["key": "billing_day", "value": 20.5], .invalid),
                (["key": "home_currency", "value": "XYZ"], .invalid),
                (["key": "language", "value": "en"], .unsupported),          // v7 砍掉的
                (["key": "app_lock", "value": true], .unsupported),
                (["key": "colour", "value": true], .invalid),
                (["value": true], .invalid),
            ]
            for (input, code) in cases {
                #expect(await w.call(setting, input).error?.code == code, "\(input.rendered())")
            }
            #expect(w.previews.pendingIDs.isEmpty)
            #expect(w.fullDigest() == before)
        }
    }

    /// 1.1 拿掉了音效开关：模型要是还传 `key: "sound"`，走通用那一路（`unknownKey` 的 `invalid`「key 的取值不对。」），
    /// 不是 `unsupported`、不进别的专门的路，也什么都不摆、不写。
    @Test func theRetiredSoundKeyFallsIntoTheGenericInvalidPath() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            let before = w.fullDigest()
            for value: AssistantJSON in [true, false] {
                let result = await w.call(setting, ["key": "sound", "value": value])
                #expect(result.error?.code == .invalid)
                #expect(result.error?.message == AssistantWriteToolsChatCopy.badEnum("key", "zh-Hans"))
            }
            #expect(AssistantSettingKey(rawValue: "sound") == nil)
            #expect(!AssistantSettingKey.allCases.map(\.rawValue).contains("sound"))
            // 和一个拼错的 key 回的是同一句。
            let typo = await w.call(setting, ["key": "colour", "value": true])
            #expect(typo.error?.message == AssistantWriteToolsChatCopy.badEnum("key", "zh-Hans"))
            #expect(w.previews.pendingIDs.isEmpty)
            #expect(w.fullDigest() == before)
        }
    }

    /// ⛔ 联网同意只能用户自己在同意卡 / 设置页上按（RULINGS A7、苹果 5.1.2(i)）：任何接口都改不了。
    @Test func consentCanNeverBeChangedThroughTheTool() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            for start in [AssistantConsent.declined, .granted] {
                AssistantConsentStore.set(start, now: MockupFixture.now)
                for key in ["assistant_consent", "keeper_online", "cloud", "cloud_keeper", "network", "掌柜联网", "consent", "claude"] {
                    for value: AssistantJSON in [true, false, "granted"] {
                        let result = await w.call(setting, ["key": .string(key), "value": value])
                        #expect(result.error?.code == .unsupported, "\(key)")
                        #expect(AssistantConsentStore.current == start)
                    }
                }
                // 六项里没有它；四个开关全按一遍「好」，同意原样。
                #expect(AssistantSettingKey.allCases.allSatisfy { k in !AssistantSettingKey.consentLike.contains { k.rawValue.contains($0) } })
                for key in AssistantSettingKey.allCases {
                    guard let toggle = key.toggle else { continue }
                    let (task, turn) = await w.start(setting, ["key": .string(key.rawValue), "value": .bool(!toggle.isOn)])
                    let card = try #require(AIC1World.confirmCard(turn))
                    #expect(w.previews.approve(card.previewID).status == .applied)
                    _ = await task.value
                    #expect(AssistantConsentStore.current == start)
                }
            }
        }
    }

    // MARK: 结账日 / 主币种：现有弹层

    @Test func billingDayPrefillsTheSheetAndResolvesWhenSaved() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            StreetSettings.billingDay = 1
            let router = AppRouter(channel: .keeper)
            w.services.presenter.router = router
            let turn = w.chat.begin(said: "结账日改成 20 号", at: w.clock.now, scrollsIntoView: false)
            let result = await w.call(setting, ["key": "billing_day", "value": 20], said: "结账日改成 20 号", turn: turn)
            let json = try #require(result.value)
            #expect(json["status"]?.stringValue == "awaiting_user")       // 立刻回，不等
            let id = try #require(json["preview_id"]?.stringValue)
            #expect(router.sheet == .period)
            #expect(AssistantPrefill.billingDay == 20)
            #expect(StreetSettings.billingDay == 1)                         // 只是预选，没写
            #expect(turn.blocks.contains { if case .gostrip = $0 { return true } else { return false } })
            // 弹层：取走预填（PeriodSheet 的 .task）→ 按「就 20 号」→ 报回来。
            let day = try #require(AssistantPrefill.billingDay)
            AssistantPrefill.billingDay = nil
            let record = try PeriodEngine.setBillingDay(day, context: w.context)
            AssistantSettingSheets.billingDaySaved(day, record: record)
            let outcome = try #require(w.previews.outcome(id))
            #expect(outcome.status == .applied)
            #expect(outcome.fields["changed"]?["billing_day"] == [1, 20])
            #expect(outcome.fields["record_id"]?.stringValue == record.map { AssistantShortID.record($0.id) })
            let events = w.previews.drainEvents()
            #expect(events.count == 1)
            #expect(events.first?["event"]?.stringValue == "preview_resolved")
            #expect(events.first?["preview_id"]?.stringValue == id)
            #expect(turn.blocks.contains { if case .stub(let s) = $0 { return s.style == .done } else { return false } })
        }
    }

    @Test func billingDayEditedOnTheSheetIsEditedApplied() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            StreetSettings.billingDay = 1
            let router = AppRouter(channel: .keeper)                       // presenter.router 是 weak：留一个强引用
            w.services.presenter.router = router
            let json = try #require(await w.call(setting, ["key": "billing_day", "value": 20]).value)
            #expect(router.sheet == .period)
            let id = try #require(json["preview_id"]?.stringValue)
            AssistantPrefill.billingDay = nil
            let record = try PeriodEngine.setBillingDay(15, context: w.context)  // 用户在弹层上改成了 15
            AssistantSettingSheets.billingDaySaved(15, record: record)
            let outcome = try #require(w.previews.outcome(id))
            #expect(outcome.status == .editedApplied)
            #expect(outcome.fields["changed"]?["billing_day"] == [1, 15])    // 最终值
        }
    }

    @Test func busyOrNoRouterDoesNotJumpOrPrefill() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            StreetSettings.billingDay = 1
            let before = w.fullDigest()
            // 无界面：没有路由
            #expect(await w.call(setting, ["key": "billing_day", "value": 20]).error?.code == .unavailable)
            // 手上有活：开着一张弹层
            let router = AppRouter(channel: .keeper)
            router.present(.power)
            w.services.presenter.router = router
            let turn = w.chat.begin(said: "", at: w.clock.now, scrollsIntoView: false)
            #expect(await w.call(setting, ["key": "home_currency", "value": "EUR"], turn: turn).error?.code == .busy)
            #expect(turn.blocks.contains { if case .stub(let s) = $0 { return s.style == .off } else { return false } })
            #expect(AssistantPrefill.billingDay == nil && AssistantPrefill.homeCurrency == nil)
            #expect(router.sheet == .power)
            #expect(w.previews.pendingIDs.isEmpty)
            #expect(w.fullDigest() == before)
        }
    }

    @Test func homeCurrencyOpensSettingsWithThePrefillAndResolvesOnSave() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            StreetSettings.homeCurrency = "GBP"
            let router = AppRouter(channel: .street)
            w.services.presenter.router = router
            let dry = try #require(await w.call(setting, ["key": "home_currency", "value": "eur", "dry_run": true]).value)
            #expect(dry["changed"]?["home_currency"] == ["GBP", "EUR"])
            #expect(dry.renderedCount <= AssistantToolName.proposeSetting.maxResultChars)
            let json = try #require(await w.call(setting, ["key": "home_currency", "value": "eur"]).value)
            #expect(json["status"]?.stringValue == "awaiting_user")
            let id = try #require(json["preview_id"]?.stringValue)
            #expect(router.channel == .keeper)
            #expect(router.path(for: .keeper).last == .settings)
            #expect(AssistantPrefill.homeCurrency == "EUR")
            #expect(StreetSettings.homeCurrency == "GBP")
            AssistantPrefill.homeCurrency = nil
            StreetSettings.homeCurrency = "EUR"
            AssistantSettingSheets.homeCurrencySaved("EUR")
            let outcome = try #require(w.previews.outcome(id))
            #expect(outcome.status == .applied)
            #expect(outcome.recordID == nil)
            #expect(outcome.fields["changed"]?["home_currency"] == ["GBP", "EUR"])
        }
    }

    @Test func billingDayDryRunFitsTheLimit() async throws {
        try await AIC2Settings.keep {
            for lang in ["zh-Hans", "en"] {
                let w = try AIC1World(lang: lang)
                StreetSettings.billingDay = 1
                let before = w.fullDigest()
                let json = try #require(await w.call(setting, ["key": "billing_day", "value": 20, "dry_run": true]).value)
                let effects = json["effects"]?.arrayValue ?? []
                #expect(effects.isEmpty == false)
                #expect(effects.count <= 6)
                #expect(json.renderedCount <= AssistantToolName.proposeSetting.maxResultChars)
                #expect(w.fullDigest() == before)
            }
        }
    }

    // MARK: 收摊

    @Test func calendarDayRules() throws {
        let w = try AIC1World()
        let cal = StreetClock.calendar
        let ctx = w.context
        let night = cal.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 0, minute: 30))!
        // F1：00:30 的「今天」就是 11.25（原来断言 00:30 说「今天」= 前一天 11.24）；yesterday = 11.24（原来 11.23）。
        #expect(try ProposeDayCloseTool.dayKey(["date": "today"], now: night, lang: "zh-Hans", context: ctx) == "2026-11-25")
        #expect(try ProposeDayCloseTool.dayKey(["date": "yesterday"], now: night, lang: "zh-Hans", context: ctx) == "2026-11-24")
        // 不给 date：00:30 昨天（11.24）还没收 → 先补收昨天（F1-3）。
        #expect(try ProposeDayCloseTool.dayKey([:], now: night, lang: "zh-Hans", context: ctx) == "2026-11-24")
        // business_today 不再认（原来 09:00 认成 11.25）。
        let morning = cal.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 9))!
        #expect(throws: AssistantToolError.self) {
            try ProposeDayCloseTool.dayKey(["date": "business_today"], now: morning, lang: "zh-Hans", context: ctx)
        }
        #expect(throws: AssistantToolError.self) { try ProposeDayCloseTool.dayKey(["date": "11/24"], now: morning, lang: "zh-Hans", context: ctx) }
    }

    @Test func closeUpShowsTheDayAndClosesOnlyOnOK() async throws {
        let w = try AIC1World()
        let router = AppRouter(channel: .keeper)
        w.services.presenter.router = router
        // 找一天还没收过的（夹具今天之前那几天大多收过了）：从今天往回找。
        var key = DayCloseEngine.currentDayKey(at: w.clock.now)
        var offset = 0
        while DayCloseEngine.dayClose(dayKey: key, context: w.context) != nil, offset < 30 {
            offset += 1
            let d = StreetClock.calendar.date(byAdding: .day, value: -offset, to: w.clock.now)!
            key = StreetClock.dayKey(d)
        }
        let day = try #require(StreetClock.date(fromDayKey: key))
        let summary = DayCloseEngine.daySummary(dayKey: key, context: w.context)
        let late = key < DayCloseEngine.currentDayKey(at: w.clock.now)
        let before = w.fullDigest()
        let (task, turn) = await w.start(close, ["date": .string(key)], said: "帮我收摊")
        let card = try #require(AIC1World.confirmCard(turn))
        #expect(card.title == AssistantWriteToolsChatCopy.dayCloseTitle(AssistantWriteToolsChatCopy.dayLabel(day, "zh-Hans"), late: late, "zh-Hans"))
        #expect(card.title.contains(STDates.md(day)))                        // 卡上印日期
        #expect(card.lines.first?.label == "小票")
        #expect(card.lines.first?.value.hasPrefix("\(summary.count) 张 · ") == true)
        #expect(card.lines.last?.label == "之后")
        #expect(card.okTitle == "好 · 收摊")
        #expect(card.okIcon == "moon")
        #expect(DayCloseEngine.dayClose(dayKey: key, context: w.context) == nil)
        #expect(w.fullDigest() == before)
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .applied)
        let json = try #require(await task.value.value)
        #expect(json["date"]?.stringValue == key)
        #expect(json["count"]?.intValue == summary.count)
        #expect(json["record_id"]?.stringValue?.hasPrefix("r_") == true)
        #expect(json.renderedCount <= AssistantToolName.proposeDayClose.maxResultChars)
        #expect(DayCloseEngine.dayClose(dayKey: key, context: w.context) != nil)
        #expect(router.overlay == .dayClosed(dayKey: key))                   // 按「好」之后出日结单（04）
        let record = try #require(outcome.recordID.flatMap { HistoryEngine.record(id: $0, context: w.context) })
        #expect(record.changeActor == .keeper)
        #expect(record.changeKind == .closeDay)
        #expect(record.detailZh == "掌柜 ·「帮我收摊」")
        // 同一天不能收两次。
        #expect(await w.call(close, ["date": .string(key)]).error?.code == .invalid)
    }

    @Test func closeRefusalsAndChangedDay() async throws {
        let w = try AIC1World()
        let before = w.fullDigest()
        let tomorrow = StreetClock.dayKey(StreetClock.calendar.date(byAdding: .day, value: 1, to: w.clock.now)!)
        #expect(await w.call(close, ["date": .string(tomorrow)]).error?.code == .invalid)   // 未来
        #expect(await w.call(close, ["date": "next week"]).error?.code == .invalid)
        #expect(await w.call(close, ["date": 5]).error?.code == .invalid)
        // dry_run：只算，不写。不给 date = `defaultCloseDayKey`（F1-3：夹具 09:41、11.23 没收 ⇒ 补收 11.23；原来断言 = 今天）。
        let fallback = DayCloseEngine.defaultCloseDayKey(env: ProposeDayCloseTool.env(now: w.clock.now), context: w.context)
        let bare = try #require(await w.call(close, ["dry_run": true]).value)
        #expect(bare["date"]?.stringValue == fallback)
        let today = DayCloseEngine.currentDayKey(at: w.clock.now)
        if DayCloseEngine.canClose(dayKey: today, env: ProposeDayCloseTool.env(now: w.clock.now), context: w.context) {
            let dry = try #require(await w.call(close, ["date": .string(today), "dry_run": true]).value)
            #expect(dry["date"]?.stringValue == today)
            #expect(dry["count"]?.intValue == DayCloseEngine.daySummary(dayKey: today, context: w.context).count)
            #expect(w.fullDigest() == before)
            // 摆着的时候那天又多了一张 ⇒ failed，不硬收。
            let (task, turn) = await w.start(close, ["date": .string(today)])
            let card = try #require(AIC1World.confirmCard(turn))
            _ = try w.receipt("C2 Late Snack", amount: 2)
            let after = w.fullDigest()
            #expect(w.previews.approve(card.previewID).status == .failed)
            _ = await task.value
            #expect(w.fullDigest() == after)
        }
        #expect(w.previews.pendingIDs.isEmpty)
    }
}
