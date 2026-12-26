//
//  AAUndoOrphanReaderTests.swift
//  financeTests
//
//  用户 2026-10-01 那句「支出没了欠账不能留」在**撤销**那几扇门上的永久红读者（round2 · aa-remnants，2026-10-21）。
//
//  ## 判据只有一条
//
//  任何一次撤销之后，账本里都不许出现「一行**未结清**、链着一笔**已经不在**的 AA 支出的欠账」（`orphans(_:)`）。
//  N-AA2（撤销结清）那一扇门第二批已经接上（`bulkRestoreRevivesDeletedSplitSource`）；这里钉的是它的兄弟门与绕行路：
//   ① N-AA8：助手单笔删掉一行 AA 欠账 → 删支出 → 撤销那次单笔删除（`undoSingleEntry` → `restoreDeletedRows`）；
//   ② N-AA12-c 同一次结清：AA 欠账 D 与一行同人同额同币同秒的手记欠账 P 一起结清 → P 删、支出删 → 撤销那次结清
//      （改前 `restoreMatches` 只按「商户 + 金额 + 币种 + 秒」配对：P 那条凭据认走 D ⇒ 判据放行、写的却是 D）；
//   ③ N-AA12-c 跨两次结清：撤销第二次结清（只收了 P）⇒ ⛔ 不许转去认第一次结清收进去的 D；
//   ④ 同一个病的随机面：SplitMix64 钉种子 `0xAA12C0DE`、20000 次（aa-closing-r3 探针那一份模型，逐行照搬），判据 0 次；
//   ⑤ 兄弟门（本单元新登记，`aa-remnants/new-findings.md` NF-1）：批量把 AA 欠账改成别的档（`.setKind`）→ 删支出
//      （删支出只连带删**借出**档的欠账，改了档的那一行留着）→ 撤销那次改档 ⇒ 改前写回一行未结清借出、链着已删支出。
//   ⑥–⑨ 对抗审查补的组合门（`aa-remnants/new-findings.md` NF-5 / NF-6，2026-10-21）：几次动作**交错**之后再撤销 ——
//      ⑥ 改档（支出还在）→ 删支出 → 结清（支出已不在，结清凭据不记活支出）→ 撤改档 / 撤结清两种顺序；
//      ⑦ 同上，结清之后在表单里**手动**改回借出 → 撤结清；
//      ⑧ 报销那一扇门：改成垫付 → 删支出 → 确认回款（报销账页 / 助手）→ 撤改档 → 撤回款（`unsettleClaim` 不看此刻的档位）；
//      ⑨ 改档门的对称面：改档那一刻是一行**已结清**的欠账（支出已不在）、之后被撤回款改回未结清 → 撤改档。
//      四条在基线 de24bd9e 与审查那一版 3236c0c2 上都红（⑥ 在 3236c0c2 上只有「先撤改档」那一序红）。
//
//  ## ⚠️⚠️ 只用基线 `de24bd9e` 上就有的 API 写
//
//  ⛔ 不引用本单元新加的符号（`BulkRestoreEntry.rowID` / `SingleEntryPayload.liveSplitSourceID` / 新的拒绝档）——
//  同一份文件在改前那棵树上编得过、**跑得红**，改后跑绿：「改前红、改后绿」是**同一条读者**（证据：
//  `docs/validation/release-followup-2026-10-11/round2-2026-10-18/aa-remnants/readers/` 的 before / after 日志）。
//  拒绝落在**哪一档**、话是哪一句，由 `AASplitLinkTests` 里那几条钉（那几条用新符号，只在改后那棵树上编）。
//
//  ## 每条都带一个「照常写回」的对照
//
//  拒绝必须只落在「支出删了」那一档：支出还在时同一串动作照常撤销（⛔ 别把这扇门修成「一律拒」）。
//

import Foundation
import SwiftData
import Testing
@testable import finance

@MainActor
@Suite("撤销不许复活链着已删支出的未结清欠账（N-AA8 / N-AA12-c / setKind 兄弟门 / 组合门 / 报销那一扇门）", .serialized)
struct AAUndoOrphanReaderTests {

    private static let stamp = Date(timeIntervalSince1970: 1_700_000_000)

    private func manager() throws -> TransactionManager {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        var manager = TransactionManager(context: ModelContext(container))
        // 评分提示计数器写到一个只给本文件用的偏好域（⛔ 别推宿主 App 的 standard 域 —— sweep S-16 那条）。
        manager.defaults = UserDefaults(suiteName: "aa-remnants.AAUndoOrphanReaderTests") ?? .standard
        return manager
    }

    /// 一行 £40（同一秒）。`kind: nil` + `preset:` = AA 支出本身；`source:` = 链着那笔支出的欠账。
    private func save(_ m: TransactionManager, _ merchant: String,
                      kind: String? = LedgerEntryKind.loanOut.rawValue,
                      source: UUID? = nil, preset: UUID? = nil) throws -> Transaction {
        try m.save(amount: 40, currency: "GBP", merchant: merchant, date: Self.stamp, allowDuplicate: true,
                   entryKind: kind, presetID: preset, splitSourceID: source).transaction
    }

    /// 判据：链着 `source`、未结清、借出档的行有几行（`source` 那笔支出此刻不在时，这就是孤儿数）。
    private func orphans(_ m: TransactionManager, _ source: UUID) throws -> Int {
        try m.context.fetch(FetchDescriptor<Transaction>()).filter {
            $0.splitSourceID == source && $0.id != source && $0.settledAt == nil
                && $0.entryKind == LedgerEntryKind.loanOut.rawValue
        }.count
    }

    private func rowCount(_ m: TransactionManager) throws -> Int {
        try m.context.fetchCount(FetchDescriptor<Transaction>())
    }

    // MARK: ① N-AA8

    /// 助手单笔删掉「博文」那一行 AA 欠账 → 删掉那笔支出 → 撤销那次单笔删除 ⇒ 必须整条拒绝、一格不动。
    /// 改前（de24bd9e）：`undoSingleEntry` 照原身份写回那一行未结清欠账（aa-closing-r2 探针 `debtBack=true settledAt=nil`）。
    @Test("N-AA8：单笔删 AA 欠账 → 删支出 → 撤销单笔删除，不许写回孤儿欠账；支出还在时照常写回")
    func singleDeleteUndoNeverRevivesAnOrphan() throws {
        for expenseDeleted in [true, false] {
            let m = try manager(); let source = UUID()
            let expense = try save(m, "羽毛球馆", kind: nil, preset: source)
            let debt = try save(m, "博文", source: source)
            let debtID = debt.id
            let request = EntryEditRequest(action: .deleteOne, ref: .byFilter(EntryScope(merchant: "博文")))
            guard case .ready(let plan) = m.singleEntryPlan(request) else {
                Issue.record("单笔删除没有出预览（夹具坏了）"); return
            }
            let landed = try m.applySingleEntry(plan, lang: "zh")
            #expect(m.transaction(id: debtID) == nil)
            if expenseDeleted { try m.delete(expense, withSplitDebts: []) }
            let before = try rowCount(m)
            var threw = false
            do { try m.undoSingleEntry(landed.payload, bulk: nil) } catch { threw = true }
            if expenseDeleted {
                #expect(threw, "支出删掉之后撤销单笔删除没有被拒 —— 会写回一行链着已删支出的未结清欠账（N-AA8）")
                #expect(m.transaction(id: debtID) == nil)
                #expect(try rowCount(m) == before)
                #expect(try orphans(m, source) == 0)
            } else {
                #expect(!threw, "支出还在时撤销单笔删除被拒了 —— 拒绝只该落在「支出删了」那一档")
                #expect(m.transaction(id: debtID)?.settledAt == nil)
            }
        }
    }

    // MARK: ② ③ N-AA12-c（`restoreMatches` 配对身份）

    /// 同一次结清里 D（AA 欠账）与 P（同人同额同币同秒的手记欠账）；P 删、支出删 ⇒ 撤销那次结清。
    /// 改前：P 那条凭据（没有 `liveSplitSourceID`）认走 D ⇒ 判据放行 ⇒ D 写回未结清、链着已删支出
    /// （aa-closing-r3 探针 ① `entries=PD undo=ok debtSettled=false orphanUnsettled=1`）。
    @Test("N-AA12-c ①：同一次结清里的同额同秒手记欠账认不走 AA 欠账")
    func settleUndoWithinOneBatchKeepsTheAAIOUSettled() throws {
        let m = try manager(); let source = UUID()
        let expense = try save(m, "羽毛球馆", kind: nil, preset: source)
        let debt = try save(m, "昕恩", source: source)
        let plain = try save(m, "昕恩")
        let landed = try m.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime, merchant: "昕恩"))
        #expect(landed.payload.restore.count == 2)
        try m.delete(plain)
        try m.delete(expense, withSplitDebts: [])
        _ = try? m.applyBulkRestore(landed.payload)
        #expect(debt.settledAt != nil, "撤销结清把链着已删支出的 AA 欠账写回了未结清（N-AA12-c 同一次结清）")
        #expect(try orphans(m, source) == 0)
    }

    /// D 由第一次结清收进去；P 之后手记、由第二次结清收进去。撤销**第二次**只该认 P：
    /// P 还在 ⇒ 只写回 P；P 已删 ⇒ 一笔都认不到，⛔ 不许转去认 D（改前探针 ② `matched=1 orphanUnsettled=1`）。
    @Test("N-AA12-c ②：撤销第二次结清只认它自己那一行")
    func settleUndoAcrossBatchesNeverClaimsTheEarlierAAIOU() throws {
        for plainDeleted in [true, false] {
            let m = try manager(); let source = UUID()
            let expense = try save(m, "羽毛球馆", kind: nil, preset: source)
            let debt = try save(m, "昕恩", source: source)
            _ = try m.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime, merchant: "昕恩"))
            let plain = try save(m, "昕恩")
            let second = try m.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime, merchant: "昕恩"))
            #expect(second.payload.restore.count == 1)
            if plainDeleted { try m.delete(plain) }
            try m.delete(expense, withSplitDebts: [])
            let restored = try m.applyBulkRestore(second.payload)
            #expect(restored.matchedCount == (plainDeleted ? 0 : 1))
            #expect(debt.settledAt != nil, "撤销第二次结清认走了第一次结清的 AA 欠账（N-AA12-c 跨批）")
            if !plainDeleted { #expect(plain.settledAt == nil) }
            #expect(try orphans(m, source) == 0)
        }
    }

    // MARK: ④ 随机 20000 次

    /// SplitMix64（种子写死 ⇒ 改前改后同一串随机数）。
    private struct Mix {
        var s: UInt64
        mutating func next() -> UInt64 {
            s &+= 0x9E3779B97F4A7C15
            var z = s
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func chance(_ p: Double) -> Bool { Double(next() % 10_000) / 10_000 < p }
        mutating func pick<T>(_ xs: [T]) -> T { xs[Int(next() % UInt64(xs.count))] }
    }

    /// 模型逐行照搬 aa-closing-r3 探针 ③（`docs/validation/release-followup-2026-10-11/aa-closing-r3/ZZAAR3ProbeTests.swift.txt`）：
    /// 两个人；每人 0.8 概率有一行 AA 欠账、0.5 概率有一行同额同秒的手记欠账；一次结清（随机挑人）；
    /// 每人再 0.4 概率手记一行；0.6 概率第二次结清；每行手记 0.4 概率被删；删支出（连带它此刻未结清的欠账）；
    /// 随机挑一次结清撤销。数「撤销之后出现孤儿」的次数。
    /// ⚠️ 审查（aa-closing-r2）报的「20000 次 1251 命中」那份模型从没交过来（aa-closing-r3 README 记过），
    ///    两份口径不同、数不可比；可比的是**同一份模型改前改后**：改前非 0（数在 before 日志）、改后 0。
    /// ⚠️ 与 r3 探针唯一的差别是**容器复用**：每次试验清空同一个内存容器（r3 每次新建一个容器，20000 次 147.5 s；
    ///    行身份全是随机 UUID、每次试验的 `source` 也是新的，清空之后上一次试验留不下任何东西）。
    @Test("N-AA12-c ③：随机 20000 次撤销结清，0 次出现孤儿欠账")
    func randomizedSettleUndoNeverRevivesAnOrphan() throws {
        var rng = Mix(s: 0xAA12C0DE)
        let names = ["昕恩", "博文"]
        let m = try manager()
        var trials = 0, orphanTrials = 0, refused = 0, restoredSome = 0, skipped = 0
        for _ in 0..<20_000 {
            trials += 1
            for row in try m.context.fetch(FetchDescriptor<Transaction>()) { m.context.delete(row) }
            try m.context.save()
            let source = UUID()
            let expense = try save(m, "羽毛球馆", kind: nil, preset: source)
            for name in names where rng.chance(0.8) { _ = try save(m, name, source: source) }
            var plains: [Transaction] = []
            for name in names where rng.chance(0.5) { plains.append(try save(m, name)) }
            var payloads: [BulkActionPayload] = []
            payloads.append(try m.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime,
                                                                   merchant: rng.pick(names))).payload)
            for name in names where rng.chance(0.4) { plains.append(try save(m, name)) }
            if rng.chance(0.6) {
                payloads.append(try m.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime,
                                                                       merchant: rng.pick(names))).payload)
            }
            for plain in plains where rng.chance(0.4) { try m.delete(plain) }
            let open = try m.splitDebts(of: source).filter { $0.settledAt == nil }.map(\.id)
            try m.delete(expense, withSplitDebts: open)
            let payload = rng.pick(payloads)
            guard payload.canUndo else { skipped += 1; continue }
            do {
                if try m.applyBulkRestore(payload).matchedCount > 0 { restoredSome += 1 }
            } catch { refused += 1 }
            if try orphans(m, source) > 0 { orphanTrials += 1 }
        }
        // 证据行（门的日志里 grep `AAUNDO-RANDOM`）：改前改后同一串随机数，数在 aa-remnants/readers/ 两份日志里。
        print("AAUNDO-RANDOM trials=\(trials) skippedNoUndo=\(skipped) orphanTrials=\(orphanTrials) refused=\(refused) restoredSome=\(restoredSome)")
        if orphanTrials != 0 {
            Issue.record("随机 \(trials) 次里有 \(orphanTrials) 次撤销结清之后出现了链着已删支出的未结清欠账（N-AA12-c）")
        }
        #expect(trials == 20_000)
    }

    // MARK: ⑤ setKind 兄弟门（NF-1）

    /// 批量把「博文」那一行 AA 欠账改成普通消费（`.setKind` → `.plain`）→ 删支出（只连带删借出档，改了档的那一行留着）
    /// → 撤销那次改档 ⇒ ⛔ 不许把它写回未结清的借出档（改前写回 ⇒ 一行链着已删支出的未结清欠账）。
    @Test("NF-1：批量改档 → 删支出 → 撤销改档，不许写回孤儿欠账；支出还在时照常写回")
    func setKindUndoNeverRevivesAnOrphan() throws {
        for expenseDeleted in [true, false] {
            let m = try manager(); let source = UUID()
            let expense = try save(m, "羽毛球馆", kind: nil, preset: source)
            let debt = try save(m, "博文", source: source)
            let landed = try m.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                               merchant: "博文", targetKind: .plain))
            #expect(landed.payload.restore.count == 1)
            #expect(debt.entryKind == nil)
            if expenseDeleted {
                // 删支出时批准的是「此刻未结清的欠账」—— 改了档的那一行不在 `splitDebts(of:)` 里（它不是借出档了）。
                let open = try m.splitDebts(of: source).filter { $0.settledAt == nil }.map(\.id)
                #expect(open.isEmpty)
                try m.delete(expense, withSplitDebts: open)
            }
            var threw = false
            do { _ = try m.applyBulkRestore(landed.payload) } catch { threw = true }
            if expenseDeleted {
                #expect(threw, "支出删掉之后撤销改档没有被拒 —— 会写回一行链着已删支出的未结清欠账（NF-1）")
                #expect(debt.entryKind == nil)
                #expect(try orphans(m, source) == 0)
            } else {
                #expect(!threw, "支出还在时撤销改档被拒了 —— 拒绝只该落在「支出删了」那一档")
                #expect(debt.entryKind == LedgerEntryKind.loanOut.rawValue)
            }
        }
    }

    // MARK: ⑥–⑨ 组合门（对抗审查补，2026-10-21）

    /// 删支出：批准的是「此刻链着它、未结清的借出档欠账」（同账单页左滑那条路）。改了档 / 已结清的那一行不在里面、留着。
    private func deleteExpense(_ m: TransactionManager, _ expense: Transaction, _ source: UUID) throws {
        let open = try m.splitDebts(of: source).filter { $0.settledAt == nil }.map(\.id)
        try m.delete(expense, withSplitDebts: open)
    }

    /// ⑥「把博文那笔改成垫付 / 普通消费」（支出还在 ⇒ 改档凭据记着活支出）→ 删支出（改了档的那一行躲过连带删除）
    /// →「把博文那笔结清」（支出已不在 ⇒ 结清凭据**不记**活支出）→ 在「它替我改过的」里撤销两次（两种顺序）。
    /// 改前：先撤改档 —— 那一下看的是「此刻已结清」⇒ 放行、回到借出档；再撤结清 —— 凭据没记活支出 ⇒ 放行 ⇒
    /// 一行未结清借出、链着已删支出（审查探针 `REVIEWPROBE COMPOSITE … undoSettle=ok(matched=1) kind=loanOut settled=false orphans=1`）。
    /// 判据：每一次撤销之后孤儿数都是 0；支出还在时两次撤销都照常写回、最后回到一行未结清的借出。
    @Test("组合门：改档 → 删支出 → 结清 → 两种顺序撤销，都不许写回孤儿欠账；支出还在时照常写回")
    func kindChangeThenSettleUndoNeverRevivesAnOrphan() throws {
        for target in [LedgerQueryKind.reimbursable, .plain] {
            for undoKindFirst in [true, false] {
                for expenseDeleted in [true, false] {
                    let m = try manager(); let source = UUID()
                    let expense = try save(m, "羽毛球馆", kind: nil, preset: source)
                    let debt = try save(m, "博文", source: source)
                    let kindChange = try m.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                                           merchant: "博文", targetKind: target)).payload
                    if expenseDeleted { try deleteExpense(m, expense, source) }
                    let settle = try m.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime,
                                                                       merchant: "博文")).payload
                    #expect(kindChange.matchedCount == 1 && settle.matchedCount == 1)
                    #expect(m.transaction(id: debt.id) != nil && debt.settledAt != nil)
                    let order: [BulkActionPayload] = undoKindFirst ? [kindChange, settle] : [settle, kindChange]
                    var refused = 0
                    for payload in order {
                        do { _ = try m.applyBulkRestore(payload) } catch { refused += 1 }
                        if expenseDeleted, try orphans(m, source) != 0 {
                            Issue.record("组合门（目标档 \(target.rawValue)，\(undoKindFirst ? "先撤改档" : "先撤结清")）：撤销之后出现了链着已删支出的未结清欠账")
                        }
                    }
                    if !expenseDeleted {
                        #expect(refused == 0, "支出还在时组合撤销被拒了 —— 拒绝只该落在「支出删了」那一档")
                        #expect(debt.entryKind == LedgerEntryKind.loanOut.rawValue && debt.settledAt == nil)
                    }
                }
            }
        }
    }

    /// ⑦ 审查点名的变体：改档（支出还在）→ 删支出 → 结清（凭据不记活支出）→ 在表单里**手动**把它改回「借出」
    /// （`updateTransaction`，档位那一格 `.set`、其余原值传回）→ 撤销那次结清 ⇒ 改前写回一行未结清借出、链着已删支出。
    @Test("组合门变体：改档 → 删支出 → 结清 → 手动改回借出 → 撤结清，不许写回孤儿欠账；支出还在时照常写回")
    func manualKindBackThenSettleUndoNeverRevivesAnOrphan() throws {
        for expenseDeleted in [true, false] {
            let m = try manager(); let source = UUID()
            let expense = try save(m, "羽毛球馆", kind: nil, preset: source)
            let debt = try save(m, "博文", source: source)
            _ = try m.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                      merchant: "博文", targetKind: .plain))
            if expenseDeleted { try deleteExpense(m, expense, source) }
            let settle = try m.applyBulkEdit(LedgerEditRequest(action: .settle, period: .allTime,
                                                               merchant: "博文")).payload
            _ = try m.updateTransaction(debt, amount: debt.amount, currency: debt.currencyCode, merchant: debt.merchant,
                                        date: debt.date, category: debt.category, cardName: nil, note: debt.note,
                                        entryKind: .set(LedgerEntryKind.loanOut.rawValue), accountName: .keep,
                                        quantity: .keep, unit: .keep, rememberRule: false)
            #expect(debt.entryKind == LedgerEntryKind.loanOut.rawValue && debt.settledAt != nil)
            var threw = false
            do { _ = try m.applyBulkRestore(settle) } catch { threw = true }
            if expenseDeleted {
                #expect(threw, "手动改回借出之后撤销结清没有被拒 —— 会写回一行链着已删支出的未结清欠账")
                #expect(debt.settledAt != nil)
                #expect(try orphans(m, source) == 0)
            } else {
                #expect(!threw, "支出还在时撤销结清被拒了 —— 拒绝只该落在「支出删了」那一档")
                #expect(debt.settledAt == nil)
            }
        }
    }

    /// ⑧ 报销那一扇门（审查顺带点名的 `unsettleClaim`）：改成垫付（支出还在）→ 删支出（它躲过连带删除）→ 确认回款
    /// （助手「博文那笔只报回来 30」走 `.claimShortfall`；报销账页「已回款」直接 `settleClaim`）→ 撤销那次改档（此刻已结清 ⇒ 放行、
    /// 回到借出档）→ 撤销那次回款（两条入口都落在 `unsettleClaim`）。
    /// 改前：`unsettleClaim` 只验「结清时刻与回款行没被动过」、不看这一行此刻的档位 ⇒ 写回一行未结清借出、链着已删支出，回款行一起删掉。
    @Test("报销那一扇门：改成垫付 → 删支出 → 确认回款 → 撤改档 → 撤回款，不许写回孤儿欠账；支出还在时照常写回")
    func claimSettleUndoNeverRevivesAnOrphan() throws {
        for viaAssistant in [true, false] {
            for expenseDeleted in [true, false] {
                let m = try manager(); let source = UUID()
                let expense = try save(m, "羽毛球馆", kind: nil, preset: source)
                let debt = try save(m, "博文", source: source)
                let toClaim = try m.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                                    merchant: "博文", targetKind: .reimbursable)).payload
                if expenseDeleted { try deleteExpense(m, expense, source) }
                let undoClaim: () throws -> Void
                if viaAssistant {
                    let request = EntryEditRequest(action: .claimShortfall, ref: .justLogged(debt.id), received: 30)
                    guard case .ready(let plan) = m.singleEntryPlan(request) else {
                        Issue.record("助手「只报回来 30」没有出预览（夹具坏了）"); return
                    }
                    let landed = try m.applySingleEntry(plan, lang: "zh")
                    undoClaim = { try m.undoSingleEntry(landed.payload, bulk: nil) }
                } else {
                    let receipt = try m.settleClaim(debt, received: nil, lang: "zh")
                    undoClaim = {
                        try m.unsettleClaim(debt, wroteAt: receipt.settledAt, repayment: receipt.repayment,
                                            repaymentAmount: receipt.repaymentAmount,
                                            repaymentMerchant: receipt.repaymentMerchant,
                                            repaymentCurrency: receipt.repaymentCurrency)
                    }
                }
                #expect(debt.settledAt != nil)
                _ = try m.applyBulkRestore(toClaim)
                #expect(debt.entryKind == LedgerEntryKind.loanOut.rawValue && debt.settledAt != nil)
                let rows = try rowCount(m)
                var threw = false
                do { try undoClaim() } catch { threw = true }
                if expenseDeleted {
                    #expect(threw, "支出删掉之后撤销回款没有被拒 —— 会写回一行链着已删支出的未结清欠账")
                    #expect(debt.settledAt != nil)
                    #expect(try rowCount(m) == rows, "被拒的那一下删掉了回款行 —— 拒绝必须一格不动")
                    #expect(try orphans(m, source) == 0)
                } else {
                    #expect(!threw, "支出还在时撤销回款被拒了 —— 拒绝只该落在「支出删了」那一档")
                    #expect(debt.settledAt == nil)
                }
            }
        }
    }

    /// ⑨ 改档门的对称面：改成垫付（支出还在）→ 删支出 → 确认回款（只归档，实收 0）→ 撤改档（回到借出档、已结清）
    /// →「把博文那笔改成普通消费」（支出已不在 ⇒ 改档凭据不记活支出；那一刻它是一行**已结清**的欠账）
    /// → 撤销回款（此刻是普通消费 ⇒ 写回未结清，不是欠账，照常）→ 撤销第二次改档 ⇒ 改前写回一行未结清借出、链着已删支出 ——
    /// 改档那一刻它是已结清的，这个状态从来没有过。
    @Test("改档门对称面：已结清时改档、之后撤回款 → 撤改档，不许写回孤儿欠账；支出还在时照常写回")
    func kindChangeOfASettledIOUUndoNeverRevivesAnOrphan() throws {
        for expenseDeleted in [true, false] {
            let m = try manager(); let source = UUID()
            let expense = try save(m, "羽毛球馆", kind: nil, preset: source)
            let debt = try save(m, "博文", source: source)
            let toClaim = try m.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                                merchant: "博文", targetKind: .reimbursable)).payload
            if expenseDeleted { try deleteExpense(m, expense, source) }
            let receipt = try m.settleClaim(debt, received: 0, lang: "zh")
            #expect(receipt.repayment == nil)
            _ = try m.applyBulkRestore(toClaim)
            let toPlain = try m.applyBulkEdit(LedgerEditRequest(action: .setKind, period: .allTime,
                                                                merchant: "博文", targetKind: .plain)).payload
            #expect(toPlain.matchedCount == 1 && debt.entryKind == nil && debt.settledAt != nil)
            try m.unsettleClaim(debt, wroteAt: receipt.settledAt, repayment: nil, repaymentAmount: nil,
                                repaymentMerchant: nil, repaymentCurrency: nil)
            #expect(debt.entryKind == nil && debt.settledAt == nil)
            var threw = false
            do { _ = try m.applyBulkRestore(toPlain) } catch { threw = true }
            if expenseDeleted {
                #expect(threw, "改档那一刻已结清、之后被撤回款的那一行，撤改档没有被拒 —— 会写回一行链着已删支出的未结清欠账")
                #expect(debt.entryKind == nil)
                #expect(try orphans(m, source) == 0)
            } else {
                #expect(!threw, "支出还在时撤销改档被拒了 —— 拒绝只该落在「支出删了」那一档")
                #expect(debt.entryKind == LedgerEntryKind.loanOut.rawValue && debt.settledAt == nil)
            }
        }
    }
}
