//
//  IOUEngine+OwedShare.swift
//  finance · v7 第三轮 · 单元 S3：别人付的那一面 —— 记上之后换付钱的人 / 改怎么分（稿图 119–121，UI-SPEC §3.20，RULINGS F8-41）
//
//  「别人付的」一次记两样（N3 `createAA` 别人付的那一支 / `createOwedShare`）：店里我的那份（`splitTag = shared`）+ 钱庄一张
//  我欠付钱那人的欠条（`loanOut` 负数、商户 = 付钱的人、`splitSourceID` = 我那份的 id）。这里是它**记上之后**的读和两种写：
//  · `owedShare(of:)`：这张小票现在是不是「别人付的」、谁付的、一共多少几个人、欠条还过没有（纯读）；
//  · `changePayer`：换付钱的人 = 欠条换到那个人名下（店里那张、账本那格、电力都不动）；选「我」= 欠条删掉 ——
//    写了一共的，另外几份变成别人欠我（19 那种：一人一张 `loanOut` 正数）；没写一共的，就是一张普通的小票（摘掉共享标）；
//  · `changeSplit`：改一共 / 人数 / 我的那份 = 店里那张的金额、欠条的金额一起变（账本那格、电力是现算的，跟着变）；章不动。
//  · `changeMine`（第三轮 S5，RULINGS F9-64）：只改我的那份（小票页 60、聊天里「把那张改成 23」）= 店里那张和欠条一起改成同一个数；
//    写了一共的，一共和人数不动（我的那份成了自己填的数），比一共还大 ⇒ 分不开（`Refusal.invalidShare`）。
//  三种写各记**一条**能撤销的回执（载荷只有写回整行 / 删新行 / 放回旧行三种，`HistoryEngine.undo` 现成的执行器）。
//  欠条已经还过钱（钱庄账上有还款分到它，或盖了结清）：
//  · 换人一律拒（`OwedShareRefusal.repaid`）—— 先撤销那次还款（稿图 120：「欠条已经还过一部分的，先撤销那次还款才能换人」）；
//  · 改欠条金额（`changeSplit` / `changeMine`）照 F9-64：还过一部分时新的数不小于已还就照写、「还剩」跟着变，正好等于已还 = 就此还清
//    （照 `editIOU` 盖结清），比已还的小才拒（`OwedShareRefusal.belowRepaid`）；判据只在 `OwedDebtVerdict` 一处。
//    已经还清的（新稿 139，UI-SPEC §3.20「欠条还过钱之后」）：改大 = 多的算还欠着，欠条和那几笔还款一起摘掉结清、重新挂起来；
//    不能比已还的小。只盖了结清、账上没有还款分到它的（批量「结清」）说不出已还多少，照旧拒（`.repaid`）。
//
//  「一共 / 几个人」记在哪：别人付的时，这两样从行上算不回来（我付的 = 我的那份 + 各张欠条、张数 + 1；别人付的只有我的那份）。
//  记在我那份小票的两格里：`Transaction.splitTotal` / `splitPeople`（S3 加的两个可选格，同有同无；读写只走 `OwedShareFacts`）。
//  两格随撤销快照（`TransactionSnapshot`）与 JSON 备份走；CSV 不带。两格都是 nil（只知道我的那份）= 没有一共和人数；
//  我付的 AA 不写这两格（从行上算）。
//

import Foundation
import SwiftData

/// 别人付的 AA 上那句交代：一共多少、几个人（含我）。库里是我那份小票上的两格 `Transaction.splitTotal` / `splitPeople`；
/// 这两格的读、写、校验只在这里（一处定义）。
struct OwedShareFacts: Equatable, Sendable {
    var total: Double
    var people: Int

    /// 像样的一句交代：一共有限且 > 0（写入口的上限 1e12 之内）、人数在 2…`AASplit.maxPeople`。
    static func isValid(total: Double, people: Int) -> Bool {
        total.isFinite && total > 0 && total < 1e12 && (2...AASplit.maxPeople).contains(people)
    }

    /// 两格 → 值：缺一格 / 数不像样 = nil（两格同有同无）。
    init?(total: Double?, people: Int?) {
        guard let total, let people, Self.isValid(total: total, people: people) else { return nil }
        self.total = total
        self.people = people
    }

    init(total: Double, people: Int) {
        self.total = total
        self.people = people
    }

    /// 读一张小票上的那两格。
    init?(_ tx: Transaction) { self.init(total: tx.splitTotal, people: tx.splitPeople) }

    /// 写回一张小票（nil = 两格都清掉）。不像样的值不写（两格都清掉）。
    static func write(_ facts: OwedShareFacts?, to tx: Transaction) {
        let ok = normalized(total: facts?.total, people: facts?.people)
        tx.splitTotal = ok.total
        tx.splitPeople = ok.people
    }

    /// 备份 / 导入进来的两格归一：像样就原样留着，缺一格或坏值（NaN、负数、人数不在范围里）两格都折成 nil。
    static func normalized(total: Double?, people: Int?) -> (total: Double?, people: Int?) {
        guard let f = OwedShareFacts(total: total, people: people) else { return (nil, nil) }
        return (f.total, f.people)
    }
}

/// 一张「别人付的」小票现在的样子（纯读；`IOUEngine.owedShare(of:)`）。
struct OwedShare {
    /// 店里我的那份。
    let receipt: Transaction
    /// 钱庄那张我欠付钱那人的欠条。
    let debt: Transaction
    let currency: String
    /// 付钱的人（欠条上的名字）。
    var payer: String { debt.merchant }
    /// 我的那份（正数）。
    let mine: Double
    /// 欠条原额（正数）。
    let owed: Double
    /// 一共 / 几个人；nil = 只知道我的那份。
    let facts: OwedShareFacts?
    /// 欠条上已经还了多少（正数）。
    let repaid: Double
    let settled: Bool

    /// 欠条一笔都没还过：能换人。
    var untouched: Bool { repaid == 0 && !settled }

    /// 单子上「已经还过多少」：没还过 = 0；盖了结清而账上没有还款行的按原额算（一样先撤销才能改）。
    var repaidShown: Double { untouched ? 0 : (repaid > 0 ? repaid : owed) }

    /// 写了一共、且我的那份正好是平分出来的那一份（零头归付钱的人）。
    var isEven: Bool {
        guard let facts else { return false }
        let even = AASplit.myShare(total: facts.total, n: facts.people, code: currency, payerIsMe: false)
        return BankKit.minor(even, currency) == BankKit.minor(mine, currency)
    }

    /// 我的那份改成 `newMine` 时，欠条那一头怎么样（F9-64）。
    func verdict(newMine: Double) -> OwedDebtVerdict {
        OwedDebtVerdict.of(owed: owed, repaid: repaid, settled: settled, newMine: newMine, currency: currency)
    }
}

/// 别人付的小票改「我的那份」时，欠条那一头怎么样（第三轮 S5，RULINGS F9-64：「我的那份」改成多少，欠条就改成多少；
/// 欠条还过一部分时，新的数不小于已还就让改、「还剩」跟着变，比已还的小才拦住）。
/// 判据只有这一处：`changeSplit` / `changeMine` 写之前、121 / 60 的单子、聊天的确认小票都读它。
enum OwedDebtVerdict: Equatable {
    /// 欠条的数不变（只补 / 改一共和人数）。
    case unchanged
    /// 欠条没还过：照改。
    case free
    /// 还过一部分、新的数比已还的大：照改，「还剩」从 `before` 变成 `after`。
    case remaining(before: Double, after: Double)
    /// 新的数正好等于已还：改完这张欠条就还清了（照 `editIOU` 盖结清，不留一张还剩 0 还挂着的）。
    case settles
    /// 新的数比已还的小：拦住。
    case belowRepaid
    /// 欠条已经结清、新的数比已还的大：多的算还欠着 —— 欠条重新挂起来，「还剩」= `after`（新稿 139，UI-SPEC §3.20「欠条还过钱之后」）。
    case reopens(after: Double)
    /// 盖了结清、账上却没有一笔还款分到它（批量「结清」只盖标记、不记还款）：说不出「已经还了多少」，照旧拦住、先撤销那次结清。
    case settled

    /// 能不能写。
    var allowed: Bool {
        switch self {
        case .belowRepaid, .settled: return false
        case .unchanged, .free, .remaining, .settles, .reopens: return true
        }
    }

    /// `owed` = 欠条现在的数，`repaid` = 已经还了多少（正数），`newMine` = 改成的我的那份（= 欠条的新数）。都在最小单位上比。
    static func of(owed: Double, repaid: Double, settled: Bool, newMine: Double, currency c: String) -> OwedDebtVerdict {
        let newMinor = BankKit.minor(newMine, c)
        let owedMinor = BankKit.minor(owed, c)
        guard newMinor != owedMinor else { return .unchanged }
        let repaidMinor = BankKit.minor(repaid, c)
        if settled {
            guard repaidMinor > 0 else { return .settled }
            if newMinor < repaidMinor { return .belowRepaid }
            if newMinor == repaidMinor { return .unchanged }      // 还清的欠条改回已还的数：还是还清
            return .reopens(after: BankKit.fromMinor(newMinor - repaidMinor, c))
        }
        guard repaidMinor > 0 else { return .free }
        if newMinor < repaidMinor { return .belowRepaid }
        if newMinor == repaidMinor { return .settles }
        return .remaining(before: BankKit.fromMinor(max(0, owedMinor - repaidMinor), c),
                          after: BankKit.fromMinor(newMinor - repaidMinor, c))
    }
}

/// 换人 / 改怎么分 / 改金额写不下去的原因。
enum OwedShareRefusal: Error, Equatable {
    /// 这张不是「别人付的」（不是 AA、欠条不是一张我欠的）。
    case notOwedShare
    /// 欠条已经还过 `amount`（或盖了结清）：先撤销那次还款（换人；改金额时欠条已经结清的）。
    case repaid(amount: Double, currency: String)
    /// 欠条已经还过 `repaid`，新的数比它小（F9-64）。
    case belowRepaid(repaid: Double, currency: String)
    /// 换的还是原来那个人 / 分法和原来一样 / 金额和原来一样。
    case unchanged
    /// 没写名字。
    case missingPayer
}

/// 换成谁付的。
enum OwedSharePayer: Equatable, Sendable {
    case me
    case other(String)
}

extension IOUEngine {

    // MARK: - 读

    /// 这张小票是不是「别人付的」：店里的 AA 小票（正数）、指回它的欠条正好一张、方向是我欠。不是 = nil。
    static func owedShare(of receiptID: UUID, context: ModelContext) -> OwedShare? {
        guard let tx = BankKit.transaction(receiptID, context: context) else { return nil }
        return owedShare(of: tx, context: context)
    }

    static func owedShare(of tx: Transaction, context: ModelContext) -> OwedShare? {
        guard tx.isAA, LedgerEntryKind.normalized(tx.entryKind) == nil, tx.amount > 0 else { return nil }
        let debts = splitDebts(of: tx.id, context: context)
        guard debts.count == 1, let debt = debts.first, debt.amount < 0 else { return nil }
        let c = code(tx.currencyCode)
        let entry = ledger(context: context).entry(debt.id)
        let owedMinor = abs(BankKit.minor(debt.amount, c))
        let repaidMinor = min(entry?.repaidMinor ?? 0, owedMinor)
        var facts = OwedShareFacts(tx)
        if let f = facts, BankKit.minor(f.total, c) < BankKit.minor(tx.amount, c) { facts = nil }   // 一共比我的那份还少：当没写
        return OwedShare(receipt: tx, debt: debt, currency: c,
                         mine: BankKit.fromMinor(abs(BankKit.minor(tx.amount, c)), c),
                         owed: BankKit.fromMinor(owedMinor, c), facts: facts,
                         repaid: BankKit.fromMinor(repaidMinor, c),
                         settled: debt.settledAt != nil || !(entry?.isOpen ?? true))
    }

    // MARK: - 写：换付钱的人（120）

    /// 换付钱的人。`.other(名字)`：欠条换到那个人名下（他名下已经有的欠条各算各的，不合并、不相抵）；
    /// `.me`：欠条删掉 —— 写了一共的，另外几份变成别人欠我（原来付钱的那位排第一张，其余「第 3 位」…）；没写一共的摘掉共享标。
    /// 一条回执（「换了谁付的 …」），撤销 = 原样回去。还过钱的欠条拒（`OwedShareRefusal.repaid`）。
    @discardableResult
    static func changePayer(of receiptID: UUID, to target: OwedSharePayer, context: ModelContext,
                            actor: ChangeActor = .me, now: Date = StreetClock.now()) throws -> ChangeRecord {
        guard let share = owedShare(of: receiptID, context: context) else { throw OwedShareRefusal.notOwedShare }
        guard share.untouched else { throw OwedShareRefusal.repaid(amount: share.repaid, currency: share.currency) }
        let mine = share.receipt
        let debt = share.debt
        let c = share.currency
        let old = share.payer
        let money = BankKit.money(share.owed, c)

        switch target {
        case .other(let raw):
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw OwedShareRefusal.missingPayer }
            guard BankKit.personKey(name) != BankKit.personKey(old) else { throw OwedShareRefusal.unchanged }
            let before = TransactionSnapshot(debt)
            debt.merchant = name
            do {
                return try BankKit.commit(kind: .editIOU, actor: actor,
                                          title: (zh: "换了谁付的 \(mine.merchant) \(old) → \(name)",
                                                  en: "Payer changed: \(mine.merchant) \(old) → \(name)"),
                                          detail: (zh: "欠条 \(money) 换到\(name)名下", en: "the \(money) IOU moved to \(name)"),
                                          patched: [debt], undo: [.patchTransaction(before: before)],
                                          entityIDs: [mine.id], context: context)
            } catch {
                before.apply(to: debt)
                throw error
            }

        case .me:
            let mineBefore = TransactionSnapshot(mine)
            let debtBefore = TransactionSnapshot(debt)
            let debtID = debt.id
            var created: [Transaction] = []
            var detail: (zh: String, en: String)
            if let facts = share.facts {
                // 我的那份不动（店里那张不变）；剩下的平分给另外几位，零头一分一分给排前面的（`aaShares` 自定我的那份那一支）。
                let input = AASplitInput(total: facts.total, currencyCode: c, people: facts.people, mine: share.mine,
                                         payerIsMe: true, shopName: mine.category, merchant: mine.merchant, date: mine.date)
                let shares = try aaShares(input)
                let note = L("\(mine.merchant) · \(facts.people) 人 AA", "\(mine.merchant) · split \(facts.people) ways")
                let manager = TransactionManager(context: context)
                do {
                    for (i, amount) in shares.others.enumerated() {
                        let who = i == 0 ? old : aaPlaceholderName(i + 2)
                        created.append(try manager.insertBankRow(
                            .init(amount: amount, currency: c, merchant: who, date: mine.date,
                                  category: DefaultShops.bankCategoryName, note: note, entryKind: .loanOut,
                                  splitSourceID: mine.id, source: mine.source ?? ReceiptSource.manual), now: now))
                    }
                } catch {
                    for tx in created { context.delete(tx) }
                    throw error
                }
                OwedShareFacts.write(nil, to: mine)   // 我付的：一共 / 人数从行上算得回来，不另记
                let owedToMe = BankKit.money(BankKit.sum(shares.others, c), c)
                detail = (zh: "欠\(old) \(money) 的欠条删了 · 另外 \(created.count) 份成了别人欠我 \(owedToMe)",
                          en: "the \(money) IOU to \(old) is gone · the other \(created.count) now owe me \(owedToMe)")
            } else {
                mine.splitTag = nil         // 没写一共：就是一张普通的小票
                detail = (zh: "欠\(old) \(money) 的欠条删了 · 成了一张普通的小票",
                          en: "the \(money) IOU to \(old) is gone · now a plain receipt")
            }
            context.delete(debt)
            let undo: [UndoOp] = [.restoreTransaction(debtBefore)] + created.map { .deleteTransaction(id: $0.id) }
                + [.patchTransaction(before: mineBefore)]
            do {
                return try BankKit.commit(kind: .editIOU, actor: actor,
                                          title: (zh: "换了谁付的 \(mine.merchant) \(old) → 我",
                                                  en: "Payer changed: \(mine.merchant) \(old) → me"),
                                          detail: detail, written: created, patched: [mine], deleted: [debtID],
                                          undo: undo, context: context)
            } catch {
                context.rollback()
                throw error
            }
        }
    }

    // MARK: - 写：改怎么分（121）/ 补上一共和人数（117 记上之后）

    /// 改一共 / 人数 / 我的那份。`mine == nil` = 平分（我的那份 = 基数，零头归付钱的人，同 `createAA` 别人付的那一支）；
    /// 给了 `mine` = 留这个数（「我的那份自己填」、118「留我说的」）。
    /// 我的那份变了：店里那张和欠条一起改（章不动）；没变：只把一共和人数记上（小票上多印一句，记的不变）。
    /// 欠条那一头照 `OwedDebtVerdict`（S5 · F9-64）：还过一部分时新的数不小于已还照写（正好等于 = 就此还清），比已还的小 ⇒
    /// `OwedShareRefusal.belowRepaid`；欠条已经结清 ⇒ `.repaid`。和原来一模一样 ⇒ `OwedShareRefusal.unchanged`。
    @discardableResult
    static func changeSplit(of receiptID: UUID, total: Double, people: Int, mine custom: Double? = nil,
                            context: ModelContext, actor: ChangeActor = .me, now: Date = StreetClock.now()) throws -> ChangeRecord {
        guard let share = owedShare(of: receiptID, context: context) else { throw OwedShareRefusal.notOwedShare }
        let mine = share.receipt
        let debt = share.debt
        let c = share.currency
        let input = AASplitInput(total: total, currencyCode: c, people: people, mine: custom, payerIsMe: false,
                                 payerName: share.payer, shopName: mine.category, merchant: mine.merchant, date: mine.date)
        let newMine = try aaShares(input).mine
        let facts = OwedShareFacts(total: BankKit.fromMinor(BankKit.minor(total, c), c), people: people)
        let amountChanged = BankKit.minor(newMine, c) != BankKit.minor(share.mine, c)
        let sameFacts = share.facts.map { $0.people == facts.people && BankKit.minor($0.total, c) == BankKit.minor(facts.total, c) } ?? false
        guard amountChanged || !sameFacts else { throw OwedShareRefusal.unchanged }
        let verdict = amountChanged ? share.verdict(newMine: newMine) : .unchanged
        try refuse(verdict, share)
        let repayments = amountChanged ? repaymentRows(of: debt, context: context) : []

        let mineBefore = TransactionSnapshot(mine)
        let debtBefore = TransactionSnapshot(debt)
        mine.amount = newMine
        OwedShareFacts.write(facts, to: mine)
        let newNote = Self.debtNote(debt.note, people: people)
        let debtChanged = amountChanged || newNote != debt.note
        let settledRows = amountChanged ? writeDebtAmount(debt, newMine: newMine, verdict: verdict, repayments: repayments, now: now) : []
        debt.note = newNote

        let oldMoney = BankKit.money(share.mine, c)
        let newMoney = BankKit.money(newMine, c)
        let totalMoney = BankKit.money(facts.total, c)
        let tail = repaidSuffix(verdict, currency: c)
        let title: (zh: String, en: String) = amountChanged
            ? (zh: "改了怎么分 \(mine.merchant) \(oldMoney) → \(newMoney)", en: "Split changed: \(mine.merchant) \(oldMoney) → \(newMoney)")
            : (zh: "补上了一共和人数 \(mine.merchant) \(oldMoney)", en: "Total and people added: \(mine.merchant) \(oldMoney)")
        let detail: (zh: String, en: String) = amountChanged
            ? (zh: "一共 \(totalMoney) · \(people) 人 · 欠\(share.payer) \(oldMoney) → \(newMoney)" + tail.zh,
               en: "\(totalMoney) in all · \(people) people · owe \(share.payer) \(oldMoney) → \(newMoney)" + tail.en)
            : (zh: "一共 \(totalMoney) · \(people) 人 · 记的不变", en: "\(totalMoney) in all · \(people) people · nothing else changed")
        var patched = [mine]
        var undo: [UndoOp] = [.patchTransaction(before: mineBefore)]
        if debtChanged {
            patched.append(debt)
            undo.append(.patchTransaction(before: debtBefore))
        }
        patched += settledRows.map(\.row)
        undo += settledRows.map { .patchTransaction(before: $0.before) }
        do {
            return try BankKit.commit(kind: amountChanged ? .editAmount : .editNote, actor: actor, title: title, detail: detail,
                                      patched: patched, undo: undo, context: context)
        } catch {
            mineBefore.apply(to: mine)
            debtBefore.apply(to: debt)
            for r in settledRows { r.before.apply(to: r.row) }
            throw error
        }
    }

    // MARK: - 写：改我的那份（60 / 聊天里改金额，第三轮 S5 · RULINGS F9-64）

    /// 只改我的那份：店里那张和欠条一起改成 `amount`（章不动；账本那格、电力是现算的，跟着变）。
    /// 写了一共的：一共和人数不动，我的那份成了自己填的数；比一共还大 ⇒ 分不开（`Refusal.invalidShare`，同 `aaShares` 别人付的那一支的口径）。
    /// 欠条那一头照 `OwedDebtVerdict`：比已还的小 ⇒ `.belowRepaid`；已经结清 ⇒ `.repaid`；正好等于已还 ⇒ 改完就还清（盖结清）。
    /// 和原来一样 ⇒ `.unchanged`。一条回执（`editAmount`，标题同 60 的「改金额 …」，小字说欠条怎么变），撤销两样一起回去。
    @discardableResult
    static func changeMine(of receiptID: UUID, to amount: Double, context: ModelContext,
                           actor: ChangeActor = .me, now: Date = StreetClock.now()) throws -> ChangeRecord {
        guard let share = owedShare(of: receiptID, context: context) else { throw OwedShareRefusal.notOwedShare }
        if let refusal = mineChangeRefusal(share, to: amount) { throw refusal }
        let c = share.currency
        let newMine = BankKit.fromMinor(BankKit.minor(amount, c), c)
        let verdict = share.verdict(newMine: newMine)

        let mine = share.receipt
        let debt = share.debt
        let repayments = repaymentRows(of: debt, context: context)
        let mineBefore = TransactionSnapshot(mine)
        let debtBefore = TransactionSnapshot(debt)
        mine.amount = newMine
        let settledRows = writeDebtAmount(debt, newMine: newMine, verdict: verdict, repayments: repayments, now: now)

        let old = BankKit.money(share.mine, c)
        let new = BankKit.money(newMine, c)
        let owedOld = BankKit.money(share.owed, c)
        var detail = (zh: "欠\(share.payer) \(owedOld) → \(new)", en: "owe \(share.payer) \(owedOld) → \(new)")
        if let facts = share.facts {
            let t = BankKit.money(facts.total, c)
            detail = (zh: "一共 \(t) · \(facts.people) 人 · " + detail.zh, en: "\(t) in all · \(facts.people) people · " + detail.en)
        }
        let tail = repaidSuffix(verdict, currency: c)
        let undo: [UndoOp] = [.patchTransaction(before: mineBefore), .patchTransaction(before: debtBefore)]
            + settledRows.map { .patchTransaction(before: $0.before) }
        do {
            return try BankKit.commit(kind: .editAmount, actor: actor,
                                      title: (zh: "改金额 \(mine.merchant) \(old) → \(new)", en: "Amount: \(mine.merchant) \(old) → \(new)"),
                                      detail: (zh: detail.zh + tail.zh, en: detail.en + tail.en),
                                      patched: [mine, debt] + settledRows.map(\.row), undo: undo, context: context)
        } catch {
            mineBefore.apply(to: mine)
            debtBefore.apply(to: debt)
            for r in settledRows { r.before.apply(to: r.row) }
            throw error
        }
    }

    /// 我的那份改成 `amount` 写不写得下去（纯读；`changeMine` 写之前就是这一道，60 的钮、聊天的两条路摆卡之前也问它）：nil = 能写。
    /// 不像样的数 ⇒ `LedgerIntentError.invalidAmount`；和原来一样 ⇒ `.unchanged`；写了一共、比一共大 ⇒ `Refusal.invalidShare`（分不开）；
    /// 欠条那一头照 `OwedDebtVerdict`：比已还的小 ⇒ `.belowRepaid`，已经结清 ⇒ `.repaid`。
    static func mineChangeRefusal(_ share: OwedShare, to amount: Double) -> Error? {
        let c = share.currency
        guard amount.isFinite, amount > 0, amount < 1e12, BankKit.minor(amount, c) > 0 else { return LedgerIntentError.invalidAmount }
        let newMinor = BankKit.minor(amount, c)
        guard newMinor != BankKit.minor(share.mine, c) else { return OwedShareRefusal.unchanged }
        if let facts = share.facts, newMinor > BankKit.minor(facts.total, c) { return Refusal.invalidShare }
        switch share.verdict(newMine: BankKit.fromMinor(newMinor, c)) {
        case .belowRepaid: return OwedShareRefusal.belowRepaid(repaid: share.repaid, currency: c)
        case .settled: return OwedShareRefusal.repaid(amount: share.repaid, currency: c)
        case .unchanged, .free, .remaining, .settles, .reopens: return nil
        }
    }

    // MARK: - 欠条那一头（changeSplit / changeMine 共用）

    /// 欠条那一头不让写的两种：比已还的小、已经结清。
    private static func refuse(_ verdict: OwedDebtVerdict, _ share: OwedShare) throws {
        switch verdict {
        case .belowRepaid: throw OwedShareRefusal.belowRepaid(repaid: share.repaid, currency: share.currency)
        case .settled: throw OwedShareRefusal.repaid(amount: share.repaid, currency: share.currency)
        case .unchanged, .free, .remaining, .settles, .reopens: return
        }
    }

    /// 分到这张欠条上的还款行（改之前取：还清时要一起盖结清）。
    private static func repaymentRows(of debt: Transaction, context: ModelContext) -> [Transaction] {
        ledger(context: context).entry(debt.id)?.allocations.map(\.row) ?? []
    }

    /// 欠条改成 `newMine`（`verdict` 已经判过能写）：金额跟着改；正好等于已还 ⇒ 欠条和分到它上面的还款一起盖结清
    /// （照 `editIOU` 的写法）；还清了的改大 ⇒ 欠条和那几笔还款一起摘掉结清（重新挂起来，还剩 = 新的数 − 已还；新稿 139）。
    /// 欠条改之前的样子由调用方拍好；返回另外改到的还款行和它们改之前的样子（撤销用）。
    private static func writeDebtAmount(_ debt: Transaction, newMine: Double, verdict: OwedDebtVerdict,
                                        repayments: [Transaction], now: Date) -> [(row: Transaction, before: TransactionSnapshot)] {
        debt.amount = -newMine
        var out: [(row: Transaction, before: TransactionSnapshot)] = []
        switch verdict {
        case .settles:
            if debt.settledAt == nil { debt.settledAt = now }
            for tx in repayments where tx.settledAt == nil && !out.contains(where: { $0.row.id == tx.id }) {
                out.append((tx, TransactionSnapshot(tx)))
                tx.settledAt = now
            }
        case .reopens:
            debt.settledAt = nil
            for tx in repayments where tx.settledAt != nil && !out.contains(where: { $0.row.id == tx.id }) {
                out.append((tx, TransactionSnapshot(tx)))
                tx.settledAt = nil
            }
        case .unchanged, .free, .remaining, .belowRepaid, .settled:
            break
        }
        return out
    }

    /// 回执小字的尾巴：还过一部分的「 · 还剩 £13.00」、正好还清的「 · 还清了」、还清了又改大的「 · 还剩 £6.00」；没还过的没有。
    static func repaidSuffix(_ verdict: OwedDebtVerdict, currency c: String) -> (zh: String, en: String) {
        switch verdict {
        case .remaining(_, let after), .reopens(let after):
            return (zh: " · 还剩 \(BankKit.money(after, c))", en: " · \(BankKit.money(after, c)) left")
        case .settles: return (zh: " · 还清了", en: " · settled")
        case .unchanged, .free, .belowRepaid, .settled: return (zh: "", en: "")
        }
    }

    /// 欠条备注里说人数的那一段跟着改：「Nando's · 4 人 AA」→「Nando's · 3 人 AA」、「Nando's · AA」→「Nando's · 3 人 AA」
    /// （英文 "split 4 ways" / "split"）。只换引擎自己写的那一段（按「 · 」分段、整段对上才换），别的字一个不动；没有这一段 = 原样。
    static func debtNote(_ note: String?, people: Int) -> String? {
        guard let note else { return nil }
        var parts = note.components(separatedBy: " · ")
        guard let i = parts.lastIndex(where: { isPeopleSegment($0) }) else { return note }
        parts[i] = parts[i].contains("split") ? "split \(people) ways" : "\(people) 人 AA"
        return parts.joined(separator: " · ")
    }

    private static func isPeopleSegment(_ s: String) -> Bool {
        if s == "AA" || s == "split" { return true }
        return s.range(of: #"^\d+ 人 AA$"#, options: .regularExpression) != nil
            || s.range(of: #"^split \d+ ways$"#, options: .regularExpression) != nil
    }
}
