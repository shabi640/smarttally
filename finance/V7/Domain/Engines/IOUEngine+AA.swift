//
//  IOUEngine+AA.swift
//  finance · v7 引擎（P1-E3）—— AA（18 进店 · AA / 19 AA 的小票）
//
//  「Nando's 96 四个人 AA」：一共 £96，我的那份 £24 是一张普通小票（`splitTag = shared`）记进吃饭铺、扣电力；
//  另外三份各一张 `loanOut` 伴行（`splitSourceID = 我那份的 id`、店 = "Bank"、商户 = 名字，没写名字就「第 2 位」…）放进钱庄。
//  算术全部在最小货币单位上做（1.0 `AASplit`：平分时零头归垫钱的我）。
//
//  ⚠️ 契约 §4 的 `ReceiptDraft` / `AASplitDraft` 是 E7 的类型，本分支里还没有；这里用本地的 `AASplitInput`，
//  合流时总控把 `ReceiptDraft.aa` 映射过来（字段对照写在 E3-NOTES）。
//

import Foundation
import SwiftData

/// AA 的输入（18 屏那几行：一共 / 几个人 / 平分或自定 / 谁付的 / 名字 / 店 / 时间 / 备注）。
struct AASplitInput: Hashable {
    /// 一共多少（正数）。
    var total: Double
    var currencyCode: String
    /// 一共几个人（含我）。2…`AASplit.maxPeople`。
    var people: Int
    /// 其他人的名字（按顺序；少于 people − 1 时不够的用「第 N 位」，多出来的不用）。
    var names: [String] = []
    /// 自定「我的那份」；nil = 平分（零头归我，1.0 `AASplit.share`）。
    var mine: Double? = nil
    /// 我付的（别人欠我）/ 别人付的（我欠付钱的那个人我的那份）。
    var payerIsMe: Bool = true
    /// 别人付的时，付钱的人。
    var payerName: String? = nil
    /// 我的那份记进哪家店（店名，`ShopNaming.resolve` 认得的任一种写法）。
    var shopName: String
    /// 商户（Nando's）。
    var merchant: String
    var date: Date
    /// 我那张小票的备注（「和同事 · 阿明 小周 Sam」）。
    var note: String? = nil
    /// 小票来源（"manual" / "keeper" …）。
    var source: String = ReceiptSource.manual
    /// 回执上记谁做的。
    var actor: ChangeActor = .me
    var latitude: Double? = nil
    var longitude: Double? = nil
    var locationName: String? = nil
    var isOnline: Bool = false
}

extension IOUEngine {

    /// AA 的份额（纯函数）：我的那份 + 其他每个人的那份（我付的时 people − 1 份；别人付的时为空）。
    /// · 平分：我的 = `AASplit.share`（基数 + 零头），其他人 = `AASplit.othersShare`（基数）；
    /// · 自定我的那份：剩下的平分给其他人，除不尽的零头一分一分给排在前面的人（合计逐分等于一共）；
    /// · 别人付的：我的 = 自定的或 `AASplit.myShare(payerIsMe: false)`（基数，零头归付钱的人）。
    static func aaShares(_ input: AASplitInput) throws -> (mine: Double, others: [Double]) {
        let c = aaCurrency(input)
        guard input.total.isFinite, input.total > 0, input.total < 1e12 else { throw LedgerIntentError.invalidAmount }
        guard (2...AASplit.maxPeople).contains(input.people) else { throw Refusal.invalidPeople }
        let totalMinor = BankKit.minor(input.total, c)
        guard totalMinor > 0 else { throw LedgerIntentError.invalidAmount }
        let n = input.people

        guard input.payerIsMe else {
            let mine = input.mine ?? AASplit.myShare(total: input.total, n: n, code: c, payerIsMe: false)
            let mineMinor = BankKit.minor(mine, c)
            guard mineMinor > 0, mineMinor <= totalMinor else { throw Refusal.invalidShare }
            return (BankKit.fromMinor(mineMinor, c), [])
        }

        if let custom = input.mine {
            let mineMinor = BankKit.minor(custom, c)
            guard mineMinor > 0, mineMinor < totalMinor else { throw Refusal.invalidShare }
            let othersMinor = totalMinor - mineMinor
            let k = Double(n - 1)
            let base = (othersMinor / k).rounded(.down)
            let remainder = othersMinor - base * k
            guard base > 0 else { throw Refusal.invalidShare }
            let others = (0..<(n - 1)).map { (i: Int) -> Double in
                BankKit.fromMinor(base + (Double(i) < remainder ? 1 : 0), c)
            }
            return (BankKit.fromMinor(mineMinor, c), others)
        }

        let each = AASplit.othersShare(total: input.total, n: n, code: c)
        guard BankKit.minor(each, c) > 0 else { throw Refusal.invalidShare }
        return (AASplit.share(total: input.total, n: n, code: c), Array(repeating: each, count: n - 1))
    }

    /// 没写名字的那一位：「第 2 位」/ "Person 2"（我是第 1 位）。按写下那一刻的语言冻结在商户格里。
    static func aaPlaceholderName(_ position: Int, lang: String = AppLanguage.current) -> String {
        L("第 \(position) 位", "Person \(position)", lang)
    }

    /// 18 屏「✓ 付款 £96 → 吃饭 £24 · 欠条 ×3」/ 19 屏那张小票：写我的那份 + N 张欠条，一条回执（`addReceipt`，
    /// 夹具 52 屏那条「AA · Nando's £96」的形状），撤销 = 全部删掉 + 收章。新小票全部 `post(.receiptWritten)`
    /// （E1 不给 AA 伴行发章）。别人付的：我的那份照样进店，另记一张欠付钱那人的借入（`loanOut` 负数、同样挂着 `splitSourceID`）。
    @discardableResult
    static func createAA(from input: AASplitInput, context: ModelContext,
                         now: Date = StreetClock.now()) throws -> (mine: Transaction, debts: [Transaction]) {
        let shares = try aaShares(input)
        let c = aaCurrency(input)
        let manager = TransactionManager(context: context)
        let shop = manager.bankShopName(input.shopName, merchant: input.merchant)
        let debtNote = L("\(input.merchant) · \(input.people) 人 AA", "\(input.merchant) · split \(input.people) ways")
        var inserted: [Transaction] = []
        let mine: Transaction
        var debts: [Transaction] = []
        do {
            mine = try manager.insertBankRow(.init(amount: shares.mine, currency: c, merchant: input.merchant,
                                                   date: input.date, category: shop, note: input.note,
                                                   splitTag: Transaction.sharedSplitTag, source: input.source,
                                                   isOnline: input.isOnline, latitude: input.latitude,
                                                   longitude: input.longitude, locationName: input.locationName),
                                             now: now)
            inserted.append(mine)
            if input.payerIsMe {
                let names = input.names
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                for (i, amount) in shares.others.enumerated() {
                    let who = i < names.count ? names[i] : aaPlaceholderName(i + 2)
                    let debt = try manager.insertBankRow(.init(amount: amount, currency: c, merchant: who,
                                                               date: input.date, category: DefaultShops.bankCategoryName,
                                                               note: debtNote, entryKind: .loanOut,
                                                               splitSourceID: mine.id, source: input.source), now: now)
                    debts.append(debt)
                    inserted.append(debt)
                }
            } else {
                guard let payer = input.payerName?.trimmingCharacters(in: .whitespacesAndNewlines), !payer.isEmpty else {
                    throw Refusal.missingPayer
                }
                let debt = try manager.insertBankRow(.init(amount: -shares.mine, currency: c, merchant: payer,
                                                           date: input.date, category: DefaultShops.bankCategoryName,
                                                           note: debtNote, entryKind: .loanOut,
                                                           splitSourceID: mine.id, source: input.source), now: now)
                debts.append(debt)
                inserted.append(debt)
                // S3：别人付的，一共和人数从行上算不回来 —— 记在我那份的两格上（`Transaction.splitTotal` / `splitPeople`，
                // 读写走 `OwedShareFacts`；小票 113 / 119 上那句「一共 £96 · 4 人」读它）。
                OwedShareFacts.write(OwedShareFacts(total: BankKit.fromMinor(BankKit.minor(input.total, c), c), people: input.people),
                                     to: mine)
            }
        } catch {
            for tx in inserted { context.delete(tx) }
            throw error
        }

        let shopLabel = BankKit.shopLabel(mine.category)
        let total = BankKit.money(input.total, c)
        let mineMoney = BankKit.money(shares.mine, c)
        let detail: (zh: String, en: String) = input.payerIsMe
            ? (zh: "\(shopLabel.zh) \(mineMoney) + 欠条 ×\(debts.count)", en: "\(shopLabel.en) \(mineMoney) + IOU ×\(debts.count)")
            : (zh: "\(shopLabel.zh) \(mineMoney) · 欠\(debts.first?.merchant ?? "") \(mineMoney)",
               en: "\(shopLabel.en) \(mineMoney) · owe \(debts.first?.merchant ?? "") \(mineMoney)")
        try BankKit.commit(kind: .addReceipt, actor: input.actor,
                           title: (zh: "AA · \(input.merchant) \(total)", en: "Split · \(input.merchant) \(total)"),
                           detail: detail, written: [mine] + debts,
                           undo: ([mine] + debts).map { .deleteTransaction(id: $0.id) }, context: context)
        return (mine, debts)
    }

    /// 只知道我的那份（N3，RULINGS F3-12「小李付的，我欠他 24」：没有一共、没有人数）：
    /// `input.total` = 我的那份（`people` / `names` / `mine` 不看），`payerName` 必填。
    /// 写的与 `createAA` 别人付的那一支**同一个形状**：我的那份一张普通小票（`splitTag = shared`）进店、扣电力、照常盖章 +
    /// 钱庄一张我欠付钱那人的欠条（`loanOut` 负数、商户 = 付钱的人、挂 `splitSourceID` = 我那份的 id）；一条回执，撤销两张全删 + 收章。
    /// 回执与欠条备注不写「一共」和人数（库里没有）：标题「AA · Nando's」，小字「吃饭铺 £24 · 欠小李 £24」，欠条备注「Nando's · AA」。
    @discardableResult
    static func createOwedShare(from input: AASplitInput, context: ModelContext,
                                now: Date = StreetClock.now()) throws -> (mine: Transaction, debt: Transaction) {
        let c = aaCurrency(input)
        guard input.total.isFinite, input.total > 0, input.total < 1e12 else { throw LedgerIntentError.invalidAmount }
        let mineMinor = BankKit.minor(input.total, c)
        guard mineMinor > 0 else { throw LedgerIntentError.invalidAmount }
        guard let payer = input.payerName?.trimmingCharacters(in: .whitespacesAndNewlines), !payer.isEmpty else {
            throw Refusal.missingPayer
        }
        let share = BankKit.fromMinor(mineMinor, c)
        let manager = TransactionManager(context: context)
        let shop = manager.bankShopName(input.shopName, merchant: input.merchant)
        let mine = try manager.insertBankRow(.init(amount: share, currency: c, merchant: input.merchant,
                                                   date: input.date, category: shop, note: input.note,
                                                   splitTag: Transaction.sharedSplitTag, source: input.source,
                                                   isOnline: input.isOnline, latitude: input.latitude,
                                                   longitude: input.longitude, locationName: input.locationName),
                                             now: now)
        let debt: Transaction
        do {
            debt = try manager.insertBankRow(.init(amount: -share, currency: c, merchant: payer,
                                                   date: input.date, category: DefaultShops.bankCategoryName,
                                                   note: L("\(input.merchant) · AA", "\(input.merchant) · split"),
                                                   entryKind: .loanOut, splitSourceID: mine.id, source: input.source),
                                             now: now)
        } catch {
            context.delete(mine)
            throw error
        }
        let shopLabel = BankKit.shopLabel(mine.category)
        let money = BankKit.money(share, c)
        try BankKit.commit(kind: .addReceipt, actor: input.actor,
                           title: (zh: "AA · \(input.merchant)", en: "Split · \(input.merchant)"),
                           detail: (zh: "\(shopLabel.zh) \(money) · 欠\(payer) \(money)",
                                    en: "\(shopLabel.en) \(money) · owe \(payer) \(money)"),
                           written: [mine, debt],
                           undo: [.deleteTransaction(id: mine.id), .deleteTransaction(id: debt.id)], context: context)
        return (mine, debt)
    }

    private static func aaCurrency(_ input: AASplitInput) -> String {
        let c = input.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return c.isEmpty ? StreetSettings.homeCurrency : c
    }
}
