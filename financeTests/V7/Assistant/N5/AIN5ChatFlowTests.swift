//
//  AIN5ChatFlowTests.swift
//  financeTests · v7 AI 接口批 · 第二轮 N5：别人付的 AA 在聊天里办（propose_receipt 三种入参 → 草稿卡 → 记上 → 写了什么 → 撤销全退）、
//  页上改了付钱的人照实报、「我还欠谁钱」（get_bank dir: i_owe 的答案卡）、还钱两种（一部分 / 一次还清：接口 → 弹层 → 「已还」回执）。
//  依据 RULINGS F3-11 / F3-12 / F3-13；稿图 93 / 94 / 95；N3 的数据通路（`AASplitDraft.payer`、`ReceiptWriter.pay`）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIN5ChatFlowTests {

    typealias IDs = MockupFixture.IDs

    /// 只看小票与欠条（撤销之后回执会多一条「撤销」、原回执标上撤过 —— 不算进「账回到原样」）。
    static func ledgerRows(_ context: ModelContext) -> [String] {
        ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).map { String(describing: TransactionSnapshot($0)) }.sorted()
    }

    // MARK: - propose_receipt 三种说法

    @Test func totalAndPeopleWithSomeoneElsePaying() async throws {
        let w = try AIC1World()
        let before = Self.ledgerRows(w.context)
        let (task, turn) = await w.start(ProposeReceiptTool(), ["amount": 96, "merchant": "Nando's", "shop": "Food",
                                                                "aa": ["people": 4, "paid_by": "小李"]],
                                         said: "Nando's 96 四个人 AA，小李付的")
        let card = try #require(AIC1World.draftCard(turn))
        let aa = try #require(card.draft.aa)
        #expect(aa.payerName == "小李")
        #expect(aa.total == 96)
        #expect(aa.people == 4)
        #expect(aa.mine == 24)
        #expect(card.draft.amount == 96)
        #expect(Self.ledgerRows(w.context) == before)                       // 按「记上」之前一行没写

        #expect(w.previews.approve(card.previewID).status == .applied)
        let json = try #require(await task.value.value)
        #expect(json["status"]?.stringValue == "applied")
        #expect(json["debts"]?.intValue == 1)
        #expect(json["paid_by"]?.stringValue == "小李")
        #expect(json["receipt"]?["amount"]?.doubleValue == 24)
        // 店里一张我的那份 + 钱庄一张我欠小李的
        let owe = IOUEngine.iOwe(context: w.context).filter { $0.who == "小李" }
        #expect(owe.count == 1)
        #expect(owe.first?.kind == .split)
        #expect(owe.first?.amount == 24)
        // 回执卡：标题夹「我欠」、小字说谁付的、怎么还
        let stub = try #require(card.outcome)
        #expect(stub.stamp == "已 记")
        #expect(stub.titleTag == KeeperStubTitleTag(dir: .iOwe, before: "Nando's £24 → 吃饭铺", after: "小李 £24"))
        #expect(stub.title == "Nando's £24 → 吃饭铺 我欠 小李 £24")
        #expect(stub.sub == "AA 4 人 · 小李付的 · 还了说「还小李 24」")
        // 撤销：两张一起退
        let recordID = try #require(stub.recordID)
        let record = try #require(HistoryEngine.record(id: recordID, context: w.context))
        _ = try HistoryEngine.undo(record, context: w.context)
        #expect(Self.ledgerRows(w.context) == before)
        #expect(IOUEngine.iOwe(context: w.context).contains { $0.who == "小李" } == false)
    }

    @Test func peopleAndMyShareWithoutTotalIsEvenSplit() async throws {
        let w = try AIC1World()
        let (task, turn) = await w.start(ProposeReceiptTool(), ["amount": 24, "merchant": "Nando's", "shop": "Food",
                                                                "aa": ["people": 4, "paid_by": "小李", "amount_is": "mine"]],
                                         said: "Nando's 四个人 AA，小李付的，我欠他 24")
        let card = try #require(AIC1World.draftCard(turn))
        let aa = try #require(card.draft.aa)
        #expect(aa.total == 96)                                             // 稿图 93：按平分算出一共 £96
        #expect(aa.mine == 24)
        #expect(aa.people == 4)
        #expect(card.draft.amount == 96)
        #expect(aa.isShareOnly == false)
        w.previews.decline(card.previewID)
        _ = await task.value

        // 宽容一处：mine 等于 amount、又是别人付的 ⇒ 同上
        let w2 = try AIC1World()
        let (task2, turn2) = await w2.start(ProposeReceiptTool(), ["amount": 24, "merchant": "Nando's", "shop": "Food",
                                                                   "aa": ["people": 4, "paid_by": "小李", "mine": 24]])
        let same = try #require(AIC1World.draftCard(turn2)?.draft.aa)
        #expect(same.total == 96)
        #expect(same.mine == 24)
        w2.previews.decline(try #require(AIC1World.draftCard(turn2)).previewID)
        _ = await task2.value
    }

    @Test func onlyMyShareWritesMyShareAndOneIOU() async throws {
        let w = try AIC1World()
        let before = Self.ledgerRows(w.context)
        let (task, turn) = await w.start(ProposeReceiptTool(), ["amount": 24, "merchant": "Nando's", "shop": "Food",
                                                                "aa": ["paid_by": "小李", "amount_is": "mine"]],
                                         said: "小李付的，我欠他 24")
        let card = try #require(AIC1World.draftCard(turn))
        let aa = try #require(card.draft.aa)
        #expect(aa.isShareOnly)
        #expect(card.draft.amount == 24)
        #expect(w.previews.approve(card.previewID).status == .applied)           // 原来 check 写死我付的会拒（N3 交接）
        let json = try #require(await task.value.value)
        #expect(json["paid_by"]?.stringValue == "小李")
        let share = try #require(IOUEngine.iOwe(context: w.context).first { $0.who == "小李" })
        #expect(share.amount == 24)
        let stub = try #require(card.outcome)
        #expect(stub.sub == "AA · 小李付的 · 还了说「还小李 24」")              // 不印一共和人数
        let recordID = try #require(stub.recordID)
        let record = try #require(HistoryEngine.record(id: recordID, context: w.context))
        _ = try HistoryEngine.undo(record, context: w.context)
        #expect(Self.ledgerRows(w.context) == before)
    }

    @Test(arguments: [
        #"{"amount": 24, "aa": {"amount_is": "mine"}}"#,                          // 我付的又没说人数：分不出
        #"{"amount": 96, "aa": {"paid_by": "小李"}}"#,                            // 说的是一共却没人数
        #"{"amount": 96, "aa": {"people": 4, "amount_is": "half"}}"#,
        #"{"amount": 96, "aa": {"people": 4, "paid_by": "小李", "mine": 200}}"#,
        #"{"amount": 96, "aa": {"people": 4, "paid_by": "01234567890123456789012345678901234567890"}}"#,
    ])
    func refusals(_ raw: String) async throws {
        let w = try AIC1World()
        let before = w.ledgerDigest()
        let input = try AssistantJSON.parse(raw)
        let turn = w.chat.begin(said: "", at: w.clock.now, scrollsIntoView: false)
        let result = await ProposeReceiptTool().call(input, w.ctx("", turn: turn))
        #expect(result.error?.code == .invalid)
        #expect(turn.blocks.isEmpty)
        #expect(w.ledgerDigest() == before)
    }

    @Test func dryRunSaysWhoIOwe() async throws {
        let w = try AIC1World()
        let result = await ProposeReceiptTool().call(["amount": 24, "merchant": "Nando's", "shop": "Food", "dry_run": true,
                                                      "aa": ["people": 4, "paid_by": "小李", "amount_is": "mine"]], w.ctx())
        let effects = (result.value?["effects"]?.arrayValue ?? []).compactMap(\.stringValue)
        #expect(effects.contains("我的那份 £24.00 进店 · 欠小李 £24.00，1 张欠条挂在钱庄「我欠别人」"))
    }

    // MARK: - 进店页上改了付钱的人（N3 交接）

    @Test func pagePaidReportsThePayerActuallyWritten() async throws {
        let w = try AIC1World()
        let (task, turn) = await w.start(ProposeReceiptTool(), ["amount": 96, "merchant": "Nando's", "shop": "Food",
                                                                "aa": ["people": 4, "paid_by": "小李"]])
        let card = try #require(AIC1World.draftCard(turn))
        guard case .shopPay(_, let opened?) = try #require(w.previews.editRoute(card.previewID)) else {
            Issue.record("改一下应该去进店页"); return
        }
        // 页上改成「我付的」再付
        var edited = opened
        edited.aa?.payer = nil
        let food = try #require(ShopNaming.resolve("Food", context: w.context))
        let payment = try ReceiptWriter.pay(edited, shop: food, learn: false, context: w.context, now: w.clock.now)
        #expect(w.previews.pagePaid(openedWith: opened, payment: payment, now: w.clock.now)?.status == .editedApplied)
        let json = try #require(await task.value.value)
        #expect(json["paid_by"]?.stringValue == "me")
        #expect(card.outcome?.titleTag == nil)

        // 反过来：打开时是我付的，页上改成阿明付的 —— 回执卡夹「我欠」；人数照库里记下的印
        // （S3：别人付的 AA 现在把一共 / 几个人记在我那份上；原来库里不记，付钱的人一改就不印人数）
        let w2 = try AIC1World()
        let (task2, turn2) = await w2.start(ProposeReceiptTool(), ["amount": 96, "merchant": "Nando's", "shop": "Food",
                                                                   "aa": ["people": 4]])
        let card2 = try #require(AIC1World.draftCard(turn2))
        guard case .shopPay(_, let opened2?) = try #require(w2.previews.editRoute(card2.previewID)) else { return }
        var other = opened2
        other.aa = AASplitDraft.even(total: 96, people: 4, currency: "GBP", payer: "阿明")
        let food2 = try #require(ShopNaming.resolve("Food", context: w2.context))
        let paid2 = try ReceiptWriter.pay(other, shop: food2, learn: false, context: w2.context, now: w2.clock.now)
        _ = w2.previews.pagePaid(openedWith: opened2, payment: paid2, now: w2.clock.now)
        let json2 = try #require(await task2.value.value)
        #expect(json2["paid_by"]?.stringValue == "阿明")
        #expect(card2.outcome?.titleTag?.dir == .iOwe)
        #expect(card2.outcome?.sub == "AA 4 人 · 阿明付的 · 还了说「还阿明 24」")
    }

    // MARK: - 「我还欠谁钱」（get_bank dir: i_owe）

    @Test func whoDoIOweCardMatchesMockup94() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let food = try #require(ShopNaming.resolve("Food", context: w.context))
        let draft = ReceiptDraft(shopID: food.id, merchant: "Nando's", amount: 96, currencyCode: "GBP",
                                 date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa], source: ReceiptSource.keeper,
                                 aa: AASplitDraft.even(total: 96, people: 4, currency: "GBP", payer: "小李"), shopName: food.name)
        _ = try ReceiptWriter.pay(draft, shop: food, learn: false, context: w.context, now: w.now)

        let value = try #require(await w.call(.getBank, ["section": "ious", "dir": "i_owe", "show": true]).b4Value)
        #expect(value["shown"]?.boolValue == true)
        let rows = value["ious"]?["rows"]?.arrayValue ?? []
        #expect(rows.allSatisfy { $0["dir"]?.stringValue == "i_owe" })
        let shown = try #require(w.presenter.answers.last)
        #expect(shown.view == "bank_ious_i_owe")
        let card = shown.card
        #expect(card.k == "IOU · 我欠别人")
        #expect(card.big == "£324")
        #expect(card.text.text == "2 张欠条 · 别人欠我 £286")
        #expect(card.text.bold == ["2 张欠条"])
        #expect(card.note == "逐张算，不和别人欠我的相抵")
        #expect(card.rowKind == .iOweIOUs)
        #expect(card.more?.title == "去钱庄 · 借还 ›")
        // F7-29：贴纸 = 欠得最多的两位、填那人还欠的全额
        #expect(card.chips.map(\.title) == ["还清小王 £300", "还清小李 £24"])
        let lines = KeeperIOUOweCard.rows(ids: card.receiptIDs, context: w.context, lang: "zh-Hans")
        #expect(lines.map(\.tm) == ["11.22", "11.02"])                      // 新的在上
        #expect(lines.map(\.n) == ["小李", "小王"])
        #expect(lines.map(\.tag) == ["AA", "借入"])
        #expect(lines.map(\.dir) == [.iOwe, .iOwe])
        #expect(lines.map(\.s) == ["Nando's · 小李付的", "借的 £500 · 还了 £200"])      // F7-31：写名字
        #expect(lines.map(\.amount) == ["24.00", "300.00"])                 // 还剩多少，不是原额
        #expect(KeeperIOUOweCard.say(context: w.context, lang: "zh-Hans", home: "GBP") == "你欠着 2 张，一共 £324：小王 £300，小李 £24。")

        // 别人欠我的那一边照旧是 84 那张（钱庄的答案卡）
        _ = try #require(await w.call(.getBank, ["section": "ious", "dir": "owed_to_me", "show": true]).b4Value)
        #expect(w.presenter.answers.last?.view == "bank_ious")
        #expect(w.presenter.answers.last?.card.k == "IOU · 别人欠我")
        #expect(w.presenter.answers.last?.card.rowKind == .receipts)
        // dir 只配欠条；认不得的方向
        #expect(await w.call(.getBank, ["section": "vault", "dir": "i_owe"]).b4Code == "invalid")
        #expect(await w.call(.getBank, ["dir": "both"]).b4Code == "invalid")
    }

    /// 规则认出的「我还欠谁钱」（两个大脑都先过规则）：摆的也是 94 那张，掌柜那句同稿图。
    @Test func rulePathWhoDoIOweUsesTheSameCard() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let saved = StreetClock.now
        StreetClock.now = { MockupFixture.now }
        defer { StreetClock.now = saved }
        let reply = await w.keeper().reply("我还欠谁钱", context: w.context)
        let chat = KeeperChat()
        let turn = chat.begin(said: "我还欠谁钱", at: w.now, scrollsIntoView: false)
        KeeperChatMapper.apply(reply.outcome, to: turn, services: w.services, lang: "zh-Hans", context: w.context, engine: nil, now: w.now)
        guard case .answer(let card)? = turn.blocks.first else { Issue.record("应摆答案卡"); return }
        #expect(card.rowKind == .iOweIOUs)
        #expect(card.k == "IOU · 我欠别人")
        #expect(card.receiptIDs == [IDs.iouWangBorrowed])                  // 一张欠条一行，不再列还款那一行
        #expect(turn.say?.text == "你欠着 1 张，一共 £300：小王 £300。")
        #expect(card.chips.map(\.title) == ["还清小王 £300"])
        // 「谁还欠我钱」照旧是 84 那张
        let owed = await w.keeper().reply("谁还欠我钱", context: w.context)
        let t2 = chat.begin(said: "谁还欠我钱", at: w.now, scrollsIntoView: false)
        KeeperChatMapper.apply(owed.outcome, to: t2, services: w.services, lang: "zh-Hans", context: w.context, engine: nil, now: w.now)
        guard case .answer(let card2)? = t2.blocks.first else { Issue.record("应摆答案卡"); return }
        #expect(card2.rowKind == .receipts)
    }

    // MARK: - 还钱（95）

    @Test func repayPartOpensTheSheetFilledAndComesBackAsRepaid() async throws {
        let w = try AIC3World()
        let before = w.digest()
        let (result, turn) = await w.call(ProposeIOUTool(), ["action": "settle", "person": "小王", "amount": 100], said: "先还小王 100")
        let value = try #require(result.c3Value)
        #expect(value.c3Status == "awaiting_user")
        #expect(value["tap"]?.stringValue == "还了 £100")
        #expect(w.router.path(for: .keeper).last == .iou(IDs.iouWangBorrowed))
        let strip = try #require(AIC3World.gostrip(turn))
        #expect(strip.title == "欠条 · 我欠小王 £300")
        #expect(strip.sub == "填好了 £100 · 点这儿回到那张弹层")
        #expect(strip.icon == "swap")
        let slot = try #require(AssistantPagePrefill.takeIOU(id: IDs.iouWangBorrowed))
        #expect(slot.mode == .partial)
        #expect(slot.amount == 100)
        #expect(w.digest() == before)                                       // 没按「还了」一个字节没写

        let record = try IOUEngine.settle(IDs.iouWangBorrowed, amount: 100, context: w.context)   // 在 96 上按「还了」
        w.pageDone()
        let outcome = try #require(w.previews.outcome(value.c3PreviewID))
        #expect(outcome.status == .applied)
        #expect(outcome.fields["left"]?.doubleValue == 200)
        let stub = try #require(AIC3World.stubs(turn).last)
        #expect(stub.stamp == "已 还")
        #expect(stub.titleTag == KeeperStubTitleTag(dir: .iOwe, before: "还了 小王 £100", after: "还剩 £200"))
        #expect(stub.sub == "\(STDates.hm(record.at)) · 在欠条的弹层上按的「还了」· 不算花掉")
        #expect(strip.sub == KeeperChatCopy.alreadyTookYou("zh-Hans"))
        // 还钱不算花掉：电力、店里本月不动（N3 钉过引擎；这里只看这一笔是钱庄档）
        #expect(record.entityIDs.compactMap { ReceiptRules.transaction($0, context: w.context) }.allSatisfy { $0.kind == .loanRepay || $0.kind == .loanOut })
        // 撤销之后灰纸第一段说「还的」（N4 交接：`KeeperStubAct.repaid`）
        _ = try HistoryEngine.undo(record, context: w.context)
        let face = KeeperStubUndone.face(stub, context: w.context, lang: "zh-Hans")
        #expect(face.look == .undone)
        let undoneSub = face.sub ?? ""
        #expect(undoneSub.hasPrefix("\(STDates.hm(record.at)) 还的"))
        // 说「撤销」撤的：底下那条「已撤」的小字不重复标题（RULINGS F6-22）
        #expect(KeeperStubUndone.undidSub(record, via: .said, lang: "zh-Hans") == "撤的是 \(STDates.hm(record.at)) 那一条 · 这条自己不能再撤")
    }

    @Test func repayInFullAlsoGoesThroughTheSheet() async throws {
        let w = try AIC3World()
        let food = try w.shop("Food")
        let draft = ReceiptDraft(shopID: food.id, merchant: "Nando's", amount: 24, currencyCode: "GBP",
                                 date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa], source: ReceiptSource.keeper,
                                 aa: .shareOnly(mine: 24, payer: "小李"), shopName: food.name)
        _ = try ReceiptWriter.pay(draft, shop: food, learn: false, context: w.context, now: w.clock.now)
        let owe = try #require(IOUEngine.iOwe(context: w.context).first { $0.who == "小李" })
        let before = w.digest()
        let (result, turn) = await w.call(ProposeIOUTool(), ["action": "settle", "id": .string(owe.iouID.uuidString)],
                                          said: "欠小李的 24 也还了")
        let value = try #require(result.c3Value)
        #expect(value.c3Status == "awaiting_user")                          // 一次还清也不直接写（F3-13）
        #expect(value["tap"]?.stringValue == "还了 £24")
        #expect(AIC3World.gostrip(turn)?.title == "欠条 · 我欠小李 £24")
        #expect(AIC3World.gostrip(turn)?.sub == "填好了 £24 · 按「还了」才记")       // 一次还清：稿图 0a10f38d 的 95（M3 追加）
        #expect(AssistantPagePrefill.takeIOU(id: owe.iouID)?.mode == .main)
        #expect(w.digest() == before)

        let record = try IOUEngine.settle(owe.iouID, amount: 24, context: w.context)
        w.pageDone()
        let stub = try #require(AIC3World.stubs(turn).last)
        #expect(stub.stamp == "已 还")
        #expect(stub.title == "还了 小李 £24 · 结清")
        #expect(stub.titleTag == nil)
        #expect(stub.sub == "\(STDates.hm(record.at)) · Nando's 那次 AA · 当天已经算过花掉")      // F7-30
        // 两个方向逐张算：小李欠我的 £200 那张没动
        #expect(IOUEngine.row(IDs.iouLi, context: w.context)?.remaining == 200)
    }

    // MARK: - 「抵掉」：联网那条路靠静态规则那一句

    @Test func staticRulesSayIOUsAreNeverNetted() throws {
        let rules = try #require(AssistantPrompt.rules)
        #expect(rules.contains("the two directions are never netted"))
        #expect(rules.contains("这个办不了：欠条一张一张算，不相抵。两张各点一下「还了」「收到了」就行。"))
    }
}
