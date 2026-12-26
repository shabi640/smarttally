//
//  ReceiptWriter.swift
//  finance · v7 屏幕组 U2（进店与小票）
//
//  U2 的全部写入（只在「付款 / 好 / 确认」之后调；视图里⛔ 不直接 insert / 改字段）。姿势照 U-COMMON「写入姿势」：
//  · 新小票：`TransactionManager` 插行 → `StreetEvents.post(.receiptWritten)`（章由 StampEngine 在处理器里发）→
//    读出这张小票上刚发的章（`StampEngine.activeAwardIDs`）→ `HistoryEngine.record(kind: .addReceipt, …,
//    undo: [.deleteTransaction, .revokeAwards(章)], awardIDs: 章)`（record 一次落库，失败整趟 rollback）。
//  · 改小票（金额 / 时间 / 备注 / 换店）：改字段 → `post(.receiptPatched)` → 收「写了一句」新发的那一枚 →
//    `record(.editX, undo: [.patchTransaction(before), (.revokeAwards(新章))])`。章不动（E1：改不扣）。
//  · 删小票：先取 `StampEngine.activeAwardIDs` → delete → `post(.receiptDeleted)`（StampEngine 收章）→
//    `record(.deleteReceipt, undo: [.restoreTransaction(snapshot), .restoreAwards(ids)], awardIDs: ids)`。
//  · 贴纸 → `StickerEngine.set / remove`；规则 → `RulesEngine.set`（07 LEARN：掌柜学的；58：你定的）；
//    AA → `IOUEngine.createAA`；进账 → `IncomeEngine.add`（发工资的自动存靠它）；借出 / 借入 → `IOUEngine.addIOU`；
//    还钱 → 能对上一张欠条就 `IOUEngine.settle`，对不上就记一张还款行。
//  · 撤销 → `HistoryEngine.undo`。
//  全部在主线程（`StreetEvents` 只在主线程投递，后台发的事件会被丢 —— 章就发不出来）。
//

import Foundation
import SwiftData

@MainActor
enum ReceiptWriter {

    /// 一次付款的结果（08 / 19 的「撤销」读它：把这次付款连同顺手学的规则一起退回去）。
    struct Payment: Equatable {
        /// 打出来的那张（AA = 我的那份）。
        let receiptID: UUID
        /// AA 的欠条。
        let debtIDs: [UUID]
        /// 这次付款记下的回执（付款那条在前；学了规则再一条）。
        let recordIDs: [UUID]
        /// 带路学了规则（08 小票底下那行小字）：商家、店名（库里的名字）。
        let learnedMerchant: String?
        let learnedShop: String?
    }

    /// 最近一次付款（只在内存里；打印覆盖层按小票 id 对上才用）。
    static var lastPayment: Payment?

    enum WriteError: Error, Equatable {
        case noAmount
        case noShop
        case notFound
    }

    // MARK: - 付款（06 / 07 / 18）

    /// 付款：按草稿落库。`shop` = 页上选定的店（店里的小票必须有）；`learn` = 07 的 LEARN 开关；
    /// `payerIsMe` / `payerName` = 18 屏 AA 一行的「我付的 / 别人付的」。
    /// N3：草稿自己也带付款人了（`AASplitDraft.payer`）—— `aa.payer` 有名字 ≡ `payerIsMe: false, payerName: 那个名字`
    /// （显式参数照旧可用：显式 `payerIsMe: false` 时名字先取 `payerName`、空了再取 `aa.payer`）。三种形状：
    /// · 我付的 AA（`people ≥ 2`）/ 别人付的 AA（`people ≥ 2`）→ `IOUEngine.createAA`；
    /// · 只知道我的那份（别人付的、`people < 2`，`AASplitDraft.isShareOnly` 的口径）→ `IOUEngine.createOwedShare`：
    ///   店里一张我的那份（金额 = `draft.amount`）+ 钱庄一张我欠付钱那人的欠条，一条回执、一次撤销全退。
    @discardableResult
    static func pay(_ draft: ReceiptDraft, shop: TransactionCategory?, learn: Bool,
                    payerIsMe: Bool = true, payerName: String? = nil,
                    context: ModelContext, now: Date = StreetClock.now()) throws -> Payment {
        guard let amount = draft.amount, amount.isFinite, amount > 0 else { throw WriteError.noAmount }
        let actor: ChangeActor = draft.source == ReceiptSource.keeper ? .keeper : .me
        // 规则「用过 N 次」：写**之前**问「这一笔的店是不是规则给的」（写完下面还会学规则，问晚了会把刚学的那条算进去）。
        let ruleUsed = ruleThatPlaced(draft, shop: shop, context: context)
        let payment: Payment
        switch draft.entry {
        case .spend:
            guard let shop else { throw WriteError.noShop }
            let otherPaid = !payerIsMe || draft.aa?.payerName != nil
            let payer = payerIsMe ? draft.aa?.payerName : (cleanMerchant(payerName) ?? draft.aa?.payerName)
            if let aa = draft.aa, otherPaid, aa.people < 2 {
                payment = try payOwedShare(draft, amount: amount, payer: payer, shop: shop, actor: actor,
                                           context: context, now: now)
            } else if let aa = draft.aa, aa.people >= 2 {
                payment = try payAA(draft, aa: aa, shop: shop, payerIsMe: !otherPaid, payerName: payer,
                                    actor: actor, context: context, now: now)
            } else {
                payment = try paySingle(draft, shop: shop, actor: actor, context: context, now: now)
            }
        case .income:
            payment = try payIncome(draft, amount: amount, actor: actor, context: context, now: now)
        case .lent, .borrowed:
            payment = try payIOU(draft, amount: amount, actor: actor, context: context, now: now)
        case .repaid, .gotBack:
            payment = try payRepayment(draft, amount: amount, actor: actor, context: context, now: now)
        }

        // 写成功了才算一次（AA / 别人付的也只算一次）。撤销不减（`TransactionManager.bumpRuleHit` 的注释）。
        if let ruleUsed { TransactionManager(context: context).countRuleUse(ruleUsed) }

        // 07 LEARN：以后「星巴克」都记到咖啡铺（掌柜学的；⛔ 不覆盖你定的、什么都没变就不写回执）。
        var final = payment
        if learn, draft.entry == .spend, let shop,
           let merchant = cleanMerchant(draft.merchant), !TransactionManager.normalizeMerchant(merchant).isEmpty {
            if let record = try? RulesEngine.set(merchant: merchant, shop: shop, userDefined: false, moveHistory: false,
                                                 actor: actor, context: context) {
                final = Payment(receiptID: payment.receiptID, debtIDs: payment.debtIDs,
                                recordIDs: payment.recordIDs + [record.id],
                                learnedMerchant: merchant, learnedShop: shop.name)
            }
        }
        lastPayment = final
        return final
    }

    /// 这一笔店里的小票，店是不是商家规则给的（该不该算那条规则用过一次）：
    /// 店里的普通小票 / 报销；商家是用户或草稿填的（空商家时小票上印的是店名顶上去的，⛔ 不拿它去查规则）；
    /// 草稿是掌柜 / 快捷指令 / 截图带来的（`source != manual`：手填进店时店是用户自己点的，规则没参与）；
    /// 而且最后选定的店 = 规则此刻指向的店（`TransactionManager.ruleThatPlaced`）。用户在卡上 / 进店页换成别家 ⇒ nil。
    private static func ruleThatPlaced(_ draft: ReceiptDraft, shop: TransactionCategory?, context: ModelContext) -> CategoryRule? {
        guard draft.entry == .spend, draft.source != ReceiptSource.manual, let shop,
              let merchant = cleanMerchant(draft.merchant) else { return nil }
        let kind = draft.ledgerEntryKind
        guard kind == nil || kind == .reimbursable else { return nil }
        return TransactionManager(context: context).ruleThatPlaced(merchant: merchant, in: shop.name)
    }

    private static func cleanMerchant(_ raw: String?) -> String? {
        let t = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    /// 商家没填：店里的小票用店名（「吃饭」/ "Food"，按写下那一刻的语言），钱庄 / 进账用「钱庄」/ 来源。
    private static func merchant(for draft: ReceiptDraft, shop: TransactionCategory?) -> String {
        if let m = cleanMerchant(draft.merchant) { return m }
        switch draft.entry {
        case .spend: return shop.map { ReceiptCopy.shopName($0) } ?? ReceiptCopy.shopName(canonical: DefaultShops.fallbackCanonicalName)
        case .income: return (draft.incomeSource ?? .otherIncome).displayName()
        default: return ReceiptCopy.shopName(canonical: DefaultShops.bankCategoryName)
        }
    }

    private static func paySingle(_ draft: ReceiptDraft, shop: TransactionCategory, actor: ChangeActor,
                                  context: ModelContext, now: Date) throws -> Payment {
        let manager = TransactionManager(context: context)
        let stickers = draft.stickers
        let warranty = stickers.contains(.warranty)
            ? (draft.warrantyUntil ?? StickerEngine.defaultWarrantyUntil(boughtOn: draft.date)) : nil
        let who = merchant(for: draft, shop: shop)
        let tx = try manager.insertPaidReceipt(
            amount: draft.signedAmount ?? (draft.amount ?? 0),
            currency: draft.currencyCode, merchant: who, date: draft.date, category: shop.name,
            note: draft.note, entryKind: draft.ledgerEntryKind,
            splitTag: stickers.contains(.aa) ? Transaction.sharedSplitTag : nil,
            taxTag: stickers.contains(.tax) ? Transaction.taxRelevantTag : nil,
            isOnline: stickers.contains(.online), location: draft.location, warrantyUntil: warranty,
            source: draft.source, now: now)
        let money = moneyText(tx)
        let late = tx.isLateEntry
        let title = late
            ? (zh: "补记 \(tx.merchant) \(money)", en: "Late: \(tx.merchant) \(money)")
            : (zh: "记了 \(tx.merchant) \(money)", en: "Logged \(tx.merchant) \(money)")
        var detailZh = ReceiptCopy.shopLabel(shop, lang: "zh-Hans")
        var detailEn = ReceiptCopy.shopLabel(shop, lang: "en")
        if late {
            detailZh += " · 记在 \(ReceiptFormat.dot(tx.date))"
            detailEn += " · dated \(ReceiptFormat.monthDay(tx.date, lang: "en"))"
        }
        if actor == .keeper {
            detailZh += " · 掌柜带路"
            detailEn += " · Keeper"
        }
        let record = try commitWritten(tx, kind: .addReceipt, actor: actor, title: title,
                                       detail: (zh: detailZh, en: detailEn), context: context)
        return Payment(receiptID: tx.id, debtIDs: [], recordIDs: [record.id], learnedMerchant: nil, learnedShop: nil)
    }

    private static func payAA(_ draft: ReceiptDraft, aa: AASplitDraft, shop: TransactionCategory,
                              payerIsMe: Bool, payerName: String?, actor: ChangeActor,
                              context: ModelContext, now: Date) throws -> Payment {
        let total = draft.amount ?? aa.total
        let even = AAMath.split(total: total, people: aa.people, payerIsMe: payerIsMe, currency: draft.currencyCode)
        let custom: Double? = (even.map { abs($0.mine - aa.mine) >= 0.005 } ?? true) ? aa.mine : nil
        let input = AASplitInput(total: total, currencyCode: draft.currencyCode, people: aa.people,
                                 names: AAMath.otherNames(aa.names), mine: custom,
                                 payerIsMe: payerIsMe, payerName: payerIsMe ? nil : payerName,
                                 shopName: shop.name, merchant: merchant(for: draft, shop: shop), date: draft.date,
                                 note: draft.note, source: draft.source, actor: actor,
                                 latitude: draft.stickers.contains(.online) ? nil : draft.location?.lat,
                                 longitude: draft.stickers.contains(.online) ? nil : draft.location?.lon,
                                 locationName: draft.stickers.contains(.online) ? nil : draft.location?.name,
                                 isOnline: draft.stickers.contains(.online))
        let result = try IOUEngine.createAA(from: input, context: context, now: now)
        return Payment(receiptID: result.mine.id, debtIDs: result.debts.map(\.id),
                       recordIDs: shareRecords(mine: result.mine, draft: draft, actor: actor, context: context),
                       learnedMerchant: nil, learnedShop: nil)
    }

    /// 只知道我的那份（F3-12）：店里我的那份 + 钱庄一张我欠 `payer` 的欠条（`IOUEngine.createOwedShare`）。
    private static func payOwedShare(_ draft: ReceiptDraft, amount: Double, payer: String?, shop: TransactionCategory,
                                     actor: ChangeActor, context: ModelContext, now: Date) throws -> Payment {
        let online = draft.stickers.contains(.online)
        let input = AASplitInput(total: amount, currencyCode: draft.currencyCode, people: 1,
                                 payerIsMe: false, payerName: payer,
                                 shopName: shop.name, merchant: merchant(for: draft, shop: shop), date: draft.date,
                                 note: draft.note, source: draft.source, actor: actor,
                                 latitude: online ? nil : draft.location?.lat,
                                 longitude: online ? nil : draft.location?.lon,
                                 locationName: online ? nil : draft.location?.name,
                                 isOnline: online)
        let result = try IOUEngine.createOwedShare(from: input, context: context, now: now)
        return Payment(receiptID: result.mine.id, debtIDs: [result.debt.id],
                       recordIDs: shareRecords(mine: result.mine, draft: draft, actor: actor, context: context),
                       learnedMerchant: nil, learnedShop: nil)
    }

    /// AA / 我的那份写下之后的回执：写入那条 + 草稿上的其他贴纸（税 / 保）贴在我的那份上（各记一条回执）。
    private static func shareRecords(mine: Transaction, draft: ReceiptDraft, actor: ChangeActor,
                                     context: ModelContext) -> [UUID] {
        var records: [UUID] = []
        if let r = latestRecord(touching: mine.id, context: context) { records.append(r.id) }
        for sticker in [Sticker.tax, .warranty] where draft.stickers.contains(sticker) {
            if let r = try? StickerEngine.set(sticker, on: mine, actor: actor,
                                              warrantyUntil: sticker == .warranty ? draft.warrantyUntil : nil,
                                              context: context) {
                records.append(r.id)
            }
        }
        return records
    }

    private static func payIncome(_ draft: ReceiptDraft, amount: Double, actor: ChangeActor,
                                  context: ModelContext, now: Date) throws -> Payment {
        let source = draft.incomeSource ?? .otherIncome
        let from = cleanMerchant(draft.merchant) ?? source.displayName()
        let record = try IncomeEngine.add(source: source, amount: amount, from: from, date: draft.date,
                                          repeatMonthly: false, currency: draft.currencyCode, note: draft.note,
                                          isOnline: draft.stickers.contains(.online), context: context,
                                          actor: actor, now: now)
        let id = record.entityIDs.first { id in
            ReceiptRules.transaction(id, context: context)?.kind == .income
        } ?? record.entityIDs.first ?? UUID()
        return Payment(receiptID: id, debtIDs: [], recordIDs: [record.id], learnedMerchant: nil, learnedShop: nil)
    }

    private static func payIOU(_ draft: ReceiptDraft, amount: Double, actor: ChangeActor,
                               context: ModelContext, now: Date) throws -> Payment {
        let who = cleanMerchant(draft.merchant) ?? L("别人", "someone")
        let record = try IOUEngine.addIOU(draft.entry == .lent ? .owedToMe : .iOwe, who: who, amount: amount,
                                          currency: draft.currencyCode, date: draft.date, note: draft.note,
                                          context: context, actor: actor, now: now)
        let id = record.entityIDs.first ?? UUID()
        return Payment(receiptID: id, debtIDs: [], recordIDs: [record.id], learnedMerchant: nil, learnedShop: nil)
    }

    /// 还钱：对得上一张没结清的欠条（同一个人、方向对得上、同币种）就 `IOUEngine.settle`；对不上记一张还款行。
    private static func payRepayment(_ draft: ReceiptDraft, amount: Double, actor: ChangeActor,
                                     context: ModelContext, now: Date) throws -> Payment {
        let who = cleanMerchant(draft.merchant) ?? L("别人", "someone")
        let rows = draft.entry == .gotBack ? IOUEngine.owedToMe(context: context) : IOUEngine.iOwe(context: context)
        let key = ShopNaming.foldKey(who)
        let cur = ReceiptRules.code(draft.currencyCode)
        if let row = rows.first(where: { ShopNaming.foldKey($0.who) == key && ReceiptRules.code($0.currency) == cur
                                         && $0.kind != .claim && $0.remaining >= amount - 0.004 }) {
            let record = try IOUEngine.settle(row.iouID, amount: amount, note: draft.note, context: context,
                                              actor: actor, now: now)
            let id = record.entityIDs.first { ReceiptRules.transaction($0, context: context)?.kind == .loanRepay }
                ?? record.entityIDs.first ?? UUID()
            return Payment(receiptID: id, debtIDs: [], recordIDs: [record.id], learnedMerchant: nil, learnedShop: nil)
        }
        let manager = TransactionManager(context: context)
        let tx = try manager.insertPaidReceipt(amount: draft.signedAmount ?? amount, currency: draft.currencyCode,
                                               merchant: who, date: draft.date, category: DefaultShops.bankCategoryName,
                                               note: draft.note, entryKind: .loanRepay, splitTag: nil, taxTag: nil,
                                               isOnline: draft.stickers.contains(.online), location: nil,
                                               warrantyUntil: nil, source: draft.source, now: now)
        let money = ReceiptFormat.exact(abs(tx.amount), tx.currencyCode)
        let title = draft.entry == .gotBack
            ? (zh: "\(who)还了 \(money)", en: "\(who) paid back \(money)")
            : (zh: "还了\(who) \(money)", en: "Paid \(who) back \(money)")
        let record = try commitWritten(tx, kind: .settleIOU, actor: actor, title: title, detail: nil, context: context)
        return Payment(receiptID: tx.id, debtIDs: [], recordIDs: [record.id], learnedMerchant: nil, learnedShop: nil)
    }

    /// 新小票的收尾：发事件 → 收章 → 记回执（落库）→ `historyChanged`。
    private static func commitWritten(_ tx: Transaction, kind: ChangeKind, actor: ChangeActor,
                                      title: (zh: String, en: String), detail: (zh: String, en: String)?,
                                      context: ModelContext) throws -> ChangeRecord {
        do {
            StreetEvents.post(.receiptWritten(tx), context: context)
            let awards = StampEngine.activeAwardIDs(sourceID: tx.id, context: context)
            var ops: [UndoOp] = [.deleteTransaction(id: tx.id)]
            if !awards.isEmpty { ops.append(.revokeAwards(awards)) }
            let record = try HistoryEngine.record(kind: kind, actor: actor, title: title, detail: detail,
                                                  undo: UndoPlan(ops: ops), entityIDs: [tx.id], awardIDs: awards,
                                                  context: context)
            StreetEvents.post(.historyChanged, context: context)
            return record
        } catch {
            // StampEngine 的处理器会自己 save：小票已经落库而回执没记上 ⇒ 删掉它（连同处理器发的章），不留半截账。
            let id = tx.id
            for award in StampEngine.awards(sourceID: id, context: context) { context.delete(award) }
            if tx.modelContext != nil { context.delete(tx) }
            try? context.save()
            StreetEvents.post(.receiptDeleted(id: id), context: context)
            throw error
        }
    }

    // MARK: - 改（39 / 40 / 58 / 60）

    /// 60 改金额：只改金额（符号跟原来的走），章不动。
    /// 别人付的那种（店里我的那份 + 一张我欠付钱那人的欠条，`IOUEngine.owedShare` 认）：两样一起改成同一个数，
    /// 交给 `IOUEngine.changeMine`（第三轮 S5，RULINGS F9-64；欠条还过一部分时的规矩、回执的样子都在那里）。
    /// 60 弹层和聊天里的 `propose_receipt_edit` 都走这里。
    @discardableResult
    static func editAmount(_ tx: Transaction, to amount: Double, context: ModelContext) throws -> ChangeRecord? {
        guard amount.isFinite, amount > 0 else { throw WriteError.noAmount }
        let before = TransactionSnapshot(tx)
        guard MoneyRounding.toMinorUnits(abs(tx.amount), code: tx.currencyCode).rounded()
                != MoneyRounding.toMinorUnits(amount, code: tx.currencyCode).rounded() else { return nil }
        if IOUEngine.owedShare(of: tx, context: context) != nil {
            let record = try IOUEngine.changeMine(of: tx.id, to: amount, context: context)
            StreetEvents.post(.historyChanged, context: context)   // 同下面普通小票那一支的收尾
            return record
        }
        // W11（RULINGS H5-108 ② ③）：还款 / 金库存取先过欠条 / 目标那一头的规矩（比欠的多、目标变负 ⇒ 抛，一个字节不写），
        // 写完再把结清 / 「存到了」对上账，记进同一条回执（撤销一次全退）。14 页的 60 和掌柜的两条路都走这里。
        let ious = IOUEngine.repaymentIOUs(tx, change: .amount(amount), context: context)
        let repayment = try IOUEngine.repaymentEffects(tx, change: .amount(amount), context: context)
        let vault = try VaultEngine.rowEffect(tx, newAmount: amount, context: context)
        let old = moneyText(tx)
        try TransactionManager(context: context).patchReceipt(tx, amount: amount)
        let new = moneyText(tx)
        let follow = followUp(tx, ious: ious, deletedID: nil, vault: vault, context: context)
        return try commitPatched(tx, before: before, kind: .editAmount,
                                 title: (zh: "改金额 \(tx.merchant) \(old) → \(new)", en: "Amount: \(tx.merchant) \(old) → \(new)"),
                                 detail: rowDetail(repayment: repayment, vault: vault), follow: follow, context: context)
    }

    /// W11：还款 / 存取改完之后跟着改的那几样（欠条与还款行的结清、目标的「存到了」）—— 已经改了，返回改之前的样子。
    struct FollowUp {
        var rows: [(tx: Transaction, before: TransactionSnapshot)] = []
        var goal: (goal: VaultGoal, before: VaultGoalSnapshot)?

        var undo: [UndoOp] {
            rows.map { .patchTransaction(before: $0.before) } + (goal.map { [.patchVaultGoal(before: $0.before)] } ?? [])
        }
        var entityIDs: [UUID] { rows.map(\.tx.id) + (goal.map { [$0.goal.id] } ?? []) }

        /// 记回执失败时退回去。
        func revert() {
            for (tx, before) in rows { before.apply(to: tx) }
            if let goal { goal.before.apply(to: goal.goal) }
        }
    }

    private static func followUp(_ tx: Transaction, ious: [UUID], deletedID: UUID?, vault: VaultEngine.RowEffect?,
                                 context: ModelContext) -> FollowUp {
        let now = StreetClock.now()
        return FollowUp(rows: IOUEngine.resettle(relevant: ious, deletedID: deletedID, skip: tx.id, context: context, now: now),
                        goal: VaultEngine.realign(vault, context: context, now: now))
    }

    /// W11：回执小字（52 屏）—— 欠条重新挂回 / 还清、目标摘掉 / 盖上「存到了」时照实写一句；都没有 = nil。
    private static func rowDetail(repayment: [IOUEngine.RowEffect], vault: VaultEngine.RowEffect?) -> (zh: String, en: String)? {
        if let e = repayment.first(where: \.reopens) {
            let left = BankKit.money(e.leftAfter, e.currency)
            return (zh: "欠条重新挂回 · 还剩 \(left)", en: "IOU reopened · \(left) left")
        }
        if repayment.contains(where: \.settles) { return (zh: "结清了 · 欠条摘下", en: "Settled · IOU cleared") }
        if let v = vault, let name = v.goalName {
            if v.unmarks { return (zh: "\(AssistantWriteToolsReceiptCopy.zhName(name))没存够了 · 接着存", en: "\(name) is short again · saving resumes") }
            if v.marks { return (zh: "存到了 · \(name)", en: "Goal reached · \(name)") }
        }
        return nil
    }

    /// 40 改时间：只改 `date`（账本那一格跟着挪；章跟着小票那天走、不收不发）。
    @discardableResult
    static func editTime(_ tx: Transaction, to date: Date, context: ModelContext) throws -> ChangeRecord? {
        let before = TransactionSnapshot(tx)
        guard abs(tx.date.timeIntervalSince(date)) >= 1 else { return nil }
        // W11：没挂欠条的旧还款按日子先借先还 —— 改日子可能换一张欠条分，同改金额一样先预演、写完对结清（挂着欠条的不受日子影响）。
        let ious = IOUEngine.repaymentIOUs(tx, change: .date(date), context: context)
        let repayment = try IOUEngine.repaymentEffects(tx, change: .date(date), context: context)
        let old = "\(ReceiptFormat.dot(tx.date)) \(ReceiptFormat.hm(tx.date))"
        try TransactionManager(context: context).patchReceipt(tx, date: date)
        let new = "\(ReceiptFormat.dot(date)) \(ReceiptFormat.hm(date))"
        let follow = followUp(tx, ious: ious, deletedID: nil, vault: nil, context: context)
        return try commitPatched(tx, before: before, kind: .editTime,
                                 title: (zh: "改时间 \(tx.merchant) \(old) → \(new)", en: "Time · \(tx.merchant) \(old) → \(new)"),
                                 detail: rowDetail(repayment: repayment, vault: nil), follow: follow, context: context)
    }

    /// 39 改备注：写了一句（第一次）StampEngine 再发一枚「写了一句」的章；清空不收（改不扣）。
    @discardableResult
    static func editNote(_ tx: Transaction, to note: String?, context: ModelContext) throws -> ChangeRecord? {
        let clean = TransactionManager.normalizedNote(note)
        guard clean != TransactionManager.normalizedNote(tx.note) else { return nil }
        let before = TransactionSnapshot(tx)
        try TransactionManager(context: context).patchReceipt(tx, note: .some(clean))
        let detail = clean.map { (zh: "「\($0)」", en: "\"\($0)\"") }
        return try commitPatched(tx, before: before, kind: .editNote,
                                 title: (zh: "改备注 \(tx.merchant) \(moneyText(tx))", en: "Note · \(tx.merchant) \(moneyText(tx))"),
                                 detail: detail, context: context)
    }

    /// A6 PHOTO 一行：加 / 换 / 去掉小票的照片（1.1；`photo` 是已经存进 `PhotoStore` 的新文件名，nil = 去掉）。
    /// 照 `editNote` 的姿势：快照 → 改 `photoFileName` → `commitPatched` → 回执（载荷 `.patchTransaction(before:)`，撤销照片跟着快照回来）。**不发章**。
    /// 回执标题三种：原来没照片（nil 或文件已经不在）= 「加照片」；原来有、换成新的 =「换照片」；去掉 =「去掉照片」。
    /// 旧照片文件**不删**（撤销要拿得回来；以后由清理那一步管）。写不进去的调用方负责删这一趟刚存的那张（`ReceiptPhotoRow.commit`）。
    /// 题 366 B：加 / 换成新照片时，这张小票贴着「保」、指回它的保修件还没有照片（nil 或文件不在）⇒ 同一趟把同一个文件名补给它，
    /// 记在同一条回执里（`.patchWarrantyPhoto`，撤销一起退；不看过没过保修期、收没收起）；保修件已经有照片不动，去掉小票照片也不动保修件。
    /// 题 462 B：换照片时，保修件拿的正好是小票原来那张（文件名相同）⇒ 也跟着换成新的（同一条回执、同一种载荷，撤销一起退）；保修件是别的照片不动。
    @discardableResult
    static func editPhoto(_ tx: Transaction, to photo: String?, context: ModelContext) throws -> ChangeRecord? {
        let clean = photo?.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = (clean?.isEmpty ?? true) ? nil : clean
        guard new != tx.photoFileName else { return nil }
        let had = PhotoAttachState.resolve(tx.photoFileName).hasPhoto
        let old = tx.photoFileName                      // 换之前小票上那张（题 462 B：保修件拿的正好是它 ⇒ 跟着换）
        let before = TransactionSnapshot(tx)
        try TransactionManager(context: context).patchReceipt(tx, photoFileName: .some(new))
        var fills: [WarrantyPhotoFill] = []
        if let new, tx.warrantyUntil != nil {
            let linked = (try? context.fetch(StickerEngine.warrantyDescriptor(forReceipt: tx.id))) ?? []
            for item in linked where !PhotoAttachState.resolve(item.photoFileName).hasPhoto || (old != nil && item.photoFileName == old) {
                fills.append(WarrantyPhotoFill(item: item, before: item.photoFileName, after: new))
                item.photoFileName = new
            }
        }
        let money = moneyText(tx)
        let title: (zh: String, en: String)
        if new == nil {
            title = (zh: "去掉照片 \(tx.merchant) \(money)", en: "Photo removed · \(tx.merchant) \(money)")
        } else if had {
            title = (zh: "换照片 \(tx.merchant) \(money)", en: "Photo replaced · \(tx.merchant) \(money)")
        } else {
            title = (zh: "加照片 \(tx.merchant) \(money)", en: "Photo added · \(tx.merchant) \(money)")
        }
        return try commitPatched(tx, before: before, kind: .editPhoto, title: title, detail: nil, fills: fills, context: context)
    }

    /// 题 366 B：同一趟补了照片的保修件（记下它原来那一格，撤销只退这一格；失败时退回去）。
    private struct WarrantyPhotoFill {
        let item: WarrantyItem
        let before: String?
        let after: String
        var undo: UndoOp { .patchWarrantyPhoto(id: item.id, after: after, before: before) }
    }

    /// 58 换店：小票换到 `shop`；`remember` 开着再记一条你定的规则（`RulesEngine.set(userDefined: true)`，各自一条回执）。
    /// 返回记下的回执（换店那条在前）。什么都没变返回空。
    @discardableResult
    static func editShop(_ tx: Transaction, to shop: TransactionCategory, remember: Bool,
                         context: ModelContext) throws -> [ChangeRecord] {
        var out: [ChangeRecord] = []
        if !ReceiptRules.sameShop(tx.category, shop.name) {
            let before = TransactionSnapshot(tx)
            let from = ReceiptCopy.shopLabel(canonical: tx.category, lang: "zh-Hans")
            let fromEn = ReceiptCopy.shopName(canonical: tx.category, lang: "en")
            try TransactionManager(context: context).patchReceipt(tx, category: shop.name)
            let record = try commitPatched(tx, before: before, kind: .editShop,
                                           title: (zh: "换店 \(tx.merchant) \(from) → \(ReceiptCopy.shopLabel(shop, lang: "zh-Hans"))",
                                                   en: "Moved \(tx.merchant) \(fromEn) → \(ReceiptCopy.shopName(shop, lang: "en"))"),
                                           context: context)
            StreetEvents.post(.shopsChanged, context: context)
            out.append(record)
        }
        if remember, !TransactionManager.normalizeMerchant(tx.merchant).isEmpty,
           let rule = try? RulesEngine.set(merchant: tx.merchant, shop: shop, userDefined: true, moveHistory: false,
                                           context: context) {
            out.append(rule)
        }
        return out
    }

    /// 改过的收尾：发 `receiptPatched` → 收这一下新发的章（写了一句）→ 记回执 → `historyChanged`。失败把字段退回去。
    private static func commitPatched(_ tx: Transaction, before: TransactionSnapshot, kind: ChangeKind,
                                      title: (zh: String, en: String), detail: (zh: String, en: String)? = nil,
                                      follow: FollowUp = FollowUp(), fills: [WarrantyPhotoFill] = [],
                                      context: ModelContext) throws -> ChangeRecord {
        let had = Set(StampEngine.activeAwardIDs(sourceID: tx.id, context: context))
        do {
            StreetEvents.post(.receiptPatched(tx), context: context)
            for (row, _) in follow.rows { StreetEvents.post(.receiptPatched(row), context: context) }
            let issued = StampEngine.activeAwardIDs(sourceID: tx.id, context: context).filter { !had.contains($0) }
            var ops: [UndoOp] = [.patchTransaction(before: before)] + follow.undo + fills.map(\.undo)
            if !issued.isEmpty { ops.append(.revokeAwards(issued)) }
            let record = try HistoryEngine.record(kind: kind, actor: .me, title: title, detail: detail,
                                                  undo: UndoPlan(ops: ops),
                                                  entityIDs: [tx.id] + follow.entityIDs + fills.map(\.item.id), awardIDs: issued,
                                                  context: context)
            StreetEvents.post(.historyChanged, context: context)
            return record
        } catch {
            for fill in fills { fill.item.photoFileName = fill.before }
            follow.revert()
            before.apply(to: tx)
            try? context.save()
            StreetEvents.post(.receiptPatched(tx), context: context)
            throw error
        }
    }

    // MARK: - 删（47）

    /// 删一张小票。AA 小票（有指回它的欠条）连带删掉**一笔还款都没有**的那几张欠条，还过钱的留着
    /// （用户 2026-10-01 裁定「支出没了欠账不能留」；判据与确认面上的点名见 `IOUEngine.deleteCascade`）。
    /// 小票、欠条、章记进**同一条**回执：一次撤销全部回来。非 AA 的小票行为与 X1 之前一个字不变。
    /// W11（RULINGS H5-108 ② ③ ④）：还款 / 金库存取先过欠条 / 目标那一头的规矩（目标变负 ⇒ 抛，一个字节不写），删完把结清 /
    /// 「存到了」对上账、记进同一条回执；进账（含工资）只删这一行，它当时自动存进金库的那几张留着（④ A，和以前一样）。
    @discardableResult
    static func delete(_ tx: Transaction, context: ModelContext) throws -> ChangeRecord {
        let id = tx.id
        let ious = IOUEngine.repaymentIOUs(tx, change: .delete, context: context)
        let repayment = try IOUEngine.repaymentEffects(tx, change: .delete, context: context)
        let vault = try VaultEngine.rowEffect(tx, newAmount: nil, context: context)
        let cascade = IOUEngine.deleteCascade(of: id, context: context)
        let debts = cascade.removedIDs.compactMap { ReceiptRules.transaction($0, context: context) }
        let ids = ([id] + debts.map(\.id)).flatMap { StampEngine.activeAwardIDs(sourceID: $0, context: context) }
        let snapshot = TransactionSnapshot(tx)
        let debtSnapshots = debts.map(TransactionSnapshot.init)
        let money = moneyText(tx)
        let manager = TransactionManager(context: context)
        try manager.removeReceipt(tx)
        do {
            for debt in debts { try manager.removeReceipt(debt) }
        } catch {
            context.rollback()
            throw error
        }
        let follow = followUp(tx, ious: ious, deletedID: id, vault: vault, context: context)
        do {
            for removed in [id] + debts.map(\.id) { StreetEvents.post(.receiptDeleted(id: removed), context: context) }
            for (row, _) in follow.rows { StreetEvents.post(.receiptPatched(row), context: context) }
            var ops: [UndoOp] = ([snapshot] + debtSnapshots).map { .restoreTransaction($0) } + follow.undo
            if !ids.isEmpty { ops.append(.restoreAwards(ids)) }
            let suffix = cascade.recordSuffix
            let extra = rowDetail(repayment: repayment, vault: vault).map { (zh: " · \($0.zh)", en: " · \($0.en)") }
            let record = try HistoryEngine.record(kind: .deleteReceipt, actor: .me,
                                                  title: (zh: "删了 \(snapshot.merchant) \(money)",
                                                          en: "Deleted \(snapshot.merchant) \(money)"),
                                                  detail: (zh: "\(ReceiptCopy.shopLabel(canonical: snapshot.category, lang: "zh-Hans")) · \(ReceiptFormat.dot(snapshot.date))\(suffix?.zh ?? "")\(extra?.zh ?? "")",
                                                           en: "\(ReceiptCopy.shopName(canonical: snapshot.category, lang: "en")) · \(ReceiptFormat.monthDay(snapshot.date, lang: "en"))\(suffix?.en ?? "")\(extra?.en ?? "")"),
                                                  undo: UndoPlan(ops: ops), entityIDs: [id] + debts.map(\.id) + follow.entityIDs, awardIDs: ids,
                                                  context: context)
            StreetEvents.post(.historyChanged, context: context)
            return record
        } catch {
            // 回执没记上：把小票、欠条和章放回去（StampEngine 的处理器已经 save 过收章）。
            context.rollback()
            for s in [snapshot] + debtSnapshots where ReceiptRules.transaction(s.id, context: context) == nil {
                s.insert(into: context)
            }
            try? StampEngine.restore(awardIDs: ids, context: context)
            try? context.save()
            throw error
        }
    }

    // 64 贴好 → `StickerEngine.applyStickers`（R3：REASON 写 taxNote；U2 原来这里那份拿 REASON 和小票备注比，拆成两格后会写丢，总控 11-09 删）

    // MARK: - 撤销

    /// 撤销一条回执（52 / 08 / 14 的「撤销」）。
    @discardableResult
    static func undo(_ record: ChangeRecord, context: ModelContext) throws -> ChangeRecord {
        try HistoryEngine.undo(record, context: context)
    }

    /// 08 / 19「撤销」：把这次付款退回去（连同顺手学的规则，后记的先撤）。
    /// FX-E：动手之前整组预问（`HistoryEngine.groupRefusal`：问第 i 条时把比它新的当作已撤）—— 任何一条撤不了 ⇒ 一条都不撤，
    /// 抛那一条的错（撞车的是 `.conflict`，覆盖层用 `undoConflictLine` 照实说那句）。原来倒着逐条撤、中途被拒会只撤一半（规则退了、付款还在）。
    /// 结构上已经撤不了的（在回执页先撤了规则那条）照旧跳过。
    static func undoPayment(receiptID: UUID, context: ModelContext) throws {
        var records: [ChangeRecord] = []
        if let p = lastPayment, p.receiptID == receiptID {
            records = p.recordIDs.compactMap { HistoryEngine.record(id: $0, context: context) }
        } else if let r = latestStructural(touching: receiptID, context: context) {
            records = [r]
        }
        guard !records.isEmpty else { throw WriteError.notFound }
        let group = records.filter { HistoryEngine.canUndo($0) }
        if let refusal = HistoryEngine.groupRefusal(group, context: context) { throw refusal.error }
        for r in group.reversed() {
            try HistoryEngine.undo(r, context: context)
        }
        if lastPayment?.receiptID == receiptID { lastPayment = nil }
    }

    /// 14 屏底下「撤销」那颗钮撤哪一条：最近一条结构上能撤、动过这张小票的回执；它撤不干净（判定拒绝：AA 小票的欠条收过钱、
    /// 欠条之后又有还款 …）⇒ nil，钮不给按（FXC-NOTES ⑤-5 的那个例外）。⛔ 不跳到更早的一条（FX-E）：钮撤的就是最近那件事。
    static func latestRecord(touching receiptID: UUID, context: ModelContext) -> ChangeRecord? {
        guard let record = latestStructural(touching: receiptID, context: context),
              HistoryEngine.canUndo(record, context: context) else { return nil }
        return record
    }

    /// 最近一条结构上能撤、动过这张小票的回执（不问判定）。同一刻记的（钉着钟的夹具 / 测试里时刻相同）按写入先后，后写的算最近 ——
    /// 与判定里「之后」的次序一致（`HistoryUndoAudit` 按 `persistentModelID`）。
    private static func latestStructural(touching receiptID: UUID, context: ModelContext) -> ChangeRecord? {
        HistoryEngine.recent(limit: 200, context: context)
            .filter { HistoryEngine.canUndo($0) && $0.entityIDs.contains(receiptID) }
            .max { a, b in a.at != b.at ? a.at < b.at : a.persistentModelID < b.persistentModelID }
    }

    // MARK: - 小工具

    /// 回执里的金额：绝对值，钱进来的前面带「+」。
    static func moneyText(_ tx: Transaction) -> String {
        let text = ReceiptFormat.exact(abs(tx.amount), tx.currencyCode)
        return tx.amount < 0 ? "+" + text : text
    }
}

extension ReceiptRules {
    /// 按 id 取一张小票。
    static func transaction(_ id: UUID, context: ModelContext) -> Transaction? {
        var descriptor = FetchDescriptor<Transaction>(predicate: #Predicate<Transaction> { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
}
