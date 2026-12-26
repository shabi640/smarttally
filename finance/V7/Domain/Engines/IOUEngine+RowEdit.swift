//
//  IOUEngine+RowEdit.swift
//  finance · v7 · 第四轮 W11（RULINGS H3-92、H5-108 ②）：改 / 删一笔还款时欠条那一头的规矩
//
//  小票页（14）的 60 改金额 / 40 改时间 / 47 删除，和掌柜的 `propose_receipt_edit`、掌柜引擎「刚才那笔改成 X / 删了」都走
//  `ReceiptWriter.editAmount / editTime / delete`；碰到还款行（`loanRepay`）就先问这里、写完再让这里把结清对上账。两条路一个函数。
//  · 用户裁定 ② A：还清的欠条改小 / 删还款 ⇒ 欠条重新挂回去、「还剩」照实算（摘 `settledAt`）；改到正好还清 ⇒ 盖结清（同 `settle`）。
//  · 不管哪条路都不许写出「还的比欠的多」：改完分到的欠条比改前多出来一截 ⇒ `Refusal.overpaid`，一个字节不写
//    （同 `settle` / `propose_receipt` 的「比欠的多了」；1.0 留下的、本来就多还了的老账不因为这一下被拒，只拦这一下让它更多）。
//  · 挂着欠条的（`splitSourceID`）只看那一张；没挂的旧行按「同一个人 × 同一币种 × 方向」先借先还 —— 改它可能挪动同一个人别的还款怎么分，
//    所以这一类把那个人同币种同方向的欠条都算进来。
//  · 预演用的是「临时改一下这一行、照 `ledger(of:)` 现算一遍、立刻改回去」（同一个主线程里，中间不让出去），纯读、不留痕。
//

import Foundation
import SwiftData

extension IOUEngine {

    /// 对一笔还款要做的事。
    enum RowChange: Equatable {
        case amount(Double)
        case date(Date)
        case delete
    }

    /// 一张欠条在这一下前后的样子（卡上「欠条 · Sam 欠我 £24 · 还剩 £0 → £24」那一行用）。
    struct RowEffect: Equatable {
        let iouID: UUID
        let who: String
        let direction: IOURow.Direction
        let currency: String
        let original: Double
        let leftBefore: Double
        let leftAfter: Double
        let settledBefore: Bool
        /// 改完之后还清了没有（= 还剩 0）。
        let settledAfter: Bool

        /// 原来盖着结清、改完又欠着 ⇒ 重新挂回去（② A）。
        var reopens: Bool { settledBefore && !settledAfter }
        /// 原来挂着、改完正好还清 ⇒ 盖结清。
        var settles: Bool { !settledBefore && settledAfter }
    }

    /// 预演：这一笔还款改 / 删之后，它分到的欠条各变成什么样。比欠的多 ⇒ 抛 `Refusal.overpaid`（附：最多能改成多少，见 `maxAmount`）。
    /// 不是还款行 ⇒ 空。⚠️ 纯读：临时改的那一格在返回之前一定改回去。
    @MainActor
    static func repaymentEffects(_ tx: Transaction, change: RowChange, context: ModelContext) throws -> [RowEffect] {
        guard tx.kind == .loanRepay else { return [] }
        let rows = ledgerRows(context: context)
        let before = ledger(of: rows)
        let after = simulated(tx, change: change, rows: rows)
        let ids = relevantIOUs(tx, before: before, after: after)
        var overflowBefore = 0.0, overflowAfter = 0.0
        var out: [RowEffect] = []
        for id in ids {
            guard let b = before.entry(id) else { continue }
            let a = after.entry(id) ?? b
            overflowBefore += max(0, b.repaidMinor - b.originalMinor)
            overflowAfter += max(0, a.repaidMinor - a.originalMinor)
            let settledBefore = b.origin.settledAt != nil || b.remainingMinor == 0
            out.append(RowEffect(iouID: id, who: who(b), direction: b.direction, currency: b.code,
                                 original: BankKit.fromMinor(b.originalMinor, b.code),
                                 leftBefore: BankKit.fromMinor(b.remainingMinor, b.code),
                                 leftAfter: BankKit.fromMinor(a.remainingMinor, b.code),
                                 settledBefore: settledBefore, settledAfter: a.remainingMinor == 0))
        }
        if overflowAfter > overflowBefore { throw Refusal.overpaid }
        return out
    }

    /// 这一笔还款最多能改成多少（= 它现在的数 + 它分到的那几张欠条还剩的）。没分到任何欠条（单记的一张还款）= nil（不设上限）。
    @MainActor
    static func repaymentMax(_ tx: Transaction, context: ModelContext) -> Double? {
        guard tx.kind == .loanRepay else { return nil }
        let rows = ledgerRows(context: context)
        let book = ledger(of: rows)
        let ids = relevantIOUs(tx, before: book, after: book)
        guard !ids.isEmpty else { return nil }
        let c = code(tx.currencyCode)
        let room = ids.compactMap { book.entry($0)?.remainingMinor }.reduce(0, +)
        return BankKit.fromMinor(abs(BankKit.minor(tx.amount, c)) + room, c)
    }

    /// 写完之后调（还没 save）：把这一笔还款相关的欠条的结清对上账 —— 还剩 0 没盖的盖上（欠条 + 分到它的还款行），
    /// 盖着却又欠着的摘掉（欠条 + 分到它、而它分到的欠条里有挂着的还款行）。
    /// `deletedID` = 刚删掉的那一行（删的时候算账要把它排除）；`relevant` = 预演时认下的那几张欠条。
    /// 返回被改的行与改之前的样子（调用方记进同一条回执的撤销载荷；`skip` 那一行除外 —— 调用方自己拍过它）。
    @MainActor
    static func resettle(relevant: [UUID], deletedID: UUID?, skip: UUID?, context: ModelContext,
                         now: Date) -> [(tx: Transaction, before: TransactionSnapshot)] {
        guard !relevant.isEmpty else { return [] }
        let rows = ledgerRows(context: context).filter { $0.id != deletedID && $0.modelContext != nil }
        let book = ledger(of: rows)
        var patched: [(tx: Transaction, before: TransactionSnapshot)] = []
        func touch(_ tx: Transaction, _ settledAt: Date?) {
            guard tx.settledAt != settledAt else { return }
            if tx.id != skip, !patched.contains(where: { $0.tx.id == tx.id }) { patched.append((tx, TransactionSnapshot(tx))) }
            tx.settledAt = settledAt
        }
        // ① 欠条本身。
        var touchedRows: [Transaction] = []
        for id in relevant {
            guard let e = book.entry(id) else { continue }
            if e.remainingMinor == 0, e.origin.settledAt == nil { touch(e.origin, now) }
            if e.remainingMinor > 0, e.origin.settledAt != nil { touch(e.origin, nil) }
            for (row, _) in e.allocations where !touchedRows.contains(where: { $0.id == row.id }) { touchedRows.append(row) }
        }
        // ② 分到它们上面的还款行：分到的欠条全都结清了才盖，有一张挂着就摘。
        for row in touchedRows {
            let origins = (book.originsOf[row.id] ?? []).compactMap { book.entry($0)?.origin }
            guard !origins.isEmpty else { continue }
            let allSettled = origins.allSatisfy { $0.settledAt != nil }
            if allSettled, row.settledAt == nil { touch(row, now) }
            if !allSettled, row.settledAt != nil { touch(row, nil) }
        }
        return patched
    }

    /// 预演时认下的欠条 id（`repaymentEffects` 的那几张；`resettle` 要同一份）。
    @MainActor
    static func repaymentIOUs(_ tx: Transaction, change: RowChange, context: ModelContext) -> [UUID] {
        guard tx.kind == .loanRepay else { return [] }
        let rows = ledgerRows(context: context)
        return relevantIOUs(tx, before: ledger(of: rows), after: simulated(tx, change: change, rows: rows))
    }

    // MARK: - 内部

    /// 照这一下改完之后的账（临时改这一行的金额 / 日子 → 现算 → 改回去；删 = 把它排除）。
    @MainActor
    private static func simulated(_ tx: Transaction, change: RowChange, rows: [Transaction]) -> Ledger {
        switch change {
        case .delete:
            return ledger(of: rows.filter { $0.id != tx.id })
        case .amount(let value):
            let old = tx.amount
            tx.amount = old < 0 ? -abs(value) : abs(value)
            defer { tx.amount = old }
            return ledger(of: rows)
        case .date(let value):
            let old = tx.date
            tx.date = value
            defer { tx.date = old }
            return ledger(of: rows.sorted(by: chronological))
        }
    }

    /// 这一笔还款相关的欠条：挂着哪张就是哪张；没挂的 = 改前改后分到过的 + 同一个人、同币种、方向对得上的全部欠条（先借先还会挪）。
    private static func relevantIOUs(_ tx: Transaction, before: Ledger, after: Ledger) -> [UUID] {
        if let link = tx.splitSourceID, before.entry(link) != nil { return [link] }
        var ids: [UUID] = []
        for id in (before.originsOf[tx.id] ?? []) + (after.originsOf[tx.id] ?? []) where !ids.contains(id) { ids.append(id) }
        let rc = code(tx.currencyCode)
        let key = BankKit.personKey(tx.merchant)
        let moneyIn = tx.amount < 0
        for e in before.entries where e.kind != .claim && e.code == rc && BankKit.personKey(e.origin.merchant) == key
            && (e.origin.amount > 0) == moneyIn && !ids.contains(e.origin.id) {
            ids.append(e.origin.id)
        }
        return ids
    }
}
