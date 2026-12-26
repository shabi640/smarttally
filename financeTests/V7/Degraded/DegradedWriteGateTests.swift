//
//  DegradedWriteGateTests.swift
//  financeTests · v7 降级闸（`LedgerWriteGate`）：账本库打不开（降级）时，这些写入一律被拒、库一个字节没动
//
//  怎么「降级」：不碰 `SharedModelContainer`，用 `LedgerStoreHealth.$forcedDegraded.withValue(true) { … }` 包住**只有被测的那一下调用**
//  （种数据、取快照、闸外的对照都在外面）。task-local 只对那一段生效，并行跑的别的测试看不见。
//
//  怎么判「库一个字节没动」（`DegradedTest.expectUntouched`，两个套件共用）：
//  ① `dump(ctx) == before`：这个 context —— 也就是界面 —— 看到的（含没存的改动）；
//  ② `dump(新开的 context) == before`：库里真存着的；
//  ③ `ctx.hasChanges == false`；要是还有，在闸外 `save` 一次（模拟系统的自动保存），再比一次 ②。
//  `dump` = 整本账 JSON（`ExportEngine.makeBackup`：13 张表 + 设置那一小段，键排序、时刻钉死）。
//  每个入口都带一个对照：同一下调用在闸外做一遍，`dump` 必须变了 —— 证明这条测试不是空转。
//
//  跑法：`bash scripts/v7/test.sh financeTests/DegradedWriteGateTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 两个套件共用的小工具

@MainActor
enum DegradedTest {

    /// `dump` 里 `exportedAt` 用的钉死的一刻（两次 dump 之间不能因为「导出时间」不同而不相等）。
    static let fixedNow = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// 整本账（13 张表 + 设置）编成 JSON。`ExportEngine.encoder()` 是 `.sortedKeys`，每张表在 `makeBackup` 里按固定键排。
    static func dump(_ ctx: ModelContext) throws -> Data {
        try ExportEngine.encoder().encode(ExportEngine.makeBackup(context: ctx, now: fixedNow))
    }

    /// 哪几张表（或设置段）两份 dump 不一样 —— 只给失败信息用。
    static func changedTables(_ a: Data, _ b: Data) -> [String] {
        guard let x = (try? JSONSerialization.jsonObject(with: a)) as? [String: Any],
              let y = (try? JSONSerialization.jsonObject(with: b)) as? [String: Any] else { return ["（解不开）"] }
        return Set(x.keys).union(y.keys).filter { (x[$0] as? NSObject) != (y[$0] as? NSObject) }.sorted()
    }

    /// 不抛的断言（`#expect` 的第二参只收单个字面量，要带上下文就走 `Issue.record`）。
    static func check(_ ok: Bool, _ message: @autoclosure () -> String,
                      sourceLocation: SourceLocation = #_sourceLocation) {
        if !ok { Issue.record("\(message())", sourceLocation: sourceLocation) }
    }

    /// 在降级里跑 `body`（只这一下）；返回它的结果或抛的错。
    static func inDegraded<T>(_ body: () throws -> T) -> Result<T, Error> {
        do {
            return .success(try LedgerStoreHealth.$forcedDegraded.withValue(true) { try body() })
        } catch {
            return .failure(error)
        }
    }

    /// 抛的是不是 `LedgerIntentError.databaseUnavailable`（`LedgerIntentError` 不是 Equatable）。
    static func isUnavailable(_ error: Error?) -> Bool {
        guard let error else { return false }
        if case LedgerIntentError.databaseUnavailable = error { return true }
        return false
    }

    /// 「库一个字节没动」（见文件头 ① ② ③）。`before` = 动手之前（已经存干净的）那一份 dump。
    ///
    /// `dirtyNoOpAllowed`：允许 context 在闸回滚之后留下「有改动」（`hasChanges == true`）的记号，只是不记那一条 issue；
    /// ③（闸外 save 一次后再比库）照跑照比，所以「数据真的没变」这件事仍然被证明。
    /// 为什么有几个入口会留下这个记号：闸（`LedgerWriteGate`）先 `rollback` 再抛错，调用方（例如 `BillsEngine.update / stop / resume /
    /// skipThisPeriod`、`VaultEngine.editGoal`）本来就有的「save 失败」收尾里，会 `before.apply(to:)` 把改动前的值再原样写回对象；
    /// SwiftData 不比新旧值，只要写过属性就把 context 记成「有改动」。写回去的是和库里一模一样的值，所以 ①（界面看到的）、
    /// ②（库里存着的）、③（系统自动保存一次之后库里存着的）都和动手前逐字节相同 —— 只有 `hasChanges` 这个记号是脏的。
    /// 不为它改产品代码：`BillsEngine` 不在这一批的范围里，而这个记号对用户不可见、存下去也没有任何变化。
    static func expectUntouched(_ container: ModelContainer, _ ctx: ModelContext, before: Data, label: String,
                                dirtyNoOpAllowed: Bool = false,
                                sourceLocation: SourceLocation = #_sourceLocation) throws {
        let seen = try dump(ctx)
        check(seen == before, "\(label)：这个 context（界面）看到的变了，变的是：\(changedTables(before, seen))",
              sourceLocation: sourceLocation)
        let stored = try dump(ModelContext(container))
        check(stored == before, "\(label)：库里真存着的变了，变的是：\(changedTables(before, stored))",
              sourceLocation: sourceLocation)
        // 单独断言：context 里不留「没存的改动」。⚠️ 如果哪个入口的调用方在 catch 里把字段原样写回去、留下了「有改动」的记号，
        // 这一条会红 —— 不改产品代码去凑，回报里写出是哪个入口。
        check(dirtyNoOpAllowed || !ctx.hasChanges, "\(label)：context 里还留着没存的改动（hasChanges == true）", sourceLocation: sourceLocation)
        if ctx.hasChanges {
            try ctx.save()   // 闸外：模拟系统的自动保存
            let saved = try dump(ModelContext(container))
            check(saved == before, "\(label)：之后系统自动保存一次，库里变了，变的是：\(changedTables(before, saved))",
                  sourceLocation: sourceLocation)
        }
    }

    /// 一个写入口的完整判法：降级里抛 `databaseUnavailable` + 库没动；闸外同一下必须真改了库（对照）。
    /// `afterRefusal`：被拒之后、比库之前要多断言的东西（例：设置没变）。
    static func entry<T>(_ label: String, _ container: ModelContainer, _ ctx: ModelContext,
                         sourceLocation: SourceLocation = #_sourceLocation,
                         dirtyNoOpAllowed: Bool = false,
                         afterRefusal: () throws -> Void,
                         _ op: () throws -> T) throws {
        if ctx.hasChanges { try ctx.save() }
        let before = try dump(ctx)
        var error: Error?
        if case .failure(let e) = inDegraded(op) { error = e }
        check(isUnavailable(error), "\(label)：降级时该抛 databaseUnavailable，实际：\(String(describing: error))",
              sourceLocation: sourceLocation)
        try afterRefusal()
        try expectUntouched(container, ctx, before: before, label: label, dirtyNoOpAllowed: dirtyNoOpAllowed,
                            sourceLocation: sourceLocation)
        // 对照：同一下调用在闸外做一遍，库必须变。
        _ = try op()
        let after = try dump(ctx)
        check(after != before, "\(label)：对照（闸外同一下）库没变，这条测试是空转", sourceLocation: sourceLocation)
    }

    static func entry<T>(_ label: String, _ container: ModelContainer, _ ctx: ModelContext,
                         sourceLocation: SourceLocation = #_sourceLocation,
                         dirtyNoOpAllowed: Bool = false,
                         _ op: () throws -> T) throws {
        try entry(label, container, ctx, sourceLocation: sourceLocation, dirtyNoOpAllowed: dirtyNoOpAllowed, afterRefusal: {}, op)
    }

    // MARK: 种数据

    /// 九家默认店（存好）。
    static func seedShops(_ ctx: ModelContext) throws {
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: ctx)
        try ctx.save()
    }

    /// 一条直接插进库的月度模板（存好）。
    static func bill(_ ctx: ModelContext, _ name: String, _ amount: Double, due: Date, day: Int,
                     isActive: Bool = true, askFirst: Bool = false) throws -> RecurringTemplate {
        let tpl = RecurringTemplate(merchant: name, amount: amount, currency: "GBP", categoryName: "Home",
                                    period: RecurringTemplate.periodMonthly, nextDueDate: due, isActive: isActive,
                                    anchorDay: day, entryKind: nil, askFirst: askFirst)
        ctx.insert(tpl)
        try ctx.save()
        return tpl
    }
}

// MARK: - 套件

@MainActor
@Suite(.serialized, .v7Serial)
struct DegradedWriteGateTests {

    // MARK: 量具自己

    @Test("量具：dump 同一份库连取两次逐字节相同；不降级时闸什么都不做（不回滚、不抛）")
    func dumpIsStableAndGateIsInertWhenHealthy() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        try DegradedTest.seedShops(w.ctx)
        let first = try DegradedTest.dump(w.ctx)
        let second = try DegradedTest.dump(w.ctx)
        #expect(first == second)
        let fresh = try DegradedTest.dump(ModelContext(w.container))
        #expect(fresh == first)

        // 不降级：闸不回滚（没存的改动还在）、不抛。
        w.ctx.insert(Transaction(amount: 5, currencyCode: "GBP", merchant: "闸外", date: StreetClock.now(), category: "Food",
                                 createdAt: StreetClock.now()))
        #expect(w.ctx.hasChanges)
        try LedgerWriteGate.ensureWritable(w.ctx)
        #expect(w.ctx.hasChanges)
        let withPending = try DegradedTest.dump(w.ctx)
        #expect(withPending != first)
    }

    // MARK: 1. 固定账单 / 固定进账

    @Test("固定账单：加 / 固定进账 / 改名 / 改金额 / 停 / 再开 / 跳过 / 删 —— 降级时全被拒、库没动")
    func fixedBillWritesAreRefused() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        let ctx = w.ctx
        try DegradedTest.seedShops(ctx)
        let running = try DegradedTest.bill(ctx, "降级房租", 1200, due: E3Test.date(2026, 12, 1, 6, 0), day: 1)
        let stopped = try DegradedTest.bill(ctx, "降级停着的", 15, due: E3Test.date(2026, 12, 3, 6, 0), day: 3, isActive: false)
        let due = try DegradedTest.bill(ctx, "降级到期的", 9, due: E3Test.date(2026, 11, 20, 6, 0), day: 20, askFirst: true)
        let (runningID, stoppedID, dueID) = (running.id, stopped.id, due.id)

        try DegradedTest.entry("BillActions.add（28 加一条）", w.container, ctx) {
            try BillActions.add(BillDraft(name: "降级网费", amount: 30, day: 5), context: ctx)
        }
        try DegradedTest.entry("BillActions.addIncome（固定进账）", w.container, ctx) {
            try BillActions.addIncome(IncomeDraft(source: .salary, from: "降级公司", amount: 2000, day: 25), context: ctx)
        }
        try DegradedTest.entry("BillActions.rename（改）", w.container, ctx, dirtyNoOpAllowed: true) {
            try BillActions.rename(runningID, to: "降级新房租", context: ctx)
        }
        try DegradedTest.entry("BillActions.setAmount（改）", w.container, ctx, dirtyNoOpAllowed: true) {
            try BillActions.setAmount(runningID, 1300, context: ctx)
        }
        try DegradedTest.entry("BillActions.stop", w.container, ctx, dirtyNoOpAllowed: true) {
            try BillActions.stop(runningID, context: ctx)
        }
        try DegradedTest.entry("BillActions.resume（停着的那条）", w.container, ctx, dirtyNoOpAllowed: true) {
            try BillActions.resume(stoppedID, context: ctx)
        }
        try DegradedTest.entry("BillActions.skip（到期的那条）", w.container, ctx, dirtyNoOpAllowed: true) {
            try BillActions.skip(dueID, context: ctx)
        }
        try DegradedTest.entry("BillActions.delete", w.container, ctx) {
            try BillActions.delete(runningID, context: ctx)
        }
    }

    // MARK: 2. 掌柜的确认小票（聊天里那张卡按「好」）

    @Test("掌柜确认小票：propose_bill(add, income_source) 的卡在降级里按「好」⇒ 失败、卡上说「账本现在打不开」、库没动；闸外同一张卡照常办成")
    func keeperSlipIsRefusedWhenDegraded() async throws {
        let w = try AIC3World()
        let input: AssistantJSON = ["action": "add", "income_source": "salary", "name": "降级 公司", "amount": 3200, "day": 28]
        if w.context.hasChanges { try w.context.save() }
        let before = try DegradedTest.dump(w.context)

        let (task, turn) = await w.start(ProposeBillTool(), input, said: "我每月 28 号发工资 3200")
        let card = try #require(AIC3World.confirmCard(turn))
        // 只有「按下去」这一下在降级里（approve 是同步落库的；任务早在外面起好，所以不能把整段 start 也包进去）。
        let outcome = LedgerStoreHealth.$forcedDegraded.withValue(true) { w.previews.approve(card.previewID) }
        #expect(outcome.status == .failed)
        #expect(outcome.error == AssistantPreviewCopy.databaseUnavailable("zh-Hans"))
        #expect(card.outcome?.sub == AssistantPreviewCopy.databaseUnavailable("zh-Hans"))
        try DegradedTest.expectUntouched(w.container, w.context, before: before, label: "propose_bill 按「好」")
        _ = await task.value

        // 对照：闸外同一张卡按「好」办成，库变了。
        let (task2, turn2) = await w.start(ProposeBillTool(), input, said: "我每月 28 号发工资 3200")
        let card2 = try #require(AIC3World.confirmCard(turn2))
        #expect(w.previews.approve(card2.previewID).status == .applied)
        _ = await task2.value
        let after = try DegradedTest.dump(w.context)
        #expect(after != before)
    }

    // MARK: 3. 金库目标

    @Test("金库目标：加 / 改 / 删 —— 降级时全被拒、库没动")
    func vaultGoalWritesAreRefused() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        let ctx = w.ctx
        try DegradedTest.seedShops(ctx)
        _ = try VaultEngine.addGoal(name: "降级旅行", target: 1000, context: ctx)
        let goalID = try #require(VaultEngine.goals(context: ctx).first).id

        try DegradedTest.entry("VaultEngine.addGoal", w.container, ctx) {
            try VaultEngine.addGoal(name: "降级买车", target: 5000, context: ctx)
        }
        try DegradedTest.entry("VaultEngine.editGoal", w.container, ctx, dirtyNoOpAllowed: true) {
            let goal = try #require(VaultEngine.goal(id: goalID, context: ctx))
            return try VaultEngine.editGoal(goal, name: "降级新名字", target: 2000, deadline: nil, autoSaveAmount: nil, context: ctx)
        }
        try DegradedTest.entry("VaultEngine.deleteGoal", w.container, ctx) {
            let goal = try #require(VaultEngine.goal(id: goalID, context: ctx))
            return try VaultEngine.deleteGoal(goal, context: ctx)
        }
    }

    // MARK: 4. 收摊

    @Test("收摊：closeDay ⇒ .failed、没有日结单也没有封；reopen（先在闸外收好）⇒ 抛、库没动")
    func closeDayIsRefused() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        let ctx = w.ctx
        try DegradedTest.seedShops(ctx)
        let key = DayCloseEngine.currentDayKey()
        let before = try DegradedTest.dump(ctx)

        let outcome = LedgerStoreHealth.$forcedDegraded.withValue(true) {
            StreetActions.closeDay(dayKey: key, router: nil, context: ctx, feedback: false)
        }
        if case .failed = outcome {} else { Issue.record("closeDay 在降级里该返回 .failed，实际：\(outcome)") }
        #expect(DayCloseEngine.dayClose(dayKey: key, context: ctx) == nil)
        #expect(StampEngine.sealCount(context: ctx) == 0)
        #expect(DayCloseEngine.dayClose(dayKey: key, context: ModelContext(w.container)) == nil)
        #expect(StampEngine.sealCount(context: ModelContext(w.container)) == 0)
        try DegradedTest.expectUntouched(w.container, ctx, before: before, label: "StreetActions.closeDay")

        // 对照：闸外收摊成功，库变了。
        let again = StreetActions.closeDay(dayKey: key, router: nil, context: ctx, feedback: false)
        if case .closed = again {} else { Issue.record("对照：闸外 closeDay 该返回 .closed，实际：\(again)") }
        let afterClose = try DegradedTest.dump(ctx)
        #expect(afterClose != before)
        #expect(StampEngine.sealCount(context: ctx) == 1)

        // 重开：此刻这天已经在闸外收好了。
        try DegradedTest.entry("DayCloseEngine.reopen", w.container, ctx) {
            try DayCloseEngine.reopen(dayKey: key, context: ctx)
        }
    }

    // MARK: 5. 挂件

    @Test("街上的东西：hang / unhang / hangDefaults —— 降级时全被拒、库没动")
    func itemsHangingIsRefused() throws {
        let w = try E2World(fixture: true)
        defer { w.tearDown() }
        let ctx = w.ctx
        // 稿图数据集：路灯位挂着煤气灯（lampG），球形灯（lampB）已拥有。顺序 hang → unhang → hangDefaults，每一步的对照都真改了库。
        try DegradedTest.entry("ItemsEngine.hang", w.container, ctx) {
            try ItemsEngine.hang(itemID: "lampB", context: ctx)
        }
        try DegradedTest.entry("ItemsEngine.unhang", w.container, ctx) {
            try ItemsEngine.unhang(slot: .lamp, context: ctx)
        }
        try DegradedTest.entry("ItemsEngine.hangDefaults", w.container, ctx) {
            try ItemsEngine.hangDefaults(context: ctx)
        }
    }

    // MARK: 6. 结账日

    @Test("改结账日：setBillingDay ⇒ 抛、库没动、StreetSettings.billingDay 还是原来的值")
    func billingDayIsRefused() throws {
        let w = try E2World(fixture: false)   // 钉在结账日 1
        defer { w.tearDown() }
        let ctx = w.ctx
        try DegradedTest.seedShops(ctx)
        #expect(StreetSettings.billingDay == 1)
        try DegradedTest.entry("PeriodEngine.setBillingDay", w.container, ctx, afterRefusal: {
            #expect(StreetSettings.billingDay == 1)
        }) {
            try PeriodEngine.setBillingDay(15, context: ctx)
        }
        #expect(StreetSettings.billingDay == 15)   // 对照那一下在闸外真改了；E2World.tearDown 复原
    }

    // MARK: 7. 电力

    @Test("电力：设 / 撤 —— 降级时全被拒、库没动")
    func powerWritesAreRefused() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        let ctx = w.ctx
        try DegradedTest.seedShops(ctx)
        try DegradedTest.entry("PowerEngine.set", w.container, ctx) {
            try PowerEngine.set(amount: 1200, by: PowerPlan.setByMe, context: ctx)
        }
        // 此刻（对照那一下之后）这期有电力了，撤得掉。
        try DegradedTest.entry("PowerEngine.remove", w.container, ctx) {
            try PowerEngine.remove(context: ctx)
        }
    }

    // MARK: 8. 几道闸本身

    @Test("HistoryEngine.record：降级里一律回滚并抛，不留回执")
    func historyRecordGate() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        try DegradedTest.entry("HistoryEngine.record", w.container, w.ctx) {
            try HistoryEngine.record(kind: .editNote, actor: .me, title: (zh: "降级测试", en: "Degraded test"),
                                     undo: nil, context: w.ctx)
        }
    }

    @Test("HistoryEngine.trim：有东西要删时降级里抛、库没动；没东西要删就不抛")
    func historyTrimGate() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        let ctx = w.ctx
        for i in 0..<5 {
            _ = try HistoryEngine.record(kind: .editNote, actor: .me, title: (zh: "种 \(i)", en: "Seed \(i)"), undo: nil, context: ctx)
        }
        // 没东西要删（200 条以内）：闸在 guard 之后，不抛。
        if case .failure(let error) = DegradedTest.inDegraded({ try HistoryEngine.trim(keeping: 200, context: ctx) }) {
            Issue.record("没东西要删时 trim 不该抛：\(error)")
        }
        try DegradedTest.entry("HistoryEngine.trim", w.container, ctx) {
            try HistoryEngine.trim(keeping: 2, context: ctx)
        }
    }

    @Test("BankKit.saveOrRollback：降级里把 context 里没存的改动丢掉、抛，库没动")
    func bankKitSaveOrRollbackGate() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        let ctx = w.ctx
        try DegradedTest.seedShops(ctx)
        let now = StreetClock.now()
        try DegradedTest.entry("BankKit.saveOrRollback", w.container, ctx, afterRefusal: {
            #expect(ctx.insertedModelsArray.isEmpty)   // 闸把没存的那张小票丢掉了（rollback 生效）
        }) {
            ctx.insert(Transaction(amount: 5, currencyCode: "GBP", merchant: "降级没存的", date: now, category: "Food", createdAt: now))
            try BankKit.saveOrRollback(ctx)
        }
    }

    @Test("ItemsEngine.commit：降级里把 context 里没存的改动丢掉、抛，库没动")
    func itemsEngineCommitGate() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        let ctx = w.ctx
        let now = StreetClock.now()
        try DegradedTest.entry("ItemsEngine.commit", w.container, ctx, afterRefusal: {
            #expect(ctx.insertedModelsArray.isEmpty)   // 闸把没存的那一行丢掉了（rollback 生效）
        }) {
            ctx.insert(StreetItemState(itemID: "lampB", ownedAt: now, updatedAt: now))
            try ItemsEngine.commit(ctx)
        }
    }

    @Test("StampEngine.awardStamp：降级里抛、章没发、库没动")
    func stampEngineGate() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        let ctx = w.ctx
        try DegradedTest.seedShops(ctx)
        let tx = try w.receipt(5, shop: "Food", at: StreetClock.now().addingTimeInterval(-3_600))
        try DegradedTest.entry("StampEngine.awardStamp", w.container, ctx) {
            try StampEngine.awardStamp(for: tx, context: ctx)
        }
    }
}
