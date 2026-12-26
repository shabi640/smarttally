//
//  AIW11UndoTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W11 跟进（总控 11-15）：这一批新开的每种回执撤一次、整组撤一次、和 W4 的两种撞车
//
//  设计页 §7 列的 `AIW11UndoTests`。每条：记下改前的账本（小票整行、目标、固定账单），掌柜办一次、按「好」，撤销，账本逐格回到改前。
//  这一批没有新回执种类（`.editAmount` / `.editTime` / `.deleteReceipt` / `.addBill`），撤销走现成的 `HistoryEngine.undo`；
//  新的是载荷里多带的「被摘 / 盖结清的那几行」「目标的『存到了』」—— 这里守它们撤得回去。
//  撞车：撤一条改还款 / 改存取的回执之前，之后又动过同一张欠条 / 同一个目标 ⇒ 撤不了（W4 / FX-C 那条线：要先撤后面那条）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW11UndoTests {

    // MARK: - 小工具

    /// 整本账（小票整行 + 目标 + 固定账单），逐格比。
    private func ledger(_ w: AIR1World) -> String {
        let c = w.context
        let txs = w.transactions().map { String(describing: TransactionSnapshot($0)) }.sorted()
        let goals = ((try? c.fetch(FetchDescriptor<VaultGoal>())) ?? []).map { String(describing: VaultGoalSnapshot($0)) }.sorted()
        let bills = ((try? c.fetch(FetchDescriptor<RecurringTemplate>())) ?? []).map {
            "\($0.id)|\($0.merchant)|\($0.amount)|\($0.anchorDay)|\($0.isActive)|\($0.nextDueDate)|\(String(describing: $0.categoryName))"
        }.sorted()
        return [txs, goals, bills].map { $0.joined(separator: "\n") }.joined(separator: "\n====\n")
    }

    /// 掌柜办一次（摆卡、按「好」），回这一次记下的全部回执。
    private func apply(_ w: AIR1World, _ tool: any AssistantTool, _ input: AssistantJSON) async throws -> [ChangeRecord] {
        let (result, _, approved) = await w.callAndApprove(tool, input, said: "W11 撤销")
        try #require(result.error == nil, "\(result.error?.message ?? "")")
        try #require(approved?.status == .applied, "\(String(describing: approved?.status)) \(approved?.error ?? "")")
        let ids = approved.map { $0.recordIDs.isEmpty ? [$0.recordID].compactMap { $0 } : $0.recordIDs } ?? []
        return ids.compactMap { HistoryEngine.record(id: $0, context: w.context) }
    }

    /// 撤这几条（后记的先撤），回撤完的账本。
    private func undoAll(_ w: AIR1World, _ records: [ChangeRecord]) throws {
        for r in records.reversed() { try HistoryEngine.undo(r, context: w.context) }
    }

    private func settledIOU(_ w: AIR1World, who: String, amount: Double, repaid: Double) throws -> (iou: UUID, repayment: Transaction) {
        try IOUEngine.addIOU(.owedToMe, who: who, amount: amount, context: w.context, now: w.clock.now.addingTimeInterval(-3_600))
        let iou = try #require(w.transactions().first { $0.merchant == who && $0.kind == .loanOut })
        try IOUEngine.settle(iou.id, amount: repaid, context: w.context, now: w.clock.now)
        let row = try #require(w.transactions().first { $0.merchant == who && $0.kind == .loanRepay })
        return (iou.id, row)
    }

    private func reachedGoal(_ w: AIR1World, name: String) throws -> (goal: VaultGoal, deposit: Transaction) {
        try VaultEngine.addGoal(name: name, target: 100, currency: "GBP", context: w.context, now: w.clock.now)
        let goal = try #require(VaultEngine.goals(context: w.context).first { $0.name == name })
        try VaultEngine.save(goalID: goal.id, amount: 100, context: w.context, now: w.clock.now)
        let row = try #require(VaultEngine.deposits(goalID: goal.id, context: w.context).last)
        try #require(goal.completedAt != nil, "前提：存到了")
        return (goal, row)
    }

    // MARK: - 每种撤一次

    @Test("改进账金额 / 删进账：撤一次，账本逐格回到改前")
    func incomeEditAndDeleteUndo() async throws {
        let w = try AIR1World()
        try IncomeEngine.add(source: .transfer, amount: 200, from: "W11U 妈妈", date: w.clock.now, repeatMonthly: false,
                             currency: "GBP", context: w.context, now: w.clock.now)
        let row = try #require(w.transactions().first { $0.merchant == "W11U 妈妈" && $0.kind == .income })
        let before = ledger(w)
        try undoAll(w, try await apply(w, ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "set": ["amount": 250]]))
        #expect(ledger(w) == before)
        try undoAll(w, try await apply(w, ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "delete": true]))
        #expect(ledger(w) == before)
    }

    @Test("改小还款（摘结清）/ 删还款（摘结清）/ 改到正好还清（盖结清）：各撤一次，欠条与还款行的结清都回到改前")
    func repaymentUndoRestoresSettlement() async throws {
        let w = try AIR1World()
        let (iou, row) = try settledIOU(w, who: "W11U 阿明", amount: 24, repaid: 24)
        let before = ledger(w)
        try undoAll(w, try await apply(w, ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "set": ["amount": 20]]))
        #expect(ledger(w) == before)
        #expect(w.transaction(iou)?.settledAt != nil)
        try undoAll(w, try await apply(w, ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "delete": true]))
        #expect(ledger(w) == before)

        let (iou2, _) = try settledIOU(w, who: "W11U 小周", amount: 50, repaid: 20)
        let row2 = try #require(w.transactions().first { $0.merchant == "W11U 小周" && $0.kind == .loanRepay })
        let before2 = ledger(w)
        let records = try await apply(w, ProposeReceiptEditTool(), ["id": .string(row2.id.uuidString), "set": ["amount": 50]])
        #expect(w.transaction(iou2)?.settledAt != nil)                    // 盖上了
        try undoAll(w, records)
        #expect(ledger(w) == before2)
        #expect(w.transaction(iou2)?.settledAt == nil)
    }

    @Test("改小存钱 / 删存钱（摘「存到了」）：各撤一次，目标与那一行回到改前")
    func vaultUndoRestoresReached() async throws {
        let w = try AIR1World()
        let (g, row) = try reachedGoal(w, name: "W11U 相机")
        let before = ledger(w)
        try undoAll(w, try await apply(w, ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "set": ["amount": 60]]))
        #expect(ledger(w) == before)
        #expect(VaultEngine.goal(id: g.id, context: w.context)?.completedAt != nil)
        try undoAll(w, try await apply(w, ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "delete": true]))
        #expect(ledger(w) == before)
    }

    @Test("只设固定进账（B）：撤一次，那一条固定进账没了，账本回到改前")
    func fixedIncomeOnlyUndo() async throws {
        let w = try AIR1World()
        let before = ledger(w)
        let records = try await apply(w, ProposeBillTool(), ["action": "add", "income_source": "interest", "name": "W11U 存款利息",
                                                            "amount": 4, "day": 27])
        #expect(IncomeEngine.fixedIncome(context: w.context).contains { $0.merchant == "W11U 存款利息" })
        try undoAll(w, records)
        #expect(ledger(w) == before)
    }

    // MARK: - 整组撤

    @Test("一次改了两样（金额 + 备注）的还款：回执卡的「撤销」整组撤，账本回到改前")
    func groupUndoOfARepaymentEdit() async throws {
        let w = try AIR1World()
        let (_, row) = try settledIOU(w, who: "W11U Sam", amount: 24, repaid: 24)
        let before = ledger(w)
        let records = try await apply(w, ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "set": ["amount": 20, "note": "W11U 两样"]])
        try #require(records.count == 2, "前提：记了两条回执")
        let result = try #require(w.previews.undoStub(records[0].id, context: w.context))
        #expect(result.left.isEmpty)
        #expect(ledger(w) == before)
    }

    // MARK: - W4 的两种撞车

    @Test("撞车一：改了一笔还款（欠条重新挂回）之后又改了那张欠条的金额 ⇒ 改还款那条撤不了，要先撤后面那条")
    func repaymentEditThenIOUEditCollides() async throws {
        let w = try AIR1World()
        let (iou, row) = try settledIOU(w, who: "W11U 阿青", amount: 24, repaid: 24)
        let records = try await apply(w, ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "set": ["amount": 20]])
        let first = try #require(records.first)
        let later = try IOUEngine.editIOU(iou, amount: 30, context: w.context, now: w.clock.now.addingTimeInterval(60))
        #expect(HistoryEngine.canUndo(first, context: w.context) == false)
        #expect(HistoryEngine.undoRefusal(first, context: w.context) != nil)
        try HistoryEngine.undo(later, context: w.context)                 // 先撤后面那条
        #expect(HistoryEngine.canUndo(first, context: w.context))
    }

    @Test("撞车二：改小一笔存钱（摘了「存到了」）之后又改了那个目标 ⇒ 改存钱那条撤不了，要先撤后面那条")
    func depositEditThenGoalEditCollides() async throws {
        let w = try AIR1World()
        let (g, row) = try reachedGoal(w, name: "W11U 旅行")
        let records = try await apply(w, ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "set": ["amount": 60]])
        let first = try #require(records.first)
        let goal = try #require(VaultEngine.goal(id: g.id, context: w.context))
        let later = try VaultEngine.editGoal(goal, name: goal.name, target: 200, deadline: nil, autoSaveAmount: nil,
                                             context: w.context, now: w.clock.now.addingTimeInterval(60))
        #expect(HistoryEngine.canUndo(first, context: w.context) == false)
        try HistoryEngine.undo(later, context: w.context)
        #expect(HistoryEngine.canUndo(first, context: w.context))
    }
}
