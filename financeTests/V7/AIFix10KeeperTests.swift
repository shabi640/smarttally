//
//  AIFix10KeeperTests.swift
//  financeTests · v7 AI 接口批 fix10（规格 §10 第 3–7 条）
//
//  ③ `keeperApply` 先查后写（金额 / 未来日子 / 店在不在、关没关 / 贴纸规矩 / 保修日子），一格不对整张不动；「线上」清坐标。
//  ④ 掌柜那条路的保修默认 = 买的那天 + 1 年（与界面 `StickerEngine.defaultWarrantyYears` 同一份）。
//  ⑤ `ShellKeeperActions.postDueBill` 只认今天到日子的「先问我」账单，不再回落到全部账单。
//  ⑥ 模型没就绪：纯规则的句子照答；走到要模型的那一跳才 `.unavailable`。
//  ⑦ 掌柜定规则走 `RulesEngine.set`（同商家重复行一起收、撤销载荷带 `.restoreRule`、你定的、回执小字是掌柜那句话）。
//  数据：稿图数据集（MockupFixture），时间钉 2026-11-24 09:41（`KeeperWorld`）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIFix10KeeperTests {

    private func afterKeeperEntry() throws -> KeeperWorld {
        let w = try KeeperWorld()
        try MockupFixture.seedAfterKeeperEntry(context: w.context, lang: "zh-Hans")
        return w
    }

    private func refusal(_ body: () throws -> Void) -> KeeperPatchRefusal? {
        do { try body(); return nil } catch let r as KeeperPatchRefusal { return r } catch {
            Issue.record("不是 KeeperPatchRefusal：\(error)"); return nil
        }
    }

    // MARK: - ③ keeperApply 先查后写

    @Test func keeperApplyRefusesBadFieldsAndLeavesTheRowAlone() throws {
        let w = try afterKeeperEntry()
        let manager = TransactionManager(context: w.context)
        let row = try #require(w.transaction(MockupFixture.IDs.afterStarbucks))
        let snapshot = TransactionSnapshot(row)
        let now = MockupFixture.now
        let tomorrow = StreetClock.calendar.date(byAdding: .day, value: 1, to: KeeperFacts.endOfToday(now))!

        #expect(refusal { try manager.keeperApply(ReceiptPatch(amount: 0), to: row, now: now) } == .invalidAmount)
        #expect(refusal { try manager.keeperApply(ReceiptPatch(amount: -5), to: row, now: now) } == .invalidAmount)
        #expect(refusal { try manager.keeperApply(ReceiptPatch(amount: .nan), to: row, now: now) } == .invalidAmount)
        #expect(refusal { try manager.keeperApply(ReceiptPatch(date: tomorrow), to: row, now: now) } == .futureDate)
        #expect(refusal { try manager.keeperApply(ReceiptPatch(shopName: "没有这家店"), to: row, now: now) }
                == .unknownShop("没有这家店"))
        let early = StreetClock.calendar.date(byAdding: .day, value: -3, to: row.date)!
        #expect(refusal { try manager.keeperApply(ReceiptPatch(addStickers: [.warranty], warrantyUntil: early), to: row, now: now) }
                == .invalidWarrantyDate)
        // 一格不对整张不写：好的金额 + 坏的日子 ⇒ 金额也没动。
        #expect(refusal { try manager.keeperApply(ReceiptPatch(amount: 30, date: tomorrow), to: row, now: now) } == .futureDate)

        let after = TransactionSnapshot(row)
        #expect(after.amount == snapshot.amount)
        #expect(after.date == snapshot.date)
        #expect(after.category == snapshot.category)
        #expect(row.warrantyUntil == nil)
    }

    @Test func keeperApplyRefusesAClosedShop() throws {
        let w = try afterKeeperEntry()
        let manager = TransactionManager(context: w.context)
        let row = try #require(w.transaction(MockupFixture.IDs.afterStarbucks))
        let food = try #require(ShopNaming.resolve("Food", context: w.context))
        food.isClosed = true
        #expect(refusal { try manager.keeperApply(ReceiptPatch(shopName: "Food"), to: row, now: MockupFixture.now) }
                == .closedShop(food.name))
        #expect(row.category == "Coffee")
        food.isClosed = false
        try manager.keeperApply(ReceiptPatch(shopName: "Food"), to: row, now: MockupFixture.now)
        #expect(row.category == food.name)
    }

    @Test func keeperApplyFollowsTheStickerRules() throws {
        let w = try afterKeeperEntry()
        let manager = TransactionManager(context: w.context)
        let now = MockupFixture.now
        let row = try #require(w.transaction(MockupFixture.IDs.afterStarbucks))

        // 「线上」：清坐标与地名（手动界面同款）。
        #expect(row.latitude != nil)
        try manager.keeperApply(ReceiptPatch(addStickers: [.online]), to: row, now: now)
        #expect(row.isOnline)
        #expect(row.latitude == nil && row.longitude == nil && row.locationName == nil)

        // 「报销」只给花出去的正数小票：先贴「退款」（金额翻负），再贴「报销」⇒ 不行。
        try manager.keeperApply(ReceiptPatch(addStickers: [.refund]), to: row, now: now)
        #expect(row.amount < 0)
        #expect(refusal { try manager.keeperApply(ReceiptPatch(addStickers: [.claim]), to: row, now: now) }
                == .sticker(.claim, .notASpend))
        try manager.keeperApply(ReceiptPatch(removeStickers: [.refund]), to: row, now: now)
        #expect(row.amount > 0)

        // 报销已到账：撕不掉「报销」。
        try manager.keeperApply(ReceiptPatch(addStickers: [.claim]), to: row, now: now)
        #expect(row.isClaim)
        row.settledAt = now
        #expect(refusal { try manager.keeperApply(ReceiptPatch(removeStickers: [.claim]), to: row, now: now) }
                == .sticker(.claim, .alreadySettled))
        #expect(row.isClaim)

        // AA / 退款只给店里的普通小票：一张进账行贴「AA」⇒ 不行，档位不动。
        let income = try #require(((try? w.context.fetch(FetchDescriptor<Transaction>())) ?? [])
            .first { LedgerEntryKind.normalized($0.entryKind) != nil && !$0.isClaim })
        let kind = income.entryKind
        #expect(refusal { try manager.keeperApply(ReceiptPatch(addStickers: [.aa]), to: income, now: now) }
                == .sticker(.aa, .notAShopReceipt))
        // 撕一张本来没贴的「报销」：什么都不动（原来会把借还 / 进账的档位清成普通小票）。
        try manager.keeperApply(ReceiptPatch(removeStickers: [.claim]), to: income, now: now)
        #expect(income.entryKind == kind)
    }

    @Test func keeperApplyWritesAGoodPatch() throws {
        let w = try afterKeeperEntry()
        let manager = TransactionManager(context: w.context)
        let row = try #require(w.transaction(MockupFixture.IDs.afterStarbucks))
        let yesterday = StreetClock.calendar.date(byAdding: .day, value: -1, to: row.date)!
        try manager.keeperApply(ReceiptPatch(amount: 30, date: yesterday, note: "  改过的  ", shopName: "Food"),
                                to: row, now: MockupFixture.now)
        #expect(row.amount == 30)
        #expect(row.date == yesterday)
        #expect(row.note == "改过的")
        #expect(row.category == ShopNaming.resolve("Food", context: w.context)?.name)
    }

    // MARK: - ④ 保修默认 1 年

    @Test func keeperWarrantyDefaultsToOneYearLikeTheUI() async throws {
        #expect(StickerEngine.defaultWarrantyYears == 1)
        let w = try afterKeeperEntry()
        w.engine.lastReceiptID = MockupFixture.IDs.afterStarbucks
        let out = await w.say("这个贴保修")
        guard let p = out.proposal else { Issue.record("不是确认小票：\(out.shape)"); return }
        #expect(p.kind == .sticker(receiptID: MockupFixture.IDs.afterStarbucks, add: .warranty))
        _ = try w.engine.apply(p, context: w.context)
        let row = try #require(w.transaction(MockupFixture.IDs.afterStarbucks))
        let expected = StickerEngine.defaultWarrantyUntil(boughtOn: row.date)
        #expect(row.warrantyUntil == expected)
        #expect(StreetClock.calendar.dateComponents([.year], from: row.date, to: try #require(row.warrantyUntil)).year == 1)
    }

    @Test func keeperApplyWarrantyStickerWithoutADateIsOneYear() throws {
        let w = try afterKeeperEntry()
        let row = try #require(w.transaction(MockupFixture.IDs.afterStarbucks))
        try TransactionManager(context: w.context).keeperApply(ReceiptPatch(addStickers: [.warranty]), to: row, now: MockupFixture.now)
        #expect(row.warrantyUntil == StickerEngine.defaultWarrantyUntil(boughtOn: row.date))
    }

    // MARK: - ⑤ postDueBill 不回落

    @Test func postDueBillOnlyPostsABillThatIsDueToday() throws {
        let w = try KeeperWorld()
        let actions = ShellKeeperActions(now: { MockupFixture.now })
        let bill = try #require(((try? w.context.fetch(FetchDescriptor<RecurringTemplate>())) ?? [])
            .first { $0.id == MockupFixture.IDs.billElectricity })
        let next = bill.nextDueDate
        let rows = try w.context.fetchCount(FetchDescriptor<Transaction>())
        // 夹具基础状态：电费 11 月这期已跳过、下一张 12.24 ⇒ 没到日子：抛、一行不写、排期不动。
        #expect(throws: ShellWiringError.self) { try actions.postDueBill(name: bill.merchant, amount: 68, context: w.context) }
        #expect(bill.nextDueDate == next)
        #expect(try w.context.fetchCount(FetchDescriptor<Transaction>()) == rows)

        // 到日子了 ⇒ 照打（50 屏「打这张」）。
        try MockupFixture.makeBillDue(context: w.context)
        let due = bill.nextDueDate
        let record = try actions.postDueBill(name: bill.merchant, amount: 68, context: w.context)
        #expect(record.changeActor == .keeper)
        #expect(bill.nextDueDate > due)
        #expect(try w.context.fetchCount(FetchDescriptor<Transaction>()) == rows + 1)
    }

    @Test func postDueBillIgnoresStoppedBills() throws {
        let w = try KeeperWorld()
        try MockupFixture.makeBillDue(context: w.context)
        let bill = try #require(((try? w.context.fetch(FetchDescriptor<RecurringTemplate>())) ?? [])
            .first { $0.id == MockupFixture.IDs.billElectricity })
        bill.isActive = false
        let next = bill.nextDueDate
        #expect(throws: ShellWiringError.self) {
            try ShellKeeperActions(now: { MockupFixture.now }).postDueBill(name: bill.merchant, amount: 68, context: w.context)
        }
        #expect(bill.nextDueDate == next)
    }

    // MARK: - ⑥ 模型没就绪：规则先走

    @Test func rulesStillAnswerWhenTheModelIsNotReady() async throws {
        let off = try KeeperWorld(available: false)
        let on = try KeeperWorld(available: true)
        for text in ["阿明还欠我多少", "电力还剩多少", "以后星巴克都记到咖啡", "咖啡额度 120"] {
            let a = await off.say(text)
            let b = await on.say(text)
            if a.isUnavailable { Issue.record("「\(text)」模型没就绪时回了 unavailable") }
            if a.shape != b.shape { Issue.record("「\(text)」两边不一样：\(a.shape) ≠ \(b.shape)") }
        }
        #expect(!off.engine.isAvailable)
    }

    @Test func sentencesThatNeedTheModelStillSayUnavailable() async throws {
        let off = try KeeperWorld(available: false)
        #expect((await off.say("星巴克 32")).isUnavailable)
        #expect((await off.say("这个月咖啡多少")).isUnavailable)
        #expect((await off.say("   ")).sayText == KeeperCopy.emptyPrompt("zh-Hans"))
    }

    // MARK: - ⑦ 规则走 RulesEngine.set

    @Test func keeperRuleGoesThroughRulesEngine() async throws {
        let w = try KeeperWorld()
        // 同商家多一条重复的（指向别家）：1.0 的 upsertRule 不收它；RulesEngine.set 收掉并能撤销回来。
        let dup = CategoryRule(merchantKeyword: "星巴克", category: "Food")
        w.context.insert(dup)
        try w.context.save()
        let dupID = dup.id
        let out = await w.say("以后星巴克都记到咖啡")
        guard let p = out.proposal else { Issue.record("不是确认小票：\(out.shape)"); return }
        let record = try w.engine.apply(p, context: w.context)
        let rules = ((try? w.context.fetch(FetchDescriptor<CategoryRule>())) ?? [])
            .filter { TransactionManager.normalizeMerchant($0.merchantKeyword) == TransactionManager.normalizeMerchant("星巴克") }
        #expect(rules.count == 1)
        #expect(rules.first?.category == "Coffee")
        #expect(rules.first?.isUserDefined == true)
        #expect(record.changeActor == .keeper)
        #expect(record.changeKind == .editRule)
        #expect(record.detailZh == "掌柜 ·「以后星巴克都记到咖啡」")
        let ops = record.undoPlan?.ops ?? []
        #expect(ops.contains { if case .patchRule = $0 { return true }; return false })
        #expect(ops.contains { if case .restoreRule(let s) = $0 { return s.id == dupID }; return false })
        // 不搬过去的小票（确认小票上写着「以前的 · 不搬」）。
        #expect(!ops.contains { if case .recategorize = $0 { return true }; return false })

        _ = try HistoryEngine.undo(record, context: w.context)
        let back = ((try? w.context.fetch(FetchDescriptor<CategoryRule>())) ?? [])
            .filter { TransactionManager.normalizeMerchant($0.merchantKeyword) == TransactionManager.normalizeMerchant("星巴克") }
        #expect(back.count == 2)
        #expect(back.contains { $0.id == dupID && $0.category == "Food" })
    }
}
