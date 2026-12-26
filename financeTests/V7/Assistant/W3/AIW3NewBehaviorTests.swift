//
//  AIW3NewBehaviorTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W3：修法本身带出来的新接口（改之前编不过，所以不在「先红」那一份里）
//
//  · A4：合并页一打开先取掌柜带来的那家（`MergePage.initialTarget` / `AssistantPagePrefill.takeMerge`），只取一次、只认那家源店；
//    不是掌柜带来的照旧 App 推荐的那家；照着按「合并」回执卡是「办成」（不是「改过再办」）。
//  · D8 ②：再点还没了结的去处条，同一份预填重新放上（`AssistantPageHandoff.rearm`）；了结之后、只开页没填格子的不放。
//  · D5：dry_run 预估的自动存与引擎真存下的一致（`AssistantPaydayPreview` 对 `IncomeEngine.applyPayday`）。
//  · D1：门的细节（嵌套的 `match`、显式 null、`propose_undo` 不归 W3）。
//  · D8 ③：带去页面办的那一档同样从卡（去处条）摆出来那一刻算 10 分钟。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW3NewBehaviorTests {

    // MARK: - A4

    @Test func mergePageTakesTheModelsTargetOnceAndOnlyForThatShop() async throws {
        let w = try AIC3World()
        defer { AssistantPagePrefill.clear() }
        let coffee = try w.shop("Coffee")
        let subs = try w.shop("Subs")
        let grocery = try w.shop("Grocery")
        let suggested = try #require(ShopsEngine.suggestedTarget(for: coffee, context: w.context))
        try #require(suggested.id != subs.id)
        let (result, _) = await w.call(ProposeShopTool(), ["action": "merge", "shop": "Coffee", "into": "Subs"], said: "把咖啡并进订阅")
        #expect(result.c3Value?.c3Status == "awaiting_user")
        // 别家的合并页取不走（条上写着源店）
        #expect(MergePage.initialTarget(for: grocery, context: w.context) == ShopsEngine.suggestedTarget(for: grocery, context: w.context)?.id)
        // 咖啡的合并页：先选好订阅铺；取一次即清，再打开就是 App 推荐的那家
        #expect(MergePage.initialTarget(for: coffee, context: w.context) == subs.id)
        #expect(MergePage.initialTarget(for: coffee, context: w.context) == suggested.id)
    }

    /// 普通进入（不是掌柜带来的）：槽里什么都没有，`initialTarget` 就是原来那两样 —— 夹具的 `mergeTarget`，没有就 App 推荐的。
    @Test func normalEntryKeepsTheOldDefault() throws {
        let w = try AIC3World()
        defer { ShopMockupState.mergeTarget = nil }
        let coffee = try w.shop("Coffee")
        let fun = try w.shop("Fun")
        ShopMockupState.mergeTarget = nil
        #expect(MergePage.initialTarget(for: coffee, context: w.context) == ShopsEngine.suggestedTarget(for: coffee, context: w.context)?.id)
        ShopMockupState.mergeTarget = fun.id
        #expect(MergePage.initialTarget(for: coffee, context: w.context) == fun.id)
    }

    /// 掌柜带来的那家在页面打开之前关了：不用它，退回原来的默认（不会预选一家并不进去的店）。
    @Test func aClosedTargetFallsBackToTheDefault() async throws {
        let w = try AIC3World()
        defer { AssistantPagePrefill.clear() }
        let coffee = try w.shop("Coffee")
        let subs = try w.shop("Subs")
        _ = await w.call(ProposeShopTool(), ["action": "merge", "shop": "Coffee", "into": "Subs"], said: "把咖啡并进订阅")
        subs.isClosed = true
        try w.context.save()
        #expect(MergePage.initialTarget(for: coffee, context: w.context) == ShopsEngine.suggestedTarget(for: coffee, context: w.context)?.id)
    }

    /// 照着页上先选好的那家按「合并」：回执卡是「办成」，返回给模型的店是订阅铺（A4 的落点 —— 原来照着按会并进吃饭铺）。
    @Test func mergingIntoThePreselectedShopReportsApplied() async throws {
        let w = try AIC3World()
        defer { AssistantPagePrefill.clear() }
        let coffee = try w.shop("Coffee")
        let subs = try w.shop("Subs")
        let (result, _) = await w.call(ProposeShopTool(), ["action": "merge", "shop": "Coffee", "into": "Subs"], said: "把咖啡并进订阅")
        let id = try #require(result.c3Value).c3PreviewID
        let target = try #require(MergePage.initialTarget(for: coffee, context: w.context))
        let into = try #require(ShopsEngine.shop(id: target, context: w.context))
        try ShopsEngine.merge(coffee, into: into, context: w.context)       // 用户在页上按「合并」
        w.pageDone()
        #expect(w.previews.outcome(id)?.status == .applied)
        #expect(w.previews.outcome(id)?.fields["shop"]?["name"]?.stringValue == ShopNaming.displayName(subs, lang: "zh-Hans"))
    }

    // MARK: - D8 ② 再点去处条

    @Test func reTappingAPendingStripPutsTheSamePrefillBack() async throws {
        let w = try AIC3World()
        defer { AssistantPagePrefill.clear() }
        let (result, turn) = await w.call(ProposeShopTool(), ["action": "create", "name": "W3宠物"], said: "开一家宠物店")
        let id = try #require(result.c3Value).c3PreviewID
        let strip = try #require(AIC3World.gostrip(turn))
        #expect(AssistantPagePrefill.takeNewShop()?.name == "W3宠物")       // 带去时那一页取走
        #expect(AssistantPagePrefill.takeNewShop() == nil)                   // 用户没开张就回来了
        #expect(AssistantPageHandoff.rearm(strip))                           // 再点去处条
        #expect(AssistantPagePrefill.takeNewShop()?.name == "W3宠物")       // 那一页再打开：还是填好的
        #expect(AssistantPagePrefill.takeNewShop() == nil)                   // 仍是取一次即清
        // 第二次开页才按「开张」：新建类认交接条被取走之后的回执 —— 第二次取走也算这一次交接
        _ = try ShopsEngine.create(name: "W3宠物", iconName: "pig", limit: nil, context: w.context)
        w.pageDone()
        #expect(w.previews.outcome(id)?.status == .applied)
        // 了结之后再点：不再放（去处条已经改成「已带你去过 · 点这儿再去一次」）
        #expect(AssistantPageHandoff.rearm(strip) == false)
        #expect(AssistantPagePrefill.takeNewShop() == nil)
        #expect(strip.sub == KeeperChatCopy.alreadyTookYou("zh-Hans"))
    }

    @Test func reTappingTheMergeStripPreselectsTheTargetAgain() async throws {
        let w = try AIC3World()
        defer { AssistantPagePrefill.clear() }
        let coffee = try w.shop("Coffee")
        let subs = try w.shop("Subs")
        let (_, turn) = await w.call(ProposeShopTool(), ["action": "merge", "shop": "Coffee", "into": "Subs"], said: "把咖啡并进订阅")
        let strip = try #require(AIC3World.gostrip(turn))
        #expect(MergePage.initialTarget(for: coffee, context: w.context) == subs.id)
        #expect(AssistantPageHandoff.rearm(strip))
        #expect(MergePage.initialTarget(for: coffee, context: w.context) == subs.id)
    }

    /// 只开页、没填格子的（关店弹层、改日子……）：去处条写「打开了」，没有可以重新放的东西。
    @Test func stripsThatOnlyOpenAPageHaveNothingToPutBack() async throws {
        let w = try AIC3World()
        defer { AssistantPagePrefill.clear() }
        let (_, turn) = await w.call(ProposeShopTool(), ["action": "close", "shop": "玩乐"], said: "把玩乐铺关了")
        let strip = try #require(AIC3World.gostrip(turn))
        #expect(AssistantPageHandoff.rearm(strip) == false)
        #expect(AssistantPagePrefill.slot == nil)
    }

    // MARK: - D5 预估与真存下的一致

    @Test(arguments: [300.0, 120.0])
    func paydayPreviewMatchesWhatTheEngineSaves(_ leftOnTheGoal: Double) async throws {
        let saved = StreetSettings.lastPaydayAt
        defer { StreetSettings.lastPaydayAt = saved }
        let w = try AIC1World()
        // 夹具：日本机票每次发工资自动存 £300、还差 £400。把「还差」调成 300 / 120（后者存不满 300，只存 120）。
        let japan = try #require(VaultEngine.goal(id: MockupFixture.IDs.goalJapan, context: w.context))
        japan.target = VaultEngine.have(japan, context: w.context) + leftOnTheGoal
        try w.context.save()
        let preview = AssistantPaydayPreview.saves(currency: "GBP", context: w.context)
        #expect(preview.map(\.amount) == [min(300, leftOnTheGoal)])
        let (task, turn) = await w.start(ProposeReceiptTool(), ["entry": "income", "income_source": "salary", "amount": 3200, "merchant": "公司"],
                                         said: "工资 3200")
        let card = try #require(AIC1World.draftCard(turn))
        w.previews.approve(card.previewID)
        let json = try #require(await task.value.value)
        let auto = json["auto_saved"]?.arrayValue ?? []
        #expect(auto.compactMap { $0["amount"]?.doubleValue } == preview.map(\.amount))
        #expect(auto.compactMap { $0["goal"]?.stringValue } == preview.map(\.goal))
    }

    /// 别的币种的工资不动 GBP 的目标（`applyPayday` 只存同币种的）：预估和返回里都没有。
    @Test func salaryInAnotherCurrencySavesNothing() async throws {
        let w = try AIC1World()
        #expect(AssistantPaydayPreview.saves(currency: "EUR", context: w.context).isEmpty)
        let (result, _) = await AIW3.call(w, .proposeReceipt, ["entry": "income", "income_source": "salary", "amount": 3200, "currency": "EUR",
                                                               "merchant": "公司", "dry_run": true])
        let effects = (result.value?["effects"]?.arrayValue ?? []).compactMap(\.stringValue)
        #expect(effects.contains { $0.contains("日本机票") } == false)
    }

    // MARK: - D4 拒的理由（引擎那一下真会怎样）

    /// D4 为什么只拦「超过加起来」：直接按草稿付款（`ReceiptWriter.pay`，草稿卡「付款」走的就是它）时，小李欠我 £200、记「小李还了 300」——
    /// 一张都不够 ⇒ 另记一张 £300 的还款行（没挂欠条），`IOUEngine.ledger` 按人先借先还把它分给那张欠条：欠条还清了（剩 0），
    /// 可「已还」只记到原额 £200，多出来的 £100 只是挂在那张欠条的还款里，记的时候没人提一句。哪天引擎改了这套分法，这条会红，D4 的判据跟着重新看。
    @Test func theEngineSwallowsTheExtraWithoutAWord() throws {
        let w = try AIC1World()
        let before = try #require(IOUEngine.row(MockupFixture.IDs.iouLi, context: w.context))
        try #require(before.remaining == 200)
        let payment = try ReceiptWriter.pay(ReceiptDraft(merchant: "小李", amount: 300, currencyCode: "GBP", date: w.clock.now,
                                                         source: ReceiptSource.keeper, entry: .gotBack),
                                            shop: nil, learn: false, context: w.context, now: w.clock.now)
        let row = try #require(w.transaction(payment.receiptID))
        #expect(row.kind == .loanRepay)
        #expect(row.splitSourceID == nil)                                   // 没挂在哪一张欠条上
        #expect(abs(row.amount) == 300)
        let after = try #require(IOUEngine.row(MockupFixture.IDs.iouLi, context: w.context))
        #expect(after.remaining == 0)                                       // 先借先还分过去：欠条还清了
        #expect(after.repaid == 200)                                        // 「已还」只到原额：多的 £100 没算进「已还」
    }

    /// 同一套分法下「几张加起来正好够」是对的：小李再借 £100，一次还 300 —— 没有一张单独够，分着把两张都结清，一分不多一分不少。
    /// 所以 D4 不拦这种（`AIW3ChecklistTests.ordinaryRepaymentsStillPass` 里照摆）。
    @Test func severalIOUsAddingUpToTheAmountAllGetSettled() throws {
        let w = try AIC1World()
        let second = try IOUEngine.addIOU(.owedToMe, who: "小李", amount: 100, currency: "GBP", date: w.clock.now, note: nil,
                                          context: w.context, actor: .me, now: w.clock.now)
        let secondID = try #require(second.entityIDs.first)
        _ = try ReceiptWriter.pay(ReceiptDraft(merchant: "小李", amount: 300, currencyCode: "GBP", date: w.clock.now,
                                               source: ReceiptSource.keeper, entry: .gotBack),
                                  shop: nil, learn: false, context: w.context, now: w.clock.now)
        #expect(IOUEngine.row(MockupFixture.IDs.iouLi, context: w.context)?.remaining == 0)
        #expect(IOUEngine.row(secondID, context: w.context)?.remaining == 0)
        #expect(IOUEngine.owedToMe(context: w.context).contains { ShopNaming.foldKey($0.who) == ShopNaming.foldKey("小李") } == false)
    }

    // MARK: - D1 门的细节

    @Test func theGateChecksMatchKeysAndIgnoresExplicitNulls() throws {
        let nestedMatch: AssistantJSON = ["id": "x", "match": ["merchant": "Tesco", "sort": "amount_desc"]]
        let error = try #require(AssistantReadGate.checkKeys(nestedMatch, against: .proposeReceiptEdit, lang: "zh-Hans"))
        #expect(error.code == .invalid)
        #expect(error.message.contains("match") && error.message.contains("sort"))
        // 显式的 null 当没给；`propose_budget` 的 amount: null（撤掉）照样过门
        #expect(AssistantReadGate.checkKeys(["scope": "power", "amount": .null], against: .proposeBudget, lang: "zh-Hans") == nil)
        #expect(AssistantReadGate.checkKeys(["scope": "power", "amount": 1, "zz": .null], against: .proposeBudget, lang: "zh-Hans") == nil)
        // 英文
        let en = try #require(AssistantReadGate.checkKeys(["amount": 1, "colour": "red"], against: .proposeReceipt, lang: "en"))
        #expect(en.message.contains("has no colour parameter"))
    }

    /// `propose_undo` 归 W4（清单 D1 说的 `dry_run`）：W3 不在它外面包门，免得两路各包一层。
    @Test func proposeUndoIsLeftForW4() {
        let undo = AssistantWriteToolsReceipt.tools.first { $0.name == .proposeUndo }
        #expect(undo.map { $0 is ProposeUndoTool } == true)
        let gated = AIW3.writeTools.filter { $0 is AssistantWriteGate }.map(\.name.rawValue).sorted()
        #expect(gated.count == 12)
        #expect(gated.contains("propose_undo") == false)
    }

    // MARK: - D8 ③ 带去页面办的那一档

    /// 带去页面办的（10 分钟作废）同样从去处条摆出来那一刻算，不从这一句话开头算。
    @Test func aPageHandoffExpiresTenMinutesAfterItIsShown() async throws {
        let w = try AIC3World()
        defer { AssistantPagePrefill.clear() }
        let sentenceStart = w.clock.now
        w.clock.advance(180)
        let said = "开一家宠物店"
        let turn = w.chat.begin(said: said, at: sentenceStart, scrollsIntoView: false)
        let ctx = AssistantToolContext(modelContext: w.context, now: sentenceStart, lang: w.lang, utterance: said, turn: turn,
                                       screen: w.services.presenter.screenState(), services: w.services)
        let result = await ProposeShopTool().call(["action": "create", "name": "W3宠物"], ctx)
        let id = try #require(result.c3Value).c3PreviewID
        w.clock.advance(AssistantLimits.previewExpiresAfterNudge - 60)       // 句子开头算已过 10 分钟、去处条摆出来才 9 分钟
        w.previews.expireDue(now: w.clock.now)
        #expect(w.previews.outcome(id) == nil)
        w.clock.advance(61)
        w.previews.expireDue(now: w.clock.now)
        #expect(w.previews.outcome(id)?.status == .expired)
    }
}
