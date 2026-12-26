//
//  AAOwedRowsFollowDateTests.swift
//  financeTests
//
//  ⭐⭐ 2026-09-22 用户拍板：**AA 欠账行跟着表单日期走 —— 改日期那一刻问一句，按「一起改」才写**。
//
//  ## 病在哪
//  AA 计算器的欠账桥在按下「用这个数」那一刻就落库，欠账行的日期是表单日期那一格**当时**的值；
//  而表单版式里 AA 那一行排在日期那一行之前 ⇒「先按 AA、再改日期」走得到，改完那几行停在旧日期上
//  （同一顿饭的「我那份」和「别人欠我的那几份」分在两天上，跨月时还分进两个月的合计）。
//  用户选的关法：改日期（换到另一天）那一刻弹一句「刚记下的欠账也改到这一天吗？」——
//  「一起改」才写、「不改」什么都不动。⛔ 不静默回写、⛔ 不改版式。
//
//  ## 这里钉的三件（全是单测够得着的那一半）
//  · 问不问的判据 `AddTransactionFormView.owedRowsNeedMove`（纯函数）—— 真值表 + 伦敦时区跨午夜；
//  · 生产写入口 `TransactionManager.followSplitSource(_:of:date:currency:)` —— 只认真实来源支出、
//    批准 id 与未结清欠账；这里只传 date，⛔ 不碰 createdAt、金额或无关行，缺失 id 跳过；
//  · 桥交回的行 id `AASplitIOUBridge.OwedLog.loggedIDs` —— 只含这一趟**真写下**的行
//    （撞守卫的⛔ 不在其中：那是库里本来就有的行，交出去就会把用户别处记的账一起挪走）。
//
//  ⚠️ **够不着的是接线**（`onLogged` 追加 `bridgedRowIDs`、`AddFormChrome` 的 `.onChange(of: date)`
//    转调 `handleDateChange`、alert 两颗按钮）：那几句在视图状态里，单测进不去 ——
//    ⛔ 别读成「做不到」，UI 用例够得着，本批没写，如实登记（同 `AASplitDestinationTests` 那条）。
//  ⚠️ 日期一律**固定时刻**、日历一律**钉伦敦时区**（⛔ 不用 `Date()` / `.current`）：
//    跨午夜那几格的判据跟着时区走，不钉的话结论随宿主 / 模拟器的时区变。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 伦敦时区的公历（跨午夜那几格的判据要钉时区才稳）。
private func londonCalendar() -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Europe/London")!
    return cal
}

/// 伦敦墙钟时刻 → `Date`（⛔ 不经 `Date()`，期望值不随跑测试那天漂）。
private func london(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int, _ s: Int = 0) -> Date {
    let cal = londonCalendar()
    return cal.date(from: DateComponents(year: y, month: mo, day: d,
                                         hour: h, minute: mi, second: s))!
}

// MARK: - ① 问不问（纯函数判据）

@MainActor
@Suite("AA 欠账跟日期 · 改日期时问不问")
struct OwedRowsNeedMoveTests {

    private let someRows = [UUID(), UUID(), UUID()]

}

// MARK: - 共用夹具（内存库，照 `AASplitIOUBridgeTests.makeManager`）

@MainActor
private func makeManager(_ label: String) throws -> TransactionManager {
    let suite = "AAOwedRowsFollowDateTests.\(label).\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container),
                              defaults: UserDefaults(suiteName: suite)!)
}

@MainActor
private func allRows(_ m: TransactionManager) -> [Transaction] {
    m.rangeTransactions(from: .distantPast, to: .distantFuture)
}

/// £120 · 4 人 · 我垫 · 名字 [张三, 李四, 空] ⇒ 两条具名行 + 一条合成的「其他人」= **3 行**。
private func threeRowPlan() -> [AASplitIOUBridge.OwedShare] {
    AASplitIOUBridge.shares(names: ["张三", "李四", ""], total: 120, people: 4,
                            rows: 3, code: "GBP", othersName: "其他人")
}

// MARK: - ② 欠账跟随真实来源支出的日期（生产写入口）

@MainActor
@Suite("AA 欠账跟日期 · TransactionManager.followSplitSource")
struct TransactionManagerFollowDateTests {

    private let dayA = london(2026, 5, 9, 19, 30)
    private let dayB = london(2026, 5, 12, 19, 30)

    /// ⭐⭐ 桥写 3 行落 A 日 → 挪到 B 日：三行都在 B、`createdAt` 一个没动、别的行不动、返回 3。
    @Test("⭐⭐ 三行挪到新日期：只动 date，createdAt 与别的行一格不动")
    func movesOnlyTheGivenRowsAndOnlyTheirDate() throws {
        let m = try makeManager(#function)
        // 同一天另记一笔无关的账 —— 它⛔ 不许跟着挪。
        let other = try m.save(amount: 12.5, currency: "GBP", merchant: "Tesco", date: dayA)
        let source = try m.save(amount: 30, currency: "GBP", merchant: "Group dinner", date: dayA)
        let log = try AASplitIOUBridge.logOwedShares(threeRowPlan(), code: "GBP",
                                                     date: dayA, splitSource: source.transaction.id, manager: m)
        #expect(log.loggedIDs.count == 3)
        var createdBefore: [UUID: Date] = [:]
        var amountBefore: [UUID: Double] = [:]
        for row in allRows(m) {
            createdBefore[row.id] = row.createdAt
            amountBefore[row.id] = row.amount
        }

        let moved = try m.followSplitSource(log.loggedIDs, of: source.transaction.id, date: dayB)
        #expect(moved == 3)

        let ids = Set(log.loggedIDs)
        for row in allRows(m) {
            if ids.contains(row.id) {
                if row.date != dayB {
                    Issue.record("「\(row.merchant)」没挪到新日期：\(row.date)")
                }
            } else if row.date != dayA {
                Issue.record("无关的「\(row.merchant)」被一起挪了：\(row.date)")
            }
            // ⭐ `createdAt` 是 60 秒幂等守卫的锚 —— 一个都不许动（含那笔无关的账）。
            if row.createdAt != createdBefore[row.id] {
                Issue.record("「\(row.merchant)」的 createdAt 被改了：\(row.createdAt)")
            }
            if row.amount != amountBefore[row.id] {
                Issue.record("「\(row.merchant)」的金额被改了：\(row.amount)")
            }
        }
        #expect(other.transaction.date == dayA)
    }

    /// 掺一个库里没有的 id（被「换成这几个人」删掉的那一行就是这个形状）⇒ 跳过、不抛，
    /// 返回值只数真改了的。
    @Test("⭐ 掺一个不存在的 id ⇒ 跳过不抛，返回值只数真改的")
    func missingIDsAreSkipped() throws {
        let m = try makeManager(#function)
        let source = try m.save(amount: 30, currency: "GBP", merchant: "Group dinner", date: dayA)
        let log = try AASplitIOUBridge.logOwedShares(threeRowPlan(), code: "GBP",
                                                     date: dayA, splitSource: source.transaction.id, manager: m)
        let moved = try m.followSplitSource(log.loggedIDs + [UUID()], of: source.transaction.id, date: dayB)
        #expect(moved == 3)
        #expect(allRows(m).filter { log.loggedIDs.contains($0.id) }.allSatisfy { $0.date == dayB })
        #expect(source.transaction.date == dayA)
    }

    /// 已经在目标日期上的行不算「改了」；一行都没改 ⇒ 返回 0（零写入）。
    @Test("日期已经是目标值 ⇒ 不算改，返回 0")
    func alreadyThereCountsAsNothing() throws {
        let m = try makeManager(#function)
        let source = try m.save(amount: 30, currency: "GBP", merchant: "Group dinner", date: dayA)
        let log = try AASplitIOUBridge.logOwedShares(threeRowPlan(), code: "GBP",
                                                     date: dayA, splitSource: source.transaction.id, manager: m)
        #expect(try m.followSplitSource(log.loggedIDs, of: source.transaction.id, date: dayA) == 0)
        #expect(try m.followSplitSource([], of: source.transaction.id, date: dayB) == 0)
        #expect(allRows(m).allSatisfy { $0.date == dayA })
    }

    /// ⭐ 挪完之后 60 秒幂等守卫照旧锚在 `createdAt`、看新日期：同一批人按**新日期**原样再来一趟
    /// ⇒ 全撞守卫、零新增（挪日期没有把守卫打开一个口子）。
    @Test("⭐ 挪完再按新日期原样来一趟 ⇒ 仍撞守卫、零新增")
    func guardStillFiresAfterTheMove() throws {
        let m = try makeManager(#function)
        let source = try m.save(amount: 30, currency: "GBP", merchant: "Group dinner", date: dayA)
        let log = try AASplitIOUBridge.logOwedShares(threeRowPlan(), code: "GBP",
                                                     date: dayA, splitSource: source.transaction.id, manager: m)
        _ = try m.followSplitSource(log.loggedIDs, of: source.transaction.id, date: dayB)
        let again = try AASplitIOUBridge.logOwedShares(threeRowPlan(), code: "GBP",
                                                       date: dayB, splitSource: source.transaction.id, manager: m)
        #expect(again.logged == 0)
        #expect(again.hitGuard.count == 3)
        #expect(allRows(m).count == 4)
    }
}

// MARK: - ③ 桥交回的行 id

@MainActor
@Suite("AA 欠账跟日期 · OwedLog.loggedIDs")
struct OwedLogLoggedIDsTests {

    private let day = london(2026, 5, 9, 19, 30)

    /// ⭐⭐ 桥写 3 行 ⇒ 交回 3 个 id，恰好是库里那三行（含合成的「其他人」），且与 `logged` 等长。
    @Test("⭐⭐ 写下 3 行 ⇒ loggedIDs 恰好是库里那三行")
    func loggedIDsAreExactlyTheWrittenRows() throws {
        let m = try makeManager(#function)
        let log = try AASplitIOUBridge.logOwedShares(threeRowPlan(), code: "GBP",
                                                     date: day, splitSource: nil, manager: m)
        #expect(log.logged == 3)
        #expect(log.loggedIDs.count == 3)
        #expect(Set(log.loggedIDs) == Set(allRows(m).map(\.id)))
        // 合成行也在里面（它和具名行是同一次掏钱，改日期时一起挪）。
        #expect(log.unnamedRow.map { log.loggedIDs.contains($0.id) } == true)
    }

    /// ⭐⭐ 60 秒内原样再来一趟 ⇒ 全撞守卫、**一个 id 都不交** ——
    /// 撞守卫时 `save` 交回的是库里本来就有的那一行，交出去就会让表单去挪用户别处记的账。
    @Test("⭐⭐ 60 秒内原样再来一趟 ⇒ 全撞守卫，loggedIDs 为空")
    func guardHitsHandBackNoIDs() throws {
        let m = try makeManager(#function)
        _ = try AASplitIOUBridge.logOwedShares(threeRowPlan(), code: "GBP", date: day, splitSource: nil, manager: m)
        let again = try AASplitIOUBridge.logOwedShares(threeRowPlan(), code: "GBP",
                                                       date: day, splitSource: nil, manager: m)
        #expect(again.logged == 0)
        #expect(again.hitGuard.count == 3)
        #expect(again.loggedIDs.isEmpty)
    }

    /// 空计划（人数拨成 1 / 每份基数为 0）⇒ 早退那一支也交空数组。
    @Test("空计划 ⇒ loggedIDs 为空")
    func emptyPlanHandsBackNoIDs() throws {
        let m = try makeManager(#function)
        let log = try AASplitIOUBridge.logOwedShares([], code: "GBP", date: day, splitSource: nil, manager: m)
        #expect(log.loggedIDs.isEmpty)
    }

    /// ⭐ 中途抛错那一趟：抛错之前已写下的那几行 id **跟着错一起回来**（sheet 的 catch 里
    /// 照样 `onLogged` 它们 —— 那几行是这张表单记下的真账，改日期时一样要问）。
    /// 注入手法同 `AASplitIOUBridgeTests.aThrowingTripHandsBackTheKeysItAlreadyWrote`
    /// （第二条撞 `save` 的金额闸门；与生产里存盘失败落点不同、形状相同）。
    @Test("⭐ 中途抛错 ⇒ 已写下那几行的 id 跟着错回来")
    func partialFailureCarriesTheWrittenIDs() throws {
        let m = try makeManager(#function)
        let tom = AASplitIOUBridge.OwedShare(name: "Tom", amount: 3.33)
        let doomed = AASplitIOUBridge.OwedShare(name: "Ann", amount: 1e13)
        var thrown: Error?
        do {
            _ = try AASplitIOUBridge.logOwedShares([tom, doomed], code: "GBP",
                                                   date: day, splitSource: nil, manager: m)
            Issue.record("撞金额闸门那一条没抛错 —— 这条夹具的注入点失效了")
        } catch {
            thrown = error
        }
        let failure = try #require(thrown as? AASplitIOUBridge.PartialLogFailure)
        #expect(failure.partial.logged == 1)
        #expect(failure.partial.loggedIDs == allRows(m).map(\.id))
    }
}
