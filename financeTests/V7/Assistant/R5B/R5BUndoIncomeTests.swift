//
//  R5BUndoIncomeTests.swift
//  financeTests · v7 AI 接口批 · 第五轮新稿 R5B：撤自动进的固定进账（稿图 185 · UI-SPEC §3.24）；171 第一张卡的标题（核）
//
//  依据：RULINGS H3-88（撤自动打出来的那一张 = 那一期记成跳过）、H2「H3-88 落地时总控定的三处」①（自动进的固定进账同样记成跳过）、
//  H5-108 ④（删一笔工资只删工资；撤那条工资的回执才连自动存一起退）。
//  ① 先核：撤工资自动进的那条回执，发工资时自动存进目标的那一笔是不是真的一起退（`BillsEngine.postPeriod` 把它们记在同一条回执里）——
//     是，所以卡上照稿图印「自动存的 · 一起收回」那一行。
//  ② 撤销确认小票照稿图 185 排（中英逐字）。
//  夹具：稿图数据集；`MockupScreensAIW4.autoLoggedSalary` 把 11.20 那笔手摆的工资换成真跑一趟维护自动进的（同 185 那一屏）。
//  ⛔ 不连网、不出现任何 key、不跑真模型。
//  两个目标 / 目标删了这两种，第六轮 R6D（稿图 203）改了排法，测试挪到 `R6DUndoIncomeGoalsTests`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct R5BUndoIncomeTests {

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

    private func onNov20(_ tx: Transaction) -> Bool { StreetClock.calendar.isDate(tx.date, inSameDayAs: e5Date(2026, 11, 20)) }

    // MARK: - ① 核：撤那条回执，自动存的那一笔一起退

    /// 11.20 工资自动进（顺带自动存 £300 → 日本机票，同一条回执）→ 撤：工资那张、自动存的那张都删掉，日本机票回到 £500，
    /// 本月进账回到 £204.20；那一期记成跳过（H3-88 ①），下一张 12.20；再跑维护不会把 11.20 那笔又进一次。
    /// （这一条在改卡之前就是绿的：行为本来就是这样，`BillsEngine.postPeriod` 把自动存的几张记进同一条回执；改的只是卡上印不印。）
    @Test func undoingAnAutoLoggedSalaryTakesTheAutoSaveBackToo() throws {
        let w = try E5World()
        defer { w.tearDown() }
        try keepingSettings {
            let record = try #require(MockupScreensAIW4.autoLoggedSalary(w.ctx))
            let salary = try #require(BillsEngine.bill(id: MockupFixture.IDs.incomeSalaryTemplate, context: w.ctx))
            let japan = try #require(VaultEngine.goal(id: MockupFixture.IDs.goalJapan, context: w.ctx))
            #expect(record.changeActor == .auto)
            #expect(record.changeKind == .addIncome)
            let auto = HistoryEngine.autoPostedPeriod(record)
            #expect(auto?.templateID == salary.id, "前提：认得出是工资那条固定进账自动进的那一笔")
            let income = try #require(w.transactions.first { $0.billID == salary.id && onNov20($0) })
            let saved = w.transactions.filter { $0.source == ReceiptSource.autoSave && onNov20($0) }
            #expect(saved.count == 1, "前提：发工资后自动存了一笔")
            #expect(saved.map { e5Cents($0.amount) } == [30000])
            #expect(saved.map(\.vaultGoalID) == [japan.id])
            let haveBefore = VaultEngine.have(japan, context: w.ctx)
            let monthBefore = IncomeEngine.monthIncome(currency: "GBP", context: w.ctx)
            #expect(e5Cents(haveBefore) == 80000)
            #expect(e5Cents(monthBefore) == 340420)

            try HistoryEngine.undo(record, context: w.ctx)

            #expect(w.tx(income.id) == nil, "工资那张没删")
            #expect(saved.allSatisfy { w.tx($0.id) == nil }, "自动存的那一笔没跟着退")
            let haveAfter = VaultEngine.have(japan, context: w.ctx)
            let monthAfter = IncomeEngine.monthIncome(currency: "GBP", context: w.ctx)
            #expect(e5Cents(haveAfter) == 50000)
            #expect(e5Cents(monthAfter) == 20420)
            #expect(salary.skippedPeriodKey == BankKit.periodKey(for: e5Date(2026, 11, 20, 8, 0)), "那一期没记成跳过")
            #expect(STDates.md(salary.nextDueDate) == "12.20")
            let rerun = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 21, 9, 0))
            #expect(rerun.isEmpty, "维护又把 11.20 那笔进了一次")
        }
    }

    // MARK: - ② 撤销确认小票（稿图 185）

    /// 稿图 185：标题「撤销 · 自动进的 工资 £3,200」（标题由卡加「撤销 · 」），灰字「11.20 那条回执 · 自动的」，
    /// 五行 —— 那笔进账 · 收回 · 本月进账 £3,404 → £204 ／ 自动存的 · 一起收回 · 日本机票 £800 → £500 ／ 这一期 · 记成跳过 · 不再自动进（荧光黄）／
    /// 下一期 · 12.20 照常自动进 ／ 这次撤销 · 也记一条回执 · 它自己不能再撤。英文照 `i18n-en-9.js`（直引号）。
    @Test(arguments: ["zh-Hans", "en"])
    func autoLoggedSalaryUndoCardFollowsMockup185(_ lang: String) throws {
        let w = try E5World(lang: lang)
        defer { w.tearDown() }
        try keepingSettings {
            let record = try #require(MockupScreensAIW4.autoLoggedSalary(w.ctx))
            let plan = card(record, w, lang: lang)
            let title = AssistantWriteToolsReceiptCopy.undoTitle(plan.recordTitle, lang)
            if lang == "en" {
                #expect(title == "Undo · auto-logged Salary £3,200")
                #expect(plan.said == "the 11.20 history item · automatic")
                #expect(lines(plan) == ["The income | removed · income £3,404 → £204",
                                        "Auto-saved | back too · Japan flights £800 → £500",
                                        "This period | marked skipped · no auto-log",
                                        "Next period | 12.20 · auto-logs as usual",
                                        "This undo | logged too · can't be undone"])
                #expect(plan.lines.map(\.emphasis) == [nil, nil, "no auto-log", nil, nil])
            } else {
                #expect(title == "撤销 · 自动进的 工资 £3,200")
                #expect(plan.said == "11.20 那条回执 · 自动的")
                #expect(lines(plan) == ["那笔进账 | 收回 · 本月进账 £3,404 → £204",
                                        "自动存的 | 一起收回 · 日本机票 £800 → £500",
                                        "这一期 | 记成跳过 · 不再自动进",
                                        "下一期 | 12.20 照常自动进",
                                        "这次撤销 | 也记一条回执 · 它自己不能再撤"])
                #expect(plan.lines.map(\.emphasis) == [nil, nil, "不再自动进", nil, nil])
            }
            // 卡上说的就是按下去之后真的样子：撤完日本机票 £500、本月进账 £204.20、下一张 12.20。
            try HistoryEngine.undo(record, context: w.ctx)
            let japan = try #require(VaultEngine.goal(id: MockupFixture.IDs.goalJapan, context: w.ctx))
            let salary = try #require(BillsEngine.bill(id: MockupFixture.IDs.incomeSalaryTemplate, context: w.ctx))
            let have = VaultEngine.have(japan, context: w.ctx)
            let month = IncomeEngine.monthIncome(currency: "GBP", context: w.ctx)
            #expect(e5Cents(have) == 50000)
            #expect(e5Cents(month) == 20420)
            #expect(STDates.md(salary.nextDueDate) == "12.20")
        }
    }

    /// 没有自动存的进账没有「自动存的」那一行（UI-SPEC §3.24 末句）：日本机票关掉自动存之后再自动进。
    @Test func anAutoLoggedIncomeWithNothingAutoSavedHasNoAutoSavedLine() throws {
        let w = try E5World()
        defer { w.tearDown() }
        try keepingSettings {
            let japan = try #require(VaultEngine.goal(id: MockupFixture.IDs.goalJapan, context: w.ctx))
            japan.autoSaveAmount = nil
            try w.ctx.save()
            let record = try #require(MockupScreensAIW4.autoLoggedSalary(w.ctx))
            let autoSaved = w.transactions.filter { $0.source == ReceiptSource.autoSave && onNov20($0) }
            #expect(autoSaved.isEmpty, "前提：这一笔没有自动存")
            let plan = card(record, w, lang: "zh-Hans")
            #expect(AssistantWriteToolsReceiptCopy.undoTitle(plan.recordTitle, "zh-Hans") == "撤销 · 自动进的 工资 £3,200")
            #expect(lines(plan) == ["那笔进账 | 收回 · 本月进账 £3,404 → £204",
                                    "这一期 | 记成跳过 · 不再自动进",
                                    "下一期 | 12.20 照常自动进",
                                    "这次撤销 | 也记一条回执 · 它自己不能再撤"])
        }
    }

    /// 不是工资的固定进账：标题用它的进账来源名（同 52 屏那条回执「利息 +£…」），不发工资就没有自动存、没有「自动存的」那一行。
    /// 夹具：把工资那条固定进账的来源改成利息再自动进一次（只为走这条路；改完才写的一条）。
    @Test func aFixedIncomeThatIsNotSalaryUsesItsSourceName() throws {
        let w = try E5World()
        defer { w.tearDown() }
        try keepingSettings {
            let template = try #require(BillsEngine.bill(id: MockupFixture.IDs.incomeSalaryTemplate, context: w.ctx))
            template.categoryName = IncomeSource.interest.rawValue
            try w.ctx.save()
            let record = try #require(MockupScreensAIW4.autoLoggedSalary(w.ctx))
            let zh = card(record, w, lang: "zh-Hans")
            #expect(AssistantWriteToolsReceiptCopy.undoTitle(zh.recordTitle, "zh-Hans") == "撤销 · 自动进的 利息 £3,200")
            #expect(zh.lines.map(\.label) == ["那笔进账", "这一期", "下一期", "这次撤销"])
            let en = card(record, w, lang: "en")
            #expect(en.recordTitle == "auto-logged Interest £3,200")
        }
    }

    /// 那一笔不在这一期（上一期自动进的，到下一期才撤）：「那笔进账」只说「收回」，不印本月进账（同 171 第二张卡「上一期打的只写收回」）；
    /// 「自动存的」照印（那个目标现在存着多少 → 撤了之后）。
    @Test func anAutoLoggedIncomeFromAnEarlierPeriodOnlySaysRemoved() throws {
        let w = try E5World()
        defer { w.tearDown() }
        try keepingSettings {
            let record = try #require(MockupScreensAIW4.autoLoggedSalary(w.ctx))
            let plan = card(record, w, lang: "zh-Hans", now: e5Date(2026, 12, 2, 9, 0))
            #expect(lines(plan) == ["那笔进账 | 收回",
                                    "自动存的 | 一起收回 · 日本机票 £800 → £500",
                                    "这一期 | 记成跳过 · 不再自动进",
                                    "下一期 | 12.20 照常自动进",
                                    "这次撤销 | 也记一条回执 · 它自己不能再撤"])
        }
    }

    /// 撤自动打的固定账单那一种（171 第二张卡）不受影响：还是「自动打的」、四行（`AIW4UndoSkipTests` 逐字钉着另一份夹具，这里只核标题和行名）。
    /// 夹具那条 6 号、订阅铺的账单照 171 那一屏改叫品类名「视频会员」（稿图屏与夹具不用真公司名）。
    @Test func theAutoPrintedBillCardIsUnchanged() throws {
        let w = try E5World()
        defer { w.tearDown() }
        try keepingSettings {
            let bill = try #require(BillsEngine.bill(id: MockupFixture.IDs.billNetflix, context: w.ctx))
            for tx in w.transactions where tx.merchant == bill.merchant && StreetClock.calendar.isDate(tx.date, inSameDayAs: e5Date(2026, 11, 6)) {
                w.ctx.delete(tx)
            }
            bill.merchant = "视频会员"
            bill.nextDueDate = e5Date(2026, 11, 6, 6, 5)
            try w.ctx.save()
            let records = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 6, 9, 0))
            let auto = try #require(records.first { $0.entityIDs.contains(bill.id) })
            let plan = card(auto, w, lang: "zh-Hans")
            #expect(plan.recordTitle == "自动打的 视频会员 £15.99")
            #expect(plan.lines.map(\.label) == ["那张小票", "这一期", "下一期", "这次撤销"])
            #expect(plan.lines.map(\.value) == ["收回 · 订阅铺本月 £15.99 → £0", "记成跳过 · 不再自动打", "12.06 照常自动打",
                                                "也记一条回执 · 它自己不能再撤"])
        }
    }

    /// 新屏 185 / 186 登记进了稿图屏（`-v7Screen <id>`）：在各自那份里，也在总表里（改完才写的一条）。
    @Test func theNewScreensAreRegistered() {
        #expect(MockupScreensAIW4.screens.map(\.id).contains("185-chat-undo-income"))
        #expect(MockupScreensAIW7.screens.map(\.id).contains("186-chat-no-retry-more"))
        let all = MockupScreenRegistry.all().map(\.id)
        #expect(all.contains("185-chat-undo-income"))
        #expect(all.contains("186-chat-no-retry-more"))
        #expect(Set(all).count == all.count, "稿图屏的 id 有重复")
    }

    // MARK: - 171 第一张卡的标题（核：用那条回执自己的标题，RULINGS H2 ③；设计 11-15 照这个改了稿图）

    @Test(arguments: ["zh-Hans", "en"])
    func mockup171FirstCardTitleIsTheRecordsOwnTitle(_ lang: String) throws {
        let w = try E5World(lang: lang)
        defer { w.tearDown() }
        let edit = try #require(MockupScreensAIW4.rentEdit(w.ctx, lang: lang))
        let plan = card(edit, w, lang: lang)
        let want = lang == "en" ? "Undo · Edited fixed bill Rent" : "撤销 · 改了固定账单 房租"
        #expect(AssistantWriteToolsReceiptCopy.undoTitle(plan.recordTitle, lang) == want)
        #expect(plan.said == (lang == "en" ? "the 11.22 history item · by me" : "11.22 那条回执 · 我做的"))
    }
}
