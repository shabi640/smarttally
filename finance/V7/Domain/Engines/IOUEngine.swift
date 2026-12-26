//
//  IOUEngine.swift
//  finance · v7 引擎（P1-E3，契约 §5.3）
//
//  欠条（20 / 37 / 48）：借出、借入、AA 的那几份、等报销的垫付。不算花掉、不算电力。
//
//  ## 怎么表达（沿用 1.0 的口径，读过 `IOULedger` / `IOUSettleLedger` / `ExpenseClaimLedger` 再定的）
//  · **借出** = `loanOut`、金额**正**（钱出去了），商户 = 对方名字，店 = "Bank"。
//  · **借入（我欠别人）** = `loanOut`、金额**负**（钱进来了）—— 1.0 的约定：借贷两档「都用金额符号表达方向」
//    （`IOULedger.signedPrincipal` 就是 `amount`；`LedgerKindBridge` 写侧一律落 `loanOut`）。夹具小王 −£500 就是这样种的。
//  · **还了 / 收到了** = `loanRepay`，方向同样由符号说：别人还我 = 负数（钱回来了）、我还别人 = 正数。可以部分还：
//    剩余 = 原额 − 累计。v7 写下的还款行带 `splitSourceID = 那张欠条的 id`（精确挂到那一张）；
//    没挂的还款（夹具 / 掌柜旧路写的）按「同一个人 × 同一币种 × 方向对得上」先借先还（FIFO）分给那个人的欠条。
//    全部还清那一刻欠条与它的还款行一起盖 `settledAt`（1.0 `IOULedger.Bucket.isSettled` = 全部行都带标记）。
//  · **AA** = 我的那份是普通小票（`splitTag = shared`），其余每人一张 `loanOut` 伴行（`splitSourceID = 我那份的 id`）。
//  · **报销** = 店里那张小票改成 `reimbursable`（档位挪进钱庄、店名不动，「不报了」就回店）。
//    到账（48）：全额 → 结清 + 一张绿色回款行；实收少 → 同样结清 +
//    差额一张**普通**小票回原店、日期 = 垫付那天、`source = "settlement-adjust"`（E1 不给它发章）。
//    回款行 = **1.0 C 案**（总控 11-09 拍板）：`reimbursable`、金额 = −实收、商户「公司」、店 = 原店、
//    `settledAt` 与报销那张**同一刻**（1.0 就靠这一格认回款行属于哪张报销），⛔ 不挂 `splitSourceID`（1.0 的
//    `BulkLedgerEdit` 把带这一格的行当 AA 欠账数），⛔ 不写备注（写了 E1 会多发一枚「写了一句」的章）。
//    ⇒ 1.0 的 `IOULedger` 看不见它（不是借贷档），不会多出一个「公司」桶。
//    实收的判定（超额 / 负数 / 实收 0 / 不足一个最小单位）原样用 `ExpenseClaimLedger.settlement`，⛔ 不另写一份。
//  · 屏上的「谁」：借贷 / AA = 商户（人名）；报销 = 「公司」（20 屏「公司 · 报销」，英文 "Work"）。
//
//  全部写入记回执、可撤销，并 `post(.receiptWritten / .receiptPatched / .receiptDeleted)`（BankKit.commit）。
//

import Foundation
import SwiftData

/// 钱庄里的一行（20 屏三张单子、37 屏一张欠条）。金额一律正数，方向看 `direction`。
struct IOURow: Identifiable, Hashable {

    enum Kind: String, CaseIterable, Hashable, Sendable {
        /// 借出（20 屏标「借出」）。
        case lent
        /// 借入（「借入」）。
        case borrowed
        /// AA 的一份（「AA」）。
        case split
        /// 等报销的垫付（「报销」）。
        case claim
    }

    enum Direction: String, Hashable, Sendable {
        /// 别人欠我。
        case owedToMe
        /// 我欠别人。
        case iOwe
    }

    /// 一笔还款（挂在欠条上的那一部分）。
    struct Repayment: Hashable {
        let id: UUID
        let date: Date
        /// 这笔还款分到这张欠条上的金额（正数）。
        let amount: Double
        let note: String?
    }

    /// 欠条行 = 欠条本身那张小票；「收回来的 / 还了的」行 = 那张还款小票。
    let id: UUID
    /// 欠条（原始那张）的 id。对不上任何欠条的还款 = 它自己。
    let iouID: UUID
    let kind: Kind
    let direction: Direction
    /// 屏上写的「谁」。
    let who: String
    let currency: String
    /// 欠条行：还剩多少；还款行：这一笔多少。
    let amount: Double
    /// 欠条原额。
    let original: Double
    /// 已经还了多少（不超过原额）。
    let repaid: Double
    /// 欠条行：欠条那天；还款行：还款那天。
    let date: Date
    /// 欠条那张小票的备注（「借给他的 · 说月底还」「Nando's · 4 人 AA」）。
    let note: String?
    /// 欠条那张小票的商户（报销 = 垫付的那家「Uber」）。
    let merchant: String
    /// 欠条那张小票的店（借贷 / AA = "Bank"；报销 = 原来那家店）。
    let shopName: String
    /// 挂在这张欠条上的还款（还款行 = 只有它自己那一笔），旧 → 新。
    let repayments: [Repayment]
    let settledAt: Date?
    /// AA：我那份的 id（AA 伴行才有）。
    let splitSourceID: UUID?

    /// 还剩多少（欠条原额 − 已还）。
    var remaining: Double { max(0, original - repaid) }
}

/// 20 屏黑块的一个币种。
struct IOUSummary: Hashable {
    var currency: String
    var owedToMe: Double = 0
    var owedCount: Int = 0
    var iOwe: Double = 0
    var iOweCount: Int = 0
    /// 本期收回来的（正数）。
    var received: Double = 0
    /// 本期我还掉的（正数）。
    var repaid: Double = 0
}

enum IOUEngine {

    /// 欠条引擎不监听事件（AA 那张被删时连带删欠条是删除方的事：`ReceiptWriter.delete` / 掌柜老路按 `deleteCascade` 的名单删，
    /// 记进同一条回执、撤销才能一起回来；这里偷偷跟着删，撤销就漏了它们）。
    static func install() {}

    enum Refusal: Error, Equatable {
        case notFound
        /// 这一张不是欠条（报销请走 claimPaid / claimDropped；店里的普通小票请先 markClaim）。
        case notAnIOU
        case alreadySettled
        /// 还的比欠的多。
        case overpaid
        /// AA 人数不在 2…50。
        case invalidPeople
        /// AA 分不出（每份不足一个最小单位 / 我的那份不在 0 和总额之间）。
        case invalidShare
        /// 「别人付的」没写是谁付的。
        case missingPayer
    }

    // MARK: - 账（内部）：每张欠条 + 分到它上面的还款

    struct Entry {
        let origin: Transaction
        let kind: IOURow.Kind
        let code: String
        var allocations: [(row: Transaction, minor: Double)] = []

        var originalMinor: Double { abs(BankKit.minor(origin.amount, code)) }
        var repaidMinor: Double { allocations.reduce(0) { $0 + $1.minor } }
        var remainingMinor: Double { max(0, originalMinor - repaidMinor) }
        var direction: IOURow.Direction { origin.amount > 0 ? .owedToMe : .iOwe }
        /// 还挂着：没盖结清、还有没还的。
        var isOpen: Bool { origin.settledAt == nil && remainingMinor > 0 }
    }

    struct Ledger {
        /// 欠条，按欠条日期旧 → 新。
        var entries: [Entry] = []
        /// 还款 id → 它分到的欠条 id（FIFO 可能拆到两张）。
        var originsOf: [UUID: [UUID]] = [:]
        /// 全部还款行（loanRepay）。
        var repayments: [Transaction] = []

        func entry(_ id: UUID) -> Entry? { entries.first { $0.origin.id == id } }
    }

    static func kind(of origin: Transaction) -> IOURow.Kind {
        if origin.kind == .reimbursable { return .claim }
        if origin.splitSourceID != nil { return .split }
        return origin.amount > 0 ? .lent : .borrowed
    }

    /// 把钱庄里的借贷 / 报销行折成一张张欠条（纯读）。
    static func ledger(context: ModelContext) -> Ledger {
        ledger(of: ledgerRows(context: context))
    }

    /// 同上，只看 `cutoff` 之前的行（小票日期 < cutoff）= 那一刻的账：还款按那一刻之前的分，之后的欠条、还款都不在。
    /// 「那一刻之后才盖的结清」由读的人按 `settledAt` 判（`allRows(asOf:)`）。⚠️ 纯读，写入那几条路不走这里。
    static func ledger(context: ModelContext, before cutoff: Date) -> Ledger {
        ledger(of: ledgerRows(context: context).filter { $0.date < cutoff })
    }

    /// 钱庄的借贷 / 还款 / 报销行，旧 → 新。（W11：改 / 删一笔还款要先把账预演一遍，`IOUEngine+RowEdit.swift` 也读它，去掉 private。）
    static func ledgerRows(context: ModelContext) -> [Transaction] {
        let out: String? = LedgerEntryKind.loanOut.rawValue
        let repay: String? = LedgerEntryKind.loanRepay.rawValue
        let claim: String? = LedgerEntryKind.reimbursable.rawValue
        let descriptor = FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.entryKind == out || $0.entryKind == repay || $0.entryKind == claim })
        return ((try? context.fetch(descriptor)) ?? []).sorted(by: chronological)
    }

    /// 一串借贷 / 还款 / 报销行（旧 → 新）折成一张张欠条 + 分到它们上面的还款。（W11 同上，去掉 private。）
    static func ledger(of rows: [Transaction]) -> Ledger {
        var book = Ledger()
        var claimRepayments: [Transaction] = []
        for row in rows {
            switch row.kind {
            case .loanOut? where row.amount != 0, .reimbursable? where row.amount > 0:
                book.entries.append(Entry(origin: row, kind: kind(of: row), code: code(row.currencyCode)))
            case .loanRepay?:
                book.repayments.append(row)
            case .reimbursable? where row.amount < 0:
                claimRepayments.append(row)   // 报销回款行（1.0 C 案）
            default:
                break   // 不认识的串不进账
            }
        }
        var index: [UUID: Int] = [:]
        for (i, e) in book.entries.enumerated() { index[e.origin.id] = i }

        var pending: [Transaction] = []
        for r in book.repayments {
            if let link = r.splitSourceID, let i = index[link] {
                book.entries[i].allocations.append((r, abs(BankKit.minor(r.amount, book.entries[i].code))))
                book.originsOf[r.id] = [book.entries[i].origin.id]
            } else {
                pending.append(r)
            }
        }
        // 没挂的还款：同一个人 × 同一币种 × 方向对得上的欠条里，先借先还。
        for r in pending {
            let rc = code(r.currencyCode)
            let key = BankKit.personKey(r.merchant)
            let money = r.amount < 0          // 钱回来了 ⇒ 抵「别人欠我」（原额为正）的欠条
            let candidates = book.entries.indices.filter { i in
                let e = book.entries[i]
                return e.kind != .claim && e.code == rc && BankKit.personKey(e.origin.merchant) == key
                    && (e.origin.amount > 0) == money
            }
            guard !candidates.isEmpty else { continue }
            var left = abs(BankKit.minor(r.amount, rc))
            for i in candidates where left > 0 {
                let room = book.entries[i].remainingMinor
                guard room > 0 else { continue }
                let take = min(room, left)
                book.entries[i].allocations.append((r, take))
                book.originsOf[r.id, default: []].append(book.entries[i].origin.id)
                left -= take
            }
            if left > 0, let last = candidates.last {   // 多还了：挂在最后一张上（剩余照样是 0，不变负）
                book.entries[last].allocations.append((r, left))
                if !(book.originsOf[r.id] ?? []).contains(book.entries[last].origin.id) {
                    book.originsOf[r.id, default: []].append(book.entries[last].origin.id)
                }
            }
        }
        // 报销回款行：先认「结清时刻与它同一刻」的报销（1.0 C 案的凭据，v7 claimPaid 也这么写）；
        // 对不上再按商户（1.0 的回款行商户照抄垫付行）先垫先回；都对不上就单列（屏上照样是一张「收回来的」）。
        for r in claimRepayments {
            let rc = code(r.currencyCode)
            let claims = book.entries.indices.filter { book.entries[$0].kind == .claim && book.entries[$0].code == rc }
            let sameMoment = claims.filter { r.settledAt != nil && book.entries[$0].origin.settledAt == r.settledAt }
            let sameMerchant = claims.filter {
                BankKit.personKey(book.entries[$0].origin.merchant) == BankKit.personKey(r.merchant)
            }
            let hasRoom = { (i: Int) -> Bool in book.entries[i].remainingMinor > 0 }
            let pick = sameMoment.first(where: hasRoom) ?? sameMoment.first ?? sameMerchant.first(where: hasRoom)
            if let i = pick {
                book.entries[i].allocations.append((r, abs(BankKit.minor(r.amount, rc))))
                book.originsOf[r.id] = [book.entries[i].origin.id]
            }
            book.repayments.append(r)
        }
        return book
    }

    // MARK: - 读

    /// 20 屏「别人欠我」：没结清的借出 + AA 伴行 + 报销垫付，新 → 旧。金额 = 还剩多少。
    static func owedToMe(context: ModelContext) -> [IOURow] {
        openRows(ledger(context: context), direction: .owedToMe)
    }

    /// 20 屏「我欠别人」：没还清的借入（含「别人付的」AA 欠款），新 → 旧。
    static func iOwe(context: ModelContext) -> [IOURow] {
        openRows(ledger(context: context), direction: .iOwe)
    }

    /// 20 屏「收回来的 · 本月」：本期（账期）钱回到我这儿的还款（别人还我 / 报销到账），新 → 旧。
    static func receivedThisMonth(context: ModelContext, now: Date = StreetClock.now(),
                                  billingDay: Int = StreetSettings.billingDay) -> [IOURow] {
        repaymentRows(ledger(context: context), moneyIn: true,
                      in: BankKit.periodRange(containing: now, billingDay: billingDay))
    }

    /// 20 屏黑块「还了 £200」：本期我还掉的（我还别人），新 → 旧。
    static func repaidThisMonth(context: ModelContext, now: Date = StreetClock.now(),
                                billingDay: Int = StreetSettings.billingDay) -> [IOURow] {
        repaymentRows(ledger(context: context), moneyIn: false,
                      in: BankKit.periodRange(containing: now, billingDay: billingDay))
    }

    /// 一张欠条（37 / 48 弹层）；结清了的也给（金额 = 0）。不是欠条返回 nil。
    static func row(_ id: UUID, context: ModelContext) -> IOURow? {
        let book = ledger(context: context)
        return book.entry(id).map(makeRow)
    }

    /// 账上的全部欠条（还挂着的 + 结清了的），一张欠条一行，新 → 旧：金额 = 还剩多少（结清 = 0），口径同 20 屏
    /// （`owedToMe` / `iOwe` 只给挂着的）。掌柜点名问人时要知道「这个人有过欠条、现在两清了」（「Sam 还欠我多少」→ 都结清了）。
    /// `asOf` = 那一刻的账（掌柜「上个月阿明欠我多少」「上个月还有多少没报」按那个时段末答）：欠条与还款都只看小票日期
    /// 早于 asOf 的；那一刻及以后才盖的结清不算（那时还挂着：`settledAt` 给 nil，金额 = 那一刻还剩多少）。nil = 现在。
    static func allRows(asOf: Date? = nil, context: ModelContext) -> [IOURow] {
        guard let asOf else { return ledger(context: context).entries.map(makeRow).sorted(by: newestFirst) }
        return ledger(context: context, before: asOf).entries
            .map { makeRow($0, settledBefore: asOf) }
            .sorted(by: newestFirst)
    }

    /// 一个时段里收回来的（`moneyIn`：钱回到我这儿 —— 别人还我、报销到账）/ 我还出去的还款，新 → 旧：
    /// `receivedThisMonth` / `repaidThisMonth` 的任意时段版（同一个 `repaymentRows`；掌柜「这个月收回多少」「上个月还了多少」）。
    static func repayments(moneyIn: Bool, in range: Range<Date>, context: ModelContext) -> [IOURow] {
        repaymentRows(ledger(context: context), moneyIn: moneyIn, in: range)
    }

    /// 一笔还款那一行（`id` = 还款那张小票，`loanRepay` 或报销回款行）：金额 = 这一笔，种类 / 方向 / 谁 = 它挂的那张欠条
    /// （20 屏「收回来的」一行的口径；对不上任何欠条的照 `repaymentRows` 的兜底）。不是还款 = nil。
    /// 掌柜答案下面印小票时靠它给还款那一行标「AA / 借入」。
    static func repayment(_ id: UUID, context: ModelContext) -> IOURow? {
        let book = ledger(context: context)
        guard let r = book.repayments.first(where: { $0.id == id }) else { return nil }
        return repaymentRows(book, moneyIn: r.amount < 0, in: r.date..<r.date.addingTimeInterval(1)).first { $0.id == id }
    }

    /// 欠条上出现过的人（借出 / 借入 / AA 的对方，含结清了的；⛔ 不含报销 —— 那一栏的「谁」是公司），
    /// 按折叠键去重、留最早那张欠条上的写法（欠条旧 → 新）。掌柜认问句里的人名用（`KeeperBankLexicon.people`）。
    static func people(context: ModelContext) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for entry in ledger(context: context).entries where entry.kind != .claim {
            let name = entry.origin.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(BankKit.personKey(name)).inserted else { continue }
            out.append(name)
        }
        return out
    }

    /// 20 屏黑块，一个币种一份（永不跨币种求和）。
    static func summary(currency: String, context: ModelContext, now: Date = StreetClock.now(),
                        billingDay: Int = StreetSettings.billingDay) -> IOUSummary {
        let c = code(currency)
        let book = ledger(context: context)
        let owed = openRows(book, direction: .owedToMe).filter { $0.currency == c }
        let owe = openRows(book, direction: .iOwe).filter { $0.currency == c }
        let period = BankKit.periodRange(containing: now, billingDay: billingDay)
        let received = repaymentRows(book, moneyIn: true, in: period).filter { $0.currency == c }
        let repaid = repaymentRows(book, moneyIn: false, in: period).filter { $0.currency == c }
        return IOUSummary(currency: c,
                          owedToMe: BankKit.sum(owed.map(\.amount), c), owedCount: owed.count,
                          iOwe: BankKit.sum(owe.map(\.amount), c), iOweCount: owe.count,
                          received: BankKit.sum(received.map(\.amount), c),
                          repaid: BankKit.sum(repaid.map(\.amount), c))
    }

    /// AA 那张（我那份）的伴行欠条（1.0 `TransactionManager.splitDebts(of:)`，只认借出档）。
    static func splitDebts(of mineID: UUID, context: ModelContext) -> [Transaction] {
        (try? TransactionManager(context: context).splitDebts(of: mineID)) ?? []
    }

    // MARK: - 写：记一张 / 还 / 改 / 删

    /// 20 屏右上「＋」手动记一张欠条（或掌柜「借给小李 200」「问小王借了 500」）：
    /// `.owedToMe` = 借出（loanOut 正数），`.iOwe` = 借入（loanOut 负数）。
    @discardableResult
    static func addIOU(_ direction: IOURow.Direction, who: String, amount: Double,
                       currency: String = StreetSettings.homeCurrency, date: Date? = nil, note: String? = nil,
                       context: ModelContext, actor: ChangeActor = .me,
                       now: Date = StreetClock.now()) throws -> ChangeRecord {
        guard amount.isFinite, amount != 0, abs(amount) < 1e12 else { throw LedgerIntentError.invalidAmount }
        let row = try TransactionManager(context: context).insertBankRow(
            .init(amount: direction == .owedToMe ? abs(amount) : -abs(amount), currency: currency, merchant: who,
                  date: date ?? now, category: DefaultShops.bankCategoryName, note: note, entryKind: .loanOut,
                  source: actor == .keeper ? ReceiptSource.keeper : ReceiptSource.manual), now: now)
        let money = BankKit.money(amount, row.currencyCode)
        return try BankKit.commit(kind: .addIOU, actor: actor,
                                  title: direction == .owedToMe
                                      ? (zh: "借给\(row.merchant) \(money)", en: "Lent \(row.merchant) \(money)")
                                      : (zh: "问\(row.merchant)借了 \(money)", en: "Borrowed \(money) from \(row.merchant)"),
                                  detail: direction == .owedToMe
                                      ? (zh: "钱庄 · 借出", en: "Bank · lent") : (zh: "钱庄 · 借入", en: "Bank · borrowed"),
                                  written: [row], undo: [.deleteTransaction(id: row.id)], context: context)
    }

    /// 37 屏「收到了 £24」/「还了」：记一张 `loanRepay`（可以部分；挂到这张欠条上），剩余 = 原额 − 累计。
    /// 还清那一刻欠条与它的还款行一起盖 `settledAt = now`。报销那一张转给 `claimPaid(received: amount)`。
    @discardableResult
    static func settle(_ id: UUID, amount: Double, note: String? = nil, context: ModelContext,
                       actor: ChangeActor = .me, now: Date = StreetClock.now()) throws -> ChangeRecord {
        let book = ledger(context: context)
        guard let entry = book.entry(id) else {
            if BankKit.transaction(id, context: context) == nil { throw Refusal.notFound }
            throw Refusal.notAnIOU
        }
        if entry.kind == .claim { return try claimPaid(id, received: amount, context: context, actor: actor, now: now) }
        guard entry.origin.settledAt == nil else { throw Refusal.alreadySettled }
        guard amount.isFinite, amount > 0, amount < 1e12 else { throw LedgerIntentError.invalidAmount }
        let c = entry.code
        let payMinor = BankKit.minor(amount, c)
        guard payMinor > 0 else { throw LedgerIntentError.invalidAmount }
        guard payMinor <= entry.remainingMinor else { throw Refusal.overpaid }
        let pay = BankKit.fromMinor(payMinor, c)
        let owedToMe = entry.direction == .owedToMe
        let finishing = payMinor == entry.remainingMinor

        let row = try TransactionManager(context: context).insertBankRow(
            .init(amount: owedToMe ? -pay : pay, currency: c, merchant: entry.origin.merchant, date: now,
                  category: DefaultShops.bankCategoryName, note: note, entryKind: .loanRepay,
                  settledAt: finishing ? now : nil, splitSourceID: entry.origin.id,
                  source: ReceiptSource.settlement), now: now)
        var patched: [Transaction] = []
        var befores: [TransactionSnapshot] = []
        if finishing {
            for tx in [entry.origin] + entry.allocations.map({ $0.row })
            where tx.settledAt == nil && !patched.contains(where: { $0.id == tx.id }) {
                befores.append(TransactionSnapshot(tx))
                tx.settledAt = now
                patched.append(tx)
            }
        }
        let money = BankKit.money(pay, c)
        let left = BankKit.fromMinor(entry.remainingMinor - payMinor, c)
        do {
            return try BankKit.commit(kind: .settleIOU, actor: actor,
                                      title: owedToMe
                                          ? (zh: "收到了 \(entry.origin.merchant) \(money)",
                                             en: "Got \(money) back from \(entry.origin.merchant)")
                                          : (zh: "还了 \(entry.origin.merchant) \(money)",
                                             en: "Paid \(entry.origin.merchant) back \(money)"),
                                      detail: finishing
                                          ? (zh: "结清了 · 欠条摘下", en: "Settled · IOU cleared")
                                          : (zh: "还剩 \(BankKit.money(left, c))", en: "\(BankKit.money(left, c)) left"),
                                      written: [row], patched: patched,
                                      undo: [.deleteTransaction(id: row.id)] + befores.map { .patchTransaction(before: $0) },
                                      context: context)
        } catch {
            for (tx, before) in zip(patched, befores) { before.apply(to: tx) }
            throw error
        }
    }

    /// 37 屏「改金额」：改欠条原额（方向不变）；不能改得比已经还掉的还少；改到正好等于已还 = 还清（盖结清）。
    @discardableResult
    static func editIOU(_ id: UUID, amount: Double, context: ModelContext,
                        actor: ChangeActor = .me, now: Date = StreetClock.now()) throws -> ChangeRecord {
        let book = ledger(context: context)
        guard let entry = book.entry(id) else { throw Refusal.notFound }
        guard entry.kind != .claim else { throw Refusal.notAnIOU }
        guard entry.origin.settledAt == nil else { throw Refusal.alreadySettled }
        guard amount.isFinite, amount > 0, amount < 1e12 else { throw LedgerIntentError.invalidAmount }
        let c = entry.code
        let newMinor = BankKit.minor(amount, c)
        guard newMinor > 0 else { throw LedgerIntentError.invalidAmount }
        guard newMinor >= entry.repaidMinor else { throw Refusal.overpaid }
        let old = BankKit.money(entry.origin.amount, c)
        var befores = [TransactionSnapshot(entry.origin)]
        var patched = [entry.origin]
        entry.origin.amount = entry.direction == .owedToMe ? BankKit.fromMinor(newMinor, c) : -BankKit.fromMinor(newMinor, c)
        if newMinor == entry.repaidMinor {
            entry.origin.settledAt = now
            for tx in entry.allocations.map({ $0.row }) where tx.settledAt == nil && !patched.contains(where: { $0.id == tx.id }) {
                befores.append(TransactionSnapshot(tx))
                tx.settledAt = now
                patched.append(tx)
            }
        }
        do {
            return try BankKit.commit(kind: .editIOU, actor: actor,
                                      title: (zh: "改了欠条 \(entry.origin.merchant) \(old) → \(BankKit.money(amount, c))",
                                              en: "Edited IOU \(entry.origin.merchant) \(old) → \(BankKit.money(amount, c))"),
                                      patched: patched, undo: befores.map { .patchTransaction(before: $0) },
                                      context: context)
        } catch {
            for (tx, before) in zip(patched, befores) { before.apply(to: tx) }
            throw error
        }
    }

    /// 37 屏「删掉这张欠条」：欠条那张 + 只挂在它上面的还款一起删（拆给别的欠条的那笔还款不动）。可撤销（整行回来）。
    /// 报销请走 `claimDropped`（「不报了」回店），这里拒。
    @discardableResult
    static func deleteIOU(_ id: UUID, context: ModelContext, actor: ChangeActor = .me) throws -> ChangeRecord {
        let book = ledger(context: context)
        guard let entry = book.entry(id) else { throw Refusal.notFound }
        guard entry.kind != .claim else { throw Refusal.notAnIOU }
        var victims = [entry.origin]
        for (row, _) in entry.allocations where book.originsOf[row.id] == [id] && !victims.contains(where: { $0.id == row.id }) {
            victims.append(row)
        }
        let snapshots = victims.map(TransactionSnapshot.init)
        let money = BankKit.money(entry.origin.amount, entry.code)
        let ids = victims.map(\.id)
        for tx in victims { context.delete(tx) }
        return try BankKit.commit(kind: .deleteIOU, actor: actor,
                                  title: (zh: "删了欠条 \(entry.origin.merchant) \(money)",
                                          en: "Deleted IOU \(entry.origin.merchant) \(money)"),
                                  detail: victims.count > 1
                                      ? (zh: "连同 \(victims.count - 1) 张还款", en: "with \(victims.count - 1) repayment(s)") : nil,
                                  deleted: ids, undo: snapshots.map { .restoreTransaction($0) }, context: context)
    }

    // MARK: - 写：报销

    /// 14 屏小票上点「报销」：这张从店里挪进钱庄（`entryKind = reimbursable`，店名不动），不再算电力。
    /// （贴纸那条路若由 E6 的 StickerEngine 自己写，可以不调这个；口径同一个。）
    @discardableResult
    static func markClaim(_ id: UUID, context: ModelContext, actor: ChangeActor = .me) throws -> ChangeRecord {
        guard let tx = BankKit.transaction(id, context: context) else { throw Refusal.notFound }
        guard LedgerEntryKind.normalized(tx.entryKind) == nil, tx.amount > 0 else { throw Refusal.notAnIOU }
        let before = TransactionSnapshot(tx)
        tx.entryKind = LedgerEntryKind.reimbursable.rawValue
        let shop = BankKit.shopLabel(tx.category)
        let money = BankKit.money(tx.amount, tx.currencyCode)
        do {
            return try BankKit.commit(kind: .addSticker, actor: actor,
                                      title: (zh: "报销 \(tx.merchant) \(money) → 钱庄", en: "Claim: \(tx.merchant) \(money) → Bank"),
                                      detail: (zh: "从\(shop.zh)挪进钱庄", en: "moved from \(shop.en) to the Bank"),
                                      patched: [tx], undo: [.patchTransaction(before: before)], context: context)
        } catch {
            before.apply(to: tx)
            throw error
        }
    }

    /// 48 屏报销到账。`received == nil` = 全额到账。
    /// · 实收 > 0：一张绿色回款行（1.0 C 案：`reimbursable`、−实收、商户「公司」、店 = 原店、日期今天、
    ///   `settledAt` 与报销那张同一刻）；
    /// · 实收 < 垫付：差额一张**普通**小票回原店（商户 / 店照抄、日期 = 垫付那天、`source = "settlement-adjust"`、进电力）；
    /// · 报销那张盖 `settledAt = now`（欠条摘下）。
    /// 实收的判定照 `ExpenseClaimLedger.settlement`：超额 / 负数拒（`ExpenseClaimLedger.Refusal`）；实收 0 = 不记绿色那张、全额回店。
    @discardableResult
    static func claimPaid(_ id: UUID, received: Double?, context: ModelContext,
                          actor: ChangeActor = .me, now: Date = StreetClock.now()) throws -> ChangeRecord {
        guard let claim = BankKit.transaction(id, context: context) else { throw Refusal.notFound }
        guard claim.kind == .reimbursable, claim.amount > 0 else { throw ExpenseClaimLedger.Refusal.notAClaim }
        guard claim.settledAt == nil else { throw ExpenseClaimLedger.Refusal.alreadySettled }
        let c = code(claim.currencyCode)
        let got: Double
        switch ExpenseClaimLedger.settlement(claimed: claim.amount, received: received, currency: c) {
        case .refused(let why): throw why
        case .markOnly: got = 0
        case .repay(let amount): got = amount
        }
        let shortMinor = max(0, BankKit.minor(claim.amount, c) - BankKit.minor(got, c))
        let before = TransactionSnapshot(claim)
        let manager = TransactionManager(context: context)
        var written: [Transaction] = []
        var undo: [UndoOp] = []
        do {
            if BankKit.minor(got, c) > 0 {
                // 1.0 C 案（文件头）：reimbursable 负数、商户「公司」、店 = 原店、settledAt 与报销那张同一刻。
                let green = try manager.insertBankRow(
                    .init(amount: -got, currency: c, merchant: L("公司", "Work"), date: now,
                          category: claim.category, entryKind: .reimbursable, settledAt: now,
                          source: ReceiptSource.settlement), now: now)
                written.append(green)
                undo.append(.deleteTransaction(id: green.id))
            }
            if shortMinor > 0 {
                let adjust = try manager.insertBankRow(
                    .init(amount: BankKit.fromMinor(shortMinor, c), currency: c, merchant: claim.merchant,
                          date: claim.date, category: claim.category, note: L("报销差额", "Claim shortfall"),
                          source: BankKit.settlementAdjust), now: now)
                written.append(adjust)
                undo.append(.deleteTransaction(id: adjust.id))
            }
        } catch {
            for tx in written { context.delete(tx) }
            throw error
        }
        claim.settledAt = now
        undo.append(.patchTransaction(before: before))
        let shop = BankKit.shopLabel(claim.category)
        let short = BankKit.money(BankKit.fromMinor(shortMinor, c), c)
        let day = BillsEngine.dayText(claim.date)
        let title: (zh: String, en: String) = BankKit.minor(got, c) > 0
            ? (zh: "报销到账 \(claim.merchant) +\(BankKit.money(got, c))",
               en: "Claim paid: \(claim.merchant) +\(BankKit.money(got, c))")
            : (zh: "报销没到账 \(claim.merchant) · 全记回\(shop.zh)",
               en: "Claim unpaid: \(claim.merchant) · all back to \(shop.en)")
        let detail: (zh: String, en: String) = shortMinor > 0
            ? (zh: "差的 \(short) 记回\(shop.zh) · 算 \(day) 那天", en: "\(short) short goes back to \(shop.en) · dated \(day)")
            : (zh: "全额到账 · 欠条摘下", en: "Paid in full · IOU cleared")
        do {
            return try BankKit.commit(kind: .claimPaid, actor: actor, title: title, detail: detail,
                                      written: written, patched: [claim], undo: undo, context: context)
        } catch {
            before.apply(to: claim)
            throw error
        }
    }

    /// 48 屏「不报了 · 全记回出行铺」：去掉报销标记，整笔回原店（变回普通小票、进电力）。可撤销。
    @discardableResult
    static func claimDropped(_ id: UUID, context: ModelContext, actor: ChangeActor = .me) throws -> ChangeRecord {
        guard let claim = BankKit.transaction(id, context: context) else { throw Refusal.notFound }
        guard claim.kind == .reimbursable else { throw ExpenseClaimLedger.Refusal.notAClaim }
        guard claim.settledAt == nil else { throw ExpenseClaimLedger.Refusal.alreadySettled }
        let before = TransactionSnapshot(claim)
        claim.entryKind = nil
        let shop = BankKit.shopLabel(claim.category)
        let money = BankKit.money(claim.amount, claim.currencyCode)
        do {
            return try BankKit.commit(kind: .claimDropped, actor: actor,
                                      title: (zh: "不报了 \(claim.merchant) \(money) → \(shop.zh)",
                                              en: "Claim dropped: \(claim.merchant) \(money) → \(shop.en)"),
                                      patched: [claim], undo: [.patchTransaction(before: before)], context: context)
        } catch {
            before.apply(to: claim)
            throw error
        }
    }

    // MARK: - 内部

    static func code(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// 旧 → 新（同一刻按记账时刻、再按 id，免得列表跳）。
    static func chronological(_ a: Transaction, _ b: Transaction) -> Bool {
        if a.date != b.date { return a.date < b.date }
        if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
        return a.id.uuidString < b.id.uuidString
    }

    /// 新 → 旧（同一刻按 id 升序：夹具阿明 201 在小周 202 前面，20 屏的顺序）。
    static func newestFirst(_ a: IOURow, _ b: IOURow) -> Bool {
        if a.date != b.date { return a.date > b.date }
        return a.id.uuidString < b.id.uuidString
    }

    static func who(_ e: Entry) -> String {
        e.kind == .claim ? L("公司", "Work") : e.origin.merchant
    }

    static func makeRow(_ e: Entry) -> IOURow {
        makeRow(e, settledBefore: nil)
    }

    /// `settledBefore` 非 nil（`allRows(asOf:)`）：那一刻及以后才盖的结清当没盖 —— 那时候还挂着，
    /// `settledAt` = nil、金额 = 那一刻还剩多少（`e` 本身已经只含那一刻之前的还款）。nil = 照库里的结清。
    static func makeRow(_ e: Entry, settledBefore cutoff: Date?) -> IOURow {
        let settledAt = e.origin.settledAt.flatMap { (s: Date) -> Date? in
            guard let cutoff else { return s }
            return s < cutoff ? s : nil
        }
        return IOURow(id: e.origin.id, iouID: e.origin.id, kind: e.kind, direction: e.direction, who: who(e),
                      currency: e.code,
                      amount: BankKit.fromMinor(settledAt == nil ? e.remainingMinor : 0, e.code),
                      original: BankKit.fromMinor(e.originalMinor, e.code),
                      repaid: BankKit.fromMinor(min(e.repaidMinor, e.originalMinor), e.code),
                      date: e.origin.date, note: e.origin.note, merchant: e.origin.merchant, shopName: e.origin.category,
                      repayments: e.allocations.map {
                          IOURow.Repayment(id: $0.row.id, date: $0.row.date, amount: BankKit.fromMinor($0.minor, e.code),
                                           note: $0.row.note)
                      },
                      settledAt: settledAt,
                      splitSourceID: e.kind == .split ? e.origin.splitSourceID : nil)
    }

    static func openRows(_ book: Ledger, direction: IOURow.Direction) -> [IOURow] {
        book.entries.filter { $0.isOpen && $0.direction == direction }.map(makeRow).sorted(by: newestFirst)
    }

    /// 还款行：`moneyIn` = 钱回到我这儿（负数）；否则我还出去的（正数）。
    static func repaymentRows(_ book: Ledger, moneyIn: Bool, in period: Range<Date>) -> [IOURow] {
        book.repayments
            .filter { ($0.amount < 0) == moneyIn && period.contains($0.date) }
            .map { r -> IOURow in
                let c = code(r.currencyCode)
                let amount = abs(BankKit.minor(r.amount, c))
                let origin = book.originsOf[r.id]?.first.flatMap { book.entry($0) }
                let repayment = IOURow.Repayment(id: r.id, date: r.date, amount: BankKit.fromMinor(amount, c), note: r.note)
                guard let e = origin else {
                    return IOURow(id: r.id, iouID: r.id,
                                  kind: r.kind == .reimbursable ? .claim : (moneyIn ? .lent : .borrowed),
                                  direction: moneyIn ? .owedToMe : .iOwe, who: r.merchant, currency: c,
                                  amount: BankKit.fromMinor(amount, c), original: 0, repaid: 0, date: r.date,
                                  note: nil, merchant: r.merchant, shopName: r.category, repayments: [repayment],
                                  settledAt: r.settledAt, splitSourceID: nil)
                }
                return IOURow(id: r.id, iouID: e.origin.id, kind: e.kind, direction: e.direction,
                              who: who(e), currency: c,
                              amount: BankKit.fromMinor(amount, c), original: BankKit.fromMinor(e.originalMinor, c),
                              repaid: BankKit.fromMinor(min(e.repaidMinor, e.originalMinor), c), date: r.date,
                              note: e.origin.note, merchant: e.origin.merchant, shopName: e.origin.category,
                              repayments: [repayment], settledAt: r.settledAt,
                              splitSourceID: e.kind == .split ? e.origin.splitSourceID : nil)
            }
            .sorted(by: newestFirst)
    }
}
