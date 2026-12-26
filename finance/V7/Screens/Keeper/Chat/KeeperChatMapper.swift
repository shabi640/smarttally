//
//  KeeperChatMapper.swift
//  finance · v7 AI 接口批 · 掌柜引擎的回法 → 会话流里的块（单元 A3；契约 docs/v7/ai/AI-CONTRACTS.md §0.1、§2.5、§2.12）
//
//  掌柜引擎（规则 / 端侧 / 云端抽取，`KeeperEngine`）对一句话的六种回法，换成这一轮的「一句 + 几块」：
//    .say        → 掌柜一句
//    .followUp   → 一句问话 + 一排追问贴纸（会改东西的那张荧光黄）
//    .answer     → 掌柜一句（引擎的事实句）+ 答案卡（小标题、大数、句首那一截、命中的小票、追问贴纸）
//    .draft      → 掌柜带路那句 + 草稿卡（先在预览存储登记：按「付款」才 `ReceiptWriter.pay`）
//    .proposal   → 确认小票（先登记：按「好」才 `engine.apply`）
//    .unavailable→「这句要联网才答得了。」+「让掌柜联网」
//  谁调：会话编排（F5，新路）。老路（`KeeperBridge` 没有 `conversation` 时 / 新手引导第二步）只借 `.say` / `.followUp` / `.answer`
//  那三档的写法（`say` / `followUp` / `answer`），草稿照旧去 07、提案照旧开确认弹层（见 `KeeperBridge`）。
//
//  ⚠️ 预览存储是 C1 的（`AssistantPreviewStore`）：草稿走 `registerDraft`、提案走 `register(…, turn:, lang:, say:)`（F5 接线时改，
//     C1-NOTES ⑦）；按「付款」/「好」才写。`KeeperChatActions.approve / decline` 由会话编排（F5）接到 `services.previews`。
//  ⚠️ `.present`（摆卡 / 去某页）由会话编排在调这里之前交给展示出口（要 ctx），不经这里。
//  ⚠️ 答案卡：稿图 15 / 79 / 84 是「掌柜一句 + 卡上的短句」。
//     · 问花掉多少（引擎 `.totals` 那一支，V2A 起）：引擎给了掌柜那句（`KeeperAnswer.say`）和结构化的几格 ——
//       卡上「**10 张** · 星巴克 7 张」（`count` / `top`）、口径小字（`note`）、卡底「去咖啡铺 ›」（`shop`），每一样有才摆。
//     · 别的答案（钱庄、电力、上次是哪天…）只有一句事实句：把事实句当掌柜那一句，卡上只印句首加粗的那一截
//       （`KeeperFormat.answerBold`：钱庄的「阿明欠你 1 张欠条」…）；句首没有这一截的（电力、上次是哪天）
//       不出掌柜那一句，事实句整句印在卡上。
//

import Foundation
import SwiftData

@MainActor
enum KeeperChatMapper {

    /// 新路：会话编排（F5）拿到掌柜引擎的回法（办成了的那几种）之后调。`engine` = 出这句回法的那只引擎（提案按「好」时交给它写）；
    /// `now` = 登记预览的时刻（评测出口记它）。办不了的那几种（`KeeperReply.escalation` 非 nil）由 F5 自己摆，不经这里。
    static func apply(_ outcome: KeeperOutcome, to turn: KeeperChatTurn, services: AssistantServices, lang: String,
                      context: ModelContext, engine: (any KeeperEngineProtocol)?, now: Date) {
        switch outcome {
        case .say(let line):
            say(line, to: turn)
        case .followUp(let question, let chips):
            followUp(question, chips: chips, to: turn, lang: lang)
        case .answer(let answer):
            // N5（稿图 94）：规则认出的「我欠谁」（现在的账、没点时段）用新的那张卡 —— 一张欠条一行带「我欠」；
            // 两个大脑同一个样子（RULINGS B「新做的聊天卡片是界面层，端侧掌柜同样用」）。卡的标题恰好是钱庄「我欠别人」那一句才换。
            if answer.k == KeeperBankCopy.totalsTitle(.iOwe, lang),
               let card = KeeperIOUOweCard.card(context: context, now: now, lang: lang, home: StreetSettings.homeCurrency) {
                turn.say = KeeperIOUOweCard.say(context: context, lang: lang, home: StreetSettings.homeCurrency).map { KeeperSay($0) }
                turn.add(.answer(card))
            } else {
                self.answer(answer, to: turn, lang: lang)
            }
        case .draft(let draft, let keeperLine):
            self.draft(draft, keeperLine: keeperLine, to: turn, services: services, context: context, lang: lang, now: now)
        case .proposal(let proposal):
            self.proposal(proposal, to: turn, services: services, context: context, engine: engine, lang: lang, now: now)
        case .unavailable:
            needsCloud(to: turn, lang: lang)
        case .present:
            // 摆卡 / 去某页（F5 给 `KeeperOutcome` 加的一档）：会话编排在调这里之前就交给展示出口了（要 ctx），走不到这里。
            break
        }
    }

    // MARK: - 一句话 / 追问 / 答案（两条路共用）

    static func say(_ line: String, to turn: KeeperChatTurn) {
        turn.say = KeeperSay(line)
    }

    static func followUp(_ question: String, chips: [String], to turn: KeeperChatTurn, lang: String) {
        turn.say = KeeperSay(question)
        if !chips.isEmpty { turn.add(.picks(KeeperPicksModel(self.chips(chips, lang: lang)))) }
    }

    static func answer(_ answer: KeeperAnswer, to turn: KeeperChatTurn, lang: String) {
        let parts = answerParts(answer, lang: lang)
        if let say = parts.say { turn.say = say }
        turn.add(.answer(parts.card))
    }

    /// 答案 → 掌柜那一句 + 答案卡（见文件头）。单测直接调。
    static func answerParts(_ answer: KeeperAnswer, lang: String) -> (say: KeeperSay?, card: KeeperAnswerCardModel) {
        // V2A：问花掉多少（引擎给了结构化的几格）照稿图 15 摆 —— 掌柜那句、「**10 张** · 星巴克 7 张」、口径小字、「去咖啡铺 ›」，
        // 每一样有才摆。
        if let line = answer.say, let count = answer.count {
            let lead = answerCount(count, lang: lang)
            let text = answer.top.map { "\(lead) · \(answerTop($0, lang: lang))" } ?? lead
            let more = answer.shop.map { KeeperCardLink(shopLink($0.name, lang: lang), .route(.shop($0.id), channel: .street)) }
            // 一共几张按 `count`（引擎只带前 20 张的 id）：超过 20 张时卡底左边是「展开到 20 张」，不是「展开 · 还有 17 张」。
            // 别的币种（第五轮 R5A · 187）：`count` 只算主币种；`receiptIDs` 在主币种后面接着别的币种的行，卡底「展开 · 还有 N 张」照列出来的行数算。
            let card = KeeperAnswerCardModel(k: answer.k, big: answer.big, text: KeeperSay(text, bold: [lead]), note: answer.note,
                                             receiptIDs: answer.receiptIDs, total: max(count, answer.receiptIDs.count),
                                             more: more, chips: chips(answer.chips, lang: lang), others: answer.others)
            return (KeeperSay(line), card)
        }
        let lead = KeeperFormat.answerBold(answer.text).first
        let say = lead.map { _ in KeeperSay(answer.text) }
        let text = lead.map { KeeperSay($0, bold: [$0]) } ?? KeeperSay(answer.text)
        let card = KeeperAnswerCardModel(k: answer.k, big: answer.big, text: text, receiptIDs: answer.receiptIDs,
                                         chips: chips(answer.chips, lang: lang), others: answer.others)
        return (say, card)
    }

    /// 答案卡大数旁边那句的加粗前半：「10 张」/ "10 receipts"（稿图 15；i18n-en-1.js「# 张」= P(n, "receipt")）。
    static func answerCount(_ count: Int, lang: String) -> String {
        L("\(count) 张", count == 1 ? "1 receipt" : "\(count) receipts", lang)
    }

    /// 后半：「星巴克 7 张」/ "7 Starbucks"（稿图 15；i18n-en-4.js「· 星巴克 # 张」→ "· # Starbucks"）。
    static func answerTop(_ top: KeeperAnswerTop, lang: String) -> String {
        L("\(top.name) \(top.count) 张", "\(top.count) \(top.name)", lang)
    }

    /// 卡底右边去那家店：「去咖啡铺 ›」/ "To the Coffee shop ›"（稿图 15；店名后面接不接「铺」照 `ShopCopy.pu`）。
    static func shopLink(_ name: String, lang: String) -> String {
        L("去\(ShopCopy.pu(name, lang: lang)) ›", "To the \(name) shop ›", lang)
    }

    /// 引擎给的追问贴纸：会改东西的那张荧光黄（15 屏「额度改成 £150」），点了 = 当作下一句话。
    static func chips(_ titles: [String], lang: String) -> [KeeperChip] {
        titles.map { KeeperChip($0, lime: KeeperFormat.isActionChip($0, lang: lang)) }
    }

    /// 端侧 / 规则办不了：「这句要联网才答得了。」+「让掌柜联网」（RULINGS A4；原来那句不留）。
    static func needsCloud(to turn: KeeperChatTurn, lang: String) {
        turn.say = KeeperSay(AssistantConsentCopy.needsCloud(lang))
        turn.add(.needsCloud(KeeperNeedsCloudModel(utterance: turn.said)))
    }

    // MARK: - 草稿 → 草稿卡

    static func draft(_ draft: ReceiptDraft, keeperLine: String, to turn: KeeperChatTurn, services: AssistantServices,
                      context: ModelContext, lang: String, now: Date) {
        let shop = KeeperChatDraftPay.shop(for: draft, context: context)
        turn.say = KeeperSay(keeperLine, bold: ReceiptCopy.boldParts(in: keeperLine, shop: shop, lang: lang))
        // F5 接线（C1-NOTES ⑦）：登记交给预览存储的 `registerDraft` —— 付款前检查（与进店页同一套，含日子不在未来、店还开着）、
        // `ReceiptWriter.pay`、「改一下」去进店页再付款（`editRoute` / `pagePaid`）、办成之后这一轮掌柜那句（「记好了…」/「好，没动。」/
        // 4 分钟提醒 / 过期）都在里面。两条路（掌柜引擎 / `propose_receipt`）的卡、钮、付款是同一套。
        services.previews.registerDraft(draft, learnRule: KeeperChatDraftPay.showsLearn(draft, shop: shop) ? true : nil,
                                        candidateShopIDs: shop == nil && draft.entry == .spend
                                            ? KeeperChatDraftPay.candidateShops(context: context, lang: lang) : [],
                                        utterance: turn.said, context: context, now: now, lang: lang, turn: turn, keeperSays: true)
    }

    // MARK: - 提案 → 确认小票

    static func proposal(_ proposal: KeeperProposal, to turn: KeeperChatTurn, services: AssistantServices,
                         context: ModelContext, engine: (any KeeperEngineProtocol)?, lang: String, now: Date) {
        // F5 接线（C1-NOTES ⑦）：带上这一轮与「了结之后掌柜说什么」（契约 §2.12 状态表最后一列）；回执卡那一行用那条回执的标题。
        // 撤销（N4，稿图 98）：掌柜那句照实说回到了什么（「撤回去了，星巴克那张回到 £32.00。」），认不出照旧「撤回去了。」。
        let say = AssistantPreviewStore.keeperSay(applied: { _ in
            if case .undo(let recordID) = proposal.kind {
                return KeeperStubUndone.say(HistoryEngine.record(id: recordID, context: context), lang: lang)
            }
            return KeeperConversationCopy.proposalDone(proposal.kind, lang)
        }, lang: lang)
        let id = services.previews.register(tool: tool(for: proposal.kind), surface: .chat,
                                            target: proposalTarget(proposal), changed: .string(proposal.summary(lang: lang)),
                                            now: now, turn: turn, lang: lang, say: say) { _ in
            guard let engine else { throw KeeperNotWiredError() }
            let record = try engine.apply(proposal, context: context)
            // 「撤销了 …」那条自己撤不了：回执卡上不画「撤销」（recordID 给 nil）。判定与按下去的是同一个（带库，FX-E）。
            let undoable = HistoryEngine.canUndo(record, context: context)
            var stub = AssistantPreviewStub(stamp: stamp(for: proposal.kind, lang), title: L(zh: record.titleZh, en: record.titleEn, lang),
                                            sub: L("\(KeeperFormat.clock(record.at)) · 掌柜做的", "\(KeeperFormat.clock(record.at)) · by the Keeper", lang))
            // 撤销收成的那一行 = 98 底下那条「已撤」（同 `propose_undo`，N4）；原来那张回执卡由视图按库画成灰纸。
            if case .undo(let undoneID) = proposal.kind, let undone = HistoryEngine.record(id: undoneID, context: context) {
                stub = KeeperStubUndone.undidPreviewStub(undone, chat: services.presenter.chat, lang: lang)
            }
            return AssistantPreviewOutcome(.applied, fields: ["record_id": .string(AssistantRecordRef.short(record.id))],
                                           recordID: undoable ? record.id : nil, stub: stub)
        }
        let card = confirmCard(proposal, previewID: id, context: context, lang: lang, now: now)
        services.previews.attach(id, confirm: card)
        turn.add(.confirm(card))
    }

    /// 掌柜的提案 → 确认小票（契约 §2.12：`title` = `proposal.summary`，`said` = 你当时那句话，`lines` = `proposal.lines`，
    /// `tone` 看 `KeeperConfirmModel.isDestructive`）。单测直接调。
    static func confirmCard(_ p: KeeperProposal, previewID: String, context: ModelContext, lang: String, now: Date) -> KeeperConfirmCardModel {
        let danger = KeeperConfirmModel.isDestructive(p)
        let ok: (title: String, icon: String)
        if danger {
            ok = (KeeperChatCopy.okDelete(lang), "x")
        } else if case .undo = p.kind {
            ok = (KeeperChatCopy.okUndo(lang), "undo")          // 稿图 91「好 · 撤回去」
        } else if case .closeDay = p.kind {
            ok = (KeeperChatCopy.okClose(lang), "moon")         // 稿图 91「好 · 收摊」
        } else if case .batch(let count, _) = p.kind {
            ok = (KeeperChatCopy.okMove(count, lang), "check")
        } else {
            ok = (KeeperChatCopy.ok(lang), "check")
        }
        return KeeperConfirmCardModel(previewID: previewID, number: AssistantPreviewStore.number(previewID),
                                      title: p.summary(lang: lang), said: confirmSaid(p, lang: lang),
                                      rows: confirmRows(p, context: context, lang: lang, now: now),
                                      lines: confirmLines(p), tone: danger ? .destructive : .normal,
                                      okTitle: ok.title, okIcon: ok.icon)
    }

    /// 标题下那行灰字：「你说：「额度改成 150」」（稿图 74 / 77 / 92；`KeeperConfirmModel.sub` 前面加「你说：」，英文 "You said: "）。
    static func confirmSaid(_ p: KeeperProposal, lang: String) -> String? {
        KeeperConfirmModel.sub(p, lang: lang).map { L("你说：\($0)", "You said: \($0)", lang) }
    }

    /// 后果行。第一行是这一次改的那一格（稿图 74「金额 £32.00 → **£23.00**」、92「每月额度 £120 → **£150**」）：
    /// 值里有「→」的话，箭头后面那一段荧光黄底加粗；别的行不强调。没有分栏的 `lines` 时用整句的 `consequences`（标签留空）。
    static func confirmLines(_ p: KeeperProposal) -> [KeeperCardLine] {
        let pairs = KeeperConfirmModel.lines(p)
        return pairs.enumerated().map { i, pair in
            KeeperCardLine(pair.0, pair.1, emphasis: i == 0 ? afterArrow(pair.1) : nil)
        }
    }

    /// 「£32.00 → £23.00」→「£23.00」；没有箭头 = nil。
    static func afterArrow(_ value: String) -> String? {
        guard let r = value.range(of: "→", options: .backwards) else { return nil }
        let tail = value[r.upperBound...].trimmingCharacters(in: .whitespaces)
        return tail.isEmpty ? nil : tail
    }

    /// 删一张小票的确认小票印出是哪一张（稿图 75：「08:12 星巴克 咖啡 · 早上的拿铁 4.60」）：今天的写几点、更早的写几月几号，
    /// 小字 = 店 · 备注。别的提案不印行。
    static func confirmRows(_ p: KeeperProposal, context: ModelContext, lang: String, now: Date) -> [STReceiptRowModel] {
        guard case .delete(let receiptID) = p.kind,
              let tx = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.id == receiptID })))?.first
        else { return [] }
        var row = KeeperAnswerRows.row(tx, lang: lang, context: context)
        // 删的是一张报销：名字照小票本身（「Uber」）。答案卡上的欠条行 V2A 起印欠条的「谁」（公司），这张确认小票不跟着变。
        if tx.kind == .reimbursable { row.n = KeeperAnswerRows.receiptRow(tx, lang: lang, kind: .normal).n }
        row.tm = KeeperFormat.logTime(tx.date, now: now)
        let shop = ShopNaming.displayName(canonical: tx.category, lang: lang)
        let note = (tx.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        row.s = note.isEmpty ? shop : "\(shop) · \(note)"
        return [row]
    }

    /// 提案登记到哪个接口名下（评测出口 `/assistant/previews[]` 的 `tool`）。⚠️ 用 `if case` 而不是穷尽的 switch：
    /// F5 会给 `KeeperProposal.Kind` 加撤销 / 收摊两档，加了之后这里不用跟着改也编得过（那两档落在最后的默认上，F5 补一行）。
    static func tool(for kind: KeeperProposal.Kind) -> AssistantToolName {
        if case .batch = kind { return .proposeBulkEdit }
        if case .rule = kind { return .proposeRule }
        if case .postDueBill = kind { return .proposeBill }
        if case .setPower = kind { return .proposeBudget }
        if case .removePower = kind { return .proposeBudget }
        if case .setLimit = kind { return .proposeBudget }
        if case .removeLimit = kind { return .proposeBudget }
        if case .undo = kind { return .proposeUndo }            // F5 补的两档
        if case .closeDay = kind { return .proposeDayClose }
        return .proposeReceiptEdit
    }

    /// 回执卡上的章（F5）：删 = 已删，其余 = 已改。
    static func stamp(for kind: KeeperProposal.Kind, _ lang: String) -> String {
        if case .delete = kind { return KeeperChatCopy.stampDeleted(lang) }
        return KeeperChatCopy.stampEdited(lang)
    }

    /// 评测出口里「对象是谁」：小票的短 id，或者店 / 商户名。
    static func proposalTarget(_ p: KeeperProposal) -> AssistantJSON {
        switch p.kind {
        case .edit(let id, _), .delete(let id), .sticker(let id, _):
            return ["receipt": .string(AssistantShortID.short(id))]
        case .setLimit(let shop, _), .removeLimit(let shop):
            return ["shop": .string(shop)]
        case .rule(let merchant, _):
            return ["merchant": .string(merchant)]
        case .postDueBill(let name, _):
            return ["bill": .string(name)]
        case .undo(let recordID):
            return ["record": .string(AssistantRecordRef.short(recordID))]
        case .closeDay(let dayKey):
            return ["date": .string(dayKey)]
        default:
            return [:]
        }
    }
}

/// 草稿卡的引用盒子：登记预览时卡还没建（卡要预览 id），按「付款」时从这里取当时的那张卡（候选店、「以后都记到这家店」可能改过）。
@MainActor
final class KeeperDraftCardBox {
    var card: KeeperDraftCardModel?
}

/// 按「付款」时没有掌柜引擎（没接线）。
struct KeeperNotWiredError: Error {}

// MARK: - 草稿卡按「付款」

/// 草稿卡「付款」写的就是卡上那份 `draft`（契约 §2.12：先过进店页同一套付款前检查，再 `ReceiptWriter.pay`）。
/// 检查照 `ShopPayModel.canPay` / `showsLearn` / `load`：金额 > 0；店里的小票要有店（关了的店不算）；AA 要分得开；
/// 「以后都记到这家店」只在店里的小票、不是 AA、有商户、有店时生效。
@MainActor
enum KeeperChatDraftPay {

    enum Refusal: Error, Equatable {
        case noAmount, noShop, splitImpossible
        /// 卡已经不在了（登记之后没挂上）。
        case gone
    }

    /// 草稿落在哪家店：先按 id，再按店名兜底；关了的店不算（同 `ShopPayModel.load`）。
    static func shop(for draft: ReceiptDraft, context: ModelContext) -> TransactionCategory? {
        var shop = draft.shopID.flatMap { ShopsEngine.shop(id: $0, context: context) }
        if shop == nil, let name = draft.shopName { shop = ShopNaming.resolve(name, context: context) }
        if shop?.isClosed == true { shop = nil }
        return shop
    }

    /// 付款前检查（不写库）。
    static func check(_ draft: ReceiptDraft, shop: TransactionCategory?) throws {
        let total = draft.aa?.total ?? draft.amount
        guard let amount = total, amount.isFinite, amount > 0 else { throw Refusal.noAmount }
        if draft.entry == .spend && shop == nil { throw Refusal.noShop }
        if let aa = draft.aa, draft.entry == .spend {
            guard AAMath.split(total: amount, people: max(2, aa.people), mine: aa.mine, currency: draft.currencyCode) != nil else {
                throw Refusal.splitImpossible
            }
        }
    }

    /// 草稿卡上印不印「以后 星巴克 都记到咖啡铺」那一行（= 07 页的 LEARN 行，`ShopPayModel.showsLearn`）。
    static func showsLearn(_ draft: ReceiptDraft, shop: TransactionCategory?) -> Bool {
        let merchant = (draft.merchant ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return draft.entry == .spend && draft.aa == nil && shop != nil && !merchant.isEmpty
    }

    /// 缺店时卡上的候选店（稿图 85：三颗）：59 屏选店的次序（花得多的在前、固定账单的店在后）取前三家不是固定账单的。
    static func candidateShops(context: ModelContext, lang: String) -> [UUID] {
        RuleEditModel.ordered(RuleEditModel.candidates(current: nil, context: context, lang: lang), current: nil)
            .filter { !$0.isFixed }
            .prefix(3)
            .map(\.id)
    }

    /// 按「付款」：检查 → `ReceiptWriter.pay`。抛错 = 没写成（预览存储转成 `failed` + 一句原因）。
    static func pay(_ card: KeeperDraftCardModel, context: ModelContext, now: Date) throws -> AssistantPreviewOutcome {
        let draft = card.draft
        let shop = shop(for: draft, context: context)
        try check(draft, shop: shop)
        let learn = (card.learnRule ?? false) && showsLearn(draft, shop: shop)
        let payment = try ReceiptWriter.pay(draft, shop: shop, learn: learn, context: context, now: now)
        return AssistantPreviewOutcome(.applied, fields: ["receipt_id": .string(AssistantShortID.short(payment.receiptID))],
                                       recordID: payment.recordIDs.first)
    }

    /// 评测出口：对象（店）与要写的几格。
    static func target(_ draft: ReceiptDraft, shop: TransactionCategory?, lang: String) -> AssistantJSON {
        .compact([("shop", shop.map { .string(ShopNaming.displayName($0, lang: lang)) })])
    }

    static func changed(_ draft: ReceiptDraft) -> AssistantJSON {
        .compact([("amount", draft.amount.map(AssistantJSON.number)), ("cur", .string(draft.currencyCode)),
                  ("merchant", draft.merchant.map(AssistantJSON.string)), ("date", .string(StreetClock.dayKey(draft.date)))])
    }
}
