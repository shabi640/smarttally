//
//  AIR1WriteLandingTests.swift
//  financeTests · v7 AI 接口批 · 对抗复审 R1：用户按了「好」之后，写下去的和卡上印的 / 手动柜台的规矩对不对得上
//
//  ⚠️ 这一套是**红测试**（现在会失败，修好后通过），每条对应 docs/v7/ai/R1-FINDINGS.md 的一条发现：
//   · R1-2  `propose_receipt_edit` 指到钱庄的行（欠条 / 结清的欠条）照样摆卡、照 47 屏那一档写 —— 绕过 `IOUEngine` 的规矩；
//   · R1-3  回执卡上的「撤销」只撤第一条回执（顺手学的规则、一次改几样的后几样留着）；
//   · R1-4  掌柜引擎那条路删 AA 小票：卡上印「还过的 · 留着」，按「好」那一刻名单重算，留着的那张被一起删；
//   · R1-6  撤销一条被后面的改动压过的回执（聊天里旧回执卡上的「撤销」）：后面那次改动被悄悄抹掉。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIR1WriteLandingTests {

    // MARK: - R1-2 钱庄的行

    /// 欠条还过一部分 → 模型拿 `propose_receipt_edit(delete)` 指这张欠条 → 用户按「好」。
    /// 手动柜台（37 屏 `IOUEngine.deleteIOU`）会把只挂在它上面的还款行一起带走；这里不许留下落单的还款行
    /// （要么工具当场拒绝 / 指去 `propose_iou`，要么删得和柜台一样）。
    @Test func deletingAnIOUThroughReceiptEditLeavesNoOrphanRepayment() async throws {
        let w = try AIR1World()
        try IOUEngine.addIOU(.owedToMe, who: "R1 阿青", amount: 100, context: w.context, now: w.clock.now)
        let iou = try #require(w.transactions().first { $0.merchant == "R1 阿青" && $0.entryKind == LedgerEntryKind.loanOut.rawValue })
        try IOUEngine.settle(iou.id, amount: 40, context: w.context, now: w.clock.now)
        let iouID = iou.id
        #expect(orphanRepayments(w).isEmpty)                         // 起点干净

        _ = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(iouID.uuidString), "delete": true], said: "把阿青那张删了")

        let orphans = orphanRepayments(w)
        #expect(orphans.isEmpty, "欠条删了、它的还款行还在库里，挂着一个不存在的欠条")
    }

    /// 结清了的欠条不能再改金额（`IOUEngine.editIOU` 抛 `alreadySettled`，`propose_iou` 回 invalid）；
    /// 换一个接口名（`propose_receipt_edit(set.amount)`）也不许改成。
    @Test func editingASettledIOUAmountThroughReceiptEditIsNotWritten() async throws {
        let w = try AIR1World()
        try IOUEngine.addIOU(.owedToMe, who: "R1 阿蓝", amount: 50, context: w.context, now: w.clock.now)
        let iou = try #require(w.transactions().first { $0.merchant == "R1 阿蓝" && $0.entryKind == LedgerEntryKind.loanOut.rawValue })
        try IOUEngine.settle(iou.id, amount: 50, context: w.context, now: w.clock.now)
        let iouID = iou.id
        #expect(w.transaction(iouID)?.settledAt != nil)              // 已经结清

        _ = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(iouID.uuidString), "set": ["amount": .number(80)]], said: "阿蓝那张改成 80")

        let after = try #require(w.transaction(iouID))
        #expect(abs(after.amount) == 50, "结清的欠条被改了金额（已还 50、欠条变成 80、还盖着结清）")
    }

    /// 还款行落单 = `loanRepay` 的 `splitSourceID` 指着一张已经不在库里的行。
    private func orphanRepayments(_ w: AIR1World) -> [Transaction] {
        let all = w.transactions()
        let ids = Set(all.map(\.id))
        return all.filter { row in
            row.entryKind == LedgerEntryKind.loanRepay.rawValue && (row.splitSourceID.map { !ids.contains($0) } ?? false)
        }
    }

    // MARK: - R1-3 回执卡上的「撤销」

    /// 草稿卡默认开着「以后 X 都记到这家店」：付款 = 一张小票 + 一条规则（两条回执）。回执卡上的「撤销」要把这次付款整个退回去
    /// （08 屏的「撤销」`ReceiptWriter.undoPayment` 就是连规则一起退的）。
    @Test func undoOnThePaidStubAlsoTakesBackTheLearnedRule() async throws {
        let w = try AIR1World()
        let rulesBefore = w.rules()
        let countBefore = w.transactions().count

        let (_, turn, approved) = await w.callAndApprove(ProposeReceiptTool(),
                                                         ["amount": .number(7.5), "merchant": "R1 Unseen Roasters", "shop": "Coffee"],
                                                         said: "R1 Unseen Roasters 7.5")
        #expect(approved?.status == .applied)
        let card = try #require(AIR1World.draftCard(turn))
        try #require(w.rules() != rulesBefore, "前提：这次付款顺手学了一条规则")
        let stub = try #require(card.outcome)
        let recordID = try #require(stub.recordID)

        w.tapStubUndo(recordID)                                      // 用户按回执卡上的「撤销」

        #expect(w.transactions().count == countBefore)               // 小票退回去了
        #expect(w.rules() == rulesBefore, "回执卡上的「撤销」只退了小票，顺手学的那条规则还在")
    }

    /// 一次改了两样 = 两条回执；回执卡只有一颗「撤销」。按下去之后这次改动的每一条回执都该是「已撤销」，
    /// 不然回执页里还剩一条能撤的，再点它会把刚退回去的金额又写回来（整行快照）。
    @Test func undoOnAMultiFieldEditStubUndoesEveryRecordOfThatEdit() async throws {
        let w = try AIR1World()
        let tx = try w.freshReceipt(merchant: "R1 Cafe Two", amount: 6.5)
        let (result, turn, approved) = await w.callAndApprove(ProposeReceiptEditTool(),
                                                              ["id": .string(tx.id.uuidString), "set": ["amount": .number(9), "note": "R1 两样"]],
                                                              said: "改成 9，备注写上 R1 两样")
        #expect(approved?.status == .applied)
        let json = try #require(result.air1Value)
        let all = (try? w.context.fetch(FetchDescriptor<ChangeRecord>())) ?? []
        let written = all.filter { $0.entityIDs.contains(tx.id) && ($0.changeKind == .editAmount || $0.changeKind == .editNote) }
        try #require(written.count == 2, "前提：这一次改动记了两条回执")
        #expect(json["record_ids"]?.arrayValue?.count == 2)
        let card = try #require(AIR1World.confirmCard(turn))
        let recordID = try #require(card.outcome?.recordID)

        w.tapStubUndo(recordID)

        let stillActive = written.filter { $0.undoneAt == nil }
        #expect(stillActive.isEmpty, "回执卡上的「撤销」之后，这次改动还剩一条没撤的回执")
    }

    // MARK: - R1-6 撤销一条被后面的改动压过的回执

    /// 掌柜改了金额（回执卡留在聊天里，带着「撤销」）→ 用户之后在小票页自己写了备注 → 回头按聊天里那张旧回执卡的「撤销」。
    /// 撤的是「改金额」，备注不该跟着没（要么只退金额，要么照实说撞车、不撤）。
    @Test func undoingAnOlderEditKeepsALaterManualEdit() async throws {
        let w = try AIR1World()
        let tx = try w.freshReceipt(merchant: "R1 Cafe Later", amount: 6.5)
        let (_, turn, approved) = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(tx.id.uuidString), "set": ["amount": .number(9)]],
                                                         said: "那笔改成 9")
        #expect(approved?.status == .applied)
        let card = try #require(AIR1World.confirmCard(turn))
        let recordID = try #require(card.outcome?.recordID)

        let row = try #require(w.transaction(tx.id))
        try ReceiptWriter.editNote(row, to: "午饭", context: w.context)       // 之后用户自己在 39 屏写了备注

        w.tapStubUndo(recordID)                                              // 再按聊天里那张旧回执卡的「撤销」

        let after = try #require(w.transaction(tx.id))
        #expect(after.note == "午饭", "撤销「改金额」把之后手写的备注一起抹掉了（那条「改备注」回执还显示有效）")
    }

    // MARK: - R1-4 掌柜引擎那条路删 AA 小票

    /// 「删掉刚才那笔」（规则认得，两种大脑都走这条路）→ 确认小票印「还过的 · 小周、Sam 已经还过，留着」→ 卡摆着的时候小周那笔还款被撤销了
    /// → 按「好」。卡上写着留着的那张不许被删（`propose_receipt_edit` 那条路此时回 `failed`、不硬删）。
    @Test func keeperDeleteDoesNotRemoveADebtTheCardSaidWouldStay() async throws {
        let w = try AIR1World()
        let aaMine = MockupFixture.IDs.aaMine
        let zhou = MockupFixture.IDs.iouZhou
        let repay = try IOUEngine.settle(zhou, amount: 10, context: w.context, now: MockupFixture.now)
        // 「刚才那笔」= 账本里最后写进去的那一笔：把那张 AA 的记账时刻挪到最后（只动 createdAt）。
        let all = w.transactions()
        let mine = try #require(all.first { $0.id == aaMine })
        mine.createdAt = (all.map(\.createdAt).max() ?? MockupFixture.now).addingTimeInterval(60)
        try w.context.save()

        let engine = KeeperEngine(model: RulesOnlyKeeperModel(), readiness: { true }, clock: { MockupFixture.now }, lang: { "zh-Hans" })
        engine.lastReceiptID = aaMine
        let outcome = await engine.handle("删掉刚才那笔", context: w.context)
        guard case .proposal(let proposal) = outcome else {
            Issue.record("前提没成立：不是确认小票")
            return
        }
        try #require(proposal.consequences.contains { $0.contains("小周") && $0.contains("留着") }, "前提：卡上印着小周那张留着")

        try HistoryEngine.undo(repay, context: w.context)            // 卡摆着的时候：那笔还款被撤销了

        _ = try? engine.apply(proposal, context: w.context)          // 用户按「好 · 删掉」

        #expect(w.transaction(zhou) != nil, "卡上写着「小周…留着」，按下去却把小周那张欠条一起删了")
    }
}
