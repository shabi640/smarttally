//
//  HistoryUndoTests.swift
//  financeTests · v7 引擎 E5 —— 回执的撤销执行器（HistoryEngine+Undo）与 52 屏的读口（HistoryEngine+Query）
//
//  每种 UndoOp 至少一例往返：载荷尽量用真引擎产出（E1 收摊 / 重开 / 改结账日、E2 合并 / 改名 / 开店 / 排序 / 定额度 /
//  关店 / 电力），E3 / E4 / E6 的写法本分支没有，就照契约手写载荷（模板 / 金库目标 / 保修 / 街上的东西）；规则三种 op 在 RulesEngineTests。
//  数字来源：FIXTURE.md §1（今天 3 张、1,318 章、86 封）、§3（回执 20 条：掌柜 8 · 我 9 · 自动 3，记了星巴克之后 9 · 8 · 3，最早 11.18；
//  排保修提醒 / 灯串亮段两条不可撤销、「合并 宠物铺 → 日用铺」已撤销）、§5（房租 / 电费两条模板指向房子）、§7（保修柜）。
//  跑法：`bash scripts/v7/test.sh financeTests/HistoryUndoTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.serialized, .v7Serial)
@MainActor
struct HistoryUndoTests {

    // MARK: - 小票与章（总控 11-09：章往哪走只看 ops）

    @Test func undoingADeleteRestoresTheRowAndPutsTheStampsBack() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let amazon = try #require(w.tx(MockupFixture.IDs.yesterdayAmazon))
        let snapshot = TransactionSnapshot(amazon)
        let stamps = w.stampCount
        let (record, ids) = try w.deleteReceipt(amazon)
        #expect(ids.count == 1)
        #expect(record.awardIDs == ids)                                  // 章 id 同时在 awardIDs …
        if case .restoreAwards(let restored)? = record.undoPlan?.ops.last {
            #expect(restored == ids)                                     // … 和 .restoreAwards 里
        } else {
            Issue.record("删小票的载荷最后一条应是 restoreAwards")
        }
        #expect(w.tx(MockupFixture.IDs.yesterdayAmazon) == nil)
        #expect(w.stampCount == stamps - 1)
        #expect(HistoryEngine.canUndo(record))
        w.log.clear()

        let undoRecord = try HistoryEngine.undo(record, context: w.ctx)
        let back = try #require(w.tx(MockupFixture.IDs.yesterdayAmazon))
        #expect(TransactionSnapshot(back) == snapshot)                   // 整行原样回来，同 id
        #expect(w.awards.filter { ids.contains($0.id) }.allSatisfy { $0.revokedAt == nil })   // 章放回来
        #expect(w.stampCount == stamps)
        #expect(record.undoneAt == MockupFixture.now)
        #expect(!HistoryEngine.canUndo(record))
        #expect(undoRecord.changeKind == .undo)
        #expect(undoRecord.changeActor == .me)
        #expect(!undoRecord.undoable)
        #expect(undoRecord.titleZh == "撤销了 \(record.titleZh)")
        #expect(undoRecord.entityIDs.first == record.id)
        #expect(w.log.names.contains("written:\(back.id)"))
        #expect(w.log.names.contains("awards"))
        #expect(w.log.names.last == "history")

        // 写了一句的小票：两个章都放回来，不多发。
        let (fresh, _) = try w.addReceipt(4.60, shop: "Coffee", merchant: "星巴克", note: "早上的拿铁")
        #expect(w.stampCount == stamps + 2)
        let (deleteFresh, freshIDs) = try w.deleteReceipt(fresh)
        #expect(freshIDs.count == 2)
        #expect(w.stampCount == stamps)
        try HistoryEngine.undo(deleteFresh, context: w.ctx)
        #expect(w.awards.filter { freshIDs.contains($0.id) }.allSatisfy { $0.revokedAt == nil })
        #expect(w.stampCount == stamps + 2)
    }

    @Test func undoingANewReceiptDeletesItAndRevokesItsStamps() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let tfl = try w.fixtureRecord("记了 TfL £6.70")
        let ids = tfl.awardIDs
        #expect(!ids.isEmpty)
        let today = StampEngine.todayStamps(context: w.ctx)
        #expect(today == 3)                                              // 01 屏「3 个章」
        w.log.clear()
        try HistoryEngine.undo(tfl, context: w.ctx)
        #expect(w.tx(MockupFixture.IDs.todayTfL) == nil)
        #expect(w.awards.filter { ids.contains($0.id) }.allSatisfy { $0.revokedAt != nil })   // 撤销新记 → 章收回
        #expect(StampEngine.todayStamps(context: w.ctx) == today - ids.count)
        #expect(w.log.names.contains("deleted:\(MockupFixture.IDs.todayTfL)"))
        #expect(w.log.names.contains("awards"))

        // 测试里新记的一张（章 + 写一句的章）撤销 → 两个都收回。
        let (_, record) = try w.addReceipt(3.20, shop: "Coffee", merchant: "Pret", note: "和同事")
        let fresh = record.awardIDs
        #expect(fresh.count == 2)
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(w.awards.filter { fresh.contains($0.id) }.allSatisfy { $0.revokedAt != nil })
    }

    @Test func awardIDsAloneNeverMoveStamps() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let (t, _) = try w.addReceipt(6.70, shop: "Travel", merchant: "TfL")
        let before = TransactionSnapshot(t)
        t.note = "加班"
        StreetEvents.post(.receiptPatched(t), context: w.ctx)            // StampEngine：写了一句再一章
        let noteStamp = try #require(w.awards(of: t.id).first {
            $0.kind == AwardKind.noteStamp.rawValue && $0.revokedAt == nil
        })
        let record = try HistoryEngine.record(kind: .editNote, actor: .me, title: ("改备注", "Edited note"),
                                              undo: UndoPlan(.patchTransaction(before: before)),
                                              entityIDs: [t.id], awardIDs: [noteStamp.id], context: w.ctx)
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(t.note == nil)
        #expect(noteStamp.revokedAt == nil)                              // 载荷里没有 .revokeAwards：awardIDs 里的章不动
    }

    @Test func editAmountUndoKeepsStamps() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let amazon = try #require(w.tx(MockupFixture.IDs.yesterdayAmazon))
        let stamps = w.stampCount
        let record = try w.patchReceipt(amazon) { $0.amount = 5.90 }    // 60 屏「少了小数点？」
        #expect(e5Cents(amazon.amount) == 590)
        w.log.clear()
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(e5Cents(amazon.amount) == 5900)
        #expect(w.stampCount == stamps)                                  // 改金额 · 章不动
        #expect(w.log.names.contains("patched:\(amazon.id)"))
    }

    // MARK: - R3：billID / taxNote 跟着小票快照走

    @Test func billIDAndTaxNoteRideTheTransactionSnapshot() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let (t, _) = try w.addReceipt(1200, shop: "Home", merchant: "房租")
        let billID = MockupFixture.IDs.billRent
        t.billID = billID
        t.taxNote = "房东发票"
        try w.ctx.save()
        let snapshot = TransactionSnapshot(t)
        #expect(snapshot.billID == billID)
        #expect(snapshot.taxNote == "房东发票")

        // 改（patchTransaction）：两格改掉 → 撤销 → 原样回来。
        let patched = try w.patchReceipt(t, kind: .editNote) {
            $0.taxNote = "改过的"
            $0.billID = nil
        }
        #expect(t.taxNote == "改过的")
        try HistoryEngine.undo(patched, context: w.ctx)
        #expect(t.billID == billID)
        #expect(t.taxNote == "房东发票")

        // 删（restoreTransaction）→ 撤销：整行连这两格原样回来，同 id。
        let id = t.id
        let (deleted, _) = try w.deleteReceipt(t)
        #expect(w.tx(id) == nil)
        try HistoryEngine.undo(deleted, context: w.ctx)
        let back = try #require(w.tx(id))
        #expect(TransactionSnapshot(back) == snapshot)
        #expect(back.billID == billID)
        #expect(back.taxNote == "房东发票")
    }

    @Test func payloadsWrittenBeforeR3StillDecodeAndUndo() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let (t, _) = try w.addReceipt(24.5, shop: "Food", merchant: "Nando's", note: "和同事")
        let before = TransactionSnapshot(t)
        // R3 之前的载荷长这样：快照里没有 billID / taxNote 两个键（照今天的编码删掉这两个键来造）。
        let modern = try JSONEncoder().encode(UndoPlan(.patchTransaction(before: before)))
        #expect(String(decoding: modern, as: UTF8.self).contains("\"taxNote\"") == false)   // nil 的可选格本来就不编码
        t.billID = MockupFixture.IDs.billRent
        t.taxNote = "和客户吃饭"
        let withValues = try JSONEncoder().encode(UndoPlan(.patchTransaction(before: TransactionSnapshot(t))))
        #expect(String(decoding: withValues, as: UTF8.self).contains("\"taxNote\""))
        let legacy = try v7StrippingJSONKeys(["billID", "taxNote"], from: withValues)
        #expect(String(decoding: legacy, as: UTF8.self).contains("\"taxNote\"") == false)
        let plan = try JSONDecoder().decode(UndoPlan.self, from: legacy)
        guard case .patchTransaction(let old)? = plan.ops.first else {
            Issue.record("旧载荷的第一步应是 patchTransaction")
            return
        }
        #expect(old.id == t.id)
        #expect(old.merchant == "Nando's")
        #expect(old.billID == nil)
        #expect(old.taxNote == nil)
        // 拿这份旧载荷记一条回执再撤销：执行得了，两格回到「那时候还没有」= nil，别的字段照快照。
        try w.ctx.save()
        let record = try HistoryEngine.record(kind: .editNote, actor: .me, title: ("旧载荷", "legacy"), undo: plan,
                                              entityIDs: [t.id], context: w.ctx)
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(t.billID == nil)
        #expect(t.taxNote == nil)
        #expect(t.note == "和同事")
    }

    // MARK: - 撤销的边界

    @Test func undoTwiceAndNonUndoableRecordsThrow() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let tfl = try w.fixtureRecord("记了 TfL £6.70")
        try HistoryEngine.undo(tfl, context: w.ctx)
        #expect(throws: HistoryEngine.UndoError.alreadyUndone) {
            try HistoryEngine.undo(tfl, context: w.ctx)
        }
        let reminder = try w.fixtureRecord("排好保修提醒 · 洗衣机")
        #expect(!HistoryEngine.canUndo(reminder))
        #expect(throws: HistoryEngine.UndoError.notUndoable) {
            try HistoryEngine.undo(reminder, context: w.ctx)
        }
        let merged = try w.fixtureRecord("合并 宠物铺 → 日用铺")             // 夹具里已撤销的那条
        #expect(!HistoryEngine.canUndo(merged))
        #expect(throws: HistoryEngine.UndoError.alreadyUndone) {
            try HistoryEngine.undo(merged, context: w.ctx)
        }
        let undoRecord = try w.latest(.undo)
        #expect(!HistoryEngine.canUndo(undoRecord))
        #expect(throws: HistoryEngine.UndoError.notUndoable) {
            try HistoryEngine.undo(undoRecord, context: w.ctx)
        }
    }

    @Test func customOpIsUnsupportedAndNothingRuns() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let coffee = try w.shop("Coffee")
        var before = CategorySnapshot(coffee)
        before.monthlyLimit = 999
        let record = try w.record(.setLimit, .patchCategory(before: before), .custom(kind: "mystery", json: "{}"))
        #expect(!HistoryEngine.canUndo(record))
        #expect(throws: HistoryEngine.UndoError.unsupported("mystery")) {
            try HistoryEngine.undo(record, context: w.ctx)
        }
        #expect(record.undoneAt == nil)
        #expect(coffee.monthlyLimit == 120)                              // 一条 op 都没执行
    }

    @Test func everyUndoableFixtureRecordUndoesCleanly() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let undoable = w.records.filter { HistoryEngine.canUndo($0) }
        #expect(undoable.count == 17)                                    // 20 − 两条不可撤销 − 一条已撤销
        // FX-C（2026-11-11）：夹具里 Sam 那张 AA 欠条已经结清（还款按人分过去），撤「AA · Nando's £96」会删掉它、还款行落单 →
        // 拒绝（用户 2026-10-01 裁定：结清过的欠账不删）。其余 16 条照旧撤得干净；AA 没收过钱时一起撤的那一半见 AIFXCUndoCollisionTests。
        let aa = try w.fixtureRecord("AA · Nando's £96")
        #expect(!HistoryEngine.canUndo(aa, context: w.ctx))
        for record in undoable {                                         // 新的先撤
            do {
                try HistoryEngine.undo(record, context: w.ctx)
            } catch HistoryEngine.UndoError.conflict where record.id == aa.id {
                continue
            } catch {
                Issue.record("撤销失败：\(record.titleZh) — \(error)")
            }
        }
        #expect(aa.undoneAt == nil)
        #expect(HistoryEngine.summary(context: w.ctx).undone == 17)
        #expect(w.tx(MockupFixture.IDs.todayStarbucks) == nil)
        #expect(w.tx(MockupFixture.IDs.aaMine) != nil)                   // AA 那条没撤：小票和三张欠条都还在
        #expect(w.tx(MockupFixture.IDs.iouMing) != nil)
        #expect(w.tx(MockupFixture.IDs.claimUber)?.entryKind == nil)     // 报销挪回出行铺
        #expect(w.dayClose("2026-11-22") == nil)
        #expect(w.dayClose("2026-11-21") == nil)
        #expect(try w.shop("Coffee").monthlyLimit == 100)                // 「改额度 £100 → £120」退回 100
        #expect(StampEngine.todayStamps(context: w.ctx) == 0)
    }

    // MARK: - 收摊（E1）

    @Test func undoingACloseRemovesTheSlipAndRevokesTheSeal() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let seals = w.sealCount
        #expect(seals == 86)
        let (_, seal) = try DayCloseEngine.close(dayKey: "2026-11-23", context: w.ctx)
        #expect(w.sealCount == seals + 1)
        let record = try w.latest(.closeDay)
        w.log.clear()
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(w.dayClose("2026-11-23") == nil)
        #expect(w.awards.first { $0.id == seal.id }?.revokedAt != nil)
        #expect(w.sealCount == seals)
        #expect(w.log.names.contains("dayReopened:2026-11-23"))
        #expect(w.log.names.contains("awards"))
    }

    @Test func undoingAReopenBringsTheSameSlipAndSealBack() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let original = try #require(w.dayClose("2026-11-22"))
        let originalID = original.id
        let sealID = try #require(original.sealAwardID)
        let seals = w.sealCount
        try DayCloseEngine.reopen(dayKey: "2026-11-22", context: w.ctx)
        #expect(w.dayClose("2026-11-22") == nil)
        #expect(w.sealCount == seals - 1)
        let record = try w.latest(.reopenDay)
        w.log.clear()
        try HistoryEngine.undo(record, context: w.ctx)
        let back = try #require(w.dayClose("2026-11-22"))
        #expect(back.id == originalID)
        #expect(w.awards.first { $0.id == sealID }?.revokedAt == nil)
        #expect(w.sealCount == seals)
        #expect(w.log.names.contains("dayClosed:2026-11-22"))
    }

    @Test func undoingAReopenAfterClosingAgainConflictsAndRollsBack() throws {
        let w = try E5World()
        defer { w.tearDown() }
        try DayCloseEngine.reopen(dayKey: "2026-11-22", context: w.ctx)
        let reopen = try w.latest(.reopenDay)
        try DayCloseEngine.close(dayKey: "2026-11-22", context: w.ctx)   // 又收了一次（新的一张）
        let againID = try #require(w.dayClose("2026-11-22")).id
        let seals = w.sealCount
        expectConflict { try HistoryEngine.undo(reopen, context: w.ctx) }
        #expect(reopen.undoneAt == nil)
        #expect(w.dayClose("2026-11-22")?.id == againID)
        #expect(w.closes.filter { $0.dayKey == "2026-11-22" }.count == 1)
        #expect(w.sealCount == seals)                                    // 先执行的 restoreAwards 也一起回滚
    }

    // MARK: - 店（E2）

    @Test func undoingAMergeMovesEveryReceiptBack() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let coffee = try w.shop("Coffee"), food = try w.shop("Food")
        let coffeeIDs = Set(w.transactions.filter { $0.category == "Coffee" }.map(\.id))
        let ruleIDs = Set(w.rules.filter { $0.category == "Coffee" }.map(\.id))
        #expect(ruleIDs.count == 3)                                      // 星巴克 · Costa · Pret
        let record = try ShopsEngine.merge(coffee, into: food, context: w.ctx)
        #expect(!w.transactions.contains { $0.category == "Coffee" })
        #expect(coffee.isClosed)
        #expect(coffee.monthlyLimit == nil)
        w.log.clear()
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(Set(w.transactions.filter { $0.category == "Coffee" }.map(\.id)) == coffeeIDs)
        #expect(Set(w.rules.filter { $0.category == "Coffee" }.map(\.id)) == ruleIDs)
        let back = try w.shop("Coffee")
        #expect(back.id == coffee.id)
        #expect(!back.isClosed)
        #expect(back.closedAt == nil)
        #expect(back.monthlyLimit == 120)
        #expect(w.log.names.contains("shops"))
        #expect(w.log.names.contains("limit:Coffee"))
    }

    @Test func undoingARenameBringsTheNameBackEverywhere() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let home = try w.shop("Home")
        let id = home.id
        let receiptIDs = Set(w.transactions.filter { $0.category == "Home" }.map(\.id))
        let templateIDs = Set(w.templates.filter { $0.categoryName == "Home" }.map(\.id))
        let warrantyIDs = Set(w.warranties.filter { $0.shopName == "Home" }.map(\.id))
        let ruleIDs = Set(w.rules.filter { $0.category == "Home" }.map(\.id))
        #expect(templateIDs.count == 2)                                  // 房租 · 电费
        #expect(warrantyIDs.count == 3)                                  // 洗衣机 · 吸尘器 · 电饭煲
        #expect(w.statements.contains { $0.lines.contains { $0.shop == "Home" } })

        let record = try ShopsEngine.rename(home, to: "家", context: w.ctx)
        #expect(w.statements.contains { $0.lines.contains { $0.shop == "家" } })
        let (later, _) = try w.addReceipt(9.99, shop: "家", merchant: "IKEA")   // 改名之后才记的一张
        w.log.clear()
        try HistoryEngine.undo(record, context: w.ctx)

        let back = try w.shop("Home")
        #expect(back.id == id)                                           // 同一家店（身份不变）
        #expect(back.systemKey == "home")
        #expect(!w.shops.contains { $0.name == "家" })
        #expect(Set(w.transactions.filter { $0.category == "Home" }.map(\.id)) == receiptIDs.union([later.id]))
        #expect(Set(w.templates.filter { $0.categoryName == "Home" }.map(\.id)) == templateIDs)
        #expect(Set(w.warranties.filter { $0.shopName == "Home" }.map(\.id)) == warrantyIDs)
        #expect(Set(w.rules.filter { $0.category == "Home" }.map(\.id)) == ruleIDs)
        #expect(!w.statements.contains { $0.lines.contains { $0.shop == "家" } })   // 不靠 E2 的补救处理器
        #expect(w.statements.contains { $0.lines.contains { $0.shop == "Home" } })
        #expect(w.log.names.contains("shops"))
    }

    @Test func undoingACreateRemovesTheShopAndRestoresTheOrder() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        let before = w.shops.sorted { $0.sortOrder < $1.sortOrder }.map(\.name)
        let (_, record) = try ShopsEngine.create(name: "猫咖", iconName: "cup", limit: nil,
                                                 placeAfter: try w.shop("Fun"), context: w.ctx)
        #expect(w.shops.count == 10)
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(w.shops.count == 9)
        #expect(w.shops.sorted { $0.sortOrder < $1.sortOrder }.map(\.name) == before)
        #expect(w.shops.map(\.sortOrder).sorted() == Array(0..<9))

        // 开店之后记过小票：撤销开店撞车（不想要请关店），一点不动。
        let (_, second) = try ShopsEngine.create(name: "猫咖", iconName: "cup", limit: nil, context: w.ctx)
        try w.addReceipt(5.00, shop: "猫咖", merchant: "Cat Cafe")
        expectConflict { try HistoryEngine.undo(second, context: w.ctx) }
        #expect(w.shops.contains { $0.name == "猫咖" })
        #expect(second.undoneAt == nil)
    }

    @Test func undoingReorderLimitAndCloseRestoresTheShop() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let order = Dictionary(uniqueKeysWithValues: w.shops.map { ($0.id, $0.sortOrder) })
        let reorder = try ShopsEngine.reorder(ShopsEngine.openShops(context: w.ctx).reversed().map(\.shopID),
                                              context: w.ctx)
        try HistoryEngine.undo(reorder, context: w.ctx)
        #expect(Dictionary(uniqueKeysWithValues: w.shops.map { ($0.id, $0.sortOrder) }) == order)

        let coffee = try w.shop("Coffee")
        let limit = try ShopsEngine.setLimit(coffee, amount: 150, context: w.ctx)
        let close = try ShopsEngine.close(coffee, context: w.ctx)
        w.log.clear()
        try HistoryEngine.undo(close, context: w.ctx)
        #expect(!coffee.isClosed)
        #expect(coffee.closedAt == nil)
        #expect(coffee.monthlyLimit == 150)
        try HistoryEngine.undo(limit, context: w.ctx)
        #expect(coffee.monthlyLimit == 120)
        #expect(w.log.names.contains("limit:Coffee"))
        #expect(w.log.names.contains("shops"))
    }

    @Test func renameStatementLinesRenamesEveryStatement() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let oct = try #require(w.statements.first { $0.id == MockupFixture.IDs.statementOct })
        let line = try #require(oct.lines.first { $0.shop == "Coffee" })
        let record = try w.record(.renameShop, .renameStatementLines(from: "Coffee", to: "Café"))
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(!w.statements.contains { $0.lines.contains { $0.shop == "Coffee" } })
        let renamed = try #require(oct.lines.first { $0.shop == "Café" })
        #expect(renamed.count == line.count)
        #expect(e5Cents(renamed.total) == e5Cents(line.total))
        #expect(oct.lines.count == 8)                                    // 10 月按店 8 行（FIXTURE §2），行数不变
    }

    // MARK: - 电力（E2）与结账日（E1）

    @Test func undoingPowerSetRemoveAndNilSnapshot() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let older = Dictionary(uniqueKeysWithValues: w.plans.filter { $0.periodKey != "2026-11" }
            .map { ($0.id, $0.removedAt) })
        #expect(older.count == 3)                                        // 夹具 8–10 月三期往期电力

        let set = try PowerEngine.set(amount: 1200, by: PowerPlan.setByMe, context: w.ctx)
        #expect(PowerEngine.status(context: w.ctx)?.amount == 1200)
        w.log.clear()
        try HistoryEngine.undo(set, context: w.ctx)                      // 这一期本来没有 → 这一行打标
        #expect(w.plans.filter { $0.periodKey == "2026-11" }.count == 1)
        #expect(w.plans.first { $0.periodKey == "2026-11" }?.removedAt != nil)
        #expect(PowerEngine.status(context: w.ctx) == nil)
        #expect(w.log.names.contains("power"))

        try MockupFixture.seedPowerPlan(context: w.ctx)
        let remove = try PowerEngine.remove(context: w.ctx)
        #expect(PowerEngine.status(context: w.ctx) == nil)
        try HistoryEngine.undo(remove, context: w.ctx)
        #expect(PowerEngine.status(context: w.ctx)?.amount == 1200)

        let nilRecord = try w.record(.setPower, .restorePowerPlan(nil))   // 「当时没有」：现在这一期打标
        try HistoryEngine.undo(nilRecord, context: w.ctx)
        #expect(w.plans.first { $0.periodKey == "2026-11" }?.removedAt != nil)
        let olderAfter = Dictionary(uniqueKeysWithValues: w.plans.filter { $0.periodKey != "2026-11" }
            .map { ($0.id, $0.removedAt) })
        #expect(olderAfter == older)                                     // 往期一条不碰
    }

    @Test func undoingABillingDayChangeWritesTheSettingBack() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let record = try #require(try PeriodEngine.setBillingDay(20, context: w.ctx))
        #expect(StreetSettings.billingDay == 20)
        w.log.clear()
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(StreetSettings.billingDay == 1)
        #expect(w.log.names.contains("settings:billingDay"))
    }

    // MARK: - 手写载荷：固定账单 / 金库目标 / 保修 / 街上的东西

    @Test func templateOpsRoundTrip() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let netflix = try #require(w.templates.first { $0.id == MockupFixture.IDs.billNetflix })
        let snapshot = TemplateSnapshot(netflix)
        w.ctx.delete(netflix)
        let deleted = try w.record(.deleteBill, .restoreTemplate(snapshot), entityIDs: [snapshot.id])
        #expect(!w.templates.contains { $0.id == snapshot.id })
        w.log.clear()
        try HistoryEngine.undo(deleted, context: w.ctx)
        #expect(w.templates.first { $0.id == snapshot.id }.map { TemplateSnapshot($0) } == snapshot)
        #expect(w.log.names.contains("bills"))

        let gym = RecurringTemplate(merchant: "PureGym", amount: 30, currency: "GBP",
                                    period: RecurringTemplate.periodMonthly, nextDueDate: e5Date(2026, 12, 1))
        let gymID = gym.id
        w.ctx.insert(gym)
        let added = try w.record(.addBill, .deleteTemplate(id: gymID))
        try HistoryEngine.undo(added, context: w.ctx)
        #expect(!w.templates.contains { $0.id == gymID })

        let rent = try #require(w.templates.first { $0.id == MockupFixture.IDs.billRent })
        let before = TemplateSnapshot(rent)
        rent.amount = 1300
        let edited = try w.record(.editBill, .patchTemplate(before: before))
        try HistoryEngine.undo(edited, context: w.ctx)
        #expect(rent.amount == 1200)
    }

    @Test func vaultGoalOpsRoundTrip() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let japan = try #require(w.goals.first { $0.id == MockupFixture.IDs.goalJapan })
        let snapshot = VaultGoalSnapshot(japan)
        w.ctx.delete(japan)
        let deleted = try w.record(.deleteGoal, .restoreVaultGoal(snapshot))
        try HistoryEngine.undo(deleted, context: w.ctx)
        #expect(w.goals.first { $0.id == snapshot.id }.map { VaultGoalSnapshot($0) } == snapshot)

        let laptop = VaultGoal(name: "新电脑", target: 1500, currencyCode: "GBP")
        let laptopID = laptop.id
        w.ctx.insert(laptop)
        let added = try w.record(.addGoal, .deleteVaultGoal(id: laptopID))
        try HistoryEngine.undo(added, context: w.ctx)
        #expect(!w.goals.contains { $0.id == laptopID })

        let emergency = try #require(w.goals.first { $0.id == MockupFixture.IDs.goalEmergency })
        let before = VaultGoalSnapshot(emergency)
        emergency.target = 5000
        let edited = try w.record(.editGoal, .patchVaultGoal(before: before))
        try HistoryEngine.undo(edited, context: w.ctx)
        #expect(emergency.target == 3000)
    }

    @Test func warrantyOpsRoundTrip() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let bosch = try #require(w.warranties.first { $0.id == MockupFixture.IDs.warrantyBosch })
        let snapshot = WarrantySnapshot(bosch)
        w.ctx.delete(bosch)
        let deleted = try w.record(.deleteWarranty, .restoreWarranty(snapshot))
        try HistoryEngine.undo(deleted, context: w.ctx)
        #expect(w.warranties.first { $0.id == snapshot.id }.map { WarrantySnapshot($0) } == snapshot)

        let kettle = WarrantyItem(name: "水壶", boughtOn: e5Date(2026, 11, 20), until: e5Date(2027, 11, 20))
        let kettleID = kettle.id
        w.ctx.insert(kettle)
        let added = try w.record(.addWarranty, .deleteWarranty(id: kettleID))
        try HistoryEngine.undo(added, context: w.ctx)
        #expect(!w.warranties.contains { $0.id == kettleID })

        let dyson = try #require(w.warranties.first { $0.id == MockupFixture.IDs.warrantyDyson })
        let before = WarrantySnapshot(dyson)
        dyson.until = e5Date(2030, 1, 1)
        let edited = try w.record(.editWarranty, .patchWarranty(before: before))
        try HistoryEngine.undo(edited, context: w.ctx)
        #expect(dyson.until == before.until)
    }

    @Test func itemStateRestoresSlotAndDeletedRow() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let hung = try #require(w.items.first { $0.slot != nil })
        let before = ItemStateSnapshot(hung)
        hung.slot = nil
        let unhang = try w.record(.hangItem, .restoreItemState(before))
        try HistoryEngine.undo(unhang, context: w.ctx)
        #expect(hung.slot == before.slot)

        let other = try #require(w.items.first { $0.ownedAt != nil && $0.id != hung.id })
        let snapshot = ItemStateSnapshot(other)
        w.ctx.delete(other)
        let gone = try w.record(.hangItem, .restoreItemState(snapshot))
        try HistoryEngine.undo(gone, context: w.ctx)
        #expect(w.items.first { $0.itemID == snapshot.itemID }.map { ItemStateSnapshot($0) } == snapshot)
    }

    // MARK: - 52 屏的读口

    @Test func listShowsTwentyAndFiltersByActor() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let base = HistoryEngine.summary(context: w.ctx)
        #expect(base.count == 20)
        #expect(base.keeper == 8)
        #expect(base.me == 9)
        #expect(base.auto == 3)
        #expect(base.undone == 1)                                        // 合并 宠物铺 → 日用铺
        #expect(base.oldest.map { StreetClock.dayKey($0) } == "2026-11-18")
        #expect(HistoryEngine.filter(actor: .keeper, context: w.ctx).count == 8)
        #expect(HistoryEngine.filter(actor: .auto, context: w.ctx).allSatisfy { $0.changeActor == .auto })
        #expect(HistoryEngine.filter(actor: nil, context: w.ctx).count == 20)

        try MockupFixture.seedAfterKeeperEntry(context: w.ctx, lang: "zh-Hans")   // 52 屏那一刻
        let after = HistoryEngine.summary(context: w.ctx)
        #expect(after.count == 20)                                       // 新的进来，老的掉
        #expect(after.keeper == 9)
        #expect(after.me == 8)
        #expect(after.auto == 3)
        #expect(after.oldest.map { StreetClock.dayKey($0) } == "2026-11-18")

        let tfl = try w.fixtureRecord("记了 TfL £6.70")
        try HistoryEngine.undo(tfl, context: w.ctx)
        let list = HistoryEngine.visible(context: w.ctx)
        #expect(list.count == 20)
        #expect(!list.contains { $0.changeKind == .undo })               // 「撤销了 …」不占列表
        #expect(list.contains { $0.id == tfl.id && $0.undoneAt != nil }) // 被撤销的那条留在原位划掉
        #expect(HistoryEngine.recent(context: w.ctx).contains { $0.changeKind == .undo })
    }

    @Test func entityRoutePointsAtTheFirstEntity() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let tfl = try w.fixtureRecord("记了 TfL £6.70")
        let route = try #require(HistoryEngine.entityRoute(for: tfl))
        #expect(route.kind == .addReceipt)
        #expect(route.entityID == MockupFixture.IDs.todayTfL)
        let billing = try #require(try PeriodEngine.setBillingDay(20, context: w.ctx))
        let settings = try #require(HistoryEngine.entityRoute(for: billing))
        #expect(settings.kind == .setBillingDay)
        #expect(settings.entityID == nil)
        #expect(HistoryEngine.record(id: tfl.id, context: w.ctx) === tfl)
    }
}

/// 期望撞车（`UndoError.conflict`）。
@MainActor
func expectConflict(_ body: () throws -> Void) {
    do {
        try body()
        Issue.record("应当撞车，却撤销成功了")
    } catch let error as HistoryEngine.UndoError {
        if case .conflict = error { return }
        Issue.record("应当撞车，实际：\(error)")
    } catch {
        Issue.record("应当撞车，实际：\(error)")
    }
}
