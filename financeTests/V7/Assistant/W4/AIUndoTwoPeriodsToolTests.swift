//
//  AIUndoTwoPeriodsToolTests.swift
//  financeTests · v7 AI 接口批 · 撤自动打 / 自动进的固定账单：连撤两期之后，撤销确认小票与掌柜那条路
//
//  引擎层的同一个毛病见 `HistoryUndoTwoPeriodsTests`（先撤新的、再撤旧的，旧的那一期不许被维护重新记上）。这里核掌柜这一头：
//  a. 撤完新的（12.20）之后，给旧的（11.20）摆的撤销确认小票（`propose_undo` / `AssistantUndoPlan.makeAutoLogged`，稿图 185）上「下一期」写的是撤了之后真的那一天
//     —— 「01.20 照常自动进」，不是 12.20（12.20 那笔刚撤过、模板上记着 12 月跳过）；摆卡不写库。中英各一遍。
//  b. 同 a，账单（支出）那一种（`makeAutoPosted`，稿图 171 第二张卡）：「01.06 照常自动打」。
//  c. 掌柜那条路连撤两期：`ProposeUndoTool` 摆卡、按「好」，先新后旧，再跑维护 —— 一张都不再打、两条回执都标了撤销、模板下一张 01.20。
//     收工资与固定账单各一遍（这里的工资没建金库目标、没有自动存；金库自动存不重复由 `HistoryUndoTwoPeriodsTests` 的 U6 核）。
//
//  搭法：c 不用 `AIC1World`（它带整份稿图夹具），照它的写法在空库（`E5World(fixture: false)`）上自己搭一份服务：
//  `AssistantServices(handles:help:eval:)` + `previews.clock` / `previews.timer`（定时器不真睡）；起工具的任务、等卡摆进这一轮、按「好」同 `AIC1World.start` / `previews.approve`。
//  跑维护会写 `StreetSettings.lastBillsRunAt` / `lastPaydayAt`：每条测试前后照原样放回去（同 `R5BUndoIncomeTests`）。
//  夹具里不用真公司名。⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIUndoTwoPeriodsToolTests {

    /// 一条连着自动打了两期、两期的回执都在的账单 / 进账。
    private struct Pair {
        let id: UUID
        let older: ChangeRecord
        let newer: ChangeRecord
        /// 撤完新的之后，旧的那条的撤销确认小票上「下一期」该写的日子（"01.20"）。
        let nextAfterBoth: String
        /// 两期之后摆卡 / 再跑维护的时刻。
        let laterAt: Date
        /// 新的那张小票的日子（撤之前取的）。
        let newerDate: Date
    }

    /// 跑维护会写这两样设置：每条测试前后照原样放回去。
    private func keepingSettings(_ body: () throws -> Void) rethrows {
        let run = StreetSettings.lastBillsRunAt, payday = StreetSettings.lastPaydayAt
        defer { StreetSettings.lastBillsRunAt = run; StreetSettings.lastPaydayAt = payday }
        try body()
    }

    private func printedDays(_ w: E5World, _ id: UUID) -> [String] {
        let rows: [Transaction] = w.transactions.filter { $0.billID == id }
        return rows.sorted { $0.date < $1.date }.map { STDates.md($0.date) }
    }

    /// 两个月各自动打（进）一次：income = 每月 20 号发工资（11.20、12.20）；否则每月 6 号的固定账单（11.06、12.06）。回两期的回执。
    private func makePair(_ w: E5World, income: Bool) throws -> Pair {
        let id: UUID
        let firstRun: Date, secondRun: Date, laterAt: Date
        let days: [String]
        let nextAfterBoth: String
        if income {
            let added = try BillsEngine.add(name: "UT2 公司", amount: 3200, currency: "GBP", day: 20, shop: nil,
                                            income: .salary, context: w.ctx, now: e5Date(2026, 10, 25))
            id = try #require(added.entityIDs.first)
            firstRun = e5Date(2026, 11, 21, 9, 0); secondRun = e5Date(2026, 12, 21, 9, 0); laterAt = e5Date(2026, 12, 22, 9, 0)
            days = ["11.20", "12.20"]; nextAfterBoth = "01.20"
        } else {
            let added = try BillsEngine.add(name: "UT2 房租", amount: 1200, currency: "GBP", day: 6, shop: nil,
                                            context: w.ctx, now: e5Date(2026, 10, 25))
            id = try #require(added.entityIDs.first)
            firstRun = e5Date(2026, 11, 7, 9, 0); secondRun = e5Date(2026, 12, 7, 9, 0); laterAt = e5Date(2026, 12, 8, 9, 0)
            days = ["11.06", "12.06"]; nextAfterBoth = "01.06"
        }
        let first = try BillsEngine.runDue(context: w.ctx, now: firstRun)
        let second = try BillsEngine.runDue(context: w.ctx, now: secondRun)
        let olderList = first.filter { $0.entityIDs.contains(id) }
        let newerList = second.filter { $0.entityIDs.contains(id) }
        try #require(olderList.count == 1, "前提：第一趟维护恰好 1 条回执含这条模板")
        try #require(newerList.count == 1, "前提：第二趟维护恰好 1 条回执含这条模板")
        let printed = printedDays(w, id)
        try #require(printed == days, "前提：模板打出来的小票日子是 \(printed)，预期 \(days)")
        let rows: [Transaction] = w.transactions.filter { $0.billID == id }
        let newerDate = try #require(rows.max { $0.date < $1.date }).date
        return Pair(id: id, older: olderList[0], newer: newerList[0], nextAfterBoth: nextAfterBoth, laterAt: laterAt, newerDate: newerDate)
    }

    private func services() -> AssistantServices {
        AssistantServices(handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
    }

    private func nextLine(_ plan: AssistantUndoPlan, lang: String) -> String? {
        let label = AssistantUndoFieldCopy.nextPeriodLabel(lang)
        return plan.lines.first { $0.label == label }?.value
    }

    /// 撤完新的之后给旧的摆撤销确认小票（`AssistantUndoPlan.make`）：「下一期」写撤了之后真的那一天；摆卡不写库。
    private func checkOlderCardAfterNewerUndone(income: Bool, lang: String, expected: String) throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingSettings {
            let pair = try makePair(w, income: income)
            do { try HistoryEngine.undo(pair.newer, context: w.ctx) } catch {
                Issue.record("undo(新) 抛了：\(error)")
                return
            }
            let template = try #require(BillsEngine.bill(id: pair.id, context: w.ctx))
            let nextBefore = STDates.md(template.nextDueDate), keyBefore = template.skippedPeriodKey ?? "nil"
            let daysBefore = printedDays(w, pair.id)
            let recordsBefore = w.records.count

            let toolContext = AssistantToolContext(modelContext: w.ctx, now: pair.laterAt, lang: lang, services: services())
            let plan = AssistantUndoPlan.make(pair.older, ctx: toolContext)

            let rows: [String] = plan.lines.map { "\($0.label) | \($0.value)" }
            let found = try #require(nextLine(plan, lang: lang), "卡上没有「下一期」那一行；标题 \(plan.recordTitle)；整张卡 \(rows)")
            #expect(found == expected, "卡在撤完新的之后写「\(found)」，预期「\(expected)」；标题 \(plan.recordTitle)；整张卡 \(rows)")

            // 摆卡不写库：小票、回执条数、模板的下一张和跳过记号都没动。
            let after = try #require(BillsEngine.bill(id: pair.id, context: w.ctx))
            #expect(printedDays(w, pair.id) == daysBefore, "摆卡之后小票日子变成 \(printedDays(w, pair.id))，摆卡之前是 \(daysBefore)")
            #expect(w.records.count == recordsBefore, "摆卡之后回执从 \(recordsBefore) 条变成 \(w.records.count) 条")
            #expect(STDates.md(after.nextDueDate) == nextBefore, "摆卡把模板下一张从 \(nextBefore) 改成了 \(STDates.md(after.nextDueDate))")
            #expect((after.skippedPeriodKey ?? "nil") == keyBefore, "摆卡把 skippedPeriodKey 从 \(keyBefore) 改成了 \(after.skippedPeriodKey ?? "nil")")
        }
    }

    // MARK: a. 固定进账（稿图 185）

    @Test("a 撤完新的之后，给旧的那条固定进账摆的撤销确认小票「下一期」写 01.20（不写 12.20），摆卡不写库",
          arguments: [("zh-Hans", "01.20 照常自动进"), ("en", "01.20 · auto-logs as usual")])
    func olderIncomeCardAfterNewerUndone(_ lang: String, _ expected: String) throws {
        try checkOlderCardAfterNewerUndone(income: true, lang: lang, expected: expected)
    }

    // MARK: b. 固定账单（稿图 171 第二张卡）

    @Test("b 同 a，固定账单（支出）那一种：「下一期」写 01.06（不写 12.06）",
          arguments: [("zh-Hans", "01.06 照常自动打"), ("en", "01.06 · auto-prints as usual")])
    func olderBillCardAfterNewerUndone(_ lang: String, _ expected: String) throws {
        try checkOlderCardAfterNewerUndone(income: false, lang: lang, expected: expected)
    }

    // MARK: c. 掌柜那条路连撤两期

    /// 掌柜这一头的一次撤销：`propose_undo(target:)` 摆卡 → 按「好」。回卡和落点状态。
    private func undoViaKeeper(_ record: ChangeRecord, _ w: E5World, _ services: AssistantServices, chat: KeeperChat,
                               now: Date) async throws -> (card: KeeperConfirmCardModel, status: String) {
        let turn = chat.begin(said: "撤销", at: now, scrollsIntoView: false)
        let ctx = AssistantToolContext(modelContext: w.ctx, now: now, lang: "zh-Hans", utterance: "撤销", turn: turn, services: services)
        let input: AssistantJSON = ["target": .string(AssistantRecordRef.short(record.id))]
        let task = Task { @MainActor in await ProposeUndoTool().call(input, ctx) }
        for _ in 0..<500 where turn.blocks.isEmpty { await Task.yield() }
        var shown: KeeperConfirmCardModel?
        for block in turn.blocks { if case .confirm(let card) = block { shown = card; break } }
        let card = try #require(shown, "前提：摆出了撤销确认小票")
        services.previews.approve(card.previewID)
        var status = ""
        switch await task.value {
        case .ok(let json): status = json["status"]?.stringValue ?? ""
        case .failed(let error): status = "failed: \(error.message)"
        }
        return (card, status)
    }

    private func checkKeeperUndoesTwoPeriods(income: Bool) async throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let savedRun = StreetSettings.lastBillsRunAt, savedPayday = StreetSettings.lastPaydayAt
        defer { StreetSettings.lastBillsRunAt = savedRun; StreetSettings.lastPaydayAt = savedPayday }

        let pair = try makePair(w, income: income)
        let sv = services()
        let at = pair.laterAt
        sv.previews.clock = { at }
        sv.previews.timer = { _, _ in }
        let chat = KeeperChat()

        // 先撤新的，再撤旧的：两次都是「propose_undo → 好」。
        let newerRun = try await undoViaKeeper(pair.newer, w, sv, chat: chat, now: at)
        #expect(newerRun.status == "applied", "撤新的那次状态是 \(newerRun.status)，预期 applied；卡 \(newerRun.card.lines.map { "\($0.label) | \($0.value)" })")
        let olderRun = try await undoViaKeeper(pair.older, w, sv, chat: chat, now: at)
        #expect(olderRun.status == "applied", "撤旧的那次状态是 \(olderRun.status)，预期 applied；卡 \(olderRun.card.lines.map { "\($0.label) | \($0.value)" })")

        // 摆旧的那张卡时新的已经撤了：「下一期」写 01.xx（同 a / b）。
        let label = AssistantUndoFieldCopy.nextPeriodLabel("zh-Hans")
        let cardNext = olderRun.card.lines.first { $0.label == label }?.value ?? "-"
        #expect(cardNext.hasPrefix(pair.nextAfterBoth), "撤旧的那张卡上「下一期」写「\(cardNext)」，预期以 \(pair.nextAfterBoth) 开头")

        // 两条回执都标了撤销；模板的下一张没往回拨。
        let newerNow = try #require(HistoryEngine.record(id: pair.newer.id, context: w.ctx))
        let olderNow = try #require(HistoryEngine.record(id: pair.older.id, context: w.ctx))
        #expect(newerNow.undoneAt != nil, "新的那条回执没标撤销")
        #expect(olderNow.undoneAt != nil, "旧的那条回执没标撤销")
        let template = try #require(BillsEngine.bill(id: pair.id, context: w.ctx))
        let nextNow = STDates.md(template.nextDueDate)
        #expect(nextNow == pair.nextAfterBoth, "两期都撤完之后模板下一张是 \(nextNow)，预期 \(pair.nextAfterBoth)")
        #expect(printedDays(w, pair.id).isEmpty, "两期都撤完之后这条模板的小票还剩 \(printedDays(w, pair.id))")

        // 再跑维护：一张都不再打。
        let rerun = try BillsEngine.runDue(context: w.ctx, now: pair.laterAt)
        let left = printedDays(w, pair.id)
        #expect(rerun.isEmpty, "两期都撤完之后再跑维护又打了 \(rerun.count) 条；剩下的小票日子 \(left)；模板下一张 \(nextNow)")
        #expect(left.isEmpty, "两期都撤完之后再跑维护，这条模板的小票不该剩：\(left)")
    }

    @Test("c 掌柜那条路连撤两期（固定进账）：先撤新的、再撤旧的，再跑维护一张都不再进、两条回执都标了撤销、模板下一张 01.20")
    func keeperUndoesTwoIncomePeriods() async throws {
        try await checkKeeperUndoesTwoPeriods(income: true)
    }

    @Test("c 掌柜那条路连撤两期（固定账单）：同上，下一张 01.06")
    func keeperUndoesTwoBillPeriods() async throws {
        try await checkKeeperUndoesTwoPeriods(income: false)
    }
}
