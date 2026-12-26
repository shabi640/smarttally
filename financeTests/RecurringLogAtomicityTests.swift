//
//  RecurringLogAtomicityTests.swift
//  financeTests
//
//  钉住 `TransactionManager.logDueTemplate` 的**原子性**（2026-08-24，原 PROJECT.md §7-79）。
//
//  ## 修的是什么
//
//  逐期确认要做两件事：按模板记一笔账、把 `nextDueDate` 推进一期。旧实现让它们
//  各自落一次库（`save()` 一次 + 函数尾巴上再 `saveOrRollback()` 一次），中间那道缝里
//  被强杀（或第二次存不下去）就留下「账已记、期未推进」—— 重启后同一期再确认一次，
//  那笔账早出了幂等守卫的 `duplicateGuardWindow`，就是实打实的第二笔。
//  修法只有一句：**把推进挪到 `save(...)` 之前**。SwiftData 的 `context.save()` 提交的是
//  整个 context 的 pending 变更（不只刚 insert 的那一行），于是账与期数进同一次事务。
//
//  ## 这个文件钉得住 / 钉不住什么（别读成比它更强）
//
//  · **钉得住**：三条路各自的**落库结果** —— 成功、撞守卫、金额被拒。
//    判据一律去**第二个 `ModelContext`** 上读（同一个 container，只看得见已提交的东西）：
//    直接读 `template.nextDueDate` 分不出「落库了」和「只在内存里脏着」，而这条 bug
//    的全部内容恰恰就是这个区别。
//  · **钉不住**：「两次提交」与「一次提交」本身。要分辨它得在两次提交**之间**观察，
//    而这需要一个能让第 N 次 `context.save()` 失败的口子 —— `ModelContext` 是
//    non-open 的（本机实测：`cannot inherit from non-open class 'ModelContext'`），
//    子类化注入失败这条路走不通；而内存容器里唯一现成的失败源 —— `@Attribute(.unique)`
//    撞车 —— 在本机 SwiftData 上**根本不抛**（同一份探针里 save 照常成功、行也真落了库）。
//    ⇒ ⛔ 别为了补这一半往生产代码里塞测试钩子；真要验，去实机走一次强杀。
//
//  ⚠️ 下面三条都**不用** `Date()` 当到期日：它们问的是「库里那个值是哪一天」，
//  跟时钟赛跑会把断言变成偶发红。记账时刻（`createdAt`）仍是真 `Date()` ——
//  幂等守卫靠它，那是被测行为的一部分。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 内存容器 + **当前** schema（容器那两行与 `DataLayerV2Tests` 逐字同一份写法）。
/// 每次调用都是全新空库，并挂上**这条测试自己的**那面逐期确认标记。
///
/// ⚠️⚠️ ⛔ **别把 `recurringSignal` 那一句删掉、也别让它退回默认的 `.shared`**：
/// `.shared` 是**全 App 那一份**，而它只有**一个**槽（`lastLoggedRowID`，碑在
/// `RecurringConfirmSignal` 上）——下面每确认一期就会盖掉上一次落在那里的 id。
/// 姿势与姊妹文件 `RecurringConfirmSignalTests.makeSignalManager` 一致；区别只在那边
/// 把这面标记当**判据**读、所以由调用方传进去，这边**一条断言都不读它**，
/// 注入纯粹是「不许弄脏进程级状态」，因此不往外递。
/// ⚠️ ⛔ 别把这一句读成「全仓已经闭掉了」：`financeTests/` 里另外 **4 个**文件
/// （`AdversarialDataTests` / `CapabilityW2Tests` / `DataLayerV2Tests` / `SpendingBasisTests`）
/// 调 `logDueTemplate` 时仍然没有注入，那一半不在本批射程里。
@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    var manager = TransactionManager(context: ModelContext(container))
    manager.recurringSignal = RecurringConfirmSignal()
    return manager
}

@MainActor
struct RecurringLogAtomicityTests {

    private let cal = Calendar.current

    /// 固定日期（同 `RecurringUndoCredentialTests` 那份 helper）。
    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9) throws -> Date {
        try #require(cal.date(from: DateComponents(year: y, month: m, day: d, hour: h)))
    }

    /// 每月 1 号的房租，到期日在过去 —— 逐期确认流的常态形状。
    private func rent(_ m: TransactionManager) throws -> RecurringTemplate {
        try m.addTemplate(merchant: "房租", amount: 1800, currency: "EUR",
                          categoryName: "住房",
                          period: RecurringTemplate.periodMonthly,
                          nextDueDate: try date(2026, 6, 1))
    }

    /// **只看得见已提交内容**的第二只眼：同一个 container 上另开一个 context。
    /// ⛔ 别拿 `m.context` 去做这几条断言 —— 它连没存进去的脏改动一起看得见。
    private func storeSideContext(_ m: TransactionManager) -> ModelContext {
        ModelContext(m.context.container)
    }

    @Test("成功确认一期：那笔账与推进后的到期日**同一批**落库，context 里不留残余")
    func ledgerRowAndAdvancedDueDateLandTogether() throws {
        let m = try makeManager()
        let t = try rent(m)
        let advanced = TransactionManager.advanceDueDate(t.nextDueDate,
                                                         period: t.period,
                                                         anchorDay: t.anchorDay)

        let outcome = try m.logDueTemplate(t)
        #expect(outcome.wasDuplicate == false)

        // 库里那一侧：账在、期也推进了。旧实现要两次提交才走到这个状态，
        // 而中间那一刻库里是「账已记、期未推进」——本条钉的是「不许再有中间那一刻」。
        let store = storeSideContext(m)
        #expect(try store.fetchCount(FetchDescriptor<Transaction>()) == 1)
        #expect(try store.fetch(FetchDescriptor<RecurringTemplate>()).first?.nextDueDate == advanced)
        #expect(try store.fetch(FetchDescriptor<Transaction>()).first?.date == (try date(2026, 6, 1)))

        // 没有任何东西被留在内存里等下一次 save 顺手冲进库。
        #expect(m.context.hasChanges == false)
    }

    @Test("撞幂等守卫那条路：期数照常推进，而且必须**落库**（那条路上 save() 一次都没存）")
    func duplicateGuardPathStillCommitsTheAdvance() throws {
        let m = try makeManager()
        let t = try rent(m)
        let due = t.nextDueDate
        let advanced = TransactionManager.advanceDueDate(due, period: t.period,
                                                         anchorDay: t.anchorDay)

        _ = try m.logDueTemplate(t)
        // 把到期日**落库地**拨回原期（`RecurringDueSheet` 的撤销走的就是 `updateTemplate`）——
        // 这样下面那次确认落在同一期上，而库里此刻是没推进的值：断言才分得出
        // 「守卫那条路真的提交过一次」和「只是上一次留下的值」。
        _ = try m.updateTemplate(t, merchant: t.merchant, amount: t.amount, currency: t.currency,
                                 categoryName: t.categoryName, period: t.period,
                                 nextDueDate: due, isActive: t.isActive)
        #expect(try storeSideContext(m).fetch(FetchDescriptor<RecurringTemplate>())
                    .first?.nextDueDate == due)

        // 同一期、同商户金额币种，且离上一笔不到 `duplicateGuardWindow` ⇒ 守卫命中。
        let second = try m.logDueTemplate(t)
        #expect(second.wasDuplicate == true)

        let store = storeSideContext(m)
        // 账没多出来（守卫本来就是干这个的）……
        #expect(try store.fetchCount(FetchDescriptor<Transaction>()) == 1)
        // ……但推进必须**已经在库里**。⛔ 别把 `logDueTemplate` 里守卫那一支的
        //   `saveOrRollback()` 删掉：`save()` 撞守卫时在 insert 之前就 return 了，
        //   整条路一次 `context.save()` 都没有，删掉它推进就只剩内存里那一份。
        #expect(try store.fetch(FetchDescriptor<RecurringTemplate>()).first?.nextDueDate == advanced)
        #expect(m.context.hasChanges == false)
    }

    @Test("金额被拒时到期日一个字节不许动 —— 预先推进不许漏出去")
    func aRejectedAmountLeavesTheDueDateUntouched() throws {
        let m = try makeManager()
        let t = try rent(m)
        let due = t.nextDueDate

        // 0 是 `save()` 三条红线之一，且它在**碰 context 之前**就抛 ——
        // 那条路上没有任何 rollback 替这次预先推进收尾，只能由 `logDueTemplate` 自己还原。
        // 现实入口：行内「金额不一样…」把这一期改成 0（视图侧禁用了按钮，AI 那条路没有）。
        #expect(throws: LedgerIntentError.self) {
            _ = try m.logDueTemplate(t, amountOverride: 0)
        }
        #expect(t.nextDueDate == due)

        // ⭐ 关键的一步：再做一次**别的**成功写入。脏推进若还留在 context 里，
        //   这一次就会把它一起冲进库（`saveOrRollback` 那块碑写的正是这条机制）。
        _ = try m.save(amount: 4.20, currency: "GBP", merchant: "Pret", date: try date(2026, 8, 3))

        let store = storeSideContext(m)
        #expect(try store.fetch(FetchDescriptor<RecurringTemplate>()).first?.nextDueDate == due)
        // 库里只有 Pret 那一笔：被拒的那次确认一行都没留下。
        #expect(try store.fetch(FetchDescriptor<Transaction>()).map(\.merchant) == ["Pret"])
    }
}
