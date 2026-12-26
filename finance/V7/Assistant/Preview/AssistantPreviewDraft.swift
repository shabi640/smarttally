//
//  AssistantPreviewDraft.swift
//  finance · v7 AI 接口批 · 草稿卡：登记、付款、「改一下」去进店页再付款（单元 C1；契约 §2.12「草稿卡的付款」那三条）
//
//  `propose_receipt`（带工具那条路）和掌柜引擎的 `.draft`（A3 的 `KeeperChatMapper`）都走 `registerDraft`：两条路的卡和钮是同一套。
//  · 「付款」：先过进店页同一套校验（`ShopPayModel.canPay`：金额 > 0；店里的小票要有店、店还开着；AA 要分得开），
//    再 `ReceiptWriter.pay(draft, shop:, learn:)` —— 写的是**卡上现在的那份**（用户点了候选店会改 `draft.shopID`，开关改 `learnRule`）。
//  · 「改一下」：`editRoute` 记下这张卡正在进店页上改，回要 push 的那一页（`.shopPay(shopID:draft:)`）；
//    在那一页付款 → `ShopPayModel.pay` 调 `pagePaid` → 这张预览了结成 `edited_applied`，返回里是页上存下去的**最终值**；
//    从那一页返回什么都不报（不算「算了」，卡继续等）。
//  · 进店页自己写库（那一页的打印覆盖层照旧出，契约 §0.4 第 2 条）；`pagePaid` 只把写好的那一张报回来，⛔ 不再写一次。
//  · 第四轮 W3（审查清单 D5）：工资进账顺带的发工资后自动存，返回里多一格 `auto_saved`（`autoSaved`，读真写下的那几张）。
//

import Foundation
import SwiftData

extension AssistantPreviewStore {

    /// 卡的指针（登记时还没有卡：id 要先发出来才能建卡）。
    private final class DraftHolder {
        weak var card: KeeperDraftCardModel?
        /// 掌柜引擎那条路办成之后那一句（`apply` 里按写下的那张拼好，`say` 回调来取）。
        var paidLine: String?
    }

    /// 登记一张草稿卡：发号、建卡、挂上、摆进这一轮（`turn` 为 nil 时不摆，无界面入口照样能 `resolve`）。
    /// - Parameters:
    ///   - learnRule: 「以后 X 都记到这家店」开着没有；nil = 卡上不印这一行（没有商户、钱庄的、AA 的、店是按规则认出来的）。
    ///   - candidateShopIDs: 缺店时的候选店（≤ 3）；空 = 店已经定了。
    ///   - keeperSays: 掌柜引擎那条路传 true：了结（与 4 分钟提醒）之后这一轮的 `say` 由存储换掉；带工具那条路 false（答句模型写）。
    @discardableResult
    func registerDraft(_ draft: ReceiptDraft, learnRule: Bool?, candidateShopIDs: [UUID] = [], utterance: String,
                       context: ModelContext, now: Date, lang: String, turn: KeeperChatTurn?,
                       keeperSays: Bool = false, tool: AssistantToolName = .proposeReceipt) -> KeeperDraftCardModel {
        let holder = DraftHolder()
        let say: Say? = keeperSays ? AssistantPreviewStore.keeperSay(applied: { _ in holder.paidLine }, lang: lang) : nil
        let id = register(tool: tool, surface: .chat, target: AssistantPreviewDraftPay.targetJSON(draft),
                          changed: AssistantPreviewDraftPay.summaryJSON(draft, lang: lang),
                          now: now, turn: turn, lang: lang, say: say) { [weak self] final in
            let at = self?.applyingAt ?? StreetClock.now()
            if let final {
                return try AssistantPreviewDraftPay.outcome(fromPage: final, context: context, now: at, lang: lang,
                                                             paidLine: &holder.paidLine)
            }
            guard let card = holder.card else { throw AssistantPreviewFailure(AssistantPreviewCopy.notWritten(lang)) }
            return try AssistantPreviewDraftPay.pay(card.draft, learn: card.learnRule ?? false, context: context, now: at,
                                                    lang: lang, paidLine: &holder.paidLine)
        }
        let card = KeeperDraftCardModel(previewID: id, draft: draft, learnRule: learnRule,
                                        candidateShopIDs: Array(candidateShopIDs.prefix(AssistantLimits.maxCandidates)),
                                        utterance: utterance)
        holder.card = card
        attach(id, draft: card)
        turn?.add(.draft(card))
        return card
    }

    /// 草稿卡「改一下」（F5 的 `KeeperChatActions.edit` 接这里，拿到的那一页 `router.push`）：记下这张卡正在进店页上改。
    /// 卡已经了结 / 不是草稿卡 ⇒ nil（什么都不跳）。
    func editRoute(_ previewID: String) -> STRoute? {
        guard outcome(previewID) == nil, let card = draftCard(previewID) else { return nil }
        let draft = card.draft
        editing.removeAll { $0.previewID == previewID }
        editing.append((previewID, draft))
        return .shopPay(shopID: draft.shopID, draft: draft)
    }

    /// 进店页付款成功之后（`ShopPayModel.pay` 调）：这一页是从某张草稿卡「改一下」进来的，就把那张预览了结成 `edited_applied`，
    /// 回报页上存下去的最终值。不是从卡进来的（手动进店、旧的掌柜带路）⇒ nil，什么都不做。
    /// 卡在页上那段时间过期了（或刚好过了期限）也照实报成 `edited_applied`：钱是用户在页上自己付的（FX-B · R1-8，`settlePaidOnPage`）。
    /// N5（N3 交接）：页上可能改了「谁付的」—— 报回去的不看打开时的草稿，按库里真写下的欠条认方向和付钱的人
    /// （`AssistantPreviewDraftPay.outcome`：别人付的回执卡夹「我欠」、给模型的 `paid_by`）；人数只在付钱的人和我的那份都没改时沿用打开时的。
    @discardableResult
    func pagePaid(openedWith draft: ReceiptDraft?, payment: ReceiptWriter.Payment, now: Date) -> AssistantPreviewOutcome? {
        guard let draft, let hit = editing.last(where: { $0.draft == draft }) else { return nil }
        var final = AssistantPreviewDraftPay.finalJSON(payment)
        if let aa = draft.aa, case .object(var o) = final {
            o["opened_payer"] = aa.payerName.map(AssistantJSON.string) ?? .null
            o["opened_mine"] = .number(aa.mine)
            o["opened_people"] = .number(Double(aa.people))
            final = .object(o)
        }
        return settlePaidOnPage(hit.previewID, final: final, now: now)
    }
}

/// 草稿卡付款的那几步（纯函数 + 写入，`registerDraft` 的 `apply` 调）。
@MainActor
enum AssistantPreviewDraftPay {

    /// 付款前的检查（与 `ShopPayModel.canPay` 同一套）+ 落库前再看一眼店还在不在、开没开。通过了回那家店（钱庄那几种 = nil）。
    static func check(_ draft: ReceiptDraft, context: ModelContext, now: Date, lang: String) throws -> TransactionCategory? {
        guard let amount = draft.amount, amount.isFinite, amount > 0, amount < 1e12 else {
            throw AssistantPreviewFailure(AssistantPreviewCopy.amountInvalid(lang))
        }
        guard draft.date < KeeperFacts.endOfToday(now) else { throw AssistantPreviewFailure(AssistantPreviewCopy.futureDate(lang)) }
        guard draft.entry == .spend else { return nil }
        guard let id = draft.shopID else { throw AssistantPreviewFailure(AssistantPreviewCopy.pickShopFirst(lang)) }
        guard let shop = ShopsEngine.shop(id: id, context: context) else {
            throw AssistantPreviewFailure(AssistantPreviewCopy.shopGone(lang), changedAfterPreview: true)
        }
        guard !shop.isClosed else {
            throw AssistantPreviewFailure(AssistantPreviewCopy.shopClosed(ReceiptCopy.shopLabel(shop, lang: lang), lang),
                                          changedAfterPreview: true)
        }
        // N5：谁付的都问 N3 的 `isWritable`（原来写死 `payerIsMe: true`，「只知道我的那份」会被判分不开）。
        if let aa = draft.aa, !aa.isWritable(currency: draft.currencyCode) {
            throw AssistantPreviewFailure(AssistantPreviewCopy.aaInvalid(lang))
        }
        return shop
    }

    /// 草稿卡「付款」：检查 → `ReceiptWriter.pay` → 结果。`learn` 只对店里的普通小票、有商户时生效（同进店页 `showsLearn`）。
    static func pay(_ draft: ReceiptDraft, learn: Bool, context: ModelContext, now: Date, lang: String,
                    paidLine: inout String?) throws -> AssistantPreviewOutcome {
        let shop = try check(draft, context: context, now: now, lang: lang)
        let hasMerchant = !(draft.merchant ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let learns = learn && draft.entry == .spend && draft.aa == nil && hasMerchant
        let payment = try ReceiptWriter.pay(draft, shop: shop, learn: learns, context: context, now: now)
        return outcome(payment, context: context, now: now, lang: lang, paidLine: &paidLine, people: draft.aa?.people)
    }

    /// 进店页付过了（`pagePaid` 带来的 `final`）：按写下的那张拼结果，⛔ 不再写。
    static func outcome(fromPage final: AssistantJSON, context: ModelContext, now: Date, lang: String,
                        paidLine: inout String?) throws -> AssistantPreviewOutcome {
        guard let receipt = final["receipt_id"]?.stringValue.flatMap(UUID.init(uuidString:)) else {
            throw AssistantPreviewFailure(AssistantPreviewCopy.notWritten(lang))
        }
        let ids: (String) -> [UUID] = { key in (final[key]?.arrayValue ?? []).compactMap { $0.stringValue.flatMap(UUID.init(uuidString:)) } }
        let payment = ReceiptWriter.Payment(receiptID: receipt, debtIDs: ids("debt_ids"), recordIDs: ids("record_ids"),
                                            learnedMerchant: final["learned_merchant"]?.stringValue,
                                            learnedShop: final["learned_shop"]?.stringValue)
        // 人数：页上没改付钱的人、也没改我的那份，才沿用打开时草稿的人数（别人付的 AA 库里不记人数）。
        var people: Int?
        if let opened = final["opened_people"]?.doubleValue,
           let written = owedShare(payment, context: context),
           final["opened_payer"]?.stringValue == written.payer,
           let mine = final["opened_mine"]?.doubleValue, abs(mine - written.mine) < 0.005 {
            people = Int(opened)
        }
        // S3：别人付的 AA 现在把一共 / 几个人记在库里（`OwedShareFacts`）—— 页上补了 / 改了（117）、换了付钱的人，都以库里的为准。
        if let facts = IOUEngine.owedShare(of: receipt, context: context)?.facts { people = facts.people }
        return outcome(payment, context: context, now: now, lang: lang, paidLine: &paidLine, people: people)
    }

    /// `pagePaid` 交给 `resolve` 的 `final`：写下的那张、回执、欠条、学的规则（只在 App 里流转，模型碰不到）。
    static func finalJSON(_ payment: ReceiptWriter.Payment) -> AssistantJSON {
        .compact([("receipt_id", .string(payment.receiptID.uuidString)),
                  ("record_ids", .array(payment.recordIDs.map { .string($0.uuidString) })),
                  ("debt_ids", .array(payment.debtIDs.map { .string($0.uuidString) })),
                  ("learned_merchant", payment.learnedMerchant.map(AssistantJSON.string)),
                  ("learned_shop", payment.learnedShop.map(AssistantJSON.string))])
    }

    /// 写好之后给模型的那一份（规格 `propose_receipt` 的返回：`receipt` 是存下去的最终值、`record_id`、`debts`、`learned_rule`）
    /// 和回执卡那一行（稿图 74：「星巴克 £32.00 → 咖啡铺」「No.0412 · 14:03 · 本月 £73.80」「+1 章」）。
    /// `people`：别人付的 AA 有几个人（库里不记，草稿卡那条路从草稿来；nil = 不印人数）。
    static func outcome(_ payment: ReceiptWriter.Payment, context: ModelContext, now: Date, lang: String,
                        paidLine: inout String?, people: Int? = nil) -> AssistantPreviewOutcome {
        let tx = ReceiptRules.transaction(payment.receiptID, context: context)
        let record = payment.recordIDs.first.flatMap { HistoryEngine.record(id: $0, context: context) }
        var fields: [String: AssistantJSON] = [:]
        if let tx { fields["receipt"] = AssistantRow.json(tx, lang: lang) }
        if let first = payment.recordIDs.first { fields["record_id"] = .string(AssistantRecordRef.short(first)) }
        if !payment.debtIDs.isEmpty { fields["debts"] = .number(Double(payment.debtIDs.count)) }
        if let merchant = payment.learnedMerchant, let shop = payment.learnedShop {
            fields["learned_rule"] = ["merchant": .string(merchant), "shop": .string(ShopNaming.displayName(canonical: shop, lang: lang))]
        }
        let auto = autoSaved(payment, context: context)
        if !auto.isEmpty { fields["auto_saved"] = .array(auto) }
        var stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampLogged(lang),
                                        title: record.map { L(zh: $0.titleZh, en: $0.titleEn, lang) } ?? "",
                                        receiptID: tx?.id)
        // 第六轮 R6B（稿图 197 / 205）：不是主币种的，小字里时刻后面多一截黑色加粗的「JPY 日元」（别人付的 AA 加在「小李付的」后面）；主币种 nil、小字逐字不变。
        let cur = tx.flatMap { AssistantPreviewCopy.receiptCurrency($0.currencyCode, home: StreetSettings.homeCurrency, lang) }
        if let tx {
            let money = ReceiptWriter.moneyText(tx)
            stub.subBold = cur.map { [$0] } ?? []
            let stamps = StampEngine.activeAwardIDs(sourceID: tx.id, context: context).count
            stub.gain = AssistantPreviewCopy.gain(stamps, lang)
            if ReceiptRules.isShopReceipt(tx) {
                // 店的写法照稿图 74：中文「→ 咖啡铺」、英文「→ Coffee」（第五轮 R5B 跟进：原来中文印「→ 咖啡」，`KeeperStubCopy.shopInTitle`）。
                let shop = KeeperStubCopy.shopInTitle(canonical: tx.category, lang: lang)
                stub.title = "\(tx.merchant) \(money) → \(shop)"
                let month = KeeperFacts.shopMonth(shopName: tx.category, currency: tx.currencyCode, now: now, context: context)
                let inPeriod = KeeperFacts.period(containing: now)
                let counts = tx.date >= inPeriod.start && tx.date < inPeriod.end
                stub.sub = AssistantPreviewCopy.paidSub(number: ReceiptRules.receiptNumber(of: tx, context: context),
                                                        time: STDates.hm(tx.date),
                                                        monthTotal: counts ? STMoney.exact(month.total, tx.currencyCode) : nil,
                                                        currency: cur, lang)
                paidLine = AssistantPreviewCopy.paidSay(merchant: tx.merchant, money: money, shop: tx.category, lang)
            } else {
                stub.sub = AssistantPreviewCopy.bankSub(time: STDates.hm(tx.date), currency: cur, lang)
                if !stub.title.isEmpty { paidLine = AssistantPreviewCopy.paidSay(title: stub.title, lang) }
            }
        }
        // 别人付的 AA（N5，稿图 94）：标题夹「我欠」、小字说谁付的和怎么还；返回里给 `paid_by`（页上改了付钱的人也照实报）。
        if let tx, let owed = owedShare(payment, context: context), ReceiptRules.isShopReceipt(tx) {
            let code = tx.currencyCode
            let tag = AssistantPreviewCopy.owedShareTitle(merchant: tx.merchant, mine: STMoney.compact(owed.mine, code),
                                                          shop: tx.category, payer: owed.payer, lang)
            stub.titleTag = tag
            stub.title = tag.plain(lang)
            // 不是主币种：小字两行（第一行「AA 4 人 · 小李付的 · JPY 日元」只有币种加粗、第二行「还了说「还小李 3000 日元」」）；主币种照旧一行。
            stub.sub = AssistantPreviewCopy.owedShareSub(people: people, payer: owed.payer,
                                                         say: KeeperBankCopy.chipAmount(owed.mine, code), currency: cur,
                                                         repayName: cur == nil ? nil : AssistantPreviewCopy.repayCurrencyName(code, lang), lang)
            stub.subBold = cur.map { [$0] } ?? []
            paidLine = AssistantPreviewCopy.owedShareSay(mine: STMoney.compact(owed.mine, code), shop: tx.category,
                                                         payer: owed.payer, lang)
            fields["paid_by"] = .string(owed.payer)
        } else if !payment.debtIDs.isEmpty, tx.map(ReceiptRules.isShopReceipt) == true {
            fields["paid_by"] = .string("me")
        }
        if stub.title.isEmpty { stub.title = tx.map { "\($0.merchant) \(ReceiptWriter.moneyText($0))" } ?? "" }
        // 回执卡上的「撤销」撤这次付款记下的全部回执（顺手学的规则、AA 上的税 / 保），同 08 屏 `undoPayment`（R1-3）。
        return AssistantPreviewOutcome(.applied, fields: fields, recordID: payment.recordIDs.first, recordIDs: payment.recordIDs, stub: stub)
    }

    /// 工资进账顺带写下的发工资后自动存（W3 · 清单 D5）：这次付款那条进账回执（`addIncome`）里、挂在金库目标上的自动存小票，
    /// 每张一项 `{goal, amount}`（金额正数、币种同那张进账）。原来返回里一个字都没有，模型说不出钱已经挪进了金库。
    static func autoSaved(_ payment: ReceiptWriter.Payment, context: ModelContext) -> [AssistantJSON] {
        guard let first = payment.recordIDs.first, let record = HistoryEngine.record(id: first, context: context),
              record.changeKind == .addIncome else { return [] }
        return record.entityIDs.compactMap { ReceiptRules.transaction($0, context: context) }
            .filter { $0.source == ReceiptSource.autoSave && $0.vaultGoalID != nil }
            .map { tx in
                let goal = tx.vaultGoalID.flatMap { VaultEngine.goal(id: $0, context: context)?.name } ?? tx.merchant
                return ["goal": .string(goal), "amount": .number(MoneyRounding.round(abs(tx.amount), to: tx.currencyCode))]
            }
    }

    /// 这次付款写下的是不是「我欠付钱那人」的一份（别人付的 AA / 只知道我的那份）：欠条只有一张、方向是我欠。
    static func owedShare(_ payment: ReceiptWriter.Payment, context: ModelContext) -> (payer: String, mine: Double)? {
        guard payment.debtIDs.count == 1, let id = payment.debtIDs.first,
              let row = IOUEngine.row(id, context: context), row.direction == .iOwe, row.kind == .split else { return nil }
        return (row.who, row.original)
    }

    /// 评测出口里的 `target`（新的一笔没有对象：给 `entry`）。
    static func targetJSON(_ draft: ReceiptDraft) -> AssistantJSON {
        ["entry": .string(draft.entry.rawValue)]
    }

    /// 评测出口里的 `changed`（这张草稿要写什么）。
    static func summaryJSON(_ draft: ReceiptDraft, lang: String) -> AssistantJSON {
        .compact([("amount", draft.amount.map(AssistantJSON.number)),
                  ("cur", .string(draft.currencyCode.uppercased())),
                  ("merchant", draft.merchant.map(AssistantJSON.string)),
                  ("shop", draft.shopName.map { .string(ShopNaming.displayName(canonical: $0, lang: lang)) }),
                  ("date", .string(StreetClock.dayKey(draft.date))),
                  ("people", draft.aa.map { .number(Double($0.people)) })])
    }
}
