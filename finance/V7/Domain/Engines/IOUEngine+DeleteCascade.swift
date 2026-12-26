//
//  IOUEngine+DeleteCascade.swift
//  finance · v7 AI 接口批 · 补漏单元 X1：删一张 AA 小票时，它那几张欠条怎么办
//
//  用户 2026-10-01 的裁定（1.0 定下、v7 重写时漏了）：AA 支出没了，它的欠账不能留着 —— 删的时候一起删，确认面上点名（谁、多少钱）；
//  **还过钱的不删**（结清的、收了一部分的），否则还款行落单。
//
//  这里只读、只算「会带走哪几张、留下哪几张」和确认面 / 回执上那几句字；真正删的是三条写入路（同一个判据，一处定义）：
//  · `ReceiptWriter.delete`（手动 47 屏、聊天里 `propose_receipt_edit` 的删除）；
//  · 掌柜老路 `KeeperEngine.applySingle(.deleteOne)`（把 1.0 那份「没盖结清就删」的名单换成这里的 `removedIDs`）。
//
//  判据：欠条 = 指回这张小票的借贷行（1.0 `TransactionManager.splitDebts(of:)`：`loanOut` 且 `splitSourceID` = 小票 id，
//  我付的 = 别人欠我、别人付的 = 我欠付钱的那人，两种都算）；**留下** = 盖了结清，或钱庄账上（`IOUEngine.ledger`）
//  有任何一笔还款分到它（挂着它的、按人先借先还分过来的都算）；其余带走。
//  非 AA 的小票没有欠条 ⇒ 空，三条路的行为与改动前一个字不变。
//

import Foundation
import SwiftData

/// 删一张小票时它的 AA 欠条：带走哪几张、留下哪几张（都按 `splitDebts(of:)` 的次序：记下的先后、再按 id）。
struct SplitDebtCascade: Equatable {

    struct Debt: Equatable {
        let id: UUID
        /// 对方（欠条上的商户 = 人名）。
        let who: String
        /// 别人欠我（我付的那种 AA）/ 我欠别人（别人付的那种）。
        let direction: IOURow.Direction
        /// 欠条原额（正数）。
        let amount: Double
        let currency: String
        /// 已经还了多少（正数；留下的才可能 > 0）。
        let repaid: Double
        let settled: Bool
    }

    /// 一起删的（一笔还款都没有）。
    var removed: [Debt] = []
    /// 留着的（还过钱：结清的、收了一部分的）。
    var kept: [Debt] = []

    var isEmpty: Bool { removed.isEmpty && kept.isEmpty }
    var removedIDs: [UUID] { removed.map(\.id) }

    /// 一行最多点几个名（AA 最多 50 人；再多的写「另 N 张」，免得一行撑满整张单子）。
    static let maxNamed = 4

    // MARK: 确认面上的字（47 的后果单子、聊天里的删除确认小票、掌柜老路的确认小票，三处同一份）

    /// 0–2 行：带走的那一行（谁、各多少钱）+ 留下的那一行（谁、为什么留）。没有欠条 = 空（版式与改动前一样）。
    func lines(lang: String = AppLanguage.current) -> [(k: String, v: String)] {
        var out: [(k: String, v: String)] = []
        if !removed.isEmpty {
            let named = Self.capped(removed.map { Self.debtText($0, lang: lang) }, lang: lang)
            out.append((L("欠条", "IOUs", lang),
                        L("一起删 \(removed.count) 张 · \(named)",
                          "\(removed.count) deleted too · \(named)", lang)))
        }
        if !kept.isEmpty {
            let names = Self.capped(kept.map(\.who), lang: lang)
            out.append((L("还过的", "Paid back", lang),
                        L("\(names) 已经还过，留着",
                          kept.count == 1 ? "\(names) already paid back, so it stays" : "\(names) already paid back, so they stay", lang)))
        }
        return out
    }

    /// 回执小字的尾巴（「 · 连同 2 张欠条」）；一张都没带走 = nil。
    var recordSuffix: (zh: String, en: String)? {
        guard !removed.isEmpty else { return nil }
        let n = removed.count
        return (zh: " · 连同 \(n) 张欠条", en: n == 1 ? " · with 1 IOU" : " · with \(n) IOUs")
    }

    /// 「阿明 £24.00」；我欠别人的写「欠阿明 £24.00」/ "owe Ming £24.00"。
    static func debtText(_ d: Debt, lang: String) -> String {
        let money = STMoney.exact(d.amount, d.currency)
        switch d.direction {
        case .owedToMe: return "\(d.who) \(money)"
        case .iOwe: return L("欠\(d.who) \(money)", "owe \(d.who) \(money)", lang)
        }
    }

    /// 顿号 / 逗号连起来；超过 `maxNamed` 个：前 `maxNamed − 1` 个 +「另 N 张」。
    static func capped(_ parts: [String], lang: String) -> String {
        let sep = L("、", ", ", lang)
        guard parts.count > maxNamed else { return parts.joined(separator: sep) }
        let shown = parts.prefix(maxNamed - 1).joined(separator: sep)
        let rest = parts.count - (maxNamed - 1)
        return shown + sep + L("另 \(rest) 张", "\(rest) more", lang)
    }
}

extension IOUEngine {

    /// 删掉 `receiptID` 这张小票时它的 AA 欠条怎么办（纯读，见文件头的判据）。不是 AA / 没有欠条 = 空。
    static func deleteCascade(of receiptID: UUID, context: ModelContext) -> SplitDebtCascade {
        let debts = splitDebts(of: receiptID, context: context)
        guard !debts.isEmpty else { return SplitDebtCascade() }
        let book = ledger(context: context)
        var out = SplitDebtCascade()
        for debt in debts {
            let c = code(debt.currencyCode)
            let entry = book.entry(debt.id)
            let repaidMinor = entry?.repaidMinor ?? 0
            let item = SplitDebtCascade.Debt(
                id: debt.id, who: debt.merchant, direction: debt.amount > 0 ? .owedToMe : .iOwe,
                amount: BankKit.fromMinor(abs(BankKit.minor(debt.amount, c)), c), currency: c,
                repaid: BankKit.fromMinor(min(repaidMinor, abs(BankKit.minor(debt.amount, c))), c),
                settled: debt.settledAt != nil)
            if debt.settledAt != nil || !(entry?.allocations.isEmpty ?? true) {
                out.kept.append(item)
            } else {
                out.removed.append(item)
            }
        }
        return out
    }
}
