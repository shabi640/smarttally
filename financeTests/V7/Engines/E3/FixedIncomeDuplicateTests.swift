//
//  FixedIncomeDuplicateTests.swift
//  financeTests · v7 固定进账「同一来源、同一天只留一条在跑」的回归测试（第六轮独立复核打出来的三个口子）
//
//  「同一来源、同一天、都在跑」的固定进账只许有一条（不然每月进两次、自动存两次）。判据**只有一个**：
//  `IncomeEngine.runningFixedIncome(source:day:context:)`（停掉的不算 ⇒ 新加的不拦停着的那条）。原先能造出第二条的入口：
//  · W5  45「记一笔进账」开着「每月 N 号重复」（`IncomeEngine.add(repeatMonthly: true)` → `BillsEngine.makeTemplate` 不过判据；
//        掌柜「带去 45」那条路只在出主意那一刻查过，用户在 45 上改了日子之后不再查）；
//  · W6  加了新的之后把停掉的那条「再开」（`BillsEngine.resume` 不查）；
//  · 改日子  `BillsEngine.update(day:)`（35 号弹层）把在跑的一条改到同来源、同一天已有一条在跑的那天。
//  引擎守卫（`BillsEngine.Refusal.duplicateFixedIncome`）管住以上三处 + `BillsEngine.add(income:)`；撞上时在改任何东西之前抛、一个字节不落库、不记回执。
//  W1–W4 是探针里本来就绿的几条（进账档连按两次、掌柜小票与页面互相抢、选「今天」不当天入账），原样收进来当回归。
//  这份文件按界面分段往下加：引擎 → 45「记一笔进账」→ 28 改一条「再开」。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 跑维护会写这两样设置（`BillsEngine.runDue` / `IncomeEngine.applyPayday`）：每条测试前后照原样放回去。
private func fidKeepingSettings(_ body: () throws -> Void) rethrows {
    let run = StreetSettings.lastBillsRunAt, payday = StreetSettings.lastPaydayAt
    defer { StreetSettings.lastBillsRunAt = run; StreetSettings.lastPaydayAt = payday }
    try body()
}

@MainActor
private enum FID {

    /// 这条模板打出来的小票的日子（"11.20" 这种），旧 → 新。
    static func printedDays(_ w: E5World, _ id: UUID) -> [String] {
        let rows: [Transaction] = w.transactions.filter { $0.billID == id }
        return rows.sorted { $0.date < $1.date }.map { STDates.md($0.date) }
    }

    /// 在跑的、某来源、某日号的固定进账（和产品里「撞上」的判据同一个口径，但自己写一份，不借产品的判据）。
    static func running(_ ctx: ModelContext, source: IncomeSource, day: Int) -> [RecurringTemplate] {
        let rows: [RecurringTemplate] = IncomeEngine.fixedIncome(context: ctx)
        return rows.filter { $0.isActive && $0.categoryName == source.rawValue && $0.anchorDay == day }
    }

    /// 某一天（"12.20"）的进账小票。
    static func incomeReceipts(_ w: E5World, on md: String) -> [Transaction] {
        let rows: [Transaction] = w.transactions
        return rows.filter { $0.kind == .income && STDates.md($0.date) == md }
    }

    static func count<T: PersistentModel>(_ ctx: ModelContext, _ type: T.Type) -> Int {
        (try? ctx.fetchCount(FetchDescriptor<T>())) ?? -1
    }

    /// 库里的模板、小票、回执逐字段拼成一串；另开一个新 context 再读一遍（新 context 只认已经存下去的）—— 两份都不变才算「一个字节没写」。
    static func bytes(_ w: E5World) -> String {
        let live = dump(w.ctx)
        let stored = dump(ModelContext(w.container))
        return "live:\n\(live)\nstored:\n\(stored)"
    }

    private static func dump(_ ctx: ModelContext) -> String {
        let tpls = ((try? ctx.fetch(FetchDescriptor<RecurringTemplate>())) ?? []).map {
            "\($0.id)|\($0.merchant)|\($0.amount)|\($0.currency)|\($0.categoryName ?? "-")|\($0.isActive)|\($0.anchorDay)|\($0.nextDueDate.timeIntervalSince1970)|\($0.askFirst)"
        }.sorted()
        let txs = ((try? ctx.fetch(FetchDescriptor<Transaction>())) ?? []).map {
            "\($0.id)|\($0.merchant)|\($0.amount)|\($0.date.timeIntervalSince1970)|\($0.category)"
        }.sorted()
        let records = ((try? ctx.fetch(FetchDescriptor<ChangeRecord>())) ?? []).map {
            "\($0.id)|\($0.kind)|\(String(describing: $0.undoneAt))|\($0.entityIDs)"
        }.sorted()
        let awards = ((try? ctx.fetch(FetchDescriptor<Award>())) ?? []).map { "\($0.id)|\(String(describing: $0.sourceID))" }.sorted()
        return [tpls, txs, records, awards].map { $0.joined(separator: "\n") }.joined(separator: "\n--\n")
    }
}

@Suite(.v7Serial) @MainActor
struct FixedIncomeDuplicateTests {

    // MARK: - W1–W4：本来就绿的几条（回归）

    @Test("W1 进账档「加上」连按两次：第二次抛撞上、只留一条、只记一条回执")
    func w1_addIncomeTwiceIsRefusedTheSecondTime() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let draft = IncomeDraft(source: .salary, from: "FID 公司", amount: 3200, day: 20, currency: "GBP")
        try BillActions.addIncome(draft, context: w.ctx, now: MockupFixture.now)
        #expect(throws: BillActions.Failure.duplicate) {
            try BillActions.addIncome(draft, context: w.ctx, now: MockupFixture.now)
        }
        let running = FID.running(w.ctx, source: .salary, day: 20)
        #expect(running.count == 1, "在跑的、工资、20 号的固定进账有 \(running.count) 条，预期 1")
        let records = FID.count(w.ctx, ChangeRecord.self)
        #expect(records == 1, "回执一共 \(records) 条，预期 1")
        let txs = FID.count(w.ctx, Transaction.self)
        #expect(txs == 0, "小票一共 \(txs) 张，预期 0（只设日程、不记账）")
    }

    @Test("W2 掌柜的确认小票摆着时，用户先在页面上加了同一条 ⇒ 再按小票上的「好」不写第二条")
    func w2_pageAddThenApproveSlipDoesNotWriteASecond() async throws {
        let w = try AIC3World()
        let (task, turn) = await w.start(ProposeBillTool(),
                                         ["action": "add", "income_source": "salary", "name": "FID 公司", "amount": 3200, "day": 27],
                                         said: "我每月 27 号发工资 3200")
        let card = try #require(AIC3World.confirmCard(turn), "前提：摆出了确认小票")
        try BillActions.addIncome(IncomeDraft(source: .salary, from: "FID 公司", amount: 3200, day: 27, currency: "GBP"),
                                  context: w.context)
        w.previews.approve(card.previewID)
        let result = await task.value
        let status = result.c3Value?.c3Status ?? ""
        let message = result.error?.message ?? "-"
        #expect(status != "applied", "用户先在页面上加了同一条、再按小票上的「好」竟然写成了 applied；status = \(status)，error = \(message)")
        let running = FID.running(w.context, source: .salary, day: 27)
        #expect(running.count == 1, "在跑的、工资、27 号的固定进账有 \(running.count) 条，预期 1；（status = \(status)，error = \(message)）")
    }

    @Test("W3 反过来：先按了小票上的「好」，再在页面上加同一条 ⇒ 抛撞上，只留一条")
    func w3_approveSlipThenPageAddIsRefused() async throws {
        let w = try AIC3World()
        let (task, turn) = await w.start(ProposeBillTool(),
                                         ["action": "add", "income_source": "salary", "name": "FID 公司", "amount": 3200, "day": 27],
                                         said: "我每月 27 号发工资 3200")
        let card = try #require(AIC3World.confirmCard(turn), "前提：摆出了确认小票")
        w.previews.approve(card.previewID)
        let result = await task.value
        let status = result.c3Value?.c3Status ?? ""
        let message = result.error?.message ?? "-"
        #expect(status == "applied", "前提：按「好」之后应当 applied；status = \(status)，error = \(message)")
        #expect(throws: BillActions.Failure.duplicate) {
            try BillActions.addIncome(IncomeDraft(source: .salary, from: "FID 公司", amount: 3200, day: 27, currency: "GBP"),
                                      context: w.context)
        }
        let running = FID.running(w.context, source: .salary, day: 27)
        #expect(running.count == 1, "在跑的、工资、27 号的固定进账有 \(running.count) 条，预期 1")
    }

    @Test("W4 进账档日子选今天、来源工资、金库设了自动存：加上之后当天跑维护也不进，金库不动")
    func w4_addIncomeOnTodayDoesNotLogToday() throws {
        let w = try E5World(fixture: true)
        defer { w.tearDown() }
        try fidKeepingSettings {
            let japan = try #require(VaultEngine.goal(id: MockupFixture.IDs.goalJapan, context: w.ctx), "前提：稿图数据集里有日本机票目标")
            let haveBefore = e5Cents(VaultEngine.have(japan, context: w.ctx))
            let txBefore = FID.count(w.ctx, Transaction.self)
            let id = try BillActions.addIncome(IncomeDraft(source: .salary, from: "FID 副业", amount: 500, day: 24, currency: "GBP"),
                                               context: w.ctx, now: MockupFixture.now)
            let txAfterAdd = FID.count(w.ctx, Transaction.self)
            #expect(txAfterAdd == txBefore, "加上之后小票从 \(txBefore) 张变成 \(txAfterAdd) 张（只设日程、不记账）")
            let tpl = try #require(BillsEngine.bill(id: id, context: w.ctx))
            let next = STDates.md(tpl.nextDueDate)
            #expect(next == "12.24", "今天是 24 号，第一张该排到下个月 12.24，实际 \(next)")

            let run1 = try BillsEngine.runDue(context: w.ctx, now: MockupFixture.now)
            let run2 = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 11, 24, 23, 0))
            let hit1 = run1.contains { $0.entityIDs.contains(id) }
            let hit2 = run2.contains { $0.entityIDs.contains(id) }
            #expect(hit1 == false, "09:41 跑维护，回执里有这条新模板（共 \(run1.count) 条回执）")
            #expect(hit2 == false, "23:00 跑维护，回执里有这条新模板（共 \(run2.count) 条回执）")
            let printed = FID.printedDays(w, id)
            #expect(printed.isEmpty, "这条新模板当天就打出了小票：\(printed)")
            let haveAfter = e5Cents(VaultEngine.have(japan, context: w.ctx))
            #expect(haveAfter == haveBefore, "日本机票存着的钱从 \(haveBefore) 分变成 \(haveAfter) 分（自动存不该动）")
        }
    }

    // MARK: - W5：45 的「每月重复」撞上

    @Test("W5 45「记一笔进账」开着「每月重复」撞上同来源同一天在跑的固定进账 ⇒ 抛 duplicateFixedIncome、一个字节不写")
    func w5_incomeSheetRepeatMonthlyCollidesWithRunningFixedIncome() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try fidKeepingSettings {
            try BillsEngine.add(name: "FID 公司", amount: 3200, currency: "GBP", day: 20, shop: nil,
                                income: .salary, context: w.ctx, now: e5Date(2026, 11, 21, 9, 0))
            let before = FID.bytes(w)
            let eventsBefore = w.log.names
            #expect(throws: BillsEngine.Refusal.duplicateFixedIncome) {
                try IncomeEngine.add(source: .salary, amount: 3200, from: "FID 公司", date: e5Date(2026, 11, 20, 9, 0),
                                     repeatMonthly: true, currency: "GBP", context: w.ctx, now: e5Date(2026, 11, 22, 9, 0))
            }
            let running = FID.running(w.ctx, source: .salary, day: 20)
            #expect(running.count == 1, "在跑的、工资、20 号的固定进账有 \(running.count) 条，预期 1")
            #expect(FID.count(w.ctx, RecurringTemplate.self) == 1, "模板共 \(FID.count(w.ctx, RecurringTemplate.self)) 条，预期 1")
            #expect(FID.count(w.ctx, Transaction.self) == 0, "拒了之后小票共 \(FID.count(w.ctx, Transaction.self)) 张，预期 0（先插的那张进账要删掉、自动存没做）")
            #expect(FID.count(w.ctx, ChangeRecord.self) == 1, "回执共 \(FID.count(w.ctx, ChangeRecord.self)) 条，预期 1（只有加固定进账那一条）")
            #expect(FID.bytes(w) == before, "拒了之后库里的东西变了")
            #expect(w.log.names == eventsBefore, "拒了之后还发了事件：\(w.log.names)")
            // 再跑一趟维护：12.20 只进一笔。
            _ = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 12, 21, 9, 0))
            let dec = FID.incomeReceipts(w, on: "12.20")
            #expect(dec.count == 1, "12.20 的进账小票有 \(dec.count) 张，预期 1")
        }
    }

    @Test("W5 对照：同一句不开「每月重复」照常记上（只记一笔、不建模板）；换一个来源（转账）开着重复也能建")
    func w5_withoutRepeatOrWithAnotherSourceIsFine() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try fidKeepingSettings {
            try BillsEngine.add(name: "FID 公司", amount: 3200, currency: "GBP", day: 20, shop: nil,
                                income: .salary, context: w.ctx, now: e5Date(2026, 11, 21, 9, 0))
            try IncomeEngine.add(source: .salary, amount: 3200, from: "FID 公司", date: e5Date(2026, 11, 20, 9, 0),
                                 repeatMonthly: false, currency: "GBP", context: w.ctx, now: e5Date(2026, 11, 22, 9, 0))
            #expect(FID.count(w.ctx, RecurringTemplate.self) == 1)
            #expect(FID.incomeReceipts(w, on: "11.20").count == 1)
            try IncomeEngine.add(source: .transfer, amount: 200, from: "FID 妈妈", date: e5Date(2026, 11, 20, 9, 0),
                                 repeatMonthly: true, currency: "GBP", context: w.ctx, now: e5Date(2026, 11, 22, 9, 0))
            #expect(FID.count(w.ctx, RecurringTemplate.self) == 2)
            #expect(FID.running(w.ctx, source: .transfer, day: 20).count == 1)
            #expect(FID.running(w.ctx, source: .salary, day: 20).count == 1)
        }
    }

    @Test("BillsEngine.add(income:) 直接加撞上 ⇒ 抛 duplicateFixedIncome、一个字节不写；支出账单同一天可以有几条")
    func addIncomeDirectlyCollides() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try BillsEngine.add(name: "FID 公司", amount: 3200, currency: "GBP", day: 20, shop: nil, income: .salary,
                            context: w.ctx, now: e5Date(2026, 11, 1))
        let before = FID.bytes(w)
        #expect(throws: BillsEngine.Refusal.duplicateFixedIncome) {
            try BillsEngine.add(name: "FID 别家", amount: 100, currency: "GBP", day: 20, shop: nil, income: .salary,
                                context: w.ctx, now: e5Date(2026, 11, 1))
        }
        #expect(FID.bytes(w) == before)
        // 支出账单不过这道判据：同一天两条照加。
        try BillsEngine.add(name: "FID 房租", amount: 1200, currency: "GBP", day: 6, shop: nil, context: w.ctx, now: e5Date(2026, 11, 1))
        try BillsEngine.add(name: "FID 宽带", amount: 30, currency: "GBP", day: 6, shop: nil, context: w.ctx, now: e5Date(2026, 11, 1))
        #expect(FID.count(w.ctx, RecurringTemplate.self) == 3)
    }

    // MARK: - W6：再开撞上

    @Test("W6 停掉的那条不拦新加的；加了新的之后「再开」停掉的 ⇒ 抛 duplicateFixedIncome、那条仍停着、一个字节不写")
    func w6_resumingAStoppedFixedIncomeAfterAddingAnotherCollides() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try fidKeepingSettings {
            let added = try BillsEngine.add(name: "FID 公司", amount: 3200, currency: "GBP", day: 20, shop: nil,
                                            income: .salary, context: w.ctx, now: e5Date(2026, 10, 25))
            let a = try #require(added.entityIDs.first.flatMap { BillsEngine.bill(id: $0, context: w.ctx) }, "前提：建出了第一条")
            try BillsEngine.stop(a, context: w.ctx, now: e5Date(2026, 11, 10))
            // 停掉的不拦（设计如此）：加同来源同一天的新一条应当成功。
            try BillActions.addIncome(IncomeDraft(source: .salary, from: "FID 公司", amount: 3200, day: 20, currency: "GBP"),
                                      context: w.ctx, now: e5Date(2026, 11, 10))
            #expect(FID.running(w.ctx, source: .salary, day: 20).count == 1, "前提：新加的那条在跑")
            let before = FID.bytes(w)
            let eventsBefore = w.log.names
            #expect(throws: BillsEngine.Refusal.duplicateFixedIncome) {
                try BillsEngine.resume(a, context: w.ctx, now: e5Date(2026, 11, 10))
            }
            #expect(a.isActive == false, "再开被拒之后那条竟然开了")
            #expect(FID.running(w.ctx, source: .salary, day: 20).count == 1)
            #expect(FID.bytes(w) == before, "再开被拒之后库里的东西变了")
            #expect(w.log.names == eventsBefore, "再开被拒之后还发了事件：\(w.log.names)")
            _ = try BillsEngine.runDue(context: w.ctx, now: e5Date(2026, 12, 21, 9, 0))
            #expect(FID.incomeReceipts(w, on: "12.20").count == 1, "12.20 的进账小票不是 1 张")
        }
    }

    @Test("再开不撞的照常：停着的固定进账、同日没有别的在跑的 ⇒ 再开成功；停着的固定账单（支出）也照常")
    func resumeWithoutClashIsFine() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let incomeID = try #require(try BillsEngine.add(name: "FID 公司", amount: 3200, currency: "GBP", day: 20, shop: nil,
                                                        income: .salary, context: w.ctx, now: e5Date(2026, 10, 25)).entityIDs.first)
        let billID = try #require(try BillsEngine.add(name: "FID 房租", amount: 1200, currency: "GBP", day: 6, shop: nil,
                                                     context: w.ctx, now: e5Date(2026, 10, 25)).entityIDs.first)
        try BillsEngine.add(name: "FID 房租二", amount: 1200, currency: "GBP", day: 6, shop: nil, context: w.ctx, now: e5Date(2026, 10, 25))
        let income = try #require(BillsEngine.bill(id: incomeID, context: w.ctx))
        let bill = try #require(BillsEngine.bill(id: billID, context: w.ctx))
        try BillsEngine.stop(income, context: w.ctx, now: e5Date(2026, 11, 10))
        try BillsEngine.stop(bill, context: w.ctx, now: e5Date(2026, 11, 10))
        try BillsEngine.resume(income, context: w.ctx, now: e5Date(2026, 11, 11))
        try BillsEngine.resume(bill, context: w.ctx, now: e5Date(2026, 11, 11))      // 同一天另有一条在跑的支出账单：不过这道判据
        #expect(income.isActive)
        #expect(bill.isActive)
    }

    // MARK: - 改日子撞上

    @Test("改日子：在跑的工资 15 号改成 20 号、而 20 号已有一条在跑的 ⇒ 抛、那条仍是 15 号、回执数不变；改成 21 号照常")
    func changingTheDayOntoARunningOneIsRefused() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let a = try #require(try BillsEngine.add(name: "FID 公司甲", amount: 3200, currency: "GBP", day: 15, shop: nil,
                                                income: .salary, context: w.ctx, now: e5Date(2026, 11, 1)).entityIDs.first
            .flatMap { BillsEngine.bill(id: $0, context: w.ctx) })
        try BillsEngine.add(name: "FID 公司乙", amount: 3200, currency: "GBP", day: 20, shop: nil,
                            income: .salary, context: w.ctx, now: e5Date(2026, 11, 1))
        let nextBefore = a.nextDueDate
        let before = FID.bytes(w)
        let records = FID.count(w.ctx, ChangeRecord.self)
        let eventsBefore = w.log.names
        #expect(throws: BillsEngine.Refusal.duplicateFixedIncome) {
            try BillsEngine.update(a, day: 20, context: w.ctx, now: e5Date(2026, 11, 2))
        }
        #expect(a.anchorDay == 15, "被拒之后那条的日子变成了 \(a.anchorDay)")
        #expect(a.nextDueDate == nextBefore, "被拒之后下一张的日子变了")
        #expect(FID.count(w.ctx, ChangeRecord.self) == records, "被拒之后回执数变了")
        #expect(FID.bytes(w) == before, "被拒之后库里的东西变了")
        #expect(w.log.names == eventsBefore, "被拒之后还发了事件：\(w.log.names)")
        // 改成 21 号（没人占）照常。
        try BillsEngine.update(a, day: 21, context: w.ctx, now: e5Date(2026, 11, 2))
        #expect(a.anchorDay == 21)
        #expect(FID.running(w.ctx, source: .salary, day: 21).count == 1)
        #expect(FID.running(w.ctx, source: .salary, day: 20).count == 1)
        #expect(FID.count(w.ctx, ChangeRecord.self) == records + 1)
    }

    @Test("改日子：停着的工资改到有人在跑的 20 号 ⇒ 照常改成（不拦），但随后「再开」会被拦；别的改动（改名、改金额）不过这道判据")
    func changingAStoppedOnesDayIsNotBlockedButResumeIs() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let y = try #require(try BillsEngine.add(name: "FID 旧公司", amount: 3000, currency: "GBP", day: 15, shop: nil,
                                                income: .salary, context: w.ctx, now: e5Date(2026, 11, 1)).entityIDs.first
            .flatMap { BillsEngine.bill(id: $0, context: w.ctx) })
        try BillsEngine.stop(y, context: w.ctx, now: e5Date(2026, 11, 2))
        let x = try #require(try BillsEngine.add(name: "FID 公司", amount: 3200, currency: "GBP", day: 20, shop: nil,
                                                income: .salary, context: w.ctx, now: e5Date(2026, 11, 3)).entityIDs.first
            .flatMap { BillsEngine.bill(id: $0, context: w.ctx) })
        try BillsEngine.update(y, day: 20, context: w.ctx, now: e5Date(2026, 11, 4))
        #expect(y.anchorDay == 20)
        #expect(y.isActive == false)
        #expect(throws: BillsEngine.Refusal.duplicateFixedIncome) {
            try BillsEngine.resume(y, context: w.ctx, now: e5Date(2026, 11, 5))
        }
        // 在跑的那条改名 / 改金额照常（不动日子，不过判据）。
        try BillsEngine.update(x, name: "FID 公司改名", amount: 3300, context: w.ctx, now: e5Date(2026, 11, 5))
        #expect(x.merchant == "FID 公司改名")
        // 日子写成和现在一样的也不当撞上（自己不撞自己）。
        try BillsEngine.update(x, day: 20, context: w.ctx, now: e5Date(2026, 11, 5))
    }

    // MARK: - 不撞的照常

    @Test("不撞的照常：转账 20 号 + 工资 20 号能同时在跑；工资 20 号停着时再加工资 20 号能加（停掉的不拦）")
    func differentSourceOrStoppedDoesNotCollide() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try BillsEngine.add(name: "FID 公司", amount: 3200, currency: "GBP", day: 20, shop: nil, income: .salary,
                            context: w.ctx, now: e5Date(2026, 11, 1))
        try BillsEngine.add(name: "FID 妈妈", amount: 200, currency: "GBP", day: 20, shop: nil, income: .transfer,
                            context: w.ctx, now: e5Date(2026, 11, 1))
        #expect(FID.running(w.ctx, source: .salary, day: 20).count == 1)
        #expect(FID.running(w.ctx, source: .transfer, day: 20).count == 1)

        let salary = try #require(FID.running(w.ctx, source: .salary, day: 20).first)
        try BillsEngine.stop(salary, context: w.ctx, now: e5Date(2026, 11, 2))
        try BillsEngine.add(name: "FID 新公司", amount: 3500, currency: "GBP", day: 20, shop: nil, income: .salary,
                            context: w.ctx, now: e5Date(2026, 11, 2))
        #expect(FID.running(w.ctx, source: .salary, day: 20).count == 1)
        #expect(FID.count(w.ctx, RecurringTemplate.self) == 3)
    }

    // MARK: - 掌柜那条路：带去 45 之后用户改了日子

    @Test("掌柜带去 45（19 号，不撞）→ 用户在 45 上把日子改成 20 号再按「记上」⇒ 抛 duplicateFixedIncome、一个字节没写；同一句不开每月重复 ⇒ 照常记上那一笔、模板数不变")
    func keeperHandoffThenDayChangedOntoARunningOne() async throws {
        let saved = StreetClock.now
        StreetClock.now = { MockupFixture.now }
        defer { StreetClock.now = saved }
        let w = try AIC3World(now: MockupFixture.now)
        // 夹具里有一条在跑的工资（公司 · 每月 20 号）。
        try #require(FID.runningCount(w.context, source: .salary, day: 20) == 1, "前提：夹具里有一条在跑的工资 20 号")
        let (result, _) = await w.call(ProposeReceiptTool(), ["entry": "income", "amount": 3200, "income_source": "salary", "merchant": "FID 公司",
                                                              "date": "2026-11-19", "repeat_monthly": true], said: "工资 3200 到了，以后每月这天都一样")
        let value = try #require(result.c3Value, "前提：19 号不撞，掌柜正常带去 45；回的是 \(result.error?.message ?? "-")")
        #expect(value.c3Status == "awaiting_user")
        #expect(w.router.sheet == .incomeAdd)
        let p = try #require(AssistantPagePrefill.takeIncomeAdd())
        #expect(p.repeatMonthly)
        #expect(StreetClock.calendar.component(.day, from: p.date) == 19)

        // 用户在 45 上把日子改成 20 号再按「记上」。
        let day20 = e5Date(2026, 11, 20, 9, 41)
        let before = w.digest()
        let templatesBefore = FID.count(w.context, RecurringTemplate.self)
        let incomesBefore = FID.incomeCount(w.context)
        #expect(throws: BillsEngine.Refusal.duplicateFixedIncome) {
            try IncomeEngine.add(source: p.source, amount: p.amount, from: p.from ?? "", date: day20, repeatMonthly: true,
                                 currency: "GBP", context: w.context, now: MockupFixture.now)
        }
        #expect(w.digest() == before, "撞上被拒之后库里的东西变了")
        #expect(FID.count(w.context, RecurringTemplate.self) == templatesBefore)
        #expect(FID.incomeCount(w.context) == incomesBefore)
        #expect(FID.runningCount(w.context, source: .salary, day: 20) == 1)

        // 同一句关掉「每月重复」：照常记上那一笔，模板数不变。
        try IncomeEngine.add(source: p.source, amount: p.amount, from: p.from ?? "", date: day20, repeatMonthly: false,
                             currency: "GBP", context: w.context, now: MockupFixture.now)
        #expect(FID.count(w.context, RecurringTemplate.self) == templatesBefore, "不开每月重复竟然建了模板")
        #expect(FID.incomeCount(w.context) == incomesBefore + 1, "不开每月重复没有记上那一笔进账")
    }

    // MARK: - 45「记一笔进账」：页面上的撞上（每月重复那一行变灰、这一笔照常记）

    @Test("45 repeatClash：工资 20 号在跑 + 选工资、20 号 ⇒ 给出那一条（不看开关）；换转账 / 选 19 号 ⇒ nil；那条停掉 ⇒ nil")
    func incomeSheetRepeatClash() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let id = try #require(try BillsEngine.add(name: "FID 公司", amount: 3200, currency: "GBP", day: 20, shop: nil,
                                                  income: .salary, context: w.ctx, now: e5Date(2026, 11, 1)).entityIDs.first)
        let d20 = e5Date(2026, 11, 20, 9, 0), d19 = e5Date(2026, 11, 19, 9, 0)
        let hit = IncomeAddSheet.repeatClash(source: .salary, date: d20, context: w.ctx)
        #expect(hit?.id == id, "工资 + 20 号，该给出在跑的那一条")
        #expect(IncomeAddSheet.repeatClash(source: .transfer, date: d20, context: w.ctx) == nil, "换来源不该撞")
        #expect(IncomeAddSheet.repeatClash(source: .salary, date: d19, context: w.ctx) == nil, "换日子不该撞")
        // 同来源同一天、但那条停着：不撞。
        let bill = try #require(BillsEngine.bill(id: id, context: w.ctx))
        try BillsEngine.stop(bill, context: w.ctx, now: e5Date(2026, 11, 2))
        #expect(IncomeAddSheet.repeatClash(source: .salary, date: d20, context: w.ctx) == nil, "停掉的不算撞")
    }

    @Test("45 撞上那一行：字 = 28 进账档撞上时同一行（BillsModel.duplicateRow 一个口）；掌柜那句 = 进账档撞上时那一句")
    func incomeSheetClashRowIsTheSameAsTheBillPageRow() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try BillsEngine.add(name: "FID 公司", amount: 3200, currency: "GBP", day: 20, shop: nil, income: .salary,
                            context: w.ctx, now: e5Date(2026, 11, 1))
        let hit = try #require(IncomeAddSheet.repeatClash(source: .salary, date: e5Date(2026, 11, 20, 9, 0), context: w.ctx))
        let row = BillsModel.duplicateRow(hit, lang: "zh-Hans")
        #expect(row.id == hit.id)
        #expect(row.label == "工资 · FID 公司 · 每月 20 号", "撞上那一行的粗字是 \(row.label)")
        #expect(row.small == "自动进 · 下一张 11.20 · 点这儿去改这一条", "撞上那一行的小字是 \(row.small)")
        // 28 进账档（192–196）撞上时画的就是这一行。
        let form = BillIncomeForm.load(IncomeDraft(source: .salary, from: "FID 公司", amount: 3200, day: 20, currency: "GBP"),
                                       context: w.ctx, now: e5Date(2026, 11, 2), lang: "zh-Hans")
        #expect(form.duplicate == row)
        let say = BillCopy.incomeBubble(.duplicate, lang: "zh-Hans").text
        #expect(say.hasPrefix("已经有一条一样的在跑了"), "掌柜那一句是 \(say)")
        #expect(form.bubble.text == say)
    }

    // MARK: - 28 改一条：停着的固定进账「再开就撞」

    /// 一条停着的工资（日子 `day`），另有一条在跑的工资 20 号。返回 (停着的 id, 在跑的 id)。
    private func stoppedSalary(_ w: E5World, day: Int) throws -> (stopped: UUID, running: UUID) {
        let stopped = try #require(try BillsEngine.add(name: "FID 旧单位", amount: 3000, currency: "GBP", day: day, shop: nil,
                                                       income: .salary, context: w.ctx, now: e5Date(2026, 10, 1)).entityIDs.first)
        try BillsEngine.stop(try #require(BillsEngine.bill(id: stopped, context: w.ctx)), context: w.ctx, now: e5Date(2026, 10, 20))
        let running = try #require(try BillsEngine.add(name: "FID 公司", amount: 3200, currency: "GBP", day: 20, shop: nil,
                                                       income: .salary, context: w.ctx, now: e5Date(2026, 11, 1)).entityIDs.first)
        return (stopped, running)
    }

    @Test("28 改一条：停着的工资 20 号、另有一条在跑的 ⇒ resumeClash 是那一条、掌柜那句换成撞上那句；再开被引擎拒、仍停着")
    func billPageResumeClash() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let (stopped, running) = try stoppedSalary(w, day: 20)
        let bill = try #require(BillsEngine.bill(id: stopped, context: w.ctx))
        let form = BillForm.load(bill, context: w.ctx, lang: "zh-Hans")
        #expect(form.isActive == false)
        #expect(form.isIncome)
        let dup = try #require(form.resumeClash, "停着的工资 20 号 + 在跑的工资 20 号，再开会撞，resumeClash 不该是 nil")
        #expect(dup.id == running)
        let runningBill = try #require(BillsEngine.bill(id: running, context: w.ctx))
        #expect(dup == BillsModel.duplicateRow(runningBill, lang: "zh-Hans"))
        #expect(form.bubble == BillCopy.incomeBubble(.duplicate, lang: "zh-Hans"), "掌柜那一句 = \(form.bubble.text)")
        #expect(form.bubble.text.hasPrefix("停着：") == false)
        // 「再开」的钮灰着（按了不做事）；就算有人绕过按钮，引擎也拒、不写。
        let before = FID.bytes(w)
        #expect(throws: BillsEngine.Refusal.duplicateFixedIncome) { try BillActions.resume(stopped, context: w.ctx) }
        #expect(FID.bytes(w) == before)
        #expect(bill.isActive == false)
    }

    @Test("28 改一条：不撞的照常（停着的支出账单、停着但没人占那天的固定进账、在跑的那条）⇒ resumeClash nil、掌柜那句还是原来的「停着：…」")
    func billPageResumeWithoutClashIsUnchanged() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        // 停着的固定进账（15 号，没人占）+ 在跑的 20 号。
        let (stopped15, running) = try stoppedSalary(w, day: 15)
        let paused = BillForm.load(try #require(BillsEngine.bill(id: stopped15, context: w.ctx)), context: w.ctx, lang: "zh-Hans")
        #expect(paused.resumeClash == nil, "15 号没人占，再开不撞")
        #expect(paused.bubble.text.hasPrefix("停着："), "停着的不撞，掌柜那句 = \(paused.bubble.text)")
        // 在跑的那条自己：不撞（别把自己当成撞上的那一条）。
        let live = BillForm.load(try #require(BillsEngine.bill(id: running, context: w.ctx)), context: w.ctx, lang: "zh-Hans")
        #expect(live.resumeClash == nil)
        #expect(live.isActive)
        // 停着的支出账单：和固定进账不是一回事（同一天有在跑的支出也不撞）。
        let rent = try #require(try BillsEngine.add(name: "FID 房租", amount: 1200, currency: "GBP", day: 6, shop: nil,
                                                    context: w.ctx, now: e5Date(2026, 10, 1)).entityIDs.first)
        try BillsEngine.add(name: "FID 宽带", amount: 30, currency: "GBP", day: 6, shop: nil, context: w.ctx, now: e5Date(2026, 10, 1))
        try BillsEngine.stop(try #require(BillsEngine.bill(id: rent, context: w.ctx)), context: w.ctx, now: e5Date(2026, 10, 20))
        let bill = BillForm.load(try #require(BillsEngine.bill(id: rent, context: w.ctx)), context: w.ctx, lang: "zh-Hans")
        #expect(bill.resumeClash == nil)
        #expect(bill.bubble.text.hasPrefix("停着："))
        // 再开 15 号那条照常成功。
        try BillActions.resume(stopped15, context: w.ctx)
        #expect(BillsEngine.bill(id: stopped15, context: w.ctx)?.isActive == true)
    }

    @Test("掌柜 propose_bill(resume) 再开会撞的固定进账 ⇒ invalid、带掌柜加固定进账撞上时现成的那句、库里一个字节没变；dry_run 同样")
    func keeperResumeClashIsInvalid() async throws {
        let w = try AIC3World()
        // 夹具里有在跑的工资（公司 · 每月 20 号）；再来一条停着的、日子改到 20 号（停着的改日子引擎不拦）。
        let stopped = try #require(try BillsEngine.add(name: "FID 旧单位", amount: 3000, currency: "GBP", day: 15, shop: nil,
                                                       income: .salary, context: w.context).entityIDs.first
            .flatMap { BillsEngine.bill(id: $0, context: w.context) })
        try BillsEngine.stop(stopped, context: w.context)
        try BillsEngine.update(stopped, day: 20, context: w.context)
        let before = w.digest()
        for dry in [false, true] {
            let out = await w.call(ProposeBillTool(), ["action": "resume", "bill": "FID 旧单位", "dry_run": .bool(dry)], said: "把旧单位的工资再开起来")
            #expect(out.result.c3Code == .invalid, "dry_run = \(dry)：再开会撞，该回 invalid；实际 \(out.result.error?.message ?? "ok")")
            let message = out.result.error?.message ?? ""
            #expect(message.hasPrefix("已经有一条：工资 · 公司 · 每月 20 号 · 自动。"), "dry_run = \(dry)：回的话是 \(message)")
            #expect(out.turn.blocks.isEmpty, "撞上不该摆确认小票")
        }
        #expect(w.previews.pendingIDs.isEmpty)
        #expect(w.digest() == before, "撞上被拒之后库里的东西变了")
    }

    @Test("掌柜 propose_bill(resume) 不撞的照常摆确认小票、按了再开；摆着时用户又加了同一天的一条在跑的 ⇒ 按「好」不再开（failed）、库里只剩一条在跑")
    func keeperResumeWithoutClashAndStaleSlip() async throws {
        let w = try AIC3World()
        let stopped = try #require(try BillsEngine.add(name: "FID 旧单位", amount: 3000, currency: "GBP", day: 15, shop: nil,
                                                       income: .salary, context: w.context).entityIDs.first
            .flatMap { BillsEngine.bill(id: $0, context: w.context) })
        try BillsEngine.stop(stopped, context: w.context)
        // 15 号没人占：摆出确认小票，按「好」再开成功。
        let (task, turn) = await w.start(ProposeBillTool(), ["action": "resume", "bill": "FID 旧单位"], said: "把旧单位的工资再开起来")
        let card = try #require(AIC3World.confirmCard(turn), "前提：15 号不撞，摆出了确认小票")
        w.previews.approve(card.previewID)
        let result = await task.value
        #expect(result.c3Value?.c3Status == "applied", "再开没成：\(result.error?.message ?? "-")")
        #expect(stopped.isActive)

        // 再停掉，摆一张小票，用户在小票摆着时又加了一条同来源同一天的在跑的 ⇒ 按「好」写不进去。
        try BillsEngine.stop(stopped, context: w.context)
        let (task2, turn2) = await w.start(ProposeBillTool(), ["action": "resume", "bill": "FID 旧单位"], said: "再开")
        let card2 = try #require(AIC3World.confirmCard(turn2), "前提：摆出了第二张确认小票")
        try BillsEngine.add(name: "FID 新公司", amount: 3500, currency: "GBP", day: 15, shop: nil, income: .salary, context: w.context)
        w.previews.approve(card2.previewID)
        let result2 = await task2.value
        #expect(result2.c3Value?.c3Status != "applied", "摆着时又加了同一天的一条在跑的，按「好」竟然再开成了：status = \(result2.c3Value?.c3Status ?? "-")")
        #expect(stopped.isActive == false)
        #expect(FID.runningCount(w.context, source: .salary, day: 15) == 1)
    }

    // MARK: - 35「改日期」：弹层里的撞上（BillsEngine.dayClash）

    @Test("dayClash：在跑的工资 15 号改到有人在跑的 20 号 ⇒ 给出那一条；改到没人占的 21 号 / 改回原来那天 / 同日不同来源 / 自己停着 / 那条停着 / 支出账单 ⇒ nil；update(day:) 撞上照旧抛")
    func dayClashCases() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        func make(_ name: String, day: Int, income: IncomeSource?) throws -> RecurringTemplate {
            let id = try #require(try BillsEngine.add(name: name, amount: 100, currency: "GBP", day: day, shop: nil, income: income,
                                                      context: w.ctx, now: e5Date(2026, 11, 1)).entityIDs.first)
            return try #require(BillsEngine.bill(id: id, context: w.ctx))
        }
        let a = try make("FID 公司甲", day: 15, income: .salary)         // 在跑的工资 15 号（要改日子的这一条）
        let b = try make("FID 公司乙", day: 20, income: .salary)         // 在跑的工资 20 号（被撞的）
        _ = try make("FID 妈妈", day: 25, income: .transfer)             // 在跑的转账 25 号（同日不同来源）
        let s = try make("FID 旧单位", day: 10, income: .salary)         // 停着的工资 10 号
        try BillsEngine.stop(s, context: w.ctx, now: e5Date(2026, 11, 2))
        let rent = try make("FID 房租", day: 6, income: nil)             // 支出账单
        _ = try make("FID 宽带", day: 7, income: nil)

        #expect(BillsEngine.dayClash(a, day: 20, context: w.ctx)?.id == b.id, "工资 15 → 20 号：20 号有在跑的工资，该给出那一条")
        #expect(BillsEngine.dayClash(a, day: 21, context: w.ctx) == nil, "21 号没人占")
        #expect(BillsEngine.dayClash(a, day: 15, context: w.ctx) == nil, "改回原来那天不算撞")
        #expect(BillsEngine.dayClash(a, day: 25, context: w.ctx) == nil, "25 号只有转账：同日不同来源不撞")
        #expect(BillsEngine.dayClash(s, day: 20, context: w.ctx) == nil, "停着的那一条自己改日子不拦（再开时再查）")
        #expect(BillsEngine.dayClash(rent, day: 7, context: w.ctx) == nil, "支出账单不过这道判据")
        // 弹层「去改那一条」那一行的字（= 28 进账档撞上时同一行）。
        let row = BillsModel.duplicateRow(b, lang: "zh-Hans")
        #expect(row.id == b.id)
        #expect(row.label == "工资 · FID 公司乙 · 每月 20 号", "撞上那一行的粗字是 \(row.label)")
        // 引擎照旧拦：update(day:) 撞上抛、那条仍是 15 号。
        #expect(throws: BillsEngine.Refusal.duplicateFixedIncome) {
            try BillsEngine.update(a, day: 20, context: w.ctx, now: e5Date(2026, 11, 3))
        }
        #expect(a.anchorDay == 15)
        // 在跑的那条（20 号）停掉之后不再撞。
        try BillsEngine.stop(b, context: w.ctx, now: e5Date(2026, 11, 4))
        #expect(BillsEngine.dayClash(a, day: 20, context: w.ctx) == nil, "被撞的那条停着：不撞")
        try BillsEngine.update(a, day: 20, context: w.ctx, now: e5Date(2026, 11, 5))
        #expect(a.anchorDay == 20)
    }
}

extension FID {
    /// 在跑的、某来源、某日号的固定进账有几条（`AIC3World` 的库用）。
    static func runningCount(_ ctx: ModelContext, source: IncomeSource, day: Int) -> Int {
        running(ctx, source: source, day: day).count
    }

    /// 进账小票共几张。
    static func incomeCount(_ ctx: ModelContext) -> Int {
        let rows: [Transaction] = (try? ctx.fetch(FetchDescriptor<Transaction>())) ?? []
        return rows.filter { $0.kind == .income }.count
    }
}
