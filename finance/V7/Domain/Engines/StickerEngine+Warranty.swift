//
//  StickerEngine+Warranty.swift
//  finance · v7 引擎（P1-E6：保修柜）
//
//  贴了「保」的东西进保修柜（67），没小票的旧东西手登（`transactionID == nil`）。一件东西的保修（68）在这里改。
//
//  口径：
//  · 柜里在保的 = `archivedAt == nil`，按到期先后排（67 屏）；「过保的」= 已归档，最近过保的在上。
//  · 默认保到「买的那天 + 1 年」（简报）；68 屏的芯片 1 / 2 / 3 / 5 年 = 买的那天 + N 年（`until(boughtOn:years:)`）。
//  · 「到期前一个月提一句」开着 ⇔ `remindAt = 到期日 − 1 个月`（68 屏：2027.01.14 到期 → 2026.12.14 提）；关着 = nil。
//    本地通知由 E7 的 NotificationEngine 按 `remindAt` 排（那天 09:00，前缀 `warranty-` 沿用 1.0 `WarrantyReminders`）；
//    这边改了保修件就调 `warrantiesChanged`（壳接到 `NotificationEngine.scheduleWarranties`，引擎之间不互相 import）。
//    街上的纸条 = `dueReminders`（`remindAt ≤ 现在 < 到期`、没归档），由 E7 / UI 画。
//  · **橙色**（`isDueSoon`）：没归档、到期日在「现在 + 2 个月」以内（含已经过了还没收起的）。
//    ⚠️ 简报写「一个月内到期」；67 屏把「洗衣机 · 还有 51 天」画成橙色（png/67-warranty-dark.png，夹具今天 11.24、到期 2027.01.14），
//       一个月的阈值画不出那一格，按稿图取 2 个月（E6-NOTES ③）。
//  · 「还有多久」：`daysLeft`（按天，67 屏「还有 51 天」）；`timeLeft` 把天折成年 + 月，余下 ≥ 15 天进一个月
//    —— 照 67 屏逐行对过：9 个月 12 天 → 9 个月、1 年 3 个月 17 天 → 1 年 4 个月、1 年 6 个月 27 天 → 1 年 7 个月、2 年 9 个月 6 天 → 2 年 9 个月。
//  · 过保：`archiveExpired` 给维护任务调（到期日过了 → `archivedAt = 到期日`，夹具同口径）；68 屏「过保了 · 收起来」= `archiveWarranty`。
//  · 每次改动都记可撤销的回执（`addWarranty` / `editWarranty` / `deleteWarranty` 三种）。
//

import Foundation
import SwiftData

extension StickerEngine {

    /// 默认保几年（简报：1 年）。
    static let defaultWarrantyYears = 1
    /// 提前几个月提一句（68 屏「到期前一个月提一句」）。
    static let reminderMonthsBefore = 1
    /// 橙色阈值：到期日在几个月以内（67 屏实测，见文件头）。
    static let dueSoonMonths = 2

    /// 保修件变了（加 / 改 / 归档 / 删）之后调一下：壳接到 `NotificationEngine.scheduleWarranties(context:)`。没接 = 等下次维护任务。
    @MainActor static var warrantiesChanged: (@MainActor (ModelContext) -> Void)?

    // MARK: - 读（契约）

    /// 柜里在保的，按到期先后（67 屏）。
    static func warranties(context: ModelContext) -> [WarrantyItem] {
        allWarranties(context).filter { $0.archivedAt == nil }
            .sorted { $0.until != $1.until ? $0.until < $1.until : $0.name < $1.name }
    }

    /// 「过保的」（已归档），最近过保的在上。
    static func archivedWarranties(context: ModelContext) -> [WarrantyItem] {
        allWarranties(context).filter { $0.archivedAt != nil }
            .sorted { $0.until != $1.until ? $0.until > $1.until : $0.name < $1.name }
    }

    static func warranty(id: UUID, context: ModelContext) -> WarrantyItem? {
        var descriptor = FetchDescriptor<WarrantyItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// 指回这张小票、还在保的那一件（贴「保」生成的）。
    static func warranty(forReceipt receiptID: UUID, context: ModelContext) -> WarrantyItem? {
        activeWarranties(forReceipt: receiptID, context: context).first
    }

    static func activeWarranties(forReceipt receiptID: UUID, context: ModelContext) -> [WarrantyItem] {
        ((try? context.fetch(warrantyDescriptor(forReceipt: receiptID))) ?? []).filter { $0.archivedAt == nil }
    }

    static func warrantyDescriptor(forReceipt receiptID: UUID) -> FetchDescriptor<WarrantyItem> {
        let target: UUID? = receiptID
        return FetchDescriptor<WarrantyItem>(predicate: #Predicate { $0.transactionID == target })
    }

    /// 在保的一共多少钱（67 屏「一共 £1,689」），按币种分开、主币种在前。没填价格的不算。
    static func warrantyTotals(context: ModelContext) -> [CurrencyTotal] {
        var grouped: [String: [Double]] = [:]
        for item in warranties(context: context) {
            guard let price = item.price, price.isFinite else { continue }
            grouped[code(item.currencyCode ?? StreetSettings.homeCurrency), default: []].append(price)
        }
        return orderedCurrencies(Array(grouped.keys)).map { c in
            CurrencyTotal(currency: c, total: MoneyRounding.displaySum(grouped[c] ?? [], times: 1, to: c))
        }
    }

    /// 街上该贴纸条的那几件：开了提醒、提醒那天到了、还没到期、没归档。按到期先后。
    static func dueReminders(context: ModelContext, now: Date = StreetClock.now()) -> [WarrantyItem] {
        warranties(context: context).filter { item in
            guard let remindAt = item.remindAt else { return false }
            return remindAt <= now && now < item.until
        }
    }

    // MARK: - 判定（纯函数）

    /// 橙色：没归档、到期日在 `dueSoonMonths` 个月以内（含已经过了还没收起的）。
    static func isDueSoon(_ item: WarrantyItem, now: Date = StreetClock.now()) -> Bool {
        guard item.archivedAt == nil else { return false }
        return isDueSoon(until: item.until, now: now)
    }

    static func isDueSoon(until: Date, now: Date) -> Bool {
        guard let edge = StreetClock.calendar.date(byAdding: .month, value: dueSoonMonths, to: now) else { return false }
        return until <= edge
    }

    /// 已经过了到期日。
    static func isExpired(_ item: WarrantyItem, now: Date = StreetClock.now()) -> Bool {
        item.until <= now
    }

    /// 还有几天（按日历天：今天 → 到期那天；过了是负数）。67 屏「还有 51 天」。
    static func daysLeft(_ item: WarrantyItem, now: Date = StreetClock.now()) -> Int {
        daysLeft(until: item.until, now: now)
    }

    static func daysLeft(until: Date, now: Date) -> Int {
        StreetClock.calendar.dateComponents([.day], from: StreetClock.startOfDay(now),
                                            to: StreetClock.startOfDay(until)).day ?? 0
    }

    /// 还有多久，折成「年 + 月」（余下 ≥ 15 天进一个月；见文件头）。过了 = 0 / 0。
    struct TimeLeft: Equatable, Sendable {
        var years: Int
        var months: Int
        /// 总天数（同 `daysLeft`）。
        var days: Int
    }

    static func timeLeft(_ item: WarrantyItem, now: Date = StreetClock.now()) -> TimeLeft {
        timeLeft(until: item.until, now: now)
    }

    static func timeLeft(until: Date, now: Date) -> TimeLeft {
        let cal = StreetClock.calendar
        let from = StreetClock.startOfDay(now), to = StreetClock.startOfDay(until)
        let days = cal.dateComponents([.day], from: from, to: to).day ?? 0
        guard days > 0 else { return TimeLeft(years: 0, months: 0, days: days) }
        let parts = cal.dateComponents([.month, .day], from: from, to: to)
        var months = parts.month ?? 0
        if (parts.day ?? 0) >= 15 { months += 1 }
        return TimeLeft(years: months / 12, months: months % 12, days: days)
    }

    /// 默认保到哪天：买的那天 + 1 年（简报）。
    static func defaultWarrantyUntil(boughtOn: Date) -> Date {
        until(boughtOn: boughtOn, years: defaultWarrantyYears)
    }

    /// 68 屏「保几年」芯片：买的那天 + N 年。
    static func until(boughtOn: Date, years: Int) -> Date {
        StreetClock.calendar.date(byAdding: .year, value: years, to: boughtOn) ?? boughtOn
    }

    /// 提一句的日子：到期日 − 1 个月。
    static func remindDate(until: Date) -> Date {
        StreetClock.calendar.date(byAdding: .month, value: -reminderMonthsBefore, to: until) ?? until
    }

    // MARK: - 写

    /// 手登一件（67 屏右上 ＋ / Dock「登记一件 · 以前买的」，没有小票）。
    @discardableResult
    static func addWarranty(name: String, boughtOn: Date, until: Date? = nil,
                            serialNumber: String? = nil, photoFileName: String? = nil,
                            shopName: String? = nil, price: Double? = nil, currencyCode: String? = nil,
                            remind: Bool = true, actor: ChangeActor = .me,
                            context: ModelContext) throws -> ChangeRecord {
        guard !SharedModelContainer.shared.isDegraded else { throw LedgerIntentError.databaseUnavailable }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { throw Refusal.emptyName }
        let end = until ?? defaultWarrantyUntil(boughtOn: boughtOn)
        guard end.timeIntervalSinceReferenceDate.isFinite, end >= StreetClock.startOfDay(boughtOn) else {
            throw Refusal.invalidDate
        }
        let item = WarrantyItem(name: cleanName, boughtOn: boughtOn, until: end,
                                serialNumber: TransactionManager.normalizedNote(serialNumber),
                                photoFileName: photoFileName,
                                transactionID: nil,
                                shopName: TransactionManager.normalizedNote(shopName),
                                price: price.flatMap { $0.isFinite ? $0 : nil },
                                currencyCode: price == nil ? nil : code(currencyCode ?? StreetSettings.homeCurrency),
                                remindAt: remind ? remindDate(until: end) : nil,
                                createdAt: StreetClock.now())
        context.insert(item)
        do {
            let record = try HistoryEngine.record(
                kind: .addWarranty, actor: actor,
                title: (zh: "登记保修 · \(cleanName)", en: "Warranty added · \(cleanName)"),
                detail: (zh: "保到 \(dotDate(end))", en: "covered until \(dayMonthYearEN(end))"),
                undo: UndoPlan(.deleteWarranty(id: item.id)), entityIDs: [item.id], context: context)
            notifyWarrantiesChanged(context)
            return record
        } catch {
            if item.modelContext != nil { context.delete(item) }
            throw error
        }
    }

    /// 改一件（68 屏「保存」）。参数 `.keep` = 不动；`remind` nil = 不动，true / false = 开 / 关提醒（开着时跟着新的到期日重算）。
    /// 指回小票的那件改了到期日 → 小票的 `warrantyUntil` 跟着改（一条回执里一起退）。
    @discardableResult
    static func updateWarranty(_ item: WarrantyItem,
                               name: TransactionManager.FieldEdit<String> = .keep,
                               boughtOn: TransactionManager.FieldEdit<Date> = .keep,
                               until: TransactionManager.FieldEdit<Date> = .keep,
                               serialNumber: TransactionManager.FieldEdit<String?> = .keep,
                               photoFileName: TransactionManager.FieldEdit<String?> = .keep,
                               shopName: TransactionManager.FieldEdit<String?> = .keep,
                               price: TransactionManager.FieldEdit<Double?> = .keep,
                               remind: Bool? = nil,
                               actor: ChangeActor = .me,
                               context: ModelContext) throws -> ChangeRecord {
        guard !SharedModelContainer.shared.isDegraded else { throw LedgerIntentError.databaseUnavailable }
        let before = WarrantySnapshot(item)
        var after = before
        if case .set(let v) = name {
            let clean = v.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { throw Refusal.emptyName }
            after.name = clean
        }
        if case .set(let v) = boughtOn { after.boughtOn = v }
        if case .set(let v) = until { after.until = v }
        if case .set(let v) = serialNumber { after.serialNumber = TransactionManager.normalizedNote(v) }
        if case .set(let v) = photoFileName { after.photoFileName = v }
        if case .set(let v) = shopName { after.shopName = TransactionManager.normalizedNote(v) }
        if case .set(let v) = price {
            after.price = v.flatMap { $0.isFinite ? $0 : nil }
            if after.price != nil, after.currencyCode == nil { after.currencyCode = StreetSettings.homeCurrency }
        }
        guard after.until.timeIntervalSinceReferenceDate.isFinite,
              after.until >= StreetClock.startOfDay(after.boughtOn) else { throw Refusal.invalidDate }
        let remindOn = remind ?? (before.remindAt != nil)
        after.remindAt = remindOn ? remindDate(until: after.until) : nil
        guard after != before else { throw Refusal.unchanged }

        var undo: [UndoOp] = []
        var patched: Transaction?
        var txBefore: TransactionSnapshot?
        if after.until != before.until, let txID = item.transactionID,
           let tx = receipt(txID, context: context), tx.warrantyUntil != nil {
            txBefore = TransactionSnapshot(tx)
            undo.append(.patchTransaction(before: TransactionSnapshot(tx)))
            patched = tx
        }
        // ⚠️ 顺序：撤销逆序执行 —— 先把保修件退回去、再退小票（小票先退的话处理器会按旧日子改一遍保修件，结果一样，但多一趟）。
        undo.append(.patchWarranty(before: before))
        after.apply(to: item)
        if let patched { patched.warrantyUntil = after.until }
        let title = (zh: "改了保修 · \(after.name)", en: "Warranty edited · \(after.name)")
        let detail = (zh: "保到 \(dotDate(after.until))" + (after.remindAt.map { " · \(dotDate($0)) 提一句" } ?? ""),
                      en: "covered until \(dayMonthYearEN(after.until))"
                        + (after.remindAt.map { " · reminder \(dayMonthYearEN($0))" } ?? ""))
        do {
            let record: ChangeRecord
            if let patched {
                record = try commit(kind: .editWarranty, actor: actor, title: title, detail: detail,
                                    patched: patched, undo: undo, extraIDs: [item.id], context: context)
            } else {
                record = try HistoryEngine.record(kind: .editWarranty, actor: actor, title: title, detail: detail,
                                                  undo: UndoPlan(ops: undo), entityIDs: [item.id], context: context)
            }
            notifyWarrantiesChanged(context)
            return record
        } catch {
            before.apply(to: item)
            if let patched, let txBefore { txBefore.apply(to: patched) }
            throw error
        }
    }

    /// 过保了 · 收起来（68 屏底下那一行）：`archivedAt = 现在`。小票上的「保」不动（那张小票当时是有保修的）。
    @discardableResult
    static func archiveWarranty(_ item: WarrantyItem, actor: ChangeActor = .me,
                                context: ModelContext) throws -> ChangeRecord {
        guard !SharedModelContainer.shared.isDegraded else { throw LedgerIntentError.databaseUnavailable }
        guard item.archivedAt == nil else { throw Refusal.unchanged }
        let before = WarrantySnapshot(item)
        item.archivedAt = StreetClock.now()
        do {
            let record = try HistoryEngine.record(
                kind: .editWarranty, actor: actor,
                title: (zh: "收进「过保的」· \(item.name)", en: "Moved to Expired · \(item.name)"),
                undo: UndoPlan(.patchWarranty(before: before)), entityIDs: [item.id], context: context)
            notifyWarrantiesChanged(context)
            return record
        } catch {
            before.apply(to: item)
            throw error
        }
    }

    /// 删一件（68 屏橙色「删除」）。指回小票的那件：小票上的「保」一起撕掉（同一条回执里一起退）。照片文件不删（撤销要用）。
    @discardableResult
    static func deleteWarranty(_ item: WarrantyItem, actor: ChangeActor = .me,
                               context: ModelContext) throws -> ChangeRecord {
        guard !SharedModelContainer.shared.isDegraded else { throw LedgerIntentError.databaseUnavailable }
        let snap = WarrantySnapshot(item)
        var undo: [UndoOp] = []
        var patched: Transaction?
        var txBefore: TransactionSnapshot?
        if let txID = item.transactionID, let tx = receipt(txID, context: context), tx.warrantyUntil != nil,
           activeWarranties(forReceipt: txID, context: context).count <= 1 {
            txBefore = TransactionSnapshot(tx)
            undo.append(.patchTransaction(before: TransactionSnapshot(tx)))
            patched = tx
        }
        // ⚠️ 顺序：撤销逆序执行 —— 先把保修件放回来、再把小票的 warrantyUntil 退回去（反过来处理器会抢先补一件新的）。
        undo.append(.restoreWarranty(snap))
        let title = (zh: "删了保修 · \(snap.name)", en: "Warranty deleted · \(snap.name)")
        context.delete(item)
        patched?.warrantyUntil = nil
        do {
            let record: ChangeRecord
            if let patched {
                record = try commit(kind: .deleteWarranty, actor: actor, title: title, detail: nil,
                                    patched: patched, undo: undo, extraIDs: [snap.id], context: context)
            } else {
                record = try HistoryEngine.record(kind: .deleteWarranty, actor: actor, title: title,
                                                  undo: UndoPlan(ops: undo), entityIDs: [snap.id], context: context)
            }
            notifyWarrantiesChanged(context)
            return record
        } catch {
            if let patched, let txBefore { txBefore.apply(to: patched) }
            if warranty(id: snap.id, context: context) == nil { snap.insert(into: context) }
            throw error
        }
    }

    /// 维护任务：到期日过了还在柜里的 → 收进「过保的」（`archivedAt = 到期日`），一件一条自动回执（可撤销）。
    @discardableResult
    static func archiveExpired(context: ModelContext, now: Date = StreetClock.now()) throws -> [ChangeRecord] {
        let expired = warranties(context: context).filter { $0.until <= now }
        guard !expired.isEmpty else { return [] }
        var records: [ChangeRecord] = []
        for item in expired {
            let before = WarrantySnapshot(item)
            item.archivedAt = item.until
            records.append(try HistoryEngine.record(
                kind: .editWarranty, actor: .auto,
                title: (zh: "过保了 · \(item.name) · 收进「过保的」", en: "Warranty ended · \(item.name) · moved to Expired"),
                detail: (zh: "\(dotDate(item.until)) 到期", en: "expired \(dayMonthYearEN(item.until))"),
                undo: UndoPlan(.patchWarranty(before: before)), entityIDs: [item.id], context: context))
        }
        notifyWarrantiesChanged(context)
        return records
    }

    // MARK: - 内部

    /// 贴「保」时生成的那一件：名字 = 商户、买的那天 = 小票日期、店 / 价格 / 币种 / 序列号 / 照片照抄小票、默认开提醒。
    static func makeWarrantyItem(for tx: Transaction, until: Date) -> WarrantyItem {
        WarrantyItem(name: tx.merchant.isEmpty ? L("没写名字的东西", "Unnamed item") : tx.merchant,
                     boughtOn: tx.date, until: until,
                     serialNumber: tx.serialNumber, photoFileName: tx.photoFileName,
                     transactionID: tx.id, shopName: tx.category,
                     price: abs(tx.amount), currencyCode: code(tx.currencyCode),
                     remindAt: remindDate(until: until), createdAt: StreetClock.now())
    }

    private static func allWarranties(_ context: ModelContext) -> [WarrantyItem] {
        (try? context.fetch(FetchDescriptor<WarrantyItem>())) ?? []
    }

    static func receipt(_ id: UUID, context: ModelContext) -> Transaction? {
        var descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    private static func notifyWarrantiesChanged(_ context: ModelContext) {
        guard Thread.isMainThread else { return }
        MainActor.assumeIsolated { warrantiesChanged?(context) }
    }
}
