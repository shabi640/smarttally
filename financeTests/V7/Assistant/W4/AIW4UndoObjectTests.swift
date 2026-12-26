//
//  AIW4UndoObjectTests.swift
//  financeTests · v7 AI 接口批第四轮 · W4：撤销之前先看之后有没有人动过（审查清单 A5 / D1 里 propose_undo 那半句）
//
//  · `AIW4UndoCollisionTests`：账单 / 进账、目标、规则、店的回执也照小票那条线判 —— 之后有没撤的回执动过同一样（任何一格）就拒绝，
//    一行不写；话术同小票（「这条固定账单之后又改过备注（「…」），先撤那一条。」）；逐条倒着撤照样撤得回去；撤「新加」不拦、
//    后来只改了它格子的那条随之记成撤销；自动打的账单、自动存满目标的那条也算「之后动过」。
//  · `AIW4UndoEntryTests`：回执页（52）的手动撤销和掌柜的 `propose_undo` 走同一个判定、说同一句；`propose_undo` 不认的参数回 `invalid`。
//  · `AIW4UndoCardTests`：`propose_undo` 的确认小票列出会被带回去的那几格（改前这几类只印「会回到 · 原样退回去」）。
//  世界：`E5World`（全新内存库 + 钉住的钟 + 真 StampEngine）、`B4World`（稿图数据集 + 一套新建的助手服务）。⛔ 不连网、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 本文件的小工具。
@MainActor
enum W4UndoKit {

    /// 整本账的样子：小票 / 账单 / 目标 / 规则 / 店的整行、每条回执撤没撤、每个章收没收。「撤不了 ⇒ 一个字节没变」都比它。
    static func ledger(_ c: ModelContext) -> [String] {
        func all<T: PersistentModel>(_ t: T.Type) -> [T] { (try? c.fetch(FetchDescriptor<T>())) ?? [] }
        let rows = all(Transaction.self).map { "tx " + String(describing: TransactionSnapshot($0)) }
            + all(RecurringTemplate.self).map { "bill " + String(describing: TemplateSnapshot($0)) }
            + all(VaultGoal.self).map { "goal " + String(describing: VaultGoalSnapshot($0)) }
            + all(CategoryRule.self).map { "rule " + String(describing: RuleSnapshot($0)) }
            + all(TransactionCategory.self).map { "shop " + String(describing: CategorySnapshot($0)) }
            + all(ChangeRecord.self).map { "rec \($0.id) undone=\(String(describing: $0.undoneAt))" }
            + all(Award.self).map { "award \($0.id) revoked=\(String(describing: $0.revokedAt))" }
        return rows.sorted()
    }

    /// 撤不了：原因是撞车、`canUndo` 说不能、引擎抛 `.conflict`（与判定同一句）、整本账一字不变、回执没标撤销。
    @discardableResult
    static func expectRefused(_ c: ModelContext, _ record: ChangeRecord, reason: HistoryEngine.UndoRefusal.Reason,
                              sourceLocation: SourceLocation = #_sourceLocation) throws -> HistoryEngine.UndoRefusal {
        let refusal = try #require(HistoryEngine.undoRefusal(record, context: c), sourceLocation: sourceLocation)
        #expect(refusal.reason == reason, sourceLocation: sourceLocation)
        #expect(HistoryEngine.canUndo(record, context: c) == false, sourceLocation: sourceLocation)
        let before = ledger(c)
        do {
            try HistoryEngine.undo(record, context: c)
            Issue.record("撤成了：应当拒绝", sourceLocation: sourceLocation)
        } catch let error as HistoryEngine.UndoError {
            #expect(error == .conflict(zh: refusal.zh, en: refusal.en), sourceLocation: sourceLocation)
        }
        #expect(ledger(c) == before, "拒绝之后整本账应一字不变", sourceLocation: sourceLocation)
        #expect(record.undoneAt == nil, sourceLocation: sourceLocation)
        return refusal
    }

    static func bill(_ id: UUID, _ c: ModelContext) throws -> RecurringTemplate {
        try #require(BillsEngine.bill(id: id, context: c))
    }

    static func shop(_ key: String, _ c: ModelContext) throws -> TransactionCategory {
        try #require(ShopsEngine.allShops(context: c).first { $0.systemKey == key })
    }

    static func rule(_ merchant: String, _ c: ModelContext) throws -> CategoryRule {
        try #require(((try? c.fetch(FetchDescriptor<CategoryRule>())) ?? []).first { $0.merchantKeyword == merchant })
    }

    static func lines(_ plan: AssistantUndoPlan) -> [String] {
        plan.lines.map { "\($0.label) | \($0.value)" }
    }
}

// MARK: - 判定：四类也照小票那条线

@Suite(.v7Serial) @MainActor
struct AIW4UndoCollisionTests {

    @Test func aLaterBillEditBlocksUndoingAnEarlierOne() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let rent = try W4UndoKit.bill(MockupFixture.IDs.billRent, w.ctx)
        let original = TemplateSnapshot(rent)
        let amount = try BillsEngine.update(rent, amount: 1250, context: w.ctx)
        let note = try BillsEngine.update(rent, note: "换了房东", context: w.ctx)

        let r = try W4UndoKit.expectRefused(w.ctx, amount, reason: .changedLater)
        #expect(r.objectID == rent.id)
        #expect(r.laterRecordID == note.id)
        #expect(r.fields == [.note])
        #expect(r.zh == "这条固定账单之后又改过备注（「\(note.titleZh)」），先撤那一条。")
        #expect(r.en == "That fixed bill had its note changed since (\"\(note.titleEn)\"). Undo that one first.")
        #expect(e5Cents(rent.amount) == 125_000)

        // 逐条倒着撤（先撤后面那条）照样撤得回去，最后回到两次改动之前。
        #expect(HistoryEngine.canUndo(note, context: w.ctx))
        try HistoryEngine.undo(note, context: w.ctx)
        #expect(HistoryEngine.canUndo(amount, context: w.ctx))
        try HistoryEngine.undo(amount, context: w.ctx)
        #expect(TemplateSnapshot(try W4UndoKit.bill(rent.id, w.ctx)) == original)
    }

    /// 后来被删了：说「之后被删了」，原因指着删的那条。
    @Test func aBillDeletedLaterBlocksUndoingItsStop() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let rent = try W4UndoKit.bill(MockupFixture.IDs.billRent, w.ctx)
        let id = rent.id
        let stop = try BillsEngine.stop(rent, context: w.ctx)
        let delete = try BillsEngine.delete(rent, context: w.ctx)
        let r = try W4UndoKit.expectRefused(w.ctx, stop, reason: .goneLater)
        #expect(r.objectID == id)
        #expect(r.laterRecordID == delete.id)
        #expect(r.zh == "这条固定账单之后被删了（「\(delete.titleZh)」），先撤那一条。")
        #expect(BillsEngine.bill(id: id, context: w.ctx) == nil)            // 没有被「写回字段」偷偷放回来
    }

    /// 固定进账叫「这条固定进账」。
    @Test func aFixedIncomeIsCalledAFixedIncome() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let salary = try W4UndoKit.bill(MockupFixture.IDs.incomeSalaryTemplate, w.ctx)
        let amount = try BillsEngine.update(salary, amount: 3300, context: w.ctx)
        _ = try BillsEngine.update(salary, note: "W4 年终调薪", context: w.ctx)
        let r = try W4UndoKit.expectRefused(w.ctx, amount, reason: .changedLater)
        #expect(r.zh.hasPrefix("这条固定进账之后又改过备注（「"))
        #expect(r.en.hasPrefix("That fixed income had its note changed since"))
    }

    /// 反方向：先自动打了一张、后来改了价 —— 撤「自动打的那张」要写回模板的整份快照（会把改价一起带回去），也拒绝。
    @Test func undoingAnAutoPostAfterALaterEditIsRefused() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let savedRun = StreetSettings.lastBillsRunAt
        defer { StreetSettings.lastBillsRunAt = savedRun }
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        _ = try BillsEngine.add(name: "视频会员", amount: 9.99, currency: "GBP", day: 6, shop: "Subs",
                                context: w.ctx, now: e5Date(2026, 10, 1, 9, 0))
        let bill = try #require(w.templates.first)
        let auto = try #require(try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 10, 7, 9, 0)).first)
        let edit = try BillsEngine.update(bill, amount: 12.99, context: w.ctx, now: e5Date(2026, 10, 20, 9, 0))
        let r = try W4UndoKit.expectRefused(w.ctx, auto, reason: .changedLater)
        #expect(r.laterRecordID == edit.id)
        #expect(r.fields == [.amount])
        #expect(r.zh.hasPrefix("这条固定账单之后又改过金额（「"))
    }

    /// 发工资自动存满了一个目标（自动出账 + 自动存钱，actor `.auto`）：之前那次改目标撤不了。
    @Test func anAutoSaveThatFillsAGoalBlocksUndoingAnEarlierGoalEdit() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let savedRun = StreetSettings.lastBillsRunAt, savedPayday = StreetSettings.lastPaydayAt
        defer { StreetSettings.lastBillsRunAt = savedRun; StreetSettings.lastPaydayAt = savedPayday }
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        _ = try VaultEngine.addGoal(name: "换新电脑", target: 300, currency: "GBP", autoSaveAmount: 300,
                                    context: w.ctx, now: e5Date(2026, 10, 1, 9, 0))
        let goal = try #require(w.goals.first)
        let edit = try VaultEngine.editGoal(goal, name: "换新电脑 · 轻薄", target: 300, deadline: nil, autoSaveAmount: 300,
                                            context: w.ctx, now: e5Date(2026, 10, 2, 9, 0))
        _ = try BillsEngine.add(name: "公司", amount: 3000, currency: "GBP", day: 20, shop: nil, income: .salary,
                                context: w.ctx, now: e5Date(2026, 10, 1, 9, 0))
        let payday = try #require(try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 10, 21, 9, 0)).first)
        #expect(payday.actor == ChangeActor.auto.rawValue)
        #expect(goal.completedAt != nil)                                   // 自动存了 £300，存满了

        let r = try W4UndoKit.expectRefused(w.ctx, edit, reason: .changedLater)
        #expect(r.laterRecordID == payday.id)
        #expect(r.zh == "这个目标之后又被改过（「\(String(payday.titleZh.prefix(23)))…」），先撤那一条。"
                || r.zh == "这个目标之后又被改过（「\(payday.titleZh)」），先撤那一条。")
        #expect(goal.name == "换新电脑 · 轻薄")
    }

    @Test func aLaterRuleEditBlocksUndoingAnEarlierOne() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let pret = try w.rule("Pret")
        let original = RuleSnapshot(pret)
        let toFood = try RulesEngine.set(merchant: "Pret", shopName: "Food", userDefined: true, moveHistory: false, context: w.ctx)
        let toGrocery = try RulesEngine.set(merchant: "Pret", shopName: "Grocery", userDefined: true, moveHistory: false, context: w.ctx)
        let r = try W4UndoKit.expectRefused(w.ctx, toFood, reason: .changedLater)
        #expect(r.objectID == pret.id)
        #expect(r.laterRecordID == toGrocery.id)
        #expect(r.fields == [.shop])
        #expect(r.zh.hasPrefix("这条规则之后又改过店（「"))
        #expect(r.en.hasPrefix("That rule had its shop changed since (\""))
        try HistoryEngine.undo(toGrocery, context: w.ctx)
        try HistoryEngine.undo(toFood, context: w.ctx)
        #expect(RuleSnapshot(try w.rule("Pret")) == original)
    }

    /// 排过街上的顺序：之前那次定额度撤不了（撤销会把这家店的顺序一起写回去）。这是「同一样东西的任何一格」那条线最常撞上的情形，记进「要问用户的事」。
    @Test func aLaterReorderBlocksUndoingAnOldLimit() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let food = try w.shop("Food")
        let limit = try ShopsEngine.setLimit(food, amount: 400, context: w.ctx)
        let reorder = try ShopsEngine.reorder(ShopsEngine.openShops(context: w.ctx).reversed().map(\.shopID), context: w.ctx)
        let r = try W4UndoKit.expectRefused(w.ctx, limit, reason: .changedLater)
        #expect(r.laterRecordID == reorder.id)
        #expect(r.fields == [.other])
        #expect(r.zh == "这家店之后又被改过（「排了街上的顺序」），先撤那一条。")
        #expect(r.en == "That shop was changed since (\"Reordered the street\"). Undo that one first.")
        #expect(food.monthlyLimit == 400)
    }

    /// 改名之后又定了额度：撤改名会把额度一起带回去 —— 拒绝。
    @Test func aLimitSetAfterARenameBlocksUndoingTheRename() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let home = try w.shop("Home")
        let rename = try ShopsEngine.rename(home, to: "家", context: w.ctx)
        let limit = try ShopsEngine.setLimit(home, amount: 300, context: w.ctx)
        let r = try W4UndoKit.expectRefused(w.ctx, rename, reason: .changedLater)
        #expect(r.objectID == home.id)
        #expect(r.laterRecordID == limit.id)
        #expect(r.zh.hasPrefix("这家店之后又被改过（「"))
        #expect(home.name == "家")
        #expect(home.monthlyLimit == 300)
    }

    /// 撤「新加」不拦：账单删掉；后来只改了它格子的那条随之记成撤销（同逐条倒着撤），52 屏那一行标「已撤销」。
    @Test func undoingAnAddedBillAfterAnEditDeletesItAndRetiresTheEdit() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        let add = try BillsEngine.add(name: "视频会员", amount: 9.99, currency: "GBP", day: 6, shop: "Subs", context: w.ctx)
        let bill = try #require(w.templates.first)
        let id = bill.id
        let edit = try BillsEngine.update(bill, note: "W4 家庭版", context: w.ctx)
        #expect(HistoryEngine.undoVerdict(add, context: w.ctx) == .clean)
        try HistoryEngine.undo(add, context: w.ctx)
        #expect(BillsEngine.bill(id: id, context: w.ctx) == nil)
        #expect(edit.undoneAt != nil)
        let row = HistoryModel.row(edit, now: MockupFixture.now, lang: "zh-Hans", undoable: HistoryEngine.canUndo(edit, context: w.ctx))
        #expect(row.trailing == .undone)
    }

    /// 撤「加了固定账单」，而它已经自动打过一张：照删账单的口径，账单删掉、已打的那张留着（打它的那条回执不随之撤）。
    @Test func undoingAnAddedBillAfterItAutoPostedKeepsThePrintedReceipt() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let savedRun = StreetSettings.lastBillsRunAt
        defer { StreetSettings.lastBillsRunAt = savedRun }
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        let add = try BillsEngine.add(name: "视频会员", amount: 9.99, currency: "GBP", day: 6, shop: "Subs",
                                      context: w.ctx, now: e5Date(2026, 10, 1, 9, 0))
        let id = try #require(w.templates.first).id
        let auto = try #require(try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 10, 7, 9, 0)).first)
        try HistoryEngine.undo(add, context: w.ctx)
        #expect(BillsEngine.bill(id: id, context: w.ctx) == nil)
        #expect(w.transactions.filter { $0.billID == id }.count == 1)
        #expect(auto.undoneAt == nil)
    }

    /// 别的账单 / 别的店上的改动不相干：照旧能撤。
    @Test func changesToOtherObjectsDoNotBlock() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let rent = try W4UndoKit.bill(MockupFixture.IDs.billRent, w.ctx)
        let netflix = try W4UndoKit.bill(MockupFixture.IDs.billNetflix, w.ctx)
        let edit = try BillsEngine.update(rent, amount: 1250, context: w.ctx)
        _ = try BillsEngine.update(netflix, note: "W4 别的", context: w.ctx)
        let food = try w.shop("Food")
        let limit = try ShopsEngine.setLimit(food, amount: 400, context: w.ctx)
        _ = try ShopsEngine.setLimit(try w.shop("Grocery"), amount: 200, context: w.ctx)
        #expect(HistoryEngine.undoVerdict(edit, context: w.ctx) == .clean)
        #expect(HistoryEngine.undoVerdict(limit, context: w.ctx) == .clean)
        try HistoryEngine.undo(edit, context: w.ctx)
        try HistoryEngine.undo(limit, context: w.ctx)
        #expect(rent.amount == 1200)
        #expect(food.monthlyLimit == nil)
    }
}

// MARK: - 入口：回执页与 propose_undo 走同一个判定

@Suite(.v7Serial) @MainActor
struct AIW4UndoEntryTests {

    /// 例子 ② 的世界：夹具 11.22 那条「改额度 咖啡铺 £100 → £120」，之后在 34 关掉了咖啡铺。
    private func closedCoffee(_ w: B4World) throws -> (limit: ChangeRecord, close: ChangeRecord) {
        let limit = try #require(HistoryEngine.visible(limit: 0, context: w.context).first { $0.titleZh == "改额度 咖啡铺 £100 → £120" })
        let close = try ShopsEngine.closeShop(try W4UndoKit.shop("coffee", w.context),
                                              redirectRulesTo: try W4UndoKit.shop("eat", w.context), context: w.context)
        return (limit, close)
    }

    /// 回执页（52）：那一行不画「撤销」；真按下去（页面没刷新的那一瞬）抛同一句，页面上的橙字就是那一句。
    @Test func theHistoryPageShowsNoUndoAndSaysTheSameSentence() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let (limit, _) = try closedCoffee(w)
        let refusal = try #require(HistoryEngine.undoRefusal(limit, context: w.context))
        let verdicts = HistoryEngine.undoVerdicts([limit], context: w.context)
        #expect(verdicts[limit.id]?.isClean == false)
        let row = HistoryModel.row(limit, now: w.now, lang: "zh-Hans", undoable: verdicts[limit.id]?.isClean)
        #expect(row.trailing == .none)
        let before = W4UndoKit.ledger(w.context)
        do {
            try HistoryModel.undoFromHistory(limit, context: w.context)
            Issue.record("回执页撤成了：应当拒绝")
        } catch {
            #expect((error as? HistoryEngine.UndoError) == .conflict(zh: refusal.zh, en: refusal.en))
            #expect(KeeperHistoryCopy.undoFailure(error) == refusal.text())
        }
        #expect(W4UndoKit.ledger(w.context) == before)
        #expect(try W4UndoKit.shop("coffee", w.context).isClosed)
    }

    /// propose_undo：摆卡之前就回 `conflict` + 同一句，压过它的那条（关店）放进 candidates；一张卡都不摆、库一字不变。
    @Test func proposeUndoSaysTheSameSentenceAndOffersTheLaterOne() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let (limit, close) = try closedCoffee(w)
        let refusal = try #require(HistoryEngine.undoRefusal(limit, context: w.context))
        let before = W4UndoKit.ledger(w.context)
        let result = await ProposeUndoTool().call(["target": .string(AssistantRecordRef.short(limit.id))], w.ctx())
        guard case .failed(let error) = result else {
            Issue.record("应当回 conflict，实际：\(result)")
            return
        }
        #expect(error.code == .conflict)
        #expect(error.message == refusal.text("zh-Hans"))
        #expect(error.message == "这家店之后又被改过（「关店 咖啡铺」），先撤那一条。")
        #expect(error.candidates.first?["record_id"]?.stringValue == AssistantRecordRef.short(close.id))
        #expect(w.services.previews.pendingIDs.isEmpty)
        #expect(W4UndoKit.ledger(w.context) == before)
    }

    /// 聊天里回执卡上的「撤销」（`AssistantPreviewStore.undoStub`）：钮不画；真按下去一行不写，那一轮添一行〔没办成〕+ 同一句。
    @Test func theChatStubUndoIsRefusedWithTheSameSentence() throws {
        let w = try AIR1World()
        let limit = try #require(HistoryEngine.visible(limit: 0, context: w.context).first { $0.titleZh == "改额度 咖啡铺 £100 → £120" })
        _ = try ShopsEngine.closeShop(try W4UndoKit.shop("coffee", w.context),
                                      redirectRulesTo: try W4UndoKit.shop("eat", w.context), context: w.context)
        let refusal = try #require(HistoryEngine.undoRefusal(limit, context: w.context))
        #expect(KeeperStubCopy.undoState(recordID: limit.id, context: w.context, previews: w.previews) == .none)
        let turn = w.chat.begin(said: "撤销那条额度", at: w.clock.now, scrollsIntoView: false)
        let before = W4UndoKit.ledger(w.context)
        let result = try #require(w.previews.undoStub(limit.id, context: w.context, chat: w.chat))
        #expect(result.undone.isEmpty)
        #expect(result.left == [limit.id])
        // 这条回执不是经预览办成的 ⇒ 话用 App 的语言（`undoStub` 的口径：有预览跟那张卡、没有跟 `AppLanguage.current`）。
        let lang = AppLanguage.current
        #expect(result.reason == refusal.text(lang))
        #expect(W4UndoKit.ledger(w.context) == before)
        let said = try #require(FXEUndoKit.stubs(turn).last)
        #expect(said.style == .fail)
        #expect(said.sub == refusal.text(lang))
    }

    /// 同一条的「先红」那一半：空库里带 `dry_run` —— 改前参数被静默忽略、接着去找「最新一条」，回的是 `not_found`；
    /// 改后先过门，回 `invalid`（有库的世界里改前会直接摆出真的撤销卡、等用户按，见下一条）。
    @Test func proposeUndoChecksParametersBeforeLookingForARecord() async throws {
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        let services = AssistantServices(handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        let ctx = AssistantToolContext(modelContext: context, now: MockupFixture.now, lang: "zh-Hans", services: services)
        let result = await ProposeUndoTool().call(["dry_run": true], ctx)
        #expect(result.error?.code == .invalid)
        #expect(result.error?.message.contains("dry_run") == true)
        #expect(services.previews.pendingIDs.isEmpty)
    }

    /// 清单 D1 的 propose_undo 那半句：定义之外的参数（`dry_run` 之类）照读取工具那道门回 `invalid`，不摆真的撤销卡。
    @Test func proposeUndoRejectsParametersOutsideItsDefinition() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let before = W4UndoKit.ledger(w.context)
        let inputs: [AssistantJSON] = [["dry_run": true], ["target": "last", "dry_run": true], ["receipt": "abcd1234", "force": true]]
        for input in inputs {
            let direct = await ProposeUndoTool().call(input, w.ctx())
            let gate = try #require(AssistantReadGate.check(input, against: .proposeUndo, lang: "zh-Hans"))
            #expect(direct.error?.code == .invalid, "\(input.rendered())")
            #expect(direct.error?.message == gate.message, "\(input.rendered())")
            // 走注册表那个口子（工具循环用的）也一样。
            let viaRegistry = await AssistantToolRegistry.standard().call(name: "propose_undo", input: input, ctx: w.ctx())
            #expect(viaRegistry.error?.code == .invalid, "\(input.rendered())")
        }
        let dry = await ProposeUndoTool().call(["dry_run": true], w.ctx())
        #expect(dry.error?.message.contains("dry_run") == true)
        #expect(w.services.previews.pendingIDs.isEmpty)
        #expect(W4UndoKit.ledger(w.context) == before)
    }
}

// MARK: - 确认小票：列出会被带回去的那几格（排法照稿图 171 · UI-SPEC §3.23）

@Suite(.v7Serial) @MainActor
struct AIW4UndoCardTests {

    private let undoLine = "这次撤销 | 也记一条回执 · 它自己不能再撤"
    private let undoLineEn = "This undo | logged too · can't be undone"        // 英文照 11-13 同步的稿图（i18n-en-4.js）

    /// 只带回一格：照 91「会回到 · <撤了之后>」，那段荧光黄。
    @Test func aSingleFieldUsesGoesBackTo() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let limit = try #require(HistoryEngine.visible(limit: 0, context: w.context).first { $0.titleZh == "改额度 咖啡铺 £100 → £120" })
        let zh = AssistantUndoPlan.make(limit, ctx: w.ctx())
        #expect(W4UndoKit.lines(zh) == ["会回到 | £100", undoLine])
        #expect(zh.lines.first?.emphasis == "£100")
        #expect(W4UndoKit.lines(AssistantUndoPlan.make(limit, ctx: w.ctx(lang: "en"))) == ["Goes back to | £100", undoLineEn])

        let stop = try BillsEngine.stop(try W4UndoKit.bill(MockupFixture.IDs.billRent, w.context), context: w.context)
        #expect(W4UndoKit.lines(AssistantUndoPlan.make(stop, ctx: w.ctx())) == ["会回到 | 在跑", undoLine])
        #expect(W4UndoKit.lines(AssistantUndoPlan.make(stop, ctx: w.ctx(lang: "en"))).first == "Goes back to | running")
    }

    /// 稿图 171 第一张：一条回执里改了金额和备注（`BillsEngine.update` 一次给两格）→「金额回到 £1,250 → £1,200」「备注回到「涨价了」→ 房东」，
    /// 撤了之后那段荧光黄；标题下面那行：不是今天的回执印日子、「我做的」。
    @Test func severalFieldsOneLineEachLikeMockup171() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let savedClock = StreetClock.now                           // 「今天」按 `StreetClock` 比；钉到稿图那天（11.24），免得真日子撞上 11.22
        StreetClock.now = { MockupFixture.now }
        defer { StreetClock.now = savedClock }
        let rent = try W4UndoKit.bill(MockupFixture.IDs.billRent, w.context)
        rent.note = "房东"
        let edit = try BillsEngine.update(rent, amount: 1250, note: "涨价了", context: w.context, now: w.now)
        edit.at = MockupFixture.date(2026, 11, 22, 10, 0)
        let card = AssistantUndoPlan.make(edit, ctx: w.ctx())
        #expect(W4UndoKit.lines(card) == ["金额回到 | £1,250 → £1,200", "备注回到 | 「涨价了」→ 房东", undoLine])
        #expect(card.lines.map(\.emphasis) == ["£1,200", "房东", nil])
        #expect(card.said == "11.22 那条回执 · 我做的")
        rent.note = "landlord"
        let en = try BillsEngine.update(rent, note: "price went up", context: w.context, now: w.now)
        let enCard = AssistantUndoPlan.make(en, ctx: w.ctx(lang: "en"))
        #expect(W4UndoKit.lines(enCard).first == "Goes back to | \"landlord\"")      // 只带回备注一格：照 91 带引号
        let both = AssistantUndoPlan.make(edit, ctx: w.ctx(lang: "en"))
        #expect(W4UndoKit.lines(both).first == "Amount back to | £1,250 → £1,200")
    }

    /// 自由文字长了不涂荧光黄（荧光黄那段不折行，会顶出卡外 —— 英文实拍撞到过），值照常折行。
    @Test func longFreeTextIsNotHighlighted() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let rent = try W4UndoKit.bill(MockupFixture.IDs.billRent, w.context)
        let edit = try BillsEngine.update(rent, amount: 1250, note: "new landlord", context: w.context, now: w.now)
        let en = AssistantUndoPlan.make(edit, ctx: w.ctx(lang: "en"))
        let note = try #require(en.lines.first { $0.label == "Note back to" })
        #expect(note.value == "\"new landlord\" → 房东 · 自动缴")
        #expect(note.emphasis == nil)
        #expect(AssistantUndoFieldLines.width("「涨价了」") + AssistantUndoFieldLines.width("房东") == 14)
    }

    /// 改日子：「16 号 → 6 号」里荧光黄落在后面那个「6 号」上（前面那段含着它，垫了 U+2060）；下一张跟着回去。
    @Test func dayChangeKeepsTheHighlightOnTheBackValue() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let rent = try W4UndoKit.bill(MockupFixture.IDs.billRent, w.context)
        let edit = try BillsEngine.update(rent, day: 16, context: w.context, now: w.now)
        let card = AssistantUndoPlan.make(edit, ctx: w.ctx())
        #expect(W4UndoKit.lines(card) == ["日期回到 | 16 号 → \u{2060}6 号", "下一张回到 | 12.16 → 12.06", undoLine])
        let day = try #require(card.lines.first)
        let hit = try #require(day.emphasis.flatMap { day.value.range(of: $0) })
        let arrow = try #require(day.value.range(of: "→"))
        #expect(hit.lowerBound > arrow.lowerBound)
    }

    /// 打了一张「先问我」的账单（50，不是自动打的）：「会回到」照旧是那张小票删掉，下面一行下一张回到哪天（卡上已经有「会回到」，所以照样写「下一张回到」）。
    @Test func postedBillUndoAlsoShowsTheNextDate() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let power = try W4UndoKit.bill(MockupFixture.IDs.billElectricity, w.context)
        let post = try BillsEngine.post(power, amount: 60, context: w.context, now: w.now)
        let card = AssistantUndoPlan.make(post, ctx: w.ctx())
        #expect(card.lines.first?.label == "会回到")
        #expect(card.lines.first?.value.hasSuffix("这张删掉") == true)
        #expect(Array(W4UndoKit.lines(card).dropFirst()) == ["下一张回到 | 01.24 → 12.24", undoLine])
    }

    /// 34 关店（额度作废、规则改指吃饭铺）：招牌、额度各一行，三条规则并成一行。
    @Test func closeShopUndoListsSignLimitAndRules() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let close = try ShopsEngine.closeShop(try W4UndoKit.shop("coffee", w.context),
                                              redirectRulesTo: try W4UndoKit.shop("eat", w.context), context: w.context)
        let card = AssistantUndoPlan.make(close, ctx: w.ctx())
        #expect(W4UndoKit.lines(card) == ["招牌回到 | 收起来 → 挂出来", "额度回到 | 没有 → £120", "规则 | 3 条也退回去", undoLine])
        #expect(W4UndoKit.lines(AssistantUndoPlan.make(close, ctx: w.ctx(lang: "en")))
                == ["Sign back to | down → up", "Limit back to | none → £120", "Rules | 3 go back too", undoLineEn])
    }

    @Test func reorderUndoSaysTheOrderOnce() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let reorder = try ShopsEngine.reorder(ShopsEngine.openShops(context: w.context).reversed().map(\.shopID), context: w.context)
        #expect(W4UndoKit.lines(AssistantUndoPlan.make(reorder, ctx: w.ctx())) == ["顺序 | 街上回到原来的顺序", undoLine])
    }

    /// 改名：只带回店名一格（规则、账单跟着改回旧名的那几样不列）→「会回到 · 房子」。
    @Test func renameUndoSaysTheNameOnly() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let rename = try ShopsEngine.rename(try W4UndoKit.shop("home", w.context), to: "家", context: w.context)
        #expect(W4UndoKit.lines(AssistantUndoPlan.make(rename, ctx: w.ctx())) == ["会回到 | 房子", undoLine])
        #expect(W4UndoKit.lines(AssistantUndoPlan.make(rename, ctx: w.ctx(lang: "en"))).first == "Goes back to | Home")
    }

    /// 撤「新加」= 那一样删掉、撤「删了」= 放回来：各一行「会回到」。
    @Test func addAndDeleteUndoSayRemovedOrBack() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let addBill = try BillsEngine.add(name: "视频会员", amount: 9.99, currency: "GBP", day: 6, shop: "Subs", context: w.context, now: w.now)
        #expect(W4UndoKit.lines(AssistantUndoPlan.make(addBill, ctx: w.ctx())) == ["会回到 | 「视频会员」这条固定账单删掉", undoLine])
        #expect(W4UndoKit.lines(AssistantUndoPlan.make(addBill, ctx: w.ctx(lang: "en"))).first
                == "Goes back to | the \"视频会员\" fixed bill is removed")

        let deleteBill = try BillsEngine.delete(try W4UndoKit.bill(MockupFixture.IDs.billRent, w.context), context: w.context)
        #expect(W4UndoKit.lines(AssistantUndoPlan.make(deleteBill, ctx: w.ctx())) == ["会回到 | 房租 £1,200 放回来", undoLine])

        let addGoal = try VaultEngine.addGoal(name: "换新电脑", target: 1500, currency: "GBP", context: w.context, now: w.now)
        #expect(W4UndoKit.lines(AssistantUndoPlan.make(addGoal, ctx: w.ctx())).first == "会回到 | 「换新电脑」这个目标删掉")

        let addRule = try RulesEngine.set(merchant: "楼下面包房", shopName: "Food", userDefined: true, moveHistory: false, context: w.context)
        #expect(W4UndoKit.lines(AssistantUndoPlan.make(addRule, ctx: w.ctx())).first == "会回到 | 「楼下面包房」这条规则删掉")
    }

    @Test func goalAndRuleEditsListTheirFields() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let japan = try #require(VaultEngine.goal(id: MockupFixture.IDs.goalJapan, context: w.context))
        let edit = try VaultEngine.editGoal(japan, name: japan.name, target: 1500, deadline: japan.deadline, autoSaveAmount: nil,
                                            context: w.context, now: w.now)
        #expect(W4UndoKit.lines(AssistantUndoPlan.make(edit, ctx: w.ctx())) == ["要存回到 | £1,500 → £1,200", "自动存回到 | 不存 → £300", undoLine])

        let pret = try RulesEngine.set(merchant: "Pret", shopName: "Food", userDefined: true, moveHistory: false, context: w.context)
        #expect(W4UndoKit.lines(AssistantUndoPlan.make(pret, ctx: w.ctx())) == ["会回到 | 咖啡", undoLine])
    }

    /// 标题下面那行灰字（171）：今天的回执印时刻、别的日子印日子；我做的 / 掌柜做的 / 自动的。
    @Test func saidLinePrintsTimeTodayAndDateOtherwise() {
        let now = MockupFixture.date(2026, 11, 24, 15, 10)
        typealias F = AssistantUndoFieldCopy
        #expect(F.said(at: MockupFixture.date(2026, 11, 24, 14, 5), actor: .keeper, now: now, "zh-Hans") == "14:05 那条回执 · 掌柜做的")
        #expect(F.said(at: MockupFixture.date(2026, 11, 22, 10, 0), actor: .me, now: now, "zh-Hans") == "11.22 那条回执 · 我做的")
        #expect(F.said(at: MockupFixture.date(2026, 11, 6, 6, 5), actor: .auto, now: now, "zh-Hans") == "11.06 那条回执 · 自动的")
        #expect(F.said(at: MockupFixture.date(2026, 11, 22, 10, 0), actor: .me, now: now, "en") == "the 11.22 history item · by me")
        #expect(F.said(at: MockupFixture.date(2026, 11, 6, 6, 5), actor: .auto, now: now, "en") == "the 11.06 history item · automatic")
    }

    /// 端侧掌柜那条路的撤销卡（`KeeperCopy.undoProposal`）：「那条回执」那一行谁做的，叫法同 171 / 52 屏 —— 掌柜做的 / 我做的 / 自动的。
    @Test func onDeviceUndoCardUsesTheSameWhoWords() {
        let now = MockupFixture.date(2026, 11, 24, 15, 10)
        let at = MockupFixture.date(2026, 11, 24, 14, 5)
        func who(_ actor: ChangeActor?, _ lang: String) -> String? {
            KeeperCopy.undoProposal(title: ("改金额 星巴克", "Amount: Starbucks"), at: at, actor: actor, now: now, lang).lines.first?.value
        }
        #expect(who(.keeper, "zh-Hans") == "14:05 · 掌柜做的")
        #expect(who(.me, "zh-Hans") == "14:05 · 我做的")
        #expect(who(.auto, "zh-Hans") == "14:05 · 自动的")
        #expect(who(.keeper, "en") == "14:05 · by the Keeper")
        #expect(who(.me, "en") == "14:05 · by me")
        #expect(who(.auto, "en") == "14:05 · automatic")
        // 没记是谁做的（老回执）：印「我做的」。
        #expect(who(nil, "zh-Hans") == "14:05 · 我做的")
        // 「这次撤销」那一行同云端那张卡（稿图 91 / 171；英文照 i18n-en-4.js）。
        func thisUndo(_ lang: String) -> String? {
            KeeperCopy.undoProposal(title: ("改金额 星巴克", "Amount: Starbucks"), at: at, actor: .me, now: now, lang).lines.last?.value
        }
        #expect(thisUndo("zh-Hans") == "也记一条回执 · 它自己不能再撤")
        #expect(thisUndo("en") == "logged too · can't be undone")
    }

    /// 小票那一类不受影响：载荷里没有这四类的 op，新添的那几行是空的（卡和改前逐字相同，见 C1 / FX-C 的卡片测试）。
    @Test func receiptRecordsGetNoNewLines() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let tx = try #require(w.transactions.first { $0.id == MockupFixture.IDs.yesterdayAmazon })
        let edit = try #require(try ReceiptWriter.editAmount(tx, to: 5.9, context: w.context))
        let out = AssistantUndoFieldLines.make(edit.undoPlan?.ops ?? [], context: w.context, lang: "zh-Hans")
        #expect(out == AssistantUndoFieldLines.Output())
        let card = AssistantUndoPlan.make(edit, ctx: w.ctx())
        #expect(card.lines.first?.label == "会回到")
        #expect(card.lines.last.map { "\($0.label) | \($0.value)" } == undoLine)
    }
}
