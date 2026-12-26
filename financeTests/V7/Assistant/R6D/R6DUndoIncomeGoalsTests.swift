//
//  R6DUndoIncomeGoalsTests.swift
//  financeTests · v7 AI 接口批 · 第六轮 R6D：撤自动进的固定进账，「自动存的」那一格的两条新排法（稿图 203）
//
//  依据：UI-SPEC §3.25 末段「撤自动进的固定进账 · 另外几种（203，对照，接 185）」与 `### 203`；稿图 `203-undo-income-states-*.png`；英文照 `i18n-en-10.js` 第 94–99 行。
//  ① 自动存进两个（或更多）目标：一个目标一行 —— 值里用 `\n` 接着写，第二个目标起另起一行、仍在「自动存的」那一格里；
//  ② 那个目标后来删了：那一段后面加半句「 · 目标已经删了」/ " · goal deleted"；
//  ③ 两样同时（稿图没画）= 两条合起来：一个目标一行，删了的那一行带半句，没删的照样「现在存着多少 → 撤了之后」；
//  ④ 其余不动：「那笔进账」「这一期」「下一期」「这次撤销」几行、一个目标 / 没有自动存 / 不是工资 / 不在这一期的卡都和改前一样。
//  旧排法（用「、」/ ", " 连成一句；目标删了只说「一起收回 · 日本机票 £300」）钉在 `R5BUndoIncomeTests`，第六轮改了，那两条挪到这里。
//
//  夹具：稿图数据集（中文夹具目标叫日本机票 / 应急，英文夹具叫 Japan flights / Emergency）；`MockupScreensAIW4.autoLoggedSalary` 把 11.20 那笔手摆的工资
//  换成真跑一趟维护自动进的（同 185 那一屏）。夹具里只有日本机票开着自动存 £300；要两个目标就把应急也开到自动存 £100（同自检屏 r6d-undo-two-goals）。
//  ⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct R6DUndoIncomeGoalsTests {

    /// 跑维护会写这两样设置（`BillsEngine.runDue` / `IncomeEngine.applyPayday`）：每条测试前后照原样放回去。
    private func keepingSettings(_ body: () throws -> Void) rethrows {
        let run = StreetSettings.lastBillsRunAt, payday = StreetSettings.lastPaydayAt
        defer { StreetSettings.lastBillsRunAt = run; StreetSettings.lastPaydayAt = payday }
        try body()
    }

    private func card(_ record: ChangeRecord, _ w: E5World, lang: String, now: Date = MockupFixture.now) -> AssistantUndoPlan {
        let services = AssistantServices(handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        return AssistantUndoPlan.make(record, ctx: AssistantToolContext(modelContext: w.ctx, now: now, lang: lang, services: services))
    }

    private func lines(_ plan: AssistantUndoPlan) -> [String] { plan.lines.map { "\($0.label) | \($0.value)" } }

    /// 11.20 那天的自动存（夹具里更早的日子也有自动存的行，只认这一笔工资发的）。
    private func autoSavedOnNov20(_ w: E5World) -> [Transaction] {
        w.transactions.filter { $0.source == ReceiptSource.autoSave && StreetClock.calendar.isDate($0.date, inSameDayAs: e5Date(2026, 11, 20)) }
    }

    /// 「自动存的」那一格的值（没有这一行 = nil）。
    private func autoSavedValue(_ plan: AssistantUndoPlan, _ lang: String) -> String? {
        let label = lang == "en" ? "Auto-saved" : "自动存的"
        return plan.lines.first { $0.label == label }?.value
    }

    /// 应急也开自动存 £100（夹具里只有日本机票开着）：同自检屏 `r6d-undo-two-goals`。
    private func emergencyAlsoAutoSaves(_ w: E5World) throws {
        let emergency = try #require(VaultEngine.goal(id: MockupFixture.IDs.goalEmergency, context: w.ctx))
        emergency.autoSaveAmount = 100
        try w.ctx.save()
    }

    /// 删掉一个目标（存的钱还在金库里；删法同 `R5BUndoIncomeTests` 原来那条）。
    private func deleteGoal(_ id: UUID, _ w: E5World) throws {
        let goal = try #require(VaultEngine.goal(id: id, context: w.ctx))
        w.ctx.delete(goal)
        try w.ctx.save()
    }

    /// 卡上的行（逐字，稿图 185 / 203）：除了「自动存的」那一格，其余四行不管哪种排法都一样；`autoSaved` = nil 就没有那一行。
    private func rows(_ lang: String, autoSaved: String?) -> [String] {
        let en = lang == "en"
        var out = [en ? "The income | removed · income £3,404 → £204" : "那笔进账 | 收回 · 本月进账 £3,404 → £204"]
        if let autoSaved { out.append((en ? "Auto-saved | " : "自动存的 | ") + autoSaved) }
        out += en ? ["This period | marked skipped · no auto-log",
                     "Next period | 12.20 · auto-logs as usual",
                     "This undo | logged too · can't be undone"]
                  : ["这一期 | 记成跳过 · 不再自动进",
                     "下一期 | 12.20 照常自动进",
                     "这次撤销 | 也记一条回执 · 它自己不能再撤"]
        return out
    }

    // MARK: - ① 一个目标（185 原样，一个字没变）

    /// 一个目标（稿图 185、夹具原样）：「自动存的」那一格的值与改前逐字相同，值里没有换行；整张卡的行也和改前一样。
    @Test(arguments: ["zh-Hans", "en"])
    func oneGoalReadsExactlyAsBefore(_ lang: String) throws {
        let w = try E5World(lang: lang)
        defer { w.tearDown() }
        try keepingSettings {
            let record = try #require(MockupScreensAIW4.autoLoggedSalary(w.ctx))
            let plan = card(record, w, lang: lang)
            let value = autoSavedValue(plan, lang)
            #expect(value == (lang == "en" ? "back too · Japan flights £800 → £500" : "一起收回 · 日本机票 £800 → £500"))
            #expect(value?.contains("\n") == false, "一个目标不该有换行")
            #expect(lines(plan) == rows(lang, autoSaved: value))
        }
    }

    // MARK: - ② 两个目标：一个目标一行

    /// 两个目标都自动存（日本机票 £300、应急 £100）：「自动存的」的值 = 第一行 + 换行 + 第二行，按存的先后；
    /// 每个目标都是「现在存着多少 → 撤了之后」；其余几行逐字不变。数字先用库里的实际值核过（日本机票 £800 → £500、应急 £1,450 → £1,350），
    /// 再真撤一次看目标真的回到卡上说的数。
    @Test(arguments: ["zh-Hans", "en"])
    func twoGoalsGetOneLineEach(_ lang: String) throws {
        let w = try E5World(lang: lang)
        defer { w.tearDown() }
        try keepingSettings {
            try emergencyAlsoAutoSaves(w)
            let japan = try #require(VaultEngine.goal(id: MockupFixture.IDs.goalJapan, context: w.ctx))
            let emergency = try #require(VaultEngine.goal(id: MockupFixture.IDs.goalEmergency, context: w.ctx))
            let record = try #require(MockupScreensAIW4.autoLoggedSalary(w.ctx))
            // 前提：这一笔工资存了两个目标，应急现在存着 £1,450（自动存 £100 之后）、日本机票 £800。
            let saved = autoSavedOnNov20(w)
            let japanSaved = saved.filter { $0.vaultGoalID == japan.id }
            let emergencySaved = saved.filter { $0.vaultGoalID == emergency.id }
            #expect(japanSaved.map { e5Cents($0.amount) } == [30000])
            #expect(emergencySaved.map { e5Cents($0.amount) } == [10000])
            #expect(e5Cents(VaultEngine.have(japan, context: w.ctx)) == 80000)
            #expect(e5Cents(VaultEngine.have(emergency, context: w.ctx)) == 145000)

            let plan = card(record, w, lang: lang)
            let want = lang == "en"
                ? "back too · Japan flights £800 → £500\nEmergency £1,450 → £1,350"
                : "一起收回 · 日本机票 £800 → £500\n应急 £1,450 → £1,350"
            #expect(autoSavedValue(plan, lang) == want)
            #expect(lines(plan) == rows(lang, autoSaved: want))

            // 卡上说的就是按下去之后真的样子。
            try HistoryEngine.undo(record, context: w.ctx)
            #expect(e5Cents(VaultEngine.have(japan, context: w.ctx)) == 50000)
            #expect(e5Cents(VaultEngine.have(emergency, context: w.ctx)) == 135000)
        }
    }

    // MARK: - ③ 目标删了：加半句

    /// 那个目标后来删了（存的钱还在金库里）：那一段后面加半句，别的行不变（稿图 203 第二张）。
    @Test(arguments: ["zh-Hans", "en"])
    func aDeletedGoalAddsHalfASentence(_ lang: String) throws {
        let w = try E5World(lang: lang)
        defer { w.tearDown() }
        try keepingSettings {
            let record = try #require(MockupScreensAIW4.autoLoggedSalary(w.ctx))
            try deleteGoal(MockupFixture.IDs.goalJapan, w)
            let plan = card(record, w, lang: lang)
            let want = lang == "en" ? "back too · Japan flights £300 · goal deleted" : "一起收回 · 日本机票 £300 · 目标已经删了"
            #expect(autoSavedValue(plan, lang) == want)
            #expect(lines(plan) == rows(lang, autoSaved: want))
        }
    }

    // MARK: - ④ 两样同时：两条规则合起来

    /// 两个目标、其中日本机票（第一行）删了：两行 —— 第一行是「一起收回 · 日本机票 £300 · 目标已经删了」，第二行应急没删，照样「£1,450 → £1,350」。
    /// （稿图没画这种组合：照两条规则合起来。删日本机票 = 带「一起收回」前缀的那一行是删了的那一行。）
    @Test(arguments: ["zh-Hans", "en"])
    func twoGoalsWhereTheFirstOneIsDeleted(_ lang: String) throws {
        let w = try E5World(lang: lang)
        defer { w.tearDown() }
        try keepingSettings {
            try emergencyAlsoAutoSaves(w)
            let record = try #require(MockupScreensAIW4.autoLoggedSalary(w.ctx))
            try deleteGoal(MockupFixture.IDs.goalJapan, w)
            let plan = card(record, w, lang: lang)
            let want = lang == "en"
                ? "back too · Japan flights £300 · goal deleted\nEmergency £1,450 → £1,350"
                : "一起收回 · 日本机票 £300 · 目标已经删了\n应急 £1,450 → £1,350"
            #expect(autoSavedValue(plan, lang) == want)
            #expect(lines(plan) == rows(lang, autoSaved: want))
        }
    }

    /// 两个目标、其中应急（第二行）删了：第一行日本机票没删，照样「£800 → £500」；第二行是「应急 £100 · 目标已经删了」（第二行起不带「一起收回」前缀）。
    @Test(arguments: ["zh-Hans", "en"])
    func twoGoalsWhereTheSecondOneIsDeleted(_ lang: String) throws {
        let w = try E5World(lang: lang)
        defer { w.tearDown() }
        try keepingSettings {
            try emergencyAlsoAutoSaves(w)
            let record = try #require(MockupScreensAIW4.autoLoggedSalary(w.ctx))
            try deleteGoal(MockupFixture.IDs.goalEmergency, w)
            let plan = card(record, w, lang: lang)
            let want = lang == "en"
                ? "back too · Japan flights £800 → £500\nEmergency £100 · goal deleted"
                : "一起收回 · 日本机票 £800 → £500\n应急 £100 · 目标已经删了"
            #expect(autoSavedValue(plan, lang) == want)
            #expect(lines(plan) == rows(lang, autoSaved: want))
        }
    }

    // MARK: - ⑤ 没有自动存的

    /// 没有自动存的（日本机票的自动存关掉之后再自动进）：没有「自动存的」那一行，行名逐个核。
    @Test(arguments: ["zh-Hans", "en"])
    func noAutoSaveMeansNoAutoSavedLine(_ lang: String) throws {
        let w = try E5World(lang: lang)
        defer { w.tearDown() }
        try keepingSettings {
            let japan = try #require(VaultEngine.goal(id: MockupFixture.IDs.goalJapan, context: w.ctx))
            japan.autoSaveAmount = nil
            try w.ctx.save()
            let record = try #require(MockupScreensAIW4.autoLoggedSalary(w.ctx))
            let autoSaved = autoSavedOnNov20(w)
            #expect(autoSaved.isEmpty, "前提：这一笔没有自动存")
            let plan = card(record, w, lang: lang)
            #expect(plan.lines.map(\.label) == (lang == "en" ? ["The income", "This period", "Next period", "This undo"]
                                                             : ["那笔进账", "这一期", "下一期", "这次撤销"]))
            #expect(autoSavedValue(plan, lang) == nil)
            #expect(lines(plan) == rows(lang, autoSaved: nil))
        }
    }

    // MARK: - ⑥ 两张自检屏登记了

    /// 两张自检屏（不是稿图编号，只为实拍看排法）登记进了稿图屏：在 `MockupScreensAIW4.screens` 里、也在总表里，且所有 id 不重复。
    @Test func theSelfCheckScreensAreRegistered() {
        let own = MockupScreensAIW4.screens.map(\.id)
        let all = MockupScreenRegistry.all().map(\.id)
        for id in ["r6d-undo-two-goals", "r6d-undo-goal-deleted"] {
            #expect(own.contains(id), "AIW4.screens 里没有这一屏")
            #expect(all.contains(id), "总表里没有这一屏")
        }
        #expect(own.contains("185-chat-undo-income"), "185 还在")
        #expect(Set(all).count == all.count, "稿图屏的 id 有重复")
    }
}
