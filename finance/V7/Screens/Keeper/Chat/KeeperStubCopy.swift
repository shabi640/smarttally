//
//  KeeperStubCopy.swift
//  finance · v7 AI 接口批 · 回执卡那一行的字（单元 A1；契约 docs/v7/ai/AI-CONTRACTS.md §2.5、§2.12 的状态表）
//
//  一张卡办完（或没办）之后剩下的那一行（`KeeperStubModel`）。卡上写的是什么由登记预览的那一方定（C1 / C2 / C3 / A3）；
//  这里给的是**固定结构**的拼法，各方照着拼，字就和稿图 74–76 / 87 一样：
//  | 结果 | 章 | 小字 | 样子 |
//  |---|---|---|---|
//  | 办成（草稿卡付款） | 已 记 | `No.0412 · 14:03 · 本月 £73.80`，右边「+1 章」 | done |
//  | 办成（改 / 删 / 收…） | 已 改 / 已 删 / 已 收 | 登记方给 | done |
//  | 你按了算了 | 没 办 | 你按了「算了」 | off（虚线空框） |
//  | 没办成 | 没办成 | 一句原因（默认「小票在预览之后变了 · 没有自动重试」） | fail（橙道） |
//  | 过期 | 过 期 | 摆了 10 分钟没按 · 什么都没改 | off |
//  | 等着 | 等 着 | 你正开着一张弹层 · 没有打断你 | off |
//  | 回执卡「撤销」撤不了（FX-E） | 没办成 | 判定给的那句原因（「这张小票之后又改过备注（…），先撤那一条。」） | fail，点它去回执页 |
//  | 撤销之后（稿图 98，N4） | 已撤销（灰框） | `14:05 改的 · 14:12 撤了 · 回到 £32.00` | undone（灰纸、标题划掉，视图按库画，`KeeperStubUndone`） |
//  | 底下添的「已撤」（98，N4） | 已 撤 | 「撤的是 …」/「… 你在回执卡上按的「撤销」· 章还回 N 个」 | done，没有撤销钮 |
//  「撤销」那颗：`recordID` 有、那条回执现在撤得干净 → 「撤销」；别的不画（`undoState`）。已经撤过的不再是「右边那颗字换成『已撤销』」
//  （N4 起整行变灰纸、撤销钮没了，RULINGS F3-14 推翻了原来那个画法）。
//  「撤得干净」与按下去走同一个判定（`HistoryEngine.groupRefusal`）：一次办成记了几条回执的，整组一起问（FX-E）。
//  英文稿把「+1 章」整颗藏掉（kit.css `html[lang="en"] .stub .stk { display: none }`），视图照做。
//

import Foundation
import SwiftData

@MainActor
enum KeeperStubCopy {

    /// 草稿卡付款之后那一行（稿图 74：〔已记〕星巴克 £32.00 → 咖啡铺 · No.0412 · 14:03 · 本月 £73.80〔+1 章〕〔撤销〕）。
    /// - `amount`：小票上的钱（`STMoney.exact`，AA 写一共那笔）；`shopLabel`：中文「咖啡铺」、英文店名「Coffee」（`shopInTitle` 给的就是这个）；
    ///   `monthTotal`：这家店本月合计（同币种才给，`STMoney.exact`）；`stamps`：这一笔发了几个章（0 不贴）。
    static func logged(merchant: String, amount: String, shopLabel: String, receiptNo: Int?, at: Date, monthTotal: String?,
                       stamps: Int, recordID: UUID?, link: KeeperLinkTarget?, lang: String) -> KeeperStubModel {
        var sub: [String] = []
        if let receiptNo { sub.append(ReceiptFormat.receiptNo(receiptNo)) }
        sub.append(STDates.hm(at))
        if let monthTotal { sub.append(L("本月 \(monthTotal)", "month \(monthTotal)", lang)) }
        return KeeperStubModel(stamp: KeeperChatCopy.stampLogged(lang),
                               title: "\(merchant) \(amount) → \(shopLabel)",
                               sub: sub.joined(separator: " · "),
                               gain: gain(stamps: stamps, lang: lang),
                               recordID: recordID, style: .done, link: link)
    }

    /// 回执卡那一行标题里店的写法（稿图 74「星巴克 £32.00 → 咖啡铺」，英文 `i18n-en-4.js` 第 20 行 "Starbucks # → Coffee"；92「咖啡铺额度 · …」/ "Coffee limit · …"）：
    /// 中文带「铺」（`ReceiptCopy.shopLabel`），英文只写店名、不带 " shop"（`ReceiptCopy.shopName`）。
    /// 第五轮 R5B 跟进（RULINGS H2「第五轮新稿实现时总控定的三处」②）收成这一处：草稿卡付了 / 没付收成的那一行（`AssistantPreviewDraft.outcome`、
    /// `AssistantPreviewCopy.draftTitle`）、改店额度那张确认小票的标题、169 / 186 稿图屏都用它。改之前真的那条路中文印「→ 咖啡」（没有「铺」），
    /// 169 / 186 稿图屏英文印「→ Coffee shop」。⛔ 别改 `ReceiptCopy.shopLabel` 本身（小票页的「店」那一格等别处在用）。
    nonisolated static func shopInTitle(canonical: String, lang: String) -> String {
        L(zh: ReceiptCopy.shopLabel(canonical: canonical, lang: lang), en: ReceiptCopy.shopName(canonical: canonical, lang: lang), lang)
    }

    nonisolated static func shopInTitle(_ shop: TransactionCategory, lang: String) -> String {
        L(zh: ReceiptCopy.shopLabel(shop, lang: lang), en: ReceiptCopy.shopName(shop, lang: lang), lang)
    }

    /// 「+1 章」/「+2 章」；0 不贴。
    static func gain(stamps: Int, lang: String) -> String? {
        guard stamps > 0 else { return nil }
        return L("+\(stamps) 章", stamps == 1 ? "+1 stamp" : "+\(stamps) stamps", lang)
    }

    /// 办成（改 / 删 / 收 / 撤销…）：章、标题、小字都由登记方给。
    static func done(stamp: String, title: String, sub: String?, recordID: UUID?, gain: String? = nil,
                     link: KeeperLinkTarget? = nil) -> KeeperStubModel {
        KeeperStubModel(stamp: stamp, title: title, sub: sub, gain: gain, recordID: recordID, style: .done, link: link)
    }

    /// 你按了「算了」（稿图 76：〔没办〕删掉 Tesco £38.20 · 你按了「算了」）。`title` = 卡上原本要办的那件事。
    static func declined(title: String, lang: String) -> KeeperStubModel {
        KeeperStubModel(stamp: KeeperChatCopy.stampNotDone(lang), title: title,
                        sub: KeeperChatCopy.youTappedCancel(lang), style: .off)
    }

    /// 没办成（稿图 76：〔没办成〕撤销 · 删了 星巴克 £4.60 · 小票在预览之后变了 · 没有自动重试）。`reason` 没给用「预览之后变了」那句。
    static func failed(title: String, reason: String?, lang: String) -> KeeperStubModel {
        let r = (reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return KeeperStubModel(stamp: KeeperChatCopy.stampFailed(lang), title: title,
                               sub: r.isEmpty ? KeeperChatCopy.changedAfterPreview(lang) : r, style: .fail)
    }

    /// 过期（稿图 76：〔过期〕本月电力 £1,200 → £1,500 · 摆了 10 分钟没按 · 什么都没改）。
    /// `minutes` = 卡一共摆了多久没按（规格 §6.2：4 分钟提醒 + 再 10 分钟作废；稿图印的是 10）。
    static func expired(title: String, minutes: Int, lang: String) -> KeeperStubModel {
        KeeperStubModel(stamp: KeeperChatCopy.stampExpired(lang), title: title,
                        sub: KeeperChatCopy.satUntouched(minutes: minutes, lang), style: .off)
    }

    /// 回执卡上按了「撤销」却撤不了（FX-E）：〔没办成〕撤销 · 改了金额 星巴克 £4.60 · 判定给的那句原因（同稿图 76 没办成那一行的写法），
    /// 一行不写；点它去回执页（那句话常常是「先撤那一条」）。`recordTitle` = 按的那条回执的标题（按语言）。
    static func undoRefused(recordTitle: String, reason: String, lang: String) -> KeeperStubModel {
        KeeperStubModel(stamp: KeeperChatCopy.stampFailed(lang), title: AssistantWriteToolsReceiptCopy.undoTitle(recordTitle, lang),
                        sub: reason, style: .fail, link: .route(.history, channel: nil))
    }

    /// 等着（稿图 87 第三轮：〔等着〕结账日 · 1 号 → 20 号 · 你正开着一张弹层 · 没有打断你）。
    static func waiting(title: String, sub: String? = nil, lang: String) -> KeeperStubModel {
        KeeperStubModel(stamp: KeeperChatCopy.stampWaiting(lang), title: title,
                        sub: sub ?? KeeperChatCopy.sheetOpenNotInterrupting(lang), style: .off)
    }

    /// 卡已经不在「摆着」、却没人填 `outcome` 时现拼的一行（防御；正常路上预览存储一定会填）。
    /// `appliedStamp`：办成时盖哪个章（草稿卡「已 记」、确认小票「已 改」）。过期的分钟数用规格 §6.2 的 10。
    static func fallback(state: KeeperCardState, title: String, appliedStamp: String, lang: String) -> KeeperStubModel {
        switch state {
        case .pending, .applied:
            return KeeperStubModel(stamp: appliedStamp, title: title, style: .done)
        case .declined:
            return declined(title: title, lang: lang)
        case .failed:
            return failed(title: title, reason: nil, lang: lang)
        case .expired:
            return expired(title: title, minutes: Int(AssistantLimits.previewExpiresAfterNudge / 60), lang: lang)
        }
    }

    // MARK: - 撤销那颗

    enum Undo: Equatable {
        /// 不画（没有回执 / 这条回执本来就撤不了）。
        case none
        /// 「撤销」，能点。
        case available
        /// 撤过了：整行画成灰纸（`KeeperStubUndone.face`），右边不画东西。
        case undone
    }

    /// 回执那条还在不在、撤没撤过、现在撤不撤得干净（去库里看）。
    /// 撤不撤得干净 = 按下去走的那一个判定（FX-E；原来只看结构 `canUndo(_:)`，撞了车也画「撤销」、一按没反应）：
    /// - Parameter group: 这条回执所在的那一组（同一次办成记下的全部回执，先记的在前；nil = 只有它自己）。整组一起问 ——
    ///   一次改几样时第一条单问会被同组后几条「压住」，整组问才是按下去真的会做的事（同 `AssistantPreviewStore.undoStub`）。
    static func undoState(_ record: ChangeRecord?, group: [UUID]? = nil, context: ModelContext) -> Undo {
        guard let record else { return .none }
        if record.isUndone { return .undone }
        guard HistoryEngine.canUndo(record) else { return .none }
        let members = (group ?? [record.id]).compactMap { HistoryEngine.record(id: $0, context: context) }.filter { $0.undoneAt == nil }
        return HistoryEngine.groupRefusal(members.isEmpty ? [record] : members, context: context) == nil ? .available : .none
    }

    /// 回执卡那一行用：组从预览存储里查（会话编排用的那一套；不给 = 全 App 那一套 `AssistantServices.shared`）。
    static func undoState(recordID: UUID?, context: ModelContext, previews: AssistantPreviewStore? = nil) -> Undo {
        guard let recordID else { return .none }
        let group = (previews ?? AssistantServices.shared.previews).undoGroup(containing: recordID)?.ids
        return undoState(HistoryEngine.record(id: recordID, context: context), group: group, context: context)
    }

    /// 右边那颗的字：只有「撤销」一种（撤过了的那一行没有钮，章换成「已撤销」，见 `KeeperStubUndone`）。
    static func undoTitle(_ state: Undo, lang: String) -> String? {
        switch state {
        case .none, .undone: return nil
        case .available: return L("撤销", "Undo", lang)
        }
    }
}
