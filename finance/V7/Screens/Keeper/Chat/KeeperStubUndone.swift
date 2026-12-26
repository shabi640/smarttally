//
//  KeeperStubUndone.swift
//  finance · v7 AI 接口批 · 第二轮 · 单元 N4：撤销之后的回执卡（稿图 98；RULINGS F3-14；UI-SPEC §3.18「撤销之后」一行、§8「撤销了一条」）
//
//  两样东西：
//  ① **原来那条回执卡就地变样**（`face`）：那条回执在库里撤过了（`undoneAt != nil`）⇒ 灰纸、标题划掉、章换成灰框「已撤销」、
//     「撤销」钮和「+1 章」都没了，小字换成三段「14:05 改的 · 14:12 撤了 · 回到 £32.00」，点它去回执页（52）。
//     撤没撤**每次画的时候去库里看**（同原来那颗「撤销 / 已撤销」）：在聊天里撤、在回执页撤、在 08 / 19 撤，会话流切频道回来重画，都照实。
//  ② **会话流底下添的那一条「已撤」**（`undid…`）：章「已 撤」（和别的章一样歪、橙框）、标题「撤回去了 · …」、没有撤销钮，
//     点它去它撤回来的那样东西（`KeeperStubModel.undid` → `HistoryModel.destination`，点的时候现查）。小字两种：
//     说「撤销」过了确认小票的 =「撤的是 14:05「改金额」· 这条自己不能再撤」；在回执卡上按的 =「14:13 你在回执卡上按的「撤销」· 章还回 2 个」
//     （有章还回来才写后半句）。在回执页（52）上撤的不添这一条（F3-14）。
//
//  第三段 / 标题后半 / 掌柜那句都从同一个 `result(of:)` 来：认得出「回到了什么」的才写（改金额 / 改时间 / 换店 →「回到 X」，X 与 91 确认小票
//  「会回到」那一行同一个值；删小票 →「小票回来了」）；认不出的（记一笔、改备注、贴纸、店、电力……）**只印前两段、标题用那条回执自己的标题**，不编。
//  英文照 `mockups/i18n-en-5.js`（UNDONE / UNDO、"edited # · undone # · back to #"…）。
//
//  第三轮 S5（新稿 383eaeea 的 136「撤销之后的另外几种」）：
//  · 在回执页（52）上撤的：灰卡第二段写「14:50 在回执页撤了」/ "undone 14:50 in History"（`i18n-en-7.js`）。灰卡得知道是在哪儿撤的 ——
//    回执页撤之前记一笔「在哪儿撤的」（`noteUndone(_:in:)`，按回执 id、只在内存里，会话流本来就只在内存里），⛔ 不进库、不动 `HistoryEngine.undo`。
//    在小票页（08）/ AA 小票（19）上撤的、在聊天里撤的（说「撤销」/ 按回执卡的钮）都不记，照旧「14:50 撤了」（稿图没写 08 / 19 怎么说，不新编字）。
//  · 认不出回到了什么的「已撤」小字，英文照 `i18n-en-7.js`："Undid the 14:20 entry · this one can't be undone"（原来 "undid the 14:20 one · can't be undone itself"）。
//

import Foundation
import SwiftData

/// 撤回去之后那样东西回到了什么（认得出的两种）。
enum KeeperUndoResult: Equatable, Sendable {
    /// 改了小票的一格又撤回去：`merchant` 那张回到 `value`（金额 / 时间 / 店，与 91「会回到」同值）。
    case backTo(merchant: String, value: String)
    /// 删了一张小票又撤回去：那张（`merchant` `money`）回来了。
    case receiptBack(merchant: String, money: String)
}

/// 回执卡办成的是哪一种（从章上的字认）：撤销之后小字第一段「14:05 改的」的动词。
/// ⚠️ 章的字只有 `KeeperChatCopy.stampLogged / Edited / Deleted / Received` 四个；以后加章（「已 还」……）要在这里补一档，
/// 不补的那种第一段只印时间（不编动词）。
enum KeeperStubAct: CaseIterable, Sendable {
    case logged, edited, deleted, received, repaid

    @MainActor static func of(stamp: String) -> KeeperStubAct? {
        allCases.first { act in [act.stamp("zh-Hans"), act.stamp("en")].contains(stamp) }
    }

    @MainActor func stamp(_ lang: String) -> String {
        switch self {
        case .logged: return KeeperChatCopy.stampLogged(lang)
        case .edited: return KeeperChatCopy.stampEdited(lang)
        case .deleted: return KeeperChatCopy.stampDeleted(lang)
        case .received: return KeeperChatCopy.stampReceived(lang)
        case .repaid: return KeeperChatCopy.stampRepaid(lang)
        }
    }

    /// 「14:05 改的」/ "edited 14:05"。
    func did(at time: String, _ lang: String) -> String {
        switch self {
        case .logged: return L("\(time) 记的", "logged \(time)", lang)
        case .edited: return L("\(time) 改的", "edited \(time)", lang)
        case .deleted: return L("\(time) 删的", "deleted \(time)", lang)
        case .received: return L("\(time) 收的", "received \(time)", lang)
        case .repaid: return L("\(time) 还的", "repaid \(time)", lang)
        }
    }
}

/// 回执卡那一行这一刻该画成什么样（视图只照它画；单测直接调 `KeeperStubUndone.face`）。
struct KeeperStubFace: Equatable {
    enum Look: Equatable { case done, off, fail, undone }
    var look: Look
    var stamp: String
    /// 标题要不要划掉（只有撤销之后的灰纸）。标题本身仍是 `model.title`（N5 往里夹方向标，照样划）。
    var struck: Bool
    var sub: String?
    /// 右边「+1 章」；nil = 不贴。
    var gain: String?
    /// 右边那颗「撤销」。
    var undo: KeeperStubCopy.Undo
    /// 点这一行去哪（「已撤」那一条点的时候现查，见 `KeeperStubModel.undid`）。
    var link: KeeperLinkTarget?
    /// 小字里要加粗的那几段（第六轮 R6B：不是主币种的回执，「JPY 日元」黑色加粗）。撤销之后的灰纸一律空（小字换成三段、整句 #4F4E4A）。
    var subBold: [String] = []
}

@MainActor
enum KeeperStubUndone {

    // MARK: - 章

    /// 撤销之后原卡上的章（稿图 98「已撤销」；英文 i18n-en-3「已撤销」= UNDONE）。
    static func stampUndone(_ lang: String) -> String { L("已撤销", "UNDONE", lang) }
    /// 底下添的那一条的章（稿图 98「已 撤」；英文 i18n-en-5 = UNDO）。
    static func stampUndid(_ lang: String) -> String { L("已 撤", "UNDO", lang) }

    // MARK: - 在哪儿撤的（新稿 136）

    /// 撤的那一下在哪一页。现在只有回执页（52）记；别处撤的不记（灰卡照旧「14:50 撤了」）。
    enum UndonePlace: Equatable, Sendable { case history }

    /// 回执 id → 在哪儿撤的。只在内存里：会话流本来就只在内存里，App 重开之后灰卡也跟着没了，用不着进库。
    private(set) static var undonePlaces: [UUID: UndonePlace] = [:]

    /// 回执页撤之前记一笔（撤之前记：撤的那一下会发库变了的事件，会话流要是正开着、重画时就已经认得）。撤没成就 `forgetUndone` 收回。
    static func noteUndone(_ recordID: UUID, in place: UndonePlace) { undonePlaces[recordID] = place }
    static func forgetUndone(_ recordID: UUID) { undonePlaces[recordID] = nil }

    // MARK: - 原卡就地变样

    /// 这一行这一刻的样子：办成的、带回执的、那条回执在库里已经撤过 ⇒ 灰纸（小字三段、点它去 52）；别的照原样（撤销钮照判定画）。
    static func face(_ model: KeeperStubModel, context: ModelContext, previews: AssistantPreviewStore? = nil,
                     lang: String) -> KeeperStubFace {
        let record = model.recordID.flatMap { HistoryEngine.record(id: $0, context: context) }
        if model.style == .done, let record, let undoneAt = record.undoneAt {
            return KeeperStubFace(look: .undone, stamp: stampUndone(lang), struck: true,
                                  sub: undoneSub(act: model.act, at: record.at, undoneAt: undoneAt, result: result(of: record, lang: lang),
                                                 place: undonePlaces[record.id], lang: lang),
                                  gain: nil, undo: .none, link: .route(.history, channel: nil), subBold: [])
        }
        let look: KeeperStubFace.Look
        switch model.style {
        case .done: look = .done
        case .off: look = .off
        case .fail: look = .fail
        }
        var undo = KeeperStubCopy.Undo.none
        if let id = model.recordID {
            let group = (previews ?? AssistantServices.shared.previews).undoGroup(containing: id)?.ids
            undo = KeeperStubCopy.undoState(record, group: group, context: context)
        }
        return KeeperStubFace(look: look, stamp: model.stamp, struck: false, sub: model.sub, gain: model.gain,
                              undo: undo, link: model.link, subBold: model.subBold)
    }

    /// 撤销之后的三段小字：「14:05 改的 · 14:12 撤了 · 回到 £32.00」/「14:06 删的 · 14:13 撤了 · 小票回来了」；
    /// 第三段认不出就不印；章认不出（以后加的章没补 `KeeperStubAct`）第一段只印时间。
    /// `place`：在哪儿撤的（只有回执页记，见 `noteUndone`）⇒ 第二段「14:50 在回执页撤了」（新稿 136）；nil = 照旧「14:50 撤了」。
    static func undoneSub(act: KeeperStubAct?, at: Date, undoneAt: Date, result: KeeperUndoResult?, place: UndonePlace? = nil,
                          lang: String) -> String {
        let time = STDates.hm(at)
        let when = STDates.hm(undoneAt)
        let undone = place == .history ? L("\(when) 在回执页撤了", "undone \(when) in History", lang) : L("\(when) 撤了", "undone \(when)", lang)
        var parts = [act?.did(at: time, lang) ?? time, undone]
        switch result {
        case .backTo(_, let value)?: parts.append(L("回到 \(value)", "back to \(value)", lang))
        case .receiptBack?: parts.append(L("小票回来了", "receipt is back", lang))
        case nil: break
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - 回到了什么

    /// 这条回执撤回去之后回到了什么。只认两类、且只认单张小票的（批量删、一次动了几张的不认）：
    /// · 改金额 / 改时间 / 换店：载荷里唯一那条 `.patchTransaction(before)` 的那一格（写法同 `AssistantUndoPlan.make` 的「会回到」）；
    /// · 删小票：载荷里唯一一张不是欠条的 `.restoreTransaction`（AA 小票连带删掉的欠条也在载荷里，不算）。
    /// 改备注不认：贴纸也记成 `editNote`（`StickerEngine`），回到的那句备注可能根本没变过。
    static func result(of record: ChangeRecord, lang: String) -> KeeperUndoResult? {
        let ops = record.undoPlan?.ops ?? []
        switch record.changeKind {
        case .editAmount?, .editTime?, .editShop?:
            let patches = ops.compactMap { op -> TransactionSnapshot? in
                if case .patchTransaction(let before) = op { return before } else { return nil }
            }
            guard patches.count == 1, let before = patches.first else { return nil }
            let value: String
            switch record.changeKind {
            case .editAmount?: value = STMoney.exact(abs(before.amount), before.currencyCode)
            case .editTime?: value = "\(STDates.md(before.date)) \(STDates.hm(before.date))"
            default: value = ShopNaming.displayName(canonical: before.category, lang: lang)
            }
            return .backTo(merchant: before.merchant, value: value)
        case .deleteReceipt?:
            let debts: Set<String> = [LedgerEntryKind.loanOut.rawValue, LedgerEntryKind.loanRepay.rawValue]
            let receipts = ops.compactMap { op -> TransactionSnapshot? in
                if case .restoreTransaction(let snap) = op, !debts.contains(snap.entryKind ?? "") { return snap } else { return nil }
            }
            guard receipts.count == 1, let snap = receipts.first else { return nil }
            let money = STMoney.exact(abs(snap.amount), snap.currencyCode)
            return .receiptBack(merchant: snap.merchant, money: snap.amount < 0 ? "+" + money : money)
        default:
            return nil
        }
    }

    // MARK: - 底下添的「已撤」

    enum Via: Equatable {
        /// 说「撤销」、过了确认小票（91）按「好 · 撤回去」。
        case said
        /// 在回执卡上按的「撤销」：`at` 按的那一刻，`stampsBack` 撤完还回来的章（0 = 不写后半句）。
        case tapped(at: Date, stampsBack: Int)
    }

    /// 「撤回去了 · 星巴克回到 £32.00」/「撤回去了 · 星巴克 £4.60 的小票回来了」；认不出回到了什么 =「撤回去了 · 那条回执的标题」。
    static func undidTitle(_ record: ChangeRecord, cardTitle: String? = nil, lang: String) -> String {
        switch result(of: record, lang: lang) {
        case .backTo(let merchant, let value)?:
            return L("撤回去了 · \(merchant)回到 \(value)", "Undone · \(merchant) back to \(value)", lang)
        case .receiptBack(let merchant, let money)?:
            return L("撤回去了 · \(merchant) \(money) 的小票回来了", "Undone · the \(merchant) \(money) receipt is back", lang)
        case nil:
            let title = cardTitle ?? L(zh: record.titleZh, en: record.titleEn, lang)
            return L("撤回去了 · \(title)", "Undone · \(title)", lang)
        }
    }

    /// 会话流里那张原卡（同一个回执 id、办成的那一行）的标题；会话流里没有那张卡 = nil。
    /// 第三轮 S5 收尾（新稿 136 的画法，总控 11-12 照同类推）：认不出回到了什么的「已撤」，标题接上面那张卡自己的标题
    ///（「撤回去了 · 星巴克 £32.00 → 咖啡铺」）；会话流里没有那张卡（撤的是更早的、别处记的）照旧用回执页那条记录的标题。
    static func cardTitle(for recordID: UUID, in chat: KeeperChat?) -> String? {
        guard let chat else { return nil }
        for turn in chat.turns.reversed() {
            for block in turn.blocks.reversed() {
                var model: KeeperStubModel?
                if case .stub(let m) = block { model = m }
                if case .draft(let card) = block { model = card.outcome }
                if case .confirm(let card) = block { model = card.outcome }
                if let m = model, m.recordID == recordID, m.undid == nil, !m.title.isEmpty { return m.title }
            }
        }
        return nil
    }

    /// 小字。说的：「撤的是 14:05「改金额」· 这条自己不能再撤」；按的：「14:13 你在回执卡上按的「撤销」· 章还回 2 个」。
    /// RULINGS F6-22（用户 11-11 晚答 N4 的第 3 题）：说不出回到了什么的那些种类（批量换店、收摊、改额度、欠条、还钱…，`result(of:) == nil`）
    /// 引号里不再重复一遍回执的标题（标题已经印在「撤回去了 · …」里）：「撤的是 14:05 那一条 · 这条自己不能再撤」。
    static func undidSub(_ record: ChangeRecord, via: Via, lang: String) -> String {
        switch via {
        case .said:
            if result(of: record, lang: lang) == nil {
                return L("撤的是 \(STDates.hm(record.at)) 那一条 · 这条自己不能再撤",
                         "Undid the \(STDates.hm(record.at)) entry · this one can't be undone", lang)     // 英文照 i18n-en-7（新稿 136）
            }
            let what = actionName(record, lang: lang)
            return L("撤的是 \(STDates.hm(record.at))「\(what)」· 这条自己不能再撤",
                     "undid the \(STDates.hm(record.at)) \"\(what)\" · can't be undone itself", lang)
        case .tapped(let at, let back):
            let head = L("\(STDates.hm(at)) 你在回执卡上按的「撤销」", "\(STDates.hm(at)) you tapped Undo on the card", lang)
            guard back > 0 else { return head }
            return head + L("· 章还回 \(back) 个", back == 1 ? " · 1 stamp returned" : " · \(back) stamps returned", lang)
        }
    }

    /// 「撤的是 14:05「改金额」」里引号中那几个字：改小票的四种用确认小票标题里的那个词（`AssistantWriteToolsReceiptCopy.editTitle`），
    /// 别的用那条回执自己的标题（「删了 星巴克 £4.60」）。
    static func actionName(_ record: ChangeRecord, lang: String) -> String {
        switch record.changeKind {
        case .editAmount?: return L("改金额", "edit amount", lang)
        case .editTime?: return L("改时间", "edit time", lang)
        case .editNote?: return L("改备注", "edit note", lang)
        case .editShop?: return L("换店", "move shop", lang)
        default: return L(zh: record.titleZh, en: record.titleEn, lang)
        }
    }

    /// 掌柜那一句（规则 / 端侧那条路；联网那条路是模型自己说）：「撤回去了，星巴克那张回到 £32.00。」；认不出 = 原来那句「撤回去了。」。
    static func say(_ record: ChangeRecord?, lang: String) -> String {
        switch record.flatMap({ result(of: $0, lang: lang) }) {
        case .backTo(let merchant, let value)?:
            return L("撤回去了，\(merchant)那张回到 \(value)。", "Undone. The \(merchant) one is back to \(value).", lang)
        case .receiptBack(let merchant, let money)?:
            return L("撤回去了，\(merchant) \(money) 的小票回来了。", "Undone. The \(merchant) \(money) receipt is back.", lang)
        case nil:
            return L("撤回去了。", "Undone.", lang)
        }
    }

    /// 底下添的那一条（会话流里的回执卡）。没有撤销钮（`recordID` 不给）；点它去 `record` 改的那样东西（`undid`）。
    /// `chat`：会话流（找上面那张原卡的标题，`cardTitle(for:in:)`）；nil = 不找，用回执页那条记录的标题。
    static func undidStub(_ record: ChangeRecord, via: Via, chat: KeeperChat? = nil, lang: String) -> KeeperStubModel {
        KeeperStubModel(stamp: stampUndid(lang), title: undidTitle(record, cardTitle: cardTitle(for: record.id, in: chat), lang: lang),
                        sub: undidSub(record, via: via, lang: lang), style: .done, undid: record.id)
    }

    /// 同上，给预览存储那条路（确认小票按了「好」之后收成的那一行）。
    static func undidPreviewStub(_ record: ChangeRecord, chat: KeeperChat? = nil, lang: String) -> AssistantPreviewStub {
        AssistantPreviewStub(stamp: stampUndid(lang), title: undidTitle(record, cardTitle: cardTitle(for: record.id, in: chat), lang: lang),
                             sub: undidSub(record, via: .said, lang: lang), undid: record.id)
    }

    /// 「已撤」那一条点下去去哪：它撤回来的那样东西（同 52 屏点一行，`HistoryModel.destination`）；东西已经不在了 = nil。
    static func link(undid recordID: UUID, context: ModelContext) -> KeeperLinkTarget? {
        guard let record = HistoryEngine.record(id: recordID, context: context) else { return nil }
        switch HistoryModel.destination(for: record, context: context) {
        case .route(let r)?: return .route(r, channel: nil)
        case .channel(let c)?: return .channel(c)
        case nil: return nil
        }
    }

    // MARK: - 章还回几个

    /// 撤之前拍一下：现在被收着的章（stamp / noteStamp）。
    static func revokedStamps(context: ModelContext) -> Set<UUID> {
        let stamp = AwardKind.stamp.rawValue, note = AwardKind.noteStamp.rawValue
        let rows = (try? context.fetch(FetchDescriptor<Award>(predicate: #Predicate {
            ($0.kind == stamp || $0.kind == note) && $0.revokedAt != nil
        }))) ?? []
        return Set(rows.map(\.id))
    }

    /// 撤完再数：撤之前收着、现在又算数的章（撤销删小票时放回来的那几枚；放回的方向由引擎定，这里只数结果）。
    static func stampsBack(since revoked: Set<UUID>, context: ModelContext) -> Int {
        guard !revoked.isEmpty else { return 0 }
        let ids = Array(revoked)
        let descriptor = FetchDescriptor<Award>(predicate: #Predicate { ids.contains($0.id) && $0.revokedAt == nil })
        return (try? context.fetchCount(descriptor)) ?? 0
    }
}

extension KeeperStubModel {
    /// 章认出来的那一种（撤销之后小字第一段的动词）。
    var act: KeeperStubAct? { KeeperStubAct.of(stamp: stamp) }
}
