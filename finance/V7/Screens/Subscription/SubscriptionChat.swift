//
//  SubscriptionChat.swift
//  finance · v7 第三轮 —— 问掌柜订阅的事摆进会话流的那一下（稿图 112；RULINGS F8-44）
//
//  S4 合线（2026-11-12）：认法、答句、去处条、去处只有一套 ——
//    `KeeperSubscriptionRules.ask`（认，S1）→ `KeeperSubscriptionCopy.reply`（一句话 + 加粗 + 去处条，八档 × 中英）→ `KeeperSubscriptionLinks.target`（去处）
//  全在 `finance/V7/Keeper/KeeperSubscriptionRules.swift`。这里只负责把那一份摆进会话流：一句话（带加粗）+ 至多一条去处条。
//  · 真的对掌柜说：`KeeperEngine.reply` 认出来 → `KeeperOutcome.present(.subscription(…))` → `KeeperConversation.present` 调 `add(_:to:)`；
//  · 稿图屏 112 的 prepare：`post(said:…)` 把那句话走一遍同一个 `ask` → `reply` → `add(_:to:)`。
//  两条路拼出来的是同一句话（S2b 原来在这里另有一套答句与去处，去重时删了；两路不同的地方留了哪句见 S4-NOTES 第 2 节）。
//

import Foundation

@MainActor
enum SubscriptionChat {

    /// 已经开好的那一轮里放答句和去处条。
    static func add(_ reply: KeeperSubscriptionReply, to turn: KeeperChatTurn) {
        turn.say = KeeperSay(reply.say, bold: reply.bold)
        if let strip = reply.strip {
            turn.add(.gostrip(KeeperGoStripModel(title: strip.title, sub: strip.sub, target: KeeperSubscriptionLinks.target(strip.destination))))
        }
    }

    /// 开一轮：你那句 + （规则认得的话）掌柜的答句与去处条。规则不认就只有你那一句。`scrollsIntoView`：稿图屏塞的不滚。
    @discardableResult
    static func post(said: String, snapshot: SubscriptionSnapshot, lang: String, bills: [KeeperSubscriptionAsk.BillRef],
                     at: Date? = nil, chat: KeeperChat? = nil, scrollsIntoView: Bool = true) -> KeeperChatTurn {
        let turn = (chat ?? .shared).begin(said: said, at: at, scrollsIntoView: scrollsIntoView)
        if let ask = KeeperSubscriptionRules.ask(said, bills: bills) {
            add(KeeperSubscriptionCopy.reply(ask, snapshot: snapshot, lang: lang), to: turn)
        }
        return turn
    }
}
