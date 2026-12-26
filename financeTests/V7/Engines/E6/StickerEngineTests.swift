//
//  StickerEngineTests.swift
//  financeTests · v7 引擎 E6：贴纸六种往返与撤销、线上清坐标、税年边界、鞋盒、保修柜。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct StickerEngineTests {

    // MARK: - 税年

    @Test func taxYearBoundaries() {
        #expect(StickerEngine.taxYear(of: E6Test.date(2026, 4, 5, 23, 59)) == 2025)
        #expect(StickerEngine.taxYear(of: E6Test.date(2026, 4, 6, 0, 0)) == 2026)
        #expect(StickerEngine.taxYear(of: E6Test.date(2027, 4, 5, 12, 0)) == 2026)
        #expect(StickerEngine.taxYear(of: E6Test.date(2027, 4, 6, 0, 0)) == 2027)
        #expect(StickerEngine.taxYear(of: E6Test.date(2026, 1, 1, 0, 0)) == 2025)
        #expect(StickerEngine.taxYearLabel(2026) == "2026 / 27")
        #expect(StickerEngine.taxYearLabel(2099) == "2099 / 00")
        let range = StickerEngine.taxYearRange(2026)
        #expect(range.lowerBound == E6Test.date(2026, 4, 6, 0, 0))
        #expect(range.upperBound == E6Test.date(2027, 4, 6, 0, 0))
        #expect(range.contains(E6Test.date(2027, 4, 5, 23, 59)))
        #expect(!range.contains(E6Test.date(2026, 4, 5, 23, 59)))
    }

    // MARK: - 六张贴纸：贴 → 撤销 → 贴 → 撕 → 撤销

    @Test func sixStickersRoundTripWithUndo() throws {
        let (container, ctx) = try E6Test.store()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        for sticker in Sticker.allCases {
            let tx = try E6Test.receipt(ctx, merchant: "Shop-\(sticker.rawValue)")
            let original = TransactionSnapshot(tx)
            #expect(!StickerEngine.has(sticker, tx))

            // 贴上
            let added = try StickerEngine.set(sticker, on: tx, context: ctx)
            #expect(StickerEngine.has(sticker, tx))
            #expect(added.changeKind == .addSticker)
            #expect(added.undoable)
            #expect(added.entityIDs.first == tx.id)
            #expect(E6Test.opNames(added).first == "patchTransaction")

            // 撤销贴上 → 整行回到原样（保修件也删了）
            try E6Undo.apply(added, context: ctx)
            #expect(TransactionSnapshot(tx) == original)
            #expect(E6Test.warranties(ctx).filter { $0.transactionID == tx.id }.isEmpty)

            // 再贴、再撕
            try StickerEngine.set(sticker, on: tx, context: ctx)
            let afterSet = TransactionSnapshot(tx)
            let removed = try StickerEngine.remove(sticker, on: tx, context: ctx)
            #expect(!StickerEngine.has(sticker, tx))
            #expect(removed.changeKind == .removeSticker)
            #expect(removed.undoable)

            // 撤销撕掉 → 回到贴着的样子
            try E6Undo.apply(removed, context: ctx)
            #expect(StickerEngine.has(sticker, tx))
            #expect(TransactionSnapshot(tx) == afterSet)
        }
    }

    @Test func stickerFieldsLandWhereTheBriefSays() throws {
        let (container, ctx) = try E6Test.store()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        let tx = try E6Test.receipt(ctx, amount: 35, merchant: "Zara", shop: "Shopping")
        try StickerEngine.set(.tax, on: tx, context: ctx)
        #expect(tx.taxTag == Transaction.taxRelevantTag)
        try StickerEngine.set(.aa, on: tx, context: ctx)
        #expect(tx.splitTag == Transaction.sharedSplitTag)
        try StickerEngine.set(.refund, on: tx, context: ctx)
        #expect(E6Test.cents(tx.amount) == -3500)
        #expect(StickerEngine.stickers(of: tx) == [.tax, .aa, .refund])
        try StickerEngine.remove(.refund, on: tx, context: ctx)
        #expect(E6Test.cents(tx.amount) == 3500)
        try StickerEngine.set(.claim, on: tx, context: ctx)
        #expect(tx.entryKind == LedgerEntryKind.reimbursable.rawValue)
        #expect(tx.isClaim)
    }

    @Test func onlineClearsCoordinates() throws {
        let (container, ctx) = try E6Test.store()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        let tx = try E6Test.receipt(ctx, lat: 51.5131, lon: -0.1355, place: "Nando's · Soho")
        #expect(RouteEngine.stops(dayKey: tx.dayKey, context: ctx).count == 1)
        try StickerEngine.set(.online, on: tx, context: ctx)
        #expect(tx.isOnline)
        #expect(tx.latitude == nil)
        #expect(tx.longitude == nil)
        #expect(tx.locationName == nil)
        #expect(RouteEngine.stops(dayKey: tx.dayKey, context: ctx).isEmpty)
        #expect(RouteEngine.onlineCount(dayKey: tx.dayKey, context: ctx) == 1)
        // 撕掉「线上」：坐标回不来
        try StickerEngine.remove(.online, on: tx, context: ctx)
        #expect(!tx.isOnline)
        #expect(tx.latitude == nil)
    }

    @Test func refusalsAndNoOps() throws {
        let (container, ctx) = try E6Test.store()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        let income = try E6Test.receipt(ctx, amount: -3200, merchant: "Work", shop: "salary", kind: .income)
        #expect(throws: StickerEngine.Refusal.notAShopReceipt) { try StickerEngine.set(.aa, on: income, context: ctx) }
        #expect(throws: StickerEngine.Refusal.notAShopReceipt) { try StickerEngine.set(.refund, on: income, context: ctx) }
        #expect(throws: StickerEngine.Refusal.notAShopReceipt) { try StickerEngine.set(.claim, on: income, context: ctx) }
        // 进账行可以贴税
        try StickerEngine.set(.tax, on: income, context: ctx)
        #expect(income.isTax)

        let refund = try E6Test.receipt(ctx, amount: -12, merchant: "Tesco", shop: "Grocery")
        #expect(throws: StickerEngine.Refusal.notASpend) { try StickerEngine.set(.claim, on: refund, context: ctx) }
        #expect(StickerEngine.has(.refund, refund))

        let plain = try E6Test.receipt(ctx)
        try StickerEngine.set(.tax, on: plain, context: ctx)
        #expect(throws: StickerEngine.Refusal.unchanged) { try StickerEngine.set(.tax, on: plain, context: ctx) }
        #expect(throws: StickerEngine.Refusal.unchanged) { try StickerEngine.remove(.online, on: plain, context: ctx) }

        // 报销到账之后撕不掉
        try StickerEngine.set(.claim, on: plain, context: ctx)
        plain.settledAt = E6Test.date(2026, 11, 25)
        try ctx.save()
        #expect(throws: StickerEngine.Refusal.alreadySettled) { try StickerEngine.remove(.claim, on: plain, context: ctx) }
    }

    // MARK: - 报税备注（R3：单独的 taxNote，不再借小票备注 note）

    @Test func taxNoteIsItsOwnFieldAndEarnsNoStamp() throws {
        let (container, ctx) = try E6Test.store()
        _ = container
        let stamps = E6NoteStamps()
        defer { StreetEvents.reset() }
        let tx = try E6Test.receipt(ctx)                                // 没写小票备注
        let record = try StickerEngine.set(.tax, on: tx, taxNote: "  和客户吃饭 ", context: ctx)
        #expect(tx.isTax)
        #expect(tx.taxNote == "和客户吃饭")                                // trim
        #expect(tx.note == nil)                                         // 小票备注一字不动
        #expect(stamps.patched == [tx.id])
        // 写报税备注不是「写了一句」：E1 只看 note ⇒ 一枚章都不发（64 屏「不改金额，不改章」）。
        #expect(E6Test.awards(ctx).isEmpty)
        #expect(record.awardIDs.isEmpty)
        #expect(E6Test.opNames(record) == ["patchTransaction"])
        // 已经贴着税：只改报税备注 → 一条 editNote；同一句 → unchanged。
        let edit = try StickerEngine.set(.tax, on: tx, taxNote: "出差", context: ctx)
        #expect(edit.changeKind == .editNote)
        #expect(edit.titleZh.hasPrefix("改了报税备注 · Nando's "))   // 金额那段跟系统地区走（这台模拟器印「£24,50」），不钉
        #expect(edit.detailZh == "「出差」")
        #expect(tx.taxNote == "出差")
        #expect(throws: StickerEngine.Refusal.unchanged) { try StickerEngine.setTaxNote(" 出差 ", on: tx, context: ctx) }
        // 撕掉「税」：报税备注一起清；撤销撕掉 → 税和报税备注都回来。
        let removed = try StickerEngine.remove(.tax, on: tx, context: ctx)
        #expect(!tx.isTax)
        #expect(tx.taxNote == nil)
        try E6Undo.apply(removed, context: ctx)
        #expect(tx.isTax)
        #expect(tx.taxNote == "出差")
        // 撤销第一条（贴税 + 写报税备注）：整行回到贴之前。
        try E6Undo.apply(record, context: ctx)
        #expect(!tx.isTax)
        #expect(tx.taxNote == nil)
    }

    @Test func receiptNoteAndTaxNoteStayApart() throws {
        let (container, ctx) = try E6Test.store()
        _ = container
        let stamps = E6NoteStamps()
        defer { StreetEvents.reset() }
        let tx = try E6Test.receipt(ctx, note: "和同事")
        let taxed = try StickerEngine.set(.tax, on: tx, taxNote: "和客户吃饭", context: ctx)
        #expect(tx.note == "和同事")
        #expect(tx.taxNote == "和客户吃饭")
        // 收章的通路照旧：处理器在 receiptPatched 里发了章，回执照样收进 awardIDs 与 .revokeAwards
        // （这里是替身 E6NoteStamps 补的「写了一句」—— 这张小票是直接插的，还没盖过那一枚；和报税备注无关）。
        #expect(stamps.patched == [tx.id])
        let noteStamp = E6Test.awards(ctx).first { $0.sourceID == tx.id && $0.awardKind == .noteStamp }
        #expect(noteStamp != nil)
        #expect(taxed.awardIDs == [noteStamp?.id].compactMap { $0 })
        #expect(E6Test.opNames(taxed).contains("revokeAwards"))
        // 报税备注和小票备注同一句也照写（R3 之前拿小票备注比，会当成「没变」漏写）。
        try StickerEngine.setTaxNote("和同事", on: tx, context: ctx)
        #expect(tx.taxNote == "和同事")
        // 清空报税备注：小票备注照旧。
        try StickerEngine.setTaxNote("", on: tx, context: ctx)
        #expect(tx.taxNote == nil)
        #expect(tx.note == "和同事")
    }

    @Test func tagsSheetBatchWritesTheReasonIntoTaxNote() throws {
        let (container, ctx) = try E6Test.store()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        let tx = try E6Test.receipt(ctx, note: "和同事")
        // 64「贴好」：税 + 线上，REASON「和客户吃饭」⇒ 两条 addSticker，报税备注落 taxNote。
        let first = try StickerEngine.applyStickers([.tax, .online], on: tx, taxNote: "和客户吃饭", context: ctx)
        #expect(first.compactMap { $0.changeKind } == [.addSticker, .addSticker])
        #expect(tx.isTax)
        #expect(tx.isOnline)
        #expect(tx.taxNote == "和客户吃饭")
        #expect(tx.note == "和同事")
        // 再开一次、什么都没改 ⇒ 一条都不记。
        #expect(try StickerEngine.applyStickers([.tax, .online], on: tx, taxNote: "和客户吃饭", context: ctx).isEmpty)
        // 只改 REASON（和小票备注同一句）⇒ 一条 editNote，照写。
        let edit = try StickerEngine.applyStickers([.tax, .online], on: tx, taxNote: "和同事", context: ctx)
        #expect(edit.compactMap { $0.changeKind } == [.editNote])
        #expect(tx.taxNote == "和同事")
        // 取消「税」⇒ 撕掉，报税备注一起清；小票备注不动。
        let off = try StickerEngine.applyStickers([.online], on: tx, taxNote: nil, context: ctx)
        #expect(off.compactMap { $0.changeKind } == [.removeSticker])
        #expect(!tx.isTax)
        #expect(tx.taxNote == nil)
        #expect(tx.note == "和同事")
    }

    // MARK: - 保修

    @Test func warrantyStickerDefaultsToOneYearWithReminder() throws {
        let (container, ctx) = try E6Test.store()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        let bought = E6Test.date(2026, 11, 24, 12, 30)
        let tx = try E6Test.receipt(ctx, amount: 449, merchant: "Bosch", date: bought, shop: "Home")
        let record = try StickerEngine.set(.warranty, on: tx, context: ctx)
        let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: ctx))
        #expect(item.until == E6Test.date(2027, 11, 24, 12, 30))
        #expect(item.remindAt == E6Test.date(2027, 10, 24, 12, 30))
        #expect(item.boughtOn == bought)
        #expect(item.name == "Bosch")
        #expect(item.shopName == "Home")
        #expect(E6Test.cents(item.price ?? 0) == 44900)
        #expect(tx.warrantyUntil == item.until)
        #expect(E6Test.opNames(record) == ["patchTransaction", "deleteWarranty"])
        #expect(record.entityIDs.contains(item.id))

        // 撕掉：那件删掉；撤销：同一个 id 回来
        let removed = try StickerEngine.remove(.warranty, on: tx, context: ctx)
        #expect(StickerEngine.warranty(forReceipt: tx.id, context: ctx) == nil)
        #expect(tx.warrantyUntil == nil)
        #expect(E6Test.opNames(removed) == ["patchTransaction", "restoreWarranty"])
        try E6Undo.apply(removed, context: ctx)
        #expect(StickerEngine.warranty(forReceipt: tx.id, context: ctx)?.id == item.id)
        #expect(tx.warrantyUntil == item.until)

        // 指定保到哪天
        let tx2 = try E6Test.receipt(ctx, merchant: "Dyson", date: bought, shop: "Home")
        try StickerEngine.set(.warranty, on: tx2, warrantyUntil: StickerEngine.until(boughtOn: bought, years: 2), context: ctx)
        #expect(StickerEngine.warranty(forReceipt: tx2.id, context: ctx)?.until == E6Test.date(2028, 11, 24, 12, 30))
        #expect(throws: StickerEngine.Refusal.invalidDate) {
            let tx3 = try E6Test.receipt(ctx, merchant: "Bad", date: bought)
            try StickerEngine.set(.warranty, on: tx3, warrantyUntil: E6Test.date(2026, 1, 1), context: ctx)
        }
    }

    @Test func warrantyCabinetMatchesScreen67() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        let now = MockupFixture.now
        let items = StickerEngine.warranties(context: ctx)
        #expect(items.count == 6)
        #expect(items.first?.id == MockupFixture.IDs.warrantyBosch)
        #expect(StickerEngine.archivedWarranties(context: ctx).count == 2)
        let totals = StickerEngine.warrantyTotals(context: ctx)
        #expect(totals.map(\.currency) == ["GBP"])
        #expect(E6Test.cents(totals.first?.total ?? 0) == 168900)

        let bosch = try #require(items.first)
        #expect(StickerEngine.daysLeft(bosch, now: now) == 51)
        #expect(StickerEngine.isDueSoon(bosch, now: now))
        #expect(StickerEngine.timeLeft(bosch, now: now) == .init(years: 0, months: 2, days: 51))
        // 67 屏右边那一列：9 个月 / 11 个月 / 1 年 4 个月 / 1 年 7 个月 / 2 年 9 个月，都不橙
        let rest = items.dropFirst().map { StickerEngine.timeLeft($0, now: now) }
        #expect(rest.map(\.years) == [0, 0, 1, 1, 2])
        #expect(rest.map(\.months) == [9, 11, 4, 7, 9])
        #expect(items.dropFirst().allSatisfy { !StickerEngine.isDueSoon($0, now: now) })

        // 提醒：11.24 还没到 12.14；12.15 洗衣机该贴纸条
        #expect(StickerEngine.dueReminders(context: ctx, now: now).isEmpty)
        #expect(StickerEngine.dueReminders(context: ctx, now: E6Test.date(2026, 12, 15)).map(\.id) == [MockupFixture.IDs.warrantyBosch])
    }

    @Test func addUpdateArchiveDeleteWarranty() throws {
        let (container, ctx) = try E6Test.store()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        let bought = E6Test.date(2025, 1, 14)
        let added = try StickerEngine.addWarranty(name: " 洗衣机 · Bosch ", boughtOn: bought,
                                                  until: StickerEngine.until(boughtOn: bought, years: 2),
                                                  serialNumber: "WAT28400GB", shopName: "Home", price: 449,
                                                  context: ctx)
        #expect(added.changeKind == .addWarranty)
        let item = try #require(E6Test.warranties(ctx).first)
        #expect(item.name == "洗衣机 · Bosch")
        #expect(item.transactionID == nil)
        #expect(item.remindAt == E6Test.date(2026, 12, 14))
        #expect(item.currencyCode == StreetSettings.homeCurrency)

        // 改成保 3 年：提醒跟着挪
        let edited = try StickerEngine.updateWarranty(item, until: .set(StickerEngine.until(boughtOn: bought, years: 3)), context: ctx)
        #expect(item.until == E6Test.date(2028, 1, 14))
        #expect(item.remindAt == E6Test.date(2027, 12, 14))
        // 关提醒
        try StickerEngine.updateWarranty(item, remind: false, context: ctx)
        #expect(item.remindAt == nil)
        #expect(throws: StickerEngine.Refusal.unchanged) { try StickerEngine.updateWarranty(item, context: ctx) }
        // 撤销「改成 3 年」那一条 → 回到 2 年、提醒回来
        try E6Undo.apply(edited, context: ctx)
        #expect(item.until == E6Test.date(2027, 1, 14))
        #expect(item.remindAt == E6Test.date(2026, 12, 14))

        // 收起来
        try StickerEngine.archiveWarranty(item, context: ctx)
        #expect(StickerEngine.warranties(context: ctx).isEmpty)
        #expect(StickerEngine.archivedWarranties(context: ctx).count == 1)

        // 删一件指回小票的 → 小票上的「保」一起撕掉；撤销都回来
        let tx = try E6Test.receipt(ctx, merchant: "Sony", date: E6Test.date(2026, 3, 12), shop: "Shopping")
        try StickerEngine.set(.warranty, on: tx, context: ctx)
        let linked = try #require(StickerEngine.warranty(forReceipt: tx.id, context: ctx))
        let deleted = try StickerEngine.deleteWarranty(linked, context: ctx)
        #expect(tx.warrantyUntil == nil)
        #expect(StickerEngine.warranty(forReceipt: tx.id, context: ctx) == nil)
        #expect(E6Test.opNames(deleted) == ["patchTransaction", "restoreWarranty"])
        try E6Undo.apply(deleted, context: ctx)
        #expect(tx.warrantyUntil != nil)
        #expect(StickerEngine.warranty(forReceipt: tx.id, context: ctx) != nil)
    }

    @Test func expiredWarrantiesGetArchived() throws {
        let (container, ctx) = try E6Test.store()
        _ = container
        let until = E6Test.date(2026, 11, 1)
        try StickerEngine.addWarranty(name: "旧耳机", boughtOn: E6Test.date(2025, 11, 1), until: until, context: ctx)
        try StickerEngine.addWarranty(name: "新手机", boughtOn: E6Test.date(2026, 11, 1), context: ctx)
        let records = try StickerEngine.archiveExpired(context: ctx, now: E6Test.date(2026, 11, 24))
        #expect(records.count == 1)
        #expect(records.first?.changeActor == .auto)
        let archived = StickerEngine.archivedWarranties(context: ctx)
        #expect(archived.map(\.name) == ["旧耳机"])
        #expect(archived.first?.archivedAt == until)
        #expect(StickerEngine.warranties(context: ctx).map(\.name) == ["新手机"])
    }

    @Test func handlerKeepsWarrantyItemInStepWithTheReceipt() throws {
        let (container, ctx) = try E6Test.store()
        _ = container
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        StickerEngine.install()
        let tx = try E6Test.receipt(ctx, merchant: "Dyson", date: E6Test.date(2025, 9, 5), shop: "Home")
        // 掌柜「吸尘器保两年」那条路只写 warrantyUntil
        tx.warrantyUntil = StickerEngine.until(boughtOn: tx.date, years: 2)
        StreetEvents.post(.receiptPatched(tx), context: ctx)
        let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: ctx))
        #expect(item.until == tx.warrantyUntil)
        // 日子变了 → 跟着变
        tx.warrantyUntil = StickerEngine.until(boughtOn: tx.date, years: 3)
        StreetEvents.post(.receiptPatched(tx), context: ctx)
        #expect(item.until == E6Test.date(2028, 9, 5))
        #expect(item.remindAt == E6Test.date(2028, 8, 5))
        #expect(E6Test.warranties(ctx).count == 1)
        // 清掉 → 删掉
        tx.warrantyUntil = nil
        StreetEvents.post(.receiptPatched(tx), context: ctx)
        #expect(E6Test.warranties(ctx).isEmpty)
        // 过保收起之后：日子没变不补；换了新的日子 = 新的一份
        tx.warrantyUntil = StickerEngine.until(boughtOn: tx.date, years: 2)
        StreetEvents.post(.receiptPatched(tx), context: ctx)
        let second = try #require(StickerEngine.warranty(forReceipt: tx.id, context: ctx))
        second.archivedAt = second.until
        try ctx.save()
        StreetEvents.post(.receiptPatched(tx), context: ctx)
        #expect(E6Test.warranties(ctx).count == 1)
        tx.warrantyUntil = StickerEngine.until(boughtOn: tx.date, years: 4)
        StreetEvents.post(.receiptPatched(tx), context: ctx)
        #expect(E6Test.warranties(ctx).count == 2)
        #expect(StickerEngine.warranty(forReceipt: tx.id, context: ctx)?.until == E6Test.date(2029, 9, 5))
    }

    // MARK: - 鞋盒

    @Test func shoeboxMatchesScreen65() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        #expect(StickerEngine.taxYears(context: ctx) == [2026])
        let rows = StickerEngine.shoebox(taxYear: 2026, context: ctx)
        #expect(rows.count == 23)
        #expect(rows.first?.id == MockupFixture.IDs.yesterdayNandos)   // 新的在上：11.23 Nando's
        let allTax = rows.allSatisfy { $0.isTax }
        #expect(allTax)
        let summary = StickerEngine.shoeboxSummary(taxYear: 2026, context: ctx, now: MockupFixture.now)
        #expect(summary.count == 23)
        #expect(summary.totals.map(\.currency) == ["GBP"])
        #expect(E6Test.cents(summary.totals.first?.total ?? 0) == 184200)
        #expect(summary.shops.map(\.shop) == ["Food", "Travel", "Shopping", "Subs"])
        #expect(summary.shops.map { E6Test.cents($0.total) } == [61200, 48800, 42000, 32200])
        #expect(summary.claimedCount == 1)
        #expect(summary.monthsLeft == 4)
        #expect(summary.previousTotals.isEmpty)
        #expect(StickerEngine.shoebox(taxYear: 2025, context: ctx).isEmpty)
        // 64 屏「这是第 23 张」
        let nandos = try #require(E6Test.transaction(MockupFixture.IDs.yesterdayNandos, ctx))
        let position = StickerEngine.shoeboxPosition(of: nandos, context: ctx)
        #expect(position.taxYear == 2026)
        #expect(position.position == 23)
        // 还没贴税的今天那杯星巴克：贴上之后会是第 24 张
        let latte = try #require(E6Test.transaction(MockupFixture.IDs.todayStarbucks, ctx))
        #expect(StickerEngine.shoeboxPosition(of: latte, context: ctx).position == 24)
    }
}
