//
//  HistoryUndoDuplicateIncomeTests.swift
//  financeTests · v7 引擎 E5 · 撤销也不许造出「同来源、同一天、都在跑」的两条固定进账
//
//  规矩（所有者定）：不许出现两条同来源、同一天（每月几号）、都在跑的固定进账（再来一条就每月进两次、自动存两次）。新建、再开、改日子三个入口在引擎里已经拦了
//  （判据 `IncomeEngine.runningFixedIncome`）；撤销也能造出来 —— 撤「停掉」、撤「删了」、撤「改日子」，恢复回来的那一条可能和后来新加的同一条同时在跑。
//  修法（`HistoryUndoAudit.assess` 的 ②c）：恢复 / 写回之前用同一个判据挡一下，会撞的就撤不了、一行不写；撤销卡摆出来之前也要先判（`propose_undo` 先问审计）。
//  话：点名「让另一条在跑的那条回执」（`changedRefusal` 的句式）；找不到那条（另一条在这条回执之前就在跑）⇒ 照抄 28 进账档撞上时那一句。
//  固定账单（支出）没有「不许两条」的规矩，不拦。
//
//  世界：空库（`E5World(fixture: false)`）。f、g 要先有两条同来源同一天都在跑的固定进账：`BillsEngine.add` / `update(day:)` / `resume` 的守卫（`Refusal.duplicateFixedIncome`）会拦，
//  所以用 `DupStory.addIncomeBypassingTheDuplicateGuard` 造 —— 故意绕过守卫，只为造出合流前后都造得出的重复状态（旧库里本来就可能有）。
//
//  a  撤「停掉」：工资（20 号）停掉、之后又加一条同来源 20 号的 ⇒ 撤停撤不了、一行不写，话点名「加了固定进账 …」那条（中英逐字）。a2 不撞：后加的是 25 号 ⇒ 撤得了、两条都在跑。
//  b  撤「删了」：删掉再加一条同来源同一天的 ⇒ 撤删撤不了。b2 不撞：后加的是别的来源（转账）⇒ 撤得了。
//  c  撤「改日子」：20 号改成 25 号，之后又加一条 20 号的 ⇒ 撤改日子撤不了。c2 不撞：之后加的是 15 号 ⇒ 撤得了。
//  d  后来那条（「加了固定进账」）已经撤掉了 ⇒ 不撞，撤停撤得了。
//  e  固定账单（支出）同样的「停掉 → 又加一条同名同天 → 撤停」⇒ 不拦。
//  f  退一步那一句：另一条在这条回执之前就在跑（绕过 add 的守卫造出来）⇒ 撤不了，话是照抄的那一句（中英逐字）。
//  g  只挡撤销造出来的：这一条现在已经是同来源、同一天、在跑的（撤它的一次改价）⇒ 不挡。
//  h  一次撤一组（后记的先撤）：当作已撤的那条「加了固定进账」不算，整组撤得了。
//
//  夹具里不用真公司名。⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
private enum DupStory {

    static func pin(_ date: Date) { StreetClock.now = { date } }

    /// 加一条每月 `day` 号的固定进账（来源默认工资），回它的 id 和「加了固定进账 …」那条回执。
    static func addIncome(_ w: E5World, name: String, day: Int, source: IncomeSource = .salary,
                          at date: Date) throws -> (id: UUID, record: ChangeRecord) {
        pin(date)
        let record = try BillsEngine.add(name: name, amount: 3200, currency: "GBP", day: day, shop: nil,
                                         income: source, context: w.ctx, now: date)
        let id = try #require(record.entityIDs.first)
        return (id, record)
    }

    /// 加一条每月 `day` 号的固定进账，**故意绕过** `BillsEngine.add` 的守卫（同来源同一天已有一条在跑时 `add` 抛 `duplicateFixedIncome`），
    /// 只为造出「合流前后都造得出」的重复状态：先用 `add` 加在隔壁一天（`day + 1`，不撞），再直接改模型字段把它挪到 `day`
    /// （`anchorDay`、`nextDueDate` 改成同一个月里 `day` 号那天的 06:00，即同一天的下一张）、`save()`。回它的 id。
    static func addIncomeBypassingTheDuplicateGuard(_ w: E5World, name: String, day: Int, source: IncomeSource = .salary,
                                                    at date: Date) throws -> UUID {
        let added = try addIncome(w, name: name, day: day + 1, source: source, at: date)
        let row = try bill(w, added.id)
        row.anchorDay = day
        row.nextDueDate = BankKit.occurrence(inMonthOf: row.nextDueDate, day: day)
        try w.ctx.save()
        return added.id
    }

    static func bill(_ w: E5World, _ id: UUID) throws -> RecurringTemplate {
        try #require(BillsEngine.bill(id: id, context: w.ctx), "模板不在库里")
    }

    /// 库里在跑的固定进账条数。
    static func runningIncomeCount(_ w: E5World) -> Int {
        let rows: [RecurringTemplate] = w.templates.filter { BillsEngine.isIncome($0) && $0.isActive }
        return rows.count
    }
}

@Suite(.v7Serial) @MainActor
struct HistoryUndoDuplicateIncomeTests {

    // MARK: a

    @Test("a 撤「停掉」：工资 20 号停掉、之后又加一条同来源 20 号的 ⇒ 撤停撤不了、一行不写，话点名「加了固定进账 …」那条（中英逐字）")
    func a_undoStopWhenAnotherIsRunning() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let first = try DupStory.addIncome(w, name: "UT3 公司", day: 20, at: e5Date(2026, 10, 25, 9, 0))
        DupStory.pin(e5Date(2026, 11, 10, 9, 0))
        let stop = try BillsEngine.stop(try DupStory.bill(w, first.id), context: w.ctx, now: e5Date(2026, 11, 10, 9, 0))
        let second = try DupStory.addIncome(w, name: "UT3 新公司", day: 20, at: e5Date(2026, 11, 12, 9, 0))

        let refusal = try W4UndoKit.expectRefused(w.ctx, stop, reason: .changedLater)
        #expect(refusal.laterRecordID == second.record.id, "拒绝时点名的回执不是「加了固定进账 UT3 新公司」那条")
        #expect(refusal.objectID == first.id, "拒绝时点名的对象不是要恢复的那条固定进账")
        #expect(refusal.zh == "这条固定进账之后又被改过（「加了固定进账 UT3 新公司 +£3,200.…」），先撤那一条。", "中文那句是「\(refusal.zh)」")
        #expect(refusal.en == "That fixed income was changed since (\"Added fixed income UT3 …\"). Undo that one first.", "英文那句是「\(refusal.en)」")
        let firstNow = try DupStory.bill(w, first.id)
        #expect(firstNow.isActive == false, "拒绝之后那条停着的又被开了")
        #expect(DupStory.runningIncomeCount(w) == 1, "拒绝之后在跑的固定进账有 \(DupStory.runningIncomeCount(w)) 条，预期 1")
    }

    @Test("a2（不撞）后加的那条是 25 号 ⇒ 撤停撤得了、两条都在跑")
    func a2_undoStopWhenTheOtherIsOnAnotherDay() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let first = try DupStory.addIncome(w, name: "UT3 公司", day: 20, at: e5Date(2026, 10, 25, 9, 0))
        DupStory.pin(e5Date(2026, 11, 10, 9, 0))
        let stop = try BillsEngine.stop(try DupStory.bill(w, first.id), context: w.ctx, now: e5Date(2026, 11, 10, 9, 0))
        _ = try DupStory.addIncome(w, name: "UT3 新公司", day: 25, at: e5Date(2026, 11, 12, 9, 0))

        let can = HistoryEngine.canUndo(stop, context: w.ctx)
        #expect(can, "后加的是 25 号：canUndo(停) 该为 true；拒绝的话 \(HistoryEngine.undoRefusal(stop, context: w.ctx)?.zh ?? "-")")
        guard can else { return }
        try HistoryEngine.undo(stop, context: w.ctx)
        #expect(try DupStory.bill(w, first.id).isActive, "撤停之后那条该在跑")
        #expect(DupStory.runningIncomeCount(w) == 2, "撤停之后在跑的固定进账有 \(DupStory.runningIncomeCount(w)) 条，预期 2")
    }

    // MARK: b

    @Test("b 撤「删了」：工资 20 号删掉、之后又加一条同来源 20 号的 ⇒ 撤删撤不了、一行不写，点名「加了固定进账 …」那条")
    func b_undoDeleteWhenAnotherIsRunning() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let first = try DupStory.addIncome(w, name: "UT3 公司", day: 20, at: e5Date(2026, 10, 25, 9, 0))
        DupStory.pin(e5Date(2026, 11, 10, 9, 0))
        let delete = try BillsEngine.delete(try DupStory.bill(w, first.id), context: w.ctx)
        let second = try DupStory.addIncome(w, name: "UT3 新公司", day: 20, at: e5Date(2026, 11, 12, 9, 0))

        let refusal = try W4UndoKit.expectRefused(w.ctx, delete, reason: .changedLater)
        #expect(refusal.laterRecordID == second.record.id, "拒绝时点名的回执不是「加了固定进账 UT3 新公司」那条")
        #expect(BillsEngine.bill(id: first.id, context: w.ctx) == nil, "拒绝之后删掉的那条又回来了")
        #expect(DupStory.runningIncomeCount(w) == 1, "拒绝之后在跑的固定进账有 \(DupStory.runningIncomeCount(w)) 条，预期 1")
    }

    @Test("b2（不撞）后加的是别的来源（转账）⇒ 撤删撤得了")
    func b2_undoDeleteWhenTheOtherIsAnotherSource() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let first = try DupStory.addIncome(w, name: "UT3 公司", day: 20, at: e5Date(2026, 10, 25, 9, 0))
        DupStory.pin(e5Date(2026, 11, 10, 9, 0))
        let delete = try BillsEngine.delete(try DupStory.bill(w, first.id), context: w.ctx)
        _ = try DupStory.addIncome(w, name: "UT3 汇款", day: 20, source: .transfer, at: e5Date(2026, 11, 12, 9, 0))

        let can = HistoryEngine.canUndo(delete, context: w.ctx)
        #expect(can, "后加的是转账：canUndo(删) 该为 true；拒绝的话 \(HistoryEngine.undoRefusal(delete, context: w.ctx)?.zh ?? "-")")
        guard can else { return }
        try HistoryEngine.undo(delete, context: w.ctx)
        #expect(BillsEngine.bill(id: first.id, context: w.ctx)?.isActive == true, "撤删之后那条该回来、在跑")
        #expect(DupStory.runningIncomeCount(w) == 2, "撤删之后在跑的固定进账有 \(DupStory.runningIncomeCount(w)) 条，预期 2")
    }

    // MARK: c

    @Test("c 撤「改日子」：20 号改成 25 号、之后又加一条 20 号的 ⇒ 撤改日子撤不了、一行不写，点名「加了固定进账 …」那条")
    func c_undoChangeDayWhenAnotherIsRunning() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let first = try DupStory.addIncome(w, name: "UT3 公司", day: 20, at: e5Date(2026, 10, 25, 9, 0))
        DupStory.pin(e5Date(2026, 11, 10, 9, 0))
        let edit = try BillsEngine.update(try DupStory.bill(w, first.id), day: 25, context: w.ctx, now: e5Date(2026, 11, 10, 9, 0))
        let second = try DupStory.addIncome(w, name: "UT3 新公司", day: 20, at: e5Date(2026, 11, 12, 9, 0))
        try #require(try DupStory.bill(w, first.id).anchorDay == 25, "前提：改日子之后每月 25 号")

        let refusal = try W4UndoKit.expectRefused(w.ctx, edit, reason: .changedLater)
        #expect(refusal.laterRecordID == second.record.id, "拒绝时点名的回执不是「加了固定进账 UT3 新公司」那条")
        #expect(try DupStory.bill(w, first.id).anchorDay == 25, "拒绝之后那条的日子被改回去了")
        #expect(DupStory.runningIncomeCount(w) == 2, "拒绝之后在跑的固定进账有 \(DupStory.runningIncomeCount(w)) 条，预期 2")
    }

    @Test("c2（不撞）之后加的是 15 号（既不是 20 号也不是 25 号）⇒ 撤改日子撤得了")
    func c2_undoChangeDayWhenTheOtherIsOnAnUnrelatedDay() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let first = try DupStory.addIncome(w, name: "UT3 公司", day: 20, at: e5Date(2026, 10, 25, 9, 0))
        DupStory.pin(e5Date(2026, 11, 10, 9, 0))
        let edit = try BillsEngine.update(try DupStory.bill(w, first.id), day: 25, context: w.ctx, now: e5Date(2026, 11, 10, 9, 0))
        _ = try DupStory.addIncome(w, name: "UT3 新公司", day: 15, at: e5Date(2026, 11, 12, 9, 0))

        let can = HistoryEngine.canUndo(edit, context: w.ctx)
        #expect(can, "之后加的是 15 号：canUndo(改日子) 该为 true；拒绝的话 \(HistoryEngine.undoRefusal(edit, context: w.ctx)?.zh ?? "-")")
        guard can else { return }
        try HistoryEngine.undo(edit, context: w.ctx)
        #expect(try DupStory.bill(w, first.id).anchorDay == 20, "撤改日子之后该回到 20 号")
        #expect(DupStory.runningIncomeCount(w) == 2, "撤改日子之后在跑的固定进账有 \(DupStory.runningIncomeCount(w)) 条，预期 2")
    }

    // MARK: d

    @Test("d 后来那条（「加了固定进账」）已经撤掉了 ⇒ 不撞，撤停撤得了、只剩恢复的那条在跑")
    func d_theOtherWasAlreadyUndone() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let first = try DupStory.addIncome(w, name: "UT3 公司", day: 20, at: e5Date(2026, 10, 25, 9, 0))
        DupStory.pin(e5Date(2026, 11, 10, 9, 0))
        let stop = try BillsEngine.stop(try DupStory.bill(w, first.id), context: w.ctx, now: e5Date(2026, 11, 10, 9, 0))
        let second = try DupStory.addIncome(w, name: "UT3 新公司", day: 20, at: e5Date(2026, 11, 12, 9, 0))
        #expect(HistoryEngine.canUndo(stop, context: w.ctx) == false, "前提：另一条在跑时撤停撤不了")
        DupStory.pin(e5Date(2026, 11, 13, 9, 0))
        try HistoryEngine.undo(second.record, context: w.ctx)

        let can = HistoryEngine.canUndo(stop, context: w.ctx)
        #expect(can, "后加的那条撤掉之后 canUndo(停) 该为 true；拒绝的话 \(HistoryEngine.undoRefusal(stop, context: w.ctx)?.zh ?? "-")")
        guard can else { return }
        try HistoryEngine.undo(stop, context: w.ctx)
        #expect(try DupStory.bill(w, first.id).isActive, "撤停之后那条该在跑")
        #expect(DupStory.runningIncomeCount(w) == 1, "撤停之后在跑的固定进账有 \(DupStory.runningIncomeCount(w)) 条，预期 1")
    }

    // MARK: e

    @Test("e 固定账单（支出）同样的「停掉 → 又加一条同名同天 → 撤停」⇒ 不拦（账单没有「不许两条」的规矩）")
    func e_fixedBillsAreNotBlocked() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        DupStory.pin(e5Date(2026, 10, 25, 9, 0))
        let added = try BillsEngine.add(name: "UT3 订阅", amount: 9.99, currency: "GBP", day: 6, shop: nil,
                                        context: w.ctx, now: e5Date(2026, 10, 25, 9, 0))
        let id = try #require(added.entityIDs.first)
        DupStory.pin(e5Date(2026, 11, 10, 9, 0))
        let stop = try BillsEngine.stop(try DupStory.bill(w, id), context: w.ctx, now: e5Date(2026, 11, 10, 9, 0))
        DupStory.pin(e5Date(2026, 11, 12, 9, 0))
        _ = try BillsEngine.add(name: "UT3 订阅", amount: 9.99, currency: "GBP", day: 6, shop: nil,
                                context: w.ctx, now: e5Date(2026, 11, 12, 9, 0))

        let can = HistoryEngine.canUndo(stop, context: w.ctx)
        #expect(can, "固定账单同名同天：canUndo(停) 该为 true；拒绝的话 \(HistoryEngine.undoRefusal(stop, context: w.ctx)?.zh ?? "-")")
        guard can else { return }
        try HistoryEngine.undo(stop, context: w.ctx)
        #expect(try DupStory.bill(w, id).isActive, "撤停之后那条该在跑")
    }

    // MARK: f

    /// 另一条在这条回执**之前**就在跑（回执里找不到让它在跑的那条）⇒ 退一步用 28 进账档撞上时那一句（`BillCopy.incomeBubble(.duplicate)` 的原文，逐字照抄进审计）。
    @Test("f 退一步那一句：先有两条同来源同一天都在跑的（绕过 add 的守卫造），停掉其中一条、再撤停 ⇒ 撤不了，话是照抄 28 进账档那一句（中英逐字）")
    func f_theOtherWasAlreadyRunningBeforeTheStop() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let first = try DupStory.addIncome(w, name: "UT3 公司", day: 20, at: e5Date(2026, 10, 25, 9, 0))
        _ = try DupStory.addIncomeBypassingTheDuplicateGuard(w, name: "UT3 新公司", day: 20, at: e5Date(2026, 10, 26, 9, 0))
        DupStory.pin(e5Date(2026, 11, 10, 9, 0))
        let stop = try BillsEngine.stop(try DupStory.bill(w, first.id), context: w.ctx, now: e5Date(2026, 11, 10, 9, 0))

        let refusal = try W4UndoKit.expectRefused(w.ctx, stop, reason: .changedLater)
        #expect(refusal.laterRecordID == nil, "这一种没有「让另一条在跑的那条回执」可点名")
        #expect(refusal.objectID == first.id, "拒绝时点名的对象不是要恢复的那条固定进账")
        #expect(refusal.zh == "已经有一条一样的在跑了：同一个来源、同一天只留一条。要改金额、日子，去改下面那一条。", "中文那句是「\(refusal.zh)」")
        #expect(refusal.en == "One like this is already running: same source, same day, only one is kept. To change the amount or day, edit the one below.",
                "英文那句是「\(refusal.en)」")
        #expect(try DupStory.bill(w, first.id).isActive == false, "拒绝之后那条停着的又被开了")
    }

    // MARK: g

    @Test("g 只挡撤销造出来的：同来源同一天已经有两条在跑（绕过 add 的守卫造），撤其中一条的改价 ⇒ 不挡（那不是这次撤销造的）")
    func g_onlyDuplicatesCreatedByTheUndoAreBlocked() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let first = try DupStory.addIncome(w, name: "UT3 公司", day: 20, at: e5Date(2026, 10, 25, 9, 0))
        _ = try DupStory.addIncomeBypassingTheDuplicateGuard(w, name: "UT3 新公司", day: 20, at: e5Date(2026, 10, 26, 9, 0))
        DupStory.pin(e5Date(2026, 11, 10, 9, 0))
        let edit = try BillsEngine.update(try DupStory.bill(w, first.id), amount: 3500, context: w.ctx, now: e5Date(2026, 11, 10, 9, 0))

        let can = HistoryEngine.canUndo(edit, context: w.ctx)
        #expect(can, "这一条现在就已经和另一条同来源同一天在跑：撤改价不是撤销造出来的重复，不该挡；拒绝的话 \(HistoryEngine.undoRefusal(edit, context: w.ctx)?.zh ?? "-")")
        guard can else { return }
        try HistoryEngine.undo(edit, context: w.ctx)
        #expect(abs(e5Cents(try DupStory.bill(w, first.id).amount)) == 320000, "撤改价之后金额该回到 3200")
    }

    // MARK: h

    @Test("h 一次撤一组（后记的先撤，比它新的当作已撤）：当作已撤的那条「加了固定进账」不算，整组撤得了")
    func h_groupUndoIgnoresTheNewerMemberThatWillGoFirst() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let first = try DupStory.addIncome(w, name: "UT3 公司", day: 20, at: e5Date(2026, 10, 25, 9, 0))
        DupStory.pin(e5Date(2026, 11, 10, 9, 0))
        let stop = try BillsEngine.stop(try DupStory.bill(w, first.id), context: w.ctx, now: e5Date(2026, 11, 10, 9, 0))
        let second = try DupStory.addIncome(w, name: "UT3 新公司", day: 20, at: e5Date(2026, 11, 12, 9, 0))

        let refusal = HistoryEngine.groupRefusal([stop, second.record], context: w.ctx)
        #expect(refusal == nil, "整组（停掉、加了固定进账）倒着撤：后加的先撤，停掉再撤得了；拒绝的话 \(refusal?.zh ?? "-")")
        #expect(HistoryEngine.canUndo(stop, context: w.ctx) == false, "单撤停掉（后加的那条没撤）仍该撤不了")
    }
}
