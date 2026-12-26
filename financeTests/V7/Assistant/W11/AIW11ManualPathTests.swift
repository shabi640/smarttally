//
//  AIW11ManualPathTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W11（RULINGS H5-108 ② ③）：手动小票页（14）那条路一起修
//
//  14 页的 60 改金额 / 47 删除调的就是 `ReceiptWriter.editAmount / delete`（掌柜那两条路也是）。改之前这两个函数对还款 / 存取行
//  一条规矩都不查（W11 设计页 §1.5-a / b）：还清的欠条改小 / 删还款之后还盖着「结清」、改大能比欠的多、目标里的钱能变负、
//  「存到了」不重算 ⇒ 下面每条都红。47 的单子上多印欠条 / 目标那一行（和掌柜的确认小票同一句话）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW11ManualPathTests {

    private func cents(_ v: Double?) -> Int { Int(((v ?? .nan) * 100).rounded()) }

    private func rows(_ w: AIR1World) -> String {
        w.transactions().map { String(describing: TransactionSnapshot($0)) }.sorted().joined(separator: "\n")
    }

    private func settledIOU(_ w: AIR1World, who: String, amount: Double, repaid: Double) throws -> (iou: UUID, repayment: Transaction) {
        try IOUEngine.addIOU(.owedToMe, who: who, amount: amount, context: w.context, now: w.clock.now.addingTimeInterval(-3_600))
        let iou = try #require(w.transactions().first { $0.merchant == who && $0.kind == .loanOut })
        try IOUEngine.settle(iou.id, amount: repaid, context: w.context, now: w.clock.now)
        let row = try #require(w.transactions().first { $0.merchant == who && $0.kind == .loanRepay })
        return (iou.id, row)
    }

    // MARK: - ② 还款

    @Test("60：还清的欠条改小那笔还款 ⇒ 欠条重新挂回、还剩照实；撤销那一条 ⇒ 原样回来（又是结清）")
    func shrinkingARepaymentReopensTheIOUAndUndoRestores() throws {
        let w = try AIR1World()
        let (iou, row) = try settledIOU(w, who: "W11M 阿明", amount: 24, repaid: 24)
        let record = try #require(try ReceiptWriter.editAmount(row, to: 20, context: w.context))
        #expect(w.transaction(iou)?.settledAt == nil)
        #expect(w.transaction(row.id)?.settledAt == nil)
        let open = IOUEngine.owedToMe(context: w.context).first { $0.iouID == iou }
        #expect(cents(open?.amount) == 400)
        #expect(record.detailZh == "欠条重新挂回 · 还剩 £4.00")
        try HistoryEngine.undo(record, context: w.context)
        #expect(w.transaction(iou)?.settledAt != nil)
        #expect(cents(w.transaction(row.id)?.amount) == -2_400)
        #expect(IOUEngine.owedToMe(context: w.context).contains { $0.iouID == iou } == false)
    }

    @Test("47：还清的欠条删掉那笔还款 ⇒ 欠条重新挂回；单子上印欠条那一行；撤销 ⇒ 还款回来、又是结清")
    func deletingARepaymentReopensTheIOU() throws {
        let w = try AIR1World()
        let (iou, row) = try settledIOU(w, who: "W11M Sam", amount: 24, repaid: 24)
        let sheet = ReceiptConsequences.forDelete(row, context: w.context, now: w.clock.now, lang: "zh-Hans")
        #expect(sheet.lines.contains { $0.k == "欠条" && $0.v == "W11M Sam 欠我 £24.00 · 还剩 £0.00 → £24.00" })
        let rowID = row.id
        let record = try ReceiptWriter.delete(row, context: w.context)
        #expect(w.transaction(rowID) == nil)
        #expect(w.transaction(iou)?.settledAt == nil)
        try HistoryEngine.undo(record, context: w.context)
        #expect(w.transaction(rowID) != nil)
        #expect(w.transaction(iou)?.settledAt != nil)
    }

    @Test("60：还款改大到比欠的多 ⇒ 拒（IOUEngine.Refusal.overpaid），一个字节不写；弹层上那一句说最多多少")
    func growingARepaymentPastTheIOUIsRefused() throws {
        let w = try AIR1World()
        try IOUEngine.addIOU(.owedToMe, who: "W11M 小周", amount: 50, context: w.context, now: w.clock.now.addingTimeInterval(-3_600))
        let iou = try #require(w.transactions().first { $0.merchant == "W11M 小周" && $0.kind == .loanOut })
        try IOUEngine.settle(iou.id, amount: 20, context: w.context, now: w.clock.now)
        let row = try #require(w.transactions().first { $0.merchant == "W11M 小周" && $0.kind == .loanRepay })
        let before = rows(w)
        #expect(throws: IOUEngine.Refusal.overpaid) { try ReceiptWriter.editAmount(row, to: 60, context: w.context) }
        #expect(rows(w) == before)
        #expect(ReceiptRules.bankEditFailure(IOUEngine.Refusal.overpaid, tx: row, context: w.context, lang: "zh-Hans")
                == "比欠条欠的多了：这一笔最多 £50.00。")
    }

    // MARK: - ③ 金库

    @Test("60：存到了的目标改小那笔存钱 ⇒ 摘掉「存到了」；撤销 ⇒ 又是存到了")
    func shrinkingADepositUnmarksAndUndoRestores() throws {
        let w = try AIR1World()
        try VaultEngine.addGoal(name: "W11M 相机", target: 100, currency: "GBP", context: w.context, now: w.clock.now)
        let goal = try #require(VaultEngine.goals(context: w.context).first { $0.name == "W11M 相机" })
        try VaultEngine.save(goalID: goal.id, amount: 100, context: w.context, now: w.clock.now)
        try #require(goal.completedAt != nil, "前提：存到了")
        let row = try #require(VaultEngine.deposits(goalID: goal.id, context: w.context).last)
        let record = try #require(try ReceiptWriter.editAmount(row, to: 70, context: w.context))
        #expect(VaultEngine.goal(id: goal.id, context: w.context)?.completedAt == nil)
        try HistoryEngine.undo(record, context: w.context)
        #expect(VaultEngine.goal(id: goal.id, context: w.context)?.completedAt != nil)
        #expect(cents(w.transaction(row.id)?.amount) == 10_000)
    }

    @Test("47：删一笔存钱会让目标变负 ⇒ 拒（VaultEngine.Refusal.insufficientFunds），行还在；单子不印目标那一行")
    func deletingADepositThatWouldGoNegativeIsRefused() throws {
        let w = try AIR1World()
        try VaultEngine.addGoal(name: "W11M 应急", target: 3_000, currency: "GBP", context: w.context, now: w.clock.now)
        let goal = try #require(VaultEngine.goals(context: w.context).first { $0.name == "W11M 应急" })
        try VaultEngine.save(goalID: goal.id, amount: 100, context: w.context, now: w.clock.now)
        let row = try #require(VaultEngine.deposits(goalID: goal.id, context: w.context).last)
        try VaultEngine.withdraw(goalID: goal.id, amount: 60, context: w.context, now: w.clock.now)
        let before = rows(w)
        #expect(throws: VaultEngine.Refusal.insufficientFunds) { try ReceiptWriter.delete(row, context: w.context) }
        #expect(rows(w) == before)
        let sheet = ReceiptConsequences.forDelete(row, context: w.context, now: w.clock.now, lang: "zh-Hans")
        #expect(sheet.lines.contains { $0.k == "W11M 应急" } == false)
    }

    @Test("47：删一笔存钱（目标够）⇒ 单子上印目标那一行「£150 → £100 / £3,000」")
    func deletingADepositPrintsTheGoalLine() throws {
        let w = try AIR1World()
        try VaultEngine.addGoal(name: "W11M 旅行", target: 3_000, currency: "GBP", context: w.context, now: w.clock.now)
        let goal = try #require(VaultEngine.goals(context: w.context).first { $0.name == "W11M 旅行" })
        try VaultEngine.save(goalID: goal.id, amount: 100, context: w.context, now: w.clock.now)
        try VaultEngine.save(goalID: goal.id, amount: 50, context: w.context, now: w.clock.now.addingTimeInterval(60))
        let row = try #require(VaultEngine.deposits(goalID: goal.id, context: w.context).last)
        let sheet = ReceiptConsequences.forDelete(row, context: w.context, now: w.clock.now, lang: "zh-Hans")
        #expect(sheet.lines.contains { $0.k == "W11M 旅行" && $0.v == "£150 → £100 / £3,000" })
    }
}
