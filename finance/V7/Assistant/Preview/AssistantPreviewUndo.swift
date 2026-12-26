//
//  AssistantPreviewUndo.swift
//  finance · v7 AI 接口批 · 回执卡上的「撤销」：把这次预览办成时记下的全部回执一起撤（FX-B · 复审 R1-3）
//
//  一次办成可能记好几条回执：草稿卡付款时顺手学的规则（`ReceiptWriter.pay` 的 `recordIDs` = 付款那条 + 规则那条）、
//  `propose_receipt_edit` 一次改几样（每样一条）、换店带「记住」（换店 + 规则）、AA 草稿上的税 / 保。回执卡只有一颗「撤销」，
//  它指着第一条回执；按下去要把这一组按**后记的先撤**全撤掉 —— 口径同 08 屏打印覆盖层的「撤销」（`ReceiptWriter.undoPayment`）。
//  · 你按的 = `.me`（同 52 屏那一行）；不经模型、不经预览。
//  · **动手之前整组预问**（FX-E，`HistoryEngine.groupRefusal`：问第 i 条时把比它新的组员当作已撤）：任何一条撤不了（之后又改过、
//    欠条收过钱、组里某条本来就不能撤）⇒ **一条都不撤**，往那张回执卡所在的那一轮追加一行〔没办成〕「撤销 · 那条回执」+ 判定给的那句原因
//    —— 与 `propose_undo` 的整组口径一致（撞上一条就整组不撤）。只记了一条回执的同样先问、撤不了同样说出来（原来静默）。
//  · 已经在回执页撤过的那条跳过；预问过了、撤的时候才出的**判定之外**的错（存不下去之类）、或者组里有一条回执已经不在库里（判不了）：
//    **停**，不再往前撤 —— 再往前撤会拿整行快照把卡住那条的改动也一起带回去，成了「只撤一半、还看着像撤了」；
//    往那一轮追加一行「没撤完：N 条里撤了 M 条」+ 还留着哪几条、为什么、去回执页撤（FX-B 原样）。只有一条的出错同上一种样子说。
//  · 按的那条本身结构上就撤不了（撤过了 / 不可撤）：什么都不做（视图本来就不画钮）。
//  · 话落在哪：有组 → 那个预览所在的一轮；没有组 → 会话流里带这条回执的那张回执卡所在的一轮（`KeeperChat.stubLocation`）；都找不到 → 最后一轮。
//  · 撤成了（N4，稿图 98）：会话流底下另起一轮，只放一条「已撤」的回执（`KeeperStubUndone.undidStub(via: .tapped)`）；原卡变灰纸是视图按库画的。
//

import Foundation
import SwiftData

extension AssistantPreviewStore {

    /// 回执卡「撤销」的结果（单测与排查用）。
    struct StubUndoResult: Equatable {
        /// 这一下撤掉的回执（按撤的先后）。
        var undone: [UUID]
        /// 还留着、没撤成的。
        var left: [UUID]
        /// 卡住的那一句原因（全撤完 = nil）。
        var reason: String?
    }

    /// 回执卡上的「撤销」（`KeeperChatActions.undo` 接这里）。按的那条本身撤不了（视图本来就不画钮）= nil，什么都不做。
    /// - Parameter chat: 话往哪段会话流里落（会话编排传它自己那一段；不给 = 全 App 那一段）。
    @discardableResult
    func undoStub(_ recordID: UUID, context: ModelContext, chat: KeeperChat? = nil) -> StubUndoResult? {
        guard let tapped = HistoryEngine.record(id: recordID, context: context), HistoryEngine.canUndo(tapped) else { return nil }
        let chat = chat ?? .shared
        let group = undoGroup(containing: recordID)
        let ids = group?.ids ?? [recordID]
        let located = group == nil ? chat.stubLocation(recordID: recordID) : nil
        let previewID = group?.previewID ?? located?.previewID
        let lang = previewID.map { self.lang(of: $0) } ?? AppLanguage.current
        let turn = previewID.flatMap { self.turn(of: $0) } ?? located?.turn ?? chat.turns.last
        let tappedTitle = L(zh: tapped.titleZh, en: tapped.titleEn, lang)
        var result = StubUndoResult(undone: [], left: [], reason: nil)

        // ① 整组预问：组里有一条已经不在库里 ⇒ 判不了（FX-B「没撤完」那一行，一条没撤）；任何一条撤不了 ⇒ 一条不撤、照实说那句。
        var pending: [ChangeRecord] = []
        for id in ids {
            guard let record = HistoryEngine.record(id: id, context: context) else {
                result.reason = AssistantPreviewCopy.recordGone(lang)
                result.left = ids.reversed().filter { HistoryEngine.record(id: $0, context: context)?.undoneAt == nil }
                sayStuck(result, ids: ids, context: context, lang: lang, tappedTitle: tappedTitle, in: turn)
                return result
            }
            if record.undoneAt == nil { pending.append(record) }    // 已经在回执页撤过的跳过
        }
        if let refusal = HistoryEngine.groupRefusal(pending, context: context) {
            result.reason = refusal.text(lang)
            result.left = pending.reversed().map(\.id)
            turn?.add(.stub(KeeperStubCopy.undoRefused(recordTitle: tappedTitle, reason: refusal.text(lang), lang: lang)))
            return result
        }

        // ② 后记的先撤；判定之外的错（存不下去）就停。撤之前拍一下收着的章，撤完数还回来几个（「已撤」那一条的后半句）。
        let revoked = KeeperStubUndone.revokedStamps(context: context)
        for record in pending.reversed() {
            if result.reason != nil {
                if record.undoneAt == nil { result.left.append(record.id) }
                continue
            }
            do {
                _ = try HistoryEngine.undo(record, actor: .me, context: context)
                result.undone.append(record.id)
            } catch {
                result.reason = AssistantPreviewStore.failureLine(error, lang: lang)
                result.left.append(record.id)
            }
        }
        if result.reason != nil {
            sayStuck(result, ids: ids, context: context, lang: lang, tappedTitle: tappedTitle, in: turn)
        } else if !result.undone.isEmpty {
            // ③ 撤成了（N4，稿图 98 · RULINGS F3-14）：原来那张回执卡由视图按库画成灰纸；会话流底下另起一轮（没有你的话、也没有掌柜的话）
            // 添一条「已撤」——「撤回去了 · …」+「14:13 你在回执卡上按的「撤销」· 章还回 2 个」，没有撤销钮。
            let back = KeeperStubUndone.stampsBack(since: revoked, context: context)
            let now = clock()
            // 标题先在会话流里找那张原卡（第三轮 S5 收尾：认不出回到了什么的那种接原卡的标题；找卡要在另起一轮之前）。
            let stub = KeeperStubUndone.undidStub(tapped, via: .tapped(at: now, stampsBack: back), chat: chat, lang: lang)
            chat.begin(said: "", at: now).add(.stub(stub))
        }
        return result
    }

    /// 没撤完：一组的照 FX-B「没撤完：N 条里撤了 M 条」那一行；只有一条的出〔没办成〕「撤销 · 那条回执」+ 原因。
    private func sayStuck(_ result: StubUndoResult, ids: [UUID], context: ModelContext, lang: String, tappedTitle: String,
                          in turn: KeeperChatTurn?) {
        guard let reason = result.reason, !result.left.isEmpty, let turn else { return }
        guard ids.count > 1 else {
            turn.add(.stub(KeeperStubCopy.undoRefused(recordTitle: tappedTitle, reason: reason, lang: lang)))
            return
        }
        let names = result.left.compactMap { HistoryEngine.record(id: $0, context: context) }.map { L(zh: $0.titleZh, en: $0.titleEn, lang) }
        let done = ids.count - result.left.count
        turn.add(.stub(KeeperStubModel(stamp: KeeperChatCopy.stampFailed(lang),
                                       title: AssistantPreviewCopy.undoPartialTitle(done: done, total: ids.count, lang),
                                       sub: AssistantPreviewCopy.undoPartialSub(left: names, reason: reason, lang),
                                       style: .fail, link: .route(.history, channel: nil))))
    }
}

extension KeeperChat {

    /// 带这条回执的那张回执卡在哪一轮：卡收成的那一行（草稿卡 / 确认小票的 `outcome`）或单独追加的一行（`stub`），
    /// 新的轮先找；是卡收成的就连那个预览 id 一起给（话用那张卡的语言）。找不到 = nil。
    func stubLocation(recordID: UUID) -> (turn: KeeperChatTurn, previewID: String?)? {
        for turn in turns.reversed() {
            for block in turn.blocks {
                switch block {
                case .draft(let card) where card.outcome?.recordID == recordID: return (turn, card.previewID)
                case .confirm(let card) where card.outcome?.recordID == recordID: return (turn, card.previewID)
                case .stub(let model) where model.recordID == recordID: return (turn, nil)
                default: continue
                }
            }
        }
        return nil
    }
}
