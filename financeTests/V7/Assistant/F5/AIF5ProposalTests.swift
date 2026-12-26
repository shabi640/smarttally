//
//  AIF5ProposalTests.swift
//  financeTests · v7 AI 接口批 · F5 掌柜补的提案（规格 §9 第 5 步）与「摆卡」回法（第 6 步）、引擎的新出口
//
//  撤销 / 收摊 / 改日子 / 改备注 / 换店：都是规则认、走到会话流里的确认小票，⛔ 按钮之前库一个字节不变；按「好」才写，
//  写入走带校验的那几个函数（`HistoryEngine.undo` / `DayCloseEngine.close` / `ReceiptWriter.editTime · editNote · editShop`）。
//  端侧（不同意 + 规则模型替身）跑，证明这几档两边都有、不要模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct AIF5ProposalTests {

    private var starbucks: UUID { MockupFixture.IDs.todayStarbucks }     // 11.24 08:12 星巴克 £4.60 · 咖啡 ·「早上的拿铁」

    private func deviceWorld() throws -> F5World { try F5World(consent: .declined, deviceReady: true, steps: []) }

    /// 这一步新记的回执（回执的 `at` 走真时间、夹具回执是稿图时间，按时间排找不到「最新」那条 ⇒ 按 id 比）。
    private func recordIDs(_ context: ModelContext) -> Set<UUID> {
        Set(((try? context.fetch(FetchDescriptor<ChangeRecord>())) ?? []).map(\.id))
    }
    private func newRecords(_ context: ModelContext, since before: Set<UUID>) -> [ChangeRecord] {
        ((try? context.fetch(FetchDescriptor<ChangeRecord>())) ?? []).filter { !before.contains($0.id) }
    }

    /// 说一句 → 确认小票（断言按之前库没变），按「好」→ 卡收成回执行。
    private func proposeAndApprove(_ w: F5World, _ sentence: String) async throws -> (KeeperChatTurn, KeeperConfirmCardModel) {
        let before = w.digest
        let turn = await w.say(sentence)
        guard let card = turn.confirmCard else {
            Issue.record("「\(sentence)」没摆确认小票：\(turn.say?.text ?? "-") \(turn.blockNames)")
            throw F5Missing()
        }
        #expect(card.state == .pending)
        #expect(w.digest == before)                                       // 按钮之前库没变
        #expect(w.transport.requests.isEmpty)
        w.actions.approve(card.previewID)
        #expect(card.state == .applied)
        #expect(card.outcome?.style == .done)
        return (turn, card)
    }

    // MARK: - 撤销

    @Test func undoProposesThenUndoesTheLatestRecordOnTap() async throws {
        let w = try deviceWorld()
        // 新记一张，再把它的回执挪到最新（回执的 `at` 走真时间，夹具回执是稿图时间，见 C1-NOTES ⑤-8）。
        let shop = try #require(ShopNaming.resolve("Coffee", context: w.context))
        let payment = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: "F5 Cafe", amount: 6.5, currencyCode: "GBP",
                                                         date: MockupFixture.now, source: ReceiptSource.manual),
                                            shop: shop, learn: false, context: w.context, now: MockupFixture.now)
        let record = try #require(payment.recordIDs.first.flatMap { HistoryEngine.record(id: $0, context: w.context) })
        record.at = MockupFixture.now.addingTimeInterval(30 * 86_400)   // 比夹具里任何一条都新
        try w.context.save()
        let ids = recordIDs(w.context)
        let (turn, card) = try await proposeAndApprove(w, "撤销")
        #expect(card.title.hasPrefix("撤销 · "))
        #expect(card.okTitle == KeeperChatCopy.okUndo("zh-Hans"))
        #expect(card.okIcon == "undo")
        #expect(record.undoneAt != nil)                                   // 撤的就是最新那条
        #expect(w.transaction(payment.receiptID) == nil)                  // 记的那张退回去了
        #expect(card.outcome?.recordID == nil)                            // 「撤销了 …」自己撤不了：回执行不画「撤销」
        #expect(turn.say?.text == KeeperConversationCopy.proposalDone(.undo(recordID: record.id), "zh-Hans"))
        let added = newRecords(w.context, since: ids)
        #expect(added.count == 1)
        #expect(added.first?.changeKind == .undo)
        #expect(added.first?.actor == ChangeActor.keeper.rawValue)
    }

    // MARK: - 收摊 / 补收

    /// N1（RULINGS F1-3）改写：09:41 说「帮我收摊」、昨天（11.23）还没收 ⇒ 先摆「补收摊 · 11.23」（原来断言直接收今天 11.24）；
    /// 昨天收过了再说一遍才收今天。
    @Test func closeUpProposesThenClosesTodayAndShowsTheSlip() async throws {
        let w = try deviceWorld()
        let savedFirstOpen = StreetSettings.firstOpenAt
        StreetSettings.firstOpenAt = MockupFixture.firstOpenAt
        defer { StreetSettings.firstOpenAt = savedFirstOpen }
        #expect(DayCloseEngine.dayClose(dayKey: "2026-11-24", context: w.context) == nil)
        let (_, late) = try await proposeAndApprove(w, "帮我收摊")
        #expect(late.title == "补收摊 · 11.23")
        #expect(DayCloseEngine.dayClose(dayKey: "2026-11-23", context: w.context)?.isLate == true)
        #expect(DayCloseEngine.dayClose(dayKey: "2026-11-24", context: w.context) == nil)
        let ids = recordIDs(w.context)
        let (_, card) = try await proposeAndApprove(w, "帮我收摊")
        #expect(card.title == "收摊 · 11.24")
        #expect(card.okTitle == KeeperChatCopy.okClose("zh-Hans"))
        #expect(card.okIcon == "moon")
        #expect(DayCloseEngine.dayClose(dayKey: "2026-11-24", context: w.context) != nil)
        #expect(w.router.overlay == .dayClosed(dayKey: "2026-11-24"))     // 按「好」之后出日结单（04）
        let added = newRecords(w.context, since: ids)
        #expect(added.map(\.changeKind) == [.closeDay])
        #expect(added.first?.actor == ChangeActor.keeper.rawValue)
        #expect(added.first?.detailZh == "掌柜 ·「帮我收摊」")
    }

    @Test func lateCloseForYesterday() async throws {
        let w = try deviceWorld()
        let (_, card) = try await proposeAndApprove(w, "把昨天的补收了")
        #expect(card.title == "补收摊 · 11.23")                           // 夹具里 23 号忘了收
        #expect(DayCloseEngine.dayClose(dayKey: "2026-11-23", context: w.context)?.isLate == true)
    }

    @Test func closingADayThatIsClosedAlreadyJustSaysSo() async throws {
        let w = try deviceWorld()
        let before = w.digest
        let turn = await w.say("把前天的补收了")                           // 11.22 早收了
        #expect(turn.confirmCard == nil)
        #expect(turn.say?.text == KeeperCopy.alreadyClosed(try #require(StreetClock.date(fromDayKey: "2026-11-22")), "zh-Hans"))
        #expect(w.digest == before)
    }

    // MARK: - 改日子 / 改备注 / 换店（写入走 ReceiptWriter，⛔ 不走 keeperApply）

    @Test func movingTheLastReceiptToYesterday() async throws {
        let w = try deviceWorld()
        w.pointAt(starbucks)
        let ids = recordIDs(w.context)
        let (_, card) = try await proposeAndApprove(w, "刚才那笔是昨天的")
        #expect(card.title.hasPrefix("改日子："))
        let tx = try #require(w.transaction(starbucks))
        #expect(StreetClock.dayKey(tx.date) == "2026-11-23")
        let hm = StreetClock.calendar.dateComponents([.hour, .minute], from: tx.date)
        #expect(hm.hour == 8 && hm.minute == 12)                          // 时分照旧
        let added = newRecords(w.context, since: ids)
        #expect(added.map(\.changeKind) == [.editTime])               // 走的是 ReceiptWriter.editTime
        #expect(added.first?.actor == ChangeActor.keeper.rawValue)      // 记成掌柜做的
    }

    @Test func writingANoteOnTheLastReceipt() async throws {
        let w = try deviceWorld()
        w.pointAt(starbucks)
        let ids = recordIDs(w.context)
        let (_, card) = try await proposeAndApprove(w, "刚才那笔备注写上 给妈妈带的")
        #expect(card.lines.first?.value == "「早上的拿铁」 → 「给妈妈带的」")
        #expect(w.transaction(starbucks)?.note == "给妈妈带的")
        let added = newRecords(w.context, since: ids)
        #expect(added.map(\.changeKind) == [.editNote])
        #expect(added.first?.actor == ChangeActor.keeper.rawValue)
    }

    @Test func movingTheLastReceiptToAnotherShop() async throws {
        let w = try deviceWorld()
        w.pointAt(starbucks)
        let ids = recordIDs(w.context)
        let (_, card) = try await proposeAndApprove(w, "刚才那笔换到吃饭")
        #expect(card.title.hasPrefix("换店："))
        #expect(w.transaction(starbucks)?.category == "Food")
        let added = newRecords(w.context, since: ids)
        #expect(added.map(\.changeKind) == [.editShop])
        #expect(added.first?.actor == ChangeActor.keeper.rawValue)
    }

    @Test func cancelWritesNothing() async throws {
        let w = try deviceWorld()
        w.pointAt(starbucks)
        let before = w.digest
        let turn = await w.say("刚才那笔备注写上 给妈妈带的")
        let card = try #require(turn.confirmCard)
        w.actions.decline(card.previewID)
        #expect(card.state == .declined)
        #expect(turn.say?.text == KeeperChatCopy.declined("zh-Hans"))
        #expect(w.digest == before)
    }

    @Test func aReceiptChangedAfterThePreviewIsNotWritten() async throws {
        let w = try deviceWorld()
        w.pointAt(starbucks)
        let turn = await w.say("刚才那笔换到吃饭")
        let card = try #require(turn.confirmCard)
        let tx = try #require(w.transaction(starbucks))
        tx.amount = 5.2                                                   // 卡摆着的时候别处改了金额
        try w.context.save()
        let before = w.digest
        w.actions.approve(card.previewID)
        #expect(card.state == .failed)
        #expect(w.transaction(starbucks)?.category == "Coffee")           // ⛔ 没有硬写
        #expect(w.digest == before)
    }

    @Test func refusalsAreOneLineAndNoCard() async throws {
        let w = try deviceWorld()
        w.pointAt(starbucks)
        let before = w.digest
        let sameShop = await w.say("刚才那笔换到咖啡")
        #expect(sameShop.confirmCard == nil)
        #expect(sameShop.say?.text == KeeperCopy.sameShop("Coffee", "zh-Hans"))
        let sameDay = await w.say("刚才那笔是今天的")
        #expect(sameDay.confirmCard == nil)
        #expect(sameDay.say?.text == KeeperCopy.sameDay("zh-Hans"))
        #expect(w.digest == before)
    }

    // MARK: - 「摆卡」回法（只有新路）

    @Test func statementAndDaySentencesPresentCardsWithoutWriting() async throws {
        let w = try deviceWorld()
        let before = w.digest
        let statement = await w.say("看上个月的月结单")
        #expect(statement.blockNames.contains("statement"))
        let day = await w.say("8 号那天买了什么")
        #expect(day.blockNames.contains("day"))
        let presented = w.services.eval.snapshot()["assistant"]?["presented"]?.arrayValue ?? []
        #expect(presented.compactMap { $0["tool"]?.stringValue } == ["show_statement", "show_day"])
        #expect(w.device.calls.isEmpty)                                   // 规则认的，不问模型
        #expect(w.digest == before)
    }

    // MARK: - 引擎：新出口与老入口

    @Test func handleNeverPresentsAndReplyCarriesTheReason() async throws {
        let k = try KeeperWorld()
        let old = await k.say("看上个月的月结单")
        if case .present = old { Issue.record("老路的 handle 不该给「摆卡」") }
        let fresh = try KeeperWorld()
        let reply = await fresh.engine.reply("看上个月的月结单", context: fresh.context)
        guard case .present(.statement(let period, _)) = reply.outcome else {
            Issue.record("reply 没给月结单：\(reply.outcome.shape)")
            return
        }
        #expect(period == "last_period")
        let teach = await fresh.engine.reply("今天天气怎么样", context: fresh.context)
        #expect(teach.escalation == .outOfScope)
        #expect(teach.outcome.sayText == KeeperCopy.outOfScope("zh-Hans"))   // 回法照旧是今天那句
        let cut = await fresh.engine.reply("开 App 锁", context: fresh.context)
        #expect(cut.escalation == .cutFeature)
        let fine = await fresh.engine.reply("电力还剩多少", context: fresh.context)
        #expect(fine.escalation == nil)
    }

    @Test func discardLastReplyForgetsTheHangingQuestion() async throws {
        // 不丢：「星巴克」→「记还是问」挂起，「记一笔」接上它、「32」记成星巴克 £32（KeeperEngineTests.unclearAsksThenLogs 同一串）。
        let kept = try KeeperWorld()
        _ = await kept.engine.reply("星巴克", context: kept.context)
        _ = await kept.engine.reply("记一笔", context: kept.context)
        #expect((await kept.engine.reply("32", context: kept.context)).outcome.draft?.merchant == "星巴克")
        // 丢：同一串，第一句之后 `discardLastReply` ⇒ 挂起没了、说过的话也退回去，「记一笔」「32」与「星巴克」无关。
        let k = try KeeperWorld()
        let turns = k.engine.turns.count
        let first = await k.engine.reply("星巴克", context: k.context)
        #expect(first.escalation == .unclear)
        k.engine.discardLastReply()
        #expect(k.engine.turns.count == turns)
        _ = await k.engine.reply("记一笔", context: k.context)
        let third = await k.engine.reply("32", context: k.context)
        #expect(third.outcome.draft?.merchant != "星巴克")
    }

    // MARK: - X1 补漏：掌柜老路的批量删用 deleteCascade 的判据

    @Test func bulkDeleteKeepsPartlyRepaidIOUsAndNamesThem() async throws {
        let k = try KeeperWorld()
        try IOUEngine.settle(MockupFixture.IDs.iouZhou, amount: 10, context: k.context, now: MockupFixture.now)
        // 第一跳钉成「改」（规则层把这句读成了问账）；改的那一跳照规则模型读。
        let engine = KeeperEngine(model: F5SpyModel(route: .verb(.edit)), actions: SpyKeeperActions(), readiness: { true },
                                  clock: { MockupFixture.now }, lang: { "zh-Hans" })
        let out = await engine.handle("把这个月所有 Nando's 都删了", context: k.context)
        guard let p = out.proposal, case .batch = p.kind else {
            Issue.record("不是批量确认小票：\(out.shape)")
            return
        }
        #expect(p.consequences.contains("欠条 · 一起删 1 张 · 阿明 £24.00"))
        #expect(p.consequences.contains("还过的 · 小周、Sam 已经还过，留着"))
        #expect(p.consequences.last == "后悔了 · 回执里能撤销 · 原样回来")
        _ = try engine.apply(p, context: k.context)
        #expect(k.transaction(MockupFixture.IDs.aaMine) == nil)
        #expect(k.transaction(MockupFixture.IDs.iouMing) == nil)          // 没还过的跟着删
        #expect(k.transaction(MockupFixture.IDs.iouZhou) != nil)          // 收了一部分的留着（1.0 名单会删它）
    }
}

private struct F5Missing: Error {}
