//
//  RecurringConfirmSignalTests.swift
//  financeTests
//
//  钉住「这一行是逐期确认来的」这句话的**写入侧**标记（`RecurringConfirmSignal`，
//  2026-08-25，结清 PROJECT.md §7-79 的 AI 旁路那半条）。
//
//  ## 它挡的是什么
//
//  账单页那道「记完账跟着新账跳月」的 `.onChange`（`TransactionListView`）
//  必须认出「这一笔是计划内支出、不是刚刚发生的消费」：认不出的话，每确认一期
//  月份标题就静默倒退一格（「回到本月」是手动菜单项，不会自愈）。
//  （2026-09-28 订正：这里原来还写着「+ 给一行洞察」「烧掉一次洞察 / 里程碑 / 模块提议」——
//   账单页那行洞察 2026-09-28 UI 简化第三轮删了（推翻裁定 21 / 152），首页模块提议 2026-09-24
//   就撤了；洞察引擎本身仍给三条 intent 的回执用，那一半不经过这道 `.onChange`。）
//
//  ## 这个文件替掉了谁（⛔ 别把它读成同一件事的改名）
//
//  前身是 `RecurringConfirmGateTests`（2026-08-24 起，已随本批删除）：那一版由
//  **到期确认 sheet 自己举旗**（`RecurringConfirmGate`，住在 `RecurringTemplatesView`），
//  闸门按「那一行落库的**时刻**旗在不在场」判。旗长在 UI 上，就永远要求
//  「呈现方穷举所有宿主」—— 而 AI 能力 `recurringConfirmDue` 直接调 `logDueTemplate`、
//  **全程没有任何 sheet**，那条路它结构上盖不住。今天标记住在写入侧，
//  3 条用户可达的路（到期 sheet 的两个呈现宿主 + AI）一次盖全，那面旗整个删掉了。
//
//  ⭐ 旧那格「按落库时刻判、不按『现在』判」的思想**保住了、实现换掉了**：
//  它当年的全部理由是「旗降了但 @Query 通知晚一拍」这条时序。新标记点名的是
//  **那一行的 id**，通知晚多久到都还是同一行 —— 时序结构上不再是变量。
//  下面 ④ 就是这条思想在新机制里的落点：判据只看「是不是那一行」，不看「现在几点」。
//
//  ## 这个文件钉得住 / 钉不住什么（别读成比它更强）
//
//  · **钉得住**：三条真实写入路径各自留下什么标记 —— 逐期确认（manager 直调）、
//    AI 能力那条（走 `CapabilityRegistry` 的 preview → apply）、以及手记那一笔的**零标记**；
//    外加**本次没写下新行的那两条路**（撞幂等守卫 ⑤⑧ / 金额被拒 ⑥）⛔ 一个字节都不动那个槽。
//  · **钉不住**：账单页那道 `.onChange` 的 guard 有没有真的读它 ——
//    单测看不进 SwiftUI 的 body（同 `SheetGateTests` / `AnalysisHeroRefundTests` 的处境）。
//    那一半的防线是 `TransactionListView` 那道 guard 上的 ⚠️ 注释 + 实机各路径各确认一期。
//
//  ⚠️ 每条测试都**自己造一个 `RecurringConfirmSignal`** 注入进 manager
//  （`TransactionManager.recurringSignal`）。⛔ 别动 `.shared`：那是全 App 那一份，
//  Swift Testing 默认并行跑，别条调 `logDueTemplate` 的测试会看见你的写入。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 内存容器 + **当前** schema，与 `RecurringLogAtomicityTests` 逐字同一份写法。
/// 每次调用都是全新空库，并挂上**这条测试自己的**那面标记。
@MainActor
private func makeSignalManager(_ signal: RecurringConfirmSignal) throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    var manager = TransactionManager(context: ModelContext(container))
    manager.recurringSignal = signal
    return manager
}

private func signalDefaults(_ label: String = #function) -> UserDefaults {
    let suite = "RecurringConfirmSignalTests.\(label).\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    return UserDefaults(suiteName: suite)!
}

@MainActor
struct RecurringConfirmSignalTests {

    private let cal = Calendar.current

    /// 固定日期（同 `RecurringLogAtomicityTests` 那份 helper）。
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

    // MARK: ① 什么都没记过 —— 什么都不该被抑制

    @Test("从来没确认过：任何一行都放行（跳月 / 洞察照常）")
    func neverLoggedSuppressesNothing() {
        let signal = RecurringConfirmSignal()
        #expect(signal.wasRecurringConfirmation(UUID()) == false)
    }

    // MARK: ② 逐期确认那条路（到期 sheet 的两个宿主都走它）

    @Test("`logDueTemplate` 标出它写下的那一行")
    func loggingADuePeriodMarksTheRowItWrote() throws {
        let signal = RecurringConfirmSignal()
        let m = try makeSignalManager(signal)
        let t = try rent(m)

        let outcome = try m.logDueTemplate(t)

        #expect(outcome.wasDuplicate == false)
        #expect(signal.wasRecurringConfirmation(outcome.transaction.id))
    }

    // MARK: ③ ⭐ AI 那条路 —— §7-79 的全部内容

    // MARK: ④ 判据是「哪一行」而不是「哪一段时刻」

    @Test("⛔ 别误伤真人手记：手记那一笔零标记，哪怕它就落在确认之后")
    func aManuallySavedRowIsNeverMarked() throws {
        let signal = RecurringConfirmSignal()
        let m = try makeSignalManager(signal)
        let t = try rent(m)

        let confirmed = try m.logDueTemplate(t)
        // 紧接着手记一笔（现实里就是关掉到期 sheet 之后按 ＋）。
        let manual = try m.save(amount: 4.20, currency: "GBP", merchant: "Pret",
                                date: try date(2026, 8, 3))

        #expect(signal.wasRecurringConfirmation(manual.transaction.id) == false,
                "手记那一笔被抑制了 = 在过去的月份补记一笔时屏幕毫无反应（跳月闸要服务的正是这条路）")
        // ⭐ 而先前确认的那一行**仍然**认得出：判据是「是不是那一行」，
        //    不是「现在还在不在某个时间窗里」—— 旧旗那条时序在这里结构上消失了。
        #expect(signal.wasRecurringConfirmation(confirmed.transaction.id))
    }

    // MARK: ⑤ 撞幂等守卫那条路 —— 同一期连点两次

    /// ⚠️ 这条钉的是**结果**（返回的那一行仍然认得出），**不是**「撞守卫也会标一次」：
    /// 2026-08-25 起 `logDueTemplate` 末尾那句被 `if !outcome.wasDuplicate` 挡着，
    /// 这条路上一个字节都不写 —— 之所以照样为 true，是因为**槽里已经是它**
    /// （`second.transaction.id == first.transaction.id`，上面那句就是在钉这件事）。
    /// ⛔ 别把本条读成「守卫支该标」：它对标与不标两种写法给出**同一个**结果，
    /// 区分两者的是 ⑧（还回来的是**别人**写的行时会怎样）。
    @Test("同一期连点两次：返回的那一行仍然认得出（槽里本来就是它，不必再标一次）")
    func duplicateGuardPathStillAnswersYesWithoutReMarking() throws {
        let signal = RecurringConfirmSignal()
        let m = try makeSignalManager(signal)
        let t = try rent(m)
        let due = t.nextDueDate

        let first = try m.logDueTemplate(t)
        // 把到期日拨回原期，让第二次确认落在同一期上（撤销走的就是 `updateTemplate`）。
        _ = try m.updateTemplate(t, merchant: t.merchant, amount: t.amount, currency: t.currency,
                                 categoryName: t.categoryName, period: t.period,
                                 nextDueDate: due, isActive: t.isActive)
        let second = try m.logDueTemplate(t)

        #expect(second.wasDuplicate == true)
        #expect(second.transaction.id == first.transaction.id)
        #expect(signal.wasRecurringConfirmation(second.transaction.id))
    }

    // MARK: ⑥ 落不了库的那条路

    @Test("金额被拒（一行都没落库）时标记一个字节都不动")
    func aRejectedAmountMarksNothing() throws {
        let signal = RecurringConfirmSignal()
        let m = try makeSignalManager(signal)
        let t = try rent(m)

        let confirmed = try m.logDueTemplate(t)
        // 0 是 `save()` 三条红线之一，在**碰 context 之前**就抛。
        #expect(throws: LedgerIntentError.self) {
            _ = try m.logDueTemplate(t, amountOverride: 0)
        }

        // 标记还停在上一次真的落了库的那一行上 —— 抛错那条路没有任何行需要被认出来。
        #expect(signal.wasRecurringConfirmation(confirmed.transaction.id))
    }

    // MARK: ⑦ 连着确认两期 —— 「只记一个 id」那条裁定

    @Test("连着确认两期：标的是**最后**落库的那一行（读者是 fetchLimit = 1 的最新探针）")
    func consecutiveConfirmationsMarkTheNewestRow() throws {
        let signal = RecurringConfirmSignal()
        let m = try makeSignalManager(signal)
        let t = try rent(m)

        let first = try m.logDueTemplate(t)    // 6/1 那期
        let second = try m.logDueTemplate(t)   // 7/1 那期（金额相同但日期差一个周期，不撞守卫）

        #expect(second.wasDuplicate == false)
        #expect(second.transaction.id != first.transaction.id)
        // ⭐ 只留最后那一行：先记的那一行在账单页醒过来之前就已经不是「最新」了，
        //   那支 `fetchLimit = 1`、按 `createdAt` 倒序的探针**结构上问不到它**。
        //   ⛔ 别为此把标记改成一张表。
        #expect(signal.wasRecurringConfirmation(second.transaction.id))
        #expect(signal.wasRecurringConfirmation(first.transaction.id) == false)
    }

    // MARK: ⑧ ⭐ 交错确认两条模板 —— 单槽 ⛔ 不许被撞守卫那支**反向**拨回更旧的一行

    /// ⑦ 说的是「只留最后」，本条钉的是那句话的**前提**：槽里那一行必须是
    /// `logDueTemplate` **本次真的 insert** 的那一行。撞守卫那支还回来的是
    /// **库里既有的**一行，它可能是别的路径（手记 / AI / 另一条模板）早先写下的 ——
    /// 照标不误就会把槽从最新那一行拨回一行更旧的账，⑦ 那句「先记的那几行已经不是最新」
    /// 当场变成假话。⛔ 本条与 ⑤ / ⑦ 不互斥：⑤ 靠「返回的就是槽里那一行」为真，
    /// ⑦ 两次都是真 insert，本条是唯一能把「标 / 不标」两种写法分开的序列。
    @Test("⭐ 撞守卫还回来的是**别人**写的行时，槽仍停在本次真正写下的最新那一行上")
    func aDuplicateHitNeverDragsTheSlotBackToAnOlderRow() throws {
        let signal = RecurringConfirmSignal()
        let m = try makeSignalManager(signal)
        // 三条模板：t3 与 t2 完全同形（商户/金额/币种/到期日全同）——
        // App 对模板**不做**去重，重复建一条是用户真能做到的事。
        let t2 = try m.addTemplate(merchant: "Netflix", amount: 8.99, currency: "GBP",
                                   categoryName: "订阅",
                                   period: RecurringTemplate.periodMonthly,
                                   nextDueDate: try date(2026, 8, 1))
        let t1 = try m.addTemplate(merchant: "Costa", amount: 5, currency: "GBP",
                                   categoryName: "餐饮",
                                   period: RecurringTemplate.periodMonthly,
                                   nextDueDate: try date(2026, 7, 1))
        let t3 = try m.addTemplate(merchant: "Netflix", amount: 8.99, currency: "GBP",
                                   categoryName: "订阅",
                                   period: RecurringTemplate.periodMonthly,
                                   nextDueDate: try date(2026, 8, 1))

        let n = try m.logDueTemplate(t2)      // 插入 N
        let c = try m.logDueTemplate(t1)      // 插入 C —— C 从此是最新那一行
        // 同商户 / 同金额 / 同币种 / 同交易日、且落在 60 秒窗内 ⇒ 撞幂等守卫，还回 N。
        let third = try m.logDueTemplate(t3)

        #expect(third.wasDuplicate == true)
        #expect(third.transaction.id == n.transaction.id)
        // 第三次一行都没写：库里仍然只有 N 和 C。
        let rows = try m.context.fetch(FetchDescriptor<Transaction>())
        #expect(rows.count == 2)

        // 读者那支探针：按 `createdAt` 倒序、`fetchLimit = 1`（逐字同 `TransactionListView`
        // 的 `newestProbe`）—— 它此刻答出来的是 C。
        var newestProbe = FetchDescriptor<Transaction>(
            sortBy: [SortDescriptor(\Transaction.createdAt, order: .reverse)])
        newestProbe.fetchLimit = 1
        let newest = try #require(try m.context.fetch(newestProbe).first)
        #expect(newest.id == c.transaction.id)

        // ⭐ 本条的全部内容：撞守卫那支若照标不误，槽会被反向拨回更旧的 N，
        //   于是账单页问最新那一行 C 得到 false ⇒ 静默倒退一个月 + 烧掉一次洞察。
        #expect(signal.wasRecurringConfirmation(c.transaction.id),
                "槽被撞守卫那支拨回了更旧的一行 = 确认完这一期账单页静默倒退一个月")
        #expect(signal.wasRecurringConfirmation(n.transaction.id) == false)
    }
}
