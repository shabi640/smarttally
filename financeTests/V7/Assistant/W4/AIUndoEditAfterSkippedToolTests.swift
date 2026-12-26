//
//  AIUndoEditAfterSkippedToolTests.swift
//  financeTests · v7 AI 接口批 · 撤销对固定账单的改动，不许让撤掉的那一期回来：掌柜那条路与撤销确认小票
//
//  引擎层的同一条规矩见 `HistoryUndoEditAfterSkippedTests`（先撤自动打的那一期、再撤更早的改价 / 改日子，撤掉的那一期不许被维护重新记上）。这里核掌柜这一头：
//  a. 改价那条路走工具层：`ProposeUndoTool` 摆卡、按「好」，先撤 11.06 那张（A）、再撤改价，最后维护不再打 11.06；摆给改价的那张卡也是撤完 A 之后的样子（见 b）。
//  b. 撤完 A 之后给改价摆的撤销确认小票（中英）：只剩「金额」那一格 —— 照现有规矩（只带回一格）印成「会回到 · £9.99」，外加「这次撤销」；
//     **没有**「下一张回到」那一行（下一张还是 12.06，不会变）。改前这张卡写「金额回到 £12.99 → £9.99」「下一张回到 12.06 → 11.06」两行，后一行是错的：撤完并不会回到 11.06。
//  c. 改日子（6 号改 16 号，11.16 自动打、撤它）：给改日子摆的卡 —— 日子那一格会变（16 号 → 6 号）、下一张回到 12.06（不是 11.06）。
//
//  搭法：同 `AIUndoTwoPeriodsToolTests`，不用 `AIC1World`，在空库（`E5World(fixture: false)`）上自己搭一份服务：
//  `AssistantServices(handles:help:eval:)` + `previews.clock` / `previews.timer`（定时器不真睡）；起工具的任务、等卡摆进这一轮、按「好」同 `AIC1World.start` / `previews.approve`。
//  跑维护会写 `StreetSettings.lastBillsRunAt` / `lastPaydayAt`：每条测试前后照原样放回去。
//  夹具里不用真公司名。⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIUndoEditAfterSkippedToolTests {

    private let undoLine = "这次撤销 | 也记一条回执 · 它自己不能再撤"
    private let undoLineEn = "This undo | logged too · can't be undone"

    // MARK: 搭

    /// 一条每月 6 号自动打的账单（£9.99，订阅铺）：10.01 加、10.07 打了 10.06；10.20 做了一次改动（`edit` 由调用方给）；之后某个时刻自动打了一期（A）。
    private struct Story {
        let id: UUID
        let edit: ChangeRecord
        let a: ChangeRecord
    }

    private func pin(_ date: Date) { StreetClock.now = { date } }

    /// 跑维护会写这两样设置：每条测试前后照原样放回去。
    private func keepingSettings(_ body: () throws -> Void) rethrows {
        let run = StreetSettings.lastBillsRunAt, payday = StreetSettings.lastPaydayAt
        defer { StreetSettings.lastBillsRunAt = run; StreetSettings.lastPaydayAt = payday }
        try body()
    }

    private func addBill(_ w: E5World) throws -> RecurringTemplate {
        pin(e5Date(2026, 10, 1, 9, 0))
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        _ = try BillsEngine.add(name: "视频会员", amount: 9.99, currency: "GBP", day: 6, shop: "Subs",
                                context: w.ctx, now: e5Date(2026, 10, 1, 9, 0))
        let bill = try #require(w.templates.first { $0.merchant == "视频会员" })
        pin(e5Date(2026, 10, 7, 9, 0))
        let first = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 10, 7, 9, 0))
        try #require(first.count == 1, "前提：10.07 维护该打出 10.06 那一张，实际 \(first.count) 条")
        return bill
    }

    /// 10.20 改价 £12.99（edit）→ 11.07 按新价自动打了 11.06（A）。
    private func priceStory(_ w: E5World) throws -> Story {
        let bill = try addBill(w)
        pin(e5Date(2026, 10, 20, 9, 0))
        let edit = try BillsEngine.update(bill, amount: 12.99, context: w.ctx, now: e5Date(2026, 10, 20, 9, 0))
        pin(e5Date(2026, 11, 7, 9, 0))
        let made = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 7, 9, 0))
        let a = try #require(made.first, "前提：11.07 维护该打出 11.06 那一张")
        return Story(id: bill.id, edit: edit, a: a)
    }

    /// 10.20 把每月 6 号改成 16 号（下一张 11.06 → 11.16）→ 11.17 自动打了 11.16（A）。
    private func dayStory(_ w: E5World) throws -> Story {
        let bill = try addBill(w)
        pin(e5Date(2026, 10, 20, 9, 0))
        let edit = try BillsEngine.update(bill, day: 16, context: w.ctx, now: e5Date(2026, 10, 20, 9, 0))
        pin(e5Date(2026, 11, 17, 9, 0))
        let made = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 17, 9, 0))
        let a = try #require(made.first, "前提：11.17 维护该打出 11.16 那一张")
        return Story(id: bill.id, edit: edit, a: a)
    }

    private func services() -> AssistantServices {
        AssistantServices(handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
    }

    private func rows(_ plan: AssistantUndoPlan) -> [String] { plan.lines.map { "\($0.label) | \($0.value)" } }

    private func receipts(_ w: E5World, _ id: UUID) -> [String] {
        let list: [Transaction] = w.transactions.filter { $0.billID == id }
        return list.sorted { $0.date < $1.date }.map { "\(STDates.md($0.date)) \(abs(e5Cents($0.amount)))" }
    }

    // MARK: a. 掌柜那条路：改价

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

    @Test("a 改价那条路走掌柜：propose_undo 先撤 11.06 那张（A）、再撤改价，都 applied；价回 9.99、下一张仍 12.06、11 月仍是跳过，11.24 维护不再打 11.06")
    func keeperUndoesTheAutoPostThenThePriceEdit() async throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let savedRun = StreetSettings.lastBillsRunAt, savedPayday = StreetSettings.lastPaydayAt
        defer { StreetSettings.lastBillsRunAt = savedRun; StreetSettings.lastPaydayAt = savedPayday }

        let story = try priceStory(w)
        try #require(receipts(w, story.id) == ["10.06 999", "11.06 1299"], "前提：小票是 \(receipts(w, story.id))")
        let sv = services()
        let at = e5Date(2026, 11, 10, 9, 5)
        pin(at)
        sv.previews.clock = { at }
        sv.previews.timer = { _, _ in }
        let chat = KeeperChat()

        let runA = try await undoViaKeeper(story.a, w, sv, chat: chat, now: at)
        #expect(runA.status == "applied", "撤 A 那次状态是 \(runA.status)，预期 applied；卡 \(runA.card.lines.map { "\($0.label) | \($0.value)" })")
        let runEdit = try await undoViaKeeper(story.edit, w, sv, chat: chat, now: at)
        #expect(runEdit.status == "applied", "撤改价那次状态是 \(runEdit.status)，预期 applied；卡 \(runEdit.card.lines.map { "\($0.label) | \($0.value)" })")
        // 摆给改价的那张卡是撤完 A 之后的样子（同 b）：只有「会回到 · £9.99」与「这次撤销」。
        let editCard = runEdit.card.lines.map { "\($0.label) | \($0.value)" }
        #expect(editCard == ["会回到 | £9.99", undoLine], "撤改价那张卡的行是 \(editCard)")

        let template = try #require(BillsEngine.bill(id: story.id, context: w.ctx))
        #expect(e5Cents(template.amount) == 999, "撤改价之后金额是 \(e5Cents(template.amount)) 便士，预期 999")
        #expect(STDates.md(template.nextDueDate) == "12.06", "撤改价之后下一张是 \(STDates.md(template.nextDueDate))，预期 12.06")
        let want = BankKit.periodKey(for: e5Date(2026, 11, 6))
        #expect((template.skippedPeriodKey ?? "nil") == want, "撤改价之后 skippedPeriodKey = \(template.skippedPeriodKey ?? "nil")，预期 \(want)")
        let newerNow = try #require(HistoryEngine.record(id: story.a.id, context: w.ctx))
        let editNow = try #require(HistoryEngine.record(id: story.edit.id, context: w.ctx))
        #expect(newerNow.undoneAt != nil, "A 那条回执没标撤销")
        #expect(editNow.undoneAt != nil, "改价那条回执没标撤销")

        let rerun = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 24, 9, 41))
        #expect(rerun.isEmpty, "撤完之后 11.24 跑维护又打了 \(rerun.count) 条；小票 \(receipts(w, story.id))")
        #expect(receipts(w, story.id) == ["10.06 999"], "撤完之后小票是 \(receipts(w, story.id))，预期只剩 [10.06 999]")
    }

    // MARK: b. 撤完 A 之后给改价摆的卡

    @Test("b 撤完 A 之后给改价摆的撤销确认小票：只有「会回到 · £9.99」和「这次撤销」，没有「下一张回到」那一行；摆卡不写库",
          arguments: [("zh-Hans", ["会回到 | £9.99", "这次撤销 | 也记一条回执 · 它自己不能再撤"]),
                      ("en", ["Goes back to | £9.99", "This undo | logged too · can't be undone"])])
    func priceEditCardAfterTheAutoPostIsUndone(_ lang: String, _ expected: [String]) throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingSettings {
            let story = try priceStory(w)
            pin(e5Date(2026, 11, 10, 9, 5))
            try HistoryEngine.undo(story.a, context: w.ctx)
            let template = try #require(BillsEngine.bill(id: story.id, context: w.ctx))
            let before = TemplateSnapshot(template)
            let recordsBefore = w.records.count
            let receiptsBefore = receipts(w, story.id)

            let ctx = AssistantToolContext(modelContext: w.ctx, now: e5Date(2026, 11, 10, 9, 10), lang: lang, services: services())
            let plan = AssistantUndoPlan.make(story.edit, ctx: ctx)
            let lines = rows(plan)
            #expect(lines == expected, "撤完 A 之后给改价摆的卡（\(lang)）是 \(lines)，预期 \(expected)")
            let nextLabel = AssistantUndoFieldCopy.backLabel(.next, lang)
            #expect(plan.lines.contains { $0.label == nextLabel } == false, "卡上不该有「\(nextLabel)」那一行；整张卡 \(lines)")
            #expect(plan.lines.first?.emphasis == "£9.99", "「会回到」那一行荧光黄是 \(String(describing: plan.lines.first?.emphasis))，预期 £9.99")

            // 摆卡不写库。
            #expect(TemplateSnapshot(try #require(BillsEngine.bill(id: story.id, context: w.ctx))) == before, "摆卡改了模板")
            #expect(w.records.count == recordsBefore, "摆卡之后回执从 \(recordsBefore) 条变成 \(w.records.count) 条")
            #expect(receipts(w, story.id) == receiptsBefore, "摆卡之后小票变成 \(receipts(w, story.id))，摆卡之前是 \(receiptsBefore)")
        }
    }

    // MARK: c. 改日子的卡

    @Test("c 改日子（6 号改 16 号，11.16 自动打、撤它）之后给改日子摆的卡：日子那一格 16 号 → 6 号，下一张回到 12.06（不是 11.06）",
          arguments: [("zh-Hans", ["日期回到 | 16 号 → \u{2060}6 号", "下一张回到 | 12.16 → 12.06", "这次撤销 | 也记一条回执 · 它自己不能再撤"]),
                      ("en", ["Date back to | 16th → \u{2060}6th", "Next back to | 12.16 → 12.06", "This undo | logged too · can't be undone"])])
    func changeDayCardAfterTheAutoPostIsUndone(_ lang: String, _ expected: [String]) throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try keepingSettings {
            let story = try dayStory(w)
            pin(e5Date(2026, 11, 18, 9, 0))
            try HistoryEngine.undo(story.a, context: w.ctx)
            let template = try #require(BillsEngine.bill(id: story.id, context: w.ctx))
            let before = TemplateSnapshot(template)
            let ctx = AssistantToolContext(modelContext: w.ctx, now: e5Date(2026, 11, 18, 9, 5), lang: lang, services: services())
            let plan = AssistantUndoPlan.make(story.edit, ctx: ctx)
            let lines = rows(plan)
            #expect(lines == expected, "撤完 A 之后给改日子摆的卡（\(lang)）是 \(lines)，预期 \(expected)")
            #expect(TemplateSnapshot(try #require(BillsEngine.bill(id: story.id, context: w.ctx))) == before, "摆卡改了模板")
        }
    }
}
