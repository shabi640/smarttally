//
//  FoundationTests.swift
//  financeTests · v7 基础件（P0-C1，契约 §1.5）—— HistoryEngine / UndoPlan 快照 / StreetEvents
//

import Testing
import Foundation
import SwiftData
@testable import finance

extension StreetDomainTests {

@Suite("基础件：回执、撤销载荷、事件总线")
struct FoundationTests {

    private func json<T: Encodable>(_ value: T) throws -> String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return String(decoding: try e.encode(value), as: UTF8.self)
    }

    @Test func recordThenRecentRoundTripsPayload() throws {
        let (container, ctx) = try V7Test.store()
        _ = container
        let original = StreetClock.now
        defer { StreetClock.now = original }
        var tick = V7Test.date(2026, 11, 24, 9, 0)
        StreetClock.now = { tick }

        let receipt = UUID(), stamp = UUID()
        let plan = UndoPlan(.deleteTransaction(id: receipt), .revokeAwards([stamp]), .setBillingDay(20),
                            .restorePowerPlan(nil), .custom(kind: "x", json: "{}"))
        let first = try HistoryEngine.record(kind: .addReceipt, actor: .keeper, title: (zh: "记了 星巴克 £4.60", en: "Logged Starbucks £4.60"),
                                             detail: (zh: "咖啡铺", en: "Coffee shop"), undo: plan,
                                             entityIDs: [receipt], awardIDs: [stamp], context: ctx)
        tick = V7Test.date(2026, 11, 24, 9, 5)
        try HistoryEngine.record(kind: .closeDay, actor: .me, title: (zh: "收摊", en: "Closed up"), undo: nil, context: ctx)

        let recent = HistoryEngine.recent(context: ctx)
        #expect(recent.count == 2)
        #expect(recent.first?.changeKind == .closeDay)
        #expect(recent.first?.undoable == false)
        #expect(recent.first?.payload == nil)
        let rec = try #require(recent.last)
        #expect(rec.id == first.id)
        #expect(rec.at == V7Test.date(2026, 11, 24, 9, 0))
        #expect(rec.changeActor == .keeper)
        #expect(rec.undoable)
        #expect(rec.titleEn == "Logged Starbucks £4.60")
        #expect(rec.detailZh == "咖啡铺")
        #expect(rec.entityIDs == [receipt])
        #expect(rec.awardIDs == [stamp])
        let decoded = try #require(rec.undoPlan)
        #expect(try json(decoded) == json(plan))
        #expect(decoded.ops.count == 5)
        #expect(HistoryEngine.recent(limit: 1, context: ctx).count == 1)
    }

    @Test func trimKeepsNewest() throws {
        let (container, ctx) = try V7Test.store()
        _ = container
        let original = StreetClock.now
        defer { StreetClock.now = original }
        for i in 0..<5 {
            let at = V7Test.date(2026, 11, 20 + i, 10, 0)
            StreetClock.now = { at }
            try HistoryEngine.record(kind: .addReceipt, actor: .me, title: (zh: "第\(i)条", en: "#\(i)"), undo: nil, context: ctx)
        }
        try HistoryEngine.trim(keeping: 3, context: ctx)
        let left = HistoryEngine.recent(limit: 0, context: ctx)
        #expect(left.count == 3)
        #expect(left.map(\.titleEn) == ["#4", "#3", "#2"])
        try HistoryEngine.trim(keeping: 10, context: ctx)
        #expect(try ctx.fetchCount(FetchDescriptor<ChangeRecord>()) == 3)
    }

    @Test func everyChangeKindAndActorHasAStableRawValue() {
        #expect(ChangeKind(rawValue: "addReceipt") == .addReceipt)
        #expect(ChangeKind(rawValue: "undo") == .undo)
        #expect(ChangeKind.allCases.count == Set(ChangeKind.allCases.map(\.rawValue)).count)
        #expect(ChangeActor.allCases.map(\.rawValue) == ["keeper", "me", "auto"])
    }

    @Test func snapshotsInsertEqualFields() throws {
        let (container, ctx) = try V7Test.store()
        _ = container
        let t0 = V7Test.date(2026, 11, 23, 12, 30)
        let t1 = V7Test.date(2026, 11, 24, 9, 12)

        let tx = Transaction(amount: 24.5, currencyCode: "GBP", merchant: "Nando's", date: t0, category: "Food",
                             latitude: 51.5, longitude: -0.13, locationName: "Soho", cardName: "Visa", createdAt: t1,
                             note: "和同事", entryKind: "reimbursable", settledAt: t1, accountName: "acct", project: "p",
                             quantity: 2, unit: "session", splitTag: "shared", taxTag: "tax", warrantyUntil: t1,
                             splitSourceID: UUID(), isOnline: true, photoFileName: "a.jpg", serialNumber: "SN",
                             vaultGoalID: UUID(), source: "keeper", billID: UUID(), taxNote: "和客户吃饭",
                             splitTotal: 96, splitPeople: 4)
        let txSnap = TransactionSnapshot(tx)
        let txCopy = txSnap.insert(into: ctx)
        #expect(TransactionSnapshot(txCopy) == txSnap)
        #expect(txCopy.id == tx.id)
        #expect(txCopy.billID == tx.billID)                 // R3 的两格也在快照里
        #expect(txCopy.taxNote == "和客户吃饭")
        #expect(txCopy.splitTotal == 96)                    // S3 的两格也在快照里
        #expect(txCopy.splitPeople == 4)

        let cat = TransactionCategory(name: "健身", systemKey: nil, iconName: "gym", sortOrder: 6, isClosed: true,
                                      closedAt: t1, monthlyLimit: 60, isUserCreated: true, createdAt: t0)
        let catSnap = CategorySnapshot(cat)
        #expect(CategorySnapshot(catSnap.insert(into: ctx)) == catSnap)

        let close = DayClose(dayKey: "2026-11-22", closedAt: t1, isLate: true, receiptCount: 3,
                             totals: [CurrencyTotal(currency: "GBP", total: 31)], powerLeft: 318, sealAwardID: UUID())
        let closeSnap = DayCloseSnapshot(close)
        #expect(DayCloseSnapshot(closeSnap.insert(into: ctx)) == closeSnap)

        let plan = PowerPlan(periodKey: "2026-11", currencyCode: "GBP", amount: 1200, setAt: t0, setBy: "keeper", removedAt: t1)
        let planSnap = PowerPlanSnapshot(plan)
        #expect(PowerPlanSnapshot(planSnap.insert(into: ctx)) == planSnap)

        let rule = CategoryRule(merchantKeyword: "Pret", category: "Coffee", isUserDefined: true, createdAt: t0, hitCount: 9)
        let ruleSnap = RuleSnapshot(rule)
        #expect(RuleSnapshot(ruleSnap.insert(into: ctx)) == ruleSnap)

        let tpl = RecurringTemplate(merchant: "Octopus Energy", amount: 62, currency: "GBP", categoryName: "Home",
                                    period: "monthly", nextDueDate: t1, isActive: false, anchorDay: 24,
                                    entryKind: "income", accountName: nil, askFirst: true, lastPostedAt: t0,
                                    skippedPeriodKey: "2026-11", note: "电费")
        let tplSnap = TemplateSnapshot(tpl)
        #expect(TemplateSnapshot(tplSnap.insert(into: ctx)) == tplSnap)

        let goal = VaultGoal(name: "日本机票", target: 1200, currencyCode: "GBP", deadline: t1, autoSaveAmount: 300,
                             sortOrder: 0, createdAt: t0, completedAt: t1, archivedAt: nil)
        let goalSnap = VaultGoalSnapshot(goal)
        #expect(VaultGoalSnapshot(goalSnap.insert(into: ctx)) == goalSnap)

        let w = WarrantyItem(name: "洗衣机", boughtOn: t0, until: t1, serialNumber: "WAT28", photoFileName: "w.jpg",
                             transactionID: UUID(), shopName: "Home", price: 449, currencyCode: "GBP",
                             remindAt: t0, archivedAt: t1, createdAt: t0)
        let wSnap = WarrantySnapshot(w)
        #expect(WarrantySnapshot(wSnap.insert(into: ctx)) == wSnap)

        let item = StreetItemState(itemID: "lights", ownedAt: t0, monthKey: "2026-11", litSegments: 2, slot: "sky", updatedAt: t1)
        let itemSnap = ItemStateSnapshot(item)
        #expect(ItemStateSnapshot(itemSnap.insert(into: ctx)) == itemSnap)

        try ctx.save()
        #expect(try ctx.fetchCount(FetchDescriptor<Transaction>()) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<CategoryRule>()) == 1)

        // apply(to:)：改乱再写回。
        txCopy.amount = 1; txCopy.note = nil; txCopy.isOnline = false; txCopy.billID = nil; txCopy.taxNote = nil
        txCopy.splitTotal = nil; txCopy.splitPeople = nil
        txSnap.apply(to: txCopy)
        #expect(TransactionSnapshot(txCopy) == txSnap)

        // 快照能进 UndoPlan 编解码。
        let undo = UndoPlan(.restoreTransaction(txSnap), .patchCategory(before: catSnap), .restoreDayClose(closeSnap),
                            .restorePowerPlan(planSnap), .patchRule(before: ruleSnap), .restoreTemplate(tplSnap),
                            .patchVaultGoal(before: goalSnap), .restoreWarranty(wSnap), .restoreItemState(itemSnap),
                            .recategorize(fromShop: "Grocery", toShop: "Pets", receiptIDs: [tx.id]))
        let data = try JSONEncoder().encode(undo)
        let back = try JSONDecoder().decode(UndoPlan.self, from: data)
        #expect(try json(back) == json(undo))
        if case .restoreTransaction(let s) = back.ops[0] { #expect(s == txSnap) } else { Issue.record("第一步不是 restoreTransaction") }
    }

    @Test @MainActor func eventsRunInOrderAndReset() throws {
        let (container, ctx) = try V7Test.store()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        var log: [String] = []
        StreetEvents.on { event, _ in
            if case .settingsChanged(let key) = event { log.append("A:" + key) } else { log.append("A") }
        }
        StreetEvents.on { _, _ in log.append("B") }
        #expect(StreetEvents.handlerCount == 2)
        StreetEvents.post(.settingsChanged(key: "billingDay"), context: ctx)
        StreetEvents.post(.powerChanged, context: ctx)
        #expect(log == ["A:billingDay", "B", "A", "B"])
        StreetEvents.reset()
        #expect(StreetEvents.handlerCount == 0)
        StreetEvents.post(.shopsChanged, context: ctx)
        #expect(log.count == 4)
    }

    @Test func eventsOffMainThreadAreDropped() async throws {
        let (container, ctx) = try V7Test.store()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        final class Box: @unchecked Sendable { var hits = 0 }
        let box = Box()
        StreetEvents.on { _, _ in box.hits += 1 }
        await Task.detached {
            StreetEvents.post(.billsChanged, context: ctx)
        }.value
        #expect(box.hits == 0)
    }
}
}
