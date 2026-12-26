//
//  AIB4RecordsTests.swift
//  financeTests · v7 AI 接口批 · 单元 B4：get_history · get_settings
//
//  回执拿回执页（52：`HistoryEngine.visible / summary / canUndo`）对拍，设置拿 `StreetSettings` 那几个键（设置页 16 的开关）对拍。
//  跑法：`bash scripts/v7/test.sh financeTests/AIB4RecordsTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIB4RecordsTests {

    // MARK: get_history

    @Test(arguments: ["zh-Hans", "en"])
    func historyEqualsTheHistoryPage(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        let before = w.fingerprint()
        let visible = w.at { HistoryEngine.visible(limit: HistoryModel.limit, context: w.context) }
        let summary = w.at { HistoryEngine.summary(limit: HistoryModel.limit, context: w.context) }
        let value = try #require(await w.call(.getHistory, ["limit": 20]).b4Value)
        #expect(value["count"]?.intValue == summary.count)
        let rows = try #require(value["rows"]?.arrayValue)
        #expect(rows.count == visible.count || value["more"]?.boolValue == true)
        for (row, record) in zip(rows, visible) {
            #expect(row["record_id"]?.stringValue == AssistantRecordRef.short(record.id))
            #expect(row["title"]?.stringValue == AssistantRow.clip(L(zh: record.titleZh, en: record.titleEn, lang), 60))
            #expect(row["at"]?.stringValue == AssistantPresenter.stamp(record.at))
            #expect(row["actor"]?.stringValue == record.actor)
            #expect(row["undoable"]?.boolValue == HistoryEngine.canUndo(record, context: w.context))   // 与 52 屏同一个判定（FX-C）
            #expect(row["undone"]?.boolValue == (record.undoneAt != nil ? true : nil))
        }
        // 页面只显示 20 条：满了就多给一格 window，让模型照实说「只留最近 20 条」
        #expect(value["window"]?.intValue == (summary.count >= 20 ? 20 : nil))
        #expect(w.fingerprint() == before)
    }

    /// 第四轮 W2（审查清单 B9）改了接法：按人筛在留着的 200 条里筛、再截行（原来照回执页的胶囊在最新 20 条里筛，
    /// 掌柜改完之后手记了 20 多笔，再问就成了「掌柜没改过」）。所以这里对的是 200 条那一份的计数。
    @Test
    func historyActorFilterSearchesTheKeptRecords() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let summary = w.at { HistoryEngine.summary(limit: AssistantToolGetHistory.keptWindow, context: w.context) }
        for (actor, count) in [("keeper", summary.keeper), ("me", summary.me), ("auto", summary.auto)] {
            let value = try #require(await w.call(.getHistory, ["actor": .string(actor), "limit": 20]).b4Value)
            #expect(value["count"]?.intValue == count, "\(actor)")
            #expect(value["rows"]?.arrayValue?.allSatisfy { $0["actor"]?.stringValue == actor } ?? true)
        }
        // 默认 3 行
        let dflt = try #require(await w.call(.getHistory, [:]).b4Value)
        #expect((dflt["rows"]?.arrayValue?.count ?? 0) == min(3, summary.count))
    }

    /// 按小票看：动过这张的回执（新 → 旧），第一条 = `ReceiptWriter.latestRecord(touching:)`；已经删掉的小票也查得到它的回执。
    /// FX-E 钉死取法（原来时红时绿）：原来取「`w.transactions` 里第一张有回执的小票」，而 `w.transactions` 是不带排序的 fetch、次序随跑随变，
    /// 轮到宠物铺那几张（只被「合并 宠物铺 → 日用铺」碰过，那条当天撤销了 ⇒ 结构上撤不了）或 AA 那几行（Sam 已结清 ⇒ 判定拒绝）时
    /// `latestRecord` 本来就该是 nil，第一个 `#require` 就红。现在固定取今天那张 Tesco（只有「记了 Tesco £38.20」一条回执碰过它，撤得干净）。
    @Test
    func historyOfOneReceipt() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let records = w.at { HistoryEngine.visible(limit: 200, context: w.context) }
        let tx = try #require(w.transactions.first { $0.id == MockupFixture.IDs.todayTesco })
        let touching = records.filter { $0.entityIDs.contains(tx.id) }
        try #require(touching.isEmpty == false, "前提：夹具里有回执碰过这张 Tesco")
        let latest = try #require(w.at { ReceiptWriter.latestRecord(touching: tx.id, context: w.context) })
        let id = AssistantShortID.unique([tx.id], context: w.context)[tx.id] ?? AssistantShortID.short(tx.id)
        let value = try #require(await w.call(.getHistory, ["receipt": .string(id), "limit": 20]).b4Value)
        #expect(value["count"]?.intValue == touching.count)
        #expect(value["rows"]?.arrayValue?.first?["record_id"]?.stringValue == AssistantRecordRef.short(latest.id))

        // 删掉的小票：库里没有它了，回执里还留着它的 id
        let gone = UUID()
        w.context.insert(ChangeRecord(at: w.now, actor: "me", kind: ChangeKind.deleteReceipt.rawValue, titleZh: "删了一张",
                                      titleEn: "Deleted one", entityIDs: [gone], undoable: false))
        try w.context.save()
        let found = try #require(await w.call(.getHistory, ["receipt": .string(AssistantShortID.short(gone))]).b4Value)
        #expect(found["count"]?.intValue == 1)
        let missing = await w.call(.getHistory, ["receipt": "deadbeef"])
        #expect(missing.b4Code == "not_found")
    }

    @Test
    func historyInvalidInputsAndCap() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        for input: AssistantJSON in [["actor": "boss"], ["actor": 1], ["limit": -1], ["limit": "3"], ["limit": 0.5], ["receipt": 7]] {
            #expect(await w.call(.getHistory, input).b4Code == "invalid", "\(input.rendered())")
        }
        #expect(await w.call(.getHistory, "me").b4Code == "invalid")
        // 满 20 条的回执表：limit 20 也守 450 字符，数永远给
        for i in 0..<30 {
            w.context.insert(ChangeRecord(at: w.now.addingTimeInterval(Double(i)), actor: i % 2 == 0 ? "me" : "keeper", kind: ChangeKind.editNote.rawValue,
                                          titleZh: "改备注 · 一条挺长的备注文字写到这里 \(i)", titleEn: "Edited a note · a fairly long note goes here \(i)",
                                          undoable: true))
        }
        try w.context.save()
        for lang in ["zh-Hans", "en"] {
            for limit in [0, 3, 20] {
                let r = try #require(await w.call(.getHistory, ["limit": .number(Double(limit))], lang: lang).b4Value)
                #expect(r.renderedCount <= AssistantToolName.getHistory.maxResultChars, "\(lang) \(limit): \(r.renderedCount)")
                #expect(r["count"]?.intValue == 20)
                #expect(r["window"]?.intValue == 20)
            }
        }
        #expect(w.services.eval.overBudget.isEmpty)
    }

    /// 回执只给 `{record_id, title, at, actor, undoable, undone?}`：不带 detail（里面有用户当时那句话）、不带内部 id。
    @Test
    func historyRowsHaveNoInternalFields() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let value = try #require(await w.call(.getHistory, ["limit": 20]).b4Value)
        let allowed: Set<String> = ["record_id", "title", "at", "actor", "undoable", "undone"]
        for row in value["rows"]?.arrayValue ?? [] { #expect(row.keys.isSubset(of: allowed), "\(row.keys)") }
        let text = value.rendered()
        for banned in ["detail", "payload", "entity", "award", "null"] { #expect(!text.contains(banned)) }
    }

    // MARK: get_settings

    @Test(arguments: ["zh-Hans", "en"])
    func settingsAreTheSettingsPageValues(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        let before = w.fingerprint()
        let value = try #require(await w.call(.getSettings, [:]).b4Value)
        #expect(value["home_cur"]?.stringValue == "GBP")
        #expect(value["billing_day"]?.intValue == StreetSettings.billingDay)
        #expect(value["close_reminder"]?.boolValue == StreetSettings.closeReminderOn)
        #expect(value["sound"]?.boolValue == StreetSettings.soundOn)
        #expect(value["location_on_receipts"]?.boolValue == StreetSettings.locationOnReceipts)
        #expect(value["late_entry_stamps"]?.boolValue == StreetSettings.lateEntryStamps)
        #expect(value["board_weekly"]?.boolValue == StreetSettings.boardWeeklyRefreshOn)
        #expect(value["language"]?.stringValue == (lang == "en" ? "en" : "zh"))
        #expect(value["since"]?.stringValue == StreetSettings.firstOpenAt.map { StreetClock.dayKey($0) })
        #expect(value.renderedCount <= AssistantToolName.getSettings.maxResultChars)
        #expect(w.fingerprint() == before)
    }

    /// 设置页上的开关一个一个翻，接口跟着变；翻回来再变回去。
    @Test
    func settingsFollowTheToggles() async throws {
        let w = try B4World()
        defer {
            StreetSettings.closeReminderOn = true; StreetSettings.soundOn = true; StreetSettings.locationOnReceipts = true
            StreetSettings.lateEntryStamps = true; StreetSettings.boardWeeklyRefreshOn = true
            w.tearDown()
        }
        StreetSettings.closeReminderOn = false
        StreetSettings.soundOn = false
        StreetSettings.locationOnReceipts = false
        StreetSettings.lateEntryStamps = false
        StreetSettings.boardWeeklyRefreshOn = false
        StreetSettings.billingDay = 20
        let off = try #require(await w.call(.getSettings, [:]).b4Value)
        for key in ["close_reminder", "sound", "location_on_receipts", "late_entry_stamps", "board_weekly"] {
            #expect(off[key]?.boolValue == false, "\(key)")
        }
        #expect(off["billing_day"]?.intValue == 20)
        StreetSettings.firstOpenAt = nil
        let noSince = try #require(await w.call(.getSettings, [:]).b4Value)
        #expect(noSince["since"] == nil)
    }

    /// 只有 v7 设置页上有的键，外加联网同意的当前状态；1.0 留下的键一个都不出；联网同意只读不改。
    @Test
    func settingsOnlyTheV7KeysAndTheConsent() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let allowed: Set<String> = ["home_cur", "billing_day", "close_reminder", "sound", "location_on_receipts", "late_entry_stamps",
                                    "board_weekly", "language", "since", "keeper_online"]
        let value = try #require(await w.call(.getSettings, [:]).b4Value)
        #expect(value.keys.isSubset(of: allowed), "\(value.keys.subtracting(allowed))")
        let text = value.rendered()
        for banned in ["lock", "blur", "approx", "density", "appLock", "hideAmounts", "ai_ready", "readiness", "apple", "relay", "consent", "null"] {
            #expect(!text.lowercased().contains(banned.lowercased()), "出了 \(banned)")
        }
        // 联网同意：没问过 / 先不用 = false，同意了 = true；读它不改它
        AssistantConsentStore.reset()
        #expect(try #require(await w.call(.getSettings, [:]).b4Value)["keeper_online"]?.boolValue == false)
        AssistantConsentStore.set(.declined, now: w.now)
        #expect(try #require(await w.call(.getSettings, [:]).b4Value)["keeper_online"]?.boolValue == false)
        AssistantConsentStore.set(.granted, now: w.now)
        #expect(try #require(await w.call(.getSettings, [:]).b4Value)["keeper_online"]?.boolValue == true)
        #expect(AssistantConsentStore.current == .granted)
        _ = await w.call(.getSettings, ["keeper_online": false, "online": false])
        #expect(AssistantConsentStore.current == .granted)
        // 入参不是对象
        #expect(await w.call(.getSettings, "all").b4Code == "invalid")
    }
}
