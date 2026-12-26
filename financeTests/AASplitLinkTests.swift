import Foundation
import SwiftData
import Testing
@testable import finance

@MainActor
@Suite("AA 持久关联与删除范围", .serialized)
struct AASplitLinkTests {
    private func context() throws -> ModelContext {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        return ModelContext(container)
    }
    private func save(_ manager: TransactionManager, source: UUID? = nil,
                      kind: String? = LedgerEntryKind.loanOut.rawValue,
                      settled: Date? = nil, preset: UUID? = nil, merchant: String = "昕恩") throws -> Transaction {
        try manager.save(amount: 40, currency: "GBP", merchant: merchant,
                         date: Date(timeIntervalSince1970: 1_700_000_000),
                         allowDuplicate: true, entryKind: kind, settledAt: settled,
                         presetID: preset, splitSourceID: source).transaction
    }
    @Test("删除只取确认 id、同一支出、借出且未结清的交集")
    func deletionRechecksEveryBoundary() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx)
        let source = UUID(); let foreignSource = UUID()
        let expense = try save(manager, kind: nil, preset: source)
        let debt = try save(manager, source: source)
        let settled = try save(manager, source: source, settled: Date())
        let foreign = try save(manager, source: foreignSource)
        let ordinary = try save(manager)
        let wrongKind = try save(manager, source: source, kind: LedgerEntryKind.loanRepay.rawValue)
        let notApproved = try save(manager, source: source)
        try manager.delete(expense, withSplitDebts: [debt.id, settled.id, foreign.id, ordinary.id, wrongKind.id])
        let ids = Set(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.id))
        #expect(ids == Set([settled.id, foreign.id, ordinary.id, wrongKind.id, notApproved.id]))
    }
    @Test("确认后结清的欠账也保留；新增行不扩大删除范围")
    func settlesAfterConfirmation() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx)
        let source = UUID(); let expense = try save(manager, kind: nil, preset: source)
        let debt = try save(manager, source: source); let approved = [debt.id]
        debt.settledAt = Date(); try ctx.save()
        let later = try save(manager, source: source)
        try manager.delete(expense, withSplitDebts: approved)
        #expect(Set(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.id)) == Set([debt.id, later.id]))
    }
    @Test("改日期币种只跟随批准的欠账，并保留 createdAt")
    func followNeverChangesCreationTimeOrUnrelatedRows() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx)
        let source = UUID(); let debt = try save(manager, source: source)
        let other = try save(manager); let created = debt.createdAt
        let day = Date(timeIntervalSince1970: 1_750_000_000)
        #expect(try manager.followSplitSource([debt.id, other.id], of: source, date: day, currency: " EUR ") == 1)
        #expect(debt.date == day && debt.currencyCode == "EUR" && debt.createdAt == created)
        #expect(other.currencyCode == "GBP" && other.date != day)
        #expect(try manager.followSplitSource([debt.id], of: source, date: day, currency: "EUR") == 0)
        #expect(try manager.followSplitSource([debt.id], of: source, currency: " ") == 0)
    }
    @Test("已占用的预留 id 不制造重复主键")
    func occupiedPresetIDGetsFreshID() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let id = UUID()
        let first = try save(manager, kind: nil, preset: id)
        let second = try save(manager, kind: nil, preset: id)
        #expect(first.id == id && second.id != id)
    }
    @Test("JSON 导出导入后仍能沿关联删除；同人同额历史行不受影响")
    func backupPreservesLinks() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
        _ = try save(manager, kind: nil, preset: source)
        let debt = try save(manager, source: source); let old = try save(manager)
        let snapshot = try LedgerExport.snapshot(context: ctx)
        #expect(snapshot.formatVersion == 10)
        let decoded = try LedgerImport.decode(LedgerExport.makeEncoder().encode(snapshot))
        let restored = try context(); let restoredManager = TransactionManager(context: restored)
        _ = try restoredManager.importSnapshot(decoded)
        let rows = try restoredManager.splitDebts(of: source)
        #expect(rows.map(\.id) == [debt.id])
        let expense = try #require(restoredManager.transaction(id: source))
        try restoredManager.delete(expense, withSplitDebts: rows.map(\.id))
        #expect(try restored.fetch(FetchDescriptor<Transaction>()).map(\.id) == [old.id])
    }

    @Test("撤销整组按原 id、链接、createdAt 恢复；任一 id 冲突则零写入")
    func groupUndoRestoresIdentityAndRefusesOccupiedID() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
        let expense = try save(manager, kind: nil, preset: source)
        let debt = try save(manager, source: source)
        let snapshots = [expense, debt].map(EntryRowSnapshot.init)
        try manager.delete(expense, withSplitDebts: [debt.id])
        try manager.restoreDeletedRows(snapshots)
        #expect(try manager.splitDebts(of: source).map(\.id) == [debt.id])
        #expect(manager.transaction(id: source)?.createdAt == snapshots[0].createdAt)
        try manager.delete(try #require(manager.transaction(id: source)), withSplitDebts: [debt.id])
        _ = try save(manager, kind: nil, preset: source)
        #expect(throws: EntryEditRefusal.self) { try manager.restoreDeletedRows(snapshots) }
        #expect(try ctx.fetch(FetchDescriptor<Transaction>()).count == 1)
    }

    @Test("放弃表单后回程的撤掉标记只增不减；下一次交接不继承")
    func handoffWithdrawalIsMonotonicAndScoped() {
        let reports = DraftHandoffReports(); reports.expect("one")
        reports.recordDebtsLogged(token: "one")
        reports.recordDebtsWithdrawn(token: "other")
        #expect(reports.report(for: "one")?.verdict.settlesSplitDebts == true)
        reports.recordDebtsWithdrawn(token: "one")
        reports.recordDebtsLogged(token: "one")
        #expect(reports.report(for: "one")?.verdict.settlesSplitDebts == false)
        reports.expect("two")
        #expect(reports.report(for: "two")?.debtsWithdrawn == false)
    }

    @Test("批量删除合并关联欠账且不重复计数；基础筛选命中已结清欠账也保留")
    func bulkDeleteDeduplicatesAndPreservesSettledCompanions() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
        let expense = try save(manager, kind: nil, preset: source)
        let debt = try save(manager, source: source)
        let settled = try save(manager, source: source, settled: Date())
        let request = LedgerEditRequest(action: .delete, period: .allTime, merchant: "昕恩")
        let plan = try #require(manager.bulkEditPlan(request))
        #expect(Set(plan.approvedEntryIDs ?? []) == Set([expense.id, debt.id]))
        #expect(plan.matchedCount == 2 && plan.splitDebtCount == 1)
        let landed = try manager.applyBulkEdit(request, confirmedPlan: plan)
        #expect(landed.payload.matchedCount == 2)
        #expect(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.id) == [settled.id])
    }

    @Test("批量确认后新增欠账不会扩大删除集合，确认后结清行也保留")
    func bulkDeleteIsBoundedByConfirmation() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
        _ = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
        let debt = try save(manager, source: source)
        let request = LedgerEditRequest(action: .delete, period: .allTime, merchant: "羽毛球馆")
        let plan = try #require(manager.bulkEditPlan(request))
        #expect(plan.matchedCount == 2)
        debt.settledAt = Date(); try ctx.save()
        let later = try save(manager, source: source)
        let result = try manager.applyBulkEdit(request, confirmedPlan: plan)
        #expect(result.payload.matchedCount == 1 && result.plan.matchedCount == 1)
        #expect(Set(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.id)) == Set([debt.id, later.id]))
    }

    @Test("助手单笔删除预览包含欠账，原 id 撤销后链接仍有效")
    func assistantSingleDeleteAndUndoPreserveGroupIdentity() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
        let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
        let debt = try save(manager, source: source)
        let settled = try save(manager, source: source, settled: Date())
        let request = EntryEditRequest(action: .deleteOne, ref: .byFilter(EntryScope(merchant: "羽毛球馆")))
        guard case .ready(let plan) = manager.singleEntryPlan(request) else {
            Issue.record("单笔删除没有预览"); return
        }
        #expect(plan.splitDebtIDs == [debt.id] && plan.splitDebtPreviews.first?.merchant == debt.merchant)
        let landed = try manager.applySingleEntry(plan, lang: "zh")
        #expect(landed.payload.splitDebts?.map(\.id) == [debt.id])
        #expect(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.id) == [settled.id])
        try manager.undoSingleEntry(landed.payload, bulk: nil)
        #expect(manager.transaction(id: source)?.createdAt == expense.createdAt)
        #expect(Set(try manager.splitDebts(of: source).map(\.id)) == Set([debt.id, settled.id]))
        try manager.delete(try #require(manager.transaction(id: source)), withSplitDebts: [debt.id])
        #expect(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.id) == [settled.id])
    }

    @Test("重算替换只删射程内的行并交回它们的快照；放弃时按原身份整组写回（B077 F1）")
    func replacementSnapshotsRestoreTheOriginalGroup() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
        _ = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
        let debt = try save(manager, source: source)
        let settled = try save(manager, source: source, settled: Date(), merchant: "博文")
        let foreign = try save(manager, source: UUID(), merchant: "明洲")
        let debtID = debt.id, created = debt.createdAt
        // 批准名单里混进已结清行与别的支出的行：只删真在射程里的那一行，快照也只交它。
        let removed = try manager.removeSplitDebts([debtID, settled.id, foreign.id], of: source)
        #expect(removed.map(\.id) == [debtID])
        #expect(removed.first?.splitSourceID == source && removed.first?.createdAt == created)
        #expect(try manager.splitDebts(of: source).map(\.id) == [settled.id])
        // 一行都删不了 ⇒ 空快照、零写入。
        #expect(try manager.removeSplitDebts([debtID], of: source).isEmpty)
        // 放弃修改：按原 id、原链接、原 createdAt 写回；结清行与别的支出的行不受影响。
        try manager.restoreDeletedRows(removed)
        #expect(Set(try manager.splitDebts(of: source).map(\.id)) == Set([debtID, settled.id]))
        #expect(manager.transaction(id: debtID)?.createdAt == created)
        #expect(manager.transaction(id: foreign.id) != nil)
        // `deleteSplitDebts` 仍按同一射程删、只报笔数。
        #expect(try manager.deleteSplitDebts([debtID, settled.id], of: source) == 1)
        #expect(try manager.splitDebts(of: source).map(\.id) == [settled.id])
    }

    @Test("删除点名：拉丁名字与金额之间不折行、CJK 名字留普通空格；超过 4 笔印「等 N 笔」")
    func debtCopyKeepsNameAndAmountTogether() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
        let rows = try ["Ana", "Ben", "Cai", "Dan", "Eva"].map { try save(manager, source: source, merchant: $0) }
        let en = AASplitDebtCopy.deleting(rows, lang: "en")
        #expect(en.contains("Ana\u{00A0}") && en.contains("Dan\u{00A0}") && !en.contains("Eva"))
        #expect(en.hasSuffix(", 5 IOUs in total."))
        #expect(!AASplitDebtCopy.deleting(Array(rows.prefix(1)), lang: "zh-Hans").contains("Ana "))
        #expect(AASplitDebtCopy.deleting([], lang: "en").isEmpty)
        // 汉字 / 假名 / 谚文收尾的名字：普通空格（不换行空格会把断点挤进名字中间，实拍「其他 ⏎ 人 £10,00」）。
        for name in ["其他人", "博文", "さくら", "민준"] {
            #expect(AASplitDebtCopy.pairSeparator(after: name) == " ")
        }
        for name in ["Ana", "Les autres", "Os outros", "Иван", ""] {
            #expect(AASplitDebtCopy.pairSeparator(after: name) == "\u{00A0}")
        }
        let cjk = AASplitDebtCopy.deleting([try save(manager, source: source, merchant: "其他人")], lang: "zh-Hans")
        #expect(cjk.contains("其他人 ") && !cjk.contains("其他人\u{00A0}"))
    }

    @Test("助手单笔确认之后只删除仍未结清的确认行")
    func assistantSingleDeleteRechecksApprovedRows() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
        _ = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
        let debt = try save(manager, source: source)
        let request = EntryEditRequest(action: .deleteOne, ref: .byFilter(EntryScope(merchant: "羽毛球馆")))
        guard case .ready(let plan) = manager.singleEntryPlan(request) else {
            Issue.record("单笔删除没有预览"); return
        }
        debt.settledAt = Date(); try ctx.save()
        let later = try save(manager, source: source)
        let landed = try manager.applySingleEntry(plan, lang: "zh")
        #expect(landed.payload.splitDebts?.isEmpty == true)
        #expect(Set(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.id)) == Set([debt.id, later.id]))
    }

    // MARK: - B077 第二批（aa-closing-r2，2026-10-15）

    /// N-AA2 的门 B 归档半场（`IOUSettleLedger` 原样调批量 `.settle`）：结清那一刻支出还在 ⇒ 凭据记下它。
    /// 删掉支出（结清行按裁定 314 保留）之后撤销 ⇒ 整条拒绝、一格不动（同一个人名下没链接的那一行也不写回）。
    /// 改前（025c7141）同一序列写出 `settledAt = nil` 的那一行、链着一笔已不存在的支出（`aa-closing/review.md` O2）。
    @Test("N-AA2：结清 → 删支出 → 撤销结清 ⇒ 抛 splitSourceDeleted、一格不动")
    func undoSettleAfterExpenseDeletionIsRefused() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
        let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
        let debt = try save(manager, source: source)
        let plain = try save(manager)
        let landed = try manager.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime, merchant: "昕恩"))
        let stamp = try #require(debt.settledAt)
        #expect(plain.settledAt == stamp)
        #expect(landed.payload.restore.compactMap(\.liveSplitSourceID) == [source])
        try manager.delete(expense, withSplitDebts: [debt.id])
        #expect(manager.transaction(id: source) == nil && manager.transaction(id: debt.id) != nil)
        #expect(try manager.bulkRestoreRevivesDeletedSplitSource(landed.payload))
        #expect(throws: BulkLedgerRefusal.splitSourceDeleted) { try manager.applyBulkRestore(landed.payload) }
        #expect(debt.settledAt == stamp && plain.settledAt == stamp)
        #expect(!ctx.hasChanges)
        #expect(try manager.splitDebts(of: source).filter { $0.settledAt == nil }.isEmpty)
    }

    /// 借出借入页两扇门的撤销（`undoIOUSettle`）走同一道判据：门 A 那一行还款也原样留着（拒绝 = 零写入）。
    @Test("N-AA2：门 A / 门 B 的撤销在支出删掉之后同样整条拒绝")
    func iouDoorUndoAfterExpenseDeletionIsRefused() throws {
        for door in IOUSettleDoor.allCases {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debt = try save(manager, source: source)
            let bucket = try #require(IOULedger.buckets(try ctx.fetch(FetchDescriptor<Transaction>()))
                .first { $0.display == "昕恩" })
            let receipt = try manager.settleIOU(door: door,
                                                request: IOUView.settleRequest(for: bucket),
                                                balance: bucket.balance,
                                                currency: bucket.currency,
                                                merchant: bucket.display,
                                                category: IOUSettleLedger.repaymentCategory(bucket.items))
            try manager.delete(expense, withSplitDebts: [debt.id])
            let before = Set(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.id))
            #expect(throws: BulkLedgerRefusal.splitSourceDeleted) { try manager.undoIOUSettle(receipt) }
            #expect(Set(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.id)) == before)
            #expect(debt.settledAt != nil)
            #expect(!ctx.hasChanges)
        }
    }

    /// N-AA2 的射程边界：只拒「结清那一刻支出还在、此刻已经不在」。支出还在 / 链接从一开始就悬空
    /// （守卫上按「就用刚才那笔，留着欠账」认下的那几行，裁定 313）⇒ 撤销照旧写回。
    @Test("N-AA2 的边界：支出还在、或链接从一开始就悬空 ⇒ 撤销照旧写回")
    func undoSettleStillRestoresWhenNoExpenseWasDeletedAfterwards() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx)
        let kept = UUID(); let never = UUID()
        _ = try save(manager, kind: nil, preset: kept, merchant: "羽毛球馆")
        let live = try save(manager, source: kept, merchant: "昕恩")
        let dangling = try save(manager, source: never, merchant: "博文")
        for (row, name) in [(live, "昕恩"), (dangling, "博文")] {
            let landed = try manager.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime, merchant: name))
            #expect(row.settledAt != nil)
            #expect(try !manager.bulkRestoreRevivesDeletedSplitSource(landed.payload))
            #expect(try manager.applyBulkRestore(landed.payload).matchedCount == 1)
            #expect(row.settledAt == nil)
        }
    }

    /// 那一格经流水那一趟 JSON（ISO8601）不丢；旧流水没有那一格 ⇒ 照旧写回（推荐默认里如实记的代价）。
    @Test("N-AA2：凭据里那一格经 JSON 一趟不丢；没有那一格的旧流水照旧写回")
    func liveSplitSourceSurvivesJSONAndLegacyRecordsStillRestore() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
        let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
        let debt = try save(manager, source: source)
        let landed = try manager.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime, merchant: "昕恩"))
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let back = try decoder.decode(BulkActionPayload.self, from: encoder.encode(landed.payload))
        #expect(back.restore.map(\.liveSplitSourceID) == [source])
        // ⭐ B077 N-AA12-c 那一格（行身份）同样经 JSON 一趟不丢。
        #expect(back.restore.map(\.rowID) == [debt.id])
        // 旧流水 = 两格都没有（第二批之前写下的 `.settle` 凭据）。
        let legacy = BulkActionPayload(action: back.action, matchedCount: back.matchedCount, target: back.target,
                                       restore: back.restore.map { (old: BulkRestoreEntry) -> BulkRestoreEntry in
                                           var entry = old; entry.liveSplitSourceID = nil; entry.rowID = nil
                                           return entry },
                                       truncated: back.truncated)
        try manager.delete(expense, withSplitDebts: [debt.id])
        #expect(try manager.bulkRestoreRevivesDeletedSplitSource(back))
        #expect(try !manager.bulkRestoreRevivesDeletedSplitSource(legacy))
        #expect(try manager.applyBulkRestore(legacy).matchedCount == 1)
        #expect(debt.settledAt == nil)
    }

    /// N-AA6：表单放弃那一下（`AddTransactionFormView.cancel`）删本表单新写的欠账 + 写回被重算替换掉的原欠账，
    /// **一次落库**。写回不成立 ⇒ 抛、而且新写的那行也一行没删（改前两次 save：先删新的、写回再失败 ⇒ 两套都没了）。
    @Test("N-AA6：放弃一次落库 —— 新欠账删掉、原欠账按原身份写回；写回不成立 ⇒ 一格不动")
    func discardDeletesNewDebtsAndRestoresOriginalsInOneSave() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
        _ = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
        let original = try save(manager, source: source, merchant: "博文")
        let originalID = original.id, created = original.createdAt
        let replaced = try manager.removeSplitDebts([originalID], of: source)
        let fresh = try save(manager, source: source, merchant: "昕恩")
        let freshID = fresh.id
        let squatter = try save(manager, kind: nil, preset: originalID, merchant: "占位")
        #expect(throws: EntryEditRefusal.self) {
            try manager.discardSplitDebts([freshID], of: source, restoring: replaced)
        }
        #expect(manager.transaction(id: freshID) != nil)
        #expect(!ctx.hasChanges)
        try manager.delete(squatter)
        #expect(try manager.discardSplitDebts([freshID], of: source, restoring: replaced) == 1)
        #expect(try manager.splitDebts(of: source).map(\.id) == [originalID])
        #expect(manager.transaction(id: originalID)?.createdAt == created)
        #expect(manager.transaction(id: freshID) == nil)
        #expect(try manager.discardSplitDebts([], of: source, restoring: []) == 0)
        #expect(!ctx.hasChanges)
    }

    // MARK: - B077 余项（aa-closing-r3 2026-10-15 起草、round2 · aa-remnants 2026-10-21 落地）
    //
    // ⚠️ 这几条用本批新符号（`rowID` / `liveSplitSourceID` / 三档拒绝），只在改后那棵树上编；「改前红」那一半在
    //   `AAUndoOrphanReaderTests`（只用基线 API，同一份文件改前红、改后绿，日志在
    //   `docs/validation/release-followup-2026-10-11/round2-2026-10-18/aa-remnants/readers/`）。
    //   下面几处 `before-b0-probes.log` 指的是 aa-closing-r3 那一份探针日志（`docs/validation/release-followup-2026-10-11/
    //   aa-closing-r3/probes/`），本单元在基线 de24bd9e 上复跑过、数逐个相同。

    /// N-AA12-c 审查最小反例（同一次结清）：AA 欠账 D 与一行**同人同额同币同秒**的手记欠账 P 一起结清；P 后来被删、
    /// 支出也删了 ⇒ 撤销那次结清。改前凭据按四格配对：P 那条（没有 `liveSplitSourceID`）认走 D ⇒ 判据放行、
    /// D 写回未结清、链着已删支出（`aa-closing-r3/probes/before-b0-probes.log` ①）。改后凭据带身份 ⇒ D 只被 D 那条认 ⇒ 整条拒绝。
    @Test("N-AA12-c：同一次结清里同人同额同币同秒的手记欠账认不走 AA 欠账 ⇒ 照样拒")
    func undoSettlePairsByIdentityWithinOneBatch() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
        let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
        let debt = try save(manager, source: source)
        let plain = try save(manager)
        let landed = try manager.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime, merchant: "昕恩"))
        #expect(Set(landed.payload.restore.compactMap(\.rowID)) == Set([debt.id, plain.id]))
        let stamp = try #require(debt.settledAt)
        try manager.delete(plain)
        try manager.delete(expense, withSplitDebts: [])
        #expect(try manager.bulkRestoreRevivesDeletedSplitSource(landed.payload))
        #expect(throws: BulkLedgerRefusal.splitSourceDeleted) { try manager.applyBulkRestore(landed.payload) }
        #expect(debt.settledAt == stamp)
        #expect(!ctx.hasChanges)
        #expect(try manager.splitDebts(of: source).filter { $0.settledAt == nil }.isEmpty)
    }

    /// N-AA12-c 跨两次结清：D 由第一次结清收进去；P 之后手记、由第二次结清收进去。撤销**第二次**结清只认 P ——
    /// P 还在 ⇒ 只写回 P、D 一格不动；P 已删 ⇒ 一笔都认不到（零写入），⛔ 不许转去认 D
    /// （改前那一下把 D 写回未结清、链着已删支出：`before-b0-probes.log` ②）。
    @Test("N-AA12-c：撤销第二次结清只认它自己那一行，认不到也不转去认第一次结清的 AA 欠账")
    func undoSettlePairsByIdentityAcrossBatches() throws {
        for plainDeleted in [false, true] {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debt = try save(manager, source: source)
            _ = try manager.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime, merchant: "昕恩"))
            let stamp = try #require(debt.settledAt)
            let plain = try save(manager)
            let second = try manager.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime, merchant: "昕恩"))
            #expect(second.payload.restore.map(\.rowID) == [plain.id])
            if plainDeleted { try manager.delete(plain) }
            try manager.delete(expense, withSplitDebts: [])
            #expect(try !manager.bulkRestoreRevivesDeletedSplitSource(second.payload))
            #expect(try manager.applyBulkRestore(second.payload).matchedCount == (plainDeleted ? 0 : 1))
            #expect(debt.settledAt == stamp)
            if !plainDeleted { #expect(plain.settledAt == nil) }
            #expect(try manager.splitDebts(of: source).filter { $0.settledAt == nil }.isEmpty)
        }
    }

    /// N-AA8（N-AA2 那条裁定的兄弟门）：助手单笔删掉一行未结清的 AA 欠账 → 删掉那笔支出 → 撤销那次单笔删除
    /// ⇒ 整条拒绝、零写入。改前按原身份写回一行未结清欠账、链着已删支出（`before-b0-probes.log` ④）。
    @Test("N-AA8：单笔删 AA 欠账 → 删支出 → 撤销单笔删除 ⇒ 抛 splitDebtSourceDeleted、零写入")
    func undoSingleDeleteOfDebtAfterExpenseDeletionIsRefused() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
        let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
        let debt = try save(manager, source: source, merchant: "博文")
        let debtID = debt.id
        let request = EntryEditRequest(action: .deleteOne, ref: .byFilter(EntryScope(merchant: "博文")))
        guard case .ready(let plan) = manager.singleEntryPlan(request) else {
            Issue.record("单笔删除没有预览"); return
        }
        let landed = try manager.applySingleEntry(plan, lang: "zh")
        #expect(landed.payload.liveSplitSourceID == source)
        #expect(try !manager.singleRestoreRevivesDeletedSplitSource(landed.payload))
        try manager.delete(expense, withSplitDebts: [])
        #expect(try manager.singleRestoreRevivesDeletedSplitSource(landed.payload))
        let before = Set(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.id))
        #expect(throws: BulkLedgerRefusal.splitDebtSourceDeleted) { try manager.undoSingleEntry(landed.payload, bulk: nil) }
        #expect(manager.transaction(id: debtID) == nil)
        #expect(Set(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.id)) == before)
        #expect(!ctx.hasChanges)
        for lang in ["zh-Hans", "en", "fr", "de", "es", "pt"] {
            let text = BulkLedgerRefusal.text(.splitDebtSourceDeleted, lang: lang)
            #expect(!text.isEmpty && text != BulkLedgerRefusal.text(.splitSourceDeleted, lang: lang))
        }
    }

    /// N-AA8 的射程边界（同 N-AA2 那几条）：支出还在 / 删的是已结清的欠账 / 删那一刻链接就悬空 / 旧流水（没有那一格）
    /// ⇒ 撤销照旧写回；那一格经流水那一趟 JSON（ISO8601）不丢。
    @Test("N-AA8 的边界：支出还在、删的是已结清行、链接从一开始就悬空、旧流水 ⇒ 撤销照旧写回")
    func undoSingleDeleteStillRestoresOutsideTheRefusal() throws {
        func deleteOne(_ manager: TransactionManager, _ name: String) throws -> SingleEntryPayload? {
            let request = EntryEditRequest(action: .deleteOne, ref: .byFilter(EntryScope(merchant: name)))
            guard case .ready(let plan) = manager.singleEntryPlan(request) else {
                Issue.record("单笔删除没有预览：\(name)"); return nil
            }
            return try manager.applySingleEntry(plan, lang: "zh").payload
        }
        // ① 支出还在：照旧写回。
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            _ = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debtID = try save(manager, source: source, merchant: "博文").id
            let payload = try #require(try deleteOne(manager, "博文"))
            try manager.undoSingleEntry(payload, bulk: nil)
            #expect(manager.transaction(id: debtID)?.settledAt == nil)
        }
        // ② 删的是一行**已结清**的欠账（那一格不记）：支出删了照样写回 —— 回来的是已结清那一行（裁定 314 那一态）。
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debtID = try save(manager, source: source, settled: Date(), merchant: "博文").id
            let payload = try #require(try deleteOne(manager, "博文"))
            #expect(payload.liveSplitSourceID == nil)
            try manager.delete(expense, withSplitDebts: [])
            try manager.undoSingleEntry(payload, bulk: nil)
            #expect(manager.transaction(id: debtID)?.settledAt != nil)
        }
        // ③ 删那一刻链接就悬空（支出从来不在：守卫上「就用刚才那笔，留着欠账」认下的那一档）：照旧写回原状。
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx)
            let debtID = try save(manager, source: UUID(), merchant: "博文").id
            let payload = try #require(try deleteOne(manager, "博文"))
            #expect(payload.liveSplitSourceID == nil)
            try manager.undoSingleEntry(payload, bulk: nil)
            #expect(manager.transaction(id: debtID) != nil)
        }
        // ④ 那一格经 JSON 一趟不丢；旧流水（没有那一格）照旧写回 —— 如实记的代价。
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debtID = try save(manager, source: source, merchant: "博文").id
            let payload = try #require(try deleteOne(manager, "博文"))
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
            let back = try decoder.decode(SingleEntryPayload.self, from: encoder.encode(payload))
            #expect(back.liveSplitSourceID == source)
            var legacy = back; legacy.liveSplitSourceID = nil
            try manager.delete(expense, withSplitDebts: [])
            #expect(try manager.singleRestoreRevivesDeletedSplitSource(back))
            #expect(try !manager.singleRestoreRevivesDeletedSplitSource(legacy))
            try manager.undoSingleEntry(legacy, bulk: nil)
            #expect(manager.transaction(id: debtID)?.settledAt == nil)
        }
        // ⑤ 删的那一行已经不是借出档（被批量改档改成了普通消费，链接还挂着）：写回去也不是一行欠账 ⇒ 那一格不记、⛔ 不拒。
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let rowID = try save(manager, source: source, kind: nil, merchant: "博文").id
            let payload = try #require(try deleteOne(manager, "博文"))
            #expect(payload.liveSplitSourceID == nil)
            try manager.delete(expense, withSplitDebts: [])
            try manager.undoSingleEntry(payload, bulk: nil)
            #expect(manager.transaction(id: rowID) != nil)
        }
    }

    // MARK: - NF-1：批量改档那一扇兄弟门（round2 · aa-remnants，2026-10-21 新登记并修）

    /// 「把博文那笔改成普通消费」（`.setKind` → `.plain`）把一行 AA 欠账改出了借出档 ⇒ 删支出时它不在 `splitDebts(of:)` 里、
    /// 躲过了连带删除 ⇒ 撤销那次改档会把它改回**未结清的借出档**、链着已删支出（改前：`AAUndoOrphanReaderTests` 的
    /// NF-1 那条在基线 de24bd9e 上红）。改后：整条拒绝、一格不动，话是第三句（这几行还在、只是不再是欠账）。
    /// ⚠️ 代价（同 N-AA2 那一档，如实钉住）：同一次改档里那行**没链接**的手记欠账也一起撤不回。
    @Test("NF-1：批量改档 → 删支出 → 撤销改档 ⇒ 抛 splitKindSourceDeleted、一格不动；话与另两档不同")
    func undoSetKindAfterExpenseDeletionIsRefused() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
        let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
        let debt = try save(manager, source: source, merchant: "博文")
        let manual = try save(manager, merchant: "博文")
        let landed = try manager.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                                 merchant: "博文", targetKind: .plain))
        #expect(Set(landed.payload.restore.compactMap(\.rowID)) == Set([debt.id, manual.id]))
        #expect(landed.payload.restore.compactMap(\.liveSplitSourceID) == [source])
        #expect(debt.entryKind == nil && manual.entryKind == nil)
        // 删支出：此刻链着它的借出档欠账一行都没有（改了档的那一行不算）—— 那一行躲过了连带删除。
        #expect(try manager.splitDebts(of: source).isEmpty)
        try manager.delete(expense, withSplitDebts: [])
        #expect(manager.transaction(id: debt.id) != nil)
        #expect(try manager.bulkRestoreRevivesDeletedSplitSource(landed.payload))
        #expect(throws: BulkLedgerRefusal.splitKindSourceDeleted) { try manager.applyBulkRestore(landed.payload) }
        #expect(debt.entryKind == nil && manual.entryKind == nil)
        #expect(!ctx.hasChanges)
        #expect(BulkLedgerRefusal.splitSourceDeleted(for: .setKind) == .splitKindSourceDeleted)
        #expect(BulkLedgerRefusal.splitSourceDeleted(for: .settle) == .splitSourceDeleted)
        for lang in ["zh-Hans", "en", "fr", "de", "es", "pt"] {
            let kindText = BulkLedgerRefusal.text(.splitKindSourceDeleted, lang: lang)
            #expect(!kindText.isEmpty)
            #expect(kindText != BulkLedgerRefusal.text(.splitSourceDeleted, lang: lang))
            #expect(kindText != BulkLedgerRefusal.text(.splitDebtSourceDeleted, lang: lang))
        }
    }

    /// NF-1 的射程边界：支出还在 ⇒ 照旧改回借出档；改档那一刻链接就悬空 ⇒ 那一格不记、照旧改回（同 N-AA2 的边界）；
    /// 改档前就已结清的欠账 ⇒ 改回去还是已结清，⛔ 不拒；那一格与行身份经 JSON 一趟不丢。
    @Test("NF-1 的边界：支出还在、链接从一开始就悬空、已结清 ⇒ 撤销改档照旧写回；JSON 一趟不丢")
    func undoSetKindStillRestoresOutsideTheRefusal() throws {
        func toPlain(_ manager: TransactionManager, _ name: String) throws -> BulkActionPayload {
            try manager.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                        merchant: name, targetKind: .plain)).payload
        }
        // ① 支出还在。
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            _ = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debt = try save(manager, source: source, merchant: "博文")
            let payload = try toPlain(manager, "博文")
            #expect(try !manager.bulkRestoreRevivesDeletedSplitSource(payload))
            #expect(try manager.applyBulkRestore(payload).matchedCount == 1)
            #expect(debt.entryKind == LedgerEntryKind.loanOut.rawValue)
        }
        // ② 改档那一刻链接就悬空。
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx)
            let debt = try save(manager, source: UUID(), merchant: "博文")
            let payload = try toPlain(manager, "博文")
            #expect(payload.restore.compactMap(\.liveSplitSourceID).isEmpty)
            #expect(try manager.applyBulkRestore(payload).matchedCount == 1)
            #expect(debt.entryKind == LedgerEntryKind.loanOut.rawValue)
        }
        // ③ 改档前就已结清：支出删了照旧改回 —— 回来的是一行已结清的欠账（裁定 314 那一态）。
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debt = try save(manager, source: source, settled: Date(), merchant: "博文")
            let payload = try toPlain(manager, "博文")
            try manager.delete(expense, withSplitDebts: [])
            #expect(try !manager.bulkRestoreRevivesDeletedSplitSource(payload))
            #expect(try manager.applyBulkRestore(payload).matchedCount == 1)
            #expect(debt.entryKind == LedgerEntryKind.loanOut.rawValue && debt.settledAt != nil)
        }
        // ④ JSON 一趟。
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            _ = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debt = try save(manager, source: source, merchant: "博文")
            let payload = try toPlain(manager, "博文")
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
            let back = try decoder.decode(BulkActionPayload.self, from: encoder.encode(payload))
            #expect(back.restore.map(\.liveSplitSourceID) == [source])
            #expect(back.restore.map(\.rowID) == [debt.id])
        }
    }

    // MARK: - 对抗审查修补（round2 · aa-remnants，2026-10-21）：NF-5 组合门 / NF-6 报销那一扇门
    //
    // ⚠️ 用本批新符号（`splitClaimSourceDeleted` / `claimUndoRevivesDeletedSplitSource` / `splitSourceDeleted(forSingle:)`），
    //   只在改后那棵树上编；「改前红」那一半在 `AAUndoOrphanReaderTests` ⑥–⑨（只用基线 API，基线与 3236c0c2 上都红）。

    /// NF-5：改档（支出还在）→ 删支出（改了档的那一行躲过连带删除）→ 结清（支出已不在 ⇒ 凭据不记活支出）。
    /// ① 先撤改档（此刻已结清 ⇒ 照常、回到已结清的借出）→ 再撤结清 ⇒ 结清那一刻它不是欠账、撤销会写出一行未结清借出链着已删支出
    ///    ⇒ 抛 `splitSourceDeleted`、一格不动；
    /// ② 先撤结清（写回去是一行未结清的垫付 / 普通消费，⛔ 不是欠账 ⇒ 照常）→ 再撤改档 ⇒ NF-1 那一档（`splitKindSourceDeleted`）。
    @Test("NF-5 组合门：改档 → 删支出 → 结清 → 两种顺序撤销 ⇒ 各自落在对的那一档拒、一格不动")
    func compositeKindSettleUndoRefusesAtTheRightStep() throws {
        for target in [LedgerQueryKind.reimbursable, .plain] {
            do {
                let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
                let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
                let debt = try save(manager, source: source, merchant: "博文")
                let kindChange = try manager.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                                             merchant: "博文", targetKind: target)).payload
                try manager.delete(expense, withSplitDebts: [])
                let settle = try manager.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime,
                                                                         merchant: "博文")).payload
                #expect(settle.restore.map(\.liveSplitSourceID) == [nil])
                #expect(settle.restore.map(\.rowID) == [debt.id])
                let stamp = try #require(debt.settledAt)
                #expect(try manager.applyBulkRestore(kindChange).matchedCount == 1)
                #expect(debt.entryKind == LedgerEntryKind.loanOut.rawValue && debt.settledAt == stamp)
                #expect(try manager.bulkRestoreRevivesDeletedSplitSource(settle))
                #expect(throws: BulkLedgerRefusal.splitSourceDeleted) { try manager.applyBulkRestore(settle) }
                #expect(debt.entryKind == LedgerEntryKind.loanOut.rawValue && debt.settledAt == stamp)
                #expect(!ctx.hasChanges)
            }
            do {
                let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
                let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
                let debt = try save(manager, source: source, merchant: "博文")
                let kindChange = try manager.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                                             merchant: "博文", targetKind: target)).payload
                try manager.delete(expense, withSplitDebts: [])
                let settle = try manager.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime,
                                                                         merchant: "博文")).payload
                #expect(try !manager.bulkRestoreRevivesDeletedSplitSource(settle))
                #expect(try manager.applyBulkRestore(settle).matchedCount == 1)
                #expect(debt.settledAt == nil && debt.entryKind == target.storedWriteValue)
                #expect(try manager.bulkRestoreRevivesDeletedSplitSource(kindChange))
                #expect(throws: BulkLedgerRefusal.splitKindSourceDeleted) { try manager.applyBulkRestore(kindChange) }
                #expect(debt.settledAt == nil && debt.entryKind == target.storedWriteValue)
                #expect(!ctx.hasChanges)
            }
        }
    }

    /// NF-5 的射程边界与如实钉住的代价：
    /// ① 改档那一刻是一行**已结清**的借出、支出那一刻已不在（凭据不记活支出）⇒ 撤改档时仍已结清 ⇒ 照旧改回
    ///    （回来的是已结清借出，裁定 314 那一态）；
    /// ② 结清那一刻本来就是一行未结清借出、链接从一开始就悬空（裁定 313）⇒ 撤结清照旧写回（回到那个样子；同 N-AA2 的边界，
    ///    这里再钉一次是因为第二支判据就站在它旁边）；
    /// ③ 代价：同一行悬空借出被改档 → 结清 → 撤改档之后，撤结清**拒** —— 凭据分不出「链接从一开始就悬空」与「后来支出被删」，
    ///    只往少写那边站（哪怕连撤两次本来能回到它最初那个样子）。裁定 347 的代价句。
    @Test("NF-5 的边界：已结清时改档 / 本来就是悬空借出 ⇒ 照旧写回；悬空借出经改档再结清 ⇒ 撤结清拒（如实记的代价）")
    func compositeDoorBoundaries() throws {
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debt = try save(manager, source: source, settled: Date(), merchant: "博文")
            try manager.delete(expense, withSplitDebts: [])
            let toPlain = try manager.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                                      merchant: "博文", targetKind: .plain)).payload
            #expect(toPlain.restore.map(\.liveSplitSourceID) == [nil])
            #expect(try !manager.bulkRestoreRevivesDeletedSplitSource(toPlain))
            #expect(try manager.applyBulkRestore(toPlain).matchedCount == 1)
            #expect(debt.entryKind == LedgerEntryKind.loanOut.rawValue && debt.settledAt != nil)
        }
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx)
            let debt = try save(manager, source: UUID(), merchant: "博文")
            let settle = try manager.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime,
                                                                     merchant: "博文")).payload
            #expect(try !manager.bulkRestoreRevivesDeletedSplitSource(settle))
            #expect(try manager.applyBulkRestore(settle).matchedCount == 1)
            #expect(debt.settledAt == nil && debt.entryKind == LedgerEntryKind.loanOut.rawValue)
        }
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx)
            let debt = try save(manager, source: UUID(), merchant: "博文")
            let toPlain = try manager.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                                      merchant: "博文", targetKind: .plain)).payload
            let settle = try manager.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime,
                                                                     merchant: "博文")).payload
            #expect(try manager.applyBulkRestore(toPlain).matchedCount == 1)
            #expect(try manager.bulkRestoreRevivesDeletedSplitSource(settle))
            #expect(throws: BulkLedgerRefusal.splitSourceDeleted) { try manager.applyBulkRestore(settle) }
            #expect(debt.entryKind == LedgerEntryKind.loanOut.rawValue && debt.settledAt != nil)
            #expect(!ctx.hasChanges)
        }
    }

    /// N-AA2 第一支（凭据记着活支出那一支）**不看这一行此刻的档位**（round2 · aa-remnants 对抗审查第二轮如实钉住的代价，裁定 348）：
    /// 结清那一刻它是未结清借出、支出还在 ⇒ 凭据记活支出；之后它被改成垫付 / 普通消费（不再是欠账）、支出删了 ⇒ 撤那次结清写回去的
    /// 只是一行未结清的垫付 / 普通消费（⛔ 不是孤儿欠账），但第一支照样拒 —— 只往少写那边站。认行（N-AA12-c）之前，同人同额同币同秒的
    /// 另一条凭据有时会「碰巧」认走这一行而放行：审查第二轮的交错模型（20000 次）里结清那一档有 43 次「基线写回且无孤儿、改后拒」
    /// （审查日志存 `finance-backups/round2-raw/aa-remnants/review2/`）；认行之后稳定地拒。审查修补第二轮在 HEAD 上把 43 次逐次重放、
    /// 按凭据的行身份看被拒那一下每一行此刻的档位：**这一形 30 次**（审查点名重放的 2634 / 3016 都是）、下一条那一形 13 次、拒得正当 0 次
    /// （`docs/validation/release-followup-2026-10-11/round2-2026-10-18/aa-remnants/readers/review2-fix-classify-402/classification.tsv`）。
    /// ⚠️ 想把第一支收窄成「此刻是借出才拒」= 拒绝→写入方向的改动：先补一条会红的读者再动（审查第二轮的话）。
    @Test("N-AA2 第一支不看此刻档位：结清后改成垫付 / 普通消费、支出删了 ⇒ 撤结清也拒、一格不动（如实记的代价）")
    func firstBranchRefusesEvenWhenTheRowIsNoLongerAnIOU() throws {
        // 目标档 → 改完之后库里那一格（普通消费 = nil）。
        let targets: [(LedgerQueryKind, String?)] = [(.reimbursable, LedgerEntryKind.reimbursable.rawValue), (.plain, nil)]
        for (target, storedAfter) in targets {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debt = try save(manager, source: source, merchant: "博文")
            let settle = try manager.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime,
                                                                     merchant: "博文")).payload
            #expect(settle.restore.map(\.liveSplitSourceID) == [source])
            let stamp = try #require(debt.settledAt)
            _ = try manager.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                            merchant: "博文", targetKind: target))
            #expect(debt.entryKind == storedAfter)
            try manager.delete(expense, withSplitDebts: [])
            #expect(manager.transaction(id: source) == nil && manager.transaction(id: debt.id) != nil)
            // 撤销会写回的只是一行未结清的垫付 / 普通消费 —— 不是欠账；第一支照样拒。
            #expect(try manager.bulkRestoreRevivesDeletedSplitSource(settle))
            #expect(throws: BulkLedgerRefusal.splitSourceDeleted) { try manager.applyBulkRestore(settle) }
            #expect(debt.settledAt == stamp && debt.entryKind == storedAfter)
            #expect(!ctx.hasChanges)
        }
    }

    /// 同一个代价的另一形（round2 · aa-remnants 审查修补第二轮，2026-10-21）：第一支连**结清那一刻**的档位也不看 ——
    /// 一行链着 AA 支出、结清之前就已经是垫付 / 普通消费（表单「去向」或助手改档改的），被一次批量结清一起归档
    /// （批量结清只按筛选取行、没有隐含的档位筛选：`bulkCandidates`）⇒ 凭据照样记活支出；支出删了之后撤那次结清也拒，
    /// 哪怕写回去的从来就不是一行欠账。审查第二轮那份交错模型里结清档「改前写回且无孤儿、改后拒」的 43 次，逐次重放分类：
    /// **这一形 13 次**（审查点名重放的 2443 / 3063 都是）、上一条那一形 30 次、拒得正当 0 次
    /// （`docs/validation/release-followup-2026-10-11/round2-2026-10-18/aa-remnants/readers/review2-fix-classify-402/classification.tsv`）。
    @Test("N-AA2 第一支也不看结清那一刻的档位：垫付 / 普通消费行被一起结清、支出删了 ⇒ 撤结清也拒、一格不动（如实记的代价）")
    func firstBranchRefusesEvenWhenTheRowWasNotAnIOUWhenSettled() throws {
        // 目标档 → 改完之后库里那一格（普通消费 = nil）。
        let targets: [(LedgerQueryKind, String?)] = [(.reimbursable, LedgerEntryKind.reimbursable.rawValue), (.plain, nil)]
        for (target, stored) in targets {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debt = try save(manager, source: source, merchant: "博文")
            _ = try manager.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                            merchant: "博文", targetKind: target))
            #expect(debt.entryKind == stored)
            let settle = try manager.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime,
                                                                     merchant: "博文")).payload
            // 结清那一刻它就不是欠账 —— 凭据照样记活支出（`liveSplitSources` 只看链接、不看档位）。
            #expect(settle.restore.map(\.entryKind) == [stored])
            #expect(settle.restore.map(\.liveSplitSourceID) == [source])
            let stamp = try #require(debt.settledAt)
            try manager.delete(expense, withSplitDebts: [])
            #expect(manager.transaction(id: source) == nil && manager.transaction(id: debt.id) != nil)
            // 撤销会写回的只是一行未结清的垫付 / 普通消费 —— 从来不是欠账；第一支照样拒。
            #expect(try manager.bulkRestoreRevivesDeletedSplitSource(settle))
            #expect(throws: BulkLedgerRefusal.splitSourceDeleted) { try manager.applyBulkRestore(settle) }
            #expect(debt.settledAt == stamp && debt.entryKind == stored)
            #expect(!ctx.hasChanges)
        }
    }

    /// NF-5 的 `.setKind` 对称面：改档那一刻是一行**已结清**的借出（支出已不在 ⇒ 凭据不记活支出）、之后被撤回款改回未结清
    /// ⇒ 撤改档会写出一行未结清借出、链着已删支出（改档那一刻它是已结清的，这个状态从来没有过）⇒ 抛 `splitKindSourceDeleted`、一格不动。
    @Test("NF-5 对称面：已结清时改档、之后撤回款 → 撤改档 ⇒ 抛 splitKindSourceDeleted、一格不动")
    func settledKindChangeUndoAfterUnsettleIsRefused() throws {
        let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
        let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
        let debt = try save(manager, source: source, merchant: "博文")
        let toClaim = try manager.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                                  merchant: "博文", targetKind: .reimbursable)).payload
        try manager.delete(expense, withSplitDebts: [])
        let receipt = try manager.settleClaim(debt, received: 0, lang: "zh")
        #expect(try manager.applyBulkRestore(toClaim).matchedCount == 1)
        let toPlain = try manager.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                                  merchant: "博文", targetKind: .plain)).payload
        #expect(toPlain.restore.map(\.liveSplitSourceID) == [nil])
        #expect(toPlain.restore.map(\.settledAt) == [receipt.settledAt])
        // 此刻是普通消费 ⇒ 撤回款写回去不是一行欠账 ⇒ 照常（NF-6 那一问只认借出档）。
        #expect(try !manager.claimUndoRevivesDeletedSplitSource(debt))
        try manager.unsettleClaim(debt, wroteAt: receipt.settledAt, repayment: nil, repaymentAmount: nil,
                                  repaymentMerchant: nil, repaymentCurrency: nil)
        #expect(try manager.bulkRestoreRevivesDeletedSplitSource(toPlain))
        #expect(throws: BulkLedgerRefusal.splitKindSourceDeleted) { try manager.applyBulkRestore(toPlain) }
        #expect(debt.entryKind == nil && debt.settledAt == nil)
        #expect(!ctx.hasChanges)
    }

    /// NF-6 报销那一扇门：改成垫付 → 删支出 → 确认回款 → 撤改档（回到已结清的借出）→ 撤销那次回款 ⇒ `unsettleClaim`
    /// 抛 `splitClaimSourceDeleted`、零写入（回款行还在、结清标记还在）；助手「只报回来 30」那一条出卡前同判、落库同拒。话是单数那一句。
    @Test("NF-6：报销账页 / 助手撤销回款 ⇒ 抛 splitClaimSourceDeleted、零写入；话是单数那一句、与另三档不同")
    func claimUndoAfterExpenseDeletionIsRefused() throws {
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debt = try save(manager, source: source, merchant: "博文")
            let toClaim = try manager.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                                      merchant: "博文", targetKind: .reimbursable)).payload
            try manager.delete(expense, withSplitDebts: [])
            let receipt = try manager.settleClaim(debt, received: nil, lang: "zh")
            let repayment = try #require(receipt.repayment)
            let repaymentID = repayment.id
            #expect(try !manager.claimUndoRevivesDeletedSplitSource(debt))
            #expect(try manager.applyBulkRestore(toClaim).matchedCount == 1)
            #expect(try manager.claimUndoRevivesDeletedSplitSource(debt))
            let before = Set(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.id))
            #expect(throws: BulkLedgerRefusal.splitClaimSourceDeleted) {
                try manager.unsettleClaim(debt, wroteAt: receipt.settledAt, repayment: repayment,
                                          repaymentAmount: receipt.repaymentAmount,
                                          repaymentMerchant: receipt.repaymentMerchant,
                                          repaymentCurrency: receipt.repaymentCurrency)
            }
            #expect(debt.settledAt == receipt.settledAt)
            #expect(manager.transaction(id: repaymentID) != nil)
            #expect(Set(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.id)) == before)
            #expect(!ctx.hasChanges)
        }
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debt = try save(manager, source: source, merchant: "博文")
            let toClaim = try manager.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                                      merchant: "博文", targetKind: .reimbursable)).payload
            try manager.delete(expense, withSplitDebts: [])
            let request = EntryEditRequest(action: .claimShortfall, ref: .justLogged(debt.id), received: 30)
            guard case .ready(let plan) = manager.singleEntryPlan(request) else {
                Issue.record("助手「只报回来 30」没有出预览（夹具坏了）"); return
            }
            let landed = try manager.applySingleEntry(plan, lang: "zh")
            #expect(try !manager.singleRestoreRevivesDeletedSplitSource(landed.payload))
            #expect(try manager.applyBulkRestore(toClaim).matchedCount == 1)
            #expect(try manager.singleRestoreRevivesDeletedSplitSource(landed.payload))
            let before = Set(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.id))
            #expect(throws: BulkLedgerRefusal.splitClaimSourceDeleted) {
                try manager.undoSingleEntry(landed.payload, bulk: nil)
            }
            #expect(debt.settledAt != nil)
            #expect(Set(try ctx.fetch(FetchDescriptor<Transaction>()).map(\.id)) == before)
            #expect(!ctx.hasChanges)
        }
        #expect(BulkLedgerRefusal.splitSourceDeleted(forSingle: .claimShortfall) == .splitClaimSourceDeleted)
        #expect(BulkLedgerRefusal.splitSourceDeleted(forSingle: .deleteOne) == .splitDebtSourceDeleted)
        let others: [BulkLedgerRefusal] = [.splitSourceDeleted, .splitDebtSourceDeleted, .splitKindSourceDeleted]
        for lang in ["zh-Hans", "en", "fr", "de", "es", "pt"] {
            let text = BulkLedgerRefusal.text(.splitClaimSourceDeleted, lang: lang)
            #expect(!text.isEmpty)
            for other in others where text == BulkLedgerRefusal.text(other, lang: lang) {
                Issue.record("\(lang)：撤销回款被拒的那一句与 \(other) 同句")
            }
        }
    }

    /// NF-6 的射程边界：只拒「凭据成立、此刻是借出档、链着的 AA 支出此刻不在」那一行。
    /// ① 仍是垫付（没改回借出）、支出删了 ⇒ 照常撤（写回去是一行未结清的垫付，不是欠账）；
    /// ② 改回借出了、支出还在 ⇒ 照常撤；
    /// ③ 没有链接的垫付行（手记）被改成借出 ⇒ 照常撤（不是 AA 欠账）；
    /// ④ 凭据不成立（结清时刻被动过）⇒ 照旧是 `alreadySettled` 那一档，⛔ 不抢着说「支出删了」（助手出卡前那一问也不挡）。
    @Test("NF-6 的边界：仍是垫付 / 支出还在 / 没有链接 ⇒ 撤销回款照常；凭据不成立 ⇒ 照旧 alreadySettled")
    func claimUndoStillRestoresOutsideTheRefusal() throws {
        func undo(_ manager: TransactionManager, _ row: Transaction,
                  _ receipt: TransactionManager.ClaimSettleReceipt) throws {
            try manager.unsettleClaim(row, wroteAt: receipt.settledAt, repayment: receipt.repayment,
                                      repaymentAmount: receipt.repaymentAmount,
                                      repaymentMerchant: receipt.repaymentMerchant,
                                      repaymentCurrency: receipt.repaymentCurrency)
        }
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debt = try save(manager, source: source, merchant: "博文")
            _ = try manager.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                            merchant: "博文", targetKind: .reimbursable))
            try manager.delete(expense, withSplitDebts: [])
            let receipt = try manager.settleClaim(debt, received: nil, lang: "zh")
            try undo(manager, debt, receipt)
            #expect(debt.settledAt == nil && debt.entryKind == LedgerEntryKind.reimbursable.rawValue)
        }
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            _ = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debt = try save(manager, source: source, merchant: "博文")
            let toClaim = try manager.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                                      merchant: "博文", targetKind: .reimbursable)).payload
            let receipt = try manager.settleClaim(debt, received: nil, lang: "zh")
            _ = try manager.applyBulkRestore(toClaim)
            try undo(manager, debt, receipt)
            #expect(debt.settledAt == nil && debt.entryKind == LedgerEntryKind.loanOut.rawValue)
        }
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx)
            let claim = try save(manager, kind: LedgerEntryKind.reimbursable.rawValue, merchant: "博文")
            let receipt = try manager.settleClaim(claim, received: 0, lang: "zh")
            claim.entryKind = LedgerEntryKind.loanOut.rawValue; try ctx.save()
            #expect(try !manager.claimUndoRevivesDeletedSplitSource(claim))
            try undo(manager, claim, receipt)
            #expect(claim.settledAt == nil)
        }
        do {
            let ctx = try context(); let manager = TransactionManager(context: ctx); let source = UUID()
            let expense = try save(manager, kind: nil, preset: source, merchant: "羽毛球馆")
            let debt = try save(manager, source: source, merchant: "博文")
            let toClaim = try manager.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                                      merchant: "博文", targetKind: .reimbursable)).payload
            try manager.delete(expense, withSplitDebts: [])
            let request = EntryEditRequest(action: .claimShortfall, ref: .justLogged(debt.id), received: 30)
            guard case .ready(let plan) = manager.singleEntryPlan(request) else {
                Issue.record("助手「只报回来 30」没有出预览（夹具坏了）"); return
            }
            let landed = try manager.applySingleEntry(plan, lang: "zh")
            _ = try manager.applyBulkRestore(toClaim)
            debt.settledAt = Date(timeIntervalSince1970: 1_600_000_000); try ctx.save()
            #expect(try !manager.singleRestoreRevivesDeletedSplitSource(landed.payload))
            #expect(throws: ExpenseClaimLedger.Refusal.alreadySettled) {
                try manager.undoSingleEntry(landed.payload, bulk: nil)
            }
        }
    }

}
