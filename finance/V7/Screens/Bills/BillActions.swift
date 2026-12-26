//
//  BillActions.swift
//  finance · v7 屏幕组 U9（固定账单）—— 这一组的全部写入（只转调 `BillsEngine`）
//
//  写入姿势（U-COMMON「写入姿势」、契约 §5.3）：加 / 改 / 停 / 再开 / 删 / 打这张 / 跳过一律走 `BillsEngine`
//  —— 引擎自己记回执（可撤销，`UndoPlan` 交给 HistoryEngine）、发 `.billsChanged`、新小票发 `.receiptWritten`（章由 E1 监听发）。
//  这里只做三件事：按 id 现取那一条（页面不长期拿着模型对象）、同一个值不写（不白记一条回执）、把引擎的结果翻成页面要的（小票 id）。
//  ⛔ 视图里不直接改模型字段、不 `context.insert`。
//

import Foundation
import SwiftData

@MainActor
enum BillActions {

    enum Failure: Error, Equatable {
        /// 那一条已经不在了（删了 / 撤销了）。
        case gone
        /// 输入不成立（名字空、金额不是正数、没选日子）。
        case invalid
        /// 进账档：同来源、同一天已经有一条在跑的固定进账（页面上「加上」本来就灰，这里是兜底）。
        case duplicate
    }

    static func bill(_ id: UUID, context: ModelContext) throws -> RecurringTemplate {
        guard let bill = BillsEngine.bill(id: id, context: context) else { throw Failure.gone }
        return bill
    }

    // MARK: - 28 改一条（每个弹层「改好」/ 开关一拨就是一条回执；同一个值不写）

    /// NAME：改名（以后打的小票商家写新名字；已打的不改）。「打过 N 张」不归零：引擎按 `Transaction.billID` 认小票，
    /// 改名前还把按旧名字认得的旧行认领下来（R3，见 `BillsEngine.update`）。
    @discardableResult
    static func rename(_ id: UUID, to raw: String, context: ModelContext) throws -> ChangeRecord? {
        let b = try bill(id, context: context)
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw Failure.invalid }
        guard name != b.merchant else { return nil }
        return try BillsEngine.update(b, name: name, context: context)
    }

    /// AMOUNT：每月金额（正数；固定进账引擎自己存负数）。
    @discardableResult
    static func setAmount(_ id: UUID, _ amount: Double, context: ModelContext) throws -> ChangeRecord? {
        let b = try bill(id, context: context)
        guard amount.isFinite, amount > 0 else { throw Failure.invalid }
        let code = BillFormat.code(b.currency)
        guard MoneyRounding.toMinorUnits(amount, code: code).rounded()
                != MoneyRounding.toMinorUnits(abs(b.amount), code: code).rounded() else { return nil }
        return try BillsEngine.update(b, amount: amount, context: context)
    }

    /// NOTE：账单备注（空 = 清掉）。
    @discardableResult
    static func setNote(_ id: UUID, _ raw: String, context: ModelContext) throws -> ChangeRecord? {
        let b = try bill(id, context: context)
        guard TransactionManager.normalizedNote(raw) != TransactionManager.normalizedNote(b.note) else { return nil }
        return try BillsEngine.update(b, note: raw, context: context)
    }

    /// SHOP：33 选一家店回来的那家（固定进账没有店，不改）。
    @discardableResult
    static func setShop(_ id: UUID, shopID: UUID, context: ModelContext) throws -> ChangeRecord? {
        let b = try bill(id, context: context)
        guard !BillsEngine.isIncome(b), let shop = ShopsEngine.shop(id: shopID, context: context) else { return nil }
        guard ShopNaming.foldKey(shop.name) != ShopNaming.foldKey(b.categoryName ?? "") else { return nil }
        return try BillsEngine.update(b, shop: shop.name, context: context)
    }

    /// 「到日子自动打小票」：开 = 自动，关 = 先问我。
    @discardableResult
    static func setAuto(_ id: UUID, _ auto: Bool, context: ModelContext) throws -> ChangeRecord? {
        let b = try bill(id, context: context)
        guard b.askFirst == auto else { return nil }
        return try BillsEngine.update(b, askFirst: !auto, context: context)
    }

    /// 「算进电力」（`RecurringTemplate.countsInPower`，E3 补的格）。固定进账不算电力，不改。
    @discardableResult
    static func setCountsInPower(_ id: UUID, _ on: Bool, context: ModelContext) throws -> ChangeRecord? {
        let b = try bill(id, context: context)
        guard !BillsEngine.isIncome(b), b.countsInPower != on else { return nil }
        return try BillsEngine.update(b, countsInPower: on, context: context)
    }

    @discardableResult
    static func stop(_ id: UUID, context: ModelContext) throws -> ChangeRecord? {
        let b = try bill(id, context: context)
        guard b.isActive else { return nil }
        return try BillsEngine.stop(b, context: context)
    }

    @discardableResult
    static func resume(_ id: UUID, context: ModelContext) throws -> ChangeRecord? {
        let b = try bill(id, context: context)
        guard !b.isActive else { return nil }
        return try BillsEngine.resume(b, context: context)
    }

    // MARK: - 28 加一条

    /// 「加上」：草稿整条交给引擎（第一张从明天起第一个那天，今天正好是那天也排到下个月 —— E3-NOTES ②）。返回新那条的 id。
    @discardableResult
    static func add(_ draft: BillDraft, context: ModelContext) throws -> UUID {
        guard draft.isComplete, let amount = draft.amount, let day = draft.day else { throw Failure.invalid }
        let record = try BillsEngine.add(name: draft.trimmedName, amount: amount, currency: draft.currency, day: day,
                                         shop: draft.shopName, note: draft.note, askFirst: !draft.auto,
                                         countsInPower: draft.countsInPower, context: context)
        return record.entityIDs.first ?? UUID()
    }

    /// 进账档「加上」：只设一条固定进账的日程，**现在不记账**（不写任何进账小票；第一张到日子才进）。
    /// 撞上「同来源、同一天、在跑的」那一条就不写（判据是 `IncomeEngine.runningFixedIncome`，和掌柜加固定进账共用）。
    /// 名字 = 谁给的，空的用来源名（同 45 的写法）。回执（`addBill`，actor `.me`）与撤销都是引擎现成的。返回新那条的 id。
    @discardableResult
    static func addIncome(_ d: IncomeDraft, context: ModelContext, now: Date = StreetClock.now(),
                          lang: String = AppLanguage.current) throws -> UUID {
        guard d.isComplete, let amount = d.amount, let day = d.day else { throw Failure.invalid }
        guard IncomeEngine.runningFixedIncome(source: d.source, day: day, context: context) == nil else { throw Failure.duplicate }
        let name = d.trimmedFrom.isEmpty ? BankCopy.sourceTitle(d.source, lang: lang) : d.trimmedFrom
        let record = try BillsEngine.add(name: name, amount: amount, currency: d.currency, day: day, shop: nil, note: d.note,
                                         askFirst: !d.auto, countsInPower: false, income: d.source, context: context,
                                         actor: .me, now: now)
        return record.entityIDs.first ?? UUID()
    }

    // MARK: - 38 删一条

    @discardableResult
    static func delete(_ id: UUID, context: ModelContext) throws -> ChangeRecord {
        try BillsEngine.delete(try bill(id, context: context), context: context)
    }

    // MARK: - 50 打这张 / 跳过

    /// 「就 £68.40 · 打小票」：记在今天、前进一期。返回打出来的那张小票的 id（给 08 的打印覆盖层）。
    @discardableResult
    static func post(_ id: UUID, amount: Double, context: ModelContext) throws -> UUID? {
        let b = try bill(id, context: context)
        guard amount.isFinite, amount > 0 else { throw Failure.invalid }
        let record = try BillsEngine.post(b, amount: amount, context: context)
        // 回执的 entityIDs = 新写的小票（先）+ 账单 id（后）；发工资时后面还跟着自动存的几张 —— 取第一张小票。
        return record.entityIDs.first { $0 != id && BankKit.transaction($0, context: context) != nil }
    }

    /// 「这月没有 · 跳过」：这一期不打、前进一期。
    @discardableResult
    static func skip(_ id: UUID, context: ModelContext) throws -> ChangeRecord {
        try BillsEngine.skipThisPeriod(try bill(id, context: context), context: context)
    }

    /// 打完 / 跳过一张之后，下一张还在等着的「先问我」（别的账单；几条同一天到 = 一张接一张）。
    static func nextDue(after id: UUID, context: ModelContext) -> UUID? {
        BillsEngine.dueNotes(context: context).first { $0.bill.id != id }?.bill.id
    }
}
