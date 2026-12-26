//
//  AIW11BankRowEditTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W11（RULINGS H3-92、H5-108）：掌柜改 / 删进账、单条还款、金库存取
//
//  先红后绿：改之前 `propose_receipt_edit` 对这三档一律回 `unsupported`（FX-B 那道闸）⇒ 这里每条「摆卡 / 写进库」的断言都红。
//  夹具借复审的 `AIR1World`（内存库 + 稿图数据集 + 可推的钟）；要动的行都是测试里用引擎新记的（名字带 W11，不碰稿图那几行）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW11BankRowEditTests {

    // MARK: - 小工具

    private func cents(_ v: Double?) -> Int { Int(((v ?? .nan) * 100).rounded()) }

    private func ledger(_ w: AIR1World) -> String {
        w.transactions().map { String(describing: TransactionSnapshot($0)) }.sorted().joined(separator: "\n")
    }

    /// 一张借出给 `who` 的欠条（`amount`），可选先还 `repaid`；回欠条和那一笔还款。
    private func iou(_ w: AIR1World, who: String, amount: Double, repaid: Double?) throws -> (iou: Transaction, repayment: Transaction?) {
        try IOUEngine.addIOU(.owedToMe, who: who, amount: amount, context: w.context, now: w.clock.now.addingTimeInterval(-3_600))
        let iou = try #require(w.transactions().first { $0.merchant == who && $0.kind == .loanOut })
        guard let repaid else { return (iou, nil) }
        try IOUEngine.settle(iou.id, amount: repaid, context: w.context, now: w.clock.now)
        let row = try #require(w.transactions().first { $0.merchant == who && $0.kind == .loanRepay })
        return (iou, row)
    }

    /// 一个目标（`target`），存 `saved`；回目标和那一笔存钱。
    private func goal(_ w: AIR1World, name: String, target: Double, saved: Double, autoSave: Double? = nil) throws -> (goal: VaultGoal, deposit: Transaction) {
        try VaultEngine.addGoal(name: name, target: target, currency: "GBP", autoSaveAmount: autoSave, context: w.context, now: w.clock.now)
        let goal = try #require(VaultEngine.goals(context: w.context).first { $0.name == name })
        try VaultEngine.save(goalID: goal.id, amount: saved, context: w.context, now: w.clock.now)
        let row = try #require(VaultEngine.deposits(goalID: goal.id, context: w.context).last)
        return (goal, row)
    }

    // MARK: - 进账

    @Test("改一笔进账的金额：摆 74 那种确认小票，按「好」写进库（同 14 页的 60）、回执是掌柜做的")
    func incomeAmountEdit() async throws {
        let w = try AIR1World()
        try IncomeEngine.add(source: .transfer, amount: 200, from: "W11 妈妈", date: w.clock.now, repeatMonthly: false,
                             currency: "GBP", context: w.context, now: w.clock.now)
        let row = try #require(w.transactions().first { $0.merchant == "W11 妈妈" && $0.kind == .income })
        let (result, turn, approved) = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "set": ["amount": 250]],
                                                              said: "妈妈转的那笔是 250")
        #expect(result.error == nil, "\(result.error?.message ?? "")")
        let card = try #require(AIR1World.confirmCard(turn))
        #expect(card.title == "改金额 · 转账 · W11 妈妈")
        #expect(card.lines.first?.value == "+£200.00 → +£250.00")
        #expect(approved?.status == .applied)
        #expect(cents(w.transaction(row.id)?.amount) == -25_000)
        let record = try #require(approved?.recordID.flatMap { HistoryEngine.record(id: $0, context: w.context) })
        #expect(record.changeActor == .keeper)
        #expect(record.changeKind == .editAmount)
    }

    @Test("④ A：删一笔工资只删工资，自动存的那几张留着；卡上橙线写明、说要一起退就撤销那条进账回执")
    func salaryDeleteKeepsAutoSave() async throws {
        let w = try AIR1World()
        let g = try goal(w, name: "W11 机票", target: 5_000, saved: 10, autoSave: 300)
        try IncomeEngine.add(source: .salary, amount: 3_200, from: "W11 公司", date: w.clock.now, repeatMonthly: false,
                             currency: "GBP", context: w.context, now: w.clock.now)
        let salary = try #require(w.transactions().first { $0.merchant == "W11 公司" && $0.kind == .income })
        let auto = VaultEngine.deposits(goalID: g.goal.id, context: w.context).filter { $0.source == ReceiptSource.autoSave }
        try #require(auto.count == 1, "前提：工资顺带自动存了一笔")
        let (result, turn, approved) = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(salary.id.uuidString), "delete": true],
                                                              said: "把那笔工资删了")
        #expect(result.error == nil, "\(result.error?.message ?? "")")
        let card = try #require(AIR1World.confirmCard(turn))
        #expect(card.title == "删掉这笔进账")
        // 夹具里「日本机票」也设了发工资后自动存 £300：这一笔工资一共自动存了两笔。
        #expect(card.warn == "这笔工资当时自动存了 £600.00 → 日本机票、W11 机票：这里只删进账，金库里那几笔留着；要连自动存一起退回去，撤销那条进账回执。")
        #expect(approved?.status == .applied)
        #expect(w.transaction(salary.id) == nil)
        #expect(w.transaction(auto[0].id) != nil)
    }

    @Test("钱庄的行不换店、不贴 AA / 报销 / 退款（14 页的 64 只给税 / 保 / 线上）；贴税照摆卡")
    func bankRowsKeepTheirLimits() async throws {
        let w = try AIR1World()
        try IncomeEngine.add(source: .interest, amount: 4.2, from: "W11 利息", date: w.clock.now, repeatMonthly: false,
                             currency: "GBP", context: w.context, now: w.clock.now)
        let row = try #require(w.transactions().first { $0.merchant == "W11 利息" && $0.kind == .income })
        let before = ledger(w)
        #expect(await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "set": ["shop": "Coffee"]]).result.error?.code == .invalid)
        #expect(await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "add_tags": ["aa"]]).result.error?.code == .invalid)
        #expect(ledger(w) == before)
        let (result, _, approved) = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "add_tags": ["tax"]])
        #expect(result.error == nil)
        #expect(approved?.status == .applied)
    }

    @Test("欠条本身、报销照旧 unsupported（指 propose_iou），一个字节不写")
    func iouItselfStillRefused() async throws {
        let w = try AIR1World()
        let (iou, _) = try iou(w, who: "W11 阿青", amount: 30, repaid: nil)
        let before = ledger(w)
        let error = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(iou.id.uuidString), "delete": true]).result.error
        #expect(error?.code == .unsupported)
        #expect(error?.message.contains("propose_iou") == true)
        #expect(ledger(w) == before)
    }

    // MARK: - 单条还款（② A）

    @Test("还款改大到比欠的多 ⇒ invalid（说最多改成多少），不摆卡、不写；改到正好还清 ⇒ 欠条盖结清")
    func repaymentOverIsRefusedAndExactSettles() async throws {
        let w = try AIR1World()
        let (iou, repayment) = try iou(w, who: "W11 阿明", amount: 24, repaid: 10)
        let row = try #require(repayment)
        let before = ledger(w)
        let (over, turn, _) = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "set": ["amount": 30]])
        #expect(over.error?.code == .invalid)
        #expect(over.error?.message == "这一笔最多改成 £24.00，改成 £30.00 就比W11 阿明欠的多了。多出来的是什么钱，先问用户。")
        #expect(turn.blocks.isEmpty)
        #expect(ledger(w) == before)

        let (result, card, approved) = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "set": ["amount": 24]])
        #expect(result.error == nil)
        let lines = AIR1World.confirmCard(card)?.lines.map { "\($0.label)|\($0.value)" } ?? []
        #expect(lines.contains("欠条|W11 阿明欠我 £24.00 · 还剩 £14.00 → £0.00"))
        #expect(approved?.status == .applied)
        #expect(w.transaction(iou.id)?.settledAt != nil)
        #expect(IOUEngine.owedToMe(context: w.context).contains { $0.iouID == iou.id } == false)
    }

    @Test("② A：还清了的欠条，删掉它的还款 ⇒ 欠条重新挂回去、还剩照实算；卡上橙线写明")
    func deletingTheRepaymentOfASettledIOUReopensIt() async throws {
        let w = try AIR1World()
        let (iou, repayment) = try iou(w, who: "W11 Sam", amount: 24, repaid: 24)
        let row = try #require(repayment)
        try #require(w.transaction(iou.id)?.settledAt != nil, "前提：结清了")
        let (result, turn, approved) = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(row.id.uuidString), "delete": true])
        #expect(result.error == nil, "\(result.error?.message ?? "")")
        let card = try #require(AIR1World.confirmCard(turn))
        #expect(card.title == "删掉这笔还款")
        #expect(card.warn == "W11 Sam 那张原来已经还清：删了这一笔就重新挂回「别人欠我」。")
        #expect(approved?.status == .applied)
        #expect(w.transaction(row.id) == nil)
        #expect(w.transaction(iou.id)?.settledAt == nil)
        let open = IOUEngine.owedToMe(context: w.context).first { $0.iouID == iou.id }
        #expect(cents(open?.amount) == 2_400)
    }

    // MARK: - 金库（③ A）

    @Test("金库改 / 删完目标里的钱会变负 ⇒ invalid，不摆卡、不写")
    func vaultCantGoBelowZero() async throws {
        let w = try AIR1World()
        let (g, deposit) = try goal(w, name: "W11 应急", target: 3_000, saved: 100)
        try VaultEngine.withdraw(goalID: g.id, amount: 80, context: w.context, now: w.clock.now)
        let before = ledger(w)
        let edit = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(deposit.id.uuidString), "set": ["amount": 50]])
        #expect(edit.result.error?.code == .invalid)
        #expect(edit.result.error?.message == "改完「W11 应急」只剩 −£30.00：取出来的比存进去的多了。")
        let delete = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(deposit.id.uuidString), "delete": true])
        #expect(delete.result.error?.code == .invalid)
        #expect(ledger(w) == before)
    }

    @Test("③ A：存到了的目标，改小那一笔存钱 ⇒ 摘掉「存到了」；卡上印目标进度和橙线")
    func shrinkingADepositUnmarksTheGoal() async throws {
        let w = try AIR1World()
        let (g, deposit) = try goal(w, name: "W11 相机", target: 100, saved: 100)
        try #require(g.completedAt != nil, "前提：存到了")
        let (result, turn, approved) = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(deposit.id.uuidString), "set": ["amount": 60]])
        #expect(result.error == nil, "\(result.error?.message ?? "")")
        let card = try #require(AIR1World.confirmCard(turn))
        #expect(card.title == "改金额 · 存 · W11 相机")
        let lines = card.lines.map { "\($0.label)|\($0.value)" }
        #expect(lines.contains("W11 相机|£100 → £60 / £100"))
        #expect(card.warn == "W11 相机原来已经存到了：改完还差 £40.00，摘掉「存到了」，发工资后接着自动存。")
        #expect(approved?.status == .applied)
        #expect(VaultEngine.goal(id: g.id, context: w.context)?.completedAt == nil)
    }
}
