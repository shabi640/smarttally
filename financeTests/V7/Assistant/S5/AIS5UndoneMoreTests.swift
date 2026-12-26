//
//  AIS5UndoneMoreTests.swift
//  financeTests · v7 第三轮 · 单元 S5 追加：聊天卡 · 撤销之后的另外几种（新稿 383eaeea 的 136，UI-SPEC「撤销之后的另外几种」）
//
//  ① 灰卡第二段：在回执页（52）上撤的 =「14:50 在回执页撤了」/ "undone 14:50 in History"；在小票页（08 / 19）上撤的、在聊天里撤的照旧「14:50 撤了」；
//     52 上撤没成，那一笔「在哪儿撤的」收回。
//  ② 136 稿图屏的三轮（`MockupScreensAIN4.build136`，中英）：记一张 / 批量换店再说「撤销」—— 灰卡两段 + 底下「已撤」；
//     改额度在回执页上撤 —— 灰卡「在回执页撤了」、底下不添「已撤」。卡上的字都走真的拼法（标题 = 那条回执的标题）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIS5UndoneMoreTests {

    private let zh = "zh-Hans"

    private func at(_ h: Int, _ m: Int) -> Date { MockupFixture.date(2026, 11, 24, h, m) }

    /// 把一条回执钉到 h:m 做的、h2:m2 撤的（撤销本身已经真的做过；只改两个时间，让字可预期）。
    private func pin(_ record: ChangeRecord, _ h: Int, _ m: Int, undone h2: Int, _ m2: Int, _ context: ModelContext) throws {
        record.at = at(h, m)
        record.undoneAt = at(h2, m2)
        try context.save()
    }

    private func edited(_ record: ChangeRecord) -> KeeperStubModel {
        KeeperStubCopy.done(stamp: KeeperChatCopy.stampEdited(zh), title: record.titleZh, sub: nil, recordID: record.id)
    }

    // MARK: - ① 在哪儿撤的

    @Test func onlyTheHistoryPageSaysWhereItWasUndone() throws {
        let w = try AIR1World()
        let coffee = try #require(ShopNaming.resolve("Coffee", context: w.context))

        // 52 上撤的改额度：「14:42 改的 · 14:50 在回执页撤了」（认不出回到了什么，只两段）。
        let limit = try ShopsEngine.setLimit(coffee, amount: 150, actor: .keeper, context: w.context)
        try HistoryModel.undoFromHistory(limit, context: w.context)
        try pin(limit, 14, 42, undone: 14, 50, w.context)
        #expect(KeeperStubUndone.undonePlaces[limit.id] == .history)
        #expect(KeeperStubUndone.face(edited(limit), context: w.context, lang: zh).sub == "14:42 改的 · 14:50 在回执页撤了")
        #expect(KeeperStubUndone.face(edited(limit), context: w.context, lang: "en").sub == "edited 14:42 · undone 14:50 in History")

        // 52 上撤的改金额（认得出回到了什么）：第三段照旧接在后面。
        let tx = try w.freshReceipt(merchant: "S5 Cafe", amount: 6.5)
        let edit = try #require(try ReceiptWriter.editAmount(tx, to: 9, context: w.context))
        try HistoryModel.undoFromHistory(edit, context: w.context)
        try pin(edit, 14, 5, undone: 14, 12, w.context)
        #expect(KeeperStubUndone.face(edited(edit), context: w.context, lang: zh).sub == "14:05 改的 · 14:12 在回执页撤了 · 回到 £6.50")

        // 小票页（08 / 14 / 19 的「撤销」= `ReceiptWriter.undo`）上撤的：照旧「撤了」，不记在哪儿撤的。
        let tx2 = try w.freshReceipt(merchant: "S5 Deli", amount: 4)
        let edit2 = try #require(try ReceiptWriter.editAmount(tx2, to: 5, context: w.context))
        try ReceiptWriter.undo(edit2, context: w.context)
        try pin(edit2, 14, 5, undone: 14, 12, w.context)
        #expect(KeeperStubUndone.undonePlaces[edit2.id] == nil)
        #expect(KeeperStubUndone.face(edited(edit2), context: w.context, lang: zh).sub == "14:05 改的 · 14:12 撤了 · 回到 £4.00")

        // 08 打出来的那张小票上的「撤销」（`ReceiptWriter.undoPayment`）：照旧。
        let tx3 = try w.freshReceipt(merchant: "S5 Bakery", amount: 3)
        let pay3 = try #require(HistoryEngine.recent(limit: 200, context: w.context).first {
            $0.changeKind == .addReceipt && $0.entityIDs.contains(tx3.id)
        })
        try ReceiptWriter.undoPayment(receiptID: tx3.id, context: w.context)
        try pin(pay3, 9, 41, undone: 9, 50, w.context)
        let card3 = KeeperStubCopy.logged(merchant: "S5 Bakery", amount: "£3.00", shopLabel: "咖啡铺", receiptNo: nil, at: at(9, 41),
                                          monthTotal: nil, stamps: 1, recordID: pay3.id, link: nil, lang: zh)
        #expect(KeeperStubUndone.face(card3, context: w.context, lang: zh).sub == "09:41 记的 · 09:50 撤了")

        // 聊天里撤的（说「撤销」那条路 = `HistoryEngine.undo(_:actor: .keeper)`；按回执卡上的钮 = `.me`）：照旧。
        for actor in [ChangeActor.keeper, .me] {
            let t = try w.freshReceipt(merchant: "S5 Bar", amount: 2)
            let e = try #require(try ReceiptWriter.editAmount(t, to: 3, context: w.context))
            try HistoryEngine.undo(e, actor: actor, context: w.context)
            try pin(e, 14, 5, undone: 14, 12, w.context)
            #expect(KeeperStubUndone.face(edited(e), context: w.context, lang: zh).sub == "14:05 改的 · 14:12 撤了 · 回到 £2.00")
        }

        // 52 上撤没成（撤销本身那一条不能再撤）：那一笔「在哪儿撤的」收回，不留着。
        let undoRecord = try #require(HistoryEngine.recent(limit: 200, context: w.context).first { $0.changeKind == .undo })
        #expect(throws: (any Error).self) { try HistoryModel.undoFromHistory(undoRecord, context: w.context) }
        #expect(KeeperStubUndone.undonePlaces[undoRecord.id] == nil)
    }

    /// 认不出回到了什么的「已撤」小字，英文照新稿（i18n-en-7）："Undid the 14:20 entry · this one can't be undone"。
    @Test func theUnknownResultLineFollowsTheNewEnglish() throws {
        let w = try AIR1World()
        let tx = try w.freshReceipt(merchant: "S5 Deli", amount: 3)
        let pay = try #require(HistoryEngine.recent(limit: 200, context: w.context).first {
            $0.changeKind == .addReceipt && $0.entityIDs.contains(tx.id)
        })
        try HistoryEngine.undo(pay, actor: .keeper, context: w.context)
        try pin(pay, 14, 5, undone: 14, 12, w.context)
        #expect(KeeperStubUndone.undidSub(pay, via: .said, lang: zh) == "撤的是 14:05 那一条 · 这条自己不能再撤")
        #expect(KeeperStubUndone.undidSub(pay, via: .said, lang: "en") == "Undid the 14:05 entry · this one can't be undone")
    }

    /// 「已撤」的标题（认不出回到了什么的那种）：会话流里有那张原卡 ⇒ 接那张卡的标题；没有 ⇒ 回执页那条记录的标题；
    /// 认得出回到了什么的（98 那两种）一个字不变。
    @Test func theUndidTitleUsesTheCardAboveWhenTheChatHasIt() throws {
        let w = try AIR1World()
        let tx = try w.freshReceipt(merchant: "S5 Deli", amount: 3)
        let pay = try #require(HistoryEngine.recent(limit: 200, context: w.context).first {
            $0.changeKind == .addReceipt && $0.entityIDs.contains(tx.id)
        })
        let chat = KeeperChat()
        chat.begin(said: "S5 Deli 3", scrollsIntoView: false)
            .add(.stub(KeeperStubCopy.logged(merchant: "S5 Deli", amount: "£3.00", shopLabel: "咖啡铺", receiptNo: nil, at: at(9, 41),
                                             monthTotal: nil, stamps: 1, recordID: pay.id, link: nil, lang: zh)))
        try HistoryEngine.undo(pay, actor: .keeper, context: w.context)
        #expect(KeeperStubUndone.cardTitle(for: pay.id, in: chat) == "S5 Deli £3.00 → 咖啡铺")
        #expect(KeeperStubUndone.undidStub(pay, via: .said, chat: chat, lang: zh).title == "撤回去了 · S5 Deli £3.00 → 咖啡铺")
        #expect(KeeperStubUndone.undidPreviewStub(pay, chat: chat, lang: zh).title == "撤回去了 · S5 Deli £3.00 → 咖啡铺")
        // 会话流里没有那张卡（撤的是更早的、别处记的）：照旧用那条记录的标题。
        #expect(KeeperStubUndone.undidStub(pay, via: .said, chat: KeeperChat(), lang: zh).title == "撤回去了 · \(pay.titleZh)")
        #expect(KeeperStubUndone.undidPreviewStub(pay, lang: zh).title == "撤回去了 · \(pay.titleZh)")
        // 认得出回到了什么的（改金额）：会话流里有卡也照旧「…回到 £X」。
        let tx2 = try w.freshReceipt(merchant: "S5 Cafe", amount: 6.5)
        let edit = try #require(try ReceiptWriter.editAmount(tx2, to: 9, context: w.context))
        chat.begin(said: "", scrollsIntoView: false)
            .add(.stub(KeeperStubCopy.done(stamp: KeeperChatCopy.stampEdited(zh), title: edit.titleZh, sub: nil, recordID: edit.id)))
        try HistoryEngine.undo(edit, actor: .keeper, context: w.context)
        #expect(KeeperStubUndone.undidStub(edit, via: .said, chat: chat, lang: zh).title == "撤回去了 · S5 Cafe回到 £6.50")
    }

    // MARK: - ② 136 稿图屏

    @Test(arguments: ["zh-Hans", "en"])
    func the136ScreenLaysOutThreeRounds(_ lang: String) throws {
        let w = try F5World(lang: lang, consent: .declined, deviceReady: true, steps: [])
        let chat = KeeperChat()
        MockupScreensAIN4.build136(chat: chat, context: w.context, lang: lang)
        let en = lang == "en"
        #expect(chat.turns.map(\.said) == (en ? ["Starbucks 32", "Move this month's Tesco to Grocery", "Set coffee limit to 150"]
                                              : ["星巴克 32", "这个月 Tesco 都改成日用", "咖啡额度改成 150"]))
        try #require(chat.turns.count == 3)
        func face(_ model: KeeperStubModel?) throws -> KeeperStubFace {
            KeeperStubUndone.face(try #require(model), context: w.context, lang: lang)
        }
        func record(_ model: KeeperStubModel?) throws -> ChangeRecord {
            let id = try #require(model?.recordID)
            return try #require(HistoryEngine.record(id: id, context: w.context))
        }

        // ① 记一张 → 说「撤销」：灰卡两段，底下「已撤」（标题 = 那条回执自己的标题）。
        #expect(chat.turns[0].blocks.count == 2)
        guard case .draft(let paid)? = chat.turns[0].blocks.first, case .confirm(let undid1)? = chat.turns[0].blocks.last else {
            Issue.record("第一轮应是草稿卡收成的那一行 + 底下「已撤」"); return
        }
        #expect(paid.outcome?.title == (en ? "Starbucks £32.00 → Coffee" : "星巴克 £32.00 → 咖啡铺"))
        let f1 = try face(paid.outcome)
        #expect(f1.look == .undone)
        #expect(f1.struck)
        #expect(f1.stamp == (en ? "UNDONE" : "已撤销"))
        #expect(f1.sub == (en ? "logged 14:05 · undone 14:12" : "14:05 记的 · 14:12 撤了"))
        let pay = try record(paid.outcome)
        #expect(undid1.outcome?.stamp == (en ? "UNDO" : "已 撤"))
        // 标题接上面那张卡自己的标题（新稿 136 的画法，第三轮 S5 收尾）；那条回执自己的标题是「记了 星巴克 £32.00」。
        #expect(undid1.outcome?.title == (en ? "Undone · Starbucks £32.00 → Coffee" : "撤回去了 · 星巴克 £32.00 → 咖啡铺"))
        #expect(pay.titleZh == (en ? "记了 Starbucks £32.00" : "记了 星巴克 £32.00"))      // 英文夹具里商户名本来就是英文
        #expect(undid1.outcome?.sub == (en ? "Undid the 14:05 entry · this one can't be undone" : "撤的是 14:05 那一条 · 这条自己不能再撤"))

        // ② 批量换店 → 说「撤销」：灰卡两段（几张一起搬的认不出回到了什么），底下「已撤」。
        #expect(chat.turns[1].blocks.count == 2)
        guard case .confirm(let moved)? = chat.turns[1].blocks.first, case .confirm(let undid2)? = chat.turns[1].blocks.last else {
            Issue.record("第二轮应是批量换店收成的那一行 + 底下「已撤」"); return
        }
        let move = try record(moved.outcome)
        #expect(move.changeKind == .editShop)
        #expect(move.entityIDs.count >= 2)
        #expect(moved.outcome?.title == (en ? move.titleEn : move.titleZh))
        let f2 = try face(moved.outcome)
        #expect(f2.look == .undone)
        #expect(f2.sub == (en ? "edited 14:20 · undone 14:26" : "14:20 改的 · 14:26 撤了"))
        #expect(undid2.outcome?.title == (en ? "Undone · \(move.titleEn)" : "撤回去了 · \(move.titleZh)"))
        #expect(undid2.outcome?.sub == (en ? "Undid the 14:20 entry · this one can't be undone" : "撤的是 14:20 那一条 · 这条自己不能再撤"))

        // ③ 改额度 → 在回执页（52）上撤：灰卡「在回执页撤了」，底下不添「已撤」。
        #expect(chat.turns[2].blocks.count == 1)
        guard case .confirm(let limitCard)? = chat.turns[2].blocks.first else { Issue.record("第三轮应只有改额度收成的那一行"); return }
        let limit = try record(limitCard.outcome)
        #expect(limit.changeKind == .setLimit)
        #expect(limitCard.outcome?.title == (en ? limit.titleEn : limit.titleZh))
        let f3 = try face(limitCard.outcome)
        #expect(f3.look == .undone)
        #expect(f3.sub == (en ? "edited 14:42 · undone 14:50 in History" : "14:42 改的 · 14:50 在回执页撤了"))
    }
}
