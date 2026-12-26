//
//  AssistantPreviewStore+Thread.swift
//  finance · v7 AI 接口批 · 一句话线上的卡：收起一张还摆着的卡（FX-A · R1-13；契约 §2.12 的加法，不改预览存储本体）
//
//  原则（R1-13）：一句话线上同一时刻只有一张活着的草稿卡；掌柜引擎改口 / 说了不记、或者模型提了同类的新提议，
//  旧的那张就收起来 —— ⛔ 不写库，卡变成「没办」那一行，小字照实写为什么（不是「你按了算了」）。
//  落点就是一次 `resolve(.decline)`：同一个 id 只生效一次、正在 `apply` 的不动、过了期限的照旧算过期；
//  了结之后存储会按登记方给的 `say` 换掉那一轮的话（掌柜引擎那条路会换成「好，没动。」），这里把那一轮原来的话放回去 ——
//  那一轮说的是它自己那张卡，收起它的是后面那一句，后面那一句自己会说。
//  模型那一头：工具那条路的卡被收起来时，循环在事件里多带一格 `withdrawn`、新卡的结果里点名 `replaced`（`AssistantToolLoop.noteRetired`）。
//

import Foundation

extension AssistantPreviewStore {

    /// 收起一张还摆着的卡（不写库）。`sub` = 回执行那一行小字；`turn` = 卡所在的那一轮（了结时存储会换它的话，这里换回去）。
    /// 收成了回 true；已经了结 / 正在写 / 认不出 ⇒ false，什么都不动。
    @discardableResult
    func retire(_ previewID: String, sub: String, turn: KeeperChatTurn?, lang: String, now: Date) -> Bool {
        guard outcome(previewID) == nil, draftCard(previewID) != nil || confirmCard(previewID) != nil else { return false }
        let said = turn?.say
        let result = resolve(previewID, .decline, now: now)
        guard result.status == .declined else { return false }
        turn?.say = said
        let title = confirmCard(previewID)?.title
            ?? draftCard(previewID).map { AssistantPreviewCopy.draftTitle($0.draft, lang: lang) } ?? ""
        let stub = KeeperStubModel(stamp: KeeperChatCopy.stampNotDone(lang), title: title, sub: sub, style: .off)
        draftCard(previewID)?.outcome = stub
        confirmCard(previewID)?.outcome = stub
        return true
    }

    /// 还摆着的草稿卡（任何一条路摆的，登记先后）。
    var pendingDraftIDs: [String] { pendingIDs.filter { draftCard($0) != nil } }
}
