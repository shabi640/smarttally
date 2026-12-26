//
//  AIW11KeeperIOUTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W11 跟进（总控 11-15 第 3 问「照现在留，但要补测试」）
//
//  掌柜引擎那条路（没联网的规则）「刚才那笔改成 X / 删掉刚才那笔」指到欠条本身（借出那一行）时，`KeeperEngine.applySingle`
//  走欠条那一页同一个函数（`IOUEngine.editIOU / deleteIOU`）：改金额、删、结清的不能改、删欠条连它独有的还款一起删。
//  1.0 的「刚才那笔」认记账时刻最大的那一笔：欠条记在 23:40（比夹具里最后写的晚），还款记在它之前（23:30），所以「刚才那笔」= 欠条。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW11KeeperIOUTests {

    private func rows(_ w: KeeperWorld) -> [Transaction] { (try? w.context.fetch(FetchDescriptor<Transaction>())) ?? [] }
    private func cents(_ v: Double?) -> Int { Int(((v ?? .nan) * 100).rounded()) }

    /// 一张借出给 `who` 的欠条（23:40 记），可选先还 `repaid`（还款行 23:30 记，挂在这张上）。
    private func iou(_ w: KeeperWorld, who: String, amount: Double, repaid: Double?) throws -> (iou: UUID, repayment: UUID?) {
        try IOUEngine.addIOU(.owedToMe, who: who, amount: amount, context: w.context, now: MockupFixture.date(2026, 11, 24, 23, 40))
        let iou = try #require(rows(w).first { $0.merchant == who && $0.kind == .loanOut })
        var repaymentID: UUID?
        if let repaid {
            try IOUEngine.settle(iou.id, amount: repaid, context: w.context, now: MockupFixture.date(2026, 11, 24, 23, 30))
            repaymentID = rows(w).first { $0.merchant == who && $0.kind == .loanRepay }?.id
        }
        w.engine.lastReceiptID = iou.id
        return (iou.id, repaymentID)
    }

    @Test("「刚才那笔改成 30」指到欠条本身 ⇒ 按「好」走 IOUEngine.editIOU（回执是改欠条、掌柜做的）")
    func editAmountGoesThroughEditIOU() async throws {
        let w = try KeeperWorld()
        let (id, _) = try iou(w, who: "W11K 阿青", amount: 24, repaid: nil)
        let out = await w.say("刚才那笔改成 30")
        let proposal = try #require(out.proposal, "\(out.shape)")
        let record = try w.engine.apply(proposal, context: w.context)
        #expect(record.changeKind == .editIOU)
        #expect(record.changeActor == .keeper)
        #expect(cents(w.transaction(id)?.amount) == 3_000)
    }

    @Test("「删掉刚才那笔」指到欠条本身 ⇒ 按「好」走 IOUEngine.deleteIOU：欠条连它独有的还款一起删")
    func deleteGoesThroughDeleteIOUWithItsRepayments() async throws {
        let w = try KeeperWorld()
        let (id, repayment) = try iou(w, who: "W11K 阿蓝", amount: 24, repaid: 10)
        let repaymentID = try #require(repayment)
        let out = await w.say("删掉刚才那笔")
        let proposal = try #require(out.proposal, "\(out.shape)")
        let record = try w.engine.apply(proposal, context: w.context)
        #expect(record.changeKind == .deleteIOU)
        #expect(w.transaction(id) == nil)
        #expect(w.transaction(repaymentID) == nil)
    }

    @Test("结清了的欠条：「刚才那笔改成 30」按「好」照实拒（alreadySettled），一个字节不写")
    func settledIOUCantBeEdited() async throws {
        let w = try KeeperWorld()
        let (id, _) = try iou(w, who: "W11K 阿紫", amount: 24, repaid: 24)
        let before = rows(w).map { String(describing: TransactionSnapshot($0)) }.sorted()
        let out = await w.say("刚才那笔改成 30")
        guard let proposal = out.proposal else {
            // 摆卡之前就拒了也算守住了（照实记下是哪一种）。
            Issue.record("没摆卡：\(out.shape)")
            return
        }
        #expect(throws: IOUEngine.Refusal.alreadySettled) { try w.engine.apply(proposal, context: w.context) }
        #expect(rows(w).map { String(describing: TransactionSnapshot($0)) }.sorted() == before)
        #expect(cents(w.transaction(id)?.amount) == 2_400)
    }
}
