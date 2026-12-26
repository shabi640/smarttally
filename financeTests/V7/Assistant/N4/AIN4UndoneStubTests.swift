//
//  AIN4UndoneStubTests.swift
//  financeTests · v7 AI 接口批 · 第二轮 · 单元 N4：撤销之后的回执卡（稿图 98；RULINGS F3-14 / F3-15）
//
//  钉的：① 原卡就地变灰纸（章「已撤销」、标题划掉、撤销钮和「+1 章」没了、小字三段：改金额 / 删 / 记一张三种，中英）；
//  ② 底下添的「已撤」两种小字（说的 / 按的；章还回几个）、标题、没有撤销钮、点它去撤回来的那样东西；
//  ③ 三条路：回执卡上按「撤销」（另起一轮、前面没有话）/ 联网 `propose_undo`（确认小票收成「已撤」，不另起一轮）/
//     规则·端侧的「撤销」（同上 + 掌柜那句照实说回到了什么）；回执页（52）上撤的不添；撤过的不能再撤；换一个 context 重画照实；
//  ④ 52 黑块那一行没有后半句了（中英）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIN4UndoneStubTests {

    private let zh = "zh-Hans"

    private func at(_ h: Int, _ m: Int) -> Date { MockupFixture.date(2026, 11, 24, h, m) }

    /// 把一条回执钉到 h:m 做的、h2:m2 撤的（撤销本身已经真的做过；只改两个时间，让字可预期）。
    private func pin(_ record: ChangeRecord, _ h: Int, _ m: Int, undone h2: Int, _ m2: Int, _ context: ModelContext) throws {
        record.at = at(h, m)
        record.undoneAt = at(h2, m2)
        try context.save()
    }

    private func payRecord(_ txID: UUID, _ context: ModelContext) throws -> ChangeRecord {
        try #require(HistoryEngine.recent(limit: 200, context: context).first { $0.changeKind == .addReceipt && $0.entityIDs.contains(txID) })
    }

    // MARK: - ① 原卡就地变样

    /// 改金额：撤之前照原样（章、小字、+1 章、「撤销」）；撤之后灰纸「14:05 改的 · 14:12 撤了 · 回到 £6.50」、点它去 52。
    @Test func anEditedCardTurnsGreyWithThreeSegments() throws {
        let w = try AIR1World()
        let tx = try w.freshReceipt(merchant: "N4 Cafe", amount: 6.5)
        let edit = try #require(try ReceiptWriter.editAmount(tx, to: 9, context: w.context))
        let model = KeeperStubCopy.done(stamp: KeeperChatCopy.stampEdited(zh), title: edit.titleZh, sub: "14:05 · 掌柜做的",
                                        recordID: edit.id, gain: "+1 章", link: .route(.receipt(tx.id), channel: nil))
        let before = KeeperStubUndone.face(model, context: w.context, previews: w.previews, lang: zh)
        #expect(before.look == .done)
        #expect(before.stamp == "已 改")
        #expect(before.struck == false)
        #expect(before.sub == "14:05 · 掌柜做的")
        #expect(before.gain == "+1 章")
        #expect(before.undo == .available)
        #expect(before.link == .route(.receipt(tx.id), channel: nil))

        try HistoryEngine.undo(edit, context: w.context)
        try pin(edit, 14, 5, undone: 14, 12, w.context)
        let after = KeeperStubUndone.face(model, context: w.context, previews: w.previews, lang: zh)
        #expect(after.look == .undone)
        #expect(after.stamp == "已撤销")
        #expect(after.struck)
        #expect(after.sub == "14:05 改的 · 14:12 撤了 · 回到 £6.50")
        #expect(after.gain == nil)
        #expect(after.undo == .none)
        #expect(after.link == .route(.history, channel: nil))
        #expect(KeeperStubCopy.undoTitle(after.undo, lang: zh) == nil)          // 右边那颗不画（不再是「已撤销」那颗字）

        let en = KeeperStubUndone.face(model, context: w.context, previews: w.previews, lang: "en")
        #expect(en.stamp == "UNDONE")
        #expect(en.sub == "edited 14:05 · undone 14:12 · back to £6.50")
    }

    /// 删小票：「14:06 删的 · 14:13 撤了 · 小票回来了」；记一张：第三段写不出（撤完小票没了，不是「回到」也不是「回来了」）只印前两段。
    @Test func deletedAndLoggedCardsSayWhatTheyCan() throws {
        let w = try AIR1World()
        let gone = try w.freshReceipt(merchant: "N4 Bakery", amount: 4.6)
        let delete = try ReceiptWriter.delete(gone, context: w.context)
        try HistoryEngine.undo(delete, context: w.context)
        try pin(delete, 14, 6, undone: 14, 13, w.context)
        let deleted = KeeperStubCopy.done(stamp: KeeperChatCopy.stampDeleted(zh), title: delete.titleZh, sub: nil, recordID: delete.id)
        #expect(KeeperStubUndone.face(deleted, context: w.context, lang: zh).sub == "14:06 删的 · 14:13 撤了 · 小票回来了")
        #expect(KeeperStubUndone.face(deleted, context: w.context, lang: "en").sub == "deleted 14:06 · undone 14:13 · receipt is back")

        let logged = try w.freshReceipt(merchant: "N4 Deli", amount: 3)
        let pay = try payRecord(logged.id, w.context)
        try HistoryEngine.undo(pay, context: w.context)
        try pin(pay, 9, 41, undone: 9, 50, w.context)
        let card = KeeperStubCopy.logged(merchant: "N4 Deli", amount: "£3.00", shopLabel: "咖啡铺", receiptNo: nil, at: at(9, 41),
                                         monthTotal: nil, stamps: 1, recordID: pay.id, link: nil, lang: zh)
        let face = KeeperStubUndone.face(card, context: w.context, lang: zh)
        #expect(face.look == .undone)
        #expect(face.sub == "09:41 记的 · 09:50 撤了")
        #expect(face.gain == nil)                                                // 「+1 章」也没了
        #expect(KeeperStubUndone.face(card, context: w.context, lang: "en").sub == "logged 09:41 · undone 09:50")

        // 认不出的章（没补 `KeeperStubAct` 的）：第一段只印时间，不编动词。N5 补上了「已 还」（`.repaid`，见 AIN5DraftCardTests），
        // 这里换一颗认不出的章。
        #expect(KeeperStubAct.of(stamp: "已 还") == .repaid)
        #expect(KeeperStubAct.of(stamp: "没 办") == nil)
        #expect(KeeperStubUndone.undoneSub(act: nil, at: at(9, 41), undoneAt: at(9, 50), result: nil, lang: zh) == "09:41 · 09:50 撤了")
    }

    /// 没办 / 没办成 / 不带回执的一行不受影响（撤销之后的灰纸只给「办成、带回执、那条撤过了」的）。
    @Test func rowsWithoutAnUndoneRecordStayAsTheyWere() throws {
        let w = try AIR1World()
        let off = KeeperStubCopy.declined(title: "删掉 Tesco £38.20", lang: zh)
        let fail = KeeperStubCopy.failed(title: "撤销 · 删了 星巴克 £4.60", reason: nil, lang: zh)
        #expect(KeeperStubUndone.face(off, context: w.context, lang: zh).look == .off)
        #expect(KeeperStubUndone.face(fail, context: w.context, lang: zh).look == .fail)
        #expect(KeeperStubUndone.face(off, context: w.context, lang: zh).sub == KeeperChatCopy.youTappedCancel(zh))
    }

    // MARK: - ② 「已撤」那一条的字

    @Test func theUndidStubWordsBothWays() throws {
        let w = try AIR1World()
        let tx = try w.freshReceipt(merchant: "N4 Cafe", amount: 6.5)
        let edit = try #require(try ReceiptWriter.editAmount(tx, to: 9, context: w.context))
        try HistoryEngine.undo(edit, context: w.context)
        try pin(edit, 14, 5, undone: 14, 12, w.context)

        let said = KeeperStubUndone.undidStub(edit, via: .said, lang: zh)
        #expect(said.stamp == "已 撤")
        #expect(said.title == "撤回去了 · N4 Cafe回到 £6.50")
        #expect(said.sub == "撤的是 14:05「改金额」· 这条自己不能再撤")
        #expect(said.recordID == nil)                                            // 自己不能再撤：没有撤销钮
        #expect(said.gain == nil)
        #expect(said.style == .done)
        #expect(said.undid == edit.id)
        #expect(KeeperStubUndone.link(undid: edit.id, context: w.context) == .route(.receipt(tx.id), channel: nil))
        let saidEn = KeeperStubUndone.undidStub(edit, via: .said, lang: "en")
        #expect(saidEn.stamp == "UNDO")
        #expect(saidEn.title == "Undone · N4 Cafe back to £6.50")
        #expect(saidEn.sub == "undid the 14:05 \"edit amount\" · can't be undone itself")
        #expect(KeeperStubUndone.say(edit, lang: zh) == "撤回去了，N4 Cafe那张回到 £6.50。")
        #expect(KeeperStubUndone.say(edit, lang: "en") == "Undone. The N4 Cafe one is back to £6.50.")

        let gone = try w.freshReceipt(merchant: "N4 Bakery", amount: 4.6)
        let delete = try ReceiptWriter.delete(gone, context: w.context)
        try HistoryEngine.undo(delete, context: w.context)
        let tapped = KeeperStubUndone.undidStub(delete, via: .tapped(at: at(14, 13), stampsBack: 2), lang: zh)
        #expect(tapped.title == "撤回去了 · N4 Bakery £4.60 的小票回来了")
        #expect(tapped.sub == "14:13 你在回执卡上按的「撤销」· 章还回 2 个")
        #expect(KeeperStubUndone.undidSub(delete, via: .tapped(at: at(14, 13), stampsBack: 0), lang: zh) == "14:13 你在回执卡上按的「撤销」")
        #expect(KeeperStubUndone.undidSub(delete, via: .tapped(at: at(14, 13), stampsBack: 1), lang: "en")
                == "14:13 you tapped Undo on the card · 1 stamp returned")
        #expect(KeeperStubUndone.undidTitle(delete, lang: "en") == "Undone · the N4 Bakery £4.60 receipt is back")

        // 认不出回到了什么（记一张）：标题用那条回执自己的标题；小字不再重复一遍标题（RULINGS F6-22）。
        let logged = try w.freshReceipt(merchant: "N4 Deli", amount: 3)
        let pay = try payRecord(logged.id, w.context)
        try HistoryEngine.undo(pay, context: w.context)
        #expect(KeeperStubUndone.undidTitle(pay, lang: zh) == "撤回去了 · \(pay.titleZh)")
        #expect(KeeperStubUndone.undidSub(pay, via: .said, lang: zh) == "撤的是 \(STDates.hm(pay.at)) 那一条 · 这条自己不能再撤")
        // 英文照新稿 136 的 i18n-en-7（第三轮 S5 改；原来 "undid the HH:MM one · can't be undone itself"）。
        #expect(KeeperStubUndone.undidSub(pay, via: .said, lang: "en") == "Undid the \(STDates.hm(pay.at)) entry · this one can't be undone")
        #expect(KeeperStubUndone.say(pay, lang: zh) == "撤回去了。")
        #expect(KeeperStubUndone.link(undid: pay.id, context: w.context) == nil)       // 小票撤没了：点了哪都不去
    }

    // MARK: - ③ 三条路

    /// 回执卡上按「撤销」：撤成 → 会话流底下另起一轮，只有一条「已撤」（前面没有你的话、也没有掌柜的话），章还回几个照实数；
    /// 原卡变灰纸；再按（撤过的）什么都不做、不再添。
    @Test func tappingUndoOnACardAddsAnUndidRowWithNoWords() throws {
        let w = try AIR1World()
        // 夹具里早上那杯星巴克（写了一句，2 个章；测试里新记的小票日子不是夹具的「今天」，不发章）。
        let tx = try #require(w.transaction(MockupFixture.IDs.todayStarbucks))
        let money = STMoney.exact(tx.amount, tx.currencyCode)
        let merchant = tx.merchant
        let stamps = StampEngine.activeAwardIDs(sourceID: tx.id, context: w.context).count
        try #require(stamps > 0, "前提：这张小票发过章")
        let txID = tx.id
        let delete = try ReceiptWriter.delete(tx, context: w.context)
        // 收章是 StampEngine 的事件处理器做的（App 启动时 `EngineRegistry.installAll` 装上；单测世界没装）：照它做一遍，不碰全局处理器表。
        StampEngine.handle(.receiptDeleted(id: txID), context: w.context)
        try #require(KeeperStubUndone.revokedStamps(context: w.context).count >= stamps, "前提：删了之后这张的章收着")
        let turn = w.chat.begin(said: "把它删了", at: w.clock.now, scrollsIntoView: false)
        let card = KeeperStubCopy.done(stamp: KeeperChatCopy.stampDeleted(zh), title: delete.titleZh, sub: nil, recordID: delete.id)
        turn.add(.stub(card))
        let turns = w.chat.turns.count

        let result = try #require(w.previews.undoStub(delete.id, context: w.context, chat: w.chat))
        #expect(result.undone == [delete.id])
        #expect(result.reason == nil)
        #expect(w.chat.turns.count == turns + 1)
        let last = try #require(w.chat.turns.last)
        #expect(last.said.isEmpty)
        #expect(last.say == nil)
        #expect(last.blocks.count == 1)
        let undid = try #require(AIR1World.stubs(last).first)
        // 没有组的回执卡，话用 App 当前的语言（`undoStub` 的口径；测试机是英文）：字照同一个拼法比，中文那一版另比一遍。
        let lang = AppLanguage.current
        #expect(undid.stamp == KeeperStubUndone.stampUndid(lang))
        #expect(undid.title == KeeperStubUndone.undidTitle(delete, lang: lang))
        #expect(undid.sub == KeeperStubUndone.undidSub(delete, via: .tapped(at: w.clock.now, stampsBack: stamps), lang: lang))
        #expect(KeeperStubUndone.undidTitle(delete, lang: zh) == "撤回去了 · \(merchant) \(money) 的小票回来了")
        #expect(KeeperStubUndone.undidSub(delete, via: .tapped(at: w.clock.now, stampsBack: stamps), lang: zh)
                == "\(STDates.hm(w.clock.now)) 你在回执卡上按的「撤销」· 章还回 \(stamps) 个")
        #expect(undid.recordID == nil)
        #expect(undid.undid == delete.id)
        #expect(AIR1World.stubs(turn).count == 1)                               // 原来那一轮不多一行
        #expect(KeeperStubUndone.face(card, context: w.context, previews: w.previews, lang: zh).look == .undone)

        // 撤过的不能再撤：nil，会话流一块不多。
        #expect(w.previews.undoStub(delete.id, context: w.context, chat: w.chat) == nil)
        #expect(w.chat.turns.count == turns + 1)
    }

    /// 回执页（52）上撤的：聊天里原卡同样变灰纸，但不添「已撤」（F3-14）；换一个 context（重开那一页 / 会话流重画）照样是灰纸。
    @Test func undoingOnTheHistoryPageGreysTheCardButAddsNothing() throws {
        let w = try AIR1World()
        let tx = try w.freshReceipt(merchant: "N4 Page", amount: 6.5)
        let edit = try #require(try ReceiptWriter.editAmount(tx, to: 9, context: w.context))
        let turn = w.chat.begin(said: "改成 9", at: w.clock.now, scrollsIntoView: false)
        let card = KeeperStubCopy.done(stamp: KeeperChatCopy.stampEdited(zh), title: edit.titleZh, sub: nil, recordID: edit.id)
        turn.add(.stub(card))
        let blocks = w.chat.turns.flatMap(\.blocks).count

        try HistoryEngine.undo(edit, context: w.context)                       // 52 屏那一行的「撤销」（HistoryPage.undo）
        #expect(w.chat.turns.flatMap(\.blocks).count == blocks)
        #expect(KeeperStubUndone.face(card, context: w.context, previews: w.previews, lang: zh).look == .undone)
        let fresh = ModelContext(w.container)
        let again = KeeperStubUndone.face(card, context: fresh, previews: w.previews, lang: zh)
        #expect(again.look == .undone)
        #expect(again.sub?.hasSuffix(" · 回到 £6.50") == true)
    }

    /// 联网那条路（`propose_undo`）：确认小票按「好」收成「已撤」那一行（说的那种小字），不另起一轮；原来那张回执卡变灰纸。
    @Test func proposeUndoCollapsesIntoTheUndidRow() async throws {
        let w = try AIR1World()
        let tx = try w.freshReceipt(merchant: "N4 Cloud", amount: 6.5)
        let (_, editTurn, edited) = await w.callAndApprove(ProposeReceiptEditTool(), ["id": .string(tx.id.uuidString), "set": ["amount": .number(9)]])
        let editID = try #require(edited?.recordID)
        let editCard = try #require(AIR1World.confirmCard(editTurn))
        let original = try #require(editCard.outcome)

        let (_, undoTurn, undone) = await w.callAndApprove(ProposeUndoTool(), [:], said: "撤销")
        #expect(undone?.status == .applied)
        #expect(w.chat.turns.count == 2)                                        // 说的那条路不另起一轮
        let row = try #require(AIR1World.confirmCard(undoTurn)?.outcome)
        let record = try #require(HistoryEngine.record(id: editID, context: w.context))
        #expect(row.stamp == "已 撤")
        #expect(row.title == "撤回去了 · N4 Cloud回到 £6.50")
        #expect(row.sub == "撤的是 \(STDates.hm(record.at))「改金额」· 这条自己不能再撤")
        #expect(row.recordID == nil)
        #expect(row.undid == editID)
        #expect(row.link == nil)                                                // 点的时候现查（`undid`）
        #expect(KeeperStubUndone.face(original, context: w.context, previews: w.previews, lang: zh).look == .undone)
    }

    /// 规则 / 端侧那条路（掌柜引擎的「撤销」提议）：同一个「已撤」，掌柜那句照实说回到了什么。
    @Test func theRulesBrainLooksTheSame() async throws {
        let w = try F5World(consent: .declined, deviceReady: true, steps: [])
        let shop = try #require(ShopNaming.resolve("Coffee", context: w.context))
        let payment = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: "N4 Rule", amount: 6.5, currencyCode: "GBP",
                                                         date: MockupFixture.now, source: ReceiptSource.manual),
                                            shop: shop, learn: false, context: w.context, now: MockupFixture.now)
        let tx = try #require(w.transaction(payment.receiptID))
        let edit = try #require(try ReceiptWriter.editAmount(tx, to: 9, context: w.context))
        edit.at = MockupFixture.now.addingTimeInterval(30 * 86_400)            // 比夹具里任何一条都新（同 AIF5ProposalTests）
        try w.context.save()

        let turn = await w.say("撤销")
        let card = try #require(turn.confirmCard)
        w.actions.approve(card.previewID)
        #expect(card.state == .applied)
        let row = try #require(card.outcome)
        #expect(edit.undoneAt != nil)
        #expect(row.stamp == "已 撤")
        #expect(row.title == "撤回去了 · N4 Rule回到 £6.50")
        #expect(row.sub == "撤的是 \(STDates.hm(edit.at))「改金额」· 这条自己不能再撤")
        #expect(row.recordID == nil)
        #expect(row.undid == edit.id)
        #expect(turn.say?.text == "撤回去了，N4 Rule那张回到 £6.50。")
    }

    // MARK: - ④ 52 黑块

    @Test func theHistoryHeaderKeepsOnlyTheLeftHalf() throws {
        let w = try AIR1World()
        let s = HistoryEngine.summary(limit: HistoryModel.limit, context: w.context)
        let h = HistoryModel.header(s, lang: zh)
        #expect(h.capL == "掌柜做的 \(s.keeper) · 我做的 \(s.me) · 自动 \(s.auto)")
        #expect([h.k, h.tag, h.big, h.side, h.capL].allSatisfy { !$0.contains("撤销 = ") && !$0.contains("章跟着退") })
        let en = HistoryModel.header(s, lang: "en")
        #expect(en.capL == "Keeper \(s.keeper) · me \(s.me) · auto \(s.auto)")
        #expect([en.k, en.tag, en.big, en.side, en.capL].allSatisfy { !$0.contains("undo = ") && !$0.contains("stamps go too") })
    }
}
